// tv_copy.nu — which slots hold a copy for the panic journal alone, for the drop validator (tv.nu)
//
// nurlc puts a value that a register holds in a slot of the panic journal's while something runs that
// may stop:
//
//     store T %v, T* %j
//     call void @nurl_journal_push_drop2(ptr %j, ptr %k, ptr @<the type's helper>)
//     …
//     call void @nurl_journal_forget_slot(ptr %j)
//
// and goes on with %v: what is in %j is nobody's, and the walk does not ask that it is released. A
// variable's slot is registered in the same way, and is an owner's. The two are told apart by who has
// the value: a copy's slot is never read and its address goes nowhere, and each value put in it is
// named by another line, too. Any other slot owns what is put in it, whether a release of it is in
// sight or not (AGORA-2211: with its only release taken away, one was read as a copy).
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/hashmap.nu`
$ `util.nu`
$ `llvm_ir.nu`

// The slots of `f` in the journal that hold copies alone. (One that a `@__dropif_` names is none, and is
// not asked for.)
@ tj_copies LlFn f → ( HashMap String i ) {
    // (each slot that is registered: 1, or 0 for one that is no copy's)
    : ~ ( HashMap String i ) is ( map_new [String i] )
    : ( Vec String ) had ( vec_new [String] )
    : ( HashMap String i ) let_go ( map_new [String i] )
    ( __tj_slots f had let_go )
    : ~ i h 0
    ~ < h ( vec_len [String] had ) {
        : s sl ( string_data ( vec_at [String] had h ) )
        ? ! ( ll_map_has let_go sl ) { ( ll_map_set is sl 1 ) } {}
        = h + h 1
    }
    ? == 0 ( map_len [String i] is ) { ^ is } {}
    // (what is put in each, and how many lines name it)
    : ~ ( Vec String ) of ( vec_new [String] )
    : ~ ( Vec String ) val ( vec_new [String] )
    : ~ ( HashMap String i ) named ( map_new [String i] )
    : ~ i pass 0
    ~ < pass 2 {
        // (most lines name none: told by a mark, and not read)
        : ( Vec b ) marks ( ll_marks ? == pass 0 is named )
        : ~ i b 0
        ~ < b ( vec_len [LlBlock] . f blocks ) {
            : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
            : ~ i j 0
            ~ < j ( vec_len [String] ls ) {
                ? ( ll_names_marked ( string_data ( vec_at [String] ls j ) ) ? == pass 0 is named marks ) { ( __tj_line ( vec_at [String] ls j ) pass is of val named ) } {}
                = j + j 1
            }
            = b + b 1
        }
        = pass + pass 1
    }
    // (named by its own line, and by another that holds it on; a parameter has no line of its own)
    : ~ i k 0
    ~ < k ( vec_len [String] . f params ) {
        : s q ( string_data ( vec_at [String] . f params k ) )
        : i n ( ll_map_get named q )
        ? >= n 0 { ( ll_map_set named q + n 1 ) } {}
        = k + k 1
    }
    = k 0
    ~ < k ( vec_len [String] of ) {
        ? < ( ll_map_get named ( string_data ( vec_at [String] val k ) ) ) 2 { ( ll_map_set is ( string_data ( vec_at [String] of k ) ) 0 ) } {}
        = k + k 1
    }
    : ( HashMap String i ) out ( map_new [String i] )
    : ( Vec String ) ks ( map_keys [String i] is )
    = k 0
    ~ < k ( vec_len [String] ks ) {
        ? == 1 ( ll_map_get is ( string_data ( vec_at [String] ks k ) ) ) { ( ll_map_set out ( string_data ( vec_at [String] ks k ) ) 1 ) } {}
        = k + k 1
    }
    ^ out
}

// In `had` the slots that `f` registers, and in `let_go` those that a `@__dropif_` of its names.
@ __tj_slots LlFn f ( Vec String ) had ( HashMap String i ) let_go → v {
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : ( Slice u ) t ( slice_of_str ( string_data ( vec_at [String] ls j ) ) )
            ? && > ( slice_len [u] t ) 41 ( ll_at t 0 `  call void @` ) {
                ? ( ll_at t 13 `nurl_journal_push_drop2(ptr %` ) {
                    : ~ i z 42
                    ~ && < z ( slice_len [u] t ) != 44 ( slice_byte t z ) { = z + z 1 }
                    ( vec_push [String] had ( ll_cut t 41 - z 41 ) )
                } {}
                ? ( ll_at t 13 `__dropif_` ) {
                    : LlCall c ( ll_parse_call ( string_data ( vec_at [String] ls j ) ) )
                    ? == 2 ( vec_len [String] . c raw_args ) { ( ll_map_set let_go ( string_data ( ll_last_word ( string_data ( vec_at [String] . c raw_args 1 ) ) ) ) 1 ) } {}
                } {}
            } {}
            = j + j 1
        }
        = b + b 1
    }
}

// The slot of `f`'s result, which each `^` stores in and registers under a flag of its own (nurlc has one
// where a `defer` or a destructor runs behind it), and that no `@__dropif_` names; empty for none.
@ tj_result_slot LlFn f → String {
    : ( HashMap String i ) copies ( tj_copies f )
    : ( HashMap String i ) let_go ( map_new [String i] )
    : ( Vec String ) had ( vec_new [String] )
    ( __tj_slots f had let_go )
    : ~ i k 0
    ~ < k ( vec_len [String] had ) {
        : String sl ( vec_at [String] had k )
        : ~ i times 0
        : ~ i q 0
        ~ < q ( vec_len [String] had ) { ? ( string_eq sl ( vec_at [String] had q ) ) { = times + times 1 } {} = q + q 1 }
        ? && > times 1 ! | ( ll_map_has copies ( string_data sl ) ) ( ll_map_has let_go ( string_data sl ) ) { ^ ( string_clone sl ) } {}
        = k + k 1
    }
    ^ ( string_new )
}

// Line `l`: first what it does with a slot of `is`, then which values put in one it names.
@ __tj_line String l i pass inout ( HashMap String i ) is inout ( Vec String ) of inout ( Vec String ) val inout ( HashMap String i ) named → v {
    : ( Vec String ) rs ( vec_new [String] )
    ( ll_find_regs ( string_data l ) rs )
    : ~ i k 0
    ? == pass 1 {
        // (put in another such slot, it is not held on; in a variable's, it is)
        : LlStore st ( ll_parse_store ( string_data l ) )
        ? && == . st status 1 == 1 ( ll_map_get is ( string_data . st ptr ) ) { ^ } {}
        ~ < k ( vec_len [String] rs ) {
            : i n ( ll_map_get named ( string_data ( vec_at [String] rs k ) ) )
            ? >= n 0 { ( ll_map_set named ( string_data ( vec_at [String] rs k ) ) + n 1 ) } {}
            = k + k 1
        }
        ^
    } {}
    ~ < k ( vec_len [String] rs ) {
        : s r ( string_data ( vec_at [String] rs k ) )
        ? ( ll_map_has is r ) {
            : LlStore st ( ll_parse_store ( string_data l ) )
            ? && == . st status 1 && ( nc_is . st ptr r ) ! ( nc_is . st val r ) {
                ? ( ll_is_reg ( string_data . st val ) ) {
                    ( vec_push [String] of ( string_from r ) )
                    ( vec_push [String] val ( string_clone . st val ) )
                    ( ll_map_set named ( string_data . st val ) 0 )
                } {}
            } {
                ? ! | == . ( ll_parse_alloca ( string_data l ) ) status 1 | ( string_starts_with l `  call void @nurl_journal_push_drop2(` ) ( string_starts_with l `  call void @nurl_journal_forget_slot(` ) { ( ll_map_set is r 0 ) } {}
            }
        } {}
        = k + k 1
    }
}
