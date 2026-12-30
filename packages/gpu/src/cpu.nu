// packages/gpu/src/cpu.nu — a CPU backend for packages/gpu.
//
// Runs the very same CUDA-C kernels the CUDA backend does, but on the host:
// each kernel source is wrapped in a CUDA-compatibility shim (blockIdx /
// threadIdx / blockDim / gridDim as thread-locals, `__global__` etc. as
// no-op macros) plus a generated grid-loop entry point, compiled to a shared
// object by the system C++ compiler, dlopen'd, and run — with OpenMP
// parallelising the grid across cores. `gpu_launch`'s void** argument array
// is byte-for-byte what CUDA passes, so the generated wrapper just casts each
// slot per the kernel's parameter type: no change to the neutral surface.
//
// This makes an onnx/YOLOE model runnable with no GPU at all (see gpu.nu's
// backend fallback). The only host requirement is a C++ compiler on PATH —
// the CPU analogue of NVRTC: $CXX, else `c++` (POSIX) or `clang++`
// (Windows, where the object is a DLL that exports __cpu_launch and the
// libomp.dll beside clang runs its OpenMP).

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/path.nu`
$ `stdlib/std/hash.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/sysinfo.nu`

// The C ABI's `int`s are i32: on x86-64 an i64 in their place happens to
// work, but a wasm32 module that declares dlopen(…, i64) is INVALID — the
// call's operand type must match wasi-libc's signature, so every wasm
// build that linked this file failed to compile in the browser.
& `c` @ dlopen in s path i32 flags → *u

& `c` @ dlsym *u handle in s name → *u

& `c` @ dlclose *u handle → i32

& `c` @ system in s cmd → i32

& `c` @ nurl_peek_i32 in *u base i idx → i32

& `c` @ nurl_poke_i32 *u base i idx i32 val → v

& `c` @ nurl_cpu_launch *u fn *u params i grid i block → v

// The float transcendentals every kernel calls, the same bits on every
// host: pushed after the shim and before the kernels, in the
// JIT backend (with __cpu_detmath_cxx) and the static one.
@ cpu_detmath → s {
    ^ `// ── Deterministic float transcendentals (agora #548) ───────────────
// A kernel's expf / logf / powf / sinf / cosf / tanhf / erff / log1pf
// come from here, not the host libm: glibc, UCRT and macOS's libm round
// them differently, so the same kernel gave other bits on another OS.
// Each is computed in double with IEEE + - * / only (no fma: the backend
// builds with -ffp-contract=off, and no libm call), to a relative error
// near 1e-16, and rounded once to float: the same bits on every host, and
// the correctly rounded float in all but the rarest midpoint cases.
#include <stdint.h>
#include <string.h>
static inline uint64_t __nm_bits(double d) { uint64_t u; memcpy(&u, &d, 8); return u; }
static inline double __nm_from(uint64_t u) { double d; memcpy(&d, &u, 8); return d; }
static inline uint32_t __nm_fbits(float f) { uint32_t u; memcpy(&u, &f, 4); return u; }
static inline float __nm_ffrom(uint32_t u) { float f; memcpy(&f, &u, 4); return f; }
// 2^k for k in [-1022, 1023], exact.
static inline double __nm_pow2(int k) { return __nm_from((uint64_t)(k + 1023) << 52); }
// Nearest integer of |t| < 2^51 (ties to even), by the 1.5*2^52 shift.
static inline double __nm_rint(double t) { const double s = 0x1.8p52; return (t + s) - s; }

// e^x for |x| <= 104 (k = round(x/ln2) fits [-151, 151]).
static inline double __nm_exp(double x) {
    const double ln2hi = 0x1.62e42fee00000p-1, ln2lo = 0x1.a39ef35793c76p-33;
    double kd = __nm_rint(x * 0x1.71547652b82fep0);
    double r = (x - kd * ln2hi) - kd * ln2lo;
    double p = 0x1.6124613a86d09p-33;
    p = p * r + 0x1.1eed8eff8d898p-29;
    p = p * r + 0x1.ae64567f544e4p-26;
    p = p * r + 0x1.27e4fb7789f5cp-22;
    p = p * r + 0x1.71de3a556c734p-19;
    p = p * r + 0x1.a01a01a01a01ap-16;
    p = p * r + 0x1.a01a01a01a01ap-13;
    p = p * r + 0x1.6c16c16c16c17p-10;
    p = p * r + 0x1.1111111111111p-7;
    p = p * r + 0x1.5555555555555p-5;
    p = p * r + 0x1.5555555555555p-3;
    p = p * r + 0.5;
    p = p * r + 1.0;
    p = p * r + 1.0;
    return p * __nm_pow2((int)kd);
}
// e^t - 1, accurate near 0, for |t| <= 104.
static inline double __nm_expm1(double t) {
    if (t > 0.34 || t < -0.34) return __nm_exp(t) - 1.0;
    // t + t^2 (1/2! + t/3! + ... + t^15/17!): |t| <= 0.34 leaves 1e-24.
    double p = 0x1.952c77030ad4ap-49;
    p = p * t + 0x1.ae7f3e733b81fp-45;
    p = p * t + 0x1.ae7f3e733b81fp-41;
    p = p * t + 0x1.93974a8c07c9dp-37;
    p = p * t + 0x1.6124613a86d09p-33;
    p = p * t + 0x1.1eed8eff8d898p-29;
    p = p * t + 0x1.ae64567f544e4p-26;
    p = p * t + 0x1.27e4fb7789f5cp-22;
    p = p * t + 0x1.71de3a556c734p-19;
    p = p * t + 0x1.a01a01a01a01ap-16;
    p = p * t + 0x1.a01a01a01a01ap-13;
    p = p * t + 0x1.6c16c16c16c17p-10;
    p = p * t + 0x1.1111111111111p-7;
    p = p * t + 0x1.5555555555555p-5;
    p = p * t + 0x1.5555555555555p-3;
    p = p * t + 0.5;
    return t + (t * t) * p;
}
// log(x) for a positive, finite, normal double x.
static inline double __nm_log(double x) {
    uint64_t u = __nm_bits(x);
    int e = (int)(u >> 52) - 1023;
    double m = __nm_from((u & 0x000fffffffffffffULL) | 0x3ff0000000000000ULL);
    if (m > 0x1.6a09e667f3bcdp0) { m = m * 0.5; e = e + 1; }
    double f = m - 1.0;
    double s = f / (2.0 + f);
    double z = s * s;
    double p = 1.0 / 25.0;
    p = p * z + 1.0 / 23.0;
    p = p * z + 1.0 / 21.0;
    p = p * z + 1.0 / 19.0;
    p = p * z + 1.0 / 17.0;
    p = p * z + 1.0 / 15.0;
    p = p * z + 1.0 / 13.0;
    p = p * z + 1.0 / 11.0;
    p = p * z + 1.0 / 9.0;
    p = p * z + 1.0 / 7.0;
    p = p * z + 1.0 / 5.0;
    p = p * z + 1.0 / 3.0;
    // log m = 2 atanh s = 2 s (1 + z/3 + z^2/5 + ...), f - s f = 2 s.
    double lm = (s + s) + (s + s) * (z * p);
    return (double)e * 0x1.62e42fefa39efp-1 + lm;
}

static inline float __nurl_expf(float x) {
    if (x != x) return x;
    if (x > 0x1.62e42ep6f) return __nm_ffrom(0x7f800000u);
    if (x < -0x1.9fe368p6f) return 0.0f;
    return (float)__nm_exp((double)x);
}
static inline float __nurl_logf(float x) {
    if (x != x) return x;
    if (x < 0.0f) return __nm_ffrom(0x7fc00000u);
    if (x == 0.0f) return -__nm_ffrom(0x7f800000u);
    if (x == __nm_ffrom(0x7f800000u)) return x;
    return (float)__nm_log((double)x);
}
static inline float __nurl_log1pf(float x) {
    if (x != x) return x;
    if (x < -1.0f) return __nm_ffrom(0x7fc00000u);
    if (x == -1.0f) return -__nm_ffrom(0x7f800000u);
    if (x == __nm_ffrom(0x7f800000u)) return x;
    double d = (double)x;
    // 1 + x is exact in double for |x| >= 2^-29; below, log1p x = x - x^2/2.
    if (d < 0x1p-29 && d > -0x1p-29) return (float)(d - d * d * 0.5);
    return (float)__nm_log(1.0 + d);
}
static inline float __nurl_tanhf(float x) {
    if (x != x) return x;
    if (x > 10.0f) return 1.0f;
    if (x < -10.0f) return -1.0f;
    double d = (double)x;
    double e = __nm_expm1(d + d);
    return (float)(e / (e + 2.0));
}
static inline float __nurl_erff(float x) {
    if (x != x) return x;
    if (x >= 4.0f) return 1.0f;
    if (x <= -4.0f) return -1.0f;
    // erf x = 2/sqrt(pi) sum (-1)^n x^(2n+1) / (n! (2n+1)): the largest
    // term below |x| = 4 is ~1e5, so the sum keeps ~1e-11 absolute.
    double d = (double)x, z = d * d, term = d, sum = d;
    for (int n = 1; n < 80; n++) {
        term = -term * z / (double)n;
        double add = term / (double)(2 * n + 1);
        sum = sum + add;
        if (add < 1e-19 && add > -1e-19) break;
    }
    return (float)(sum * 0x1.20dd750429b6dp0);
}

// 64 bits of 2/pi from bit index k0 on (bit k weighs 2^-k; k <= 0 is 0),
// out of its 24-bit chunks.
static inline uint64_t __nm_2opi64(int k0) {
    static const uint32_t c[] = {
        0xA2F983, 0x6E4E44, 0x1529FC, 0x2757D1, 0xF534DD, 0xC0DB62,
        0x95993C, 0x439041, 0xFE5163, 0xABDEBB, 0xC561B7, 0x246E3A,
        0x424DD2, 0xE00649, 0x2EEA09, 0xD1921C };
    int b = k0 - 1;
    int ci = b >= 0 ? b / 24 : -((-b + 23) / 24);
    int off = b - 24 * ci;
    uint64_t w[4];
    for (int j = 0; j < 4; j++) { int i = ci + j; w[j] = i >= 0 ? c[i] : 0u; }
    // The 96 bits w0 w1 w2 w3 as hi (bits 95..32) and lo (31..0); the 64
    // wanted start off bits below the top: the window shifted right by
    // 32 - off.
    uint64_t hi = (w[0] << 40) | (w[1] << 16) | (w[2] >> 8);
    uint64_t lo = ((w[2] & 0xff) << 24) | w[3];
    int s = 32 - off;
    return (hi << (32 - s)) | (lo >> s);
}
// x reduced by pi/2: r in [-pi/4, pi/4] and the quadrant q (mod 4), for a
// finite float x.
static inline double __nm_rem_pio2f(float x, int* q) {
    uint32_t u = __nm_fbits(x) & 0x7fffffffu;
    // |x| < 2^19: Cody-Waite in three parts. k pio2_1 and k pio2_2 are
    // exact (k < 2^19, the parts have 33 and 32 bits), and so are the two
    // subtractions (their bits span under 53); only k pio2_2t rounds.
    if (u < 0x49000000u) {
        double xd = (double)x;
        double kd = __nm_rint(xd * 0x1.45f306dc9c883p-1);
        double r = ((xd - kd * 0x1.921fb54400000p0) - kd * 0x1.0b4611a600000p-34) - kd * 0x1.3198a2e037073p-69;
        *q = (int)kd & 3;
        return r;
    }
    // Larger: Payne-Hanek with integers. x = M 2^E, and x 2/pi mod 4 is M
    // times the bits of 2/pi from 2^-(E-1) on, mod 4 (the bits above make a
    // multiple of 4, and M times one stays one); 128 of them are kept.
    uint64_t M = (uint64_t)((u & 0x7fffff) | 0x800000);
    int E = (int)(u >> 23) - 150;
    uint64_t t1 = __nm_2opi64(E - 1), t0 = __nm_2opi64(E + 63);
    // V = (t1, t0) M mod 2^128, a Q2.126 fixed-point number, by 32-bit limbs.
    uint64_t p0 = (t0 & 0xffffffffu) * M, p1 = (t0 >> 32) * M;
    uint64_t v0 = p0 + (p1 << 32);
    uint64_t carry = (p1 >> 32) + (v0 < p0 ? 1 : 0);
    uint64_t v1 = t1 * M + carry;
    int qq = (int)(v1 >> 62);
    // The fraction, Q0.128, read signed: f - 1 when f >= 1/2, the nearest
    // quadrant being the next one then.
    uint64_t fh = (v1 << 2) | (v0 >> 62), fl = v0 << 2;
    int neg = (int)(fh >> 63);
    if (neg) { qq = qq + 1; fl = ~fl + 1; fh = ~fh + (fl == 0 ? 1 : 0); }
    // (To double: its top 64 bits, rounded once. All 128 go in, so r keeps
    // its precision near a multiple of pi/2.)
    double m;
    if (fh) {
        int lz = __builtin_clzll(fh);
        uint64_t top = lz ? ((fh << lz) | (fl >> (64 - lz))) : fh;
        m = (double)top * __nm_pow2(-64 - lz);
    } else m = (double)fl * 0x1p-128;
    double r = (neg ? -m : m) * 0x1.921fb54442d18p0;
    if (__nm_fbits(x) >> 31) { r = -r; qq = -qq; }
    *q = qq & 3;
    return r;
}
static inline double __nm_sin_k(double r) {
    double z = r * r, p;
    // (Taylor, r^15/15! down; |r| <= pi/4 leaves r^17/17! ~ 5e-17 r.)
    p = -0x1.ae7f3e733b81fp-41;            // -1/15!
    p = p * z + 0x1.6124613a86d09p-33;     //  1/13!
    p = p * z - 0x1.ae64567f544e4p-26;     // -1/11!
    p = p * z + 0x1.71de3a556c734p-19;     //  1/9!
    p = p * z - 0x1.a01a01a01a01ap-13;     // -1/7!
    p = p * z + 0x1.1111111111111p-7;      //  1/5!
    p = p * z - 0x1.5555555555555p-3;      // -1/3!
    return r + r * (z * p);
}
static inline double __nm_cos_k(double r) {
    double z = r * r;
    double p = 0x1.ae7f3e733b81fp-45;      //  1/16!
    p = p * z - 0x1.93974a8c07c9dp-37;     // -1/14!
    p = p * z + 0x1.1eed8eff8d898p-29;     //  1/12!
    p = p * z - 0x1.27e4fb7789f5cp-22;     // -1/10!
    p = p * z + 0x1.a01a01a01a01ap-16;     //  1/8!
    p = p * z - 0x1.6c16c16c16c17p-10;     // -1/6!
    p = p * z + 0x1.5555555555555p-5;      //  1/4!
    p = p * z - 0.5;
    return 1.0 + z * p;
}
static inline float __nurl_sinf(float x) {
    if (x != x) return x;
    uint32_t a = __nm_fbits(x) & 0x7fffffffu;
    if (a >= 0x7f800000u) return __nm_ffrom(0x7fc00000u);
    if (a <= 0x3f490fdau) return (float)__nm_sin_k((double)x);
    int q; double r = __nm_rem_pio2f(x, &q);
    double v = (q & 1) ? __nm_cos_k(r) : __nm_sin_k(r);
    return (float)((q & 2) ? -v : v);
}
static inline float __nurl_cosf(float x) {
    if (x != x) return x;
    uint32_t a = __nm_fbits(x) & 0x7fffffffu;
    if (a >= 0x7f800000u) return __nm_ffrom(0x7fc00000u);
    if (a <= 0x3f490fdau) return (float)__nm_cos_k((double)x);
    int q; double r = __nm_rem_pio2f(x, &q);
    double v = (q & 1) ? __nm_sin_k(r) : __nm_cos_k(r);
    return (float)(((q + 1) & 2) ? -v : v);
}
// Is the float y an integer, and an odd one?
static inline int __nm_fint(float y) {
    uint32_t a = __nm_fbits(y) & 0x7fffffffu;
    int ex = (int)(a >> 23) - 127;
    if (ex >= 24) return 2;                       // even integer
    if (ex < 0) return a == 0 ? 2 : 0;
    uint32_t frac = (a & 0x7fffff) | 0x800000;
    int sh = 23 - ex;
    if (frac & ((1u << sh) - 1)) return 0;        // not an integer
    return ((frac >> sh) & 1) ? 1 : 2;            // 1 odd, 2 even
}
static inline float __nurl_powf(float x, float y) {
    const float inf = __nm_ffrom(0x7f800000u);
    if (y == 0.0f || x == 1.0f) return 1.0f;
    if (x != x || y != y) return __nm_ffrom(0x7fc00000u);
    int yi = __nm_fint(y);
    float ax = x < 0.0f ? -x : x;
    if (y == inf || y == -inf) {
        if (ax == 1.0f) return 1.0f;
        return ((ax > 1.0f) == (y > 0.0f)) ? inf : 0.0f;
    }
    int neg = (x < 0.0f || (x == 0.0f && (__nm_fbits(x) >> 31))) && yi == 1;
    if (x == 0.0f) { float v = y < 0.0f ? inf : 0.0f; return neg ? -v : v; }
    if (ax == inf) { float v = y < 0.0f ? 0.0f : inf; return neg ? -v : v; }
    if (x < 0.0f && yi == 0) return __nm_ffrom(0x7fc00000u);
    double t = (double)y * __nm_log((double)ax);
    float v;
    if (t > 89.0) v = inf;
    else if (t < -104.0) v = 0.0f;
    else v = (float)__nm_exp(t);
    return neg ? -v : v;
}
// A kernel's call of one of them is this one's.
#define expf(x) __nurl_expf(x)
#define logf(x) __nurl_logf(x)
#define log1pf(x) __nurl_log1pf(x)
#define tanhf(x) __nurl_tanhf(x)
#define erff(x) __nurl_erff(x)
#define sinf(x) __nurl_sinf(x)
#define cosf(x) __nurl_cosf(x)
#define powf(x, y) __nurl_powf(x, y)

// ── Deterministic double transcendentals (AGORA-568) ──────────────
// A kernel's exp / log / pow / sin / cos / tanh / erf / erfc / expm1 /
// log1p of a double came from the host libm too. These are the runtime's
// own (float_exp and float_log run the same code), so a double kernel
// gives the same bits on every host, and a CPU-backend kernel equals
// packages/grad's CPU tape bit for bit.
// ── stdlib/nurl_detmath.h, copied by tools/gen_detmath.py: edit the header, then run it ──
// stdlib/nurl_detmath.h — double-precision exp, log, pow, sin, cos, tanh,
// erf, erfc, expm1 and log1p that give the same bits on every host.
//
// A host libm (glibc, UCRT, macOS) rounds these differently, so a NURL
// program, and a gpu CPU-backend kernel, gave other bits on another OS
// (AGORA-568). These use IEEE + - * / and integer operations only: no fma
// (the non-fma paths below; build with -ffp-contract=off), no libm call, no
// long double, no fenv. Same input, same bits, on every IEEE-754 host.
//
// Ported from musl 1.2.5 (MIT): exp, log and pow
// are Szabolcs Nagy's table-driven routines (ARM optimized-routines, the
// same algorithms glibc ships), every other one fdlibm's. Errors: exp 0.511
// ulp, log 0.52 ulp, pow 0.52 ulp (musl's bounds for the non-fma paths);
// sin, cos, expm1, log1p, erf under 1 ulp (fdlibm's); erfc fdlibm's, under
// 3 ulp near 2 (glibc's, the same code with fma, is a little worse). tanh
// takes fdlibm's form above 0.55 and its Taylor series below, where the
// fdlibm form was up to 2 ulp off. Measured against a 64-bit-mantissa
// reference: see the gpu package's detmath tests. errno is never set and no
// exception is raised on purpose: a NaN, an infinity or a zero is the answer.
//
// The header is the one source. The runtime exports it (runtime_core.c:
// nurl_det_exp and the rest, called by std/float.nu); packages/gpu/src/
// cpu.nu carries the same text in cpu_detmath for kernels, generated by
// tools/gen_detmath.py (--check in CI keeps the two equal). It is plain
// C99 that also compiles as C++ (no unions, no designated initializers) and
// contains no backslash, so it can live in a NURL string.
//
// Notices.
//
// exp, log, pow and their tables: Copyright (c) 2018, Arm Limited.
// The whole port, as distributed in musl: Copyright (c) 2005-2020 Rich
// Felker, et al. Both under the MIT license:
//
//   Permission is hereby granted, free of charge, to any person obtaining
//   a copy of this software and associated documentation files (the
//   "Software"), to deal in the Software without restriction, including
//   without limitation the rights to use, copy, modify, merge, publish,
//   distribute, sublicense, and/or sell copies of the Software, and to
//   permit persons to whom the Software is furnished to do so, subject to
//   the following conditions:
//
//   The above copyright notice and this permission notice shall be
//   included in all copies or substantial portions of the Software.
//
//   THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
//   EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
//   MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT.
//   IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY
//   CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT,
//   TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE
//   SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
//
// sin, cos, expm1, log1p, tanh, erf, erfc and the pi/2 reduction (fdlibm):
//   Copyright (C) 1993 by Sun Microsystems, Inc. All rights reserved.
//   Developed at SunPro, a Sun Microsystems, Inc. business.
//   Permission to use, copy, modify, and distribute this
//   software is freely granted, provided that this notice
//   is preserved.
#ifndef NURL_DETMATH_H
#define NURL_DETMATH_H
#include <stdint.h>
#include <string.h>

// Nothing below may be contracted into an fma: a fused a*b+c rounds once
// where these routines expect two roundings, and the bits would follow the
// host's fma. clang contracts within an expression by default
// (-ffp-contract=on, and arm64 always has fma), so this region turns it off
// and restores the includer's setting at the end. GCC has no switch scoped
// to a region that still lets the functions inline, so a GCC build passes
// -ffp-contract=off itself: the gpu package's kernel builds do, and its
// static kernel file sets it for the whole file.
#if defined(__clang__) && !defined(__wasm__)   // (wasm has no fma; its clang has no float_control)
#pragma float_control(push)
#pragma clang fp contract(off)
#endif

// A rare path (log near 1, exp's overflow and underflow, sin and cos of a
// huge argument) is a function of its own, never inlined: inlined into a
// caller's loop, clang turned log's near-1 branch into straight-line code
// that computed both paths for every input (2.4x slower), and every call
// site of sin in a kernel carried its own copy of the Payne-Hanek reduction.
#if defined(__GNUC__) || defined(__clang__)
#define __ND_COLD __attribute__((noinline, cold, unused))
#else
#define __ND_COLD inline
#endif

static inline uint64_t __nd_u64(double d) { uint64_t u; memcpy(&u, &d, 8); return u; }
static inline double __nd_f64(uint64_t u) { double d; memcpy(&d, &u, 8); return d; }
static inline uint32_t __nd_hi(double d) { return (uint32_t)(__nd_u64(d) >> 32); }
static inline double __nd_with_lo(double d, uint32_t lo) { return __nd_f64((__nd_u64(d) & 0xffffffff00000000ULL) | lo); }
static inline double __nd_fabs(double d) { return __nd_f64(__nd_u64(d) & 0x7fffffffffffffffULL); }
// The NaN answer for an infinite or NaN x: a NaN x itself, quieted (an
// operation with one NaN operand gives that NaN on every IEEE host), and
// for +-inf the positive quiet NaN. inf - inf would give the host's default
// NaN, whose sign differs (x86 sets it, arm64 does not).
static inline double __nd_nan_of(double x) {
    uint64_t u = __nd_u64(x);
    if ((u << 12) != 0) return __nd_f64(u | 0x0008000000000000ULL);
    return __nd_f64(0x7ff8000000000000ULL);
}
// x * 2^n, as musl's scalbn: exact unless the result is subnormal.
static inline double __nd_scalbn(double x, int n) {
    double y = x;
    if (n > 1023) {
        y = y * 0x1p1023; n = n - 1023;
        if (n > 1023) { y = y * 0x1p1023; n = n - 1023; if (n > 1023) n = 1023; }
    } else if (n < -1022) {
        // 0x1p-1022 * 0x1p53: two steps keep the rounding to one in the subnormal range.
        y = y * (0x1p-1022 * 0x1p53); n = n + 1022 - 53;
        if (n < -1022) { y = y * (0x1p-1022 * 0x1p53); n = n + 1022 - 53; if (n < -1022) n = -1022; }
    }
    return y * __nd_f64((uint64_t)(0x3ff + n) << 52);
}
// floor of 0 <= t < 2^62 (the only use: rem_pio2_large's quadrant count).
static inline double __nd_floor_pos(double t) {
    if (t >= 0x1p52) return t;
    return (double)(int64_t)t;
}


// 2^(k/N) ~= H[k]*(1 + T[k]), k in [0,128): [2k] = bits of T[k], [2k+1] = bits of H[k] - (k << 52)/N.
static const uint64_t __nd_exp_tab[256] = {
    0x0, 0x3ff0000000000000, 0x3c9b3b4f1a88bf6e, 0x3feff63da9fb3335,
    0xbc7160139cd8dc5d, 0x3fefec9a3e778061, 0xbc905e7a108766d1, 0x3fefe315e86e7f85,
    0x3c8cd2523567f613, 0x3fefd9b0d3158574, 0xbc8bce8023f98efa, 0x3fefd06b29ddf6de,
    0x3c60f74e61e6c861, 0x3fefc74518759bc8, 0x3c90a3e45b33d399, 0x3fefbe3ecac6f383,
    0x3c979aa65d837b6d, 0x3fefb5586cf9890f, 0x3c8eb51a92fdeffc, 0x3fefac922b7247f7,
    0x3c3ebe3d702f9cd1, 0x3fefa3ec32d3d1a2, 0xbc6a033489906e0b, 0x3fef9b66affed31b,
    0xbc9556522a2fbd0e, 0x3fef9301d0125b51, 0xbc5080ef8c4eea55, 0x3fef8abdc06c31cc,
    0xbc91c923b9d5f416, 0x3fef829aaea92de0, 0x3c80d3e3e95c55af, 0x3fef7a98c8a58e51,
    0xbc801b15eaa59348, 0x3fef72b83c7d517b, 0xbc8f1ff055de323d, 0x3fef6af9388c8dea,
    0x3c8b898c3f1353bf, 0x3fef635beb6fcb75, 0xbc96d99c7611eb26, 0x3fef5be084045cd4,
    0x3c9aecf73e3a2f60, 0x3fef54873168b9aa, 0xbc8fe782cb86389d, 0x3fef4d5022fcd91d,
    0x3c8a6f4144a6c38d, 0x3fef463b88628cd6, 0x3c807a05b0e4047d, 0x3fef3f49917ddc96,
    0x3c968efde3a8a894, 0x3fef387a6e756238, 0x3c875e18f274487d, 0x3fef31ce4fb2a63f,
    0x3c80472b981fe7f2, 0x3fef2b4565e27cdd, 0xbc96b87b3f71085e, 0x3fef24dfe1f56381,
    0x3c82f7e16d09ab31, 0x3fef1e9df51fdee1, 0xbc3d219b1a6fbffa, 0x3fef187fd0dad990,
    0x3c8b3782720c0ab4, 0x3fef1285a6e4030b, 0x3c6e149289cecb8f, 0x3fef0cafa93e2f56,
    0x3c834d754db0abb6, 0x3fef06fe0a31b715, 0x3c864201e2ac744c, 0x3fef0170fc4cd831,
    0x3c8fdd395dd3f84a, 0x3feefc08b26416ff, 0xbc86a3803b8e5b04, 0x3feef6c55f929ff1,
    0xbc924aedcc4b5068, 0x3feef1a7373aa9cb, 0xbc9907f81b512d8e, 0x3feeecae6d05d866,
    0xbc71d1e83e9436d2, 0x3feee7db34e59ff7, 0xbc991919b3ce1b15, 0x3feee32dc313a8e5,
    0x3c859f48a72a4c6d, 0x3feedea64c123422, 0xbc9312607a28698a, 0x3feeda4504ac801c,
    0xbc58a78f4817895b, 0x3feed60a21f72e2a, 0xbc7c2c9b67499a1b, 0x3feed1f5d950a897,
    0x3c4363ed60c2ac11, 0x3feece086061892d, 0x3c9666093b0664ef, 0x3feeca41ed1d0057,
    0x3c6ecce1daa10379, 0x3feec6a2b5c13cd0, 0x3c93ff8e3f0f1230, 0x3feec32af0d7d3de,
    0x3c7690cebb7aafb0, 0x3feebfdad5362a27, 0x3c931dbdeb54e077, 0x3feebcb299fddd0d,
    0xbc8f94340071a38e, 0x3feeb9b2769d2ca7, 0xbc87deccdc93a349, 0x3feeb6daa2cf6642,
    0xbc78dec6bd0f385f, 0x3feeb42b569d4f82, 0xbc861246ec7b5cf6, 0x3feeb1a4ca5d920f,
    0x3c93350518fdd78e, 0x3feeaf4736b527da, 0x3c7b98b72f8a9b05, 0x3feead12d497c7fd,
    0x3c9063e1e21c5409, 0x3feeab07dd485429, 0x3c34c7855019c6ea, 0x3feea9268a5946b7,
    0x3c9432e62b64c035, 0x3feea76f15ad2148, 0xbc8ce44a6199769f, 0x3feea5e1b976dc09,
    0xbc8c33c53bef4da8, 0x3feea47eb03a5585, 0xbc845378892be9ae, 0x3feea34634ccc320,
    0xbc93cedd78565858, 0x3feea23882552225, 0x3c5710aa807e1964, 0x3feea155d44ca973,
    0xbc93b3efbf5e2228, 0x3feea09e667f3bcd, 0xbc6a12ad8734b982, 0x3feea012750bdabf,
    0xbc6367efb86da9ee, 0x3fee9fb23c651a2f, 0xbc80dc3d54e08851, 0x3fee9f7df9519484,
    0xbc781f647e5a3ecf, 0x3fee9f75e8ec5f74, 0xbc86ee4ac08b7db0, 0x3fee9f9a48a58174,
    0xbc8619321e55e68a, 0x3fee9feb564267c9, 0x3c909ccb5e09d4d3, 0x3feea0694fde5d3f,
    0xbc7b32dcb94da51d, 0x3feea11473eb0187, 0x3c94ecfd5467c06b, 0x3feea1ed0130c132,
    0x3c65ebe1abd66c55, 0x3feea2f336cf4e62, 0xbc88a1c52fb3cf42, 0x3feea427543e1a12,
    0xbc9369b6f13b3734, 0x3feea589994cce13, 0xbc805e843a19ff1e, 0x3feea71a4623c7ad,
    0xbc94d450d872576e, 0x3feea8d99b4492ed, 0x3c90ad675b0e8a00, 0x3feeaac7d98a6699,
    0x3c8db72fc1f0eab4, 0x3feeace5422aa0db, 0xbc65b6609cc5e7ff, 0x3feeaf3216b5448c,
    0x3c7bf68359f35f44, 0x3feeb1ae99157736, 0xbc93091fa71e3d83, 0x3feeb45b0b91ffc6,
    0xbc5da9b88b6c1e29, 0x3feeb737b0cdc5e5, 0xbc6c23f97c90b959, 0x3feeba44cbc8520f,
    0xbc92434322f4f9aa, 0x3feebd829fde4e50, 0xbc85ca6cd7668e4b, 0x3feec0f170ca07ba,
    0x3c71affc2b91ce27, 0x3feec49182a3f090, 0x3c6dd235e10a73bb, 0x3feec86319e32323,
    0xbc87c50422622263, 0x3feecc667b5de565, 0x3c8b1c86e3e231d5, 0x3feed09bec4a2d33,
    0xbc91bbd1d3bcbb15, 0x3feed503b23e255d, 0x3c90cc319cee31d2, 0x3feed99e1330b358,
    0x3c8469846e735ab3, 0x3feede6b5579fdbf, 0xbc82dfcd978e9db4, 0x3feee36bbfd3f37a,
    0x3c8c1a7792cb3387, 0x3feee89f995ad3ad, 0xbc907b8f4ad1d9fa, 0x3feeee07298db666,
    0xbc55c3d956dcaeba, 0x3feef3a2b84f15fb, 0xbc90a40e3da6f640, 0x3feef9728de5593a,
    0xbc68d6f438ad9334, 0x3feeff76f2fb5e47, 0xbc91eee26b588a35, 0x3fef05b030a1064a,
    0x3c74ffd70a5fddcd, 0x3fef0c1e904bc1d2, 0xbc91bdfbfa9298ac, 0x3fef12c25bd71e09,
    0x3c736eae30af0cb3, 0x3fef199bdd85529c, 0x3c8ee3325c9ffd94, 0x3fef20ab5fffd07a,
    0x3c84e08fd10959ac, 0x3fef27f12e57d14b, 0x3c63cdaf384e1a67, 0x3fef2f6d9406e7b5,
    0x3c676b2c6c921968, 0x3fef3720dcef9069, 0xbc808a1883ccb5d2, 0x3fef3f0b555dc3fa,
    0xbc8fad5d3ffffa6f, 0x3fef472d4a07897c, 0xbc900dae3875a949, 0x3fef4f87080d89f2,
    0x3c74a385a63d07a7, 0x3fef5818dcfba487, 0xbc82919e2040220f, 0x3fef60e316c98398,
    0x3c8e5a50d5c192ac, 0x3fef69e603db3285, 0x3c843a59ac016b4b, 0x3fef7321f301b460,
    0xbc82d52107b43e1f, 0x3fef7c97337b9b5f, 0xbc892ab93b470dc9, 0x3fef864614f5a129,
    0x3c74b604603a88d3, 0x3fef902ee78b3ff6, 0x3c83c5ec519d7271, 0x3fef9a51fbc74c83,
    0xbc8ff7128fd391f0, 0x3fefa4afa2a490da, 0xbc8dae98e223747d, 0x3fefaf482d8e67f1,
    0x3c8ec3bc41aa2008, 0x3fefba1bee615a27, 0x3c842b94c3a9eb32, 0x3fefc52b376bba97,
    0x3c8a64a931d185ee, 0x3fefd0765b6e4540, 0xbc8e37bae43be3ed, 0x3fefdbfdad9cbe14,
    0x3c77893b4d91cd9d, 0x3fefe7c1819e90d8, 0x3c5305c14160cc89, 0x3feff3c22b8f71f1,
};
// log, for the 128 subintervals of [0x1.6p-1, 0x1.6p0): [4i] = 1/c, [4i+1] = log(c),
// [4i+2] = c and [4i+3] = c - (double)c (so z/c - 1 is (z - chi - clo)/c with
// one rounding, without fma). One 32-byte row per subinterval.
static const double __nd_log_tab[512] = {
    0x1.734f0c3e0de9fp+0, -0x1.7cc7f79e69000p-2, 0x1.61000014fb66bp-1, 0x1.e026c91425b3cp-56,
    0x1.713786a2ce91fp+0, -0x1.76feec20d0000p-2, 0x1.63000034db495p-1, 0x1.dbfea48005d41p-55,
    0x1.6f26008fab5a0p+0, -0x1.713e31351e000p-2, 0x1.650000d94d478p-1, 0x1.e7fa786d6a5b7p-55,
    0x1.6d1a61f138c7dp+0, -0x1.6b85b38287800p-2, 0x1.67000074e6fadp-1, 0x1.1fcea6b54254cp-57,
    0x1.6b1490bc5b4d1p+0, -0x1.65d5590807800p-2, 0x1.68ffffedf0faep-1, -0x1.c7e274c590efdp-56,
    0x1.69147332f0cbap+0, -0x1.602d076180000p-2, 0x1.6b0000763c5bcp-1, -0x1.ac16848dcda01p-55,
    0x1.6719f18224223p+0, -0x1.5a8ca86909000p-2, 0x1.6d0001e5cc1f6p-1, 0x1.33f1c9d499311p-55,
    0x1.6524f99a51ed9p+0, -0x1.54f4356035000p-2, 0x1.6efffeb05f63ep-1, -0x1.e80041ae22d53p-56,
    0x1.63356aa8f24c4p+0, -0x1.4f637c36b4000p-2, 0x1.710000e86978p-1, 0x1.bff6671097952p-56,
    0x1.614b36b9ddc14p+0, -0x1.49da7fda85000p-2, 0x1.72ffffc67e912p-1, 0x1.c00e226bd8724p-55,
    0x1.5f66452c65c4cp+0, -0x1.445923989a800p-2, 0x1.74fffdf81116ap-1, -0x1.e02916ef101d2p-57,
    0x1.5d867b5912c4fp+0, -0x1.3edf439b0b800p-2, 0x1.770000f679c9p-1, -0x1.7fc71cd549c74p-57,
    0x1.5babccb5b90dep+0, -0x1.396ce448f7000p-2, 0x1.78ffffa7ec835p-1, 0x1.1bec19ef50483p-55,
    0x1.59d61f2d91a78p+0, -0x1.3401e17bda000p-2, 0x1.7affffe20c2e6p-1, -0x1.07e1729cc6465p-56,
    0x1.5805612465687p+0, -0x1.2e9e2ef468000p-2, 0x1.7cfffed3fc9p-1, -0x1.08072087b8b1cp-55,
    0x1.56397cee76bd3p+0, -0x1.2941b3830e000p-2, 0x1.7efffe9261a76p-1, 0x1.dc0286d9df9aep-55,
    0x1.54725e2a77f93p+0, -0x1.23ec58cda8800p-2, 0x1.81000049ca3e8p-1, 0x1.97fd251e54c33p-55,
    0x1.52aff42064583p+0, -0x1.1e9e129279000p-2, 0x1.8300017932c8fp-1, -0x1.afee9b630f381p-55,
    0x1.50f22dbb2bddfp+0, -0x1.1956d2b48f800p-2, 0x1.850000633739cp-1, 0x1.9bfbf6b6535bcp-55,
    0x1.4f38f4734ded7p+0, -0x1.141679ab9f800p-2, 0x1.87000204289c6p-1, -0x1.bbf65f3117b75p-55,
    0x1.4d843cfde2840p+0, -0x1.0edd094ef9800p-2, 0x1.88fffebf57904p-1, -0x1.9006ea23dcb57p-55,
    0x1.4bd3ec078a3c8p+0, -0x1.09aa518db1000p-2, 0x1.8b00022bc04dfp-1, -0x1.d00df38e04b0ap-56,
    0x1.4a27fc3e0258ap+0, -0x1.047e65263b800p-2, 0x1.8cfffe50c1b8ap-1, -0x1.8007146ff9f05p-55,
    0x1.4880524d48434p+0, -0x1.feb224586f000p-3, 0x1.8effffc918e43p-1, 0x1.3817bd07a7038p-55,
    0x1.46dce1b192d0bp+0, -0x1.f474a7517b000p-3, 0x1.910001efa5fc7p-1, 0x1.93e9176dfb403p-55,
    0x1.453d9d3391854p+0, -0x1.ea4443d103000p-3, 0x1.9300013467bb9p-1, 0x1.f804e4b980276p-56,
    0x1.43a2744b4845ap+0, -0x1.e020d44e9b000p-3, 0x1.94fffe6ee076fp-1, -0x1.f7ef0d9ff622ep-55,
    0x1.420b54115f8fbp+0, -0x1.d60a22977f000p-3, 0x1.96fffde3c12d1p-1, -0x1.082aa962638bap-56,
    0x1.40782da3ef4b1p+0, -0x1.cc00104959000p-3, 0x1.98ffff4458a0dp-1, -0x1.7801b9164a8efp-55,
    0x1.3ee8f5d57fe8fp+0, -0x1.c202956891000p-3, 0x1.9afffdd982e3ep-1, -0x1.740e08a5a9337p-55,
    0x1.3d5d9a00b4ce9p+0, -0x1.b81178d811000p-3, 0x1.9cfffed49fb66p-1, 0x1.fce08c19bep-60,
    0x1.3bd60c010c12bp+0, -0x1.ae2c9ccd3d000p-3, 0x1.9f00020f19c51p-1, -0x1.a3faa27885b0ap-55,
    0x1.3a5242b75dab8p+0, -0x1.a45402e129000p-3, 0x1.a10001145b006p-1, 0x1.4ff489958da56p-56,
    0x1.38d22cd9fd002p+0, -0x1.9a877681df000p-3, 0x1.a300007bbf6fap-1, 0x1.cbeab8a2b6d18p-55,
    0x1.3755bc5847a1cp+0, -0x1.90c6d69483000p-3, 0x1.a500010971d79p-1, 0x1.8fecadd78793p-55,
    0x1.35dce49ad36e2p+0, -0x1.87120a645c000p-3, 0x1.a70001df52e48p-1, -0x1.f41763dd8abdbp-55,
    0x1.34679984dd440p+0, -0x1.7d68fb4143000p-3, 0x1.a90001c593352p-1, -0x1.ebf0284c27612p-55,
    0x1.32f5cceffcb24p+0, -0x1.73cb83c627000p-3, 0x1.ab0002a4f3e4bp-1, -0x1.9fd043cff3f5fp-57,
    0x1.3187775a10d49p+0, -0x1.6a39a9b376000p-3, 0x1.acfffd7ae1ed1p-1, -0x1.23ee7129070b4p-55,
    0x1.301c8373e3990p+0, -0x1.60b3154b7a000p-3, 0x1.aefffee510478p-1, 0x1.a063ee00edea3p-57,
    0x1.2eb4ebb95f841p+0, -0x1.5737d76243000p-3, 0x1.b0fffdb650d5bp-1, 0x1.a06c8381f0ab9p-58,
    0x1.2d50a0219a9d1p+0, -0x1.4dc7b8fc23000p-3, 0x1.b2ffffeaaca57p-1, -0x1.9011e74233c1dp-56,
    0x1.2bef9a8b7fd2ap+0, -0x1.4462c51d20000p-3, 0x1.b4fffd995badcp-1, -0x1.9ff1068862a9fp-56,
    0x1.2a91c7a0c1babp+0, -0x1.3b08abc830000p-3, 0x1.b7000249e659cp-1, 0x1.aff45d0864f3ep-55,
    0x1.293726014b530p+0, -0x1.31b996b490000p-3, 0x1.b8ffff987164p-1, 0x1.cfe7796c2c3f9p-56,
    0x1.27dfa5757a1f5p+0, -0x1.2875490a44000p-3, 0x1.bafffd204cb4fp-1, -0x1.3ff27eef22bc4p-57,
    0x1.268b39b1d3bbfp+0, -0x1.1f3b9f879a000p-3, 0x1.bcfffd2415c45p-1, -0x1.cffb7ee3bea21p-57,
    0x1.2539d838ff5bdp+0, -0x1.160c8252ca000p-3, 0x1.beffff86309dfp-1, -0x1.14103972e0b5cp-55,
    0x1.23eb7aac9083bp+0, -0x1.0ce7f57f72000p-3, 0x1.c0fffe1b57653p-1, 0x1.bc16494b76a19p-55,
    0x1.22a012ba940b6p+0, -0x1.03cdc49fea000p-3, 0x1.c2ffff1fa57e3p-1, -0x1.4feef8d30c6edp-57,
    0x1.2157996cc4132p+0, -0x1.f57bdbc4b8000p-4, 0x1.c4fffdcbfe424p-1, -0x1.43f68bcec4775p-55,
    0x1.201201dd2fc9bp+0, -0x1.e370896404000p-4, 0x1.c6fffed54b9f7p-1, 0x1.47ea3f053e0ecp-55,
    0x1.1ecf4494d480bp+0, -0x1.d17983ef94000p-4, 0x1.c8fffeb998fd5p-1, 0x1.383068df992f1p-56,
    0x1.1d8f5528f6569p+0, -0x1.bf9674ed8a000p-4, 0x1.cb0002125219ap-1, -0x1.8fd8e64180e04p-57,
    0x1.1c52311577e7cp+0, -0x1.adc79202f6000p-4, 0x1.ccfffdd94469cp-1, 0x1.e7ebe1cc7ea72p-55,
    0x1.1b17c74cb26e9p+0, -0x1.9c0c3e7288000p-4, 0x1.cefffeafdc476p-1, 0x1.ebe39ad9f88fep-55,
    0x1.19e010c2c1ab6p+0, -0x1.8a646b372c000p-4, 0x1.d1000169af82bp-1, 0x1.57d91a8b95a71p-56,
    0x1.18ab07bb670bdp+0, -0x1.78d01b3ac0000p-4, 0x1.d30000d0ff71dp-1, 0x1.9c1906970c7dap-55,
    0x1.1778a25efbcb6p+0, -0x1.674f145380000p-4, 0x1.d4fffea790fc4p-1, -0x1.80e37c558fe0cp-58,
    0x1.1648d354c31dap+0, -0x1.55e0e6d878000p-4, 0x1.d70002edc87e5p-1, -0x1.f80d64dc10f44p-56,
    0x1.151b990275fddp+0, -0x1.4485cdea1e000p-4, 0x1.d900021dc82aap-1, -0x1.47c8f94fd5c5cp-56,
    0x1.13f0ea432d24cp+0, -0x1.333d94d6aa000p-4, 0x1.dafffd86b0283p-1, 0x1.c7f1dc521617ep-55,
    0x1.12c8b7210f9dap+0, -0x1.22079f8c56000p-4, 0x1.dd000296c4739p-1, 0x1.8019eb2ffb153p-55,
    0x1.11a3028ecb531p+0, -0x1.10e4698622000p-4, 0x1.defffe54490f5p-1, 0x1.e00d2c652cc89p-57,
    0x1.107fbda8434afp+0, -0x1.ffa6c6ad20000p-5, 0x1.e0fffcdabf694p-1, -0x1.f8340202d69d2p-56,
    0x1.0f5ee0f4e6bb3p+0, -0x1.dda8d4a774000p-5, 0x1.e2fffdb52c8ddp-1, 0x1.b00c1ca1b0864p-56,
    0x1.0e4065d2a9fcep+0, -0x1.bbcece4850000p-5, 0x1.e4ffff24216efp-1, 0x1.2ffa8b094ab51p-56,
    0x1.0d244632ca521p+0, -0x1.9a1894012c000p-5, 0x1.e6fffe88a5e11p-1, -0x1.7f673b1efbe59p-58,
    0x1.0c0a77ce2981ap+0, -0x1.788583302c000p-5, 0x1.e9000119eff0dp-1, -0x1.4808d5e0bc801p-55,
    0x1.0af2f83c636d1p+0, -0x1.5715e67d68000p-5, 0x1.eafffdfa51744p-1, 0x1.80006d54320b5p-56,
    0x1.09ddb98a01339p+0, -0x1.35c8a49658000p-5, 0x1.ed0001a127fa1p-1, -0x1.002f860565c92p-58,
    0x1.08cabaf52e7dfp+0, -0x1.149e364154000p-5, 0x1.ef00007babcc4p-1, -0x1.540445d35e611p-55,
    0x1.07b9f2f4e28fbp+0, -0x1.e72c082eb8000p-6, 0x1.f0ffff57a8d02p-1, -0x1.ffb3139ef9105p-59,
    0x1.06ab58c358f19p+0, -0x1.a55f152528000p-6, 0x1.f30001ee58ac7p-1, 0x1.a81acf2731155p-55,
    0x1.059eea5ecf92cp+0, -0x1.63d62cf818000p-6, 0x1.f4ffff5823494p-1, 0x1.a3f41d4d7c743p-55,
    0x1.04949cdd12c90p+0, -0x1.228fb8caa0000p-6, 0x1.f6ffffca94c6bp-1, -0x1.202f41c987875p-57,
    0x1.038c6c6f0ada9p+0, -0x1.c317b20f90000p-7, 0x1.f8fffe1f9c441p-1, 0x1.77dd1f477e74bp-56,
    0x1.02865137932a9p+0, -0x1.419355daa0000p-7, 0x1.fafffd2e0e37ep-1, -0x1.f01199a7ca331p-57,
    0x1.0182427ea7348p+0, -0x1.81203c2ec0000p-8, 0x1.fd0001c77e49ep-1, 0x1.181ee4bceacb1p-56,
    0x1.008040614b195p+0, -0x1.0040979240000p-9, 0x1.feffff7e0c331p-1, -0x1.e05370170875ap-57,
    0x1.fe01ff726fa1ap-1, 0x1.feff384900000p-9, 0x1.00ffff465606ep+0, -0x1.a7ead491c0adap-55,
    0x1.fa11cc261ea74p-1, 0x1.7dc41353d0000p-7, 0x1.02ffff3867a58p+0, -0x1.77f69c3fcb2ep-54,
    0x1.f6310b081992ep-1, 0x1.3cea3c4c28000p-6, 0x1.04ffffdfc0d17p+0, 0x1.7bffe34cb945bp-54,
    0x1.f25f63ceeadcdp-1, 0x1.b9fc114890000p-6, 0x1.0700003cd4d82p+0, 0x1.20083c0e456cbp-55,
    0x1.ee9c8039113e7p-1, 0x1.1b0d8ce110000p-5, 0x1.08ffff9f2cbe8p+0, -0x1.dffdfbe37751ap-57,
    0x1.eae8078cbb1abp-1, 0x1.58a5bd001c000p-5, 0x1.0b000010cda65p+0, -0x1.13f7faee626ebp-54,
    0x1.e741aa29d0c9bp-1, 0x1.95c8340d88000p-5, 0x1.0d00001a4d338p+0, 0x1.07dfa79489ff7p-55,
    0x1.e3a91830a99b5p-1, 0x1.d276aef578000p-5, 0x1.0effffadafdfdp+0, -0x1.7040570d66bcp-56,
    0x1.e01e009609a56p-1, 0x1.07598e598c000p-4, 0x1.110000bbafd96p+0, 0x1.e80d4846d0b62p-55,
    0x1.dca01e577bb98p-1, 0x1.253f5e30d2000p-4, 0x1.12ffffae5f45dp+0, 0x1.dbffa64fd36efp-54,
    0x1.d92f20b7c9103p-1, 0x1.42edd8b380000p-4, 0x1.150000dd59ad9p+0, 0x1.a0077701250aep-54,
    0x1.d5cac66fb5ccep-1, 0x1.606598757c000p-4, 0x1.170000f21559ap+0, 0x1.dfdf9e2e3deeep-55,
    0x1.d272caa5ede9dp-1, 0x1.7da76356a0000p-4, 0x1.18ffffc275426p+0, 0x1.10030dc3b7273p-54,
    0x1.cf26e3e6b2ccdp-1, 0x1.9ab434e1c6000p-4, 0x1.1b000123d3c59p+0, 0x1.97f7980030188p-54,
    0x1.cbe6da2a77902p-1, 0x1.b78c7bb0d6000p-4, 0x1.1cffff8299eb7p+0, -0x1.5f932ab9f8c67p-57,
    0x1.c8b266d37086dp-1, 0x1.d431332e72000p-4, 0x1.1effff48ad4p+0, 0x1.37fbf9da75bebp-54,
    0x1.c5894bd5d5804p-1, 0x1.f0a3171de6000p-4, 0x1.210000c8b86a4p+0, 0x1.f806b91fd5b22p-54,
    0x1.c26b533bb9f8cp-1, 0x1.067152b914000p-3, 0x1.2300003854303p+0, 0x1.3ffc2eb9fbf33p-54,
    0x1.bf583eeece73fp-1, 0x1.147858292b000p-3, 0x1.24fffffbcf684p+0, 0x1.601e77e2e2e72p-56,
    0x1.bc4fd75db96c1p-1, 0x1.2266ecdca3000p-3, 0x1.26ffff52921d9p+0, 0x1.ffcbb767f0c61p-56,
    0x1.b951e0c864a28p-1, 0x1.303d7a6c55000p-3, 0x1.2900014933a3cp+0, -0x1.202ca3c02412bp-56,
    0x1.b65e2c5ef3e2cp-1, 0x1.3dfc33c331000p-3, 0x1.2b00014556313p+0, -0x1.2808233f21f02p-54,
    0x1.b374867c9888bp-1, 0x1.4ba366b7a8000p-3, 0x1.2cfffebfe523bp+0, -0x1.8ff7e384fdcf2p-55,
    0x1.b094b211d304ap-1, 0x1.5933928d1f000p-3, 0x1.2f0000bb8ad96p+0, -0x1.5ff51503041c5p-55,
    0x1.adbe885f2ef7ep-1, 0x1.66acd2418f000p-3, 0x1.30ffffb7ae2afp+0, -0x1.10071885e289dp-55,
    0x1.aaf1d31603da2p-1, 0x1.740f8ec669000p-3, 0x1.32ffffeac5f7fp+0, -0x1.1ff5d3fb7b715p-54,
    0x1.a82e63fd358a7p-1, 0x1.815c0f51af000p-3, 0x1.350000ca66756p+0, 0x1.57f82228b82bdp-54,
    0x1.a5740ef09738bp-1, 0x1.8e92954f68000p-3, 0x1.3700011fbf721p+0, 0x1.000bac40dd5ccp-55,
    0x1.a2c2a90ab4b27p-1, 0x1.9bb3602f84000p-3, 0x1.38ffff9592fb9p+0, -0x1.43f9d2db2a751p-54,
    0x1.a01a01393f2d1p-1, 0x1.a8bed1c2c0000p-3, 0x1.3b00004ddd242p+0, 0x1.57f6b707638e1p-55,
    0x1.9d79f24db3c1bp-1, 0x1.b5b515c01d000p-3, 0x1.3cffff5b2c957p+0, 0x1.a023a10bf1231p-56,
    0x1.9ae2505c7b190p-1, 0x1.c2967ccbcc000p-3, 0x1.3efffeab0b418p+0, 0x1.87f6d66b152bp-54,
    0x1.9852ef297ce2fp-1, 0x1.cf635d5486000p-3, 0x1.410001532aff4p+0, 0x1.7f8375f198524p-57,
    0x1.95cbaeea44b75p-1, 0x1.dc1bd3446c000p-3, 0x1.4300017478b29p+0, 0x1.301e672dc5143p-55,
    0x1.934c69de74838p-1, 0x1.e8c01b8cfe000p-3, 0x1.44fffe795b463p+0, 0x1.9ff69b8b2895ap-55,
    0x1.90d4f2f6752e6p-1, 0x1.f5509c0179000p-3, 0x1.46fffe80475ep+0, -0x1.5c0b19bc2f254p-54,
    0x1.8e6528effd79dp-1, 0x1.00e6c121fb800p-2, 0x1.48fffef6fc1e7p+0, 0x1.b4009f23a2a72p-54,
    0x1.8bfce9fcc007cp-1, 0x1.071b80e93d000p-2, 0x1.4afffe5bea704p+0, -0x1.4ffb7bf0d7d45p-54,
    0x1.899c0dabec30ep-1, 0x1.0d46b9e867000p-2, 0x1.4d000171027dep+0, -0x1.9c06471dc6a3dp-54,
    0x1.87427aa2317fbp-1, 0x1.13687334bd000p-2, 0x1.4f0000ff03ee2p+0, 0x1.77f890b85531cp-54,
    0x1.84f00acb39a08p-1, 0x1.1980d67234800p-2, 0x1.5100012dc4bd1p+0, 0x1.004657166a436p-57,
    0x1.82a49e8653e55p-1, 0x1.1f8ffe0cc8000p-2, 0x1.530001605277ap+0, -0x1.6bfcece233209p-54,
    0x1.8060195f40260p-1, 0x1.2595fd7636800p-2, 0x1.54fffecdb704cp+0, -0x1.902720505a1d7p-55,
    0x1.7e22563e0a329p-1, 0x1.2b9300914a800p-2, 0x1.56fffef5f54a9p+0, 0x1.bbfe60ec96412p-54,
    0x1.7beb377dcb5adp-1, 0x1.3187210436000p-2, 0x1.5900017e61012p+0, 0x1.87ec581afef9p-55,
    0x1.79baa679725c2p-1, 0x1.377266dec1800p-2, 0x1.5b00003c93e92p+0, -0x1.f41080abf0ccp-54,
    0x1.77907f2170657p-1, 0x1.3d54ffbaf3000p-2, 0x1.5d0001d4919bcp+0, -0x1.8812afb254729p-54,
    0x1.756cadbd6130cp-1, 0x1.432eee32fe000p-2, 0x1.5efffe7b87a89p+0, -0x1.47eb780ed6904p-54,
};
// pow's log: [3i] = 1/c, [3i+1] = logc, [3i+2] = logctail.
static const double __nd_pow_tab[384] = {
    0x1.6a00000000000p+0, -0x1.62c82f2b9c800p-2, 0x1.ab42428375680p-48,
    0x1.6800000000000p+0, -0x1.5d1bdbf580800p-2, -0x1.ca508d8e0f720p-46,
    0x1.6600000000000p+0, -0x1.5767717455800p-2, -0x1.362a4d5b6506dp-45,
    0x1.6400000000000p+0, -0x1.51aad872df800p-2, -0x1.684e49eb067d5p-49,
    0x1.6200000000000p+0, -0x1.4be5f95777800p-2, -0x1.41b6993293ee0p-47,
    0x1.6000000000000p+0, -0x1.4618bc21c6000p-2, 0x1.3d82f484c84ccp-46,
    0x1.5e00000000000p+0, -0x1.404308686a800p-2, 0x1.c42f3ed820b3ap-50,
    0x1.5c00000000000p+0, -0x1.3a64c55694800p-2, 0x1.0b1c686519460p-45,
    0x1.5a00000000000p+0, -0x1.347dd9a988000p-2, 0x1.5594dd4c58092p-45,
    0x1.5800000000000p+0, -0x1.2e8e2bae12000p-2, 0x1.67b1e99b72bd8p-45,
    0x1.5600000000000p+0, -0x1.2895a13de8800p-2, 0x1.5ca14b6cfb03fp-46,
    0x1.5600000000000p+0, -0x1.2895a13de8800p-2, 0x1.5ca14b6cfb03fp-46,
    0x1.5400000000000p+0, -0x1.22941fbcf7800p-2, -0x1.65a242853da76p-46,
    0x1.5200000000000p+0, -0x1.1c898c1699800p-2, -0x1.fafbc68e75404p-46,
    0x1.5000000000000p+0, -0x1.1675cababa800p-2, 0x1.f1fc63382a8f0p-46,
    0x1.4e00000000000p+0, -0x1.1058bf9ae4800p-2, -0x1.6a8c4fd055a66p-45,
    0x1.4c00000000000p+0, -0x1.0a324e2739000p-2, -0x1.c6bee7ef4030ep-47,
    0x1.4a00000000000p+0, -0x1.0402594b4d000p-2, -0x1.036b89ef42d7fp-48,
    0x1.4a00000000000p+0, -0x1.0402594b4d000p-2, -0x1.036b89ef42d7fp-48,
    0x1.4800000000000p+0, -0x1.fb9186d5e4000p-3, 0x1.d572aab993c87p-47,
    0x1.4600000000000p+0, -0x1.ef0adcbdc6000p-3, 0x1.b26b79c86af24p-45,
    0x1.4400000000000p+0, -0x1.e27076e2af000p-3, -0x1.72f4f543fff10p-46,
    0x1.4200000000000p+0, -0x1.d5c216b4fc000p-3, 0x1.1ba91bbca681bp-45,
    0x1.4000000000000p+0, -0x1.c8ff7c79aa000p-3, 0x1.7794f689f8434p-45,
    0x1.4000000000000p+0, -0x1.c8ff7c79aa000p-3, 0x1.7794f689f8434p-45,
    0x1.3e00000000000p+0, -0x1.bc286742d9000p-3, 0x1.94eb0318bb78fp-46,
    0x1.3c00000000000p+0, -0x1.af3c94e80c000p-3, 0x1.a4e633fcd9066p-52,
    0x1.3a00000000000p+0, -0x1.a23bc1fe2b000p-3, -0x1.58c64dc46c1eap-45,
    0x1.3a00000000000p+0, -0x1.a23bc1fe2b000p-3, -0x1.58c64dc46c1eap-45,
    0x1.3800000000000p+0, -0x1.9525a9cf45000p-3, -0x1.ad1d904c1d4e3p-45,
    0x1.3600000000000p+0, -0x1.87fa06520d000p-3, 0x1.bbdbf7fdbfa09p-45,
    0x1.3400000000000p+0, -0x1.7ab890210e000p-3, 0x1.bdb9072534a58p-45,
    0x1.3400000000000p+0, -0x1.7ab890210e000p-3, 0x1.bdb9072534a58p-45,
    0x1.3200000000000p+0, -0x1.6d60fe719d000p-3, -0x1.0e46aa3b2e266p-46,
    0x1.3000000000000p+0, -0x1.5ff3070a79000p-3, -0x1.e9e439f105039p-46,
    0x1.3000000000000p+0, -0x1.5ff3070a79000p-3, -0x1.e9e439f105039p-46,
    0x1.2e00000000000p+0, -0x1.526e5e3a1b000p-3, -0x1.0de8b90075b8fp-45,
    0x1.2c00000000000p+0, -0x1.44d2b6ccb8000p-3, 0x1.70cc16135783cp-46,
    0x1.2c00000000000p+0, -0x1.44d2b6ccb8000p-3, 0x1.70cc16135783cp-46,
    0x1.2a00000000000p+0, -0x1.371fc201e9000p-3, 0x1.178864d27543ap-48,
    0x1.2800000000000p+0, -0x1.29552f81ff000p-3, -0x1.48d301771c408p-45,
    0x1.2600000000000p+0, -0x1.1b72ad52f6000p-3, -0x1.e80a41811a396p-45,
    0x1.2600000000000p+0, -0x1.1b72ad52f6000p-3, -0x1.e80a41811a396p-45,
    0x1.2400000000000p+0, -0x1.0d77e7cd09000p-3, 0x1.a699688e85bf4p-47,
    0x1.2400000000000p+0, -0x1.0d77e7cd09000p-3, 0x1.a699688e85bf4p-47,
    0x1.2200000000000p+0, -0x1.fec9131dbe000p-4, -0x1.575545ca333f2p-45,
    0x1.2000000000000p+0, -0x1.e27076e2b0000p-4, 0x1.a342c2af0003cp-45,
    0x1.2000000000000p+0, -0x1.e27076e2b0000p-4, 0x1.a342c2af0003cp-45,
    0x1.1e00000000000p+0, -0x1.c5e548f5bc000p-4, -0x1.d0c57585fbe06p-46,
    0x1.1c00000000000p+0, -0x1.a926d3a4ae000p-4, 0x1.53935e85baac8p-45,
    0x1.1c00000000000p+0, -0x1.a926d3a4ae000p-4, 0x1.53935e85baac8p-45,
    0x1.1a00000000000p+0, -0x1.8c345d631a000p-4, 0x1.37c294d2f5668p-46,
    0x1.1a00000000000p+0, -0x1.8c345d631a000p-4, 0x1.37c294d2f5668p-46,
    0x1.1800000000000p+0, -0x1.6f0d28ae56000p-4, -0x1.69737c93373dap-45,
    0x1.1600000000000p+0, -0x1.51b073f062000p-4, 0x1.f025b61c65e57p-46,
    0x1.1600000000000p+0, -0x1.51b073f062000p-4, 0x1.f025b61c65e57p-46,
    0x1.1400000000000p+0, -0x1.341d7961be000p-4, 0x1.c5edaccf913dfp-45,
    0x1.1400000000000p+0, -0x1.341d7961be000p-4, 0x1.c5edaccf913dfp-45,
    0x1.1200000000000p+0, -0x1.16536eea38000p-4, 0x1.47c5e768fa309p-46,
    0x1.1000000000000p+0, -0x1.f0a30c0118000p-5, 0x1.d599e83368e91p-45,
    0x1.1000000000000p+0, -0x1.f0a30c0118000p-5, 0x1.d599e83368e91p-45,
    0x1.0e00000000000p+0, -0x1.b42dd71198000p-5, 0x1.c827ae5d6704cp-46,
    0x1.0e00000000000p+0, -0x1.b42dd71198000p-5, 0x1.c827ae5d6704cp-46,
    0x1.0c00000000000p+0, -0x1.77458f632c000p-5, -0x1.cfc4634f2a1eep-45,
    0x1.0c00000000000p+0, -0x1.77458f632c000p-5, -0x1.cfc4634f2a1eep-45,
    0x1.0a00000000000p+0, -0x1.39e87b9fec000p-5, 0x1.502b7f526feaap-48,
    0x1.0a00000000000p+0, -0x1.39e87b9fec000p-5, 0x1.502b7f526feaap-48,
    0x1.0800000000000p+0, -0x1.f829b0e780000p-6, -0x1.980267c7e09e4p-45,
    0x1.0800000000000p+0, -0x1.f829b0e780000p-6, -0x1.980267c7e09e4p-45,
    0x1.0600000000000p+0, -0x1.7b91b07d58000p-6, -0x1.88d5493faa639p-45,
    0x1.0400000000000p+0, -0x1.fc0a8b0fc0000p-7, -0x1.f1e7cf6d3a69cp-50,
    0x1.0400000000000p+0, -0x1.fc0a8b0fc0000p-7, -0x1.f1e7cf6d3a69cp-50,
    0x1.0200000000000p+0, -0x1.fe02a6b100000p-8, -0x1.9e23f0dda40e4p-46,
    0x1.0200000000000p+0, -0x1.fe02a6b100000p-8, -0x1.9e23f0dda40e4p-46,
    0x1.0000000000000p+0, 0x0.0000000000000p+0, 0x0.0000000000000p+0,
    0x1.0000000000000p+0, 0x0.0000000000000p+0, 0x0.0000000000000p+0,
    0x1.fc00000000000p-1, 0x1.0101575890000p-7, -0x1.0c76b999d2be8p-46,
    0x1.f800000000000p-1, 0x1.0205658938000p-6, -0x1.3dc5b06e2f7d2p-45,
    0x1.f400000000000p-1, 0x1.8492528c90000p-6, -0x1.aa0ba325a0c34p-45,
    0x1.f000000000000p-1, 0x1.0415d89e74000p-5, 0x1.111c05cf1d753p-47,
    0x1.ec00000000000p-1, 0x1.466aed42e0000p-5, -0x1.c167375bdfd28p-45,
    0x1.e800000000000p-1, 0x1.894aa149fc000p-5, -0x1.97995d05a267dp-46,
    0x1.e400000000000p-1, 0x1.ccb73cdddc000p-5, -0x1.a68f247d82807p-46,
    0x1.e200000000000p-1, 0x1.eea31c006c000p-5, -0x1.e113e4fc93b7bp-47,
    0x1.de00000000000p-1, 0x1.1973bd1466000p-4, -0x1.5325d560d9e9bp-45,
    0x1.da00000000000p-1, 0x1.3bdf5a7d1e000p-4, 0x1.cc85ea5db4ed7p-45,
    0x1.d600000000000p-1, 0x1.5e95a4d97a000p-4, -0x1.c69063c5d1d1ep-45,
    0x1.d400000000000p-1, 0x1.700d30aeac000p-4, 0x1.c1e8da99ded32p-49,
    0x1.d000000000000p-1, 0x1.9335e5d594000p-4, 0x1.3115c3abd47dap-45,
    0x1.cc00000000000p-1, 0x1.b6ac88dad6000p-4, -0x1.390802bf768e5p-46,
    0x1.ca00000000000p-1, 0x1.c885801bc4000p-4, 0x1.646d1c65aacd3p-45,
    0x1.c600000000000p-1, 0x1.ec739830a2000p-4, -0x1.dc068afe645e0p-45,
    0x1.c400000000000p-1, 0x1.fe89139dbe000p-4, -0x1.534d64fa10afdp-45,
    0x1.c000000000000p-1, 0x1.1178e8227e000p-3, 0x1.1ef78ce2d07f2p-45,
    0x1.be00000000000p-1, 0x1.1aa2b7e23f000p-3, 0x1.ca78e44389934p-45,
    0x1.ba00000000000p-1, 0x1.2d1610c868000p-3, 0x1.39d6ccb81b4a1p-47,
    0x1.b800000000000p-1, 0x1.365fcb0159000p-3, 0x1.62fa8234b7289p-51,
    0x1.b400000000000p-1, 0x1.4913d8333b000p-3, 0x1.5837954fdb678p-45,
    0x1.b200000000000p-1, 0x1.527e5e4a1b000p-3, 0x1.633e8e5697dc7p-45,
    0x1.ae00000000000p-1, 0x1.6574ebe8c1000p-3, 0x1.9cf8b2c3c2e78p-46,
    0x1.ac00000000000p-1, 0x1.6f0128b757000p-3, -0x1.5118de59c21e1p-45,
    0x1.aa00000000000p-1, 0x1.7898d85445000p-3, -0x1.c661070914305p-46,
    0x1.a600000000000p-1, 0x1.8beafeb390000p-3, -0x1.73d54aae92cd1p-47,
    0x1.a400000000000p-1, 0x1.95a5adcf70000p-3, 0x1.7f22858a0ff6fp-47,
    0x1.a000000000000p-1, 0x1.a93ed3c8ae000p-3, -0x1.8724350562169p-45,
    0x1.9e00000000000p-1, 0x1.b31d8575bd000p-3, -0x1.c358d4eace1aap-47,
    0x1.9c00000000000p-1, 0x1.bd087383be000p-3, -0x1.d4bc4595412b6p-45,
    0x1.9a00000000000p-1, 0x1.c6ffbc6f01000p-3, -0x1.1ec72c5962bd2p-48,
    0x1.9600000000000p-1, 0x1.db13db0d49000p-3, -0x1.aff2af715b035p-45,
    0x1.9400000000000p-1, 0x1.e530effe71000p-3, 0x1.212276041f430p-51,
    0x1.9200000000000p-1, 0x1.ef5ade4dd0000p-3, -0x1.a211565bb8e11p-51,
    0x1.9000000000000p-1, 0x1.f991c6cb3b000p-3, 0x1.bcbecca0cdf30p-46,
    0x1.8c00000000000p-1, 0x1.07138604d5800p-2, 0x1.89cdb16ed4e91p-48,
    0x1.8a00000000000p-1, 0x1.0c42d67616000p-2, 0x1.7188b163ceae9p-45,
    0x1.8800000000000p-1, 0x1.1178e8227e800p-2, -0x1.c210e63a5f01cp-45,
    0x1.8600000000000p-1, 0x1.16b5ccbacf800p-2, 0x1.b9acdf7a51681p-45,
    0x1.8400000000000p-1, 0x1.1bf99635a6800p-2, 0x1.ca6ed5147bdb7p-45,
    0x1.8200000000000p-1, 0x1.214456d0eb800p-2, 0x1.a87deba46baeap-47,
    0x1.7e00000000000p-1, 0x1.2bef07cdc9000p-2, 0x1.a9cfa4a5004f4p-45,
    0x1.7c00000000000p-1, 0x1.314f1e1d36000p-2, -0x1.8e27ad3213cb8p-45,
    0x1.7a00000000000p-1, 0x1.36b6776be1000p-2, 0x1.16ecdb0f177c8p-46,
    0x1.7800000000000p-1, 0x1.3c25277333000p-2, 0x1.83b54b606bd5cp-46,
    0x1.7600000000000p-1, 0x1.419b423d5e800p-2, 0x1.8e436ec90e09dp-47,
    0x1.7400000000000p-1, 0x1.4718dc271c800p-2, -0x1.f27ce0967d675p-45,
    0x1.7200000000000p-1, 0x1.4c9e09e173000p-2, -0x1.e20891b0ad8a4p-45,
    0x1.7000000000000p-1, 0x1.522ae0738a000p-2, 0x1.ebe708164c759p-45,
    0x1.6e00000000000p-1, 0x1.57bf753c8d000p-2, 0x1.fadedee5d40efp-46,
    0x1.6c00000000000p-1, 0x1.5d5bddf596000p-2, -0x1.a0b2a08a465dcp-47,
};
// 2/pi in 24-bit chunks: ipio2[i] * 2^(-24(i+1)); 66 cover every double.
static const int32_t __nd_ipio2[66] = {
    0xA2F983, 0x6E4E44, 0x1529FC, 0x2757D1, 0xF534DD, 0xC0DB62,
    0x95993C, 0x439041, 0xFE5163, 0xABDEBB, 0xC561B7, 0x246E3A,
    0x424DD2, 0xE00649, 0x2EEA09, 0xD1921C, 0xFE1DEB, 0x1CB129,
    0xA73EE8, 0x8235F5, 0x2EBB44, 0x84E99C, 0x7026B4, 0x5F7E41,
    0x3991D6, 0x398353, 0x39F49C, 0x845F8B, 0xBDF928, 0x3B1FF8,
    0x97FFDE, 0x05980F, 0xEF2F11, 0x8B5A0A, 0x6D1F6D, 0x367ECF,
    0x27CB09, 0xB74F46, 0x3F669E, 0x5FEA2D, 0x7527BA, 0xC7EBE5,
    0xF17B3D, 0x0739F7, 0x8A5292, 0xEA6BFB, 0x5FB11F, 0x8D5D08,
    0x560330, 0x46FC7B, 0x6BABF0, 0xCFBC20, 0x9AF436, 0x1DA9E3,
    0x91615E, 0xE61B08, 0x659985, 0x5F14A0, 0x68408D, 0xFFD880,
    0x4D7327, 0x310606, 0x1556CA, 0x73A8C9, 0x60E27B, 0xC08C6B,
};


// ── exp ──────────────────────────────────────────────────────────────
// exp(x) = 2^(k/N) exp(r), N = 128, x = k ln2/N + r, |r| <= ln2/2N.
static const double __nd_exp_invln2N = 0x1.71547652b82fep0 * 128;
static const double __nd_exp_shift = 0x1.8p52;
static const double __nd_exp_negln2hiN = -0x1.62e42fefa0000p-8;
static const double __nd_exp_negln2loN = -0x1.cf79abc9e3b3ap-47;
static const double __nd_exp_C2 = 0x1.ffffffffffdbdp-2;
static const double __nd_exp_C3 = 0x1.555555555543cp-3;
static const double __nd_exp_C4 = 0x1.55555cf172b91p-5;
static const double __nd_exp_C5 = 0x1.1111167a4d017p-7;
static inline uint32_t __nd_top12(double x) { return (uint32_t)(__nd_u64(x) >> 52); }
// scale*(1+tmp) where scale's computed exponent may have overflowed (k > 0)
// or the result is subnormal (k < 0), rounded once.
static __ND_COLD double __nd_exp_special(double tmp, uint64_t sbits, uint64_t ki) {
    double scale, y;
    if ((ki & 0x80000000) == 0) {
        sbits = sbits - (1009ULL << 52);
        scale = __nd_f64(sbits);
        return 0x1p1009 * (scale + scale * tmp);
    }
    sbits = sbits + (1022ULL << 52);
    scale = __nd_f64(sbits);
    y = scale + scale * tmp;
    if (__nd_fabs(y) < 1.0) {
        double hi, lo, one = 1.0;
        if (y < 0.0) one = -1.0;
        lo = scale - y + scale * tmp;
        hi = one + y;
        lo = one - hi + y + lo;
        y = (hi + lo) - one;
        if (y == 0.0) y = __nd_f64(sbits & 0x8000000000000000ULL);
    }
    return 0x1p-1022 * y;
}
// sign * exp(x + xtail), |xtail| < 2^-8/N; sign_bias is 0 or 0x800 << 7
// (the sign bit, placed where the table index's exponent is added).
static inline double __nd_exp_inline(double x, double xtail, uint32_t sign_bias) {
    uint32_t abstop = __nd_top12(x) & 0x7ff;
    uint64_t ki, idx, top, sbits;
    double kd, z, r, r2, scale, tail, tmp;
    if (abstop - __nd_top12(0x1p-54) >= __nd_top12(512.0) - __nd_top12(0x1p-54)) {
        if (abstop - __nd_top12(0x1p-54) >= 0x80000000) {
            double one = 1.0 + x;
            return sign_bias ? -one : one;
        }
        if (abstop >= __nd_top12(1024.0)) {
            double v = (__nd_u64(x) >> 63) ? 0.0 : __nd_f64(0x7ff0000000000000ULL);
            return sign_bias ? -v : v;
        }
        abstop = 0;   // large |x|: the special case below
    }
    z = __nd_exp_invln2N * x;
    kd = z + __nd_exp_shift;
    ki = __nd_u64(kd);
    kd = kd - __nd_exp_shift;
    r = x + kd * __nd_exp_negln2hiN + kd * __nd_exp_negln2loN;
    r = r + xtail;
    idx = 2 * (ki % 128);
    top = (ki + sign_bias) << (52 - 7);
    tail = __nd_f64(__nd_exp_tab[idx]);
    sbits = __nd_exp_tab[idx + 1] + top;
    r2 = r * r;
    tmp = tail + r + r2 * (__nd_exp_C2 + r * __nd_exp_C3) + r2 * r2 * (__nd_exp_C4 + r * __nd_exp_C5);
    if (abstop == 0) return __nd_exp_special(tmp, sbits, ki);
    scale = __nd_f64(sbits);
    return scale + scale * tmp;
}
static inline double __nd_exp(double x) {
    uint32_t abstop = __nd_top12(x) & 0x7ff;
    if (abstop >= __nd_top12(1024.0)) {
        if (__nd_u64(x) == 0xfff0000000000000ULL) return 0.0;   // exp(-inf)
        if (abstop == 0x7ff) return 1.0 + x;                     // inf, nan
        return (__nd_u64(x) >> 63) ? 0.0 : __nd_f64(0x7ff0000000000000ULL);
    }
    return __nd_exp_inline(x, 0.0, 0);
}

// ── log ──────────────────────────────────────────────────────────────
// log(x) = k ln2 + log(c) + log1p(z/c - 1), x = 2^k z, z in [0x1.6p-1, 0x1.6p0).
static const double __nd_log_ln2hi = 0x1.62e42fefa3800p-1;
static const double __nd_log_ln2lo = 0x1.ef35793c76730p-45;
static const double __nd_log_A[5] = {
    -0x1.0000000000001p-1, 0x1.555555551305bp-2, -0x1.fffffffeb459p-3,
    0x1.999b324f10111p-3, -0x1.55575e506c89fp-3 };
static const double __nd_log_B[11] = {
    -0x1p-1, 0x1.5555555555577p-2, -0x1.ffffffffffdcbp-3, 0x1.999999995dd0cp-3,
    -0x1.55555556745a7p-3, 0x1.24924a344de3p-3, -0x1.fffffa4423d65p-4,
    0x1.c7184282ad6cap-4, -0x1.999eb43b068ffp-4, 0x1.78182f7afd085p-4,
    -0x1.5521375d145cdp-4 };
// log x for x close to 1 (1 - 2^-4 <= x < 1 + 0x1.09p-4): a longer
// polynomial in x - 1, worst error about 0.507 ulp.
static __ND_COLD double __nd_log_near1(double x) {
    const double *B = __nd_log_B;
    double w, r, r2, r3, y, hi, lo, rhi, rlo;
    if (__nd_u64(x) == __nd_u64(1.0)) return 0.0;
    r = x - 1.0;
    r2 = r * r;
    r3 = r * r2;
    y = r3 * (B[1] + r * B[2] + r2 * B[3] +
              r3 * (B[4] + r * B[5] + r2 * B[6] +
                    r3 * (B[7] + r * B[8] + r2 * B[9] + r3 * B[10])));
    w = r * 0x1p27;
    rhi = r + w - w;
    rlo = r - rhi;
    w = rhi * rhi * B[0];
    hi = r + w;
    lo = r - hi + w;
    lo = lo + B[0] * rlo * (rhi + r);
    y = y + lo;
    y = y + hi;
    return y;
}
static inline double __nd_log(double x) {
    const double *A = __nd_log_A;
    double w, z, r, r2, y, invc, logc, kd, hi, lo;
    uint64_t ix = __nd_u64(x), iz, tmp;
    uint32_t top = (uint32_t)(ix >> 48);
    int k, i;
    if (ix - __nd_u64(1.0 - 0x1p-4) < __nd_u64(1.0 + 0x1.09p-4) - __nd_u64(1.0 - 0x1p-4)) return __nd_log_near1(x);
    if (top - 0x0010 >= 0x7ff0 - 0x0010) {
        // x < 0x1p-1022, inf or nan.
        if (ix * 2 == 0) return -__nd_f64(0x7ff0000000000000ULL);
        if (ix == 0x7ff0000000000000ULL) return x;
        if ((top & 0x7ff0) == 0x7ff0 && (ix << 12) != 0) return x;        // nan
        if (top & 0x8000) return __nd_f64(0x7ff8000000000000ULL);         // x < 0, -inf
        ix = __nd_u64(x * 0x1p52);   // subnormal: normalize
        ix = ix - (52ULL << 52);
    }
    tmp = ix - 0x3fe6000000000000ULL;
    i = (int)((tmp >> (52 - 7)) % 128);
    k = (int)((int64_t)tmp >> 52);
    iz = ix - (tmp & (0xfffULL << 52));
    invc = __nd_log_tab[4 * i];
    logc = __nd_log_tab[4 * i + 1];
    z = __nd_f64(iz);
    r = (z - __nd_log_tab[4 * i + 2] - __nd_log_tab[4 * i + 3]) * invc;
    kd = (double)k;
    w = kd * __nd_log_ln2hi + logc;
    hi = w + r;
    lo = w - hi + r + kd * __nd_log_ln2lo;
    r2 = r * r;
    y = lo + r2 * A[0] + r * r2 * (A[1] + r * A[2] + r2 * (A[3] + r * A[4])) + hi;
    return y;
}

// ── pow ──────────────────────────────────────────────────────────────
static const double __nd_pow_ln2hi = 0x1.62e42fefa3800p-1;
static const double __nd_pow_ln2lo = 0x1.ef35793c76730p-45;
static const double __nd_pow_A[7] = {
    -0x1p-1, 0x1.555555555556p-2 * -2, -0x1.0000000000006p-2 * -2,
    0x1.999999959554ep-3 * 4, -0x1.555555529a47ap-3 * 4,
    0x1.2495b9b4845e9p-3 * -8, -0x1.0002b8b263fc3p-3 * -8 };
// log(x) as hi + *tail, about 15 bits beyond a double; ix is x's bits,
// a subnormal x normalized with the sign bit as exponent.
static inline double __nd_pow_log(uint64_t ix, double *tail) {
    const double *A = __nd_pow_A;
    double z, r, y, invc, logc, logctail, kd, hi, t1, t2, lo, lo1, lo2, p;
    double zhi, zlo, rhi, rlo, ar, ar2, ar3, lo3, lo4, arhi, arhi2;
    uint64_t iz, tmp;
    int k, i;
    tmp = ix - 0x3fe6955500000000ULL;
    i = (int)((tmp >> (52 - 7)) % 128);
    k = (int)((int64_t)tmp >> 52);
    iz = ix - (tmp & (0xfffULL << 52));
    z = __nd_f64(iz);
    kd = (double)k;
    invc = __nd_pow_tab[3 * i];
    logc = __nd_pow_tab[3 * i + 1];
    logctail = __nd_pow_tab[3 * i + 2];
    // Split z so rhi, rlo and rhi*rhi are exact and |rlo| <= |r|.
    zhi = __nd_f64((iz + (1ULL << 31)) & (~0ULL << 32));
    zlo = z - zhi;
    rhi = zhi * invc - 1.0;
    rlo = zlo * invc;
    r = rhi + rlo;
    t1 = kd * __nd_pow_ln2hi + logc;
    t2 = t1 + r;
    lo1 = kd * __nd_pow_ln2lo + logctail;
    lo2 = t1 - t2 + r;
    ar = A[0] * r;
    ar2 = r * ar;
    ar3 = r * ar2;
    arhi = A[0] * rhi;
    arhi2 = rhi * arhi;
    hi = t2 + arhi2;
    lo3 = rlo * (ar + arhi);
    lo4 = t2 - hi + arhi2;
    p = (ar3 * (A[1] + r * A[2] + ar2 * (A[3] + r * A[4] + ar2 * (A[5] + r * A[6]))));
    lo = lo1 + lo2 + lo3 + lo4 + p;
    y = hi + lo;
    *tail = hi - y + lo;
    return y;
}
// 0 if not an integer, 1 if odd, 2 if even; iy: a nonzero finite double's bits.
static inline int __nd_checkint(uint64_t iy) {
    int e = (int)(iy >> 52 & 0x7ff);
    if (e < 0x3ff) return 0;
    if (e > 0x3ff + 52) return 2;
    if (iy & ((1ULL << (0x3ff + 52 - e)) - 1)) return 0;
    if (iy & (1ULL << (0x3ff + 52 - e))) return 1;
    return 2;
}
// Is i the bits of 0, inf or nan?
static inline int __nd_zeroinfnan(uint64_t i) {
    return 2 * i - 1 >= 2 * 0x7ff0000000000000ULL - 1;
}
static inline double __nd_pow(double x, double y) {
    const double inf = __nd_f64(0x7ff0000000000000ULL);
    uint32_t sign_bias = 0;
    uint64_t ix = __nd_u64(x), iy = __nd_u64(y);
    uint32_t topx = __nd_top12(x), topy = __nd_top12(y);
    double lo, hi, yhi, ylo, lhi, llo, ehi, elo;
    if (topx - 0x001 >= 0x7ff - 0x001 || (topy & 0x7ff) - 0x3be >= 0x43e - 0x3be) {
        // x < 0x1p-1022, inf or nan; or |y| < 0x1p-65, |y| >= 0x1p63 or nan.
        if (__nd_zeroinfnan(iy)) {
            if (2 * iy == 0) return 1.0;
            if (ix == __nd_u64(1.0)) return 1.0;
            if (2 * ix > 2 * 0x7ff0000000000000ULL) return __nd_nan_of(x);   // x NaN: x (not x + y,
            if (2 * iy > 2 * 0x7ff0000000000000ULL) return __nd_nan_of(y);   // whose pick of two NaNs varies)
            if (2 * ix == 2 * __nd_u64(1.0)) return 1.0;
            if ((2 * ix < 2 * __nd_u64(1.0)) == !(iy >> 63)) return 0.0;
            return y * y;
        }
        if (__nd_zeroinfnan(ix)) {
            double x2 = x * x;
            if ((ix >> 63) && __nd_checkint(iy) == 1) x2 = -x2;
            return (iy >> 63) ? 1 / x2 : x2;
        }
        // x and y are nonzero and finite.
        if (ix >> 63) {
            int yint = __nd_checkint(iy);
            if (yint == 0) return __nd_f64(0x7ff8000000000000ULL);
            if (yint == 1) sign_bias = 0x800 << 7;
            ix = ix & 0x7fffffffffffffffULL;
            topx = topx & 0x7ff;
        }
        if ((topy & 0x7ff) - 0x3be >= 0x43e - 0x3be) {
            double v;
            if (ix == __nd_u64(1.0)) return sign_bias ? -1.0 : 1.0;
            if ((topy & 0x7ff) < 0x3be) v = ix > __nd_u64(1.0) ? 1.0 + y : 1.0 - y;
            else v = (ix > __nd_u64(1.0)) == (topy < 0x800) ? inf : 0.0;
            return sign_bias ? -v : v;
        }
        if (topx == 0) {
            ix = __nd_u64(x * 0x1p52);
            ix = ix & 0x7fffffffffffffffULL;
            ix = ix - (52ULL << 52);
        }
    }
    hi = __nd_pow_log(ix, &lo);
    yhi = __nd_f64(iy & (~0ULL << 27));
    ylo = y - yhi;
    lhi = __nd_f64(__nd_u64(hi) & (~0ULL << 27));
    llo = hi - lhi + lo;
    ehi = yhi * lhi;
    elo = ylo * lhi + y * llo;
    return __nd_exp_inline(ehi, elo, sign_bias);
}

// ── sin, cos (fdlibm) ────────────────────────────────────────────────
// sin and cos of x + y on [-pi/4, pi/4], y the tail of x (iy = 0: y is 0).
static inline double __nd_ksin(double x, double y, int iy) {
    const double S1 = -1.66666666666666324348e-01, S2 = 8.33333333332248946124e-03,
                 S3 = -1.98412698298579493134e-04, S4 = 2.75573137070700676789e-06,
                 S5 = -2.50507602534068634195e-08, S6 = 1.58969099521155010221e-10;
    double z = x * x, w = z * z;
    double r = S2 + z * (S3 + z * S4) + z * w * (S5 + z * S6);
    double v = z * x;
    if (iy == 0) return x + v * (S1 + z * r);
    return x - ((z * (0.5 * y - v * r) - y) - v * S1);
}
static inline double __nd_kcos(double x, double y) {
    const double C1 = 4.16666666666666019037e-02, C2 = -1.38888888888741095749e-03,
                 C3 = 2.48015872894767294178e-05, C4 = -2.75573143513906633035e-07,
                 C5 = 2.08757232129817482790e-09, C6 = -1.13596475577881948265e-11;
    double z = x * x, w = z * z;
    double r = z * (C1 + z * (C2 + z * C3)) + w * w * (C4 + z * (C5 + z * C6));
    double hz = 0.5 * z;
    w = 1.0 - hz;
    return w + (((1.0 - w) - hz) + (z * r - x * y));
}
// Payne-Hanek for |x| >= 2^20 pi/2: x = sum tx[0..nx) 2^(e0 - 24 i) in
// 24-bit chunks; y[0] + y[1] = x mod pi/2, the quadrant returned (mod 8).
static __ND_COLD int __nd_rem_pio2_large(const double *x, double *y, int e0, int nx) {
    static const double PIo2[8] = {
        1.57079625129699707031e+00, 7.54978941586159635335e-08,
        5.39030252995776476554e-15, 3.28200341580791294123e-22,
        1.27065575308067607349e-29, 1.22933308981111328932e-36,
        2.73370053816464559624e-44, 2.16741683877804819444e-51 };
    int32_t jz, jx, jv, jp, jk, carry, n, iq[20], i, j, k, m, q0, ih;
    double z, fw, f[20], fq[20], q[20];
    fq[0] = 0.0;   // (always written below; this tells a compiler so)
    jk = 4;   // prec 1 (double)
    jp = jk;
    jx = nx - 1;
    jv = (e0 - 3) / 24;
    if (jv < 0) jv = 0;
    q0 = e0 - 24 * (jv + 1);
    j = jv - jx;
    m = jx + jk;
    for (i = 0; i <= m; i++, j++) f[i] = j < 0 ? 0.0 : (double)__nd_ipio2[j];
    for (i = 0; i <= jk; i++) {
        for (j = 0, fw = 0.0; j <= jx; j++) fw = fw + x[j] * f[jx + i - j];
        q[i] = fw;
    }
    jz = jk;
    for (;;) {
        // Distill q[] into iq[], reversed.
        for (i = 0, j = jz, z = q[jz]; j > 0; i++, j--) {
            fw = (double)(int32_t)(0x1p-24 * z);
            iq[i] = (int32_t)(z - 0x1p24 * fw);
            z = q[j - 1] + fw;
        }
        z = __nd_scalbn(z, q0);
        z = z - 8.0 * __nd_floor_pos(z * 0.125);
        n = (int32_t)z;
        z = z - (double)n;
        ih = 0;
        if (q0 > 0) {
            i = iq[jz - 1] >> (24 - q0);
            n = n + i;
            iq[jz - 1] = iq[jz - 1] - (i << (24 - q0));
            ih = iq[jz - 1] >> (23 - q0);
        } else if (q0 == 0) ih = iq[jz - 1] >> 23;
        else if (z >= 0.5) ih = 2;
        if (ih > 0) {   // q > 0.5: take 1 - q
            n = n + 1;
            carry = 0;
            for (i = 0; i < jz; i++) {
                j = iq[i];
                if (carry == 0) {
                    if (j != 0) { carry = 1; iq[i] = 0x1000000 - j; }
                } else iq[i] = 0xffffff - j;
            }
            if (q0 == 1) iq[jz - 1] = iq[jz - 1] & 0x7fffff;
            else if (q0 == 2) iq[jz - 1] = iq[jz - 1] & 0x3fffff;
            if (ih == 2) {
                z = 1.0 - z;
                if (carry != 0) z = z - __nd_scalbn(1.0, q0);
            }
        }
        if (z == 0.0) {   // recompute with more terms when the fraction cancelled
            j = 0;
            for (i = jz - 1; i >= jk; i--) j = j | iq[i];
            if (j == 0) {
                for (k = 1; iq[jk - k] == 0; k++) {}
                for (i = jz + 1; i <= jz + k; i++) {
                    f[jx + i] = (double)__nd_ipio2[jv + i];
                    for (j = 0, fw = 0.0; j <= jx; j++) fw = fw + x[j] * f[jx + i - j];
                    q[i] = fw;
                }
                jz = jz + k;
                continue;
            }
        }
        break;
    }
    if (z == 0.0) {
        jz = jz - 1;
        q0 = q0 - 24;
        while (iq[jz] == 0) { jz--; q0 = q0 - 24; }
    } else {
        z = __nd_scalbn(z, -q0);
        if (z >= 0x1p24) {
            fw = (double)(int32_t)(0x1p-24 * z);
            iq[jz] = (int32_t)(z - 0x1p24 * fw);
            jz = jz + 1;
            q0 = q0 + 24;
            iq[jz] = (int32_t)fw;
        } else iq[jz] = (int32_t)z;
    }
    fw = __nd_scalbn(1.0, q0);
    for (i = jz; i >= 0; i--) { q[i] = fw * (double)iq[i]; fw = fw * 0x1p-24; }
    for (i = jz; i >= 0; i--) {
        for (fw = 0.0, k = 0; k <= jp && k <= jz - i; k++) fw = fw + PIo2[k] * q[i + k];
        fq[jz - i] = fw;
    }
    fw = 0.0;
    for (i = jz; i >= 0; i--) fw = fw + fq[i];
    y[0] = ih == 0 ? fw : -fw;
    fw = fq[0] - fw;
    for (i = 1; i <= jz; i++) fw = fw + fq[i];
    y[1] = ih == 0 ? fw : -fw;
    return n & 7;
}
// x mod pi/2 as y[0] + y[1], |y| <= pi/4 (about); the quadrant returned.
// fdlibm's, without its separate one-round paths for |x| <= 9pi/4: every
// |x| < 2^20 pi/2 takes the Cody-Waite path, which is as accurate there
// and has no branch that depends on the quadrant.
static inline int __nd_rem_pio2(double x, double *y) {
    const double toint = 1.5 / 2.2204460492503131e-16,
                 invpio2 = 6.36619772367581382433e-01,
                 pio2_1 = 1.57079632673412561417e+00, pio2_1t = 6.07710050650619224932e-11,
                 pio2_2 = 6.07710050630396597660e-11, pio2_2t = 2.02226624879595063154e-21,
                 pio2_3 = 2.02226624871116645580e-21, pio2_3t = 8.47842766036889956997e-32;
    uint64_t u = __nd_u64(x);
    double z, w, t, r, fn, tx[3], ty[2];
    uint32_t ix = (uint32_t)(u >> 32) & 0x7fffffff;
    int sign = (int)(u >> 63), n, ex, ey, i;
    if (ix < 0x413921fb) {   // |x| ~< 2^20 pi/2: Cody-Waite in up to three rounds
        // fn = rint(x 2/pi) (round to nearest, the IEEE default); with
        // |x| < 2^20 pi/2 the first round's r - w is within pi/4 + 2^-33.
        fn = x * invpio2 + toint - toint;
        n = (int32_t)fn;
        r = x - fn * pio2_1;   // exact: fn has at most 21 bits, pio2_1 33
        w = fn * pio2_1t;
        y[0] = r - w;
        ey = (int)(__nd_u64(y[0]) >> 52 & 0x7ff);
        ex = (int)(ix >> 20);
        if (ex - ey > 16) {
            t = r;
            w = fn * pio2_2;
            r = t - w;
            w = fn * pio2_2t - ((t - r) - w);
            y[0] = r - w;
            ey = (int)(__nd_u64(y[0]) >> 52 & 0x7ff);
            if (ex - ey > 49) {
                t = r;
                w = fn * pio2_3;
                r = t - w;
                w = fn * pio2_3t - ((t - r) - w);
                y[0] = r - w;
            }
        }
        y[1] = (r - y[0]) - w;
        return n;
    }
    if (ix >= 0x7ff00000) { y[0] = y[1] = __nd_nan_of(x); return 0; }   // inf, nan (callers check first)
    // z = |x| scaled to [2^23, 2^24), cut into 24-bit chunks.
    z = __nd_f64((u & (~0ULL >> 12)) | ((uint64_t)(0x3ff + 23) << 52));
    for (i = 0; i < 2; i++) {
        tx[i] = (double)(int32_t)z;
        z = (z - tx[i]) * 0x1p24;
    }
    tx[i] = z;
    while (tx[i] == 0.0) i--;
    n = __nd_rem_pio2_large(tx, ty, (int)(ix >> 20) - (0x3ff + 23), i + 1);
    if (sign) { y[0] = -ty[0]; y[1] = -ty[1]; return -n; }
    y[0] = ty[0];
    y[1] = ty[1];
    return n;
}
// sin (n = quadrant) or cos (n + 1) of y[0] + y[1] + n pi/2. A switch on
// the quadrant: computing both kernels and picking one without a branch
// was slower on sorted and on random arguments alike (twice the
// polynomial work costs more than a mispredicted quadrant).
static inline double __nd_sin_q(const double *y, unsigned n) {
    switch (n & 3) {
    case 0: return __nd_ksin(y[0], y[1], 1);
    case 1: return __nd_kcos(y[0], y[1]);
    case 2: return -__nd_ksin(y[0], y[1], 1);
    default: return -__nd_kcos(y[0], y[1]);
    }
}
static inline double __nd_sin(double x) {
    double y[2];
    uint32_t ix = __nd_hi(x) & 0x7fffffff;
    if (ix <= 0x3fe921fb) {
        if (ix < 0x3e500000) return x;   // |x| < 2^-26
        return __nd_ksin(x, 0.0, 0);
    }
    if (ix >= 0x7ff00000) return __nd_nan_of(x);
    return __nd_sin_q(y, (unsigned)__nd_rem_pio2(x, y));
}
static inline double __nd_cos(double x) {
    double y[2];
    uint32_t ix = __nd_hi(x) & 0x7fffffff;
    if (ix <= 0x3fe921fb) {
        if (ix < 0x3e46a09e) return 1.0;   // |x| < 2^-27 sqrt(2)
        return __nd_kcos(x, 0.0);
    }
    if (ix >= 0x7ff00000) return __nd_nan_of(x);
    return __nd_sin_q(y, (unsigned)__nd_rem_pio2(x, y) + 1);   // cos x = sin(x + pi/2)
}

// ── expm1, log1p, tanh (fdlibm) ──────────────────────────────────────
static inline double __nd_expm1(double x) {
    const double o_threshold = 7.09782712893383973096e+02,
                 ln2_hi = 6.93147180369123816490e-01, ln2_lo = 1.90821492927058770002e-10,
                 invln2 = 1.44269504088896338700e+00,
                 Q1 = -3.33333333333331316428e-02, Q2 = 1.58730158725481460165e-03,
                 Q3 = -7.93650757867487942473e-05, Q4 = 4.00821782732936239552e-06,
                 Q5 = -2.01099218183624371326e-07;
    double y, hi, lo, c = 0.0, t, e, hxs, hfx, r1, twopk;
    uint64_t u = __nd_u64(x);
    uint32_t hx = (uint32_t)(u >> 32) & 0x7fffffff;
    int k, sign = (int)(u >> 63);
    if (hx >= 0x4043687a) {   // |x| >= 56 ln2
        if (x != x) return x;
        if (sign) return -1;
        if (x > o_threshold) return x * 0x1p1023;
    }
    if (hx > 0x3fd62e42) {   // |x| > 0.5 ln2
        if (hx < 0x3ff0a2b2) {   // and < 1.5 ln2
            if (!sign) { hi = x - ln2_hi; lo = ln2_lo; k = 1; }
            else { hi = x + ln2_hi; lo = -ln2_lo; k = -1; }
        } else {
            k = (int)(invln2 * x + (sign ? -0.5 : 0.5));
            t = k;
            hi = x - t * ln2_hi;
            lo = t * ln2_lo;
        }
        x = hi - lo;
        c = (hi - x) - lo;
    } else if (hx < 0x3c900000) {   // |x| < 2^-54
        return x;
    } else k = 0;
    hfx = 0.5 * x;
    hxs = x * hfx;
    r1 = 1.0 + hxs * (Q1 + hxs * (Q2 + hxs * (Q3 + hxs * (Q4 + hxs * Q5))));
    t = 3.0 - r1 * hfx;
    e = hxs * ((r1 - t) / (6.0 - x * t));
    if (k == 0) return x - (x * e - hxs);
    e = x * (e - c) - c;
    e = e - hxs;
    if (k == -1) return 0.5 * (x - e) - 0.5;
    if (k == 1) {
        if (x < -0.25) return -2.0 * (e - (x + 0.5));
        return 1.0 + 2.0 * (x - e);
    }
    twopk = __nd_f64((uint64_t)(0x3ff + k) << 52);
    if (k < 0 || k > 56) {
        y = x - e + 1.0;
        if (k == 1024) y = y * 2.0 * 0x1p1023;
        else y = y * twopk;
        return y - 1.0;
    }
    if (k < 20) y = (x - e + (1 - __nd_f64((uint64_t)(0x3ff - k) << 52))) * twopk;
    else y = (x - (e + __nd_f64((uint64_t)(0x3ff - k) << 52)) + 1) * twopk;
    return y;
}
static inline double __nd_log1p(double x) {
    const double ln2_hi = 6.93147180369123816490e-01, ln2_lo = 1.90821492927058770002e-10,
                 Lg1 = 6.666666666666735130e-01, Lg2 = 3.999999999940941908e-01,
                 Lg3 = 2.857142874366239149e-01, Lg4 = 2.222219843214978396e-01,
                 Lg5 = 1.818357216161805012e-01, Lg6 = 1.531383769920937332e-01,
                 Lg7 = 1.479819860511658591e-01;
    uint64_t u = __nd_u64(x);
    double hfsq, f = 0.0, c = 0.0, s, z, R, w, t1, t2, dk, uf;
    uint32_t hx = (uint32_t)(u >> 32), hu;
    int k = 1;
    if (hx < 0x3fda827a || hx >> 31) {   // 1 + x < sqrt(2)+
        if (hx >= 0xbff00000) {   // x <= -1
            if (x == -1) return -__nd_f64(0x7ff0000000000000ULL);
            return __nd_f64(0x7ff8000000000000ULL);
        }
        if (hx << 1 < 0x3ca00000u << 1) return x;   // |x| < 2^-53
        if (hx <= 0xbfd2bec4) { k = 0; c = 0; f = x; }   // sqrt(2)/2- <= 1 + x < sqrt(2)+
    } else if (hx >= 0x7ff00000) return x;
    if (k) {
        uf = 1 + x;
        u = __nd_u64(uf);
        hu = (uint32_t)(u >> 32);
        hu = hu + (0x3ff00000 - 0x3fe6a09e);
        k = (int)(hu >> 20) - 0x3ff;
        if (k < 54) {   // log(1+x) - log(u), without underflow in c/u
            c = k >= 2 ? 1 - (uf - x) : x - (uf - 1);
            c = c / uf;
        } else c = 0;
        hu = (hu & 0x000fffff) + 0x3fe6a09e;
        u = (uint64_t)hu << 32 | (u & 0xffffffff);
        f = __nd_f64(u) - 1;
    }
    hfsq = 0.5 * f * f;
    s = f / (2.0 + f);
    z = s * s;
    w = z * z;
    t1 = w * (Lg2 + w * (Lg4 + w * Lg6));
    t2 = z * (Lg1 + w * (Lg3 + w * (Lg5 + w * Lg7)));
    R = t2 + t1;
    dk = k;
    return s * (hfsq + R) + (dk * ln2_lo + c) - hfsq + f + dk * ln2_hi;
}
// tanh x = x + x z P(z), z = x^2, for |x| <= 0.5493: the Taylor series,
// c_n = 2^2n (2^2n - 1) B_2n / (2n)!, cut after x^37 (the rest is under
// 2^-57 x there). fdlibm's expm1(2x) / (expm1(2x) + 2) was up to 2 ulp off
// on this range (expm1's error, amplified); x plus a small correction is
// under 0.6 ulp.
static const double __nd_tanh_c[18] = {
    -0x1.5555555555555p-2, 0x1.1111111111111p-3, -0x1.ba1ba1ba1ba1cp-5, 0x1.664f4882c10fap-6,
    -0x1.226e355e6c23dp-7, 0x1.d6d3d0e157de0p-9, -0x1.7da36452b75e3p-10, 0x1.3558248036744p-11,
    -0x1.f57d7734d1664p-13, 0x1.967e18afcafadp-14, -0x1.497d8eea25259p-15, 0x1.0b132d39a6050p-16,
    -0x1.b0f72d3ee24e9p-18, 0x1.5ef2da474e5b7p-19, -0x1.1c77df95c1c0dp-20, 0x1.cd299de4ae6bbp-22,
    -0x1.75cde6563fed9p-23, 0x1.2efe8db3aff1fp-24 };
// a * b = p + e exactly (Dekker), with + - * only: no fma. |a|, |b| < 2^995.
static inline void __nd_two_prod(double a, double b, double *p, double *e) {
    const double sp = 134217729.0;   // 2^27 + 1
    double ta = sp * a, ah = ta - (ta - a), al = a - ah;
    double tb = sp * b, bh = tb - (tb - b), bl = b - bh;
    *p = a * b;
    *e = ((ah * bh - *p) + ah * bl + al * bh) + al * bl;
}
static inline double __nd_tanh(double x) {
    uint64_t u = __nd_u64(x);
    uint32_t w;
    int sign = (int)(u >> 63);
    double t;
    u = u & 0x7fffffffffffffffULL;
    x = __nd_f64(u);
    w = (uint32_t)(u >> 32);
    if (w > 0x3fe193ea) {   // |x| > log(3)/2 ~= 0.5493 or nan
        if (w > 0x40340000) t = 1 - 0 / x;   // |x| > 20 or nan
        else {
            // 1 - 2 / (e^2x + 1), with e^2x + 1 and the quotient carried
            // as double-doubles: only exp's 0.51 ulp is left, damped by
            // 2s / (s^2 - 1) <= 0.75, plus the last rounding.
            double s = __nd_exp(2 * x), d = s + 1, dl = (s - d) + 1;   // s + 1 = d + dl exactly (s >= 3)
            double q = 2 / d, p, pe, ql, h, e;
            __nd_two_prod(q, d, &p, &pe);
            ql = (((2 - p) - pe) - q * dl) / d;   // 2 / (d + dl) = q + ql
            h = 1 - q;
            e = (1 - h) - q;                      // 1 - q = h + e exactly (q < 1)
            t = h + (e - ql);
        }
    } else if (w >= 0x3e300000) {   // 2^-28 <= |x| <= 0.5493
        // tanh x = x + x^3 p, p = c0 + z P1(z). x^3 and c0 + z P1 are carried
        // as double-doubles (z P1 is under 0.04 of c0), so the correction
        // x^3 p, up to a tenth of the result, is good to a few 2^-60 and the
        // last addition is the one rounding that matters: under 0.6 ulp.
        // P1 by Estrin's scheme: five levels instead of a 16-step chain.
        const double *c = __nd_tanh_c;
        const double c0l = -0x1.5555555555555p-56;   // -1/3 - c[0]
        double zh, zl, x3h, x3e, x3l, z, z2, z4, z8, u, ph, pl, ch, ce, cl, s, e;
        __nd_two_prod(x, x, &zh, &zl);
        __nd_two_prod(x, zh, &x3h, &x3e);
        x3l = x3e + x * zl;
        z = zh; z2 = z * z; z4 = z2 * z2; z8 = z4 * z4;
        {
            double p12 = c[1] + c[2] * z, p34 = c[3] + c[4] * z, p56 = c[5] + c[6] * z,
                   p78 = c[7] + c[8] * z, p9a = c[9] + c[10] * z, pbc = c[11] + c[12] * z,
                   pde = c[13] + c[14] * z, pfg = c[15] + c[16] * z;
            double q0 = p12 + p34 * z2, q1 = p56 + p78 * z2, q2 = p9a + pbc * z2, q3 = pde + pfg * z2;
            double r0 = q0 + q1 * z4, r1 = q2 + (q3 + c[17] * z4) * z4;
            u = z * (r0 + r1 * z8);
        }
        ph = c[0] + u;
        pl = ((c[0] - ph) + u) + (c0l + zl * c[1]);   // zl's share, to first order
        __nd_two_prod(x3h, ph, &ch, &ce);
        cl = ce + (x3h * pl + x3l * ph);
        s = x + ch;
        e = (x - s) + ch;   // x + ch = s + e exactly (|x| > |ch|)
        t = s + (e + cl);
    } else t = x;   // |x| < 2^-28: x^3/3 is under half an ulp
    return sign ? -t : t;
}

// ── erf, erfc (fdlibm) ───────────────────────────────────────────────
static const double __nd_erx = 8.45062911510467529297e-01;
static const double __nd_efx8 = 1.02703333676410069053e+00;
static const double __nd_pp[5] = {
    1.28379167095512558561e-01, -3.25042107247001499370e-01, -2.84817495755985104766e-02,
    -5.77027029648944159157e-03, -2.37630166566501626084e-05 };
static const double __nd_qq[5] = {
    3.97917223959155352819e-01, 6.50222499887672944485e-02, 5.08130628187576562776e-03,
    1.32494738004321644526e-04, -3.96022827877536812320e-06 };
static const double __nd_pa[7] = {
    -2.36211856075265944077e-03, 4.14856118683748331666e-01, -3.72207876035701323847e-01,
    3.18346619901161753674e-01, -1.10894694282396677476e-01, 3.54783043256182359371e-02,
    -2.16637559486879084300e-03 };
static const double __nd_qa[6] = {
    1.06420880400844228286e-01, 5.40397917702171048937e-01, 7.18286544141962662868e-02,
    1.26171219808761642112e-01, 1.36370839120290507362e-02, 1.19844998467991074170e-02 };
static const double __nd_ra[8] = {
    -9.86494403484714822705e-03, -6.93858572707181764372e-01, -1.05586262253232909814e+01,
    -6.23753324503260060396e+01, -1.62396669462573470355e+02, -1.84605092906711035994e+02,
    -8.12874355063065934246e+01, -9.81432934416914548592e+00 };
static const double __nd_sa[8] = {
    1.96512716674392571292e+01, 1.37657754143519042600e+02, 4.34565877475229228821e+02,
    6.45387271733267880336e+02, 4.29008140027567833386e+02, 1.08635005541779435134e+02,
    6.57024977031928170135e+00, -6.04244152148580987438e-02 };
static const double __nd_rb[7] = {
    -9.86494292470009928597e-03, -7.99283237680523006574e-01, -1.77579549177547519889e+01,
    -1.60636384855821916062e+02, -6.37566443368389627722e+02, -1.02509513161107724954e+03,
    -4.83519191608651397019e+02 };
static const double __nd_sb[7] = {
    3.03380607434824582924e+01, 3.25792512996573918826e+02, 1.53672958608443695994e+03,
    3.19985821950859553908e+03, 2.55305040643316442583e+03, 4.74528541206955367215e+02,
    -2.24409524465858183362e+01 };
// erfc on 0.84375 <= |x| < 1.25.
static inline double __nd_erfc1(double x) {
    const double *pa = __nd_pa, *qa = __nd_qa;
    double s = __nd_fabs(x) - 1, P, Q;
    P = pa[0] + s * (pa[1] + s * (pa[2] + s * (pa[3] + s * (pa[4] + s * (pa[5] + s * pa[6])))));
    Q = 1 + s * (qa[0] + s * (qa[1] + s * (qa[2] + s * (qa[3] + s * (qa[4] + s * qa[5])))));
    return 1 - __nd_erx - P / Q;
}
// erfc on 0.84375 <= |x| < 28; ix: the high word of |x|.
static inline double __nd_erfc2(uint32_t ix, double x) {
    const double *ra = __nd_ra, *sa = __nd_sa, *rb = __nd_rb, *sb = __nd_sb;
    double s, R, S, z;
    if (ix < 0x3ff40000) return __nd_erfc1(x);   // |x| < 1.25
    x = __nd_fabs(x);
    s = 1 / (x * x);
    if (ix < 0x4006db6d) {   // |x| < 1/0.35
        R = ra[0] + s * (ra[1] + s * (ra[2] + s * (ra[3] + s * (ra[4] + s * (ra[5] + s * (ra[6] + s * ra[7]))))));
        S = 1.0 + s * (sa[0] + s * (sa[1] + s * (sa[2] + s * (sa[3] + s * (sa[4] + s * (sa[5] + s * (sa[6] + s * sa[7])))))));
    } else {   // |x| > 1/0.35
        R = rb[0] + s * (rb[1] + s * (rb[2] + s * (rb[3] + s * (rb[4] + s * (rb[5] + s * rb[6])))));
        S = 1.0 + s * (sb[0] + s * (sb[1] + s * (sb[2] + s * (sb[3] + s * (sb[4] + s * (sb[5] + s * sb[6]))))));
    }
    z = __nd_with_lo(x, 0);
    return __nd_exp(-z * z - 0.5625) * __nd_exp((z - x) * (z + x) + R / S) / x;
}
static inline double __nd_erf(double x) {
    const double *pp = __nd_pp, *qq = __nd_qq;
    double r, s, z, y;
    uint32_t ix = __nd_hi(x);
    int sign = (int)(ix >> 31);
    ix = ix & 0x7fffffff;
    if (ix >= 0x7ff00000) return 1 - 2 * sign + 1 / x;   // nan, +-1 at +-inf
    if (ix < 0x3feb0000) {   // |x| < 0.84375
        if (ix < 0x3e300000) return 0.125 * (8 * x + __nd_efx8 * x);   // |x| < 2^-28
        z = x * x;
        r = pp[0] + z * (pp[1] + z * (pp[2] + z * (pp[3] + z * pp[4])));
        s = 1.0 + z * (qq[0] + z * (qq[1] + z * (qq[2] + z * (qq[3] + z * qq[4]))));
        y = r / s;
        return x + x * y;
    }
    if (ix < 0x40180000) y = 1 - __nd_erfc2(ix, x);   // |x| < 6
    else y = 1 - 0x1p-1022;
    return sign ? -y : y;
}
static inline double __nd_erfc(double x) {
    const double *pp = __nd_pp, *qq = __nd_qq;
    double r, s, z, y;
    uint32_t ix = __nd_hi(x);
    int sign = (int)(ix >> 31);
    ix = ix & 0x7fffffff;
    if (ix >= 0x7ff00000) return 2 * sign + 1 / x;   // nan, 0 at +inf, 2 at -inf
    if (ix < 0x3feb0000) {   // |x| < 0.84375
        if (ix < 0x3c700000) return 1.0 - x;   // |x| < 2^-56
        z = x * x;
        r = pp[0] + z * (pp[1] + z * (pp[2] + z * (pp[3] + z * pp[4])));
        s = 1.0 + z * (qq[0] + z * (qq[1] + z * (qq[2] + z * (qq[3] + z * qq[4]))));
        y = r / s;
        if (sign || ix < 0x3fd00000) return 1.0 - (x + x * y);   // x < 1/4
        return 0.5 - (x - 0.5 + x * y);
    }
    if (ix < 0x403c0000) return sign ? 2 - __nd_erfc2(ix, x) : __nd_erfc2(ix, x);   // |x| < 28
    return sign ? 2 - 0x1p-1022 : 0x1p-1022 * 0x1p-1022;
}

#if defined(__clang__) && !defined(__wasm__)   // (wasm has no fma; its clang has no float_control)
#pragma float_control(pop)
#endif
#endif
// ── end of stdlib/nurl_detmath.h ──
// expm1f and erfcf have no float routine above: the double one, rounded
// once to float, is as deterministic and nearly always correctly rounded.
static inline float __nurl_expm1f(float x) { return (float)__nd_expm1((double)x); }
static inline float __nurl_erfcf(float x) { return (float)__nd_erfc((double)x); }
#define expm1f(x) __nurl_expm1f(x)
#define erfcf(x) __nurl_erfcf(x)
#ifndef __cplusplus
// C (the static backend): exp, log, … of a float are the float functions,
// as in CUDA and in the C++ backend (__cpu_detmath_cxx); of anything else,
// the double ones.
#define exp(x) _Generic((x), float: __nurl_expf, default: __nd_exp)(x)
#define log(x) _Generic((x), float: __nurl_logf, default: __nd_log)(x)
#define log1p(x) _Generic((x), float: __nurl_log1pf, default: __nd_log1p)(x)
#define expm1(x) _Generic((x), float: __nurl_expm1f, default: __nd_expm1)(x)
#define tanh(x) _Generic((x), float: __nurl_tanhf, default: __nd_tanh)(x)
#define erf(x) _Generic((x), float: __nurl_erff, default: __nd_erf)(x)
#define erfc(x) _Generic((x), float: __nurl_erfcf, default: __nd_erfc)(x)
#define sin(x) _Generic((x), float: __nurl_sinf, default: __nd_sin)(x)
#define cos(x) _Generic((x), float: __nurl_cosf, default: __nd_cos)(x)
// pow is the float one only when both operands are float, as the C++
// overloads have it: a float and an int (or a double) is the double pow.
#define pow(x, y) _Generic((x), float: _Generic((y), float: __nurl_powf, default: __nd_pow), default: __nd_pow)(x, y)
#endif
`
}

@ __cpu_detmath_cxx → s {
    ^ `// C++ (the JIT backend): exp, log, … of a float are the float functions,
// as in CUDA; of anything else, the double ones (nurl_detmath.h).
#define __NURL_DM1(N) static inline float __nurl_##N(float x) { return __nurl_##N##f(x); } template <class T> static inline double __nurl_##N(T x) { return __nd_##N((double)x); }
__NURL_DM1(exp)
__NURL_DM1(log)
__NURL_DM1(log1p)
__NURL_DM1(expm1)
__NURL_DM1(tanh)
__NURL_DM1(erf)
__NURL_DM1(erfc)
__NURL_DM1(sin)
__NURL_DM1(cos)
static inline float __nurl_pow(float x, float y) { return __nurl_powf(x, y); }
template <class A, class B> static inline double __nurl_pow(A x, B y) { return __nd_pow((double)x, (double)y); }
#define exp(x) __nurl_exp(x)
#define log(x) __nurl_log(x)
#define log1p(x) __nurl_log1p(x)
#define expm1(x) __nurl_expm1(x)
#define tanh(x) __nurl_tanh(x)
#define erf(x) __nurl_erf(x)
#define erfc(x) __nurl_erfc(x)
#define sin(x) __nurl_sin(x)
#define cos(x) __nurl_cos(x)
#define pow(x, y) __nurl_pow(x, y)
`
}

// ── CUDA-C → host source generation ───────────────────────────────
@ __cpu_header → s {
    ^ `#include <math.h>
#include <stdint.h>
typedef struct { int x, y, z; } __nurl_dim3;
static __thread __nurl_dim3 blockIdx, threadIdx, blockDim, gridDim;
// A kernel is inlined into the launch loop: the coordinates the loop has
// just stored are then read back from registers, not thread-local storage,
// and the arguments the loop holds need no call per element.
#define __global__ __attribute__((always_inline)) inline
// __device__ is an execution-space qualifier, NOT a storage class:
// "__device__ static inline f()" is legal CUDA, so expanding it to
// "static" would emit "static static inline" (duplicate specifier).
// It means nothing on the host — expand it away and let the kernel's
// own storage class stand.
#define __device__
#define __restrict__
// CUDA-only math intrinsics that C99 math.h lacks — a kernel using
// them must run identically on this backend.
static inline float rsqrtf(float x) { return 1.0f/sqrtf(x); }
static inline double rsqrt(double x) { return 1.0/sqrt(x); }
// Explicit round-to-nearest arithmetic (the bit-exactness discipline:
// kernels spell accumulation chains with these so NVRTC cannot fmad-fuse
// them). On the host one IEEE double op IS round-to-nearest, and the
// backend compiles with -ffp-contract=off, so plain expressions cannot
// be re-fused here either.
static inline double __dadd_rn(double a, double b) { return a + b; }
static inline double __dsub_rn(double a, double b) { return a - b; }
static inline double __dmul_rn(double a, double b) { return a * b; }
static inline double __ddiv_rn(double a, double b) { return a / b; }
static inline float __fadd_rn(float a, float b) { return a + b; }
static inline float __fsub_rn(float a, float b) { return a - b; }
static inline float __fmul_rn(float a, float b) { return a * b; }
static inline float __fdiv_rn(float a, float b) { return a / b; }

// ── Cooperative kernels: __shared__ and __syncthreads() ───────────
//
// A block's threads are run as FIBERS on one host thread, so:
//
//   __shared__      → storage private to the host thread, hence shared by
//                     exactly the threads of one block, and reused by the
//                     next block that host thread picks up (which is what
//                     CUDA's shared memory is: uninitialised per block).
//   __syncthreads() → the fiber yields to the scheduler, which resumes it
//                     only after every other unfinished thread of the block
//                     has run to ITS next barrier. That is the barrier.
//
// Fibers rather than host threads because the barrier has to be free —
// a block is 256 threads and a kernel crosses a barrier in an inner loop,
// so a futex per barrier per thread would cost more than the arithmetic.
// And fibers rather than nothing, because a barrier cannot be expressed at
// all in a flat "run every (block, thread) pair in one loop" launcher, which
// is what this backend used to be: it would run thread 0 to completion before
// thread 1 started, so half of a barrier's threads would already be gone by
// the time the other half arrived. Any kernel with a __syncthreads() in it
// silently computed the wrong answer. Now it computes the right one.
//
// threadIdx is re-stamped on every resume — a fiber that reads threadIdx.x
// after a barrier must see its OWN index, not the last one the scheduler set.
#include <stdlib.h>
#include <string.h>
#define __shared__ static __thread
#define __NURL_STK (64*1024)
static __thread long long* __nurl_p = 0;
static __thread void (*__nurl_fn)(void) = 0;
static __thread unsigned char* __nurl_fin = 0;
static __thread int __nurl_cap = 0, __nurl_cur = 0;
// __nurl_run_block(n, fn): run fn as the n threads of the current block,
// each to its end, switching at every __syncthreads(). POSIX switches with
// ucontext; Windows, which has none, with its own fibers: one per thread
// slot, made once per host thread and reused by every block it runs.
#ifdef _WIN32
#define __NURL_EXPORT extern "C" __declspec(dllexport)
extern "C" {
__declspec(dllimport) void* __stdcall ConvertThreadToFiber(void*);
__declspec(dllimport) void* __stdcall CreateFiber(size_t, void (__stdcall*)(void*), void*);
__declspec(dllimport) void __stdcall SwitchToFiber(void*);
__declspec(dllimport) int __stdcall IsThreadAFiber(void);
}
#include <intrin.h>
// The running fiber: winnt.h's GetCurrentFiber, the TEB's FiberData. Every
// kernel is a DLL of its own with its own __nurl_sched, so the host thread
// is often a fiber already — another kernel's DLL converted it.
static inline void* __nurl_this_fiber(void) {
#if defined(_M_ARM64) || defined(__aarch64__)
    return (void*)__readx18qword(0x20);
#else
    return (void*)__readgsqword(0x20);
#endif
}
static __thread void* __nurl_sched = 0;
static __thread void** __nurl_ctx = 0;
static inline void __syncthreads(void) { SwitchToFiber(__nurl_sched); }
static void __stdcall __nurl_fiber(void* arg) {
    (void)arg;
    for (;;) {
        __nurl_fn();
        __nurl_fin[__nurl_cur] = 1;
        SwitchToFiber(__nurl_sched);
    }
}
static void __nurl_ensure(int n) {
    if (!__nurl_sched) {
        __nurl_sched = IsThreadAFiber() ? __nurl_this_fiber() : ConvertThreadToFiber(0);
        if (!__nurl_sched) abort();
    }
    if (n > __nurl_cap) {
        void** c = (void**)realloc(__nurl_ctx, (size_t)n * sizeof(void*));
        unsigned char* f = (unsigned char*)realloc(__nurl_fin, (size_t)n);
        if (!c || !f) abort();
        __nurl_ctx = c; __nurl_fin = f;
        for (int t = __nurl_cap; t < n; t++) {
            __nurl_ctx[t] = CreateFiber(__NURL_STK, __nurl_fiber, 0);
            if (!__nurl_ctx[t]) abort();
        }
        __nurl_cap = n;
    }
}
static inline void __nurl_arm(int t) { (void)t; }
static inline void __nurl_start(int t) { SwitchToFiber(__nurl_ctx[t]); }
#else
#define __NURL_EXPORT extern "C"
#include <ucontext.h>
static __thread ucontext_t __nurl_sched, __nurl_tmpl;
static __thread ucontext_t* __nurl_ctx = 0;
static __thread char* __nurl_stk = 0;
static __thread int __nurl_ready = 0;
static inline void __syncthreads(void) {
    swapcontext(&__nurl_ctx[__nurl_cur], &__nurl_sched);
}
static void __nurl_ensure(int n) {
    if (n > __nurl_cap) {
        free(__nurl_ctx); free(__nurl_stk); free(__nurl_fin);
        __nurl_ctx = (ucontext_t*)malloc((size_t)n * sizeof(ucontext_t));
        __nurl_stk = (char*)malloc((size_t)n * __NURL_STK);
        __nurl_fin = (unsigned char*)malloc((size_t)n);
        __nurl_cap = n;
    }
    // getcontext() is a system call (it reads the signal mask). Taking one
    // template per host thread and memcpy'ing it per fiber keeps it off the
    // per-block path.
    if (!__nurl_ready) { getcontext(&__nurl_tmpl); __nurl_ready = 1; }
}
static void __nurl_tramp(void) { __nurl_fn(); __nurl_fin[__nurl_cur] = 1; }
static inline void __nurl_arm(int t) {
    memcpy(&__nurl_ctx[t], &__nurl_tmpl, sizeof(ucontext_t));
    __nurl_ctx[t].uc_stack.ss_sp = __nurl_stk + (size_t)t * __NURL_STK;
    __nurl_ctx[t].uc_stack.ss_size = __NURL_STK;
    __nurl_ctx[t].uc_link = &__nurl_sched;
    makecontext(&__nurl_ctx[t], (void(*)(void))__nurl_tramp, 0);
}
static inline void __nurl_start(int t) { swapcontext(&__nurl_sched, &__nurl_ctx[t]); }
#endif
static void __nurl_run_block(int n, void (*fn)(void)) {
    __nurl_ensure(n);
    __nurl_fn = fn;
    for (int t = 0; t < n; t++) { __nurl_arm(t); __nurl_fin[t] = 0; }
    int left = n;
    while (left > 0) {
        for (int t = 0; t < n; t++) {
            if (__nurl_fin[t]) continue;
            __nurl_cur = t; threadIdx.x = t; threadIdx.y = 0; threadIdx.z = 0;
            __nurl_start(t);
            if (__nurl_fin[t]) left--;
        }
    }
}
`
}

@ __cpu_ws i c → b { ^ | == c 32 | == c 9 | == c 10 == c 13 }

@ __cpu_id i c → b { ^ | | | & >= c 48 <= c 57 & >= c 65 <= c 90 & >= c 97 <= c 122 == c 95 }

// Append one CUDA kernel parameter's cast — `*(<type>*)p[idx]` — to `out`.
// `src[start..end)` is "const float* A" / "int M" / "float alpha"; the type
// is everything but the trailing identifier (the parameter name).
@ __emit_param s src i start i end String out i idx → v {
    : ( Slice u ) src_v ( slice_of_str src )
    : ~ i a start
    ~ & < a end ( __cpu_ws ( slice_byte src_v a ) ) { = a + a 1 }
    : ~ i b end
    ~ & > b a ( __cpu_ws ( slice_byte src_v - b 1 ) ) { = b - b 1 }
    ? <= b a { ^ {} } {}
    : ~ i e b
    ~ & > e a ( __cpu_id ( slice_byte src_v - e 1 ) ) { = e - e 1 }
    ~ & > e a ( __cpu_ws ( slice_byte src_v - e 1 ) ) { = e - e 1 }
    ? > idx 0 { ( string_push_str out `, ` ) } {}
    ( string_push_str out `*(` )
    : ~ i k a
    ~ < k e { ( string_push_char out ( slice_byte src_v k ) ) = k + k 1 }
    // The params array cells are ALWAYS 8 bytes (gpu_launch pokes i64
    // addresses); reading them as `void*` walks a 4-byte stride on
    // wasm32 and every argument after the first comes out garbage.
    // `p` is therefore `long long*` and each cell round-trips through
    // uintptr_t — identical codegen on 64-bit hosts, correct on wasm32.
    ( string_push_str out `*)(uintptr_t)p[` )
    ( string_push_str out ( nurl_str_int idx ) )
    ( string_push_char out 93 )  // ]
}

// `auto __aK = <cast K>;` into `c` for each argument cast of `casts` (as
// __parse_casts builds them), and the call's argument list over them.
@ __cpu_hoist_args s casts String c → String {
    : ( Slice u ) v ( slice_of_str casts )
    : i n ( slice_len [u] v )
    : ~ String args ( string_new )
    ? == n 0 { ^ args } {}
    : ~ i k 0
    : ~ i s0 0
    : ~ i idx 0
    ~ <= k n {
        // items are separated by ", *(" — a cast's own text has no ", *("
        : b cut | == k n & & & < + k 3 n == ( slice_byte v k ) 44 == ( slice_byte v + k 1 ) 32 & == ( slice_byte v + k 2 ) 42 == ( slice_byte v + k 3 ) 40
        ? cut {
            ( string_push_str c `auto __a` ) ( string_push_int c idx ) ( string_push_str c ` = ` )
            ( string_push_window c v s0 - k s0 )
            ( string_push_str c `;\n` )
            ? > idx 0 { ( string_push_str args `, ` ) } {}
            ( string_push_str args `__a` ) ( string_push_int args idx )
            = idx + idx 1
            = s0 + k 2
            = k + k 2
        } { = k + k 1 }
    }
    ^ args
}

// Parse the kernel signature and build the comma-separated call argument list
// (`*(T0*)p[0], *(T1*)p[1], …`) from the FIRST `(...)` in `src`.
@ __parse_casts s src s name → String {
    : ( Slice u ) src_v ( slice_of_str src )
    : i n ( nurl_str_len src )
    // Locate the ENTRY kernel's own parameter list — "void <name>(" —
    // not merely the first '(' in the source. A kernel is free to
    // declare __device__ helpers above itself (nurllama's quant
    // matvecs decode f16 through one), and taking the first paren
    // would then parse the helper's parameters and emit a launch stub
    // with the wrong arity. Falls back to the first '(' when the
    // signature cannot be located, preserving the old behaviour.
    : String needle ( string_from `void ` )
    ( string_push_str needle name )
    ( string_push_char needle 40 )
    : i hit ( nurl_str_find src ( string_data needle ) )
    : i nlen ( string_len needle )
    : ~ i op - 0 1
    ? >= hit 0 { = op + hit - nlen 1 } {
        : ~ i i 0
        ~ & < i n < op 0 { ? == ( slice_byte src_v i ) 40 { = op i } {} = i + i 1 }
    }
    : String out ( string_new )
    ? < op 0 { ^ out } {}
    : ~ i depth 1
    : ~ i j + op 1
    : ~ i start + op 1
    : ~ i argn 0
    ~ & > depth 0 < j n {
        : i ch ( slice_byte src_v j )
        : ~ b boundary F
        ? == ch 40 { = depth + depth 1 } {}
        ? == ch 41 { = depth - depth 1 ? == depth 0 { = boundary T } {} } {}
        ? & == ch 44 == depth 1 { = boundary T } {}
        ? boundary {
            ( __emit_param src start j out argn )
            = argn + argn 1
            = start + j 1
        } {}
        = j + j 1
    }
    ^ out
}

@ __write_file s path s content → i {
    ?? ( write_file path content ) { T _ → ^ 0 F _ → ^ - 0 1 }
}

// Cache directory + key, shared with the CUDA path's policy
// (NURL_GPU_CACHE / XDG_CACHE_HOME / ~/.cache/nurl-gpu, "off" to
// disable). Defined here because cpu.nu is imported before gpu.nu.
@ __cpu_cache_off → b {
    ?? ( env_get `NURL_GPU_CACHE` ) {
        T v → {
            : b off ? ( nurl_str_eq ( string_data v ) `off` ) T F
            ^ off
        }
        F → { ^ F }
    }
}

@ __cpu_cache_dir → String {
    ?? ( env_get `NURL_GPU_CACHE` ) {
        T v → { ^ v }
        F → {}
    }
    ?? ( env_get `XDG_CACHE_HOME` ) {
        T v → {
            : String p ( path_join ( string_data v ) `nurl-gpu` )
            ^ p
        }
        F → {}
    }
    ? == ( sys_os ) SYS_OS_WINDOWS {
        ?? ( env_get `LOCALAPPDATA` ) {
            T v → {
                : String p ( path_join ( string_data v ) `nurl-gpu` )
                ^ p
            }
            F → {}
        }
    } {}
    : String home ( env_var_or `HOME` `.` )
    : String c ( path_join ( string_data home ) `.cache` )
    : String p ( path_join ( string_data c ) `nurl-gpu` )
    ^ p
}

// Compiler flags, best first. `cpu_compile` walks this list and keeps the
// first set that builds, so a toolchain missing -march=native or OpenMP
// degrades instead of failing.
@ __cpu_cc_flags i n → s {
    ? == n 0 { ^ `-O3 -march=native -fopenmp` } {}
    ? == n 1 { ^ `-O3 -fopenmp` } {}
    ? == n 2 { ^ `-O2 -fopenmp` } {}
    ^ `-O2`
}

// A host shared object's suffix: Windows loads a DLL.
@ __cpu_so_suffix → s { ^ ? == ( sys_os ) SYS_OS_WINDOWS `.dll` `.so` }

// The host C++ compiler: $CXX (it may carry words of its own, `ccache
// g++`), else `c++` — on Windows `clang++`, which LLVM's installer puts on
// PATH beside the libomp.dll its -fopenmp links.
@ __cpu_cxx → String {
    ?? ( env_get `CXX` ) {
        T v → { ? > ( string_len v ) 0 { ^ v } {} }
        F → {}
    }
    ^ ( string_from ? == ( sys_os ) SYS_OS_WINDOWS `clang++` `c++` )
}

// `p` quoted for the host shell: cmd.exe takes "…" (a Windows path has
// no `"`), a POSIX sh '…' (a cache path has no `'`).
@ __cpu_push_quoted String cmd s p b win → v {
    : i q ? win 34 39
    ( string_push_char cmd q )
    ( string_push_str cmd p )
    ( string_push_char cmd q )
}

@ __cpu_cache_path s src → String {
    : String dir ( __cpu_cache_dir )
    : !v IoErr _mk ( dir_create_all ( string_data dir ) )
    // The flags are part of the key: an object built by an older, slower
    // flag set must not be re-dlopened after the flags change, and
    // -march=native means the object is only valid for THIS host anyway.
    : String keyed ( string_from ( __cpu_cc_flags 0 ) )
    ( string_push_char keyed 10 )
    ( string_push_str keyed src )
    : ( Vec u ) sb ( bytes_from_str ( string_data keyed ) )
    : String hex ( blake3_hex sb )
    : String nm ( string_from `cpu-` )
    ( string_push_str nm ( string_data hex ) )
    ( string_push_str nm ( __cpu_so_suffix ) )
    : String p ( path_join ( string_data dir ) ( string_data nm ) )
    ^ p
}

// Compile CUDA-C `src` (entry `name`) to a host shared object and dlopen it.
// Returns the dlopen handle (0 on failure), analogous to cuda_module_load.
// SAFETY: requires `src` and `name` trusted as code: this process loads and
// runs what they compile to. The handle stays valid until the process ends.
raw @ cpu_compile s src s name → *u {
    : String casts ( __parse_casts src name )
    : String c ( string_with_cap + 2048 ( nurl_str_len src ) )
    ( string_push_str c ( __cpu_header ) )
    ( string_push_str c ( cpu_detmath ) )
    ( string_push_str c ( __cpu_detmath_cxx ) )
    ( string_push_str c src )
    // A kernel with a barrier in it needs its block's threads to be able to
    // WAIT for each other, so its block runs as fibers on one host thread. A
    // kernel without one does not, and pays nothing: the flat grid loop, one
    // OpenMP iteration per (block, thread) pair, is what every kernel in this
    // ecosystem so far has run on and it stays exactly that.
    ? >= ( nurl_str_find src `__syncthreads` ) 0 {
        ( string_push_str c `\nstatic void __nurl_entry(void){\nlong long* p = __nurl_p;\n` )
        ( string_push_str c name )
        ( string_push_char c 40 )
        ( string_push_str c ( string_data casts ) )
        ( string_push_str c `);\n}\n__NURL_EXPORT void __cpu_launch(long long* p, long long grid, long long block){\n#pragma omp parallel for schedule(static)\nfor(long long __b=0;__b<grid;__b++){\nint n=(int)block;\n__nurl_p=p;\nblockIdx.x=(int)__b;blockIdx.y=0;blockIdx.z=0;\nblockDim.x=n;blockDim.y=1;blockDim.z=1;\ngridDim.x=(int)grid;gridDim.y=1;gridDim.z=1;\n__nurl_run_block(n,__nurl_entry);\n}\n}\n` )
    } {
        // The arguments are read out of `p` once, before the loop, and the
        // coordinates that do not change are set once per host thread: per
        // element only blockIdx.x / threadIdx.x move, and (block, thread)
        // come from a collapsed loop rather than a division. A kernel with
        // many arguments (a checked kernel passes each buffer's length)
        // pays nothing per element for them.
        ( string_push_str c `\n__NURL_EXPORT void __cpu_launch(long long* p, long long grid, long long block){\n(void)p;\n` )
        : String args ( __cpu_hoist_args ( string_data casts ) c )
        ( string_push_str c `#pragma omp parallel\n{\nblockIdx.y=0;blockIdx.z=0;threadIdx.y=0;threadIdx.z=0;blockDim.x=(int)block;blockDim.y=1;blockDim.z=1;gridDim.x=(int)grid;gridDim.y=1;gridDim.z=1;\n#pragma omp for collapse(2) schedule(static)\nfor(long long __b=0;__b<grid;__b++){\nfor(long long __t=0;__t<block;__t++){\nblockIdx.x=(int)__b;threadIdx.x=(int)__t;\n` )
        ( string_push_str c name )
        ( string_push_char c 40 )
        ( string_push_str c ( string_data args ) )
        ( string_push_str c `);\n}\n}\n}\n}\n` )
    }

    // Cache key: the hash of the GENERATED source (kernel + shim +
    // launcher), so an edited kernel misses and rebuilds while a
    // repeat run just dlopens the existing object — the CPU backend's
    // c++ invocation is otherwise paid on every process start.
    : ~ b use_cache ! ( __cpu_cache_off )
    : ~ String sopath ( string_new )
    ? use_cache {
        = sopath ( __cpu_cache_path ( string_data c ) )
        ? ( file_exists ( string_data sopath ) ) {
            : *u h0 ( dlopen ( string_data sopath ) 2 )
            ? != # i h0 0 {
                // Cache hit — the generated source was only needed to
                // compute the key.
                ^ h0
            } {}
        } {}
    } {}
    // Every compile builds in a directory of its own: the source, the
    // object and the compiler's log are never a path another process (or
    // thread) compiling a same-named kernel writes too. They were shared
    // /tmp names, and two compiles could build each other's source into a
    // cache entry keyed by the wrong hash — a kernel whose arguments are
    // not the ones its caller lays out. The object reaches the cache by an
    // atomic rename (the build directory sits in the cache directory, on
    // the same filesystem), so no process dlopens a half-written one.
    : String bdir_parent ? use_cache ( __cpu_cache_dir ) ( env_temp_dir )
    : !v IoErr _mk ( dir_create_all ( string_data bdir_parent ) )
    : String bdir ?? ( fs_tempdir ( string_data bdir_parent ) `.nurlcpu-build-` ) {
        T d → d
        F _e → {
            ( nurl_eprint `[gpu/cpu] cannot make a build directory in ` ) ( nurl_eprint ( string_data bdir_parent ) ) ( nurl_eprint `\n` )
            ^ # *u 0
        }
    }
    : String cpath ( path_join ( string_data bdir ) `k.cc` )
    : String oname ( string_from `k` )
    ( string_push_str oname ( __cpu_so_suffix ) )
    : String opath ( path_join ( string_data bdir ) ( string_data oname ) )
    : String lpath ( path_join ( string_data bdir ) `cc.log` )
    : i wr ( __write_file ( string_data cpath ) ( string_data c ) )
    ? != 0 wr {
        ( nurl_eprint `[gpu/cpu] cannot write ` ) ( nurl_eprint ( string_data cpath ) ) ( nurl_eprint `\n` )
        ^ # *u 0
    } {}

    // Optimisation level matters far more here than for a GPU: this is the
    // only backend where the arithmetic actually runs on the host, and a
    // register-tiled kernel is ~5x faster at -O3 -march=native than at -O2
    // (the vector unit is unreachable without knowing the target ISA).
    // -ffp-contract=off stays in every variant — it is what keeps a host
    // kernel bit-identical to the CUDA one, which the whole ecosystem's
    // CPU-vs-GPU equality tests rest on. Candidates are tried in order and
    // the first that compiles wins, so a toolchain without -march=native
    // (or without OpenMP) still builds.
    //
    // The command line is the host shell's: system() hands it to sh on
    // POSIX and to cmd.exe on Windows, which takes no -fPIC for a DLL and
    // strips the outer pair of quotes of a line that holds several.
    : b win == ( sys_os ) SYS_OS_WINDOWS
    : String cxx ( __cpu_cxx )
    : ~ i rc -1
    : ~ i cand 0
    ~ & != rc 0 < cand 4 {
        : String cmd ( string_with_cap 256 )
        ? win { ( string_push_char cmd 34 ) } {}
        ( string_push_str cmd ( string_data cxx ) )
        ( string_push_char cmd 32 )
        ( string_push_str cmd ( __cpu_cc_flags cand ) )
        ( string_push_str cmd ? win ` -ffp-contract=off -shared -o ` ` -ffp-contract=off -fPIC -shared -o ` )
        ( __cpu_push_quoted cmd ( string_data opath ) win )
        ( string_push_char cmd 32 )
        ( __cpu_push_quoted cmd ( string_data cpath ) win )
        ( string_push_str cmd ` 2>` )
        ( __cpu_push_quoted cmd ( string_data lpath ) win )
        ? win { ( string_push_char cmd 34 ) } {}
        = rc # i ( system ( string_data cmd ) )
        = cand + cand 1
    }
    ? != rc 0 {
        // No compiler at all — sh's exit status 127, cmd.exe's 9009 — or
        // the compiler refusing this kernel, whose own words say why.
        ? ? win == rc 9009 == / rc 256 127 {
            ( nurl_eprint `[gpu/cpu] no C++ compiler on PATH (set CXX) for ` ) ( nurl_eprint name ) ( nurl_eprint `\n` )
        } {
            ( nurl_eprint `[gpu/cpu] host compile failed for ` ) ( nurl_eprint name ) ( nurl_eprint `:\n` )
            ?? ( read_file ( string_data lpath ) ) {
                T log → {
                    : i n ( string_len log )
                    ( nurl_eprint ( string_data ( string_substr log 0 ? > n 2000 2000 n ) ) )
                    ? > n 2000 { ( nurl_eprint `\n…\n` ) } {}
                }
                F _e → {}
            }
        }
        : !v IoErr _rm0 ( dir_remove_all ( string_data bdir ) )
        ^ # *u 0
    } {}
    // Into the cache, whole; without one (or should the rename fail) the
    // object is opened where it was built. Either way the build directory
    // goes: an opened object stays mapped after its file is removed.
    : ~ String lib ( string_from ( string_data opath ) )
    ? use_cache {
        ?? ( fs_rename ( string_data opath ) ( string_data sopath ) ) {
            T _ → { = lib ( string_from ( string_data sopath ) ) }
            F _e → {}
        }
    } {}
    : *u handle ( dlopen ( string_data lib ) 2 )  // RTLD_NOW
    : !v IoErr _rm ( dir_remove_all ( string_data bdir ) )
    ^ handle
}

// The generated grid-loop entry point in a compiled module (0 if absent).
// SAFETY: requires a handle of cpu_compile's.
raw @ cpu_function * u handle → i { ^ # i ( dlsym handle `__cpu_launch` ) }
// Do NOT dlclose: a kernel module compiled with -fopenmp keeps libgomp worker
// threads alive; unloading it out from under them crashes libgomp at thread
// teardown. Leaving the (small) module mapped for the process lifetime is the
// standard workaround — it's freed when the process exits anyway.
@ cpu_module_free sink * u handle → v {}

// ── "device" memory — plain host RAM on this backend ──────────────
// Every byte of the range: a view of a buffer need not be a whole number of
// 4-byte words — a GGUF weight uploaded through a half or byte view is
// nbytes long, and Q3_K's 110-byte or IQ4_NL's 18-byte blocks make that
// 2 mod 4 for an odd block count. The two sides may overlap: two views of
// one buffer, or a buffer of page-locked memory and that memory. An address
// is a plain number here, as a device address is.
// SAFETY: requires `bytes` live bytes at both, or no bytes.
raw @ cpu_copy i dst i src i bytes → i {
    ? > bytes 0 { ( nurl_memmove # s dst # s src bytes ) } {}
    ^ 0
}

// Run a compiled kernel: `fn` is the __cpu_launch pointer, `params` the same
// void** array gpu_launch builds for CUDA. 0 == success.
// SAFETY: requires an entry of cpu_function's or of the linked static set, an
// address in `params` for each of its parameters, and arguments sound for
// that code. It has run when this returns.
raw @ cpu_launch i fn i params i grid i block → i {
    ( nurl_cpu_launch # *u fn # *u params grid block )
    ^ 0
}

// ── static-kernel C generation (backend 2, build-time) ──────────────
//
// Emits plain C (no C++, no dlopen, no OpenMP) for a FIXED set of
// kernels: the same CUDA-compat shim, each kernel with its `extern "C"`
// prefix stripped, a per-kernel serial grid-loop launcher, and a strong
// nurl_static_kernel(name) that overrides runtime_core.c's weak stub.
// Compile the result into any build — native or wasm32-wasi — and
// NURL_GPU=static / ( gpu_force_static ) runs models with no compiler
// or dlopen on the host at all. See packages/onnx/tools/
// gen_static_kernels.nu for the generator that feeds this.

@ cpu_static_header → s {
    ^ `/* generated by gen_static_kernels.nu — do not edit */
/* No a*b+c fused into an fma anywhere in this file, as the JIT backend
 * builds with -ffp-contract=off: clang fuses within an expression and GCC
 * across statements by default, and arm64 always has fma, so a plain
 * "cc -O2" would give this file other bits than the backends it must
 * equal. */
#if defined(__clang__)
#pragma clang fp contract(off)
#elif defined(__GNUC__)
#pragma GCC optimize("fp-contract=off")
#endif
#include <math.h>
#include <stdint.h>
typedef struct { int x, y, z; } __nurl_dim3;
static __nurl_dim3 blockIdx, threadIdx, blockDim, gridDim;
#define __global__
// __device__ is an execution-space qualifier, NOT a storage class:
// "__device__ static inline f()" is legal CUDA, so expanding it to
// "static" would emit "static static inline" (duplicate specifier).
// It means nothing on the host — expand it away and let the kernel's
// own storage class stand.
#define __device__
#define __restrict__
static inline double __dadd_rn(double a, double b) { return a + b; }
static inline double __dsub_rn(double a, double b) { return a - b; }
static inline double __dmul_rn(double a, double b) { return a * b; }
static inline double __ddiv_rn(double a, double b) { return a / b; }
static inline float __fadd_rn(float a, float b) { return a + b; }
static inline float __fsub_rn(float a, float b) { return a - b; }
static inline float __fmul_rn(float a, float b) { return a * b; }
static inline float __fdiv_rn(float a, float b) { return a / b; }
`
}

// One kernel: its source (C++-only \`extern "C"\` stripped) plus the
// serial launcher `__nurl_sl_<entry>(void** p, long long grid, long
// long block)` mirroring cpu_compile's generated __cpu_launch.
@ cpu_static_unit s ename s src → String {
    : String srcs ( string_from src )
    : String cleaned ( string_replace srcs `extern "C" ` `` )
    : String casts ( __parse_casts src ename )
    : String out ( string_with_cap + 1024 ( string_len cleaned ) )
    ( string_push_str out ( string_data cleaned ) )
    ( string_push_str out `\nstatic void __nurl_sl_` )
    ( string_push_str out ename )
    ( string_push_str out `(long long* p, long long grid, long long block){\nlong long __N=grid*block;\nfor(long long __i=0;__i<__N;__i++){\nlong long __b=__i/block,__t=__i%block;\nblockIdx.x=(int)__b;blockIdx.y=0;blockIdx.z=0;threadIdx.x=(int)__t;threadIdx.y=0;threadIdx.z=0;blockDim.x=(int)block;blockDim.y=1;blockDim.z=1;gridDim.x=(int)grid;gridDim.y=1;gridDim.z=1;\n` )
    ( string_push_str out ename )
    ( string_push_char out 40 )
    ( string_push_str out ( string_data casts ) )
    ( string_push_str out `);\n}\n}\n` )
    ^ out
}

// The registry: a name→launcher table + the strong nurl_static_kernel.
// The table always carries one extra row, CPU_STATIC_SENTINEL, bound to a
// no-op: gpu_open probes for it to tell "a static set is linked" from the
// runtime's weak NULL stub without naming any real kernel — kernel names
// belong to whatever library generated the set and change with it.
: s CPU_STATIC_SENTINEL `__nurl_static_set`

@ cpu_static_registry ( Vec String ) entries → String {
    : String out ( string_with_cap 2048 )
    ( string_push_str out `\nstatic void __nurl_sl___nurl_static_set(long long* p, long long grid, long long block){(void)p;(void)grid;(void)block;}\n` )
    ( string_push_str out `\ntypedef struct { const char* name; void (*fn)(long long*, long long, long long); } __NurlStaticK;\nstatic const __NurlStaticK __nurl_static_tab[] = {\n  { "__nurl_static_set", __nurl_sl___nurl_static_set },\n` )
    : i n ( vec_len [String] entries )
    : ~ i k 0
    ~ < k n {
        : s e ?? ( vec_get [String] entries k ) { T x → ( string_data x ) F _ → `` }
        ( string_push_str out `  { "` )
        ( string_push_str out e )
        ( string_push_str out `", __nurl_sl_` )
        ( string_push_str out e )
        ( string_push_str out ` },\n` )
        = k + k 1
    }
    ( string_push_str out `};\nvoid* nurl_static_kernel(const char* name) {\n  unsigned n = sizeof(__nurl_static_tab)/sizeof(__nurl_static_tab[0]);\n  for (unsigned i = 0; i < n; i++) {\n    const char* a = __nurl_static_tab[i].name; const char* b = name;\n    while (*a && *a == *b) { a++; b++; }\n    if (*a == 0 && *b == 0) return (void*)__nurl_static_tab[i].fn;\n  }\n  return 0;\n}\n` )
    ^ out
}
