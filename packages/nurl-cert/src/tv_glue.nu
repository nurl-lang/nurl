// tv_glue.nu — the destructors nurlc writes, for the drop validator (tv.nu)
//
// For a type that owns something nurlc writes functions of its own that release a
// value of it, each in one of a few fixed forms:
//
//   drop__T(T %v), drop_glue__T(T %v)   the parts of %v, each by its type's own
//   drop__T.butK(T %v)                  …every part but the K-th
//   F.fromK(i8* %p), F.unwK(i8* %p)     a stage of F: the parts from some one on, of
//                                       the value F spilled to %p
//   drop_ptr__T(i8* %p)                 the value at %p, a Vec's element
//   drop__E(E %v)                       an enum's: the payloads of the variant its tag
//                                       names, read further down
//
// Such a function is given a value and owns every part of it. What a part is and
// which of them own something is read off the core IR's `ty` lines (--sums), not off
// the function: a release left out is a leak, one written twice is a double release.
// The graph has one slot for each owning part, taken up where the body starts, or at
// the head of the arm the tag of an option or a result leads to; a call of the
// part's destructor hands it over. A stage is called with the slots its own body
// releases, and one journaled for the unwind stands for them.
//
// A function nurlc wrote that is none of these has no answer: a trait object's drop.
// tv.nu's walk would find nothing wrong with one that releases nothing. A
// destructor of the program's own is read by that walk, as any function is.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/hashmap.nu`
$ `util.nu`
$ `llvm_ir.nu`
$ `tv_core.nu`
$ `tv_help.nu`

// What a register holds: `u` the part it is of (from 0; TG_ALL the whole value,
// TG_TAG its tag, TG_LEN
// a slice's length), `ty` its type as the core IR writes it, `in` whether it is what a
// handle of that type holds (a Vec's control block, a closure's environment, a
// slice's memory).
: i TG_ALL -1
: i TG_TAG -2
: i TG_LEN -3
: i TG_MOST 4096

: TgVal {
    i u
    String ty
    b in
}

: TgSt {
    ( HashMap String i ) ix
    ( Vec TgVal ) vals
    // registers that hold the address of the value -> which place that is, from 1 (the
    // journal goes by the address, and a value may be spilled twice), and the type
    // sizes read off a null pointer: the size's register -> its type (index into tys)
    ( HashMap String i ) mem
    ( HashMap String i ) size
    ( Vec String ) tys
    // a slice's length -> the part that slice is (counted from TG_ALL: 0)
    ( HashMap String i ) len_of
}

@ _tg_is_closure s ty → b { ^ && && == ( nurl_str_get ty 0 ) 123 != 0 ( nurl_str_ends ty `)*,i8*}` ) > ( nurl_str_find ty `(i8*` ) 0 }

// Is `ty` ({T*,i64}) a slice that owns its memory? (asked of an owning type)
@ __tg_is_slice s ty → b { ^ && && == ( nurl_str_get ty 0 ) 123 != 0 ( nurl_str_ends ty `*,i64}` ) ! ( _tg_is_closure ty ) }

@ __tg_owns TvCtx ctx s ty → b { ^ | ( ll_map_has . ctx part_ix ty ) ( _tg_is_closure ty ) }

// Is `ty` a handle of one control block, a `Vec` or a `String`?
@ __tg_is_ctl TvCtx ctx s ty → b { ^ ( ll_map_has . ctx vec_elem ty ) }

// A type of the module as it is laid out, where it is the name of an option's or a
// result's (`%__opt.String`): the core IR has no name for those.
@ __tg_ll LlMod m String ty → String {
    ? ! ( string_starts_with ty `%__opt.` ) { ^ ty } {}
    : i k ( ll_map_get . m type_idx ( string_data ty ) )
    ? < k 0 { ^ ty } {}
    ^ ( string_clone ( vec_at [String] . m type_body k ) )
}

// The name a type has in the names of its destructors: a named one's own.
@ __tg_mangle s ty → String {
    : String t ( string_from ty )
    ? | ! ( string_starts_with t `%` ) ( string_ends_with t `*` ) { ^ ( string_new ) } {}
    ^ ( string_substr t 1 - ( string_len t ) 1 )
}

// Is `nm` what nurlc calls type `ty`, which has no name of its own in LLVM, in the names of
// its destructors and helpers (compiler/nurlc.nu, __drop_mangle): an option or a result by
// the name of its layout (`__opt.String`, or `w__opt.String`), a slice by its element's?
@ __tg_names LlMod m String nm s ty → b {
    ? ( string_starts_with nm `sl.` ) { ^ ( __tg_slice_name nm ty ) } {}
    ? ( _tg_is_closure ty ) { ^ ( string_starts_with nm `fn` ) } {}
    : String t ( string_from `%` )
    ( string_push_str t ( string_data ? ( string_starts_with nm `w__opt.` ) ( string_substr nm 1 - ( string_len nm ) 1 ) ( string_clone nm ) ) )
    ^ && ( string_starts_with t `%__opt.` ) ( nc_is ( __tg_ll m t ) ty )
}

// `sl.i64` for `{i64*,i64}`, `sl..H` for `{%H*,i64}`, `sl.sl.i64` for a slice of those.
@ __tg_slice_name String nm s ty → b {
    : i n ( nurl_str_len ty )
    ? ! && && ( string_starts_with nm `sl.` ) > n 7 && == ( nurl_str_get ty 0 ) 123 != 0 ( nurl_str_ends ty `*,i64}` ) { ^ F } {}
    : String rest ( string_substr nm 3 - ( string_len nm ) 3 )
    : s el ( nurl_str_slice ty 1 - n 7 )
    ? ( __tg_slice_name rest el ) { ^ T } {}
    // (a byte no name holds is `$` and a letter; an unsigned number is its width's)
    : String w ( string_new )
    : ( Slice u ) t ( slice_of_str el )
    : ~ i k 0
    ~ < k ( slice_len [u] t ) {
        : i c ( slice_byte t k )
        : s x ? == c 42 `$P` ? == c 123 `$L` ? == c 125 `$R` ? == c 44 `$_` ? == c 40 `$O` ? == c 41 `$C` ? == c 37 `.` ``
        ? > ( nurl_str_len x ) 0 { ( string_push_str w x ) } { ( string_push_char w c ) }
        = k + k 1
    }
    ? ( string_eq rest w ) { ^ T } {}
    ^ && && ( string_starts_with rest `u` ) ( string_starts_with w `i` ) ( nc_is ( string_substr rest 1 - ( string_len rest ) 1 ) ( string_data ( string_substr w 1 - ( string_len w ) 1 ) ) )
}

// (AGORA-1946) The method that is the destructor of a type of the library
// (`Mutex_drop`, `Shared_drop__T`), read off the `drop__T` nurlc writes for it, whose
// body does nothing but call it: its name, `` for any other function.
@ _tg_drop_method LlFn f → String {
    ? | | | ! ( string_starts_with . f name `__nurl_fn.drop__` ) . f unread != ( vec_len [String] . f params ) 1 != ( vec_len [LlBlock] . f blocks ) 1 { ^ ( string_new ) } {}
    ? ! ( nc_is ( vec_at [String] . f params 0 ) `%v` ) { ^ ( string_new ) } {}
    : LlBlock bk ( vec_at [LlBlock] . f blocks 0 )
    ? | != ( vec_len [String] . bk lines ) 2 ! ( nc_is ( ll_first_word ( string_data ( vec_at [String] . bk lines 1 ) ) ) `ret` ) { ^ ( string_new ) } {}
    : LlCall pc ( ll_parse_call ( string_data ( vec_at [String] . bk lines 0 ) ) )
    ? | | | ! . pc is_call ! . pc has_args != 1 ( vec_len [String] . pc arg_regs ) ! ( string_starts_with . pc callee `@__nurl_fn.` ) { ^ ( string_new ) } {}
    ? | ! ( nc_is ( vec_at [String] . pc arg_regs 0 ) `%v` ) ( string_starts_with . pc callee `@__nurl_fn.drop_` ) { ^ ( string_new ) } {}
    ^ ( string_substr . pc callee 1 - ( string_len . pc callee ) 1 )
}

// Does the core IR say function `fn` (no `@`) takes its first argument for its own?
@ __tg_sinks TvCtx ctx s fn → b {
    : i si ( ll_map_get . ctx sink_of fn )
    ^ && >= si 0 ( tv_vec_has_i ( vec_at [( Vec i )] . ctx sink_idxs si ) 0 )
}

// Is `callee` (no `@`) the destructor of a value of type `ty`, whole: `drop__T`, or
// the method a library handle's is named by, `Mutex_drop`, `Shared_drop__T`? What its
// one parameter is typed as is checked by the caller. A part of one
// (`drop__T.but0`, `drop_glue__T`) is not.
@ _tg_is_dtor TvCtx ctx LlMod m s callee s ty → b {
    : String c ( string_from callee )
    ? ! ( string_starts_with c `__nurl_fn.` ) { ^ F } {}
    : String nm ( string_substr c 10 - ( string_len c ) 10 )
    : String mg ( __tg_mangle ty )
    ? == 0 ( string_len mg ) {
        // (an option, a result or a slice: named by its layout, and nothing but its
        // own destructor has a parameter of its type)
        ? | | | | ! ( string_starts_with nm `drop__` ) ( string_contains nm `.but` ) ( string_contains nm `.from` ) ( string_contains nm `.rest` ) ( string_contains nm `.unw` ) { ^ F } {}
        : i fi ( ll_map_get . ctx fn_ix callee )
        ? < fi 0 { ^ F } {}
        : LlFn g ( vec_at [LlFn] . m fns fi )
        ^ & == 1 ( vec_len [String] . g ptypes ) ( nc_is ( __tg_ll m ( string_clone ( vec_at [String] . g ptypes 0 ) ) ) ty )
    } {}
    // (where the module defines it, it is given a value of the type, or its address)
    : i ci ( ll_map_get . ctx fn_ix callee )
    ? >= ci 0 {
        : LlFn cf ( vec_at [LlFn] . m fns ci )
        ? != 1 ( vec_len [String] . cf ptypes ) { ^ F } {}
        : String pt ( vec_at [String] . cf ptypes 0 )
        // (a large value's copy by its address: of this type, where the line says of which)
        : ~ i pe 0
        : String at ? ( string_starts_with pt `ptr byval(` ) ?? ( ll_take_type ( slice_of_str ( string_data pt ) ) 10 pe ) { T t → t F → ( string_new ) } ( string_clone pt )
        ? ! | ( nc_is pt `ptr` ) ( string_eq ( __tg_ll m at ) ( __tg_ll m ( string_from ty ) ) ) { ^ F } {}
    } {}
    ? ( string_starts_with nm `drop__` ) { ^ ( nc_is mg ( string_data ( string_substr nm 6 - ( string_len nm ) 6 ) ) ) } {}
    // (…a method: one the core IR says takes its value, and the one that type's
    // `drop__T` calls, where the module has it)
    ? ! ( __tg_sinks ctx callee ) { ^ F } {}
    : String whole ( string_from `__nurl_fn.drop__` )
    ( string_push_str whole ( string_data mg ) )
    : i wi ( ll_map_get . ctx fn_ix ( string_data whole ) )
    ? && >= wi 0 ! ( nc_is ( _tg_drop_method ( vec_at [LlFn] . m fns wi ) ) callee ) { ^ F } {}
    : i at ( nurl_str_find ( string_data nm ) `_drop` )
    ? <= at 0 { ^ F } {}
    : String w ( string_substr nm 0 at )
    ( string_push_str w ( string_data ( string_substr nm + at 5 - - ( string_len nm ) at 5 ) ) )
    ^ ( string_eq w mg )
}

@ __tg_get TgSt st s r → ?TgVal {
    : i k ( ll_map_get . st ix r )
    ? < k 0 { ^ @ ?TgVal { F } } {}
    : TgVal v ( vec_at [TgVal] . st vals k )
    ^ @ ?TgVal { T @ TgVal { . v u ( string_clone . v ty ) . v in } }
}

@ __tg_set TgSt st s r i u s ty b in → v {
    ( ll_map_set . st ix r ( vec_len [TgVal] . st vals ) )
    ( vec_push [TgVal] . st vals @ TgVal { u ( string_from ty ) in } )
}

// The parts of type `ty`, in order; none for a type whose parts are not to be told.
@ __tg_parts TvCtx ctx s ty → ( Vec String ) {
    : i k ( ll_map_get . ctx part_ix ty )
    ^ ? < k 0 ( vec_new [String] ) ( vec_clone [String] ( vec_at [( Vec String )] . ctx parts k ) )
}

// …and is it one that is released part by part: a struct, an option or a result?
@ __tg_in_parts TvCtx ctx s ty → b {
    : i k ( ll_map_get . ctx part_ix ty )
    ? < k 0 { ^ F } {}
    ^ & & & > ( vec_len [String] ( vec_at [( Vec String )] . ctx parts k ) ) 0 ! ( __tg_is_ctl ctx ty ) ! ( _tg_is_closure ty ) ! ( __tg_is_slice ty )
}

// What a line does, beside giving registers a meaning.
: i TG_NONE 0
: i TG_ODD 1
: i TG_DROP 2
: i TG_STAGE 3
: i TG_JPUSH 4
: i TG_JFORGET 5
: i TG_RET 6
: i TG_BR 7
: i TG_CBR 8
: i TG_READ 9
// a slice's elements released (TG_READ), and its memory (TG_SFREE)
: i TG_SFREE 13

: TgLine {
    i kind
    // the part released (TG_DROP), or read
    i u
    // the stage's name; a branch's targets
    String a
    String b
}

@ __tg_line i kind i u → TgLine { ^ @ TgLine { kind u ( string_new ) ( string_new ) } }

// `label %x` -> `x`
@ __tg_label String w → String {
    : String t ( string_trim w )
    ? ! ( string_starts_with t `label %` ) { ^ ( string_new ) } {}
    ^ ( string_trim ( string_substr t 7 - ( string_len t ) 7 ) )
}

@ __tg_reg_of String arg → String {
    : String t ( string_trim arg )
    : i n ( string_len t )
    : ~ i k n
    ~ & > k 0 != 32 ( nurl_str_get ( string_data t ) - k 1 ) { = k - k 1 }
    ^ ( string_substr t k - n k )
}

// Is `nm` what nurlc calls type `ty` in a function's name (`drop__<nm>`)?
@ _tg_named LlMod m String nm s ty → b {
    : String mg ( __tg_mangle ty )
    ^ ? > ( string_len mg ) 0 ( string_eq mg nm ) ( __tg_names m nm ty )
}

// Is `p` the function a Vec of type `vt` releases its elements by: none where they own
// nothing, their type's `drop_ptr__` where they do?
@ __tg_elem_ok TvCtx ctx LlMod m s vt String p → b {
    : i k ( ll_map_get . ctx vec_elem vt )
    ? < k 0 { ^ F } {}
    : String el ( tg_norm ( string_data ( vec_at [String] . ctx vec_elems k ) ) )
    ? ! ( __tg_owns ctx ( string_data el ) ) { ^ ( nc_is p `null` ) } {}
    ? ! ( string_starts_with p `@__nurl_fn.drop_ptr__` ) { ^ F } {}
    // (its type's own, by its name…)
    ? ! ( _tg_named m ( string_substr p 21 - ( string_len p ) 21 ) ( string_data el ) ) { ^ F } {}
    // (…and it releases an element of that type: read off the function)
    : i fi ( ll_map_get . ctx fn_ix ( string_data ( string_substr p 1 - ( string_len p ) 1 ) ) )
    ? < fi 0 { ^ F } {}
    ^ ( nc_is ( tg_ptr_type m ( vec_at [LlFn] . m fns fi ) ) ( string_data el ) )
}

@ tg_layout LlMod m String ty → String { ^ ( __tg_ll m ty ) }

// The type a helper of a type (`__dropif_T`) loads its value as, or hands on by address;
// empty where it does neither.
@ tg_helper_type LlMod m LlFn f → String {
    : ~ i k 0
    ~ < k ( vec_len [LlBlock] . f blocks ) {
        : LlBlock bk ( vec_at [LlBlock] . f blocks k )
        : ~ i j 0
        ~ < j ( vec_len [String] . bk lines ) {
            : s l ( string_data ( vec_at [String] . bk lines j ) )
            // (a value put together field by field, for a type aligned past its loads)
            : i ld ? >= ( nurl_str_find l ` %v = insertvalue ` ) 0 ( nurl_str_find l `insertvalue ` ) -1
            : i bv ( nurl_str_find l `(ptr byval(` )
            : LlLoad v ( ll_parse_load l )
            ? & == . v status 1 | ( nc_is . v ptr `%p` ) ( nc_is . v ptr `%t` ) { ^ ( __tg_ll m ( string_clone . v ty ) ) } {}
            ? | > ld 0 > bv 0 {
                : ~ i e 0
                ^ ?? ( ll_take_type ( slice_of_str l ) ? > ld 0 + ld 12 + bv 11 e ) { T t → ( __tg_ll m t ) F → ( string_new ) }
            } {}
            = j + j 1
        }
        = k + k 1
    }
    ^ ( string_new )
}

// The type `drop_ptr__T` loads its value as.
@ tg_ptr_type LlMod m LlFn f → String {
    ? < ( vec_len [LlBlock] . f blocks ) 1 { ^ ( string_new ) } {}
    : LlBlock bk ( vec_at [LlBlock] . f blocks 0 )
    : ~ i k 0
    ~ < k ( vec_len [String] . bk lines ) {
        : s l ( string_data ( vec_at [String] . bk lines k ) )
        : i at ( nurl_str_find l ` = load ` )
        ? > at 0 {
            : ~ i e 0
            ^ ?? ( ll_take_type ( slice_of_str l ) + at 8 e ) { T t → ( __tg_ll m t ) F → ( string_new ) }
        } {}
        = k + k 1
    }
    ^ ( string_new )
}

@ __tg_read_call TvCtx ctx LlMod m TgSt st s l s root → TgLine {
    : TgLine odd ( __tg_line TG_ODD 0 )
    : LlCall pc ( ll_parse_call l )
    ? | | | ! . pc is_call ! . pc has_callee ! . pc has_args > ( string_len . pc res ) 0 { ^ odd } {}
    ? ! ( string_starts_with . pc callee `@` ) { ^ odd } {}
    : i na ( vec_len [String] . pc raw_args )
    ? == na 0 { ^ odd } {}
    : String cn ( string_substr . pc callee 1 - ( string_len . pc callee ) 1 )
    : String r0 ( __tg_reg_of ( vec_at [String] . pc raw_args 0 ) )
    : b at_val ( ll_map_has . st mem ( string_data r0 ) )
    ? ( nc_is cn `nurl_journal_push_drop2` ) {
        ? | | != na 3 ! at_val ! ( nc_is ( __tg_reg_of ( vec_at [String] . pc raw_args 1 ) ) `null` ) { ^ odd } {}
        : String g ( __tg_reg_of ( vec_at [String] . pc raw_args 2 ) )
        ? ! ( string_starts_with g `@` ) { ^ odd } {}
        ^ @ TgLine { TG_JPUSH ( ll_map_get . st mem ( string_data r0 ) ) ( string_substr g 1 - ( string_len g ) 1 ) ( string_new ) }
    } {}
    ? ( nc_is cn `nurl_journal_forget_slot` ) { ^ ? & == na 1 at_val ( __tg_line TG_JFORGET ( ll_map_get . st mem ( string_data r0 ) ) ) odd } {}
    // a stage, given the address of the value
    ? & == na 1 at_val { ^ @ TgLine { TG_STAGE 0 cn ( string_new ) } } {}
    ?? ( __tg_get st ( string_data r0 ) ) {
        T v → {
            : s ty ( string_data . v ty )
            ? . v in {
                ? ( __tg_is_ctl ctx ty ) {
                    ? | != na 3 ! | ( nc_is cn `nurl_vec_drop` ) ( nc_is cn `nurl_vec_drop_dtor` ) { ^ odd } {}
                    : String p ( __tg_reg_of ( vec_at [String] . pc raw_args 1 ) )
                    ? ! ( __tg_elem_ok ctx m ty p ) { ^ odd } {}
                    // (the size of an element: of its type where the elements are
                    // released one by one)
                    : String z ( __tg_reg_of ( vec_at [String] . pc raw_args 2 ) )
                    ? ( nc_is p `null` ) { ^ ? ( nc_is z `1` ) ( __tg_line TG_DROP . v u ) odd } {}
                    : i zk ( ll_map_get . st size ( string_data z ) )
                    ? < zk 0 { ^ odd } {}
                    : String el ( tg_norm ( string_data ( vec_at [String] . ctx vec_elems ( ll_map_get . ctx vec_elem ty ) ) ) )
                    ^ ? ( string_eq el ( vec_at [String] . st tys zk ) ) ( __tg_line TG_DROP . v u ) odd
                } {}
                ? ( _tg_is_closure ty ) { ^ ? & == na 1 ( nc_is cn `nurl_closure_drop` ) ( __tg_line TG_DROP . v u ) odd } {}
                ? ( __tg_is_slice ty ) {
                    // (elements that own something are released by their type's
                    // own, all of them)
                    : String el ( string_substr ( string_from ty ) 1 - ( string_len ( string_from ty ) ) 7 )
                    : String dn ( string_from ? ( _tg_is_closure ( string_data el ) ) `nurl_closure_slice_drop` `__slice_drop__` )
                    ? ! ( _tg_is_closure ( string_data el ) ) { ( string_push_str dn ( string_data ( __tg_mangle ( string_data el ) ) ) ) } {}
                    ? & & == na 2 ( string_eq cn dn ) ( __tg_owns ctx ( string_data el ) ) {
                        ^ ?? ( __tg_get st ( string_data ( __tg_reg_of ( vec_at [String] . pc raw_args 1 ) ) ) ) {
                            T w → {
                                // (the length of that very slice)
                                ? | != . w u TG_LEN != ( ll_map_get . st len_of ( string_data ( __tg_reg_of ( vec_at [String] . pc raw_args 1 ) ) ) ) - . v u TG_ALL { ^ odd } {}
                                ^ ( __tg_line TG_READ . v u )
                            }
                            F → odd
                        }
                    } {}
                    ^ ? & == na 1 ( nc_is cn `nurl_free` ) ( __tg_line TG_SFREE . v u ) odd
                } {}
                ^ odd
            } {}
            ^ ? & & == na 1 >= . v u TG_ALL ( _tg_is_dtor ctx m ( string_data cn ) ty ) ( __tg_line TG_DROP . v u ) odd
        }
        F → {}
    }
    ^ odd
}

// What line `l` does, of a function given a value of type `root`; the registers it
// defines are put in `st`.
@ __tg_read TvCtx ctx LlMod m TgSt st s l0 s root → TgLine {
    : String l_s ( string_trim ( string_from l0 ) )
    : s l ( string_data l_s )
    : TgLine odd ( __tg_line TG_ODD 0 )
    : TgLine none ( __tg_line TG_NONE 0 )
    : ( Slice u ) t ( slice_of_str l )
    : i n ( slice_len [u] t )
    ? | == n 0 == ( slice_byte t 0 ) 59 { ^ none } {}
    ? != 0 ( nurl_str_eq l `ret void` ) { ^ ( __tg_line TG_RET 0 ) } {}
    ? != 0 ( nurl_str_starts l `br ` ) {
        ?? ( ll_br l ) { T x → { ^ @ TgLine { TG_BR 0 x ( string_new ) } } F → {} }
        : LlBrCond bc ( ll_br_cond l )
        ? ! . bc ok { ^ odd } {}
        : ( Vec String ) ws ( ll_split_top t 6 n )
        : String c ( string_trim ( vec_at [String] ws 0 ) )
        ^ ?? ( __tg_get st ( string_data c ) ) {
            T v → ? == . v u TG_TAG @ TgLine { TG_CBR 0 ( string_clone . bc t_lab ) ( string_clone . bc e_lab ) } odd
            F → odd
        }
    } {}
    : ~ i e 0
    ? != 0 ( nurl_str_starts l `store ` ) {
        // the value, spilled
        : ( Vec String ) ws ( ll_split_top t 6 n )
        ? < ( vec_len [String] ws ) 2 { ^ odd } {}
        ^ ?? ( __tg_get st ( string_data ( __tg_reg_of ( vec_at [String] ws 0 ) ) ) ) {
            T v → {
                ? | != . v u TG_ALL . v in { ^ odd } {}
                : String to ( __tg_reg_of ( vec_at [String] ws 1 ) )
                ? ( ll_map_has . st mem ( string_data to ) ) { ^ odd } {}
                ( ll_map_set . st mem ( string_data to ) + 2 ( map_len [String i] . st mem ) )
                ^ none
            }
            F → odd
        }
    } {}
    : i eq ( nurl_str_find l ` = ` )
    ? < eq 0 { ^ ( __tg_read_call ctx m st l root ) } {}
    : String d ( string_from ( nurl_str_slice l 0 eq ) )
    : i a + eq 3
    ? ( ll_at t a `alloca ` ) { ^ none } {}
    ? ( ll_at t a `extractvalue ` ) {
        ^ ?? ( ll_take_type t + a 13 e ) {
            T ty0 → {
                : String ty ( __tg_ll m ty0 )
                : ( Vec String ) ws ( ll_split_top t e n )
                ? != 2 ( vec_len [String] ws ) { ^ odd } {}
                : i k ( nurl_str_to_int ( string_data ( string_trim ( vec_at [String] ws 1 ) ) ) )
                ^ ?? ( __tg_get st ( string_data ( string_trim ( vec_at [String] ws 0 ) ) ) ) {
                    T v → {
                        : s vt ( string_data . v ty )
                        ? | . v in ! ( nc_is ty vt ) { ^ odd } {}
                        ? ( __tg_is_ctl ctx vt ) { ( __tg_set st ( string_data d ) . v u vt T ) ^ ? == k 0 none odd } {}
                        ? ( _tg_is_closure vt ) { ( __tg_set st ( string_data d ) . v u vt T ) ^ ? == k 1 none odd } {}
                        ? ( __tg_is_slice vt ) {
                            ( __tg_set st ( string_data d ) ? == k 0 . v u TG_LEN vt T )
                            ? == k 1 { ( ll_map_set . st len_of ( string_data d ) - . v u TG_ALL ) } {}
                            ^ ? | == k 0 == k 1 none odd
                        } {}
                        ? | != . v u TG_ALL ! ( __tg_in_parts ctx vt ) { ^ odd } {}
                        : ( Vec String ) ps ( __tg_parts ctx vt )
                        ? | < k 0 >= k ( vec_len [String] ps ) { ^ odd } {}
                        ( __tg_set st ( string_data d ) ? & == k 0 ( string_starts_with . v ty `{i1,` ) TG_TAG k ( string_data ( vec_at [String] ps k ) ) F )
                        ^ none
                    }
                    F → odd
                }
            }
            F → odd
        }
    } {}
    ? ( ll_at t a `load ` ) {
        ^ ?? ( ll_take_type t + a 5 e ) {
            T ty0 → {
                : String ty ( __tg_ll m ty0 )
                : ( Vec String ) ws ( ll_split_top t e n )
                ? | < ( vec_len [String] ws ) 2 ! ( nc_is ty root ) { ^ odd } {}
                ? ! ( ll_map_has . st mem ( string_data ( __tg_reg_of ( vec_at [String] ws 1 ) ) ) ) { ^ odd } {}
                ( __tg_set st ( string_data d ) TG_ALL root F )
                ^ none
            }
            F → odd
        }
    } {}
    ? ( ll_at t a `bitcast ` ) {
        // the address of the value, or a slice's memory, by another type
        ^ ?? ( ll_take_type t + a 8 e ) {
            T ty → {
                : String r ( ll_first_word ( nurl_str_slice l e n ) )
                ? ( ll_map_has . st mem ( string_data r ) ) { ( ll_map_set . st mem ( string_data d ) ( ll_map_get . st mem ( string_data r ) ) ) ^ none } {}
                ^ ?? ( __tg_get st ( string_data r ) ) {
                    T v → {
                        ? ! . v in { ^ odd } {}
                        ( __tg_set st ( string_data d ) . v u ( string_data . v ty ) T )
                        ^ none
                    }
                    F → odd
                }
            }
            F → odd
        }
    } {}
    ? ( ll_at t a `getelementptr ` ) {
        ^ ?? ( ll_take_type t + a 14 e ) {
            T ty0 → {
                : String ty ( __tg_ll m ty0 )
                : ( Vec String ) ws ( ll_split_top t e n )
                ? | | != 3 ( vec_len [String] ws ) ! ( string_ends_with ( vec_at [String] ws 1 ) `* null` ) ! ( nc_is ( string_trim ( vec_at [String] ws 2 ) ) `i32 1` ) { ^ odd } {}
                ( ll_map_set . st size ( string_data d ) ( vec_len [String] . st tys ) )
                ( vec_push [String] . st tys ty )
                ^ none
            }
            F → odd
        }
    } {}
    ? ( ll_at t a `ptrtoint ` ) {
        ^ ?? ( ll_take_type t + a 9 e ) {
            T ty → {
                : i zk ( ll_map_get . st size ( string_data ( ll_first_word ( nurl_str_slice l e n ) ) ) )
                ? | < zk 0 ! ( string_ends_with ( string_from l ) ` to i64` ) { ^ odd } {}
                ( ll_map_set . st size ( string_data d ) zk )
                ^ none
            }
            F → odd
        }
    } {}
    ^ odd
}

@ __tg_state LlFn f s root b by_addr → TgSt {
    : TgSt st @ TgSt { ( map_new [String i] ) ( vec_new [TgVal] ) ( map_new [String i] ) ( map_new [String i] ) ( vec_new [String] ) ( map_new [String i] ) }
    ? by_addr { ( ll_map_set . st mem ( string_data ( vec_at [String] . f params 0 ) ) 1 ) } {
        ( __tg_set st ( string_data ( vec_at [String] . f params 0 ) ) TG_ALL root F )
    }
    ^ st
}

: TgMemo {
    ( HashMap String i ) ix
    ( Vec ( Vec i ) ) parts
    // the stages checked themselves: 1 where one is right, or is being checked (one that
    // stands for itself is its own graph's to refuse), 0 where it has no answer or a
    // wrong one
    ( HashMap String i ) right
}

// The parts that stage `name` of a value of type `root` releases, those of the stage
// it goes on to with them; none where its body is not one as nurlc writes it.
// (`memo`: the ones answered already, by name and type.)
@ __tg_stage TvCtx ctx LlMod m TgMemo memo s name s root i depth → ?( Vec i ) {
    // (of a value of this type: a stage is one of its own type's)
    : String key ( string_from name )
    ( string_push_char key 9 )
    ( string_push_str key root )
    : i mk ( ll_map_get . memo ix ( string_data key ) )
    ? >= mk 0 { ^ @ ?( Vec i ) { T ( vec_clone [i] ( vec_at [( Vec i )] . memo parts mk ) ) } } {}
    : i fi ( ll_map_get . ctx fn_ix name )
    ? | < fi 0 > depth 400 { ^ @ ?( Vec i ) { F } } {}
    : LlFn f ( vec_at [LlFn] . m fns fi )
    ? | | . f unread != 1 ( vec_len [LlBlock] . f blocks ) != 1 ( vec_len [String] . f params ) { ^ @ ?( Vec i ) { F } } {}
    ? ! ( nc_is ( vec_at [String] . f ptypes 0 ) `i8*` ) { ^ @ ?( Vec i ) { F } } {}
    : TgSt st ( __tg_state f root T )
    : ( Vec i ) out ( vec_new [i] )
    : ( Vec String ) ps ( __tg_parts ctx root )
    // the slices whose elements are released, and whose memory is not yet
    : ( Vec i ) walked ( vec_new [i] )
    : LlBlock bk ( vec_at [LlBlock] . f blocks 0 )
    : ~ i k 0
    ~ < k ( vec_len [String] . bk lines ) {
        : TgLine x ( __tg_read ctx m st ( string_data ( vec_at [String] . bk lines k ) ) root )
        ? == . x kind TG_ODD { ^ @ ?( Vec i ) { F } } {}
        ? | == . x kind TG_DROP == . x kind TG_SFREE {
            ? < . x u 0 { ^ @ ?( Vec i ) { F } } {}
            // (a slice is released where its elements are too, before its memory)
            ? & == . x kind TG_SFREE & < . x u ( vec_len [String] ps ) ( __tg_has_elems ctx ( string_data ( vec_at [String] ps . x u ) ) ) {
                ? ! ( tv_vec_has_i walked . x u ) { ^ @ ?( Vec i ) { F } } {}
                ( __tg_drop_i walked . x u )
            } {}
            ( vec_push [i] out . x u )
        } {}
        ? == . x kind TG_READ {
            ? | ( tv_vec_has_i walked . x u ) ( tv_vec_has_i out . x u ) { ^ @ ?( Vec i ) { F } } {}
            ( vec_push [i] walked . x u )
        } {}
        ? == . x kind TG_STAGE {
            ?? ( __tg_stage ctx m memo ( string_data . x a ) root + depth 1 ) {
                T more → {
                    : ~ i j 0
                    ~ < j ( vec_len [i] more ) { ( vec_push [i] out ( vec_at [i] more j ) ) = j + j 1 }
                }
                F → { ^ @ ?( Vec i ) { F } }
            }
        } {}
        // (a stage run twice by each before it doubles the list every time: no value
        // has so many parts)
        ? > ( vec_len [i] out ) TG_MOST { ^ @ ?( Vec i ) { F } } {}
        = k + k 1
    }
    ? > ( vec_len [i] walked ) 0 { ^ @ ?( Vec i ) { F } } {}
    ( ll_map_set . memo ix ( string_data key ) ( vec_len [( Vec i )] . memo parts ) )
    ( vec_push [( Vec i )] . memo parts ( vec_clone [i] out ) )
    ^ @ ?( Vec i ) { T out }
}

// Is a value of type `ty` a slice whose elements own something? They are a slot of
// their own, beside its memory's: released while the memory is there, and it after them.
@ __tg_has_elems TvCtx ctx s ty → b {
    ? ! ( __tg_is_slice ty ) { ^ F } {}
    : String t ( string_from ty )
    ^ ( __tg_owns ctx ( string_data ( string_substr t 1 - ( string_len t ) 7 ) ) )
}

// `v` without `x`.
@ __tg_drop_i ( Vec i ) v i x → v {
    : ( Vec i ) keep ( vec_new [i] )
    : ~ i k 0
    ~ < k ( vec_len [i] v ) { ? != x ( vec_at [i] v k ) { ( vec_push [i] keep ( vec_at [i] v k ) ) } {} = k + k 1 }
    ( vec_clear [i] v )
    = k 0
    ~ < k ( vec_len [i] keep ) { ( vec_push [i] v ( vec_at [i] keep k ) ) = k + k 1 }
}

// `kind` for a part: its slot `sl`, and its elements' `el` (-1: none).
@ __tg_both ( Vec TvOp ) ops i sl i el i kind → v {
    ? >= el 0 { ( vec_push [TvOp] ops @ TvOp { kind el ? == kind OP_JPUSH el 0 } ) } {}
    ( vec_push [TvOp] ops @ TvOp { kind sl ? == kind OP_JPUSH sl 0 } )
}

// Has the type named `mg` a destructor method of its own (`Mutex_drop`), which its
// drop must run?
@ __tg_has_method TvCtx ctx String mg → b {
    : i n ( string_len mg )
    : ~ i k 1
    ~ <= k n {
        ? | == k n ( ll_at ( slice_of_str ( string_data mg ) ) k `__` ) {
            : String c ( string_from `__nurl_fn.` )
            ( string_push_str c ( string_data ( string_substr mg 0 k ) ) )
            ( string_push_str c `_drop` )
            ( string_push_str c ( string_data ( string_substr mg k - n k ) ) )
            // (a function of the name the core IR says is lent its value is none)
            ? && ( ll_map_has . ctx fn_ix ( string_data c ) ) || ! ( ll_map_has . ctx sink_of ( string_data c ) ) ( __tg_sinks ctx ( string_data c ) ) { ^ T } {}
        } {}
        = k + k 1
    }
    ^ F
}

: TgRes {
    // 0: not answered here; 1: `r` is the answer; 2: a mismatch, `why`, with the
    // graph read up to it: block `cur` as far as `ops`, a return where `at_ret`; 3: a
    // destructor of an owning type nurlc wrote, in a form not read here
    i status
    TvFnRes r
    s why
    i cur
    ( Vec TvOp ) ops
    ( Vec ( Vec TvOp ) ) bops
    ( Vec ( Vec i ) ) bsuccs
    ( Vec b ) bret
    b at_ret
}

@ __tg_none s name → TgRes {
    ^ @ TgRes { 0 @ TvFnRes { ( string_from name ) 1 ( string_new ) F 0 ( vec_new [TvBlock] ) ( vec_new [TvAbs] ) ( vec_new [i] ) ( vec_new [( Vec i )] ) ( vec_new [String] ) } `` 0 ( vec_new [TvOp] ) ( vec_new [( Vec TvOp )] ) ( vec_new [( Vec i )] ) ( vec_new [b] ) F }
}

// ── A trait object's drop ────────────────────────────────────────────
//
// `drop__dyn.T(%dyn.T %v)`: where its vtable is not null the object's box is this
// function's; its value is released by the destructor the vtable names, if any, the box
// in the journal while that runs, and the box is freed. One form, read as it is
// written; `call void @nurl_journal_push(i8* %data)` may be left out.
: s TGD_BODY `%data = extractvalue T %v, 0;%vt = extractvalue T %v, 1;%vtnull = icmp eq i8* %vt, null;br i1 %vtnull, label %done, label %hasvt;hasvt:;%slotpp = bitcast i8* %vt to i8**;%dropfn = load i8*, i8** %slotpp;%dnull = icmp eq i8* %dropfn, null;br i1 %dnull, label %freebox, label %rundrop;rundrop:;%f = bitcast i8* %dropfn to void(i8*)*;P;call void %f(i8* %data);br label %freebox;freebox:;call void @nurl_free(i8* %data);br label %done;done:;ret void;`

@ __tgd_check LlFn f s root b journal TgRes none → TgRes {
    : String body ( string_new )
    : ~ b pushed F
    : ~ i bi 0
    ~ < bi ( vec_len [LlBlock] . f blocks ) {
        : LlBlock bk ( vec_at [LlBlock] . f blocks bi )
        ? > bi 0 { ( string_push_str body ( string_data . bk label ) ) ( string_push_str body `:;` ) } {}
        : ~ i k 0
        ~ < k ( vec_len [String] . bk lines ) {
            : String l ( string_trim ( vec_at [String] . bk lines k ) )
            ? & > ( string_len l ) 0 ! ( string_starts_with l `;` ) {
                // (once, and where it is written: right before the call)
                ? & ! pushed ( nc_is l `call void @nurl_journal_push(i8* %data)` ) {
                    = pushed T
                    ( string_push_str body `P;` )
                } {
                    ? & ! pushed ( nc_is l `call void %f(i8* %data)` ) { ( string_push_str body `P;` ) } {}
                    : s ls ( string_data l )
                    : i at ( nurl_str_find ls root )
                    ? < at 0 { ( string_push_str body ls ) } {
                        ( string_push_str body ( nurl_str_slice ls 0 at ) )
                        ( string_push_char body 84 )
                        ( string_push_str body ( nurl_str_slice ls + at ( nurl_str_len root ) ( nurl_str_len ls ) ) )
                    }
                    ( string_push_char body 59 )
                }
            } {}
            = k + k 1
        }
        = bi + bi 1
    }
    // (what the destructor may do is not known here: with no entry for the box a panic
    // in it, where one may be caught, would lose the box)
    ? | ! ( nc_is body TGD_BODY ) & journal ! pushed { ^ none } {}
    : ( Vec TvBlock ) cfg ( vec_new [TvBlock] )
    : ( Vec TvAbs ) invs ( vec_new [TvAbs] )
    : TvAbs a0 ( tv_abs_init 1 )
    : ~ TvAbs a1 ( tv_abs_init 1 )
    : ( Vec TvOp ) o1 ( vec_new [TvOp] )
    ( vec_push [TvOp] o1 @ TvOp { OP_NEW 0 0 } )
    ? ! ( tv_step_abs a1 @ TvOp { OP_NEW 0 0 } ) { ^ none } {}
    : ( Vec TvOp ) o2 ( vec_new [TvOp] )
    ? journal {
        ( vec_push [TvOp] o2 @ TvOp { OP_JPUSH 0 0 } )
        ( vec_push [TvOp] o2 @ TvOp { OP_PANICPT 0 0 } )
        ( vec_push [TvOp] o2 @ TvOp { OP_JFORGET 0 0 } )
    } {}
    : ( Vec TvOp ) o3 ( vec_new [TvOp] )
    ( vec_push [TvOp] o3 @ TvOp { OP_SINK 0 0 } )
    ( vec_push [TvOp] o3 @ TvOp { OP_OFF 0 0 } )
    : ~ TvAbs a4 ( tv_abs_clone a1 )
    ? ! & ( tv_step_abs a4 @ TvOp { OP_SINK 0 0 } ) ( tv_step_abs a4 @ TvOp { OP_OFF 0 0 } ) { ^ none } {}
    ( vec_push [TvBlock] cfg @ TvBlock { ( vec_new [TvOp] ) ( __tgd_two 4 1 ) F } )
    ( vec_push [TvBlock] cfg @ TvBlock { o1 ( __tgd_two 3 2 ) F } )
    ( vec_push [TvBlock] cfg @ TvBlock { o2 ( __tgd_two 3 -1 ) F } )
    ( vec_push [TvBlock] cfg @ TvBlock { o3 ( __tgd_two 4 -1 ) F } )
    ( vec_push [TvBlock] cfg @ TvBlock { ( vec_new [TvOp] ) ( vec_new [i] ) T } )
    ( vec_push [TvAbs] invs a0 )
    ( vec_push [TvAbs] invs ( tv_abs_init 1 ) )
    ( vec_push [TvAbs] invs ( tv_abs_clone a1 ) )
    ( vec_push [TvAbs] invs ( tv_abs_clone a1 ) )
    ( vec_push [TvAbs] invs a4 )
    ? ! ( tv_check_cfg 1 cfg invs ) { ^ none } {}
    : ( Vec String ) keys ( vec_new [String] )
    ( vec_push [String] keys ( string_from `r%data` ) )
    ^ @ TgRes { 1 @ TvFnRes { ( string_clone . f name ) 0 ( string_new ) journal 1 cfg invs ( vec_new [i] ) ( vec_new [( Vec i )] ) keys } `` 0 ( vec_new [TvOp] ) ( vec_new [( Vec TvOp )] ) ( vec_new [( Vec i )] ) ( vec_new [b] ) F }
}

@ __tgd_two i a i b → ( Vec i ) {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v a )
    ? >= b 0 { ( vec_push [i] v b ) } {}
    ^ v
}

// ── An enum's drop ───────────────────────────────────────────────────
//
//     %dtag = extractvalue E %v, 0
//     %c = icmp eq i64 %dtag, K          the variant's number, tested once
//     br i1 %c, label %LdK, label %LnK
//   LdK:
//     %w = extractvalue E %v, P + 1      a payload, a word
//     %q = inttoptr i64 %w to i8*
//
// and then the payload is released by one of
//
//     a handle's memory (`nurl_vec_drop(i8* %q, …)`);
//     %h = insertvalue H zeroinitializer, i8* %q, …  and H's destructor, under a test
//     that %w is not 0;
//     %b = bitcast i8* %q to T*, %x = load T, T* %b, T's destructor on %x, and
//     `nurl_free(i8* %q)`: a payload of more than one word, in a box of its own, under
//     the same test.
//
// A payload that owns something is a slot, taken up at the head of its variant's
// blocks, or past its test; its box is another.

// Has a payload of type `ty` a box of its own? One that is a word has not: a number, a
// pointer, a struct of one pointer (a handle), an enum with no payload.
@ _tge_boxed TvCtx ctx LlMod m s ty i depth → b {
    : i ni ( ll_map_get . m type_idx ty )
    : String b ? >= ni 0 ( string_clone ( vec_at [String] . m type_body ni ) ) ( string_from ty )
    ? ! ( string_starts_with b `{` ) {
        // (a vector, wider than a word)
        ? ( string_starts_with b `<` ) { ^ T } {}
        // (a number that is a struct's one field)
        ^ & > depth 0 ! | ( string_ends_with b `*` ) ( nc_is b `ptr` )
    } {}
    ? | > depth 8 ! ( string_ends_with b `}` ) { ^ T } {}
    : ( Vec String ) fs ( ll_split_top ( slice_of_str ( string_data b ) ) 1 - ( string_len b ) 1 )
    ? != 1 ( vec_len [String] fs ) { ^ T } {}
    ? ( ll_map_has . ctx enum_ty ty ) { ^ F } {}
    // (one with a `% Drop` of the program's own is: the destructor runs for a null pointer
    // too. The core IR has a summary of what the program wrote, and none of a destructor
    // nurlc did)
    : String ud ( string_from `__nurl_fn.drop__` )
    ( string_push_str ud ( string_data ( __tg_mangle ty ) ) )
    ? ( ll_map_has . ctx sink_of ( string_data ud ) ) { ^ T } {}
    ^ ( _tge_boxed ctx m ( string_data ( vec_at [String] fs 0 ) ) + depth 1 )
}

// What a register of an enum's drop holds of payload `p` (an index into the type's
// payloads), beside its value (TgVal): the word it is, the pointer that word is, its
// box's address by the payload's type, a test that it is not 0.
: i TGE_WORD 1
: i TGE_PTR 2
: i TGE_BOX 3
: i TGE_TEST 4
: i TGE_TAGIS 5

: TgEn {
    // the registers above: kind * 65536 + payload (TGE_TAGIS: the variant)
    ( HashMap String i ) w
    ( Vec TvPay ) pays
    // each payload's slot, its elements' (a slice's, __tg_has_elems), and its box's;
    // -1 for one that owns nothing, or has none
    ( Vec i ) vs
    ( Vec i ) es
    ( Vec i ) bs
    i n_slots
}

@ __tge_state TvCtx ctx LlMod m s root → TgEn {
    : i k ( ll_map_get . ctx part_ix root )
    : ( Vec TvPay ) pays ? < k 0 ( vec_new [TvPay] ) ( vec_clone [TvPay] ( vec_at [( Vec TvPay )] . ctx pays k ) )
    : ( Vec i ) vs ( vec_new [i] )
    : ( Vec i ) es ( vec_new [i] )
    : ( Vec i ) bs ( vec_new [i] )
    : ~ i n 0
    : ~ i j 0
    ~ < j ( vec_len [TvPay] pays ) {
        : s ty ( string_data . ( vec_at [TvPay] pays j ) ty )
        : b own ( __tg_owns ctx ty )
        ( vec_push [i] vs ? own n -1 )
        ? own { = n + n 1 } {}
        : b el & own ( __tg_has_elems ctx ty )
        ( vec_push [i] es ? el n -1 )
        ? el { = n + n 1 } {}
        : b box ( _tge_boxed ctx m ty 0 )
        ( vec_push [i] bs ? box n -1 )
        ? box { = n + n 1 } {}
        = j + j 1
    }
    ^ @ TgEn { ( map_new [String i] ) pays vs es bs n }
}

@ __tge_kind TgEn e s r i kind → i {
    : i x ( ll_map_get . e w r )
    ^ ? | < x 0 != kind / x 65536 -1 % x 65536
}

@ __tge_put TgEn e s r i kind i p → v { ( ll_map_set . e w r + * kind 65536 p ) }

@ __tge_pay TgEn e i vk i pi → i {
    : ~ i j 0
    ~ < j ( vec_len [TvPay] . e pays ) {
        : TvPay p ( vec_at [TvPay] . e pays j )
        ? & == . p vk vk == . p pi pi { ^ j } {}
        = j + j 1
    }
    ^ -1
}

// What line `l` does in an enum's drop, in the blocks of variant `vk` (-1: in none).
// A payload released is TG_DROP with its index, its box TG_FREE; a value of a payload
// is a TgVal of part `index`, read by __tg_read as a struct's part is.
: i TG_FREE 10
: i TG_BOXPUSH 11
: i TG_BOXREAD 12

@ __tge_read TvCtx ctx LlMod m TgSt st TgEn e s l0 s root i vk → TgLine {
    : TgLine odd ( __tg_line TG_ODD 0 )
    : TgLine none ( __tg_line TG_NONE 0 )
    : String l_s ( string_trim ( string_from l0 ) )
    : s l ( string_data l_s )
    : ( Slice u ) t ( slice_of_str l )
    : i n ( slice_len [u] t )
    ? | == n 0 == ( slice_byte t 0 ) 59 { ^ none } {}
    ? != 0 ( nurl_str_starts l `br i1 ` ) {
        : LlBrCond bc ( ll_br_cond l )
        ? ! . bc ok { ^ odd } {}
        : ( Vec String ) ws ( ll_split_top t 6 n )
        : String c ( string_trim ( vec_at [String] ws 0 ) )
        : i x ( ll_map_get . e w ( string_data c ) )
        ? ! | == / x 65536 TGE_TEST == / x 65536 TGE_TAGIS { ^ odd } {}
        ^ @ TgLine { TG_CBR x ( string_clone . bc t_lab ) ( string_clone . bc e_lab ) }
    } {}
    : i eq ( nurl_str_find l ` = ` )
    ? < eq 0 {
        : LlCall pc ( ll_parse_call l )
        ? & & & . pc is_call . pc has_callee . pc has_args == 1 ( vec_len [String] . pc raw_args ) {
            : i p ( __tge_kind e ( string_data ( __tg_reg_of ( vec_at [String] . pc raw_args 0 ) ) ) TGE_PTR )
            ? >= p 0 {
                ? & ( nc_is . pc callee `@nurl_free` ) >= ( vec_at [i] . e bs p ) 0 { ^ ( __tg_line TG_FREE p ) } {}
                ? & ( nc_is . pc callee `@nurl_journal_push` ) >= ( vec_at [i] . e bs p ) 0 { ^ ( __tg_line TG_BOXPUSH p ) } {}
            } {}
        } {}
        ^ ( __tg_read ctx m st l root )
    } {}
    : String d ( string_from ( nurl_str_slice l 0 eq ) )
    : i a + eq 3
    : ( Vec String ) ops ( ll_split_top t a n )
    : i no ( vec_len [String] ops )
    ? ( ll_at t a `extractvalue ` ) {
        : ~ i z 0
        : b of_root ?? ( ll_take_type t + a 13 z ) { T ty → ( nc_is ty root ) F → F }
        ? & of_root == no 2 {
            : i k ( nurl_str_to_int ( string_data ( string_trim ( vec_at [String] ops 1 ) ) ) )
            : b whole ?? ( __tg_get st ( string_data ( __tg_reg_of ( vec_at [String] ops 0 ) ) ) ) { T v → == . v u TG_ALL F → F }
            ? ! whole { ^ odd } {}
            ? == k 0 { ( __tg_set st ( string_data d ) TG_TAG root F ) ^ none } {}
            : i p ( __tge_pay e vk - k 1 )
            ? < p 0 { ^ odd } {}
            ( __tge_put e ( string_data d ) TGE_WORD p )
            ^ none
        } {}
    } {}
    ? ( ll_at t a `icmp ` ) {
        ? != no 2 { ^ odd } {}
        : String w ( __tg_reg_of ( vec_at [String] ops 0 ) )
        : String c ( string_trim ( vec_at [String] ops 1 ) )
        ? ( ll_at t a `icmp ne i64 ` ) {
            : i p ( __tge_kind e ( string_data w ) TGE_WORD )
            ? | < p 0 ! ( nc_is c `0` ) { ^ odd } {}
            ( __tge_put e ( string_data d ) TGE_TEST p )
            ^ none
        } {}
        ? ! ( ll_at t a `icmp eq i64 ` ) { ^ odd } {}
        : b tag ?? ( __tg_get st ( string_data w ) ) { T v → == . v u TG_TAG F → F }
        : i k ( nurl_str_to_int ( string_data c ) )
        ? | | ! tag < k 0 > k 60000 { ^ odd } {}
        ( __tge_put e ( string_data d ) TGE_TAGIS k )
        ^ none
    } {}
    ? ( ll_at t a `inttoptr i64 ` ) {
        : ( Vec String ) rs ( vec_new [String] )
        ( ll_find_regs ( nurl_str_slice l a n ) rs )
        ? | == 0 ( vec_len [String] rs ) ! ( string_ends_with l_s ` to i8*` ) { ^ odd } {}
        : i p ( __tge_kind e ( string_data ( vec_at [String] rs 0 ) ) TGE_WORD )
        ? < p 0 { ^ odd } {}
        ( __tge_put e ( string_data d ) TGE_PTR p )
        // (a handle's memory, as an `extractvalue` of the handle would give it)
        : s ty ( string_data . ( vec_at [TvPay] . e pays p ) ty )
        ? ( __tg_is_ctl ctx ty ) { ( __tg_set st ( string_data d ) p ty T ) } {}
        ^ none
    } {}
    ? ( ll_at t a `insertvalue ` ) {
        : ~ i z 0
        ^ ?? ( ll_take_type t + a 12 z ) {
            T ty → {
                ? | < no 3 < ( nurl_str_find l ` zeroinitializer, ` ) 0 { ^ odd } {}
                : i p ( __tge_kind e ( string_data ( __tg_reg_of ( vec_at [String] ops 1 ) ) ) TGE_PTR )
                ? | < p 0 >= ( vec_at [i] . e bs p ) 0 { ^ odd } {}
                ? ! ( nc_is ty ( string_data . ( vec_at [TvPay] . e pays p ) ty ) ) { ^ odd } {}
                // (its one pointer, however deep: the first field of the first)
                : ~ i q 2
                ~ < q no { ? ! ( nc_is ( string_trim ( vec_at [String] ops q ) ) `0` ) { ^ odd } {} = q + q 1 }
                ( __tg_set st ( string_data d ) p ( string_data ty ) F )
                ^ none
            }
            F → odd
        }
    } {}
    ? ( ll_at t a `bitcast ` ) {
        : ( Vec String ) rs ( vec_new [String] )
        ( ll_find_regs ( nurl_str_slice l a n ) rs )
        ? == 0 ( vec_len [String] rs ) { ^ odd } {}
        : i p ( __tge_kind e ( string_data ( vec_at [String] rs 0 ) ) TGE_PTR )
        ? >= p 0 { ( __tge_put e ( string_data d ) TGE_BOX p ) ^ none } {}
    } {}
    ? ( ll_at t a `load ` ) {
        : ~ i z 0
        : String ty ?? ( ll_take_type t + a 5 z ) { T x → ( __tg_ll m x ) F → ( string_new ) }
        ? >= no 2 {
            : ( Vec String ) rs ( vec_new [String] )
            ( ll_find_regs ( string_data ( vec_at [String] ops 1 ) ) rs )
            : i nr ( vec_len [String] rs )
            // (the pointer: the last register named, past its type's)
            : i p ? == nr 0 -1 ( __tge_kind e ( string_data ( vec_at [String] rs - nr 1 ) ) TGE_BOX )
            ? >= p 0 {
                ? | < ( vec_at [i] . e bs p ) 0 ! ( nc_is ty ( string_data . ( vec_at [TvPay] . e pays p ) ty ) ) { ^ odd } {}
                ( __tg_set st ( string_data d ) p ( string_data ty ) F )
                ^ ( __tg_line TG_BOXREAD p )
            } {}
        } {}
    } {}
    ^ ( __tg_read ctx m st l root )
}

// The number after `.v` in a stage's name, `F.vK.fromN`: its variant; -1 for none.
@ __tge_variant s name → i {
    : i at ( nurl_str_find name `.from` )
    ? < at 0 { ^ -1 } {}
    : ~ i k at
    ~ & > k 0 ( ll_is_digit ( nurl_str_get name - k 1 ) ) { = k - k 1 }
    ? | == k at | < k 2 | != 118 ( nurl_str_get name - k 1 ) != 46 ( nurl_str_get name - k 2 ) { ^ -1 } {}
    ^ ( nurl_str_to_int ( nurl_str_slice name k at ) )
}

: TgeBody {
    b ok
    ( Vec ( Vec TgLine ) ) bl
    ( HashMap String i ) lab
    // the variant whose blocks each block is one of, -1 for none
    ( Vec i ) vk
    // the payloads released, those of the stages called with them, and the ones
    // tested for 0 (by number, and by the block a value that is none leads to)
    ( Vec i ) gone
    ( HashMap String i ) tested
    ( Vec i ) variants
}

// The key of TgeBody's `tested` for the block at `label`.
@ __tge_past String label → String {
    : String k ( string_from `@` )
    ( string_push_str k ( string_data label ) )
    ^ k
}

// The body of an enum's drop, or of a stage of one (`vk0` its variant).
@ __tge_body TvCtx ctx LlMod m TgMemo memo TgEn e LlFn f s root b by_addr i vk0 i depth → TgeBody {
    : ~ TgeBody r @ TgeBody { F ( vec_new [( Vec TgLine )] ) ( map_new [String i] ) ( vec_new [i] ) ( vec_new [i] ) ( map_new [String i] ) ( vec_new [i] ) }
    : TgSt st ( __tg_state f root by_addr )
    : ~ i vk vk0
    : ~ String into ( string_new )
    : ~ String past ( string_new )
    // (where the next test of the tag stands: the first in the entry block, each after
    // it where the one before goes for another variant, so that no value misses one)
    : ~ String next ( string_new )
    : ~ i bi 0
    ~ < bi ( vec_len [LlBlock] . f blocks ) {
        : LlBlock bk ( vec_at [LlBlock] . f blocks bi )
        ( ll_map_set . r lab ( string_data . bk label ) bi )
        // (past a test of the tag: the variant's blocks begin; where the test goes
        // otherwise, they are over)
        ? & > ( string_len past ) 0 ( string_eq . bk label past ) { = vk vk0 = past ( string_new ) } {}
        ( vec_push [i] . r vk vk )
        : ( Vec i ) walked ( vec_new [i] )
        : ( Vec TgLine ) xs ( vec_new [TgLine] )
        : ~ i k 0
        ~ < k ( vec_len [String] . bk lines ) {
            // (the value is spilled where every path has it: tg_check)
            ? & > bi 0 ( string_starts_with ( string_trim ( vec_at [String] . bk lines k ) ) `store ` ) { ^ r } {}
            : ~ TgLine x ( __tge_read ctx m st e ( string_data ( vec_at [String] . bk lines k ) ) root vk )
            : b rel | == . x kind TG_DROP == . x kind TG_SFREE
            // (a stage's caller is told what it releases: a slice with its elements,
            // in one block, as tg's stages)
            ? & by_addr >= . x u 0 {
                ? == . x kind TG_READ {
                    ? | ( tv_vec_has_i walked . x u ) ( tv_vec_has_i . r gone . x u ) { ^ r } {}
                    ( vec_push [i] walked . x u )
                } {}
                ? & == . x kind TG_SFREE >= ( vec_at [i] . e es . x u ) 0 {
                    ? ! ( tv_vec_has_i walked . x u ) { ^ r } {}
                    ( __tg_drop_i walked . x u )
                } {}
            } {}
            ? | == . x kind TG_ODD & | rel == . x kind TG_READ < . x u 0 { ^ r } {}
            // (a box is read where its test leads for a word that is no 0, and nowhere
            // else: one taken out of the enum leaves a 0)
            ? & == . x kind TG_BOXREAD != . x u ( ll_map_get . r tested ( string_data ( __tge_past . bk label ) ) ) { ^ r } {}
            // (one that owns nothing is released with its box)
            ? | rel & == . x kind TG_FREE < ( vec_at [i] . e vs . x u ) 0 { ( vec_push [i] . r gone . x u ) } {}
            ? | | | == . x kind TG_DROP == . x kind TG_READ == . x kind TG_STAGE == . x kind TG_JPUSH { = . x b ( string_clone ( vec_at [String] . bk lines k ) ) } {}
            ? == . x kind TG_STAGE {
                ?? ( __tge_stage ctx m memo e ( string_data . x a ) root + depth 1 ) {
                    T us → {
                        : ~ i j 0
                        ~ < j ( vec_len [i] us ) { ( vec_push [i] . r gone ( vec_at [i] us j ) ) = j + j 1 }
                    }
                    F → { ^ r }
                }
            } {}
            ? == . x kind TG_CBR {
                : i p % . x u 65536
                ? == / . x u 65536 TGE_TEST {
                    : String pk ( string_new )
                    ( string_push_int pk p )
                    ? ( ll_map_has . r tested ( string_data pk ) ) { ^ r } {}
                    ( ll_map_set . r tested ( string_data pk ) 1 )
                    // (one block for each)
                    : String to ( __tge_past . x a )
                    ? ( ll_map_has . r tested ( string_data to ) ) { ^ r } {}
                    ( ll_map_set . r tested ( string_data to ) p )
                } {
                    // (each variant once, and none inside another's blocks)
                    ? | != vk -1 ( tv_vec_has_i . r variants p ) { ^ r } {}
                    ? & > bi 0 ! ( string_eq . bk label next ) { ^ r } {}
                    = next ( string_clone . x b )
                    ( vec_push [i] . r variants p )
                    = vk p
                    = into ( string_clone . x a )
                    = past ( string_clone . x b )
                }
            } {}
            // (one that goes on with no test: the next stands where it leads)
            ? & & == . x kind TG_BR == vk -1 | == bi 0 ( string_eq . bk label next ) { = next ( string_clone . x a ) } {}
            ? > ( vec_len [i] . r gone ) TG_MOST { ^ r } {}
            ( vec_push [TgLine] xs x )
            = k + k 1
        }
        ? > ( vec_len [i] walked ) 0 { ^ r } {}
        ( vec_push [( Vec TgLine )] . r bl xs )
        ? & > ( string_len into ) 0 < + bi 1 ( vec_len [LlBlock] . f blocks ) {
            // (its blocks follow at once)
            ? ! ( string_eq . ( vec_at [LlBlock] . f blocks + bi 1 ) label into ) { ^ r } {}
            = into ( string_new )
        } {}
        = bi + bi 1
    }
    // (…to which no other block goes)
    = bi 0
    ~ < bi ( vec_len [( Vec TgLine )] . r bl ) {
        : ( Vec TgLine ) xs ( vec_at [( Vec TgLine )] . r bl bi )
        : i nx ( vec_len [TgLine] xs )
        ? > nx 0 {
            : TgLine x ( vec_at [TgLine] xs - nx 1 )
            : b test & == . x kind TG_CBR == / . x u 65536 TGE_TEST
            ? & | == . x kind TG_BR & == . x kind TG_CBR ! test ( ll_map_has . r tested ( string_data ( __tge_past . x a ) ) ) { ^ r } {}
            ? & == . x kind TG_CBR ( ll_map_has . r tested ( string_data ( __tge_past . x b ) ) ) { ^ r } {}
        } {}
        = bi + bi 1
    }
    = . r ok & == 0 ( string_len into ) == 0 ( string_len past )
    ^ r
}

// The payloads stage `name` releases, those of the stages it goes on to with them.
@ __tge_stage TvCtx ctx LlMod m TgMemo memo TgEn e s name s root i depth → ?( Vec i ) {
    // (of a value of this type: a stage is one of its own type's)
    : String key ( string_from name )
    ( string_push_char key 9 )
    ( string_push_str key root )
    : i mk ( ll_map_get . memo ix ( string_data key ) )
    ? >= mk 0 { ^ @ ?( Vec i ) { T ( vec_clone [i] ( vec_at [( Vec i )] . memo parts mk ) ) } } {}
    : i fi ( ll_map_get . ctx fn_ix name )
    : i vk ( __tge_variant name )
    ? | | < fi 0 < vk 0 > depth 400 { ^ @ ?( Vec i ) { F } } {}
    : LlFn f ( vec_at [LlFn] . m fns fi )
    ? | . f unread != 1 ( vec_len [String] . f params ) { ^ @ ?( Vec i ) { F } } {}
    ? ! ( nc_is ( vec_at [String] . f ptypes 0 ) `i8*` ) { ^ @ ?( Vec i ) { F } } {}
    // (its registers are its own)
    : TgEn se @ TgEn { ( map_new [String i] ) ( vec_clone [TvPay] . e pays ) ( vec_clone [i] . e vs ) ( vec_clone [i] . e es ) ( vec_clone [i] . e bs ) . e n_slots }
    : TgeBody r ( __tge_body ctx m memo se f root T vk depth )
    ? ! . r ok { ^ @ ?( Vec i ) { F } } {}
    ( ll_map_set . memo ix ( string_data key ) ( vec_len [( Vec i )] . memo parts ) )
    ( vec_push [( Vec i )] . memo parts ( vec_clone [i] . r gone ) )
    ^ @ ?( Vec i ) { T ( vec_clone [i] . r gone ) }
}

// Slots of payload `p` pushed with `kind`: its elements', its value's, then its box's.
@ __tge_ops ( Vec TvOp ) ops TgEn e i p i kind → v {
    : i v ( vec_at [i] . e vs p )
    : i x ( vec_at [i] . e bs p )
    ? >= v 0 { ( __tg_both ops v ( vec_at [i] . e es p ) kind ) } {}
    ? >= x 0 { ( vec_push [TvOp] ops @ TvOp { kind x ? == kind OP_JPUSH x 0 } ) } {}
}

// Does each way through a variant's blocks meet each test of a payload in them? (`succs`,
// `ret`: where each block goes, each to one after it.)
@ __tge_tests_met TgeBody r ( Vec ( Vec i ) ) succs ( Vec b ) ret → b {
    : i nb ( vec_len [( Vec TgLine )] . r bl )
    : ~ i x 0
    ~ < x nb {
        : ( Vec TgLine ) xs ( vec_at [( Vec TgLine )] . r bl x )
        : i n ( vec_len [TgLine] xs )
        ? & > n 0 == . ( vec_at [TgLine] xs - n 1 ) kind TG_CBR {
            ? == / . ( vec_at [TgLine] xs - n 1 ) u 65536 TGE_TEST {
                : i vk ( vec_at [i] . r vk x )
                // the variant's blocks some way comes to without the test
                : ( Vec i ) at ( vec_zeroed [i] nb )
                : ~ i bi 0
                ~ < bi nb {
                    ? & != bi x == ( vec_at [i] . r vk bi ) vk {
                        // (its first: the first block of a stage, and of a variant the
                        // one its tag's test goes to)
                        ? | == bi 0 != ( vec_at [i] . r vk - bi 1 ) vk { ( vec_set [i] at bi 1 ) } {}
                        ? == 1 ( vec_at [i] at bi ) {
                            ? ( vec_at [b] ret bi ) { ^ F } {}
                            : ( Vec i ) ss ( vec_at [( Vec i )] succs bi )
                            : ~ i k 0
                            ~ < k ( vec_len [i] ss ) {
                                : i to ( vec_at [i] ss k )
                                ? != to x {
                                    ? != ( vec_at [i] . r vk to ) vk { ^ F } {}
                                    ( vec_set [i] at to 1 )
                                } {}
                                = k + k 1
                            }
                        } {}
                    } {}
                    = bi + bi 1
                }
            } {}
        } {}
        = x + x 1
    }
    ^ T
}

@ __tge_check LlFn f LlMod m TvCtx ctx TgMemo memo b journal ( @ b String ) panics s root b by_addr TgRes none → TgRes {
    : s fname ( string_data . f name )
    : TgEn e ( __tge_state ctx m root )
    : i ns . e n_slots
    : i vk0 ? by_addr ( __tge_variant fname ) -1
    ? & by_addr < vk0 0 { ^ none } {}
    : TgeBody r ( __tge_body ctx m memo e f root by_addr vk0 0 )
    ? ! . r ok { ^ none } {}
    : i np ( vec_len [TvPay] . e pays )
    : ( Vec ( Vec TvOp ) ) bops ( vec_new [( Vec TvOp )] )
    : ( Vec ( Vec i ) ) bsuccs ( vec_new [( Vec i )] )
    : ( Vec b ) bret ( vec_new [b] )
    : ( Vec i ) seen ( vec_new [i] )
    : ( Vec TvAbs ) invs ( vec_new [TvAbs] )
    // the payloads that come into the body's hands at each block's head
    : ( Vec ( Vec i ) ) born ( vec_new [( Vec i )] )
    : i nb ( vec_len [LlBlock] . f blocks )
    : ~ i bi 0
    ~ < bi nb {
        ( vec_push [( Vec TvOp )] bops ( vec_new [TvOp] ) )
        ( vec_push [( Vec i )] bsuccs ( vec_new [i] ) )
        ( vec_push [b] bret F )
        ( vec_push [i] seen ? == bi 0 1 0 )
        ( vec_push [TvAbs] invs ( tv_abs_init ns ) )
        ( vec_push [( Vec i )] born ( vec_new [i] ) )
        = bi + bi 1
    }
    : ~ i p 0
    ~ < p np {
        : TvPay y ( vec_at [TvPay] . e pays p )
        : b holds | >= ( vec_at [i] . e vs p ) 0 >= ( vec_at [i] . e bs p ) 0
        ? by_addr {
            // (a stage has the payloads it releases)
            : String pk ( string_new )
            ( string_push_int pk p )
            ? & & holds ( tv_vec_has_i . r gone p ) ! ( ll_map_has . r tested ( string_data pk ) ) { ( vec_push [i] ( vec_at [( Vec i )] born 0 ) p ) } {}
        } {
            // a variant that owns something and is never asked about: one of its
            // values is given, and nothing of it is released
            ? & holds ! ( tv_vec_has_i . r variants . y vk ) {
                : ( Vec TvOp ) lost ( vec_new [TvOp] )
                ( __tge_ops lost e p OP_NEW )
                ^ @ TgRes { 2 . none r `a variant's payload never released` 0 lost bops bsuccs bret T }
            } {}
        }
        = p + p 1
    }
    // (the address an entry of the journal stands at, 0 for none: pushed and forgotten
    // in the blocks of one variant, which follow each other)
    : ~ i at 0
    = bi 0
    ~ < bi nb {
        ? == 0 ( vec_at [i] seen bi ) { ^ none } {}
        : ~ TvAbs abs ( tv_abs_clone ( vec_at [TvAbs] invs bi ) )
        : ( Vec TvOp ) ops ( vec_new [TvOp] )
        : ( Vec i ) succs ( vec_new [i] )
        : ~ b ret F
        : ( Vec i ) bn ( vec_at [( Vec i )] born bi )
        : ~ i k 0
        ~ < k ( vec_len [i] bn ) { ( __tge_ops ops e ( vec_at [i] bn k ) OP_NEW ) = k + k 1 }
        : ( Vec TgLine ) xs ( vec_at [( Vec TgLine )] . r bl bi )
        = k 0
        ~ < k ( vec_len [TgLine] xs ) {
            : TgLine x ( vec_at [TgLine] xs k )
            : i kd . x kind
            ? | | == kd TG_DROP == kd TG_READ == kd TG_SFREE {
                : i sl ( vec_at [i] . e vs . x u )
                : i el ( vec_at [i] . e es . x u )
                ? | < sl 0 & == kd TG_READ < el 0 { ^ none } {}
                ? ! ( __tg_elems_right m ctx memo journal panics . x b ) { ^ none } {}
                // (as of a struct's Vec: tg_check)
                ? & & & journal == kd TG_DROP ( panics . x b ) ( nc_is . ( ll_parse_call ( string_data . x b ) ) callee `@nurl_vec_drop` ) { ^ none } {}
                ? == kd TG_DROP {
                    ( __tg_both ops sl el OP_SINK )
                    ? & journal ( panics . x b ) { ( vec_push [TvOp] ops @ TvOp { OP_PANICPT 0 0 } ) } {}
                    ( __tg_both ops sl el OP_OFF )
                } {}
                ? == kd TG_READ {
                    // (as of a struct's slice: tg_check)
                    ? & journal ( panics . x b ) { ^ none } {}
                    ( vec_push [TvOp] ops @ TvOp { OP_READ sl 0 } )
                    ( vec_push [TvOp] ops @ TvOp { OP_SINK el 0 } )
                    ( vec_push [TvOp] ops @ TvOp { OP_OFF el 0 } )
                } {}
                ? == kd TG_SFREE {
                    ( vec_push [TvOp] ops @ TvOp { OP_SINK sl 0 } )
                    ( vec_push [TvOp] ops @ TvOp { OP_OFF sl 0 } )
                } {}
            } {}
            ? & == kd TG_BOXPUSH journal {
                : i sl ( vec_at [i] . e bs . x u )
                ( vec_push [TvOp] ops @ TvOp { OP_JPUSH sl sl } )
            } {}
            ? == kd TG_BOXREAD { ( vec_push [TvOp] ops @ TvOp { OP_READ ( vec_at [i] . e bs . x u ) 0 } ) } {}
            ? == kd TG_FREE {
                // (nurl_free takes the box out of the journal)
                : i sl ( vec_at [i] . e bs . x u )
                ? journal { ( vec_push [TvOp] ops @ TvOp { OP_JFORGET sl 0 } ) } {}
                ( vec_push [TvOp] ops @ TvOp { OP_SINK sl 0 } )
                ( vec_push [TvOp] ops @ TvOp { OP_OFF sl 0 } )
            } {}
            ? | == kd TG_STAGE == kd TG_JPUSH {
                ?? ( __tge_stage ctx m memo e ( string_data . x a ) root 0 ) {
                    T us → {
                        // (of the variant these blocks are)
                        ? | != ( __tge_variant ( string_data . x a ) ) ( vec_at [i] . r vk bi ) ! ( __tg_right m ctx memo journal panics ( string_data . x a ) ) { ^ none } {}
                        ? == kd TG_JPUSH { ? != at 0 { ^ none } {} = at . x u } {}
                        : ~ i j 0
                        ~ < j ( vec_len [i] us ) {
                            ? == kd TG_JPUSH { ? journal { ( __tge_ops ops e ( vec_at [i] us j ) OP_JPUSH ) } {} } { ( __tge_ops ops e ( vec_at [i] us j ) OP_SINK ) }
                            = j + j 1
                        }
                        ? == kd TG_STAGE {
                            ? & journal ( panics . x b ) { ( vec_push [TvOp] ops @ TvOp { OP_PANICPT 0 0 } ) } {}
                            = j 0
                            ~ < j ( vec_len [i] us ) { ( __tge_ops ops e ( vec_at [i] us j ) OP_OFF ) = j + j 1 }
                        } {}
                    }
                    F → { ^ none }
                }
            } {}
            ? == kd TG_JFORGET { ? | == at 0 != at . x u { ^ none } {} = at 0 } {}
            ? & == kd TG_JFORGET journal {
                // (the slot of the value: every payload its entry stood for)
                : ~ i j 0
                ~ < j np {
                    ? == . ( vec_at [TvPay] . e pays j ) vk ( vec_at [i] . r vk bi ) { ( __tge_ops ops e j OP_JFORGET ) } {}
                    = j + j 1
                }
            } {}
            ? & >= kd TG_RET <= kd TG_CBR {
                ? != + k 1 ( vec_len [TgLine] xs ) { ^ none } {}
                ? == kd TG_RET { = ret T } {
                    ( vec_push [i] succs ( ll_map_get . r lab ( string_data . x a ) ) )
                    ? == kd TG_CBR {
                        ( vec_push [i] succs ( ll_map_get . r lab ( string_data . x b ) ) )
                        : i to ( vec_at [i] succs 0 )
                        ? | <= to bi == to ( vec_at [i] succs 1 ) { ^ none } {}
                        : i q % . x u 65536
                        ? == / . x u 65536 TGE_TEST { ( vec_push [i] ( vec_at [( Vec i )] born to ) q ) } {
                            // the variant's payloads that no test guards
                            : ~ i j 0
                            ~ < j np {
                                : String pk ( string_new )
                                ( string_push_int pk j )
                                ? & == . ( vec_at [TvPay] . e pays j ) vk q ! ( ll_map_has . r tested ( string_data pk ) ) { ( vec_push [i] ( vec_at [( Vec i )] born to ) j ) } {}
                                = j + j 1
                            }
                        }
                    } {}
                }
            } {}
            = k + k 1
        }
        ? & ! ret == 0 ( vec_len [i] succs ) { ^ none } {}
        // (an entry nothing ends outlives the frame it is of)
        ? & ret != at 0 { ^ none } {}
        : ( Vec TvOp ) done ( vec_new [TvOp] )
        = k 0
        ~ < k ( vec_len [TvOp] ops ) {
            : TvOp op ( vec_at [TvOp] ops k )
            ( vec_push [TvOp] done op )
            // (as of a struct's parts, tg_check: an entry names no payload released)
            ? ( __tg_jr_gone abs op ) { ^ none } {}
            ? ! ( tv_step_abs abs op ) {
                ^ @ TgRes { 2 . none r ? == . op kind OP_PANICPT `a payload lost if its destructor's call panics` ? == . op kind OP_READ `a payload read out of memory that is gone` `a payload released twice` bi done bops bsuccs bret F }
            } {}
            = k + k 1
        }
        ? & ret ! ( tv_ret_ok abs ) { ^ @ TgRes { 2 . none r `a payload never released` bi done bops bsuccs bret T } } {}
        ( vec_set [( Vec TvOp )] bops bi ops )
        ( vec_set [( Vec i )] bsuccs bi ( vec_clone [i] succs ) )
        ( vec_set [b] bret bi ret )
        = k 0
        ~ < k ( vec_len [i] succs ) {
            : i j ( vec_at [i] succs k )
            ? <= j bi { ^ none } {}
            // (a block something comes to hand in is entered by its test alone)
            ? & != 0 ( vec_at [i] seen j ) > ( vec_len [i] ( vec_at [( Vec i )] born j ) ) 0 { ^ none } {}
            ? == 0 ( vec_at [i] seen j ) { ( vec_set [TvAbs] invs j ( tv_abs_clone abs ) ) } {
                ?? ( tv_join_abs ( vec_at [TvAbs] invs j ) abs ) {
                    T a → { ( vec_set [TvAbs] invs j a ) }
                    F → { ^ none }
                }
            }
            ( vec_set [i] seen j 1 )
            = k + k 1
        }
        = bi + bi 1
    }
    // a payload's test is met on each way through its variant's blocks: past it, nothing
    // says that the payload is there, and it would be lost with no word of it
    ? ! ( __tge_tests_met r bsuccs bret ) { ^ none } {}
    : ( Vec TvBlock ) cfg ( vec_new [TvBlock] )
    = bi 0
    ~ < bi nb {
        ( vec_push [TvBlock] cfg @ TvBlock { ( vec_clone [TvOp] ( vec_at [( Vec TvOp )] bops bi ) ) ( vec_clone [i] ( vec_at [( Vec i )] bsuccs bi ) ) ( vec_at [b] bret bi ) } )
        = bi + bi 1
    }
    ? ! ( tv_check_cfg ns cfg invs ) { ^ none } {}
    : ( Vec String ) keys ( vec_new [String] )
    ~ < ( vec_len [String] keys ) ns { : String ky ( string_from `r%pay.` ) ( string_push_int ky ( vec_len [String] keys ) ) ( vec_push [String] keys ky ) }
    ^ @ TgRes { 1 @ TvFnRes { ( string_from fname ) 0 ( string_new ) journal ns cfg invs ( vec_new [i] ) ( vec_new [( Vec i )] ) keys } `` 0 ( vec_new [TvOp] ) ( vec_new [( Vec TvOp )] ) ( vec_new [( Vec i )] ) ( vec_new [b] ) F }
}

// The destructor function `name` is a stage of (`drop__T.from1`, of `drop__T`): the
// longest name of a function before one of its dots; empty where it is none.
@ __tg_stage_of TvCtx ctx String name → String {
    ? ! | | ( string_contains name `.from` ) ( string_contains name `.unw` ) ( string_contains name `.rest` ) { ^ ( string_new ) } {}
    : ( Slice u ) t ( slice_of_str ( string_data name ) )
    : ~ i k - ( string_len name ) 1
    ~ > k 0 {
        ? == ( slice_byte t k ) 46 {
            : String w ( string_substr name 0 k )
            ? ( ll_map_has . ctx fn_ix ( string_data w ) ) { ^ w } {}
        } {}
        = k - k 1
    }
    ^ ( string_new )
}

@ __tg_may_panic LlFn f ( @ b String ) panics → b {
    : LlBlock b ( vec_at [LlBlock] . f blocks 0 )
    : ~ i k 0
    ~ < k ( vec_len [String] . b lines ) {
        : String l ( vec_at [String] . b lines k )
        ? && ( string_contains l `call ` ) ( panics ( string_clone l ) ) { ^ T } {}
        = k + k 1
    }
    ^ F
}

// Function `f` read as a destructor nurlc writes. `panics`: may the call on a line
// panic (tv.nu)?
@ tg_check LlFn f LlMod m TvCtx ctx b journal ( @ b String ) panics → TgRes {
    : TgMemo memo @ TgMemo { ( map_new [String i] ) ( vec_new [( Vec i )] ) ( map_new [String i] ) }
    : TgRes r ( __tg_check_of f m ctx memo journal panics )
    // (what one found right took for right on the way, itself included, is right with it:
    // each was read, and leant on nothing but the others. Not where any was not: one read
    // before that was known may lean on it)
    ? == . r status 1 {
        : ( Vec String ) ks ( map_keys [String i] . memo right )
        : ~ b all T
        : ~ i k 0
        ~ & all < k ( vec_len [String] ks ) { = all == 1 ( ll_map_get . memo right ( string_data ( vec_at [String] ks k ) ) ) = k + k 1 }
        = k 0
        ~ & all < k ( vec_len [String] ks ) {
            ? journal { ( ll_map_set . ctx dtor_ok_j ( string_data ( vec_at [String] ks k ) ) 1 ) } { ( ll_map_set . ctx dtor_ok ( string_data ( vec_at [String] ks k ) ) 1 ) }
            = k + k 1
        }
    } {}
    ^ r
}

@ __tg_check_of LlFn f LlMod m TvCtx ctx TgMemo memo b journal ( @ b String ) panics → TgRes {
    ( ll_map_set . memo right ( string_data . f name ) 1 )
    // (AGORA-1946) a helper nurlc writes: the destructor's body in its frame. Read only
    // where the core IR says what owns something, and then in no other way.
    : TvHelp h ( tv_help f )
    ? & != . h status 0 > ( map_len [String i] . ctx part_ix ) 0 {
        : ~ TgRes no ( __tg_none ( string_data . f name ) )
        ? == . h status 2 { ^ no } {}
        = . no status 3
        // (a loop whose element's drop may panic leaves the rest to nobody)
        ? | == . h status 3 & . h loop ( __tg_may_panic . h body panics ) { ^ no } {}
        : TgRes r ( __tg_check_in . h body . h nm m ctx memo journal panics )
        ^ ? == . r status 0 no r
    } {}
    ? ( __tg_ptr_odd f ) {
        : ~ TgRes no ( __tg_none ( string_data . f name ) )
        = . no status 3
        ^ no
    } {}
    : TgRes r ( __tg_check_in f . f name m ctx memo journal panics )
    // (a stage releases a share of the value: that the shares make the whole is seen where
    // the destructor it is one of is read; one with nothing in it says nothing itself)
    : String of ( __tg_stage_of ctx . f name )
    ? | > . r status 1 ! ( string_starts_with of `__nurl_fn.drop_` ) { ^ r } {}
    // (asked once for all its stages: `takes`, by a key no function has)
    : String key ( string_clone of )
    ( string_push_str key ? journal `\tright, journaled` `\tright` )
    : ~ i known ( ll_map_get . ctx takes ( string_data key ) )
    ? < known 0 {
        = known ? ( __tg_right m ctx memo journal panics ( string_data of ) ) 1 0
        ( ll_map_set . ctx takes ( string_data key ) known )
    } {}
    ? == known 1 { ^ r } {}
    : ~ TgRes no ( __tg_none ( string_data . f name ) )
    = . no status 3
    ^ no
}

// Does the journal hold a part that is no longer there?
@ __tg_stale TvAbs abs → b {
    : ~ i k 0
    ~ < k ( vec_len [i] . abs jr ) {
        // (one being released right now is the graph's to refuse)
        ? == SS_CLEARED ( vec_at [i] . abs sk ( vec_at [i] . abs jr k ) ) { ^ T } {}
        = k + k 1
    }
    ^ F
}

// Is `f` a `drop_ptr__T` that is not given an address, as the runtime does give it?
@ __tg_ptr_odd LlFn f → b {
    ? ! ( string_starts_with . f name `__nurl_fn.drop_ptr__` ) { ^ F } {}
    ^ | != 1 ( vec_len [String] . f ptypes ) ! ( nc_is ( vec_at [String] . f ptypes 0 ) `i8*` )
}

// Does `f` do nothing but return?
@ __tg_empty LlFn f → b {
    ? | . f unread != 1 ( vec_len [LlBlock] . f blocks ) { ^ F } {}
    : LlBlock b ( vec_at [LlBlock] . f blocks 0 )
    ^ & == 1 ( vec_len [String] . b lines ) ( nc_is ( ll_first_word ( string_data ( vec_at [String] . b lines 0 ) ) ) `ret` )
}

// Is stage `name` right itself? What calls it, or has it in the journal, is no better.
@ __tg_right LlMod m TvCtx ctx TgMemo memo b journal ( @ b String ) panics s name → b {
    : i known ( ll_map_get . memo right name )
    ? >= known 0 { ^ == known 1 } {}
    ? ? journal ( ll_map_has . ctx dtor_ok_j name ) ( ll_map_has . ctx dtor_ok name ) { ^ T } {}
    ( ll_map_set . memo right name 1 )
    : i fi ( ll_map_get . ctx fn_ix name )
    ? < fi 0 { ( ll_map_set . memo right name 0 ) ^ F } {}
    : LlFn g ( vec_at [LlFn] . m fns fi )
    // (a slice's elements are released by a helper, read in its frame; what a panic in
    // it leaves is its caller's to ask)
    ? | ( string_starts_with . g name `__slice_drop__` ) ( string_starts_with . g name `__elem_drop__` ) {
        : TvHelp h ( tv_help g )
        // (the runtime's loop, given the function that releases one)
        : ~ b fits F
        ? == . h status 2 {
            : String en ( string_from `__elem_drop__` )
            ( string_push_str en ( string_data ( string_substr . g name 14 - ( string_len . g name ) 14 ) ) )
            = fits && ( string_starts_with . g name `__slice_drop__` ) ( __tg_right m ctx memo journal panics ( string_data en ) )
        } {}
        ? == . h status 1 { = fits == 1 . ( __tg_check_in . h body . h nm m ctx memo journal panics ) status } {}
        ( ll_map_set . memo right name ? fits 1 0 )
        ^ fits
    } {}
    ? ( __tg_ptr_odd g ) { ( ll_map_set . memo right name 0 ) ^ F } {}
    : TgRes r ( __tg_check_in g . g name m ctx memo journal panics )
    // (0: not read. Right only where there is nothing to read, a stage past the last part)
    : b ok | == . r status 1 & == . r status 0 ( __tg_empty g )
    ( ll_map_set . memo right name ? ok 1 0 )
    ^ ok
}

// Do the elements that release line `l` lets go go right: by a slice's helper that
// releases each of them once, or by the function given for one of a Vec's?
@ __tg_elems_right LlMod m TvCtx ctx TgMemo memo b journal ( @ b String ) panics String l → b {
    ? == 0 ( string_len l ) { ^ T } {}
    : String hn ( string_clone . ( ll_parse_call ( string_data l ) ) callee )
    ? & ( string_starts_with hn `@__slice_drop__` ) ! ( __tg_right m ctx memo journal panics ( string_data ( string_substr hn 1 - ( string_len hn ) 1 ) ) ) { ^ F } {}
    : i pat ( nurl_str_find ( string_data l ) `@__nurl_fn.drop_ptr__` )
    ? < pat 0 { ^ T } {}
    : ( Slice u ) t ( slice_of_str ( string_data l ) )
    : ~ i z + pat 1
    ~ & < z ( slice_len [u] t ) ( ll_is_id_ch ( slice_byte t z ) ) { = z + z 1 }
    ^ ( __tg_right m ctx memo journal panics ( string_data ( ll_cut t + pat 1 - - z pat 1 ) ) )
}

// Does `op` journal a part released already, or may it panic with one released since its
// entry was made? A run would release it again.
@ __tg_jr_gone TvAbs abs TvOp op → b {
    ? == . op kind OP_JPUSH {
        : i st ( vec_at [i] . abs sk . op a )
        ^ | == st SS_CLEARED == st SS_REL
    } {}
    ^ & == . op kind OP_PANICPT ( __tg_stale abs )
}

// `__nurl_fn.drop_glue__T` for `__nurl_fn.drop__T`.
@ _tg_glue_of String fn → String {
    : String g ( string_from `__nurl_fn.drop_glue__` )
    ( string_push_str g ( string_data ( string_substr fn 16 - ( string_len fn ) 16 ) ) )
    ^ g
}

// A destructor given a large value by its address (`ptr byval(%T) align 8 %v.bv`): the
// copy is its own, so it is read as one given the value: one that loads all of it at its
// start, or has it stored (`%p`) for its stages.
// Any other function is handed back as it is.
@ __tg_by_value LlFn f → LlFn {
    ? | | | . f unread != 1 ( vec_len [String] . f params ) == 0 ( vec_len [LlBlock] . f blocks ) ! ( nc_is ( vec_at [String] . f params 0 ) `%v.bv` ) { ^ f } {}
    : String pt ( vec_at [String] . f ptypes 0 )
    : LlBlock b ( vec_at [LlBlock] . f blocks 0 )
    ? | ! ( string_starts_with pt `ptr byval(` ) == 0 ( vec_len [String] . b lines ) { ^ f } {}
    : ~ i e 0
    : String ty ?? ( ll_take_type ( slice_of_str ( string_data pt ) ) 10 e ) { T t → t F → ( string_new ) }
    ? ! ( string_starts_with ty `%` ) { ^ f } {}
    : String first ( string_trim ( vec_at [String] . b lines 0 ) )
    : String load ( string_from `%v = load ` )
    ( string_push_str load ( string_data ty ) )
    ( string_push_str load `, ptr %v.bv` )
    : b whole ( string_eq first load )
    ? & ! whole ! ( nc_is first `%p = getelementptr inbounds i8, ptr %v.bv, i64 0` ) { ^ f } {}
    : ( Vec LlBlock ) bs ( vec_new [LlBlock] )
    : ~ i bi 0
    ~ < bi ( vec_len [LlBlock] . f blocks ) {
        : LlBlock c ( vec_at [LlBlock] . f blocks bi )
        : ( Vec String ) ls ( vec_new [String] )
        ? & == bi 0 ! whole {
            : String al ( string_from `  %p = alloca ` )
            ( string_push_str al ( string_data ty ) )
            ( vec_push [String] ls al )
            : String so ( string_from `  store ` )
            ( string_push_str so ( string_data ty ) )
            ( string_push_str so ` %v, ptr %p` )
            ( vec_push [String] ls so )
        } {}
        : ~ i k ? == bi 0 1 0
        ~ < k ( vec_len [String] . c lines ) {
            // (the argument used in any other way is not nurlc's)
            ? ( string_contains ( vec_at [String] . c lines k ) `%v.bv` ) { ^ f } {}
            ( vec_push [String] ls ( string_clone ( vec_at [String] . c lines k ) ) )
            = k + k 1
        }
        ( vec_push [LlBlock] bs @ LlBlock { ( string_clone . c label ) ls } )
        = bi + bi 1
    }
    : ( Vec String ) ps ( vec_new [String] )
    ( vec_push [String] ps ( string_from `%v` ) )
    : ( Vec String ) ts ( vec_new [String] )
    ( vec_push [String] ts ty )
    ^ @ LlFn { ( string_clone . f name ) ps ts F bs ( vec_new [String] ) }
}

// Function `f`, read as the destructor named `as`.
@ __tg_check_in LlFn f0 String as LlMod m TvCtx ctx TgMemo memo b journal ( @ b String ) panics → TgRes {
    : LlFn f ( __tg_by_value f0 )
    : s fname ( string_data . f name )
    : ~ TgRes none ( __tg_none fname )
    : b is_ptr ( string_starts_with as `__nurl_fn.drop_ptr__` )
    : b is_glue ( string_starts_with as `__nurl_fn.drop_glue__` )
    ? ! | | is_ptr is_glue ( string_starts_with as `__nurl_fn.drop__` ) { ^ none } {}
    : i nb ( vec_len [LlBlock] . f blocks )
    ? | | . f unread != 1 ( vec_len [String] . f params ) == nb 0 { ^ none } {}
    : b by_addr ( nc_is ( vec_at [String] . f params 0 ) `%p` )
    // (a large value's, in another form than __tg_by_value reads)
    ? ( nc_is ( vec_at [String] . f params 0 ) `%v.bv` ) { = . none status 3 ^ none } {}
    ? | ( string_starts_with ( vec_at [String] . f ptypes 0 ) `ptr` ) ! ( nc_is ( vec_at [String] . f params 0 ) ? ( nc_is ( vec_at [String] . f ptypes 0 ) `i8*` ) `%p` `%v` ) {
        // (nurlc names it so in one it writes; the program's own has its names, `%.x`,
        // and its type the parts to release in a `drop_glue__T`)
        ? & & & ( string_starts_with ( vec_at [String] . f params 0 ) `%.` ) ( string_starts_with as `__nurl_fn.drop__` ) ! ( nc_is ( vec_at [String] . f ptypes 0 ) `i8*` ) ( ll_map_has . m def_fns ( string_data ( _tg_glue_of as ) ) ) { ^ none } {}
        // (an address, `byval` or not, is some value's to release)
        ? | | ( nc_is ( vec_at [String] . f ptypes 0 ) `i8*` ) ( string_starts_with ( vec_at [String] . f ptypes 0 ) `ptr` ) ( __tg_owns ctx ( string_data ( __tg_ll m ( string_clone ( vec_at [String] . f ptypes 0 ) ) ) ) ) { = . none status 3 } {}
        ^ none
    } {}
    : i pre ? is_ptr 20 ? is_glue 21 16
    : ~ String root_s ? by_addr ( tg_ptr_type m f ) ( __tg_ll m ( string_clone ( vec_at [String] . f ptypes 0 ) ) )
    // (one that loads nothing: of the type it is named by. Only a type that owns
    // something has one: where the name is no type's, a slice's say, no answer)
    ? & is_ptr == 0 ( string_len root_s ) {
        = . none status 3
        = root_s ( string_from `%` )
        ( string_push_str root_s ( string_data ( string_substr as pre - ( string_len as ) pre ) ) )
    } {}
    : s root ( string_data root_s )
    ? ! ( __tg_owns ctx root ) {
        // (another type's value than the name says is not what its callers give it)
        : String nn ( string_substr as pre - ( string_len as ) pre )
        ? & is_ptr ! ( _tg_named m nn root ) { = . none status 3 } {}
        ^ none
    } {}
    = . none status 3
    // what the name says is released: all of it, all but one part, or a stage's share
    : ~ String nm ( string_substr as pre - ( string_len as ) pre )
    : b stage & by_addr ! is_ptr
    // (only a stage of a destructor is given an address: all else releases the whole)
    ? & stage == 0 ( string_len ( __tg_stage_of ctx . f name ) ) { ^ none } {}
    : ~ i skip -1
    : i bat ( nurl_str_find ( string_data nm ) `.but` )
    ? & >= bat 0 ! stage {
        = skip ( nurl_str_to_int ( string_data ( string_substr nm + bat 4 - - ( string_len nm ) bat 4 ) ) )
        = nm ( string_substr nm 0 bat )
    } {}
    : String mg ( __tg_mangle root )
    ? & & ! stage > ( string_len mg ) 0 ! ( string_eq mg nm ) { ^ none } {}
    ? & & & ! by_addr ! is_ptr ! is_glue ( string_starts_with root_s `%dyn.` ) { ^ ( __tgd_check f root journal none ) } {}
    // (an enum's; an element of one is released whole)
    : i ek ( ll_map_get . ctx part_ix root )
    ? & & ! is_ptr >= ek 0 > ( vec_len [TvPay] ( vec_at [( Vec TvPay )] . ctx pays ek ) ) 0 {
        ^ ? >= skip 0 none ( __tge_check f m ctx memo journal panics root by_addr none )
    } {}
    // (AGORA-1972: a helper known by a number says no type's name; what it loads says it)
    : b nameless & == 0 ( string_len nm ) ( string_starts_with . f name `__nurl_rawdrop.` )
    ? & & & ! stage ! nameless == 0 ( string_len mg ) ! ( __tg_names m nm root ) { ^ none } {}
    // the lines
    : TgSt st ( __tg_state f root by_addr )
    : ( Vec ( Vec TgLine ) ) bl ( vec_new [( Vec TgLine )] )
    : ( HashMap String i ) lab ( map_new [String i] )
    : ~ b whole ! ( __tg_in_parts ctx root )
    : ~ b parted F
    : ~ i bi 0
    ~ < bi nb {
        : LlBlock bk ( vec_at [LlBlock] . f blocks bi )
        ( ll_map_set lab ( string_data . bk label ) bi )
        : ( Vec TgLine ) xs ( vec_new [TgLine] )
        : ~ i k 0
        ~ < k ( vec_len [String] . bk lines ) {
            : TgLine x ( __tg_read ctx m st ( string_data ( vec_at [String] . bk lines k ) ) root )
            ? == . x kind TG_ODD { ^ none } {}
            // (what is stored in a later block is not there on every path)
            ? & > bi 0 ( string_starts_with ( string_trim ( vec_at [String] . bk lines k ) ) `store ` ) { ^ none } {}
            // (a call of itself releases nothing)
            ? & == . x kind TG_DROP ( nc_is . ( ll_parse_call ( string_data ( vec_at [String] . bk lines k ) ) ) callee ( nurl_str_cat `@` fname ) ) { ^ none } {}
            ? & | == . x kind TG_DROP == . x kind TG_SFREE == . x u TG_ALL { = whole T } {}
            ? & | == . x kind TG_DROP == . x kind TG_SFREE >= . x u 0 { = parted T } {}
            ? | == . x kind TG_DROP | == . x kind TG_READ | == . x kind TG_STAGE == . x kind TG_JPUSH { = . x b ( string_clone ( vec_at [String] . bk lines k ) ) } {}
            ( vec_push [TgLine] xs x )
            = k + k 1
        }
        ( vec_push [( Vec TgLine )] bl xs )
        = bi + bi 1
    }
    ? & is_ptr ! parted { = whole T } {}
    : ( Vec String ) ps ( __tg_parts ctx root )
    : i np ( vec_len [String] ps )
    : b opt ( string_starts_with root_s `{i1,` )
    // the slots: the whole value, or its owning parts
    : ( Vec i ) slot ( vec_new [i] )
    : ( Vec i ) els ( vec_new [i] )
    : ~ i wel -1
    : ( Vec String ) keys ( vec_new [String] )
    : ~ i ns 0
    : ~ i k 0
    ? whole {
        // (the glue of a type releases its parts; a destructor calls no destructor of
        // the same value but its type's method)
        ? | | | is_glue >= skip 0 stage & opt ! is_ptr { ^ none } {}
        = ns 1
        ( vec_push [String] keys ( string_from `p` ) )
        ? ( __tg_has_elems ctx root ) { = wel 1 = ns 2 ( vec_push [String] keys ( string_from `r%elems` ) ) } {}
    } {
        // (a value's drop runs the method its type has)
        ? & ! is_glue | is_ptr & & < skip 0 ! stage ( __tg_has_method ctx mg ) { ^ none } {}
        ~ < k np {
            : b own ( __tg_owns ctx ( string_data ( vec_at [String] ps k ) ) )
            ( vec_push [i] slot ? own ns -1 )
            ? own { : String ky ( string_from `r%part.` ) ( string_push_int ky k ) ( vec_push [String] keys ky ) = ns + ns 1 } {}
            : b el & own ( __tg_has_elems ctx ( string_data ( vec_at [String] ps k ) ) )
            ( vec_push [i] els ? el ns -1 )
            ? el { : String ky ( string_from `r%elems.` ) ( string_push_int ky k ) ( vec_push [String] keys ky ) = ns + ns 1 } {}
            = k + k 1
        }
        ? >= skip np { ^ none } {}
    }
    : ( Vec b ) mine ( vec_new [b] )
    = k 0
    ~ < k np { ( vec_push [b] mine & & ! opt ! stage != k skip ) = k + k 1 }
    ? stage {
        ?? ( __tg_stage ctx m memo fname root 0 ) {
            T us → {
                : ~ i j 0
                ~ < j ( vec_len [i] us ) {
                    ? >= ( vec_at [i] us j ) np { ^ none } {}
                    ( vec_set [b] mine ( vec_at [i] us j ) T )
                    = j + j 1
                }
            }
            F → { ^ none }
        }
    } {}
    // the graph, block by block: each is met after those that lead to it
    : ( Vec ( Vec TvOp ) ) bops ( vec_new [( Vec TvOp )] )
    : ( Vec ( Vec i ) ) bsuccs ( vec_new [( Vec i )] )
    : ( Vec b ) bret ( vec_new [b] )
    : ( Vec i ) seen ( vec_new [i] )
    : ( Vec TvAbs ) invs ( vec_new [TvAbs] )
    // the arm of an option or result each block heads: 1 or 2, the part it owns
    : ( Vec i ) arm ( vec_new [i] )
    = bi 0
    ~ < bi nb {
        ( vec_push [( Vec TvOp )] bops ( vec_new [TvOp] ) )
        ( vec_push [( Vec i )] bsuccs ( vec_new [i] ) )
        ( vec_push [b] bret F )
        ( vec_push [i] seen ? == bi 0 1 0 )
        ( vec_push [i] arm 0 )
        ( vec_push [TvAbs] invs ( tv_abs_init ns ) )
        = bi + bi 1
    }
    // (an option's tag never asked: one of the parts it may name is given, and nothing
    // of it is released)
    ? & opt ! whole {
        : ~ b asks F
        = bi 0
        ~ < bi nb {
            : ( Vec TgLine ) xs ( vec_at [( Vec TgLine )] bl bi )
            : i nx ( vec_len [TgLine] xs )
            ? > nx 0 { ? == . ( vec_at [TgLine] xs - nx 1 ) kind TG_CBR { = asks T } {} } {}
            = bi + bi 1
        }
        ? ! asks {
            = k 1
            ~ < k np {
                ? >= ( vec_at [i] slot k ) 0 {
                    : ( Vec TvOp ) lost ( vec_new [TvOp] )
                    ( __tg_both lost ( vec_at [i] slot k ) ( vec_at [i] els k ) OP_NEW )
                    ^ @ TgRes { 2 . none r `a part of the value never released` 0 lost bops bsuccs bret T }
                } {}
                = k + k 1
            }
            ^ none
        } {}
    } {}
    : ~ b tested F
    = bi 0
    ~ < bi nb {
        ? == 0 ( vec_at [i] seen bi ) { ^ none } {}
        : ~ TvAbs abs ( tv_abs_clone ( vec_at [TvAbs] invs bi ) )
        : ( Vec TvOp ) ops ( vec_new [TvOp] )
        : ( Vec i ) succs ( vec_new [i] )
        : ~ b ret F
        // what comes into the body's hands here
        ? == bi 0 {
            ? whole { ( __tg_both ops 0 wel OP_NEW ) } {
                = k 0
                ~ < k np {
                    ? & ( vec_at [b] mine k ) >= ( vec_at [i] slot k ) 0 { ( __tg_both ops ( vec_at [i] slot k ) ( vec_at [i] els k ) OP_NEW ) } {}
                    = k + k 1
                }
            }
        } {}
        : i ak ( vec_at [i] arm bi )
        ? & > ak 0 < ak np { ? >= ( vec_at [i] slot ak ) 0 { ( __tg_both ops ( vec_at [i] slot ak ) ( vec_at [i] els ak ) OP_NEW ) } {} } {}
        : ( Vec i ) pushed ( vec_new [i] )
        : ~ i at 0
        : ( Vec TgLine ) xs ( vec_at [( Vec TgLine )] bl bi )
        = k 0
        ~ < k ( vec_len [TgLine] xs ) {
            : TgLine x ( vec_at [TgLine] xs k )
            : i kd . x kind
            ? | | == kd TG_DROP == kd TG_READ == kd TG_SFREE {
                : i sl ? == . x u TG_ALL 0 ? | | whole < . x u 0 >= . x u np -1 ( vec_at [i] slot . x u )
                : i el ? == . x u TG_ALL wel ? | | whole < . x u 0 >= . x u np -1 ( vec_at [i] els . x u )
                ? | < sl 0 & == kd TG_READ < el 0 { ^ none } {}
                ? ! ( __tg_elems_right m ctx memo journal panics . x b ) { ^ none } {}
                ? == kd TG_READ {
                    // (the memory is there still; the elements go)
                    ( vec_push [TvOp] ops @ TvOp { OP_READ sl 0 } )
                    ( vec_push [TvOp] ops @ TvOp { OP_SINK el 0 } )
                    ( vec_push [TvOp] ops @ TvOp { OP_OFF el 0 } )
                } {}
                ? == kd TG_SFREE {
                    ( vec_push [TvOp] ops @ TvOp { OP_SINK sl 0 } )
                    ( vec_push [TvOp] ops @ TvOp { OP_OFF sl 0 } )
                } {}
                ? == kd TG_DROP { ( __tg_both ops sl el OP_SINK ) } {}
                // (its flag still up at a panic: a stage journaled for it would
                // release it again)
                ? & & == kd TG_DROP journal ( panics . x b ) { ( vec_push [TvOp] ops @ TvOp { OP_PANICPT 0 0 } ) } {}
                ? == kd TG_DROP { ( __tg_both ops sl el OP_OFF ) } {}
            } {}
            // (nor is it by the plain release of a Vec: only `nurl_vec_drop_dtor` goes on
            // with the rest where an element's destructor panics)
            ? & & & journal == kd TG_DROP ( panics . x b ) ( nc_is . ( ll_parse_call ( string_data . x b ) ) callee `@nurl_vec_drop` ) { ^ none } {}
            // (a panic while a slice's elements are released: who releases the rest
            // of them, and the memory, is not read here)
            ? & & journal == kd TG_READ ( panics . x b ) { ^ none } {}
            ? | == kd TG_STAGE == kd TG_JPUSH {
                ? | | whole opt ! ( __tg_right m ctx memo journal panics ( string_data . x a ) ) { ^ none } {}
                // (one entry at a time, and one address)
                ? == kd TG_JPUSH { ? != at 0 { ^ none } {} = at . x u } {}
                ?? ( __tg_stage ctx m memo ( string_data . x a ) root 0 ) {
                    T us → {
                        : ~ i j 0
                        ~ < j ( vec_len [i] us ) {
                            : i u ( vec_at [i] us j )
                            : i sl ? >= u np -1 ( vec_at [i] slot u )
                            ? < sl 0 { ^ none } {}
                            ? == kd TG_JPUSH {
                                ? journal { ( __tg_both ops sl ( vec_at [i] els u ) OP_JPUSH ) } {}
                                ( vec_push [i] pushed u )
                            } { ( __tg_both ops sl ( vec_at [i] els u ) OP_SINK ) }
                            = j + j 1
                        }
                        ? == kd TG_STAGE {
                            ? & journal ( panics . x b ) { ( vec_push [TvOp] ops @ TvOp { OP_PANICPT 0 0 } ) } {}
                            = j 0
                            ~ < j ( vec_len [i] us ) { ( __tg_both ops ( vec_at [i] slot ( vec_at [i] us j ) ) ( vec_at [i] els ( vec_at [i] us j ) ) OP_OFF ) = j + j 1 }
                        } {}
                    }
                    F → { ^ none }
                }
            } {}
            ? == kd TG_JFORGET {
                ? | == at 0 != at . x u { ^ none } {}
                = at 0
                : ~ i j 0
                ~ < j ( vec_len [i] pushed ) {
                    ? journal { ( __tg_both ops ( vec_at [i] slot ( vec_at [i] pushed j ) ) ( vec_at [i] els ( vec_at [i] pushed j ) ) OP_JFORGET ) } {}
                    = j + j 1
                }
                ( vec_clear [i] pushed )
            } {}
            ? & >= kd TG_RET <= kd TG_CBR {
                ? != + k 1 ( vec_len [TgLine] xs ) { ^ none } {}
                ? == kd TG_RET { = ret T } {
                    ( vec_push [i] succs ( ll_map_get lab ( string_data . x a ) ) )
                    ? == kd TG_CBR {
                        ( vec_push [i] succs ( ll_map_get lab ( string_data . x b ) ) )
                        // (once, and each way into a block of its own)
                        ? | | | tested ! opt whole == ( vec_at [i] succs 0 ) ( vec_at [i] succs 1 ) { ^ none } {}
                        = tested T
                    } {}
                }
            } {}
            = k + k 1
        }
        ? & ! ret == 0 ( vec_len [i] succs ) { ^ none } {}
        // (an entry nothing ends outlives the frame it is of)
        ? != at 0 { ^ none } {}
        // the walk
        : ( Vec TvOp ) done ( vec_new [TvOp] )
        = k 0
        ~ < k ( vec_len [TvOp] ops ) {
            : TvOp op ( vec_at [TvOp] ops k )
            ( vec_push [TvOp] done op )
            // (the journal's entry has no flag that a release could put down: it names no
            // part released before, and at a panic none released since. One this function
            // was never given - the field `.but1` leaves its caller - it may)
            ? ( __tg_jr_gone abs op ) { ^ none } {}
            ? ! ( tv_step_abs abs op ) {
                ^ @ TgRes { 2 . none r ? == . op kind OP_PANICPT `a part of the value lost if its destructor's call panics` ? == . op kind OP_READ `a slice's elements released once its memory is gone` `a part of the value released twice` bi done bops bsuccs bret F }
            } {}
            = k + k 1
        }
        ? & ret ! ( tv_ret_ok abs ) {
            ^ @ TgRes { 2 . none r `a part of the value never released` bi done bops bsuccs bret T }
        } {}
        ( vec_set [( Vec TvOp )] bops bi ops )
        ( vec_set [( Vec i )] bsuccs bi ( vec_clone [i] succs ) )
        ( vec_set [b] bret bi ret )
        = k 0
        ~ < k ( vec_len [i] succs ) {
            : i j ( vec_at [i] succs k )
            ? <= j bi { ^ none } {}
            ? == 2 ( vec_len [i] succs ) {
                // (the head of an arm is entered from the test alone)
                ? != 0 ( vec_at [i] seen j ) { ^ none } {}
                ( vec_set [i] arm j + k 1 )
            } {
                ? != 0 ( vec_at [i] arm j ) { ^ none } {}
            }
            ? == 0 ( vec_at [i] seen j ) { ( vec_set [TvAbs] invs j ( tv_abs_clone abs ) ) } {
                ?? ( tv_join_abs ( vec_at [TvAbs] invs j ) abs ) {
                    T a → { ( vec_set [TvAbs] invs j a ) }
                    F → { ^ none }
                }
            }
            ( vec_set [i] seen j 1 )
            = k + k 1
        }
        = bi + bi 1
    }
    : ( Vec TvBlock ) cfg ( vec_new [TvBlock] )
    = bi 0
    ~ < bi nb {
        ( vec_push [TvBlock] cfg @ TvBlock { ( vec_clone [TvOp] ( vec_at [( Vec TvOp )] bops bi ) ) ( vec_clone [i] ( vec_at [( Vec i )] bsuccs bi ) ) ( vec_at [b] bret bi ) } )
        = bi + bi 1
    }
    ? ! ( tv_check_cfg ns cfg invs ) { ^ none } {}
    ^ @ TgRes { 1 @ TvFnRes { ( string_from fname ) 0 ( string_new ) journal ns cfg invs ( vec_new [i] ) ( vec_new [( Vec i )] ) keys } `` 0 ( vec_new [TvOp] ) ( vec_new [( Vec TvOp )] ) ( vec_new [( Vec i )] ) ( vec_new [b] ) F }
}
