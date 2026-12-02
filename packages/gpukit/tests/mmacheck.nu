// tests/mmacheck.nu — MMA16816 / HPACK2: one warp's m16n8k16 (A 16×16
// row-major, B 16×8, f16 in, f32 accumulate) against a host product. The
// inputs are multiples of 1/8 in [-2, 2], exact in f16, and every partial
// sum is exact in f32, so the device and the host must agree exactly —
// with a nonzero accumulator, to check that MMA16816 adds to it. Runs on
// whatever backend the process has (NURL_GPU=cpu: the emulation). Prints
// `mma|ok` or a FAIL line.
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `src/checked.nu`
$ `src/dev.nu`

@ vals i n i seed → ( Vec f ) {
    : ~ ( Vec f ) v ( vec_with_cap [f] n )
    : ~ i s seed
    : ~ i k 0
    ~ < k n {
        = s % + * s 1103515245 12345 2147483648
        ( vec_push [f] v / # f - % / s 16 33 16 8.0 )
        = k + k 1
    }
    ^ v
}

@ main → i {
    : GpuKit kit ( gk_open_best )
    ? ( gk_ok kit ) {} { ( nurl_println `mma|SKIP no backend` ) ^ 0 }
    : ( Vec f ) ha ( vals 256 7 )
    : ( Vec f ) hb ( vals 128 11 )
    : GkBuf a ( gk_dbuf_new kit 256 GK_F32 )
    : GkBuf b ( gk_dbuf_new kit 128 GK_F32 )
    : GkBuf o ( gk_dbuf_new kit 128 GK_F32 )
    : b _1 ( gk_dbuf_upload kit a ha )
    : b _2 ( gk_dbuf_upload kit b hb )
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `A` a ) ( gk_call_dev_in c `B` b ) ( gk_call_dev c `C` o )
    : b ok ( gk_run_checked_dev kit c `mma` `long long lane = gid & 31;
long long g = lane >> 2;
long long t4 = lane & 3;
unsigned a0 = HPACK2(LD(A, g * 16 + 2 * t4), LD(A, g * 16 + 2 * t4 + 1));
unsigned a1 = HPACK2(LD(A, (g + 8) * 16 + 2 * t4), LD(A, (g + 8) * 16 + 2 * t4 + 1));
unsigned a2 = HPACK2(LD(A, g * 16 + 2 * t4 + 8), LD(A, g * 16 + 2 * t4 + 9));
unsigned a3 = HPACK2(LD(A, (g + 8) * 16 + 2 * t4 + 8), LD(A, (g + 8) * 16 + 2 * t4 + 9));
unsigned b0 = HPACK2(LD(B, (2 * t4) * 8 + g), LD(B, (2 * t4 + 1) * 8 + g));
unsigned b1 = HPACK2(LD(B, (2 * t4 + 8) * 8 + g), LD(B, (2 * t4 + 9) * 8 + g));
float c0 = 0.5f;
float c1 = 0.5f;
float c2 = 0.5f;
float c3 = 0.5f;
MMA16816(a0, a1, a2, a3, b0, b1, c0, c1, c2, c3);
ST(C, g * 8 + 2 * t4, c0);
ST(C, g * 8 + 2 * t4 + 1, c1);
ST(C, (g + 8) * 8 + 2 * t4, c2);
ST(C, (g + 8) * 8 + 2 * t4 + 1, c3);` 1 32 )
    ? ok {} {
        ( nurl_print `mma|FAIL kernel refused: ` ) ( nurl_println ( gk_checked_error c ) )
        ^ 1
    }
    : ~ ( Vec f ) hc ( vec_zeroed [f] 128 )
    : b _3 ( gk_dbuf_download kit o hc )
    : ~ i bad 0
    : ~ i r 0
    ~ < r 16 {
        : ~ i n 0
        ~ < n 8 {
            : ~ f want 0.5
            : ~ i k 0
            ~ < k 16 { = want + want * ( vec_at [f] ha + * r 16 k ) ( vec_at [f] hb + * k 8 n ) = k + k 1 }
            ? != # f # f32 want ( vec_at [f] hc + * r 8 n ) { = bad + bad 1 } {}
            = n + n 1
        }
        = r + r 1
    }
    : String m ( string_from ( gk_backend kit ) )
    ? == bad 0 { ( nurl_print `mma|ok ` ) } { ( nurl_print `mma|FAIL ` ) ( string_push_str m ` mismatches: ` ) ( string_push_int m bad ) }
    ( nurl_println ( string_data m ) )
    ^ ? == bad 0 0 1
}
