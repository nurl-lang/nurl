// packages/nurllama/src/sidecar.nu — the files a model file comes with.
//
// A converter writes some of a model apart from it: the vision projector
// (mmproj-*.gguf) and the multi-token-prediction block of qwen4exp and nemochonk
// (mtp-<name>-<quant>.gguf, the main file being converted --no-mtp).
// They are found beside the model file or, for a model in hub's cache, in
// the same repository and revision cached there; an MTP file is one that
// fits the model (model.nu: llm_mtp_misfit), the best of those taken. One
// `nurllama pull` fetched with a model is recorded in the model's manifest
// (store.nu: nl_store_set_mtp), a blob, not a model of its own.
//
//   ( nl_sidecar name path prefix disp )  → ?String  the best such file
//   ( nl_mtp_for name path cfgc disp asked ) → String  the MTP file the model
//                                                    opens with ("" none);
//                                                    asked: it was named
//   ( nl_set_mtp choice )                 --mtp / the config's `mtp`: ""
//                                         finds one, `off` takes none, else
//                                         the file to use
//   ( nl_mtp_ref ref path )               → String   the hub ref of the MTP
//                                                    file to pull with a
//                                                    main file ("")
//   ( nl_mtp_ref_sha ref path sha )       → String   and its sha256 (sha)
//   ( nl_mmproj_ref ref path )            → String   the hub ref of the vision
//                                                    projector to fetch with a
//                                                    model ("" none / at hand)
//   ( nl_sidecar_hex f )                  → String   a hub-cached sidecar's
//                                                    digest ("" not one)

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/path.nu`
$ `stdlib/ext/json.nu`
$ `stdlib/core/slice.nu`
$ `deps/gguf/src/gguf.nu`
$ `deps/hub/src/store.nu`
$ `store.nu`
$ `deps/hub/src/hf.nu`
$ `model.nu`

// The better of several sidecars sorts first. A projector: the widest
// (BF16, F16, F32, the rest). An MTP block: Q8_0 (its drafts the main
// model's, the block small), then the wider ones, then the rest.
@ __sc_rank s prefix s nm → i {
    : b bf | >= ( nurl_str_find nm `BF16` ) 0 >= ( nurl_str_find nm `bf16` ) 0
    : b f16 | >= ( nurl_str_find nm `F16` ) 0 >= ( nurl_str_find nm `f16` ) 0
    : b f32 | >= ( nurl_str_find nm `F32` ) 0 >= ( nurl_str_find nm `f32` ) 0
    ? | != 0 ( nurl_str_starts prefix `mtp` ) != 0 ( nurl_str_starts prefix `dflash` ) {
        ? | >= ( nurl_str_find nm `Q8_0` ) 0 >= ( nurl_str_find nm `q8_0` ) 0 { ^ 0 } {}
        ? | | bf f16 f32 { ^ 1 } {}
        ^ 2
    } {}
    ? bf { ^ 0 } {}
    ? f16 { ^ 1 } {}
    ? f32 { ^ 2 } {}
    ^ 3
}

// The model file a search is for, opened when a candidate is held against
// it: st 0 not yet, 1 open, 2 it does not open.
: ScModel { i st Gguf gg }

@ __sc_model0 → ScModel { ^ @ ScModel { 0 ( gguf_empty ) } }

// The model at `path` open in `mg`; F when it does not open.
@ __sc_open String path inout ScModel mg → b {
    ? == . mg st 0 {
        ?? ( gguf_open ( string_data path ) ) { T g → { = mg @ ScModel { 1 g } } F _ → { = . mg st 2 } }
    } {}
    ^ == . mg st 1
}

// Whether the candidate file `cand` fits the model at `path`: an MTP block
// must be the model's own (when the model's file can be read); the experts'
// layout is the loader's to check (llm_mtp_misfit's stacked).
@ __sc_fits s prefix String path inout ScModel mg s cand → b {
    ? != 0 ( nurl_str_starts prefix `mmproj` ) { ^ T } {}
    ? ( __sc_open path mg ) {} { ^ T }
    ?? ( gguf_open cand ) {
        T g2 → { ^ == 0 ( string_len ( llm_mtp_misfit . mg gg g2 F ) ) }
        F _ → { ^ F }
    }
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
    : ~ ScModel mg ( __sc_model0 )
    ^ ( __sc_find name path prefix mg disp )
}

// … with the model's file in `mg`, opened by now or when a candidate is
// held against it.
@ __sc_find s name String path s prefix inout ScModel mg inout String disp → ?String {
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
                    : String cp ( path_join ( string_data dir ) nm )
                    ? & < r rank ( __sc_fits prefix path mg ( string_data cp ) ) { = rank r = best cp = disp ( string_from nm ) } {}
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
                                    // (every file the manifest holds: one of
                                    // a repository's may be the sidecar)
                                    : ~ i fi 0
                                    : ~ b more T
                                    ~ more {
                                        ?? ( json_arr_get fa fi ) {
                                            T fe → {
                                                : String fpb ( path_basename ( string_data ( __sc_str fe `path` ) ) )
                                                : String sha ( __sc_str fe `sha` )
                                                : s fpn ( string_data fpb )
                                                ? & ( __sc_is prefix fpn ) > ( string_len sha ) 0 {
                                                    : String bp ( hub_blob_path root ( string_data sha ) )
                                                    : i r ( __sc_rank prefix fpn )
                                                    ? & & < r rank ( file_exists ( string_data bp ) ) ( __sc_fits prefix path mg ( string_data bp ) ) { = rank r = best bp = disp ( string_from fpn ) } {}
                                                } {}
                                            }
                                            F → { = more F }
                                        }
                                        = fi + fi 1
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

// The MTP file model `name` at `path` opens with (`off`: none, as when the
// one named does not exist): --mtp's file, else `cfgc` (the config's), else "" for a model with its block
// inside, else the one found with it ("" none). Only an architecture whose
// block is apart (llm_mtp_apart) reads it (llm_set_mtp_file).
@ nl_mtp_for s name String path s cfgc inout String disp inout b asked → String {
    : ~ String c ( locked_get [String] g_nl_mtp )
    ? == ( string_len c ) 0 { = c ( string_from cfgc ) } {}
    = asked > ( string_len c ) 0
    ? ( nurl_str_eq ( string_data c ) `off` ) { ^ c } {}
    ? > ( string_len c ) 0 {
        ? ( file_exists ( string_data c ) ) {
            = disp ( path_basename ( string_data c ) )
            ^ c
        } {}
        : String wm ( string_from `nurllama: the MTP file names no file: ` )
        ( string_push_str wm ( string_data c ) )
        ( nurl_eprintln ( string_data wm ) )
        // (no other block in its place)
        ^ ( string_from `off` )
    } {}
    : ~ ScModel mg ( __sc_model0 )
    ? & ( __sc_open path mg ) ( llm_mtp_inside . mg gg ) { ^ ( string_new ) } {}
    // (the one `nurllama pull` fetched with a model of the local store:
    // its manifest's `mtp`, a blob of the store or of hub's cache)
    : String root ( nl_store_root )
    : String mh ( nl_store_mtp_hex root name )
    ? == ( string_len mh ) 64 {
        : String sb ( nl_blob_path root ( string_data mh ) )
        : String hb ( hub_blob_path ( hub_store_root ) ( string_data mh ) )
        : String pd ( string_from name )
        ( string_push_str pd ` (pulled with it)` )
        ? ( file_exists ( string_data sb ) ) { = disp pd ^ sb } {}
        ? ( file_exists ( string_data hb ) ) { = disp pd ^ hb } {}
    } {}
    ?? ( __sc_find name path `mtp-` mg disp ) { T f → { ^ f } F → {} }
    // (a DFlash draft model of its repository)
    ?? ( __sc_find name path `dflash-` mg disp ) {
        T f → { ^ f }
        F → { ^ ( string_new ) }
    }
}

// The MTP file to pull with the main file `path` fetched from hub ref `ref`
// (org/repo[@rev]/file.gguf): the best mtp-*.gguf of the same repository
// and revision, as a ref of its own — "" when the model has none apart
// (llm_mtp_apart), already has one, inside or beside it, or its
// repository holds none.
@ nl_mtp_ref s ref String path → String {
    : ~ String sha ( string_new )
    ^ ( nl_mtp_ref_sha ref path sha )
}

// nl_mtp_ref, and the file's published sha256 in `sha` ("" unknown): a
// download of it is checked against it.
@ nl_mtp_ref_sha s ref String path inout String sha → String {
    : HubRef hr ( hub_ref_parse ref )
    ? | | . hr is_url == 0 ( string_len . hr repo ) == 0 ( string_len . hr subpath ) { ^ ( string_new ) } {}
    : ~ ScModel mg ( __sc_model0 )
    : b apart & & ( __sc_open path mg ) ( llm_mtp_apart ( gguf_kv_str_or . mg gg `general.architecture` `` ) ) ! ( llm_mtp_inside . mg gg )
    ? apart {} { ^ ( string_new ) }
    : ~ String have ( string_new )
    ?? ( __sc_find ref path `mtp-` mg have ) { T _f → { ^ ( string_new ) } F → {} }
    ?? ( hub_hf_tree hr ) {
        T files → {
            // (a repository holding several models' blocks: the one named
            // for the main file — mtp-<its name less the quant>- — first;
            // the loader checks the block it gets)
            : String want ( __sc_mtp_stem ( string_data ( path_basename ( string_data . hr subpath ) ) ) )
            : ~ String best ( string_new )
            : ~ i rank 99
            : ~ i k 0
            ~ < k ( vec_len [HubFile] files ) {
                : String fp ( string_clone . ( vec_at [HubFile] files k ) path )
                : String fb ( path_basename ( string_data fp ) )
                ? ( __sc_is `mtp-` ( string_data fb ) ) {
                    : i r + ( __sc_rank `mtp-` ( string_data fb ) ) ? | == 0 ( string_len want ) != 0 ( nurl_str_starts ( string_data fb ) ( string_data want ) ) 0 10
                    ? < r rank { = rank r = best fp = sha ( string_clone . ( vec_at [HubFile] files k ) sha ) } {}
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

// The hub ref of the vision projector to fetch with the model fetched from
// `ref` (its sha256 in `sha`, "" unknown) — "" when one is at hand already
// (nl_sidecar) or the repository has none: an mmproj*.gguf of the same
// repository and revision, in the model's own folder first, then in the
// folders above it (a repository of several quantisations keeps one
// projector for all of them at its root), the widest of them first.
@ nl_mmproj_ref_sha s ref String path inout String sha → String {
    : HubRef hr ( hub_ref_parse ref )
    ? | | . hr is_url == 0 ( string_len . hr repo ) == 0 ( string_len . hr subpath ) { ^ ( string_new ) } {}
    : ~ String have ( string_new )
    ?? ( nl_sidecar ref path `mmproj` have ) { T _f → { ^ ( string_new ) } F → {} }
    : String mdir ( __sc_dir ( string_data . hr subpath ) )
    ?? ( hub_hf_tree hr ) {
        T files → {
            : ~ String best ( string_new )
            : ~ i rank 99
            : ~ i k 0
            ~ < k ( vec_len [HubFile] files ) {
                : String fp ( string_clone . ( vec_at [HubFile] files k ) path )
                : String fb ( path_basename ( string_data fp ) )
                ? ( __sc_is `mmproj` ( string_data fb ) ) {
                    : String fd ( __sc_dir ( string_data fp ) )
                    // (its own folder; else one above it; never a sibling's)
                    : i far ? ( nurl_str_eq ( string_data fd ) ( string_data mdir ) ) 0 ? ( __sc_above ( string_data fd ) ( string_data mdir ) ) 10 -1
                    ? >= far 0 {
                        : i r + ( __sc_rank `mmproj` ( string_data fb ) ) far
                        ? < r rank { = rank r = best fp = sha ( string_clone . ( vec_at [HubFile] files k ) sha ) } {}
                    } {}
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

@ nl_mmproj_ref s ref String path → String {
    : ~ String sha ( string_new )
    ^ ( nl_mmproj_ref_sha ref path sha )
}

// A repository path's folder ("" at its root).
@ __sc_dir s p → String {
    : String d ( path_dirname p )
    ? | ( nurl_str_eq ( string_data d ) `.` ) ( nurl_str_eq ( string_data d ) `/` ) { ^ ( string_new ) } {}
    ^ d
}

// Whether folder `a` holds folder `b` (the root holds every one).
@ __sc_above s a s b → b {
    ? == 0 ( nurl_str_len a ) { ^ T } {}
    : String pre ( string_from a )
    ( string_push_char pre 47 )
    ^ != 0 ( nurl_str_starts b ( string_data pre ) )
}

// `mtp-<stem>-` for main file `fb` (<stem>-<quant>.gguf); "" for a name
// with no quant part.
@ __sc_mtp_stem s fb → String {
    : ( Slice u ) bv ( slice_of_str fb )
    : ~ i cut -1
    : ~ i k 0
    ~ < k ( nurl_str_len fb ) {
        ? == ( slice_byte bv k ) 45 { = cut k } {}
        = k + k 1
    }
    ? <= cut 0 { ^ ( string_new ) } {}
    : String out ( string_from `mtp-` )
    : String st ( string_substr ( string_from fb ) 0 cut )
    ( string_push_str out ( string_data st ) )
    ( string_push_char out 45 )
    ^ out
}

// The digest of sidecar file `f` when it is a blob of hub's cache
// (blobs/sha256-<hex>), "" otherwise.
@ nl_sidecar_hex s f → String {
    : String b ( path_basename f )
    ? & != 0 ( nurl_str_starts ( string_data b ) `sha256-` ) == ( string_len b ) 71 { ^ ( string_substr b 7 64 ) } {}
    ^ ( string_new )
}
