// tests/cache_cost.nu N CHANGES [HITS] — a zone with N responses, then CHANGES changes to
// URLs of it (a POST's: ch_invalidate), one in two to a URL that has a response.
// For tests/cache_cost.sh, which counts the instructions.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/posix.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/arc.nu`
$ `../src/head.nu`
$ `../src/cache.nu`

@ url i k → ( Vec u ) {
    : String t ( string_from `http://h/a/page/` )
    ( string_push_int t k )
    ^ ( bytes_from_str ( string_data t ) )
}

@ store Cache c i k → v {
    : String text ( string_from `GET /a/page/` )
    ( string_push_int text k )
    ( string_push_str text ` HTTP/1.1\r\nHost: h\r\n\r\n` )
    : ( Slice u ) b ( string_bytes text )
    : ( Vec i ) hs ( vec_new [i] )
    ?? ( hd_parse_request b ( hd_find_end b 0 ) hs ) {
        T h → {
            : ( Vec u ) key ( url k )
            : CLook l ( ch_lookup c key b hs . h nhdr T )
            : CEntry e ( ch_empty_entry )
            ( ch_store c key . l gen ( string_new ) . l rkey . l rkey . l token e )
            ( ch_unbusy c . l rkey . l token )
        }
        F _ → {}
    }
}

@ hit Cache c i k → i {
    : String text ( string_from `GET /a/page/` )
    ( string_push_int text k )
    ( string_push_str text ` HTTP/1.1\r\nHost: h\r\n\r\n` )
    : ( Slice u ) b ( string_bytes text )
    : ( Vec i ) hs ( vec_new [i] )
    ?? ( hd_parse_request b ( hd_find_end b 0 ) hs ) {
        T h → {
            : ( Vec u ) key ( url k )
            : CLook l ( ch_lookup c key b hs . h nhdr F )
            ^ . l found
        }
        F _ → { ^ 0 }
    }
}

@ main → i {
    ? < ( nurl_argv_count ) 3 { ( nurl_eprintln `usage: cache_cost N CHANGES [HITS]` ) ^ 2 } {}
    : i n ( nurl_str_to_int ( nurl_argv_get 1 ) )
    : i changes ( nurl_str_to_int ( nurl_argv_get 2 ) )
    : Cache c ( ch_new @ CacheZone { ( string_from `t` ) 1000000000 65536 1000 60 0 ( string_new ) 0 F 0 1 } )
    : ~ i k 0
    ~ < k n { ( store c k ) = k + k 1 }
    : ~ i gone 0
    = k 0
    ~ < k changes {
        : i at ? == & k 1 0 % * k 7919 n + n k
        = gone + gone ( ch_invalidate c ( url at ) )
        ? == & k 1 0 { ( store c at ) } {}
        = k + k 1
    }
    // (`hits` lookups that find a response, with a third argument)
    : i hits ? > ( nurl_argv_count ) 3 ( nurl_str_to_int ( nurl_argv_get 3 ) ) 0
    : ~ i found 0
    = k 0
    ~ < k hits { = found + found ( hit c % k n ) = k + k 1 }
    ( nurl_println_int + gone found )
    ^ 0
}
