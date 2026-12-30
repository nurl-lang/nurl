// nurl-cov/model.nu — one coverage picture from many test binaries.
//
// A suite is not one program. Each test is built and run on its own, so
// each leaves its own pair of coverage graphs, and each sees only the part
// of the package it exercises. The number a person wants is the union: a
// line covered by the parser test and the writer test is covered, and one
// covered by neither is the finding.
//
// Merging is addition, on three axes:
//
//   * line counts add, so a helper called by every test reports the
//     traffic of every test,
//   * branch outcomes add, matched by (line, ordinal) — the numbering the
//     notes fix, which every binary built from the same source agrees on,
//   * a function's call count adds, matched by (line, name).
//
// A file no test ever compiled in is simply absent, and absent is not the
// same as uncovered: this model reports what the tests built. `runner.nu`
// is what makes sure they build everything the package ships.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/hashmap.nu`
$ `stdlib/std/sort.nu`
$ `gcov.nu`
$ `lines.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/core/slice.nu`

: CovFn {
    String name
    i line
    i called  // entries, summed over every object
}

// Branch table stride.
: i CBR_W 3
: i CBR_LINE 0
: i CBR_IDX 1  // ordinal within the line, as the notes numbered it
: i CBR_COUNT 2

: CovFile {
    String path
    ( Vec i ) exists  // indexed by line number: 1 when the line has code
    ( Vec i ) count  // indexed by line number: executions
    ( Vec i ) branches  // stride CBR_W
    ( Vec CovFn ) funcs
    // Where each lies, so that folding an object in takes time in proportion to
    // the object: line << 32 | ordinal → its row's place in `branches`, and
    // `<line> <name>` → its place in `funcs`.
    ( HashMap i i ) branch_at
    ( HashMap String i ) func_at
}

: Cov {
    ( Vec CovFile ) files
    i objects  // how many coverage objects were folded in
}

// How many coverage objects were folded in.
@ cov_objects Cov c → i {
    ^ . c objects
}

: CovStat {
    i lines_found
    i lines_hit
    i branches_found
    i branches_hit
    i funcs_found
    i funcs_hit
}

@ cov_new → Cov { ^ @ Cov { ( vec_new [CovFile] ) 0 } }

// The files (and everything they hold) are dropped with their Vec.
// Let go of `c` now rather than at the end of its owner's scope.
@ cov_free sink Cov c → v {}

@ __cov_at ( Vec i ) v i idx → i {
    ^ ?? ( vec_get [i] v idx ) { T x → x F _ → 0 }
}

@ __cov_grow ( Vec i ) v i idx → v {
    : i have ( vec_len [i] v )
    ? > + idx 1 have {
        : ~ i k have
        ~ < k + idx 1 { ( vec_push [i] v 0 ) = k + k 1 }
    } {}
}

@ cov_file_count Cov c → i {
    ^ ( vec_len [CovFile] . c files )
}

@ cov_file_path Cov c i idx → s {
    ^ ?? ( vec_get [CovFile] . c files idx ) {
        T f → ( string_data . f path )
        F _ → ``
    }
}

// The row for `path`, created when this is the first object to mention it.
@ cov_file_idx inout Cov c s path → i {
    : i n ( vec_len [CovFile] . c files )
    : ~ i i 0
    ~ < i n {
        ?? ( vec_get [CovFile] . c files i ) {
            T f → ? != 0 ( nurl_str_eq ( string_data . f path ) path ) { ^ i } {}
            F _ → {}
        }
        = i + i 1
    }
    ^ ( __cov_file_new c path )
}

@ __cov_file_new inout Cov c s path → i {
    : i n ( vec_len [CovFile] . c files )
    ( vec_push [CovFile] . c files @ CovFile {
        ( string_from path )
        ( vec_new [i] )
        ( vec_new [i] )
        ( vec_new [i] )
        ( vec_new [CovFn] )
        ( map_new [i i] )
        ( map_new [String i] )
    } )
    ^ n
}

// ── Folding one object in ────────────────────────────────────────

@ cov_add_object inout Cov c GcovObj o → v {
    : i nf ( gcov_file_count o )
    // Where each path's row is, for this object's files.
    : ( HashMap String i ) at ( map_new [String i] )
    : ~ i row 0
    ~ < row ( vec_len [CovFile] . c files ) {
        : CovFile f ( vec_at [CovFile] . c files row )
        : ?i _had ( map_set [String i] at ( string_clone . f path ) row \ String x → i { ^ ( hash_string ( string_data x ) ) } \ String a String b → b { ^ ( string_eq a b ) } )
        = row + row 1
    }
    : ~ i src 0
    ~ < src nf {
        : LineTab t ( lines_build o src )
        : String path ( string_from ( gcov_file_path o src ) )
        : ~ i fidx -1
        ?? ( map_get [String i] at path \ String x → i { ^ ( hash_string ( string_data x ) ) } \ String a String b → b { ^ ( string_eq a b ) } ) {
            T k → { = fidx k }
            F _ → {
                = fidx ( __cov_file_new c ( string_data path ) )
                : ?i _new ( map_set [String i] at path fidx \ String x → i { ^ ( hash_string ( string_data x ) ) } \ String a String b → b { ^ ( string_eq a b ) } )
            }
        }
        ( __cov_add_file c o t fidx )
        = src + src 1
    }
    = . c objects + 1 . c objects
}

@ __cov_add_file inout Cov c GcovObj o LineTab t i fidx → v {
    ?? ( vec_get [CovFile] . c files fidx ) {
        T f → {
            : i n ( linetab_lines t )
            : ~ i l 0
            ~ < l n {
                ? != 0 ( linetab_exists_at t l ) {
                    ( __cov_grow . f exists l )
                    ( __cov_grow . f count l )
                    ( vec_set [i] . f exists l 1 )
                    ( vec_set [i] . f count l
                    + ( __cov_at . f count l ) ( linetab_count_at t l ) )
                } {}
                = l + l 1
            }
            ( __cov_add_branches f t )
            ( __cov_add_funcs f o t )
        }
        F _ → {}
    }
}

// Branch rows arrive grouped by line and numbered from zero within each
// line, which is what makes them addressable across binaries.
@ __cov_add_branches CovFile f LineTab t → v {
    : i n ( linetab_br_rows t )
    : ~ i k 0
    : ~ i line -1
    : ~ i idx 0
    ~ < k n {
        : i l ( linetab_br_at t k LBR_LINE )
        ? != l line { = line l = idx 0 } {}
        ( __cov_branch_add f l idx
        ( linetab_br_at t k LBR_COUNT ) )
        = idx + idx 1
        = k + k 1
    }
}

@ __cov_branch_add CovFile f i line i idx i count → v {
    : ( Vec i ) br . f branches
    : i key | << line 32 idx
    ?? ( map_get [i i] . f branch_at key \ i x → i { ^ ( hash_int x ) } \ i a i b → b { ^ == a b } ) {
        T k → {
            ( vec_put [i] br + k CBR_COUNT + count ( vec_at [i] br + k CBR_COUNT ) )
            ^ v
        }
        F _ → {}
    }
    : ?i _new ( map_set [i i] . f branch_at key ( vec_len [i] br ) \ i x → i { ^ ( hash_int x ) } \ i a i b → b { ^ == a b } )
    ( vec_push [i] br line )
    ( vec_push [i] br idx )
    ( vec_push [i] br count )
}

// Block 0 is the entry block, so its count is the call count.
@ __cov_add_funcs CovFile f GcovObj o LineTab t → v {
    : i n ( linetab_fn_rows t )
    : ~ i k 0
    ~ < k n {
        : i line ( linetab_fn_at t k LFN_LINE )
        : i fi ( linetab_fn_at t k LFN_FN )
        ? > ( gcov_fn_nblocks o fi ) 0 {
            ( __cov_fn_add f ( gcov_fn_name o fi ) line
            ( gcov_block_count o fi 0 ) )
        } {}
        = k + k 1
    }
}

@ __cov_fn_add CovFile f s name i line i called → v {
    : String key ( string_new )
    ( string_push_int key line )
    ( string_push_char key 32 )
    ( string_push_str key name )
    ?? ( map_get [String i] . f func_at key \ String x → i { ^ ( hash_string ( string_data x ) ) } \ String a String b → b { ^ ( string_eq a b ) } ) {
        T k → {
            : CovFn e ( vec_at [CovFn] . f funcs k )
            ( vec_put [CovFn] . f funcs k @ CovFn { ( string_from name ) line + . e called called } )
            ^ v
        }
        F _ → {}
    }
    : ?i _new ( map_set [String i] . f func_at key ( vec_len [CovFn] . f funcs )
    \ String x → i { ^ ( hash_string ( string_data x ) ) } \ String a String b → b { ^ ( string_eq a b ) } )
    ( vec_push [CovFn] . f funcs @ CovFn { ( string_from name ) line called } )
}

// ── Dropping files out of the picture ────────────────────────────
//
// A test binary compiles the whole stdlib in with it. Reporting that as
// the package's coverage would drown the package: the number a maintainer
// acts on is the coverage of the code they wrote.

@ cov_keep_only inout Cov c ( Vec String ) prefixes → v {
    ? == 0 ( vec_len [String] prefixes ) { ^ v } {}
    ( vec_retain [CovFile] . c files \ CovFile f → b {
        ^ ( __cov_matches ( string_data . f path ) prefixes )
    } )
}

@ __cov_matches s path ( Vec String ) prefixes → b {
    : i n ( vec_len [String] prefixes )
    : ~ i k 0
    ~ < k n {
        ?? ( vec_get [String] prefixes k ) {
            T p → ? ( __cov_has_prefix path ( string_data p ) ) { ^ T } {}
            F _ → {}
        }
        = k + k 1
    }
    ^ F
}

@ __cov_has_prefix s path s prefix → b {
    : ( Slice u ) pb ( slice_of_str prefix )
    : ( Slice u ) hb ( slice_of_str path )
    : i n ( slice_len [u] pb )
    ? > n ( slice_len [u] hb ) { ^ F } {}
    : ~ i k 0
    ~ < k n {
        ? != ( slice_byte hb k ) ( slice_byte pb k ) {
            ^ F
        } {}
        = k + k 1
    }
    ^ T
}

// Order the report the way a person reads it: by path.
@ cov_sort inout Cov c → v {
    ( sort_by [CovFile] . c files \ CovFile a CovFile b → i { ^ ( nurl_str_cmp ( string_data . a path ) ( string_data . b path ) ) } )
}

// ── Reading the model back ───────────────────────────────────────

@ cov_file_stat Cov c i idx → CovStat {
    : ~ i lf 0
    : ~ i lh 0
    : ~ i bf 0
    : ~ i bh 0
    : ~ i ff 0
    : ~ i fh 0
    ?? ( vec_get [CovFile] . c files idx ) {
        T f → {
            : i n ( vec_len [i] . f exists )
            : ~ i l 0
            ~ < l n {
                ? != 0 ( __cov_at . f exists l ) {
                    = lf + lf 1
                    ? > ( __cov_at . f count l ) 0 { = lh + lh 1 } {}
                } {}
                = l + l 1
            }
            : i bn ( vec_len [i] . f branches )
            : ~ i k 0
            ~ < k bn {
                = bf + bf 1
                ? > ( __cov_at . f branches + k CBR_COUNT ) 0 { = bh + bh 1 } {}
                = k + k CBR_W
            }
            : i fn ( vec_len [CovFn] . f funcs )
            : ~ i q 0
            ~ < q fn {
                = ff + ff 1
                ?? ( vec_get [CovFn] . f funcs q ) {
                    T e → ? > . e called 0 { = fh + fh 1 } {}
                    F _ → {}
                }
                = q + q 1
            }
        }
        F _ → {}
    }
    ^ @ CovStat { lf lh bf bh ff fh }
}

@ cov_total Cov c → CovStat {
    : ~ i lf 0
    : ~ i lh 0
    : ~ i bf 0
    : ~ i bh 0
    : ~ i ff 0
    : ~ i fh 0
    : i n ( vec_len [CovFile] . c files )
    : ~ i i 0
    ~ < i n {
        : CovStat s ( cov_file_stat c i )
        = lf + lf . s lines_found
        = lh + lh . s lines_hit
        = bf + bf . s branches_found
        = bh + bh . s branches_hit
        = ff + ff . s funcs_found
        = fh + fh . s funcs_hit
        = i + i 1
    }
    ^ @ CovStat { lf lh bf bh ff fh }
}

@ cov_max_line Cov c i idx → i {
    ^ ?? ( vec_get [CovFile] . c files idx ) {
        T f → ? > ( vec_len [i] . f exists ) 0 - ( vec_len [i] . f exists ) 1 0
        F _ → 0
    }
}

@ cov_line_exists Cov c i idx i line → b {
    ^ ?? ( vec_get [CovFile] . c files idx ) {
        T f → != 0 ( __cov_at . f exists line )
        F _ → F
    }
}

@ cov_line_count Cov c i idx i line → i {
    ^ ?? ( vec_get [CovFile] . c files idx ) {
        T f → ( __cov_at . f count line )
        F _ → 0
    }
}

@ cov_branch_rows Cov c i idx → i {
    ^ ?? ( vec_get [CovFile] . c files idx ) {
        T f → / ( vec_len [i] . f branches ) CBR_W
        F _ → 0
    }
}

@ cov_branch_field Cov c i idx i row i field → i {
    ^ ?? ( vec_get [CovFile] . c files idx ) {
        T f → ( __cov_at . f branches + * row CBR_W field )
        F _ → 0
    }
}

@ cov_fn_rows Cov c i idx → i {
    ^ ?? ( vec_get [CovFile] . c files idx ) {
        T f → ( vec_len [CovFn] . f funcs )
        F _ → 0
    }
}

@ cov_fn_name Cov c i idx i row → s {
    ^ ?? ( vec_get [CovFile] . c files idx ) {
        T f → ?? ( vec_get [CovFn] . f funcs row ) {
            T e → ( string_data . e name )
            F _ → ``
        }
        F _ → ``
    }
}

@ cov_fn_line Cov c i idx i row → i {
    ^ ?? ( vec_get [CovFile] . c files idx ) {
        T f → ?? ( vec_get [CovFn] . f funcs row ) { T e → . e line F _ → 0 }
        F _ → 0
    }
}

@ cov_fn_called Cov c i idx i row → i {
    ^ ?? ( vec_get [CovFile] . c files idx ) {
        T f → ?? ( vec_get [CovFn] . f funcs row ) { T e → . e called F _ → 0 }
        F _ → 0
    }
}

// Percentages in tenths, so a report prints one decimal without floating
// point. An empty denominator is 100%: there is nothing left uncovered.
@ cov_pct_tenths i hit i found → i {
    ? <= found 0 { ^ 1000 } {}
    ^ / + * hit 1000 / found 2 found
}
