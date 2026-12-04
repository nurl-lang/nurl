// tests/immacheck.nu — IMMA16832 / IMMA16816: one warp's int8 m16n8k32 and
// m16n8k16 (A row-major, B column-major, s8 in, s32 accumulate) against a
// host product. Integer sums are exact, so the device and the host must
// agree exactly — with a nonzero accumulator, to check that the MMA adds to
// it. Runs on whatever backend the process has (NURL_GPU=cpu: the
// emulation). Prints `imma|ok` or a FAIL line.
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `src/checked.nu`
$ `src/dev.nu`

// n signed bytes, as floats (-128 .. 127)
@ vals i n i seed → ( Vec f ) {
    : ~ ( Vec f ) v ( vec_with_cap [f] n )
    : ~ i s seed
    : ~ i k 0
    ~ < k n {
        = s % + * s 1103515245 12345 2147483648
        ( vec_push [f] v # f - % / s 16 256 128 )
        = k + k 1
    }
    ^ v
}

// One kernel: A is 16 × kd, B is kd × 8, C = 7 + A·B (16 × 8).
@ run GpuKit kit i kd ( Vec f ) ha ( Vec f ) hb → ( Vec f ) {
    : GkBuf a ( gk_dbuf_new kit * 16 kd GK_F32 )
    : GkBuf b ( gk_dbuf_new kit * kd 8 GK_F32 )
    : GkBuf o ( gk_dbuf_new kit 128 GK_F32 )
    : b _1 ( gk_dbuf_upload kit a ha )
    : b _2 ( gk_dbuf_upload kit b hb )
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `A` a ) ( gk_call_dev_in c `B` b ) ( gk_call_dev c `C` o ) ( gk_call_i64 c `kd` kd )
    // word (row, k0): the four bytes k0 .. k0 + 3 of A's row (B's column)
    : ~ String body ( string_from `long long lane = gid & 31;
long long g = lane >> 2;
long long t4 = lane & 3;
unsigned a0 = 0u; unsigned a1 = 0u; unsigned a2 = 0u; unsigned a3 = 0u; unsigned b0 = 0u; unsigned b1 = 0u;
for (int j = 0; j < 4; j++) {
    a0 |= ((unsigned)((int)LD(A, g * kd + 4 * t4 + j) & 255)) << (8 * j);
    a1 |= ((unsigned)((int)LD(A, (g + 8) * kd + 4 * t4 + j) & 255)) << (8 * j);
    a2 |= ((unsigned)((int)LD(A, g * kd + 16 + 4 * t4 + j) & 255)) << (8 * j);
    a3 |= ((unsigned)((int)LD(A, (g + 8) * kd + 16 + 4 * t4 + j) & 255)) << (8 * j);
    b0 |= ((unsigned)((int)LD(B, (4 * t4 + j) * 8 + g) & 255)) << (8 * j);
    b1 |= ((unsigned)((int)LD(B, (16 + 4 * t4 + j) * 8 + g) & 255)) << (8 * j);
}
int c0 = 7; int c1 = 7; int c2 = 7; int c3 = 7;
` )
    ? == kd 32 { ( string_push_str body `IMMA16832(a0, a1, a2, a3, b0, b1, c0, c1, c2, c3);
` ) } { ( string_push_str body `IMMA16816(a0, a1, b0, c0, c1, c2, c3);
` ) }
    ( string_push_str body `ST(C, g * 8 + 2 * t4, (float)c0);
ST(C, g * 8 + 2 * t4 + 1, (float)c1);
ST(C, (g + 8) * 8 + 2 * t4, (float)c2);
ST(C, (g + 8) * 8 + 2 * t4 + 1, (float)c3);` )
    : b ok ( gk_run_checked_dev kit c ? == kd 32 `imma32` `imma16` ( string_data body ) 1 32 )
    : ~ ( Vec f ) hc ( vec_zeroed [f] 128 )
    ? ok {} {
        ( nurl_print `imma|FAIL kernel refused: ` ) ( nurl_println ( gk_checked_error c ) )
        ^ hc
    }
    : b _3 ( gk_dbuf_download kit o hc )
    ^ hc
}

@ check i kd ( Vec f ) ha ( Vec f ) hb ( Vec f ) hc → i {
    : ~ i bad 0
    : ~ i r 0
    ~ < r 16 {
        : ~ i n 0
        ~ < n 8 {
            : ~ f want 7.0
            : ~ i k 0
            ~ < k kd { = want + want * ( vec_at [f] ha + * r kd k ) ( vec_at [f] hb + * k 8 n ) = k + k 1 }
            ? != want ( vec_at [f] hc + * r 8 n ) { = bad + bad 1 } {}
            = n + n 1
        }
        = r + r 1
    }
    ^ bad
}

@ main → i {
    : GpuKit kit ( gk_open_best )
    ? ( gk_ok kit ) {} { ( nurl_println `imma|SKIP no backend` ) ^ 0 }
    : ( Vec f ) ha ( vals 512 7 )
    : ( Vec f ) hb ( vals 256 11 )
    : i bad32 ( check 32 ha hb ( run kit 32 ha hb ) )
    : i bad16 ( check 16 ha hb ( run kit 16 ha hb ) )
    : String m ( string_from ( gk_backend kit ) )
    ? == + bad32 bad16 0 { ( nurl_print `imma|ok ` ) } {
        ( nurl_print `imma|FAIL ` ) ( string_push_str m ` mismatches k32: ` ) ( string_push_int m bad32 ) ( string_push_str m ` k16: ` ) ( string_push_int m bad16 )
    }
    ( nurl_println ( string_data m ) )
    ^ ? == + bad32 bad16 0 0 1
}
