// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
#define _GNU_SOURCE
#include <wayland-client.h>
#include "xdg-shell-client-protocol.h"
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>

static struct wl_compositor *compositor;
static struct wl_shm *shm;
static struct wl_seat *seat;
static struct wl_pointer *pointer;
static struct wl_touch *touch;
static struct wl_keyboard *keyboard;
static struct wl_surface *surface;
static struct wl_display *display;
static struct xdg_wm_base *wm_base;
static struct xdg_surface *xdg_surface;
static struct xdg_toplevel *toplevel;
static int configured;

static void pointer_enter(void *d, struct wl_pointer *p, uint32_t s, struct wl_surface *sf, wl_fixed_t x, wl_fixed_t y) {}
static void pointer_leave(void *d, struct wl_pointer *p, uint32_t s, struct wl_surface *sf) {}
static void pointer_motion(void *d, struct wl_pointer *p, uint32_t t, wl_fixed_t x, wl_fixed_t y) {}
static void pointer_button(void *d, struct wl_pointer *p, uint32_t s, uint32_t t, uint32_t b, uint32_t state) {
    if (state == WL_POINTER_BUTTON_STATE_PRESSED)
        printf("LODOS_INPUT_RX type=pointer x=%d y=%d code=%u\n", wl_fixed_to_int(((wl_fixed_t)0)), 0, b);
    fflush(stdout);
}
static void pointer_axis(void *d, struct wl_pointer *p, uint32_t t, uint32_t a, wl_fixed_t v) {}
static void pointer_frame(void *d, struct wl_pointer *p) {}
static void pointer_axis_source(void *d, struct wl_pointer *p, uint32_t s) {}
static void pointer_axis_stop(void *d, struct wl_pointer *p, uint32_t t, uint32_t a) {}
static void pointer_axis_discrete(void *d, struct wl_pointer *p, uint32_t a, int32_t v) {}
static const struct wl_pointer_listener pointer_listener = { pointer_enter, pointer_leave, pointer_motion, pointer_button, pointer_axis, pointer_frame, pointer_axis_source, pointer_axis_stop, pointer_axis_discrete };

static void touch_down(void *d, struct wl_touch *t, uint32_t s, uint32_t tm, struct wl_surface *sf, int32_t id, wl_fixed_t x, wl_fixed_t y) {
    printf("LODOS_INPUT_RX type=touch x=%d y=%d code=%d\n", wl_fixed_to_int(x), wl_fixed_to_int(y), id); fflush(stdout);
}
static void touch_up(void *d, struct wl_touch *t, uint32_t s, uint32_t tm, int32_t id) {}
static void touch_motion(void *d, struct wl_touch *t, uint32_t tm, int32_t id, wl_fixed_t x, wl_fixed_t y) {}
static void touch_frame(void *d, struct wl_touch *t) {}
static void touch_cancel(void *d, struct wl_touch *t) {}
static void touch_shape(void *d, struct wl_touch *t, int32_t id, wl_fixed_t major, wl_fixed_t minor) {}
static void touch_orientation(void *d, struct wl_touch *t, int32_t id, wl_fixed_t o) {}
static const struct wl_touch_listener touch_listener = { touch_down, touch_up, touch_motion, touch_frame, touch_cancel, touch_shape, touch_orientation };

static void keymap(void *d, struct wl_keyboard *k, uint32_t format, int32_t fd, uint32_t size) { close(fd); }
static void kenter(void *d, struct wl_keyboard *k, uint32_t s, struct wl_surface *sf, struct wl_array *keys) {}
static void kleave(void *d, struct wl_keyboard *k, uint32_t s, struct wl_surface *sf) {}
static void key(void *d, struct wl_keyboard *k, uint32_t s, uint32_t tm, uint32_t code, uint32_t state) {
    if (state == WL_KEYBOARD_KEY_STATE_PRESSED) { printf("LODOS_INPUT_RX type=key x=0 y=0 code=%u\n", code); fflush(stdout); }
}
static void modifiers(void *d, struct wl_keyboard *k, uint32_t s, uint32_t dep, uint32_t lat, uint32_t lock, uint32_t grp) {}
static void repeat(void *d, struct wl_keyboard *k, int32_t rate, int32_t delay) {}
static const struct wl_keyboard_listener keyboard_listener = { keymap, kenter, kleave, key, modifiers, repeat };

static void seat_caps(void *d, struct wl_seat *s, uint32_t caps) {
    if ((caps & WL_SEAT_CAPABILITY_POINTER) && !pointer) { pointer = wl_seat_get_pointer(s); wl_pointer_add_listener(pointer, &pointer_listener, NULL); }
    if ((caps & WL_SEAT_CAPABILITY_TOUCH) && !touch) { touch = wl_seat_get_touch(s); wl_touch_add_listener(touch, &touch_listener, NULL); }
    if ((caps & WL_SEAT_CAPABILITY_KEYBOARD) && !keyboard) { keyboard = wl_seat_get_keyboard(s); wl_keyboard_add_listener(keyboard, &keyboard_listener, NULL); }
}
static void seat_name(void *d, struct wl_seat *s, const char *name) {}
static const struct wl_seat_listener seat_listener = { seat_caps, seat_name };
static void wm_ping(void *d, struct xdg_wm_base *wm, uint32_t serial) { xdg_wm_base_pong(wm, serial); }
static const struct xdg_wm_base_listener wm_listener = { wm_ping };
static void top_configure(void *d, struct xdg_toplevel *top, int32_t w, int32_t h, struct wl_array *states) {}
static void top_close(void *d, struct xdg_toplevel *top) { exit(0); }
static void top_bounds(void *d, struct xdg_toplevel *top, int32_t w, int32_t h) {}
static void top_caps(void *d, struct xdg_toplevel *top, struct wl_array *caps) {}
static const struct xdg_toplevel_listener top_listener = { top_configure, top_close, top_bounds, top_caps };
static void xdg_configure(void *d, struct xdg_surface *xs, uint32_t serial) {
    xdg_surface_ack_configure(xs, serial);
    if (!configured) {
        configured = 1;
        char path[] = "/tmp/lodos-input-shm-XXXXXX";
        int fd = mkstemp(path); unlink(path);
        const int width = 800, height = 600, stride = width * 4, size = stride * height;
        if (fd < 0 || ftruncate(fd, size) < 0) { perror("shm file"); exit(4); }
        void *data = mmap(NULL, size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
        if (data == MAP_FAILED) { perror("mmap"); exit(5); }
        memset(data, 0xff, size);
        struct wl_shm_pool *pool = wl_shm_create_pool(shm, fd, size);
        struct wl_buffer *buffer = wl_shm_pool_create_buffer(pool, 0, width, height, stride, WL_SHM_FORMAT_XRGB8888);
        wl_surface_attach(surface, buffer, 0, 0); wl_surface_damage(surface, 0, 0, width, height); wl_surface_commit(surface);
        wl_display_flush(display);
        close(fd);
        printf("LODOS_INPUT_READY\n"); fflush(stdout);
    }
}
static const struct xdg_surface_listener xdg_surface_listener = { xdg_configure };
static void registry_global(void *d, struct wl_registry *r, uint32_t name, const char *iface, uint32_t version) {
    if (!strcmp(iface, "wl_compositor")) compositor = wl_registry_bind(r, name, &wl_compositor_interface, 4);
    else if (!strcmp(iface, "wl_shm")) shm = wl_registry_bind(r, name, &wl_shm_interface, 1);
    else if (!strcmp(iface, "wl_seat")) { seat = wl_registry_bind(r, name, &wl_seat_interface, version < 7 ? version : 7); wl_seat_add_listener(seat, &seat_listener, NULL); }
    else if (!strcmp(iface, "xdg_wm_base")) { wm_base = wl_registry_bind(r, name, &xdg_wm_base_interface, 1); xdg_wm_base_add_listener(wm_base, &wm_listener, NULL); }
}
static void registry_remove(void *d, struct wl_registry *r, uint32_t name) {}
static const struct wl_registry_listener registry_listener = { registry_global, registry_remove };

int main(void) {
    display = wl_display_connect(NULL);
    if (!display) { perror("wl_display_connect"); return 2; }
    struct wl_registry *registry = wl_display_get_registry(display);
    wl_registry_add_listener(registry, &registry_listener, NULL);
    wl_display_roundtrip(display);
    if (!compositor || !shm || !seat || !wm_base) { fprintf(stderr, "missing compositor/shm/seat/xdg_wm_base\n"); return 3; }
    surface = wl_compositor_create_surface(compositor);
    xdg_surface = xdg_wm_base_get_xdg_surface(wm_base, surface);
    xdg_surface_add_listener(xdg_surface, &xdg_surface_listener, NULL);
    toplevel = xdg_surface_get_toplevel(xdg_surface);
    xdg_toplevel_add_listener(toplevel, &top_listener, NULL);
    xdg_toplevel_set_title(toplevel, "LodOS input probe");
    wl_surface_commit(surface);
    wl_display_roundtrip(display);
    while (wl_display_dispatch(display) >= 0) {}
    return 0;
}
