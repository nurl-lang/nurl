// tests/cache_model.nu DIR [OPS] — the response cache against what its walk
// through every entry says. Stores, lookups, invalidations, purges and drops in
// a random order, over few enough URLs and a zone small enough that entries go
// to make room all the time; after each, the index of each tier (which responses
// a request key has) has to be what a walk through the tier finds, and a change
// to a URL has to have taken out all of its responses and none of another's.
// DIR holds the disk tier's files.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/posix.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/lru.nu`
$ `stdlib/std/dict.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/hashmap.nu`
$ `../src/head.nu`
$ `../src/cache.nu`

@ fail s what i op → v {
    ( nurl_print `FAIL ` )
    ( nurl_print what )
    ( nurl_print ` at operation ` )
    ( nurl_println ( nurl_str_int op ) )
    ( nurl_exit 1 )
}

: ~ i g_rng 1

@ rnd i n → i {
    = g_rng & + * g_rng 1103515245 12345 2147483647
    ^ % >> g_rng 8 n
}

// A tier's chains are what a walk through its entries finds: a chain for each
// request key that has a response, with every one of them on it once, and what is
// counted for them.
@ chains_hold CTier t i op → v {
    : ( Dict i ) by ( dict_new [i] )
    ( lru_each [CEntry] . t lru \ s k CEntry e → v {
        ? == . e kind 0 {
            : String kk ( _ch_key_str k )
            : i c ?? ( dict_get [i] by ( string_data kk ) ) { T x → x F _ → 0 }
            : b _s ( dict_set [i] by ( string_data kk ) + c 1 )
        } {}
    } )
    ? != ( map_len [String i] . t first ) ( dict_len [i] by ) { ( fail `there are more or fewer chains than request keys` op ) } {}
    : ~ i bytes 0
    : ~ i j 0
    ~ < j ( dict_len [i] by ) {
        : String kk ( dict_key_at [i] by j )
        = bytes + bytes + ( string_len kk ) CH_CHAIN
        : ( Dict i ) seen ( dict_new [i] )
        : ~ i slot ( _ch_first t ( string_data kk ) )
        ~ >= slot 0 {
            : String rk ( vec_at [String] . . t lru keys slot )
            ? ! ( lru_contains [CEntry] . t lru ( string_data rk ) ) { ( fail `a chain has a response that left` op ) } {}
            ? ! ( string_eq ( _ch_key_str ( string_data rk ) ) kk ) { ( fail `a chain has another key's response` op ) } {}
            ? ! ( dict_set [i] seen ( string_data rk ) 0 ) { ( fail `a chain has a response twice` op ) } {}
            = slot ( _ch_next t slot )
        }
        ? != ( dict_len [i] seen ) ( dict_val_at [i] by j ) { ( fail `a response is on no chain` op ) } {}
        = j + j 1
    }
    ? != bytes ( vec_at [i] . t held 0 ) { ( fail `the chains count other bytes` op ) } {}
}

@ sizes ( LruCache CEntry ) t → i {
    : ( Vec i ) sum ( vec_new [i] )
    ( vec_push [i] sum 0 )
    ( lru_each [CEntry] t \ s k CEntry e → v { ( vec_put [i] sum 0 + ( vec_at [i] sum 0 ) . e size ) } )
    ^ ( vec_at [i] sum 0 )
}

@ zone_holds Cache c i op → v {
    : i max . c max_bytes
    : i dmax . c max_disk
    ( locked_update [CZone] . c z \ inout CZone z → v {
        ( chains_hold . z mem op )
        ( chains_hold . z disk op )
        ? != ( sizes . . z mem lru ) . z bytes { ( fail `the memory tier counts other bytes` op ) } {}
        ? != ( sizes . . z disk lru ) . z dbytes { ( fail `the disk tier counts other bytes` op ) } {}
        ? > + ( sizes . . z mem lru ) + ( vec_at [i] . . z mem held 0 ) ( vec_at [i] . . z disk held 0 ) max { ( fail `the zone is over max_mem` op ) } {}
        ? > . z dbytes dmax { ( fail `the zone is over max_disk` op ) } {}
    } )
}

: Tally { i under i others }

// The responses under `key` (or a prefix of it) in both tiers, and the others.
@ tally Cache c s key b prefix → Tally {
    : ( Vec i ) n ( vec_new [i] )
    ( vec_push [i] n 0 )
    ( vec_push [i] n 0 )
    ( locked_update [CZone] . c z \ inout CZone z → v {
        : ( @ v s CEntry ) count \ s k CEntry e → v {
            ? == . e kind 0 {
                : i at ? ( _ch_key_under ( _ch_key_of k ) key prefix ) 0 1
                ( vec_put [i] n at + 1 ( vec_at [i] n at ) )
            } {}
        }
        ( lru_each [CEntry] . . z mem lru count )
        ( lru_each [CEntry] . . z disk lru count )
    } )
    ^ @ Tally { ( vec_at [i] n 0 ) ( vec_at [i] n 1 ) }
}

// The Vary value a URL's responses are stored under, "-" when it has none.
@ vary_of Cache c String url → String {
    : ( Vec String ) got ( vec_new [String] )
    : String dk ( string_from ( nurl_str_cat `d` ( string_data url ) ) )
    ( locked_update [CZone] . c z \ inout CZone z → v {
        ?? ( lru_peek [CEntry] . . z mem lru ( string_data dk ) ) { T d → ( vec_push [String] got ( string_clone . d vary ) ) F → {} }
    } )
    ^ ?? ( vec_pop [String] got ) { T v → v F → ( string_from `-` ) }
}

@ entry i bytes → CEntry {
    : ( Vec u ) body ( bytes_from_str ( string_data ( string_repeat ( string_from `x` ) bytes ) ) )
    ^ @ CEntry {
        0 ( arc_new [( Vec u )] ( bytes_from_str `HTTP/1.1 200 OK\r\n` ) ) ( arc_new [( Vec u )] body ) 200 0 0 0 -1 1000000 ( cc_new )
        ( string_new ) ( string_new ) + bytes 256 ( string_new ) 0 ( string_new ) 0 0
    }
}

@ main → i {
    : String dir ? > ( nurl_argv_count ) 1 ( string_from ( nurl_argv_get 1 ) ) ( string_new )
    : i ops ? > ( nurl_argv_count ) 2 ( nurl_str_to_int ( nurl_argv_get 2 ) ) 20000
    : ~ i stored 0
    : ~ i taken 0
    : ~ i purged 0
    : ~ i revaried 0
    : ~ i seed 1
    ~ <= seed 5 {
        = g_rng * seed 7919
        // (the last three with a disk tier; a zone of few entries, or of few bytes,
        // and one whose disk tier's keys alone are over half of it)
        : String path ? & > seed 2 > ( string_len dir ) 0 ( string_from ( nurl_str_cat3 ( string_data dir ) `/z` ( nurl_str_int seed ) ) ) ( string_new )
        : Cache c ( ch_new @ CacheZone { ( string_from `t` ) ? == seed 5 1500 ? == % seed 2 0 40000 100000000 ? == % seed 2 0 4096 60 100000 60 0 path 60000 F 0 1 } )
        : ~ i op 0
        ~ < op ? == ( string_len path ) 0 ops / ops 10 {
            : String text ( string_from `GET /` )
            ( string_push_str text ? == ( rnd 3 ) 0 `a/` `b/` )
            // (one URL has most of the variants)
            ( string_push_int text ? == ( rnd 3 ) 0 0 ( rnd 12 ) )
            ( string_push_str text ` HTTP/1.1\r\nHost: h\r\nX-A: ` )
            ( string_push_int text ( rnd 30 ) )
            // (now and then a long one, which is in the response's key)
            ? == ( rnd 40 ) 0 { ( string_append text ( string_repeat ( string_from `v` ) 6000 ) ) } {}
            ( string_push_str text `\r\nX-B: ` )
            ( string_push_int text ( rnd 3 ) )
            ( string_push_str text `\r\n\r\n` )
            : ( Slice u ) b ( string_bytes text )
            : ( Vec i ) hs ( vec_new [i] )
            : ReqHead h ?? ( hd_parse_request b ( hd_find_end b 0 ) hs ) { T x → x F _ → { ( fail `a request does not parse` op ) ^ 1 } }
            : ( Vec u ) key ( vec_new [u] )
            ( ch_key F b h key )
            : String ks ( bytes_to_str key )
            : i what ( rnd 100 )
            ? < what 88 {
                : CLook l ( ch_lookup c key b hs . h nhdr T )
                ? . l fill {
                    // (a URL's Vary changes now and then, which retires what it has)
                    : String vary ( string_from ? < ( rnd 200 ) 199 `X-A` `X-A, X-B` )
                    : ( Vec u ) rk ( vec_new [u] )
                    ( ch_rkey key . l gen ( string_bytes vary ) b hs . h nhdr rk )
                    : String rks ( bytes_to_str rk )
                    ? < ( rnd 20 ) 19 {
                        : String old ( vary_of c ks )
                        ( ch_store c key . l gen vary rks . l rkey . l token ( entry ( rnd 900 ) ) )
                        = stored + stored 1
                        ? & ! ( string_eq old ( string_from `-` ) ) ! ( string_eq old ( vary_of c ks ) ) {
                            = revaried + revaried 1
                            // (the one just stored, in memory and on disk)
                            ? > . ( tally c ( string_data ks ) F ) under 2 { ( fail `a response is there after its URL's Vary changed` op ) } {}
                        } {}
                    } { ( ch_drop c rks . l rkey . l token ) }
                    ( ch_unbusy c . l rkey . l token )
                } {}
            } {
                : b prefix < what 90
                : String under ? prefix ( string_from ? == ( rnd 2 ) 0 `http://h/a/` `http://h/b/1` ) ( string_clone ks )
                : Tally was ( tally c ( string_data under ) prefix )
                : ( Vec u ) uv ( bytes_from_str ( string_data under ) )
                : i got ? prefix ( ch_purge_prefix c uv ) ( ch_invalidate c uv )
                : Tally is ( tally c ( string_data under ) prefix )
                ? > . is under 0 { ( fail `a response is there after its URL changed` op ) } {}
                // (fewer of the others only where a descriptor had to make room)
                ? > . is others . was others { ( fail `an invalidation adds responses` op ) } {}
                ? & == seed 1 != . is others . was others { ( fail `an invalidation takes another URL's responses` op ) } {}
                ? & > . was under 0 <= got 0 { ( fail `an invalidation says that nothing was stored` op ) } {}
                = taken + taken . was under
                ? prefix { = purged + purged . was under } {}
            }
            ( zone_holds c op )
            = op + op 1
        }
        = seed + seed 1
    }
    // (a run in which nothing happened shows nothing)
    ? | < stored / ops 4 | < taken 100 | < purged 10 < revaried 10 { ( fail `too little was stored or taken` 0 ) } {}
    ( nurl_print `ok ` )
    ( nurl_print ( nurl_str_int stored ) )
    ( nurl_print ` stored, ` )
    ( nurl_print ( nurl_str_int taken ) )
    ( nurl_println ` taken out by a change` )
    ^ 0
}
