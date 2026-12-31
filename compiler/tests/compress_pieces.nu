// Test: DEFLATE and gzip in pieces. Whatever a text is cut into, on the way in
// and on the way out, the whole-buffer calls and the ones in pieces read each
// other; members behind each other are one text; a stream cut anywhere, a wrong
// sum, bytes behind the end and a text over the limit are errors.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/deflate.nu`
$ `stdlib/ext/compress.nu`

@ say s what b ok → v {
    ( nurl_print ? ok `ok   ` `FAIL ` )
    ( nurl_println what )
}

// Words out of a small list, or bytes with no pattern, or one byte.
@ text i kind i n → ( Vec u ) {
    : ( Vec u ) v ( vec_with_cap [u] + n 16 )
    : ~ i x 12345
    ~ < ( vec_len [u] v ) n {
        = x & + * x 1103515245 12345 2147483647
        ? == kind 0 { ( bytes_extend_str v ?? % >> x 16 5 { 0 → `alpha ` 1 → `beta\n` 2 → `gamma, ` 3 → `42 ` _ → `the end of ` } ) } {
            ( vec_push [u] v ? == kind 1 # u >> x 16 # u 97 )
        }
    }
    ( vec_truncate [u] v n )
    ^ v
}

@ part ( Vec u ) v i from i n → ( Vec u ) { ^ ( slice_to_vec [u] ( slice_window [u] ( slice_from_vec [u] v ) from n ) ) }

@ packed ( Vec u ) d i step i level → ( Vec u ) {
    : ( Vec u ) out ( vec_new [u] )
    : ~ Gzip z ( gzip_init level )
    : i n ( vec_len [u] d )
    : ~ i at 0
    ~ < at n {
        : i take ? < - n at step - n at step
        ( gzip_update z ( part d at take ) out )
        = at + at take
    }
    ( gzip_final z out )
    ^ out
}

@ unpacked ( Vec u ) d i step i most → ?( Vec u ) {
    : ( Vec u ) out ( vec_new [u] )
    : ~ Gunzip z ( gunzip_init most )
    : i n ( vec_len [u] d )
    : ~ i at 0
    ~ < at n {
        : i take ? < - n at step - n at step
        ?? ( gunzip_update z ( part d at take ) out ) { T _ → {} F _ → { ^ @ ?( Vec u ) { F } } }
        = at + at take
    }
    ?? ( gunzip_final z out ) { T _ → { ^ @ ?( Vec u ) { T out } } F _ → { ^ @ ?( Vec u ) { F } } }
}

@ gives ? ( Vec u ) got ( Vec u ) want → b { ^ ?? got { T v → ( bytes_eq v want ) F _ → F } }

@ refused ? ( Vec u ) got → b { ^ ?? got { T _ → F F _ → T } }

@ main → i {
    : ~ b there T
    : ~ b back T
    : ~ b whole T
    : ~ i kind 0
    ~ < kind 3 {
        : ~ i k 0
        ~ < k 7 {
            : i n ?? k { 0 → 0 1 → 1 2 → 1000 3 → 70000 4 → 300000 5 → 1048576 _ → 2500000 }
            : ( Vec u ) d ( text kind n )
            : i step ?? k { 0 → 1 1 → 1 2 → 7 3 → 1 4 → 4096 5 → 1048576 _ → 65536 }
            : i level ?? k { 0 → 6 1 → 9 2 → 1 3 → 6 4 → 2 5 → 0 _ → 3 }
            : ( Vec u ) z ( packed d step level )
            = there & there ?? ( gzip_decompress z ) { T v → ( bytes_eq v d ) F _ → F }
            = back & back ( gives ( unpacked z step 0 ) d )
            = whole & whole ?? ( gzip_compress_at d level ) { T v → ( gives ( unpacked v step 0 ) d ) F _ → F }
            = k + k 1
        }
        = kind + kind 1
    }
    ( say `written in pieces, read whole` there )
    ( say `written and read in pieces` back )
    ( say `written whole, read in pieces` whole )

    // Members behind each other, an empty one among them.
    : ( Vec u ) one ( text 0 5000 )
    : ( Vec u ) all ( vec_clone [u] one )
    ( vec_extend [u] all ( vec_clone [u] one ) )
    : ( Vec u ) members ( packed one 100 6 )
    ( vec_extend [u] members ( packed ( vec_new [u] ) 1 6 ) )
    ( vec_extend [u] members ( packed one 5000 1 ) )
    ( say `members, a byte at a time` ( gives ( unpacked members 1 0 ) all ) )
    ( say `members, at once` ( gives ( unpacked members 1000000 0 ) all ) )
    ( say `as many bytes as allowed` ( gives ( unpacked members 10 10000 ) all ) )
    ( say `one more than allowed` ( refused ( unpacked members 10 9999 ) ) )
    ( say `the second member has none left` ( refused ( unpacked members 10 5000 ) ) )

    // Many small ones in one piece, and in pieces of any size. (What one is handed
    // beyond its end is copied for nothing: library_scaling.sh counts it.)
    : ( Vec u ) many ( vec_new [u] )
    : ( Vec u ) lines ( vec_new [u] )
    : ~ i m 0
    ~ < m 3000 {
        : ( Vec u ) line ? == 0 % m 7 ( vec_new [u] ) ( text % m 3 % * m 37 200 )
        ( vec_extend [u] many ( packed line 200 1 ) )
        ( vec_extend [u] lines line )
        = m + m 1
    }
    : ~ b all_ways ( gives ( unpacked many 100000000 0 ) lines )
    : [i steps [i | 1 7 19 20 21 1023 1024 1025 4096 65536]
    ~ st steps { = all_ways & all_ways ( gives ( unpacked many st 0 ) lines ) }
    ( say `three thousand small members` all_ways )

    // Cut anywhere.
    : ( Vec u ) small ( packed ( text 0 900 ) 900 6 )
    : ~ b cut T
    : ~ i n 0
    ~ < n ( vec_len [u] small ) {
        = cut & cut ( refused ( unpacked ( part small 0 n ) 50 0 ) )
        = n + n 1
    }
    ( say `cut anywhere` cut )

    // Any byte of the trailer, and a byte behind it.
    : ~ b sums T
    = n - ( vec_len [u] small ) 8
    ~ < n ( vec_len [u] small ) {
        : ( Vec u ) bad ( vec_clone [u] small )
        ( vec_put [u] bad n # u ^^ # i ( vec_at [u] bad n ) 1 )
        = sums & sums ( refused ( unpacked bad 64 0 ) )
        = n + n 1
    }
    ( say `a wrong sum or length` sums )
    : ( Vec u ) longer ( vec_clone [u] small )
    ( vec_push [u] longer # u 7 )
    ( say `a byte behind the end` ( refused ( unpacked longer 64 0 ) ) )
    ( say `no gzip stream` ( refused ( unpacked ( text 0 100 ) 1 0 ) ) )
    ( say `nothing` ( refused ( unpacked ( vec_new [u] ) 1 0 ) ) )

    // Raw DEFLATE, cut anywhere: stored, with the fixed codes and with its own.
    : ~ b raws T
    : ~ i way 0
    ~ < way 3 {
        : i level ?? way { 0 → 0 1 → 1 _ → 9 }
        : ( Vec u ) whole_raw ( deflate_at ( text 0 ? == level 1 40 900 ) level )
        = n 0
        ~ < n ( vec_len [u] whole_raw ) {
            : ~ Inflater c ( inflate_init 0 )
            : ( Vec u ) got ( vec_new [u] )
            : b begun ?? ( inflate_update c ( part whole_raw 0 n ) got ) { T _ → T F _ → F }
            : b ended ?? ( inflate_final c got ) { T _ → T F _ → F }
            = raws & raws & begun & ! ended ! ( inflate_ended c )
            = n + n 1
        }
        = way + way 1
    }
    ( say `raw, cut anywhere` raws )

    // Raw DEFLATE: what lies behind the last block is handed back.
    : ( Vec u ) raw ( deflate one )
    ( bytes_extend_str raw `behind` )
    : ~ Inflater r ( inflate_init 0 )
    : ( Vec u ) out ( vec_new [u] )
    : ~ b fine T
    = n 0
    ~ < n ( vec_len [u] raw ) {
        ?? ( inflate_update r ( part raw n 1 ) out ) { T _ → {} F _ → { = fine F } }
        = n + n 1
    }
    ?? ( inflate_final r out ) { T _ → {} F _ → { = fine F } }
    ( say `raw, and what follows` & & fine ( inflate_ended r ) & ( bytes_eq out one ) ( bytes_eq ( inflate_rest r ) ( bytes_from_str `behind` ) ) )

    // That a raw stream has ended is known with its last byte and not before it, with
    // nothing behind it to look at, whether it comes whole or byte by byte.
    : ~ b known T
    : ( Vec ( Vec u ) ) streams ( vec_new [( Vec u )] )
    ( vec_push [( Vec u )] streams ( deflate one ) )
    ( vec_push [( Vec u )] streams ( deflate ( vec_new [u] ) ) )
    ( vec_push [( Vec u )] streams ( deflate ( bytes_from_str `a` ) ) )
    ( vec_push [( Vec u )] streams ( deflate ( bytes_from_str `the quick brown fox jumps over the lazy dog` ) ) )
    ~ whole streams {
        : i last - ( vec_len [u] whole ) 1
        : ~ Inflater a ( inflate_init 0 )
        : ( Vec u ) all ( vec_new [u] )
        ?? ( inflate_update a whole all ) { T _ → {} F _ → { = known F } }
        = known & known ( inflate_ended a )
        : ~ Inflater b ( inflate_init 0 )
        : ( Vec u ) bits ( vec_new [u] )
        = n 0
        ~ <= n last {
            = known & known ! ( inflate_ended b )
            ?? ( inflate_update b ( part whole n 1 ) bits ) { T _ → {} F _ → { = known F } }
            = n + n 1
        }
        = known & known & ( inflate_ended b ) ( bytes_eq all bits )
    }
    ( say `raw, its end` known )

    // Zeros behind a gzip member are none of it, anything else is an error.
    : ( Vec u ) padded ( packed one 1000 6 )
    ( bytes_extend_bytes padded ( vec_zeroed [u] 700 ) )
    : ~ Gunzip g ( gunzip_init 0 )
    : ( Vec u ) back ( vec_new [u] )
    = fine T
    = n 0
    ~ < n ( vec_len [u] padded ) {
        : i step ? < - ( vec_len [u] padded ) n 97 - ( vec_len [u] padded ) n 97
        ?? ( gunzip_update g ( part padded n step ) back ) { T _ → {} F _ → { = fine F } }
        = n + n step
    }
    ?? ( gunzip_final g back ) { T _ → {} F _ → { = fine F } }
    ( say `gzip, zeros behind it` & fine ( bytes_eq back one ) )
    ( bytes_extend_str padded `x` )
    : ~ Gunzip w ( gunzip_init 0 )
    : ( Vec u ) more ( vec_new [u] )
    : b taken ?? ( gunzip_update w padded more ) { T _ → ?? ( gunzip_final w more ) { T _ → T F _ → F } F _ → F }
    ( say `gzip, something else behind it` ! taken )
    ^ 0
}
