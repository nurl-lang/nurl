// wizard.nu — `ncode --wizard`: set ncode up by answering a few
// questions, as `nurllama start` does. Each question offers the value in
// force now (from the config files, NCODE_* variables and flags) and a
// bare Enter keeps it. The answers go to the user's config file — its
// other keys, such as "mcpServers", are kept — and the session that
// follows uses them.
//
// The API key itself is never asked for nor written: the config names
// the environment variable that holds it.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/io.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/path.nu`
$ `stdlib/std/term.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/ext/json.nu`
$ `deps/openai/src/openai.nu`
$ `config.nu`

// The servers a number picks for the API root.
@ __wz_preset i n → s {
    ? == n 1 { ^ `https://api.openai.com/v1` } {}
    ? == n 2 { ^ `http://localhost:11434/v1` } {}
    ? == n 3 { ^ `http://localhost:8080/v1` } {}
    ? == n 4 { ^ `http://localhost:1234/v1` } {}
    ^ ``
}

// One answer: the prompt, then a line with the ends trimmed. F at the end
// of input (or Ctrl-C / Ctrl-D), which leaves the wizard.
@ __wz_ask s prompt → ?String {
    : ( Vec String ) none ( vec_new [String] )
    ?? ( term_read_line prompt none ) {
        T line → { ^ @ ?String { T ( string_trim line ) } }
        F → { ^ @ ?String { F } }
    }
}

// "<question> [<now>]: "
@ __wz_prompt s question s now → String {
    : String q ( string_from question )
    ? > ( nurl_str_len now ) 0 {
        ( string_push_str q ` [` )
        ( string_push_str q now )
        ( string_push_str q `]` )
    } {}
    ( string_push_str q `: ` )
    ^ q
}

// A yes/no question; Enter answers `now`. F in `ok` at the end of input.
@ __wz_yesno s question b now inout b ok → b {
    : String q ( string_from question )
    ( string_push_str q ? now ` [Y/n]: ` ` [y/N]: ` )
    ?? ( __wz_ask ( string_data q ) ) {
        T a → {
            ? == ( string_len a ) 0 { ^ now } {}
            : i c ( string_get a 0 )
            ? | == c 121 == c 89 { ^ T } {}
            ? | == c 110 == c 78 { ^ F } {}
            ^ now
        }
        F → {
            = ok F
            ^ now
        }
    }
}

@ __wz_say s text → v { ( nurl_print text ) }

// Ask for every setting, onto `c`, and save them to `file`. F when the
// input ended before the last answer: nothing is saved then.
@ wizard_run inout Config c s file → b {
    ( __wz_say `\n── ncode setup ──\nEnter keeps the value in [brackets]; Ctrl-D leaves without saving.\n\n` )

    // 1. the server
    ( __wz_say `Which server runs the model?\n  1) OpenAI                        https://api.openai.com/v1\n  2) Ollama                        http://localhost:11434/v1\n  3) llama.cpp server, nurllama    http://localhost:8080/v1\n  4) LM Studio                     http://localhost:1234/v1\n  or the API root of any OpenAI-compatible server\n` )
    ?? ( __wz_ask ( string_data ( __wz_prompt `Server` ( string_data . c base_url ) ) ) ) {
        T a → {
            ? > ( string_len a ) 0 {
                : s pre ?? ( string_to_int a ) { T n → ( __wz_preset n ) F _ → `` }
                = . c base_url ? > ( nurl_str_len pre ) 0 ( string_from pre ) a
                ~ ( string_ends_with . c base_url `/` ) { = . c base_url ( string_substr . c base_url 0 - ( string_len . c base_url ) 1 ) }
            } {}
        }
        F → { ^ F }
    }

    // 2. where the key is
    ( __wz_say `\nThe API key is read from an environment variable; ncode never stores it.\nGive the variable's name, or - for the default (NCODE_API_KEY, then OPENAI_API_KEY; none at all is fine for a local server).\n` )
    ?? ( __wz_ask ( string_data ( __wz_prompt `Key variable` ? > ( string_len . c key_env ) 0 ( string_data . c key_env ) `-` ) ) ) {
        T a → {
            ? != 0 ( nurl_str_eq ( string_data a ) `-` ) { = . c key_env ( string_new ) } {
                ? > ( string_len a ) 0 { = . c key_env a } {}
            }
        }
        F → { ^ F }
    }
    : String key ( config_api_key c )
    ? > ( string_len . c key_env ) 0 {
        ( __wz_say ? > ( string_len key ) 0 `  (it is set)\n` `  (it is not set now: set it before ncode talks to the server)\n` )
    } {}

    // 3. the model, from the server's list when it gives one
    ( __wz_say `\nAsking the server for its models…\n` )
    : OpenAI api ( openai_with_retries ( openai_new ( string_data . c base_url ) ( string_data key ) ) 1 )
    : ~ i n 0
    : ~ i now 0  // the number of the model in force, 0 when not listed
    : ( Vec String ) ids ?? ( openai_models api ) {
        T v → v
        F e → {
            ( __wz_say `  the list did not come: ` )
            ( __wz_say ( string_data ( openai_err_text e ) ) )
            ( __wz_say `\n` )
            ( vec_new [String] )
        }
    }
    = n ( vec_len [String] ids )
    : ~ i k 0
    ~ < k n {
        : String id ( vec_at [String] ids k )
        ? != 0 ( nurl_str_eq ( string_data id ) ( string_data . c model ) ) { = now + k 1 } {}
        : String line ( string_from `  ` )
        ( string_push_int line + k 1 )
        ( string_push_str line `) ` )
        ( string_push_str line ( string_data id ) )
        ( string_push_str line `\n` )
        ( __wz_say ( string_data line ) )
        = k + k 1
    }
    : ~ String shown ( string_from ( string_data . c model ) )
    ? & == ( string_len shown ) 0 > n 0 { = now 1 } {}
    ? > now 0 {
        = shown ( string_new )
        ( string_push_int shown now )
        ( string_push_str shown `: ` )
        ( string_push_str shown ( string_data ( vec_at [String] ids - now 1 ) ) )
    } {}
    : ~ b asking T
    ~ asking {
        ?? ( __wz_ask ( string_data ( __wz_prompt ? > n 0 `Model (number or name)` `Model` ( string_data shown ) ) ) ) {
            T a → {
                ? == ( string_len a ) 0 {
                    ? > now 0 { = . c model ( string_from ( string_data ( vec_at [String] ids - now 1 ) ) ) } {}
                } {
                    : i pick ?? ( string_to_int a ) { T x → x F _ → 0 }
                    = . c model ? & >= pick 1 <= pick n ( string_from ( string_data ( vec_at [String] ids - pick 1 ) ) ) a
                }
                ? > ( string_len . c model ) 0 { = asking F } { ( __wz_say `  a model is needed\n` ) }
            }
            F → { ^ F }
        }
    }

    // 4. how far the tools may go on their own
    ( __wz_say `\n` )
    : ~ b ok T
    : b ask_first ( __wz_yesno `Ask before a tool writes a file or runs a command?` ! . c auto_yes ok )
    ? ok {} { ^ F }
    = . c auto_yes ! ask_first

    // 5. the model's reasoning
    : b think ( __wz_yesno `Show the model's reasoning as it thinks?` . c show_thinking ok )
    ? ok {} { ^ F }
    = . c show_thinking think

    // 6. how long a command may run
    : String secs ( string_new )
    ( string_push_int secs / . c cmd_timeout_ms 1000 )
    ?? ( __wz_ask ( string_data ( __wz_prompt `Longest a command may run, in seconds` ( string_data secs ) ) ) ) {
        T a → {
            ?? ( string_to_int a ) { T x → { ? > x 0 { = . c cmd_timeout_ms * x 1000 } {} } F _ → {} }
        }
        F → { ^ F }
    }

    ( wizard_save c file )
    ^ T
}

// Write the wizard's settings into `file`, keeping its other keys.
@ wizard_save Config c s file → v {
    ? == ( nurl_str_len file ) 0 {
        ( nurl_eprint `ncode: this system names no config directory: the settings hold for this session only\n` )
        ^
    } {}
    : ~ Json j ( json_obj_new )
    ? ( file_exists file ) {
        ?? ( read_file file ) {
            T text → { ?? ( json_parse ( string_data text ) ) { T old → { ? ( json_is_obj old ) { = j old } {} } F _ → {} } }
            F _ → {}
        }
    } {}
    ( json_obj_set j `base_url` ( json_str_lit ( string_data . c base_url ) ) )
    ( json_obj_set j `api_key_env` ( json_str_lit ( string_data . c key_env ) ) )
    ( json_obj_set j `model` ( json_str_lit ( string_data . c model ) ) )
    ( json_obj_set j `auto_yes` ( json_bool . c auto_yes ) )
    ( json_obj_set j `show_thinking` ( json_bool . c show_thinking ) )
    ( json_obj_set j `command_timeout_ms` ( json_int . c cmd_timeout_ms ) )
    : !v IoErr _d ( dir_create_all ( string_data ( path_dirname file ) ) )
    : String text ( json_pretty j )
    ( string_push_str text `\n` )
    ?? ( write_file file ( string_data text ) ) {
        T _ → {
            ( nurl_print `\nSaved to ` )
            ( nurl_print file )
            ( nurl_print `\n\n` )
        }
        F _ → {
            ( nurl_eprint `ncode: cannot write ` )
            ( nurl_eprint file )
            ( nurl_eprint `: the settings hold for this session only\n` )
        }
    }
}
