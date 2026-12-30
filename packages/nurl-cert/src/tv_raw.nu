// tv_raw.nu — releases of memory that nothing in a function follows, for the drop validator (tv.nu)
//
// `call void @nurl_free(i8* %p)`, where %p is made of a number (`inttoptr`) or read out of memory
// that is no slot of the function: whose it was is not written there. The library's own buffers are
// released so, by functions marked `unsafe`, whose author answers for it. In checked code nurlc
// writes none, so one there is refused; in `unsafe` code each is counted, and the verdict names the
// functions: they are right as far as those releases are (AGORA-2139).
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/hashmap.nu`
$ `llvm_ir.nu`
$ `tv_core.nu`

: s TR_RELEASES `nurl_free nurl_free_nonnull nurl_block_free nurl_closure_drop nurl_closure_drop_nonnull nurl_vec_drop nurl_vec_drop_dtor nurl_slice_drop_dtor nurl_rc_release nurl_arc_release nurl_arc_weak_release`

// Is `f` code the core IR says is `unsafe`?
@ tr_unsafe TvCtx ctx s f → b { ^ ( __tr_named . ctx unsafe_fn f ) }

// Is `f` a function of the core IR at all? (A destructor or a helper nurlc writes is none: tv_glue.nu
// and tv_help.nu ask what each may release.)
@ tr_known TvCtx ctx s f → b { ^ ( __tr_named . ctx of_core f ) }

// Does `m` have `f`, or what `f` is a copy of for a processor (`__nurl_fn.g.ctl`: `g`)?
@ __tr_named ( HashMap String i ) m s f → b {
    ? ( ll_map_has m f ) { ^ T } {}
    : i n ( nurl_str_len f )
    ? | < n 11 == 0 ( nurl_str_starts f `__nurl_fn.` ) { ^ F } {}
    : i at ( nurl_str_find ( nurl_str_slice f 10 - n 10 ) `.` )
    ^ && > at 0 ( ll_map_has m ( nurl_str_slice f 0 + at 10 ) )
}

// How many releases of memory nothing here follows does `f` have?
@ tr_loose LlFn f → i {
    : ~ i n 0
    : ~ b read F
    : ( HashMap String i ) at ( map_new [String i] )
    : ~ ( Vec String ) defs ( vec_new [String] )
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : String l ( vec_at [String] ls j )
            ? ( string_starts_with l `  call void @nurl_` ) {
                : LlCall c ( ll_parse_call ( string_data l ) )
                ? && && . c is_call > ( vec_len [String] . c raw_args ) 0 ( _tv_is_word TR_RELEASES ( string_data ( string_substr . c callee 1 - ( string_len . c callee ) 1 ) ) ) {
                    ? ! read { ( __tr_defs f at defs ) = read T } {}
                    ? ( __tr_is_loose f at defs ( ll_last_word ( string_data ( string_trim ( vec_at [String] . c raw_args 0 ) ) ) ) 0 ) { = n + n 1 } {}
                } {}
            } {}
            = j + j 1
        }
        = b + b 1
    }
    ^ n
}

@ __tr_defs LlFn f ( HashMap String i ) at inout ( Vec String ) defs → v {
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : ( Slice u ) t ( slice_of_str ( string_data ( vec_at [String] ls j ) ) )
            : ~ i e 0
            ?? ( ll_lhs_reg t e ) {
                T r → {
                    ( ll_map_set at ( string_data r ) ( vec_len [String] defs ) )
                    ( vec_push [String] defs ( ll_cut t e - ( slice_len [u] t ) e ) )
                }
                F → {}
            }
            = j + j 1
        }
        = b + b 1
    }
}

// Is the address `r` made of a number, or read out of memory that is no slot of the function,
// however it is cast, chosen from others or taken out of a value? Not one read out of a place that
// the function gives another value: the old one is the function's then, to release.
@ __tr_is_loose LlFn f ( HashMap String i ) at ( Vec String ) defs String r i depth → b {
    : i di ( ll_map_get at ( string_data r ) )
    ? | < di 0 > depth 24 { ^ F } {}
    : String d ( vec_at [String] defs di )
    ? ( string_starts_with d `inttoptr ` ) { ^ T } {}
    : ( Vec String ) rs ( vec_new [String] )
    ( ll_find_regs ( string_data d ) rs )
    ? ( string_starts_with d `load ` ) {
        // (the address is the last register the line names)
        : i n ( vec_len [String] rs )
        ? == n 0 { ^ T } {}
        : String a ( vec_at [String] rs - n 1 )
        : i pi ( ll_map_get at ( string_data a ) )
        ^ && || < pi 0 ! ( string_starts_with ( vec_at [String] defs pi ) `alloca ` ) ! ( __tr_replaced f a )
    } {}
    : b sel ( string_starts_with d `select ` )
    ? ! | | | sel ( string_starts_with d `bitcast ` ) ( string_starts_with d `getelementptr ` ) | ( string_starts_with d `phi ` ) ( string_starts_with d `extractvalue ` ) { ^ F } {}
    // (a `select`'s first register is what it asks, and a type's name is no register of the function)
    // (what a `select` asks is no part of its answer)
    : ~ i k ? ( string_starts_with d `select i1 %` ) 1 0
    ~ < k ( vec_len [String] rs ) {
        ? ( __tr_is_loose f at defs ( vec_at [String] rs k ) + depth 1 ) { ^ T } {}
        = k + k 1
    }
    ^ F
}

// Is a value stored at the address `a`?
@ __tr_replaced LlFn f String a → b {
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : LlStore st ( ll_parse_store ( string_data ( vec_at [String] ls j ) ) )
            ? && == . st status 1 ( string_eq . st ptr a ) { ^ T } {}
            = j + j 1
        }
        = b + b 1
    }
    ^ F
}
