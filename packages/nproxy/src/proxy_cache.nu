// proxy_cache.nu — the response cache in the proxy's exchange.
//
// px_handle asks __pc_lookup before it goes to an upstream: a stored
// response that may answer does (after the request's own conditionals
// are evaluated against it, RFC 9111 §4.3.2), and one that must be
// revalidated sends the upstream request with its validators (§4.3.1).
// __px_response then refreshes the entry on a 304 (§4.3.4), answers a
// failure with a stale entry where stale-if-error allows (RFC 5861),
// and keeps the body of a storable response as it goes to the client,
// to store it once it has all come.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/ext/http_cache.nu`
$ `stdlib/ext/http_range.nu`
$ `stdlib/std/random.nu`
$ `stdlib/std/pfile.nu`
$ `head.nu`
$ `chunked.nu`
$ `config.nu`
$ `ctx.nu`
$ `cache.nu`

// What one request does with its location's cache: flags and numbers
// alone, so a request to a location with no cache builds it for nothing
// (no allocation); what the cache path keeps is in a CFillD beside it,
// made only on that path.
: CFill {
    b on  // the location has a cache and the request may use it
    b fill  // this request fills its key: a storable response is kept
    b reval  // validators went with the upstream request: a 304 refreshes the old entry
    b has_old  // CFillD.old holds a stored, stale response for the request
    b keep  // a response is being kept (CFillD.ne / buf)
    i ci  // the zone
    i gen
    i req_time  // seconds: when the upstream request went
    i rqn  // the kept request head's field count
    i limit
    i token  // the fill's busy mark
    b inval  // an unsafe method: a final non-error response invalidates CFillD.key
    b refuse  // the 304 did not validate the stale entry: ask again without validators
    b retire  // the stale entry's replacement was not kept: the entry goes
    i reqlen  // the upstream request head's length before the validators went in
    CReq cr
    ChunkScan dcs
}

// The cache path's state, every part a Vec changed in place.
: CFillD {
    ( Vec u ) key  // the request key
    ( Vec u ) rkey  // the response key marked busy for this fill
    ( Vec CEntry ) old  // the stale entry (0 or 1)
    ( Vec u ) rqh  // the request head, for the key of a response that varies
    ( Vec i ) rqhs
    ( Vec CEntry ) ne  // what the response will be stored as, its body still to come (0 or 1)
    ( Vec u ) nvary
    ( Vec u ) buf  // its body so far
}

@ pc_none → CFill {
    ^ @ CFill { F F F F F -1 0 0 0 0 0 F F F 0 @ CReq { ( cc_new ) F F F F } ( ck_new ) }
}

@ pc_data_new → CFillD {
    ^ @ CFillD {
        ( vec_new [u] ) ( vec_new [u] ) ( vec_new [CEntry] ) ( vec_new [u] ) ( vec_new [i] ) ( vec_new [CEntry] ) ( vec_new [u] ) ( vec_new [u] )
    }
}

// A fill's busy mark goes when the request is done with the key, by
// whichever way it leaves: stored, refused, failed, or a panic. (Empty
// for a request that fills nothing.)
: CGuardD { ( Locked CZone ) z String rkey i token }

: CGuard { ? CGuardD d }

@ CGuard_drop sink CGuard g → v {
    ?? . g d {
        T x → {
            ( locked_update [CZone] . x z \ inout CZone z → v {
                ( ch_unbusy_in z ( string_data . x rkey ) . x token )
            } )
        }
        F → {}
    }
}

@ pc_guard Rt rt CFill fl ? CFillD od → CGuard {
    ? ! . fl fill { ^ @ CGuard { @ ?CGuardD { F } } } {}
    ^ ?? od {
        T d → {
            : Cache c ( vec_at [Cache] . rt caches . fl ci )
            @ CGuard { @ ?CGuardD { T @ CGuardD { ( Locked_share [CZone] . c z ) ( bytes_to_str . d rkey ) . fl token } } }
        }
        F → @ CGuard { @ ?CGuardD { F } }
    }
}

// ── answering from the cache ──────────────────────────────────────

// Do the request's conditionals (If-None-Match, else If-Modified-Since)
// say the client's copy is the stored one (RFC 9110 §13.2.2)? Only a
// stored 200 is answered so (RFC 9111 §4.3.2): a stored 404 or redirect
// keeps its status.
@ __pc_not_modified ( Slice u ) b ( Vec i ) hs i n CEntry e → b {
    ? != . e status 200 { ^ F } {}
    : ( Vec u ) tmp ( vec_new [u] )
    // every If-None-Match line, as one list
    ? ( ch_field b hs n `if-none-match` tmp ) {
        ^ ( __pc_etag_listed ( slice_from_vec [u] tmp ) ( slice_of_str ( string_data . e etag ) ) )
    } {}
    : i ims ( hd_find hs ( hd_kind_if_modified_since ) )
    ? < ims 0 { ^ F } {}
    ? == 0 ( string_len . e lastmod ) { ^ F } {}
    : i since ( cache_date ( slice_window [u] b ( hd_value_off hs ims ) ( hd_value_len hs ims ) ) )
    : i lm ( cache_date ( slice_of_str ( string_data . e lastmod ) ) )
    ^ & & >= since 0 >= lm 0 <= lm since
}

// Is `tag` in the If-None-Match list `v`: `*` (any representation, with
// an entity-tag or not), or a weak match? Entity-tags are read whole,
// so a comma inside one's quotes is part of it.
@ __pc_etag_listed ( Slice u ) v ( Slice u ) tag → b {
    : ( Slice u ) t ( __pc_opaque tag )
    : i n ( slice_len [u] v )
    : ~ i p 0
    ~ < p n {
        ~ & < p n | | == ( slice_byte v p ) 32 == ( slice_byte v p ) 9 == ( slice_byte v p ) 44 { = p + p 1 }
        ? >= p n { break } {}
        ? == ( slice_byte v p ) 42 { ^ T } {}
        : i a p
        ? & < + p 1 n & == ( slice_byte v p ) 87 == ( slice_byte v + p 1 ) 47 { = p + p 2 } {}
        ? & < p n == ( slice_byte v p ) 34 {
            = p + p 1
            ~ & < p n != ( slice_byte v p ) 34 { = p + p 1 }
            ? < p n { = p + p 1 } {}
        } {
            ~ & < p n != ( slice_byte v p ) 44 { = p + p 1 }
        }
        : ( Slice u ) one ( slice_window [u] v a - p a )
        ? & > ( slice_len [u] t ) 0 ( slice_bytes_eq ( __pc_opaque one ) t ) { ^ T } {}
        // past anything up to the next comma
        ~ & < p n != ( slice_byte v p ) 44 { = p + p 1 }
    }
    ^ F
}

// An entity-tag without its weakness prefix (`W/`): the weak comparison.
@ __pc_opaque ( Slice u ) t → ( Slice u ) {
    ? & > ( slice_len [u] t ) 2 & == ( slice_byte t 0 ) 87 == ( slice_byte t 1 ) 47 { ^ ( slice_window [u] t 2 - ( slice_len [u] t ) 2 ) } {}
    ^ t
}

// The stored response for this request: a hit, or a 304 when the
// request's conditionals match it. `ttl`: its freshness left (negative:
// stale). F: the client went away.
@ pc_serve inout Cx cx CEntry e i age b notmod b head_only b close → b {
    : ( Vec u ) cs ( vec_new [u] )
    ( cache_status_hit cs `nproxy` - . e lifetime age )
    : ( Vec u ) o . cx out
    ( vec_clear [u] o )
    : ( Vec u ) hd ( arc_get [( Vec u )] . e head )
    ? notmod {
        // the stored fields under a 304's status line (RFC 9110 §15.4.5)
        ( bytes_extend_str o `HTTP/1.1 304 Not Modified` )
        : ~ i k 0
        ~ & < k ( vec_len [u] hd ) != ( vec_at [u] hd k ) 13 { = k + k 1 }
        ( bytes_extend_slice o ( slice_window [u] ( slice_from_vec [u] hd ) k - ( vec_len [u] hd ) k ) )
    } { ( bytes_extend_bytes o hd ) }
    ( bytes_extend_str o `Age: ` )
    ( bytes_push_int o age )
    ( bytes_extend_str o `\r\nCache-Status: ` )
    ( bytes_extend_bytes o cs )
    ( bytes_extend_str o `\r\n` )
    ( bytes_extend_bytes o . cx altsvc )
    : ( Vec u ) body ( arc_get [( Vec u )] . e body )
    : b nobody | | notmod == . e status 204 == . e status 304
    // a disk tier entry: its body is in the file, sent from it
    : b ondisk > ( string_len . e file ) 0
    : i blen ? ondisk . e blen ( vec_len [u] body )
    ? ! nobody {
        ( bytes_extend_str o `Content-Length: ` )
        ( bytes_push_int o blen )
        ( bytes_extend_str o `\r\n` )
    } {}
    ? close { ( bytes_extend_str o `Connection: close\r\n` ) } {}
    ( bytes_extend_str o `\r\n` )
    = . cx status ? notmod 304 . e status
    = . cx sent 0
    ? | head_only nobody { ^ ( cx_write cx o ) } {}
    ? ondisk {
        // opened before the head goes, so a file the disk tier dropped
        // meanwhile is a plain 503, not a cut response
        : PFile f ?? ( pfile_open ( string_data . e file ) PFILE_READ ) {
            T x → x
            F _ → {
                : b _w ( sv_simple cx 503 `` `` T head_only )
                ^ F
            }
        }
        ? ( cx_write cx o ) {} { ^ F }
        : i got ?? ( cx_sendfile cx f . e boff blen ) { T x → x F _ → { ^ F } }
        = . cx sent got
        ^ == got blen
    } {}
    // the body goes with the head, in one write, from the connection's
    // own buffer: a write may work on its bytes in place (a TLS record),
    // and the stored body is shared
    ( bytes_extend_bytes o body )
    ? ( cx_write cx o ) {} { ^ F }
    = . cx sent ( vec_len [u] body )
    ^ T
}

// ── before the upstream ───────────────────────────────────────────

// Look the request up. 0: not answered (go to the upstream; `fl` says
// whether to fill, revalidate, or keep a stale entry for a failure);
// 1: answered, the connection stays; 2: answered, it closes; 3 and 4:
// the same, answered stale within stale-while-revalidate, and the entry
// is to be revalidated in the background (`fl` / CFillD set as for a
// revalidation, the key marked busy for it: px_handle's
// __px_bg_refresh).
@ pc_lookup Rt rt inout Cx cx ( Slice u ) b ReqHead h i ci inout CFill fl ? CFillD od b ho → i {
    ^ ?? od {
        T d → ( __pc_lookup rt cx b h ci fl d ho )
        F → 0
    }
}

@ __pc_lookup Rt rt inout Cx cx ( Slice u ) b ReqHead h i ci inout CFill fl CFillD d b ho → i {
    : Cache c ( vec_at [Cache] . rt caches ci )
    : ( Vec u ) tmp ( vec_new [u] )
    : CReq cr ( ch_req b . cx hs . h nhdr tmp )
    = . fl on T
    = . fl ci ci
    = . fl cr cr
    ( ch_key . cx tls b h . d key )
    // no-store: neither stored nor answered from the cache (§5.2.1.5)
    ? . . cr cc no_store {
        // (with only-if-cached too, nothing stored may answer: 504)
        ? . . cr cc only_if_cached {
            : b _w ( sv_simple cx 504 `` `` T ho )
            ^ 2
        } {}
        ^ 0
    } {}
    // a conditional or a range request goes on as it is: what comes back
    // (a 304, a 206) is not a whole response to store; a HEAD is answered
    // from a GET's entry, never stored itself
    : b want ! | | . cr cond . cr range ho
    : i close ? . h close 2 1
    : i deadline + ( monotonic_ms ) . c lock_ms
    ~ T {
        : CLook l ( ch_lookup c . d key b . cx hs . h nhdr want )
        ? == . l found 1 {
            : CEntry e . l e
            : i age ( cache_age . e date . e age_value . e req_time . e resp_time ( now_seconds ) )
            : i v ( cache_decide . cr cc . e rc . e lifetime age . cr pragma )
            ? != v ( hc_validate ) {
                : b bg & & == v ( hc_swr ) . l fill ! . . cr cc only_if_cached
                ? & . l fill ! bg { ( ch_unbusy c . l rkey . l token ) } {}
                ? bg {
                    // stale-while-revalidate (RFC 5861 §3): this request's
                    // fill mark goes to a background revalidation
                    = . fl fill T
                    = . fl token . l token
                    = . fl has_old T
                    = . fl gen . l gen
                    = . fl reval | > ( string_len . e etag ) 0 > ( string_len . e lastmod ) 0
                    ( __pc_set_rkey d . l rkey )
                    ( vec_clear [CEntry] . d old )
                    ( vec_push [CEntry] . d old ( ch_dup e ) )
                    ( __pc_keep_request fl d b h . cx hs )
                } {}
                : b nm & . cr cond ( __pc_not_modified b . cx hs . h nhdr e )
                // a Range request is answered from a stored 200's bytes
                : b w ? & & & . cr range ! nm ! ho == . e status 200 ( pc_serve_range cx e age b . cx hs . h nhdr . . rt cfg max_ranges ho == close 2 ) ( pc_serve cx e age nm ho == close 2 )
                ^ + ? w close 2 ? bg 2 0
            } {}
            // only-if-cached: a stored response that may not answer as it
            // is does not send the request on (§5.2.1.7)
            ? . . cr cc only_if_cached {
                ? . l fill { ( ch_unbusy c . l rkey . l token ) } {}
                : b _w5 ( sv_simple cx 504 `` `` T ho )
                ^ 2
            } {}
            ? . l fill {
                = . fl fill T
                = . fl token . l token
                = . fl has_old T
                = . fl gen . l gen
                = . fl reval | > ( string_len . e etag ) 0 > ( string_len . e lastmod ) 0
                ( __pc_set_rkey d . l rkey )
                ( vec_clear [CEntry] . d old )
                ( vec_push [CEntry] . d old e )
                ( __pc_keep_request fl d b h . cx hs )
                ^ 0
            } {}
            // a revalidation of it is under way: wait for it, as for a fill
            ? ! want { ^ 0 } {}
        } {}
        ? . . cr cc only_if_cached {
            ? . l fill { ( ch_unbusy c . l rkey . l token ) } {}
            : b _w ( sv_simple cx 504 `` `` T ho )
            ^ 2
        } {}
        ? & == . l found 0 . l fill {
            = . fl fill T
            = . fl token . l token
            = . fl gen . l gen
            ( __pc_set_rkey d . l rkey )
            ( __pc_keep_request fl d b h . cx hs )
            ^ 0
        } {}
        ? == . l found 0 { ^ 0 } {}
        // another request's fill: wait for it to land, up to the zone's
        // lock timeout, then go to the upstream without filling
        ? > ( monotonic_ms ) deadline { ^ 0 } {}
        ( sleep_ms 2 )
    }
    ^ 0
}

@ __pc_set_rkey CFillD d String rk → v {
    ( vec_clear [u] . d rkey )
    ( bytes_extend_str . d rkey ( string_data rk ) )
}

// The request head, kept for the key of a response that varies.
@ __pc_keep_request inout CFill fl CFillD d ( Slice u ) b ReqHead h ( Vec i ) hs → v {
    ( vec_clear [u] . d rqh )
    ( bytes_extend_slice . d rqh ( slice_window [u] b 0 . h len ) )
    ( vec_clear [i] . d rqhs )
    : i n ( vec_len [i] hs )
    : ~ i k 0
    ~ < k n { ( vec_push [i] . d rqhs ( vec_at [i] hs k ) ) = k + k 1 }
    = . fl rqn . h nhdr
}

// The validators of the stale entry, into the upstream request head in
// `o` (which ends with its blank line).
@ pc_add_validators ( Vec u ) o ? CFillD od → v {
    ?? od {
        T d → {
            ?? ( vec_get [CEntry] . d old 0 ) {
                T e → {
                    ( vec_truncate [u] o - ( vec_len [u] o ) 2 )
                    ? > ( string_len . e etag ) 0 {
                        ( bytes_extend_str o `If-None-Match: ` )
                        ( bytes_extend_str o ( string_data . e etag ) )
                        ( bytes_extend_str o `\r\n` )
                    } {}
                    ? > ( string_len . e lastmod ) 0 {
                        ( bytes_extend_str o `If-Modified-Since: ` )
                        ( bytes_extend_str o ( string_data . e lastmod ) )
                        ( bytes_extend_str o `\r\n` )
                    } {}
                    ( bytes_extend_str o `\r\n` )
                }
                F → {}
            }
        }
        F → {}
    }
}

// A failure the request may be answered with its stale entry for
// (stale-if-error). T: it was.
@ pc_stale_on_error inout Cx cx CFill fl ? CFillD od b ho → b {
    ? ! . fl has_old { ^ F } {}
    ^ ?? od {
        T d → ?? ( vec_get [CEntry] . d old 0 ) {
            T e → {
                : i age ( cache_age . e date . e age_value . e req_time . e resp_time ( now_seconds ) )
                ? ( cache_stale_if_error . . fl cr cc . e rc - age . e lifetime ) {
                    : b _w ( pc_serve cx e age F ho T )
                    T
                } { F }
            }
            F → F
        }
        F → F
    }
}

// ── the response ──────────────────────────────────────────────────

// The fields a stored response keeps (RFC 9111 §3.1): the end-to-end
// ones, without the framing (re-made for each answer) and Age (made
// from the entry).
@ __pc_stored_head ( Slice u ) b RespHead r ( Vec i ) hs ( Vec i ) cn ( Vec u ) o → v {
    ( vec_clear [u] o )
    ( bytes_extend_str o `HTTP/1.1` )
    : ~ i e 8
    ~ != ( slice_byte b e ) 13 { = e + e 1 }
    ( bytes_extend_slice o ( slice_window [u] b 8 - e 8 ) )
    ? == e 12 { ( vec_push [u] o 32 ) } {}
    ( bytes_extend_str o `\r\n` )
    : i n . r nhdr
    : ~ i k 0
    ~ < k n {
        : i kind ( hd_kind hs k )
        : b age ( hd_ci_eq b ( hd_name_off hs k ) ( hd_name_len hs k ) `age` )
        ? ! | | ( hd_is_hop_by_hop kind ) ( hd_conn_listed b hs cn k ) age {
            ( bytes_extend_slice o ( slice_window [u] b ( hd_name_off hs k ) ( hd_name_len hs k ) ) )
            ( bytes_extend_str o `: ` )
            ( bytes_extend_slice o ( slice_window [u] b ( hd_value_off hs k ) ( hd_value_len hs k ) ) )
            ( bytes_extend_str o `\r\n` )
        } {}
        = k + k 1
    }
}

// Decide from its head whether a response may be stored; T when it may
// (and then CFillD.ne holds what it will be stored as).
@ pc_consider Cache c inout CFill fl ? CFillD od ( Slice u ) b RespHead r ( Vec i ) hs ( Vec i ) cn → b {
    ? ! . fl fill { ^ F } {}
    ^ ?? od {
        T d → ( __pc_consider c fl d b r hs cn )
        F → F
    }
}

@ __pc_consider Cache c inout CFill fl CFillD d ( Slice u ) b RespHead r ( Vec i ) hs ( Vec i ) cn → b {
    : ( Vec u ) tmp ( vec_new [u] )
    : ~ CacheCtl rc ( cc_new )
    ? ( ch_field b hs . r nhdr `cache-control` tmp ) { ( cc_parse rc ( slice_from_vec [u] tmp ) ) } {}
    : b has_exp ( ch_field b hs . r nhdr `expires` tmp )
    : i expires ? has_exp ( cache_date ( slice_from_vec [u] tmp ) ) -1
    : b cookie ( ch_field b hs . r nhdr `set-cookie` tmp )
    : b has_vary ( ch_field b hs . r nhdr `vary` tmp )
    ( vec_clear [u] . d nvary )
    ? has_vary { ( bytes_extend_bytes . d nvary tmp ) } {}
    : b vstar & has_vary ( cache_vary_star ( slice_from_vec [u] . d nvary ) )
    // a Vary naming a field this proxy sets or drops on the way up
    // (X-Real-IP, X-Forwarded-*, the hop-by-hop ones): the key could hold
    // only the client's value of it, not the one the origin saw — the
    // response is passed on, not stored
    ? & has_vary ( __pc_vary_rewritten ( slice_from_vec [u] . d nvary ) ) { ^ ( __pc_retire c fl d ) } {}
    // ignore_cache_control: the zone's default_ttl_s, whatever the response's
    // Cache-Control and Expires say — but a private or no-store one is
    // still never stored
    : CacheCtl rc2 ? . c ignore_cc ( __pc_ignored rc ) rc
    : b exp2 | has_exp . c ignore_cc
    ? ! ( cache_storable T . r status . . fl cr cc rc2 exp2 . . fl cr auth cookie vstar ) { ^ ( __pc_retire c fl d ) } {}
    // a body longer than the zone takes: passed on, not kept
    ? > . r clen . c max_object { ^ ( __pc_retire c fl d ) } {}
    : i now ( now_seconds )
    : i dt ? ( ch_field b hs . r nhdr `date` tmp ) ( cache_date ( slice_from_vec [u] tmp ) ) -1
    : i date ? >= dt 0 dt now
    : i agev ? ( ch_field b hs . r nhdr `age` tmp ) ( __pc_digits ( slice_from_vec [u] tmp ) ) -1
    : String lastmod ? ( ch_field b hs . r nhdr `last-modified` tmp ) ( bytes_to_str tmp ) ( string_new )
    : i lm ? > ( string_len lastmod ) 0 ( cache_date ( slice_of_str ( string_data lastmod ) ) ) -1
    : String etag ? ( ch_field b hs . r nhdr `etag` tmp ) ( bytes_to_str tmp ) ( string_new )
    : i life ? . c ignore_cc . c default_ttl ( cache_lifetime rc . r status date expires ? >= lm 0 lm -1 . c heur_max )
    : ( Vec u ) head ( vec_new [u] )
    ( __pc_stored_head b r hs cn head )
    ( vec_clear [CEntry] . d ne )
    ( vec_push [CEntry] . d ne @ CEntry {
        0 ( arc_new [( Vec u )] head ) ( arc_new [( Vec u )] ( vec_new [u] ) ) . r status . fl req_time now date agev life rc2
        etag lastmod 0 ( string_new ) 0 ( string_new ) 0 0 ( string_new )
    } )
    = . fl keep T
    = . fl limit . c max_object
    ( vec_clear [u] . d buf )
    = . fl dcs ( ck_new )
    ^ T
}

@ __pc_digits ( Slice u ) v → i {
    : i n ( slice_len [u] v )
    : ~ i x 0
    : ~ i p 0
    ~ & < p n & >= ( slice_byte v p ) 48 <= ( slice_byte v p ) 57 {
        ? < x 2147483648 { = x + * x 10 - ( slice_byte v p ) 48 } {}
        = p + p 1
    }
    ^ ? == p 0 -1 x
}

// Body bytes of the response as they came from the upstream (`chunked`:
// in its framing, decoded here), into the entry being kept. Past the
// zone's object size the entry is given up.
@ pc_tee inout CFill fl ? CFillD od ( Slice u ) s b chunked → v {
    ? ! . fl keep { ^ } {}
    ?? od {
        T d → {
            ? chunked {
                : i e ( ck_scan_into . fl dcs s 0 T . d buf )
                ? == e -2 { = . fl keep F } {}
            } { ( bytes_extend_slice . d buf s ) }
            ? > ( vec_len [u] . d buf ) . fl limit {
                = . fl keep F
                // (a revalidation's replacement given up: the old entry
                // goes too, when the response ends — __px_cache_done)
                = . fl retire . fl has_old
                ( vec_clear [u] . d buf )
            } {}
        }
        F → {}
    }
}

// The whole body came: the entry goes into the zone.
@ pc_finish Cache c inout CFill fl ? CFillD od → v {
    ? ! . fl keep { ^ } {}
    = . fl keep F
    ?? od {
        T d → {
            ?? ( vec_get [CEntry] . d ne 0 ) {
                T ne → {
                    : ( Vec u ) rk ( vec_new [u] )
                    ( ch_rkey . d key . fl gen ( slice_from_vec [u] . d nvary ) ( slice_from_vec [u] . d rqh ) . d rqhs . fl rqn rk )
                    : String rks ( bytes_to_str rk )
                    : ( Vec u ) body ( vec_new [u] )
                    ( bytes_extend_bytes body . d buf )
                    ( vec_clear [u] . d buf )
                    : i size + + ( vec_len [u] body ) ( vec_len [u] ( arc_get [( Vec u )] . ne head ) ) 256
                    : CEntry e @ CEntry {
                        0 ( arc_clone [( Vec u )] . ne head ) ( arc_new [( Vec u )] body ) . ne status . ne req_time . ne resp_time . ne date
                        . ne age_value . ne lifetime . ne rc ( string_clone . ne etag ) ( string_clone . ne lastmod ) size ( string_new ) 0 ( string_new ) 0 0 ( string_new )
                    }
                    ( ch_store c . d key . fl gen ( bytes_to_str . d nvary ) rks ( bytes_to_str . d rkey ) . fl token e )
                }
                F → {}
            }
        }
        F → {}
    }
}

// A 304 for a revalidation (§4.3.4): the stale entry, refreshed by what
// the 304 says (its Cache-Control, Expires, Date, Age), stored again
// under the key it was found under. The refreshed entry.
@ pc_refresh Cache c inout CFill fl ? CFillD od ( Slice u ) b RespHead r ( Vec i ) hs → CEntry {
    ^ ?? od {
        T d → ?? ( vec_get [CEntry] . d old 0 ) {
            T o → ( __pc_refresh c fl d o b r hs )
            F → ( ch_empty_entry )
        }
        F → ( ch_empty_entry )
    }
}

@ __pc_refresh Cache c inout CFill fl CFillD d CEntry o0 ( Slice u ) b RespHead r ( Vec i ) hs → CEntry {
    : ( Vec u ) tmp0 ( vec_new [u] )
    // a 304 naming another representation (a strong ETag that is not the
    // stored one's) does not validate this one (§4.3.4): it is not merged,
    // and the entry stays as it was — stale, to be validated again
    ? ( ch_field b hs . r nhdr `etag` tmp0 ) {
        : ( Slice u ) nt ( slice_from_vec [u] tmp0 )
        : b weak & > ( slice_len [u] nt ) 1 & == ( slice_byte nt 0 ) 87 == ( slice_byte nt 1 ) 47
        ? & ! weak ! ( slice_bytes_eq nt ( slice_of_str ( string_data . o0 etag ) ) ) {
            // (the request is asked again without the validators: refuse)
            = . fl refuse T
            ^ ( ch_dup o0 )
        } {}
    } {}
    // a disk entry's body comes into memory first: the refreshed response
    // is stored whole (a new file), and the request is answered from it
    // even when it may no longer be stored
    : CEntry o ?? ( __pc_in_memory o0 ) {
        T x → x
        F → {
            // its file gone (a purge, the budget): nothing to answer with —
            // asked again without the validators, nothing stored
            = . fl refuse T
            ^ ( ch_dup o0 )
        }
    }
    // the stored head, its fields updated by the 304's (§3.2): what the
    // 304 says replaces what was stored under the same name
    : ( Vec i ) cn ( vec_new [i] )
    : b _t ( hd_conn_tokens b hs . r nhdr cn )
    : ( Vec u ) head ( vec_new [u] )
    ( __pc_merge_head ( arc_get [( Vec u )] . o head ) b r hs cn head )
    // …and read again as a head, for what freshness it now has
    : ( Vec u ) hb ( vec_new [u] )
    ( bytes_extend_bytes hb head )
    ( bytes_extend_str hb `\r\n` )
    : ( Slice u ) mb ( slice_from_vec [u] hb )
    : ( Vec i ) mhs ( vec_new [i] )
    : i mn ?? ( hd_parse_response mb ( vec_len [u] hb ) mhs ) { T x → . x nhdr F _ → -1 }
    ? < mn 0 { ^ ( ch_dup o ) } {}
    : ( Vec u ) tmp ( vec_new [u] )
    : ~ CacheCtl rc ( cc_new )
    ? ( ch_field mb mhs mn `cache-control` tmp ) { ( cc_parse rc ( slice_from_vec [u] tmp ) ) } {}
    : b has_exp ( ch_field mb mhs mn `expires` tmp )
    : i expires ? has_exp ( cache_date ( slice_from_vec [u] tmp ) ) -1
    : i now ( now_seconds )
    : i dt ? ( ch_field mb mhs mn `date` tmp ) ( cache_date ( slice_from_vec [u] tmp ) ) -1
    : i date ? >= dt 0 dt now
    // (Age is the 304's own: the stored head keeps none)
    : i agev ? ( ch_field b hs . r nhdr `age` tmp ) ( __pc_digits ( slice_from_vec [u] tmp ) ) -1
    : String lastmod ? ( ch_field mb mhs mn `last-modified` tmp ) ( bytes_to_str tmp ) ( string_new )
    : i lm ? > ( string_len lastmod ) 0 ( cache_date ( slice_of_str ( string_data lastmod ) ) ) -1
    : String etag ? ( ch_field mb mhs mn `etag` tmp ) ( bytes_to_str tmp ) ( string_new )
    // (ignore_cache_control: the zone's default_ttl_s, as when it was stored)
    : CacheCtl rcx ? . c ignore_cc ( __pc_ignored rc ) rc
    : i life ? . c ignore_cc . c default_ttl ( cache_lifetime rc . o status date expires ? >= lm 0 lm -1 . c heur_max )
    : i size + + ( vec_len [u] ( arc_get [( Vec u )] . o body ) ) ( vec_len [u] head ) 256
    : CEntry e @ CEntry {
        0 ( arc_new [( Vec u )] head ) ( arc_clone [( Vec u )] . o body ) . o status . fl req_time now date agev life rcx
        etag lastmod size ( string_new ) 0 ( string_new ) 0 0 ( string_new )
    }
    // stored again only while it may be (§3): a 304 that makes it
    // private or no-store, sets a cookie, or changes its Vary, takes it out
    : b cookie ( ch_field mb mhs mn `set-cookie` tmp )
    : b nv ( ch_field mb mhs mn `vary` tmp )
    : String nvary ? nv ( bytes_to_str tmp ) ( string_new )
    : String ovary ( __pc_head_field ( arc_get [( Vec u )] . o head ) `vary` )
    : b vstar & nv ( cache_vary_star ( slice_of_str ( string_data nvary ) ) )
    : b ok & ( cache_storable T . o status . . fl cr cc rcx | has_exp . c ignore_cc . . fl cr auth cookie vstar ) != 0 ( nurl_str_eq ( string_data nvary ) ( string_data ovary ) )
    // (stored as a fill is: under its key, if this request's fill still
    // owns it and no invalidation came meanwhile — a late 304 cannot put
    // back what a purge took away)
    ? ok { ( ch_store c . d key . fl gen ovary ( bytes_to_str . d rkey ) ( bytes_to_str . d rkey ) . fl token ( ch_dup e ) ) } { ( ch_drop c ( bytes_to_str . d rkey ) ( bytes_to_str . d rkey ) . fl token ) }
    ^ e
}

// An entry with its body in memory: a disk tier entry's read from its
// file (the entry as it is when that fails).
@ __pc_in_memory CEntry o → ?CEntry {
    ? == 0 ( string_len . o file ) { ^ @ ?CEntry { T ( ch_dup o ) } } {}
    : PFile f ?? ( pfile_open ( string_data . o file ) PFILE_READ ) { T x → x F _ → { ^ @ ?CEntry { F } } }
    : ( Vec u ) body ?? ( pfile_read_vec_at f . o boff . o blen ) { T x → x F _ → { ^ @ ?CEntry { F } } }
    ? != ( vec_len [u] body ) . o blen { ^ @ ?CEntry { F } } {}
    ^ @ ?CEntry { T @ CEntry {
            0 ( arc_clone [( Vec u )] . o head ) ( arc_new [( Vec u )] body ) . o status . o req_time . o resp_time . o date
            . o age_value . o lifetime . o rc ( string_clone . o etag ) ( string_clone . o lastmod ) . o size ( string_new ) 0 ( string_new ) 0 0 ( string_new )
        } }
}

// The value of field `lname` in a stored head (its lines joined), "".
@ __pc_head_field ( Vec u ) head s lname → String {
    : ( Vec u ) hb ( vec_new [u] )
    ( bytes_extend_bytes hb head )
    ( bytes_extend_str hb `\r\n` )
    : ( Vec i ) hs ( vec_new [i] )
    : i n ?? ( hd_parse_response ( slice_from_vec [u] hb ) ( vec_len [u] hb ) hs ) { T x → . x nhdr F _ → 0 }
    : ( Vec u ) tmp ( vec_new [u] )
    ? ( ch_field ( slice_from_vec [u] hb ) hs n lname tmp ) { ^ ( bytes_to_str tmp ) } {}
    ^ ( string_new )
}

// A stored head (`old`: status line and fields, CRLF each) with a 304's
// fields put in (§3.2): an old field the 304 also has goes, and the
// 304's end-to-end fields are added, except its framing and Age.
@ __pc_merge_head ( Vec u ) old ( Slice u ) b RespHead r ( Vec i ) hs ( Vec i ) cn ( Vec u ) out → v {
    ( vec_clear [u] out )
    : ( Vec u ) ob ( vec_new [u] )
    ( bytes_extend_bytes ob old )
    ( bytes_extend_str ob `\r\n` )
    : ( Slice u ) os ( slice_from_vec [u] ob )
    : ( Vec i ) ohs ( vec_new [i] )
    : i on ?? ( hd_parse_response os ( vec_len [u] ob ) ohs ) { T x → . x nhdr F _ → -1 }
    ? < on 0 {
        ( bytes_extend_bytes out old )
        ^
    } {}
    // the status line
    : ~ i e 0
    ~ & < e ( vec_len [u] old ) != ( vec_at [u] old e ) 10 { = e + e 1 }
    ( bytes_extend_slice out ( slice_window [u] os 0 + e 1 ) )
    : ~ i k 0
    ~ < k on {
        : ( Slice u ) nm ( slice_window [u] os ( hd_name_off ohs k ) ( hd_name_len ohs k ) )
        ? ! ( __pc_has_field b hs . r nhdr cn nm ) {
            ( bytes_extend_slice out nm )
            ( bytes_extend_str out `: ` )
            ( bytes_extend_slice out ( slice_window [u] os ( hd_value_off ohs k ) ( hd_value_len ohs k ) ) )
            ( bytes_extend_str out `\r\n` )
        } {}
        = k + k 1
    }
    : ~ i j 0
    ~ < j . r nhdr {
        ? ( __pc_mergeable b hs cn j ) {
            ( bytes_extend_slice out ( slice_window [u] b ( hd_name_off hs j ) ( hd_name_len hs j ) ) )
            ( bytes_extend_str out `: ` )
            ( bytes_extend_slice out ( slice_window [u] b ( hd_value_off hs j ) ( hd_value_len hs j ) ) )
            ( bytes_extend_str out `\r\n` )
        } {}
        = j + j 1
    }
}

// Is field `k` of a 304 one that updates a stored response?
@ __pc_mergeable ( Slice u ) b ( Vec i ) hs ( Vec i ) cn i k → b {
    ? | ( hd_is_hop_by_hop ( hd_kind hs k ) ) ( hd_conn_listed b hs cn k ) { ^ F } {}
    : i o ( hd_name_off hs k )
    : i l ( hd_name_len hs k )
    ^ ! | ( hd_ci_eq b o l `age` ) ( hd_ci_eq b o l `content-length` )
}

// Does the 304 carry an updating field named `nm`?
@ __pc_has_field ( Slice u ) b ( Vec i ) hs i n ( Vec i ) cn ( Slice u ) nm → b {
    : String lname ( ch_lower nm )
    : ~ i k 0
    ~ < k n {
        ? & ( hd_ci_eq b ( hd_name_off hs k ) ( hd_name_len hs k ) ( string_data lname ) ) ( __pc_mergeable b hs cn k ) { ^ T } {}
        = k + k 1
    }
    ^ F
}

// ── purge ─────────────────────────────────────────────────────────

// A purge location (`purge = "zone"`): `PURGE` or `DELETE` of the
// location's prefix and a path makes that URL's stored responses stale,
// for either scheme, under the request's Host; a path ending in `*`
// does so for every URL it begins. The answer: `200` with the count of
// keys, `404` when none was stored, `405` for another method. (It is an
// administrative endpoint: put it on an address only operators reach.)
// T: the connection closes.
@ pc_purge Rt rt inout Cx cx ( Slice u ) b ReqHead h Location loc b ho → b {
    : i mt . h method
    : b purge_m & == mt ( hd_method_other ) ( hd_ci_eq b . h m_off . h m_len `purge` )
    ? ! | purge_m == mt ( hd_method_delete ) {
        ^ ! ( sv_simple cx 405 `` `` . h close ho )
    } {}
    : Cache c ( vec_at [Cache] . rt caches . loc cache )
    // the URL's path: the raw target past the location's prefix, so it
    // is the key's own spelling
    : i pl ( string_len . loc path )
    : i tl - + . h t_off . h t_len . h p_off
    : ( Slice u ) target ( slice_window [u] b . h p_off tl )
    : ( Slice u ) pre ( slice_of_str ( string_data . loc path ) )
    ? | < tl pl ! ( slice_bytes_eq ( slice_window [u] target 0 pl ) pre ) {
        ^ ! ( sv_simple cx 400 `` `` . h close ho )
    } {}
    // (the location's prefix ends where the URL's path begins: its slash
    // stays with the path)
    : i cut ? & > pl 0 == ( slice_byte pre - pl 1 ) 47 - pl 1 pl
    : ( Slice u ) path ( slice_window [u] target cut - tl cut )
    : ( Slice u ) host ? >= . h host_off 0 ( slice_window [u] b . h host_off . h host_len ) ( slice_window [u] b 0 0 )
    : i n ( slice_len [u] path )
    : b prefix & > n 0 == ( slice_byte path - n 1 ) 42
    : ( Slice u ) p ? prefix ( slice_window [u] path 0 - n 1 ) path
    : ~ i count 0
    : ~ b failed F
    : ( Vec u ) key ( vec_new [u] )
    : ~ i s 0
    ~ < s 2 {
        ( vec_clear [u] key )
        ( cache_key_base key == s 1 host p )
        : i got ? prefix ( ch_purge_prefix c key ) ( ch_invalidate c key )
        ? < got 0 { = failed T } { = count + count got }
        = s + s 1
    }
    // a file that would not go comes back after a restart: not purged
    ? failed { ^ ! ( sv_simple cx 500 `purge incomplete: a disk tier file could not be removed\n` `` . h close ho ) } {}
    ? == count 0 { ^ ! ( sv_simple cx 404 `nothing stored\n` `` . h close ho ) } {}
    : String msg ( string_from `purged ` )
    ( string_push_int msg count )
    ( string_push_char msg 10 )
    ^ ! ( sv_simple cx 200 ( string_data msg ) `` . h close ho )
}

// ── background revalidation (stale-while-revalidate) ──────────────

// The busy mark a background revalidation holds, for a fiber that has
// the zone but not the Rt.
@ pc_guard_c Cache c CFill fl ? CFillD od → CGuard {
    ? ! . fl fill { ^ @ CGuard { @ ?CGuardD { F } } } {}
    ^ ?? od {
        T d → @ CGuard { @ ?CGuardD { T @ CGuardD { ( Locked_share [CZone] . c z ) ( bytes_to_str . d rkey ) . fl token } } }
        F → @ CGuard { @ ?CGuardD { F } }
    }
}

// A share of zone `ci`, for a fiber of its own.
@ pc_cache_share Rt rt i ci → Cache {
    : Cache c ( vec_at [Cache] . rt caches ci )
    ^ @ Cache { ( Locked_share [CZone] . c z ) . c max_bytes . c max_object . c heur_max . c lock_ms ( string_clone . c path ) . c max_disk . c ignore_cc . c default_ttl . c min_uses }
}

// The revalidation itself, on a fiber of its own: `req` (a whole GET
// with the entry's validators and `Connection: close`) to `host:port`,
// the response read to its end (within the zone's object size), and the
// entry refreshed by a 304 or replaced by a storable response. Anything
// else — a failure, a 5xx, a response that may not be stored — leaves
// the stale entry as it was. The busy mark goes at the end, whichever.
@ pc_bg_fetch Cache c String host i port i cms i rms ( Vec u ) req CFill fl0 ? CFillD od → v {
    : CGuard _g ( pc_guard_c c fl0 od )
    : ~ CFill fl fl0
    = . fl req_time ( now_seconds )
    : TcpConn up ?? ( tcp_connect_timeout ( string_data host ) port cms ) { T x → x F _ → { ^ } }
    ( tcp_set_timeout up rms )
    ?? ( tcp_write_all up req ) { T _ → {} F _ → { ^ } }
    : ( Vec u ) rb ( vec_new [u] )
    : i cap + . c max_object 65536
    : ( Vec i ) hs ( vec_new [i] )
    // read until the response is whole by its own framing (a server may
    // keep the connection open whatever Connection says): the head for a
    // 304 or 204, Content-Length bytes, the last chunk, or else the close
    : ~ i end -1
    : ~ b whole F
    // (one chunk scanner for the body, fed only the bytes each read adds)
    : ~ ChunkScan cs0 ( ck_new )
    : ~ i scanned -1
    // (one deadline for the whole exchange: interim heads sent forever, a
    // read at a time, do not keep it going)
    : i deadline + ( monotonic_ms ) rms
    ~ & ! whole < ( vec_len [u] rb ) cap {
        ? > ( monotonic_ms ) deadline { ^ } {}
        : ~ b eof F
        ?? ( tcp_read_into up rb 65536 ) {
            T _ → {}
            F e → {
                ? ?? e { NetClosed → T _ → F } { = eof T } { ^ }
            }
        }
        // interim heads (103 Early Hints, a 100) come first: each is
        // dropped, and the final head is the one read
        : ~ b again T
        ~ again {
            = again F
            : ( Slice u ) sv0 ( slice_from_vec [u] rb )
            ? < end 0 { = end ( hd_find_end sv0 0 ) } {}
            ? >= end 0 {
                ?? ( hd_parse_response sv0 end hs ) {
                    T r1 → {
                        ? & >= . r1 status 100 < . r1 status 200 {
                            ( bytes_drop_front rb end )
                            = end -1
                            = again T
                        } {}
                    }
                    F _ → { ^ }
                }
            } {}
        }
        : ( Slice u ) sv ( slice_from_vec [u] rb )
        ? >= end 0 {
            ?? ( hd_parse_response sv end hs ) {
                T r0 → {
                    : i bl0 - ( vec_len [u] rb ) end
                    ? | == . r0 status 304 == . r0 status 204 { = whole T } {
                        ? . r0 chunked {
                            ? < scanned end { = scanned end } {}
                            : i ce ( ck_scan cs0 sv scanned )
                            ? == ce -2 { ^ } {}
                            = whole >= ce 0
                            = scanned ( vec_len [u] rb )
                        } {
                            ? >= . r0 clen 0 { = whole >= bl0 . r0 clen } { = whole eof }
                        }
                    }
                }
                F _ → { ^ }
            }
        } {}
        ? & eof ! whole { ^ } {}
    }
    ? ! whole {
        // stopped at the read cap: a final response proven larger than the
        // zone takes (its Content-Length, or the chunk sizes announced so
        // far — not the raw bytes) replaces the stale entry all the same,
        // which goes
        ? >= end 0 {
            ?? ( hd_parse_response ( slice_from_vec [u] rb ) end hs ) {
                T r2 → {
                    : b final & >= . r2 status 200 < . r2 status 300
                    : b big | > . r2 clen . c max_object & . r2 chunked > . cs0 data . c max_object
                    ? & final big { ?? od { T d → { : b _r ( __pc_retire c fl d ) } F → {} } } {}
                }
                F _ → {}
            }
        } {}
        ^
    } {}
    : ( Slice u ) all ( slice_from_vec [u] rb )
    : RespHead r ?? ( hd_parse_response all end hs ) { T x → x F _ → { ^ } }
    ? & . fl reval == . r status 304 {
        : CEntry _e ( pc_refresh c fl od all r hs )
        ^
    } {}
    ? | < . r status 200 >= . r status 500 { ^ } {}
    : ( Vec i ) cn ( vec_new [i] )
    ? ! ( hd_conn_tokens all hs . r nhdr cn ) { ^ } {}
    ? ! ( pc_consider c fl od all r hs cn ) { ^ } {}
    : i bl - ( vec_len [u] rb ) end
    : ( Slice u ) body ( slice_window [u] all end bl )
    // only a whole body is stored: its length all there, its last chunk
    ? . r chunked {
        : ~ ChunkScan cs ( ck_new )
        ? < ( ck_scan cs body 0 ) 0 { ^ } {}
        ( pc_tee fl od body T )
    } {
        ? >= . r clen 0 {
            ? < bl . r clen { ^ } {}
            ( pc_tee fl od ( slice_window [u] body 0 . r clen ) F )
        } { ( pc_tee fl od body F ) }
    }
    ( pc_finish c fl od )
    // (a replacement given up as its body came: the stale entry goes)
    ( pc_retire_late c fl od )
}

// An unsafe method's final response came, and it is not an error: the
// key's stored responses are stale now (RFC 9111 §4.4), before its body
// is pumped and whatever becomes of it.
@ pc_invalidate Rt rt inout CFill fl ? CFillD od → v {
    ? ! . fl inval { ^ } {}
    = . fl inval F
    ?? od {
        T d → { : i _i ( ch_invalidate ( vec_at [Cache] . rt caches . fl ci ) . d key ) }
        F → {}
    }
}

// ── ranges from a stored response ─────────────────────────────────

// The stored fields (each `Name: value` CRLF of `head`, the status line
// left out), less the one named `skip` (lower case; "" for none).
@ __pc_fields ( Vec u ) o ( Vec u ) head s skip → v {
    : ( Slice u ) h ( slice_from_vec [u] head )
    : i n ( slice_len [u] h )
    : i sl ( nurl_str_len skip )
    : ~ i p 0
    ~ & < p n != ( slice_byte h p ) 10 { = p + p 1 }
    = p + p 1
    ~ < p n {
        : i a p
        ~ & < p n != ( slice_byte h p ) 10 { = p + p 1 }
        : i e ? < p n + p 1 n
        : ~ b drop F
        ? & > sl 0 & < + a sl e == ( slice_byte h + a sl ) 58 { = drop ( hd_ci_eq h a sl skip ) } {}
        ? ! drop { ( bytes_extend_slice o ( slice_window [u] h a - e a ) ) } {}
        = p e
    }
}

// The body bytes [start, start+len) of entry `e` onto the client: from
// memory, or by sendfile from its disk tier file (`f`).
@ __pc_body_part inout Cx cx CEntry e ? PFile f i start i len → b {
    ?? f {
        T pf → {
            : i got ?? ( cx_sendfile cx pf + . e boff start len ) { T x → x F _ → { ^ F } }
            ^ == got len
        }
        F → {
            : ( Vec u ) part ( vec_new [u] )
            ( bytes_extend_slice part ( slice_window [u] ( slice_from_vec [u] ( arc_get [( Vec u )] . e body ) ) start len ) )
            ^ ( cx_write cx part )
        }
    }
}

// A Range request answered from a stored 200 (RFC 9110 §14, with
// ext/http_range.nu as the static files do): `206` with one range, or
// several as multipart/byteranges; `416` for none satisfiable; the whole
// `200` for another unit, too many ranges, or an If-Range that does not
// match. F: the client went away.
@ pc_serve_range inout Cx cx CEntry e i age ( Slice u ) b ( Vec i ) hs i n i max_ranges b ho b close → b {
    : b ondisk > ( string_len . e file ) 0
    : i size ? ondisk . e blen ( vec_len [u] ( arc_get [( Vec u )] . e body ) )
    : i rk ( hd_find hs ( hd_kind_range ) )
    : i ik ( hd_find hs ( hd_kind_if_range ) )
    // If-Range by date only for a strong Last-Modified: a second or more
    // before the response's Date (RFC 9110 §8.8.2.2)
    : i lm ? > ( string_len . e lastmod ) 0 ( cache_date ( slice_of_str ( string_data . e lastmod ) ) ) -1
    // (and only against a Date the origin sent: the time it was received is
    // no evidence of the origin's clock)
    : i odate ( cache_date ( slice_of_str ( string_data ( __pc_head_field ( arc_get [( Vec u )] . e head ) `date` ) ) ) )
    : b lm_strong & & >= lm 0 >= odate 0 <= + lm 1 odate
    : b ok | < ik 0 ( range_if_range_ok ( slice_window [u] b ( hd_value_off hs ik ) ( hd_value_len hs ik ) ) ( slice_of_str ( string_data . e etag ) ) ( slice_of_str ( string_data . e lastmod ) ) lm_strong )
    : i verdict ? & ok >= rk 0 ( range_eval ( slice_window [u] b ( hd_value_off hs rk ) ( hd_value_len hs rk ) ) size max_ranges . cx rg ) ( range_whole )
    ? == verdict ( range_whole ) { ^ ( pc_serve cx e age F ho close ) } {}
    : ( Vec u ) cs ( vec_new [u] )
    ( cache_status_hit cs `nproxy` - . e lifetime age )
    : ( Vec u ) o . cx out
    ( vec_clear [u] o )
    : ( Vec u ) hd ( arc_get [( Vec u )] . e head )
    ? == verdict ( range_unsatisfiable ) {
        ( bytes_extend_str o `HTTP/1.1 416 Range Not Satisfiable\r\nContent-Range: ` )
        ( range_content_range_unsat o size )
        ( bytes_extend_str o `\r\nAge: ` )
        ( bytes_push_int o age )
        ( bytes_extend_str o `\r\nCache-Status: ` )
        ( bytes_extend_bytes o cs )
        ( bytes_extend_str o `\r\nContent-Length: 0\r\n` )
        ? close { ( bytes_extend_str o `Connection: close\r\n` ) } {}
        ( bytes_extend_str o `\r\n` )
        = . cx status 416
        = . cx sent 0
        ^ ( cx_write cx o )
    } {}
    : i nr ( vec_len [ByteRange] . cx rg )
    : b multi > nr 1
    : String ctype ( __pc_head_field hd `content-type` )
    : ( Vec u ) bd ( vec_new [u] )
    ? multi { ( __pc_boundary bd ) } {}
    ( bytes_extend_str o `HTTP/1.1 206 Partial Content\r\n` )
    ( __pc_fields o hd ? multi `content-type` `` )
    ? multi {
        ( bytes_extend_str o `Content-Type: multipart/byteranges; boundary=` )
        ( bytes_extend_bytes o bd )
        ( bytes_extend_str o `\r\n` )
    } {
        : ByteRange r0 ( vec_at [ByteRange] . cx rg 0 )
        ( bytes_extend_str o `Content-Range: ` )
        ( range_content_range o . r0 start . r0 len size )
        ( bytes_extend_str o `\r\n` )
    }
    : i blen ? multi ( range_multipart_length . cx rg ( vec_len [u] bd ) ( string_len ctype ) size ) . ( vec_at [ByteRange] . cx rg 0 ) len
    ( bytes_extend_str o `Age: ` )
    ( bytes_push_int o age )
    ( bytes_extend_str o `\r\nCache-Status: ` )
    ( bytes_extend_bytes o cs )
    ( bytes_extend_str o `\r\nContent-Length: ` )
    ( bytes_push_int o blen )
    ( bytes_extend_str o `\r\n` )
    ( bytes_extend_bytes o . cx altsvc )
    ? close { ( bytes_extend_str o `Connection: close\r\n` ) } {}
    ( bytes_extend_str o `\r\n` )
    = . cx status 206
    = . cx sent 0
    : ?PFile f ? ondisk ?? ( pfile_open ( string_data . e file ) PFILE_READ ) { T x → @ ?PFile { T x } F _ → @ ?PFile { F } } @ ?PFile { F }
    ? & ondisk ! ?? f { T _ → T F → F } {
        : b _w ( sv_simple cx 503 `` `` T ho )
        ^ F
    } {}
    ? ( cx_write cx o ) {} { ^ F }
    ? ho { ^ T } {}
    : ~ i k 0
    ~ < k nr {
        : ByteRange r ( vec_at [ByteRange] . cx rg k )
        ? multi {
            ( vec_clear [u] o )
            ( range_part_head o ( slice_from_vec [u] bd ) ( string_data ctype ) r size )
            ? ( cx_write cx o ) {} { ^ F }
        } {}
        ? ( __pc_body_part cx e f . r start . r len ) {} { ^ F }
        = k + k 1
    }
    ? multi {
        ( vec_clear [u] o )
        ( range_multipart_end o ( slice_from_vec [u] bd ) )
        ? ( cx_write cx o ) {} { ^ F }
    } {}
    = . cx sent blen
    ^ T
}

// A multipart boundary: 24 random hex digits.
@ __pc_boundary ( Vec u ) bd → v {
    : ~ i x ( rand_u64 )
    : ~ i y ( rand_u64 )
    : ~ i k 0
    ~ < k 24 {
        : i d & ? < k 12 x y 15
        ( vec_push [u] bd # u ? < d 10 + 48 d + 87 d )
        ? < k 12 { = x >> x 4 } { = y >> y 4 }
        = k + k 1
    }
}

// A response's Cache-Control as ignore_cache_control reads it: nothing
// but what keeps it out of a shared cache (private, no-store).
@ __pc_ignored CacheCtl rc → CacheCtl {
    : ~ CacheCtl x ( cc_new )
    = . x private . rc private
    = . x no_store . rc no_store
    = . x present T
    ^ x
}

// Does the Vary value `v` name a field the proxy rewrites or removes?
@ __pc_vary_rewritten ( Slice u ) v → b {
    : ( Vec i ) names ( vec_new [i] )
    ( cache_vary_names v names )
    : i nn / ( vec_len [i] names ) 2
    : ~ i j 0
    ~ < j nn {
        : i o ( vec_at [i] names * j 2 )
        : i l ( vec_at [i] names + * j 2 1 )
        ? ( __pc_rewritten_name v o l ) { ^ T } {}
        = j + j 1
    }
    ^ F
}

@ __pc_rewritten_name ( Slice u ) v i o i l → b {
    : s ns `x-real-ip x-forwarded-for x-forwarded-proto x-forwarded-host connection keep-alive proxy-connection te trailer transfer-encoding upgrade `
    : ( Slice u ) all ( slice_of_str ns )
    : i n ( slice_len [u] all )
    : ~ i p 0
    ~ < p n {
        : ~ i e p
        ~ != ( slice_byte all e ) 32 { = e + e 1 }
        ? & == - e p l ( hd_ci_eq v o l ( string_data ( bytes_to_str ( slice_to_vec [u] ( slice_window [u] all p - e p ) ) ) ) ) { ^ T } {}
        = p + e 1
    }
    ^ F
}

// A revalidation whose origin sent a whole new response that is not to
// be stored (not storable, a Vary on a field this proxy sets, too
// large): the stale entry it replaced goes too — the origin no longer
// answers with it. F, as a refused store.
@ __pc_retire Cache c inout CFill fl CFillD d → b {
    ? . fl has_old { ( ch_drop c ( bytes_to_str . d rkey ) ( bytes_to_str . d rkey ) . fl token ) } {}
    ^ F
}

// The same, for a replacement given up as its body came (pc_tee).
@ pc_retire_late Cache c inout CFill fl ? CFillD od → v {
    ? ! . fl retire { ^ } {}
    = . fl retire F
    ?? od { T d → { : b _r ( __pc_retire c fl d ) } F → {} }
}
