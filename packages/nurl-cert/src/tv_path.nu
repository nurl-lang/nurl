// tv_path.nu — a call's result that a function lets go, on each way to its end, for the drop validator
//
// A result that no slot takes is released by its register, where its last use is:
//
//     %r = call T @f(…)
//     …
//     call void @__dropifv_T(i1 true, T %r)
//
// The walk of owners takes such a value up where it is released or handed on, so on a way that does
// neither it met no value, and missed none (AGORA-2217). Here each way from the call is followed: before
// a `ret`, and before a run comes to the call again, the value is released or goes somewhere. It goes
// with any line that names it but one that only looks: a call whose parameter there takes nothing over,
// by its summary, and the store of a copy for the panic journal. So a value that may have gone is not
// asked for further, and only one that nobody can have is called lost.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/hashmap.nu`
$ `util.nu`
$ `llvm_ir.nu`
$ `tv_core.nu`
$ `tv_copy.nu`

// A register whose value `f` loses on some way; empty for none. Asked of each that is let go by its name
// on another, and of each result of a call that is its caller's on every one (`mine`, of the call).
@ tl_lost TvCtx ctx LlFn f ( @ b s ) mine → String {
    // (each register that is released so)
    : ( HashMap String i ) let_go ( map_new [String i] )
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : String l ( vec_at [String] ls j )
            ? ( string_starts_with l `  call void @__dropifv_` ) {
                : LlCall c ( ll_parse_call ( string_data l ) )
                ? && == 2 ( vec_len [String] . c raw_args ) ( nc_is ( string_trim ( vec_at [String] . c raw_args 0 ) ) `i1 true` ) {
                    ( ll_map_set let_go ( string_data ( ll_last_word ( string_data ( vec_at [String] . c raw_args 1 ) ) ) ) 1 )
                } {}
            } {}
            = j + j 1
        }
        = b + b 1
    }
    : ~ b read F
    : ~ ( HashMap String i ) copies ( map_new [String i] )
    : ~ ( Vec ( Vec i ) ) succs ( vec_new [( Vec i )] )
    = b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : s l ( string_data ( vec_at [String] ls j ) )
            : i at ( nurl_str_find l ` = call %` )
            : String r ? < at 0 ( string_new ) ( ll_first_word l )
            ? && >= at 0 | ( ll_map_has let_go ( string_data r ) ) ( mine ( string_data ( string_substr ( vec_at [String] ls j ) + at 3 ( string_len ( vec_at [String] ls j ) ) ) ) ) {
                ? ! read { = read T = copies ( tj_copies f ) = succs ( __tl_succs f ) } {}
                ? ( __tl_loses ctx f succs copies r b j ) { ^ r } {}
            } {}
            = j + j 1
        }
        = b + b 1
    }
    ^ ( string_new )
}

@ __tl_succs LlFn f → ( Vec ( Vec i ) ) {
    : ( HashMap String i ) ix ( map_new [String i] )
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) { ( ll_map_set ix ( string_data . ( vec_at [LlBlock] . f blocks b ) label ) b ) = b + b 1 }
    : ( Vec ( Vec i ) ) out ( vec_new [( Vec i )] )
    = b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ( Vec i ) to ( vec_new [i] )
        : i n ( vec_len [String] ls )
        ? > n 0 {
            : s l ( string_data ( vec_at [String] ls - n 1 ) )
            ?? ( ll_br l ) {
                T x → { ( vec_push [i] to ( ll_map_get ix ( string_data x ) ) ) }
                F → {
                    : LlBrCond bc ( ll_br_cond l )
                    ? . bc ok {
                        ( vec_push [i] to ( ll_map_get ix ( string_data . bc t_lab ) ) )
                        ( vec_push [i] to ( ll_map_get ix ( string_data . bc e_lab ) ) )
                    } {}
                }
            }
        } {}
        ( vec_push [( Vec i )] out to )
        = b + b 1
    }
    ^ out
}

// Is there a way from line `j0` of block `b0`, which makes `r`, to a `ret` or to that line again on which
// `r` is neither released nor goes anywhere?
@ __tl_loses TvCtx ctx LlFn f ( Vec ( Vec i ) ) succs ( HashMap String i ) copies String r i b0 i j0 → b {
    : ( Vec b ) seen ( vec_zeroed [b] ( vec_len [LlBlock] . f blocks ) )
    : ( Vec i ) work ( vec_new [i] )
    ( vec_push [i] work b0 )
    : ~ b first T
    ~ > ( vec_len [i] work ) 0 {
        : i b ?? ( vec_pop [i] work ) { T y → y F → 0 }
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j ? first + j0 1 0
        = first F
        : ~ b held T
        ~ && held < j ( vec_len [String] ls ) {
            : String l ( vec_at [String] ls j )
            ? && == b b0 == j j0 { ^ T } {}
            ? ( string_starts_with l `  ret ` ) { ^ ! ( ll_has_reg_tok ( string_data l ) ( string_data r ) ) } {}
            ? ( ll_has_reg_tok ( string_data l ) ( string_data r ) ) { = held ( __tl_looks ctx copies l r ) } {}
            = j + j 1
        }
        ? held {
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

// Does line `l`, which names `r`, leave its value where it is?
@ __tl_looks TvCtx ctx ( HashMap String i ) copies String l String r → b {
    : LlStore st ( ll_parse_store ( string_data l ) )
    ? == . st status 1 { ^ && ( string_eq . st val r ) ( ll_map_has copies ( string_data . st ptr ) ) } {}
    : LlCall c ( ll_parse_call ( string_data l ) )
    ? ! && && . c is_call . c has_callee ( string_starts_with . c callee `@__nurl_fn.` ) { ^ F } {}
    : String nm ( string_substr . c callee 1 - ( string_len . c callee ) 1 )
    ? ! ( ll_map_has . ctx known_fn ( string_data nm ) ) { ^ F } {}
    // (a value handed back that may be the argument has it from there)
    ? && | ( string_contains l ` call %` ) ( string_contains l ` call {` ) | ( ll_map_has . ctx lend_of ( string_data nm ) ) ( ll_map_has . ctx ret_dyn ( string_data nm ) ) { ^ F } {}
    : i si ( ll_map_get . ctx sink_of ( string_data nm ) )
    ? < si 0 { ^ T } {}
    : ( Vec i ) ix ( vec_at [( Vec i )] . ctx sink_idxs si )
    : ~ i k 0
    ~ < k ( vec_len [i] ix ) {
        : i at ( vec_at [i] ix k )
        ? | < at 0 >= at ( vec_len [String] . c raw_args ) { ^ F } {}
        ? ( ll_has_reg_tok ( string_data ( vec_at [String] . c raw_args at ) ) ( string_data r ) ) { ^ F } {}
        = k + k 1
    }
    ^ T
}
