// http_range.nu — stdlib/ext/http_range.nu: Range evaluation (RFC 9110
// §14), If-Range (§13.1.5) and the multipart/byteranges framing. Pure,
// offline. Prints each case and its verdict; main returns the failure
// count.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/ext/http_range.nu`

// The verdict and ranges as text: "206 0+500 9500+500", "200", "416".
@ show s v i size i max ( Vec ByteRange ) out → String {
    : i r ( range_eval ( slice_of_str v ) size max out )
    : String t ( string_new )
    ? == r ( range_whole ) { ( string_push_str t `200` ) ^ t } {}
    ? == r ( range_unsatisfiable ) { ( string_push_str t `416` ) ^ t } {}
    ( string_push_str t `206` )
    : i n ( vec_len [ByteRange] out )
    : ~ i k 0
    ~ < k n {
        : ByteRange x ( vec_at [ByteRange] out k )
        ( string_push_char t 32 )
        ( string_push_int t . x start )
        ( string_push_char t 43 )
        ( string_push_int t . x len )
        = k + k 1
    }
    ^ t
}

@ check s v i size i max s want ( Vec ByteRange ) out → i {
    : String got ( show v size max out )
    ( nurl_print `  [` )
    ( nurl_print v )
    ( nurl_print `] ` )
    ( nurl_print ( string_data got ) )
    ? ( nurl_str_eq ( string_data got ) want ) { ( nurl_println `` ) ^ 0 } {}
    ( nurl_print `   FAIL, want ` )
    ( nurl_println want )
    ^ 1
}

@ ifr s v s etag s lm b strong b want → i {
    : b got ( range_if_range_ok ( slice_of_str v ) ( slice_of_str etag ) ( slice_of_str lm ) strong )
    ? == got want { ^ 0 } {}
    ( nurl_print `  FAIL If-Range [` )
    ( nurl_print v )
    ( nurl_println `]` )
    ^ 1
}

@ main → i {
    : ( Vec ByteRange ) out ( vec_new [ByteRange] )
    : ~ i f 0
    ( nurl_println `── RFC 9110 §14.1.2 examples (10000 bytes) ──` )
    = f + f ( check `bytes=0-499` 10000 16 `206 0+500` out )
    = f + f ( check `bytes=500-999` 10000 16 `206 500+500` out )
    = f + f ( check `bytes=-500` 10000 16 `206 9500+500` out )
    = f + f ( check `bytes=9500-` 10000 16 `206 9500+500` out )
    = f + f ( check `bytes=0-0,-1` 10000 16 `206 0+1 9999+1` out )
    = f + f ( check `bytes= 0-999, 4500-5499, -1000` 10000 16 `206 0+1000 4500+1000 9000+1000` out )
    = f + f ( check `bytes=500-600,601-999` 10000 16 `206 500+500` out )
    = f + f ( check `bytes=500-700,601-999` 10000 16 `206 500+500` out )
    ( nurl_println `── order, coalescing, amplification ──` )
    = f + f ( check `bytes=5000-5099,0-99` 10000 16 `206 5000+100 0+100` out )
    = f + f ( check `bytes=5000-5099,0-99,50-60` 10000 16 `206 0+100 5000+100` out )
    = f + f ( check `bytes=0-,0-,0-` 10000 16 `206 0+10000` out )
    = f + f ( check `bytes=0-9,30-39` 10000 16 `206 0+40` out )
    = f + f ( check `bytes=0-9,200-209` 10000 16 `206 0+10 200+10` out )
    ( nurl_println `── edges ──` )
    = f + f ( check `bytes=0-99999999999999999999999` 10000 16 `206 0+10000` out )
    = f + f ( check `bytes=-99999999999999999999999` 10000 16 `206 0+10000` out )
    = f + f ( check `bytes=99999999999999999999-99999999999999999998` 10 16 `200` out )
    = f + f ( check `bytes=99999999999999999999-099999999999999999999` 10 16 `416` out )
    = f + f ( check `bytes=0099999999999999999999-99999999999999999999` 10 16 `416` out )
    = f + f ( check `bytes=99999999999999999999-100000000000000000000` 10 16 `416` out )
    = f + f ( check `bytes=9999-9999` 10000 16 `206 9999+1` out )
    = f + f ( check `bytes=10000-` 10000 16 `416` out )
    = f + f ( check `bytes=-0` 10000 16 `416` out )
    = f + f ( check `bytes=20000-30000,-0` 10000 16 `416` out )
    = f + f ( check `bytes=20000-30000,0-0` 10000 16 `206 0+1` out )
    = f + f ( check `BYTES=1-2` 10000 16 `206 1+2` out )
    = f + f ( check `bytes=,, 1-2 ,` 10000 16 `206 1+2` out )
    = f + f ( check `bytes=0-0` 0 16 `200` out )
    = f + f ( check `bytes=-5` 0 16 `200` out )
    ( nurl_println `── ignored (200) ──` )
    = f + f ( check `bytes=5-4` 10000 16 `200` out )
    = f + f ( check `bytes=0-1,5-4` 10000 16 `200` out )
    = f + f ( check `bytes 0-1` 10000 16 `200` out )
    = f + f ( check `bytes =0-1` 10000 16 `200` out )
    = f + f ( check `items=0-1` 10000 16 `200` out )
    = f + f ( check `bytes=` 10000 16 `200` out )
    = f + f ( check `bytes=,` 10000 16 `200` out )
    = f + f ( check `bytes=-` 10000 16 `200` out )
    = f + f ( check `bytes=a-b` 10000 16 `200` out )
    = f + f ( check `bytes=1-2x` 10000 16 `200` out )
    = f + f ( check `bytes=1-2 3-4` 10000 16 `200` out )
    = f + f ( check `bytes=--1` 10000 16 `200` out )
    = f + f ( check `bytes=1` 10000 16 `200` out )
    = f + f ( check `bytes=0-0,2-2,4-4` 10000 2 `200` out )
    = f + f ( check `bytes=0-0,200-200` 10000 2 `206 0+1 200+1` out )
    ( nurl_println `── If-Range ──` )
    : s et `"5f.1a-2710"`
    : s lm `Thu, 10 Dec 2026 10:00:00 GMT`
    = f + f ( ifr `"5f.1a-2710"` et lm T T )
    = f + f ( ifr ` "5f.1a-2710" ` et lm T T )
    = f + f ( ifr `"other"` et lm T F )
    = f + f ( ifr `W/"5f.1a-2710"` et lm T F )
    = f + f ( ifr `Thu, 10 Dec 2026 10:00:00 GMT` et lm T T )
    = f + f ( ifr `Thu, 10 Dec 2026 10:00:00 GMT` et lm F F )
    = f + f ( ifr `Thu, 10 Dec 2026 10:00:01 GMT` et lm T F )
    = f + f ( ifr `` et lm T F )
    = f + f ( ifr `"x"` `` lm T F )
    ( nurl_println `── framing ──` )
    : ( Vec u ) o ( vec_new [u] )
    ( range_content_range o 0 500 10000 )
    = f + f ? ( slice_bytes_eq ( slice_from_vec [u] o ) ( slice_of_str `bytes 0-499/10000` ) ) 0 1
    ( vec_clear [u] o )
    ( range_content_range_unsat o 10000 )
    = f + f ? ( slice_bytes_eq ( slice_from_vec [u] o ) ( slice_of_str `bytes */10000` ) ) 0 1
    // the multipart length is what the framing writes
    : i n ( range_eval ( slice_of_str `bytes=0-0,5000-5999,-7` ) 10000 16 out )
    = f + f ? == n ( range_partial ) 0 1
    ( vec_clear [u] o )
    : ( Slice u ) bd ( slice_of_str `0123456789abcdef` )
    : ~ i k 0
    : ~ i body 0
    ~ < k ( vec_len [ByteRange] out ) {
        ( range_part_head o bd `text/plain` ( vec_at [ByteRange] out k ) 10000 )
        = body + body . ( vec_at [ByteRange] out k ) len
        = k + k 1
    }
    ( range_multipart_end o bd )
    : i want + ( vec_len [u] o ) body
    : i got ( range_multipart_length out 16 10 10000 )
    ( nurl_print `  multipart length ` )
    ( nurl_print_int got )
    ? == got want { ( nurl_println ` = framing` ) } {
        ( nurl_println ` FAIL` )
        = f + f 1
    }
    // (shown without its CRs: a console may double them)
    : String mp ( string_new )
    : ~ i q 0
    ~ < q ( vec_len [u] o ) {
        : i ch # i ( vec_at [u] o q )
        ? != ch 13 { ( string_push_char mp ch ) } {}
        = q + q 1
    }
    ( nurl_print ( string_data mp ) )
    ? == f 0 { ( nurl_println `http_range: all checks passed` ) } { ( nurl_println `http_range: FAILURES` ) }
    ^ f
}
