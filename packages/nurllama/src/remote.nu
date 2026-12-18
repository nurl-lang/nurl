// Copyright (c) 2026 The NURL Project Developers
// SPDX-License-Identifier: MIT OR Apache-2.0
// ============================================================
//  src/remote.nu — remote sessions: an agent's conversation, both ways
//
//  An agent (ncode's /remote) opens a session here and mirrors its
//  conversation into it — the user's turns, its replies, its tool calls,
//  the reply it is streaming now, a question it is waiting on. A browser
//  that opens the session's pairing link adopts it (it becomes the
//  browser's: its nl_client), sees all of that live, and can talk back:
//  a message for the agent, or an answer to its question. The agent
//  collects those by long-polling.
//
//  The agent proves it is the session's with the secret `rem_open` gave
//  it; a browser is the session's owner by its nl_client cookie — the
//  only notion of a user the web UI has.
//
//  The last REM_KEEP sessions are kept, and outlive a restart: every
//  change to what a session holds — its events, inbox, question, title,
//  owner, closing — is written through to the history database
//  (src/history.nu: hist_rem_*) before the request is answered, and
//  rem_restore loads them back before the server listens. The agent's
//  push and poll, and the browser's view, carry on with the same id,
//  secret and cookie. What streams (the live reply, its reasoning, busy)
//  is not written: the agent pushes it afresh. The secret and the owner
//  land on disk with the rest, in $NURLLAMA_HOME/history — never in a log.
//  An agent that finds its session gone (closed and evicted) opens a new
//  one.
//
//  Agent side:
//    ( rem_open s client s cwd s model )           → String  {id, secret, code}
//    ( rem_push i id s secret Json body )          → i       1 adopted, 0 not yet, -1 no such, -2 not yours
//    ( rem_poll i id s secret i ack i wait_ms )    → String  {adopted, inbox:[…]}; "" no such or
//                                                            closed, "!" not yours, "#" too many polls
//    ( rem_close i id s secret )                   → b
//    ( rem_reopen i id s secret )                  → String  {id, code, adopted}; "" no such, "!" not yours
//  Server: ( rem_restore ) → i  the sessions loaded from the history
//  Browser side:
//    ( rem_pair s code s guid )                    → i       the session adopted (-1: no such code)
//    ( rem_list_json s guid )                      → String
//    ( rem_get_json i id s guid i ver )            → String  "" when not this browser's
//    ( rem_say i id s guid s text Json files s context s context_images )  → i  REM_SENT, REM_NONE, REM_FULL
//    ( rem_file_owner i id s secret i fid )  → String  the owner, when the agent was sent upload fid
//    ( rem_answer i id s guid i ask b yes )        → i       … or REM_STALE
//    ( rem_stop i id s guid i turn )               → i       REM_SENT, REM_NONE, REM_FULL: the
//                                                            browser stops the agent's turn
//    ( rem_mcp i id s guid s op s name Json server ) → i     REM_SENT, REM_NONE, REM_FULL: the
//                                                            browser's MCP dialog (op "list",
//                                                            "add", "remove"); the agent pushes
//                                                            its servers as `mcp`
//    ( rem_end i id s guid b drop )                → i       REM_SENT, REM_NONE: the browser
//                                                            disconnects the agent (drop: and
//                                                            deletes the session)
//
//  The inbox is kept until the agent acknowledges it: every entry has a
//  `seq`, and a poll that passes `ack` (the last seq the agent took)
//  drops what it took and gets the rest again — a reply lost on the way
//  (a proxy that gave up on the long poll) loses no message. A poll
//  without `ack` takes the inbox as it hands it out.
// ============================================================

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/ext/json.nu`
$ `stdlib/ext/uuid.nu`
$ `history.nu`
$ `weblog.nu`

: i REM_KEEP 40
: i REM_EVENTS 2000  // events kept per session (the oldest go)
: i REM_EVENTS_BYTES 8388608  // … and their bytes
: i REM_EVENT_MAX 262144  // an event's bytes: a longer one is kept as a note saying so
: i REM_SEEN_MS 45000  // an agent not heard from for this long is away
: i REM_INBOX 64  // messages waiting for an agent that stopped polling
: i REM_FILES 256  // the browser's files an agent may still fetch (the newest)
: i REM_INBOX_BYTES 8388608  // … and their bytes (files' text included)
: i REM_POLLERS 8  // polls waiting at once: the rest of the workers serve the browsers

// What a browser's message or answer came to.
: i REM_SENT 1
: i REM_NONE 0  // no such open session of this browser's
: i REM_FULL -1  // the agent has not taken its inbox: try again later
: i REM_STALE -2  // an answer to a question the agent no longer asks
: i REM_FAIL -3  // the history could not delete it: still there, closed (try again)

: RemSess {
    i id
    String secret  // the agent's
    String code  // the pairing link's
    String owner  // the nl_client that adopted it ("": none yet)
    String client  // "ncode 0.2.0"
    String cwd
    String model
    String title
    i created  // ms
    i updated  // ms: the conversation last changed
    i seen  // ms: the agent last pushed or polled
    ( Vec String ) events  // each one JSON object's text
    String live  // the reply being streamed
    String think  // its reasoning so far
    b busy  // the agent is working
    i ask_id  // the question it waits on (0: none)
    String ask_text
    ( Vec String ) inbox  // for the agent: JSON objects' text
    b closed
    i ver
    b told  // the agent has heard of its current owner
    i ever  // bumped when events come (ver: by every change)
    String tokens  // the agent's token counts, a JSON object's text ("": none)
    i seq  // the last inbox entry's
    i answered  // the question the browser last answered
    i ebytes  // the events' bytes
    i efirst  // events[0]'s number in the session (the ones before it trimmed)
    b resync  // a write of its events failed: the next one writes them all
    b evicted  // let go by rem_open: never written again (its rows are gone)
    // the browser's files the agent was sent (their upload ids): the ones
    // it may fetch (rem_file_ok). Not kept in the history: on a restart
    // they are the ones its inbox still holds
    ( Vec i ) sent
    // the agent's MCP servers as its dialog shows them (a JSON object's
    // text; "": not said). Not kept: the dialog asks for them afresh
    String mcp
    String doing  // what the agent says it is doing now ("": not said)
    i turn  // the turn the agent says it is on (a Stop is of one turn)
}

: RemList {
    ( Vec ( Locked RemSess ) ) list
    i next
    ( Vec i ) gone  // evicted, their rows not yet deleted (a write failed): the next open deletes them
    b known  // the last id given out was read from the history (or there is none): new sessions are written
}

@ __rem0 → ( Locked RemList ) {
    ^ ( locked_new [RemList] @ RemList { ( vec_new [( Locked RemSess )] ) 0 ( vec_new [i] ) F } )
}

: ( Locked RemList ) g_rem ( __rem0 )

@ __rem_token → String {
    : String u ( uuid_v4 )
    : String out ( string_new )
    : ~ i k 0
    ~ < k ( string_len u ) {
        : i c ( string_get u k )
        ? != c 45 { ( string_push_char out c ) } {}
        = k + k 1
    }
    ^ out
}

@ rem_open s client s cwd s model → String {
    : i now ( now_ms )
    : String secret ( __rem_token )
    : String code ( __rem_token )
    : ~ RemList st ( locked_take [RemList] g_rem )
    : ~ i drop_id -1
    // room for one more: the least recently active closed one goes, or
    // else the least recently active one
    ? >= ( vec_len [( Locked RemSess )] . st list ) REM_KEEP {
        : ~ i drop -1
        : ~ i dt -1
        : ~ b dclosed F
        : ~ i j 0
        ~ < j ( vec_len [( Locked RemSess )] . st list ) {
            : ( Locked RemSess ) hy ( vec_at [( Locked RemSess )] . st list j )
            : RemSess y ( locked_take [RemSess] hy )
            ? | < drop 0 | & . y closed ! dclosed & == . y closed dclosed < . y seen dt {
                = drop j
                = dt . y seen
                = dclosed . y closed
            } {}
            ( locked_restore [RemSess] hy y )
            = j + j 1
        }
        ? >= drop 0 {
            ?? ( vec_remove [( Locked RemSess )] . st list drop ) {
                T hd → {
                    // (marked under its own lock: a request holding it now
                    // and saving later writes nothing back)
                    : ~ RemSess dx ( locked_take [RemSess] hd )
                    // (only one whose rows exist has rows to delete: a
                    // session never written may share an id with a
                    // stored one, which must stay)
                    ? . dx evicted {} { = drop_id . dx id }
                    = . dx evicted T
                    ( locked_restore [RemSess] hd dx )
                }
                F → {}
            }
        } {}
    } {}
    // (the history's last id not read yet: read now; still not — a
    // session opened now is not written, so it can replace no row)
    ? & ( hist_open_p ) ! . st known {
        : i nxr ( hist_rem_next )
        ? >= nxr 0 {
            ? > nxr . st next { = . st next nxr } {}
            = . st known T
        } {}
    } {}
    : b persist & ( hist_open_p ) . st known
    = . st next + . st next 1
    : i id . st next
    : ~ RemSess nx @ RemSess {
        id ( string_clone secret ) ( string_clone code ) ( string_new ) ( string_from client ) ( string_from cwd ) ( string_from model ) ( string_new )
        now now now ( vec_new [String] ) ( string_new ) ( string_new ) F 0 ( string_new ) ( vec_new [String] ) F 1 F 1 ( string_new ) 0 0 0 0 F F ( vec_new [i] ) ( string_new ) ( string_new ) 0
    }
    ? persist {} { = . nx evicted T }
    // (an evicted session with rows: queued for deletion whether or not
    // this one is written — the next open that is written deletes it)
    ? >= drop_id 0 { ( vec_push [i] . st gone drop_id ) } {}
    // (written before it is answered: the id is never given out again)
    ? persist {
        ? ( hist_rem_open id ( string_data ( __rem_state nx ) ) . st next . st gone ) {
            ( vec_clear [i] . st gone )
        } {
            // (its opening not written: it is never written later either,
            // so the rows on disk stay the ones the evictions left)
            = . nx evicted T
            ( __rem_wfail id )
        }
    } {}
    ( vec_push [( Locked RemSess )] . st list ( locked_new [RemSess] nx ) )
    ( locked_restore [RemList] g_rem st )
    : Json o ( json_obj_new )
    : b _1 ( json_obj_set o `id` ( json_int id ) )
    : b _2 ( json_obj_set o `secret` ( json_str_lit ( string_data secret ) ) )
    : b _3 ( json_obj_set o `code` ( json_str_lit ( string_data code ) ) )
    ^ ( json_stringify o )
}

// Session `id`'s handle; F when there is none.
@ __rem_find i id → ?( Locked RemSess ) {
    : ~ RemList st ( locked_take [RemList] g_rem )
    : ~ ? ( Locked RemSess ) out @ ?( Locked RemSess ) { F }
    : ~ i k 0
    ~ < k ( vec_len [( Locked RemSess )] . st list ) {
        : ( Locked RemSess ) h ( vec_at [( Locked RemSess )] . st list k )
        : RemSess x ( locked_take [RemSess] h )
        : i xid . x id
        ( locked_restore [RemSess] h x )
        ? == xid id { = out @ ?( Locked RemSess ) { T ( Locked_share [RemSess] h ) } } {}
        = k + k 1
    }
    ( locked_restore [RemList] g_rem st )
    ^ out
}

@ __rem_str Json o s k → String {
    ?? ( json_obj_get o k ) {
        T v → { ? ( json_is_str v ) { ^ ( string_from ( json_str_data v ) ) } {} }
        F → {}
    }
    ^ ( string_new )
}

@ __rem_title s text → String {
    : String t ( string_trim ( string_from text ) )
    : ~ i e 0
    ~ & < e ( string_len t ) & < e 80 != ( string_get t e ) 10 { = e + e 1 }
    // (not inside a character: back to its first byte)
    ~ & & > e 0 < e ( string_len t ) == 128 & ( string_get t e ) 192 { = e - e 1 }
    : String out ( string_substr t 0 e )
    ? < e ( string_len t ) { ( string_push_str out `…` ) } {}
    ^ out
}

// The agent's news: `body` = {events: [...], live, think, busy, ask: {id, text} | null}.
@ rem_push i id s secret Json body → i {
    ?? ( __rem_find id ) {
        T h → {
            : ~ RemSess x ( locked_take [RemSess] h )
            ? == 0 ( nurl_str_eq ( string_data . x secret ) secret ) {
                ( locked_restore [RemSess] h x )
                ^ -2
            } {}
            // (a push that comes after the close changes nothing)
            ? . x closed {
                ( locked_restore [RemSess] h x )
                ^ -1
            } {}
            : i now ( now_ms )
            = . x seen now
            // (what to write through: the events this push adds, and the
            // state when anything kept changes — not the streaming text)
            : i n0 + . x efirst ( vec_len [String] . x events )
            : ~ ( Vec String ) added ( vec_new [String] )
            : String o_title ( string_clone . x title )
            : String o_ask ( string_clone . x ask_text )
            : i o_ask_id . x ask_id
            : String o_tokens ( string_clone . x tokens )
            : String o_model ( string_clone . x model )
            ?? ( json_obj_get body `events` ) {
                T evs → {
                    : ~ i k 0
                    ~ < k ( json_arr_len evs ) {
                        ?? ( json_arr_get evs k ) {
                            T e → {
                                ? & == ( string_len . x title ) 0 != 0 ( nurl_str_eq ( string_data ( __rem_str e `t` ) ) `user` ) {
                                    = . x title ( __rem_title ( string_data ( __rem_str e `text` ) ) )
                                } {}
                                : ~ String et ( json_stringify e )
                                ? > ( string_len et ) REM_EVENT_MAX {
                                    : Json nt ( json_obj_new )
                                    : b _t ( json_obj_set nt `t` ( json_str_lit `note` ) )
                                    : String why ( string_from `(an event of ` )
                                    ( string_push_int why ( string_len et ) )
                                    ( string_push_str why ` bytes is too long to keep)` )
                                    : b _x ( json_obj_set nt `text` ( json_str_lit ( string_data why ) ) )
                                    = et ( json_stringify nt )
                                } {}
                                = . x ebytes + . x ebytes ( string_len et )
                                ( vec_push [String] added ( string_clone et ) )
                                ( vec_push [String] . x events et )
                            }
                            F → {}
                        }
                        = k + k 1
                    }
                    ? > k 0 {
                        = . x updated now
                        = . x ever + . x ever 1
                    } {}
                    ~ & > ( vec_len [String] . x events ) 0 | > ( vec_len [String] . x events ) REM_EVENTS > . x ebytes REM_EVENTS_BYTES {
                        ?? ( vec_remove [String] . x events 0 ) { T d → { = . x ebytes - . x ebytes ( string_len d ) = . x efirst + . x efirst 1 } F → {} }
                    }
                }
                F → {}
            }
            = . x live ( __rem_str body `live` )
            = . x think ( __rem_str body `think` )
            = . x doing ( __rem_str body `doing` )
            ?? ( json_obj_get body `turn` ) { T v → { = . x turn ( json_as_int v ) } F → {} }
            = . x busy ?? ( json_obj_get body `busy` ) { T v → ? ( json_is_bool v ) ( json_bool_val v ) F F → F }
            = . x ask_id 0
            = . x ask_text ( string_new )
            ?? ( json_obj_get body `ask` ) {
                T a → {
                    ? ( json_is_obj a ) {
                        ?? ( json_obj_get a `id` ) { T v → { = . x ask_id ( json_as_int v ) } F → {} }
                        = . x ask_text ( __rem_str a `text` )
                        // (answered already: the agent has not polled the answer yet)
                        ? == . x ask_id . x answered {
                            = . x ask_id 0
                            = . x ask_text ( string_new )
                        } {}
                    } {}
                }
                F → {}
            }
            ?? ( json_obj_get body `model` ) { T v → { ? ( json_is_str v ) { = . x model ( string_from ( json_str_data v ) ) } {} } F → {} }
            ?? ( json_obj_get body `tokens` ) { T v → { ? ( json_is_obj v ) { = . x tokens ( json_stringify v ) } {} } F → {} }
            ?? ( json_obj_get body `mcp` ) { T v → { ? ( json_is_obj v ) { = . x mcp ( json_stringify v ) } {} } F → {} }
            = . x ver + . x ver 1
            ? & ( hist_open_p ) ! . x evicted {
                : b kept | | | | > ( vec_len [String] added ) 0 != o_ask_id . x ask_id ! ( string_eq o_ask . x ask_text ) ! ( string_eq o_title . x title )
                | ! ( string_eq o_tokens . x tokens ) ! ( string_eq o_model . x model )
                ? kept {
                    // (after a failed write, all of them: the rows stay
                    // numbered without a gap)
                    : b full . x resync
                    : b wrote ? full ( hist_rem_events id . x events . x efirst . x efirst ( string_data ( __rem_state x ) ) T )
                    ( hist_rem_events id added n0 . x efirst ( string_data ( __rem_state x ) ) F )
                    = . x resync ! wrote
                    ? wrote {} { ( __rem_wfail id ) }
                } {}
            } {}
            : i adopted ? > ( string_len . x owner ) 0 1 0
            ( locked_restore [RemSess] h x )
            ^ adopted
        }
        F → { ^ -1 }
    }
}

@ __rem_polls0 → ( Locked i ) { ^ ( locked_new [i] 0 ) }

: ( Locked i ) g_rem_polls ( __rem_polls0 )  // polls waiting now

// What the browser said that the agent has not acknowledged (`ack`: the
// last seq it took; -1: it takes what it is handed), waiting up to
// `wait_ms` for something to come. "" when there is no such open session,
// "!" when it is not the caller's, "#" when REM_POLLERS polls wait already.
@ rem_poll i id s secret i ack i wait_ms → String {
    : ~ b room F
    ( locked_update [i] g_rem_polls \ inout i n → v {
        ? < n REM_POLLERS {
            = n + n 1
            = room T
        } {}
    } )
    ? room {} { ^ ( string_from `#` ) }
    : String out ( __rem_poll id secret ack wait_ms )
    ( locked_update [i] g_rem_polls \ inout i n → v { = n - n 1 } )
    ^ out
}

@ __rem_poll i id s secret i ack i wait_ms → String {
    : i until + ( now_ms ) wait_ms
    : ~ b first T
    ~ T {
        ?? ( __rem_find id ) {
            T h → {
                : ~ RemSess x ( locked_take [RemSess] h )
                ? == 0 ( nurl_str_eq ( string_data . x secret ) secret ) {
                    ( locked_restore [RemSess] h x )
                    ^ ( string_from `!` )
                } {}
                ? . x closed {
                    ( locked_restore [RemSess] h x )
                    ^ ( string_new )
                } {}
                = . x seen ( now_ms )
                // what the agent took is gone
                ? & first >= ack 0 {
                    : ~ ( Vec String ) keep ( vec_new [String] )
                    : ~ i k 0
                    ~ < k ( vec_len [String] . x inbox ) {
                        : String e ( vec_at [String] . x inbox k )
                        ? > ( __rem_seq e ) ack { ( vec_push [String] keep ( string_clone e ) ) } {}
                        = k + k 1
                    }
                    ? != ( vec_len [String] keep ) ( vec_len [String] . x inbox ) {
                        = . x inbox keep
                        = . x ver + . x ver 1
                        ( __rem_save x )
                    } {}
                } {}
                = first F
                : i n ( vec_len [String] . x inbox )
                : b news & > ( string_len . x owner ) 0 ! . x told
                ? | | > n 0 news >= ( now_ms ) until {
                    = . x told > ( string_len . x owner ) 0
                    : Json arr ( json_arr_new )
                    : ~ i k 0
                    ~ < k n {
                        ?? ( json_parse ( string_data ( vec_at [String] . x inbox k ) ) ) {
                            T e → { : b _p ( json_arr_push arr e ) }
                            F _ → {}
                        }
                        = k + k 1
                    }
                    ? & < ack 0 > n 0 {
                        = . x inbox ( vec_new [String] )
                        = . x ver + . x ver 1
                        ( __rem_save x )
                    } {}
                    : Json o ( json_obj_new )
                    : b _1 ( json_obj_set o `adopted` ( json_bool > ( string_len . x owner ) 0 ) )
                    : b _2 ( json_obj_set o `inbox` arr )
                    ( locked_restore [RemSess] h x )
                    ^ ( json_stringify o )
                } {}
                ( locked_restore [RemSess] h x )
            }
            F → { ^ ( string_new ) }
        }
        ( sleep_ms 100 )
    }
    ^ ( string_new )
}

// An inbox entry's seq (0: none).
@ __rem_seq String e → i {
    ?? ( json_parse ( string_data e ) ) {
        T j → { ?? ( json_obj_get j `seq` ) { T v → { ^ ( json_as_int v ) } F → {} } }
        F _ → {}
    }
    ^ 0
}

@ rem_close i id s secret → b {
    ?? ( __rem_find id ) {
        T h → {
            : ~ RemSess x ( locked_take [RemSess] h )
            : b ok != 0 ( nurl_str_eq ( string_data . x secret ) secret )
            ? ok {
                = . x closed T
                = . x busy F
                = . x live ( string_new )
                = . x think ( string_new )
                = . x ask_id 0
                = . x ver + . x ver 1
                ( __rem_save x )
            } {}
            ( locked_restore [RemSess] h x )
            ^ ok
        }
        F → { ^ F }
    }
}

// The agent takes up its session again — a resumed ncode (--continue):
// a closed one opens again, with its owner, events, inbox and question
// as they were; an open one stays as it is. "" when there is no such
// session (unknown, or evicted), "!" when the secret is not its.
@ rem_reopen i id s secret → String {
    ?? ( __rem_find id ) {
        T h → {
            : ~ RemSess x ( locked_take [RemSess] h )
            ? == 0 ( nurl_str_eq ( string_data . x secret ) secret ) {
                ( locked_restore [RemSess] h x )
                ^ ( string_from `!` )
            } {}
            : b was . x closed
            = . x closed F
            = . x seen ( now_ms )
            = . x told F
            = . x ver + . x ver 1
            ? was { ( __rem_save x ) } {}
            : Json o ( json_obj_new )
            : b _1 ( json_obj_set o `id` ( json_int . x id ) )
            : b _2 ( json_obj_set o `code` ( json_str_lit ( string_data . x code ) ) )
            : b _3 ( json_obj_set o `adopted` ( json_bool > ( string_len . x owner ) 0 ) )
            ( locked_restore [RemSess] h x )
            ^ ( json_stringify o )
        }
        F → { ^ ( string_new ) }
    }
}

// The browser `guid` adopts the session whose link carries `code` (a
// browser that had it before loses it).
@ rem_pair s code s guid → i {
    ? == ( nurl_str_len code ) 0 { ^ -1 } {}
    : ~ RemList st ( locked_take [RemList] g_rem )
    : ~ i got -1
    : ~ i k 0
    ~ < k ( vec_len [( Locked RemSess )] . st list ) {
        : ( Locked RemSess ) h ( vec_at [( Locked RemSess )] . st list k )
        : ~ RemSess x ( locked_take [RemSess] h )
        ? & ! . x closed != 0 ( nurl_str_eq ( string_data . x code ) code ) {
            = . x owner ( string_from guid )
            = . x told F
            = . x ver + . x ver 1
            = got . x id
            ( __rem_save x )
        } {}
        ( locked_restore [RemSess] h x )
        = k + k 1
    }
    ( locked_restore [RemList] g_rem st )
    ^ got
}

@ __rem_head RemSess x i now → Json {
    : Json o ( json_obj_new )
    : b _1 ( json_obj_set o `id` ( json_int . x id ) )
    : b _2 ( json_obj_set o `title` ( json_str_lit ( string_data . x title ) ) )
    : b _3 ( json_obj_set o `client` ( json_str_lit ( string_data . x client ) ) )
    : b _4 ( json_obj_set o `cwd` ( json_str_lit ( string_data . x cwd ) ) )
    : b _5 ( json_obj_set o `model` ( json_str_lit ( string_data . x model ) ) )
    : b _6 ( json_obj_set o `created` ( json_int . x created ) )
    : b _7 ( json_obj_set o `updated` ( json_int . x updated ) )
    : b _8 ( json_obj_set o `busy` ( json_bool . x busy ) )
    : b _9 ( json_obj_set o `closed` ( json_bool . x closed ) )
    : b _10 ( json_obj_set o `connected` ( json_bool & ! . x closed < - now . x seen REM_SEEN_MS ) )
    : b _11 ( json_obj_set o `version` ( json_int . x ver ) )
    : b _12 ( json_obj_set o `events_version` ( json_int . x ever ) )
    ^ o
}

// The sessions browser `guid` adopted, the most recently active first.
@ rem_list_json s guid → String {
    : i now ( now_ms )
    : ~ RemList st ( locked_take [RemList] g_rem )
    : ~ ( Vec Json ) heads ( vec_new [Json] )
    : ~ ( Vec i ) times ( vec_new [i] )
    : ~ i k 0
    ~ < k ( vec_len [( Locked RemSess )] . st list ) {
        : ( Locked RemSess ) h ( vec_at [( Locked RemSess )] . st list k )
        : RemSess x ( locked_take [RemSess] h )
        ? & > ( string_len . x owner ) 0 != 0 ( nurl_str_eq ( string_data . x owner ) guid ) {
            ( vec_push [Json] heads ( __rem_head x now ) )
            ( vec_push [i] times ? > . x updated . x seen . x updated . x seen )
        } {}
        ( locked_restore [RemSess] h x )
        = k + k 1
    }
    ( locked_restore [RemList] g_rem st )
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

// Session `id` for its owner `guid`: its head, the question it waits on,
// the reply being streamed — and, unless the caller has the events of
// `events_version` `ver` already, its events. "" when it is not this browser's.
@ rem_get_json i id s guid i ver → String {
    ?? ( __rem_find id ) {
        T h → {
            : RemSess x ( locked_take [RemSess] h )
            : String out ( __rem_get x guid ver )
            ( locked_restore [RemSess] h x )
            ^ out
        }
        F → { ^ ( string_new ) }
    }
}

@ __rem_get RemSess x s guid i ver → String {
    ? == 0 ( nurl_str_eq ( string_data . x owner ) guid ) { ^ ( string_new ) } {}
    : Json o ( __rem_head x ( now_ms ) )
    : b _1 ( json_obj_set o `live` ( json_str_lit ( string_data . x live ) ) )
    : b _2 ( json_obj_set o `think` ( json_str_lit ( string_data . x think ) ) )
    : b _2f ( json_obj_set o `efirst` ( json_int . x efirst ) )
    : b _2d ( json_obj_set o `doing` ( json_str_lit ( string_data . x doing ) ) )
    ? > . x ask_id 0 {
        : Json a ( json_obj_new )
        : b _3 ( json_obj_set a `id` ( json_int . x ask_id ) )
        : b _4 ( json_obj_set a `text` ( json_str_lit ( string_data . x ask_text ) ) )
        : b _5 ( json_obj_set o `ask` a )
    } {}
    : b _6 ( json_obj_set o `pending` ( json_int ( vec_len [String] . x inbox ) ) )
    ? > ( string_len . x tokens ) 0 {
        ?? ( json_parse ( string_data . x tokens ) ) { T t → { : b _t ( json_obj_set o `tokens` t ) } F _ → {} }
    } {}
    ? > ( string_len . x mcp ) 0 {
        ?? ( json_parse ( string_data . x mcp ) ) { T t → { : b _m ( json_obj_set o `mcp` t ) } F _ → {} }
    } {}
    ? != ver . x ever {
        : Json arr ( json_arr_new )
        : ~ i k 0
        ~ < k ( vec_len [String] . x events ) {
            ?? ( json_parse ( string_data ( vec_at [String] . x events k ) ) ) {
                T e → { : b _p ( json_arr_push arr e ) }
                F _ → {}
            }
            = k + k 1
        }
        : b _7 ( json_obj_set o `events` arr )
    } {}
    ^ ( json_stringify o )
}

// Queue `msg` (a JSON object, given its `seq` here) for session `id`'s
// agent, if `guid` owns it, it is open and its inbox has room. `ask` > 0:
// `msg` answers that question — only while the agent asks it, and once.
@ __rem_gfloor0 → ( Locked i ) { ^ ( locked_new [i] 0 ) }

// This run's generation floor (gen · 2^32; 0 before rem_restore): a
// session's seqs stay below the next one's, or an ack from before a later
// restart could drop what comes after it.
: ( Locked i ) g_rem_gfloor ( __rem_gfloor0 )

@ __rem_send i id s guid Json msg i ask → i {
    : i gf ( locked_get [i] g_rem_gfloor )
    ?? ( __rem_find id ) {
        T h → {
            : ~ RemSess x ( locked_take [RemSess] h )
            ? | . x closed == 0 ( nurl_str_eq ( string_data . x owner ) guid ) {
                ( locked_restore [RemSess] h x )
                ^ REM_NONE
            } {}
            ? & > ask 0 != ask . x ask_id {
                ( locked_restore [RemSess] h x )
                ^ REM_STALE
            } {}
            : ~ i bytes 0
            : ~ i k 0
            ~ < k ( vec_len [String] . x inbox ) {
                = bytes + bytes ( string_len ( vec_at [String] . x inbox k ) )
                = k + k 1
            }
            // (the room this generation leaves: past it, nothing more is
            // taken until a restart starts the next one)
            ? >= + . x seq 1 + gf 4294967296 {
                ( locked_restore [RemSess] h x )
                ^ REM_FULL
            } {}
            = . x seq + . x seq 1
            : b _q ( json_obj_set msg `seq` ( json_int . x seq ) )
            : String txt ( json_stringify msg )
            ? | >= ( vec_len [String] . x inbox ) REM_INBOX > + bytes ( string_len txt ) REM_INBOX_BYTES {
                = . x seq - . x seq 1
                ( locked_restore [RemSess] h x )
                ^ REM_FULL
            } {}
            ( vec_push [String] . x inbox txt )
            ( __rem_add_files . x sent msg T )
            // (the newest REM_FILES kept: an agent fetches a file soon after)
            ~ > ( vec_len [i] . x sent ) REM_FILES { ?? ( vec_remove [i] . x sent 0 ) { T _o → {} F → {} } }
            // (answered: the browser shows no question until the agent asks again)
            ? > ask 0 {
                = . x answered ask
                = . x ask_id 0
                = . x ask_text ( string_new )
            } {}
            = . x ver + . x ver 1
            ( __rem_save x )
            ( locked_restore [RemSess] h x )
            ^ REM_SENT
        }
        F → { ^ REM_NONE }
    }
}

// `id` added to `ids` when it is not there yet.
@ __rem_add_id inout ( Vec i ) ids i id → v {
    : ~ i j 0
    ~ < j ( vec_len [i] ids ) { ? == ( vec_at [i] ids j ) id { ^ } {} = j + j 1 }
    ( vec_push [i] ids id )
}

// `id` moved to the end of `ids` (the newest: kept the longest), once.
@ __rem_touch_id inout ( Vec i ) ids i id → v {
    : ~ i j 0
    ~ < j ( vec_len [i] ids ) {
        ? == ( vec_at [i] ids j ) id { ?? ( vec_remove [i] ids j ) { T _o → {} F → {} } } { = j + j 1 }
    }
    ( vec_push [i] ids id )
}

// The upload ids of a say message's files, added to `ids` (each once; with
// `fresh`, a message sent now: its ids become the newest).
@ __rem_add_files inout ( Vec i ) ids Json msg b fresh → v {
    ?? ( json_obj_get msg `files` ) {
        T fa → {
            : ~ i k 0
            ~ < k ( json_arr_len fa ) {
                ?? ( json_arr_get fa k ) {
                    T f → { ?? ( json_obj_get f `id` ) { T v → { ? fresh { ( __rem_touch_id ids ( json_as_int v ) ) } { ( __rem_add_id ids ( json_as_int v ) ) } } F → {} } }
                    F → {}
                }
                = k + k 1
            }
        }
        F → {}
    }
}

// The files a restored session's agent may still fetch: those its saved
// state lists — kept apart from the inbox, since an agent acknowledges a
// message before it fetches the message's images, and in the order they
// were sent (the newest last); a state saved before that list was kept:
// those its inbox's messages name.
@ __rem_state_files Json o ( Vec String ) inbox → ( Vec i ) {
    ?? ( json_obj_get o `files` ) {
        T fa → {
            : ~ ( Vec i ) ids ( vec_new [i] )
            : ~ i j 0
            ~ < j ( json_arr_len fa ) { ?? ( json_arr_get fa j ) { T v → { ( __rem_add_id ids ( json_as_int v ) ) } F → {} } = j + j 1 }
            ~ > ( vec_len [i] ids ) REM_FILES { ?? ( vec_remove [i] ids 0 ) { T _o → {} F → {} } }
            ^ ids
        }
        F → {}
    }
    : ~ ( Vec i ) ids ( __rem_inbox_files inbox )
    ~ > ( vec_len [i] ids ) REM_FILES { ?? ( vec_remove [i] ids 0 ) { T _o → {} F → {} } }
    ^ ids
}

// The files an inbox's messages name.
@ __rem_inbox_files ( Vec String ) inbox → ( Vec i ) {
    : ~ ( Vec i ) ids ( vec_new [i] )
    : ~ i k 0
    ~ < k ( vec_len [String] inbox ) {
        ?? ( json_parse ( string_data ( vec_at [String] inbox k ) ) ) { T m → { ( __rem_add_files ids m F ) } F _ → {} }
        = k + k 1
    }
    ^ ids
}

// The owner of session `id` when `secret` is its agent's and the browser
// sent that agent upload `fid`; "" when not.
@ rem_file_owner i id s secret i fid → String {
    ?? ( __rem_find id ) {
        T h → {
            : RemSess x ( locked_take [RemSess] h )
            : ~ String r ( string_new )
            ? ( nurl_str_eq ( string_data . x secret ) secret ) {
                : ~ i k 0
                ~ < k ( vec_len [i] . x sent ) { ? == ( vec_at [i] . x sent k ) fid { = r ( string_clone . x owner ) } {} = k + k 1 }
            } {}
            ( locked_restore [RemSess] h x )
            ^ r
        }
        F → { ^ ( string_new ) }
    }
}

// `text` for the agent, with the files sent along: `files` their heads
// ({id, name, mime, size, and `image` for a PNG or JPEG}) for the
// transcript, `context` what the model gets of them (as a web chat's turn
// has them) and `context_images` the same with the images left out — an
// agent that fetches them (GET /remote/:id/files/:fid) reads that one; it
// is sent only when it differs from `context`.
@ rem_say i id s guid s text Json files s context s context_images → i {
    : Json o ( json_obj_new )
    : b _1 ( json_obj_set o `t` ( json_str_lit `say` ) )
    : b _2 ( json_obj_set o `text` ( json_str_lit text ) )
    ? > ( json_arr_len files ) 0 {
        : b _3 ( json_obj_set o `files` ( json_clone files ) )
        : b _4 ( json_obj_set o `context` ( json_str_lit context ) )
        // (only when the images make it another text: the agent reads
        // `context` when it is not there, and twice the text could
        // overflow the inbox)
        ? ( nurl_str_eq context context_images ) {} { : b _5 ( json_obj_set o `context_images` ( json_str_lit context_images ) ) }
    } {}
    ^ ( __rem_send id guid o 0 )
}

// The answer to question `ask`, which must be the one the agent waits on.
@ rem_answer i id s guid i ask b yes → i {
    ? > ask 0 {} { ^ REM_STALE }
    : Json o ( json_obj_new )
    : b _1 ( json_obj_set o `t` ( json_str_lit `answer` ) )
    : b _2 ( json_obj_set o `id` ( json_int ask ) )
    : b _3 ( json_obj_set o `yes` ( json_bool yes ) )
    ^ ( __rem_send id guid o ask )
}

// The turn session `id`'s agent last said it is on (-1: no such session).
@ rem_turn i id → i {
    ?? ( __rem_find id ) {
        T h → {
            : RemSess x ( locked_get [RemSess] h )
            ^ . x turn
        }
        F → { ^ -1 }
    }
}

// The browser stops the agent's turn (it ends it, and says so).
@ rem_stop i id s guid i turn → i {
    : Json o ( json_obj_new )
    : b _1 ( json_obj_set o `t` ( json_str_lit `stop` ) )
    // (the turn it stops: the agent lets a late one for an earlier turn be)
    : b _2 ( json_obj_set o `turn` ( json_int turn ) )
    ^ ( __rem_send id guid o 0 )
}

// The browser's MCP dialog asks the agent: `op` "list" (its servers, which
// it pushes as `mcp`), "add" (`name`, `server` as .mcp.json writes one) or
// "remove" (`name`).
@ rem_mcp i id s guid s op s name Json server → i {
    : Json o ( json_obj_new )
    : b _1 ( json_obj_set o `t` ( json_str_lit `mcp` ) )
    : b _2 ( json_obj_set o `op` ( json_str_lit op ) )
    : b _3 ( json_obj_set o `name` ( json_str_lit name ) )
    ? ( json_is_obj server ) { : b _4 ( json_obj_set o `server` ( json_clone server ) ) } {}
    ^ ( __rem_send id guid o 0 )
}

// The owner `guid` ends session `id`: it closes as the agent's own close
// closes it — the agent's next push or poll finds no session and stops
// mirroring — and with `drop` it is gone too, from the history and then
// from the list. REM_NONE when it is not this browser's; REM_FAIL when the
// history could not delete it — it stays, closed, for its owner to delete
// again. A restart brings it back as its state was last written: closed,
// unless that write failed too (persistence is best effort: __rem_save
// logs a failure) — never deleted in part.
@ rem_end i id s guid b drop → i {
    : ~ RemList st ( locked_take [RemList] g_rem )
    : ~ i at -1
    : ~ i k 0
    ~ & < at 0 < k ( vec_len [( Locked RemSess )] . st list ) {
        : ( Locked RemSess ) h ( vec_at [( Locked RemSess )] . st list k )
        : RemSess x ( locked_take [RemSess] h )
        ? & == . x id id & > ( string_len . x owner ) 0 != 0 ( nurl_str_eq ( string_data . x owner ) guid ) { = at k } {}
        ( locked_restore [RemSess] h x )
        = k + k 1
    }
    ? < at 0 {
        ( locked_restore [RemList] g_rem st )
        ^ REM_NONE
    } {}
    : ( Locked RemSess ) h ( Locked_share [RemSess] ( vec_at [( Locked RemSess )] . st list at ) )
    : ~ RemSess x ( locked_take [RemSess] h )
    = . x closed T
    = . x busy F
    = . x live ( string_new )
    = . x think ( string_new )
    = . x ask_id 0
    = . x ask_text ( string_new )
    = . x ver + . x ver 1
    : ~ b failed F
    ? drop {
        // (only one whose rows exist has rows to delete: see rem_open)
        ? & ( hist_open_p ) ! . x evicted { = failed ! ( hist_rem_drop id ) } {}
        ? failed {} { = . x evicted T }
    } {}
    ? | ! drop failed { ( __rem_save x ) } {}
    ( locked_restore [RemSess] h x )
    ? & drop ! failed {
        ?? ( vec_remove [( Locked RemSess )] . st list at ) { T _d → {} F → {} }
    } {}
    ( locked_restore [RemList] g_rem st )
    ^ ? failed REM_FAIL REM_SENT
}

// ── persistence ─────────────────────────────────────────────────────

// What of session x outlives a restart, as one JSON object's text (its
// events go as rows of their own: hist_rem_events).
@ __rem_state RemSess x → String {
    : Json o ( json_obj_new )
    : b _1 ( json_obj_set o `secret` ( json_str_lit ( string_data . x secret ) ) )
    : b _2 ( json_obj_set o `code` ( json_str_lit ( string_data . x code ) ) )
    : b _3 ( json_obj_set o `owner` ( json_str_lit ( string_data . x owner ) ) )
    : b _4 ( json_obj_set o `client` ( json_str_lit ( string_data . x client ) ) )
    : b _5 ( json_obj_set o `cwd` ( json_str_lit ( string_data . x cwd ) ) )
    : b _6 ( json_obj_set o `model` ( json_str_lit ( string_data . x model ) ) )
    : b _7 ( json_obj_set o `title` ( json_str_lit ( string_data . x title ) ) )
    : b _8 ( json_obj_set o `created` ( json_int . x created ) )
    : b _9 ( json_obj_set o `updated` ( json_int . x updated ) )
    : b _10 ( json_obj_set o `closed` ( json_bool . x closed ) )
    : b _11 ( json_obj_set o `ebytes` ( json_int . x ebytes ) )
    : b _12 ( json_obj_set o `efirst` ( json_int . x efirst ) )
    : b _13 ( json_obj_set o `seq` ( json_int . x seq ) )
    : b _14 ( json_obj_set o `ask_id` ( json_int . x ask_id ) )
    : b _15 ( json_obj_set o `ask_text` ( json_str_lit ( string_data . x ask_text ) ) )
    : b _16 ( json_obj_set o `answered` ( json_int . x answered ) )
    : b _17 ( json_obj_set o `tokens` ( json_str_lit ( string_data . x tokens ) ) )
    : Json ib ( json_arr_new )
    : ~ i k 0
    ~ < k ( vec_len [String] . x inbox ) {
        : b _p ( json_arr_push ib ( json_str_lit ( string_data ( vec_at [String] . x inbox k ) ) ) )
        = k + k 1
    }
    : b _18 ( json_obj_set o `inbox` ib )
    : Json fs ( json_arr_new )
    = k 0
    ~ < k ( vec_len [i] . x sent ) { : b _f ( json_arr_push fs ( json_int ( vec_at [i] . x sent k ) ) ) = k + k 1 }
    : b _19 ( json_obj_set o `files` fs )
    ^ ( json_stringify o )
}

// A write that did not land: said in the log (never the request's failure).
@ __rem_wfail i id → v {
    : String m ( string_from `remote session ` )
    ( string_push_int m id )
    ( string_push_str m `: could not write it to the history (it may not outlive a restart)` )
    ( weblog ( string_data m ) )
}

// Session x's state, written through (the history being open).
@ __rem_save RemSess x → v {
    ? & ( hist_open_p ) ! . x evicted {
        ? ( hist_rem_head . x id ( string_data ( __rem_state x ) ) ) {} { ( __rem_wfail . x id ) }
    } {}
}

@ __rem_jint Json o s k → i { ^ ?? ( json_obj_get o k ) { T v → ( json_as_int v ) F → 0 } }

@ __rem_jbool Json o s k → b {
    ^ ?? ( json_obj_get o k ) { T v → ? ( json_is_bool v ) ( json_bool_val v ) F F → F }
}

// The sessions the history keeps, back in memory (the last REM_KEEP of
// them; any older ones are dropped from it too) — before the server
// listens. A browser's `?v=` from before is older than any version now.
@ rem_restore → i {
    ? ( hist_open_p ) {} { ^ 0 }
    : ( Vec HistRem ) rs ( hist_rem_load )
    : i now ( now_ms )
    : i nr ( vec_len [HistRem] rs )
    : i skip ? > nr REM_KEEP - nr REM_KEEP 0
    // (seqs from here on start past gen · 2^32, the generation a counter
    // written before anything is restored; with no counter written, no
    // session is restored — they stay on disk for a start that can)
    : i gen ( hist_rem_gen )
    ? > gen 0 {} {
        ( weblog `remote sessions: the restart generation could not be written; none restored (they stay in the history)` )
        // (no id they hold is given out again)
        : ~ RemList st0 ( locked_take [RemList] g_rem )
        : i nx ( hist_rem_next )
        ? >= nx 0 {
            ? > nx . st0 next { = . st0 next nx } {}
            = . st0 known T
        } {}
        ( locked_restore [RemList] g_rem st0 )
        ^ 0
    }
    : i gfloor * gen 4294967296
    ( locked_set [i] g_rem_gfloor gfloor )
    // (more than REM_KEEP kept — an eviction whose delete did not land:
    // the ones rem_open would let go, closed first, then the least
    // recently changed)
    : ~ ( Vec b ) dropv ( vec_new [b] )
    : ~ ( Vec b ) dclosed ( vec_new [b] )
    : ~ ( Vec i ) dupd ( vec_new [i] )
    : ~ i q 0
    ~ < q nr {
        ( vec_push [b] dropv F )
        : HistRem rq ( vec_at [HistRem] rs q )
        ?? ( json_parse ( string_data . rq head ) ) {
            T oq → { ( vec_push [b] dclosed ( __rem_jbool oq `closed` ) ) ( vec_push [i] dupd ( __rem_jint oq `updated` ) ) }
            F _ → { ( vec_push [b] dclosed T ) ( vec_push [i] dupd 0 ) }
        }
        = q + q 1
    }
    : ~ i t 0
    ~ < t skip {
        : ~ i pick -1
        = q 0
        ~ < q nr {
            ? ( vec_at [b] dropv q ) {} {
                ? < pick 0 { = pick q } {
                    : b cq ( vec_at [b] dclosed q )
                    : b cp ( vec_at [b] dclosed pick )
                    ? | & cq ! cp & == cq cp < ( vec_at [i] dupd q ) ( vec_at [i] dupd pick ) { = pick q } {}
                }
            }
            = q + q 1
        }
        ? >= pick 0 { ( vec_put [b] dropv pick T ) } {}
        = t + t 1
    }
    : ~ RemList st ( locked_take [RemList] g_rem )
    : i nxr ( hist_rem_next )
    : ~ i maxid ? < nxr 0 0 nxr
    : ~ i loaded 0
    : ~ i k 0
    ~ < k nr {
        : HistRem r ( vec_at [HistRem] rs k )
        ? > . r id maxid { = maxid . r id } {}
        ? ( vec_at [b] dropv k ) {
            : b _d ( hist_rem_drop . r id )
        } ? ! . r ok {
            // (its events could not be read: not restored as an empty
            // transcript — its rows stay for a later start)
            : String m ( string_from `remote session ` )
            ( string_push_int m . r id )
            ( string_push_str m `: its events could not be read from the history; not restored` )
            ( weblog ( string_data m ) )
        } {
            ?? ( json_parse ( string_data . r head ) ) {
                T o → {
                    : ~ ( Vec String ) inbox ( vec_new [String] )
                    ?? ( json_obj_get o `inbox` ) {
                        T ib → {
                            : ~ i j 0
                            ~ < j ( json_arr_len ib ) {
                                ?? ( json_arr_get ib j ) { T e → { ? ( json_is_str e ) { ( vec_push [String] inbox ( string_from ( json_str_data e ) ) ) } {} } F → {} }
                                = j + j 1
                            }
                        }
                        F → {}
                    }
                    : ~ ( Vec String ) evs ( vec_new [String] )
                    : ~ i eb 0
                    : ~ i j 0
                    ~ < j ( vec_len [String] . r events ) {
                        : String e ( vec_at [String] . r events j )
                        = eb + eb ( string_len e )
                        ( vec_push [String] evs ( string_clone e ) )
                        = j + j 1
                    }
                    : i ef ? > ( vec_len [String] evs ) 0 . r n0 ( __rem_jint o `efirst` )
                    // (rows whose numbers have a gap — a write lost before a
                    // crash: renumbered by writing them all at the next change)
                    : b gap & > ( vec_len [String] evs ) 0 != + . r n0 ( vec_len [String] evs ) + . r nlast 1
                    // (the next message's seq: past any given out before the
                    // restart — one whose state did not get written may
                    // have reached the agent, whose ack must not drop what
                    // comes now: gen · 2^32, the generation a durable
                    // counter; and past the inbox kept)
                    : i sq0 ( __rem_jint o `seq` )
                    : i sq ? > gfloor sq0 gfloor sq0
                    // (seen now: not "away" at once; versions past any a
                    // browser holds; told again of its owner)
                    ( vec_push [( Locked RemSess )] . st list ( locked_new [RemSess] @ RemSess {
                        . r id ( __rem_str o `secret` ) ( __rem_str o `code` ) ( __rem_str o `owner` ) ( __rem_str o `client` ) ( __rem_str o `cwd` ) ( __rem_str o `model` ) ( __rem_str o `title` )
                        ( __rem_jint o `created` ) ( __rem_jint o `updated` ) now evs ( string_new ) ( string_new ) F ( __rem_jint o `ask_id` ) ( __rem_str o `ask_text` ) inbox
                        ( __rem_jbool o `closed` ) now F now ( __rem_str o `tokens` ) sq ( __rem_jint o `answered` ) eb ef gap F
                        ( __rem_state_files o inbox ) ( string_new ) ( string_new ) 0
                    } ) )
                    = loaded + loaded 1
                }
                F _ → { : b _d2 ( hist_rem_drop . r id ) }
            }
        }
        = k + k 1
    }
    ? > maxid . st next { = . st next maxid } {}
    // (the last id read: new sessions are written; not read — the next
    // open tries again)
    = . st known >= nxr 0
    ( locked_restore [RemList] g_rem st )
    ? > nr 0 {
        : String m ( string_from `remote sessions: ` )
        ( string_push_int m loaded )
        ( string_push_str m ` restored from the history` )
        ( weblog ( string_data m ) )
    } {}
    ^ loaded
}
