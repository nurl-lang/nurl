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
// wizard's config (cfg_exists), and saving one keeps the other.
//
//   ( cfg_path root )        → String   the config file path (owned)
//   ( cfg_exists root )      → b        a wizard's config is there
//   ( cfg_load root )        → ?NlConfig
//   ( cfg_save root cfg )    → b
//   ( cfg_mcp_load root )    → Json     the MCP servers ({} none)
//   ( cfg_mcp_store root servers ) → b

$ `stdlib/core/string.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/path.nu`
$ `stdlib/ext/json.nu`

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
}

@ cfg_path String root → String {
    ^ ( path_join ( string_data root ) `config.json` )
}

@ cfg_exists String root → b {
    : String p ( cfg_path root )
    ? ( file_exists ( string_data p ) ) {} { ^ F }
    // (a file `serve` wrote with only the MCP servers is not one)
    ^ ( json_obj_has ( __cfg_file root ) `host` )
}

// The config file as a JSON object: {} when there is none, or it is not
// one.
@ __cfg_file String root → Json {
    : String p ( cfg_path root )
    ?? ( read_file ( string_data p ) ) {
        T txt → {
            ?? ( json_parse ( string_data txt ) ) {
                T j → { ? ( json_is_obj j ) { ^ j } {} }
                F _ → {}
            }
        }
        F _ → {}
    }
    ^ ( json_obj_new )
}

// Write `j` as the config file (its directory made if need be).
@ __cfg_write String root Json j → b {
    ?? ( dir_create_all ( string_data root ) ) { T _ → {} F _ → {} }
    : String txt ( json_pretty j )
    ( string_push_char txt 10 )
    : String p ( cfg_path root )
    ^ ?? ( write_file ( string_data p ) ( string_data txt ) ) { T _ → T F _ → F }
}

@ cfg_mcp_load String root → Json {
    ?? ( json_obj_get ( __cfg_file root ) `mcp_servers` ) { T v → { ? ( json_is_obj v ) { ^ ( json_clone v ) } {} } F → {} }
    ^ ( json_obj_new )
}

// The MCP servers saved, the rest of the file as it was.
@ cfg_mcp_store String root Json servers → b {
    : Json j ( __cfg_file root )
    : b _1 ( json_obj_set j `mcp_servers` ( json_clone servers ) )
    ^ ( __cfg_write root j )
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
    : Json j ( __cfg_file root )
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
    ^ ( __cfg_write root j )
}
