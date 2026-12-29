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
$ `stdlib/core/box.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/lru.nu`
$ `stdlib/std/hashmap.nu`
$ `stdlib/std/hash_keyed.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/ext/http_cache.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/pfile.nu`
$ `stdlib/std/hash.nu`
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
    // ── a response whose body is on disk (the disk tier) ──
    String file  // "" when the body is in `body`
    i boff  // where the body starts in the file
    i blen  // its length
}

// A key with a fill under way, since `at` (monotonic ms).
: CBusy { String key i at i token b dead }  // dead: an invalidation came while the fill ran

// Entries by their key, the least recently used first to go, and the
// responses among them by their request key.
: CTier {
    ( LruCache CEntry ) lru
    ( HashMap String i ) first  // a request key's first response: its slot in `lru`
    ( Vec i ) links  // for each slot the next and the previous response of its request key: slot + 1, 0 for none
    ( Vec i ) held  // the bytes that `first` takes, one number
}

: CZone {
    CTier mem
    ( Vec CBusy ) busy
    i next_token  // the fills' busy marks are told apart by a token
    i bytes  // the sizes of what is in `mem`
    // the disk tier's index: an entry per file, its body left in the file
    CTier disk
    i dbytes
    // min_uses: how often each key not stored yet was asked
    ( LruCache i ) uses
}

// A zone as the workers share it, with its limits.
: Cache {
    ( Locked CZone ) z
    i max_bytes
    i max_object
    i heur_max
    i lock_ms
    String path  // the disk tier's directory, "" for none
    i max_disk
    b ignore_cc
    i default_ttl
    i min_uses
}

// A zone, its disk tier read back from the files a run before left.
@ ch_new CacheZone cfg → Cache {
    : ~ CZone z @ CZone { ( __ch_tier . cfg max_entries ) ( vec_new [CBusy] ) 1 0 ( __ch_tier . cfg max_entries ) 0 ( lru_new [i] ? > . cfg min_uses 1 . cfg max_entries 1 ) }
    : ~ String path ( string_clone . cfg path )
    ? > ( string_len path ) 0 {
        ?? ( dir_create_all ( string_data path ) ) { T _ → {} F _ → {} }
        // a directory it cannot read (or not a directory at all) is said,
        // and the zone goes on in memory only: not a disk tier that
        // silently writes nothing
        ?? ( dir_list ( string_data path ) ) {
            T _ → {
                // …and one it cannot write in is said the same way
                ? ( __ch_can_write path ) { ( __ch_disk_load z path . cfg max_disk . cfg max_mem ) } {
                    ( nurl_eprint `nproxy: cache zone ` )
                    ( nurl_eprint ( string_data . cfg name ) )
                    ( nurl_eprint `: the disk tier is off — cannot write in the directory ` )
                    ( nurl_eprintln ( string_data path ) )
                    = path ( string_new )
                }
            }
            F e → {
                ( nurl_eprint `nproxy: cache zone ` )
                ( nurl_eprint ( string_data . cfg name ) )
                ( nurl_eprint `: the disk tier is off — cannot use the directory ` )
                ( nurl_eprintln ( string_data path ) )
                = path ( string_new )
            }
        }
    } {}
    ^ @ Cache { ( locked_new [CZone] z ) . cfg max_mem . cfg max_object . cfg heur_max . cfg lock_ms path . cfg max_disk . cfg ignore_cc . cfg default_ttl . cfg min_uses }
}

@ ch_empty_entry → CEntry {
    ^ @ CEntry {
        0 ( arc_new [( Vec u )] ( vec_new [u] ) ) ( arc_new [( Vec u )] ( vec_new [u] ) ) 0 0 0 0 -1 0 ( cc_new )
        ( string_new ) ( string_new ) 0 ( string_new ) 0 ( string_new ) 0 0
    }
}

// A share of an entry, for use outside the lock.
@ ch_dup CEntry e → CEntry { ^ ( __ch_sized e . e size ) }

// The same, counting `size` bytes.
@ __ch_sized CEntry e i size → CEntry {
    ^ @ CEntry {
        . e kind ( arc_clone [( Vec u )] . e head ) ( arc_clone [( Vec u )] . e body ) . e status . e req_time . e resp_time
        . e date . e age_value . e lifetime . e rc ( string_clone . e etag ) ( string_clone . e lastmod ) size
        ( string_clone . e vary ) . e gen ( string_clone . e file ) . e boff . e blen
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
        : String lname ( ch_lower name )
        // (an absent field is not an empty one, §4.1: `!` marks absence)
        ? ( __ch_field_exact b hs n ( string_data lname ) val ) { ( cache_key_field out name ( slice_from_vec [u] val ) ) } {
            ( vec_push [u] out 10 )
            ( bytes_extend_str out ( string_data lname ) )
            ( vec_push [u] out 33 )
        }
        = j + j 1
    }
}

// ch_field, the names compared with only A–Z folded to a–z (a Vary
// field name's other bytes are its own: `X^Mode` is not `X~Mode`).
@ __ch_field_exact ( Slice u ) b ( Vec i ) hs i n s lname ( Vec u ) out → b {
    ( vec_clear [u] out )
    : ( Slice u ) w ( slice_of_str lname )
    : ~ b found F
    : ~ i k 0
    ~ < k n {
        : i no ( hd_name_off hs k )
        : i nl ( hd_name_len hs k )
        : ~ b same == nl ( slice_len [u] w )
        : ~ i j 0
        ~ & same < j nl {
            : i c ( slice_byte b + no j )
            : i lc ? & >= c 65 <= c 90 + c 32 c
            ? != lc ( slice_byte w j ) { = same F } {}
            = j + j 1
        }
        ? same {
            ? found { ( bytes_extend_str out `, ` ) } {}
            ( bytes_extend_slice out ( slice_window [u] b ( hd_value_off hs k ) ( hd_value_len hs k ) ) )
            = found T
        } {}
        = k + k 1
    }
    ^ found
}

@ ch_lower ( Slice u ) v → String {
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
    : i n ( vec_len [u] key )
    : String t ( string_with_cap + n 1 )
    ( string_push_char t 100 )
    ( string_push_window t ( slice_from_vec [u] key ) 0 n )
    ^ t
}

// ── a tier ────────────────────────────────────────────────────────
//
// A change to a URL takes out every response stored under it, however many
// Vary has made, and must not go through the whole zone for them. So a tier
// chains the responses of each request key: an entry keeps its slot in the LRU
// as long as it is there, and the chain is made of these. Everything that goes
// into a tier or leaves it, by itself or to make room, goes through __ch_put,
// __ch_take and __ch_take_oldest, which keep the chains.

@ __ch_tier i cap → CTier {
    : ( Vec i ) held ( vec_with_cap [i] 1 )
    ( vec_push [i] held 0 )
    : ( LruCache CEntry ) lru ( lru_new [CEntry] cap )
    ^ @ CTier { lru ( map_new [String i] ) ( vec_zeroed [i] * 2 ( lru_cap [CEntry] lru ) ) held }
}

// What one request key takes in `first` besides its bytes.
: i CH_CHAIN 64

@ __ch_hold CTier t i by → v { ( vec_put [i] . t held 0 + by ( vec_at [i] . t held 0 ) ) }

// The slot of the first response under request key `key`, -1 for none.
@ _ch_first CTier t s key → i {
    ^ ?? ( map_get_with [String i s] . t first key \ s x → i { ^ ( hash_untrusted x ) } \ String a s b → b { ^ ( eq_string ( string_data a ) b ) } ) { T x → x F → -1 }
}

@ __ch_set_first CTier t String key i slot → v {
    : ?i _old ( map_set [String i] . t first key slot \ String x → i { ^ ( hash_untrusted ( string_data x ) ) } \ String a String b → b { ^ ( string_eq a b ) } )
}

@ __ch_no_first CTier t String key → v {
    : ?i _old ( map_remove [String i] . t first key \ String x → i { ^ ( hash_untrusted ( string_data x ) ) } \ String a String b → b { ^ ( string_eq a b ) } )
}

@ _ch_next CTier t i slot → i { ^ - ( vec_at [i] . t links * 2 slot ) 1 }

@ __ch_prev CTier t i slot → i { ^ - ( vec_at [i] . t links + 1 * 2 slot ) 1 }

@ __ch_set_next CTier t i slot i to → v { ( vec_put [i] . t links * 2 slot + to 1 ) }

@ __ch_set_prev CTier t i slot i to → v { ( vec_put [i] . t links + 1 * 2 slot + to 1 ) }

@ __ch_is_response s key → b { ^ == ( nurl_str_get key 0 ) 114 }

// The entry in `slot`, just put there, onto its request key's chain: second,
// so that only the first one of a chain is ever in `first`.
@ __ch_link CTier t i slot → v {
    : String rkey ( vec_at [String] . . t lru keys slot )
    ? ! ( __ch_is_response ( string_data rkey ) ) { ^ } {}
    : String key ( _ch_key_str ( string_data rkey ) )
    : i head ( _ch_first t ( string_data key ) )
    ? < head 0 {
        ( __ch_set_next t slot -1 )
        ( __ch_set_prev t slot -1 )
        ( __ch_hold t + ( string_len key ) CH_CHAIN )
        ( __ch_set_first t key slot )
        ^
    } {}
    : i after ( _ch_next t head )
    ( __ch_set_next t slot after )
    ( __ch_set_prev t slot head )
    ( __ch_set_next t head slot )
    ? >= after 0 { ( __ch_set_prev t after slot ) } {}
}

// The entry in `slot`, about to leave it, off its chain.
@ __ch_unlink CTier t i slot → v {
    : String rkey ( vec_at [String] . . t lru keys slot )
    ? ! ( __ch_is_response ( string_data rkey ) ) { ^ } {}
    : i after ( _ch_next t slot )
    : i before ( __ch_prev t slot )
    ? >= after 0 { ( __ch_set_prev t after before ) } {}
    ? >= before 0 {
        ( __ch_set_next t before after )
        ^
    } {}
    : String key ( _ch_key_str ( string_data rkey ) )
    ? >= after 0 {
        ( __ch_set_first t key after )
        ^
    } {}
    ( __ch_hold t - 0 + ( string_len key ) CH_CHAIN )
    ( __ch_no_first t key )
}

// The slots of the most and of the least recently used entry, -1 for none.
@ __ch_newest CTier t → i { ^ . ( box_get [LruCtl] . . t lru meta ) head }

@ __ch_oldest CTier t → i { ^ . ( box_get [LruCtl] . . t lru meta ) tail }

// Into a tier: what it replaces, or what goes to make room for it.
@ __ch_put CTier t s rkey sink CEntry e → ?CEntry {
    : ~ ? CEntry gone @ ?CEntry { F }
    ? && >= ( lru_len [CEntry] . t lru ) ( lru_cap [CEntry] . t lru ) ! ( lru_contains [CEntry] . t lru rkey ) { = gone ( __ch_take_oldest t ) } {}
    : i n ( lru_len [CEntry] . t lru )
    : ?CEntry old ( lru_put [CEntry] . t lru rkey e )
    ? == n ( lru_len [CEntry] . t lru ) { ^ old } {}
    ( __ch_link t ( __ch_newest t ) )
    ^ gone
}

@ __ch_take CTier t s rkey → ?CEntry {
    // (asked for, it is the most recently used one: that slot is its)
    ? ?? ( lru_get [CEntry] . t lru rkey ) { T _ → F F → T } { ^ @ ?CEntry { F } } {}
    ( __ch_unlink t ( __ch_newest t ) )
    ^ ( lru_remove [CEntry] . t lru rkey )
}

@ __ch_take_oldest CTier t → ?CEntry {
    : i slot ( __ch_oldest t )
    ? < slot 0 { ^ @ ?CEntry { F } } {}
    ( __ch_unlink t slot )
    ^ ( lru_pop_oldest [CEntry] . t lru )
}

// The response keys a tier has under request key `key`, or with `prefix` under
// every one that `key` begins: that is a walk through the tier.
@ __ch_under CTier t s key b prefix ( Vec String ) out → v {
    ? prefix {
        ( lru_each [CEntry] . t lru \ s k CEntry e → v {
            ? & == . e kind 0 ( _ch_key_under ( _ch_key_of k ) key T ) { ( vec_push [String] out ( string_from k ) ) } {}
        } )
        ^
    } {}
    : ~ i slot ( _ch_first t key )
    ~ >= slot 0 {
        ( vec_push [String] out ( string_clone ( vec_at [String] . . t lru keys slot ) ) )
        = slot ( _ch_next t slot )
    }
}

// ── lookup ────────────────────────────────────────────────────────

// What a lookup found.
: CLook {
    i found  // 0 nothing, 1 an entry (in `e`), 2 another fill is under way
    CEntry e
    b fill  // this request fills the key: it was marked busy for it
    String rkey  // the response key (for the fill)
    i gen
    i token  // the fill's busy mark (ch_unbusy removes only its own)
}

@ __ch_find CZone z s rk → ?CEntry {
    ^ ?? ( lru_get [CEntry] . . z mem lru rk ) {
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
    : i min_uses . c min_uses
    ( locked_update [CZone] . c z \ inout CZone z → v {
        : String dk ( __ch_dkey key )
        : ~ i gen 0
        : ~ String vary ( string_new )
        ?? ( lru_get [CEntry] . . z mem lru ( string_data dk ) ) {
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
            F → {
                // the disk tier: its body stays in the file
                ?? ( lru_get [CEntry] . . z disk lru ( string_data rks ) ) {
                    T x → {
                        = e ( ch_dup x )
                        = found 1
                    }
                    F → {}
                }
            }
        }
        : ~ b fill F
        : ~ i tok 0
        // min_uses: a key is filled once it was asked that many times
        : ~ b fillable want_fill
        ? & & want_fill == found 0 > min_uses 1 {
            : ~ i seen 0
            ?? ( lru_peek [i] . z uses ( string_data rks ) ) { T x → { = seen x } F → {} }
            = seen + seen 1
            : ?i _u ( lru_put [i] . z uses ( string_data rks ) seen )
            ? < seen min_uses { = fillable F } {}
        } {}
        ? fillable {
            : i bi ( ch_busy_index z ( string_data rks ) )
            ? < bi 0 {
                = tok . z next_token
                = . z next_token + tok 1
                ( vec_push [CBusy] . z busy @ CBusy { ( string_clone rks ) now tok F } )
                = fill T
            } {
                ? | > - now . ( vec_at [CBusy] . z busy bi ) at lock_ms . ( vec_at [CBusy] . z busy bi ) dead {
                    // a fill that took too long, or one an invalidation made
                    // dead (it can store nothing): this one takes it over
                    = tok . z next_token
                    = . z next_token + tok 1
                    : b _s ( vec_set [CBusy] . z busy bi @ CBusy { ( string_clone rks ) now tok F } )
                    = fill T
                } {
                    ? == found 0 { = found 2 } {}
                }
            }
        } {}
        ( vec_push [CLook] res @ CLook { found e fill rks gen tok } )
    } )
    ^ ?? ( vec_pop [CLook] res ) {
        T l → l
        F → @ CLook { 0 ( ch_empty_entry ) F ( string_new ) 0 0 }
    }
}

// The fill of `rkey` is over (stored or not): its busy mark goes — if it
// is still its own (`token`), not one a later fill took over.
@ ch_unbusy Cache c String rkey i token → v {
    ( locked_update [CZone] . c z \ inout CZone z → v { ( ch_unbusy_in z ( string_data rkey ) token ) } )
}

@ ch_unbusy_in inout CZone z s rkey i token → v {
    : i bi ( ch_busy_index z rkey )
    ? & >= bi 0 == . ( vec_at [CBusy] . z busy bi ) token token { : ?CBusy _g ( vec_remove [CBusy] . z busy bi ) } {}
}

// ── storing ───────────────────────────────────────────────────────

// Store entry `e` under `rkey`, with the descriptor of `key` (Vary value
// `vary`, generation `gen`). Older entries go until the zone is within
// its byte budget.
@ ch_store Cache c ( Vec u ) key i gen String vary String rkey String bkey i token sink CEntry e → v {
    : i max . c max_bytes
    : String dk ( __ch_dkey key )
    // a fill that began before the key's last invalidation is not stored:
    // it would put back what the invalidation took away (asked here for the
    // sake of the file; the lock's holder asks again below)
    ? & > ( string_len . c path ) 0 < gen ( ch_gen c key ) { ^ } {}
    // to the disk tier first, outside the lock: a file per response
    : ( Vec CEntry ) dhold ( vec_new [CEntry] )
    // (written under a temporary name; renamed to its own — published,
    // what a restart reads back — only once the checks below pass)
    : ( Vec String ) dtmp ( vec_new [String] )
    ? > ( string_len . c path ) 0 { ( __ch_disk_write c key gen vary rkey e dhold dtmp ) } {}
    : ( Vec CEntry ) hold ( vec_new [CEntry] )
    ( vec_push [CEntry] hold e )
    : ( Vec String ) gone ( vec_new [String] )
    : i dmax . c max_disk
    ( locked_update [CZone] . c z \ inout CZone z → v {
        // (asked again under the lock: an invalidation may have come
        // while the file was written)
        : ~ i cur -1
        : ~ String curv ( string_new )
        ?? ( lru_peek [CEntry] . . z mem lru ( string_data dk ) ) {
            T d0 → {
                = cur . d0 gen
                = curv ( string_clone . d0 vary )
            }
            F → {}
        }
        // …and a fill whose busy mark a later fill took over (past the lock
        // timeout) is not stored either: that one's response is the newer
        : i bi ( ch_busy_index z ( string_data bkey ) )
        : b owner & >= bi 0 & == . ( vec_at [CBusy] . z busy bi ) token token ! . ( vec_at [CBusy] . z busy bi ) dead
        ? | < gen cur ! owner {
            ?? ( vec_pop [String] dtmp ) { T t → ( vec_push [String] gone t ) F → {} }
        } {
            // a new Vary rule retires the responses stored under the old
            // one, in both tiers (a restart must not find them)
            ? & >= cur 0 == 0 ( nurl_str_eq ( string_data curv ) ( string_data vary ) ) {
                : String ks ( bytes_to_str key )
                ( __ch_drop_responses z ( string_data ks ) gone )
            } {}
            ?? ( vec_pop [CEntry] hold ) {
                T x → {
                    // (with the key it is stored under)
                    : i sz + . x size ( string_len rkey )
                    ?? ( __ch_put . z mem ( string_data rkey ) ( __ch_sized x sz ) ) { T old → { = . z bytes - . z bytes . old size } F → {} }
                    = . z bytes + . z bytes sz
                }
                F → {}
            }
            // the descriptor after its response: the more recent of the two
            // in the LRU, so it is not the first to go
            ( __ch_put_desc z ( string_data dk ) ( string_clone vary ) gen )
            : b published ?? ( vec_pop [String] dtmp ) {
                T t → ?? ( vec_pop [CEntry] dhold ) {
                    T de → ?? ( fs_rename ( string_data t ) ( string_data . de file ) ) {
                        T _ → {
                            ( __ch_disk_put z rkey de dmax gone )
                            T
                        }
                        F _ → {
                            ( vec_push [String] gone t )
                            F
                        }
                    }
                    F → F
                }
                F → F
            }
            ? published {} {
                // no new file (its write failed): an older one of the
                // key's must not answer after memory lets this go
                ?? ( __ch_take . z disk ( string_data rkey ) ) {
                    T old → {
                        = . z dbytes - . z dbytes . old size
                        ( vec_push [String] gone ( string_clone . old file ) )
                    }
                    F → {}
                }
            }
            ( __ch_trim z max gone )
        }
    } )
    : i _f ( __ch_delete_files gone )
}

// The key's generation now (0 when it has no descriptor).
@ ch_gen Cache c ( Vec u ) key → i {
    : String dk ( __ch_dkey key )
    : ( Vec i ) g ( vec_new [i] )
    ( locked_update [CZone] . c z \ inout CZone z → v {
        ?? ( lru_peek [CEntry] . . z mem lru ( string_data dk ) ) { T d → { ( vec_push [i] g . d gen ) } F → {} }
    } )
    ^ ?? ( vec_pop [i] g ) { T x → x F → 0 }
}

// A change through an unsafe method (§4.4), or a purge of one URL: its
// responses go from both tiers (and their files, so a restart cannot
// bring them back), its descriptor gets a new generation, and a fill of
// it still running is marked dead, so it stores nothing when it ends.
// 1 when something was stored, 0 when nothing, -1 when a file would not
// go.
@ ch_invalidate Cache c ( Vec u ) key → i {
    ^ ( __ch_invalidate c key F )
}

// The same for every URL that starts with `prefix`: the count of URLs.
@ ch_purge_prefix Cache c ( Vec u ) prefix → i {
    ^ ( __ch_invalidate c prefix T )
}

@ __ch_invalidate Cache c ( Vec u ) key b prefix → i {
    : i max . c max_bytes
    : ( Vec i ) n ( vec_new [i] )
    : ( Vec String ) gone ( vec_new [String] )
    : String ks ( bytes_to_str key )
    ( locked_update [CZone] . c z \ inout CZone z → v {
        ( vec_push [i] n ( __ch_invalidate_in z ( string_data ks ) prefix gone ) )
        ( __ch_trim z max gone )
    } )
    ? > ( __ch_delete_files gone ) 0 { ^ -1 } {}
    : i got ?? ( vec_pop [i] n ) { T x → x F → 0 }
    ^ ? prefix got ? > got 0 1 0
}

// The request key of a response key (`r` gen ` ` key, then its Vary part
// after a newline), or of a descriptor's (`d` key); "" for neither.
@ _ch_key_of s k → ( Slice u ) {
    : ( Slice u ) v ( slice_of_str k )
    : i n ( slice_len [u] v )
    ? == n 0 { ^ ( slice_window [u] v 0 0 ) } {}
    ? == ( slice_byte v 0 ) 100 { ^ ( slice_window [u] v 1 - n 1 ) } {}
    ? != ( slice_byte v 0 ) 114 { ^ ( slice_window [u] v 0 0 ) } {}
    : ~ i p 1
    ~ & < p n != ( slice_byte v p ) 32 { = p + p 1 }
    = p + p 1
    ? > p n { ^ ( slice_window [u] v 0 0 ) } {}
    : ~ i e p
    ~ & < e n != ( slice_byte v e ) 10 { = e + e 1 }
    ^ ( slice_window [u] v p - e p )
}

@ _ch_key_str s k → String { ^ ( bytes_to_str ( slice_to_vec [u] ( _ch_key_of k ) ) ) }

// Does request key `got` fall under `key`: the same key, or (prefix) one
// it begins?
@ _ch_key_under ( Slice u ) got s key b prefix → b {
    : ( Slice u ) w ( slice_of_str key )
    : i wn ( slice_len [u] w )
    ? prefix {
        ? < ( slice_len [u] got ) wn { ^ F } {}
        ^ ( slice_bytes_eq ( slice_window [u] got 0 wn ) w )
    } {}
    ^ ( slice_bytes_eq got w )
}

// The responses under `key` go (their files into `gone`), the descriptors
// under it get a new generation, the fills of it are marked dead. The count of
// request keys that had something stored. (With `prefix`, a walk through each
// tier.)
@ __ch_invalidate_in inout CZone z s key b prefix ( Vec String ) gone → i {
    : ( Vec String ) resp ( vec_new [String] )
    : ( Vec String ) desc ( vec_new [String] )
    ( __ch_under . z mem key prefix resp )
    ? prefix {
        ( lru_each [CEntry] . . z mem lru \ s k CEntry e → v {
            ? & == . e kind 1 ( _ch_key_under ( _ch_key_of k ) key T ) { ( vec_push [String] desc ( string_from k ) ) } {}
        } )
    } {
        : String dk ( string_from ( nurl_str_cat `d` key ) )
        ? ( lru_contains [CEntry] . . z mem lru ( string_data dk ) ) { ( vec_push [String] desc dk ) } {}
    }
    : ( Vec String ) dresp ( vec_new [String] )
    ( __ch_under . z disk key prefix dresp )
    // the request keys touched, each once (an LRU of them as a set)
    : i cand + + ( vec_len [String] resp ) ( vec_len [String] desc ) ( vec_len [String] dresp )
    : ( LruCache i ) keys ( lru_new [i] ? > cand 0 cand 1 )
    : ~ i j 0
    ~ < j ( vec_len [String] resp ) {
        : String rk ( vec_at [String] resp j )
        ( __ch_note_key keys ( string_data rk ) )
        ?? ( __ch_take . z mem ( string_data rk ) ) { T old → { = . z bytes - . z bytes . old size } F → {} }
        = j + j 1
    }
    = j 0
    ~ < j ( vec_len [String] dresp ) {
        : String rk ( vec_at [String] dresp j )
        ( __ch_note_key keys ( string_data rk ) )
        ?? ( __ch_take . z disk ( string_data rk ) ) {
            T old → {
                = . z dbytes - . z dbytes . old size
                ( vec_push [String] gone ( string_clone . old file ) )
            }
            F → {}
        }
        = j + j 1
    }
    = j 0
    ~ < j ( vec_len [String] desc ) {
        : String dk ( vec_at [String] desc j )
        ( __ch_note_key keys ( string_data dk ) )
        ?? ( lru_peek [CEntry] . . z mem lru ( string_data dk ) ) {
            T d → {
                : String v ( string_clone . d vary )
                : i g + . d gen 1
                ( __ch_put_desc z ( string_data dk ) v g )
            }
            F → {}
        }
        = j + j 1
    }
    // a fill of any of them still running stores nothing when it ends
    : i nb ( vec_len [CBusy] . z busy )
    = j 0
    ~ < j nb {
        : CBusy bm ( vec_at [CBusy] . z busy j )
        ? ( _ch_key_under ( _ch_key_of ( string_data . bm key ) ) key prefix ) {
            : b _s ( vec_set [CBusy] . z busy j @ CBusy { ( string_clone . bm key ) . bm at . bm token T } )
        } {}
        = j + j 1
    }
    ^ ( lru_len [i] keys )
}

// Every stored response of request key `key` goes, from both tiers (its
// files into `gone`); its descriptor stays.
@ __ch_drop_responses inout CZone z s key ( Vec String ) gone → v {
    : ( Vec String ) mk ( vec_new [String] )
    ( __ch_under . z mem key F mk )
    : ~ i j 0
    ~ < j ( vec_len [String] mk ) {
        ?? ( __ch_take . z mem ( string_data ( vec_at [String] mk j ) ) ) { T old → { = . z bytes - . z bytes . old size } F → {} }
        = j + j 1
    }
    : ( Vec String ) dk ( vec_new [String] )
    ( __ch_under . z disk key F dk )
    = j 0
    ~ < j ( vec_len [String] dk ) {
        ?? ( __ch_take . z disk ( string_data ( vec_at [String] dk j ) ) ) {
            T old → {
                = . z dbytes - . z dbytes . old size
                ( vec_push [String] gone ( string_clone . old file ) )
            }
            F → {}
        }
        = j + j 1
    }
}

@ __ch_note_key ( LruCache i ) keys s k → v {
    : String ks ( _ch_key_str k )
    : ?i _o ( lru_put [i] keys ( string_data ks ) 1 )
}

// ── the disk tier ─────────────────────────────────────────────────
//
// A response is a file in the zone's directory, named by the SHA-256 of
// its response key: a header line of numbers, then the request key, the
// Vary value, the validators, the stored head, the response key, and
// the body (served from it by sendfile). Written to a temporary name
// and renamed, so a file is whole or absent. At start the directory is
// read back into the index; a file that does not read is removed.

@ __ch_rcbits CacheCtl rc → i {
    ^ | | | | | | ? . rc no_cache 1 0 ? . rc must_revalidate 2 0 ? . rc proxy_revalidate 4 0 ? . rc public 8 0 ? . rc immutable 16 0 ? . rc private 32 0 ? . rc no_store 64 0
}

@ __ch_rc_of i bits i max_age i s_maxage i swr i sie → CacheCtl {
    : ~ CacheCtl rc ( cc_new )
    = . rc max_age max_age
    = . rc s_maxage s_maxage
    = . rc swr swr
    = . rc sie sie
    = . rc no_cache != 0 & bits 1
    = . rc must_revalidate != 0 & bits 2
    = . rc proxy_revalidate != 0 & bits 4
    = . rc public != 0 & bits 8
    = . rc immutable != 0 & bits 16
    = . rc private != 0 & bits 32
    = . rc no_store != 0 & bits 64
    = . rc smaxage_ok >= s_maxage 0
    = . rc present T
    ^ rc
}

@ __ch_num ( Vec u ) o i n → v {
    ( vec_push [u] o 32 )
    ( bytes_push_int o n )
}

// The file of entry `e`, written; its index entry (the body left in the
// file) into `out`. Nothing when the write fails.
@ __ch_disk_write Cache c ( Vec u ) key i gen String vary String rkey CEntry e ( Vec CEntry ) out ( Vec String ) tmps → v {
    : ( Vec u ) head ( arc_get [( Vec u )] . e head )
    : ( Vec u ) body ( arc_get [( Vec u )] . e body )
    : ( Vec u ) f ( vec_new [u] )
    ( bytes_extend_str f `NPC1` )
    ( __ch_num f ( vec_len [u] key ) )
    ( __ch_num f ( string_len vary ) )
    ( __ch_num f gen )
    ( __ch_num f . e status )
    ( __ch_num f . e req_time )
    ( __ch_num f . e resp_time )
    ( __ch_num f . e date )
    ( __ch_num f . e age_value )
    ( __ch_num f . e lifetime )
    ( __ch_num f ( __ch_rcbits . e rc ) )
    ( __ch_num f . . e rc max_age )
    ( __ch_num f . . e rc s_maxage )
    ( __ch_num f . . e rc swr )
    ( __ch_num f . . e rc sie )
    ( __ch_num f ( string_len . e etag ) )
    ( __ch_num f ( string_len . e lastmod ) )
    ( __ch_num f ( vec_len [u] head ) )
    ( __ch_num f ( vec_len [u] body ) )
    ( __ch_num f ( string_len rkey ) )
    ( vec_push [u] f 10 )
    ( bytes_extend_bytes f key )
    ( bytes_extend_str f ( string_data vary ) )
    ( bytes_extend_str f ( string_data . e etag ) )
    ( bytes_extend_str f ( string_data . e lastmod ) )
    ( bytes_extend_bytes f head )
    ( bytes_extend_str f ( string_data rkey ) )
    : i boff ( vec_len [u] f )
    ( bytes_extend_bytes f body )
    // (a name of its own for each file written: an older file of the same
    // key, deleted late, can never be this one)
    : String name ( __ch_file_of c rkey )
    : String tmp ( string_clone name )
    ( string_append tmp ( string_from `.tmp` ) )
    // (a write that fails may leave part of a file: it goes)
    ?? ( write_file_bytes ( string_data tmp ) f ) { T _ → {} F _ → { : !v IoErr _d0 ( file_delete ( string_data tmp ) ) ^ } }
    ( vec_push [String] tmps tmp )
    ( vec_push [CEntry] out @ CEntry {
        0 ( arc_clone [( Vec u )] . e head ) ( arc_new [( Vec u )] ( vec_new [u] ) ) . e status . e req_time . e resp_time . e date
        . e age_value . e lifetime . e rc ( string_clone . e etag ) ( string_clone . e lastmod ) ( vec_len [u] f ) ( string_new ) 0
        name boff ( vec_len [u] body )
    } )
}

@ __ch_file_of Cache c String rkey → String {
    : String name ( string_clone . c path )
    ( string_push_char name 47 )
    : String h ( sha256_hex ( string_data rkey ) )
    ( string_append name h )
    ( string_push_char name 45 )
    ( string_push_int name ( nurl_realtime_ns ) )
    ^ name
}

// Is `nm` a published file's name (64 hex digits, `-`, digits), or a
// temporary one of ours (the same and `.tmp`)? 0 neither, 1 published,
// 2 temporary.
@ __ch_name_kind ( Slice u ) nm → i {
    : i n ( slice_len [u] nm )
    ? < n 66 { ^ 0 } {}
    : ~ i k 0
    ~ < k 64 {
        : i c ( slice_byte nm k )
        ? ! | & >= c 48 <= c 57 & >= c 97 <= c 102 { ^ 0 } {}
        = k + k 1
    }
    ? != ( slice_byte nm 64 ) 45 { ^ 0 } {}
    : ~ i p 65
    ~ & < p n & >= ( slice_byte nm p ) 48 <= ( slice_byte nm p ) 57 { = p + p 1 }
    ? == p 65 { ^ 0 } {}
    ? == p n { ^ 1 } {}
    ? & == - n p 4 ( slice_bytes_eq ( slice_window [u] nm p 4 ) ( slice_of_str `.tmp` ) ) { ^ 2 } {}
    ^ 0
}

// An index entry into the disk tier, older ones dropped until it is
// within its budget (their files into `gone`; not the one just written,
// which a replaced entry of the same key shares).
@ __ch_disk_put inout CZone z String rkey sink CEntry de i dmax ( Vec String ) gone → v {
    : String keep ( string_clone . de file )
    : i sz . de size
    ?? ( __ch_put . z disk ( string_data rkey ) de ) {
        T old → {
            = . z dbytes - . z dbytes . old size
            ? == 0 ( nurl_str_eq ( string_data . old file ) ( string_data keep ) ) { ( vec_push [String] gone ( string_clone . old file ) ) } {}
        }
        F → {}
    }
    = . z dbytes + . z dbytes sz
    // (an entry the budget drops takes its file with it — the one just
    // written too, when it alone is over the budget)
    ~ > . z dbytes dmax {
        ?? ( __ch_take_oldest . z disk ) {
            T old → {
                = . z dbytes - . z dbytes . old size
                ( vec_push [String] gone ( string_clone . old file ) )
            }
            F → { break }
        }
    }
}

// The files removed; the count of those that would not go and are still
// there (an absent one is removed already).
@ __ch_delete_files ( Vec String ) gone → i {
    : i n ( vec_len [String] gone )
    : ~ i k 0
    : ~ i bad 0
    ~ < k n {
        : String f ( vec_at [String] gone k )
        ?? ( file_delete ( string_data f ) ) {
            T _ → {}
            F _ → { ?? ( pfile_open ( string_data f ) PFILE_READ ) { T _ → { = bad + bad 1 } F _ → {} } }
        }
        = k + k 1
    }
    ^ bad
}

// The directory read back: each file's index entry, and its key's
// descriptor (the newest generation found). A file that does not read
// as one of ours — a temporary one a crash left — is removed.
@ __ch_disk_load inout CZone z String path i dmax i max_mem → v {
    : ( Vec String ) names ?? ( dir_list ( string_data path ) ) { T x → x F _ → { ^ } }
    : ( Vec String ) gone ( vec_new [String] )
    : i n ( vec_len [String] names )
    : ~ i k 0
    ~ < k n {
        : String nm ( vec_at [String] names k )
        : String full ( string_clone path )
        ( string_push_char full 47 )
        ( string_append full nm )
        // only files of ours: a published one is read back (removed when
        // it does not read), a temporary one a crash left is removed, and
        // anything else in the directory is left alone
        : i kind ( __ch_name_kind ( slice_of_str ( string_data nm ) ) )
        ? == kind 2 { ( vec_push [String] gone ( string_clone full ) ) } {}
        ? & == kind 1 ! ( __ch_disk_load_one z full dmax gone ) { ( vec_push [String] gone ( string_clone full ) ) } {}
        = k + k 1
    }
    // the descriptors read back count against max_mem as any do
    ( __ch_trim z max_mem gone )
    : i _f ( __ch_delete_files gone )
}

// The numbers of a header line, from `p` on: up to `want` of them.
@ __ch_nums ( Slice u ) v i want ( Vec i ) out → i {
    ( vec_clear [i] out )
    : i n ( slice_len [u] v )
    : ~ i p 4
    ~ & < p n & != ( slice_byte v p ) 10 < ( vec_len [i] out ) want {
        ? != ( slice_byte v p ) 32 { ^ -1 } {}
        = p + p 1
        : ~ b neg F
        ? & < p n == ( slice_byte v p ) 45 { = neg T = p + p 1 } {}
        : ~ i x 0
        : i a p
        ~ & < p n & >= ( slice_byte v p ) 48 <= ( slice_byte v p ) 57 {
            ? < x 1000000000000000 { = x + * x 10 - ( slice_byte v p ) 48 } {}
            = p + p 1
        }
        ? == p a { ^ -1 } {}
        ( vec_push [i] out ? neg - 0 x x )
    }
    ? | >= p n != ( slice_byte v p ) 10 { ^ -1 } {}
    ^ + p 1
}

@ __ch_disk_load_one inout CZone z String full i dmax ( Vec String ) gone → b {
    : PFile f ?? ( pfile_open ( string_data full ) PFILE_READ ) { T x → x F _ → { ^ F } }
    : i fsize ?? ( pfile_size f ) { T x → x F _ → { ^ F } }
    : ( Vec u ) hv ?? ( pfile_read_vec_at f 0 ? < fsize 512 fsize 512 ) { T x → x F _ → { ^ F } }
    : ( Slice u ) hs ( slice_from_vec [u] hv )
    ? | < ( slice_len [u] hs ) 5 ! ( slice_bytes_eq ( slice_window [u] hs 0 4 ) ( slice_of_str `NPC1` ) ) { ^ F } {}
    : ( Vec i ) nv ( vec_new [i] )
    : i hl ( __ch_nums hs 19 nv )
    ? | < hl 0 != ( vec_len [i] nv ) 19 { ^ F } {}
    : i klen ( vec_at [i] nv 0 )
    : i vlen ( vec_at [i] nv 1 )
    : i elen ( vec_at [i] nv 14 )
    : i llen ( vec_at [i] nv 15 )
    : i hlen ( vec_at [i] nv 16 )
    : i blen ( vec_at [i] nv 17 )
    : i rlen ( vec_at [i] nv 18 )
    // every length a length, and all of them within the file, before a
    // byte of it is taken
    ? | | | | | | < klen 0 < vlen 0 < elen 0 < llen 0 < hlen 0 < blen 0 < rlen 0 { ^ F } {}
    : i mlen + + + + + klen vlen elen llen hlen rlen
    : i boff + hl mlen
    ? | > mlen fsize != + boff blen fsize { ^ F } {}
    : ( Vec u ) m ?? ( pfile_read_vec_at f hl mlen ) { T x → x F _ → { ^ F } }
    ? != ( vec_len [u] m ) mlen { ^ F } {}
    : ( Slice u ) ms ( slice_from_vec [u] m )
    : ( Vec u ) key ( slice_to_vec [u] ( slice_window [u] ms 0 klen ) )
    : String vary ( bytes_to_str ( slice_to_vec [u] ( slice_window [u] ms klen vlen ) ) )
    : String etag ( bytes_to_str ( slice_to_vec [u] ( slice_window [u] ms + klen vlen elen ) ) )
    : String lastmod ( bytes_to_str ( slice_to_vec [u] ( slice_window [u] ms + + klen vlen elen llen ) ) )
    : ( Vec u ) head ( slice_to_vec [u] ( slice_window [u] ms + + + klen vlen elen llen hlen ) )
    : String rkey ( bytes_to_str ( slice_to_vec [u] ( slice_window [u] ms + + + + klen vlen elen llen hlen rlen ) ) )
    : i gen ( vec_at [i] nv 2 )
    // (the flags and the four directives, slots 9–13 as __ch_disk_write puts them)
    : CacheCtl rc ( __ch_rc_of ( vec_at [i] nv 9 ) ( vec_at [i] nv 10 ) ( vec_at [i] nv 11 ) ( vec_at [i] nv 12 ) ( vec_at [i] nv 13 ) )
    : CEntry de @ CEntry {
        0 ( arc_new [( Vec u )] head ) ( arc_new [( Vec u )] ( vec_new [u] ) ) ( vec_at [i] nv 3 ) ( vec_at [i] nv 4 ) ( vec_at [i] nv 5 ) ( vec_at [i] nv 6 )
        ( vec_at [i] nv 7 ) ( vec_at [i] nv 8 ) rc etag lastmod fsize ( string_new ) 0 ( string_clone full ) boff blen
    }
    // of two files of one key (a crash between a replacement and the old
    // one's removal), the newer stands, whichever is read first
    : ~ i have_ns -1
    ?? ( lru_peek [CEntry] . . z disk lru ( string_data rkey ) ) { T o → { = have_ns ( __ch_file_ns . o file ) } F → {} }
    ? > have_ns ( __ch_file_ns full ) {
        ( vec_push [String] gone ( string_clone full ) )
        ^ T
    } {}
    ( __ch_disk_put z rkey de dmax gone )
    // the key's descriptor: the newest generation its files carry
    : String dk ( __ch_dkey key )
    : ~ i have -1
    ?? ( lru_get [CEntry] . . z mem lru ( string_data dk ) ) { T d → { = have . d gen } F → {} }
    ? > gen have {
        ( __ch_put_desc z ( string_data dk ) vary gen )
    } {}
    ^ T
}

// A stored response taken out of both tiers (its file removed): one a
// revalidation found no longer storable.
@ ch_drop Cache c String rkey String bkey i token → v {
    : ( Vec String ) gone ( vec_new [String] )
    ( locked_update [CZone] . c z \ inout CZone z → v {
        // (only by the fill that still owns the key: not a response a later
        // fill stored meanwhile)
        : i bi ( ch_busy_index z ( string_data bkey ) )
        ? ! & >= bi 0 & == . ( vec_at [CBusy] . z busy bi ) token token ! . ( vec_at [CBusy] . z busy bi ) dead { ^ } {}
        ?? ( __ch_take . z mem ( string_data rkey ) ) { T old → { = . z bytes - . z bytes . old size } F → {} }
        ?? ( __ch_take . z disk ( string_data rkey ) ) {
            T old → {
                = . z dbytes - . z dbytes . old size
                ( vec_push [String] gone ( string_clone . old file ) )
            }
            F → {}
        }
    } )
    ( __ch_delete_files gone )
}

// A key's descriptor into the LRU. It counts against the byte budget as
// a response does (its key, its Vary, and what an entry costs besides),
// so a stream of new keys is held to max_mem too, not only to the entry
// count. (The caller evicts, as for a response.)
@ __ch_put_desc inout CZone z s dk String vary i gen → v {
    : i sz + + ( nurl_str_len dk ) ( string_len vary ) 512
    : CEntry d @ CEntry {
        1 ( arc_new [( Vec u )] ( vec_new [u] ) ) ( arc_new [( Vec u )] ( vec_new [u] ) ) 0 0 0 0 -1 0 ( cc_new )
        ( string_new ) ( string_new ) sz vary gen ( string_new ) 0 0
    }
    ?? ( __ch_put . z mem dk d ) { T old → { = . z bytes - . z bytes . old size } F → {} }
    = . z bytes + . z bytes sz
}

// What the zone holds in memory: the entries of the memory tier, and what
// each tier has by request key.
@ _ch_bytes CZone z → i { ^ + . z bytes + ( vec_at [i] . . z mem held 0 ) ( vec_at [i] . . z disk held 0 ) }

// The zone back within its byte budget (the descriptors a purge puts in count
// too). The disk tier's request keys get half of it at most: the oldest
// responses go from the disk, their files into `gone`, until they fit.
@ __ch_trim inout CZone z i max ( Vec String ) gone → v {
    ~ > ( vec_at [i] . . z disk held 0 ) / max 2 {
        ?? ( __ch_take_oldest . z disk ) {
            T old → {
                = . z dbytes - . z dbytes . old size
                ( vec_push [String] gone ( string_clone . old file ) )
            }
            F → { break }
        }
    }
    ~ > ( _ch_bytes z ) max {
        ?? ( __ch_take_oldest . z mem ) {
            T old → { = . z bytes - . z bytes . old size }
            F → { break }
        }
    }
}

// The time a disk tier file's name carries (`<sha256>-<ns>`), -1 when
// it has none: of two files of one key, the larger is the newer.
@ __ch_file_ns String full → i {
    : ( Slice u ) f ( slice_of_str ( string_data full ) )
    : i n ( slice_len [u] f )
    : ~ i p n
    ~ & > p 0 & >= ( slice_byte f - p 1 ) 48 <= ( slice_byte f - p 1 ) 57 { = p - p 1 }
    ? | == p n | == p 0 != ( slice_byte f - p 1 ) 45 { ^ -1 } {}
    : ~ i x 0
    : ~ i q p
    ~ < q n {
        ? < x 100000000000000000 { = x + * x 10 - ( slice_byte f q ) 48 } {}
        = q + q 1
    }
    ^ x
}

// Can this process make and remove an entry in `path`? A probe that
// touches nothing that is there: a directory of a name of its own,
// which mkdir makes only when nothing has that name (no file truncated,
// no link followed), removed again.
@ __ch_can_write String path → b {
    : String probe ( string_clone path )
    ( string_append probe ( string_from `/.nproxy-probe-` ) )
    ( string_push_int probe ( nurl_realtime_ns ) )
    ?? ( dir_create ( string_data probe ) ) { T _ → {} F _ → { ^ F } }
    ?? ( dir_remove ( string_data probe ) ) { T _ → { ^ T } F _ → { ^ F } }
}
