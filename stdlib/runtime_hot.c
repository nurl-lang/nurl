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
#ifdef _WIN32
#  define WIN32_LEAN_AND_MEAN
#  include <windows.h>
#endif
#include "runtime_hot.h"

/* Clang writes the body of such a function only where something names it. */
void *const nurl__hot_bodies[] = {
#ifdef NURL__TILED
    (void *)nurl_alloc, (void *)nurl_malloc,
#endif
    (void *)nurl_ret_owned_get, (void *)nurl_ret_owned_set, (void *)nurl_ret_hown_get, (void *)nurl_ret_hown_set,
    (void *)nurl_closure_drop_nonnull, (void *)nurl_closure_clone,
    (void *)nurl_memcpy, (void *)nurl_memset, (void *)nurl_memmove, (void *)nurl_bytes_same, (void *)nurl_prefetch_write, (void *)nurl_readable,
    (void *)nurl_peek_i32, (void *)nurl_poke_i32, (void *)nurl_peek_f32, (void *)nurl_poke_f32,
    (void *)nurl_f64_to_bits, (void *)nurl_bits_to_f64, (void *)nurl_f32_to_bits, (void *)nurl_bits_to_f32,
    (void *)nurl_f64_bits, (void *)nurl_f64_from_bits, (void *)nurl_f32_from_bits, (void *)nurl_is_nan, (void *)nurl_is_inf,
    (void *)nurl_rc_share, (void *)nurl_rc_release, (void *)nurl_once_get, (void *)nurl_arc_share, (void *)nurl_arc_release,
    (void *)nurl_atomic_i64_load, (void *)nurl_atomic_i64_store, (void *)nurl_atomic_i64_store_release, (void *)nurl_atomic_i64_swap,
    (void *)nurl_atomic_i64_cas, (void *)nurl_atomic_i64_fetch_add, (void *)nurl_atomic_i64_fetch_max, (void *)nurl_atomic_i64_inc,
    (void *)nurl_atomic_i64_dec_fetch, (void *)nurl_atomic_i64_inc_if_live,
    (void *)nurl_atomic_f64_add, (void *)nurl_atomic_f64_min, (void *)nurl_atomic_f64_max,
    (void *)nurl_vec_drop, (void *)nurl_vec_drop_dtor,
    (void *)nurl_simd128_native,
    (void *)nurl_cpu_x86_v3, (void *)nurl_cpu_x86_v4, (void *)nurl_cpu_x86_aes, (void *)nurl_cpu_x86_vaes,
    (void *)nurl_cpu_x86_vaes512, (void *)nurl_cpu_x86_sha, (void *)nurl_cpu_x86_adx,
};
