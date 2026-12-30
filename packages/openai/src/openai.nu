// stdlib/ext/openai.nu — client for OpenAI-compatible chat APIs
//
// Talks to any server that speaks the OpenAI Chat Completions wire
// format: OpenAI itself, and the many local and hosted servers that copy
// it (nurllama, llama.cpp's server, vLLM, Ollama's /v1, LM Studio,
// OpenRouter, …). The base URL, the API key and the model are the
// caller's: nothing here is tied to one provider. The counterpart of
// `anthropic.nu` for that wire format, with tool calling and streaming,
// so an agent loop can be written against any of those servers.
//
// ── Client ──────────────────────────────────────────────────────────
//
//   ( openai_new s base_url s api_key )        → OpenAI
//       base_url is the API root, e.g. `https://api.openai.com/v1` or
//       `http://localhost:11434/v1` (a trailing `/` is dropped). An
//       empty api_key sends no Authorization header (local servers).
//   ( openai_with_timeout OpenAI c i ms )      → OpenAI   the longest
//       wait for the server's next bytes — the first of the reply, or of
//       a stream the next piece; not a limit on the whole request, which
//       goes on as long as the server keeps sending. Default 600 000
//       (10 min): a large model on a small box can think that long before
//       its first byte.
//   ( openai_with_retries OpenAI c i n )       → OpenAI   how many times
//       a request that failed for a passing reason is sent again
//       (default 2).
//
// ── Requests ────────────────────────────────────────────────────────
//
//   ( openai_request s model ( Vec Json ) messages ( Vec Json ) tools ) → Json
//       a request body: the model, a clone of each message and tool
//       (both Vecs are BORROWED), `tools` only when there is one. Set
//       anything else the API takes on it with json_obj_set
//       (`max_tokens`, `temperature`, `tool_choice`, …).
//   ( openai_chat OpenAI c Json req )          → ! Json OpenAIErr
//       POST {base}/chat/completions; the reply, parsed. `req` BORROWED.
//   ( openai_chat_stream OpenAI c Json req )   → ! OpenAIStream OpenAIErr
//       the same with `stream: true`; read it with openai_stream_next.
//   ( openai_models OpenAI c )                 → ! ( Vec String ) OpenAIErr
//       GET {base}/models: the ids the server offers.
//
// ── Messages and tools (owned Json, push into the Vecs above) ──────
//
//   ( openai_msg s role s content )            → Json  {role, content}
//   ( openai_msg_tool s call_id s content )    → Json  a tool's result
//   ( openai_msg_from_reply Json r )           → Json  the reply's own
//       assistant message (content, tool_calls), to append to the
//       conversation before the tool results; reasoning is left out.
//   ( openai_tool s name s description Json parameters ) → Json
//       {type:"function", function:{name, description, parameters}};
//       CONSUMES `parameters` (a JSON Schema object).
//
// ── Reading a reply (all BORROWED views; "" / 0 / empty when absent) ─
//
//   ( openai_content       Json r ) → s   choices[0].message.content
//   ( openai_reasoning     Json r ) → s   …reasoning_content (or reasoning)
//   ( openai_finish_reason Json r ) → s   `stop`, `length`, `tool_calls`, …
//   ( openai_tool_calls    Json r ) → ( Vec Json )   CLONED tool calls
//   ( openai_call_id       Json tc ) → s
//   ( openai_call_name     Json tc ) → s
//   ( openai_call_args     Json tc ) → s   the arguments, a JSON text
//   ( openai_prompt_tokens Json r ) → i   usage, when the server sent it
//   ( openai_completion_tokens Json r ) → i
//
// ── Streaming ───────────────────────────────────────────────────────
//
//   : ~ OpenAIStream st …( openai_chat_stream c req )…
//   ~ ( openai_stream_next st ) {
//       ( nurl_print ( openai_stream_text st ) )   // this piece's answer
//       ( openai_stream_thought st )               // …its reasoning
//   }
//   ( openai_stream_failed st )   → b   the stream broke off (transport,
//                                       or the server sent an error event)
//   ( openai_stream_error st )    → s   what went wrong ("" when nothing)
//   ( openai_stream_reply st )    → Json   the whole reply, assembled
//       from the pieces in the shape openai_chat returns — content,
//       reasoning, tool_calls, finish_reason, usage — so the same
//       readers above serve both.
//
// ── Errors ──────────────────────────────────────────────────────────
//
//   OpenAIErr { kind status message }: kind OAITransport (no reply; the
//   HttpErr's name in `message`), OAIStatus (the server answered with a
//   non-2xx `status`; its error message, or its body, in `message`), or
//   OAIJson (the reply was not JSON). ( openai_err_text e ) → String
//   renders one line for a log.
//
// Memory: every returned Json / String / Vec is owned by the caller and
// released with its last owner — nothing to free by hand.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/ext/http.nu`
$ `stdlib/ext/json.nu`
$ `stdlib/std/time.nu`

// ── Client ──────────────────────────────────────────────────────────

: OpenAI {
    String base
    String key
    i timeout_ms
    i retries  // how many times a failed request is sent again
    String extra  // more header lines every request carries ("Name: value\r\n" each)
}

@ openai_new s base_url s api_key → OpenAI {
    : ~ String b ( string_from base_url )
    ~ & > ( string_len b ) 0 == ( string_get b - ( string_len b ) 1 ) 47 {
        = b ( string_substr b 0 - ( string_len b ) 1 )
    }
    ^ @ OpenAI { b ( string_from api_key ) 600000 2 ( string_new ) }
}

@ openai_with_timeout sink OpenAI c i ms → OpenAI {
    : ~ OpenAI o c
    = . o timeout_ms ? > ms 0 ms 600000
    ^ o
}

// ── Errors ──────────────────────────────────────────────────────────

: | OpenAIErrKind { OAITransport OAIStatus OAIJson }

: OpenAIErr {
    OpenAIErrKind kind
    i status
    String message
}

@ openai_err_text OpenAIErr e → String {
    : String out ( string_with_cap 64 )
    ?? . e kind {
        OAITransport → { ( string_push_str out `transport error: ` ) }
        OAIStatus → {
            ( string_push_str out `HTTP ` )
            ( string_push_int out . e status )
            ( string_push_str out `: ` )
        }
        OAIJson → { ( string_push_str out `reply is not JSON: ` ) }
    }
    ( string_push_str out ( string_data . e message ) )
    ^ out
}

// Send a request that failed for a passing reason up to `n` more times
// (default 2; 0 = never): no connection, a reply cut off, or the server's
// 408, 429 or 5xx. Each try waits twice as long as the one before it,
// from half a second.
@ openai_with_retries sink OpenAI c i n → OpenAI {
    : ~ OpenAI o c
    = . o retries ? > n 0 n 0
    ^ o
}

// T when the request may go again: tries are left and the failure is a
// passing one (`status` 0 = no reply; `e` the transport's error then).
// A timeout is not: the server was answering, only too slowly, and
// another try would wait the whole timeout again. The wait comes here.
@ __oai_again OpenAI c inout i tries i status HttpErr e → b {
    ? >= tries . c retries { ^ F } {}
    ? == status 0 {
        : b final ?? e {
            HttpTimeout → T
            HttpInvalidUrl → T
            HttpTooLarge → T
            HttpInvalidHeader → T
            HttpConnect → F
            HttpTls → F
            HttpDns → F
            HttpOther → F
        }
        ? final { ^ F } {}
    } {
        ? | | == status 408 == status 429 >= status 500 {} { ^ F }
    }
    ( sleep_ms * 500 << 1 tries )
    = tries + tries 1
    ^ T
}

@ __oai_err OpenAIErrKind k i status s msg → OpenAIErr {
    ^ @ OpenAIErr { k status ( string_from msg ) }
}

@ __oai_http_err_name HttpErr e → s {
    ^ ?? e {
        HttpConnect → `cannot connect`
        HttpTimeout → `timed out`
        HttpTls → `TLS handshake or certificate check failed`
        HttpDns → `cannot resolve the host name`
        HttpInvalidUrl → `invalid URL`
        HttpOther → `request failed`
        HttpTooLarge → `reply too large`
        HttpInvalidHeader → `invalid request header`
    }
}

// The server's own words for a failed request: OpenAI's
// {"error":{"message":…}}, a bare {"error":"…"}, else the body itself.
@ __oai_status_err i status s body → OpenAIErr {
    ?? ( json_parse body ) {
        T j → {
            ?? ( json_obj_get j `error` ) {
                T ev → {
                    ? ( json_is_str ev ) { ^ ( __oai_err # OpenAIErrKind OAIStatus status ( json_str_data ev ) ) } {}
                    ?? ( json_obj_get ev `message` ) {
                        T m → { ^ ( __oai_err # OpenAIErrKind OAIStatus status ( json_str_data m ) ) }
                        F → {}
                    }
                }
                F → {}
            }
        }
        F _ → {}
    }
    ^ ( __oai_err # OpenAIErrKind OAIStatus status body )
}

// ── Transport ───────────────────────────────────────────────────────

@ __oai_url OpenAI c s path → String {
    : String u ( string_clone . c base )
    ( string_push_str u path )
    ^ u
}

// One more header every request carries from now on (`value` "": none —
// it is taken away). F, and nothing changed, for a name or value a line
// break would split into headers of its own.
@ openai_set_header inout OpenAI c s name s value → b {
    : String n ( string_from name )
    : String v ( string_from value )
    ? | | | == ( string_len n ) 0 ( string_contains n `\r` ) ( string_contains n `\n` ) ( string_contains n `:` ) { ^ F } {}
    ? | ( string_contains v `\r` ) ( string_contains v `\n` ) { ^ F } {}
    // (the name's line taken out, then the new one added)
    : String low ( string_to_lower n )
    : String keep ( string_new )
    : ( Vec String ) ls ( string_split . c extra `\r\n` )
    : ~ i k 0
    ~ < k ( vec_len [String] ls ) {
        : String l ( vec_at [String] ls k )
        : i colon ?? ( string_index_of l `:` ) { T x → x F → -1 }
        ? > ( string_len l ) 0 {
            ? & >= colon 0 != 0 ( nurl_str_eq ( string_data ( string_to_lower ( string_substr l 0 colon ) ) ) ( string_data low ) ) {} {
                ( string_push_str keep ( string_data l ) )
                ( string_push_str keep `\r\n` )
            }
        } {}
        = k + k 1
    }
    ? > ( string_len v ) 0 {
        ( string_push_str keep ( string_data n ) )
        ( string_push_str keep `: ` )
        ( string_push_str keep ( string_data v ) )
        ( string_push_str keep `\r\n` )
    } {}
    = . c extra keep
    ^ T
}

@ __oai_headers OpenAI c b stream → String {
    : String h ( string_with_cap 128 )
    ? > ( string_len . c key ) 0 {
        ( string_push_str h `Authorization: Bearer ` )
        ( string_push_str h ( string_data . c key ) )
        ( string_push_str h `\r\n` )
    } {}
    ( string_push_str h `Content-Type: application/json\r\n` )
    ? stream { ( string_push_str h `Accept: text/event-stream\r\n` ) } { ( string_push_str h `Accept: application/json\r\n` ) }
    ( string_push_str h ( string_data . c extra ) )
    ^ h
}

@ __oai_parse_reply i status s body → !Json OpenAIErr {
    ? | < status 200 > status 299 { ^ @ !Json OpenAIErr { F ( __oai_status_err status body ) } } {}
    ?? ( json_parse body ) {
        T j → { ^ @ !Json OpenAIErr { T j } }
        F _ → { ^ @ !Json OpenAIErr { F ( __oai_err # OpenAIErrKind OAIJson status body ) } }
    }
}

@ openai_chat OpenAI c Json req → !Json OpenAIErr {
    : String body ( json_stringify req )
    : String url ( __oai_url c `/chat/completions` )
    : String hdr ( __oai_headers c F )
    ?? ( __oai_send c `POST` url body hdr ) {
        T r → { ^ ( __oai_parse_reply ( http_status r ) ( http_body_str r ) ) }
        F e → { ^ @ !Json OpenAIErr { F ( __oai_err # OpenAIErrKind OAITransport 0 ( __oai_http_err_name e ) ) } }
    }
}

// One request, sent again while __oai_again allows; the last reply or
// error is the answer.
@ __oai_send OpenAI c s method String url String body String hdr → !Response HttpErr {
    : ~ i tries 0
    ~ T {
        : !Response HttpErr res ( http_request_to method ( string_data url ) ( string_data body ) ( string_data hdr ) . c timeout_ms 15000 )
        : b again ?? res {
            T r → ( __oai_again c tries ( http_status r ) # HttpErr HttpOther )
            F e → ( __oai_again c tries 0 e )
        }
        ? again {} { ^ res }
    }
    ^ @ !Response HttpErr { F # HttpErr HttpOther }
}

@ openai_models OpenAI c → !( Vec String ) OpenAIErr {
    : String url ( __oai_url c `/models` )
    : String hdr ( __oai_headers c F )
    : String none ( string_new )
    ?? ( __oai_send c `GET` url none hdr ) {
        T r → {
            ?? ( __oai_parse_reply ( http_status r ) ( http_body_str r ) ) {
                T j → {
                    : ( Vec String ) ids ( vec_new [String] )
                    ?? ( json_obj_get j `data` ) {
                        T arr → {
                            : ~ i k 0
                            ~ < k ( json_arr_len arr ) {
                                ?? ( json_arr_get arr k ) {
                                    T m → { ?? ( json_obj_get m `id` ) { T id → { ( vec_push [String] ids ( string_from ( json_str_data id ) ) ) } F → {} } }
                                    F → {}
                                }
                                = k + k 1
                            }
                        }
                        F → {}
                    }
                    ^ @ !( Vec String ) OpenAIErr { T ids }
                }
                F e → { ^ @ !( Vec String ) OpenAIErr { F e } }
            }
        }
        F e → { ^ @ !( Vec String ) OpenAIErr { F ( __oai_err # OpenAIErrKind OAITransport 0 ( __oai_http_err_name e ) ) } }
    }
}

// ── Requests, messages, tools ───────────────────────────────────────

@ __oai_clone_all ( Vec Json ) src → Json {
    : Json arr ( json_arr_new )
    : ~ i k 0
    ~ < k ( vec_len [Json] src ) {
        ?? ( vec_get [Json] src k ) { T j → { ( json_arr_push arr ( json_clone j ) ) } F → {} }
        = k + k 1
    }
    ^ arr
}

@ openai_request s model ( Vec Json ) messages ( Vec Json ) tools → Json {
    : Json req ( json_obj_new )
    ( json_obj_set req `model` ( json_str_lit model ) )
    ( json_obj_set req `messages` ( __oai_clone_all messages ) )
    ? > ( vec_len [Json] tools ) 0 { ( json_obj_set req `tools` ( __oai_clone_all tools ) ) } {}
    ^ req
}

@ openai_msg s role s content → Json {
    : Json m ( json_obj_new )
    ( json_obj_set m `role` ( json_str_lit role ) )
    ( json_obj_set m `content` ( json_str_lit content ) )
    ^ m
}

@ openai_msg_tool s call_id s content → Json {
    : Json m ( json_obj_new )
    ( json_obj_set m `role` ( json_str_lit `tool` ) )
    ( json_obj_set m `tool_call_id` ( json_str_lit call_id ) )
    ( json_obj_set m `content` ( json_str_lit content ) )
    ^ m
}

@ openai_msg_from_reply Json r → Json {
    : Json m ( json_obj_new )
    ( json_obj_set m `role` ( json_str_lit `assistant` ) )
    ( json_obj_set m `content` ( json_str_lit ( openai_content r ) ) )
    ?? ( __oai_calls r ) {
        T tc → { ? > ( json_arr_len tc ) 0 { ( json_obj_set m `tool_calls` tc ) } {} }
        F → {}
    }
    ^ m
}

@ openai_tool s name s description Json parameters → Json {
    : Json f ( json_obj_new )
    ( json_obj_set f `name` ( json_str_lit name ) )
    ( json_obj_set f `description` ( json_str_lit description ) )
    ( json_obj_set f `parameters` parameters )
    : Json t ( json_obj_new )
    ( json_obj_set t `type` ( json_str_lit `function` ) )
    ( json_obj_set t `function` f )
    ^ t
}

// ── Reading a reply ─────────────────────────────────────────────────

// A string field of the first choice (`msg` F) or of its message (T),
// read in place: every step a lookup that lends out of `r`.
@ __oai_str Json r b msg s field → s {
    ?? ( json_obj_get r `choices` ) {
        T cs → {
            ?? ( json_arr_get cs 0 ) {
                T ch → {
                    ? msg {
                        ?? ( json_obj_get ch `message` ) {
                            T m → { ?? ( json_obj_get m field ) { T v → { ^ ( json_str_data v ) } F → {} } }
                            F → {}
                        }
                    } {
                        ?? ( json_obj_get ch field ) { T v → { ^ ( json_str_data v ) } F → {} }
                    }
                }
                F → {}
            }
        }
        F → {}
    }
    ^ ``
}

@ openai_content Json r → s { ^ ( __oai_str r T `content` ) }

@ openai_reasoning Json r → s {
    : s a ( __oai_str r T `reasoning_content` )
    ? > ( nurl_str_len a ) 0 { ^ a } {}
    ^ ( __oai_str r T `reasoning` )
}

@ openai_finish_reason Json r → s { ^ ( __oai_str r F `finish_reason` ) }

// The first choice's tool calls, a copy (or none).
@ __oai_calls Json r → ?Json {
    ?? ( json_get r `choices.0.message.tool_calls` ) {
        T tcs → { ? ( json_is_arr tcs ) { ^ @ ?Json { T tcs } } {} }
        F → {}
    }
    ^ @ ?Json { F }
}

@ openai_tool_calls Json r → ( Vec Json ) {
    : ( Vec Json ) out ( vec_new [Json] )
    ?? ( __oai_calls r ) {
        T tcs → {
            : ~ i k 0
            ~ < k ( json_arr_len tcs ) {
                ?? ( json_arr_get tcs k ) { T tc → { ( vec_push [Json] out ( json_clone tc ) ) } F → {} }
                = k + k 1
            }
        }
        F → {}
    }
    ^ out
}

@ openai_call_id Json tc → s {
    ?? ( json_obj_get tc `id` ) { T v → { ^ ( json_str_data v ) } F → {} }
    ^ ``
}

@ __oai_fn_field Json tc s field → s {
    ?? ( json_obj_get tc `function` ) {
        T f → { ?? ( json_obj_get f field ) { T v → { ^ ( json_str_data v ) } F → {} } }
        F → {}
    }
    ^ ``
}

@ openai_call_name Json tc → s { ^ ( __oai_fn_field tc `name` ) }

@ openai_call_args Json tc → s { ^ ( __oai_fn_field tc `arguments` ) }

@ __oai_usage Json r s field → i {
    ?? ( json_obj_get r `usage` ) {
        T u → { ?? ( json_obj_get u field ) { T v → { ^ ( json_as_int v ) } F → {} } }
        F → {}
    }
    ^ 0
}

@ openai_prompt_tokens Json r → i { ^ ( __oai_usage r `prompt_tokens` ) }

@ openai_completion_tokens Json r → i { ^ ( __oai_usage r `completion_tokens` ) }

// ── Streaming ───────────────────────────────────────────────────────

// One tool call as its stream pieces build it.
: __OAICall {
    String id
    String name
    String args
}

: OpenAIStream {
    HttpStream http
    String buf  // received; the events before `at` are taken
    i at  // where the next event begins
    i seen  // it does not end before here
    String text  // the last piece's answer text
    String thought  // the last piece's reasoning
    String content  // the answer so far
    String reasoning  // the reasoning so far
    ( Vec __OAICall ) calls
    String finish
    i prompt_tokens
    i completion_tokens
    b done
    String error
    b primed  // text / thought hold a piece no openai_stream_next has handed out
}

@ openai_chat_stream OpenAI c Json req → !OpenAIStream OpenAIErr {
    : Json body ( json_clone req )
    ( json_obj_set body `stream` ( json_bool T ) )
    : Json so ( json_obj_new )
    ( json_obj_set so `include_usage` ( json_bool T ) )
    ( json_obj_set body `stream_options` so )
    : String bs ( json_stringify body )
    : String url ( __oai_url c `/chat/completions` )
    : String hdr ( __oai_headers c T )
    ^ ( __oai_stream_try c bs url hdr 0 )
}

// Open the stream, and while __oai_again allows, open it again when the
// connection or the server failed before the reply began.
@ __oai_stream_try OpenAI c String bs String url String hdr i tries_in → !OpenAIStream OpenAIErr {
    : ~ i tries tries_in
    ?? ( http_stream_open_to `POST` ( string_data url ) ( string_data bs ) ( string_data hdr ) . c timeout_ms 15000 ) {
        T st → {
            : i status ( http_stream_status st )
            ? | < status 200 > status 299 {
                // the error is a whole (small) body: read it to the end
                : String eb ( string_new )
                : ~ b more T
                ~ more {
                    ?? ( http_stream_next st ) {
                        T piece → { ( string_push_str eb ( string_data piece ) ) }
                        F → { = more F }
                    }
                }
                ( http_stream_close st )
                ? ( __oai_again c tries status # HttpErr HttpOther ) { ^ ( __oai_stream_try c bs url hdr tries ) } {}
                ^ @ !OpenAIStream OpenAIErr { F ( __oai_status_err status ( string_data eb ) ) }
            } {}
            : ~ OpenAIStream os @ OpenAIStream { st ( string_new ) 0 0 ( string_new ) ( string_new ) ( string_new ) ( string_new ) ( vec_new [__OAICall] ) ( string_new ) 0 0 F ( string_new ) F }
            // A server that does not stream answers the whole reply at once,
            // as JSON: it becomes the stream's one piece.
            ? ( __oai_is_sse . os http ) {} {
                : String whole ( string_new )
                : ~ b more T
                ~ more {
                    ?? ( http_stream_next . os http ) {
                        T piece → { ( string_push_str whole ( string_data piece ) ) }
                        F → { = more F }
                    }
                }
                ?? ( json_parse ( string_data whole ) ) {
                    T r → { ( __oai_take_whole os r ) }
                    F _ → {
                        : String m ( string_from `the reply is neither an event stream nor JSON: ` )
                        ( string_push_str m ( string_data whole ) )
                        = . os error m
                        = . os done T
                    }
                }
            }
            ^ @ !OpenAIStream OpenAIErr { T os }
        }
        F e → {
            ? ( __oai_again c tries 0 e ) { ^ ( __oai_stream_try c bs url hdr tries ) } {}
            ^ @ !OpenAIStream OpenAIErr { F ( __oai_err # OpenAIErrKind OAITransport 0 ( __oai_http_err_name e ) ) }
        }
    }
}

// Is the reply an event stream (Content-Type: text/event-stream)?
@ __oai_is_sse HttpStream h → b {
    : ~ i k 0
    ~ < k ( http_stream_header_count h ) {
        : String nm ( string_to_lower ( string_from ( http_stream_header_name h k ) ) )
        ? != 0 ( nurl_str_eq ( string_data nm ) `content-type` ) {
            : String v ( string_to_lower ( string_from ( http_stream_header_value h k ) ) )
            ^ ( string_contains v `text/event-stream` )
        } {}
        = k + k 1
    }
    ^ F
}

// A whole (non-streamed) reply `r` as a stream that has run to its end,
// its answer the one piece left to hand out.
@ __oai_take_whole inout OpenAIStream st Json r → v {
    = . st content ( string_from ( openai_content r ) )
    = . st reasoning ( string_from ( openai_reasoning r ) )
    = . st text ( string_clone . st content )
    = . st thought ( string_clone . st reasoning )
    = . st finish ( string_from ( openai_finish_reason r ) )
    = . st prompt_tokens ( openai_prompt_tokens r )
    = . st completion_tokens ( openai_completion_tokens r )
    : ( Vec Json ) calls ( openai_tool_calls r )
    : ~ i k 0
    ~ < k ( vec_len [Json] calls ) {
        ( __oai_fold_call . st calls ( vec_at [Json] calls k ) )
        = k + k 1
    }
    = . st primed | > ( string_len . st text ) 0 > ( string_len . st thought ) 0
    = . st done T
}

@ openai_stream_text OpenAIStream st → s { ^ ( string_data . st text ) }

@ openai_stream_thought OpenAIStream st → s { ^ ( string_data . st thought ) }

@ openai_stream_failed OpenAIStream st → b { ^ > ( string_len . st error ) 0 }

@ openai_stream_error OpenAIStream st → s { ^ ( string_data . st error ) }

// The end of the first whole event in `buf`: the offset of its blank
// line and that line's length (an event ends at "\n\n" or "\r\n\r\n"),
// or -1. `from` is where the search before this one left off: an event that
// comes in many pieces is searched once.
@ __oai_event_end String buf i from inout i sep → i {
    : i n ( string_len buf )
    : ~ i k from
    ~ < k - n 1 {
        : i c0 ( string_get buf k )
        ? == c0 10 {
            ? == ( string_get buf + k 1 ) 10 { = sep 2 ^ k } {}
            ? & < + k 2 n == ( string_get buf + k 1 ) 13 {
                ? == ( string_get buf + k 2 ) 10 { = sep 3 ^ k } {}
            } {}
        } {}
        = k + k 1
    }
    ^ -1
}

// Fold one tool-call delta {index, id?, function:{name?, arguments?}}
// into the calls so far.
@ __oai_fold_call inout ( Vec __OAICall ) calls Json d → v {
    : i idx ?? ( json_obj_get d `index` ) { T v → ( json_as_int v ) F → ( vec_len [__OAICall] calls ) }
    ~ <= ( vec_len [__OAICall] calls ) idx {
        ( vec_push [__OAICall] calls @ __OAICall { ( string_new ) ( string_new ) ( string_new ) } )
    }
    : s id ?? ( json_obj_get d `id` ) { T v → ( json_str_data v ) F → `` }
    : ~ s name ``
    : ~ s args ``
    ?? ( json_obj_get d `function` ) {
        T f → {
            ?? ( json_obj_get f `name` ) { T v → { = name ( json_str_data v ) } F → {} }
            ?? ( json_obj_get f `arguments` ) { T v → { = args ( json_str_data v ) } F → {} }
        }
        F → {}
    }
    ( vec_update [__OAICall] calls idx \ inout __OAICall c → v {
        ? > ( nurl_str_len id ) 0 { = . c id ( string_from id ) } {}
        ( string_push_str . c name name )
        ( string_push_str . c args args )
    } )
}

// Take one event's `data` into the stream; T when it carried a piece the
// caller should see (text or reasoning), else F.
@ __oai_take_event inout OpenAIStream st s data → b {
    ? ( nurl_str_eq data `[DONE]` ) { = . st done T ^ F } {}
    ?? ( json_parse data ) {
        T j → {
            ?? ( json_obj_get j `error` ) {
                T ev → {
                    : s m ? ( json_is_str ev ) ( json_str_data ev ) ?? ( json_obj_get ev `message` ) { T mv → ( json_str_data mv ) F → `error event` }
                    = . st error ( string_from m )
                    = . st done T
                    ^ F
                }
                F → {}
            }
            ?? ( json_obj_get j `usage` ) {
                T u → {
                    ?? ( json_obj_get u `prompt_tokens` ) { T v → { = . st prompt_tokens ( json_as_int v ) } F → {} }
                    ?? ( json_obj_get u `completion_tokens` ) { T v → { = . st completion_tokens ( json_as_int v ) } F → {} }
                }
                F → {}
            }
            ?? ( json_obj_get j `choices` ) {
                T cs → {
                    ?? ( json_arr_get cs 0 ) {
                        T ch → {
                            ?? ( json_obj_get ch `finish_reason` ) {
                                T fr → { ? ( json_is_str fr ) { = . st finish ( string_from ( json_str_data fr ) ) } {} }
                                F → {}
                            }
                            ?? ( json_obj_get ch `delta` ) {
                                T d → {
                                    ?? ( json_obj_get d `content` ) {
                                        T v → { ( string_push_str . st text ( json_str_data v ) ) }
                                        F → {}
                                    }
                                    ?? ( json_obj_get d `reasoning_content` ) {
                                        T v → { ( string_push_str . st thought ( json_str_data v ) ) }
                                        F → {
                                            ?? ( json_obj_get d `reasoning` ) {
                                                T v → { ( string_push_str . st thought ( json_str_data v ) ) }
                                                F → {}
                                            }
                                        }
                                    }
                                    ?? ( json_obj_get d `tool_calls` ) {
                                        T tcs → {
                                            : ~ i k 0
                                            ~ < k ( json_arr_len tcs ) {
                                                ?? ( json_arr_get tcs k ) { T tc → { ( __oai_fold_call . st calls tc ) } F → {} }
                                                = k + k 1
                                            }
                                        }
                                        F → {}
                                    }
                                }
                                F → {}
                            }
                        }
                        F → {}
                    }
                }
                F → {}
            }
        }
        F _ → {
            : String m ( string_from `the server sent an event that is not JSON: ` )
            ( string_push_str m data )
            = . st error m
            = . st done T
            ^ F
        }
    }
    ( string_push_str . st content ( string_data . st text ) )
    ( string_push_str . st reasoning ( string_data . st thought ) )
    ^ | > ( string_len . st text ) 0 > ( string_len . st thought ) 0
}

// Wait for the next piece of the answer: T with it in openai_stream_text
// / openai_stream_thought, F once the reply is complete (or the stream
// failed — see openai_stream_failed).
@ openai_stream_next inout OpenAIStream st → b {
    ? . st primed { = . st primed F ^ T } {}
    = . st text ( string_new )
    = . st thought ( string_new )
    ~ ! . st done {
        : ~ i sep 0
        : i end ( __oai_event_end . st buf . st seen sep )
        ? >= end 0 {
            : i len - end . st at
            : SseEvent ev ( sse_parse_frame ( string_data ( string_substr . st buf . st at len ) ) len )
            = . st at + end sep
            = . st seen . st at
            ? > ( string_len . ev data ) 0 {
                ? ( __oai_take_event st ( string_data . ev data ) ) { ^ T } {}
            } {}
        } {
            // the events taken go before more is read: what stays is a part
            // of one, however many a piece brought
            ? > . st at 0 {
                = . st buf ( string_substr . st buf . st at - ( string_len . st buf ) . st at )
                = . st at 0
            } {}
            // (the blank line may have begun in the last two bytes)
            = . st seen ? > ( string_len . st buf ) 2 - ( string_len . st buf ) 2 0
            ?? ( http_stream_next . st http ) {
                T piece → { ( string_push_str . st buf ( string_data piece ) ) }
                F → {
                    = . st done T
                    ?? ( http_stream_err . st http ) {
                        T e → { = . st error ( string_from ( __oai_http_err_name e ) ) }
                        F → {
                            // a reply ends with [DONE] or a finish_reason: an
                            // end of the stream before either cut it short —
                            // text half written, a tool call's arguments half sent
                            ? == ( string_len . st finish ) 0 {
                                = . st error ( string_from `the stream ended before the reply was complete` )
                            } {}
                        }
                    }
                }
            }
        }
    }
    ^ F
}

@ openai_stream_reply OpenAIStream st → Json {
    : Json m ( json_obj_new )
    ( json_obj_set m `role` ( json_str_lit `assistant` ) )
    ( json_obj_set m `content` ( json_str_lit ( string_data . st content ) ) )
    ? > ( string_len . st reasoning ) 0 { ( json_obj_set m `reasoning_content` ( json_str_lit ( string_data . st reasoning ) ) ) } {}
    : i n ( vec_len [__OAICall] . st calls )
    ? > n 0 {
        : Json arr ( json_arr_new )
        : ~ i k 0
        ~ < k n {
            : __OAICall c ( vec_at [__OAICall] . st calls k )
            : Json f ( json_obj_new )
            ( json_obj_set f `name` ( json_str_lit ( string_data . c name ) ) )
            ( json_obj_set f `arguments` ( json_str_lit ( string_data . c args ) ) )
            : Json tc ( json_obj_new )
            ( json_obj_set tc `id` ( json_str_lit ( string_data . c id ) ) )
            ( json_obj_set tc `type` ( json_str_lit `function` ) )
            ( json_obj_set tc `function` f )
            ( json_arr_push arr tc )
            = k + k 1
        }
        ( json_obj_set m `tool_calls` arr )
    } {}
    : Json ch ( json_obj_new )
    ( json_obj_set ch `index` ( json_int 0 ) )
    ( json_obj_set ch `message` m )
    ( json_obj_set ch `finish_reason` ( json_str_lit ( string_data . st finish ) ) )
    : Json chs ( json_arr_new )
    ( json_arr_push chs ch )
    : Json u ( json_obj_new )
    ( json_obj_set u `prompt_tokens` ( json_int . st prompt_tokens ) )
    ( json_obj_set u `completion_tokens` ( json_int . st completion_tokens ) )
    ( json_obj_set u `total_tokens` ( json_int + . st prompt_tokens . st completion_tokens ) )
    : Json r ( json_obj_new )
    ( json_obj_set r `object` ( json_str_lit `chat.completion` ) )
    ( json_obj_set r `choices` chs )
    ( json_obj_set r `usage` u )
    ^ r
}
