// tv_box.nu — the functions that let a counted block go, for the drop validator (tv.nu)
//
// A library handle holds one owner's share of a block: `Shared` and `Arc` of a counted one, `Box`
// of one it has to itself. Its destructor takes the handle's one pointer for a number, takes the
// share off the count, and where that was the last one moves the value out and frees the block:
//
//     %z = icmp eq i64 0, %p                                   nothing behind it: done
//     %l = call i64 @nurl_rc_release(i8* %q)                   one share fewer; not 0 was the last
//     %v = load T, T* (field 1 of the block)                   the value, moved out …
//     store T zeroinitializer, … (field 1)                     … and nothing left in its place
//     call void @nurl_free(i8* %q)
//
// tv.nu's walk of owners follows no number, so the handle was a value that leaks. Here every path of
// such a function is read by itself (they have no loop), with what is known of the block on it. On
// each, the share goes once, or there is no block; where it was the last, each owner in the block is
// moved out once, then the block is freed once and named no more; where it was not, the block is not
// touched; and nothing that may panic runs while a share or a block is still owed. A function that
// holds to that takes its handle over, and the walk reads it so (tb_norm). Nothing is assumed of its
// releases (tv_raw.nu). The count itself is the runtime's to keep.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/hashmap.nu`
$ `util.nu`
$ `llvm_ir.nu`
$ `tv_core.nu`
$ `tv_glue.nu`

// What a register or a slot of the function holds: the block's address; what the count's release
// said; an answer about either; the address of the handle's pointer, or of a field of the block.
: i BX_NONE -1
: i BX_BLOCK 1
: i BX_SAID 2
: i BX_IS_NULL 3
: i BX_NOT_NULL 4
: i BX_HANDLE_AT 5
: i BX_VALUE_AT 99
: i BX_FIELD_AT 100
// (`said == k`, `said != k`: 1000 + 2k, and one more)
: i BX_SAID_IS 1000

// How the block is counted: not at all, by nurl_rc_release (1: the last), by nurl_arc_release (2: the
// last, and nobody watches it; 1: the last, with a share of the watchers' to give back), or by the
// watchers' own nurl_arc_weak_release.
: i BC_ONE 0
: i BC_RC 1
: i BC_ARC 2
: i BC_WEAK 3

// What is known on a path. `gone`: the share has been taken off (or handed to a function that does);
// `said`: what the count answered, -1 not known, `not_said`: it was not that; `freed`: the block.
: BxPath { b ok b null b not_null b gone i said b said_not_0 b freed ( Vec i ) moved ( Vec i ) emptied }

// Does `f` let the block of its one parameter go, a handle or its address?
@ tb_lets_go LlMod m TvCtx ctx LlFn f → b {
    ? != 1 ( vec_len [String] . f ptypes ) { ^ F } {}
    : i had ( ll_map_get . ctx boxes ( string_data . f name ) )
    ? >= had 0 { ^ == had 1 } {}
    // (asked of itself, it is none)
    ( ll_map_set . ctx boxes ( string_data . f name ) 0 )
    : i how ( __bx_count_of f )
    ? < how 0 { ^ F } {}
    : ~ ( Vec i ) path ( vec_new [i] )
    ( vec_push [i] path 0 )
    : ~ i left 400
    : b ok ( __bx_paths m ctx f how path left )
    ? ok { ( ll_map_set . ctx boxes ( string_data . f name ) 1 ) } {}
    ^ ok
}

// Does `f` take a share off the block of its one parameter, and not let go what it has to (AGORA-2219)?
@ tb_keeps LlMod m TvCtx ctx LlFn f → b {
    ? != 1 ( vec_len [String] . f ptypes ) { ^ F } {}
    ^ && > ( __bx_count_of f ) BC_ONE ! ( tb_lets_go m ctx f )
}

// How is the block counted that `f` lets go: by the runtime's function it calls, or not at all, where
// it frees one; -1 where it does neither.
@ __bx_count_of LlFn f → i {
    : ~ i how -1
    : ~ b frees F
    : ~ i k 0
    ~ < k ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks k ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : String l ( vec_at [String] ls j )
            ? ( string_contains l `@nurl_rc_release(` ) { = how BC_RC } {}
            ? ( string_contains l `@nurl_arc_release(` ) { = how BC_ARC } {}
            ? ( string_contains l `@nurl_arc_weak_release(` ) { = how BC_WEAK } {}
            ? ( string_contains l `call void @__nurl_fn.rcbox_release__` ) { = how BC_RC } {}
            ? ( string_contains l `call void @nurl_free(` ) { = frees T } {}
            = j + j 1
        }
        = k + k 1
    }
    ^ ? >= how 0 how ? frees BC_ONE -1
}

// Every path of `f` that begins with `path`: does each that can be run hold to it?
@ __bx_paths LlMod m TvCtx ctx LlFn f i how inout ( Vec i ) path inout i left → b {
    ? <= left 0 { ^ F } {}
    = left - left 1
    : LlBlock blk ( vec_at [LlBlock] . f blocks ( vec_at [i] path - ( vec_len [i] path ) 1 ) )
    : i n ( vec_len [String] . blk lines )
    ? == n 0 { ^ F } {}
    : String e ( string_trim ( vec_at [String] . blk lines - n 1 ) )
    ? ( string_starts_with e `ret ` ) { ^ && ( nc_is e `ret void` ) ( __bx_run m ctx f how path ) } {}
    : ( Vec String ) ws ( string_split e ` ` )
    ? ! ( string_starts_with e `br ` ) { ^ F } {}
    : ~ i k 1
    : ~ b ok T
    ~ && ok < k ( vec_len [String] ws ) {
        ? ( nc_is ( vec_at [String] ws - k 1 ) `label` ) {
            : String w ( vec_at [String] ws k )
            : i to ( __bx_block f ( string_data ( string_substr w 1 - ( string_len w ) ? ( string_ends_with w `,` ) 2 1 ) ) )
            // (a block met again: a loop)
            ? | < to 0 ( tv_vec_has_i path to ) { = ok F } {
                ( vec_push [i] path to )
                = ok ( __bx_paths m ctx f how path left )
                : ?i _p ( vec_pop [i] path )
            }
        } {}
        = k + k 1
    }
    ^ ok
}

@ __bx_block LlFn f s lab → i {
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        ? ( nc_is . ( vec_at [LlBlock] . f blocks b ) label lab ) { ^ b } {}
        = b + b 1
    }
    ^ -1
}

// One path, from the entry to a `ret`: T where it holds, or where no run takes it.
@ __bx_run LlMod m TvCtx ctx LlFn f i how ( Vec i ) path → b {
    : ( HashMap String i ) val ( map_new [String i] )
    : ( HashMap String i ) slot ( map_new [String i] )
    : ( HashMap String i ) home ( map_new [String i] )
    : String par ( vec_at [String] . f params 0 )
    : String pty ( vec_at [String] . f ptypes 0 )
    : b handle ( string_starts_with pty `%` )
    ? ! handle { ( ll_map_set val ( string_data par ) BX_BLOCK ) } {}
    : ~ BxPath st @ BxPath { T F == how BC_WEAK F -1 F F ( vec_new [i] ) ( vec_new [i] ) }
    : ~ String bty ( string_new )
    : ~ i pi 0
    ~ < pi ( vec_len [i] path ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks ( vec_at [i] path pi ) ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : String l ( string_trim ( vec_at [String] ls j ) )
            ? ( string_starts_with l `br i1 ` ) {
                : i way ( __bx_branch f l val st ? < + pi 1 ( vec_len [i] path ) ( vec_at [i] path + pi 1 ) -1 )
                // (a side no run takes)
                ? == way 0 { ^ T } {}
            } {
                ? ! | ( string_starts_with l `;` ) == 0 ( string_len l ) {
                    ? ! ( __bx_line m ctx f how l par pty val slot home bty st ) { ^ F } {}
                } {}
            }
            = j + j 1
        }
        = pi + pi 1
    }
    // (nothing behind it, or its share gone; the last one's block freed)
    ? . st null { ^ T } {}
    ? ! . st gone { ^ F } {}
    ^ | . st freed && ! . st said_not_0 == . st said 0
}

// Can a run that comes to this branch go on to block `to`? What it learns there is noted.
@ __bx_branch LlFn f String l ( HashMap String i ) val inout BxPath st i to → i {
    : LlBrCond bc ( ll_br_cond ( string_data l ) )
    ? ! . bc ok { ^ 0 } {}
    : b yes == to ( __bx_block f ( string_data . bc t_lab ) )
    : s c ( string_data . bc cond )
    ? | ( nc_is . bc cond `true` ) ( nc_is . bc cond `1` ) { ^ ? yes 1 0 } {}
    ? | ( nc_is . bc cond `false` ) ( nc_is . bc cond `0` ) { ^ ? yes 0 1 } {}
    : i v ( ll_map_get val c )
    ? | == v BX_IS_NULL == v BX_NOT_NULL {
        : b null == yes == v BX_IS_NULL
        ? | && null . st not_null && ! null . st null { ^ 0 } {}
        ? null { = . st null T } { = . st not_null T }
        ^ 1
    } {}
    ? >= v BX_SAID_IS {
        : i k / - v BX_SAID_IS 2
        : b is == yes == 0 % v 2
        ? is {
            ? | && >= . st said 0 != . st said k && == k 0 . st said_not_0 { ^ 0 } {}
            = . st said k
        } {
            ? == . st said k { ^ 0 } {}
            ? == k 0 { = . st said_not_0 T } {}
        }
        ^ 1
    } {}
    ^ 1
}

// What line `l` does to the block on this path; F where it does what none may.
@ __bx_line LlMod m TvCtx ctx LlFn f i how String l String par String pty ( HashMap String i ) val ( HashMap String i ) slot ( HashMap String i ) home inout String bty inout BxPath st → b {
    : s ls ( string_data l )
    // a store: the handle into its slot, a word of ours into one, nothing into a moved field's place
    : LlStore ps ( ll_parse_store ls )
    ? == . ps status -1 { ^ F } {}
    ? == . ps status 1 {
        ? && ( string_eq . ps val par ) ( string_starts_with pty `%` ) { ( ll_map_set home ( string_data . ps ptr ) 1 ) ^ T } {}
        : i v ( ll_map_get val ( string_data . ps val ) )
        : i at ( ll_map_get val ( string_data . ps ptr ) )
        ? >= at BX_VALUE_AT {
            ? | . st freed ! ( nc_is . ps val `zeroinitializer` ) { ^ F } {}
            ( vec_push [i] . st emptied at )
            ^ ( tv_vec_has_i . st moved at )
        } {}
        ? | >= at 0 ( ll_map_has home ( string_data . ps ptr ) ) { ^ F } {}
        ? < v 0 { ( ll_map_del slot ( string_data . ps ptr ) ) ^ T } {}
        ? ! ( __bx_is_slot f . ps ptr ) { ^ F } {}
        ( ll_map_set slot ( string_data . ps ptr ) v )
        ^ T
    } {}
    : ~ i rs 0
    : ( Slice u ) t ( slice_of_str ls )
    : String r ?? ( ll_lhs_reg t rs ) { T x → x F → ( string_new ) }
    : String d ? > ( string_len r ) 0 ( ll_cut t rs - ( slice_len [u] t ) rs ) ( string_clone l )
    : ( Vec String ) regs ( vec_new [String] )
    ( ll_find_regs ( string_data d ) regs )
    // (the one register of ours it names)
    : ~ i ours -1
    : ~ i many 0
    : ~ b homely F
    : ~ i k 0
    ~ < k ( vec_len [String] regs ) {
        : s w ( string_data ( vec_at [String] regs k ) )
        ? ( ll_map_has val w ) { = ours ( ll_map_get val w ) = many + many 1 } {}
        ? | ( ll_map_has home w ) && ( nc_is par w ) ( string_starts_with pty `%` ) { = homely T } {}
        = k + k 1
    }
    ? ( string_contains d `call ` ) { ^ ( __bx_call m ctx f how l r ours many homely val bty st ) } {}
    ? ( string_starts_with d `alloca ` ) { ^ T } {}
    ? ( string_starts_with d `load ` ) {
        : LlLoad pl ( ll_parse_load ls )
        ? != . pl status 1 { ^ F } {}
        ? ( ll_map_has slot ( string_data . pl ptr ) ) { ( ll_map_set val ( string_data r ) ( ll_map_get slot ( string_data . pl ptr ) ) ) ^ T } {}
        ? == ours BX_HANDLE_AT { ( ll_map_set val ( string_data r ) BX_BLOCK ) ^ T } {}
        ? >= ours BX_VALUE_AT {
            // (the value, whole, out of a block that is ours alone by now, and once)
            ? | . st freed | ! ( __bx_last how st ) ( tv_vec_has_i . st moved ours ) { ^ F } {}
            ? ! ( nc_is ( __bx_field_ty m bty ours ) ( string_data . pl ty ) ) { ^ F } {}
            ( vec_push [i] . st moved ours )
            ^ T
        } {}
        ^ && == many 0 ! homely
    } {}
    ? && == many 0 ! homely { ^ T } {}
    ? | | ( string_starts_with d `bitcast ` ) ( string_starts_with d `inttoptr ` ) ( string_starts_with d `ptrtoint ` ) {
        ? | != many 1 != ours BX_BLOCK { ^ F } {}
        ( ll_map_set val ( string_data r ) BX_BLOCK )
        ^ T
    } {}
    ? ( string_starts_with d `getelementptr ` ) {
        : ( Slice u ) dt ( slice_of_str ( string_data d ) )
        : ( Vec String ) ps2 ( ll_split_top dt 14 ( slice_len [u] dt ) )
        : i np ( vec_len [String] ps2 )
        ? | < np 3 ! ( nc_is ( string_trim ( vec_at [String] ps2 2 ) ) `i32 0` ) { ^ F } {}
        ? homely {
            // the handle's one field
            ? ! && == np 4 ( nc_is ( string_trim ( vec_at [String] ps2 3 ) ) `i32 0` ) { ^ F } {}
            ( ll_map_set val ( string_data r ) BX_HANDLE_AT )
            ^ T
        } {}
        ? | != ours BX_BLOCK . st freed { ^ F } {}
        // (one type of block all along)
        : String ty ( string_trim ( vec_at [String] ps2 0 ) )
        ? == 0 ( string_len bty ) { = bty ( string_clone ty ) } {}
        ? ! ( string_eq ty bty ) { ^ F } {}
        // (…and the one the function is named for)
        : String of ( __bx_of ( string_data . f name ) )
        ? | == 0 ( string_len of ) ! ( string_ends_with ty ( string_data of ) ) { ^ F } {}
        ? == np 3 { ( ll_map_set val ( string_data r ) BX_VALUE_AT ) ^ T } {}
        : String ix ( string_trim ( vec_at [String] ps2 3 ) )
        : i fk ? ( string_starts_with ix `i32 ` ) ( _tv_parse_uint ( string_data ( string_substr ix 4 - ( string_len ix ) 4 ) ) ) -1
        ? | != np 4 < fk 0 { ^ F } {}
        ( ll_map_set val ( string_data r ) + BX_FIELD_AT fk )
        ^ T
    } {}
    ? | ( string_starts_with d `icmp eq ` ) ( string_starts_with d `icmp ne ` ) {
        : b eq ( string_starts_with d `icmp eq ` )
        : ( Vec String ) ws ( string_split d ` ` )
        ? | != many 1 != 5 ( vec_len [String] ws ) { ^ F } {}
        : String a ( string_substr ( vec_at [String] ws 3 ) 0 - ( string_len ( vec_at [String] ws 3 ) ) 1 )
        : String o ? ( ll_map_has val ( string_data a ) ) ( string_clone ( vec_at [String] ws 4 ) ) a
        : i c ? ( nc_is o `null` ) 0 ( _tv_parse_uint ( string_data o ) )
        ? < c 0 { ^ F } {}
        ? && == ours BX_BLOCK == c 0 { ( ll_map_set val ( string_data r ) ? eq BX_IS_NULL BX_NOT_NULL ) ^ T } {}
        ? != ours BX_SAID { ^ F } {}
        ( ll_map_set val ( string_data r ) + + BX_SAID_IS * 2 c ? eq 0 1 )
        ^ T
    } {}
    ^ F
}

@ __bx_is_slot LlFn f String p → b {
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

// Is the block this path's alone: never shared, or the last share just gone?
@ __bx_last i how BxPath st → b {
    ? == how BC_ONE { ^ . st not_null } {}
    ^ && . st gone | . st said_not_0 > . st said 0
}

// The type of the block's field at `at` (BX_FIELD_AT), or of the whole of it (BX_VALUE_AT).
@ __bx_field_ty LlMod m String bty i at → String {
    ? == at BX_VALUE_AT { ^ ( string_clone bty ) } {}
    : ( Vec String ) fs ( __bx_fields m bty )
    : i k - at BX_FIELD_AT
    ^ ? < k ( vec_len [String] fs ) ( string_trim ( vec_at [String] fs k ) ) ( string_new )
}

@ __bx_fields LlMod m String bty → ( Vec String ) {
    : i ni ( ll_map_get . m type_idx ( string_data bty ) )
    ? < ni 0 { ^ ( vec_new [String] ) } {}
    : String body ( string_trim ( vec_at [String] . m type_body ni ) )
    ? ! ( string_starts_with body `{` ) { ^ ( vec_new [String] ) } {}
    ^ ( ll_split_top ( slice_of_str ( string_data body ) ) 1 - ( string_len body ) 1 )
}

// Has every owner in the block been moved out of it, and nothing been left in its place?
@ __bx_empty LlMod m TvCtx ctx i how String bty BxPath st → b {
    // (a block whose value was never named: of what type is not said, so not that it owns nothing)
    ? == how BC_WEAK { ^ T } {}
    ? == 0 ( string_len bty ) { ^ F } {}
    : ( Vec String ) fs ? == how BC_ONE ( vec_new [String] ) ( __bx_fields m bty )
    ? == how BC_ONE {
        ? ! ( __bx_owns m ctx bty ) { ^ T } {}
        ^ && ( tv_vec_has_i . st moved BX_VALUE_AT ) ( tv_vec_has_i . st emptied BX_VALUE_AT )
    } {}
    ? == 0 ( vec_len [String] fs ) { ^ F } {}
    : ~ i k 0
    ~ < k ( vec_len [String] fs ) {
        : i at + BX_FIELD_AT k
        ? && ( __bx_owns m ctx ( string_trim ( vec_at [String] fs k ) ) ) ! && ( tv_vec_has_i . st moved at ) ( tv_vec_has_i . st emptied at ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

@ __bx_owns LlMod m TvCtx ctx String ty → b { ^ | ( tv_owns ctx m ( string_data ty ) ) ( tg_owns ctx ( string_data ( tg_norm ( string_data ty ) ) ) ) }

@ __bx_call LlMod m TvCtx ctx LlFn f i how String l String r i ours i many b homely ( HashMap String i ) val String bty inout BxPath st → b {
    : LlCall c ( ll_parse_call ( string_data l ) )
    ? ! && . c is_call . c has_callee { ^ F } {}
    : s cal ( string_data . c callee )
    ? && == many 0 ! homely {
        // (no other address is let go here: of one that is not the block's nothing is known)
        ? ( _tv_is_word `@nurl_free @nurl_free_nonnull @nurl_block_free @nurl_rc_release @nurl_arc_release @nurl_arc_weak_release` cal ) { ^ F } {}
        // (while a share or a block is owed, nothing that may panic)
        : b owed && ! . st null | ! . st gone && ( __bx_last how st ) ! . st freed
        ^ | ! owed ( _tv_nopanic_callee cal )
    } {}
    ? | homely | != many 1 | != ours BX_BLOCK != 1 ( vec_len [String] . c raw_args ) { ^ F } {}
    ? ! . st not_null {
        // (one that asks itself whether there is a block)
        ? | . st null | . st gone ! ( string_starts_with . c callee `@__nurl_fn.rcbox_release__` ) { ^ F } {}
        // (of the handle's own type)
        : String mine ( __bx_of ( string_data . f name ) )
        ? | == 0 ( string_len mine ) ! ( string_eq mine ( __bx_of cal ) ) { ^ F } {}
        ? ! ( __bx_callee m ctx . c callee ) { ^ F } {}
        = . st gone T
        = . st said 0
        ^ T
    } {}
    : b count | | && == how BC_RC ( nc_is . c callee `@nurl_rc_release` ) && == how BC_ARC ( nc_is . c callee `@nurl_arc_release` ) && == how BC_WEAK ( nc_is . c callee `@nurl_arc_weak_release` )
    ? count {
        ? | . st gone == 0 ( string_len r ) { ^ F } {}
        = . st gone T
        ( ll_map_set val ( string_data r ) BX_SAID )
        ^ T
    } {}
    ? | . st freed ! ( __bx_last how st ) { ^ F } {}
    ? ( nc_is . c callee `@nurl_free` ) {
        // (the watchers have none left, where they are counted)
        ? && == how BC_ARC != . st said 2 { ^ F } {}
        = . st gone T
        = . st freed T
        ^ ( __bx_empty m ctx how bty st )
    } {}
    ? && && == how BC_ARC != . st said 2 ( string_starts_with . c callee `@__nurl_fn.__arc_weak_release` ) {
        ? ! ( __bx_callee m ctx . c callee ) { ^ F } {}
        = . st freed T
        ^ ( __bx_empty m ctx how bty st )
    } {}
    ^ F
}

// What `Shared_drop__T`, `rcbox_release__T` is made for, `T` (a file-private one's `__fp7` with it).
@ __bx_of s name → String {
    : i at ( nurl_str_find name `_drop__` )
    ? >= at 0 { ^ ( string_from ( nurl_str_slice name + at 7 - - ( nurl_str_len name ) at 7 ) ) } {}
    : i rl ( nurl_str_find name `rcbox_release__` )
    ^ ? < rl 0 ( string_new ) ( string_from ( nurl_str_slice name + rl 15 - - ( nurl_str_len name ) rl 15 ) )
}

// Does the function `cal` names (its `@` first) let its block go?
@ __bx_callee LlMod m TvCtx ctx String cal → b {
    : i fi ( ll_map_get . ctx fn_ix ( string_data ( string_substr cal 1 - ( string_len cal ) 1 ) ) )
    ^ && >= fi 0 ( tb_lets_go m ctx ( vec_at [LlFn] . m fns fi ) )
}

// `f`, the destructor of a handle of one pointer, that lets the handle's block go: its parameter is
// handed to `@__tv.let_go`, a sink (tv_check_module says so), and what it does by the pointer, all of
// it read above, is the function's own no more: the slot the parameter was put in holds a pointer.
@ tb_norm LlFn f LlMod m TvCtx ctx → ?LlFn {
    ? | != 1 ( vec_len [String] . f ptypes ) == 0 ( vec_len [LlBlock] . f blocks ) { ^ @ ?LlFn { F } } {}
    : String pty ( vec_at [String] . f ptypes 0 )
    ? ! && ( string_starts_with pty `%` ) ( string_contains . f name `_drop__` ) { ^ @ ?LlFn { F } } {}
    : ( Vec String ) fs ( __bx_fields m pty )
    ? | != 1 ( vec_len [String] fs ) ! ( nc_is ( string_trim ( vec_at [String] fs 0 ) ) `i8*` ) { ^ @ ?LlFn { F } } {}
    ? ! ( tb_lets_go m ctx f ) { ^ @ ?LlFn { F } } {}
    : String par ( vec_at [String] . f params 0 )
    : String put ( string_from `  store ` )
    ( string_push_str put ( string_data pty ) )
    ( string_push_str put ` ` )
    ( string_push_str put ( string_data par ) )
    ( string_push_str put `,` )
    : ~ ( Vec LlBlock ) nbs ( vec_new [LlBlock] )
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : LlBlock blk ( vec_at [LlBlock] . f blocks b )
        : ~ ( Vec String ) out ( vec_new [String] )
        : ~ i j 0
        ~ < j ( vec_len [String] . blk lines ) {
            : String l ( vec_at [String] . blk lines j )
            : LlAlloca pa ( ll_parse_alloca ( string_data l ) )
            ? ( string_starts_with l ( string_data put ) ) {
                : String go ( string_from `  call void @__tv.let_go(` )
                ( string_push_str go ( string_data pty ) )
                ( string_push_str go ` ` )
                ( string_push_str go ( string_data par ) )
                ( string_push_str go `)` )
                ( vec_push [String] out go )
                // (an address that says nothing: what is done by it has been read)
                : String at ( string_from `  store i8* inttoptr (i64 1 to i8*), i8** ` )
                ( string_push_str at ( string_data . ( ll_parse_store ( string_data l ) ) ptr ) )
                ( vec_push [String] out at )
            } {
                ? && == . pa status 1 ( string_eq . pa ty pty ) {
                    : String al ( string_from `  ` )
                    ( string_push_str al ( string_data . pa reg ) )
                    ( string_push_str al ` = alloca i8*` )
                    ( vec_push [String] out al )
                } { ( vec_push [String] out ( __bx_as_pointer l pty ) ) }
            }
            = j + j 1
        }
        ( vec_push [LlBlock] nbs @ LlBlock { ( string_clone . blk label ) out } )
        = b + b 1
    }
    ^ @ ?LlFn { T @ LlFn { ( string_clone . f name ) ( vec_clone [String] . f params ) ( vec_clone [String] . f ptypes ) . f unread nbs ( vec_clone [String] . f slots ) } }
}

// `%r = getelementptr H, H* %s, i32 0, i32 0`, the address of the one field of a handle in its slot,
// as that of the slot itself, which holds the pointer now; any other line as it is.
@ __bx_as_pointer String l String pty → String {
    : i at ( nurl_str_find ( string_data l ) ` = getelementptr ` )
    ? < at 0 { ^ ( string_clone l ) } {}
    : ( Slice u ) t ( slice_of_str ( string_data l ) )
    : ( Vec String ) ps ( ll_split_top t + at 17 ( slice_len [u] t ) )
    ? | != 4 ( vec_len [String] ps ) ! ( string_eq ( string_trim ( vec_at [String] ps 0 ) ) pty ) { ^ ( string_clone l ) } {}
    : String out ( ll_cut t 0 at )
    ( string_push_str out ` = getelementptr i8*, i8** ` )
    ( string_push_str out ( string_data ( ll_last_word ( string_data ( vec_at [String] ps 1 ) ) ) ) )
    ( string_push_str out `, i32 0` )
    ^ out
}
