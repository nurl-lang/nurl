// packages/nurllama/src/config.nu — the `nurllama start` config file.
//
// A small JSON file at $NURLLAMA_HOME/config.json (default
// ~/.nurllama/config.json) that remembers the wizard's choices so a
// second `nurllama start` can reuse them:
//
//   { "model":      "<path or store name>",
//     "host":       "127.0.0.1" | "0.0.0.0",
//     "port":       11434,
//     "auth":       "open" | "token",
//     "token":      "<bearer token, when auth=token>",
//     "models_dir": "<directory the wizard scans for *.gguf>",
//     "ctx":        0 | -1 | N,
//     "kv":         "f16" | "q8" | "q4",
//     "gpus":       "" (auto) | "0" | "0,1",
//     "split":      "" (by free memory) | "3,1",
//     "mtp":        "" (found with the model) | "off" | "<mtp-*.gguf>",
//     "mcp_servers": { NAME: {"command", "args", "env"} | {"url", "headers"} } }
//
// `mcp_servers` (the web chat's MCP servers, src/mcp.nu, as .mcp.json
// writes them) is kept by `serve` too: a file that holds only it is not a
// wizard's config (cfg_exists), and saving one keeps the other. Each save
// reads the file, changes its part and writes it back under one lock
// (g_cfg_mu), so two saves at once do not lose either's change; a file
// that is there but cannot be read as a JSON object is not written over
// (what it holds would be lost). It is written whole and owner-only — it
// holds the server's token and the MCP servers' headers and environments.
//
//   ( cfg_path root )        → String   the config file path (owned)
//   ( cfg_exists root )      → b        a wizard's config is there
//   ( cfg_load root )        → ?NlConfig
//   ( cfg_save root cfg )    → b
//   ( cfg_mcp_load root )    → !Json String  the MCP servers ({} none), or why the file cannot be read
//   ( cfg_mcp_store root servers ) → String  "" saved, else why not

$ `stdlib/core/string.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/path.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/ext/json.nu`

// Held around every read-change-write of the config file.
: Mutex g_cfg_mu ( mutex_new )

: NlConfig {
    String model
    String host
    i port
    String auth
    String token
    String models_dir
    i ctx  // context positions: 0 = the default (4096), -1 = as large as the device holds
    String kv  // the KV cache: f16 (default), q8 (about twice the context), q4 (four times)
    String gpus  // the devices a model may use (llm_set_gpus): "" = auto
    String split  // how its layers divide across them (llm_set_split): "" = by free memory
    String mtp  // a qwen4exp model's MTP file (sidecar.nu: nl_set_mtp): "" = the one found with it, off = none
    b preload  // the server loads the model as it starts, not at the first request, and fills its expert cache while nobody asks (api.nu: __api_warmer)
}

@ cfg_path String root → String {
    ^ ( path_join ( string_data root ) `config.json` )
}

@ cfg_exists String root → b {
    : String p ( cfg_path root )
    ? ( file_exists ( string_data p ) ) {} { ^ F }
    // (a file `serve` wrote with only the MCP servers is not one)
    ?? ( __cfg_file root ) {
        T j → { ^ ( json_obj_has j `host` ) }
        F _ → { ^ F }
    }
}

// The config file as a JSON object: {} when there is none; why not when
// it is there but cannot be read, or is not a JSON object.
@ __cfg_file String root → !Json String {
    : String p ( cfg_path root )
    ? ( file_exists ( string_data p ) ) {} { ^ @ !Json String { T ( json_obj_new ) } }
    ?? ( read_file ( string_data p ) ) {
        T txt → {
            ?? ( json_parse ( string_data txt ) ) {
                T j → { ? ( json_is_obj j ) { ^ @ !Json String { T j } } {} }
                F _ → {}
            }
            : String m ( string_clone p )
            ( string_push_str m ` is not a JSON object: it is left as it is` )
            ^ @ !Json String { F m }
        }
        F _ → {
            : String m ( string_clone p )
            ( string_push_str m ` cannot be read: it is left as it is` )
            ^ @ !Json String { F m }
        }
    }
}

// Write `j` as the config file (its directory made if need be): whole,
// and only its owner may read it.
@ __cfg_write String root Json j → b {
    ?? ( dir_create_all ( string_data root ) ) { T _ → {} F _ → {} }
    : String txt ( json_pretty j )
    ( string_push_char txt 10 )
    : String p ( cfg_path root )
    ^ ?? ( write_file_private ( string_data p ) ( string_data txt ) ) { T _ → T F _ → F }
}

@ cfg_mcp_load String root → !Json String {
    ?? ( __cfg_file root ) {
        T j → {
            ?? ( json_obj_get j `mcp_servers` ) { T v → { ? ( json_is_obj v ) { ^ @ !Json String { T ( json_clone v ) } } {} } F → {} }
            ^ @ !Json String { T ( json_obj_new ) }
        }
        F e → { ^ @ !Json String { F e } }
    }
}

// The MCP servers saved, the rest of the file as it was: "" when they
// are, else why not.
@ cfg_mcp_store String root Json servers → String {
    ( mutex_lock g_cfg_mu )
    ?? ( __cfg_file root ) {
        T j → {
            : b _1 ( json_obj_set j `mcp_servers` ( json_clone servers ) )
            : b ok ( __cfg_write root j )
            ( mutex_unlock g_cfg_mu )
            ? ok { ^ ( string_new ) } {}
            : String m ( cfg_path root )
            ( string_push_str m ` cannot be written` )
            ^ m
        }
        F e → {
            ( mutex_unlock g_cfg_mu )
            ^ e
        }
    }
}

@ __cfg_str Json j s key s def → String {
    ?? ( json_obj_get j key ) {
        T v → { ^ ( string_from ( json_str_data v ) ) }
        F → { ^ ( string_from def ) }
    }
}

@ __cfg_int Json j s key i def → i {
    ?? ( json_obj_get j key ) {
        T v → { ?? ( json_num_as_i v ) { T n → { ^ n } F → {} } }
        F → {}
    }
    ^ def
}

@ __cfg_bool Json j s key b def → b {
    ?? ( json_obj_get j key ) {
        T v → { ? ( json_is_bool v ) { ^ ( json_as_bool v ) } {} }
        F → {}
    }
    ^ def
}

// Load the config, or None when it is absent or unparseable.
@ cfg_load String root → ?NlConfig {
    : String p ( cfg_path root )
    ?? ( read_file ( string_data p ) ) {
        T txt → {
            ?? ( json_parse ( string_data txt ) ) {
                T j → {
                    ^ @ ?NlConfig { T @ NlConfig {
                            ( __cfg_str j `model` `` )
                            ( __cfg_str j `host` `127.0.0.1` )
                            ( __cfg_int j `port` 11434 )
                            ( __cfg_str j `auth` `open` )
                            ( __cfg_str j `token` `` )
                            ( __cfg_str j `models_dir` `` )
                            ( __cfg_int j `ctx` 0 )
                            ( __cfg_str j `kv` `f16` )
                            ( __cfg_str j `gpus` `` )
                            ( __cfg_str j `split` `` )
                            ( __cfg_str j `mtp` `` )
                            ( __cfg_bool j `preload` T )
                        } }
                }
                F _e → {}
            }
        }
        F _ → {}
    }
    ^ @ ?NlConfig { F }
}

// Serialise + write. Returns T on success. Creates $NURLLAMA_HOME if
// it does not exist (the store already does, but a fresh box may not).
// What else the file holds (the MCP servers) stays.
@ cfg_save String root NlConfig c → b {
    ( mutex_lock g_cfg_mu )
    : Json j ?? ( __cfg_file root ) {
        T x → x
        F e → {
            ( mutex_unlock g_cfg_mu )
            ( nurl_eprint `nurllama: ` )
            ( nurl_eprint ( string_data e ) )
            ( nurl_eprint `\n` )
            ^ F
        }
    }
    : b _1 ( json_obj_set j `model` ( json_str_lit ( string_data . c model ) ) )
    : b _2 ( json_obj_set j `host` ( json_str_lit ( string_data . c host ) ) )
    : b _3 ( json_obj_set j `port` ( json_int . c port ) )
    : b _4 ( json_obj_set j `auth` ( json_str_lit ( string_data . c auth ) ) )
    : b _5 ( json_obj_set j `token` ( json_str_lit ( string_data . c token ) ) )
    : b _6 ( json_obj_set j `models_dir` ( json_str_lit ( string_data . c models_dir ) ) )
    : b _7 ( json_obj_set j `ctx` ( json_int . c ctx ) )
    : b _8 ( json_obj_set j `kv` ( json_str_lit ( string_data . c kv ) ) )
    : b _9 ( json_obj_set j `gpus` ( json_str_lit ( string_data . c gpus ) ) )
    : b _10 ( json_obj_set j `split` ( json_str_lit ( string_data . c split ) ) )
    : b _11 ( json_obj_set j `mtp` ( json_str_lit ( string_data . c mtp ) ) )
    : b _12 ( json_obj_set j `preload` ( json_bool . c preload ) )
    : b ok ( __cfg_write root j )
    ( mutex_unlock g_cfg_mu )
    ^ ok
}
