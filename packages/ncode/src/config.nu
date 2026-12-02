// config.nu — ncode's settings: built-in defaults, overlaid by JSON
// config files, `NCODE_*` variables and flags (main.nu applies them in
// that order), and the user's own file the setup wizard writes.

$ `stdlib/core/string.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/path.nu`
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
}

@ config_default → Config {
    ^ @ Config { ( string_from `https://api.openai.com/v1` ) ( string_new ) ( string_new ) 0 -1.0 50 F F 120000 ( json_obj_new ) }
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
    ?? ( json_obj_get j `auto_yes` ) { T v → { = . c auto_yes ( json_bool_val v ) } F → {} }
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

// The user's own config file — `<config dir>/ncode/config.json`; "" when
// the system names no config directory.
@ config_user_file → String {
    : String cdir ( env_config_dir )
    ? == ( string_len cdir ) 0 { ^ cdir } {}
    ^ ( path_join ( string_data cdir ) `ncode/config.json` )
}

// The API key: the variable `key_env` names, else NCODE_API_KEY, else
// OPENAI_API_KEY; "" when there is none (a local server needs none).
@ config_api_key Config c → String {
    : ~ String key ( string_new )
    ? > ( string_len . c key_env ) 0 {
        ( __env_set_str key ( string_data . c key_env ) )
        ^ key
    } {}
    ( __env_set_str key `NCODE_API_KEY` )
    ? == ( string_len key ) 0 { ( __env_set_str key `OPENAI_API_KEY` ) } {}
    ^ key
}
