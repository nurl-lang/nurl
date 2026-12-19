// json_writer_torture.nu — exercises the JSON writer (json_stringify /
// json_write / json_pretty / the jw_* streaming writer) over every byte
// path __json_str takes: named escapes, \u00XX control bytes, DEL (not
// escaped), well-formed UTF-8 of 2/3/4 bytes, malformed UTF-8 (stray
// continuation, truncated, overlong, surrogate, leader-then-ASCII),
// embedded NUL, floats (integral -> .0, extremes, NaN/Inf -> null),
// nesting, and the streaming writer's separator paths and misuse marks.
// Golden: compiler/tests/outputs/json_writer_torture.txt, minted from the
// PRE-AGORA-1369 stdlib; must match byte-for-byte after the change.

$ `stdlib/ext/json.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/float.nu`

// A String of exact bytes (string_push_char writes the low byte).
@ bytes_str ( Vec i ) bs → String {
    : String s ( string_new )
    : ~ i k 0
    ~ < k ( vec_len [i] bs ) {
        ( string_push_char s ( vec_at [i] bs k ) )
        = k + k 1
    }
    ^ s
}

@ jstr ( Vec i ) bs → Json { ^ @ Json { JStr ( bytes_str bs ) } }

// Print a Json compactly (JSON output is pure ASCII: byte-exact).
@ show s label Json j → v {
    ( nurl_print label )
    ( nurl_print ( string_data ( json_stringify j ) ) )
    ( nurl_print `\n` )
}

@ main → i {
    // 1. plain + empty
    ( show `s0: ` ( jstr ( vec_new [i] ) ) )
    ( show `s1: ` ( json_str_lit `hello world` ) )

    // 2. every named escape + quote + backslash: bytes 34 92 10 9 13 8 12
    : ( Vec i ) esc ( vec_new [i] )
    ( vec_push [i] esc 34 ) ( vec_push [i] esc 92 ) ( vec_push [i] esc 10 )
    ( vec_push [i] esc 9 ) ( vec_push [i] esc 13 ) ( vec_push [i] esc 8 )
    ( vec_push [i] esc 12 )
    ( show `esc: ` ( jstr esc ) )

    // 3. all control bytes 0..31 (named ones take their short form)
    : ( Vec i ) ctl ( vec_new [i] )
    : ~ i c 0
    ~ < c 32 { ( vec_push [i] ctl c ) = c + c 1 }
    ( show `ctl: ` ( jstr ctl ) )

    // 4. DEL 127 is NOT escaped; a lone 0x80 is malformed UTF-8 -> U+FFFD
    : ( Vec i ) hi ( vec_new [i] )
    ( vec_push [i] hi 65 ) ( vec_push [i] hi 127 ) ( vec_push [i] hi 128 ) ( vec_push [i] hi 66 )
    ( show `hi: ` ( jstr hi ) )

    // 5. well-formed UTF-8: 2-byte C3 A9, 3-byte E2 82 AC, 4-byte F0 9F 98 80
    : ( Vec i ) u2 ( vec_new [i] )
    ( vec_push [i] u2 195 ) ( vec_push [i] u2 169 )
    ( show `u2: ` ( jstr u2 ) )
    : ( Vec i ) u3 ( vec_new [i] )
    ( vec_push [i] u3 226 ) ( vec_push [i] u3 130 ) ( vec_push [i] u3 172 )
    ( show `u3: ` ( jstr u3 ) )
    : ( Vec i ) u4 ( vec_new [i] )
    ( vec_push [i] u4 240 ) ( vec_push [i] u4 159 ) ( vec_push [i] u4 152 ) ( vec_push [i] u4 128 )
    ( show `u4: ` ( jstr u4 ) )

    // 6. malformed UTF-8, one U+FFFD per bad byte:
    //    stray continuation 80; truncated leader C3 at end; overlong C0 AF;
    //    surrogate ED A0 80; leader then ASCII C3 41
    : ( Vec i ) b1 ( vec_new [i] ) ( vec_push [i] b1 128 )
    ( show `b1: ` ( jstr b1 ) )
    : ( Vec i ) b2 ( vec_new [i] ) ( vec_push [i] b2 65 ) ( vec_push [i] b2 195 )
    ( show `b2: ` ( jstr b2 ) )
    : ( Vec i ) b3 ( vec_new [i] ) ( vec_push [i] b3 192 ) ( vec_push [i] b3 175 )
    ( show `b3: ` ( jstr b3 ) )
    : ( Vec i ) b4 ( vec_new [i] ) ( vec_push [i] b4 237 ) ( vec_push [i] b4 160 ) ( vec_push [i] b4 128 )
    ( show `b4: ` ( jstr b4 ) )
    : ( Vec i ) b5 ( vec_new [i] ) ( vec_push [i] b5 195 ) ( vec_push [i] b5 65 )
    ( show `b5: ` ( jstr b5 ) )

    // 7. embedded NUL inside a string
    : ( Vec i ) nul ( vec_new [i] )
    ( vec_push [i] nul 97 ) ( vec_push [i] nul 0 ) ( vec_push [i] nul 98 )
    ( show `nul: ` ( jstr nul ) )

    // 8. floats: integral gains .0; extremes; NaN/Inf -> null
    ( show `f0: ` ( json_float 85.0 ) )
    ( show `f1: ` ( json_float 3.14 ) )
    ( show `f2: ` ( json_float -0.5 ) )
    : ~ f big 10.0
    : ~ i sq 0
    ~ < sq 5 { = big * big big = sq + sq 1 }  // 10^32
    ( show `f3: ` ( json_float big ) )
    ( show `f4: ` ( json_float / 1.0 big ) )
    ( show `f5: ` ( json_float ( float_nan ) ) )
    ( show `f6: ` ( json_float ( float_inf ) ) )
    ( show `f7: ` ( json_float * -1.0 ( float_inf ) ) )
    ( show `f8: ` ( json_float 0.1 ) )

    // 9. ints and nesting
    ( show `i0: ` ( json_int 0 ) )
    ( show `i1: ` ( json_int -9223372036854775807 ) )
    : Json inner ( json_obj_new )
    ( json_obj_set inner `a` ( json_int 1 ) )
    ( json_obj_set inner `b` ( json_arr_new ) )
    : Json doc ( json_obj_new )
    ( json_obj_set doc `k` ( jstr esc ) )
    ( json_obj_set doc `n` inner )
    ( json_obj_set doc `e` ( json_arr_new ) )
    ( show `doc: ` doc )
    ( nurl_print `pretty:\n` )
    ( nurl_print ( string_data ( json_pretty doc ) ) )
    ( nurl_print `\n` )

    // 10. json_write into a caller buffer == json_stringify
    : ( Vec u ) buf ( vec_new [u] )
    ( json_write buf doc )
    ( nurl_print `write-eq: ` )
    ( nurl_print ? == ( vec_len [u] buf ) ( string_len ( json_stringify doc ) ) `T\n` `F\n` )

    // 11. streaming writer: the same document via jw_* (separator paths)
    : ( Vec u ) sbuf ( vec_new [u] )
    : JsonWriter w ( json_writer )
    ( jw_obj w sbuf )
    ( jw_key w sbuf `k` ) ( jw_str w sbuf `a\nb` )
    ( jw_key w sbuf `n` )
    ( jw_obj w sbuf )
    ( jw_key w sbuf `a` ) ( jw_int w sbuf 1 )
    ( jw_key w sbuf `b` ) ( jw_arr w sbuf ) ( jw_end w sbuf )
    ( jw_end w sbuf )
    ( jw_key w sbuf `e` ) ( jw_arr w sbuf ) ( jw_end w sbuf )
    ( jw_end w sbuf )
    ( nurl_print `jw-ok: ` )
    ( nurl_print ? ( jw_ok w ) `T\n` `F\n` )
    ( nurl_print `jw: ` )
    ( nurl_print ( string_data ( string_from_vec sbuf ) ) )
    ( nurl_print `\n` )

    // 12. streaming misuse: end with nothing open; ok stays F, nothing written
    : ( Vec u ) mbuf ( vec_new [u] )
    : JsonWriter mw ( json_writer )
    ( jw_end mw mbuf )
    ( nurl_print `misuse-ok: ` )
    ( nurl_print ? ( jw_ok mw ) `T\n` `F\n` )
    ( nurl_print `misuse-len: ` )
    ( nurl_print ( nurl_str_int ( vec_len [u] mbuf ) ) )
    ( nurl_print `\n` )

    // 13. jw_float NaN -> null, jw_bool, jw_null, jw_raw
    : ( Vec u ) fbuf ( vec_new [u] )
    : JsonWriter fw ( json_writer )
    ( jw_arr fw fbuf )
    ( jw_float fw fbuf ( float_nan ) )
    ( jw_bool fw fbuf T )
    ( jw_null fw fbuf )
    ( jw_raw fw fbuf `42` )
    ( jw_end fw fbuf )
    ( nurl_print `jw2: ` )
    ( nurl_print ( string_data ( string_from_vec fbuf ) ) )
    ( nurl_print `\n` )
    ^ 0
}
