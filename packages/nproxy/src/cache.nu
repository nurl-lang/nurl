// cache.nu — the response cache (RFC 9111): its zones, lookups and fills.
//
// The decisions are the stdlib's (ext/http_cache.nu); this is where the
// responses live. A zone is one LRU of entries under a lock, shared by
// every worker, kept within a byte budget and an entry count. An entry's
// head and body are Arc'd: a hit takes a share of each under the lock
// and writes them out after it, so a slow client never holds the lock
// and nothing is copied.
//
// Keys. Every request key (scheme, host, target) has a descriptor entry
// (`d` + key): the Vary field names its responses were stored under and
// a generation. A response is stored under `r` + gen + key + its Vary
// part (the request's values of those fields, ext/http_cache.nu's
// cache_key_field). A change through an unsafe method bumps the
// generation (RFC 9111 §4.4): every variant becomes unreachable at once,
// and the LRU drops them in time.
//
// Coalescing (the cache lock). A miss — or a stale entry that must be
// revalidated — marks its key busy; others asking for that key while it
// is wait for the fill to land and are answered from it, or, past the
// zone's lock timeout, go to the upstream themselves (nginx's
// proxy_cache_lock and proxy_cache_lock_timeout).

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/lru.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/ext/http_cache.nu`
$ `head.nu`
$ `config.nu`

// One stored response (kind 0) or a key's descriptor (kind 1).
: CEntry {
    i kind
    // ── a response ──
    ( Arc ( Vec u ) ) head  // status line and stored fields, CRLF each; no framing, no blank line
    ( Arc ( Vec u ) ) body  // the body, decoded
    i status
    i req_time  // seconds: the request that brought it went out…
    i resp_time  // …and the response came in
    i date  // its Date (resp_time when it had none)
    i age_value  // its Age field, -1: none
    i lifetime  // its freshness lifetime, at storing
    CacheCtl rc
    String etag  // its validators, for a revalidation
    String lastmod
    i size  // the bytes it counts against the budget
    // ── a descriptor ──
    String vary  // the Vary value its responses were stored under
    i gen
}

// A key with a fill under way, since `at` (monotonic ms).
: CBusy { String key i at }

: CZone {
    ( LruCache CEntry ) lru
    ( Vec CBusy ) busy
    i bytes
}

// A zone as the workers share it, with its limits.
: Cache {
    ( Locked CZone ) z
    i max_bytes
    i max_object
    i heur_max
    i lock_ms
}

@ ch_new CacheZone cfg → Cache {
    : CZone z @ CZone { ( lru_new [CEntry] . cfg max_entries ) ( vec_new [CBusy] ) 0 }
    ^ @ Cache { ( locked_new [CZone] z ) . cfg max_mem . cfg max_object . cfg heur_max . cfg lock_ms }
}

@ ch_empty_entry → CEntry {
    ^ @ CEntry {
        0 ( arc_new [( Vec u )] ( vec_new [u] ) ) ( arc_new [( Vec u )] ( vec_new [u] ) ) 0 0 0 0 -1 0 ( cc_new )
        ( string_new ) ( string_new ) 0 ( string_new ) 0
    }
}

// A share of an entry, for use outside the lock.
@ ch_dup CEntry e → CEntry {
    ^ @ CEntry {
        . e kind ( arc_clone [( Vec u )] . e head ) ( arc_clone [( Vec u )] . e body ) . e status . e req_time . e resp_time
        . e date . e age_value . e lifetime . e rc ( string_clone . e etag ) ( string_clone . e lastmod ) . e size
        ( string_clone . e vary ) . e gen
    }
}

// ── reading fields ────────────────────────────────────────────────

// Every line of field `lname` (lower case) in the head `b`, joined with
// ", " into `out` (cleared first). F when there is none.
@ ch_field ( Slice u ) b ( Vec i ) hs i n s lname ( Vec u ) out → b {
    ( vec_clear [u] out )
    : ~ b found F
    : ~ i k 0
    ~ < k n {
        ? ( hd_ci_eq b ( hd_name_off hs k ) ( hd_name_len hs k ) lname ) {
            ? found { ( bytes_extend_str out `, ` ) } {}
            ( bytes_extend_slice out ( slice_window [u] b ( hd_value_off hs k ) ( hd_value_len hs k ) ) )
            = found T
        } {}
        = k + k 1
    }
    ^ found
}

// What a request says about caching.
: CReq {
    CacheCtl cc
    b pragma  // Pragma: no-cache
    b auth  // Authorization
    b cond  // its own conditional fields (If-None-Match, If-Modified-Since…)
    b range
}

@ ch_req ( Slice u ) b ( Vec i ) hs i n ( Vec u ) tmp → CReq {
    : ~ CacheCtl cc ( cc_new )
    ? ( ch_field b hs n `cache-control` tmp ) { ( cc_parse cc ( slice_from_vec [u] tmp ) ) } {}
    : ~ b pragma F
    ? ( ch_field b hs n `pragma` tmp ) {
        // (`no-cache` is the one Pragma directive, §5.4)
        = pragma ( __ch_has_token ( slice_from_vec [u] tmp ) `no-cache` )
    } {}
    : b auth ( ch_field b hs n `authorization` tmp )
    : b cond | | | >= ( hd_find hs ( hd_kind_if_none_match ) ) 0 >= ( hd_find hs ( hd_kind_if_modified_since ) ) 0 >= ( hd_find hs ( hd_kind_if_match ) ) 0 >= ( hd_find hs ( hd_kind_if_unmodified_since ) ) 0
    : b range >= ( hd_find hs ( hd_kind_range ) ) 0
    ^ @ CReq { cc pragma auth cond range }
}

// Does the comma list v hold the token `lit` (lower case), in any case?
@ __ch_has_token ( Slice u ) v s lit → b {
    : i n ( slice_len [u] v )
    : i ln ( nurl_str_len lit )
    : ~ i p 0
    ~ < p n {
        ~ & < p n | | == ( slice_byte v p ) 32 == ( slice_byte v p ) 9 == ( slice_byte v p ) 44 { = p + p 1 }
        : i a p
        ~ & < p n != ( slice_byte v p ) 44 { = p + p 1 }
        : ~ i e p
        ~ & > e a | == ( slice_byte v - e 1 ) 32 == ( slice_byte v - e 1 ) 9 { = e - e 1 }
        ? & == - e a ln ( hd_ci_eq v a ln lit ) { ^ T } {}
    }
    ^ F
}

// ── keys ──────────────────────────────────────────────────────────

// The request key: scheme, host, target.
@ ch_key b tls ( Slice u ) b ReqHead h ( Vec u ) out → v {
    ( vec_clear [u] out )
    : ( Slice u ) host ? >= . h host_off 0 ( slice_window [u] b . h host_off . h host_len ) ( slice_window [u] b 0 0 )
    ( cache_key_base out tls host ( slice_window [u] b . h p_off - + . h t_off . h t_len . h p_off ) )
}

// The response key of a request: `r` gen key, and the request's values
// of the descriptor's Vary fields.
@ ch_rkey ( Vec u ) key i gen ( Slice u ) vary ( Slice u ) b ( Vec i ) hs i n ( Vec u ) out → v {
    ( vec_clear [u] out )
    ( vec_push [u] out 114 )
    ( bytes_push_int out gen )
    ( vec_push [u] out 32 )
    ( bytes_extend_bytes out key )
    : ( Vec i ) names ( vec_new [i] )
    ( cache_vary_names vary names )
    : ( Vec u ) val ( vec_new [u] )
    : i nn / ( vec_len [i] names ) 2
    : ~ i j 0
    ~ < j nn {
        : ( Slice u ) name ( slice_window [u] vary ( vec_at [i] names * j 2 ) ( vec_at [i] names + * j 2 1 ) )
        : String lname ( __ch_lower name )
        ? ( ch_field b hs n ( string_data lname ) val ) {} { ( vec_clear [u] val ) }
        ( cache_key_field out name ( slice_from_vec [u] val ) )
        = j + j 1
    }
}

@ __ch_lower ( Slice u ) v → String {
    : String t ( string_new )
    : i n ( slice_len [u] v )
    : ~ i k 0
    ~ < k n {
        : i c ( slice_byte v k )
        ( string_push_char t ? & >= c 65 <= c 90 + c 32 c )
        = k + k 1
    }
    ^ t
}

@ __ch_dkey ( Vec u ) key → String {
    : ( Vec u ) t ( vec_new [u] )
    ( vec_push [u] t 100 )
    ( bytes_extend_bytes t key )
    ^ ( bytes_to_str t )
}

// ── lookup ────────────────────────────────────────────────────────

// What a lookup found.
: CLook {
    i found  // 0 nothing, 1 an entry (in `e`), 2 another fill is under way
    CEntry e
    b fill  // this request fills the key: it was marked busy for it
    String rkey  // the response key (for the fill)
    i gen
}

@ __ch_find CZone z s rk → ?CEntry {
    ^ ?? ( lru_get [CEntry] . z lru rk ) {
        T e → @ ?CEntry { T ( ch_dup e ) }
        F → @ ?CEntry { F }
    }
}

@ ch_busy_index CZone z s key → i {
    : i n ( vec_len [CBusy] . z busy )
    : ~ i k 0
    ~ < k n {
        ? != 0 ( nurl_str_eq ( string_data . ( vec_at [CBusy] . z busy k ) key ) key ) { ^ k } {}
        = k + k 1
    }
    ^ -1
}

// Look the request up; when nothing usable is there and no other fill
// is under way, mark the key busy for this one (`want_fill`: the caller
// may fill it). A busy mark older than the lock timeout is taken over.
@ ch_lookup Cache c ( Vec u ) key ( Slice u ) b ( Vec i ) hs i n b want_fill → CLook {
    : ( Vec CLook ) res ( vec_new [CLook] )
    : i now ( monotonic_ms )
    : i lock_ms . c lock_ms
    ( locked_update [CZone] . c z \ inout CZone z → v {
        : String dk ( __ch_dkey key )
        : ~ i gen 0
        : ~ String vary ( string_new )
        ?? ( lru_get [CEntry] . z lru ( string_data dk ) ) {
            T d → {
                = gen . d gen
                = vary ( string_clone . d vary )
            }
            F → {}
        }
        : ( Vec u ) rk ( vec_new [u] )
        ( ch_rkey key gen ( slice_of_str ( string_data vary ) ) b hs n rk )
        : String rks ( bytes_to_str rk )
        : ~ i found 0
        : ~ CEntry e ( ch_empty_entry )
        ?? ( __ch_find z ( string_data rks ) ) {
            T x → {
                = e x
                = found 1
            }
            F → {}
        }
        : ~ b fill F
        ? want_fill {
            : i bi ( ch_busy_index z ( string_data rks ) )
            ? < bi 0 {
                ( vec_push [CBusy] . z busy @ CBusy { ( string_clone rks ) now } )
                = fill T
            } {
                ? > - now . ( vec_at [CBusy] . z busy bi ) at lock_ms {
                    // a fill that took too long: this one takes it over
                    : b _s ( vec_set [CBusy] . z busy bi @ CBusy { ( string_clone rks ) now } )
                    = fill T
                } {
                    ? == found 0 { = found 2 } {}
                }
            }
        } {}
        ( vec_push [CLook] res @ CLook { found e fill rks gen } )
    } )
    ^ ?? ( vec_pop [CLook] res ) {
        T l → l
        F → @ CLook { 0 ( ch_empty_entry ) F ( string_new ) 0 }
    }
}

// The fill of `rkey` is over (stored or not): its busy mark goes.
@ ch_unbusy Cache c String rkey → v {
    ( locked_update [CZone] . c z \ inout CZone z → v {
        : i bi ( ch_busy_index z ( string_data rkey ) )
        ? >= bi 0 { : ?CBusy _g ( vec_remove [CBusy] . z busy bi ) } {}
    } )
}

// ── storing ───────────────────────────────────────────────────────

// Store entry `e` under `rkey`, with the descriptor of `key` (Vary value
// `vary`, generation `gen`). Older entries go until the zone is within
// its byte budget.
@ ch_store Cache c ( Vec u ) key i gen String vary String rkey sink CEntry e → v {
    : i max . c max_bytes
    : String dk ( __ch_dkey key )
    : ( Vec CEntry ) hold ( vec_new [CEntry] )
    ( vec_push [CEntry] hold e )
    ( locked_update [CZone] . c z \ inout CZone z → v {
        : CEntry d @ CEntry {
            1 ( arc_new [( Vec u )] ( vec_new [u] ) ) ( arc_new [( Vec u )] ( vec_new [u] ) ) 0 0 0 0 -1 0 ( cc_new )
            ( string_new ) ( string_new ) 0 ( string_clone vary ) gen
        }
        ?? ( lru_put [CEntry] . z lru ( string_data dk ) d ) { T old → { = . z bytes - . z bytes . old size } F → {} }
        ?? ( vec_pop [CEntry] hold ) {
            T x → {
                : i sz . x size
                ?? ( lru_put [CEntry] . z lru ( string_data rkey ) x ) { T old → { = . z bytes - . z bytes . old size } F → {} }
                = . z bytes + . z bytes sz
            }
            F → {}
        }
        ~ > . z bytes max {
            ?? ( lru_pop_oldest [CEntry] . z lru ) {
                T old → { = . z bytes - . z bytes . old size }
                F → { break }
            }
        }
    } )
}

// A change through an unsafe method (§4.4), or a purge: a new generation
// for the key, which makes every response stored under it unreachable
// (the LRU drops them in time). T when the key had any.
@ ch_invalidate Cache c ( Vec u ) key → b {
    : String dk ( __ch_dkey key )
    : ( Vec i ) hit ( vec_new [i] )
    ( locked_update [CZone] . c z \ inout CZone z → v {
        ? ( __ch_bump z ( string_data dk ) ) { ( vec_push [i] hit 1 ) } {}
    } )
    ^ > ( vec_len [i] hit ) 0
}

@ __ch_bump inout CZone z s dk → b {
    : ~ i gen -1
    : ~ String vary ( string_new )
    ?? ( lru_get [CEntry] . z lru dk ) {
        T d → {
            = gen . d gen
            = vary ( string_clone . d vary )
        }
        F → {}
    }
    ? < gen 0 { ^ F } {}
    : CEntry d @ CEntry {
        1 ( arc_new [( Vec u )] ( vec_new [u] ) ) ( arc_new [( Vec u )] ( vec_new [u] ) ) 0 0 0 0 -1 0 ( cc_new )
        ( string_new ) ( string_new ) 0 vary + gen 1
    }
    : ?CEntry _o ( lru_put [CEntry] . z lru dk d )
    ^ T
}

// A purge of every key that starts with `prefix`: the count of keys.
@ ch_purge_prefix Cache c ( Vec u ) prefix → i {
    : String dp ( __ch_dkey prefix )
    : ( Vec i ) n ( vec_new [i] )
    ( locked_update [CZone] . c z \ inout CZone z → v {
        : ( Vec String ) keys ( vec_new [String] )
        ( lru_each [CEntry] . z lru \ s k CEntry e → v {
            ? & == . e kind 1 != 0 ( nurl_str_starts k ( string_data dp ) ) { ( vec_push [String] keys ( string_from k ) ) } {}
        } )
        : i m ( vec_len [String] keys )
        : ~ i j 0
        : ~ i got 0
        ~ < j m {
            ? ( __ch_bump z ( string_data ( vec_at [String] keys j ) ) ) { = got + got 1 } {}
            = j + j 1
        }
        ( vec_push [i] n got )
    } )
    ^ ?? ( vec_pop [i] n ) { T x → x F → 0 }
}

// A refreshed entry, stored again under the response key it was found
// under (a revalidation's 304: its descriptor stands).
@ ch_store_at Cache c ( Vec u ) key String rkey sink CEntry e → v {
    : i max . c max_bytes
    : ( Vec CEntry ) hold ( vec_new [CEntry] )
    ( vec_push [CEntry] hold e )
    ( locked_update [CZone] . c z \ inout CZone z → v {
        ?? ( vec_pop [CEntry] hold ) {
            T x → {
                : i sz . x size
                ?? ( lru_put [CEntry] . z lru ( string_data rkey ) x ) { T old → { = . z bytes - . z bytes . old size } F → {} }
                = . z bytes + . z bytes sz
            }
            F → {}
        }
        ~ > . z bytes max {
            ?? ( lru_pop_oldest [CEntry] . z lru ) {
                T old → { = . z bytes - . z bytes . old size }
                F → { break }
            }
        }
    } )
}
