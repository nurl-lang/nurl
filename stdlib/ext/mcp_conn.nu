// stdlib/ext/mcp_conn.nu — an MCP client of one server, whichever way
// it is reached, given as `.mcp.json` (Claude Code, ncode, nurllama's
// config) writes one:
//
//   { "command": "npx", "args": ["-y", "…"], "env": { "KEY": "value" } }
//       a program started here, spoken to over its stdin and stdout
//       (mcp_stdio.nu); `env` is added to its environment
//   { "url": "https://…/mcp", "headers": { "Authorization": "Bearer …" } }
//       a server at that address: the Streamable HTTP transport — the
//       Mcp-Session-Id the server gives at initialize sent with every
//       request after it, with the protocol version it agreed to, and a
//       reply read as JSON or as an event stream (text/event-stream: the
//       first event that is the request's response), MCP_CONN_BODY_MAX
//       bytes of it buffered at most. A redirect is not followed (the
//       headers may carry a token). A header's name is a token and its
//       value holds no line break or control byte (no value can add a
//       header of its own). A plain http:// URL to a machine other than
//       this one (localhost, 127.x.x.x, [::1]) is refused when the entry
//       carries a credential in a form recognised here: an Authorization,
//       Proxy-Authorization or Cookie header, a header whose name holds
//       token, secret, password, api-key or apikey, or a user or password
//       in the URL. A credential in the query string (?token=…) or under
//       a header name not on that list is NOT recognised, and goes as it
//       is given.
//
// A host that starts the servers its user names (ncode, nurllama) opens
// each with mcp_conn_open, lists its tools and calls them; the session
// state an HTTP server needs is the client's, so a call is one function
// whatever the transport. mcp_client.nu stays the stateless one-request
// HTTP client; this one is the session.
//
//   ( mcp_entry_check Json ent )             → String  why `ent` is no server ("" it is one)
//   ( mcp_entry_line Json ent )              → String  "command arg …", or the URL (a short form)
//   ( mcp_entry_text Json ent s indent )     → String  what it runs, exactly: the command, each
//                                            argument and environment value quoted, or the
//                                            URL and its headers' names (for an approval);
//                                            a control byte, a C1 control or a bidi override
//                                            anywhere in it is shown escaped (\u001b), never sent
//                                            to the terminal as it is
//   ( mcp_conn_open Json ent s client s ver inout String warn ) → !McpConn String
//                                            started and initialized, or why not
//                                            (`warn`: what of the entry was not used)
//   ( mcp_conn_tools McpConn c )             → !( Vec Json ) McpConnErr  its tools/list, every page
//   ( mcp_conn_call McpConn c s tool Json args ) → !Json McpConnErr  the call's result object
//   ( mcp_conn_err_expired McpConnErr e )    → b  the session ended: open it again, send again
//   ( mcp_conn_err_unknown McpConnErr e )    → b  it may have been done: never sent again
//   ( mcp_conn_alive McpConn c )             → b  (a program that exited is not: asked of the
//                                            system, not only what the last read found)
//   ( mcp_conn_share McpConn c )             → McpConn  the same server
//   ( mcp_conn_none )                        → McpConn  a client of no server (a placeholder)
//   ( mcp_result_text Json result )          → McpText  its text, and whether it failed
//
// Errors are messages for the user ("cannot reach it: …", "the server
// answered HTTP 401 (does it want a token in "headers"?)"), as a host
// shows them beside the server; a request's error also says what the
// host may do (McpConnKind). Only an ended session is safe to send
// again: the MCP spec (2025-06-18, Streamable HTTP, Session Management)
// has a server answer a request to a session it ended with 404 and not
// take it, and has the client start a new session with a new
// InitializeRequest. A program that exited or did not answer, or a
// connection that broke, may have done what it was asked: that request
// is never sent again (the host starts a program again for the next
// one). `env` is applied through env(1), so on Windows a server with one
// starts without it and `warn` says so.
//
// Tested by compiler/tests/mcp_conn.nu (a program and an HTTP server
// with a session id and event-stream replies).

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/process.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/time.nu`
$ `stdlib/ext/http.nu`
$ `stdlib/ext/json.nu`
$ `stdlib/ext/mcp_stdio.nu`

// The bytes of an HTTP answer held at once: its JSON body, or an event
// stream's unfinished line and event. A server that sends more is cut off.
@ mcp_conn_body_max → i { ^ 16777216 }

: McpConnHttp {
    String url
    String hdrs  // the entry's headers, as a header blob
    String sid  // the Mcp-Session-Id the server gave ("": none)
    String proto  // the protocol version it agreed to ("": not yet)
    Atomic seq  // the next request id: one sequence for every copy of the connection
}

: McpConn {
    b web
    ( Vec McpStdioClient ) io  // a program's client (none for a URL)
    McpConnHttp http
}

: McpText {
    String text
    b err
}

// How a request failed, as the host is to act on it:
//   McpConnFailed   refused (an error answer, an HTTP 4xx), or it never
//                   reached the server (no connection): nothing was done
//   McpConnExpired  the server ended the session (HTTP 404 to the
//                   Mcp-Session-Id sent): the request was not taken; open
//                   the server again (a new session) and send it again
//   McpConnUnknown  it may have been done: the program exited or did not
//                   answer, the connection broke, the answer could not be
//                   read — not to be sent again
: | McpConnKind { McpConnFailed McpConnExpired McpConnUnknown }

: McpConnErr {
    McpConnKind kind
    String msg
}

@ __mc_err McpConnKind k String msg → McpConnErr { ^ @ McpConnErr { k msg } }

@ mcp_conn_err_expired McpConnErr e → b {
    ^ ?? . e kind {
        McpConnFailed → F
        McpConnExpired → T
        McpConnUnknown → F
    }
}

@ mcp_conn_err_unknown McpConnErr e → b {
    ^ ?? . e kind {
        McpConnFailed → F
        McpConnExpired → F
        McpConnUnknown → T
    }
}

@ __mc_windows → b { ^ == ( posix_const `O_NONBLOCK` ) -1 }

@ __mc_str Json ent s key → s {
    ?? ( json_obj_get ent key ) { T v → { ? ( json_is_str v ) { ^ ( json_str_data v ) } {} } F → {} }
    ^ ``
}

// Every member of `ent`'s `key` (when there is one) a string: the
// object's values, or the array's items.
@ __mc_all_str Json ent s key b obj → b {
    ?? ( json_obj_get ent key ) {
        T v → {
            ? obj {
                ? ( json_is_obj v ) {} { ^ F }
                : ( Vec String ) ks ( json_obj_keys v )
                : ~ i k 0
                ~ < k ( vec_len [String] ks ) {
                    ?? ( json_obj_get v ( string_data ( vec_at [String] ks k ) ) ) { T x → { ? ( json_is_str x ) {} { ^ F } } F → {} }
                    = k + k 1
                }
            } {
                ? ( json_is_arr v ) {} { ^ F }
                : ~ i k 0
                ~ < k ( json_arr_len v ) {
                    ?? ( json_arr_get v k ) { T x → { ? ( json_is_str x ) {} { ^ F } } F → {} }
                    = k + k 1
                }
            }
        }
        F → {}
    }
    ^ T
}

// Whether `c` ends a URL's authority: / ? #
@ __mc_url_end i c → b { ^ | | == c 47 == c 63 == c 35 }

// Whether `lu` (a lower-cased http:// URL) names this machine: localhost,
// 127.x.x.x or [::1].
@ __mc_loopback String lu → b {
    : String rest ( string_substr lu 7 - ( string_len lu ) 7 )
    : ~ i e 0
    ~ & < e ( string_len rest ) ! ( __mc_url_end ( string_get rest e ) ) { = e + e 1 }
    : String auth ( string_substr rest 0 e )
    ? ( string_contains auth `@` ) { ^ F } {}
    ? ( string_starts_with auth `[::1]` ) { ^ T } {}
    : ~ i h 0
    ~ & < h ( string_len auth ) != ( string_get auth h ) 58 { = h + h 1 }
    : String host ( string_substr auth 0 h )
    ? ( nurl_str_eq ( string_data host ) `localhost` ) { ^ T } {}
    ? ( string_starts_with host `127.` ) {} { ^ F }
    // (an address, not a name that begins like one: 127.0.0.1.example.com)
    : ~ i k 0
    ~ < k ( string_len host ) {
        : i c ( string_get host k )
        ? | == c 46 & >= c 48 <= c 57 {} { ^ F }
        = k + k 1
    }
    ^ T
}

// The first header of `ent`'s that carries a credential: Authorization,
// Proxy-Authorization, Cookie, or a name with token, secret, password or
// api-key / apikey in it ("": none).
@ __mc_secret_header Json ent → String {
    ?? ( json_obj_get ent `headers` ) {
        T hv → {
            : ( Vec String ) ks ( json_obj_keys hv )
            : ~ i k 0
            ~ < k ( vec_len [String] ks ) {
                : String n ( string_to_lower ( string_clone ( vec_at [String] ks k ) ) )
                : s d ( string_data n )
                ? | | ( nurl_str_eq d `authorization` ) ( nurl_str_eq d `proxy-authorization` ) ( nurl_str_eq d `cookie` ) { ^ ( string_clone ( vec_at [String] ks k ) ) } {}
                ? | | ( string_contains n `token` ) ( string_contains n `secret` ) | | ( string_contains n `password` ) ( string_contains n `api-key` ) ( string_contains n `apikey` ) { ^ ( string_clone ( vec_at [String] ks k ) ) } {}
                = k + k 1
            }
        }
        F → {}
    }
    ^ ( string_new )
}

// Why a header of `ent`'s cannot be sent: a name that is not a token, a
// value with a line break or a control byte ("": none).
@ __mc_bad_header Json ent → String {
    ?? ( json_obj_get ent `headers` ) {
        T hv → {
            : ( Vec String ) ks ( json_obj_keys hv )
            : ~ i k 0
            ~ < k ( vec_len [String] ks ) {
                : String n ( vec_at [String] ks k )
                ? ( hp_header_name_ok ( string_data n ) ) {} {
                    : ~ String m ( string_from `the header name ` )
                    ( __mc_quoted m ( string_data n ) )
                    ( string_push_str m ` is not one: letters, digits and ! # $ % & ' * + - . ^ _ | ~ only (no space, colon or line break)` )
                    ^ m
                }
                ?? ( json_obj_get hv ( string_data n ) ) {
                    T x → {
                        ? ( hp_header_value_ok ( json_as_str x ) ) {} {
                            : String m ( string_from `the value of its "` )
                            ( string_push_str m ( string_data n ) )
                            ( string_push_str m `" header holds a line break or a control character` )
                            ^ m
                        }
                    }
                    F → {}
                }
                = k + k 1
            }
        }
        F → {}
    }
    ^ ( string_new )
}

// Why an environment name of `ent`'s cannot be one: empty, or holding
// `=` (env(1) would read the rest as the value) ("": none).
@ __mc_bad_env Json ent → String {
    ?? ( json_obj_get ent `env` ) {
        T ev → {
            : ( Vec String ) ks ( json_obj_keys ev )
            : ~ i k 0
            ~ < k ( vec_len [String] ks ) {
                : String n ( vec_at [String] ks k )
                ? | == 0 ( string_len n ) ( string_contains n `=` ) {
                    : ~ String m ( string_from `the environment name ` )
                    ( __mc_quoted m ( string_data n ) )
                    ( string_push_str m ` is not one: it is empty or holds "="` )
                    ^ m
                } {}
                = k + k 1
            }
        }
        F → {}
    }
    ^ ( string_new )
}

@ mcp_entry_check Json ent → String {
    ? ( json_is_obj ent ) {} { ^ ( string_from `a server is a JSON object: {"command", "args"} or {"url"}` ) }
    : s cmd ( __mc_str ent `command` )
    : s url ( __mc_str ent `url` )
    : s ty ( __mc_str ent `type` )
    ? ( nurl_str_eq ty `sse` ) { ^ ( string_from `the old SSE transport ("type": "sse") is not supported: give the server's Streamable HTTP address` ) } {}
    ? & > ( nurl_str_len cmd ) 0 > ( nurl_str_len url ) 0 { ^ ( string_from `give either "command" or "url", not both` ) } {}
    ? > ( nurl_str_len url ) 0 {
        : String lu ( string_to_lower ( string_from url ) )
        ? | ( string_starts_with lu `https://` ) ( string_starts_with lu `http://` ) {} { ^ ( string_from `"url" must be an http:// or https:// address` ) }
        ? ( __mc_all_str ent `headers` T ) {} { ^ ( string_from `"headers" must be an object of strings` ) }
        : String bh ( __mc_bad_header ent )
        ? > ( string_len bh ) 0 { ^ bh } {}
        // a credential is not sent in the clear across a network: plain
        // http:// only to this machine (anyone on the way could read it
        // and use it)
        ? & ( string_starts_with lu `http://` ) ! ( __mc_loopback lu ) {
            : String sh ( __mc_secret_header ent )
            ? > ( string_len sh ) 0 {
                : String m ( string_from `its "` )
                ( string_push_str m ( string_data sh ) )
                ( string_push_str m `" header would cross the network unencrypted: give the https:// address (plain http:// is for a server on this machine)` )
                ^ m
            } {}
            : String rest ( string_substr lu 7 - ( string_len lu ) 7 )
            : i sl ?? ( string_index_of rest `/` ) { T x → x F → ( string_len rest ) }
            ? ( string_contains ( string_substr rest 0 sl ) `@` ) { ^ ( string_from `its address holds a password, which would cross the network unencrypted: give the https:// address` ) } {}
        } {}
        ^ ( string_new )
    } {}
    ? == ( nurl_str_len cmd ) 0 { ^ ( string_from `no "command" to start (or "url" to reach)` ) } {}
    ? ( __mc_all_str ent `args` F ) {} { ^ ( string_from `"args" must be an array of strings` ) }
    ? ( __mc_all_str ent `env` T ) {} { ^ ( string_from `"env" must be an object of strings` ) }
    ^ ( __mc_bad_env ent )
}

@ mcp_entry_line Json ent → String {
    : ~ String out ( string_new )
    : s url ( __mc_str ent `url` )
    ? > ( nurl_str_len url ) 0 {
        ( __mc_esc out url F )
        ^ out
    } {}
    ( __mc_esc out ( __mc_str ent `command` ) F )
    ?? ( json_obj_get ent `args` ) {
        T av → {
            : ~ i k 0
            ~ < k ( json_arr_len av ) {
                ?? ( json_arr_get av k ) {
                    T a → {
                        ( string_push_str out ` ` )
                        ( __mc_esc out ( json_as_str a ) F )
                    }
                    F → {}
                }
                = k + k 1
            }
        }
        F → {}
    }
    ^ out
}

// `\uXXXX` for the code point `cp` (below 65536).
@ __mc_uesc inout String out i cp → v {
    ( string_push_char out 92 )
    ( string_push_char out 117 )
    : ~ i sh 12
    ~ >= sh 0 {
        : i d & >> cp sh 15
        ( string_push_char out ? < d 10 + 48 d + 87 d )
        = sh - sh 4
    }
}

// `v` onto `out`, nothing in it that a terminal would act on: a control
// byte (C0, DEL), a C1 control (U+0080–U+009F, which some terminals take
// as ESC [ …) and a bidi embedding, override or isolate (U+202A–U+202E,
// U+2066–U+2069: text shown in another order than it runs) are written
// as \uXXXX; with `q`, a quote and a backslash are escaped too (the text
// goes between quotes).
@ __mc_esc inout String out s v b q → v {
    : ( Slice u ) sv ( slice_of_str v )
    : i n ( slice_len [u] sv )
    : ~ i k 0
    ~ < k n {
        : i c ( slice_byte sv k )
        : i c1 ? < + k 1 n ( slice_byte sv + k 1 ) 0
        : i c2 ? < + k 2 n ( slice_byte sv + k 2 ) 0
        ? | & < c 32 >= c 0 == c 127 {
            ( __mc_uesc out c )
            = k + k 1
        } {
            ? & == c 194 & >= c1 128 <= c1 159 {
                ( __mc_uesc out c1 )
                = k + k 2
            } {
                : b bidi & == c 226 | & == c1 128 & >= c2 170 <= c2 174 & == c1 129 & >= c2 166 <= c2 169
                ? bidi {
                    ( __mc_uesc out + * - c1 128 64 + 8192 - c2 128 )
                    = k + k 3
                } {
                    ? & q | == c 34 == c 92 { ( string_push_char out 92 ) } {}
                    ( string_push_char out c )
                    = k + k 1
                }
            }
        }
    }
}

// `v` between quotes, escaped (__mc_esc), onto `m`.
@ __mc_quoted inout String m s v → v {
    ( string_push_char m 34 )
    ( __mc_esc m v T )
    ( string_push_char m 34 )
}

// `v` as a host may show it inside its own message (a server's name, a
// reason from elsewhere): a control byte, a C1 control and a bidi
// override written as \uXXXX, as mcp_entry_text writes them; the rest as
// it is.
@ mcp_escape s v → String {
    : ~ String out ( string_new )
    ( __mc_esc out v F )
    ^ out
}

// `v` quoted: nothing in it can pass for two words, another line, or
// anything a terminal would act on.
@ __mc_quote s v → String {
    : ~ String out ( string_new )
    ( __mc_quoted out v )
    ^ out
}

// A name (a header's, an environment variable's) as it is when it is
// letters, digits, `_`, `-` and `.` only; else quoted.
@ __mc_name inout String out s n → v {
    : ( Slice u ) sv ( slice_of_str n )
    : i len ( slice_len [u] sv )
    : ~ b plain > len 0
    : ~ i k 0
    ~ & plain < k len {
        : i c ( slice_byte sv k )
        = plain | | & >= c 48 <= c 57 & >= c 65 <= c 90 | | & >= c 97 <= c 122 == c 95 | == c 45 == c 46
        = k + k 1
    }
    ? plain { ( string_push_str out n ) } { ( __mc_quoted out n ) }
}

@ mcp_entry_text Json ent s indent → String {
    : ~ String out ( string_new )
    : s url ( __mc_str ent `url` )
    ? > ( nurl_str_len url ) 0 {
        ( string_push_str out indent )
        ( string_push_str out `url:      ` )
        ( string_push_str out ( string_data ( __mc_quote url ) ) )
        ?? ( json_obj_get ent `headers` ) {
            T hv → {
                : ( Vec String ) ks ( json_obj_keys hv )
                ? > ( vec_len [String] ks ) 0 {
                    ( string_push_str out `\n` )
                    ( string_push_str out indent )
                    ( string_push_str out `headers:  ` )
                    : ~ i k 0
                    ~ < k ( vec_len [String] ks ) {
                        ? > k 0 { ( string_push_str out `, ` ) } {}
                        ( __mc_name out ( string_data ( vec_at [String] ks k ) ) )
                        = k + k 1
                    }
                    ( string_push_str out ` (values not shown)` )
                } {}
            }
            F → {}
        }
        ^ out
    } {}
    ( string_push_str out indent )
    ( string_push_str out `command:  ` )
    ( string_push_str out ( string_data ( __mc_quote ( __mc_str ent `command` ) ) ) )
    ?? ( json_obj_get ent `args` ) {
        T av → {
            ? > ( json_arr_len av ) 0 {
                ( string_push_str out `\n` )
                ( string_push_str out indent )
                ( string_push_str out `args:    ` )
                : ~ i k 0
                ~ < k ( json_arr_len av ) {
                    ?? ( json_arr_get av k ) {
                        T a → {
                            ( string_push_str out ` ` )
                            ( string_push_str out ( string_data ( __mc_quote ( json_as_str a ) ) ) )
                        }
                        F → {}
                    }
                    = k + k 1
                }
            } {}
        }
        F → {}
    }
    ?? ( json_obj_get ent `env` ) {
        T ev → {
            : ( Vec String ) ks ( json_obj_keys ev )
            : ~ i k 0
            ~ < k ( vec_len [String] ks ) {
                ( string_push_str out `\n` )
                ( string_push_str out indent )
                ( string_push_str out ? == k 0 `env:      ` `          ` )
                ( __mc_name out ( string_data ( vec_at [String] ks k ) ) )
                ( string_push_str out `=` )
                ?? ( json_obj_get ev ( string_data ( vec_at [String] ks k ) ) ) { T x → { ( string_push_str out ( string_data ( __mc_quote ( json_as_str x ) ) ) ) } F → {} }
                = k + k 1
            }
        }
        F → {}
    }
    ^ out
}

// ── stdio ───────────────────────────────────────────────────────────

@ __mc_stdio_why McpStdioErr e → s {
    ^ ?? e {
        McpStdioSpawn → `it cannot be started (is the command installed, and on the PATH?)`
        McpStdioIo → `writing to it failed`
        McpStdioTimeout → `it did not answer in time`
        McpStdioEof → `it exited`
        McpStdioJson → `it wrote something that is not JSON on its stdout`
        McpStdioProtocol → `its answer is not a JSON-RPC response`
        McpStdioRpc → `it answered with an error`
        McpStdioOther → `it failed`
    }
}

@ __mc_open_stdio Json ent s client s ver inout String warn → !McpConn String {
    // the environment as `env -- NAME=value … command args`: the runtime
    // starts a program with this one's own environment, and env(1) is how a
    // POSIX system starts one with more. The `--` ends env's options, so a
    // name such as `--chdir` or `-i` is a name, not an option (GNU and BSD
    // env both read their options with getopt)
    : ~ ( Vec String ) kvs ( vec_new [String] )
    ?? ( json_obj_get ent `env` ) {
        T ev → {
            : ( Vec String ) ks ( json_obj_keys ev )
            : ~ i k 0
            ~ < k ( vec_len [String] ks ) {
                : String kv ( string_clone ( vec_at [String] ks k ) )
                ( string_push_str kv `=` )
                ?? ( json_obj_get ev ( string_data ( vec_at [String] ks k ) ) ) { T x → { ( string_push_str kv ( json_as_str x ) ) } F → {} }
                ( vec_push [String] kvs kv )
                = k + k 1
            }
        }
        F → {}
    }
    : b wrap & > ( vec_len [String] kvs ) 0 ! ( __mc_windows )
    ? & > ( vec_len [String] kvs ) 0 ! wrap { = warn ( string_from `"env" is not supported on Windows yet: the server starts with this program's own environment` ) } {}
    : ~ ( Vec s ) argv ( vec_new [s] )
    ? wrap {
        ( vec_push [s] argv `--` )
        : ~ i k 0
        ~ < k ( vec_len [String] kvs ) {
            ( vec_push [s] argv ( string_data ( vec_at [String] kvs k ) ) )
            = k + k 1
        }
        ( vec_push [s] argv ( __mc_str ent `command` ) )
    } {}
    ?? ( json_obj_get ent `args` ) {
        T av → {
            : ~ i k 0
            ~ < k ( json_arr_len av ) {
                ?? ( json_arr_get av k ) { T a → { ( vec_push [s] argv ( json_str_data a ) ) } F → {} }
                = k + k 1
            }
        }
        F → {}
    }
    : s cmd ? wrap `env` ( __mc_str ent `command` )
    : McpStdioClient cli ?? ( mcp_stdio_spawn cmd argv ) {
        T c → c
        F e → { ^ @ !McpConn String { F ( string_from ( __mc_stdio_why e ) ) } }
    }
    ?? ( mcp_stdio_initialize cli client ver ) {
        T r → {
            ? ( mcp_stdio_response_is_error r ) {
                : String m ( string_from `it refused to start: ` )
                ( string_push_str m ( mcp_stdio_response_error_message r ) )
                ^ @ !McpConn String { F m }
            } {}
        }
        F e → { ^ @ !McpConn String { F ( string_from ( __mc_stdio_why e ) ) } }
    }
    : ~ ( Vec McpStdioClient ) io ( vec_new [McpStdioClient] )
    ( vec_push [McpStdioClient] io cli )
    ^ @ !McpConn String { T @ McpConn { F io @ McpConnHttp { ( string_new ) ( string_new ) ( string_new ) ( string_new ) ( atomic_new 1 ) } } }
}

// ── Streamable HTTP ─────────────────────────────────────────────────

: McpConnReply {
    Json msg  // the JSON-RPC response (null for a notification)
    String sid  // the Mcp-Session-Id the server sent with it ("": none)
}

@ __mh_header HttpStream st s name → String {
    : ~ i k 0
    ~ < k ( http_stream_header_count st ) {
        : String n ( string_to_lower ( string_from ( http_stream_header_name st k ) ) )
        ? != 0 ( nurl_str_eq ( string_data n ) name ) { ^ ( string_trim ( string_from ( http_stream_header_value st k ) ) ) } {}
        = k + k 1
    }
    ^ ( string_new )
}

// A transport failure: no connection or a request that could not be
// formed (the request never left), or one that broke on the way (what
// became of it is not known).
@ __mh_transport ? HttpErr eo → McpConnErr {
    ?? eo {
        T e → {
            : b unsent ?? e {
                HttpConnect → T
                HttpDns → T
                HttpInvalidUrl → T
                HttpInvalidHeader → T
                HttpTimeout → F
                HttpTls → F
                HttpOther → F
                HttpTooLarge → F
            }
            : b bad_header ?? e {
                HttpInvalidHeader → T
                _ → F
            }
            ? bad_header {
                : String m ( string_from `a request header cannot be sent: ` )
                ( string_push_str m ( http_err_name e ) )
                ^ ( __mc_err # McpConnKind McpConnFailed m )
            } {}
            ? unsent {
                : String m ( string_from `cannot reach it: ` )
                ( string_push_str m ( http_err_name e ) )
                ^ ( __mc_err # McpConnKind McpConnFailed m )
            } {}
            : String m ( string_from `the connection failed on the way (` )
            ( string_push_str m ( http_err_name e ) )
            ( string_push_str m `)` )
            ^ ( __mc_err # McpConnKind McpConnUnknown m )
        }
        F → {}
    }
    ^ ( __mc_err # McpConnKind McpConnUnknown ( string_from `it closed the connection without an answer` ) )
}

// `data` (an event's) when it is a JSON-RPC response — a result or an
// error; the server's own requests and notifications are passed over.
@ __mh_response String data → ?Json {
    ?? ( json_parse ( string_data data ) ) {
        T j → { ? | ( json_obj_has j `result` ) ( json_obj_has j `error` ) { ^ @ ?Json { T j } } {} }
        F _ → {}
    }
    ^ @ ?Json { F }
}

// POST one message; `want`: a response is awaited (else it is a
// notification, which the server takes with 202 Accepted). The answer is
// read as it comes: an event stream's events one at a time, the first
// response ending it.
@ __mh_post McpConnHttp h Json msg b want → !McpConnReply McpConnErr {
    : String hd ( string_from `Content-Type: application/json\r\nAccept: application/json, text/event-stream\r\n` )
    ? > ( string_len . h sid ) 0 {
        ( string_push_str hd `Mcp-Session-Id: ` )
        ( string_push_str hd ( string_data . h sid ) )
        ( string_push_str hd `\r\n` )
    } {}
    ? > ( string_len . h proto ) 0 {
        ( string_push_str hd `MCP-Protocol-Version: ` )
        ( string_push_str hd ( string_data . h proto ) )
        ( string_push_str hd `\r\n` )
    } {}
    ( string_push_str hd ( string_data . h hdrs ) )
    : String body ( json_stringify msg )
    // (no redirect followed: the headers — a token — go to the address
    // given only)
    : HttpOptions opt @ HttpOptions { 120000 10000 0 0 1 `` }
    : HttpStream st ?? ( http_stream_open_opts `POST` ( string_data . h url ) ( string_data body ) ( string_data hd ) opt ) {
        T x → x
        F e → { ^ @ !McpConnReply McpConnErr { F ( __mh_transport @ ?HttpErr { T e } ) } }
    }
    : i status ( http_stream_pump_headers st )
    ? == status 0 { ^ @ !McpConnReply McpConnErr { F ( __mh_transport ( http_stream_err st ) ) } } {}
    ? | < status 200 >= status 300 {
        ( http_stream_close st )
        : String m ( string_from `the server answered HTTP ` )
        ( string_push_int m status )
        // (a session the server ended: it took nothing — a new one is
        // started, and the request sent again)
        ? & == status 404 > ( string_len . h sid ) 0 {
            ( string_push_str m `: it ended the session` )
            ^ @ !McpConnReply McpConnErr { F ( __mc_err # McpConnKind McpConnExpired m ) }
        } {}
        ? | == status 401 == status 403 { ( string_push_str m ` (does it want a token in "headers"?)` ) } {}
        ? >= status 500 { ^ @ !McpConnReply McpConnErr { F ( __mc_err # McpConnKind McpConnUnknown m ) } } {}
        ^ @ !McpConnReply McpConnErr { F ( __mc_err # McpConnKind McpConnFailed m ) }
    } {}
    : String sid ( __mh_header st `mcp-session-id` )
    ? want {} {
        ( http_stream_close st )
        ^ @ !McpConnReply McpConnErr { T @ McpConnReply { ( json_null ) sid } }
    }
    : b sse ( string_starts_with ( string_to_lower ( __mh_header st `content-type` ) ) `text/event-stream` )
    // what is held: the JSON body so far, or the event stream's line not
    // yet ended and the data of the event not yet ended
    : ~ String pend ( string_new )
    : ~ String data ( string_new )
    : ~ i scan 0  // the bytes of `pend` already looked through for a line end
    // a line ends at CR, LF or CRLF (the event stream's own rule): after a
    // CR, an LF that comes next — in this chunk or the next — ends nothing
    : ~ b after_cr F
    : ~ b go T
    ~ go {
        ?? ( http_stream_next st ) {
            T ch → {
                ( string_push_str pend ( string_data ch ) )
                ? sse {
                    : i n ( string_len pend )
                    : ~ i from 0
                    : ~ i k scan
                    ~ < k n {
                        : i c ( string_get pend k )
                        : b lf_of_crlf & after_cr == c 10
                        = after_cr F
                        ? lf_of_crlf { = from + k 1 } {}
                        ? & ! lf_of_crlf | == c 10 == c 13 {
                            = after_cr == c 13
                            : i e k
                            ? == e from {
                                // an empty line ends an event
                                ? > ( string_len data ) 0 {
                                    ?? ( __mh_response data ) {
                                        T j → {
                                            ( http_stream_close st )
                                            ^ @ !McpConnReply McpConnErr { T @ McpConnReply { j sid } }
                                        }
                                        F → {}
                                    }
                                } {}
                                = data ( string_new )
                            } {
                                : String l ( string_substr pend from - e from )
                                ? ( string_starts_with l `data:` ) {
                                    : i d0 ? & > ( string_len l ) 5 == ( string_get l 5 ) 32 6 5
                                    ? > ( string_len data ) 0 { ( string_push_char data 10 ) } {}
                                    ( string_push_str data ( string_data ( string_substr l d0 - ( string_len l ) d0 ) ) )
                                } {}
                            }
                            = from + k 1
                        } {}
                        = k + k 1
                    }
                    ? > from 0 { = pend ( string_substr pend from - n from ) } {}
                    = scan ( string_len pend )
                } {}
                ? > + ( string_len pend ) ( string_len data ) ( mcp_conn_body_max ) {
                    ( http_stream_close st )
                    : String m ( string_from `its answer is over ` )
                    ( string_push_int m / ( mcp_conn_body_max ) 1048576 )
                    ( string_push_str m ` MiB: it was not read to its end` )
                    ^ @ !McpConnReply McpConnErr { F ( __mc_err # McpConnKind McpConnUnknown m ) }
                } {}
            }
            F → { = go F }
        }
    }
    : ?HttpErr te ( http_stream_err st )
    ?? te {
        T e → { ^ @ !McpConnReply McpConnErr { F ( __mh_transport @ ?HttpErr { T e } ) } }
        F → {}
    }
    ? sse { ^ @ !McpConnReply McpConnErr { F ( __mc_err # McpConnKind McpConnUnknown ( string_from `its event stream ended with no response` ) ) } } {}
    ?? ( json_parse ( string_data pend ) ) {
        T j → { ^ @ !McpConnReply McpConnErr { T @ McpConnReply { j sid } } }
        F _ → { ^ @ !McpConnReply McpConnErr { F ( __mc_err # McpConnKind McpConnUnknown ( string_from `its answer is not JSON` ) ) } }
    }
}

// A request on `h`: its id the connection's next (1, 2, …), never used
// before in the session (MCP 2025-06-18), whichever copy sends it and
// however close together.
@ __mh_request McpConnHttp h s method Json params → Json {
    : Json o ( json_obj_new )
    ( json_obj_set o `jsonrpc` ( json_str_lit `2.0` ) )
    ( json_obj_set o `id` ( json_int ( atomic_add . h seq 1 ) ) )
    ( json_obj_set o `method` ( json_str_lit method ) )
    ( json_obj_set o `params` params )
    ^ o
}

// A JSON-RPC error response's message, said as the server's refusal.
@ __mc_rpc_err Json r → String {
    : String m ( string_from `it answered with an error: ` )
    ?? ( json_get r `error.message` ) { T v → { ( string_push_str m ( json_as_str v ) ) } F → { ( string_push_str m `(no message)` ) } }
    ^ m
}

@ __mc_open_http Json ent s client s ver → !McpConn String {
    : String hb ( string_new )
    ?? ( json_obj_get ent `headers` ) {
        T hv → {
            : ( Vec String ) ks ( json_obj_keys hv )
            : ~ i k 0
            ~ < k ( vec_len [String] ks ) {
                : String hn ( vec_at [String] ks k )
                ?? ( json_obj_get hv ( string_data hn ) ) {
                    T x → {
                        ( string_push_str hb ( string_data hn ) )
                        ( string_push_str hb `: ` )
                        ( string_push_str hb ( json_as_str x ) )
                        ( string_push_str hb `\r\n` )
                    }
                    F → {}
                }
                = k + k 1
            }
        }
        F → {}
    }
    : McpConnHttp h0 @ McpConnHttp { ( string_from ( __mc_str ent `url` ) ) hb ( string_new ) ( string_new ) ( atomic_new 1 ) }
    : Json info ( json_obj_new )
    ( json_obj_set info `name` ( json_str_lit client ) )
    ( json_obj_set info `version` ( json_str_lit ver ) )
    : Json p ( json_obj_new )
    ( json_obj_set p `protocolVersion` ( json_str_lit ( mcp_protocol_version_initialize ) ) )
    ( json_obj_set p `capabilities` ( json_obj_new ) )
    ( json_obj_set p `clientInfo` info )
    ?? ( __mh_post h0 ( __mh_request h0 `initialize` p ) T ) {
        T rep → {
            ? ( json_obj_has . rep msg `error` ) { ^ @ !McpConn String { F ( __mc_rpc_err . rep msg ) } } {}
            : String proto ?? ( json_get . rep msg `result.protocolVersion` ) { T v → ( string_from ( json_as_str v ) ) F → ( string_new ) }
            : McpConnHttp h @ McpConnHttp { ( string_clone . h0 url ) ( string_clone . h0 hdrs ) ( string_clone . rep sid ) proto ( Atomic_share . h0 seq ) }
            // the handshake ends with the client's notifications/initialized
            : Json note ( json_obj_new )
            ( json_obj_set note `jsonrpc` ( json_str_lit `2.0` ) )
            ( json_obj_set note `method` ( json_str_lit `notifications/initialized` ) )
            ?? ( __mh_post h note F ) {
                T _r → {}
                F e → { ^ @ !McpConn String { F . e msg } }
            }
            ^ @ !McpConn String { T @ McpConn { T ( vec_new [McpStdioClient] ) h } }
        }
        F e → { ^ @ !McpConn String { F . e msg } }
    }
}

// ── Either ──────────────────────────────────────────────────────────

@ mcp_conn_none → McpConn {
    ^ @ McpConn { F ( vec_new [McpStdioClient] ) @ McpConnHttp { ( string_new ) ( string_new ) ( string_new ) ( string_new ) ( atomic_new 1 ) } }
}

@ mcp_conn_open Json ent s client s ver inout String warn → !McpConn String {
    : String why ( mcp_entry_check ent )
    ? > ( string_len why ) 0 { ^ @ !McpConn String { F why } } {}
    ? > ( nurl_str_len ( __mc_str ent `url` ) ) 0 { ^ ( __mc_open_http ent client ver ) } {}
    ^ ( __mc_open_stdio ent client ver warn )
}

@ mcp_conn_share McpConn c → McpConn {
    : ~ ( Vec McpStdioClient ) io ( vec_new [McpStdioClient] )
    ? > ( vec_len [McpStdioClient] . c io ) 0 {
        : McpStdioClient x ( vec_at [McpStdioClient] . c io 0 )
        ( vec_push [McpStdioClient] io @ McpStdioClient { ( ProcChild_share . x child ) . x default_timeout_ms ( Atomic_share . x seq ) } )
    } {}
    : McpConnHttp h @ McpConnHttp { ( string_clone . . c http url ) ( string_clone . . c http hdrs ) ( string_clone . . c http sid ) ( string_clone . . c http proto ) ( Atomic_share . . c http seq ) }
    ^ @ McpConn { . c web io h }
}

// A program runs while no read has met its closed output and it has not
// ended — asked of the system now (proc_try_wait), so one that exited
// between two calls is seen before the next is sent, not by that call.
@ mcp_conn_alive McpConn c → b {
    ? . c web { ^ T } {}
    ? == 0 ( vec_len [McpStdioClient] . c io ) { ^ F } {}
    : ProcChild ch ( ProcChild_share . ( vec_at [McpStdioClient] . c io 0 ) child )
    ? ( proc_eof ch ) { ^ F } {}
    ^ ?? ( proc_try_wait ch ) { T _ → F F → T }
}

// What a program's failed request means: one that never started did
// nothing; any other may have been done.
@ __mc_stdio_kind McpStdioErr e → McpConnKind {
    ^ ?? e {
        McpStdioSpawn → # McpConnKind McpConnFailed
        McpStdioRpc → # McpConnKind McpConnFailed
        McpStdioIo → # McpConnKind McpConnUnknown
        McpStdioTimeout → # McpConnKind McpConnUnknown
        McpStdioEof → # McpConnKind McpConnUnknown
        McpStdioJson → # McpConnKind McpConnUnknown
        McpStdioProtocol → # McpConnKind McpConnUnknown
        McpStdioOther → # McpConnKind McpConnUnknown
    }
}

// One request to the server: its result, or why not.
@ __mc_ask McpConn c s method Json params → !Json McpConnErr {
    ? . c web {
        ?? ( __mh_post . c http ( __mh_request . c http method params ) T ) {
            T rep → {
                ? ( json_obj_has . rep msg `error` ) { ^ @ !Json McpConnErr { F ( __mc_err # McpConnKind McpConnFailed ( __mc_rpc_err . rep msg ) ) } } {}
                ?? ( json_obj_get . rep msg `result` ) {
                    T res → { ^ @ !Json McpConnErr { T ( json_clone res ) } }
                    F → { ^ @ !Json McpConnErr { F ( __mc_err # McpConnKind McpConnUnknown ( string_from `its answer holds no result` ) ) } }
                }
            }
            F e → { ^ @ !Json McpConnErr { F e } }
        }
    } {}
    ? == 0 ( vec_len [McpStdioClient] . c io ) { ^ @ !Json McpConnErr { F ( __mc_err # McpConnKind McpConnFailed ( string_from `it is not running` ) ) } } {}
    ?? ( mcp_stdio_call ( vec_at [McpStdioClient] . c io 0 ) method @ ?Json { T params } 0 ) {
        T r → {
            ? ( mcp_stdio_response_is_error r ) { ^ @ !Json McpConnErr { F ( __mc_err # McpConnKind McpConnFailed ( __mc_rpc_err r ) ) } } {}
            ?? ( json_obj_get r `result` ) {
                T res → { ^ @ !Json McpConnErr { T ( json_clone res ) } }
                F → { ^ @ !Json McpConnErr { F ( __mc_err # McpConnKind McpConnUnknown ( string_from `its answer holds no result` ) ) } }
            }
        }
        F e → { ^ @ !Json McpConnErr { F ( __mc_err ( __mc_stdio_kind e ) ( string_from ( __mc_stdio_why e ) ) ) } }
    }
}

// A tools/list page's nextCursor ("": the last page).
@ __mc_cursor Json res → String {
    ?? ( json_obj_get res `nextCursor` ) { T v → { ^ ( string_from ( json_as_str v ) ) } F → {} }
    ^ ( string_new )
}

@ __mc_pages_max → i { ^ 64 }

// Every page of the server's tools; a list that does not end within
// __mc_pages_max pages is an error, not a list with tools left out.
@ mcp_conn_tools McpConn c → !( Vec Json ) McpConnErr {
    : ~ ( Vec Json ) out ( vec_new [Json] )
    : ~ String cursor ( string_new )
    : ~ i pages 0
    ~ < pages ( __mc_pages_max ) {
        : Json p ( json_obj_new )
        ? > ( string_len cursor ) 0 { ( json_obj_set p `cursor` ( json_str_lit ( string_data cursor ) ) ) } {}
        ?? ( __mc_ask c `tools/list` p ) {
            T res → {
                ?? ( json_obj_get res `tools` ) {
                    T ts → {
                        : ~ i k 0
                        ~ < k ( json_arr_len ts ) {
                            ?? ( json_arr_get ts k ) { T t → { ? ( json_is_obj t ) { ( vec_push [Json] out ( json_clone t ) ) } {} } F → {} }
                            = k + k 1
                        }
                    }
                    F → {}
                }
                = cursor ( __mc_cursor res )
                ? == ( string_len cursor ) 0 { ^ @ !( Vec Json ) McpConnErr { T out } } {}
            }
            F e → { ^ @ !( Vec Json ) McpConnErr { F e } }
        }
        = pages + pages 1
    }
    : String m ( string_from `its tools do not end within ` )
    ( string_push_int m ( __mc_pages_max ) )
    ( string_push_str m ` pages of tools/list` )
    ^ @ !( Vec Json ) McpConnErr { F ( __mc_err # McpConnKind McpConnFailed m ) }
}

@ mcp_conn_call McpConn c s tool Json args → !Json McpConnErr {
    : Json p ( json_obj_new )
    ( json_obj_set p `name` ( json_str_lit tool ) )
    ( json_obj_set p `arguments` args )
    ^ ( __mc_ask c `tools/call` p )
}

// A tools/call result as text: its text content joined, anything else
// named by its type (or its structured content, when that is all).
@ mcp_result_text Json result → McpText {
    : String out ( string_new )
    : b err ?? ( json_obj_get result `isError` ) { T v → ( json_as_bool v ) F → F }
    ?? ( json_obj_get result `content` ) {
        T items → {
            : ~ i k 0
            ~ < k ( json_arr_len items ) {
                ?? ( json_arr_get items k ) {
                    T it → {
                        ? > ( string_len out ) 0 { ( string_push_str out `\n` ) } {}
                        : s ty ( __mc_str it `type` )
                        ? != 0 ( nurl_str_eq ty `text` ) {
                            ( string_push_str out ( __mc_str it `text` ) )
                        } {
                            ( string_push_str out `[` )
                            ( string_push_str out ty )
                            ( string_push_str out ` content]` )
                        }
                    }
                    F → {}
                }
                = k + k 1
            }
        }
        F → {}
    }
    ? == ( string_len out ) 0 {
        ?? ( json_obj_get result `structuredContent` ) {
            T sc → { ( string_push_str out ( string_data ( json_stringify sc ) ) ) }
            F → {}
        }
    } {}
    ^ @ McpText { out err }
}
