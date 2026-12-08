// packages/nurllama/src/mcp.nu — the MCP servers the web chat's model
// may call.
//
// They are kept in the config file's "mcp_servers" (src/config.nu), as
// .mcp.json writes them: a program to start ({"command", "args", "env"})
// or a server at an address ({"url", "headers"}) — src/mcp_conn.nu speaks
// to either. The web UI's MCP dialog adds and removes them (POST /web/mcp,
// DELETE /web/mcp/:name). A command runs on this machine, as the user
// nurllama runs as: whoever may use the web UI (its token, when it has
// one) may start one.
//
// A server starts when it is added, or the first time a chat offers the
// tools (mcp_ensure); then it keeps running. One that exited is started
// again — by the next chat, or by a call that finds it gone; one that
// would not start is tried again a minute later at the soonest. A tool
// goes to the model under its own name; a name another server's tool has
// already goes as `<server>__<tool>`.
//
//   ( mcp_load root )             the config's servers (none started yet)
//   ( mcp_any )                 → b       any configured
//   ( mcp_list_json )           → Json    [{name, type, line, status, error, tools}]
//   ( mcp_add root name ent )   → String  why not ("": saved, and started — or failed, said in the list)
//   ( mcp_remove root name )    → i       1 stopped and no longer saved, 0 no such, -1 not saved
//   ( mcp_ensure )                        every server that does not run, started
//   ( mcp_tools_json )          → Json    the running servers' tools, as OpenAI tools
//   ( mcp_call name args )      → McpText the tool's result, or why it failed

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/time.nu`
$ `stdlib/ext/json.nu`
$ `mcp_conn.nu`
$ `config.nu`
$ `weblog.nu`

: i MCP_IDLE 0  // not started yet
: i MCP_UP 1
: i MCP_FAILED 2
: i MCP_RETRY_MS 60000  // a server that would not start is tried again after this long
: i MCP_OUT_MAX 32768  // a result's bytes the model is given (the rest is said to be left out)

: McpSrv {
    String name
    Json ent  // as the config keeps it
    i state
    String err  // why it does not run ("" when it does)
    i tried  // when it was last started (ms)
    // its client, under a lock of its own: a call runs holding that one,
    // not the list's (the list is read and changed while it runs), and
    // the client never leaves it — a program's handle is one thread's at
    // a time
    ( Locked McpConn ) conn
    ( Vec Json ) tools  // its tools/list entries
}

@ __mcp0 → ( Locked ( Vec McpSrv ) ) { ^ ( locked_new [( Vec McpSrv )] ( vec_new [McpSrv] ) ) }

: ( Locked ( Vec McpSrv ) ) g_mcp ( __mcp0 )

@ __mcp_none → McpConn { ^ @ McpConn { F ( vec_new [McpStdioClient] ) @ McpHttp { ( string_new ) ( string_new ) ( string_new ) ( string_new ) } } }

@ __mcp_srv s name Json ent → McpSrv {
    ^ @ McpSrv { ( string_from name ) ( json_clone ent ) MCP_IDLE ( string_new ) 0 ( locked_new [McpConn] ( __mcp_none ) ) ( vec_new [Json] ) }
}

@ __mcp_log McpSrv x s what → v {
    : String m ( string_from `MCP server '` )
    ( string_push_str m ( string_data . x name ) )
    ( string_push_str m `': ` )
    ( string_push_str m what )
    ( weblog ( string_data m ) )
}

// (Re)start `x`: up with its tools, or failed with why.
@ __mcp_start inout McpSrv x → v {
    = . x tried ( now_ms )
    ( locked_set [McpConn] . x conn ( __mcp_none ) )
    = . x tools ( vec_new [Json] )
    : ~ String warn ( string_new )
    : !McpConn String got ( mcp_conn_open . x ent `nurllama` ( pkg_version ) warn )
    ? > ( string_len warn ) 0 { ( __mcp_log x ( string_data warn ) ) } {}
    ?? got {
        T c → {
            ?? ( mcp_conn_tools c ) {
                T ts → {
                    = . x state MCP_UP
                    = . x err ( string_new )
                    : String m ( string_from `started, ` )
                    ( string_push_int m ( vec_len [Json] ts ) )
                    ( string_push_str m ` tool(s)` )
                    ( locked_set [McpConn] . x conn c )
                    = . x tools ts
                    ( __mcp_log x ( string_data m ) )
                    ^
                }
                F e → {
                    = . x err ( string_from `tools/list: ` )
                    ( string_push_str . x err ( string_data e ) )
                }
            }
        }
        F e → { = . x err e }
    }
    = . x state MCP_FAILED
    : String m ( string_from `not started: ` )
    ( string_push_str m ( string_data . x err ) )
    ( __mcp_log x ( string_data m ) )
}

// The server at `k` of `v`, (re)started in place.
@ __mcp_restart inout ( Vec McpSrv ) v i k → v {
    : b _u ( vec_update [McpSrv] v k \ inout McpSrv x → v { ( __mcp_start x ) } )
}

@ __mcp_find ( Vec McpSrv ) v s name → i {
    : ~ i k 0
    ~ < k ( vec_len [McpSrv] v ) {
        ? != 0 ( nurl_str_eq ( string_data . ( vec_at [McpSrv] v k ) name ) name ) { ^ k } {}
        = k + k 1
    }
    ^ -1
}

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
    : Json ms ( cfg_mcp_load root )
    : ~ ( Vec McpSrv ) v ( vec_new [McpSrv] )
    : ( Vec String ) ks ( json_obj_keys ms )
    : ~ i k 0
    ~ < k ( vec_len [String] ks ) {
        ?? ( json_obj_get ms ( string_data ( vec_at [String] ks k ) ) ) {
            T e → { ( vec_push [McpSrv] v ( __mcp_srv ( string_data ( vec_at [String] ks k ) ) e ) ) }
            F → {}
        }
        = k + k 1
    }
    ( locked_set [( Vec McpSrv )] g_mcp v )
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
    ? ( cfg_mcp_store root ( __mcp_obj v name @ ?Json { T ( json_clone ent ) } ) ) {} {
        ( locked_restore [( Vec McpSrv )] g_mcp v )
        ^ ( string_from `the config file cannot be written` )
    }
    : i at ( __mcp_find v name )
    ? >= at 0 { : ?McpSrv _old ( vec_remove [McpSrv] v at ) } {}
    : ~ McpSrv x ( __mcp_srv name ent )
    ( __mcp_start x )
    ( vec_push [McpSrv] v x )
    ( locked_restore [( Vec McpSrv )] g_mcp v )
    ^ ( string_new )
}

@ mcp_remove String root s name → i {
    : ~ ( Vec McpSrv ) v ( locked_take [( Vec McpSrv )] g_mcp )
    : i at ( __mcp_find v name )
    ? < at 0 {
        ( locked_restore [( Vec McpSrv )] g_mcp v )
        ^ 0
    } {}
    ? ( cfg_mcp_store root ( __mcp_obj v name @ ?Json { F } ) ) {} {
        ( locked_restore [( Vec McpSrv )] g_mcp v )
        ^ -1
    }
    // (a program ends with its last client)
    : ?McpSrv _gone ( vec_remove [McpSrv] v at )
    ( locked_restore [( Vec McpSrv )] g_mcp v )
    : String m ( string_from `MCP server '` )
    ( string_push_str m name )
    ( string_push_str m `' removed` )
    ( weblog ( string_data m ) )
    ^ 1
}

// Whether `l`'s server still runs.
@ __mcp_alive ( Locked McpConn ) l → b {
    : McpConn c ( locked_take [McpConn] l )
    : b up ( mcp_conn_alive c )
    ( locked_restore [McpConn] l c )
    ^ up
}

// Whether `x` is to be (re)started now.
@ __mcp_due McpSrv x i now → b {
    ? == . x state MCP_IDLE { ^ T } {}
    ? == . x state MCP_UP { ^ ! ( __mcp_alive . x conn ) } {}
    ^ >= - now . x tried MCP_RETRY_MS
}

@ mcp_ensure → v {
    : ~ ( Vec McpSrv ) v ( locked_take [( Vec McpSrv )] g_mcp )
    : i now ( now_ms )
    : ~ i k 0
    ~ < k ( vec_len [McpSrv] v ) {
        ? ( __mcp_due ( vec_at [McpSrv] v k ) now ) { ( __mcp_restart v k ) } {}
        = k + k 1
    }
    ( locked_restore [( Vec McpSrv )] g_mcp v )
}

: McpName {
    String alias  // the model's name for it
    i srv
    i tool
}

// The running servers' tools and the names the model knows them by.
@ __mcp_names ( Vec McpSrv ) v → ( Vec McpName ) {
    : ~ ( Vec McpName ) out ( vec_new [McpName] )
    : ~ i k 0
    ~ < k ( vec_len [McpSrv] v ) {
        : McpSrv x ( vec_at [McpSrv] v k )
        ? == . x state MCP_UP {
            : ~ i t 0
            ~ < t ( vec_len [Json] . x tools ) {
                : String tn ( string_from ?? ( json_obj_get ( vec_at [Json] . x tools t ) `name` ) { T n → ( json_as_str n ) F → `` } )
                ? > ( string_len tn ) 0 {
                    : ~ b taken F
                    : ~ i q 0
                    ~ < q ( vec_len [McpName] out ) {
                        ? ( string_eq . ( vec_at [McpName] out q ) alias tn ) { = taken T } {}
                        = q + q 1
                    }
                    : ~ String al ( string_clone tn )
                    ? taken {
                        = al ( string_clone . x name )
                        ( string_push_str al `__` )
                        ( string_push_str al ( string_data tn ) )
                    } {}
                    ( vec_push [McpName] out @ McpName { al k t } )
                } {}
                = t + t 1
            }
        } {}
        = k + k 1
    }
    ^ out
}

@ mcp_tools_json → Json {
    : ( Vec McpSrv ) v ( locked_take [( Vec McpSrv )] g_mcp )
    : ( Vec McpName ) ns ( __mcp_names v )
    : Json arr ( json_arr_new )
    : ~ i k 0
    ~ < k ( vec_len [McpName] ns ) {
        : McpName nm ( vec_at [McpName] ns k )
        : Json tool ( vec_at [Json] . ( vec_at [McpSrv] v . nm srv ) tools . nm tool )
        : Json f ( json_obj_new )
        : b _1 ( json_obj_set f `name` ( json_str_lit ( string_data . nm alias ) ) )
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
        : b _8 ( json_arr_push arr t )
        = k + k 1
    }
    ( locked_restore [( Vec McpSrv )] g_mcp v )
    ^ arr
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
        // (as last seen: a server that exited is found by the next chat)
        : s st ? == . x state MCP_UP `running` ? == . x state MCP_FAILED `failed` `not started`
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

// The server and the tool the model's `name` stands for, and the lock its
// client is under (-1: no running server has it).
: McpPick {
    i srv
    String server
    String tool
    ( Locked McpConn ) conn
}

@ __mcp_pick s name → McpPick {
    : ( Vec McpSrv ) v ( locked_take [( Vec McpSrv )] g_mcp )
    : ( Vec McpName ) ns ( __mcp_names v )
    : ~ McpPick p @ McpPick { -1 ( string_new ) ( string_new ) ( locked_new [McpConn] ( __mcp_none ) ) }
    : ~ i k 0
    ~ < k ( vec_len [McpName] ns ) {
        : McpName nm ( vec_at [McpName] ns k )
        ? != 0 ( nurl_str_eq ( string_data . nm alias ) name ) {
            : McpSrv x ( vec_at [McpSrv] v . nm srv )
            : String tn ( string_from ?? ( json_obj_get ( vec_at [Json] . x tools . nm tool ) `name` ) { T s → ( json_as_str s ) F → `` } )
            = p @ McpPick { . nm srv ( string_clone . x name ) tn ( Locked_share [McpConn] . x conn ) }
            = k ( vec_len [McpName] ns )
        } { = k + k 1 }
    }
    ( locked_restore [( Vec McpSrv )] g_mcp v )
    ^ p
}

// The server named `server`, started again when it has exited.
@ __mcp_revive s server → v {
    : ~ ( Vec McpSrv ) v ( locked_take [( Vec McpSrv )] g_mcp )
    : i at ( __mcp_find v server )
    ? >= at 0 {
        ? ( __mcp_alive . ( vec_at [McpSrv] v at ) conn ) {} { ( __mcp_restart v at ) }
    } {}
    ( locked_restore [( Vec McpSrv )] g_mcp v )
}

// The call on `p`'s server; `gone`: it no longer runs.
@ __mcp_call_on McpPick p Json args inout b gone → !Json String {
    : ~ McpConn c ( locked_take [McpConn] . p conn )
    : !Json String r ( mcp_conn_call c ( string_data . p tool ) ( json_clone args ) )
    = gone ! ( mcp_conn_alive c )
    ( locked_restore [McpConn] . p conn c )
    ^ r
}

@ mcp_call s name Json args → McpText {
    : McpPick p ( __mcp_pick name )
    ? < . p srv 0 {
        : String m ( string_from `no such tool: ` )
        ( string_push_str m name )
        ^ @ McpText { m T }
    } {}
    : ~ b gone F
    ?? ( __mcp_call_on p args gone ) {
        T res → {
            : McpText t ( mcp_result_text res )
            ^ @ McpText { ( __mcp_clip . t text ) . t err }
        }
        F e → {
            // a server that exited: started again, and asked once more
            ? gone {
                ( __mcp_revive ( string_data . p server ) )
                : McpPick p2 ( __mcp_pick name )
                ? >= . p2 srv 0 {
                    ?? ( __mcp_call_on p2 args gone ) {
                        T res → {
                            : McpText t ( mcp_result_text res )
                            ^ @ McpText { ( __mcp_clip . t text ) . t err }
                        }
                        F _e2 → {}
                    }
                } {}
            } {}
            : String m ( string_from `the MCP server '` )
            ( string_push_str m ( string_data . p server ) )
            ( string_push_str m `' failed: ` )
            ( string_push_str m ( string_data e ) )
            ^ @ McpText { m T }
        }
    }
}
