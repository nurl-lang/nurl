/* Copyright (c) 2026 The NURL Project Developers
 * SPDX-License-Identifier: MIT OR Apache-2.0
 *
 * A stand-in for the CUDA driver and NVRTC, for tests/gpu_sim.nu: it has no
 * device, and looks at what nwasm's bridge hands it. A handle that is made up
 * or released, a missing argument, and two calls at once are counted, where
 * the real libraries would go wrong in their own way.
 *
 * What it has seen is read with cuDeviceGet( out, k ):
 *   1  how many calls were bad (0 is what a test wants)
 *   2  how many modules were loaded
 *   3  the last image: the sum of the bytes of an ELF file's sections (only
 *      those that have bytes in it) and segments, or how long a text is
 *   4  how many parameters the last kernel launched had
 *   5  the sum of the first byte of each
 *
 * A kernel's name says how many parameters it has: every digit in it. Each is
 * one byte. The image may say something else. */
#include <stdatomic.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

enum { CTX = 1, MODULE, FUNC, PROG };
struct Obj { int kind; atomic_int live; int params; struct Obj *of, *next; char *text; };

static _Atomic(struct Obj *) all;
static atomic_int bad, inside, loads, last_params;
static atomic_llong last_image, last_sum;
static _Thread_local struct Obj *current[16];
static _Thread_local int depth;

static void enter(void) { if (atomic_fetch_add(&inside, 1)) atomic_fetch_add(&bad, 1); }
static int leave(int rc) { atomic_fetch_sub(&inside, 1); return rc; }
#define ENTER enter()
#define RETURN(rc) return leave(rc)

static struct Obj *make(int kind, struct Obj *of) {
    struct Obj *o = calloc(1, sizeof *o), *head = atomic_load(&all);
    o->kind = kind; o->of = of; atomic_store(&o->live, 1);
    do o->next = head; while (!atomic_compare_exchange_weak(&all, &head, o));
    return o;
}
/* a handle is looked up, never followed: it may be anything */
static struct Obj *known(int kind, void *h) {
    for (struct Obj *o = atomic_load(&all); o; o = o->next)
        if (o == h && o->kind == kind && atomic_load(&o->live)) return o;
    atomic_fetch_add(&bad, 1);
    return 0;
}
static void end(struct Obj *of) {
    atomic_store(&of->live, 0);
    for (struct Obj *o = atomic_load(&all); o; o = o->next)
        if (o->of == of && atomic_load(&o->live)) end(o);
}

int cuInit(unsigned f) { (void)f; ENTER; RETURN(0); }
int cuDeviceGetCount(int *n) { ENTER; *n = 1; RETURN(0); }
int cuDeviceGet(int *d, int k) {
    ENTER;
    *d = k == 1 ? atomic_load(&bad) : k == 2 ? atomic_load(&loads) : k == 3 ? (int)atomic_load(&last_image)
       : k == 4 ? atomic_load(&last_params) : k == 5 ? (int)atomic_load(&last_sum) : 0;
    RETURN(0);
}
int cuDeviceGetName(char *s, int n, int d) { (void)d; ENTER; strncpy(s, "stand-in", (size_t)n); RETURN(0); }
int cuCtxCreate(void **p, unsigned f, int d) {
    (void)f; (void)d; ENTER;
    if (depth == 16) RETURN(2);
    *p = current[depth++] = make(CTX, 0);
    RETURN(0);
}
int cuCtxGetCurrent(void **p) { ENTER; *p = depth ? current[depth - 1] : 0; RETURN(0); }
int cuCtxDestroy(void *c) {
    ENTER;
    struct Obj *o = known(CTX, c);
    if (!o) RETURN(201);
    end(o);
    int n = 0;
    for (int k = 0; k < depth; k++) if (current[k] != o) current[n++] = current[k];
    depth = n;
    RETURN(0);
}
int cuCtxSynchronize(void) { ENTER; RETURN(0); }

static uint64_t rd(const unsigned char *p, int n) { uint64_t x = 0; while (n--) x = x << 8 | p[n]; return x; }
int cuModuleLoadData(void **m, const void *image) {
    const unsigned char *b = image;
    ENTER;
    long long seen = 0;
    if (!memcmp(b, "\177ELF", 4)) {
        const unsigned char *s = b + rd(b + 40, 8);
        for (unsigned k = 0; k < rd(b + 60, 2); k++, s += rd(b + 58, 2))
            if (rd(s + 4, 4) && rd(s + 4, 4) != 8)
                for (uint64_t j = 0; j < rd(s + 32, 8); j++) seen += b[rd(s + 24, 8) + j];
        s = b + rd(b + 32, 8);
        for (unsigned k = 0; k < rd(b + 56, 2); k++, s += rd(b + 54, 2))
            for (uint64_t j = 0; j < rd(s + 32, 8); j++) seen += b[rd(s + 8, 8) + j];
    } else seen = (long long)strlen(image);
    atomic_store(&last_image, seen);
    atomic_fetch_add(&loads, 1);
    *m = make(MODULE, depth ? current[depth - 1] : 0);
    RETURN(0);
}
int cuModuleUnload(void *m) { ENTER; struct Obj *o = known(MODULE, m); if (o) end(o); RETURN(o ? 0 : 201); }
int cuModuleGetFunction(void **f, void *m, const char *name) {
    ENTER;
    struct Obj *o = known(MODULE, m);
    if (!o) RETURN(400);
    struct Obj *fn = make(FUNC, o);
    for (; *name; name++) if (*name >= '0' && *name <= '9') fn->params = fn->params * 10 + *name - '0';
    *f = fn;
    RETURN(0);
}
int cuMemAlloc(uint64_t *p, size_t n) { ENTER; *p = (uint64_t)(uintptr_t)calloc(1, n); RETURN(0); }
int cuMemFree(uint64_t p) { ENTER; free((void *)(uintptr_t)p); RETURN(0); }
int cuMemcpyHtoD(uint64_t d, const void *s, size_t n) { ENTER; memcpy((void *)(uintptr_t)d, s, n); RETURN(0); }
int cuMemcpyDtoH(void *d, uint64_t s, size_t n) { ENTER; memcpy(d, (void *)(uintptr_t)s, n); RETURN(0); }
int cuLaunchKernel(void *f, unsigned gx, unsigned gy, unsigned gz, unsigned bx, unsigned by, unsigned bz,
                   unsigned sh, void *stream, void **params, void **extra) {
    (void)gx; (void)gy; (void)gz; (void)bx; (void)by; (void)bz; (void)sh;
    ENTER;
    struct Obj *o = known(FUNC, f);
    if (!o) RETURN(400);
    if (stream || extra) atomic_fetch_add(&bad, 1);
    long long sum = 0;
    for (int k = 0; k < o->params; k++) {
        if (!params[k]) { atomic_fetch_add(&bad, 1); break; }
        sum += *(const volatile unsigned char *)params[k];
    }
    atomic_store(&last_params, o->params);
    atomic_store(&last_sum, sum);
    RETURN(0);
}

/* the "PTX" of a program is its source, its options and its headers */
int nvrtcCreateProgram(void **p, const char *src, const char *name, int n, const char **headers, const char **as) {
    (void)name; ENTER;
    struct Obj *o = make(PROG, 0);
    o->text = calloc(1, 4096);
    strcat(o->text, src);
    for (int k = 0; k < n; k++) { strcat(o->text, headers[k]); strcat(o->text, as[k]); }
    *p = o;
    RETURN(0);
}
int nvrtcCompileProgram(void *p, int n, const char **opts) {
    ENTER;
    struct Obj *o = known(PROG, p);
    if (!o) RETURN(4);
    for (int k = 0; k < n; k++) strcat(o->text, opts[k]);
    RETURN(0);
}
static int text_of(void *p, size_t *size, char *out) {
    ENTER;
    struct Obj *o = known(PROG, p);
    if (!o) RETURN(4);
    if (size) *size = strlen(o->text) + 1;
    if (out) strcpy(out, o->text);
    RETURN(0);
}
int nvrtcGetPTXSize(void *p, size_t *n) { return text_of(p, n, 0); }
int nvrtcGetPTX(void *p, char *s) { return text_of(p, 0, s); }
int nvrtcGetProgramLogSize(void *p, size_t *n) { return text_of(p, n, 0); }
int nvrtcGetProgramLog(void *p, char *s) { return text_of(p, 0, s); }
int nvrtcDestroyProgram(void **p) {
    ENTER;
    struct Obj *o = known(PROG, *p);
    if (!o) RETURN(4);
    end(o); free(o->text); o->text = 0; *p = 0;
    RETURN(0);
}
