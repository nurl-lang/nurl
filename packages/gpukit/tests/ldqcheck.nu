// tests/ldqcheck.nu — LDQ: a 16-byte group of a byte buffer as four words.
// Thread t reads the group holding byte 16t + 5 of a 100-byte buffer (six
// whole groups: t = 6 and 7 read past the end and get the last whole
// group), and writes its 16 bytes out. A view that does not start 16-byte
// aligned is refused. Runs on whatever backend the process has
// (NURL_GPU=cpu: the C build). Prints `ldq|ok` or a FAIL line.
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `src/checked.nu`
$ `src/dev.nu`

@ body → s {
    ^ `if (gid < 8) {
    unsigned int a0 = 0u; unsigned int a1 = 0u; unsigned int a2 = 0u; unsigned int a3 = 0u;
    LDQ(B, 16 * gid + 5, a0, a1, a2, a3);
    for (int j = 0; j < 4; j++) {
        ST(O, 16 * gid + j, (float)((a0 >> (8 * j)) & 255u));
        ST(O, 16 * gid + 4 + j, (float)((a1 >> (8 * j)) & 255u));
        ST(O, 16 * gid + 8 + j, (float)((a2 >> (8 * j)) & 255u));
        ST(O, 16 * gid + 12 + j, (float)((a3 >> (8 * j)) & 255u));
    }
}`
}

@ main → i {
    : GpuKit kit ( gk_open_best )
    ? ( gk_ok kit ) {} { ( nurl_println `ldq|SKIP no backend` ) ^ 0 }
    : GkBuf b ( gk_dbuf_new kit 32 GK_F32 )
    : ~ ( Vec u ) hb ( vec_with_cap [u] 128 )
    : ~ i k 0
    ~ < k 128 { ( vec_push [u] hb # u % + * k 7 3 256 ) = k + k 1 }
    : b _u ( gk_dbuf_upload_bytes kit b ( slice_from_vec [u] hb ) )
    : GkBuf o ( gk_dbuf_new kit 128 GK_F32 )
    : ~ GkCall c ( gk_call_new )
    ( gk_call_bytes_in c `B` ( gk_bbuf_of b 0 100 ) ) ( gk_call_dev c `O` o )
    : b ok ( gk_run_checked_dev kit c `ldq` ( body ) 1 32 )
    : ~ ( Vec f ) ho ( vec_zeroed [f] 128 )
    : b _d ( gk_dbuf_download kit o ho )
    : ~ i bad 0
    ? ok {} { ( nurl_print `ldq|FAIL kernel refused: ` ) ( nurl_println ( gk_checked_error c ) ) ^ 1 }
    = k 0
    ~ < k 128 {
        : i t / k 16
        : i grp ? > t 5 5 t
        : i byte + * grp 16 % k 16
        ? != # f % + * byte 7 3 256 ( vec_at [f] ho k ) { = bad + bad 1 } {}
        = k + k 1
    }
    // an unaligned view: refused
    : ~ GkCall c2 ( gk_call_new )
    ( gk_call_bytes_in c2 `B` ( gk_bbuf_of b 4 96 ) ) ( gk_call_dev c2 `O` o )
    : b ok2 ( gk_run_checked_dev kit c2 `ldq` ( body ) 1 32 )
    : String m ( string_from ( gk_backend kit ) )
    ? & == bad 0 ! ok2 { ( nurl_print `ldq|ok ` ) } {
        ( nurl_print `ldq|FAIL ` ) ( string_push_str m ` mismatches: ` ) ( string_push_int m bad ) ( string_push_str m ? ok2 ` (unaligned view accepted)` `` )
    }
    ( nurl_println ( string_data m ) )
    ^ ? & == bad 0 ! ok2 0 1
}
