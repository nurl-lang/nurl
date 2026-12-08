// mcp.nu — the MCP servers a session uses: each is started, asked for
// its tools, and its tools are offered to the model beside the built-in
// ones, named `mcp__<server>__<tool>` (as Claude Code names them) — a
// name of at most 64 characters of [A-Za-z0-9_-], as the API allows, and
// one no other tool of the session has: a name that would be too long,
// or that two server/tool pairs would share (`a` + `b__c`, `a__b` + `c`),
// is cut and numbered. Calls are matched on that name.
//
// Servers are configured the way `.mcp.json` writes them:
//
//   { "mcpServers": {
//       "fs":   { "command": "npx", "args": ["-y", "@modelcontextprotocol/server-filesystem", "."] },
//       "nurl": { "command": "nurl-mcp", "env": { "NURL_HOME": "/opt/nurl" } },
//       "docs": { "url": "https://example.com/mcp", "headers": { "Authorization": "Bearer …" } } } }
//
// A server is a program ncode starts and talks to over its stdin and
// stdout (the stdio transport), or one at an address (Streamable HTTP):
// stdlib/ext/mcp_conn.nu. One that will not start or answer is reported and
// kept as failed (/mcp lists it); the session goes on without it.
//
// /mcp adds and removes servers while the session runs (main.nu keeps
// them in the user's own config file): mcp_hub_add, mcp_hub_remove.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/io.nu`
$ `stdlib/ext/json.nu`
$ `deps/openai/src/openai.nu`
$ `tools.nu`
$ `stdlib/ext/mcp_conn.nu`

: McpServer {
    String name
    Json ent  // its config entry
    b up  // started, and it listed its tools
    String err  // why it is not ("" when it is)
    String source  // where it comes from: "user" (the user's file, or /mcp add), "project", "flag"
    McpConn conn
    ( Vec Json ) tools  // the server's tools/list entries
    ( Vec String ) names  // each tool's name for the model, by index
}

: McpHub { ( Vec McpServer ) servers }

@ mcp_hub_empty → McpHub { ^ @ McpHub { ( vec_new [McpServer] ) } }

// `name` as a tool-name part: OpenAI takes [A-Za-z0-9_-] only.
@ __mcp_safe s name → String {
    : String out ( string_with_cap 32 )
    : String src ( string_from name )
    : ~ i k 0
    ~ < k ( string_len src ) {
        : i c ( string_get src k )
        ? | | & >= c 48 <= c 57 & >= c 65 <= c 90 | & >= c 97 <= c 122 | == c 95 == c 45 {
            ( string_push_char out c )
        } { ( string_push_char out 95 ) }
        = k + k 1
    }
    ^ out
}

@ __mcp_full_name s server s tool → String {
    : String n ( string_from `mcp__` )
    ( string_push_str n ( string_data ( __mcp_safe server ) ) )
    ( string_push_str n `__` )
    ( string_push_str n ( string_data ( __mcp_safe tool ) ) )
    ^ n
}

@ __MCP_NAME_MAX → i { ^ 64 }

@ __mcp_name_taken ( Vec String ) taken s n → b {
    : ~ i k 0
    ~ < k ( vec_len [String] taken ) {
        ? != 0 ( nurl_str_eq ( string_data ( vec_at [String] taken k ) ) n ) { ^ T } {}
        = k + k 1
    }
    ^ F
}

// The model's name for `tool` of `server`: the full name when it fits
// and is free, else cut to leave room for `_<n>` and numbered until free.
@ __mcp_alias s server s tool ( Vec String ) taken → String {
    : String full ( __mcp_full_name server tool )
    ? & <= ( string_len full ) ( __MCP_NAME_MAX ) ! ( __mcp_name_taken taken ( string_data full ) ) { ^ full } {}
    : ~ i n 2
    ~ T {
        : String tag ( string_from `_` )
        ( string_push_int tag n )
        : i room - ( __MCP_NAME_MAX ) ( string_len tag )
        : String cand ( string_substr full 0 ? < ( string_len full ) room ( string_len full ) room )
        ( string_push_str cand ( string_data tag ) )
        ? ( __mcp_name_taken taken ( string_data cand ) ) {} { ^ cand }
        = n + n 1
    }
    ^ full
}

@ __mcp_warn s server s what → v {
    ( nurl_eprint `ncode: MCP server '` )
    ( nurl_eprint server )
    ( nurl_eprint `': ` )
    ( nurl_eprint what )
    ( nurl_eprint `\n` )
}

// Start one server from its config entry: up with its tools, or kept as
// failed with why (what of the entry went unused is said here).
@ __mcp_start s name Json ent s source s ver → McpServer {
    : ~ String warn ( string_new )
    : !McpConn String got ( mcp_conn_open ent `ncode` ver warn )
    ? > ( string_len warn ) 0 { ( __mcp_warn name ( string_data warn ) ) } {}
    ?? got {
        T c → {
            ?? ( mcp_conn_tools c ) {
                T tools → { ^ @ McpServer { ( string_from name ) ( json_clone ent ) T ( string_new ) ( string_from source ) c tools ( vec_new [String] ) } }
                F e → {
                    : String m ( string_from `tools/list: ` )
                    ( string_push_str m ( string_data . e msg ) )
                    ^ @ McpServer { ( string_from name ) ( json_clone ent ) F m ( string_from source ) ( mcp_conn_none ) ( vec_new [Json] ) ( vec_new [String] ) }
                }
            }
        }
        F e → { ^ @ McpServer { ( string_from name ) ( json_clone ent ) F e ( string_from source ) ( mcp_conn_none ) ( vec_new [Json] ) ( vec_new [String] ) } }
    }
}

// The model's names for `srv`'s tools, none of them one `taken` has.
@ __mcp_name_tools inout McpServer srv inout ( Vec String ) taken → v {
    = . srv names ( vec_new [String] )
    : ~ i t 0
    ~ < t ( vec_len [Json] . srv tools ) {
        : Json tool ( vec_at [Json] . srv tools t )
        : s tname ?? ( json_obj_get tool `name` ) { T v → ( json_str_data v ) F → `` }
        : String al ( __mcp_alias ( string_data . srv name ) tname taken )
        ( vec_push [String] taken ( string_clone al ) )
        ( vec_push [String] . srv names al )
        = t + t 1
    }
}

// Start every server in `servers` (the object under "mcpServers"); one
// that fails is said here. `sources`: where each comes from (a name it
// lacks is the user's).
@ mcp_hub_start Json servers Json sources s ver → McpHub {
    : ~ McpHub h ( mcp_hub_empty )
    ? ( json_is_obj servers ) {} { ^ h }
    : ( Vec String ) names ( json_obj_keys servers )
    : ~ ( Vec String ) taken ( vec_new [String] )
    : ~ i k 0
    ~ < k ( vec_len [String] names ) {
        : String nm ( vec_at [String] names k )
        ?? ( json_obj_get servers ( string_data nm ) ) {
            T ent → {
                : s src ?? ( json_obj_get sources ( string_data nm ) ) { T v → ( json_str_data v ) F → `user` }
                : ~ McpServer srv ( __mcp_start ( string_data nm ) ent src ver )
                ? . srv up { ( __mcp_name_tools srv taken ) } { ( __mcp_warn ( string_data nm ) ( string_data . srv err ) ) }
                ( vec_push [McpServer] . h servers srv )
            }
            F → {}
        }
        = k + k 1
    }
    ^ h
}

// The server named `name`'s place in `h`, or -1.
@ mcp_hub_find McpHub h s name → i {
    : ~ i k 0
    ~ < k ( vec_len [McpServer] . h servers ) {
        ? != 0 ( nurl_str_eq ( string_data . ( vec_at [McpServer] . h servers k ) name ) name ) { ^ k } {}
        = k + k 1
    }
    ^ -1
}

// Stop the server `name` (a program ends with its client): T when there
// was one.
@ mcp_hub_remove inout McpHub h s name → b {
    : i at ( mcp_hub_find h name )
    ? < at 0 { ^ F } {}
    : ?McpServer _gone ( vec_remove [McpServer] . h servers at )
    ^ T
}

// Where the server `name` comes from ("user", "project", "flag"; "" no
// such server).
@ mcp_hub_source McpHub h s name → String {
    : i at ( mcp_hub_find h name )
    ? < at 0 { ^ ( string_new ) } {}
    ^ ( string_clone . ( vec_at [McpServer] . h servers at ) source )
}

// Start `ent` as the server `name`, from `source` (one of that name
// before is stopped first): "" when it is up, else why not — it is kept,
// as failed.
@ mcp_hub_add inout McpHub h s name Json ent s source s ver → String {
    : b _r ( mcp_hub_remove h name )
    : ~ ( Vec String ) taken ( vec_new [String] )
    : ~ i k 0
    ~ < k ( vec_len [McpServer] . h servers ) {
        : McpServer o ( vec_at [McpServer] . h servers k )
        : ~ i t 0
        ~ < t ( vec_len [String] . o names ) {
            ( vec_push [String] taken ( string_clone ( vec_at [String] . o names t ) ) )
            = t + t 1
        }
        = k + k 1
    }
    : ~ McpServer srv ( __mcp_start name ent source ver )
    : String why ( string_clone . srv err )
    ? . srv up { ( __mcp_name_tools srv taken ) } {}
    ( vec_push [McpServer] . h servers srv )
    ^ why
}

// The servers as /mcp and a /remote browser show them: [{name, type
// ("command" | "url"), line, status ("running" | "failed"), error,
// tools: [their names], source ("user", "project", "flag")}].
@ mcp_hub_json McpHub h → Json {
    : Json arr ( json_arr_new )
    : ~ i k 0
    ~ < k ( vec_len [McpServer] . h servers ) {
        : McpServer srv ( vec_at [McpServer] . h servers k )
        : Json o ( json_obj_new )
        ( json_obj_set o `name` ( json_str_lit ( string_data . srv name ) ) )
        ( json_obj_set o `type` ( json_str_lit ? ( json_obj_has . srv ent `url` ) `url` `command` ) )
        ( json_obj_set o `line` ( json_str_lit ( string_data ( mcp_entry_line . srv ent ) ) ) )
        ( json_obj_set o `status` ( json_str_lit ? . srv up `running` `failed` ) )
        ( json_obj_set o `error` ( json_str_lit ( string_data . srv err ) ) )
        : Json ts ( json_arr_new )
        : ~ i t 0
        ~ < t ( vec_len [Json] . srv tools ) {
            ?? ( json_obj_get ( vec_at [Json] . srv tools t ) `name` ) { T v → { ( json_arr_push ts ( json_clone v ) ) } F → {} }
            = t + t 1
        }
        ( json_obj_set o `tools` ts )
        ( json_obj_set o `source` ( json_str_lit ( string_data . srv source ) ) )
        ( json_arr_push arr o )
        = k + k 1
    }
    ^ arr
}

// How many tools the servers offer, in all.
@ mcp_hub_tool_count McpHub h → i {
    : ~ i n 0
    : ~ i k 0
    ~ < k ( vec_len [McpServer] . h servers ) {
        = n + n ( vec_len [String] . ( vec_at [McpServer] . h servers k ) names )
        = k + k 1
    }
    ^ n
}

// The servers that run, each with how many tools it has.
@ mcp_hub_summary McpHub h → String {
    : String out ( string_new )
    : ~ i k 0
    ~ < k ( vec_len [McpServer] . h servers ) {
        : McpServer srv ( vec_at [McpServer] . h servers k )
        ? . srv up {
            ? > ( string_len out ) 0 { ( string_push_str out `, ` ) } {}
            ( string_push_str out ( string_data . srv name ) )
            ( string_push_str out ` (` )
            ( string_push_int out ( vec_len [Json] . srv tools ) )
            ( string_push_str out ` tools)` )
        } {}
        = k + k 1
    }
    ^ out
}

// The servers' tools as OpenAI function tools, into `out`.
@ mcp_hub_tool_defs McpHub h ( Vec Json ) out → v {
    : ~ i k 0
    ~ < k ( vec_len [McpServer] . h servers ) {
        : McpServer srv ( vec_at [McpServer] . h servers k )
        : ~ i t 0
        ~ < t ( vec_len [String] . srv names ) {
            : Json tool ( vec_at [Json] . srv tools t )
            : s desc ?? ( json_obj_get tool `description` ) { T v → ( json_str_data v ) F → `` }
            : Json params ?? ( json_obj_get tool `inputSchema` ) {
                T sc → ( json_clone sc )
                F → {
                    : Json e ( json_obj_new )
                    ( json_obj_set e `type` ( json_str_lit `object` ) )
                    ( json_obj_set e `properties` ( json_obj_new ) )
                    e
                }
            }
            ( vec_push [Json] out ( openai_tool ( string_data ( vec_at [String] . srv names t ) ) desc params ) )
            = t + t 1
        }
        = k + k 1
    }
}

// `h`'s server at `k` with a new client (a program started again, or a
// new session): "" when it is open, else why not (it is left as it was).
@ __mcp_reopen inout McpHub h i k s ver → String {
    : McpServer srv ( vec_at [McpServer] . h servers k )
    : ~ String warn ( string_new )
    ?? ( mcp_conn_open . srv ent `ncode` ver warn ) {
        T c → {
            : b _u ( vec_update [McpServer] . h servers k \ inout McpServer x → v { = . x conn c } )
            ^ ( string_new )
        }
        F e → { ^ e }
    }
}

// Run the MCP tool the model named `full`; F when no server has it. A
// program that has exited is started again first (it was sent nothing);
// a session the server ended is opened again and the call sent again (it
// was not taken). A call that may have been done (the program exited or
// did not answer, the connection broke) is not sent again: the model is
// told its outcome is unknown.
@ mcp_hub_call inout McpHub h s full Json args s ver → ?ToolOut {
    : ~ i k 0
    ~ < k ( vec_len [McpServer] . h servers ) {
        : McpServer srv ( vec_at [McpServer] . h servers k )
        : ~ i t 0
        ~ < t ( vec_len [String] . srv names ) {
            ? != 0 ( nurl_str_eq ( string_data ( vec_at [String] . srv names t ) ) full ) {
                // the server's client and the name it reads are both the hub's:
                // the call gets its own
                : Json tool ( vec_at [Json] . srv tools t )
                : String tn ( string_from ?? ( json_obj_get tool `name` ) { T v → ( json_str_data v ) F → `` } )
                ? ( mcp_conn_alive . srv conn ) {} {
                    : String why ( __mcp_reopen h k ver )
                    ? > ( string_len why ) 0 { ^ @ ?ToolOut { T ( tool_fail2 `MCP server exited, and does not start again: ` ( string_data why ) ) } } {}
                }
                : ~ i tries 0
                ~ < tries 2 {
                    : McpConn c ( mcp_conn_share . ( vec_at [McpServer] . h servers k ) conn )
                    ?? ( mcp_conn_call c ( string_data tn ) ( json_clone args ) ) {
                        T res → {
                            : McpText mt ( mcp_result_text res )
                            ^ @ ?ToolOut { T @ ToolOut { ( clip . mt text ) . mt err } }
                        }
                        F e → {
                            ? & == tries 0 ( mcp_conn_err_expired e ) {
                                : String why ( __mcp_reopen h k ver )
                                ? > ( string_len why ) 0 { ^ @ ?ToolOut { T ( tool_fail2 `MCP server ended its session, and a new one cannot be opened: ` ( string_data why ) ) } } {}
                            } {
                                : String m ( string_clone . e msg )
                                ? ( mcp_conn_err_unknown e ) { ( string_push_str m ` — whether the call was done is not known; it is not sent again` ) } {}
                                ^ @ ?ToolOut { T ( tool_fail2 `MCP call failed: ` ( string_data m ) ) }
                            }
                        }
                    }
                    = tries + tries 1
                }
                ^ @ ?ToolOut { T ( tool_fail `MCP call failed: the server ended its session again` ) }
            } {}
            = t + t 1
        }
        = k + k 1
    }
    ^ @ ?ToolOut { F }
}
