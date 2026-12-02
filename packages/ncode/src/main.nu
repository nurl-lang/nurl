// ncode — a light coding agent for the terminal, on any OpenAI-compatible
// chat API.
//
//   ncode                         talk with it (type /help)
//   ncode -p "fix the failing test"   one task, then exit
//   echo "…" | ncode              the task from stdin
//
// Where the model is: --base-url, --model, --api-key-env (or NCODE_BASE_URL,
// NCODE_MODEL, NCODE_API_KEY_ENV, or a config file). See README.md.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/io.nu`
$ `stdlib/std/args.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/path.nu`
$ `stdlib/std/term.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/ext/json.nu`
$ `deps/openai/src/openai.nu`
$ `tools.nu`
$ `mcp.nu`

@ VERSION → s { ^ `0.1.0` }

// ── Configuration ───────────────────────────────────────────────────

: Config {
    String base_url
    String model
    String key_env  // the environment variable that holds the API key
    i max_tokens  // 0: the server's default
    f temperature  // < 0: the server's default
    i max_turns  // model round trips for one request
    b show_thinking
    i cmd_timeout_ms
    Json mcp_servers  // name → {command, args}
}

@ config_default → Config {
    ^ @ Config { ( string_from `https://api.openai.com/v1` ) ( string_new ) ( string_new ) 0 -1.0 50 F 120000 ( json_obj_new ) }
}

// The fields a config file (JSON) sets, onto `c`.
@ config_apply inout Config c Json j → v {
    ?? ( json_obj_get j `base_url` ) { T v → { = . c base_url ( string_from ( json_str_data v ) ) } F → {} }
    ?? ( json_obj_get j `model` ) { T v → { = . c model ( string_from ( json_str_data v ) ) } F → {} }
    ?? ( json_obj_get j `api_key_env` ) { T v → { = . c key_env ( string_from ( json_str_data v ) ) } F → {} }
    ?? ( json_obj_get j `max_tokens` ) { T v → { = . c max_tokens ( json_as_int v ) } F → {} }
    ?? ( json_obj_get j `max_turns` ) { T v → { = . c max_turns ( json_as_int v ) } F → {} }
    ?? ( json_obj_get j `command_timeout_ms` ) { T v → { = . c cmd_timeout_ms ( json_as_int v ) } F → {} }
    ?? ( json_obj_get j `show_thinking` ) { T v → { = . c show_thinking ( json_bool_val v ) } F → {} }
    ?? ( json_obj_get j `temperature` ) {
        T v → { ?? ( json_num_as_f v ) { T x → { = . c temperature x } F → {} } }
        F → {}
    }
    ?? ( json_obj_get j `mcpServers` ) {
        T ms → { ( __merge_servers c ms ) }
        F → {}
    }
}

@ __merge_servers inout Config c Json ms → v {
    ? ( json_is_obj ms ) {} { ^ }
    : ( Vec String ) names ( json_obj_keys ms )
    : ~ i k 0
    ~ < k ( vec_len [String] names ) {
        : String nm ( vec_at [String] names k )
        ?? ( json_obj_get ms ( string_data nm ) ) {
            T e → { ( json_obj_set . c mcp_servers ( string_data nm ) ( json_clone e ) ) }
            F → {}
        }
        = k + k 1
    }
}

// Read a JSON config file onto `c`; a missing file is no error.
@ config_load_file inout Config c s path b servers_only → v {
    ? ( file_exists path ) {} { ^ }
    ?? ( read_file path ) {
        T text → {
            ?? ( json_parse ( string_data text ) ) {
                T j → {
                    ? servers_only {
                        ?? ( json_obj_get j `mcpServers` ) { T ms → { ( __merge_servers c ms ) } F → {} }
                    } { ( config_apply c j ) }
                }
                F e → {
                    ( nurl_eprint `ncode: ` )
                    ( nurl_eprint path )
                    ( nurl_eprint ` is not valid JSON (` )
                    ( nurl_eprint ( string_data ( json_format_error e ) ) )
                    ( nurl_eprint `): ignored\n` )
                }
            }
        }
        F _ → {}
    }
}

@ __env_set_str inout String dst s name → v {
    ?? ( env_get name ) {
        T v → { ? > ( string_len v ) 0 { = dst v } {} }
        F → {}
    }
}

// ── Output ──────────────────────────────────────────────────────────

: Ui {
    b color
}

@ ui_new → Ui {
    : b no_color ?? ( env_get `NO_COLOR` ) { T v → > ( string_len v ) 0 F → F }
    ^ @ Ui { & ( term_is_tty 1 ) ! no_color }
}

@ __sgr Ui ui s code → v {
    ? . ui color {
        ( nurl_print `\x1b[` )
        ( nurl_print code )
        ( nurl_print `m` )
    } {}
}

@ ui_dim Ui ui → v { ( __sgr ui `2` ) }

@ ui_tool Ui ui → v { ( __sgr ui `36` ) }

@ ui_err Ui ui → v { ( __sgr ui `31` ) }

@ ui_reset Ui ui → v { ( __sgr ui `0` ) }

// The first line of `t`, at most `n` bytes of it.
@ __first_line s t i n → String {
    : String src ( string_trim_end ( string_from t ) )
    : ~ i k 0
    : i len ( string_len src )
    ~ & < k len & < k n != ( string_get src k ) 10 { = k + k 1 }
    : String out ( string_substr src 0 k )
    ? < k len { ( string_push_str out ` …` ) } {}
    ^ out
}

// How a call looks in the transcript: `name(args)`, the args cut short.
@ __call_line s name s args → String {
    : String out ( string_from name )
    ( string_push_str out `(` )
    ( string_push_str out ( string_data ( __first_line args 160 ) ) )
    ( string_push_str out `)` )
    ^ out
}

// ── The session ─────────────────────────────────────────────────────

: Session {
    Config cfg
    OpenAI api
    ToolCtx ctx
    McpHub hub
    ( Vec Json ) tools
    ( Vec Json ) msgs
    Ui ui
    i prompt_tokens
    i completion_tokens
}

@ __os_name → s {
    ? ( on_windows ) { ^ `Windows` } {}
    ^ `a POSIX system (Linux or macOS)`
}

@ system_prompt s cwd → String {
    : String p ( string_with_cap 2048 )
    ( string_push_str p `You are ncode, a coding agent. You work in the user's project on their own computer, through tools: you read, search, write and edit files and run commands. ` )
    ( string_push_str p `Working directory: ` )
    ( string_push_str p cwd )
    ( string_push_str p `\nOperating system: ` )
    ( string_push_str p ( __os_name ) )
    ( string_push_str p `\nShell for run_command: ` )
    ( string_push_str p ? ( on_windows ) `cmd.exe` `/bin/sh` )
    ( string_push_str p `\n\nHow to work:\n` )
    ( string_push_str p `- Look before you act: list, search and read the files a task is about; never guess what a file holds.\n` )
    ( string_push_str p `- To change a file, use edit_file with text copied exactly from read_file; write_file for new files.\n` )
    ( string_push_str p `- Run the project's build and tests with run_command to check your work.\n` )
    ( string_push_str p `- Call tools until the task is done, then answer briefly: what you did and what you found.\n` )
    ( string_push_str p `- If a tool fails, read its error and fix the call instead of repeating it.\n` )
    // the project's own instructions for agents
    : ~ i k 0
    : ( Vec s ) names ( vec_new [s] )
    ( vec_push [s] names `AGENTS.md` )
    ( vec_push [s] names `NCODE.md` )
    ~ < k ( vec_len [s] names ) {
        : s nm ( vec_at [s] names k )
        ? ( file_exists nm ) {
            ?? ( read_file nm ) {
                T t → {
                    ( string_push_str p `\nThe project's instructions (` )
                    ( string_push_str p nm )
                    ( string_push_str p `):\n` )
                    ? > ( string_len t ) 20000 {
                        ( string_push_str p ( string_data ( string_substr t 0 20000 ) ) )
                        ( string_push_str p `\n…(cut)\n` )
                    } { ( string_push_str p ( string_data t ) ) }
                }
                F _ → {}
            }
        } {}
        = k + k 1
    }
    ^ p
}

@ session_reset inout Session ss → v {
    : String cwd ?? ( env_cwd ) { T c → c F _ → ( string_from `.` ) }
    = . ss msgs ( vec_new [Json] )
    ( vec_push [Json] . ss msgs ( openai_msg `system` ( string_data ( system_prompt ( string_data cwd ) ) ) ) )
}

// Run one tool call; its result goes into the conversation.
@ run_call inout Session ss Json call i n → v {
    : ~ String id ( string_from ( openai_call_id call ) )
    ? == ( string_len id ) 0 {
        = id ( string_from `call_` )
        ( string_push_int id n )
    } {}
    : String name ( string_from ( openai_call_name call ) )
    : String raw ( string_from ( openai_call_args call ) )
    ( ui_tool . ss ui )
    ( nurl_print `● ` )
    ( nurl_print ( string_data ( __call_line ( string_data name ) ( string_data raw ) ) ) )
    ( ui_reset . ss ui )
    ( nurl_print `\n` )
    ( flush )
    // arguments the model wrote: a JSON object, or nothing
    : String src ? == ( string_len raw ) 0 ( string_from `{}` ) raw
    : ToolOut out ?? ( json_parse ( string_data src ) ) {
        T a → {
            ? ( is_builtin ( string_data name ) ) {
                ( builtin_run . ss ctx ( string_data name ) a )
            } {
                ?? ( mcp_hub_call . ss hub ( string_data name ) a ) {
                    T o → o
                    F → ( tool_fail2 `no such tool: ` ( string_data name ) )
                }
            }
        }
        F _ → ( tool_fail `the arguments are not a valid JSON object: write them as JSON` )
    }
    ? . out is_error { ( ui_err . ss ui ) } { ( ui_dim . ss ui ) }
    ( nurl_print `  ⎿ ` )
    ( nurl_print ( string_data ( __first_line ( string_data . out text ) 200 ) ) )
    ( ui_reset . ss ui )
    ( nurl_print `\n` )
    : String body ? . out is_error ( string_from `Error: ` ) ( string_new )
    ( string_push_str body ( string_data . out text ) )
    ( vec_push [Json] . ss msgs ( openai_msg_tool ( string_data id ) ( string_data body ) ) )
}

// One model round trip, streamed to the terminal; the reply, or F (the
// error printed) when there is none.
@ ask_model inout Session ss → ?Json {
    : Json req ( openai_request ( string_data . . ss cfg model ) . ss msgs . ss tools )
    ? > . . ss cfg max_tokens 0 { ( json_obj_set req `max_tokens` ( json_int . . ss cfg max_tokens ) ) } {}
    ? >= . . ss cfg temperature 0.0 { ( json_obj_set req `temperature` ( json_float . . ss cfg temperature ) ) } {}
    : ~ OpenAIStream st ?? ( openai_chat_stream . ss api req ) {
        T v → v
        F e → {
            ( ui_err . ss ui )
            ( nurl_print `error: ` )
            ( nurl_print ( string_data ( openai_err_text e ) ) )
            ( ui_reset . ss ui )
            ( nurl_print `\n` )
            ^ @ ?Json { F }
        }
    }
    : ~ b thinking F  // the dim reasoning text is on screen
    : ~ b any_text F
    : ~ b noted F  // "thinking…" was said
    ~ ( openai_stream_next st ) {
        : s th ( openai_stream_thought st )
        ? > ( nurl_str_len th ) 0 {
            ? . . ss cfg show_thinking {
                ? thinking {} { ( ui_dim . ss ui ) = thinking T }
                ( nurl_print th )
            } {
                ? | noted any_text {} {
                    ( ui_dim . ss ui )
                    ( nurl_print `thinking…\n` )
                    ( ui_reset . ss ui )
                    = noted T
                }
            }
        } {}
        : s tx ( openai_stream_text st )
        ? > ( nurl_str_len tx ) 0 {
            ? thinking { ( ui_reset . ss ui ) ( nurl_print `\n` ) = thinking F } {}
            // the answer starts at its first non-blank piece
            ? any_text { ( nurl_print tx ) } {
                : String t ( string_trim_start ( string_from tx ) )
                ? > ( string_len t ) 0 { ( nurl_print ( string_data t ) ) = any_text T } {}
            }
        } {}
        ( flush )
    }
    ? thinking { ( ui_reset . ss ui ) ( nurl_print `\n` ) } {}
    ? any_text { ( nurl_print `\n` ) } {}
    ? ( openai_stream_failed st ) {
        ( ui_err . ss ui )
        ( nurl_print `error: ` )
        ( nurl_print ( openai_stream_error st ) )
        ( ui_reset . ss ui )
        ( nurl_print `\n` )
        ^ @ ?Json { F }
    } {}
    : Json r ( openai_stream_reply st )
    = . ss prompt_tokens + . ss prompt_tokens ( openai_prompt_tokens r )
    = . ss completion_tokens + . ss completion_tokens ( openai_completion_tokens r )
    ^ @ ?Json { T r }
}

// Work on the conversation until the model answers without a tool call.
// T when it did.
@ run_turns inout Session ss → b {
    : ~ i turn 0
    ~ < turn . . ss cfg max_turns {
        : Json r ?? ( ask_model ss ) {
            T v → v
            F → { ^ F }
        }
        ( vec_push [Json] . ss msgs ( openai_msg_from_reply r ) )
        : ( Vec Json ) calls ( openai_tool_calls r )
        ? == ( vec_len [Json] calls ) 0 {
            ? != 0 ( nurl_str_eq ( openai_finish_reason r ) `length` ) {
                ( ui_err . ss ui )
                ( nurl_print `(the reply was cut at the token limit)\n` )
                ( ui_reset . ss ui )
            } {}
            ^ T
        } {}
        : ~ i k 0
        ~ < k ( vec_len [Json] calls ) {
            ( run_call ss ( vec_at [Json] calls k ) + * turn 100 k )
            = k + k 1
        }
        = turn + turn 1
    }
    ( ui_err . ss ui )
    ( nurl_print `(stopped after ` )
    ( nurl_print ( nurl_str_int . . ss cfg max_turns ) )
    ( nurl_print ` model turns; raise --max-turns to let it go on)\n` )
    ( ui_reset . ss ui )
    ^ F
}

@ ask inout Session ss s text → b {
    ( vec_push [Json] . ss msgs ( openai_msg `user` text ) )
    ^ ( run_turns ss )
}

// ── Interactive ─────────────────────────────────────────────────────

@ __help → v {
    ( nurl_print `  /help          this help\n` )
    ( nurl_print `  /clear         start a new conversation\n` )
    ( nurl_print `  /model [NAME]  show or change the model\n` )
    ( nurl_print `  /models        the models the server offers\n` )
    ( nurl_print `  /tools         the tools the model can use\n` )
    ( nurl_print `  /tokens        tokens used so far\n` )
    ( nurl_print `  /exit          leave (or Ctrl-D)\n` )
}

@ __list_tools Session ss → v {
    : ~ i k 0
    ~ < k ( vec_len [Json] . ss tools ) {
        : Json t ( vec_at [Json] . ss tools k )
        ?? ( json_get t `function.name` ) {
            T n → { ( nurl_print `  ` ) ( nurl_print ( json_str_data n ) ) ( nurl_print `\n` ) }
            F → {}
        }
        = k + k 1
    }
}

// A line from the user; F at the end of input (or Ctrl-D / Ctrl-C at
// the line editor).
@ read_input ( Vec String ) history → ?String {
    ( flush )
    ^ ( term_read_line `› ` history )
}

@ repl inout Session ss → v {
    : ( Vec String ) history ( vec_new [String] )
    ~ T {
        : String line ?? ( read_input history ) {
            T l → ( string_trim l )
            F → { ( nurl_print `\n` ) ^ }
        }
        ? == ( string_len line ) 0 { continue } {}
        ( vec_push [String] history ( string_clone line ) )
        : s l ( string_data line )
        ? | != 0 ( nurl_str_eq l `/exit` ) != 0 ( nurl_str_eq l `/quit` ) { ^ } {}
        ? != 0 ( nurl_str_eq l `/help` ) { ( __help ) continue } {}
        ? != 0 ( nurl_str_eq l `/clear` ) {
            ( session_reset ss )
            ( nurl_print `(new conversation)\n` )
            continue
        } {}
        ? != 0 ( nurl_str_eq l `/tools` ) { ( __list_tools ss ) continue } {}
        ? != 0 ( nurl_str_eq l `/tokens` ) {
            ( nurl_print `prompt ` )
            ( nurl_print ( nurl_str_int . ss prompt_tokens ) )
            ( nurl_print `, completion ` )
            ( nurl_print ( nurl_str_int . ss completion_tokens ) )
            ( nurl_print `\n` )
            continue
        } {}
        ? != 0 ( nurl_str_eq l `/models` ) {
            ?? ( openai_models . ss api ) {
                T ids → {
                    : ~ i k 0
                    ~ < k ( vec_len [String] ids ) {
                        ( nurl_print `  ` )
                        ( nurl_print ( string_data ( vec_at [String] ids k ) ) )
                        ( nurl_print `\n` )
                        = k + k 1
                    }
                }
                F e → { ( nurl_print ( string_data ( openai_err_text e ) ) ) ( nurl_print `\n` ) }
            }
            continue
        } {}
        ? != 0 ( nurl_str_starts l `/model` ) {
            : String rest ( string_trim ( string_substr line 6 - ( string_len line ) 6 ) )
            ? > ( string_len rest ) 0 { = . . ss cfg model rest } {}
            ( nurl_print `model: ` )
            ( nurl_print ( string_data . . ss cfg model ) )
            ( nurl_print `\n` )
            continue
        } {}
        ? != 0 ( nurl_str_starts l `/` ) {
            ( nurl_print `unknown command; /help lists them\n` )
            continue
        } {}
        ( ask ss l )
    }
}

// ── main ────────────────────────────────────────────────────────────

@ main → i {
    : ArgParser p ( args_new `ncode` `a coding agent for the terminal, on any OpenAI-compatible chat API` )
    ( args_opt p `prompt` 112 `TEXT` `run this one task, then exit` )
    ( args_opt p `base-url` 0 `URL` `the API root, e.g. https://api.openai.com/v1 (NCODE_BASE_URL)` )
    ( args_opt p `model` 109 `NAME` `the model (NCODE_MODEL)` )
    ( args_opt p `api-key-env` 0 `VAR` `the environment variable that holds the API key (NCODE_API_KEY_ENV; default NCODE_API_KEY, then OPENAI_API_KEY)` )
    ( args_opt p `config` 0 `FILE` `a config file to read after the usual ones` )
    ( args_opt p `mcp-config` 0 `FILE` `read MCP servers from this file (as .mcp.json)` )
    ( args_flag p `no-mcp` 0 `start no MCP servers` )
    ( args_opt p `max-turns` 0 `N` `model round trips for one request (default 50)` )
    ( args_opt p `max-tokens` 0 `N` `most tokens in one reply` )
    ( args_opt p `temperature` 0 `X` `sampling temperature` )
    ( args_flag p `yes` 121 `let tools write files and run commands without asking` )
    ( args_flag p `show-thinking` 0 `print the model's reasoning as it streams` )
    ( args_flag p `list-models` 0 `print the models the server offers, then exit` )
    ( args_flag p `version` 0 `print the version` )
    ( args_flag p `help` 104 `this help` )
    ? ( args_parse_argv p ) {} {
        ( nurl_eprint `ncode: ` )
        ( nurl_eprint ( args_error p ) )
        ( nurl_eprint `\n` )
        ^ 2
    }
    ? ( args_present p `help` ) { ( nurl_print ( string_data ( args_usage p ) ) ) ^ 0 } {}
    ? ( args_present p `version` ) { ( nurl_print `ncode ` ) ( nurl_print ( VERSION ) ) ( nurl_print `\n` ) ^ 0 } {}

    // configuration: built-in defaults, the user's file, the project's
    // file and .mcp.json, NCODE_* variables, then the flags
    : ~ Config cfg ( config_default )
    : String cdir ( env_config_dir )
    ? > ( string_len cdir ) 0 {
        : String uf ( path_join ( string_data cdir ) `ncode/config.json` )
        ( config_load_file cfg ( string_data uf ) F )
    } {}
    ( config_load_file cfg `.ncode.json` F )
    ( config_load_file cfg `.mcp.json` T )
    ?? ( args_value p `config` ) { T f → { ( config_load_file cfg ( string_data f ) F ) } F → {} }
    ?? ( args_value p `mcp-config` ) { T f → { ( config_load_file cfg ( string_data f ) T ) } F → {} }
    ( __env_set_str . cfg base_url `NCODE_BASE_URL` )
    ( __env_set_str . cfg model `NCODE_MODEL` )
    ( __env_set_str . cfg key_env `NCODE_API_KEY_ENV` )
    ?? ( args_value p `base-url` ) { T v → { = . cfg base_url v } F → {} }
    ?? ( args_value p `model` ) { T v → { = . cfg model v } F → {} }
    ?? ( args_value p `api-key-env` ) { T v → { = . cfg key_env v } F → {} }
    ?? ( args_value p `max-turns` ) { T v → { ?? ( string_to_int v ) { T n → { = . cfg max_turns n } F _ → {} } } F → {} }
    ?? ( args_value p `max-tokens` ) { T v → { ?? ( string_to_int v ) { T n → { = . cfg max_tokens n } F _ → {} } } F → {} }
    ?? ( args_value p `temperature` ) { T v → { ?? ( string_to_float v ) { T x → { = . cfg temperature x } F _ → {} } } F → {} }
    ? ( args_present p `show-thinking` ) { = . cfg show_thinking T } {}
    ? ( args_present p `no-mcp` ) { = . cfg mcp_servers ( json_obj_new ) } {}

    // the key: the named variable, else the usual ones
    : ~ String key ( string_new )
    ? > ( string_len . cfg key_env ) 0 {
        ( __env_set_str key ( string_data . cfg key_env ) )
        ? == ( string_len key ) 0 {
            ( nurl_eprint `ncode: the API key variable ` )
            ( nurl_eprint ( string_data . cfg key_env ) )
            ( nurl_eprint ` is not set\n` )
            ^ 2
        } {}
    } {
        ( __env_set_str key `NCODE_API_KEY` )
        ? == ( string_len key ) 0 { ( __env_set_str key `OPENAI_API_KEY` ) } {}
    }
    : OpenAI api ( openai_new ( string_data . cfg base_url ) ( string_data key ) )

    ? ( args_present p `list-models` ) {
        ?? ( openai_models api ) {
            T ids → {
                : ~ i k 0
                ~ < k ( vec_len [String] ids ) {
                    ( nurl_print ( string_data ( vec_at [String] ids k ) ) )
                    ( nurl_print `\n` )
                    = k + k 1
                }
                ^ 0
            }
            F e → {
                ( nurl_eprint `ncode: ` )
                ( nurl_eprint ( string_data ( openai_err_text e ) ) )
                ( nurl_eprint `\n` )
                ^ 1
            }
        }
    } {}
    ? == ( string_len . cfg model ) 0 {
        ( nurl_eprint `ncode: no model: give --model (or NCODE_MODEL, or "model" in a config file); --list-models shows what the server has\n` )
        ^ 2
    } {}

    // the request: -p, the words after the flags, or stdin when it is not
    // a terminal
    : ~ String task ( string_new )
    ?? ( args_value p `prompt` ) { T v → { = task v } F → {} }
    : ( Vec String ) pos ( args_positionals p )
    : ~ i k 0
    ~ < k ( vec_len [String] pos ) {
        ? > ( string_len task ) 0 { ( string_push_str task ` ` ) } {}
        ( string_push_str task ( string_data ( vec_at [String] pos k ) ) )
        = k + k 1
    }
    : b stdin_tty ( term_is_tty 0 )
    ? & == ( string_len task ) 0 ! stdin_tty {
        ?? ( read_stdin ) { T t → { = task ( string_trim t ) } F _ → {} }
    } {}
    : b one_shot > ( string_len task ) 0

    // a tool can ask the user when stdin is the terminal
    : ToolCtx ctx @ ToolCtx { ( args_present p `yes` ) stdin_tty . cfg cmd_timeout_ms }
    : McpHub hub ( mcp_hub_start . cfg mcp_servers )
    : ~ ( Vec Json ) tools ( builtin_tool_defs )
    ( mcp_hub_tool_defs hub tools )
    : Ui ui ( ui_new )
    : ~ Session ss @ Session { cfg api ctx hub tools ( vec_new [Json] ) ui 0 0 }
    ( session_reset ss )

    ? one_shot {
        ^ ? ( ask ss ( string_data task ) ) 0 1
    } {}
    ( ui_dim ui )
    ( nurl_print `ncode ` )
    ( nurl_print ( VERSION ) )
    ( nurl_print ` · ` )
    ( nurl_print ( string_data . . ss cfg model ) )
    ( nurl_print ` · ` )
    ( nurl_print ( string_data . . ss cfg base_url ) )
    ? > ( vec_len [McpServer] . . ss hub servers ) 0 {
        ( nurl_print ` · MCP: ` )
        ( nurl_print ( string_data ( mcp_hub_summary . ss hub ) ) )
    } {}
    ( nurl_print `\n/help for commands, Ctrl-D to leave\n` )
    ( ui_reset ui )
    ( repl ss )
    ^ 0
}
