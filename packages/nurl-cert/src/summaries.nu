// summaries.nu — standard-library summary boundary table & verification (AGORA-1014 / certify M3).
//
// Reads `B.summaryTable` directly from `<formal>/B/Summaries.lean`, scans the
// program's non-assumed own functions in `Program.core` for every library call,
// fails closed if a trusted library call has no row in `B.summaryTable`, and
// builds the per-summary `lib-summary:<name>` ledger rows and `assumed`/`model`
// premise ids. Both `certify` and `verify` run the same check.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `util.nu`
$ `manifest.nu`
$ `coreir.nu`

: LibSumRow {
    String name
    b is_prefix
    String a2_form
    String theorem
    String status
}

@ __sm_eq s a s b → b {
    ^ == 0 ( nurl_str_cmp a b )
}

@ __sm_sw s a s pfx → b {
    ^ != 0 ( nurl_str_starts a pfx )
}

// Read the next double-quoted string starting at or after `pos` within `[0, lim)`.
// Updates `pos` to the byte after the closing quote.
@ __sm_read_q ( Slice u ) tv i lim inout i pos → !String String {
    : ~ i p pos
    ~ & < p lim != ( slice_byte tv p ) 34 {
        = p + p 1
    }
    ? >= p lim { ^ @ !String String { F ( string_from `unexpected end of summaryTable looking for quote` ) } } {}
    = p + p 1
    : String out ( string_new )
    ~ & < p lim != ( slice_byte tv p ) 34 {
        ( string_push_char out ( slice_byte tv p ) )
        = p + p 1
    }
    ? >= p lim { ^ @ !String String { F ( string_from `unterminated string in summaryTable` ) } } {}
    = pos + p 1
    ^ @ !String String { T out }
}

// Skip spaces, tabs, newlines, commas.
@ __sm_skip_ws ( Slice u ) tv i lim inout i pos → i {
    : ~ i p pos
    ~ < p lim {
        : i c ( slice_byte tv p )
        ? | | | | == c 32 == c 9 == c 10 == c 13 == c 44 {
            = p + p 1
        } { break }
    }
    = pos p
    ^ p
}

// Read an identifier token (ASCII letters, digits, `_`, `.`).
@ __sm_read_tok ( Slice u ) tv i lim inout i pos → String {
    ( __sm_skip_ws tv lim pos )
    : ~ i p pos
    : String out ( string_new )
    ~ < p lim {
        : i c ( slice_byte tv p )
        : b is_id | | | & >= c 97 <= c 122 & >= c 65 <= c 90 & >= c 48 <= c 57 | == c 95 == c 46
        ? is_id {
            ( string_push_char out c )
            = p + p 1
        } { break }
    }
    = pos p
    ^ out
}

// Parse `def summaryTable : List SummaryRow := [ ... ]` from `formal/B/Summaries.lean`.
@ cert_parse_summaries_lean s text → !( Vec LibSumRow ) String {
    : i start ( nurl_str_find_from text 0 `def summaryTable : List SummaryRow := [` )
    ? < start 0 {
        ^ @ !( Vec LibSumRow ) String { F ( string_from `formal/B/Summaries.lean: missing def summaryTable` ) }
    } {}
    : i end_pos ( nurl_str_find_from text start `\n]` )
    ? < end_pos 0 {
        ^ @ !( Vec LibSumRow ) String { F ( string_from `formal/B/Summaries.lean: unterminated summaryTable` ) }
    } {}
    : ( Slice u ) tv ( slice_of_str text )
    : ( Vec LibSumRow ) rows ( vec_new [LibSumRow] )
    : ~ i p + start 39
    ~ < p end_pos {
        // Look for UTF-8 `⟨` (bytes 226, 159, 168)
        : ~ b found F
        ~ < + p 2 end_pos {
            ? & & == ( slice_byte tv p ) 226 == ( slice_byte tv + p 1 ) 159 == ( slice_byte tv + p 2 ) 168 {
                = p + p 3
                = found T
                break
            } {}
            = p + p 1
        }
        ? ! found { break } {}
        : String name \ ( __sm_read_q tv end_pos p )
        : String pfx_tok ( __sm_read_tok tv end_pos p )
        : ~ b is_pfx F
        ? ( __sm_eq ( string_data pfx_tok ) `true` ) { = is_pfx T } {
            ? ! ( __sm_eq ( string_data pfx_tok ) `false` ) {
                ^ @ !( Vec LibSumRow ) String { F ( string_from `formal/B/Summaries.lean: invalid isPrefix token` ) }
            } {}
        }
        : String a2_form \ ( __sm_read_q tv end_pos p )
        : String thm \ ( __sm_read_q tv end_pos p )
        : String st_tok ( __sm_read_tok tv end_pos p )
        : ~ String status ( string_new )
        ? ( __sm_eq ( string_data st_tok ) `.proved` ) { = status ( string_from `proved` ) } {
            ? ( __sm_eq ( string_data st_tok ) `.model` ) { = status ( string_from `model` ) } {
                ? ( __sm_eq ( string_data st_tok ) `.assumed` ) { = status ( string_from `assumed` ) } {
                    ^ @ !( Vec LibSumRow ) String { F ( string_from `formal/B/Summaries.lean: invalid status token` ) }
                }
            }
        }
        // Skip the trailing note string
        : String _note \ ( __sm_read_q tv end_pos p )
        ( vec_push [LibSumRow] rows @ LibSumRow { name is_pfx a2_form thm status } )
    }
    ? == ( vec_len [LibSumRow] rows ) 0 {
        ^ @ !( Vec LibSumRow ) String { F ( string_from `formal/B/Summaries.lean: parsed 0 rows from summaryTable` ) }
    } {}
    ^ @ !( Vec LibSumRow ) String { T rows }
}

// Load `B.summaryTable` from `<formal>/B/Summaries.lean`.
@ cert_load_summaries s formal_dir → !( Vec LibSumRow ) String {
    : String p1 ( nc_join formal_dir `B` )
    : String path ( nc_join ( string_data p1 ) `Summaries.lean` )
    : String text ?? ( nc_read ( string_data path ) ) {
        T x → x
        F _ → { ^ @ !( Vec LibSumRow ) String { F ( string_from `cannot read formal/B/Summaries.lean` ) } }
    }
    ^ ( cert_parse_summaries_lean ( string_data text ) )
}

@ __sm_match ( Vec LibSumRow ) table s callee → i {
    : i nt ( vec_len [LibSumRow] table )
    : ~ i k 0
    ~ < k nt {
        : LibSumRow r ( vec_at [LibSumRow] table k )
        ? . r is_prefix {
            ? ( __sm_sw callee ( string_data . r name ) ) { ^ k } {}
        } {
            ? ( __sm_eq callee ( string_data . r name ) ) { ^ k } {}
        }
        = k + k 1
    }
    ^ -1
}

@ __sm_in_list ( Vec String ) xs s name → b {
    : i n ( vec_len [String] xs )
    : ~ i k 0
    ~ < k n {
        ? ( __sm_eq ( string_data ( vec_at [String] xs k ) ) name ) { ^ T } {}
        = k + k 1
    }
    ^ F
}

// Scan `core_text` for every library call made by a non-assumed function of
// the program: its own, and (AGORA-1305) a library function it takes in
// whose body is translated (`libs`, not assumed). Fails closed if `strict`
// is T and any call of a function outside the program has no row in
// `table`.
@ cert_core_lib_summaries s core_text ( Vec LibSumRow ) table ( Vec String ) assumed_names ( Vec String ) libs b strict → !( Vec LibSumRow ) String {
    : CoreIR ir ?? ( core_read core_text ) {
        T x → x
        F e → { ^ @ !( Vec LibSumRow ) String { F e } }
    }
    : ( Vec String ) own ( vec_new [String] )
    : i nf ( vec_len [CoreFn] . ir fns )
    : ~ i fi 0
    ~ < fi nf {
        : CoreFn fn ( vec_at [CoreFn] . ir fns fi )
        ? | ! ( __sm_sw ( string_data . fn file ) `stdlib/` ) & ( __sm_in_list libs ( string_data . fn name ) ) ! ( __sm_in_list assumed_names ( string_data . fn name ) ) {
            ( vec_push [String] own ( string_clone . fn name ) )
        } {}
        = fi + fi 1
    }
    : i nt ( vec_len [LibSumRow] table )
    : ( Vec i ) used ( vec_new [i] )
    : ~ i ti 0
    ~ < ti nt {
        ( vec_push [i] used 0 )
        = ti + ti 1
    }
    = fi 0
    ~ < fi nf {
        : CoreFn fn ( vec_at [CoreFn] . ir fns fi )
        : b is_own ( __sm_in_list own ( string_data . fn name ) )
        : b is_assumed ? is_own ( __sm_in_list assumed_names ( string_data . fn name ) ) F
        ? & is_own ! is_assumed {
            : i nl - ( vec_len [i] . fn wstart ) 1
            : ~ i li 0
            ~ < li nl {
                : i a ( vec_at [i] . fn wstart li )
                : i b0 ( vec_at [i] . fn wstart + li 1 )
                : i nw - b0 a
                : ~ i cidx -1
                ? & >= nw 3 & ( __sm_eq ( string_data ( vec_at [String] . fn words a ) ) `eval` )
                ( __sm_eq ( string_data ( vec_at [String] . fn words + a 1 ) ) `call` ) {
                    = cidx + a 2
                } {
                    ? & >= nw 4 ( __sm_eq ( string_data ( vec_at [String] . fn words + a 2 ) ) `call` ) {
                        = cidx + a 3
                    } {}
                }
                // (AGORA-1315: a copy nurlc never makes is a use of the
                // answer it takes, not a call, in the term: core_copyif_dead)
                ? & >= cidx 0 ( core_copyif_dead ir fn li ) { = cidx -1 } {}
                ? >= cidx 0 {
                    : String callee ( vec_at [String] . fn words cidx )
                    // (AGORA-1187: a library function the program takes in
                    // as an assumed stub is a function of the program's, with
                    // its own `assumed-fn` row, not a library call)
                    ? ! | ( __sm_in_list own ( string_data callee ) ) ( __sm_in_list assumed_names ( string_data callee ) ) {
                        : i ri ( __sm_match table ( string_data callee ) )
                        ? >= ri 0 {
                            ( vec_put [i] used ri 1 )
                        } {
                            ? strict {
                                : String err ( string_from `library summary missing from formal/B/Summaries.lean: ` )
                                ( string_push_str err ( string_data callee ) )
                                ^ @ !( Vec LibSumRow ) String { F err }
                            } {}
                        }
                    } {}
                } {}
                = li + li 1
            }
        } {}
        = fi + fi 1
    }
    : ( Vec LibSumRow ) out ( vec_new [LibSumRow] )
    // (AGORA-1758) the library's own globals, which the term leaves out
    // (core_init_private)
    : i ng ( vec_len [CoreInit] . ir inits )
    : ~ i gk 0
    ~ < gk ng {
        : CoreInit gi ( vec_at [CoreInit] . ir inits gk )
        ? ( core_init_private ir gk ) {
            : String form ( string_from `set at start by ` )
            ( string_push_str form ( string_data . gi func ) )
            ( vec_push [LibSumRow] out @ LibSumRow { ( string_clone . gi global ) F form ( string_from `—` ) ( string_from `library-state` ) } )
        } {}
        = gk + gk 1
    }
    = ti 0
    ~ < ti nt {
        ? != ( vec_at [i] used ti ) 0 {
            : LibSumRow r ( vec_at [LibSumRow] table ti )
            ( vec_push [LibSumRow] out @ LibSumRow {
                ( string_clone . r name ) . r is_prefix ( string_clone . r a2_form )
                ( string_clone . r theorem ) ( string_clone . r status )
            } )
        } {}
        = ti + ti 1
    }
    ^ @ !( Vec LibSumRow ) String { T out }
}

@ cert_lib_summary_id s name → String {
    : String out ( string_from `lib-summary:` )
    ( string_push_str out name )
    ^ out
}

// Build one manifest trust-ledger row for a library summary used by the program.
@ cert_lib_summary_row LibSumRow r s mc → Json {
    : String rid ( cert_lib_summary_id ( string_data . r name ) )
    // (AGORA-1758) a private global of the library's
    ? ( __sm_eq ( string_data . r status ) `library-state` ) {
        : String gw ( string_from `library global ` )
        ( string_push_str gw ( string_data . r name ) )
        ( string_push_str gw `, ` )
        ( string_push_str gw ( string_data . r a2_form ) )
        ^ ( mj_row ( string_data rid ) ( string_data gw )
        `state of the standard library's own functions: no function of the program names it. Neither its making, before main, nor what it holds is in the term or in the claims`
        `the core IR's init line` `the NURL project (assumed)` mc )
    } {}
    : String what ( string_from `library summary ` )
    ( string_push_str what ( string_data . r name ) )
    ? . r is_prefix { ( string_push_str what `*` ) } {}
    ( string_push_str what ` -> ` )
    ( string_push_str what ( string_data . r a2_form ) )
    ( string_push_str what ` [` )
    ( string_push_str what ( string_data . r status ) )
    ( string_push_str what `]` )
    : ~ String why ( string_new )
    : ~ String wh ( string_new )
    : ~ String who ( string_new )
    ? ( __sm_eq ( string_data . r status ) `proved` ) {
        = why ( string_from `Phase B refinement ` )
        ( string_push_str why ( string_data . r theorem ) )
        ( string_push_str why ` (a B.Refines): from related states the model of the code does not go wrong, this A2/A3 form steps, and the results are related` )
        = wh ( string_from `formal/B/Summaries.lean, formal/B/SUMMARIES.md` )
        = who ( string_from `formal/B (` )
        ( string_push_str who ( string_data . r theorem ) )
        ( string_push_str who `)` )
    } {
        ? ( __sm_eq ( string_data . r status ) `model` ) {
            = why ( string_from `Phase B model exists; refinement to this A2/A3 summary is not yet stated` )
            = wh ( string_from `formal/B/Summaries.lean, formal/B/SUMMARIES.md` )
            = who ( string_from `formal/B (model)` )
        } {
            = why ( string_from `C runtime / OS primitive assumed without a Phase B model` )
            = wh ( string_from `stdlib/runtime*.c, formal/B/SUMMARIES.md` )
            = who ( string_from `the NURL project (assumed)` )
        }
    }
    ^ ( mj_row ( string_data rid ) ( string_data what ) ( string_data why ) ( string_data wh ) ( string_data who ) mc )
}

// Return the `lib-summary:<name>` ledger ids for every `assumed` or `model`
// library summary used by the program (included in M claims' premises).
@ cert_lib_summary_premise_ids ( Vec LibSumRow ) used → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    : i n ( vec_len [LibSumRow] used )
    : ~ i k 0
    ~ < k n {
        : LibSumRow r ( vec_at [LibSumRow] used k )
        ? ! ( __sm_eq ( string_data . r status ) `proved` ) {
            ( vec_push [String] out ( cert_lib_summary_id ( string_data . r name ) ) )
        } {}
        = k + k 1
    }
    ^ out
}
