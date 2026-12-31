// model3d — the package's command-line tool.
//
//   model3d info <file>            what is in it
//   model3d convert <in> <out>     into the format of <out>'s extension
//   model3d check <file>           is it whole? 1 where it is not
//
// Exit codes: 0 ok · 1 a file that cannot be read, written or is not whole ·
// 2 usage.

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/path.nu`
$ `deps/cli/src/cli.nu`
$ `deps/scene3d/src/scene3d.nu`
$ `model3d.nu`

@ __err String why → i {
    ( nurl_eprint `model3d: ` )
    ( nurl_eprintln ( string_data why ) )
    ^ 1
}

@ __count s what i n → v {
    ? == n 0 { ^ } {}
    ( nurl_print `  ` ) ( nurl_print what ) ( nurl_print ` ` ) ( nurl_println ( nurl_str_int n ) )
}

@ __name String n → s { ^ ? > ( string_len n ) 0 ( string_data n ) `(no name)` }

@ __v3 V3 v → String {
    : ~ String o ( string_new )
    ( string_push_float o . v x ) ( string_push_char o 32 ) ( string_push_float o . v y ) ( string_push_char o 32 ) ( string_push_float o . v z )
    ^ o
}

// The box around everything that shows, as the scene stands; of splats, around
// their middles.
@ scene_bounds Scene sc → Box3 {
    : Pose pose ( pose_at sc -1 0.0 )
    : ~ Box3 b ( _flat_box sc pose )
    : ~ i k 0
    ~ n . sc nodes {
        ? & & >= . n splats 0 < . n splats ( vec_len [Splats] . sc splats ) ! ( vec_at [b] . pose hidden k ) {
            : Splats s0 ( vec_at [Splats] . sc splats . n splats )
            : Aff at ( vec_at [Aff] . pose world k )
            : ~ i j 0
            ~ < j ( splats_count s0 ) { = b ( box3_grow b ( aff_point at ( at3 . s0 pos j ) ) ) = j + j 1 }
        } {}
        = k + k 1
    }
    ^ b
}

// How many of the numbers are not finite.
@ __wild ( Vec f32 ) v → i {
    : ~ i n 0
    ~ x v { ? == 0.0 * 0.0 # f x {} { = n + n 1 } }
    ^ n
}

@ __info CliCtx x → i {
    ? != ( ctx_nargs x ) 1 { ( nurl_eprintln `usage: model3d info <file>` ) ^ 2 } {}
    : String path ( ctx_arg x 0 )
    ?? ( model_load ( string_data path ) ) {
        F e → { ^ ( __err e ) }
        T sc → {
            : ~ i v 0
            : ~ i t 0
            : ~ i points 0
            ~ m . sc meshes {
                ~ p . m parts {
                    = v + v ( part_vertices p )
                    = t + t ( part_triangles p )
                    ? == 0 ( vec_len [u32] . p idx ) { = points + points ( part_vertices p ) } {}
                }
            }
            ( nurl_println ( string_data path ) )
            ( __count `nodes` ( vec_len [SceneNode] . sc nodes ) )
            ( __count `meshes` ( vec_len [Mesh] . sc meshes ) )
            ( __count `vertices` v )
            ( __count `triangles` t )
            ( __count `points` points )
            ~ s0 . sc splats { ( __count `splats` ( splats_count s0 ) ) }
            ~ s0 . sc scatters { ( __count `instances` ( scatter_len s0 ) ) }
            ( __count `materials` ( vec_len [Material] . sc materials ) )
            ( __count `textures` ( vec_len [Texture] . sc textures ) )
            ( __count `cameras` ( vec_len [Camera] . sc cameras ) )
            ( __count `lights` ( vec_len [Light] . sc lights ) )
            ( __count `skins` ( vec_len [Skin] . sc skins ) )
            : Box3 b ( scene_bounds sc )
            ? ( box3_is_none b ) {} {
                ( nurl_print `  from ` ) ( nurl_println ( string_data ( __v3 . b lo ) ) )
                ( nurl_print `  to ` ) ( nurl_println ( string_data ( __v3 . b hi ) ) )
            }
            : ~ i k 0
            ~ a . sc anims {
                ( nurl_print `  animation ` ) ( nurl_print ( __name . a name ) ) ( nurl_print `, ` ) ( nurl_print ( nurl_str_float ( scene_length sc k ) ) ) ( nurl_println ` s` )
                = k + k 1
            }
            ~ m . sc materials { ( nurl_print `  material ` ) ( nurl_println ( __name . m name ) ) }
            ~ q . sc textures {
                ( nurl_print `  texture ` ) ( nurl_print ( __name . q name ) ) ( nurl_print ` ` )
                ( nurl_print ( nurl_str_int . . q img width ) ) ( nurl_print `x` ) ( nurl_println ( nurl_str_int . . q img height ) )
            }
        }
    }
    ^ 0
}

@ __convert CliCtx x → i {
    ? != ( ctx_nargs x ) 2 { ( nurl_eprintln `usage: model3d convert <in> <out>` ) ^ 2 } {}
    : String from ( ctx_arg x 0 )
    : String to ( ctx_arg x 1 )
    ?? ( model_load ( string_data from ) ) {
        F e → { ^ ( __err e ) }
        T sc → {
            ?? ( model_save sc ( string_data to ) ) { T _ → {} F e → { ^ ( __err e ) } }
            : String lost ( model_lost sc ( string_data ( path_extension ( string_data to ) ) ) )
            ? > ( string_len lost ) 0 { ( nurl_eprint `model3d: left out, the format has no place for them: ` ) ( nurl_eprintln ( string_data lost ) ) } {}
        }
    }
    ^ 0
}

@ __check CliCtx x → i {
    ? != ( ctx_nargs x ) 1 { ( nurl_eprintln `usage: model3d check <file>` ) ^ 2 } {}
    : String path ( ctx_arg x 0 )
    ?? ( model_load ( string_data path ) ) {
        F e → { ^ ( __err e ) }
        T sc → {
            : ~ i bad 0
            : String w ( scene_problem sc )
            ? > ( string_len w ) 0 { ( nurl_println ( string_data w ) ) = bad 1 } {}
            ~ t . sc textures {
                ? == 0 . . t img width { ( nurl_print `texture '` ) ( nurl_print ( string_data . t name ) ) ( nurl_println `': its picture is not there, or of a kind that is not read` ) = bad 1 } {}
            }
            ~ m . sc meshes {
                : ~ i flat 0
                : ~ i wild 0
                : ~ i odd 0
                ~ p . m parts {
                    = odd + + + odd ( __wild . p nrm ) ( __wild . p tan ) + + ( __wild . p uv ) ( __wild . p uv1 ) + ( __wild . p col ) ( __wild . p weights )
                    ~ t . p morphs { = odd + + odd ( __wild . t pos ) ( __wild . t nrm ) }
                    : ~ i k 0
                    ~ < k ( part_vertices p ) { ? ( v3_is_finite ( at3 . p pos k ) ) {} { = wild + wild 1 } = k + k 1 }
                    = k 0
                    ~ < k ( part_triangles p ) {
                        : i a # i ( vec_at [u32] . p idx * 3 k )
                        : i b2 # i ( vec_at [u32] . p idx + * 3 k 1 )
                        : i c # i ( vec_at [u32] . p idx + * 3 k 2 )
                        : V3 pa ( at3 . p pos a )
                        : V3 n ( v3_cross ( v3_sub ( at3 . p pos b2 ) pa ) ( v3_sub ( at3 . p pos c ) pa ) )
                        ? == ( v3_len n ) 0.0 { = flat + flat 1 } {}
                        = k + k 1
                    }
                }
                ? > wild 0 { ( nurl_print `mesh '` ) ( nurl_print ( string_data . m name ) ) ( nurl_print `': vertices that are not finite: ` ) ( nurl_println ( nurl_str_int wild ) ) = bad 1 } {}
                ? > odd 0 { ( nurl_print `mesh '` ) ( nurl_print ( string_data . m name ) ) ( nurl_print `': numbers of its vertices that are not finite: ` ) ( nurl_println ( nurl_str_int odd ) ) = bad 1 } {}
                // (no fault of the file, but good to know)
                ? > flat 0 { ( nurl_print `note: mesh '` ) ( nurl_print ( string_data . m name ) ) ( nurl_print `': triangles without a surface: ` ) ( nurl_println ( nurl_str_int flat ) ) } {}
            }
            ~ s0 . sc splats {
                : i wild + + ( __wild . s0 pos ) ( __wild . s0 size ) + ( __wild . s0 rot ) + ( __wild . s0 alpha ) ( __wild . s0 sh )
                ? > wild 0 { ( nurl_print `splats '` ) ( nurl_print ( string_data . s0 name ) ) ( nurl_print `': numbers that are not finite: ` ) ( nurl_println ( nurl_str_int wild ) ) = bad 1 } {}
            }
            ? == bad 0 { ( nurl_println `ok` ) } {}
            ^ bad
        }
    }
}

@ main → i {
    : Cli c ( cli_new `model3d` `3-D model files: what is in them, into another format, are they whole` ( pkg_version ) )
    ( cli_cmd c `info` `what is in a file` \ CliCtx x → i { ^ ( __info x ) } )
    ( cli_cmd c `convert` `a file into the format of another's extension` \ CliCtx x → i { ^ ( __convert x ) } )
    ( cli_cmd c `check` `is a file whole? exit code 1 where it is not` \ CliCtx x → i { ^ ( __check x ) } )
    ^ ( cli_run c )
}
