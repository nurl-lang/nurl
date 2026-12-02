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
//       "nurl": { "command": "nurl-mcp" } } }
//
// A server is a program ncode starts and talks to over its stdin and
// stdout (the stdio transport). One that will not start or answer is
// reported and left out; the session goes on without it.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/io.nu`
$ `stdlib/ext/json.nu`
$ `stdlib/ext/mcp_stdio.nu`
$ `deps/openai/src/openai.nu`
$ `tools.nu`

: McpServer {
    String name
    McpStdioClient cli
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

// Start one server from its config entry; F when it could not be used.
@ __mcp_start s name Json ent → ?McpServer {
    : s cmd ?? ( json_obj_get ent `command` ) { T v → ( json_str_data v ) F → `` }
    ? == ( nurl_str_len cmd ) 0 {
        ? ( json_obj_has ent `url` ) {
            ( __mcp_warn name `HTTP servers ("url") are not supported yet; only stdio servers ("command")` )
        } { ( __mcp_warn name `no "command" to start` ) }
        ^ @ ?McpServer { F }
    } {}
    ? ( json_obj_has ent `env` ) {
        ( __mcp_warn name `"env" is not supported yet: the server starts with ncode's own environment` )
    } {}
    : ( Vec s ) argv ( vec_new [s] )
    ?? ( json_obj_get ent `args` ) {
        T av → {
            : ~ i k 0
            ~ < k ( json_arr_len av ) {
                ?? ( json_arr_get av k ) { T a → { ( vec_push [s] argv ( json_str_data a ) ) } F → {} }
                = k + k 1
            }
        }
        F → {}
    }
    : McpStdioClient cli ?? ( mcp_stdio_spawn cmd argv ) {
        T c → c
        F e → {
            : String m ( string_from `cannot start '` )
            ( string_push_str m cmd )
            ( string_push_str m `': ` )
            ( string_push_str m ( mcp_stdio_err_name e ) )
            ( __mcp_warn name ( string_data m ) )
            ^ @ ?McpServer { F }
        }
    }
    ?? ( mcp_stdio_initialize cli `ncode` `0.1.0` ) {
        T r → {
            ? ( mcp_stdio_response_is_error r ) {
                ( __mcp_warn name ( mcp_stdio_response_error_message r ) )
                ^ @ ?McpServer { F }
            } {}
        }
        F e → {
            ( __mcp_warn name ( mcp_stdio_err_name e ) )
            ^ @ ?McpServer { F }
        }
    }
    ?? ( mcp_stdio_tools_list cli ) {
        T tools → { ^ @ ?McpServer { T @ McpServer { ( string_from name ) cli tools ( vec_new [String] ) } } }
        F e → {
            ?? e {
                McpStdioRpc → { ( __mcp_warn name `it answered tools/list with an error` ) }
                _ → { ( __mcp_warn name ( mcp_stdio_err_name e ) ) }
            }
            ^ @ ?McpServer { F }
        }
    }
}

// Start every server in `servers` (the object under "mcpServers").
@ mcp_hub_start Json servers → McpHub {
    : ~ McpHub h ( mcp_hub_empty )
    ? ( json_is_obj servers ) {} { ^ h }
    : ( Vec String ) names ( json_obj_keys servers )
    : ( Vec String ) taken ( vec_new [String] )
    : ~ i k 0
    ~ < k ( vec_len [String] names ) {
        : String nm ( vec_at [String] names k )
        ?? ( json_obj_get servers ( string_data nm ) ) {
            T ent → {
                ?? ( __mcp_start ( string_data nm ) ent ) {
                    T srv0 → {
                        : ~ McpServer srv srv0
                        : ~ i t 0
                        ~ < t ( vec_len [Json] . srv tools ) {
                            : Json tool ( vec_at [Json] . srv tools t )
                            : s tname ?? ( json_obj_get tool `name` ) { T v → ( json_str_data v ) F → `` }
                            : String al ( __mcp_alias ( string_data nm ) tname taken )
                            ( vec_push [String] taken ( string_clone al ) )
                            ( vec_push [String] . srv names al )
                            = t + t 1
                        }
                        ( vec_push [McpServer] . h servers srv )
                    }
                    F → {}
                }
            }
            F → {}
        }
        = k + k 1
    }
    ^ h
}

// How many tools the servers offer, in all.
@ mcp_hub_tool_count McpHub h → i {
    : ~ i n 0
    : ~ i k 0
    ~ < k ( vec_len [McpServer] . h servers ) {
        = n + n ( vec_len [Json] . ( vec_at [McpServer] . h servers k ) tools )
        = k + k 1
    }
    ^ n
}

// One line per server: its name and how many tools it has.
@ mcp_hub_summary McpHub h → String {
    : String out ( string_new )
    : ~ i k 0
    ~ < k ( vec_len [McpServer] . h servers ) {
        : McpServer srv ( vec_at [McpServer] . h servers k )
        ? > k 0 { ( string_push_str out `, ` ) } {}
        ( string_push_str out ( string_data . srv name ) )
        ( string_push_str out ` (` )
        ( string_push_int out ( vec_len [Json] . srv tools ) )
        ( string_push_str out ` tools)` )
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
        ~ < t ( vec_len [Json] . srv tools ) {
            : Json tool ( vec_at [Json] . srv tools t )
            : s tname ?? ( json_obj_get tool `name` ) { T v → ( json_str_data v ) F → `` }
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

// A tools/call result as text: its text content joined, anything else
// named by its type.
@ __mcp_result_text Json result → ToolOut {
    : String out ( string_new )
    : b err ?? ( json_obj_get result `isError` ) { T v → ( json_bool_val v ) F → F }
    ?? ( json_obj_get result `content` ) {
        T items → {
            : ~ i k 0
            ~ < k ( json_arr_len items ) {
                ?? ( json_arr_get items k ) {
                    T it → {
                        ? > ( string_len out ) 0 { ( string_push_str out `\n` ) } {}
                        : s ty ?? ( json_obj_get it `type` ) { T v → ( json_str_data v ) F → `` }
                        ? != 0 ( nurl_str_eq ty `text` ) {
                            ?? ( json_obj_get it `text` ) { T v → { ( string_push_str out ( json_str_data v ) ) } F → {} }
                        } {
                            ( string_push_str out `[` )
                            ( string_push_str out ty )
                            ( string_push_str out ` content]` )
                        }
                    }
                    F → {}
                }
                = k + k 1
            }
        }
        F → {}
    }
    ? == ( string_len out ) 0 {
        ?? ( json_obj_get result `structuredContent` ) {
            T sc → { ( string_push_str out ( string_data ( json_stringify sc ) ) ) }
            F → {}
        }
    } {}
    ^ @ ToolOut { ( clip out ) err }
}

// Run the MCP tool the model named `full`; F when no server has it.
@ mcp_hub_call McpHub h s full Json args → ?ToolOut {
    : ~ i k 0
    ~ < k ( vec_len [McpServer] . h servers ) {
        : McpServer srv ( vec_at [McpServer] . h servers k )
        : ~ i t 0
        ~ < t ( vec_len [Json] . srv tools ) {
            : Json tool ( vec_at [Json] . srv tools t )
            : s tname ?? ( json_obj_get tool `name` ) { T v → ( json_str_data v ) F → `` }
            ? != 0 ( nurl_str_eq ( string_data ( vec_at [String] . srv names t ) ) full ) {
                // the server's client and the name it reads are both the hub's:
                // the call gets a name of its own
                : String tn ( string_from tname )
                ?? ( mcp_stdio_tools_call . srv cli ( string_data tn ) ( json_clone args ) ) {
                    T r → {
                        ? ( mcp_stdio_response_is_error r ) {
                            ^ @ ?ToolOut { T ( tool_fail2 `MCP error: ` ( mcp_stdio_response_error_message r ) ) }
                        } {}
                        ?? ( json_obj_get r `result` ) {
                            T res → { ^ @ ?ToolOut { T ( __mcp_result_text res ) } }
                            F → { ^ @ ?ToolOut { T ( tool_fail `the MCP server sent no result` ) } }
                        }
                    }
                    F e → { ^ @ ?ToolOut { T ( tool_fail2 `MCP call failed: ` ( mcp_stdio_err_name e ) ) } }
                }
            } {}
            = t + t 1
        }
        = k + k 1
    }
    ^ @ ?ToolOut { F }
}
