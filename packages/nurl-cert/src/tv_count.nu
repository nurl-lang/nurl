// tv_count.nu — the making of a counted handle, for the drop validator (tv.nu)
//
// `shared_new`, `arc_new` and `rc_new` put a value in a new block and hand its address back:
//
//     %b = call i8* @nurl_alloc(i64 <size of %RcBox__T>)
//     store i64 1, …                                the block's owners: one (`arc`, `rc`: and what
//                                                   watches it, 1; `rc`: its colour, 0)
//     store T %x, T* <the block's last field>       the value, in its place
//     %h = insertvalue %Shared__T zeroinitializer, i8* %b, 0
//
// The walk of owners follows no value into memory of the function's own, so it had no answer. Read as
// a whole there is one: %x is handed over, and %h is a new value of the function's. That holds where
//
//   - the block is the runtime's, new, and of the size of the block's type;
//   - its counts are what one owner's are: with another, the value would go early, or never;
//   - the value is put in once, in the field that the handle's destructor (tv_box.nu) moves it out of;
//   - nothing is called on the way: what stopped there would leave the block to nobody;
//   - and the block's address is in the one handle, and nowhere else.
//
// The lines stand in one block of code, as nurlc writes them. Any other form keeps the answer it had
// (AGORA-2206).
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/hashmap.nu`
$ `util.nu`
$ `llvm_ir.nu`
$ `tv_core.nu`

// What is read on the way from the block to the handle.
: TnBlock {
    // the registers that hold the block's address (0) or that of its field k (k + 1)
    ( HashMap String i ) at
    // the slots that hold the block's address
    ( HashMap String i ) slot
    // the block's type, and the register of its size
    String ty
    String size
    b zeroed
    // the numbers put in it, as `<field>=<number>`
    ( HashMap String i ) nums
    // the line that puts the value in, its register, type and field; -1 for none yet
    i val_line
    String val
    String val_ty
    i val_at
}

// `f` with each such handle read as said; none where it makes none.
@ tn_norm LlMod m LlFn f → ?LlFn {
    // (few functions have one: nothing is copied for the others)
    : ~ b maybe F
    : ~ i b 0
    ~ && ! maybe < b ( vec_len [LlBlock] . f blocks ) {
        : LlBlock blk ( vec_at [LlBlock] . f blocks b )
        : ~ i j 0
        ~ && ! maybe < j ( vec_len [String] . blk lines ) {
            ? ( __tn_makes_block m ( vec_at [String] . blk lines j ) ) { = maybe T } {}
            = j + j 1
        }
        = b + b 1
    }
    ? ! maybe { ^ @ ?LlFn { F } } {}
    : ~ ( Vec LlBlock ) out ( vec_new [LlBlock] )
    : ~ b any F
    = b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : LlBlock blk ( vec_at [LlBlock] . f blocks b )
        : ~ ( Vec String ) ls ( vec_clone [String] . blk lines )
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            ? ( __tn_makes_block m ( vec_at [String] ls j ) ) {
                ?? ( __tn_read m f ls j ) {
                    T to → { = ls to = any T }
                    F → {}
                }
            } {}
            = j + j 1
        }
        ( vec_push [LlBlock] out @ LlBlock { ( string_clone . blk label ) ls } )
        = b + b 1
    }
    ? ! any { ^ @ ?LlFn { F } } {}
    ^ @ ?LlFn { T @ LlFn { ( string_clone . f name ) ( vec_clone [String] . f params ) ( vec_clone [String] . f ptypes ) . f unread out ( vec_clone [String] . f slots ) } }
}

// Is it `  %b = call i8* @nurl_alloc(i64 %n)`, or nurl_zalloc's, the runtime's?
@ __tn_makes_block LlMod m String l → b {
    : i at ( nurl_str_find ( string_data l ) ` = call i8* @nurl_` )
    ? < at 3 { ^ F } {}
    : b z ( string_contains l ` = call i8* @nurl_zalloc(i64 %` )
    ? ! | z ( string_contains l ` = call i8* @nurl_alloc(i64 %` ) { ^ F } {}
    : s nm ? z `nurl_zalloc` `nurl_alloc`
    ^ && ( ll_map_has . m decl_fns nm ) ! ( ll_map_has . m def_fns nm )
}

// The lines `ls` with the handle made of the block of line `j` read as said; none where it is not so.
@ __tn_read LlMod m LlFn f ( Vec String ) ls i j → ?( Vec String ) {
    : LlCall mk ( ll_parse_call ( string_data ( vec_at [String] ls j ) ) )
    ? | ! . mk is_call != 1 ( vec_len [String] . mk raw_args ) { ^ @ ?( Vec String ) { F } } {}
    : ~ TnBlock t @ TnBlock { ( map_new [String i] ) ( map_new [String i] ) ( string_new ) ( ll_last_word ( string_data ( vec_at [String] . mk raw_args 0 ) ) ) ( nc_is . mk callee `@nurl_zalloc` ) ( map_new [String i] ) -1 ( string_new ) ( string_new ) -1 }
    ( ll_map_set . t at ( string_data . mk res ) 0 )
    : ( Vec b ) gone ( vec_zeroed [b] ( vec_len [String] ls ) )
    ( vec_set [b] gone j T )
    : ~ i k + j 1
    : ~ i done -1
    ~ && < done 0 < k ( vec_len [String] ls ) {
        : String l ( vec_at [String] ls k )
        ? ! | ( ll_names_one ( string_data l ) . t at ) ( ll_names_one ( string_data l ) . t slot ) {
            // (another's line: no call, and no end of the block of code)
            ? | ( string_contains l `call ` ) | ( string_starts_with l `  br ` ) | ( string_starts_with l `  ret ` ) ( string_starts_with l `  unreachable` ) { ^ @ ?( Vec String ) { F } } {}
        } {
            : i what ( __tn_line m f l k t )
            ? < what 0 { ^ @ ?( Vec String ) { F } } {}
            ( vec_set [b] gone k T )
            ? == what 1 { = done k } {}
        }
        = k + k 1
    }
    ? | < done 0 < . t val_line 0 { ^ @ ?( Vec String ) { F } } {}
    : LlInsert h ( ll_insertvalue ( string_data ( vec_at [String] ls done ) ) )
    : String hty ( __tn_handle_ty ( vec_at [String] ls done ) )
    ? | ! ( __tn_one_owner m t hty ) ! ( __tn_nowhere_else f ls gone t ) { ^ @ ?( Vec String ) { F } } {}
    : ( Vec String ) out ( vec_new [String] )
    = k 0
    ~ < k ( vec_len [String] ls ) {
        ? == k . t val_line {
            : String o ( string_from `  call void @__tv.let_go(` )
            ( string_push_str o ( string_data . t val_ty ) )
            ( string_push_str o ` ` )
            ( string_push_str o ( string_data . t val ) )
            ( string_push_str o `)` )
            ( vec_push [String] out o )
        } {
            ? == k done {
                : String o ( string_from `  ` )
                ( string_push_str o ( string_data . h res ) )
                ( string_push_str o ` = call ` )
                ( string_push_str o ( string_data hty ) )
                ( string_push_str o ` @__tv.take_out()` )
                ( vec_push [String] out o )
            } { ? ! ( vec_at [b] gone k ) { ( vec_push [String] out ( string_clone ( vec_at [String] ls k ) ) ) } {} }
        }
        = k + k 1
    }
    // (kept in a slot while a destructor runs that may stop, it is handed back out of there)
    : String kept ( __tn_kept f out . h res )
    ? && > ( string_len kept ) 0 ! ( ll_fn_has f `.zkept` ) {
        : String back ( string_from `  ret ` )
        ( string_push_str back ( string_data hty ) )
        ( string_push_str back ` ` )
        ( string_push_str back ( string_data . h res ) )
        : ( Vec String ) o2 ( vec_new [String] )
        = k 0
        ~ < k ( vec_len [String] out ) {
            : String l ( vec_at [String] out k )
            ? ! ( string_eq l back ) { ( vec_push [String] o2 ( string_clone l ) ) } {
                : String ld ( string_from `  ` )
                ( string_push_str ld ( string_data . h res ) )
                ( string_push_str ld `.zkept = load ` )
                ( string_push_str ld ( string_data hty ) )
                ( string_push_str ld `, ptr ` )
                ( string_push_str ld ( string_data kept ) )
                ( vec_push [String] o2 ld )
                ( string_push_str back `.zkept` )
                ( vec_push [String] o2 ( string_clone back ) )
            }
            = k + k 1
        }
        ^ @ ?( Vec String ) { T o2 }
    } {}
    ^ @ ?( Vec String ) { T out }
}

// The slot that %h is put in, where it is given nothing else, and named but for that by the panic
// journal alone; empty where there is none.
@ __tn_kept LlFn f ( Vec String ) ls String h → String {
    : ~ String sl ( string_new )
    : ~ i k 0
    ~ < k ( vec_len [String] ls ) {
        : LlStore st ( ll_parse_store ( string_data ( vec_at [String] ls k ) ) )
        ? && == . st status 1 ( string_eq . st val h ) { = sl ( string_clone . st ptr ) } {}
        = k + k 1
    }
    ? ! ( ll_is_reg ( string_data sl ) ) { ^ ( string_new ) } {}
    : ~ i made 0
    : ~ i puts 0
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) bl . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] bl ) {
            : String l ( vec_at [String] bl j )
            ? ( ll_has_reg_tok ( string_data l ) ( string_data sl ) ) {
                : LlStore st ( ll_parse_store ( string_data l ) )
                ? && == . st status 1 ( string_eq . st val h ) { = puts + puts 1 } {
                    ? == . ( ll_parse_alloca ( string_data l ) ) status 1 { = made + made 1 } {
                        ? ! | ( string_starts_with l `  call void @nurl_journal_push_drop2(` ) ( string_starts_with l `  call void @nurl_journal_forget_slot(` ) { ^ ( string_new ) } {}
                    }
                }
            } {}
            = j + j 1
        }
        = b + b 1
    }
    ^ ? && == made 1 == puts 1 sl ( string_new )
}

// %H where `l` is `  %h = insertvalue %H zeroinitializer, i8* %b, 0`; empty for any other line.
@ __tn_handle_ty String l → String {
    : i at ( nurl_str_find ( string_data l ) ` = insertvalue %` )
    : i z ( nurl_str_find ( string_data l ) ` zeroinitializer, i8* %` )
    ? | | < at 0 < z at ! ( string_ends_with l `, 0` ) { ^ ( string_new ) } {}
    ^ ( string_substr l + at 15 - z + at 15 )
}

// Line `l`, the `k`-th, which names the block: 1 where it makes the handle, 0 for another that is as
// nurlc writes it, -1 for any other.
@ __tn_line LlMod m LlFn f String l i k inout TnBlock t → i {
    : s lp ( string_data l )
    : LlStore st ( ll_parse_store lp )
    ? == . st status 1 {
        : i held ( ll_map_get . t at ( string_data . st val ) )
        // (its address, in a slot of the function's that is given nothing else)
        ? >= held 0 {
            ? | != held 0 ! ( __tn_only_slot f . st ptr ) { ^ -1 } {}
            ( ll_map_set . t slot ( string_data . st ptr ) 0 )
            ^ 0
        } {}
        : i to ( ll_map_get . t at ( string_data . st ptr ) )
        ? < to 1 { ^ -1 } {}
        // (a count, a constant, given once)
        ? ( nc_is . st ty `i64` ) {
            : String key ( __tn_num - to 1 . st val )
            ? | ( __tn_given t - to 1 ) ( ll_is_reg ( string_data . st val ) ) { ^ -1 } {}
            ( ll_map_set . t nums ( string_data key ) 1 )
            ^ 0
        } {}
        ? | >= . t val_line 0 ! ( ll_is_reg ( string_data . st val ) ) { ^ -1 } {}
        = . t val_line k
        = . t val ( string_clone . st val )
        = . t val_ty ( string_clone . st ty )
        = . t val_at - to 1
        ^ 0
    } {}
    : LlLoad ld ( ll_parse_load lp )
    ? == . ld status 1 {
        ? ! ( ll_map_has . t slot ( string_data . ld ptr ) ) { ^ -1 } {}
        ( ll_map_set . t at ( string_data . ld reg ) 0 )
        ^ 0
    } {}
    : String r ( ll_first_word lp )
    ? >= ( nurl_str_find lp ` = bitcast ` ) 0 {
        : i to ( nurl_str_find lp ` to ` )
        ? < to 0 { ^ -1 } {}
        : String from ( ll_last_word ( string_data ( string_substr l 0 to ) ) )
        ? != 0 ( ll_map_get . t at ( string_data from ) ) { ^ -1 } {}
        ( ll_map_set . t at ( string_data r ) 0 )
        ^ 0
    } {}
    : i gp ( nurl_str_find lp ` = getelementptr ` )
    ? >= gp 0 {
        : ( Slice u ) sl ( slice_of_str lp )
        : ( Vec String ) ps ( ll_split_top sl + gp 17 ( slice_len [u] sl ) )
        ? | != 4 ( vec_len [String] ps ) ! ( nc_is ( string_trim ( vec_at [String] ps 2 ) ) `i32 0` ) { ^ -1 } {}
        : String ty ( string_trim ( vec_at [String] ps 0 ) )
        ? && > ( string_len . t ty ) 0 ! ( string_eq ty . t ty ) { ^ -1 } {}
        = . t ty ty
        : String from ( ll_last_word ( string_data ( string_trim ( vec_at [String] ps 1 ) ) ) )
        : String no ( string_trim ( vec_at [String] ps 3 ) )
        ? | != 0 ( ll_map_get . t at ( string_data from ) ) ! ( string_starts_with no `i32 ` ) { ^ -1 } {}
        : i n ( _tv_parse_uint ( string_data ( string_substr no 4 - ( string_len no ) 4 ) ) )
        ? < n 0 { ^ -1 } {}
        ( ll_map_set . t at ( string_data r ) + n 1 )
        ^ 0
    } {}
    ? > ( string_len ( __tn_handle_ty l ) ) 0 {
        : LlInsert h ( ll_insertvalue lp )
        : i cm ( nurl_str_find lp `, i8* %` )
        : String from ( string_substr l + cm 6 - - ( string_len l ) + cm 6 3 )
        ^ ? == 0 ( ll_map_get . t at ( string_data from ) ) 1 -1
    } {}
    // (all of it set to zero, before anything is put in)
    : LlCall c ( ll_parse_call lp )
    ? | ! . c is_call ! ( nc_is . c callee `@llvm.memset.p0.i64` ) { ^ -1 } {}
    ? | | != 4 ( vec_len [String] . c raw_args ) >= . t val_line 0 > ( map_len [String i] . t nums ) 0 { ^ -1 } {}
    : String to ( ll_last_word ( string_data ( string_trim ( vec_at [String] . c raw_args 0 ) ) ) )
    ? | != 0 ( ll_map_get . t at ( string_data to ) ) ! ( nc_is ( string_trim ( vec_at [String] . c raw_args 1 ) ) `i8 0` ) { ^ -1 } {}
    ? ! ( string_eq . t size ( ll_last_word ( string_data ( string_trim ( vec_at [String] . c raw_args 2 ) ) ) ) ) { ^ -1 } {}
    = . t zeroed T
    ^ 0
}

@ __tn_num i field String v → String {
    : String o ( string_new )
    ( string_push_int o field )
    ( string_push_str o `=` )
    ( string_push_str o ( string_data v ) )
    ^ o
}

// Was a number put in field `at` before?
@ __tn_given TnBlock t i at → b {
    : String head ( __tn_num at ( string_new ) )
    : ( Vec String ) ks ( map_keys [String i] . t nums )
    : ~ i k 0
    ~ < k ( vec_len [String] ks ) { ? ( string_starts_with ( vec_at [String] ks k ) ( string_data head ) ) { ^ T } {} = k + k 1 }
    ^ F
}

// Is `p` a slot of the function that is stored in once, and else only read?
@ __tn_only_slot LlFn f String p → b {
    : ~ b made F
    : ~ i puts 0
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : s l ( string_data ( vec_at [String] ls j ) )
            ? ( ll_has_reg_tok l ( string_data p ) ) {
                : LlStore st ( ll_parse_store l )
                : LlLoad ld ( ll_parse_load l )
                : LlAlloca pa ( ll_parse_alloca l )
                ? && == . st status 1 && ( string_eq . st ptr p ) ! ( string_eq . st val p ) { = puts + puts 1 } {
                    ? && == . pa status 1 ( string_eq . pa reg p ) { = made T } {
                        ? ! && == . ld status 1 ( string_eq . ld ptr p ) { ^ F } {}
                    }
                }
            } {}
            = j + j 1
        }
        = b + b 1
    }
    ^ && made == puts 1
}

// Is what was read a block of one owner, with the value where the handle `%H`'s destructor takes it?
@ __tn_one_owner LlMod m TnBlock t String hty → b {
    // the block's type and the handle's: of one kind, and of one type of value
    : ~ s bk ``
    : ~ s want ``
    : ~ i cut 0
    ? ( string_starts_with hty `%Shared__` ) { = bk `%RcBox__` = want `1` = cut 9 } {}
    ? ( string_starts_with hty `%Arc__` ) { = bk `%ArcImpl__` = want `11` = cut 6 } {}
    ? ( string_starts_with hty `%Rc__` ) { = bk `%RcImpl__` = want `110` = cut 5 } {}
    ? == cut 0 { ^ F } {}
    : String bty ( string_from bk )
    ( string_push_str bty ( string_data ( string_substr hty cut - ( string_len hty ) cut ) ) )
    ? ! ( string_eq bty . t ty ) { ^ F } {}
    : i ti ( ll_map_get . m type_idx ( string_data bty ) )
    ? < ti 0 { ^ F } {}
    : String body ( string_trim ( vec_at [String] . m type_body ti ) )
    ? | ! ( string_starts_with body `{` ) ! ( string_ends_with body `}` ) { ^ F } {}
    : ( Vec String ) fs ( ll_split_top ( slice_of_str ( string_data body ) ) 1 - ( string_len body ) 1 )
    : ( Slice u ) w ( slice_of_str want )
    : i nw ( slice_len [u] w )
    ? | != + nw 1 ( vec_len [String] fs ) != . t val_at nw { ^ F } {}
    // (nor a number put over the value)
    ? ( __tn_given t nw ) { ^ F } {}
    ? ! ( string_eq . t val_ty ( string_trim ( vec_at [String] fs nw ) ) ) { ^ F } {}
    : ~ i k 0
    ~ < k nw {
        ? ! ( nc_is ( string_trim ( vec_at [String] fs k ) ) `i64` ) { ^ F } {}
        : b one == 49 ( slice_byte w k )
        : b put ( ll_map_has . t nums ( string_data ( __tn_num k ( string_from ? one `1` `0` ) ) ) )
        // (a count of 0 may be what the block was set to)
        ? ! | put && ! one && . t zeroed ! ( __tn_given t k ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

// Are the block's size that of its type, and its address and its slots named by no line but those read?
@ __tn_nowhere_else LlFn f ( Vec String ) ls ( Vec b ) gone TnBlock t → b {
    // `%n = ptrtoint %T* %g to i64`, `%g = getelementptr %T, %T* null, i64 1`
    : ~ String g ( string_new )
    : ~ i k 0
    ~ < k ( vec_len [String] ls ) {
        : String l ( vec_at [String] ls k )
        : s lp ( string_data l )
        ? ( string_eq ( ll_first_word lp ) . t size ) {
            : String head ( string_clone . t size )
            ( string_push_str head ` = ptrtoint ` )
            ( string_push_str head ( string_data . t ty ) )
            ( string_push_str head `* %` )
            : i at ( nurl_str_find lp ( string_data head ) )
            ? | < at 0 ! ( string_ends_with l ` to i64` ) { ^ F } {}
            : i p - + at ( string_len head ) 1
            = g ( string_substr l p - - ( string_len l ) p 7 )
        } {}
        = k + k 1
    }
    ? == 0 ( string_len g ) { ^ F } {}
    : String want ( string_from `  ` )
    ( string_push_str want ( string_data g ) )
    ( string_push_str want ` = getelementptr ` )
    ( string_push_str want ( string_data . t ty ) )
    ( string_push_str want `, ` )
    ( string_push_str want ( string_data . t ty ) )
    ( string_push_str want `* null, i64 1` )
    : ~ b sized F
    = k 0
    ~ < k ( vec_len [String] ls ) { ? ( string_eq want ( vec_at [String] ls k ) ) { = sized T } {} = k + k 1 }
    ? ! sized { ^ F } {}
    // (no line of the function but those read, and the slots' own)
    : ~ i read 0
    = k 0
    ~ < k ( vec_len [b] gone ) { ? ( vec_at [b] gone k ) { = read + read 1 } {} = k + k 1 }
    : ~ i all 0
    : ~ i slots 0
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) bl . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] bl ) {
            : s l ( string_data ( vec_at [String] bl j ) )
            ? | ( ll_names_one l . t at ) ( ll_names_one l . t slot ) {
                ? && == . ( ll_parse_alloca l ) status 1 ( ll_map_has . t slot ( string_data ( ll_first_word l ) ) ) { = slots + slots 1 } { = all + all 1 }
            } {}
            = j + j 1
        }
        = b + b 1
    }
    ^ && == all read == slots ( map_len [String i] . t slot )
}
