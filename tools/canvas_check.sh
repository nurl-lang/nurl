#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
#
# tools/canvas_check.sh — stdlib/canvas.o keeps the contract of canvas.h.
#
# Without a display a window is refused with an answer, not with the end of
# the process, and every other call is then nothing. Where Xvfb is
# installed, a window is opened on a display of the script's own, at a size
# that is scaled up and at one that is not: opening it again is the same
# window, another size is refused, frames are shown (a short one too), and
# it can be closed twice and opened anew. (macOS has the first half only.)
# On Linux the X11 back-end also meets a libX11 of the script's own, whose
# server refuses the window, or has no graphics context for it: no window,
# and the process goes on.
#
# The browser's stdlib/canvas_wasm.c has every function of canvas.h: a
# module that calls one it lacks does not start.
set -euo pipefail
cd "$(dirname "$0")/.."
CC="${CLANG:-clang}"
T="$(mktemp -d)"
XPID=""
trap '[ -z "$XPID" ] || { kill "$XPID" && wait "$XPID"; } 2>/dev/null || true; rm -rf "$T"' EXIT

calls="$(grep -oE '\bnurl_canvas_[a-z_]+\(' stdlib/canvas.h | grep -v 'nurl_canvas_open(w, h)' | sort -u)"
[ "$(wc -l <<< "$calls")" -ge 9 ] || { echo "canvas_check: canvas.h names too few functions: $calls" >&2; exit 1; }
for f in $calls; do
    grep -qE "^(int64_t|void) ${f%(}\\(" stdlib/canvas_wasm.c \
        || { echo "canvas_check: stdlib/canvas_wasm.c has no ${f%(}" >&2; exit 1; }
done

cat > "$T/drive.c" <<'C'
#include "canvas.h"
#include <stdio.h>
#include <stdlib.h>
#define WANT(x) do { if (!(x)) { fprintf(stderr, "canvas_check: not so: %s\n", #x); return 1; } } while (0)
int main(int argc, char **argv) {
    if (argc == 2) {                              /* a server that says no, then yes */
        WANT(nurl_canvas_open(64, 48) == 0);
        WANT(nurl_canvas_should_close() == 0);
        setenv("X_SAYS", "yes", 1);
        WANT(nurl_canvas_open(64, 48) == 1);
        WANT(nurl_canvas_should_close() == 0);
        setenv("X_SAYS", "late", 1);
        nurl_canvas_present(NULL, 0);
        WANT(nurl_canvas_should_close() == 1);
        nurl_canvas_close();
        return 0;
    }
    const int64_t w = argc > 1 ? atoi(argv[1]) : 0, h = argc > 2 ? atoi(argv[2]) : 0;
    int64_t one = 0xFFFF0000;
    /* before a window: nothing */
    nurl_canvas_present(&one, 1);
    nurl_canvas_title("none");
    WANT(nurl_canvas_should_close() == 0);
    WANT(nurl_canvas_mouse_x() == 0 && nurl_canvas_mouse_y() == 0 && nurl_canvas_mouse_btn() == 0);
    nurl_canvas_close();
    WANT(nurl_canvas_open(0, 10) == 0);
    WANT(nurl_canvas_open(10, 5000) == 0);
    if (w == 0) {
        WANT(nurl_canvas_open(64, 48) == 0);      /* no display */
        nurl_canvas_present(&one, 1);
        nurl_canvas_close();
        return 0;
    }
    int64_t *px = malloc((size_t)(w * h) * sizeof *px);
    WANT(px);
    for (int64_t i = 0; i < w * h; i++) px[i] = 0xFF000000 | i;
    for (int round = 0; round < 2; round++) {
        WANT(nurl_canvas_open(w, h) == 1);
        WANT(nurl_canvas_open(w, h) == 1);
        WANT(nurl_canvas_open(w + 1, h) == 0);
        nurl_canvas_title("NURL \xc2\xb7 canvas_check");
        for (int k = 0; k < 5; k++) {
            nurl_canvas_present(px, k == 3 ? 7 : w * h);
            nurl_canvas_sleep(1);
        }
        nurl_canvas_present(NULL, 0);
        WANT(nurl_canvas_should_close() == 0);
        nurl_canvas_close();
        nurl_canvas_close();
    }
    free(px);
    return 0;
}
C
LIBS=""
case "$(uname -s)" in Linux) LIBS="-ldl" ;; esac
[ ! -f stdlib/canvas.sdl2 ] || LIBS="$LIBS $(pkg-config --libs sdl2 2>/dev/null || echo -lSDL2)"
# shellcheck disable=SC2086
"$CC" -O1 -Istdlib "$T/drive.c" stdlib/canvas.o $LIBS -o "$T/drive"

# (SDL2 on a Mac opens a window with no DISPLAY to take away)
if [ "$(uname -s)" != Darwin ] || [ ! -f stdlib/canvas.sdl2 ]; then
    env -u DISPLAY -u WAYLAND_DISPLAY SDL_VIDEODRIVER=x11 "$T/drive" 2>"$T/err" \
        || { cat "$T/err" >&2; exit 1; }
    grep -q '^canvas_open: ' "$T/err" || { echo "canvas_check: no reason was given for a window that did not open" >&2; exit 1; }
fi

if [ "$(uname -s)" = Linux ]; then
    cat > "$T/x11.c" <<'C'
/* libX11 as far as canvas.c knows it, with no server: X_SAYS is what goes
 * wrong. An image owns its pixels, as Xlib's does. */
#include <stdlib.h>
#include <string.h>
typedef unsigned long Id;
typedef int (*OnError)(void *, void *);
static int fatal(void *d, void *e) { (void)d; (void)e; exit(1); }
static OnError on_error = fatal;
static int dpy, gc;
static struct image { char *data; } *img;
static int says(const char *what) { const char *s = getenv("X_SAYS"); return s && !strcmp(s, what); }
OnError XSetErrorHandler(OnError f) { OnError was = on_error; on_error = f ? f : fatal; return was; }
int XSync(void *d, int all) { (void)all; if (says("refused")) on_error(d, 0); return 1; }
void *XOpenDisplay(const char *n) { (void)n; return &dpy; }
int XCloseDisplay(void *d) { (void)d; return 0; }
int XDefaultScreen(void *d) { (void)d; return 0; }
Id XRootWindow(void *d, int s) { (void)d; (void)s; return 1; }
void *XDefaultVisual(void *d, int s) { (void)s; return d; }
int XDefaultDepth(void *d, int s) { (void)d; (void)s; return 24; }
Id XCreateSimpleWindow(void *d, Id r, int x, int y, unsigned w, unsigned h, unsigned b, Id c, Id g) {
    (void)d; (void)r; (void)x; (void)y; (void)w; (void)h; (void)b; (void)c; (void)g; return 2;
}
int XDestroyWindow(void *d, Id w) { (void)w; if (says("refused")) on_error(d, 0); return 1; }
int XSelectInput(void *d, Id w, long m) { (void)d; (void)w; (void)m; return 1; }
void XSetWMNormalHints(void *d, Id w, void *h) { (void)d; (void)w; (void)h; }
Id XInternAtom(void *d, const char *n, int o) { (void)d; (void)n; (void)o; return 3; }
int XSetWMProtocols(void *d, Id w, Id *a, int n) { (void)d; (void)w; (void)a; (void)n; return 1; }
int XChangeProperty(void *d, Id w, Id p, Id t, int f, int m, const unsigned char *b, int n) {
    (void)d; (void)w; (void)p; (void)t; (void)f; (void)m; (void)b; (void)n; return 1;
}
int XStoreName(void *d, Id w, const char *n) { (void)d; (void)w; (void)n; return 1; }
int XMapWindow(void *d, Id w) { (void)d; (void)w; return 1; }
void *XCreateGC(void *d, Id w, Id m, void *v) { (void)d; (void)w; (void)m; (void)v; return says("no gc") ? 0 : &gc; }
int XFreeGC(void *d, void *g) { (void)d; (void)g; return 1; }
void *XCreateImage(void *d, void *v, unsigned p, int f, int o, char *data, unsigned w, unsigned h, int a, int b) {
    (void)d; (void)v; (void)p; (void)f; (void)o; (void)w; (void)h; (void)a; (void)b;
    if (says("no image")) return 0;
    img = malloc(sizeof *img);
    img->data = data;
    return img;
}
int XDestroyImage(void *i) { free(((struct image *)i)->data); free(i); return 1; }
int XPutImage(void *d, Id w, void *g, void *i, int x, int y, int a, int b, unsigned c, unsigned e) {
    (void)w; (void)g; (void)i; (void)x; (void)y; (void)a; (void)b; (void)c; (void)e;
    if (says("late")) on_error(d, 0);
    return 1;
}
int XFlush(void *d) { (void)d; return 1; }
int XPending(void *d) { (void)d; return 0; }
int XNextEvent(void *d, void *e) { (void)d; (void)e; return 0; }
Id XLookupKeysym(void *e, int i) { (void)e; (void)i; return 0; }
C
    "$CC" -O1 -shared -fPIC "$T/x11.c" -o "$T/libX11.so.6"
    "$CC" -O1 -Istdlib "$T/drive.c" stdlib/canvas.c -ldl -o "$T/drive-x11"
    for says in "no gc" "no image" refused; do
        X_SAYS="$says" MALLOC_PERTURB_=165 LD_LIBRARY_PATH="$T" timeout 60 "$T/drive-x11" says 2>"$T/err" \
            || { echo "canvas_check: the X server says: $says" >&2; cat "$T/err" >&2; exit 1; }
        grep -q '^canvas_open: ' "$T/err" || { echo "canvas_check: no reason was given where the X server says: $says" >&2; exit 1; }
    done
fi

if [ "$(uname -s)" != Darwin ] && command -v Xvfb >/dev/null 2>&1; then
    # A number of this process's own. (Not -displayfd: where /tmp/.X11-unix
    # cannot be written, as under WSL, it tries sixty thousand of them.)
    export DISPLAY=":$((100 + $$ % 30000))"
    # (-noreset: else it starts over when its last client leaves, and is not
    # there for the next one)
    Xvfb "$DISPLAY" -screen 0 1280x1024x24 -nolisten tcp -noreset >/dev/null 2>&1 &
    XPID=$!
    up=""
    for _ in $(seq 100); do
        kill -0 "$XPID" 2>/dev/null || break
        # (its socket, not a window of ours: a window that does not open on a
        # display that is there is a fault)
        if [ -S "/tmp/.X11-unix/X${DISPLAY#:}" ] || grep -qs "/tmp/.X11-unix/X${DISPLAY#:}\$" /proc/net/unix; then up=1; break; fi
        sleep 0.1
    done
    if [ -n "$up" ] && [ "$(uname -s)" = Linux ] && ! grep -qs 'libX11\.so\.6' <<< "$(ldconfig -p 2>/dev/null || /sbin/ldconfig -p 2>/dev/null)"; then
        echo "canvas_check: OK, without libX11"
        exit 0
    fi
    if [ -n "$up" ]; then
        for size in "64 48" "640 480"; do
            # shellcheck disable=SC2086
            SDL_VIDEODRIVER=x11 timeout 60 "$T/drive" $size 2>"$T/err" \
                || { echo "canvas_check: a window of $size:" >&2; cat "$T/err" >&2; exit 1; }
        done
        echo "canvas_check: OK, with a window"
        exit 0
    fi
fi
echo "canvas_check: OK, without a display"
