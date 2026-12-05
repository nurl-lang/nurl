// tests/permcheck.nu — PERM(x, y, s): byte n of the result is byte
// (s >> 4n) & 7 of the eight bytes y:x (x bytes 0..3, y bytes 4..7);
// the top bit of each selector nibble and s's upper half do not count.
// 256 threads permute words of a fixed hash of their index with a
// selector from the same hash (every nibble value, top bits set or not),
// and write the result's four bytes out; the host recomputes them. Runs on
// whatever backend the process has (NURL_GPU=cpu: the C build). Prints
// `perm|ok` or a FAIL line.
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `src/checked.nu`
$ `src/dev.nu`

@ body → s {
    ^ `if (gid < 256) {
    unsigned int x = (unsigned int)gid * 2654435761u + 12345u;
    unsigned int y = (unsigned int)gid * 2246822519u + 777u;
    unsigned int s = (unsigned int)gid * 3266489917u + 4242u;
    unsigned int r = PERM(x, y, s);
    for (int j = 0; j < 4; j++) { ST(O, 4 * gid + j, (float)((r >> (8 * j)) & 255u)); }
}`
}

@ __h i g i m i a → i { ^ % + * g m a 4294967296 }

@ main → i {
    : GpuKit kit ( gk_open_best )
    ? ( gk_ok kit ) {} { ( nurl_println `perm|SKIP no backend` ) ^ 0 }
    : GkBuf o ( gk_dbuf_new kit 1024 GK_F32 )
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev c `O` o )
    : b ok ( gk_run_checked_dev kit c `perm` ( body ) 1 256 )
    ? ok {} { ( nurl_print `perm|FAIL kernel refused: ` ) ( nurl_println ( gk_checked_error c ) ) ^ 1 }
    : ~ ( Vec f ) ho ( vec_zeroed [f] 1024 )
    : b _d ( gk_dbuf_download kit o ho )
    : ~ i bad 0
    : ~ i g 0
    ~ < g 256 {
        : i x ( __h g 2654435761 12345 )
        : i y ( __h g 2246822519 777 )
        : i s ( __h g 3266489917 4242 )
        : ~ i n 0
        ~ < n 4 {
            : i sel & >> s * 4 n 7
            : i want ? < sel 4 & >> x * 8 sel 255 & >> y * 8 - sel 4 255
            ? != # f want ( vec_at [f] ho + * 4 g n ) { = bad + bad 1 } {}
            = n + n 1
        }
        = g + g 1
    }
    : String m ( string_from ( gk_backend kit ) )
    ? == bad 0 { ( nurl_print `perm|ok ` ) } {
        ( nurl_print `perm|FAIL ` ) ( string_push_str m ` mismatches: ` ) ( string_push_int m bad )
    }
    ( nurl_println ( string_data m ) )
    ^ ? == bad 0 0 1
}
