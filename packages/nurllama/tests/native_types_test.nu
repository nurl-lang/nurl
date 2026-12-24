// nurllama/tests/native_types_test.nu — which GGUF types stay as they are on
// the device (_lm_native): every one a kernel multiplies by. One that is
// missing here still answers right — it goes up as f32, twice to seven times
// the memory, and runs the plain product — so no other test sees it
// (AGORA-1617: BF16, for a `|` too few in the chain).
//
// Run from the package root:
//   NURL_STDLIB=<repo> ../../nurl.sh tests/native_types_test.nu /tmp/nt && /tmp/nt

$ `stdlib/core/io.nu`
$ `stdlib/core/vec.nu`
$ `src/model.nu`

@ main → i {
    // f32 f16 q4_0 q5_0 q5_1 q8_0 q2_k q3_k q4_k q5_k q6_k iq4_nl iq4_xs bf16
    : ( Vec i ) kept ( vec_new [i] )
    ( vec_push [i] kept 0 ) ( vec_push [i] kept 1 ) ( vec_push [i] kept 2 ) ( vec_push [i] kept 6 )
    ( vec_push [i] kept 7 ) ( vec_push [i] kept 8 ) ( vec_push [i] kept 10 ) ( vec_push [i] kept 11 )
    ( vec_push [i] kept 12 ) ( vec_push [i] kept 13 ) ( vec_push [i] kept 14 ) ( vec_push [i] kept 20 )
    ( vec_push [i] kept 23 ) ( vec_push [i] kept 30 )
    : ~ i bad 0
    : ~ i gt -1
    ~ < gt 64 {
        : ~ b want F
        : ~ i j 0
        ~ < j ( vec_len [i] kept ) { ? == gt ( vec_at [i] kept j ) { = want T } {} = j + j 1 }
        // (mxfp4, 39: rows of whole words only)
        : b want128 | want == gt 39
        ? & == want ( _lm_native gt 96 ) == want128 ( _lm_native gt 256 ) {} {
            = bad + bad 1
            ( nurl_print `  type ` ) ( nurl_print_int gt ) ( nurl_println ` is not kept as it should be` )
        }
        = gt + gt 1
    }
    ( nurl_print `types: ` ) ( nurl_print_int - 65 bad ) ( nurl_println ` of 65 as expected` )
    ^ ? == bad 0 0 1
}
