// world3d/agent.nu — the same for agents: an MCP server over stdin and stdout.
//
//   world_guide    what a script may say
//   world_check    what is wrong with one
//   world_still    a picture of it, back in the answer
//   world_render   the film, into a file under the directory the server runs in

$ `stdlib/core/string.nu`
$ `stdlib/ext/json.nu`
$ `stdlib/ext/mcp.nu`
$ `stdlib/ext/mcp_server.nu`
$ `stdlib/std/encode.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/path.nu`
$ `script.nu`
$ `guide.nu`

@ __arg_num Json a s key f other → f { ^ ?? ( json_obj_get a key ) { T v → ?? ( json_num_as_f v ) { T x → x F → other } F → other } }

@ __arg_script Json a b whole → !Script String {
    ?? ( json_obj_get a `script` ) {
        T v → {
            // (an agent may hand the script over as text, or as the object itself)
            ? ( json_is_str v ) {
                : Json j \ ( script_parse ( json_as_str v ) )
                ^ ( script_of j `.` T whole )
            } {}
            ^ ( script_of v `.` T whole )
        }
        F → { ^ @ !Script String { F ( string_from `"script" is missing: see world_guide` ) } }
    }
}

@ __still Json a → Json {
    ?? ( __arg_script a T ) {
        F why → { ^ ( mcp_tool_result_error ( string_data why ) ) }
        T p0 → {
            : [s nums [s | `at` `width` `paths`]
            ~ w nums {
                ?? ( json_obj_get a w ) {
                    T v → { ?? ( json_num_as_f v ) { T _ → {} F → { : ~ String o ( string_from w ) ( string_push_str o ` is a number` ) ^ ( mcp_tool_result_error ( string_data o ) ) } } }
                    F → {}
                }
            }
            : ~ Script p ( mem_dup p0 )
            : f tall / # f . . p shot height # f . . p shot width
            // (neither side of a picture is longer than 1920)
            : f wide ( f_min ( f_clamp ( __arg_num a `width` 640.0 ) 64.0 1920.0 ) / 1920.0 tall )
            : i w # i ( f_max 16.0 wide )
            : i h # i ( f_min 1920.0 * # f w tall )
            = . . p shot height ? < h 16 16 h
            = . . p shot width w
            = . . p shot paths # i ( f_clamp ( __arg_num a `paths` 48.0 ) 1.0 4096.0 )
            ?? ( script_still p ( __arg_num a `at` 0.0 ) ) {
                F why → { ^ ( mcp_tool_result_error ( string_data why ) ) }
                T im → {
                    : Json c ( json_obj_new )
                    : b _t ( json_obj_set c `type` ( json_str_lit `image` ) )
                    : b _d ( json_obj_set c `data` ( json_str_lit ( string_data ( b64_encode_vec ( png_encode im ) ) ) ) )
                    : b _m ( json_obj_set c `mimeType` ( json_str_lit `image/png` ) )
                    : Json cs ( json_arr_new )
                    : b _p ( json_arr_push cs c )
                    : Json r ( json_obj_new )
                    : b _r ( json_obj_set r `content` cs )
                    ^ r
                }
            }
        }
    }
}

@ __film_out Json a → Json {
    ?? ( __arg_script a T ) {
        F why → { ^ ( mcp_tool_result_error ( string_data why ) ) }
        T p → {
            : String out ?? ( json_obj_get a `out` ) { T v → ( string_from ( json_as_str v ) ) F → ( string_from `film.mp4` ) }
            : String ext ( string_to_lower ( path_extension ( string_data out ) ) )
            ? | | != 0 ( nurl_str_eq ( string_data ext ) `mp4` ) != 0 ( nurl_str_eq ( string_data ext ) `m4v` ) != 0 ( nurl_str_eq ( string_data ext ) `mov` ) {} { ^ ( mcp_tool_result_error `"out" is a film: a name that ends in .mp4, .m4v or .mov` ) }
            // (a link may lead out of the directory, though the name does not)
            : String dir ( path_dirname ( string_data out ) )
            : String under ? == ( string_len dir ) 0 ( string_from `.` ) dir
            ? & ( path_rel_ok ( string_data out ) ) ( path_within `.` ( string_data under ) ) {} { ^ ( mcp_tool_result_error `"out" is a name in the server's own directory, or in one that is there already below it` ) }
            // (…and one that is there under the very name may lead to a directory for single pictures)
            ? ?? ( fs_stat ( string_data out ) ) { T x → ( stat_is_dir x ) F _ → F } { ^ ( mcp_tool_result_error `"out" is a directory` ) } {}
            ?? ( script_film p ( string_data out ) ) {
                F why → { ^ ( mcp_tool_result_error ( string_data why ) ) }
                T n → {
                    : ~ String o ( string_clone out )
                    ( string_push_str o `: ` ) ( string_push_int o n ) ( string_push_str o ` pictures` )
                    ^ ( mcp_tool_result_text ( string_data o ) )
                }
            }
        }
    }
}

@ agent_server → McpServer {
    : McpServer m ( mcp_server_new `world3d` ( pkg_version ) )
    ( mcp_server_set_instructions m `Builds 3-D worlds and films of them from a script. Read world_guide once, then go round: write a script, look at it with world_still, change what is wrong, and render the film with world_render when a few stills along it look right.` )
    ( mcp_server_add_tool m `world_guide` `Everything a script may say, on one page. Read it before writing one.` ( mcp_schema_empty ) \ Json _a → Json { ^ ( mcp_tool_result_text ( script_guide ) ) } )
    : Json s1 ( mcp_schema_of1 `script` `string` `the script: TOML or JSON` T )
    ( mcp_server_add_tool m `world_check` `Says what is wrong with a script and where, or "ok".` s1 \ Json a → Json {
        ^ ?? ( __arg_script a F ) { T _ → ( mcp_tool_result_text `ok` ) F why → ( mcp_tool_result_error ( string_data why ) ) }
    } )
    : Json s2 ( mcp_schema_of1 `script` `string` `the script: TOML or JSON` T )
    ( mcp_schema_prop s2 `at` `number` `the moment, seconds (0)` F )
    ( mcp_schema_prop s2 `width` `number` `of the picture, pixels (640)` F )
    ( mcp_schema_prop s2 `paths` `number` `a pixel (48); more take the noise away` F )
    ( mcp_server_add_tool m `world_still` `One picture of the script's world, as an image. A second or two.` s2 \ Json a → Json { ^ ( __still a ) } )
    : Json s3 ( mcp_schema_of1 `script` `string` `the script: TOML or JSON` T )
    ( mcp_schema_prop s3 `out` `string` `file name (film.mp4)` F )
    ( mcp_server_add_tool m `world_render` `The whole film, as H.264 in MP4. Takes about a second a picture at 1080p.` s3 \ Json a → Json { ^ ( __film_out a ) } )
    ^ m
}
