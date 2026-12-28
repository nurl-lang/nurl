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
set -euo pipefail
cd "$(dirname "$0")/.."
CC="${CLANG:-clang}"
T="$(mktemp -d)"
XPID=""
trap '[ -z "$XPID" ] || { kill "$XPID" && wait "$XPID"; } 2>/dev/null || true; rm -rf "$T"' EXIT

cat > "$T/drive.c" <<'C'
#include "canvas.h"
#include <stdio.h>
#include <stdlib.h>
#define WANT(x) do { if (!(x)) { fprintf(stderr, "canvas_check: not so: %s\n", #x); return 1; } } while (0)
int main(int argc, char **argv) {
    if (argc == 2) {                              /* is the display there? */
        if (!nurl_canvas_open(64, 48)) return 1;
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
        if SDL_VIDEODRIVER=x11 "$T/drive" probe 2>/dev/null; then up=1; break; fi
        sleep 0.1
    done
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
