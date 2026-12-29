// stdlib/ext/mcp_search.nu — the search surface an MCP toolchain server
// offers a language model, shared by the playground API (nurlapi) and
// the local nurl-mcp package so the two never diverge:
//
//   * msearch_api_module — one module's API surface via nurldoc
//     (signatures + doc comments + full type definitions, no bodies)
//   * msearch_api_query  — AND-term search over every module's
//     declaration blocks (terms split on spaces and commas); on zero
//     hits, a term that exactly NAMES a stdlib module ('csv' →
//     ext/csv.nu) returns that module's whole API surface; otherwise
//     the terms are re-run as a whole-word OR ranked by coverage, and
//     only if THAT finds nothing does the search widen to example
//     programs and the package registry; an exact package-name term is
//     noted in a footer regardless of hit count
//   * msearch_grep       — case-insensitive substring grep with
//     word-boundary RANKING (boundary-clean lines first, in-word tail
//     labeled; word=T drops the tail), plus registry name+description
//     search
//   * msearch_api_package — a published package's module index, or
//     the surfaces of the modules asked for
//   * msearch_docs_tool  — nurl_docs: the docs/ prose tree (MEMORY.md,
//     CRYPTO.md, …) and formal/ (the mechanized proof + its probe
//     table) — the index, one document by a forgiving name, its
//     outline, one section, a search of every section or of one
//     document (a table's rows); msearch_docs_list / _resolve / _read /
//     _outline / _section / _query are its pieces
//   * msearch_file_tool  — the same outline/section/query/page reading
//     of one file (ROADMAP.md)
//   * msearch_cache_init — keep the registry's answers for ten minutes
//     (call once from main, before serving)
//   * msearch_walk_nu_files / msearch_walk_md_files — recursive
//     listers ({name,path,bytes} into a Json array), shared by the
//     corpus walkers and list tools
//
// All entry points take explicit directory paths and a registry base
// URL ("" skips that part) — no environment reads in here; resolve
// paths/registry at the call site (msearch_default_registry helps).

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/path.nu`
$ `stdlib/std/sort.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/par.nu`
$ `stdlib/std/url.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/ext/json.nu`
$ `stdlib/ext/http.nu`
$ `stdlib/ext/compress.nu`
$ `stdlib/ext/tar.nu`
$ `stdlib/ext/nurldoc.nu`
$ `stdlib/core/slice.nu`

// ── Registry responses, cached ───────────────────────────────────────
//
// Every nurl_api query looks its terms up in the registry (the exact-name
// footer, the 0-hit widening), nurl_grep searches its names, and package=
// fetches a tarball: one HTTPS round trip each — measured at 0.7 s apiece
// from a cloud container, against 5 ms for the whole local search, so a
// two-term query spent 1.5 s waiting on the network. A package is read in
// two steps (its index, then module=), and agents ask about the same names
// again. So a server keeps the registry's 200 answers for ten minutes.
// msearch_cache_init turns that on; call it once from main before any
// request is served — the table and its lock are made while the process
// is single-threaded, as std/net's TLS listener table is. Without it every
// lookup goes to the network, as before.
: MsCached { String url ( Vec u ) body i at }

: ~ ( Vec MsCached ) g_ms_cache 0
: ~ Mutex g_ms_cache_mu 0
: ~ b g_ms_cache_on F
// The registry's catalog (msearch_registry_warm, below): one package,
// its fields as /api/v1/search returns them plus their lower-cased
// copies, which a search matches against.
: MsPkg { String name String version b has_version String desc String syms String lname String ldesc String lsyms }
: MsCatalog { String url ( Vec MsPkg ) pkgs i at }
// At most one entry, under g_ms_cache_mu.
: ~ ( Vec MsCatalog ) g_ms_cat 0
// Whether a registry search ran since the catalog was last fetched.
: ~ b g_ms_cat_used F

@ msearch_cache_init → v {
    ? g_ms_cache_on { ^ } {}
    = g_ms_cache ( vec_new [MsCached] )
    = g_ms_cat ( vec_new [MsCatalog] )
    = g_ms_cache_mu ( mutex_new )
    = g_ms_cache_on T
}

@ __ms_cache_ttl_ms → i { ^ 600000 }

// At most this many answers are kept; the oldest goes first.
@ __ms_cache_cap → i { ^ 256 }

// The body of a 200 answer to GET `url`, from the cache while it is fresh.
// None for any other answer or a failed request (neither is cached).
@ __ms_reg_get s url → ?( Vec u ) {
    : i now ( now_ms )
    ? g_ms_cache_on {
        ( mutex_lock g_ms_cache_mu )
        : i n ( vec_len [MsCached] g_ms_cache )
        : ~ i k 0
        : ~ i hit - 0 1
        ~ & < k n < hit 0 {
            : MsCached e ( vec_at [MsCached] g_ms_cache k )
            ? & != 0 ( nurl_str_eq ( string_data . e url ) url ) < - now . e at ( __ms_cache_ttl_ms ) { = hit k } {}
            = k + k 1
        }
        ? >= hit 0 {
            : MsCached e2 ( vec_at [MsCached] g_ms_cache hit )
            : ( Vec u ) copy ( vec_clone [u] . e2 body )
            ( mutex_unlock g_ms_cache_mu )
            ^ @ ?( Vec u ) { T copy }
        } {}
        ( mutex_unlock g_ms_cache_mu )
    } {}
    : !Response HttpErr r ( http_get url )
    ?? r {
        T resp → {
            ? != ( http_status resp ) 200 { ^ @ ?( Vec u ) { F } } {}
            : ( Vec u ) body ( http_body_bytes resp )
            ? g_ms_cache_on {
                ( mutex_lock g_ms_cache_mu )
                // Drop what has gone stale (and this url's stale copy),
                // then the oldest while the table is full.
                : ~ i j 0
                ~ < j ( vec_len [MsCached] g_ms_cache ) {
                    : MsCached old ( vec_at [MsCached] g_ms_cache j )
                    ? | >= - now . old at ( __ms_cache_ttl_ms ) != 0 ( nurl_str_eq ( string_data . old url ) url ) {
                        ( vec_remove [MsCached] g_ms_cache j )
                    } { = j + j 1 }
                }
                ? >= ( vec_len [MsCached] g_ms_cache ) ( __ms_cache_cap ) { ( vec_remove [MsCached] g_ms_cache 0 ) } {}
                ( vec_push [MsCached] g_ms_cache @ MsCached { ( string_from url ) ( vec_clone [u] body ) now } )
                ( mutex_unlock g_ms_cache_mu )
            } {}
            ^ @ ?( Vec u ) { T body }
        }
        F _ → { ^ @ ?( Vec u ) { F } }
    }
}

// <regbase>/api/v1/search?q=<term>
@ __ms_search_url s regbase s term → String {
    : String url ( string_with_cap 128 )
    ( string_push_str url regbase )
    ? != ( string_get url - ( string_len url ) 1 ) 47 { ( string_push_char url 47 ) } {}
    ( string_push_str url `api/v1/search?q=` )
    : String enc ( url_percent_encode term )
    ( string_push_str url ( string_data enc ) )
    ^ url
}

// ── The registry catalog, kept warm ──────────────────────────────────
//
// Even fetched at once, a query's per-term searches cost a cold query one
// round trip (0.85 s, most of it the TLS handshake) before it could
// answer. The registry's whole catalog is small (name, latest version,
// description: ~65 packages), and /api/v1/search is a substring match
// over exactly that — so a server holding the catalog answers every
// search itself, with no round trip at all. msearch_registry_warm fetches
// it on a thread of its own at startup and every few minutes after, so
// no request ever waits on it. Until it has arrived — or against a
// registry without /api/v1/catalog (registry < 0.4.6) — searches go to
// /api/v1/search as before. The catalog is g_ms_cat (above), under the
// cache's lock.

// <regbase>/api/v1/catalog
@ __ms_catalog_url s regbase → String {
    : String url ( string_with_cap 128 )
    ( string_push_str url regbase )
    ? != ( string_get url - ( string_len url ) 1 ) 47 { ( string_push_char url 47 ) } {}
    ( string_push_str url `api/v1/catalog` )
    ^ url
}

// The catalog's age limit: twice the refresh period, so one failed
// refresh does not drop it.
@ __ms_cat_ttl_ms → i { ^ 600000 }

@ __ms_cat_refresh_ms → i { ^ 300000 }

// Is `regbase`'s catalog held, and fresh? (Under the lock.)
@ __ms_cat_fresh_locked s url i now → b {
    ? != ( vec_len [MsCatalog] g_ms_cat ) 1 { ^ F } {}
    : MsCatalog e ( vec_at [MsCatalog] g_ms_cat 0 )
    ^ & != 0 ( nurl_str_eq ( string_data . e url ) url ) < - now . e at ( __ms_cat_ttl_ms )
}

@ __ms_cat_held s regbase → b {
    ? ! g_ms_cache_on { ^ F } {}
    : String url ( __ms_catalog_url regbase )
    ( mutex_lock g_ms_cache_mu )
    : b held ( __ms_cat_fresh_locked ( string_data url ) ( now_ms ) )
    ( mutex_unlock g_ms_cache_mu )
    ^ held
}

// A JSON string field of `o`, "" when it is missing or not a string.
@ __ms_json_str Json o s key → String {
    ?? ( json_obj_get o key ) {
        T j → { ? ( json_is_str j ) { ^ ( string_from ( json_as_str j ) ) } {} }
        F _ → {}
    }
    ^ ( string_new )
}

// The catalog answer's packages, parsed once per fetch.
@ __ms_cat_parse ( Vec u ) body → ( Vec MsPkg ) {
    : ( Vec MsPkg ) pkgs ( vec_new [MsPkg] )
    ?? ( json_parse_bytes body ) {
        T root → {
            ?? ( json_obj_get root `results` ) {
                T arr → {
                    : i n ( json_arr_len arr )
                    : ~ i k 0
                    ~ < k n {
                        ?? ( json_arr_get arr k ) {
                            T o → {
                                : String name ( __ms_json_str o `name` )
                                : String version ( __ms_json_str o `version` )
                                : b has_version ?? ( json_obj_get o `version` ) { T vj → ( json_is_str vj ) F _ → F }
                                : String desc ( __ms_json_str o `description` )
                                : String syms ( __ms_json_str o `symbols` )
                                : String lname ( __ms_lc ( string_data name ) )
                                : String ldesc ( __ms_lc ( string_data desc ) )
                                : String lsyms ( __ms_lc ( string_data syms ) )
                                ( vec_push [MsPkg] pkgs @ MsPkg { name version has_version desc syms lname ldesc lsyms } )
                            }
                            F _ → {}
                        }
                        = k + k 1
                    }
                }
                F _ → {}
            }
        }
        F _ → {}
    }
    ^ pkgs
}

// Fetch the catalog and keep it (a failed fetch keeps the one held).
@ __ms_cat_fetch s regbase → v {
    : String url ( __ms_catalog_url regbase )
    : !Response HttpErr r ( http_get ( string_data url ) )
    ?? r {
        T resp → {
            ? != ( http_status resp ) 200 { ^ } {}
            : ( Vec MsPkg ) pkgs ( __ms_cat_parse ( http_body_bytes resp ) )
            ( mutex_lock g_ms_cache_mu )
            ? > ( vec_len [MsCatalog] g_ms_cat ) 0 { ( vec_remove [MsCatalog] g_ms_cat 0 ) } {}
            ( vec_push [MsCatalog] g_ms_cat @ MsCatalog { url pkgs ( now_ms ) } )
            ( mutex_unlock g_ms_cache_mu )
        }
        F _ → {}
    }
}

// Keep `regbase`'s catalog warm for the life of the process: fetched now,
// on a detached thread, and every five minutes after while it is in use
// (a search ran since the last fetch) — an idle server asks the registry
// for nothing, and its first search after the catalog has aged out goes
// to /api/v1/search and wakes the refresh. Needs msearch_cache_init first
// (it does nothing without it, or with no registry).
@ msearch_registry_warm s regbase → v {
    ? | ! g_ms_cache_on == 0 ( nurl_str_len regbase ) { ^ } {}
    : String base ( string_from regbase )
    : ( @ v ) body \ → v {
        ( __ms_cat_fetch ( string_data base ) )
        ~ T {
            ( sleep_ms ( __ms_cat_refresh_ms ) )
            ( mutex_lock g_ms_cache_mu )
            : b used g_ms_cat_used
            = g_ms_cat_used F
            ( mutex_unlock g_ms_cache_mu )
            ? used { ( __ms_cat_fetch ( string_data base ) ) } {}
        }
    }
    ?? ( thread_spawn_owned body ) {
        T th → { ( thread_detach th ) }
        F _ → {}
    }
}

// The registry's form of a search term: lower-cased and cut to 64 UTF-16
// units (`q.toLowerCase().slice(0, 64)`). A term's non-ASCII capitals are
// the one difference: they stay as they are here.
@ __ms_cat_query s term → String {
    : String lc ( __ms_lc term )
    : i n ( string_len lc )
    : ~ i units 0
    : ~ i k 0
    ~ < k n {
        : i c ( string_get lc k )
        // A lead byte starts a character: 4-byte ones take two units.
        : i w ? < c 128 1 ? >= c 240 2 ? >= c 192 1 0
        ? > + units w 64 { ^ ( string_substr lc 0 k ) } {}
        = units + units w
        = k + k 1
    }
    ^ lc
}

// /api/v1/search answered from the catalog — the registry's own match
// (registry/src/index.ts handleSearch): the term, literally (`%`, `_` and
// `\` escaped), in the name, the description or the symbol index,
// ASCII-case-insensitively; in name order; at most 50 rows; each with
// the symbols the term occurs in (at most 12). Under the lock.
@ __ms_cat_search_locked s term → ( Vec u ) {
    : String q ( __ms_cat_query term )
    : s qs ( string_data q )
    : Json rows ( json_arr_new )
    : MsCatalog cat ( vec_at [MsCatalog] g_ms_cat 0 )
    : i n ( vec_len [MsPkg] . cat pkgs )
    : ~ i k 0
    : ~ i kept 0
    ~ & < k n < kept 50 {
        : MsPkg pk ( vec_at [MsPkg] . cat pkgs k )
        ? | | ( __ms_has_sub ( string_data . pk lname ) qs ) ( __ms_has_sub ( string_data . pk ldesc ) qs ) ( __ms_has_sub ( string_data . pk lsyms ) qs ) {
            : Json row ( json_obj_new )
            : b _a ( json_obj_set row `name` ( json_str_lit ( string_data . pk name ) ) )
            : b _b ( json_obj_set row `version` ? . pk has_version ( json_str_lit ( string_data . pk version ) ) ( json_null ) )
            : b _c ( json_obj_set row `description` ( json_str_lit ( string_data . pk desc ) ) )
            : Json ms ( json_arr_new )
            ? > ( string_len q ) 0 {
                // symbols.split(/\s+/), the ones whose lower case holds q.
                : i sn ( string_len . pk syms )
                : ~ i a 0
                : ~ i got 0
                ~ & <= a sn < got 12 {
                    : ~ i b a
                    ~ & < b sn ! ( __ms_is_ws ( string_get . pk syms b ) ) { = b + b 1 }
                    // [a, b) is one symbol ("" at a leading run of space).
                    : String one ( string_substr . pk lsyms a - b a )
                    ? >= ( nurl_str_find ( string_data one ) qs ) 0 {
                        : b _m ( json_arr_push ms ( json_str_lit ( string_data ( string_substr . pk syms a - b a ) ) ) )
                        = got + got 1
                    } {}
                    ? >= b sn { = a + sn 1 } {
                        ~ & < b sn ( __ms_is_ws ( string_get . pk syms b ) ) { = b + b 1 }
                        = a b
                    }
                }
            } {}
            : b _d ( json_obj_set row `matched_symbols` ms )
            : b _p ( json_arr_push rows row )
            = kept + kept 1
        } {}
        = k + k 1
    }
    : Json out ( json_obj_new )
    : b _s ( json_obj_set out `results` rows )
    : String txt ( json_stringify out )
    ^ ( bytes_from_str ( string_data txt ) )
}

@ __ms_is_ws i c → b { ^ | | | | == c 32 == c 9 == c 10 == c 13 | == c 11 == c 12 }

// Does `hay` contain `needle` (both already lower-case)?
@ __ms_has_sub s hay s needle → b {
    ^ >= ( nurl_str_find hay needle ) 0
}

// The body of the registry's /api/v1/search answer for `term`: from the
// catalog when it is held, else from the registry (through the cache).
@ __ms_reg_search s regbase s term → ?( Vec u ) {
    ? g_ms_cache_on {
        : String curl ( __ms_catalog_url regbase )
        ( mutex_lock g_ms_cache_mu )
        = g_ms_cat_used T
        ? ( __ms_cat_fresh_locked ( string_data curl ) ( now_ms ) ) {
            : ( Vec u ) body ( __ms_cat_search_locked term )
            ( mutex_unlock g_ms_cache_mu )
            ^ @ ?( Vec u ) { T body }
        } {}
        ( mutex_unlock g_ms_cache_mu )
    } {}
    : String url ( __ms_search_url regbase term )
    ^ ( __ms_reg_get ( string_data url ) )
}

// Warm the cache with the registry's answer for each of the first `max`
// terms that has at least `minlen` bytes — the terms the caller then looks
// up, one by one — fetched at once, on a thread each,
// so a query that looks several terms up waits one round trip (most of
// it the TLS handshake) instead of one per term. The callers then read
// every answer from the cache in order, exactly as before. Without the
// cache (msearch_cache_init not called) there is nowhere to put the
// answers, and this does nothing.
@ __ms_reg_prefetch s regbase ( Vec String ) terms i max i minlen → v {
    ? ! g_ms_cache_on { ^ } {}
    ? ( __ms_cat_held regbase ) { ^ } {}
    : ( Vec String ) urls ( vec_new [String] )
    : i tn ( vec_len [String] terms )
    : ~ i k 0
    ~ & < k tn < k max {
        : s term ( string_data ( vec_at [String] terms k ) )
        ? >= ( nurl_str_len term ) minlen { ( vec_push [String] urls ( __ms_search_url regbase term ) ) } {}
        = k + k 1
    }
    : i n ( vec_len [String] urls )
    ? < n 2 { ^ } {}
    : ( Arc ( Vec String ) ) shared ( arc_new [( Vec String )] urls )
    : ( Vec b ) _got ( par_map_index [b] n n \ i j → b {
        ^ ?? ( __ms_reg_get ( string_data ( vec_at [String] ( arc_get [( Vec String )] shared ) j ) ) ) { T _ → T F → F }
    } )
}

// The registry to search: $NURL_REGISTRY, else the public default.

// The longest prefix of `d` at most `n` bytes that ends on a character
// boundary: a description cut inside a multi-byte character (the registry's
// pitches are full of `—`) made the reply invalid UTF-8, and a JSON client
// rejected the whole tool result.
@ __mcp_utf8_cut s d i n → i {
    : ( Slice u ) d_v ( slice_of_str d )
    : ~ i k n
    ~ & > k 0 == 128 & ( slice_byte d_v k ) 192 { = k - k 1 }
    ^ k
}

@ msearch_default_registry → String {
    ^ ( env_var_or `NURL_REGISTRY` `https://reg.nurl-lang.org/` )
}

// Lowercase an owned copy of a borrowed `s`.
@ __ms_lc s raw → String {
    : String tmp ( string_from raw )
    : String lc ( string_to_lower tmp )
    ^ lc
}

// Join `root` with `prefix`; when `prefix` is empty, returns a fresh
// copy of `root`. Factored out because inline ternary on a String
// return trips a codegen bug ("call @?" with String args).
@ __ms_join_or_root s root s prefix → String {
    ? > ( nurl_str_len prefix ) 0 { ^ ( path_join root prefix ) } {}
    ^ ( string_from root )
}

// Walk `root_dir` recursively. For every regular file whose name ends
// in `ext`, append { name: <rel>, path: <rel>, bytes: N } to `arr`.
// `rel` is the path relative to root_dir (POSIX-style, "/" separator).
// Subdirectories are entered if dir_list succeeds on them. Entries
// at each level are sorted alphabetically before walking, which gives
// a globally sorted output (top-level "foo.nu" comes before subdir
// "g/bar.nu" iff "foo.nu" < "g" lexicographically).
@ __ms_walk_ext Json arr s root_dir s rel_prefix s ext → v {
    ( __ms_walk_ext_sized arr root_dir rel_prefix ext T )
}

// …with `sized` F: names only, no `bytes` — a file's size costs an open,
// a seek and a close, and a caller resolving a name needs none of them.
@ __ms_walk_ext_sized Json arr s root_dir s rel_prefix s ext b sized → v {
    : String full ( __ms_join_or_root root_dir rel_prefix )
    : !( Vec String ) IoErr dr ( dir_list ( string_data full ) )
    ?? dr {
        T entries → {
            ( sort_by [String] entries \ String a String b → i {
                ^ ( nurl_str_cmp ( string_data a ) ( string_data b ) )
            } )
            : i n ( vec_len [String] entries )
            : ~ i i 0
            ~ < i n {
                ?? ( vec_get [String] entries i ) {
                    T name → {
                        : String child_rel ( __ms_join_or_root rel_prefix ( string_data name ) )
                        : String child_full ( path_join ( string_data full ) ( string_data name ) )
                        ? & ( string_ends_with name ext ) ! sized {
                            : Json o0 ( json_obj_new )
                            ( json_obj_set o0 `name` ( json_str_lit ( string_data child_rel ) ) )
                            ( json_obj_set o0 `path` ( json_str_lit ( string_data child_rel ) ) )
                            ( json_arr_push arr o0 )
                        } {}
                        ? & ( string_ends_with name ext ) sized {
                            : !i IoErr sz ( file_size ( string_data child_full ) )
                            ?? sz {
                                T bytes → {
                                    : Json o ( json_obj_new )
                                    ( json_obj_set o `name` ( json_str_lit ( string_data child_rel ) ) )
                                    ( json_obj_set o `path` ( json_str_lit ( string_data child_rel ) ) )
                                    ( json_obj_set o `bytes` ( json_int bytes ) )
                                    ( json_arr_push arr o )
                                }
                                F _ → {}
                            }
                        } {}
                        ? ! ( string_ends_with name ext ) {
                            // Try to recurse — if it's a directory, dir_list succeeds.
                            ( __ms_walk_ext_sized arr root_dir ( string_data child_rel ) ext sized )
                        } {}
                    }
                    F _ → {}
                }
                = i + i 1
            }
            : ~ i k 0
            ~ < k n {
                ?? ( vec_get [String] entries k ) { T fs → {} F _ → {} }
                = k + k 1
            }
        }
        F _ → {}
    }
}

// The .nu corpus walker every search path uses.
@ msearch_walk_nu_files Json arr s root_dir s rel_prefix → v {
    ( __ms_walk_ext arr root_dir rel_prefix `.nu` )
}

// The .md corpus walker behind nurl_docs.
@ msearch_walk_md_files Json arr s root_dir s rel_prefix → v {
    ( __ms_walk_ext arr root_dir rel_prefix `.md` )
}

// Render one stdlib module's doc surface; "" when unreadable.
@ __ms_api_render_module s stdlib_dir s rel → String {
    : String fp ( path_join stdlib_dir rel )
    : !( Vec u ) IoErr rd ( read_file_bytes ( string_data fp ) )
    ?? rd {
        T bytes → {
            : String src ( bytes_to_str bytes )
            : String md ( nurldoc_render ( string_data src ) rel )
            ^ md
        }
        F _ → ^ ( string_new )
    }
}

@ __ms_api_out_cap → i { ^ 28672 }

// AND-match every non-empty lowercase term against hay_lc.
@ __ms_api_terms_match String hay_lc ( Vec String ) terms → b {
    : i n ( vec_len [String] terms )
    : ~ i k 0
    ~ < k n {
        ?? ( vec_get [String] terms k ) {
            T t → {
                ? & > ( string_len t ) 0 < ( nurl_str_find ( string_data hay_lc ) ( string_data t ) ) 0 { ^ F } {}
            }
            F _ → {}
        }
        = k + k 1
    }
    ^ T
}

// Match one rendered module's "### "-delimited declaration blocks and
// append hits to `out`. ctr = [matched, emitted].
@ __ms_api_match_blocks String md s rel ( Vec String ) terms String out ( Vec i ) ctr → v {
    : ( Vec String ) parts ( string_split md `\n### ` )
    : i np ( vec_len [String] parts )
    : ~ i k 1  // part 0 = title + module header, not a declaration block
    ~ < k np {
        ?? ( vec_get [String] parts k ) {
            T blk → {
                : String hay ( string_with_cap + ( string_len blk ) 64 )
                ( string_push_str hay rel )
                ( string_push_char hay 32 )
                ( string_push_str hay ( string_data blk ) )
                : String hay_lc ( string_to_lower hay )
                ? ( __ms_api_terms_match hay_lc terms ) {
                    : i matched ?? ( vec_get [i] ctr 0 ) { T v → v F _ → 0 }
                    ( vec_set [i] ctr 0 + matched 1 )
                    ? < ( string_len out ) ( __ms_api_out_cap ) {
                        // Block body, trimmed to keep many hits in view.
                        ( string_push_str out rel )
                        ( string_push_str out ` › ` )
                        : i bn ( string_len blk )
                        : s raw ( string_data blk )
                        : i keep ? > bn 700 ( __mcp_utf8_cut raw 700 ) bn
                        : ~ i j 0
                        ~ < j keep {
                            ( string_push_char out ( nurl_str_at raw bn j ) )
                            = j + j 1
                        }
                        ? > bn keep { ( string_push_str out `…` ) } {}
                        ( string_push_str out `\n\n` )
                        : i emitted ?? ( vec_get [i] ctr 1 ) { T v → v F _ → 0 }
                        ( vec_set [i] ctr 1 + emitted 1 )
                    } {}
                } {}
            }
            F _ → {}
        }
        = k + k 1
    }
}

// List matching examples as `examples/<rel> — <header blurb>`. Returns
// the number shown (≤ 15).
@ __ms_api_fallback_examples s examples_dir ( Vec String ) terms String out → i {
    : String dir ( string_from examples_dir )
    : Json files ( json_arr_new )
    ( msearch_walk_nu_files files ( string_data dir ) `` )
    : i nf ( json_arr_len files )
    : ~ i shown 0
    : ~ i k 0
    ~ & < k nf < shown 15 {
        ?? ( json_arr_get files k ) {
            T fo → {
                : ~ s rel ``
                ?? ( json_obj_get fo `path` ) {
                    T pj → { ? ( json_is_str pj ) { = rel ( json_as_str pj ) } {} }
                    F _ → {}
                }
                ? > ( nurl_str_len rel ) 0 {
                    : String fp ( path_join ( string_data dir ) rel )
                    : !( Vec u ) IoErr rd ( read_file_bytes ( string_data fp ) )
                    ?? rd {
                        T bytes → {
                            : String src ( bytes_to_str bytes )
                            : String hay ( string_with_cap + ( string_len src ) 64 )
                            ( string_push_str hay rel )
                            ( string_push_char hay 32 )
                            ( string_push_str hay ( string_data src ) )
                            : String hay_lc ( string_to_lower hay )
                            ? ( __ms_api_terms_match hay_lc terms ) {
                                ? == shown 0 { ( string_push_str out `Examples containing every term:\n` ) } {}
                                ( string_push_str out `  examples/` )
                                ( string_push_str out rel )
                                // Blurb: the file's first `//` header line.
                                : s sraw ( string_data src )
                                : ( Slice u ) sraw_v ( slice_of_str sraw )
                                ? & >= ( string_len src ) 2 & == ( slice_byte sraw_v 0 ) 47 == ( slice_byte sraw_v 1 ) 47 {
                                    : ~ i b 2
                                    ~ & < b ( string_len src ) | == ( slice_byte sraw_v b ) 47 == ( slice_byte sraw_v b ) 32 { = b + b 1 }
                                    ( string_push_str out ` — ` )
                                    : ~ i e b
                                    ~ & & < e ( string_len src ) < - e b 100 != ( slice_byte sraw_v e ) 10 { = e + e 1 }
                                    : ~ i j b
                                    ~ < j e {
                                        ( string_push_char out ( slice_byte sraw_v j ) )
                                        = j + j 1
                                    }
                                } {}
                                ( string_push_char out 10 )
                                = shown + shown 1
                            } {}
                        }
                        F _ → {}
                    }
                } {}
            }
            F _ → {}
        }
        = k + k 1
    }
    ^ shown
}

// Registry search per term (≤ 3 terms), de-duplicated by package name.
// Returns the number of packages listed.
@ __ms_api_fallback_packages s regbase ( Vec String ) terms String out → i {
    ( __ms_reg_prefetch regbase terms 3 1 )
    : ( Vec String ) seen ( vec_new [String] )
    : ~ i shown 0
    : i tn ( vec_len [String] terms )
    : ~ i tk 0
    ~ & < tk tn < tk 3 {
        ?? ( vec_get [String] terms tk ) {
            T t → {
                ? > ( string_len t ) 0 {
                    ?? ( __ms_reg_search regbase ( string_data t ) ) {
                        T resp_bytes → {
                            : String resp_body ( bytes_to_str resp_bytes )
                            ?? ( json_parse ( string_data resp_body ) ) {
                                T root → {
                                    ?? ( json_obj_get root `results` ) {
                                        T arr → {
                                            : i n ( json_arr_len arr )
                                            : ~ i k 0
                                            ~ < k n {
                                                ?? ( json_arr_get arr k ) {
                                                    T o → {
                                                        : ~ s nm ``
                                                        ?? ( json_obj_get o `name` ) {
                                                            T nj → { ? ( json_is_str nj ) { = nm ( json_as_str nj ) } {} }
                                                            F _ → {}
                                                        }
                                                        ? & > ( nurl_str_len nm ) 0 ! ( __ms_has_str seen nm ) {
                                                            ( vec_push [String] seen ( string_from nm ) )
                                                            ? == shown 0 { ( string_push_str out `Registry packages matching (name/description):\n` ) } {}
                                                            ( string_push_str out `  package ` )
                                                            ( string_push_str out nm )
                                                            ?? ( json_obj_get o `version` ) {
                                                                T vj → {
                                                                    ? ( json_is_str vj ) {
                                                                        ( string_push_char out 32 )
                                                                        ( string_push_str out ( json_as_str vj ) )
                                                                    } {}
                                                                }
                                                                F _ → {}
                                                            }
                                                            ?? ( json_obj_get o `description` ) {
                                                                T dj → {
                                                                    ? ( json_is_str dj ) {
                                                                        : s d ( json_as_str dj )
                                                                        : i dn ( nurl_str_len d )
                                                                        ? > dn 0 {
                                                                            ( string_push_str out ` — ` )
                                                                            : ~ i keep ? > dn 160 ( __mcp_utf8_cut d 160 ) dn
                                                                            : ~ i j 0
                                                                            ~ < j keep {
                                                                                : i c ( nurl_str_at d dn j )
                                                                                ( string_push_char out ? == c 10 32 c )
                                                                                = j + j 1
                                                                            }
                                                                            ? > dn 160 { ( string_push_str out `…` ) } {}
                                                                        } {}
                                                                    } {}
                                                                }
                                                                F _ → {}
                                                            }
                                                            ( string_push_char out 10 )
                                                            ( __ms_push_reg_next out nm o )
                                                            = shown + shown 1
                                                        } {}
                                                    }
                                                    F _ → {}
                                                }
                                                = k + k 1
                                            }
                                        }
                                        F _ → {}
                                    }
                                }
                                F _ → {}
                            }
                        }
                        F _ → {}
                    }
                } {}
            }
            F _ → {}
        }
        = tk + tk 1
    }
    ^ shown
}

// Exact-name registry note: when a query TERM is itself a package name,
// say so in one footer line — regardless of how many stdlib declarations
// matched. "http" returns 385 declarations; the fact that a package
// named http exists (and what it IS) must not drown under them.
@ __ms_api_exact_pkg_note s regbase ( Vec String ) terms String out → v {
    ( __ms_reg_prefetch regbase terms 2 2 )
    : i tn ( vec_len [String] terms )
    : ~ i tk 0
    ~ & < tk tn < tk 2 {
        ?? ( vec_get [String] terms tk ) {
            T t → {
                ? >= ( string_len t ) 2 {
                    ?? ( __ms_reg_search regbase ( string_data t ) ) {
                        T resp_bytes → {
                            : String resp_body ( bytes_to_str resp_bytes )
                            ?? ( json_parse ( string_data resp_body ) ) {
                                T root → {
                                    ?? ( json_obj_get root `results` ) {
                                        T arr → {
                                            : i n ( json_arr_len arr )
                                            : ~ i k 0
                                            ~ < k n {
                                                ?? ( json_arr_get arr k ) {
                                                    T o → {
                                                        : ~ s nm ``
                                                        ?? ( json_obj_get o `name` ) {
                                                            T nj → { ? ( json_is_str nj ) { = nm ( json_as_str nj ) } {} }
                                                            F _ → {}
                                                        }
                                                        ? != 0 ( nurl_str_eq nm ( string_data t ) ) {
                                                            ( string_push_str out `\nNote: the registry has a package named '` )
                                                            ( string_push_str out nm )
                                                            ( string_push_str out `'` )
                                                            ?? ( json_obj_get o `description` ) {
                                                                T dj → {
                                                                    ? ( json_is_str dj ) {
                                                                        : s d ( json_as_str dj )
                                                                        : i dn ( nurl_str_len d )
                                                                        ? > dn 0 {
                                                                            ( string_push_str out ` — ` )
                                                                            : ~ i keep ? > dn 200 ( __mcp_utf8_cut d 200 ) dn
                                                                            : ~ i j 0
                                                                            ~ < j keep {
                                                                                : i c ( nurl_str_at d dn j )
                                                                                ( string_push_char out ? == c 10 32 c )
                                                                                = j + j 1
                                                                            }
                                                                            ? > dn 200 { ( string_push_str out `…` ) } {}
                                                                        } {}
                                                                    } {}
                                                                }
                                                                F _ → {}
                                                            }
                                                            ( string_push_char out 10 )
                                                        } {}
                                                    }
                                                    F _ → {}
                                                }
                                                = k + k 1
                                            }
                                        }
                                        F _ → {}
                                    }
                                }
                                F _ → {}
                            }
                        }
                        F _ → {}
                    }
                } {}
            }
            F _ → {}
        }
        = tk + tk 1
    }
}

// The two lines an agent needs after a registry hit: how to depend on the
// package, and how to read its API surface (whose symbol names it cannot
// otherwise guess). `nm` is the already-known name; `o` carries the version.
@ __ms_push_reg_next String out s nm Json o → v {
    // Which of the package's symbols the query hit (registry symbol index) —
    // so a term the agent couldn't map to a package (e.g. 'gqa attention')
    // shows WHY 'nn' came back: it exports nn_gqa_attention.
    ?? ( json_obj_get o `matched_symbols` ) {
        T sa → {
            ? ( json_is_arr sa ) {
                : i sn ( json_arr_len sa )
                ? > sn 0 {
                    ( string_push_str out `    matched symbols: ` )
                    : ~ i si 0
                    ~ < si sn {
                        ?? ( json_arr_get sa si ) {
                            T sj → { ? ( json_is_str sj ) { ? > si 0 { ( string_push_char out 32 ) } {} ( string_push_str out ( json_as_str sj ) ) } {} }
                            F → {}
                        }
                        = si + si 1
                    }
                    ( string_push_char out 10 )
                } {}
            } {}
        }
        F → {}
    }
    ( string_push_str out `    add:  ` )
    ( string_push_str out nm )
    ( string_push_str out ` = "^` )
    : ~ b hasv F
    ?? ( json_obj_get o `version` ) {
        T vj → { ? ( json_is_str vj ) { ( string_push_str out ( json_as_str vj ) ) = hasv T } {} }
        F → {}
    }
    ? hasv {} { ( string_push_char out 42 ) }
    ( string_push_str out `"   ·   API: nurl_api package=` )
    ( string_push_str out nm )
    ( string_push_char out 10 )
}

// Registry package search: /api/v1/search matches name + description.
@ __ms_grep_packages s regbase s pattern String out → v {
    ?? ( __ms_reg_search regbase pattern ) {
        T resp_bytes → {
            : String resp_body ( bytes_to_str resp_bytes )
            : s body ( string_data resp_body )
            ?? ( json_parse body ) {
                T root → {
                    ?? ( json_obj_get root `results` ) {
                        T arr → {
                            : i n ( json_arr_len arr )
                            ? > n 0 { ( string_push_str out `\nRegistry packages matching (name/description):\n` ) } {}
                            : ~ i k 0
                            ~ < k n {
                                ?? ( json_arr_get arr k ) {
                                    T o → {
                                        : ~ s nm ``
                                        ?? ( json_obj_get o `name` ) {
                                            T nj → { ? ( json_is_str nj ) { = nm ( json_as_str nj ) } {} }
                                            F _ → {}
                                        }
                                        ( string_push_str out `  package ` )
                                        ( string_push_str out nm )
                                        ?? ( json_obj_get o `version` ) {
                                            T vj → {
                                                ? ( json_is_str vj ) {
                                                    ( string_push_char out 32 )
                                                    ( string_push_str out ( json_as_str vj ) )
                                                } {}
                                            }
                                            F _ → {}
                                        }
                                        ?? ( json_obj_get o `description` ) {
                                            T dj → {
                                                ? ( json_is_str dj ) {
                                                    ( string_push_str out ` — ` )
                                                    // First 200 bytes of the description.
                                                    : s d ( json_as_str dj )
                                                    : i dn ( nurl_str_len d )
                                                    : ~ i keep ? > dn 200 ( __mcp_utf8_cut d 200 ) dn
                                                    : ~ i j 0
                                                    ~ < j keep {
                                                        : i c ( nurl_str_at d dn j )
                                                        ( string_push_char out ? == c 10 32 c )
                                                        = j + j 1
                                                    }
                                                    ? > dn 200 { ( string_push_str out `…` ) } {}
                                                } {}
                                            }
                                            F _ → {}
                                        }
                                        ( string_push_char out 10 )
                                        ( __ms_push_reg_next out nm o )
                                    }
                                    F _ → {}
                                }
                                = k + k 1
                            }
                        }
                        F _ → {}
                    }
                }
                F _ → {}
            }
        }
        F _ → { ( string_push_str out `\n(registry search unavailable)\n` ) }
    }
}

// Borrow-safe contains for the dedupe list above.
@ __ms_has_str ( Vec String ) v s want → b {
    : i n ( vec_len [String] v )
    : ~ i k 0
    ~ < k n {
        ?? ( vec_get [String] v k ) {
            T e → {
                ? != 0 ( nurl_str_eq ( string_data e ) want ) { ^ T } {}
            }
            F _ → {}
        }
        = k + k 1
    }
    ^ F
}

@ __ms_grep_out_cap → i { ^ 24576 }

@ __ms_grep_file_hits_cap → i { ^ 8 }

@ __ms_grep_alpha i c → b {
    ? & >= c 97 <= c 122 { ^ T } {}
    ^ & >= c 65 <= c 90
}

// Classify one line against the pattern:
//   0 — no substring match at all
//   1 — at least one occurrence sits at word boundaries: the adjacent
//       bytes are not LETTERS (line edges qualify; digits, underscore
//       and punctuation all count as boundaries — `mcp` is clean in
//       `mcp_call`, `/mcp` and `mcp2`, but not in `memcpy` or `-mcpu`)
//   2 — substring occurrences only, every one inside a longer word
// Scans every occurrence: an early in-word hit must not mask a later
// boundary-clean one on the same line.
@ __ms_grep_line_class String line_lc String pat_lc → i {
    : s hay ( string_data line_lc )
    : s pat ( string_data pat_lc )
    ? < ( nurl_str_find hay pat ) 0 { ^ 0 } {}
    : i n ( string_len line_lc )
    : i m ( string_len pat_lc )
    ? | == m 0 > m n { ^ 2 } {}
    : ~ i k 0
    ~ <= k - n m {
        : ~ b hit T
        : ~ i j 0
        ~ & hit < j m {
            ? != ( nurl_str_at hay n + k j ) ( nurl_str_at pat m j ) { = hit F } {}
            = j + j 1
        }
        ? hit {
            : ~ b lb T
            ? > k 0 { = lb ! ( __ms_grep_alpha ( nurl_str_at hay n - k 1 ) ) } {}
            : ~ b rb T
            ? < + k m n { = rb ! ( __ms_grep_alpha ( nurl_str_at hay n + k m ) ) } {}
            ? & lb rb { ^ 1 } {}
        } {}
        = k + k 1
    }
    ^ 2
}

// Byte budgets: boundary-clean hits get the lion's share; in-word hits
// are usually noise for short patterns, so a small tail is enough to
// show they exist without drowning the signal.
@ __ms_grep_clean_cap → i { ^ 20480 }

@ __ms_grep_word_cap → i { ^ 4096 }

// Append one `<label>/<rel>:<ln>: <text>` hit line (200-byte trim).
@ __ms_grep_push_hit String buf s label s rel i lineno String line → v {
    ( string_push_str buf label )
    ( string_push_char buf 47 )
    ( string_push_str buf rel )
    ( string_push_char buf 58 )
    ( string_push_int buf lineno )
    ( string_push_str buf `: ` )
    : s lraw ( string_data line )
    : ( Slice u ) lraw_v ( slice_of_str lraw )
    : ~ i keep ( string_len line )
    ? > keep 200 { = keep ( __mcp_utf8_cut lraw 200 ) } {}
    : ~ i j 0
    ~ < j keep {
        : i c ( slice_byte lraw_v j )
        ( string_push_char buf ? == c 9 32 c )
        = j + j 1
    }
    ? > ( string_len line ) 200 { ( string_push_str buf `…` ) } {}
    ( string_push_char buf 10 )
}

// Grep one file into the two class buffers. word=T drops in-word lines
// entirely (they are still counted, so the header can say how many were
// filtered). ctr = [matched_clean, emitted_clean, matched_word,
// emitted_word]; per-file cap applies per class.
@ __ms_grep_one_file s root s rel s label String pat_lc b word String out_clean String out_word ( Vec i ) ctr → v {
    : String fp ( path_join root rel )
    : !( Vec u ) IoErr rd ( read_file_bytes ( string_data fp ) )
    ?? rd {
        T bytes → {
            : String src ( bytes_to_str bytes )
            : ( Vec String ) lines ( string_split src `\n` )
            : i nl ( vec_len [String] lines )
            : ~ i file_clean 0
            : ~ i file_word 0
            : ~ i li 0
            ~ < li nl {
                ?? ( vec_get [String] lines li ) {
                    T line → {
                        : String line_lc ( string_to_lower line )
                        : i cls ( __ms_grep_line_class line_lc pat_lc )
                        ? == cls 1 {
                            : i mc ?? ( vec_get [i] ctr 0 ) { T v → v F _ → 0 }
                            ( vec_set [i] ctr 0 + mc 1 )
                            ? & < file_clean ( __ms_grep_file_hits_cap ) < ( string_len out_clean ) ( __ms_grep_clean_cap ) {
                                ( __ms_grep_push_hit out_clean label rel + li 1 line )
                                = file_clean + file_clean 1
                                : i ec ?? ( vec_get [i] ctr 1 ) { T v → v F _ → 0 }
                                ( vec_set [i] ctr 1 + ec 1 )
                            } {}
                        } {}
                        ? == cls 2 {
                            : i mw ?? ( vec_get [i] ctr 2 ) { T v → v F _ → 0 }
                            ( vec_set [i] ctr 2 + mw 1 )
                            ? & & ! word < file_word ( __ms_grep_file_hits_cap ) < ( string_len out_word ) ( __ms_grep_word_cap ) {
                                ( __ms_grep_push_hit out_word label rel + li 1 line )
                                = file_word + file_word 1
                                : i ew ?? ( vec_get [i] ctr 3 ) { T v → v F _ → 0 }
                                ( vec_set [i] ctr 3 + ew 1 )
                            } {}
                        } {}
                    }
                    F _ → {}
                }
                = li + li 1
            }
            ? >= file_clean ( __ms_grep_file_hits_cap ) {
                ( string_push_str out_clean `  (…more hits in ` )
                ( string_push_str out_clean rel )
                ( string_push_str out_clean ` capped)\n` )
            } {}
            ? >= file_word ( __ms_grep_file_hits_cap ) {
                ( string_push_str out_word `  (…more hits in ` )
                ( string_push_str out_word rel )
                ( string_push_str out_word ` capped)\n` )
            } {}
        }
        F _ → {}
    }
}

// Grep one corpus directory (recursively, .nu files).
@ __ms_grep_corpus s root s label String pat_lc b word String out_clean String out_word ( Vec i ) ctr → v {
    : Json files ( json_arr_new )
    ( msearch_walk_nu_files files root `` )
    : i nf ( json_arr_len files )
    : ~ i k 0
    ~ < k nf {
        ? < ( string_len out_clean ) ( __ms_grep_clean_cap ) {
            ?? ( json_arr_get files k ) {
                T fo → {
                    ?? ( json_obj_get fo `path` ) {
                        T pj → {
                            ? ( json_is_str pj ) {
                                ( __ms_grep_one_file root ( json_as_str pj ) label pat_lc word out_clean out_word ctr )
                            } {}
                        }
                        F _ → {}
                    }
                }
                F _ → {}
            }
        } {}
        = k + k 1
    }
}

// ── nurl_api: OR widening when every term together matches nothing ──
//
// A model that asks for "string builder append" or "vec_push new
// string_new" is naming a CONCEPT, not a conjunction any single
// declaration satisfies — and the AND search answers 0. Jumping
// straight from there to examples + registry throws away the fact that
// the stdlib does have string_push_str and vec_push; it just never has
// them in one declaration.
//
// So before widening the corpus, widen the OPERATOR: re-run the same
// terms as an OR over the same declaration blocks — but counting only
// WHOLE-word occurrences (the adjacent byte must not be a letter, so
// `string` hits string_push_str, string_new and `a string`, and misses
// substring), and rank each block by how much of the query it covers —
// see __ms_or_score2 for the weighting. That floats vec_push and
// string_new to the top of a three-term query instead of burying them
// under the ~200 declarations that merely say `new`.

// How many blocks the OR pass shows. Small on purpose: the point is the
// two or three declarations the model actually meant, not a corpus dump.
@ __ms_api_or_cap → i { ^ 12 }

// Terms shorter than this are dropped from the OR pass — a one-letter
// whole word matches half the corpus and tells the model nothing.
@ __ms_or_min_term → i { ^ 2 }

@ __ms_or_usable_terms ( Vec String ) terms → i {
    : i n ( vec_len [String] terms )
    : ~ i c 0
    : ~ i k 0
    ~ < k n {
        ?? ( vec_get [String] terms k ) {
            T t → { ? >= ( string_len t ) ( __ms_or_min_term ) { = c + c 1 } {} }
            F _ → {}
        }
        = k + k 1
    }
    ^ c
}

// Whole-word occurrences of `pat` in `hay` (both already lowercase) —
// the counting twin of __ms_grep_line_class, same boundary rule.
@ __ms_word_occ s hay s pat → i {
    : i n ( nurl_str_len hay )
    : i m ( nurl_str_len pat )
    ? | == m 0 > m n { ^ 0 } {}
    : ( Slice u ) hv ( slice_of_str hay )
    : ( Slice u ) pv ( slice_of_str pat )
    : ~ i cnt 0
    : ~ i k 0
    // libc's memmem finds each candidate; only the boundary test is ours.
    ~ <= k - n m {
        : i at ( slice_find_bytes hv k pv )
        ? < at 0 { ^ cnt } {}
        : ~ b lb T
        ? > at 0 { = lb ! ( __ms_grep_alpha ( slice_byte hv - at 1 ) ) } {}
        : ~ b rb T
        ? < + at m n { = rb ! ( __ms_grep_alpha ( slice_byte hv + at m ) ) } {}
        ? & lb rb { = cnt + cnt 1 } {}
        = k + at 1
    }
    ^ cnt
}

// Coverage score for one declaration, packed into a single sortable i:
//
//   coverage: Σ length of the distinct terms found  × 100000
//   the same sum restricted to `sig_lc`             ×   1000
//   total occurrences (clamped to 999)                        tiebreak
//
// Terms are weighted by LENGTH, not counted: `new` is three characters
// that half the stdlib constructors contain, `vec_push` is eight that
// name one function, and a ranking that scores them equally buries the
// exact hit under the generic ones. `sig_lc` — module path + the
// declaration's signature line — then separates a term in the NAME from
// a term in the prose, so "string builder append" reaches
// string_push_bytes before the ArgParser struct, which wins on raw
// repetition alone (its body says String eight times).
//
// `stats` (≥ 1 element) receives the distinct-term count at [0] for the
// "[2/3 terms]" label. Pass "" as sig_lc for a plain any-term test.
// Returns 0 ⇔ no term occurs at all.
@ __ms_or_score2 s sig_lc s hay_lc ( Vec String ) terms ( Vec i ) stats → i {
    : i n ( vec_len [String] terms )
    : ~ i hits 0
    : ~ i cov 0
    : ~ i sig_cov 0
    : ~ i total 0
    : ~ i k 0
    ~ < k n {
        ?? ( vec_get [String] terms k ) {
            T t → {
                : i tl ( string_len t )
                ? >= tl ( __ms_or_min_term ) {
                    : i c ( __ms_word_occ hay_lc ( string_data t ) )
                    ? > c 0 {
                        = hits + hits 1
                        = cov + cov tl
                        = total + total c
                    } {}
                    ? > ( nurl_str_len sig_lc ) 0 {
                        ? > ( __ms_word_occ sig_lc ( string_data t ) ) 0 { = sig_cov + sig_cov tl } {}
                    } {}
                } {}
            }
            F _ → {}
        }
        = k + k 1
    }
    ( vec_set [i] stats 0 hits )
    ? == hits 0 { ^ 0 } {}
    ^ + + * cov 100000 * sig_cov 1000 ? > total 999 999 total
}

// Keep the `cap` highest-scoring snippets, best first. `scores`/`texts`
// stay parallel and sorted descending; a snippet that cannot make the
// cut is simply not copied.
@ __ms_topk_push ( Vec i ) scores ( Vec String ) texts i cap i score s text → v {
    : i n ( vec_len [i] scores )
    : ~ i pos n
    : ~ i k 0
    ~ < k n {
        ?? ( vec_get [i] scores k ) {
            T sv → { ? & == pos n > score sv { = pos k } {} }
            F _ → {}
        }
        = k + k 1
    }
    ? | < n cap < pos cap {
        ( vec_insert [i] scores pos score )
        ( vec_insert [String] texts pos ( string_from text ) )
        ? > ( vec_len [i] scores ) cap {
            ( vec_remove [i] scores cap )
            ?? ( vec_remove [String] texts cap ) { T old → {} F _ → {} }
        } {}
    } {}
}

// Score one rendered module's declaration blocks against the OR terms
// and offer each hit to the top-K. ctr = [matched].
@ __ms_or_match_blocks String md s rel ( Vec String ) terms i nterms ( Vec i ) scores ( Vec String ) texts ( Vec i ) ctr ( Vec i ) stats → v {
    : ( Vec String ) parts ( string_split md `\n### ` )
    : i np ( vec_len [String] parts )
    : ~ i k 1  // part 0 = title + module header, not a declaration block
    ~ < k np {
        ?? ( vec_get [String] parts k ) {
            T blk → {
                : String hay ( string_with_cap + ( string_len blk ) 64 )
                ( string_push_str hay rel )
                ( string_push_char hay 32 )
                ( string_push_str hay ( string_data blk ) )
                : String hay_lc ( string_to_lower hay )
                // The signature haystack: module path + the block's first
                // line, which nurldoc renders as the declaration itself.
                : String sig ( string_with_cap 160 )
                ( string_push_str sig rel )
                ( string_push_char sig 32 )
                : s braw ( string_data blk )
                : i bl ( string_len blk )
                : ~ i si 0
                ~ & < si bl != ( nurl_str_at braw bl si ) 10 {
                    ( string_push_char sig ( nurl_str_at braw bl si ) )
                    = si + si 1
                }
                : String sig_lc ( string_to_lower sig )
                : i sc ( __ms_or_score2 ( string_data sig_lc ) ( string_data hay_lc ) terms stats )
                ? > sc 0 {
                    : i m ?? ( vec_get [i] ctr 0 ) { T v → v F _ → 0 }
                    ( vec_set [i] ctr 0 + m 1 )
                    : String snip ( string_with_cap 640 )
                    ( string_push_str snip rel )
                    ( string_push_str snip ` [` )
                    ( string_push_int snip ?? ( vec_get [i] stats 0 ) { T v → v F _ → 0 } )
                    ( string_push_char snip 47 )
                    ( string_push_int snip nterms )
                    ( string_push_str snip ` terms] › ` )
                    : i bn ( string_len blk )
                    : s raw ( string_data blk )
                    : i keep ? > bn 500 ( __mcp_utf8_cut raw 500 ) bn
                    : ~ i j 0
                    ~ < j keep {
                        ( string_push_char snip ( nurl_str_at raw bl j ) )
                        = j + j 1
                    }
                    ? > bn keep { ( string_push_str snip `…` ) } {}
                    ( __ms_topk_push scores texts ( __ms_api_or_cap ) sc ( string_data snip ) )
                } {}
            }
            F _ → {}
        }
        = k + k 1
    }
}

// Run the OR pass over every module under stdlib_dir, append the ranked
// hits to `out`, and return how many declarations matched at least one
// term (0 ⇒ nothing found; the caller falls through to the corpus
// widening exactly as before).
@ __ms_api_or_widen s stdlib_dir ( Vec String ) terms String out → i {
    : i nterms ( __ms_or_usable_terms terms )
    ? < nterms 2 { ^ 0 } {}
    : ( Vec i ) scores ( vec_new [i] )
    : ( Vec String ) texts ( vec_new [String] )
    : ( Vec i ) ctr ( vec_new [i] )
    ( vec_push [i] ctr 0 )
    : ( Vec i ) stats ( vec_new [i] )
    ( vec_push [i] stats 0 )
    : String dir ( string_from stdlib_dir )
    : Json files ( json_arr_new )
    ( msearch_walk_nu_files files ( string_data dir ) `` )
    : i nf ( json_arr_len files )
    : ~ i k 0
    ~ < k nf {
        ?? ( json_arr_get files k ) {
            T fo → {
                : ~ s rel ``
                ?? ( json_obj_get fo `path` ) {
                    T pj → { ? ( json_is_str pj ) { = rel ( json_as_str pj ) } {} }
                    F _ → {}
                }
                ? > ( nurl_str_len rel ) 0 {
                    : String fp ( path_join ( string_data dir ) rel )
                    : !( Vec u ) IoErr rd ( read_file_bytes ( string_data fp ) )
                    ?? rd {
                        T bytes → {
                            : String src ( bytes_to_str bytes )
                            // Same raw-source pre-filter as the AND pass,
                            // ORed: render only modules that can contribute.
                            : String pre ( string_with_cap + ( string_len src ) 64 )
                            ( string_push_str pre rel )
                            ( string_push_char pre 32 )
                            ( string_push_str pre ( string_data src ) )
                            : String pre_lc ( string_to_lower pre )
                            ? > ( __ms_or_score2 `` ( string_data pre_lc ) terms stats ) 0 {
                                : String md ( nurldoc_render ( string_data src ) rel )
                                ( __ms_or_match_blocks md rel terms nterms scores texts ctr stats )
                            } {}
                        }
                        F _ → {}
                    }
                } {}
            }
            F _ → {}
        }
        = k + k 1
    }

    : i matched ?? ( vec_get [i] ctr 0 ) { T v → v F _ → 0 }
    : i shown ( vec_len [String] texts )
    ? > shown 0 {
        ( string_push_str out `No declaration contains every term. Nearest declarations matching ANY term as a whole word, ranked by how much of the query they cover — a longer, more specific term counts for more than a short common one, and a term in the declaration's own name counts for more than one in its prose:\n\n` )
        : ~ i j 0
        ~ < j shown {
            ?? ( vec_get [String] texts j ) {
                T t → {
                    ( string_push_str out ( string_data t ) )
                    ( string_push_str out `\n\n` )
                }
                F _ → {}
            }
            = j + j 1
        }
        ? > matched shown {
            ( string_push_str out `(` )
            ( string_push_int out matched )
            ( string_push_str out ` declarations match at least one term; the ` )
            ( string_push_int out shown )
            ( string_push_str out ` with the best coverage are above. Search one of the terms alone for the rest, or read a module with 'module'.)\n` )
        } {}
    } {}
    ^ matched
}

// Does `td` (a lowercase query term) exactly name the module whose
// lowercase relative path is rel_lc? Accepted spellings: the full path
// ('ext/csv.nu'), the path without '.nu' ('ext/csv'), the basename
// ('csv.nu'), and the bare stem ('csv').
@ __ms_term_names_module s td String rel_lc String stem String base String bstem → b {
    ? != 0 ( nurl_str_eq td ( string_data rel_lc ) ) { ^ T } {}
    ? != 0 ( nurl_str_eq td ( string_data stem ) ) { ^ T } {}
    ? != 0 ( nurl_str_eq td ( string_data base ) ) { ^ T } {}
    ? != 0 ( nurl_str_eq td ( string_data bstem ) ) { ^ T } {}
    ^ F
}

// The exact-module pass a 0-hit query earns BEFORE any fuzzy widening:
// each term is compared against every stdlib module's name (the
// spellings __ms_term_names_module accepts). An agent that queries
// "csv json string" wants ext/csv.nu's API surface, not an OR-ranked
// declaration list. Modules are emitted WHOLE or not at all — a partial
// module reads as the complete one, and an agent must never conclude a
// function is missing because a byte cap cut it off. What the cap
// excludes is listed by name for a follow-up module= call, and terms
// that named NO module are listed as not-searched-here so their
// concepts don't silently vanish from the reply. Returns how many
// modules a term named (0 ⇒ the caller falls through to the OR pass
// as before), and pushes the number of terms that named NO module into
// `miss_out` — the caller runs the OR pass for those rather than
// leaving them unanswered. Listing a term as "not searched" is an
// admission the reply is incomplete; filling the gap is better than
// admitting it.
@ __ms_api_exact_modules s stdlib_dir ( Vec String ) terms String out ( Vec i ) miss_out → i {
    : Json files ( json_arr_new )
    ( msearch_walk_nu_files files stdlib_dir `` )
    : i nf ( json_arr_len files )
    : i tn ( vec_len [String] terms )
    : ( Vec String ) rels ( vec_new [String] )
    : ( Vec String ) hits ( vec_new [String] )
    : ( Vec String ) misses ( vec_new [String] )
    // Terms outer, files inner: the reply lists modules in QUERY order
    // ("csv json …" leads with ext/csv.nu), deduplicated by rel path.
    : ~ i tk 0
    ~ < tk tn {
        ?? ( vec_get [String] terms tk ) {
            T t → {
                ? > ( string_len t ) 0 {
                    : ~ b tmatched F
                    : ~ i k 0
                    ~ < k nf {
                        ?? ( json_arr_get files k ) {
                            T fo → {
                                : ~ s rel ``
                                ?? ( json_obj_get fo `path` ) {
                                    T pj → { ? ( json_is_str pj ) { = rel ( json_as_str pj ) } {} }
                                    F _ → {}
                                }
                                ? > ( nurl_str_len rel ) 3 {
                                    : String rel_lc ( __ms_lc rel )
                                    : String stem ( string_substr rel_lc 0 - ( string_len rel_lc ) 3 )
                                    : String base ( __ms_basename ( string_data rel_lc ) )
                                    : String bstem ( string_substr base 0 - ( string_len base ) 3 )
                                    ? ( __ms_term_names_module ( string_data t ) rel_lc stem base bstem ) {
                                        = tmatched T
                                        ? ! ( __ms_has_str rels rel ) {
                                            ( vec_push [String] rels ( string_from rel ) )
                                            ( vec_push [String] hits ( string_from ( string_data t ) ) )
                                        } {}
                                    } {}
                                } {}
                            }
                            F _ → {}
                        }
                        = k + k 1
                    }
                    ? ! tmatched { ( vec_push [String] misses ( string_from ( string_data t ) ) ) } {}
                } {}
            }
            F _ → {}
        }
        = tk + tk 1
    }

    : i n ( vec_len [String] rels )
    : i cap ( __ms_api_out_cap )
    : i base_len ( string_len out )
    ? > n 0 {
        ? == n 1 {
            ( string_push_str out `No declaration contains every term, but a term names a stdlib module exactly — its whole API surface:\n\n` )
        } {
            ( string_push_str out `No declaration contains every term, but ` )
            ( string_push_int out n )
            ( string_push_str out ` terms name stdlib modules exactly — their API surfaces:\n\n` )
        }
        // Whole modules only. A surface that would overflow the cap is
        // deferred to a one-line module= pointer instead of being cut
        // mid-module — a partial surface reads as the complete one.
        : String defer ( string_with_cap 256 )
        : ~ i j 0
        ~ < j n {
            : ~ s relj ``
            ?? ( vec_get [String] rels j ) { T r → = relj ( string_data r ) F _ → {} }
            : ~ s tj ``
            ?? ( vec_get [String] hits j ) { T h → = tj ( string_data h ) F _ → {} }
            ? > ( nurl_str_len relj ) 0 {
                : String md ( __ms_api_render_module stdlib_dir relj )
                : i add + ( string_len md ) + ( nurl_str_len relj ) 64
                ? & > ( string_len md ) 0 >= cap + - ( string_len out ) base_len add {
                    ( string_push_str out `── ` )
                    ( string_push_str out relj )
                    ( string_push_str out ` (term '` )
                    ( string_push_str out tj )
                    ( string_push_str out `') ──\n` )
                    ( string_push_str out ( string_data md ) )
                    ( string_push_char out 10 )
                } {
                    ( string_push_str defer `  ` )
                    ( string_push_str defer relj )
                    ( string_push_str defer ` (term '` )
                    ( string_push_str defer tj )
                    ( string_push_str defer `') — read it with module='` )
                    ( string_push_str defer relj )
                    ( string_push_str defer `'.\n` )
                }
            } {}
            = j + j 1
        }
        ? > ( string_len defer ) 0 {
            ( string_push_str out `Named by a term but did not fit in this reply — each is one module= call:\n` )
            ( string_push_str out ( string_data defer ) )
            ( string_push_char out 10 )
        } {}
        // Every remaining term was NOT searched here. Say so, or an
        // agent reads "vec sort string split lowercase contains" coming
        // back without lowercase as "lowercase does not exist".
        : i nm ( vec_len [String] misses )
        ? > nm 0 {
            ( string_push_str out `NOT searched in this reply: ` )
            : ~ i mi 0
            ~ < mi nm {
                ?? ( vec_get [String] misses mi ) {
                    T m → {
                        ? > mi 0 { ( string_push_str out `, ` ) } {}
                        ( string_push_char out 39 )
                        ( string_push_str out ( string_data m ) )
                        ( string_push_char out 39 )
                    }
                    F _ → {}
                }
                = mi + mi 1
            }
            ( string_push_str out ` — these name no module. The declarations matching them follow.\n` )
        } {}
    } {}
    ( vec_push [i] miss_out ( vec_len [String] misses ) )
    ^ n
}

// One module's API surface (nurldoc render, byte-capped with a note);
// "" when the module is unreadable/missing.
@ msearch_api_module s stdlib_dir s rel → String {
    : String md ( __ms_api_render_module stdlib_dir rel )
    ? == ( string_len md ) 0 { ^ md } {}
    ? > ( string_len md ) ( __ms_api_out_cap ) {
        : String cut ( string_substr md 0 ( __mcp_utf8_cut ( string_data md ) ( __ms_api_out_cap ) ) )
        ( string_push_str cut `\n… truncated — use nurl_read_stdlib for the full source.\n` )
        ^ cut
    } {}
    ^ md
}

// Declaration search over every module under stdlib_dir; terms are the
// query split on spaces and commas. Zero hits first try each term as an
// exact stdlib module NAME ('csv' → ext/csv.nu's API surface), then the
// whole-word OR pass, then widen to examples_dir ("" skips) and the
// registry (regbase "" skips); an exact package-name term is footnoted
// regardless of hit count. Returns the COMPLETE reply text.
@ msearch_api_query s stdlib_dir s examples_dir s regbase s query → String {
    : String q_lc ( __ms_lc query )
    // Agents separate terms with commas about as often as with spaces
    // ("csv,json") — treat both as term boundaries.
    : String q_norm ( string_replace q_lc `,` ` ` )
    : ( Vec String ) terms ( string_split q_norm ` ` )
    : String out ( string_with_cap 4096 )
    : ( Vec i ) ctr ( vec_new [i] )
    ( vec_push [i] ctr 0 ) ( vec_push [i] ctr 0 )

    : String dir ( string_from stdlib_dir )
    : Json files ( json_arr_new )
    ( msearch_walk_nu_files files ( string_data dir ) `` )
    : i nf ( json_arr_len files )
    : ~ i k 0
    ~ < k nf {
        ?? ( json_arr_get files k ) {
            T fo → {
                : ~ s rel ``
                ?? ( json_obj_get fo `path` ) {
                    T pj → { ? ( json_is_str pj ) { = rel ( json_as_str pj ) } {} }
                    F _ → {}
                }
                ? > ( nurl_str_len rel ) 0 {
                    // Cheap raw-source pre-filter: skip modules where the
                    // terms can't all occur (path counts as haystack too).
                    : String fp ( path_join ( string_data dir ) rel )
                    : !( Vec u ) IoErr rd ( read_file_bytes ( string_data fp ) )
                    ?? rd {
                        T bytes → {
                            : String src ( bytes_to_str bytes )
                            : String pre ( string_with_cap + ( string_len src ) 64 )
                            ( string_push_str pre rel )
                            ( string_push_char pre 32 )
                            ( string_push_str pre ( string_data src ) )
                            : String pre_lc ( string_to_lower pre )
                            ? ( __ms_api_terms_match pre_lc terms ) {
                                : String md ( nurldoc_render ( string_data src ) rel )
                                ( __ms_api_match_blocks md rel terms out ctr )
                            } {}
                        }
                        F _ → {}
                    }
                } {}
            }
            F _ → {}
        }
        = k + k 1
    }

    : i matched ?? ( vec_get [i] ctr 0 ) { T v → v F _ → 0 }
    : i emitted ?? ( vec_get [i] ctr 1 ) { T v → v F _ → 0 }
    : String hdr ( string_with_cap + ( string_len out ) 256 )
    ( string_push_int hdr matched )
    ( string_push_str hdr ` stdlib declaration(s) match '` )
    ( string_push_str hdr query )
    ( string_push_str hdr `'.\n\n` )
    ( string_push_str hdr ( string_data out ) )
    // `widened` = the corpus fallback ran and already listed registry
    // matches in full, so the one-line exact-name footer would repeat it.
    : ~ b widened F
    ? == matched 0 {
        // A term that exactly NAMES a stdlib module wins before any
        // fuzzy widening: "csv json string" means ext/csv.nu's API
        // surface, not an OR-ranked declaration list.
        : ( Vec i ) miss_ctr ( vec_new [i] )
        : i nm_n ( __ms_api_exact_modules stdlib_dir terms hdr miss_ctr )
        : i nm_missed ?? ( vec_get [i] miss_ctr 0 ) { T v → v F _ → 0 }
        // A module-name hit that explains the WHOLE query is the answer.
        // One that leaves terms over is half an answer: `hash map insert`
        // named std/hash.nu (cryptographic hashing) and stopped, while
        // std/hashmap.nu — the module the query is about — sat behind the
        // OR pass that never ran. So when terms are left over, run it too
        // and put both in the reply.
        ? & > nm_n 0 > nm_missed 0 {
            ( string_push_char hdr 10 )
            : i or_extra ( __ms_api_or_widen stdlib_dir terms hdr )
            ? == or_extra 0 {} {}
        } {}
        ? == nm_n 0 {
            // Widen the OPERATOR next: the same terms ORed, whole-word,
            // ranked by coverage. A multi-term concept query ("string builder
            // append") lands on real declarations here, and when it does the
            // corpus fallback stays out of the reply — the point of the pass
            // is fewer, better hits, not more of them.
            : i or_n ( __ms_api_or_widen stdlib_dir terms hdr )
            ? == or_n 0 {
                // Widen rather than shrug: the same terms against example files
                // and the package registry, in the same reply.
                = widened T
                ( string_push_str hdr `No stdlib declaration matches — widened the search:\n\n` )
                : ~ i ex_n 0
                ? > ( nurl_str_len examples_dir ) 0 { = ex_n ( __ms_api_fallback_examples examples_dir terms hdr ) } {}
                ? > ex_n 0 { ( string_push_char hdr 10 ) } {}
                : ~ i pk_n 0
                ? > ( nurl_str_len regbase ) 0 { = pk_n ( __ms_api_fallback_packages regbase terms hdr ) } {}
                ? == + ex_n pk_n 0 {
                    ( string_push_str hdr `Nothing in examples or the registry either — terms are AND-ed substrings; try fewer or shorter terms, or nurl_grep for raw line search.\n` )
                } {}
            } {}
        } {}
    } {}
    ? > matched emitted {
        ( string_push_str hdr `… ` )
        ( string_push_int hdr - matched emitted )
        ( string_push_str hdr ` more matching declarations omitted (byte cap) — narrow the query or read one module with 'module'.\n` )
    } {}
    // An exact package-name hit still deserves its one-line footer.
    ? & ! widened > ( nurl_str_len regbase ) 0 { ( __ms_api_exact_pkg_note regbase terms hdr ) } {}
    ^ hdr
}

// Ranked grep across up to three corpora ("" skips one) plus the
// registry (regbase "" skips). Returns the COMPLETE reply text.
@ msearch_grep s pattern b word s stdlib_dir s examples_dir s tests_dir s regbase → String {
    : String pat_lc ( __ms_lc pattern )
    : String out_clean ( string_with_cap 4096 )
    : String out_word ( string_with_cap 1024 )
    : ( Vec i ) ctr ( vec_new [i] )
    ( vec_push [i] ctr 0 ) ( vec_push [i] ctr 0 ) ( vec_push [i] ctr 0 ) ( vec_push [i] ctr 0 )
    ? > ( nurl_str_len stdlib_dir ) 0 { ( __ms_grep_corpus stdlib_dir `stdlib` pat_lc word out_clean out_word ctr ) } {}
    ? > ( nurl_str_len examples_dir ) 0 { ( __ms_grep_corpus examples_dir `examples` pat_lc word out_clean out_word ctr ) } {}
    ? > ( nurl_str_len tests_dir ) 0 { ( __ms_grep_corpus tests_dir `tests` pat_lc word out_clean out_word ctr ) } {}

    : i m_clean ?? ( vec_get [i] ctr 0 ) { T v → v F _ → 0 }
    : i e_clean ?? ( vec_get [i] ctr 1 ) { T v → v F _ → 0 }
    : i m_word ?? ( vec_get [i] ctr 2 ) { T v → v F _ → 0 }
    : i e_word ?? ( vec_get [i] ctr 3 ) { T v → v F _ → 0 }

    // Header + boundary-clean hits first, then the in-word tail (or the
    // filtered count when word=true) — for a short pattern like `mcp`
    // this puts the signal on top and the memcpy noise, clearly labeled,
    // at the bottom.
    : String hdr ( string_with_cap + + ( string_len out_clean ) ( string_len out_word ) 512 )
    ( string_push_int hdr m_clean )
    ( string_push_str hdr ` line(s) match '` )
    ( string_push_str hdr pattern )
    ( string_push_str hdr `' at word boundaries` )
    ? > m_word 0 {
        ( string_push_str hdr `, plus ` )
        ( string_push_int hdr m_word )
        ( string_push_str hdr ` inside longer words` )
    } {}
    ( string_push_str hdr ` (case-insensitive).\n\n` )
    ( string_push_str hdr ( string_data out_clean ) )
    ? & word > m_word 0 {
        ( string_push_str hdr `(word=true — ` )
        ( string_push_int hdr m_word )
        ( string_push_str hdr ` line(s) with only in-word matches filtered out)\n` )
    } {}
    ? & ! word > m_word 0 {
        ( string_push_str hdr `\n— matches inside longer words (substring only):\n` )
        ( string_push_str hdr ( string_data out_word ) )
    } {}
    ? > ( nurl_str_len regbase ) 0 { ( __ms_grep_packages regbase pattern hdr ) } {}
    : i omitted - + m_clean ? word 0 m_word + e_clean e_word
    ? > omitted 0 {
        ( string_push_str hdr `… ` )
        ( string_push_int hdr omitted )
        ( string_push_str hdr ` more matching lines omitted (per-file/total caps) — narrow the pattern or scope with 'where'.\n` )
    } {}
    ^ hdr
}

// ── Registry package API surface (item: nurl_api package=<name>) ───────

// <regbase>/pkgs/<name>/<name>-<version>.tar.gz
@ __ms_tarball_url s regbase s name s version → String {
    : String u ( string_with_cap 160 )
    ( string_push_str u regbase )
    ? != ( string_get u - ( string_len u ) 1 ) 47 { ( string_push_char u 47 ) } {}
    ( string_push_str u `pkgs/` )
    ( string_push_str u name )
    ( string_push_char u 47 )
    ( string_push_str u name )
    ( string_push_char u 45 )
    ( string_push_str u version )
    ( string_push_str u `.tar.gz` )
    ^ u
}

// The newest non-yanked version from /index/<name>.json, or "" when the
// package is unknown / the index is unreachable.
@ __ms_latest_version s regbase s name → String {
    : String u ( string_with_cap 128 )
    ( string_push_str u regbase )
    ? != ( string_get u - ( string_len u ) 1 ) 47 { ( string_push_char u 47 ) } {}
    ( string_push_str u `index/` )
    ( string_push_str u name )
    ( string_push_str u `.json` )
    : ~ String out ( string_new )
    ?? ( __ms_reg_get ( string_data u ) ) {
        T resp_bytes → {
            : String resp_body ( bytes_to_str resp_bytes )
            ?? ( json_parse ( string_data resp_body ) ) {
                T root → {
                    ?? ( json_obj_get root `versions` ) {
                        T arr → {
                            : i n ( json_arr_len arr )
                            : ~ i k 0
                            ~ < k n {
                                ?? ( json_arr_get arr k ) {
                                    T o → {
                                        : ~ b yanked F
                                        ?? ( json_obj_get o `yanked` ) { T yj → { ? ( json_is_bool yj ) { = yanked ( json_as_bool yj ) } {} } F → {} }
                                        ? yanked {} {
                                            ?? ( json_obj_get o `version` ) {
                                                T vj → { ? ( json_is_str vj ) { = out ( string_from ( json_as_str vj ) ) } {} }
                                                F → {}
                                            }
                                        }
                                    }
                                    F → {}
                                }
                                = k + k 1
                            }
                        }
                        F → {}
                    }
                }
                F → {}
            }
        }
        F → {}
    }
    ^ out
}

// The src/*.nu members of a published package's tarball: each module's
// basename into `names`, its rendered surface into `mds`, both sorted by
// name. F when the tarball cannot be fetched or read.
@ __ms_package_surfaces s regbase s name s version ( Vec String ) names ( Vec String ) mds → b {
    : String url ( __ms_tarball_url regbase name version )
    ?? ( __ms_reg_get ( string_data url ) ) {
        T gz → {
            ?? ( gzip_decompress gz ) {
                T raw → {
                    ?? ( tar_parse raw ) {
                        T ents → {
                            : ( Vec String ) srcs ( vec_new [String] )
                            : ( Vec String ) bases ( vec_new [String] )
                            : i n ( vec_len [TarEntry] ents )
                            : ~ i k 0
                            ~ < k n {
                                ?? ( vec_get [TarEntry] ents k ) {
                                    T e → {
                                        ? == . e typeflag 48 {
                                            : ~ String pnorm ( string_from ( string_data . e path ) )
                                            ? ( string_starts_with pnorm `./` ) {
                                                : String c2 ( string_substr pnorm 2 - ( string_len pnorm ) 2 )
                                                = pnorm c2
                                            } {}
                                            ? & ( string_starts_with pnorm `src/` ) ( string_ends_with pnorm `.nu` ) {
                                                ( vec_push [String] bases ( __ms_basename ( string_data pnorm ) ) )
                                                ( vec_push [String] srcs ( bytes_to_str . e data ) )
                                            } {}
                                        } {}
                                    }
                                    F → {}
                                }
                                = k + k 1
                            }
                            // Name order, so the index reads like a listing.
                            : i m ( vec_len [String] bases )
                            : ( Vec i ) order ( vec_new [i] )
                            : ~ i a 0
                            ~ < a m {
                                : ~ i at ( vec_len [i] order )
                                ~ & > at 0 > ( nurl_str_cmp ( string_data ( vec_at [String] bases ( vec_at [i] order - at 1 ) ) ) ( string_data ( vec_at [String] bases a ) ) ) 0 { = at - at 1 }
                                ( vec_insert [i] order at a )
                                = a + a 1
                            }
                            : ~ i q 0
                            ~ < q m {
                                : i ix ( vec_at [i] order q )
                                : s base ( string_data ( vec_at [String] bases ix ) )
                                ( vec_push [String] names ( string_from base ) )
                                ( vec_push [String] mds ( nurldoc_render ( string_data ( vec_at [String] srcs ix ) ) base ) )
                                = q + q 1
                            }
                            ^ T
                        }
                        F → { ^ F }
                    }
                }
                F → { ^ F }
            }
        }
        F → { ^ F }
    }
}

// `want` as a module basename: `txn`, `txn.nu` and `src/txn.nu` all name
// txn.nu.
@ __ms_module_base s want → String {
    : ~ String w ( string_from want )
    ? ( string_starts_with w `src/` ) { : String t ( string_substr w 4 - ( string_len w ) 4 ) = w t } {}
    ? ( string_ends_with w `.nu` ) {} { ( string_push_str w `.nu` ) }
    ^ w
}

// The opening sentence of a rendered surface's module header — its first
// paragraph joined onto one line and cut at the first full stop, or at
// `cap` bytes — without a leading `path/to/x.nu — ` the index already
// shows. "" when the module has no header.
@ __ms_surface_gist String md i cap → String {
    : s p ( string_data md )
    : ( Slice u ) pv ( slice_of_str p )
    : i n ( nurl_str_len p )
    : String para ( string_with_cap 160 )
    : ~ i k 0
    ~ & < k n != ( slice_byte pv k ) 10 { = k + k 1 }  // past `# <title>`
    : ~ b started F
    : ~ b done F
    ~ & < k n ! done {
        : i ls + k 1
        : ~ i le ls
        ~ & < le n != ( slice_byte pv le ) 10 { = le + le 1 }
        ? == le ls {
            ? started { = done T } {}
        } {
            ? == ( slice_byte pv ls ) 35 { = done T } {
                ? started { ( string_push_char para 32 ) } {}
                ( string_push_str para ( nurl_str_slice p ls - le ls ) )
                = started T
                ? > ( string_len para ) * cap 2 { = done T } {}
            }
        }
        = k le
    }
    : s g ( string_data para )
    : i gn ( nurl_str_len g )
    : ( Slice u ) gv ( slice_of_str g )
    // `packages/x/src/y.nu — the y` → `the y`
    : ~ i from 0
    : i dash ( nurl_str_find g ` — ` )
    ? > dash 3 {
        ? != 0 ( nurl_str_ends ( nurl_str_slice g 0 dash ) `.nu` ) { = from + dash 5 } {}
    } {}
    // the first full stop that ends a sentence
    : ~ i end gn
    : ~ i j from
    ~ < j gn {
        ? & == ( slice_byte gv j ) 46 | == + j 1 gn == ( slice_byte gv + j 1 ) 32 { = end + j 1 = j gn } {}
        = j + j 1
    }
    : i room - end from
    : i keep ? > room cap ( __mcp_utf8_cut ( nurl_str_slice g from room ) cap ) room
    : String out ( string_from ( nurl_str_slice g from ? < keep room keep room ) )
    ? < keep room { ( string_push_str out `…` ) } {}
    ^ out
}

// `n` bytes as "6.3 KB".
@ __ms_push_kb String out i n → v {
    : i t / + * n 10 512 1024
    ( string_push_int out / t 10 )
    ( string_push_char out 46 )
    ( string_push_int out % t 10 )
    ( string_push_str out ` KB` )
}

// The API surface (nurldoc over every src/*.nu) of a PUBLISHED package,
// streamed from its registry tarball — the ecosystem counterpart of
// msearch_api_module. `version` "" resolves to the latest.
//
// A package's whole surface can be several times the reply cap (nurldb's
// is ~60 KB), and cutting it wherever the cap fell left the modules after
// the cut — txn.nu, db.nu, sql.nu — invisible. So the reply opens with
// the module index (each module's surface size and opening line), and
// `module` picks: `module` "" → the index, then every surface when they
// fit in one reply together, else the index alone; `module` names one or
// more modules (comma- or space-separated; `txn`, `txn.nu`, `src/txn.nu`)
// → those surfaces, whole. Err = why there is nothing to show.
@ msearch_api_package s regbase s name s version s module → !String String {
    : ~ String ver ( string_from version )
    ? == ( string_len ver ) 0 {
        = ver ( __ms_latest_version regbase name )
    } {}
    ? == ( string_len ver ) 0 {
        ^ @ !String String { F ( string_from `package not found — check the name (see nurl_grep where='packages')` ) }
    } {}
    : ( Vec String ) names ( vec_new [String] )
    : ( Vec String ) mds ( vec_new [String] )
    ? ! ( __ms_package_surfaces regbase name ( string_data ver ) names mds ) {
        ^ @ !String String { F ( string_from `package or version not found in the registry — 'version' defaults to the latest` ) }
    } {}
    : i m ( vec_len [String] names )
    ? == m 0 {
        ^ @ !String String { F ( string_from `the package has no src/*.nu modules` ) }
    } {}
    : i cap ( __ms_api_out_cap )
    : String md ( string_with_cap cap )
    ( string_push_str md name )
    ( string_push_char md 32 )
    ( string_push_str md ( string_data ver ) )
    ( string_push_str md ` — package API surface (published src/*.nu)\n` )

    // Explicit modules: their surfaces, whole, in the order asked.
    ? > ( nurl_str_len module ) 0 {
        : ( Slice u ) mv ( slice_of_str module )
        : i mn ( nurl_str_len module )
        : String missing ( string_new )
        : ~ i shown 0
        : ~ i k 0
        ~ < k mn {
            ~ & < k mn | == ( slice_byte mv k ) 44 == ( slice_byte mv k ) 32 { = k + k 1 }
            : i st k
            ~ & < k mn & != ( slice_byte mv k ) 44 != ( slice_byte mv k ) 32 { = k + k 1 }
            ? > k st {
                : String want ( __ms_module_base ( nurl_str_slice module st - k st ) )
                : ~ i hit - 0 1
                : ~ i j 0
                ~ < j m {
                    ? != 0 ( nurl_str_eq ( string_data ( vec_at [String] names j ) ) ( string_data want ) ) { = hit j } {}
                    = j + j 1
                }
                ? < hit 0 {
                    ? > ( string_len missing ) 0 { ( string_push_str missing `, ` ) } {}
                    ( string_push_str missing ( string_data want ) )
                } {
                    ( string_push_str md `\n---\n\n` )
                    ( string_push_str md ( string_data ( vec_at [String] mds hit ) ) )
                    = shown + shown 1
                }
            } {}
        }
        ? > ( string_len missing ) 0 {
            : String all ( string_new )
            : ~ i j 0
            ~ < j m {
                ? > j 0 { ( string_push_str all `, ` ) } {}
                ( string_push_str all ( string_data ( vec_at [String] names j ) ) )
                = j + j 1
            }
            ? == shown 0 {
                : String e ( string_from `no module ` )
                ( string_push_str e ( string_data missing ) )
                ( string_push_str e ` in ` )
                ( string_push_str e name )
                ( string_push_str e ` — its modules: ` )
                ( string_push_str e ( string_data all ) )
                ^ @ !String String { F e }
            } {}
            ( string_push_str md `\n(not in this package: ` )
            ( string_push_str md ( string_data missing ) )
            ( string_push_str md ` — its modules: ` )
            ( string_push_str md ( string_data all ) )
            ( string_push_str md `)\n` )
        } {}
        ? > ( string_len md ) cap {
            : String cut ( string_substr md 0 ( __mcp_utf8_cut ( string_data md ) cap ) )
            ( string_push_str cut `\n… truncated at the reply cap — ask for fewer modules at a time.\n` )
            ^ @ !String String { T cut }
        } {}
        ^ @ !String String { T md }
    } {}

    // No module: the index first.
    : ~ i total 0
    ( string_push_str md `\nModules (surface size — opening line). Read one with module=<name>; several with module='a,b':\n` )
    : ~ i j 0
    ~ < j m {
        : String one ( vec_at [String] mds j )
        = total + total ( string_len one )
        ( string_push_str md `  ` )
        ( string_push_str md ( string_data ( vec_at [String] names j ) ) )
        ( string_push_str md `  ` )
        ( __ms_push_kb md ( string_len one ) )
        : String gist ( __ms_surface_gist one 100 )
        ? > ( string_len gist ) 0 {
            ( string_push_str md ` — ` )
            ( string_push_str md ( string_data gist ) )
        } {}
        ( string_push_char md 10 )
        = j + j 1
    }
    ? > + ( string_len md ) total cap {
        ( string_push_str md `\nThe whole surface is ` )
        ( __ms_push_kb md total )
        ( string_push_str md `, past the reply cap — pick the modules you need.\n` )
        ^ @ !String String { T md }
    } {}
    : ~ i q 0
    ~ < q m {
        ( string_push_str md `\n---\n\n` )
        ( string_push_str md ( string_data ( vec_at [String] mds q ) ) )
        = q + q 1
    }
    ^ @ !String String { T md }
}

// ── Documentation corpus (item: nurl_docs) ─────────────────────────
//
// docs/ is the prose the API surface cannot answer: MEMORY.md (who owns
// what, and when it is freed), CRYPTO.md (which cipher suites ship),
// spec.md, … An agent that can only reach nurl_api ends up
// guessing at exactly the questions these files answer, so both servers
// expose the tree as one tool: no `name` lists what exists, a `name`
// returns that document verbatim.

// formal/ — the mechanized proof's own prose (CLAIM.md: what is proved;
// RULES.md: which compiler rule each formal rule is; BLUEPRINT.md,
// README.md) and its probe table (corpus/map.tsv: each hole probe → the
// formal rule and phase that rejects it → nurlc's verdict). The corpus
// serves it as `formal/<file>`. The docs cite it (`../formal/RULES.md`);
// an agent that cannot read it cannot check the memory-safety claim
// those docs point it at. It is found inside the docs tree (an installed
// toolchain ships it as $PREFIX/docs/formal) or beside it (a checkout,
// and the playground image's /opt/nurl/formal).
@ __ms_formal_dir s docs_dir → String {
    : String inside ( path_join docs_dir `formal` )
    : String probe ( path_join ( string_data inside ) `CLAIM.md` )
    ? ( file_exists ( string_data probe ) ) { ^ inside } {}
    : ~ String d ( string_from docs_dir )
    ~ & > ( string_len d ) 1 ( string_ends_with d `/` ) {
        : String c ( string_substr d 0 - ( string_len d ) 1 )
        = d c
    }
    : String parent ( path_dirname ( string_data d ) )
    ^ ( path_join ( string_data parent ) `formal` )
}

// One corpus entry, {path, bytes}, when `fp` is a readable file.
@ __ms_docs_push_file Json arr s rel s fp b sized → v {
    ? ! sized {
        ? ( file_exists fp ) {
            : Json o0 ( json_obj_new )
            ( json_obj_set o0 `name` ( json_str_lit rel ) )
            ( json_obj_set o0 `path` ( json_str_lit rel ) )
            ( json_arr_push arr o0 )
        } {}
        ^
    } {}
    : !i IoErr sz ( file_size fp )
    ?? sz {
        T bytes → {
            : Json o ( json_obj_new )
            ( json_obj_set o `name` ( json_str_lit rel ) )
            ( json_obj_set o `path` ( json_str_lit rel ) )
            ( json_obj_set o `bytes` ( json_int bytes ) )
            ( json_arr_push arr o )
        }
        F _ → {}
    }
}

// Every document of the corpus, {path, bytes} with `path` relative to it:
// docs/**/*.md, then formal/*.md and the probe table. formal/ is listed,
// not walked — in a checkout its subdirectories are the Lean sources and,
// once built, the Lean package cache with READMEs of its own.
@ __ms_docs_files Json arr s docs_dir b sized → v {
    // docs/**/*.md, less a formal/ shipped inside the tree — that is
    // listed below, with its table, like the one beside it.
    : Json walked ( json_arr_new )
    ( __ms_walk_ext_sized walked docs_dir `` `.md` sized )
    : i nw ( json_arr_len walked )
    : ~ i w 0
    ~ < w nw {
        ?? ( json_arr_get walked w ) {
            T fo → {
                : ~ b keep T
                ?? ( json_obj_get fo `path` ) {
                    T pj → { = keep == 0 ( nurl_str_starts ( json_str_data pj ) `formal/` ) }
                    F _ → {}
                }
                ? keep { ( json_arr_push arr ( json_clone fo ) ) } {}
            }
            F _ → {}
        }
        = w + w 1
    }
    : String fd ( __ms_formal_dir docs_dir )
    : !( Vec String ) IoErr dr ( dir_list ( string_data fd ) )
    ?? dr {
        T entries → {
            ( sort_by [String] entries \ String a String b → i {
                ^ ( nurl_str_cmp ( string_data a ) ( string_data b ) )
            } )
            : i n ( vec_len [String] entries )
            : ~ i k 0
            ~ < k n {
                : s nm ( string_data ( vec_at [String] entries k ) )
                ? != 0 ( nurl_str_ends nm `.md` ) {
                    : String rel ( string_from `formal/` )
                    ( string_push_str rel nm )
                    : String fp ( path_join ( string_data fd ) nm )
                    ( __ms_docs_push_file arr ( string_data rel ) ( string_data fp ) sized )
                } {}
                = k + k 1
            }
            : String tsv ( path_join ( string_data fd ) `corpus/map.tsv` )
            ( __ms_docs_push_file arr `formal/corpus/map.tsv` ( string_data tsv ) sized )
        }
        F _ → {}
    }
}

// The file behind a corpus path.
@ __ms_doc_path s docs_dir s rel → String {
    ? != 0 ( nurl_str_starts rel `formal/` ) {
        : String fd ( __ms_formal_dir docs_dir )
        ^ ( path_join ( string_data fd ) ( nurl_str_slice rel 7 - ( nurl_str_len rel ) 7 ) )
    } {}
    ^ ( path_join docs_dir rel )
}

// A corpus path as the reader knows it: `docs/MEMORY.md`, `formal/RULES.md`.
@ __ms_push_doc_name String out s rel → v {
    ? == 0 ( nurl_str_starts rel `formal/` ) { ( string_push_str out `docs/` ) } {}
    ( string_push_str out rel )
}

// A table's rows as hits of `terms`: each data row scored like a section
// and rendered as `column=value` pairs, so a row reads without its header.
// `need_all`: a row counts only when it holds every term — in a search
// across the whole corpus, where 260 one-line rows that each mention
// "string" or "frees" would otherwise crowd out the prose that answers
// the question, while a row named by its probe id still comes first.
// Returns how many rows matched.
@ __ms_query_rows String src s rel ( Vec String ) terms ( Vec i ) stats ( Vec i ) scores ( Vec String ) texts i topk b need_all → i {
    : i usable ( __ms_or_usable_terms terms )
    : s p ( string_data src )
    : ( Slice u ) pv ( slice_of_str p )
    : i n ( nurl_str_len p )
    : ~ i k 0
    ~ & < k n != ( slice_byte pv k ) 10 { = k + k 1 }
    : ( Vec String ) cols ( string_split ( string_from ( nurl_str_slice p 0 k ) ) `\t` )
    : i nc ( vec_len [String] cols )
    : ~ i matched 0
    ~ < k n {
        : i ls + k 1
        : ~ i le ls
        ~ & < le n != ( slice_byte pv le ) 10 { = le + le 1 }
        ? > le ls {
            : String row ( string_from ( nurl_str_slice p ls - le ls ) )
            : String row_lc ( string_to_lower row )
            : i sc ( __ms_or_score2 ( string_data row_lc ) ( string_data row_lc ) terms stats )
            ? & > sc 0 | ! need_all >= ( vec_at [i] stats 0 ) usable {
                = matched + matched 1
                : ( Vec String ) cells ( string_split row `\t` )
                : String snip ( string_with_cap 320 )
                ( string_push_str snip rel )
                ( string_push_str snip ` ›` )
                : ~ i c 0
                ~ < c ( vec_len [String] cells ) {
                    ( string_push_char snip 32 )
                    ? < c nc {
                        ( string_push_str snip ( string_data ( vec_at [String] cols c ) ) )
                        ( string_push_char snip 61 )
                    } {}
                    ( string_push_str snip ( string_data ( vec_at [String] cells c ) ) )
                    = c + c 1
                }
                ( __ms_topk_push scores texts topk sc ( string_data snip ) )
            } {}
        } {}
        = k le
    }
    ^ matched
}

// Byte budget for one document. spec.md (63 KB) and MEMORY.md (45 KB)
// are the outliers; the rest fit whole. `offset` pages past the cut.
@ __ms_docs_cap → i { ^ 49152 }

// A document's `# ` title, "" when the file has none in its first few
// lines. Used as the one-line blurb in the listing.
@ __ms_docs_title String src → String {
    : s raw ( string_data src )
    : i n ( string_len src )
    : ~ i k 0
    : ~ i lines 0
    : String t ( string_new )
    ~ & & < k n < lines 8 == ( string_len t ) 0 {
        : ~ i e k
        ~ & < e n != ( nurl_str_at raw n e ) 10 { = e + e 1 }
        // "# Title" — one hash, then the text after the spaces.
        ? & & < + k 1 e == ( nurl_str_at raw n k ) 35 != ( nurl_str_at raw n + k 1 ) 35 {
            : ~ i b + k 1
            ~ & < b e == ( nurl_str_at raw n b ) 32 { = b + b 1 }
            : ~ i j b
            ~ & < j e < - j b 110 {
                ( string_push_char t ( nurl_str_at raw n j ) )
                = j + j 1
            }
            ? > - e b 110 { ( string_push_str t `…` ) } {}
        } {}
        = k + e 1
        = lines + lines 1
    }
    ^ t
}

// Strip the decoration a model is likely to type around a doc name:
// a leading "./", "/" or "docs/", and a trailing "/". Lowercased, so
// callers compare case-insensitively. "" when `name` escapes the tree.
@ __ms_docs_norm s name → String {
    : ~ String w ( __ms_lc name )
    // The docs link the proof as `../formal/RULES.md`; that is its name
    // here too.
    ? ( string_starts_with w `../formal/` ) {
        : String c0 ( string_substr w 3 - ( string_len w ) 3 )
        = w c0
    } {}
    ? >= ( nurl_str_find ( string_data w ) `..` ) 0 {
        ^ ( string_new )
    } {}
    : ~ b more T
    ~ more {
        = more F
        ? ( string_starts_with w `/` ) {
            : String c1 ( string_substr w 1 - ( string_len w ) 1 )
            = w c1 = more T
        } {}
        ? ( string_starts_with w `./` ) {
            : String c2 ( string_substr w 2 - ( string_len w ) 2 )
            = w c2 = more T
        } {}
        ? ( string_starts_with w `docs/` ) {
            : String c3 ( string_substr w 5 - ( string_len w ) 5 )
            = w c3 = more T
        } {}
    }
    ~ ( string_ends_with w `/` ) {
        : String c4 ( string_substr w 0 - ( string_len w ) 1 )
        = w c4
    }
    ^ w
}

// How well `rel` (a path under docs/) answers a request for `want`
// (already normalised + lowercased): 1 exact, 2 exact minus the .md
// suffix, 3 basename, 4 basename minus .md, 0 no match. Lower wins, so
// name='MEMORY' and name='docs/memory.md' both land on MEMORY.md while
// a request that names a directory does not silently match a file.
@ __ms_docs_rank s rel s want → i {
    : String rl ( __ms_lc rel )
    : String base ( __ms_basename ( string_data rl ) )
    : ~ String rl_stem ( string_from ( string_data rl ) )
    ? ( string_ends_with rl_stem `.md` ) {
        : String cut ( string_substr rl_stem 0 - ( string_len rl_stem ) 3 )
        = rl_stem cut
    } {}
    ? ( string_ends_with rl_stem `.tsv` ) {
        : String cut1 ( string_substr rl_stem 0 - ( string_len rl_stem ) 4 )
        = rl_stem cut1
    } {}
    : ~ String base_stem ( string_from ( string_data base ) )
    ? ( string_ends_with base_stem `.md` ) {
        : String cut2 ( string_substr base_stem 0 - ( string_len base_stem ) 3 )
        = base_stem cut2
    } {}
    ? ( string_ends_with base_stem `.tsv` ) {
        : String cut3 ( string_substr base_stem 0 - ( string_len base_stem ) 4 )
        = base_stem cut3
    } {}
    : ~ i rank 0
    ? != 0 ( nurl_str_eq ( string_data rl ) want ) { = rank 1 } {}
    ? & == rank 0 != 0 ( nurl_str_eq ( string_data rl_stem ) want ) { = rank 2 } {}
    ? & == rank 0 != 0 ( nurl_str_eq ( string_data base ) want ) { = rank 3 } {}
    ? & == rank 0 != 0 ( nurl_str_eq ( string_data base_stem ) want ) { = rank 4 } {}
    ^ rank
}

// Resolve a requested document to its path relative to docs_dir; ""
// when nothing matches (or the name tried to escape the tree).
@ msearch_docs_resolve s docs_dir s name → String {
    : String want ( __ms_docs_norm name )
    : ~ String best ( string_new )
    ? == ( string_len want ) 0 {
        ^ best
    } {}
    : Json files ( json_arr_new )
    ( __ms_docs_files files docs_dir F )
    : i nf ( json_arr_len files )
    : ~ i best_rank 0
    : ~ i k 0
    ~ < k nf {
        ?? ( json_arr_get files k ) {
            T fo → {
                ?? ( json_obj_get fo `path` ) {
                    T pj → {
                        ? ( json_is_str pj ) {
                            : s rel ( json_as_str pj )
                            : i rank ( __ms_docs_rank rel ( string_data want ) )
                            ? & > rank 0 | == best_rank 0 < rank best_rank {
                                = best_rank rank
                                = best ( string_from rel )
                            } {}
                        } {}
                    }
                    F _ → {}
                }
            }
            F _ → {}
        }
        = k + k 1
    }
    ^ best
}

// The listing an agent gets when it calls nurl_docs with no `name`:
// every document under docs_dir with its size and title.
@ msearch_docs_list s docs_dir → String {
    : Json files ( json_arr_new )
    ( __ms_docs_files files docs_dir T )
    : i nf ( json_arr_len files )
    : String out ( string_with_cap 2048 )
    ( string_push_int out nf )
    ( string_push_str out ` document(s) under docs/ and formal/ (the mechanized proof) — pass 'name' to read one (e.g. name='MEMORY.md', name='formal/RULES.md').\n\n` )
    : ~ i k 0
    ~ < k nf {
        ?? ( json_arr_get files k ) {
            T fo → {
                : ~ s rel ``
                ?? ( json_obj_get fo `path` ) {
                    T pj → { ? ( json_is_str pj ) { = rel ( json_as_str pj ) } {} }
                    F _ → {}
                }
                ? > ( nurl_str_len rel ) 0 {
                    ( string_push_str out `  ` )
                    ( string_push_str out rel )
                    // Pad to a column so the sizes line up.
                    : ~ i pad ( nurl_str_len rel )
                    ~ < pad 30 { ( string_push_char out 32 ) = pad + pad 1 }
                    // (Under a KB in bytes, else rounded: a 429-byte guide
                    // read "0 KB", taken for an empty file.)
                    ?? ( json_obj_get fo `bytes` ) {
                        T bj → {
                            : i nb ( json_as_int bj )
                            ( string_push_char out 32 )
                            ? < nb 1024 {
                                ( string_push_int out nb )
                                ( string_push_str out ` B` )
                            } {
                                ( string_push_int out / + nb 512 1024 )
                                ( string_push_str out ` KB` )
                            }
                        }
                        F _ → {}
                    }
                    : String fp ( __ms_doc_path docs_dir rel )
                    : !( Vec u ) IoErr rd ( read_file_bytes ( string_data fp ) )
                    ?? rd {
                        T bytes → {
                            : String src ( bytes_to_str bytes )
                            : String t ( __ms_docs_title src )
                            ? != 0 ( nurl_str_ends rel `.tsv` ) {
                                ( string_push_str out ` — table, one row per hole probe; name=<it> query=<terms> returns the matching rows` )
                            } {}
                            ? > ( string_len t ) 0 {
                                ( string_push_str out ` — ` )
                                ( string_push_str out ( string_data t ) )
                            } {}
                        }
                        F _ → {}
                    }
                    ( string_push_char out 10 )
                } {}
            }
            F _ → {}
        }
        = k + k 1
    }
    ? == nf 0 {
        ( string_push_str out `(no .md files under the configured docs directory)\n` )
    } {}
    ^ out
}

// One document, from byte `offset`, capped. "" when `name` resolves to
// nothing — the caller turns that into an error listing what exists.
// ── Documents by section ───────────────────────────────────────────
//
// Whole-document reads answer "what does this cover"; they are a bad
// way to answer "who frees a String?". MEMORY.md is 44 KB and spec.md
// is 63 KB — past the per-call cap, so the whole-file path cannot even
// return it in one call. Both files are already carved into ATX
// headings, and the question a model actually has almost always maps
// to one of them. So: index the headings, and let a caller name a
// section, ask for the outline, or search every section at once.
//
// A section runs from its heading to the next heading of the SAME OR
// HIGHER level, so asking for `## 2. The borrow checker` yields its
// `###` subsections too, while asking for `### 2.1` yields just that.

// Count the leading '#' of an ATX heading line at `off`; 0 if the line
// is not a heading. A '#' must be followed by a space to count, so a
// `#define` inside a fenced code block is not mistaken for one.
@ __ms_heading_level ( Slice u ) raw_v i n i off → i {
    : ~ i k off
    ~ & < k n == ( slice_byte raw_v k ) 35 { = k + k 1 }
    : i lvl - k off
    ? == lvl 0 { ^ 0 } {}
    ? >= k n { ^ 0 } {}
    ? != ( slice_byte raw_v k ) 32 { ^ 0 } {}
    ^ lvl
}

// Index every heading in `src`: byte offset of the line, its level, and
// its title text. Lines inside ``` fences are skipped — a Markdown
// document about a prefix language is full of `# comment` lines that
// are code, not structure.
@ __ms_doc_headings String src ( Vec i ) starts ( Vec i ) levels ( Vec String ) titles → v {
    : s raw ( string_data src )
    : i n ( string_len src )
    // Measured once: the heading test runs per line of the document.
    : ( Slice u ) raw_v ( slice_of_str raw )
    : ~ i k 0
    : ~ b fenced F
    ~ < k n {
        : ~ i e k
        ~ & < e n != ( nurl_str_at raw n e ) 10 { = e + e 1 }
        // Fence toggle: a line whose first three bytes are ```.
        ? & <= + k 3 e & & == ( nurl_str_at raw n k ) 96 == ( nurl_str_at raw n + k 1 ) 96 == ( nurl_str_at raw n + k 2 ) 96 {
            = fenced ! fenced
        } {
            ? ! fenced {
                : i lvl ( __ms_heading_level raw_v n k )
                ? > lvl 0 {
                    ( vec_push [i] starts k )
                    ( vec_push [i] levels lvl )
                    : String t ( string_with_cap 96 )
                    : ~ i j + k + lvl 1
                    ~ < j e {
                        ( string_push_char t ( nurl_str_at raw n j ) )
                        = j + j 1
                    }
                    ( vec_push [String] titles t )
                } {}
            } {}
        }
        = k + e 1
    }
}

// Where heading `idx`'s prose ends, ignoring hierarchy: the very next
// heading, whatever its level. This is the unit SEARCH works on. The
// hierarchical rule below is wrong for search: a document's H1 has no
// same-or-higher sibling, so its "section" is the entire file — it then
// contains every term, outscores every real subsection, and the query
// path hands back the whole 44 KB document it was meant to replace.
// Retrieval still wants the hierarchy (asking for §2 should include
// §2.1), so the two rules stay separate on purpose.
@ __ms_section_end_flat ( Vec i ) starts i idx i n_src → i {
    : i nh ( vec_len [i] starts )
    ? >= + idx 1 nh { ^ n_src } {}
    ^ ?? ( vec_get [i] starts + idx 1 ) { T v → v F _ → n_src }
}

// Where the section owning heading `idx` ends: the next heading whose
// level is <= this one, or EOF.
@ __ms_section_end ( Vec i ) starts ( Vec i ) levels i idx i n_src → i {
    : i nh ( vec_len [i] starts )
    : i lvl ?? ( vec_get [i] levels idx ) { T v → v F _ → 1 }
    : ~ i k + idx 1
    ~ < k nh {
        : i l2 ?? ( vec_get [i] levels k ) { T v → v F _ → 1 }
        ? <= l2 lvl {
            ^ ?? ( vec_get [i] starts k ) { T v → v F _ → n_src }
        } {}
        = k + k 1
    }
    ^ n_src
}

// Does heading `title` answer to `want`? Either the title's leading
// number token matches exactly ("7.4", "2"), or `want` occurs in the
// title case-insensitively. The number form is what a table of
// contents gives a model; the text form is what it guesses.
@ __ms_section_matches String title s want → b {
    : String tl ( string_to_lower title )
    : s t ( string_data tl )
    : i tn ( string_len tl )
    // Leading number token, e.g. "2.1 move checking" → "2.1".
    : ~ i e 0
    ~ & < e tn | & >= ( nurl_str_at t tn e ) 48 <= ( nurl_str_at t tn e ) 57 == ( nurl_str_at t tn e ) 46 { = e + e 1 }
    : ~ b hit F
    ? > e 0 {
        : String num ( string_substr tl 0 e )
        // Trailing '.' is decoration in "2." — compare without it.
        : ~ String num2 ( string_from ( string_data num ) )
        ? & > ( string_len num2 ) 0 == ( string_get num2 - ( string_len num2 ) 1 ) 46 {
            : String cut ( string_substr num2 0 - ( string_len num2 ) 1 )
            = num2 cut
        } {}
        ? != 0 ( nurl_str_eq ( string_data num2 ) want ) { = hit T } {}
        ? != 0 ( nurl_str_eq ( string_data num ) want ) { = hit T } {}
    } {}
    ? ! hit {
        : String w ( __ms_lc want )
        ? >= ( nurl_str_find t ( string_data w ) ) 0 { = hit T } {}
    } {}
    ^ hit
}

// ── One document's text, by heading ──────────────────────────────────
//
// Every reading of a document — its outline, one section, a search of
// its sections, a page of it — works on its text and the name it is
// shown by (`disp`), never on where it came from, so the docs corpus and
// a single file (ROADMAP.md, nurl_read_roadmap) answer the same way.

// A corpus path as the reader knows it: `docs/MEMORY.md`, `formal/RULES.md`.
@ __ms_doc_disp s rel → String {
    : String out ( string_with_cap + ( nurl_str_len rel ) 8 )
    ( __ms_push_doc_name out rel )
    ^ out
}

// The text of a corpus document, None when it cannot be read.
@ __ms_doc_src s docs_dir s rel → ?String {
    : String fp ( __ms_doc_path docs_dir rel )
    ?? ( read_file_bytes ( string_data fp ) ) {
        T bytes → { ^ @ ?String { T ( bytes_to_str bytes ) } }
        F _ → { ^ @ ?String { F } }
    }
}

// The heading map of `src`: each heading at its level with its
// section's size, so a caller picks a section= without reading.
@ __ms_outline_src s disp String src → String {
    : String out ( string_with_cap 2048 )
    : ( Vec i ) starts ( vec_new [i] )
    : ( Vec i ) levels ( vec_new [i] )
    : ( Vec String ) titles ( vec_new [String] )
    ( __ms_doc_headings src starts levels titles )
    : i nh ( vec_len [i] starts )
    ( string_push_str out disp )
    ( string_push_str out ` — ` )
    ( string_push_int out ( string_len src ) )
    ( string_push_str out ` bytes, ` )
    ( string_push_int out nh )
    ( string_push_str out ` sections. Ask for one with section='<number or words>'.\n\n` )
    : ~ i k 0
    ~ < k nh {
        : i lvl ?? ( vec_get [i] levels k ) { T v → v F _ → 1 }
        : ~ i pad 1
        ~ < pad lvl { ( string_push_str out `  ` ) = pad + pad 1 }
        ( string_push_str out `- ` )
        ?? ( vec_get [String] titles k ) {
            T t → ( string_push_str out ( string_data t ) )
            F _ → {}
        }
        : i s0 ?? ( vec_get [i] starts k ) { T v → v F _ → 0 }
        : i e0 ( __ms_section_end starts levels k ( string_len src ) )
        ( string_push_str out `  (` )
        ( string_push_int out - e0 s0 )
        ( string_push_str out ` B)\n` )
        = k + k 1
    }
    ^ out
}

// One section of `src` — the first heading `section` matches, to the
// next heading of the same or a higher level — or "" when none matches.
@ __ms_section_src s disp String src s section → String {
    : String out ( string_with_cap 4096 )
    : ( Vec i ) starts ( vec_new [i] )
    : ( Vec i ) levels ( vec_new [i] )
    : ( Vec String ) titles ( vec_new [String] )
    ( __ms_doc_headings src starts levels titles )
    : i nh ( vec_len [i] starts )
    : ~ i found -1
    : ~ i k 0
    ~ & < k nh < found 0 {
        ?? ( vec_get [String] titles k ) {
            T t → { ? ( __ms_section_matches t section ) { = found k } {} }
            F _ → {}
        }
        = k + k 1
    }
    ? < found 0 { ^ out } {}
    : i s0 ?? ( vec_get [i] starts found ) { T v → v F _ → 0 }
    : i e0 ( __ms_section_end starts levels found ( string_len src ) )
    ( string_push_str out disp )
    ( string_push_str out ` › ` )
    ?? ( vec_get [String] titles found ) {
        T t → ( string_push_str out ( string_data t ) )
        F _ → {}
    }
    ( string_push_str out `\n\n` )
    : i want - e0 s0
    : ~ i keep ? > want ( __ms_docs_cap ) ( __ms_docs_cap ) want
    // A cut section ends on a character boundary (see __ms_read_src).
    ? > want keep { = keep - ( __mcp_utf8_cut ( string_data src ) + s0 keep ) s0 } {}
    : String slice ( string_substr src s0 keep )
    ( string_push_str out ( string_data slice ) )
    ? > want keep {
        ( string_push_str out `\n… section truncated — read the whole file with offset=` )
        ( string_push_int out + s0 keep )
        ( string_push_char out 10 )
    } {}
    ^ out
}

// `src` from byte `offset`, capped; the reply says where to continue.
@ __ms_read_src s disp String src i offset → String {
    : String out ( string_with_cap 4096 )
    : i n ( string_len src )
    : ~ i from ? < offset 0 0 offset
    ? > from n { = from n } {}
    // Both ends of a page on a character boundary. A byte offset falls
    // where it falls: the docs are full of `—` and `≥`, and a page that
    // began or ended inside one was invalid UTF-8, which a JSON client
    // rejects whole (spec.md, offset=49152, once an edit moved the cap
    // into an em dash). The start snaps back to the character it is in,
    // and the end back too, so the `offset=` printed below is where the
    // next page starts and nothing is lost or read twice.
    ? < from n { = from ( __mcp_utf8_cut ( string_data src ) from ) } {}
    : i left - n from
    : ~ i keep ? > left ( __ms_docs_cap ) ( __ms_docs_cap ) left
    ? > left keep { = keep - ( __mcp_utf8_cut ( string_data src ) + from keep ) from } {}
    ( string_push_str out disp )
    ? > from 0 {
        ( string_push_str out ` [bytes ` )
        ( string_push_int out from )
        ( string_push_str out `–` )
        ( string_push_int out + from keep )
        ( string_push_str out ` of ` )
        ( string_push_int out n )
        ( string_push_char out 93 )
    } {}
    ( string_push_char out 10 )
    ( string_push_char out 10 )
    : String slice ( string_substr src from keep )
    ( string_push_str out ( string_data slice ) )
    ? > left keep {
        ( string_push_str out `\n… truncated at ` )
        ( string_push_int out + from keep )
        ( string_push_str out ` of ` )
        ( string_push_int out n )
        ( string_push_str out ` bytes — continue with offset=` )
        ( string_push_int out + from keep )
        ( string_push_char out 10 )
    } {}
    ^ out
}

// Score every section of `src` (every row, for a table) against `terms`
// into the shared top-k; returns how many matched. `need_all`: see
// __ms_query_rows.
@ __ms_query_src String src s disp b table b need_all ( Vec String ) terms ( Vec i ) stats ( Vec i ) scores ( Vec String ) texts i topk → i {
    ? table { ^ ( __ms_query_rows src disp terms stats scores texts topk need_all ) } {}
    : ~ i matched 0
    : ( Vec i ) starts ( vec_new [i] )
    : ( Vec i ) levels ( vec_new [i] )
    : ( Vec String ) titles ( vec_new [String] )
    ( __ms_doc_headings src starts levels titles )
    : i nh ( vec_len [i] starts )
    : ~ i k 0
    ~ < k nh {
        : i s0 ?? ( vec_get [i] starts k ) { T v → v F _ → 0 }
        : i e0 ( __ms_section_end_flat starts k ( string_len src ) )
        : String body ( string_substr src s0 - e0 s0 )
        : String body_lc ( string_to_lower body )
        : String sig ( string_with_cap 128 )
        ( string_push_str sig disp )
        ( string_push_char sig 32 )
        ?? ( vec_get [String] titles k ) {
            T t → ( string_push_str sig ( string_data t ) )
            F _ → {}
        }
        : String sig_lc ( string_to_lower sig )
        : i sc ( __ms_or_score2 ( string_data sig_lc ) ( string_data body_lc ) terms stats )
        ? > sc 0 {
            = matched + matched 1
            : String snip ( string_with_cap 1200 )
            ( string_push_str snip disp )
            ( string_push_str snip ` › ` )
            ?? ( vec_get [String] titles k ) {
                T t → ( string_push_str snip ( string_data t ) )
                F _ → {}
            }
            ( string_push_str snip `  [section=` )
            ?? ( vec_get [String] titles k ) {
                T t → ( __ms_push_section_key snip t )
                F _ → {}
            }
            ( string_push_str snip `]\n` )
            : i bn ( string_len body )
            : i keep ? > bn 900 ( __mcp_utf8_cut ( string_data body ) 900 ) bn
            : String head ( string_substr body 0 keep )
            ( string_push_str snip ( string_data head ) )
            ? > bn keep { ( string_push_str snip `\n…` ) } {}
            ( __ms_topk_push scores texts topk sc ( string_data snip ) )
        } {}
        = k + k 1
    }
    ^ matched
}

// The reply for a set of scored hits: the count, then the best.
@ __ms_query_reply s what s query i matched ( Vec String ) texts b sections → String {
    : String out ( string_with_cap 4096 )
    : i shown ( vec_len [String] texts )
    ( string_push_int out matched )
    ( string_push_char out 32 )
    ( string_push_str out what )
    ( string_push_str out ` match '` )
    ( string_push_str out query )
    ( string_push_str out `'` )
    ? > matched shown {
        ( string_push_str out `; the ` )
        ( string_push_int out shown )
        ( string_push_str out ` best follow` )
    } {}
    ? sections { ( string_push_str out `. Read a whole one with section=.\n\n` ) } { ( string_push_str out `.\n\n` ) }
    : ~ i j 0
    ~ < j shown {
        ( string_push_str out ( string_data ( vec_at [String] texts j ) ) )
        ( string_push_str out `\n\n` )
        = j + j 1
    }
    ? == matched 0 {
        ( string_push_str out `Nothing matched — terms are whole words. outline=true lists the headings; with no arguments the index.\n` )
    } {}
    ^ out
}

// The heading list of one document — what a model reads to find out
// which section to ask for, at a fraction of the document's bytes.
@ msearch_docs_outline s docs_dir s name → String {
    : String rel ( msearch_docs_resolve docs_dir name )
    ? == ( string_len rel ) 0 { ^ ( string_new ) } {}
    : String disp ( __ms_doc_disp ( string_data rel ) )
    ?? ( __ms_doc_src docs_dir ( string_data rel ) ) {
        T src → { ^ ( __ms_outline_src ( string_data disp ) src ) }
        F → { ^ ( string_new ) }
    }
}

// One named section of one document, "" when the document or the
// section is not found. On a miss the caller shows the outline.
@ msearch_docs_section s docs_dir s name s section → String {
    : String rel ( msearch_docs_resolve docs_dir name )
    ? == ( string_len rel ) 0 { ^ ( string_new ) } {}
    : String disp ( __ms_doc_disp ( string_data rel ) )
    ?? ( __ms_doc_src docs_dir ( string_data rel ) ) {
        T src → { ^ ( __ms_section_src ( string_data disp ) src section ) }
        F → { ^ ( string_new ) }
    }
}

// Search every section of every document — or, with `only` (a corpus
// path), of that one document, every row when it is a table. Terms are
// matched as whole words and ranked by coverage — the same scorer
// nurl_api's OR pass uses, with the heading as the "signature" haystack,
// so a section titled "Move checking" outranks one that merely mentions
// moves. Returns the reply text; `hits` (≥1 element) receives the count.
@ msearch_docs_query s docs_dir s query s only ( Vec i ) hits → String {
    : String q_lc ( __ms_lc query )
    : ( Vec String ) terms ( string_split q_lc ` ` )
    : ( Vec i ) scores ( vec_new [i] )
    : ( Vec String ) texts ( vec_new [String] )
    : ( Vec i ) stats ( vec_new [i] )
    ( vec_push [i] stats 0 )
    // One document searched answers with more of it.
    : i topk ? > ( nurl_str_len only ) 0 20 6
    : ~ i matched 0
    : Json files ( json_arr_new )
    ( __ms_docs_files files docs_dir F )
    : i nf ( json_arr_len files )
    : ~ i fi 0
    ~ < fi nf {
        ?? ( json_arr_get files fi ) {
            T fo → {
                : ~ s rel ``
                ?? ( json_obj_get fo `path` ) {
                    T pj → { ? ( json_is_str pj ) { = rel ( json_as_str pj ) } {} }
                    F _ → {}
                }
                ? & > ( nurl_str_len rel ) 0 | == 0 ( nurl_str_len only ) != 0 ( nurl_str_eq rel only ) {
                    ?? ( __ms_doc_src docs_dir rel ) {
                        T src → {
                            : String disp ( __ms_doc_disp rel )
                            = matched + matched ( __ms_query_src src ( string_data disp ) != 0 ( nurl_str_ends rel `.tsv` ) == 0 ( nurl_str_len only ) terms stats scores texts topk )
                        }
                        F → {}
                    }
                } {}
            }
            F _ → {}
        }
        = fi + fi 1
    }
    ( vec_set [i] hits 0 matched )
    : b rows != 0 ( nurl_str_ends only `.tsv` )
    ^ ( __ms_query_reply ? rows `row(s)` `documentation section(s)` query matched texts ! rows )
}

// The shortest unambiguous way to name a section back to the tool: its
// leading number if it has one, else the whole title.
@ __ms_push_section_key String out String title → v {
    : s t ( string_data title )
    : i n ( string_len title )
    : ~ i e 0
    ~ & < e n | & >= ( nurl_str_at t n e ) 48 <= ( nurl_str_at t n e ) 57 == ( nurl_str_at t n e ) 46 { = e + e 1 }
    ? > e 0 {
        : ~ i stop e
        ? & > stop 0 == ( nurl_str_at t n - stop 1 ) 46 { = stop - stop 1 } {}
        : ~ i j 0
        ~ < j stop { ( string_push_char out ( nurl_str_at t n j ) ) = j + j 1 }
    } {
        ( string_push_str out ( string_data title ) )
    }
}

// One document, from byte `offset`, capped. "" when `name` resolves to
// nothing — the caller turns that into an error listing what exists.
@ msearch_docs_read s docs_dir s name i offset → String {
    : String rel ( msearch_docs_resolve docs_dir name )
    ? == ( string_len rel ) 0 { ^ ( string_new ) } {}
    : String disp ( __ms_doc_disp ( string_data rel ) )
    ?? ( __ms_doc_src docs_dir ( string_data rel ) ) {
        T src → { ^ ( __ms_read_src ( string_data disp ) src offset ) }
        F → {
            ( string_push_str disp ` could not be read.\n` )
            ^ disp
        }
    }
}

// ── The tools ────────────────────────────────────────────────────────
//
// Both MCP servers (the playground, nurl-mcp) answer nurl_docs from here,
// and the playground answers nurl_read_roadmap from msearch_file_tool:
// one engine, so the arguments mean the same thing everywhere.
// Ok = the reply; Err = a tool error whose text says what to call next.

// A miss names what exists: the outline, so the next call is informed
// rather than another guess.
@ __ms_section_miss s section String outline → String {
    : String msg ( string_with_cap + ( string_len outline ) 128 )
    ( string_push_str msg `no section matches '` )
    ( string_push_str msg section )
    ( string_push_str msg `'. ` )
    ( string_push_str msg ( string_data outline ) )
    ^ msg
}

// nurl_docs. No `name`: `query` searches every section of every document,
// else the index. `name`: `outline` its heading map, `section` one
// section, `query` its sections (a table's rows), else the document
// paged by `offset`.
@ msearch_docs_tool s docs_dir s name s section s query b outline i offset → !String String {
    ? == ( nurl_str_len name ) 0 {
        ? > ( nurl_str_len query ) 0 {
            : ( Vec i ) hits ( vec_new [i] )
            ( vec_push [i] hits 0 )
            ^ @ !String String { T ( msearch_docs_query docs_dir query `` hits ) }
        } {}
        ^ @ !String String { T ( msearch_docs_list docs_dir ) }
    } {}
    : String rel ( msearch_docs_resolve docs_dir name )
    ? == ( string_len rel ) 0 {
        : String listing ( msearch_docs_list docs_dir )
        : String msg ( string_with_cap + ( string_len listing ) 128 )
        ( string_push_str msg `no document matches '` )
        ( string_push_str msg name )
        ( string_push_str msg `'. ` )
        ( string_push_str msg ( string_data listing ) )
        ^ @ !String String { F msg }
    } {}
    ? > ( nurl_str_len query ) 0 {
        : ( Vec i ) hits1 ( vec_new [i] )
        ( vec_push [i] hits1 0 )
        ^ @ !String String { T ( msearch_docs_query docs_dir query ( string_data rel ) hits1 ) }
    } {}
    : String disp ( __ms_doc_disp ( string_data rel ) )
    ?? ( __ms_doc_src docs_dir ( string_data rel ) ) {
        T src → { ^ ( __ms_file_reply ( string_data disp ) src section query outline offset ) }
        F → {
            ( string_push_str disp ` could not be read` )
            ^ @ !String String { F disp }
        }
    }
}

// The section/outline/page reply for one text, shared by both tools.
@ __ms_file_reply s disp String src s section s query b outline i offset → !String String {
    ? > ( nurl_str_len query ) 0 {
        : ( Vec String ) terms ( string_split ( __ms_lc query ) ` ` )
        : ( Vec i ) scores ( vec_new [i] )
        : ( Vec String ) texts ( vec_new [String] )
        : ( Vec i ) stats ( vec_new [i] )
        ( vec_push [i] stats 0 )
        : i m ( __ms_query_src src disp F F terms stats scores texts 20 )
        : String what ( string_from `section(s) of ` )
        ( string_push_str what disp )
        ^ @ !String String { T ( __ms_query_reply ( string_data what ) query m texts T ) }
    } {}
    ? outline { ^ @ !String String { T ( __ms_outline_src disp src ) } } {}
    ? > ( nurl_str_len section ) 0 {
        : String sec ( __ms_section_src disp src section )
        ? > ( string_len sec ) 0 { ^ @ !String String { T sec } } {}
        ^ @ !String String { F ( __ms_section_miss section ( __ms_outline_src disp src ) ) }
    } {}
    ^ @ !String String { T ( __ms_read_src disp src offset ) }
}

// One file read by heading — `outline`, `section`, `query` (its
// sections), else the text paged by `offset` — shown as `disp`.
@ msearch_file_tool s path s disp s section s query b outline i offset → !String String {
    ?? ( read_file_bytes path ) {
        T bytes → { ^ ( __ms_file_reply disp ( bytes_to_str bytes ) section query outline offset ) }
        F _ → {
            : String msg ( string_from disp )
            ( string_push_str msg ` could not be read` )
            ^ @ !String String { F msg }
        }
    }
}

// basename after the last '/'
@ __ms_basename s path → String {
    : i n ( nurl_str_len path )
    : ~ i start 0
    : ~ i k 0
    ~ < k n { ? == ( nurl_str_at path n k ) 47 { = start + k 1 } {} = k + k 1 }
    : s p2 # s + # i path start
    ^ ( string_from p2 )
}
