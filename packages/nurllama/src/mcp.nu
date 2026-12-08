// packages/nurllama/src/mcp.nu — the MCP servers the web chat's model
// may call.
//
// They are kept in the config file's "mcp_servers" (src/config.nu), as
// .mcp.json writes them: a program to start ({"command", "args", "env"})
// or a server at an address ({"url", "headers"}) — stdlib/ext/mcp_conn.nu speaks
// to either. The web UI's MCP dialog adds and removes them (POST /web/mcp,
// DELETE /web/mcp/:name). A command runs on this machine, as the user
// nurllama runs as: whoever may use the web UI (its token, when it has
// one) may start one.
//
// A server starts when it is added, or the first time a chat offers the
// tools (mcp_ensure, before the generation lock is taken: a slow start
// holds up that reply only); then it keeps running. Starting one (the program,
// or the HTTP handshake, and its tools/list) runs with no lock held: the
// list is only taken to mark it starting and to keep what came of it —
// and only when the server is still the one that was started (`gen`: a
// server added again under its name is another). One that would not start
// is tried again a minute later at the soonest.
//
// A tool goes to the model under its own name; a name already taken (by
// another server's tool, or by a name made here) goes as
// `<server>__<tool>`, numbered when that is taken too. A chat keeps the
// names it offered (mcp_offer): its calls go to the server and the tool
// that name meant then, or fail when that server was removed or replaced
// meanwhile — never to another that has the name now.
//
// A call is sent once. A call runs inside a reply, under the generation
// lock (api.nu), so a server is never started again inside one: one that
// had exited before the call, or that ended its HTTP session (it did not
// take the call), is started again on a thread of its own and the call
// fails at once, not made — the model is told it may call again; one that
// exited or broke off in the middle of a call may have done it, so that
// call is reported as of unknown outcome (never sent again) and the
// server started again the same way for the next one.
//
//   ( mcp_load root )             the config's servers (none started yet)
//   ( mcp_any )                 → b       any configured
//   ( mcp_list_json )           → Json    [{name, type, line, status, error, tools}]
//   ( mcp_add root name ent )   → String  why not ("": saved, and started — or failed, said in the list)
//   ( mcp_remove root name inout why ) → i  1 stopped and no longer saved, 0 no such, -1 not saved (why)
//   ( mcp_ensure )                        every server that is due, started
//   ( mcp_offer )               → McpOffer the running servers' tools, as OpenAI tools, and what each names
//   ( mcp_starting_names )      → String  the servers being started now ("a, b")
//   ( mcp_call offer name args ) → McpText the tool's result, or why it failed

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/time.nu`
$ `stdlib/ext/json.nu`
$ `stdlib/ext/mcp_conn.nu`
$ `config.nu`
$ `weblog.nu`

: i MCP_IDLE 0  // not started yet, or to be started again
: i MCP_UP 1
: i MCP_FAILED 2
: i MCP_STARTING 3  // being started, with no lock held
: i MCP_RETRY_MS 60000  // a server that would not start is tried again after this long
: i MCP_OUT_MAX 32768  // a result's bytes the model is given (the rest is said to be left out)

: McpSrv {
    String name
    Json ent  // as the config keeps it
    i gen  // which server of that name it is: one added again gets a new one
    i state
    String err  // why it does not run ("" when it does)
    i tried  // when it was last started (ms)
    // its client, under a lock of its own: a call runs holding that one,
    // not the list's (the list is read and changed while it runs), and
    // the client never leaves it — a program's handle is one thread's at
    // a time. A start makes a new lock: a call still holding the old one
    // ends on the old client.
    ( Locked McpConn ) conn
    ( Vec Json ) tools  // its tools/list entries
}

@ __mcp0 → ( Locked ( Vec McpSrv ) ) { ^ ( locked_new [( Vec McpSrv )] ( vec_new [McpSrv] ) ) }

: ( Locked ( Vec McpSrv ) ) g_mcp ( __mcp0 )
: ~ i g_mcp_gen 0  // the last `gen` given out (changed under g_mcp only)

@ __mcp_srv s name Json ent → McpSrv {
    = g_mcp_gen + g_mcp_gen 1
    ^ @ McpSrv { ( string_from name ) ( json_clone ent ) g_mcp_gen MCP_IDLE ( string_new ) 0 ( locked_new [McpConn] ( mcp_conn_none ) ) ( vec_new [Json] ) }
}

@ __mcp_log s name s what → v {
    : String m ( string_from `MCP server '` )
    ( string_push_str m name )
    ( string_push_str m `': ` )
    ( string_push_str m what )
    ( weblog ( string_data m ) )
}

@ __mcp_find ( Vec McpSrv ) v s name → i {
    : ~ i k 0
    ~ < k ( vec_len [McpSrv] v ) {
        ? != 0 ( nurl_str_eq ( string_data . ( vec_at [McpSrv] v k ) name ) name ) { ^ k } {}
        = k + k 1
    }
    ^ -1
}

// ── starting ────────────────────────────────────────────────────────

// A start to make: taken under the list's lock, run with none.
: McpJob {
    String name
    Json ent
    i gen
}

// What came of it.
: McpStarted {
    b up
    String err
    ( Locked McpConn ) conn  // its client (the lock it is to be kept under)
    ( Vec Json ) tools
}

// Mark the server at `k` of `v` starting: its job.
@ __mcp_job inout ( Vec McpSrv ) v i k → McpJob {
    : McpSrv x ( vec_at [McpSrv] v k )
    : McpJob j @ McpJob { ( string_clone . x name ) ( json_clone . x ent ) . x gen }
    : b _u ( vec_update [McpSrv] v k \ inout McpSrv y → v {
        = . y state MCP_STARTING
        = . y tried ( now_ms )
    } )
    ^ j
}

// Start the server (no lock held): its client and tools, or why not.
@ __mcp_open McpJob j → McpStarted {
    : ~ String warn ( string_new )
    : !McpConn String got ( mcp_conn_open . j ent `nurllama` ( pkg_version ) warn )
    ? > ( string_len warn ) 0 { ( __mcp_log ( string_data . j name ) ( string_data warn ) ) } {}
    : ( Locked McpConn ) lc ( locked_new [McpConn] ( mcp_conn_none ) )
    ?? got {
        T c → {
            ?? ( mcp_conn_tools c ) {
                T ts → {
                    ( locked_set [McpConn] lc c )
                    ^ @ McpStarted { T ( string_new ) lc ts }
                }
                F e → {
                    : String m ( string_from `tools/list: ` )
                    ( string_push_str m ( string_data . e msg ) )
                    ^ @ McpStarted { F m lc ( vec_new [Json] ) }
                }
            }
        }
        F e → { ^ @ McpStarted { F e lc ( vec_new [Json] ) } }
    }
}

// Keep what came of `j`'s start — when the server is still the one that
// was started, and still starting (one removed, or added again, meanwhile
// is not changed: the client goes, and a program with it).
@ __mcp_commit McpJob j McpStarted r → v {
    : ~ ( Vec McpSrv ) v ( locked_take [( Vec McpSrv )] g_mcp )
    : i at ( __mcp_find v ( string_data . j name ) )
    : ~ b kept F
    ? >= at 0 {
        : McpSrv x ( vec_at [McpSrv] v at )
        ? & == . x gen . j gen == . x state MCP_STARTING {
            = kept T
            : b _u ( vec_update [McpSrv] v at \ inout McpSrv y → v {
                ? . r up {
                    = . y state MCP_UP
                    = . y err ( string_new )
                    = . y conn ( Locked_share [McpConn] . r conn )
                    = . y tools ( vec_clone [Json] . r tools )
                } {
                    = . y state MCP_FAILED
                    = . y err ( string_clone . r err )
                    = . y conn ( locked_new [McpConn] ( mcp_conn_none ) )
                    = . y tools ( vec_new [Json] )
                }
            } )
        } {}
    } {}
    ( locked_restore [( Vec McpSrv )] g_mcp v )
    ? kept {
        ? . r up {
            : String m ( string_from `started, ` )
            ( string_push_int m ( vec_len [Json] . r tools ) )
            ( string_push_str m ` tool(s)` )
            ( __mcp_log ( string_data . j name ) ( string_data m ) )
        } {
            : String m ( string_from `not started: ` )
            ( string_push_str m ( string_data . r err ) )
            ( __mcp_log ( string_data . j name ) ( string_data m ) )
        }
    } {}
}

@ __mcp_run McpJob j → v { ( __mcp_commit j ( __mcp_open j ) ) }

// Start the server `name` (its `gen`) again on a thread of its own, and
// return at once: T when that start was begun (F: it was removed or
// replaced, or is being started already). Its state is "starting" until
// it has run (__mcp_commit keeps what came of it).
@ __mcp_restart s name i gen → b {
    : ~ ( Vec McpSrv ) v ( locked_take [( Vec McpSrv )] g_mcp )
    : i at ( __mcp_find v name )
    : b mine & >= at 0 ? >= at 0 & == . ( vec_at [McpSrv] v at ) gen gen != . ( vec_at [McpSrv] v at ) state MCP_STARTING F
    ? mine {} {
        ( locked_restore [( Vec McpSrv )] g_mcp v )
        ^ F
    }
    : McpJob j ( __mcp_job v at )
    ( locked_restore [( Vec McpSrv )] g_mcp v )
    : McpJob j2 @ McpJob { ( string_clone . j name ) ( json_clone . j ent ) . j gen }
    ?? ( thread_spawn_owned \ → v { ( __mcp_run j2 ) } ) {
        T t → { ( thread_detach t ) }
        F _ → {
            // (no thread: what came of it is that it was not started)
            ( __mcp_commit j @ McpStarted { F ( string_from `could not start a thread to start it on` ) ( locked_new [McpConn] ( mcp_conn_none ) ) ( vec_new [Json] ) } )
            ^ F
        }
    }
    ^ T
}

// ── the list ────────────────────────────────────────────────────────

// The config's servers, `v`'s, with `name` set to `ent` (F: left out).
@ __mcp_obj ( Vec McpSrv ) v s name ? Json ent → Json {
    : Json o ( json_obj_new )
    : ~ i k 0
    ~ < k ( vec_len [McpSrv] v ) {
        : McpSrv x ( vec_at [McpSrv] v k )
        ? != 0 ( nurl_str_eq ( string_data . x name ) name ) {} { : b _s ( json_obj_set o ( string_data . x name ) ( json_clone . x ent ) ) }
        = k + k 1
    }
    ?? ent { T e → { : b _e ( json_obj_set o name ( json_clone e ) ) } F → {} }
    ^ o
}

@ mcp_load String root → v {
    : ~ ( Vec McpSrv ) v ( locked_take [( Vec McpSrv )] g_mcp )
    = v ( vec_new [McpSrv] )
    ?? ( cfg_mcp_load root ) {
        T ms → {
            : ( Vec String ) ks ( json_obj_keys ms )
            : ~ i k 0
            ~ < k ( vec_len [String] ks ) {
                ?? ( json_obj_get ms ( string_data ( vec_at [String] ks k ) ) ) {
                    T e → { ( vec_push [McpSrv] v ( __mcp_srv ( string_data ( vec_at [String] ks k ) ) e ) ) }
                    F → {}
                }
                = k + k 1
            }
        }
        F e → {
            : String m ( string_from `MCP servers not loaded: ` )
            ( string_push_str m ( string_data e ) )
            ( weblog ( string_data m ) )
        }
    }
    ( locked_restore [( Vec McpSrv )] g_mcp v )
}

@ mcp_any → b {
    : ( Vec McpSrv ) v ( locked_take [( Vec McpSrv )] g_mcp )
    : b any > ( vec_len [McpSrv] v ) 0
    ( locked_restore [( Vec McpSrv )] g_mcp v )
    ^ any
}

// A server's name: 1 to 64 of [A-Za-z0-9_.-].
@ __mcp_name_ok s name → b {
    : i n ( nurl_str_len name )
    ? | == n 0 > n 64 { ^ F } {}
    : String t ( string_from name )
    : ~ i k 0
    ~ < k n {
        : i c ( string_get t k )
        ? | | & >= c 48 <= c 57 & >= c 65 <= c 90 | | & >= c 97 <= c 122 == c 95 | == c 45 == c 46 {} { ^ F }
        = k + k 1
    }
    ^ T
}

@ mcp_add String root s name Json ent → String {
    ? ( __mcp_name_ok name ) {} { ^ ( string_from `a server's name is 1 to 64 letters, digits, _ . or -` ) }
    : String bad ( mcp_entry_check ent )
    ? > ( string_len bad ) 0 { ^ bad } {}
    : ~ ( Vec McpSrv ) v ( locked_take [( Vec McpSrv )] g_mcp )
    // saved first: a server the config cannot keep is not started
    : String why ( cfg_mcp_store root ( __mcp_obj v name @ ?Json { T ( json_clone ent ) } ) )
    ? > ( string_len why ) 0 {
        ( locked_restore [( Vec McpSrv )] g_mcp v )
        ^ why
    } {}
    : i at ( __mcp_find v name )
    ? >= at 0 { : ?McpSrv _old ( vec_remove [McpSrv] v at ) } {}
    ( vec_push [McpSrv] v ( __mcp_srv name ent ) )
    : McpJob j ( __mcp_job v - ( vec_len [McpSrv] v ) 1 )
    ( locked_restore [( Vec McpSrv )] g_mcp v )
    ( __mcp_run j )
    ^ ( string_new )
}

@ mcp_remove String root s name inout String why → i {
    : ~ ( Vec McpSrv ) v ( locked_take [( Vec McpSrv )] g_mcp )
    : i at ( __mcp_find v name )
    ? < at 0 {
        ( locked_restore [( Vec McpSrv )] g_mcp v )
        ^ 0
    } {}
    = why ( cfg_mcp_store root ( __mcp_obj v name @ ?Json { F } ) )
    ? > ( string_len why ) 0 {
        ( locked_restore [( Vec McpSrv )] g_mcp v )
        ^ -1
    } {}
    // (a program ends with its last client)
    : ?McpSrv _gone ( vec_remove [McpSrv] v at )
    ( locked_restore [( Vec McpSrv )] g_mcp v )
    ( __mcp_log name `removed` )
    ^ 1
}

// Whether `x` is to be started now. (One that exited is found by the
// call that would go to it, which starts it first.)
@ __mcp_due McpSrv x i now → b {
    ? == . x state MCP_IDLE { ^ T } {}
    ? == . x state MCP_FAILED { ^ >= - now . x tried MCP_RETRY_MS } {}
    ^ F
}

@ mcp_ensure → v {
    : ~ ( Vec McpSrv ) v ( locked_take [( Vec McpSrv )] g_mcp )
    : i now ( now_ms )
    : ~ ( Vec McpJob ) jobs ( vec_new [McpJob] )
    : ~ i k 0
    ~ < k ( vec_len [McpSrv] v ) {
        ? ( __mcp_due ( vec_at [McpSrv] v k ) now ) { ( vec_push [McpJob] jobs ( __mcp_job v k ) ) } {}
        = k + k 1
    }
    ( locked_restore [( Vec McpSrv )] g_mcp v )
    = k 0
    ~ < k ( vec_len [McpJob] jobs ) {
        ( __mcp_run ( vec_at [McpJob] jobs k ) )
        = k + k 1
    }
}

// ── the tools a chat is offered ─────────────────────────────────────

// A name the model is given, and what it names.
: McpTool {
    String alias  // the model's name for it
    String server
    i gen  // the server's, when it was offered
    String tool  // the server's name for it
}

// A chat's tools: as the model is given them, and what each name means.
: McpOffer {
    Json tools  // OpenAI tools
    ( Vec McpTool ) names
}

@ mcp_offer_none → McpOffer { ^ @ McpOffer { ( json_arr_new ) ( vec_new [McpTool] ) } }

@ __mcp_taken ( Vec McpTool ) out s n → b {
    : ~ i q 0
    ~ < q ( vec_len [McpTool] out ) {
        ? != 0 ( nurl_str_eq ( string_data . ( vec_at [McpTool] out q ) alias ) n ) { ^ T } {}
        = q + q 1
    }
    ^ F
}

// The model's name for `tn` of `server`: its own when free, else
// `<server>__<tool>`, numbered (`_2`, `_3` …) until free — against every
// name given so far, those made here too.
@ __mcp_alias ( Vec McpTool ) out s server String tn → String {
    ? ( __mcp_taken out ( string_data tn ) ) {} { ^ ( string_clone tn ) }
    : String base ( string_from server )
    ( string_push_str base `__` )
    ( string_push_str base ( string_data tn ) )
    ? ( __mcp_taken out ( string_data base ) ) {} { ^ base }
    : ~ i n 2
    ~ T {
        : String c ( string_clone base )
        ( string_push_str c `_` )
        ( string_push_int c n )
        ? ( __mcp_taken out ( string_data c ) ) {} { ^ c }
        = n + n 1
    }
    ^ base
}

@ __mcp_fn Json tool String alias → Json {
    : Json f ( json_obj_new )
    : b _1 ( json_obj_set f `name` ( json_str_lit ( string_data alias ) ) )
    ?? ( json_obj_get tool `description` ) { T d → { : b _2 ( json_obj_set f `description` ( json_clone d ) ) } F → {} }
    : Json params ?? ( json_obj_get tool `inputSchema` ) {
        T sc → ( json_clone sc )
        F → {
            : Json e ( json_obj_new )
            : b _3 ( json_obj_set e `type` ( json_str_lit `object` ) )
            : b _4 ( json_obj_set e `properties` ( json_obj_new ) )
            e
        }
    }
    : b _5 ( json_obj_set f `parameters` params )
    : Json t ( json_obj_new )
    : b _6 ( json_obj_set t `type` ( json_str_lit `function` ) )
    : b _7 ( json_obj_set t `function` f )
    ^ t
}

@ mcp_offer → McpOffer {
    : ( Vec McpSrv ) v ( locked_take [( Vec McpSrv )] g_mcp )
    : ~ ( Vec McpTool ) out ( vec_new [McpTool] )
    : Json arr ( json_arr_new )
    : ~ i k 0
    ~ < k ( vec_len [McpSrv] v ) {
        : McpSrv x ( vec_at [McpSrv] v k )
        ? == . x state MCP_UP {
            : ~ i t 0
            ~ < t ( vec_len [Json] . x tools ) {
                : Json tool ( vec_at [Json] . x tools t )
                : String tn ( string_from ?? ( json_obj_get tool `name` ) { T n → ( json_as_str n ) F → `` } )
                ? > ( string_len tn ) 0 {
                    : String al ( __mcp_alias out ( string_data . x name ) tn )
                    : b _p ( json_arr_push arr ( __mcp_fn tool al ) )
                    ( vec_push [McpTool] out @ McpTool { al ( string_clone . x name ) . x gen tn } )
                } {}
                = t + t 1
            }
        } {}
        = k + k 1
    }
    ( locked_restore [( Vec McpSrv )] g_mcp v )
    ^ @ McpOffer { arr out }
}

// The servers being started now (another request started them), by
// name, comma-separated ("" none).
@ mcp_starting_names → String {
    : ( Vec McpSrv ) v ( locked_take [( Vec McpSrv )] g_mcp )
    : ~ String out ( string_new )
    : ~ i k 0
    ~ < k ( vec_len [McpSrv] v ) {
        : McpSrv x ( vec_at [McpSrv] v k )
        ? == . x state MCP_STARTING {
            ? > ( string_len out ) 0 { ( string_push_str out `, ` ) } {}
            ( string_push_str out ( string_data . x name ) )
        } {}
        = k + k 1
    }
    ( locked_restore [( Vec McpSrv )] g_mcp v )
    ^ out
}

@ mcp_list_json → Json {
    : ( Vec McpSrv ) v ( locked_take [( Vec McpSrv )] g_mcp )
    : Json arr ( json_arr_new )
    : ~ i k 0
    ~ < k ( vec_len [McpSrv] v ) {
        : McpSrv x ( vec_at [McpSrv] v k )
        : Json o ( json_obj_new )
        : b _1 ( json_obj_set o `name` ( json_str_lit ( string_data . x name ) ) )
        : b _2 ( json_obj_set o `type` ( json_str_lit ? ( json_obj_has . x ent `url` ) `url` `command` ) )
        : b _3 ( json_obj_set o `line` ( json_str_lit ( string_data ( mcp_entry_line . x ent ) ) ) )
        // (as last seen: a server that exited is found by the next call)
        : s st ? == . x state MCP_UP `running` ? == . x state MCP_FAILED `failed` ? == . x state MCP_STARTING `starting` `not started`
        : b _4 ( json_obj_set o `status` ( json_str_lit st ) )
        : b _5 ( json_obj_set o `error` ( json_str_lit ( string_data . x err ) ) )
        : Json ts ( json_arr_new )
        : ~ i t 0
        ~ < t ( vec_len [Json] . x tools ) {
            ?? ( json_obj_get ( vec_at [Json] . x tools t ) `name` ) { T n → { : b _t ( json_arr_push ts ( json_clone n ) ) } F → {} }
            = t + t 1
        }
        : b _6 ( json_obj_set o `tools` ts )
        : b _7 ( json_arr_push arr o )
        = k + k 1
    }
    ( locked_restore [( Vec McpSrv )] g_mcp v )
    ^ arr
}

// ── calls ───────────────────────────────────────────────────────────

// `t` cut to MCP_OUT_MAX bytes (at a character), saying how much went.
@ __mcp_clip String t → String {
    : i n ( string_len t )
    ? <= n MCP_OUT_MAX { ^ ( string_clone t ) } {}
    : ~ i e MCP_OUT_MAX
    // (not inside a character: a byte 10xxxxxx continues one)
    ~ & > e 0 & >= ( string_get t e ) 128 < ( string_get t e ) 192 { = e - e 1 }
    : String out ( string_substr t 0 e )
    ( string_push_str out `\n… (` )
    ( string_push_int out - n e )
    ( string_push_str out ` more bytes of the result left out)` )
    ^ out
}

// The client of `server` as it was offered (`gen`), or why there is none.
: McpPick {
    String why  // "" when there is one
    ( Locked McpConn ) conn
}

@ __mcp_pick s server i gen → McpPick {
    : ( Vec McpSrv ) v ( locked_take [( Vec McpSrv )] g_mcp )
    : i at ( __mcp_find v server )
    : ~ McpPick p @ McpPick { ( string_new ) ( locked_new [McpConn] ( mcp_conn_none ) ) }
    ? < at 0 {
        = p @ McpPick { ( string_from `it was removed after this reply began: the call was not made` ) ( locked_new [McpConn] ( mcp_conn_none ) ) }
    } {
        : McpSrv x ( vec_at [McpSrv] v at )
        ? != . x gen gen {
            = p @ McpPick { ( string_from `it was replaced after this reply began: the call was not made` ) ( locked_new [McpConn] ( mcp_conn_none ) ) }
        } {
            ? == . x state MCP_UP {
                = p @ McpPick { ( string_new ) ( Locked_share [McpConn] . x conn ) }
            } {
                : String m ( string_from ? == . x state MCP_STARTING `it is starting: the call was not made` `it does not run: the call was not made` )
                ? > ( string_len . x err ) 0 {
                    ( string_push_str m ` (` )
                    ( string_push_str m ( string_data . x err ) )
                    ( string_push_str m `)` )
                } {}
                = p @ McpPick { m ( locked_new [McpConn] ( mcp_conn_none ) ) }
            }
        }
    }
    ( locked_restore [( Vec McpSrv )] g_mcp v )
    ^ p
}

// The call on `p`'s client. `sent` F: its program had exited before it
// (nothing was sent); `alive`: it still runs after.
@ __mcp_call_on McpPick p s tool Json args inout b sent inout b alive → !Json McpConnErr {
    : ~ McpConn c ( locked_take [McpConn] . p conn )
    ? ( mcp_conn_alive c ) {} {
        ( locked_restore [McpConn] . p conn c )
        = sent F
        = alive F
        ^ @ !Json McpConnErr { F @ McpConnErr { # McpConnKind McpConnFailed ( string_from `it exited` ) } }
    }
    = sent T
    : !Json McpConnErr r ( mcp_conn_call c tool ( json_clone args ) )
    = alive ( mcp_conn_alive c )
    ( locked_restore [McpConn] . p conn c )
    ^ r
}

@ __mcp_fail s server s why → McpText {
    : String m ( string_from `the MCP server '` )
    ( string_push_str m server )
    ( string_push_str m `' failed: ` )
    ( string_push_str m why )
    ^ @ McpText { m T }
}

// The tool the model called `name` in a reply that was offered `o`.
@ mcp_call McpOffer o s name Json args → McpText {
    : ~ i at -1
    : ~ i k 0
    ~ & < at 0 < k ( vec_len [McpTool] . o names ) {
        ? != 0 ( nurl_str_eq ( string_data . ( vec_at [McpTool] . o names k ) alias ) name ) { = at k } {}
        = k + k 1
    }
    ? < at 0 {
        : String m ( string_from `no such tool: ` )
        ( string_push_str m name )
        ^ @ McpText { m T }
    } {}
    : McpTool nt ( vec_at [McpTool] . o names at )
    : s server ( string_data . nt server )
    : McpPick p ( __mcp_pick server . nt gen )
    ? > ( string_len . p why ) 0 { ^ ( __mcp_fail server ( string_data . p why ) ) } {}
    : ~ b sent F
    : ~ b alive T
    ?? ( __mcp_call_on p ( string_data . nt tool ) args sent alive ) {
        T res → {
            : McpText t ( mcp_result_text res )
            ^ @ McpText { ( __mcp_clip . t text ) . t err }
        }
        F e → {
            : String m ( string_clone . e msg )
            // nothing was sent (a program that had exited, a session the
            // server ended): it starts again on its own thread — the lock
            // this reply holds is not held through its start — and the
            // model may call again
            ? | ! sent ( mcp_conn_err_expired e ) {
                ( string_push_str m ? ( __mcp_restart server . nt gen ) ` — it is starting again: the call was not made; call the tool again` `: the call was not made` )
                ^ ( __mcp_fail server ( string_data m ) )
            } {}
            ? ( mcp_conn_err_unknown e ) {
                ( string_push_str m ` — whether the call was done is not known; it is not sent again` )
                // (a program that exited is started again for the next call)
                ? alive {} { : b _r ( __mcp_restart server . nt gen ) }
            } {}
            ^ ( __mcp_fail server ( string_data m ) )
        }
    }
}
