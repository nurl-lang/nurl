// tv_core.nu — core-IR context (D0b/D0c/D0d/D1) and exact mirror of
// formal/D/Path.lean's abstract domain (`D.Abs`, `D.JOp`, `D.checkCFG`) plus
// `Drops.lean` renderer (AGORA-1017).

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/hashmap.nu`
$ `util.nu`
$ `coreir.nu`
$ `llvm_ir.nu`

// ── Core IR context (D0b/D0c/D0d/D1) ─────────────────────────────────

: TvArmOnly {
    i if_idx
    i total_ifs
    b is_then
    String var_name
}

: TvProtTemp {
    String fn_name
    String callee
    i k
    i n
    String var_name
}

: TvCtx {
    // D0c (--sums): llvm fn -> index in sink_arity / sink_idxs
    ( HashMap String i ) sink_of
    ( Vec i ) sink_arity
    ( Vec ( Vec i ) ) sink_idxs
    // D0c: llvm functions calling `mem_forget`
    ( HashMap String i ) forgets
    // D0b: `fn\tslot` -> var_name (never moved in core IR)
    ( HashMap String i ) prot_of
    ( Vec String ) prot_names
    // D0d: `fn\tslot` -> index in arm_list
    ( HashMap String i ) arm_of
    ( Vec TvArmOnly ) arm_list
    // D0d: never-moved call temporaries
    ( Vec TvProtTemp ) prot_temps
    // D1 (--journal): may-panic & under-recover sets
    b has_may_panic
    ( HashMap String i ) may_panic
    ( HashMap String i ) known_fn
    ( HashMap String i ) under_recover
    // D0c (--sums): llvm functions whose result is a fresh owned value (a
    // summary with no `ret_unowned=1` and no `rviews`): a call result the
    // model tracks as a temporary (AGORA-1017 review)
    ( HashMap String i ) ret_fresh
    // keep a refused function's graph for its refutation (`--refute-lean`)
    b want_ref
    // D0c (--sums): per summary (aligned with sink_arity), the indices that
    // are `keeps=` and not `sink=`: the callee keeps the value, which may
    // still be read through the caller's slot while the keeper lives
    ( Vec ( Vec i ) ) keep_idxs
}

@ tv_ctx_new → TvCtx {
    ^ @ TvCtx {
        ( map_new [String i] )
        ( vec_new [i] )
        ( vec_new [( Vec i )] )
        ( map_new [String i] )
        ( map_new [String i] )
        ( vec_new [String] )
        ( map_new [String i] )
        ( vec_new [TvArmOnly] )
        ( vec_new [TvProtTemp] )
        F
        ( map_new [String i] )
        ( map_new [String i] )
        ( map_new [String i] )
        ( map_new [String i] )
        F
        ( vec_new [( Vec i )] )
    }
}

@ tv_ll_name s core_fn → String {
    ? != 0 ( nurl_str_eq core_fn `main` ) { ^ ( string_from `_nurl_main` ) } {}
    ? != 0 ( nurl_str_starts core_fn `__closure_` ) { ^ ( string_from core_fn ) } {}
    : String o ( string_from `__nurl_fn.` )
    ( string_push_str o core_fn )
    ^ o
}

@ tv_pair_key s a s b → String {
    : String k ( string_from a )
    ( string_push_char k 9 )
    ( string_push_str k b )
    ^ k
}

@ __tv_parse_uint s w → i {
    : ( Slice u ) t ( slice_of_str w )
    : i n ( slice_len [u] t )
    ? == n 0 { ^ -1 } {}
    : ~ i v 0
    : ~ i k 0
    ~ < k n {
        : i c ( slice_byte t k )
        ? ! ( ll_is_digit c ) { ^ -1 } {}
        = v + * v 10 - c 48
        = k + k 1
    }
    ^ v
}

@ tv_vec_has_s ( Vec String ) v s x → b {
    : i n ( vec_len [String] v )
    : ~ i k 0
    ~ < k n {
        ? != 0 ( nurl_str_eq ( string_data ( vec_at [String] v k ) ) x ) { ^ T } {}
        = k + k 1
    }
    ^ F
}

@ tv_vec_has_i ( Vec i ) v i x → b {
    : i n ( vec_len [i] v )
    : ~ i k 0
    ~ < k n {
        ? == ( vec_at [i] v k ) x { ^ T } {}
        = k + k 1
    }
    ^ F
}

// D0c: load `sum` lines (sink=/keeps= indices) and `mem_forget` callers from core IR.
@ tv_ctx_load_sums TvCtx ctx s core_text → v {
    // a line at a time: the core IR's text is not split up front
    : ( Slice u ) ct ( slice_of_str core_text )
    : i ctn ( slice_len [u] ct )
    : ~ i ca 0
    : ~ String cur ( string_new )
    ~ < ca ctn {
        : ~ i cz ca
        ~ & < cz ctn != ( slice_byte ct cz ) 10 { = cz + cz 1 }
        : String raw ( string_new )
        ( string_push_window raw ct ca - cz ca )
        = ca + cz 1
        : ( Vec String ) cols ( string_split raw `\t` )
        : i nc ( vec_len [String] cols )
        ? > nc 0 {
            : s c0 ( string_data ( vec_at [String] cols 0 ) )
            ? & != 0 ( nurl_str_eq c0 `fn` ) > nc 1 {
                = cur ( tv_ll_name ( string_data ( vec_at [String] cols 1 ) ) )
            } {
                ? != 0 ( nurl_str_eq c0 `endfn` ) {
                    = cur ( string_new )
                } {
                    ? & > ( string_len cur ) 0 ( string_contains raw `call mem_forget` ) {
                        ( ll_map_set . ctx forgets ( string_data cur ) 1 )
                    } {}
                }
            }
            ? & != 0 ( nurl_str_eq c0 `sum` ) > nc 2 {
                : i ar ( __tv_parse_uint ( string_data ( vec_at [String] cols 2 ) ) )
                ? >= ar 0 {
                    : ( Vec i ) idxs ( vec_new [i] )
                    : ( Vec i ) sinks_only ( vec_new [i] )
                    : ( Vec i ) keeps_only ( vec_new [i] )
                    : ~ b fresh T
                    : ~ i ci 3
                    ~ < ci nc {
                        : String kv ( string_clone ( vec_at [String] cols ci ) )
                        ? | ( nc_is kv `ret_unowned=1` ) & ( string_starts_with kv `rviews=` ) ! ( nc_is kv `rviews=:` ) { = fresh F } {}
                        : ~ String rest ( string_new )
                        : ~ b is_keep F
                        ? ( string_starts_with kv `sink=` ) {
                            = rest ( string_substr kv 5 - ( string_len kv ) 5 )
                        } {
                            ? ( string_starts_with kv `keeps=` ) {
                                = rest ( string_substr kv 6 - ( string_len kv ) 6 )
                                = is_keep T
                            } {}
                        }
                        ? > ( string_len rest ) 0 {
                            : ( Vec String ) ws ( string_split rest ` ` )
                            : i nw ( vec_len [String] ws )
                            : ~ i wi 0
                            ~ < wi nw {
                                : i idx ( __tv_parse_uint ( string_data ( vec_at [String] ws wi ) ) )
                                ? & >= idx 0 ! ( tv_vec_has_i idxs idx ) {
                                    ( vec_push [i] idxs idx )
                                } {}
                                ? >= idx 0 {
                                    ? is_keep { ( vec_push [i] keeps_only idx ) } { ( vec_push [i] sinks_only idx ) }
                                } {}
                                = wi + wi 1
                            }
                        } {}
                        = ci + ci 1
                    }
                    : String lln ( tv_ll_name ( string_data ( vec_at [String] cols 1 ) ) )
                    : i slot_i ( vec_len [i] . ctx sink_arity )
                    ( ll_map_set . ctx sink_of ( string_data lln ) slot_i )
                    ? fresh { ( ll_map_set . ctx ret_fresh ( string_data lln ) 1 ) } {}
                    ( vec_push [i] . ctx sink_arity ar )
                    ( vec_push [( Vec i )] . ctx sink_idxs idxs )
                    : ( Vec i ) kept ( vec_new [i] )
                    : i nko ( vec_len [i] keeps_only )
                    : ~ i ki 0
                    ~ < ki nko {
                        : i kx ( vec_at [i] keeps_only ki )
                        ? ! ( tv_vec_has_i sinks_only kx ) { ( vec_push [i] kept kx ) } {}
                        = ki + ki 1
                    }
                    ( vec_push [( Vec i )] . ctx keep_idxs kept )
                } {}
            } {}
        } {}
    }
}

// Strip `/...` suffix from a core IR operand word (e.g. `v3/1` -> `v3`).
@ __tv_strip_slash s w → String {
    : ( Slice u ) t ( slice_of_str w )
    : i n ( slice_len [u] t )
    : ~ i k 0
    ~ & < k n != ( slice_byte t k ) 47 { = k + k 1 }
    : String o ( string_new )
    ( string_push_window o t 0 k )
    ^ o
}

// D0b/D0d: pure NURL port of tools/ncore/tvir.py — computes never-moved
// bindings, one-arm moves, and never-moved call temporaries from `core_text`
// and `--g` LLVM IR `g_ll_text`, populating `ctx` (and optionally returning
// the text format for CLI `--print-protect`).
@ tv_ctx_load_protect_ir TvCtx ctx s core_text s g_ll_text → String {
    : CoreIR ir ?? ( core_read core_text ) {
        T x → x
        F _ → { ^ ( string_new ) }
    }
    : ( Vec LlDbgSlot ) dslots ( ll_dbg_slots g_ll_text )
    // Build dropping types set
    : ( HashMap String i ) drops ( map_new [String i] )
    : i nt ( vec_len [CoreTy] . ir tys )
    : ~ i ti 0
    ~ < ti nt {
        : CoreTy ct ( vec_at [CoreTy] . ir tys ti )
        ? ( string_starts_with . ct drops `1` ) {
            ( ll_map_set drops ( string_data . ct name ) 1 )
        } {}
        = ti + ti 1
    }
    // Build core-name sinks map (including `mem_forget` -> {0})
    : ( HashMap String i ) csink_of ( map_new [String i] )
    : ( Vec ( Vec i ) ) csink_idxs ( vec_new [( Vec i )] )
    : ( Vec i ) mf_idx ( vec_new [i] )
    ( vec_push [i] mf_idx 0 )
    ( ll_map_set csink_of `mem_forget` 0 )
    ( vec_push [( Vec i )] csink_idxs mf_idx )
    : i nsm ( vec_len [CoreSum] . ir sums )
    : ~ i si 0
    ~ < si nsm {
        : CoreSum sm ( vec_at [CoreSum] . ir sums si )
        : i nk ( vec_len [String] . sm keys )
        : ~ i existing ( ll_map_get csink_of ( string_data . sm name ) )
        : ( Vec i ) idxs ( vec_new [i] )
        ? >= existing 0 {
            : ( Vec i ) prev ( vec_at [( Vec i )] csink_idxs existing )
            : i np ( vec_len [i] prev )
            : ~ i pi 0
            ~ < pi np { ( vec_push [i] idxs ( vec_at [i] prev pi ) ) = pi + pi 1 }
        } {}
        : ~ i ki 0
        ~ < ki nk {
            : s ky ( string_data ( vec_at [String] . sm keys ki ) )
            ? | != 0 ( nurl_str_eq ky `sink` ) != 0 ( nurl_str_eq ky `keeps` ) {
                : ( Vec String ) ws ( string_split ( vec_at [String] . sm vals ki ) ` ` )
                : i nw ( vec_len [String] ws )
                : ~ i wi 0
                ~ < wi nw {
                    : i idx ( __tv_parse_uint ( string_data ( vec_at [String] ws wi ) ) )
                    ? & >= idx 0 ! ( tv_vec_has_i idxs idx ) { ( vec_push [i] idxs idx ) } {}
                    = wi + wi 1
                }
            } {}
            = ki + ki 1
        }
        ? > ( vec_len [i] idxs ) 0 {
            ( ll_map_set csink_of ( string_data . sm name ) ( vec_len [( Vec i )] csink_idxs ) )
            ( vec_push [( Vec i )] csink_idxs idxs )
        } {}
        = si + si 1
    }
    : String out_txt ( string_new )
    : i nf ( vec_len [CoreFn] . ir fns )
    : ~ i fi 0
    ~ < fi nf {
        : CoreFn fn ( vec_at [CoreFn] . ir fns fi )
        : String lln ( tv_ll_name ( string_data . fn name ) )
        : ( HashMap String i ) moved ( map_new [String i] )
        // Track outermost `if` arm for each moved variable:
        // state: 0 = not moved, >0 = moved in single top-if `(if_idx * 2 + is_else)` encoded as `+1`,
        // -1 = moved outside any `if` or in multiple distinct top-if arms
        : ( HashMap String i ) where_top ( map_new [String i] )
        // Stack: kind (0 = other, 1 = if), if_num, is_else (0/1)
        : ( Vec i ) st_kind ( vec_new [i] )
        : ( Vec i ) st_num ( vec_new [i] )
        : ( Vec i ) st_arm ( vec_new [i] )
        : ~ i nif 0
        : ( HashMap String i ) call_cnt ( map_new [String i] )
        : ( Vec i ) temp_vid ( vec_new [i] )
        : ( Vec String ) temp_cal ( vec_new [String] )
        : ( Vec i ) temp_k ( vec_new [i] )
        : i nlines - ( vec_len [i] . fn wstart ) 1
        : ~ i li 0
        ~ < li nlines {
            : i wa ( vec_at [i] . fn wstart li )
            : i wz ( vec_at [i] . fn wstart + li 1 )
            : i nw - wz wa
            ? > nw 0 {
                : s w0 ( string_data ( vec_at [String] . fn words wa ) )
                ? != 0 ( nurl_str_eq w0 `if` ) {
                    = nif + nif 1
                    ( vec_push [i] st_kind 1 )
                    ( vec_push [i] st_num nif )
                    ( vec_push [i] st_arm 0 )
                } {
                    ? != 0 ( nurl_str_eq w0 `else` ) {
                        : i sn ( vec_len [i] st_kind )
                        ? & > sn 0 == ( vec_at [i] st_kind - sn 1 ) 1 {
                            ( vec_set [i] st_arm - sn 1 1 )
                        } {}
                    } {
                        ? | != 0 ( nurl_str_eq w0 `scope` ) != 0 ( nurl_str_eq w0 `loop` ) {
                            ( vec_push [i] st_kind 0 )
                            ( vec_push [i] st_num 0 )
                            ( vec_push [i] st_arm 0 )
                        } {
                            ? != 0 ( nurl_str_eq w0 `end` ) {
                                ? > ( vec_len [i] st_kind ) 0 {
                                    : ?i _p1 ( vec_pop [i] st_kind )
                                    : ?i _p2 ( vec_pop [i] st_num )
                                    : ?i _p3 ( vec_pop [i] st_arm )
                                } {}
                            } {}
                        }
                    }
                }
                // Outermost `if` on stack (if any)
                : ~ i top_code -1
                : i sn ( vec_len [i] st_kind )
                : ~ i sk 0
                ~ & < sk sn < top_code 0 {
                    ? == ( vec_at [i] st_kind sk ) 1 {
                        = top_code + * ( vec_at [i] st_num sk ) 2 ( vec_at [i] st_arm sk )
                    } {}
                    = sk + sk 1
                }
                // Check if dest is void (`let`/`assign`)
                : ~ b dvoid F
                ? & > nw 1 | != 0 ( nurl_str_eq w0 `let` ) != 0 ( nurl_str_eq w0 `assign` ) {
                    : String ds ( string_clone ( vec_at [String] . fn words + wa 1 ) )
                    : s dstr ( string_data ds )
                    : ~ i did -1
                    ? ( string_starts_with ds `v` ) {
                        = did ( __tv_parse_uint ( string_data ( string_substr ds 1 - ( string_len ds ) 1 ) ) )
                    } {
                        = did ( __tv_parse_uint dstr )
                    }
                    ? >= did 0 {
                        : i vi ( core_var fn did )
                        ? >= vi 0 {
                            ? ( nc_is . ( vec_at [CoreVar] . fn vars vi ) ty `void` ) { = dvoid T } {}
                        } {}
                    } {}
                } {}
                : ( Vec String ) lm ( vec_new [String] )
                : ~ b all_v F
                : ~ i wi 0
                ~ < wi nw {
                    : s tok ( string_data ( vec_at [String] . fn words + wa wi ) )
                    ? & != 0 ( nurl_str_eq tok `use` ) & ! dvoid < + wi 1 nw {
                        ( vec_push [String] lm ( __tv_strip_slash ( string_data ( vec_at [String] . fn words + wa + wi 1 ) ) ) )
                    } {}
                    ? & != 0 ( nurl_str_eq tok `ret` ) < + wi 1 nw {
                        ( vec_push [String] lm ( __tv_strip_slash ( string_data ( vec_at [String] . fn words + wa + wi 1 ) ) ) )
                    } {}
                    ? | | != 0 ( nurl_str_eq tok `agg` ) != 0 ( nurl_str_eq tok `closure` )
                    | != 0 ( nurl_str_eq tok `callind` ) != 0 ( nurl_str_eq tok `opaque` ) {
                        = all_v T
                    } {}
                    ? & != 0 ( nurl_str_eq tok `call` ) < + wi 1 nw {
                        : s cal ( string_data ( vec_at [String] . fn words + wa + wi 1 ) )
                        : i prev_c ( ll_map_get call_cnt cal )
                        : i next_c ? < prev_c 0 1 + prev_c 1
                        ( ll_map_set call_cnt cal next_c )
                        ? & & == wi 2 != 0 ( nurl_str_eq w0 `let` ) > nw 1 {
                            : i tv ( __tv_parse_uint ( string_data ( vec_at [String] . fn words + wa 1 ) ) )
                            ? >= tv 0 {
                                ( vec_push [i] temp_vid tv )
                                ( vec_push [String] temp_cal ( string_from cal ) )
                                ( vec_push [i] temp_k next_c )
                            } {}
                        } {}
                        : i csi ( ll_map_get csink_of cal )
                        ? & >= csi 0 < + wi 2 nw {
                            : ( Vec i ) sidxs ( vec_at [( Vec i )] csink_idxs csi )
                            : i ns ( vec_len [i] sidxs )
                            : ~ i j 0
                            ~ < j ns {
                                : i argi + + wi 3 ( vec_at [i] sidxs j )
                                ? < argi nw {
                                    ( vec_push [String] lm ( __tv_strip_slash ( string_data ( vec_at [String] . fn words + wa argi ) ) ) )
                                } {}
                                = j + j 1
                            }
                        } {}
                    } {}
                    = wi + wi 1
                }
                ? all_v {
                    = wi 0
                    ~ < wi nw {
                        : String op ( __tv_strip_slash ( string_data ( vec_at [String] . fn words + wa wi ) ) )
                        ? ( string_starts_with op `v` ) { ( vec_push [String] lm op ) } {}
                        = wi + wi 1
                    }
                } {}
                : i nlm ( vec_len [String] lm )
                : ~ i mi 0
                ~ < mi nlm {
                    : s mv ( string_data ( vec_at [String] lm mi ) )
                    ( ll_map_set moved mv 1 )
                    // where_top: absent (-1, ll_map_get's answer) = not moved yet;
                    // -2 = moved outside every `if`, or in two arms (no arm
                    // protection, kept by every later move); >= 1 = the one arm.
                    : i prev_w ( ll_map_get where_top mv )
                    ? != prev_w -2 {
                        ? < top_code 0 {
                            ( ll_map_set where_top mv -2 )
                        } {
                            ? == prev_w -1 {
                                ( ll_map_set where_top mv + top_code 1 )
                            } {
                                ? != prev_w + top_code 1 {
                                    ( ll_map_set where_top mv -2 )
                                } {}
                            }
                        }
                    } {}
                    = mi + mi 1
                }
            } {}
            = li + li 1
        }
        // Check variables of `fn`
        : i nvs ( vec_len [i] . fn vids )
        : ~ i vi 0
        ~ < vi nvs {
            : i vr ( vec_at [i] . fn vrec vi )
            : CoreVar cv ( vec_at [CoreVar] . fn vars vr )
            : String vk ( string_from `v` )
            ( string_push_int vk . cv id )
            ? & & == . cv kind 1 > ( string_len . cv name ) 0 ( ll_map_has drops ( string_data . cv ty ) ) {
                : b is_moved ( ll_map_has moved ( string_data vk ) )
                : i wtop ( ll_map_get where_top ( string_data vk ) )
                ? | ! is_moved > wtop 0 {
                    // Resolve slot from `dslots` for (lln, cv.name, cv.line)
                    : ( Vec String ) cand_slots ( vec_new [String] )
                    : ( Vec i ) cand_lines ( vec_new [i] )
                    : i nd ( vec_len [LlDbgSlot] dslots )
                    : ~ i di 0
                    ~ < di nd {
                        : LlDbgSlot ds ( vec_at [LlDbgSlot] dslots di )
                        ? & ( string_eq . ds fn_name lln ) ( string_eq . ds var_name . cv name ) {
                            // dedup (line, slot)
                            : ~ b dup F
                            : i nc ( vec_len [String] cand_slots )
                            : ~ i ci 0
                            ~ < ci nc {
                                ? & == ( vec_at [i] cand_lines ci ) . ds line ( string_eq ( vec_at [String] cand_slots ci ) . ds slot ) {
                                    = dup T
                                } {}
                                = ci + ci 1
                            }
                            ? ! dup {
                                ( vec_push [String] cand_slots ( string_clone . ds slot ) )
                                ( vec_push [i] cand_lines . ds line )
                            } {}
                        } {}
                        = di + di 1
                    }
                    // Count distinct lines; if > 1, narrow to line or line + 1
                    : ~ String resolved ( string_new )
                    : i nc ( vec_len [String] cand_slots )
                    ? == nc 1 {
                        = resolved ( string_clone ( vec_at [String] cand_slots 0 ) )
                    } {
                        ? > nc 1 {
                            : ( Vec String ) filt ( vec_new [String] )
                            : ~ i ci 0
                            ~ < ci nc {
                                : i cl ( vec_at [i] cand_lines ci )
                                ? | == cl . cv line == cl + . cv line 1 {
                                    ( vec_push [String] filt ( string_clone ( vec_at [String] cand_slots ci ) ) )
                                } {}
                                = ci + ci 1
                            }
                            ? == ( vec_len [String] filt ) 1 {
                                = resolved ( string_clone ( vec_at [String] filt 0 ) )
                            } {}
                        } {}
                    }
                    ? > ( string_len resolved ) 0 {
                        : String pk ( tv_pair_key ( string_data lln ) ( string_data resolved ) )
                        ? ! is_moved {
                            ( ll_map_set . ctx prot_of ( string_data pk ) ( vec_len [String] . ctx prot_names ) )
                            ( vec_push [String] . ctx prot_names ( string_clone . cv name ) )
                            ( string_push_str out_txt ( string_data lln ) )
                            ( string_push_char out_txt 32 )
                            ( string_push_str out_txt ( string_data resolved ) )
                            ( string_push_char out_txt 32 )
                            ( string_push_str out_txt ( string_data . cv name ) )
                            ( string_push_char out_txt 10 )
                        } {
                            : i code - wtop 1
                            : i ifn / code 2
                            : b is_t == % code 2 0
                            ( ll_map_set . ctx arm_of ( string_data pk ) ( vec_len [TvArmOnly] . ctx arm_list ) )
                            ( vec_push [TvArmOnly] . ctx arm_list @ TvArmOnly { ifn nif is_t ( string_clone . cv name ) } )
                            ( string_push_str out_txt ( string_data lln ) )
                            ( string_push_char out_txt 32 )
                            ( string_push_str out_txt ( string_data resolved ) )
                            ( string_push_char out_txt 32 )
                            ( string_push_str out_txt ( string_data . cv name ) )
                            ( string_push_str out_txt ` arm:` )
                            ( string_push_int out_txt ifn )
                            ( string_push_char out_txt 58 )
                            ( string_push_int out_txt nif )
                            ( string_push_char out_txt 58 )
                            ( string_push_str out_txt ? is_t `t` `e` )
                            ( string_push_char out_txt 10 )
                        }
                    } {}
                } {}
            } {}
            = vi + vi 1
        }
        // D0d: never-moved call temporaries
        : i ntm ( vec_len [i] temp_vid )
        : ~ i tm 0
        ~ < tm ntm {
            : i vid ( vec_at [i] temp_vid tm )
            : i vr ( core_var fn vid )
            ? >= vr 0 {
                : CoreVar cv ( vec_at [CoreVar] . fn vars vr )
                : String vk ( string_from `v` )
                ( string_push_int vk vid )
                ? & & & != . cv kind 1 == 0 ( string_len . cv name ) ( ll_map_has drops ( string_data . cv ty ) ) ! ( ll_map_has moved ( string_data vk ) ) {
                    : s cal ( string_data ( vec_at [String] temp_cal tm ) )
                    : i tot ( ll_map_get call_cnt cal )
                    : i ki ( vec_at [i] temp_k tm )
                    ( vec_push [TvProtTemp] . ctx prot_temps @ TvProtTemp {
                        ( string_clone lln )
                        ( string_from cal )
                        ki
                        tot
                        ( string_clone vk )
                    } )
                    ( string_push_str out_txt ( string_data lln ) )
                    ( string_push_str out_txt ` call:` )
                    ( string_push_str out_txt cal )
                    ( string_push_char out_txt 58 )
                    ( string_push_int out_txt ki )
                    ( string_push_char out_txt 58 )
                    ( string_push_int out_txt tot )
                    ( string_push_char out_txt 32 )
                    ( string_push_str out_txt ( string_data vk ) )
                    ( string_push_char out_txt 10 )
                } {}
            } {}
            = tm + tm 1
        }
        = fi + fi 1
    }
    ^ out_txt
}

// Parse a pre-computed `--protect FILE` into `ctx`.
@ tv_ctx_load_protect_file TvCtx ctx s prot_text → v {
    : ( Vec String ) ls ( nc_lines prot_text )
    : i nl ( vec_len [String] ls )
    : ~ i k 0
    ~ < k nl {
        : String l ( string_trim ( vec_at [String] ls k ) )
        ? > ( string_len l ) 0 {
            : ( Vec String ) ws ( string_split l ` ` )
            : i nw ( vec_len [String] ws )
            ? & == nw 3 ( string_starts_with ( vec_at [String] ws 1 ) `call:` ) {
                : ( Vec String ) ps ( string_split ( vec_at [String] ws 1 ) `:` )
                ? == ( vec_len [String] ps ) 4 {
                    : i ki ( __tv_parse_uint ( string_data ( vec_at [String] ps 2 ) ) )
                    : i ni ( __tv_parse_uint ( string_data ( vec_at [String] ps 3 ) ) )
                    ? & >= ki 0 >= ni 0 {
                        ( vec_push [TvProtTemp] . ctx prot_temps @ TvProtTemp {
                            ( string_clone ( vec_at [String] ws 0 ) )
                            ( string_clone ( vec_at [String] ps 1 ) )
                            ki
                            ni
                            ( string_clone ( vec_at [String] ws 2 ) )
                        } )
                    } {}
                } {}
            } {
                ? == nw 3 {
                    : String pk ( tv_pair_key ( string_data ( vec_at [String] ws 0 ) ) ( string_data ( vec_at [String] ws 1 ) ) )
                    ( ll_map_set . ctx prot_of ( string_data pk ) ( vec_len [String] . ctx prot_names ) )
                    ( vec_push [String] . ctx prot_names ( string_clone ( vec_at [String] ws 2 ) ) )
                } {
                    ? & == nw 4 ( string_starts_with ( vec_at [String] ws 3 ) `arm:` ) {
                        : ( Vec String ) ps ( string_split ( vec_at [String] ws 3 ) `:` )
                        ? == ( vec_len [String] ps ) 4 {
                            : i ii ( __tv_parse_uint ( string_data ( vec_at [String] ps 1 ) ) )
                            : i ni ( __tv_parse_uint ( string_data ( vec_at [String] ps 2 ) ) )
                            : s arm ( string_data ( vec_at [String] ps 3 ) )
                            ? & & >= ii 0 >= ni 0 | != 0 ( nurl_str_eq arm `t` ) != 0 ( nurl_str_eq arm `e` ) {
                                : String pk ( tv_pair_key ( string_data ( vec_at [String] ws 0 ) ) ( string_data ( vec_at [String] ws 1 ) ) )
                                ( ll_map_set . ctx arm_of ( string_data pk ) ( vec_len [TvArmOnly] . ctx arm_list ) )
                                ( vec_push [TvArmOnly] . ctx arm_list @ TvArmOnly { ii ni != 0 ( nurl_str_eq arm `t` ) ( string_clone ( vec_at [String] ws 2 ) ) } )
                            } {}
                        } {}
                    } {}
                }
            }
        } {}
        = k + k 1
    }
}

// Pure-NURL fallback matching `nurlc --may-panic=` (`__mp_query` /
// `rt_starts_panic` in compiler/nurlc.nu) so `certify` and `verify`
// require no `nurlc` subprocess even for programs that use `recover`.
// Returns -1 for `?` (thunked / closure-env), 1 for `T`, 0 for `F`.
@ __tv_rt_may_panic s nm → i {
    ? | != 0 ( nurl_str_starts nm `nurl_vec_drop` ) != 0 ( nurl_str_starts nm `nurl_vec_clone` ) { ^ -1 } {}
    ? != 0 ( nurl_str_starts nm `nurl_closure_` ) {
        ? | | | | | | != 0 ( nurl_str_eq nm `nurl_closure_drop` )
        != 0 ( nurl_str_eq nm `nurl_closure_slice_drop` )
        != 0 ( nurl_str_eq nm `nurl_closure_clone` )
        != 0 ( nurl_str_eq nm `nurl_closure_adopt` )
        != 0 ( nurl_str_eq nm `nurl_closure_own_copy` )
        != 0 ( nurl_str_eq nm `nurl_closure_own` )
        != 0 ( nurl_str_eq nm `nurl_closure_send_check` ) { ^ -1 } {}
    } {}
    ? | | != 0 ( nurl_str_eq nm `nurl_panic` ) != 0 ( nurl_str_eq nm `nurl_panic_index` ) != 0 ( nurl_str_eq nm `nurl_sendck_end` ) { ^ 1 } {}
    ? & != 0 ( nurl_str_starts nm `nurl_cpu_` ) != 0 ( nurl_str_ends nm `_missing` ) { ^ 1 } {}
    ? != 0 ( nurl_str_starts nm `nurl_rwlock_` ) {
        ^ ? | != 0 ( nurl_str_eq nm `nurl_rwlock_rdlock` ) != 0 ( nurl_str_eq nm `nurl_rwlock_wrlock` ) 1 0
    } {}
    ? != 0 ( nurl_str_starts nm `nurl_lk_` ) {
        ^ ? | | != 0 ( nurl_str_eq nm `nurl_lk_enter` ) != 0 ( nurl_str_eq nm `nurl_lk_take` ) != 0 ( nurl_str_eq nm `nurl_lk_await` ) 1 0
    } {}
    ? | != 0 ( nurl_str_eq nm `nurl_mutex_lock` ) != 0 ( nurl_str_eq nm `nurl_mutex_unlock` ) { ^ 1 } {}
    ? | != 0 ( nurl_str_starts nm `nurl_call_code` ) != 0 ( nurl_str_starts nm `nurl_cpu_launch` ) { ^ 1 } {}
    ? | | >= ( nurl_str_find nm `fiber` ) 0 >= ( nurl_str_find nm `park` ) 0 >= ( nurl_str_find nm `yield` ) 0 { ^ 1 } {}
    ? | >= ( nurl_str_find nm `sched` ) 0 >= ( nurl_str_find nm `async` ) 0 { ^ 1 } {}
    ^ 0
}

// D1: pure NURL port of tvdrops.py's `may_panic_set`.
@ tv_ctx_load_may_panic inout TvCtx ctx s core_text s ll_text s nurlc → v {
    : CoreIR ir ?? ( core_read core_text ) {
        T x → x
        F _ → { ^ }
    }
    : i nf ( vec_len [CoreFn] . ir fns )
    : ( HashMap String i ) fn_idx ( map_new [String i] )
    : ( Vec b ) fn_mp ( vec_new [b] )
    : ( Vec b ) fn_ind ( vec_new [b] )
    : ( Vec ( Vec String ) ) fn_calls ( vec_new [( Vec String )] )
    : ( Vec String ) roots ( vec_new [String] )
    : ~ b all_under F
    : ~ i fi 0
    ~ < fi nf {
        : CoreFn fn ( vec_at [CoreFn] . ir fns fi )
        ( ll_map_set fn_idx ( string_data . fn name ) fi )
        ( vec_push [b] fn_mp != 0 % / . fn flags 8 2 )
        ( vec_push [b] fn_ind F )
        ( vec_push [( Vec String )] fn_calls ( vec_new [String] ) )
        = fi + fi 1
    }
    = fi 0
    ~ < fi nf {
        : CoreFn fn ( vec_at [CoreFn] . ir fns fi )
        : ( HashMap String i ) clo_of ( map_new [String i] )
        : ( Vec String ) clo_names ( vec_new [String] )
        : ( Vec String ) calls ( vec_at [( Vec String )] fn_calls fi )
        : i nl - ( vec_len [i] . fn wstart ) 1
        : ~ i li 0
        ~ < li nl {
            : i wa ( vec_at [i] . fn wstart li )
            : i wz ( vec_at [i] . fn wstart + li 1 )
            : i nw - wz wa
            ? & >= nw 4 & ( nc_is ( vec_at [String] . fn words wa ) `let` ) ( nc_is ( vec_at [String] . fn words + wa 2 ) `closure` ) {
                : String vk ( string_from `v` )
                ( string_push_str vk ( string_data ( vec_at [String] . fn words + wa 1 ) ) )
                ( ll_map_set clo_of ( string_data vk ) ( vec_len [String] clo_names ) )
                ( vec_push [String] clo_names ( string_clone ( vec_at [String] . fn words + wa 3 ) ) )
            } {}
            : ~ i wi 0
            ~ < wi nw {
                : s tok ( string_data ( vec_at [String] . fn words + wa wi ) )
                ? & != 0 ( nurl_str_eq tok `recover` ) & > wi 0 & ( nc_is ( vec_at [String] . fn words + wa - wi 1 ) `call` ) < + wi 2 nw {
                    : s rarg ( string_data ( vec_at [String] . fn words + wa + wi 2 ) )
                    : i ci ( ll_map_get clo_of rarg )
                    ? >= ci 0 {
                        ( vec_push [String] roots ( string_clone ( vec_at [String] clo_names ci ) ) )
                    } {
                        = all_under T
                    }
                } {}
                ? != 0 ( nurl_str_eq tok `callind` ) {
                    ( vec_set [b] fn_ind fi T )
                    ( vec_set [b] fn_mp fi T )
                } {}
                ? != 0 ( nurl_str_eq tok `opaque` ) {
                    ( vec_set [b] fn_mp fi T )
                } {}
                ? & != 0 ( nurl_str_eq tok `call` ) < + wi 1 nw {
                    ( vec_push [String] calls ( string_clone ( vec_at [String] . fn words + wa + wi 1 ) ) )
                } {}
                = wi + wi 1
            }
            = li + li 1
        }
        = fi + fi 1
    }
    // Collect external callees (not in fn_idx), plus `@nurl_\w+(` from ll_text
    : ( HashMap String i ) ext_seen ( map_new [String i] )
    : ( Vec String ) ext ( vec_new [String] )
    = fi 0
    ~ < fi nf {
        : ( Vec String ) calls ( vec_at [( Vec String )] fn_calls fi )
        : i nc ( vec_len [String] calls )
        : ~ i ci 0
        ~ < ci nc {
            : s cal ( string_data ( vec_at [String] calls ci ) )
            ? & ! ( ll_map_has fn_idx cal ) ! ( ll_map_has ext_seen cal ) {
                ( ll_map_set ext_seen cal 1 )
                ( vec_push [String] ext ( string_from cal ) )
            } {}
            = ci + ci 1
        }
        = fi + fi 1
    }
    // Scan ll_text for `@nurl_\w+(` on call lines (a line at a time: the
    // module's text is not split up front)
    : ( Slice u ) lt ( slice_of_str ll_text )
    : i ltn ( slice_len [u] lt )
    : ~ i la 0
    ~ < la ltn {
        : ~ i lz la
        ~ & < lz ltn != ( slice_byte lt lz ) 10 { = lz + lz 1 }
        : String l ( string_new )
        ( string_push_window l lt la - lz la )
        = la + lz 1
        ? & ( string_contains l `call ` ) ( string_contains l `@nurl_` ) {
            : LlCall pc ( ll_parse_call ( string_data l ) )
            ? & . pc has_callee ( string_starts_with . pc callee `@nurl_` ) {
                : String nm ( string_substr . pc callee 1 - ( string_len . pc callee ) 1 )
                ? & ! ( ll_map_has fn_idx ( string_data nm ) ) ! ( ll_map_has ext_seen ( string_data nm ) ) {
                    ( ll_map_set ext_seen ( string_data nm ) 1 )
                    ( vec_push [String] ext nm )
                } {}
            } {}
        } {}
    }
    // Query `nurlc --may-panic=...` when `nurlc` is provided; otherwise use
    // the built-in runtime table (`__tv_rt_may_panic`, matching `nurlc`).
    : ( HashMap String i ) ans ( map_new [String i] )
    : i next ( vec_len [String] ext )
    ? > next 0 {
        ? > ( nurl_str_len nurlc ) 0 {
            ( nc_sort ext )
            : String flag ( string_from `--may-panic=` )
            : ~ i ei 0
            ~ < ei next {
                ? > ei 0 { ( string_push_char flag 44 ) } {}
                ( string_push_str flag ( string_data ( vec_at [String] ext ei ) ) )
                = ei + ei 1
            }
            : ( Vec String ) args ( vec_new [String] )
            ( vec_push [String] args flag )
            : Run r ( nc_run nurlc args )
            ? . r started {
                : ( Vec String ) ols ( nc_lines ( string_data . r out ) )
                : i nol ( vec_len [String] ols )
                : ~ i oi 0
                ~ < oi nol {
                    : String ol ( string_trim ( vec_at [String] ols oi ) )
                    : ( Vec String ) ws ( string_split ol ` ` )
                    ? == ( vec_len [String] ws ) 2 {
                        : s vs ( string_data ( vec_at [String] ws 1 ) )
                        ? | != 0 ( nurl_str_eq vs `T` ) != 0 ( nurl_str_eq vs `F` ) {
                            : i v ? != 0 ( nurl_str_eq vs `T` ) 1 0
                            ( ll_map_set ans ( string_data ( vec_at [String] ws 0 ) ) v )
                        } {}
                    } {}
                    = oi + oi 1
                }
            } {}
        } {
            : ~ i ei 0
            ~ < ei next {
                : s en ( string_data ( vec_at [String] ext ei ) )
                : i v ( __tv_rt_may_panic en )
                ? >= v 0 { ( ll_map_set ans en v ) } {}
                = ei + ei 1
            }
        }
    } {}
    // Seed mp and known
    : ( HashMap String i ) mp ( map_new [String i] )
    = fi 0
    ~ < fi nf {
        : s fnm ( string_data . ( vec_at [CoreFn] . ir fns fi ) name )
        ( ll_map_set . ctx known_fn fnm 1 )
        : String lln ( tv_ll_name fnm )
        ( ll_map_set . ctx known_fn ( string_data lln ) 1 )
        ? ( vec_at [b] fn_mp fi ) {
            ( ll_map_set mp fnm 1 )
        } {}
        = fi + fi 1
    }
    : ~ i ei 0
    ~ < ei next {
        : s en ( string_data ( vec_at [String] ext ei ) )
        : i av ( ll_map_get ans en )
        ? >= av 0 {
            ( ll_map_set . ctx known_fn en 1 )
            : String lln ( tv_ll_name en )
            ( ll_map_set . ctx known_fn ( string_data lln ) 1 )
            ? == av 1 { ( ll_map_set mp en 1 ) } {}
        } {
            ( ll_map_set mp en 1 )
        }
        = ei + ei 1
    }
    // Transitive closure of mp
    : ~ b changed T
    ~ changed {
        = changed F
        = fi 0
        ~ < fi nf {
            : s fnm ( string_data . ( vec_at [CoreFn] . ir fns fi ) name )
            ? ! ( ll_map_has mp fnm ) {
                : ( Vec String ) calls ( vec_at [( Vec String )] fn_calls fi )
                : i nc ( vec_len [String] calls )
                : ~ i ci 0
                ~ < ci nc {
                    ? ( ll_map_has mp ( string_data ( vec_at [String] calls ci ) ) ) {
                        ( ll_map_set mp fnm 1 )
                        = changed T
                        = ci nc
                    } {
                        = ci + ci 1
                    }
                }
            } {}
            = fi + fi 1
        }
    }
    // Populate ctx.may_panic (both raw and __nurl_fn. names)
    = fi 0
    ~ < fi nf {
        : s fnm ( string_data . ( vec_at [CoreFn] . ir fns fi ) name )
        ? ( ll_map_has mp fnm ) {
            ( ll_map_set . ctx may_panic fnm 1 )
            : String lln ( tv_ll_name fnm )
            ( ll_map_set . ctx may_panic ( string_data lln ) 1 )
        } {}
        = fi + fi 1
    }
    = ei 0
    ~ < ei next {
        : s en ( string_data ( vec_at [String] ext ei ) )
        ? ( ll_map_has mp en ) {
            ( ll_map_set . ctx may_panic en 1 )
            : String lln ( tv_ll_name en )
            ( ll_map_set . ctx may_panic ( string_data lln ) 1 )
        } {}
        = ei + ei 1
    }
    // Compute under_recover
    ? all_under {
        = fi 0
        ~ < fi nf {
            : s fnm ( string_data . ( vec_at [CoreFn] . ir fns fi ) name )
            ( ll_map_set . ctx under_recover fnm 1 )
            : String lln ( tv_ll_name fnm )
            ( ll_map_set . ctx under_recover ( string_data lln ) 1 )
            = fi + fi 1
        }
    } {
        : ( Vec String ) work ( vec_new [String] )
        : i nr ( vec_len [String] roots )
        : ~ i ri 0
        ~ < ri nr {
            ( vec_push [String] work ( string_clone ( vec_at [String] roots ri ) ) )
            = ri + ri 1
        }
        ~ > ( vec_len [String] work ) 0 {
            : String cur_w ?? ( vec_pop [String] work ) { T x → x F → ( string_new ) }
            : s cw ( string_data cur_w )
            ? ! ( ll_map_has . ctx under_recover cw ) {
                ( ll_map_set . ctx under_recover cw 1 )
                : String lln ( tv_ll_name cw )
                ( ll_map_set . ctx under_recover ( string_data lln ) 1 )
                : i idx ( ll_map_get fn_idx cw )
                ? >= idx 0 {
                    : ( Vec String ) calls ( vec_at [( Vec String )] fn_calls idx )
                    : i nc ( vec_len [String] calls )
                    : ~ i ci 0
                    ~ < ci nc {
                        : s cal ( string_data ( vec_at [String] calls ci ) )
                        ? ( ll_map_has fn_idx cal ) {
                            ( vec_push [String] work ( string_from cal ) )
                        } {}
                        = ci + ci 1
                    }
                    ? ( vec_at [b] fn_ind idx ) {
                        : ~ i j 0
                        ~ < j nf {
                            : String jn ( string_clone . ( vec_at [CoreFn] . ir fns j ) name )
                            ? ( string_starts_with jn `__closure` ) {
                                ( vec_push [String] work jn )
                            } {}
                            = j + j 1
                        }
                    } {}
                } {}
            } {}
        }
    }
    = . ctx has_may_panic T
}

// ── Mirror of formal/D/Path.lean's abstract domain ───────────────────

: i SS_EMPTY 0
: i SS_CLEARED 1
: i SS_REL 2
: i SS_LENT 3
: i SS_LIVE 4
: i SS_MAYBE_F 5
: i SS_MAYBE_T 6

: i OP_NEW 0
: i OP_PUT 1
: i OP_LENT 2
: i OP_CLR 3
: i OP_SINK 4
: i OP_COPY 5
: i OP_OFF 6
: i OP_DROP 7
: i OP_DROPFORCE 8
: i OP_READ 9
: i OP_JPUSH 10
: i OP_JFORGET 11
: i OP_PANICPT 12

: TvOp {
    i kind
    i a
    i b
}

: TvAbs {
    ( Vec i ) sk
    ( Vec i ) sg
    ( Vec i ) jr
    i nextG
}

: TvBlock {
    ( Vec TvOp ) ops
    ( Vec i ) succs
    b is_ret
}

: TvFnRes {
    String name
    // 0 = validated/proved-path-model, 1 = unsupported, 2 = mismatch
    i status
    String reason
    b journal_checked
    i n_slots
    ( Vec TvBlock ) cfg
    ( Vec TvAbs ) invs
    // a refused function's protections (AGORA-1056): slots the core IR never
    // moves (or moves on one arm), and the blocks each may be handed on in
    ( Vec i ) prot_s
    ( Vec ( Vec i ) ) prot_b
}

@ tv_abs_init i n → TvAbs {
    : ( Vec i ) sk ( vec_new [i] )
    : ( Vec i ) sg ( vec_new [i] )
    : ~ i k 0
    ~ < k n {
        ( vec_push [i] sk SS_EMPTY )
        ( vec_push [i] sg -1 )
        = k + k 1
    }
    ^ @ TvAbs { sk sg ( vec_new [i] ) 0 }
}

@ tv_abs_clone TvAbs a → TvAbs {
    : i n ( vec_len [i] . a sk )
    : ( Vec i ) sk ( vec_new [i] )
    : ( Vec i ) sg ( vec_new [i] )
    : ~ i k 0
    ~ < k n {
        ( vec_push [i] sk ( vec_at [i] . a sk k ) )
        ( vec_push [i] sg ( vec_at [i] . a sg k ) )
        = k + k 1
    }
    : i nj ( vec_len [i] . a jr )
    : ( Vec i ) jr ( vec_new [i] )
    = k 0
    ~ < k nj {
        ( vec_push [i] jr ( vec_at [i] . a jr k ) )
        = k + k 1
    }
    ^ @ TvAbs { sk sg jr . a nextG }
}

@ tv_abs_pad TvAbs a i target_n → v {
    ~ < ( vec_len [i] . a sk ) target_n {
        ( vec_push [i] . a sk SS_EMPTY )
        ( vec_push [i] . a sg -1 )
    }
}

@ tv_ss_grp TvAbs a i s → i {
    : i k ( vec_at [i] . a sk s )
    ? >= k SS_LIVE { ^ ( vec_at [i] . a sg s ) } {}
    ^ -1
}

@ tv_has_other_grp TvAbs a i s i g → b {
    : i n ( vec_len [i] . a sk )
    : ~ i t 0
    ~ < t n {
        ? & != t s == ( tv_ss_grp a t ) g { ^ T } {}
        = t + t 1
    }
    ^ F
}

@ tv_can_overwrite TvAbs a i s → b {
    ? | < s 0 >= s ( vec_len [i] . a sk ) { ^ F } {}
    : i g ( tv_ss_grp a s )
    ? >= g 0 { ^ ( tv_has_other_grp a s g ) } {}
    ^ T
}

@ tv_kill_grp TvAbs a i g → v {
    : i n ( vec_len [i] . a sk )
    : ~ i t 0
    ~ < t n {
        ? == ( tv_ss_grp a t ) g {
            ( vec_set [i] . a sk t SS_REL )
            ( vec_set [i] . a sg t -1 )
        } {}
        = t + t 1
    }
}

@ tv_kill_grp_except TvAbs a i s i g i ns → v {
    : i n ( vec_len [i] . a sk )
    : ~ i t 0
    ~ < t n {
        ? == t s {
            ( vec_set [i] . a sk t ns )
            ( vec_set [i] . a sg t -1 )
        } {
            ? == ( tv_ss_grp a t ) g {
                ( vec_set [i] . a sk t SS_REL )
                ( vec_set [i] . a sg t -1 )
            } {}
        }
        = t + t 1
    }
}

@ tv_panic_ok TvAbs a → b {
    : i n ( vec_len [i] . a sk )
    : i nj ( vec_len [i] . a jr )
    : ( Vec i ) jr_grps ( vec_new [i] )
    : ~ i k 0
    ~ < k nj {
        : i s ( vec_at [i] . a jr k )
        ? | < s 0 >= s n { ^ F } {}
        ? == ( vec_at [i] . a sk s ) SS_REL { ^ F } {}
        : i g ( tv_ss_grp a s )
        ? >= g 0 {
            ? ( tv_vec_has_i jr_grps g ) { ^ F } {}
            ( vec_push [i] jr_grps g )
        } {}
        = k + k 1
    }
    : ~ i s 0
    ~ < s n {
        : i g ( tv_ss_grp a s )
        ? & >= g 0 ! ( tv_vec_has_i jr_grps g ) { ^ F } {}
        = s + s 1
    }
    ^ T
}

@ tv_ret_ok TvAbs a → b {
    ? > ( vec_len [i] . a jr ) 0 { ^ F } {}
    : i n ( vec_len [i] . a sk )
    : ~ i s 0
    ~ < s n {
        ? >= ( tv_ss_grp a s ) 0 { ^ F } {}
        = s + s 1
    }
    ^ T
}

// In-place step matching `D.stepAbs` in formal/D/Path.lean.
// Returns T on success, F on failure.
@ tv_step_abs inout TvAbs a TvOp op → b {
    : i n ( vec_len [i] . a sk )
    : i k . op kind
    : i s . op a
    ? == k OP_NEW {
        ? ! ( tv_can_overwrite a s ) { ^ F } {}
        ( vec_set [i] . a sk s SS_LIVE )
        ( vec_set [i] . a sg s . a nextG )
        = . a nextG + . a nextG 1
        ^ T
    } {}
    ? == k OP_PUT {
        ? ! ( tv_can_overwrite a s ) { ^ F } {}
        ( vec_set [i] . a sk s SS_EMPTY )
        ( vec_set [i] . a sg s -1 )
        ^ T
    } {}
    ? == k OP_LENT {
        ? ! ( tv_can_overwrite a s ) { ^ F } {}
        ( vec_set [i] . a sk s SS_LENT )
        ( vec_set [i] . a sg s -1 )
        ^ T
    } {}
    ? == k OP_CLR {
        ? | < s 0 >= s n { ^ F } {}
        : i sk0 ( vec_at [i] . a sk s )
        ? | | == sk0 SS_EMPTY == sk0 SS_CLEARED == sk0 SS_LENT { ^ T } {}
        : i g ( tv_ss_grp a s )
        ? >= g 0 {
            ( tv_kill_grp_except a s g SS_CLEARED )
            ^ T
        } {}
        ^ F
    } {}
    ? == k OP_SINK {
        ? | < s 0 >= s n { ^ F } {}
        ? == ( vec_at [i] . a sk s ) SS_LIVE {
            ( tv_kill_grp a ( vec_at [i] . a sg s ) )
            ^ T
        } {}
        ^ F
    } {}
    ? == k OP_COPY {
        : i src . op b
        ? | ! ( tv_can_overwrite a s ) | < src 0 >= src n { ^ F } {}
        ( vec_set [i] . a sk s ( vec_at [i] . a sk src ) )
        ( vec_set [i] . a sg s ( vec_at [i] . a sg src ) )
        ^ T
    } {}
    ? == k OP_OFF {
        ? | < s 0 >= s n { ^ F } {}
        : i sk0 ( vec_at [i] . a sk s )
        ? == sk0 SS_EMPTY { ^ T } {}
        ? | | == sk0 SS_CLEARED == sk0 SS_REL == sk0 SS_LENT {
            ( vec_set [i] . a sk s SS_CLEARED )
            ( vec_set [i] . a sg s -1 )
            ^ T
        } {}
        : i g ( tv_ss_grp a s )
        ? & >= g 0 ( tv_has_other_grp a s g ) {
            ( vec_set [i] . a sk s SS_CLEARED )
            ( vec_set [i] . a sg s -1 )
            ^ T
        } {}
        ^ F
    } {}
    ? == k OP_DROP {
        ? | < s 0 >= s n { ^ F } {}
        : i sk0 ( vec_at [i] . a sk s )
        ? | | == sk0 SS_EMPTY == sk0 SS_CLEARED == sk0 SS_LENT { ^ T } {}
        : i g ( tv_ss_grp a s )
        ? >= g 0 {
            ( tv_kill_grp a g )
            ^ T
        } {}
        ^ F
    } {}
    ? == k OP_DROPFORCE {
        ? | < s 0 >= s n { ^ F } {}
        ? == ( vec_at [i] . a sk s ) SS_LIVE {
            ( tv_kill_grp a ( vec_at [i] . a sg s ) )
            ^ T
        } {}
        ^ F
    } {}
    ? == k OP_READ {
        ? | < s 0 >= s n { ^ F } {}
        : i sk0 ( vec_at [i] . a sk s )
        ^ | | == sk0 SS_EMPTY == sk0 SS_LENT | == sk0 SS_LIVE == sk0 SS_MAYBE_T
    } {}
    ? == k OP_JPUSH {
        : i f . op b
        ? | | < s 0 >= s n | != f s ( tv_vec_has_i . a jr s ) { ^ F } {}
        // Prepend `s` to `a.jr` (matches `s :: abs.jr`)
        : ( Vec i ) njr ( vec_new [i] )
        ( vec_push [i] njr s )
        : i nj ( vec_len [i] . a jr )
        : ~ i ji 0
        ~ < ji nj { ( vec_push [i] njr ( vec_at [i] . a jr ji ) ) = ji + ji 1 }
        = . a jr njr
        ^ T
    } {}
    ? == k OP_JFORGET {
        ? | < s 0 >= s n { ^ F } {}
        : ( Vec i ) njr ( vec_new [i] )
        : i nj ( vec_len [i] . a jr )
        : ~ i ji 0
        ~ < ji nj {
            : i x ( vec_at [i] . a jr ji )
            ? != x s { ( vec_push [i] njr x ) } {}
            = ji + ji 1
        }
        = . a jr njr
        ^ T
    } {}
    ? == k OP_PANICPT {
        ^ ( tv_panic_ok a )
    } {}
    ^ F
}

// Exact mirror of `D.subAbs` in formal/D/Path.lean.
@ tv_sub_abs TvAbs a TvAbs b → b {
    : i n ( vec_len [i] . a sk )
    ? != n ( vec_len [i] . b sk ) { ^ F } {}
    : i nj ( vec_len [i] . a jr )
    ? != nj ( vec_len [i] . b jr ) { ^ F } {}
    : ~ i ji 0
    ~ < ji nj {
        ? != ( vec_at [i] . a jr ji ) ( vec_at [i] . b jr ji ) { ^ F } {}
        = ji + ji 1
    }
    // Pair active groups
    : ( Vec i ) p1 ( vec_new [i] )
    : ( Vec i ) p2 ( vec_new [i] )
    : ~ i s 0
    ~ < s n {
        : i ga ( tv_ss_grp a s )
        : i gb ( tv_ss_grp b s )
        ? & >= gb 0 >= gb . b nextG { ^ F } {}
        ? & >= ga 0 >= gb 0 {
            ( vec_push [i] p1 ga )
            ( vec_push [i] p2 gb )
        } {}
        = s + s 1
    }
    : i np ( vec_len [i] p1 )
    // mapInjective
    : ~ i i0 0
    ~ < i0 np {
        : ~ i i1 0
        ~ < i1 np {
            : b e1 == ( vec_at [i] p1 i0 ) ( vec_at [i] p1 i1 )
            : b e2 == ( vec_at [i] p2 i0 ) ( vec_at [i] p2 i1 )
            ? != e1 e2 { ^ F } {}
            = i1 + i1 1
        }
        = i0 + i0 1
    }
    // subSlot per slot
    = s 0
    ~ < s n {
        : i ka ( vec_at [i] . a sk s )
        : i kb ( vec_at [i] . b sk s )
        : i ga ( tv_ss_grp a s )
        : i gb ( tv_ss_grp b s )
        : ~ b ok F
        ? == ka SS_EMPTY {
            ? | | == kb SS_EMPTY == kb SS_CLEARED == kb SS_REL { = ok T } {
                ? | == kb SS_MAYBE_F == kb SS_MAYBE_T { = ok ! ( tv_vec_has_i p2 gb ) } {}
            }
        } {
            ? == ka SS_CLEARED {
                ? | == kb SS_CLEARED == kb SS_REL { = ok T } {
                    ? == kb SS_MAYBE_F { = ok ! ( tv_vec_has_i p2 gb ) } {}
                }
            } {
                ? == ka SS_REL {
                    ? == kb SS_REL { = ok T } {}
                } {
                    ? == ka SS_LENT {
                        ? | == kb SS_LENT == kb SS_CLEARED { = ok T } {
                            ? | == kb SS_MAYBE_F == kb SS_MAYBE_T { = ok ! ( tv_vec_has_i p2 gb ) } {}
                        }
                    } {
                        ? == ka SS_LIVE {
                            ? >= kb SS_LIVE {
                                : ~ i pi 0
                                ~ < pi np {
                                    ? & == ( vec_at [i] p1 pi ) ga == ( vec_at [i] p2 pi ) gb { = ok T } {}
                                    = pi + pi 1
                                }
                            } {}
                        } {
                            // SS_MAYBE_F or SS_MAYBE_T
                            ? | == kb SS_MAYBE_F & == kb SS_MAYBE_T == ka SS_MAYBE_T {
                                : ~ i pi 0
                                ~ < pi np {
                                    ? & == ( vec_at [i] p1 pi ) ga == ( vec_at [i] p2 pi ) gb { = ok T } {}
                                    = pi + pi 1
                                }
                            } {}
                        }
                    }
                }
            }
        }
        ? ! ok { ^ F } {}
        = s + s 1
    }
    ^ T
}

// Join two `TvAbs` states so both `tv_sub_abs(a, j)` and `tv_sub_abs(b, j)` hold.
@ tv_join_abs TvAbs a TvAbs b → ?TvAbs {
    : i n ( vec_len [i] . a sk )
    ? != n ( vec_len [i] . b sk ) { ^ @ ?TvAbs { F } } {}
    : i nj ( vec_len [i] . a jr )
    ? != nj ( vec_len [i] . b jr ) { ^ @ ?TvAbs { F } } {}
    : ~ i ji 0
    ~ < ji nj {
        ? != ( vec_at [i] . a jr ji ) ( vec_at [i] . b jr ji ) { ^ @ ?TvAbs { F } } {}
        = ji + ji 1
    }
    // Check paired active groups form a bijection, assign fresh group ids
    : ( Vec i ) pa ( vec_new [i] )
    : ( Vec i ) pb ( vec_new [i] )
    : ( Vec i ) pg ( vec_new [i] )
    : ~ i next_g 0
    : ~ i s 0
    ~ < s n {
        : i ga ( tv_ss_grp a s )
        : i gb ( tv_ss_grp b s )
        ? & >= ga 0 >= gb 0 {
            : ~ i found -1
            : i np ( vec_len [i] pa )
            : ~ i pi 0
            ~ < pi np {
                : b ea == ( vec_at [i] pa pi ) ga
                : b eb == ( vec_at [i] pb pi ) gb
                ? & ea eb { = found pi } {
                    ? | ea eb { ^ @ ?TvAbs { F } } {}
                }
                = pi + pi 1
            }
            ? < found 0 {
                ( vec_push [i] pa ga )
                ( vec_push [i] pb gb )
                ( vec_push [i] pg next_g )
                = next_g + next_g 1
            } {}
        } {}
        = s + s 1
    }
    // Unpaired active groups in `a` and `b`
    : ( Vec i ) ua_k ( vec_new [i] )
    : ( Vec i ) ua_g ( vec_new [i] )
    : ( Vec i ) ub_k ( vec_new [i] )
    : ( Vec i ) ub_g ( vec_new [i] )
    : ( Vec i ) jsk ( vec_new [i] )
    : ( Vec i ) jsg ( vec_new [i] )
    = s 0
    ~ < s n {
        : i ka ( vec_at [i] . a sk s )
        : i kb ( vec_at [i] . b sk s )
        : i ga ( tv_ss_grp a s )
        : i gb ( tv_ss_grp b s )
        ? & >= ga 0 >= gb 0 {
            // Find assigned fresh group
            : ~ i fg 0
            : i np ( vec_len [i] pa )
            : ~ i pi 0
            ~ < pi np {
                ? & == ( vec_at [i] pa pi ) ga == ( vec_at [i] pb pi ) gb { = fg ( vec_at [i] pg pi ) } {}
                = pi + pi 1
            }
            : ~ i fk SS_MAYBE_F
            ? & == ka SS_LIVE == kb SS_LIVE { = fk SS_LIVE } {
                ? & | == ka SS_LIVE == ka SS_MAYBE_T | == kb SS_LIVE == kb SS_MAYBE_T { = fk SS_MAYBE_T } {}
            }
            ( vec_push [i] jsk fk )
            ( vec_push [i] jsg fg )
        } {
            ? >= ga 0 {
                // `a` active, `b` inactive
                ? == kb SS_REL { ^ @ ?TvAbs { F } } {}
                // If `ga` was already paired with some `gb` elsewhere, cannot join
                ? ( tv_vec_has_i pa ga ) { ^ @ ?TvAbs { F } } {}
                : ~ i fg -1
                : i nu ( vec_len [i] ua_k )
                : ~ i ui 0
                ~ < ui nu {
                    ? == ( vec_at [i] ua_k ui ) ga { = fg ( vec_at [i] ua_g ui ) } {}
                    = ui + ui 1
                }
                ? < fg 0 {
                    = fg next_g
                    = next_g + next_g 1
                    ( vec_push [i] ua_k ga )
                    ( vec_push [i] ua_g fg )
                } {}
                : i fk ? & | == ka SS_LIVE == ka SS_MAYBE_T | == kb SS_EMPTY == kb SS_LENT SS_MAYBE_T SS_MAYBE_F
                ( vec_push [i] jsk fk )
                ( vec_push [i] jsg fg )
            } {
                ? >= gb 0 {
                    // `b` active, `a` inactive
                    ? == ka SS_REL { ^ @ ?TvAbs { F } } {}
                    ? ( tv_vec_has_i pb gb ) { ^ @ ?TvAbs { F } } {}
                    : ~ i fg -1
                    : i nu ( vec_len [i] ub_k )
                    : ~ i ui 0
                    ~ < ui nu {
                        ? == ( vec_at [i] ub_k ui ) gb { = fg ( vec_at [i] ub_g ui ) } {}
                        = ui + ui 1
                    }
                    ? < fg 0 {
                        = fg next_g
                        = next_g + next_g 1
                        ( vec_push [i] ub_k gb )
                        ( vec_push [i] ub_g fg )
                    } {}
                    : i fk ? & | == kb SS_LIVE == kb SS_MAYBE_T | == ka SS_EMPTY == ka SS_LENT SS_MAYBE_T SS_MAYBE_F
                    ( vec_push [i] jsk fk )
                    ( vec_push [i] jsg fg )
                } {
                    // Neither active
                    ? == ka kb {
                        ( vec_push [i] jsk ka )
                        ( vec_push [i] jsg -1 )
                    } {
                        ? | == ka SS_REL == kb SS_REL {
                            ? | == ka SS_LENT == kb SS_LENT { ^ @ ?TvAbs { F } } {}
                            ( vec_push [i] jsk SS_REL )
                            ( vec_push [i] jsg -1 )
                        } {
                            ( vec_push [i] jsk SS_CLEARED )
                            ( vec_push [i] jsg -1 )
                        }
                    }
                }
            }
        }
        = s + s 1
    }
    : ( Vec i ) jjr ( vec_new [i] )
    = ji 0
    ~ < ji nj { ( vec_push [i] jjr ( vec_at [i] . a jr ji ) ) = ji + ji 1 }
    : TvAbs res @ TvAbs { jsk jsg jjr next_g }
    ? & ( tv_sub_abs a res ) ( tv_sub_abs b res ) {
        ^ @ ?TvAbs { T res }
    } {}
    ^ @ ?TvAbs { F }
}

// Mirror of `D.checkCFG` — self-check before emitting `Drops.lean`.
@ tv_check_cfg i n ( Vec TvBlock ) cfg ( Vec TvAbs ) invs → b {
    : i nb ( vec_len [TvBlock] cfg )
    ? | == nb 0 != nb ( vec_len [TvAbs] invs ) { ^ F } {}
    ? ! ( tv_sub_abs ( tv_abs_init n ) ( vec_at [TvAbs] invs 0 ) ) { ^ F } {}
    : ~ i bi 0
    ~ < bi nb {
        : TvBlock blk ( vec_at [TvBlock] cfg bi )
        : ~ TvAbs post ( tv_abs_clone ( vec_at [TvAbs] invs bi ) )
        : i no ( vec_len [TvOp] . blk ops )
        : ~ i oi 0
        ~ < oi no {
            ? ! ( tv_step_abs post ( vec_at [TvOp] . blk ops oi ) ) { ^ F } {}
            = oi + oi 1
        }
        : i ns ( vec_len [i] . blk succs )
        ? == ns 0 {
            ? & . blk is_ret ! ( tv_ret_ok post ) { ^ F } {}
        } {
            : ~ i si 0
            ~ < si ns {
                : i j ( vec_at [i] . blk succs si )
                ? | < j 0 >= j nb { ^ F } {}
                ? ! ( tv_sub_abs post ( vec_at [TvAbs] invs j ) ) { ^ F } {}
                = si + si 1
            }
        }
        = bi + bi 1
    }
    ^ T
}

// ── Lean `Drops.lean` renderer ───────────────────────────────────────

@ __tv_emit_op String o TvOp op → v {
    : i k . op kind
    ? == k OP_NEW { ( string_push_str o `.new ` ) ( string_push_int o . op a ) ^ } {}
    ? == k OP_PUT { ( string_push_str o `.put ` ) ( string_push_int o . op a ) ^ } {}
    ? == k OP_LENT { ( string_push_str o `.lent ` ) ( string_push_int o . op a ) ^ } {}
    ? == k OP_CLR { ( string_push_str o `.clr ` ) ( string_push_int o . op a ) ^ } {}
    ? == k OP_SINK { ( string_push_str o `.sink ` ) ( string_push_int o . op a ) ^ } {}
    ? == k OP_COPY { ( string_push_str o `.copy ` ) ( string_push_int o . op a ) ( string_push_char o 32 ) ( string_push_int o . op b ) ^ } {}
    ? == k OP_OFF { ( string_push_str o `.off ` ) ( string_push_int o . op a ) ^ } {}
    ? == k OP_DROP { ( string_push_str o `.drop ` ) ( string_push_int o . op a ) ^ } {}
    ? == k OP_DROPFORCE { ( string_push_str o `.dropForce ` ) ( string_push_int o . op a ) ^ } {}
    ? == k OP_READ { ( string_push_str o `.read ` ) ( string_push_int o . op a ) ^ } {}
    ? == k OP_JPUSH { ( string_push_str o `.jpush ` ) ( string_push_int o . op a ) ( string_push_char o 32 ) ( string_push_int o . op b ) ^ } {}
    ? == k OP_JFORGET { ( string_push_str o `.jforget ` ) ( string_push_int o . op a ) ^ } {}
    ( string_push_str o `.panicPt` )
}

@ __tv_emit_sstate String o i k i g → v {
    ? == k SS_EMPTY { ( string_push_str o `.empty` ) ^ } {}
    ? == k SS_CLEARED { ( string_push_str o `.cleared` ) ^ } {}
    ? == k SS_REL { ( string_push_str o `.rel` ) ^ } {}
    ? == k SS_LENT { ( string_push_str o `.lent` ) ^ } {}
    ? == k SS_LIVE { ( string_push_str o `.live ` ) ( string_push_int o g ) ^ } {}
    ? == k SS_MAYBE_F { ( string_push_str o `.maybe ` ) ( string_push_int o g ) ( string_push_str o ` false` ) ^ } {}
    ( string_push_str o `.maybe ` )
    ( string_push_int o g )
    ( string_push_str o ` true` )
}

@ __tv_emit_abs String o TvAbs a → v {
    ( string_push_str o `⟨[` )
    : i n ( vec_len [i] . a sk )
    : ~ i k 0
    ~ < k n {
        ? > k 0 { ( string_push_str o `, ` ) } {}
        ( __tv_emit_sstate o ( vec_at [i] . a sk k ) ( vec_at [i] . a sg k ) )
        = k + k 1
    }
    ( string_push_str o `], [` )
    : i nj ( vec_len [i] . a jr )
    = k 0
    ~ < k nj {
        ? > k 0 { ( string_push_str o `, ` ) } {}
        ( string_push_int o ( vec_at [i] . a jr k ) )
        = k + k 1
    }
    ( string_push_str o `], ` )
    ( string_push_int o . a nextG )
    ( string_push_str o `⟩` )
}

// Render `Drops.lean` for all validated functions in `fns`.
// The blocks of a `D.CFG`, as `⟨[ops], [succs], isRet⟩, …` (no brackets).
@ __tv_emit_blocks String o ( Vec TvBlock ) cfg → v {
    : i nb ( vec_len [TvBlock] cfg )
    : ~ i bi 0
    ~ < bi nb {
        ? > bi 0 { ( string_push_str o `, ` ) } {}
        : TvBlock blk ( vec_at [TvBlock] cfg bi )
        ( string_push_str o `⟨[` )
        : i no ( vec_len [TvOp] . blk ops )
        : ~ i oi 0
        ~ < oi no {
            ? > oi 0 { ( string_push_str o `, ` ) } {}
            ( __tv_emit_op o ( vec_at [TvOp] . blk ops oi ) )
            = oi + oi 1
        }
        ( string_push_str o `], [` )
        : i ns ( vec_len [i] . blk succs )
        : ~ i si 0
        ~ < si ns {
            ? > si 0 { ( string_push_str o `, ` ) } {}
            ( string_push_int o ( vec_at [i] . blk succs si ) )
            = si + si 1
        }
        ( string_push_str o `], ` )
        ( string_push_str o ? . blk is_ret `true` `false` )
        ( string_push_str o `⟩` )
        = bi + bi 1
    }
}

@ tv_emit_drops_lean ( Vec TvFnRes ) fns b fast → String {
    : String o ( string_with_cap 4096 )
    ( string_push_str o `import D.Path\n\n` )
    ( string_push_str o `namespace Cert\n\n` )
    ( string_push_str o `private def dropCFGs : List D.FnCFG := [\n` )
    : i nf ( vec_len [TvFnRes] fns )
    : ~ b first_fn T
    : ~ i fi 0
    ~ < fi nf {
        : TvFnRes r ( vec_at [TvFnRes] fns fi )
        ? == . r status 0 {
            ? ! first_fn { ( string_push_str o `,\n` ) } {}
            = first_fn F
            ( string_push_str o `  -- ` )
            ( string_push_str o ( string_data . r name ) )
            ( string_push_char o 10 )
            ( string_push_str o `  ⟨` )
            ( string_push_int o . r n_slots )
            ( string_push_str o `, [` )
            ( __tv_emit_blocks o . r cfg )
            ( string_push_str o `], [` )
            : i ni ( vec_len [TvAbs] . r invs )
            : ~ i ii 0
            ~ < ii ni {
                ? > ii 0 { ( string_push_str o `, ` ) } {}
                ( __tv_emit_abs o ( vec_at [TvAbs] . r invs ii ) )
                = ii + ii 1
            }
            ( string_push_str o `]⟩` )
        } {}
        = fi + fi 1
    }
    ( string_push_str o `\n]\n\n` )
    ? fast {
        ( string_push_str o `private theorem drops_ok : D.checkCFGs dropCFGs = true := by native_decide\n\n` )
    } {
        ( string_push_str o `private theorem drops_ok : D.checkCFGs dropCFGs = true := by decide +kernel\n\n` )
    }
    // Both halves: every path to a return runs safely and leak-free, and
    // no finite execution (one stopping at a panic, in an `unreachable`
    // block, or never returning) takes a failing step.
    ( string_push_str o `theorem drops_safe :\n` )
    ( string_push_str o `    (∀ f ∈ dropCFGs, ∀ ops, D.PathIn f.cfg 0 ops → D.runJC ops D.JState.init = true) ∧\n` )
    ( string_push_str o `    (∀ f ∈ dropCFGs, ∀ ops, D.PathPre f.cfg 0 ops → D.runJCPre ops D.JState.init = true) :=\n` )
    ( string_push_str o `  ⟨D.checkCFGs_sound dropCFGs drops_ok, D.checkCFGs_prefix_sound dropCFGs drops_ok⟩\n\n` )
    ( string_push_str o `#print axioms drops_safe\n\n` )
    ( string_push_str o `end Cert\n` )
    ^ o
}

// ── Refutation: a concrete failing run, for the kernel (AGORA-1056) ──
//
// When the checker refuses a function, it hands Lean the graph it read and a
// run along it that fails (`D.refutesPre` / `D.refutesRet`), so the refusal
// is the kernel's too. The run is found by simulating `D.stepJC` exactly
// (this is a search, not a proof: Lean re-runs the steps it names).

: TvC {
    // slot -> block (-1: none), slot -> flag
    ( Vec i ) val
    ( Vec b ) flg
    i next
    ( Vec i ) live
    ( Vec i ) lent
    // journal, head first: (slot, flag slot)
    ( Vec i ) jrs
    ( Vec i ) jrf
}

: TvRef {
    // 0 none, 1 a failing prefix (`refutesPre bs k`), 2 a failing return
    // (`refutesRet bs`), 3 a protected block handed on (`refutesKeep prot bs k`)
    i kind
    // the blocks after the entry
    ( Vec i ) bs
    i k
}

@ __tvc_clone TvC c → TvC {
    ^ @ TvC { ( vec_clone [i] . c val ) ( vec_clone [b] . c flg ) . c next ( vec_clone [i] . c live ) ( vec_clone [i] . c lent ) ( vec_clone [i] . c jrs ) ( vec_clone [i] . c jrf ) }
}

@ __tvc_grow inout TvC c i s → v {
    ~ <= ( vec_len [i] . c val ) s { ( vec_push [i] . c val -1 ) ( vec_push [b] . c flg F ) }
}

@ __tvc_val TvC c i s → i { ? >= s ( vec_len [i] . c val ) { ^ -1 } {} ^ ( vec_at [i] . c val s ) }

@ __tvc_flg TvC c i s → b { ? >= s ( vec_len [b] . c flg ) { ^ F } {} ^ ( vec_at [b] . c flg s ) }

// Erase the first `x` from `v`; F when it is not there.
@ __tvc_erase ( Vec i ) v i x → b {
    : i n ( vec_len [i] v )
    : ~ i k 0
    ~ < k n {
        ? == ( vec_at [i] v k ) x {
            : ~ i j k
            ~ < + j 1 n { ( vec_set [i] v j ( vec_at [i] v + j 1 ) ) = j + j 1 }
            : ?i _p ( vec_pop [i] v )
            ^ T
        } {}
        = k + k 1
    }
    ^ F
}

@ __tvc_prepend ( Vec i ) v i x → v {
    ( vec_push [i] v x )
    : ~ i j - ( vec_len [i] v ) 1
    ~ > j 0 { ( vec_set [i] v j ( vec_at [i] v - j 1 ) ) = j - j 1 }
    ( vec_set [i] v 0 x )
}

// Release the block slot `s` holds: F when it holds none or one not live.
@ __tvc_release inout TvC c i s → b {
    : i b0 ( __tvc_val c s )
    ? < b0 0 { ^ F } {}
    ^ ( __tvc_erase . c live b0 )
}

// One step of `D.stepJC`; F when it fails.
@ tvc_step inout TvC c TvOp op → b {
    : i k . op kind
    : i s . op a
    ( __tvc_grow c s )
    ? == k OP_NEW {
        ( vec_set [i] . c val s . c next ) ( vec_set [b] . c flg s T )
        ( __tvc_prepend . c live . c next )
        = . c next + . c next 1
        ^ T
    } {}
    ? == k OP_PUT { ( vec_set [i] . c val s -1 ) ( vec_set [b] . c flg s F ) ^ T } {}
    ? == k OP_LENT {
        ( vec_set [i] . c val s . c next ) ( vec_set [b] . c flg s F )
        ( __tvc_prepend . c lent . c next )
        = . c next + . c next 1
        ^ T
    } {}
    ? | == k OP_CLR == k OP_DROP {
        ? ! ( __tvc_flg c s ) { ^ T } {}
        ? ! ( __tvc_release c s ) { ^ F } {}
        ? == k OP_CLR { ( vec_set [b] . c flg s F ) } {}
        ^ T
    } {}
    ? | == k OP_SINK == k OP_DROPFORCE { ^ ( __tvc_release c s ) } {}
    ? == k OP_COPY {
        : i src . op b
        : i v ( __tvc_val c src )
        : b fl ( __tvc_flg c src )
        ( vec_set [i] . c val s v ) ( vec_set [b] . c flg s fl )
        ^ T
    } {}
    ? == k OP_OFF { ( vec_set [b] . c flg s F ) ^ T } {}
    ? == k OP_READ {
        : i b0 ( __tvc_val c s )
        ? < b0 0 { ^ T } {}
        ^ | ( tv_vec_has_i . c live b0 ) ( tv_vec_has_i . c lent b0 )
    } {}
    ? == k OP_JPUSH {
        ? ( tv_vec_has_i . c jrs s ) { ^ F } {}
        ( __tvc_prepend . c jrs s ) ( __tvc_prepend . c jrf . op b )
        ^ T
    } {}
    ? == k OP_JFORGET {
        : ( Vec i ) ns ( vec_new [i] )
        : ( Vec i ) nf ( vec_new [i] )
        : i nj ( vec_len [i] . c jrs )
        : ~ i j 0
        ~ < j nj {
            ? != ( vec_at [i] . c jrs j ) s { ( vec_push [i] ns ( vec_at [i] . c jrs j ) ) ( vec_push [i] nf ( vec_at [i] . c jrf j ) ) } {}
            = j + j 1
        }
        = . c jrs ns
        = . c jrf nf
        ^ T
    } {}
    // panicPt: drainJ — every entry whose flag is set releases its slot's
    // block exactly once, and nothing stays live
    : ( Vec i ) lv ( vec_clone [i] . c live )
    : i nj ( vec_len [i] . c jrs )
    : ~ i j 0
    ~ < j nj {
        : i js ( vec_at [i] . c jrs j )
        : i jf ( vec_at [i] . c jrf j )
        ? ( __tvc_flg c jf ) {
            : i b0 ( __tvc_val c js )
            ? < b0 0 { ^ F } {}
            ? ! ( __tvc_erase lv b0 ) { ^ F } {}
        } {}
        = j + j 1
    }
    ^ == 0 ( vec_len [i] lv )
}

@ __tvc_init → TvC {
    ^ @ TvC { ( vec_new [i] ) ( vec_new [b] ) 0 ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) }
}

// `D.handsOn`: does `op` in block `bi` hand on a protected slot's live block?
@ __tvc_hands_on ( Vec i ) prot_s ( Vec ( Vec i ) ) prot_b i bi TvC c TvOp op → b {
    ? ! | | == . op kind OP_OFF == . op kind OP_CLR == . op kind OP_SINK { ^ F } {}
    : i s . op a
    : i np ( vec_len [i] prot_s )
    : ~ b hit F
    : ~ i k 0
    ~ < k np {
        ? & == ( vec_at [i] prot_s k ) s ! ( tv_vec_has_i ( vec_at [( Vec i )] prot_b k ) bi ) { = hit T } {}
        = k + k 1
    }
    ? ! hit { ^ F } {}
    ? ! ( __tvc_flg c s ) { ^ F } {}
    : i b0 ( __tvc_val c s )
    ^ & >= b0 0 ( tv_vec_has_i . c live b0 )
}

// Depth-first search for a failing run from block `bi` (state `c` on entry,
// `path` the blocks so far). Each block at most twice on a path; `budget`
// bounds the blocks simulated in all.
@ __tv_ref_dfs ( Vec TvBlock ) cfg ( Vec i ) prot_s ( Vec ( Vec i ) ) prot_b i bi TvC c0 ( Vec i ) path ( Vec i ) cnt inout i budget inout TvRef out → b {
    ? | <= budget 0 | >= bi ( vec_len [TvBlock] cfg ) > ( vec_len [i] path ) 96 { ^ F } {}
    = budget - budget 1
    : TvBlock blk ( vec_at [TvBlock] cfg bi )
    : ~ TvC c ( __tvc_clone c0 )
    : i no ( vec_len [TvOp] . blk ops )
    : ~ i oi 0
    ~ < oi no {
        ? ( __tvc_hands_on prot_s prot_b bi c ( vec_at [TvOp] . blk ops oi ) ) {
            : ( Vec i ) bs ( vec_clone [i] path )
            ( vec_push [i] bs bi )
            = out @ TvRef { 3 bs + oi 1 }
            ^ T
        } {}
        ? ! ( tvc_step c ( vec_at [TvOp] . blk ops oi ) ) {
            : ( Vec i ) bs ( vec_clone [i] path )
            ( vec_push [i] bs bi )
            = out @ TvRef { 1 bs + oi 1 }
            ^ T
        } {}
        = oi + oi 1
    }
    : i ns ( vec_len [i] . blk succs )
    ? == ns 0 {
        ? & . blk is_ret | > ( vec_len [i] . c live ) 0 > ( vec_len [i] . c jrs ) 0 {
            : ( Vec i ) bs ( vec_clone [i] path )
            ( vec_push [i] bs bi )
            = out @ TvRef { 2 bs 0 }
            ^ T
        } {}
        ^ F
    } {}
    ( vec_push [i] path bi )
    ( vec_set [i] cnt bi + ( vec_at [i] cnt bi ) 1 )
    : ~ i si 0
    ~ < si ns {
        : i nx ( vec_at [i] . blk succs si )
        ? & < nx ( vec_len [i] cnt ) < ( vec_at [i] cnt nx ) 2 {
            ? ( __tv_ref_dfs cfg prot_s prot_b nx c path cnt budget out ) { ^ T } {}
        } {}
        = si + si 1
    }
    : ?i _p ( vec_pop [i] path )
    ( vec_set [i] cnt bi - ( vec_at [i] cnt bi ) 1 )
    ^ F
}

// A failing run of `cfg` from its entry, or kind 0.
@ tv_refute ( Vec TvBlock ) cfg ( Vec i ) prot_s ( Vec ( Vec i ) ) prot_b → TvRef {
    : ~ TvRef out @ TvRef { 0 ( vec_new [i] ) 0 }
    ? == 0 ( vec_len [TvBlock] cfg ) { ^ out } {}
    : ( Vec i ) cnt ( vec_new [i] )
    : ~ i k 0
    ~ < k ( vec_len [TvBlock] cfg ) { ( vec_push [i] cnt 0 ) = k + k 1 }
    : ~ i budget 200000
    : b _f ( __tv_ref_dfs cfg prot_s prot_b 0 ( __tvc_init ) ( vec_new [i] ) cnt budget out )
    ^ out
}

// `Refute.lean`: for every refused function, its graph and the kernel's
// check that a run of it fails, hence that no invariants make `checkCFG`
// accept it. A refusal with no run found is a comment (`-- unrefuted:`).
@ tv_emit_refute_lean ( Vec TvFnRes ) fns → String {
    : String o ( string_with_cap 4096 )
    ( string_push_str o `import D.Path\n\nnamespace Refute\n\n` )
    : i nf ( vec_len [TvFnRes] fns )
    : ~ i fi 0
    : ~ i nr 0
    ~ < fi nf {
        : TvFnRes r ( vec_at [TvFnRes] fns fi )
        ? & == . r status 2 > ( vec_len [TvBlock] . r cfg ) 0 {
            : TvRef rf ( tv_refute . r cfg . r prot_s . r prot_b )
            ? == . rf kind 0 {
                ( string_push_str o `-- unrefuted: ` )
                ( string_push_str o ( string_data . r reason ) )
                ( string_push_char o 10 )
            } {
                : String id ( string_from `f` )
                ( string_push_int id nr )
                = nr + nr 1
                ( string_push_str o `-- ` )
                ( string_push_str o ( string_data . r reason ) )
                ( string_push_str o `\ndef cfg_` ) ( string_push_str o ( string_data id ) )
                ( string_push_str o ` : D.CFG := [` )
                ( __tv_emit_blocks o . r cfg )
                ( string_push_str o `]\n\n` )
                ? == . rf kind 3 {
                    ( string_push_str o `def prot_` ) ( string_push_str o ( string_data id ) )
                    ( string_push_str o ` : D.Prot := [` )
                    : i npr ( vec_len [i] . r prot_s )
                    : ~ i pk 0
                    ~ < pk npr {
                        ? > pk 0 { ( string_push_str o `, ` ) } {}
                        ( string_push_char o 40 )
                        ( string_push_int o ( vec_at [i] . r prot_s pk ) )
                        ( string_push_str o `, [` )
                        : ( Vec i ) pbl ( vec_at [( Vec i )] . r prot_b pk )
                        : ~ i pj 0
                        ~ < pj ( vec_len [i] pbl ) {
                            ? > pj 0 { ( string_push_str o `, ` ) } {}
                            ( string_push_int o ( vec_at [i] pbl pj ) )
                            = pj + pj 1
                        }
                        ( string_push_str o `])` )
                        = pk + pk 1
                    }
                    ( string_push_str o `]\n\n` )
                } {}
                ( string_push_str o `theorem refuted_` ) ( string_push_str o ( string_data id ) )
                ( string_push_str o ? == . rf kind 1 ` : D.refutesPre cfg_` ? == . rf kind 2 ` : D.refutesRet cfg_` ` : D.refutesKeep cfg_` )
                ( string_push_str o ( string_data id ) )
                ? == . rf kind 3 { ( string_push_str o ` prot_` ) ( string_push_str o ( string_data id ) ) } {}
                ( string_push_str o ` [` )
                : i nbs ( vec_len [i] . rf bs )
                // the blocks after the entry (the run starts in block 0)
                : ~ i bj 1
                ~ < bj nbs {
                    ? > bj 1 { ( string_push_str o `, ` ) } {}
                    ( string_push_int o ( vec_at [i] . rf bs bj ) )
                    = bj + bj 1
                }
                ( string_push_str o `]` )
                ? | == . rf kind 1 == . rf kind 3 { ( string_push_char o 32 ) ( string_push_int o . rf k ) } {}
                ( string_push_str o ` = true := by decide +kernel\n\n` )
                ? == . rf kind 3 {
                    // memory-safe, perhaps: the claim is the hand-on, not a failing step
                    ( string_push_str o `theorem hands_on_` ) ( string_push_str o ( string_data id ) )
                    ( string_push_str o ` : ∃ l, D.PathPre cfg_` ) ( string_push_str o ( string_data id ) )
                    ( string_push_str o ` 0 (l.map Prod.snd) ∧ D.runHandsOn prot_` ) ( string_push_str o ( string_data id ) )
                    ( string_push_str o ` l D.JState.init = true :=\n  D.refutesKeep_sound refuted_` ) ( string_push_str o ( string_data id ) )
                    ( string_push_str o `\n\n#print axioms hands_on_` ) ( string_push_str o ( string_data id ) )
                    ( string_push_str o `\n\n` )
                } {
                    ( string_push_str o `theorem no_witness_` ) ( string_push_str o ( string_data id ) )
                    ( string_push_str o ` : ∀ n invs, D.checkCFG n cfg_` ) ( string_push_str o ( string_data id ) )
                    ( string_push_str o ` invs = false :=\n  ` )
                    ( string_push_str o ? == . rf kind 1 `D.refutesPre_no_witness refuted_` `D.refutesRet_no_witness refuted_` )
                    ( string_push_str o ( string_data id ) )
                    ( string_push_str o `\n\n#print axioms no_witness_` ) ( string_push_str o ( string_data id ) )
                    ( string_push_str o `\n\n` )
                }
            }
        } {
            ? == . r status 2 {
                ( string_push_str o `-- unrefuted: ` )
                ( string_push_str o ( string_data . r reason ) )
                ( string_push_str o ` (no graph read)\n` )
            } {}
        }
        = fi + fi 1
    }
    ( string_push_str o `end Refute\n` )
    ^ o
}
