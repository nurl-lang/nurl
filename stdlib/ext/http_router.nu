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
$ `stdlib/core/slice.nu`
$ `stdlib/ext/http_request.nu`
$ `stdlib/ext/http_response.nu`
$ `stdlib/ext/http_watch.nu`
$ `stdlib/core/rcbox.nu`
$ `stdlib/std/arc.nu`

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
    i fixed  // so many bytes at its start are in every path it matches
    ( @ HttpResponse HttpRequest Params ) handler
}

: Route { ( Shared RouteImpl ) ctl }

// A route's block (in an rcbox) owns its method, pattern and the handler
// closure registered via router_any (a stored closure is a clone —
// docs/MEMORY.md §7.4); the last owner of the Route releases them.
@ Route_share Route h → Route { ^ @ Route { ( shared_clone [RouteImpl] . h ctl ) } }

// SAFETY: a route stays as router_any made it: dispatch reads its method and its
// pattern and runs its handler, on several threads at once, for which
// __route_shareable asks that what the handler captured be Sync. Not derived: all three
// lie behind an address.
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

// Refuses, as the program is compiled, a handler that holds or changes what the
// threads running it may not share: an Arc takes none. The handler goes into its
// route as it is.
@ __route_shareable ( @ HttpResponse HttpRequest Params ) handler → v {
    : ( Arc ( @ HttpResponse HttpRequest Params ) ) _asked ( arc_new [( @ HttpResponse HttpRequest Params )] handler )
}

// Register a (method, pattern, handler) tuple. Both `method` and
// `pattern` are copied into freshly-owned Strings and the closure is
// copied (a stored closure is a clone). All three live inside the route's
// rcbox; the `Route` handle stored in the vec is a single pointer.
@ router_any Router r s method s pattern ( @ HttpResponse HttpRequest Params ) handler → v {
    ( __route_shareable handler )
    : Route route @ Route { ( shared_new [RouteImpl] @ RouteImpl { ( string_from method ) ( string_from pattern ) ( __fixed_len ( slice_of_str pattern ) ) handler } ) }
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
@ __match_pattern ( Slice u ) pattern ( Slice u ) path Params params → b {
    : i pn ( slice_len [u] pattern )
    : i sn ( slice_len [u] path )
    : ~ i pi 0
    : ~ i si 0
    ~ < pi pn {
        : i p_end ( __segment_end pattern pi )
        // The first byte of a pattern's segment says its kind.
        : i first ? < pi p_end ( slice_byte pattern pi ) 0
        // The rest of the path. It MUST be the pattern's last segment:
        // nothing after it could be reached.
        ? == first 42 {
            ( __capture params pattern + pi 1 p_end path si sn )
            ^ T
        } {}
        : i s_end ( __segment_end path si )
        ? == first 58 {
            // (No capture is empty: ":id" does not match in a "//".)
            ? <= s_end si { ^ F } {}
            ( __capture params pattern + pi 1 p_end path si s_end )
        } {
            ? != - p_end pi - s_end si { ^ F } {}
            ? ! ( slice_bytes_eq ( slice_window [u] pattern pi - p_end pi ) ( slice_window [u] path si - s_end si ) ) { ^ F } {}
        }
        // Both go on behind a '/', or both end here.
        ? != < p_end pn < s_end sn { ^ F } {}
        ? == p_end pn { ^ T } {}
        = pi + p_end 1
        = si + s_end 1
    }
    ^ == si sn
}

// Where the segment starting at `from` ends: at a '/', or with the text.
@ __segment_end ( Slice u ) text i from → i {
    : i n ( slice_len [u] text )
    : ~ i k from
    ~ && < k n != ( slice_byte text k ) 47 { = k + k 1 }
    ^ k
}

@ __capture Params params ( Slice u ) pattern i name_from i name_to ( Slice u ) path i from i to → v {
    : String name ( string_with_cap - name_to name_from )
    ( string_push_window name pattern name_from - name_to name_from )
    : String value ( string_with_cap - to from )
    ( string_push_window value path from - to from )
    ( vec_push [QueryPair] . params entries @ QueryPair { name value } )
}

// How many bytes of a pattern are the same in every path it matches: those
// before its first segment that is a capture or a wildcard.
@ __fixed_len ( Slice u ) pattern → i {
    : i n ( slice_len [u] pattern )
    : ~ i k 0
    ~ < k n {
        : i c ( slice_byte pattern k )
        ? | == c 58 == c 42 { ^ k } {}
        = k ( __segment_end pattern k )
        ? < k n { = k + k 1 } {}
    }
    ^ n
}

// Does `path` begin as every path of this route does? Most routes of a
// large router are passed over by this alone.
@ __may_match * RouteImpl impl ( Slice u ) path → b {
    : i n . impl fixed
    ? > n ( slice_len [u] path ) { ^ F } {}
    ^ ( slice_bytes_eq ( slice_window [u] ( string_bytes . impl pattern ) 0 n ) ( slice_window [u] path 0 n ) )
}

// ── Dispatch ──────────────────────────────────────────────────────────
//
// The routes in the order they were registered. One whose fixed start is
// not the path's, or with another method, is passed over; for the rest the
// pattern is matched, into a Params of its own. The first match wins;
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
    : ( Slice u ) path ( string_bytes . req path )

    // OPTIONS — RFC 7231 §4.3.7. Don't dispatch to any handler; the
    // router knows which methods exist for `req_path` and answers
    // directly with a 204 + `Allow:` header. This matches what
    // FastAPI / Express / most modern HTTP frameworks do out of the
    // box for CORS preflight and probe traffic.
    ? != 0 ( nurl_str_eq req_method `OPTIONS` ) {
        ^ ( __router_options r path )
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
        ? && ( __may_match impl path )
        || || != 0 ( nurl_str_eq rmethod req_method )
        != 0 ( nurl_str_eq rmethod `*` )
        && is_head != 0 ( nurl_str_eq rmethod `GET` ) {
            : Params params ( params_new )
            ? ( __match_pattern ( string_bytes . impl pattern ) path params ) {
                ( http_routed ( string_data . impl pattern ) )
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
@ __router_options Router r ( Slice u ) path → HttpResponse {
    : i n ( vec_len [Route] . r routes )
    : *Route data ( vec_data [Route] . r routes )
    : ( Vec String ) methods ( vec_new [String] )
    : ~ b have_get F
    : ~ b matched F

    : ~ i k 0
    ~ < k n {
        : Route route . data k
        : *RouteImpl impl ( shared_ptr [RouteImpl] . route ctl )
        : ( Slice u ) pattern ( string_bytes . impl pattern )
        // Skip root-level catch-alls ("/*path", "/*anything") — they
        // match every URL by design and would otherwise advertise GET
        // for paths that have no real handler. They still serve as
        // 404-fallbacks during regular GET dispatch above.
        : b is_root_catchall & == ( slice_byte pattern 0 ) 47 == ( slice_byte pattern 1 ) 42
        : Params params ( params_new )
        ? && && ! is_root_catchall ( __may_match impl path ) ( __match_pattern pattern path params ) {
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
