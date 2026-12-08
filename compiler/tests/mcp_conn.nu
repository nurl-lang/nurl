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
//   3. what a user is told: a wrong token (HTTP 401), a program that is
//      not there, an entry that is neither.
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

@ child_answer Json req → v {
    ? ! ( json_obj_has req `id` ) { ^ } {}
    : String m ( str_at req `method` )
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
                    = res ( text_result `no such tool` T )
                }
            }
        }
    }
    : String line ( json_stringify ( response req res ) )
    ( nurl_print ( string_data line ) )
    ( nurl_print `\n` )
    ( flush )
}

@ child_serve → i {
    : ~ b go T
    ~ go {
        : String l ( read_line )
        ? == ( string_len l ) 0 {
            ? ( stdin_eof ) { = go F } {}
        } {
            ?? ( json_parse ( string_data l ) ) {
                T req → { ( child_answer req ) }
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

@ serve_one TcpConn c → v {
    : HttpIn rq ( read_request c )
    : String auth ( header_of . rq head `authorization` )
    ? == 0 ( nurl_str_eq ( string_data auth ) `bearer t0k` ) {
        ( reply c `401 Unauthorized` `` `application/json` `{}` )
        ^
    } {}
    : Json req ?? ( json_parse ( string_data . rq body ) ) {
        T j → j
        F _ → {
            ( reply c `400 Bad Request` `` `application/json` `{}` )
            ^
        }
    }
    : String m ( str_at req `method` )
    ? != 0 ( nurl_str_eq ( string_data m ) `initialize` ) {
        : String j ( json_stringify ( response req ( init_result `web` ) ) )
        ( reply c `200 OK` `Mcp-Session-Id: s-42\r\n` `application/json` ( string_data j ) )
        ^
    } {}
    // every request after initialize: the session, and the version agreed
    : b in_session & != 0 ( nurl_str_eq ( string_data ( header_of . rq head `mcp-session-id` ) ) `s-42` ) != 0 ( nurl_str_eq ( string_data ( header_of . rq head `mcp-protocol-version` ) ) `2025-06-18` )
    ? ! in_session {
        ( reply c `404 Not Found` `` `application/json` `{}` )
        ^
    } {}
    ? ! ( json_obj_has req `id` ) {
        ( reply c `202 Accepted` `` `application/json` `` )
        ^
    } {}
    : ~ Json res ( json_obj_new )
    ? != 0 ( nurl_str_eq ( string_data m ) `tools/list` ) {
        : Json ts ( json_arr_new )
        ? == 0 ( nurl_str_eq ( string_data ( str_at req `params.cursor` ) ) `p2` ) {
            ( json_arr_push ts ( tool_def `echo` ) )
            ( json_obj_set res `nextCursor` ( json_str_lit `p2` ) )
        } {
            ( json_arr_push ts ( tool_def `fail` ) )
        }
        ( json_obj_set res `tools` ts )
    } {
        : String tool ( str_at req `params.name` )
        ? != 0 ( nurl_str_eq ( string_data tool ) `echo` ) {
            : String t ( string_from `web:` )
            ( string_push_str t ( string_data ( str_at req `params.arguments.text` ) ) )
            = res ( text_result ( string_data t ) F )
        } {
            = res ( text_result `it failed on purpose` T )
        }
    }
    : String body ( sse ( response req res ) )
    ( reply c `200 OK` `` `text/event-stream` ( string_data body ) )
}

// The client's requests, one connection each: the open's two, two pages
// of tools, three calls, and the open with the wrong token. (A request
// that does not come ends the thread after 5 s, so a client that gives up
// early fails the golden rather than hanging the run.)
@ serve TcpListener l → v {
    : ~ i left 8
    : ~ b go T
    ~ & go > left 0 {
        = left - left 1
        ? <= ( tcp_listener_pending l 5000 ) 0 { = go F } {
            ?? ( tcp_accept l ) {
                T c → {
                    ( serve_one c )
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
        F e → { ( string_push_str names ( string_data e ) ) }
    }
    ( label tag ( string_data names ) )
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
        F e → { ( label tag ( string_data e ) ) }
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
            // the environment: seen by the server, or (no env(1)) said
            : String seen ?? ( mcp_conn_call c `mark` ( json_obj_new ) ) {
                T r → . ( mcp_result_text r ) text
                F e → e
            }
            : b env_ok | != 0 ( nurl_str_eq ( string_data seen ) `m-7` ) & > ( string_len warn ) 0 != 0 ( nurl_str_eq ( string_data seen ) `(none)` )
            ( label `env` ( yn env_ok ) )
        }
        F e → { ( label `stdio_open` ( string_data e ) ) }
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
                        }
                        F e → { ( label `http_open` ( string_data e ) ) }
                    }
                    ( show_open_err `http_bad_token` `{"url":"http://127.0.0.1:19061/mcp","headers":{"Authorization":"Bearer nope"}}` )
                    ( thread_join t )
                }
                F _ → { ( label `thread` `FAIL` ) }
            }
            ( tcp_close_listener l )
        }
        F e → { ( label `listen` ( net_err_name e ) ) }
    }
}

@ main → i {
    : String mode ( env_arg 1 )
    ? != 0 ( nurl_str_eq ( string_data mode ) `--mcp-stdio` ) { ^ ( child_serve ) } {}
    ( stdio_case ( env_arg 0 ) )
    ( http_case )
    ( show_open_err `missing_program` `{"command":"/nonexistent/mcp-server-nowhere"}` )
    ( label `neither` ( string_data ( mcp_entry_check ( entry `{"args":["x"]}` ) ) ) )
    ^ 0
}
