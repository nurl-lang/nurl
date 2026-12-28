/* stdlib/canvas_wasm.c — wasm32-wasi back-end for the NURL canvas API.
 *
 * Compile with:  /opt/wasi-sdk/bin/clang --target=wasm32-wasi \
 *                    -c stdlib/canvas_wasm.c -o stdlib/canvas.wasm.o
 *
 * The entry points (nurl_canvas_open, nurl_canvas_present, …) have the
 * same C signatures as the native SDL2 implementation (canvas.h), so
 * stdlib/ext/canvas.nu sees one uniform API.
 *
 * Implementation: these thunks forward to host-supplied imports under
 * the "canvas" wasm module. The playground's JS side wires those imports
 * to a <canvas> element.
 *
 * The framebuffer is the program's own `( Vec i )` in wasm linear memory.
 * Each present hands the host its address and pixel count; the host reads
 * that memory during the call and keeps nothing. (`open` still passes a
 * framebuffer argument, always 0 now, so hosts written for the earlier
 * protocol — which remembered an address given at open time — keep
 * instantiating; they read the address from present's arguments when
 * given one.)
 *
 * Sleep semantics: `canvas_sleep` is the Asyncify yield point. The
 * wasm module is post-processed with `wasm-opt --asyncify` so the
 * synchronous-looking sleep call actually suspends the module and
 * returns control to the browser's event loop.
 */
#include "canvas.h"
#include <stddef.h>
#include <stdint.h>

/* ── Host-provided imports (module "canvas") ────────────────── */

__attribute__((import_module("canvas"), import_name("open")))
extern void _host_canvas_open(int64_t w, int64_t h, int64_t *fb);

/* Draw `n` pixels from `px` (at most w*h): the host reads them during the
 * call only. */
__attribute__((import_module("canvas"), import_name("present")))
extern void _host_canvas_present(const int64_t *px, int64_t n);

__attribute__((import_module("canvas"), import_name("sleep")))
extern void _host_canvas_sleep(int64_t ms);

__attribute__((import_module("canvas"), import_name("should_close")))
extern int64_t _host_canvas_should_close(void);

__attribute__((import_module("canvas"), import_name("close")))
extern void _host_canvas_close(void);

__attribute__((import_module("canvas"), import_name("mouse_x")))
extern int64_t _host_canvas_mouse_x(void);

__attribute__((import_module("canvas"), import_name("mouse_y")))
extern int64_t _host_canvas_mouse_y(void);

__attribute__((import_module("canvas"), import_name("mouse_btn")))
extern int64_t _host_canvas_mouse_btn(void);

/* ── State ──────────────────────────────────────────────────── */

static int g_open = 0;
static int64_t g_open_w = 0, g_open_h = 0;

/* Asyncify scratch stack. wasm-opt --asyncify needs a chunk of linear
 * memory to unwind/rewind into; the first 8 bytes are (start, end) i32
 * pointers delimiting the rest of the buffer. We allocate it statically
 * here and export its address so the JS driver can use it without
 * needing a malloc export from the wasm module. 4 KiB is comfortably
 * more than any real NURL call stack ever reaches. */
#define NURL_ASYNCIFY_STACK_SIZE 4096
__attribute__((visibility("default")))
int8_t __nurl_asyncify_stack[NURL_ASYNCIFY_STACK_SIZE];

/* Convenience accessor so the JS side can resolve the pointer via a
 * function call rather than reading a WebAssembly.Global. Using a
 * function keeps the ABI stable even if the linker reshuffles data. */
__attribute__((export_name("__nurl_asyncify_stack_ptr")))
int32_t __nurl_asyncify_stack_ptr(void) {
    return (int32_t)(intptr_t)__nurl_asyncify_stack;
}

__attribute__((export_name("__nurl_asyncify_stack_size")))
int32_t __nurl_asyncify_stack_size(void) {
    return (int32_t)NURL_ASYNCIFY_STACK_SIZE;
}

/* ── Public canvas API ──────────────────────────────────────── */

int64_t nurl_canvas_open(int64_t w, int64_t h) {
    /* open already: the same size changes nothing, another is refused
     * (the caller's framebuffer would be laid out for another width) */
    if (g_open) return (w == g_open_w && h == g_open_h) ? 1 : 0;
    if (w <= 0 || h <= 0 || w > 4096 || h > 4096) return 0;
    g_open = 1;
    g_open_w = w;
    g_open_h = h;
    _host_canvas_open(w, h, NULL);
    return 1;
}

void nurl_canvas_present(const int64_t *px, int64_t n) {
    if (!g_open || px == NULL || n <= 0) return;
    _host_canvas_present(px, n);
}

void nurl_canvas_sleep(int64_t ms) {
    if (ms <= 0) return;
    _host_canvas_sleep(ms);                    /* Asyncify yield */
}

/* (A page's canvas has no window to name.) */
void nurl_canvas_title(const char *title) {
    (void)title;
}

int64_t nurl_canvas_should_close(void) {
    return _host_canvas_should_close();
}

void nurl_canvas_close(void) {
    _host_canvas_close();
    g_open = 0;
}

int64_t nurl_canvas_mouse_x(void) {
    if (!g_open) return 0;
    return _host_canvas_mouse_x();
}

int64_t nurl_canvas_mouse_y(void) {
    if (!g_open) return 0;
    return _host_canvas_mouse_y();
}

int64_t nurl_canvas_mouse_btn(void) {
    if (!g_open) return 0;
    return _host_canvas_mouse_btn();
}
