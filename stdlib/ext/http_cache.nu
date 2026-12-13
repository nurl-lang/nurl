// stdlib/ext/http_cache.nu — HTTP caching (RFC 9111), the decisions.
//
// A shared cache's half of RFC 9111: which responses may be stored, how
// long one stays fresh, how old a stored one is, whether one may answer
// a request as it is, after a revalidation, or stale; and the cache key
// with its Vary part. It is pure (field values in, verdicts and bytes
// out), so the same code serves nproxy, which reads a head's fields as
// views in place, and a server or client with owned header Strings. The
// store (memory and disk tiers, request coalescing) is the caller's.
//
//   ( cc_new )                                → CacheCtl   nothing seen
//   ( cc_parse c v )                          → v
//       Cache-Control (§5.2): adds one field line's directives to `c`.
//       Call it once per line; the first occurrence of a directive wins
//       (§4.2.1). An invalid max-age / s-maxage reads as 0, a stale
//       response; an unknown directive is ignored (§5.2.3).
//   ( cache_storable get status req rc has_expires auth cookie vary_star ) → b
//       §3: may a shared cache store this response? (§3.5 for a request
//       with Authorization; a response carrying Set-Cookie, or Vary: *,
//       is not stored.)
//   ( cache_lifetime rc status date expires last_modified heur_max ) → i
//       §4.2.1, §4.2.2: the freshness lifetime in seconds. Dates are Unix
//       seconds; -1 is absent, and `expires` -2 an invalid Expires.
//   ( cache_age date age_value request_time response_time now ) → i
//       §4.2.3: the current age in seconds.
//   ( cache_decide req rc lifetime age pragma_no_cache ) → i
//       §4, §4.2.4, RFC 5861: what a stored response may do for this
//       request: hc_fresh (answer with it), hc_stale (answer with it,
//       stale, as the request allowed), hc_swr (answer with it stale and
//       revalidate it in the background), hc_validate (ask the origin
//       first, conditionally).
//   ( cache_stale_if_error req rc staleness ) → b
//       RFC 5861 §4: may a stale response answer when the origin failed?
//   ( cache_key_base out tls host target )    → v   the primary key
//   ( cache_vary_star v )                     → b   `Vary: *`
//   ( cache_vary_names v out )                → v   the field names of a Vary value
//   ( cache_key_field out name value )        → v   one Vary field into the key
//   ( cache_status_hit out name ttl )         → v   RFC 9211 Cache-Status
//   ( cache_status_fwd out name fwd stored collapsed ) → v
//
// Shared-cache rules throughout: `private` responses are not stored,
// s-maxage is honoured and implies proxy-revalidate (§5.2.2.10).

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/time.nu`

// The directives of one Cache-Control field, request or response. A
// number is -1 when absent; max-stale with no value is hc_forever.
: CacheCtl {
    i max_age
    i s_maxage
    i max_stale
    i min_fresh
    i swr
    i sie
    b no_store
    b no_cache
    b private
    b public
    b must_revalidate
    b proxy_revalidate
    b immutable
    b only_if_cached
    b present  // a Cache-Control field was there (even an empty one)
    i seen  // the value directives met so far, one bit each (__hc_bit_*): the first occurrence stands, valid or not
    b smaxage_ok  // s-maxage was a valid delta-seconds (an invalid one is a 0 lifetime, and no permission)
}

// the verdicts of cache_decide
@ hc_fresh → i { ^ 0 }

@ hc_stale → i { ^ 1 }

@ hc_swr → i { ^ 2 }

@ hc_validate → i { ^ 3 }

// a delta-seconds too large to hold (§1.2.2): 2^31
@ hc_forever → i { ^ 2147483648 }

@ cc_new → CacheCtl {
    ^ @ CacheCtl { -1 -1 -1 -1 -1 -1 F F F F F F F F F 0 F }
}

@ __hc_ows i c → b { ^ | == c 32 == c 9 }

@ __hc_digit i c → b { ^ & >= c 48 <= c 57 }

@ __hc_lower i c → i { ^ ? & >= c 65 <= c 90 + c 32 c }

// tchar (RFC 9110 §5.6.2)
@ __hc_digit_or_alpha_ok i c → b {
    ? | ( __hc_digit c ) & >= ( __hc_lower c ) 97 <= ( __hc_lower c ) 122 { ^ T } {}
    // ! # $ % & ' * + - . ^ _ ` | ~
    ^ | | | | | | | | | | | | | | == c 33 == c 35 == c 36 == c 37 == c 38 == c 39 == c 42 == c 43 == c 45 == c 46 == c 94 == c 95 == c 96 == c 124 == c 126
}

// Is v[a..e) the directive name `lit` (lower case), in any case?
@ __hc_is ( Slice u ) v i a i e s lit → b {
    : ( Slice u ) l ( slice_of_str lit )
    : i n ( slice_len [u] l )
    ? != - e a n { ^ F } {}
    : ~ i k 0
    ~ < k n {
        ? != ( __hc_lower ( slice_byte v + a k ) ) ( slice_byte l k ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

// delta-seconds in v[a..e): -1 when it is not all digits (or empty),
// saturated at hc_forever. `quoted`: the content of a quoted-string,
// whose quoted-pairs (`\x`) stand for the byte after the backslash.
@ __hc_delta ( Slice u ) v i a i e b quoted → i {
    ? <= e a { ^ -1 } {}
    : ~ i x 0
    : ~ i p a
    ~ < p e {
        : ~ i c ( slice_byte v p )
        ? & & quoted == c 92 < + p 1 e {
            = p + p 1
            = c ( slice_byte v p )
        } {}
        ? ! ( __hc_digit c ) { ^ -1 } {}
        ? < x ( hc_forever ) { = x + * x 10 - c 48 } {}
        = p + p 1
    }
    ^ ? > x ( hc_forever ) ( hc_forever ) x
}

// A value directive's number: `bad` when it has no value, a value that
// is not delta-seconds, or anything after it before the next comma (0
// for max-age / s-maxage: stale, §4.2.1; -1 for the others: ignored).
@ __hc_val ( Slice u ) v i a i e b has b quoted b junk i bad → i {
    ? | ! has junk { ^ bad } {}
    : i d ( __hc_delta v a e quoted )
    ^ ? < d 0 bad d
}

@ __hc_bit_max_age → i { ^ 1 }

@ __hc_bit_s_maxage → i { ^ 2 }

@ __hc_bit_max_stale → i { ^ 4 }

@ __hc_bit_min_fresh → i { ^ 8 }

@ __hc_bit_swr → i { ^ 16 }

@ __hc_bit_sie → i { ^ 32 }

// Is this the directive's first occurrence? (It is marked seen.)
@ __hc_first inout CacheCtl c i bit → b {
    ? != 0 & . c seen bit { ^ F } {}
    = . c seen | . c seen bit
    ^ T
}

@ cc_parse inout CacheCtl c ( Slice u ) v → v {
    : i n ( slice_len [u] v )
    // the field is there, directives or not (Pragma is read only
    // without one, §5.4)
    = . c present T
    : ~ i p 0
    ~ < p n {
        // separators: commas and whitespace
        ~ & < p n | ( __hc_ows ( slice_byte v p ) ) == ( slice_byte v p ) 44 { = p + p 1 }
        ? >= p n { break } {}
        : i na p
        ~ & < p n ( __hc_digit_or_alpha_ok ( slice_byte v p ) ) { = p + p 1 }
        : i ne p
        ~ & < p n ( __hc_ows ( slice_byte v p ) ) { = p + p 1 }
        : ~ b has F
        : ~ b quoted F
        : ~ b open F
        : ~ i va p
        : ~ i ve p
        ? & < p n == ( slice_byte v p ) 61 {
            = has T
            = p + p 1
            ~ & < p n ( __hc_ows ( slice_byte v p ) ) { = p + p 1 }
            ? & < p n == ( slice_byte v p ) 34 {
                // a quoted-string: its content, quoted-pairs decoded where
                // it is read (__hc_delta)
                = quoted T
                = p + p 1
                = va p
                ~ & < p n != ( slice_byte v p ) 34 {
                    ? & == ( slice_byte v p ) 92 < + p 1 n { = p + p 2 } { = p + p 1 }
                }
                = ve ? > p n n p
                // (no closing quote: not a value, `max-age="60` is invalid)
                ? < p n { = p + p 1 } { = open T }
            } {
                = va p
                ~ & < p n ( __hc_digit_or_alpha_ok ( slice_byte v p ) ) { = p + p 1 }
                = ve p
            }
        } {}
        // anything else up to the next comma is not part of a directive:
        // a value followed by it (`max-age=60/x`) is not a valid one
        ~ & < p n ( __hc_ows ( slice_byte v p ) ) { = p + p 1 }
        : b junk | open & < p n != ( slice_byte v p ) 44
        ~ & < p n != ( slice_byte v p ) 44 { = p + p 1 }
        ? == ne na { continue } {}
        ? ( __hc_is v na ne `max-age` ) {
            ? ( __hc_first c ( __hc_bit_max_age ) ) { = . c max_age ( __hc_val v va ve has quoted junk 0 ) } {}
            continue
        } {}
        ? ( __hc_is v na ne `s-maxage` ) {
            ? ( __hc_first c ( __hc_bit_s_maxage ) ) {
                = . c s_maxage ( __hc_val v va ve has quoted junk -1 )
                = . c smaxage_ok >= . c s_maxage 0
                // (invalid: a stale response, §4.2.1 — but no permission)
                ? ! . c smaxage_ok { = . c s_maxage 0 } {}
            } {}
            continue
        } {}
        ? ( __hc_is v na ne `max-stale` ) {
            // with no value: any staleness (§5.2.1.2)
            ? ( __hc_first c ( __hc_bit_max_stale ) ) { = . c max_stale ? | has junk ( __hc_val v va ve has quoted junk -1 ) ( hc_forever ) } {}
            continue
        } {}
        ? ( __hc_is v na ne `min-fresh` ) {
            ? ( __hc_first c ( __hc_bit_min_fresh ) ) { = . c min_fresh ( __hc_val v va ve has quoted junk -1 ) } {}
            continue
        } {}
        ? ( __hc_is v na ne `stale-while-revalidate` ) {
            ? ( __hc_first c ( __hc_bit_swr ) ) { = . c swr ( __hc_val v va ve has quoted junk -1 ) } {}
            continue
        } {}
        ? ( __hc_is v na ne `stale-if-error` ) {
            ? ( __hc_first c ( __hc_bit_sie ) ) { = . c sie ( __hc_val v va ve has quoted junk -1 ) } {}
            continue
        } {}
        // (a qualified no-cache or private, `no-cache="Set-Cookie"`, is
        // taken as the unqualified one: §5.2.2.4, §5.2.2.7 allow it)
        ? ( __hc_is v na ne `no-store` ) { = . c no_store T continue } {}
        ? ( __hc_is v na ne `no-cache` ) { = . c no_cache T continue } {}
        ? ( __hc_is v na ne `private` ) { = . c private T continue } {}
        // (a permission is granted only by the directive as it is written:
        // `public/x` or `public=1` grants nothing; the restricting ones
        // count however they are written)
        ? ( __hc_is v na ne `public` ) {
            ? ! | junk has { = . c public T } {}
            continue
        } {}
        ? ( __hc_is v na ne `must-revalidate` ) { = . c must_revalidate T continue } {}
        ? ( __hc_is v na ne `proxy-revalidate` ) { = . c proxy_revalidate T continue } {}
        ? ( __hc_is v na ne `immutable` ) { = . c immutable T continue } {}
        ? ( __hc_is v na ne `only-if-cached` ) { = . c only_if_cached T continue } {}
    }
}

// §4.2.2: the status codes a cache may give a heuristic lifetime.
@ cache_heuristic_status i status → b {
    ^ | | | | | | | | | | | == status 200 == status 203 == status 204 == status 206 == status 300 == status 301 == status 308 == status 404 == status 405 == status 410 == status 414 == status 501
}

// §3. `get`: the request's method is GET (HEAD is answered from a GET's
// entry, never stored itself). `has_expires`: the response carries an
// Expires field (valid or not). `auth`: the request carries
// Authorization. `cookie`: the response sets one. `vary_star`: Vary: *.
@ cache_storable b get i status CacheCtl req CacheCtl rc b has_expires b auth b cookie b vary_star → b {
    ? ! get { ^ F } {}
    // a final response this cache understands; a partial one (206) and a
    // 304 are not stored as such
    ? | | < status 200 > status 599 | == status 206 == status 304 { ^ F } {}
    ? | | . req no_store . rc no_store . rc private { ^ F } {}
    ? | cookie vary_star { ^ F } {}
    // §3.5: a request with Authorization only where the response says so
    ? & auth ! | | . rc must_revalidate . rc public . rc smaxage_ok { ^ F } {}
    : b explicit | | | has_expires >= . rc max_age 0 >= . rc s_maxage 0 . rc public
    ^ | explicit ( cache_heuristic_status status )
}

// §4.2.1 (explicit) and §4.2.2 (heuristic: a tenth of the time since
// Last-Modified, at most `heur_max`). `date`: the response's Date, or
// the time it was received when it has none.
@ cache_lifetime CacheCtl rc i status i date i expires i last_modified i heur_max → i {
    ? >= . rc s_maxage 0 { ^ . rc s_maxage } {}
    ? >= . rc max_age 0 { ^ . rc max_age } {}
    ? == expires -2 { ^ 0 } {}
    ? >= expires 0 { ^ ? > expires date - expires date 0 } {}
    ? & >= last_modified 0 | . rc public ( cache_heuristic_status status ) {
        ? >= last_modified date { ^ 0 } {}
        : i h / - date last_modified 10
        ^ ? > h heur_max heur_max h
    } {}
    ^ 0
}

// §4.2.3. `date`: the response's Date (-1: none); `age_value`: its Age
// field (-1: none); `request_time` / `response_time`: when the request
// that brought it was sent and the response received; `now`. Seconds.
@ cache_age i date i age_value i request_time i response_time i now → i {
    : i apparent ? & >= date 0 > response_time date - response_time date 0
    : i delay ? > response_time request_time - response_time request_time 0
    : i corrected + ? > age_value 0 age_value 0 delay
    : i initial ? > apparent corrected apparent corrected
    : i resident ? > now response_time - now response_time 0
    ^ + initial resident
}

// must-revalidate, proxy-revalidate, and s-maxage (§5.2.2.10) forbid a
// stale answer without a revalidation, whatever the request allows.
@ __hc_strict CacheCtl rc → b {
    ^ | | . rc must_revalidate . rc proxy_revalidate >= . rc s_maxage 0
}

// §4. `pragma_no_cache`: the request has `Pragma: no-cache` (read only
// when it has no Cache-Control, §5.4).
@ cache_decide CacheCtl req CacheCtl rc i lifetime i age b pragma_no_cache → i {
    ? | | . rc no_cache . req no_cache & pragma_no_cache ! . req present { ^ ( hc_validate ) } {}
    // (request max-age=0 always asks the origin: ages are whole seconds,
    // so an entry of age "0" may be most of a second old; a reload)
    ? & >= . req max_age 0 | > age . req max_age == . req max_age 0 { ^ ( hc_validate ) } {}
    ? & >= . req min_fresh 0 < - lifetime age . req min_fresh { ^ ( hc_validate ) } {}
    ? > lifetime age { ^ ( hc_fresh ) } {}
    ? ( __hc_strict rc ) { ^ ( hc_validate ) } {}
    : i stale - age lifetime
    ? & >= . req max_stale 0 <= stale . req max_stale { ^ ( hc_stale ) } {}
    ? & >= . rc swr 0 <= stale . rc swr { ^ ( hc_swr ) } {}
    ^ ( hc_validate )
}

// RFC 5861 §4, either side's stale-if-error.
@ cache_stale_if_error CacheCtl req CacheCtl rc i staleness → b {
    // (and response no-cache: no reuse without a successful validation)
    ? | ( __hc_strict rc ) . rc no_cache { ^ F } {}
    ? & >= . rc sie 0 <= staleness . rc sie { ^ T } {}
    ^ & >= . req sie 0 <= staleness . req sie
}

// ── keys ───────────────────────────────────────────────────────────

// scheme, host (lower case) and target: `https://example.com/a?b`.
@ cache_key_base ( Vec u ) out b tls ( Slice u ) host ( Slice u ) target → v {
    ( bytes_extend_str out ? tls `https://` `http://` )
    : i n ( slice_len [u] host )
    : ~ i k 0
    ~ < k n { ( vec_push [u] out # u ( __hc_lower ( slice_byte host k ) ) ) = k + k 1 }
    ( bytes_extend_slice out target )
}

// Is a member of the Vary list `*` (the whole member: `a*b` is a
// field name)?
@ cache_vary_star ( Slice u ) v → b {
    : i n ( slice_len [u] v )
    : ~ i p 0
    ~ < p n {
        ~ & < p n | ( __hc_ows ( slice_byte v p ) ) == ( slice_byte v p ) 44 { = p + p 1 }
        : i a p
        ~ & < p n != ( slice_byte v p ) 44 { = p + p 1 }
        : ~ i e p
        ~ & > e a ( __hc_ows ( slice_byte v - e 1 ) ) { = e - e 1 }
        ? & == - e a 1 == ( slice_byte v a ) 42 { ^ T } {}
    }
    ^ F
}

// The field names of a Vary value, as (start, length) pairs into it.
@ cache_vary_names ( Slice u ) v ( Vec i ) out → v {
    ( vec_clear [i] out )
    : i n ( slice_len [u] v )
    : ~ i p 0
    ~ < p n {
        ~ & < p n | ( __hc_ows ( slice_byte v p ) ) == ( slice_byte v p ) 44 { = p + p 1 }
        : i a p
        ~ & < p n ( __hc_digit_or_alpha_ok ( slice_byte v p ) ) { = p + p 1 }
        ? > p a { ( vec_push [i] out a ) ( vec_push [i] out - p a ) } {}
        ~ & < p n != ( slice_byte v p ) 44 { = p + p 1 }
    }
}

// One Vary field into the key: `\n` name (lower case) `:` its value,
// the whitespace around it trimmed and the rest as it is (a quoted
// string's spaces are part of its value). `value` may be several field
// lines joined by the caller with ", ".
@ cache_key_field ( Vec u ) out ( Slice u ) name ( Slice u ) value → v {
    ( vec_push [u] out # u 10 )
    : i nn ( slice_len [u] name )
    : ~ i k 0
    ~ < k nn { ( vec_push [u] out # u ( __hc_lower ( slice_byte name k ) ) ) = k + k 1 }
    ( vec_push [u] out # u 58 )
    : ~ i a 0
    : ~ i e ( slice_len [u] value )
    ~ & < a e ( __hc_ows ( slice_byte value a ) ) { = a + a 1 }
    ~ & > e a ( __hc_ows ( slice_byte value - e 1 ) ) { = e - e 1 }
    ( bytes_extend_slice out ( slice_window [u] value a - e a ) )
}

// ── Cache-Status (RFC 9211) ────────────────────────────────────────

// `name; hit; ttl=N`
@ cache_status_hit ( Vec u ) out s name i ttl → v {
    ( bytes_extend_str out name )
    ( bytes_extend_str out `; hit; ttl=` )
    ( bytes_push_int out ttl )
}

// `name; fwd=<fwd>[; stored][; collapsed]` — fwd is one of RFC 9211
// §2.2's: uri-miss, vary-miss, miss, request, stale, partial, bypass.
@ cache_status_fwd ( Vec u ) out s name s fwd b stored b collapsed → v {
    ( bytes_extend_str out name )
    ( bytes_extend_str out `; fwd=` )
    ( bytes_extend_str out fwd )
    ? stored { ( bytes_extend_str out `; stored` ) } {}
    ? collapsed { ( bytes_extend_str out `; collapsed` ) } {}
}

// An HTTP-date in v (Expires, Date, Last-Modified) as Unix seconds; -2
// when it does not parse (an invalid Expires means "already expired",
// §5.3).
@ cache_date ( Slice u ) v → i {
    ? == 0 ( slice_len [u] v ) { ^ -2 } {}
    : ( Vec u ) b ( slice_to_vec [u] v )
    : String t ( bytes_to_str b )
    ?? ( http_date_parse ( string_data t ) ) {
        T x → { ^ x }
        F _ → { ^ -2 }
    }
}
