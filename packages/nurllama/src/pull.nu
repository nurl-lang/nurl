// packages/nurllama/src/pull.nu — streaming model download with resume.
//
// The whole transfer is constant-memory: HTTP chunks flow straight to
// disk through file_write_chunk while the incremental sha256 consumes
// the same bytes and a tty-gated progress bar narrates. An interrupted
// pull leaves blobs/src-<sha256 of its URL>.part (a source's own: no other
// download, whatever it is named, resumes it); the next attempt sends
// `Range: bytes=<size>-` — a 206 re-hashes the existing part
// (streamed) and appends, a 200 (server without Range) restarts
// cleanly. The finished file is renamed to its content address
// (blobs/sha256-<hex>) and a manifest records name → digest.
//
//   ( nl_resolve_url src )        → String   hf.co/ORG/REPO/FILE shorthand
//                                             → the HF resolve URL
//                                             ($HF_ENDPOINT's host);
//                                             http(s):// passes through
//   ( nl_default_name src )      → String   basename minus .gguf
//   ( nl_pull root src name )    → !v String
//   ( nl_pull_blob root src label want ) → !String String  the download
//                                             alone: its blob's hex, no
//                                             manifest; `want` ("" none) the
//                                             sha256 it must have
//   ( nl_stage_path root url )    → String   where a download of `url`
//                                             stages (blobs/src-<sha256 of
//                                             the URL>.part)

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/path.nu`
$ `stdlib/std/hash_sha256.nu`
$ `stdlib/std/pfile.nu`
$ `stdlib/std/progress.nu`
$ `stdlib/ext/http.nu`
$ `store.nu`
$ `split.nu`
$ `deps/hub/src/hf.nu`
$ `stdlib/core/slice.nu`

// hf.co/ORG/REPO/path/to/file.gguf → https://huggingface.co/ORG/REPO/resolve/main/path/to/file.gguf
// ($HF_ENDPOINT, a mirror, for huggingface.co: as hub reads it)
@ nl_resolve_url s src → String {
    : ( Slice u ) src_v ( slice_of_str src )
    ? | != ( nurl_str_starts src `http://` ) 0 != ( nurl_str_starts src `https://` ) 0 {
        ^ ( string_from src )
    } {}
    ? != ( nurl_str_starts src `hf.co/` ) 0 {
        // split ORG/REPO from the file path: the first two segments
        : i n ( nurl_str_len src )
        : ~ i slashes 0
        : ~ i cut -1
        : ~ i k 6
        ~ & < k n < cut 0 {
            ? == ( slice_byte src_v k ) 47 {
                = slashes + slashes 1
                ? == slashes 2 { = cut k } {}
            } {}
            = k + k 1
        }
        ? > cut 0 {
            : String out ( hub_hf_endpoint )
            ( string_push_char out 47 )
            : ~ i j 6
            ~ < j cut {
                ( string_push_char out ( slice_byte src_v j ) )
                = j + j 1
            }
            ( string_push_str out `/resolve/main/` )
            = j + cut 1
            ~ < j n {
                ( string_push_char out ( slice_byte src_v j ) )
                = j + j 1
            }
            ^ out
        } {}
    } {}
    ^ ( string_from src )
}

// last path segment, ".gguf" stripped — the default store name
@ nl_default_name s src → String {
    : ( Slice u ) src_v ( slice_of_str src )
    : i n ( nurl_str_len src )
    : ~ i start 0
    : ~ i k 0
    ~ < k n {
        ? == ( slice_byte src_v k ) 47 { = start + k 1 } {}
        = k + k 1
    }
    : String out ( string_new )
    = k start
    ~ < k n {
        ( string_push_char out ( slice_byte src_v k ) )
        = k + k 1
    }
    ? ( string_ends_with out `.gguf` ) {
        : String cutd ( string_substr out 0 - ( string_len out ) 5 )
        ^ cutd
    } {}
    ^ out
}

// case-insensitive response-header lookup → owned value ("" if absent)
@ __nl_find_header HttpStream st s want → String {
    : ~ String out ( string_new )
    : i hc ( http_stream_header_count st )
    : ~ i k 0
    ~ < k hc {
        : s nm ( http_stream_header_name st k )
        : String low ( string_from nm )
        : String lowc ( string_to_lower low )
        ? ( nurl_str_eq ( string_data lowc ) want ) {
            = out ( string_from ( http_stream_header_value st k ) )
            = k hc
        } { = k + k 1 }
    }
    ^ out
}

// Feed the existing .part through the hasher (resume path).
@ __nl_rehash_part Sha256 h s path → !i String {
    : !File IoErr fr ( file_open path )
    ?? fr {
        T f → {
            : ~ i total 0
            : ~ b more T
            ~ more {
                : !( Vec u ) IoErr cr ( file_read_chunk f 1048576 )
                ?? cr {
                    T piece → {
                        : i pn ( vec_len [u] piece )
                        ? == pn 0 { = more F } {
                            ( sha256_update h piece )
                            = total + total pn
                        }
                    }
                    F _ → { = more F }
                }
            }
            ( file_close f )
            ^ @ !i String { T total }
        }
        F _ → { ^ @ !i String { F ( string_from `nurllama: cannot reopen the partial download` ) } }
    }
}

@ nl_pull String root s src s name_override → !v String {
    : ~ String name ( string_new )
    ? > ( nurl_str_len name_override ) 0 {
        = name ( string_from name_override )
    } {
        = name ( nl_default_name src )
    }
    ? > ( string_len name ) 0 {} {
        ^ @ !v String { F ( string_from `nurllama: cannot derive a model name — pass --name` ) }
    }

    ?? ( nl_pull_blob root src ( string_data name ) `` ) {
        T hex → {
            : String url ( nl_resolve_url src )
            : ~ i done_bytes 0
            ?? ( file_size ( string_data ( nl_blob_path root ( string_data hex ) ) ) ) { T sz → { = done_bytes sz } F _ → {} }
            : !v String ar ( nl_store_add root ( string_data name ) ( string_data url ) ( string_data hex ) done_bytes )
            ?? ar {
                T _ → {}
                F e → {
                    ^ @ !v String { F e }
                }
            }
            // a split model's other files (NAME-0000k-of-0000N.gguf): blobs
            // of the store too, recorded in its manifest (nl_store_parts_of_blob
            // finds them for the loader)
            : ( Vec String ) prefs ( nl_split_refs src )
            ? > ( vec_len [String] prefs ) 0 {
                : ( Vec String ) phex ( vec_new [String] )
                : ~ i pk 0
                ~ < pk ( vec_len [String] prefs ) {
                    : s pr ( string_data ( vec_at [String] prefs pk ) )
                    ?? ( nl_pull_blob root pr ( string_data name ) `` ) {
                        T h2 → { ( vec_push [String] phex h2 ) }
                        F e → { ^ @ !v String { F e } }
                    }
                    = pk + pk 1
                }
                ?? ( nl_store_set_parts root ( string_data name ) phex ) { T _ → {} F e → { ^ @ !v String { F e } } }
            } {}
            : String msg ( string_from `pulled ` )
            ( string_push_str msg ( string_data name ) )
            ( string_push_str msg ` (sha256:` )
            : String short ( string_substr hex 0 12 )
            ( string_push_str msg ( string_data short ) )
            ( string_push_str msg `…, ` )
            : String hs ( progress_human done_bytes )
            ( string_push_str msg ( string_data hs ) )
            ( string_push_str msg `)` )
            ( nurl_print ( string_data msg ) )
            ( nurl_print `\n` )
            ^ @ !v String { T 0 }
        }
        F e → { ^ @ !v String { F e } }
    }
}

// Where a download of `url` stages: named by the URL's own sha256, so the
// same source resumes its part and no other download — a model of any
// name, another model's MTP file — ever does.
@ nl_stage_path String root s url → String {
    : Sha256 h ( sha256_init )
    ( sha256_update h ( bytes_from_str url ) )
    : String nm ( string_from `src-` )
    ( string_push_str nm ( string_data ( bytes_to_hex ( sha256_final h ) ) ) )
    ( string_push_str nm `.part` )
    ^ ( path_join ( string_data ( path_join ( string_data root ) `blobs` ) ) ( string_data nm ) )
}

// Download `src` into the store's blobs (staged by its URL, resumed from
// there: nl_stage_path) and return its hex — the content address it now
// has. `label` names it on the progress bar. With `want` (a published
// sha256) a file of other bytes is refused and its staging file dropped.
@ nl_pull_blob String root s src s label s want → !String String {
    : !v String ir ( nl_store_init root )
    ?? ir {
        T _ → {}
        F e → { ^ @ !String String { F e } }
    }
    : String url ( nl_resolve_url src )
    : String part ( nl_stage_path root ( string_data url ) )
    // One download of a source at a time, another process's included: the
    // lock (blobs/src-<…>.lock, kept) is held from reading the part's size
    // until its blob is in place or the download failed — two pulls of one
    // URL would write one part. The kernel drops it with its descriptor,
    // when this returns or the process dies.
    : String lockp ( string_clone part )
    ( string_push_str lockp `.lock` )
    ?? ( pfile_open ( string_data lockp ) PFILE_CREATE ) {
        T pf → {
            ?? ( pfile_try_lock pf ) {
                T held → {
                    ? held {} { ^ @ !String String { F ( string_from `nurllama: another pull is downloading this file right now — try again when it is done` ) } }
                }
                F _ → { ^ @ !String String { F ( string_from `nurllama: cannot lock the staging file` ) } }
            }
            ^ ( __nl_pull_locked root url ( string_from label ) part want )
        }
        F _ → { ^ @ !String String { F ( string_from `nurllama: cannot create the staging lock` ) } }
    }
}

// nl_pull_blob's download, its source's lock held.
@ __nl_pull_locked String root String url String name String part s want → !String String {
    // resume offset = existing partial size
    : ~ i off 0
    ?? ( file_size ( string_data part ) ) {
        T sz → { = off sz }
        F _ → {}
    }
    : String hdrs ( string_new )
    ? > off 0 {
        ( string_push_str hdrs `Range: bytes=` )
        ( string_push_int hdrs off )
        ( string_push_str hdrs `-\r\n` )
    } {}

    : !HttpStream HttpErr sr ( http_stream_open `GET` ( string_data url ) `` ( string_data hdrs ) )
    ?? sr {
        T st → {
            : i status ( http_stream_pump_headers st )
            : ~ b resume F
            ? == status 206 { = resume T } {}
            ? | == status 200 == status 206 {} {
                ( http_stream_close st )
                : String msg ( string_from `nurllama: download failed (HTTP ` )
                ( string_push_int msg status )
                ( string_push_str msg `)` )
                ^ @ !String String { F msg }
            }

            // total size for the bar: Content-Length (+ resume offset)
            : String cl ( __nl_find_header st `content-length` )
            : ~ i total 0
            ?? ( string_to_int cl ) {
                T v → { = total v }
                F _ → {}
            }
            ? & resume > total 0 { = total + total off } {}

            : Sha256 h ( sha256_init )
            : ~ i done_bytes 0
            : ~ b failed F
            : ~ String ferr ( string_new )

            // open the staging file: append on a true 206, else truncate
            : ~ i fh_ok 0
            : ~ File f ( file_none )
            ? resume {
                : !i String rr ( __nl_rehash_part h ( string_data part ) )
                ?? rr {
                    T n → { = done_bytes n }
                    F e → {
                        = failed T
                        = ferr e
                    }
                }
                ? failed {} {
                    ?? ( file_append ( string_data part ) ) {
                        T fa → { = f fa = fh_ok 1 }
                        F _ → { = failed T = ferr ( string_from `nurllama: cannot open the staging file` ) }
                    }
                }
            } {
                ?? ( file_create ( string_data part ) ) {
                    T fa → { = f fa = fh_ok 1 }
                    F _ → { = failed T = ferr ( string_from `nurllama: cannot create the staging file` ) }
                }
            }

            : Progress pg ( progress_new ( string_data name ) total )
            ? > done_bytes 0 { ( progress_set pg done_bytes ) } {}
            : ~ b more ! failed
            ~ more {
                : ?( Vec u ) ch ( http_stream_next_bytes st )
                ?? ch {
                    T piece → {
                        : i pn ( vec_len [u] piece )
                        ? > pn 0 {
                            ?? ( file_write_chunk f piece ) {
                                T _ → {
                                    ( sha256_update h piece )
                                    = done_bytes + done_bytes pn
                                    ( progress_add pg pn )
                                }
                                F _ → {
                                    = failed T
                                    = more F
                                    = ferr ( string_from `nurllama: disk write failed mid-download` )
                                }
                            }
                        } {}
                    }
                    F → { = more F }
                }
            }
            ? == fh_ok 1 {
                // (the last bytes may be in the file's buffer still: a disk that
                // is full says so here, and to nobody when it is closed)
                ?? ( file_flush f ) {
                    T _ → {}
                    F _ → {
                        ? failed {} { = ferr ( string_from `nurllama: disk write failed at the end of the download` ) }
                        = failed T
                    }
                }
                ( file_close f )
            } {}
            ( progress_done pg )

            // did the transfer itself fail?
            ? failed {} {
                : ?HttpErr he ( http_stream_err st )
                ?? he {
                    T _ → {
                        = failed T
                        = ferr ( string_from `nurllama: transfer aborted — rerun to resume from the partial file` )
                    }
                    F → {}
                }
            }
            ( http_stream_close st )
            : ( Vec u ) dg ( sha256_final h )
            ? failed {
                ^ @ !String String { F ferr }
            } {}

            // content-length sanity: a short body is a broken download
            ? & > total 0 != done_bytes total {
                ^ @ !String String { F ( string_from `nurllama: transfer ended short — rerun to resume from the partial file` ) }
            } {}

            : String hex ( bytes_to_hex dg )
            ? & > ( nurl_str_len want ) 0 == 0 ( nurl_str_eq ( string_data hex ) want ) {
                ( file_delete ( string_data part ) )
                : String wm ( string_from `nurllama: the download is not the published file (sha256 ` )
                ( string_push_str wm ( string_data ( string_substr hex 0 12 ) ) )
                ( string_push_str wm `…, published ` )
                ( string_push_str wm ( string_data ( string_substr ( string_from want ) 0 12 ) ) )
                ( string_push_str wm `…) — dropped` )
                ^ @ !String String { F wm }
            } {}
            : String bp ( nl_blob_path root ( string_data hex ) )
            : !v IoErr mv ( fs_rename ( string_data part ) ( string_data bp ) )
            ?? mv {
                T _ → {}
                F _ → {
                    ^ @ !String String { F ( string_from `nurllama: cannot move the finished blob into place` ) }
                }
            }
            ^ @ !String String { T hex }
        }
        F _ → {
            ^ @ !String String { F ( string_from `nurllama: cannot reach the download URL` ) }
        }
    }
}
