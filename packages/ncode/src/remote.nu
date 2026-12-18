// remote.nu — /remote: the session, mirrored to a server and driven from
// a browser as well as from the terminal.
//
// `/remote` opens a session on a nurllama server (the `remote_url` of the
// config) and prints its link; the browser that opens the link adopts the
// session. From then on ncode tells the server everything the transcript
// shows — the user's turns, the replies (live, as they stream), the tool
// calls, a question it waits on — and takes input from both sides: what
// is typed here, and what the browser sends (a message, or the answer to
// a question). `/remote off` closes it.
//
// Two threads talk to the server: a pusher that sends what changed (every
// 200 ms at most) and a poller that long-polls for the browser's input.
// A third reads the keyboard, byte by byte, from the first /remote on.
// None of them prints: what they have to say comes down one channel to the
// main thread, which edits the line (stdlib's line editor) from the keys
// and stops for the browser when it speaks (rin_next). Keys typed while
// the model works wait there too, for the next prompt.
//
//   ( remote_start s url s key s client s cwd s model ) → !String String  the link, or why not
//   ( remote_rejoin s url s key i id s secret s link s model i taken ) → !String String  a saved
//                                       session taken up again: its link, or why not
//   ( remote_ident )                    → ?Json  {url, id, secret, link, taken} of the session on now
//   ( remote_taken i seq )              the main thread took the browser's message `seq`
//   ( remote_stop )                     → String  the session closed ("" when the server was told)
//   ( remote_on )                       → b
//   ( remote_link )                     → String
//   ( remote_user s text b web s files )   ( remote_reply s text s think )   ( remote_live s text s think )
//   ( remote_tokens i context b estimate i prompt i completion i n_ctx i compressed )
//   ( remote_doing s text )   ( remote_id ) → i   ( remote_stop_asked ) → b   ( remote_stop_clear )
//   ( remote_turn_next ) → i   ( remote_turn ) → i
//   ( remote_tool s call s name s args s result s output b err )   ( remote_note s text )   ( remote_busy b on )
//   ( remote_model s model )   ( remote_mcp s state )
//   ( rin_next s prompt ( Vec String ) history )  → String  "L…" typed, "E" end of input,
//                                       "S…" the browser said (text, the files' heads as JSON and
//                                       what the model gets of them, apart by RS), "A<id> <0|1>"
//                                       its answer, "M…" its MCP dialog's request (JSON:
//                                       {op, name, server}), "N…" a notice
//   ( remote_approve s what )           → b      ask both sides

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/option.nu`
$ `stdlib/core/io.nu`
$ `stdlib/std/process.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/random.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/channel.nu`
$ `stdlib/std/term.nu`
$ `stdlib/ext/http.nu`
$ `stdlib/ext/json.nu`

: RemState {
    b on
    i gen  // bumped by every start and stop: an old session's threads see it and go
    String url  // the server's root
    String key  // its bearer token ("" none)
    i id
    String secret
    String link
    ( Vec String ) out  // events not yet sent (JSON objects' text)
    String live  // the reply streaming now
    String think  // … and its reasoning
    b busy
    i ask_id  // the question waiting for an answer (0: none)
    String ask_text
    b dirty
    b adopted
    String model
    b warned  // the server could not be reached (said once, until it answers again)
    i asks  // questions asked so far
    b keys  // the keyboard thread runs: every read of stdin goes through rin_next
    String tokens  // the token counts, a JSON object's text ("": none yet)
    b close_due  // stopped here, but the server was not told: /remote off tries again
    i down_ms  // when an outage was last said (now_ms)
    i taken  // the last browser message (its seq) the main thread took
    String mcp  // the MCP servers as the browser's dialog shows them (JSON; "": not said yet)
    String doing  // what the session is doing now, in a few words ("": not said)
    i turn  // the turn ncode is on (its model requests carry it: a Stop is of one turn)
    i pushed  // the turn the server last heard of (a push that said it went through)
    i pushed0  // … and the one before it: a Stop the browser sent then may come after
    b stopped  // the browser stopped this turn
}

@ __rs0 → ( Locked RemState ) {
    ^ ( locked_new [RemState] @ RemState {
        F 0 ( string_new ) ( string_new ) 0 ( string_new ) ( string_new ) ( vec_new [String] ) ( string_new ) ( string_new )
        F 0 ( string_new ) F F ( string_new ) F 0 F ( string_new ) F 0 0 ( string_new ) ( string_new ) 0 0 0 F
    } )
}

: ( Locked RemState ) g_rs ( __rs0 )

@ __rin0 → ( Channel String ) { ^ ( chan_new [String] ) }

// What the main thread is to act on, from the other threads.
: ( Channel String ) g_rin ( __rin0 )

@ __draft0 → ( Locked String ) { ^ ( locked_new [String] ( string_new ) ) }

// A line half typed when the browser spoke: it is given back next time.
: ( Locked String ) g_draft ( __draft0 )

@ __later0 → ( Locked ( Vec String ) ) { ^ ( locked_new [( Vec String )] ( vec_new [String] ) ) }

// What the browser said while a question waited: the next prompts take it
// first, in the order it came (as it came down g_rin: tagged).
: ( Locked ( Vec String ) ) g_later ( __later0 )

@ __keys0 → ( Locked ( Vec String ) ) { ^ ( locked_new [( Vec String )] ( vec_new [String] ) ) }

// Keys typed before a question was asked: they are the chat's, not the
// answer — the next chat prompt reads them first.
: ( Locked ( Vec String ) ) g_keys ( __keys0 )

// The next message for a prompt: a chat prompt's keys typed earlier first.
@ __rin_recv b chat → String {
    ? chat {
        : ~ ( Vec String ) q ( locked_take [( Vec String )] g_keys )
        : ?String head ? > ( vec_len [String] q ) 0 ( vec_remove [String] q 0 ) @ ?String { F }
        ( locked_restore [( Vec String )] g_keys q )
        ?? head { T m → { ^ ( string_clone m ) } F → {} }
    } {}
    ^ ?? ( chan_recv [String] g_rin ) { T v → v F → ( string_from `K-1` ) }
}

// Before a question: everything already waiting set aside — keys for the
// chat, the browser's for after the question — so only what comes after
// it answers it. T when the input had ended (the question is refused, as
// an end of input at it would be; the chat still sees the end).
@ __rin_set_aside → b {
    : ~ b eof F
    ~ T {
        : ?String got ( chan_try_recv [String] g_rin )
        ?? got {
            T m → {
                ? != 0 ( nurl_str_eq ( string_data m ) `K-1` ) { = eof T } {}
                : ( Locked ( Vec String ) ) to ? == ( string_get m 0 ) 75 g_keys g_later
                : ~ ( Vec String ) q ( locked_take [( Vec String )] to )
                ( vec_push [String] q ( string_clone m ) )
                ( locked_restore [( Vec String )] to q )
            }
            F → { ^ eof }
        }
    }
    ^ eof
}

@ remote_on → b {
    : RemState st ( locked_take [RemState] g_rs )
    : b on . st on
    ( locked_restore [RemState] g_rs st )
    ^ on
}

// The keyboard is read by its thread (from the first /remote on): input
// must come through rin_next even with /remote off.
@ remote_keys → b {
    : RemState st ( locked_take [RemState] g_rs )
    : b on . st keys
    ( locked_restore [RemState] g_rs st )
    ^ on
}

@ remote_link → String {
    : RemState st ( locked_take [RemState] g_rs )
    : String l ( string_clone . st link )
    ( locked_restore [RemState] g_rs st )
    ^ l
}

// ── HTTP ────────────────────────────────────────────────────────────

: RHttp {
    i status
    String body
}

@ __rem_http s method String url s key s secret s body i timeout_ms → !RHttp String {
    : String h ( string_with_cap 160 )
    ( string_push_str h `Content-Type: application/json\r\n` )
    ? > ( nurl_str_len key ) 0 {
        ( string_push_str h `Authorization: Bearer ` )
        ( string_push_str h key )
        ( string_push_str h `\r\n` )
    } {}
    ? > ( nurl_str_len secret ) 0 {
        ( string_push_str h `X-Remote-Secret: ` )
        ( string_push_str h secret )
        ( string_push_str h `\r\n` )
    } {}
    // (no redirect is followed: the token and the secret go to the
    // configured server only)
    : HttpOptions opt @ HttpOptions { timeout_ms 10000 0 0 1 `` }
    ?? ( http_request_with_opts method ( string_data url ) body ( string_data h ) opt ) {
        T r → {
            : i st ( http_status r )
            ? & >= st 300 < st 400 { ^ @ !RHttp String { F ( string_from `the server answered with a redirect: give remote_url as the address it moved to` ) } } {}
            ^ @ !RHttp String { T @ RHttp { st ( string_from ( http_body_str r ) ) } }
        }
        F e → { ^ @ !RHttp String { F ( string_from ( http_err_name e ) ) } }
    }
}

// `h` is a numeric 127.x.y.z address (a name that starts so is not).
@ __rem_is_127 String h → b {
    ? ( string_starts_with h `127.` ) {} { ^ F }
    : ~ i dots 0
    : ~ i k 0
    ~ < k ( string_len h ) {
        : i c ( string_get h k )
        ? == c 46 { = dots + dots 1 } { ? | < c 48 > c 57 { ^ F } {} }
        = k + k 1
    }
    ^ & == dots 3 ! ( string_ends_with h `.` )
}

// Why `url` may not carry the session ("" it may): https, or plain http
// to this machine only — the token, the secret and the transcript are
// not sent in the clear over a network.
@ __rem_url_refused s url → String {
    : String u ( string_to_lower ( string_from url ) )
    ? ( string_starts_with u `https://` ) { ^ ( string_new ) } {}
    ? ( string_starts_with u `http://` ) {} { ^ ( string_from `remote_url must be an http:// or https:// address` ) }
    : String rest ( string_substr u 7 - ( string_len u ) 7 )
    : ~ i e 0
    ~ & < e ( string_len rest ) & != ( string_get rest e ) 47 & != ( string_get rest e ) 63 != ( string_get rest e ) 35 { = e + e 1 }
    : ~ String host ( string_substr rest 0 e )
    ?? ( string_index_of host `@` ) { T at → { = host ( string_substr host + at 1 - ( string_len host ) + at 1 ) } F → {} }
    ? ( string_starts_with host `[` ) {
        ?? ( string_index_of host `]` ) { T b → { = host ( string_substr host 1 - b 1 ) } F → {} }
    } {
        ?? ( string_index_of host `:` ) { T c → { = host ( string_substr host 0 c ) } F → {} }
    }
    : s hs ( string_data host )
    ? | | != 0 ( nurl_str_eq hs `localhost` ) ( __rem_is_127 host ) != 0 ( nurl_str_eq hs `::1` ) { ^ ( string_new ) } {}
    : String m ( string_from `remote_url is plain http to another machine (` )
    ( string_push_str m ( string_data host ) )
    ( string_push_str m `): the token, the session's secret and the conversation would cross the network unencrypted — use https (plain http only to localhost)` )
    ^ m
}

@ __rem_url String root s tail → String {
    : ~ String u ( string_clone root )
    ? ( string_ends_with u `/` ) { = u ( string_substr u 0 - ( string_len u ) 1 ) } {}
    ( string_push_str u tail )
    ^ u
}

@ __rem_sid i id s tail → String {
    : String t ( string_from `/remote/` )
    ( string_push_int t id )
    ( string_push_str t tail )
    ^ t
}

// A file the browser sent with a message (its upload id `fid`), fetched
// from the server with the session's secret: its bytes, or why not.
@ remote_file i fid → !( Vec u ) String {
    : RemState st ( locked_take [RemState] g_rs )
    : String url ( __rem_url . st url ( string_data ( __rem_sid . st id `/files/` ) ) )
    : String key ( string_clone . st key )
    : String secret ( string_clone . st secret )
    ( locked_restore [RemState] g_rs st )
    ( string_push_int url fid )
    : String h ( string_with_cap 160 )
    ? > ( string_len key ) 0 {
        ( string_push_str h `Authorization: Bearer ` )
        ( string_push_str h ( string_data key ) )
        ( string_push_str h `\r\n` )
    } {}
    ( string_push_str h `X-Remote-Secret: ` )
    ( string_push_str h ( string_data secret ) )
    ( string_push_str h `\r\n` )
    : HttpOptions opt @ HttpOptions { 60000 10000 0 0 1 `` }
    ?? ( http_request_with_opts `GET` ( string_data url ) `` ( string_data h ) opt ) {
        T r → {
            : i code ( http_status r )
            ? == code 200 { ^ @ !( Vec u ) String { T ( http_body_bytes r ) } } {}
            : String m ( string_from `HTTP ` )
            ( string_push_int m code )
            ^ @ !( Vec u ) String { F m }
        }
        F e → { ^ @ !( Vec u ) String { F ( string_from ( http_err_name e ) ) } }
    }
}

// ── Start, stop ─────────────────────────────────────────────────────

@ remote_start s url s key s client s cwd s model → !String String {
    : String refused ( __rem_url_refused url )
    ? > ( string_len refused ) 0 { ^ @ !String String { F refused } } {}
    : Json o ( json_obj_new )
    : b _1 ( json_obj_set o `client` ( json_str_lit client ) )
    : b _2 ( json_obj_set o `cwd` ( json_str_lit cwd ) )
    : b _3 ( json_obj_set o `model` ( json_str_lit model ) )
    : String root ( string_from url )
    : String body ( json_stringify o )
    ?? ( __rem_http `POST` ( __rem_url root `/remote/open` ) key `` ( string_data body ) 15000 ) {
        T r → {
            ? != . r status 200 {
                : String m ( string_from `the server answered HTTP ` )
                ( string_push_int m . r status )
                ? == . r status 404 { ( string_push_str m ` — is it a nurllama new enough to have remote sessions?` ) } {}
                ? == . r status 401 { ( string_push_str m ` — it wants a token: remote_key_env (or the API key) names the variable that holds it` ) } {}
                ^ @ !String String { F m }
            } {}
            ?? ( json_parse ( string_data . r body ) ) {
                T j → {
                    : i id ?? ( json_obj_get j `id` ) { T v → ( json_as_int v ) F → -1 }
                    : String secret ?? ( json_obj_get j `secret` ) { T v → ( string_from ( json_str_data v ) ) F → ( string_new ) }
                    : String code ?? ( json_obj_get j `code` ) { T v → ( string_from ( json_str_data v ) ) F → ( string_new ) }
                    ? | < id 0 == ( string_len code ) 0 { ^ @ !String String { F ( string_from `the server's answer is not a remote session` ) } } {}
                    : String link ( __rem_url root `/?pair=` )
                    ( string_push_str link ( string_data code ) )
                    ^ ( __rem_attach root key id secret link model 0 )
                }
                F _ → { ^ @ !String String { F ( string_from `the server's answer is not JSON` ) } }
            }
        }
        F e → {
            : String m ( string_from `cannot reach ` )
            ( string_push_str m url )
            ( string_push_str m `: ` )
            ( string_push_str m ( string_data e ) )
            ^ @ !String String { F m }
        }
    }
}

// Session `id` on server `root` becomes this ncode's: its state set, and
// the threads that talk to the server started (the keyboard's once, for
// good). `taken`: the browser's messages up to this seq were taken (by an
// ncode before, of a saved conversation), and are not to be again. The
// link, or why not.
@ __rem_attach String root s key i id String secret String link s model i taken → !String String {
    : ~ RemState st ( locked_take [RemState] g_rs )
    = . st gen + . st gen 1
    : i gen . st gen
    = . st on T
    = . st url ( string_clone root )
    = . st key ( string_from key )
    = . st id id
    = . st secret secret
    = . st link ( string_clone link )
    = . st out ( vec_new [String] )
    = . st live ( string_new )
    = . st think ( string_new )
    = . st busy F
    = . st ask_id 0
    = . st dirty T
    = . st adopted F
    = . st model ( string_from model )
    = . st warned F
    = . st close_due F
    = . st taken taken
    : b keys . st keys
    ( locked_restore [RemState] g_rs st )
    // the threads: the keyboard's (once, for good), the pusher, the poller
    : ~ b started T
    ? keys {} {
        ?? ( thread_spawn \ → v { ( __key_reader ) } ) {
            T t → {
                ( thread_detach t )
                : ~ RemState sk ( locked_take [RemState] g_rs )
                = . sk keys T
                ( locked_restore [RemState] g_rs sk )
            }
            F _ → { = started F }
        }
    }
    ? started {
        ?? ( thread_spawn \ → v { ( __rem_pusher gen ) } ) { T t → { ( thread_detach t ) } F _ → { = started F } }
    } {}
    ? started {
        ?? ( thread_spawn \ → v { ( __rem_poller gen ) } ) { T t → { ( thread_detach t ) } F _ → { = started F } }
    } {}
    ? started {} {
        // (a thread that did start sees the session gone and ends)
        : String _s ( remote_stop )
        ^ @ !String String { F ( string_from `could not start the threads that talk to the server` ) }
    }
    ^ @ !String String { T link }
}

// Take session `id` up again, as a saved conversation that had it on is
// taken up (--continue, --resume): T its link when the server still has
// it. It may still be open (the ncode before ended without closing it),
// or closed and reopened by its secret (a server that keeps its sessions:
// nurllama's POST /remote/:id/reopen). F why not: the caller opens a new
// one. `taken`: the last of the browser's messages the conversation took
// (its saved remote_ident's), so one the server sends again goes unrun.
@ remote_rejoin s url s key i id s secret s link s model i taken → !String String {
    : String refused ( __rem_url_refused url )
    ? > ( string_len refused ) 0 { ^ @ !String String { F refused } } {}
    : String root ( string_from url )
    ?? ( __rem_http `POST` ( __rem_url root ( string_data ( __rem_sid id `/push` ) ) ) key secret `{}` 15000 ) {
        T r → {
            ? == . r status 200 { ^ ( __rem_attach root key id ( string_from secret ) ( string_from link ) model taken ) } {}
        }
        F e → {
            : String m ( string_from `cannot reach ` )
            ( string_push_str m url )
            ( string_push_str m `: ` )
            ( string_push_str m ( string_data e ) )
            ^ @ !String String { F m }
        }
    }
    ?? ( __rem_http `POST` ( __rem_url root ( string_data ( __rem_sid id `/reopen` ) ) ) key secret `{}` 15000 ) {
        T r → {
            ? == . r status 200 {
                : ~ String l2 ( string_from link )
                ?? ( json_parse ( string_data . r body ) ) {
                    T j → {
                        ?? ( json_obj_get j `code` ) {
                            T c → {
                                = l2 ( __rem_url root `/?pair=` )
                                ( string_push_str l2 ( json_str_data c ) )
                            }
                            F → {}
                        }
                    }
                    F _ → {}
                }
                ^ ( __rem_attach root key id ( string_from secret ) l2 model taken )
            } {}
            : String m ( string_from `the server no longer has it (HTTP ` )
            ( string_push_int m . r status )
            ( string_push_str m `)` )
            ^ @ !String String { F m }
        }
        F e → { ^ @ !String String { F ( string_from ( string_data e ) ) } }
    }
}

// The session on now, as a saved conversation keeps it: {url, id,
// secret, link, taken}; F when /remote is off.

// The main thread took the browser's message `seq` (a turn of the
// conversation now): remote_ident tells it, so a conversation taken up
// again does not take it twice.
@ remote_taken i seq → v {
    : ~ RemState st ( locked_take [RemState] g_rs )
    ? & . st on > seq . st taken { = . st taken seq } {}
    ( locked_restore [RemState] g_rs st )
}

@ remote_ident → ?Json {
    : RemState st ( locked_take [RemState] g_rs )
    ? . st on {} {
        ( locked_restore [RemState] g_rs st )
        ^ @ ?Json { F }
    }
    : Json o ( json_obj_new )
    : b _1 ( json_obj_set o `url` ( json_str_lit ( string_data . st url ) ) )
    : b _2 ( json_obj_set o `id` ( json_int . st id ) )
    : b _3 ( json_obj_set o `secret` ( json_str_lit ( string_data . st secret ) ) )
    : b _4 ( json_obj_set o `link` ( json_str_lit ( string_data . st link ) ) )
    : b _5 ( json_obj_set o `taken` ( json_int . st taken ) )
    ( locked_restore [RemState] g_rs st )
    ^ @ ?Json { T o }
}

// The session closed: what is left is sent, then the server told. ""
// when it was; else why not — the session is closed here all the same,
// and a later call tries to tell the server again.
@ remote_stop → String {
    : ~ RemState st ( locked_take [RemState] g_rs )
    ? . st on {} {
        : b due . st close_due
        : String root ( string_clone . st url )
        : String key ( string_clone . st key )
        : String secret ( string_clone . st secret )
        : i id . st id
        ( locked_restore [RemState] g_rs st )
        ? due { ^ ( __rem_close root key secret id ) } {}
        ^ ( string_new )
    }
    = . st on F
    = . st gen + . st gen 1
    = . st busy F
    = . st live ( string_new )
    = . st think ( string_new )
    = . st ask_id 0
    : String body ( __rem_body st )
    = . st out ( vec_new [String] )
    : String root ( string_clone . st url )
    : String key ( string_clone . st key )
    : String secret ( string_clone . st secret )
    : i id . st id
    ( locked_restore [RemState] g_rs st )
    : !RHttp String _p ( __rem_http `POST` ( __rem_url root ( string_data ( __rem_sid id `/push` ) ) ) ( string_data key ) ( string_data secret ) ( string_data body ) 5000 )
    ^ ( __rem_close root key secret id )
}

// Tell the server the session is closed: "" when it heard (or no longer
// has it), else why not — and then it is still due.
@ __rem_close String root String key String secret i id → String {
    : ~ String why ( string_new )
    ?? ( __rem_http `POST` ( __rem_url root ( string_data ( __rem_sid id `/close` ) ) ) ( string_data key ) ( string_data secret ) `{}` 5000 ) {
        T r → {
            ? | == . r status 200 == . r status 404 {} {
                = why ( string_from `HTTP ` )
                ( string_push_int why . r status )
            }
        }
        F e → { = why e }
    }
    : ~ RemState st ( locked_take [RemState] g_rs )
    ? == . st id id { = . st close_due > ( string_len why ) 0 } {}
    ( locked_restore [RemState] g_rs st )
    ^ why
}

// The session the server was not told is closed: /remote off tries again.
@ remote_close_due → b {
    : RemState st ( locked_take [RemState] g_rs )
    : b due . st close_due
    ( locked_restore [RemState] g_rs st )
    ^ due
}

// ── What the transcript shows ───────────────────────────────────────

@ __rem_add Json e → v {
    : ~ RemState st ( locked_take [RemState] g_rs )
    ? . st on {
        ( vec_push [String] . st out ( json_stringify e ) )
        = . st dirty T
    } {}
    ( locked_restore [RemState] g_rs st )
}

@ __rem_ev s t s text → Json {
    : Json e ( json_obj_new )
    : b _1 ( json_obj_set e `t` ( json_str_lit t ) )
    : b _2 ( json_obj_set e `text` ( json_str_lit text ) )
    ^ e
}

// `files`: the heads of the files the browser sent along, a JSON array's
// text ("" none).
@ remote_user s text b web s files → v {
    : Json e ( __rem_ev `user` text )
    : b _1 ( json_obj_set e `via` ( json_str_lit ? web `browser` `terminal` ) )
    ? > ( nurl_str_len files ) 0 {
        ?? ( json_parse files ) { T f → { : b _2 ( json_obj_set e `files` f ) } F _ → {} }
    } {}
    ( __rem_add e )
}

// How full the context is (`context` tokens — an `estimate` when no
// server counted them — of the model's `n_ctx`, 0 unknown), the tokens of
// every request so far, and how often the conversation was compressed.
@ remote_tokens i context b estimate i prompt i completion i n_ctx i compressed → v {
    : Json o ( json_obj_new )
    : b _1 ( json_obj_set o `context` ( json_int context ) )
    : b _6 ( json_obj_set o `estimate` ( json_bool estimate ) )
    : b _2 ( json_obj_set o `prompt` ( json_int prompt ) )
    : b _3 ( json_obj_set o `completion` ( json_int completion ) )
    : b _4 ( json_obj_set o `n_ctx` ( json_int n_ctx ) )
    : b _5 ( json_obj_set o `compressed` ( json_int compressed ) )
    : ~ RemState st ( locked_take [RemState] g_rs )
    = . st tokens ( json_stringify o )
    = . st dirty T
    ( locked_restore [RemState] g_rs st )
}

@ remote_reply s text s think → v {
    : Json e ( __rem_ev `assistant` text )
    ? > ( nurl_str_len think ) 0 { : b _1 ( json_obj_set e `think` ( json_str_lit think ) ) } {}
    ( __rem_add e )
}

// The most of a call's arguments a tool event carries, in bytes: the
// relay takes an event of up to 256 KiB, and JSON may write a byte as six
// (a control byte as \u00XX) — these at most 192 KiB, the output beside
// them (8000 bytes) at most 47 KiB.
: i REM_ARGS_MAX 32768

// (`call` the transcript's line; `name` and `args` the call whole, for a
// browser that shows the command complete)
@ remote_tool s call s name s args s result s output b err → v {
    : Json e ( __rem_ev `tool` result )
    : b _1 ( json_obj_set e `call` ( json_str_lit call ) )
    : b _1n ( json_obj_set e `name` ( json_str_lit name ) )
    // (at most REM_ARGS_MAX bytes of them: a large write_file's content
    // would make the event more than the relay takes, and it would be lost
    // — call, output and all; how many bytes were left out goes with it)
    : String a ( string_from args )
    ? > ( string_len a ) REM_ARGS_MAX {
        // (cut where a character begins: not inside one's UTF-8 bytes)
        : ~ i cut REM_ARGS_MAX
        ~ & > cut 0 == & ( string_get a cut ) 192 128 { = cut - cut 1 }
        : b _1a ( json_obj_set e `args` ( json_str_lit ( string_data ( string_substr a 0 cut ) ) ) )
        : b _1m ( json_obj_set e `args_more` ( json_int - ( string_len a ) cut ) )
    } { : b _1b ( json_obj_set e `args` ( json_str_lit args ) ) }
    : b _2 ( json_obj_set e `output` ( json_str_lit output ) )
    : b _3 ( json_obj_set e `error` ( json_bool err ) )
    ( __rem_add e )
}

@ remote_note s text → v { ( __rem_add ( __rem_ev `note` text ) ) }

@ remote_error s text → v { ( __rem_add ( __rem_ev `error` text ) ) }

@ remote_live s text s think → v {
    : ~ RemState st ( locked_take [RemState] g_rs )
    ? . st on {
        = . st live ( string_from text )
        = . st think ( string_from think )
        = . st dirty T
    } {}
    ( locked_restore [RemState] g_rs st )
}

@ remote_busy b on → v {
    : ~ RemState st ( locked_take [RemState] g_rs )
    ? . st on {
        = . st busy on
        ? on {} { = . st doing ( string_new ) }
        = . st dirty T
    } {}
    ( locked_restore [RemState] g_rs st )
}

// What the session is doing now, in a few words, for the browser (it
// shows it in place of "working…").
@ remote_doing s text → v {
    : ~ RemState st ( locked_take [RemState] g_rs )
    ? & . st on == 0 ( nurl_str_eq ( string_data . st doing ) text ) {
        = . st doing ( string_from text )
        = . st dirty T
    } {}
    ( locked_restore [RemState] g_rs st )
}

// The relay's id of the session (-1: none is on).
@ remote_id → i {
    : RemState st ( locked_get [RemState] g_rs )
    ^ ? . st on . st id -1
}

// The browser stopped this turn (set by the poller as the Stop comes:
// the main thread is busy with the turn, not reading messages).
@ remote_stop_asked → b {
    // (the flag alone, not a copy of the state: read for every chunk)
    ^ ( locked_apply [RemState b] g_rs \ inout RemState x → b { ^ . x stopped } )
}

@ remote_stop_clear → v {
    : ~ RemState st ( locked_take [RemState] g_rs )
    = . st stopped F
    ( locked_restore [RemState] g_rs st )
}

// A new turn begins: its number (its model requests carry it, and the
// server is told — a browser's Stop is of the turn it was pressed in).
@ remote_turn_next → i {
    : ~ RemState st ( locked_take [RemState] g_rs )
    // (the first from the clock: a session taken up again by another
    // ncode never numbers a turn as one before it did)
    // (this process's first: the Stops it takes start here — one left
    // for an earlier process's turns, delivered late, is not its)
    // (the clock, and 10 random bits beside it: numbers that grow from
    // one process to the next, and that one taken up again after the
    // clock went back does not meet by chance)
    ? == . st turn 0 {
        = . st turn + * ( now_ms ) 1024 & ( rand_u64 ) 1023
        = . st pushed . st turn
        = . st pushed0 . st turn
    } { = . st turn + . st turn 1 }
    // (a Stop of the turn before is done with: the new one begins clear)
    = . st stopped F
    : i t . st turn
    ? . st on { = . st dirty T } {}
    ( locked_restore [RemState] g_rs st )
    ^ t
}

@ remote_turn → i {
    : RemState st ( locked_get [RemState] g_rs )
    ^ . st turn
}

@ remote_model s model → v {
    : ~ RemState st ( locked_take [RemState] g_rs )
    = . st model ( string_from model )
    = . st dirty T
    ( locked_restore [RemState] g_rs st )
}

// The MCP servers as they are now (a JSON object's text: main.nu's
// __mcp_state), for the browser's MCP dialog.
@ remote_mcp s state → v {
    : ~ RemState st ( locked_take [RemState] g_rs )
    = . st mcp ( string_from state )
    = . st dirty T
    ( locked_restore [RemState] g_rs st )
}

// ── The threads ─────────────────────────────────────────────────────

// The push request for `st`: its unsent events and its state now.
@ __rem_body RemState st → String {
    : Json o ( json_obj_new )
    : Json arr ( json_arr_new )
    : ~ i k 0
    ~ < k ( vec_len [String] . st out ) {
        ?? ( json_parse ( string_data ( vec_at [String] . st out k ) ) ) {
            T e → { : b _p ( json_arr_push arr e ) }
            F _ → {}
        }
        = k + k 1
    }
    : b _1 ( json_obj_set o `events` arr )
    : b _2 ( json_obj_set o `live` ( json_str_lit ( string_data . st live ) ) )
    : b _3 ( json_obj_set o `think` ( json_str_lit ( string_data . st think ) ) )
    : b _4 ( json_obj_set o `busy` ( json_bool . st busy ) )
    : b _4d ( json_obj_set o `doing` ( json_str_lit ( string_data . st doing ) ) )
    : b _4t ( json_obj_set o `turn` ( json_int . st turn ) )
    : b _5 ( json_obj_set o `model` ( json_str_lit ( string_data . st model ) ) )
    ? > ( string_len . st tokens ) 0 {
        ?? ( json_parse ( string_data . st tokens ) ) { T t → { : b _9 ( json_obj_set o `tokens` t ) } F _ → {} }
    } {}
    ? > ( string_len . st mcp ) 0 {
        ?? ( json_parse ( string_data . st mcp ) ) { T t → { : b _10 ( json_obj_set o `mcp` t ) } F _ → {} }
    } {}
    ? > . st ask_id 0 {
        : Json a ( json_obj_new )
        : b _6 ( json_obj_set a `id` ( json_int . st ask_id ) )
        : b _7 ( json_obj_set a `text` ( json_str_lit ( string_data . st ask_text ) ) )
        : b _8 ( json_obj_set o `ask` a )
    } {}
    ^ ( json_stringify o )
}

@ __rem_notice s text → v {
    : String m ( string_from `N` )
    ( string_push_str m text )
    : b _s ( chan_send [String] g_rin m )
}

// The session `gen` is over when another started or it stopped.
@ __rem_alive i gen → b {
    : RemState st ( locked_take [RemState] g_rs )
    : b ok & . st on == . st gen gen
    ( locked_restore [RemState] g_rs st )
    ^ ok
}

// The server no longer has the session (closed, or let go for newer
// ones): stop, say so.
@ __rem_lost i gen → v {
    : ~ RemState st ( locked_take [RemState] g_rs )
    : b mine & . st on == . st gen gen
    ? mine {
        = . st on F
        = . st gen + . st gen 1
    } {}
    ( locked_restore [RemState] g_rs st )
    ? mine { ( __rem_notice `remote: the server no longer has this session (it was closed, or let go for newer ones) — /remote opens a new one` ) } {}
}

// A status for the main thread ("C"): the connection's. At a prompt each
// one takes the place of the one before, on the same line.
@ __rem_status s text → v {
    : String m ( string_from `C` )
    ( string_push_str m text )
    : b _s ( chan_send [String] g_rin m )
}

: i REM_DOWN_QUIET_MS 60000  // an outage is said at most once in this long

// What the pusher or the poller found when it reached for the server,
// said only as it changes: the server gone ("trying again"), then back.
// A link that drops and comes back every few seconds says so once a
// minute at most: an outage that begins within REM_DOWN_QUIET_MS of the
// last one said goes unsaid, and so does its end.
@ __rem_reached i gen b ok s why → v {
    : ~ RemState st ( locked_take [RemState] g_rs )
    : ~ i say 0  // 1: gone, 2: back
    ? == . st gen gen {
        ? ok {
            ? . st warned {
                = . st warned F
                = say 2
            } {}
        } {
            : i now ( now_ms )
            ? & ! . st warned >= - now . st down_ms REM_DOWN_QUIET_MS {
                = . st warned T
                = . st down_ms now
                = say 1
            } {}
        }
    } {}
    ( locked_restore [RemState] g_rs st )
    ? == say 1 {
        : String m ( string_from `remote: cannot reach the server (` )
        ( string_push_str m why )
        ( string_push_str m `); trying again` )
        ( __rem_status ( string_data m ) )
    } {}
    ? == say 2 { ( __rem_status `remote: the server answers again` ) } {}
}

@ __rem_set_adopted i gen b adopted → v {
    : ~ RemState st ( locked_take [RemState] g_rs )
    : b news & == . st gen gen & adopted ! . st adopted
    ? == . st gen gen { = . st adopted adopted } {}
    ( locked_restore [RemState] g_rs st )
    ? news { ( __rem_notice `remote: a browser took this session; it follows along and can write to ncode` ) } {}
}

@ __rem_pusher i gen → v {
    ~ T {
        ( sleep_ms 200 )
        : ~ RemState st ( locked_take [RemState] g_rs )
        ? & . st on == . st gen gen {} {
            ( locked_restore [RemState] g_rs st )
            ^
        }
        : b dirty . st dirty
        : String body ? dirty ( __rem_body st ) ( string_new )
        : i sent ( vec_len [String] . st out )
        : i sent_turn . st turn
        = . st dirty F
        : String url ( __rem_url . st url ( string_data ( __rem_sid . st id `/push` ) ) )
        : String key ( string_clone . st key )
        : String secret ( string_clone . st secret )
        ( locked_restore [RemState] g_rs st )
        ? dirty {
            ?? ( __rem_http `POST` url ( string_data key ) ( string_data secret ) ( string_data body ) 15000 ) {
                T r → {
                    ? | == . r status 404 == . r status 403 { ( __rem_lost gen ) ^ } {}
                    ? == . r status 200 {
                        ( __rem_reached gen T `` )
                        // what was sent goes; what came meanwhile stays
                        : ~ RemState s2 ( locked_take [RemState] g_rs )
                        ? == . s2 gen gen {
                            : ~ i k 0
                            ~ & < k sent > ( vec_len [String] . s2 out ) 0 {
                                : ?String _d ( vec_remove [String] . s2 out 0 )
                                = k + k 1
                            }
                            // (the server has heard of this turn)
                            ? > sent_turn . s2 pushed { = . s2 pushed0 . s2 pushed = . s2 pushed sent_turn } {}
                        } {}
                        ( locked_restore [RemState] g_rs s2 )
                        ( __rem_set_adopted gen ( string_contains . r body `"adopted":true` ) )
                    } {
                        : String why ( string_from `HTTP ` )
                        ( string_push_int why . r status )
                        ( __rem_reached gen F ( string_data why ) )
                        ( __rem_redirty gen )
                    }
                }
                F e → {
                    ( __rem_reached gen F ( string_data e ) )
                    ( __rem_redirty gen )
                    ( sleep_ms 2000 )
                }
            }
        } {}
    }
}

@ __rem_redirty i gen → v {
    : ~ RemState st ( locked_take [RemState] g_rs )
    ? == . st gen gen { = . st dirty T } {}
    ( locked_restore [RemState] g_rs st )
}

// The server keeps what the browser said until a poll acknowledges it
// (`ack`: the last `seq` taken), so a reply lost on the way is sent again
// — and one taken already is skipped. A session taken up again starts
// from what its conversation took: what an ncode before took and did not
// acknowledge is let go, not run twice.
@ __rem_poller i gen → v {
    : RemState s0 ( locked_take [RemState] g_rs )
    : ~ i ack ? == . s0 gen gen . s0 taken 0
    ( locked_restore [RemState] g_rs s0 )
    ~ T {
        ? ( __rem_alive gen ) {} { ^ }
        : RemState st ( locked_take [RemState] g_rs )
        // (checked again with the address taken: another session's
        // address must not get this one's ack)
        ? & . st on == . st gen gen {} {
            ( locked_restore [RemState] g_rs st )
            ^
        }
        : String q ( string_from `/poll?wait=20&ack=` )
        ( string_push_int q ack )
        : String url ( __rem_url . st url ( string_data ( __rem_sid . st id ( string_data q ) ) ) )
        : String key ( string_clone . st key )
        : String secret ( string_clone . st secret )
        ( locked_restore [RemState] g_rs st )
        ?? ( __rem_http `GET` url ( string_data key ) ( string_data secret ) `` 35000 ) {
            T r → {
                ? | == . r status 404 == . r status 403 { ( __rem_lost gen ) ^ } {}
                ? ( __rem_alive gen ) {} { ^ }
                ? == . r status 200 {
                    ( __rem_reached gen T `` )
                    ?? ( json_parse ( string_data . r body ) ) {
                        T j → {
                            ?? ( json_obj_get j `adopted` ) { T v → { ( __rem_set_adopted gen ( json_bool_val v ) ) } F → {} }
                            ?? ( json_obj_get j `inbox` ) {
                                T arr → {
                                    : ~ i k 0
                                    ~ < k ( json_arr_len arr ) {
                                        ?? ( json_arr_get arr k ) {
                                            T m → {
                                                : i seq ?? ( json_obj_get m `seq` ) { T v → ( json_as_int v ) F → 0 }
                                                ? | == seq 0 > seq ack {
                                                    ( __rem_take m gen seq )
                                                    ? > seq ack { = ack seq } {}
                                                } {}
                                            }
                                            F → {}
                                        }
                                        = k + k 1
                                    }
                                }
                                F → {}
                            }
                        }
                        F _ → {}
                    }
                } {
                    // (a 503 while idle: nothing to push tells of it)
                    : String why ( string_from `HTTP ` )
                    ( string_push_int why . r status )
                    ( __rem_reached gen F ( string_data why ) )
                    ( sleep_ms 2000 )
                }
            }
            F e → {
                ( __rem_reached gen F ( string_data e ) )
                ( sleep_ms 3000 )
            }
        }
    }
}

// The tag a message of session `gen` goes down g_rin with: "@<gen> ".
@ __rem_tag i gen → String {
    : String o ( string_from `@` )
    ( string_push_int o gen )
    ( string_push_str o ` ` )
    ^ o
}

// One message from the browser of session `gen`, for the main thread
// (tagged: once that session is over, it is dropped).
@ __rem_take Json m i gen i seq → v {
    : s t ?? ( json_obj_get m `t` ) { T v → ( json_str_data v ) F → `` }
    ? != 0 ( nurl_str_eq t `say` ) {
        : String o ( __rem_tag gen )
        ( string_push_str o `S` )
        ?? ( json_obj_get m `text` ) { T v → { ( string_push_str o ( json_str_data v ) ) } F → {} }
        ( string_push_char o 30 )
        ?? ( json_obj_get m `files` ) { T v → { ( string_push_str o ( string_data ( json_stringify v ) ) ) } F → {} }
        ( string_push_char o 30 )
        // (the context without the images when the server sent one: they
        // are fetched and sent to the model as images, main.nu: __img_remote)
        ?? ( json_obj_get m `context_images` ) {
            T v → { ( string_push_str o ( json_str_data v ) ) }
            F → { ?? ( json_obj_get m `context` ) { T v → { ( string_push_str o ( json_str_data v ) ) } F → {} } }
        }
        ( string_push_char o 30 )
        ( string_push_int o seq )
        : b _s ( chan_send [String] g_rin o )
        ^
    } {}
    // (the MCP dialog's request: main.nu's __mcp_remote)
    ? != 0 ( nurl_str_eq t `mcp` ) {
        : String o ( __rem_tag gen )
        ( string_push_str o `M` )
        ( string_push_str o ( string_data ( json_stringify m ) ) )
        : b _s ( chan_send [String] g_rin o )
        ^
    } {}
    // (the browser's Stop: a flag the turn looks at, now)
    ? != 0 ( nurl_str_eq t `stop` ) {
        // (taken under the lock the turn advances under: a Stop of this
        // turn — or of one the server may not have heard was over: the
        // browser meant what was going on — stops it; a late one for a
        // turn before those, or a stranger's, is done with)
        : i st0 ?? ( json_obj_get m `turn` ) { T v → ( json_as_int v ) F → -1 }
        : ~ RemState sq ( locked_take [RemState] g_rs )
        // (any turn from the last the server confirmed hearing of up to
        // this one: a push it took may have had its answer lost)
        // (and only this session's: one replaced meanwhile — /remote off,
        // /remote — takes no Stop of the one before)
        // (from the turn before the last the server confirmed: a Stop sent
        // while it still knew that one may come after the next push)
        : b mine & & . sq on == . sq gen gen | < st0 0 & >= st0 . sq pushed0 <= st0 . sq turn
        ? mine { = . sq stopped T } {}
        : i aid . sq ask_id
        ( locked_restore [RemState] g_rs sq )
        // (a question waiting for its answer is answered no: the turn
        // waiting on it goes on to its end)
        ? & mine > aid 0 {
            : String o ( __rem_tag gen )
            ( string_push_str o `A` )
            ( string_push_int o aid )
            ( string_push_str o ` 0` )
            : b _s ( chan_send [String] g_rin o )
        } {}
        ^
    } {}
    ? != 0 ( nurl_str_eq t `answer` ) {
        : String o ( __rem_tag gen )
        ( string_push_str o `A` )
        ( string_push_int o ?? ( json_obj_get m `id` ) { T v → ( json_as_int v ) F → 0 } )
        ( string_push_str o ? ?? ( json_obj_get m `yes` ) { T v → ( json_bool_val v ) F → F } ` 1` ` 0` )
        : b _s ( chan_send [String] g_rin o )
    } {}
}

// ── Input from both sides ───────────────────────────────────────────

// The keyboard, a byte at a time, as "K<byte>" ("K-1" at the end). A
// terminal's end of input (Ctrl-D on an empty line) leaves the terminal
// there: it is read on (each end said once, 100 ms apart); a pipe's ends
// the thread.
@ __key_reader → v {
    : b tty ( term_is_tty 0 )
    ~ T {
        : ( Vec u ) b ( vec_new [u] )
        // A Windows console's text comes as UTF-8 only through the
        // runtime's own stdin reader (ReadConsoleW), not read(2).
        : ~ i n 0
        ? == ( posix_const `PATH_LIST_SEPARATOR` ) 59 {
            : ( Vec u ) got ( read_n_bytes 1 )
            = n ( vec_len [u] got )
            ? > n 0 { ( vec_push [u] b ( vec_at [u] got 0 ) ) } {}
        } { = n ( posix_read_append 0 b 1 ) }
        : String m ( string_from `K` )
        ( string_push_int m ? > n 0 # i ( vec_at [u] b 0 ) -1 )
        : b _s ( chan_send [String] g_rin m )
        ? > n 0 {} {
            ? tty { ( sleep_ms 100 ) } { ^ }
        }
    }
}

// The session now (its gen; -1 when there is none).
@ __rem_gen_now → i {
    : RemState st ( locked_take [RemState] g_rs )
    : i g ? . st on . st gen -1
    ( locked_restore [RemState] g_rs st )
    ^ g
}

// `m` as the main thread is to take it: a browser's (tagged) only while
// its session goes on, untagged; F when it is to be dropped.
@ __rin_fresh String m → ?String {
    ? == ( string_get m 0 ) 64 {} { ^ @ ?String { T ( string_clone m ) } }
    ?? ( string_index_of m ` ` ) {
        T sp → {
            : i g ?? ( string_to_int ( string_substr m 1 - sp 1 ) ) { T n → n F _ → -2 }
            ? & >= g 0 == g ( __rem_gen_now ) { ^ @ ?String { T ( string_substr m + sp 1 - ( string_len m ) + sp 1 ) } } {}
        }
        F → {}
    }
    ^ @ ?String { F }
}

// The first message put off while a question waited, if any.
@ __rin_later → ?String {
    : ~ ( Vec String ) q ( locked_take [( Vec String )] g_later )
    : ~ ? String out @ ?String { F }
    ~ & ! ( opt_is_some [String] out ) > ( vec_len [String] q ) 0 {
        : ?String head ( vec_remove [String] q 0 )
        ?? head {
            T m → {
                ?? ( __rin_fresh m ) { T f → { = out @ ?String { T ( string_clone f ) } } F → {} }
            }
            F → {}
        }
    }
    ( locked_restore [( Vec String )] g_later q )
    ^ out
}

@ __rin_paint s prompt String buf i pos → v {
    ( nurl_print ( string_data ( _term_repaint_str prompt buf pos ) ) )
    ( flush )
}

// The byte a "K…" message carries.
@ __rin_key String m → i {
    ^ ?? ( string_to_int ( string_substr m 1 - ( string_len m ) 1 ) ) { T n → n F _ → -1 }
}

// The next thing to act on: a line typed at `prompt` ("L…"; "E" at the
// end of input), or what came from the browser ("S…", "A…", "N…"). A
// line half typed when the browser spoke is kept for the next prompt.
@ rin_next s prompt ( Vec String ) history → String { ^ ( __rin_next prompt history T ) }

// rin_next; `chat`: a chat prompt (a question's starts empty, and what is
// half typed at it is not kept as the chat's draft).
@ __rin_next s prompt ( Vec String ) history b chat → String {
    ( flush )
    // what the browser said while a question waited comes first
    ? chat { ?? ( __rin_later ) { T m → { ^ m } F → {} } } {}
    : String buf ( string_with_cap 64 )
    ? chat {
        : String d ( locked_take [String] g_draft )
        ( string_push_str buf ( string_data d ) )
        ( locked_restore [String] g_draft ( string_new ) )
    } {}
    ?? ( term_raw_enable 0 ) {
        T ts → {
            : ~ _TermEd ed ( _term_ed_new history )
            = . ed pos ( string_len buf )
            ( __rin_paint prompt buf . ed pos )
            ~ == . ed done 0 {
                : String m0 ( __rin_recv chat )
                : ?String fm ( __rin_fresh m0 )
                ? ( opt_is_some [String] fm ) {} { continue }
                : String m ?? fm { T v → ( string_clone v ) F → ( string_new ) }
                ? == ( string_get m 0 ) 75 {
                    = ed ( _term_feed ed buf ( __rin_key m ) history )
                    ? & == . ed done 0 & == . ed utf8_need 0 == . ed esc 0 {
                        ( __rin_paint prompt buf . ed pos )
                    } {}
                } {
                    // the browser first: the line waits for later
                    ? chat { ( locked_set [String] g_draft ( string_clone buf ) ) } {}
                    ( term_raw_disable ts )
                    ( nurl_print `\r` )
                    ( nurl_print ( string_data ( ansi_clear_line ) ) )
                    ( flush )
                    ^ m
                }
            }
            ( term_raw_disable ts )
            ( nurl_print `\n` )
            ? == . ed done 1 {
                : String o ( string_from `L` )
                ( string_push_str o ( string_data buf ) )
                ^ o
            } {}
            ^ ( string_from `E` )
        }
        F → {}
    }
    // no terminal to edit on: lines as the bytes come
    ( nurl_print prompt )
    ( flush )
    ~ T {
        : String m0 ( __rin_recv chat )
        : ?String fm ( __rin_fresh m0 )
        ? ( opt_is_some [String] fm ) {} { continue }
        : String m ?? fm { T v → ( string_clone v ) F → ( string_new ) }
        ? == ( string_get m 0 ) 75 {
            : i c ( __rin_key m )
            ? | < c 0 == c 10 {
                ? & < c 0 == ( string_len buf ) 0 { ^ ( string_from `E` ) } {}
                : String o ( string_from `L` )
                ( string_push_str o ( string_data ( string_trim_end buf ) ) )
                ^ o
            } {}
            ( string_push_char buf c )
        } {
            ? chat { ( locked_set [String] g_draft ( string_clone buf ) ) } {}
            ( nurl_print `\n` )
            ^ m
        }
    }
    ^ ( string_from `E` )
}

// May the tool go ahead? Asked here and in the browser; the first answer
// counts.
@ remote_approve s what → b {
    // (before the question is out: no answer to it can be set aside)
    ? ( __rin_set_aside ) {
        ( nurl_print `\n` )
        ( nurl_print what )
        ( nurl_print `\n  (input ended: not allowed)\n` )
        ( remote_note `not allowed` )
        ^ F
    } {}
    : ~ RemState st ( locked_take [RemState] g_rs )
    = . st asks + . st asks 1
    : i id . st asks
    = . st ask_id id
    = . st ask_text ( string_from what )
    = . st dirty T
    ( locked_restore [RemState] g_rs st )
    ( nurl_print `\n` )
    ( nurl_print what )
    ( nurl_print `\n` )
    : ~ ( Vec String ) later ( vec_new [String] )
    : ~ b yes F
    : ( Vec String ) none ( vec_new [String] )
    // (a Stop that came as the question went out — before it had an id
    // to answer — ends the asking at once: not allowed)
    ~ ! ( remote_stop_asked ) {
        : String m ( __rin_next `  allow? [y/N] (or answer in the browser) ` none F )
        : i k ? > ( string_len m ) 0 ( string_get m 0 ) 69
        ? == k 76 {
            : String a ( string_trim ( string_substr m 1 - ( string_len m ) 1 ) )
            = yes | != 0 ( nurl_str_eq ( string_data a ) `y` ) != 0 ( nurl_str_eq ( string_data a ) `yes` )
            break
        } {}
        ? == k 69 { break } {}
        ? == k 65 {
            : String a ( string_substr m 1 - ( string_len m ) 1 )
            : String want ( string_new )
            ( string_push_int want id )
            ( string_push_str want ` ` )
            ? ( string_starts_with a ( string_data want ) ) {
                = yes ( string_ends_with a ` 1` )
                ( nurl_print ? yes `  (allowed in the browser)\n` `  (refused in the browser)\n` )
                break
            } {}
            continue
        } {}
        ? | == k 78 == k 67 {
            ( nurl_print ( string_data ( string_substr m 1 - ( string_len m ) 1 ) ) )
            ( nurl_print `\n` )
            continue
        } {}
        // (kept for after the tool, tagged as it came: a session closed
        // meanwhile drops it)
        : String tagged ( __rem_tag ( __rem_gen_now ) )
        ( string_push_str tagged ( string_data m ) )
        ( vec_push [String] later tagged )
    }
    : ~ RemState s2 ( locked_take [RemState] g_rs )
    = . s2 ask_id 0
    = . s2 ask_text ( string_new )
    = . s2 dirty T
    ( locked_restore [RemState] g_rs s2 )
    ( remote_note ? yes `allowed` `not allowed` )
    // what the browser said meanwhile is for after the tool, before
    // anything newer
    : ~ ( Vec String ) q ( locked_take [( Vec String )] g_later )
    : ~ i j 0
    ~ < j ( vec_len [String] later ) {
        ( vec_push [String] q ( string_clone ( vec_at [String] later j ) ) )
        = j + j 1
    }
    ( locked_restore [( Vec String )] g_later q )
    ^ yes
}
