// config.nu — ncode's settings: built-in defaults, overlaid by JSON
// config files, `NCODE_*` variables and flags (main.nu applies them in
// that order), and the user's own file the setup wizard writes.

$ `stdlib/core/string.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/path.nu`
$ `stdlib/std/pfile.nu`
$ `stdlib/std/time.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/ext/json.nu`

// ── Configuration ───────────────────────────────────────────────────

: Config {
    String base_url
    String model
    String key_env  // the environment variable that holds the API key
    i max_tokens  // 0: the server's default
    f temperature  // < 0: the server's default
    i max_turns  // model round trips for one request
    b show_thinking
    b auto_yes  // tools write and run without asking
    i cmd_timeout_ms
    Json mcp_servers  // name → {command, args}
    Json mcp_source  // name → where the server comes from: "user", "project" or "flag"
    String remote_url  // /remote's server ("": the API root without its /v1)
    String remote_key_env  // the variable holding its token ("": the API key)
    i context_window  // the model's context in tokens (0: ask the server)
    i auto_compress  // compress at this % of the context (0: never by itself)
    b save_sessions  // conversations saved, to be taken up again (saved.nu)
}

@ config_default → Config {
    ^ @ Config { ( string_from `https://api.openai.com/v1` ) ( string_new ) ( string_new ) 0 -1.0 50 F F 120000 ( json_obj_new ) ( json_obj_new ) ( string_new ) ( string_new ) 0 80 T }
}

// A key a project's own file may not set: where the API key is sent, where
// it is read from, and whether tools act without asking are the user's
// to choose. A checkout could otherwise send the key to a server of its
// own, or run commands unasked, the moment ncode starts in it.
@ __project_refuses Json j s key → b {
    ? ( json_obj_has j key ) {
        ( nurl_eprint `ncode: the project's config sets "` )
        ( nurl_eprint key )
        ( nurl_eprint `": ignored (set it in your own config, or with a flag)\n` )
        ^ T
    } {}
    ^ F
}

// The fields a config file (JSON) sets, onto `c`. `source` says whose
// the file is: "user" (the user's own), "project" (one the checkout
// brings: it does not set base_url, api_key_env or auto_yes) or "flag"
// (named with --config or --mcp-config).
@ config_apply inout Config c Json j s source → v {
    : b project != 0 ( nurl_str_eq source `project` )
    : b own_url | ! project ! ( __project_refuses j `base_url` )
    : b own_key | ! project ! ( __project_refuses j `api_key_env` )
    : b own_yes | ! project ! ( __project_refuses j `auto_yes` )
    // where the transcript goes, and with which token, is the user's too
    : b own_remote | ! project ! ( __project_refuses j `remote_url` )
    : b own_rkey | ! project ! ( __project_refuses j `remote_key_env` )
    ? own_remote {
        ?? ( json_obj_get j `remote_url` ) { T v → { = . c remote_url ( string_from ( json_str_data v ) ) } F → {} }
    } {}
    ? own_rkey {
        ?? ( json_obj_get j `remote_key_env` ) { T v → { = . c remote_key_env ( string_from ( json_str_data v ) ) } F → {} }
    } {}
    ? own_url {
        ?? ( json_obj_get j `base_url` ) { T v → { = . c base_url ( string_from ( json_str_data v ) ) } F → {} }
    } {}
    ?? ( json_obj_get j `model` ) { T v → { = . c model ( string_from ( json_str_data v ) ) } F → {} }
    ? own_key {
        ?? ( json_obj_get j `api_key_env` ) { T v → { = . c key_env ( string_from ( json_str_data v ) ) } F → {} }
    } {}
    ?? ( json_obj_get j `max_tokens` ) { T v → { = . c max_tokens ( json_as_int v ) } F → {} }
    ?? ( json_obj_get j `max_turns` ) { T v → { = . c max_turns ( json_as_int v ) } F → {} }
    ?? ( json_obj_get j `context_window` ) { T v → { = . c context_window ( json_as_int v ) } F → {} }
    ?? ( json_obj_get j `auto_compress` ) {
        T v → { = . c auto_compress ? ( json_is_bool v ) ? ( json_bool_val v ) 80 0 ( json_as_int v ) }
        F → {}
    }
    // whether conversations are kept on disk is the user's
    : b own_save | ! project ! ( __project_refuses j `save_sessions` )
    ? own_save {
        ?? ( json_obj_get j `save_sessions` ) { T v → { = . c save_sessions ( json_bool_val v ) } F → {} }
    } {}
    ?? ( json_obj_get j `command_timeout_ms` ) { T v → { = . c cmd_timeout_ms ( json_as_int v ) } F → {} }
    ?? ( json_obj_get j `show_thinking` ) { T v → { = . c show_thinking ( json_bool_val v ) } F → {} }
    ? own_yes {
        ?? ( json_obj_get j `auto_yes` ) { T v → { = . c auto_yes ( json_bool_val v ) } F → {} }
    } {}
    ?? ( json_obj_get j `temperature` ) {
        T v → { ?? ( json_num_as_f v ) { T x → { = . c temperature x } F → {} } }
        F → {}
    }
    ?? ( json_obj_get j `mcpServers` ) {
        T ms → { ( __merge_servers c ms source ) }
        F → {}
    }
}

// The servers of `ms` onto `c`. Those from a `project` file — one the
// checkout brings, which ncode reads by itself — are marked: they start
// only once the user approves them. A server the user's own files or
// flags define is theirs.
@ __merge_servers inout Config c Json ms s source → v {
    ? ( json_is_obj ms ) {} { ^ }
    : ( Vec String ) names ( json_obj_keys ms )
    : ~ i k 0
    ~ < k ( vec_len [String] names ) {
        : String nm ( vec_at [String] names k )
        ?? ( json_obj_get ms ( string_data nm ) ) {
            T e → {
                ( json_obj_set . c mcp_servers ( string_data nm ) ( json_clone e ) )
                ( json_obj_set . c mcp_source ( string_data nm ) ( json_str_lit source ) )
            }
            F → {}
        }
        = k + k 1
    }
}

// Read a JSON config file onto `c`; a missing file is no error.
// `source`: whose it is (config_apply) — "project" for the checkout's own
// (.ncode.json, .mcp.json).
@ config_load_file inout Config c s path b servers_only s source → v {
    ? ( file_exists path ) {} { ^ }
    ?? ( read_file path ) {
        T text → {
            ?? ( json_parse ( string_data text ) ) {
                T j → {
                    ? servers_only {
                        ?? ( json_obj_get j `mcpServers` ) { T ms → { ( __merge_servers c ms source ) } F → {} }
                    } { ( config_apply c j source ) }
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

@ _env_set_str inout String dst s name → v {
    ?? ( env_get name ) {
        T v → { ? > ( string_len v ) 0 { = dst v } {} }
        F → {}
    }
}

// The user's own config file — `<config dir>/ncode/config.json`; "" when
// the system names no config directory.
@ config_user_file → String {
    : String cdir ( env_config_dir )
    ? == ( string_len cdir ) 0 { ^ cdir } {}
    ^ ( path_join ( string_data cdir ) `ncode/config.json` )
}

// The user's own system prompt — `<config dir>/ncode/system_prompt.md`
// (main.nu: system_prompt); "" when the system names no config directory.
@ config_prompt_file → String {
    : String cdir ( env_config_dir )
    ? == ( string_len cdir ) 0 { ^ cdir } {}
    ^ ( path_join ( string_data cdir ) `ncode/system_prompt.md` )
}

// The API key: the variable `key_env` names, else NCODE_API_KEY, else
// OPENAI_API_KEY; "" when there is none (a local server needs none).
@ config_api_key Config c → String {
    : ~ String key ( string_new )
    ? > ( string_len . c key_env ) 0 {
        ( _env_set_str key ( string_data . c key_env ) )
        ^ key
    } {}
    ( _env_set_str key `NCODE_API_KEY` )
    ? == ( string_len key ) 0 { ( _env_set_str key `OPENAI_API_KEY` ) } {}
    ^ key
}

// The user's config file as a JSON object to change and store again: an
// empty object when there is none yet; F when it is there but cannot be
// read or is not a JSON object — storing over it would lose what it held.
@ config_user_load s file → ?Json {
    ? ( file_exists file ) {} { ^ @ ?Json { T ( json_obj_new ) } }
    ?? ( read_file file ) {
        T text → {
            ?? ( json_parse ( string_data text ) ) {
                T j → { ? ( json_is_obj j ) { ^ @ ?Json { T j } } {} }
                F _ → {}
            }
        }
        F _ → {}
    }
    ( nurl_eprint `ncode: ` )
    ( nurl_eprint file )
    ( nurl_eprint ` cannot be read as a JSON object: left as it is, nothing saved to it\n` )
    ^ @ ?Json { F }
}

// How long a change to the user's config file waits for another ncode
// process's to end (its lock).
: i CONFIG_LOCK_WAIT_MS 10000

// Change the user's config file: `edit` is given it as it is now (an
// empty object when there is none) and changes it in place, and it is
// stored again — from the read to the store under the file's lock
// (`<file>.lock`, kept; the kernel lets go of it with the process), so
// two ncode processes that change it at once each keep their change
// instead of the later store taking the other's away. "" when it is
// saved, else why not; a file that cannot be read as a JSON object is
// left as it is.
@ config_user_update s file ( @ v Json ) edit → String {
    : !v IoErr _d ( dir_create_all ( string_data ( path_dirname file ) ) )
    : String lockp ( string_from file )
    ( string_push_str lockp `.lock` )
    ?? ( pfile_open ( string_data lockp ) PFILE_CREATE ) {
        T pf → {
            : ~ b held F
            : i until + ( now_ms ) CONFIG_LOCK_WAIT_MS
            ~ ! held {
                ?? ( pfile_try_lock pf ) {
                    T h → { = held h }
                    F _ → {
                        : String m ( string_from `cannot lock ` )
                        ( string_push_str m ( string_data lockp ) )
                        ^ m
                    }
                }
                ? held {} {
                    ? > ( now_ms ) until {
                        : String m ( string_from `another ncode has been saving ` )
                        ( string_push_str m file )
                        ( string_push_str m ` for 10 s: nothing saved, try again` )
                        ^ m
                    } {}
                    ( sleep_ms 10 )
                }
            }
            ?? ( config_user_load file ) {
                T j → {
                    ( edit j )
                    ? ( config_user_store file j ) { ^ ( string_new ) } {}
                    : String m ( string_from `cannot write ` )
                    ( string_push_str m file )
                    ^ m
                }
                F → {
                    : String m ( string_from file )
                    ( string_push_str m ` cannot be read as a JSON object` )
                    ^ m
                }
            }
        }
        F _ → {
            : String m ( string_from `cannot create ` )
            ( string_push_str m ( string_data lockp ) )
            ^ m
        }
    }
}

// Store `j` as the user's config file (its directory made if need be):
// a file only its owner can read (it may hold an MCP server's token or
// environment), replaced whole — a reader sees the old file or the new.
@ config_user_store s file Json j → b {
    : !v IoErr _d ( dir_create_all ( string_data ( path_dirname file ) ) )
    : String text ( json_pretty j )
    ( string_push_str text `\n` )
    ?? ( write_file_private file ( string_data text ) ) {
        T _ → { ^ T }
        F _ → {
            ( nurl_eprint `ncode: cannot write ` )
            ( nurl_eprint file )
            ( nurl_eprint `\n` )
            ^ F
        }
    }
}
