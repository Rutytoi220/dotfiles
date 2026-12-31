/*
 * hypr-paste - paste the Wayland clipboard into the focused window.
 *
 *   hypr-paste                 read the clipboard and paste it
 *   hypr-paste --keys          only press ctrl+v (let the app paste)
 *   hypr-paste --type "text"   type the given text
 *   hypr-paste --combo ctrl+v  press a key combination
 *   hypr-paste --hold hyper 1000       hold one key
 *   hypr-paste --holdcombo hyper+h 1000  hold a combination (tests keybinds)
 *
 * The text is typed through the wlr-virtual-keyboard protocol, so it does not
 * depend on the application having its own copy of the clipboard in sync.
 */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <poll.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>

#include <wayland-client.h>
#include <xkbcommon/xkbcommon.h>

#include "virtual-keyboard-unstable-v1-client-protocol.h"

static struct wl_display *display;
static struct wl_registry *registry;
static struct wl_seat *seat;
static struct wl_keyboard *keyboard;
static struct wl_data_device_manager *ddm;
static struct zwp_virtual_keyboard_manager_v1 *vk_manager;
static struct zwp_virtual_keyboard_v1 *vk;
static struct xkb_context *xkb_ctx;
static struct xkb_keymap *keymap;

static uint32_t enter_serial;
static int have_keymap;
static int have_enter;

/* ------------------------------------------------------------------ */
/* wl_keyboard                                                          */
/* ------------------------------------------------------------------ */
static void kb_keymap(void *data, struct wl_keyboard *kb, uint32_t format, int32_t fd, uint32_t size) {
    (void)data;
    (void)kb;
    if (format != WL_KEYBOARD_KEYMAP_FORMAT_XKB_V1) {
        close(fd);
        return;
    }
    char *map = mmap(NULL, size, PROT_READ, MAP_PRIVATE, fd, 0);
    if (map != MAP_FAILED) {
        if (xkb_ctx)
            xkb_context_unref(xkb_ctx);
        xkb_ctx = xkb_context_new(0);
        if (xkb_ctx) {
            if (keymap)
                xkb_keymap_unref(keymap);
            keymap = xkb_keymap_new_from_string(xkb_ctx, map, XKB_KEYMAP_FORMAT_TEXT_V1, XKB_KEYMAP_COMPILE_NO_FLAGS);
        }
        munmap(map, size);
    }
    close(fd);
    have_keymap = 1;
}

static void kb_enter(void *data, struct wl_keyboard *kb, uint32_t serial, struct wl_surface *surface, struct wl_array *keys) {
    (void)data;
    (void)kb;
    (void)surface;
    (void)keys;
    enter_serial = serial;
    have_enter = 1;
}

static void kb_leave(void *data, struct wl_keyboard *kb, uint32_t serial, struct wl_surface *surface) {
    (void)data; (void)kb; (void)serial; (void)surface;
}

static void kb_key(void *data, struct wl_keyboard *kb, uint32_t serial, uint32_t time, uint32_t key, uint32_t state) {
    (void)data; (void)kb; (void)serial; (void)time; (void)key; (void)state;
}

static void kb_modifiers(void *data, struct wl_keyboard *kb, uint32_t serial, uint32_t depressed, uint32_t latched, uint32_t locked, uint32_t group) {
    (void)data; (void)kb; (void)serial; (void)depressed; (void)latched; (void)locked; (void)group;
}

static void kb_repeat_info(void *data, struct wl_keyboard *kb, int32_t rate, int32_t delay) {
    (void)data; (void)kb; (void)rate; (void)delay;
}

static const struct wl_keyboard_listener keyboard_listener = {
    .keymap = kb_keymap,
    .enter = kb_enter,
    .leave = kb_leave,
    .key = kb_key,
    .modifiers = kb_modifiers,
    .repeat_info = kb_repeat_info,
};

/* ------------------------------------------------------------------ */
/* wl_seat / wl_registry                                                */
/* ------------------------------------------------------------------ */
static void seat_capabilities(void *data, struct wl_seat *s, uint32_t caps) { (void)data; (void)s; (void)caps; }
static void seat_name(void *data, struct wl_seat *s, const char *name) { (void)data; (void)s; (void)name; }

static const struct wl_seat_listener seat_listener = {
    .capabilities = seat_capabilities,
    .name = seat_name,
};

static void registry_global(void *data, struct wl_registry *reg, uint32_t name, const char *interface, uint32_t version) {
    (void)data;
    if (strcmp(interface, wl_seat_interface.name) == 0 && !seat) {
        seat = wl_registry_bind(reg, name, &wl_seat_interface, 5);
        wl_seat_add_listener(seat, &seat_listener, NULL);
    } else if (strcmp(interface, zwp_virtual_keyboard_manager_v1_interface.name) == 0 && !vk_manager) {
        vk_manager = wl_registry_bind(reg, name, &zwp_virtual_keyboard_manager_v1_interface, 1);
    } else if (strcmp(interface, wl_data_device_manager_interface.name) == 0 && !ddm) {
        ddm = wl_registry_bind(reg, name, &wl_data_device_manager_interface, 3);
    }
}

static void registry_global_remove(void *data, struct wl_registry *reg, uint32_t name) {
    (void)data; (void)reg; (void)name;
}

static const struct wl_registry_listener registry_listener = {
    .global = registry_global,
    .global_remove = registry_global_remove,
};

/* ------------------------------------------------------------------ */
/* virtual keyboard                                                     */
/* ------------------------------------------------------------------ */
static uint32_t now_ms(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (uint32_t)(ts.tv_sec * 1000 + ts.tv_nsec / 1000000);
}

static void key(uint32_t code, uint32_t state) {
    zwp_virtual_keyboard_v1_key(vk, now_ms(), code, state);
}

static void flush(void) {
    wl_display_roundtrip(display);
}

/* The virtual keyboard does not derive modifiers from modifier key events:
 * the protocol wants them in the "mods" request (depressed/latched/locked as
 * a bitmask of xkb modifier indices).  Without this ctrl+a arrives as plain
 * "a" and ctrl+v never pastes. */
static uint32_t mod_bit(const char *name) {
    if (!keymap)
        return 0;
    xkb_mod_index_t idx = xkb_keymap_mod_get_index(keymap, name);
    return idx == XKB_MOD_INVALID ? 0 : (1u << idx);
}

static void set_mods(uint32_t depressed) {
    zwp_virtual_keyboard_v1_modifiers(vk, depressed, 0, 0, 0);
    flush();
}

/* find the keycode that produces a symbol, at level 0 or 1 (shifted)
 *
 * The xkb keymap uses xkb keycodes, which are evdev keycodes + 8.  The
 * virtual keyboard protocol (like wl_keyboard.key) however carries plain
 * evdev keycodes, so the +8 has to be removed here.  Without this every
 * injected key is shifted by eight: ctrl+backspace became "ku" (xkb 37 ->
 * KEY_K, xkb 22 -> KEY_U) and ctrl+v missed the key entirely.
 */
static uint32_t keycode_for(xkb_keysym_t sym, int *needs_shift) {
    *needs_shift = 0;
    if (!keymap)
        return 0;
    for (xkb_keycode_t kc = xkb_keymap_min_keycode(keymap); kc <= xkb_keymap_max_keycode(keymap); kc++) {
        const xkb_keysym_t *syms;
        int n = xkb_keymap_key_get_syms_by_level(keymap, kc, 0, 0, &syms);
        for (int i = 0; i < n; i++)
            if (syms[i] == sym)
                return kc >= 8 ? kc - 8 : 0;
        n = xkb_keymap_key_get_syms_by_level(keymap, kc, 0, 1, &syms);
        for (int i = 0; i < n; i++)
            if (syms[i] == sym) {
                *needs_shift = 1;
                return kc >= 8 ? kc - 8 : 0;
            }
    }
    return 0;
}

static int type_char(char c) {
    xkb_keysym_t sym;
    if (c == '\n')
        sym = XKB_KEY_Return;
    else if (c == '\t')
        sym = XKB_KEY_Tab;
    else
        sym = (xkb_keysym_t)(unsigned char)c;

    int shift = 0;
    uint32_t kc = keycode_for(sym, &shift);
    if (!kc)
        return 0;

    set_mods(shift ? mod_bit("Shift") : 0);
    key(kc, WL_KEYBOARD_KEY_STATE_PRESSED);
    flush();
    key(kc, WL_KEYBOARD_KEY_STATE_RELEASED);
    flush();
    set_mods(0);
    return 1;
}

static int type_text(const char *text) {
    for (const char *p = text; *p; p++) {
        if (!type_char(*p))
            return 0;
        flush();
    }
    return 1;
}

/* named modifiers, so a whole combination can be sent */
static xkb_keysym_t sym_for_name(const char *name) {
    if (!strcasecmp(name, "super")) return XKB_KEY_Super_L;
    if (!strcasecmp(name, "shift")) return XKB_KEY_Shift_L;
    if (!strcasecmp(name, "ctrl"))  return XKB_KEY_Control_L;
    if (!strcasecmp(name, "alt"))   return XKB_KEY_Alt_L;
    if (!strcasecmp(name, "hyper")) return XKB_KEY_Hyper_L;
    if (!strcasecmp(name, "tab"))   return XKB_KEY_Tab;
    if (!strcasecmp(name, "backspace")) return XKB_KEY_BackSpace;
    if (!strcasecmp(name, "delete")) return XKB_KEY_Delete;
    if (!strcasecmp(name, "enter") || !strcasecmp(name, "return")) return XKB_KEY_Return;
    if (!strcasecmp(name, "space")) return XKB_KEY_space;
    if (strlen(name) == 1) return (xkb_keysym_t)(unsigned char)name[0];
    return XKB_KEY_NoSymbol;
}

/* xkb modifier name for a combo token, or NULL when it is a normal key */
static const char *modifier_name(const char *name) {
    if (!strcasecmp(name, "ctrl"))  return "Control";
    if (!strcasecmp(name, "shift")) return "Shift";
    if (!strcasecmp(name, "alt"))   return "Mod1";
    if (!strcasecmp(name, "super")) return "Mod4";
    if (!strcasecmp(name, "hyper")) return "Mod3";
    return NULL;
}

/* Parse a combination like "super+ctrl+h", set the modifier mask, press the
 * non-modifier keys, hold for ms, release, then clear the modifiers. */
static int press_combo_ms(const char *combo, int ms) {
    char buf[128];
    snprintf(buf, sizeof(buf), "%s", combo);
    uint32_t codes[8];
    int n = 0;
    uint32_t mods = 0;
    char *tok = strtok(buf, "+");
    while (tok && n < 8) {
        const char *modname = modifier_name(tok);
        if (modname) {
            mods |= mod_bit(modname);
        } else {
            int dummy;
            uint32_t kc = keycode_for(sym_for_name(tok), &dummy);
            if (!kc) {
                fprintf(stderr, "hypr-paste: no keycode for '%s'\n", tok);
                return 0;
            }
            codes[n++] = kc;
        }
        tok = strtok(NULL, "+");
    }
    if (n == 0)
        return 0;

    set_mods(mods);
    for (int i = 0; i < n; i++) {
        key(codes[i], WL_KEYBOARD_KEY_STATE_PRESSED);
        flush();
    }
    struct timespec ts = { ms / 1000, (ms % 1000) * 1000000L };
    nanosleep(&ts, NULL);
    for (int i = n - 1; i >= 0; i--) {
        key(codes[i], WL_KEYBOARD_KEY_STATE_RELEASED);
        flush();
    }
    set_mods(0);
    return 1;
}

static int press_combo(const char *combo) {
    return press_combo_ms(combo, 50);
}

/* press a combination, hold it for ms milliseconds, then release it again.
 * Used to test hold-to-repeat keybinds (e.g. hyper+h scroll). */
static int press_combo_hold(const char *combo, int ms) {
    return press_combo_ms(combo, ms);
}

/* press a key, hold it for ms milliseconds, release it again */
static int hold_key(const char *text, int ms) {
    int dummy;
    uint32_t kc = 0;
    xkb_keysym_t sym = (xkb_keysym_t)(unsigned char)text[0];
    if (text[0] == '\n')
        sym = XKB_KEY_Return;
    kc = keycode_for(sym, &dummy);
    if (!kc)
        return 0;
    key(kc, WL_KEYBOARD_KEY_STATE_PRESSED);
    flush();
    struct timespec ts = { ms / 1000, (ms % 1000) * 1000000L };
    nanosleep(&ts, NULL);
    key(kc, WL_KEYBOARD_KEY_STATE_RELEASED);
    flush();
    return 1;
}

static int press_ctrl_v(void) {
    int dummy;
    uint32_t v = keycode_for(XKB_KEY_v, &dummy);
    if (!v)
        return 0;

    set_mods(mod_bit("Control"));
    key(v, WL_KEYBOARD_KEY_STATE_PRESSED);
    flush();
    key(v, WL_KEYBOARD_KEY_STATE_RELEASED);
    flush();
    set_mods(0);
    return 1;
}

/* ------------------------------------------------------------------ */
/* clipboard (wl_data_device)                                          */
/* ------------------------------------------------------------------ */
static struct wl_data_device *data_device;
static struct wl_data_offer *clipboard_offer;
static char *clipboard_text;
static size_t clipboard_len;

static int has_utf8;
static int has_plain;

static void offer_offer(void *data, struct wl_data_offer *offer, const char *mime) {
    (void)data;
    if (strcmp(mime, "text/plain;charset=utf-8") == 0 || strcmp(mime, "UTF8_STRING") == 0)
        has_utf8 = 1;
    else if (strcmp(mime, "text/plain") == 0 || strcmp(mime, "text") == 0)
        has_plain = 1;
    if (!clipboard_offer)
        clipboard_offer = offer;
}

static void offer_source_actions(void *data, struct wl_data_offer *offer, uint32_t actions) {
    (void)data; (void)offer; (void)actions;
}
static void offer_action(void *data, struct wl_data_offer *offer, uint32_t action) {
    (void)data; (void)offer; (void)action;
}

static const struct wl_data_offer_listener offer_listener = {
    .offer = offer_offer,
    .source_actions = offer_source_actions,
    .action = offer_action,
};

static void device_data_offer(void *data, struct wl_data_device *device, struct wl_data_offer *offer) {
    (void)data; (void)device;
    wl_data_offer_add_listener(offer, &offer_listener, NULL);
}

static void device_selection(void *data, struct wl_data_device *device, struct wl_data_offer *offer) {
    (void)data; (void)device;
    if (offer)
        wl_data_offer_add_listener(offer, &offer_listener, NULL);
}

static void device_enter(void *data, struct wl_data_device *device, uint32_t serial, struct wl_surface *surface, wl_fixed_t x, wl_fixed_t y, struct wl_data_offer *offer) {
    (void)data; (void)device; (void)serial; (void)surface; (void)x; (void)y; (void)offer;
}
static void device_leave(void *data, struct wl_data_device *device) { (void)data; (void)device; }
static void device_motion(void *data, struct wl_data_device *device, uint32_t time, wl_fixed_t x, wl_fixed_t y) {
    (void)data; (void)device; (void)time; (void)x; (void)y;
}
static void device_drop(void *data, struct wl_data_device *device) { (void)data; (void)device; }

static const struct wl_data_device_listener device_listener = {
    .data_offer = device_data_offer,
    .enter = device_enter,
    .leave = device_leave,
    .motion = device_motion,
    .drop = device_drop,
    .selection = device_selection,
};

/* pull the selection into memory */
static char *read_selection(void) {
    int guard = 0;
    while (!clipboard_offer && guard++ < 200) {
        if (wl_display_dispatch(display) == -1)
            return NULL;
    }
    struct wl_data_offer *offer = clipboard_offer;
    if (!offer)
        return NULL;

    int pipefd[2];
    if (pipe(pipefd) < 0)
        return NULL;

    const char *mime = has_utf8 ? "text/plain;charset=utf-8" : "text/plain";
    wl_data_offer_receive(offer, mime, pipefd[1]);
    close(pipefd[1]);
    wl_display_flush(display);

    size_t cap = 4096, len = 0;
    char *buf = malloc(cap);
    if (!buf) {
        close(pipefd[0]);
        return NULL;
    }
    int idle = 0;
    for (;;) {
        struct pollfd pfd = { .fd = pipefd[0], .events = POLLIN };
        int pr = poll(&pfd, 1, 300);
        if (pr > 0) {
            if (len + 1024 >= cap) {
                cap *= 2;
                char *nb = realloc(buf, cap);
                if (!nb)
                    break;
                buf = nb;
            }
            ssize_t n = read(pipefd[0], buf + len, cap - len - 1);
            if (n <= 0)
                break;                  /* the compositor closed the pipe */
            len += (size_t)n;
            idle = 0;
            continue;
        }
        /* nothing to read: let the compositor make progress, then give up */
        if (wl_display_dispatch_pending(display) < 0)
            break;
        if (++idle > 10)
            break;
    }
    close(pipefd[0]);
    buf[len] = '\0';

    wl_data_offer_destroy(offer);
    clipboard_offer = NULL;
    return buf;
}

/* ------------------------------------------------------------------ */
int main(int argc, char **argv) {
    int mode_keys = 0;
    const char *type_text_arg = NULL;
    const char *hold_text = NULL;
    const char *combo_text = NULL;
    const char *holdcombo_text = NULL;
    int hold_ms = 1000;
    int holdcombo_ms = 1000;

    for (int i = 1; i < argc; i++) {
        if (strcmp(argv[i], "--keys") == 0)
            mode_keys = 1;
        else if (strcmp(argv[i], "--combo") == 0 && i + 1 < argc) {
            combo_text = argv[++i];
        }
        else if (strcmp(argv[i], "--holdcombo") == 0 && i + 2 < argc) {
            holdcombo_text = argv[++i];
            holdcombo_ms = atoi(argv[++i]);
        }
        else if (strcmp(argv[i], "--hold") == 0 && i + 2 < argc) {
            hold_text = argv[++i];
            hold_ms = atoi(argv[++i]);
        }
        else if (strcmp(argv[i], "--type") == 0 && i + 1 < argc)
            type_text_arg = argv[++i];
        else
            type_text_arg = argv[i];
    }

    display = wl_display_connect(NULL);
    if (!display) {
        fprintf(stderr, "hypr-paste: cannot connect to the Wayland display\n");
        return 1;
    }

    registry = wl_display_get_registry(display);
    wl_registry_add_listener(registry, &registry_listener, NULL);
    wl_display_roundtrip(display);

    if (!seat || !vk_manager) {
        fprintf(stderr, "hypr-paste: no virtual keyboard support\n");
        return 1;
    }

    keyboard = wl_seat_get_keyboard(seat);
    wl_keyboard_add_listener(keyboard, &keyboard_listener, NULL);

    /* only the keymap is needed - the "enter" event is not delivered to a
       client that has no surface, and the key request carries no serial */
    int guard = 0;
    while (!have_keymap && guard++ < 200) {
        if (wl_display_dispatch(display) == -1)
            break;
    }
    if (!keymap) {
        fprintf(stderr, "hypr-paste: no keymap received\n");
        return 1;
    }

    vk = zwp_virtual_keyboard_manager_v1_create_virtual_keyboard(vk_manager, seat);
    {
        char *mapstr = xkb_keymap_get_as_string(keymap, XKB_KEYMAP_FORMAT_TEXT_V1);
        if (mapstr) {
            size_t len = strlen(mapstr) + 1;
            int fd = memfd_create("vk-keymap", MFD_CLOEXEC);
            if (fd >= 0) {
                if (write(fd, mapstr, len) == (ssize_t)len) {
                    lseek(fd, 0, SEEK_SET);
                    zwp_virtual_keyboard_v1_keymap(vk, WL_KEYBOARD_KEYMAP_FORMAT_XKB_V1, fd, (uint32_t)len);
                }
                close(fd);
            }
            free(mapstr);
        }
    }
    flush();

    int rc = 0;

    if (combo_text) {
        rc = press_combo(combo_text) ? 0 : 1;
        if (rc)
            fprintf(stderr, "hypr-paste: could not press the combination\n");
    } else if (holdcombo_text) {
        rc = press_combo_hold(holdcombo_text, holdcombo_ms) ? 0 : 1;
        if (rc)
            fprintf(stderr, "hypr-paste: could not hold the combination\n");
    } else if (hold_text) {
        rc = hold_key(hold_text, hold_ms) ? 0 : 1;
        if (rc)
            fprintf(stderr, "hypr-paste: could not hold the key\n");
    } else if (type_text_arg) {
        rc = type_text(type_text_arg) ? 0 : 1;
        if (rc)
            fprintf(stderr, "hypr-paste: could not type the text\n");
    } else if (mode_keys) {
        rc = press_ctrl_v() ? 0 : 1;
        if (rc)
            fprintf(stderr, "hypr-paste: could not press ctrl+v\n");
    } else {
        /* Let the application paste from its own clipboard - that way the
           paste works in browsers and editors too, where the selection is
           owned by the app. */
        rc = press_ctrl_v() ? 0 : 1;
        if (rc)
            fprintf(stderr, "hypr-paste: could not press ctrl+v\n");
    }

    zwp_virtual_keyboard_v1_destroy(vk);
    wl_display_roundtrip(display);
    wl_display_disconnect(display);
    return rc;
}
