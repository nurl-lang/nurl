/* stdlib/canvas.h — NURL pixel-canvas host API
 *
 * The host side of stdlib/ext/canvas.nu. NURL programs do not call these
 * functions: they import stdlib/ext/canvas.nu, whose safe wrappers
 * (canvas_open, canvas_present, …) are the only callers. Two back-ends
 * implement this contract:
 *
 *   - stdlib/canvas.c         a native window: SDL2 where the toolchain was
 *                             built with it, else Win32 or X11
 *   - stdlib/canvas_wasm.c    forwards to JS imports (browser playground)
 *
 * The framebuffer belongs to the program, not to the host: it is an
 * ordinary NURL `( Vec i )` that the program writes with bounds-checked
 * stores, and the host only reads it for the duration of one
 * nurl_canvas_present call. The host never hands memory out and never
 * keeps a pointer it was given, so nothing the program holds can dangle
 * when the window closes.
 *
 * Pixel format: each pixel is one int64_t whose low 32 bits are an
 * ARGB8888 value (0xAARRGGBB). The high 32 bits are ignored. Using i64
 * instead of i32 wastes 4 bytes/pixel but lets NURL's i64-centric type
 * system hold the framebuffer as a `( Vec i )`. Row-major: pixel (x, y)
 * is element y*w + x.
 *
 * Lifecycle:
 *     nurl_canvas_open(w, h)          // show the window/canvas
 *     loop:
 *         the program draws into its own w*h buffer
 *         nurl_canvas_present(px, n)  // copy it to the visible surface
 *         nurl_canvas_sleep(ms)       // frame pacing; yields to host
 *         if nurl_canvas_should_close(): break
 *     nurl_canvas_close()
 */
#ifndef NURL_CANVAS_H
#define NURL_CANVAS_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* Open a window `w` × `h` pixels (1..4096 each). Returns 1 on success,
 * 0 with the reason on standard error when it cannot be opened (bad size,
 * no display); a caller may go on without one. Opening an
 * already open canvas with its own size returns 1 and changes nothing;
 * with another size it returns 0 (the window is not resized). */
int64_t nurl_canvas_open(int64_t w, int64_t h);

/* Copy `n` pixels starting at `px` to the visible window/canvas surface
 * (at most w*h of them; pixels past `n` keep what they showed). `px` is
 * read during the call only and never kept. Also pumps the host event
 * queue, so close-events are observed here. No-op before open. */
void nurl_canvas_present(const int64_t *px, int64_t n);

/* Sleep approximately `ms` milliseconds. A native build waits;
 * in wasm this yields through a JS-side timer so the event loop can
 * redraw. Programs that skip the sleep will hang the browser. */
void nurl_canvas_sleep(int64_t ms);

/* Returns non-zero if the user requested the window to close (clicked
 * the X, pressed Escape, or in the browser pressed the Stop button). */
int64_t nurl_canvas_should_close(void);

/* Name the window: UTF-8, read during the call only. Nothing before open,
 * and nothing where the host has no window of its own (the browser). */
void nurl_canvas_title(const char *title);

/* Tear down the window. Safe to call even if the canvas was never
 * opened or is already closed. */
void nurl_canvas_close(void);

/* Mouse state queried at the time of the call. Coordinates are in
 * framebuffer pixels (i.e. already descaled from any window upscale
 * factor applied by nurl_canvas_open). Always a pixel of
 * the framebuffer: with the cursor outside the window, the last known
 * place or the edge. Returns 0 before open. */
int64_t nurl_canvas_mouse_x(void);
int64_t nurl_canvas_mouse_y(void);

/* Returns 1 while the left mouse button is held down, 0 otherwise. A click
 * that began and ended between two frames is told of too (natively), in
 * the frame after it. */
int64_t nurl_canvas_mouse_btn(void);

#ifdef __cplusplus
}
#endif
#endif /* NURL_CANVAS_H */
