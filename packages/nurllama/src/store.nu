// packages/nurllama/src/store.nu — the local model store (~/.nurllama).
//
// Content-addressed, cas-shaped, but streaming end to end — a blob is
// never fully resident:
//
//   <root>/blobs/sha256-<64hex>     the model files, named by content
//   <root>/manifests/<name>         one small JSON per model name
//
// A manifest records { name, url, digest, size } — the name is the
// user-facing handle (`nurllama run <name>`), the digest is the proof —
// and, for a model pulled with one, `mtp`: the digest of the MTP file it
// drafts with, a blob of the store (or of hub's cache) that is no model of
// its own. Two names may point at the same blob (dedup by content); `rm`
// only deletes a blob once no manifest references it, as its digest or
// its `mtp`. `verify` re-hashes
// the blob through the incremental sha256 and refuses drift.
//
//   ( nl_store_root )                 → String   $NURLLAMA_HOME | ~/.nurllama
//   ( nl_resolve root nameOrPath )    → ?String  path to a model file
//   ( nl_store_add root name url hex size ) → !v String
//   ( nl_store_list root )            → v        prints the table
//   ( nl_store_rm root name )         → !v String  (its MTP file too)
//   ( nl_store_set_mtp root name hex ) → !v String  record a model's MTP file
//   ( nl_store_mtp_hex root name )    → String   its digest ("" none)
//   ( nl_is_sidecar_file path )       → b        an mmproj-/mtp-*.gguf: a
//                                                 model's companion, no model
//   ( nl_store_verify root name )     → !v String
//   ( nl_blob_path root hex ) ( nl_manifest_path root name )
//   ( nl_hash_file path )             → !String String  streaming sha256 hex

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/path.nu`
$ `stdlib/std/hash_sha256.nu`
$ `stdlib/std/progress.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/ext/json.nu`
$ `stdlib/core/slice.nu`

@ nl_store_root → String {
    : ?String ov ( env_get `NURLLAMA_HOME` )
    ?? ov {
        T v → { ^ v }
        F → {}
    }
    : String home ( env_var_or `HOME` `.` )
    : String r ( path_join ( string_data home ) `.nurllama` )
    ^ r
}

// Manifest names live on the filesystem: keep [A-Za-z0-9._-], map the
// rest (slashes of repo-style names included) to '_'.
@ __nl_safe_name s name → String {
    : ( Slice u ) name_v ( slice_of_str name )
    : String out ( string_new )
    : i n ( nurl_str_len name )
    : ~ i k 0
    ~ < k n {
        : i c ( slice_byte name_v k )
        : b okc | | | & >= c 48 <= c 57 & >= c 65 <= c 90 & >= c 97 <= c 122 | | == c 46 == c 95 == c 45
        ( string_push_char out ? okc c 95 )
        = k + k 1
    }
    ^ out
}

@ nl_blob_path String root s hex → String {
    : String bdir ( path_join ( string_data root ) `blobs` )
    : String nm ( string_from `sha256-` )
    ( string_push_str nm hex )
    : String p ( path_join ( string_data bdir ) ( string_data nm ) )
    ^ p
}

@ nl_manifest_path String root s name → String {
    : String mdir ( path_join ( string_data root ) `manifests` )
    : String sn ( __nl_safe_name name )
    : String p ( path_join ( string_data mdir ) ( string_data sn ) )
    ^ p
}

@ nl_store_init String root → !v String {
    : String b ( path_join ( string_data root ) `blobs` )
    : String m ( path_join ( string_data root ) `manifests` )
    : !v IoErr r1 ( dir_create_all ( string_data b ) )
    : !v IoErr r2 ( dir_create_all ( string_data m ) )
    : ~ b ok T
    ?? r1 { T _ → {} F _ → { = ok F } }
    ?? r2 { T _ → {} F _ → { = ok F } }
    ? ok { ^ @ !v String { T 0 } } {}
    : String msg ( string_from `nurllama: cannot create the store at ` )
    ( string_push_str msg ( string_data root ) )
    ^ @ !v String { F msg }
}

// Streaming sha256 of a file — constant memory whatever the size.
@ nl_hash_file s path → !String String {
    : !File IoErr fr ( file_open path )
    ?? fr {
        T f → {
            : Sha256 h ( sha256_init )
            : ~ b more T
            ~ more {
                : !( Vec u ) IoErr cr ( file_read_chunk f 1048576 )
                ?? cr {
                    T piece → {
                        ? == ( vec_len [u] piece ) 0 { = more F } {
                            ( sha256_update h piece )
                        }
                    }
                    F _ → { = more F }
                }
            }
            ( file_close f )
            : ( Vec u ) dg ( sha256_final h )
            : String hex ( bytes_to_hex dg )
            ^ @ !String String { T hex }
        }
        F _ → {
            : String msg ( string_from `nurllama: cannot open ` )
            ( string_push_str msg path )
            ^ @ !String String { F msg }
        }
    }
}

@ nl_store_add String root s name s url s hex i size → !v String {
    // (the same file pulled again keeps the MTP file recorded with it;
    // another file under the name does not)
    : String mp0 ( nl_manifest_path root name )
    : b same ( nurl_str_eq ( string_data ( __nl_manifest_hex ( string_data mp0 ) ) ) hex )
    : String mtp0 ? same ( __nl_manifest_key_hex ( string_data mp0 ) `mtp` ) ( string_new )
    : ( Vec String ) parts0 ? same ( __nl_manifest_parts ( string_data mp0 ) ) ( vec_new [String] )
    : Json j ( json_obj_new )
    : b _s1 ( json_obj_set j `name` ( json_str_lit name ) )
    : b _s2 ( json_obj_set j `url` ( json_str_lit url ) )
    : String dg ( string_from `sha256:` )
    ( string_push_str dg hex )
    : b _s3 ( json_obj_set j `digest` ( json_str_lit ( string_data dg ) ) )
    : b _s4 ( json_obj_set j `size` ( json_int size ) )
    : b _s5 ( json_obj_set j `format` ( json_str_lit `gguf` ) )
    ? == ( string_len mtp0 ) 64 {
        : String md ( string_from `sha256:` )
        ( string_push_str md ( string_data mtp0 ) )
        : b _s6 ( json_obj_set j `mtp` ( json_str_lit ( string_data md ) ) )
    } {}
    ? > ( vec_len [String] parts0 ) 0 { : b _s7 ( json_obj_set j `parts` ( __nl_parts_json parts0 ) ) } {}
    : String txt ( json_stringify j )
    : String mp ( nl_manifest_path root name )
    : !v IoErr wr ( write_file ( string_data mp ) ( string_data txt ) )
    ?? wr {
        T _ → { ^ @ !v String { T 0 } }
        F _ → { ^ @ !v String { F ( string_from `nurllama: cannot write the manifest` ) } }
    }
}

// Manifest digest field → bare hex ("" when missing/malformed).
@ __nl_manifest_hex s mpath → String { ^ ( __nl_manifest_key_hex mpath `digest` ) }

// A manifest's `sha256:<hex>` field `key` → bare hex ("" none/malformed).
@ __nl_manifest_key_hex s mpath s key → String {
    : !String IoErr rr ( read_file mpath )
    ?? rr {
        T txt → {
            : ~ String hex ( string_new )
            : !Json JsonError pj ( json_parse ( string_data txt ) )
            ?? pj {
                T j → {
                    // json_obj_get returns a BORROW — never freed here
                    ?? ( json_obj_get j key ) {
                        T dj → {
                            : s d ( json_str_data dj )
                            : ( Slice u ) d_v ( slice_of_str d )
                            ? & != ( nurl_str_starts d `sha256:` ) 0 == ( nurl_str_len d ) 71 {
                                : ~ i k 7
                                ~ < k 71 {
                                    ( string_push_char hex ( slice_byte d_v k ) )
                                    = k + k 1
                                }
                            } {}
                        }
                        F → {}
                    }
                }
                F _ → {}
            }
            ^ hex
        }
        F _ → { ^ ( string_new ) }
    }
}

// A split model's other files (`parts`: their `sha256:<hex>` digests, in
// order), bare hex; none for a model in one file.
@ __nl_manifest_parts s mpath → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    ?? ( read_file mpath ) {
        T txt → {
            ?? ( json_parse ( string_data txt ) ) {
                T j → {
                    ?? ( json_obj_get j `parts` ) {
                        T pa → {
                            : ~ i k 0
                            : ~ b more T
                            ~ more {
                                ?? ( json_arr_get pa k ) {
                                    T pe → {
                                        : s d ( json_str_data pe )
                                        ? & != ( nurl_str_starts d `sha256:` ) 0 == ( nurl_str_len d ) 71 {
                                            ( vec_push [String] out ( string_substr ( string_from d ) 7 64 ) )
                                        } {}
                                    }
                                    F → { = more F }
                                }
                                = k + k 1
                            }
                        }
                        F → {}
                    }
                }
                F _ → {}
            }
        }
        F _ → {}
    }
    ^ out
}

@ __nl_parts_json ( Vec String ) hexes → Json {
    : Json a ( json_arr_new )
    : ~ i k 0
    ~ < k ( vec_len [String] hexes ) {
        : ~ String d ( string_from `sha256:` )
        ( string_push_str d ( string_data ( vec_at [String] hexes k ) ) )
        : b _p ( json_arr_push a ( json_str_lit ( string_data d ) ) )
        = k + k 1
    }
    ^ a
}

// The other files of the split model `name` (their hex, in order).
@ nl_store_parts_hex String root s name → ( Vec String ) {
    : String mp ( nl_manifest_path root name )
    ^ ( __nl_manifest_parts ( string_data mp ) )
}

// Record `hexes` as the other files of the split model `name`.
@ nl_store_set_parts String root s name ( Vec String ) hexes → !v String {
    : String mp ( nl_manifest_path root name )
    ?? ( read_file ( string_data mp ) ) {
        T txt → {
            ?? ( json_parse ( string_data txt ) ) {
                T j → {
                    : b _s ( json_obj_set j `parts` ( __nl_parts_json hexes ) )
                    : String out ( json_stringify j )
                    ?? ( write_file ( string_data mp ) ( string_data out ) ) {
                        T _ → { ^ @ !v String { T 0 } }
                        F _ → { ^ @ !v String { F ( string_from `nurllama: cannot write the manifest` ) } }
                    }
                }
                F _ → { ^ @ !v String { F ( string_from `nurllama: a malformed manifest` ) } }
            }
        }
        F _ → { ^ @ !v String { F ( string_from `nurllama: no such model in the store` ) } }
    }
}

// The parts' digests the store's manifest of blob `hex` records (none: no
// manifest names it with parts).
@ nl_store_parts_hex_of_blob String root s hex → ( Vec String ) {
    : String mdir ( path_join ( string_data root ) `manifests` )
    ?? ( dir_list ( string_data mdir ) ) {
        T names → {
            : ~ i k 0
            ~ < k ( vec_len [String] names ) {
                : String mp ( path_join ( string_data mdir ) ( string_data ( vec_at [String] names k ) ) )
                ? ( nurl_str_eq ( string_data ( __nl_manifest_hex ( string_data mp ) ) ) hex ) {
                    : ( Vec String ) ph ( __nl_manifest_parts ( string_data mp ) )
                    ? > ( vec_len [String] ph ) 0 { ^ ph } {}
                } {}
                = k + k 1
            }
        }
        F _ → {}
    }
    ^ ( vec_new [String] )
}

// The parts of the store model whose own blob is `hex` (a split model's
// first file): their blob paths, in order — none when no manifest names
// it with parts, or one of them is missing.
@ nl_store_parts_of_blob String root s hex → ( Vec String ) {
    : String mdir ( path_join ( string_data root ) `manifests` )
    ?? ( dir_list ( string_data mdir ) ) {
        T names → {
            : ~ i k 0
            ~ < k ( vec_len [String] names ) {
                : String mp ( path_join ( string_data mdir ) ( string_data ( vec_at [String] names k ) ) )
                ? ( nurl_str_eq ( string_data ( __nl_manifest_hex ( string_data mp ) ) ) hex ) {
                    : ( Vec String ) ph ( __nl_manifest_parts ( string_data mp ) )
                    : ( Vec String ) paths ( vec_new [String] )
                    : ~ b all > ( vec_len [String] ph ) 0
                    : ~ i j 0
                    ~ & all < j ( vec_len [String] ph ) {
                        : String bp ( nl_blob_path root ( string_data ( vec_at [String] ph j ) ) )
                        ? ( file_exists ( string_data bp ) ) { ( vec_push [String] paths bp ) } { = all F }
                        = j + j 1
                    }
                    ? all { ^ paths } {}
                } {}
                = k + k 1
            }
        }
        F _ → {}
    }
    ^ ( vec_new [String] )
}

// Resolve a model argument: an existing file path wins; otherwise the
// store's manifest name → blob path. None = unknown.
@ nl_resolve String root s arg → ?String {
    ? ( file_exists arg ) { ^ @ ?String { T ( string_from arg ) } } {}
    : String mp ( nl_manifest_path root arg )
    : String hex ( __nl_manifest_hex ( string_data mp ) )
    ? == ( string_len hex ) 64 {} {
        ^ @ ?String { F }
    }
    : String bp ( nl_blob_path root ( string_data hex ) )
    ? ( file_exists ( string_data bp ) ) { ^ @ ?String { T bp } } {}
    ^ @ ?String { F }
}

@ nl_store_list String root → v {
    : String mdir ( path_join ( string_data root ) `manifests` )
    : !( Vec String ) IoErr lr ( dir_list ( string_data mdir ) )
    ?? lr {
        T names → {
            : ~ i k 0
            ~ < k ( vec_len [String] names ) {
                ?? ( vec_get [String] names k ) {
                    T nm → {
                        : String mp ( path_join ( string_data mdir ) ( string_data nm ) )
                        : String hex ( __nl_manifest_hex ( string_data mp ) )
                        : ~ i bsz -1
                        ? == ( string_len hex ) 64 {
                            : String bp ( nl_blob_path root ( string_data hex ) )
                            ?? ( file_size ( string_data bp ) ) {
                                T sz → { = bsz sz }
                                F _ → {}
                            }
                        } {}
                        : String ln ( string_from ( string_data nm ) )
                        : ~ i pad - 32 ( string_len ln )
                        ~ > pad 0 {
                            ( string_push_char ln 32 )
                            = pad - pad 1
                        }
                        ? >= bsz 0 {
                            : String hs ( progress_human bsz )
                            ( string_push_str ln ( string_data hs ) )
                            ( string_push_str ln `  sha256:` )
                            : String short ( string_substr hex 0 12 )
                            ( string_push_str ln ( string_data short ) )
                        } {
                            ( string_push_str ln `MISSING BLOB` )
                        }
                        ( nurl_print ( string_data ln ) )
                        ( nurl_print `\n` )
                    }
                    F → {}
                }
                = k + k 1
            }
        }
        F _ → {}
    }
}

// True when any OTHER manifest still references blob `hex` (as its model
// or its MTP file).
@ __nl_blob_shared String root s hex s except_name → b {
    : String mdir ( path_join ( string_data root ) `manifests` )
    : String keep ( __nl_safe_name except_name )
    : ~ b shared F
    : !( Vec String ) IoErr lr ( dir_list ( string_data mdir ) )
    ?? lr {
        T names → {
            : ~ i k 0
            ~ < k ( vec_len [String] names ) {
                ?? ( vec_get [String] names k ) {
                    T nm → {
                        ? ( string_eq nm keep ) {} {
                            : String mp ( path_join ( string_data mdir ) ( string_data nm ) )
                            : String ohex ( __nl_manifest_hex ( string_data mp ) )
                            ? ( nurl_str_eq ( string_data ohex ) hex ) { = shared T } {}
                            : String omtp ( __nl_manifest_key_hex ( string_data mp ) `mtp` )
                            ? ( nurl_str_eq ( string_data omtp ) hex ) { = shared T } {}
                            : ( Vec String ) ops ( __nl_manifest_parts ( string_data mp ) )
                            : ~ i q 0
                            ~ < q ( vec_len [String] ops ) {
                                ? ( nurl_str_eq ( string_data ( vec_at [String] ops q ) ) hex ) { = shared T } {}
                                = q + q 1
                            }
                        }
                    }
                    F → {}
                }
                = k + k 1
            }
        }
        F _ → {}
    }
    ^ shared
}

@ nl_store_rm String root s name → !v String {
    : String mp ( nl_manifest_path root name )
    ? ( file_exists ( string_data mp ) ) {} {
        ^ @ !v String { F ( string_from `nurllama: no such model in the store` ) }
    }
    : String hex ( __nl_manifest_hex ( string_data mp ) )
    : String mhex ( __nl_manifest_key_hex ( string_data mp ) `mtp` )
    : ( Vec String ) phex ( __nl_manifest_parts ( string_data mp ) )
    : !v IoErr dr ( file_delete ( string_data mp ) )
    ?? dr {
        T _ → {}
        F _ → {
            ^ @ !v String { F ( string_from `nurllama: cannot remove the manifest` ) }
        }
    }
    // drop the blob only when no other name still points at it
    ? == ( string_len hex ) 64 {
        ? ( __nl_blob_shared root ( string_data hex ) name ) {} {
            : String bp ( nl_blob_path root ( string_data hex ) )
            ( file_delete ( string_data bp ) )
        }
    } {}
    // (its MTP file, when the store holds it: one in hub's cache is hub's)
    ? & == ( string_len mhex ) 64 ! ( string_eq mhex hex ) {
        : String mbp ( nl_blob_path root ( string_data mhex ) )
        ? & ( file_exists ( string_data mbp ) ) ! ( __nl_blob_shared root ( string_data mhex ) name ) { ( file_delete ( string_data mbp ) ) } {}
    } {}
    // (a split model's other files, as its own)
    : ~ i pk 0
    ~ < pk ( vec_len [String] phex ) {
        : s ph ( string_data ( vec_at [String] phex pk ) )
        ? ( __nl_blob_shared root ph name ) {} { ( file_delete ( string_data ( nl_blob_path root ph ) ) ) }
        = pk + pk 1
    }
    ^ @ !v String { T 0 }
}

// Record `hex` as the MTP file model `name` drafts with.
@ nl_store_set_mtp String root s name s hex → !v String {
    : String mp ( nl_manifest_path root name )
    ?? ( read_file ( string_data mp ) ) {
        T txt → {
            ?? ( json_parse ( string_data txt ) ) {
                T j → {
                    : String dg ( string_from `sha256:` )
                    ( string_push_str dg hex )
                    : b _s ( json_obj_set j `mtp` ( json_str_lit ( string_data dg ) ) )
                    : String out ( json_stringify j )
                    ?? ( write_file ( string_data mp ) ( string_data out ) ) {
                        T _ → { ^ @ !v String { T 0 } }
                        F _ → { ^ @ !v String { F ( string_from `nurllama: cannot write the manifest` ) } }
                    }
                }
                F _ → { ^ @ !v String { F ( string_from `nurllama: a malformed manifest` ) } }
            }
        }
        F _ → { ^ @ !v String { F ( string_from `nurllama: no such model in the store` ) } }
    }
}

// The digest of the MTP file model `name` was pulled with ("" none).
@ nl_store_mtp_hex String root s name → String {
    : String mp ( nl_manifest_path root name )
    ^ ( __nl_manifest_key_hex ( string_data mp ) `mtp` )
}

// Re-hash the blob and compare with the manifest digest — the store's
// integrity loop (mirrors cas_get's refuse-on-mismatch, streaming).
@ nl_store_verify String root s name → !v String {
    : String mp ( nl_manifest_path root name )
    : String hex ( __nl_manifest_hex ( string_data mp ) )
    ? == ( string_len hex ) 64 {} {
        ^ @ !v String { F ( string_from `nurllama: no such model (or a malformed manifest)` ) }
    }
    // (a split model's other files too)
    : ~ ( Vec String ) all ( vec_new [String] )
    ( vec_push [String] all ( string_clone hex ) )
    : ( Vec String ) ph ( __nl_manifest_parts ( string_data mp ) )
    : ~ i k 0
    ~ < k ( vec_len [String] ph ) { ( vec_push [String] all ( string_clone ( vec_at [String] ph k ) ) ) = k + k 1 }
    = k 0
    ~ < k ( vec_len [String] all ) {
        : s want ( string_data ( vec_at [String] all k ) )
        : String bp ( nl_blob_path root want )
        ?? ( nl_hash_file ( string_data bp ) ) {
            T got → {
                ? ( nurl_str_eq ( string_data got ) want ) {} {
                    ^ @ !v String { F ( string_from `nurllama: INTEGRITY FAILURE — blob does not hash to its manifest digest` ) }
                }
            }
            F e → { ^ @ !v String { F e } }
        }
        = k + k 1
    }
    ^ @ !v String { T 0 }
}

// A converter's companion file (mmproj-*.gguf, mtp-*.gguf): it goes with a
// model and loads as none, so no model menu offers it.
@ nl_is_sidecar_file s path → b {
    : String b ( path_basename path )
    : s bn ( string_data b )
    ? == 0 ( nurl_str_ends bn `.gguf` ) { ^ F } {}
    ^ | != 0 ( nurl_str_starts bn `mtp-` ) != 0 ( nurl_str_starts bn `mmproj-` )
}
