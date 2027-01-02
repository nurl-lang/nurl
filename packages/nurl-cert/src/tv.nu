// tv.nu — pure NURL drop validator and Lean `D.FnCFG` extractor for formal
// phase D (AGORA-1017). Replaces tools/ncore/tvdrops.py + tools/ncore/tvir.py
// on the compilation and certification path (P12: zero Python).
//
// Performs full D0 / D0b / D0c / D0d / D1 validation in polynomial time via
// abstract interpretation over formal/D/Path.lean's `D.Abs` lattice, emitting
// a witnessed `D.FnCFG` for every validated function so Lean's kernel
// (`D.checkCFGs`, `decide +kernel`) proves safety on every path.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/hashmap.nu`
$ `util.nu`
$ `llvm_ir.nu`
$ `tv_core.nu`
$ `tv_env.nu`
$ `tv_end.nu`
$ `tv_raw.nu`
$ `tv_box.nu`
$ `tv_view.nu`
$ `tv_put.nu`
$ `tv_flag.nu`
$ `tv_count.nu`
$ `tv_copy.nu`
$ `tv_path.nu`
$ `tv_glue.nu`
$ `tv_helpers.nu`
$ `tv_cenv.nu`
$ `tv_own.nu`
$ `tv_says.nu`
$ `tv_dead.nu`
$ `tv_init.nu`
$ `tv_null.nu`
$ `tv_take.nu`
$ `tv_envj.nu`

// ── Panic & untracked predicates ─────────────────────────────────────

// (AGORA-1106) A runtime call that cannot start a panic by its arguments
// (stdlib/runtime_core.c): `nurl_closure_drop` of a null environment returns
// at once; `nurl_vec_drop` with no element dropper frees and calls nothing;
// `nurl_vec_clone` with no element cloner allocates and copies.
@ __tv_call_args_nopanic LlCall pc → b {
    : i na ( vec_len [String] . pc raw_args )
    ? & ( nc_is . pc callee `@nurl_closure_drop` ) == na 1 {
        : String a0 ( string_trim ( vec_at [String] . pc raw_args 0 ) )
        ^ ( string_ends_with a0 ` null` )
    } {}
    // (`nurl_vec_clone` with no element cloner: it allocates and copies;
    // an allocation that fails aborts the process, `nurl__oom`, and nothing
    // unwinds: AGORA-1109)
    ? & | | ( nc_is . pc callee `@nurl_vec_drop` ) ( nc_is . pc callee `@nurl_vec_drop_dtor` ) ( nc_is . pc callee `@nurl_vec_clone` ) >= na 2 {
        : String a1 ( string_trim ( vec_at [String] . pc raw_args 1 ) )
        ^ ( string_ends_with a1 ` null` )
    } {}
    ^ F
}

// (AGORA-1106) A drop-if call's wrapper (`@__dropif_T`) that may panic:
// the destructor it runs may. The wrapper is read by what it calls
// (tv_ctx_load_may_panic's fixpoint), not exempt as a callee is
// (review of github#2534).
@ __tv_dropif_can_panic TvCtx ctx s line → b {
    : LlCall pc ( ll_parse_call line )
    ? ! & . pc is_call . pc has_callee { ^ T } {}
    : i n ( string_len . pc callee )
    ? | < n 2 ! ( string_starts_with . pc callee `@` ) { ^ T } {}
    // (AGORA-1206) nurlc's raw text release is a load, a null store and
    // `nurl_free`: it starts no panic, summary or not
    ? ( nc_is . pc callee `@__nurl_rawstr_release` ) { ^ F } {}
    : String nm ( string_substr . pc callee 1 - n 1 )
    : s ns ( string_data nm )
    ? ! . ctx has_may_panic { ^ T } {}
    ^ | ( ll_map_has . ctx may_panic ns ) ! ( ll_map_has . ctx known_fn ns )
}

// May the call on line `l` panic?
@ __tv_line_panics TvCtx ctx s l → b {
    ? < ( nurl_str_find l `call ` ) 0 { ^ F } {}
    : LlCall c ( ll_parse_call l )
    ? ! . c is_call { ^ F } {}
    // (told not to, a copy or a release runs nothing)
    : b told && > ( vec_len [String] . c raw_args ) 0 | ( nc_is ( string_trim ( vec_at [String] . c raw_args 0 ) ) `i1 false` ) ( nc_is ( string_trim ( vec_at [String] . c raw_args 0 ) ) `i1 0` )
    ? && told | ( string_starts_with . c callee `@__nurl_cloneif_` ) | ( string_starts_with . c callee `@__dropifv_` ) ( string_starts_with . c callee `@__dropif_` ) { ^ F } {}
    // (nurlc's release by value, `@__dropifv_T(i1 …, T %v)`, runs the destructor as the other does)
    ? | ( ll_names_drop l ) ( string_starts_with . c callee `@__dropifv_` ) { ^ ( __tv_dropif_can_panic ctx l )
    } {}
    ^ && ( __tv_can_panic ctx ( string_data . c callee ) ) ! ( __tv_call_args_nopanic c )
}

// (`@__nurl_cloneif_T` copies by `@__nurl_clone_T` where its flag holds, so it
// may stop where that one may: with an element cloner that runs code.)
@ __tv_can_panic TvCtx ctx s callee → b {
    : i n ( nurl_str_len callee )
    ? == n 0 { ^ T } {}
    : ( Slice u ) t ( slice_of_str callee )
    ? != ( slice_byte t 0 ) 64 { ^ T } {}
    ? && . ctx has_may_panic != 0 ( nurl_str_starts callee `@__nurl_cloneif` ) {
        : ~ i us 15
        ~ && < us n != ( slice_byte t us ) 95 { = us + us 1 }
        : String clone ( string_from `__nurl_clone` )
        ( string_push_window clone t us - n us )
        ^ | ( ll_map_has . ctx may_panic ( string_data clone ) ) ! ( ll_map_has . ctx known_fn ( string_data clone ) )
    } {}
    ? ( _tv_nopanic_callee callee ) { ^ F } {}
    : String nm ( ll_cut t 1 - n 1 )
    : s ns ( string_data nm )
    ? ! . ctx has_may_panic { ^ T } {}
    ^ | ( ll_map_has . ctx may_panic ns ) ! ( ll_map_has . ctx known_fn ns )
}

@ __tv_has_jraw String l → b {
    // (nearly all name none of the journal's: asked once)
    ? ! ( string_contains l `@nurl_journal_` ) { ^ F } {}
    ^ | | | ( string_contains l `@nurl_journal_push(` ) ( string_contains l `@nurl_journal_push_drop(` )
    | ( string_contains l `@nurl_journal_push_slice(` ) ( string_contains l `@nurl_journal_forget(` )
    ( string_contains l `@nurl_journal_disown(` )
}

@ __tv_has_untracked String l b sym i kind → b {
    // (asked of every line, and nearly always no: the helpers by what they share, first, of a line that
    // names a symbol; the three instructions of one that is of no kind known, 0)
    ? && && sym ( string_contains l `__nurl_` ) || || ( string_contains l `__nurl_clear_if` ) ( string_contains l `__nurl_hown` ) ( string_contains l `__nurl_set_if` ) { ^ T } {}
    ? != kind 0 { ^ F } {}
    ^ || || ( string_contains l `invoke ` ) ( string_contains l `indirectbr` ) ( string_contains l `resume ` )
}

// A call's result released but for the field read out of it, whose value has
// no empty state to leave behind (`drop__T.but<k>.if(i1 fl, T v)`, AGORA-1475):
// a value released in part, which the model has no word for (`__tv_but_norm` reads what it
// can before the walk). Read as a call that only reads its argument, a second release of the
// rest would go unseen.
@ __tv_is_drop_but String l → b {
    ^ && ( string_contains l `.but` ) && ( string_contains l `drop__` ) ( string_contains l `.if(i1 ` )
}

@ __tv_is_switch s line → b {
    : ( Slice u ) t ( slice_of_str line )
    : i n ( slice_len [u] t )
    : i a ( ll_skip_ws t 0 n )
    ? ! ( ll_at t a `switch` ) { ^ F } {}
    : i af + a 6
    ^ | >= af n ! | | ( ll_is_alpha ( slice_byte t af ) ) ( ll_is_digit ( slice_byte t af ) ) == ( slice_byte t af ) 95
}

@ __tv_is_scalar_ty s ty → b {
    ? | | | != 0 ( nurl_str_eq ty `half` ) != 0 ( nurl_str_eq ty `float` )
    | != 0 ( nurl_str_eq ty `double` ) != 0 ( nurl_str_eq ty `fp128` )
    != 0 ( nurl_str_eq ty `x86_fp80` ) { ^ T } {}
    : ( Slice u ) t ( slice_of_str ty )
    : i n ( slice_len [u] t )
    ? | < n 2 != ( slice_byte t 0 ) 105 { ^ F } {}
    : ~ i k 1
    ~ < k n {
        ? ! ( ll_is_digit ( slice_byte t k ) ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

// ── Pointer-root alias analysis (exact port of tvdrops.py ptr_root) ──

: TvPtrInfo {
    ( HashMap String i ) local
    ( HashMap String i ) params
    ( HashMap String i ) def_idx
    ( Vec String ) def_rhs
    ( Vec String ) all_lines
    ( Vec String ) pti_srcs
    b pti_has_unknown
    // cache: 0 = uncomputed, 1 = other, 2 = local, 3 = unknown
    ( HashMap String i ) root_cache
    // frame_ptrtoint: 1-element handle [0 = uncomputed, 1 = computing/true, 2 = false]
    ( Vec i ) fpti_state
    // 1-element handle: how many times a walk met a register already on its
    // path (a cycle); a result computed with no such meeting is exact and cached
    ( Vec i ) cyc_hits
    // (AGORA-1126) the call results that are views of the arguments the
    // call lends back whole (__tv_lent_call_view): never a temporary of the
    // caller's, whatever the callee's summary says of a fresh result
    ( HashMap String i ) lviews
    // (AGORA-1126) a call's result that may be a view of any of several of
    // the arguments it lends back whole (`pick a b`) -> how many slots
    // `mv_slot` holds for it, keyed `<reg>\t<k>`: those arguments' values'
    // (-1: one the walk does not follow). A read of it reads every one. A
    // register names the same values on every path (SSA; a load's slot is
    // its own, vslot_map): the slots each visit finds are added up
    ( HashMap String i ) mv_n
    ( HashMap String i ) mv_slot
    // (AGORA-1970) slot of the frame -> 1 + the place in `once_val` of the register it is
    // only ever given, 0 where it may be given anything (__tv_once_scan, which leaves an
    // entry of the name `` when it is done)
    ( HashMap String i ) once
    ( Vec String ) once_val
}

// The local slot (an alloca) the address `p` points into, followed back
// through `getelementptr` and `bitcast`. `` when it reaches what is no
// local slot's address: a global or constant, a parameter, a load, a field
// of an aggregate value (`extractvalue`), a call (the analysis's standing
// premise, as for a whole slot: a slot's address is not stored or handed
// to a call that hands it back). `?` when it
// cannot tell: a `phi` or `select` (either way may be into a slot), any
// other definition, a line it cannot read, or a chain longer than the
// function's definitions (no SSA chain is). A caller must take `?` as
// "may be into any slot", never as "into none".
@ __tv_local_base TvPtrInfo pi s p0 → String {
    : ~ String p ( string_from p0 )
    : i ndef ( vec_len [String] . pi def_rhs )
    : ~ i hops 0
    ~ <= hops ndef {
        : s ps ( string_data p )
        ? ! ( string_starts_with p `%` ) { ^ ( string_new ) } {}
        : i di ( ll_map_get . pi def_idx ps )
        : String d ? >= di 0 ( string_clone ( vec_at [String] . pi def_rhs di ) ) ( string_new )
        ? | ( ll_map_has . pi local ps ) ( string_starts_with d `alloca ` ) { ^ p } {}
        ? < di 0 { ^ ? ( ll_map_has . pi params ps ) ( string_new ) ( string_from `?` ) } {}
        ? | | ( string_starts_with d `load ` ) ( string_starts_with d `extractvalue ` ) ( __tv_is_call_rhs d ) { ^ ( string_new ) } {}
        ? ( string_starts_with d `getelementptr ` ) {
            : ( Slice u ) dt ( slice_of_str ( string_data d ) )
            : i dn ( slice_len [u] dt )
            : ~ i off 14
            ? ( ll_at dt off `inbounds ` ) { = off + off 9 } {}
            : ( Vec String ) gops ( ll_split_top dt off dn )
            ? < ( vec_len [String] gops ) 2 { ^ ( string_from `?` ) } {}
            = p ( ll_arg_value ( string_data ( vec_at [String] gops 1 ) ) )
        } {
            ? ( string_starts_with d `bitcast ` ) {
                ?? ( string_index_of d ` to ` ) {
                    T ti → { = p ( ll_last_word ( string_data ( string_substr d 0 ti ) ) ) }
                    F → { ^ ( string_from `?` ) }
                }
            } { ^ ( string_from `?` ) }
        }
        = hops + hops 1
    }
    ^ ( string_from `?` )
}

// Is `op` the instruction of a definition's right side `rhs`, whatever the spaces before it? (A call's is the
// word behind `tail`, `musttail` or `notail`.)
@ __tv_op_is String rhs s op → b {
    : String w ( ll_first_word ( string_data rhs ) )
    ? ! | | ( nc_is w `tail` ) ( nc_is w `musttail` ) ( nc_is w `notail` ) { ^ ( nc_is w op ) } {}
    : String t ( string_trim rhs )
    ^ ( nc_is ( ll_first_word ( string_data ( string_substr t ( string_len w ) - ( string_len t ) ( string_len w ) ) ) ) op )
}

// Is a definition's right-hand side a call (`call …`, `tail call …`,
// `notail call …`, `musttail call …`)?
@ __tv_is_call_rhs String d → b {
    ? ( string_starts_with d `call ` ) { ^ T } {}
    ? ( string_starts_with d `tail call ` ) { ^ T } {}
    ? ( string_starts_with d `notail call ` ) { ^ T } {}
    ^ ( string_starts_with d `musttail call ` )
}

@ __tv_ptr_root TvPtrInfo pi s p ( Vec String ) seen → i {
    : i cached ( ll_map_get . pi root_cache p )
    ? > cached 0 { ^ cached } {}
    : i pn ( nurl_str_len p )
    ? == pn 0 { ^ 3 } {}
    // cycle check
    : i ns ( vec_len [String] seen )
    : ~ i si 0
    ~ < si ns {
        ? ( nc_is ( vec_at [String] seen si ) p ) {
            ( vec_set [i] . pi cyc_hits 0 + ( vec_at [i] . pi cyc_hits 0 ) 1 )
            ^ 3
        } {}
        = si + si 1
    }
    : i hits0 ( vec_at [i] . pi cyc_hits 0 )
    : ( Slice u ) pt ( slice_of_str p )
    // Not starting with `%`: global / constant / null -> "other" (1)
    ? != ( slice_byte pt 0 ) 37 {
        ( ll_map_set . pi root_cache p 1 )
        ^ 1
    } {}
    ( vec_push [String] seen ( string_from p ) )
    : ~ i res 3
    : i di ( ll_map_get . pi def_idx p )
    : String d ? >= di 0 ( string_clone ( vec_at [String] . pi def_rhs di ) ) ( string_new )
    ? | ( ll_map_has . pi local p ) ( string_starts_with d `alloca ` ) {
        = res 2
    } {
        ? ( ll_map_has . pi params p ) {
            = res 1
        } {
            ? ( string_starts_with d `getelementptr ` ) {
                : ( Slice u ) dt ( slice_of_str ( string_data d ) )
                : i dn ( slice_len [u] dt )
                : ~ i off 14
                ? ( ll_at dt off `inbounds ` ) { = off + off 9 } {}
                : ( Vec String ) ops ( ll_split_top dt off dn )
                ? > ( vec_len [String] ops ) 1 {
                    : String base ( ll_arg_value ( string_data ( vec_at [String] ops 1 ) ) )
                    = res ( __tv_ptr_root pi ( string_data base ) seen )
                } {}
            } {
                ? | ( string_starts_with d `bitcast ` ) ( string_starts_with d `addrspacecast ` ) {
                    // `... (%reg) to ...`
                    ?? ( string_index_of d ` to ` ) {
                        T ti → {
                            : String pre ( string_substr d 0 ti )
                            : String src ( ll_last_word ( string_data pre ) )
                            ? ( ll_is_reg ( string_data src ) ) {
                                = res ( __tv_ptr_root pi ( string_data src ) seen )
                            } {}
                        }
                        F → {}
                    }
                } {
                    ? ( string_starts_with d `load ` ) {
                        : String full ( string_from p )
                        ( string_push_str full ` = ` )
                        ( string_push_str full ( string_data d ) )
                        : LlLoad ml ( ll_parse_load ( string_data full ) )
                        ? == . ml status 1 {
                            : s addr ( string_data . ml ptr )
                            ? ( ll_map_has . pi local addr ) {
                                : ~ b any_st F
                                : ~ b all_other T
                                : i nl ( vec_len [String] . pi all_lines )
                                : ~ i li 0
                                ~ < li nl {
                                    : LlStore ms ( ll_parse_store ( string_data ( vec_at [String] . pi all_lines li ) ) )
                                    // (a store into the slot itself or into a
                                    // field of it: the whole slot's value is made
                                    // of both)
                                    ? == . ms status 1 {
                                        : String sb ( __tv_local_base pi ( string_data . ms ptr ) )
                                        // (a store it cannot place may be into this slot)
                                        ? ( nc_is sb `?` ) { = any_st T = all_other F } {}
                                        ? ( nc_is sb addr ) {
                                            = any_st T
                                            ? ( ll_is_reg ( string_data . ms val ) ) {
                                                ? != ( __tv_ptr_root pi ( string_data . ms val ) seen ) 1 { = all_other F } {}
                                            } {}
                                        } {}
                                    } {}
                                    = li + li 1
                                }
                                ? & any_st all_other { = res 1 } {}
                            } {
                                ? ( string_starts_with . ml ptr `@` ) {
                                    : ~ b all_other T
                                    : i nl ( vec_len [String] . pi all_lines )
                                    : ~ i li 0
                                    ~ < li nl {
                                        : String ln ( string_clone ( vec_at [String] . pi all_lines li ) )
                                        : LlStore ms ( ll_parse_store ( string_data ln ) )
                                        ? & == . ms status -1 ( string_contains ln addr ) {
                                            = all_other F
                                        } {
                                            ? & == . ms status 1 ( nc_is . ms ptr addr ) {
                                                ? ( string_starts_with . ms val `%` ) {
                                                    ? != ( __tv_ptr_root pi ( string_data . ms val ) seen ) 1 { = all_other F } {}
                                                } {}
                                            } {}
                                        }
                                        = li + li 1
                                    }
                                    ? all_other { = res 1 } {}
                                } {
                                    // (a field of a local slot, `getelementptr` /
                                    // `bitcast` from its alloca - nurlc reads a
                                    // field of a struct binding in place: outside
                                    // when every store into that slot's memory,
                                    // whole or into a field, stores a value from
                                    // outside, as a load of the whole slot is)
                                    // (`?`: no slot it can name - the address's own
                                    // root below decides, as for any pointer)
                                    : String lb ( __tv_local_base pi addr )
                                    ? & > ( string_len lb ) 0 ! ( nc_is lb `?` ) {
                                        : ~ b any_st F
                                        : ~ b all_other T
                                        : i nl ( vec_len [String] . pi all_lines )
                                        : ~ i li 0
                                        ~ < li nl {
                                            : LlStore ms ( ll_parse_store ( string_data ( vec_at [String] . pi all_lines li ) ) )
                                            ? == . ms status 1 {
                                                : String sb ( __tv_local_base pi ( string_data . ms ptr ) )
                                                // (a store it cannot place may be into this slot)
                                                ? ( nc_is sb `?` ) { = any_st T = all_other F } {}
                                                ? ( nc_is sb ( string_data lb ) ) {
                                                    = any_st T
                                                    ? ( ll_is_reg ( string_data . ms val ) ) {
                                                        ? != ( __tv_ptr_root pi ( string_data . ms val ) seen ) 1 { = all_other F } {}
                                                    } {}
                                                } {}
                                            } {}
                                            = li + li 1
                                        }
                                        ? & any_st all_other { = res 1 } {}
                                    } {
                                        ? == ( __tv_ptr_root pi addr seen ) 1 { = res 1 } {}
                                    }
                                }
                            }
                        } {}
                    } {
                        ? ( string_starts_with d `extractvalue ` ) {
                            : ( Slice u ) dt ( slice_of_str ( string_data d ) )
                            : ( Vec String ) ops ( ll_split_top dt 13 ( slice_len [u] dt ) )
                            ? > ( vec_len [String] ops ) 1 {
                                : String base ( ll_arg_value ( string_data ( vec_at [String] ops 0 ) ) )
                                ? & > ( string_len base ) 0 == ( __tv_ptr_root pi ( string_data base ) seen ) 1 {
                                    = res 1
                                } {}
                            } {}
                        } {
                            // call
                            : String cline ( string_from `  ` )
                            ( string_push_str cline ( string_data d ) )
                            : LlCall pc ( ll_parse_call ( string_data cline ) )
                            ? & . pc is_call . pc has_args {
                                : ~ b all_out T
                                : i na ( vec_len [String] . pc raw_args )
                                : ~ i ai 0
                                ~ & < ai na all_out {
                                    : String a ( string_clone ( vec_at [String] . pc raw_args ai ) )
                                    : String ty ( ll_first_word ( string_data a ) )
                                    : String w ( ll_last_word ( string_data a ) )
                                    ? ( __tv_is_scalar_ty ( string_data ty ) ) {
                                        ? ( ll_is_reg ( string_data w ) ) {
                                            ? ( __tv_frame_ptrtoint pi ) { = all_out F } {}
                                        } {}
                                    } {
                                        ? ( ll_is_reg ( string_data w ) ) {
                                            ? != ( __tv_ptr_root pi ( string_data w ) seen ) 1 { = all_out F } {}
                                        } {
                                            ? ( string_contains a `%` ) { = all_out F } {}
                                        }
                                    }
                                    = ai + ai 1
                                }
                                ? all_out { = res 1 } {}
                            } {}
                        }
                    }
                }
            }
        }
    }
    : ?String _pop ( vec_pop [String] seen )
    // Cache every result whose walk met no cycle (an intermediate one too: a
    // chain of definitions each naming the previous twice is then linear,
    // not exponential); one that met a cycle stays uncached
    ? == ( vec_at [i] . pi cyc_hits 0 ) hits0 {
        ( ll_map_set . pi root_cache p res )
    } {}
    ^ res
}

@ __tv_frame_ptrtoint TvPtrInfo pi → b {
    : i st ( vec_at [i] . pi fpti_state 0 )
    ? == st 1 { ^ T } {}
    ? == st 2 { ^ F } {}
    ( vec_set [i] . pi fpti_state 0 1 )
    ? . pi pti_has_unknown { ^ T } {}
    : i np ( vec_len [String] . pi pti_srcs )
    : ~ i k 0
    ~ < k np {
        : String psrc ( string_clone ( vec_at [String] . pi pti_srcs k ) )
        : ( Vec String ) seen ( vec_new [String] )
        ? != ( __tv_ptr_root pi ( string_data psrc ) seen ) 1 {
            ^ T
        } {}
        = k + k 1
    }
    ( vec_set [i] . pi fpti_state 0 2 )
    ^ F
}

// (AGORA-1106) Is `p` an address into memory the frame does not own: a
// global, or a pointer-typed parameter (a closure's environment), reached
// through `getelementptr` and `bitcast` only? Not a by-value parameter's
// field (an owned parameter's storage is the frame's), not a load or an
// `extractvalue` (review of github#2534).
@ tv_view_root TvPtrInfo pi ( Vec String ) ptypes s p0 → b {
    : ~ String p ( string_from p0 )
    : ~ i hops 0
    ~ < hops 32 {
        : s ps ( string_data p )
        ? == 0 ( nurl_str_len ps ) { ^ F } {}
        ? ( string_starts_with p `@` ) { ^ T } {}
        ? ! ( string_starts_with p `%` ) { ^ F } {}
        : i pix ( ll_map_get . pi params ps )
        ? >= pix 0 {
            ? >= pix ( vec_len [String] ptypes ) { ^ F } {}
            : String pty ( string_trim ( vec_at [String] ptypes pix ) )
            ^ | ( nc_is pty `ptr` ) ( string_ends_with pty `*` )
        } {}
        : i di ( ll_map_get . pi def_idx ps )
        ? < di 0 { ^ F } {}
        : String d ( string_clone ( vec_at [String] . pi def_rhs di ) )
        ? ( string_starts_with d `getelementptr ` ) {
            : ( Slice u ) dt ( slice_of_str ( string_data d ) )
            : i dn ( slice_len [u] dt )
            : ~ i off 14
            ? ( ll_at dt off `inbounds ` ) { = off + off 9 } {}
            : ( Vec String ) gops ( ll_split_top dt off dn )
            ? < ( vec_len [String] gops ) 2 { ^ F } {}
            = p ( ll_arg_value ( string_data ( vec_at [String] gops 1 ) ) )
        } {
            ? ( string_starts_with d `bitcast ` ) {
                ?? ( string_index_of d ` to ` ) {
                    T ti → { = p ( ll_last_word ( string_data ( string_substr d 0 ti ) ) ) }
                    F → { ^ F }
                }
            } { ^ F }
        }
        = hops + hops 1
    }
    ^ F
}

@ tv_ptr_root TvPtrInfo pi s p → i {
    : ( Vec String ) seen ( vec_new [String] )
    ^ ( __tv_ptr_root pi p seen )
}

// ── D0d: arm regions and temporary protection ────────────────────────

// Check whether block index `bi` is in sorted/unsorted list `v`.
@ __tv_arm_regions LlFn f → ( Vec ( Vec i ) ) {
    // Returns alternating [then_only_0, else_only_0, then_only_1, else_only_1, ...]
    : ( Vec ( Vec i ) ) out ( vec_new [( Vec i )] )
    : i nb ( vec_len [LlBlock] . f blocks )
    : ( HashMap String i ) lab_idx ( map_new [String i] )
    : ~ i bi 0
    ~ < bi nb {
        ( ll_map_set lab_idx ( string_data . ( vec_at [LlBlock] . f blocks bi ) label ) bi )
        = bi + bi 1
    }
    : ( Vec ( Vec i ) ) succs ( vec_new [( Vec i )] )
    = bi 0
    ~ < bi nb {
        : ( Vec i ) sc ( vec_new [i] )
        : LlBlock blk ( vec_at [LlBlock] . f blocks bi )
        : i nl ( vec_len [String] . blk lines )
        : ~ i li 0
        ~ < li nl {
            : s ln ( string_data ( vec_at [String] . blk lines li ) )
            ? ( ll_is_br ln ) {
                : LlBrCond bc ( ll_br_cond ln )
                ? . bc ok {
                    : i ti ( ll_map_get lab_idx ( string_data . bc t_lab ) )
                    : i ei ( ll_map_get lab_idx ( string_data . bc e_lab ) )
                    ? >= ti 0 { ( vec_push [i] sc ti ) } {}
                    ? >= ei 0 { ( vec_push [i] sc ei ) } {}
                } {
                    ?? ( ll_br ln ) {
                        T bl → {
                            : i ti ( ll_map_get lab_idx ( string_data bl ) )
                            ? >= ti 0 { ( vec_push [i] sc ti ) } {}
                        }
                        F → {}
                    }
                }
            } {}
            = li + li 1
        }
        ( vec_push [( Vec i )] succs sc )
        = bi + bi 1
    }
    // (each branch's reach marked with its own generation `g` in two
    // arrays made once: a block is reached when its mark is `g`, so no
    // array is cleared or made again per branch; and only blocks past the
    // branch's, the only ones a reach marks, are read back)
    : ~ ( Vec i ) rt ( vec_new [i] )
    : ~ ( Vec i ) re ( vec_new [i] )
    : ~ i k 0
    ~ < k nb { ( vec_push [i] rt 0 ) ( vec_push [i] re 0 ) = k + k 1 }
    : ~ i g 0
    = bi 0
    ~ < bi nb {
        : LlBlock blk ( vec_at [LlBlock] . f blocks bi )
        : i nl ( vec_len [String] . blk lines )
        : ~ i li 0
        ~ < li nl {
            ? ( ll_is_br ( string_data ( vec_at [String] . blk lines li ) ) ) {
                : LlBrCond bc ( ll_br_cond ( string_data ( vec_at [String] . blk lines li ) ) )
                ? & & . bc ok ( string_starts_with . bc t_lab `then_` ) ( string_starts_with . bc e_lab `else_` ) {
                    : i ti ( ll_map_get lab_idx ( string_data . bc t_lab ) )
                    : i ei ( ll_map_get lab_idx ( string_data . bc e_lab ) )
                    // Forward reach from ti (index > bi) and ei (index > bi)
                    = g + g 1
                    : ( Vec i ) todo ( vec_new [i] )
                    ? > ti bi { ( vec_push [i] todo ti ) } {}
                    ~ > ( vec_len [i] todo ) 0 {
                        : i cur ?? ( vec_pop [i] todo ) { T x → x F → -1 }
                        ? & > cur bi != ( vec_at [i] rt cur ) g {
                            ( vec_set [i] rt cur g )
                            : ( Vec i ) sc ( vec_at [( Vec i )] succs cur )
                            : i ns ( vec_len [i] sc )
                            : ~ i si 0
                            ~ < si ns { ( vec_push [i] todo ( vec_at [i] sc si ) ) = si + si 1 }
                        } {}
                    }
                    ? > ei bi { ( vec_push [i] todo ei ) } {}
                    ~ > ( vec_len [i] todo ) 0 {
                        : i cur ?? ( vec_pop [i] todo ) { T x → x F → -1 }
                        ? & > cur bi != ( vec_at [i] re cur ) g {
                            ( vec_set [i] re cur g )
                            : ( Vec i ) sc ( vec_at [( Vec i )] succs cur )
                            : i ns ( vec_len [i] sc )
                            : ~ i si 0
                            ~ < si ns { ( vec_push [i] todo ( vec_at [i] sc si ) ) = si + si 1 }
                        } {}
                    }
                    : ( Vec i ) t_only ( vec_new [i] )
                    : ( Vec i ) e_only ( vec_new [i] )
                    = k + bi 1
                    ~ < k nb {
                        : b in_t == ( vec_at [i] rt k ) g
                        : b in_e == ( vec_at [i] re k ) g
                        ? & in_t ! in_e { ( vec_push [i] t_only k ) } {}
                        ? & in_e ! in_t { ( vec_push [i] e_only k ) } {}
                        = k + k 1
                    }
                    ( vec_push [( Vec i )] out t_only )
                    ( vec_push [( Vec i )] out e_only )
                } {}
            } {}
            = li + li 1
        }
        = bi + bi 1
    }
    ^ out
}

@ __tv_frame_local TvPtrInfo pi s p ( Vec String ) seen → b {
    : i pn ( nurl_str_len p )
    ? == pn 0 { ^ F } {}
    : ( Slice u ) pt ( slice_of_str p )
    ? != ( slice_byte pt 0 ) 37 { ^ F } {}
    : i ns ( vec_len [String] seen )
    : ~ i si 0
    ~ < si ns {
        ? ( nc_is ( vec_at [String] seen si ) p ) { ^ F } {}
        = si + si 1
    }
    : i di ( ll_map_get . pi def_idx p )
    ? < di 0 { ^ F } {}
    : String d ( string_clone ( vec_at [String] . pi def_rhs di ) )
    ? ( string_starts_with d `alloca ` ) { ^ T } {}
    ( vec_push [String] seen ( string_from p ) )
    : ~ b res F
    ? ( string_starts_with d `getelementptr ` ) {
        : ( Slice u ) dt ( slice_of_str ( string_data d ) )
        : ~ i off 14
        ? ( ll_at dt off `inbounds ` ) { = off + off 9 } {}
        : ( Vec String ) ops ( ll_split_top dt off ( slice_len [u] dt ) )
        ? > ( vec_len [String] ops ) 1 {
            : String base ( ll_arg_value ( string_data ( vec_at [String] ops 1 ) ) )
            = res ( __tv_frame_local pi ( string_data base ) seen )
        } {}
    } {
        ? | ( string_starts_with d `bitcast ` ) ( string_starts_with d `addrspacecast ` ) {
            ?? ( string_index_of d ` to ` ) {
                T ti → {
                    : String pre ( string_substr d 0 ti )
                    : String src ( ll_last_word ( string_data pre ) )
                    ? ( ll_is_reg ( string_data src ) ) {
                        = res ( __tv_frame_local pi ( string_data src ) seen )
                    } {}
                }
                F → {}
            }
        } {}
    }
    : ?String _pop ( vec_pop [String] seen )
    ^ res
}

// D0d: check never-moved call temporaries. Returns empty string if ok, else mismatch message.
@ __tv_check_temps LlFn f LlMod m TvCtx ctx TvPtrInfo pi inout String treg → String {
    // (a temporary is protected in the function, so in each of its definitions)
    : String fkey ( tv_def_of ( string_data . f name ) )
    : i nt ( vec_len [TvProtTemp] . ctx prot_temps )
    : ~ i ti 0
    ~ < ti nt {
        : TvProtTemp pt ( vec_at [TvProtTemp] . ctx prot_temps ti )
        ? ( string_eq . pt fn_name fkey ) {
            : String c1 ( string_from `@__nurl_fn.` )
            ( string_push_str c1 ( string_data . pt callee ) )
            : String c2 ( string_from `@` )
            ( string_push_str c2 ( string_data . pt callee ) )
            : ~ String reg ( string_new )
            : ~ i pass 0
            ~ & < pass 2 == 0 ( string_len reg ) {
                : s cand ? == pass 0 ( string_data c1 ) ( string_data c2 )
                : ( Vec String ) hits ( vec_new [String] )
                : i nl ( vec_len [String] . pi all_lines )
                : ~ i li 0
                ~ < li nl {
                    : LlCall pc ( ll_parse_call ( string_data ( vec_at [String] . pi all_lines li ) ) )
                    ? & . pc has_callee ( nc_is . pc callee cand ) {
                        ( vec_push [String] hits ( string_clone . pc res ) )
                    } {}
                    = li + li 1
                }
                ? > ( vec_len [String] hits ) 0 {
                    ? & == ( vec_len [String] hits ) . pt n & >= . pt k 1 <= . pt k . pt n {
                        = reg ( string_clone ( vec_at [String] hits - . pt k 1 ) )
                    } {}
                    = pass 2
                } {
                    = pass + pass 1
                }
            }
            ? > ( string_len reg ) 0 {
                // Propagate non-cloning cloneif/cloneifk aliases to fixpoint
                : ( HashMap String i ) regs_map ( map_new [String i] )
                : ( Vec String ) regs_list ( vec_new [String] )
                ( ll_map_set regs_map ( string_data reg ) 1 )
                ( vec_push [String] regs_list ( string_clone reg ) )
                : ~ b grew T
                : i nl ( vec_len [String] . pi all_lines )
                ~ grew {
                    = grew F
                    : ~ i li 0
                    ~ < li nl {
                        : s ln ( string_data ( vec_at [String] . pi all_lines li ) )
                        : ~ i ki 0
                        ~ < ki 2 {
                            : LlClone mc ( ll_cloneif ln == ki 1 )
                            ? == . mc status 1 {
                                : ~ b nocl F
                                ? == ki 1 {
                                    : i kv ( ll_map_get . m consts ( string_data . mc key ) )
                                    ? == kv 0 { = nocl T } {}
                                    ? | ( nc_is . mc cond `false` ) ( nc_is . mc cond `0` ) { = nocl T } {}
                                } {
                                    ? | ( nc_is . mc cond `false` ) ( nc_is . mc cond `0` ) { = nocl T } {}
                                }
                                ? & & nocl ( ll_map_has regs_map ( string_data . mc src ) ) ! ( ll_map_has regs_map ( string_data . mc res ) ) {
                                    ( ll_map_set regs_map ( string_data . mc res ) 1 )
                                    ( vec_push [String] regs_list ( string_clone . mc res ) )
                                    = grew T
                                } {}
                            } {}
                            = ki + ki 1
                        }
                        = li + li 1
                    }
                }
                // Check uses of any reg in regs_list
                : ~ i li 0
                ~ < li nl {
                    : String ln ( string_clone ( vec_at [String] . pi all_lines li ) )
                    : s ls ( string_data ln )
                    : ~ b hit F
                    : i nr ( vec_len [String] regs_list )
                    : ~ i ri 0
                    ~ & < ri nr ! hit {
                        ? ( ll_has_reg_tok ls ( string_data ( vec_at [String] regs_list ri ) ) ) { = hit T } {}
                        = ri + ri 1
                    }
                    ? hit {
                        : LlClone c0 ( ll_cloneif ls F )
                        : LlClone c1c ( ll_cloneif ls T )
                        ? & != . c0 status 1 != . c1c status 1 {
                            : ~ String how ( string_new )
                            : LlCall pc ( ll_parse_call ls )
                            ? & & . pc has_callee . pc has_args & ! ( string_starts_with . pc callee `@__dropifv_` ) ! ( string_starts_with . pc callee `@__dropif_` ) {
                                ? ( string_starts_with . pc callee `@` ) {
                                    : String cn ( string_substr . pc callee 1 - ( string_len . pc callee ) 1 )
                                    : i si ( ll_map_get . ctx sink_of ( string_data cn ) )
                                    ? & >= si 0 == ( vec_at [i] . ctx sink_arity si ) ( vec_len [String] . pc arg_regs ) {
                                        : ( Vec i ) sidxs ( vec_at [( Vec i )] . ctx sink_idxs si )
                                        : i nsi ( vec_len [i] sidxs )
                                        : ~ i j 0
                                        ~ < j nsi {
                                            : i ai ( vec_at [i] sidxs j )
                                            ? < ai ( vec_len [String] . pc arg_regs ) {
                                                : s ar ( string_data ( vec_at [String] . pc arg_regs ai ) )
                                                ? & > ( nurl_str_len ar ) 0 ( ll_map_has regs_map ar ) {
                                                    = how ( string_from `to a 'sink' / 'keeps' parameter of ` )
                                                    ( string_push_str how ( string_data . pc callee ) )
                                                } {}
                                            } {}
                                            = j + j 1
                                        }
                                    } {}
                                } {}
                            } {
                                : LlRet mr ( ll_parse_ret ls )
                                ? & . mr is_ret & > ( string_len . mr val_reg ) 0 ( ll_map_has regs_map ( string_data . mr val_reg ) ) {
                                    = how ( string_from `by 'ret'` )
                                } {
                                    : LlInsert mi ( ll_insertvalue ls )
                                    ? & . mi ok & > ( string_len . mi elt_reg ) 0 ( ll_map_has regs_map ( string_data . mi elt_reg ) ) {
                                        = how ( string_from `moved into an aggregate` )
                                    } {
                                        : LlStore ms ( ll_parse_store ls )
                                        ? & == . ms status 1 ( ll_map_has regs_map ( string_data . ms val ) ) {
                                            : ( Vec String ) fl_seen ( vec_new [String] )
                                            ? ! ( __tv_frame_local pi ( string_data . ms ptr ) fl_seen ) {
                                                = how ( string_from `stored into memory not the frame's (` )
                                                ( string_push_str how ( string_data . ms ptr ) )
                                                ( string_push_char how 41 )
                                            } {}
                                        } {}
                                    }
                                }
                            }
                            ? > ( string_len how ) 0 {
                                = treg ( string_clone reg )
                                : String msg ( string_new )
                                ( string_push_str msg ( string_data reg ) )
                                ( string_push_str msg ` (` )
                                ( string_push_str msg ( string_data . pt var_name ) )
                                ( string_push_str msg `, the result of call ` )
                                ( string_push_int msg . pt k )
                                ( string_push_str msg ` of ` )
                                ( string_push_int msg . pt n )
                                ( string_push_str msg ` to ` )
                                ( string_push_str msg ( string_data . pt callee ) )
                                ( string_push_str msg `) is never moved in the core IR, but the LLVM hands it on ` )
                                ( string_push_str msg ( string_data how ) )
                                ^ msg
                            } {}
                        } {}
                    } {}
                    = li + li 1
                }
            } {}
        } {}
        = ti + ti 1
    }
    ^ ( string_new )
}

// ── Insertvalue field-chain tracking ─────────────────────────────────

// Does idx key `a` equal or prefix `b`, or `b` prefix `a` (comma-separated indices)?
@ __tv_idx_overlap s a s b → b {
    : i na ( nurl_str_len a )
    : i nb ( nurl_str_len b )
    ? | == na 0 == nb 0 { ^ F } {}
    : i mn ? < na nb na nb
    : ( Slice u ) ta ( slice_of_str a )
    : ( Slice u ) tb ( slice_of_str b )
    : ~ i k 0
    ~ < k mn {
        ? != ( slice_byte ta k ) ( slice_byte tb k ) { ^ F } {}
        = k + k 1
    }
    ? == na nb { ^ T } {}
    ? < na nb { ^ == ( slice_byte tb na ) 44 } {}
    ^ == ( slice_byte ta nb ) 44
}

// ── Per-block metadata carried alongside `TvAbs` ─────────────────────

: TvMeta {
    // known flag value per tracked alloca slot: -1 unknown, 0 false, 1 true
    ( Vec i ) flag_v
    // fresh_put per tracked alloca slot (store before load/flag-set)
    ( Vec b ) fresh_put
    // pending store source slot per tracked alloca slot (-2 none, -1 fresh, >=0 slot)
    ( Vec i ) pend_src
    // whether pending store came from a call result
    ( Vec b ) pend_call
    // whether each tracked alloca slot has unk_src / maybe_early
    ( Vec b ) slot_unk
    ( Vec b ) slot_mearly
    // journal registered flag name per tracked alloca slot (empty if not journaled)
    ( Vec String ) jr_flag
    // extra carried member slots for an unconditional slot holding an aggregate
    ( Vec ( Vec i ) ) slot_members
    // known bool for non-drop-flag i1 allocas: name -> 0/1
    ( HashMap String i ) nflag_v
    // known bool for i1 registers: reg -> 0/1
    ( HashMap String i ) reg_bool
    // tracked alloca slot index from which an i1 register was loaded: reg -> slot
    ( HashMap String i ) reg_fsrc
    // slot index in TvAbs holding a register's value: reg -> slot
    ( HashMap String i ) reg_slot
    // possible-clone registers
    ( HashMap String i ) reg_maybe
    // aggregate register -> index in agg_lists
    ( HashMap String i ) agg_of
    ( Vec ( Vec i ) ) agg_lists
    // borrowed-only alloca slot -> param slot index
    ( HashMap String i ) bor_val
    // a register's virtual slot (decimal) cleared when its value moved into
    // a slot -> that slot: a use of the register reads it there
    ( HashMap String i ) moved_to
    // slots (decimal) whose value a callee kept (`keeps=`, not `sink=`):
    // read later while the keeper may still hold it
    ( HashMap String i ) kept
    // (AGORA-1106) aggregate register -> how many fresh values (call results
    // no slot holds, or literals of them) it carries besides its tracked
    // members: what a journal registration of its members does not cover
    ( HashMap String i ) agg_tmpn
    // (AGORA-1209) run-time raw-text hand-over (`select` on `nurl_ret_owned_get`):
    // call result reg -> virtual slot holding its single allocation identity
    ( HashMap String i ) ret_own_slot
    // (AGORA-1209) non-escaping local shuttle `alloca i8*` -> virtual slot
    // holding the hand-over currently stored in it
    ( HashMap String i ) shuttle_val
    // (AGORA-1212, AGORA-1213) per tracked alloca slot: known null on every
    // incoming path (intersected at joins), and may hold an unset copied value
    // (unioned at joins); plus proven-null registers (intersected at joins)
    ( Vec b ) raw_null
    ( Vec b ) raw_unk
    ( HashMap String i ) reg_null
}

@ __tv_clone_i_vec ( Vec i ) v → ( Vec i ) { ^ ( vec_clone [i] v ) }

@ __tv_clone_b_vec ( Vec b ) v → ( Vec b ) { ^ ( vec_clone [b] v ) }

@ __tv_clone_s_vec ( Vec String ) v → ( Vec String ) { ^ ( vec_clone [String] v ) }

@ __tv_clone_map ( HashMap String i ) m → ( HashMap String i ) {
    ^ ? == 0 ( map_len [String i] m ) ( map_new [String i] ) ( map_clone [String i] m )
}

@ __tv_meta_init i n_alloca b has_raw → TvMeta {
    : ( Vec i ) fv ( vec_new [i] )
    : ( Vec b ) fp ( vec_new [b] )
    : ( Vec i ) ps ( vec_new [i] )
    : ( Vec b ) pc ( vec_new [b] )
    : ( Vec b ) su ( vec_new [b] )
    : ( Vec b ) sm ( vec_new [b] )
    : ( Vec String ) jf ( vec_new [String] )
    : ( Vec ( Vec i ) ) smb ( vec_new [( Vec i )] )
    : ( Vec b ) rnul ( vec_new [b] )
    : ( Vec b ) runk ( vec_new [b] )
    : ~ i k 0
    ~ < k n_alloca {
        ( vec_push [i] fv TV_FLAG_UNSET )
        ( vec_push [b] fp F )
        ( vec_push [i] ps -2 )
        ( vec_push [b] pc F )
        ( vec_push [b] su F )
        ( vec_push [b] sm F )
        ( vec_push [String] jf ( string_new ) )
        ( vec_push [( Vec i )] smb ( vec_new [i] ) )
        ? has_raw {
            ( vec_push [b] rnul F )
            ( vec_push [b] runk F )
        } {}
        = k + k 1
    }
    ^ @ TvMeta {
        fv fp ps pc su sm jf smb
        ( map_new [String i] )
        ( map_new [String i] )
        ( map_new [String i] )
        ( map_new [String i] )
        ( map_new [String i] )
        ( map_new [String i] )
        ( vec_new [( Vec i )] )
        ( map_new [String i] )
        ( map_new [String i] )
        ( map_new [String i] )
        ( map_new [String i] )
        ( map_new [String i] )
        ( map_new [String i] )
        rnul runk
        ( map_new [String i] )
    }
}

@ __tv_meta_clone TvMeta m → TvMeta {
    : i nmb ( vec_len [( Vec i )] . m slot_members )
    : ( Vec ( Vec i ) ) smb ( vec_new [( Vec i )] )
    : ~ i k 0
    ~ < k nmb { ( vec_push [( Vec i )] smb ( __tv_clone_i_vec ( vec_at [( Vec i )] . m slot_members k ) ) ) = k + k 1 }
    : i nag ( vec_len [( Vec i )] . m agg_lists )
    : ( Vec ( Vec i ) ) agl ( vec_new [( Vec i )] )
    = k 0
    ~ < k nag { ( vec_push [( Vec i )] agl ( __tv_clone_i_vec ( vec_at [( Vec i )] . m agg_lists k ) ) ) = k + k 1 }
    ^ @ TvMeta {
        ( __tv_clone_i_vec . m flag_v )
        ( __tv_clone_b_vec . m fresh_put )
        ( __tv_clone_i_vec . m pend_src )
        ( __tv_clone_b_vec . m pend_call )
        ( __tv_clone_b_vec . m slot_unk )
        ( __tv_clone_b_vec . m slot_mearly )
        ( __tv_clone_s_vec . m jr_flag )
        smb
        ( __tv_clone_map . m nflag_v )
        ( __tv_clone_map . m reg_bool )
        ( __tv_clone_map . m reg_fsrc )
        ( __tv_clone_map . m reg_slot )
        ( __tv_clone_map . m reg_maybe )
        ( __tv_clone_map . m agg_of )
        agl
        ( __tv_clone_map . m bor_val )
        ( __tv_clone_map . m moved_to )
        ( __tv_clone_map . m kept )
        ( __tv_clone_map . m agg_tmpn )
        ( __tv_clone_map . m ret_own_slot )
        ( __tv_clone_map . m shuttle_val )
        ( __tv_clone_b_vec . m raw_null )
        ( __tv_clone_b_vec . m raw_unk )
        ( __tv_clone_map . m reg_null )
    }
}

// (AGORA-1126) The slots borrowed slot `dst` may hold a view of (bor_val):
// its one slot, or each candidate of a join's -2 (`<dst>\t<slot>`, whose
// value is the slot). None: none tracked.
@ __tv_bor_cands TvMeta m s dst → ( Vec i ) {
    : ( Vec i ) out ( vec_new [i] )
    : i v ( ll_map_get . m bor_val dst )
    ? >= v 0 { ( vec_push [i] out v ) ^ out } {}
    ? != v -2 { ^ out } {}
    : String pre ( string_from dst )
    ( string_push_char pre 9 )
    : ( Vec String ) ks ( map_keys [String i] . m bor_val )
    : ~ i q 0
    ~ < q ( vec_len [String] ks ) {
        ? ( string_starts_with ( vec_at [String] ks q ) ( string_data pre ) ) {
            ( vec_push [i] out ( ll_map_get . m bor_val ( string_data ( vec_at [String] ks q ) ) ) )
        } {}
        = q + q 1
    }
    ^ out
}

// (AGORA-1126) Adds candidates `cs` to borrowed slot `dst`'s -2 in `m`: T
// when one is new.
@ __tv_bor_join TvMeta m s dst ( Vec i ) cs → b {
    : ~ b grew F
    : ~ i q 0
    ~ < q ( vec_len [i] cs ) {
        : String ky ( string_from dst )
        ( string_push_char ky 9 )
        ( string_push_int ky ( vec_at [i] cs q ) )
        ? ! ( ll_map_has . m bor_val ( string_data ky ) ) {
            ( ll_map_set . m bor_val ( string_data ky ) ( vec_at [i] cs q ) )
            = grew T
        } {}
        = q + q 1
    }
    ^ grew
}

// (AGORA-1969) Slot `dst`, its drop flag down, holds what register slot `src` names: a
// view of that value, unless it is the caller's as long as the function runs. (`links`:
// the slots such a view names, which stand to the function's end, so that a path on which
// `dst` is given a value of its own meets the other in one state.)
@ __tv_bor_slot TvAbs abs TvMeta m ( HashMap String i ) links s dst i src → v {
    ( __tv_bor_clear m dst )
    ? | < src 0 | == ( vec_at [i] . abs sk src ) SS_LENT ( tv_chg abs src ) { ^ } {}
    ( ll_map_set . m bor_val dst src )
    : String lk ( string_new )
    ( string_push_int lk src )
    ( ll_map_set links ( string_data lk ) src )
}

// (AGORA-1126) Do `a` and `b` give every borrowed slot the same view
// (bor_val, candidates included)?
@ __tv_bor_same TvMeta a TvMeta b → b {
    ? != ( map_len [String i] . a bor_val ) ( map_len [String i] . b bor_val ) { ^ F } {}
    ? == 0 ( map_len [String i] . a bor_val ) { ^ T } {}
    : ( Vec String ) ks ( map_keys [String i] . a bor_val )
    : ~ i q 0
    ~ < q ( vec_len [String] ks ) {
        : s ky ( string_data ( vec_at [String] ks q ) )
        // (by value: -1 is no entry, and ll_map_has reads a -2 as none)
        ? != ( ll_map_get . a bor_val ky ) ( ll_map_get . b bor_val ky ) { ^ F } {}
        = q + q 1
    }
    ^ T
}

// (AGORA-1126) Borrowed slot `dst` given a new value: its old one, and the
// candidates of a -2, go.
@ __tv_bor_clear TvMeta m s dst → v {
    ? == ( ll_map_get . m bor_val dst ) -2 {
        : ( Vec i ) cs ( __tv_bor_cands m dst )
        : ~ i q 0
        ~ < q ( vec_len [i] cs ) {
            : String ky ( string_from dst )
            ( string_push_char ky 9 )
            ( string_push_int ky ( vec_at [i] cs q ) )
            ( ll_map_del . m bor_val ( string_data ky ) )
            = q + q 1
        }
    } {}
    ( ll_map_del . m bor_val dst )
}

// `flag_v` of a drop flag no store has set yet on some path (AGORA-1973): a fresh
// alloca's memory is no `false`
: i TV_FLAG_UNSET -3

// Merge metadata `b` into `a` at a CFG join point. Returns T if `a` changed.
@ __tv_meta_join TvMeta a TvMeta b → b {
    : ~ b chg F
    : i na ( vec_len [i] . a flag_v )
    : ~ i k 0
    ~ < k na {
        : i fa ( vec_at [i] . a flag_v k )
        : i fb ( vec_at [i] . b flag_v k )
        ? & >= fa 0 != fa fb {
            ( vec_set [i] . a flag_v k -1 )
            = chg T
        } {}
        // (AGORA-1973: never set on one path is never set)
        ? & == fb TV_FLAG_UNSET != fa TV_FLAG_UNSET {
            ( vec_set [i] . a flag_v k TV_FLAG_UNSET )
            = chg T
        } {}
        ? & ( vec_at [b] . b slot_unk k ) ! ( vec_at [b] . a slot_unk k ) {
            ( vec_set [b] . a slot_unk k T )
            = chg T
        } {}
        ? & ( vec_at [b] . b slot_mearly k ) ! ( vec_at [b] . a slot_mearly k ) {
            ( vec_set [b] . a slot_mearly k T )
            = chg T
        } {}
        ? & ( vec_at [b] . a fresh_put k ) ! ( vec_at [b] . b fresh_put k ) {
            ( vec_set [b] . a fresh_put k F )
            = chg T
        } {}
        = k + k 1
    }
    : i nr ( vec_len [b] . a raw_null )
    ? > nr 0 {
        = k 0
        ~ < k nr {
            ? & ( vec_at [b] . a raw_null k ) ! ( vec_at [b] . b raw_null k ) {
                ( vec_set [b] . a raw_null k F )
                = chg T
            } {}
            ? & ( vec_at [b] . b raw_unk k ) ! ( vec_at [b] . a raw_unk k ) {
                ( vec_set [b] . a raw_unk k T )
                = chg T
            } {}
            = k + k 1
        }
    } {}
    // Intersect known non-drop-flag bools
    ? > ( map_len [String i] . a nflag_v ) 0 {
        : ( Vec String ) nks ( map_keys [String i] . a nflag_v )
        : i nn ( vec_len [String] nks )
        = k 0
        ~ < k nn {
            : s ky ( string_data ( vec_at [String] nks k ) )
            : i va ( ll_map_get . a nflag_v ky )
            : i vb ( ll_map_get . b nflag_v ky )
            ? != va vb {
                ( ll_map_del . a nflag_v ky )
                = chg T
            } {}
            = k + k 1
        }
    } {}
    // Union kept
    : ( Vec String ) kpk ? == 0 ( map_len [String i] . b kept ) ( vec_new [String] ) ( map_keys [String i] . b kept )
    : i nkp ( vec_len [String] kpk )
    = k 0
    ~ < k nkp {
        : s ky ( string_data ( vec_at [String] kpk k ) )
        ? ! ( ll_map_has . a kept ky ) {
            ( ll_map_set . a kept ky 1 )
            = chg T
        } {}
        = k + k 1
    }
    // (AGORA-1126) bor_val: a borrowed slot two paths stored values of
    // different slots into holds a view of either: -2, with each slot it may
    // be of as `<slot>\t<n>` (__tv_bor_cands; a load of it is a view of all
    // of them, mv_n). A slot one path stored no tracked value into keeps the
    // other's, whose block every load then reads - no weaker than either
    ? > ( map_len [String i] . b bor_val ) 0 {
        : ( Vec String ) bvk ( map_keys [String i] . b bor_val )
        : i nbv ( vec_len [String] bvk )
        = k 0
        ~ < k nbv {
            : s ky ( string_data ( vec_at [String] bvk k ) )
            // (a candidate's key: taken with its slot's)
            ? < ( nurl_str_find ky `\t` ) 0 {
                : i vb ( ll_map_get . b bor_val ky )
                // (-1: no entry; ll_map_has would read a -2 as none too)
                : i va ( ll_map_get . a bor_val ky )
                ? | == va -1 == va vb {
                    ? == va -1 { ( ll_map_set . a bor_val ky vb ) = chg T } {}
                    ? == vb -2 {
                        ? ( __tv_bor_join a ky ( __tv_bor_cands b ky ) ) { = chg T } {}
                    } {}
                } {
                    // (a change only where the slot becomes -2 or gains a
                    // candidate: a loop's header already -2 converges)
                    ? != va -2 { = chg T } {}
                    : ( Vec i ) ca ( __tv_bor_cands a ky )
                    ( ll_map_set . a bor_val ky -2 )
                    : b _c1 ( __tv_bor_join a ky ca )
                    ? ( __tv_bor_join a ky ( __tv_bor_cands b ky ) ) { = chg T } {}
                }
            } {}
            = k + k 1
        }
    } {}
    // Intersect moved_to
    : ( Vec String ) mvk ? == 0 ( map_len [String i] . a moved_to ) ( vec_new [String] ) ( map_keys [String i] . a moved_to )
    : i nmv ( vec_len [String] mvk )
    = k 0
    ~ < k nmv {
        : s ky ( string_data ( vec_at [String] mvk k ) )
        ? != ( ll_map_get . a moved_to ky ) ( ll_map_get . b moved_to ky ) {
            ( ll_map_del . a moved_to ky )
            = chg T
        } {}
        = k + k 1
    }
    // Intersect reg_bool
    ? > ( map_len [String i] . a reg_bool ) 0 {
        : ( Vec String ) rks ( map_keys [String i] . a reg_bool )
        : i nr ( vec_len [String] rks )
        = k 0
        ~ < k nr {
            : s ky ( string_data ( vec_at [String] rks k ) )
            : i va ( ll_map_get . a reg_bool ky )
            : i vb ( ll_map_get . b reg_bool ky )
            ? != va vb {
                ( ll_map_del . a reg_bool ky )
                = chg T
            } {}
            = k + k 1
        }
    } {}
    // Union reg_maybe
    ? > ( map_len [String i] . b reg_maybe ) 0 {
        : ( Vec String ) mks ( map_keys [String i] . b reg_maybe )
        : i nm ( vec_len [String] mks )
        = k 0
        ~ < k nm {
            : s ky ( string_data ( vec_at [String] mks k ) )
            ? ! ( ll_map_has . a reg_maybe ky ) {
                ( ll_map_set . a reg_maybe ky 1 )
                = chg T
            } {}
            = k + k 1
        }
    } {}
    // Union reg_slot for live SSA registers defined before the join
    ? > ( map_len [String i] . b reg_slot ) 0 {
        : ( Vec String ) sks ( map_keys [String i] . b reg_slot )
        : i ns ( vec_len [String] sks )
        = k 0
        ~ < k ns {
            : s ky ( string_data ( vec_at [String] sks k ) )
            ? ! ( ll_map_has . a reg_slot ky ) {
                ( ll_map_set . a reg_slot ky ( ll_map_get . b reg_slot ky ) )
                = chg T
            } {}
            = k + k 1
        }
    } {}
    // (AGORA-1106) carried fresh values: the larger count where the paths
    // differ (a count is only ever read to refuse)
    ? > ( map_len [String i] . b agg_tmpn ) 0 {
        : ( Vec String ) tks ( map_keys [String i] . b agg_tmpn )
        : i ntk ( vec_len [String] tks )
        = k 0
        ~ < k ntk {
            : s tky ( string_data ( vec_at [String] tks k ) )
            : i tb ( ll_map_get . b agg_tmpn tky )
            ? > tb ( ll_map_get . a agg_tmpn tky ) {
                ( ll_map_set . a agg_tmpn tky tb )
                = chg T
            } {}
            = k + k 1
        }
    } {}
    // Union agg_of for live SSA aggregates
    ? > ( map_len [String i] . b agg_of ) 0 {
        : ( Vec String ) aks ( map_keys [String i] . b agg_of )
        : i nag ( vec_len [String] aks )
        = k 0
        ~ < k nag {
            : s ky ( string_data ( vec_at [String] aks k ) )
            ? ! ( ll_map_has . a agg_of ky ) {
                : i bi_ag ( ll_map_get . b agg_of ky )
                : i ai_ag ( vec_len [( Vec i )] . a agg_lists )
                ( vec_push [( Vec i )] . a agg_lists ( __tv_clone_i_vec ( vec_at [( Vec i )] . b agg_lists bi_ag ) ) )
                ( ll_map_set . a agg_of ky ai_ag )
                = chg T
            } {}
            = k + k 1
        }
    } {}
    // (AGORA-1209) intersect ret_own_slot and shuttle_val on CFG join
    ? > ( map_len [String i] . a ret_own_slot ) 0 {
        : ( Vec String ) rks ( map_keys [String i] . a ret_own_slot )
        : i nrk ( vec_len [String] rks )
        = k 0
        ~ < k nrk {
            : s ky ( string_data ( vec_at [String] rks k ) )
            ? | ! ( ll_map_has . b ret_own_slot ky ) != ( ll_map_get . a ret_own_slot ky ) ( ll_map_get . b ret_own_slot ky ) {
                ( ll_map_del . a ret_own_slot ky )
                = chg T
            } {}
            = k + k 1
        }
    } {}
    ? > ( map_len [String i] . a shuttle_val ) 0 {
        : ( Vec String ) shks ( map_keys [String i] . a shuttle_val )
        : i nshk ( vec_len [String] shks )
        = k 0
        ~ < k nshk {
            : s ky ( string_data ( vec_at [String] shks k ) )
            ? | ! ( ll_map_has . b shuttle_val ky ) != ( ll_map_get . a shuttle_val ky ) ( ll_map_get . b shuttle_val ky ) {
                ( ll_map_del . a shuttle_val ky )
                = chg T
            } {}
            = k + k 1
        }
    } {}
    ? > ( map_len [String i] . a reg_null ) 0 {
        : ( Vec String ) rnks ( map_keys [String i] . a reg_null )
        : i nrnk ( vec_len [String] rnks )
        = k 0
        ~ < k nrnk {
            : s ky ( string_data ( vec_at [String] rnks k ) )
            ? ! ( ll_map_has . b reg_null ky ) {
                ( ll_map_del . a reg_null ky )
                = chg T
            } {}
            = k + k 1
        }
    } {}
    ^ chg
}

// ── Helper to build error / unsupported / trivial results ────────────

@ __tv_res_unsup s name s why → TvFnRes {
    : String msg ( string_from name )
    ( string_push_str msg `: ` )
    ( string_push_str msg why )
    ^ @ TvFnRes { ( string_from name ) 1 msg F 0 ( vec_new [TvBlock] ) ( vec_new [TvAbs] ) ( vec_new [i] ) ( vec_new [( Vec i )] ) ( vec_new [String] ) }
}

@ __tv_res_mis s name s why → TvFnRes {
    : String msg ( string_from `mismatch: ` )
    ( string_push_str msg name )
    ( string_push_char msg 32 )
    ( string_push_str msg why )
    ^ @ TvFnRes { ( string_from name ) 2 msg F 0 ( vec_new [TvBlock] ) ( vec_new [TvAbs] ) ( vec_new [i] ) ( vec_new [( Vec i )] ) ( vec_new [String] ) }
}

// A mismatch, with the graph read up to it (AGORA-1056): every block as last
// lowered, block `cur` as far as the walk got (`ops`, no successors; a
// return when `cur_ret`), so that a failing run can be given to Lean.
@ __tv_res_mis_at s name s why i cur ( Vec TvOp ) ops ( Vec ( Vec TvOp ) ) bops ( Vec ( Vec i ) ) bsuccs ( Vec b ) bret b cur_ret ( Vec i ) prot_s ( Vec ( Vec i ) ) prot_b b keep → TvFnRes {
    : TvFnRes r ( __tv_res_mis name why )
    ? ! keep { ^ r } {}
    : ( Vec TvBlock ) cfg ( vec_new [TvBlock] )
    : i nb ( vec_len [( Vec TvOp )] bops )
    : ~ i bi 0
    ~ < bi nb {
        ? == bi cur {
            ( vec_push [TvBlock] cfg @ TvBlock { ( vec_clone [TvOp] ops ) ( vec_new [i] ) cur_ret } )
        } {
            ( vec_push [TvBlock] cfg @ TvBlock { ( vec_clone [TvOp] ( vec_at [( Vec TvOp )] bops bi ) ) ( vec_clone [i] ( vec_at [( Vec i )] bsuccs bi ) ) ( vec_at [b] bret bi ) } )
        }
        = bi + bi 1
    }
    ^ @ TvFnRes { ( string_from name ) 2 ( string_clone . r reason ) F 0 cfg ( vec_new [TvAbs] ) ( vec_clone [i] prot_s ) ( vec_clone [( Vec i )] prot_b ) ( vec_new [String] ) }
}

// Allocate or fetch a virtual slot for an SSA register `reg`.
@ __tv_get_vslot ( HashMap String i ) vslot_map inout i total_slots s reg TvAbs abs → i {
    : i ex ( ll_map_get vslot_map reg )
    ? >= ex 0 {
        ( tv_abs_pad abs total_slots )
        ^ ex
    } {}
    : i idx total_slots
    = total_slots + total_slots 1
    ( ll_map_set vslot_map reg idx )
    ( tv_abs_pad abs total_slots )
    ^ idx
}

// A value's number in the liveness sets: a register some line defines its
// `def_idx`, a parameter the definitions' count plus its index; -1 for any
// other name (a label, a named type), which is never live.
@ __tv_val_id TvPtrInfo pi s rn → i {
    : i d ( ll_map_get . pi def_idx rn )
    ? >= d 0 { ^ d } {}
    : i pix ( ll_map_get . pi params rn )
    ? >= pix 0 { ^ + ( vec_len [String] . pi def_rhs ) pix } {}
    ^ -1
}

// The numbers of the values among a map's names.
@ __tv_val_ids TvPtrInfo pi ( HashMap String i ) m → ( Vec i ) {
    : ( Vec i ) out ( vec_new [i] )
    : ( Vec String ) ks ( map_keys [String i] m )
    : i n ( vec_len [String] ks )
    : ~ i k 0
    ~ < k n {
        : i d ( __tv_val_id pi ( string_data ( vec_at [String] ks k ) ) )
        ? >= d 0 { ( vec_push [i] out d ) } {}
        = k + k 1
    }
    ^ out
}

// Set value `id`'s bit in the word set at `base` of `w` (nothing for -1).
@ __tv_bit_set ( Vec i ) w i base i id → v {
    ? >= id 0 {
        : i k + base / id 64
        ( vec_set [i] w k | ( vec_at [i] w k ) << 1 % id 64 )
    } {}
}

// Is the value `rn` in the liveness set at `base` of `lv`?
@ __tv_live TvPtrInfo pi ( Vec i ) lv i base s rn → b {
    : i id ( __tv_val_id pi rn )
    ? < id 0 { ^ F } {}
    ^ != 0 & ( vec_at [i] lv + base / id 64 ) << 1 % id 64
}

// Check if any active aggregate in `meta` (that is still live) references slot `s`.
@ __tv_slot_in_live_agg TvMeta meta i s TvPtrInfo pi ( Vec i ) live_out i lbase → b {
    : ( Vec String ) aks ( map_keys [String i] . meta agg_of )
    : i n ( vec_len [String] aks )
    : ~ i k 0
    ~ < k n {
        : s rk ( string_data ( vec_at [String] aks k ) )
        ? ( __tv_live pi live_out lbase rk ) {
            : i ai ( ll_map_get . meta agg_of rk )
            ? & >= ai 0 ( tv_vec_has_i ( vec_at [( Vec i )] . meta agg_lists ai ) s ) { ^ T } {}
        } {}
        = k + k 1
    }
    ^ F
}

// A use of tracked register `reg` (AGORA-1017 review): the value it holds
// must not have been released or handed on, so the model reads it (`read`
// on its virtual slot, which Lean checks too). F when it may be released.
@ __tv_use_read inout TvAbs abs ( Vec TvOp ) ops TvMeta meta TvPtrInfo pi s reg → b {
    : i vs ( ll_map_get . meta reg_slot reg )
    // (AGORA-1126) a view of any of several arguments: each one's block
    // must still be there (one the walk does not follow: not known), and
    // the slot it names directly as well, if any
    : i mn ( ll_map_get . pi mv_n reg )
    : ~ i q 0
    ~ < q mn {
        : i mvs ( __tv_mv_slot pi reg q )
        ? < mvs 0 { ^ F } {}
        ? & != mvs vs ! ( __tv_use_read_slot abs ops meta mvs ) { ^ F } {}
        = q + q 1
    }
    ? < vs 0 { ^ T } {}
    ^ ( __tv_use_read_slot abs ops meta vs )
}

// (AGORA-1126) The k-th slot a view of several arguments may be of.
@ __tv_mv_slot TvPtrInfo pi s reg i k → i {
    : String ky ( string_from reg )
    ( string_push_char ky 9 )
    ( string_push_int ky k )
    ^ ( ll_map_get . pi mv_slot ( string_data ky ) )
}

// (AGORA-1126) Adds slot `vs` to those view `reg` may be of.
@ __tv_mv_add TvPtrInfo pi s reg i vs → v {
    : i mn ( ll_map_get . pi mv_n reg )
    : i n ? < mn 0 0 mn
    : ~ i q 0
    ~ < q n {
        ? == ( __tv_mv_slot pi reg q ) vs { ^ } {}
        = q + q 1
    }
    : String ky ( string_from reg )
    ( string_push_char ky 9 )
    ( string_push_int ky n )
    ( ll_map_set . pi mv_slot ( string_data ky ) vs )
    ( ll_map_set . pi mv_n reg + n 1 )
}

// (AGORA-1126) `res`, a second name of `src` that no clone made (a
// `__nurl_cloneif` that did not run): a view of every slot src may be
// a view of, if any.
@ __tv_mv_alias TvPtrInfo pi s res s src → v {
    : i sn ( ll_map_get . pi mv_n src )
    ? <= sn 0 { ^ } {}
    ? ! ( ll_map_has . pi mv_n res ) { ( ll_map_set . pi mv_n res 0 ) } {}
    : ~ i q 0
    ~ < q sn {
        ( __tv_mv_add pi res ( __tv_mv_slot pi src q ) )
        = q + q 1
    }
}

// (AGORA-1126) Adds to view `reg` the slots argument `a` may be a view
// of: its own slot, each slot of a view of several, or -1 (none the walk
// knows: a read of `reg` is then refused).
@ __tv_mv_add_of TvPtrInfo pi TvMeta meta s reg s a → v {
    : i vs ? ( ll_is_reg a ) ( ll_map_get . meta reg_slot a ) -1
    ? >= vs 0 { ( __tv_mv_add pi reg vs ) ^ } {}
    : i an ( ll_map_get . pi mv_n a )
    ? <= an 0 { ( __tv_mv_add pi reg -1 ) ^ } {}
    : ~ i q 0
    ~ < q an {
        ( __tv_mv_add pi reg ( __tv_mv_slot pi a q ) )
        = q + q 1
    }
}

// A read of the value slot `vs` holds (__tv_use_read).
@ __tv_use_read_slot inout TvAbs abs ( Vec TvOp ) ops TvMeta meta i vs → b {
    : TvOp rop @ TvOp { OP_READ vs 0 }
    ? ( tv_step_abs abs rop ) {
        ( vec_push [TvOp] ops rop )
        ^ T
    } {}
    // Cleared: the value moved into a slot, and the register is one more
    // name of it. Its block is released when that slot's is (the domain has
    // no alias state, so this check is the extractor's, not Lean's).
    ? == ( vec_at [i] . abs sk vs ) SS_CLEARED {
        : String vk ( string_new )
        ( string_push_int vk vs )
        : i mt ( ll_map_get . meta moved_to ( string_data vk ) )
        // no link (the slot was written again, or two paths disagree): the
        // model cannot tell whether the block is still there
        ? < mt 0 { ^ F } {}
        // the slot the value moved into must still hold it readably: moved
        // on again (cleared) is as unknown as released
        : TvOp mrop @ TvOp { OP_READ mt 0 }
        ? ! ( tv_step_abs abs mrop ) { ^ F } {}
        ( vec_push [TvOp] ops mrop )
        ^ T
    } {}
    ^ F
}

// The tracked slot register `reg`'s value was loaded from, through clones
// that may not have cloned (`__nurl_cloneif*`): -1 when none.
@ __tv_load_slot TvPtrInfo pi ( HashMap String i ) slot_idx s reg i depth → i {
    ? > depth 8 { ^ -1 } {}
    : i di ( ll_map_get . pi def_idx reg )
    ? < di 0 { ^ -1 } {}
    : s d ( string_data ( vec_at [String] . pi def_rhs di ) )
    : String fw ( ll_first_word d )
    ? ( nc_is fw `load` ) {
        : String ln ( string_from `%x = ` )
        ( string_push_str ln d )
        : LlLoad pl ( ll_parse_load ( string_data ln ) )
        ? != . pl status 1 { ^ -1 } {}
        ^ ( ll_map_get slot_idx ( string_data . pl ptr ) )
    } {}
    : LlCall c ( ll_parse_call d )
    ? & & . c has_args ( string_starts_with . c callee `@__nurl_cloneif` ) > ( vec_len [String] . c arg_regs ) 0 {
        : String src ( string_clone ( vec_at [String] . c arg_regs - ( vec_len [String] . c arg_regs ) 1 ) )
        ^ ( __tv_load_slot pi slot_idx ( string_data src ) + depth 1 )
    } {}
    ^ -1
}

@ __tv_is_kept TvMeta meta i si → b {
    : String k ( string_new )
    ( string_push_int k si )
    ^ ( ll_map_has . meta kept ( string_data k ) )
}

// The slot virtual slot `vs`'s value moved into (`moved_to`), or -1.
@ __tv_moved_slot_of TvMeta meta i vs → i {
    : String vk ( string_new )
    ( string_push_int vk vs )
    ^ ( ll_map_get . meta moved_to ( string_data vk ) )
}

// Forget every `moved_to` link into slot `si` (it is written again), and
// that a callee kept its value.
@ __tv_moved_forget TvMeta meta i si → v {
    ? > ( map_len [String i] . meta kept ) 0 {
        : String sk ( string_new )
        ( string_push_int sk si )
        ( ll_map_del . meta kept ( string_data sk ) )
    } {}
    ? == ( map_len [String i] . meta moved_to ) 0 { ^ } {}
    // (…and where its own last value went, AGORA-1867)
    : String own ( string_new )
    ( string_push_int own si )
    ( ll_map_del . meta moved_to ( string_data own ) )
    : ( Vec String ) ks ( map_keys [String i] . meta moved_to )
    : i n ( vec_len [String] ks )
    : ~ i k 0
    ~ < k n {
        : s ky ( string_data ( vec_at [String] ks k ) )
        ? == ( ll_map_get . meta moved_to ky ) si { ( ll_map_del . meta moved_to ky ) } {}
        = k + k 1
    }
}

// Does an instruction hand on an address that one of its operands holds:
// anything but what reads memory, calls, or compares. By its opcode, the word
// the line starts with: an operand may be named `%load`.
@ __tv_passes_address s rhs → b {
    : ( Vec String ) ow ( __tv_operands rhs )
    ? == 0 ( vec_len [String] ow ) { ^ F } {}
    : s op ( string_data ( vec_at [String] ow 0 ) )
    : ~ i k 0
    : ( Vec s ) ends ( vec_new [s] )
    ( vec_push [s] ends `load` ) ( vec_push [s] ends `call` ) ( vec_push [s] ends `invoke` )
    ( vec_push [s] ends `tail` ) ( vec_push [s] ends `musttail` ) ( vec_push [s] ends `notail` )
    ( vec_push [s] ends `icmp` ) ( vec_push [s] ends `fcmp` ) ( vec_push [s] ends `alloca` )
    ~ < k ( vec_len [s] ends ) {
        ? != 0 ( nurl_str_eq op ( vec_at [s] ends k ) ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

// A store into a part of a slot (`store i8* null, ptr %field`, `%field` a
// `getelementptr` into it), or a call handed its address, may change what the
// memory holds: it is no longer the value of the register that the slot's own
// value moved into (__tv_reload), nor any that is known: the link is -2, and a
// read of the slot has no answer. The address may come by any way that keeps it
// in registers, a `select` or a `phi` of two too: every slot that an operand can
// be derived from counts. The journal's calls only register an address.
@ __tv_moved_touched TvPtrInfo pi TvMeta meta ( HashMap String i ) slot_idx s ls → v {
    : LlCall jc ( ll_parse_call ls )
    ? && && . jc is_call . jc has_callee ( string_starts_with . jc callee `@nurl_journal_` ) { ^ } {}
    : ( Vec String ) work ( vec_new [String] )
    : ( HashMap String i ) seen ( map_new [String i] )
    ( __tv_regs_into ls seen work )
    : ~ i k 0
    ~ < k ( vec_len [String] work ) {
        : String w ( string_clone ( vec_at [String] work k ) )
        : i si ( ll_map_get slot_idx ( string_data w ) )
        ? >= si 0 {
            : String sk ( string_new )
            ( string_push_int sk si )
            ? >= ( ll_map_get . meta moved_to ( string_data sk ) ) 0 { ( ll_map_set . meta moved_to ( string_data sk ) -2 ) } {}
        } {
            : i di ( ll_map_get . pi def_idx ( string_data w ) )
            ? >= di 0 {
                : String rhs ( string_clone ( vec_at [String] . pi def_rhs di ) )
                ? ( __tv_passes_address ( string_data rhs ) ) { ( __tv_regs_into ( string_data rhs ) seen work ) } {}
            } {}
        }
        = k + k 1
    }
}

// The registers a line names, each once, after those already in `work`.
@ __tv_regs_into s ls ( HashMap String i ) seen ( Vec String ) work → v {
    : ( Vec String ) ow ( __tv_operands ls )
    : ~ i k 0
    ~ < k ( vec_len [String] ow ) {
        : String w ( string_clone ( vec_at [String] ow k ) )
        ? && ( ll_is_reg ( string_data w ) ) ! ( ll_map_has seen ( string_data w ) ) {
            ( ll_map_set seen ( string_data w ) 1 )
            ( vec_push [String] work w )
        } {}
        = k + k 1
    }
}

// The slot holding the value of virtual slot `vs`: `vs` itself, or, when
// its value moved into a slot (cleared, `moved_to`), that slot.
@ __tv_moved_slot TvAbs abs TvMeta meta i vs → i {
    // (as often as it moved: a parameter into its slot, and out of that again)
    : ~ i at vs
    : ~ i hops 0
    ~ & >= at 0 <= hops ( map_len [String i] . meta moved_to ) {
        ? != ( vec_at [i] . abs sk at ) SS_CLEARED { ^ at } {}
        : String vk ( string_new )
        ( string_push_int vk at )
        : i mt ( ll_map_get . meta moved_to ( string_data vk ) )
        ? < mt 0 { ^ at } {}
        = at mt
        = hops + hops 1
    }
    ^ at
}

@ __tv_moved_to TvMeta meta i vs i si → v {
    : String vk ( string_new )
    ( string_push_int vk vs )
    ( ll_map_set . meta moved_to ( string_data vk ) si )
}

// (AGORA-1867) `%r = load T, %slot` of a slot whose flag is down and whose
// value a register holds (`moved_to`, set where the load that moved it out
// was read): nurlc moves a binding into a call's argument first, its flag
// down, and still reads the binding's slot for a later argument and for the
// call (`( blank c ( full c ) )`). The memory holds the same value: `r` is one
// more name of the register's, read there. F where no register holds it.
@ __tv_reload inout TvAbs abs ( Vec TvOp ) ops TvMeta meta ( HashMap String i ) vslot_map inout i total_slots i si s r → b {
    : i v ( __tv_moved_slot abs meta si )
    ? | == v si < ( tv_ss_grp abs v ) 0 { ^ F } {}
    : i vr ( __tv_get_vslot vslot_map total_slots r abs )
    ? == vr v { ^ F } {}
    : TvOp rop @ TvOp { OP_READ v 0 }
    ? ! ( tv_step_abs abs rop ) { ^ F } {}
    ( vec_push [TvOp] ops rop )
    : TvOp cop @ TvOp { OP_COPY vr v }
    ? ! ( tv_step_abs abs cop ) { ^ F } {}
    ( vec_push [TvOp] ops cop )
    ( ll_map_set . meta reg_slot r vr )
    ^ T
}

// (AGORA-1280) Does the call `d` (a definition's right-hand side) hand back
// a value of a named or aggregate type (`call %T @…`, `call { … } @…`)?
@ __tv_call_ret_aggr s d → b {
    : i c ( nurl_str_find d `call ` )
    ? < c 0 { ^ F } {}
    : i k + c 5
    ? >= k ( nurl_str_len d ) { ^ F } {}
    : i b ( nurl_str_get d k )
    ^ | == b 37 == b 123
}

// (AGORA-1251) What a shuttle holds when a proven null was stored in it
// (`shuttle_val`): no slot's index (`ll_map_has` reads a negative value as
// none)
: i TV_SH_NULL 1073741823

// (AGORA-1251) Does function `callee` (`@name`) of module `m` publish "not
// owned" as its last act on every return: a `ret` whose block's last call
// is `__nurl_ret_owned_pub(i1 true, i64 X)` or `nurl_ret_owned_set(i64 X)`,
// `X` the number 0 or a load of a slot of its own every store to which
// stores 0? A caller's `nurl_ret_owned_get()` right after its call reads 0.
@ __tv_pub0 LlMod m s callee → b {
    ? | == 0 ( nurl_str_len callee ) != ( nurl_str_get callee 0 ) 64 { ^ F } {}
    ? ! ( __tv_ret_pub_canonical m ) { ^ F } {}
    : s nm ( nurl_str_slice callee 1 - ( nurl_str_len callee ) 1 )
    : i nf ( vec_len [LlFn] . m fns )
    : ~ i fi 0
    : ~ i hit -1
    ~ & < fi nf < hit 0 {
        : LlFn cf ( vec_at [LlFn] . m fns fi )
        ? != 0 ( nurl_str_eq ( string_data . cf name ) nm ) { = hit fi } {}
        = fi + fi 1
    }
    ? < hit 0 { ^ F } {}
    ^ ( __tv_fn_pub0 ( vec_at [LlFn] . m fns hit ) )
}

// (AGORA-2044) Does every closure of module `m` that a call through `reg` may run publish so?
// `reg` is the code of a closure value (`extractvalue { R (P…)*, i8* } %v, 0`), and the
// closures are those whose code is of its type: which of them get there, the module does
// not say.
@ __tv_closures_pub0 LlMod m TvPtrInfo pinfo s reg → b {
    : i di ( ll_map_get . pinfo def_idx reg )
    ? || < di 0 ! ( __tv_ret_pub_canonical m ) { ^ F } {}
    : String d ( __tv_sp_line ( vec_at [String] . pinfo def_rhs di ) )
    : i e ( nurl_str_find ( string_data d ) `)*, i8* } ` )
    ? || || ! ( string_starts_with d `extractvalue { i8* (` ) < e 0 ! ( string_ends_with d `, 0` ) { ^ F } {}
    : String want ( string_substr d 20 - e 20 )
    : ~ i n 0
    : ~ i k 0
    ~ < k ( vec_len [LlFn] . m fns ) {
        : LlFn f ( vec_at [LlFn] . m fns k )
        ? >= ( nurl_str_find ( string_data . f name ) `__closure_` ) 0 {
            : ~ String pt ( string_new )
            : ~ i q 0
            ~ < q ( vec_len [String] . f ptypes ) {
                ? > q 0 { ( string_push_str pt `, ` ) } {}
                ( string_push_str pt ( string_data ( vec_at [String] . f ptypes q ) ) )
                = q + q 1
            }
            ? ( string_eq pt want ) {
                ? . f unread { ^ F } {}
                // (one of another result type publishes nothing a caller of this one reads)
                ? ( __tv_rets_raw f ) { ? ! ( __tv_fn_pub0 f ) { ^ F } {} = n + n 1 } {}
            } {}
        } {}
        = k + k 1
    }
    ^ > n 0
}

// Does a `ret` of `f` hand back a raw pointer?
@ __tv_rets_raw LlFn f → b {
    : ~ i bi 0
    ~ < bi ( vec_len [LlBlock] . f blocks ) {
        : LlBlock blk ( vec_at [LlBlock] . f blocks bi )
        : ~ i k 0
        ~ < k ( vec_len [String] . blk lines ) {
            // (however many blanks stand between its words, as ll_parse_ret reads it)
            : ( Slice u ) t ( slice_of_str ( string_data ( vec_at [String] . blk lines k ) ) )
            : i n ( slice_len [u] t )
            : i a ( ll_skip_ws t 0 n )
            ? ( ll_at_tok t a `ret` ) {
                : i y ( ll_skip_ws t + a 3 n )
                ? || ( ll_at t y `i8*` ) ( ll_at_tok t y `ptr` ) { ^ T } {}
            } {}
            = k + k 1
        }
        = bi + bi 1
    }
    ^ F
}

@ __tv_fn_pub0 LlFn f → b {
    : i nb ( vec_len [LlBlock] . f blocks )
    : ~ i nret 0
    : ~ i bi 0
    ~ < bi nb {
        : LlBlock blk ( vec_at [LlBlock] . f blocks bi )
        : ( Vec String ) ls . blk lines
        : i nl ( vec_len [String] ls )
        // (every line the reader takes for a `ret`, however spaced: review
        // of github#2874)
        : ~ i ri 0
        ~ < ri nl {
            : LlRet pr ( ll_parse_ret ( string_data ( vec_at [String] ls ri ) ) )
            ? . pr is_ret {
                = nret + nret 1
                // (the last call before it, as the reader takes calls, past
                // comments)
                : ~ i k - ri 1
                : ~ i ci -1
                ~ & >= k 0 < ci 0 {
                    : LlCall kc ( ll_parse_call ( string_data ( vec_at [String] ls k ) ) )
                    ? . kc is_call { = ci k } {}
                    = k - k 1
                }
                ? < ci 0 { ^ F } {}
                : String cl ( __tv_sp_line ( vec_at [String] ls ci ) )
                : ~ String x ( string_new )
                ? ( string_starts_with cl `call void @__nurl_ret_owned_pub(i1 true, i64 ` ) {
                    = x ( string_substr cl 45 - - ( string_len cl ) 45 1 )
                } {
                    ? ( string_starts_with cl `call void @nurl_ret_owned_set(i64 ` ) {
                        = x ( string_substr cl 34 - - ( string_len cl ) 34 1 )
                    } { ^ F }
                }
                ? ! ( string_ends_with cl `)` ) { ^ F } {}
                ? ! ( __tv_is_zero_i64 f ( string_data x ) ) { ^ F } {}
            } {}
            = ri + ri 1
        }
        = bi + bi 1
    }
    ^ > nret 0
}

// (AGORA-1251) Line `l` trimmed, each byte the reader takes for blank space
// (`ll_is_ws`: tab, carriage return, line feed) a space: the reader keeps
// them in a line, and a word it reads may end at any (review of github#2874).
@ __tv_sp_line String l → String {
    : String t ( string_trim l )
    : ( Slice u ) b ( string_bytes t )
    : i n ( slice_len [u] b )
    : String o ( string_new )
    : ~ i k 0
    ~ < k n {
        : u c ( slice_at [u] b k )
        ? ( ll_is_ws c ) { ( string_push_char o 32 ) } { ( string_push_char o c ) }
        = k + k 1
    }
    ^ o
}

// (AGORA-1251) Is `x` the number 0 in function `f`: `0`, or a register that
// loads an `alloca i64` of the function's own, in a block where `0` was
// stored to it before the load (no load before a store: undefined), the
// slot named nowhere else (no other store to it, its address stored or
// handed nowhere: review of github#2874)?
@ __tv_is_zero_i64 LlFn f s x → b {
    ? != 0 ( nurl_str_eq x `0` ) { ^ T } {}
    ? | == 0 ( nurl_str_len x ) != ( nurl_str_get x 0 ) 37 { ^ F } {}
    : String def ( string_from x )
    ( string_push_str def ` = load i64, i64* ` )
    // (the slot the load reads)
    : ~ String slot ( string_new )
    : i nb ( vec_len [LlBlock] . f blocks )
    : ~ i bi 0
    ~ < bi nb {
        : LlBlock blk ( vec_at [LlBlock] . f blocks bi )
        : ( Vec String ) ls . blk lines
        : ~ i k 0
        ~ < k ( vec_len [String] ls ) {
            : String l ( __tv_sp_line ( vec_at [String] ls k ) )
            ? ( string_starts_with l ( string_data def ) ) {
                ? > ( string_len slot ) 0 { ^ F } {}
                = slot ( string_substr l ( string_len def ) - ( string_len l ) ( string_len def ) )
            } {}
            = k + k 1
        }
        = bi + bi 1
    }
    ? | == 0 ( string_len slot ) != ( nurl_str_get ( string_data slot ) 0 ) 37 { ^ F } {}
    : String adef ( string_clone slot )
    ( string_push_str adef ` = alloca i64` )
    : String zst ( string_from `store i64 0, i64* ` )
    ( string_push_str zst ( string_data slot ) )
    : String sp ( string_clone slot )
    ( string_push_str sp ` ` )
    : String sc ( string_clone slot )
    ( string_push_str sc `,` )
    : String srp ( string_clone slot )
    ( string_push_str srp `)` )
    : ~ b own F
    : ~ b loaded F
    = bi 0
    ~ < bi nb {
        : LlBlock blk ( vec_at [LlBlock] . f blocks bi )
        : ( Vec String ) ls . blk lines
        // (0 stored to the slot earlier in this block)
        : ~ b zero F
        : ~ i k 0
        ~ < k ( vec_len [String] ls ) {
            : String l ( __tv_sp_line ( vec_at [String] ls k ) )
            ? ( string_eq l adef ) { = own T } {
                ? ( string_eq l zst ) { = zero T } {
                    ? ( string_starts_with l ( string_data def ) ) {
                        ? ! zero { ^ F } {}
                        = loaded T
                    } {
                        // (named anywhere else: a store of another number, its
                        // address stored or handed on - not followed)
                        : String l2 ( string_from ( string_data l ) )
                        ( string_push_str l2 ` ` )
                        ? | | >= ( nurl_str_find ( string_data l2 ) ( string_data sp ) ) 0 >= ( nurl_str_find ( string_data l2 ) ( string_data sc ) ) 0 >= ( nurl_str_find ( string_data l2 ) ( string_data srp ) ) 0 { ^ F } {}
                    }
                }
            }
            = k + k 1
        }
        = bi + bi 1
    }
    ^ & own loaded
}

// (AGORA-1251) Does module `m` publish the run-time ownership bit as nurlc's
// runtime does: `nurl_ret_owned_set` / `nurl_ret_owned_get` the runtime's
// (declared, not defined here) and `__nurl_ret_owned_pub` nurlc's, handing
// its argument to `nurl_ret_owned_set` when asked (review of github#2874)?
@ __tv_ret_pub_canonical LlMod m → b {
    ? | ! ( ll_map_has . m decl_fns `nurl_ret_owned_set` ) ( ll_map_has . m def_fns `nurl_ret_owned_set` ) { ^ F } {}
    ? | ! ( ll_map_has . m decl_fns `nurl_ret_owned_get` ) ( ll_map_has . m def_fns `nurl_ret_owned_get` ) { ^ F } {}
    : i nf ( vec_len [LlFn] . m fns )
    : ~ i k 0
    ~ < k nf {
        : LlFn f ( vec_at [LlFn] . m fns k )
        ? | ( nc_is . f name `__nurl_ret_owned_pub` ) ( nc_is . f name `@__nurl_ret_owned_pub` ) {
            : String t ( __tv_sinkstr_text f )
            ^ != 0 ( nurl_str_eq ( string_data t ) `%need i1\n%p i64\nentry:\n  br i1 %need, label %pub, label %done\npub:\n  call void @nurl_ret_owned_set(i64 %p)\n  br label %done\ndone:\n  ret void\n` )
        } {}
        = k + k 1
    }
    // (not in the module at all: nothing in it calls it)
    ^ ! ( ll_map_has . m decl_fns `__nurl_ret_owned_pub` )
}

// (AGORA-2044) …and `__nurl_ret_owned_ask` nurlc's: the runtime's answer where its flag is
// true, and 0 where it is not?
@ __tv_ret_ask_canonical LlMod m → b {
    : ~ i k 0
    ~ < k ( vec_len [LlFn] . m fns ) {
        : LlFn f ( vec_at [LlFn] . m fns k )
        ? | ( nc_is . f name `__nurl_ret_owned_ask` ) ( nc_is . f name `@__nurl_ret_owned_ask` ) {
            : String t ( __tv_sinkstr_text f )
            ^ != 0 ( nurl_str_eq ( string_data t ) `%ask i1\nentry:\n  br i1 %ask, label %get, label %done\nget:\n  %p = call i64 @nurl_ret_owned_get()\n  br label %done\ndone:\n  %r = phi i64 [ 0, %entry ], [ %p, %get ]\n  ret i64 %r\n` )
        } {}
        = k + k 1
    }
    ^ F
}

// (AGORA-1970) …and are the two helpers by which a function says who owns its result, and
// its caller asks, nurlc's: `__nurl_hown_pub` hands the runtime what the flag holds,
// `__nurl_ret_own` takes that from it, each where the key is not a constant false?
@ __tv_hown_canonical LlMod m → b {
    ? | ! ( ll_map_has . m decl_fns `nurl_ret_hown_set` ) ( ll_map_has . m def_fns `nurl_ret_hown_set` ) { ^ F } {}
    ? | ! ( ll_map_has . m decl_fns `nurl_ret_hown_get` ) ( ll_map_has . m def_fns `nurl_ret_hown_get` ) { ^ F } {}
    : ~ i good 0
    : ~ i k 0
    ~ < k ( vec_len [LlFn] . m fns ) {
        : LlFn f ( vec_at [LlFn] . m fns k )
        : b says | ( nc_is . f name `__nurl_hown_pub` ) ( nc_is . f name `@__nurl_hown_pub` )
        ? | says | ( nc_is . f name `__nurl_ret_own` ) ( nc_is . f name `@__nurl_ret_own` ) {
            : s want ? says `%d ptr\n%s ptr\nentry:\n  %dv = load i1, ptr %d\n  br i1 %dv, label %t, label %x\nt:\n  %sv = load i1, ptr %s\n  %z = zext i1 %sv to i64\n  call void @nurl_ret_hown_set(i64 %z)\n  br label %x\nx:\n  ret void\n`
            `%d ptr\n%o ptr\nentry:\n  %dv = load i1, ptr %d\n  br i1 %dv, label %t, label %s\nt:\n  %g = call i64 @nurl_ret_hown_get()\n  %b = icmp ne i64 %g, 0\n  ret i1 %b\ns:\n  %ov = load i1, ptr %o\n  ret i1 %ov\n`
            ? == 0 ( nurl_str_eq ( string_data ( __tv_sinkstr_text f ) ) want ) { ^ F } {}
            = good + good 1
        } {}
        = k + k 1
    }
    ^ == good 2
}

// (AGORA-1973) Is `callee` a release nurlc writes in a destructor or a helper, and in no
// function of a program: a stage of a type's destructor, a closure's environment's, a
// Vec's, a slice's?
@ __tv_raw_drop s callee → b {
    ^ | | ( _tv_is_word `@nurl_closure_drop_nonnull @nurl_vec_drop @nurl_vec_drop_dtor @nurl_slice_drop_dtor` callee ) != 0 ( nurl_str_starts callee `@__slice_drop__` )
    & != 0 ( nurl_str_starts callee `@__nurl_fn.drop__` ) >= ( nurl_str_find callee `.from` ) 0
}

// …or one it writes in a function too, of what that function owns?
@ __tv_raw_gives s callee → b {
    ^ | | ( _tv_raw_release callee ) ( __tv_raw_drop callee ) ( _tv_is_word `@nurl_closure_drop @nurl_rc_release @nurl_arc_release @nurl_arc_weak_release` callee )
}

// Is register `r` made on `line`?
@ __tv_line_makes String line String r → b {
    : ( Slice u ) t ( slice_of_str ( string_data line ) )
    : i n ( slice_len [u] t )
    : i a ( ll_skip_ws t 0 n )
    ^ & ( ll_at t a ( string_data r ) ) ( ll_at t + a ( string_len r ) ` = ` )
}

// Is `d` nurlc's `select i1 %own, i8* %r, i8* null`, where `%r` is a call's result and
// `%own` what the call on the very next line says of whose it is? `at`: the line of
// `all_lines` it is asked for at, below them.
@ __tv_own_told TvPtrInfo pi String d i at → b {
    ? ! & ( string_starts_with d `select i1 %` ) ( string_ends_with d ` null` ) { ^ F } {}
    : ( Vec String ) rs ( vec_new [String] )
    ( ll_find_regs ( string_data d ) rs )
    ? != 2 ( vec_len [String] rs ) { ^ F } {}
    : ~ i q ( ll_map_get . pi def_idx ( string_data ( vec_at [String] rs 0 ) ) )
    : i r ( ll_map_get . pi def_idx ( string_data ( vec_at [String] rs 1 ) ) )
    ? | < q 0 < r 0 { ^ F } {}
    : String c ( string_trim ( vec_at [String] . pi def_rhs q ) )
    ? & ( string_starts_with c `icmp ne i64 %` ) ( string_ends_with c `, 0` ) {
        = q ( ll_map_get . pi def_idx ( string_data ( string_substr c 12 - ( string_len c ) 15 ) ) )
        ? < q 0 { ^ F } {}
    } {}
    // (review: a call that makes no register, between the two, answers for itself)
    : String rn ( vec_at [String] rs 1 )
    : ~ i k - at 1
    ~ & >= k 0 ! ( __tv_line_makes ( vec_at [String] . pi all_lines k ) rn ) { = k - k 1 }
    ? | < k 0 >= + k 1 at { ^ F } {}
    : String qn ( ll_first_word ( string_data ( vec_at [String] . pi all_lines + k 1 ) ) )
    ? != q ( ll_map_get . pi def_idx ( string_data qn ) ) { ^ F } {}
    : String a ( string_trim ( vec_at [String] . pi def_rhs q ) )
    ^ & ( __tv_is_call_rhs ( vec_at [String] . pi def_rhs r ) )
    | | ( string_starts_with a `call i64 @nurl_ret_owned_get(` ) ( string_starts_with a `call i64 @__nurl_ret_owned_ask(` ) ( string_starts_with a `call i1 @__nurl_ret_own(` )
}

// Right side `d` as a line of its own.
@ __tv_as_line String d → String {
    : String l ( string_from `  %x = ` )
    ( string_push_str l ( string_data d ) )
    ^ l
}

// The register address `p` is made of, by `getelementptr` and `bitcast` alone.
@ __tv_addr_root TvPtrInfo pi s p0 → String {
    : ~ String p ( string_from p0 )
    : ~ i hops 0
    ~ <= hops ( vec_len [String] . pi def_rhs ) {
        : i di ( ll_map_get . pi def_idx ( string_data p ) )
        ? < di 0 { ^ p } {}
        : String d ( string_trim ( vec_at [String] . pi def_rhs di ) )
        ? ( string_starts_with d `getelementptr ` ) {
            : i from ? ( string_starts_with d `getelementptr inbounds ` ) 23 14
            : ( Vec String ) ops ( ll_split_top ( slice_of_str ( string_data d ) ) from ( string_len d ) )
            ? < ( vec_len [String] ops ) 2 { ^ p } {}
            = p ( ll_last_word ( string_data ( vec_at [String] ops 1 ) ) )
        } {
            : i to ( nurl_str_find ( string_data d ) ` to ` )
            ? | ! ( string_starts_with d `bitcast ` ) < to 0 { ^ p } {}
            = p ( ll_last_word ( string_data ( string_substr d 0 to ) ) )
        }
        = hops + hops 1
    }
    ^ p
}

// Is what register `r` has, handed back by the last line of `ls`, read out of memory that the
// function only looks into, by the last of its lines that does anything? The memory is reached
// through what the function is lent, by numbers and globals alone; the registers that lead to it,
// parameters among them, are added to `by`. A value of the function's own is in no such memory, and nothing that is let go
// after the read can take it away.
@ __tv_out_of_lent TvCtx ctx LlMod m TvPtrInfo pi ( Vec String ) ls s r ( HashMap String i ) by → b {
    : String def ( string_from `  ` )
    ( string_push_str def r )
    ( string_push_str def ` = load ` )
    : ~ i j - ( vec_len [String] ls ) 1
    ~ && >= j 0 ! ( string_starts_with ( vec_at [String] ls j ) ( string_data def ) ) {
        : String l ( vec_at [String] ls j )
        ? || ( string_contains l `call ` ) == . ( ll_parse_store ( string_data l ) ) status 1 { ^ F } {}
        = j - j 1
    }
    ? < j 0 { ^ F } {}
    : LlLoad ld ( ll_parse_load ( string_data ( vec_at [String] ls j ) ) )
    ? || != . ld status 1 ( __tv_in_frame pi ( string_data . ld ptr ) ) { ^ F } {}
    ^ && ( __tv_lent_way ctx m pi ( string_data . ld ptr ) by 0 ) ( __tv_changes_nothing ctx m pi by )
}

// Is a number among what call `c` is given?
@ __tv_given_number LlCall c → b {
    : ~ i k 0
    ~ < k ( vec_len [String] . c raw_args ) {
        ? ( tl_number ( __tv_typed_ty ( string_data ( vec_at [String] . c raw_args k ) ) ) ) { ^ T } {}
        = k + k 1
    }
    ^ F
}

// Does the function store nothing in memory, and call nothing that changes what a parameter of its own holds,
// or takes one over? (An address read before such a call may be of memory that is gone after.) A block may be
// let go by its number, which no summary says: one that is given a number is to lead to the value (`by` has
// its result), or to stop the program.
@ __tv_changes_nothing TvCtx ctx LlMod m TvPtrInfo pi ( HashMap String i ) by → b {
    : ~ i k 0
    ~ < k ( vec_len [String] . pi all_lines ) {
        : s l ( string_data ( vec_at [String] . pi all_lines k ) )
        ? || || >= ( nurl_str_find l ` = atomicrmw ` ) 0 >= ( nurl_str_find l ` = cmpxchg ` ) 0 >= ( nurl_str_find l ` invoke ` ) 0 { ^ F } {}
        : LlStore st ( ll_parse_store l )
        ? && != . st status 0 || != . st status 1 ! ( __tv_in_frame pi ( string_data . st ptr ) ) { ^ F } {}
        ? == 3 ( __tv_line_kind l ) {
            : LlCall c ( ll_parse_call l )
            ? ! . c has_callee { ^ F } {}
            : String cn ( string_substr . c callee 1 - ( string_len . c callee ) 1 )
            // (the runtime's journal: no function of the module's that is named like it)
            ? ! && ( string_starts_with cn `nurl_journal_` ) ( __tv_runtime_has m ( string_data cn ) ) {
                : b stops ( string_starts_with ( vec_at [String] . pi all_lines ? < + k 1 ( vec_len [String] . pi all_lines ) + k 1 k ) `  unreachable` )
                ? && && ! stops || == 0 ( string_len . c res ) ! ( ll_map_has by ( string_data . c res ) ) ( __tv_given_number c ) { ^ F } {}
                : i si ( ll_map_get . ctx sink_of ( string_data cn ) )
                ? < si 0 { ^ F } {}
                ? || > ( vec_len [i] ( vec_at [( Vec i )] . ctx chg_idxs si ) ) 0 > ( vec_len [i] ( vec_at [( Vec i )] . ctx sink_idxs si ) ) 0 { ^ F } {}
            } {}
        } {}
        = k + k 1
    }
    ^ T
}

// Is `r` a handle made around an address that is kept as a number, and of nothing else
// (`vec_publish_once`'s, whose memory is the program's)?
@ __tv_around_number TvPtrInfo pi s r → b {
    : i di ( ll_map_get . pi def_idx r )
    ? < di 0 { ^ F } {}
    : LlInsert in ( ll_insertvalue ( string_data ( __tv_as_line ( vec_at [String] . pi def_rhs di ) ) ) )
    ? || ! . in ok > ( string_len . in base_reg ) 0 { ^ F } {}
    : i pd ( ll_map_get . pi def_idx ( string_data . in elt_reg ) )
    ^ && >= pd 0 ( string_starts_with ( string_trim ( vec_at [String] . pi def_rhs pd ) ) `inttoptr i64 %` )
}

// Is address `p` one in the function's own frame?
@ __tv_in_frame TvPtrInfo pi s p → b { ^ ( ll_map_has . pi local ( string_data ( __tv_addr_root pi p ) ) ) }

// Does value `v` come of parameters, numbers and globals alone: read out of memory,
// a part of one, or handed back by a call as an address or a borrow?
@ __tv_lent_way TvCtx ctx LlMod m TvPtrInfo pi s v ( HashMap String i ) by i deep → b {
    // (each asked once: where one is another's, it is so for all)
    // (a global's address, or `null`: nobody's, which is told by `@`)
    ? ! ( ll_is_reg v ) { ( ll_map_set by `@` 1 ) ^ T } {}
    // (met before: known, where no way failed that was let pass, `?`)
    ? ( ll_map_has by v ) { ^ ! ( ll_map_has by `?` ) } {}
    ? > deep 24 { ^ F } {}
    ( ll_map_set by v 1 )
    ? ( ll_map_has . pi params v ) { ^ T } {}
    : i di ( ll_map_get . pi def_idx v )
    ? < di 0 { ^ F } {}
    : String d ( string_trim ( vec_at [String] . pi def_rhs di ) )
    : String l ( __tv_as_line d )
    : LlLoad ld ( ll_parse_load ( string_data l ) )
    ? == . ld status 1 {
        ? ( tl_number . ld ty ) { ( ll_map_del by v ) ^ ( __tv_number_way ctx m pi v by + deep 1 F ) } {}
        ? ! ( __tv_in_frame pi ( string_data . ld ptr ) ) { ^ ( __tv_lent_way ctx m pi ( string_data . ld ptr ) by + deep 1 ) } {}
        // (a slot that is given one value and no other)
        : String one ( __tv_one_stored pi ( string_data ( __tv_addr_root pi ( string_data . ld ptr ) ) ) )
        ^ && > ( string_len one ) 0 ( __tv_lent_way ctx m pi ( string_data one ) by + deep 1 )
    } {}
    ? ( __tv_is_call_rhs d ) {
        : LlCall c ( ll_parse_call ( string_data l ) )
        ? ! && . c has_callee . c has_args { ^ F } {}
        : String cn ( string_substr . c callee 1 - ( string_len . c callee ) 1 )
        : i to ( nurl_str_find ( string_data l ) ` @` )
        // (`call T* @f(…)`: an address, no value that would be the function's)
        ? ! || ( ll_map_has . ctx ret_brw ( string_data cn ) ) && > to 0 == ( string_get l - to 1 ) 42 { ^ F } {}
        : ~ i k 0
        ~ < k ( vec_len [String] . c raw_args ) {
            : s a ( string_data ( vec_at [String] . c raw_args k ) )
            : String w ( ll_last_word a )
            // (a number may be a handle's word: whose it is counts, too)
            ? ( tl_number ( __tv_typed_ty a ) ) {
                ? ! ( __tv_number_way ctx m pi ( string_data w ) by + deep 1 F ) { ( ll_map_set by `?` 1 ) } {}
            } { ? ! ( __tv_lent_way ctx m pi ( string_data w ) by + deep 1 ) { ^ F } {} }
            = k + k 1
        }
        // (a source, if of no parameter's: what the program keeps under a number)
        ( ll_map_set by `#` 1 )
        ^ T
    } {}
    // (an address kept as a number)
    ? ( string_starts_with d `inttoptr ` ) {
        : i to ( nurl_str_find ( string_data d ) ` to ` )
        : String w ( ll_last_word ( string_data ( string_substr d 0 ? > to 0 to 0 ) ) )
        // (a number written there is nobody's address)
        ? ! ( ll_is_reg ( string_data w ) ) { ( ll_map_set by `@` 1 ) } {}
        ^ && > to 0 ( __tv_number_way ctx m pi ( string_data w ) by + deep 1 T )
    } {}
    : String root ( __tv_addr_root pi v )
    ? ! ( nc_is root v ) { ^ ( __tv_lent_way ctx m pi ( string_data root ) by + deep 1 ) } {}
    ? ( string_starts_with d `extractvalue ` ) {
        : ( Vec String ) rs ( vec_new [String] )
        ( ll_find_regs ( string_data d ) rs )
        ^ && == ( vec_len [String] rs ) 1 ( __tv_lent_way ctx m pi ( string_data ( vec_at [String] rs 0 ) ) by + deep 1 )
    } {}
    ^ F
}

// What number `v` is worked out of, added to `by`: an address may be kept as one, and a handle's word is one.
// Not known where a slot on the way is given more than one value, nor, where it is an address (`addr`), which of
// several it is.
@ __tv_number_way TvCtx ctx LlMod m TvPtrInfo pi s v ( HashMap String i ) by i deep b addr → b {
    ? ! ( ll_is_reg v ) { ? >= ( nurl_str_find v `@` ) 0 { ( ll_map_set by `@` 1 ) } {} ^ T } {}
    // (asked as an address, it is asked again, and so is what it is made of: `&` tells that it was)
    : String key ( string_from ? addr `&` `` )
    ( string_push_str key v )
    ? ( ll_map_has by ( string_data key ) ) { ^ ! ( ll_map_has by `?` ) } {}
    ( ll_map_set by ( string_data key ) 1 )
    ? > deep 24 { ^ F } {}
    ( ll_map_set by v 1 )
    ? ( ll_map_has . pi params v ) { ^ T } {}
    : i di ( ll_map_get . pi def_idx v )
    ? < di 0 { ^ F } {}
    : LlLoad ld ( ll_parse_load ( string_data ( __tv_as_line ( vec_at [String] . pi def_rhs di ) ) ) )
    ? == . ld status 1 {
        ? ! ( __tv_in_frame pi ( string_data . ld ptr ) ) { ^ ( __tv_lent_way ctx m pi ( string_data . ld ptr ) by + deep 1 ) } {}
        : String one ( __tv_one_stored pi ( string_data ( __tv_addr_root pi ( string_data . ld ptr ) ) ) )
        ^ && > ( string_len one ) 0 ( __tv_number_way ctx m pi ( string_data one ) by + deep 1 addr )
    } {}
    // (an address that is one of several: a number written beside is nobody's)
    : String nd ( string_trim ( vec_at [String] . pi def_rhs di ) )
    ? && addr || ( string_starts_with nd `phi ` ) ( string_starts_with nd `select ` ) { ^ F } {}
    // (a global's address among them: nobody's)
    ? && ! ( __tv_is_call_rhs ( vec_at [String] . pi def_rhs di ) ) ( string_contains ( vec_at [String] . pi def_rhs di ) `@` ) { ( ll_map_set by `@` 1 ) } {}
    // (every register that the line names: a type's or a label's name is none)
    : ( Vec String ) rs ( vec_new [String] )
    ( ll_find_regs ( string_data ( vec_at [String] . pi def_rhs di ) ) rs )
    : ~ i k 0
    ~ < k ( vec_len [String] rs ) {
        : s r ( string_data ( vec_at [String] rs k ) )
        ? || ( ll_map_has . pi params r ) >= ( ll_map_get . pi def_idx r ) 0 {
            ? || ( ll_map_has . pi local r ) ! ( __tv_number_way ctx m pi r by + deep 1 addr ) { ^ F } {}
        } {}
        = k + k 1
    }
    ^ T
}

// (AGORA-2006) The registers that hold what a function owns, 1: its owning parameters, its
// slots but those of raw text (whose own protocol is another), and its calls' fresh results.
@ __tv_own_seeds TvCtx ctx LlMod m TvPtrInfo pi LlFn f ( HashMap String i ) slot_idx ( HashMap String i ) raw_slots → ( HashMap String i ) {
    : ( HashMap String i ) o ( map_new [String i] )
    : ~ i k 0
    ~ < k ( vec_len [String] . f params ) {
        ? ( tv_owns ctx m ( string_data ( vec_at [String] . f ptypes k ) ) ) { ( ll_map_set o ( string_data ( vec_at [String] . f params k ) ) 1 ) } {}
        = k + k 1
    }
    : ( Vec String ) sl ( map_keys [String i] slot_idx )
    = k 0
    ~ < k ( vec_len [String] sl ) {
        : s sn ( string_data ( vec_at [String] sl k ) )
        ? ! ( ll_map_has raw_slots sn ) { ( ll_map_set o sn 1 ) } {}
        = k + k 1
    }
    : ( Vec String ) rs ( map_keys [String i] . pi def_idx )
    = k 0
    ~ < k ( vec_len [String] rs ) {
        : s rn ( string_data ( vec_at [String] rs k ) )
        ? && ( __tv_call_ret_aggr ( string_data ( vec_at [String] . pi def_rhs ( ll_map_get . pi def_idx rn ) ) ) ) ( __tv_call_fresh ctx pi rn ) { ( ll_map_set o rn 1 ) } {}
        = k + k 1
    }
    ^ o
}

// Does the function store a register's value into memory that is no slot of its frame?
@ __tv_stores_out TvPtrInfo pi → b {
    : ~ i k 0
    ~ < k ( vec_len [String] . pi all_lines ) {
        : s l ( string_data ( vec_at [String] . pi all_lines k ) )
        ? >= ( nurl_str_find l `store ` ) 0 {
            : LlStore st ( ll_parse_store l )
            ? && && == . st status 1 ( ll_is_reg ( string_data . st val ) ) ! ( __tv_is_slot pi ( __tv_addr_root pi ( string_data . st ptr ) ) ) { ^ T } {}
        } {}
        = k + k 1
    }
    ^ F
}

// Does the function call one that hands back an address in an argument of its own?
@ __tv_has_part_call TvCtx ctx TvPtrInfo pi → b {
    : ~ i k 0
    ~ < k ( vec_len [String] . pi def_rhs ) {
        : String d ( vec_at [String] . pi def_rhs k )
        ? && ( __tv_is_call_rhs d ) ! ( __tv_call_ret_aggr ( string_data d ) ) {
            : LlCall dc ( ll_parse_call ( string_data d ) )
            ? & . dc has_callee ( string_starts_with . dc callee `@` ) {
                : String dn ( string_substr . dc callee 1 - ( string_len . dc callee ) 1 )
                ? | ( ll_map_has . ctx ret_in ( string_data dn ) ) ( ll_map_has . ctx lend_of ( string_data dn ) ) { ^ T } {}
            } {}
        } {}
        = k + k 1
    }
    ^ F
}

// May instruction `d` be a call that hands back raw text (or an address)? Not where it is no
// call, or one whose result is plainly of another type: a type not known here may be.
@ __tv_may_make_raw s d → b {
    : ( Slice u ) t ( slice_of_str d )
    : i at ( slice_find_bytes t 0 ( slice_of_str `call ` ) )
    ? < at 0 { ^ F } {}
    : i a + at 5
    ^ ! || || || || ( ll_at t a `void ` ) ( ll_at t a `i64 ` ) ( ll_at t a `i1 ` ) ( ll_at t a `%` ) ( ll_at t a `{` )
}

// Is register `r` one that a call may have handed back raw text in?
@ __tv_calls_for_raw TvPtrInfo pi s r → b {
    : i di ( ll_map_get . pi def_idx r )
    ^ && >= di 0 ( __tv_may_make_raw ( string_data ( vec_at [String] . pi def_rhs di ) ) )
}

// (AGORA-2043) May line `ls`, which names the raw text of register `r`, take it over? Not where
// it only reads it: a compare, a load through it, or a call that neither releases it nor
// has it for its own by its summary. (A view of it kept by the callee is no owner.)
@ __tv_raw_takes TvCtx ctx s ls s r → b {
    : i lk ( __tv_line_kind ls )
    ? || == lk 1 ( __tv_is_icmp ls ) { ^ F } {}
    // (a store takes what it stores, not where)
    ? == lk 2 {
        : LlStore st ( ll_parse_store ls )
        ^ || != . st status 1 ( nc_is . st val r )
    } {}
    ? != lk 3 { ^ T } {}
    : LlCall c ( ll_parse_call ls )
    ? || ! . c has_callee ! ( string_starts_with . c callee `@` ) { ^ F } {}
    ? | ( _tv_raw_release ( string_data . c callee ) ) ( __tv_raw_gives ( string_data . c callee ) ) { ^ T } {}
    : i si ( ll_map_get . ctx sink_of ( nurl_str_slice ( string_data . c callee ) 1 - ( string_len . c callee ) 1 ) )
    ? < si 0 { ^ F } {}
    : ~ i k 0
    ~ < k ( vec_len [String] . c arg_regs ) {
        ? && && ( nc_is ( vec_at [String] . c arg_regs k ) r ) ( tv_vec_has_i ( vec_at [( Vec i )] . ctx sink_idxs si ) k ) ! ( tv_vec_has_i ( vec_at [( Vec i )] . ctx keep_idxs si ) k ) { ^ T } {}
        = k + k 1
    }
    ^ F
}

// Does the line make another name of an address in a text: a place in it, a cast, the one of
// two ways? It takes nothing over: what is done with that name does, or does not.
@ __tv_raw_renames s ls → b {
    : ( Slice u ) t ( slice_of_str ls )
    : i p ( ll_rhs_pos t )
    ? < p 0 { ^ F } {}
    ^ || || || || || ( ll_at t p `getelementptr ` ) ( ll_at t p `bitcast ` ) ( ll_at t p `ptrtoint ` ) ( ll_at t p `inttoptr ` ) ( ll_at t p `phi ` ) ( ll_at t p `select ` )
}

// Is there a block of those met (`seen` 1) from which no way leads to one marked 2?
@ __tv_goes_round LlFn f ( Vec i ) seen → b {
    : ~ ( Vec i ) st ( vec_clone [i] seen )
    : i n ( vec_len [i] st )
    : ~ b more T
    ~ more {
        = more F
        // (from the last: a way leads on to later blocks, but for a loop's)
        : ~ i t n
        ~ > t 0 {
            = t - t 1
            ? == 1 ( vec_at [i] st t ) {
                : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks t ) lines
                : ( Vec String ) ss ( __td_succs ( string_data ( vec_at [String] ls - ( vec_len [String] ls ) 1 ) ) )
                : ~ i u 0
                ~ < u n {
                    ? && == 2 ( vec_at [i] st u ) ( tv_vec_has_s ss ( string_data . ( vec_at [LlBlock] . f blocks u ) label ) ) { ( vec_set [i] st t 2 ) = more T } {}
                    = u + u 1
                }
            } {}
        }
    }
    : ~ i t 0
    ~ < t n { ? == 1 ( vec_at [i] st t ) { ^ T } {} = t + t 1 }
    ^ F
}

// …and is there a way from the call that makes it (line `k` of block `b`) out of the function,
// or to that call again, on which no line takes it? It leaks there: at a `ret`, and where a
// call panics before anything has the text, since no slot of the journal holds it
// (`journal`: the function may run under a `recover`; a way that ends in no `ret` ends in
// such a call). (One that nothing takes in the block it is made in, as nurlc writes none, is
// followed through the blocks after it. Of a branch of that block whose bool the walk knows,
// `meta`, the one way.) A block no way from which leads to a line that takes it
// goes round for ever with it.
@ __tv_raw_untaken TvCtx ctx LlFn f i b i k s r b journal TvMeta meta → b {
    : ~ ( Vec i ) work ( vec_new [i] )
    // (by block: 0 not met, 1 met, 2 a line there takes it)
    : ~ ( Vec i ) seen ( vec_new [i] )
    : ~ b joins F
    // (the register, and those that name an address made from it)
    : ~ ( Vec String ) names ( vec_new [String] )
    ( vec_push [String] names ( string_from r ) )
    : ~ i at b
    : ~ i from + k 1
    ~ T {
        : LlBlock blk ( vec_at [LlBlock] . f blocks at )
        : i n ( vec_len [String] . blk lines )
        : ~ b taken F
        : ~ i j from
        ~ & ! taken < j n {
            : s ls ( string_data ( vec_at [String] . blk lines j ) )
            ? && && == at b == j k == from 0 { ^ T } {}
            : ~ i ai 0
            : ~ b read F
            ~ && ! taken < ai ( vec_len [String] names ) {
                : s an ( string_data ( vec_at [String] names ai ) )
                ? ( ll_has_reg_tok ls an ) {
                    ? ( __tv_raw_renames ls ) { = read T } { ? ( __tv_raw_takes ctx ls an ) { = taken T } {} }
                } {}
                = ai + ai 1
            }
            ? read {
                : ~ i lse 0
                ?? ( ll_lhs_reg ( slice_of_str ls ) lse ) { T d → { ? ! ( tv_vec_has_s names ( string_data d ) ) { ( vec_push [String] names d ) } {} } F → {} }
            } {}
            ? taken {} {
                ? && journal == 3 ( __tv_line_kind ls ) {
                    : LlCall c ( ll_parse_call ls )
                    // (a release by its flag or by value too, where the destructor it runs may)
                    : b drops ( string_starts_with . c callee `@__dropif` )
                    ? && ? drops ( __tv_dropif_can_panic ctx ls ) ( __tv_can_panic ctx ( string_data . c callee ) ) ! ( __tv_call_args_nopanic c ) { ^ T } {}
                } {}
            }
            = j + j 1
        }
        ? ! taken {
            : ~ ( Vec String ) ss ? > n 0 ( __td_succs ( string_data ( vec_at [String] . blk lines - n 1 ) ) ) ( vec_new [String] )
            // (a `ret`, an `unreachable`, a terminator that is not read)
            ? == 0 ( vec_len [String] ss ) { ^ T } {}
            ? && == at b > from 0 {
                : LlBrCond bc ( ll_br_cond ( string_data ( vec_at [String] . blk lines - n 1 ) ) )
                : i v ? . bc ok ( __tv_bool_of meta ( string_data . bc cond ) ) -1
                ? >= v 0 { = ss ( vec_new [String] ) ( vec_push [String] ss ( string_clone ? == v 1 . bc t_lab . bc e_lab ) ) } {}
            } {}
            : ~ i q 0
            ~ < q ( vec_len [String] ss ) {
                : ~ i t 0
                ~ < t ( vec_len [LlBlock] . f blocks ) {
                    ? == t ( vec_len [i] seen ) { ( vec_push [i] seen 0 ) } {}
                    ? ( string_eq . ( vec_at [LlBlock] . f blocks t ) label ( vec_at [String] ss q ) ) {
                        ? == 0 ( vec_at [i] seen t ) {
                            ( vec_set [i] seen t 1 )
                            ( vec_push [i] work t )
                        } { = joins T }
                    } {}
                    = t + t 1
                }
                = q + q 1
            }
        } { ? == from 0 { ( vec_set [i] seen at 2 ) } {} }
        ?? ( vec_pop [i] work ) {
            T w → { = at w }
            F → { ^ && joins ( __tv_goes_round f seen ) }
        }
        = from 0
    }
    ^ F
}

// (AGORA-2021) The results of calls that hand back an address in one of their arguments
// (`string_data`), of a value of `own`, each put in `out`: is there one?
@ __tv_lent_parts TvCtx ctx TvPtrInfo pi TvMeta meta ( HashMap String i ) slot_idx ( HashMap String i ) own ( HashMap String i ) out → b {
    : ( Vec String ) rs ( map_keys [String i] . pi def_idx )
    : ~ b any F
    : ~ i k 0
    ~ < k ( vec_len [String] rs ) {
        : s rn ( string_data ( vec_at [String] rs k ) )
        : String d ( string_trim ( vec_at [String] . pi def_rhs ( ll_map_get . pi def_idx rn ) ) )
        ? && ( __tv_is_call_rhs d ) ! ( __tv_call_ret_aggr ( string_data d ) ) {
            : ( HashMap String i ) seen ( map_new [String i] )
            ? ( __tv_derives_tracked ctx pi meta slot_idx own T rn seen 0 ) {
                ( ll_map_set out rn 1 )
                = any T
            } {}
        } {}
        = k + k 1
    }
    ^ any
}

// Is `r` a slot of the frame?
@ __tv_is_slot TvPtrInfo pi String r → b {
    : i d ( ll_map_get . pi def_idx ( string_data r ) )
    ^ & >= d 0 ( string_starts_with ( string_trim ( vec_at [String] . pi def_rhs d ) ) `alloca ` )
}

// (AGORA-1973) The registers that hold what a function's caller owns, 1: a parameter it is
// lent and does not change through its handle, the slot nurlc stores it in, and each slot
// something out of one is stored in (a second name of it, a field, an element), but for one
// that takes it where its callee says at run time that it is the function's own
// (`__tv_own_told`). Other memory one is put in is the function's own; but from then on what
// is read out of any memory that is no slot of the frame may be the caller's, by whatever
// address: TV_HELD is there then, and with it each slot whose own address was put in memory,
// the panic journal's table left out. TV_HOMES says that this is such a map.
: s TV_HOMES `*homes`
: s TV_HELD `*held`

@ __tv_lent_homes TvCtx ctx TvPtrInfo pi TvMeta meta ( HashMap String i ) slot_idx ( HashMap String i ) lent → ( HashMap String i ) {
    : ( HashMap String i ) o ( map_new [String i] )
    : ( Vec LlStore ) left ( vec_new [LlStore] )
    : ( Vec String ) known ( vec_new [String] )
    : ~ i k 0
    ~ < k ( vec_len [String] . pi all_lines ) {
        : s l ( string_data ( vec_at [String] . pi all_lines k ) )
        ? >= ( nurl_str_find l `store ` ) 0 {
            : LlStore st ( ll_parse_store l )
            ? & == . st status 1 ( ll_is_reg ( string_data . st val ) ) {
                : i di ( ll_map_get . pi def_idx ( string_data . st val ) )
                : String d ? < di 0 ( string_new ) ( string_trim ( vec_at [String] . pi def_rhs di ) )
                ? ! ( __tv_own_told pi d k ) { ( vec_push [LlStore] left @ LlStore { 1 ( string_clone . st val ) ( __tv_addr_root pi ( string_data . st ptr ) ) ( string_clone . st ty ) } ) } {}
                : String of ( __tv_addr_root pi ( string_data . st val ) )
                ? & ( __tv_is_slot pi of ) ! ( nc_is ( __tv_addr_root pi ( string_data . st ptr ) ) `%__jc` ) { ( vec_push [String] known of ) } {}
            } {}
        } {}
        = k + k 1
    }
    : ( Vec String ) ks ( map_keys [String i] lent )
    = k 0
    ~ < k ( vec_len [String] ks ) {
        ( ll_map_set o ( string_data ( vec_at [String] ks k ) ) 1 )
        = k + k 1
    }
    : ~ b more > ( map_len [String i] o ) 0
    ( ll_map_set o TV_HOMES 1 )
    ~ more {
        = more F
        = k 0
        ~ < k ( vec_len [LlStore] left ) {
            : LlStore st ( vec_at [LlStore] left k )
            : s home ? ( __tv_is_slot pi . st ptr ) ( string_data . st ptr ) TV_HELD
            ? ! ( ll_map_has o home ) {
                : ( HashMap String i ) seen ( map_new [String i] )
                ? ( __tv_derives_tracked ctx pi meta slot_idx o T ( string_data . st val ) seen 0 ) {
                    ( ll_map_set o home 1 )
                    = more T
                    ? ( nc_is ( string_from home ) TV_HELD ) {
                        : ~ i e 0
                        ~ < e ( vec_len [String] known ) { ( ll_map_set o ( string_data ( vec_at [String] known e ) ) 1 ) = e + e 1 }
                    } {}
                } {}
            } {}
            = k + k 1
        }
    }
    ^ o
}

// Does register `reg` point into memory a tracked value or slot owns? It is
// followed back through `extractvalue`, `getelementptr`, casts, `load`,
// `phi` and `select` (not through calls: a call's result is its own).
@ __tv_derives_tracked TvCtx ctx TvPtrInfo pi TvMeta meta ( HashMap String i ) slot_idx ( HashMap String i ) dead_slot b only s reg ( HashMap String i ) seen i depth → b {
    ? ! ( ll_is_reg reg ) { ^ F } {}
    // a register already walked adds no source (a phi cycle); `seen` bounds
    // the walk, the depth only the recursion (fail closed past it)
    ? ( ll_map_has seen reg ) { ^ F } {}
    ? > depth 4096 { ^ T } {}
    ( ll_map_set seen reg 1 )
    // (a register gone dead, or stored into a tracked slot: `dead_slot`)
    // (`only`: nothing but `dead_slot` is a source)
    ? ( ll_map_has dead_slot reg ) { ^ T } {}
    ? & ! only | | ( ll_map_has . meta reg_slot reg ) ( ll_map_has . meta agg_of reg ) | ( ll_map_has slot_idx reg ) ( ll_map_has . pi mv_n reg ) { ^ T } {}
    : i di ( ll_map_get . pi def_idx reg )
    ? < di 0 { ^ F } {}
    : String d ( string_trim ( vec_at [String] . pi def_rhs di ) )
    : String fw ( ll_first_word ( string_data d ) )
    // (AGORA-1280) a call's result the caller owns (its summary says so) is
    // tracked from the call on, before anything takes it up: the walk gives
    // it its slot where it is consumed, so a raw free of it before would be
    // a release the graph does not show (raw text a call hands back is the
    // raw text protocol's: nurlc frees such a temporary with `nurl_free`)
    // (only a result of a named or aggregate type, `%T` / `{ … }`, which
    // owns memory: a number or a pointer handed back is not - review of
    // github#2872)
    ? & & ! only ( __tv_call_fresh ctx pi reg ) ( __tv_call_ret_aggr ( string_data d ) ) { ^ T } {}
    // (AGORA-1973) an address in what a parameter holds, handed back (`string_data`), or
    // a part of it lent
    ? | ( nc_is fw `call` ) ( nc_is fw `tail` ) {
        : LlCall dc ( ll_parse_call ( string_data d ) )
        ? | ! . dc has_callee ! ( string_starts_with . dc callee `@` ) { ^ F } {}
        : String dn ( string_substr . dc callee 1 - ( string_len . dc callee ) 1 )
        : i mp ( ll_map_get . ctx ret_in ( string_data dn ) )
        : i ml ( ll_map_get . ctx lend_of ( string_data dn ) )
        : i mk | ? < mp 0 0 mp ? < ml 0 0 ml
        : ~ i ak 0
        ~ & > mk 0 < ak ( vec_len [String] . dc arg_regs ) {
            ? & != 0 & mk << 1 ak ( __tv_derives_tracked ctx pi meta slot_idx dead_slot only ( string_data ( vec_at [String] . dc arg_regs ak ) ) seen + depth 1 ) { ^ T } {}
            = ak + ak 1
        }
        ^ F
    } {}
    : b through | | | ( nc_is fw `extractvalue` ) ( nc_is fw `getelementptr` ) | ( nc_is fw `bitcast` ) ( nc_is fw `addrspacecast` )
    | | ( nc_is fw `load` ) ( nc_is fw `phi` ) | ( nc_is fw `select` ) | ( nc_is fw `inttoptr` ) ( nc_is fw `ptrtoint` )
    // (what a function's caller owns, wherever it goes but into a comparison: and out of
    // memory it was put in, `__tv_lent_homes`)
    ? ( ll_map_has dead_slot TV_HOMES ) {
        ? | ( nc_is fw `icmp` ) ( nc_is fw `fcmp` ) { ^ F } {}
        ? & ( nc_is fw `load` ) ( ll_map_has dead_slot TV_HELD ) {
            : String at ( __tv_addr_root pi ( string_data . ( ll_parse_load ( string_data ( __tv_as_line d ) ) ) ptr ) )
            : i ad ( ll_map_get . pi def_idx ( string_data at ) )
            ? | < ad 0 ! ( string_starts_with ( string_trim ( vec_at [String] . pi def_rhs ad ) ) `alloca ` ) { ^ T } {}
        } {}
    } { ? ! through { ^ F } {} }
    : ( Vec String ) rgs ( vec_new [String] )
    ( ll_find_regs ( string_data d ) rgs )
    : i nr ( vec_len [String] rgs )
    : ~ i k 0
    ~ < k nr {
        ? ( __tv_derives_tracked ctx pi meta slot_idx dead_slot only ( string_data ( vec_at [String] rgs k ) ) seen + depth 1 ) { ^ T } {}
        = k + k 1
    }
    ^ F
}

// The register a temporary's value was first named by: `res` of a clone
// that did not clone is its source's value (`tmp_alias`).
@ __tv_tmp_root ( HashMap String i ) tmp_alias ( Vec String ) tmp_src s reg → String {
    : ~ String r ( string_from reg )
    : ~ i hops 0
    ~ < hops 16 {
        : i ai ( ll_map_get tmp_alias ( string_data r ) )
        ? < ai 0 { ^ r } {}
        = r ( string_clone ( vec_at [String] tmp_src ai ) )
        = hops + hops 1
    }
    ^ r
}

// The type of a typed value written `<type> <value>` (a call's argument, a
// `ret`'s operand): the words before the last, the first of them when it
// names a type (`%T`), so that an attribute after it is not read as part of it.
@ __tv_typed_ty s typed → String {
    : String t ( string_trim ( string_from typed ) )
    : ( Slice u ) w ( slice_of_str ( string_data t ) )
    : i n ( slice_len [u] w )
    : ~ i e n
    ~ & > e 0 != ( slice_byte w - e 1 ) 32 { = e - e 1 }
    : String ty ( ll_trim_window w 0 e )
    ? & > ( string_len ty ) 0 ( string_starts_with ty `%` ) {
        : ( Slice u ) y ( slice_of_str ( string_data ty ) )
        : i yn ( slice_len [u] y )
        : ~ i k 0
        ~ & < k yn != ( slice_byte y k ) 32 { = k + k 1 }
        ^ ( ll_trim_window y 0 k )
    } {}
    ^ ty
}

// The `extractvalue T %v, 0…` whose pointer word `w` is made of (`ptrtoint`), its right
// side; empty where it is made otherwise.
@ __tv_word_src TvPtrInfo pi s w → String {
    : i wi ( ll_map_get . pi def_idx w )
    ? < wi 0 { ^ ( string_new ) } {}
    : String wd ( string_trim ( vec_at [String] . pi def_rhs wi ) )
    ? | ! ( string_starts_with wd `ptrtoint ` ) ! ( string_ends_with wd ` to i64` ) { ^ ( string_new ) } {}
    : ( Vec String ) rs ( vec_new [String] )
    ( ll_find_regs ( string_data wd ) rs )
    ? == 0 ( vec_len [String] rs ) { ^ ( string_new ) } {}
    : i pd ( ll_map_get . pi def_idx ( string_data ( vec_at [String] rs - ( vec_len [String] rs ) 1 ) ) )
    ? < pd 0 { ^ ( string_new ) } {}
    : String d ( string_trim ( vec_at [String] . pi def_rhs pd ) )
    ^ ? ( string_starts_with d `extractvalue %` ) d ( string_new )
}

// The type of what the variant `%b` is of keeps in word `N` of `insertvalue %E %b, i64 %w, N`,
// line `ls`; none for no enum, a word the variant has nothing in, and a variant that is not
// known: it is the number at place 0 of the literal `%b` goes back to.
@ __tv_word_ty TvCtx ctx TvPtrInfo pi s ls → ?String {
    : ( Slice u ) t ( slice_of_str ls )
    : i p ( nurl_str_find ls `insertvalue ` )
    ? < p 0 { ^ @ ?String { F } } {}
    : ( Vec String ) ops ( ll_split_top t + p 12 ( slice_len [u] t ) )
    ? != 3 ( vec_len [String] ops ) { ^ @ ?String { F } } {}
    : i at ( nurl_str_to_int ( string_data ( string_trim ( vec_at [String] ops 2 ) ) ) )
    : String en ( tg_norm ( string_data ( __tv_typed_ty ( string_data ( vec_at [String] ops 0 ) ) ) ) )
    : i k ( ll_map_get . ctx part_ix ( string_data en ) )
    ? < k 0 { ^ @ ?String { F } } {}
    : ( Vec TvPay ) ps ( vec_at [( Vec TvPay )] . ctx pays k )
    ? == 0 ( vec_len [TvPay] ps ) { ^ @ ?String { F } } {}
    // (each line of the literal, back to the one that gives its variant)
    : ~ String b ( ll_arg_value ( string_data ( vec_at [String] ops 0 ) ) )
    : ~ i vk -1
    : ~ i hops 0
    ~ & < vk 0 <= hops ( vec_len [String] . pi def_rhs ) {
        : i di ( ll_map_get . pi def_idx ( string_data b ) )
        ? < di 0 { ^ @ ?String { F } } {}
        : String d ( string_trim ( vec_at [String] . pi def_rhs di ) )
        ? ! ( string_starts_with d `insertvalue ` ) { ^ @ ?String { F } } {}
        : ( Vec String ) bo ( ll_split_top ( slice_of_str ( string_data d ) ) 12 ( string_len d ) )
        ? != 3 ( vec_len [String] bo ) { ^ @ ?String { F } } {}
        : String v ( ll_last_word ( string_data ( vec_at [String] bo 1 ) ) )
        ? ( nc_is ( string_trim ( vec_at [String] bo 2 ) ) `0` ) {
            ? | == 0 ( string_len v ) ! ( ll_is_digit ( string_get v 0 ) ) { ^ @ ?String { F } } {}
            = vk ( nurl_str_to_int ( string_data v ) )
        } { = b ( ll_arg_value ( string_data ( vec_at [String] bo 0 ) ) ) }
        = hops + hops 1
    }
    : ~ i j 0
    ~ < j ( vec_len [TvPay] ps ) {
        : TvPay y ( vec_at [TvPay] ps j )
        ? & == . y vk vk == + . y pi 1 at { ^ @ ?String { T ( string_clone . y ty ) } } {}
        = j + j 1
    }
    ^ @ ?String { F }
}

// Does `insertvalue`, line `ls`, write the number of an enum's variant?
@ __tv_ins_tag TvCtx ctx s ls → b {
    : ( Slice u ) t ( slice_of_str ls )
    : i p ( nurl_str_find ls `insertvalue ` )
    ? < p 0 { ^ F } {}
    : ( Vec String ) ops ( ll_split_top t + p 12 ( slice_len [u] t ) )
    ? | != 3 ( vec_len [String] ops ) ! ( nc_is ( string_trim ( vec_at [String] ops 2 ) ) `0` ) { ^ F } {}
    : i k ( ll_map_get . ctx part_ix ( string_data ( tg_norm ( string_data ( __tv_typed_ty ( string_data ( vec_at [String] ops 0 ) ) ) ) ) ) )
    ^ & >= k 0 > ( vec_len [TvPay] ( vec_at [( Vec TvPay )] . ctx pays ? < k 0 0 k ) ) 0
}

// May the word `w`, which the walk does not follow, stand where an enum keeps a `ty`? One
// that owns nothing and has no box may be any number; else it is the pointer of a value of
// that type, or of a block made for it.
@ __tv_word_may TvCtx ctx LlMod m TvPtrInfo pi s w String ty → b {
    : b boxed ( tge_boxed ctx m ( string_data ty ) 0 )
    ? & ! boxed ! ( tv_owns ctx m ( string_data ty ) ) { ^ T } {}
    // (none there: nothing to release)
    ? ! ( ll_is_reg w ) { ^ ( nc_is ( string_from w ) `0` ) } {}
    ? > ( string_len ( __tv_word_src pi w ) ) 0 { ^ & ! boxed ( nc_is ( tg_norm ( string_data ( __tv_extract_ty pi w ) ) ) ( string_data ty ) ) } {}
    : i wi ( ll_map_get . pi def_idx w )
    ? < wi 0 { ^ F } {}
    : String d ( string_trim ( vec_at [String] . pi def_rhs wi ) )
    : i to ( nurl_str_find ( string_data d ) ` to ` )
    ? | ! ( string_starts_with d `ptrtoint ` ) < to 0 { ^ F } {}
    : String at ( __tv_addr_root pi ( string_data ( ll_last_word ( string_data ( string_substr d 0 to ) ) ) ) )
    : i ai ( ll_map_get . pi def_idx ( string_data at ) )
    ^ & >= ai 0 ( string_starts_with ( string_trim ( vec_at [String] . pi def_rhs ai ) ) `call i8* @nurl_alloc(` )
}

// The type of the value word `w` is made of.
@ __tv_extract_ty TvPtrInfo pi s w → String {
    : String d ( __tv_word_src pi w )
    ^ ( ll_first_word ( string_data ( string_substr d 13 - ( string_len d ) 13 ) ) )
}

// The register of the value word `w` is, where that value is the function's own, in a slot
// of the walk: the word is its one pointer (`extractvalue %String %v, 0`, `ptrtoint`), and
// whoever has it has the value. Empty for any other word.
@ __tv_word_of TvCtx ctx LlMod m TvPtrInfo pi TvAbs abs TvMeta meta ( HashMap String i ) tmp_alias ( Vec String ) tmp_src s w → String {
    ? | ! ( ll_is_reg w ) ( ll_map_has . meta reg_slot w ) { ^ ( string_new ) } {}
    : String d ( __tv_word_src pi w )
    ? == 0 ( string_len d ) { ^ ( string_new ) } {}
    : ( Vec String ) ops ( ll_split_top ( slice_of_str ( string_data d ) ) 13 ( string_len d ) )
    : i no ( vec_len [String] ops )
    ? < no 2 { ^ ( string_new ) } {}
    : ~ i k 1
    ~ < k no { ? ! ( nc_is ( string_trim ( vec_at [String] ops k ) ) `0` ) { ^ ( string_new ) } {} = k + k 1 }
    : String ty ( __tv_extract_ty pi w )
    // (review) of more than that pointer, or in a box, it is no such value
    ? | ! ( tv_owns ctx m ( string_data ty ) ) ( tge_boxed ctx m ( string_data ty ) 0 ) { ^ ( string_new ) } {}
    : String v ( ll_arg_value ( string_data ( vec_at [String] ops 0 ) ) )
    : i vs ( __tv_moved_slot abs meta ( ll_map_get . meta reg_slot ( string_data v ) ) )
    ? < vs 0 { ^ ? ( __tv_is_fresh ctx pi tmp_alias tmp_src ( string_data v ) ) v ( string_new ) } {}
    ? | == ( vec_at [i] . abs sk vs ) SS_LENT ( tv_chg abs vs ) { ^ ( string_new ) } {}
    ^ v
}

// The register of the value word `w` is made of, whosever that value is; `` for any other.
@ __tv_word_val TvPtrInfo pi s w → String {
    ? ! ( ll_is_reg w ) { ^ ( string_new ) } {}
    : String d ( __tv_word_src pi w )
    ? == 0 ( string_len d ) { ^ ( string_new ) } {}
    : ( Vec String ) ops ( ll_split_top ( slice_of_str ( string_data d ) ) 13 ( string_len d ) )
    ^ ? > ( vec_len [String] ops ) 0 ( ll_arg_value ( string_data ( vec_at [String] ops 0 ) ) ) ( string_new )
}

// The type of the element an `insertvalue` line puts in: its second
// operand, `<type> <value>` (`` when the line is not read).
@ __tv_ins_elt_ty s ls → String {
    : ( Slice u ) t ( slice_of_str ls )
    : i n ( slice_len [u] t )
    : i p ( nurl_str_find ls `insertvalue ` )
    ? < p 0 { ^ ( string_new ) } {}
    : ( Vec String ) parts ( ll_split_top t + p 12 n )
    ? < ( vec_len [String] parts ) 2 { ^ ( string_new ) } {}
    ^ ( __tv_typed_ty ( string_data ( vec_at [String] parts 1 ) ) )
}

// The type the call `pc` passes the register `reg` as (`` when it passes it
// nowhere).
@ __tv_arg_ty LlCall pc s reg → String {
    : i na ( vec_len [String] . pc raw_args )
    : ~ i k 0
    ~ < k na {
        ? ( nc_is ( vec_at [String] . pc arg_regs k ) reg ) { ^ ( __tv_typed_ty ( string_data ( vec_at [String] . pc raw_args k ) ) ) } {}
        = k + k 1
    }
    ^ ( string_new )
}

// (AGORA-2021) Is each argument of call `pc` of the type the module's own definition of its
// callee has there, where either owns something?
@ __tv_args_fit TvCtx ctx LlMod m LlCall pc → b {
    // (a call through a register is of no function by name)
    ? | | ! . pc has_callee ! . pc has_args ! ( string_starts_with . pc callee `@` ) { ^ T } {}
    : i fi ( ll_map_get . ctx fn_ix ( nurl_str_slice ( string_data . pc callee ) 1 ( string_len . pc callee ) ) )
    ? < fi 0 { ^ T } {}
    : LlFn g ( vec_at [LlFn] . m fns fi )
    : i n ( vec_len [String] . g ptypes )
    ? . g unread { ^ T } {}
    ? != n ( vec_len [String] . pc raw_args ) { ^ F } {}
    : ~ i k 0
    ~ < k n {
        : String a ( vec_at [String] . pc raw_args k )
        : String p ( vec_at [String] . g ptypes k )
        : i ca ? == 0 ( string_len a ) 0 ( string_get a 0 )
        : i cp ? == 0 ( string_len p ) 0 ( string_get p 0 )
        ? | | == ca 37 == ca 123 | == cp 37 == cp 123 {
            // (as nearly every call has it: the very words)
            : i e ( string_len p )
            ? ! & & ( string_starts_with a ( string_data p ) ) > ( string_len a ) e == 32 ( string_get a ? > ( string_len a ) e e 0 ) {
                : String at ( tg_norm ( string_data ( __tv_typed_ty ( string_data a ) ) ) )
                : String pt ( tg_norm ( string_data p ) )
                // (what owns nothing is nobody's to release: nurlc gives an enum with no
                // payload as its number. An address is asked for by what stands there, where
                // both say: `ptr` and `i8*` do not)
                ? ! ( string_eq at pt ) {
                    : b addr & ( __tv_is_address at ) ( __tv_is_address pt )
                    ? & addr ! & ( __tv_names_pointee at ) ( __tv_names_pointee pt ) {} {
                        ? | ( tv_owns ctx m ( string_data ( __tv_pointee at addr ) ) ) ( tv_owns ctx m ( string_data ( __tv_pointee pt addr ) ) ) { ^ F } {}
                    }
                } {}
            } {}
        } {}
        = k + k 1
    }
    ^ T
}

// Is it the address of a struct or an enum, by name or by its parts?
@ __tv_names_pointee String ty → b { ^ & ( string_ends_with ty `*` ) | ( string_starts_with ty `%` ) ( string_starts_with ty `{` ) }

// What stands at an address of type `ty`, or `ty` itself where it is none.
@ __tv_pointee String ty b addr → String { ^ ? addr ( string_substr ty 0 - ( string_len ty ) 1 ) ( string_clone ty ) }

@ __tv_is_address String ty → b { ^ | ( string_ends_with ty `*` ) ( string_starts_with ty `ptr` ) }

// A temporary (AGORA-1017 review): the result of a call whose summary says it
// is a fresh owned value, never stored into a slot. The model takes it up at
// its first release or hand-on: its virtual slot gets a block (`new`) when
// it has none yet, and the release or hand-on acts on it; a second one finds
// it released, and a use after it reads a released value. The slot is reset
// (`put`) where the call defines the register again (a loop). -1: `reg` is
// not a temporary the model can track.
// Is `reg` (through its copies) the result of a call whose summary says it
// is a fresh owned value?
@ __tv_is_fresh TvCtx ctx TvPtrInfo pi ( HashMap String i ) tmp_alias ( Vec String ) tmp_src s reg → b {
    : String root ( __tv_tmp_root tmp_alias tmp_src reg )
    // (AGORA-1126) a view of what the call lends back is not fresh
    ? ( ll_map_has . pi lviews ( string_data root ) ) { ^ F } {}
    : i di ( ll_map_get . pi def_idx ( string_data root ) )
    ? < di 0 { ^ F } {}
    : LlCall dc ( ll_parse_call ( string_data ( vec_at [String] . pi def_rhs di ) ) )
    ? | ! . dc has_callee ! ( string_starts_with . dc callee `@` ) { ^ F } {}
    : String cn ( string_substr . dc callee 1 - ( string_len . dc callee ) 1 )
    ^ ( ll_map_has . ctx ret_fresh ( string_data cn ) )
}

// (AGORA-1970) …and of one whose result is its caller's on every call?
@ __tv_is_own TvCtx ctx TvPtrInfo pi ( HashMap String i ) tmp_alias ( Vec String ) tmp_src s reg → b {
    ? ! ( __tv_is_fresh ctx pi tmp_alias tmp_src reg ) { ^ F } {}
    : String root ( __tv_tmp_root tmp_alias tmp_src reg )
    ^ ( __tv_ret_strict ctx ( string_data ( vec_at [String] . pi def_rhs ( ll_map_get . pi def_idx ( string_data root ) ) ) ) )
}

// (AGORA-1608) The registers the walk may take up at the call that makes
// them: each the result of a call whose summary says it is the caller's on
// every call, of a type that owns something. Those stay whose every use is
// one the walk reads (__tv_eager_use; the liveness pass, which meets every
// use, takes out the others): the release by value under a true flag, an
// argument of a call with a summary (lent, or handed to a `sink`), or the
// length or an element's address of the slice it is. Whatever path to a
// return does not release it or hand it on leaks it, which the return's
// check (or that of a register gone dead) sees. A value with any other use
// (stored, joined, put into a literal, handed back) is taken up where that
// use is met, as before.
@ __tv_eager_cands TvCtx ctx LlMod m TvPtrInfo pi → ( HashMap String i ) {
    : ( HashMap String i ) out ( map_new [String i] )
    : ( Vec String ) regs ( map_keys [String i] . pi def_idx )
    : i nr ( vec_len [String] regs )
    : ~ i k 0
    ~ < k nr {
        : s rn ( string_data ( vec_at [String] regs k ) )
        : s rhs ( string_data ( vec_at [String] . pi def_rhs ( ll_map_get . pi def_idx rn ) ) )
        ? & ( __tv_call_ret_aggr rhs ) ( __tv_ret_strict ctx rhs ) {
            // (a named type that owns, or a slice, `{ T*, i64 }`)
            : String ty ( __tv_call_ty rhs )
            ? | ( tv_owns ctx m ( string_data ty ) ) ( string_ends_with ty `*, i64 }` ) { ( ll_map_set out rn 1 ) } {}
        } {}
        = k + k 1
    }
    ^ out
}

// (AGORA-1608) Is the register line `ls` defines read by nothing but
// `getelementptr`s, and by casts of it read by nothing else either? `todo`:
// the registers to ask about, each once (a type's name reads as a register
// does, `%P*`, and casts in code never run may name each other).
@ __tv_only_indexed TvPtrInfo pi s ls → b { ^ >= ( __tv_only_used pi ls ` = getelementptr ` `` ` = bitcast ` ) 0 }

// (AGORA-1637) Is the register line `ls` defines, a value, read by nothing
// but comparisons of its pointers with others' (`icmp eq`, `icmp ne` of an
// `extractvalue` of it), one at least? nurlc asks so whether a value it stores is the one
// the slot held; what the pointers name is not read, so the slot may hold a
// value released before.
@ __tv_only_compared TvPtrInfo pi s ls → b { ^ > ( __tv_only_used pi ls ` = icmp eq ` ` = icmp ne ` ` = extractvalue ` ) 0 }

// Is the register line `ls` defines read by nothing but lines with `end` or
// `end2` (none where empty), and by `through` lines whose own register is
// read by nothing else either? How many times by the first two; -1: no.
@ __tv_only_used TvPtrInfo pi s ls s end s end2 s through → i {
    : ~ i ends 0
    : ( Vec String ) todo ( vec_new [String] )
    : ~ i srs 0
    ?? ( ll_lhs_reg ( slice_of_str ls ) srs ) {
        T rn → { ( vec_push [String] todo rn ) }
        F → { ^ -1 }
    }
    : i nl ( vec_len [String] . pi all_lines )
    : ~ i q 0
    ~ < q ( vec_len [String] todo ) {
        : String rn ( string_clone ( vec_at [String] todo q ) )
        : ~ i k 0
        ~ < k nl {
            : s l2 ( string_data ( vec_at [String] . pi all_lines k ) )
            : ( Vec String ) rg ( vec_new [String] )
            ( ll_find_regs l2 rg )
            : ~ i j ? >= ( ll_rhs_pos ( slice_of_str l2 ) ) 0 1 0
            ~ < j ( vec_len [String] rg ) {
                : b here ( eq_string ( string_data ( vec_at [String] rg j ) ) ( string_data rn ) )
                : b at_end | >= ( nurl_str_find l2 end ) 0 & != 0 ( nurl_str_len end2 ) >= ( nurl_str_find l2 end2 ) 0
                ? & here at_end { = ends + ends 1 } {}
                ? & here ! at_end {
                    ? < ( nurl_str_find l2 through ) 0 { ^ -1 } {}
                    : String to ( string_clone ( vec_at [String] rg 0 ) )
                    : ~ b seen F
                    : ~ i e 0
                    ~ < e ( vec_len [String] todo ) {
                        ? ( eq_string ( string_data ( vec_at [String] todo e ) ) ( string_data to ) ) { = seen T } {}
                        = e + e 1
                    }
                    ? ! seen { ( vec_push [String] todo to ) } {}
                } {}
                = j + j 1
            }
            = k + k 1
        }
        = q + q 1
    }
    ^ ends
}

// (AGORA-1637) Does a line of the function hold `t`?
@ __tv_has_line TvPtrInfo pi s t → b {
    : i nl ( vec_len [String] . pi all_lines )
    : ~ i k 0
    ~ < k nl { ? >= ( nurl_str_find ( string_data ( vec_at [String] . pi all_lines k ) ) t ) 0 { ^ T } {} = k + k 1 }
    ^ F
}

// (AGORA-1637, AGORA-1840) A call through a value (`call i64 %r19(…)`, no
// function named), line `li` of `lines`: each owned value it is handed is marked
// so in `abs` (`hv`). An argument the walk follows is its own value, there or
// released. One it does not (raw text) is what the slot it was loaded out of
// still holds, where the block loads it and gives the slot nothing after that.
// No summary says what such a callee does with them. Each slot is `noted` with
// `pos`, how many of the block's ops come before the call.
@ __tv_hand_to_value inout TvAbs abs ( HashMap String i ) reg_slot ( Vec String ) slot_names ( Vec String ) lines i li i pos ( Vec i ) noted → v {
    : s l ( string_data ( vec_at [String] lines li ) )
    ? | < ( nurl_str_find l `call ` ) 0 >= ( nurl_str_find l ` @` ) 0 { ^ } {}
    : ( Vec String ) args ( vec_new [String] )
    ( __tv_value_regs l args )
    : ~ i k 0
    ~ < k ( vec_len [String] args ) {
        : s r ( string_data ( vec_at [String] args k ) )
        : ~ i sl ( ll_map_get reg_slot r )
        ? < sl 0 { = sl ( __tv_loaded_from slot_names lines li r ) } {}
        ? & >= sl 0 < sl ( vec_len [i] . abs sk ) {
            ( tv_abs_hand abs sl )
            ( vec_push [i] noted pos )
            ( vec_push [i] noted sl )
        } {}
        = k + k 1
    }
}

// The marks of the calls noted (`__tv_hand_to_value`) with `pos` ops before them.
@ __tv_hand_noted inout TvAbs abs ( Vec i ) noted i pos → v {
    : ~ i k 0
    ~ < + k 1 ( vec_len [i] noted ) {
        ? & == ( vec_at [i] noted k ) pos < ( vec_at [i] noted + k 1 ) ( vec_len [i] . abs sk ) { ( tv_abs_hand abs ( vec_at [i] noted + k 1 ) ) } {}
        = k + k 2
    }
}

// The slot that register `r` was loaded out of above line `li` of its block, if
// nothing was stored there since; -1 where that is not so.
@ __tv_loaded_from ( Vec String ) slot_names ( Vec String ) lines i li s r → i {
    : String def ( __tv_cn_cat3 `  ` r ` = ` )
    : ~ i k - li 1
    ~ >= k 0 {
        : s l ( string_data ( vec_at [String] lines k ) )
        ? != 0 ( nurl_str_starts l ( string_data def ) ) {
            // (raw text, whole: of nothing else would the call hold the slot's value)
            ? < ( nurl_str_find l ` = load i8*, ` ) 0 { ^ -1 } {}
            : String p ( ll_last_word l )
            : ~ i q + k 1
            ~ < q li {
                : s m ( string_data ( vec_at [String] lines q ) )
                ? & != 0 ( nurl_str_starts m `  store ` ) ( eq_string ( string_data ( ll_last_word m ) ) ( string_data p ) ) { ^ -1 } {}
                = q + q 1
            }
            ^ ( __tv_slot_named slot_names ( string_data p ) )
        } {}
        = k - k 1
    }
    ^ -1
}

@ __tv_slot_named ( Vec String ) slot_names s r → i {
    : ~ i k 0
    ~ < k ( vec_len [String] slot_names ) {
        ? ( eq_string ( string_data ( vec_at [String] slot_names k ) ) r ) { ^ k } {}
        = k + k 1
    }
    ^ -1
}

// Does a register's name end just before byte `a` of `t`?
@ __tv_after_reg ( Slice u ) t i a → b {
    : ~ i k - a 1
    ~ & > k 0 ( __tv_name_byte ( slice_byte t k ) ) { = k - k 1 }
    ^ & & >= k 0 < k - a 1 == ( slice_byte t k ) 37
}

@ __tv_name_byte i c → b { ^ | | | & >= c 48 <= c 57 & >= c 65 <= c 90 & >= c 97 <= c 122 | == c 95 == c 46 }

// (AGORA-1884) The registers a call through a value is handed, onto `out`:
// the last word of each argument. The others are its type's, and LLVM lets a
// type and a register share a name (`%r5 %r5`). A line whose arguments are not
// read so: every register it names.
@ __tv_value_regs s l ( Vec String ) out → v {
    : ( Slice u ) t ( slice_of_str l )
    : i n ( slice_len [u] t )
    : ~ i a ( nurl_str_find l `call ` )
    ? >= a 0 { ~ & < a n ! & == ( slice_byte t a ) 40 ( __tv_after_reg t a ) { = a + a 1 } } {}
    : i z ? & >= a 0 < a n ( ll_balanced t a ) -1
    ? < z 0 { ( ll_find_regs l out ) ^ } {}
    : ( Vec String ) ps ( ll_split_top t + a 1 - z 1 )
    : ~ i k 0
    ~ < k ( vec_len [String] ps ) {
        : String r ( ll_arg_value ( string_data ( vec_at [String] ps k ) ) )
        ? > ( string_len r ) 0 { ( vec_push [String] out r ) } {}
        = k + k 1
    }
}

// (AGORA-1840) Is every value `abs` still owns one that a call through a value
// was handed? Another live value is a leak.
@ __tv_only_value_args TvAbs abs → b {
    ? > ( vec_len [i] . abs jr ) 0 { ^ F } {}
    : i n ( vec_len [i] . abs sk )
    : ~ i k 0
    ~ < k n {
        : i g ( tv_ss_grp abs k )
        ? & >= g 0 ! ( vec_at [b] . abs hv k ) {
            : ~ b in F
            : ~ i q 0
            ~ < q n { ? & == ( tv_ss_grp abs q ) g ( vec_at [b] . abs hv q ) { = in T } {} = q + q 1 }
            ? ! in { ^ F } {}
        } {}
        = k + k 1
    }
    ^ T
}

// (AGORA-1840) `__tv_soft_last` for a flag cleared on a slot that owned its
// value: where that value was handed to a call through a value the walk has no
// answer (`lax_val`), which is no finding, and hides none.
@ __tv_soft_off inout TvAbs abs ( Vec TvOp ) ops inout String lax_mis inout String lax_val → v {
    : i n ( vec_len [TvOp] ops )
    : i s ? > n 0 . ( vec_at [TvOp] ops - n 1 ) a -1
    ? & & >= s 0 < s ( vec_len [b] . abs hv ) ( vec_at [b] . abs hv s ) {
        ( __tv_soft_last abs ops lax_val `a value given away in a call through a value, which no summary names` )
        ^
    } {}
    ( __tv_soft_last abs ops lax_mis `flag cleared while slot owned its value, handed nowhere` )
}

// (AGORA-1874) Is a value the walk holds as owned handed to a callee that
// releases it, though its summary lends it (`tv_takes_param`)? Whose it is after
// the call, nothing says. `sinks`: the arguments the summary says it takes.
@ __tv_args_taken TvCtx ctx LlMod m TvAbs abs ( HashMap String i ) reg_slot LlCall pc ( Vec String ) sinks → b {
    ? | ! . pc has_args < ( string_len . pc callee ) 2 { ^ F } {}
    : String nm ( string_substr . pc callee 1 - ( string_len . pc callee ) 1 )
    : ~ i k 0
    ~ < k ( vec_len [String] . pc arg_regs ) {
        : s r ( string_data ( vec_at [String] . pc arg_regs k ) )
        : i vs ( ll_map_get reg_slot r )
        ? & & >= vs 0 >= ( tv_ss_grp abs vs ) 0 ! ( tv_vec_has_s sinks r ) {
            ? ( tv_takes_param ctx m ( string_data nm ) k ) { ^ T } {}
        } {}
        = k + k 1
    }
    ^ F
}

// Is register `r` a raw text loaded from a slot that only borrows (`borrowed`)?
@ __tv_raw_lent TvPtrInfo pi ( HashMap String i ) borrowed s r → b {
    : i di ( ll_map_get . pi def_idx r )
    ? < di 0 { ^ F } {}
    : LlLoad l ( ll_parse_load ( string_data ( __tv_as_line ( vec_at [String] . pi def_rhs di ) ) ) )
    ^ & & == . l status 1 ( nc_is . l ty `i8*` ) ( ll_map_has borrowed ( string_data . l ptr ) )
}

@ __tv_raw_param LlFn f s reg → b {
    : i n ( vec_len [String] . f params )
    : ~ i k 0
    ~ & < k n < k ( vec_len [String] . f ptypes ) {
        ? ( eq_string ( string_data ( vec_at [String] . f params k ) ) reg ) { ^ ( eq_string ( string_data ( vec_at [String] . f ptypes k ) ) `i8*` ) } {}
        = k + k 1
    }
    ^ F
}

// (AGORA-1608) The type a call's right-hand side `rhs` names, between
// `call` and the callee; "" where it is none.
@ __tv_call_ty s rhs → String {
    : String ty ( string_new )
    : i c0 ( nurl_str_find rhs `call ` )
    : i c1 ( nurl_str_find rhs ` @` )
    ? & >= c0 0 > c1 + c0 5 { ( string_push_window ty ( slice_of_str rhs ) + c0 5 - c1 + c0 5 ) } {}
    ^ ty
}

// (AGORA-1608) Is `rhs` a call whose summary says the result is the
// caller's on every call, tied to no parameter (`ret_fresh` 2)?
@ __tv_ret_strict TvCtx ctx s rhs → b {
    : i a ( nurl_str_find rhs ` @` )
    : i b ( nurl_str_find rhs `(` )
    ? | < a 0 < b + a 3 { ^ F } {}
    : String cn ( ll_cut ( slice_of_str rhs ) + a 2 - b + a 2 )
    ^ == ( ll_map_get . ctx ret_fresh ( string_data cn ) ) 2
}

// (AGORA-1608) Is `reg` (through its copies) the result of a call nurlc
// marks a borrow on every call (`ret_fresh` 3)? Not the caller's to release
// or to hand to a `sink`.
@ __tv_is_borrowed TvCtx ctx TvPtrInfo pi ( HashMap String i ) tmp_alias ( Vec String ) tmp_src s reg → b {
    : String root ( __tv_tmp_root tmp_alias tmp_src reg )
    : i di ( ll_map_get . pi def_idx ( string_data root ) )
    ? < di 0 { ^ F } {}
    : LlCall dc ( ll_parse_call ( string_data ( vec_at [String] . pi def_rhs di ) ) )
    ? | ! . dc has_callee ! ( string_starts_with . dc callee `@` ) { ^ F } {}
    : String cn ( string_substr . dc callee 1 - ( string_len . dc callee ) 1 )
    ^ == ( ll_map_get . ctx ret_fresh ( string_data cn ) ) 3
}

// (AGORA-1608) Does line `ls` use every register it reads in a way the walk
// follows for a value taken up at its call (__tv_eager_cands)?
@ __tv_eager_use TvCtx ctx LlMod m TvPtrInfo pi s ls → b {
    // (`extractvalue { T*, i64 } %r, 1`: a slice's length)
    : i ev ( nurl_str_find ls ` = extractvalue { ` )
    ? >= ev 0 {
        : i se ( nurl_str_find ls `*, i64 } %` )
        : i cm ( nurl_str_find ls `, ` )
        ? & & > se ev == cm + se 1 != 0 ( nurl_str_ends ls `, 1` ) { ^ T } {}
    } {}
    // (a field read out that nothing reads, or only an element's address is
    // made of: a slice's pointer, `getelementptr T, T* %p, i64 %k`)
    ? >= ( nurl_str_find ls ` = extractvalue ` ) 0 { ^ ( __tv_only_indexed pi ls ) } {}
    : LlPair pd ( ll_dropifv ls )
    ? == . pd status 1 { ^ | ( nc_is . pd a `true` ) ( nc_is . pd a `1` ) } {}
    : LlCall pc ( ll_parse_call ls )
    ? | | ! . pc is_call ! . pc has_callee | ! . pc has_args ! ( string_starts_with . pc callee `@` ) { ^ F } {}
    : String cn ( string_substr . pc callee 1 - ( string_len . pc callee ) 1 )
    : i csi ( ll_map_get . ctx sink_of ( string_data cn ) )
    // (one that hands back a value which owns, and which its summary does not
    // call its caller's on every call, may hand back the argument, lent, as
    // it is or in a struct: another name of it, whose uses are not read here)
    ? & ( __tv_call_ret_aggr ls ) != ( ll_map_get . ctx ret_fresh ( string_data cn ) ) 2 {
        : String rt ( __tv_call_ty ls )
        ? | ( tv_owns ctx m ( string_data rt ) ) ( string_ends_with rt `*, i64 }` ) { ^ F } {}
    } {}
    ^ & >= csi 0 == ( vec_len [String] . pc arg_regs ) ( vec_at [i] . ctx sink_arity csi )
}

// (AGORA-1206) Is `reg` the result of a call whose summary says it hands
// back a raw text the caller owns (`ret_owned=str`, ctx.raw_fresh)?
// The words of an instruction line, split at spaces, commas, parentheses
// and brackets, so an operand is a word of its own however it is written
// (`ptr %a,ptr %b`, `(ptr %a)`, `[ %a, %bb ]`).
@ __tv_operands s ls → ( Vec String ) {
    : ( Slice u ) t ( slice_of_str ls )
    : i n ( slice_len [u] t )
    : ~ ( Vec String ) out ( vec_new [String] )
    : ~ i a 0
    : ~ i k 0
    ~ <= k n {
        : b sep | == k n ( __tv_is_sep ( slice_byte t k ) )
        ? sep {
            ? > k a {
                : String w ( ll_cut t a - k a )
                ( vec_push [String] out w )
            } {}
            = a + k 1
        } {}
        = k + k 1
    }
    ^ out
}

@ __tv_is_sep i c → b {
    ^ | | | == c 32 == c 44 | == c 9 == c 40 | | == c 41 == c 91 == c 93
}

// The local alloca a pointer register is derived from, through
// `getelementptr` and `bitcast`, or "" when it is not one the function's
// own (a parameter, a global, a load, a `select`...): AGORA-1206.
@ __tv_mem_root TvPtrInfo pi s reg → String {
    : ~ String cur ( string_from reg )
    : ~ i steps 0
    ~ < steps 64 {
        : i di ( ll_map_get . pi def_idx ( string_data cur ) )
        ? < di 0 { ^ ( string_new ) } {}
        : s rhs ( string_data ( vec_at [String] . pi def_rhs di ) )
        ? >= ( nurl_str_find rhs `alloca ` ) 0 { ^ cur } {}
        ? & < ( nurl_str_find rhs `getelementptr` ) 0 < ( nurl_str_find rhs `bitcast ` ) 0 { ^ ( string_new ) } {}
        : ( Vec String ) ow ( __tv_operands rhs )
        : ~ String nb ( string_new )
        : ~ i k 1
        ~ & < k ( vec_len [String] ow ) == 0 ( string_len nb ) {
            : String pw ( vec_at [String] ow - k 1 )
            : String w ( vec_at [String] ow k )
            ? & ( string_starts_with w `%` ) | != 0 ( nurl_str_eq ( string_data pw ) `ptr` ) == 42 ( nurl_str_get ( string_data pw ) - ( string_len pw ) 1 ) {
                = nb ( string_clone w )
            } {}
            = k + k 1
        }
        ? == 0 ( string_len nb ) { ^ ( string_new ) } {}
        = cur nb
        = steps + steps 1
    }
    ^ ( string_new )
}

// Is the line exactly nurlc's registration of its panic frame with the
// journal, or that frame's forget - by the parsed callee and its every
// argument, not by text anywhere in the line (AGORA-1206)?
// (AGORA-1206) a `select i1` by its opcode after `=`, whatever the spacing:
// where its operands start, or -1 when the line is not one
@ __tv_select_i1_ops s ls → i {
    : ( Slice u ) t ( slice_of_str ls )
    : i n ( slice_len [u] t )
    : i rp ( ll_rhs_pos t )
    ? | < rp 0 ! ( ll_at t rp `select` ) { ^ -1 } {}
    : i p ( ll_skip_ws t + rp 6 n )
    ? | == p + rp 6 ! ( ll_at t p `i1` ) { ^ -1 } {}
    : i q ( ll_skip_ws t + p 2 n )
    ? == q + p 2 { ^ -1 } {}
    ^ q
}

// (AGORA-1206) an `icmp` by its opcode after `=`, whatever the spacing
@ __tv_is_icmp s ls → b {
    : ( Slice u ) t ( slice_of_str ls )
    : i rp ( ll_rhs_pos t )
    ? | < rp 0 ! ( ll_at t rp `icmp` ) { ^ F } {}
    : i n ( slice_len [u] t )
    ^ > ( ll_skip_ws t + rp 4 n ) + rp 4
}

// (AGORA-1206) a load by its parsed form, whatever the spacing around `=`
@ __tv_is_load s ls → b {
    ? < ( nurl_str_find ls `load` ) 0 { ^ F } {}
    : LlLoad l ( ll_parse_load ls )
    ^ != . l status 0
}

// (AGORA-1206) a call whose parsed callee is `@__nurl_rawstr_release`: the
// name elsewhere in the line (an operand bundle) does not make it one
// (AGORA-1973) Is the helper on line `l` (`@__dropif_T`, or a journal entry's
// `@__jdrop_T`) one for the type slot `sl` is made with? A helper the module does not
// define, or that loads nothing, says nothing.
@ __tv_helper_fits LlMod m TvCtx ctx TvPtrInfo pi s l s sl → b {
    : i di ( ll_map_get . pi def_idx sl )
    ? < di 0 { ^ T } {}
    : s rhs ( string_data ( vec_at [String] . pi def_rhs di ) )
    ? ! ( ll_at ( slice_of_str rhs ) 0 `alloca ` ) { ^ T } {}
    : ~ i at ( nurl_str_find l `@__dropif_` )
    ? < at 0 { = at ( nurl_str_find l `@__jdrop_` ) } {}
    ? < at 0 { = at ( nurl_str_find l `@__jglue_` ) } {}
    ? < at 0 { ^ T } {}
    : ( Slice u ) t ( slice_of_str l )
    : i n ( slice_len [u] t )
    : ~ i z + at 1
    ~ & < z n && != ( slice_byte t z ) 40 && != ( slice_byte t z ) 41 != ( slice_byte t z ) 44 { = z + z 1 }
    : i fi ( ll_map_get . ctx fn_ix ( string_data ( ll_cut t + at 1 - - z at 1 ) ) )
    ? < fi 0 { ^ T } {}
    : String has ( tg_helper_type m ( vec_at [LlFn] . m fns fi ) )
    ? == 0 ( string_len has ) { ^ T } {}
    : ~ i e 0
    ^ ?? ( ll_take_type ( slice_of_str rhs ) 7 e ) { T ty → ( string_eq ( tg_layout m ty ) has ) F → T }
}

@ __tv_is_raw_rel s ls → b {
    ? < ( nurl_str_find ls `@__nurl_rawstr_release(` ) 0 { ^ F } {}
    : LlCall c ( ll_parse_call ls )
    ^ & . c has_callee ( nc_is . c callee `@__nurl_rawstr_release` )
}

@ __tv_is_jframe_reg s ls → b {
    : LlCall c ( ll_parse_call ls )
    ? | ! . c has_callee ! . c has_args { ^ F } {}
    : i na ( vec_len [String] . c raw_args )
    ? & & ( nc_is . c callee `@nurl_journal_push_drop2` ) == na 3 & & ( nc_is ( vec_at [String] . c raw_args 0 ) `ptr %__jf` ) ( nc_is ( vec_at [String] . c raw_args 1 ) `ptr null` ) ( nc_is ( vec_at [String] . c raw_args 2 ) `ptr @nurl_jframe_drop` ) { ^ T } {}
    ? & & ( nc_is . c callee `@nurl_journal_forget_slot` ) == na 1 ( nc_is ( vec_at [String] . c raw_args 0 ) `ptr %__jf` ) { ^ T } {}
    ^ F
}

// Does an instruction's text name nurlc's panic frame or a pointer into it?
@ __tv_rhs_names_jf ( HashMap String i ) jf_regs s txt → b {
    : ( Vec String ) ow ( __tv_operands txt )
    : ~ i k 0
    ~ < k ( vec_len [String] ow ) {
        ? ( ll_map_has jf_regs ( string_data ( vec_at [String] ow k ) ) ) { ^ T } {}
        = k + k 1
    }
    ^ F
}

// Does an instruction's text name a raw slot or a pointer derived from one?
@ __tv_rhs_names_raw_slot ( HashMap String i ) raw_slots ( HashMap String i ) raw_alias s txt → b {
    : ( Vec String ) ow ( __tv_operands txt )
    : ~ i k 0
    ~ < k ( vec_len [String] ow ) {
        : s w ( string_data ( vec_at [String] ow k ) )
        ? | ( ll_map_has raw_slots w ) ( ll_map_has raw_alias w ) { ^ T } {}
        = k + k 1
    }
    ^ F
}

// Does the instruction line define a register (`%x = ...`), whatever its
// indentation?
@ __tv_defines_reg s ls → b {
    ^ >= ( ll_rhs_pos ( slice_of_str ls ) ) 0
}

// (AGORA-1218) append line index `val` to the adjacency list for `key`
@ __tv_uadd ( HashMap String i ) uidx ( Vec ( Vec i ) ) ulist s key i val → v {
    : i idx ( ll_map_get uidx key )
    ? >= idx 0 {
        ( vec_push [i] ( vec_at [( Vec i )] ulist idx ) val )
    } {
        : ( Vec i ) nl ( vec_new [i] )
        ( vec_push [i] nl val )
        ( ll_map_set uidx key ( vec_len [( Vec i )] ulist ) )
        ( vec_push [( Vec i )] ulist nl )
    }
}

// (AGORA-1250 review) The module's `__nurl_sinkstr` is nurlc's own: its
// parameters and body exactly what nurlc defines (copy `v` with
// `nurl_strdup` when the flag is set and `v` is not the owner), and
// `nurl_strdup` nurlc's too (__tv_strdup_own). A module that defines either
// otherwise gets no fresh text from it.
@ __tv_sinkstr_text LlFn f → String {
    : String o ( string_new )
    : i np ( vec_len [String] . f params )
    : ~ i k 0
    ~ < k np {
        ( string_push_str o ( string_data ( vec_at [String] . f params k ) ) )
        ( string_push_char o 32 )
        ( string_push_str o ( string_data ( vec_at [String] . f ptypes k ) ) )
        ( string_push_char o 10 )
        = k + k 1
    }
    : i nb ( vec_len [LlBlock] . f blocks )
    = k 0
    ~ < k nb {
        : LlBlock b ( vec_at [LlBlock] . f blocks k )
        ( string_push_str o ( string_data . b label ) )
        ( string_push_str o `:\n` )
        : i nl ( vec_len [String] . b lines )
        : ~ i u 0
        ~ < u nl {
            ( string_push_str o ( string_data ( vec_at [String] . b lines u ) ) )
            ( string_push_char o 10 )
            = u + u 1
        }
        = k + k 1
    }
    ^ o
}

// The registers that hold, before line `k` of a block, the value the pointer
// `place` had there: each a load of a local's slot whose last store before it in
// the block is of a load of `place`, with nothing between that writes to `place`
// or hands its address, or the slot's, anywhere. Every load is of one type, the
// last load's of `place` (__tv_load_ty): one of another type reads another value.
@ __tv_out_of_place ( Vec String ) lines i k s place → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    // `val` is the last load of `place` (`` for none that still stands), `at` the
    // slots that hold it
    : ~ String val ( string_new )
    : ~ String vty ( string_new )
    : ~ ( HashMap String i ) at ( map_new [String i] )
    : ~ i j 0
    ~ < j k {
        : s ln ( string_data ( vec_at [String] lines j ) )
        : i kd ( __tv_line_kind ln )
        ? == kd 1 {
            : LlLoad pl ( ll_parse_load ln )
            ? == . pl status 1 {
                : String ty ( string_trim . pl ty )
                ? ( nc_is . pl ptr place ) {
                    ? ! ( string_eq ty vty ) {
                        = at ( map_new [String i] )
                        ( vec_clear [String] out )
                        = vty ( string_clone ty )
                    } {}
                    = val ( string_clone . pl reg )
                } {
                    ? && ( ll_map_has at ( string_data . pl ptr ) ) ( string_eq ty vty ) { ( vec_push [String] out ( string_clone . pl reg ) ) } {}
                }
            } {}
        } {
            ? == kd 2 {
                : LlStore st ( ll_parse_store ln )
                ? || != . st status 1 ( nc_is . st ptr place ) { = val ( string_new ) = at ( map_new [String i] ) ( vec_clear [String] out ) } {
                    ? && > ( string_len val ) 0 ( string_eq . st val val ) { ( ll_map_set at ( string_data . st ptr ) 1 ) } { ( ll_map_del at ( string_data . st ptr ) ) }
                }
            } {
                // (a call, or an address taken: of the place, or of a slot)
                ? ( __tv_cn_has ln place ) { = val ( string_new ) = at ( map_new [String i] ) ( vec_clear [String] out ) } {
                    : ( Vec String ) ks ( map_keys [String i] at )
                    : ~ i q 0
                    ~ < q ( vec_len [String] ks ) {
                        ? ( __tv_cn_has ln ( string_data ( vec_at [String] ks q ) ) ) { ( ll_map_del at ( string_data ( vec_at [String] ks q ) ) ) } {}
                        = q + q 1
                    }
                }
            }
        }
        = j + j 1
    }
    ^ out
}

// Are `a` and `b` one type, by a name of it or by its text?
@ __tv_same_ty LlMod m s a s b → b {
    : String x ( __tv_ty_text m a )
    ^ && > ( string_len x ) 0 ( string_eq x ( __tv_ty_text m b ) )
}

// What the named type `ty` stands for; another type as it is written.
@ __tv_ty_text LlMod m s ty → String {
    : i ti ( ll_map_get . m type_idx ty )
    ^ ( string_trim ? < ti 0 ( string_from ty ) ( vec_at [String] . m type_body ti ) )
}

// The type that the last load of `place` before line `k` reads (`` for none).
@ __tv_load_ty ( Vec String ) lines i k s place → String {
    : ~ i j - k 1
    ~ >= j 0 {
        : s ln ( string_data ( vec_at [String] lines j ) )
        ? == ( __tv_line_kind ln ) 1 {
            : LlLoad pl ( ll_parse_load ln )
            ? && == . pl status 1 ( nc_is . pl ptr place ) { ^ ( string_trim . pl ty ) } {}
        } {}
        = j - j 1
    }
    ^ ( string_new )
}

// Is the pointer `place` of `f` named only as itself: what a load reads, what a
// store writes through, an argument of a call? (`getelementptr i8, ptr %p, i64 0`
// is a second name of it, and a write through that one is not seen as one of it.)
@ __tv_place_plain LlFn f s place → b {
    : i nb ( vec_len [LlBlock] . f blocks )
    : ~ i b 0
    ~ < b nb {
        : LlBlock blk ( vec_at [LlBlock] . f blocks b )
        : i nl ( vec_len [String] . blk lines )
        : ~ i k 0
        ~ < k nl {
            : s ln ( string_data ( vec_at [String] . blk lines k ) )
            ? ( __tv_cn_has ln place ) {
                : i kd ( __tv_line_kind ln )
                ? == kd 2 {
                    : LlStore st ( ll_parse_store ln )
                    ? || != . st status 1 ( nc_is . st val place ) { ^ F } {}
                } { ? && != kd 1 != kd 3 { ^ F } {} }
            } {}
            = k + k 1
        }
        = b + b 1
    }
    ^ T
}

// Does the block set up the flag of a slot that holds what was loaded from
// `place`, anywhere in it? `flags`: each slot's flag, by the slot's number.
@ __tv_place_flagged ( Vec String ) lines s place ( Vec String ) slots ( Vec String ) flags → b {
    : ~ ( HashMap String i ) val ( map_new [String i] )
    : ~ ( HashMap String i ) hold ( map_new [String i] )
    : i nl ( vec_len [String] lines )
    : ~ i k 0
    ~ < k nl {
        : s ln ( string_data ( vec_at [String] lines k ) )
        : i kd ( __tv_line_kind ln )
        ? == kd 1 {
            : LlLoad pl ( ll_parse_load ln )
            ? && == . pl status 1 || ( nc_is . pl ptr place ) ( ll_map_has hold ( string_data . pl ptr ) ) { ( ll_map_set val ( string_data . pl reg ) 1 ) } {}
        } {
            ? == kd 2 {
                : LlFlagStore fs ( ll_store_flag ln )
                ? && == . fs kind 1 . fs val_bool {
                    : ~ i q 0
                    ~ < q ( vec_len [String] flags ) {
                        ? && ( nc_is . fs ptr ( string_data ( vec_at [String] flags q ) ) ) ( ll_map_has hold ( string_data ( vec_at [String] slots q ) ) ) { ^ T } {}
                        = q + q 1
                    }
                } {
                    : LlStore st ( ll_parse_store ln )
                    ? == . st status 1 {
                        ? ( ll_map_has val ( string_data . st val ) ) { ( ll_map_set hold ( string_data . st ptr ) 1 ) } { ( ll_map_del hold ( string_data . st ptr ) ) }
                    } {}
                }
            } {}
        }
        = k + k 1
    }
    ^ F
}

// The caller's place, one of `params`, that slot `slot` holds a value loaded from
// before line `k` of the block, and that nothing in the block empties or writes
// (`` for none): a flag set up says the slot owns what the caller still does.
@ __tv_left_in_place ( Vec String ) lines i k s slot ( HashMap String i ) params → String {
    : ~ String reg ( string_new )
    : ~ i j - k 1
    ~ & >= j 0 == ( string_len reg ) 0 {
        : s ln ( string_data ( vec_at [String] lines j ) )
        ? == ( __tv_line_kind ln ) 2 {
            : LlStore st ( ll_parse_store ln )
            ? && == . st status 1 ( nc_is . st ptr slot ) { = reg ( string_clone . st val ) } {}
        } {}
        = j - j 1
    }
    ? == ( string_len reg ) 0 { ^ ( string_new ) } {}
    ~ >= j 0 {
        : s ln ( string_data ( vec_at [String] lines j ) )
        ? == ( __tv_line_kind ln ) 1 {
            : LlLoad pl ( ll_parse_load ln )
            ? && == . pl status 1 ( string_eq . pl reg reg ) {
                ? ! ( ll_map_has params ( string_data . pl ptr ) ) { ^ ( string_new ) } {}
                : s pn ( string_data . pl ptr )
                : ~ i q + j 1
                ~ < q ( vec_len [String] lines ) {
                    : s l2 ( string_data ( vec_at [String] lines q ) )
                    : i k2 ( __tv_line_kind l2 )
                    // (a store through it, or a call given it. Its address in a
                    // comparison, or taken, empties nothing.)
                    : LlStore s2 ( ll_parse_store l2 )
                    ? || && == k2 3 ( __tv_cn_has l2 pn ) && && == k2 2 == . s2 status 1 ( nc_is . s2 ptr pn ) { ^ ( string_new ) } {}
                    = q + q 1
                }
                ^ ( string_from pn )
            } {}
        } {}
        = j - j 1
    }
    ^ ( string_new )
}

// Is the `__nurl_zero_if.<n>` that line `ls` calls nurlc's own: a zero value
// stored through `p` where `c` is true, and nothing else? (The whole of a value of
// type `ty`: `store {} zeroinitializer` empties nothing.)
@ __tv_zeroif_canonical LlMod m s ls s ty → b {
    : LlCall c ( ll_parse_call ls )
    : i nf ( vec_len [LlFn] . m fns )
    : ~ i k 0
    ~ < k nf {
        : LlFn f ( vec_at [LlFn] . m fns k )
        ? || ( string_eq . f name . c callee ) ( nc_is . c callee ( nurl_str_cat `@` ( string_data . f name ) ) ) {
            : String t ( __tv_sinkstr_text f )
            : s head `%c i1\n%p ptr\nentry:\n  br i1 %c, label %z, label %x\nz:\n  store `
            : s tail ` zeroinitializer, ptr %p\n  br label %x\nx:\n  ret void\n`
            : i at ( nurl_str_find ( string_data t ) tail )
            : i hn ( nurl_str_len head )
            ^ && && ( string_starts_with t head ) > at hn && == + at ( nurl_str_len tail ) ( string_len t ) ( __tv_same_ty m ( string_data ( string_substr t hn - at hn ) ) ty )
        } {}
        = k + k 1
    }
    ^ F
}

@ __tv_sinkstr_canonical LlMod m → b {
    ^ && ( __tv_strdup_own m ) ( __tv_defined_as m `__nurl_sinkstr` `%f ptr\n%o i8*\n%v i8*\nentry:\n  %c = load i1, ptr %f\n  br i1 %c, label %t, label %x\nt:\n  %e = icmp eq i8* %v, %o\n  br i1 %e, label %x, label %d\nd:\n  %n = call i8* @nurl_strdup(i8* %v)\n  br label %x\nx:\n  %r = phi i8* [ %v, %entry ], [ %v, %t ], [ %n, %d ]\n  ret i8* %r\n` )
}

// Does the module define `name` with exactly the parameters and body `text`
// (__tv_sinkstr_text's)?
@ __tv_defined_as LlMod m s name s text → b {
    : i nf ( vec_len [LlFn] . m fns )
    : ~ i k 0
    ~ < k nf {
        : LlFn f ( vec_at [LlFn] . m fns k )
        ? | ( nc_is . f name name ) ( nc_is . f name ( nurl_str_cat `@` name ) ) {
            : String t ( __tv_sinkstr_text f )
            ^ != 0 ( nurl_str_eq ( string_data t ) text )
        } {}
        = k + k 1
    }
    ^ F
}

@ __tv_runtime_has LlMod m s name → b { ^ && ( ll_map_has . m decl_fns name ) ! ( ll_map_has . m def_fns name ) }

// Does the module define a function of the runtime's that this reading knows by its name (what
// makes a copy or a block, what releases one, the panic journal)? nurlc writes no such module,
// and nothing here holds of one.
@ __tv_own_runtime LlMod m → b {
    : ( HashMap String i ) d . m def_fns
    ? || || ( ll_map_has d `nurl_malloc` ) ( ll_map_has d `nurl_alloc` ) ( ll_map_has d `nurl_vec_clone` ) { ^ T } {}
    ? || || ( ll_map_has d `nurl_vec_clone_held` ) ( ll_map_has d `nurl_closure_clone` ) ( ll_map_has d `nurl_closure_adopt` ) { ^ T } {}
    ? || || ( ll_map_has d `nurl_closure_drop_nonnull` ) ( ll_map_has d `nurl_vec_drop` ) ( ll_map_has d `nurl_vec_drop_dtor` ) { ^ T } {}
    ? || || ( ll_map_has d `nurl_slice_drop_dtor` ) ( ll_map_has d `nurl_closure_slice_drop` ) ( ll_map_has d `nurl_journal_push` ) { ^ T } {}
    ? || || ( ll_map_has d `nurl_journal_push_drop2` ) ( ll_map_has d `nurl_journal_forget` ) ( ll_map_has d `nurl_journal_forget_slot` ) { ^ T } {}
    ? || || ( ll_map_has d `nurl_ret_owned_set` ) ( ll_map_has d `nurl_ret_owned_get` ) ( ll_map_has d `memcpy` ) { ^ T } {}
    ? || || ( ll_map_has d `nurl_free_nonnull` ) ( ll_map_has d `nurl_jdrop_cloenv` ) ( ll_map_has d `nurl_jframe_clo_drop` ) { ^ T } {}
    ? ( ll_map_has d `nurl_closure_adopt_in` ) { ^ T } {}
    ^ F
}

// Is `nurl_strdup` fresh text of the caller's own? It is where it is the
// runtime's, declared and not defined here, and where the module defines it
// exactly as nurlc does: null for null, the shared empty string for an empty
// text, which a release passes over, and else the copy the runtime makes
// (`nurl_strdup_nonempty` and `nurl_empty_blk`, declared and not defined here: a
// release would free an empty text of the module's own).
@ __tv_strdup_own LlMod m → b {
    ^ || ( __tv_runtime_has m `nurl_strdup` ) && && ( __tv_runtime_has m `nurl_strdup_nonempty` ) ( __tv_runtime_has m `nurl_empty_blk` ) ( __tv_defined_as m `nurl_strdup` `%s i8*\nentry:\n  %sd.n = icmp eq i8* %s, null\n  br i1 %sd.n, label %sd.done, label %sd.look\nsd.look:\n  %sd.c = load i8, i8* %s\n  %sd.e = icmp eq i8 %sd.c, 0\n  br i1 %sd.e, label %sd.done, label %sd.go\nsd.go:\n  %sd.p = call i8* @nurl_strdup_nonempty(i8* %s)\n  br label %sd.done\nsd.done:\n  %sd.r = phi i8* [ null, %entry ], [ getelementptr inbounds ([128 x i8], [128 x i8]* @nurl_empty_blk, i64 0, i64 64), %sd.look ], [ %sd.p, %sd.go ]\n  ret i8* %sd.r\n` )
}

// (AGORA-1250) Is register `reg` the result of nurlc's `__nurl_sinkstr`?
@ __tv_is_sinkstr TvPtrInfo pi s reg → b {
    : i di ( ll_map_get . pi def_idx reg )
    ? < di 0 { ^ F } {}
    : LlCall dc ( ll_parse_call ( string_data ( vec_at [String] . pi def_rhs di ) ) )
    ^ & . dc has_callee ( nc_is . dc callee `@__nurl_sinkstr` )
}

@ __tv_is_raw_fresh TvCtx ctx LlMod m TvPtrInfo pi ( HashMap String i ) cache s reg → b {
    : i cv ( ll_map_get cache reg )
    ? >= cv 0 { ^ == cv 1 } {}
    : i di ( ll_map_get . pi def_idx reg )
    ? < di 0 { ( ll_map_set cache reg 0 ) ^ F } {}
    : LlCall dc ( ll_parse_call ( string_data ( vec_at [String] . pi def_rhs di ) ) )
    ? | ! . dc has_callee ! ( string_starts_with . dc callee `@` ) { ( ll_map_set cache reg 0 ) ^ F } {}
    // (AGORA-1250) nurlc's copy for a raw-text `sink` parameter,
    // `__nurl_sinkstr(@flag, o, v)` with the flag a constant true (the callee
    // takes it) and no owner (`o` null): `nurl_strdup(v)`, fresh text of the
    // call's own. A false flag hands `v` itself on, and an owner may be `v`:
    // neither is fresh.
    ? & ( nc_is . dc callee `@__nurl_sinkstr` ) & . dc has_args == ( vec_len [String] . dc raw_args ) 3 {
        // (the module's helper must be nurlc's, `__tv_sinkstr_canonical`)
        : i sc ( ll_map_get cache `@__nurl_sinkstr` )
        : b canon ? >= sc 0 == sc 1 ( __tv_sinkstr_canonical m )
        ? < sc 0 { ( ll_map_set cache `@__nurl_sinkstr` ? canon 1 0 ) } {}
        ? ! canon { ( ll_map_set cache reg 0 ) ^ F } {}
        : String sf ( ll_last_word ( string_data ( vec_at [String] . dc raw_args 0 ) ) )
        : String so ( ll_last_word ( string_data ( vec_at [String] . dc raw_args 1 ) ) )
        : b fresh & & ( ll_map_has . m consts ( string_data sf ) ) == 1 ( ll_map_get . m consts ( string_data sf ) ) != 0 ( nurl_str_eq ( string_data so ) `null` )
        ( ll_map_set cache reg ? fresh 1 0 )
        ^ fresh
    } {}
    ? == 0 ( map_len [String i] . ctx raw_fresh ) { ( ll_map_set cache reg 0 ) ^ F } {}
    : String cn ( string_substr . dc callee 1 - ( string_len . dc callee ) 1 )
    : s cns ( string_data cn )
    : i rf ( ll_map_get . ctx raw_fresh cns )
    : ~ b res F
    ? == rf 1 { = res T } {
        ? == rf 2 {
            // (nurl_strdup may be the module's own, asked once: `@nurl_strdup`)
            ? != 0 ( nurl_str_eq cns `nurl_strdup` ) {
                : i sd ( ll_map_get cache `@nurl_strdup` )
                = res ? >= sd 0 == sd 1 ( __tv_strdup_own m )
                ? < sd 0 { ( ll_map_set cache `@nurl_strdup` ? res 1 0 ) } {}
            } { = res ( __tv_runtime_has m cns ) }
        } {}
    }
    ( ll_map_set cache reg ? res 1 0 )
    ^ res
}

// Every name of the temporary whose root is `root` reads the slot `vs`: the
// root's own, and each alias of it.
@ __tv_tmp_names TvMeta meta ( HashMap String i ) tmp_alias ( Vec String ) tmp_src s root i vs → v {
    ( ll_map_set . meta reg_slot root vs )
    : ( Vec String ) aks ( map_keys [String i] tmp_alias )
    : i nak ( vec_len [String] aks )
    : ~ i k 0
    ~ < k nak {
        : s ak ( string_data ( vec_at [String] aks k ) )
        ? ( nc_is ( __tv_tmp_root tmp_alias tmp_src ak ) root ) { ( ll_map_set . meta reg_slot ak vs ) } {}
        = k + k 1
    }
}

@ __tv_tmp_slot TvCtx ctx TvPtrInfo pi ( HashMap String i ) vslot_map inout i total_slots ( HashMap String i ) tmp_alias ( Vec String ) tmp_src ( HashMap String i ) tmp_roots inout TvAbs abs ( Vec TvOp ) ops TvMeta meta s reg → i {
    : String root ( __tv_tmp_root tmp_alias tmp_src reg )
    : i mark ( ll_map_get tmp_roots ( string_data root ) )
    // (moved into an aggregate, which carries it: no temporary of its own)
    ? == mark 2 { ^ -1 } {}
    // (a call's fresh result, or a literal of them: mark 3, or 1 once taken up)
    ? & ! ( __tv_is_fresh ctx pi tmp_alias tmp_src reg ) & != mark 3 != mark 1 { ^ -1 } {}
    : i vs ( __tv_get_vslot vslot_map total_slots ( string_data root ) abs )
    ( ll_map_set tmp_roots ( string_data root ) 1 )
    ? == ( vec_at [i] . abs sk vs ) SS_EMPTY {
        : TvOp nop @ TvOp { OP_NEW vs 0 }
        ? ! ( tv_step_abs abs nop ) { ^ -1 } {}
        ( vec_push [TvOp] ops nop )
    } {}
    ( ll_map_set . meta reg_slot reg vs )
    ( __tv_tmp_names meta tmp_alias tmp_src ( string_data root ) vs )
    ^ vs
}

// A bool operand's known value: 1, 0, or -1 when not known.
@ __tv_bool_of TvMeta meta s w → i {
    ? | != 0 ( nurl_str_eq w `true` ) != 0 ( nurl_str_eq w `1` ) { ^ 1 } {}
    ? | != 0 ( nurl_str_eq w `false` ) != 0 ( nurl_str_eq w `0` ) { ^ 0 } {}
    ^ ( ll_map_get . meta reg_bool w )
}

// A line's kind, read with no copy: 1 load, 2 store, 3 call, 4 insertvalue,
// 5 extractvalue, 6 ret / br / unreachable, 7 xor or icmp of i1, 0 other.
@ __tv_line_kind s ls → i {
    : ( Slice u ) t ( slice_of_str ls )
    : i n ( slice_len [u] t )
    : i rp ( ll_rhs_pos t )
    : i p ? >= rp 0 rp ( ll_skip_ws t 0 n )
    ? ( ll_at_tok t p `load` ) { ^ 1 } {}
    // (`call` as __ll_call_kw reads it: the word, then no letter, digit or `_`)
    : ~ i cp p
    ? ( ll_at t p `tail ` ) { = cp + p 5 } {
        ? ( ll_at t p `musttail ` ) { = cp + p 9 } {
            ? ( ll_at t p `notail ` ) { = cp + p 7 } {}
        }
    }
    ? ( ll_at t cp `call` ) {
        : i ca + cp 4
        ? | >= ca n ! | | ( ll_is_alpha ( slice_byte t ca ) ) ( ll_is_digit ( slice_byte t ca ) ) == ( slice_byte t ca ) 95 { ^ 3 } {}
    } {}
    ? ( ll_at t p `insertvalue ` ) { ^ 4 } {}
    ? ( ll_at t p `extractvalue ` ) { ^ 5 } {}
    ? | | ( ll_at t p `xor i1 ` ) ( ll_at t p `icmp eq i1 ` ) ( ll_at t p `icmp ne i1 ` ) { ^ 7 } {}
    ? < rp 0 {
        ? ( ll_at t p `store ` ) { ^ 2 } {}
        ? | | ( ll_at t p `ret` ) ( ll_at t p `br ` ) ( ll_at t p `unreachable` ) { ^ 6 } {}
    } {}
    ^ 0
}

// Is the line a `store` (no copy)?
// A flag load: a load of an `i1` through a register (ll_load_flag's answer,
// read off a load already parsed)
@ __tv_is_flag_load LlLoad pl → b {
    ^ & & == . pl status 1 ( nc_is . pl ty `i1` ) ( ll_is_reg ( string_data . pl ptr ) )
}

@ __tv_is_store s ls → b {
    : ( Slice u ) t ( slice_of_str ls )
    ^ ( ll_at t ( ll_skip_ws t 0 ( slice_len [u] t ) ) `store ` )
}

// ── Main per-function checker & `D.FnCFG` extractor ──────────────────

// A refusal that is a leak (a flag cleared with the value handed nowhere, an
// owner overwritten, a register gone dead while it owns) fails no step of a
// run: the block stays live to the return. So the walk records it and goes
// on, the abstract state forced past it, until the graph is read whole; the
// function is then a mismatch whose graph has a run that ends with the block
// still live (AGORA-1056). A walk that then stops as unsupported stays a
// mismatch, with no graph.
// (AGORA-1258) the walk registers slots with no drop flag: set by the walk itself where it
// meets one, which it names in `ctx.unflagged`
: ~ b g_tv_flagless F

// (AGORA-1258) The value of slot `si` moved there out of slots with no
// drop flag (registered in `fl`) that hold its group: each of them is
// cleared (`off`: another slot, `si`, holds the group).
@ __tv_fl_moved inout TvAbs abs ( Vec TvOp ) ops ( HashMap String i ) fl ( Vec String ) slot_names i n_alloca i si inout String lax_mis → v {
    ? == ( map_len [String i] fl ) 0 { ^ } {}
    : i g ( tv_ss_grp abs si )
    ? < g 0 { ^ } {}
    : ~ i j 0
    ~ < j n_alloca {
        ? & & != j si == ( tv_ss_grp abs j ) g ( ll_map_has fl ( string_data ( vec_at [String] slot_names j ) ) ) {
            : TvOp op @ TvOp { OP_OFF j 0 }
            ( vec_push [TvOp] ops op )
            ? ! ( tv_step_abs abs op ) {
                ( __tv_soft_last abs ops lax_mis `a slot with no drop flag cleared while it owned its value` )
            } {}
        } {}
        = j + j 1
    }
}

// (AGORA-1258) The register that holds the whole value register `r` is a member
// of, as a load out of a local slot made it; `` where there is none. A member is
// read out by `extractvalue`; (AGORA-1937) an enum's payload also by the address
// its number is (`inttoptr`), put back into the type it has (`insertvalue
// zeroinitializer`), or loaded from there where the payload is boxed.
@ __tv_member_agg s r ( HashMap String i ) def_idx ( Vec String ) def_rhs ( HashMap String i ) load_src_idx ( Vec String ) load_src_ptr ( HashMap String i ) local → String {
    : ~ String cur ( string_from r )
    : ~ i steps 0
    ~ < steps 12 {
        : i li ( ll_map_get load_src_idx ( string_data cur ) )
        : b whole & >= li 0 ( ll_map_has local ( string_data ( vec_at [String] load_src_ptr li ) ) )
        ? whole { ^ ? > steps 0 cur ( string_new ) } {}
        : i di ( ll_map_get def_idx ( string_data cur ) )
        ? < di 0 { ^ ( string_new ) } {}
        : s rhs ( string_data ( vec_at [String] def_rhs di ) )
        : String fw ( ll_first_word rhs )
        : b member | | ( nc_is fw `extractvalue` ) & ( nc_is fw `inttoptr` ) >= ( nurl_str_find rhs `inttoptr i64 ` ) 0 | & ( nc_is fw `insertvalue` ) >= ( nurl_str_find rhs ` zeroinitializer, ptr ` ) 0 ( nc_is fw `load` )
        ? ! member { ^ ( string_new ) } {}
        : ( Vec String ) regs ( vec_new [String] )
        ( ll_find_regs rhs regs )
        : i nr ( vec_len [String] regs )
        ? == nr 0 { ^ ( string_new ) } {}
        // (the operand: the last register but for `inttoptr`'s, whose type
        // follows it)
        : String next ( string_clone ( vec_at [String] regs ? ( nc_is fw `inttoptr` ) 0 - nr 1 ) )
        ? ( string_eq next cur ) { ^ ( string_new ) } {}
        = cur next
        = steps + steps 1
    }
    ^ ( string_new )
}

// (AGORA-1258) The slot of the graph (`slot_idx`: released under a drop
// flag or unconditionally) whose value register `r` is a member read out of
// (`__tv_member_agg`): that slot keeps the whole, and a slot given `r` holds a
// view of it. (AGORA-1937) -2: a slot of `borrowed`, which holds a view itself.
// -1 for any other register.
@ __tv_member_owner s r ( HashMap String i ) def_idx ( Vec String ) def_rhs ( HashMap String i ) load_src_idx ( Vec String ) load_src_ptr ( HashMap String i ) local ( HashMap String i ) slot_idx ( HashMap String i ) borrowed → i {
    : String agg ( __tv_member_agg r def_idx def_rhs load_src_idx load_src_ptr local )
    ? == 0 ( string_len agg ) { ^ -1 } {}
    : s sl ( string_data ( vec_at [String] load_src_ptr ( ll_map_get load_src_idx ( string_data agg ) ) ) )
    ? ( ll_map_has borrowed sl ) { ^ -2 } {}
    ^ ( ll_map_get slot_idx sl )
}

// Is `fname` a function of the program or the library, a closure's code included, and no
// helper nurlc emits?
@ __tv_of_program s fname → b {
    ^ | | != 0 ( nurl_str_starts fname `__nurl_fn.` ) != 0 ( nurl_str_starts fname `__closure_` ) != 0 ( nurl_str_eq fname `_nurl_main` )
}

// (AGORA-1943) Is this the call of a type's destructor or drop glue, on a value of
// the type: `@__nurl_fn.drop__T(%T v)`, `@__nurl_fn.drop_glue__T(%T v)`? Asked in
// function `fname` of the program or the library, a closure's code included: in a
// helper nurlc emits (`__dropif_T`, an environment's destructor), whose value comes
// from its caller by address, the walk has nothing to say of it. The glue of a type
// that owns nothing takes nothing in a function its value is lent to.
@ __tv_is_destructor TvCtx ctx LlMod m s fname LlCall pc → b {
    ? ! ( __tv_of_program fname ) { ^ F } {}
    ? | ! . pc has_args != 1 ( vec_len [String] . pc raw_args ) { ^ F } {}
    : i at ? ( string_starts_with . pc callee `@__nurl_fn.drop__` ) 17 ? ( string_starts_with . pc callee `@__nurl_fn.drop_glue__` ) 22 0
    // (a library type's method, `Mutex_drop`, takes its value where its summary says so)
    ? == at 0 { ^ F } {}
    ? & == at 22 == 2 ( ll_map_get . m def_fns ( string_data ( string_substr . pc callee 1 - ( string_len . pc callee ) 1 ) ) ) {
        : i si ( ll_map_get . ctx sink_of fname )
        ? | < si 0 ! ( tv_vec_has_i ( vec_at [( Vec i )] . ctx sink_idxs si ) 0 ) { ^ F } {}
    } {}
    : String ty ( string_from `%` )
    ( string_push_str ty ( string_data ( string_substr . pc callee at - ( string_len . pc callee ) at ) ) )
    // (AGORA-1946: nor does the drop that does nothing but call this function)
    ? & == at 17 >= ( nurl_str_find fname `_drop` ) 0 {
        : i fi ( ll_map_get . ctx fn_ix ( string_data ( string_substr . pc callee 1 - ( string_len . pc callee ) 1 ) ) )
        ? & >= fi 0 ( nc_is ( _tg_drop_method ( vec_at [LlFn] . m fns fi ) ) fname ) { ^ F } {}
    } {}
    ^ ( string_eq ty ( ll_first_word ( string_data ( vec_at [String] . pc raw_args 0 ) ) ) )
}

// (AGORA-1943) What register `r`, an owning value, is a part of, where it is read
// out of another value: the register of a call's result that is the function's own
// on every call (`ret_fresh` 2) and is used for nothing but such reads; `?` for a
// part of anything else (a parameter, a slot's value, memory); `` where `r` is no
// part.
@ __tv_part_of TvCtx ctx TvPtrInfo pi s r → String {
    : ~ String cur ( string_from r )
    : ~ i steps 0
    ~ < steps 12 {
        : i di ( ll_map_get . pi def_idx ( string_data cur ) )
        ? < di 0 { ^ ? == steps 0 ( string_new ) ( string_from `?` ) } {}
        : s rhs ( string_data ( vec_at [String] . pi def_rhs di ) )
        : String fw ( ll_first_word rhs )
        ? | ( nc_is fw `call` ) ( nc_is fw `tail` ) {
            ? == steps 0 { ^ ( string_new ) } {}
            ^ ? & ( __tv_ret_strict ctx rhs ) ( __tv_only_read_apart pi ( string_data cur ) ) cur ( string_from `?` )
        } {}
        : b apart | | ( nc_is fw `extractvalue` ) & ( nc_is fw `inttoptr` ) >= ( nurl_str_find rhs `inttoptr i64 ` ) 0 & ( nc_is fw `insertvalue` ) >= ( nurl_str_find rhs ` zeroinitializer, ptr ` ) 0
        ? ! apart { ^ ? & == steps 0 ! ( nc_is fw `load` ) ( string_new ) ( string_from `?` ) } {}
        : ( Vec String ) regs ( vec_new [String] )
        ( ll_find_regs rhs regs )
        : i nr ( vec_len [String] regs )
        ? == nr 0 { ^ ? == steps 0 ( string_new ) ( string_from `?` ) } {}
        = cur ( string_clone ( vec_at [String] regs ? ( nc_is fw `inttoptr` ) 0 - nr 1 ) )
        = steps + steps 1
    }
    ^ ( string_from `?` )
}

// (AGORA-1943) Is part `r`, read out of a call's result (`__tv_part_of`), all of it
// that owns something? One given up beside another owning part of its struct, or
// another payload of its variant, leaves that one with nobody.
@ __tv_sole_part TvCtx ctx LlMod m TvPtrInfo pi s r → b {
    : ~ String cur ( string_from r )
    : ~ i steps 0
    ~ < steps 12 {
        : i di ( ll_map_get . pi def_idx ( string_data cur ) )
        ? < di 0 { ^ F } {}
        : s rhs ( string_data ( vec_at [String] . pi def_rhs di ) )
        : String fw ( ll_first_word rhs )
        ? | ( nc_is fw `call` ) ( nc_is fw `tail` ) { ^ T } {}
        ? ( nc_is fw `extractvalue` ) {
            : ~ i e 0
            : ~ String ty ?? ( ll_take_type ( slice_of_str rhs ) 13 e ) { T t → t F → ( string_new ) }
            : i ni ( ll_map_get . m type_idx ( string_data ty ) )
            ? >= ni 0 { = ty ( string_clone ( vec_at [String] . m type_body ni ) ) } {}
            ? ! ( string_starts_with ty `{` ) { ^ F } {}
            : ( Vec String ) fs ( ll_split_top ( slice_of_str ( string_data ty ) ) 1 - ( string_len ty ) 1 )
            : ~ i own 0
            : ~ i words 0
            : ~ i k 0
            ~ < k ( vec_len [String] fs ) {
                : String ft ( vec_at [String] fs k )
                // (a type with no name - an option, a slice, a closure - may own)
                ? | ( string_starts_with ft `{` ) ( tv_owns ctx m ( string_data ft ) ) { = own + own 1 } {}
                ? ( nc_is ft `i64` ) { = words + words 1 } {}
                = k + k 1
            }
            // (an enum: its tag and its payloads, each a word)
            : b enum == words ( vec_len [String] fs )
            ? ? enum > words 2 > own 1 { ^ F } {}
        } {}
        : ( Vec String ) regs ( vec_new [String] )
        ( ll_find_regs rhs regs )
        : i nr ( vec_len [String] regs )
        ? == nr 0 { ^ F } {}
        : String next ( string_clone ( vec_at [String] regs ? ( nc_is fw `inttoptr` ) 0 - nr 1 ) )
        ? ( string_eq next cur ) { ^ F } {}
        = cur next
        = steps + steps 1
    }
    ^ F
}

// Is register `r` named by `extractvalue`s alone?
@ __tv_only_read_apart TvPtrInfo pi s r → b {
    : i nl ( vec_len [String] . pi all_lines )
    : ~ i k 0
    ~ < k nl {
        : s l ( string_data ( vec_at [String] . pi all_lines k ) )
        ? & ( ll_has_reg_tok l r ) < ( nurl_str_find l ` = extractvalue ` ) 0 {
            ? ! ( nc_is ( ll_first_word l ) r ) { ^ F } {}
        } {}
        = k + k 1
    }
    ^ T
}

// Which part `r` is: the text that reads it out of the whole.
@ __tv_part_text TvPtrInfo pi s r → String {
    : ~ String cur ( string_from r )
    : ~ String out ( string_new )
    : ~ i steps 0
    ~ < steps 12 {
        : i di ( ll_map_get . pi def_idx ( string_data cur ) )
        ? < di 0 { ^ out } {}
        : s rhs ( string_data ( vec_at [String] . pi def_rhs di ) )
        : String fw ( ll_first_word rhs )
        ? ( nc_is fw `extractvalue` ) { = out ( string_from rhs ) } {}
        ? | ( nc_is fw `call` ) ( nc_is fw `tail` ) { ^ out } {}
        : ( Vec String ) regs ( vec_new [String] )
        ( ll_find_regs rhs regs )
        : i nr ( vec_len [String] regs )
        ? == nr 0 { ^ out } {}
        = cur ( string_clone ( vec_at [String] regs ? ( nc_is fw `inttoptr` ) 0 - nr 1 ) )
        = steps + steps 1
    }
    ^ out
}

// (AGORA-1937) Is a value loaded whole out of slot `src` the value under a second
// name: `src` a slot of the graph that keeps it on every path, its flag cleared
// nowhere?
@ __tv_keeps_whole TvPtrInfo pi ( HashMap String i ) slot_idx ( Vec String ) flag_names ( Vec b ) slot_uncond s src → b {
    : i si ( ll_map_get slot_idx src )
    ? < si 0 { ^ F } {}
    ? ( vec_at [b] slot_uncond si ) { ^ T } {}
    : s flag ( string_data ( vec_at [String] flag_names si ) )
    : i nl ( vec_len [String] . pi all_lines )
    : ~ i k 0
    ~ < k nl {
        : LlFlagStore fs ( ll_store_flag ( string_data ( vec_at [String] . pi all_lines k ) ) )
        ? & > . fs kind 0 & ( nc_is . fs ptr flag ) ! & == . fs kind 1 . fs val_bool { ^ F } {}
        = k + k 1
    }
    ^ T
}

// (AGORA-1259) The register block `blk`'s `ret` hands back, where it hands
// back an owning value (`tv_owns` of its type); empty else.
@ __tv_blk_owned_ret TvCtx ctx LlMod m LlBlock blk → String {
    : i nl ( vec_len [String] . blk lines )
    ? == nl 0 { ^ ( string_new ) } {}
    : s ls ( string_data ( vec_at [String] . blk lines - nl 1 ) )
    : ( Vec String ) w ( string_split ( string_trim ( string_from ls ) ) ` ` )
    ? | != ( vec_len [String] w ) 3 ! ( nc_is ( vec_at [String] w 0 ) `ret` ) { ^ ( string_new ) } {}
    ? ! ( tv_owns ctx m ( string_data ( vec_at [String] w 1 ) ) ) { ^ ( string_new ) } {}
    ^ ( string_clone ( vec_at [String] w 2 ) )
}

// (AGORA-1269) Does function `fk` (its core name's LLVM name) change
// parameter `pi` (its LLVM position) through its handle: its summary's
// `drops=` / `reallocs=` / `ireallocs=` / `mutates=` (a closure's code
// counted past its environment, `%__env`)?
@ __tv_param_changed TvCtx ctx String fk i pi → b {
    : i si ( ll_map_get . ctx sink_of ( string_data fk ) )
    ? | < si 0 >= si ( vec_len [( Vec i )] . ctx chg_idxs ) { ^ F } {}
    : i off ? ( string_starts_with fk `__closure_` ) 1 0
    ? < pi off { ^ F } {}
    ^ ( tv_vec_has_i ( vec_at [( Vec i )] . ctx chg_idxs si ) - pi off )
}

// (AGORA-1263) Does nurlc name register `r` as a core temporary
// (`; nurl.slot %rN #k <line>`: a call's result), the result of a call the
// translation binds to that temporary: a function's, not a library call it
// lowers itself (`tolean_lib_call`), whose result it binds to the binding?
// (AGORA-1280) Is register `r` a `phi` nurlc notes as the join of a
// value-producing `?` (`; nurl.slot %rN #<id> <line>` on a `phi`,
// slot_join_note)? Its value is the core IR's join temporary, which each
// arm assigns.
@ __tv_join_noted LlFn f s r → b {
    : i ns ( vec_len [String] . f slots )
    : ~ i k 0
    ~ < k ns {
        : ( Vec String ) w ( string_split ( vec_at [String] . f slots k ) ` ` )
        ? & & == ( vec_len [String] w ) 3 ( nc_is ( vec_at [String] w 0 ) r ) ( string_starts_with ( vec_at [String] w 1 ) `#` ) { ^ T } {}
        = k + k 1
    }
    ^ F
}

// (AGORA-1280) Is register `r` a call's result whose summary says the
// caller owns it (ctx.ret_fresh)?
@ __tv_call_fresh TvCtx ctx TvPtrInfo pi s r → b {
    : i di ( ll_map_get . pi def_idx r )
    ? < di 0 { ^ F } {}
    : LlCall dc ( ll_parse_call ( string_data ( vec_at [String] . pi def_rhs di ) ) )
    ? | ! . dc has_callee ! ( string_starts_with . dc callee `@` ) { ^ F } {}
    : String cn ( string_substr . dc callee 1 - ( string_len . dc callee ) 1 )
    ^ ( ll_map_has . ctx ret_fresh ( string_data cn ) )
}

// (AGORA-2134) A call's result that is made on its register, and moved from there into the slot it is
// stored in: one nurlc names, or one whose register some line reads after. Its release by that
// register is then a second one of the slot's value, never one of a value of its own.
@ __tv_tmp_bound LlFn f TvPtrInfo pi ( Vec i ) uses s r → b {
    ? ( __tv_tmp_named f r ) { ^ T } {}
    ? ! ( __tv_used_again pi uses r ) { ^ F } {}
    : i di ( ll_map_get . pi def_idx r )
    ^ && >= di 0 . ( ll_parse_call ( string_data ( vec_at [String] . pi def_rhs di ) ) ) is_call
}

// Is register `r` read by more than the one line that stores it? (one that is no `%rN`, of which
// there are few, by the lines themselves)
@ __tv_used_again TvPtrInfo pi ( Vec i ) uses s r → b {
    : i n ( __tv_reg_no ( slice_of_str r ) 0 )
    ? >= n 0 { ^ || >= n ( vec_len [i] uses ) > ( vec_at [i] uses n ) 1 } {}
    : String def ( string_from r )
    ( string_push_str def ` = ` )
    : i nl ( vec_len [String] . pi all_lines )
    : ~ i c 0
    : ~ i li 0
    ~ && < li nl < c 2 {
        : String l ( string_trim ( vec_at [String] . pi all_lines li ) )
        ? && && ( ll_has_reg_tok ( string_data l ) r ) ! ( string_starts_with l `;` ) ! ( string_starts_with l ( string_data def ) ) { = c + c 1 } {}
        = li + li 1
    }
    ^ > c 1
}

// N of the register `%rN` at byte `k` of `t`, or -1.
@ __tv_reg_no ( Slice u ) t i k → i {
    : i n ( slice_len [u] t )
    ? || >= + k 2 n || != ( slice_byte t k ) 37 != ( slice_byte t + k 1 ) 114 { ^ -1 } {}
    : ~ i e + k 2
    : ~ i v 0
    ~ && < e n ( ll_is_digit ( slice_byte t e ) ) { = v + * v 10 - ( slice_byte t e ) 48 = e + e 1 }
    ^ ? || == e + k 2 && < e n ( ll_is_reg_ch ( slice_byte t e ) ) -1 v
}

// How often the lines read each `%rN` (a part of one that nothing reads is no reading), by N.
@ __tv_reg_uses ( Vec String ) lines → ( Vec i ) {
    : ~ ( Vec i ) out ( vec_new [i] )
    : ( Slice u ) pct ( slice_of_str `%` )
    : i nl ( vec_len [String] lines )
    // (numbers past what the lines could make are left out: read again, to __tv_used_again)
    : i top + 4096 * 16 nl
    // (the parts read out: each one's number, and that of the value it is read out of)
    : ~ ( Vec i ) parts ( vec_new [i] )
    : ~ i li 0
    ~ < li nl {
        : ( Slice u ) t ( slice_of_str ( string_data ( vec_at [String] lines li ) ) )
        : i n ( slice_len [u] t )
        ? && > n 0 != ( slice_byte t 0 ) 59 {
            : ~ i k ( nc_next t 0 n pct )
            : i res ? >= ( ll_rhs_pos t ) 0 ( __tv_reg_no t k ) -1
            : b part && >= res 0 ( ll_at t ( ll_rhs_pos t ) `extractvalue ` )
            ~ < k n {
                : i v ( __tv_reg_no t k )
                ? && && && part >= v 0 != v res < res top { ( vec_push [i] parts res ) ( vec_push [i] parts v ) } {}
                ? && >= v 0 < v top {
                    ~ <= ( vec_len [i] out ) v { ( vec_push [i] out 0 ) }
                    ? != v res { ( vec_set [i] out v + ( vec_at [i] out v ) 1 ) } {}
                } {}
                = k ( nc_next t + k 1 n pct )
            }
        } {}
        = li + li 1
    }
    : ~ i q - ( vec_len [i] parts ) 2
    ~ >= q 0 {
        : i res ( vec_at [i] parts q )
        : i of ( vec_at [i] parts + q 1 )
        ? && && < res ( vec_len [i] out ) == ( vec_at [i] out res ) 0 < of ( vec_len [i] out ) { ( vec_set [i] out of - ( vec_at [i] out of ) 1 ) } {}
        = q - q 2
    }
    ^ out
}

@ __tv_tmp_named LlFn f s r → b {
    : String cal ( __tv_def_callee f r )
    ? | == 0 ( string_len cal ) ( tolean_lib_call ( string_data cal ) ) { ^ F } {}
    : i ns ( vec_len [String] . f slots )
    : ~ i k 0
    ~ < k ns {
        : ( Vec String ) w ( string_split ( vec_at [String] . f slots k ) ` ` )
        ? & & == ( vec_len [String] w ) 3 ( nc_is ( vec_at [String] w 0 ) r ) ( string_starts_with ( vec_at [String] w 1 ) `#` ) { ^ T } {}
        = k + k 1
    }
    ^ F
}

// (AGORA-1263) The core name of the function whose call defines register
// `r` (`%r = call T @__nurl_fn.NAME(...)`), or ``.
@ __tv_def_callee LlFn f s r → String {
    : String pre ( string_from r )
    ( string_push_str pre ` = ` )
    : i nb ( vec_len [LlBlock] . f blocks )
    : ~ i bi 0
    ~ < bi nb {
        : LlBlock blk ( vec_at [LlBlock] . f blocks bi )
        : ~ i li 0
        ~ < li ( vec_len [String] . blk lines ) {
            // (nothing is copied of a line that is another's)
            : ( Slice u ) lt ( slice_of_str ( string_data ( vec_at [String] . blk lines li ) ) )
            ? ( ll_at lt ( ll_skip_ws lt 0 ( slice_len [u] lt ) ) ( string_data pre ) ) {
                : String ln ( string_trim ( vec_at [String] . blk lines li ) )
                ?? ( string_index_of ln `@__nurl_fn.` ) {
                    T at → {
                        : String rest ( string_substr ln + at 11 - ( string_len ln ) + at 11 )
                        ?? ( string_index_of rest `(` ) {
                            T pe → { ^ ( string_substr rest 0 pe ) }
                            F → { ^ ( string_new ) }
                        }
                    }
                    F → { ^ ( string_new ) }
                }
            } {}
            = li + li 1
        }
        = bi + bi 1
    }
    ^ ( string_new )
}

// (AGORA-1258) Is slot `sl` used only as itself: its alloca, whole loads
// from it and whole stores into it (not of its own address)? (AGORA-1937: and a
// field of it read in place, by an address used for nothing else, or one that holds
// a number written so.) Comments are no use.
@ __tv_whole_only s sl ( Vec String ) lines → b { ^ ( __tv_only_accessed sl lines T ) }

// (AGORA-2130) May `f` return with a slot of its own registered in the panic journal
// (`@nurl_journal_push_drop2(ptr %slot, …)` with no `@nurl_journal_forget_slot(ptr %slot)` after
// it on some path)? A later panic would read the slot, and its flag, in a frame that is gone,
// whatever the walk makes of the slot: one that holds a view is none of its owners.
@ __tv_journal_left LlFn f → b {
    : i nb ( vec_len [LlBlock] . f blocks )
    // (most functions register nothing: asked first)
    : ~ b any F
    : ~ i a 0
    ~ && ! any < a nb {
        : ( Vec String ) al . ( vec_at [LlBlock] . f blocks a ) lines
        : ~ i aj 0
        ~ && ! any < aj ( vec_len [String] al ) {
            = any ( string_starts_with ( vec_at [String] al aj ) `  call void @nurl_journal_push_drop2(` )
            = aj + aj 1
        }
        = a + a 1
    }
    ? ! any { ^ F } {}
    // (the lines are read once: each about the journal and a slot, by the slot's number, its
    // block, and 1 where it registers it, 0 where it takes it out)
    : ( HashMap String i ) own ( map_new [String i] )
    : ~ ( Vec i ) slot_no ( vec_new [i] )
    : ~ ( Vec i ) ends ( vec_new [i] )
    : ~ ( Vec i ) ends_on ( vec_new [i] )
    : ~ i ns 0
    : ~ i b 0
    ~ < b nb {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : s l ( string_data ( vec_at [String] ls j ) )
            ? >= ( nurl_str_find l ` = alloca ` ) 0 {
                : LlAlloca pa ( ll_parse_alloca l )
                ? == . pa status 1 {
                    ( ll_map_set own ( string_data . pa reg ) ns )
                    = ns + ns 1
                } {}
            } {
                ? >= ( nurl_str_find l `@nurl_journal_` ) 0 {
                    : i on ? >= ( nurl_str_find l `@nurl_journal_push_drop2(` ) 0 1 ? >= ( nurl_str_find l `@nurl_journal_forget_slot(` ) 0 0 -1
                    : i sn ? >= on 0 ( ll_map_get own ( string_data ( __tv_first_arg l ) ) ) -1
                    ? >= sn 0 {
                        ( vec_push [i] slot_no sn )
                        ( vec_push [i] ends b )
                        ( vec_push [i] ends_on on )
                    } {}
                } {}
            }
            = j + j 1
        }
        = b + b 1
    }
    : i ne ( vec_len [i] ends )
    ? == ne 0 { ^ F } {}
    // (the ways out of each block: -1 a `ret`)
    : ( HashMap String i ) at ( map_new [String i] )
    = b 0
    ~ < b nb { ( ll_map_set at ( string_data . ( vec_at [LlBlock] . f blocks b ) label ) b ) = b + b 1 }
    : ~ ( Vec ( Vec i ) ) outs ( vec_new [( Vec i )] )
    = b 0
    ~ < b nb { ( vec_push [( Vec i )] outs ( __tv_ways_out ( vec_at [LlBlock] . f blocks b ) at ) ) = b + b 1 }
    // (slot by slot, from each block that leaves it registered)
    : ~ ( Vec i ) asked ( vec_new [i] )
    : ~ i e 0
    ~ < e ne {
        : i sn ( vec_at [i] slot_no e )
        ? ! ( tv_vec_has_i asked sn ) {
            ( vec_push [i] asked sn )
            // (each block's last word on it, 2 where it says none; then, once walked through, 3)
            : ( Vec i ) says ( vec_with_cap [i] nb )
            = b 0
            ~ < b nb { ( vec_push [i] says 2 ) = b + b 1 }
            : ~ i q e
            ~ < q ne {
                ? == ( vec_at [i] slot_no q ) sn { ( vec_set [i] says ( vec_at [i] ends q ) ( vec_at [i] ends_on q ) ) } {}
                = q + q 1
            }
            : ~ ( Vec i ) work ( vec_new [i] )
            = b 0
            ~ < b nb { ? == ( vec_at [i] says b ) 1 { ( vec_push [i] work b ) } {} = b + b 1 }
            : ~ b more T
            ~ more {
                ?? ( vec_pop [i] work ) {
                    T x → {
                        : ( Vec i ) os ( vec_at [( Vec i )] outs x )
                        : ~ i o 0
                        ~ < o ( vec_len [i] os ) {
                            : i to ( vec_at [i] os o )
                            ? < to 0 { ^ T } {}
                            ? == ( vec_at [i] says to ) 2 {
                                ( vec_set [i] says to 3 )
                                ( vec_push [i] work to )
                            } {}
                            = o + o 1
                        }
                    }
                    F → { = more F }
                }
            }
        } {}
        = e + e 1
    }
    ^ F
}

// Where block `blk` goes: the blocks its `br` names (`at`: by label), -1 for a `ret`.
@ __tv_ways_out LlBlock blk ( HashMap String i ) at → ( Vec i ) {
    : ( Vec i ) out ( vec_new [i] )
    : i n ( vec_len [String] . blk lines )
    ? == n 0 { ^ out } {}
    : String t ( string_trim ( vec_at [String] . blk lines - n 1 ) )
    ? ( string_starts_with t `ret ` ) { ( vec_push [i] out -1 ) } {}
    ? ( string_starts_with t `br ` ) {
        : ( Vec String ) ws ( string_split t ` ` )
        : ~ i w 1
        ~ < w ( vec_len [String] ws ) {
            ? ( nc_is ( vec_at [String] ws - w 1 ) `label` ) {
                // (`%X`, or `%X,`)
                : String x ( vec_at [String] ws w )
                : i ti ( ll_map_get at ( string_data ( string_substr x 1 - ( string_len x ) ? ( string_ends_with x `,` ) 2 1 ) ) )
                ? >= ti 0 { ( vec_push [i] out ti ) } {}
            } {}
            = w + w 1
        }
    } {}
    ^ out
}

@ __tv_first_arg s l → String {
    : LlCall c ( ll_parse_call l )
    ^ ? && . c is_call > ( vec_len [String] . c raw_args ) 0 ( ll_last_word ( string_data ( string_trim ( vec_at [String] . c raw_args 0 ) ) ) ) ( string_new )
}

// (AGORA-2130) Is slot `sl`, which has no drop flag, used only as itself (__tv_whole_only) but for
// the panic journal: registered with no flag, to be released as the type it is made for, and taken
// out?
// (AGORA-2137) In a destructor of the program's own the value is its parameter's, and what a panic
// of its body leaves to release are the parts, `@__jglue_T`: the destructor has run. There and of
// that slot alone, and `@__jdrop_T`, which would run it again, not there.
// (Where nobody reads the journal, `journal` F, a flag it is told of says nothing to anyone: no line
// of the function releases the slot by it.)
@ __tv_held_whole LlMod m TvCtx ctx s fname TvPtrInfo pi s sl b journal → b {
    : ( Vec String ) lines . pi all_lines
    : ~ String ty ( string_new )
    : ~ ( Vec String ) rest ( vec_new [String] )
    : ~ i held 0
    : i n ( vec_len [String] lines )
    : ~ i k 0
    ~ < k n {
        : String l ( vec_at [String] lines k )
        : s ls ( string_data l )
        ? ( ll_has_reg_tok ls sl ) {
            : LlAlloca pa ( ll_parse_alloca ls )
            ? && == . pa status 1 ( nc_is . pa reg sl ) { = ty ( string_clone . pa ty ) } {}
            : LlCall c ( ll_parse_call ls )
            : i na ? . c is_call ( vec_len [String] . c raw_args ) 0
            : b mine && > na 0 ( nc_is ( ll_last_word ( string_data ( string_trim ( vec_at [String] . c raw_args 0 ) ) ) ) sl )
            : b push && && mine == na 3 ( nc_is . c callee `@nurl_journal_push_drop2` )
            ? push {
                ? || == 0 ( string_len ty ) || ! ( nc_is ( ll_last_word ( string_data ( string_trim ( vec_at [String] . c raw_args 1 ) ) ) ) ? journal `null` ( string_data ( ll_last_word ( string_data ( string_trim ( vec_at [String] . c raw_args 1 ) ) ) ) ) ) ! ( __tv_held_release m ctx fname pi sl lines ( vec_at [String] . c raw_args 2 ) ( string_data ty ) ) { ^ F } {}
                = held + held 1
            } {
                ? ! && && mine == na 1 ( nc_is . c callee `@nurl_journal_forget_slot` ) { ( vec_push [String] rest ( string_clone l ) ) } {}
            }
        } {}
        = k + k 1
    }
    ^ && > held 0 ( __tv_whole_only sl rest )
}

// Does `f` put a slot in the panic journal with `@__jglue_T`, and is no destructor of T that holds its
// own parameter in it? A panic would release the value's parts and leave its destructor out.
@ __tv_glue_astray LlMod m TvCtx ctx LlFn f → b {
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : String l ( vec_at [String] ls j )
            ? && ( string_starts_with l `  call void @nurl_journal_push_drop2(` ) ( string_contains l `@__jglue_` ) {
                ? ! ( __tv_glue_own m ctx f ( string_data ( __tv_first_arg ( string_data l ) ) ) ) { ^ T } {}
            } {}
            = j + j 1
        }
        = b + b 1
    }
    ^ F
}

// Is `f` the destructor of the type of its slot `sl`, and `sl` given its parameter?
@ __tv_glue_own LlMod m TvCtx ctx LlFn f s sl → b {
    ? != 1 ( vec_len [String] . f params ) { ^ F } {}
    : s par ( string_data ( vec_at [String] . f params 0 ) )
    : ~ b dtor F
    : ~ b own F
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : s l ( string_data ( vec_at [String] ls j ) )
            ? ( ll_has_reg_tok l sl ) {
                : LlAlloca pa ( ll_parse_alloca l )
                ? && == . pa status 1 ( nc_is . pa reg sl ) { = dtor ( _tg_is_dtor ctx m ( string_data . f name ) ( string_data . pa ty ) ) } {}
                : LlStore st ( ll_parse_store l )
                ? && == . st status 1 ( nc_is . st ptr sl ) {
                    ? ! ( nc_is . st val par ) { ^ F } {}
                    = own T
                } {}
            } {}
            = j + j 1
        }
        = b + b 1
    }
    ^ && dtor own
}

// Is `a` what the panic journal is to release the `ty` in slot `sl` of function `fname` with?
@ __tv_held_release LlMod m TvCtx ctx s fname TvPtrInfo pi s sl ( Vec String ) lines String a s ty → b {
    ? ! ( _tg_is_dtor ctx m fname ty ) { ^ ( __tv_jdrop_of m ctx a ty ) } {}
    // (the destructor's own value: the parameter, put in the slot once and nothing else)
    : ~ i puts 0
    : ~ b own F
    : i n ( vec_len [String] lines )
    : ~ i k 0
    ~ < k n {
        : s l ( string_data ( vec_at [String] lines k ) )
        ? ( ll_has_reg_tok l sl ) {
            : LlStore st ( ll_parse_store l )
            ? && == . st status 1 ( nc_is . st ptr sl ) {
                = puts + puts 1
                ? == 0 ( ll_map_get . pi params ( string_data . st val ) ) { = own T } {}
            } {}
        } {}
        = k + k 1
    }
    ? ! own { ^ ( __tv_jdrop_of m ctx a ty ) } {}
    ^ && == puts 1 ( __tv_jglue_of m ctx a ty )
}

// Is `a` `@__jglue_<T>` as nurlc writes it: the `ty` at its parameter, all of it, handed to
// `drop_glue__<T>`, its parts' release, and nothing else?
@ __tv_jglue_of LlMod m TvCtx ctx String a s ty → b {
    : String w ( ll_last_word ( string_data ( string_trim a ) ) )
    ? ! ( string_starts_with w `@__jglue_` ) { ^ F } {}
    : String mg ( string_substr w 9 - ( string_len w ) 9 )
    ? ! ( nc_is ( tg_mangle ty ) ( string_data mg ) ) { ^ F } {}
    : i fi ( ll_map_get . ctx fn_ix ( string_data ( string_substr w 1 - ( string_len w ) 1 ) ) )
    ? < fi 0 { ^ F } {}
    : LlFn f ( vec_at [LlFn] . m fns fi )
    ? | != 1 ( vec_len [String] . f params ) != 1 ( vec_len [LlBlock] . f blocks ) { ^ F } {}
    : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks 0 ) lines
    : i n ( vec_len [String] ls )
    ? < n 3 { ^ F } {}
    : String call ( __tv_cn_cat3 `callvoid@__nurl_fn.drop_glue__` ( string_data mg ) `(` )
    ( string_push_str call ( string_data ( tv_no_blanks ty ) ) )
    ( string_push_str call `%v)` )
    ? || ! ( string_eq ( tv_no_blanks ( string_data ( vec_at [String] ls - n 2 ) ) ) call ) ! ( nc_is ( string_trim ( vec_at [String] ls - n 1 ) ) `ret void` ) { ^ F } {}
    ^ == - n 2 ( __tv_whole_load m ls 0 `%v` ty ( string_data ( vec_at [String] . f params 0 ) ) 0 )
}

// (AGORA-1943) The tracked slot that address `p` is a field's of (`getelementptr` on
// it, of a field of a field too, or the slot's own by another type), or -1.
@ __tv_field_slot TvPtrInfo pi ( HashMap String i ) slot_idx s p i depth → i {
    : i di ( ll_map_get . pi def_idx p )
    ? | < di 0 > depth 16 { ^ -1 } {}
    : s d ( string_data ( vec_at [String] . pi def_rhs di ) )
    ? != 0 ( nurl_str_starts d `bitcast ` ) {
        : ( Vec String ) rs ( vec_new [String] )
        ( ll_find_regs d rs )
        ? == 0 ( vec_len [String] rs ) { ^ -1 } {}
        : String of ( string_clone ( vec_at [String] rs ( __tv_cast_operand d rs ) ) )
        : i bsi ( ll_map_get slot_idx ( string_data of ) )
        ^ ? >= bsi 0 bsi ( __tv_field_slot pi slot_idx ( string_data of ) + depth 1 )
    } {}
    ? == 0 ( nurl_str_starts d `getelementptr` ) { ^ -1 } {}
    : ( Slice u ) t ( slice_of_str d )
    : ( Vec String ) ws ( ll_split_top t 14 ( slice_len [u] t ) )
    ? < ( vec_len [String] ws ) 2 { ^ -1 } {}
    : ( Vec String ) bs ( string_split ( string_trim ( vec_at [String] ws 1 ) ) ` ` )
    : s base ( string_data ( vec_at [String] bs - ( vec_len [String] bs ) 1 ) )
    : i si ( ll_map_get slot_idx base )
    ^ ? >= si 0 si ( __tv_field_slot pi slot_idx base + depth 1 )
}

// The type of part `key` (`1`, `0,2`) of the value line `l` (`… = extractvalue T %v,
// key`) reads it out of; `` where it is not to be told.
@ __tv_part_type LlMod m s l s key → String {
    : i at ( nurl_str_find l `extractvalue ` )
    ? < at 0 { ^ ( string_new ) } {}
    : ~ i e 0
    : ~ String ty ?? ( ll_take_type ( slice_of_str l ) + at 13 e ) { T t → t F → ( string_new ) }
    : ( Vec String ) ks ( string_split ( string_from key ) `,` )
    : ~ i k 0
    ~ < k ( vec_len [String] ks ) {
        : i ni ( ll_map_get . m type_idx ( string_data ty ) )
        ? >= ni 0 { = ty ( string_clone ( vec_at [String] . m type_body ni ) ) } {}
        ? | ! ( string_starts_with ty `{` ) ! ( string_ends_with ty `}` ) { ^ ( string_new ) } {}
        : ( Vec String ) fs ( ll_split_top ( slice_of_str ( string_data ty ) ) 1 - ( string_len ty ) 1 )
        : i ix ( nurl_str_to_int ( string_data ( vec_at [String] ks k ) ) )
        ? | < ix 0 >= ix ( vec_len [String] fs ) { ^ ( string_new ) } {}
        : String nx ( string_clone ( vec_at [String] fs ix ) )
        = ty nx
        = k + k 1
    }
    ^ ty
}

// (AGORA-1962) The local slot that address `p` is a field's of, or ``.
@ __tv_field_base TvPtrInfo pi s p → String {
    : i di ( ll_map_get . pi def_idx p )
    ? < di 0 { ^ ( string_new ) } {}
    ? == 0 ( nurl_str_starts ( string_data ( vec_at [String] . pi def_rhs di ) ) `getelementptr` ) { ^ ( string_new ) } {}
    ^ ( __tv_local_base pi p )
}

// (AGORA-1970) The local slot whose value's own memory address `p` points into, or ``:
// back through address arithmetic, casts, a container's data (`nurl_vctl_data`), a pointer
// read out of such memory, and a pointer slot of the frame that is given one address, once
// (a `null` aside, which nurlc clears it to first). An element of a Vec, say, by way of its
// control block. Any other step is not followed.
@ __tv_part_base TvPtrInfo pi s p0 → String {
    : ~ String p ( string_from p0 )
    : ~ b deep F
    : ~ i hops 0
    ~ <= hops ( vec_len [String] . pi def_rhs ) {
        = p ( __tv_addr_root pi ( string_data p ) )
        ? ( __tv_is_slot pi p ) { ^ ? deep p ( string_new ) } {}
        : i di ( ll_map_get . pi def_idx ( string_data p ) )
        ? < di 0 { ^ ( string_new ) } {}
        : String d ( string_trim ( vec_at [String] . pi def_rhs di ) )
        : LlLoad ld ( ll_parse_load ( string_data ( __tv_as_line d ) ) )
        ? == . ld status 1 {
            : String from ( __tv_addr_root pi ( string_data . ld ptr ) )
            // (a whole load of a pointer slot: what was put in there)
            ? & ( __tv_is_slot pi from ) ( nc_is from ( string_data . ld ptr ) ) {
                = p ( __tv_one_stored pi ( string_data from ) )
                ? == 0 ( string_len p ) { ^ p } {}
            } {
                = p ( string_clone . ld ptr )
                = deep T
            }
        } {
            : LlCall dc ( ll_parse_call ( string_data d ) )
            ? ! & ( nc_is . dc callee `@nurl_vctl_data` ) == 1 ( vec_len [String] . dc raw_args ) { ^ ( string_new ) } {}
            = p ( ll_last_word ( string_data ( vec_at [String] . dc raw_args 0 ) ) )
        }
        = hops + hops 1
    }
    ^ ( string_new )
}

// (AGORA-1970) Is the answer before the `ret` on line `k` of `blk` the drop flag of the slot
// that the value `rr` was loaded from, read when the value was: with nothing but loads
// between the two?
@ __tv_says_flag LlBlock blk i k TvPtrInfo pi ( HashMap String i ) slot_idx ( Vec String ) flag_names s rr → b {
    : ( Vec String ) w ( tws_flag blk k )
    : i di ( ll_map_get . pi def_idx rr )
    ? | != 2 ( vec_len [String] w ) < di 0 { ^ F } {}
    : LlLoad from ( ll_parse_load ( string_data ( __tv_as_line ( vec_at [String] . pi def_rhs di ) ) ) )
    : i si ? == . from status 1 ( ll_map_get slot_idx ( string_data . from ptr ) ) -1
    ? < si 0 { ^ F } {}
    : s fl ( string_data ( vec_at [String] flag_names si ) )
    ? ! ( nc_is ( vec_at [String] w 0 ) fl ) { ^ F } {}
    : ~ i seen 0
    : ~ i j 0
    ~ < j ( vec_len [String] . pi all_lines ) {
        : s l ( string_data ( vec_at [String] . pi all_lines j ) )
        : LlLoad ld ( ll_parse_load l )
        ? & == . ld status 1 | ( nc_is . ld reg rr ) & ( nc_is . ld reg ( string_data ( vec_at [String] w 1 ) ) ) ( nc_is . ld ptr fl ) {
            = seen + seen 1
            ? == seen 2 { ^ T } {}
        } {
            ? & == seen 1 != . ld status 1 { ^ F } {}
        }
        = j + j 1
    }
    ^ F
}

// The lent parameter (its slot + 1) that register `r` is a part of, as `lent_rd` has it, or
// by way of a borrowed slot that is given such a part and nothing else; -1 for none.
@ __tv_lent_part TvPtrInfo pi ( HashMap String i ) lent_rd ( HashMap String i ) borrowed s r0 → i {
    : ~ String r ( string_from r0 )
    : ~ i hops 0
    ~ < hops 8 {
        : i p ( ll_map_get lent_rd ( string_data r ) )
        ? >= p 0 { ^ p } {}
        : i di ( ll_map_get . pi def_idx ( string_data r ) )
        ? < di 0 { ^ -1 } {}
        : LlLoad ld ( ll_parse_load ( string_data ( __tv_as_line ( vec_at [String] . pi def_rhs di ) ) ) )
        ? | != . ld status 1 ! ( ll_map_has borrowed ( string_data . ld ptr ) ) { ^ -1 } {}
        = r ( __tv_one_stored pi ( string_data . ld ptr ) )
        ? == 0 ( string_len r ) { ^ -1 } {}
        = hops + hops 1
    }
    ^ -1
}

// The parameters of `a` and of `b` as agg_lent has them, each once: slot + 1 in twelve bits.
// (`a` 0 or less: none.) 0 where five are not enough.
@ __tv_lent_both i a i b → i {
    : ~ i out ? > a 0 a 0
    : ~ i rest b
    ~ > rest 0 {
        : i one & rest 4095
        ? == one 0 { ^ 0 } {}
        : ~ b in F
        : ~ i q out
        ~ > q 0 { ? == & q 4095 one { = in T } {} = q >> q 12 }
        ? ! in {
            ? >= out << 1 48 { ^ 0 } {}
            = out | << out 12 one
        } {}
        = rest >> rest 12
    }
    ^ out
}

// The register that is all slot `sl` is ever given, `null` aside; `` where it is another way.
@ __tv_one_stored TvPtrInfo pi s sl → String {
    ? ! ( ll_map_has . pi once `` ) { ( __tv_once_scan pi ) } {}
    : i k ( ll_map_get . pi once sl )
    ^ ? > k 0 ( string_clone ( vec_at [String] . pi once_val - k 1 ) ) ( string_new )
}

// What each slot of the frame is given (`once`): by a store that names it. One that something
// else may write to is given anything: a store to a part of it or through another name of its
// address, and a line that hands that address on, to memory, a call, or a `phi`.
@ __tv_once_scan TvPtrInfo pi → v {
    : ~ i li 0
    ~ < li ( vec_len [String] . pi all_lines ) {
        : s l ( string_data ( vec_at [String] . pi all_lines li ) )
        : LlStore st ( ll_parse_store l )
        ? == . st status 1 {
            : String to ( __tv_addr_root pi ( string_data . st ptr ) )
            : s v ( string_data . st val )
            : i had ( ll_map_get . pi once ( string_data to ) )
            ? & ( nc_is to ( string_data . st ptr ) ) ( ll_is_reg v ) {
                ? < had 0 {
                    ( vec_push [String] . pi once_val ( string_from v ) )
                    ( ll_map_set . pi once ( string_data to ) ( vec_len [String] . pi once_val ) )
                } { ? & > had 0 ! ( nc_is ( vec_at [String] . pi once_val - had 1 ) v ) { ( ll_map_set . pi once ( string_data to ) 0 ) } {} }
            } { ? | ! ( nc_is to ( string_data . st ptr ) ) ! ( nc_is . st val `null` ) { ( ll_map_set . pi once ( string_data to ) 0 ) } {} }
            ? ( ll_is_reg v ) { ( ll_map_set . pi once ( string_data ( __tv_addr_root pi v ) ) 0 ) } {}
        } {
            ? ! ( __tv_keeps_addr l ) {
                : ( Vec String ) rs ( vec_new [String] )
                ( ll_find_regs l rs )
                : ~ i k 0
                ~ < k ( vec_len [String] rs ) {
                    ( ll_map_set . pi once ( string_data ( __tv_addr_root pi ( string_data ( vec_at [String] rs k ) ) ) ) 0 )
                    = k + k 1
                }
            } {}
        }
        = li + li 1
    }
    ( ll_map_set . pi once `` 0 )
}

// Does line `l`, no store, leave every address it names with the function and what it is of
// as it is: a load, the slot itself, an address made from another (__tv_addr_root goes back
// through it), the slot's place in the panic journal?
@ __tv_keeps_addr s l → b {
    : i at ( nurl_str_find l ` = ` )
    ? > at 0 {
        : ( Slice u ) t ( slice_of_str l )
        ? | | | ( ll_at t + at 3 `load ` ) ( ll_at t + at 3 `alloca ` ) ( ll_at t + at 3 `getelementptr ` ) ( ll_at t + at 3 `bitcast ` ) { ^ T } {}
    } {}
    ^ & >= ( nurl_str_find l `@nurl_journal_` ) 0 | == 1 . ( ll_jpush2 l ) status ?? ( ll_jforget l ) { T _j → T F → F }
}

// The value a cast line converts: the register before ` to ` (a type named before it
// or after it is none).
@ __tv_cast_operand s rhs ( Vec String ) regs → i {
    : i at ( nurl_str_find rhs ` to ` )
    : String head ( string_from ( nurl_str_slice rhs 0 ? < at 0 ( nurl_str_len rhs ) at ) )
    : ~ i k - ( vec_len [String] regs ) 1
    ~ > k 0 {
        ? ( string_ends_with head ( string_data ( vec_at [String] regs k ) ) ) { ^ k } {}
        = k - k 1
    }
    ^ 0
}

// Is word `w` used for anything but a pointer made of it, or a comparison, in a body
// that makes a pointer of some word?
@ __tv_word_strays s w ( Vec String ) lines → b {
    : String def ( string_from w )
    ( string_push_str def ` = ` )
    : ~ b strays F
    : ~ b ptrs F
    : i n ( vec_len [String] lines )
    : ~ i k 0
    ~ < k n {
        : s ls ( string_data ( vec_at [String] lines k ) )
        : b mk >= ( nurl_str_find ls ` = inttoptr ` ) 0
        ? mk { = ptrs T } {}
        ? && && ! mk ( ll_has_reg_tok ls w ) ! ( string_starts_with ( string_trim ( string_from ls ) ) ( string_data def ) ) {
            ? < ( nurl_str_find ls ` = icmp ` ) 0 { = strays T } {}
        } {}
        = k + k 1
    }
    ^ && strays ptrs
}

// …and is what such a load gives, `r` of type `ty`, no view to follow? (A raw pointer is
// none where all the body does with it is make a word of it, and the body makes no
// pointer of any word.)
@ __tv_field_plain String ty s r ( Vec String ) lines → b {
    ? ( __tv_num_field ty ( string_from r ) lines ) { ^ T } {}
    ? ! | ( string_ends_with ty `*` ) ( nc_is ty `ptr` ) { ^ F } {}
    : String def ( string_from r )
    ( string_push_str def ` = ` )
    : ~ b word F
    : i n ( vec_len [String] lines )
    : ~ i k 0
    ~ < k n {
        : s ls ( string_data ( vec_at [String] lines k ) )
        ? >= ( nurl_str_find ls ` = inttoptr ` ) 0 { ^ F } {}
        ? && ( ll_has_reg_tok ls r ) ! ( string_starts_with ( string_trim ( string_from ls ) ) ( string_data def ) ) {
            ? < ( nurl_str_find ls ` = ptrtoint ` ) 0 { ^ F } {}
            = word T
        } {}
        = k + k 1
    }
    ^ word
}

// Is `v`, of type `ty`, a number, and no address in the form of one (an enum's
// payload: `inttoptr i64 %v`, `%v = ptrtoint …`)?
@ __tv_num_field String ty String v ( Vec String ) lines → b {
    ? ! | | ( nc_is ty `double` ) ( nc_is ty `float` ) & ( string_starts_with ty `i` ) ! ( string_contains ty `*` ) { ^ F } {}
    ? ! ( ll_is_reg ( string_data v ) ) { ^ T } {}
    : i n ( vec_len [String] lines )
    : ~ i k 0
    ~ < k n {
        : s ls ( string_data ( vec_at [String] lines k ) )
        ? && ( ll_has_reg_tok ls ( string_data v ) ) || >= ( nurl_str_find ls `inttoptr ` ) 0 >= ( nurl_str_find ls `ptrtoint ` ) 0 { ^ F } {}
        = k + k 1
    }
    ^ T
}

@ __tv_only_accessed s sl ( Vec String ) lines b fields → b {
    : i n ( vec_len [String] lines )
    : ~ i k 0
    ~ < k n {
        : s ls ( string_data ( vec_at [String] lines k ) )
        // (a line that does not hold its name is read no further)
        : String tr ? >= ( nurl_str_find ls sl ) 0 ( string_trim ( string_from ls ) ) ( string_from `;` )
        ? & ! ( string_starts_with tr `;` ) ( ll_has_reg_tok ls sl ) {
            : LlAlloca pa ( ll_parse_alloca ls )
            : LlLoad pl ( ll_parse_load ls )
            : LlStore ps ( ll_parse_store ls )
            : ~ b ok | | & == . pa status 1 ( nc_is . pa reg sl )
            & == . pl status 1 ( nc_is . pl ptr sl )
            & & & == . ps status 1 ( nc_is . ps ptr sl ) ! ( nc_is . ps val sl ) | fields ( __tv_num_field . ps ty . ps val lines )
            ? ! ok {
                : String r ( ll_first_word ( string_data tr ) )
                ? ( nc_is r sl ) { = ok ! fields } {
                    = ok & & fields >= ( nurl_str_find ls ` = getelementptr ` ) 0 ( __tv_only_accessed ( string_data r ) lines F )
                }
            } {}
            ? ! ok { ^ F } {}
        } {}
        = k + k 1
    }
    ^ T
}

// ── (AGORA-1261) A closure binding's environment, read as a drop flag ──
//
// nurlc keeps the environment a closure binding owns with an owner slot
// beside the binding's own (`<name>__envown`, mem_clo_slot_new): an `i8*`
// alloca that holds the environment pointer while the binding owns it, and
// null while it does not. Its release (mem_emit_cenv_drop_key) frees the
// environment of the binding's CURRENT value, gated by that slot not being
// null:
//
//     %o  = load i8*, i8** %O
//     %cv = load T, T* %V
//     %e  = extractvalue T %cv, 1
//     %nz = icmp ne i8* %o, null
//     %r  = select i1 %nz, i8* %e, i8* null
//     store i8* null, i8** %O
//     call void @nurl_closure_drop(i8* %r)
//
// (Never the owner slot's own pointer: an `inout` callee may replace the
// closure out of that slot's sight, h297.) That is the protocol of a drop
// flag: %V owns its value while %O is not null. So, where every use of %O
// is one of nurlc's own forms below, the function is read with %O as %V's
// drop flag and the release as `__dropif` of %V - the walk then follows the
// closure as it follows any owned slot. Anything else, and the function is
// read as it stands.
//
// The flag is set (`store i8* %x, i8** %O` -> `store i1 true`) only where %x
// is the environment of the value stored into %V on the line before, and
// every store into %V is followed by a store into %O: so the flag is true
// exactly where %O holds the environment of %V's value. The one difference:
// a closure with no environment (%x null) sets the flag where %O stays
// null; the release then frees %V's environment where nurlc frees nothing,
// which is no release at all while %V holds that value (closure_drop of
// null returns at once) - the reading frees at most what nurlc frees, never
// less, and a graph that releases each block at most once stays so with
// fewer releases.
//
// nurlc's closure frame table (`%__jc`, `;jcs`): the pairs the panic journal
// releases on unwinding. Where the function never registers it (the
// journal-elision pass dropped the registration: no panic reaches it), its
// lines are dead stores and are left out. (AGORA-1281) Where it registers
// it, the registration is read as one of each binding under its flag (its
// owner slot), and the table's forgetting as each binding's.

// `w` (a register) in `line` as a whole word.
@ __tv_cn_has s line s w → b {
    : ( Slice u ) lv ( slice_of_str line )
    : i n ( slice_len [u] lv )
    : i wn ( nurl_str_len w )
    : ~ i p ( nurl_str_find line w )
    ~ >= p 0 {
        : i z + p wn
        ? | >= z n ! ( ll_is_reg_ch ( slice_byte lv z ) ) { ^ T } {}
        = p ( nurl_str_find_from line + p 1 w )
    }
    ^ F
}

// (AGORA-1281) The decimal number `t` is; -1 for anything else.
@ __tv_cn_num String t → i {
    : ( Slice u ) tv ( string_bytes t )
    : i n ( slice_len [u] tv )
    ? == n 0 { ^ -1 } {}
    : ~ i v 0
    : ~ i j 0
    ~ < j n {
        : i ch ( slice_byte tv j )
        ? | < ch 48 > ch 57 { ^ -1 } {}
        = v + * v 10 - ch 48
        = j + j 1
    }
    ^ v
}

// The text `a b c` joined.
@ __tv_cn_cat3 s a s b s c → String {
    : String o ( string_from a )
    ( string_push_str o b )
    ( string_push_str o c )
    ^ o
}

// A line of the closure frame table nurlc writes and never registers:
// its alloca, its size word, an entry's address, an entry's store. -1 not
// one of these; else the entry number stored (0 for the others), and the
// stored register in `ent`.
@ __tv_cn_jc_line s l inout String ent → i {
    ? & ( string_starts_with ( string_from l ) `%__jc = alloca [` ) ( string_ends_with ( string_from l ) ` x ptr]` ) { ^ 0 } {}
    ? & ( string_starts_with ( string_from l ) `store ptr inttoptr (i64 ` ) ( string_ends_with ( string_from l ) ` to ptr), ptr %__jc` ) { ^ 0 } {}
    ? ( string_starts_with ( string_from l ) `%__jc` ) {
        : i q ( nurl_str_find l ` = getelementptr inbounds [` )
        : i c ( nurl_str_find l `, ptr %__jc, i64 0, i64 ` )
        ? & > q 5 > c q {
            : String k1 ( string_substr ( string_from l ) 5 - q 5 )
            : String k2 ( string_substr ( string_from l ) + c 24 - - ( nurl_str_len l ) c 24 )
            ? & > ( string_len k1 ) 0 ( string_eq k1 k2 ) { ^ 0 } {}
        } {}
        ^ -1
    } {}
    ? ( string_starts_with ( string_from l ) `store ptr %` ) {
        : i c ( nurl_str_find l `, ptr %__jc` )
        ? < c 0 { ^ -1 } {}
        : String r ( string_substr ( string_from l ) 10 - c 10 )
        : String k ( string_substr ( string_from l ) + c 11 - - ( nurl_str_len l ) c 11 )
        ? | ! ( ll_is_reg ( string_data r ) ) == 0 ( string_len k ) { ^ -1 } {}
        : ( Slice u ) kv ( slice_of_str ( string_data k ) )
        : ~ i v 0
        : ~ i j 0
        ~ < j ( slice_len [u] kv ) {
            : i ch ( slice_byte kv j )
            ? | < ch 48 > ch 57 { ^ -1 } {}
            = v + * v 10 - ch 48
            = j + j 1
        }
        ? < v 1 { ^ -1 } {}
        = ent r
        ^ v
    } {}
    ^ -1
}

// The release at line `k` of `ls` (all in one block, `bl`): its owner
// slot in `o_out`, the binding's slot in `v_out`, its type in `t_out`, and
// the five registers it defines pushed to `tmp`.
@ __tv_cn_release ( Vec String ) ls ( Vec i ) bl i k inout String o_out inout String v_out inout String t_out ( Vec String ) tmp → b {
    : i n ( vec_len [String] ls )
    ? > + k 7 n { ^ F } {}
    ? != ( vec_at [i] bl k ) ( vec_at [i] bl + k 6 ) { ^ F } {}
    : s l0 ( string_data ( vec_at [String] ls k ) )
    : LlLoad p0 ( ll_parse_load l0 )
    ? | != . p0 status 1 ! ( nc_is . p0 ty `i8*` ) { ^ F } {}
    : String ex0 ( __tv_cn_cat3 ( string_data . p0 reg ) ` = load i8*, i8** ` ( string_data . p0 ptr ) )
    ? ! ( nc_is ex0 l0 ) { ^ F } {}
    : s l1 ( string_data ( vec_at [String] ls + k 1 ) )
    : LlLoad p1 ( ll_parse_load l1 )
    ? != . p1 status 1 { ^ F } {}
    // (the type as written, `%cv = load T, T* %V`: the parsed one has its
    // spaces taken out)
    : i hd + ( string_len . p1 reg ) 8
    : i tl - - - ( nurl_str_len l1 ) hd 4 ( string_len . p1 ptr )
    ? | < tl 2 != 0 % tl 2 { ^ F } {}
    : String ty ( string_substr ( string_from l1 ) hd / tl 2 )
    : String ex1 ( __tv_cn_cat3 ( string_data . p1 reg ) ` = load ` ( string_data ty ) )
    ( string_push_str ex1 `, ` )
    ( string_push_str ex1 ( string_data ty ) )
    ( string_push_str ex1 `* ` )
    ( string_push_str ex1 ( string_data . p1 ptr ) )
    ? ! ( nc_is ex1 l1 ) { ^ F } {}
    // (a closure's type: `{ <code>*, i8* }`)
    ? | ! ( string_starts_with ty `{ ` ) ! ( string_ends_with ty `*, i8* }` ) { ^ F } {}
    : s l2 ( string_data ( vec_at [String] ls + k 2 ) )
    : String e ( ll_first_word l2 )
    : String ex2 ( __tv_cn_cat3 ( string_data e ) ` = extractvalue ` ( string_data ty ) )
    ( string_push_str ex2 ` ` )
    ( string_push_str ex2 ( string_data . p1 reg ) )
    ( string_push_str ex2 `, 1` )
    ? | ! ( ll_is_reg ( string_data e ) ) ! ( nc_is ex2 l2 ) { ^ F } {}
    : s l3 ( string_data ( vec_at [String] ls + k 3 ) )
    : String nz ( ll_first_word l3 )
    : String ex3 ( __tv_cn_cat3 ( string_data nz ) ` = icmp ne i8* ` ( string_data . p0 reg ) )
    ( string_push_str ex3 `, null` )
    ? | ! ( ll_is_reg ( string_data nz ) ) ! ( nc_is ex3 l3 ) { ^ F } {}
    : s l4 ( string_data ( vec_at [String] ls + k 4 ) )
    : String r ( ll_first_word l4 )
    : String ex4 ( __tv_cn_cat3 ( string_data r ) ` = select i1 ` ( string_data nz ) )
    ( string_push_str ex4 `, i8* ` )
    ( string_push_str ex4 ( string_data e ) )
    ( string_push_str ex4 `, i8* null` )
    ? | ! ( ll_is_reg ( string_data r ) ) ! ( nc_is ex4 l4 ) { ^ F } {}
    : String ex5 ( __tv_cn_cat3 `store i8* null, i8** ` ( string_data . p0 ptr ) `` )
    ? ! ( nc_is ex5 ( string_data ( vec_at [String] ls + k 5 ) ) ) { ^ F } {}
    : String ex6 ( __tv_cn_cat3 `call void @nurl_closure_drop(i8* ` ( string_data r ) `)` )
    ? ! ( nc_is ex6 ( string_data ( vec_at [String] ls + k 6 ) ) ) { ^ F } {}
    // (its registers, which these lines alone may read: __tv_clo_norm)
    ( vec_push [String] tmp ( string_clone . p0 reg ) )
    ( vec_push [String] tmp ( string_clone . p1 reg ) )
    ( vec_push [String] tmp e )
    ( vec_push [String] tmp nz )
    ( vec_push [String] tmp r )
    = o_out ( string_clone . p0 ptr )
    = v_out ( string_clone . p1 ptr )
    = t_out ty
    ^ T
}

// `f` read with each closure binding's owner slot as its drop flag, and
// the bindings' slots in `clo_own`; none where the function has no such
// binding, or a use of one not as nurlc writes it.
@ __tv_clo_norm LlFn f ( HashMap String i ) clo_own → ?LlFn {
    : i nb ( vec_len [LlBlock] . f blocks )
    // (a pre-screen: no environment released here, nothing to read)
    : ~ b any F
    : ~ i bi 0
    ~ & < bi nb ! any {
        : LlBlock b0 ( vec_at [LlBlock] . f blocks bi )
        : ~ i li 0
        ~ & < li ( vec_len [String] . b0 lines ) ! any {
            : String l0 ( vec_at [String] . b0 lines li )
            // (bytes 2 and 18 first: `  call void @nurl_closure_drop(`)
            ? & & == ( string_get l0 18 ) 99 == ( string_get l0 2 ) 99 ( string_starts_with l0 `  call void @nurl_closure_drop(` ) { = any T } {}
            = li + li 1
        }
        = bi + bi 1
    }
    ? ! any { ^ @ ?LlFn { F } } {}
    // The lines, trimmed, in one list with their blocks.
    : ( Vec String ) ls ( vec_new [String] )
    : ( Vec i ) bl ( vec_new [i] )
    : ( HashMap String i ) def ( map_new [String i] )
    = bi 0
    ~ < bi nb {
        : LlBlock b1 ( vec_at [LlBlock] . f blocks bi )
        : ~ i li 0
        ~ < li ( vec_len [String] . b1 lines ) {
            : String t ( string_trim ( vec_at [String] . b1 lines li ) )
            ? & ( string_starts_with t `%` ) >= ( nurl_str_find ( string_data t ) ` = ` ) 0 {
                ( ll_map_set def ( string_data ( ll_first_word ( string_data t ) ) ) ( vec_len [String] ls ) )
            } {}
            ( vec_push [String] ls t )
            ( vec_push [i] bl bi )
            = li + li 1
        }
        = bi + bi 1
    }
    : i n ( vec_len [String] ls )
    // 1. The releases: their owner slots, each with one binding's slot.
    // (per line: 0 as it stands, 1 dropped, 2 the release's load, 3 its
    // clear, 4 its call, 5 a flag false, 6 a flag true, 7 the alloca)
    : ( Vec i ) act ( vec_new [i] )
    : ~ i k 0
    // (the owner slot each line is of, -1 for none)
    : ( Vec i ) own_of ( vec_new [i] )
    ~ < k n { ( vec_push [i] act 0 ) ( vec_push [i] own_of -1 ) = k + k 1 }
    : ( HashMap String i ) o_ix ( map_new [String i] )
    : ( Vec String ) os ( vec_new [String] )
    : ( Vec String ) vs ( vec_new [String] )
    : ( Vec String ) ts ( vec_new [String] )
    // (each release's registers, with the release's first line)
    : ( Vec String ) tmp ( vec_new [String] )
    : ( Vec i ) tmp_k ( vec_new [i] )
    = k 0
    ~ < k n {
        ? >= ( nurl_str_find ( string_data ( vec_at [String] ls k ) ) `@nurl_closure_drop(` ) 0 {
            : i k0 - k 6
            : ~ String o ( string_new )
            : ~ String v ( string_new )
            : ~ String t ( string_new )
            ? | < k0 0 ! ( __tv_cn_release ls bl k0 o v t tmp ) { ^ @ ?LlFn { F } } {}
            ~ < ( vec_len [i] tmp_k ) ( vec_len [String] tmp ) { ( vec_push [i] tmp_k k0 ) }
            : i oi0 ( ll_map_get o_ix ( string_data o ) )
            : i oi ? >= oi0 0 oi0 ( vec_len [String] os )
            ? < oi0 0 {
                ( ll_map_set o_ix ( string_data o ) oi )
                ( vec_push [String] os ( string_clone o ) )
                ( vec_push [String] vs ( string_clone v ) )
                ( vec_push [String] ts ( string_clone t ) )
            } {
                ? | ! ( string_eq ( vec_at [String] vs oi ) v ) ! ( string_eq ( vec_at [String] ts oi ) t ) { ^ @ ?LlFn { F } } {}
            }
            ( vec_set [i] act k0 2 )
            ( vec_set [i] act + k0 1 1 )
            ( vec_set [i] act + k0 2 1 )
            ( vec_set [i] act + k0 3 1 )
            ( vec_set [i] act + k0 4 1 )
            ( vec_set [i] act + k0 5 3 )
            ( vec_set [i] act k 4 )
            : ~ i kr k0
            ~ <= kr k { ( vec_set [i] own_of kr oi ) = kr + kr 1 }
        } {}
        = k + k 1
    }
    // Each release's registers are read by its own lines alone, each in
    // two places (its definition and its one use): one pass over the
    // function's words.
    : ( HashMap String i ) tmp_ix ( map_new [String i] )
    : i ntm ( vec_len [String] tmp )
    : ( Vec i ) tmp_n ( vec_new [i] )
    : ~ i ti 0
    ~ < ti ntm {
        ? ( ll_map_has tmp_ix ( string_data ( vec_at [String] tmp ti ) ) ) { ^ @ ?LlFn { F } } {}
        ( ll_map_set tmp_ix ( string_data ( vec_at [String] tmp ti ) ) ti )
        ( vec_push [i] tmp_n 0 )
        = ti + ti 1
    }
    = k 0
    ~ < k n {
        : ( Slice u ) lv ( slice_of_str ( string_data ( vec_at [String] ls k ) ) )
        : i ln ( slice_len [u] lv )
        : ~ i p 0
        ~ < p ln {
            ? == ( slice_byte lv p ) 37 {
                : ~ i z + p 1
                ~ & < z ln ( ll_is_reg_ch ( slice_byte lv z ) ) { = z + z 1 }
                : String w ( ll_cut lv p - z p )
                : i wi ( ll_map_get tmp_ix ( string_data w ) )
                ? >= wi 0 {
                    : i wk ( vec_at [i] tmp_k wi )
                    ? | < k wk > k + wk 6 { ^ @ ?LlFn { F } } {}
                    ( vec_set [i] tmp_n wi + ( vec_at [i] tmp_n wi ) 1 )
                } {}
                = p z
            } { = p + p 1 }
        }
        = k + k 1
    }
    = ti 0
    ~ < ti ntm { ? != ( vec_at [i] tmp_n ti ) 2 { ^ @ ?LlFn { F } } {} = ti + ti 1 }
    : i no ( vec_len [String] os )
    // (a slot both an owner and a binding's: not nurlc's)
    : ~ i oj 0
    ~ < oj no {
        ? ( ll_map_has o_ix ( string_data ( vec_at [String] vs oj ) ) ) { ^ @ ?LlFn { F } } {}
        = oj + oj 1
    }
    // 2. The frame table: its entries the slots above. (AGORA-1281) Where it
    // is registered with the panic journal (`nurl_journal_push_drop2` of
    // `%__jc` with nurlc's `nurl_jframe_clo_drop`, `forget_slot` of it at
    // the exits), its entries are pairs, each a binding's slot then its
    // owner slot, and the registration is read as one of each binding under
    // its flag: on a panic the journal releases each environment its owner
    // slot holds, as the binding's drop-if does.
    : ( HashMap String i ) jc_ent ( map_new [String i] )
    : ~ i jc_max 0
    : ~ b jc_reg F
    // (the size word, the pairs the runtime visits, and the alloca's length:
    // -1 unread)
    : ~ i jc_n -1
    : ~ i jc_len -1
    // (the lines of the table's writes, its registrations and its size
    // stores: each written once, before its one registration)
    : ~ i jc_reg_k -1
    : ~ i jc_nreg 0
    : ~ i jc_nsize 0
    : ~ i jc_last_w -1
    = k 0
    ~ < k n {
        : s l ( string_data ( vec_at [String] ls k ) )
        ? >= ( nurl_str_find l `%__jc` ) 0 {
            : ~ String ent ( string_new )
            : ~ i e ( __tv_cn_jc_line l ent )
            ? & < e 0 ( nc_is ( string_from l ) `call void @nurl_journal_push_drop2(ptr %__jc, ptr null, ptr @nurl_jframe_clo_drop)` ) {
                = e 0
                = jc_reg T
                = jc_nreg + jc_nreg 1
                = jc_reg_k k
            } {}
            ? & < e 0 ( nc_is ( string_from l ) `call void @nurl_journal_forget_slot(ptr %__jc)` ) { = e 0 } {}
            ? < e 0 { ^ @ ?LlFn { F } } {}
            ? == e 0 {
                ? & ( string_starts_with ( string_from l ) `store ptr inttoptr (i64 ` ) ( string_ends_with ( string_from l ) ` to ptr), ptr %__jc` ) {
                    = jc_n ( __tv_cn_num ( string_substr ( string_from l ) 24 - - ( nurl_str_len l ) 24 19 ) )
                    = jc_nsize + jc_nsize 1
                    = jc_last_w k
                } {}
                ? & ( string_starts_with ( string_from l ) `%__jc = alloca [` ) ( string_ends_with ( string_from l ) ` x ptr]` ) {
                    = jc_len ( __tv_cn_num ( string_substr ( string_from l ) 16 - - ( nurl_str_len l ) 16 7 ) )
                } {}
            } {}
            ? > e 0 {
                : String ek ( string_new )
                ( string_push_int ek e )
                // (an entry stored twice: not nurlc's table)
                ? ( ll_map_has jc_ent ( string_data ek ) ) { ^ @ ?LlFn { F } } {}
                ( ll_map_set jc_ent ( string_data ek ) k )
                ? > e jc_max { = jc_max e } {}
                = jc_last_w k
            } {}
            ? > e 0 {
                : ~ b known ( ll_map_has o_ix ( string_data ent ) )
                : ~ i vj 0
                ~ & < vj no ! known { ? ( string_eq ( vec_at [String] vs vj ) ent ) { = known T } {} = vj + vj 1 }
                ? ! known { ^ @ ?LlFn { F } } {}
            } {}
            ( vec_set [i] act k 1 )
            ? ( nc_is ( string_from l ) `call void @nurl_journal_push_drop2(ptr %__jc, ptr null, ptr @nurl_jframe_clo_drop)` ) { ( vec_set [i] act k 8 ) } {}
            ? ( nc_is ( string_from l ) `call void @nurl_journal_forget_slot(ptr %__jc)` ) { ( vec_set [i] act k 9 ) } {}
        } {}
        = k + k 1
    }
    // (registered: entries 1 .. 2m, each pair a binding's slot then its own
    // owner slot, a closure here in it at most once; one not in it is not
    // journaled, as nurlc has it)
    : ( Vec i ) jc_pairs ( vec_new [i] )
    ? jc_reg {
        ? | != 0 % jc_max 2 > / jc_max 2 no { ^ @ ?LlFn { F } } {}
        // (the runtime visits the size word's pairs, in an alloca of that
        // many and the word: both as the entries say; the size stored once,
        // every write before the one registration, in its block; no empty
        // table - review of github#2878)
        ? | != jc_n / jc_max 2 != jc_len + jc_max 1 { ^ @ ?LlFn { F } } {}
        ? | | == jc_max 0 != jc_nreg 1 != jc_nsize 1 { ^ @ ?LlFn { F } } {}
        ? | > jc_last_w jc_reg_k != ( vec_at [i] bl jc_last_w ) ( vec_at [i] bl jc_reg_k ) { ^ @ ?LlFn { F } } {}
        // (each forgetting of the table ends its function: nothing of its
        // block follows it but its `ret`, so no release comes after it and
        // a binding registered again after its release is forgotten with
        // the table - review of github#2878)
        : ~ i fk 0
        ~ < fk n {
            ? ( nc_is ( vec_at [String] ls fk ) `call void @nurl_journal_forget_slot(ptr %__jc)` ) {
                : i fb ( vec_at [i] bl fk )
                : ~ i fj + fk 1
                : ~ b fret F
                ~ & < fj n == ( vec_at [i] bl fj ) fb {
                    : String fl ( vec_at [String] ls fj )
                    ? ( string_starts_with fl `ret ` ) { = fret T } {
                        ? ! ( string_starts_with fl `;` ) { ^ @ ?LlFn { F } } {}
                    }
                    = fj + fj 1
                }
                ? ! fret { ^ @ ?LlFn { F } } {}
            } {}
            = fk + fk 1
        }
        : ~ i pj 1
        ~ <= pj jc_max {
            : String k1 ( string_new )
            ( string_push_int k1 pj )
            : String k2 ( string_new )
            ( string_push_int k2 + pj 1 )
            ? | ! ( ll_map_has jc_ent ( string_data k1 ) ) ! ( ll_map_has jc_ent ( string_data k2 ) ) { ^ @ ?LlFn { F } } {}
            : ~ String rv ( string_new )
            : ~ String ro ( string_new )
            : i e1 ( __tv_cn_jc_line ( string_data ( vec_at [String] ls ( ll_map_get jc_ent ( string_data k1 ) ) ) ) rv )
            : i e2 ( __tv_cn_jc_line ( string_data ( vec_at [String] ls ( ll_map_get jc_ent ( string_data k2 ) ) ) ) ro )
            : i oi ( ll_map_get o_ix ( string_data ro ) )
            ? | < oi 0 ! ( string_eq ( vec_at [String] vs oi ) rv ) { ^ @ ?LlFn { F } } {}
            ? ( tv_vec_has_i jc_pairs oi ) { ^ @ ?LlFn { F } } {}
            ( vec_push [i] jc_pairs oi )
            = pj + pj 2
        }
    } {}
    // 3. Every other use of an owner slot, and every store into a binding's.
    = oj 0
    ~ < oj no {
        : s o ( string_data ( vec_at [String] os oj ) )
        : s v ( string_data ( vec_at [String] vs oj ) )
        : s t ( string_data ( vec_at [String] ts oj ) )
        : String al_o ( __tv_cn_cat3 o ` = alloca i8*` `` )
        : String al_v ( __tv_cn_cat3 v ` = alloca ` t )
        : String st_null ( __tv_cn_cat3 `store i8* null, i8** ` o `` )
        : String st_pfx ( string_from `store i8* ` )
        : String st_sfx ( __tv_cn_cat3 `, i8** ` o `` )
        : ~ b seen_o F
        : ~ b seen_v F
        = k 0
        ~ < k n {
            : s l ( string_data ( vec_at [String] ls k ) )
            : i a ( vec_at [i] act k )
            ? ( __tv_cn_has l o ) {
                ? & == a 0 ! ( nc_is al_o l ) {
                    ( vec_set [i] own_of k oj )
                    ? ( nc_is st_null l ) { ( vec_set [i] act k 5 ) } {
                        // `store i8* %x, i8** %O`: %x the environment of the
                        // value stored into %V on the line before
                        ? ! & != 0 ( nurl_str_starts l `store i8* %` ) != 0 ( nurl_str_ends l ( string_data st_sfx ) ) { ^ @ ?LlFn { F } } {}
                        : String x ( string_substr ( string_from l ) 10 - - ( nurl_str_len l ) 10 ( string_len st_sfx ) )
                        ? | | ! ( ll_is_reg ( string_data x ) ) < k 1 != ( vec_at [i] bl - k 1 ) ( vec_at [i] bl k ) { ^ @ ?LlFn { F } } {}
                        : LlStore ps ( ll_parse_store ( string_data ( vec_at [String] ls - k 1 ) ) )
                        ? | != . ps status 1 ! ( nc_is . ps ptr v ) { ^ @ ?LlFn { F } } {}
                        : String sv ( ll_last_word ( string_data . ps val ) )
                        : i xd ( ll_map_get def ( string_data x ) )
                        ? < xd 0 { ^ @ ?LlFn { F } } {}
                        : String exx ( __tv_cn_cat3 ( string_data x ) ` = extractvalue ` t )
                        ( string_push_str exx ` ` )
                        ( string_push_str exx ( string_data sv ) )
                        ( string_push_str exx `, 1` )
                        ? ! ( string_eq exx ( vec_at [String] ls xd ) ) { ^ @ ?LlFn { F } } {}
                        ( vec_set [i] act k 6 )
                    }
                } {}
                ? & == a 0 ( nc_is al_o l ) { ( vec_set [i] act k 7 ) ( vec_set [i] own_of k oj ) = seen_o T } {}
                ? & == a 1 == 0 ( nurl_str_starts l `store ptr ` ) { ^ @ ?LlFn { F } } {}
            } {}
            ? ( nc_is al_v l ) { = seen_v T } {}
            ? == a 0 {
                : LlStore pv ( ll_parse_store l )
                ? & == . pv status 1 ( nc_is . pv ptr v ) {
                    // (the next line sets the owner slot)
                    ? | >= + k 1 n != ( vec_at [i] bl + k 1 ) ( vec_at [i] bl k ) { ^ @ ?LlFn { F } } {}
                    : s nl ( string_data ( vec_at [String] ls + k 1 ) )
                    ? ! | ( nc_is st_null nl ) & != 0 ( nurl_str_starts nl ( string_data st_pfx ) ) != 0 ( nurl_str_ends nl ( string_data st_sfx ) ) { ^ @ ?LlFn { F } } {}
                } {}
                ? & == . pv status -1 ( __tv_cn_has l v ) { ^ @ ?LlFn { F } } {}
            } {}
            = k + k 1
        }
        ? ! & seen_o seen_v { ^ @ ?LlFn { F } } {}
        = oj + oj 1
    }
    // An owner slot no store gives an environment (a closure with no
    // captures: nurlc stores null only) has nothing to follow: its lines
    // stay as they stand, and its binding's slot owns nothing.
    : ( Vec b ) live_o ( vec_new [b] )
    = oj 0
    ~ < oj no { ( vec_push [b] live_o F ) = oj + oj 1 }
    : ~ b any_live F
    = k 0
    ~ < k n {
        ? == ( vec_at [i] act k ) 6 { ( vec_set [b] live_o ( vec_at [i] own_of k ) T ) = any_live T } {}
        = k + k 1
    }
    ? ! any_live { ^ @ ?LlFn { F } } {}
    // (AGORA-1281) a registered table is read only where every pair's owner
    // slot is followed: its registration and forgetting are then each of
    // them (review of github#2878)
    ? jc_reg {
        : ~ i pq 0
        ~ < pq ( vec_len [i] jc_pairs ) {
            ? ! ( vec_at [b] live_o ( vec_at [i] jc_pairs pq ) ) { ^ @ ?LlFn { F } } {}
            = pq + pq 1
        }
    } {}
    // 4. The function as read: the owner slots `i1` flags, each release a
    // drop-if of the binding's slot under its flag, cleared after; the
    // frame table, never registered, left out.
    : ( Vec LlBlock ) nbs ( vec_new [LlBlock] )
    = bi 0
    ~ < bi nb {
        ( vec_push [LlBlock] nbs @ LlBlock { ( string_clone . ( vec_at [LlBlock] . f blocks bi ) label ) ( vec_new [String] ) } )
        = bi + bi 1
    }
    : ~ i ri 0
    = k 0
    ~ < k n {
        : i ow ( vec_at [i] own_of k )
        : i a ? & >= ow 0 ! ( vec_at [b] live_o ow ) 0 ( vec_at [i] act k )
        : LlBlock nbk ( vec_at [LlBlock] nbs ( vec_at [i] bl k ) )
        : s l ( string_data ( vec_at [String] ls k ) )
        ? == a 0 { ( vec_push [String] . nbk lines ( __tv_cn_cat3 `  ` l `` ) ) } {}
        ? == a 2 {
            : LlLoad pl ( ll_parse_load l )
            : String w ( __tv_cn_cat3 `  ` ( string_data . pl reg ) ` = load i1, i1* ` )
            ( string_push_str w ( string_data . pl ptr ) )
            ( vec_push [String] . nbk lines w )
        } {}
        ? == a 3 {
            // (the drop-if, under the flag the release's first line loaded;
            // AGORA-1281: a binding the journal holds through the frame
            // table is forgotten first, as nurlc forgets a slot before its
            // drop-if: its entry, the owner slot nulled, releases nothing)
            : i k0 - k 5
            : LlLoad pl ( ll_parse_load ( string_data ( vec_at [String] ls k0 ) ) )
            : i oi ( ll_map_get o_ix ( string_data . pl ptr ) )
            ? & jc_reg ( tv_vec_has_i jc_pairs oi ) {
                ( vec_push [String] . nbk lines ( __tv_cn_cat3 `  call void @nurl_journal_forget_slot(ptr ` ( string_data ( vec_at [String] vs oi ) ) `)` ) )
            } {}
            : String w ( __tv_cn_cat3 `  call void @__dropif___nurl_cloenv(i1 ` ( string_data . pl reg ) `, ptr ` )
            ( string_push_str w ( string_data ( vec_at [String] vs oi ) ) )
            ( string_push_str w `)` )
            ( vec_push [String] . nbk lines w )
        } {}
        ? == a 4 {
            // (the clear, but where only the block's `ret` follows with no
            // use of the flag: the frame is gone, and the store with it)
            : i k0 - k 6
            : LlLoad pl ( ll_parse_load ( string_data ( vec_at [String] ls k0 ) ) )
            : ~ b dead F
            : i k1 + k 1
            ? & < k1 n == ( vec_at [i] bl k1 ) ( vec_at [i] bl k ) {
                = dead & ( string_starts_with ( vec_at [String] ls k1 ) `ret ` ) | >= + k1 1 n != ( vec_at [i] bl + k1 1 ) ( vec_at [i] bl k )
            } {}
            // (AGORA-1281: a binding the frame table holds keeps its entry
            // past the release, the frame not yet gone: never dead)
            : i oi ( ll_map_get o_ix ( string_data . pl ptr ) )
            : b jcd & jc_reg ( tv_vec_has_i jc_pairs oi )
            ? | ! dead jcd {
                ( vec_push [String] . nbk lines ( __tv_cn_cat3 `  store i1 false, i1* ` ( string_data . pl ptr ) `` ) )
                // (AGORA-1281) and registered again under its flag, now off:
                // the frame table's entry stays, its owner slot null
                ? jcd {
                    : String w ( __tv_cn_cat3 `  call void @nurl_journal_push_drop2(ptr ` ( string_data ( vec_at [String] vs oi ) ) `, ptr ` )
                    ( string_push_str w ( string_data . pl ptr ) )
                    ( string_push_str w `, ptr @nurl_jframe_clo_drop)` )
                    ( vec_push [String] . nbk lines w )
                } {}
            } {}
        } {}
        ? | == a 5 == a 6 {
            : String o ( ll_last_word l )
            ( vec_push [String] . nbk lines ( __tv_cn_cat3 ? == a 5 `  store i1 false, i1* ` `  store i1 true, i1* ` ( string_data o ) `` ) )
        } {}
        ? == a 7 {
            ( vec_push [String] . nbk lines ( __tv_cn_cat3 `  ` ( string_data ( ll_first_word l ) ) ` = alloca i1` ) )
        } {}
        // (AGORA-1281) the table's registration and forgetting: each binding
        // whose owner slot is followed, registered under its flag (one that
        // never holds an environment owns nothing, and frees nothing)
        ? | == a 8 == a 9 {
            : i npj ( vec_len [i] jc_pairs )
            : ~ i pk 0
            ~ < pk npj {
                : i oi ( vec_at [i] jc_pairs pk )
                ? ( vec_at [b] live_o oi ) {
                    : s v ( string_data ( vec_at [String] vs oi ) )
                    : s o ( string_data ( vec_at [String] os oi ) )
                    ? == a 8 {
                        : String w ( __tv_cn_cat3 `  call void @nurl_journal_push_drop2(ptr ` v `, ptr ` )
                        ( string_push_str w o )
                        ( string_push_str w `, ptr @nurl_jframe_clo_drop)` )
                        ( vec_push [String] . nbk lines w )
                    } {
                        ( vec_push [String] . nbk lines ( __tv_cn_cat3 `  call void @nurl_journal_forget_slot(ptr ` v `)` ) )
                    }
                } {}
                = pk + pk 1
            }
        } {}
        = k + k 1
    }
    = oj 0
    ~ < oj no {
        ? ( vec_at [b] live_o oj ) { ( ll_map_set clo_own ( string_data ( vec_at [String] vs oj ) ) 1 ) } {}
        = oj + oj 1
    }
    ^ @ ?LlFn { T @ LlFn { ( string_clone . f name ) ( vec_clone [String] . f params ) ( vec_clone [String] . f ptypes ) . f unread nbs ( vec_clone [String] . f slots ) } }
}

// (AGORA-1946) May the call on line `l` of a destructor nurlc wrote stop with a panic?
// Of a release of elements one by one that is what their destructor may do.
@ __tv_dtor_panics TvCtx ctx s l → b {
    : LlCall pc ( ll_parse_call l )
    ? | ! . pc is_call ! . pc has_callee { ^ F } {}
    ? | ( nc_is . pc callee `@nurl_vec_drop` ) ( nc_is . pc callee `@nurl_vec_drop_dtor` ) {
        ? < ( vec_len [String] . pc raw_args ) 2 { ^ T } {}
        : String a ( string_trim ( vec_at [String] . pc raw_args 1 ) )
        : i at ( nurl_str_find ( string_data a ) `@` )
        ^ ? < at 0 ! ( string_ends_with a ` null` ) ( __tv_can_panic ctx ( string_data ( string_substr a at - ( string_len a ) at ) ) )
    } {}
    ^ & ( __tv_can_panic ctx ( string_data . pc callee ) ) ! ( __tv_call_args_nopanic pc )
}

// (AGORA-2055) Is the argument `a` the address of a function that releases the `ty` in a slot of
// the panic journal, `@__jdrop_<T>` as nurlc writes it: `%v`, all of the `ty` at its parameter
// and nothing else, handed to `drop__<T>`? (A wide value is loaded field by field.)
@ __tv_jdrop_of LlMod m TvCtx ctx String a s ty0 → b {
    : String w ( ll_last_word ( string_data ( string_trim a ) ) )
    ? ! ( string_starts_with w `@__jdrop_` ) { ^ F } {}
    : i fi ( ll_map_get . ctx fn_ix ( string_data ( string_substr w 1 - ( string_len w ) 1 ) ) )
    ? < fi 0 { ^ F } {}
    : LlFn f ( vec_at [LlFn] . m fns fi )
    ? | != 1 ( vec_len [String] . f params ) != 1 ( vec_len [LlBlock] . f blocks ) { ^ F } {}
    : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks 0 ) lines
    : i n ( vec_len [String] ls )
    ? < n 4 { ^ F } {}
    : String cast ( __tv_cn_cat3 `%t=bitcasti8*` ( string_data ( vec_at [String] . f params 0 ) ) `to` )
    // (without blanks: a store's type is kept so. An option or a result is named in its helper,
    // `%__opt.T`, and written out in the slot: of one layout)
    : String l0 ( tv_no_blanks ( string_data ( vec_at [String] ls 0 ) ) )
    : i cl ( string_len cast )
    : String its ? && ( string_starts_with l0 ( string_data cast ) ) ( string_ends_with l0 `*` ) ( string_substr l0 cl - - ( string_len l0 ) cl 1 ) ( string_new )
    : b opt && ( string_starts_with its `%__opt.` ) ( string_eq ( tg_layout m ( string_clone its ) ) ( tg_layout m ( string_from ty0 ) ) )
    : s ty ? opt ( string_data its ) ty0
    : String t ( tv_no_blanks ty )
    ( string_push_str cast ( string_data t ) )
    ( string_push_str cast `*` )
    : String drop ( __tv_cn_cat3 `callvoid@__nurl_fn.drop__` ( string_data ( string_substr w 9 - ( string_len w ) 9 ) ) `(` )
    ( string_push_str drop ( string_data t ) )
    ( string_push_str drop `%v)` )
    ? || || ! ( string_eq ( tv_no_blanks ( string_data ( vec_at [String] ls 0 ) ) ) cast ) ! ( string_eq ( tv_no_blanks ( string_data ( vec_at [String] ls - n 2 ) ) ) drop ) ! ( nc_is ( string_trim ( vec_at [String] ls - n 1 ) ) `ret void` ) { ^ F } {}
    ? != - n 2 ( __tv_whole_load m ls 1 `%v` ty `%t` 0 ) { ^ F } {}
    // (all of a `ty`: not a part of it, `drop__T.but0`)
    ^ ( _tg_is_dtor ctx m ( string_data ( __tv_cn_cat3 `__nurl_fn.drop__` ( string_data ( string_substr w 9 - ( string_len w ) 9 ) ) `` ) ) ? opt ty0 ( string_data t ) )
}

// The line past those, from `at`, that load all of the `ty` at the address `from` into `res`, as
// nurlc writes a load; -1 where they do not. At once; or, of a wide value (__wide_load_ir), each
// field in its turn from its own place, put into the value at its own index. (Read without
// blanks: a type's fields are kept so.)
@ __tv_whole_load LlMod m ( Vec String ) ls i at s res s ty0 s from i deep → i {
    ? | >= at ( vec_len [String] ls ) > deep 32 { ^ -1 } {}
    : String l ( tv_no_blanks ( string_data ( vec_at [String] ls at ) ) )
    : String tys ( tv_no_blanks ty0 )
    : s ty ( string_data tys )
    : String one ( __tv_cn_cat3 res `=load` ty )
    ( string_push_str one `,` )
    ? ( string_starts_with l ( string_data one ) ) {
        : String typed ( __tv_cn_cat3 ( string_data one ) ty `*` )
        ( string_push_str typed from )
        ( string_push_str one `ptr` )
        ( string_push_str one from )
        : i n ? ( string_starts_with l ( string_data typed ) ) ( string_len typed ) ? ( string_starts_with l ( string_data one ) ) ( string_len one ) -1
        // (all of the name, and an alignment at most)
        ? < n 0 { ^ -1 } {}
        : String rest ( string_substr l n - ( string_len l ) n )
        ^ ? | == 0 ( string_len rest ) ( string_starts_with rest `,align` ) + at 1 -1
    } {}
    : b arr == ( nurl_str_get ty 0 ) 91
    : ( Vec String ) fs ? arr ( __tv_array_fields ty ) ? != 0 ( nurl_str_starts ty0 `{` ) ( __tv_struct_fields ( string_from ty0 ) ) ( __tv_named_fields m ty0 )
    : i nf ( vec_len [String] fs )
    ? == nf 0 { ^ -1 } {}
    : ~ i k at
    : ~ String acc ( string_from `undef` )
    : ~ i f 0
    ~ < f nf {
        : String ix ( string_new )
        ( string_push_int ix f )
        : s fty ( string_data ( vec_at [String] fs f ) )
        : String place ( __tv_cn_cat3 res `.p` ( string_data ix ) )
        : String part ( __tv_cn_cat3 res `.f` ( string_data ix ) )
        // `%res.p<f> = getelementptr inbounds T, ptr %from, i32 0, i32 <f>` (`i64`, of an array)
        : String gep ( __tv_cn_cat3 ( string_data place ) `=getelementptrinbounds` ty )
        ( string_push_str gep `,ptr` )
        ( string_push_str gep from )
        ( string_push_str gep ? arr `,i640,i64` `,i320,i32` )
        ( string_push_str gep ( string_data ix ) )
        ? || >= k ( vec_len [String] ls ) ! ( string_eq ( tv_no_blanks ( string_data ( vec_at [String] ls k ) ) ) gep ) { ^ -1 } {}
        = k ( __tv_whole_load m ls + k 1 ( string_data part ) fty ( string_data place ) + deep 1 )
        ? | < k 0 >= k ( vec_len [String] ls ) { ^ -1 } {}
        // `%res[.v<f>] = insertvalue T <acc>, F %res.f<f>, <f>`
        : String to ? == f - nf 1 ( string_from res ) ( __tv_cn_cat3 res `.v` ( string_data ix ) )
        : String put ( __tv_cn_cat3 ( string_data to ) `=insertvalue` ty )
        ( string_push_str put ( string_data acc ) )
        ( string_push_str put `,` )
        ( string_push_str put ( string_data ( tv_no_blanks fty ) ) )
        ( string_push_str put ( string_data part ) )
        ( string_push_str put `,` )
        ( string_push_str put ( string_data ix ) )
        ? ! ( string_eq ( tv_no_blanks ( string_data ( vec_at [String] ls k ) ) ) put ) { ^ -1 } {}
        = acc to
        = k + k 1
        = f + f 1
    }
    ^ k
}

// The parts of an array `[NxT]` (without blanks): N times `T`. None of one of more than 4,096.
@ __tv_array_fields s ty → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    : i x ( nurl_str_find ty `x` )
    : i n ( nurl_str_len ty )
    ? | < x 2 != ( nurl_str_get ty - n 1 ) 93 { ^ out } {}
    : i cnt ( _tv_parse_uint ( nurl_str_slice ty 1 - x 1 ) )
    ? > cnt 4096 { ^ out } {}
    : ~ i k 0
    ~ < k cnt { ( vec_push [String] out ( string_from ( nurl_str_slice ty + x 1 - - n x 2 ) ) ) = k + k 1 }
    ^ out
}

// (AGORA-2055) Is `f` a copy nurlc wrote with a registration in the panic journal? It holds
// that it may run under a `recover`, and is read so.
@ __tv_copy_journals LlFn f → b {
    ? && ! ( tv_env_copier ( string_data . f name ) ) ! ( string_starts_with . f name `__nurl_clone_` ) { ^ F } {}
    : ~ i k 0
    ~ < k ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks k ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            ? ( string_contains ( vec_at [String] ls j ) `call void @nurl_journal_push_drop2(` ) { ^ T } {}
            = j + j 1
        }
        = k + k 1
    }
    ^ F
}

// The method `f`, which copies an environment's captures, without the lines of its journal: what
// they hold is asked by __tv_copy_stops, and they do nothing else.
@ __tv_env_plain LlFn f → LlFn {
    : ~ ( Vec LlBlock ) nbs ( vec_new [LlBlock] )
    : ~ i k 0
    ~ < k ( vec_len [LlBlock] . f blocks ) {
        : LlBlock blk ( vec_at [LlBlock] . f blocks k )
        : ~ ( Vec String ) ls ( vec_new [String] )
        : ~ i j 0
        ~ < j ( vec_len [String] . blk lines ) {
            : String l ( vec_at [String] . blk lines j )
            : String t ( string_trim l )
            ? ! | | ( string_starts_with t `call void @nurl_journal_push_drop2(ptr %p` ) ( string_starts_with t `call void @nurl_journal_forget_slot(ptr %p` ) ( string_starts_with t `call void @nurl_journal_forget_slot(ptr %h` ) { ( vec_push [String] ls ( string_clone l ) ) } {}
            = j + j 1
        }
        ( vec_push [LlBlock] nbs @ LlBlock { ( string_clone . blk label ) ls } )
        = k + k 1
    }
    ^ @ LlFn { ( string_clone . f name ) ( vec_clone [String] . f params ) ( vec_clone [String] . f ptypes ) . f unread nbs ( vec_clone [String] . f slots ) }
}

// What the line `l`, a `getelementptr`, makes the address of: the type, the base and every index.
// (The base's own type, `T*` or `ptr`, says nothing more.)
@ __tv_address_of s l → String {
    : ( Vec String ) ps ( __tv_op_parts l + ( nurl_str_find l ` = getelementptr ` ) 17 )
    : ~ String o ( string_new )
    : ~ i k 0
    ~ < k ( vec_len [String] ps ) {
        : String p ( vec_at [String] ps k )
        // (an index with its blank: `i128 0` is not `i12 80`)
        ( string_push_str o ( string_data ? == k 1 ( ll_last_word ( string_data p ) ) p ) )
        ( string_push_char o 124 )
        = k + k 1
    }
    ^ o
}

// (AGORA-2051) Does `f` copy part by part what the runtime has made: the captures of a new
// environment (a method that copies them), or the elements of a new `Vec` (`nurl_vec_clone`, by
// a clone helper), and leave what is made so far to nobody where one copy panics? (AGORA-2055:
// each capture copied is in the panic journal, in its place, by the next call that may, and is
// till the last; the runtime holds the environment's block, and a `nurl_vec_clone_held` its Vec.)
@ __tv_copy_stops LlFn f LlMod m TvCtx ctx → b {
    : b env ( tv_env_copier ( string_data . f name ) )
    ? && ! env ! ( string_starts_with . f name `__nurl_clone_` ) { ^ F } {}
    ? && ! env != 0 ( __tv_clone_own_slice f m ctx ) { ^ F } {}
    ? && ! env ! ( __tv_copies_held f m ctx ) { ^ T } {}
    // (nurlc writes such a method with a journal in one block: the order of its lines is that of
    // a run, and what is in the journal at its one `ret` is known)
    ? && && env ( __tv_copy_journals f ) != 1 ( vec_len [LlBlock] . f blocks ) { ^ T } {}
    // (the places of the captures copied and in no slot of the journal, and their types)
    : ~ ( Vec String ) loose ( vec_new [String] )
    : ~ ( Vec String ) types ( vec_new [String] )
    // (…the address each register names, as a number, the same for the same one made again; and
    // the addresses in the journal)
    : ( HashMap String i ) place ( map_new [String i] )
    : ( HashMap String i ) known ( map_new [String i] )
    : ~ ( Vec i ) held ( vec_new [i] )
    // (the copies in a register alone, put nowhere yet)
    : ~ ( Vec String ) hand ( vec_new [String] )
    : ~ b over F
    : ~ i k 0
    ~ < k ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks k ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : s l ( string_data ( vec_at [String] ls j ) )
            : LlCall c ( ll_parse_call l )
            ? env {
                : LlStore st ( ll_parse_store l )
                // (nothing is written over a copy that the journal holds)
                ? != . st status 0 {
                    : i sp ? == . st status 1 ( ll_map_get place ( string_data . st ptr ) ) -1
                    ? | < sp 0 ( tv_vec_has_i held sp ) { ^ T } {}
                } {}
                = hand ( __tv_hand_after hand l ( string_data . st val ) )
                ? && == . st status 1 ( ll_is_reg ( string_data . st val ) ) {
                    ( vec_push [String] loose ( string_clone . st ptr ) )
                    ( vec_push [String] types ( string_clone . st ty ) )
                } {}
                : ~ i lse 0
                ? >= ( nurl_str_find l ` = getelementptr ` ) 0 {
                    ?? ( ll_lhs_reg ( slice_of_str l ) lse ) {
                        T d → {
                            : String key ( __tv_address_of l )
                            ? ! ( ll_map_has known ( string_data key ) ) { ( ll_map_set known ( string_data key ) ( map_len [String i] known ) ) } {}
                            ( ll_map_set place ( string_data d ) ( ll_map_get known ( string_data key ) ) )
                        }
                        F → {}
                    }
                } {}
                ? && ( nc_is . c callee `@nurl_journal_forget_slot` ) == 1 ( vec_len [String] . c raw_args ) {
                    = over T
                    // (one that was not registered: nothing to take out)
                    : i at ( ll_map_get place ( string_data ( ll_last_word ( string_data ( string_trim ( vec_at [String] . c raw_args 0 ) ) ) ) ) )
                    : ~ ( Vec i ) rest ( vec_new [i] )
                    : ~ i hi 0
                    ~ < hi ( vec_len [i] held ) { ? != at ( vec_at [i] held hi ) { ( vec_push [i] rest ( vec_at [i] held hi ) ) } {} = hi + hi 1 }
                    = held rest
                } {}
                // (nothing of a copy handed back stays in the journal)
                ? && ( string_starts_with ( string_trim ( vec_at [String] ls j ) ) `ret ` ) > ( vec_len [i] held ) 0 { ^ T } {}
                ? && ( nc_is . c callee `@nurl_journal_push_drop2` ) == 3 ( vec_len [String] . c raw_args ) {
                    : String at ( ll_last_word ( string_data ( string_trim ( vec_at [String] . c raw_args 0 ) ) ) )
                    : i n ( vec_len [String] loose )
                    ? && && > n 0 ( nc_is ( vec_at [String] loose - n 1 ) ( string_data at ) ) && ( string_ends_with ( vec_at [String] . c raw_args 1 ) ` null` ) ( __tv_jdrop_of m ctx ( vec_at [String] . c raw_args 2 ) ( string_data ( vec_at [String] types - n 1 ) ) ) {
                        : ?String _a ( vec_pop [String] loose )
                        : ?String _t ( vec_pop [String] types )
                        // (a place with no address made in the method: none that it takes out)
                        : i pl ( ll_map_get place ( string_data at ) )
                        // (…nor one held already: the runtime takes out one of the two)
                        ? || < pl 0 ( tv_vec_has_i held pl ) { ^ T } {}
                        ( vec_push [i] held pl )
                    } {
                        // (any other: a release of what is no new copy, or of one held already)
                        ^ T
                    }
                } {}
            } {}
            ? && . c is_call ! ( __tv_call_args_nopanic c ) {
                ? env { ? && ( __tv_can_panic ctx ( string_data . c callee ) ) | over > + ( vec_len [String] loose ) ( vec_len [String] hand ) 0 { ^ T } {} } {
                    ? && ( nc_is . c callee `@nurl_vec_clone` ) > ( vec_len [String] . c raw_args ) 1 {
                        ? ( __tv_can_panic ctx ( string_data ( ll_last_word ( string_data ( string_trim ( vec_at [String] . c raw_args 1 ) ) ) ) ) ) { ^ T } {}
                    } {}
                }
            } {}
            ? && env . c is_call {
                : ~ i rse 0
                ?? ( ll_lhs_reg ( slice_of_str l ) rse ) { T d → { ( vec_push [String] hand d ) } F → {} }
            } {}
            = j + j 1
        }
        = k + k 1
    }
    ^ F
}

// The registers of `hand`, each with a copy put nowhere yet, after the line `l`: one stored
// (`val`) is no longer, and one put into an aggregate is in its register.
@ __tv_hand_after ( Vec String ) hand s l s val → ( Vec String ) {
    : ~ ( Vec String ) out ( vec_new [String] )
    : ~ i k 0
    ~ < k ( vec_len [String] hand ) {
        : String h ( vec_at [String] hand k )
        ? ( nc_is h val ) {} {
            : String part ( __tv_cn_cat3 ` ` ( string_data h ) `,` )
            : ~ i e 0
            : String into ? && >= ( nurl_str_find l ` = insertvalue ` ) 0 >= ( nurl_str_find l ( string_data part ) ) 0
            ?? ( ll_lhs_reg ( slice_of_str l ) e ) { T d → d F → ( string_clone h ) }
            ( string_clone h )
            ( vec_push [String] out into )
        }
        = k + k 1
    }
    ^ out
}

// The number at the end of `l`, `getelementptr … %t, i32 0, i32 K`: a place in the environment that
// `%t` is; -1 for any other line.
@ __tv_env_field s l → i {
    : i at ( nurl_str_find l ` %t, i32 0, i32 ` )
    ? | < at 0 < ( nurl_str_find l `getelementptr ` ) 0 { ^ -1 } {}
    : s k ( nurl_str_slice l + at 16 - - ( nurl_str_len l ) at 16 )
    : i n ( nurl_str_len k )
    : ~ i j 0
    ~ < j n { ? ! ( ll_is_digit ( nurl_str_get k j ) ) { ^ -1 } {} = j + j 1 }
    ^ ? == n 0 -1 ( nurl_str_to_int k )
}

// The captures that the environment's destructor `name` releases, with the stages it goes on in
// (`musttail`): the number of each, and that of the flag it is released under, or -1, in turn.
@ __tv_env_released LlMod m TvCtx ctx s name → ( Vec i ) {
    : ~ ( Vec i ) out ( vec_new [i] )
    : ~ String at ( string_from name )
    : ~ i left 64
    ~ > left 0 {
        = left - left 1
        : ~ String next ( string_new )
        : i fi ( ll_map_get . ctx fn_ix ( string_data at ) )
        ? >= fi 0 {
            : LlFn f ( vec_at [LlFn] . m fns fi )
            // (the place of a flag, or its value, by its register; the label a flag guards)
            : ( HashMap String i ) flag ( map_new [String i] )
            : ( HashMap String i ) guard ( map_new [String i] )
            : ~ i b 0
            ~ < b ( vec_len [LlBlock] . f blocks ) {
                : LlBlock bk ( vec_at [LlBlock] . f blocks b )
                : i under ( ll_map_get guard ( string_data . bk label ) )
                : ( Vec String ) ls . bk lines
                : ~ i j 0
                ~ < j ( vec_len [String] ls ) {
                    : s l ( string_data ( vec_at [String] ls j ) )
                    : i k ( __tv_env_field l )
                    : b is_flag && < + j 1 ( vec_len [String] ls ) >= ( nurl_str_find ( string_data ( vec_at [String] ls + j 1 ) ) ` = load i1, ` ) 0
                    ? >= k 0 {
                        ? is_flag {
                            : ~ i e 0
                            ?? ( ll_lhs_reg ( slice_of_str ( string_data ( vec_at [String] ls + j 1 ) ) ) e ) { T d → { ( ll_map_set flag ( string_data d ) k ) } F → {} }
                        } {
                            ( vec_push [i] out k )
                            ( vec_push [i] out under )
                        }
                    } {}
                    ? >= ( nurl_str_find l `br i1 ` ) 0 {
                        : LlBrCond bc ( ll_br_cond l )
                        ? && . bc ok ( ll_map_has flag ( string_data . bc cond ) ) { ( ll_map_set guard ( string_data . bc t_lab ) ( ll_map_get flag ( string_data . bc cond ) ) ) } {}
                    } {}
                    ? >= ( nurl_str_find l `musttail call void @` ) 0 {
                        : LlCall c ( ll_parse_call l )
                        ? && . c is_call ( string_starts_with . c callee `@` ) { = next ( string_substr . c callee 1 - ( string_len . c callee ) 1 ) } {}
                    } {}
                    = j + j 1
                }
                = b + b 1
            }
        } {}
        ? == 0 ( string_len next ) { = left 0 } { = at next }
    }
    ^ out
}

// The flag beside capture `k` in `rel` (__tv_env_released); -1 for none, -2 for no such capture.
@ __tv_env_flag_of ( Vec i ) rel i k → i {
    : ~ i q 0
    ~ < q ( vec_len [i] rel ) {
        ? == k ( vec_at [i] rel q ) { ^ ( vec_at [i] rel + q 1 ) } {}
        = q + q 2
    }
    ^ -2
}

// Is capture `k` of the environment that `f`, a method of it, is given a closure?
@ __tv_env_closure LlFn f i k → b {
    : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks 0 ) lines
    ? == 0 ( vec_len [String] ls ) { ^ F } {}
    : String l ( string_trim ( vec_at [String] ls 0 ) )
    : i at ( nurl_str_find ( string_data l ) ` to { ` )
    ? | < at 0 ! ( string_ends_with l `*` ) { ^ F } {}
    : ( Vec String ) fs ( __tv_struct_fields ( string_substr l + at 4 - - ( string_len l ) at 5 ) )
    ^ && < k ( vec_len [String] fs ) ( _tg_is_closure ( string_data ( tg_norm ( string_data ( vec_at [String] fs k ) ) ) ) )
}

// What is wrong with `f`, a method that makes the copies of an environment's captures in place,
// of its block's bytes: `` where the copy of each goes to the place its value was read from, once,
// and what the environment's destructor releases is copied, or marked as not there.
@ __tv_env_copied LlFn f LlMod m TvCtx ctx → s {
    // (by register: the capture a place, a value or its environment is of)
    : ( HashMap String i ) of ( map_new [String i] )
    : ~ ( Vec String ) hand ( vec_new [String] )
    : ( Vec i ) done ( vec_new [i] )
    // (an environment knows where it is, for its captures' marks: at place `other`, read there as
    // where the other one is, to be written as where this one is. The marks let down in that, and
    // by its registers the places of them)
    : ( Vec i ) down ( vec_new [i] )
    : ( HashMap String i ) marks ( map_new [String i] )
    : ~ i other -1
    : ~ b self F
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : s l ( string_data ( vec_at [String] ls j ) )
            : ~ i e 0
            : String d ?? ( ll_lhs_reg ( slice_of_str l ) e ) { T r → r F → ( string_new ) }
            : i k ( __tv_env_field l )
            ? && >= k 0 > ( string_len d ) 0 { ( ll_map_set of ( string_data d ) k ) } {
                : LlStore st ( ll_parse_store l )
                ? != . st status 0 {
                    : i to ( ll_map_get of ( string_data . st ptr ) )
                    : i from ( ll_map_get of ( string_data . st val ) )
                    ? ( tv_vec_has_s hand ( string_data . st val ) ) {
                        ? || || != . st status 1 < to 0 | != to from ( tv_vec_has_i done to ) { ^ `the copy of a capture that is not put in its own place` } {}
                        ( vec_push [i] done to )
                        : ( Vec String ) rest ( vec_new [String] )
                        : ~ i h 0
                        ~ < h ( vec_len [String] hand ) {
                            ? ! ( string_eq ( vec_at [String] hand h ) . st val ) { ( vec_push [String] rest ( string_clone ( vec_at [String] hand h ) ) ) } {}
                            = h + h 1
                        }
                        = hand rest
                    } {
                        // (a flag let down where the captures were: what it is of stays there)
                        : i mk ( ll_map_get marks ( string_data . st ptr ) )
                        ? ( nc_is . st ty `i1` ) {
                            ? | < mk 0 ! | ( nc_is . st val `0` ) ( nc_is . st val `false` ) { ^ `a flag of no capture's written` } {}
                            ( vec_push [i] down mk )
                        } {
                            ? && >= to 0 == to other { = self ( nc_is . st val ( string_data ( vec_at [String] . f params 0 ) ) ) } {
                                ? >= to 0 { ^ `a capture written over with what is no copy of it` } {}
                            }
                        }
                    }
                } {
                    : LlCall c ( ll_parse_call l )
                    ? . c is_call {
                        // (what the call is given: the value of a capture, or its environment)
                        : ~ i from -1
                        : ~ i a 0
                        ~ < a ( vec_len [String] . c raw_args ) {
                            : i x ( ll_map_get of ( string_data ( ll_last_word ( string_data ( string_trim ( vec_at [String] . c raw_args a ) ) ) ) ) )
                            ? >= x 0 { = from x } {}
                            = a + a 1
                        }
                        ? > ( string_len d ) 0 {
                            ? < from 0 { ^ `a copy of what is no capture` } {}
                            ( ll_map_set of ( string_data d ) from )
                            ( vec_push [String] hand ( string_clone d ) )
                        } {
                            ? ( nc_is . c callee `@nurl_closure_adopt_in` ) {
                                ? | < from 0 ( tv_vec_has_i done from ) { ^ `the copy of a capture that is not put in its own place` } {}
                                ( vec_push [i] done from )
                            } {}
                        }
                    } {
                        ? > ( string_len d ) 0 {
                            // (a value read, taken apart or put together again: of the capture
                            // that its last operand's is; a copy put in one is in that)
                            : LlInsert in ( ll_insertvalue l )
                            ? . in ok {
                                : i x ( ll_map_get of ( string_data . in elt_reg ) )
                                : i y ( ll_map_get of ( string_data . in base_reg ) )
                                ? && && >= x 0 >= y 0 != x y { ^ `the copy of a capture that is not put in its own place` } {}
                                ? | >= x 0 >= y 0 { ( ll_map_set of ( string_data d ) ? >= x 0 x y ) } {}
                                : i nh ( vec_len [String] hand )
                                : ~ i h 0
                                ~ < h nh {
                                    ? ( string_eq ( vec_at [String] hand h ) . in elt_reg ) { ( vec_set [String] hand h ( string_clone d ) ) } {}
                                    = h + h 1
                                }
                            } {
                                : i x ( __tv_env_operand of l )
                                ? && >= x 0 >= ( nurl_str_find l ` = bitcast i8* ` ) 0 { = other x } {}
                                ? && && >= other 0 >= ( nurl_str_find l ` = getelementptr ` ) 0 == other ( ll_map_get of ( string_data ( __tv_gep_base l ) ) ) {
                                    // (a place in the other environment: a mark of its captures)
                                    : String t ( string_from l )
                                    : i at ( nurl_str_find l `, i32 0, i32 ` )
                                    : i mk ? < at 0 -1 ( _tv_parse_uint ( string_data ( string_trim ( string_substr t + at 13 - - ( string_len t ) at 13 ) ) ) )
                                    ? >= mk 0 { ( ll_map_set marks ( string_data d ) mk ) } {}
                                } {
                                    ? >= x 0 { ( ll_map_set of ( string_data d ) x ) } {}
                                }
                            }
                        } {}
                    }
                }
            }
            = j + j 1
        }
        = b + b 1
    }
    ? > ( vec_len [String] hand ) 0 { ^ `the copy of a capture that is not put in its own place` } {}
    ? && >= other 0 ! self { ^ `the mark of a capture given away, left in the other environment` } {}
    // (`__cenv_clone.F` is of an environment that `__cenv_drop.F` releases, `__cenv_oclone.F` of one
    // that owns all it captured, `__cenv_odrop.F`. `__cenv_adopt.F` makes the second of the first:
    // what only that releases was another's; and a closure in it has the same done to its own)
    : b plain ( string_starts_with . f name `__cenv_clone.` )
    : b adopt ( string_starts_with . f name `__cenv_adopt.` )
    : i cut ? | plain adopt 13 14
    : String fn ( string_substr . f name cut - ( string_len . f name ) cut )
    : ( Vec i ) rel ( __tv_env_released m ctx ( string_data ( __tv_cn_cat3 ? plain `__cenv_drop.` `__cenv_odrop.` ( string_data fn ) `` ) ) )
    : ( Vec i ) had ? adopt ( __tv_env_released m ctx ( string_data ( __tv_cn_cat3 `__cenv_drop.` ( string_data fn ) `` ) ) ) ( vec_new [i] )
    // (one released under a flag may stay the other's, where that flag is let down; not one
    // copied as well, which nobody would release there)
    : ~ i q 0
    ~ < q ( vec_len [i] rel ) {
        : i k ( vec_at [i] rel q )
        : i fl ( vec_at [i] rel + q 1 )
        : b moved && >= fl 0 ( tv_vec_has_i down fl )
        : b new ( tv_vec_has_i done k )
        ? && moved new { ^ `a capture copied, and given away by the other environment` } {}
        ? && && ! moved ! new | == -2 ( __tv_env_flag_of had k ) ( __tv_env_closure f k ) { ^ `a capture that both environments release` } {}
        = q + q 2
    }
    ^ ``
}

// The capture that the last register the line `l` names, but for its own, is of; -1 for none.
@ __tv_env_operand ( HashMap String i ) of s l → i {
    : ( Vec String ) ws ( string_split ( string_trim ( string_from l ) ) ` ` )
    : ~ i out -1
    : ~ i k 2
    ~ < k ( vec_len [String] ws ) {
        : String w ( vec_at [String] ws k )
        : i n ( string_len w )
        : String bare ? && > n 1 ( string_ends_with w `,` ) ( string_substr w 0 - n 1 ) ( string_clone w )
        : i x ( ll_map_get of ( string_data bare ) )
        ? >= x 0 { = out x } {}
        = k + k 1
    }
    ^ out
}

// The answer for a helper read off its body: one block that does nothing to an owner of its own.
@ __tv_res_one s name → TvFnRes {
    : ( Vec TvBlock ) one ( vec_new [TvBlock] )
    ( vec_push [TvBlock] one @ TvBlock { ( vec_new [TvOp] ) ( vec_new [i] ) T } )
    : ( Vec TvAbs ) inv ( vec_new [TvAbs] )
    ( vec_push [TvAbs] inv @ TvAbs { ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) 0 ( vec_new [b] ) } )
    ^ @ TvFnRes { ( string_from name ) 0 ( string_new ) F 0 one inv ( vec_new [i] ) ( vec_new [( Vec i )] ) ( vec_new [String] ) }
}

// Is `f`, `__nurl_cloneslot_P`, the copy of a payload of the type its call says, by a helper that is
// known to copy one?
@ __tv_cloneslot_any LlFn f LlMod m TvCtx ctx → b {
    : String ty ( __tv_cloneslot_ty f )
    : ~ String callee ( string_new )
    ^ && && > ( string_len ty ) 0 ( __tv_cloneslot_form f m ctx ty callee ) ( __tv_fresh_of_arg0 ctx ( string_data callee ) )
}

// Is `name` a conditional copy, `__nurl_cloneif_T` or its like, of a T whose copy,
// `__nurl_clone_T`, is known to be the caller's own? Of any other the walk is asked, as ever: what
// the helper hands back is then not known to be a copy.
@ __tv_cloneif_known TvCtx ctx String name → b {
    ? ! ( string_starts_with name `__nurl_cloneif` ) { ^ F } {}
    : i at ( th_stem ( string_data name ) )
    : String cl ( string_from `__nurl_clone_` )
    ( string_push_str cl ( string_data ( string_substr name at - ( string_len name ) at ) ) )
    ^ ( ll_map_has . ctx ret_fresh ( string_data cl ) )
}

// Is `f`, `__nurl_cloneptr_T`, the body nurlc writes: the value at its parameter, its copy by T's
// own clone helper, put back there?
@ __tv_cloneptr_form LlFn f LlMod m → b {
    ? | != 1 ( vec_len [String] . f params ) != 1 ( vec_len [LlBlock] . f blocks ) { ^ F } {}
    : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks 0 ) lines
    : i n ( vec_len [String] ls )
    ? < n 5 { ^ F } {}
    : String nm ( string_substr . f name 16 - ( string_len . f name ) 16 )
    : String l0 ( tv_no_blanks ( string_data ( vec_at [String] ls 0 ) ) )
    : s head `%t=bitcasti8*%pto`
    ? | ! ( string_starts_with l0 head ) ! ( string_ends_with l0 `*` ) { ^ F } {}
    // (the type as it is written, its blanks kept: a wide one's fields are asked for by it)
    : String raw ( string_trim ( vec_at [String] ls 0 ) )
    : i at ( nurl_str_find ( string_data raw ) ` to ` )
    : String ty ( string_substr raw + at 4 - - ( string_len raw ) at 5 )
    : i k ( __tv_whole_load m ls 1 `%v` ( string_data ty ) `%t` 0 )
    ? != k - n 3 { ^ F } {}
    : String call ( __tv_cn_cat3 `%c = call ` ( string_data ty ) ` @__nurl_clone_` )
    ( string_push_str call ( string_data nm ) )
    ( string_push_str call `(` )
    ( string_push_str call ( string_data ty ) )
    ( string_push_str call ` %v)` )
    : String put ( __tv_cn_cat3 `store ` ( string_data ty ) ` %c, ` )
    ( string_push_str put ( string_data ty ) )
    ( string_push_str put `* %t` )
    : String got ( tv_no_blanks ( string_data ( vec_at [String] ls + k 1 ) ) )
    : String want ( tv_no_blanks ( string_data put ) )
    ? ! ( string_eq ( tv_no_blanks ( string_data ( vec_at [String] ls k ) ) ) ( tv_no_blanks ( string_data call ) ) ) { ^ F } {}
    ? ! ( string_starts_with got ( string_data want ) ) { ^ F } {}
    : String tail ( string_substr got ( string_len want ) - ( string_len got ) ( string_len want ) )
    ^ && | == 0 ( string_len tail ) ( string_starts_with tail `,align` ) ( nc_is ( string_trim ( vec_at [String] ls + k 2 ) ) `ret void` )
}

// Does `f` name a function `@__tv.…`? Such a name is this checker's own (`__tv_slice_norm`
// writes calls of one, and they are taken for what they are read as), never a program's.
// Does the entry block of `f` store its parameter `pn` somewhere?
@ __tv_stored_in LlFn f String pn → b {
    : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks 0 ) lines
    : ~ i j 0
    ~ < j ( vec_len [String] ls ) {
        : LlStore st ( ll_parse_store ( string_data ( vec_at [String] ls j ) ) )
        ? && == . st status 1 ( string_eq . st val pn ) { ^ T } {}
        = j + j 1
    }
    ^ F
}

// (AGORA-2130) `f`, whose panic journal nobody reads (it runs under no `recover`), without the slots
// that are the journal's alone: each given values, registered and taken out, and never read, never
// released, its address nowhere else. What is put in one is a copy that no line of the function
// sees, and the value is its register's yet. The flags of such slots go with them. None where `f`
// has no such slot.
@ __tv_unread_norm LlFn f → ?LlFn {
    : i nb ( vec_len [LlBlock] . f blocks )
    // (the allocas that a registration names, 1 the slot's and 2 the flag's; 0 one that any other
    // line names too)
    : ( HashMap String i ) is ( map_new [String i] )
    : ~ i b 0
    ~ < b nb {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : String l ( vec_at [String] ls j )
            ? ( string_contains l `call void @nurl_journal_push_drop2(` ) {
                : LlCall c ( ll_parse_call ( string_data l ) )
                ? && . c is_call == 3 ( vec_len [String] . c raw_args ) {
                    : String sl ( ll_last_word ( string_data ( string_trim ( vec_at [String] . c raw_args 0 ) ) ) )
                    : String fl ( ll_last_word ( string_data ( string_trim ( vec_at [String] . c raw_args 1 ) ) ) )
                    ( ll_map_set is ( string_data sl ) 1 )
                    ? ( ll_is_reg ( string_data fl ) ) { ( ll_map_set is ( string_data fl ) 2 ) } {}
                } {}
            } {}
            = j + j 1
        }
        = b + b 1
    }
    ? == 0 ( map_len [String i] is ) { ^ @ ?LlFn { F } } {}
    : ( HashMap String i ) copies ( tj_copies f )
    // (one that is no alloca of `f`'s own is the caller's place, or another's: what is stored there
    // is handed on)
    : ( HashMap String i ) local ( map_new [String i] )
    = b 0
    ~ < b nb {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : LlAlloca pa ( ll_parse_alloca ( string_data ( vec_at [String] ls j ) ) )
            ? == . pa status 1 { ( ll_map_set local ( string_data . pa reg ) 1 ) } {}
            = j + j 1
        }
        = b + b 1
    }
    : ( Vec String ) named ( map_keys [String i] is )
    : ~ i q 0
    ~ < q ( vec_len [String] named ) {
        : s w ( string_data ( vec_at [String] named q ) )
        // (nor is one that has a value which no other line holds: it owns that, AGORA-2211)
        ? | ! ( ll_map_has local w ) && == 1 ( ll_map_get is w ) ! ( ll_map_has copies w ) { ( ll_map_set is w 0 ) } {}
        = q + q 1
    }
    // (each other line that names one: a flag is a slot's own, so one that is read keeps its slot)
    = b 0
    ~ < b nb {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : s l ( string_data ( vec_at [String] ls j ) )
            : i own ( __tv_unread_line l is )
            ? == own 0 {
                : ( Vec String ) rs ( vec_new [String] )
                ( ll_find_regs l rs )
                : ~ i k 0
                ~ < k ( vec_len [String] rs ) {
                    ? ( ll_map_has is ( string_data ( vec_at [String] rs k ) ) ) { ( ll_map_set is ( string_data ( vec_at [String] rs k ) ) 0 ) } {}
                    = k + k 1
                }
            } {}
            = j + j 1
        }
        = b + b 1
    }
    // (a slot whose flag is asked elsewhere stays, and the flag of a slot that does)
    : ~ b more T
    ~ more {
        = more F
        = b 0
        ~ < b nb {
            : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
            : ~ i j 0
            ~ < j ( vec_len [String] ls ) {
                ? ( string_contains ( vec_at [String] ls j ) `call void @nurl_journal_push_drop2(` ) {
                    : LlCall c ( ll_parse_call ( string_data ( vec_at [String] ls j ) ) )
                    ? && . c is_call == 3 ( vec_len [String] . c raw_args ) {
                        : String sl ( ll_last_word ( string_data ( string_trim ( vec_at [String] . c raw_args 0 ) ) ) )
                        : String fl ( ll_last_word ( string_data ( string_trim ( vec_at [String] . c raw_args 1 ) ) ) )
                        : b sgone > ( ll_map_get is ( string_data sl ) ) 0
                        : b fgone || ! ( ll_is_reg ( string_data fl ) ) > ( ll_map_get is ( string_data fl ) ) 0
                        ? && sgone ! fgone { ( ll_map_set is ( string_data sl ) 0 ) = more T } {}
                        ? && && fgone ! sgone ( ll_is_reg ( string_data fl ) ) { ( ll_map_set is ( string_data fl ) 0 ) = more T } {}
                    } {}
                } {}
                = j + j 1
            }
            = b + b 1
        }
    }
    : ~ ( Vec LlBlock ) nbs ( vec_new [LlBlock] )
    : ~ b any F
    = b 0
    ~ < b nb {
        : LlBlock blk ( vec_at [LlBlock] . f blocks b )
        : ( Vec String ) ls . blk lines
        : ~ ( Vec String ) out ( vec_new [String] )
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : String l ( vec_at [String] ls j )
            // (its alloca too: a slot no line names is none)
            ? > ( __tv_unread_line ( string_data l ) is ) 0 { = any T } { ( vec_push [String] out ( string_clone l ) ) }
            = j + j 1
        }
        ( vec_push [LlBlock] nbs @ LlBlock { ( string_clone . blk label ) out } )
        = b + b 1
    }
    ? ! any { ^ @ ?LlFn { F } } {}
    ^ @ ?LlFn { T @ LlFn { ( string_clone . f name ) ( vec_clone [String] . f params ) ( vec_clone [String] . f ptypes ) . f unread nbs ( vec_clone [String] . f slots ) } }
}

// (__tv_unread_norm) Is the line `l` the alloca of one of `is`, a store into it (of a value, of a
// constant into a flag), its registration or its end? 1 where it is and the slot still stands for
// one; 0 for any other line that names one, or one that stands for none; -1 for one that names none.
@ __tv_unread_line s l ( HashMap String i ) is → i {
    : LlAlloca pa ( ll_parse_alloca l )
    ? == . pa status 1 { ^ ? ( ll_map_has is ( string_data . pa reg ) ) ? > ( ll_map_get is ( string_data . pa reg ) ) 0 1 0 -1 } {}
    : LlStore st ( ll_parse_store l )
    ? != . st status 0 {
        : i k ? == . st status 1 ( ll_map_get is ( string_data . st ptr ) ) -1
        // (its own address stored somewhere is another use of it)
        ? ( ll_map_has is ( string_data . st val ) ) { ^ 0 } {}
        ? < k 0 { ^ -1 } {}
        ^ ? | == k 1 && == k 2 ! ( ll_is_reg ( string_data . st val ) ) 1 0
    } {}
    ? >= ( nurl_str_find l `call void @nurl_journal_` ) 0 {
        : LlCall c ( ll_parse_call l )
        : i na ? . c is_call ( vec_len [String] . c raw_args ) 0
        ? && > na 0 | ( nc_is . c callee `@nurl_journal_push_drop2` ) ( nc_is . c callee `@nurl_journal_forget_slot` ) {
            : i k ( ll_map_get is ( string_data ( ll_last_word ( string_data ( string_trim ( vec_at [String] . c raw_args 0 ) ) ) ) ) )
            ^ ? < k 0 -1 ? == k 1 1 0
        } {}
    } {}
    ^ ? ( __tv_names_one l is ) 0 -1
}

@ __tv_names_one s l ( HashMap String i ) is → b {
    : ( Vec String ) rs ( vec_new [String] )
    ( ll_find_regs l rs )
    : ~ i k 0
    ~ < k ( vec_len [String] rs ) {
        ? ( ll_map_has is ( string_data ( vec_at [String] rs k ) ) ) { ^ T } {}
        = k + k 1
    }
    ^ F
}

// (AGORA-1534) The lines of `f` that release a call's result but for the field read out of it:
//   %v = call T @mk(…)
//   %x = extractvalue T %v, k
//   call void @__nurl_fn.drop__T.but<k>.if(i1 C, T %v)
// With `C` false nothing is released: the line is none. With `C` true, and `%v` a new value that
// these three lines alone name, all of it is gone but `%x`, which is read as what the call makes.
// Any other such line stays, and has no answer. A call that does nothing (__tv_is_no_call) goes too. (The bodies of `drop__T.but<k>` and of its `.if`
// are asked for on their own: every part but the k-th.) None where `f` has no such line.
@ __tv_but_norm LlFn f LlMod m TvCtx ctx b journal → ?LlFn {
    : i nb ( vec_len [LlBlock] . f blocks )
    : ~ b any F
    : ~ i bi 0
    ~ && ! any < bi nb {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks bi ) lines
        : ~ i j 0
        ~ && ! any < j ( vec_len [String] ls ) {
            = any || ( __tv_is_drop_but ( vec_at [String] ls j ) ) ( __tv_is_no_call ( vec_at [String] ls j ) )
            = j + j 1
        }
        = bi + bi 1
    }
    ? ! any { ^ @ ?LlFn { F } } {}
    : ~ ( Vec LlBlock ) nbs ( vec_new [LlBlock] )
    = bi 0
    ~ < bi nb {
        : LlBlock blk ( vec_at [LlBlock] . f blocks bi )
        : ( Vec String ) ls . blk lines
        : ~ ( Vec String ) out ( vec_new [String] )
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : String l ( vec_at [String] ls j )
            : ~ b gone ( __tv_is_no_call l )
            ? && ! gone ( __tv_is_drop_but l ) {
                : LlCall c ( ll_parse_call ( string_data l ) )
                : i at ( nurl_str_find ( string_data . c callee ) `.but` )
                : i na ( vec_len [String] . c raw_args )
                ? && && . c is_call > at 0 && == na 2 ( string_ends_with . c callee `.if` ) {
                    : String base ( string_substr . c callee 1 - at 1 )
                    : i k ( _tv_parse_uint ( string_data ( string_substr . c callee + at 4 - - ( string_len . c callee ) at 7 ) ) )
                    : String v ( ll_last_word ( string_data ( vec_at [String] . c raw_args 1 ) ) )
                    : String a1 ( string_trim ( vec_at [String] . c raw_args 1 ) )
                    : String ty ( string_trim ( string_substr a1 0 - ( string_len a1 ) ( string_len v ) ) )
                    : String cond ( ll_last_word ( string_data ( vec_at [String] . c raw_args 0 ) ) )
                    ? && >= k 0 ( _tg_is_dtor ctx m ( string_data base ) ( string_data ( tg_norm ( string_data ty ) ) ) ) {
                        ? | ( nc_is cond `false` ) ( nc_is cond `0` ) { = gone T } {
                            ? && | ( nc_is cond `true` ) ( nc_is cond `1` ) ! && journal ( __tv_can_panic ctx ( string_data . c callee ) ) {
                                = gone ( __tv_field_of_new f m ctx out ( string_data v ) ty k )
                            } {}
                        }
                    } {}
                } {}
            } {}
            ? ! gone { ( vec_push [String] out ( string_clone l ) ) } {}
            = j + j 1
        }
        ( vec_push [LlBlock] nbs @ LlBlock { ( string_clone . blk label ) out } )
        = bi + bi 1
    }
    ^ @ ?LlFn { T @ LlFn { ( string_clone . f name ) ( vec_clone [String] . f params ) ( vec_clone [String] . f ptypes ) . f unread nbs ( vec_clone [String] . f slots ) } }
}

// (AGORA-2134) Is the pointer `a` (an argument, its type first) the address of a global, or of a
// place in one, however it is cast?
@ __tv_static_addr TvPtrInfo pi String a i depth → b {
    : String t ( string_trim a )
    ? | ( string_ends_with t `)` ) ( string_contains t ` @` ) {
        ^ && ( string_contains t `@` ) | ( string_contains t ` getelementptr ` ) | ( string_contains t ` bitcast ` ) ( string_starts_with ( ll_last_word ( string_data t ) ) `@` )
    } {}
    : i di ( ll_map_get . pi def_idx ( string_data ( ll_last_word ( string_data t ) ) ) )
    ? | < di 0 > depth 16 { ^ F } {}
    : String d ( vec_at [String] . pi def_rhs di )
    ? ( string_starts_with d `bitcast ` ) {
        : i to ( nurl_str_find ( string_data d ) ` to ` )
        ^ && > to 8 ( __tv_static_addr pi ( string_substr d 8 - to 8 ) + depth 1 )
    } {}
    ? ! ( string_starts_with d `getelementptr ` ) { ^ F } {}
    : ( Slice u ) s ( slice_of_str ( string_data d ) )
    : ( Vec String ) ws ( ll_split_top s 14 ( slice_len [u] s ) )
    ^ && > ( vec_len [String] ws ) 1 ( __tv_static_addr pi ( string_clone ( vec_at [String] ws 1 ) ) + depth 1 )
}

// (AGORA-2137) Is the line a call that its constant flag makes do nothing: a release of a value's
// parts (`@__glueif_T(i1 false, ptr %p)`, whose body is asked for on its own), or of what was in
// a place (`@__nurl_rawdrop.<n>`), or the taking of an element out of its Vec (the runtime's
// `nurl_vec_slot_take_if`, which returns at once)?
@ __tv_is_no_call String l → b {
    ? ! ( string_starts_with l `  call void @` ) { ^ F } {}
    ? ! || ( string_starts_with l `  call void @__glueif_` ) || ( string_starts_with l `  call void @nurl_vec_slot_take_if(` ) ( string_starts_with l `  call void @__nurl_rawdrop.` ) { ^ F } {}
    : LlCall c ( ll_parse_call ( string_data l ) )
    ? || ! . c is_call == 0 ( vec_len [String] . c raw_args ) { ^ F } {}
    : String a ( string_trim ( vec_at [String] . c raw_args 0 ) )
    ^ && ( string_starts_with a `i1 ` ) ( nc_is ( ll_last_word ( string_data a ) ) `false` )
}

// (__tv_but_norm) The last two lines of `out` made one, `%x = call U @mk(…)`, where they are the
// call that makes the new `ty` `v` and the reading of its field `k`, of type U, and only they and
// the release name it.
@ __tv_field_of_new LlFn f LlMod m TvCtx ctx inout ( Vec String ) out s v String ty i k → b {
    : i n ( vec_len [String] out )
    ? | < n 2 != 3 ( __tv_lines_naming f v ) { ^ F } {}
    : String lx ( string_trim ( vec_at [String] out - n 1 ) )
    : String lv ( string_trim ( vec_at [String] out - n 2 ) )
    : ~ i ex 0
    : String x ?? ( ll_lhs_reg ( slice_of_str ( string_data lx ) ) ex ) { T d → d F → ( string_new ) }
    : ~ i ev 0
    ? ?? ( ll_lhs_reg ( slice_of_str ( string_data lv ) ) ev ) { T d → ! ( nc_is d v ) F → T } { ^ F } {}
    // `%x = extractvalue T %v, k`
    : String want ( __tv_cn_cat4 ( string_data x ) ` = extractvalue ` ( string_data ty ) ` ` )
    ( string_push_str want v )
    ( string_push_str want `, ` )
    ( string_push_int want k )
    ? | == 0 ( string_len x ) ! ( string_eq ( tv_no_blanks ( string_data lx ) ) ( tv_no_blanks ( string_data want ) ) ) { ^ F } {}
    // `%v = call T @mk(…)`, its caller's own on every call
    : String rhs ( string_trim ( string_substr lv ev - ( string_len lv ) ev ) )
    : String head ( __tv_cn_cat3 `call ` ( string_data ty ) ` @` )
    ? | ! ( string_starts_with rhs ( string_data head ) ) ! ( __tv_ret_strict ctx ( string_data rhs ) ) { ^ F } {}
    : ( Vec String ) fs ( __tv_named_fields m ( string_data ty ) )
    ? >= k ( vec_len [String] fs ) { ^ F } {}
    : String nl ( __tv_cn_cat4 `  ` ( string_data x ) ` = call ` ( string_data ( string_trim ( vec_at [String] fs k ) ) ) )
    ( string_push_str nl ` @` )
    ( string_push_str nl ( string_data ( string_substr rhs ( string_len head ) - ( string_len rhs ) ( string_len head ) ) ) )
    : ?String _x ( vec_pop [String] out )
    : ?String _v ( vec_pop [String] out )
    ( vec_push [String] out nl )
    ^ T
}

// Is the line `ls` a conditional copy whose condition is false there: one that copies nothing, and
// so runs no code of the program's that may panic? (`bools`: the registers with a known answer)
@ __tv_clone_not_run s ls ( HashMap String i ) bools → b {
    : LlClone c ( ll_cloneif ls F )
    ? != . c status 1 { ^ F } {}
    ^ | | ( nc_is . c cond `false` ) ( nc_is . c cond `0` ) == 0 ( ll_map_get bools ( string_data . c cond ) )
}

// Does the summary of the function `fkey` say that it takes parameter `pi`, to release or hand on?
@ __tv_param_sunk TvCtx ctx s fkey i pi → b {
    : i si ( ll_map_get . ctx sink_of fkey )
    // (not one it only keeps a view of, `keeps=`: that stays its caller's)
    ^ && && >= si 0 ( tv_vec_has_i ( vec_at [( Vec i )] . ctx sink_idxs si ) pi ) ! ( tv_vec_has_i ( vec_at [( Vec i )] . ctx keep_idxs si ) pi )
}

@ __tv_names_own LlFn f → b {
    : ~ i k 0
    ~ < k ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks k ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            ? ( string_contains ( vec_at [String] ls j ) `@__tv.` ) { ^ T } {}
            = j + j 1
        }
        = k + k 1
    }
    ^ F
}

// `f`'s answer. Where a name's question was written out (`took`, tv_take.nu), a run may not come to each of its
// ways: what goes wrong on one is no fault shown, and the function has no answer.
@ __tv_told_twice LlFn f LlMod m TvCtx ctx b journal b took → TvFnRes {
    : TvFnRes r ( __tv_check_cases f m ctx journal )
    ? || ! took != . r status 2 { ^ r } {}
    : String why ( string_from `a field's old value taken over, or not: ` )
    ( string_push_str why ( string_data . r reason ) )
    ^ ( __tv_res_unsup ( string_data . f name ) ( string_data why ) )
}

@ tv_check_fn LlFn f000 LlMod m TvCtx ctx b journal → TvFnRes {
    ? ( __tv_own_runtime m ) { ^ ( __tv_res_unsup ( string_data . f000 name ) `a module that defines a function of the runtime's` ) } {}
    ? ( __tv_names_own f000 ) { ^ ( __tv_res_unsup ( string_data . f000 name ) `a call of a name that is the checker's own` ) } {}
    // (AGORA-2107) the runtime calls these by their address: each capture's copy is in its place
    ? ( tv_env_copier ( string_data . f000 name ) ) {
        : s why ( __tv_env_copied f000 m ctx )
        ? != 0 ( nurl_str_len why ) { ^ ( __tv_res_unsup ( string_data . f000 name ) why ) } {}
    } {}
    // (is it a helper read off its body? What the walk says of one is asked first: its graph says
    // more. Where the walk has no answer, the body is one)
    : ~ b by_form F
    ? ( string_starts_with . f000 name `__nurl_cloneptr_` ) {
        ? ! ( __tv_cloneptr_form f000 m ) {
            ^ ( __tv_res_unsup ( string_data . f000 name ) `a helper of nurlc's with another body than the one its name stands for` )
        } {}
        // (the element's copy put back over it, where that is known to be one)
        : String cl ( __tv_cn_cat3 `__nurl_clone_` ( string_data ( string_substr . f000 name 16 - ( string_len . f000 name ) 16 ) ) `` )
        = by_form ( __tv_fresh_of_arg0 ctx ( string_data cl ) )
    } {}
    // (AGORA-2107) a helper that its callers know by its name
    : i th ( th_check f000 m ctx )
    ? == th 2 { ^ ( __tv_res_unsup ( string_data . f000 name ) `a helper of nurlc's with another body than the one its name stands for` ) } {}
    // (AGORA-2051) the copy of an enum's payload, and of an enum: read off their bodies
    : b slot ( string_starts_with . f000 name `__nurl_cloneslot_` )
    ? && slot ! ( __tv_cloneslot_any f000 m ctx ) { ^ ( __tv_res_unsup ( string_data . f000 name ) `a helper of nurlc's with another body than the one its name stands for` ) } {}
    : b enum | slot && && ( ll_map_has . ctx clone_ok ( string_data . f000 name ) ) == 1 ( vec_len [String] . f000 ptypes ) ( ll_map_has . ctx enum_ty ( string_data ( tg_norm ( string_data ( string_trim ( vec_at [String] . f000 ptypes 0 ) ) ) ) ) )
    ? && && enum journal ( __tv_copy_stops f000 m ctx ) { ^ ( __tv_res_unsup ( string_data . f000 name ) `a copy the runtime makes, lost where that of a part of it panics` ) } {}
    // (the copy, or the value as it is: its caller reads the call as that)
    ? | enum && == th 1 ( __tv_cloneif_known ctx . f000 name ) { = by_form T } {}
    // (AGORA-2024: what no run reaches is not asked about. Not where the core IR protects a
    // temporary or a binding of the function: such a one is known by how many calls, or how
    // many `if`s, the function has, and one gone would switch its protection off)
    : LlFn f01 ?? ( tv_live f000 ) {
        T g → ? ( __td_unprotected m ctx ( string_data . f000 name ) ) g f000
        F → f000
    }
    : LlFn f02 ?? ( __tv_but_norm f01 m ctx journal ) { T g → g F → f01 }
    // (AGORA-2241) a name that takes over what a field it looks at had
    : i vt ? ( tk_asks f02 ) ( ll_map_get . ctx fn_ix `__nurl_view_take` ) -1
    : ?LlFn asked ? && >= vt 0 == 1 ( th_check ( vec_at [LlFn] . m fns ? < vt 0 0 vt ) m ctx ) ( tk_norm m f02 ) @ ?LlFn { F }
    : b took ?? asked { T _g → T F → F }
    : LlFn f07 ?? asked { T g → g F → f02 }
    : LlFn f03 ?? ? journal @ ?LlFn { F } ( __tv_unread_norm f07 ) { T g → g F → f07 }
    // (AGORA-2238) the registration of what has nothing to release
    : LlFn f06 ?? ? && journal ( tz_any f03 F ) ( tz_norm ctx m f03 F ( tj_own_envs f03 \ s c → b { ^ ( __tv_ret_strict ctx c ) } ) ) @ ?LlFn { F } { T g → g F → f03 }
    : LlFn f05 ?? ( tow_same_flag m f06 ) { T g → g F → f06 }
    // (AGORA-2156) a handle's destructor that lets its block go takes the handle over
    : LlFn f04 ?? ( tb_norm f05 m ctx ) { T g → g F → f05 }
    // (AGORA-2172) a value put into memory where another was taken out goes with the place
    : i has ( tp_marks m ctx f04 )
    // (what a slot read with nothing in it is, is asked before: a load that takes a value out is read as
    // the making of one)
    : s unset ? == 1 % has 2 ( ti_unset f04 m ) ``
    : LlFn f00 ?? ( tp_norm m ctx f04 has ) { T g → g F → f04 }
    // (AGORA-2055: first what a copy that stops leaves, then the copy itself)
    ? && journal ( __tv_copy_stops f00 m ctx ) { ^ ( __tv_res_unsup ( string_data . f00 name ) `a copy the runtime makes, lost where that of a part of it panics` ) } {}
    : b env_held && && journal ( tv_env_copier ( string_data . f00 name ) ) ( __tv_copy_journals f00 )
    : ~ TvFnRes r ( __tv_told_twice ? env_held ( __tv_env_plain f00 ) f00 m ctx journal took )
    // (what has no answer is read again as what follows says, one after the other)
    : ~ LlFn cur f00
    // (AGORA-2238) a destructor's parameter with nothing in it to release
    ? && && == . r status 1 ! env_held ( string_ends_with . r reason `a journal registration of a slot the model does not track` ) {
        ?? ? ! ( tz_any cur T ) @ ?LlFn { F } ( tz_norm ctx m cur T ( map_new [String i] ) ) {
            T g → { = cur g = r ( __tv_told_twice cur m ctx journal took ) }
            F → {}
        }
    } {}
    // (AGORA-2208) a value taken out of memory, whose place is left empty
    ? && == . r status 1 ! env_held {
        ?? ( tp_takes m ctx cur has ) {
            T g → { = cur g = r ( __tv_told_twice cur m ctx journal took ) }
            F → {}
        }
    } {}
    // (AGORA-2211: and one that has an answer, for the walk follows no value it met in memory)
    ? && == . r status 0 ! env_held {
        ?? ( tp_takes m ctx f00 has ) {
            T g → {
                : TvFnRes q ( __tv_check_cases g m ctx journal )
                ? != . q status 0 { = r ( __tv_res_unsup ( string_data . f00 name ) ( string_data . q reason ) ) } {}
            }
            F → {}
        }
    } {}
    // (AGORA-2206) a value put in a new block that a counted handle is made of
    ? && && == . r status 1 ! env_held ( string_ends_with . r reason `an owned value stored into local or untraced memory` ) {
        ?? ( tn_norm m cur ) {
            T g → { = cur g = r ( __tv_told_twice cur m ctx journal took ) }
            F → {}
        }
    } {}
    // (AGORA-2177) a flag worked out where paths meet: by what it holds on each
    ? && && == . r status 1 ! env_held ( string_ends_with . r reason `a drop flag given a computed value` ) {
        // (AGORA-992: a protection of the core IR's is found by how many calls or `if`s there are)
        ?? ( tf_norm cur ! ( __td_unprotected m ctx ( string_data . f000 name ) ) ) {
            T g → { = cur g = r ( __tv_told_twice cur m ctx journal took ) }
            F → {}
        }
    } {}
    // (AGORA-2199) …and paths that meet only to return, each to its own return
    ? && && == . r status 1 ! env_held | ( string_ends_with . r reason `incompatible drop states at control-flow join` ) ( string_ends_with . r reason `with drop states the model cannot join` ) {
        ?? ( tf_returns cur ) {
            T g → { = cur g = r ( __tv_told_twice cur m ctx journal took ) }
            F → {}
        }
    } {}
    // (AGORA-1974) what no walk of owners asks: a slot read with nothing in it
    ? != . r status 0 { ^ ? && by_form == . r status 1 ( __tv_res_one ( string_data . f000 name ) ) r } {}
    // (AGORA-2130) …nor what the journal has of a slot that is no owner there: it names none of a
    // frame that is gone
    // (AGORA-2140) a run that comes to an `unreachable` is LLVM's to continue as it likes
    ? ( te_falls_off ctx f000 . ctx stops ) { ^ ( __tv_res_unsup ( string_data . f00 name ) `a run may come to a line that says none does (unreachable)` ) } {}
    // (AGORA-2139) and in checked code nobody releases an address nothing follows
    ? && && ( tr_known ctx ( string_data . f000 name ) ) ! ( tr_unsafe ctx ( string_data . f000 name ) ) > ( tr_loose f000 ) 0 {
        ^ ( __tv_res_unsup ( string_data . f00 name ) `a release of an address made of a number or read out of memory, in checked code` )
    } {}
    // (AGORA-2217) …nor does a way to its end lose what it lets go on another
    : String lost ( tl_lost ctx f000 \ s c → b { ^ && && ( __tv_call_ret_aggr c ) ( __tv_ret_strict ctx c ) ( tv_owns ctx m ( string_data ( __tv_call_ty c ) ) ) } )
    ? > ( string_len lost ) 0 {
        : String w ( string_from `a call's result that is let go on one way and on another is not: ` )
        ( string_push_str w ( string_data lost ) )
        ^ ( __tv_res_unsup ( string_data . f00 name ) ( string_data w ) )
    } {}
    // (AGORA-2221) nor is a slot that was let go given to a call after
    ? > ( string_len ( tl_given_after f000 ) ) 0 { ^ ( __tv_res_unsup ( string_data . f00 name ) `a slot given to a call after what was in it was let go` ) } {}
    // (AGORA-2221) nor what was read out of it used
    ? ( tl_used_after f000 ) { ^ ( __tv_res_unsup ( string_data . f00 name ) `a value read out of a slot and used after what was in it was let go` ) } {}
    // (AGORA-2221) nor a name's own environment, whose mark is cleared with nothing let go
    ? ( tl_mark_lost ctx f000 ) { ^ ( __tv_res_unsup ( string_data . f00 name ) `a closure whose owner mark is cleared, and its environment not let go` ) } {}
    // (AGORA-2219) nor does what takes a share off a counted block leave the block, or what is in it
    ? ( tb_keeps m ctx f000 ) { ^ ( __tv_res_unsup ( string_data . f00 name ) `a share of a counted block let go in a form that is not read` ) } {}
    // (AGORA-2218) nor a closure's environment let go twice, or lost
    : ~ b has_env F
    : s env_why ( tl_env ctx f000 \ s c → b { ^ ( __tv_ret_strict ctx c ) } has_env )
    ? != 0 ( nurl_str_len env_why ) { ^ ( __tv_res_unsup ( string_data . f00 name ) env_why ) } {}
    // (AGORA-2251) …nor where a call panics
    : s envj_why ? && journal has_env ( tj_env_panics ctx f000 \ s c → b { ^ ( __tv_ret_strict ctx c ) } \ s l → b { ^ ( __tv_line_panics ctx l ) } ) ``
    ? != 0 ( nurl_str_len envj_why ) { ^ ( __tv_res_unsup ( string_data . f00 name ) envj_why ) } {}
    // (AGORA-2255) …and what the journal reads of the frame is there as a call runs
    ? && journal ( tj_tail_reads f000 \ s l → b { ^ ( __tv_line_panics ctx l ) } ) { ^ ( __tv_res_unsup ( string_data . f00 name ) `a call that LLVM is told reads nothing of the frame, with a slot of it in the panic journal` ) } {}
    // (AGORA-2217) nor is what was let go in its place let go once more
    ? && == 1 % / has 2 2 ( tp_gone_twice f000 ) { ^ ( __tv_res_unsup ( string_data . f00 name ) `a value let go in its place twice, or read there after` ) } {}
    // (AGORA-2251) nor is one value in two places (in the blocks that a run may come to)
    : s two0 ( tp_in_two m ctx f000 )
    : s two ? == 0 ( nurl_str_len two0 ) `` ?? ( tv_live f000 ) { T g → ( tp_in_two m ctx g ) F → two0 }
    ? != 0 ( nurl_str_len two ) { ^ ( __tv_res_unsup ( string_data . f00 name ) two ) } {}
    // (AGORA-2173) nor is a value put over one that was not taken out
    ? && && ( tr_known ctx ( string_data . f000 name ) ) ! ( tr_unsafe ctx ( string_data . f000 name ) ) && == 1 % has 2 > ( tp_puts_over m ctx f00 ) 0 {
        ^ ( __tv_res_unsup ( string_data . f00 name ) `a value put into memory where none was taken out, in checked code` )
    } {}
    ? && journal ( __tv_glue_astray m ctx f000 ) { ^ ( __tv_res_unsup ( string_data . f00 name ) `a slot in the panic journal whose destructor a panic leaves out` ) } {}
    ? && journal ( __tv_journal_left f000 ) { ^ ( __tv_res_unsup ( string_data . f00 name ) `a slot of its own left in the panic journal at a return` ) } {}
    : s why ? != 0 ( nurl_str_len unset ) unset ( ti_unset f00 m )
    ^ ? == 0 ( nurl_str_len why ) r ( __tv_res_unsup ( string_data . f00 name ) why )
}

// (AGORA-1969) A function that calls one whose result is its caller's on some calls only
// is read with its paths parted there (tv_own.nu): the walk of the function as it is
// takes such a result for owned, on every call, so its `validated` says nothing here.
// Only what it finds wrong is asked, where the parted function is found wrong or cannot
// be made.
@ __tv_check_cases LlFn f00 LlMod m TvCtx ctx b journal → TvFnRes {
    ? ! ( tow_must m f00 ctx ) { ^ ( __tv_check_whole f00 m ctx journal ) } {}
    ? ! ( ll_map_has . ctx asked `@__nurl_ret_own` ) { ^ ( __tv_res_unsup ( string_data . f00 name ) `a question of who owns a call's result, by a helper that is not nurlc's` ) } {}
    // (what is not read with each such result the caller's is not with two paths)
    ?? ( tow_owned f00 m ctx ) {
        T g → {
            : TvFnRes r1 ( __tv_check_whole g m ctx journal )
            ? == . r1 status 1 { ^ r1 } {}
        }
        F → {}
    }
    ?? ( tow_split f00 m ctx ) {
        T g → {
            : TvFnRes r2 ( __tv_check_whole g m ctx journal )
            ? != . r2 status 2 { ^ r2 } {}
        }
        F → {}
    }
    : TvFnRes r ( __tv_check_whole f00 m ctx journal )
    ? == . r status 0 { ^ ( __tv_res_unsup ( string_data . f00 name ) `a call whose result is owned on some calls only` ) } {}
    ^ r
}

// (AGORA-2059) An owned slice literal, as nurlc writes it:
//   %A = insertvalue { T*, i64 } undef, T* %p, 0
//   %B = insertvalue { T*, i64 } %A, i64 <count>, 1
// with `%p` a cast of a new block (`nurl_malloc`) of the same block of code, which nothing but
// its elements' stores names. `%B` is a new value from there: read as the result of a call,
// `@__tv.slice_literal`, that is its caller's on every call (tv_check_module says so in the
// context), it is followed as any such result is. None where the function has no such literal.
@ __tv_slice_norm LlFn f LlMod m → ?LlFn {
    // (a module's own `nurl_malloc` is not the runtime's: no block is new by its name)
    ? ! ( __tv_runtime_has m `nurl_malloc` ) { ^ @ ?LlFn { F } } {}
    : ~ b any F
    : ~ i bi 0
    ~ & ! any < bi ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) l0 . ( vec_at [LlBlock] . f blocks bi ) lines
        : ~ i li 0
        ~ & ! any < li ( vec_len [String] l0 ) {
            ? ( string_contains ( vec_at [String] l0 li ) `*, i64 } undef, ` ) { = any T } {}
            = li + li 1
        }
        = bi + bi 1
    }
    ? ! any { ^ @ ?LlFn { F } } {}
    : ~ ( Vec LlBlock ) nbs ( vec_new [LlBlock] )
    : ~ b made F
    = bi 0
    ~ < bi ( vec_len [LlBlock] . f blocks ) {
        : LlBlock blk ( vec_at [LlBlock] . f blocks bi )
        : ( Vec String ) ls . blk lines
        : ~ ( Vec String ) out ( vec_new [String] )
        : ~ i li 0
        ~ < li ( vec_len [String] ls ) {
            : String ty ? < + li 1 ( vec_len [String] ls ) ( __tv_slice_made f ls li ) ( string_new )
            ? == 0 ( string_len ty ) { ( vec_push [String] out ( string_clone ( vec_at [String] ls li ) ) ) } {
                : LlInsert ib ( ll_insertvalue ( string_data ( vec_at [String] ls + li 1 ) ) )
                : String l ( string_from `  ` )
                ( string_push_str l ( string_data . ib res ) )
                ( string_push_str l ` = call ` )
                ( string_push_str l ( string_data ty ) )
                ( string_push_str l ` @__tv.slice_literal()` )
                ( vec_push [String] out l )
                = made T
                = li + li 1
            }
            = li + li 1
        }
        ( vec_push [LlBlock] nbs @ LlBlock { ( string_clone . blk label ) out } )
        = bi + bi 1
    }
    ? ! made { ^ @ ?LlFn { F } } {}
    ^ @ ?LlFn { T @ LlFn { ( string_clone . f name ) ( vec_clone [String] . f params ) ( vec_clone [String] . f ptypes ) . f unread nbs ( vec_clone [String] . f slots ) } }
}

// Does `f` make a value of a type from a pointer alone (`U zeroinitializer, i8* %q, 0`)?
@ __tv_wraps_a_pointer LlFn f → b {
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : String l ( vec_at [String] ls j )
            ? && ( string_ends_with l `, 0` ) | ( string_contains l ` zeroinitializer, i8* ` ) ( string_contains l ` zeroinitializer, ptr ` ) { ^ T } {}
            = j + j 1
        }
        = b + b 1
    }
    ^ F
}

// A buffer in a slot given the name of another type, as std's `String` and `( Vec u8 )` are of each
// other:
//   %p = getelementptr T, ptr %slot, i32 0, i32 0
//   %q = load i8*, ptr %p
//   %v = insertvalue U zeroinitializer, i8* %q, 0
// Both are one pointer, to a `Vec`'s memory with elements of one type: what `U` releases is what
// `T` does. Where nothing else names `%p` or `%q`, `%v` is the value in the slot: read as a load
// of it, it is followed as any is. None where the function has no such lines.
@ __tv_retype_norm LlFn f LlMod m TvCtx ctx → ?LlFn {
    : ~ ( Vec LlBlock ) nbs ( vec_new [LlBlock] )
    : ~ b made F
    : i nb ( vec_len [LlBlock] . f blocks )
    : ~ i bi 0
    ~ < bi nb {
        : LlBlock blk ( vec_at [LlBlock] . f blocks bi )
        : ( Vec String ) ls . blk lines
        : ~ ( Vec String ) out ( vec_new [String] )
        : ~ i li 0
        ~ < li ( vec_len [String] ls ) {
            : String l ? < + li 2 ( vec_len [String] ls ) ( __tv_retyped f m ctx ls + li 2 ) ( string_new )
            ? == 0 ( string_len l ) { ( vec_push [String] out ( string_clone ( vec_at [String] ls li ) ) ) } {
                ( vec_push [String] out l )
                = made T
                = li + li 2
            }
            = li + li 1
        }
        ( vec_push [LlBlock] nbs @ LlBlock { ( string_clone . blk label ) out } )
        = bi + bi 1
    }
    ? ! made { ^ @ ?LlFn { F } } {}
    ^ @ ?LlFn { T @ LlFn { ( string_clone . f name ) ( vec_clone [String] . f params ) ( vec_clone [String] . f ptypes ) . f unread nbs ( vec_clone [String] . f slots ) } }
}

// Does a value of type `ty` own something, and hold a pointer first?
@ __tv_ptr_owner TvCtx ctx LlMod m String ty → b {
    ? ! ( tv_owns ctx m ( string_data ty ) ) { ^ F } {}
    : ( Vec String ) fs ( __tv_named_fields m ( string_data ty ) )
    ? == 0 ( vec_len [String] fs ) { ^ F } {}
    : String f0 ( string_trim ( vec_at [String] fs 0 ) )
    ^ | ( nc_is f0 `ptr` ) ( string_ends_with f0 `*` )
}

// Is the memory of an owner in `f` still made a value of an owning type by its pointer alone
// (__tv_retype_norm has read what it can): `U zeroinitializer` with a pointer taken from the first
// field of an owner, in a slot or a register? The walk takes that for a value of its own, and would
// pass over that the owner had released it.
@ __tv_retype_stray LlFn f LlMod m TvCtx ctx → b {
    // (by register: 1 the place of an owner's first field, 2 the pointer there)
    : ( HashMap String i ) of ( map_new [String i] )
    // (what the function is lent, and the slots it is put in, once: no release of those passes
    // anyway, and one more count of a shared one, `arc_clone`, is made so)
    : ( HashMap String i ) lent ( map_new [String i] )
    : ( HashMap String i ) given ( map_new [String i] )
    : String fkey ( __tv_core_key m ctx ( string_data . f name ) )
    : ~ i pk 0
    ~ < pk ( vec_len [String] . f params ) {
        ? ! ( __tv_param_sunk ctx ( string_data fkey ) pk ) { ( ll_map_set lent ( string_data ( vec_at [String] . f params pk ) ) 1 ) } {}
        = pk + pk 1
    }
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : s l ( string_data ( vec_at [String] ls j ) )
            : i gp ( nurl_str_find l ` = getelementptr %` )
            : i ex ( nurl_str_find l ` = extractvalue %` )
            : i to ? >= gp 0 ( nurl_str_find l `, ` ) ( nurl_str_find l ` %` )
            : ~ i kind 0
            ? && >= gp 0 != 0 ( nurl_str_ends l `, i32 0, i32 0` ) {
                ? && ! ( ll_map_has lent ( string_data ( __tv_gep_base l ) ) ) ( __tv_ptr_owner ctx m ( string_from ( nurl_str_slice l + gp 17 - to + gp 17 ) ) ) { = kind 1 } {}
            } {}
            ? && >= ex 0 != 0 ( nurl_str_ends l `, 0` ) {
                : String rest ( string_from ( nurl_str_slice l + ex 16 - ( nurl_str_len l ) + ex 16 ) )
                : i sp ( nurl_str_find ( string_data rest ) ` ` )
                ? && && > sp 0 ! ( ll_map_has lent ( string_data ( string_substr rest + sp 1 - - ( string_len rest ) sp 4 ) ) ) ( __tv_ptr_owner ctx m ( string_substr rest 0 sp ) ) { = kind 2 } {}
            } {}
            : LlStore st ( ll_parse_store l )
            ? != . st status 0 {
                // (a slot given something else too is lent no more)
                ? && ( ll_map_has lent ( string_data . st val ) ) ! ( ll_map_has given ( string_data . st ptr ) ) { ( ll_map_set lent ( string_data . st ptr ) 1 ) } { ( ll_map_del lent ( string_data . st ptr ) ) }
                ( ll_map_set given ( string_data . st ptr ) 1 )
            } {}
            ? && == kind 0 > ( map_len [String i] of ) 0 {
                : LlLoad ld ( ll_parse_load l )
                ? && == . ld status 1 == 1 ( ll_map_get of ( string_data . ld ptr ) ) { = kind 2 } {}
                // (…put in a local, to be read again there)
                ? && == . st status 1 == 2 ( ll_map_get of ( string_data . st val ) ) { ( ll_map_set of ( string_data . st ptr ) 1 ) } {}
                // (a cast of it)
                ? | | >= ( nurl_str_find l ` = bitcast ` ) 0 >= ( nurl_str_find l ` = ptrtoint ` ) 0 >= ( nurl_str_find l ` = inttoptr ` ) 0 {
                    : ( Vec String ) ws ( string_split ( string_trim ( vec_at [String] ls j ) ) ` ` )
                    ? && > ( vec_len [String] ws ) 4 == 2 ( ll_map_get of ( string_data ( vec_at [String] ws 4 ) ) ) { = kind 2 } {}
                } {}
                : i iv ( nurl_str_find l ` = insertvalue %` )
                : i zi ( nurl_str_find l ` zeroinitializer, ` )
                ? && >= iv 0 > zi iv {
                    : LlInsert in ( ll_insertvalue l )
                    ? && && . in ok == 2 ( ll_map_get of ( string_data . in elt_reg ) ) ( tv_owns ctx m ( nurl_str_slice l + iv 15 - zi + iv 15 ) ) { ^ T } {}
                } {}
            } {}
            ? > kind 0 {
                : ~ i e 0
                ?? ( ll_lhs_reg ( slice_of_str l ) e ) { T d → { ( ll_map_set of ( string_data d ) kind ) } F → {} }
            } {}
            = j + j 1
        }
        = b + b 1
    }
    ^ F
}

// The load that line `li` and the two above it are (__tv_retype_norm); `` where they are none.
@ __tv_retyped LlFn f LlMod m TvCtx ctx ( Vec String ) ls i li → String {
    : s l ( string_data ( vec_at [String] ls li ) )
    ? < ( nurl_str_find l ` zeroinitializer, ` ) 0 { ^ ( string_new ) } {}
    : LlInsert in ( ll_insertvalue l )
    ? | ! . in ok ! ( nc_is . in idx_key `0` ) { ^ ( string_new ) } {}
    : LlLoad ld ( ll_parse_load ( string_data ( vec_at [String] ls - li 1 ) ) )
    : ~ i e1 0
    : String q ?? ( ll_lhs_reg ( slice_of_str ( string_data ( vec_at [String] ls - li 1 ) ) ) e1 ) { T d → d F → ( string_new ) }
    ? | | != . ld status 1 ! ( nc_is . ld ty `i8*` ) ! ( string_eq q . in elt_reg ) { ^ ( string_new ) } {}
    : String g ( string_trim ( vec_at [String] ls - li 2 ) )
    : ~ i e2 0
    : String p ?? ( ll_lhs_reg ( slice_of_str ( string_data g ) ) e2 ) { T d → d F → ( string_new ) }
    : i at ( nurl_str_find ( string_data g ) ` = getelementptr %` )
    : i to ( nurl_str_find ( string_data g ) `, ptr %` )
    ? | | | < at 0 < to at ! ( string_eq p . ld ptr ) ! ( string_ends_with g `, i32 0, i32 0` ) { ^ ( string_new ) } {}
    : String t ( string_substr g + at 17 - to + at 17 )
    : String slot ( string_substr g + to 6 - - ( string_len g ) + to 6 14 )
    // (the other type: after `insertvalue `)
    : i ui ( nurl_str_find l ` = insertvalue %` )
    ? | < ui 0 ! ( ll_is_reg ( string_data slot ) ) { ^ ( string_new ) } {}
    : String u ( string_substr ( vec_at [String] ls li ) + ui 15 - ( nurl_str_find l ` zeroinitializer, ` ) + ui 15 )
    // (each a `Vec`'s one pointer, of elements of one type)
    : i kt ( ll_map_get . ctx vec_elem ( string_data t ) )
    : i ku ( ll_map_get . ctx vec_elem ( string_data u ) )
    ? | < kt 0 < ku 0 { ^ ( string_new ) } {}
    ? ! ( string_eq ( tg_norm ( string_data ( vec_at [String] . ctx vec_elems kt ) ) ) ( tg_norm ( string_data ( vec_at [String] . ctx vec_elems ku ) ) ) ) { ^ ( string_new ) } {}
    ? | ! ( nc_is ( __tv_one_ptr_path m t 0 ) `, 0` ) ! ( nc_is ( __tv_one_ptr_path m u 0 ) `, 0` ) { ^ ( string_new ) } {}
    // (nothing else names the place or the pointer)
    : ~ i np 0
    : ~ i nq 0
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) bl . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] bl ) {
            : s x ( string_data ( vec_at [String] bl j ) )
            ? ( ll_has_reg_tok x ( string_data p ) ) { = np + np 1 } {}
            ? ( ll_has_reg_tok x ( string_data q ) ) { = nq + nq 1 } {}
            = j + j 1
        }
        = b + b 1
    }
    ? | != np 2 != nq 2 { ^ ( string_new ) } {}
    : String o ( __tv_cn_cat4 `  ` ( string_data . in res ) ` = load ` ( string_data t ) )
    ( string_push_str o `, ` )
    ( string_push_str o ( string_data t ) )
    ( string_push_str o `* ` )
    ( string_push_str o ( string_data slot ) )
    ^ o
}

// The base of the line `l`, a `getelementptr`: the last word of its second operand.
@ __tv_gep_base s l → String {
    : ( Vec String ) ps ( __tv_op_parts l + ( nurl_str_find l ` = getelementptr ` ) 17 )
    ^ ? > ( vec_len [String] ps ) 1 ( ll_last_word ( string_data ( vec_at [String] ps 1 ) ) ) ( string_new )
}

// Is a slice still made in `f` (__tv_slice_norm has read the literals) of a new block, whether
// all of it or a copy of one: a value that nothing here follows, and whose release would be
// passed over?
@ __tv_slice_stray LlFn f → b {
    // (most functions make no slice at all: asked first)
    : ~ b any F
    : ~ i q 0
    ~ && ! any < q ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks q ) lines
        : ~ i j 0
        ~ && ! any < j ( vec_len [String] ls ) { = any ( string_contains ( vec_at [String] ls j ) `*, i64 } undef, ` ) = j + j 1 }
        = q + q 1
    }
    ? ! any { ^ F } {}
    // (the registers: 1 a new block, 2 a cast of one)
    : ( HashMap String i ) of ( map_new [String i] )
    : ~ i round 0
    ~ < round 2 {
        : ~ i b 0
        ~ < b ( vec_len [LlBlock] . f blocks ) {
            : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
            : ~ i j 0
            ~ < j ( vec_len [String] ls ) {
                : s l ( string_data ( vec_at [String] ls j ) )
                ? == round 0 {
                    : i mk ( nurl_str_find l ` = call i8* @nurl_malloc(` )
                    : i cs ( nurl_str_find l ` = bitcast i8* ` )
                    : ~ i e 0
                    : i gp ( nurl_str_find l ` = getelementptr ` )
                    ? | | >= mk 0 >= cs 0 >= gp 0 {
                        ?? ( ll_lhs_reg ( slice_of_str l ) e ) {
                            T d → {
                                ? >= mk 0 { ( ll_map_set of ( string_data d ) 1 ) } {
                                    // (a cast of it, or a place in it: `T, T* %p, …`)
                                    : String src ? >= cs 0 ( string_new ) ( __tv_gep_base l )
                                    : ( Vec String ) ws ( string_split ( string_trim ( string_from l ) ) ` ` )
                                    ? ? >= cs 0 && > ( vec_len [String] ws ) 4 ( ll_map_has of ( string_data ( vec_at [String] ws 4 ) ) ) ( ll_map_has of ( string_data src ) ) { ( ll_map_set of ( string_data d ) 2 ) } {}
                                }
                            }
                            F → {}
                        }
                    } {}
                } {
                    ? >= ( nurl_str_find l `*, i64 } undef, ` ) 0 {
                        : LlInsert ia ( ll_insertvalue l )
                        ? && . ia ok ( ll_map_has of ( string_data . ia elt_reg ) ) { ^ T } {}
                    } {}
                }
                = j + j 1
            }
            = b + b 1
        }
        = round + round 1
    }
    ^ F
}

// The type of the literal that lines `li` and the next make (__tv_slice_norm); `` where they
// make none.
@ __tv_slice_made LlFn f ( Vec String ) ls i li → String {
    : String a ( string_trim ( vec_at [String] ls li ) )
    : i ti ( nurl_str_find ( string_data a ) ` = insertvalue { ` )
    : i ui ( nurl_str_find ( string_data a ) `*, i64 } undef, ` )
    ? | < ti 0 < ui ti { ^ ( string_new ) } {}
    : String ty ( string_substr a + ti 15 - + ui 8 + ti 15 )
    : LlInsert ia ( ll_insertvalue ( string_data a ) )
    : LlInsert ib ( ll_insertvalue ( string_data ( vec_at [String] ls + li 1 ) ) )
    ? || || || ! . ia ok ! . ib ok ! ( string_eq . ib base_reg . ia res ) || ! ( nc_is . ia idx_key `0` ) ! ( nc_is . ib idx_key `1` ) { ^ ( string_new ) } {}
    : s p ( string_data . ia elt_reg )
    ? ! ( ll_is_reg p ) { ^ ( string_new ) } {}
    // (`%p` a cast of a new block, both made above in these lines)
    : ~ String raw ( string_new )
    : ~ b fresh F
    : ~ i k li
    ~ && > k 0 ! fresh {
        = k - k 1
        : String l ( string_trim ( vec_at [String] ls k ) )
        : ~ i e 0
        ?? ( ll_lhs_reg ( slice_of_str ( string_data l ) ) e ) {
            T d → {
                : String rhs ( string_trim ( string_substr l e - ( string_len l ) e ) )
                ? && ( nc_is d p ) ( string_starts_with rhs `bitcast i8* ` ) {
                    : ( Vec String ) ws ( string_split rhs ` ` )
                    = raw ( string_clone ( vec_at [String] ws 2 ) )
                } {}
                ? && > ( string_len raw ) 0 ( string_eq d raw ) { ? ( string_starts_with rhs `call i8* @nurl_malloc(` ) { = fresh T } { ^ ( string_new ) } } {}
            }
            F → {}
        }
    }
    ? ! fresh { ^ ( string_new ) } {}
    // (named by nothing but the places of its elements and this one literal, the block by this
    // one cast alone, the half made pair by its other half: no second value has the block. The
    // place of an element is written to, and used for nothing else)
    : ~ ( Vec String ) places ( vec_new [String] )
    : String own ( string_clone . ia elt_reg )
    ( string_push_str own ` = bitcast i8* ` )
    ( string_push_str own ( string_data raw ) )
    ( string_push_str own ` ` )
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) bl . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] bl ) {
            : s l ( string_data ( vec_at [String] bl j ) )
            : b cast ( string_starts_with ( string_trim ( vec_at [String] bl j ) ) ( string_data own ) )
            ? && ( ll_has_reg_tok l p ) >= ( nurl_str_find l ` = getelementptr ` ) 0 {
                : ~ i e 0
                ?? ( ll_lhs_reg ( slice_of_str l ) e ) {
                    T d → { ( vec_push [String] places d ) }
                    F → {}
                }
            } {}
            ? && ( ll_has_reg_tok l p ) && && < ( nurl_str_find l ` = getelementptr ` ) 0 ! cast ! ( string_eq ( vec_at [String] bl j ) ( vec_at [String] ls li ) ) { ^ ( string_new ) } {}
            ? && ( ll_has_reg_tok l ( string_data raw ) ) & ! cast < ( nurl_str_find l ` = call i8* @nurl_malloc(` ) 0 { ^ ( string_new ) } {}
            ? && ( ll_has_reg_tok l ( string_data . ia res ) ) & ! ( string_eq ( vec_at [String] bl j ) ( vec_at [String] ls li ) ) ! ( string_eq ( vec_at [String] bl j ) ( vec_at [String] ls + li 1 ) ) { ^ ( string_new ) } {}
            = j + j 1
        }
        = b + b 1
    }
    ? ! ( __tv_only_written f places ) { ^ ( string_new ) } {}
    ^ ty
}

// Is each of the addresses `places`, made once in `f`, named by nothing after but a store there?
@ __tv_only_written LlFn f ( Vec String ) places → b {
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : s l ( string_data ( vec_at [String] ls j ) )
            : ~ i e 0
            : String d ?? ( ll_lhs_reg ( slice_of_str l ) e ) { T r → r F → ( string_new ) }
            : ~ i k 0
            ~ < k ( vec_len [String] places ) {
                : String q ( vec_at [String] places k )
                ? && ( ll_has_reg_tok l ( string_data q ) ) ! ( string_eq d q ) {
                    : LlStore st ( ll_parse_store l )
                    ? || || == . st status 0 ! ( string_eq . st ptr q ) ( string_eq . st val q ) { ^ F } {}
                } {}
                = k + k 1
            }
            = j + j 1
        }
        = b + b 1
    }
    ^ T
}

// (AGORA-1970) A function that says at run time who owns its result is read with what it says
// at its returns (tv_says.nu).
@ __tv_check_whole LlFn f LlMod m TvCtx ctx b journal → TvFnRes {
    : TwsFn told ( tws_told f m ctx ( __td_unprotected m ctx ( string_data . f name ) ) )
    ? == . told status 2 { ^ ( __tv_res_unsup ( string_data . f name ) . told why ) } {}
    ?? . told fn {
        T g → {
            : TvFnRes r ( __tv_check_told g m ctx journal )
            ? & == . told status 3 == . r status 0 { ^ ( __tv_res_unsup ( string_data . f name ) . told why ) } {}
            ^ r
        }
        F → {}
    }
    ^ ( __tv_check_told f m ctx journal )
}

@ __tv_check_told LlFn f00 LlMod m TvCtx ctx b journal0 → TvFnRes {
    // (AGORA-1972) an environment's destructor: what it has in the journal is asked with
    // what it releases (tv_cenv.nu), and of an address the walk has nothing to say
    : b cenv | ( string_starts_with . f00 name `__cenv_drop.` ) ( string_starts_with . f00 name `__cenv_odrop.` )
    : b journal & journal0 ! cenv
    // (AGORA-1946) a destructor nurlc wrote, read part by part
    : TgRes tg ( tg_check f00 m ctx journal \ String l → b { ^ ( __tv_dtor_panics ctx ( string_data l ) ) } )
    ? == . tg status 1 { ^ . tg r } {}
    ? == . tg status 3 { ^ ( __tv_res_unsup ( string_data . f00 name ) `a destructor nurlc writes in a form that is not read part by part` ) } {}
    ? == . tg status 2 {
        ^ ( __tv_res_mis_at ( string_data . f00 name ) . tg why . tg cur . tg ops . tg bops . tg bsuccs . tg bret . tg at_ret ( vec_new [i] ) ( vec_new [( Vec i )] ) . ctx want_ref )
    } {}
    // (AGORA-1972) an environment's destructor, which is given an address alone
    ? & cenv ! ( tc_right f00 m ctx journal0 \ String l → b { ^ ( __tv_dtor_panics ctx ( string_data l ) ) } ) {
        ^ ( __tv_res_unsup ( string_data . f00 name ) `an environment's destructor not as nurlc writes it, or not of what the environment owns` )
    } {}
    // (AGORA-1874) a closure's captures, read with their marks as drop flags
    : TvEnv env ( tv_env_norm f00 m ctx journal )
    ? < . env status 0 { ^ ( __tv_res_unsup ( string_data . f00 name ) `a use of the closure's environment not as nurlc writes it` ) } {}
    : LlFn f0 ? == . env status 1 . env fn f00
    // (AGORA-1261) a closure binding's owner slot read as its drop flag
    : ( HashMap String i ) clo_own ( map_new [String i] )
    : LlFn f1 ?? ( __tv_clo_norm f0 clo_own ) { T g → g F → f0 }
    // (AGORA-2059) a slice literal read as a call that makes one
    : LlFn f2 ?? ( __tv_slice_norm f1 m ) { T g → g F → f1 }
    // a buffer read as another type of the same one
    // (most functions make no such value: asked once)
    : b wraps ( __tv_wraps_a_pointer f2 )
    : LlFn f ?? ? wraps ( __tv_retype_norm f2 m ctx ) @ ?LlFn { F } { T g → g F → f2 }
    : i flat ( __tv_clone_flat_slice f00 m ctx )
    ? && wraps ( __tv_retype_stray f m ctx ) { ^ ( __tv_res_unsup ( string_data . f00 name ) `a value's memory given the name of another type, where nothing follows it` ) } {}
    : i owners ( __tv_clone_own_slice f00 m ctx )
    ? == owners 1 { ^ ( __tv_res_one ( string_data . f00 name ) ) } {}
    ? || | == flat 2 == owners 2 && == flat 0 ( __tv_slice_stray f ) { ^ ( __tv_res_unsup ( string_data . f00 name ) `a slice of a new block, not made as nurlc writes a literal` ) } {}
    : ~ String lax ( string_new )
    = g_tv_flagless F
    : TvFnRes r ( __tv_check_fn_lax f m ctx journal clo_own . env caps lax )
    // (AGORA-1258) a function with a slot that has no drop flag is walked with such slots in
    // the graph, and that graph is the one certified where it validates. Any other answer is
    // none: an unflagged slot the model cannot follow is no mismatch of the binary. What it
    // stopped at is what is not read
    ? g_tv_flagless {
        = g_tv_flagless F
        ? & == . r status 0 == 0 ( string_len lax ) { ^ r } {}
        : String w ( string_from `an owning slot ` )
        ( string_push_str w ( string_data ( vec_at [String] . ctx unflagged - ( vec_len [String] . ctx unflagged ) 1 ) ) )
        ( string_push_str w ` with no drop flag: ` )
        ( string_push_str w ( string_data ? > ( string_len lax ) 0 lax . r reason ) )
        ^ ( __tv_res_unsup ( string_data . f name ) ( string_data w ) )
    } {}
    // (AGORA-2211: …nor is the result's, stored in once more after its registration: what the walk
    // says of that store, or of its leak, is not of the binary)
    ? && && journal == . r status 2 | ( string_contains . r reason `leaks or remains journaled` ) ( string_contains . r reason `slot overwritten while it owns` ) {
        : String own ( tj_result_slot f )
        ? > ( string_len own ) 0 {
            : String w ( string_from `an owning slot ` )
            ( string_push_str w ( string_data own ) )
            ( string_push_str w ` with no drop flag: ` )
            ( string_push_str w ( string_data . r reason ) )
            ^ ( __tv_res_unsup ( string_data . f name ) ( string_data w ) )
        } {}
    } {}
    // (AGORA-1106) refused: the same paths with each guarded join's region
    // copied per predecessor (__tv_tail_dup) are walked again, and that
    // graph is the one certified where it validates; a refusal of it, or
    // no guarded join, leaves the first answer. A function the first walk
    // validates is never copied.
    ? & | == . r status 2 > ( string_len lax ) 0 ( __td_unprotected m ctx ( string_data . f name ) ) {
        ?? ( __tv_tail_dup f ) {
            T g → {
                : ~ String lax2 ( string_new )
                : TvFnRes r2 ( __tv_check_fn_lax g m ctx journal clo_own . env caps lax2 )
                = g_tv_flagless F
                ? & == . r2 status 0 == 0 ( string_len lax2 ) { ^ r2 } {}
            }
            F → {}
        }
        // (the same for a loop peeled once, where the journal is checked: see
        // __tv_loop_peel)
        : ?LlFn pfn ? journal ( __tv_loop_peel f ) @ ?LlFn { F }
        ?? pfn {
            T g → {
                : ~ String lax3 ( string_new )
                : TvFnRes r3 ( __tv_check_fn_lax g m ctx journal clo_own . env caps lax3 )
                = g_tv_flagless F
                ? & == . r3 status 0 == 0 ( string_len lax3 ) { ^ r3 } {}
            }
            F → {}
        }
    } {}
    // a recorded refusal is a refusal, whatever the walk ended in
    ? & != . r status 2 > ( string_len lax ) 0 {
        : String w ( string_clone lax )
        ? == . r status 1 {
            ( string_push_str w ` (and then ` )
            ( string_push_str w ( string_data . r reason ) )
            ( string_push_str w `)` )
        } {}
        ^ ( __tv_res_mis ( string_data . f name ) ( string_data w ) )
    } {}
    ^ r
}

// Record the first soft refusal `why`, and force the abstract state past the
// last op of `ops` (the one that failed): an `off` clears its slot, a `new` or
// `copy` empties its target first, a `jpush` registers under the slot's own
// flag. The op stays in the graph as read.
@ __tv_soft_last inout TvAbs abs ( Vec TvOp ) ops inout String lax s why → v {
    ? == 0 ( string_len lax ) { = lax ( string_from why ) } {}
    : i n ( vec_len [TvOp] ops )
    ? == n 0 { ^ } {}
    : TvOp op ( vec_at [TvOp] ops - n 1 )
    : i s . op a
    ? | < s 0 >= s ( vec_len [i] . abs sk ) { ^ } {}
    ? == . op kind OP_OFF {
        ( vec_set [i] . abs sk s SS_CLEARED ) ( vec_set [i] . abs sg s -1 )
        ^
    } {}
    ? | == . op kind OP_NEW == . op kind OP_COPY {
        ( vec_set [i] . abs sk s SS_EMPTY ) ( vec_set [i] . abs sg s -1 )
        : b _r ( tv_step_abs abs op )
        ^
    } {}
    ? == . op kind OP_JPUSH {
        : TvOp jo @ TvOp { OP_JPUSH s s }
        : b _r ( tv_step_abs abs jo )
        ^
    } {}
}

// A protection broken (D0b/D0d): record it, and the slot with the blocks it
// may be handed on in, so the refutation can name the run that does it.
@ __tv_soft_prot inout String lax s why ( Vec i ) prot_s ( Vec ( Vec i ) ) prot_b i si ( Vec i ) allowed → v {
    ? == 0 ( string_len lax ) { = lax ( string_from why ) } {}
    ? ! ( tv_vec_has_i prot_s si ) {
        ( vec_push [i] prot_s si )
        ( vec_push [( Vec i )] prot_b allowed )
    } {}
}

// The same for a slot about to be overwritten while it owns: forget its block.
@ __tv_soft_slot inout TvAbs abs i si inout String lax s why → v {
    ? == 0 ( string_len lax ) { = lax ( string_from why ) } {}
    ( vec_set [i] . abs sk si SS_EMPTY ) ( vec_set [i] . abs sg si -1 )
}

// ── Tail duplication of a guarded join (AGORA-1106) ──────────────────
//
// nurlc releases a value a defer keeps in fn_cleanup under a guard of its
// own, apart from the slot's drop flag: `br i1 <dkeep>, …` then
// `__dropif(<flag>, slot)`. The paths that meet at fn_cleanup differ in the
// guard (true where the value was left to the cleanup, false where the
// slot never held one), and the walk's state at the join cannot say which
// slot state goes with which guard value. Copying the join's region once
// per predecessor keeps the paths apart: each copy is entered from one
// predecessor only, where the walk knows the guard (a non-drop-flag bool
// of the frame, `nflag_v`), and its branch on the guard takes one arm.
// The copy is the same program: the paths of the new graph are those of
// the old, block for block, with the copied blocks renamed. Applied to a
// join whose region (what it reaches) does not reach it again, holds no
// `phi`, and holds a `br i1` on a bool loaded in the same block; at most
// 32 rounds, a region of at most 60 blocks, 400 copied blocks a round,
// and no round once the copy holds 4 x the function's blocks + 256.

// The name the core IR's facts of function `fname` are kept under: its own, or, for one the
// module defines with no `__nurl_fn.` before it, the prefixed one where that is what is known.
@ __tv_core_key LlMod m TvCtx ctx s fname → String {
    : String k ( tv_def_of fname )
    ? ( string_starts_with k `__nurl_fn.` ) { ^ k } {}
    : String pk ( string_from `__nurl_fn.` )
    ( string_push_str pk ( string_data k ) )
    ^ ? & | ( ll_map_has . ctx known_fn ( string_data pk ) ) ( ll_map_has . ctx forgets ( string_data pk ) ) ! ( ll_map_has . m def_fns ( string_data pk ) ) pk k
}

// Does the core IR protect no temporary and no binding of function `fname`? A temporary is
// looked for under the function's own name (__tv_check_temps), an arm under the core IR's.
@ __td_unprotected LlMod m TvCtx ctx s fname → b {
    ^ && ( __td_retry_ok ctx ( string_data ( tv_def_of fname ) ) ) ( __td_retry_ok ctx ( string_data ( __tv_core_key m ctx fname ) ) )
}

// May a refused function be walked again on its copied graph? Not where
// the core IR protects one of its temporaries (D0d: matched by how many
// times its callee is called, which copies change) or one of its bindings
// to one arm of an `if` (D0b/D0d: matched by counting the function's
// `if`s, which copies change): the copies would walk past the protection
// that may be what refused it. The first answer stands there.
@ __td_retry_ok TvCtx ctx s fname → b {
    : i nt ( vec_len [TvProtTemp] . ctx prot_temps )
    : ~ i k 0
    ~ < k nt {
        ? ( nc_is . ( vec_at [TvProtTemp] . ctx prot_temps k ) fn_name fname ) { ^ F } {}
        = k + k 1
    }
    ? == 0 ( map_len [String i] . ctx arm_of ) { ^ T } {}
    : String pre ( string_from fname )
    ( string_push_char pre 9 )
    : ( Vec String ) aks ( map_keys [String i] . ctx arm_of )
    : i na ( vec_len [String] aks )
    = k 0
    ~ < k na {
        ? ( string_starts_with ( vec_at [String] aks k ) ( string_data pre ) ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

// the index of block b's terminator: its last line that is no comment
@ __td_term LlBlock b → i {
    : ~ i k - ( vec_len [String] . b lines ) 1
    ~ >= k 0 {
        : String t ( string_trim ( vec_at [String] . b lines k ) )
        ? & > ( string_len t ) 0 ! ( string_starts_with t `;` ) { ^ k } {}
        = k - k 1
    }
    ^ -1
}

// the labels a terminator line branches to (none: a `ret`, `unreachable`,
// or a line it does not read)
@ __td_succs s line → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    ?? ( ll_br line ) {
        T l → { ( vec_push [String] out l ) }
        F → {
            : LlBrCond bc ( ll_br_cond line )
            ? . bc ok {
                ( vec_push [String] out ( string_clone . bc t_lab ) )
                ( vec_push [String] out ( string_clone . bc e_lab ) )
            } {}
        }
    }
    ^ out
}

// the register a terminator `br i1 %c, …` branches on, or `` (no allocation
// for any other line)
@ __td_cond_reg s line → String {
    : ( Slice u ) t ( slice_of_str line )
    : i n ( slice_len [u] t )
    : i a ( ll_skip_ws t 0 n )
    ? ! ( ll_at t a `br i1 %` ) { ^ ( string_new ) } {}
    : ~ i z + a 6
    ~ & < z n != ( slice_byte t z ) 44 { = z + z 1 }
    : String r ( ll_cut t + a 6 - z + a 6 )
    ^ r
}

// the alloca `line` loads a bool into `reg` from (`  <reg> = load i1, i1* %g`
// or `ptr %g`), or ``
@ __td_bool_src s line s reg → String {
    : ( Slice u ) t ( slice_of_str line )
    : i n ( slice_len [u] t )
    : i rn ( nurl_str_len reg )
    ? | < n + rn 14 ! & ( ll_at t 2 reg ) ( ll_at t + 2 rn ` = load i1, ` ) { ^ ( string_new ) } {}
    : String w ( ll_last_word line )
    ? ! ( string_starts_with w `%` ) { ^ ( string_new ) } {}
    ^ w
}

// is `g` a guard of the frame: an `i1` alloca of f that every line naming
// it only stores a constant into or loads (its value is then known on each
// path the walk follows, `nflag_v`, and nothing else can change it)?
@ __td_const_bool LlFn f s g → b {
    : ~ b alloca F
    : i nb ( vec_len [LlBlock] . f blocks )
    : String al ( string_from `  ` ) ( string_push_str al g ) ( string_push_str al ` = alloca i1` )
    : ~ i k 0
    ~ < k nb {
        : LlBlock b ( vec_at [LlBlock] . f blocks k )
        : i nl ( vec_len [String] . b lines )
        : ~ i q 0
        ~ < q nl {
            : s ln ( string_data ( vec_at [String] . b lines q ) )
            ? ( ll_has_reg_tok ln g ) {
                ? ( string_starts_with ( vec_at [String] . b lines q ) ( string_data al ) ) { = alloca T } {
                    : LlFlagStore fs ( ll_store_flag ln )
                    : LlLoad ld ( ll_parse_load ln )
                    : b is_const_store & == . fs kind 1 ( nc_is . fs ptr g )
                    : b is_load & & == . ld status 1 ( nc_is . ld ty `i1` ) ( nc_is . ld ptr g )
                    ? ! | is_const_store is_load { ^ F } {}
                }
            } {}
            = q + q 1
        }
        = k + k 1
    }
    ^ alloca
}

// is block b's terminator a `br i1` on a guard of the frame loaded in b?
// (`guards`: the answers so far, 1 a guard, 0 not)
@ __td_guard_br LlFn f LlBlock b ( HashMap String i ) guards → b {
    : i ti ( __td_term b )
    ? < ti 0 { ^ F } {}
    : String c ( __td_cond_reg ( string_data ( vec_at [String] . b lines ti ) ) )
    ? == 0 ( string_len c ) { ^ F } {}
    : ~ i k 0
    ~ < k ti {
        : String g ( __td_bool_src ( string_data ( vec_at [String] . b lines k ) ) ( string_data c ) )
        ? > ( string_len g ) 0 {
            ? ! ( ll_map_has guards ( string_data g ) ) {
                ( ll_map_set guards ( string_data g ) ? ( __td_const_bool f ( string_data g ) ) 1 0 )
            } {}
            ^ == ( ll_map_get guards ( string_data g ) ) 1
        } {}
        = k + k 1
    }
    ^ F
}

// `line` with every `label %X` whose X is in `ren` given the suffix
@ __td_relabel s line ( HashMap String i ) ren s suffix → String {
    : ( Slice u ) t ( slice_of_str line )
    : i n ( slice_len [u] t )
    : String o ( string_new )
    : ~ i a 0
    : ~ i k 0
    ~ < k n {
        ? ( ll_at t k `label %` ) {
            : ~ i z + k 7
            ~ & < z n ( ll_is_id_ch ( slice_byte t z ) ) { = z + z 1 }
            : String lab ( ll_cut t + k 7 - z + k 7 )
            ? ( ll_map_has ren ( string_data lab ) ) {
                ( string_push_window o t a - z a )
                ( string_push_str o suffix )
                = a z
            } {}
            = k z
        } { = k + k 1 }
    }
    ( string_push_window o t a - n a )
    ^ o
}

@ __td_block_copy LlBlock b ( HashMap String i ) ren s suffix b rename_self → LlBlock {
    : String lab ( string_clone . b label )
    ? rename_self { ( string_push_str lab suffix ) } {}
    : ( Vec String ) ls ( vec_new [String] )
    : i nl ( vec_len [String] . b lines )
    : ~ i k 0
    ~ < k nl {
        ( vec_push [String] ls ( __td_relabel ( string_data ( vec_at [String] . b lines k ) ) ren suffix ) )
        = k + k 1
    }
    ^ @ LlBlock { lab ls }
}

// One round on the blocks bs: the first join (in block order) whose region
// is guarded, copied per predecessor; F where there is none. (`f`: the
// function, whose allocas the guards are.)
@ __td_round LlFn f ( Vec LlBlock ) bs ( HashMap String i ) guards i round → ?( Vec LlBlock ) {
    : i nb ( vec_len [LlBlock] bs )
    : ( HashMap String i ) idx ( map_new [String i] )
    : ~ i k 0
    ~ < k nb { ( ll_map_set idx ( string_data . ( vec_at [LlBlock] bs k ) label ) k ) = k + k 1 }
    // successors and predecessors by index (a label not read: no copy)
    : ( Vec ( Vec i ) ) sc ( vec_new [( Vec i )] )
    : ( Vec ( Vec i ) ) pr ( vec_new [( Vec i )] )
    = k 0
    ~ < k nb { ( vec_push [( Vec i )] pr ( vec_new [i] ) ) = k + k 1 }
    = k 0
    ~ < k nb {
        : LlBlock b ( vec_at [LlBlock] bs k )
        : i ti ( __td_term b )
        : ( Vec i ) ss ( vec_new [i] )
        ? >= ti 0 {
            : ( Vec String ) ls ( __td_succs ( string_data ( vec_at [String] . b lines ti ) ) )
            : i nls ( vec_len [String] ls )
            : ~ i q 0
            ~ < q nls {
                : i si ( ll_map_get idx ( string_data ( vec_at [String] ls q ) ) )
                ? < si 0 { ^ @ ?( Vec LlBlock ) { F } } {}
                ( vec_push [i] ss si )
                : ( Vec i ) ps ( vec_at [( Vec i )] pr si )
                ? ! ( tv_vec_has_i ps k ) { ( vec_push [i] ps k ) } {}
                = q + q 1
            }
        } {}
        ( vec_push [( Vec i )] sc ss )
        = k + k 1
    }
    : ~ i j 1
    ~ < j nb {
        : ( Vec i ) pj ( vec_at [( Vec i )] pr j )
        : i npj ( vec_len [i] pj )
        ? >= npj 2 {
            // the region: what j reaches, never j again
            : ( Vec i ) reg ( vec_new [i] )
            : ( Vec b ) seen ( vec_new [b] )
            : ~ i q 0
            ~ < q nb { ( vec_push [b] seen F ) = q + q 1 }
            : ( Vec i ) st ( vec_new [i] )
            ( vec_push [i] st j )
            : ~ b ok T
            ~ & ok > ( vec_len [i] st ) 0 {
                : i x ?? ( vec_pop [i] st ) { T v → v F → -1 }
                ? ! ( vec_at [b] seen x ) {
                    ( vec_set [b] seen x T )
                    ( vec_push [i] reg x )
                    : ( Vec i ) xs ( vec_at [( Vec i )] sc x )
                    : i nxs ( vec_len [i] xs )
                    : ~ i r 0
                    ~ < r nxs {
                        : i y ( vec_at [i] xs r )
                        ? == y j { = ok F } {}
                        ( vec_push [i] st y )
                        = r + r 1
                    }
                    ? > ( vec_len [i] reg ) 60 { = ok F } {}
                } {}
            }
            : i nr ( vec_len [i] reg )
            ? > * nr npj 400 { = ok F } {}
            : ~ b guarded F
            = q 0
            ~ & ok < q nr {
                : LlBlock rb ( vec_at [LlBlock] bs ( vec_at [i] reg q ) )
                ? ( __td_guard_br f rb guards ) { = guarded T } {}
                : i nrl ( vec_len [String] . rb lines )
                : ~ i r 0
                ~ < r nrl {
                    ? >= ( nurl_str_find ( string_data ( vec_at [String] . rb lines r ) ) ` = phi ` ) 0 { = ok F } {}
                    = r + r 1
                }
                = q + q 1
            }
            ? & ok guarded {
                // copy the region once per predecessor
                : ( HashMap String i ) in_reg ( map_new [String i] )
                = q 0
                ~ < q nr { ( ll_map_set in_reg ( string_data . ( vec_at [LlBlock] bs ( vec_at [i] reg q ) ) label ) 1 ) = q + q 1 }
                : ( HashMap String i ) only_j ( map_new [String i] )
                ( ll_map_set only_j ( string_data . ( vec_at [LlBlock] bs j ) label ) 1 )
                : ( Vec LlBlock ) nbs ( vec_new [LlBlock] )
                = q 0
                ~ < q nb {
                    ? ! ( vec_at [b] seen q ) {
                        : i pk ( tv_vec_index_i pj q )
                        ? >= pk 0 {
                            // a predecessor: its branch to j goes to its own copy
                            : String sfx ( string_from `.td` )
                            ( string_push_int sfx round ) ( string_push_char sfx 95 ) ( string_push_int sfx pk )
                            ( vec_push [LlBlock] nbs ( __td_block_copy ( vec_at [LlBlock] bs q ) only_j ( string_data sfx ) F ) )
                        } {
                            : LlBlock ob ( vec_at [LlBlock] bs q )
                            ( vec_push [LlBlock] nbs @ LlBlock { ( string_clone . ob label ) ( vec_clone [String] . ob lines ) } )
                        }
                    } {}
                    = q + q 1
                }
                : ~ i pk 0
                ~ < pk npj {
                    : String sfx ( string_from `.td` )
                    ( string_push_int sfx round ) ( string_push_char sfx 95 ) ( string_push_int sfx pk )
                    : ~ i r 0
                    ~ < r nr {
                        ( vec_push [LlBlock] nbs ( __td_block_copy ( vec_at [LlBlock] bs ( vec_at [i] reg r ) ) in_reg ( string_data sfx ) T ) )
                        = r + r 1
                    }
                    = pk + pk 1
                }
                ^ @ ?( Vec LlBlock ) { T nbs }
            } {}
        } {}
        = j + j 1
    }
    ^ @ ?( Vec LlBlock ) { F }
}

// f with each guarded join's region copied per predecessor, or F where
// there is none (the common case: nothing is copied)
@ __tv_tail_dup LlFn f → ?LlFn {
    : ( HashMap String i ) guards ( map_new [String i] )
    // (a guard read anywhere, or nothing to do)
    : i nb0 ( vec_len [LlBlock] . f blocks )
    : ~ b any F
    : ~ i k 0
    ~ & < k nb0 ! any {
        ? ( __td_guard_br f ( vec_at [LlBlock] . f blocks k ) guards ) { = any T } {}
        = k + k 1
    }
    ? ! any { ^ @ ?LlFn { F } } {}
    // (copies are named `<label>.td<round>_<k>`, unique among themselves;
    // a function whose own labels already hold `.td` is not copied, so no
    // copy can take an existing block's name)
    = k 0
    ~ < k nb0 {
        ? ( string_contains . ( vec_at [LlBlock] . f blocks k ) label `.td` ) { ^ @ ?LlFn { F } } {}
        = k + k 1
    }
    // (at most 32 rounds, and no round's copy past four times the
    // function's blocks and 256 more, the first's included: a retry costs a
    // bounded walk; a round past the bound is dropped, the last within it
    // kept)
    : i cap_bl + * 4 nb0 256
    : ~ ( Vec LlBlock ) bs ?? ( __td_round f . f blocks guards 0 ) {
        T nb → nb
        F → { ^ @ ?LlFn { F } }
    }
    ? > ( vec_len [LlBlock] bs ) cap_bl { ^ @ ?LlFn { F } } {}
    : ~ i round 1
    : ~ b more T
    ~ & more < round 32 {
        ?? ( __td_round f bs guards round ) {
            T nb → {
                ? > ( vec_len [LlBlock] nb ) cap_bl { = more F } { = bs nb }
            }
            F → { = more F }
        }
        = round + round 1
    }
    ^ @ ?LlFn { T @ LlFn { ( string_clone . f name ) ( vec_clone [String] . f params ) ( vec_clone [String] . f ptypes ) . f unread bs ( vec_clone [String] . f slots ) } }
}

// ── Loop peeling (AGORA-1106) ────────────────────────────────────────
//
// A loop that registers a value with the panic journal in its body meets
// its header twice in different journal states: from outside, before the
// first registration, and along its back-edge, registered. D's join keeps
// the journal exact, so the two never meet. Peeling the first round
// copies the loop's blocks once (`<label>.lp<k>`): the entry edges go to
// the copy, whose back-edges go to the original header, which then meets
// only states after a round. The paths are the original's, block for
// block. Applied to a header whose loop (the blocks it reaches that reach
// it) holds a journal registration and no `phi`, has an entry from outside
// and at most 60 blocks; at most 4 loops.
@ __lp_round ( Vec LlBlock ) bs i round ( HashMap String i ) peeled → ?( Vec LlBlock ) {
    : i nb ( vec_len [LlBlock] bs )
    : ( HashMap String i ) idx ( map_new [String i] )
    : ~ i k 0
    ~ < k nb { ( ll_map_set idx ( string_data . ( vec_at [LlBlock] bs k ) label ) k ) = k + k 1 }
    : ( Vec ( Vec i ) ) sc ( vec_new [( Vec i )] )
    : ( Vec ( Vec i ) ) pr ( vec_new [( Vec i )] )
    = k 0
    ~ < k nb { ( vec_push [( Vec i )] pr ( vec_new [i] ) ) = k + k 1 }
    = k 0
    ~ < k nb {
        : LlBlock b ( vec_at [LlBlock] bs k )
        : i ti ( __td_term b )
        : ( Vec i ) ss ( vec_new [i] )
        ? >= ti 0 {
            : ( Vec String ) ls ( __td_succs ( string_data ( vec_at [String] . b lines ti ) ) )
            : i nls ( vec_len [String] ls )
            : ~ i q 0
            ~ < q nls {
                : i si ( ll_map_get idx ( string_data ( vec_at [String] ls q ) ) )
                ? < si 0 { ^ @ ?( Vec LlBlock ) { F } } {}
                ( vec_push [i] ss si )
                : ( Vec i ) ps ( vec_at [( Vec i )] pr si )
                ? ! ( tv_vec_has_i ps k ) { ( vec_push [i] ps k ) } {}
                = q + q 1
            }
        } {}
        ( vec_push [( Vec i )] sc ss )
        = k + k 1
    }
    : ~ i j 1
    ~ < j nb {
        : s jl ( string_data . ( vec_at [LlBlock] bs j ) label )
        // (a header not peeled already: copies and peeled headers are not
        // peeled again)
        ? & ! ( string_contains . ( vec_at [LlBlock] bs j ) label `.lp` ) ! ( ll_map_has peeled jl ) {
            // forward from j, then back to j over predecessors: the loop
            : ( Vec b ) fw ( vec_new [b] )
            : ( Vec b ) bw ( vec_new [b] )
            : ~ i q 0
            ~ < q nb { ( vec_push [b] fw F ) ( vec_push [b] bw F ) = q + q 1 }
            : ( Vec i ) st ( vec_new [i] )
            ( vec_push [i] st j )
            ~ > ( vec_len [i] st ) 0 {
                : i x ?? ( vec_pop [i] st ) { T v → v F → -1 }
                ? ! ( vec_at [b] fw x ) {
                    ( vec_set [b] fw x T )
                    : ( Vec i ) xs ( vec_at [( Vec i )] sc x )
                    : ~ i r 0
                    ~ < r ( vec_len [i] xs ) { ( vec_push [i] st ( vec_at [i] xs r ) ) = r + r 1 }
                } {}
            }
            : ( Vec i ) st2 ( vec_new [i] )
            : ( Vec i ) pj ( vec_at [( Vec i )] pr j )
            : ~ i r0 0
            ~ < r0 ( vec_len [i] pj ) { ( vec_push [i] st2 ( vec_at [i] pj r0 ) ) = r0 + r0 1 }
            ~ > ( vec_len [i] st2 ) 0 {
                : i x ?? ( vec_pop [i] st2 ) { T v → v F → -1 }
                ? & ( vec_at [b] fw x ) ! ( vec_at [b] bw x ) {
                    ( vec_set [b] bw x T )
                    ? != x j {
                        : ( Vec i ) xp ( vec_at [( Vec i )] pr x )
                        : ~ i r 0
                        ~ < r ( vec_len [i] xp ) { ( vec_push [i] st2 ( vec_at [i] xp r ) ) = r + r 1 }
                    } {}
                } {}
            }
            // (j on its own cycle: a back-edge reached it)
            ? ( vec_at [b] bw j ) {
                : ( Vec i ) lp ( vec_new [i] )
                = q 0
                ~ < q nb { ? ( vec_at [b] bw q ) { ( vec_push [i] lp q ) } {} = q + q 1 }
                : i nl ( vec_len [i] lp )
                : ~ b entry F
                = q 0
                ~ < q ( vec_len [i] pj ) { ? ! ( vec_at [b] bw ( vec_at [i] pj q ) ) { = entry T } {} = q + q 1 }
                // (entered through its header only: a loop block other than
                // the header with a predecessor outside the loop would be
                // entered before the round the peel copies)
                : ~ b one_door T
                = q 0
                ~ < q nl {
                    : i lx ( vec_at [i] lp q )
                    ? != lx j {
                        : ( Vec i ) lxp ( vec_at [( Vec i )] pr lx )
                        : ~ i r1 0
                        ~ < r1 ( vec_len [i] lxp ) { ? ! ( vec_at [b] bw ( vec_at [i] lxp r1 ) ) { = one_door F } {} = r1 + r1 1 }
                    } {}
                    = q + q 1
                }
                : ~ b ok & & entry one_door <= nl 60
                : ~ b journaled F
                = q 0
                ~ & ok < q nl {
                    : LlBlock lb ( vec_at [LlBlock] bs ( vec_at [i] lp q ) )
                    : i nll ( vec_len [String] . lb lines )
                    : ~ i r 0
                    ~ < r nll {
                        : s ln ( string_data ( vec_at [String] . lb lines r ) )
                        ? >= ( nurl_str_find ln ` = phi ` ) 0 { = ok F } {}
                        ? >= ( nurl_str_find ln `@nurl_journal_push_drop2(` ) 0 { = journaled T } {}
                        = r + r 1
                    }
                    = q + q 1
                }
                ? & ok journaled {
                    ( ll_map_set peeled jl 1 )
                    : String sfx ( string_from `.lp` )
                    ( string_push_int sfx round )
                    // (inside the copy every loop block but the header is the
                    // copy's; its back-edges go to the original header)
                    : ( HashMap String i ) ren ( map_new [String i] )
                    : ( HashMap String i ) only_j ( map_new [String i] )
                    ( ll_map_set only_j jl 1 )
                    = q 0
                    ~ < q nl {
                        : i x ( vec_at [i] lp q )
                        ? != x j { ( ll_map_set ren ( string_data . ( vec_at [LlBlock] bs x ) label ) 1 ) } {}
                        = q + q 1
                    }
                    : ( Vec LlBlock ) nbs ( vec_new [LlBlock] )
                    = q 0
                    ~ < q nb {
                        : LlBlock ob ( vec_at [LlBlock] bs q )
                        ? & ( tv_vec_has_i pj q ) ! ( vec_at [b] bw q ) {
                            // an entry from outside: into the peeled round
                            ( vec_push [LlBlock] nbs ( __td_block_copy ob only_j ( string_data sfx ) F ) )
                        } {
                            ( vec_push [LlBlock] nbs @ LlBlock { ( string_clone . ob label ) ( vec_clone [String] . ob lines ) } )
                        }
                        = q + q 1
                    }
                    = q 0
                    ~ < q nl {
                        : LlBlock cb ( __td_block_copy ( vec_at [LlBlock] bs ( vec_at [i] lp q ) ) ren ( string_data sfx ) T )
                        ( vec_push [LlBlock] nbs cb )
                        = q + q 1
                    }
                    ^ @ ?( Vec LlBlock ) { T nbs }
                } {}
            } {}
        } {}
        = j + j 1
    }
    ^ @ ?( Vec LlBlock ) { F }
}

// f with up to 4 journaled loops peeled once, or F where there is none
// (AGORA-1106) `reg`, an aggregate an insertvalue builds on, and what it was
// built from, into `al` where it carries fresh values (review of github#2533)
@ __tv_anc_add ( Vec String ) al ( HashMap String i ) anc_ix ( Vec ( Vec String ) ) anc_l ( HashMap String i ) tmpn s reg → v {
    ? <= ( ll_map_get tmpn reg ) 0 { ^ } {}
    ( vec_push [String] al ( string_from reg ) )
    : i ix ( ll_map_get anc_ix reg )
    ? < ix 0 { ^ } {}
    : ( Vec String ) ra ( vec_at [( Vec String )] anc_l ix )
    : i n ( vec_len [String] ra )
    : ~ i k 0
    ~ < k n { ( vec_push [String] al ( string_clone ( vec_at [String] ra k ) ) ) = k + k 1 }
}

// Whether `reg`'s ancestry (__tv_anc_add) names a register of aggregate `pag`
@ __tv_anc_of ( HashMap String i ) anc_ix ( Vec ( Vec String ) ) anc_l ( HashMap String i ) agg_of s reg i pag → b {
    : i ix ( ll_map_get anc_ix reg )
    ? < ix 0 { ^ F } {}
    : ( Vec String ) ra ( vec_at [( Vec String )] anc_l ix )
    : i n ( vec_len [String] ra )
    : ~ i k 0
    ~ < k n {
        ? == ( ll_map_get agg_of ( string_data ( vec_at [String] ra k ) ) ) pag { ^ T } {}
        = k + k 1
    }
    ^ F
}

// (AGORA-2051) Does the literal `r` carry the new result of a call that no slot of the journal
// holds (`lit_held`: the slot it, or a literal it is in, was stored into; 1000000: put where it
// lives in the block that makes it; 1000001 and the block `cur`: earlier in this one)?
@ __tv_lit_loose TvAbs abs TvPtrInfo pi ( HashMap String i ) tmp_roots ( HashMap String i ) lit_held i cur s r → b {
    : ~ ( Vec String ) work ( vec_new [String] )
    ( vec_push [String] work ( string_from r ) )
    // (a register put into two fields is asked about once)
    : ( HashMap String i ) met ( map_new [String i] )
    ~ T {
        : String at ?? ( vec_pop [String] work ) { T x → x F → { ^ F } }
        : i di ? ( ll_map_has met ( string_data at ) ) -1 ( ll_map_get . pi def_idx ( string_data at ) )
        ( ll_map_set met ( string_data at ) 1 )
        : i hs ( ll_map_get lit_held ( string_data at ) )
        ? && && && >= di 0 != hs 1000000 != hs + 1000001 cur ! && >= hs 0 ( tv_vec_has_i . abs jr hs ) {
            : String ln ( string_clone at )
            ( string_push_str ln ` = ` )
            ( string_push_str ln ( string_data ( vec_at [String] . pi def_rhs di ) ) )
            : LlInsert ins ( ll_insertvalue ( string_data ln ) )
            ? . ins ok {
                ( vec_push [String] work . ins base_reg )
                ( vec_push [String] work . ins elt_reg )
            } {
                // (a call's result a literal carries is marked 2)
                ? == 2 ( ll_map_get tmp_roots ( string_data at ) ) { ^ T } {}
            }
        } {}
    }
    ^ F
}

// …and is there such a literal (`tmp_roots` 3)? A copy of a struct's first part, where that of
// the next one stops: nothing would release it. Asked at each panic point, what the call takes
// for its own handed over.
@ __tv_lits_loose TvAbs abs TvPtrInfo pi ( HashMap String i ) tmp_roots ( HashMap String i ) lit_fresh ( HashMap String i ) lit_held i cur → b {
    ? == 0 ( map_len [String i] lit_fresh ) { ^ F } {}
    : ( Vec String ) rs ( map_keys [String i] lit_fresh )
    : ~ i k 0
    ~ < k ( vec_len [String] rs ) {
        : s r ( string_data ( vec_at [String] rs k ) )
        ? && == 3 ( ll_map_get tmp_roots r ) ( __tv_lit_loose abs pi tmp_roots lit_held cur r ) { ^ T } {}
        = k + k 1
    }
    ^ F
}

// (AGORA-2134) At a return of `val`, is there a literal that carries a call's new result and has gone
// nowhere (`tmp_roots` 3; `lit_held`: stored somewhere), other than the one returned? (One that a `phi` joins is
// the value of the `phi`, and one whose pointer an enum packs is the enum's.) Nothing would release it.
@ __tv_lits_left TvPtrInfo pi ( HashMap String i ) tmp_alias ( Vec String ) tmp_src ( HashMap String i ) tmp_roots ( HashMap String i ) lit_fresh ( HashMap String i ) lit_held s val → b {
    ? == 0 ( map_len [String i] lit_fresh ) { ^ F } {}
    : String own ( __tv_tmp_root tmp_alias tmp_src val )
    : ( Vec String ) rs ( map_keys [String i] lit_fresh )
    : ~ i k 0
    ~ < k ( vec_len [String] rs ) {
        : String r ( vec_at [String] rs k )
        ? && && == 3 ( ll_map_get tmp_roots ( string_data r ) ) ! ( ll_map_has lit_held ( string_data r ) ) && ! ( string_eq r own ) ! ( __tv_joined pi ( string_data r ) ) { ^ T } {}
        = k + k 1
    }
    ^ F
}

// Does a `phi` take register `r`, or an enum the one pointer in it, as a number (`ptrtoint` of a part)?
@ __tv_joined TvPtrInfo pi s r → b {
    : i n ( vec_len [String] . pi def_rhs )
    : ( HashMap String i ) parts ( map_new [String i] )
    : ( Vec String ) regs ( map_keys [String i] . pi def_idx )
    : ~ i k 0
    ~ < k ( vec_len [String] regs ) {
        : s w ( string_data ( vec_at [String] regs k ) )
        : String d ( vec_at [String] . pi def_rhs ( ll_map_get . pi def_idx w ) )
        ? && ( string_starts_with d `extractvalue ` ) ( ll_has_reg_tok ( string_data d ) r ) { ( ll_map_set parts w 1 ) } {}
        = k + k 1
    }
    = k 0
    ~ < k n {
        : String d ( vec_at [String] . pi def_rhs k )
        ? && ( string_starts_with d `phi ` ) ( ll_has_reg_tok ( string_data d ) r ) { ^ T } {}
        ? && ( string_starts_with d `ptrtoint ` ) ( ll_names_one ( string_data d ) parts ) { ^ T } {}
        = k + k 1
    }
    ^ F
}

// The new results that the literal `lit` carries, where `f` lends it to one call and names it
// nowhere else, and lets go of each of them by its own name (`@__dropifv_T(i1 true, T %r)`), which
// is otherwise put in the literal and in a slot of the journal's alone. Empty where that is not so.
@ __tv_lit_parts LlFn f ( HashMap String i ) def_idx ( Vec String ) def_rhs ( HashMap String i ) tmp_roots ( HashMap String i ) slot_idx ( Vec b ) slot_jonly s lit → ( Vec String ) {
    : ~ ( Vec String ) out ( vec_new [String] )
    : ~ ( Vec String ) work ( vec_new [String] )
    ( vec_push [String] work ( string_from lit ) )
    : ~ b more T
    ~ more {
        ?? ( vec_pop [String] work ) {
            T at → {
                : i di ( ll_map_get def_idx ( string_data at ) )
                ? >= di 0 {
                    : String ln ( string_clone at )
                    ( string_push_str ln ` = ` )
                    ( string_push_str ln ( string_data ( vec_at [String] def_rhs di ) ) )
                    : LlInsert ins ( ll_insertvalue ( string_data ln ) )
                    ? . ins ok {
                        // (named by the line that makes it and by the one that takes it)
                        ? != 2 ( __tv_lines_naming f ( string_data at ) ) { ^ ( vec_new [String] ) } {}
                        ( vec_push [String] work . ins base_reg )
                        ( vec_push [String] work . ins elt_reg )
                    } {
                        ? == 2 ( ll_map_get tmp_roots ( string_data at ) ) {
                            ? ! ( __tv_part_let_go f slot_idx slot_jonly ( string_data at ) ) { ^ ( vec_new [String] ) } {}
                            ( vec_push [String] out ( string_clone at ) )
                        } {}
                    }
                } {}
            }
            F → { = more F }
        }
    }
    ^ out
}

@ __tv_lines_naming LlFn f s r → i {
    : ~ i n 0
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            ? ( ll_has_reg_tok ( string_data ( vec_at [String] ls j ) ) r ) { = n + n 1 } {}
            = j + j 1
        }
        = b + b 1
    }
    ^ n
}

// Is `r` made by a line, put in one literal, kept in slots of the journal's alone, released by its
// name whatever happens, and named nowhere else?
@ __tv_part_let_go LlFn f ( HashMap String i ) slot_idx ( Vec b ) slot_jonly s r → b {
    : ~ i puts 0
    : ~ i lets 0
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : s l ( string_data ( vec_at [String] ls j ) )
            ? ( ll_has_reg_tok l r ) {
                : ~ i e 0
                : b made ?? ( ll_lhs_reg ( slice_of_str l ) e ) { T d → ( nc_is d r ) F → F }
                : LlStore st ( ll_parse_store l )
                : i si ? == . st status 1 ( ll_map_get slot_idx ( string_data . st ptr ) ) -1
                ? made {} {
                    ? && >= ( nurl_str_find l ` = insertvalue ` ) 0 == puts 0 { = puts 1 } {
                        ? >= ( nurl_str_find l `call void @__dropifv_` ) 0 {
                            ? < ( nurl_str_find l `(i1 true, ` ) 0 { ^ F } {}
                            = lets + lets 1
                        } { ? | < si 0 ! && >= si 0 ( vec_at [b] slot_jonly ? >= si 0 si 0 ) { ^ F } {} }
                    }
                }
            } {}
            = j + j 1
        }
        = b + b 1
    }
    ^ && == puts 1 > lets 0
}

// Before a panic point (a call that may panic, or a destructor that may):
// deferred flag clears land, journaled flags must be the slots' own, and no
// aggregate may be owed a hand-on that a journal entry covers only in part
// or past a fresh value it carries. Returns why the function is refused, or
// "" (review of github#2534: shared by both panic points).
@ __tv_panic_prep inout TvAbs abs ( Vec TvOp ) ops TvMeta meta ( Vec b ) def_off i n_alloca b has_forget ( Vec b ) slot_uncond ( Vec String ) flag_names ( Vec b ) slot_jonly inout String lax_mis → String {
    // Flush any deferred flag clears before a panicking call (no load arrived before panic!)
    : ~ i di_p 0
    ~ < di_p n_alloca {
        ? ( vec_at [b] def_off di_p ) {
            ( vec_set [b] def_off di_p F )
            : TvOp oop_p @ TvOp { OP_OFF di_p 0 }
            ( vec_push [TvOp] ops oop_p )
            ? ! ( tv_step_abs abs oop_p ) {
                ? | | ( vec_at [b] . meta slot_unk di_p ) ( vec_at [b] . meta slot_mearly di_p ) has_forget {
                    ^ ( string_from `flag cleared with value handed nowhere before panicking call` )
                } {}
                ( __tv_soft_last abs ops lax_mis `flag cleared while slot owned its value before panicking call` )
            } {}
        } {}
        = di_p + di_p 1
    }
    // Check registered flags match expected drop flags first
    : ~ i si 0
    ~ < si n_alloca {
        : String jf ( string_clone ( vec_at [String] . meta jr_flag si ) )
        ? > ( string_len jf ) 0 {
            : s exp_f ? ( vec_at [b] slot_uncond si ) `null` ( string_data ( vec_at [String] flag_names si ) )
            ? ! ( nc_is jf exp_f ) {
                ? == 0 ( string_len lax_mis ) { = lax_mis ( string_from `slot journaled with wrong drop flag at panicking call` ) } {}
            } {}
        } {}
        = si + si 1
    }
    // Check partial-aggregate-held-by-one-member-registration (`jpart.ll`)
    : ( Vec String ) aks ( map_keys [String i] . meta agg_of )
    : i nak ( vec_len [String] aks )
    : ~ i aki 0
    ~ < aki nak {
        : i ai ( ll_map_get . meta agg_of ( string_data ( vec_at [String] aks aki ) ) )
        : ( Vec i ) mems ( vec_at [( Vec i )] . meta agg_lists ai )
        : i nm ( vec_len [i] mems )
        : ~ b any_jr F
        : ~ b any_not_jr F
        : ~ b any_jonly_only F
        : ~ i mi 0
        ~ < mi nm {
            : i ms ( vec_at [i] mems mi )
            : i mg ( tv_ss_grp abs ms )
            ? >= mg 0 {
                // Check if mg is held by any slot in abs.jr, and whether any non-jonly alloca owns mg
                : ~ b in_jr F
                : ~ b has_real_owner F
                : i nj ( vec_len [i] . abs jr )
                : ~ i ji 0
                ~ < ji nj {
                    : i js ( vec_at [i] . abs jr ji )
                    ? == ( tv_ss_grp abs js ) mg {
                        = in_jr T
                        ? & < js n_alloca ! ( vec_at [b] slot_jonly js ) { = has_real_owner T } {}
                    } {}
                    = ji + ji 1
                }
                ? in_jr {
                    = any_jr T
                    ? ! has_real_owner { = any_jonly_only T } {}
                } {
                    = any_not_jr T
                }
            } {}
            = mi + mi 1
        }
        // (AGORA-1106) a journal-only registration covers an
        // aggregate only where it carries nothing outside the
        // journaled groups: no fresh value of its own
        : s akn ( string_data ( vec_at [String] aks aki ) )
        : b carries ? ( ll_map_has . meta agg_tmpn akn ) > ( ll_map_get . meta agg_tmpn akn ) 0 F
        ? | & any_jr any_not_jr & any_jonly_only | carries any_not_jr {
            ^ ( string_from `an aggregate owed a hand-on at a panicking call, held by a registration of one value it carries` )
        } {}
        = aki + aki 1
    }
    ^ ( string_new )
}

// (AGORA-1106) Do the lines after `k` in `blk`, up to the next that does
// anything, set `flag` false, with at most `slot`'s registration with the
// panic journal under `flag` before it? Then the flag set true at `k` is never read: no panicking
// call, load or use comes between, and the slot never owns what it holds.
@ __tv_flag_true_then_off LlBlock blk i k s slot s flag → b {
    : i nl ( vec_len [String] . blk lines )
    : ~ i j + k 1
    : String jp ( string_from `call void @nurl_journal_push_drop2(ptr ` )
    ( string_push_str jp slot )
    ( string_push_str jp `, ptr ` )
    ( string_push_str jp flag )
    ( string_push_str jp `, ` )
    : ~ b pushed F
    ~ < j nl {
        : String jl ( string_trim ( vec_at [String] . blk lines j ) )
        ? & > ( string_len jl ) 0 ! ( string_starts_with jl `;` ) {
            ? & ! pushed ( string_starts_with jl ( string_data jp ) ) { = pushed T } {
                : LlStore fs ( ll_parse_store ( string_data jl ) )
                ^ & & == . fs status 1 ( nc_is . fs ptr flag ) | ( nc_is . fs val `0` ) ( nc_is . fs val `false` )
            }
        } {}
        = j + j 1
    }
    ^ F
}

// Is `flag` true wherever it is read: is it named, past its alloca, by stores of
// `true` and by registrations of `slot` alone, each registration after a store in
// its own block?
@ __tv_flag_always LlFn f s slot s flag → b {
    : String al ( string_from flag ) ( string_push_str al ` = alloca i1` )
    : i nb ( vec_len [LlBlock] . f blocks )
    : ~ b any F
    : ~ i k 0
    ~ < k nb {
        : LlBlock kb ( vec_at [LlBlock] . f blocks k )
        : i nl ( vec_len [String] . kb lines )
        : ~ b on F
        : ~ i j 0
        ~ < j nl {
            : s ln ( string_data ( vec_at [String] . kb lines j ) )
            ? ( ll_has_reg_tok ln flag ) {
                : LlFlagStore fs ( ll_store_flag ln )
                : LlPair jp ( ll_jpush2 ln )
                ? && && == . fs kind 1 . fs val_bool ( nc_is . fs ptr flag ) { = on T } {
                    ? && && && == . jp status 1 ( nc_is . jp a slot ) ( nc_is . jp b flag ) on { = any T } {
                        ? ! ( string_starts_with ( string_trim ( string_from ln ) ) ( string_data al ) ) { ^ F } {}
                    }
                }
            } {}
            = j + j 1
        }
        = k + k 1
    }
    ^ any
}

@ __tv_loop_peel LlFn f → ?LlFn {
    : i nb0 ( vec_len [LlBlock] . f blocks )
    : ~ i k 0
    // (a function that registers nothing with the panic journal has no loop
    // to peel: no candidate search, review of github#2533)
    : ~ b any_reg F
    ~ < k nb0 {
        : LlBlock kb ( vec_at [LlBlock] . f blocks k )
        ? ( string_contains . kb label `.lp` ) { ^ @ ?LlFn { F } } {}
        : i nkl ( vec_len [String] . kb lines )
        : ~ i kl 0
        ~ & ! any_reg < kl nkl {
            ? >= ( nurl_str_find ( string_data ( vec_at [String] . kb lines kl ) ) `@nurl_journal_push_drop2(` ) 0 { = any_reg T } {}
            = kl + kl 1
        }
        = k + k 1
    }
    ? ! any_reg { ^ @ ?LlFn { F } } {}
    : ( HashMap String i ) peeled ( map_new [String i] )
    : ~ ( Vec LlBlock ) bs ?? ( __lp_round . f blocks 0 peeled ) {
        T nb → nb
        F → { ^ @ ?LlFn { F } }
    }
    : ~ i round 1
    : ~ b more T
    ~ & more < round 4 {
        ?? ( __lp_round bs round peeled ) {
            T nb → { = bs nb }
            F → { = more F }
        }
        = round + round 1
    }
    ^ @ ?LlFn { T @ LlFn { ( string_clone . f name ) ( vec_clone [String] . f params ) ( vec_clone [String] . f ptypes ) . f unread bs ( vec_clone [String] . f slots ) } }
}

// The raw texts the function puts into structs (`raw_vw`, below): an `i8*` loaded
// from a raw text's slot, or the one stored into it, put into a value of a named
// struct type that owns something, where __tv_raw_view says that the struct is
// done with before the text is. `vw_name`: what may hold such a struct.
@ __tv_raw_views LlFn f LlMod m TvCtx ctx TvPtrInfo pinfo ( HashMap String i ) raw_slots ( HashMap String i ) raw_vw ( HashMap String i ) vw_name → v {
    // register → the line that names it a raw text, and that text's slot
    : ( HashMap String i ) txt ( map_new [String i] )
    : ( Vec String ) txt_slot ( vec_new [String] )
    : ( Vec i ) txt_li ( vec_new [i] )
    : i nall ( vec_len [String] . pinfo all_lines )
    : ~ i li 0
    ~ < li nall {
        : s ls ( string_data ( vec_at [String] . pinfo all_lines li ) )
        : i lk ( __tv_line_kind ls )
        : ~ String reg ( string_new )
        : ~ String slot ( string_new )
        ? == lk 1 {
            : LlLoad ld ( ll_parse_load ls )
            ? && && == . ld status 1 ( nc_is . ld ty `i8*` ) ( ll_map_has raw_slots ( string_data . ld ptr ) ) { = reg ( string_clone . ld reg ) = slot ( string_clone . ld ptr ) } {}
        } {}
        ? == lk 2 {
            : LlStore st ( ll_parse_store ls )
            ? && && == . st status 1 ( ll_is_reg ( string_data . st val ) ) ( ll_map_has raw_slots ( string_data . st ptr ) ) { = reg ( string_clone . st val ) = slot ( string_clone . st ptr ) } {}
        } {}
        ? > ( string_len reg ) 0 {
            ( ll_map_set txt ( string_data reg ) ( vec_len [i] txt_li ) )
            ( vec_push [String] txt_slot slot )
            ( vec_push [i] txt_li li )
        } {}
        = li + li 1
    }
    ? == ( vec_len [i] txt_li ) 0 { ^ } {}
    = li 0
    ~ < li nall {
        : s ls ( string_data ( vec_at [String] . pinfo all_lines li ) )
        ? && == ( __tv_line_kind ls ) 4 ( string_contains ( vec_at [String] . pinfo all_lines li ) `insertvalue %` ) {
            : LlInsert mi ( ll_insertvalue ls )
            : i tx ? . mi ok ( ll_map_get txt ( string_data . mi elt_reg ) ) -1
            ? && && >= tx 0 ( nc_is ( __tv_ins_elt_ty ls ) `i8*` ) ( tv_owns ctx m ( string_data ( __tv_ins_agg_ty ls ) ) ) {
                : String slot ( string_clone ( vec_at [String] txt_slot tx ) )
                ? ( __tv_raw_rel_after f li slot ) {
                    ?? ( __tv_raw_view f . pinfo all_lines li ( vec_at [i] txt_li tx ) slot . mi elt_reg . mi res ) {
                        T names → {
                            ( ll_map_set raw_vw ( string_data . mi res ) 1 )
                            : i nn ( vec_len [String] names )
                            : ~ i k 0
                            ~ < k nn { ( ll_map_set vw_name ( string_data ( vec_at [String] names k ) ) 1 ) = k + k 1 }
                        }
                        F → {}
                    }
                } {}
            } {}
        } {}
        = li + li 1
    }
}

// The type of the aggregate an `insertvalue` line changes: `insertvalue %W %r, …`.
@ __tv_ins_agg_ty s ls → String {
    : i p ( nurl_str_find ls `insertvalue ` )
    ? < p 0 { ^ ( string_new ) } {}
    : ( Slice u ) t ( slice_of_str ls )
    : ( Vec String ) parts ( ll_split_top t + p 12 ( slice_len [u] t ) )
    ? < ( vec_len [String] parts ) 1 { ^ ( string_new ) } {}
    ^ ( __tv_typed_ty ( string_data ( vec_at [String] parts 0 ) ) )
}

// What __tv_lines_on looks for.
: i TV_ON_GONE 0
: i TV_ON_REGISTERED 1
: i TV_ON_USED 2

// The struct `res`, made at line `at` with the raw text `reg` of the slot `slot`
// in it, is done with before that text is: what may hold the struct, or a pointer
// into it (its registers and slots), by name. F where that is not read off the
// lines, and the text is a member of the struct as any owned value is.
//
// The text is `reg`'s from line `def` on, until a line that gives `slot` away: a
// release of it, a store of another text, anything else that names it and is no
// load. Past such a line none of the names is used again before it is made anew,
// so whatever reads the struct, its own destructor, a callee, a `ret`, reads the
// text while it is there, and no text put into the slot later is taken for it. The
// same past a registration of the slot after the struct is made: the journal would
// release the text before it runs the destructor.
@ __tv_raw_view LlFn f ( Vec String ) lines i at i def String slot String reg String res → ?( Vec String ) {
    : ( Vec String ) names ( vec_new [String] )
    // (the struct in a register, not stored yet: only stores and further
    // `insertvalue`s of it are read)
    : ( HashMap String i ) bare ( map_new [String i] )
    ( vec_push [String] names ( string_clone res ) )
    ( ll_map_set bare ( string_data res ) 1 )
    : i nall ( vec_len [String] lines )
    : ~ i k 0
    ~ < k ( vec_len [String] names ) {
        : String nm ( string_clone ( vec_at [String] names k ) )
        : b nb ( ll_map_has bare ( string_data nm ) )
        : ~ i li 0
        ~ < li nall {
            : String tl ( string_trim ( vec_at [String] lines li ) )
            : s ls ( string_data tl )
            ? && ! ( string_starts_with tl `;` ) ( ll_has_reg_tok ls ( string_data nm ) ) {
                : i lk ( __tv_line_kind ls )
                : String d ( _ll_def_reg tl )
                : b own ( nc_is d ( string_data nm ) )
                ? && && && nb ! own != lk 2 != lk 4 { ^ @ ?( Vec String ) { F } } {}
                // (handed to the caller: the text is not, nor is the struct done with)
                ? && == lk 6 ( string_starts_with tl `ret` ) { ^ @ ?( Vec String ) { F } } {}
                ? == lk 2 {
                    : LlStore st ( ll_parse_store ls )
                    ? != . st status 1 { ^ @ ?( Vec String ) { F } } {}
                    ? ( ll_has_reg_tok ( string_data . st val ) ( string_data nm ) ) {
                        // (kept in memory that is no slot of the function's)
                        ? ! ( __tv_has_alloca lines ( string_data . st ptr ) ) { ^ @ ?( Vec String ) { F } } {}
                        ? < ( _ll_ix_of names ( string_data . st ptr ) ) 0 { ( vec_push [String] names ( string_clone . st ptr ) ) } {}
                    } {}
                } {}
                ? && && > ( string_len d ) 0 ! own ! ( __tv_num_result ls ) {
                    ? == lk 4 { ( ll_map_set bare ( string_data d ) 1 ) } {}
                    ? < ( _ll_ix_of names ( string_data d ) ) 0 { ( vec_push [String] names ( string_clone d ) ) } {}
                } {}
            } {}
            = li + li 1
        }
        = k + k 1
    }
    : ( Vec i ) gone ( vec_new [i] )
    ? ! ( __tv_lines_on f lines def TV_ON_GONE slot reg gone ) { ^ @ ?( Vec String ) { F } } {}
    ? ! ( __tv_lines_on f lines at TV_ON_REGISTERED slot reg gone ) { ^ @ ?( Vec String ) { F } } {}
    ( vec_push [String] names ( string_clone reg ) )
    : i nn ( vec_len [String] names )
    : i ng ( vec_len [i] gone )
    : ~ i g 0
    ~ < g ng {
        : i gl ( vec_at [i] gone g )
        = k 0
        ~ < k nn {
            : String nm ( string_clone ( vec_at [String] names k ) )
            ? ( ll_has_reg_tok ( string_data ( vec_at [String] lines gl ) ) ( string_data nm ) ) { ^ @ ?( Vec String ) { F } } {}
            : ( Vec i ) used ( vec_new [i] )
            ? | ! ( __tv_lines_on f lines gl TV_ON_USED nm reg used ) > ( vec_len [i] used ) 0 { ^ @ ?( Vec String ) { F } } {}
            = k + k 1
        }
        = g + g 1
    }
    ^ @ ?( Vec String ) { T names }
}

// Does a line give a number, which shows no memory?
@ __tv_num_result s ls → b {
    : ( Slice u ) t ( slice_of_str ls )
    : i rp ( ll_rhs_pos t )
    ? < rp 0 { ^ F } {}
    ? ( ll_at t rp `icmp ` ) { ^ T } {}
    : ~ i p -1
    ? ( ll_at t rp `load ` ) { = p + rp 5 } {}
    ? ( ll_at t rp `call ` ) { = p + rp 5 } {}
    ? < p 0 { ^ F } {}
    ^ || || || || || ( ll_at t p `i64 ` ) ( ll_at t p `i64, ` ) ( ll_at t p `i32 ` ) ( ll_at t p `i1 ` ) ( ll_at t p `i1, ` ) ( ll_at t p `double ` )
}

@ __tv_has_alloca ( Vec String ) lines s slot → b {
    : String al ( string_from slot ) ( string_push_str al ` = alloca ` )
    : i n ( vec_len [String] lines )
    : ~ i k 0
    ~ < k n {
        ? ( string_starts_with ( string_trim ( vec_at [String] lines k ) ) ( string_data al ) ) { ^ T } {}
        = k + k 1
    }
    ^ F
}

// The lines a run may come to after line `at` of f (`lines`: those of its blocks,
// one after another), added to `out`:
//   TV_ON_GONE        that name the raw text slot `name` and are no load from it,
//                     no store of its own text `reg` and no registration;
//   TV_ON_REGISTERED  that register it with the panic journal;
//   TV_ON_USED        that use the register or slot `name` before it is made
//                     anew; the first is enough.
// F where a way on is not read.
@ __tv_lines_on LlFn f ( Vec String ) lines i at i what String name String reg ( Vec i ) out → b {
    : i nb ( vec_len [LlBlock] . f blocks )
    : ( HashMap String i ) idx ( map_new [String i] )
    : ( Vec i ) start ( vec_new [i] )
    : ( Vec b ) seen ( vec_new [b] )
    : ~ i b0 -1
    : ~ i base 0
    : ~ i k 0
    ~ < k nb {
        : LlBlock kb ( vec_at [LlBlock] . f blocks k )
        ( ll_map_set idx ( string_data . kb label ) k )
        ( vec_push [i] start base )
        ( vec_push [b] seen F )
        : i nl ( vec_len [String] . kb lines )
        ? && < b0 0 < at + base nl { = b0 k } {}
        = base + base nl
        = k + k 1
    }
    ? || < b0 0 != base ( vec_len [String] lines ) { ^ F } {}
    ( vec_push [i] start base )
    : ( Vec i ) work ( vec_new [i] )
    ( vec_push [i] work b0 )
    : ~ i from + at 1
    ~ > ( vec_len [i] work ) 0 {
        : i x ?? ( vec_pop [i] work ) { T v → v F → 0 }
        : i end ( vec_at [i] start + x 1 )
        : ~ i q ? >= from 0 from ( vec_at [i] start x )
        = from -1
        : ~ b anew F
        ~ && ! anew < q end {
            : String tl ( string_trim ( vec_at [String] lines q ) )
            : s ls ( string_data tl )
            ? && ! ( string_starts_with tl `;` ) ( ll_has_reg_tok ls ( string_data name ) ) {
                : i lk ( __tv_line_kind ls )
                : LlStore st ( ll_parse_store ls )
                : b into && && == lk 2 == . st status 1 ( nc_is . st ptr ( string_data name ) )
                ? == what TV_ON_USED {
                    // (made anew: the register's own line, a phi of itself aside,
                    // or a store of a whole new value into the slot)
                    : String d ( _ll_def_reg tl )
                    : b def && ( nc_is d ( string_data name ) ) ! ( ll_has_reg_tok ( nurl_str_slice ls ( string_len d ) - ( string_len tl ) ( string_len d ) ) ( string_data name ) )
                    ? || def && into ! ( ll_has_reg_tok ( string_data . st val ) ( string_data name ) ) { = anew T } {
                        ( vec_push [i] out q )
                        ^ T
                    }
                } {
                    : b registers || ( string_contains tl `@nurl_journal_push` ) && && == lk 2 == . st status 1 ( nc_is . st val ( string_data name ) )
                    : b plain || || registers == lk 1 ( string_contains tl ` = alloca ` )
                    : b own && into ( nc_is . st val ( string_data reg ) )
                    ? == what TV_ON_REGISTERED {
                        ? registers { ( vec_push [i] out q ) } {}
                    } {
                        ? && ! plain ! own { ( vec_push [i] out q ) } {}
                    }
                }
            } {}
            = q + q 1
        }
        ? ! anew {
            : LlBlock xb ( vec_at [LlBlock] . f blocks x )
            : i ti ( __td_term xb )
            ? < ti 0 { ^ F } {}
            : String te ( string_trim ( vec_at [String] . xb lines ti ) )
            : ( Vec String ) ss ( __td_succs ( string_data te ) )
            : i ns ( vec_len [String] ss )
            ? && && == ns 0 ! ( string_starts_with te `ret` ) ! ( string_starts_with te `unreachable` ) { ^ F } {}
            : ~ i j 0
            ~ < j ns {
                : i y ( ll_map_get idx ( string_data ( vec_at [String] ss j ) ) )
                ? < y 0 { ^ F } {}
                ? ! ( vec_at [b] seen y ) { ( vec_set [b] seen y T ) ( vec_push [i] work y ) } {}
                = j + j 1
            }
        } {}
    }
    ^ T
}

// Is the raw text slot `slot` released on some way on from line `at` of f (its
// lines counted through all its blocks)?
@ __tv_raw_rel_after LlFn f i at String slot → b {
    : i nb ( vec_len [LlBlock] . f blocks )
    : ( HashMap String i ) idx ( map_new [String i] )
    : ( Vec b ) seen ( vec_new [b] )
    : ~ i k 0
    : ~ i base 0
    : ~ i b0 -1
    : ~ i l0 0
    ~ < k nb {
        : LlBlock kb ( vec_at [LlBlock] . f blocks k )
        ( ll_map_set idx ( string_data . kb label ) k )
        ( vec_push [b] seen F )
        : i nl ( vec_len [String] . kb lines )
        ? && < b0 0 < at + base nl { = b0 k = l0 - at base } {}
        = base + base nl
        = k + k 1
    }
    ? < b0 0 { ^ T } {}
    : ( Vec i ) work ( vec_new [i] )
    ( vec_push [i] work b0 )
    : ~ i from + l0 1
    ~ > ( vec_len [i] work ) 0 {
        : i x ?? ( vec_pop [i] work ) { T v → v F → 0 }
        : LlBlock xb ( vec_at [LlBlock] . f blocks x )
        : i nl ( vec_len [String] . xb lines )
        : ~ i q from
        = from 0
        ~ < q nl {
            : s ls ( string_data ( vec_at [String] . xb lines q ) )
            ? && ( __tv_is_raw_rel ls ) ( ll_has_reg_tok ls ( string_data slot ) ) { ^ T } {}
            = q + q 1
        }
        : i ti ( __td_term xb )
        ? >= ti 0 {
            : ( Vec String ) ss ( __td_succs ( string_data ( vec_at [String] . xb lines ti ) ) )
            : i ns ( vec_len [String] ss )
            : ~ i j 0
            ~ < j ns {
                : i y ( ll_map_get idx ( string_data ( vec_at [String] ss j ) ) )
                // (a label not read: it may be released there)
                ? < y 0 { ^ T } {}
                ? ! ( vec_at [b] seen y ) { ( vec_set [b] seen y T ) ( vec_push [i] work y ) } {}
                = j + j 1
            }
        } {}
    }
    ^ F
}

// (AGORA-2006) Does store `st` put a value whole into memory that no slot or parameter of
// the function has? The walk sees that one go: a release of it by its own name is refused.
@ __tv_goes_whole TvCtx ctx LlMod m TvPtrInfo pi LlStore st → b {
    ? ! | ( tv_owns ctx m ( string_data . st ty ) ) ( _tg_is_closure ( string_data ( tg_norm ( string_data . st ty ) ) ) ) { ^ F } {}
    : i d ( ll_map_get . pi def_idx ( string_data . st val ) )
    ? | < d 0 ( string_starts_with ( string_trim ( vec_at [String] . pi def_rhs d ) ) `load ` ) { ^ F } {}
    // (…nor is it put in a slot too)
    : ~ i k 0
    ~ < k ( vec_len [String] . pi all_lines ) {
        : LlStore o ( ll_parse_store ( string_data ( vec_at [String] . pi all_lines k ) ) )
        ? & & == . o status 1 ( string_eq . o val . st val ) ( __tv_is_slot pi ( __tv_addr_root pi ( string_data . o ptr ) ) ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

// (AGORA-2006) The loads out of memory that is no slot of the frame which a run may come to
// past a store there of a part of something in `mine`, each put in `out`: is there one? (The
// old value of a place, read before the new one is stored in it, is none.)
@ __tv_read_back TvCtx ctx LlMod m TvPtrInfo pi TvMeta meta ( HashMap String i ) slot_idx ( HashMap String i ) mine LlFn f ( HashMap String i ) out → b {
    : i nb ( vec_len [LlBlock] . f blocks )
    : ( HashMap String i ) idx ( map_new [String i] )
    // the line each block is read from, its own length for none
    : ( Vec i ) from ( vec_new [i] )
    : ( Vec i ) work ( vec_new [i] )
    : ~ i k 0
    ~ < k nb {
        : LlBlock kb ( vec_at [LlBlock] . f blocks k )
        ( ll_map_set idx ( string_data . kb label ) k )
        : i nl ( vec_len [String] . kb lines )
        : ~ i at nl
        : ~ i q 0
        ~ & < q nl == at nl {
            : LlStore st ( ll_parse_store ( string_data ( vec_at [String] . kb lines q ) ) )
            ? & & & == . st status 1 ( ll_is_reg ( string_data . st val ) ) ! ( __tv_goes_whole ctx m pi st ) ! ( __tv_is_slot pi ( __tv_addr_root pi ( string_data . st ptr ) ) ) {
                : ( HashMap String i ) seen ( map_new [String i] )
                ? ( __tv_derives_tracked ctx pi meta slot_idx mine T ( string_data . st val ) seen 0 ) { = at + q 1 } {}
            } {}
            = q + q 1
        }
        ( vec_push [i] from at )
        ? < at nl { ( vec_push [i] work k ) } {}
        = k + k 1
    }
    ~ > ( vec_len [i] work ) 0 {
        : LlBlock xb ( vec_at [LlBlock] . f blocks ?? ( vec_pop [i] work ) { T v → v F → 0 } )
        : i ti ( __td_term xb )
        : ( Vec String ) ss ? < ti 0 ( vec_new [String] ) ( __td_succs ( string_data ( vec_at [String] . xb lines ti ) ) )
        = k 0
        ~ < k ( vec_len [String] ss ) {
            : i y ( ll_map_get idx ( string_data ( vec_at [String] ss k ) ) )
            ? & >= y 0 > ( vec_at [i] from ? < y 0 0 y ) 0 { ( vec_set [i] from y 0 ) ( vec_push [i] work y ) } {}
            = k + k 1
        }
    }
    : ~ b any F
    = k 0
    ~ < k nb {
        : LlBlock kb ( vec_at [LlBlock] . f blocks k )
        : ~ i q ( vec_at [i] from k )
        ~ < q ( vec_len [String] . kb lines ) {
            : s ls ( string_data ( vec_at [String] . kb lines q ) )
            : LlLoad ld ( ll_parse_load ls )
            ? & == . ld status 1 ! ( __tv_is_slot pi ( __tv_addr_root pi ( string_data . ld ptr ) ) ) {
                ( ll_map_set out ( string_data ( ll_first_word ls ) ) 1 )
                = any T
            } {}
            = q + q 1
        }
        = k + k 1
    }
    ^ any
}

@ __tv_check_fn_lax LlFn f LlMod m TvCtx ctx b journal ( HashMap String i ) clo_own ( HashMap String i ) env_caps inout String lax_mis → TvFnRes {
    // (AGORA-1840: the first value given away in a call through a value, whose
    // callee no summary names: no answer, unless there is a finding)
    : ~ String lax_val ( string_new )
    : s fname ( string_data . f name )
    // (what the core IR says of it is keyed by the function this is a
    // definition of: a `.ctl` body's or a simd tier's is the function's)
    // (AGORA-1637: nor has a module with no `main` the prefix `__nurl_fn.` on
    // a function of its own: what was read of it is under the name with it)
    : String fkey_s ( __tv_core_key m ctx fname )
    : s fkey ( string_data fkey_s )
    : i nb ( vec_len [LlBlock] . f blocks )
    // (a definition has a block at least: none read is no graph to certify)
    ? == nb 0 { ^ ( __tv_res_unsup fname `a definition with no block read` ) } {}

    // Flatten lines & build ptr info / deflines / insertvalue chains
    : ( HashMap String i ) local ( map_new [String i] )
    : ( HashMap String i ) own_slots ( map_new [String i] )
    : ( Vec String ) own_slot_list ( vec_new [String] )
    : ( HashMap String i ) params_map ( map_new [String i] )
    : i np ( vec_len [String] . f params )
    : ~ i pi0 0
    ~ < pi0 np {
        ( ll_map_set params_map ( string_data ( vec_at [String] . f params pi0 ) ) pi0 )
        = pi0 + pi0 1
    }
    : ( HashMap String i ) def_idx ( map_new [String i] )
    : ( Vec String ) def_rhs ( vec_new [String] )
    : ( Vec String ) all_lines ( vec_new [String] )
    // What the lines load and store, taken up as each is read below: the loads of a flag
    // (%r = load i1, %f), those of any type, and the stores
    : ( HashMap String i ) load_f_idx ( map_new [String i] )
    : ( Vec String ) load_f_ptr ( vec_new [String] )
    : ( HashMap String i ) load_src_idx ( map_new [String i] )
    : ( Vec String ) load_src_ptr ( vec_new [String] )
    : ( HashMap String i ) stored ( map_new [String i] )
    // (AGORA-1110) every store's pointer and value, parsed once here: the
    // owning-slot fixpoint below reads them on each round, for each slot,
    // where it parsed every line again)
    : ( Vec String ) st_ptr ( vec_new [String] )
    : ( Vec String ) st_val ( vec_new [String] )
    // (AGORA-1209) whether this function calls `nurl_ret_owned_get()`
    : ~ b has_ret_own_get F
    // whether it calls through a closure for raw text (AGORA-2044)
    : ~ b ind_raw F
    // whether a call of it hands back raw text (or an address)
    : ~ b raw_made F
    : ( Vec String ) pti_srcs ( vec_new [String] )
    : ~ b pti_unk F
    // (AGORA-1106) a closure that takes a captured value out of its
    // environment (nurlc's taken check): a value it loads from there may be
    // its own from then on, so none is read as a view (one that owns something
    // has its mark read already: tv_env.nu)
    : ~ b takes_env F

    // each line's kind (__tv_line_kind), as `all_lines` has them
    : ( Vec i ) lkind ( vec_new [i] )
    // Static pre-checks (exact parity with tvdrops.py)
    // (the reader leaves a function unread for a parameter list whose
    // types it does not read, a Vec block crossing not as nurlc writes one,
    // or a global named as nurlc never writes one: llvm_ir.nu)
    ? . f unread {
        ^ ( __tv_res_unsup fname `a parameter list, block crossing or global name not as nurlc writes it` )
    } {}
    : ~ i bi 0
    ~ < bi nb {
        : LlBlock blk ( vec_at [LlBlock] . f blocks bi )
        : i nl ( vec_len [String] . blk lines )
        : ~ i li 0
        ~ < li nl {
            : String l ( vec_at [String] . blk lines li )
            : s ls ( string_data l )
            ( vec_push [String] all_lines ( string_clone l ) )
            // (a line that names no symbol is asked for none)
            : b sym >= ( nurl_str_find ls `@` ) 0
            ? && && && sym ! takes_env == 0 ( map_len [String i] env_caps ) ( string_contains l `@__nurl_taken_check(` ) { = takes_env T } {}
            ? && && sym journal ( __tv_has_jraw l ) {
                ^ ( __tv_res_unsup fname `a raw-pointer journal registration` )
            } {}
            ? && && && sym journal ( string_contains l `@nurl_journal_push_drop2` ) == . ( ll_jpush2 ls ) status -1 {
                ^ ( __tv_res_unsup fname `a journal registration not read` )
            } {}
            // (a clear whose key is a constant is decided; asked of the few lines that name one)
            : ~ b const_cif F
            : i plk ( __tv_line_kind ls )
            ( vec_push [i] lkind plk )
            : b untracked ( __tv_has_untracked l sym plk )
            ? untracked {
                : LlPair mcif ( ll_clearif ls )
                = const_cif & == . mcif status 1 ( ll_map_has . m consts ( string_data . mcif a ) )
            } {}
            ? & ! const_cif untracked {
                ^ ( __tv_res_unsup fname `a drop decided at run time` )
            } {}
            ? ( __tv_is_switch ls ) {
                ^ ( __tv_res_unsup fname `a switch` )
            } {}
            ? && sym ( __tv_is_drop_but l ) {
                ^ ( __tv_res_unsup fname `a call's result released but for the field read out of it` )
            } {}
            // Fail-closed parse checks
            // (each parser answers a line of its own kind only - an alloca
            // is of kind 0, a store `__tv_is_store`'s, a release or a clone
            // a call - so each is asked of such a line alone: the others
            // would answer `status 0`, each with empty texts made and freed)
            ? && && ! has_ret_own_get == plk 3 >= ( nurl_str_find ls `@nurl_ret_owned_get(` ) 0 { = has_ret_own_get T } {}
            ? && == plk 3 ! has_ret_own_get {
                ? >= ( nurl_str_find ls `= call i8* %` ) 0 { = ind_raw T } {}
                ? && ind_raw >= ( nurl_str_find ls `@__nurl_ret_owned_ask(` ) 0 { = has_ret_own_get T } {}
            } {}
            : ~ b rel_read F
            ? && == plk 3 || || ( ll_names_drop ls ) ( string_contains l `@__dropifv_` ) ( string_contains l `@__nurl_cloneif` ) {
                : LlPair pd ( ll_dropif ls )
                : LlPair pdv ( ll_dropifv ls )
                : LlClone pc0 ( ll_cloneif ls F )
                : LlClone pc1 ( ll_cloneif ls T )
                ? | | == . pd status -1 == . pdv status -1 | == . pc0 status -1 == . pc1 status -1 {
                    ^ ( __tv_res_unsup fname `a line whose types are not read` )
                } {}
                = rel_read | | != . pd status 0 != . pdv status 0 | != . pc0 status 0 != . pc1 status 0
            } {}
            ? == plk 1 {
                : LlLoad pl ( ll_parse_load ls )
                ? == . pl status -1 { ^ ( __tv_res_unsup fname `a line whose types are not read` ) } {}
                // (a flag load is a load of an `i1` through a register, `ll_load_flag`'s answer)
                ? ( __tv_is_flag_load pl ) {
                    ( ll_map_set load_f_idx ( string_data . pl reg ) ( vec_len [String] load_f_ptr ) )
                    ( vec_push [String] load_f_ptr ( string_clone . pl ptr ) )
                } {}
                ? == . pl status 1 {
                    ( ll_map_set load_src_idx ( string_data . pl reg ) ( vec_len [String] load_src_ptr ) )
                    ( vec_push [String] load_src_ptr . pl ptr )
                } {}
            } {}
            ? ( __tv_is_store ls ) {
                : LlStore ps ( ll_parse_store ls )
                ? == . ps status -1 { ^ ( __tv_res_unsup fname `a line whose types are not read` ) } {}
                ? == . ps status 1 {
                    ( ll_map_set stored ( string_data . ps ptr ) 1 )
                    ( vec_push [String] st_ptr . ps ptr )
                    ( vec_push [String] st_val . ps val )
                } {}
            } {}
            ? && && sym ! rel_read || && ( string_contains l `@__dropif` ) || ( string_contains l `@__dropif_` ) ( string_contains l `@__dropifv_` )
            && ( string_contains l `@__nurl_cloneif` ) || ( string_contains l `@__nurl_cloneif_` ) ( string_contains l `@__nurl_cloneifk_` ) {
                ^ ( __tv_res_unsup fname `a release or clone not read` )
            } {}
            ? == plk 0 {
                : LlAlloca pa ( ll_parse_alloca ls )
                ? == . pa status -1 { ^ ( __tv_res_unsup fname `a line whose types are not read` ) } {}
                ? == . pa status 1 {
                    ( ll_map_set local ( string_data . pa reg ) 1 )
                    // (AGORA-1261: a closure binding's slot whose owner slot is
                    // read as its drop flag, __tv_clo_norm)
                    ? | ( tv_owns ctx m ( string_data . pa ty ) ) ( ll_map_has clo_own ( string_data . pa reg ) ) {
                        ? ! ( ll_map_has own_slots ( string_data . pa reg ) ) {
                            ( ll_map_set own_slots ( string_data . pa reg ) 1 )
                            ( vec_push [String] own_slot_list ( string_clone . pa reg ) )
                        } {}
                    } {}
                } {}
            } {}
            // def_idx / def_rhs
            : ( Slice u ) lt ( slice_of_str ls )
            : ~ i rhs_st 0
            ?? ( ll_lhs_reg lt rhs_st ) {
                T lr → {
                    : String rhs ( ll_cut lt rhs_st - ( slice_len [u] lt ) rhs_st )
                    ( ll_map_set def_idx ( string_data lr ) ( vec_len [String] def_rhs ) )
                    ? ! raw_made { = raw_made ( __tv_may_make_raw ( string_data rhs ) ) } {}
                    ( vec_push [String] def_rhs rhs )
                }
                F → {}
            }
            // ptrtoint scan
            ? ( string_contains l `ptrtoint` ) {
                ?? ( string_index_of l ` to ` ) {
                    T ti → {
                        : String pre ( string_substr l 0 ti )
                        : String src ( ll_last_word ( string_data pre ) )
                        ? ( ll_is_ptr_val ( string_data src ) ) {
                            ( vec_push [String] pti_srcs src )
                        } {
                            = pti_unk T
                        }
                    }
                    F → { = pti_unk T }
                }
            } {}
            = li + li 1
        }
        = bi + bi 1
    }

    : ( Vec i ) fpti_v ( vec_new [i] )
    ( vec_push [i] fpti_v 0 )
    : ( Vec i ) cyc_v ( vec_new [i] )
    ( vec_push [i] cyc_v 0 )
    : TvPtrInfo pinfo @ TvPtrInfo {
        local params_map def_idx def_rhs all_lines pti_srcs pti_unk ( map_new [String i] ) fpti_v cyc_v ( map_new [String i] )
        ( map_new [String i] ) ( map_new [String i] )
        ( map_new [String i] ) ( vec_new [String] )
    }

    // D0d: check never-moved temporaries
    // soft (AGORA-1056): the walk goes on, so the graph shows the hand-on of
    // the temporary's block, which its protection forbids
    : ~ String treg ( string_new )
    : String tmis ( __tv_check_temps f m ctx pinfo treg )
    ? > ( string_len tmis ) 0 { = lax_mis ( string_clone tmis ) } {}

    : i nall ( vec_len [String] . pinfo all_lines )
    : ~ i li 0

    // Addresses that leave the function (AGORA-1017 review): a register used
    // other than as the pointer of a load or a store, the slot or flag of a
    // journal registration or forget, or the flag of `__nurl_clear_if`. A
    // callee can set a drop flag whose address escapes, so such a flag is
    // `unsupported` (below); a bool whose address escapes is never taken as
    // known, so no branch is pruned and no clone decided on it.
    : ( HashMap String i ) esc ( map_new [String i] )
    // only i1 allocas matter: drop flags and the bools a branch may be pruned on
    // (and, when `nurl_ret_owned_get` is used, local `alloca i8*`/`ptr` shuttle
    // candidates, tracked in `raw_shuttle_cand` so any escaping one is rejected)
    : ( HashMap String i ) i1_alloca ( map_new [String i] )
    : ( HashMap String i ) raw_shuttle_cand ( map_new [String i] )
    = li 0
    ~ < li nall {
        : String al ( vec_at [String] . pinfo all_lines li )
        : b slot ( string_contains al `= alloca ` )
        ? && slot ( string_contains al `= alloca i1` ) {
            : LlAlloca pa1 ( ll_parse_alloca ( string_data al ) )
            ? & == . pa1 status 1 ( nc_is . pa1 ty `i1` ) { ( ll_map_set i1_alloca ( string_data . pa1 reg ) 1 ) } {}
        } {}
        // (AGORA-1254: in every function, for an immutable raw alias too)
        ? && slot || ( string_contains al `= alloca i8*` ) ( string_contains al `= alloca ptr` ) {
            : LlAlloca par ( ll_parse_alloca ( string_data al ) )
            ? & == . par status 1 | ( nc_is . par ty `i8*` ) ( nc_is . par ty `ptr` ) {
                ( ll_map_set i1_alloca ( string_data . par reg ) 1 )
                ( ll_map_set raw_shuttle_cand ( string_data . par reg ) 1 )
            } {}
        } {}
        = li + li 1
    }
    : ( Vec b ) i1_marks ( ll_marks i1_alloca )
    = li 0
    ~ & < li nall > ( map_len [String i] i1_alloca ) 0 {
        : s ls ( string_data ( vec_at [String] . pinfo all_lines li ) )
        // a line naming no i1 alloca is not read further, nor a load: the one register it names is where it
        // reads (it has been read as one above)
        ? && != 1 ( vec_at [i] lkind li ) ( ll_names_marked ls i1_alloca i1_marks ) {
            : ( Slice u ) lt ( slice_of_str ls )
            : ~ i rhs_st 0
            : String lhs_e ?? ( ll_lhs_reg lt rhs_st ) { T r → r F → ( string_new ) }
            : String rhs_e ( ll_cut lt rhs_st - ( slice_len [u] lt ) rhs_st )
            : ( Vec String ) ok_regs ( vec_new [String] )
            : String ew ( ll_first_word ( string_data rhs_e ) )
            ? ( nc_is ew `load` ) {
                : LlLoad el ( ll_parse_load ls )
                ? == . el status 1 { ( vec_push [String] ok_regs ( string_clone . el ptr ) ) } {}
            } {}
            ? ( nc_is ew `store` ) {
                : LlStore es ( ll_parse_store ls )
                ? == . es status 1 { ( vec_push [String] ok_regs ( string_clone . es ptr ) ) } {}
            } {}
            ? ( string_contains rhs_e `@nurl_journal_` ) {
                : LlPair ej ( ll_jpush2 ls )
                ? == . ej status 1 {
                    ( vec_push [String] ok_regs ( string_clone . ej a ) )
                    ( vec_push [String] ok_regs ( string_clone . ej b ) )
                } {}
                ?? ( ll_jforget ls ) { T jf → ( vec_push [String] ok_regs jf ) F → {} }
            } {}
            ? ( string_contains rhs_e `@__nurl_clear_if` ) {
                : LlPair ec ( ll_clearif ls )
                ? == . ec status 1 { ( vec_push [String] ok_regs ( string_clone . ec b ) ) } {}
            } {}
            : ( Vec String ) rgs_e ( vec_new [String] )
            ( ll_find_regs ( string_data rhs_e ) rgs_e )
            : i nre ( vec_len [String] rgs_e )
            : ~ i rei 0
            ~ < rei nre {
                : s rn ( string_data ( vec_at [String] rgs_e rei ) )
                // one occurrence per allowed position
                : ~ i hit -1
                : i nok ( vec_len [String] ok_regs )
                : ~ i oki 0
                ~ & < oki nok < hit 0 {
                    ? ( nc_is ( vec_at [String] ok_regs oki ) rn ) { = hit oki } {}
                    = oki + oki 1
                }
                ? >= hit 0 {
                    ( vec_set [String] ok_regs hit ( string_new ) )
                } {
                    ( ll_map_set esc rn 1 )
                }
                = rei + rei 1
            }
        } {}
        = li + li 1
    }

    // Build tracked alloca slots (0 .. n_alloca - 1)
    : ( Vec String ) slot_names ( vec_new [String] )
    : ( Vec String ) flag_names ( vec_new [String] )
    : ( Vec b ) slot_uncond ( vec_new [b] )
    : ( Vec b ) slot_jonly ( vec_new [b] )
    // (AGORA-1206) registers that point into a raw slot (`getelementptr`,
    // `bitcast` of it): a store through one changes the slot
    : ( HashMap String i ) raw_alias ( map_new [String i] )
    : ( HashMap String i ) jf_regs ( map_new [String i] )
    : ( HashMap String i ) raw_mem_ld ( map_new [String i] )
    : ~ b raw_esc F
    : ~ b esc_any F
    : ( HashMap String i ) esc_roots ( map_new [String i] )
    // (AGORA-1206) the slots `__nurl_rawstr_release` releases: a raw text's,
    // owned by the slot (not by its type: a view is an `i8*` too)
    : ( HashMap String i ) raw_slots ( map_new [String i] )
    // (AGORA-1206) per raw slot: the register last loaded from it in this
    // block, while nothing was stored there since - what `__nurl_argxfen`
    // compares the slot with before it empties it ("" = none known)
    : ( Vec String ) raw_ld ( vec_new [String] )
    // (AGORA-1206) raw text a call is handed with its slot keeping it: the
    // hand-over flag is constant false (`__nurl_argxfen` leaves the slot as
    // it is), so a callee that `keeps=` it keeps a view, and the slot still
    // releases it
    : ~ ( HashMap String i ) raw_lent ( map_new [String i] )
    // (AGORA-1206) registers whose slot a constant-true hand-over emptied
    // while they still owe the hand-over itself: resolved by the sink call
    // in the same block; a branch with one pending is refused
    : ~ ( HashMap String i ) raw_pend ( map_new [String i] )
    : ~ ( Vec String ) raw_pend_v ( vec_new [String] )
    // (the calls of the walk, numbered: a lent mark holds the number of the
    // call it lends to - the next one - and holds for that call only)
    : ~ i raw_call_no 0
    // (AGORA-1206) the function's own `sink` `i8*` parameters: raw text the
    // caller handed over, taken once by the raw text slot it is stored into
    : ( HashMap String i ) raw_sink_p ( map_new [String i] )
    // (AGORA-1206) registers bound to the raw text slot they became the owner
    // of: a register the walk meets defined again (a loop's next round) is a
    // new value, and loses the binding
    : ( HashMap String i ) raw_bound ( map_new [String i] )
    // (AGORA-1218) per-register memo table for `__tv_is_raw_fresh` (0/1) so
    // each call is parsed at most once across the pre-walk and block walk
    : ( HashMap String i ) raw_fresh_cache ( map_new [String i] )
    // (AGORA-1209) virtual slots created for run-time raw-text hand-overs
    // (`select` on `nurl_ret_owned_get`): eligible for non-escaping shuttle allocas
    : ( Vec b ) is_ret_own_slot ( vec_new [b] )
    // (AGORA-1209) per-block state tying `nurl_ret_owned_get()` and its `icmp`
    // to the immediately preceding raw-pointer call in the same block
    : ~ String last_raw_call ( string_new )
    : ~ String last_raw_ind ( string_new )  // …the code it called, where that is a register
    : ~ ( Vec String ) ret_own_names ( vec_new [String] )
    : ~ ( HashMap String i ) ret_own_get ( map_new [String i] )
    // (AGORA-1251) the `nurl_ret_owned_get()` registers whose call's callee
    // publishes "not owned" on every return (__tv_pub0): known 0
    : ~ ( HashMap String i ) ret_own_zero ( map_new [String i] )
    : ~ b last_raw_zero F
    : ~ ( HashMap String i ) ret_own_cond_v ( map_new [String i] )
    : ~ ( HashMap String i ) ret_own_cond_pol ( map_new [String i] )
    : ( HashMap String i ) slot_idx ( map_new [String i] )
    : ( HashMap String i ) flag_idx ( map_new [String i] )
    // (AGORA-1258) the slots registered with no drop flag
    : ( HashMap String i ) fl_slots ( map_new [String i] )
    // (AGORA-1261) the registers of calls' named temporaries pending in a
    // flagged slot (`pend_tk`)
    : ( Vec String ) treg_names ( vec_new [String] )
    // (AGORA-2134) how often each register is named
    : ( Vec i ) reg_uses ( __tv_reg_uses . pinfo all_lines )

    = li 0
    ~ < li nall {
        : s ls ( string_data ( vec_at [String] . pinfo all_lines li ) )
        ? && == 3 ( vec_at [i] lkind li ) ( ll_names_drop ls ) {
            : LlPair pd ( ll_dropif ls )
            ? == . pd status 1 {
                : s fv ( string_data . pd a )
                : s sl ( string_data . pd b )
                ? ! ( __tv_helper_fits m ctx pinfo ls sl ) { ^ ( __tv_res_unsup fname `a slot released by the helper of another type` ) } {}
                // (a raw text release's flag is a constant: the null facts that
                // make a release no operation are read for `true` only)
                ? & ( __tv_is_raw_rel ls ) ! | | | != 0 ( nurl_str_eq fv `true` ) != 0 ( nurl_str_eq fv `1` ) != 0 ( nurl_str_eq fv `false` ) != 0 ( nurl_str_eq fv `0` ) {
                    ^ ( __tv_res_unsup fname `a raw text release whose flag is not a constant` )
                } {}
                ? | != 0 ( nurl_str_eq fv `true` ) != 0 ( nurl_str_eq fv `1` ) {
                    ? ! ( ll_map_has . pinfo local sl ) {
                        ^ ( __tv_res_unsup fname `a release of a slot that is not one of the function's allocas` )
                    } {}
                    ? ( ll_map_has . pinfo local sl ) {
                        ? ( __tv_is_raw_rel ls ) { ( ll_map_set raw_slots sl 1 ) } {}
                        : String uf ( string_from `!` )
                        ( string_push_str uf sl )
                        ? ! ( ll_map_has slot_idx sl ) {
                            : i idx ( vec_len [String] slot_names )
                            ( ll_map_set slot_idx sl idx )
                            ( ll_map_set flag_idx ( string_data uf ) idx )
                            ( vec_push [String] slot_names ( string_from sl ) )
                            ( vec_push [String] flag_names uf )
                            ( vec_push [b] slot_uncond T )
                            ( vec_push [b] slot_jonly F )
                        } {}
                    } {}
                } {
                    ? & == 0 ( nurl_str_eq fv `false` ) == 0 ( nurl_str_eq fv `0` ) {
                        : i lfi ( ll_map_get load_f_idx fv )
                        ? < lfi 0 {
                            ^ ( __tv_res_unsup fname `a drop flag not loaded from a flag slot` )
                        } {}
                        : s fptr ( string_data ( vec_at [String] load_f_ptr lfi ) )
                        ? | ! ( ll_map_has . pinfo local sl ) ! ( ll_map_has . pinfo local fptr ) {
                            ^ ( __tv_res_unsup fname `a release whose slot or flag is not one of the function's allocas` )
                        } {}
                        ? & ( ll_map_has . pinfo local sl ) ( ll_map_has . pinfo local fptr ) {
                            : i ex_f ( ll_map_get flag_idx fptr )
                            ? >= ex_f 0 {
                                ? ! ( nc_is ( vec_at [String] slot_names ex_f ) sl ) {
                                    ^ ( __tv_res_unsup fname `flag guards several slots` )
                                } {}
                            } {
                                // A slot released under two flags: the model has one flag per slot.
                                : i ex_s ( ll_map_get slot_idx sl )
                                ? & >= ex_s 0 ! ( nc_is ( vec_at [String] flag_names ex_s ) fptr ) {
                                    ^ ( __tv_res_unsup fname `a slot released under several flags` )
                                } {}
                                ? ! ( ll_map_has slot_idx sl ) {
                                    : i idx ( vec_len [String] slot_names )
                                    ( ll_map_set slot_idx sl idx )
                                    ( ll_map_set flag_idx fptr idx )
                                    ( vec_push [String] slot_names ( string_from sl ) )
                                    ( vec_push [String] flag_names ( string_from fptr ) )
                                    ( vec_push [b] slot_uncond F )
                                    ( vec_push [b] slot_jonly F )
                                } {}
                            }
                        } {}
                    } {}
                }
            } {}
        } {}
        = li + li 1
    }
    // (AGORA-1206) a raw text slot is released unconditionally: one also
    // released under a flag would skip the raw-text rules on its stores
    : ~ i rsi 0
    ~ < rsi ( vec_len [String] slot_names ) {
        ? & ( ll_map_has raw_slots ( string_data ( vec_at [String] slot_names rsi ) ) ) ! ( vec_at [b] slot_uncond rsi ) {
            ^ ( __tv_res_unsup fname `a raw text slot also released under a flag` )
        } {}
        = rsi + rsi 1
    }

    // Journal-only slots (when journal is on)
    ? journal {
        : ( HashMap String i ) copies ( tj_copies f )
        // (the slots whose flag their registration alone names)
        : ( HashMap String i ) by_journal ( map_new [String i] )
        = li 0
        ~ < li nall {
            // (a record is made only of a line that is one)
            ~ && < li nall ! && == 3 ( vec_at [i] lkind li ) ( string_contains ( vec_at [String] . pinfo all_lines li ) `@nurl_journal_push_drop2` ) { = li + li 1 }
            : LlPair jp ( ll_jpush2 ? < li nall ( string_data ( vec_at [String] . pinfo all_lines li ) ) `` )
            ? == . jp status 1 {
                : s sl ( string_data . jp a )
                : s fp ( string_data . jp b )
                ? ! ( __tv_helper_fits m ctx pinfo ( string_data ( vec_at [String] . pinfo all_lines li ) ) sl ) { ^ ( __tv_res_unsup fname `a slot in the journal with the helper of another type` ) } {}
                // (the result's slot, registered by each `^` under a flag of its
                // own: where every one of them is always true at its registration
                // they say one thing, and are one flag of the model)
                : i ex_j ( ll_map_get slot_idx sl )
                ? && && && >= ex_j 0 ( ll_map_has . pinfo local fp ) ! ( ll_map_has flag_idx fp ) ( ll_map_has by_journal sl ) {
                    ? && ( __tv_flag_always f sl fp ) ( __tv_flag_always f sl ( string_data ( vec_at [String] flag_names ex_j ) ) ) {
                        ( ll_map_set flag_idx fp ex_j )
                    } {}
                } {}
                ? & & ( ll_map_has . pinfo local sl ) ( ll_map_has . pinfo local fp ) ! ( ll_map_has slot_idx sl ) {
                    : i ex_f ( ll_map_get flag_idx fp )
                    ? >= ex_f 0 {
                        ? ! ( nc_is ( vec_at [String] slot_names ex_f ) sl ) {
                            ^ ( __tv_res_unsup fname `flag guards several slots` )
                        } {}
                    } {
                        : i idx ( vec_len [String] slot_names )
                        ( ll_map_set slot_idx sl idx )
                        ( ll_map_set flag_idx fp idx )
                        ( vec_push [String] slot_names ( string_from sl ) )
                        ( vec_push [String] flag_names ( string_from fp ) )
                        ( vec_push [b] slot_uncond F )
                        // (AGORA-2211: …where it holds a copy, and no value of its own)
                        ( vec_push [b] slot_jonly ( ll_map_has copies sl ) )
                        ( ll_map_set by_journal sl 1 )
                    }
                } {}
            } {}
            = li + li 1
        }
    } {}

    // A drop flag is the function's own: its address does not escape.
    : i nfl_e ( vec_len [String] flag_names )
    : ~ i fle 0
    ~ < fle nfl_e {
        : s fnm_e ( string_data ( vec_at [String] flag_names fle ) )
        ? & ! ( vec_at [b] slot_uncond fle ) ( ll_map_has esc fnm_e ) {
            ^ ( __tv_res_unsup fname `a drop flag whose address leaves the function` )
        } {}
        = fle + fle 1
    }

    // (AGORA-2036) A slot of this frame given a raw text that is its maker's caller's to
    // release (`ret_owned=str`) holds an owner, whether raw text is an owning type of the
    // module or not, and with no release of its own in sight it is asked for as any slot with
    // no drop flag.
    : ~ i ofi 0
    ~ < ofi ( vec_len [String] st_ptr ) {
        : s op ( string_data ( vec_at [String] st_ptr ofi ) )
        : s ov ( string_data ( vec_at [String] st_val ofi ) )
        ? && && && && ( ll_is_reg ov ) ( ll_map_has . pinfo local op ) ! ( ll_map_has own_slots op ) ( __tv_calls_for_raw pinfo ov ) ( __tv_is_raw_fresh ctx m pinfo raw_fresh_cache ov ) {
            ( ll_map_set own_slots op 1 )
            ( vec_push [String] own_slot_list ( string_from op ) )
        } {}
        = ofi + ofi 1
    }

    // Borrowed parameters & borrowed-only slots (from D0c `--sums`)
    : ( HashMap String i ) lent_params ( map_new [String i] )
    : ( HashMap String i ) borrowed ( map_new [String i] )
    // (AGORA-1258) the borrowed slots given a member of a value a slot of the
    // graph keeps whole (the second walk)
    : ( HashMap String i ) fl_view ( map_new [String i] )
    // (AGORA-1943) the results parts were taken out of, each with the first
    // part's text (its place among `part_texts`)
    : ( HashMap String i ) part_first ( map_new [String i] )
    : ( Vec String ) part_texts ( vec_new [String] )
    // (…and whether a slot was given a part of a value that is no such result, and
    // owned it)
    : ~ b part_owned F
    : i fn_si ( ll_map_get . ctx sink_of fkey )
    // (AGORA-1258) a closure's code takes its environment first (`%__env`),
    // which the core IR's parameters leave out: its summary's positions are
    // those of the parameters after it
    : i env_off ? & & & >= fn_si 0 > np 0 ( string_starts_with fkey_s `__closure_` ) ( nc_is ( vec_at [String] . f params 0 ) `%__env` ) 1 0
    // (AGORA-1874: the captures lent to its body are read as parameters after
    // the core IR's own, tv_env.nu)
    : ~ i np_ir np
    ~ & > np_ir 0 < 0 ( ll_map_get env_caps ( string_data ( vec_at [String] . f params - np_ir 1 ) ) ) {
        = np_ir - np_ir 1
        ( ll_map_set lent_params ( string_data ( vec_at [String] . f params np_ir ) ) 1 )
    }
    // (AGORA-1258, AGORA-2036: once more where a slot is left that has no drop flag, with
    // such slots in the graph: what is borrowed only grows)
    : ~ i pass 0
    ~ < pass 2 {
        ? & >= fn_si 0 == + ( vec_at [i] . ctx sink_arity fn_si ) env_off np_ir {
            : ( Vec i ) fn_sidxs ( vec_at [( Vec i )] . ctx sink_idxs fn_si )
            : ~ i pi env_off
            ~ < pi np_ir {
                : i cpi - pi env_off
                // (AGORA-1874: nor is a closure's that it only keeps: who calls it
                // through a value reads no summary of it, and lends)
                // (AGORA-1943: a destructor's own is, where the type has parts to
                // release after its body: `drop_glue__T`)
                ? & & == pi 0 & == np_ir 1 ( string_starts_with fkey_s `__nurl_fn.drop__` ) == 1 ( ll_map_get . m def_fns ( string_data ( _tg_glue_of fkey_s ) ) ) {} {
                    ? | ! ( tv_vec_has_i fn_sidxs cpi ) & == env_off 1 ( tv_vec_has_i ( vec_at [( Vec i )] . ctx keep_idxs fn_si ) cpi ) {
                        ( ll_map_set lent_params ( string_data ( vec_at [String] . f params pi ) ) 1 )
                    } {
                        // (a `keeps=` position is a view kept, not raw text handed over)
                        ? & != 0 ( nurl_str_eq ( string_data ( vec_at [String] . f ptypes pi ) ) `i8*` ) ! ( tv_vec_has_i ( vec_at [( Vec i )] . ctx keep_idxs fn_si ) cpi ) {
                            ( ll_map_set raw_sink_p ( string_data ( vec_at [String] . f params pi ) ) 1 )
                        } {}
                    }
                }
                = pi + pi 1
            }
            // (…and a slot of this frame given such a parameter owns it, as one given a text
            // that a call made does: nothing else would release it)
            ? && == pass 0 > ( map_len [String i] raw_sink_p ) 0 {
                : ~ i spi 0
                ~ < spi ( vec_len [String] st_ptr ) {
                    : s op ( string_data ( vec_at [String] st_ptr spi ) )
                    ? && && ( ll_map_has raw_sink_p ( string_data ( vec_at [String] st_val spi ) ) ) ( ll_map_has . pinfo local op ) ! ( ll_map_has own_slots op ) {
                        ( ll_map_set own_slots op 1 )
                        ( vec_push [String] own_slot_list ( string_from op ) )
                    } {}
                    = spi + spi 1
                }
            } {}
            // Fixpoint: owning slots without drop flag that only ever store lent
            // params, loads from borrowed slots, or the result of a call that
            // lends its arguments whole (AGORA-1126, __tv_lent_call_bind: of one
            // argument, or of several, whose every block the slot then names)
            : ~ b chg T
            : i nos ( vec_len [String] own_slot_list )
            ~ chg {
                = chg F
                : ~ i oi 0
                ~ < oi nos {
                    : s sl ( string_data ( vec_at [String] own_slot_list oi ) )
                    ? & ! ( ll_map_has slot_idx sl ) ! ( ll_map_has borrowed sl ) {
                        : ~ i st_cnt 0
                        // (AGORA-1937) a slot's own value stored back into it, as nurlc
                        // writes a copy that is not needed: no other value
                        : ~ i st_own 0
                        : ~ b all_bor T
                        : i nst ( vec_len [String] st_ptr )
                        = li 0
                        ~ & < li nst all_bor {
                            ? ( nc_is ( vec_at [String] st_ptr li ) sl ) {
                                = st_cnt + st_cnt 1
                                : s sv ( string_data ( vec_at [String] st_val li ) )
                                // (AGORA-2036: a `null` is no owner's and no view: nurlc clears
                                // a raw slot so before its first value)
                                ? ! ( ll_is_reg sv ) {
                                    ? != 0 ( nurl_str_eq sv `null` ) { = st_own + st_own 1 } { = all_bor F }
                                } {
                                    ? & & ! ( ll_map_has lent_params sv ) ! ( __tv_lent_call_view ctx pinfo lent_params load_src_idx load_src_ptr sv ) ! ( __tv_lent_call_bind ctx pinfo lent_params load_src_idx load_src_ptr sv T ) {
                                        : i lsi ( ll_map_get load_src_idx sv )
                                        : b own_back & >= lsi 0 ( nc_is ( vec_at [String] load_src_ptr lsi ) sl )
                                        ? own_back { = st_own + st_own 1 } {}
                                        // (AGORA-1962: a field read in place out of a borrowed
                                        // slot's value, or a tracked one's: a view of that)
                                        : ~ String fbase ? | own_back < lsi 0 ( string_new ) ( __tv_field_base pinfo ( string_data ( vec_at [String] load_src_ptr lsi ) ) )
                                        // (AGORA-1970: …or an element read out of its memory)
                                        ? & & ! own_back >= lsi 0 == 0 ( string_len fbase ) {
                                            = fbase ( __tv_part_base pinfo ( string_data ( vec_at [String] load_src_ptr lsi ) ) )
                                            ? ! ( ll_map_has borrowed ( string_data fbase ) ) { = fbase ( string_new ) } {}
                                        } {}
                                        : b of_field & > ( string_len fbase ) 0 | ( ll_map_has borrowed ( string_data fbase ) ) ( ll_map_has slot_idx ( string_data fbase ) )
                                        ? & & ! own_back ! of_field | < lsi 0 ! ( ll_map_has borrowed ( string_data ( vec_at [String] load_src_ptr lsi ) ) ) {
                                            // (AGORA-1258, the second walk) a member read out of
                                            // a value a slot of the graph holds whole
                                            // (`extractvalue` of its load: a match's payload): a
                                            // view of what that slot keeps, linked to it where
                                            // stored (bor_val), so a read after its release fails
                                            // (AGORA-1937: or the whole value, under a second name
                                            // that has no flag of its own)
                                            ? & g_tv_flagless | != -1 ( __tv_member_owner sv . pinfo def_idx . pinfo def_rhs load_src_idx load_src_ptr . pinfo local slot_idx borrowed ) & >= lsi 0 ( __tv_keeps_whole pinfo slot_idx flag_names slot_uncond ( string_data ( vec_at [String] load_src_ptr lsi ) ) ) {
                                                ( ll_map_set fl_view sl 1 )
                                            } {
                                                // (AGORA-2164: or what memory holds, read in its place and
                                                // left there: a view of that)
                                                ? ! && && g_tv_flagless >= lsi 0 ( tv_place_view m ctx f . pinfo def_idx . pinfo def_rhs sl sv ( string_data ( vec_at [String] load_src_ptr lsi ) ) ) { = all_bor F } {}
                                            }
                                        } {}
                                    } {}
                                }
                            } {}
                            = li + li 1
                        }
                        ? & > st_cnt st_own all_bor {
                            ( ll_map_set borrowed sl 1 )
                            = chg T
                        } {}
                    } {}
                    = oi + oi 1
                }
            }
        } {}
        = pass + pass 1
        ? == pass 1 {
            : ~ b left F
            : ~ i oi 0
            ~ & ! left < oi ( vec_len [String] own_slot_list ) {
                : s sl ( string_data ( vec_at [String] own_slot_list oi ) )
                ? & & ( ll_map_has stored sl ) ! ( ll_map_has borrowed sl ) ! ( ll_map_has slot_idx sl ) {
                    = left T
                    = g_tv_flagless T
                    ( vec_clear [String] . ctx unflagged )
                    ( vec_push [String] . ctx unflagged ( string_from sl ) )
                } {}
                = oi + oi 1
            }
            ? ! left { = pass 2 } {}
        } {}
    }

    // Check every stored owning slot (not borrowed) has a drop flag
    : i nos ( vec_len [String] own_slot_list )
    : ~ i oi 0
    ~ < oi nos {
        : s sl ( string_data ( vec_at [String] own_slot_list oi ) )
        ? & & ( ll_map_has stored sl ) ! ( ll_map_has borrowed sl ) ! ( ll_map_has slot_idx sl ) {
            // (AGORA-1258) a slot nurlc gives no drop flag: one whose value
            // it always moves out (a returned local, a result's join slot).
            // On the second walk (tv_check_fn: only where this one refused
            // it), one read and written only whole, its address going nowhere
            // else, is a slot of the graph released by no operation: D's
            // checker then asks that every path hands its value on (no live
            // block at a return, none at a call that may panic unjournaled).
            // An unflagged slot used any other way stays refused.
            // (AGORA-2130: but for the panic journal's, which holds it as one always owned)
            ? | ( ll_map_has esc sl ) ! || ( __tv_whole_only sl . pinfo all_lines ) ( __tv_held_whole m ctx fname pinfo sl journal ) {
                // (the slot that stops the walk, which need not be the one it was begun again for)
                : String who ( string_from sl )
                ( string_push_str who ? ( ll_map_has esc sl ) `: its address goes elsewhere` ` is read or written in part` )
                ^ ( __tv_res_unsup fname ( string_data who ) )
            } {}
            // (AGORA-1874: nor is a capture whose owner is not known one)
            : ~ i ek 0
            ~ < ek ( vec_len [String] st_ptr ) {
                ? & ( nc_is ( vec_at [String] st_ptr ek ) sl ) ( ll_map_has env_caps ( string_data ( vec_at [String] st_val ek ) ) ) {
                    ^ ( __tv_res_unsup fname `a captured value in a slot given others` )
                } {}
                = ek + ek 1
            }
            : String uf ( string_from `!` )
            ( string_push_str uf sl )
            : i idx ( vec_len [String] slot_names )
            ( ll_map_set slot_idx sl idx )
            ( ll_map_set flag_idx ( string_data uf ) idx )
            ( ll_map_set fl_slots sl idx )
            ( vec_push [String] slot_names ( string_from sl ) )
            ( vec_push [String] flag_names uf )
            ( vec_push [b] slot_uncond T )
            ( vec_push [b] slot_jonly F )
        } {}
        = oi + oi 1
    }

    // (AGORA-1067) every function is walked: no shortcut answers for one
    // that shows no ownership operation. That answer was read off the LLVM
    // being checked (no tracked slot, no clone, drop or journal call, no call
    // with a sink): a codegen bug that left out a clone made a function
    // "trivial", and its placeholder graph was certified instead of the walk
    // that refuses it (a borrowed parameter returned as its own). The
    // graph certified is always the one the walk read.

    // Check no drop flag is given a computed i1 value
    = li 0
    ~ < li nall {
        : LlFlagStore fs ( ll_store_flag ( string_data ( vec_at [String] . pinfo all_lines li ) ) )
        ? & == . fs kind 2 ( ll_map_has flag_idx ( string_data . fs ptr ) ) {
            : i lfi ( ll_map_get load_f_idx ( string_data . fs val_reg ) )
            ? | < lfi 0 ! ( ll_map_has flag_idx ( string_data ( vec_at [String] load_f_ptr lfi ) ) ) {
                ^ ( __tv_res_unsup fname `a drop flag given a computed value` )
            } {}
        } {}
        = li + li 1
    }

    // Build insertvalue definition table (`ins_base`, `ins_idx`) for field-replacement detection
    : ( HashMap String i ) ins_of ( map_new [String i] )
    : ( Vec String ) ins_res ( vec_new [String] )
    : ( Vec String ) ins_base ( vec_new [String] )
    : ( Vec String ) ins_idx ( vec_new [String] )
    // the element each insertvalue puts in (AGORA-1057: an extractvalue of
    // the same index names that element's block again)
    : ( Vec String ) ins_elt ( vec_new [String] )
    : ( HashMap String i ) owning_ins ( map_new [String i] )
    // A raw text put into a struct (docs/MEMORY.md §2.13): an `s` field owns
    // nothing, it is a view of the text, which the text's own slot releases
    // after. (Where no release of that slot follows, the struct has the text
    // from here, as one an `unsafe` function returns does: a member, as before.)
    // `raw_vw`: the insertvalue puts in such a view, by its result. `vw_name`:
    // the registers and slots that may hold such a struct.
    : ( HashMap String i ) raw_vw ( map_new [String i] )
    : ( HashMap String i ) vw_name ( map_new [String i] )
    ? > ( map_len [String i] raw_slots ) 0 {
        ( __tv_raw_views f m ctx pinfo raw_slots raw_vw vw_name )
    } {}
    = li 0
    ~ < li nall {
        ~ && < li nall != 4 ( vec_at [i] lkind li ) { = li + li 1 }
        : LlInsert mi ( ll_insertvalue ? < li nall ( string_data ( vec_at [String] . pinfo all_lines li ) ) `` )
        ? . mi ok {
            ( ll_map_set ins_of ( string_data . mi res ) ( vec_len [String] ins_res ) )
            ( vec_push [String] ins_res . mi res )
            ( vec_push [String] ins_base . mi base_reg )
            ( vec_push [String] ins_idx . mi idx_key )
            ( vec_push [String] ins_elt . mi elt_word )
        } {}
        = li + li 1
    }

    // D0d: arm regions for ARM_ONLY slots of this function
    : ( Vec ( Vec i ) ) arms ( __tv_arm_regions f )
    : i n_arms / ( vec_len [( Vec i )] arms ) 2

    // Block label -> index map & register liveness (`live_out[bi]`)
    : ( HashMap String i ) lab_idx ( map_new [String i] )
    : ( Vec ( Vec i ) ) cfg_succs ( vec_new [( Vec i )] )
    : ( Vec ( HashMap String i ) ) blk_use ( vec_new [( HashMap String i )] )
    : ( Vec ( HashMap String i ) ) blk_def ( vec_new [( HashMap String i )] )
    : ( Vec String ) phi_reg ( vec_new [String] )
    : ( Vec i ) phi_pred ( vec_new [i] )
    // (AGORA-1106) each phi operand's phi, and every register some line
    // reads: a phi whose result nothing reads (nurlc's value of a block no
    // one takes) keeps none of its operands alive
    : ( Vec String ) phi_dst ( vec_new [String] )
    : ( HashMap String i ) refd ( map_new [String i] )
    : ( HashMap String i ) pdst ( map_new [String i] )
    // (AGORA-1608) the results the walk takes up at the call that makes
    // them: the candidates, less those with a use it does not read
    : ( HashMap String i ) eager ( __tv_eager_cands ctx m pinfo )
    : b has_eager > ( map_len [String i] eager ) 0
    = bi 0
    ~ < bi nb {
        ( ll_map_set lab_idx ( string_data . ( vec_at [LlBlock] . f blocks bi ) label ) bi )
        = bi + bi 1
    }
    // (one list of registers, emptied for each line)
    : ( Vec String ) rgs ( vec_new [String] )
    = bi 0
    ~ < bi nb {
        : ( Vec i ) sc ( vec_new [i] )
        : ( HashMap String i ) us ( map_new [String i] )
        : ( HashMap String i ) df ( map_new [String i] )
        : LlBlock blk ( vec_at [LlBlock] . f blocks bi )
        : i nl ( vec_len [String] . blk lines )
        : ~ i k 0
        ~ < k nl {
            : s ln ( string_data ( vec_at [String] . blk lines k ) )
            ? ( ll_is_br ln ) {
                : LlBrCond bc ( ll_br_cond ln )
                ? . bc ok {
                    : i ti ( ll_map_get lab_idx ( string_data . bc t_lab ) )
                    : i ei ( ll_map_get lab_idx ( string_data . bc e_lab ) )
                    ? >= ti 0 { ( vec_push [i] sc ti ) } {}
                    ? >= ei 0 { ( vec_push [i] sc ei ) } {}
                } {
                    ?? ( ll_br ln ) {
                        T bl → {
                            : i ti ( ll_map_get lab_idx ( string_data bl ) )
                            ? >= ti 0 { ( vec_push [i] sc ti ) } {}
                        }
                        F → {}
                    }
                }
            } {}
            : ( Slice u ) lt ( slice_of_str ln )
            : ~ i rhs_st 0
            : String lhs ?? ( ll_lhs_reg lt rhs_st ) { T r → r F → ( string_new ) }
            // (the line's right side, where it lies: asked of every line)
            = rhs_st ( ll_skip_ws lt ? > ( string_len lhs ) 0 rhs_st 0 ( slice_len [u] lt ) )
            ? ( ll_at lt rhs_st `phi ` ) {
                : String rtr ( string_trim ( ll_cut lt rhs_st - ( slice_len [u] lt ) rhs_st ) )
                // parse each `[ v, %pred ]` group on its own: the type
                // before the first may be a register-like `%T`, and a
                // constant `v` names no register
                : ( Slice u ) pt ( slice_of_str ( string_data rtr ) )
                : i ptn ( slice_len [u] pt )
                // (AGORA-1106) only a phi of an owning type can forward a
                // tracked value; any other keeps its operands alive as before
                : ~ i pty_end 4
                ~ & < pty_end ptn != ( slice_byte pt pty_end ) 91 { = pty_end + pty_end 1 }
                : String pty ( ll_cut pt 4 - pty_end 4 )
                : b pown ( tv_owns ctx m ( string_data ( string_trim pty ) ) )
                ? pown { ( ll_map_set pdst ( string_data lhs ) 1 ) } {}
                : ~ i pa 0
                ~ < pa ptn {
                    ? == ( slice_byte pt pa ) 91 {
                        : ~ i pz + pa 1
                        ~ & < pz ptn != ( slice_byte pt pz ) 93 { = pz + pz 1 }
                        : String grp ( ll_cut pt + pa 1 - pz + pa 1 )
                        ( vec_clear [String] rgs )
                        ( ll_find_regs ( string_data grp ) rgs )
                        : i ngr ( vec_len [String] rgs )
                        // the value is a register only when the group opens
                        // with one (a constant expression's `%T` is a type);
                        // the label is the group's last name
                        : String gtr ( string_trim grp )
                        ? & >= ngr 2 ( string_starts_with gtr `%` ) {
                            : String rv ( string_clone ( vec_at [String] rgs 0 ) )
                            : String plab ( string_clone ( vec_at [String] rgs - ngr 1 ) )
                            : String plab_name ( string_substr plab 1 - ( string_len plab ) 1 )
                            : i pbi ( ll_map_get lab_idx ( string_data plab_name ) )
                            ? has_eager { ( ll_map_del eager ( string_data rv ) ) } {}
                            ? >= pbi 0 {
                                ( vec_push [String] phi_reg rv )
                                ( vec_push [i] phi_pred pbi )
                                ( vec_push [String] phi_dst ? pown ( string_clone lhs ) ( string_new ) )
                            } {}
                        } {}
                        = pa pz
                    } {}
                    = pa + pa 1
                }
            } {
                ( vec_clear [String] rgs )
                ( ll_find_regs_from lt rhs_st rgs )
                : i nrg ( vec_len [String] rgs )
                : ~ i ri 0
                ~ < ri nrg {
                    : s rn ( string_data ( vec_at [String] rgs ri ) )
                    ? & & has_eager ( ll_map_has eager rn ) ! ( __tv_eager_use ctx m pinfo ln ) { ( ll_map_del eager rn ) } {}
                    // (AGORA-1128) only a value is live: a line's `%name`s
                    // also take in a branch's labels and named types, which
                    // nothing defines, so each was live in every block before
                    // its use (a function's live sets grew with its block
                    // count). A value is a register some line defines or a
                    // parameter; each name's liveness is its own, so the
                    // values' liveness is as before
                    ? | ( ll_map_has . pinfo def_idx rn ) ( ll_map_has . pinfo params rn ) {
                        ? ! ( ll_map_has df rn ) { ( ll_map_set us rn 1 ) } {
                            ? ( ll_map_has pdst rn ) { ( ll_map_set refd rn 1 ) } {}
                        }
                    } {}
                    = ri + ri 1
                }
            }
            ? > ( string_len lhs ) 0 { ( ll_map_set df ( string_data lhs ) 1 ) } {}
            = k + k 1
        }
        ( vec_push [( Vec i )] cfg_succs sc )
        ( vec_push [( HashMap String i )] blk_use us )
        ( vec_push [( HashMap String i )] blk_def df )
        = bi + bi 1
    }
    // (AGORA-1280) the joins the walk reads: an owning `phi` nurlc notes as
    // a value join, each of whose values is a fresh call result (`jphi`, 1;
    // a join of anything else stays as before, 0)
    : ( HashMap String i ) jphi ( map_new [String i] )
    : ~ b has_jphi F
    : ~ i jh 0
    ~ < jh ( vec_len [String] phi_dst ) {
        : s jhd ( string_data ( vec_at [String] phi_dst jh ) )
        ? & > ( nurl_str_len jhd ) 0 ( __tv_join_noted f jhd ) {
            : i jprev ( ll_map_get jphi jhd )
            : b jfr ( __tv_call_fresh ctx pinfo ( string_data ( vec_at [String] phi_reg jh ) ) )
            ? != jprev 0 { ( ll_map_set jphi jhd ? jfr 1 0 ) } {}
        } {}
        = jh + jh 1
    }
    = jh 0
    ~ < jh ( vec_len [String] phi_dst ) {
        ? == ( ll_map_get jphi ( string_data ( vec_at [String] phi_dst jh ) ) ) 1 { = has_jphi T } {}
        = jh + jh 1
    }
    // (AGORA-1106) a phi's result read in a later block is in that block's
    // uses, one read in its own block was recorded above, one read by a
    // phi is a phi operand
    : i nph ( vec_len [String] phi_reg )
    : ~ i pq 0
    ~ < pq nph {
        : s pd ( string_data ( vec_at [String] phi_dst pq ) )
        ? & > ( nurl_str_len pd ) 0 ! ( ll_map_has refd pd ) {
            : ~ i pb 0
            ~ & < pb nb ! ( ll_map_has refd pd ) {
                ? ( ll_map_has ( vec_at [( HashMap String i )] blk_use pb ) pd ) { ( ll_map_set refd pd 1 ) } {}
                = pb + pb 1
            }
        } {}
        // (an owning phi's operand read by another phi)
        ? ( ll_map_has pdst ( string_data ( vec_at [String] phi_reg pq ) ) ) { ( ll_map_set refd ( string_data ( vec_at [String] phi_reg pq ) ) 1 ) } {}
        = pq + pq 1
    }
    // Add phi operands to pred's use
    : ~ i phi 0
    ~ < phi nph {
        : i pbi ( vec_at [i] phi_pred phi )
        : s rn ( string_data ( vec_at [String] phi_reg phi ) )
        : s pdv ( string_data ( vec_at [String] phi_dst phi ) )
        ? & | == 0 ( nurl_str_len pdv ) ( ll_map_has refd pdv ) ! ( ll_map_has ( vec_at [( HashMap String i )] blk_def pbi ) rn ) {
            ( ll_map_set ( vec_at [( HashMap String i )] blk_use pbi ) rn 1 )
        } {}
        = phi + phi 1
    }
    // Liveness fixpoint (`live_in`, `live_out`), over the values numbered:
    // a register some line defines its `def_idx`, a parameter the
    // definitions' count plus its index (`__tv_val_id`). Each block's sets
    // are `lw` words of bits, block `bi`'s at `bi * lw`, so the fixpoint
    // holds a bit per value and block where a hash map of names held a copy
    // of each name (AGORA-1128: a 4272-block function of nurlc's took
    // minutes and gigabytes). A block is worked again only when a
    // successor's live-in grew (`ldirty`), and blocks go last to first, as
    // a backward problem settles fastest that way. The least fixpoint is
    // the same in any order.
    : i nval + ( vec_len [String] . pinfo def_rhs ) ( vec_len [String] . f params )
    : i lw / + nval 63 64
    : ( Vec i ) live_in ( vec_zeroed [i] * nb lw )
    : ( Vec i ) live_out ( vec_zeroed [i] * nb lw )
    : ( Vec i ) ladd ( vec_zeroed [i] lw )
    : ( Vec ( Vec i ) ) blk_def_v ( vec_new [( Vec i )] )
    : ( Vec ( Vec i ) ) cfg_preds ( vec_new [( Vec i )] )
    : ( Vec b ) ldirty ( vec_new [b] )
    = bi 0
    ~ < bi nb {
        // live in to start with: the block's own uses
        : ( Vec i ) uv ( __tv_val_ids pinfo ( vec_at [( HashMap String i )] blk_use bi ) )
        : ~ i ui 0
        ~ < ui ( vec_len [i] uv ) {
            ( __tv_bit_set live_in * bi lw ( vec_at [i] uv ui ) )
            = ui + ui 1
        }
        ( vec_push [( Vec i )] blk_def_v ( __tv_val_ids pinfo ( vec_at [( HashMap String i )] blk_def bi ) ) )
        ( vec_push [( Vec i )] cfg_preds ( vec_new [i] ) )
        ( vec_push [b] ldirty T )
        = bi + bi 1
    }
    = bi 0
    ~ < bi nb {
        : ( Vec i ) sc ( vec_at [( Vec i )] cfg_succs bi )
        : ~ i si 0
        ~ < si ( vec_len [i] sc ) {
            ( vec_push [i] ( vec_at [( Vec i )] cfg_preds ( vec_at [i] sc si ) ) bi )
            = si + si 1
        }
        = bi + bi 1
    }
    : ~ b lchg T
    ~ lchg {
        = lchg F
        = bi nb
        ~ > bi 0 {
            = bi - bi 1
            ? ( vec_at [b] ldirty bi ) {
                ( vec_set [b] ldirty bi F )
                : i ob * bi lw
                // live out: what each successor has live in
                : ( Vec i ) sc ( vec_at [( Vec i )] cfg_succs bi )
                : ~ i si 0
                ~ < si ( vec_len [i] sc ) {
                    : i sb * ( vec_at [i] sc si ) lw
                    : ~ i k 0
                    ~ < k lw {
                        ( vec_set [i] live_out + ob k | ( vec_at [i] live_out + ob k ) ( vec_at [i] live_in + sb k ) )
                        = k + k 1
                    }
                    = si + si 1
                }
                // live in grows by what is live out, not yet live in, and
                // not defined here (its uses are in from the start)
                : ~ i k 0
                ~ < k lw {
                    ( vec_set [i] ladd k & ( vec_at [i] live_out + ob k ) - -1 ( vec_at [i] live_in + ob k ) )
                    = k + k 1
                }
                : ( Vec i ) dv ( vec_at [( Vec i )] blk_def_v bi )
                : ~ i di 0
                ~ < di ( vec_len [i] dv ) {
                    : i d ( vec_at [i] dv di )
                    ( vec_set [i] ladd / d 64 & ( vec_at [i] ladd / d 64 ) - -1 << 1 % d 64 )
                    = di + di 1
                }
                : ~ b grew F
                = k 0
                ~ < k lw {
                    : i a ( vec_at [i] ladd k )
                    ? != a 0 {
                        ( vec_set [i] live_in + ob k | ( vec_at [i] live_in + ob k ) a )
                        = grew T
                    } {}
                    = k + k 1
                }
                ? grew {
                    : ( Vec i ) pv ( vec_at [( Vec i )] cfg_preds bi )
                    : ~ i pj 0
                    ~ < pj ( vec_len [i] pv ) {
                        ( vec_set [b] ldirty ( vec_at [i] pv pj ) T )
                        = pj + pj 1
                    }
                    = lchg T
                } {}
            } {}
        }
    }

    // A phi's operand is read on the edge from its block: live out of it
    : ~ i php 0
    ~ < php ( vec_len [String] phi_reg ) {
        : s pdl ( string_data ( vec_at [String] phi_dst php ) )
        ? | == 0 ( nurl_str_len pdl ) ( ll_map_has refd pdl ) {
            ( __tv_bit_set live_out * ( vec_at [i] phi_pred php ) lw ( __tv_val_id pinfo ( string_data ( vec_at [String] phi_reg php ) ) ) )
        } {}
        = php + php 1
    }

    // Fixed slots: 0 .. n_alloca - 1 are tracked allocas;
    // n_alloca .. n_fixed - 1 are owning parameters.
    : i n_alloca ( vec_len [String] slot_names )
    : ( HashMap String i ) vslot_map ( map_new [String i] )
    : ~ i total_slots n_alloca
    : ( Vec i ) param_slots ( vec_new [i] )
    : ( Vec b ) param_is_lent ( vec_new [b] )
    : ( HashMap String i ) lent_same ( map_new [String i] )
    : ~ ( HashMap String i ) homes ( map_new [String i] )
    : ~ b homes_done F
    // (AGORA-1269) the slots of the parameters changed through their handle
    // (A2's `inout`): the caller's, neither lent nor owned here; marked
    // `SG_CHG` at entry, a mark the walk carries with the value (`tv_chg`)
    : ( Vec i ) chg_slots ( vec_new [i] )
    // (AGORA-1259) the virtual slot of the load a `ret` of an owning value
    // hands back (A2's result variable: `copy RES v; off v` at the load,
    // `sink RES` at the `ret`): the slot map's key `res`; -1: none
    : ( Vec i ) res_slot ( vec_new [i] )
    // (AGORA-1280) every move-load's virtual slot above: a `ret` of one
    // hands back the result variable already
    : ( Vec i ) res_ld ( vec_new [i] )
    // (AGORA-1104) each owning parameter slot's parameter index
    : ( Vec i ) param_index ( vec_new [i] )
    : ~ i pi 0
    ~ < pi np {
        : s pn ( string_data ( vec_at [String] . f params pi ) )
        : s pty ( string_data ( vec_at [String] . f ptypes pi ) )
        ? ( tv_owns ctx m pty ) {
            : i ps total_slots
            = total_slots + total_slots 1
            ( ll_map_set vslot_map pn ps )
            ( vec_push [i] param_slots ps )
            ( vec_push [i] param_index pi )
            // (AGORA-1269) a parameter the function changes through its
            // handle is A2's `inout` one: the caller's slot, which this
            // frame does not hold (no `lent`, as D.Tie's arrival has none)
            // (a `sink` one is the callee's own, whatever else its summary
            // says: A2's mode reads `sink` first)
            // (AGORA-1874: so is a capture the body changes in place, `capmut`)
            : i ecap ( ll_map_get env_caps pn )
            : b pchg & ( ll_map_has lent_params pn ) ? > ecap 0 ( tv_capture_changed ctx fkey - ecap 1 ) ( __tv_param_changed ctx fkey_s pi )
            ? pchg { ( vec_push [i] chg_slots ps ) } {}
            ( vec_push [b] param_is_lent & ( ll_map_has lent_params pn ) ! pchg )
            ? & ( ll_map_has lent_params pn ) ! pchg { ( ll_map_set lent_same pn 1 ) } {}
        } {}
        = pi + pi 1
    }
    : i n_fixed total_slots

    // registers whose value tracked memory owns that the walk state no
    // longer names: one whose `reg_slot` entry went when it died, one stored
    // into a tracked slot (the raw-memory guard's walk reads it; a register
    // names one value on every path, so this holds for the function)
    : ( HashMap String i ) dead_slot ( map_new [String i] )
    // (AGORA-1943) the loads of a field in place -> the register that names the value
    // each is a view of
    : ( HashMap String i ) fld_vw ( map_new [String i] )
    : ( HashMap String i ) links ( map_new [String i] )
    // (AGORA-1962) …and those of a lent parameter's
    : ( HashMap String i ) lent_rd ( map_new [String i] )
    // (AGORA-1970) an aggregate made around such a value, or around a lent parameter's
    // own, in a block whose return says the result is lent -> that parameter's slot + 1;
    // of more of them each, twelve bits apart (__tv_lent_both)
    : ( HashMap String i ) agg_lent ( map_new [String i] )
    // the last line of each block that loads each slot (`<block>\t<ptr>`):
    // a flag clear with a load of its slot still to come in the block is
    // deferred to that load (the move)
    : ( HashMap String i ) last_load ( map_new [String i] )
    // (both are of tracked slots: a function with none reads nothing here)
    = bi ? > ( map_len [String i] slot_idx ) 0 0 nb
    ~ < bi nb {
        : LlBlock lb ( vec_at [LlBlock] . f blocks bi )
        : i lbn ( vec_len [String] . lb lines )
        : ~ i lj 0
        ~ < lj lbn {
            : s lls ( string_data ( vec_at [String] . lb lines lj ) )
            // a register stored into a tracked slot (anywhere: before the
            // walk, so its order of visits does not matter)
            ? ( __tv_is_store lls ) {
                : LlStore lst ( ll_parse_store lls )
                ? & & == . lst status 1 ( ll_is_reg ( string_data . lst val ) ) ( ll_map_has slot_idx ( string_data . lst ptr ) ) {
                    ( ll_map_set dead_slot ( string_data . lst val ) ( ll_map_get slot_idx ( string_data . lst ptr ) ) )
                } {}
            } {}
            ? ( __tv_is_load lls ) {
                : LlLoad lpl ( ll_parse_load lls )
                ? == . lpl status 1 {
                    : String lk ( string_new )
                    ( string_push_int lk bi )
                    ( string_push_char lk 9 )
                    ( string_push_str lk ( string_data . lpl ptr ) )
                    ( ll_map_set last_load ( string_data lk ) lj )
                } {}
            } {}
            = lj + lj 1
        }
        = bi + bi 1
    }

    // Temporaries (call results never stored into a slot): their aliases
    // through clones that did not clone, and the roots the model tracks.
    // protections met on the walk (D0b/D0d, soft): slot, allowed blocks
    : ( Vec i ) prot_s ( vec_new [i] )
    : ( Vec ( Vec i ) ) prot_b ( vec_new [( Vec i )] )
    // a load's virtual slot -> the slot it was loaded from (a register is
    // loaded from one slot: SSA), so a leak a register holds is traced to its
    // slot's source (AGORA-1057)
    : ( HashMap String i ) vload_src ( map_new [String i] )
    : ( HashMap String i ) tmp_alias ( map_new [String i] )
    : ( Vec String ) tmp_src ( vec_new [String] )
    : ( HashMap String i ) tmp_roots ( map_new [String i] )
    // (AGORA-1990) the literals a call's fresh result is in (one of literals that hold
    // none, a handle made of a number, is not)
    : ( HashMap String i ) lit_fresh ( map_new [String i] )
    // (…and the journal's slot each result in one was stored into beside it)
    : ( HashMap String i ) lit_held ( map_new [String i] )
    // (…and the block that makes each such literal)
    : ( HashMap String i ) lit_made ( map_new [String i] )
    // (…and one of them loose at a panic point: said at the end, after what is a mismatch)
    : ~ b loose_new F
    // (a literal no tracked member of which the walk holds, `tmp_roots` 3,
    // that carries no fresh value either: scalars only; as a base it adds
    // no fresh value to what is built on it, review of github#2533)
    : ( HashMap String i ) lit_scalar ( map_new [String i] )
    // (an aggregate register carrying fresh values -> the aggregate registers
    // carrying fresh values it was built from, by base or element, at any
    // depth: its count includes theirs. An SSA register's derivation is its
    // instruction's, the same on every path. Review of github#2533)
    : ( HashMap String i ) anc_ix ( map_new [String i] )
    : ( Vec ( Vec String ) ) anc_l ( vec_new [( Vec String )] )

    // Worklist abstract interpretation
    : ( Vec b ) visited ( vec_new [b] )
    : ( Vec i ) visit_cnt ( vec_new [i] )
    : ( Vec TvAbs ) invs ( vec_new [TvAbs] )
    // (one for each block a walk comes to, made then: `meta_at` says which is a block's, -1 for none)
    : ( Vec TvMeta ) metas ( vec_with_cap [TvMeta] nb )
    : ( Vec i ) meta_at ( vec_new [i] )
    : ( Vec ( Vec TvOp ) ) blk_ops ( vec_new [( Vec TvOp )] )
    : ( Vec ( Vec i ) ) blk_succs ( vec_new [( Vec i )] )
    : ( Vec b ) blk_is_ret ( vec_new [b] )
    // (AGORA-1840) what each block hands to calls through a value: pairs of the
    // ops before the call and a slot
    : ( Vec ( Vec i ) ) blk_hand ( vec_new [( Vec i )] )
    : b has_raw_slots > ( map_len [String i] raw_slots ) 0
    = bi 0
    ~ < bi nb {
        ( vec_push [b] visited F )
        ( vec_push [i] visit_cnt 0 )
        ( vec_push [TvAbs] invs ( tv_abs_init total_slots ) )
        ( vec_push [i] meta_at ? == bi 0 0 -1 )
        ? == bi 0 { ( vec_push [TvMeta] metas ( __tv_meta_init n_alloca has_raw_slots ) ) } {}
        ( vec_push [( Vec TvOp )] blk_ops ( vec_new [TvOp] ) )
        ( vec_push [( Vec i )] blk_succs ( vec_new [i] ) )
        ( vec_push [b] blk_is_ret F )
        ( vec_push [( Vec i )] blk_hand ( vec_new [i] ) )
        = bi + bi 1
    }

    // Seed entry block 0
    // (AGORA-1206, AGORA-1218) Before the walk, over every block whatever
    // their order: the pointers derived from a raw slot (`raw_alias`),
    // nurlc's panic frame (`jf_regs`), owned raw text copies (`raw_owncp`),
    // whether owned raw text is ever stored into untracked memory (`raw_esc`),
    // and raw text values loaded from such memory (`raw_mem_ld`). Each line is
    // tokenized at most once into one integer def-use graph (`u_idx`/`u_list`),
    // and all four closures propagate by worklist in O(N + E) time.
    ? > ( map_len [String i] raw_slots ) 0 {
        : ( HashMap String i ) u_idx ( map_new [String i] )
        : ( Vec ( Vec i ) ) u_list ( vec_new [( Vec i )] )
        : ( Vec String ) pw_def ( vec_new [String] )
        : ( Vec b ) pw_copy ( vec_new [b] )
        : ( Vec String ) ra_q ( vec_new [String] )
        : ( Vec String ) jf_q ( vec_new [String] )
        : ( Vec String ) oc_q ( vec_new [String] )
        : ( Vec i ) pw_loads ( vec_new [i] )
        : ( Vec i ) pw_stores ( vec_new [i] )
        : ( HashMap String i ) raw_owncp ( map_new [String i] )
        : ( HashMap String i ) raw_fresh_reg ( map_new [String i] )
        : ~ i rli 0
        ~ < rli nall {
            : s rls ( string_data ( vec_at [String] . pinfo all_lines rli ) )
            : i rlk ( __tv_line_kind rls )
            ? == rlk 2 {
                ( vec_push [i] pw_stores rli )
            } {
                ? ( __tv_defines_reg rls ) {
                    ? ( __tv_is_load rls ) {
                        ( vec_push [i] pw_loads rli )
                    } {
                        : String rdf ( ll_first_word rls )
                        : s rdfs ( string_data rdf )
                        : b is_copy & != rlk 3 ! ( __tv_is_icmp rls )
                        : i dni ( vec_len [String] pw_def )
                        ( vec_push [String] pw_def ( string_clone rdf ) )
                        ( vec_push [b] pw_copy is_copy )
                        ? & != 0 ( nurl_str_eq rdfs `%__jf` ) >= ( nurl_str_find rls ` = alloca ` ) 0 {
                            ? ! ( ll_map_has jf_regs `%__jf` ) {
                                ( ll_map_set jf_regs `%__jf` 1 )
                                ( vec_push [String] jf_q ( string_from `%__jf` ) )
                            } {}
                        } {}
                        ? & == rlk 3 ( __tv_is_raw_fresh ctx m pinfo raw_fresh_cache rdfs ) {
                            ( ll_map_set raw_fresh_reg rdfs 1 )
                            ? ! ( ll_map_has raw_owncp rdfs ) {
                                ( ll_map_set raw_owncp rdfs 1 )
                                ( vec_push [String] oc_q ( string_clone rdf ) )
                            } {}
                        } {}
                        : ( Vec String ) rw ( __tv_operands rls )
                        : ~ i rwi 1
                        ~ < rwi ( vec_len [String] rw ) {
                            : s w ( string_data ( vec_at [String] rw rwi ) )
                            ? ( ll_is_reg w ) {
                                ( __tv_uadd u_idx u_list w dni )
                                ? & ! ( ll_map_has raw_alias rdfs ) ( ll_map_has raw_slots w ) {
                                    ( ll_map_set raw_alias rdfs ( ll_map_get slot_idx w ) )
                                    ( vec_push [String] ra_q ( string_clone rdf ) )
                                } {}
                            } {}
                            = rwi + rwi 1
                        }
                    }
                } {}
            }
            = rli + rli 1
        }
        // Worklist 1: `raw_alias` closure
        ~ > ( vec_len [String] ra_q ) 0 {
            : String u ?? ( vec_pop [String] ra_q ) { T x → x F → ( string_new ) }
            : i uslot ( ll_map_get raw_alias ( string_data u ) )
            : i ui ( ll_map_get u_idx ( string_data u ) )
            ? >= ui 0 {
                : ( Vec i ) us ( vec_at [( Vec i )] u_list ui )
                : ~ i uk 0
                ~ < uk ( vec_len [i] us ) {
                    : String v ( vec_at [String] pw_def ( vec_at [i] us uk ) )
                    ? ! ( ll_map_has raw_alias ( string_data v ) ) {
                        ( ll_map_set raw_alias ( string_data v ) uslot )
                        ( vec_push [String] ra_q ( string_clone v ) )
                    } {}
                    = uk + uk 1
                }
            } {}
        }
        // Worklist 2: `jf_regs` closure
        ~ > ( vec_len [String] jf_q ) 0 {
            : String u ?? ( vec_pop [String] jf_q ) { T x → x F → ( string_new ) }
            : i ui ( ll_map_get u_idx ( string_data u ) )
            ? >= ui 0 {
                : ( Vec i ) us ( vec_at [( Vec i )] u_list ui )
                : ~ i uk 0
                ~ < uk ( vec_len [i] us ) {
                    : String v ( vec_at [String] pw_def ( vec_at [i] us uk ) )
                    ? ! ( ll_map_has jf_regs ( string_data v ) ) {
                        ( ll_map_set jf_regs ( string_data v ) 1 )
                        ( vec_push [String] jf_q ( string_clone v ) )
                    } {}
                    = uk + uk 1
                }
            } {}
        }
        // Worklist 3: `raw_owncp` closure (seeded from raw-slot loads, fresh
        // calls, and sink parameters)
        ? > ( map_len [String i] raw_sink_p ) 0 {
            : ( Vec String ) rsp_ks ( map_keys [String i] raw_sink_p )
            : ~ i rski 0
            ~ < rski ( vec_len [String] rsp_ks ) {
                ( vec_push [String] oc_q ( string_clone ( vec_at [String] rsp_ks rski ) ) )
                = rski + rski 1
            }
        } {}
        : ~ i pli 0
        ~ < pli ( vec_len [i] pw_loads ) {
            : s rls ( string_data ( vec_at [String] . pinfo all_lines ( vec_at [i] pw_loads pli ) ) )
            ? ( __tv_rhs_names_raw_slot raw_slots raw_alias rls ) {
                : String odf ( ll_first_word rls )
                ? ! ( ll_map_has raw_owncp ( string_data odf ) ) {
                    ( ll_map_set raw_owncp ( string_data odf ) 1 )
                    ( vec_push [String] oc_q odf )
                } {}
            } {}
            = pli + pli 1
        }
        ~ > ( vec_len [String] oc_q ) 0 {
            : String u ?? ( vec_pop [String] oc_q ) { T x → x F → ( string_new ) }
            : i ui ( ll_map_get u_idx ( string_data u ) )
            ? >= ui 0 {
                : ( Vec i ) us ( vec_at [( Vec i )] u_list ui )
                : ~ i uk 0
                ~ < uk ( vec_len [i] us ) {
                    : i di_u ( vec_at [i] us uk )
                    ? ( vec_at [b] pw_copy di_u ) {
                        : String v ( vec_at [String] pw_def di_u )
                        ? ! ( ll_map_has raw_owncp ( string_data v ) ) {
                            ( ll_map_set raw_owncp ( string_data v ) 1 )
                            ( vec_push [String] oc_q ( string_clone v ) )
                        } {}
                    } {}
                    = uk + uk 1
                }
            } {}
        }
        // Store scan over `pw_stores` only: record untracked spills (`raw_esc`)
        : ~ i psi 0
        ~ < psi ( vec_len [i] pw_stores ) {
            : s rls ( string_data ( vec_at [String] . pinfo all_lines ( vec_at [i] pw_stores psi ) ) )
            : LlStore rst ( ll_parse_store rls )
            ? == . rst status 1 {
                : String rsv ( ll_last_word ( string_data . rst val ) )
                : s rsp ( string_data . rst ptr )
                : i rdi ( ll_map_get . pinfo def_idx ( string_data rsv ) )
                : ~ b rfromslot F
                ? >= rdi 0 {
                    : s rdr ( string_data ( vec_at [String] . pinfo def_rhs rdi ) )
                    ? >= ( nurl_str_find rdr `load` ) 0 { = rfromslot ( __tv_rhs_names_raw_slot raw_slots raw_alias rdr ) } {}
                } {}
                : b rown | | | ( ll_map_has raw_fresh_reg ( string_data rsv ) ) ( ll_map_has raw_sink_p ( string_data rsv ) ) rfromslot ( ll_map_has raw_owncp ( string_data rsv ) )
                ? & & rown ! ( ll_map_has slot_idx rsp ) ! ( ll_map_has jf_regs rsp ) {
                    = raw_esc T
                    : String ert ( __tv_mem_root pinfo rsp )
                    ? == 0 ( string_len ert ) { = esc_any T } { ( ll_map_set esc_roots ( string_data ert ) 1 ) }
                } {}
            } {}
            = psi + psi 1
        }
        // Worklist 4: `raw_mem_ld` (raw text values loaded from memory the
        // spill may have reached, and every copy of them)
        ? raw_esc {
            : ( Vec String ) ml_q ( vec_new [String] )
            = pli 0
            ~ < pli ( vec_len [i] pw_loads ) {
                : s rls ( string_data ( vec_at [String] . pinfo all_lines ( vec_at [i] pw_loads pli ) ) )
                // (the parsed load: `volatile` and `align` spellings alike)
                : LlLoad mld ( ll_parse_load rls )
                ? & == . mld status 1 | != 0 ( nurl_str_eq ( string_data . mld ty ) `i8*` ) != 0 ( nurl_str_eq ( string_data . mld ty ) `ptr` ) {
                    ? ! ( ll_map_has raw_slots ( string_data . mld ptr ) ) {
                        : String lsrc ( string_clone . mld ptr )
                        : String lrt ( __tv_mem_root pinfo ( string_data lsrc ) )
                        ? | | esc_any == 0 ( string_len lrt ) ( ll_map_has esc_roots ( string_data lrt ) ) {
                            ? ! ( ll_map_has raw_mem_ld ( string_data . mld reg ) ) {
                                ( ll_map_set raw_mem_ld ( string_data . mld reg ) 1 )
                                ( vec_push [String] ml_q ( string_clone . mld reg ) )
                            } {}
                        } {}
                    } {}
                } {}
                = pli + pli 1
            }
            ~ > ( vec_len [String] ml_q ) 0 {
                : String u ?? ( vec_pop [String] ml_q ) { T x → x F → ( string_new ) }
                : i ui ( ll_map_get u_idx ( string_data u ) )
                ? >= ui 0 {
                    : ( Vec i ) us ( vec_at [( Vec i )] u_list ui )
                    : ~ i uk 0
                    ~ < uk ( vec_len [i] us ) {
                        : i di_u ( vec_at [i] us uk )
                        ? ( vec_at [b] pw_copy di_u ) {
                            : String v ( vec_at [String] pw_def di_u )
                            ? ! ( ll_map_has raw_mem_ld ( string_data v ) ) {
                                ( ll_map_set raw_mem_ld ( string_data v ) 1 )
                                ( vec_push [String] ml_q ( string_clone v ) )
                            } {}
                        } {}
                        = uk + uk 1
                    }
                } {}
            }
        } {}
    } {}
    ( vec_set [b] visited 0 T )
    : TvMeta m0 ( vec_at [TvMeta] metas 0 )
    // Seed owning parameter reg_slot mappings in meta0
    = pi 0
    : ~ i pki 0
    ~ < pi np {
        : s pn ( string_data ( vec_at [String] . f params pi ) )
        : s pty ( string_data ( vec_at [String] . f ptypes pi ) )
        ? ( tv_owns ctx m pty ) {
            ( ll_map_set . m0 reg_slot pn ( vec_at [i] param_slots pki ) )
            = pki + pki 1
        } {}
        = pi + pi 1
    }

    : ( Vec i ) work ( vec_new [i] )
    ( vec_push [i] work 0 )
    : b has_forget ( ll_map_has . ctx forgets fkey )
    : ( Vec i ) fail_tgt ( vec_new [i] )
    : ( Vec TvAbs ) fail_abs ( vec_new [TvAbs] )
    // (AGORA-1126) a join that failed where the paths' borrowed slots hold
    // views of different slots: the target's ops read the views one path
    // gave, so a probe of the other's state through them proves nothing
    : ~ b fail_bor F

    ~ > ( vec_len [i] work ) 0 {
        : i cur ?? ( vec_pop [i] work ) { T x → x F → -1 }
        : i vc + ( vec_at [i] visit_cnt cur ) 1
        ( vec_set [i] visit_cnt cur vc )
        ? > vc 32 {
            ^ ( __tv_res_unsup fname `a loop whose drop state did not converge` )
        } {}

        : ~ TvAbs abs ( tv_abs_clone ( vec_at [TvAbs] invs cur ) )
        ( tv_abs_pad abs total_slots )
        // (AGORA-1212, AGORA-1213) `raw_null`, `raw_unk` and `reg_null` are
        // carried in `TvMeta` across edges and joined at CFG joins; only
        // block-local load/lent/pending hand-over tables reset here.
        : ~ i rlz 0
        ~ < rlz ( vec_len [String] raw_ld ) { ? > ( string_len ( vec_at [String] raw_ld rlz ) ) 0 { ( vec_set [String] raw_ld rlz ( string_new ) ) } {} = rlz + rlz 1 }
        ? > ( map_len [String i] raw_lent ) 0 { = raw_lent ( map_new [String i] ) } {}
        ? > ( map_len [String i] raw_pend ) 0 { = raw_pend ( map_new [String i] ) } {}
        ? > ( vec_len [String] raw_pend_v ) 0 { = raw_pend_v ( vec_new [String] ) } {}
        ? has_ret_own_get {
            ? > ( string_len last_raw_call ) 0 { = last_raw_call ( string_new ) } {}
            ? > ( string_len last_raw_ind ) 0 { = last_raw_ind ( string_new ) } {}
            ? > ( vec_len [String] ret_own_names ) 0 { = ret_own_names ( vec_new [String] ) } {}
            ? > ( map_len [String i] ret_own_get ) 0 { = ret_own_get ( map_new [String i] ) } {}
            ? > ( map_len [String i] ret_own_zero ) 0 { = ret_own_zero ( map_new [String i] ) } {}
            ? > ( map_len [String i] ret_own_cond_v ) 0 { = ret_own_cond_v ( map_new [String i] ) } {}
            ? > ( map_len [String i] ret_own_cond_pol ) 0 { = ret_own_cond_pol ( map_new [String i] ) } {}
        } {}
        : TvMeta meta ( __tv_meta_clone ( vec_at [TvMeta] metas ( vec_at [i] meta_at cur ) ) )
        // (AGORA-1126) a register that may be a view of several blocks
        // (mv_n, for the function) is read through every one: a direct
        // slot a successor kept from a visit before it became one names
        // only one of them, and goes (the join only adds slots)
        ? > ( map_len [String i] . pinfo mv_n ) 0 {
            : ( Vec String ) mvks ( map_keys [String i] . pinfo mv_n )
            : ~ i mvq 0
            ~ < mvq ( vec_len [String] mvks ) {
                ( ll_map_del . meta reg_slot ( string_data ( vec_at [String] mvks mvq ) ) )
                = mvq + mvq 1
            }
        } {}
        // (what a register of this block is first found to be a view of is no news to
        // a block walked before: counted in as it is found)
        : ~ i mv_before ( map_len [String i] . pinfo mv_slot )
        : ( Vec TvOp ) ops ( vec_new [TvOp] )
        : ( Vec i ) hands ( vec_new [i] )
        : ( Vec i ) out_succs ( vec_new [i] )
        : ~ b is_ret F

        // At entry block 0, initialize lent parameters in `ops` and `abs`
        ? == cur 0 {
            : i nps ( vec_len [i] param_slots )
            : ~ i j 0
            ~ < j nps {
                ? ( vec_at [b] param_is_lent j ) {
                    : TvOp lop @ TvOp { OP_LENT ( vec_at [i] param_slots j ) 0 }
                    ( vec_push [TvOp] ops lop )
                    : b _ok ( tv_step_abs abs lop )
                } {}
                // (AGORA-2112) one its summary says it takes: the function's own from here on
                // (`D.Tie`'s arrival of a `sink`), whether or not a line names it. (One that these
                // lines put in a slot is taken up there: an arrival is read parameter by parameter)
                : b changed ( tv_vec_has_i chg_slots ( vec_at [i] param_slots j ) )
                ? && && && ! ( vec_at [b] param_is_lent j ) ! changed ( __tv_param_sunk ctx fkey ( vec_at [i] param_index j ) ) ! ( __tv_stored_in f ( vec_at [String] . f params ( vec_at [i] param_index j ) ) ) {
                    : TvOp nop @ TvOp { OP_NEW ( vec_at [i] param_slots j ) 0 }
                    ( vec_push [TvOp] ops nop )
                    : b _ok ( tv_step_abs abs nop )
                } {}
                // (AGORA-1269) a parameter changed through its handle: no op,
                // its value marked the caller's
                ? ( tv_vec_has_i chg_slots ( vec_at [i] param_slots j ) ) { ( vec_set [i] . abs sg ( vec_at [i] param_slots j ) SG_CHG ) } {}
                = j + j 1
            }
        } {}

        : LlBlock blk ( vec_at [LlBlock] . f blocks cur )
        : i nl ( vec_len [String] . blk lines )
        : ( Vec i ) pend_agg ( vec_zeroed [i] n_alloca )
        // (AGORA-1106) the slot's pending value a load of memory the walk does
        // not track: a view of a value something else owns (a closure's
        // environment), unless the slot comes to own it
        : ( Vec b ) pend_view ( vec_zeroed [b] n_alloca )
        // (AGORA-1969) …is it a call's result that is this function's own on every call?
        : ( Vec b ) pend_own ( vec_zeroed [b] n_alloca )
        // (AGORA-1261) the slot's pending value a call's named temporary
        // (its register's place in `treg_names`, or -1)
        : ( Vec i ) pend_tk ( vec_zeroed [i] n_alloca )
        : ( Vec b ) def_off ( vec_zeroed [b] n_alloca )
        : ~ i pdi 0
        ~ < pdi n_alloca {
            ( vec_set [i] pend_tk pdi -1 )
            ( vec_set [i] pend_agg pdi -1 )
            = pdi + pdi 1
        }
        : ~ b term_hit F
        // (AGORA-1259) the register this block's `ret` hands back, where
        // the function's result is an owning value (`tv_owns`); empty else
        : String ret_reg ( __tv_blk_owned_ret ctx m blk )
        : ~ i k 0
        : ~ LlCall line_call ( ll_parse_call `` )
        ~ & < k nl ! term_hit {
            : String l ( vec_at [String] . blk lines k )
            : s ls ( string_data l )

            // the line's kind (no copy): each step below reads only its own
            // kind, as its matcher would refuse any other
            : i lk ( __tv_line_kind ls )
            // (a call's line read once, for every step below)
            ? == lk 3 { = line_call ( ll_parse_call ls ) } {}
            // 0. `__nurl_argxfen(@flag, %slot, %v)` / `__nurl_argxfer(..)`, a
            // sink's hand-over: with the flag constant true and `%v` the value
            // the slot holds (loaded from it, nothing stored since), it empties
            // the slot - so a raw text's later release of it frees nothing.
            // Observed only; the steps below see the line as before. AGORA-1206.
            // (by the parsed callee, not by text anywhere in the line)
            : ~ b is_axf F
            ? & == lk 3 >= ( nurl_str_find ls `@__nurl_argxfe` ) 0 {
                = is_axf & . line_call has_callee | ( nc_is . line_call callee `@__nurl_argxfen` ) ( nc_is . line_call callee `@__nurl_argxfer` )
            } {}
            ? & == lk 3 ! is_axf { = raw_call_no + raw_call_no 1 } {}
            ? is_axf {
                ? & . line_call has_args == ( vec_len [String] . line_call raw_args ) 3 {
                    : String axf ( ll_last_word ( string_data ( vec_at [String] . line_call raw_args 0 ) ) )
                    : String axs ( ll_last_word ( string_data ( vec_at [String] . line_call raw_args 1 ) ) )
                    : String axv ( ll_last_word ( string_data ( vec_at [String] . line_call raw_args 2 ) ) )
                    : i axi ( ll_map_get slot_idx ( string_data axs ) )
                    // (a lent mark is the next call's only: any hand-over of the
                    // register ends it, whatever slot it names, and only a
                    // recognised false one sets it anew)
                    ( ll_map_del raw_lent ( string_data axv ) )
                    // (a hand-over of a raw text slot's value decides by its flag:
                    // one not a constant empties the slot, or not, unseen)
                    ? & ( ll_map_has raw_slots ( string_data axs ) ) ! ( ll_map_has . m consts ( string_data axf ) ) {
                        ^ ( __tv_res_unsup fname `a raw text hand-over whose flag is not a constant` )
                    } {}
                    // (a true hand-over of a value not read from the slot: the
                    // runtime empties the slot when the two are equal, which the
                    // walk cannot tell - refused)
                    ? & ( ll_map_has raw_slots ( string_data axs ) ) == 1 ( ll_map_get . m consts ( string_data axf ) ) {
                        : String axl0 ? & >= axi 0 < axi ( vec_len [String] raw_ld ) ( string_clone ( vec_at [String] raw_ld axi ) ) ( string_new )
                        ? | == 0 ( string_len axl0 ) == 0 ( nurl_str_eq ( string_data axl0 ) ( string_data axv ) ) {
                            ^ ( __tv_res_unsup fname `a raw text hand-over of a value not read from its slot` )
                        } {}
                    } {}
                    ? & & >= axi 0 < axi ( vec_len [String] raw_ld ) ( ll_map_has . m consts ( string_data axf ) ) {
                        : String axl ( vec_at [String] raw_ld axi )
                        : i axk ( ll_map_get . m consts ( string_data axf ) )
                        ? & & == 0 axk > ( string_len axl ) 0 != 0 ( nurl_str_eq ( string_data axl ) ( string_data axv ) ) {
                            ( ll_map_set raw_lent ( string_data axv ) + raw_call_no 1 )
                        } {}
                        ? & & == 1 axk > ( string_len axl ) 0 != 0 ( nurl_str_eq ( string_data axl ) ( string_data axv ) ) {
                            ? < axi ( vec_len [b] . meta raw_null ) {
                                ( vec_set [b] . meta raw_null axi T )
                                ( vec_set [b] . meta raw_unk axi F )
                            } {}
                            // (a value known null hands nothing on: nothing pending)
                            ? ! ( ll_map_has . meta reg_null ( string_data axv ) ) {
                                ( ll_map_set raw_pend ( string_data axv ) 1 )
                                ( vec_push [String] raw_pend_v ( string_clone axv ) )
                            } {}
                        } {}
                    } {}
                } {}
            } {}
            // 0a. a pointer derived from a raw slot, and a store through one
            // (AGORA-1206). Every instruction that defines a register from the
            // slot's address - `getelementptr`, `bitcast`, `select`, `phi`,
            // `ptrtoint`, a call's result - may yield it; only a `load` reads
            // the slot's value instead.
            ? && && > ( map_len [String i] raw_slots ) 0 != lk 1 ( __tv_defines_reg ls ) {
                : ( Vec String ) aw ( __tv_operands ls )
                : String adef ( ll_first_word ls )
                : ~ i awi 0
                ~ < awi ( vec_len [String] aw ) {
                    : String w0 ( vec_at [String] aw awi )
                    : ~ String w ( string_clone w0 )
                    ? & > ( string_len w ) 1 == 44 ( nurl_str_get ( string_data w ) - ( string_len w ) 1 ) { = w ( string_substr w 0 - ( string_len w ) 1 ) } {}
                    ? & ( ll_map_has raw_slots ( string_data w ) ) != 0 ( nurl_str_cmp ( string_data w ) ( string_data adef ) ) {
                        ( ll_map_set raw_alias ( string_data adef ) ( ll_map_get slot_idx ( string_data w ) ) )
                    } {}
                    ? ( ll_map_has raw_alias ( string_data w ) ) {
                        ( ll_map_set raw_alias ( string_data adef ) ( ll_map_get raw_alias ( string_data w ) ) )
                    } {}
                    = awi + awi 1
                }
            } {}
            // 0a''. a raw slot's address stored to memory or given to a call
            // other than the protocol's own: a later reload or the callee
            // could write the slot unseen - refused
            ? > ( map_len [String i] raw_slots ) 0 {
                // (the protocol's own calls by their parsed callee, not by text
                // anywhere in the line)
                : ~ b ecall F
                ? == lk 3 {
                    : b eproto & . line_call has_callee | | | ( nc_is . line_call callee `@__nurl_rawstr_release` ) ( nc_is . line_call callee `@__nurl_argxfen` ) ( nc_is . line_call callee `@__nurl_argxfer` ) ( string_starts_with . line_call callee `@__dropif` )
                    = ecall ! eproto
                } {}
                : ~ b estore F
                : ~ String esv ( string_new )
                ? == lk 2 {
                    : LlStore est ( ll_parse_store ls )
                    // (nurlc's panic frame, `%__jf`, holds the addresses of
                    // the slots to release on unwinding; the function itself
                    // never reads it back - checked below)
                    ? & == . est status 1 ! ( ll_map_has jf_regs ( string_data . est ptr ) ) { = estore T = esv ( ll_last_word ( string_data . est val ) ) } {}
                    // (the frame's own address, or a pointer into it, stored anywhere:
                    // it could be read back unseen - refused)
                    ? & == . est status 1 ( ll_map_has jf_regs ( string_data ( ll_last_word ( string_data . est val ) ) ) ) {
                        ^ ( __tv_res_unsup fname `a pointer into the panic frame stored to memory` )
                    } {}
                } {}
                // (nurlc's own registration of the frame with the panic
                // journal, and its forget, hand the frame to the runtime,
                // which reads it only while unwinding: not a read here)
                : b jfreg ( __tv_is_jframe_reg ls )
                ? & & ! jfreg | ecall ( __tv_is_load ls ) ( __tv_rhs_names_jf jf_regs ls ) {
                    ^ ( __tv_res_unsup fname `a read of the panic frame that holds raw text slots' addresses` )
                } {}
                ? | estore ecall {
                    : ( Vec String ) ew ( __tv_operands ls )
                    : ~ i ewi 0
                    ~ < ewi ( vec_len [String] ew ) {
                        : ~ String w ( string_clone ( vec_at [String] ew ewi ) )
                        ? & > ( string_len w ) 1 | == 44 ( nurl_str_get ( string_data w ) - ( string_len w ) 1 ) == 41 ( nurl_str_get ( string_data w ) - ( string_len w ) 1 ) { = w ( string_substr w 0 - ( string_len w ) 1 ) } {}
                        : b isslot | ( ll_map_has raw_slots ( string_data w ) ) ( ll_map_has raw_alias ( string_data w ) )
                        ? & isslot | ecall & estore != 0 ( nurl_str_eq ( string_data w ) ( string_data esv ) ) {
                            ^ ( __tv_res_unsup fname `a raw text slot's address stored or handed to a call` )
                        } {}
                        = ewi + ewi 1
                    }
                } {}
            } {}
            ? & == lk 2 > ( map_len [String i] raw_alias ) 0 {
                : LlStore ast ( ll_parse_store ls )
                ? & == . ast status 1 ( ll_map_has raw_alias ( string_data . ast ptr ) ) {
                    // (the ownership model does not see the write: refused)
                    ^ ( __tv_res_unsup fname `a store through a pointer into a raw text slot` )
                } {}
            } {}
            // (a load through a pointer derived from a raw slot: its value's
            // identity is the slot's owner, which only a load of the slot
            // itself carries - refused)
            ? & == lk 1 > ( map_len [String i] raw_alias ) 0 {
                : LlLoad ald ( ll_parse_load ls )
                ? & == . ald status 1 ( ll_map_has raw_alias ( string_data . ald ptr ) ) {
                    ^ ( __tv_res_unsup fname `a load through a pointer into a raw text slot` )
                } {}
            } {}
            // 0a'. a copy of owned raw text taken before the text has its
            // identity (its first store or hand-over): the copy would not
            // carry it, so a hand-over of the copy would go unseen - refused
            // (an `icmp` reads the pointer and yields an `i1`: no copy)
            // (asked only where the function has one: a call that hands back raw text, or raw text
            // handed over to it)
            ? && && && && | raw_made > ( map_len [String i] raw_sink_p ) 0 != lk 1 != lk 3 ( __tv_defines_reg ls ) ! ( __tv_is_icmp ls ) {
                : ( Vec String ) cw ( __tv_operands ls )
                : String cdef ( ll_first_word ls )
                : ~ i cwi 1
                ~ < cwi ( vec_len [String] cw ) {
                    : ~ String w ( string_clone ( vec_at [String] cw cwi ) )
                    ? & > ( string_len w ) 1 == 44 ( nurl_str_get ( string_data w ) - ( string_len w ) 1 ) { = w ( string_substr w 0 - ( string_len w ) 1 ) } {}
                    ? & & ( ll_is_reg ( string_data w ) ) != 0 ( nurl_str_cmp ( string_data w ) ( string_data cdef ) ) ! ( ll_map_has . meta reg_slot ( string_data w ) ) {
                        ? | ( __tv_is_raw_fresh ctx m pinfo raw_fresh_cache ( string_data w ) ) ( ll_map_has raw_sink_p ( string_data w ) ) {
                            ^ ( __tv_res_unsup fname `a copy of owned raw text taken before the text is tracked` )
                        } {}
                    } {}
                    = cwi + cwi 1
                }
            } {}
            // 0b. a register bound to a raw slot or proven-null defined again: a new value
            ? && | > ( map_len [String i] raw_bound ) 0 > ( map_len [String i] . meta reg_null ) 0 ( __tv_defines_reg ls ) {
                : String dr ( ll_first_word ls )
                ? ( ll_map_has raw_bound ( string_data dr ) ) {
                    ( ll_map_del raw_bound ( string_data dr ) )
                    ( ll_map_del . meta reg_slot ( string_data dr ) )
                } {}
                ( ll_map_del . meta reg_null ( string_data dr ) )
            } {}
            // 0c. what a slot whose value moved out still holds (AGORA-1867)
            ? & | == lk 2 == lk 3 > ( map_len [String i] . meta moved_to ) 0 { ( __tv_moved_touched pinfo meta slot_idx ls ) } {}
            // 1. Journal push / forget / panic check (D1)
            : ~ b handled F
            // (AGORA-1209) Tie `nurl_ret_owned_get()` to the immediately
            // preceding raw-pointer call in this block: any other call
            // updates (or clears) `last_raw_call`.
            ? & has_ret_own_get == lk 3 {
                : ~ b is_rog F
                ? >= ( nurl_str_find ls `@nurl_ret_owned_get(` ) 0 {
                    ? & & & . line_call has_callee ( nc_is . line_call callee `@nurl_ret_owned_get` ) > ( string_len . line_call res ) 0 == ( vec_len [String] . line_call raw_args ) 0 {
                        = is_rog T
                        : s gres ( string_data . line_call res )
                        ( ll_map_del ret_own_zero gres )
                        ? > ( string_len last_raw_call ) 0 {
                            : i rni ( vec_len [String] ret_own_names )
                            ( vec_push [String] ret_own_names ( string_clone last_raw_call ) )
                            ( ll_map_set ret_own_get gres rni )
                            ? last_raw_zero { ( ll_map_set ret_own_zero gres 1 ) } {}
                        } {
                            ( ll_map_del ret_own_get gres )
                        }
                        = handled T
                    } {}
                } {}
                // (AGORA-2044) …and the ask of a call through a closure: `i1 true` reads the
                // same answer, and `i1 false` is nurlc's word that no closure which gets here
                // hands over a text of its own. It is taken where each closure of that type
                // says so in its code.
                ? && && > ( string_len last_raw_ind ) 0 >= ( nurl_str_find ls `@__nurl_ret_owned_ask(` ) 0 && ( nc_is . line_call callee `@__nurl_ret_owned_ask` ) > ( string_len . line_call res ) 0 {
                    = is_rog T
                    : s gres ( string_data . line_call res )
                    : b off ( string_contains l `(i1 false)` )
                    ? ! ( __tv_ret_ask_canonical m ) { ^ ( __tv_res_unsup fname `an ask whose a text is, by a helper that is not nurlc's` ) } {}
                    ? && off ! ( __tv_closures_pub0 m pinfo ( string_data last_raw_ind ) ) {
                        ^ ( __tv_res_unsup fname `a text that a closure hands back, and whose it is only nurlc says` )
                    } {}
                    : i rni ( vec_len [String] ret_own_names )
                    ( vec_push [String] ret_own_names ( string_clone last_raw_call ) )
                    ( ll_map_set ret_own_get gres rni )
                    ? off { ( ll_map_set ret_own_zero gres 1 ) } { ( ll_map_del ret_own_zero gres ) }
                    = handled T
                } {}
                ? ! is_rog {
                    ? > ( string_len last_raw_ind ) 0 { = last_raw_ind ( string_new ) } {}
                    : ~ String cres_raw ( string_new )
                    ? & ( ll_call_ret_raw ls cres_raw ) > ( string_len cres_raw ) 0 {
                        : s cr_s ( string_data cres_raw )
                        ? ( ll_map_has . meta ret_own_slot cr_s ) {
                            : i old_hv ( ll_map_get . meta ret_own_slot cr_s )
                            : TvOp rput @ TvOp { OP_PUT old_hv 0 }
                            ? ! ( tv_step_abs abs rput ) {
                                ^ ( __tv_res_unsup fname `a run-time raw-text hand-over still owned where its call runs again` )
                            } {}
                            ( vec_push [TvOp] ops rput )
                            ( ll_map_del . meta ret_own_slot cr_s )
                            ( ll_map_del . meta reg_slot cr_s )
                            ? > ( map_len [String i] . meta shuttle_val ) 0 {
                                : ( Vec String ) sks_r ( map_keys [String i] . meta shuttle_val )
                                : ~ i ski_r 0
                                ~ < ski_r ( vec_len [String] sks_r ) {
                                    : s sk_r ( string_data ( vec_at [String] sks_r ski_r ) )
                                    ? == ( ll_map_get . meta shuttle_val sk_r ) old_hv {
                                        ( ll_map_del . meta shuttle_val sk_r )
                                    } {}
                                    = ski_r + ski_r 1
                                }
                            } {}
                        } {}
                        = last_raw_call cres_raw
                        // (a closure value's code: not a `dyn` method's, read out of its table)
                        ? && . line_call has_callee ( string_starts_with . line_call callee `%` ) {
                            : i cdi ( ll_map_get . pinfo def_idx ( string_data . line_call callee ) )
                            ? && >= cdi 0 ( string_starts_with ( string_trim ( vec_at [String] . pinfo def_rhs cdi ) ) `extractvalue { i8* (` ) { = last_raw_ind ( string_clone . line_call callee ) } {}
                        } {}
                        = last_raw_zero & . line_call has_callee ( __tv_pub0 m ( string_data . line_call callee ) )
                    } {
                        ? > ( string_len last_raw_call ) 0 { = last_raw_call ( string_new ) } {}
                        = last_raw_zero F
                    }
                } {}
            } {}
            // a panicking call into a summarized callee: its panic happens in
            // the callee, after the call hands its sink arguments over (the
            // callee journals what it took, and its own check says so), so
            // the caller's journal is checked after those hand-ons (AGORA-1057)
            : ~ b defer_pp F
            ? & journal == lk 3 {
                ? >= ( nurl_str_find ls `@nurl_journal_push_drop2` ) 0 {
                    : LlPair jp ( ll_jpush2 ls )
                    // A registration of a slot the model does not track: on a panic
                    // the runtime releases memory the model never saw.
                    ? & == . jp status 1 ! ( ll_map_has slot_idx ( string_data . jp a ) ) {
                        ^ ( __tv_res_unsup fname `a journal registration of a slot the model does not track` )
                    } {}
                    ? & == . jp status 1 ( ll_map_has slot_idx ( string_data . jp a ) ) {
                        : i si ( ll_map_get slot_idx ( string_data . jp a ) )
                        : s exp_f ? ( vec_at [b] slot_uncond si ) `null` ( string_data ( vec_at [String] flag_names si ) )
                        : s got_f ( string_data . jp b )
                        ? ( tv_vec_has_i . abs jr si ) {
                            // the second registration is in the graph; it fails as a step
                            ( vec_push [TvOp] ops @ TvOp { OP_JPUSH si si } )
                            ^ ( __tv_res_mis_at fname `slot journaled twice` cur ops blk_ops blk_succs blk_is_ret F prot_s prot_b . ctx want_ref )
                        } {}
                        // (its own flag, or another that is always true where this one is)
                        : b own_f || != 0 ( nurl_str_eq got_f exp_f ) == ( ll_map_get flag_idx got_f ) si
                        ( vec_set [String] . meta jr_flag si ( string_from ? own_f exp_f got_f ) )
                        // Emit jpush (with a wrong flag index if it is not, so D.checkCFG also fails)
                        : i farg ? own_f si + total_slots 1
                        : TvOp jop @ TvOp { OP_JPUSH si farg }
                        ( vec_push [TvOp] ops jop )
                        ? ! ( tv_step_abs abs jop ) {
                            ( __tv_soft_last abs ops lax_mis `slot journaled with wrong flag or twice` )
                        } {}
                        = handled T
                    } {}
                } {}
                ? ! handled {
                    ?? ( ll_jforget ls ) {
                        T jf_sl → {
                            : i si ( ll_map_get slot_idx ( string_data jf_sl ) )
                            ? >= si 0 {
                                ( vec_set [String] . meta jr_flag si ( string_new ) )
                                : TvOp fop @ TvOp { OP_JFORGET si 0 }
                                ( vec_push [TvOp] ops fop )
                                : b _ok ( tv_step_abs abs fop )
                                // Journal-only temporary forgotten: if it owns a group of its own (not aliased to a real slot), clear it
                                ? ( vec_at [b] slot_jonly si ) {
                                    : i g ( tv_ss_grp abs si )
                                    ? >= g 0 {
                                        ? ( tv_has_other_grp abs si g ) {
                                            : TvOp oop @ TvOp { OP_OFF si 0 }
                                            ( vec_push [TvOp] ops oop )
                                            : b _ok2 ( tv_step_abs abs oop )
                                        } {
                                            : TvOp cop @ TvOp { OP_CLR si 0 }
                                            ( vec_push [TvOp] ops cop )
                                            : b _ok2 ( tv_step_abs abs cop )
                                        }
                                    } {}
                                } {}
                            } {}
                            = handled T
                        }
                        F → {}
                    }
                } {}
                ? ! handled {
                    ? && && && . line_call is_call ( __tv_can_panic ctx ( string_data . line_call callee ) ) ! || ( __tv_call_args_nopanic line_call ) ( __tv_clone_not_run ls . meta reg_bool ) || ! ( ll_names_drop ls ) == . ( ll_dropif ls ) status 0 {
                        : String ppe ( __tv_panic_prep abs ops meta def_off n_alloca has_forget slot_uncond flag_names slot_jonly lax_mis )
                        ? > ( string_len ppe ) 0 { ^ ( __tv_res_unsup fname ( string_data ppe ) ) } {}
                        : ~ i psi -1
                        ? & . line_call has_callee ( string_starts_with . line_call callee `@` ) {
                            : String pcn ( string_substr . line_call callee 1 - ( string_len . line_call callee ) 1 )
                            = psi ( ll_map_get . ctx sink_of ( string_data pcn ) )
                        } {}
                        ? | ( __tv_is_destructor ctx m fname line_call ) & >= psi 0 > ( vec_len [i] ( vec_at [( Vec i )] . ctx sink_idxs psi ) ) 0 {
                            = defer_pp T
                        } {
                            ? ( __tv_args_taken ctx m abs . meta reg_slot line_call ( vec_new [String] ) ) { ^ ( __tv_res_unsup fname `an owed value passed to a callee that releases a parameter its summary lends` ) } {}
                            ? ( __tv_lits_loose abs pinfo tmp_roots lit_fresh lit_held cur ) { = loose_new T } {}
                            : TvOp pop @ TvOp { OP_PANICPT 0 0 }
                            ( vec_push [TvOp] ops pop )
                            ? ! ( tv_step_abs abs pop ) {
                                : String pjw ( string_from `panic journal invariant violated at a call that may panic, to ` )
                                ( string_push_str pjw ( string_data . line_call callee ) )
                                ^ ( __tv_res_mis_at fname ( string_data pjw ) cur ops blk_ops blk_succs blk_is_ret F prot_s prot_b . ctx want_ref )
                            } {}
                        }
                    } {}
                } {}
            } {}

            // 2. Flag load (`%r = load i1, %f`); the line parsed once for 2 and 3
            : ?LlLoad pl23o ? == lk 1 @ ?LlLoad { T ( ll_parse_load ls ) } @ ?LlLoad { F }
            ? & ! handled == lk 1 { ?? pl23o { F → {} T pl23 → {
                        ? ( __tv_is_flag_load pl23 ) {
                            : s r ( string_data . pl23 reg )
                            : s fp ( string_data . pl23 ptr )
                            : i fi_s ( ll_map_get flag_idx fp )
                            ? >= fi_s 0 {
                                ( ll_map_set . meta reg_fsrc r fi_s )
                                : i fv ( vec_at [i] . meta flag_v fi_s )
                                ? == fv TV_FLAG_UNSET { ^ ( __tv_res_unsup fname `a drop flag read before anything sets it` ) } {}
                                ? >= fv 0 { ( ll_map_set . meta reg_bool r fv ) } { ( ll_map_del . meta reg_bool r ) }
                            } {
                                : i nfv ( ll_map_get . meta nflag_v fp )
                                ? >= nfv 0 { ( ll_map_set . meta reg_bool r nfv ) } { ( ll_map_del . meta reg_bool r ) }
                            }
                            = handled T
                        } {}
                    } } } {}

            // 3. Value load from tracked or borrowed slot (`%r = load T, %s`)
            ? & ! handled == lk 1 {
                : LlLoad pl ?? pl23o { T x → x F → ( ll_parse_load ls ) }
                ? == . pl status 1 {
                    : s r ( string_data . pl reg )
                    : s ptr ( string_data . pl ptr )
                    : i si ( ll_map_get slot_idx ptr )
                    ? >= si 0 {
                        // (AGORA-1212) A load from a raw slot known null on
                        // every incoming path (initialised to null, or right
                        // after its own `__nurl_rawstr_release`, where `sk` is
                        // `SS_EMPTY` or `SS_REL`): reads `null`, not a released
                        // value. Give `r` a proven-null identity (`reg_null`)
                        // with no `OP_READ` / `OP_COPY`. A slot emptied by a
                        // constant-true hand-over while its owner is still live
                        // (`sk != SS_EMPTY && sk != SS_REL`) stays refused.
                        : b is_raw_sl ( ll_map_has raw_slots ptr )
                        : b ld_nul & is_raw_sl & < si ( vec_len [b] . meta raw_null ) ( vec_at [b] . meta raw_null si )
                        : i ld_sk ( vec_at [i] . abs sk si )
                        ? & ld_nul & != ld_sk SS_EMPTY != ld_sk SS_REL {
                            ^ ( __tv_res_unsup fname `a raw text slot read again after a hand-over emptied it` )
                        } {}
                        ? & ld_nul | == ld_sk SS_EMPTY == ld_sk SS_REL {
                            ( vec_set [b] . meta fresh_put si F )
                            ~ <= ( vec_len [String] raw_ld ) si { ( vec_push [String] raw_ld ( string_new ) ) }
                            ( vec_set [String] raw_ld si ( string_from r ) )
                            ( ll_map_del . meta reg_slot r )
                            ( ll_map_set . meta reg_null r 1 )
                            = handled T
                        } { ? & == ld_sk SS_CLEARED == -2 ( __tv_moved_slot_of meta si ) {
                                ^ ( __tv_res_unsup fname `a slot read after its value moved out and its memory was written to` )
                            } {}
                            ? & == ld_sk SS_CLEARED ( __tv_reload abs ops meta vslot_map total_slots si r ) {
                                = handled T
                            } { ? & == ld_sk SS_REL ( __tv_only_compared pinfo ls ) {
                                    // (AGORA-1637) what the slot held was released, and
                                    // only its address is asked for
                                    ( ll_map_del . meta reg_slot r )
                                    = handled T
                                } {
                                    // D0c: read-after-release check (for non-jonly, non-uncond slots)
                                    ? ! ( vec_at [b] slot_jonly si ) {
                                        : TvOp rop @ TvOp { OP_READ si 0 }
                                        ? ! ( tv_step_abs abs rop ) {
                                            // A callee kept the value (`keeps=`): it may still be
                                            // there, held by the keeper; the model cannot tell.
                                            ? ( __tv_is_kept meta si ) {
                                                ^ ( __tv_res_unsup fname `a slot read after a callee kept its value` )
                                            } {}
                                            ? == ( vec_at [i] . abs sk si ) SS_REL {
                                                // the read is in the graph: the run that fails on it is the kernel's
                                                ( vec_push [TvOp] ops rop )
                                                ^ ( __tv_res_mis_at fname `slot read after its value was released` cur ops blk_ops blk_succs blk_is_ret F prot_s prot_b . ctx want_ref )
                                            } {}
                                            // a slot cleared with its block still live (handed nowhere) reads
                                            // that block: the fault is the leak, seen at the return
                                            ? == 0 ( string_len lax_mis ) { = lax_mis ( string_from `slot read while not readable` ) } {}
                                        } {}
                                        ( vec_push [TvOp] ops rop )
                                    } {}
                                    ( vec_set [b] . meta fresh_put si F )
                                    ? is_raw_sl {
                                        ~ <= ( vec_len [String] raw_ld ) si { ( vec_push [String] raw_ld ( string_new ) ) }
                                        ( vec_set [String] raw_ld si ( string_from r ) )
                                        ( ll_map_del . meta reg_null r )
                                    } {}
                                    // Allocate virtual slot for `r` and copy `si` into `vr`
                                    : i vr ( __tv_get_vslot vslot_map total_slots r abs )
                                    // (kept only for a slot of untracked source: the one case read)
                                    ? | ( vec_at [b] . meta slot_unk si ) ( vec_at [b] . meta slot_mearly si ) {
                                        : String vrk ( string_new )
                                        ( string_push_int vrk vr )
                                        ( ll_map_set vload_src ( string_data vrk ) si )
                                    } {}
                                    : TvOp cop @ TvOp { OP_COPY vr si }
                                    ( vec_push [TvOp] ops cop )
                                    ? ! ( tv_step_abs abs cop ) {
                                        ^ ( __tv_res_unsup fname `load copy failed` )
                                    } {}
                                    ( ll_map_set . meta reg_slot r vr )
                                    // (AGORA-1969) a slot whose flag was put down over a
                                    // view: what is read is one of that value too
                                    ? > ( map_len [String i] . meta bor_val ) 0 {
                                        : ( Vec i ) vcs ( __tv_bor_cands meta ptr )
                                        ? > ( vec_len [i] vcs ) 0 {
                                            : i mvb ( map_len [String i] . pinfo mv_slot )
                                            : b first ! ( ll_map_has . pinfo mv_n r )
                                            ( __tv_mv_add pinfo r vr )
                                            : ~ i vq 0
                                            ~ < vq ( vec_len [i] vcs ) { ( __tv_mv_add pinfo r ( vec_at [i] vcs vq ) ) = vq + vq 1 }
                                            ? first { = mv_before + mv_before - ( map_len [String i] . pinfo mv_slot ) mvb } {}
                                        } {}
                                    } {}
                                    // (AGORA-1259) the move-load of the value an owning
                                    // `ret` hands back: its virtual slot is A2's result
                                    // variable (`res`), and a slot with no drop flag gives
                                    // the value up here, as the term's `copy res v; off v`
                                    // (a flagged one's deferred clear below does)
                                    ? & > ( string_len ret_reg ) 0 != 0 ( nurl_str_eq r ( string_data ret_reg ) ) {
                                        ( vec_push [i] res_ld vr )
                                        ? == 0 ( vec_len [i] res_slot ) { ( vec_push [i] res_slot vr ) } {
                                            ? != ( vec_at [i] res_slot 0 ) vr { ( vec_set [i] res_slot 0 -2 ) } {}
                                        }
                                        ? & g_tv_flagless ( ll_map_has fl_slots ptr ) {
                                            : TvOp roop @ TvOp { OP_OFF si 0 }
                                            ( vec_push [TvOp] ops roop )
                                            : b _ro ( tv_step_abs abs roop )
                                        } {}
                                    } {}
                                    // Complete deferred `store i1 0, %flag` that preceded this move-load
                                    ? ( vec_at [b] def_off si ) {
                                        ( vec_set [b] def_off si F )
                                        : TvOp doop @ TvOp { OP_OFF si 0 }
                                        ( vec_push [TvOp] ops doop )
                                        ? ! ( tv_step_abs abs doop ) {
                                            ( __tv_soft_off abs ops lax_mis lax_val )
                                        } {}
                                        // (what the slot's memory still holds is
                                        // this register's value now: __tv_reload)
                                        ? >= ( tv_ss_grp abs vr ) 0 { ( __tv_moved_to meta si vr ) } {}
                                    } {}
                                    = handled T
                                } } }
                    } {
                        // (AGORA-1943) a field of a tracked slot's value, read in place,
                        // is a view of that value: named by a register of its own, so
                        // that a use past the value's release is seen, whatever the
                        // slot holds then. (A number is no view, nor is a raw pointer
                        // the body makes a word of or stores: it is handed on by means
                        // the walk does not read.)
                        : ~ i fsi ( __tv_field_slot pinfo slot_idx ptr 0 )
                        // (AGORA-1962: a field of a borrowed slot's value: a view of what
                        // that value is one of)
                        : ~ String fbs ? >= fsi 0 ( string_new ) ( __tv_field_base pinfo ptr )
                        // (AGORA-1970: an element of a borrowed parameter's, read out of the
                        // memory it holds, is one too)
                        ? & & < fsi 0 == 0 ( string_len fbs ) ( tv_owns ctx m ( string_data . pl ty ) ) {
                            : String pb ( __tv_part_base pinfo ptr )
                            : i pbv ? ( ll_map_has borrowed ( string_data pb ) ) ( ll_map_get . meta bor_val ( string_data pb ) ) -1
                            ? & >= pbv 0 | == ( vec_at [i] . abs sk pbv ) SS_LENT ( tv_chg abs pbv ) { = fbs pb } {}
                        } {}
                        ? & > ( string_len fbs ) 0 ( ll_map_has borrowed ( string_data fbs ) ) {
                            : i fbv ( ll_map_get . meta bor_val ( string_data fbs ) )
                            // (a parameter's, lent or changed through its handle, is the
                            // caller's as long as the function runs)
                            : b par & >= fbv 0 | == ( vec_at [i] . abs sk fbv ) SS_LENT ( tv_chg abs fbv )
                            // (told anew each time the line is walked: with another
                            // path joined it may be of several)
                            ? par { ( ll_map_set lent_rd r + fbv 1 ) } { ( ll_map_del lent_rd r ) }
                            ? & & ! par != fbv -1 ! ( __tv_field_plain . pl ty r . pinfo all_lines ) {
                                : i mvb ( map_len [String i] . pinfo mv_slot )
                                : b first ! ( ll_map_has . pinfo mv_n r )
                                ? >= fbv 0 { ( __tv_mv_add pinfo r fbv ) } {
                                    : ( Vec i ) bcs ( __tv_bor_cands meta ( string_data fbs ) )
                                    : ~ i bq 0
                                    ~ < bq ( vec_len [i] bcs ) { ( __tv_mv_add pinfo r ( vec_at [i] bcs bq ) ) = bq + bq 1 }
                                }
                                ? first { = mv_before + mv_before - ( map_len [String i] . pinfo mv_slot ) mvb } {}
                                ( ll_map_del . meta reg_slot r )
                                = handled T
                            } {}
                        } {}
                        ? >= fsi 0 { ? ( __tv_field_plain . pl ty r . pinfo all_lines ) { = fsi -1 } {} } {}
                        ? & >= fsi 0 ! ( vec_at [b] slot_jonly fsi ) {
                            : TvOp frop @ TvOp { OP_READ fsi 0 }
                            ? ! ( tv_step_abs abs frop ) { ^ ( __tv_res_unsup fname `a field read of a value that may have been released or moved out` ) } {}
                            ( vec_push [TvOp] ops frop )
                            : i fvr ( __tv_get_vslot vslot_map total_slots r abs )
                            : TvOp fcop @ TvOp { OP_COPY fvr fsi }
                            ? ! ( tv_step_abs abs fcop ) { ^ ( __tv_res_unsup fname `load copy failed` ) } {}
                            ( vec_push [TvOp] ops fcop )
                            : i mvb ( map_len [String i] . pinfo mv_slot )
                            : b first ! ( ll_map_has . pinfo mv_n r )
                            ( __tv_mv_add pinfo r fvr )
                            // (AGORA-1969: and of what a slot with its flag down is a view of)
                            ? > ( map_len [String i] . meta bor_val ) 0 {
                                : ( Vec i ) vcs ( __tv_bor_cands meta ( string_data ( vec_at [String] slot_names fsi ) ) )
                                : ~ i vq 0
                                ~ < vq ( vec_len [i] vcs ) { ( __tv_mv_add pinfo r ( vec_at [i] vcs vq ) ) = vq + vq 1 }
                            } {}
                            ? first { = mv_before + mv_before - ( map_len [String i] . pinfo mv_slot ) mvb } {}
                            ( ll_map_set fld_vw r fvr )
                            = handled T
                        } {}
                        ? ( ll_map_has borrowed ptr ) {
                            : i bv ( ll_map_get . meta bor_val ptr )
                            // (AGORA-1126) views of different blocks on different
                            // paths: the value read is a view of each (mv_n)
                            ? == bv -2 {
                                ( ll_map_del . meta reg_slot r )
                                : ( Vec i ) bcs ( __tv_bor_cands meta ptr )
                                : ~ i bq 0
                                ~ < bq ( vec_len [i] bcs ) { ( __tv_mv_add pinfo r ( vec_at [i] bcs bq ) ) = bq + bq 1 }
                            } {}
                            ? >= bv 0 {
                                ( ll_map_set . meta reg_slot r bv )
                                // (one already a view of several on another
                                // visit: this slot is one more it may be of)
                                ? ( ll_map_has . pinfo mv_n r ) { ( __tv_mv_add pinfo r bv ) } {}
                            } {}
                            = handled T
                        } {
                            // (AGORA-1209) load from a non-escaping local shuttle
                            // `alloca i8*`: every load aliases the same hand-over
                            // owner (never a fresh value)
                            ? & | ( nc_is . pl ty `i8*` ) ( nc_is . pl ty `ptr` ) ( ll_map_has . meta shuttle_val ptr ) {
                                : i sh_vs ( ll_map_get . meta shuttle_val ptr )
                                ? == sh_vs TV_SH_NULL { ( ll_map_set . meta reg_null r 1 ) } { ( ll_map_set . meta reg_slot r sh_vs ) }
                                = handled T
                            } {}
                        }
                    }
                } {}
            } {}

            // 4. Constant `__nurl_clear_if(@key, %flag)`
            ? && && ! handled == lk 3 >= ( nurl_str_find ls `@__nurl_clear_if` ) 0 {
                : LlPair mcif ( ll_clearif ls )
                ? & == . mcif status 1 ( ll_map_has . m consts ( string_data . mcif a ) ) {
                    : i kv ( ll_map_get . m consts ( string_data . mcif a ) )
                    : i si ( ll_map_get flag_idx ( string_data . mcif b ) )
                    ? & == kv 1 >= si 0 {
                        // Treat identically to `store i1 0, %flag`
                        : s sl_name ( string_data ( vec_at [String] slot_names si ) )
                        : b is_own | == ( vec_at [i] . abs sk si ) SS_LIVE | == ( vec_at [i] . abs sk si ) SS_MAYBE_F == ( vec_at [i] . abs sk si ) SS_MAYBE_T
                        ? & is_own ! ( vec_at [b] . meta fresh_put si ) {
                            : String pk ( tv_pair_key fkey sl_name )
                            ? ( ll_map_has . ctx prot_of ( string_data pk ) ) {
                                ( __tv_soft_prot lax_mis `never-moved binding flag cleared while owning` prot_s prot_b si ( vec_new [i] ) )
                            } {}
                            : i ai ( ll_map_get . ctx arm_of ( string_data pk ) )
                            ? >= ai 0 {
                                : TvArmOnly ao ( vec_at [TvArmOnly] . ctx arm_list ai )
                                ? & == n_arms . ao total_ifs & >= . ao if_idx 1 <= . ao if_idx n_arms {
                                    : i aidx + * - . ao if_idx 1 2 ? . ao is_then 0 1
                                    ? ! ( tv_vec_has_i ( vec_at [( Vec i )] arms aidx ) cur ) {
                                        ( __tv_soft_prot lax_mis `one-arm binding flag cleared outside its arm` prot_s prot_b si ( vec_clone [i] ( vec_at [( Vec i )] arms aidx ) ) )
                                    } {}
                                } {}
                            } {}
                        } {}
                        ? ( vec_at [b] . meta fresh_put si ) {
                            ( vec_set [b] . meta fresh_put si F )
                            ( vec_set [i] . meta pend_src si -2 )
                            ( vec_set [i] pend_agg si -1 )
                            : TvOp pop @ TvOp { OP_PUT si 0 }
                            ( vec_push [TvOp] ops pop )
                            : b _ok ( tv_step_abs abs pop )
                        } {
                            : i g_cif ( tv_ss_grp abs si )
                            ? & & >= g_cif 0 ! ( tv_has_other_grp abs si g_cif ) ! ( vec_at [b] def_off si ) {
                                ( vec_set [b] def_off si T )
                            } {
                                : TvOp oop @ TvOp { OP_OFF si 0 }
                                ( vec_push [TvOp] ops oop )
                                ? ! ( tv_step_abs abs oop ) {
                                    ? | | ( vec_at [b] . meta slot_unk si ) ( vec_at [b] . meta slot_mearly si ) has_forget {
                                        ^ ( __tv_res_unsup fname `flag cleared with value handed nowhere (untracked source / possible clone / mem_forget)` )
                                    } {}
                                    ( __tv_soft_off abs ops lax_mis lax_val )
                                } {}
                            }
                        }
                        ( vec_set [i] . meta flag_v si 0 )
                    } {}
                    = handled T
                } {}
            } {}

            // An `and` of flags is known where both are, or one is false.
            ? & ! handled == lk 0 {
                : i ap ( nurl_str_find ls ` = and i1 ` )
                ? > ap 0 {
                    : ( Vec String ) ao ( ll_split_top ( slice_of_str ls ) + ap 10 ( nurl_str_len ls ) )
                    : String ar ( ll_first_word ls )
                    ? == ( vec_len [String] ao ) 2 {
                        : i aa ( __tv_bool_of meta ( string_data ( string_trim ( vec_at [String] ao 0 ) ) ) )
                        : i ab ( __tv_bool_of meta ( string_data ( string_trim ( vec_at [String] ao 1 ) ) ) )
                        ? || == aa 0 == ab 0 { ( ll_map_set . meta reg_bool ( string_data ar ) 0 ) } {
                            ? && == aa 1 == ab 1 { ( ll_map_set . meta reg_bool ( string_data ar ) 1 ) } { ( ll_map_del . meta reg_bool ( string_data ar ) ) }
                        }
                    } {}
                } {}
            } {}

            // (AGORA-1868) nurlc's `__nurl_zero_if` with a condition that is true,
            // of a pointer parameter: the caller's place holds nothing from here,
            // and what was loaded from it is this function's, to hand on or
            // release. A register that holds that value, through a local's slot
            // the walk follows (a second name: `: ?H z a ( eat z )`), owns it: the
            // one that does. Two of them, or one and a slot whose flag is up, are
            // two owners of one value.
            ? & ! handled == lk 3 {
                : LlPair zif ( ll_zeroif ls )
                ? && && == . zif status 1 ( ll_map_has . pinfo params ( string_data . zif b ) ) == ( __tv_bool_of meta ( string_data . zif a ) ) 1 {
                    : ( Vec String ) zrs ( __tv_out_of_place . blk lines k ( string_data . zif b ) )
                    : s zpl ( string_data . zif b )
                    : b one && && == ( vec_len [String] zrs ) 1 ( __tv_place_plain f zpl ) ! ( __tv_place_flagged . blk lines zpl slot_names flag_names )
                    : ~ i zk 0
                    ~ && one < zk ( vec_len [String] zrs ) {
                        : i zv ( ll_map_get . meta reg_slot ( string_data ( vec_at [String] zrs zk ) ) )
                        ? && && >= zv n_fixed == ( vec_at [i] . abs sk zv ) SS_EMPTY && ! ( tv_chg abs zv ) ( __tv_zeroif_canonical m ls ( string_data ( __tv_load_ty . blk lines k ( string_data . zif b ) ) ) ) {
                            : TvOp zop @ TvOp { OP_NEW zv 0 }
                            ( vec_push [TvOp] ops zop )
                            : b _z ( tv_step_abs abs zop )
                        } {}
                        = zk + zk 1
                    }
                } {}
            } {}

            // 5. Keyed & unkeyed `__nurl_cloneif`
            ? && && ! handled == lk 3 >= ( nurl_str_find ls `@__nurl_cloneif` ) 0 {
                : LlClone mc1 ( ll_cloneif ls T )
                ? == . mc1 status 1 {
                    : s res ( string_data . mc1 res )
                    : i kv ( ll_map_get . m consts ( string_data . mc1 key ) )
                    : s cs ( string_data . mc1 cond )
                    : ~ i fl -1
                    ? | != 0 ( nurl_str_eq cs `true` ) != 0 ( nurl_str_eq cs `1` ) { = fl 1 } {
                        ? | != 0 ( nurl_str_eq cs `false` ) != 0 ( nurl_str_eq cs `0` ) { = fl 0 } {
                            = fl ( ll_map_get . meta reg_bool cs )
                        }
                    }
                    ( ll_map_del . meta reg_slot res )
                    ( ll_map_del . meta reg_maybe res )
                    ? | == kv 0 == fl 0 {
                        : i src_s ( ll_map_get . meta reg_slot ( string_data . mc1 src ) )
                        ? >= src_s 0 { ( ll_map_set . meta reg_slot res src_s ) } {
                            ? ( ll_is_reg ( string_data . mc1 src ) ) {
                                ( ll_map_set tmp_alias res ( vec_len [String] tmp_src ) )
                                ( vec_push [String] tmp_src ( string_clone . mc1 src ) )
                            } {}
                        }
                        ( __tv_mv_alias pinfo res ( string_data . mc1 src ) )
                        ? ( ll_map_has . meta reg_maybe ( string_data . mc1 src ) ) { ( ll_map_set . meta reg_maybe res 1 ) } {}
                    } {
                        // a clone that may run reads its source: it must still be there
                        ? & ! ( __tv_use_read abs ops meta pinfo ( string_data . mc1 src ) ) == 0 ( string_len lax_mis ) {
                            ^ ( __tv_res_unsup fname `a value cloned after it may have been released or handed on` )
                        } {}
                        ? & == kv 1 == fl 1 {
                            : i vr ( __tv_get_vslot vslot_map total_slots res abs )
                            : TvOp nop @ TvOp { OP_NEW vr 0 }
                            ( vec_push [TvOp] ops nop )
                            ? ! ( tv_step_abs abs nop ) { ^ ( __tv_res_unsup fname `clone slot overwrite` ) } {}
                            ( ll_map_set . meta reg_slot res vr )
                        } {
                            ( ll_map_set . meta reg_maybe res 1 )
                        }
                    }
                    = handled T
                } {}
            } {}
            ? && && ! handled == lk 3 >= ( nurl_str_find ls `@__nurl_cloneif` ) 0 {
                : LlClone mc0 ( ll_cloneif ls F )
                ? == . mc0 status 1 {
                    : s res ( string_data . mc0 res )
                    : s cs ( string_data . mc0 cond )
                    : ~ i fl -1
                    ? | != 0 ( nurl_str_eq cs `true` ) != 0 ( nurl_str_eq cs `1` ) { = fl 1 } {
                        ? | != 0 ( nurl_str_eq cs `false` ) != 0 ( nurl_str_eq cs `0` ) { = fl 0 } {
                            = fl ( ll_map_get . meta reg_bool cs )
                        }
                    }
                    ( ll_map_del . meta reg_slot res )
                    ( ll_map_del . meta reg_maybe res )
                    // a clone that may run (condition true or not known) reads its source
                    ? & & != fl 0 ! ( __tv_use_read abs ops meta pinfo ( string_data . mc0 src ) ) == 0 ( string_len lax_mis ) {
                        ^ ( __tv_res_unsup fname `a value cloned after it may have been released or handed on` )
                    } {}
                    ? == fl 1 {
                        : i vr ( __tv_get_vslot vslot_map total_slots res abs )
                        : TvOp nop @ TvOp { OP_NEW vr 0 }
                        ( vec_push [TvOp] ops nop )
                        ? ! ( tv_step_abs abs nop ) { ^ ( __tv_res_unsup fname `clone slot overwrite` ) } {}
                        ( ll_map_set . meta reg_slot res vr )
                    } {
                        : i src_s ( ll_map_get . meta reg_slot ( string_data . mc0 src ) )
                        ? >= src_s 0 { ( ll_map_set . meta reg_slot res src_s ) } {
                            ? & == fl 0 ( ll_is_reg ( string_data . mc0 src ) ) {
                                ( ll_map_set tmp_alias res ( vec_len [String] tmp_src ) )
                                ( vec_push [String] tmp_src ( string_clone . mc0 src ) )
                            } {}
                        }
                        ( __tv_mv_alias pinfo res ( string_data . mc0 src ) )
                        ? | < fl 0 & == fl 0 ( ll_map_has . meta reg_maybe ( string_data . mc0 src ) ) {
                            ( ll_map_set . meta reg_maybe res 1 )
                        } {}
                    }
                    = handled T
                } {}
            } {}

            // 6. Flag store (`store i1 true|false|%f, %flag`)
            ? & ! handled == lk 2 {
                : LlFlagStore fs ( ll_store_flag ls )
                ? > . fs kind 0 {
                    : s fp ( string_data . fs ptr )
                    : i si ( ll_map_get flag_idx fp )
                    ? == . fs kind 1 {
                        // Constant bool store
                        ? >= si 0 {
                            : s sl_name ( string_data ( vec_at [String] slot_names si ) )
                            ? . fs val_bool {
                                // `store i1 true, %flag`
                                ? ( vec_at [b] def_off si ) {
                                    ( vec_set [b] def_off si F )
                                    : TvOp oop_s @ TvOp { OP_OFF si 0 }
                                    ( vec_push [TvOp] ops oop_s )
                                    ? ! ( tv_step_abs abs oop_s ) {
                                        ( __tv_soft_off abs ops lax_mis lax_val )
                                    } {}
                                } {}
                                ( vec_set [i] . meta flag_v si 1 )
                                : i pag ( vec_at [i] pend_agg si )
                                ( vec_set [i] pend_agg si -1 )
                                ? & >= pag 0 ! ( vec_at [b] slot_jonly si ) {
                                    // Aggregate stored into tracked owning slot `si`: sink members into `si`
                                    : ( Vec i ) pmems ( vec_at [( Vec i )] . meta agg_lists pag )
                                    : i npm ( vec_len [i] pmems )
                                    : ~ i pmi 0
                                    ~ < pmi npm {
                                        : TvOp psop @ TvOp { OP_SINK ( vec_at [i] pmems pmi ) 0 }
                                        ( vec_push [TvOp] ops psop )
                                        ? ! ( tv_step_abs abs psop ) {
                                            ^ ( __tv_res_mis_at fname `aggregate member stored into slot after release or twice` cur ops blk_ops blk_succs blk_is_ret F prot_s prot_b . ctx want_ref )
                                        } {}
                                        = pmi + pmi 1
                                    }
                                } {}
                                // (AGORA-1106) an aggregate of owners that a
                                // journal-only slot registers for a panic (`%j…`, the
                                // drain releasing it whole): its members are handed on
                                // into one value of the walk, V (a virtual slot of its
                                // own), which every aggregate naming them now names;
                                // the slot is a second name of V. One journal entry
                                // then covers what the drain releases, and whatever
                                // the aggregate goes into after takes V over.
                                ? & >= pag 0 ( vec_at [b] slot_jonly si ) {
                                    : ( Vec i ) jm ( __tv_clone_i_vec ( vec_at [( Vec i )] . meta agg_lists pag ) )
                                    : i njm ( vec_len [i] jm )
                                    // (the merge only stands for whole containment: the
                                    // registered aggregate names each member once, and
                                    // every aggregate naming one of them names them all,
                                    // each once; an aggregate holding a member twice, or
                                    // only some of them, would hand on what V does not
                                    // stand for: refused, review of github#2533)
                                    : ~ b whole T
                                    : ~ i wi 0
                                    ~ < wi njm {
                                        : ~ i wj + wi 1
                                        ~ < wj njm { ? == ( vec_at [i] jm wi ) ( vec_at [i] jm wj ) { = whole F } {} = wj + wj 1 }
                                        = wi + wi 1
                                    }
                                    : i nal0 ( vec_len [( Vec i )] . meta agg_lists )
                                    : ~ i wl 0
                                    ~ & whole < wl nal0 {
                                        : ( Vec i ) wol ( vec_at [( Vec i )] . meta agg_lists wl )
                                        : ~ i wc 0
                                        : ~ i wk 0
                                        ~ < wk ( vec_len [i] wol ) { ? ( tv_vec_has_i jm ( vec_at [i] wol wk ) ) { = wc + wc 1 } {} = wk + wk 1 }
                                        ? & > wc 0 != wc njm { = whole F } {}
                                        = wl + wl 1
                                    }
                                    ? & > njm 0 ! whole {
                                        ^ ( __tv_res_unsup fname `an aggregate registered for a panic that another aggregate holds in part or twice` )
                                    } {}
                                    ? > njm 0 {
                                        : ~ i jmi 0
                                        ~ < jmi njm {
                                            : TvOp jsop @ TvOp { OP_SINK ( vec_at [i] jm jmi ) 0 }
                                            ( vec_push [TvOp] ops jsop )
                                            ? ! ( tv_step_abs abs jsop ) {
                                                ^ ( __tv_res_mis_at fname `aggregate member registered for a panic after release or twice` cur ops blk_ops blk_succs blk_is_ret F prot_s prot_b . ctx want_ref )
                                            } {}
                                            = jmi + jmi 1
                                        }
                                        : String vk ( string_from `%jagg.` )
                                        ( string_push_str vk sl_name )
                                        : i cv ( __tv_get_vslot vslot_map total_slots ( string_data vk ) abs )
                                        : TvOp cnop @ TvOp { OP_NEW cv 0 }
                                        ( vec_push [TvOp] ops cnop )
                                        ? ! ( tv_step_abs abs cnop ) {
                                            ^ ( __tv_res_unsup fname `an aggregate registered for a panic while its value is still owned` )
                                        } {}
                                        : i nal ( vec_len [( Vec i )] . meta agg_lists )
                                        : ~ i ali 0
                                        ~ < ali nal {
                                            : ( Vec i ) ol ( vec_at [( Vec i )] . meta agg_lists ali )
                                            : i nol ( vec_len [i] ol )
                                            : ( Vec i ) nl ( vec_new [i] )
                                            : ~ b put_cv F
                                            : ~ b touched F
                                            : ~ i oj 0
                                            ~ < oj nol {
                                                : i x ( vec_at [i] ol oj )
                                                ? ( tv_vec_has_i jm x ) {
                                                    = touched T
                                                    ? ! put_cv { ( vec_push [i] nl cv ) = put_cv T } {}
                                                } { ( vec_push [i] nl x ) }
                                                = oj + oj 1
                                            }
                                            ? touched { ( vec_set [( Vec i )] . meta agg_lists ali nl ) } {}
                                            = ali + ali 1
                                        }
                                        // what V now stands for includes the fresh values
                                        // the registered aggregate carries: it carries that
                                        // many less, and so does each aggregate built from it
                                        // (its count includes them). Another aggregate V
                                        // replaced members in keeps its count: the count does
                                        // not say which fresh values it holds, and they need
                                        // not be the registered ones (R = {b, x} registered,
                                        // A = {b, y}: y is in no journal entry, and A still
                                        // carrying 1 refuses it at a panicking call, review
                                        // of github#2533)
                                        : ~ i reg_n 0
                                        : ( Vec String ) gks ( map_keys [String i] . meta agg_of )
                                        : i ngk ( vec_len [String] gks )
                                        : ~ i gk 0
                                        ~ < gk ngk {
                                            : s gr ( string_data ( vec_at [String] gks gk ) )
                                            ? == ( ll_map_get . meta agg_of gr ) pag { = reg_n ( ll_map_get . meta agg_tmpn gr ) } {}
                                            = gk + gk 1
                                        }
                                        ? < reg_n 0 { = reg_n 0 } {}
                                        = gk 0
                                        ~ < gk ngk {
                                            : s gr ( string_data ( vec_at [String] gks gk ) )
                                            ? | == ( ll_map_get . meta agg_of gr ) pag ( __tv_anc_of anc_ix anc_l . meta agg_of gr pag ) {
                                                : i gn ( ll_map_get . meta agg_tmpn gr )
                                                : i left ? >= gn 0 - gn reg_n 0
                                                ? < left 0 {
                                                    // (more taken out than it carried: the counts
                                                    // do not add up, so no registration covers it)
                                                    ( ll_map_set . meta agg_tmpn gr 1000000 )
                                                } { ( ll_map_set . meta agg_tmpn gr left ) }
                                            } {}
                                            = gk + gk 1
                                        }
                                        ( vec_set [i] . meta pend_src si cv )
                                    } {}
                                } {}
                                : i psrc ( vec_at [i] . meta pend_src si )
                                : b view_pair & & & ! takes_env | == psrc -1 == psrc -3 ( vec_at [b] pend_view si ) ( __tv_flag_true_then_off blk k ( string_data ( vec_at [String] slot_names si ) ) ( string_data ( vec_at [String] flag_names si ) ) )
                                ( vec_set [b] pend_view si F )
                                ? view_pair {
                                    // (AGORA-1106) a value loaded from memory the walk
                                    // does not track, its flag set true and false again
                                    // with only its journal registration between: the
                                    // slot never owns it (a closure's environment does,
                                    // and the closure lends it on). A view of it
                                    // (`.lent`): the slot may read it and hand it to a
                                    // callee that borrows, never release it or hand it
                                    // to a sink.
                                    : TvOp lvop @ TvOp { OP_LENT si 0 }
                                    ( vec_push [TvOp] ops lvop )
                                    ? ! ( tv_step_abs abs lvop ) {
                                        ( __tv_soft_last abs ops lax_mis `slot overwritten while it owns a value` )
                                    } {}
                                } {
                                    ? | == psrc -1 == psrc -3 {
                                        : i tk ( vec_at [i] pend_tk si )
                                        ? >= tk 0 {
                                            : String tr ( string_clone ( vec_at [String] treg_names tk ) )
                                            // (AGORA-1261) a call's named temporary: made on
                                            // its register, moved into slot `si`
                                            : i tvs ( __tv_get_vslot vslot_map total_slots ( string_data tr ) abs )
                                            : TvOp tnop @ TvOp { OP_NEW tvs 0 }
                                            ( vec_push [TvOp] ops tnop )
                                            ? ! ( tv_step_abs abs tnop ) { ( __tv_soft_last abs ops lax_mis `slot overwritten while it owns a value` ) } {}
                                            : TvOp tcop @ TvOp { OP_COPY si tvs }
                                            ( vec_push [TvOp] ops tcop )
                                            ? ! ( tv_step_abs abs tcop ) { ( __tv_soft_last abs ops lax_mis `slot overwritten while it owns a value` ) } {}
                                            ? ( vec_at [b] slot_jonly si ) {
                                                // (AGORA-1573) a journal-only slot
                                                // registers the temporary for a panic in
                                                // the call that reads it and owns
                                                // nothing: a second name of the value,
                                                // which stays its register's. Released
                                                // by value once the slot is forgotten,
                                                // it is owed until then.
                                                ( ll_map_set . meta reg_slot ( string_data tr ) tvs )
                                                ( __tv_tmp_names meta tmp_alias tmp_src ( string_data ( __tv_tmp_root tmp_alias tmp_src ( string_data tr ) ) ) tvs )
                                            } {
                                                : TvOp toop @ TvOp { OP_OFF tvs 0 }
                                                ( vec_push [TvOp] ops toop )
                                                : b _to ( tv_step_abs abs toop )
                                                ( __tv_moved_to meta tvs si )
                                                ? ( __tv_used_again pinfo reg_uses ( string_data tr ) ) { ( ll_map_set . meta reg_slot ( string_data tr ) tvs ) } {}
                                            }
                                        } {
                                            // Fresh value stored into slot `si` now owned
                                            ? == psrc -3 { = part_owned T } {}
                                            // (…not one the caller's place still holds)
                                            : String lip ( __tv_left_in_place . blk lines k ( string_data ( vec_at [String] slot_names si ) ) . pinfo params )
                                            ? != ( string_len lip ) 0 { ^ ( __tv_res_unsup fname `a value read out of a caller's place, owned by a slot and left in the place` ) } {}
                                            : TvOp nop @ TvOp { OP_NEW si 0 }
                                            ( vec_push [TvOp] ops nop )
                                            ? ! ( tv_step_abs abs nop ) {
                                                ( __tv_soft_last abs ops lax_mis `slot overwritten while it owns a value` )
                                            } {}
                                        }
                                        ( vec_set [i] pend_tk si -1 )
                                        ( vec_set [b] . meta slot_unk si ! ( vec_at [b] . meta pend_call si ) )
                                    } {
                                        ? >= psrc 0 {
                                            // Moved/copied from register slot `psrc` (or borrowed param -> stays SS_LENT)
                                            : i psk ( vec_at [i] . abs sk psrc )
                                            ? & & | == psk SS_EMPTY == psk SS_LIVE & >= psrc n_alloca < psrc n_fixed ! ( tv_chg abs psrc ) {
                                                // Owning (non-lent) parameter materialized into local slot `si`
                                                ? == psk SS_EMPTY {
                                                    : TvOp nop @ TvOp { OP_NEW psrc 0 }
                                                    ( vec_push [TvOp] ops nop )
                                                    : b _o1 ( tv_step_abs abs nop )
                                                } {}
                                                : TvOp cop @ TvOp { OP_COPY si psrc }
                                                ( vec_push [TvOp] ops cop )
                                                ? ! ( tv_step_abs abs cop ) {
                                                    ( __tv_soft_last abs ops lax_mis `slot overwritten while it owns a value` )
                                                } {}
                                                : TvOp oop @ TvOp { OP_OFF psrc 0 }
                                                ( vec_push [TvOp] ops oop )
                                                : b _o2 ( tv_step_abs abs oop )
                                                ( __tv_moved_to meta psrc si )
                                            } {
                                                // (AGORA-1269, review of github#2844: a parameter
                                                // changed through its handle is the caller's, as a
                                                // view is: its flag set on this slot is refused
                                                // as for a view)
                                                ? & != psk SS_LENT ! ( tv_chg abs psrc ) {
                                                    : TvOp cop @ TvOp { OP_COPY si psrc }
                                                    ( vec_push [TvOp] ops cop )
                                                    ? ! ( tv_step_abs abs cop ) {
                                                        ( __tv_soft_last abs ops lax_mis `slot overwritten while it owns a value` )
                                                    } {}
                                                } {
                                                    // (a view stored into the slot, `lent`: its
                                                    // flag set true would have a drop or the panic
                                                    // drain release what the slot does not own;
                                                    // only the true set false again with nothing
                                                    // between that reads it stands, review of
                                                    // github#2534)
                                                    // (the flag on, a drop or the drain may release
                                                    // the view: the walk takes that release,
                                                    // `.dropForce`, which fails on a borrowed block,
                                                    // and the refutation names that run; soft, as
                                                    // the run goes on)
                                                    ? ! ( __tv_flag_true_then_off blk k ( string_data ( vec_at [String] slot_names si ) ) ( string_data ( vec_at [String] flag_names si ) ) ) {
                                                        : TvOp vrop @ TvOp { OP_DROPFORCE si 0 }
                                                        ( vec_push [TvOp] ops vrop )
                                                        ? ! ( tv_step_abs abs vrop ) {
                                                            ( __tv_soft_last abs ops lax_mis `a drop flag set on a slot that holds a view of a value it does not own` )
                                                        } {}
                                                    } {}
                                                }
                                            }
                                        } {
                                            // No preceding store (e.g. `rcbox_release` sets flag 0 then 1; `released_twice` sets flag 1 after drop)
                                            // (…a value the caller's place still holds)
                                            : String lip ( __tv_left_in_place . blk lines k ( string_data ( vec_at [String] slot_names si ) ) . pinfo params )
                                            ? && != ( string_len lip ) 0 ! ( __tv_flag_true_then_off blk k ( string_data ( vec_at [String] slot_names si ) ) ( string_data ( vec_at [String] flag_names si ) ) ) {
                                                ^ ( __tv_res_unsup fname `a value read out of a caller's place, owned by a slot and left in the place` )
                                            } {}
                                            : i cur_sk ( vec_at [i] . abs sk si )
                                            // (a slot holding a view, `.lent`, a borrowed
                                            // parameter's block or what a closure's
                                            // environment owns: its flag set true would have a
                                            // drop or the panic drain release what the slot
                                            // does not own, and the walk keeps the flag false;
                                            // refused, review of github#2534)
                                            // (…or a parameter changed through its handle,
                                            // the caller's, AGORA-1269)
                                            // (…or one given a view with its flag down, and
                                            // no value since, AGORA-1973)
                                            ? | | == cur_sk SS_LENT ( tv_chg abs si ) & != ( ll_map_get . meta bor_val sl_name ) -1 ! ( __tv_flag_true_then_off blk k sl_name ( string_data ( vec_at [String] flag_names si ) ) ) {
                                                ^ ( __tv_res_unsup fname `a drop flag set on a slot that holds a view of a value it does not own` )
                                            } {}
                                            ? | == cur_sk SS_EMPTY == cur_sk SS_CLEARED {
                                                : TvOp nop @ TvOp { OP_NEW si 0 }
                                                ( vec_push [TvOp] ops nop )
                                                : b _o1 ( tv_step_abs abs nop )
                                            } {}
                                        }
                                    }
                                }
                                ( vec_set [b] . meta fresh_put si F )
                                ( vec_set [i] . meta pend_src si -2 )
                            } {
                                // `store i1 false/0, %flag`
                                : b is_own | == ( vec_at [i] . abs sk si ) SS_LIVE | == ( vec_at [i] . abs sk si ) SS_MAYBE_F == ( vec_at [i] . abs sk si ) SS_MAYBE_T
                                ? & is_own ! ( vec_at [b] . meta fresh_put si ) {
                                    : String pk ( tv_pair_key fkey sl_name )
                                    ? ( ll_map_has . ctx prot_of ( string_data pk ) ) {
                                        ( __tv_soft_prot lax_mis `never-moved binding flag cleared while owning` prot_s prot_b si ( vec_new [i] ) )
                                    } {}
                                    : i ai ( ll_map_get . ctx arm_of ( string_data pk ) )
                                    ? >= ai 0 {
                                        : TvArmOnly ao ( vec_at [TvArmOnly] . ctx arm_list ai )
                                        ? & == n_arms . ao total_ifs & >= . ao if_idx 1 <= . ao if_idx n_arms {
                                            : i aidx + * - . ao if_idx 1 2 ? . ao is_then 0 1
                                            ? ! ( tv_vec_has_i ( vec_at [( Vec i )] arms aidx ) cur ) {
                                                ( __tv_soft_prot lax_mis `one-arm binding flag cleared outside its arm` prot_s prot_b si ( vec_clone [i] ( vec_at [( Vec i )] arms aidx ) ) )
                                            } {}
                                        } {}
                                    } {}
                                } {}
                                ? ( vec_at [b] . meta fresh_put si ) {
                                    // (a value of its own put in a slot that says it owns
                                    // nothing: nobody releases it)
                                    ? & ( vec_at [b] pend_own si ) == ( vec_at [i] . meta pend_src si ) -1 {
                                        ^ ( __tv_res_unsup fname `a value of the function's own in a slot whose drop flag is false` )
                                    } {}
                                    ( vec_set [b] . meta fresh_put si F )
                                    ( __tv_bor_slot abs meta links sl_name ( vec_at [i] . meta pend_src si ) )
                                    ( vec_set [i] . meta pend_src si -2 )
                                    ( vec_set [i] pend_agg si -1 )
                                    : TvOp pop @ TvOp { OP_PUT si 0 }
                                    ( vec_push [TvOp] ops pop )
                                    : b _ok ( tv_step_abs abs pop )
                                } {
                                    // (AGORA-1106) a journal-only slot's flag set false
                                    // too: its entry no longer releases anything at a
                                    // panic, so the walk turns it off as well (`.off`: the
                                    // slot no second name of what it registered, which
                                    // stays live in its other holder, V or a member's own
                                    // slot, or moves on by the load that follows). With the
                                    // flag left set in the walk, the entry would cover V at
                                    // a panicking call that the real drain skips. Review of
                                    // github#2533.
                                    : i g_sf ( tv_ss_grp abs si )
                                    // deferred while the slot holds a block and is the sole
                                    // holder, or a load of it follows in the block (the move):
                                    // that load still reads the block, and the clear lands
                                    // after it (AGORA-1057: an earlier borrow's register,
                                    // dead by now, made the clear land first, and the move
                                    // then carried nothing). With no load to come, the
                                    // hand-on is through a register loaded already.
                                    : ~ b defer_ok & >= g_sf 0 ! ( vec_at [b] def_off si )
                                    ? & defer_ok ( tv_has_other_grp abs si g_sf ) {
                                        // (another holder: only a load still to come defers it)
                                        : String llk ( string_new )
                                        ( string_push_int llk cur )
                                        ( string_push_char llk 9 )
                                        ( string_push_str llk ( string_data ( vec_at [String] slot_names si ) ) )
                                        = defer_ok > ( ll_map_get last_load ( string_data llk ) ) k
                                    } {}
                                    ? defer_ok {
                                        ( vec_set [b] def_off si T )
                                    } {
                                        // (AGORA-1106) a slot holding a borrowed parameter's
                                        // block (`lent`) has its flag false already: the
                                        // clear changes nothing, and the slot stays a
                                        // readable view of the parameter
                                        ? != ( vec_at [i] . abs sk si ) SS_LENT {
                                            : TvOp oop @ TvOp { OP_OFF si 0 }
                                            ( vec_push [TvOp] ops oop )
                                            ? ! ( tv_step_abs abs oop ) {
                                                ? | | ( vec_at [b] . meta slot_unk si ) ( vec_at [b] . meta slot_mearly si ) has_forget {
                                                    ^ ( __tv_res_unsup fname `flag cleared with value handed nowhere` )
                                                } {}
                                                ( __tv_soft_off abs ops lax_mis lax_val )
                                            } {}
                                        } {}
                                    }
                                }
                                ( vec_set [i] . meta flag_v si 0 )
                            }
                        } {
                            // Non-drop-flag i1: remembered only for an alloca of this
                            // function whose address does not escape (a callee
                            // could change it otherwise).
                            ? & ( ll_map_has . pinfo local fp ) ! ( ll_map_has esc fp ) {
                                ( ll_map_set . meta nflag_v fp ? . fs val_bool 1 0 )
                            } {
                                ( ll_map_del . meta nflag_v fp )
                            }
                        }
                    } {
                        // `store i1 %reg, %flag` (`= w v` flag copy)
                        ? >= si 0 {
                            : s freg ( string_data . fs val_reg )
                            : i fsrc ( ll_map_get . meta reg_fsrc freg )
                            : i fval ( ll_map_get . meta reg_bool freg )
                            : i psrc ( vec_at [i] . meta pend_src si )
                            // (AGORA-1106) the slot's own flag stored back into it
                            // (`store i1 (load %f), %f`, no store of the slot between):
                            // nothing changes
                            // (only where the value stored is the flag's current one,
                            // both known, and no store into the slot is pending: a stale
                            // value loaded before the flag changed is a real transition,
                            // review of github#2533)
                            : i cur_fv ( vec_at [i] . meta flag_v si )
                            : b self_copy & & & & == fsrc si == psrc -2 ( ll_map_has . meta reg_fsrc freg ) >= fval 0 == fval cur_fv
                            ? self_copy {} {
                                // Must match what `si` just received (`fcopy.ll` check!)
                                ? | < fsrc 0 < psrc 0 {
                                    ^ ( __tv_res_unsup fname `a drop flag copied into a slot that does not hold the source flag's value` )
                                } {}
                                : i g_fsrc ( tv_ss_grp abs fsrc )
                                : i g_psrc ( tv_ss_grp abs psrc )
                                ? | & >= g_fsrc 0 != g_fsrc g_psrc & < g_fsrc 0 >= g_psrc 0 {
                                    ^ ( __tv_res_unsup fname `a drop flag copied into a slot that does not hold the source flag's value` )
                                } {}
                                ? == fval 0 {
                                    ( __tv_bor_slot abs meta links ( string_data ( vec_at [String] slot_names si ) ) psrc )
                                    : TvOp pop @ TvOp { OP_PUT si 0 }
                                    ( vec_push [TvOp] ops pop )
                                    : b _ok ( tv_step_abs abs pop )
                                    ( vec_set [i] . meta flag_v si 0 )
                                } {
                                    : TvOp cop @ TvOp { OP_COPY si psrc }
                                    ( vec_push [TvOp] ops cop )
                                    ? ! ( tv_step_abs abs cop ) {
                                        ( __tv_soft_last abs ops lax_mis `slot overwritten while it owns a value` )
                                    } {}
                                    ( vec_set [i] . meta flag_v si fval )
                                }
                                ( vec_set [b] . meta fresh_put si F )
                                ( vec_set [i] . meta pend_src si -2 )
                            }
                        } {
                            ( ll_map_del . meta nflag_v fp )
                        }
                    }
                    ( ll_map_del . meta shuttle_val fp )
                    = handled T
                } {}
            } {}

            // 6b. `extractvalue` of an index an insertvalue of the chain set: the
            // element's own block, one more name of it (not a fresh value)
            ? & ! handled == lk 5 {
                : ( Slice u ) xt ( slice_of_str ls )
                : ~ i xrs 0
                ?? ( ll_lhs_reg xt xrs ) {
                    T xr → {
                        : i xn ( slice_len [u] xt )
                        ? ( ll_at xt xrs `extractvalue ` ) {
                            : ( Vec String ) xops ( ll_split_top xt + xrs 13 xn )
                            ? >= ( vec_len [String] xops ) 2 {
                                : String xagg ( ll_arg_value ( string_data ( vec_at [String] xops 0 ) ) )
                                : String xkey ( string_new )
                                : ~ i xk 1
                                ~ < xk ( vec_len [String] xops ) {
                                    ? > xk 1 { ( string_push_char xkey 44 ) } {}
                                    ( string_push_str xkey ( string_data ( string_trim ( vec_at [String] xops xk ) ) ) )
                                    = xk + xk 1
                                }
                                // walk the chain back to the insertvalue of this index:
                                // past an insertion at a disjoint index only; one that
                                // overlaps it (an enclosing or a nested index) ends the
                                // walk with the element unknown, as a newer insertion
                                // replaces what an older one put there
                                : ~ String walk ( string_clone xagg )
                                : ~ i steps 0
                                : ~ String elt ( string_new )
                                : ~ b xstop F
                                ~ & & ! xstop < steps 256 ( ll_map_has ins_of ( string_data walk ) ) {
                                    : i wi ( ll_map_get ins_of ( string_data walk ) )
                                    : s wik ( string_data ( vec_at [String] ins_idx wi ) )
                                    ? ( nc_is ( vec_at [String] ins_idx wi ) ( string_data xkey ) ) {
                                        = elt ( string_clone ( vec_at [String] ins_elt wi ) )
                                        = xstop T
                                    } {
                                        // (an index not read may be any: it ends the walk too)
                                        ? | == 0 ( nurl_str_len wik ) ( __tv_idx_overlap wik ( string_data xkey ) ) { = xstop T } {
                                            = walk ( string_clone ( vec_at [String] ins_base wi ) )
                                        }
                                    }
                                    = steps + steps 1
                                }
                                // a constant bool put in (an option's or result's tag): known
                                : i ebv ( __tv_bool_of meta ( string_data elt ) )
                                ? & > ( string_len elt ) 0 >= ebv 0 {
                                    ( ll_map_set . meta reg_bool ( string_data xr ) ebv )
                                } {}
                                : i evs ( ll_map_get . meta reg_slot ( string_data elt ) )
                                ? & > ( string_len elt ) 0 >= evs 0 {
                                    ( ll_map_set . meta reg_slot ( string_data xr ) evs )
                                    ? ( ll_map_has . meta reg_maybe ( string_data elt ) ) { ( ll_map_set . meta reg_maybe ( string_data xr ) 1 ) } {}
                                    = handled T
                                } {
                                    // (AGORA-1943) any other part of a value the walk
                                    // names is a view of it, but a number
                                    ? & & == 0 ( string_len elt ) ! ( __tv_num_field ( __tv_part_type m ls ( string_data xkey ) ) xr . pinfo all_lines ) | >= ( ll_map_get . meta reg_slot ( string_data xagg ) ) 0 > ( ll_map_get . pinfo mv_n ( string_data xagg ) ) 0 {
                                        : i mvb ( map_len [String i] . pinfo mv_slot )
                                        : b first ! ( ll_map_has . pinfo mv_n ( string_data xr ) )
                                        ( __tv_mv_add_of pinfo meta ( string_data xr ) ( string_data xagg ) )
                                        ? first { = mv_before + mv_before - ( map_len [String i] . pinfo mv_slot ) mvb } {}
                                    } {}
                                }
                            } {}
                        } {}
                    }
                    F → {}
                }
            } {}

            // 6c. (AGORA-1943) a view by another type, a word made of it, and a pointer
            // made of that word: the same view
            ? & ! handled > ( map_len [String i] . pinfo mv_n ) 0 {
                : i ceq ( nurl_str_find ls ` = ` )
                : s crhs ? < ceq 0 `` ( nurl_str_slice ls + ceq 3 ( nurl_str_len ls ) )
                : b to_word != 0 ( nurl_str_starts crhs `ptrtoint ` )
                ? | | to_word != 0 ( nurl_str_starts crhs `inttoptr ` ) != 0 ( nurl_str_starts crhs `bitcast ` ) {
                    : String cr ( ll_first_word ls )
                    : ( Vec String ) crs ( vec_new [String] )
                    ( ll_find_regs crhs crs )
                    : String src ? > ( vec_len [String] crs ) 0 ( string_clone ( vec_at [String] crs ( __tv_cast_operand crhs crs ) ) ) ( string_new )
                    ? > ( ll_map_get . pinfo mv_n ( string_data src ) ) 0 {
                        // (a word that goes on by other means than a pointer made of
                        // it, in a body that makes one: whose it is then is not known)
                        ? & to_word ( __tv_word_strays ( string_data cr ) . pinfo all_lines ) {
                            ^ ( __tv_res_unsup fname `a word made of a view's address and handed on, where a pointer is made of a word` )
                        } {}
                        ? ! ( ll_map_has . pinfo mv_n ( string_data cr ) ) { = mv_before + mv_before ( ll_map_get . pinfo mv_n ( string_data src ) ) } {}
                        ( __tv_mv_alias pinfo ( string_data cr ) ( string_data src ) )
                    } {}
                } {}
            } {}

            // 7. `insertvalue`
            ? & ! handled == lk 4 {
                : LlInsert mi ( ll_insertvalue ls )
                ? . mi ok {
                    : s r ( string_data . mi res )
                    : s base ( string_data . mi base_reg )
                    // (AGORA-1990) an enum keeps a handle as a word: the value itself, where
                    // the walk has it as its own
                    : String word ( __tv_word_of ctx m pinfo abs meta tmp_alias tmp_src ( string_data . mi elt_reg ) )
                    : s elt ? > ( string_len word ) 0 ( string_data word ) ( string_data . mi elt_reg )
                    : String elt_ty ? > ( string_len word ) 0 ( __tv_extract_ty pinfo ( string_data . mi elt_reg ) ) ( __tv_ins_elt_ty ls )
                    // (…where its destructor looks for one: a payload of that type; and there
                    // nothing else)
                    : b fits ?? ( __tv_word_ty ctx pinfo ls ) {
                        T wt → ? > ( string_len word ) 0 ( nc_is wt ( string_data ( tg_norm ( string_data elt_ty ) ) ) ) ( __tv_word_may ctx m pinfo ( string_data . mi elt_reg ) wt )
                        F → == 0 ( string_len word )
                    }
                    ? ! fits { ^ ( __tv_res_unsup fname `a value put into an enum where its type has none such` ) } {}
                    // (review) nor another variant's number over the one its payloads are of
                    ? & ( ll_is_reg base ) ( __tv_ins_tag ctx ls ) { ^ ( __tv_res_unsup fname `an enum's variant changed under its payloads` ) } {}
                    : s ikey ( string_data . mi idx_key )
                    // Check base is not an untraced aggregate carrying owned values
                    ? & & > ( nurl_str_len base ) 0 ! ( ll_map_has ins_of base ) ( ll_map_has . meta agg_of base ) {
                        ^ ( __tv_res_unsup fname `a field set on an aggregate whose fields are not followed` )
                    } {}
                    // (AGORA-1067 review) a literal of fresh values extended:
                    // the new aggregate carries what it holds, so the base is no
                    // temporary to take up any more (`tmp_roots` 2)
                    // (review) a base another aggregate carries already: a second
                    // extension of it would carry its values twice
                    // (a literal released or handed on already, taken up as a
                    // temporary: 1, the same)
                    ? & & ( ll_is_reg base ) == 0 ( string_len lax_mis ) | == ( ll_map_get tmp_roots base ) 2 == ( ll_map_get tmp_roots base ) 1 {
                        ^ ( __tv_res_unsup fname `a literal extended after another aggregate carries it or it was handed on` )
                    } {}
                    : b base_lit & ( ll_is_reg base ) == ( ll_map_get tmp_roots base ) 3
                    ? base_lit { ( ll_map_set tmp_roots base 2 ) } {}
                    ? ( ll_map_has lit_fresh base ) { ( ll_map_set lit_fresh r ( ll_map_get lit_fresh base ) ) } { ( ll_map_del lit_fresh r ) }
                    ? ( ll_map_has agg_lent base ) { ( ll_map_set agg_lent r ( ll_map_get agg_lent base ) ) } { ( ll_map_del agg_lent r ) }
                    // Walk insertvalue chain of `base` to reject field replacement of owned fields (`lrepl.ll`, `lreord.ll`)
                    : ~ String walk ( string_from base )
                    : ~ i wsteps 0
                    ~ & & > ( string_len walk ) 0 < wsteps 256 ( ll_map_has ins_of ( string_data walk ) ) {
                        : i wi ( ll_map_get ins_of ( string_data walk ) )
                        ? & ( ll_map_has owning_ins ( string_data walk ) ) ( __tv_idx_overlap ( string_data ( vec_at [String] ins_idx wi ) ) ikey ) {
                            ^ ( __tv_res_unsup fname `a field of an aggregate that holds an owned value replaced` )
                        } {}
                        = walk ( string_clone ( vec_at [String] ins_base wi ) )
                        = wsteps + wsteps 1
                    }
                    // (AGORA-1106) the fresh values it carries: the base's, a
                    // literal base's (1), and the element's below
                    : ~ i ntmp ? & > ( nurl_str_len base ) 0 ( ll_map_has . meta agg_tmpn base ) ( ll_map_get . meta agg_tmpn base ) 0
                    ? & base_lit ! ( ll_map_has lit_scalar base ) { = ntmp + ntmp 1 } {}
                    // Start new aggregate slot list from `base`'s list
                    : ( Vec i ) nlist ( vec_new [i] )
                    ? & > ( nurl_str_len base ) 0 ( ll_map_has . meta agg_of base ) {
                        : i bai ( ll_map_get . meta agg_of base )
                        : ( Vec i ) bl ( vec_at [( Vec i )] . meta agg_lists bai )
                        : i nbl ( vec_len [i] bl )
                        : ~ i j 0
                        ~ < j nbl { ( vec_push [i] nlist ( vec_at [i] bl j ) ) = j + j 1 }
                    } {}
                    // (the text a struct shows is there when it is put in)
                    ? ( ll_map_has raw_vw r ) {
                        : i ets ( __tv_moved_slot abs meta ( ll_map_get . meta reg_slot elt ) )
                        ? | < ets 0 < ( tv_ss_grp abs ets ) 0 {
                            ^ ( __tv_res_unsup fname `a raw text put into a struct where it is not known to live` )
                        } {}
                    } {}
                    // Add `elt` if tracked (a raw text in a struct is a view, no member)
                    ? && > ( nurl_str_len elt ) 0 ! ( ll_map_has raw_vw r ) {
                        // (a register whose value moved into a slot puts in what
                        // that slot holds, as a store does: review)
                        : ~ i es ( __tv_moved_slot abs meta ( ll_map_get . meta reg_slot elt ) )
                        // (AGORA-1970: a value the function borrows, put into the result of a
                        // return that lends it: a lend of it too, and no value of the walk's)
                        : ~ i lel ? | >= es 0 ( ll_map_has . meta agg_of elt ) -1 - ? ( ll_map_has agg_lent elt ) ( ll_map_get agg_lent elt ) ( __tv_lent_part pinfo lent_rd borrowed elt ) 1
                        ? & >= es 0 == ( vec_at [i] . abs sk es ) SS_LENT { = lel es } {}
                        // (…or the word an enum keeps of one)
                        : i says ( tws_says blk - nl 1 )
                        ? & & < es 0 < lel 0 >= says 0 {
                            : String wv ( __tv_word_val pinfo elt )
                            ? > ( string_len wv ) 0 {
                                : i ws ( __tv_moved_slot abs meta ( ll_map_get . meta reg_slot ( string_data wv ) ) )
                                = lel ? & >= ws 0 | == ( vec_at [i] . abs sk ws ) SS_LENT ( tv_chg abs ws ) ws - ( __tv_lent_part pinfo lent_rd borrowed ( string_data wv ) ) 1
                                ? & >= lel 0 != says 0 { ^ ( __tv_res_unsup fname `a borrowed value's handle in an enum handed over` ) } {}
                            } {}
                        } {}
                        ? & | >= lel 0 ( ll_map_has agg_lent base ) != 0 says { = lel -1 } {}
                        ? >= lel 0 {
                            // (a slot whose number takes more than its twelve bits)
                            ? & > lel 4094 ! ( ll_map_has agg_lent elt ) { ^ ( __tv_res_unsup fname `an aggregate that borrows of more than the walk follows` ) } {}
                            = lel - ( __tv_lent_both ( ll_map_get agg_lent base ) + lel 1 ) 1
                            ? < lel 0 { ^ ( __tv_res_unsup fname `an aggregate that borrows of more than the walk follows` ) } {}
                        } {}
                        // (AGORA-1067) an owning element no slot or aggregate of the
                        // walk holds. A fresh call result (a temporary not taken up
                        // yet) moves into the aggregate, which carries it from here:
                        // it is marked so (`tmp_roots` 2), and a later release or
                        // hand-on of the register itself finds no temporary to take
                        // up (`__tv_tmp_slot`) and is refused. Anything else (a part
                        // of a tracked value, a value of untraced memory) is not
                        // followed, and a hand-on of the aggregate would hand on its
                        // tracked members only: refused here.
                        ? >= lel 0 {
                            ( ll_map_set agg_lent r + lel 1 )
                            ( ll_map_set owning_ins r 1 )
                            = es -1
                            // (an aggregate that lends may have a value of the function's own in it)
                            ? ( ll_map_has lit_fresh elt ) { ( ll_map_set lit_fresh r ? & == 1 ( ll_map_get lit_fresh elt ) != 2 ( ll_map_get lit_fresh r ) 1 2 ) } {}
                        } {}
                        ? & & & & < lel 0 < es 0 ! ( ll_map_has . meta agg_of elt ) ( ll_is_reg elt ) == 0 ( string_len lax_mis ) {
                            ? ( tv_owns ctx m ( string_data elt_ty ) ) {
                                : String eroot ( __tv_tmp_root tmp_alias tmp_src elt )
                                : i emark ( ll_map_get tmp_roots ( string_data eroot ) )
                                // (a call's fresh result, or a literal of them: 3)
                                ? | ( __tv_is_fresh ctx pinfo tmp_alias tmp_src elt ) == emark 3 {
                                    // (put in once: a second time, into this aggregate
                                    // or another, it would be carried twice, review; a
                                    // literal handed on already, 1, the same)
                                    ? | == emark 2 == emark 1 {
                                        ^ ( __tv_res_unsup fname `a fresh value put into an aggregate twice` )
                                    } {}
                                    ( ll_map_set tmp_roots ( string_data eroot ) 2 )
                                    = ntmp + ntmp 1
                                    ? | != emark 3 ( ll_map_has lit_fresh ( string_data eroot ) ) {
                                        // (2: one that may be lent on some calls, or is a lend, is in it)
                                        : b sure ? == emark 3 == 1 ( ll_map_get lit_fresh ( string_data eroot ) ) ( __tv_is_own ctx pinfo tmp_alias tmp_src elt )
                                        ( ll_map_set lit_fresh r ? & sure != 2 ( ll_map_get lit_fresh r ) 1 2 )
                                    } {}
                                    // (an owned field: replacing it is refused, as for a
                                    // tracked member, review)
                                    ( ll_map_set owning_ins r 1 )
                                } {
                                    ^ ( __tv_res_unsup fname `an owned value moved into an aggregate that the walk does not track` )
                                }
                            } {}
                        } {}
                        ? >= es 0 {
                            // (…or a parameter changed through its handle, the
                            // caller's as a borrowed one is: AGORA-1269)
                            ? | == ( vec_at [i] . abs sk es ) SS_LENT ( tv_chg abs es ) {
                                ^ ( __tv_res_unsup fname `a borrowed parameter moved into an aggregate` )
                            } {}
                            ? ( ll_map_has . meta reg_maybe elt ) {
                                ^ ( __tv_res_unsup fname `a value moved into an aggregate as a possible clone` )
                            } {}
                            : i eg ( tv_ss_grp abs es )
                            ? >= eg 0 {
                                // Check if `eg` is already in `nlist` (`ltwice.ll`: moved into an aggregate twice!)
                                : i nnl ( vec_len [i] nlist )
                                : ~ i j 0
                                ~ < j nnl {
                                    ? == ( tv_ss_grp abs ( vec_at [i] nlist j ) ) eg {
                                        // soft: the member is in the list twice, and a later hand-on of
                                        // the aggregate hands it on twice
                                        ? == 0 ( string_len lax_mis ) { = lax_mis ( string_from `value moved into an aggregate twice` ) } {}
                                    } {}
                                    = j + j 1
                                }
                                ( ll_map_set owning_ins r 1 )
                                ( vec_push [i] nlist es )
                            } {
                                ? == ( vec_at [i] . abs sk es ) SS_REL {
                                    // Inserting an already-released/sunk value (`ljoin.ll`!): soft, the
                                    // member is kept, and a later hand-on of the aggregate fails on it
                                    ? == 0 ( string_len lax_mis ) { = lax_mis ( string_from `released or already-handed value moved into an aggregate` ) } {}
                                    ( vec_push [i] nlist es )
                                } {
                                    // (AGORA-1067 review) an owning value no live group
                                    // holds (its slot cleared with nothing it moved to,
                                    // empty): the aggregate would carry what nothing
                                    // accounts for, and pass for a fresh temporary
                                    ? & == 0 ( string_len lax_mis ) ( tv_owns ctx m ( string_data elt_ty ) ) {
                                        ^ ( __tv_res_unsup fname `an owned value no live slot holds moved into an aggregate` )
                                    } {}
                                }
                            }
                        } {
                            ? ( ll_map_has . meta agg_of elt ) {
                                ? ( ll_map_has . meta agg_tmpn elt ) { = ntmp + ntmp ( ll_map_get . meta agg_tmpn elt ) } {}
                                : i eai ( ll_map_get . meta agg_of elt )
                                : ( Vec i ) el ( vec_at [( Vec i )] . meta agg_lists eai )
                                : i nel ( vec_len [i] el )
                                : ~ i j 0
                                ~ < j nel {
                                    : i ms ( vec_at [i] el j )
                                    : i mg ( tv_ss_grp abs ms )
                                    ? >= mg 0 {
                                        ( ll_map_set owning_ins r 1 )
                                        ( vec_push [i] nlist ms )
                                    } {
                                        // (AGORA-1067 review) a member the nested
                                        // aggregate's hand-on released: kept, as for an
                                        // element (soft: a later hand-on fails on it);
                                        // one no live group holds otherwise is refused
                                        ? == ( vec_at [i] . abs sk ms ) SS_REL {
                                            ? == 0 ( string_len lax_mis ) { = lax_mis ( string_from `released or already-handed value moved into an aggregate` ) } {}
                                            ( ll_map_set owning_ins r 1 )
                                            ( vec_push [i] nlist ms )
                                        } {
                                            ? == 0 ( string_len lax_mis ) {
                                                ^ ( __tv_res_unsup fname `an owned value no live slot holds moved into an aggregate` )
                                            } {}
                                        }
                                    }
                                    = j + j 1
                                }
                            } {}
                        }
                    } {}
                    ? > ( vec_len [i] nlist ) 0 {
                        ? > ntmp 0 {
                            ( ll_map_set . meta agg_tmpn r ntmp )
                            : ( Vec String ) al ( vec_new [String] )
                            ? > ( nurl_str_len base ) 0 { ( __tv_anc_add al anc_ix anc_l . meta agg_tmpn base ) } {}
                            ? > ( nurl_str_len elt ) 0 { ( __tv_anc_add al anc_ix anc_l . meta agg_tmpn elt ) } {}
                            : i aix ( ll_map_get anc_ix r )
                            ? >= aix 0 { ( vec_set [( Vec String )] anc_l aix al ) } {
                                ( ll_map_set anc_ix r ( vec_len [( Vec String )] anc_l ) )
                                ( vec_push [( Vec String )] anc_l al )
                            }
                        } {}
                        ( ll_map_set . meta agg_of r ( vec_len [( Vec i )] . meta agg_lists ) )
                        ( vec_push [( Vec i )] . meta agg_lists nlist )
                    } {
                        // (AGORA-1067) a literal no member of which the walk
                        // tracks, every owning element a fresh call result it
                        // carries (refused above otherwise), on a constant or on
                        // such a literal: a fresh value itself, a temporary the
                        // walk takes up at its first release or hand-on
                        // (`tmp_roots` 3, __tv_tmp_slot). Where the chain runs
                        // again (a loop), the temporary starts over.
                        // (AGORA-2051: or, in a clone helper whose body is proved to make a
                        // fresh value (tv_clone_fresh_scan), on the value it copies: each
                        // part that owns something is a new one's there by its `ret`)
                        ? & == 0 ( string_len lax_mis ) | | ! ( ll_is_reg base ) base_lit ( ll_map_has . ctx clone_ok fname ) {
                            ? == ( ll_map_get tmp_roots r ) 1 {
                                : i tvs ( ll_map_get vslot_map r )
                                : TvOp tput @ TvOp { OP_PUT tvs 0 }
                                ? ! ( tv_step_abs abs tput ) {
                                    ^ ( __tv_res_unsup fname `a temporary still owned where its literal is made again` )
                                } {}
                                ( vec_push [TvOp] ops tput )
                                ( ll_map_del . meta reg_slot r )
                            } {}
                            ( ll_map_set tmp_roots r 3 )
                            ( ll_map_del lit_held r )
                            ( ll_map_set lit_made r cur )
                            ? == ntmp 0 { ( ll_map_set lit_scalar r 1 ) } { ( ll_map_del lit_scalar r ) }
                        } {}
                    }
                    = handled T
                } {}
            } {}

            // (a new value, or a literal of them, stored: in a slot of the journal's, or put
            // where it is to live)
            ? && == lk 2 != 0 ( map_len [String i] lit_fresh ) {
                : LlStore hst ( ll_parse_store ls )
                ? && == . hst status 1 ( ll_is_reg ( string_data . hst val ) ) {
                    : i hsi ( ll_map_get slot_idx ( string_data . hst ptr ) )
                    // (what that slot held before, it holds no more)
                    ? >= hsi 0 {
                        : ( Vec String ) hks ( map_keys [String i] lit_held )
                        : ~ i hk 0
                        ~ < hk ( vec_len [String] hks ) {
                            ? == hsi ( ll_map_get lit_held ( string_data ( vec_at [String] hks hk ) ) ) { ( ll_map_del lit_held ( string_data ( vec_at [String] hks hk ) ) ) } {}
                            = hk + hk 1
                        }
                    } {}
                    ( ll_map_set lit_held ( string_data ( __tv_tmp_root tmp_alias tmp_src ( string_data . hst val ) ) ) ? && >= hsi 0 ( vec_at [b] slot_jonly hsi ) hsi ? == cur ( ll_map_get lit_made ( string_data . hst val ) ) 1000000 + 1000001 cur )
                } {}
            } {}

            // 8. Value store (`store T %v, P %dst`)
            ? & ! handled == lk 2 {
                : LlStore ms ( ll_parse_store ls )
                ? == . ms status 1 {
                    : s sv ( string_data . ms val )
                    : s dst ( string_data . ms ptr )
                    : b sv_reg ( ll_is_reg sv )
                    ? ( ll_map_has borrowed dst ) {
                        ( __tv_bor_clear meta dst )
                        ? sv_reg {
                            : i vs ( ll_map_get . meta reg_slot sv )
                            ? >= vs 0 { ( ll_map_set . meta bor_val dst vs ) } {
                                // (AGORA-1126) a view of any of several blocks
                                // (mv_n): the slot holds a view of each
                                // (…but a member of a value a slot of the graph keeps
                                // whole, on the second walk, is a view of that slot, below)
                                : i smn ? & g_tv_flagless != -1 ( __tv_member_owner sv . pinfo def_idx . pinfo def_rhs load_src_idx load_src_ptr . pinfo local slot_idx borrowed ) 0 ( ll_map_get . pinfo mv_n sv )
                                ? > smn 0 {
                                    : ( Vec i ) scs ( vec_new [i] )
                                    : ~ i sq 0
                                    ~ < sq smn { ( vec_push [i] scs ( __tv_mv_slot pinfo sv sq ) ) = sq + sq 1 }
                                    ( ll_map_set . meta bor_val dst -2 )
                                    : b _sj ( __tv_bor_join meta dst scs )
                                } {
                                    // (AGORA-1258, the second walk) a member of a value a
                                    // slot of the graph keeps whole: a view of that slot.
                                    // A view whose owner cannot be named is refused.
                                    // (the link is the loaded value's own virtual slot,
                                    // which shares the owner's block: the owner's
                                    // release ends it, and the owner given a new value
                                    // later leaves it ended, so a read through the view
                                    // fails either way - not the owner's slot, which a
                                    // new value would make readable again)
                                    ? g_tv_flagless {
                                        : ~ i mo -1
                                        ? != -1 ( __tv_member_owner sv . pinfo def_idx . pinfo def_rhs load_src_idx load_src_ptr . pinfo local slot_idx borrowed ) {
                                            = mo ( ll_map_get . meta reg_slot ( string_data ( __tv_member_agg sv . pinfo def_idx . pinfo def_rhs load_src_idx load_src_ptr . pinfo local ) ) )
                                        } {}
                                        ? >= mo 0 { ( ll_map_set . meta bor_val dst mo ) } {
                                            ? ( ll_map_has fl_view dst ) {
                                                ^ ( __tv_res_unsup fname `a view held in a slot with no drop flag whose owner is not known` )
                                            } {}
                                        }
                                    } {}
                                }
                            }
                        } {}
                    } {
                        : i si ( ll_map_get slot_idx dst )
                        ? >= si 0 {
                            ( __tv_bor_clear meta dst )
                            // Store into a tracked alloca slot `si`: a register whose
                            // value moved into `si` no longer names what `si` holds.
                            ( __tv_moved_forget meta si )
                            // (AGORA-1067 review) a fresh value a literal carries
                            // (`tmp_roots` 2) is the literal's: stored into a slot
                            // of its own it would be owned twice. A literal of fresh
                            // values (3) stored here is the slot's from now on, no
                            // temporary to take up. A journal-only slot registers
                            // the value for a panic and owns nothing: not these.
                            : ~ b lit_own F
                            ? & & sv_reg == 0 ( string_len lax_mis ) ! ( vec_at [b] slot_jonly si ) {
                                : String sroot ( __tv_tmp_root tmp_alias tmp_src sv )
                                : i cm ( ll_map_get tmp_roots ( string_data sroot ) )
                                ? == cm 2 {
                                    ^ ( __tv_res_unsup fname `a value a literal carries stored into a slot` )
                                } {}
                                ? == cm 3 {
                                    = lit_own ! ( ll_map_has lit_scalar ( string_data sroot ) )
                                    ( ll_map_set tmp_roots ( string_data sroot ) 2 )
                                } {}
                            } {}
                            : ~ i vs ? sv_reg ( ll_map_get . meta reg_slot sv ) -1
                            ? & & & has_ret_own_get sv_reg < vs 0 ( ll_map_has . meta ret_own_slot sv ) {
                                = vs ( ll_map_get . meta ret_own_slot sv )
                            } {}
                            // (AGORA-1943) a part of another value: a call's result that
                            // is the function's own gives it up, once; no other does here
                            : ~ b part_unk F
                            ? & & & & sv_reg < vs 0 ! ( ll_map_has . meta agg_of sv ) ! ( ll_map_has env_caps sv ) ( tv_owns ctx m ( string_data . ms ty ) ) {
                                : ~ String whole ( __tv_part_of ctx pinfo sv )
                                ? & > ( string_len whole ) 1 ! ( __tv_sole_part ctx m pinfo sv ) { = whole ( string_from `?` ) } {}
                                ? ( nc_is whole `?` ) { = part_unk T } {
                                    ? > ( string_len whole ) 0 {
                                        : i wv ( __tv_get_vslot vslot_map total_slots ( string_data whole ) abs )
                                        : String was ( __tv_part_text pinfo sv )
                                        // (a result given up already on this path has
                                        // nothing more to give)
                                        ? & < ( tv_ss_grp abs wv ) 0 != ( vec_at [i] . abs sk wv ) SS_EMPTY {
                                            ^ ( __tv_res_unsup fname `a part taken out of a result given up already` )
                                        } {}
                                        ? < ( tv_ss_grp abs wv ) 0 {
                                            : TvOp wop @ TvOp { OP_NEW wv 0 }
                                            ( vec_push [TvOp] ops wop )
                                            ? ! ( tv_step_abs abs wop ) { ^ ( __tv_res_unsup fname `a part taken out of a result given up already` ) } {}
                                            ( ll_map_set part_first ( string_data whole ) ( vec_len [String] part_texts ) )
                                            ( vec_push [String] part_texts was )
                                        } {
                                            : i pf ( ll_map_get part_first ( string_data whole ) )
                                            ? | < pf 0 ! ( string_eq ( vec_at [String] part_texts pf ) was ) {
                                                ^ ( __tv_res_unsup fname `several parts taken out of one result` )
                                            } {}
                                        }
                                        = vs wv
                                        ( ll_map_set . meta reg_slot sv wv )
                                    } {}
                                }
                            } {}
                            // (the walk reads on, for what else it finds: such a function
                            // has no answer at its end)
                            ? & part_unk ( vec_at [b] slot_uncond si ) { = part_owned T } {}
                            // (AGORA-1126) a view of more than one argument a call
                            // lends back names no value the walk follows: in a slot
                            // that releases what it holds it would be taken for a
                            // new block (a release of it, of an argument's block)
                            // (and so would a load of a borrowed slot that
                            // holds such a view, or one of either of two)
                            ? & & sv_reg < vs 0 | ( ll_map_has . pinfo lviews ( string_data ( __tv_tmp_root tmp_alias tmp_src sv ) ) ) ( ll_map_has . pinfo mv_n ( string_data ( __tv_tmp_root tmp_alias tmp_src sv ) ) ) {
                                ^ ( __tv_res_unsup fname `a view of what a call lends back stored into a slot that releases it` )
                            } {}
                            // (AGORA-1106) a clear of si's flag deferred to a load still
                            // to come in the block lands before this store: the slot is
                            // given a new value first, so that load reads the new value,
                            // and the old one was handed on where the flag was cleared
                            // (`= o other` then `= other …`)
                            // (a store of the value the slot holds already is no new
                            // value: its pending clear still waits for the move-load)
                            : b same_val0 & & >= vs 0 >= ( tv_ss_grp abs vs ) 0 == ( tv_ss_grp abs vs ) ( tv_ss_grp abs si )
                            ? & ( vec_at [b] def_off si ) ! same_val0 {
                                ( vec_set [b] def_off si F )
                                : TvOp oop_dv @ TvOp { OP_OFF si 0 }
                                ( vec_push [TvOp] ops oop_dv )
                                ? ! ( tv_step_abs abs oop_dv ) {
                                    ( __tv_soft_off abs ops lax_mis lax_val )
                                } {}
                            } {}
                            : b same_val & & >= vs 0 >= ( tv_ss_grp abs vs ) 0 == ( tv_ss_grp abs vs ) ( tv_ss_grp abs si )
                            // (AGORA-1206, AGORA-1212) any store gives a raw slot what it stores:
                            // known null only if that is `null` (or a proven-null reg), and no load since
                            ? & same_val < si ( vec_len [b] . meta raw_null ) {
                                ( vec_set [b] . meta raw_null si F )
                                ( vec_set [b] . meta raw_unk si F )
                            } {}
                            ? & same_val < si ( vec_len [String] raw_ld ) { ( vec_set [String] raw_ld si ( string_new ) ) } {}
                            ? ! same_val {
                                // Check not overwriting an owned slot (`owns(si)`)
                                : b owns_si & & ! ( vec_at [b] slot_jonly si ) ! ( vec_at [b] slot_uncond si ) >= ( tv_ss_grp abs si ) 0
                                ? owns_si {
                                    ( __tv_soft_slot abs si lax_mis `slot overwritten while it owns a value` )
                                } {}
                                ? & sv_reg ( ll_map_has . meta reg_maybe sv ) {
                                    ^ ( __tv_res_unsup fname `a slot given a value that may be a clone` )
                                } {}
                                ? ( vec_at [b] slot_uncond si ) {
                                    // Unconditional `!slot`: owns immediately on store!
                                    // (…but `null` owns nothing: a raw text's slot
                                    // emptied or initialised, `__nurl_rawstr_release`'s,
                                    // stays empty, and the release of an empty slot
                                    // is nothing in either model. Stored over a value
                                    // the slot owns, it would lose that value: refused.
                                    // AGORA-1206.)
                                    // (AGORA-1206, AGORA-1212) literal `null` or a proven-null
                                    // register (`meta.reg_null`) owns nothing and sets the
                                    // destination raw slot's null fact.
                                    // (AGORA-2036: a literal `null`, in a slot with no drop flag of any type)
                                    : b lit_null & ! sv_reg != 0 ( nurl_str_eq sv `null` )
                                    : b st_null | & g_tv_flagless lit_null & ( ll_map_has raw_slots ( string_data ( vec_at [String] slot_names si ) ) ) | lit_null & sv_reg ( ll_map_has . meta reg_null sv )
                                    // (…refused only over a value it owns: released,
                                    // handed on or never set, it holds nothing to lose)
                                    : i st_sk ( vec_at [i] . abs sk si )
                                    // (…unless the slot is known null here: a constant-true
                                    // hand-over cleared it, its value's group still live
                                    // in the register that carries it on)
                                    : b st_known_null & < si ( vec_len [b] . meta raw_null ) ( vec_at [b] . meta raw_null si )
                                    ? & & st_null ! st_known_null | | == st_sk SS_LIVE == st_sk SS_MAYBE_F == st_sk SS_MAYBE_T {
                                        ^ ( __tv_res_unsup fname `null stored over a value the slot owns` )
                                    } {}
                                    // (A raw text's slot owns only what it is given
                                    // fresh: a call whose summary says its result is the
                                    // caller's. A borrowed parameter or any other value
                                    // the model does not track stored there would be
                                    // released as the slot's own - refused. A tracked
                                    // slot's value goes the copy path below. AGORA-1206.)
                                    ? & & ! st_null ( ll_map_has raw_slots ( string_data ( vec_at [String] slot_names si ) ) ) | ! sv_reg < vs 0 {
                                        : b fx_own ( ll_map_has raw_sink_p sv )
                                        ? ! | | ( __tv_is_fresh ctx pinfo tmp_alias tmp_src sv ) ( __tv_is_raw_fresh ctx m pinfo raw_fresh_cache sv ) fx_own {
                                            : String rfw ( string_from `a raw text slot given a value not known to be fresh: ` )
                                            ( string_push_str rfw sv ) ( string_push_str rfw ` into ` ) ( string_push_str rfw ( string_data ( vec_at [String] slot_names si ) ) )
                                            ^ ( __tv_res_unsup fname ( string_data rfw ) )
                                        } {}
                                    } {}
                                    ? < si ( vec_len [b] . meta raw_null ) {
                                        ( vec_set [b] . meta raw_null si st_null )
                                        // (a value copied in from an empty group not known null
                                        // may hold an unset stack value)
                                        ? st_null {
                                            ( vec_set [b] . meta raw_unk si F )
                                        } {
                                            ? & >= vs 0 == ( vec_at [i] . abs sk vs ) SS_EMPTY {
                                                ( vec_set [b] . meta raw_unk si T )
                                            } {
                                                ( vec_set [b] . meta raw_unk si F )
                                            }
                                        }
                                    } {}
                                    ? < si ( vec_len [String] raw_ld ) { ( vec_set [String] raw_ld si ( string_new ) ) } {}
                                    ? st_null {} {
                                        ? & sv_reg ( ll_map_has . meta agg_of sv ) {
                                            // Aggregate stored into `!slot`: `!slot` takes ownership of its members
                                            : i ai ( ll_map_get . meta agg_of sv )
                                            : ( Vec i ) mems ( vec_at [( Vec i )] . meta agg_lists ai )
                                            : i nm ( vec_len [i] mems )
                                            ? > nm 0 {
                                                : TvOp cop @ TvOp { OP_COPY si ( vec_at [i] mems 0 ) }
                                                ( vec_push [TvOp] ops cop )
                                                ? ! ( tv_step_abs abs cop ) { ( __tv_soft_last abs ops lax_mis `unconditional slot overwrite` ) } {}
                                                : ( Vec i ) extras ( vec_new [i] )
                                                : ~ i mi 1
                                                ~ < mi nm { ( vec_push [i] extras ( vec_at [i] mems mi ) ) = mi + mi 1 }
                                                ( vec_set [( Vec i )] . meta slot_members si extras )
                                            } {
                                                // (AGORA-1263) a call's result nurlc names as a core
                                                // temporary (`; nurl.slot %rN #k`): made on its
                                                // register, then moved here, as the term binds it
                                                // to the temporary and moves it into the binding
                                                ? & ( __tv_tmp_bound f pinfo reg_uses sv ) < ( ll_map_get . meta reg_slot sv ) 0 {
                                                    : i tvs ( __tv_get_vslot vslot_map total_slots sv abs )
                                                    : TvOp tnop @ TvOp { OP_NEW tvs 0 }
                                                    ( vec_push [TvOp] ops tnop )
                                                    ? ! ( tv_step_abs abs tnop ) { ( __tv_soft_last abs ops lax_mis `unconditional slot overwrite` ) } {}
                                                    : TvOp tcop @ TvOp { OP_COPY si tvs }
                                                    ( vec_push [TvOp] ops tcop )
                                                    ? ! ( tv_step_abs abs tcop ) { ( __tv_soft_last abs ops lax_mis `unconditional slot overwrite` ) } {}
                                                    : TvOp toop @ TvOp { OP_OFF tvs 0 }
                                                    ( vec_push [TvOp] ops toop )
                                                    : b _to ( tv_step_abs abs toop )
                                                    ( __tv_moved_to meta tvs si )
                                                    ? ( __tv_used_again pinfo reg_uses sv ) { ( ll_map_set . meta reg_slot sv tvs ) } {}
                                                } {
                                                    : TvOp nop @ TvOp { OP_NEW si 0 }
                                                    ( vec_push [TvOp] ops nop )
                                                    ? ! ( tv_step_abs abs nop ) { ( __tv_soft_last abs ops lax_mis `unconditional slot overwrite` ) } {}
                                                }
                                            }
                                        } {
                                            ? >= vs 0 {
                                                : i vsk ( vec_at [i] . abs sk vs )
                                                // (a parameter of the function's own, moved in)
                                                ? & & | == vsk SS_EMPTY == vsk SS_LIVE & >= vs n_alloca < vs n_fixed ! ( tv_chg abs vs ) {
                                                    ? == vsk SS_EMPTY {
                                                        : TvOp nop @ TvOp { OP_NEW vs 0 }
                                                        ( vec_push [TvOp] ops nop )
                                                        : b _o1 ( tv_step_abs abs nop )
                                                    } {}
                                                    : TvOp cop @ TvOp { OP_COPY si vs }
                                                    ( vec_push [TvOp] ops cop )
                                                    ? ! ( tv_step_abs abs cop ) { ( __tv_soft_last abs ops lax_mis `unconditional slot overwrite` ) } {}
                                                    : TvOp oop @ TvOp { OP_OFF vs 0 }
                                                    ( vec_push [TvOp] ops oop )
                                                    : b _o2 ( tv_step_abs abs oop )
                                                    ( __tv_moved_to meta vs si )
                                                } {
                                                    : TvOp cop @ TvOp { OP_COPY si vs }
                                                    ( vec_push [TvOp] ops cop )
                                                    ? ! ( tv_step_abs abs cop ) { ( __tv_soft_last abs ops lax_mis `unconditional slot overwrite` ) } {}
                                                }
                                            } {
                                                // (AGORA-1206) a raw text stored from a register is the
                                                // slot's, and the register names a copy of it (a virtual
                                                // slot, as a load's): the value, not the slot,
                                                // so a second store of it copies the one owner, and
                                                // the slot given another value later leaves the
                                                // register's value as it was (released, say)
                                                ? & & sv_reg ( ll_map_has raw_slots ( string_data ( vec_at [String] slot_names si ) ) ) ( ll_map_has raw_sink_p sv ) {
                                                    // (AGORA-1206) a raw `sink` parameter's value is the
                                                    // callee's: it arrives in its register and moves into
                                                    // its slot, as an owning parameter of another type
                                                    // does (`new r; copy p r; off r`, D.Tie.FnEmb.k0)
                                                    : i rv ( __tv_get_vslot vslot_map total_slots sv abs )
                                                    : TvOp pnop @ TvOp { OP_NEW rv 0 }
                                                    ( vec_push [TvOp] ops pnop )
                                                    ? ! ( tv_step_abs abs pnop ) { ( __tv_soft_last abs ops lax_mis `unconditional slot overwrite` ) } {}
                                                    : TvOp pcop @ TvOp { OP_COPY si rv }
                                                    ( vec_push [TvOp] ops pcop )
                                                    ? ! ( tv_step_abs abs pcop ) { ( __tv_soft_last abs ops lax_mis `unconditional slot overwrite` ) } {}
                                                    : TvOp poop @ TvOp { OP_OFF rv 0 }
                                                    ( vec_push [TvOp] ops poop )
                                                    : b _po ( tv_step_abs abs poop )
                                                    ( __tv_moved_to meta rv si )
                                                    ( ll_map_set . meta reg_slot sv rv )
                                                    ( ll_map_set raw_bound sv 1 )
                                                } {
                                                    ? & sv_reg ( ll_map_has raw_slots ( string_data ( vec_at [String] slot_names si ) ) ) {
                                                        : TvOp rnop @ TvOp { OP_NEW si 0 }
                                                        ( vec_push [TvOp] ops rnop )
                                                        ? ! ( tv_step_abs abs rnop ) { ( __tv_soft_last abs ops lax_mis `unconditional slot overwrite` ) } {}
                                                        : i rv ( __tv_get_vslot vslot_map total_slots sv abs )
                                                        : TvOp rcop @ TvOp { OP_COPY rv si }
                                                        ( vec_push [TvOp] ops rcop )
                                                        ? ! ( tv_step_abs abs rcop ) { ( __tv_soft_last abs ops lax_mis `unconditional slot overwrite` ) } {}
                                                        ( ll_map_set . meta reg_slot sv rv )
                                                        ( ll_map_set raw_bound sv 1 )
                                                    } {
                                                        // (AGORA-1263) a call's result nurlc names as a core
                                                        // temporary: made on its register, then moved here
                                                        ? & & sv_reg ( __tv_tmp_bound f pinfo reg_uses sv ) ! | ( __tv_is_raw_fresh ctx m pinfo raw_fresh_cache sv ) ( ll_map_has raw_sink_p sv ) {
                                                            : i tvs ( __tv_get_vslot vslot_map total_slots sv abs )
                                                            : TvOp tnop @ TvOp { OP_NEW tvs 0 }
                                                            ( vec_push [TvOp] ops tnop )
                                                            ? ! ( tv_step_abs abs tnop ) { ( __tv_soft_last abs ops lax_mis `unconditional slot overwrite` ) } {}
                                                            : TvOp tcop @ TvOp { OP_COPY si tvs }
                                                            ( vec_push [TvOp] ops tcop )
                                                            ? ! ( tv_step_abs abs tcop ) { ( __tv_soft_last abs ops lax_mis `unconditional slot overwrite` ) } {}
                                                            : TvOp toop @ TvOp { OP_OFF tvs 0 }
                                                            ( vec_push [TvOp] ops toop )
                                                            : b _to ( tv_step_abs abs toop )
                                                            ( __tv_moved_to meta tvs si )
                                                            ? ( __tv_used_again pinfo reg_uses sv ) { ( ll_map_set . meta reg_slot sv tvs ) } {}
                                                        } {
                                                            : TvOp nop @ TvOp { OP_NEW si 0 }
                                                            ( vec_push [TvOp] ops nop )
                                                            ? ! ( tv_step_abs abs nop ) { ( __tv_soft_last abs ops lax_mis `unconditional slot overwrite` ) } {}
                                                            // (AGORA-1206: owned raw text stored into a slot of
                                                            // another kind is that slot's owner from here: its
                                                            // register carries the slot's group, so a later
                                                            // hand-over of it meets the same owner, not a second)
                                                            // (a virtual slot of the register's own, copied from the
                                                            // slot: the slot reused later does not rename it)
                                                            ? & sv_reg | ( __tv_is_raw_fresh ctx m pinfo raw_fresh_cache sv ) ( ll_map_has raw_sink_p sv ) {
                                                                : i gv ( __tv_get_vslot vslot_map total_slots sv abs )
                                                                : TvOp gcop @ TvOp { OP_COPY gv si }
                                                                ( vec_push [TvOp] ops gcop )
                                                                ? ! ( tv_step_abs abs gcop ) { ( __tv_soft_last abs ops lax_mis `unconditional slot overwrite` ) } {}
                                                                ( ll_map_set . meta reg_slot sv gv )
                                                            } {}
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                    ? ! st_null { ( vec_set [i] . meta flag_v si 1 ) } {}
                                    // (AGORA-1258) a value moved here out of a slot with no
                                    // drop flag is this slot's: that one's flag goes off, as
                                    // nurlc clears a flagged slot's when it moves the value
                                    ( __tv_fl_moved abs ops fl_slots slot_names n_alloca si lax_mis )
                                } {
                                    // Flagged slot (or jonly): record pending store until `store i1 ...`
                                    // (AGORA-1206) owned raw text with no tracked owner taken
                                    // by a flagged slot: the slot's owner would not be the
                                    // register's, and a later hand-over of it a second - refused)
                                    ? & & sv_reg < ( ll_map_get . meta reg_slot sv ) 0 | ( __tv_is_raw_fresh ctx m pinfo raw_fresh_cache sv ) ( ll_map_has raw_sink_p sv ) {
                                        ^ ( __tv_res_unsup fname `owned raw text stored into a slot released under a flag` )
                                    } {}
                                    ? ( vec_at [b] def_off si ) {
                                        ( vec_set [b] def_off si F )
                                        : TvOp oop_st @ TvOp { OP_OFF si 0 }
                                        ( vec_push [TvOp] ops oop_st )
                                        ? ! ( tv_step_abs abs oop_st ) {
                                            ( __tv_soft_off abs ops lax_mis lax_val )
                                        } {}
                                    } {}
                                    ( vec_set [i] pend_tk si -1 )
                                    ? & sv_reg ( ll_map_has . meta agg_of sv ) {
                                        ( vec_set [i] pend_agg si ( ll_map_get . meta agg_of sv ) )
                                        ( vec_set [i] . meta pend_src si -1 )
                                    } {
                                        ( vec_set [i] pend_agg si -1 )
                                        // (AGORA-1261) a call's result nurlc names as a core
                                        // temporary: made on its register, then moved here
                                        // once the flag is set, as for a slot with no flag
                                        // (AGORA-1263). Not one a literal carries already
                                        // (`tmp_roots` 2), registered with the journal while
                                        // the literal's later fields are made: the literal's
                                        // (AGORA-1573)
                                        : b jcar & ( vec_at [b] slot_jonly si ) == ( ll_map_get tmp_roots ( string_data ( __tv_tmp_root tmp_alias tmp_src sv ) ) ) 2
                                        // (AGORA-1608: or any call's result that is the
                                        // caller's, a library call's too, where the slot is
                                        // the journal's)
                                        : i svdi ? ( vec_at [b] slot_jonly si ) ( ll_map_get . pinfo def_idx sv ) -1
                                        : b jown & >= svdi 0 ( __tv_ret_strict ctx ( string_data ( vec_at [String] . pinfo def_rhs svdi ) ) )
                                        ? & & & & sv_reg < vs 0 ! jcar | jown ( __tv_tmp_bound f pinfo reg_uses sv ) ! | ( __tv_is_raw_fresh ctx m pinfo raw_fresh_cache sv ) ( ll_map_has raw_sink_p sv ) {
                                            ( vec_set [i] pend_tk si ( vec_len [String] treg_names ) )
                                            ( vec_push [String] treg_names ( string_from sv ) )
                                        } {}
                                        // (…or a parameter changed through its handle, the
                                        // caller's: the copy hands its mark on, `SG_CHG`,
                                        // whether or not the slot's flag is ever set -
                                        // AGORA-1269, review of github#2844)
                                        ? & >= vs 0 | == ( vec_at [i] . abs sk vs ) SS_LENT ( tv_chg abs vs ) {
                                            : TvOp cop @ TvOp { OP_COPY si vs }
                                            ( vec_push [TvOp] ops cop )
                                            : b _ok ( tv_step_abs abs cop )
                                            ( vec_set [i] . meta pend_src si vs )
                                        } {
                                            ( vec_set [i] . meta pend_src si ? >= vs 0 vs ? part_unk -3 -1 )
                                        }
                                    }
                                    : ~ b is_call F
                                    : ~ b is_view F
                                    ? sv_reg {
                                        : i di ( ll_map_get . pinfo def_idx sv )
                                        ? & >= di 0 ( __tv_op_is ( vec_at [String] . pinfo def_rhs di ) `call` ) { = is_call T } {}
                                        ? & & & >= di 0 ( __tv_op_is ( vec_at [String] . pinfo def_rhs di ) `load` ) < vs 0 ! ( ll_map_has . meta agg_of sv ) {
                                            // (only a load from memory rooted outside the
                                            // frame, a pointer parameter's or a global's: a
                                            // field of a tracked local is that local's, and
                                            // a view would not be tied to its owner, review
                                            // of github#2534)
                                            : String vl ( string_from `%v = ` )
                                            ( string_push_str vl ( string_data ( vec_at [String] . pinfo def_rhs di ) ) )
                                            : LlLoad vld ( ll_parse_load ( string_data vl ) )
                                            ? & == . vld status 1 ( tv_view_root pinfo . f ptypes ( string_data . vld ptr ) ) { = is_view T } {}
                                        } {}
                                    } {}
                                    ( vec_set [b] pend_view si is_view )
                                    // (…or a literal of fresh values, AGORA-1973)
                                    ( vec_set [b] pend_own si | & < vs 0 | lit_own > ( ll_map_get . meta agg_tmpn sv ) 0 & & is_call < vs 0 & ( tv_owns ctx m ( string_data . ms ty ) ) ( __tv_ret_strict ctx ( string_data ( vec_at [String] . pinfo def_rhs ( ll_map_get . pinfo def_idx sv ) ) ) ) )
                                    ( vec_set [b] . meta pend_call si is_call )
                                    ( vec_set [b] . meta fresh_put si T )
                                }
                            } {}
                        } {
                            // Store into non-tracked memory (`dst`): hand-on ONLY if `ptr_root(dst) == 1 ("other")`
                            // (AGORA-1943) a constant written over an owning field of a
                            // tracked slot: what the field held has no owner after it,
                            // and the walk has no name for that part
                            ? & & ! sv_reg ( tv_owns ctx m ( string_data . ms ty ) ) >= ( __tv_field_slot pinfo slot_idx dst 0 ) 0 {
                                ^ ( __tv_res_unsup fname `an owning field of a slot written over in place` )
                            } {}
                            // (AGORA-1209) a non-escaping local shuttle `alloca i8*`
                            // carrying a run-time raw-text hand-over keeps that
                            // owner's virtual slot so every load aliases it; any
                            // other store into it clears the shuttle entry.
                            : ~ b sh_stored F
                            ? & & ( ll_map_has raw_shuttle_cand dst ) ! ( ll_map_has esc dst ) | ( nc_is . ms ty `i8*` ) ( nc_is . ms ty `ptr` ) {
                                : i sh_vs ? sv_reg ( ll_map_get . meta reg_slot sv ) -1
                                // (AGORA-1254) or the value of a raw slot, loaded: an
                                // immutable alias's slot (`: s b a`) names that value,
                                // in the loaded copy's group, so the owner's release,
                                // reassignment or hand-over ends every read of it
                                : ~ b sh_rawld F
                                ? & sv_reg >= sh_vs 0 {
                                    : i sdi ( ll_map_get . pinfo def_idx sv )
                                    ? >= sdi 0 {
                                        : s sdr ( string_data ( vec_at [String] . pinfo def_rhs sdi ) )
                                        ? >= ( nurl_str_find sdr `load` ) 0 { = sh_rawld ( __tv_rhs_names_raw_slot raw_slots raw_alias sdr ) } {}
                                    } {}
                                } {}
                                // (AGORA-1251) a proven null (`reg_null`, `null`): the
                                // shuttle holds nothing (TV_SH_NULL), and a load of it is null
                                : b sh_null | & sv_reg ( ll_map_has . meta reg_null sv ) & ! sv_reg != 0 ( nurl_str_eq sv `null` )
                                ? sh_null {
                                    ( ll_map_set . meta shuttle_val dst TV_SH_NULL )
                                    = sh_stored T
                                } {
                                    ? & & sv_reg >= sh_vs 0 | sh_rawld & < sh_vs ( vec_len [b] is_ret_own_slot ) ( vec_at [b] is_ret_own_slot sh_vs ) {
                                        ( ll_map_set . meta shuttle_val dst sh_vs )
                                        = sh_stored T
                                    } {
                                        ( ll_map_del . meta shuttle_val dst )
                                    }
                                }
                            } {
                                ( ll_map_del . meta shuttle_val dst )
                            }
                            ? & ! sh_stored sv_reg {
                                // a register whose value moved into a slot hands on what
                                // that slot holds (the same block)
                                : ~ i vs ( __tv_moved_slot abs meta ( ll_map_get . meta reg_slot sv ) )
                                : b has_ag ( ll_map_has . meta agg_of sv )
                                // Only counts as an owned-value move if `sv` is an aggregate, OR its group
                                // is owed (sole owner) or owned by a flagged non-uncond non-jonly slot (matches tvdrops.py)
                                : ~ b owns_sv has_ag
                                ? & ! owns_sv >= vs 0 {
                                    : i vg ( tv_ss_grp abs vs )
                                    ? >= vg 0 {
                                        : ~ b owned_by_uncond F
                                        : ~ b owned_by_flagged F
                                        : ~ i j 0
                                        ~ < j n_alloca {
                                            ? == ( tv_ss_grp abs j ) vg {
                                                ? ( vec_at [b] slot_uncond j ) { = owned_by_uncond T } {
                                                    ? ! ( vec_at [b] slot_jonly j ) { = owned_by_flagged T } {}
                                                }
                                            } {}
                                            = j + j 1
                                        }
                                        // Owned by a flagged slot or owed (any active group not held by an unconditional `!slot`)
                                        ? | owned_by_flagged ! owned_by_uncond {
                                            = owns_sv T
                                        } {}
                                    } {}
                                } {}
                                // (AGORA-1067) an owning value whose slot released it or
                                // handed it on already, stored here: a second hand-on (a
                                // failing step, a mismatch). A value a slot still holds
                                // (one the walk releases unconditionally, a closure's
                                // by-name capture copied into its environment) is a copy
                                // of the handle, not a hand-on: the frame releases it.
                                ? & & & & == 0 ( string_len lax_mis ) ! owns_sv >= vs 0 == ( vec_at [i] . abs sk vs ) SS_REL ( tv_owns ctx m ( string_data . ms ty ) ) {
                                    ( vec_push [TvOp] ops @ TvOp { OP_SINK vs 0 } )
                                    ^ ( __tv_res_mis_at fname `an owned value stored into memory after it was released or handed on` cur ops blk_ops blk_succs blk_is_ret F prot_s prot_b . ctx want_ref )
                                } {}
                                // (AGORA-1067) an owning value of no slot, aggregate or
                                // temporary of the walk stored here: its hand-on is not
                                // followed
                                ? & & & == 0 ( string_len lax_mis ) ! owns_sv < vs 0 ( tv_owns ctx m ( string_data . ms ty ) ) {
                                    ? < ( __tv_tmp_slot ctx pinfo vslot_map total_slots tmp_alias tmp_src tmp_roots abs ops meta sv ) 0 {
                                        ^ ( __tv_res_unsup fname `an owned value stored into memory that the walk does not track` )
                                    } {}
                                    = vs ( ll_map_get . meta reg_slot sv )
                                    = owns_sv T
                                } {}
                                ? owns_sv {
                                    : i pr ( tv_ptr_root pinfo dst )
                                    ? != pr 1 {
                                        ^ ( __tv_res_unsup fname `an owned value stored into local or untraced memory` )
                                    } {}
                                    ? ( ll_map_has . meta reg_maybe sv ) {
                                        // Early hand-on of possible clone: mark slot_mearly on any slot sharing group
                                        ? >= vs 0 {
                                            : i g ( tv_ss_grp abs vs )
                                            : ~ i j 0
                                            ~ < j n_alloca {
                                                ? == ( tv_ss_grp abs j ) g { ( vec_set [b] . meta slot_mearly j T ) } {}
                                                = j + j 1
                                            }
                                        } {}
                                    } {
                                        ? has_ag {
                                            : i ai ( ll_map_get . meta agg_of sv )
                                            : ( Vec i ) mems ( vec_at [( Vec i )] . meta agg_lists ai )
                                            : i nm ( vec_len [i] mems )
                                            : ~ i mi 0
                                            ~ < mi nm {
                                                : TvOp sop @ TvOp { OP_SINK ( vec_at [i] mems mi ) 0 }
                                                ( vec_push [TvOp] ops sop )
                                                ? ! ( tv_step_abs abs sop ) {
                                                    ^ ( __tv_res_mis_at fname `aggregate member handed on after release or twice` cur ops blk_ops blk_succs blk_is_ret F prot_s prot_b . ctx want_ref )
                                                } {}
                                                = mi + mi 1
                                            }
                                        } {
                                            : TvOp sop @ TvOp { OP_SINK vs 0 }
                                            ( vec_push [TvOp] ops sop )
                                            ? ! ( tv_step_abs abs sop ) {
                                                ^ ( __tv_res_mis_at fname `value stored outside after release or twice` cur ops blk_ops blk_succs blk_is_ret F prot_s prot_b . ctx want_ref )
                                            } {}
                                        }
                                    }
                                } {}
                            } {}
                        }
                    }
                    = handled T
                } {}
            } {}

            // 9. `__dropifv_T(flag, %r)` (by-value release)
            ? && && ! handled == lk 3 >= ( nurl_str_find ls `@__dropifv_` ) 0 {
                : LlPair pdv ( ll_dropifv ls )
                ? == . pdv status 1 {
                    : s fv ( string_data . pdv a )
                    : s vr ( string_data . pdv b )
                    // (AGORA-2134: one that a slot took over is released there)
                    : ~ i vs ( __tv_moved_slot abs meta ( ll_map_get . meta reg_slot vr ) )
                    : ~ i on -1
                    ? | != 0 ( nurl_str_eq fv `true` ) != 0 ( nurl_str_eq fv `1` ) { = on 1 } {
                        ? | != 0 ( nurl_str_eq fv `false` ) != 0 ( nurl_str_eq fv `0` ) { = on 0 } {
                            = on ( ll_map_get . meta reg_bool fv )
                        }
                    }
                    // A value the model does not track yet: a temporary, taken up
                    // here; anything else released under a flag that may be set is
                    // a release the model cannot read.
                    ? & & < vs 0 == on 1 ( __tv_is_borrowed ctx pinfo tmp_alias tmp_src vr ) {
                        ^ ( __tv_res_unsup fname `a release of a result its callee only lends` )
                    } {}
                    ? & < vs 0 != on 0 {
                        ? & == on 1 ! ( ll_map_has . meta reg_maybe vr ) {
                            = vs ( __tv_tmp_slot ctx pinfo vslot_map total_slots tmp_alias tmp_src tmp_roots abs ops meta vr )
                        } {}
                        ? < vs 0 {
                            ^ ( __tv_res_unsup fname `a by-value release of a value the model does not track` )
                        } {}
                    } {}
                    ? >= vs 0 {
                        ? < on 0 {
                            ^ ( __tv_res_unsup fname `a release of a value whose flag's value is not known` )
                        } {}
                        ? == on 1 {
                            ? ( ll_map_has . meta reg_maybe vr ) {
                                ^ ( __tv_res_unsup fname `a release of a possible clone` )
                            } {}
                            : TvOp dop @ TvOp { OP_DROPFORCE vs 0 }
                            ( vec_push [TvOp] ops dop )
                            ? ! ( tv_step_abs abs dop ) {
                                ^ ( __tv_res_mis_at fname `by-value release of already-released, sunk, or borrowed value` cur ops blk_ops blk_succs blk_is_ret F prot_s prot_b . ctx want_ref )
                            } {}
                        } {}
                    } {}
                    // (AGORA-1106) the by-value wrapper's destructor may panic
                    // too: a panic point after the release, as for `__dropif_T`
                    // (review of github#2534)
                    ? & & journal != on 0 ( __tv_dropif_can_panic ctx ls ) {
                        : String vpe ( __tv_panic_prep abs ops meta def_off n_alloca has_forget slot_uncond flag_names slot_jonly lax_mis )
                        ? > ( string_len vpe ) 0 { ^ ( __tv_res_unsup fname ( string_data vpe ) ) } {}
                        ? ( __tv_lits_loose abs pinfo tmp_roots lit_fresh lit_held cur ) { = loose_new T } {}
                        : TvOp vpp @ TvOp { OP_PANICPT 0 0 }
                        ( vec_push [TvOp] ops vpp )
                        ? ! ( tv_step_abs abs vpp ) {
                            : String vpw ( string_from `panic journal invariant violated at a destructor that may panic, in ` )
                            ( string_push_str vpw ( string_data ( string_trim ( string_from ls ) ) ) )
                            ^ ( __tv_res_mis_at fname ( string_data vpw ) cur ops blk_ops blk_succs blk_is_ret F prot_s prot_b . ctx want_ref )
                        } {}
                    } {}
                    = handled T
                } {}
            } {}

            // 10. `__dropif_T(flag, %slot)`
            ? && && ! handled == lk 3 ( ll_names_drop ls ) {
                : LlPair pd ( ll_dropif ls )
                ? == . pd status 1 {
                    : s fv ( string_data . pd a )
                    : s sl ( string_data . pd b )
                    ? | != 0 ( nurl_str_eq fv `false` ) != 0 ( nurl_str_eq fv `0` ) {
                        // no-op
                    } {
                        ? | != 0 ( nurl_str_eq fv `true` ) != 0 ( nurl_str_eq fv `1` ) {
                            : i si ( ll_map_get slot_idx sl )
                            ? < si 0 {
                                ^ ( __tv_res_unsup fname `an unconditional release of a slot the model does not track` )
                            } {}
                            // (AGORA-1206, AGORA-1212, AGORA-1213) A raw text's slot
                            // holds null only where `meta.raw_null[si]` proves it on
                            // every incoming path (initialised to null, handed on, or
                            // released by its own `__nurl_rawstr_release`), never
                            // inferred from `SS_REL` or `SS_EMPTY` alone.
                            : b is_raw_rel & >= si 0 ( __tv_is_raw_rel ls )
                            : b slot_null ? & >= si 0 < si ( vec_len [b] . meta raw_null ) ( vec_at [b] . meta raw_null si ) F
                            : b raw_noop & is_raw_rel slot_null
                            : b slot_unk & & >= si 0 < si ( vec_len [b] . meta raw_unk ) ( vec_at [b] . meta raw_unk si )
                            ? & & is_raw_rel ! raw_noop & slot_unk == ( vec_at [i] . abs sk si ) SS_EMPTY {
                                ^ ( __tv_res_unsup fname `a raw text slot released whose value may never have been set` )
                            } {}
                            ? & >= si 0 ! raw_noop {
                                : TvOp dop @ TvOp { OP_DROPFORCE si 0 }
                                ( vec_push [TvOp] ops dop )
                                // (the helper empties the slot it released)
                                ? is_raw_rel {
                                    ? < si ( vec_len [b] . meta raw_null ) {
                                        ( vec_set [b] . meta raw_null si T )
                                        ( vec_set [b] . meta raw_unk si F )
                                    } {}
                                    ? < si ( vec_len [String] raw_ld ) { ( vec_set [String] raw_ld si ( string_new ) ) } {}
                                } {}
                                ? ! ( tv_step_abs abs dop ) {
                                    ^ ( __tv_res_mis_at fname `unconditional drop of released, sunk, or borrowed slot` cur ops blk_ops blk_succs blk_is_ret F prot_s prot_b . ctx want_ref )
                                } {}
                                // Also drop any extra aggregate members stored in this `!slot`
                                : ( Vec i ) extras ( vec_at [( Vec i )] . meta slot_members si )
                                : i ne ( vec_len [i] extras )
                                : ~ i ei 0
                                ~ < ei ne {
                                    : TvOp eop @ TvOp { OP_DROPFORCE ( vec_at [i] extras ei ) 0 }
                                    ( vec_push [TvOp] ops eop )
                                    ? ! ( tv_step_abs abs eop ) {
                                        ^ ( __tv_res_mis_at fname `aggregate member released twice or after sink` cur ops blk_ops blk_succs blk_is_ret F prot_s prot_b . ctx want_ref )
                                    } {}
                                    = ei + ei 1
                                }
                            } {}
                        } {
                            : i si ( ll_map_get . meta reg_fsrc fv )
                            // The flag must be one the model tracks, and the one of
                            // the slot released here.
                            ? < si 0 {
                                ^ ( __tv_res_unsup fname `a release whose flag is not one the model tracks` )
                            } {}
                            ? ! ( nc_is ( vec_at [String] slot_names si ) sl ) {
                                ^ ( __tv_res_unsup fname `a release under the flag of another slot` )
                            } {}
                            ? >= si 0 {
                                : i fval ( ll_map_get . meta reg_bool fv )
                                : i sk ( vec_at [i] . abs sk si )
                                // If flag is explicitly known true and slot is lent/rel, force mismatch (`lent.ll`, `released_twice`)
                                ? == fval 1 {
                                    : TvOp dop @ TvOp { OP_DROPFORCE si 0 }
                                    ( vec_push [TvOp] ops dop )
                                    ? ! ( tv_step_abs abs dop ) {
                                        ^ ( __tv_res_mis_at fname `slot released twice, after sink, or while borrowed` cur ops blk_ops blk_succs blk_is_ret F prot_s prot_b . ctx want_ref )
                                    } {}
                                } {
                                    ? == fval 0 {
                                        // Known false: no-op
                                    } {
                                        // Unknown bool (`maybe` or `live` at join): conditional `OP_DROP`
                                        ? == sk SS_REL {
                                            // the second release is in the graph: it fails as a step
                                            ( vec_push [TvOp] ops @ TvOp { OP_DROP si 0 } )
                                            ^ ( __tv_res_mis_at fname `slot released twice or after sink` cur ops blk_ops blk_succs blk_is_ret F prot_s prot_b . ctx want_ref )
                                        } {}
                                        : TvOp dop @ TvOp { OP_DROP si 0 }
                                        ( vec_push [TvOp] ops dop )
                                        ? ! ( tv_step_abs abs dop ) {
                                            ^ ( __tv_res_mis_at fname `drop failed` cur ops blk_ops blk_succs blk_is_ret F prot_s prot_b . ctx want_ref )
                                        } {}
                                    }
                                }
                            } {}
                        }
                        // (AGORA-1106) a destructor that may panic: the value it
                        // releases is its own from here, and every other value
                        // the frame owns must be in the journal when it does
                        // (review of github#2534: a drop-if call was never a
                        // panic point, and an owner no journal entry covered
                        // leaked past a panicking destructor unseen)
                        // (not where the flag is known false: no destructor runs;
                        // and the same checks as at a panicking call first,
                        // deferred clears landed and aggregates covered whole,
                        // review of github#2534)
                        ? & & journal != ( __tv_bool_of meta fv ) 0 ( __tv_dropif_can_panic ctx ls ) {
                            : String dpe ( __tv_panic_prep abs ops meta def_off n_alloca has_forget slot_uncond flag_names slot_jonly lax_mis )
                            ? > ( string_len dpe ) 0 { ^ ( __tv_res_unsup fname ( string_data dpe ) ) } {}
                            ? ( __tv_lits_loose abs pinfo tmp_roots lit_fresh lit_held cur ) { = loose_new T } {}
                            : TvOp dpp @ TvOp { OP_PANICPT 0 0 }
                            ( vec_push [TvOp] ops dpp )
                            ? ! ( tv_step_abs abs dpp ) {
                                : String dpw ( string_from `panic journal invariant violated at a destructor that may panic, in ` )
                                ( string_push_str dpw ( string_data ( string_trim ( string_from ls ) ) ) )
                                ^ ( __tv_res_mis_at fname ( string_data dpw ) cur ops blk_ops blk_succs blk_is_ret F prot_s prot_b . ctx want_ref )
                            } {}
                        } {}
                    }
                    = handled T
                } {}
            } {}

            // (AGORA-1943) a call run again (a loop) gives a new result: what a part of
            // the one before was taken out of is no more
            ? & == lk 3 > ( map_len [String i] part_first ) 0 {
                ? & > ( string_len . line_call res ) 0 ( ll_map_has part_first ( string_data . line_call res ) ) {
                    : i nv ( __tv_get_vslot vslot_map total_slots ( string_data . line_call res ) abs )
                    ? & < ( tv_ss_grp abs nv ) 0 != ( vec_at [i] . abs sk nv ) SS_EMPTY {
                        : TvOp nop @ TvOp { OP_PUT nv 0 }
                        ? ( tv_step_abs abs nop ) { ( vec_push [TvOp] ops nop ) } {}
                    } {}
                } {}
            } {}

            // (AGORA-2021: and of a call read above, as of one read below)
            ? && && handled == lk 3 ! ( __tv_args_fit ctx m line_call ) { ^ ( __tv_res_unsup fname `an argument of another type than its callee takes` ) } {}

            // 11. General `call` (sink handovers)
            ? & ! handled == lk 3 {
                ? . line_call is_call {
                    : s cal ( string_data . line_call callee )
                    : b is_nop | ( _tv_nopanic_callee ( string_data . line_call callee ) ) ( nc_is . line_call callee `@__nurl_clear_if` )
                    // A raw free, or a memory copy, of memory a tracked value
                    // owns is a release or a move the model does not read; and a
                    // destructor called outside `__dropif` is a release.
                    : b raw_mem | | ( _tv_raw_release ( string_data . line_call callee ) ) ( string_starts_with . line_call callee `@llvm.memcpy` )
                    | ( string_starts_with . line_call callee `@llvm.memmove` ) ( string_starts_with . line_call callee `@__drop_` )
                    // (AGORA-2021) an aggregate is given as what its callee takes
                    ? ! ( __tv_args_fit ctx m line_call ) { ^ ( __tv_res_unsup fname `an argument of another type than its callee takes` ) } {}
                    // (AGORA-2036, AGORA-2043) a raw text made here that nothing takes on some way
                    // out is released by nobody there
                    ? && && && > ( string_len . line_call res ) 0 ( __tv_calls_for_raw pinfo ( string_data . line_call res ) ) ( __tv_is_raw_fresh ctx m pinfo raw_fresh_cache ( string_data . line_call res ) ) ( __tv_raw_untaken ctx f cur k ( string_data . line_call res ) journal meta ) {
                        ^ ( __tv_res_unsup fname `a raw text made for the function that nothing takes on some way out` )
                    } {}
                    // (AGORA-2134) what is written in the program itself is nobody's to release
                    ? && && || ( _tv_raw_release ( string_data . line_call callee ) ) ( __tv_raw_gives ( string_data . line_call callee ) ) > ( vec_len [String] . line_call raw_args ) 0 ( __tv_static_addr pinfo ( vec_at [String] . line_call raw_args 0 ) 0 ) {
                        ^ ( __tv_res_unsup fname `a release of a constant's address` )
                    } {}
                    // (AGORA-1973) so is a release of what a parameter lends, by any
                    // name; the parameters' slots are looked for at the first one
                    ? & ( __tv_of_program fkey ) ( __tv_raw_gives ( string_data . line_call callee ) ) {
                        ? ! homes_done {
                            = homes ( __tv_lent_homes ctx pinfo meta slot_idx lent_same )
                            // (AGORA-2006) what the function owns it releases itself, out of
                            // the slot it is in; but once a part of it was put in memory that
                            // is no slot, what is read out of such memory may be that part
                            // (AGORA-2021) and what a call lends out of it is the value's
                            : ( HashMap String i ) own ( __tv_own_seeds ctx m pinfo f slot_idx raw_slots )
                            ? && ( __tv_has_part_call ctx pinfo ) ( __tv_lent_parts ctx pinfo meta slot_idx own lent_same ) { = homes ( __tv_lent_homes ctx pinfo meta slot_idx lent_same ) } {}
                            : ( HashMap String i ) mine ? ( __tv_stores_out pinfo ) ( __tv_lent_homes ctx pinfo meta slot_idx own ) ( map_new [String i] )
                            ? ( ll_map_has mine TV_HELD ) {
                                ? ( __tv_read_back ctx m pinfo meta slot_idx mine f lent_same ) { = homes ( __tv_lent_homes ctx pinfo meta slot_idx lent_same ) } {}
                            } {}
                            = homes_done T
                        } {}
                        : ~ i hk 0
                        ~ < hk ( vec_len [String] . line_call arg_regs ) {
                            : ( HashMap String i ) hseen ( map_new [String i] )
                            ? ( __tv_derives_tracked ctx pinfo meta slot_idx homes ! ( __tv_raw_drop ( string_data . line_call callee ) ) ( string_data ( vec_at [String] . line_call arg_regs hk ) ) hseen 0 ) {
                                ^ ( __tv_res_unsup fname `a release of memory a lent parameter or a tracked value owns` )
                            } {}
                            = hk + hk 1
                        }
                    } {}
                    // (AGORA-2043) A raw text the function owns, released by the register it is in: it
                    // gets its identity here, where nothing took it before, and is released. A
                    // second release of it, or a read after it, meets that.
                    : ~ b raw_rel F
                    ? && && ( _tv_raw_release ( string_data . line_call callee ) ) . line_call has_args == 1 ( vec_len [String] . line_call arg_regs ) {
                        : s rr ( string_data ( vec_at [String] . line_call arg_regs 0 ) )
                        ? && && ( ll_is_reg rr ) ! ( ll_map_has . meta reg_slot rr ) | ( ll_map_has raw_sink_p rr ) ( __tv_is_raw_fresh ctx m pinfo raw_fresh_cache rr ) {
                            : i gv ( __tv_get_vslot vslot_map total_slots rr abs )
                            : TvOp gnop @ TvOp { OP_NEW gv 0 }
                            ( vec_push [TvOp] ops gnop )
                            ? ! ( tv_step_abs abs gnop ) { ^ ( __tv_res_unsup fname `owned raw text given an identity it already has` ) } {}
                            : TvOp gdop @ TvOp { OP_DROPFORCE gv 0 }
                            ( vec_push [TvOp] ops gdop )
                            : b _gd ( tv_step_abs abs gdop )
                            ( ll_map_set . meta reg_slot rr gv )
                            ( ll_map_set raw_bound rr 1 )
                            = raw_rel T
                        } {}
                    } {}
                    ? && raw_mem ! raw_rel {
                        : ( Vec String ) mrg ( vec_new [String] )
                        ( ll_find_regs ls mrg )
                        : i nmr ( vec_len [String] mrg )
                        : ~ i mri 0
                        ~ < mri nmr {
                            : ( HashMap String i ) dseen ( map_new [String i] )
                            ? ( __tv_derives_tracked ctx pinfo meta slot_idx dead_slot F ( string_data ( vec_at [String] mrg mri ) ) dseen 0 ) {
                                ^ ( __tv_res_unsup fname `a raw free, copy or destructor call on memory a tracked value owns` )
                            } {}
                            = mri + mri 1
                        }
                    } {}
                    ? ! is_nop {
                        : ~ ( Vec String ) sink_regs ( vec_new [String] )
                        : ~ ( Vec String ) kept_regs ( vec_new [String] )
                        ? & . line_call has_callee ( string_starts_with . line_call callee `@` ) {
                            : String cn ( string_substr . line_call callee 1 - ( string_len . line_call callee ) 1 )
                            : i csi ( ll_map_get . ctx sink_of ( string_data cn ) )
                            // (AGORA-1943) a destructor takes what it is given, where
                            // its summary, if it has one, does not say so below
                            ? & & | < csi 0 ! ( tv_vec_has_i ( vec_at [( Vec i )] . ctx sink_idxs csi ) 0 ) ( __tv_is_destructor ctx m fname line_call ) ( ll_is_reg ( string_data ( vec_at [String] . line_call arg_regs 0 ) ) ) {
                                ( vec_push [String] sink_regs ( string_clone ( vec_at [String] . line_call arg_regs 0 ) ) )
                            } {}
                            ? >= csi 0 {
                                // Summarized callee (D0c): EVERY argument position must be read!
                                : i ar ( vec_at [i] . ctx sink_arity csi )
                                : ( Vec i ) sidxs ( vec_at [( Vec i )] . ctx sink_idxs csi )
                                ? | ! . line_call has_args != ( vec_len [String] . line_call arg_regs ) ar {
                                    ^ ( __tv_res_unsup fname `a call whose arguments are not read as its summary arity` )
                                } {}
                                : i nsi ( vec_len [i] sidxs )
                                : ( Vec i ) kidxs ( vec_at [( Vec i )] . ctx keep_idxs csi )
                                : ~ i j 0
                                ~ < j nsi {
                                    : i ai ( vec_at [i] sidxs j )
                                    ? >= ai ar {
                                        ^ ( __tv_res_unsup fname `summary sink index out of range` )
                                    } {}
                                    : String ar_s ( string_clone ( vec_at [String] . line_call arg_regs ai ) )
                                    // (a raw text its slot keeps, given to a callee that
                                    // keeps it: a view kept, nothing handed on)
                                    // (AGORA-1261) …and a closure of a slot that owns its
                                    // environment, given to a callee that keeps it: nurlc
                                    // leaves the owner slot set, so the callee keeps a
                                    // view of the environment and the slot still
                                    // releases it (__tv_clo_norm)
                                    : i ar_ls ? & & ( tv_vec_has_i kidxs ai ) > ( map_len [String i] clo_own ) 0 > ( string_len ar_s ) 0 ( __tv_load_slot pinfo slot_idx ( string_data ar_s ) 0 ) -1
                                    : b ar_clo & >= ar_ls 0 ( ll_map_has clo_own ( string_data ( vec_at [String] slot_names ar_ls ) ) )
                                    : b ar_lent | ar_clo & ( tv_vec_has_i kidxs ai ) == raw_call_no ( ll_map_get raw_lent ( string_data ar_s ) )
                                    ? & > ( string_len ar_s ) 0 ! ar_lent {
                                        ? ( tv_vec_has_i kidxs ai ) { ( vec_push [String] kept_regs ( string_clone ar_s ) ) } {}
                                        // (only owned raw text: a `ret_owned=str` result or a
                                        // sink parameter; a view handed on twice is no matter)
                                        // (an ordinary fresh temporary is no matter here:
                                        // `__tv_tmp_slot` tracks it per path)
                                        : b ar_owned | ( __tv_is_raw_fresh ctx m pinfo raw_fresh_cache ( string_data ar_s ) ) ( ll_map_has raw_sink_p ( string_data ar_s ) )
                                        // (raw text loaded back from memory the model does not
                                        // track, where owned raw text was stored: its hand-over
                                        // could be a second owner's - refused)
                                        ? & & raw_esc ( ll_map_has raw_mem_ld ( string_data ar_s ) ) < ( ll_map_get . meta reg_slot ( string_data ar_s ) ) 0 {
                                            ^ ( __tv_res_unsup fname `raw text handed over from memory the model does not track` )
                                        } {}
                                        // (AGORA-1209) if this sink arg already has a run-time
                                        // hand-over identity, reuse it instead of creating a second
                                        ? & has_ret_own_get & < ( ll_map_get . meta reg_slot ( string_data ar_s ) ) 0 ( ll_map_has . meta ret_own_slot ( string_data ar_s ) ) {
                                            ( ll_map_set . meta reg_slot ( string_data ar_s ) ( ll_map_get . meta ret_own_slot ( string_data ar_s ) ) )
                                        } {}
                                        // (owned raw text not yet tracked gets its identity at
                                        // its first hand-over: a value of its own, on this path's
                                        // metadata, which the hand-over then sinks - a second
                                        // hand-over or a later store on the path meets it sunk)
                                        ? & ar_owned < ( ll_map_get . meta reg_slot ( string_data ar_s ) ) 0 {
                                            : i gv ( __tv_get_vslot vslot_map total_slots ( string_data ar_s ) abs )
                                            : TvOp gnop @ TvOp { OP_NEW gv 0 }
                                            ( vec_push [TvOp] ops gnop )
                                            ? ! ( tv_step_abs abs gnop ) { ^ ( __tv_res_unsup fname `owned raw text given an identity it already has` ) } {}
                                            ( ll_map_set . meta reg_slot ( string_data ar_s ) gv )
                                            ( ll_map_set raw_bound ( string_data ar_s ) 1 )
                                            // (AGORA-1250) nurlc's `__nurl_sinkstr` copy: the
                                            // term binds it (`.letv c (.new .int)`) and the call
                                            // moves it into its argument register, as a binding
                                            // handed to a `sink` is: read, copied to a register of
                                            // the call's own, the binding's flag off, the register
                                            // handed over (`sink` below)
                                            ? ( __tv_is_sinkstr pinfo ( string_data ar_s ) ) {
                                                : TvOp crop @ TvOp { OP_READ gv 0 }
                                                ( vec_push [TvOp] ops crop )
                                                : b _cr ( tv_step_abs abs crop )
                                                : String argk ( string_clone ar_s )
                                                ( string_push_str argk `#arg` )
                                                : i ag ( __tv_get_vslot vslot_map total_slots ( string_data argk ) abs )
                                                : TvOp ccop @ TvOp { OP_COPY ag gv }
                                                ( vec_push [TvOp] ops ccop )
                                                ? ! ( tv_step_abs abs ccop ) { ^ ( __tv_res_unsup fname `a raw text copy for a sink moved into a register that holds a value` ) } {}
                                                : TvOp coop @ TvOp { OP_OFF gv 0 }
                                                ( vec_push [TvOp] ops coop )
                                                : b _co ( tv_step_abs abs coop )
                                                ( ll_map_set . meta reg_slot ( string_data ar_s ) ag )
                                            } {}
                                        } {}
                                        ( vec_push [String] sink_regs ar_s )
                                    } {}
                                    = j + j 1
                                }
                            } {
                                // Unsummarized callee: a callee with no summary borrows
                                // what it is passed (CLAIM.md, Phase D). An owed value
                                // (its slot's flag cleared) passed to one is not taken as
                                // handed on: the flag clear would be its own
                                // justification (AGORA-1067). The function is unsupported.
                                : i na ( vec_len [String] . line_call arg_regs )
                                : ~ i ai 0
                                ~ < ai na {
                                    : String ar_s ( string_clone ( vec_at [String] . line_call arg_regs ai ) )
                                    ? > ( string_len ar_s ) 0 {
                                        : i vs ( ll_map_get . meta reg_slot ( string_data ar_s ) )
                                        ? | & >= vs 0 & >= ( tv_ss_grp abs vs ) 0 ! ( tv_has_other_grp abs vs ( tv_ss_grp abs vs ) ) ( ll_map_has . meta agg_of ( string_data ar_s ) ) {
                                            // (while a refusal is recorded the walk reads on for
                                            // its graph, with the value taken as handed on)
                                            ? > ( string_len lax_mis ) 0 { ( vec_push [String] sink_regs ar_s ) } {
                                                // (one that a call through a value was handed has no answer as it is)
                                                ? & >= vs 0 ( vec_at [b] . abs hv vs ) { ? == 0 ( string_len lax_val ) { = lax_val ( string_from `a value given away in a call through a value, which no summary names` ) } {} } {
                                                    ^ ( __tv_res_unsup fname `an owed value passed to a callee with no summary, which borrows it` )
                                                }
                                            }
                                        } {}
                                    } {}
                                    = ai + ai 1
                                }
                            }
                        } {
                            ( __tv_hand_to_value abs . meta reg_slot slot_names . blk lines k ( vec_len [TvOp] ops ) hands )
                            // An indirect call (a closure's, a `dyn` method's) or one
                            // whose arguments were not read: what its callee takes is
                            // not known here, so an owed value passed to it is not
                            // taken as handed on (AGORA-1067): unsupported
                            : ( Vec String ) rgs ( vec_new [String] )
                            ( __tv_value_regs ls rgs )
                            : i nrg ( vec_len [String] rgs )
                            : ~ i ri 0
                            ~ < ri nrg {
                                : String ar_s ( string_clone ( vec_at [String] rgs ri ) )
                                : i vs ( ll_map_get . meta reg_slot ( string_data ar_s ) )
                                ? & >= vs 0 & >= ( tv_ss_grp abs vs ) 0 ! ( tv_has_other_grp abs vs ( tv_ss_grp abs vs ) ) {
                                    ? > ( string_len lax_mis ) 0 { ( vec_push [String] sink_regs ar_s ) } {
                                        // (an argument marked as handed over just above has no answer,
                                        // and hides no other value's leak: the walk reads on)
                                        ? ( vec_at [b] . abs hv vs ) { ? == 0 ( string_len lax_val ) { = lax_val ( string_from `an owed value passed to a call whose callee's argument modes are not known` ) } {} } {
                                            ^ ( __tv_res_unsup fname `an owed value passed to a call whose callee's argument modes are not known` )
                                        }
                                    }
                                } {}
                                = ri + ri 1
                            }
                        }
                        ? ( __tv_args_taken ctx m abs . meta reg_slot line_call sink_regs ) { ^ ( __tv_res_unsup fname `an owed value passed to a callee that releases a parameter its summary lends` ) } {}
                        // Every other tracked argument is borrowed by the call: its
                        // value must still be there (read).
                        : ( Vec String ) use_regs ( vec_new [String] )
                        ? . line_call has_args {
                            : i nar ( vec_len [String] . line_call arg_regs )
                            : ~ i uai 0
                            ~ < uai nar {
                                : String ua ( string_clone ( vec_at [String] . line_call arg_regs uai ) )
                                ? > ( string_len ua ) 0 { ( vec_push [String] use_regs ua ) } {}
                                = uai + uai 1
                            }
                        } {
                            ( ll_find_regs ls use_regs )
                        }
                        : i nur ( vec_len [String] use_regs )
                        : i rhp ( ll_rhs_pos ( slice_of_str ls ) )
                        : s rhs ? < rhp 0 ls ( nurl_str_slice ls rhp ( nurl_str_len ls ) )
                        : ~ i uri 0
                        ~ < uri nur {
                            : s ur ( string_data ( vec_at [String] use_regs uri ) )
                            ? ! ( tv_vec_has_s sink_regs ur ) {
                                // (AGORA-1206) raw text loaded back from memory the model
                                // does not track, where owned raw text was stored: whose
                                // lifetime the borrow reads is not known - refused)
                                ? & & raw_esc ( ll_map_has raw_mem_ld ur ) < ( ll_map_get . meta reg_slot ur ) 0 {
                                    ^ ( __tv_res_unsup fname `raw text borrowed from memory the model does not track` )
                                } {}
                                // (AGORA-1990) a literal of fresh values lent to a call: the
                                // function's from here on, so a path that never lets go of it
                                // leaks it, as one never lets go of a call's result (a
                                // callee that may hand it back says whose it is then)
                                ? & & == ( ll_map_get tmp_roots ur ) 3 ( ll_map_has lit_fresh ur ) | ! ( __tv_call_ret_aggr rhs ) ( __tv_ret_strict ctx rhs ) {
                                    // (but where its parts are let go of one by one after the call,
                                    // by their own names, those are what the function owns: each
                                    // is what the journal's slot has of it, if one does)
                                    : ( Vec String ) lps ( __tv_lit_parts f . pinfo def_idx . pinfo def_rhs tmp_roots slot_idx slot_jonly ur )
                                    : ~ i lpk 0
                                    ~ < lpk ( vec_len [String] lps ) {
                                        : s lpr ( string_data ( vec_at [String] lps lpk ) )
                                        : i lvs ( __tv_get_vslot vslot_map total_slots lpr abs )
                                        : i lhs ( ll_map_get lit_held lpr )
                                        : b inj && && >= lhs 0 < lhs n_alloca && ( tv_vec_has_i . abs jr lhs ) >= ( tv_ss_grp abs lhs ) 0
                                        : TvOp lop @ TvOp { ? inj OP_COPY OP_NEW lvs ? inj lhs 0 }
                                        ( vec_push [TvOp] ops lop )
                                        ? ! ( tv_step_abs abs lop ) { ^ ( __tv_res_unsup fname `a temporary still owned where its literal is made again` ) } {}
                                        ( ll_map_set tmp_roots lpr 1 )
                                        ( __tv_tmp_names meta tmp_alias tmp_src lpr lvs )
                                        = lpk + lpk 1
                                    }
                                    ? > lpk 0 { ( ll_map_set tmp_roots ur 2 ) } {
                                        : i _lv ( __tv_tmp_slot ctx pinfo vslot_map total_slots tmp_alias tmp_src tmp_roots abs ops meta ur )
                                    }
                                } {}
                                ? & ! ( __tv_use_read abs ops meta pinfo ur ) == 0 ( string_len lax_mis ) {
                                    ^ ( __tv_res_unsup fname `a value used after it may have been released or handed on` )
                                } {}
                            } {}
                            = uri + uri 1
                        }
                        // Perform `OP_SINK` on each sink argument (and aggregate members)
                        : i nsr ( vec_len [String] sink_regs )
                        : ~ i sri 0
                        ~ < sri nsr {
                            : s sr ( string_data ( vec_at [String] sink_regs sri ) )
                            // (the pending hand-over is met by its value or by a
                            // register naming the same tracked value)
                            ( ll_map_del raw_pend sr )
                            : i srvs ( ll_map_get . meta reg_slot sr )
                            : ~ i rpi 0
                            ~ & >= srvs 0 < rpi ( vec_len [String] raw_pend_v ) {
                                : s rpv ( string_data ( vec_at [String] raw_pend_v rpi ) )
                                ? == ( ll_map_get . meta reg_slot rpv ) srvs { ( ll_map_del raw_pend rpv ) } {}
                                = rpi + rpi 1
                            }
                            ? ( ll_map_has . meta reg_maybe sr ) {
                                ^ ( __tv_res_unsup fname `a cleared value handed on as a possible clone` )
                            } {}
                            ? ( ll_map_has . meta agg_of sr ) {
                                : i ai ( ll_map_get . meta agg_of sr )
                                : ( Vec i ) mems ( vec_at [( Vec i )] . meta agg_lists ai )
                                : i nm ( vec_len [i] mems )
                                : ~ i mi 0
                                ~ < mi nm {
                                    : TvOp sop @ TvOp { OP_SINK ( vec_at [i] mems mi ) 0 }
                                    ( vec_push [TvOp] ops sop )
                                    ? ! ( tv_step_abs abs sop ) {
                                        ^ ( __tv_res_mis_at fname `value inside aggregate handed to sink twice, after release, or while borrowed` cur ops blk_ops blk_succs blk_is_ret F prot_s prot_b . ctx want_ref )
                                    } {}
                                    = mi + mi 1
                                }
                            } {
                                : ~ i vs ( __tv_moved_slot abs meta ( ll_map_get . meta reg_slot sr ) )
                                // A temporary handed on: taken up here, so a release
                                // or a second hand-on after it is seen.
                                ? & < vs 0 ( ll_is_reg sr ) {
                                    ? & == 0 ( string_len lax_mis ) ( __tv_is_borrowed ctx pinfo tmp_alias tmp_src sr ) {
                                        ^ ( __tv_res_unsup fname `a result its callee only lends handed to a sink` )
                                    } {}
                                    = vs ( __tv_tmp_slot ctx pinfo vslot_map total_slots tmp_alias tmp_src tmp_roots abs ops meta sr )
                                } {}
                                ? >= vs 0 {
                                    // a kept value: every slot holding it may be read later,
                                    // and the slot it was loaded from
                                    ? ( tv_vec_has_s kept_regs sr ) {
                                        : i lsl ( __tv_load_slot pinfo slot_idx sr 0 )
                                        ? >= lsl 0 {
                                            : String lk ( string_new )
                                            ( string_push_int lk lsl )
                                            ( ll_map_set . meta kept ( string_data lk ) 1 )
                                        } {}
                                        : i kg ( tv_ss_grp abs vs )
                                        ? >= kg 0 {
                                            : i nks ( vec_len [i] . abs sk )
                                            : ~ i kj 0
                                            ~ < kj nks {
                                                ? == ( tv_ss_grp abs kj ) kg {
                                                    : String kk ( string_new )
                                                    ( string_push_int kk kj )
                                                    ( ll_map_set . meta kept ( string_data kk ) 1 )
                                                } {}
                                                = kj + kj 1
                                            }
                                        } {}
                                    } {}
                                    : i sk ( vec_at [i] . abs sk vs )
                                    // Unsummarized param (SS_EMPTY) handed to sink: allocate & sink once so a second sink fails!
                                    ? & & == sk SS_EMPTY & >= vs n_alloca < vs n_fixed ! ( tv_chg abs vs ) {
                                        : TvOp nop @ TvOp { OP_NEW vs 0 }
                                        ( vec_push [TvOp] ops nop )
                                        : b _ok ( tv_step_abs abs nop )
                                    } {}
                                    : TvOp sop @ TvOp { OP_SINK vs 0 }
                                    ( vec_push [TvOp] ops sop )
                                    ? ! ( tv_step_abs abs sop ) {
                                        // (AGORA-1637) raw text the function only borrows, handed to
                                        // a callee that keeps it: what it keeps is a view, and the
                                        // caller's owner stays (process_run_shell); no owner to follow
                                        // (AGORA-2036: read back out of a slot that only borrows, too)
                                        ? & & == sk SS_LENT ( tv_vec_has_s kept_regs sr ) | ( __tv_raw_param f sr ) ( __tv_raw_lent pinfo borrowed sr ) {
                                            ^ ( __tv_res_unsup fname `a borrowed text handed to a function that keeps a view of it` )
                                        } {}
                                        ^ ( __tv_res_mis_at fname `value handed to sink twice, after release, or while borrowed` cur ops blk_ops blk_succs blk_is_ret F prot_s prot_b . ctx want_ref )
                                    } {}
                                } {
                                    // (AGORA-1067) an owning value handed on that no slot,
                                    // aggregate or temporary of the walk holds: a part of a
                                    // tracked value (`extractvalue`, a field load) or a
                                    // value of untraced memory. Its hand-on is not in the
                                    // graph, so what the frame releases after it is not
                                    // checked against it.
                                    ? & & == 0 ( string_len lax_mis ) ( ll_is_reg sr ) ( tv_owns ctx m ( string_data ( __tv_arg_ty line_call sr ) ) ) {
                                        ^ ( __tv_res_unsup fname `an owned value handed to a sink that the walk does not track` )
                                    } {}
                                }
                            }
                            = sri + sri 1
                        }
                    } {}
                    // the deferred panic check, after the sink arguments went over
                    ? defer_pp {
                        ? ( __tv_lits_loose abs pinfo tmp_roots lit_fresh lit_held cur ) { = loose_new T } {}
                        : TvOp dpop @ TvOp { OP_PANICPT 0 0 }
                        ( vec_push [TvOp] ops dpop )
                        ? ! ( tv_step_abs abs dpop ) {
                            : String dpw ( string_from `panic journal invariant violated at a call that may panic, to ` )
                            ( string_push_str dpw ( string_data . line_call callee ) )
                            ^ ( __tv_res_mis_at fname ( string_data dpw ) cur ops blk_ops blk_succs blk_is_ret F prot_s prot_b . ctx want_ref )
                        } {}
                    } {}
                    // The call defines a temporary the model tracks again (a
                    // loop): its slot starts over, holding nothing yet.
                    // (one an aggregate carried: the new result is no part of it, and
                    // in no slot yet)
                    ( ll_map_del lit_held ( string_data . line_call res ) )
                    ? & > ( string_len . line_call res ) 0 == ( ll_map_get tmp_roots ( string_data . line_call res ) ) 2 {
                        ( ll_map_del tmp_roots ( string_data . line_call res ) )
                    } {}
                    ? & > ( string_len . line_call res ) 0 == ( ll_map_get tmp_roots ( string_data . line_call res ) ) 1 {
                        : i tvs ( ll_map_get vslot_map ( string_data . line_call res ) )
                        : TvOp tput @ TvOp { OP_PUT tvs 0 }
                        ? ! ( tv_step_abs abs tput ) {
                            // (AGORA-1608: one whose every use the walk reads
                            // was let go of on no way back here)
                            ? ( ll_map_has eager ( string_data . line_call res ) ) {
                                ^ ( __tv_res_mis_at fname `value leaks where its call runs again` cur ops blk_ops blk_succs blk_is_ret F prot_s prot_b . ctx want_ref )
                            } {}
                            ^ ( __tv_res_unsup fname `a temporary still owned where its call runs again` )
                        } {}
                        ( vec_push [TvOp] ops tput )
                        ( ll_map_del . meta reg_slot ( string_data . line_call res ) )
                    } {}
                    // (AGORA-1608) a value the walk reads every use of: its
                    // from here on, so a path that never lets go of it leaks it
                    ? & > ( string_len . line_call res ) 0 ( ll_map_has eager ( string_data . line_call res ) ) {
                        : i _ev ( __tv_tmp_slot ctx pinfo vslot_map total_slots tmp_alias tmp_src tmp_roots abs ops meta ( string_data . line_call res ) )
                    } {}
                    // (AGORA-1126) a result that is a view of the arguments the
                    // call lends back whole (__tv_lent_call_view) is no temporary
                    // of this function's: of one argument, it names that
                    // argument's value (a read through it reads that value, a
                    // release or hand-on of it is one of that value); of
                    // several, none the walk follows (it is not stored, released
                    // or handed on untracked: such a step is unsupported)
                    ? > ( string_len . line_call res ) 0 {
                        : s cres ( string_data . line_call res )
                        ? ( __tv_lent_call_view ctx pinfo lent_params load_src_idx load_src_ptr cres ) {
                            ( ll_map_set . pinfo lviews cres 1 )
                            : String la ( __tv_lent_call_arg ctx pinfo lent_params load_src_idx load_src_ptr cres )
                            : i lvs ? > ( string_len la ) 0 ( ll_map_get . meta reg_slot ( string_data la ) ) -1
                            ? >= lvs 0 {
                                ( ll_map_set . meta reg_slot cres lvs )
                                ? ( ll_map_has . pinfo mv_n cres ) { ( __tv_mv_add pinfo cres lvs ) } {}
                            } { ( ll_map_del . meta reg_slot cres ) }
                            // (an argument that is itself a view of several,
                            // a load of a borrowed slot that holds either:
                            // the result is a view of each of them too; one
                            // of no slot the walk knows, a parameter's aside:
                            // a view no read finds alive)
                            ? & & < lvs 0 > ( string_len la ) 0 ! | ( ll_map_has lent_params ( string_data la ) ) ( ll_map_has lent_rd ( string_data la ) ) {
                                ? ! ( ll_map_has . pinfo mv_n cres ) { ( ll_map_set . pinfo mv_n cres 0 ) } {}
                                ( __tv_mv_add_of pinfo meta cres ( string_data la ) )
                            } {}
                        } {
                            // of several (`pick a b`): a view of any one of
                            // them, each a read of it reads (mv_n; a borrowed
                            // parameter's slot, which a read always finds)
                            : ( Vec String ) mla ( __tv_lent_call_multi ctx pinfo cres )
                            ? > ( vec_len [String] mla ) 0 {
                                ( ll_map_set . pinfo lviews cres 1 )
                                ( ll_map_del . meta reg_slot cres )
                                ? ! ( ll_map_has . pinfo mv_n cres ) { ( ll_map_set . pinfo mv_n cres 0 ) } {}
                                : ~ i mq 0
                                ~ < mq ( vec_len [String] mla ) {
                                    : s ma ( string_data ( vec_at [String] mla mq ) )
                                    // (a field of a parameter's: of that parameter)
                                    : i mrd - ( ll_map_get lent_rd ma ) 1
                                    ? >= mrd 0 { ( __tv_mv_add pinfo cres mrd ) } { ( __tv_mv_add_of pinfo meta cres ma ) }
                                    = mq + mq 1
                                }
                            } {
                                // (AGORA-1637) a literal made for the call and lent
                                // back whole (`same @ W { e }`): nurlc moves the
                                // temporary into the result, so the result is that
                                // aggregate, of the same members
                                : String wa ( __tv_lent_whole_arg ctx pinfo cres )
                                ? & > ( string_len wa ) 0 ( ll_map_has . meta agg_of ( string_data wa ) ) {
                                    ( ll_map_set . meta agg_of cres ( ll_map_get . meta agg_of ( string_data wa ) ) )
                                    ? ( ll_map_has . meta agg_tmpn ( string_data wa ) ) { ( ll_map_set . meta agg_tmpn cres ( ll_map_get . meta agg_tmpn ( string_data wa ) ) ) } {}
                                } {
                                    // (AGORA-1905: so is another call's result, the
                                    // journal's until the outer one has its own entry:
                                    // the outer result is that value by a second name)
                                    : i wd ( ll_map_get . pinfo def_idx ( string_data wa ) )
                                    : i wvs ( ll_map_get . meta reg_slot ( string_data wa ) )
                                    ? && && >= wd 0 >= wvs 0 && ( __tv_op_is ( vec_at [String] . pinfo def_rhs wd ) `call` ) == ( vec_at [i] . abs sk wvs ) SS_LIVE {
                                        ( ll_map_set . meta reg_slot cres wvs )
                                        ? ( ll_map_has . meta reg_maybe ( string_data wa ) ) { ( ll_map_set . meta reg_maybe cres 1 ) } {}
                                    } {}
                                }
                            }
                        }
                    } {}
                    = handled T
                } {}
            } {}

            // 12b. (AGORA-1106) a `select` on a known bool (a constant key,
            // `@.__nurl_sink.<n>`, nurlc's sink flag): its result is the
            // operand chosen, the same value under a second name. Only an
            // operand that is a register holding a slot's value is followed
            // (its slot, as a load of it gives); anything else stays as it
            // was: a value the walk does not follow.
            // (the opcode and its `i1` read past any spacing, as a load's are)
            : i selp ( __tv_select_i1_ops ls )
            ? & & ! handled == lk 0 >= selp 0 {
                : ( Slice u ) st ( slice_of_str ls )
                : ~ i srs 0
                ?? ( ll_lhs_reg st srs ) {
                    T sreg → {
                        : ( Vec String ) sops ( ll_split_top st selp ( slice_len [u] st ) )
                        // (a result not mapped below keeps no mapping from an
                        // earlier visit of this line, review of github#2534)
                        ( ll_map_del . meta reg_slot ( string_data sreg ) )
                        ? == ( vec_len [String] sops ) 3 {
                            : i sc ( __tv_bool_of meta ( string_data ( string_trim ( vec_at [String] sops 0 ) ) ) )
                            ? >= sc 0 {
                                : String pick ( ll_last_word ( string_data ( string_trim ( vec_at [String] sops ? == sc 1 1 2 ) ) ) )
                                : s pk ( string_data pick )
                                : i pvs ( ll_map_get . meta reg_slot pk )
                                : b plain ! | | ( ll_map_has . meta agg_of pk ) ( ll_map_has . meta reg_maybe pk ) ( ll_map_has tmp_roots pk )
                                // (AGORA-1126) the chosen value is the same view:
                                // a view of several blocks stays one of each
                                ( __tv_mv_alias pinfo ( string_data sreg ) pk )
                                ? & >= pvs 0 plain {
                                    ( ll_map_set . meta reg_slot ( string_data sreg ) pvs )
                                    = handled T
                                } {}
                                // (AGORA-1251) the null chosen: a proven-null value,
                                // which owns nothing (`reg_null`)
                                ? != 0 ( nurl_str_eq pk `null` ) {
                                    ( ll_map_set . meta reg_null ( string_data sreg ) 1 )
                                    = handled T
                                } {}
                            } {
                                // (AGORA-1209) a `select` on `icmp ne/eq (nurl_ret_owned_get()), 0`
                                // tying the selected `%v` to the immediately preceding call:
                                // one virtual slot per hand-over, keyed on `%v`, never duplicated
                                // across repeated selects.
                                : String sc_k ( string_trim ( vec_at [String] sops 0 ) )
                                : ~ b ro_sel F
                                ? ( ll_map_has ret_own_cond_v ( string_data sc_k ) ) {
                                    : s want_v ( string_data ( vec_at [String] ret_own_names ( ll_map_get ret_own_cond_v ( string_data sc_k ) ) ) )
                                    : i pol ( ll_map_get ret_own_cond_pol ( string_data sc_k ) )
                                    : String t_op ( string_trim ( vec_at [String] sops 1 ) )
                                    : String f_op ( string_trim ( vec_at [String] sops 2 ) )
                                    : String t_ty ( ll_first_word ( string_data t_op ) )
                                    : String f_ty ( ll_first_word ( string_data f_op ) )
                                    : b ptr_tys & | ( nc_is t_ty `i8*` ) ( nc_is t_ty `ptr` ) | ( nc_is f_ty `i8*` ) ( nc_is f_ty `ptr` )
                                    ? ptr_tys {
                                        : String t_val ( ll_last_word ( string_data t_op ) )
                                        : String f_val ( ll_last_word ( string_data f_op ) )
                                        : s val_s ? == pol 1 ( string_data t_val ) ( string_data f_val )
                                        : s nul_s ? == pol 1 ( string_data f_val ) ( string_data t_val )
                                        ? & & != 0 ( nurl_str_eq nul_s `null` ) != 0 ( nurl_str_eq val_s want_v ) ! | ( ll_map_has . pinfo lviews want_v ) ( ll_map_has . pinfo mv_n want_v ) {
                                            : i v_rs ( ll_map_get . meta reg_slot want_v )
                                            : b v_lent & >= v_rs 0 | == ( vec_at [i] . abs sk v_rs ) SS_LENT ( tv_chg abs v_rs )
                                            ? ! v_lent {
                                                : ~ i hv ( ll_map_get . meta ret_own_slot want_v )
                                                ? < hv 0 {
                                                    ? >= v_rs 0 {
                                                        = hv v_rs
                                                    } {
                                                        = hv ( __tv_get_vslot vslot_map total_slots want_v abs )
                                                        : TvOp rhnop @ TvOp { OP_NEW hv 0 }
                                                        ( vec_push [TvOp] ops rhnop )
                                                        ? ! ( tv_step_abs abs rhnop ) {
                                                            ^ ( __tv_res_unsup fname `a run-time raw-text hand-over overwrote a live slot` )
                                                        } {}
                                                    }
                                                    ( ll_map_set . meta ret_own_slot want_v hv )
                                                } {}
                                                ~ <= ( vec_len [b] is_ret_own_slot ) hv { ( vec_push [b] is_ret_own_slot F ) }
                                                ( vec_set [b] is_ret_own_slot hv T )
                                                ( ll_map_set . meta reg_slot ( string_data sreg ) hv )
                                                = ro_sel T
                                                = handled T
                                            } {}
                                        } {}
                                    } {}
                                } {}
                                // (the choice not known: an operand the walk follows
                                // would be handed on, or not, unseen; refused)
                                : ~ i so 1
                                ~ & ! ro_sel < so 3 {
                                    : String ow ( ll_last_word ( string_data ( string_trim ( vec_at [String] sops so ) ) ) )
                                    : s ows ( string_data ow )
                                    ? | | | >= ( ll_map_get . meta reg_slot ows ) 0 ( ll_map_has . meta agg_of ows ) ( ll_map_has tmp_roots ows ) ( ll_map_has . pinfo mv_n ows ) {
                                        ^ ( __tv_res_unsup fname `a select between values the walk follows, decided at run time` )
                                    } {}
                                    = so + so 1
                                }
                            }
                        } {}
                    }
                    F → {}
                }
            } {}

            // 12a. Known bools: a load of a constant key, and its negation
            // (the release flag of a temporary), plus `icmp eq/ne i64` on
            // `nurl_ret_owned_get()` (AGORA-1209).
            ? & ! handled | | == lk 7 & == lk 1 ( string_contains l `= load i1, ` ) & & has_ret_own_get == lk 0 > ( map_len [String i] ret_own_get ) 0 {
                : ( Slice u ) bt ( slice_of_str ls )
                : ~ i brs 0
                ?? ( ll_lhs_reg bt brs ) {
                    T breg → {
                        : String brhs ( ll_cut bt brs - ( slice_len [u] bt ) brs )
                        : String bw ( ll_first_word ( string_data brhs ) )
                        ? ( nc_is bw `load` ) {
                            : LlLoad bl ( ll_parse_load ls )
                            ? & & == . bl status 1 ( nc_is . bl ty `i1` ) ( ll_map_has . m consts ( string_data . bl ptr ) ) {
                                ( ll_map_set . meta reg_bool ( string_data breg ) ( ll_map_get . m consts ( string_data . bl ptr ) ) )
                                = handled T
                            } {}
                        } {}
                        ? | ( string_starts_with brhs `icmp eq i1 ` ) ( string_starts_with brhs `icmp ne i1 ` ) {
                            : b eqc ( string_starts_with brhs `icmp eq i1 ` )
                            : ( Slice u ) qt ( slice_of_str ( string_data brhs ) )
                            : ( Vec String ) qo ( ll_split_top qt 11 ( slice_len [u] qt ) )
                            ? == ( vec_len [String] qo ) 2 {
                                : i qa ( __tv_bool_of meta ( string_data ( string_trim ( vec_at [String] qo 0 ) ) ) )
                                : i qb ( __tv_bool_of meta ( string_data ( string_trim ( vec_at [String] qo 1 ) ) ) )
                                ? & >= qa 0 >= qb 0 {
                                    ( ll_map_set . meta reg_bool ( string_data breg ) ? == == qa qb eqc 1 0 )
                                } {
                                    ( ll_map_del . meta reg_bool ( string_data breg ) )
                                }
                                = handled T
                            } {}
                        } {}
                        ? | ( string_starts_with brhs `icmp eq i64 ` ) ( string_starts_with brhs `icmp ne i64 ` ) {
                            : b eq64 ( string_starts_with brhs `icmp eq i64 ` )
                            : ( Slice u ) q6t ( slice_of_str ( string_data brhs ) )
                            : ( Vec String ) q6o ( ll_split_top q6t 12 ( slice_len [u] q6t ) )
                            ( ll_map_del ret_own_cond_v ( string_data breg ) )
                            ( ll_map_del ret_own_cond_pol ( string_data breg ) )
                            ? == ( vec_len [String] q6o ) 2 {
                                : String q6a ( string_trim ( vec_at [String] q6o 0 ) )
                                : String q6b ( string_trim ( vec_at [String] q6o 1 ) )
                                : s q6as ( string_data q6a )
                                : s q6bs ( string_data q6b )
                                : ~ i rgi -1
                                ? & != 0 ( nurl_str_eq q6bs `0` ) ( ll_map_has ret_own_get q6as ) {
                                    = rgi ( ll_map_get ret_own_get q6as )
                                } {
                                    ? & != 0 ( nurl_str_eq q6as `0` ) ( ll_map_has ret_own_get q6bs ) {
                                        = rgi ( ll_map_get ret_own_get q6bs )
                                    } {}
                                }
                                // (AGORA-1251) a bit known 0, its callee's on every
                                // return: the test is a known bool
                                : b q6z | ( ll_map_has ret_own_zero q6as ) ( ll_map_has ret_own_zero q6bs )
                                ? & >= rgi 0 q6z {
                                    ( ll_map_set . meta reg_bool ( string_data breg ) ? eq64 1 0 )
                                    = handled T
                                } {}
                                ? & >= rgi 0 ! q6z {
                                    ( ll_map_set ret_own_cond_v ( string_data breg ) rgi )
                                    ( ll_map_set ret_own_cond_pol ( string_data breg ) ? eq64 0 1 )
                                    = handled T
                                } {}
                            } {}
                        } {}
                        ? ( string_starts_with brhs `xor i1 ` ) {
                            : ( Slice u ) xt ( slice_of_str ( string_data brhs ) )
                            : ( Vec String ) xo ( ll_split_top xt 7 ( slice_len [u] xt ) )
                            ? == ( vec_len [String] xo ) 2 {
                                : String xa ( string_trim ( vec_at [String] xo 0 ) )
                                : String xb ( string_trim ( vec_at [String] xo 1 ) )
                                : i va ( __tv_bool_of meta ( string_data xa ) )
                                : i vb ( __tv_bool_of meta ( string_data xb ) )
                                ? & >= va 0 >= vb 0 {
                                    ( ll_map_set . meta reg_bool ( string_data breg ) ? == va vb 0 1 )
                                } {
                                    ( ll_map_del . meta reg_bool ( string_data breg ) )
                                }
                                // (its operands are bools, not tracked values)
                                = handled T
                            } {}
                        } {}
                    }
                    F → {}
                }
            } {}

            // 12. Terminators: `ret`, `br i1`, `br`, `unreachable`
            ? & ! handled == lk 6 {
                : LlRet mr ( ll_parse_ret ls )
                ? . mr is_ret {
                    // (AGORA-1126) a function whose summary lends its result
                    // whole hands back, on every return, a block it borrows:
                    // its callers bind the result as a view (__tv_lent_call_view)
                    : ~ b ret_lent F
                    // (AGORA-2051) a clone helper is to make a new value: one that hands back
                    // what it is given to copy has no answer, but where it is none of an
                    // option, which owns nothing (tv_clone_fresh_scan has seen it is)
                    : b back && && ( string_starts_with . f name `__nurl_clone_` ) > np 0 ( nc_is . mr val_reg ( string_data ( vec_at [String] . f params 0 ) ) )
                    ? & back ! ( ll_map_has . ctx clone_ok fname ) {
                        ^ ( __tv_res_unsup fname `a clone helper that hands back what it is given` )
                    } {}
                    // (AGORA-2134) a literal of new values made and handed to nobody
                    ? ( __tv_lits_left pinfo tmp_alias tmp_src tmp_roots lit_fresh lit_held ( string_data . mr val_reg ) ) {
                        ^ ( __tv_res_unsup fname `a literal of new values handed to nobody at a return` )
                    } {}
                    // (AGORA-1970) what the function tells its caller here: -1 nothing,
                    // 0 that the result is lent, 1 that it is the caller's
                    : i says ( tws_says blk k )
                    ? & ! back > ( string_len . mr val_reg ) 0 {
                        : s rr ( string_data . mr val_reg )
                        // (AGORA-1970: a result made around a value the function borrows)
                        : i alp - ( ll_map_get agg_lent rr ) 1
                        // (a value of the function's own beside it would be nobody's)
                        ? & >= alp 0 ( ll_map_has lit_fresh rr ) { ^ ( __tv_res_unsup fname `a result said to be lent with a value of the function's own in it` ) } {}
                        ? >= alp 0 {
                            // (each parameter it borrows of)
                            : ~ i als + alp 1
                            ~ > als 0 {
                                : i al1 - & als 4095 1
                                : ~ i alq -1
                                : ~ i pj 0
                                ~ < pj ( vec_len [i] param_slots ) { ? == ( vec_at [i] param_slots pj ) al1 { = alq ( vec_at [i] param_index pj ) } {} = pj + pj 1 }
                                ? | != says 0 ! ( tv_says_lent ctx fkey alq says ) { ^ ( __tv_res_unsup fname `returns a value made around one it borrows` ) } {}
                                : TvOp alo @ TvOp { OP_READ al1 0 }
                                ( vec_push [TvOp] ops alo )
                                : b _al ( tv_step_abs abs alo )
                                = als >> als 12
                            }
                            = ret_lent T
                        } {}
                        ? ( ll_map_has . meta reg_maybe rr ) {
                            // Returning a possible clone: if it carries an owed value, unsupported
                            : i vs ( ll_map_get . meta reg_slot rr )
                            ? & >= vs 0 >= ( tv_ss_grp abs vs ) 0 {
                                ^ ( __tv_res_unsup fname `a cleared value returned as a possible clone` )
                            } {}
                        } {
                            ? ( ll_map_has . meta agg_of rr ) {
                                : i ai ( ll_map_get . meta agg_of rr )
                                : ( Vec i ) mems ( vec_at [( Vec i )] . meta agg_lists ai )
                                : i nm ( vec_len [i] mems )
                                ? & == says 2 > nm 0 { ^ ( __tv_res_unsup fname `an answer about who owns the result that is another value's drop flag` ) } {}
                                : ~ i mi 0
                                ~ < mi nm {
                                    // (a member whose slot gave it up since, to a name the walk
                                    // does not know: no release of it is seen either)
                                    : i ms ( __tv_moved_slot abs meta ( vec_at [i] mems mi ) )
                                    ? & == 0 ( string_len lax_mis ) == ( vec_at [i] . abs sk ms ) SS_CLEARED {
                                        ^ ( __tv_res_unsup fname `returns an aggregate of a value its slot gave up` )
                                    } {}
                                    : TvOp sop @ TvOp { ? == says 0 OP_READ OP_SINK ms 0 }
                                    ( vec_push [TvOp] ops sop )
                                    ? ! ( tv_step_abs abs sop ) {
                                        ^ ( __tv_res_mis_at fname `returns an aggregate holding a released, sunk, or borrowed value` cur ops blk_ops blk_succs blk_is_ret F prot_s prot_b . ctx want_ref )
                                    } {}
                                    = mi + mi 1
                                }
                            } {
                                : i vs ( ll_map_get . meta reg_slot rr )
                                ? >= vs 0 {
                                    : i sk ( vec_at [i] . abs sk vs )
                                    // (AGORA-1269: a parameter changed through its handle,
                                    // the caller's, is handed back as a borrowed one is,
                                    // from its own slot or any its value went to)
                                    ? | == sk SS_LENT & == sk SS_EMPTY ( tv_chg abs vs ) {
                                        // (AGORA-1104) a borrowed parameter handed back where the
                                        // function's summary says its result lends that parameter
                                        // (`lkind`, on every call): a view, which the callers bind
                                        // as one. The return reads the borrowed block and hands no
                                        // ownership on (`read`, D.tie_reg_read_lent). Only the
                                        // parameter's own slot says which parameter it is.
                                        : ~ i lpi -1
                                        ? & >= vs n_alloca < vs n_fixed {
                                            : i nps ( vec_len [i] param_slots )
                                            : ~ i pj 0
                                            ~ < pj nps {
                                                ? == ( vec_at [i] param_slots pj ) vs { = lpi ( vec_at [i] param_index pj ) } {}
                                                = pj + pj 1
                                            }
                                        } {}
                                        ? ( tv_says_lent ctx fkey lpi says ) {
                                            : TvOp rlop @ TvOp { OP_READ vs 0 }
                                            ( vec_push [TvOp] ops rlop )
                                            : b _rl ( tv_step_abs abs rlop )
                                            = ret_lent T
                                        } {
                                            // (AGORA-1637) …or one the function tells its caller at run
                                            // time whether it owns (`nurl_ret_owned_set`: 0 where it is
                                            // the parameter): the graph has no such word
                                            // (or whose callers ask: its summary's `retdyn`)
                                            ? | | & < says 0 ( ll_map_has . ctx ret_dyn fkey ) ( __tv_has_line pinfo `@nurl_ret_owned_set(` ) ( __tv_has_line pinfo `@__nurl_ret_owned_pub(` ) {
                                                ^ ( __tv_res_unsup fname `a borrowed parameter handed back, its owner told at run time` )
                                            } {}
                                            // the return hands the borrowed block on as the caller's
                                            // own: in the graph, it fails as a step
                                            ( vec_push [TvOp] ops @ TvOp { OP_SINK vs 0 } )
                                            ^ ( __tv_res_mis_at fname `returns a parameter it only borrows as its own` cur ops blk_ops blk_succs blk_is_ret F prot_s prot_b . ctx want_ref )
                                        }
                                    } {}
                                    // a value that moved into a slot: returning it hands on
                                    // what that slot holds, which the model does not follow
                                    ? == sk SS_CLEARED {
                                        ^ ( __tv_res_unsup fname `returns a value it moved into a slot` )
                                    } {}
                                    // (AGORA-1970) a parameter of the function's own that nothing was done
                                    // with, said to be lent: nobody's then
                                    ? && && == says 0 == sk SS_EMPTY && >= vs n_alloca < vs n_fixed {
                                        ^ ( __tv_res_unsup fname `a result said to be lent that is a parameter of the function's own` )
                                    } {}
                                    // (AGORA-1970) handed over where the slot's drop flag says so,
                                    // and lent where not: the model's `clr`
                                    ? == says 2 {
                                        ? ! ( __tv_says_flag blk k pinfo slot_idx flag_names rr ) { ^ ( __tv_res_unsup fname `an answer about who owns the result that is another value's drop flag` ) } {}
                                        : ~ i pj 0
                                        ~ < pj ( vec_len [i] param_slots ) {
                                            ? & ( vec_at [b] param_is_lent pj ) ! ( tv_says_lent ctx fkey ( vec_at [i] param_index pj ) 0 ) {
                                                ^ ( __tv_res_unsup fname `an answer about who owns the result where it may lend a parameter its summary does not name` )
                                            } {}
                                            = pj + pj 1
                                        }
                                        : TvOp fr @ TvOp { OP_READ vs 0 }
                                        : TvOp fc @ TvOp { OP_CLR vs 0 }
                                        ? ! & ( tv_step_abs abs fr ) ( tv_step_abs abs fc ) { ^ ( __tv_res_unsup fname `a result handed over where its drop flag says so, whose value may be gone` ) } {}
                                        ( vec_push [TvOp] ops fr )
                                        ( vec_push [TvOp] ops fc )
                                        = ret_lent T
                                    } {}
                                    ? & != says 2 | == sk SS_REL >= ( tv_ss_grp abs vs ) 0 {
                                        // (AGORA-1280) an owned value a variable's own slot holds
                                        // (a call's fresh result, a join's value) moves into A2's
                                        // result variable at the `ret`, as the term's
                                        // `copy res v; off v` (the move-load above does it at
                                        // the load): one virtual slot, `res`, on every path
                                        : ~ i svs vs
                                        ? & & & != sk SS_REL >= vs n_fixed ! ( tv_vec_has_i res_ld vs ) > ( string_len ret_reg ) 0 {
                                            : i rv ( __tv_get_vslot vslot_map total_slots `%.ret` abs )
                                            : TvOp rcop @ TvOp { OP_COPY rv vs }
                                            ( vec_push [TvOp] ops rcop )
                                            ? ! ( tv_step_abs abs rcop ) {
                                                ^ ( __tv_res_mis_at fname `returns a value it released or handed on` cur ops blk_ops blk_succs blk_is_ret F prot_s prot_b . ctx want_ref )
                                            } {}
                                            : TvOp rfop @ TvOp { OP_OFF vs 0 }
                                            ( vec_push [TvOp] ops rfop )
                                            : b _rf ( tv_step_abs abs rfop )
                                            ? == 0 ( vec_len [i] res_slot ) { ( vec_push [i] res_slot rv ) } {
                                                ? != ( vec_at [i] res_slot 0 ) rv { ( vec_set [i] res_slot 0 -2 ) } {}
                                            }
                                            = svs rv
                                        } {}
                                        : TvOp sop @ TvOp { ? == says 0 OP_READ OP_SINK svs 0 }
                                        ( vec_push [TvOp] ops sop )
                                        ? ! ( tv_step_abs abs sop ) {
                                            ^ ( __tv_res_mis_at fname `returns a value it released or handed on` cur ops blk_ops blk_succs blk_is_ret F prot_s prot_b . ctx want_ref )
                                        } {}
                                    } {}
                                } {
                                    // (AGORA-1969) a field of a parameter the function
                                    // borrows, which its summary says the result lends
                                    : i lfs - ( __tv_lent_part pinfo lent_rd borrowed rr ) 1
                                    : ~ i lfp -1
                                    ? & & >= lfs n_alloca < lfs n_fixed == ( vec_at [i] . abs sk lfs ) SS_LENT {
                                        : ~ i pj 0
                                        ~ < pj ( vec_len [i] param_slots ) {
                                            ? == ( vec_at [i] param_slots pj ) lfs { = lfp ( vec_at [i] param_index pj ) } {}
                                            = pj + pj 1
                                        }
                                    } {}
                                    ? & >= lfp 0 ( tv_says_lent ctx fkey lfp says ) {
                                        : TvOp fro @ TvOp { OP_READ lfs 0 }
                                        ( vec_push [TvOp] ops fro )
                                        : b _fr ( tv_step_abs abs fro )
                                        = ret_lent T
                                    } { ? ( ll_map_has . pinfo mv_n rr ) {
                                            // (AGORA-1126) a view that may be of any of several
                                            // blocks handed back: each must be a parameter the
                                            // function borrows and its summary says the result
                                            // lends (as for one, above); each is read
                                            ? <= ( ll_map_get . pinfo mv_n rr ) 0 { ^ ( __tv_res_unsup fname `returns a view of nothing the walk knows` ) } {}
                                            : ~ i mq 0
                                            ~ < mq ( ll_map_get . pinfo mv_n rr ) {
                                                : i mvs ( __tv_mv_slot pinfo rr mq )
                                                : ~ i mpi -1
                                                ? & >= mvs n_alloca < mvs n_fixed {
                                                    ? == ( vec_at [i] . abs sk mvs ) SS_LENT {
                                                        : ~ i pj 0
                                                        ~ < pj ( vec_len [i] param_slots ) {
                                                            ? == ( vec_at [i] param_slots pj ) mvs { = mpi ( vec_at [i] param_index pj ) } {}
                                                            = pj + pj 1
                                                        }
                                                    } {}
                                                } {}
                                                ? | < mpi 0 ! ( tv_says_lent ctx fkey mpi says ) {
                                                    ^ ( __tv_res_unsup fname `returns a view that may be of a block its summary does not say the result lends` )
                                                } {}
                                                : TvOp mrop @ TvOp { OP_READ mvs 0 }
                                                ( vec_push [TvOp] ops mrop )
                                                : b _mr ( tv_step_abs abs mrop )
                                                = mq + mq 1
                                            }
                                            = ret_lent T
                                        } {
                                            // (AGORA-1067) an owning value returned that no slot
                                            // holds: a fresh call result is a temporary the return
                                            // hands on (`new`, then `sink`, so a release of it
                                            // before is seen); anything else (a part of a tracked
                                            // value, a value of untraced memory) is not followed
                                            : String rty ( __tv_typed_ty ( string_data ( string_substr ( string_trim ( string_from ls ) ) 4 - ( string_len ( string_trim ( string_from ls ) ) ) 4 ) ) )
                                            ? & & < alp 0 == 0 ( string_len lax_mis ) ( tv_owns ctx m ( string_data rty ) ) {
                                                ? == says 2 { ^ ( __tv_res_unsup fname `an answer about who owns the result that is another value's drop flag` ) } {}
                                                // (said to be lent: a leak only where it is known to be the
                                                // function's own, a call's result or a literal with one in it.
                                                // Any other literal may hold what the function borrows, in a
                                                // way the walk does not follow)
                                                ? & == says 0 ! | ( __tv_is_own ctx pinfo tmp_alias tmp_src rr ) == 1 ( ll_map_get lit_fresh rr ) { ^ ( __tv_res_unsup fname `a result said to be lent that the walk does not know for a lend` ) } {}
                                                // (said to be lent on every call, and read out of memory that
                                                // is reached through what the function is lent: each
                                                // parameter it is reached through is there still)
                                                : ( HashMap String i ) by ( map_new [String i] )
                                                : ~ b is_there && && < says 0 ( ll_map_has . ctx ret_brw fkey ) && ( ll_plain f ) ( __tv_out_of_lent ctx m pinfo . blk lines rr by )
                                                // (where the summary says whose the result is, it is read out of theirs, and of
                                                // no other's: a caller holds those, and no other, while it has the result; or out
                                                // of what the program keeps under a number, by a call that is given it, which
                                                // lives as long as any. Not by a global's address, or one written as a number)
                                                : b named ( ll_map_has . ctx lend_of fkey )
                                                ? && named ( ll_map_has by `@` ) { = is_there F } {}
                                                : ~ b theirs || ! named ( ll_map_has by `#` )
                                                : ~ i pj 0
                                                ~ && is_there < pj ( vec_len [String] . f params ) {
                                                    : b reached || ( ll_map_has by `?` ) ( ll_map_has by ( string_data ( vec_at [String] . f params pj ) ) )
                                                    ? && named ( tv_result_lends ctx fkey pj ) { ? ( ll_map_has by ( string_data ( vec_at [String] . f params pj ) ) ) { = theirs T } {} } { ? && named reached { = is_there F } {} }
                                                    = pj + pj 1
                                                }
                                                = is_there && is_there theirs
                                                = pj 0
                                                ~ && is_there < pj ( vec_len [i] param_slots ) {
                                                    ? ( ll_map_has by ( string_data ( vec_at [String] . f params ( vec_at [i] param_index pj ) ) ) ) {
                                                        : i bvs ( vec_at [i] param_slots pj )
                                                        ? == ( vec_at [i] . abs sk bvs ) SS_LENT {
                                                            : TvOp bro @ TvOp { OP_READ bvs 0 }
                                                            ( vec_push [TvOp] ops bro )
                                                            : b _br ( tv_step_abs abs bro )
                                                        } { = is_there F }
                                                    } {}
                                                    = pj + pj 1
                                                }
                                                ? is_there { = ret_lent T } {
                                                    : i ts ( __tv_tmp_slot ctx pinfo vslot_map total_slots tmp_alias tmp_src tmp_roots abs ops meta rr )
                                                    ? < ts 0 {
                                                        ^ ( __tv_res_unsup fname `returns an owned value that the walk does not track` )
                                                    } {}
                                                    // (AGORA-1280) moved into the result variable first,
                                                    // as a slot's value is (above)
                                                    : ~ i sts ts
                                                    ? & & >= ts n_fixed ! ( tv_vec_has_i res_ld ts ) > ( string_len ret_reg ) 0 {
                                                        : i rv ( __tv_get_vslot vslot_map total_slots `%.ret` abs )
                                                        : TvOp rcop @ TvOp { OP_COPY rv ts }
                                                        ( vec_push [TvOp] ops rcop )
                                                        ? ! ( tv_step_abs abs rcop ) {
                                                            ^ ( __tv_res_mis_at fname `returns a value it released or handed on` cur ops blk_ops blk_succs blk_is_ret F prot_s prot_b . ctx want_ref )
                                                        } {}
                                                        : TvOp rfop @ TvOp { OP_OFF ts 0 }
                                                        ( vec_push [TvOp] ops rfop )
                                                        : b _rf ( tv_step_abs abs rfop )
                                                        ? == 0 ( vec_len [i] res_slot ) { ( vec_push [i] res_slot rv ) } {
                                                            ? != ( vec_at [i] res_slot 0 ) rv { ( vec_set [i] res_slot 0 -2 ) } {}
                                                        }
                                                        = sts rv
                                                    } {}
                                                    : TvOp tsop @ TvOp { ? == says 0 OP_READ OP_SINK sts 0 }
                                                    ( vec_push [TvOp] ops tsop )
                                                    ? ! ( tv_step_abs abs tsop ) {
                                                        ^ ( __tv_res_mis_at fname `returns a value it released or handed on` cur ops blk_ops blk_succs blk_is_ret F prot_s prot_b . ctx want_ref )
                                                    } {}
                                                }
                                            } {}
                                        } }
                                }
                            }
                        }
                    } {}
                    // (a constant handed back, with no register: lends no block either)
                    // (AGORA-1970: where the function says so itself, an owner it still has
                    // is a leak, which is asked first)
                    : b not_lent & ! ret_lent ( ll_map_has . ctx lend_whole fkey )
                    ? & not_lent != says 0 {
                        ^ ( __tv_res_unsup fname `returns a value other than a block its summary says the result lends` )
                    } {}
                    // (nor does a caller let go what it is told is a borrow on every call)
                    ? && && ! ret_lent < says 0 && ( ll_map_has . ctx ret_brw fkey ) && > ( string_len . mr val_reg ) 0 || ( ll_map_has . ctx lend_of fkey ) ! ( __tv_around_number pinfo ( string_data . mr val_reg ) ) {
                        : String brl ( string_trim l )
                        ? ( tv_owns ctx m ( string_data ( __tv_typed_ty ( string_data ( string_substr brl 4 - ( string_len brl ) 4 ) ) ) ) ) {
                            ^ ( __tv_res_unsup fname `returns a value of its own where its summary says a borrow` )
                        } {}
                    } {}
                    // (AGORA-2112) an owner the function took, and that is in nobody's hands yet
                    : ~ i gp 0
                    ~ < gp ( vec_len [i] param_slots ) {
                        : i gs ( vec_at [i] param_slots gp )
                        ? && && == ( vec_at [i] . abs sk gs ) SS_EMPTY ! ( tv_chg abs gs ) ( __tv_param_sunk ctx fkey ( vec_at [i] param_index gp ) ) {
                            : TvOp nop @ TvOp { OP_NEW gs 0 }
                            ( vec_push [TvOp] ops nop )
                            : b _ok ( tv_step_abs abs nop )
                        } {}
                        = gp + gp 1
                    }
                    // Clean up dead virtual slots before `retOK`
                    : ~ i vs n_fixed
                    ~ < vs total_slots {
                        : i sk ( vec_at [i] . abs sk vs )
                        ? | == sk SS_REL == sk SS_LENT {
                            : TvOp oop @ TvOp { OP_OFF vs 0 }
                            ( vec_push [TvOp] ops oop )
                            : b _ok ( tv_step_abs abs oop )
                        } {
                            ? >= ( tv_ss_grp abs vs ) 0 {
                                ? ( tv_has_other_grp abs vs ( tv_ss_grp abs vs ) ) {
                                    : TvOp oop @ TvOp { OP_OFF vs 0 }
                                    ( vec_push [TvOp] ops oop )
                                    : b _ok ( tv_step_abs abs oop )
                                } {}
                            } {}
                        }
                        = vs + vs 1
                    }
                    ? ! ( tv_ret_ok abs ) {
                        // Check if any leaking alloca had unk_src / maybe_early / mem_forget
                        // (but a value that a call through a value was handed: that
                        // one has no answer, and says nothing of another that leaks)
                        : ~ i si 0
                        ~ < si n_alloca {
                            ? & & >= ( tv_ss_grp abs si ) 0 ! ( vec_at [b] . abs hv si ) | | ( vec_at [b] . meta slot_unk si ) ( vec_at [b] . meta slot_mearly si ) has_forget {
                                ^ ( __tv_res_unsup fname `value leaks at return (untracked source / possible clone / mem_forget)` )
                            } {}
                            = si + si 1
                        }
                        // …or a register loaded from such a slot holds it
                        : ~ i vsi n_alloca
                        ~ < vsi ( vec_len [i] . abs sk ) {
                            ? & >= ( tv_ss_grp abs vsi ) 0 ! ( vec_at [b] . abs hv vsi ) {
                                : String vsk ( string_new )
                                ( string_push_int vsk vsi )
                                : i vfrom ( ll_map_get vload_src ( string_data vsk ) )
                                // (recorded when the load read an untracked source or a
                                // possible clone: what the register holds, whatever
                                // its source slot was given since)
                                ? >= vfrom 0 {
                                    ^ ( __tv_res_unsup fname `value leaks at return (untracked source / possible clone, held by a register)` )
                                } {}
                            } {}
                            = vsi + vsi 1
                        }
                        ? has_forget {
                            ^ ( __tv_res_unsup fname `value leaks at return in a function that calls mem_forget` )
                        } {}
                        // (AGORA-1637, AGORA-1840) what is left is handed to a call
                        // through a value (a method of a `dyn`, a closure): no
                        // summary says the callee takes it over
                        ? ( __tv_only_value_args abs ) {
                            // (…known once every path has been read: one that
                            // hands over nothing leaks)
                            ? == 0 ( string_len lax_val ) { = lax_val ( string_from `a value given away in a call through a value, which no summary names` ) } {}
                        } {
                            ^ ( __tv_res_mis_at fname `value leaks or remains journaled at return` cur ops blk_ops blk_succs blk_is_ret T prot_s prot_b . ctx want_ref ) }
                    } {}
                    ? not_lent { ^ ( __tv_res_unsup fname `returns a value other than a block its summary says the result lends` ) } {}
                    = is_ret T
                    = term_hit T
                    = handled T
                } {}
            } {}
            // (a slot emptied by a hand-over not yet made: the edge would carry
            // the owner without the null fact - refused, AGORA-1206)
            ? & & ! handled == lk 6 > ( map_len [String i] raw_pend ) 0 {
                ^ ( __tv_res_unsup fname `a branch between a raw text hand-over and its call` )
            } {}
            ? & ! handled == lk 6 {
                : LlBrCond bc ( ll_br_cond ls )
                ? . bc ok {
                    : s cs ( string_data . bc cond )
                    : ~ i cv -1
                    ? | != 0 ( nurl_str_eq cs `true` ) != 0 ( nurl_str_eq cs `1` ) { = cv 1 } {
                        ? | != 0 ( nurl_str_eq cs `false` ) != 0 ( nurl_str_eq cs `0` ) { = cv 0 } {
                            = cv ( ll_map_get . meta reg_bool cs )
                        }
                    }
                    : i ti ( ll_map_get lab_idx ( string_data . bc t_lab ) )
                    : i ei ( ll_map_get lab_idx ( string_data . bc e_lab ) )
                    ? | < ti 0 < ei 0 {
                        ^ ( __tv_res_unsup fname `a branch to a label that is not read` )
                    } {}
                    // (AGORA-1280) a join's phi reached over a conditional
                    // edge: the move would be on one edge only
                    : ~ i cq ? has_jphi 0 ( vec_len [String] phi_reg )
                    ~ < cq ( vec_len [String] phi_reg ) {
                        : s cd ( string_data ( vec_at [String] phi_dst cq ) )
                        ? & & == ( vec_at [i] phi_pred cq ) cur > ( nurl_str_len cd ) 0 == ( ll_map_get jphi cd ) 1 {
                            ^ ( __tv_res_unsup fname `a join's phi reached over a conditional branch` )
                        } {}
                        = cq + cq 1
                    }
                    ? != cv 0 { ( vec_push [i] out_succs ti ) } {}
                    ? != cv 1 { ( vec_push [i] out_succs ei ) } {}
                    = term_hit T
                    = handled T
                } {}
            } {}
            ? & ! handled == lk 6 {
                ?? ( ll_br ls ) {
                    T bl → {
                        : i ti ( ll_map_get lab_idx ( string_data bl ) )
                        ? < ti 0 {
                            ^ ( __tv_res_unsup fname `a branch to a label that is not read` )
                        } {}
                        // (AGORA-1280) the edge into a join nurlc notes: the
                        // value this block hands the join's `phi` moves into
                        // the join's slot, as each arm's assignment does
                        : ~ i jq ? has_jphi 0 ( vec_len [String] phi_reg )
                        ~ < jq ( vec_len [String] phi_reg ) {
                            : s jd ( string_data ( vec_at [String] phi_dst jq ) )
                            ? & & == ( vec_at [i] phi_pred jq ) cur > ( nurl_str_len jd ) 0 == ( ll_map_get jphi jd ) 1 {
                                : s jr ( string_data ( vec_at [String] phi_reg jq ) )
                                : ~ i js ( ll_map_get . meta reg_slot jr )
                                ? < js 0 { = js ( __tv_tmp_slot ctx pinfo vslot_map total_slots tmp_alias tmp_src tmp_roots abs ops meta jr ) } {}
                                ? < js 0 {
                                    ^ ( __tv_res_unsup fname `a value a join's phi takes that the walk does not track` )
                                } {}
                                : i jp ( __tv_get_vslot vslot_map total_slots jd abs )
                                : TvOp jcop @ TvOp { OP_COPY jp js }
                                ( vec_push [TvOp] ops jcop )
                                ? ! ( tv_step_abs abs jcop ) {
                                    ^ ( __tv_res_mis_at fname `a join's value moved from a value released or handed on` cur ops blk_ops blk_succs blk_is_ret F prot_s prot_b . ctx want_ref )
                                } {}
                                : TvOp joop @ TvOp { OP_OFF js 0 }
                                ( vec_push [TvOp] ops joop )
                                : b _jo ( tv_step_abs abs joop )
                                ( __tv_moved_to meta js jp )
                            } {}
                            = jq + jq 1
                        }
                        ( vec_push [i] out_succs ti )
                        = term_hit T
                        = handled T
                    }
                    F → {}
                }
            } {}
            ? & ! handled == lk 6 {
                ? || ( string_starts_with l `  unreachable` ) ( string_starts_with ( string_trim l ) `unreachable` ) {
                    = is_ret F
                    = term_hit T
                    = handled T
                } {}
            } {}

            // (AGORA-1280) a join nurlc notes: its `phi` names the join's slot,
            // which every edge into it moved its value into
            ? & & has_jphi ! handled ( string_contains l ` = phi ` ) {
                : ( Slice u ) jlt ( slice_of_str ls )
                : ~ i jrs 0
                : String jlhs ?? ( ll_lhs_reg jlt jrs ) { T r → r F → ( string_new ) }
                : ~ b jown F
                : ~ i jx 0
                ~ < jx ( vec_len [String] phi_dst ) {
                    ? ( string_eq ( vec_at [String] phi_dst jx ) jlhs ) { = jown T } {}
                    = jx + jx 1
                }
                ? & & jown > ( string_len jlhs ) 0 == ( ll_map_get jphi ( string_data jlhs ) ) 1 {
                    : i jp ( __tv_get_vslot vslot_map total_slots ( string_data jlhs ) abs )
                    ( ll_map_set . meta reg_slot ( string_data jlhs ) jp )
                    = handled T
                } {}
            } {}

            // 12d. (AGORA-1608) a length or an element's address read out of a
            // value taken up at its call (__tv_eager_use): a read of it
            ? & & ! handled > ( map_len [String i] eager ) 0 >= ( nurl_str_find ls ` = extractvalue ` ) 0 {
                : ( Vec String ) erg ( vec_new [String] )
                ( ll_find_regs ls erg )
                // (the last: a type's name reads as a register does)
                : i nerg ( vec_len [String] erg )
                ? & > nerg 1 ( ll_map_has eager ( string_data ( vec_at [String] erg - nerg 1 ) ) ) {
                    ? & ! ( __tv_use_read abs ops meta pinfo ( string_data ( vec_at [String] erg - nerg 1 ) ) ) == 0 ( string_len lax_mis ) {
                        ^ ( __tv_res_unsup fname `a value used after it may have been released or handed on` )
                    } {}
                    = handled T
                } {}
            } {}

            // 13. Catch-all: an owed value used in an unhandled instruction -> unsupported
            ? ! handled {
                : ( Slice u ) lt ( slice_of_str ls )
                : i rp0 ( ll_rhs_pos lt )
                : i rhs_st ? < rp0 0 0 rp0
                : b joins ( ll_at lt ( ll_skip_ws lt rhs_st ( slice_len [u] lt ) ) `phi ` )
                ( vec_clear [String] rgs )
                ( ll_find_regs_from lt rhs_st rgs )
                : i nrg ( vec_len [String] rgs )
                : ~ i ri 0
                ~ < ri nrg {
                    : s rn ( string_data ( vec_at [String] rgs ri ) )
                    : i vs ( ll_map_get . meta reg_slot rn )
                    ? & >= vs 0 & >= ( tv_ss_grp abs vs ) 0 ! ( tv_has_other_grp abs vs ( tv_ss_grp abs vs ) ) {
                        ^ ( __tv_res_unsup fname `a cleared value used where its hand-on is not read` )
                    } {}
                    // A phi forwarding a tracked value: its result would be one
                    // more name of the block that the model does not follow.
                    ? & | | >= vs 0 ( ll_map_has . meta agg_of rn ) ( ll_map_has . pinfo mv_n rn ) joins {
                        ^ ( __tv_res_unsup fname `a tracked value forwarded through a phi` )
                    } {}
                    ? ! joins {
                        ? & ! ( __tv_use_read abs ops meta pinfo rn ) == 0 ( string_len lax_mis ) {
                            ^ ( __tv_res_unsup fname `a value used after it may have been released or handed on` )
                        } {}
                    } {}
                    = ri + ri 1
                }
            } {}

            = k + k 1
        }
        // Every block ends in a terminator the walk read (`ret`, `br`,
        // `unreachable`), and nothing follows it: a block whose edges are not
        // read would be a dead end in the model and hide its paths.
        ? ! term_hit {
            ^ ( __tv_res_unsup fname `a block whose terminator is not read` )
        } {}
        ? < k nl {
            ^ ( __tv_res_unsup fname `an instruction after a block's terminator` )
        } {}

        // Flush any deferred flag clears still pending at block end (no move-load arrived!)
        : ~ i di_e 0
        ~ < di_e n_alloca {
            ? ( vec_at [b] def_off di_e ) {
                ( vec_set [b] def_off di_e F )
                : TvOp oop_e @ TvOp { OP_OFF di_e 0 }
                ( vec_push [TvOp] ops oop_e )
                ? ! ( tv_step_abs abs oop_e ) {
                    ? | | ( vec_at [b] . meta slot_unk di_e ) ( vec_at [b] . meta slot_mearly di_e ) has_forget {
                        ^ ( __tv_res_unsup fname `flag cleared with value handed nowhere` )
                    } {}
                    ( __tv_soft_off abs ops lax_mis lax_val )
                } {}
            } {}
            = di_e + di_e 1
        }

        // (AGORA-1969) a value of the function's own put in a slot whose drop flag nothing
        // in the block set after it: whether anybody releases it is not said
        : ~ i poi 0
        ~ < poi ( vec_len [b] pend_own ) {
            ? & ( vec_at [b] pend_own poi ) & == ( vec_at [i] . meta pend_src poi ) -1 ! | ( vec_at [b] slot_uncond poi ) ( vec_at [b] slot_jonly poi ) {
                ^ ( __tv_res_unsup fname `a value of the function's own in a slot whose drop flag is not set` )
            } {}
            = poi + poi 1
        }

        // Before propagating to successors, clear dead virtual slots (`>= n_fixed`) not in `live_out[cur]`
        ? > ( vec_len [i] out_succs ) 0 {
            : i lob * cur lw
            : ( Vec String ) rks ( map_keys [String i] . meta reg_slot )
            : i nrk ( vec_len [String] rks )
            // the slots a register live out still holds (an alias of a dead
            // one: an element `extractvalue` named) are not cleared
            : ( Vec i ) live_vs ( vec_new [i] )
            : ~ i ri 0
            ~ < ri nrk {
                : s rn ( string_data ( vec_at [String] rks ri ) )
                ? ( __tv_live pinfo live_out lob rn ) { ( vec_push [i] live_vs ( ll_map_get . meta reg_slot rn ) ) } {}
                = ri + ri 1
            }
            // (AGORA-1126) nor those a view of several arguments live out
            // may be of (mv_n)
            ? > ( map_len [String i] . pinfo mv_n ) 0 {
                : ( Vec String ) mks ( map_keys [String i] . pinfo mv_n )
                : ~ i mq 0
                ~ < mq ( vec_len [String] mks ) {
                    : s mrn ( string_data ( vec_at [String] mks mq ) )
                    ? ( __tv_live pinfo live_out lob mrn ) {
                        : ~ i mz 0
                        ~ < mz ( ll_map_get . pinfo mv_n mrn ) {
                            : i mzs ( __tv_mv_slot pinfo mrn mz )
                            ? >= mzs 0 { ( vec_push [i] live_vs mzs ) } {}
                            = mz + mz 1
                        }
                    } {}
                    = mq + mq 1
                }
            } {}
            // (AGORA-1126) nor those a borrowed slot holds a view of
            // (bor_val): a load of the slot in a later block reads that value
            ? > ( map_len [String i] . meta bor_val ) 0 {
                : ( Vec String ) bks ( map_keys [String i] . meta bor_val )
                : ~ i bi 0
                ~ < bi ( vec_len [String] bks ) {
                    : i bvs ( ll_map_get . meta bor_val ( string_data ( vec_at [String] bks bi ) ) )
                    ? >= bvs 0 { ( vec_push [i] live_vs bvs ) } {}
                    = bi + bi 1
                }
            } {}
            // (AGORA-1969) nor those a slot with its flag down was given a view of
            ? > ( map_len [String i] links ) 0 {
                : ( Vec String ) lks ( map_keys [String i] links )
                : ~ i li 0
                ~ < li ( vec_len [String] lks ) { ( vec_push [i] live_vs ( ll_map_get links ( string_data ( vec_at [String] lks li ) ) ) ) = li + li 1 }
            } {}
            // (AGORA-1209) nor those a non-escaping shuttle holds
            // (shuttle_val): a load of the shuttle in a later block aliases that owner
            ? > ( map_len [String i] . meta shuttle_val ) 0 {
                : ( Vec String ) shks ( map_keys [String i] . meta shuttle_val )
                : ~ i shi 0
                ~ < shi ( vec_len [String] shks ) {
                    : i shvs ( ll_map_get . meta shuttle_val ( string_data ( vec_at [String] shks shi ) ) )
                    ? & >= shvs 0 != shvs TV_SH_NULL { ( vec_push [i] live_vs shvs ) } {}
                    = shi + shi 1
                }
            } {}
            // (AGORA-1943) a view of a field that is read no more names nothing
            ? > ( map_len [String i] fld_vw ) 0 {
                : ( Vec String ) fks ( map_keys [String i] fld_vw )
                : ~ i fq 0
                ~ < fq ( vec_len [String] fks ) {
                    : s frn ( string_data ( vec_at [String] fks fq ) )
                    : i fvs ( ll_map_get fld_vw frn )
                    ? & & & ! ( __tv_live pinfo live_out lob frn ) ! ( tv_vec_has_i live_vs fvs ) != ( vec_at [i] . abs sk fvs ) SS_EMPTY != ( vec_at [i] . abs sk fvs ) SS_CLEARED {
                        : TvOp fop @ TvOp { OP_OFF fvs 0 }
                        ( vec_push [TvOp] ops fop )
                        ? ! ( tv_step_abs abs fop ) { ( __tv_soft_last abs ops lax_mis `value leaks when its register goes dead` ) } {}
                    } {}
                    = fq + fq 1
                }
            } {}
            = ri 0
            ~ < ri nrk {
                : s rn ( string_data ( vec_at [String] rks ri ) )
                : i vs ( ll_map_get . meta reg_slot rn )
                // (AGORA-1608: a value taken up at its call and owned still
                // stays owed: the return that is reached without letting go of
                // it is where it leaks, or the call that makes it again. A path
                // that ends in a panic reaches neither: what a `recover` frees
                // is the journal's to answer.)
                : b eowed & & > ( map_len [String i] eager ) 0 ( ll_map_has eager rn ) & >= vs n_fixed >= ( tv_ss_grp abs vs ) 0
                ? & eowed ! ( __tv_live pinfo live_out lob rn ) { ( ll_map_del . meta reg_slot rn ) } {}
                ? & & >= vs n_fixed ! eowed ! ( __tv_live pinfo live_out lob rn ) {
                    ? & ! ( __tv_slot_in_live_agg meta vs pinfo live_out lob ) ! ( tv_vec_has_i live_vs vs ) {
                        : i sk ( vec_at [i] . abs sk vs )
                        ? & != sk SS_EMPTY != sk SS_CLEARED {
                            : TvOp oop @ TvOp { OP_OFF vs 0 }
                            ( vec_push [TvOp] ops oop )
                            ? ! ( tv_step_abs abs oop ) {
                                ? has_forget {
                                    ^ ( __tv_res_unsup fname `cleared value goes dead without hand-on in mem_forget fn` )
                                } {}
                                ? ( vec_at [b] . abs hv vs ) {
                                    ( __tv_soft_last abs ops lax_val `a value given away in a call through a value, which no summary names` )
                                } { ( __tv_soft_last abs ops lax_mis `value leaks when its register goes dead` ) }
                            } {}
                        } {}
                        // dead from here on (SSA: not live out, so never read
                        // again): the entry goes, and the maps every later visit
                        // copies stay small. Where it pointed stays known, once
                        // for the function (a register names one slot on every
                        // path): a pointer derived from it still derives from
                        // tracked memory (the raw-memory guard's walk)
                        ( ll_map_set dead_slot rn vs )
                        ( ll_map_del . meta reg_slot rn )
                    } {}
                } {}
                = ri + ri 1
            }
        } {}

        // (AGORA-1258) a slot with no drop flag whose value was handed on
        // (released by its hand-over) owns it no more: its flag goes off, as
        // nurlc clears a flagged slot's, so the paths into a join agree on it
        // (nothing releases such a slot: its flag only shapes the abstract
        // state)
        ? & > ( vec_len [i] out_succs ) 0 > ( map_len [String i] fl_slots ) 0 {
            : ~ i fj 0
            ~ < fj n_alloca {
                ? ( ll_map_has fl_slots ( string_data ( vec_at [String] slot_names fj ) ) ) {
                    ? == ( vec_at [i] . abs sk fj ) SS_REL {
                        : TvOp foop @ TvOp { OP_OFF fj 0 }
                        ( vec_push [TvOp] ops foop )
                        ? ! ( tv_step_abs abs foop ) {
                            ( __tv_soft_last abs ops lax_mis `a slot with no drop flag cleared while it owned its value` )
                        } {}
                    } {}
                } {}
                = fj + fj 1
            }
        } {}

        // A struct that shows a raw text (`raw_vw`) handed on: who takes it may
        // keep it past the text.
        ? > ( map_len [String i] vw_name ) 0 {
            : ( Vec String ) vks ( map_keys [String i] vw_name )
            : i nvk ( vec_len [String] vks )
            : i nvo ( vec_len [TvOp] ops )
            : ~ i vo 0
            ~ < vo nvo {
                : TvOp vop ( vec_at [TvOp] ops vo )
                ? == . vop kind OP_SINK {
                    : ~ i vk 0
                    ~ < vk nvk {
                        : s vn ( string_data ( vec_at [String] vks vk ) )
                        ? | == . vop a ( ll_map_get slot_idx vn ) == . vop a ( ll_map_get vslot_map vn ) {
                            ^ ( __tv_res_unsup fname `a struct that shows a raw text handed on` )
                        } {}
                        = vk + vk 1
                    }
                } {}
                = vo + vo 1
            }
        } {}

        // Save block lowering
        ( vec_set [( Vec TvOp )] blk_ops cur ops )
        ( vec_set [b] blk_is_ret cur is_ret )
        ( vec_set [( Vec i )] blk_hand cur hands )

        // (AGORA-1126) a block that gave a register a slot it may be a view
        // of has every block lowered before lowered again: one that reads
        // the register read it through fewer, and may lie past blocks whose
        // state does not change. A block queued already is not queued twice,
        // and the lowering is not counted as a visit of a loop: the slots
        // only grow, so these lowerings are bounded on their own. A function
        // with no view of several never grows the set and lowers each block
        // as before
        ? != mv_before ( map_len [String i] . pinfo mv_slot ) {
            : ~ i wb 0
            ~ < wb nb {
                ? & & ( vec_at [b] visited wb ) != wb cur ! ( tv_vec_has_i work wb ) {
                    ( vec_set [i] visit_cnt wb - ( vec_at [i] visit_cnt wb ) 1 )
                    ( vec_push [i] work wb )
                } {}
                = wb + wb 1
            }
        } {}

        // Propagate to successors
        : i ns ( vec_len [i] out_succs )
        // (the last one, where nothing has reached it yet, takes the state over: the block
        // is done with it. The others get copies)
        : i last ? > ns 0 ( vec_at [i] out_succs - ns 1 ) -1
        : b takes & && > ns 0 ! ( vec_at [b] visited last ) | == ns 1 & == ns 2 != ( vec_at [i] out_succs 0 ) last
        : i n_copy ? takes - ns 1 ns
        : ~ i si 0
        ~ < si n_copy {
            : i tgt ( vec_at [i] out_succs si )
            ? ! ( vec_at [b] visited tgt ) {
                ( vec_set [b] visited tgt T )
                ( vec_set [TvAbs] invs tgt ( tv_abs_clone abs ) )
                ( vec_set [i] meta_at tgt ( vec_len [TvMeta] metas ) )
                ( vec_push [TvMeta] metas ( __tv_meta_clone meta ) )
                ( vec_push [i] work tgt )
            } {
                : TvAbs old_inv ( vec_at [TvAbs] invs tgt )
                ( tv_abs_pad old_inv total_slots )
                : TvAbs post_c ( tv_abs_clone abs )
                ( tv_abs_pad post_c total_slots )
                : b sub ( tv_sub_abs post_c old_inv )
                : b bsame ( __tv_bor_same ( vec_at [TvMeta] metas ( vec_at [i] meta_at tgt ) ) meta )
                : b mchg ( __tv_meta_join ( vec_at [TvMeta] metas ( vec_at [i] meta_at tgt ) ) meta )
                ? ! sub {
                    ?? ( tv_join_abs old_inv post_c ) {
                        T joined → {
                            ( vec_set [TvAbs] invs tgt joined )
                            ( vec_push [i] work tgt )
                        }
                        F → {
                            // Record incompatible incoming state to probe for real mismatch once CFG ops are lowered
                            ( vec_push [i] fail_tgt tgt )
                            ( vec_push [TvAbs] fail_abs post_c )
                            ? ! bsame { = fail_bor T } {}
                        }
                    }
                } {
                    // (AGORA-1269) a changed parameter's mark the
                    // successor's state lacks: kept, and the block walked again
                    : b cadd | ( tv_abs_mark_chg old_inv post_c ) ( tv_abs_hand_join old_inv post_c )
                    ? cadd { ( vec_set [TvAbs] invs tgt old_inv ) } {}
                    ? | mchg cadd { ( vec_push [i] work tgt ) } {}
                }
            }
            = si + si 1
        }
        ? takes {
            ( vec_set [b] visited last T )
            ( vec_set [TvAbs] invs last abs )
            ( vec_set [i] meta_at last ( vec_len [TvMeta] metas ) )
            ( vec_push [TvMeta] metas meta )
            ( vec_push [i] work last )
        } {}
        ( vec_set [( Vec i )] blk_succs cur out_succs )
    }

    // If any join failed to merge, probe the incompatible incoming state(s) forward through the
    // lowered CFG ops: if a real double-free/UAF/leak occurs, report mismatch; else unsupported.
    : i nfail ( vec_len [i] fail_tgt )
    ? & > nfail 0 fail_bor {
        ^ ( __tv_res_unsup fname `a join whose paths give a borrowed slot views of different blocks, with drop states the model cannot join` )
    } {}
    ? > nfail 0 {
        : ~ i fi0 0
        ~ < fi0 nfail {
            : ( Vec i ) pb ( vec_new [i] )
            : ( Vec TvAbs ) pa ( vec_new [TvAbs] )
            ( vec_push [i] pb ( vec_at [i] fail_tgt fi0 ) )
            ( vec_push [TvAbs] pa ( tv_abs_clone ( vec_at [TvAbs] fail_abs fi0 ) ) )
            : ~ i steps 0
            ~ & > ( vec_len [i] pb ) 0 < steps 64 {
                = steps + steps 1
                : i pcur ?? ( vec_pop [i] pb ) { T x → x F → -1 }
                : ~ TvAbs pabs ?? ( vec_pop [TvAbs] pa ) { T x → x F → ( tv_abs_init total_slots ) }
                ( tv_abs_pad pabs total_slots )
                : ( Vec i ) phs ( vec_at [( Vec i )] blk_hand pcur )
                : ( Vec TvOp ) pops ( vec_at [( Vec TvOp )] blk_ops pcur )
                : i npo ( vec_len [TvOp] pops )
                : ~ i poi 0
                ~ < poi npo {
                    ( __tv_hand_noted pabs phs poi )
                    ? ! ( tv_step_abs pabs ( vec_at [TvOp] pops poi ) ) {
                        ^ ( __tv_res_mis_at fname `double-free, use-after-free, or leak along branch into join` -1 ( vec_new [TvOp] ) blk_ops blk_succs blk_is_ret F prot_s prot_b . ctx want_ref )
                    } {}
                    = poi + poi 1
                }
                ( __tv_hand_noted pabs phs npo )
                : ( Vec i ) psc ( vec_at [( Vec i )] blk_succs pcur )
                : i nps ( vec_len [i] psc )
                ? == nps 0 {
                    ? & & ( vec_at [b] blk_is_ret pcur ) ! ( tv_ret_ok pabs ) ! ( __tv_only_value_args pabs ) {
                        ^ ( __tv_res_mis_at fname `value leaks or remains journaled at return along branch` -1 ( vec_new [TvOp] ) blk_ops blk_succs blk_is_ret F prot_s prot_b . ctx want_ref )
                    } {}
                } {
                    : ~ i psi 0
                    ~ < psi nps {
                        ( vec_push [i] pb ( vec_at [i] psc psi ) )
                        ( vec_push [TvAbs] pa ( tv_abs_clone pabs ) )
                        = psi + psi 1
                    }
                }
            }
            = fi0 + fi0 1
        }
        ^ ( __tv_res_unsup fname `incompatible drop states at control-flow join` )
    } {}

    // A temporary the core IR never moves: its slot is a protection.
    ? & > ( string_len treg ) 0 ( ll_map_has vslot_map ( string_data treg ) ) {
        ( __tv_soft_prot lax_mis `` prot_s prot_b ( ll_map_get vslot_map ( string_data treg ) ) ( vec_new [i] ) )
    } {}
    // A soft refusal: the graph is read whole; it is the mismatch's.
    ? > ( string_len lax_mis ) 0 {
        ^ ( __tv_res_mis_at fname ( string_data lax_mis ) -1 ( vec_new [TvOp] ) blk_ops blk_succs blk_is_ret F prot_s prot_b . ctx want_ref )
    } {}
    ? loose_new { ^ ( __tv_res_unsup fname `a literal of new values, one held by no slot, at a panicking call` ) } {}
    ? > ( string_len lax_val ) 0 { ^ ( __tv_res_unsup fname ( string_data lax_val ) ) } {}

    // Compact reachable blocks into `0 .. n_reach - 1` and pad all `invs` to `total_slots`
    : ( Vec i ) remap ( vec_new [i] )
    : ~ i n_reach 0
    = bi 0
    ~ < bi nb {
        ? ( vec_at [b] visited bi ) {
            ( vec_push [i] remap n_reach )
            = n_reach + n_reach 1
        } {
            ( vec_push [i] remap -1 )
        }
        = bi + bi 1
    }
    : ( Vec TvBlock ) final_cfg ( vec_new [TvBlock] )
    : ( Vec TvAbs ) final_invs ( vec_new [TvAbs] )
    = bi 0
    ~ < bi nb {
        ? ( vec_at [b] visited bi ) {
            : TvAbs inv_c ( tv_abs_clone ( vec_at [TvAbs] invs bi ) )
            ( tv_abs_pad inv_c total_slots )
            : ( Vec i ) raw_sc ( vec_at [( Vec i )] blk_succs bi )
            : ( Vec i ) mapped_sc ( vec_new [i] )
            : i ns ( vec_len [i] raw_sc )
            : ~ i si 0
            ~ < si ns {
                : i rj ( vec_at [i] remap ( vec_at [i] raw_sc si ) )
                ? >= rj 0 { ( vec_push [i] mapped_sc rj ) } {}
                = si + si 1
            }
            : ( Vec TvOp ) ops_c ( vec_new [TvOp] )
            : ( Vec TvOp ) raw_ops ( vec_at [( Vec TvOp )] blk_ops bi )
            : i no ( vec_len [TvOp] raw_ops )
            : ~ i oi 0
            ~ < oi no {
                : TvOp o ( vec_at [TvOp] raw_ops oi )
                ( vec_push [TvOp] ops_c @ TvOp { . o kind . o a . o b } )
                = oi + oi 1
            }
            ( vec_push [TvBlock] final_cfg @ TvBlock { ops_c mapped_sc ( vec_at [b] blk_is_ret bi ) } )
            ( vec_push [TvAbs] final_invs inv_c )
        } {}
        = bi + bi 1
    }

    ? part_owned { ^ ( __tv_res_unsup fname `a part of another value in a slot that owns it` ) } {}

    // Self-check with exact Lean mirror `tv_check_cfg` (fail-closed!)
    ? ! ( tv_check_cfg total_slots final_cfg final_invs ) {
        ^ ( __tv_res_unsup fname `CFG invariant self-check did not close` )
    } {}

    // (AGORA-1100) what each slot is: the allocas, then the owning
    // parameters; the rest are registers, `r%rN` for one that is a
    // register's own (vslot_map), which nurlc's --slot-names may tie to a
    // core temporary (AGORA-1195)
    : ( Vec String ) skeys ( vec_new [String] )
    : ( Vec String ) regk ( vec_new [String] )
    : ~ i rki 0
    ~ < rki total_slots { ( vec_push [String] regk ( string_new ) ) = rki + rki 1 }
    : ( Vec String ) vks ( map_keys [String i] vslot_map )
    : ~ i vki 0
    ~ < vki ( vec_len [String] vks ) {
        : s vk ( string_data ( vec_at [String] vks vki ) )
        : i vx ( ll_map_get vslot_map vk )
        ? & >= vx n_fixed < vx total_slots {
            : String rk ( string_from `r` )
            ( string_push_str rk vk )
            ( vec_set [String] regk vx rk )
        } {}
        = vki + vki 1
    }
    // (AGORA-1259) the `ret`'s value, one virtual slot on every path
    ? & == 1 ( vec_len [i] res_slot ) >= ( vec_at [i] res_slot 0 ) n_fixed {
        ( vec_set [String] regk ( vec_at [i] res_slot 0 ) ( string_from `res` ) )
    } {}
    : ~ i ski 0
    ~ < ski total_slots {
        : String ky ( string_new )
        ? < ski n_alloca {
            ( string_push_char ky 97 )
            ( string_push_str ky ( string_data ( vec_at [String] slot_names ski ) ) )
        } {
            ? < ski n_fixed {
                : s ppn ( string_data ( vec_at [String] . f params ( vec_at [i] param_index - ski n_alloca ) ) )
                // (AGORA-1874: a capture by its place among them, `c<k>`)
                : i ecap ( ll_map_get env_caps ppn )
                ? > ecap 0 { ( string_push_char ky 99 ) ( string_push_int ky - ecap 1 ) } {
                    ( string_push_char ky 112 )
                    ( string_push_str ky ppn )
                }
            } { ( string_push_str ky ( string_data ( vec_at [String] regk ski ) ) ) }
        }
        ( vec_push [String] skeys ky )
        = ski + ski 1
    }
    ^ @ TvFnRes { ( string_from fname ) 0 ( string_new ) journal total_slots final_cfg final_invs ( vec_new [i] ) ( vec_new [( Vec i )] ) skeys }
}

// Check all functions in LLVM module `m` (or only functions in `only_fns` if non-empty).
// ── Clone helpers proved fresh (AGORA-1110) ──────────────────────────
//
// A clone helper nurlc emits (`__nurl_clone_T`) has no core-IR summary, so
// its result was no fresh value of the walk. Its name proves nothing (a
// module may define one as the identity): its body does. One block, one
// parameter `%v` of type T, and either
//  - a call of a function whose result is fresh, on `%v`, returned; or
//  - fields of `%v` extracted, each handed to a fresh clone (a helper proved
//    so, `nurl_vec_clone` of a control block), and the clone inserted back
//    at the same index of the value built so far, each index once; the
//    value returned, and every field not replaced holding scalars only (no
//    pointer: nothing owned or viewed is shared with `%v`).
// Anything else in the body (a load, a store, another call) proves nothing.
// The helpers are read to a fixpoint: a struct's clone calls its fields'.

// Is `ty` scalars only: integers and floats, and structs and arrays of them?
@ __tv_scalar_only LlMod m s ty i depth → b {
    ? > depth 16 { ^ F } {}
    : String t ( string_trim ( string_from ty ) )
    : s ts ( string_data t )
    ? ( __tv_is_scalar_ty ts ) { ^ T } {}
    ? ( string_starts_with t `%` ) {
        : i ti ( ll_map_get . m type_idx ts )
        ? < ti 0 { ^ F } {}
        ^ ( __tv_scalar_only m ( string_data ( vec_at [String] . m type_body ti ) ) + depth 1 )
    } {}
    // an array `[N x T]` or a vector `<N x T>`, spaces dropped as the parser
    // keeps a type (`[NxT]`): the count's digits, then `x`, then the element
    // type
    ? | & ( string_starts_with t `[` ) ( string_ends_with t `]` )
    & & ( string_starts_with t `<` ) ( string_ends_with t `>` ) ! ( string_starts_with t `<{` ) {
        : ( Slice u ) at ( slice_of_str ts )
        : i an - ( slice_len [u] at ) 1
        : ~ i k 1
        ~ & < k an ( ll_is_digit ( slice_byte at k ) ) { = k + k 1 }
        : i nd - k 1
        ~ & < k an == ( slice_byte at k ) 32 { = k + k 1 }
        ? | | == nd 0 >= k an != ( slice_byte at k ) 120 { ^ F } {}
        : String et ( string_substr t + k 1 - - an k 1 )
        ^ ( __tv_scalar_only m ( string_data et ) + depth 1 )
    } {}
    : ( Vec String ) fs ( __tv_struct_fields t )
    ? == 0 ( vec_len [String] fs ) { ^ F } {}
    : ~ i k 0
    ~ < k ( vec_len [String] fs ) {
        ? ! ( __tv_scalar_only m ( string_data ( vec_at [String] fs k ) ) + depth 1 ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

// The field types of a literal struct type `{ A, B }` (or `<{ … }>`); none
// for anything else.
@ __tv_struct_fields String t → ( Vec String ) {
    : ~ String b ( string_trim t )
    ? & ( string_starts_with b `<{` ) ( string_ends_with b `}>` ) { = b ( string_substr b 1 - ( string_len b ) 2 ) } {}
    ? ! & ( string_starts_with b `{` ) ( string_ends_with b `}` ) { ^ ( vec_new [String] ) } {}
    : String inner ( string_trim ( string_substr b 1 - ( string_len b ) 2 ) )
    ? == 0 ( string_len inner ) { ^ ( vec_new [String] ) } {}
    : ( Slice u ) it ( slice_of_str ( string_data inner ) )
    : ( Vec String ) raw ( ll_split_top it 0 ( slice_len [u] it ) )
    : ( Vec String ) out ( vec_new [String] )
    : ~ i k 0
    ~ < k ( vec_len [String] raw ) { ( vec_push [String] out ( string_trim ( vec_at [String] raw k ) ) ) = k + k 1 }
    ^ out
}

// A named type's field types (none if not a named struct).
@ __tv_named_fields LlMod m s ty → ( Vec String ) {
    : i ti ( ll_map_get . m type_idx ty )
    ? < ti 0 { ^ ( vec_new [String] ) } {}
    ^ ( __tv_struct_fields ( vec_at [String] . m type_body ti ) )
}

// `op T %base, …`'s parts after the opcode, split at top-level commas.
@ __tv_op_parts s rhs i skip → ( Vec String ) {
    : ( Slice u ) t ( slice_of_str rhs )
    : ( Vec String ) raw ( ll_split_top t skip ( slice_len [u] t ) )
    : ( Vec String ) out ( vec_new [String] )
    : ~ i k 0
    ~ < k ( vec_len [String] raw ) { ( vec_push [String] out ( string_trim ( vec_at [String] raw k ) ) ) = k + k 1 }
    ^ out
}

// (AGORA-1126) Is `reg` the result of a call whose summary lends its result
// whole on every call (`lend_whole`: tolean.nu's __lends_whole), each
// argument it lends one the function only names: a parameter it borrows,
// or a load of a slot of its own (a variable, not a temporary)? nurlc binds
// such a result as a view of those arguments, with no drop flag, and never
// releases it; A2 binds it as a borrow (`resOwn = false`, a slot
// `⟨false, _⟩`), which `D.Tie.FrameRel` relates to a slot whose flag is
// down, and whose scope end releases nothing (`D.Tie.tie_dropSlot`). A slot
// that only ever holds such a result is a view slot: the walk takes no
// release of it (an unconditional one is unsupported, a conditional one
// needs a flag), and a callee whose summary lends is proved to hand back
// only the borrowed block (the `ret` step). A temporary lent back whole is
// another matter (nurlc moves it into the result, which then owns it and
// has a flag), so an argument that is not a variable's answers no.
@ __tv_lent_call_view TvCtx ctx TvPtrInfo pi ( HashMap String i ) lent_params ( HashMap String i ) load_src_idx ( Vec String ) load_src_ptr s reg → b {
    ^ ( __tv_lent_call_bind ctx pi lent_params load_src_idx load_src_ptr reg F )
}

// (AGORA-1126) __tv_lent_call_view's test, for a call that lends one
// argument (`multi` F) or several (T: `pick a b`, a view of any one of
// them, mv_n). A slot that only ever holds either is a view slot.
@ __tv_lent_call_bind TvCtx ctx TvPtrInfo pi ( HashMap String i ) lent_params ( HashMap String i ) load_src_idx ( Vec String ) load_src_ptr s reg b multi → b {
    // (no function of the module lends whole: nothing to parse)
    ? == 0 ( map_len [String i] . ctx lend_whole ) { ^ F } {}
    : i di ( ll_map_get . pi def_idx reg )
    ? < di 0 { ^ F } {}
    : s rhs ( string_data ( vec_at [String] . pi def_rhs di ) )
    // (the name after the line's first `@`, read in place: a line that
    // names no function that lends whole is not parsed)
    ? ! ( __tv_names_lend_whole ctx rhs ) { ^ F } {}
    : LlCall dc ( ll_parse_call rhs )
    ? | | ! . dc is_call ! . dc has_callee ! ( string_starts_with . dc callee `@` ) { ^ F } {}
    : String cn ( string_substr . dc callee 1 - ( string_len . dc callee ) 1 )
    ? ! ( ll_map_has . ctx lend_whole ( string_data cn ) ) { ^ F } {}
    : i mk ( ll_map_get . ctx lend_of ( string_data cn ) )
    : i si ( ll_map_get . ctx sink_of ( string_data cn ) )
    ? | <= mk 0 < si 0 { ^ F } {}
    // (one argument lent: the view is of its block, which the walk follows
    // through that argument's slot; several: of any of theirs, each of
    // which a read must find alive - mv_n, and a borrowed slot holding it
    // keeps each as a candidate, bor_val -2)
    ? != multi != 0 & mk - mk 1 { ^ F } {}
    : i na ( vec_len [String] . dc arg_regs )
    ? | != na ( vec_at [i] . ctx sink_arity si ) >= na 62 { ^ F } {}
    // (no parameter past the call's arguments is lent)
    ? != 0 >> mk na { ^ F } {}
    : ( Vec i ) sk ( vec_at [( Vec i )] . ctx sink_idxs si )
    : ~ i k 0
    ~ < k na {
        ? != 0 & mk << 1 k {
            // (a lent argument the callee also takes is not lent)
            ? ( tv_vec_has_i sk k ) { ^ F } {}
            : s a ( string_data ( vec_at [String] . dc arg_regs k ) )
            ? ! ( ll_map_has lent_params a ) {
                : i lsi ( ll_map_get load_src_idx a )
                ? < lsi 0 { ^ F } {}
                // (AGORA-1962: a load of a local slot, or of a field of one)
                ? ! ( ll_map_has . pi local ( string_data ( __tv_local_base pi ( string_data ( vec_at [String] load_src_ptr lsi ) ) ) ) ) { ^ F } {}
            } {}
        } {}
        = k + k 1
    }
    ^ T
}

// (AGORA-1126) The arguments a call lends back whole when it lends more
// than one (`pick a b`): its result may be a view of any of them. None
// when the call is no such call; `` for one the walk cannot name (past 62
// arguments, or one the callee also takes).
@ __tv_lent_call_multi TvCtx ctx TvPtrInfo pi s reg → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    ? == 0 ( map_len [String i] . ctx lend_whole ) { ^ out } {}
    : i di ( ll_map_get . pi def_idx reg )
    ? < di 0 { ^ out } {}
    : s rhs ( string_data ( vec_at [String] . pi def_rhs di ) )
    ? ! ( __tv_names_lend_whole ctx rhs ) { ^ out } {}
    : LlCall dc ( ll_parse_call rhs )
    ? | | ! . dc is_call ! . dc has_callee ! ( string_starts_with . dc callee `@` ) { ^ out } {}
    : String cn ( string_substr . dc callee 1 - ( string_len . dc callee ) 1 )
    ? ! ( ll_map_has . ctx lend_whole ( string_data cn ) ) { ^ out } {}
    : i mk ( ll_map_get . ctx lend_of ( string_data cn ) )
    // (one lent, or none: __tv_lent_call_view's)
    ? | <= mk 0 == 0 & mk - mk 1 { ^ out } {}
    : i na ( vec_len [String] . dc arg_regs )
    ? | >= na 62 != 0 >> mk na { ( vec_push [String] out ( string_new ) ) ^ out } {}
    : i si ( ll_map_get . ctx sink_of ( string_data cn ) )
    : ~ i k 0
    ~ < k na {
        ? != 0 & mk << 1 k {
            ? & >= si 0 ( tv_vec_has_i ( vec_at [( Vec i )] . ctx sink_idxs si ) k ) {
                ( vec_push [String] out ( string_new ) )
            } {
                ( vec_push [String] out ( string_clone ( vec_at [String] . dc arg_regs k ) ) )
            }
        } {}
        = k + k 1
    }
    ^ out
}

// (AGORA-1637) The one argument the call that defines `reg` lends back whole
// on every call, and does not take over; `` for any other.
@ __tv_lent_whole_arg TvCtx ctx TvPtrInfo pi s reg → String {
    ? == 0 ( map_len [String i] . ctx lend_whole ) { ^ ( string_new ) } {}
    : i di ( ll_map_get . pi def_idx reg )
    ? < di 0 { ^ ( string_new ) } {}
    : s rhs ( string_data ( vec_at [String] . pi def_rhs di ) )
    ? ! ( __tv_names_lend_whole ctx rhs ) { ^ ( string_new ) } {}
    : LlCall dc ( ll_parse_call rhs )
    ? | | ! . dc is_call ! . dc has_callee ! ( string_starts_with . dc callee `@` ) { ^ ( string_new ) } {}
    : String cn ( string_substr . dc callee 1 - ( string_len . dc callee ) 1 )
    : i mk ( ll_map_get . ctx lend_of ( string_data cn ) )
    : i si ( ll_map_get . ctx sink_of ( string_data cn ) )
    : i na ( vec_len [String] . dc arg_regs )
    ? | | <= mk 0 != 0 & mk - mk 1 | < si 0 | >= na 62 != 0 >> mk na { ^ ( string_new ) } {}
    : ~ i k 0
    ~ == 0 & mk << 1 k { = k + k 1 }
    ? ( tv_vec_has_i ( vec_at [( Vec i )] . ctx sink_idxs si ) k ) { ^ ( string_new ) } {}
    ^ ( string_clone ( vec_at [String] . dc arg_regs k ) )
}

// (AGORA-1126) Does the first `@name` of LLVM text `rhs` (a call's
// callee) name a function that lends whole? Read with no copy but the
// name's; a `@"quoted"` name is read as it is written.
@ __tv_names_lend_whole TvCtx ctx s rhs → b {
    : ( Slice u ) t ( slice_of_str rhs )
    : i n ( slice_len [u] t )
    : ~ i a 0
    ~ & < a n != ( slice_byte t a ) 64 { = a + a 1 }
    ? >= a n { ^ F } {}
    : ~ i z + a 1
    ~ & < z n != ( slice_byte t z ) 40 { = z + z 1 }
    : String nm ( ll_cut t + a 1 - - z a 1 )
    ^ ( ll_map_has . ctx lend_whole ( string_data nm ) )
}

// (AGORA-1126) The one argument a call whose result is a view
// (__tv_lent_call_view) lends, `` when it lends more than one.
@ __tv_lent_call_arg TvCtx ctx TvPtrInfo pi ( HashMap String i ) lent_params ( HashMap String i ) load_src_idx ( Vec String ) load_src_ptr s reg → String {
    ? ! ( __tv_lent_call_view ctx pi lent_params load_src_idx load_src_ptr reg ) { ^ ( string_new ) } {}
    : LlCall dc ( ll_parse_call ( string_data ( vec_at [String] . pi def_rhs ( ll_map_get . pi def_idx reg ) ) ) )
    : String cn ( string_substr . dc callee 1 - ( string_len . dc callee ) 1 )
    : i mk ( ll_map_get . ctx lend_of ( string_data cn ) )
    // (a power of two: exactly one parameter lent)
    ? != 0 & mk - mk 1 { ^ ( string_new ) } {}
    : ~ i k 0
    ~ == 0 & mk << 1 k { = k + k 1 }
    ^ ( string_clone ( vec_at [String] . dc arg_regs k ) )
}

// (AGORA-1110) Does a call of `cn` hand back a fresh value of its own, not
// its argument 0 or a part of it? A clone helper proved from its body does
// (it borrows the argument); else a function whose summary calls its result
// fresh, that lends the result out of no parameter (`lkind`) on any call
// (`retdyn`: on some) and takes argument 0 neither as a `sink` nor to keep.
// A fresh result alone is not enough: a `sink` identity's is its argument,
// as is a forwarder's.
@ __tv_fresh_of_arg0 TvCtx ctx s cn → b {
    ? ( ll_map_has . ctx clone_ok cn ) { ^ T } {}
    ? ! ( ll_map_has . ctx ret_fresh cn ) { ^ F } {}
    ? | ( ll_map_has . ctx lend_of cn ) ( ll_map_has . ctx ret_dyn cn ) { ^ F } {}
    : i si ( ll_map_get . ctx sink_of cn )
    ? < si 0 { ^ F } {}
    ^ ! ( tv_vec_has_i ( vec_at [( Vec i )] . ctx sink_idxs si ) 0 )
}

// (AGORA-1110) An element cloner `nurl_vec_clone` runs on each element in
// place (`__nurl_cloneptr_T`): its one block casts the element's pointer to
// `T*`, loads it, hands it to a clone of T proved fresh (__tv_fresh_of_arg0)
// and stores the clone back over it. `elty` is the element type the call's
// size names; `fidx` the module's functions by name.
@ __tv_cloneptr_ok LlMod m TvCtx ctx ( HashMap String i ) fidx s fname s elty → b {
    : i fi ( ll_map_get fidx fname )
    ? < fi 0 { ^ F } {}
    : LlFn f ( vec_at [LlFn] . m fns fi )
    ? ! ( __tv_cloneptr_form f m ) { ^ F } {}
    // (of elements of the type the call names)
    : String cast ( tv_no_blanks ( string_data ( vec_at [String] . ( vec_at [LlBlock] . f blocks 0 ) lines 0 ) ) )
    : String want ( tv_no_blanks ( string_data ( __tv_cn_cat3 `%t = bitcast i8* %p to ` elty `*` ) ) )
    ^ && ( string_eq cast want ) ( __tv_fresh_of_arg0 ctx ( string_data ( __tv_cn_cat3 `__nurl_clone_` ( nurl_str_slice fname 16 - ( nurl_str_len fname ) 16 ) `` ) ) )
}

// (AGORA-2055) Is `rhs`, of a clone helper, a line that puts a copy just made, one of `made`, in
// a slot of the panic journal, or takes it out: the slot (`slots`) or its flag, a store of the copy
// in one, `true` in the other, the registration or its end?
@ __tv_clone_held_line String lhs String rhs ( Vec String ) made inout ( Vec String ) slots → b {
    ? > ( string_len lhs ) 0 {
        ? ! ( string_starts_with rhs `alloca ` ) { ^ F } {}
        ( vec_push [String] slots ( string_clone lhs ) )
        ^ T
    } {}
    ? ( string_starts_with rhs `store ` ) {
        : LlStore st ( ll_parse_store ( string_data rhs ) )
        ^ && && == . st status 1 ( tv_vec_has_s slots ( string_data . st ptr ) ) || ( nc_is . st val `true` ) ( tv_vec_has_s made ( string_data . st val ) )
    } {}
    ? ! ( string_starts_with rhs `call void @nurl_journal_` ) { ^ F } {}
    : LlCall c ( ll_parse_call ( string_data rhs ) )
    ^ && && | ( nc_is . c callee `@nurl_journal_push_drop2` ) ( nc_is . c callee `@nurl_journal_forget_slot` ) > ( vec_len [String] . c raw_args ) 0 ( tv_vec_has_s slots ( string_data ( ll_last_word ( string_data ( string_trim ( vec_at [String] . c raw_args 0 ) ) ) ) ) )
}

// The field of the value (`flds`) that the register `reg` is, taken out of it (`ext`), where that
// is a closure; -1 for any other.
@ __tv_clo_field ( Vec String ) flds ( HashMap String i ) ext s reg → i {
    ? ! ( ll_map_has ext reg ) { ^ -1 } {}
    : i k ( ll_map_get ext reg )
    ? || < k 0 >= k ( vec_len [String] flds ) { ^ -1 } {}
    ^ ? ( _tg_is_closure ( string_data ( tg_norm ( string_data ( vec_at [String] flds k ) ) ) ) ) k -1
}

// (AGORA-2051) Is a field of type `ft`, of a struct `ty`, a text that the struct views and has no
// part in: an `s`, whose type says nobody is to release it, in a struct with no destructor of the
// program's own, which could? A copy has the same view, of what neither of the two owns.
@ __tv_text_view TvCtx ctx String ty String ft → b {
    : String t ( tg_norm ( string_data ty ) )
    ^ && && ( nc_is ( string_trim ft ) `i8*` ) ( ll_map_has . ctx part_ix ( string_data t ) ) ! ( tg_has_method ctx ( tg_mangle ( string_data t ) ) )
}

@ __tv_clone_blk LlMod m TvCtx ctx ( HashMap String i ) fidx LlFn f LlBlock blk i skip → b {
    : String v ( string_clone ( vec_at [String] . f params 0 ) )
    : String ty ( string_trim ( vec_at [String] . f ptypes 0 ) )
    // (a closure is its code, which nobody owns, and its environment)
    : b clo ( _tg_is_closure ( string_data ( tg_norm ( string_data ty ) ) ) )
    : ( Vec String ) flds ? || clo >= skip 0 ( __tv_struct_fields ty ) ( __tv_named_fields m ( string_data ty ) )
    // (AGORA-2051: of a closure in a field, the environment taken out and the copy of it made,
    // by the register of the closure: `envs` and `envc` give the field)
    : ( HashMap String i ) envs ( map_new [String i] )
    : ( HashMap String i ) envc ( map_new [String i] )
    : ( HashMap String i ) ext ( map_new [String i] )
    : ( HashMap String i ) frs ( map_new [String i] )
    // (the results of a fresh clone of the whole value: a map of their own,
    // since a field's index may be 0 and ll_map_has reads only >= 0)
    : ( HashMap String i ) whole ( map_new [String i] )
    // (every fresh result made, and how often it reaches the value handed
    // back: each must, exactly once, or it leaks or is owned twice)
    : ( Vec String ) made ( vec_new [String] )
    : ( HashMap String i ) uses ( map_new [String i] )
    // (a size `ptrtoint (getelementptr T, T* null, i32 1)`: the value -> T)
    : ( HashMap String i ) szn ( map_new [String i] )
    : ( Vec String ) szt ( vec_new [String] )
    : ~ String cur ( string_clone v )
    : ( Vec i ) done ( vec_new [i] )
    : ~ ( Vec String ) slots ( vec_new [String] )
    : i nl ( vec_len [String] . blk lines )
    : ~ i li 0
    ~ < li nl {
        : String ln ( string_trim ( vec_at [String] . blk lines li ) )
        : ( Slice u ) lt ( slice_of_str ( string_data ln ) )
        : ~ i rs 0
        : ~ String lhs ( string_new )
        ?? ( ll_lhs_reg lt rs ) {
            T r → { = lhs r }
            F → { = rs 0 }
        }
        : String rhs ( string_trim ( string_substr ln rs - ( string_len ln ) rs ) )
        // (a copy put in the panic journal meanwhile, or taken out: no part of the value)
        ? ! ( __tv_clone_held_line lhs rhs made slots ) {
            ? ( string_starts_with rhs `ret ` ) {
                : String rv ( ll_last_word ( string_data rhs ) )
                ? ( ll_map_has whole ( string_data rv ) ) {
                    // (the one fresh result made is the one handed back)
                    ^ & & == 0 ( vec_len [i] done ) ( nc_is cur ( string_data v ) ) == 1 ( vec_len [String] made )
                } {}
                ? | ! ( nc_is cur ( string_data rv ) ) & < skip 0 == 0 ( vec_len [i] done ) { ^ F } {}
                : ~ i mi 0
                ~ < mi ( vec_len [String] made ) {
                    ? != 1 ( ll_map_get uses ( string_data ( vec_at [String] made mi ) ) ) { ^ F } {}
                    = mi + mi 1
                }
                : i nfl ( vec_len [String] flds )
                ? == 0 nfl {
                    // (a leaf, `{ i8* }` read through its one field)
                    ^ F
                } {}
                : ~ i k 0
                ~ < k nfl {
                    ? && && && != k skip ! ( tv_vec_has_i done k ) ! && clo == k 0 && ! ( __tv_scalar_only m ( string_data ( vec_at [String] flds k ) ) 0 ) ! ( __tv_text_view ctx ty ( vec_at [String] flds k ) ) { ^ F } {}
                    = k + k 1
                }
                ^ T
            } {}
            ? == 0 ( string_len lhs ) { ^ F } {}
            ? | ( string_starts_with rhs `getelementptr ` ) ( string_starts_with rhs `ptrtoint ` ) {
                // (a size computed: nothing owned. The element type it names is
                // kept for a `nurl_vec_clone` that is handed it)
                ? ( string_starts_with rhs `getelementptr ` ) {
                    : ( Vec String ) ps ( __tv_op_parts ( string_data rhs ) 14 )
                    ? == 3 ( vec_len [String] ps ) {
                        : String t0 ( string_trim ( vec_at [String] ps 0 ) )
                        : String nul ( string_clone t0 )
                        ( string_push_str nul `* null` )
                        ? & ( nc_is ( string_trim ( vec_at [String] ps 1 ) ) ( string_data nul ) ) ( nc_is ( string_trim ( vec_at [String] ps 2 ) ) `i32 1` ) {
                            ( ll_map_set szn ( string_data lhs ) ( vec_len [String] szt ) )
                            ( vec_push [String] szt t0 )
                        } {}
                    } {}
                } {
                    // (`ptrtoint T* %r to i64`; a T may have blanks in it)
                    ? ( string_ends_with rhs ` to i64` ) {
                        : String from ( string_substr rhs 9 - ( string_len rhs ) 16 )
                        : String r ( ll_last_word ( string_data from ) )
                        : i k ( ll_map_get szn ( string_data r ) )
                        ? >= k 0 {
                            : String want ( string_clone ( vec_at [String] szt k ) )
                            ( string_push_str want `* ` )
                            ( string_push_str want ( string_data r ) )
                            ? ( string_eq from want ) { ( ll_map_set szn ( string_data lhs ) k ) } {}
                        } {}
                    } {}
                }
            } {
                ? ( string_starts_with rhs `extractvalue ` ) {
                    : ( Vec String ) ps ( __tv_op_parts ( string_data rhs ) 13 )
                    ? != 2 ( vec_len [String] ps ) { ^ F } {}
                    : String b0 ( ll_last_word ( string_data ( vec_at [String] ps 0 ) ) )
                    : i ix ( _tv_parse_uint ( string_data ( vec_at [String] ps 1 ) ) )
                    : i cf ? && ! clo == ix 1 ( __tv_clo_field flds ext ( string_data b0 ) ) -1
                    ? >= cf 0 {
                        // (the environment of the closure in field `cf`)
                        ( ll_map_set envs ( string_data lhs ) cf )
                    } {
                        ? ! ( nc_is b0 ( string_data cur ) ) { ^ F } {}
                        // (nor is what is not there copied: nothing would release the copy)
                        ? | < ix 0 == ix skip { ^ F } {}
                        // (of a closure, the environment alone: its code is nobody's)
                        ? && clo != ix 1 { ^ F } {}
                        ? clo { ( ll_map_set envs ( string_data lhs ) ix ) } { ( ll_map_set ext ( string_data lhs ) ix ) }
                    }
                } {
                    ? ( string_starts_with rhs `insertvalue ` ) {
                        : ( Vec String ) ps ( __tv_op_parts ( string_data rhs ) 12 )
                        ? != 3 ( vec_len [String] ps ) { ^ F } {}
                        : String b0 ( ll_last_word ( string_data ( vec_at [String] ps 0 ) ) )
                        : String nv ( ll_last_word ( string_data ( vec_at [String] ps 1 ) ) )
                        : i ix ( _tv_parse_uint ( string_data ( vec_at [String] ps 2 ) ) )
                        : i cf ? && ! clo == ix 1 ( __tv_clo_field flds ext ( string_data b0 ) ) -1
                        ? >= cf 0 {
                            // (the copy of its own environment put in the closure of field `cf`,
                            // once: the closure is the copy that is to be handed on now)
                            ? || ! ( ll_map_has envc ( string_data nv ) ) != cf ( ll_map_get envc ( string_data nv ) ) { ^ F } {}
                            : i nm ( vec_len [String] made )
                            ? || || == nm 0 ! ( nc_is ( vec_at [String] made - nm 1 ) ( string_data nv ) ) > ( ll_map_get uses ( string_data nv ) ) 0 { ^ F } {}
                            : ?String _env ( vec_pop [String] made )
                            ( vec_push [String] made ( string_clone lhs ) )
                            ( ll_map_del envc ( string_data nv ) )
                            ( ll_map_set uses ( string_data lhs ) 0 )
                            ( ll_map_set frs ( string_data lhs ) cf )
                        } {
                            ? | | ! ( nc_is b0 ( string_data cur ) ) < ix 0 ( tv_vec_has_i done ix ) { ^ F } {}
                            ? | ! ( ll_map_has frs ( string_data nv ) ) != ix ( ll_map_get frs ( string_data nv ) ) { ^ F } {}
                            ? > ( ll_map_get uses ( string_data nv ) ) 0 { ^ F } {}
                            ( ll_map_set uses ( string_data nv ) 1 )
                            ( vec_push [i] done ix )
                            = cur ( string_clone lhs )
                        }
                    } {
                        ? ( string_starts_with rhs `call ` ) {
                            : LlCall pc ( ll_parse_call ( string_data ln ) )
                            ? | | ! . pc is_call ! . pc has_callee ! ( string_starts_with . pc callee `@` ) { ^ F } {}
                            // (the last one made is in the copy, where the check of a call
                            // that may panic finds it)
                            ? || == 0 ( vec_len [String] . pc raw_args ) != ( vec_len [String] made ) ( vec_len [i] done ) { ^ F } {}
                            : String cn ( string_substr . pc callee 1 - ( string_len . pc callee ) 1 )
                            // (…or by the runtime with the new vector in the panic journal: the
                            // last argument releases one of this type)
                            : b vheld ( nc_is cn `nurl_vec_clone_held` )
                            : b vclone | vheld ( nc_is cn `nurl_vec_clone` )
                            // (the runtime's copy of an environment: a new one, which its own
                            // method makes the captures of, `__cenv_clone.*`; null of null)
                            : b eclone ( nc_is cn `nurl_closure_clone` )
                            ? && eclone != 1 ( vec_len [String] . pc raw_args ) { ^ F } {}
                            ? eclone {} { ? vclone {
                                    // its elements cloned as their type asks: by a
                                    // cloner proved to clone each (__tv_cloneptr_ok),
                                    // or, with none, of a type with nothing to release.
                                    // The type is the one the size argument names.
                                    // The vector is the helper's own value (its control
                                    // block, field 0), and its element type is the core
                                    // IR's for the helper's type: the size must name
                                    // that type, or be 1 for bytes. A size of another
                                    // type would have the runtime copy elements the
                                    // cloner was not chosen for.
                                    ? != ( vec_len [String] . pc raw_args ) ? vheld 4 3 { ^ F } {}
                                    ? && vheld ! ( __tv_jdrop_of m ctx ( vec_at [String] . pc raw_args 3 ) ( string_data ty ) ) { ^ F } {}
                                    : String c0 ( ll_arg_value ( string_data ( string_trim ( vec_at [String] . pc raw_args 0 ) ) ) )
                                    ? != 0 ( ll_map_get ext ( string_data c0 ) ) { ^ F } {}
                                    : i vk ( ll_map_get . ctx vec_elem ( string_data ty ) )
                                    ? < vk 0 { ^ F } {}
                                    : String et ( string_clone ( vec_at [String] . ctx vec_elems vk ) )
                                    : String ec ( ll_last_word ( string_data ( string_trim ( vec_at [String] . pc raw_args 1 ) ) ) )
                                    : String sz ( ll_last_word ( string_data ( string_trim ( vec_at [String] . pc raw_args 2 ) ) ) )
                                    : i k ( ll_map_get szn ( string_data sz ) )
                                    ? >= k 0 {
                                        ? ! ( nc_is ( vec_at [String] szt k ) ( string_data et ) ) { ^ F } {}
                                    } {
                                        ? | ! ( nc_is et `i8` ) != 1 ( _tv_parse_uint ( string_data sz ) ) { ^ F } {}
                                    }
                                    ? ( nc_is ec `null` ) {
                                        // (no element cloner: the bytes copied are the
                                        // clone where an element has nothing to release,
                                        // a view of text the vector does not own included,
                                        // as the core IR's types and the module's drops say)
                                        ? & ! ( __tv_scalar_only m ( string_data et ) 0 ) ( tv_owns ctx m ( string_data et ) ) { ^ F } {}
                                    } {
                                        ? ! ( string_starts_with ec `@` ) { ^ F } {}
                                        : String en ( string_substr ec 1 - ( string_len ec ) 1 )
                                        ? ! ( __tv_cloneptr_ok m ctx fidx ( string_data en ) ( string_data et ) ) { ^ F } {}
                                    }
                                } {
                                    ? ! ( __tv_fresh_of_arg0 ctx ( string_data cn ) ) { ^ F } {}
                                    // (the value reaches the callee at argument 0 only,
                                    // which __tv_fresh_of_arg0 read: every other argument
                                    // is a scalar, so no other position can take it)
                                    : ~ i ak 1
                                    ~ < ak ( vec_len [String] . pc raw_args ) {
                                        : String ar ( string_trim ( vec_at [String] . pc raw_args ak ) )
                                        : String aw ( ll_last_word ( string_data ar ) )
                                        : i tl - - ( string_len ar ) ( string_len aw ) 1
                                        ? < tl 1 { ^ F } {}
                                        : String aty ( string_trim ( string_substr ar 0 tl ) )
                                        ? ! ( __tv_is_scalar_ty ( string_data aty ) ) { ^ F } {}
                                        = ak + ak 1
                                    }
                                } }
                            : String a0 ( ll_arg_value ( string_data ( string_trim ( vec_at [String] . pc raw_args 0 ) ) ) )
                            ? & ! vclone ( nc_is a0 ( string_data v ) ) {
                                // (the whole value handed to a fresh clone of it)
                                ? | ! ( nc_is cur ( string_data v ) ) > ( vec_len [i] done ) 0 { ^ F } {}
                                ( ll_map_set whole ( string_data lhs ) 1 )
                                ( vec_push [String] made ( string_clone lhs ) )
                            } {
                                : i at ? eclone ( ll_map_get envs ( string_data a0 ) ) ( ll_map_get ext ( string_data a0 ) )
                                ? < at 0 { ^ F } {}
                                ? && eclone ! clo { ( ll_map_set envc ( string_data lhs ) at ) } { ( ll_map_set frs ( string_data lhs ) at ) }
                                ( vec_push [String] made ( string_clone lhs ) )
                                ( ll_map_set uses ( string_data lhs ) 0 )
                            }
                        } { ^ F }
                    }
                }
            }
        } {}
        = li + li 1
    }
    ^ F
}

// (AGORA-2051) Is `f` nurlc's copy of an owned slice of elements that own something: a new block of
// the size of all of them, and in a loop over their count each one's copy, made by a helper known
// to make one, put in its place there? Where that helper may panic, the pair of the new block and
// the count of the copies in it so far is in the panic journal over the loop. The answers are
// those of __tv_clone_flat_slice.
@ __tv_clone_own_slice LlFn f LlMod m TvCtx ctx → i {
    ? || ! ( string_starts_with . f name `__nurl_clone_sl.` ) != 1 ( vec_len [String] . f params ) { ^ 0 } {}
    : String ty ( tv_no_blanks ( string_data ( vec_at [String] . f ptypes 0 ) ) )
    ? || ! ( string_starts_with ty `{` ) ! ( string_ends_with ty `*,i64}` ) { ^ 0 } {}
    : String e ( string_substr ty 1 - ( string_len ty ) 7 )
    // (a closure owns its environment)
    ? && ! ( _tg_is_closure ( string_data ( tg_norm ( string_data e ) ) ) ) | ( __tv_scalar_only m ( string_data e ) 0 ) ! ( tv_owns ctx m ( string_data e ) ) { ^ 0 } {}
    ? || || != 4 ( vec_len [LlBlock] . f blocks ) ! ( __tv_runtime_has m `nurl_malloc` ) ! ( nc_is ( vec_at [String] . f params 0 ) `%v` ) { ^ 2 } {}
    // (the helper, and the release in the journal, as the body names them)
    : ~ String maker ( string_new )
    : ~ String rel ( string_new )
    : ~ i b 0
    ~ < b 3 {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : LlCall c ( ll_parse_call ( string_data ( vec_at [String] ls j ) ) )
            ? && . c is_call ( string_starts_with . c callee `@__nurl_clone_` ) { = maker ( string_substr . c callee 1 - ( string_len . c callee ) 1 ) } {}
            ? && && . c is_call ( nc_is . c callee `@nurl_journal_push_drop2` ) == 3 ( vec_len [String] . c raw_args ) { = rel ( string_clone ( vec_at [String] . c raw_args 2 ) ) } {}
            = j + j 1
        }
        = b + b 1
    }
    ? | == 0 ( string_len maker ) ! ( __tv_fresh_of_arg0 ctx ( string_data maker ) ) { ^ 2 } {}
    : String at ( __tv_cn_cat3 `@` ( string_data maker ) `` )
    : b held > ( string_len rel ) 0
    ? && ! held ( __tv_can_panic ctx ( string_data at ) ) { ^ 2 } {}
    ? && held ! ( __tv_jdrop_of m ctx rel ( string_data ty ) ) { ^ 2 } {}
    : s t ( string_data ty )
    : s et ( string_data e )
    : String want ( string_from `%dp = extractvalue $T %v, 0\n%n = extractvalue $T %v, 1\n%g = getelementptr $E, ptr null, i64 %n\n%sz = ptrtoint ptr %g to i64\n%raw = call i8* @nurl_malloc(i64 %sz)\n` )
    ? held { ( string_push_str want `%j0 = alloca $T\nstore ptr %raw, ptr %j0\n%jn = getelementptr $T, ptr %j0, i32 0, i32 1\nstore i64 0, ptr %jn\ncall void @nurl_journal_push_drop2(ptr %j0, ptr null, $R)\n` ) } {}
    ( string_push_str want `br label %h\nh:\n%i = phi i64 [ 0, %entry ], [ %i2, %l ]\n%c = icmp slt i64 %i, %n\nbr i1 %c, label %l, label %x\nl:\n%ep = getelementptr $E, ptr %dp, i64 %i\n%ev = load $E, ptr %ep\n%cv = call $E $M($E %ev)\n%tq = getelementptr $E, ptr %raw, i64 %i\nstore $E %cv, ptr %tq\n%i2 = add i64 %i, 1\n` )
    ? held { ( string_push_str want `store i64 %i2, ptr %jn\n` ) } {}
    ( string_push_str want `br label %h\nx:\n` )
    ? held { ( string_push_str want `call void @nurl_journal_forget_slot(ptr %j0)\n` ) } {}
    ( string_push_str want `%r0 = insertvalue $T undef, ptr %raw, 0\n%r = insertvalue $T %r0, i64 %n, 1\nret $T %r\n` )
    : String full ( string_replace ( string_replace ( string_replace ( string_replace want `$T` t ) `$E` et ) `$M` ( string_data at ) ) `$R` ( string_data rel ) )
    // (what the slot's lines leave where nurlc took the registration out: a slot nobody reads)
    : ~ String got ( __tv_body_text f )
    ? ! held {
        = got ( string_replace got ( string_data ( tv_no_blanks ( string_data ( __tv_cn_cat3 `%j0 = alloca ` t `\n` ) ) ) ) `` )
        = got ( string_replace got ( string_data ( tv_no_blanks ( string_data ( __tv_cn_cat3 `%jn = getelementptr ` t `, ptr %j0, i32 0, i32 1\n` ) ) ) ) `` )
        = got ( string_replace got `storeptr%raw,ptr%j0\n` `` )
        = got ( string_replace got `storei640,ptr%jn\n` `` )
        = got ( string_replace got `storei64%i2,ptr%jn\n` `` )
    } {}
    ^ ? ( string_eq got ( tv_no_blanks ( string_data full ) ) ) 1 2
}

// (AGORA-2059) Is `f` nurlc's copy of an owned slice of elements with nothing to release: a new
// block of the size of all of them, their bytes, and the pair of it and the count? Line for
// line (but for blanks: a type is kept without). 0 no such function; 1 it is; 2 its name says
// so, and it is another.
@ __tv_clone_flat_slice LlFn f LlMod m TvCtx ctx → i {
    ? || ! ( string_starts_with . f name `__nurl_clone_sl.` ) != 1 ( vec_len [String] . f params ) { ^ 0 } {}
    : String ty ( tv_no_blanks ( string_data ( vec_at [String] . f ptypes 0 ) ) )
    ? || ! ( string_starts_with ty `{` ) ! ( string_ends_with ty `*,i64}` ) { ^ 0 } {}
    : String e ( string_substr ty 1 - ( string_len ty ) 7 )
    ? | ( _tg_is_closure ( string_data ( tg_norm ( string_data e ) ) ) ) && ! ( __tv_scalar_only m ( string_data e ) 0 ) ( tv_owns ctx m ( string_data e ) ) { ^ 0 } {}
    ? || || != 1 ( vec_len [LlBlock] . f blocks ) ! ( __tv_runtime_has m `nurl_malloc` ) ! ( __tv_runtime_has m `memcpy` ) { ^ 2 } {}
    : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks 0 ) lines
    : String want ( string_from `%dp = extractvalue ` )
    ( string_push_str want ( string_data ty ) )
    ( string_push_str want ` %v, 0\n%n = extractvalue ` )
    ( string_push_str want ( string_data ty ) )
    ( string_push_str want ` %v, 1\n%g = getelementptr ` )
    ( string_push_str want ( string_data e ) )
    ( string_push_str want `, ptr null, i64 %n\n%sz = ptrtoint ptr %g to i64\n%raw = call i8* @nurl_malloc(i64 %sz)\n%cp = call i8* @memcpy(i8* %raw, ptr %dp, i64 %sz)\n%r0 = insertvalue ` )
    ( string_push_str want ( string_data ty ) )
    ( string_push_str want ` undef, ptr %raw, 0\n%r = insertvalue ` )
    ( string_push_str want ( string_data ty ) )
    ( string_push_str want ` %r0, i64 %n, 1\nret ` )
    ( string_push_str want ( string_data ty ) )
    ( string_push_str want ` %r\n` )
    : String got ( string_new )
    : ~ i k 0
    ~ < k ( vec_len [String] ls ) {
        ( string_push_str got ( string_data ( tv_no_blanks ( string_data ( vec_at [String] ls k ) ) ) ) )
        ( string_push_str got `\n` )
        = k + k 1
    }
    ^ ? && ( nc_is ( vec_at [String] . f params 0 ) `%v` ) ( string_eq got ( tv_no_blanks ( string_data want ) ) ) 1 2
}

// The way into a type of one pointer, `, 0` for each struct about it; `` for a type that is none.
@ __tv_one_ptr_path LlMod m String ty i depth → String {
    ? > depth 8 { ^ ( string_new ) } {}
    : ( Vec String ) fs ( __tv_named_fields m ( string_data ty ) )
    ? != 1 ( vec_len [String] fs ) { ^ ( string_new ) } {}
    : String f0 ( string_trim ( vec_at [String] fs 0 ) )
    ? | ( nc_is f0 `ptr` ) ( string_ends_with f0 `*` ) { ^ ( string_from `, 0` ) } {}
    : String in ( __tv_one_ptr_path m f0 + depth 1 )
    ? == 0 ( string_len in ) { ^ in } {}
    ^ ( __tv_cn_cat3 `, 0` ( string_data in ) `` )
}

// The body of `f` without blanks: each line, and the label of each block but the first.
@ __tv_body_text LlFn f → String {
    : String got ( string_new )
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : LlBlock bk ( vec_at [LlBlock] . f blocks b )
        ? > b 0 {
            ( string_push_str got ( string_data . bk label ) )
            ( string_push_str got `:\n` )
        } {}
        : ~ i j 0
        ~ < j ( vec_len [String] . bk lines ) {
            ( string_push_str got ( string_data ( vec_at [String] . bk lines j ) ) )
            ( string_push_str got `\n` )
            = j + j 1
        }
        = b + b 1
    }
    ^ ( tv_no_blanks ( string_data got ) )
}

// The type of the payload that `f`, `__nurl_cloneslot_P`, copies: that of the copy it calls for.
@ __tv_cloneslot_ty LlFn f → String {
    ? != 3 ( vec_len [LlBlock] . f blocks ) { ^ ( string_new ) } {}
    : ( Vec String ) mid . ( vec_at [LlBlock] . f blocks 1 ) lines
    ? < ( vec_len [String] mid ) 3 { ^ ( string_new ) } {}
    : String l ( string_trim ( vec_at [String] mid 2 ) )
    : i at ( nurl_str_find ( string_data l ) ` @__nurl_clone_` )
    ^ ? | < at 10 ! ( string_starts_with l `%n = call ` ) ( string_new ) ( string_substr l 10 - at 10 )
}

// (AGORA-2055) Is `fn`, `__jdrop_slot_P`, the release of a copy that `__nurl_cloneslot_P` made of a
// `ty`, at the address of the word it is: nothing for a slot of nothing, else the destructor on the
// value there and its box freed, the box in the panic journal while a destructor that may panic runs?
@ __tv_jdrop_slot_form LlMod m TvCtx ctx s fn String ty → b {
    : i fi ( ll_map_get . ctx fn_ix fn )
    ? < fi 0 { ^ F } {}
    : LlFn f ( vec_at [LlFn] . m fns fi )
    ? | != 1 ( vec_len [String] . f params ) ! ( nc_is ( vec_at [String] . f params 0 ) `%q` ) { ^ F } {}
    : s t ( string_data ty )
    : String drop ( __tv_cn_cat3 `__nurl_fn.drop__` ( nurl_str_slice fn 13 - ( nurl_str_len fn ) 13 ) `` )
    ? ! ( _tg_is_dtor ctx m ( string_data drop ) ( string_data ( tg_norm t ) ) ) { ^ F } {}
    : String want ( string_from `%p = load ptr, ptr %q\n%z = icmp eq ptr %p, null\nbr i1 %z, label %x, label %c\nc:\n` )
    : String call ( __tv_cn_cat4 `call void @` ( string_data drop ) `(` t )
    ? ( tge_boxed ctx m ( string_data ( tg_norm t ) ) 0 ) {
        ( string_push_str want ( string_data ( __tv_cn_cat3 `%w = load ` t `, ptr %p\n` ) ) )
        ? ( __tv_can_panic ctx ( string_data ( __tv_cn_cat3 `@` ( string_data drop ) `` ) ) ) { ( string_push_str want `call void @nurl_journal_push(i8* %p)\n` ) } {}
        ( string_push_str want ( string_data ( __tv_cn_cat3 ( string_data call ) ` %w)\n` `call void @nurl_free(i8* %p)\n` ) ) )
    } {
        ( string_push_str want ( string_data ( __tv_cn_cat4 `%h = insertvalue ` t ` zeroinitializer, ptr %p` ( string_data ( __tv_one_ptr_path m ty 0 ) ) ) ) )
        ( string_push_str want ( string_data ( __tv_cn_cat3 `\n` ( string_data call ) ` %h)\n` ) ) )
    }
    ( string_push_str want `br label %x\nx:\nret void\n` )
    : String got ( __tv_body_text f )
    ? ( string_eq got ( tv_no_blanks ( string_data want ) ) ) { ^ T } {}
    // (the box held where the destructor cannot panic: no harm)
    ^ ( string_eq ( string_replace got `callvoid@nurl_journal_push(i8*%p)\n` `` ) ( tv_no_blanks ( string_data want ) ) )
}

// (AGORA-2055) In `f`, the copy of a value part by part (`__nurl_clone_T`), is a copy made kept
// for its release where a later one may panic? It is in the panic journal by then: the copy and a
// raised flag in slots of their own right above the registration, with the release of its type; and
// none is left there at the `ret`, or taken out before the last call that may panic.
@ __tv_copies_held LlFn f LlMod m TvCtx ctx → b {
    : ~ i k 0
    ~ < k ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks k ) lines
        // (the copies in no slot, what made each, and the slots in the journal)
        : ~ ( Vec String ) loose ( vec_new [String] )
        : ~ ( Vec String ) maker ( vec_new [String] )
        : ~ ( Vec String ) held ( vec_new [String] )
        // (…and the slots and flags that were put there: written to no more)
        : ~ ( Vec String ) shut ( vec_new [String] )
        : ~ b over F
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : s l ( string_data ( vec_at [String] ls j ) )
            : LlCall c ( ll_parse_call l )
            : i na ( vec_len [String] . c raw_args )
            : String a0 ? . c is_call ? > na 0 ( ll_last_word ( string_data ( string_trim ( vec_at [String] . c raw_args 0 ) ) ) ) ( string_new ) ( string_new )
            ? && . c is_call ( nc_is . c callee `@nurl_journal_push_drop2` ) {
                ? | != na 3 < j 2 { ^ F } {}
                : LlStore sv ( ll_parse_store ( string_data ( vec_at [String] ls - j 2 ) ) )
                : LlStore sf ( ll_parse_store ( string_data ( vec_at [String] ls - j 1 ) ) )
                : String flag ( ll_last_word ( string_data ( string_trim ( vec_at [String] . c raw_args 1 ) ) ) )
                ? | | != 1 . sv status != 1 . sf status | | ! ( string_eq . sv ptr a0 ) ! ( string_eq . sf ptr flag ) ( string_eq a0 flag ) { ^ F } {}
                ? | | ! ( nc_is . sf ty `i1` ) ! ( nc_is . sf val `true` ) ( tv_vec_has_s held ( string_data a0 ) ) { ^ F } {}
                : ~ i at -1
                : ~ i q 0
                ~ < q ( vec_len [String] loose ) { ? ( string_eq ( vec_at [String] loose q ) . sv val ) { = at q } {} = q + q 1 }
                ? < at 0 { ^ F } {}
                : String by ( string_clone ( vec_at [String] maker at ) )
                : String rel ( vec_at [String] . c raw_args 2 )
                ? ( string_starts_with by `@__nurl_cloneslot_` ) {
                    : String want ( __tv_cn_cat3 `@__jdrop_slot_` ( string_data ( string_substr by 18 - ( string_len by ) 18 ) ) `` )
                    : i fi ( ll_map_get . ctx fn_ix ( string_data ( string_substr by 1 - ( string_len by ) 1 ) ) )
                    ? | < fi 0 ! ( string_eq want ( ll_last_word ( string_data ( string_trim rel ) ) ) ) { ^ F } {}
                    ? ! ( __tv_jdrop_slot_form m ctx ( string_data ( string_substr want 1 - ( string_len want ) 1 ) ) ( __tv_cloneslot_ty ( vec_at [LlFn] . m fns fi ) ) ) { ^ F } {}
                } { ? ! ( __tv_jdrop_of m ctx rel ( string_data . sv ty ) ) { ^ F } {} }
                : ~ ( Vec String ) l2 ( vec_new [String] )
                : ~ ( Vec String ) m2 ( vec_new [String] )
                = q 0
                ~ < q ( vec_len [String] loose ) {
                    ? != q at {
                        ( vec_push [String] l2 ( string_clone ( vec_at [String] loose q ) ) )
                        ( vec_push [String] m2 ( string_clone ( vec_at [String] maker q ) ) )
                    } {}
                    = q + q 1
                }
                = loose l2
                = maker m2
                ( vec_push [String] shut ( string_clone a0 ) )
                ( vec_push [String] shut flag )
                ( vec_push [String] held a0 )
            } {
                ? && . c is_call ( nc_is . c callee `@nurl_journal_forget_slot` ) {
                    : ~ ( Vec String ) h2 ( vec_new [String] )
                    : ~ i q 0
                    ~ < q ( vec_len [String] held ) {
                        ? ! ( string_eq ( vec_at [String] held q ) a0 ) { ( vec_push [String] h2 ( string_clone ( vec_at [String] held q ) ) ) } {}
                        = q + q 1
                    }
                    ? == ( vec_len [String] h2 ) ( vec_len [String] held ) { ^ F } {}
                    = held h2
                    = over T
                } {
                    ? . c is_call {
                        ? && ( __tv_can_panic ctx ( string_data . c callee ) ) | over > ( vec_len [String] loose ) 0 { ^ F } {}
                        : ~ i e 0
                        ?? ( ll_lhs_reg ( slice_of_str l ) e ) {
                            T d → {
                                ( vec_push [String] loose d )
                                ( vec_push [String] maker ( string_clone . c callee ) )
                            }
                            F → {}
                        }
                    } {
                        ? && ( string_starts_with ( string_trim ( vec_at [String] ls j ) ) `ret ` ) > ( vec_len [String] held ) 0 { ^ F } {}
                        : LlStore st ( ll_parse_store l )
                        ? && != . st status 0 ( tv_vec_has_s shut ( string_data . st ptr ) ) { ^ F } {}
                        // (the copy of a closure's environment put into the closure: that is
                        // the copy now)
                        : LlInsert in ( ll_insertvalue l )
                        : i ct ( nurl_str_find l ` = insertvalue {` )
                        ? && && . in ok >= ct 0 ( nc_is . in idx_key `1` ) {
                            : ~ i e 0
                            : b clo ?? ( ll_take_type ( slice_of_str l ) + ct 15 e ) { T t → ( _tg_is_closure ( string_data ( tg_norm ( string_data t ) ) ) ) F → F }
                            : ~ i q 0
                            ~ < q ( vec_len [String] loose ) {
                                ? && clo ( string_eq ( vec_at [String] loose q ) . in elt_reg ) { ( vec_set [String] loose q ( string_clone . in res ) ) } {}
                                = q + q 1
                            }
                        } {}
                    }
                }
            }
            = j + j 1
        }
        = k + k 1
    }
    ^ T
}

// (AGORA-2051) Is `f`, `__nurl_cloneslot_P`, the copy of a payload of type `ty` as nurlc writes
// it: nothing for a slot of nothing, else the copy its clone helper makes of the value there, in a
// box of its own where such a payload has one? The helper it calls is `callee`.
@ __tv_cloneslot_form LlFn f LlMod m TvCtx ctx String ty inout String callee → b {
    ? | != 1 ( vec_len [String] . f params ) != 3 ( vec_len [LlBlock] . f blocks ) { ^ F } {}
    ? ! ( nc_is ( vec_at [String] . f params 0 ) `%s` ) { ^ F } {}
    : ( Vec String ) mid . ( vec_at [LlBlock] . f blocks 1 ) lines
    ? < ( vec_len [String] mid ) 3 { ^ F } {}
    : LlCall c ( ll_parse_call ( string_data ( vec_at [String] mid 2 ) ) )
    ? | ! . c is_call ! ( string_starts_with . c callee `@__nurl_clone_` ) { ^ F } {}
    = callee ( string_substr . c callee 1 - ( string_len . c callee ) 1 )
    : s t ( string_data ty )
    : s cn ( string_data . c callee )
    : String want ( string_from `%z = icmp eq i64 %s, 0\nbr i1 %z, label %x, label %c\nc:\n%p = inttoptr i64 %s to ptr\n` )
    ? ( tge_boxed ctx m ( string_data ( tg_norm t ) ) 0 ) {
        ( string_push_str want ( string_data ( __tv_cn_cat3 `%w = load ` t `, ptr %p\n%n = call ` ) ) )
        ( string_push_str want ( string_data ( __tv_cn_cat3 t ` ` cn ) ) )
        ( string_push_str want ( string_data ( __tv_cn_cat3 `(` t ` %w)\n%zp = getelementptr ` ) ) )
        ( string_push_str want ( string_data ( __tv_cn_cat3 t `, ptr null, i32 1\n%zs = ptrtoint ptr %zp to i64\n%b = call i8* @nurl_alloc(i64 %zs)\nstore ` t ) ) )
        ( string_push_str want ` %n, ptr %b\n%r = ptrtoint ptr %b to i64\nret i64 %r\n` )
    } {
        : String at ( __tv_one_ptr_path m ty 0 )
        ? == 0 ( string_len at ) { ^ F } {}
        ( string_push_str want ( string_data ( __tv_cn_cat3 `%h = insertvalue ` t ` zeroinitializer, ptr %p` ) ) )
        ( string_push_str want ( string_data ( __tv_cn_cat3 ( string_data at ) `\n%n = call ` t ) ) )
        ( string_push_str want ( string_data ( __tv_cn_cat3 ` ` cn `(` ) ) )
        ( string_push_str want ( string_data ( __tv_cn_cat3 t ` %h)\n%q = extractvalue ` t ) ) )
        ( string_push_str want ( string_data ( __tv_cn_cat3 ` %n` ( string_data at ) `\n%r = ptrtoint ptr %q to i64\nret i64 %r\n` ) ) )
    }
    ( string_push_str want `x:\nret i64 0\n` )
    ^ ( string_eq ( __tv_body_text f ) ( tv_no_blanks ( string_data want ) ) )
}

// (AGORA-2051) …of an enum: its tag is asked for one variant after another, and in the block of
// each that owns something, each payload it owns, and no other, is taken out of the value, copied
// (__tv_cloneslot_form) and put back in its place, once. A variant that no test names owns nothing:
// that, and what each owns, the core IR says, as it does to the destructor's reading.
@ __tv_clone_enum LlMod m TvCtx ctx ( HashMap String i ) fidx LlFn f → b {
    : String ty ( string_trim ( vec_at [String] . f ptypes 0 ) )
    : i pk ( ll_map_get . ctx part_ix ( string_data ( tg_norm ( string_data ty ) ) ) )
    : i nb ( vec_len [LlBlock] . f blocks )
    ? | | < pk 0 ! ( nc_is ( vec_at [String] . f params 0 ) `%v` ) == 0 % nb 2 { ^ F } {}
    : ( Vec TvPay ) pays ( vec_at [( Vec TvPay )] . ctx pays pk )
    : ( Vec i ) seen ( vec_new [i] )
    : String retv ( tv_no_blanks ( string_data ( __tv_cn_cat3 `ret ` ( string_data ty ) ` %v` ) ) )
    : ~ i b 0
    ~ < b nb {
        : ( Vec String ) hd . ( vec_at [LlBlock] . f blocks b ) lines
        : i nh ( vec_len [String] hd )
        : i at ? == b 0 1 0
        ? == b 0 {
            : String l0 ( __tv_cn_cat3 `%t = extractvalue ` ( string_data ty ) ` %v, 0` )
            ? | < nh 2 ! ( string_eq ( tv_no_blanks ( string_data ( vec_at [String] hd 0 ) ) ) ( tv_no_blanks ( string_data l0 ) ) ) { ^ F } {}
        } {}
        ? == b - nb 1 {
            // (no variant left that is asked for)
            ? | != nh + at 1 ! ( string_eq ( tv_no_blanks ( string_data ( vec_at [String] hd at ) ) ) retv ) { ^ F } {}
        } {
            ? != nh + at 2 { ^ F } {}
            : String test ( string_trim ( vec_at [String] hd at ) )
            : i eq ( nurl_str_find ( string_data test ) ` = icmp eq i64 %t, ` )
            ? < eq 0 { ^ F } {}
            : i vk ( _tv_parse_uint ( string_data ( string_substr test + eq 19 - - ( string_len test ) eq 19 ) ) )
            : LlBrCond bc ( ll_br_cond ( string_data ( vec_at [String] hd + at 1 ) ) )
            ? | | | < vk 0 ( tv_vec_has_i seen vk ) ! . bc ok ! ( string_eq . bc cond ( string_substr test 0 eq ) ) { ^ F } {}
            ? | ! ( string_eq . bc t_lab . ( vec_at [LlBlock] . f blocks + b 1 ) label ) ! ( string_eq . bc e_lab . ( vec_at [LlBlock] . f blocks + b 2 ) label ) { ^ F } {}
            ( vec_push [i] seen vk )
            ? ! ( __tv_clone_variant m ctx fidx ty pays vk . ( vec_at [LlBlock] . f blocks + b 1 ) lines ) { ^ F } {}
        }
        = b + b 2
    }
    : ~ i j 0
    ~ < j ( vec_len [TvPay] pays ) {
        : TvPay p ( vec_at [TvPay] pays j )
        ? && ( tg_owns ctx ( string_data . p ty ) ) ! ( tv_vec_has_i seen . p vk ) { ^ F } {}
        = j + j 1
    }
    ^ T
}

// The block of variant `vk` (__tv_clone_enum): is each payload that it owns copied in its place?
@ __tv_clone_variant LlMod m TvCtx ctx ( HashMap String i ) fidx String ty ( Vec TvPay ) pays i vk ( Vec String ) ls → b {
    : ~ String cur ( string_from `%v` )
    : ( Vec String ) made ( vec_new [String] )
    : ~ ( Vec String ) slots ( vec_new [String] )
    : ( Vec i ) done ( vec_new [i] )
    // (the word taken out, and its copy, that are not put back yet)
    : ~ String word ( string_new )
    : ~ String copy ( string_new )
    : ~ i at -1
    : i nl ( vec_len [String] ls )
    : ~ i li 0
    ~ < li nl {
        : String ln ( string_trim ( vec_at [String] ls li ) )
        : ~ i rs 0
        : ~ String lhs ( string_new )
        ?? ( ll_lhs_reg ( slice_of_str ( string_data ln ) ) rs ) {
            T r → { = lhs r }
            F → { = rs 0 }
        }
        : String rhs ( string_trim ( string_substr ln rs - ( string_len ln ) rs ) )
        ? ! ( __tv_clone_held_line lhs rhs made slots ) {
            : String got ( tv_no_blanks ( string_data rhs ) )
            ? == li - nl 1 {
                ? | >= at 0 ! ( string_eq got ( tv_no_blanks ( string_data ( __tv_cn_cat4 `ret ` ( string_data ty ) ` ` ( string_data cur ) ) ) ) ) { ^ F } {}
            } {
                ? == 0 ( string_len lhs ) { ^ F } {}
                ? ( string_starts_with rhs `extractvalue ` ) {
                    : ( Vec String ) ps ( __tv_op_parts ( string_data rhs ) 13 )
                    ? | >= at 0 != 2 ( vec_len [String] ps ) { ^ F } {}
                    = at ( _tv_parse_uint ( string_data ( vec_at [String] ps 1 ) ) )
                    ? | | < at 1 ( tv_vec_has_i done at ) ! ( string_eq ( tv_no_blanks ( string_data ( vec_at [String] ps 0 ) ) ) ( tv_no_blanks ( string_data ( __tv_cn_cat4 ( string_data ty ) ` ` ( string_data cur ) `` ) ) ) ) { ^ F } {}
                    = word ( string_clone lhs )
                } {
                    ? ( string_starts_with rhs `insertvalue ` ) {
                        : LlInsert in ( ll_insertvalue ( string_data ln ) )
                        ? | | | ! . in ok < at 0 == 0 ( string_len copy ) ! ( string_eq . in base_reg cur ) { ^ F } {}
                        ? | ! ( string_eq . in elt_reg copy ) != at ( _tv_parse_uint ( string_data . in idx_key ) ) { ^ F } {}
                        ( vec_push [i] done at )
                        = at -1
                        = copy ( string_new )
                        = cur ( string_clone lhs )
                    } {
                        // (the copy of the word, by the helper for a payload of its type)
                        : LlCall c ( ll_parse_call ( string_data ln ) )
                        ? | | | ! . c is_call < at 0 > ( string_len copy ) 0 ! ( string_starts_with . c callee `@__nurl_cloneslot_` ) { ^ F } {}
                        : String cn ( string_substr . c callee 1 - ( string_len . c callee ) 1 )
                        ? ! ( string_eq got ( tv_no_blanks ( string_data ( __tv_cn_cat4 `call i64 @` ( string_data cn ) `(i64 ` ( string_data ( __tv_cn_cat3 ( string_data word ) `)` `` ) ) ) ) ) ) { ^ F } {}
                        : ~ i pj -1
                        : ~ i j 0
                        ~ < j ( vec_len [TvPay] pays ) {
                            : TvPay p ( vec_at [TvPay] pays j )
                            ? && == . p vk vk == + . p pi 1 at { = pj j } {}
                            = j + j 1
                        }
                        : i fi ( ll_map_get fidx ( string_data cn ) )
                        ? | < pj 0 < fi 0 { ^ F } {}
                        : String pt ( string_clone . ( vec_at [TvPay] pays pj ) ty )
                        : ~ String callee ( string_new )
                        ? ! ( tg_owns ctx ( string_data pt ) ) { ^ F } {}
                        ? ! ( __tv_cloneslot_form ( vec_at [LlFn] . m fns fi ) m ctx pt callee ) { ^ F } {}
                        ? ! ( __tv_fresh_of_arg0 ctx ( string_data callee ) ) { ^ F } {}
                        ( vec_push [String] made ( string_clone lhs ) )
                        = copy ( string_clone lhs )
                    }
                }
            }
        } {}
        = li + li 1
    }
    : ~ i j 0
    ~ < j ( vec_len [TvPay] pays ) {
        : TvPay p ( vec_at [TvPay] pays j )
        ? && && == . p vk vk ( tg_owns ctx ( string_data . p ty ) ) ! ( tv_vec_has_i done + . p pi 1 ) { ^ F } {}
        = j + j 1
    }
    ^ > ( vec_len [i] done ) 0
}

@ __tv_cn_cat4 s a s b s c s d → String {
    : String o ( __tv_cn_cat3 a b c )
    ( string_push_str o d )
    ^ o
}

// (AGORA-2051) …of a value there may be none of, `{ i1, A }`, or one or the other, `{ i1, A, E }`:
// the first field says which is there, and a body of three blocks asks it of `%v` and copies
// in each way what is there. What is not (`A` where it is false, `E` where it is true) owns
// nothing, as the type's destructor has it; so a way with nothing to copy hands `%v` back.
@ __tv_clone_fresh LlMod m TvCtx ctx ( HashMap String i ) fidx LlFn f → b {
    ? != 1 ( vec_len [String] . f params ) { ^ F } {}
    : i flat ( __tv_clone_flat_slice f m ctx )
    ? != flat 0 { ^ == flat 1 } {}
    : i owners ( __tv_clone_own_slice f m ctx )
    ? != owners 0 { ^ == owners 1 } {}
    ? ( ll_map_has . ctx enum_ty ( string_data ( tg_norm ( string_data ( string_trim ( vec_at [String] . f ptypes 0 ) ) ) ) ) ) { ^ ( __tv_clone_enum m ctx fidx f ) } {}
    ? == 1 ( vec_len [LlBlock] . f blocks ) { ^ ( __tv_clone_blk m ctx fidx f ( vec_at [LlBlock] . f blocks 0 ) -1 ) } {}
    ? != 3 ( vec_len [LlBlock] . f blocks ) { ^ F } {}
    : String ty ( string_trim ( vec_at [String] . f ptypes 0 ) )
    : ( Vec String ) flds ( __tv_struct_fields ty )
    : i nfl ( vec_len [String] flds )
    ? | | < nfl 2 > nfl 3 ! ( nc_is ( string_trim ( vec_at [String] flds 0 ) ) `i1` ) { ^ F } {}
    : LlBlock hd ( vec_at [LlBlock] . f blocks 0 )
    ? != 2 ( vec_len [String] . hd lines ) { ^ F } {}
    // `%t = extractvalue T %v, 0`, and a branch on it
    : String l0 ( string_trim ( vec_at [String] . hd lines 0 ) )
    : ~ i rs 0
    : String tag ?? ( ll_lhs_reg ( slice_of_str ( string_data l0 ) ) rs ) { T r → r F → ( string_new ) }
    : String rhs ( string_trim ( string_substr l0 rs - ( string_len l0 ) rs ) )
    ? | == 0 ( string_len tag ) ! ( string_starts_with rhs `extractvalue ` ) { ^ F } {}
    : ( Vec String ) ps ( __tv_op_parts ( string_data rhs ) 13 )
    ? != 2 ( vec_len [String] ps ) { ^ F } {}
    ? | ! ( nc_is ( ll_last_word ( string_data ( vec_at [String] ps 0 ) ) ) ( string_data ( vec_at [String] . f params 0 ) ) ) != 0 ( _tv_parse_uint ( string_data ( vec_at [String] ps 1 ) ) ) { ^ F } {}
    : LlBrCond bc ( ll_br_cond ( string_data ( vec_at [String] . hd lines 1 ) ) )
    ? | | ! . bc ok ! ( string_eq . bc cond tag ) ( string_eq . bc t_lab . bc e_lab ) { ^ F } {}
    : ~ i seen 0
    : ~ i k 1
    ~ < k 3 {
        : LlBlock blk ( vec_at [LlBlock] . f blocks k )
        : b yes ( string_eq . blk label . bc t_lab )
        ? & ! yes ! ( string_eq . blk label . bc e_lab ) { ^ F } {}
        ? ! ( __tv_clone_blk m ctx fidx f blk ? yes 2 1 ) { ^ F } {}
        = seen | seen ? yes 1 2
        = k + k 1
    }
    ^ == seen 3
}

// Every clone helper of the module proved fresh, into the context's fresh results: the most of
// them that prove one another. Each is taken for fresh, and one whose body does not show it, by
// what is left, is taken out until none is. A call that returns has made its own calls before,
// each of fewer calls within it: by the number of them, each hands back a fresh value; so the
// copy of a value with others of its type in it (`Json`) is one too.
@ tv_clone_fresh_scan LlMod m TvCtx ctx → v {
    : i nf ( vec_len [LlFn] . m fns )
    : ( HashMap String i ) fidx ( map_new [String i] )
    : ~ ( Vec i ) left ( vec_new [i] )
    : ~ i xi 0
    ~ < xi nf {
        : s n ( string_data . ( vec_at [LlFn] . m fns xi ) name )
        ( ll_map_set fidx n xi )
        ? && != 0 ( nurl_str_starts n `__nurl_clone_` ) ! ( ll_map_has . ctx ret_fresh n ) {
            ( vec_push [i] left xi )
            ( ll_map_set . ctx ret_fresh n 1 )
            ( ll_map_set . ctx clone_ok n 1 )
        } {}
        = xi + xi 1
    }
    : ~ b chg T
    ~ chg {
        = chg F
        : ( Vec i ) keep ( vec_new [i] )
        : ~ i k 0
        ~ < k ( vec_len [i] left ) {
            : i fi ( vec_at [i] left k )
            : LlFn f ( vec_at [LlFn] . m fns fi )
            ? ( __tv_clone_fresh m ctx fidx f ) { ( vec_push [i] keep fi ) } {
                ( ll_map_del . ctx ret_fresh ( string_data . f name ) )
                ( ll_map_del . ctx clone_ok ( string_data . f name ) )
                = chg T
            }
            = k + k 1
        }
        = left keep
    }
}

// (AGORA-1969) The functions whose result the core IR calls owned on some calls and lent
// on others, but which say of no call which it is (`@__nurl_hown_pub`): the answer is
// one for every call. Read as one that lends, where its own body, checked so, does hand
// back what it lends on every path; as before where not.
@ __tv_lent_always LlMod m TvCtx ctx → v {
    : ( Vec i ) mute ( tow_mute m ctx )
    : ~ b more T
    : ~ i rounds 0
    ~ & more < rounds 4 {
        = more F
        : ~ i k 0
        ~ < k ( vec_len [i] mute ) {
            : LlFn f ( vec_at [LlFn] . m fns ( vec_at [i] mute k ) )
            : s n ( string_data . f name )
            ? ( ll_map_has . ctx ret_dyn n ) {
                : i fresh ( ll_map_get . ctx ret_fresh n )
                ( ll_map_set . ctx lend_of n ( ll_map_get . ctx dyn_lend n ) )
                ( ll_map_set . ctx lend_whole n 1 )
                ( ll_map_del . ctx ret_dyn n )
                ( ll_map_del . ctx ret_fresh n )
                : TvFnRes r ( tv_check_fn f m ctx F )
                ? == . r status 0 { = more T } {
                    ( ll_map_del . ctx lend_of n )
                    ( ll_map_del . ctx lend_whole n )
                    ( ll_map_set . ctx ret_dyn n 1 )
                    ? >= fresh 0 { ( ll_map_set . ctx ret_fresh n fresh ) } {}
                }
            } {}
            = k + k 1
        }
        = rounds + rounds 1
    }
}

@ tv_check_module LlMod m TvCtx ctx b want_journal ( HashMap String i ) only_fns b filter_only → ( Vec TvFnRes ) {
    // (a slice literal, read as a call: __tv_slice_norm)
    ( ll_map_set . ctx ret_fresh `__tv.slice_literal` 2 )
    ( ll_map_set . ctx known_fn `__tv.slice_literal` 1 )
    // (a handle whose block goes, tv_box.nu: a sink of its one argument)
    ( ll_map_set . ctx known_fn `__tv.let_go` 1 )
    // (…and a value taken out of memory, its place given another: the function's own, tv_put.nu)
    ( ll_map_set . ctx ret_fresh `__tv.take_out` 2 )
    ( ll_map_set . ctx known_fn `__tv.take_out` 1 )
    ( ll_map_set . ctx sink_of `__tv.let_go` ( vec_len [i] . ctx sink_arity ) )
    ( vec_push [i] . ctx sink_arity 1 )
    : ( Vec i ) first ( vec_new [i] )
    ( vec_push [i] first 0 )
    ( vec_push [( Vec i )] . ctx sink_idxs first )
    ( vec_push [( Vec i )] . ctx keep_idxs ( vec_new [i] ) )
    : ~ i xi 0
    ~ < xi ( vec_len [LlFn] . m fns ) { ( ll_map_set . ctx fn_ix ( string_data . ( vec_at [LlFn] . m fns xi ) name ) xi ) = xi + xi 1 }
    ( te_stops m . ctx stops )
    ( tv_clone_fresh_scan m ctx )
    ( tws_asked m ctx )
    // (the helpers' own names there, where both are nurlc's)
    ? ( __tv_hown_canonical m ) { ( ll_map_set . ctx asked `@__nurl_hown_pub` 1 ) ( ll_map_set . ctx asked `@__nurl_ret_own` 1 ) } {}
    ( tow_tellers m ctx )
    ( __tv_lent_always m ctx )
    : ( Vec TvFnRes ) out ( vec_new [TvFnRes] )
    : b journal & want_journal . m has_recover
    : i nf ( vec_len [LlFn] . m fns )
    : ~ i fi 0
    ~ < fi nf {
        : LlFn f ( vec_at [LlFn] . m fns fi )
        : s fnm ( string_data . f name )
        ? | ! filter_only ( ll_map_has only_fns fnm ) {
            : b jn & journal || || ! . ctx has_may_panic ( ll_map_has . ctx under_recover fnm ) ( __tv_copy_journals f )
            ( vec_push [TvFnRes] out ( tv_check_fn f m ctx jn ) )
        } {}
        = fi + fi 1
    }
    ^ out
}
