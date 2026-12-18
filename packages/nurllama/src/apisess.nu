// packages/nurllama/src/apisess.nu — the API's chat sessions, for the web
// UI to watch (read-only).
//
// A session is its browser's: the client names that browser with an
// `X-Nurllama-Client: <nl_client>` header (the id the web UI's "session
// link" carries), and only that browser lists it. A request without one
// is not kept as a session at all.
//
// A chat request over the API (/v1/chat/completions, /api/chat) carries
// its whole conversation every time; nothing in the protocol says which
// requests belong together. A session is found two ways:
//
//   * the client names it: an `X-Nurllama-Session: <id>` header (ncode
//     will send one) — every request with the same id is the same session;
//   * otherwise by its messages: a follow-up request repeats every earlier
//     system, user and tool message verbatim (the assistant's own turns a
//     client may re-serialise, so they are left out of the comparison). A
//     request continues the session whose such messages are a prefix of
//     its own — the longest such prefix, the most recent on a tie.
//
// Each session keeps the last request's messages, the reply to it (raw:
// reasoning and tool calls as the model wrote them) and, while the reply
// is being generated, the text so far — so a browser on the other side of
// the world can follow an agent at work. Sessions live in memory (the
// last APIS_KEEP, least recently active dropped first) and go when the
// server stops.
//
//   ( apis_begin owner key client proto model messages prefill think_open topen tclose ) → i  the session's id
//   ( apis_live_push piece )            → v       the generation in progress gained text
//   ( apis_end id reply nprompt ntok )  → v       the reply is over ("" = none came)
//   ( apis_list_json owner )            → String  [ { id, title, client, … }, … ]
//   ( apis_get_json id owner ver nctx ) → String  one session ("" = no such, or not owner's)

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/hashmap.nu`
$ `stdlib/ext/json.nu`

: i APIS_KEEP 40
: i APIS_MSG_MAX 65536  // a message's text kept for the page (the rest is cut)
: i APIS_MSGS_MAX 1048576  // a session's messages kept (the oldest go first)

: i APIS_DONE 0
: i APIS_LIVE 1
: i APIS_NOREPLY 2  // the client went away, or the request failed

: ApiSess {
    i id
    String key  // the client's X-Nurllama-Session ("" = matched by its messages)
    String client  // its User-Agent
    String proto  // the route it came in on
    String model
    String title
    i created  // unix ms
    i updated
    ( Vec i ) fps  // hashes of its system/user/tool messages, in order
    String msgs  // the last request's messages, as JSON text
    String reply  // the last reply, raw ("" while none)
    b think_open  // the prompt left the reply inside a <think> block
    // the tags the model's reasoning is written between (<think> …
    // </think>, gemma4's thought channel) — the page splits the reply by them
    String topen
    String tclose
    i state
    i nprompt  // the last request's prompt tokens
    i ntok  // … and the reply's
    i nreq  // requests so far
    i ver  // bumped by every change but the live text
    String owner  // the browser it is shown to (its nl_client)
    i ptotal  // every request's prompt tokens, summed
    i ctotal  // … and its replies'
    i nctx  // the context of the model the last request ran on
    // how many of the request's messages (after a system one) were left
    // out, the oldest, as too many: a kept message's number in the
    // conversation is this and its place among the kept (the page keeps to
    // a message by it as the oldest go)
    i first
}

: ApiSessions {
    ( Vec ApiSess ) list
    i next  // the last id given out
    i live  // the session generating now (-1: none)
    String text  // its reply so far
}

@ __apis0 → ( Locked ApiSessions ) {
    ^ ( locked_new [ApiSessions] @ ApiSessions { ( vec_new [ApiSess] ) 0 -1 ( string_new ) } )
}

: ( Locked ApiSessions ) g_apis ( __apis0 )

// The hashes a request is matched by: one per message that is not the
// assistant's.
@ __apis_fps Json msgs → ( Vec i ) {
    : ~ ( Vec i ) out ( vec_new [i] )
    : ~ i k 0
    ~ < k ( json_arr_len msgs ) {
        ?? ( json_arr_get msgs k ) {
            T mo → {
                : ~ b asst F
                ?? ( json_obj_get mo `role` ) { T r → { = asst != 0 ( nurl_str_eq ( json_str_data r ) `assistant` ) } F → {} }
                ? asst {} {
                    : String t ( json_stringify mo )
                    ( vec_push [i] out ( hash_string ( string_data t ) ) )
                }
            }
            F → {}
        }
        = k + k 1
    }
    ^ out
}

// A label: the first user message's opening (a multi-part content's first
// text part), one line, at most 80 bytes cut on a character boundary.
@ __apis_title Json msgs → String {
    : ~ String t ( string_new )
    : ~ i k 0
    ~ & == 0 ( string_len t ) < k ( json_arr_len msgs ) {
        ?? ( json_arr_get msgs k ) {
            T mo → {
                : ~ b user F
                ?? ( json_obj_get mo `role` ) { T r → { = user != 0 ( nurl_str_eq ( json_str_data r ) `user` ) } F → {} }
                ? user {
                    ?? ( json_obj_get mo `content` ) {
                        T c → {
                            ? ( json_is_str c ) { = t ( string_from ( json_str_data c ) ) } {
                                : ~ i p 0
                                ~ & == 0 ( string_len t ) < p ( json_arr_len c ) {
                                    ?? ( json_arr_get c p ) {
                                        T part → { ?? ( json_obj_get part `text` ) { T tx → { = t ( string_from ( json_str_data tx ) ) } F → {} } }
                                        F → {}
                                    }
                                    = p + p 1
                                }
                            }
                        }
                        F → {}
                    }
                } {}
            }
            F → {}
        }
        = k + k 1
    }
    : String out ( string_new )
    : i n ( string_len t )
    : ~ i cut ? < n 80 n 80
    // (back to a character's first byte)
    ~ & & > cut 0 < cut n == 128 & ( string_get t cut ) 192 { = cut - cut 1 }
    : ~ i j 0
    ~ < j cut {
        : i c ( string_get t j )
        ( string_push_char out ? | == c 10 == c 13 32 c )
        = j + j 1
    }
    ? > n cut { ( string_push_str out `…` ) } {}
    ^ out
}

// Whether `pre` is a prefix of `all`.
@ __apis_prefix ( Vec i ) pre ( Vec i ) all → b {
    ? > ( vec_len [i] pre ) ( vec_len [i] all ) { ^ F } {}
    : ~ i k 0
    ~ < k ( vec_len [i] pre ) {
        ? != ( vec_at [i] pre k ) ( vec_at [i] all k ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

// `t` cut to at most `max` bytes, at a character's first byte ("…" added
// when anything went).
@ __apis_cut s t i max → String {
    : i n ( nurl_str_len t )
    ? <= n max { ^ ( string_from t ) } {}
    : String all ( string_from t )
    : ~ i e max
    ~ & > e 0 == 128 & ( string_get all e ) 192 { = e - e 1 }
    : String out ( string_substr all 0 e )
    ( string_push_str out `…` )
    ^ out
}

// What the page shows of a request's messages, as JSON text: each one's
// role, its text (APIS_MSG_MAX of it), its tool calls and the call it
// answers — and, past APIS_MSGS_MAX bytes, the oldest go (a system
// message first in place stays).
@ __apis_kept Json messages inout i dropped → String {
    : ~ ( Vec String ) parts ( vec_new [String] )
    : ~ i k 0
    ~ < k ( json_arr_len messages ) {
        ?? ( json_arr_get messages k ) {
            T m → {
                : Json o ( json_obj_new )
                ?? ( json_obj_get m `role` ) { T v → { ? ( json_is_str v ) { : b _1 ( json_obj_set o `role` ( json_str_lit ( json_str_data v ) ) ) } {} } F → {} }
                ?? ( json_obj_get m `content` ) {
                    T c → {
                        ? ( json_is_str c ) {
                            : b _2 ( json_obj_set o `content` ( json_str_lit ( string_data ( __apis_cut ( json_str_data c ) APIS_MSG_MAX ) ) ) )
                        } {
                            // parts: their text
                            : Json arr ( json_arr_new )
                            : ~ i p 0
                            ~ < p ( json_arr_len c ) {
                                ?? ( json_arr_get c p ) {
                                    T part → {
                                        ?? ( json_obj_get part `text` ) {
                                            T tx → {
                                                ? ( json_is_str tx ) {
                                                    : Json q ( json_obj_new )
                                                    : b _3 ( json_obj_set q `type` ( json_str_lit `text` ) )
                                                    : b _4 ( json_obj_set q `text` ( json_str_lit ( string_data ( __apis_cut ( json_str_data tx ) APIS_MSG_MAX ) ) ) )
                                                    : b _5 ( json_arr_push arr q )
                                                } {}
                                            }
                                            F → {}
                                        }
                                    }
                                    F → {}
                                }
                                = p + p 1
                            }
                            : b _6 ( json_obj_set o `content` arr )
                        }
                    }
                    F → {}
                }
                ?? ( json_obj_get m `tool_calls` ) {
                    T tc → {
                        : String tt ( json_stringify tc )
                        ? <= ( string_len tt ) APIS_MSG_MAX { : b _7 ( json_obj_set o `tool_calls` ( json_clone tc ) ) } {}
                    }
                    F → {}
                }
                ?? ( json_obj_get m `tool_call_id` ) { T v → { ? ( json_is_str v ) { : b _8 ( json_obj_set o `tool_call_id` ( json_str_lit ( string_data ( __apis_cut ( json_str_data v ) 256 ) ) ) ) } {} } F → {} }
                ( vec_push [String] parts ( json_stringify o ) )
            }
            F → {}
        }
        = k + k 1
    }
    // the oldest go while there are too many bytes
    : ~ i total 0
    = k 0
    ~ < k ( vec_len [String] parts ) {
        = total + total + ( string_len ( vec_at [String] parts k ) ) 1
        = k + k 1
    }
    : ~ i from 0
    : b sys & > ( vec_len [String] parts ) 0 >= ( nurl_str_find ( string_data ( vec_at [String] parts 0 ) ) `"role":"system"` ) 0
    ? sys { = from 1 } {}
    : ~ i first from
    ~ & > total APIS_MSGS_MAX < + first 1 ( vec_len [String] parts ) {
        = total - total + ( string_len ( vec_at [String] parts first ) ) 1
        = first + first 1
    }
    = dropped - first from
    : String out ( string_from `[` )
    : ~ b any F
    ? sys {
        ( string_push_str out ( string_data ( vec_at [String] parts 0 ) ) )
        = any T
    } {}
    = k first
    ~ < k ( vec_len [String] parts ) {
        ? any { ( string_push_str out `,` ) } {}
        ( string_push_str out ( string_data ( vec_at [String] parts k ) ) )
        = any T
        = k + k 1
    }
    ( string_push_str out `]` )
    ^ out
}

// A request has begun generating: the session it continues (or a new one)
// takes its messages and goes live. Its id.
@ apis_begin s owner s key s client s proto s model i nctx Json messages s prefill b think_open s topen s tclose → i {
    : ( Vec i ) fps ( __apis_fps messages )
    : ~ i mfirst 0
    : String mtxt ( __apis_kept messages mfirst )
    : i now ( now_ms )
    : ~ ApiSessions st ( locked_take [ApiSessions] g_apis )
    // which one it continues
    : ~ i best -1
    : ~ i best_len -1
    : ~ i best_t -1
    : i n ( vec_len [ApiSess] . st list )
    : ~ i k 0
    ~ < k n {
        : ApiSess x ( vec_at [ApiSess] . st list k )
        ? == 0 ( nurl_str_eq ( string_data . x owner ) owner ) {} { ? > ( nurl_str_len key ) 0 {
                ? != 0 ( nurl_str_eq ( string_data . x key ) key ) { = best k } {}
            } {
                : i ln ( vec_len [i] . x fps )
                ? & & & == 0 ( string_len . x key ) > ln 0 ( __apis_prefix . x fps fps ) | > ln best_len & == ln best_len > . x updated best_t {
                    = best k
                    = best_len ln
                    = best_t . x updated
                } {}
            } }
        = k + k 1
    }
    : ~ i id 0
    ? >= best 0 {
        : ApiSess old ( vec_at [ApiSess] . st list best )
        = id . old id
        : ApiSess nx @ ApiSess {
            id ( string_clone . old key ) ( string_from client ) ( string_from proto ) ( string_from model ) ( __apis_title messages )
            . old created now fps mtxt ( string_new ) think_open ( string_from topen ) ( string_from tclose ) APIS_LIVE 0 0 + . old nreq 1 + . old ver 1 ( string_from owner ) . old ptotal . old ctotal nctx mfirst
        }
        : b _s ( vec_set [ApiSess] . st list best nx )
    } {
        // room for one more: the least recently active one that is not live goes
        ? >= n APIS_KEEP {
            : ~ i drop -1
            : ~ i dt -1
            : ~ i j 0
            ~ < j n {
                : ApiSess y ( vec_at [ApiSess] . st list j )
                ? & != . y state APIS_LIVE | < drop 0 < . y updated dt { = drop j = dt . y updated } {}
                = j + j 1
            }
            ? >= drop 0 { : ?ApiSess _r ( vec_remove [ApiSess] . st list drop ) } {}
        } {}
        = . st next + . st next 1
        = id . st next
        ( vec_push [ApiSess] . st list @ ApiSess {
            id ( string_from key ) ( string_from client ) ( string_from proto ) ( string_from model ) ( __apis_title messages )
            now now fps mtxt ( string_new ) think_open ( string_from topen ) ( string_from tclose ) APIS_LIVE 0 0 1 1 ( string_from owner ) 0 0 nctx mfirst
        } )
    }
    = . st live id
    = . st text ( string_from prefill )
    ( locked_restore [ApiSessions] g_apis st )
    ^ id
}

// The generation in progress gained `piece`.
@ apis_live_push s piece → v {
    : ~ ApiSessions st ( locked_take [ApiSessions] g_apis )
    ( string_push_str . st text piece )
    ( locked_restore [ApiSessions] g_apis st )
}

// Session `id`'s reply is over: `reply` the whole of it ("" when none
// came — the client went away, or the request failed).
@ apis_end i id s reply i nprompt i ntok → v {
    : ~ ApiSessions st ( locked_take [ApiSessions] g_apis )
    : ~ i k 0
    ~ < k ( vec_len [ApiSess] . st list ) {
        : ApiSess x ( vec_at [ApiSess] . st list k )
        ? == . x id id {
            : ApiSess nx @ ApiSess {
                . x id ( string_clone . x key ) ( string_clone . x client ) ( string_clone . x proto ) ( string_clone . x model )
                ( string_clone . x title ) . x created ( now_ms ) ( vec_clone [i] . x fps ) ( string_clone . x msgs )
                ( string_from reply ) . x think_open ( string_clone . x topen ) ( string_clone . x tclose ) ? > ( nurl_str_len reply ) 0 APIS_DONE APIS_NOREPLY
                nprompt ntok . x nreq + . x ver 1 ( string_clone . x owner ) + . x ptotal nprompt + . x ctotal ntok . x nctx . x first
            }
            : b _s ( vec_set [ApiSess] . st list k nx )
        } {}
        = k + k 1
    }
    ? == . st live id {
        = . st live -1
        = . st text ( string_new )
    } {}
    ( locked_restore [ApiSessions] g_apis st )
}

@ __apis_state_name i s → s {
    ? == s APIS_LIVE { ^ `live` } {}
    ? == s APIS_NOREPLY { ^ `no reply` } {}
    ^ `done`
}

@ __apis_head ApiSess x → Json {
    : Json o ( json_obj_new )
    : b _1 ( json_obj_set o `id` ( json_int . x id ) )
    : b _2 ( json_obj_set o `title` ( json_str_lit ( string_data . x title ) ) )
    : b _3 ( json_obj_set o `client` ( json_str_lit ( string_data . x client ) ) )
    : b _4 ( json_obj_set o `named` ( json_bool > ( string_len . x key ) 0 ) )
    : b _5 ( json_obj_set o `proto` ( json_str_lit ( string_data . x proto ) ) )
    : b _6 ( json_obj_set o `model` ( json_str_lit ( string_data . x model ) ) )
    : b _7 ( json_obj_set o `created` ( json_int . x created ) )
    : b _8 ( json_obj_set o `updated` ( json_int . x updated ) )
    : b _9 ( json_obj_set o `state` ( json_str_lit ( __apis_state_name . x state ) ) )
    : b _10 ( json_obj_set o `prompt_tokens` ( json_int . x nprompt ) )
    : b _11 ( json_obj_set o `tokens` ( json_int . x ntok ) )
    : b _12 ( json_obj_set o `requests` ( json_int . x nreq ) )
    : b _13 ( json_obj_set o `version` ( json_int . x ver ) )
    : b _14 ( json_obj_set o `total_tokens` ( json_int + . x ptotal . x ctotal ) )
    ^ o
}

// The sessions, the most recently active first.
@ apis_list_json s owner → String {
    : ~ ApiSessions st ( locked_take [ApiSessions] g_apis )
    : ~ ( Vec Json ) heads ( vec_new [Json] )
    : ~ ( Vec i ) times ( vec_new [i] )
    : ~ i k 0
    ~ < k ( vec_len [ApiSess] . st list ) {
        : ApiSess x ( vec_at [ApiSess] . st list k )
        ? != 0 ( nurl_str_eq ( string_data . x owner ) owner ) {
            ( vec_push [Json] heads ( __apis_head x ) )
            ( vec_push [i] times . x updated )
        } {}
        = k + k 1
    }
    ( locked_restore [ApiSessions] g_apis st )
    // (a selection sort: there are APIS_KEEP at most)
    : Json arr ( json_arr_new )
    : ~ ( Vec b ) used ( vec_new [b] )
    = k 0
    ~ < k ( vec_len [i] times ) { ( vec_push [b] used F ) = k + k 1 }
    : ~ i round 0
    ~ < round ( vec_len [i] times ) {
        : ~ i pick -1
        : ~ i j 0
        ~ < j ( vec_len [i] times ) {
            ? & ! ( vec_at [b] used j ) | < pick 0 > ( vec_at [i] times j ) ( vec_at [i] times pick ) { = pick j } {}
            = j + j 1
        }
        ( vec_put [b] used pick T )
        : b _p ( json_arr_push arr ( json_clone ( vec_at [Json] heads pick ) ) )
        = round + round 1
    }
    ^ ( json_stringify arr )
}

// Session `id`: its head, and — unless the caller has version `ver`
// already — its messages and last reply; while it generates, the reply so
// far as `live`. "" when there is no such session.
@ apis_get_json i id s owner i ver → String {
    : ~ ApiSessions st ( locked_take [ApiSessions] g_apis )
    : ~ String out ( string_new )
    : ~ i k 0
    ~ < k ( vec_len [ApiSess] . st list ) {
        : ApiSess x ( vec_at [ApiSess] . st list k )
        ? & == . x id id != 0 ( nurl_str_eq ( string_data . x owner ) owner ) {
            : Json o ( __apis_head x )
            : b _1 ( json_obj_set o `think_open` ( json_bool . x think_open ) )
            : Json tags ( json_arr_new )
            : b _1a ( json_arr_push tags ( json_str_lit ( string_data . x topen ) ) )
            : b _1b ( json_arr_push tags ( json_str_lit ( string_data . x tclose ) ) )
            : b _1c ( json_obj_set o `think_tags` tags )
            : b _1n ( json_obj_set o `n_ctx` ( json_int . x nctx ) )
            : b _1f ( json_obj_set o `first` ( json_int . x first ) )
            ? != ver . x ver {
                ?? ( json_parse ( string_data . x msgs ) ) {
                    T ms → { : b _2 ( json_obj_set o `messages` ms ) }
                    F _ → { : b _3 ( json_obj_set o `messages` ( json_arr_new ) ) }
                }
                : b _4 ( json_obj_set o `reply` ( json_str_lit ( string_data . x reply ) ) )
            } {}
            ? == . st live id { : b _5 ( json_obj_set o `live` ( json_str_lit ( string_data . st text ) ) ) } {}
            = out ( json_stringify o )
        } {}
        = k + k 1
    }
    ( locked_restore [ApiSessions] g_apis st )
    ^ out
}
