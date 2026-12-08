// packages/nurllama/src/sidecar.nu — the files a model file comes with.
//
// A converter writes some of a model apart from it: the vision projector
// (mmproj-*.gguf) and qwen4exp's multi-token-prediction block
// (mtp-<name>-<quant>.gguf, the main file being converted --no-mtp).
// They are found beside the model file or, for a model in hub's cache, in
// the same repository and revision cached there.
//
//   ( nl_sidecar name path prefix disp )  → ?String  the best such file
//   ( nl_mtp_for name path cfgc disp )    → String   the MTP file the model
//                                                    opens with ("" none)
//   ( nl_set_mtp choice )                 --mtp / the config's `mtp`: ""
//                                         finds one, `off` takes none, else
//                                         the file to use
//   ( nl_mtp_ref ref path )               → String   the hub ref of the MTP
//                                                    file to pull with a
//                                                    qwen4exp main file ("")

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/path.nu`
$ `stdlib/ext/json.nu`
$ `deps/gguf/src/gguf.nu`
$ `deps/hub/src/store.nu`
$ `store.nu`
$ `deps/hub/src/hf.nu`

// The better of several sidecars sorts first. A projector: the widest
// (BF16, F16, F32, the rest). An MTP block: Q8_0 (its drafts the main
// model's, the block small), then the wider ones, then the rest.
@ __sc_rank s prefix s nm → i {
    : b bf | >= ( nurl_str_find nm `BF16` ) 0 >= ( nurl_str_find nm `bf16` ) 0
    : b f16 | >= ( nurl_str_find nm `F16` ) 0 >= ( nurl_str_find nm `f16` ) 0
    : b f32 | >= ( nurl_str_find nm `F32` ) 0 >= ( nurl_str_find nm `f32` ) 0
    ? != 0 ( nurl_str_starts prefix `mtp` ) {
        ? | >= ( nurl_str_find nm `Q8_0` ) 0 >= ( nurl_str_find nm `q8_0` ) 0 { ^ 0 } {}
        ? | | bf f16 f32 { ^ 1 } {}
        ^ 2
    } {}
    ? bf { ^ 0 } {}
    ? f16 { ^ 1 } {}
    ? f32 { ^ 2 } {}
    ^ 3
}

@ __sc_is s prefix s nm → b { ^ & != 0 ( nurl_str_starts nm prefix ) != 0 ( nurl_str_ends nm `.gguf` ) }

@ __sc_str Json j s key → String {
    ?? ( json_obj_get j key ) {
        T v → { ^ ( string_from ( json_str_data v ) ) }
        F → { ^ ( string_new ) }
    }
}

// The best `prefix`*.gguf for model `name` at `path` (disp: its file name).
@ nl_sidecar s name String path s prefix inout String disp → ?String {
    : ~ String best ( string_new )
    : ~ i rank 99
    : String dir ( path_dirname ( string_data path ) )
    ?? ( dir_list ( string_data dir ) ) {
        T names → {
            : ~ i k 0
            ~ < k ( vec_len [String] names ) {
                : s nm ( string_data ( vec_at [String] names k ) )
                ? ( __sc_is prefix nm ) {
                    : i r ( __sc_rank prefix nm )
                    ? < r rank { = rank r = best ( path_join ( string_data dir ) nm ) = disp ( string_from nm ) } {}
                } {}
                = k + k 1
            }
        }
        F _e → {}
    }
    ? > ( string_len best ) 0 { ^ @ ?String { T best } } {}
    : HubRef hr ( hub_ref_parse name )
    ? | . hr is_url == 0 ( string_len . hr repo ) { ^ @ ?String { F } } {}
    : String root ( hub_store_root )
    ?? ( dir_list ( string_data ( path_join ( string_data root ) `manifests` ) ) ) {
        T mans → {
            : ~ i k 0
            ~ < k ( vec_len [String] mans ) {
                ?? ( hub_manifest_read root ( string_data ( vec_at [String] mans k ) ) ) {
                    T j → {
                        : String src ( __sc_str j `source` )
                        : String rev ( __sc_str j `rev` )
                        ? & ( nurl_str_eq ( string_data src ) ( string_data . hr repo ) ) ( nurl_str_eq ( string_data rev ) ( string_data . hr rev ) ) {
                            ?? ( json_obj_get j `files` ) {
                                T fa → {
                                    ?? ( json_arr_get fa 0 ) {
                                        T fe → {
                                            : String fpb ( path_basename ( string_data ( __sc_str fe `path` ) ) )
                                            : String sha ( __sc_str fe `sha` )
                                            : s fpn ( string_data fpb )
                                            ? & ( __sc_is prefix fpn ) > ( string_len sha ) 0 {
                                                : String bp ( hub_blob_path root ( string_data sha ) )
                                                : i r ( __sc_rank prefix fpn )
                                                ? & < r rank ( file_exists ( string_data bp ) ) { = rank r = best bp = disp ( string_from fpn ) } {}
                                            } {}
                                        }
                                        F → {}
                                    }
                                }
                                F → {}
                            }
                        } {}
                    }
                    F → {}
                }
                = k + k 1
            }
        }
        F _e → {}
    }
    ? > ( string_len best ) 0 { ^ @ ?String { T best } } {}
    ^ @ ?String { F }
}

@ __sc_mtp0 → ( Locked String ) { ^ ( locked_new [String] ( string_new ) ) }

: ( Locked String ) g_nl_mtp ( __sc_mtp0 )

@ nl_set_mtp s choice → v { ( locked_set [String] g_nl_mtp ( string_from choice ) ) }

// The MTP file model `name` at `path` opens with ("" none): --mtp's file,
// else `cfgc` (the config's), none for `off`, else the one found with it.
// Only a qwen4exp model reads it (llm_set_mtp_file).
@ nl_mtp_for s name String path s cfgc inout String disp → String {
    : ~ String c ( locked_get [String] g_nl_mtp )
    ? == ( string_len c ) 0 { = c ( string_from cfgc ) } {}
    ? ( nurl_str_eq ( string_data c ) `off` ) { ^ ( string_new ) } {}
    ? > ( string_len c ) 0 {
        ? ( file_exists ( string_data c ) ) {
            = disp ( path_basename ( string_data c ) )
            ^ c
        } {}
        : String wm ( string_from `nurllama: the MTP file names no file: ` )
        ( string_push_str wm ( string_data c ) )
        ( nurl_eprintln ( string_data wm ) )
        ^ ( string_new )
    } {}
    // (one `nurllama pull` stored with a model of the local store: its
    // name, `.mtp` added)
    : String sn ( string_from name )
    ( string_push_str sn `.mtp` )
    ?? ( nl_resolve ( nl_store_root ) ( string_data sn ) ) {
        T f → {
            = disp sn
            ^ f
        }
        F → {}
    }
    ?? ( nl_sidecar name path `mtp-` disp ) {
        T f → { ^ f }
        F → { ^ ( string_new ) }
    }
}

// The MTP file to pull with the main file `path` fetched from hub ref `ref`
// (org/repo[@rev]/file.gguf): the best mtp-*.gguf of the same repository
// and revision, as a ref of its own — "" when the model is not qwen4exp
// (only it reads one), already has one, or its repository holds none.
@ nl_mtp_ref s ref String path → String {
    : HubRef hr ( hub_ref_parse ref )
    ? | | . hr is_url == 0 ( string_len . hr repo ) == 0 ( string_len . hr subpath ) { ^ ( string_new ) } {}
    : ~ b q4 F
    ?? ( gguf_open ( string_data path ) ) { T gg → { = q4 ( nurl_str_eq ( gguf_kv_str_or gg `general.architecture` `` ) `qwen4exp` ) } F _ → {} }
    ? q4 {} { ^ ( string_new ) }
    : ~ String have ( string_new )
    ?? ( nl_sidecar ref path `mtp-` have ) { T _f → { ^ ( string_new ) } F → {} }
    ?? ( hub_hf_tree hr ) {
        T files → {
            : ~ String best ( string_new )
            : ~ i rank 99
            : ~ i k 0
            ~ < k ( vec_len [HubFile] files ) {
                : String fp ( string_clone . ( vec_at [HubFile] files k ) path )
                : String fb ( path_basename ( string_data fp ) )
                ? ( __sc_is `mtp-` ( string_data fb ) ) {
                    : i r ( __sc_rank `mtp-` ( string_data fb ) )
                    ? < r rank { = rank r = best fp } {}
                } {}
                = k + k 1
            }
            ? == ( string_len best ) 0 { ^ ( string_new ) } {}
            : String out ( string_clone . hr repo )
            ( string_push_char out 64 )
            ( string_push_str out ( string_data . hr rev ) )
            ( string_push_char out 47 )
            ( string_push_str out ( string_data best ) )
            ^ out
        }
        F _e → { ^ ( string_new ) }
    }
}
