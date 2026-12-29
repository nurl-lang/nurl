/* Copyright (c) 2026 The NURL Project Developers
 * SPDX-License-Identifier: MIT OR Apache-2.0
 *
 * stdlib/runtime_hot.c — the bodies of runtime_hot.h, to be put in place of
 * calls: build.sh compiles this to bitcode, stdlib/runtime.hot.bc, and nurl.sh
 * gives that to clang beside a program (runtime_hot.h says how). It defines
 * nothing: the definitions are the runtime's. */
#define NURL_RUNTIME_HOT_BODIES 1
#include <stddef.h>
#include <stdint.h>
#include <string.h>
#include "runtime_hot.h"

/* Clang writes the body of such a function only where something names it. */
void *const nurl__hot_bodies[] = {
#ifdef NURL__TILED
    (void *)nurl_alloc, (void *)nurl_malloc,
#endif
    (void *)nurl_ret_owned_get, (void *)nurl_ret_owned_set, (void *)nurl_ret_hown_get, (void *)nurl_ret_hown_set,
    (void *)nurl_closure_drop_nonnull, (void *)nurl_closure_clone,
    (void *)nurl_memcpy, (void *)nurl_memset, (void *)nurl_bytes_same,
    (void *)nurl_f64_to_bits, (void *)nurl_bits_to_f64, (void *)nurl_f32_to_bits, (void *)nurl_bits_to_f32,
    (void *)nurl_is_nan, (void *)nurl_is_inf,
    (void *)nurl_rc_share, (void *)nurl_rc_release, (void *)nurl_once_get,
    (void *)nurl_vec_drop, (void *)nurl_vec_drop_dtor,
    (void *)nurl_simd128_native,
    (void *)nurl_cpu_x86_v3, (void *)nurl_cpu_x86_v4, (void *)nurl_cpu_x86_aes, (void *)nurl_cpu_x86_vaes,
    (void *)nurl_cpu_x86_vaes512, (void *)nurl_cpu_x86_sha, (void *)nurl_cpu_x86_adx,
};
