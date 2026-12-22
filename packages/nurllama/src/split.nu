// packages/nurllama/src/split.nu — a model split into several files.
//
// llama.cpp's gguf-split writes a large model as NAME-00001-of-0000N.gguf,
// NAME-00002-of-0000N.gguf, …: the first holds the metadata and its share
// of the tensors, the others their share. gguf_open joins the files when
// they lie beside the first under those names; a model in hub's cache is a
// content-addressed blob each, so there the other files are found through
// the manifests: the one that names the first file's digest gives its
// repository, revision and path, and the others' paths in the same
// repository and revision give theirs.
//
//   ( nl_gguf_open path )     → !Gguf String   the model, all its files
//   ( nl_split_refs ref )     → ( Vec String ) the other files' refs of a
//                                              split model's first file's
//                                              ref (none for one file)

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/path.nu`
$ `stdlib/ext/json.nu`
$ `deps/gguf/src/gguf.nu`
$ `deps/hub/src/store.nu`
$ `deps/hub/src/hf.nu`
$ `deps/hub/src/hub.nu`
$ `store.nu`

// The split count a ref's file name gives (…-00001-of-0000N.gguf → N), 1
// when it is not the first file of a split model.
@ __sp_count_of s name → i {
    : i ln ( nurl_str_len name )
    // "-00001-of-" + 5 digits + ".gguf" = 20 bytes
    ? < ln 20 { ^ 1 } {}
    : String nm ( string_from name )
    : String tail ( string_substr nm - ln 20 20 )
    ? == 0 ( nurl_str_starts ( string_data tail ) `-00001-of-` ) { ^ 1 } {}
    ? == 0 ( nurl_str_ends ( string_data tail ) `.gguf` ) { ^ 1 } {}
    : ~ i n 0
    : ~ i k 10
    ~ < k 15 {
        : i c ( string_get tail k )
        ? | < c 48 > c 57 { ^ 1 } {}
        = n + * n 10 - c 48
        = k + k 1
    }
    ^ ? < n 2 1 n
}

@ __sp_push5 inout String o i v → v {
    : ~ i d 10000
    ~ > d 0 {
        ( string_push_char o + 48 % / v d 10 )
        = d / d 10
    }
}

@ nl_split_refs s ref → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    : i n ( __sp_count_of ref )
    : ~ i k 1
    ~ < k n {
        : String r ( gguf_split_path ref k n )
        ? > ( string_len r ) 0 { ( vec_push [String] out r ) } {}
        = k + k 1
    }
    ^ out
}

@ __sp_str Json j s key → String {
    ?? ( json_obj_get j key ) {
        T v → { ^ ( string_from ( json_str_data v ) ) }
        F → { ^ ( string_new ) }
    }
}

// The refs (repo@rev/path) of every file hub's manifests name with digest
// `hex` — the same bytes may be in several repositories (none: not one).
@ __sp_refs_of_hex String root s hex → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    ?? ( dir_list ( string_data ( path_join ( string_data root ) `manifests` ) ) ) {
        T mans → {
            : ~ i k 0
            ~ < k ( vec_len [String] mans ) {
                ?? ( hub_manifest_read root ( string_data ( vec_at [String] mans k ) ) ) {
                    T j → {
                        ?? ( json_obj_get j `files` ) {
                            T fa → {
                                : ~ i fi 0
                                : ~ b more T
                                ~ more {
                                    ?? ( json_arr_get fa fi ) {
                                        T fe → {
                                            ? ( nurl_str_eq ( string_data ( __sp_str fe `sha` ) ) hex ) {
                                                : ~ String r ( __sp_str j `source` )
                                                // (a direct download's source is its URL
                                                // already; a repository's file is
                                                // repo@rev/path)
                                                ? . ( hub_ref_parse ( string_data r ) ) is_url {} {
                                                    ( string_push_char r 64 )
                                                    ( string_push_str r ( string_data ( __sp_str j `rev` ) ) )
                                                    ( string_push_char r 47 )
                                                    ( string_push_str r ( string_data ( __sp_str fe `path` ) ) )
                                                }
                                                ( vec_push [String] out r )
                                            } {}
                                        }
                                        F → { = more F }
                                    }
                                    = fi + fi 1
                                }
                            }
                            F → {}
                        }
                    }
                    F → {}
                }
                = k + k 1
            }
        }
        F _ → {}
    }
    ^ out
}

// The cached paths of the other files (1 … n−1) of the split model whose
// first file is `ref` — none unless every one of them is cached.
@ __sp_hub_parts s ref i n → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    : ~ i k 1
    ~ < k n {
        : String r ( gguf_split_path ref k n )
        ? == ( string_len r ) 0 { ^ ( vec_new [String] ) } {}
        : ~ b got F
        ?? ( hub_path ( string_data r ) ) {
            T p → { ? ( file_exists ( string_data p ) ) { ( vec_push [String] out p ) = got T } {} }
            F → {}
        }
        ? got {} { ^ ( vec_new [String] ) }
        = k + k 1
    }
    ^ out
}

@ nl_gguf_open s path → !Gguf String {
    : Gguf g ?? ( gguf_open path ) { T g0 → g0 F e → { ^ @ !Gguf String { F e } } }
    : i miss ( gguf_parts_missing g )
    ? == miss 0 { ^ @ !Gguf String { T g } } {}
    : i n ( gguf_split_count g )
    : ( Vec String ) paths ( vec_new [String] )
    ( vec_push [String] paths ( string_from path ) )
    // a content-addressed blob (sha256-<hex>): the store's manifest that
    // names it with its parts (nurllama pull), else a repository of hub's
    // cache holding every other file (the same first file may be in
    // several: the first whose parts are all there)
    : String base ( path_basename path )
    : ~ String first ( string_new )
    : ~ ( Vec String ) sth ( vec_new [String] )
    ? ( nurl_str_starts ( string_data base ) `sha256-` ) {
        : i lb ( string_len base )
        : String hex ( string_substr base 7 - lb 7 )
        = sth ( nl_store_parts_hex_of_blob ( nl_store_root ) ( string_data hex ) )
        : ( Vec String ) sp ( nl_store_parts_of_blob ( nl_store_root ) ( string_data hex ) )
        ? == ( vec_len [String] sp ) - n 1 {
            : ~ i j 0
            ~ < j ( vec_len [String] sp ) { ( vec_push [String] paths ( string_clone ( vec_at [String] sp j ) ) ) = j + j 1 }
            ^ ( gguf_open_parts paths )
        } {}
        : ( Vec String ) refs ( __sp_refs_of_hex ( hub_store_root ) ( string_data hex ) )
        : ~ i r 0
        ~ < r ( vec_len [String] refs ) {
            : s rf ( string_data ( vec_at [String] refs r ) )
            ? == ( string_len first ) 0 { = first ( string_from rf ) } {}
            : ( Vec String ) hp ( __sp_hub_parts rf n )
            ? == ( vec_len [String] hp ) - n 1 {
                : ~ i j 0
                ~ < j ( vec_len [String] hp ) { ( vec_push [String] paths ( string_clone ( vec_at [String] hp j ) ) ) = j + j 1 }
                ^ ( gguf_open_parts paths )
            } {}
            = r + r 1
        }
    } {}
    // (not all there: which one is missing, and how to fetch it)
    : ~ i k 1
    ~ < k n {
        : String r ? > ( string_len first ) 0 ( gguf_split_path ( string_data first ) k n ) ( string_new )
        : ~ b have F
        ? > ( string_len r ) 0 {
            ?? ( hub_path ( string_data r ) ) { T p → { = have ( file_exists ( string_data p ) ) } F → {} }
        } {}
        ? < - k 1 ( vec_len [String] sth ) {
            = have | have ( file_exists ( string_data ( nl_blob_path ( nl_store_root ) ( string_data ( vec_at [String] sth - k 1 ) ) ) ) )
        } {}
        ? have {} {
            : ~ String m ( string_from `nurllama: the model is split into ` )
            ( string_push_int m n )
            ( string_push_str m ` files and file ` )
            ( string_push_int m + k 1 )
            : String sib ( gguf_split_path path k n )
            ? > ( string_len r ) 0 {
                ( string_push_str m ` is not downloaded — hub pull ` )
                ( string_push_str m ( string_data r ) )
            } ? > ( string_len sib ) 0 {
                ( string_push_str m ` is not beside it (` )
                ( string_push_str m ( string_data sib ) )
                ( string_push_str m `)` )
            } {
                ( string_push_str m ` was not found: not in the store's manifest of it, nor in the cache — pull the model again by its first file (nurllama pull hf.co/ORG/REPO/NAME-00001-of-` )
                ( __sp_push5 m n )
                ( string_push_str m `.gguf), which fetches the others too` )
            }
            ^ @ !Gguf String { F m }
        }
        = k + k 1
    }
    ^ @ !Gguf String { F ( string_from `nurllama: the split model's other files were not found` ) }
}

// ── what nurllama knows of a ref's files ─────────────────────────────
//
// Hub's cache keeps each file by itself. Which ones make one split model,
// and whether its repository was looked through for the files that go with
// a model (its MTP block, its vision projector), is written down here, a
// note a ref and a kind, and holds until the ref is fetched again: a `hub
// pull` of a split model's first file may bring one the others there do not
// belong to — or the same one, where only the others are new.

// `ref` as hub names it in its own records.
@ __sp_handle s ref → String {
    : HubRef r ( hub_ref_parse ref )
    ? . r is_url { ^ ( string_clone . r url ) } {}
    : ~ String h ( string_clone . r repo )
    ( string_push_char h 64 ) ( string_push_str h ( string_data . r rev ) )
    ( string_push_char h 47 ) ( string_push_str h ( string_data . r subpath ) )
    ^ h
}

// When hub last fetched, or found unchanged, the file `ref` names: its
// manifest's time, "" without one.
@ __sp_asked s ref → String {
    : ~ String o ( string_new )
    ?? ( fs_stat ( string_data ( hub_manifest_path ( hub_store_root ) ( string_data ( __sp_handle ref ) ) ) ) ) {
        T st → { ( string_push_int o . st mtime ) ( string_push_char o 46 ) ( string_push_int o . st mtime_ns ) }
        F _ → {}
    }
    ^ o
}

@ __sp_note_dir → String { ^ ( path_join ( string_data ( nl_store_root ) ) `refs` ) }

@ __sp_note_path s ref s kind → String {
    : ~ String f ( path_basename ( string_data ( hub_manifest_path ( hub_store_root ) ( string_data ( __sp_handle ref ) ) ) ) )
    ( string_push_char f 46 )
    ( string_push_str f kind )
    ^ ( path_join ( string_data ( __sp_note_dir ) ) ( string_data f ) )
}

@ __sp_noted s ref s kind String what → b {
    ^ ?? ( read_file ( string_data ( __sp_note_path ref kind ) ) ) { T was → ( string_eq_raw was ( string_data what ) ) F _ → F }
}

// (not written, or half: the next start asks the hub again)
@ __sp_note s ref s kind String what → v {
    : !v IoErr _d ( dir_create_all ( string_data ( __sp_note_dir ) ) )
    : !v IoErr _w ( write_file ( string_data ( __sp_note_path ref kind ) ) ( string_data what ) )
}

// Was the repository of `ref` looked through for its `kind` file (`mtp`,
// `mmproj`) since hub last asked for `ref` itself, and what it has fetched?
@ nl_looked s ref s kind → b {
    : String asked ( __sp_asked ref )
    ^ & > ( string_len asked ) 0 ( __sp_noted ref kind asked )
}

// It was, `at` being nl_looked_at from before the looking: a fetch of `ref`
// meanwhile asks for another look.
@ nl_looked_note s ref s kind String at → v { ( __sp_note ref kind at ) }

@ nl_looked_at s ref → String { ^ ( __sp_asked ref ) }

// The name ("sha256-<hex>") of the blob hub's cache holds for `ref`, "" when
// it holds none.
@ __sp_blob_of s ref → String {
    ?? ( hub_path ref ) {
        T p → { ? ( file_exists ( string_data p ) ) { ^ ( path_basename ( string_data p ) ) } {} }
        F → {}
    }
    ^ ( string_new )
}

// The note of a set: when hub last asked for the first one, its blob and
// the others', a line each; "" unless the cache holds them all.
@ __sp_set_of s ref ( Vec String ) rs → String {
    : ~ String o ( __sp_asked ref )
    ( string_push_char o 10 )
    ( string_push_str o ( string_data ( __sp_blob_of ref ) ) )
    ( string_push_char o 10 )
    : ~ i k 0
    ~ < k ( vec_len [String] rs ) {
        : String b ( __sp_blob_of ( string_data ( vec_at [String] rs k ) ) )
        ? == ( string_len b ) 0 { ^ b } {}
        ( string_push_str o ( string_data b ) )
        ( string_push_char o 10 )
        = k + k 1
    }
    ^ o
}

// The file hub ref `ref` names, when hub's cache holds it — a split model's
// first file: with the others that were fetched with it. The hub is not
// asked whether it has another by now.
@ nl_hub_cached s ref → ?String {
    : ( Vec String ) rs ( nl_split_refs ref )
    ? > ( vec_len [String] rs ) 0 {
        : String set ( __sp_set_of ref rs )
        ? == ( string_len set ) 0 { ^ @ ?String { F } } {}
        ? ( __sp_noted ref `set` set ) {} { ^ @ ?String { F } }
    } {}
    ?? ( hub_path ref ) {
        T p → { ? ( file_exists ( string_data p ) ) { ^ @ ?String { T p } } {} }
        F → {}
    }
    ^ @ ?String { F }
}

// Fetch the other files of the split model whose first file is `ref`, just
// fetched itself as `first` (each through hub: kept when it is the
// repository's present one, resumed when partial), and write down that they
// belong together; `say` is told each before it is fetched. The first
// failure is the error.
@ nl_fetch_parts s ref String first ( @ v s ) say → !v String {
    : ( Vec String ) rs ( nl_split_refs ref )
    ? == ( vec_len [String] rs ) 0 { ^ @ !v String { T } } {}
    // (what is recorded is what was fetched here, and the first one's time
    // from before the others were: another process may ask for any of them
    // meanwhile, and its answer is then no part of this set)
    : ~ String set ( __sp_asked ref )
    ( string_push_char set 10 )
    ( string_push_str set ( string_data ( path_basename ( string_data first ) ) ) )
    ( string_push_char set 10 )
    : ~ i k 0
    ~ < k ( vec_len [String] rs ) {
        : s r ( string_data ( vec_at [String] rs k ) )
        ( say r )
        ?? ( hub_get r ) {
            T p → { ( string_push_str set ( string_data ( path_basename ( string_data p ) ) ) ) ( string_push_char set 10 ) }
            F e → { ^ @ !v String { F e } }
        }
        = k + k 1
    }
    ( __sp_note ref `set` set )
    ^ @ !v String { T }
}
