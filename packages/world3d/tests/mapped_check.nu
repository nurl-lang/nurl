// tests/mapped_check.nu — maps that people bring: what is taken, what is not, and what is kept of it.
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/args.nu`
$ `src/mapped.nu`

: ~ i g_bad 0

@ sure b good s what → v { ? good { ( nurl_print `ok   ` ) } { ( nurl_print `FAIL ` ) = g_bad + g_bad 1 } ( nurl_println what ) }

@ refused s dir ( Vec u ) bytes f metre s with → b { ^ ?? ( map_keep dir bytes metre `` ) { T _ → F F why → ( string_contains why with ) } }

@ main → i {
    : ArgParser ap ( args_new `mapped_check` `` )
    : b _p ( args_parse_argv ap )
    : ( Vec String ) args ( args_positionals ap )
    : s dir ( string_data ( vec_at [String] args 0 ) )
    : ~ Image im ( image_new 400 300 3 )
    : ~ i k 0
    ~ < k * * 400 300 3 { ( vec_put [u] . im data k # u 255 ) = k + k 1 }
    : ( Vec u ) png ( png_encode im )
    ( sure ( refused dir png 0.0 `scale` ) `a map without a scale is asked for one` )
    ( sure ( refused dir png 0.5 `between 0.7 and 8.2` ) `one of two hundred metres is not taken` )
    ( sure ( refused dir ( vec_new [u] ) 4.0 `no PNG or JPEG` ) `nor is nothing` )
    : ~ ( Vec u ) cut ( vec_new [u] )
    = k 0
    ~ < k 60 { ( vec_push [u] cut ( vec_at [u] png k ) ) = k + k 1 }
    ( sure ( refused dir cut 4.0 `cannot be read` ) `nor half a picture` )
    // a head that tells of a picture of four thousand million dots: refused before room is made for it
    : ~ ( Vec u ) huge ( mem_dup png )
    = k 16
    ~ < k 24 { ( vec_put [u] huge k # u ? | == k 16 == k 20 0 ? | == k 18 == k 22 255 255 ) = k + k 1 }
    ( sure ( refused dir huge 4.0 `six million` ) `nor one that says it is far larger than it is` )
    // nor one with two heads, the small one first: what is told is what would be made room for
    : ~ ( Vec u ) heads ( vec_new [u] )
    = k 0
    ~ < k ( vec_len [u] png ) { ? == k 33 { : ~ i j 8 ~ < j 33 { ( vec_push [u] heads ? & >= j 16 < j 24 ?? j { 18 → # u 12 22 → # u 8 _ → # u 128 } ( vec_at [u] png j ) ) = j + j 1 } } {} ( vec_push [u] heads ( vec_at [u] png k ) ) = k + k 1 }
    ( sure ( refused dir heads 4.0 `cannot be read` ) `nor one with two heads` )
    // nor a JPEG of as many dots with fill bytes before its head, which decoders step over
    : ~ ( Vec u ) filled ( vec_new [u] )
    = k 0
    ~ < k 40 { ( vec_push [u] filled ?? k { 0 → # u 255 1 → # u 216 2 → # u 255 3 → # u 255 4 → # u 255 5 → # u 192 7 → # u 17 8 → # u 8 9 → # u 255 11 → # u 255 13 → # u 3 _ → # u 0 } ) = k + k 1 }
    ( sure ( refused dir filled 4.0 `six million` ) `nor a JPEG that hides how large it is behind fill bytes` )
    ( sure == 0 ?? ( dir_list dir ) { T all → ( vec_len [String] all ) F _ → 0 } `and nothing is kept of any of them` )
    ?? ( map_keep dir png 4.0 `Land "Survey"\\, 2027` ) {
        T id → {
            ( sure & >= id FIRST_MAP < id 9007199254740992 `a map gets a number that a browser can count to` )
            ( sure & ( map_is_kept dir id ) ! ( map_is_kept dir + id 1 ) `it is there, and another is not` )
            ?? ( map_kept dir id ) {
                T m → { ( sure & & == . m metre 4.0 == . . m picture width 400 ( string_eq . m from ( string_from `Land Survey, 2027` ) ) `as it was brought, and where it is from cannot end a text` ) }
                F → { ( sure F `it cannot be read again` ) }
            }
            ?? ( map_keep dir png 4.0 `` ) { T other → { ( sure != other id `the same map again has another number` ) } F _ → { ( sure F `it is not taken twice` ) } }
        }
        F why → { ( sure F ( string_data why ) ) }
    }
    ( sure ! ( map_is_kept dir 7 ) `a seed is no map` )
    ^ ? == g_bad 0 0 1
}
