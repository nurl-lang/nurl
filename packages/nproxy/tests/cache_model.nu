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

// A tier's index is what its entries say: the count of its responses.
@ index_holds ( LruCache CEntry ) t ( HashMap String CKin ) ix i op → i {
    : ( Dict i ) by ( dict_new [i] )
    : ( Vec i ) n ( vec_new [i] )
    ( lru_each [CEntry] t \ s k CEntry e → v {
        ? == . e kind 0 {
            : ( Slice u ) kk ( _ch_key_of k )
            ? ! ( slice_bytes_eq kk ( slice_of_str ( string_data . e under ) ) ) { ( fail `an entry is under another key` op ) } {}
            : i c ?? ( dict_get [i] by ( string_data . e under ) ) { T x → x F _ → 0 }
            : b _s ( dict_set [i] by ( string_data . e under ) + c 1 )
            ( vec_push [i] n 1 )
            : ~ b listed F
            ?? ( _ch_kin_find ix ( string_data . e under ) ) {
                T g → {
                    : ~ i j 0
                    ~ < j ( vec_len [String] . g keys ) {
                        ? != 0 ( nurl_str_eq ( string_data ( vec_at [String] . g keys j ) ) k ) { = listed T } {}
                        = j + j 1
                    }
                }
                F → {}
            }
            ? ! listed { ( fail `a response is not in the index` op ) } {}
        } {}
    } )
    ? != ( map_len [String CKin] ix ) ( dict_len [i] by ) { ( fail `the index has another number of request keys` op ) } {}
    : ~ i j 0
    ~ < j ( dict_len [i] by ) {
        ?? ( _ch_kin_find ix ( string_data ( dict_key_at [i] by j ) ) ) {
            T g → {
                : i live ( vec_at [i] . g live 0 )
                ? != live ( dict_val_at [i] by j ) { ( fail `the index counts another number of responses` op ) } {}
                ? > ( vec_len [String] . g keys ) + 8 * 2 live { ( fail `the index keeps keys that left` op ) } {}
            }
            F → { ( fail `a request key is not in the index` op ) }
        }
        = j + j 1
    }
    ^ ( vec_len [i] n )
}

@ zone_holds Cache c i op → v {
    ( locked_update [CZone] . c z \ inout CZone z → v {
        : i _m ( index_holds . z lru . z kin op )
        : i _d ( index_holds . z disk . z dkin op )
        : ( Vec i ) sum ( vec_new [i] )
        ( vec_push [i] sum 0 )
        ( lru_each [CEntry] . z lru \ s k CEntry e → v { ( vec_put [i] sum 0 + ( vec_at [i] sum 0 ) . e size ) } )
        ? != ( vec_at [i] sum 0 ) . z bytes { ( fail `the memory tier counts other bytes` op ) } {}
        ( vec_put [i] sum 0 0 )
        ( lru_each [CEntry] . z disk \ s k CEntry e → v { ( vec_put [i] sum 0 + ( vec_at [i] sum 0 ) . e size ) } )
        ? != ( vec_at [i] sum 0 ) . z dbytes { ( fail `the disk tier counts other bytes` op ) } {}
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
        ( lru_each [CEntry] . z lru count )
        ( lru_each [CEntry] . z disk count )
    } )
    ^ @ Tally { ( vec_at [i] n 0 ) ( vec_at [i] n 1 ) }
}

// The Vary value a URL's responses are stored under, "-" when it has none.
@ vary_of Cache c String url → String {
    : ( Vec String ) got ( vec_new [String] )
    : String dk ( string_from ( nurl_str_cat `d` ( string_data url ) ) )
    ( locked_update [CZone] . c z \ inout CZone z → v {
        ?? ( lru_peek [CEntry] . z lru ( string_data dk ) ) { T d → ( vec_push [String] got ( string_clone . d vary ) ) F → {} }
    } )
    ^ ?? ( vec_pop [String] got ) { T v → v F → ( string_from `-` ) }
}

@ entry i bytes → CEntry {
    : ( Vec u ) body ( bytes_from_str ( string_data ( string_repeat ( string_from `x` ) bytes ) ) )
    ^ @ CEntry {
        0 ( arc_new [( Vec u )] ( bytes_from_str `HTTP/1.1 200 OK\r\n` ) ) ( arc_new [( Vec u )] body ) 200 0 0 0 -1 1000000 ( cc_new )
        ( string_new ) ( string_new ) + bytes 256 ( string_new ) 0 ( string_new ) 0 0 ( string_new )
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
    ~ <= seed 4 {
        = g_rng * seed 7919
        // (the last two with a disk tier; a zone of few entries, or of few bytes)
        : String path ? & > seed 2 > ( string_len dir ) 0 ( string_from ( nurl_str_cat3 ( string_data dir ) `/z` ( nurl_str_int seed ) ) ) ( string_new )
        : Cache c ( ch_new @ CacheZone { ( string_from `t` ) ? == % seed 2 0 40000 100000000 ? == % seed 2 0 4096 60 100000 60 0 path 60000 F 0 1 } )
        : ~ i op 0
        ~ < op ? == ( string_len path ) 0 ops / ops 10 {
            : String text ( string_from `GET /` )
            ( string_push_str text ? == ( rnd 3 ) 0 `a/` `b/` )
            // (one URL has most of the variants)
            ( string_push_int text ? == ( rnd 3 ) 0 0 ( rnd 12 ) )
            ( string_push_str text ` HTTP/1.1\r\nHost: h\r\nX-A: ` )
            ( string_push_int text ( rnd 30 ) )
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
