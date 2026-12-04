// Copyright (c) 2026 The NURL Project Developers
// SPDX-License-Identifier: MIT OR Apache-2.0
// ============================================================
//  src/assets.nu — the web page's third-party script, fetched on demand
//
//  The page draws ```mermaid blocks with mermaid.js. The library is not
//  compiled in (5.8 MB): the first page that needs it asks the server,
//  and the server fetches the pinned release once from the npm CDN
//  (packages/http-client), checks its SHA-256 against the one pinned
//  here, keeps it under $NURLLAMA_HOME/assets, and serves it ever after
//  — to every browser, offline too. A copy put there by hand is used as
//  well, once its hash checks. What is served is the copy checked when
//  this process first read it, kept in memory with its gzip form: a file
//  changed on disk afterwards is never sent.
//
//  NURLLAMA_MERMAID_URL fetches it from elsewhere (a mirror, a machine
//  with no way out); the pinned hash still decides what is accepted. An
//  error names that URL without its query or credentials.
//
//  A failed fetch is remembered for ASSET_RETRY_S seconds: the route is
//  open (a <script src> carries no bearer token), so a client cannot
//  make the server knock on the CDN more often than that.
//
//  API:
//    ( mermaid_version )                 → s
//    ( asset_mermaid String root b gz )  → !( Vec u ) String   the bytes (gzip'd when gz)
// ============================================================

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/errors.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/path.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/hash_sha256.nu`
$ `stdlib/ext/compress.nu`
$ `stdlib/ext/env.nu`
$ `deps/http-client/src/http_client.nu`

: i ASSET_RETRY_S 60
: i ASSET_MAX 33554432  // 32 MiB: far above the library, a cap on a misbehaving CDN

@ mermaid_version → s { ^ `12.4.1` }

@ __mermaid_url → s { ^ `https://cdn.jsdelivr.net/npm/mermaid@12.4.1/dist/mermaid.min.js` }

// sha256 of dist/mermaid.min.js in the npm tarball mermaid-12.4.1.tgz.
@ __mermaid_sha → s { ^ `9b5293fd4b93ee841010d1089147c585d2a29a7f9605070d2a0d8d3c32f90820` }

: AssetState {
    i failed_at  // when the last fetch failed (0: it did not)
    String err  // and why
    b have  // the library is checked and kept:
    ( Vec u ) js  // its bytes
    ( Vec u ) gz  // gzip'd
}

@ __asset0 → ( Locked AssetState ) {
    ^ ( locked_new [AssetState] @ AssetState { 0 ( string_new ) F ( vec_new [u] ) ( vec_new [u] ) } )
}

// `url` as an error may show it: no user or password, no query, no fragment.
@ __asset_url_shown s url → String {
    : String all ( string_from url )
    : ~ i e ( string_len all )
    : i q ( nurl_str_find url `?` )
    ? & >= q 0 < q e { = e q } {}
    : i h ( nurl_str_find url `#` )
    ? & >= h 0 < h e { = e h } {}
    : String cut ( string_substr all 0 e )
    // scheme://user:pass@host/… → scheme://host/…
    : i sch ( nurl_str_find ( string_data cut ) `://` )
    ? < sch 0 { ^ cut } {}
    : i hs + sch 3
    : ~ i he hs
    ~ & < he ( string_len cut ) != ( string_get cut he ) 47 { = he + he 1 }
    : ~ i at -1
    : ~ i k hs
    ~ < k he {
        ? == ( string_get cut k ) 64 { = at k } {}
        = k + k 1
    }
    ? < at 0 { ^ cut } {}
    : String out ( string_substr cut 0 hs )
    ( string_push_str out ( string_data ( string_substr cut + at 1 - ( string_len cut ) + at 1 ) ) )
    ^ out
}

: ( Locked AssetState ) g_asset ( __asset0 )

@ __asset_path String root s ext → String {
    : String name ( string_from `mermaid-` )
    ( string_push_str name ( mermaid_version ) )
    ( string_push_str name `.min.js` )
    ( string_push_str name ext )
    : String dir ( path_join ( string_data root ) `assets` )
    ^ ( path_join ( string_data dir ) ( string_data name ) )
}

@ __asset_err s head s tail → !( Vec u ) String {
    : String m ( string_from head )
    ( string_push_str m tail )
    ^ @ !( Vec u ) String { F m }
}

// `bytes` written to `path` whole or not at all (a .tmp, then a rename).
@ __asset_put String path ( Vec u ) bytes → b {
    : String tmp ( string_from ( string_data path ) )
    ( string_push_str tmp `.tmp` )
    ?? ( write_file_bytes ( string_data tmp ) bytes ) {
        T _ → {}
        F _ → { ^ F }
    }
    ?? ( fs_rename ( string_data tmp ) ( string_data path ) ) {
        T _ → { ^ T }
        F _ → { ^ F }
    }
}

@ __asset_hash_ok ( Vec u ) bytes → b {
    : ( Vec u ) d ( sha256_pure bytes )
    : String hex ( bytes_to_hex d )
    ^ != 0 ( nurl_str_eq ( string_data hex ) ( __mermaid_sha ) )
}

// The library's bytes from the CDN, checked. Called holding g_asset.
@ __asset_fetch → !( Vec u ) String {
    : HttpClient c ( http_client_new )
    ( http_client_set_timeout c 30000 )
    ( http_client_set_body_max c ASSET_MAX )
    ( http_client_set_user_agent c `nurllama` )
    : String url ?? ( env_get `NURLLAMA_MERMAID_URL` ) { T v → v F → ( string_from ( __mermaid_url ) ) }
    : String shown ( __asset_url_shown ( string_data url ) )
    ?? ( http_client_get c ( string_data url ) ) {
        T r → {
            : i st ( http_client_status r )
            ? != st 200 {
                : String m ( string_from `mermaid.js: ` )
                ( string_push_str m ( string_data shown ) )
                ( string_push_str m ` answered HTTP ` )
                ( string_push_int m st )
                ^ @ !( Vec u ) String { F m }
            } {}
            : ( Vec u ) out ( vec_new [u] )
            ( vec_extend [u] out . r body )
            ? ( __asset_hash_ok out ) {} {
                : String m ( string_from `mermaid.js: ` )
                ( string_push_str m ( string_data shown ) )
                ( string_push_str m ` is not the release file of mermaid ` )
                ( string_push_str m ( mermaid_version ) )
                ^ @ !( Vec u ) String { F m }
            }
            ^ @ !( Vec u ) String { T out }
        }
        F e → {
            : String m ( string_from `mermaid.js: cannot fetch ` )
            ( string_push_str m ( string_data shown ) )
            ( string_push_str m `: ` )
            ( string_push_str m ( http_client_err_name e ) )
            ^ @ !( Vec u ) String { F m }
        }
    }
}

// The library under `root`/assets, fetched first when it is not there;
// gzip'd when `gz`. Every thread may call it: the fetch happens once, the
// others wait for it.
@ asset_mermaid String root b gz → !( Vec u ) String {
    : ~ AssetState st ( locked_take [AssetState] g_asset )
    ? . st have {
        : ( Vec u ) out ( vec_clone [u] ? gz . st gz . st js )
        ( locked_restore [AssetState] g_asset st )
        ^ @ !( Vec u ) String { T out }
    } {}
    : String js ( __asset_path root `` )
    : b cooling & > . st failed_at 0 < - ( now_seconds ) . st failed_at ASSET_RETRY_S
    : String cerr ( string_from ( string_data . st err ) )
    ?? ( __asset_make root js cooling ( string_data cerr ) ) {
        T b → {
            ?? ( gzip_compress b ) {
                T z → {
                    = . st failed_at 0
                    = . st have T
                    = . st js b
                    = . st gz z
                    : ( Vec u ) out ( vec_clone [u] ? gz . st gz . st js )
                    ( locked_restore [AssetState] g_asset st )
                    ^ @ !( Vec u ) String { T out }
                }
                F e → {
                    ( locked_restore [AssetState] g_asset st )
                    ^ ( __asset_err `mermaid.js: ` ( compress_err_name e ) )
                }
            }
        }
        F m → {
            // a fetch that failed, from when it failed (a bad copy by hand
            // is no reason to wait)
            ? | cooling ( file_exists ( string_data js ) ) {} {
                = . st failed_at ( now_seconds )
                = . st err ( string_from ( string_data m ) )
            }
            ( locked_restore [AssetState] g_asset st )
            ^ @ !( Vec u ) String { F m }
        }
    }
}

// The library's bytes, checked: the copy on disk, or else a fetch (kept
// on disk). Holding g_asset; `cooling`: a fetch failed lately (`cerr`), do
// not try another yet.
@ __asset_make String root String js b cooling s cerr → !( Vec u ) String {
    ? ( file_exists ( string_data js ) ) {
        ?? ( read_file_bytes ( string_data js ) ) {
            T b → {
                ? ( __asset_hash_ok b ) {} {
                    : String m ( string_from `mermaid.js: ` )
                    ( string_push_str m ( string_data js ) )
                    ^ ( __asset_err ( string_data m ) ` is not mermaid's release file; remove it` )
                }
                ^ @ !( Vec u ) String { T b }
            }
            F e → { ^ ( __asset_err `mermaid.js: ` ( io_err_msg e ) ) }
        }
    } {}
    ? cooling { ^ @ !( Vec u ) String { F ( string_from cerr ) } } {}
    ?? ( __asset_fetch ) {
        T b → {
            : !v IoErr _d ( dir_create_all ( string_data ( path_join ( string_data root ) `assets` ) ) )
            ? ( __asset_put js b ) {} {
                ^ ( __asset_err `mermaid.js: cannot write ` ( string_data js ) )
            }
            ^ @ !( Vec u ) String { T b }
        }
        F m → { ^ @ !( Vec u ) String { F m } }
    }
}
