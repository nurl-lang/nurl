// trust.nu — a project's own MCP servers start only once the user says
// so. A checkout's `.mcp.json` (or `.ncode.json`) names commands that
// ncode would otherwise run as soon as it starts in that directory, so a
// repository could run anything on the machine of whoever opens it. Each
// such server is shown and asked about: yes for this session, always for
// this project, or no. "Always" is kept in the user's config file under
// "approved_mcp", per project directory, together with the exact entry:
// a command that changes is asked about again. Without a terminal to ask
// on, a server that is not approved does not start.
//
// Servers from the user's own config file, --config or --mcp-config are
// the user's and start as they are.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/io.nu`
$ `stdlib/std/term.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/ext/json.nu`
$ `config.nu`

// "command arg arg" of a server's entry, for the question.
@ __trust_cmdline Json ent → String {
    : String out ( string_new )
    ?? ( json_obj_get ent `command` ) { T v → { ( string_push_str out ( json_str_data v ) ) } F → {} }
    ?? ( json_obj_get ent `args` ) {
        T av → {
            : ~ i k 0
            ~ < k ( json_arr_len av ) {
                ?? ( json_arr_get av k ) {
                    T a → {
                        ( string_push_str out ` ` )
                        ( string_push_str out ( json_str_data a ) )
                    }
                    F → {}
                }
                = k + k 1
            }
        }
        F → {}
    }
    ^ out
}

// The answer to "start it?": 0 no, 1 this session, 2 always here.
@ __trust_ask s name Json ent → i {
    ( nurl_print `\nThis project's config starts an MCP server, '` )
    ( nurl_print name )
    ( nurl_print `':\n  ` )
    ( nurl_print ( string_data ( __trust_cmdline ent ) ) )
    ( nurl_print `\n` )
    : ( Vec String ) none ( vec_new [String] )
    ?? ( term_read_line `Start it? [y]es, [a]lways for this project, [N]o: ` none ) {
        T a → {
            : String t ( string_trim a )
            ? == ( string_len t ) 0 { ^ 0 } {}
            : i c ( string_get t 0 )
            ? | == c 121 == c 89 { ^ 1 } {}
            ? | == c 97 == c 65 { ^ 2 } {}
            ^ 0
        }
        F → { ^ 0 }
    }
}

// Keep in `c` only the project servers the user approves (asking when
// `can_ask`); the user's own servers stay. "Always" is saved to `ufile`.
@ trust_project_servers inout Config c s ufile b can_ask → v {
    : ( Vec String ) names ( json_obj_keys . c mcp_servers )
    : String here ?? ( env_cwd ) { T d → d F _ → ( string_from `.` ) }
    // the user's file, and the approvals it holds for this directory
    : ~ b have_user F
    : ~ Json user ( json_obj_new )
    ? > ( nurl_str_len ufile ) 0 {
        ?? ( config_user_load ufile ) { T j → { = user j = have_user T } F → {} }
    } {}
    : ~ Json mine ( json_obj_new )
    ?? ( json_obj_get user `approved_mcp` ) {
        T all → { ?? ( json_obj_get all ( string_data here ) ) { T m → { = mine ( json_clone m ) } F → {} } }
        F → {}
    }
    : ~ b changed F
    : Json added ( json_obj_new )  // the approvals this session made
    : Json kept ( json_obj_new )
    : ~ i k 0
    ~ < k ( vec_len [String] names ) {
        : String nm ( vec_at [String] names k )
        ?? ( json_obj_get . c mcp_servers ( string_data nm ) ) {
            T ent → {
                : b from_project ?? ( json_obj_get . c mcp_project ( string_data nm ) ) { T v → ( json_bool_val v ) F → F }
                : ~ b ok ! from_project
                ? ok {} {
                    : String now ( json_stringify ent )
                    ?? ( json_obj_get mine ( string_data nm ) ) {
                        T was → { ? ( string_eq ( json_stringify was ) now ) { = ok T } {} }
                        F → {}
                    }
                }
                ? | ok ! can_ask {} {
                    : i ans ( __trust_ask ( string_data nm ) ent )
                    ? > ans 0 { = ok T } {}
                    ? == ans 2 {
                        ( json_obj_set added ( string_data nm ) ( json_clone ent ) )
                        = changed T
                    } {}
                }
                ? ok { ( json_obj_set kept ( string_data nm ) ( json_clone ent ) ) } {
                    ( nurl_eprint `ncode: MCP server '` )
                    ( nurl_eprint ( string_data nm ) )
                    ( nurl_eprint ? can_ask `' not started\n` `' from this project's config not started: it is not approved (run ncode here in a terminal to approve it, or name the file with --mcp-config)\n` )
                }
            }
            F → {}
        }
        = k + k 1
    }
    = . c mcp_servers kept
    // the file as it is now, not as it was before the questions: another
    // session (a --wizard) may have saved to it meanwhile. Only the
    // approvals change; a file that cannot be read is left alone.
    ? & changed have_user {
        ?? ( config_user_load ufile ) {
            T fresh → {
                : ~ Json all ( json_obj_new )
                ?? ( json_obj_get fresh `approved_mcp` ) { T a → { ? ( json_is_obj a ) { = all ( json_clone a ) } {} } F → {} }
                // this directory's approvals as saved now (another session
                // may have added its own), with this session's merged in
                : ~ Json dir ( json_obj_new )
                ?? ( json_obj_get all ( string_data here ) ) { T d → { ? ( json_is_obj d ) { = dir ( json_clone d ) } {} } F → {} }
                : ( Vec String ) new_names ( json_obj_keys added )
                : ~ i q 0
                ~ < q ( vec_len [String] new_names ) {
                    : String an ( vec_at [String] new_names q )
                    ?? ( json_obj_get added ( string_data an ) ) { T e → { ( json_obj_set dir ( string_data an ) ( json_clone e ) ) } F → {} }
                    = q + q 1
                }
                ( json_obj_set all ( string_data here ) dir )
                ( json_obj_set fresh `approved_mcp` all )
                ? ( config_user_store ufile fresh ) {} {}
            }
            F → {}
        }
    } {}
}
