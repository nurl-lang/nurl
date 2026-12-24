// stdlib/ext/cookies.nu — an HTTP client cookie jar (RFC 6265).
//
// The server side of the stack writes Set-Cookie (ext/http_auth.nu); the
// client had no way to round-trip a session short of hand-building
// `Cookie:` headers. This is the missing half: feed each Set-Cookie
// response header to the jar, then ask the jar for the `Cookie:` value
// to send on the next request. Pure string in / string out — decoupled
// from the HTTP client types, so it is fully offline-testable and works
// with HTTP/1.1, h2, or anything else that hands you header strings.
//
//   ( cookie_jar_new )                                   → CookieJar
//   ( cookie_jar_set    CookieJar j s setcookie s host s path i now ) → b
//        Parse + store one Set-Cookie value. Defaults Domain/Path from
//        the request host/path; Max-Age (relative to `now`) wins over
//        Expires; a cookie that resolves as already-expired DELETES any
//        stored match. Returns F on a malformed header (nothing stored).
//   ( cookie_jar_header CookieJar j s host s path b secure i now ) → String
//        The `Cookie:` header value for a request — matching cookies
//        (domain + path + Secure + unexpired), longest path first,
//        "a=1; b=2" — or "" when none apply. Caller owns the String.
//   ( cookie_jar_count  CookieJar j )                    → i
//   ( cookie_jar_free   CookieJar j )                    → v   early release (optional)
//
// `now` is unix seconds (e.g. from time_now → unix); pass it explicitly
// so expiry is deterministic and testable. Session cookies (no Expires
// / Max-Age) live as long as the jar. Domain matching follows RFC
// 6265 §5.1.3 (host-only vs subdomain) and path matching §5.1.4.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/time.nu`

// expires: -1 = session (no expiry). host_only T = exact-host only
// (no Domain attribute was sent). Strings are owned by the jar.
: Cookie { String name String value String domain String path i expires b host_only b secure }

// The cookies in the order a request sends them: the longer path first, and of
// two paths of one length the cookie that was there first (RFC 6265 §5.4).
: CookieJar { ( Vec Cookie ) cookies }

@ cookie_jar_new → CookieJar {
    ^ @ CookieJar { ( vec_new [Cookie] ) }
}

@ cookie_jar_count CookieJar j → i { ^ ( vec_len [Cookie] . j cookies ) }

// Let go of `j` now rather than at the end of its owner's scope.
@ cookie_jar_free sink CookieJar j → v {}

// ── small string helpers ─────────────────────────────────────────────

// Compare a String against a raw `s` literal (string_eq is String×String;
// attribute keys are matched against bare literals).
@ __keyeq String k s lit → b { ^ == ( strcmp ( string_data k ) lit ) 0 }

// substring before / after the first occurrence of `ch` (a 1-char
// needle). When `ch` is absent: before = whole, after = "".
@ __cut_before String s s ch → String {
    ^ ?? ( string_index_of s ch ) {
        T i → ( string_substr s 0 i )
        F _ → { : String out ( string_with_cap + ( string_len s ) 1 ) ( string_push_str out ( string_data s ) ) out }
    }
}

@ __cut_after String s s ch → String {
    ^ ?? ( string_index_of s ch ) {
        T i → ( string_substr s + i 1 - ( string_len s ) + i 1 )
        F _ → ( string_with_cap 1 )
    }
}

// default-path (RFC 6265 §5.1.4): up to and excluding the last '/';
// "/" when the path is empty, relative, or has a single leading slash.
@ __default_path s reqpath → String {
    : String p ( string_with_cap 8 )
    : i n ( nurl_str_len reqpath )
    ? | == n 0 != ( nurl_str_at reqpath n 0 ) 47 {  // empty or not absolute
        ( string_push_char p 47 )
        ^ p
    } {}
    : ~ i last 0
    : ~ i k 0
    ~ < k n { ? == ( nurl_str_at reqpath n k ) 47 { = last k } {} = k + k 1 }
    ? == last 0 { ( string_push_char p 47 ) } {
        : ~ i j 0
        ~ < j last { ( string_push_char p ( nurl_str_at reqpath n j ) ) = j + j 1 }
    }
    ^ p
}

// ── matching (RFC 6265 §5.1.3 / §5.1.4) ──────────────────────────────

@ __lower_at ( Slice u ) t i k → i {
    : i c ( slice_byte t k )
    ^ ? & >= c 65 <= c 90 + c 32 c
}

@ __domain_match ( Slice u ) host ( Slice u ) domain b host_only → b {
    : i dn ( slice_len [u] domain )
    : i before - ( slice_len [u] host ) dn
    ? < before 0 { ^ F } {}
    // a subdomain: the host ends with the domain, behind a '.'
    ? > before 0 { ? | host_only != ( slice_byte host - before 1 ) 46 { ^ F } {} } {}
    : ~ i k 0
    ~ < k dn {
        ? != ( __lower_at host + before k ) ( __lower_at domain k ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

@ __path_match ( Slice u ) reqpath ( Slice u ) cookiepath → b {
    : i rn ( slice_len [u] reqpath )
    : i cn ( slice_len [u] cookiepath )
    ? | > cn rn ! ( slice_bytes_eq ( slice_prefix [u] reqpath ? > cn rn rn cn ) cookiepath ) { ^ F } {}
    ? | == cn rn == cn 0 { ^ == cn rn } {}
    // a prefix: it ends in '/', or the request goes on with one
    ^ | == ( slice_byte cookiepath - cn 1 ) 47 == ( slice_byte reqpath cn ) 47
}

// ── parse one Set-Cookie value ───────────────────────────────────────

// Returns a freshly-owned Cookie (None on a malformed pair). `now` is
// used to resolve Max-Age to an absolute expiry.
@ cookie_parse s setcookie s host s path i now → ?Cookie {
    : String sc ( string_with_cap + ( nurl_str_len setcookie ) 1 )
    ( string_push_str sc setcookie )
    : ( Vec String ) parts ( string_split sc `;` )
    ? == ( vec_len [String] parts ) 0 { ^ @ ?Cookie { F } } {}

    // first part: name=value
    : ~ String nm ( string_with_cap 4 )
    : ~ String val ( string_with_cap 4 )
    ?? ( vec_get [String] parts 0 ) {
        T p0 → {
            : String t ( string_trim p0 )
            : String nraw ( __cut_before t `=` )
            = nm ( string_trim nraw )
            : String vraw ( __cut_after t `=` )
            = val ( string_trim vraw )
        }
        F _ → {}
    }
    ? == ( string_len nm ) 0 {
        ^ @ ?Cookie { F }
    } {}

    // defaults
    : String hl0 ( string_with_cap 8 ) ( string_push_str hl0 host )
    : ~ String dom ( string_to_lower hl0 )
    : ~ String cpath ( __default_path path )
    : ~ i expires -1
    : ~ b host_only T
    : ~ b secure F
    : ~ i seen_maxage 0

    : ~ i pi 1
    ~ < pi ( vec_len [String] parts ) {
        ?? ( vec_get [String] parts pi ) {
            T pp → {
                : String seg ( string_trim pp )
                : String kraw ( __cut_before seg `=` )
                : String ktrim ( string_trim kraw )
                : String key ( string_to_lower ktrim )
                : String vraw ( __cut_after seg `=` )
                : String aval ( string_trim vraw )

                ? ( __keyeq key `domain` ) {
                    // strip a leading '.', lowercase
                    : i dn0 ( string_len aval )
                    : String stripped ? & > dn0 0 == ( string_get aval 0 ) 46 ( string_substr aval 1 - dn0 1 ) ( __cut_before aval `;` )
                    : String low ( string_to_lower stripped )
                    ? > ( string_len low ) 0 {
                        = dom low = host_only F
                    } {}
                } {
                    ? ( __keyeq key `path` ) {
                        ? & > ( string_len aval ) 0 == ( string_get aval 0 ) 47 {
                            = cpath ( string_with_cap + ( string_len aval ) 1 )
                            ( string_push_str cpath ( string_data aval ) )
                        } {}
                    } {
                        ? ( __keyeq key `max-age` ) {
                            = seen_maxage 1
                            = expires + now ( nurl_str_to_int ( string_data aval ) )
                        } {
                            ? ( __keyeq key `expires` ) {
                                ? == seen_maxage 0 {
                                    ?? ( http_date_parse ( string_data aval ) ) { T t → { = expires t } F _ → {} }
                                } {}
                            } {
                                ? ( __keyeq key `secure` ) { = secure T } {}
                            } } } }

            }
            F _ → {}
        }
        = pi + pi 1
    }

    : Cookie c @ Cookie { nm val dom cpath expires host_only secure }
    ^ @ ?Cookie { T c }
}

// ── jar mutation + query ─────────────────────────────────────────────

// Where the cookie of the same (name, domain, path) as `c` stands (RFC 6265
// identity: the jar holds at most one), or -1.
@ __jar_find CookieJar j Cookie c → i {
    : ~ i k 0
    ~ < k ( vec_len [Cookie] . j cookies ) {
        : Cookie e ( vec_at [Cookie] . j cookies k )
        ? & & ( string_eq . e name . c name ) ( string_eq . e domain . c domain ) ( string_eq . e path . c path ) { ^ k } {}
        = k + k 1
    }
    ^ -1
}

// Where a new cookie goes whose path has `len` bytes: after every one with a
// path as long or longer.
@ __jar_place CookieJar j i len → i {
    : ~ i lo 0
    : ~ i hi ( vec_len [Cookie] . j cookies )
    ~ < lo hi {
        : i mid / + lo hi 2
        ? < ( string_len . ( vec_at [Cookie] . j cookies mid ) path ) len { = hi mid } { = lo + mid 1 }
    }
    ^ lo
}

@ __cookie_dead Cookie c i now → b { ^ & != . c expires -1 <= . c expires now }

@ cookie_jar_set CookieJar j s setcookie s host s path i now → b {
    ^ ?? ( cookie_parse setcookie host path now ) {
        F _ → F
        T c → {
            : ~ i at ( __jar_find j c )
            : b dies ( __cookie_dead c now )
            // (one that has expired is no longer in the jar, §5.3, and leaves
            // nothing to the cookie that follows it)
            ? && >= at 0 || dies ( __cookie_dead ( vec_at [Cookie] . j cookies at ) now ) {
                : ?Cookie _gone ( vec_remove [Cookie] . j cookies at )
                = at -1
            } {}
            ? dies {} {
                // (a cookie given again keeps its place: its creation time is
                // the old one's, §5.3)
                ? >= at 0 { ( vec_put [Cookie] . j cookies at c ) } { : b _in ( vec_insert [Cookie] . j cookies ( __jar_place j ( string_len . c path ) ) c ) }
            }
            T
        }
    }
}

@ cookie_jar_header CookieJar j s host s path b secure i now → String {
    : ( Slice u ) h ( slice_of_str host )
    : ( Slice u ) p ( slice_of_str path )
    : String out ( string_with_cap 64 )
    : ~ i k 0
    ~ < k ( vec_len [Cookie] . j cookies ) {
        : Cookie c ( vec_at [Cookie] . j cookies k )
        : b dead | ( __cookie_dead c now ) & . c secure ! secure
        ? & & ! dead ( __domain_match h ( string_bytes . c domain ) . c host_only ) ( __path_match p ( string_bytes . c path ) ) {
            ? > ( string_len out ) 0 { ( string_push_str out `; ` ) } {}
            ( string_append out . c name )
            ( string_push_char out 61 )  // '='
            ( string_append out . c value )
        } {}
        = k + k 1
    }
    ^ out
}
