// hypr-wallpaperd - paints an image as a Hyprland wallpaper (zwlr_layer_shell
// background layer) with a cross-fade, replacing any wallpaper it started.
//
// Usage: hypr-wallpaperd <image> [--no-fade] [--fade-ms N]
//
// No wallpaper daemon (swww / hyprpaper / swaybg) is installed on this system,
// so this provides the layer itself.  The previous instance is kept alive
// underneath during the fade and killed afterwards, which produces the
// cross-fade between the old and the new wallpaper.
#define _GNU_SOURCE
#include <wayland-client.h>
#include "wlr-layer-shell-unstable-v1-client-protocol.h"

#include <gdk-pixbuf/gdk-pixbuf.h>

#include <fcntl.h>
#include <math.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

#define MAX_OUTPUTS 8
#define DEFAULT_FADE_MS 550

static struct wl_compositor *compositor;
static struct wl_shm *shm;
static struct zwlr_layer_shell_v1 *layer_shell;

struct out {
    struct wl_output *output;
    int32_t px_w, px_h;
    int32_t log_w, log_h;   /* logical size, from the layer-surface configure */
    int32_t scale;
    int32_t transform;
    char name[128];
    int have_mode, have_scale, have_name;

    struct wl_surface *surface;
    struct zwlr_layer_surface_v1 *layer;
    struct wl_buffer *buffer;
    struct wl_shm_pool *pool;
    uint32_t *pixels; /* mmap'd ARGB8888 */
    uint32_t *base;   /* the image, alpha = 255 */
    size_t buf_size;
    int fd;
    int configured;
};

static struct out outs[MAX_OUTPUTS];
static int n_outputs;

/* ---------------------------------------------------------------- output ---- */
static void out_geometry(void *d, struct wl_output *o, int32_t x, int32_t y, int32_t pw, int32_t ph, int32_t sub, const char *make, const char *model,
                         int32_t transform) {
    struct out *out = d;
    out->transform = transform;
}
static void out_mode(void *d, struct wl_output *o, uint32_t flags, int32_t w, int32_t h, int32_t refresh) {
    struct out *out = d;
    if (flags & WL_OUTPUT_MODE_CURRENT) {
        out->px_w = w;
        out->px_h = h;
        out->have_mode = 1;
    }
}
static void out_done(void *d, struct wl_output *o) {
}
static void out_scale(void *d, struct wl_output *o, int32_t factor) {
    struct out *out = d;
    out->scale = factor;
    out->have_scale = 1;
}
static void out_name(void *d, struct wl_output *o, const char *name) {
    struct out *out = d;
    snprintf(out->name, sizeof(out->name), "%s", name);
    out->have_name = 1;
}
static void out_description(void *d, struct wl_output *o, const char *desc) {
}
static const struct wl_output_listener out_listener = {out_geometry, out_mode, out_done, out_scale, out_name, out_description};

/* --------------------------------------------------------------- registry --- */
static void reg_global(void *d, struct wl_registry *reg, uint32_t name, const char *iface, uint32_t version) {
    if (!strcmp(iface, wl_compositor_interface.name))
        compositor = wl_registry_bind(reg, name, &wl_compositor_interface, version < 4 ? version : 4);
    else if (!strcmp(iface, wl_shm_interface.name))
        shm = wl_registry_bind(reg, name, &wl_shm_interface, 1);
    else if (!strcmp(iface, zwlr_layer_shell_v1_interface.name))
        layer_shell = wl_registry_bind(reg, name, &zwlr_layer_shell_v1_interface, version < 4 ? version : 4);
    else if (!strcmp(iface, wl_output_interface.name) && n_outputs < MAX_OUTPUTS) {
        struct out *out = &outs[n_outputs++];
        memset(out, 0, sizeof(*out));
        out->scale = 1;
        out->output = wl_registry_bind(reg, name, &wl_output_interface, version < 4 ? version : 4);
        wl_output_add_listener(out->output, &out_listener, out);
    }
}
static void reg_remove(void *d, struct wl_registry *reg, uint32_t name) {
}
static const struct wl_registry_listener reg_listener = {reg_global, reg_remove};

/* ---------------------------------------------------------- layer surface --- */
static void ls_configure(void *d, struct zwlr_layer_surface_v1 *ls, uint32_t serial, uint32_t w, uint32_t h) {
    struct out *out = d;
    out->configured = 1;
    out->log_w = w;
    out->log_h = h;
    zwlr_layer_surface_v1_ack_configure(ls, serial);
}
static void ls_closed(void *d, struct zwlr_layer_surface_v1 *ls) {
    (void)d;
    (void)ls;
}
static const struct zwlr_layer_surface_v1_listener ls_listener = {ls_configure, ls_closed};

/* ------------------------------------------------------------------ image --- */
static uint32_t *load_image(const char *path, int w, int h) {
    GdkPixbuf *pb = gdk_pixbuf_new_from_file(path, NULL);
    if (!pb) {
        fprintf(stderr, "hypr-wallpaperd: cannot open %s\n", path);
        return NULL;
    }

    int iw = gdk_pixbuf_get_width(pb), ih = gdk_pixbuf_get_height(pb);
    if (iw <= 0 || ih <= 0) {
        g_object_unref(pb);
        return NULL;
    }

    /* cover: scale up so the image covers the output, then crop the centre */
    double s = fmax((double)w / (double)iw, (double)h / (double)ih);
    int sw = (int)ceil(iw * s), sh = (int)ceil(ih * s);
    if (sw < w)
        sw = w;
    if (sh < h)
        sh = h;

    GdkPixbuf *scaled = gdk_pixbuf_scale_simple(pb, sw, sh, GDK_INTERP_BILINEAR);
    g_object_unref(pb);
    if (!scaled)
        return NULL;

    int ox = (sw - w) / 2, oy = (sh - h) / 2;
    GdkPixbuf *crop = gdk_pixbuf_new_subpixbuf(scaled, ox, oy, w, h);
    g_object_unref(scaled);
    if (!crop)
        return NULL;

    const guchar *src = gdk_pixbuf_get_pixels(crop);
    int rs = gdk_pixbuf_get_rowstride(crop);
    int nc = gdk_pixbuf_get_n_channels(crop);

    uint32_t *dst = calloc((size_t)w * h, sizeof(uint32_t));
    if (!dst) {
        g_object_unref(crop);
        return NULL;
    }

    for (int y = 0; y < h; ++y) {
        const guchar *row = src + (size_t)y * rs;
        uint32_t *out = dst + (size_t)y * w;
        for (int x = 0; x < w; ++x) {
            guchar r = row[x * nc], g = row[x * nc + 1], b = row[x * nc + 2];
            guchar a = nc == 4 ? row[x * nc + 3] : 255;
            out[x] = ((uint32_t)a << 24) | ((uint32_t)r << 16) | ((uint32_t)g << 8) | b;
        }
    }
    g_object_unref(crop);
    return dst;
}

/* ----------------------------------------------------------------- buffer --- */
static int make_buffer(struct out *out) {
    size_t stride = (size_t)out->px_w * 4;
    out->buf_size = stride * (size_t)out->px_h;

    out->fd = memfd_create("hypr-wallpaper", MFD_CLOEXEC);
    if (out->fd < 0)
        return -1;
    if (ftruncate(out->fd, (off_t)out->buf_size) < 0)
        return -1;

    void *mem = mmap(NULL, out->buf_size, PROT_READ | PROT_WRITE, MAP_SHARED, out->fd, 0);
    if (mem == MAP_FAILED)
        return -1;
    out->pixels = mem;

    out->pool = wl_shm_create_pool(shm, out->fd, (int32_t)out->buf_size);
    out->buffer = wl_shm_pool_create_buffer(out->pool, 0, out->px_w, out->px_h, (int32_t)stride, WL_SHM_FORMAT_ARGB8888);
    return 0;
}

static void commit_frame(struct out *out, double alpha) {
    size_t stride = (size_t)out->px_w * 4;
    uint32_t a = (uint32_t)llround(255.0 * alpha);

    for (int y = 0; y < out->px_h; ++y) {
        const uint32_t *s = out->base + (size_t)y * out->px_w;
        uint32_t *d = out->pixels + (size_t)y * out->px_w;
        for (int x = 0; x < out->px_w; ++x)
            d[x] = (s[x] & 0x00FFFFFFu) | (a << 24);
    }

    wl_surface_attach(out->surface, out->buffer, 0, 0);
    wl_surface_damage_buffer(out->surface, 0, 0, out->px_w, out->px_h);
    wl_surface_commit(out->surface);
    (void)stride;
}

static void now_ms(long *out) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    *out = ts.tv_sec * 1000L + ts.tv_nsec / 1000000L;
}

/* ------------------------------------------------------------------- main --- */
int main(int argc, char **argv) {
    if (argc < 2) {
        fprintf(stderr, "usage: %s <image> [--no-fade] [--fade-ms N]\n", argv[0]);
        return 1;
    }

    const char *image = argv[1];
    int fade_ms = DEFAULT_FADE_MS;
    for (int i = 2; i < argc; ++i) {
        if (!strcmp(argv[i], "--no-fade"))
            fade_ms = 0;
        else if (!strcmp(argv[i], "--fade-ms") && i + 1 < argc)
            fade_ms = atoi(argv[++i]);
    }

    signal(SIGPIPE, SIG_IGN);

    struct wl_display *display = wl_display_connect(NULL);
    if (!display) {
        fprintf(stderr, "hypr-wallpaperd: cannot connect to the Wayland display\n");
        return 2;
    }

    struct wl_registry *reg = wl_display_get_registry(display);
    wl_registry_add_listener(reg, &reg_listener, NULL);
    wl_display_roundtrip(display); /* globals */
    wl_display_roundtrip(display); /* output events */

    if (!compositor || !shm || !layer_shell || n_outputs == 0) {
        fprintf(stderr, "hypr-wallpaperd: missing compositor/shm/layer-shell/output\n");
        return 3;
    }

    /* create a background layer surface per output */
    for (int i = 0; i < n_outputs; ++i) {
        struct out *out = &outs[i];
        if (!out->have_mode || out->px_w <= 0 || out->px_h <= 0) {
            fprintf(stderr, "hypr-wallpaperd: output %s has no usable mode\n", out->name);
            continue;
        }

        out->surface = wl_compositor_create_surface(compositor);
        out->layer   = zwlr_layer_shell_v1_get_layer_surface(layer_shell, out->surface, out->output, ZWLR_LAYER_SHELL_V1_LAYER_BACKGROUND, "hypr-wallpaper");
        // Anchor to all 4 edges with exclusive_zone = -1 so the background
        // spans the entire output (including behind the top bar) and adapts
        // automatically to rotated / transformed monitors (e.g. vertical screens).
        zwlr_layer_surface_v1_set_anchor(out->layer,
            ZWLR_LAYER_SURFACE_V1_ANCHOR_TOP |
            ZWLR_LAYER_SURFACE_V1_ANCHOR_BOTTOM |
            ZWLR_LAYER_SURFACE_V1_ANCHOR_LEFT |
            ZWLR_LAYER_SURFACE_V1_ANCHOR_RIGHT);
        zwlr_layer_surface_v1_set_exclusive_zone(out->layer, -1);
        zwlr_layer_surface_v1_set_margin(out->layer, 0, 0, 0, 0);
        zwlr_layer_surface_v1_set_keyboard_interactivity(out->layer, ZWLR_LAYER_SURFACE_V1_KEYBOARD_INTERACTIVITY_NONE);
        zwlr_layer_surface_v1_set_size(out->layer, 0, 0);
        zwlr_layer_surface_v1_add_listener(out->layer, &ls_listener, out);

        wl_surface_commit(out->surface);
    }
    wl_display_roundtrip(display); /* layer surface configure */

    for (int i = 0; i < n_outputs; ++i) {
        struct out *out = &outs[i];
        if (!out->surface)
            continue;

        /* Fallback if configure didn't provide dimensions: handle rotated monitors */
        if (!out->configured || out->log_w <= 0 || out->log_h <= 0) {
            int is_rotated = (out->transform == 1 || out->transform == 3 || out->transform == 5 || out->transform == 7);
            int base_w = is_rotated ? out->px_h : out->px_w;
            int base_h = is_rotated ? out->px_w : out->px_h;
            out->log_w = out->scale > 0 ? base_w / out->scale : base_w;
            out->log_h = out->scale > 0 ? base_h / out->scale : base_h;
            zwlr_layer_surface_v1_set_size(out->layer, out->log_w, out->log_h);
        }

        int scale = out->scale > 0 ? out->scale : 1;
        out->px_w = out->log_w * scale;
        out->px_h = out->log_h * scale;

        if (scale > 1) {
            wl_surface_set_buffer_scale(out->surface, scale);
        }

        out->base = load_image(image, out->px_w, out->px_h);
        if (!out->base) {
            fprintf(stderr, "hypr-wallpaperd: failed to load %s\n", image);
            return 4;
        }
        if (make_buffer(out) < 0) {
            fprintf(stderr, "hypr-wallpaperd: failed to create a shm buffer\n");
            return 5;
        }
    }

    /* fade in on top of the previous wallpaper */
    long start, now;
    now_ms(&start);
    for (;;) {
        now_ms(&now);
        double t = fade_ms > 0 ? (double)(now - start) / (double)fade_ms : 1.0;
        if (t > 1.0)
            t = 1.0;

        for (int i = 0; i < n_outputs; ++i) {
            struct out *out = &outs[i];
            if (out->surface && out->base)
                commit_frame(out, t);
        }
        wl_display_flush(display);

        if (t >= 1.0)
            break;
        struct timespec ts = {0, 16 * 1000 * 1000};
        nanosleep(&ts, NULL);
    }

    /* the fade is done: retire the previous wallpaper instance */
    const char *rundir = getenv("XDG_RUNTIME_DIR");
    char pidfile[512];
    snprintf(pidfile, sizeof(pidfile), "%s/hypr-wallpaper.pid", rundir ? rundir : "/tmp");

    FILE *f = fopen(pidfile, "r");
    if (f) {
        int oldpid = 0;
        if (fscanf(f, "%d", &oldpid) == 1 && oldpid > 1 && oldpid != getpid())
            kill((pid_t)oldpid, SIGTERM);
        fclose(f);
    }
    f = fopen(pidfile, "w");
    if (f) {
        fprintf(f, "%d\n", (int)getpid());
        fclose(f);
    }

    /* remember which wallpaper is applied, so the picker can start on it */
    char pathfile[512];
    snprintf(pathfile, sizeof(pathfile), "%s/hypr-wallpaper.path", rundir ? rundir : "/tmp");
    f = fopen(pathfile, "w");
    if (f) {
        fprintf(f, "%s\n", image);
        fclose(f);
    }

    /* and keep a copy that survives a reboot, so the wallpaper comes back */
    {
        const char *cache = getenv("XDG_CACHE_HOME");
        char        persistent[512];
        if (cache && *cache)
            snprintf(persistent, sizeof(persistent), "%s/hypr-wallpapers/current", cache);
        else
            snprintf(persistent, sizeof(persistent), "%s/.cache/hypr-wallpapers/current", getenv("HOME") ? getenv("HOME") : "/tmp");
        f = fopen(persistent, "w");
        if (f) {
            fprintf(f, "%s\n", image);
            fclose(f);
        }
    }

    /* keep the wallpaper alive */
    while (wl_display_dispatch(display) != -1) {
    }
    return 0;
}
