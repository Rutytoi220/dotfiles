// hypr-scroll - inject a pointer scroll (wheel) event using the
// wlr-virtual-pointer protocol - the only way a client can make the
// compositor deliver a wheel event.
//
// Usage: hypr-scroll <dx_steps> <dy_steps>
//   dx_steps : horizontal wheel steps (positive = right)
//   dy_steps : vertical wheel steps  (positive = down)
//
// The event is delivered to whatever the seat's pointer focus currently is,
// i.e. to the surface under the *real* cursor.  So the caller should first
// warp the real cursor onto the target (hyprctl dispatch movecursor).
//
// The compositor derives the discrete step count from the axis delta
// (deltaDiscrete = round(delta / 8)) and a wl_fixed is 24.8 fixed point,
// so one discrete step is 8 * 256 = 2048.
#define _GNU_SOURCE
#include <wayland-client.h>
#include "wlr-virtual-pointer-unstable-v1-client-protocol.h"

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

static struct wl_seat *seat;
static struct zwlr_virtual_pointer_manager_v1 *vpm;
static struct zwlr_virtual_pointer_v1 *vptr;

static void reg_global(void *d, struct wl_registry *reg, uint32_t name, const char *iface, uint32_t ver) {
    if (!strcmp(iface, wl_seat_interface.name))
        seat = wl_registry_bind(reg, name, &wl_seat_interface, 1);
    else if (!strcmp(iface, zwlr_virtual_pointer_manager_v1_interface.name))
        vpm = wl_registry_bind(reg, name, &zwlr_virtual_pointer_manager_v1_interface, 2);
}
static void reg_remove(void *d, struct wl_registry *reg, uint32_t name) {}
static const struct wl_registry_listener reg_listener = {reg_global, reg_remove};

static uint32_t now_ms() {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (uint32_t)(ts.tv_sec * 1000L + ts.tv_nsec / 1000000L);
}

int main(int argc, char **argv) {
    if (argc < 3) {
        fprintf(stderr, "usage: %s <dx_steps> <dy_steps>\n", argv[0]);
        return 1;
    }
    int dx = atoi(argv[1]), dy = atoi(argv[2]);

    struct wl_display *dpy = wl_display_connect(NULL);
    if (!dpy) {
        fprintf(stderr, "hypr-scroll: cannot connect to the Wayland display\n");
        return 2;
    }
    struct wl_registry *reg = wl_display_get_registry(dpy);
    wl_registry_add_listener(reg, &reg_listener, NULL);
    wl_display_roundtrip(dpy);

    if (!vpm || !seat) {
        fprintf(stderr, "hypr-scroll: compositor has no wlr-virtual-pointer support\n");
        return 3;
    }

    vptr = zwlr_virtual_pointer_manager_v1_create_virtual_pointer(vpm, seat);
    wl_display_roundtrip(dpy);

    const uint32_t t = now_ms();
    if (dy != 0) {
        zwlr_virtual_pointer_v1_axis(vptr, t, WL_POINTER_AXIS_VERTICAL_SCROLL, (int32_t)(dy * 8 * 256));
        zwlr_virtual_pointer_v1_frame(vptr);
    }
    if (dx != 0) {
        zwlr_virtual_pointer_v1_axis(vptr, t, WL_POINTER_AXIS_HORIZONTAL_SCROLL, (int32_t)(dx * 8 * 256));
        zwlr_virtual_pointer_v1_frame(vptr);
    }
    wl_display_roundtrip(dpy);

    zwlr_virtual_pointer_v1_destroy(vptr);
    wl_display_roundtrip(dpy);
    wl_display_disconnect(dpy);
    return 0;
}
