// tv_put.nu — a value put into memory where another was taken out, for the drop validator (tv.nu)
//
// A place in memory that no slot of the function is holds one owner. `= . p f v` and mem_replace
// take the old one out and put the new one in:
//
//     %o = load T, T* %p                      the old value, into a slot …
//     store T zeroinitializer, ptr %p         … its place emptied, or
//     store T %v, T* %p                       … the new one over it, and then
//     call void @__nurl_rawdrop.<n>(i1 true, ptr %s)     the old one released out of the slot
//
// or, where its destructor cannot stop half way, the old one is released first, by its register.
//
// The walk takes what is loaded so for a new value of the function's, and had no answer for the one
// put in: whose it is after is written nowhere. It goes with the place, which held no owner at that
// moment: its value was taken out whole above, in the same block, and between the two there is no
// call but that release, and nothing is stored in memory. So it is read as handed to a sink (`@__tv.let_go`), and
// `@__nurl_rawdrop.<n>`, whose body is asked for on its own (tv_help.nu), as the release it is, of
// the type in the slot (AGORA-2172). A put with nothing taken out above stays, and has no answer.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/hashmap.nu`
$ `util.nu`
$ `llvm_ir.nu`
$ `tv_core.nu`
$ `tv_path.nu`
$ `tv_glue.nu`

// The runtime's functions that give the address of a new block.
: s TP_ALLOCATES `nurl_malloc nurl_alloc nurl_zalloc`

// What a function's registers are made as, its slots, and what each slot given one value is given.
: TpIn { ( HashMap String i ) at ( Vec String ) defs ( HashMap String i ) slot ( Vec String ) slot_ty ( HashMap String i ) puts ( Vec String ) given }

// `f` with each such put, and each release of an old value, read as said; none where it has none.
@ tp_norm LlMod m TvCtx ctx LlFn f i has → ?LlFn {
    // (a slot's release, or a value put in where one was taken out)
    ? && ( __tp_or_not has 2 ) | ( __tp_or_not has 1 ) ( __tp_or_not has 4 ) { ^ @ ?LlFn { F } } {}
    : TpIn in ( __tp_in f )
    : ~ ( Vec LlBlock ) nbs ( vec_new [LlBlock] )
    : ~ b any F
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : LlBlock blk ( vec_at [LlBlock] . f blocks b )
        : ~ ( Vec String ) out ( vec_clone [String] . blk lines )
        : ~ i j 0
        ~ < j ( vec_len [String] . blk lines ) {
            : String l ( vec_at [String] . blk lines j )
            ? ( string_starts_with l `  call void @__nurl_rawdrop.` ) {
                : String to ( __tp_release m ctx in l )
                ? > ( string_len to ) 0 { = any T ( vec_set [String] out j to ) } {}
            } {}
            ? ( string_starts_with l `  store ` ) { ? ( __tp_put m ctx in . blk lines j out ) { = any T } {} } {}
            = j + j 1
        }
        ( vec_push [LlBlock] nbs @ LlBlock { ( string_clone . blk label ) out } )
        = b + b 1
    }
    ? ! any { ^ @ ?LlFn { F } } {}
    ^ @ ?LlFn { T @ LlFn { ( string_clone . f name ) ( vec_clone [String] . f params ) ( vec_clone [String] . f ptypes ) . f unread nbs ( vec_clone [String] . f slots ) } }
}

// What `f` has of these, in one look (few functions have any): 1, it puts a value that owns, held by a
// register, into memory; 2, it releases a value out of a slot by `@__nurl_rawdrop.<n>`; 4, it empties
// a place, or releases a value by its register.
@ tp_marks LlMod m TvCtx ctx LlFn f → i {
    : ( HashMap String i ) slot ( map_new [String i] )
    : ~ i has 0
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : s l ( string_data ( vec_at [String] ls j ) )
            : ( Slice u ) t ( slice_of_str l )
            : i c ? > ( slice_len [u] t ) 9 ( slice_byte t 2 ) 0
            ? && == c 37 == b 0 {
                : i e ( nurl_str_find l ` = alloca ` )
                ? > e 0 { ( ll_map_set slot ( string_data ( ll_cut t 2 - e 2 ) ) 1 ) } {}
            } {}
            ? && == c 99 ( ll_at t 7 `void @__` ) {
                ? ( ll_at t 13 `__nurl_rawdrop.` ) { = has ( __tp_or has 2 ) } {}
                ? ( ll_at t 13 `__dropifv_` ) { = has ( __tp_or has 4 ) } {}
            } {}
            // (a number's store is told by its first letters)
            ? && && == c 115 ( ll_at t 2 `store` ) ! ( __tp_number t ) {
                : LlStore st ( ll_parse_store l )
                ? == . st status 1 {
                    ? ( nc_is . st val `zeroinitializer` ) {
                        = has ( __tp_or has 4 )
                        ? ! ( ll_map_has slot ( string_data . st ptr ) ) { = has ( __tp_or has 8 ) } {}
                    } {}
                    ? && && ( __tp_or_not has 1 ) ( ll_is_reg ( string_data . st val ) ) ! ( ll_map_has slot ( string_data . st ptr ) ) {
                        ? | ( tv_owns ctx m ( string_data . st ty ) ) ( tg_owns ctx ( string_data ( tg_norm ( string_data . st ty ) ) ) ) { = has ( __tp_or has 1 ) } {}
                    } {}
                } {}
            } {}
            = j + j 1
        }
        = b + b 1
    }
    ^ has
}

@ __tp_or_not i has i bit → b { ^ == 0 % / has bit 2 }

@ __tp_or i has i bit → i { ^ ? ( __tp_or_not has bit ) + has bit has }

// Is the store on the line `t` one of an integer (`  store i64 …`)?
@ __tp_number ( Slice u ) t → b {
    : i n ( slice_len [u] t )
    ? || >= 8 n != ( slice_byte t 8 ) 105 { ^ F } {}
    : ~ i p 9
    ~ && < p n && >= ( slice_byte t p ) 48 <= ( slice_byte t p ) 57 { = p + p 1 }
    ^ && && > p 9 < p n == ( slice_byte t p ) 32
}

@ __tp_in LlFn f → TpIn {
    : ( HashMap String i ) at ( map_new [String i] )
    : ( Vec String ) defs ( vec_new [String] )
    : ( HashMap String i ) slot ( map_new [String i] )
    : ( Vec String ) slot_ty ( vec_new [String] )
    : ( HashMap String i ) puts ( map_new [String i] )
    : ( Vec String ) given ( vec_new [String] )
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : s l ( string_data ( vec_at [String] ls j ) )
            : ( Slice u ) t ( slice_of_str l )
            : ~ i e 0
            ?? ( ll_lhs_reg t e ) {
                T r → {
                    ( ll_map_set at ( string_data r ) ( vec_len [String] defs ) )
                    ( vec_push [String] defs ( ll_cut t e - ( slice_len [u] t ) e ) )
                    : LlAlloca pa ( ll_parse_alloca l )
                    ? == . pa status 1 {
                        ( ll_map_set slot ( string_data r ) ( vec_len [String] slot_ty ) )
                        ( vec_push [String] slot_ty ( string_clone . pa ty ) )
                    } {}
                }
                F → {
                    : LlStore st ( ll_parse_store l )
                    ? == . st status 1 {
                        // (-1: more than one)
                        ? ( ll_map_has puts ( string_data . st ptr ) ) { ( ll_map_set puts ( string_data . st ptr ) -1 ) } {
                            ( ll_map_set puts ( string_data . st ptr ) ( vec_len [String] given ) )
                            ( vec_push [String] given ( string_clone . st val ) )
                        }
                    } {}
                }
            }
            = j + j 1
        }
        = b + b 1
    }
    ^ @ TpIn { at defs slot slot_ty puts given }
}

// Does line `j` put a value into memory where another was taken out? Then, in `out`: the old value's
// load is the making of a new one, `@__tv.take_out`; what emptied the place is nothing; and the put is
// a hand-over.
@ __tp_put LlMod m TvCtx ctx TpIn in ( Vec String ) ls i j inout ( Vec String ) out → b {
    : LlStore st ( ll_parse_store ( string_data ( vec_at [String] ls j ) ) )
    ? | != . st status 1 | ! ( ll_is_reg ( string_data . st val ) ) ( ll_map_has . in slot ( string_data . st ptr ) ) { ^ F } {}
    ? ! | ( tv_owns ctx m ( string_data . st ty ) ) ( tg_owns ctx ( string_data ( tg_norm ( string_data . st ty ) ) ) ) { ^ F } {}
    : i k ( __tp_taken m ctx in ls j . st ptr . st ty )
    ? < k 0 { ^ F } {}
    ( vec_set [String] out k ( __tp_take_out ( ll_parse_load ( string_data ( vec_at [String] ls k ) ) ) ) )
    : ~ i q + k 1
    ~ < q j {
        : LlStore z ( ll_parse_store ( string_data ( vec_at [String] ls q ) ) )
        ? && == . z status 1 ! ( ll_map_has . in slot ( string_data . z ptr ) ) { ( vec_set [String] out q ( string_from `  ;` ) ) } {}
        = q + q 1
    }
    : String go ( string_from `  call void @__tv.let_go(` )
    ( string_push_str go ( string_data . st ty ) )
    ( string_push_str go ` ` )
    ( string_push_str go ( string_data . st val ) )
    ( string_push_str go `)` )
    ( vec_set [String] out j go )
    ^ T
}

// Was the `ty` at `p` taken out whole above line `j`, with no call and no store into memory since but
// the one that emptied it? The line of its load, or -1.
@ __tp_taken LlMod m TvCtx ctx TpIn in ( Vec String ) ls i j String p String ty → i {
    : String key ( __tp_addr in p 0 )
    ? == 0 ( string_len key ) { ^ -1 } {}
    // (the old value, where it is released by its register before the new one is put in)
    : ~ String gone ( string_new )
    : ~ i k - j 1
    ~ >= k 0 {
        : s l ( string_data ( vec_at [String] ls k ) )
        ? >= ( nurl_str_find l `call ` ) 0 {
            ? > ( string_len gone ) 0 { ^ -1 } {}
            = gone ( __tp_released m ctx l )
            ? == 0 ( string_len gone ) { ^ -1 } {}
        } {}
        : LlStore st ( ll_parse_store l )
        ? == . st status -1 { ^ -1 } {}
        ? && == . st status 1 ! ( ll_map_has . in slot ( string_data . st ptr ) ) {
            ? ! && ( nc_is . st val `zeroinitializer` ) ( string_eq key ( __tp_addr in . st ptr 0 ) ) { ^ -1 } {}
        } {}
        : LlLoad pl ( ll_parse_load l )
        ? && && == . pl status 1 ( string_eq . pl ty ty ) ! ( ll_map_has . in slot ( string_data . pl ptr ) ) {
            // (…into a slot, where the walk meets it)
            ? ( string_eq key ( __tp_addr in . pl ptr 0 ) ) { ^ ? ? > ( string_len gone ) 0 ( string_eq gone . pl reg ) ( __tp_kept in ls k j . pl reg ) k -1 } {}
        } {}
        = k - k 1
    }
    ^ -1
}

// The register `%o` that `call void @__dropifv_T(i1 true, T %o)` releases, where that destructor
// cannot stop half way (the place would hold what is gone); empty for any other call.
@ __tp_released LlMod m TvCtx ctx s l → String {
    : LlCall c ( ll_parse_call l )
    ? | ! && . c is_call ( string_starts_with . c callee `@__dropifv_` ) != 2 ( vec_len [String] . c raw_args ) { ^ ( string_new ) } {}
    : String nm ( string_substr . c callee 1 - ( string_len . c callee ) 1 )
    // (with no `recover` in the program a panic is its end)
    ? && . m has_recover | | ! . ctx has_may_panic ( ll_map_has . ctx may_panic ( string_data nm ) ) ! ( ll_map_has . ctx known_fn ( string_data nm ) ) { ^ ( string_new ) } {}
    ? ! ( nc_is ( string_trim ( vec_at [String] . c raw_args 0 ) ) `i1 true` ) { ^ ( string_new ) } {}
    ^ ( ll_last_word ( string_data ( string_trim ( vec_at [String] . c raw_args 1 ) ) ) )
}

// Is `r`, loaded on line `k`, put in a slot before line `j`?
@ __tp_kept TpIn in ( Vec String ) ls i k i j String r → b {
    : ~ i q + k 1
    ~ < q j {
        : LlStore st ( ll_parse_store ( string_data ( vec_at [String] ls q ) ) )
        ? && && == . st status 1 ( string_eq . st val r ) ( ll_map_has . in slot ( string_data . st ptr ) ) { ^ T } {}
        = q + q 1
    }
    ^ F
}

// `f` with each value that is taken out of memory, and its place left empty, read as the making of one:
//
//     %o = load T, T* %p
//     store T %o, T* %s                       into a slot of the function's
//     store T zeroinitializer, ptr %p         and the place holds no owner after
//
// (vec_pop, vec_remove, mem_take). None where it has none (AGORA-2208).
@ tp_takes LlMod m TvCtx ctx LlFn f i has → ?LlFn {
    ? ( __tp_or_not has 8 ) { ^ @ ?LlFn { F } } {}
    : TpIn in ( __tp_in f )
    : ~ ( Vec LlBlock ) nbs ( vec_new [LlBlock] )
    : ~ b any F
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : LlBlock blk ( vec_at [LlBlock] . f blocks b )
        : ( Vec String ) out ( vec_clone [String] . blk lines )
        : ~ i j 0
        ~ < j ( vec_len [String] out ) {
            : LlStore st ( ll_parse_store ( string_data ( vec_at [String] out j ) ) )
            ? && && == . st status 1 ( nc_is . st val `zeroinitializer` ) ( __tp_elsewhere in . st ptr ) {
                : i k ? | ( tv_owns ctx m ( string_data . st ty ) ) ( tg_owns ctx ( string_data ( tg_norm ( string_data . st ty ) ) ) ) ( __tp_emptied in out j . st ptr . st ty ) -1
                ? >= k 0 {
                    ( vec_set [String] out k ( __tp_take_out ( ll_parse_load ( string_data ( vec_at [String] out k ) ) ) ) )
                    ( vec_set [String] out j ( string_from `  ;` ) )
                    ( __tp_flag_again out k j )
                    = any T
                } {}
            } {}
            = j + j 1
        }
        ( vec_push [LlBlock] nbs @ LlBlock { ( string_clone . blk label ) out } )
        = b + b 1
    }
    ? ! any { ^ @ ?LlFn { F } } {}
    ^ @ ?LlFn { T @ LlFn { ( string_clone . f name ) ( vec_clone [String] . f params ) ( vec_clone [String] . f ptypes ) . f unread nbs ( vec_clone [String] . f slots ) } }
}

// A flag is set to false between line `k`, the load, and line `j`, which empties the place, and to true
// next: the first of the two is read by no line, and is taken out of `ls`.
@ __tp_flag_again ( Vec String ) ls i k i j → v {
    ? >= + j 1 ( vec_len [String] ls ) { ^ } {}
    : LlFlagStore up ( ll_store_flag ( string_data ( vec_at [String] ls + j 1 ) ) )
    ? ! && == . up kind 1 . up val_bool { ^ } {}
    : ~ i q - j 1
    ~ > q k {
        : s l ( string_data ( vec_at [String] ls q ) )
        ? ( ll_has_reg_tok l ( string_data . up ptr ) ) {
            : LlFlagStore down ( ll_store_flag l )
            ? && && == . down kind 1 ! . down val_bool ( string_eq . down ptr . up ptr ) { ( vec_set [String] ls q ( string_from `  ;` ) ) } {}
            ^
        } {}
        = q - q 1
    }
}

// `  %o = call T @__tv.take_out()`, for the load `old`.
@ __tp_take_out LlLoad old → String {
    : String take ( string_from `  ` )
    ( string_push_str take ( string_data . old reg ) )
    ( string_push_str take ` = call ` )
    ( string_push_str take ( string_data . old ty ) )
    ( string_push_str take ` @__tv.take_out()` )
    ^ take
}

// The line that loads, whole and into a slot, the `ty` at `p` that line `j` empties, with nothing called
// and nothing stored in memory between the two; -1 for none.
@ __tp_emptied TpIn in ( Vec String ) ls i j String p String ty → i {
    : String key ( __tp_addr in p 0 )
    ? == 0 ( string_len key ) { ^ -1 } {}
    : ~ i k - j 1
    ~ >= k 0 {
        : s l ( string_data ( vec_at [String] ls k ) )
        ? >= ( nurl_str_find l `call ` ) 0 { ^ -1 } {}
        : LlStore st ( ll_parse_store l )
        ? | == . st status -1 && == . st status 1 ! ( ll_map_has . in slot ( string_data . st ptr ) ) { ^ -1 } {}
        : LlLoad pl ( ll_parse_load l )
        ? && && == . pl status 1 ( string_eq . pl ty ty ) ( string_eq key ( __tp_addr in . pl ptr 0 ) ) { ^ ? ( __tp_kept in ls k j . pl reg ) k -1 } {}
        = k - k 1
    }
    ^ -1
}

// Is the address `p` known to be in no slot of the function: does it come, step by step, from a
// parameter, from memory, or from a call that is given no slot's address?
@ __tp_elsewhere TpIn in String p0 → b {
    : ~ String p ( string_clone p0 )
    : ~ i hops 0
    ~ < hops 24 {
        ? ( ll_map_has . in slot ( string_data p ) ) { ^ F } {}
        : i di ( ll_map_get . in at ( string_data p ) )
        ? < di 0 { ^ ( ll_is_reg ( string_data p ) ) } {}
        : String d ( vec_at [String] . in defs di )
        ? ( string_contains d `call ` ) { ^ ! ( ll_names_one ( string_data d ) . in slot ) } {}
        ? ( string_starts_with d `load ` ) {
            : LlLoad ld ( ll_parse_load ( string_data ( __tp_as_line d ) ) )
            ? != . ld status 1 { ^ F } {}
            ? ! ( ll_map_has . in slot ( string_data . ld ptr ) ) { ^ T } {}
            : i gi ( ll_map_get . in puts ( string_data . ld ptr ) )
            ? < gi 0 { ^ F } {}
            = p ( string_clone ( vec_at [String] . in given gi ) )
        } {
            : ( Slice u ) t ( slice_of_str ( string_data d ) )
            ? ( string_starts_with d `getelementptr ` ) {
                : ( Vec String ) ps ( ll_split_top t 14 ( slice_len [u] t ) )
                ? < ( vec_len [String] ps ) 2 { ^ F } {}
                = p ( ll_last_word ( string_data ( string_trim ( vec_at [String] ps 1 ) ) ) )
            } {
                : i to ( nurl_str_find ( string_data d ) ` to ` )
                ? | < to 0 ! ( string_starts_with d `bitcast ` ) { ^ F } {}
                = p ( ll_last_word ( string_data ( string_substr d 0 to ) ) )
            }
        }
        = hops + hops 1
    }
    ^ F
}

@ __tp_as_line String d → String {
    : String l ( string_from `  %r = ` )
    ( string_push_str l ( string_data d ) )
    ^ l
}

// What address `p` is, written out: the steps to it from a register that is no step, a slot given one
// value read as that. Two that are written the same are the same. Empty where too many.
@ __tp_addr TpIn in String p i depth → String {
    ? > depth 16 { ^ ( string_new ) } {}
    : i di ( ll_map_get . in at ( string_data p ) )
    ? < di 0 { ^ ( string_clone p ) } {}
    : String d ( vec_at [String] . in defs di )
    ? ( string_starts_with d `load ` ) {
        : String from ( ll_last_word ( string_data d ) )
        : i gi ( ll_map_get . in puts ( string_data from ) )
        ? | ! ( ll_map_has . in slot ( string_data from ) ) < gi 0 { ^ ( string_clone p ) } {}
        : String v ( vec_at [String] . in given gi )
        ^ ? ( ll_is_reg ( string_data v ) ) ( __tp_addr in v + depth 1 ) ( string_clone p )
    } {}
    ? ( string_starts_with d `bitcast ` ) {
        : i to ( nurl_str_find ( string_data d ) ` to ` )
        ^ ? < to 0 ( string_clone p ) ( __tp_addr in ( ll_last_word ( string_data ( string_substr d 0 to ) ) ) + depth 1 )
    } {}
    ? ! ( string_starts_with d `getelementptr ` ) { ^ ( string_clone p ) } {}
    : ( Slice u ) t ( slice_of_str ( string_data d ) )
    : ( Vec String ) ps ( ll_split_top t 14 ( slice_len [u] t ) )
    ? < ( vec_len [String] ps ) 3 { ^ ( string_clone p ) } {}
    : String base ( __tp_addr in ( ll_last_word ( string_data ( string_trim ( vec_at [String] ps 1 ) ) ) ) + depth 1 )
    ? == 0 ( string_len base ) { ^ base } {}
    // (`T, T* %p, i32 0` is %p)
    ? && == 3 ( vec_len [String] ps ) ( nc_is ( string_trim ( vec_at [String] ps 2 ) ) `i32 0` ) { ^ base } {}
    : String out ( string_from `(` )
    ( string_push_str out ( string_data ( string_trim ( vec_at [String] ps 0 ) ) ) )
    ( string_push_str out ` ` )
    ( string_push_str out ( string_data base ) )
    : ~ i k 2
    ~ < k ( vec_len [String] ps ) {
        : String ix ( string_trim ( vec_at [String] ps k ) )
        : String w ( ll_last_word ( string_data ix ) )
        ( string_push_str out `,` )
        : String wa ? ( ll_is_reg ( string_data w ) ) ( __tp_addr in w + depth 1 ) ( string_clone w )
        ? == 0 ( string_len wa ) { ^ wa } {}
        ( string_push_str out ( string_data wa ) )
        = k + k 1
    }
    ( string_push_str out `)` )
    ^ out
}

// `call void @__nurl_rawdrop.<n>(i1 true, ptr %s)`, of the type in slot `%s`, as `@__dropif_<T>`.
@ __tp_release LlMod m TvCtx ctx TpIn in String l → String {
    : LlCall c ( ll_parse_call ( string_data l ) )
    ? | ! . c is_call != 2 ( vec_len [String] . c raw_args ) { ^ ( string_new ) } {}
    ? ! ( nc_is ( string_trim ( vec_at [String] . c raw_args 0 ) ) `i1 true` ) { ^ ( string_new ) } {}
    : String sl ( ll_last_word ( string_data ( string_trim ( vec_at [String] . c raw_args 1 ) ) ) )
    : i si ( ll_map_get . in slot ( string_data sl ) )
    : String nm ( string_substr . c callee 1 - ( string_len . c callee ) 1 )
    : i fi ( ll_map_get . ctx fn_ix ( string_data nm ) )
    ? | < si 0 < fi 0 { ^ ( string_new ) } {}
    : String ty ( tg_layout m ( string_clone ( vec_at [String] . in slot_ty si ) ) )
    ? ! ( string_eq ty ( tg_layout m ( __tp_drops m ctx ( vec_at [LlFn] . m fns fi ) ) ) ) { ^ ( string_new ) } {}
    // (a name of its own, which may stop where the helper may)
    : String as ( string_from `__dropif_` )
    ( string_push_str as ( string_data nm ) )
    ( ll_map_set . ctx known_fn ( string_data as ) 1 )
    ? ( ll_map_has . ctx may_panic ( string_data nm ) ) { ( ll_map_set . ctx may_panic ( string_data as ) 1 ) } {}
    : String out ( string_from `  call void @` )
    ( string_push_str out ( string_data as ) )
    ( string_push_str out `(i1 true, ptr ` )
    ( string_push_str out ( string_data sl ) )
    ( string_push_str out `)` )
    ^ out
}

// The type whose value `@__nurl_rawdrop.<n>` loads and hands, whole, to that type's own destructor;
// empty where it does not.
@ __tp_drops LlMod m TvCtx ctx LlFn f → String {
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        ? > ( vec_len [String] ls ) 1 {
            : LlLoad pl ( ll_parse_load ( string_data ( vec_at [String] ls 0 ) ) )
            : LlCall c ( ll_parse_call ( string_data ( vec_at [String] ls 1 ) ) )
            ? && && && == . pl status 1 . c is_call == 1 ( vec_len [String] . c raw_args ) ( nc_is ( ll_last_word ( string_data ( vec_at [String] . c raw_args 0 ) ) ) ( string_data . pl reg ) ) {
                : String callee ( string_substr . c callee 1 - ( string_len . c callee ) 1 )
                ? ( _tg_is_dtor ctx m ( string_data callee ) ( string_data ( tg_layout m ( string_clone . pl ty ) ) ) ) { ^ ( string_clone . pl ty ) } {}
            } {}
        } {}
        = b + b 1
    }
    ^ ( string_new )
}

// (AGORA-2173) How often does `f`, as tp_norm leaves it, put a value that owns into memory where nothing
// was taken out above? What was there, if anything, is nobody's after. Not into memory the function made
// (a call gave it the address), nor where a value is moved from place to place (it was read out of
// memory too: a sort's exchange).
@ tp_puts_over LlMod m TvCtx ctx LlFn f → i {
    : ~ i n 0
    : TpIn in ( __tp_in f )
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : LlStore st ( ll_parse_store ( string_data ( vec_at [String] ls j ) ) )
            ? && && == . st status 1 ( ll_is_reg ( string_data . st val ) ) ! ( ll_map_has . in slot ( string_data . st ptr ) ) {
                ? && | ( tv_owns ctx m ( string_data . st ty ) ) ( tg_owns ctx ( string_data ( tg_norm ( string_data . st ty ) ) ) ) ! || && ( __tp_made m in . st ptr ) ! ( __tp_closure_part in st ) || ( __tp_let_go_there m ctx in ls j . st ptr . st ty ) ( __tp_closure_over in ls j st ) { = n + n 1 } {}
            } {}
            = j + j 1
        }
        = b + b 1
    }
    ^ n
}

// What `f` does wrong with one value in two places; empty for nothing found (AGORA-2251). A value is the one
// place's, or the other's:
//
//     %o = load T, T* %p            a field's value
//     store T %o, T* %s             put in a slot,
//     store i1 1, i1* %flag         which owns it: then the field was emptied, or given another, before
//
// and what is put in memory (`store T %n, T* %p`) is not in the slot that `@__nurl_rawdrop.<n>` lets go: that
// one is for the old value.
@ tp_in_two LlMod m TvCtx ctx LlFn f → s {
    : i asks ( __tp_two_asked f )
    ? == asks 0 { ^ `` } {}
    : TpIn in ( __tp_in f )
    : ( Vec ( Vec i ) ) succs ( tl_succs f )
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : String l ( vec_at [String] ls j )
            ? && && != 0 & asks 1 ( string_starts_with l `  call void @__nurl_rawdrop.` ) ( __tp_let_go_new f in succs b j l ) { ^ `a value put into memory and let go` } {}
            ? && && != 0 & asks 2 || ( string_starts_with l `  store %` ) ( string_starts_with l `  store {` ) ( __tp_left_there m ctx f in succs b j ) { ^ `a field's value that a slot owns, and the field still` } {}
            = j + j 1
        }
        = b + b 1
    }
    ^ ``
}

// What tp_in_two has to ask of `f`: 1, there is such a release; 2, a value is stored that the block loaded, and a
// flag is put up. (Few functions have either.)
@ __tp_two_asked LlFn f → i {
    : ~ i out 0
    : ~ b loaded F
    : ~ b held F
    : ~ b up F
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : String l ( vec_at [String] ls j )
            ? ( string_starts_with l `  %` ) { ? && ! loaded || ( string_contains l ` = load %` ) ( string_contains l ` = load {` ) { = loaded T } {} } {
                ? ( string_starts_with l `  store i1 ` ) { ? || ( string_starts_with l `  store i1 1,` ) ( string_starts_with l `  store i1 true,` ) { = up T } {} } {
                    ? && loaded || ( string_starts_with l `  store %` ) ( string_starts_with l `  store {` ) { = held T } {}
                    ? ( string_starts_with l `  call void @__nurl_rawdrop.` ) { = out | out 1 } {}
                }
            }
            = j + j 1
        }
        = b + b 1
    }
    ^ ? && && held up ( __tp_field_held f ) | out 2 out
}

// Is a value loaded from a struct's field put anywhere by its register?
@ __tp_field_held LlFn f → b {
    : ( HashMap String i ) field ( map_new [String i] )
    : ( HashMap String i ) of ( map_new [String i] )
    : ~ i pass 0
    ~ < pass 3 {
        : ~ i b 0
        ~ < b ( vec_len [LlBlock] . f blocks ) {
            : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
            : ~ i j 0
            ~ < j ( vec_len [String] ls ) {
                : String l ( vec_at [String] ls j )
                ? && && == pass 0 ( string_starts_with l `  %` ) && ( string_contains l ` = getelementptr %` ) ( string_contains l `, i32 0, i32 ` ) { ( ll_map_set field ( string_data ( ll_first_word ( string_data l ) ) ) 1 ) } {}
                ? && && == pass 1 ( string_starts_with l `  %` ) || ( string_contains l ` = load %` ) ( string_contains l ` = load {` ) {
                    : LlLoad ld ( ll_parse_load ( string_data l ) )
                    ? | != . ld status 1 ( ll_map_has field ( string_data . ld ptr ) ) { ( ll_map_set of ( string_data ( ll_first_word ( string_data l ) ) ) 1 ) } {}
                } {}
                ? && == pass 2 || ( string_starts_with l `  store %` ) ( string_starts_with l `  store {` ) {
                    : LlStore st ( ll_parse_store ( string_data l ) )
                    ? | != . st status 1 ( ll_map_has of ( string_data . st val ) ) { ^ T } {}
                } {}
                = j + j 1
            }
            = b + b 1
        }
        ? && == pass 0 == 0 ( map_len [String i] field ) { ^ F } {}
        ? && == pass 1 == 0 ( map_len [String i] of ) { ^ F } {}
        = pass + pass 1
    }
    ^ F
}

// Does what is put in slot `s` on line `j0` of block `b0` lie there yet where a run comes to line `j1` of `b1`?
@ __tp_reaches LlFn f ( Vec ( Vec i ) ) succs String s i b0 i j0 i b1 i j1 → b {
    : ( Vec b ) seen ( vec_zeroed [b] ( vec_len [LlBlock] . f blocks ) )
    : ( Vec i ) work ( vec_new [i] )
    ( vec_push [i] work b0 )
    : ~ b first T
    ~ > ( vec_len [i] work ) 0 {
        : i b ?? ( vec_pop [i] work ) { T y → y F → 0 }
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j ? first + j0 1 0
        = first F
        : ~ b on T
        ~ && on < j ( vec_len [String] ls ) {
            ? && == b b1 == j j1 { ^ T } {}
            : LlStore st ( ll_parse_store ( string_data ( vec_at [String] ls j ) ) )
            ? && == . st status 1 ( string_eq . st ptr s ) { = on F } {}
            = j + j 1
        }
        ? on {
            : ( Vec i ) to ( vec_at [( Vec i )] succs b )
            : ~ i k 0
            ~ < k ( vec_len [i] to ) {
                : i x ( vec_at [i] to k )
                ? < x 0 {} { ? ! ( vec_at [b] seen x ) { ( vec_set [b] seen x T ) ( vec_push [i] work x ) } {} }
                = k + k 1
            }
        } {}
    }
    ^ F
}

// `call void @__nurl_rawdrop.<n>(i1 …, ptr %s)`, line `j1` of block `b1`: is the value that lies in `%s` then, by
// whatever name, put in memory, too?
@ __tp_let_go_new LlFn f TpIn in ( Vec ( Vec i ) ) succs i b1 i j1 String l → b {
    : LlCall c ( ll_parse_call ( string_data l ) )
    ? != 2 ( vec_len [String] . c raw_args ) { ^ F } {}
    // (told not to: it lets nothing go)
    : String flag ( string_trim ( vec_at [String] . c raw_args 0 ) )
    ? | ( nc_is flag `i1 false` ) ( nc_is flag `i1 0` ) { ^ F } {}
    : String s ( ll_last_word ( string_data ( string_trim ( vec_at [String] . c raw_args 1 ) ) ) )
    ? ! ( ll_map_has . in slot ( string_data s ) ) { ^ F } {}
    : ( HashMap String i ) names ( map_new [String i] )
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : LlStore st ( ll_parse_store ( string_data ( vec_at [String] ls j ) ) )
            ? && && == . st status 1 && ( string_eq . st ptr s ) ( __tp_reaches f succs s b j b1 j1 ) ( ll_is_reg ( string_data . st val ) ) { ( __tp_named_so in . st val names ) } {}
            = j + j 1
        }
        = b + b 1
    }
    = b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : LlStore st ( ll_parse_store ( string_data ( vec_at [String] ls j ) ) )
            ? && && && == . st status 1 ( ll_is_reg ( string_data . st val ) ) ! ( ll_map_has . in slot ( string_data . st ptr ) ) ( __tp_elsewhere in . st ptr ) {
                : ( HashMap String i ) put ( map_new [String i] )
                ( __tp_named_so in . st val put )
                : ( Vec String ) ks ( map_keys [String i] put )
                : ~ i k 0
                ~ < k ( vec_len [String] ks ) { ? ( ll_map_has names ( string_data ( vec_at [String] ks k ) ) ) { ^ T } {} = k + k 1 }
            } {}
            = j + j 1
        }
        = b + b 1
    }
    ^ F
}

// The names that the value `v` comes by, `v` with them, into `out`: what a `select`, a `phi`, a `freeze` or a
// `bitcast` makes it of.
@ __tp_named_so TpIn in String v ( HashMap String i ) out → v {
    : ( Vec String ) work ( vec_new [String] )
    ( vec_push [String] work ( string_clone v ) )
    ~ > ( vec_len [String] work ) 0 {
        : String r ?? ( vec_pop [String] work ) { T y → y F → ( string_new ) }
        ? ! ( ll_map_has out ( string_data r ) ) {
            ( ll_map_set out ( string_data r ) 1 )
            : i di ( ll_map_get . in at ( string_data r ) )
            ? >= di 0 {
                : String d ( string_trim ( vec_at [String] . in defs di ) )
                ? | | ( string_starts_with d `select ` ) ( string_starts_with d `phi ` ) | ( string_starts_with d `freeze ` ) ( string_starts_with d `bitcast ` ) { ( __tp_values_of d work ) } {}
            } {}
        } {}
    }
}

// The values that `select i1 %c, T %a, T %b`, `phi T [ %a, %l ], …`, `freeze T %a` or `bitcast T %a to U` is made
// of, into `out`: not the condition, nor a label.
@ __tp_values_of String d ( Vec String ) out → v {
    : ( Slice u ) t ( slice_of_str ( string_data d ) )
    : i n ( slice_len [u] t )
    ? ( string_starts_with d `phi ` ) {
        : ~ i k 0
        ~ < k n {
            ? && == ( slice_byte t k ) 91 && < + k 2 n && == ( slice_byte t + k 1 ) 32 == ( slice_byte t + k 2 ) 37 {
                : ( Vec String ) rs ( vec_new [String] )
                ( ll_find_regs_from t + k 1 rs )
                ? > ( vec_len [String] rs ) 0 { ( vec_push [String] out ( string_clone ( vec_at [String] rs 0 ) ) ) } {}
            } {}
            = k + k 1
        }
        ^ v
    } {}
    ? ! ( string_starts_with d `select ` ) { ( ll_find_regs ( string_data d ) out ) ^ v } {}
    : ( Vec String ) ps ( ll_split_top t 7 n )
    : ~ i k 1
    ~ < k ( vec_len [String] ps ) { ( ll_find_regs ( string_data ( vec_at [String] ps k ) ) out ) = k + k 1 }
}

// A field's value, loaded whole, is put in a slot of the frame's on line `j0` of block `b0`. Does a run come from
// there to where the slot's flag goes up, with the field left as it was?
@ __tp_left_there LlMod m TvCtx ctx LlFn f TpIn in ( Vec ( Vec i ) ) succs i b0 i j0 → b {
    : LlStore st ( ll_parse_store ( string_data ( vec_at [String] . ( vec_at [LlBlock] . f blocks b0 ) lines j0 ) ) )
    ? || != . st status 1 || ! ( ll_is_reg ( string_data . st val ) ) ! ( ll_map_has . in slot ( string_data . st ptr ) ) { ^ F } {}
    : i vi ( ll_map_get . in at ( string_data . st val ) )
    ? || < vi 0 ! ( string_starts_with ( vec_at [String] . in defs vi ) `load ` ) { ^ F } {}
    : LlLoad ld ( ll_parse_load ( string_data ( __tp_as_line ( vec_at [String] . in defs vi ) ) ) )
    ? || != . ld status 1 ! ( tv_owns ctx m ( string_data . ld ty ) ) { ^ F } {}
    : i di ( ll_map_get . in at ( string_data . ld ptr ) )
    ? < di 0 { ^ F } {}
    // (a field of a struct, not an element by its number: whose that is its container's count says)
    : String d ( vec_at [String] . in defs di )
    ? ! && && ( string_starts_with d `getelementptr %` ) ( string_contains d `, i32 0, i32 ` ) ( __tp_elsewhere in . ld ptr ) { ^ F } {}
    : ( HashMap String i ) flags ( __tp_flags_of f in . st ptr )
    ? == 0 ( map_len [String i] flags ) { ^ F } {}
    : String place ( __tp_addr in . ld ptr 0 )
    : ( Vec b ) seen ( vec_zeroed [b] ( vec_len [LlBlock] . f blocks ) )
    : ( Vec i ) work ( vec_new [i] )
    // (emptied between the load and the store: no run has both)
    ? ( __tp_emptied_before f in place . ld reg b0 j0 ) { ^ F } {}
    ( vec_push [i] work b0 )
    : ~ b first T
    ~ > ( vec_len [i] work ) 0 {
        : i b ?? ( vec_pop [i] work ) { T y → y F → 0 }
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j ? first + j0 1 0
        = first F
        : ~ b on T
        ~ && on < j ( vec_len [String] ls ) {
            : s l ( string_data ( vec_at [String] ls j ) )
            : LlFlagStore up ( ll_store_flag l )
            ? && && == . up kind 1 . up val_bool ( ll_map_has flags ( string_data . up ptr ) ) { ^ T } {}
            : LlStore o ( ll_parse_store l )
            ? && == . o status 1 || ( string_eq . o ptr . st ptr ) && ( __tp_same_place in . o ptr place ) ! ( __tp_same_value in . o val . ld reg ) { = on F } {}
            = j + j 1
        }
        ? on {
            : ( Vec i ) to ( vec_at [( Vec i )] succs b )
            : ~ i k 0
            ~ < k ( vec_len [i] to ) {
                : i x ( vec_at [i] to k )
                ? < x 0 {} { ? ! ( vec_at [b] seen x ) { ( vec_set [b] seen x T ) ( vec_push [i] work x ) } {} }
                = k + k 1
            }
        } {}
    }
    ^ F
}

// Is `v` the value `r`, by whatever name, or read out of where it lies?
@ __tp_same_value TpIn in String v String r → b {
    ? ! ( ll_is_reg ( string_data v ) ) { ^ F } {}
    : ( HashMap String i ) names ( map_new [String i] )
    ( __tp_named_so in v names )
    ? ( ll_map_has names ( string_data r ) ) { ^ T } {}
    : i a ( ll_map_get . in at ( string_data v ) )
    : i b ( ll_map_get . in at ( string_data r ) )
    ? | < a 0 < b 0 { ^ F } {}
    ^ && ( string_starts_with ( vec_at [String] . in defs a ) `load ` ) ( string_eq ( ll_last_word ( string_data ( vec_at [String] . in defs a ) ) ) ( ll_last_word ( string_data ( vec_at [String] . in defs b ) ) ) )
}

@ __tp_same_place TpIn in String p String place → b {
    ? ( ll_map_has . in slot ( string_data p ) ) { ^ F } {}
    : String a ( __tp_addr in p 0 )
    ^ && > ( string_len a ) 0 ( string_eq a place )
}

// Is `place` stored in above line `j0` of the block, past the load that makes `r`?
@ __tp_emptied_before LlFn f TpIn in String place String r i b0 i j0 → b {
    : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b0 ) lines
    : ~ i j - j0 1
    ~ >= j 0 {
        : String l ( vec_at [String] ls j )
        ? && ( string_starts_with l `  %` ) ( string_eq ( ll_first_word ( string_data l ) ) r ) { ^ F } {}
        : LlStore o ( ll_parse_store ( string_data l ) )
        ? && && == . o status 1 ( __tp_same_place in . o ptr place ) ! ( __tp_same_value in . o val r ) { ^ T } {}
        = j - j 1
    }
    ^ F
}

// The flags that say whether slot `s` owns what it has: those read for its release, or named beside it in the
// journal.
@ __tp_flags_of LlFn f TpIn in String s → ( HashMap String i ) {
    : ( HashMap String i ) out ( map_new [String i] )
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : String l ( vec_at [String] ls j )
            ? && ( string_starts_with l `  call void @` ) ( ll_has_reg_tok ( string_data l ) ( string_data s ) ) {
                : LlCall c ( ll_parse_call ( string_data l ) )
                : ( Vec String ) rs ( vec_new [String] )
                ? && . c is_call || ( string_starts_with . c callee `@__dropif_` ) ( string_starts_with . c callee `@nurl_journal_push_drop2` ) { ( ll_find_regs ( string_data l ) rs ) } {}
                : ~ i k 0
                ~ < k ( vec_len [String] rs ) {
                    : String r ( vec_at [String] rs k )
                    ? ! ( string_eq r s ) {
                        : i di ( ll_map_get . in at ( string_data r ) )
                        ? >= di 0 {
                            : String d ( string_trim ( vec_at [String] . in defs di ) )
                            ( ll_map_set out ( string_data ? ( string_starts_with d `load i1, ` ) ( ll_last_word ( string_data d ) ) r ) 1 )
                        } {}
                    } {}
                    = k + k 1
                }
            } {}
            = j + j 1
        }
        = b + b 1
    }
    ^ out
}

// Is a value that `@__nurl_rawdrop.<n>` let go where it lies let go there again, or read whole, in the same
// block of code and before another is put there? (AGORA-2217: the put asks for one release above it, and
// one more was not seen.)
@ tp_gone_twice LlFn f → b {
    : TpIn in ( __tp_in f )
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : String key ( __tp_let_go_at in ( vec_at [String] ls j ) )
            ? && > ( string_len key ) 0 ( __tp_named_again in ls + j 1 key ) { ^ T } {}
            = j + j 1
        }
        = b + b 1
    }
    ^ F
}

// What address `call void @__nurl_rawdrop.<n>(i1 …, ptr %p)` lets go at, written out; empty for any other
// line.
@ __tp_let_go_at TpIn in String l → String {
    ? ! ( string_starts_with l `  call void @__nurl_rawdrop.` ) { ^ ( string_new ) } {}
    : LlCall c ( ll_parse_call ( string_data l ) )
    ? | ! . c is_call != 2 ( vec_len [String] . c raw_args ) { ^ ( string_new ) } {}
    ^ ( __tp_addr in ( ll_last_word ( string_data ( string_trim ( vec_at [String] . c raw_args 1 ) ) ) ) 0 )
}

// From line `j` on, is `key` let go, or loaded from, before it is stored in?
@ __tp_named_again TpIn in ( Vec String ) ls i j0 String key → b {
    : ~ i j j0
    ~ < j ( vec_len [String] ls ) {
        : String l ( vec_at [String] ls j )
        ? ( string_eq key ( __tp_let_go_at in l ) ) { ^ T } {}
        : LlStore st ( ll_parse_store ( string_data l ) )
        ? && == . st status 1 ( string_eq key ( __tp_addr in . st ptr 0 ) ) { ^ F } {}
        : LlLoad ld ( ll_parse_load ( string_data l ) )
        ? && == . ld status 1 ( string_eq key ( __tp_addr in . ld ptr 0 ) ) { ^ T } {}
        = j + j 1
    }
    ^ F
}

// Is `st` the store of a closure in a part of a slot? What the slot has there is the slot's own, and goes
// where another is put over it (AGORA-2221).
@ __tp_closure_part TpIn in LlStore st → b { ^ && ( _tg_is_closure ( string_data . st ty ) ) ( ll_names_one ( string_data ( __tp_addr in . st ptr 0 ) ) . in slot ) }

// How many such puts does `f`, as the module has it, make?
@ tp_loose_puts LlMod m TvCtx ctx LlFn f → i {
    : i has ( tp_marks m ctx f )
    ? != 1 % has 2 { ^ 0 } {}
    ^ ( tp_puts_over m ctx ?? ( tp_norm m ctx f has ) { T g → g F → f } )
}

// Is what lay at `p` released there above line `j`, by `call void @__nurl_rawdrop.<n>(i1 true, ptr %q)`
// with %q the same address, and nothing called or stored in memory since?
@ __tp_let_go_there LlMod m TvCtx ctx TpIn in ( Vec String ) ls i j String p String ty → b {
    : String key ( __tp_addr in p 0 )
    ? == 0 ( string_len key ) { ^ F } {}
    : ~ i k - j 1
    ~ >= k 0 {
        : String l ( vec_at [String] ls k )
        ? >= ( nurl_str_find ( string_data l ) `call ` ) 0 {
            ? ! ( string_starts_with l `  call void @__nurl_rawdrop.` ) { ^ F } {}
            : LlCall c ( ll_parse_call ( string_data l ) )
            ? | ! . c is_call != 2 ( vec_len [String] . c raw_args ) { ^ F } {}
            ? ! ( nc_is ( string_trim ( vec_at [String] . c raw_args 0 ) ) `i1 true` ) { ^ F } {}
            // (…all of it: the helper's release is of the type that is put in)
            : i fi ( ll_map_get . ctx fn_ix ( string_data ( string_substr . c callee 1 - ( string_len . c callee ) 1 ) ) )
            ? | < fi 0 ! ( string_eq ( tg_layout m ( string_clone ty ) ) ( tg_layout m ( __tp_drops m ctx ( vec_at [LlFn] . m fns fi ) ) ) ) { ^ F } {}
            ^ ( string_eq key ( __tp_addr in ( ll_last_word ( string_data ( string_trim ( vec_at [String] . c raw_args 1 ) ) ) ) 0 ) )
        } {}
        : LlStore st ( ll_parse_store ( string_data l ) )
        ? | == . st status -1 && == . st status 1 ! ( ll_map_has . in slot ( string_data . st ptr ) ) { ^ F } {}
        = k - k 1
    }
    ^ F
}

// Is the store on line `j` that of a closure over another whose environment is let go in the block,
//     %o = load C, C* %p
//     %e = extractvalue C %o, 1                       (or a `select` of it under its mark)
//     store C %v, C* %p
//     call void @nurl_closure_drop(i8* %e)
// or the same one stored there again?
@ __tp_closure_over TpIn in ( Vec String ) ls i j LlStore st → b {
    ? ! ( _tg_is_closure ( string_data . st ty ) ) { ^ F } {}
    : String key ( __tp_addr in . st ptr 0 )
    ? == 0 ( string_len key ) { ^ F } {}
    : ~ i k - j 1
    ~ >= k 0 {
        : s l ( string_data ( vec_at [String] ls k ) )
        : LlStore s0 ( ll_parse_store l )
        ? == . s0 status -1 { ^ F } {}
        ? && == . s0 status 1 ! ( ll_map_has . in slot ( string_data . s0 ptr ) ) { ^ && ( string_eq . s0 val . st val ) ( string_eq key ( __tp_addr in . s0 ptr 0 ) ) } {}
        // (no call between but the release of an environment)
        ? && >= ( nurl_str_find l `call ` ) 0 == 0 ( nurl_str_starts l `  call void @nurl_closure_drop(` ) { ^ F } {}
        : LlLoad pl ( ll_parse_load l )
        ? && && == . pl status 1 ( string_eq . pl ty . st ty ) ( string_eq key ( __tp_addr in . pl ptr 0 ) ) { ^ ( __tp_env_gone in ls j . pl reg ( ll_names_one ( string_data key ) . in slot ) ) } {}
        = k - k 1
    }
    ^ F
}

// Does the block let go of the environment of the closure `%o`, with nothing else called between that
// and line `j`?
@ __tp_env_gone TpIn in ( Vec String ) ls i j String o b own → b {
    : String part ( string_from ` ` )
    ( string_push_str part ( string_data o ) )
    ( string_push_str part `, 1` )
    : ~ i q 0
    ~ < q ( vec_len [String] ls ) {
        : String l ( vec_at [String] ls q )
        ? ( string_starts_with l `  call void @nurl_closure_drop(i8* %` ) {
            : LlCall c ( ll_parse_call ( string_data l ) )
            : ~ String d ( __tp_made_as in ( ll_last_word ( string_data ( vec_at [String] . c raw_args 0 ) ) ) )
            // (…under a mark that is true: under another it may be null. In a part of a slot, under the
            // slot's own flag)
            ? | ( string_starts_with d `select i1 true, ` ) && own ( string_starts_with d `select i1 %` ) {
                : ( Slice u ) t ( slice_of_str ( string_data d ) )
                : ( Vec String ) ps ( ll_split_top t 7 ( slice_len [u] t ) )
                ? > ( vec_len [String] ps ) 1 { = d ( __tp_made_as in ( ll_last_word ( string_data ( string_trim ( vec_at [String] ps 1 ) ) ) ) ) } {}
            } {}
            ? && ( string_starts_with d `extractvalue ` ) ( string_ends_with d ( string_data part ) ) { ^ ( __tp_quiet ls ? < q j q j ? < q j j q ) } {}
        } {}
        = q + q 1
    }
    ^ F
}

// Is there no call between lines `a` and `z`? (One that stopped there, another environment's release
// too, would leave the old environment to nobody, or the place with one that is gone.)
@ __tp_quiet ( Vec String ) ls i a i z → b {
    : ~ i k + a 1
    ~ < k z {
        : s l ( string_data ( vec_at [String] ls k ) )
        ? >= ( nurl_str_find l `call ` ) 0 { ^ F } {}
        = k + k 1
    }
    ^ T
}

@ __tp_made_as TpIn in String r → String {
    : i di ( ll_map_get . in at ( string_data r ) )
    ^ ? < di 0 ( string_new ) ( string_trim ( vec_at [String] . in defs di ) )
}

// Is the address `p` in a slot of the function, or in memory a call gave it?
@ __tp_made LlMod m TpIn in String p0 → b {
    : ~ String p ( string_clone p0 )
    : ~ i hops 0
    ~ < hops 24 {
        ? ( ll_map_has . in slot ( string_data p ) ) { ^ T } {}
        : i di ( ll_map_get . in at ( string_data p ) )
        ? < di 0 { ^ F } {}
        : String d ( vec_at [String] . in defs di )
        ? ( string_contains d `call ` ) { ^ ( __tp_allocates m d ) } {}
        ? ( string_starts_with d `load ` ) {
            : String from ( ll_last_word ( string_data d ) )
            : i gi ( ll_map_get . in puts ( string_data from ) )
            ? | ! ( ll_map_has . in slot ( string_data from ) ) < gi 0 { ^ F } {}
            = p ( string_clone ( vec_at [String] . in given gi ) )
        } {
            : ( Slice u ) t ( slice_of_str ( string_data d ) )
            ? ( string_starts_with d `getelementptr ` ) {
                : ( Vec String ) ps ( ll_split_top t 14 ( slice_len [u] t ) )
                ? < ( vec_len [String] ps ) 2 { ^ F } {}
                = p ( ll_last_word ( string_data ( string_trim ( vec_at [String] ps 1 ) ) ) )
            } {
                : i to ( nurl_str_find ( string_data d ) ` to ` )
                ? < to 0 { ^ F } {}
                = p ( ll_last_word ( string_data ( string_substr d 0 to ) ) )
            }
        }
        = hops + hops 1
    }
    ^ F
}

// Is `d` a call of the runtime's that makes a new block (and not a function of the module's by its
// name)?
@ __tp_allocates LlMod m String d → b {
    : String l ( string_from `  %r = ` )
    ( string_push_str l ( string_data d ) )
    : LlCall c ( ll_parse_call ( string_data l ) )
    ? ! && && . c is_call . c has_callee ( string_starts_with . c callee `@` ) { ^ F } {}
    : String nm ( string_substr . c callee 1 - ( string_len . c callee ) 1 )
    ^ && && ( _tv_is_word TP_ALLOCATES ( string_data nm ) ) ( ll_map_has . m decl_fns ( string_data nm ) ) ! ( ll_map_has . m def_fns ( string_data nm ) )
}
