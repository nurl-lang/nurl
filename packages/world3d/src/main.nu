// world3d/main.nu — the command: films, pictures and models from the shell.

$ `stdlib/core/io.nu`
$ `stdlib/std/fs.nu`
$ `deps/cli/src/cli.nu`
$ `script.nu`
$ `agent.nu`
$ `view.nu`
$ `fly_serve.nu`

@ __fail s why → i { ( nurl_eprint `world3d: ` ) ( nurl_eprintln why ) ^ 1 }

// The script of the first argument, with what the flags change in it.
@ __script_of CliCtx x b whole → !Script String {
    ? < ( ctx_nargs x ) 1 { ^ @ !Script String { F ( string_from `a script is wanted (film.toml)` ) } } {}
    : ~ Script p \ ( script_read ( string_data ( ctx_arg x 0 ) ) whole )
    ? > ( ctx_int x `paths` ) 0 { = . . p shot paths ( ctx_int x `paths` ) } {}
    ? ( ctx_bool x `quick` ) {
        = . . p shot width * 2 / + 3 . . p shot width 4
        = . . p shot height * 2 / + 3 . . p shot height 4
        = . . p shot paths / + 3 . . p shot paths 4
    } {}
    ^ @ !Script String { T p }
}

@ __out CliCtx x s other → String {
    ^ ? > ( ctx_nargs x ) 1 ( ctx_arg x 1 ) ( string_from other )
}

@ main → i {
    : Cli c ( cli_new `world3d` `worlds, and films of them, from a script` ( pkg_version ) )
    ( cli_flag_int c `paths` 112 `N` `paths a pixel, instead of the script's` 0 `` )
    ( cli_flag_float c `at` 116 `SECONDS` `the moment of a still` 0.0 `` )
    ( cli_flag_bool c `quick` 113 `half the size and a quarter of the paths, to try things out` )
    ( cli_cmd c `render` `SCRIPT [OUT.mp4 | DIRECTORY]: the whole film` \ CliCtx x → i {
        ?? ( __script_of x T ) {
            T p → {
                : String out ( __out x `film.mp4` )
                ?? ( script_film p ( string_data out ) ) {
                    T n → { ( nurl_print ( string_data out ) ) ( nurl_print `: ` ) ( nurl_print ( nurl_str_int n ) ) ( nurl_println ` pictures` ) ^ 0 }
                    F why → { ^ ( __fail ( string_data why ) ) }
                }
            }
            F why → { ^ ( __fail ( string_data why ) ) }
        }
    } )
    ( cli_cmd c `still` `SCRIPT [OUT.png]: one picture, at --at seconds` \ CliCtx x → i {
        ?? ( __script_of x T ) {
            T p → {
                : String out ( __out x `still.png` )
                ?? ( script_still p ( ctx_float x `at` ) ) {
                    T im → {
                        ?? ( write_file_bytes ( string_data out ) ( png_encode im ) ) { T _ → {} F _ → { ^ ( __fail `the picture cannot be written` ) } }
                        ( nurl_println ( string_data out ) )
                        ^ 0
                    }
                    F why → { ^ ( __fail ( string_data why ) ) }
                }
            }
            F why → { ^ ( __fail ( string_data why ) ) }
        }
    } )
    ( cli_cmd c `check` `SCRIPT: says what is wrong with it, or nothing` \ CliCtx x → i {
        ^ ?? ( __script_of x F ) { T _ → 0 F why → ( __fail ( string_data why ) ) }
    } )
    ( cli_flag_int c `port` 0 `N` `where view and fly serve` 8700 `` )
    ( cli_flag_str c `host` 0 `ADDRESS` `which of the machine's addresses they serve on` `127.0.0.1` `` )
    ( cli_flag_str c `name` 0 `NAMES` `other names they are asked for by, as behind a proxy (a.example,b.example)` `` `` )
    ( cli_cmd c `view` `SCRIPT: go through its world in the browser` \ CliCtx x → i {
        ^ ?? ( __script_of x T ) { T p → ( view_serve p ( string_data ( ctx_str x `host` ) ) ( ctx_int x `port` ) ( string_data ( ctx_str x `name` ) ) ) F why → ( __fail ( string_data why ) ) }
    } )
    ( cli_flag_int c `seed` 0 `N` `the world fly begins in (0: any)` 0 `` )
    ( cli_flag_str c `maps` 0 `DIR` `where fly keeps the maps that people bring (default: with your other data)` `` `` )
    ( cli_cmd c `fly` `fly through a made world in the browser, with mouse and keys` \ CliCtx x → i {
        ^ ( fly_serve ( ctx_int x `seed` ) ( string_data ( ctx_str x `host` ) ) ( ctx_int x `port` ) ( string_data ( ctx_str x `name` ) ) ( string_data ( ctx_str x `maps` ) ) )
    } )
    ( cli_cmd c `guide` `everything a script may say` \ CliCtx _x → i { ( nurl_print ( script_guide ) ) ^ 0 } )
    ( cli_cmd c `mcp` `serve agents over stdin and stdout (MCP)` \ CliCtx _x → i {
        ^ ?? ( mcp_server_serve_stdio ( agent_server ) ) { T _ → 0 F _ → 1 }
    } )
    ( cli_cmd c `convert` `IN OUT: one model format into another` \ CliCtx x → i {
        ? < ( ctx_nargs x ) 2 { ^ ( __fail `two files are wanted: from, to` ) } {}
        ?? ( model_load ( string_data ( ctx_arg x 0 ) ) ) {
            T m → { ^ ?? ( model_save m ( string_data ( ctx_arg x 1 ) ) ) { T _ → 0 F why → ( __fail ( string_data why ) ) } }
            F why → { ^ ( __fail ( string_data why ) ) }
        }
    } )
    ^ ( cli_run c )
}
