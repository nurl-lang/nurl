// stdlib/ext/http_router.nu — method + path routing with named
// captures and tail wildcards. Sits on top of
// `stdlib/ext/http_request.nu` (HttpRequest + QueryPair) and
// `stdlib/ext/http_response.nu` (HttpResponse). Pure NURL.
//
// Pattern syntax (Express/Sinatra-style):
//
//   "/users"            literal exact match (segment count must equal)
//   "/users/:id"        named capture; matches one path segment (no '/')
//   "/static/*path"     tail wildcard; captures the rest of the path
//                       INCLUDING any embedded slashes. Must be the
//                       last pattern segment.
//   "/"                 matches "/" only
//
// Method matching is upper-case literal ("GET", "POST", ...) or "*"
// for any. Trailing slashes are STRICT — "/foo" does not match "/foo/".
// Routes are scanned in registration order; the first match wins.
//
// API (this revision):
//
//   ( router_new )                                       → Router
//   ( router_free Router r )                             → v   early release (optional)
//
//   ( router_get    Router r s pattern handler )         → v
//   ( router_post   Router r s pattern handler )         → v
//   ( router_put    Router r s pattern handler )         → v
//   ( router_patch  Router r s pattern handler )         → v
//   ( router_delete Router r s pattern handler )         → v
//   ( router_any    Router r s method s pattern handler ) → v
//                                                          ("*" = any method)
//
//   ( router_handle Router r HttpRequest req )           → HttpResponse
//   ( router_count  Router r )                           → i
//
//   ( params_new )                                       → Params
//   ( params_free Params p )                             → v   early release (optional)
//   ( params_get  Params p s key )                       → ? String
//   ( params_count Params p )                            → i
//
//   ( with_log_requests  ( @ HttpResponse HttpRequest ) inner )
//                                                        → ( @ HttpResponse HttpRequest )
//   ( with_cors_default  ( @ HttpResponse HttpRequest ) inner )
//                                                        → ( @ HttpResponse HttpRequest )
//
// Memory model:
//
//   * `router_*` registrators COPY both `method` and `pattern` raw `s`
//     into freshly-owned Strings inside the Route. The closure handle
//     is captured by value (fn-ptr + env-ptr — bitwise copy). Caller
//     keeps ownership of the raw `s` literals.
//   * `router_handle` BORROWS the request and returns an OWNED
//     HttpResponse. The handler closure receives BORROWED HttpRequest
//     and BORROWED Params (the router frees Params after the handler
//     returns).
//   * `params_get` returns an owned String in the Some arm (the caller's,
//     dropped at scope exit; mirrors `header_get`).
//   * `with_*` combinators capture the inner closure by value and return
//     a fresh closure handle. The caller owns the resulting closure
//     identically to a hand-written one — no extra cleanup.
//
// Notes on formerly-inherited language gaps (both fixed 2026-05-14 by
// the multi-field payload boxing fix; `compiler/tests/
// vec_get_multifield.nu` pins both — including the exact String,
// String, closure shape Route had then):
//
//   * Multi-field structs ride `! T E` Ok arms fine now.
//     `router_handle` still returns HttpResponse directly, but because
//     it can't fail (it always either dispatches or 404s), not because
//     the encoding couldn't carry it.
//   * `vec_get [Route]` is compiler-correct now (and Route is a
//     single-field handle these days anyway). Iteration keeps
//     `vec_data + *Route` direct-pointer access for the zero-copy
//     borrow, mirroring the convention from `http_request.nu`'s
//     `header_get`.
//   * Route-level middleware (per-route filter chain) is not here; a
//     `( Vec ( @ … ) )` of middleware closures would hold one (closure
//     types are type arguments since 0.74.0). The handler-level
//     `with_*` combinators are the v1 substitute — caller composes
//     middleware around the handler closure they pass to the server.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/ext/http_request.nu`
$ `stdlib/ext/http_response.nu`
$ `stdlib/ext/http_telemetry.nu`
$ `stdlib/core/rcbox.nu`

// ── Params (path captures) ────────────────────────────────────────────
//
// Backed by a `Vec[QueryPair]` (re-using the struct from
// http_request.nu) — same key/value shape, same case-sensitive lookup
// semantics. Path captures are typically short lists (< 5 entries on
// any reasonable URL pattern), so a linear scan in `params_get` is
// fine.

: Params {
    ( Vec QueryPair ) entries
}

// From the per-thread stash (core/vec.nu, "Recycling") when the router
// has parked one there: dispatch makes a Params per matching attempt and
// recycles it once the handler has returned.
@ params_new → Params {
    ^ @ Params { ( vec_unstash [QueryPair] ( __params_kind ) 0 ) }
}

@ __params_kind → i { ^ 3 }

// The router's end of a Params: the captures are dropped and the empty
// Vec parks for the next params_new on this thread.
@ __params_recycle sink Params p → v {
    ( vec_stash [QueryPair] ( __params_kind ) . p entries 1024 )
}

@ params_free sink Params p → v {}

@ params_count Params p → i {
    ^ ( vec_len [QueryPair] . p entries )
}

// Case-SENSITIVE lookup. Path-capture names come from the route author,
// not the client, so canonical casing is up to them — case-sensitivity
// matches NURL's everyday `vec_*` / `map_*` semantics.
@ params_get Params p s key → ?String {
    : i n ( vec_len [QueryPair] . p entries )
    : *QueryPair data ( vec_data [QueryPair] . p entries )
    : ~ i k 0
    ~ < k n {
        : QueryPair entry . data k
        ? != 0 ( nurl_str_eq ( string_data . entry key ) key ) {
            : String copy ( string_from ( string_data . entry value ) )
            ^ @ ?String { T copy }
        } {}
        = k + k 1
    }
    ^ @ ?String { F }
}

// ── Route ─────────────────────────────────────────────────────────────
//
// Storage strategy: routes are heap-allocated `RouteImpl` blocks wrapped
// in single-pointer `Route { s ctl }` handles. The handle layout (one
// `i8*` field, 8 bytes) means `Vec[Route]` is a vec of 8-byte slots,
// matching how `Regex`, `Channel`, and `McpClient` already work.
//
// Earlier revisions of this comment blamed an apparent "multi-field-Vec
// stride" issue under pthread/-O2 for symptoms that turned out to be a
// `server_run_pool` heap overrun (`nurl_poke` was called with a byte
// offset instead of a slot index, scribbling past the worker-handles
// buffer; routes happened to share an arena page and got corrupted).
// Fixed 2026-05-26 — Vec[Route] itself was always sound, the
// boxed-handle pattern just dodges a separate class of issues for
// multi-field collection elements.

: RouteImpl {
    String method
    String pattern
    ( @ HttpResponse HttpRequest Params ) handler
}

: Route { ( Shared RouteImpl ) ctl }

// A route's block (in an rcbox) owns its method, pattern and the handler
// closure registered via router_any (a stored closure is a clone —
// docs/MEMORY.md §7.4); the last owner of the Route releases them.
@ Route_share Route h → Route { ^ @ Route { ( shared_clone [RouteImpl] . h ctl ) } }

// Its copies are reached by every worker that dispatches a request. That
// is an assertion, not a proof (stdlib/core/marker.nu). What backs it: a
// route is never changed after router_any builds it — dispatch only reads
// its method, its pattern and its handler.
% Sync Route {}

@ Route_drop sink Route h → v {}

// ── Router ────────────────────────────────────────────────────────────

: Router {
    ( Vec Route ) routes
}

@ router_new → Router {
    ^ @ Router { ( vec_new [Route] ) }
}

// Let go of `r` now rather than at the end of its owner's scope.
@ router_free sink Router r → v {}

@ router_count Router r → i {
    ^ ( vec_len [Route] . r routes )
}

// Register a (method, pattern, handler) tuple. Both `method` and
// `pattern` are copied into freshly-owned Strings and the closure is
// copied (a stored closure is a clone). All three live inside the route's
// rcbox; the `Route` handle stored in the vec is a single pointer.
@ router_any Router r s method s pattern ( @ HttpResponse HttpRequest Params ) handler → v {
    : Route route @ Route { ( shared_new [RouteImpl] @ RouteImpl { ( string_from method ) ( string_from pattern ) handler } ) }
    ( vec_push [Route] . r routes route )
}

@ router_get Router r s pattern ( @ HttpResponse HttpRequest Params ) handler → v {
    ( router_any r `GET` pattern handler )
}

@ router_post Router r s pattern ( @ HttpResponse HttpRequest Params ) handler → v {
    ( router_any r `POST` pattern handler )
}

@ router_put Router r s pattern ( @ HttpResponse HttpRequest Params ) handler → v {
    ( router_any r `PUT` pattern handler )
}

@ router_patch Router r s pattern ( @ HttpResponse HttpRequest Params ) handler → v {
    ( router_any r `PATCH` pattern handler )
}

@ router_delete Router r s pattern ( @ HttpResponse HttpRequest Params ) handler → v {
    ( router_any r `DELETE` pattern handler )
}

// ── Pattern matcher ───────────────────────────────────────────────────
//
// Walks `pattern` and `path` in parallel, segment by segment. A segment
// is delimited by '/' (byte 47) or end-of-string. Three pattern-segment
// kinds:
//
//   ":name"   named capture — pushes ( name, path_segment ) onto params
//   "*name"   tail wildcard — pushes ( name, rest_of_path ) and ends
//   literal   byte-exact compare against the path segment
//
// Returns T on full match (and `params` is populated), F otherwise. On
// a F return, `params` may have been partially populated: each route
// tries with a fresh Params (dropped at the end of its attempt).
@ __match_pattern s pattern s path Params params → b {
    : i pn ( nurl_str_len pattern )
    : i sn ( nurl_str_len path )
    : ~ i pi 0
    : ~ i si 0
    : ~ b ok T
    : ~ b done F

    ~ & ok ! done {
        ? >= pi pn {
            = done T
        } {
            // Pattern-segment bounds: pi → p_end (not inclusive of '/').
            : ~ i p_end pi
            ~ & < p_end pn != ( nurl_str_at pattern pn p_end ) 47 {
                = p_end + p_end 1
            }
            // First byte of pattern segment classifies its kind.
            : i first ? < pi p_end ( nurl_str_at pattern pn pi ) 0

            ? == first 42 {
                // Wildcard tail: pattern[pi+1..p_end] is the capture name,
                // path[si..sn] is the value. Wildcard MUST be the final
                // pattern segment — anything after it would be unreachable.
                : String name ( __subraw_to_string pattern + pi 1 p_end )
                : String value ( __subraw_to_string path si sn )
                : QueryPair qp @ QueryPair { name value }
                ( vec_push [QueryPair] . params entries qp )
                = pi pn
                = si sn
                = done T
            } {
                // Path-segment bounds: si → s_end.
                : ~ i s_end si
                ~ & < s_end sn != ( nurl_str_at path sn s_end ) 47 {
                    = s_end + s_end 1
                }

                ? == first 58 {
                    // Named capture. The path segment must be non-empty (we
                    // refuse to match :id against a "//" gap).
                    ? <= s_end si {
                        = ok F
                    } {
                        : String name ( __subraw_to_string pattern + pi 1 p_end )
                        : String value ( __subraw_to_string path si s_end )
                        : QueryPair qp @ QueryPair { name value }
                        ( vec_push [QueryPair] . params entries qp )
                        = pi p_end
                        = si s_end
                    }
                } {
                    // Literal. Lengths must match, then bytewise compare.
                    : i p_len - p_end pi
                    : i s_len - s_end si
                    ? != p_len s_len {
                        = ok F
                    } {
                        : ~ i k 0
                        ~ & ok < k p_len {
                            ? != ( nurl_str_at pattern pn + pi k ) ( nurl_str_at path sn + si k ) {
                                = ok F
                            } {}
                            = k + k 1
                        }
                        ? ok {
                            = pi p_end
                            = si s_end
                        } {}
                    }
                }

                // After consuming a segment, advance over the joining '/' if
                // present in BOTH strings, or fail if one has '/' and the
                // other doesn't (mismatched segment counts).
                ? ok {
                    : b p_has_slash & < pi pn == ( nurl_str_at pattern pn pi ) 47
                    : b s_has_slash & < si sn == ( nurl_str_at path sn si ) 47
                    ? p_has_slash {
                        ? s_has_slash {
                            = pi + pi 1
                            = si + si 1
                        } {
                            = ok F
                        }
                    } {
                        ? s_has_slash {
                            = ok F
                        } {}
                    }
                } {}
            }
        }
    }

    // Pattern fully consumed but path has trailing bytes → strict-trailing
    // mismatch.
    ? & ok < si sn { = ok F } {}

    ^ ok
}

// Internal helper: copy bytes `raw[from..to)` into a fresh owned String.
// Used by the pattern matcher to extract capture names + values. Empty
// or inverted ranges yield an empty String.
@ __subraw_to_string s raw i from i to → String {
    : i n ( nurl_str_len raw )
    : i len - to from
    ? <= len 0 { ^ ( string_new ) } {}
    : String out ( string_with_cap len )
    : ~ i k from
    ~ < k to {
        ( string_push_char out ( nurl_str_at raw n k ) )
        = k + k 1
    }
    ^ out
}

// ── Dispatch ──────────────────────────────────────────────────────────
//
// Linear scan over the registered routes. Method match comes first
// (cheap nurl_str_eq), then pattern match (allocates per-attempt
// Params; freed on miss before continuing). The first match wins;
// the matched handler runs, the response propagates out, Params is
// freed.
//
// Falls back to a stock 404 response if no route matched. For a
// custom 404 (or 405-Method-Not-Allowed differentiation), wrap
// `router_handle` in a server-level handler closure that inspects
// `! response_text 404` and substitutes its own.

@ router_handle Router r HttpRequest req → HttpResponse {
    : i n ( vec_len [Route] . r routes )
    : *Route data ( vec_data [Route] . r routes )
    : s req_method ( string_data . req method )
    : s req_path ( string_data . req path )

    // OPTIONS — RFC 7231 §4.3.7. Don't dispatch to any handler; the
    // router knows which methods exist for `req_path` and answers
    // directly with a 204 + `Allow:` header. This matches what
    // FastAPI / Express / most modern HTTP frameworks do out of the
    // box for CORS preflight and probe traffic.
    ? != 0 ( nurl_str_eq req_method `OPTIONS` ) {
        ^ ( __router_options r req_path )
    } {}

    // HEAD — per RFC 7231 §4.3.2, "the server MUST NOT send a message
    // body in the response" but otherwise treats it like GET. We let
    // the handler registered for GET produce a full response, then
    // pin the original Content-Length on the headers and clear the
    // body Vec — wire serialisation emits headers without payload.
    : b is_head != 0 ( nurl_str_eq req_method `HEAD` )

    : ~ i k 0
    ~ < k n {
        : Route route . data k
        : *RouteImpl impl ( shared_ptr [RouteImpl] . route ctl )
        : s rmethod ( string_data . impl method )
        : b method_ok
        | | != 0 ( nurl_str_eq rmethod `*` )
        != 0 ( nurl_str_eq rmethod req_method )
        & is_head != 0 ( nurl_str_eq rmethod `GET` )
        ? method_ok {
            : Params params ( params_new )
            : s pattern ( string_data . impl pattern )
            ? ( __match_pattern pattern req_path params ) {
                ( _http_route_of req . impl pattern )
                : ( @ HttpResponse HttpRequest Params ) f . impl handler
                : HttpResponse resp ( f req params )
                ( __params_recycle params )
                ? is_head { ( __strip_body_for_head resp ) } {}
                ^ resp
            } {
                ( __params_recycle params )
            }
        } {}
        = k + k 1
    }

    ^ ( response_text 404 `not found\n` )
}

// HEAD post-processing: pin Content-Length to the would-have-been body
// length, then empty the body Vec. Wire-level Content-Length stays
// honest so probes can see resource size without a download.
@ __strip_body_for_head HttpResponse resp → v {
    : i body_len ( vec_len [u] . resp body )
    : String cl ( string_new )
    ( string_push_int cl body_len )
    ( response_set_header resp `Content-Length` ( string_data cl ) )
    ( vec_clear [u] . resp body )
}

// OPTIONS — collect distinct methods registered against patterns
// matching `path`, add HEAD if GET is among them, always include
// OPTIONS itself; return 204 No Content with `Allow:` header.
@ __router_options Router r s path → HttpResponse {
    : i n ( vec_len [Route] . r routes )
    : *Route data ( vec_data [Route] . r routes )
    : ( Vec String ) methods ( vec_new [String] )
    : ~ b have_get F
    : ~ b matched F

    : ~ i k 0
    ~ < k n {
        : Route route . data k
        : *RouteImpl impl ( shared_ptr [RouteImpl] . route ctl )
        : s pattern ( string_data . impl pattern )
        // Skip root-level catch-alls ("/*path", "/*anything") — they
        // match every URL by design and would otherwise advertise GET
        // for paths that have no real handler. They still serve as
        // 404-fallbacks during regular GET dispatch above.
        : i plen ( nurl_str_len pattern )
        : ~ b is_root_catchall F
        ? & >= plen 2 & == ( nurl_str_at pattern plen 0 ) 47 == ( nurl_str_at pattern plen 1 ) 42 {
            = is_root_catchall T
        } {}
        : Params params ( params_new )
        ? & ! is_root_catchall ( __match_pattern pattern path params ) {
            = matched T
            : s rmethod ( string_data . impl method )
            // Dedup.
            : ~ b seen F
            : ~ i j 0
            ~ < j ( vec_len [String] methods ) {
                ?? ( vec_get [String] methods j ) {
                    T m → { ? ( nurl_str_eq ( string_data m ) rmethod ) { = seen T } {} }
                    F _ → {}
                }
                = j + j 1
            }
            ? ! seen {
                ( vec_push [String] methods ( string_from rmethod ) )
                ? ( nurl_str_eq rmethod `GET` ) { = have_get T } {}
            } {}
        } {}
        = k + k 1
    }

    // No pattern matched → standard 404 (preserves the same response
    // contract callers wrap around router_handle).
    ? ! matched {
        ^ ( response_text 404 `not found\n` )
    } {}

    // Build Allow header from collected methods + HEAD (when GET
    // exists) + OPTIONS (always).
    : String allow ( string_new )
    : i mn ( vec_len [String] methods )
    : ~ i k2 0
    ~ < k2 mn {
        ?? ( vec_get [String] methods k2 ) {
            T m → {
                ? > k2 0 { ( string_push_str allow `, ` ) } {}
                ( string_push_str allow ( string_data m ) )
            }
            F _ → {}
        }
        = k2 + k2 1
    }
    ? have_get { ( string_push_str allow `, HEAD` ) } {}
    ? > mn 0 { ( string_push_str allow `, OPTIONS` ) } { ( string_push_str allow `OPTIONS` ) }

    : HttpResponse rs ( response_status_only 204 )
    ( response_set_header rs `Allow` ( string_data allow ) )
    ^ rs
}

// ── Middleware combinators ────────────────────────────────────────────
//
// Each `with_*` takes the inner handler closure and returns a NEW
// closure that wraps it. They compose left-to-right: the OUTERMOST
// `with_*` runs first.
//
// Example composition (logging outside CORS outside dispatch):
//
//   : ( @ HttpResponse HttpRequest ) base
//     \ HttpRequest req → HttpResponse { ^ ( router_handle myrouter req ) }
//   : ( @ HttpResponse HttpRequest ) wrapped
//     ( with_log_requests ( with_cors_default base ) )
//   : HttpServer srv ( server_new listener wrapped )
//
// MEMORY: the returned closure captures `inner` BY VALUE — the
// caller's copy is still valid, but calling `inner` directly while
// the wrapper is also live is fine (closures don't have exclusive
// ownership of their captures).

// Logging middleware. Writes "[req] METHOD path" to stderr before
// delegating, and "[req] METHOD path → STATUS" after. No log-level
// gate (callers can swap in a custom logger by wrapping
// `with_log_requests` themselves).
//
// `nurl_str_int` allocates, and auto-drop only tracks resources it saw
// bound (spec §8.1) — an owned temporary handed straight to a call is
// never collected. So the status rendering goes through a `: s`
// binding: inline, a server leaks it once per request, forever, which
// is exactly the kind of leak nobody notices until an uptime graph
// bends.
@ with_log_requests
( @ HttpResponse HttpRequest ) inner
→ ( @ HttpResponse HttpRequest ) {
    ^ \ HttpRequest req → HttpResponse {
        ( nurl_eprint `[req] ` )
        ( nurl_eprint ( string_data . req method ) )
        ( nurl_eprint ` ` )
        ( nurl_eprint ( string_data . req path ) )
        ( nurl_eprint `\n` )
        : HttpResponse resp ( inner req )
        ( nurl_eprint `[req] ` )
        ( nurl_eprint ( string_data . req method ) )
        ( nurl_eprint ` ` )
        ( nurl_eprint ( string_data . req path ) )
        ( nurl_eprint ` → ` )
        : s st ( nurl_str_int . resp status )
        ( nurl_eprint st )
        ( nurl_eprint `\n` )
        ^ resp
    }
}

// Permissive CORS middleware. Adds `Access-Control-Allow-Origin: *`
// and `Access-Control-Allow-Headers: Content-Type, Authorization` to
// every response, and short-circuits OPTIONS preflight requests with a
// 204. Suitable for development; production deployments should pin a
// specific origin.
@ with_cors_default
( @ HttpResponse HttpRequest ) inner
→ ( @ HttpResponse HttpRequest ) {
    ^ \ HttpRequest req → HttpResponse {
        : s rm ( string_data . req method )
        ? != 0 ( nurl_str_eq rm `OPTIONS` ) {
            : HttpResponse pre ( response_status_only 204 )
            ( response_set_header pre `Access-Control-Allow-Origin` `*` )
            ( response_set_header pre `Access-Control-Allow-Methods` `GET, POST, PUT, PATCH, DELETE, OPTIONS` )
            ( response_set_header pre `Access-Control-Allow-Headers` `Content-Type, Authorization` )
            ( response_set_header pre `Access-Control-Max-Age` `86400` )
            ^ pre
        } {}
        : HttpResponse resp ( inner req )
        ( response_set_header resp `Access-Control-Allow-Origin` `*` )
        ( response_set_header resp `Access-Control-Allow-Headers` `Content-Type, Authorization` )
        ^ resp
    }
}
