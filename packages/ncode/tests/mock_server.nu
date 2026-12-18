// tests/mock_server.nu — a scripted OpenAI-compatible chat server for
// ncode's tests. It answers POST /v1/chat/completions by the number of
// tool results the conversation already holds, so one run of ncode walks
// a fixed script of tool calls; each request's messages are appended to
// the --log file, one JSON line per request, for the test to inspect.
//
//   mock_server --port N --log FILE [--plain] [--mcp] [--image] [--no-images] [--flaky] [--ctx BYTES] [--sumctx BYTES] [--window N] [--hold MS]
//
// --image: the script is one read_file of pic.png, then the answer.
// --no-images: a request with an image part in it is refused with 400, as
// a server whose model does not take images refuses it.
//
// GET /v1/models lists two models (for the setup wizard), and with
// --window a third, `mock`, whose context_length is N.
// --hold: every request is logged, then answered MS later (a turn to stop
// part way).
//
// The context (ncode's compressing): a request that asks for a summary
// ("Write a summary of this conversation…") is answered, whole, with
// "SUMMARY TOOLS=k" (usage: 50 prompt, 5 completion tokens) — unless
// --sumctx BYTES is given and its messages are longer: it is refused as
// too long, like any other — k the tool results seen so far, which the script
// goes on counting from once the summary is the system prompt's. With
// --ctx, any other request whose messages are longer than BYTES (as
// JSON) is refused with 400 "prompt is longer than the model's context".
//
// Replies stream as server-sent events, each tool call's arguments split
// across two events (as real servers send them); --plain answers whole
// JSON replies instead, as a server that does not stream does.

$ `stdlib/std/time.nu`
$ `stdlib/std/args.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/ext/json.nu`
$ `../../http/src/http.nu`
$ `stdlib/std/thread.nu`

@ __seen0 → ( Locked i ) { ^ ( locked_new [i] 0 ) }

// The tool results the last ordinary request carried: a summary whose
// request left the earliest turns out still knows them (the mock's script
// goes on from there, as a model would from its summary).
: ( Locked i ) g_seen ( __seen0 )

// A string field of `j` (`k`), or of its `function` object (`fk`), read
// in place; "" when absent.
@ jstr Json j s k → s {
    ?? ( json_obj_get j k ) { T v → { ^ ( json_as_str v ) } F → {} }
    ^ ``
}

@ fstr Json c s fk → s {
    ?? ( json_obj_get c `function` ) {
        T f → { ?? ( json_obj_get f fk ) { T v → { ^ ( json_as_str v ) } F → {} } }
        F → {}
    }
    ^ ``
}

// The script: what the model "says" after `n` tool results. With --mcp
// it calls the echo tool of tests/mcp_echo.nu, then answers.
@ script i n b mcp → Json {
    : Json calls ( json_arr_new )
    ? mcp {
        ? == n 0 { ( json_arr_push calls ( call `m1` `mcp__echo__echo` `{"text": "ping"}` ) ) } {}
        ^ calls
    } {}
    ? == n 0 {
        ( json_arr_push calls ( call `c1` `write_file` `{"path": "out/a.txt", "content": "one\\ntwo\\n"}` ) )
        ( json_arr_push calls ( call `c2` `run_command` `{"command": "echo hello from the shell"}` ) )
    } {}
    ? == n 2 { ( json_arr_push calls ( call `c3` `edit_file` `{"path": "out/a.txt", "old_string": "two", "new_string": "three"}` ) ) } {}
    ? == n 3 {
        ( json_arr_push calls ( call `c4` `read_file` `{"path": "out/a.txt"}` ) )
        ( json_arr_push calls ( call `c5` `search` `{"pattern": "th+ree", "path": "out"}` ) )
        ( json_arr_push calls ( call `c6` `no_such_tool` `{}` ) )
    } {}
    ^ calls
}

// --image's script: read the picture, then answer.
@ image_script i n → Json {
    : Json calls ( json_arr_new )
    ? == n 0 { ( json_arr_push calls ( call `i1` `read_file` `{"path": "pic.png"}` ) ) } {}
    ^ calls
}

@ call s id s name s args → Json {
    : Json f ( json_obj_new )
    ( json_obj_set f `name` ( json_str_lit name ) )
    ( json_obj_set f `arguments` ( json_str_lit args ) )
    : Json c ( json_obj_new )
    ( json_obj_set c `id` ( json_str_lit id ) )
    ( json_obj_set c `type` ( json_str_lit `function` ) )
    ( json_obj_set c `function` f )
    ^ c
}

@ event inout String out Json d → v {
    ( string_push_str out `data: ` )
    ( string_push_str out ( string_data ( json_stringify d ) ) )
    ( string_push_str out `\n\n` )
}

@ delta Json d → Json {
    : Json ch ( json_obj_new )
    ( json_obj_set ch `index` ( json_int 0 ) )
    ( json_obj_set ch `delta` d )
    : Json chs ( json_arr_new )
    ( json_arr_push chs ch )
    : Json e ( json_obj_new )
    ( json_obj_set e `choices` chs )
    ^ e
}

@ finish s why → Json {
    : Json ch ( json_obj_new )
    ( json_obj_set ch `index` ( json_int 0 ) )
    ( json_obj_set ch `delta` ( json_obj_new ) )
    ( json_obj_set ch `finish_reason` ( json_str_lit why ) )
    : Json chs ( json_arr_new )
    ( json_arr_push chs ch )
    : Json e ( json_obj_new )
    ( json_obj_set e `choices` chs )
    ^ e
}

// The reply as an event stream: reasoning, then the calls (each split in
// two) or the answer, then usage and [DONE].
@ sse Json calls → String {
    : ~ String out ( string_new )
    : Json r0 ( json_obj_new )
    ( json_obj_set r0 `role` ( json_str_lit `assistant` ) )
    ( json_obj_set r0 `reasoning_content` ( json_str_lit `planning the next step` ) )
    ( event out ( delta r0 ) )
    : i n ( json_arr_len calls )
    ? > n 0 {
        : ~ i k 0
        ~ < k n {
            ?? ( json_arr_get calls k ) {
                T c → {
                    : String args ( string_from ( fstr c `arguments` ) )
                    : i half / ( string_len args ) 2
                    : Json f1 ( json_obj_new )
                    ( json_obj_set f1 `name` ( json_str_lit ( fstr c `name` ) ) )
                    ( json_obj_set f1 `arguments` ( json_str_lit ( string_data ( string_substr args 0 half ) ) ) )
                    : Json t1 ( json_obj_new )
                    ( json_obj_set t1 `index` ( json_int k ) )
                    ( json_obj_set t1 `id` ( json_str_lit ( jstr c `id` ) ) )
                    ( json_obj_set t1 `type` ( json_str_lit `function` ) )
                    ( json_obj_set t1 `function` f1 )
                    : Json a1 ( json_arr_new )
                    ( json_arr_push a1 t1 )
                    : Json d1 ( json_obj_new )
                    ( json_obj_set d1 `tool_calls` a1 )
                    ( event out ( delta d1 ) )
                    : Json f2 ( json_obj_new )
                    ( json_obj_set f2 `arguments` ( json_str_lit ( string_data ( string_substr args half - ( string_len args ) half ) ) ) )
                    : Json t2 ( json_obj_new )
                    ( json_obj_set t2 `index` ( json_int k ) )
                    ( json_obj_set t2 `function` f2 )
                    : Json a2 ( json_arr_new )
                    ( json_arr_push a2 t2 )
                    : Json d2 ( json_obj_new )
                    ( json_obj_set d2 `tool_calls` a2 )
                    ( event out ( delta d2 ) )
                }
                F → {}
            }
            = k + k 1
        }
        ( event out ( finish `tool_calls` ) )
    } {
        : Json t ( json_obj_new )
        ( json_obj_set t `content` ( json_str_lit `\n\nAll done: ` ) )
        ( event out ( delta t ) )
        : Json t2 ( json_obj_new )
        ( json_obj_set t2 `content` ( json_str_lit `out/a.txt now ends with three.` ) )
        ( event out ( delta t2 ) )
        ( event out ( finish `stop` ) )
    }
    : Json u ( json_obj_new )
    ( json_obj_set u `prompt_tokens` ( json_int 100 ) )
    ( json_obj_set u `completion_tokens` ( json_int 10 ) )
    : Json ue ( json_obj_new )
    ( json_obj_set ue `choices` ( json_arr_new ) )
    ( json_obj_set ue `usage` u )
    ( event out ue )
    ( string_push_str out `data: [DONE]\n\n` )
    ^ out
}

// The reply whole, as a server that does not stream sends it.
@ plain Json calls → String {
    : Json m ( json_obj_new )
    ( json_obj_set m `role` ( json_str_lit `assistant` ) )
    : b any > ( json_arr_len calls ) 0
    ? any { ( json_obj_set m `tool_calls` calls ) } { ( json_obj_set m `content` ( json_str_lit `All done: out/a.txt now ends with three.` ) ) }
    : Json ch ( json_obj_new )
    ( json_obj_set ch `index` ( json_int 0 ) )
    ( json_obj_set ch `message` m )
    ( json_obj_set ch `finish_reason` ( json_str_lit ? any `tool_calls` `stop` ) )
    : Json chs ( json_arr_new )
    ( json_arr_push chs ch )
    : Json r ( json_obj_new )
    ( json_obj_set r `choices` chs )
    ^ ( json_stringify r )
}

@ h_chat HttpRequest req Params p s log b plain_reply b mcp b flaky i ctx i sumctx b image b no_images i hold → HttpResponse {
    // --flaky: the first request gets a 503 (and the log a line saying so)
    ? & flaky ! ( file_exists log ) {
        ( append_file log `503\n` )
        ^ ( response_text 503 `{"error":{"message":"overloaded, try again"}}` )
    } {}
    : Json body ?? ( json_parse_bytes . req body ) {
        T j → j
        F _ → { ^ ( response_text 400 `{"error":{"message":"bad json"}}` ) }
    }
    : ~ i tools 0
    : ~ b summary F
    : ~ i size 0
    ?? ( json_obj_get body `messages` ) {
        T ms → {
            : String all ( json_stringify ms )
            = size ( string_len all )
            ( append_file log ( string_data all ) )
            ( append_file log `\n` )
            ? > hold 0 { ( sleep_ms hold ) } {}
            : ~ i k 0
            ~ < k ( json_arr_len ms ) {
                ?? ( json_arr_get ms k ) {
                    T m → {
                        : s role ( jstr m `role` )
                        : s content ( jstr m `content` )
                        ? != 0 ( nurl_str_eq role `tool` ) { = tools + tools 1 } {}
                        // after a compression: the count the summary carries
                        : i at ( nurl_str_find content `SUMMARY TOOLS=` )
                        ? & != 0 ( nurl_str_eq role `system` ) >= at 0 {
                            : String rest ( string_from content )
                            : String num ( string_substr rest + at 14 1 )
                            ?? ( string_to_int num ) { T x → { = tools + tools x } F _ → {} }
                        } {}
                        ? & != 0 ( nurl_str_eq role `user` ) == 0 ( nurl_str_find content `Write a summary of this conversation` ) { = summary T } {}
                    }
                    F → {}
                }
                = k + k 1
            }
        }
        F → {}
    }
    ? & & summary > sumctx 0 > size sumctx {
        ^ ( response_text 400 `{"error":{"message":"prompt is longer than the model's context","code":"context_length_exceeded"}}` )
    } {}
    ? summary {
        : i seen ( locked_take [i] g_seen )
        ( locked_restore [i] g_seen seen )
        ? > seen tools { = tools seen } {}
        : String txt ( string_from `SUMMARY TOOLS=` )
        ( string_push_int txt tools )
        : Json m ( json_obj_new )
        ( json_obj_set m `role` ( json_str_lit `assistant` ) )
        ( json_obj_set m `content` ( json_str_lit ( string_data txt ) ) )
        : Json ch ( json_obj_new )
        ( json_obj_set ch `index` ( json_int 0 ) )
        ( json_obj_set ch `message` m )
        ( json_obj_set ch `finish_reason` ( json_str_lit `stop` ) )
        : Json chs ( json_arr_new )
        ( json_arr_push chs ch )
        : Json rr ( json_obj_new )
        ( json_obj_set rr `choices` chs )
        : Json su ( json_obj_new )
        ( json_obj_set su `prompt_tokens` ( json_int 50 ) )
        ( json_obj_set su `completion_tokens` ( json_int 5 ) )
        ( json_obj_set rr `usage` su )
        : HttpResponse sr ( response_new 200 )
        ( response_set_header sr `Content-Type` `application/json` )
        ( response_set_body_str sr ( string_data ( json_stringify rr ) ) )
        ^ sr
    } {}
    // (a request refused as too long carries them too)
    : i _s ( locked_take [i] g_seen )
    ( locked_restore [i] g_seen tools )
    ? & > ctx 0 > size ctx {
        ^ ( response_text 400 `{"error":{"message":"prompt is longer than the model's context","code":"context_length_exceeded"}}` )
    } {}
    ? no_images {
        ?? ( json_obj_get body `messages` ) {
            T ms → {
                ? >= ( nurl_str_find ( string_data ( json_stringify ms ) ) `"image_url"` ) 0 {
                    ^ ( response_text 400 `{"error":{"message":"this model cannot see images"}}` )
                } {}
            }
            F → {}
        }
    } {}
    : Json calls ? image ( image_script tools ) ( script tools mcp )
    : HttpResponse r ( response_new 200 )
    ? plain_reply {
        ( response_set_header r `Content-Type` `application/json` )
        ( response_set_body_str r ( string_data ( plain calls ) ) )
    } {
        ( response_set_header r `Content-Type` `text/event-stream` )
        ( response_set_body_str r ( string_data ( sse calls ) ) )
    }
    ^ r
}

@ main → i {
    : ArgParser ap ( args_new `mock_server` `scripted OpenAI-compatible server for ncode tests` )
    ( args_opt ap `port` 112 `N` `bind port on 127.0.0.1` )
    ( args_opt ap `log` 108 `FILE` `append each request's messages here` )
    ( args_flag ap `plain` 0 `answer whole JSON replies, not event streams` )
    ( args_flag ap `mcp` 0 `call the echo tool of tests/mcp_echo.nu instead` )
    ( args_flag ap `flaky` 0 `answer the first request with 503` )
    ( args_flag ap `image` 0 `the script reads pic.png, then answers` )
    ( args_flag ap `no-images` 0 `refuse requests with an image part (400)` )
    ( args_opt ap `ctx` 0 `BYTES` `refuse requests whose messages are longer (the context is full)` )
    ( args_opt ap `sumctx` 0 `BYTES` `refuse summary requests whose messages are longer` )
    ( args_opt ap `window` 0 `N` `list a model "mock" with context_length N` )
    ( args_opt ap `hold` 0 `MS` `answer each request MS after it came` )
    ? ( args_parse_argv ap ) {} { ^ 2 }
    : ~ i port 0
    ?? ( args_value ap `port` ) { T v → { ?? ( string_to_int v ) { T x → { = port x } F _ → {} } } F → {} }
    : String log ( args_value_or ap `log` `mock.log` )
    : b plain_reply ( args_present ap `plain` )
    : b mcp ( args_present ap `mcp` )
    : b flaky ( args_present ap `flaky` )
    : b image ( args_present ap `image` )
    : b no_images ( args_present ap `no-images` )
    : ~ i ctx 0
    ?? ( args_value ap `ctx` ) { T v → { ?? ( string_to_int v ) { T x → { = ctx x } F _ → {} } } F → {} }
    : ~ i hold 0
    ?? ( args_value ap `hold` ) { T v → { ?? ( string_to_int v ) { T x → { = hold x } F _ → {} } } F → {} }
    : ~ i sumctx 0
    ?? ( args_value ap `sumctx` ) { T v → { ?? ( string_to_int v ) { T x → { = sumctx x } F _ → {} } } F → {} }
    : ~ String models ( string_from `{"object":"list","data":[{"id":"mock-small","object":"model"},{"id":"mock-large","object":"model"}` )
    ?? ( args_value ap `window` ) {
        T v → {
            ( string_push_str models `,{"id":"mock","object":"model","context_length":` )
            ( string_push_str models ( string_data v ) )
            ( string_push_str models `}` )
        }
        F → {}
    }
    ( string_push_str models `]}` )
    : HttpApp a ( http_app_new )
    ( http_app_quiet a )
    ( http_app_get a `/v1/models` \ HttpRequest req Params p → HttpResponse {
        : HttpResponse r ( response_new 200 )
        ( response_set_header r `Content-Type` `application/json` )
        ( response_set_body_str r ( string_data models ) )
        ^ r
    } )
    ( http_app_post a `/v1/chat/completions` \ HttpRequest req Params p → HttpResponse { ^ ( h_chat req p ( string_data log ) plain_reply mcp flaky ctx sumctx image no_images hold ) } )
    ^ ( http_app_listen a `127.0.0.1` port )
}
