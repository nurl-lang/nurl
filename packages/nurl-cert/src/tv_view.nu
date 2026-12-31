// tv_view.nu — a value read in place out of memory, for the drop validator (tv.nu)
//
// `: Header h . data i` reads an element where it lies: `load T, T* %p`, stored in a slot of the
// frame that has no drop flag and no release. The memory owns the value yet, and the slot is a view
// of it, where
//
//   - %p is the address of no slot of the function, and nothing is stored there or given it: the
//     value stays in its place;
//   - the function lets no memory go that nothing in it follows (tv_raw.nu: what lay there would be
//     nobody's);
//   - and the value is only read, by whatever name: a number taken out of it, a call that borrows
//     it, a copy made of it, another slot that is a view the same way. Given to a function that
//     takes it over, handed back, put into a value or into memory, it has left its place, and the
//     walk's answer for the slot stands (AGORA-2164).
//
// That the memory outlives the view is not asked here, as it is not of a slot with a flag.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/hashmap.nu`
$ `util.nu`
$ `llvm_ir.nu`
$ `tv_core.nu`
$ `tv_glue.nu`
$ `tv_raw.nu`

// The runtime's functions that only read what they are given: no other is taken to.
: s VW_READS `@nurl_peek`

// Is slot `sl` of `f`, given `sv`, loaded from `place`, a view of what lies there?
@ tv_place_view LlMod m TvCtx ctx LlFn f ( HashMap String i ) def_idx ( Vec String ) def_rhs s sl s sv s place → b {
    ? | ! ( __vw_stays m ctx f def_idx def_rhs place ) > ( tr_loose f ) 0 { ^ F } {}
    ^ ( __vw_slot_read m ctx f sl 0 )
}

// Does what lies at `place` stay there?
@ __vw_stays LlMod m TvCtx ctx LlFn f ( HashMap String i ) def_idx ( Vec String ) def_rhs s place → b {
    : ~ String at ( string_from place )
    : ~ i hops 0
    : ~ b more T
    ~ more {
        : i di ( ll_map_get def_idx ( string_data at ) )
        ? < di 0 { = more F } {
            : String d ( string_trim ( vec_at [String] def_rhs di ) )
            ? ( string_starts_with d `alloca ` ) { ^ F } {}
            ? | ( string_starts_with d `getelementptr ` ) ( string_starts_with d `bitcast ` ) {
                : String base ( __vw_base d def_idx )
                ? == 0 ( string_len base ) { ^ F } {}
                = at base
            } { = more F }
        }
        = hops + hops 1
        ? > hops 32 { ^ F } {}
    }
    // (the address it is worked out from: nothing by that is given to a call or stored, either)
    : VwAt how ( __vw_at f def_idx def_rhs )
    : ( Vec String ) roots ?? ( __vw_roots how f ( string_from place ) ) { T x → x F → { ^ F } }
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : s l ( string_data ( vec_at [String] ls j ) )
            ? >= ( nurl_str_find l `call ` ) 0 {
                : LlCall c ( ll_parse_call l )
                ? && . c is_call ( __vw_gives how c roots ) { ^ F } {}
                ? && . c is_call | ( ll_has_reg_tok l place ) ( __vw_empties c ) { ^ F } {}
            } {}
            : LlStore st ( ll_parse_store l )
            ? && == . st status 1 | ( nc_is . st ptr place ) ( nc_is . st val place ) { ^ F } {}
            // (nor is such an address kept where it has another name: in memory, or in a slot that is
            // given another value, too, and is not where the place's own is from)
            ? && == . st status 1 ( ll_is_reg ( string_data . st val ) ) {
                ? && | ( string_ends_with . st ty `*` ) ( nc_is . st ty `ptr` ) ( __vw_of how . st val roots ) {
                    ? ! ( __vw_alloca def_idx def_rhs . st ptr ) { ^ F } {}
                    : String held ( string_from `*` )
                    ( string_push_str held ( string_data . st ptr ) )
                    : b once > ( string_len ( vec_at [String] . how put ( ll_map_get . how put_ix ( string_data . st ptr ) ) ) ) 0
                    : ~ b own F
                    : ~ i q 0
                    ~ < q ( vec_len [String] roots ) { ? ( string_eq held ( vec_at [String] roots q ) ) { = own T } {} = q + q 1 }
                    ? ! | once own { ^ F } {}
                } {}
            } {}
            // (nor by the same address worked out again, whole or a part of it: nothing is emptied in
            // memory, no owner or address put there, and no number by an address made of another type's)
            ? && == . st status 1 ! ( __vw_alloca def_idx def_rhs . st ptr ) {
                ? ( __vw_of how . st ptr roots ) { ^ F } {}
                ? | | ( nc_is . st val `zeroinitializer` ) ( nc_is . st val `null` ) | ( __vw_owns m ctx ( string_data . st ty ) ) ( __vw_cast def_idx def_rhs . st ptr ) { ^ F } {}
            } {}
            = j + j 1
        }
        = b + b 1
    }
    ^ T
}

// How a function's addresses are made: its registers, and the slots with the values put in them.
: VwAt {
    ( HashMap String i ) def_idx
    ( Vec String ) def_rhs
    // each slot of the function that is stored in: its value, or `` for more than one
    ( HashMap String i ) put_ix
    ( Vec String ) put
}

@ __vw_at LlFn f ( HashMap String i ) def_idx ( Vec String ) def_rhs → VwAt {
    : VwAt at @ VwAt { ( map_clone [String i] def_idx ) ( vec_clone [String] def_rhs ) ( map_new [String i] ) ( vec_new [String] ) }
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : LlStore st ( ll_parse_store ( string_data ( vec_at [String] ls j ) ) )
            ? && == . st status 1 ( __vw_alloca def_idx def_rhs . st ptr ) {
                : i had ( ll_map_get . at put_ix ( string_data . st ptr ) )
                ? >= had 0 { ( vec_set [String] . at put had ( string_new ) ) } {
                    ( ll_map_set . at put_ix ( string_data . st ptr ) ( vec_len [String] . at put ) )
                    ( vec_push [String] . at put ( string_clone . st val ) )
                }
            } {}
            = j + j 1
        }
        = b + b 1
    }
    ^ at
}

// The address `p` written out, so that two that are the same are written the same: past every
// `bitcast`, what a slot holds that is given one value read as that, `*…` for what is loaded; `whole`:
// with the steps of each `getelementptr`, else only where it starts from. Empty where too long.
@ __vw_root VwAt at String p0 b whole i depth → String {
    ? > depth 24 { ^ ( string_new ) } {}
    : i di ( ll_map_get . at def_idx ( string_data p0 ) )
    ? < di 0 { ^ ( string_clone p0 ) } {}
    : String d ( string_trim ( vec_at [String] . at def_rhs di ) )
    ? ( string_starts_with d `load ` ) {
        : String from ( ll_last_word ( string_data d ) )
        : i pi ( ll_map_get . at put_ix ( string_data from ) )
        ? >= pi 0 {
            : String v ( vec_at [String] . at put pi )
            ? ( ll_is_reg ( string_data v ) ) { ^ ( __vw_root at v whole + depth 1 ) } {}
        } {}
        : String k ( __vw_root at from T + depth 1 )
        ? == 0 ( string_len k ) { ^ k } {}
        : String o ( string_from `*` )
        ( string_push_str o ( string_data k ) )
        ^ o
    } {}
    ? ( string_starts_with d `bitcast ` ) { ^ ( __vw_root at ( __vw_base d . at def_idx ) whole + depth 1 ) } {}
    ? ! ( string_starts_with d `getelementptr ` ) { ^ ( string_clone p0 ) } {}
    : String base ( __vw_root at ( __vw_base d . at def_idx ) whole + depth 1 )
    ? | ! whole == 0 ( string_len base ) { ^ base } {}
    : ( Slice u ) t ( slice_of_str ( string_data d ) )
    : ( Vec String ) ps ( ll_split_top t 14 ( slice_len [u] t ) )
    : String o ( string_from `(` )
    ( string_push_str o ( string_data ( string_trim ( vec_at [String] ps 0 ) ) ) )
    ( string_push_str o ` ` )
    ( string_push_str o ( string_data base ) )
    : ~ i k 2
    ~ < k ( vec_len [String] ps ) {
        : String w ( ll_last_word ( string_data ( string_trim ( vec_at [String] ps k ) ) ) )
        : String wa ? ( ll_is_reg ( string_data w ) ) ( __vw_root at w T + depth 1 ) ( string_clone w )
        ? == 0 ( string_len wa ) { ^ wa } {}
        ( string_push_str o `,` )
        ( string_push_str o ( string_data wa ) )
        = k + k 1
    }
    ( string_push_str o `)` )
    ^ o
}

// Is the register `w` an address worked out from one of `roots` (or one that is not told)?
@ __vw_of VwAt at String w ( Vec String ) roots → b {
    : String r ( __vw_root at w F 0 )
    ? == 0 ( string_len r ) { ^ T } {}
    : ~ i k 0
    ~ < k ( vec_len [String] roots ) { ? ( string_eq r ( vec_at [String] roots k ) ) { ^ T } {} = k + k 1 }
    ^ F
}

// Where `place` is worked out from: more than one, where a slot that holds it is given several values.
// None where that is not told.
@ __vw_roots VwAt at LlFn f String place → ?( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    : String r ( __vw_root at place F 0 )
    ? == 0 ( string_len r ) { ^ @ ?( Vec String ) { F } } {}
    ( vec_push [String] out r )
    : ~ i q 0
    ~ < q ( vec_len [String] out ) {
        ? > q 16 { ^ @ ?( Vec String ) { F } } {}
        : String o ( string_clone ( vec_at [String] out q ) )
        : String sl ? ( string_starts_with o `*` ) ( string_substr o 1 - ( string_len o ) 1 ) ( string_new )
        ? && > ( string_len sl ) 0 ( ll_map_has . at put_ix ( string_data sl ) ) {
            : ~ i b 0
            ~ < b ( vec_len [LlBlock] . f blocks ) {
                : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
                : ~ i j 0
                ~ < j ( vec_len [String] ls ) {
                    : LlStore st ( ll_parse_store ( string_data ( vec_at [String] ls j ) ) )
                    ? && && == . st status 1 ( string_eq . st ptr sl ) ( ll_is_reg ( string_data . st val ) ) {
                        ? ! ( __vw_of at . st val out ) { ( vec_push [String] out ( __vw_root at . st val F 0 ) ) } {}
                    } {}
                    = j + j 1
                }
                = b + b 1
            }
        } {}
        = q + q 1
    }
    ^ @ ?( Vec String ) { T out }
}

// Is the call given an address worked out from one of `roots`, or that of a slot which holds one?
@ __vw_gives VwAt at LlCall c ( Vec String ) roots → b {
    : ~ i k 0
    ~ < k ( vec_len [String] . c raw_args ) {
        : String a ( string_trim ( vec_at [String] . c raw_args k ) )
        : String w ( ll_last_word ( string_data a ) )
        // (an address: a value loaded by one is none)
        ? && ( ll_is_reg ( string_data w ) ) | ( string_contains a `*` ) ( string_starts_with a `ptr ` ) {
            ? ( __vw_of at w roots ) { ^ T } {}
            : i pi ( ll_map_get . at put_ix ( string_data w ) )
            ? >= pi 0 {
                : String v ( vec_at [String] . at put pi )
                ? && ( ll_is_reg ( string_data v ) ) ( __vw_of at v roots ) { ^ T } {}
                // (one given several values, one of them this)
                : String held ( string_from `*` )
                ( string_push_str held ( string_data w ) )
                : ~ i q 0
                ~ < q ( vec_len [String] roots ) { ? ( string_eq held ( vec_at [String] roots q ) ) { ^ T } {} = q + q 1 }
            } {}
        } {}
        = k + k 1
    }
    ^ F
}

// Does the call write into memory by an address: the runtime's pokes and slot takes, LLVM's block
// writes, nurlc's clears? Not where a constant flag makes it nothing.
@ __vw_empties LlCall c → b {
    : String w ( string_clone . c callee )
    ? ! | | ( string_starts_with w `@llvm.mem` ) ( string_starts_with w `@nurl_poke` ) | ( string_starts_with w `@nurl_vec_slot_` ) | ( string_starts_with w `@__nurl_clear_if` ) ( string_starts_with w `@__nurl_zero_if` ) { ^ F } {}
    ^ ! && > ( vec_len [String] . c raw_args ) 0 ( nc_is ( ll_last_word ( string_data ( string_trim ( vec_at [String] . c raw_args 0 ) ) ) ) `false` )
}

@ __vw_alloca ( HashMap String i ) def_idx ( Vec String ) def_rhs String p → b {
    : i di ( ll_map_get def_idx ( string_data p ) )
    ^ && >= di 0 ( string_starts_with ( string_trim ( vec_at [String] def_rhs di ) ) `alloca ` )
}

// Is the address `p` one of another type, or a number's?
@ __vw_cast ( HashMap String i ) def_idx ( Vec String ) def_rhs String p0 → b {
    : ~ String p ( string_clone p0 )
    : ~ i hops 0
    ~ < hops 32 {
        : i di ( ll_map_get def_idx ( string_data p ) )
        ? < di 0 { ^ F } {}
        : String d ( string_trim ( vec_at [String] def_rhs di ) )
        ? | ( string_starts_with d `bitcast ` ) ( string_starts_with d `inttoptr ` ) { ^ T } {}
        ? ! ( string_starts_with d `getelementptr ` ) { ^ F } {}
        = p ( __vw_base d def_idx )
        = hops + hops 1
    }
    ^ T
}

// The register that `getelementptr T, T* %p, …` or `bitcast T* %p to U*` starts from.
@ __vw_base String d ( HashMap String i ) def_idx → String {
    : ( Slice u ) t ( slice_of_str ( string_data d ) )
    ? ( string_starts_with d `getelementptr ` ) {
        : ( Vec String ) ps ( ll_split_top t 14 ( slice_len [u] t ) )
        ^ ? < ( vec_len [String] ps ) 2 ( string_new ) ( ll_last_word ( string_data ( string_trim ( vec_at [String] ps 1 ) ) ) )
    } {}
    : i to ( nurl_str_find ( string_data d ) ` to ` )
    ^ ? < to 0 ( string_new ) ( ll_last_word ( string_data ( string_substr d 0 to ) ) )
}

// Is slot `sl` only read from, and each value read out of it (__vw_only_read)?
@ __vw_slot_read LlMod m TvCtx ctx LlFn f s sl i depth → b {
    ? > depth 6 { ^ F } {}
    // (a field's address: the line that makes it reads nothing by it)
    : String def ( string_from sl )
    ( string_push_str def ` = getelementptr ` )
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : s l ( string_data ( vec_at [String] ls j ) )
            ? && && ( ll_has_reg_tok l sl ) ! ( string_starts_with ( string_trim ( vec_at [String] ls j ) ) ( string_data def ) ) ! ( string_starts_with ( string_trim ( vec_at [String] ls j ) ) `;` ) {
                : LlAlloca pa ( ll_parse_alloca l )
                : LlStore st ( ll_parse_store l )
                ? ! | == . pa status 1 && == . st status 1 && ( nc_is . st ptr sl ) ! ( nc_is . st val sl ) {
                    ? ! ( __vw_reads m ctx f l sl depth ) { ^ F } {}
                } {}
            } {}
            = j + j 1
        }
        = b + b 1
    }
    ^ T
}

// Is line `l`, which names the address `p`, a load from it whose value is only read, or a field's
// address, only read from the same way?
@ __vw_reads LlMod m TvCtx ctx LlFn f s l s p i depth → b {
    : LlLoad pl ( ll_parse_load l )
    ? == . pl status 1 { ^ && ( nc_is . pl ptr p ) | ! ( __vw_owns m ctx ( string_data . pl ty ) ) ( __vw_only_read m ctx f ( string_data . pl reg ) + depth 1 ) } {}
    : ~ i rs 0
    : String r ?? ( ll_lhs_reg ( slice_of_str l ) rs ) { T x → x F → ( string_new ) }
    ? | == 0 ( string_len r ) < ( nurl_str_find l ` = getelementptr ` ) 0 { ^ F } {}
    ^ ( __vw_slot_read m ctx f ( string_data r ) + depth 1 )
}

// Is a value of type `ty` one that owns, or an address?
@ __vw_owns LlMod m TvCtx ctx s ty → b {
    ? | | != 0 ( nurl_str_ends ty `*` ) != 0 ( nurl_str_eq ty `ptr` ) ( tv_owns ctx m ty ) { ^ T } {}
    : String n ( tg_norm ty )
    ^ | ( tg_owns ctx ( string_data n ) ) ( __vw_has_owner m ctx ty 0 )
}

// …or a struct with one in it that has no name of its own (an option)?
@ __vw_has_owner LlMod m TvCtx ctx s ty i depth → b {
    ? > depth 8 { ^ T } {}
    // (an array holds what its elements do: `[4 x %String]`)
    ? != 0 ( nurl_str_starts ty `[` ) {
        : i x ( nurl_str_find ty ` x ` )
        ? < x 0 { ^ T } {}
        : String el ( string_from ( nurl_str_slice ty + x 3 - - ( nurl_str_len ty ) x 4 ) )
        ^ ( __vw_owns m ctx ( string_data ( string_trim el ) ) )
    } {}
    : ( Vec String ) fs ( __vw_fields m ty )
    : ~ i k 0
    ~ < k ( vec_len [String] fs ) {
        : String fty ( string_trim ( vec_at [String] fs k ) )
        : s ft ( string_data fty )
        ? | | | != 0 ( nurl_str_ends ft `*` ) != 0 ( nurl_str_eq ft `ptr` ) ( tv_owns ctx m ft ) ( __vw_has_owner m ctx ft + depth 1 ) { ^ T } {}
        = k + k 1
    }
    ^ F
}

@ __vw_fields LlMod m s ty → ( Vec String ) {
    : i ni ( ll_map_get . m type_idx ty )
    : String body ? >= ni 0 ( string_trim ( vec_at [String] . m type_body ni ) ) ( string_from ty )
    ? | ! ( string_starts_with body `{` ) ! ( string_ends_with body `}` ) { ^ ( vec_new [String] ) } {}
    ^ ( ll_split_top ( slice_of_str ( string_data body ) ) 1 - ( string_len body ) 1 )
}

// Is the value `r` only read, by every line that names it?
@ __vw_only_read LlMod m TvCtx ctx LlFn f s r i depth → b {
    ? > depth 6 { ^ F } {}
    : String def ( string_from r )
    ( string_push_str def ` = ` )
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : String l ( string_trim ( vec_at [String] ls j ) )
            ? && && ( ll_has_reg_tok ( string_data l ) r ) ! ( string_starts_with l `;` ) ! ( string_starts_with l ( string_data def ) ) {
                ? ! ( __vw_line_reads m ctx f l r depth ) { ^ F } {}
            } {}
            = j + j 1
        }
        = b + b 1
    }
    ^ T
}

// Does line `l` only read the value `r`?
@ __vw_line_reads LlMod m TvCtx ctx LlFn f String l s r i depth → b {
    : s ls ( string_data l )
    : LlStore st ( ll_parse_store ls )
    ? == . st status 1 {
        // (into another slot, a view the same way)
        ^ && && ( nc_is . st val r ) ( __vw_is_slot f . st ptr ) ( __vw_slot_read m ctx f ( string_data . st ptr ) + depth 1 )
    } {}
    ? ( string_contains l `call ` ) { ^ ( __vw_call_reads ctx ls r ) } {}
    : ~ i rs 0
    : String o ?? ( ll_lhs_reg ( slice_of_str ls ) rs ) { T x → x F → ( string_new ) }
    ? == 0 ( string_len o ) { ^ F } {}
    : String d ( string_substr l rs - ( string_len l ) rs )
    ? | ( string_starts_with d `icmp ` ) ( string_starts_with d `ptrtoint ` ) { ^ ( string_starts_with d `icmp ` ) } {}
    // (read through: what an address in it leads to)
    ? ( string_starts_with d `load ` ) {
        : LlLoad pl ( ll_parse_load ls )
        ^ && == . pl status 1 | ! ( __vw_owns m ctx ( string_data . pl ty ) ) ( __vw_only_read m ctx f ( string_data o ) + depth 1 )
    } {}
    ? | ( string_starts_with d `getelementptr ` ) ( string_starts_with d `bitcast ` ) { ^ ( __vw_only_read m ctx f ( string_data o ) + depth 1 ) } {}
    ? ! ( string_starts_with d `extractvalue ` ) { ^ F } {}
    : String ty ( __vw_part m d )
    ^ && > ( string_len ty ) 0 | ! ( __vw_owns m ctx ( string_data ty ) ) ( __vw_only_read m ctx f ( string_data o ) + depth 1 )
}

// The type of what `extractvalue T %v, 1, 0` takes out; empty where it is not to be told.
@ __vw_part LlMod m String d → String {
    : ( Slice u ) t ( slice_of_str ( string_data d ) )
    : ( Vec String ) ps ( ll_split_top t 13 ( slice_len [u] t ) )
    : ~ i e 0
    : ~ String ty ?? ( ll_take_type ( slice_of_str ( string_data ( string_trim ( vec_at [String] ps 0 ) ) ) ) 0 e ) { T x → x F → ( string_new ) }
    : ~ i k 1
    ~ < k ( vec_len [String] ps ) {
        : ( Vec String ) fs ( __vw_fields m ( string_data ty ) )
        : i ix ( _tv_parse_uint ( string_data ( string_trim ( vec_at [String] ps k ) ) ) )
        ? | < ix 0 >= ix ( vec_len [String] fs ) { ^ ( string_new ) } {}
        = ty ( string_trim ( vec_at [String] fs ix ) )
        = k + k 1
    }
    ^ ty
}

@ __vw_is_slot LlFn f String p → b {
    : String def ( string_clone p )
    ( string_push_str def ` = alloca ` )
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            ? ( string_starts_with ( string_trim ( vec_at [String] ls j ) ) ( string_data def ) ) { ^ T } {}
            = j + j 1
        }
        = b + b 1
    }
    ^ F
}

// Does the call on line `l` only read `r`: a copy made by nurlc, the runtime, or a function that
// takes it over at none of the places it is given it?
@ __vw_call_reads TvCtx ctx s l s r → b {
    : LlCall c ( ll_parse_call l )
    ? ! && && . c is_call . c has_callee ( string_starts_with . c callee `@` ) { ^ F } {}
    ? ( string_starts_with . c callee `@__nurl_clone_` ) { ^ T } {}
    ? ( string_starts_with . c callee `@nurl_` ) { ^ ( _tv_is_word VW_READS ( string_data . c callee ) ) } {}
    : i si ( ll_map_get . ctx sink_of ( string_data ( string_substr . c callee 1 - ( string_len . c callee ) 1 ) ) )
    ? < si 0 { ^ F } {}
    ? != ( vec_at [i] . ctx sink_arity si ) ( vec_len [String] . c raw_args ) { ^ F } {}
    : ~ i k 0
    ~ < k ( vec_len [String] . c raw_args ) {
        ? && ( ll_has_reg_tok ( string_data ( vec_at [String] . c raw_args k ) ) r ) ( tv_vec_has_i ( vec_at [( Vec i )] . ctx sink_idxs si ) k ) { ^ F } {}
        = k + k 1
    }
    ^ T
}
