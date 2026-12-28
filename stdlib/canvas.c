/* stdlib/canvas.c — the native back-ends of the NURL canvas API (canvas.h).
 *
 * One of these shows the window:
 *
 *   SDL2    when built with -DNURL_HAVE_SDL2 -I<sdl2-include> (build.sh and
 *           build.bat do, where they find its headers); link with -lSDL2
 *   Win32   on Windows without SDL2: user32 and gdi32, which every Windows
 *           has; link with -luser32 -lgdi32
 *   X11     on Linux and the BSDs without SDL2: libX11 is loaded when a
 *           window is opened, so neither its headers nor the library are
 *           needed to build a program; link with -ldl where dlopen is there
 *   none    elsewhere (macOS without SDL2): nurl_canvas_open says so and
 *           answers 0
 *
 * A back-end is six functions (be_open … be_sleep) under the state and the
 * rules they share, which are written once. A window that cannot be opened
 * is an answer, never the end of the process: the caller has the terminal,
 * or nothing, to fall back to.
 *
 * Pixel format: 0xAARRGGBB per i64 slot (see canvas.h). The pixels are the
 * program's (a `( Vec i )` of stdlib/ext/canvas.nu); this file only reads
 * them inside nurl_canvas_present.
 */
#include "canvas.h"

#include <stdlib.h>
#include <stdio.h>
#include <string.h>
#include <stdint.h>

/* The window, whichever back-end shows it. */
static int      g_open = 0;
static int      g_w = 0, g_h = 0;    /* the framebuffer's size */
static int      g_scale = 1;         /* window pixels to a framebuffer pixel */
static int32_t *g_rgba = NULL;       /* the last frame, w*h of 0xAARRGGBB */
static int      g_should_close = 0;
static int      g_mx = 0, g_my = 0;  /* the pointer, in framebuffer pixels */
static int      g_btn = 0;           /* the left button is down */
static int      g_click = 0;         /* frames a press is still to be seen in */

#define CANVAS_TITLE "NURL Canvas"

/* The pointer at (x, y) of the window. A button held while the pointer
 * leaves the window still reports it: at the edge, so that a program may
 * index its framebuffer with what it is told. */
static void canvas_pointer(int x, int y) {
    x = x < 0 ? 0 : x / g_scale;
    y = y < 0 ? 0 : y / g_scale;
    g_mx = x < g_w ? x : g_w - 1;
    g_my = y < g_h ? y : g_h - 1;
}

/* The left button went down. A click can begin and end between two frames,
 * so a press is told of until the second frame after it, released or not:
 * whichever way round a program asks and presents, it sees it. */
static void canvas_press(void) {
    g_btn = 1;
    g_click = 2;
}

#if defined(NURL_HAVE_SDL2)
/* ── SDL2 ────────────────────────────────────────────────────────── */

#include <SDL2/SDL.h>

static SDL_Window   *g_win = NULL;
static SDL_Renderer *g_ren = NULL;
static SDL_Texture  *g_tex = NULL;

static void be_close(void) {
    if (g_tex) { SDL_DestroyTexture(g_tex);  g_tex = NULL; }
    if (g_ren) { SDL_DestroyRenderer(g_ren); g_ren = NULL; }
    if (g_win) { SDL_DestroyWindow(g_win);   g_win = NULL; }
    if (SDL_WasInit(SDL_INIT_VIDEO) != 0) SDL_QuitSubSystem(SDL_INIT_VIDEO);
}

static int be_open(void) {
    if (SDL_WasInit(SDL_INIT_VIDEO) == 0 && SDL_Init(SDL_INIT_VIDEO) != 0) {
        fprintf(stderr, "canvas_open: SDL_Init failed: %s\n", SDL_GetError());
        return 0;
    }
    const char *step = "CreateWindow";
    g_win = SDL_CreateWindow(CANVAS_TITLE,
        SDL_WINDOWPOS_CENTERED, SDL_WINDOWPOS_CENTERED,
        g_w * g_scale, g_h * g_scale, SDL_WINDOW_SHOWN);
    if (g_win) {
        step = "CreateRenderer";
        g_ren = SDL_CreateRenderer(g_win, -1, SDL_RENDERER_ACCELERATED | SDL_RENDERER_PRESENTVSYNC);
        if (!g_ren) g_ren = SDL_CreateRenderer(g_win, -1, SDL_RENDERER_SOFTWARE);
    }
    if (g_ren) {
        step = "CreateTexture";
        g_tex = SDL_CreateTexture(g_ren, SDL_PIXELFORMAT_ARGB8888,
                                  SDL_TEXTUREACCESS_STREAMING, g_w, g_h);
    }
    if (!g_tex) {
        fprintf(stderr, "canvas_open: %s failed: %s\n", step, SDL_GetError());
        be_close();
        return 0;
    }
    return 1;
}

static void be_show(void) {
    SDL_UpdateTexture(g_tex, NULL, g_rgba, g_w * (int)sizeof(int32_t));
    SDL_RenderClear(g_ren);
    SDL_RenderCopy(g_ren, g_tex, NULL, NULL);
    SDL_RenderPresent(g_ren);
}

static void be_pump(void) {
    SDL_Event e;
    while (SDL_PollEvent(&e)) {
        if (e.type == SDL_QUIT) g_should_close = 1;
        else if (e.type == SDL_KEYDOWN && e.key.keysym.sym == SDLK_ESCAPE) g_should_close = 1;
        else if (e.type == SDL_MOUSEBUTTONDOWN && e.button.button == SDL_BUTTON_LEFT) canvas_press();
    }
    int x = 0, y = 0;
    Uint32 state = SDL_GetMouseState(&x, &y);
    canvas_pointer(x, y);
    g_btn = (state & SDL_BUTTON(SDL_BUTTON_LEFT)) ? 1 : 0;
}

static void be_title(const char *title) { SDL_SetWindowTitle(g_win, title); }

static void be_sleep(uint32_t ms) { SDL_Delay(ms); }

#elif defined(_WIN32)
/* ── Win32 ───────────────────────────────────────────────────────── */

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>

#ifndef CREATE_WAITABLE_TIMER_HIGH_RESOLUTION
#define CREATE_WAITABLE_TIMER_HIGH_RESOLUTION 0x00000002
#endif

static HWND g_win = NULL;

static void canvas_blit(HDC dc) {
    BITMAPINFO bi;
    memset(&bi, 0, sizeof bi);
    bi.bmiHeader.biSize = sizeof bi.bmiHeader;
    bi.bmiHeader.biWidth = g_w;
    bi.bmiHeader.biHeight = -g_h;            /* the first row is the top one */
    bi.bmiHeader.biPlanes = 1;
    bi.bmiHeader.biBitCount = 32;
    bi.bmiHeader.biCompression = BI_RGB;
    SetStretchBltMode(dc, COLORONCOLOR);
    StretchDIBits(dc, 0, 0, g_w * g_scale, g_h * g_scale, 0, 0, g_w, g_h,
                  g_rgba, &bi, DIB_RGB_COLORS, SRCCOPY);
}

static LRESULT CALLBACK canvas_wndproc(HWND win, UINT msg, WPARAM wp, LPARAM lp) {
    switch (msg) {
    case WM_CLOSE:                           /* the program closes it */
        g_should_close = 1;
        return 0;
    case WM_KEYDOWN:
        if (wp == VK_ESCAPE) g_should_close = 1;
        return 0;
    case WM_LBUTTONDOWN:
        SetCapture(win);
        canvas_press();
        canvas_pointer((short)LOWORD(lp), (short)HIWORD(lp));
        return 0;
    case WM_LBUTTONUP:
        g_btn = 0;
        ReleaseCapture();
        return 0;
    case WM_CAPTURECHANGED:                  /* another window took it */
        g_btn = 0;
        return 0;
    case WM_MOUSEMOVE:
        canvas_pointer((short)LOWORD(lp), (short)HIWORD(lp));
        return 0;
    case WM_ERASEBKGND:
        return 1;
    case WM_PAINT: {
        PAINTSTRUCT ps;
        HDC dc = BeginPaint(win, &ps);
        if (dc && g_rgba) canvas_blit(dc);
        EndPaint(win, &ps);
        return 0;
    }
    }
    return DefWindowProcW(win, msg, wp, lp);
}

static int be_open(void) {
    static ATOM cls = 0;
    HINSTANCE self = GetModuleHandleW(NULL);
    if (!cls) {
        WNDCLASSW wc;
        memset(&wc, 0, sizeof wc);
        wc.lpfnWndProc = canvas_wndproc;
        wc.hInstance = self;
        wc.hCursor = LoadCursorW(NULL, (LPCWSTR)IDC_ARROW);
        wc.lpszClassName = L"NurlCanvas";
        cls = RegisterClassW(&wc);
    }
    /* A window of a fixed size, as the framebuffer's is. */
    const DWORD style = WS_OVERLAPPED | WS_CAPTION | WS_SYSMENU | WS_MINIMIZEBOX;
    RECT r = { 0, 0, g_w * g_scale, g_h * g_scale };
    AdjustWindowRect(&r, style, FALSE);
    if (cls) {
        g_win = CreateWindowExW(0, L"NurlCanvas", L"" CANVAS_TITLE, style,
                                CW_USEDEFAULT, CW_USEDEFAULT, r.right - r.left, r.bottom - r.top,
                                NULL, NULL, self, NULL);
    }
    if (!g_win) {
        fprintf(stderr, "canvas_open: the window could not be created (error %lu)\n",
                (unsigned long)GetLastError());
        return 0;
    }
    ShowWindow(g_win, SW_SHOW);
    UpdateWindow(g_win);
    return 1;
}

static void be_show(void) {
    HDC dc = GetDC(g_win);
    if (!dc) return;
    canvas_blit(dc);
    ReleaseDC(g_win, dc);
}

static void be_pump(void) {
    MSG m;
    while (PeekMessageW(&m, NULL, 0, 0, PM_REMOVE)) {
        if (m.message == WM_QUIT) g_should_close = 1;
        TranslateMessage(&m);
        DispatchMessageW(&m);
    }
}

static void be_title(const char *title) {
    int n = MultiByteToWideChar(CP_UTF8, 0, title, -1, NULL, 0);
    if (n <= 0) return;
    WCHAR *wide = (WCHAR *)malloc((size_t)n * sizeof(WCHAR));
    if (!wide) return;
    MultiByteToWideChar(CP_UTF8, 0, title, -1, wide, n);
    SetWindowTextW(g_win, wide);
    free(wide);
}

static void be_close(void) {
    if (g_win) { DestroyWindow(g_win); g_win = NULL; }
}

/* Sleep() wakes at the system's clock tick, up to 15.6 ms late, which
 * halves the rate of a program that paces itself by 16 ms. */
static void be_sleep(uint32_t ms) {
    HANDLE t = CreateWaitableTimerExW(NULL, NULL, CREATE_WAITABLE_TIMER_HIGH_RESOLUTION,
                                      TIMER_MODIFY_STATE | SYNCHRONIZE);
    if (t) {
        LARGE_INTEGER due;
        due.QuadPart = -10000LL * (LONGLONG)ms;      /* 100 ns, from now */
        BOOL waited = SetWaitableTimer(t, &due, 0, NULL, NULL, FALSE)
                   && WaitForSingleObject(t, INFINITE) == WAIT_OBJECT_0;
        CloseHandle(t);
        if (waited) return;
    }
    Sleep(ms);
}

#elif defined(__unix__) && !defined(__APPLE__)
/* ── X11, loaded when a window is opened ─────────────────────────── */

#include <dlfcn.h>
#include <errno.h>
#include <time.h>

/* What is used of <X11/Xlib.h>, by its fixed ABI: every id is an unsigned
 * long, and every event starts with its type in an int. The three events
 * that are read have these fields in common up to `state`. */
typedef unsigned long XId;
typedef struct {
    int type;
    unsigned long serial;
    int send_event;
    void *display;
    XId window, root, subwindow;
    unsigned long time;
    int x, y, x_root, y_root;
    unsigned int state, button;
} XPointerEvent;
typedef struct {
    int type;
    unsigned long serial;
    int send_event;
    void *display;
    XId window, message_type;
    int format;
    long l[5];
} XClientEvent;
typedef union {
    int type;
    XPointerEvent pointer;
    XClientEvent client;
    long pad[24];                            /* as XEvent is defined */
} XAnyEvent;
typedef struct {
    long flags;
    int x, y, width, height;
    int min_width, min_height, max_width, max_height;
    int rest[9];                             /* increments, aspects, gravity */
} XSize;

enum { X_KEY = 2, X_BUTTON = 4, X_RELEASE = 5, X_MOTION = 6, X_EXPOSE = 12, X_CLIENT = 33 };
#define X_EVENTS ((1L << 0) | (1L << 2) | (1L << 3) | (1L << 6) | (1L << 15))
#define X_ESCAPE 0xff1bUL

typedef int (*XOnError)(void *display, void *error);

#define X_FUNCTIONS(F) \
    F(XOnError, XSetErrorHandler, (XOnError)) \
    F(int, XSync, (void *, int)) \
    F(void *, XOpenDisplay, (const char *)) \
    F(int, XCloseDisplay, (void *)) \
    F(int, XDefaultScreen, (void *)) \
    F(XId, XRootWindow, (void *, int)) \
    F(void *, XDefaultVisual, (void *, int)) \
    F(int, XDefaultDepth, (void *, int)) \
    F(XId, XCreateSimpleWindow, (void *, XId, int, int, unsigned, unsigned, unsigned, unsigned long, unsigned long)) \
    F(int, XDestroyWindow, (void *, XId)) \
    F(int, XSelectInput, (void *, XId, long)) \
    F(void, XSetWMNormalHints, (void *, XId, XSize *)) \
    F(XId, XInternAtom, (void *, const char *, int)) \
    F(int, XSetWMProtocols, (void *, XId, XId *, int)) \
    F(int, XChangeProperty, (void *, XId, XId, XId, int, int, const unsigned char *, int)) \
    F(int, XStoreName, (void *, XId, const char *)) \
    F(int, XMapWindow, (void *, XId)) \
    F(void *, XCreateGC, (void *, XId, unsigned long, void *)) \
    F(int, XFreeGC, (void *, void *)) \
    F(void *, XCreateImage, (void *, void *, unsigned, int, int, char *, unsigned, unsigned, int, int)) \
    F(int, XDestroyImage, (void *)) \
    F(int, XPutImage, (void *, XId, void *, void *, int, int, int, int, unsigned, unsigned)) \
    F(int, XFlush, (void *)) \
    F(int, XPending, (void *)) \
    F(int, XNextEvent, (void *, XAnyEvent *)) \
    F(XId, XLookupKeysym, (void *, int))

#define X_POINTER(ret, name, args) static ret (*p_##name) args = NULL;
X_FUNCTIONS(X_POINTER)
#undef X_POINTER

static void    *g_dpy = NULL;
static XId      g_win = 0;
static void    *g_gc = NULL;
static void    *g_img = NULL;                /* owns g_big */
static int32_t *g_big = NULL;                /* the frame at the window's size */
static XId      g_wm_delete = 0;
static int      g_refused = 0;               /* the server refused a request */
static XOnError g_on_error = NULL;           /* whom errors went to before */

/* A request the server refuses is told of later, and Xlib's own answer is
 * to end the process. Here it is a window that did not open, or one that
 * should close. The errors of another library's display stay its own. */
static int canvas_x11_error(void *display, void *error) {
    if (display != g_dpy) return g_on_error ? g_on_error(display, error) : 0;
    g_refused = g_should_close = 1;
    return 0;
}

/* libX11, once. 1: every function is there. */
static int canvas_x11(void) {
    static void *lib = NULL;
    if (lib) return 1;
    void *l = dlopen("libX11.so.6", RTLD_NOW | RTLD_LOCAL);
    if (!l) l = dlopen("libX11.so", RTLD_NOW | RTLD_LOCAL);      /* the BSDs */
    if (!l) {
        fprintf(stderr, "canvas_open: no libX11 on this machine (%s)\n", dlerror());
        return 0;
    }
#define X_FIND(ret, name, args) \
    *(void **)(&p_##name) = dlsym(l, #name); \
    if (!p_##name) { fprintf(stderr, "canvas_open: libX11 has no %s\n", #name); dlclose(l); return 0; }
    X_FUNCTIONS(X_FIND)
#undef X_FIND
    lib = l;
    g_on_error = p_XSetErrorHandler(canvas_x11_error);
    return 1;
}

static void be_close(void) {
    if (!g_dpy) return;
    if (g_img) p_XDestroyImage(g_img);       /* and g_big with it */
    if (g_gc)  p_XFreeGC(g_dpy, g_gc);
    if (g_win) p_XDestroyWindow(g_dpy, g_win);
    p_XCloseDisplay(g_dpy);
    g_dpy = g_gc = g_img = NULL;
    g_big = NULL;
    g_win = 0;
}

static void be_title(const char *title) {
    /* The UTF-8 name every window manager of today reads, and the old one. */
    p_XStoreName(g_dpy, g_win, title);
    p_XChangeProperty(g_dpy, g_win, p_XInternAtom(g_dpy, "_NET_WM_NAME", 0),
                      p_XInternAtom(g_dpy, "UTF8_STRING", 0), 8, 0 /* replace */,
                      (const unsigned char *)title, (int)strlen(title));
    p_XFlush(g_dpy);
}

static int be_open(void) {
    if (!canvas_x11()) return 0;
    g_dpy = p_XOpenDisplay(NULL);
    if (!g_dpy) {
        const char *d = getenv("DISPLAY");
        fprintf(stderr, "canvas_open: no X display (DISPLAY is %s)\n", d && *d ? d : "not set");
        return 0;
    }
    g_refused = 0;
    const int scr = p_XDefaultScreen(g_dpy);
    const int depth = p_XDefaultDepth(g_dpy, scr);
    if (depth != 24 && depth != 32) {
        fprintf(stderr, "canvas_open: the X display shows %d bits a pixel, not 24\n", depth);
        be_close();
        return 0;
    }
    const int w = g_w * g_scale, h = g_h * g_scale;
    g_win = p_XCreateSimpleWindow(g_dpy, p_XRootWindow(g_dpy, scr), 0, 0,
                                  (unsigned)w, (unsigned)h, 0, 0, 0);
    p_XSelectInput(g_dpy, g_win, X_EVENTS);
    XSize size;                              /* a fixed size: smallest = largest */
    memset(&size, 0, sizeof size);
    size.flags = (1L << 4) | (1L << 5);
    size.min_width = size.max_width = w;
    size.min_height = size.max_height = h;
    p_XSetWMNormalHints(g_dpy, g_win, &size);
    g_wm_delete = p_XInternAtom(g_dpy, "WM_DELETE_WINDOW", 0);
    p_XSetWMProtocols(g_dpy, g_win, &g_wm_delete, 1);
    be_title(CANVAS_TITLE);
    g_gc = p_XCreateGC(g_dpy, g_win, 0, NULL);
    g_big = (int32_t *)calloc((size_t)w * (size_t)h, sizeof(int32_t));
    if (g_big) {
        g_img = p_XCreateImage(g_dpy, p_XDefaultVisual(g_dpy, scr), (unsigned)depth,
                               2 /* ZPixmap */, 0, (char *)g_big, (unsigned)w, (unsigned)h,
                               32, w * (int)sizeof(int32_t));
    }
    if (!g_gc || !g_img) {
        fprintf(stderr, "canvas_open: the X window's picture could not be made\n");
        if (!g_img) free(g_big);
        be_close();
        return 0;
    }
    p_XMapWindow(g_dpy, g_win);
    p_XSync(g_dpy, 0);                       /* every answer is in after this */
    if (g_refused) {
        fprintf(stderr, "canvas_open: the X server refused the window\n");
        be_close();
        return 0;
    }
    return 1;
}

static void canvas_put(void) {
    p_XPutImage(g_dpy, g_win, g_gc, g_img, 0, 0, 0, 0,
                (unsigned)(g_w * g_scale), (unsigned)(g_h * g_scale));
    p_XFlush(g_dpy);
}

static void be_show(void) {
    const size_t w = (size_t)g_w * (size_t)g_scale;
    if (g_scale == 1) {
        memcpy(g_big, g_rgba, w * (size_t)g_h * sizeof(int32_t));
    } else {
        for (int y = 0; y < g_h; y++) {
            int32_t *row = g_big + (size_t)y * (size_t)g_scale * w;
            const int32_t *src = g_rgba + (size_t)y * (size_t)g_w;
            for (size_t x = 0; x < w; x++) row[x] = src[x / (size_t)g_scale];
            for (int k = 1; k < g_scale; k++) memcpy(row + (size_t)k * w, row, w * sizeof(int32_t));
        }
    }
    canvas_put();
}

static void be_pump(void) {
    while (p_XPending(g_dpy) > 0) {
        XAnyEvent e;
        p_XNextEvent(g_dpy, &e);
        switch (e.type) {
        case X_KEY:
            if (p_XLookupKeysym(&e, 0) == X_ESCAPE) g_should_close = 1;
            break;
        case X_BUTTON:
        case X_RELEASE:
            canvas_pointer(e.pointer.x, e.pointer.y);
            if (e.pointer.button == 1) {
                if (e.type == X_BUTTON) canvas_press();
                else g_btn = 0;
            }
            break;
        case X_MOTION:
            canvas_pointer(e.pointer.x, e.pointer.y);
            break;
        case X_EXPOSE:
            canvas_put();
            break;
        case X_CLIENT:
            if ((XId)e.client.l[0] == g_wm_delete) g_should_close = 1;
            break;
        }
    }
}

static void be_sleep(uint32_t ms) {
    struct timespec t = { (time_t)(ms / 1000), (long)(ms % 1000) * 1000000L };
    while (nanosleep(&t, &t) != 0 && errno == EINTR) { }
}

#else
/* ── No back-end ─────────────────────────────────────────────────── */

#include <errno.h>
#include <time.h>

static int be_open(void) {
    fprintf(stderr,
        "canvas_open: this build has no window back-end. Install SDL2\n"
        "             (`brew install sdl2`) and run build.sh again.\n");
    return 0;
}
static void be_show(void) { }
static void be_pump(void) { }
static void be_title(const char *title) { (void)title; }
static void be_close(void) { }
static void be_sleep(uint32_t ms) {
    struct timespec t = { (time_t)(ms / 1000), (long)(ms % 1000) * 1000000L };
    while (nanosleep(&t, &t) != 0 && errno == EINTR) { }
}

#endif

/* ── The API (canvas.h) ──────────────────────────────────────────── */

int64_t nurl_canvas_open(int64_t w, int64_t h) {
    if (g_open) {
        /* Open already: the same size changes nothing; another size is
         * refused, as the caller's framebuffer would be laid out for a
         * width the window does not have. */
        return (w == g_w && h == g_h) ? 1 : 0;
    }
    if (w <= 0 || h <= 0 || w > 4096 || h > 4096) {
        fprintf(stderr, "canvas_open: invalid dimensions %lldx%lld\n",
                (long long)w, (long long)h);
        return 0;
    }
    g_rgba = (int32_t *)calloc((size_t)(w * h), sizeof(int32_t));
    if (!g_rgba) {
        fprintf(stderr, "canvas_open: no memory for %lldx%lld pixels\n",
                (long long)w, (long long)h);
        return 0;
    }
    g_w = (int)w;
    g_h = (int)h;
    /* Scale up small framebuffers so tiny pixel demos are visible. */
    g_scale = 1;
    while (w * g_scale < 400 && h * g_scale < 400 && g_scale < 8) g_scale++;
    g_should_close = 0;
    g_mx = g_my = g_btn = g_click = 0;
    g_open = be_open();
    if (!g_open) {
        free(g_rgba);
        g_rgba = NULL;
        g_w = g_h = 0;
        g_should_close = 0;
    }
    return g_open;
}

void nurl_canvas_present(const int64_t *px, int64_t n) {
    if (!g_open) return;
    /* Narrow the program's int64 pixels to int32 ARGB — at most w*h of
     * them, and never past the `n` the program handed over. */
    const size_t total = (size_t)g_w * (size_t)g_h;
    const size_t m = (px == NULL || n <= 0) ? 0
                   : ((size_t)n < total ? (size_t)n : total);
    for (size_t i = 0; i < m; i++) g_rgba[i] = (int32_t)(px[i] & 0xFFFFFFFFLL);
    if (g_click > 0) g_click--;
    be_show();
    be_pump();   /* so the close button and Escape register */
}

void nurl_canvas_title(const char *title) {
    if (g_open && title) be_title(title);
}

void nurl_canvas_sleep(int64_t ms) {
    if (ms <= 0) return;
    be_sleep(ms > 0x7FFFFFFF ? 0x7FFFFFFFu : (uint32_t)ms);
}

int64_t nurl_canvas_should_close(void) {
    /* Also pump here: callers who loop on this without presenting still
     * get the close signals. */
    if (g_open) be_pump();
    return g_should_close;
}

int64_t nurl_canvas_mouse_x(void)   { return g_open ? g_mx : 0; }
int64_t nurl_canvas_mouse_y(void)   { return g_open ? g_my : 0; }
int64_t nurl_canvas_mouse_btn(void) { return g_open && (g_btn || g_click); }

void nurl_canvas_close(void) {
    if (!g_open) return;
    be_close();
    g_open = 0;
    free(g_rgba);
    g_rgba = NULL;
    g_w = g_h = 0;
    g_should_close = 0;
}
