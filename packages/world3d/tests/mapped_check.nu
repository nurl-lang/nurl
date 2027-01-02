// tests/mapped_check.nu — maps that people bring: what is taken, what is not, and what is kept of it.
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/args.nu`
$ `src/mapped.nu`

: ~ i g_bad 0

@ sure b good s what → v { ? good { ( nurl_print `ok   ` ) } { ( nurl_print `FAIL ` ) = g_bad + g_bad 1 } ( nurl_println what ) }

@ refused s dir ( Vec u ) bytes f metre s with → b { ^ ?? ( map_keep dir bytes metre `` ) { T _ → F F why → ( string_contains why with ) } }

// The frame of a JPEG: how large it is, and three planes.
@ frame inout ( Vec u ) o i wide i high → v {
    : ~ i k 0
    ~ < k 19 {
        ( vec_push [u] o # u ?? k { 0 → 255 1 → 192 2 → 0 3 → 17 4 → 8 5 → / high 256 6 → % high 256 7 → / wide 256 8 → % wide 256 9 → 3 10 → 1 11 → 17 12 → 0 13 → 2 14 → 17 15 → 1 16 → 3 17 → 17 _ → 1 } )
        = k + k 1
    }
}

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
    // nor a JPEG of sixteen million with fill bytes before its frame, which decoders step over
    : ~ ( Vec u ) filled ( vec_new [u] )
    ( vec_push [u] filled # u 255 ) ( vec_push [u] filled # u 216 ) ( vec_push [u] filled # u 255 ) ( vec_push [u] filled # u 255 )
    ( frame filled 4000 4000 )
    // (and bytes enough for so many, or it is refused for having too few)
    ~ < ( vec_len [u] filled ) 110000 { ( vec_push [u] filled # u 0 ) }
    ( sure ( refused dir filled 4.0 `six million` ) `nor a JPEG that hides how large it is behind fill bytes` )
    // nor one that shows a small frame to who takes a length after a mark that has none: it lies in a piece that is skipped
    : ~ ( Vec u ) hidden ( vec_new [u] )
    ( vec_push [u] hidden # u 255 ) ( vec_push [u] hidden # u 216 ) ( vec_push [u] hidden # u 255 ) ( vec_push [u] hidden # u 208 )
    ( vec_push [u] hidden # u 255 ) ( vec_push [u] hidden # u 224 ) ( vec_push [u] hidden # u 255 ) ( vec_push [u] hidden # u 255 )
    ~ < ( vec_len [u] hidden ) 65508 { ( vec_push [u] hidden # u 0 ) }
    ( frame hidden 400 300 )
    ~ < ( vec_len [u] hidden ) 65541 { ( vec_push [u] hidden # u 0 ) }
    ( frame hidden 4000 4000 )
    ~ < ( vec_len [u] hidden ) 180000 { ( vec_push [u] hidden # u 0 ) }
    ( sure ( refused dir hidden 4.0 `six million` ) `nor one that has a small frame where only a careless reader sees it` )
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
    // a narrow picture is laid out there and back as often as it takes, and never stands still at its edge
    : ~ b moves T
    = k -2000
    ~ < k 2000 {
        : f here ( _folded # f k 160.0 )
        : f next ( _folded + 1.0 # f k 160.0 )
        ? | | < here 3.0 > here 156.0 > ( float_abs - ( float_abs - next here ) 1.0 ) 0.001 { = moves F } {}
        = k + k 1
    }
    ( sure & & moves == ( _folded 40.0 160.0 ) 40.0 == ( _folded -4.0 160.0 ) 10.0 `what lies beyond a narrow picture is its mirror image all the way` )
    ^ ? == g_bad 0 0 1
}
