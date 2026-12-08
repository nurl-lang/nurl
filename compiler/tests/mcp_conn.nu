// mcp_conn.nu — stdlib/ext/mcp_conn.nu, the MCP client of one server
// whichever way it is reached:
//
//   1. a program (stdio): THIS binary re-executed with --mcp-stdio, a
//      small MCP server on its stdin and stdout. Its tools are listed and
//      called, and the entry's `env` reaches it (on POSIX through env(1);
//      on Windows the open's warning says it was not applied — either
//      way the test prints `env=T`, so one golden fits every host).
//   2. Streamable HTTP: a server on a thread here. It wants the entry's
//      Authorization header, hands out an Mcp-Session-Id at initialize
//      and refuses a request after it that does not send that id back
//      (or the protocol version it agreed to). tools/list and tools/call
//      are answered as an event stream: a notification event before the
//      response, and the response's JSON split over two `data:` lines.
//      tools/list comes in two pages (nextCursor).
//      An event stream's lines may end in CR, LF or CRLF (CR-only, and a
//      CRLF split between two reads, are read as one line end each).
//      Request ids are one sequence for every copy of a connection (the
//      `ids` tool says the ids the server was sent in this session).
//      A session the server ends (it forgets the id: HTTP 404) is
//      reported as expired, and a new open gets a new one; an answer over
//      mcp_conn_body_max (an event that never ends) is cut off; a
//      tools/list that never ends is an error, not a short list.
//   3. what a user is told: a wrong token (HTTP 401), a program that is
//      not there, an entry that is neither, a credential over plain HTTP
//      to another machine; a program that exits before it answers leaves
//      the call's outcome unknown (never sent again).
//   4. mcp_entry_text: the command, its arguments and environment, each
//      quoted.
//
// requires: live

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/io.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/ext/json.nu`
$ `stdlib/ext/mcp_conn.nu`

@ label s k s v → v {
    ( nurl_print k ) ( nurl_print `=` ) ( nurl_print v ) ( nurl_print `\n` )
}

@ yn b v → s { ^ ? v `T` `F` }

@ text_result s text b err → Json {
    : Json item ( json_obj_new )
    ( json_obj_set item `type` ( json_str_lit `text` ) )
    ( json_obj_set item `text` ( json_str_lit text ) )
    : Json content ( json_arr_new )
    ( json_arr_push content item )
    : Json r ( json_obj_new )
    ( json_obj_set r `content` content )
    ( json_obj_set r `isError` ( json_bool err ) )
    ^ r
}

@ tool_def s name → Json {
    : Json schema ( json_obj_new )
    ( json_obj_set schema `type` ( json_str_lit `object` ) )
    : Json t ( json_obj_new )
    ( json_obj_set t `name` ( json_str_lit name ) )
    ( json_obj_set t `inputSchema` schema )
    ^ t
}

@ init_result s name → Json {
    : Json caps ( json_obj_new )
    ( json_obj_set caps `tools` ( json_obj_new ) )
    : Json info ( json_obj_new )
    ( json_obj_set info `name` ( json_str_lit name ) )
    ( json_obj_set info `version` ( json_str_lit `1.0.0` ) )
    : Json r ( json_obj_new )
    ( json_obj_set r `protocolVersion` ( json_str_lit `2025-06-18` ) )
    ( json_obj_set r `capabilities` caps )
    ( json_obj_set r `serverInfo` info )
    ^ r
}

@ response Json req Json result → Json {
    : Json o ( json_obj_new )
    ( json_obj_set o `jsonrpc` ( json_str_lit `2.0` ) )
    ?? ( json_obj_get req `id` ) { T id → { ( json_obj_set o `id` ( json_clone id ) ) } F → {} }
    ( json_obj_set o `result` result )
    ^ o
}

@ str_at Json j s path → String {
    ?? ( json_get j path ) { T v → { ^ ( string_from ( json_as_str v ) ) } F → {} }
    ^ ( string_new )
}

// ── 1. the stdio server (this binary, --mcp-stdio) ──────────────────

// F: the child is to exit now, with no answer (the `exit` tool).
@ child_answer Json req inout String ids → b {
    ? ! ( json_obj_has req `id` ) { ^ T } {}
    ? > ( string_len ids ) 0 { ( string_push_char ids 32 ) } {}
    ( string_push_str ids ( string_data ( json_stringify ?? ( json_obj_get req `id` ) { T v → ( json_clone v ) F → ( json_null ) } ) ) )
    : String m ( str_at req `method` )
    ? != 0 ( nurl_str_eq ( string_data ( str_at req `params.name` ) ) `exit` ) { ^ F } {}
    : ~ Json res ( json_obj_new )
    ? != 0 ( nurl_str_eq ( string_data m ) `initialize` ) {
        = res ( init_result `child` )
    } {
        ? != 0 ( nurl_str_eq ( string_data m ) `tools/list` ) {
            : Json ts ( json_arr_new )
            ( json_arr_push ts ( tool_def `echo` ) )
            ( json_arr_push ts ( tool_def `mark` ) )
            ( json_obj_set res `tools` ts )
        } {
            : String tool ( str_at req `params.name` )
            ? != 0 ( nurl_str_eq ( string_data tool ) `echo` ) {
                : String t ( string_from `stdio:` )
                ( string_push_str t ( string_data ( str_at req `params.arguments.text` ) ) )
                = res ( text_result ( string_data t ) F )
            } {
                ? != 0 ( nurl_str_eq ( string_data tool ) `mark` ) {
                    : String v ?? ( env_get `MCP_CONN_MARK` ) { T x → x F → ( string_from `(none)` ) }
                    = res ( text_result ( string_data v ) F )
                } {
                    ? != 0 ( nurl_str_eq ( string_data tool ) `ids` ) {
                        = res ( text_result ( string_data ids ) F )
                    } {
                        = res ( text_result ? != 0 ( nurl_str_eq ( string_data tool ) `bye` ) `bye` `no such tool` == 0 ( nurl_str_eq ( string_data tool ) `bye` ) )
                    }
                }
            }
        }
    }
    : String line ( json_stringify ( response req res ) )
    ( nurl_print ( string_data line ) )
    ( nurl_print `\n` )
    ( flush )
    // `bye` is answered, and then the program ends
    ^ == 0 ( nurl_str_eq ( string_data ( str_at req `params.name` ) ) `bye` )
}

@ child_serve → i {
    : ~ String ids ( string_new )
    : ~ b go T
    ~ go {
        : String l ( read_line )
        ? == ( string_len l ) 0 {
            ? ( stdin_eof ) { = go F } {}
        } {
            ?? ( json_parse ( string_data l ) ) {
                T req → { ? ( child_answer req ids ) {} { = go F } }
                F _ → {}
            }
        }
    }
    ^ 0
}

// ── 2. the HTTP server (a thread) ───────────────────────────────────

: HttpIn {
    String head  // the request line and headers, lower-cased
    String body
}

// One request off `c`: its head and its Content-Length bytes of body.
@ read_request TcpConn c → HttpIn {
    : ~ ( Vec u ) all ( vec_new [u] )
    : ~ i head_end -1
    : ~ i want -1
    : ~ b go T
    ~ go {
        ?? ( tcp_read_chunk c 65536 ) {
            T v → {
                ? == ( vec_len [u] v ) 0 { = go F } {}
                ( bytes_extend_bytes all v )
            }
            F _ → { = go F }
        }
        : String sofar ( bytes_to_str ( vec_clone [u] all ) )
        ? < head_end 0 {
            ?? ( string_index_of sofar `\r\n\r\n` ) {
                T k → {
                    = head_end + k 4
                    : String h ( string_to_lower ( string_substr sofar 0 k ) )
                    = want 0
                    ?? ( string_index_of h `content-length:` ) {
                        T at → {
                            : ~ i p + at 15
                            ~ & < p ( string_len h ) == ( string_get h p ) 32 { = p + p 1 }
                            ~ & < p ( string_len h ) & >= ( string_get h p ) 48 <= ( string_get h p ) 57 {
                                = want + * want 10 - ( string_get h p ) 48
                                = p + p 1
                            }
                        }
                        F → {}
                    }
                }
                F → {}
            }
        } {}
        ? & >= head_end 0 >= ( string_len sofar ) + head_end want { = go F } {}
    }
    : String s ( bytes_to_str all )
    ? < head_end 0 { ^ @ HttpIn { s ( string_new ) } } {}
    ^ @ HttpIn { ( string_to_lower ( string_substr s 0 head_end ) ) ( string_substr s head_end want ) }
}

// A header's value in a lower-cased head ("": not sent).
@ header_of String head s name → String {
    : String key ( string_from `\r\n` )
    ( string_push_str key name )
    ( string_push_str key `:` )
    ?? ( string_index_of head ( string_data key ) ) {
        T at → {
            : i from + at ( string_len key )
            : String rest ( string_substr head from - ( string_len head ) from )
            : i end ?? ( string_index_of rest `\r\n` ) { T e → e F → ( string_len rest ) }
            ^ ( string_trim ( string_substr rest 0 end ) )
        }
        F → {}
    }
    ^ ( string_new )
}

@ reply TcpConn c s status s extra s ctype s body → v {
    : String r ( string_from `HTTP/1.1 ` )
    ( string_push_str r status )
    ( string_push_str r `\r\nConnection: close\r\nContent-Type: ` )
    ( string_push_str r ctype )
    ( string_push_str r `\r\n` )
    ( string_push_str r extra )
    ( string_push_str r `Content-Length: ` )
    ( string_push_int r ( nurl_str_len body ) )
    ( string_push_str r `\r\n\r\n` )
    ( string_push_str r body )
    ?? ( tcp_write_all c ( bytes_from_str ( string_data r ) ) ) { T _ → {} F _ → {} }
}

// The response as an event stream: a notification event first (the
// client passes over it), then the response, its JSON in two `data:`
// lines (the first ends after the `{`).
@ sse Json resp → String {
    : String note ( string_from `{"jsonrpc":"2.0","method":"notifications/message","params":{"level":"info","data":"working"}}` )
    : String j ( json_stringify resp )
    : String out ( string_from `event: message\r\ndata: ` )
    ( string_push_str out ( string_data note ) )
    ( string_push_str out `\r\n\r\nevent: message\r\ndata: {\r\ndata: ` )
    ( string_push_str out ( string_data ( string_substr j 1 - ( string_len j ) 1 ) ) )
    ( string_push_str out `\r\n\r\n` )
    ^ out
}

// The response as an event stream whose lines end in CR only.
@ sse_cr Json resp → String {
    : String out ( string_from `event: message\rdata: ` )
    ( string_push_str out ( string_data ( json_stringify resp ) ) )
    ( string_push_str out `\r\r` )
    ^ out
}

// The response as an event stream sent in two writes, the first ending
// inside a CRLF (its CR) and the second starting with its LF: one line
// end, not two (an empty line between would end the event at `{`).
@ reply_split TcpConn c Json resp → v {
    : String j ( json_stringify resp )
    : String b1 ( string_from `event: message\r\ndata: {\r` )
    : String b2 ( string_from `\ndata: ` )
    ( string_push_str b2 ( string_data ( string_substr j 1 - ( string_len j ) 1 ) ) )
    ( string_push_str b2 `\r\n\r\n` )
    : String h ( string_from `HTTP/1.1 200 OK\r\nConnection: close\r\nContent-Type: text/event-stream\r\nContent-Length: ` )
    ( string_push_int h + ( string_len b1 ) ( string_len b2 ) )
    ( string_push_str h `\r\n\r\n` )
    ( string_push_str h ( string_data b1 ) )
    ?? ( tcp_write_all c ( bytes_from_str ( string_data h ) ) ) { T _ → {} F _ → {} }
    ( sleep_ms 150 )
    ?? ( tcp_write_all c ( bytes_from_str ( string_data b2 ) ) ) { T _ → {} F _ → {} }
}

// The session the server keeps: `s-<n>`; the `end` tool forgets it (as a
// server that restarted would).
: ~ i g_sess 42

@ sess_id → String {
    : String id ( string_from `s-` )
    ( string_push_int id g_sess )
    ^ id
}

// An event stream whose one event never ends: 17 MiB of data and no
// line end.
@ huge_body → String {
    : ~ String x ( string_from `xxxxxxxxxxxxxxxx` )
    ~ < ( string_len x ) 17825792 { ( string_push_str x ( string_data ( string_clone x ) ) ) }
    : String out ( string_from `data: ` )
    ( string_push_str out ( string_data x ) )
    ^ out
}

// F: the client said stop. `ids`: the request ids of this session, as
// they came.
@ serve_one TcpConn c inout String ids → b {
    : HttpIn rq ( read_request c )
    : b endless ( string_contains . rq head `post /endless ` )
    : String auth ( header_of . rq head `authorization` )
    ? == 0 ( nurl_str_eq ( string_data auth ) `bearer t0k` ) {
        ( reply c `401 Unauthorized` `` `application/json` `{}` )
        ^ T
    } {}
    : Json req ?? ( json_parse ( string_data . rq body ) ) {
        T j → j
        F _ → {
            ( reply c `400 Bad Request` `` `application/json` `{}` )
            ^ T
        }
    }
    : String m ( str_at req `method` )
    ? != 0 ( nurl_str_eq ( string_data m ) `stop` ) {
        ( reply c `202 Accepted` `` `application/json` `` )
        ^ F
    } {}
    ? != 0 ( nurl_str_eq ( string_data m ) `initialize` ) {
        : String j ( json_stringify ( response req ( init_result `web` ) ) )
        : String hs ( string_from `Mcp-Session-Id: ` )
        ( string_push_str hs ( string_data ( sess_id ) ) )
        ( string_push_str hs `\r\n` )
        ( reply c `200 OK` ( string_data hs ) `application/json` ( string_data j ) )
        ^ T
    } {}
    // every request after initialize: the session, and the version agreed
    : b in_session & != 0 ( nurl_str_eq ( string_data ( header_of . rq head `mcp-session-id` ) ) ( string_data ( sess_id ) ) ) != 0 ( nurl_str_eq ( string_data ( header_of . rq head `mcp-protocol-version` ) ) `2025-06-18` )
    ? ! in_session {
        ( reply c `404 Not Found` `` `application/json` `{}` )
        ^ T
    } {}
    ? ! ( json_obj_has req `id` ) {
        ( reply c `202 Accepted` `` `application/json` `` )
        ^ T
    } {}
    ? > ( string_len ids ) 0 { ( string_push_char ids 32 ) } {}
    ( string_push_str ids ( string_data ( json_stringify ?? ( json_obj_get req `id` ) { T v → ( json_clone v ) F → ( json_null ) } ) ) )
    ? != 0 ( nurl_str_eq ( string_data ( str_at req `params.name` ) ) `huge` ) {
        ( reply c `200 OK` `` `text/event-stream` ( string_data ( huge_body ) ) )
        ^ T
    } {}
    : ~ Json res ( json_obj_new )
    ? != 0 ( nurl_str_eq ( string_data m ) `tools/list` ) {
        : Json ts ( json_arr_new )
        ? endless {
            ( json_arr_push ts ( tool_def `again` ) )
            ( json_obj_set res `nextCursor` ( json_str_lit `more` ) )
        } {
            ? == 0 ( nurl_str_eq ( string_data ( str_at req `params.cursor` ) ) `p2` ) {
                ( json_arr_push ts ( tool_def `echo` ) )
                ( json_obj_set res `nextCursor` ( json_str_lit `p2` ) )
            } {
                ( json_arr_push ts ( tool_def `fail` ) )
            }
        }
        ( json_obj_set res `tools` ts )
    } {
        : String tool ( str_at req `params.name` )
        ? != 0 ( nurl_str_eq ( string_data tool ) `echo` ) {
            : String t ( string_from `web:` )
            ( string_push_str t ( string_data ( str_at req `params.arguments.text` ) ) )
            = res ( text_result ( string_data t ) F )
        } {
            ? != 0 ( nurl_str_eq ( string_data tool ) `end` ) {
                = g_sess + g_sess 1
                = ids ( string_new )
                = res ( text_result `the session is over` F )
            } {
                ? != 0 ( nurl_str_eq ( string_data tool ) `ids` ) {
                    = res ( text_result ( string_data ids ) F )
                } {
                    ? != 0 ( nurl_str_eq ( string_data tool ) `cr` ) {
                        ( reply c `200 OK` `` `text/event-stream` ( string_data ( sse_cr ( response req ( text_result `cr-only` F ) ) ) ) )
                        ^ T
                    } {}
                    ? != 0 ( nurl_str_eq ( string_data tool ) `split` ) {
                        ( reply_split c ( response req ( text_result `split crlf` F ) ) )
                        ^ T
                    } {}
                    = res ( text_result `it failed on purpose` T )
                }
            }
        }
    }
    : String body ( sse ( response req res ) )
    ( reply c `200 OK` `` `text/event-stream` ( string_data body ) )
    ^ T
}

// The client's requests, one connection each, until it says stop. (A
// request that does not come within 5 s ends the thread too, so a client
// that gives up early fails the golden rather than hanging the run.)
@ serve TcpListener l → v {
    : ~ b go T
    : ~ String ids ( string_new )
    ~ go {
        ? <= ( tcp_listener_pending l 5000 ) 0 { = go F } {
            ?? ( tcp_accept l ) {
                T c → {
                    = go ( serve_one c ids )
                    ( tcp_close_conn c )
                }
                F _ → { = go F }
            }
        }
    }
}

// ── the client ──────────────────────────────────────────────────────

@ entry s text → Json {
    ?? ( json_parse text ) { T j → { ^ j } F _ → {} }
    ^ ( json_null )
}

@ show_tools McpConn c s tag → v {
    : String names ( string_new )
    ?? ( mcp_conn_tools c ) {
        T ts → {
            : ~ i k 0
            ~ < k ( vec_len [Json] ts ) {
                ? > k 0 { ( string_push_str names `,` ) } {}
                ( string_push_str names ( string_data ( str_at ( vec_at [Json] ts k ) `name` ) ) )
                = k + k 1
            }
        }
        F e → { ( string_push_str names ( string_data . e msg ) ) }
    }
    ( label tag ( string_data names ) )
}

@ kind_of McpConnErr e → s {
    ? ( mcp_conn_err_expired e ) { ^ `expired` } {}
    ? ( mcp_conn_err_unknown e ) { ^ `unknown` } {}
    ^ `failed`
}

// A call that fails: how (failed, expired, unknown), and why.
@ show_fail McpConn c s tag s tool → v {
    ?? ( mcp_conn_call c tool ( json_obj_new ) ) {
        T _r → { ( label tag `answered` ) }
        F e → {
            : String m ( string_from ( kind_of e ) )
            ( string_push_str m `: ` )
            ( string_push_str m ( string_data . e msg ) )
            ( label tag ( string_data m ) )
        }
    }
}

@ show_call McpConn c s tag s tool s text → v {
    : Json args ( json_obj_new )
    ( json_obj_set args `text` ( json_str_lit text ) )
    ?? ( mcp_conn_call c tool args ) {
        T r → {
            : McpText t ( mcp_result_text r )
            : String out ( string_from ? . t err `error: ` `` )
            ( string_push_str out ( string_data . t text ) )
            ( label tag ( string_data out ) )
        }
        F e → { ( label tag ( string_data . e msg ) ) }
    }
}

@ show_open_err s tag s text → v {
    : ~ String warn ( string_new )
    ?? ( mcp_conn_open ( entry text ) `mcp_conn_test` `1.0.0` warn ) {
        T _c → { ( label tag `opened` ) }
        F e → { ( label tag ( string_data e ) ) }
    }
}

@ stdio_case String self → v {
    : Json args ( json_arr_new )
    ( json_arr_push args ( json_str_lit `--mcp-stdio` ) )
    : Json env ( json_obj_new )
    ( json_obj_set env `MCP_CONN_MARK` ( json_str_lit `m-7` ) )
    // a name shaped like one of env(1)'s options is a name: were it read
    // as GNU env's --chdir, the server would not start
    ( json_obj_set env `--chdir` ( json_str_lit `/nonexistent-mcp-conn-dir` ) )
    : Json ent ( json_obj_new )
    ( json_obj_set ent `command` ( json_str_lit ( string_data self ) ) )
    ( json_obj_set ent `args` args )
    ( json_obj_set ent `env` env )
    ( label `stdio_check` ( string_data ( mcp_entry_check ent ) ) )
    : ~ String warn ( string_new )
    ?? ( mcp_conn_open ent `mcp_conn_test` `1.0.0` warn ) {
        T c → {
            ( label `stdio_alive` ( yn ( mcp_conn_alive c ) ) )
            ( show_tools c `stdio_tools` )
            ( show_call c `stdio_echo` `echo` `hi` )
            ( show_call ( mcp_conn_share c ) `stdio_shared` `echo` `again` )
            ( show_call c `stdio_unknown` `nope` `x` )
            // request ids: one sequence for the client and its copies
            ( show_call c `stdio_ids` `ids` `x` )
            // the environment: seen by the server, or (no env(1)) said
            : String seen ?? ( mcp_conn_call c `mark` ( json_obj_new ) ) {
                T r → . ( mcp_result_text r ) text
                F e → . e msg
            }
            : b env_ok | != 0 ( nurl_str_eq ( string_data seen ) `m-7` ) & > ( string_len warn ) 0 != 0 ( nurl_str_eq ( string_data seen ) `(none)` )
            ( label `env` ( yn env_ok ) )
            // a program that exits before it answers: what it did is not
            // known, and it no longer runs
            ( show_fail c `stdio_exit` `exit` )
            ( label `stdio_alive_after` ( yn ( mcp_conn_alive c ) ) )
        }
        F e → { ( label `stdio_open` ( string_data e ) ) }
    }
    // a program that ends between two calls is seen to have ended before
    // the next is sent (no read has met its closed output yet)
    ?? ( mcp_conn_open ent `mcp_conn_test` `1.0.0` warn ) {
        T c → {
            : String said ?? ( mcp_conn_call c `bye` ( json_obj_new ) ) {
                T r → . ( mcp_result_text r ) text
                F e → . e msg
            }
            ( label `stdio_bye` ( string_data said ) )
            : ~ i k 0
            ~ & < k 100 ( mcp_conn_alive c ) {
                ( sleep_ms 20 )
                = k + k 1
            }
            ( label `stdio_ended_between_calls` ( yn ! ( mcp_conn_alive c ) ) )
        }
        F e → { ( label `stdio_open2` ( string_data e ) ) }
    }
}

@ http_case → v {
    : !TcpListener NetErr lr ( tcp_listen `127.0.0.1` 19061 )
    ?? lr {
        T l → {
            : ( @ v ) server \ → v { ( serve l ) }
            : !Thread ThreadErr st ( thread_spawn server )
            ?? st {
                T t → {
                    : Json ent ( entry `{"url":"http://127.0.0.1:19061/mcp","headers":{"Authorization":"Bearer t0k"}}` )
                    ( label `http_line` ( string_data ( mcp_entry_line ent ) ) )
                    : ~ String warn ( string_new )
                    ?? ( mcp_conn_open ent `mcp_conn_test` `1.0.0` warn ) {
                        T c → {
                            ( label `http_alive` ( yn ( mcp_conn_alive c ) ) )
                            ( show_tools c `http_tools` )
                            ( show_call c `http_echo` `echo` `hey` )
                            ( show_call ( mcp_conn_share c ) `http_shared` `echo` `twice` )
                            ( show_call c `http_fail` `fail` `x` )
                            ( show_call c `http_sse_cr` `cr` `x` )
                            ( show_call c `http_sse_split_crlf` `split` `x` )
                            // (the copy's request took the next id too)
                            ( show_call c `http_ids` `ids` `x` )
                            ( show_fail c `http_huge` `huge` )
                            // the server forgets the session: expired, and a
                            // new open is a new session
                            ( show_call c `http_end` `end` `x` )
                            ( show_fail c `http_after_end` `echo` )
                        }
                        F e → { ( label `http_open` ( string_data e ) ) }
                    }
                    ?? ( mcp_conn_open ent `mcp_conn_test` `1.0.0` warn ) {
                        T c2 → { ( show_call c2 `http_new_session` `echo` `back` ) }
                        F e → { ( label `http_reopen` ( string_data e ) ) }
                    }
                    : Json ent2 ( entry `{"url":"http://127.0.0.1:19061/endless","headers":{"Authorization":"Bearer t0k"}}` )
                    ?? ( mcp_conn_open ent2 `mcp_conn_test` `1.0.0` warn ) {
                        T c3 → { ( show_tools c3 `http_endless` ) }
                        F e → { ( label `http_endless_open` ( string_data e ) ) }
                    }
                    ( show_open_err `http_bad_token` `{"url":"http://127.0.0.1:19061/mcp","headers":{"Authorization":"Bearer nope"}}` )
                    : !Response HttpErr _s ( http_request `POST` `http://127.0.0.1:19061/mcp` `{"jsonrpc":"2.0","method":"stop"}` `Authorization: Bearer t0k\r\nContent-Type: application/json\r\n` )
                    ( thread_join t )
                }
                F _ → { ( label `thread` `FAIL` ) }
            }
            ( tcp_close_listener l )
        }
        F e → { ( label `listen` ( net_err_name e ) ) }
    }
}

// {"url": url, "headers": {name: value}}
@ hdr_entry s url s name s value → Json {
    : Json e ( json_obj_new )
    : b _1 ( json_obj_set e `url` ( json_str_lit url ) )
    : Json h ( json_obj_new )
    : b _2 ( json_obj_set h name ( json_str_lit value ) )
    : b _3 ( json_obj_set e `headers` h )
    ^ e
}

// `a` with the bytes of `b` (ints) after it.
@ with_bytes s a ( Vec i ) b → String {
    : ~ String out ( string_from a )
    : ~ i k 0
    ~ < k ( vec_len [i] b ) {
        ( string_push_char out ( vec_at [i] b k ) )
        = k + k 1
    }
    ^ out
}

@ bytes3 i a i b i c → ( Vec i ) {
    : ~ ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v a )
    ? >= b 0 { ( vec_push [i] v b ) } {}
    ? >= c 0 { ( vec_push [i] v c ) } {}
    ^ v
}

// What a terminal would be handed: ESC, a C1 CSI, a bidi override in
// the command, its arguments and its environment's names and values.
@ hostile_case → v {

    : String key ( with_bytes `K` ( bytes3 27 91 50 ) )
    : String csi ( with_bytes `v` ( bytes3 194 155 -1 ) )
    : String rlo ( with_bytes `run` ( bytes3 226 128 174 ) )
    : Json e ( json_obj_new )
    : b _1 ( json_obj_set e `command` ( json_str_lit ( string_data rlo ) ) )
    : Json a ( json_arr_new )
    : b _2 ( json_arr_push a ( json_str_lit ( string_data ( with_bytes `x` ( bytes3 27 10 13 ) ) ) ) )
    : b _3 ( json_obj_set e `args` a )
    : Json env ( json_obj_new )
    : b _4 ( json_obj_set env ( string_data key ) ( json_str_lit ( string_data csi ) ) )
    : b _5 ( json_obj_set e `env` env )
    ( nurl_print `entry_text_hostile:\n` )
    ( nurl_print ( string_data ( mcp_entry_text e `  ` ) ) )
    ( nurl_print `\n` )
    ( label `entry_line_hostile` ( string_data ( mcp_entry_line e ) ) )
    : Json u ( hdr_entry `https://mcp.example.com/mcp` ( string_data ( with_bytes `X-` ( bytes3 27 -1 -1 ) ) ) `v` )
    ( label `hostile_header_name` ( string_data ( mcp_entry_check u ) ) )
}

@ main → i {
    : String mode ( env_arg 1 )
    ? != 0 ( nurl_str_eq ( string_data mode ) `--mcp-stdio` ) { ^ ( child_serve ) } {}
    ( stdio_case ( env_arg 0 ) )
    ( http_case )
    ( show_open_err `missing_program` `{"command":"/nonexistent/mcp-server-nowhere"}` )
    ( label `neither` ( string_data ( mcp_entry_check ( entry `{"args":["x"]}` ) ) ) )
    // a credential crosses the network only encrypted
    ( label `plain_remote_token` ( string_data ( mcp_entry_check ( entry `{"url":"http://mcp.example.com/mcp","headers":{"Authorization":"Bearer x"}}` ) ) ) )
    ( label `plain_remote_key` ( string_data ( mcp_entry_check ( entry `{"url":"http://10.0.0.2:8080/mcp","headers":{"X-Api-Key":"x"}}` ) ) ) )
    ( label `plain_lookalike` ( string_data ( mcp_entry_check ( entry `{"url":"http://127.0.0.1.example.com/mcp","headers":{"Cookie":"a=b"}}` ) ) ) )
    ( label `plain_userinfo` ( string_data ( mcp_entry_check ( entry `{"url":"http://me:pw@mcp.example.com/mcp"}` ) ) ) )
    ( label `plain_remote_open` ( yn == 0 ( string_len ( mcp_entry_check ( entry `{"url":"http://mcp.example.com/mcp","headers":{"Accept-Language":"fi"}}` ) ) ) ) )
    ( label `plain_local` ( yn == 0 ( string_len ( mcp_entry_check ( entry `{"url":"http://localhost:9/mcp","headers":{"Authorization":"Bearer x"}}` ) ) ) ) )
    ( label `plain_v6_local` ( yn == 0 ( string_len ( mcp_entry_check ( entry `{"url":"http://[::1]:9/mcp","headers":{"Authorization":"Bearer x"}}` ) ) ) ) )
    ( label `https_remote` ( yn == 0 ( string_len ( mcp_entry_check ( entry `{"url":"https://mcp.example.com/mcp","headers":{"Authorization":"Bearer x"}}` ) ) ) ) )
    // (a credential in the query string is not recognised: it goes as given)
    ( label `plain_query_token_not_seen` ( yn == 0 ( string_len ( mcp_entry_check ( entry `{"url":"http://mcp.example.com/mcp?token=secret"}` ) ) ) ) )
    // a header value cannot end its line and start a header of its own
    : String inj ( with_bytes `ok` ( bytes3 13 10 -1 ) )
    : String inj2 ( string_clone inj )
    ( string_push_str inj2 `Authorization: Bearer x` )
    ( label `header_crlf` ( string_data ( mcp_entry_check ( hdr_entry `https://mcp.example.com/mcp` `X-Test` ( string_data inj2 ) ) ) ) )
    ( label `header_name_space` ( string_data ( mcp_entry_check ( hdr_entry `https://mcp.example.com/mcp` `X Test` `v` ) ) ) )
    ( label `header_ok_https` ( yn == 0 ( string_len ( mcp_entry_check ( hdr_entry `https://mcp.example.com/mcp` `Authorization` `Bearer x` ) ) ) ) )
    ( label `env_name_eq` ( string_data ( mcp_entry_check ( entry `{"command":"x","env":{"A=B":"c"}}` ) ) ) )
    ( hostile_case )
    ( nurl_print `entry_text:\n` )
    ( nurl_print ( string_data ( mcp_entry_text ( entry `{"command":"nurl-mcp","args":["--root","a b","x\"y"],"env":{"PATH":"./bin","K":"v"}}` ) `  ` ) ) )
    ( nurl_print `\n` )
    ( nurl_print ( string_data ( mcp_entry_text ( entry `{"url":"https://mcp.example.com/mcp","headers":{"Authorization":"Bearer x"}}` ) `  ` ) ) )
    ( nurl_print `\n` )
    ^ 0
}
