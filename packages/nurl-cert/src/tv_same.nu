// tv_same.nu — two addresses that are the same one, for the drop validator (tv.nu)
//
// A value moved out of a binding under another name leaves the binding's flag to a comparison:
//
//     %o = extractvalue T %whole, 0          what the binding %b holds
//     %v = extractvalue T %part, 0           what was moved
//     %n = icmp ne i8* %o, %v
//     %k = and i1 %flag, %n                  the binding owns still, unless it was that
//     store i1 %k, i1* %flag
//
// Where both are read out of what one value was, on every run, the answer is known, and with it the
// flag. What each slot holds is followed over all paths as the text of how it was made: a register's
// name, `x(…,1)` for a member of it, `i(…)` for a value made of a pointer alone. Two texts that are the
// same stand for the same value, as a text that names a register is forgotten where a run comes to that
// register's line again (AGORA-2199).
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/hashmap.nu`
$ `util.nu`
$ `llvm_ir.nu`

// The slots followed, and what a function's lines are.
: TsFn {
    ( Vec LlBlock ) blocks
    ( Vec ( Vec i ) ) succs
    ( HashMap String i ) slot_ix
    // a field's address: its slot, and its number
    ( HashMap String i ) field_ix
    ( Vec i ) field_slot
    ( Vec String ) field_no
}

// The registers of `f` that hold an answer known so: `known` learns 0 or 1 for each. Did it learn any?
@ ts_same ( Vec LlBlock ) blocks ( Vec ( Vec i ) ) succs inout ( HashMap String i ) known → b {
    ? ! ( __ts_asks blocks ) { ^ F } {}
    : TsFn g ( __ts_read blocks succs )
    : i ns ( map_len [String i] . g slot_ix )
    ? | == ns 0 > ns 400 { ^ F } {}
    : i nb ( vec_len [LlBlock] blocks )
    // what each slot holds where each block begins; `` for what is not known
    : ( Vec ( Vec String ) ) held ( vec_new [( Vec String )] )
    : ( Vec b ) met ( vec_new [b] )
    : ~ i b 0
    ~ < b nb { ( vec_push [( Vec String )] held ( __ts_nothing ns ) ) ( vec_push [b] met == b 0 ) = b + b 1 }
    // (every block is gone through until nothing changes: what is read last is then so for all paths)
    : ( Vec i ) from ( __ts_from succs nb )
    : ~ b more T
    : ~ i round 0
    ~ more {
        = more F
        = round + round 1
        ? > round 60 { ^ F } {}
        = b 0
        ~ < b nb {
            ? ( vec_at [b] met b ) {
                : ~ ( HashMap String i ) at ( map_new [String i] )
                : ~ ( Vec String ) txt ( vec_new [String] )
                : ~ ( Vec String ) st ( __ts_seed g held from b at txt )
                ( __ts_through g b st at txt )
                : ( Vec i ) ss ( vec_at [( Vec i )] succs b )
                : ~ i k 0
                ~ < k ( vec_len [i] ss ) {
                    : i x ( vec_at [i] ss k )
                    ? ! ( vec_at [b] met x ) {
                        ( vec_set [b] met x T )
                        ( vec_set [( Vec String )] held x ( vec_clone [String] st ) )
                        = more T
                    } {
                        : ~ b changed F
                        : ~ ( Vec String ) hx ( vec_clone [String] ( vec_at [( Vec String )] held x ) )
                        : ~ i q 0
                        ~ < q ns {
                            ? && > ( string_len ( vec_at [String] hx q ) ) 0 ! ( string_eq ( vec_at [String] hx q ) ( vec_at [String] st q ) ) {
                                ( vec_set [String] hx q ( string_new ) )
                                = changed T
                            } {}
                            = q + q 1
                        }
                        ? changed { ( vec_set [( Vec String )] held x hx ) = more T } {}
                    }
                    = k + k 1
                }
            } {}
            = b + b 1
        }
    }
    // (…and then the comparisons)
    : ~ b any F
    = b 0
    ~ < b nb {
        ? && ( vec_at [b] met b ) ( __ts_compares . ( vec_at [LlBlock] blocks b ) lines ) {
            : ~ ( HashMap String i ) at ( map_new [String i] )
            : ~ ( Vec String ) txt ( vec_new [String] )
            : ~ ( Vec String ) st ( __ts_seed g held from b at txt )
            ( __ts_through g b st at txt )
            : ( Vec String ) ls . ( vec_at [LlBlock] blocks b ) lines
            : ~ i j 0
            ~ < j ( vec_len [String] ls ) {
                : i v ( __ts_answer ( vec_at [String] ls j ) at txt )
                ? >= v 0 { ( ll_map_set known ( string_data ( ll_first_word ( string_data ( vec_at [String] ls j ) ) ) ) v ) = any T } {}
                = j + j 1
            }
        } {}
        = b + b 1
    }
    ^ any
}

@ __ts_nothing i n → ( Vec String ) {
    : ( Vec String ) o ( vec_new [String] )
    : ~ i k 0
    ~ < k n { ( vec_push [String] o ( string_new ) ) = k + k 1 }
    ^ o
}

@ __ts_compares ( Vec String ) ls → b {
    : ~ i j 0
    ~ < j ( vec_len [String] ls ) {
        ? | ( string_contains ( vec_at [String] ls j ) ` = icmp ne i8* %` ) ( string_contains ( vec_at [String] ls j ) ` = icmp eq i8* %` ) { ^ T } {}
        = j + j 1
    }
    ^ F
}

@ __ts_asks ( Vec LlBlock ) blocks → b {
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] blocks ) { ? ( __ts_compares . ( vec_at [LlBlock] blocks b ) lines ) { ^ T } {} = b + b 1 }
    ^ F
}

// The one block that each is come to from; -1 for the first, and where there are more.
@ __ts_from ( Vec ( Vec i ) ) succs i nb → ( Vec i ) {
    : ( Vec i ) from ( vec_new [i] )
    : ~ i b 0
    ~ < b nb { ( vec_push [i] from -2 ) = b + b 1 }
    ( vec_set [i] from 0 -1 )
    = b 0
    ~ < b nb {
        : ( Vec i ) ss ( vec_at [( Vec i )] succs b )
        : ~ i k 0
        ~ < k ( vec_len [i] ss ) { : i x ( vec_at [i] ss k ) ( vec_set [i] from x ? == -2 ( vec_at [i] from x ) b -1 ) = k + k 1 }
        = b + b 1
    }
    ^ from
}

// The slots of the frame that are stored whole, read whole or by a field, and released, and named in no
// other way; and the addresses of their fields.
@ __ts_read ( Vec LlBlock ) blocks ( Vec ( Vec i ) ) succs → TsFn {
    : ~ ( HashMap String i ) all ( map_new [String i] )
    : ~ ( HashMap String i ) fld ( map_new [String i] )
    : ~ ( Vec String ) fof ( vec_new [String] )
    : ~ ( Vec String ) fno ( vec_new [String] )
    : ~ i pass 0
    : ~ ( HashMap String i ) bad ( map_new [String i] )
    ~ < pass 3 {
        : ~ i b 0
        ~ < b ( vec_len [LlBlock] blocks ) {
            : ( Vec String ) ls . ( vec_at [LlBlock] blocks b ) lines
            : ~ i j 0
            ~ < j ( vec_len [String] ls ) {
                : s l ( string_data ( vec_at [String] ls j ) )
                ? == pass 0 {
                    : LlAlloca pa ( ll_parse_alloca l )
                    ? && == . pa status 1 ! ( nc_is . pa ty `i1` ) { ( ll_map_set all ( string_data . pa reg ) 1 ) } {}
                } {}
                ? && == pass 1 >= ( nurl_str_find l ` = getelementptr ` ) 0 {
                    : String base ( __ts_field l )
                    ? && > ( string_len base ) 0 ( ll_map_has all ( string_data base ) ) {
                        ( ll_map_set fld ( string_data ( ll_first_word l ) ) ( vec_len [String] fof ) )
                        ( vec_push [String] fof base )
                        ( vec_push [String] fno ( ll_last_word l ) )
                    } {}
                } {}
                ? == pass 2 { ( __ts_named l all fld fof bad ) } {}
                = j + j 1
            }
            = b + b 1
        }
        = pass + pass 1
    }
    : ( HashMap String i ) slot_ix ( map_new [String i] )
    : ( Vec String ) ks ( map_keys [String i] all )
    : ~ i k 0
    ~ < k ( vec_len [String] ks ) {
        : s x ( string_data ( vec_at [String] ks k ) )
        ? ! ( ll_map_has bad x ) { ( ll_map_set slot_ix x ( map_len [String i] slot_ix ) ) } {}
        = k + k 1
    }
    : ( HashMap String i ) field_ix ( map_new [String i] )
    : ( Vec i ) field_slot ( vec_new [i] )
    : ( Vec String ) field_no ( vec_new [String] )
    : ( Vec String ) fk ( map_keys [String i] fld )
    = k 0
    ~ < k ( vec_len [String] fk ) {
        : i at ( ll_map_get fld ( string_data ( vec_at [String] fk k ) ) )
        : i si ( ll_map_get slot_ix ( string_data ( vec_at [String] fof at ) ) )
        ? >= si 0 {
            ( ll_map_set field_ix ( string_data ( vec_at [String] fk k ) ) ( vec_len [i] field_slot ) )
            ( vec_push [i] field_slot si )
            ( vec_push [String] field_no ( string_clone ( vec_at [String] fno at ) ) )
        } {}
        = k + k 1
    }
    ^ @ TsFn { ( vec_clone [LlBlock] blocks ) ( vec_clone [( Vec i )] succs ) slot_ix field_ix field_slot field_no }
}

// %b where `l` is `  %r = getelementptr T, ptr %b, i32 0, i32 <n>`; empty for any other line.
@ __ts_field s l → String {
    : i at ( nurl_str_find l ` = getelementptr ` )
    ? < at 0 { ^ ( string_new ) } {}
    : ( Slice u ) t ( slice_of_str l )
    : ( Vec String ) ps ( ll_split_top t + at 17 ( slice_len [u] t ) )
    ? != 4 ( vec_len [String] ps ) { ^ ( string_new ) } {}
    ? ! ( nc_is ( string_trim ( vec_at [String] ps 2 ) ) `i32 0` ) { ^ ( string_new ) } {}
    : String n ( string_trim ( vec_at [String] ps 3 ) )
    ? | ! ( string_starts_with n `i32 ` ) ( string_contains n `%` ) { ^ ( string_new ) } {}
    ^ ( ll_last_word ( string_data ( string_trim ( vec_at [String] ps 1 ) ) ) )
}

// Line `l`: each slot that it names in another way than those is `bad`.
@ __ts_named s l ( HashMap String i ) all ( HashMap String i ) fld ( Vec String ) fof inout ( HashMap String i ) bad → v {
    : ( Slice u ) t ( slice_of_str l )
    : i n ( slice_len [u] t )
    : LlStore st ( ll_parse_store l )
    : LlLoad ld ( ll_parse_load l )
    : b released | | != 0 ( nurl_str_starts l `  call void @__dropif_` ) != 0 ( nurl_str_starts l `  call void @nurl_journal_push_drop2(ptr %` ) != 0 ( nurl_str_starts l `  call void @nurl_journal_forget_slot(ptr %` )
    : b makes | == . ( ll_parse_alloca l ) status 1 > ( string_len ( __ts_field l ) ) 0
    : ~ i seen 0
    : ~ i k 0
    ~ < k n {
        ? != 37 ( slice_byte t k ) { = k + k 1 } {
            : ~ i z + k 1
            ~ && < z n ( ll_is_id_ch ( slice_byte t z ) ) { = z + z 1 }
            : String r ( ll_cut t k - z k )
            : s rs ( string_data r )
            : i fi ( ll_map_get fld rs )
            ? | ( ll_map_has all rs ) >= fi 0 {
                = seen + seen 1
                : b whole < fi 0
                : b fine | | && == . ld status 1 ( nc_is . ld ptr rs ) && && whole == . st status 1 && ( nc_is . st ptr rs ) ! ( nc_is . st val rs ) | makes && released whole
                ? ! fine { ( ll_map_set bad ( string_data ? whole r ( vec_at [String] fof ? < fi 0 0 fi ) ) 1 ) } {}
            } {}
            = k z
        }
    }
    // (a call that names two of them, or one twice, is no plain release)
    ? && released > seen 2 { ( ll_map_set bad ( string_data ( ll_last_word l ) ) 1 ) } {}
}

// The text of register or constant `w`.
@ __ts_text String w ( HashMap String i ) at ( Vec String ) txt → String {
    : i i ( ll_map_get at ( string_data w ) )
    ^ ? < i 0 ( string_clone w ) ( string_clone ( vec_at [String] txt i ) )
}

@ __ts_member String of String no → String {
    // (a member of a value made of it alone)
    : String made ( string_from `i` )
    ( string_push_str made ( string_data no ) )
    ( string_push_str made `(` )
    ? ( string_starts_with of ( string_data made ) ) { ^ ( string_substr of ( string_len made ) - - ( string_len of ) ( string_len made ) 1 ) } {}
    : String o ( string_from `x(` )
    ( string_push_str o ( string_data of ) )
    ( string_push_str o `,` )
    ( string_push_str o ( string_data no ) )
    ( string_push_str o `)` )
    ^ o
}

// What the slots hold past block `b`, and the texts of its registers (`at`, `txt`: with what is told
// of the ways to it before).
@ __ts_through TsFn g i b inout ( Vec String ) st inout ( HashMap String i ) at inout ( Vec String ) txt → v {
    : ( Vec String ) ls . ( vec_at [LlBlock] . g blocks b ) lines
    : ~ i j 0
    ~ < j ( vec_len [String] ls ) {
        : String l ( vec_at [String] ls j )
        : s lp ( string_data l )
        ? && ( string_starts_with l `  %` ) >= ( nurl_str_find lp ` = ` ) 0 {
            : String r ( ll_first_word lp )
            // (this register's line is come to again: what was told by its name before is gone)
            : ~ i q 0
            ~ < q ( vec_len [String] st ) {
                ? ( ll_has_reg_tok ( string_data ( vec_at [String] st q ) ) ( string_data r ) ) { ( vec_set [String] st q ( string_new ) ) } {}
                = q + q 1
            }
            = q 0
            ~ < q ( vec_len [String] txt ) {
                ? ( ll_has_reg_tok ( string_data ( vec_at [String] txt q ) ) ( string_data r ) ) { ( vec_set [String] txt q ( string_from `?` ) ) } {}
                = q + q 1
            }
            : String made ( __ts_made g l st at txt )
            ( ll_map_set at ( string_data r ) ( vec_len [String] txt ) )
            ( vec_push [String] txt ? > ( string_len made ) 0 made r )
        } {
            : LlStore s0 ( ll_parse_store lp )
            ? == . s0 status 1 {
                : i si ( ll_map_get . g slot_ix ( string_data . s0 ptr ) )
                ? >= si 0 { ( vec_set [String] st si ? ( ll_is_reg ( string_data . s0 val ) ) ( __ts_text . s0 val at txt ) ( string_new ) ) } {}
            } {
                // (a slot released holds nothing that is told)
                ? ( string_starts_with l `  call void @__dropif_` ) {
                    : LlCall c ( ll_parse_call lp )
                    ? == 2 ( vec_len [String] . c raw_args ) {
                        : i si ( ll_map_get . g slot_ix ( string_data ( ll_last_word ( string_data ( string_trim ( vec_at [String] . c raw_args 1 ) ) ) ) ) )
                        ? >= si 0 { ( vec_set [String] st si ( string_new ) ) } {}
                    } {}
                } {}
            }
        }
        = j + j 1
    }
}

// The text of what line `l` makes; empty where only its register's name says it.
@ __ts_made TsFn g String l ( Vec String ) st ( HashMap String i ) at ( Vec String ) txt → String {
    : s lp ( string_data l )
    : LlLoad ld ( ll_parse_load lp )
    ? == . ld status 1 {
        : i si ( ll_map_get . g slot_ix ( string_data . ld ptr ) )
        ? >= si 0 { ^ ( string_clone ( vec_at [String] st si ) ) } {}
        : i fi ( ll_map_get . g field_ix ( string_data . ld ptr ) )
        ? < fi 0 { ^ ( string_new ) } {}
        : String whole ( vec_at [String] st ( vec_at [i] . g field_slot fi ) )
        ^ ? == 0 ( string_len whole ) ( string_new ) ( __ts_member ( string_clone whole ) ( string_clone ( vec_at [String] . g field_no fi ) ) )
    } {}
    : ( Slice u ) t ( slice_of_str lp )
    : i n ( slice_len [u] t )
    : i eq ( nurl_str_find lp ` = ` )
    : i p + eq 3
    ? ( ll_at t p `extractvalue ` ) {
        : ( Vec String ) ps ( ll_split_top t + p 13 n )
        : ~ String o ( __ts_text ( ll_last_word ( string_data ( string_trim ( vec_at [String] ps 0 ) ) ) ) at txt )
        : ~ i k 1
        ~ < k ( vec_len [String] ps ) { = o ( __ts_member o ( string_trim ( vec_at [String] ps k ) ) ) = k + k 1 }
        ^ o
    } {}
    ? && ( ll_at t p `insertvalue ` ) ( string_contains l ` zeroinitializer, i8* %` ) {
        : ( Vec String ) ps ( ll_split_top t + p 12 n )
        ? != 3 ( vec_len [String] ps ) { ^ ( string_new ) } {}
        : String o ( string_from `i` )
        ( string_push_str o ( string_data ( string_trim ( vec_at [String] ps 2 ) ) ) )
        ( string_push_str o `(` )
        ( string_push_str o ( string_data ( __ts_text ( ll_last_word ( string_data ( vec_at [String] ps 1 ) ) ) at txt ) ) )
        ( string_push_str o `)` )
        ^ o
    } {}
    ? ( ll_at t p `select i1 %` ) {
        : ( Vec String ) ps ( ll_split_top t + p 7 n )
        ? != 3 ( vec_len [String] ps ) { ^ ( string_new ) } {}
        : i v ( __ts_told ( __ts_text ( ll_last_word ( string_data ( vec_at [String] ps 0 ) ) ) at txt ) at )
        ? < v 0 { ^ ( string_new ) } {}
        ^ ( __ts_text ( ll_last_word ( string_data ( string_trim ( vec_at [String] ps ? == v 1 1 2 ) ) ) ) at txt )
    } {}
    ^ ( string_new )
}

// Whether the `i1` of this text is told, by the way a run came here: 0 or 1, -1 where it is not.
@ __ts_told String x ( HashMap String i ) at → i {
    : String k ( string_from `=1 ` )
    ( string_push_str k ( string_data x ) )
    ? ( ll_map_has at ( string_data k ) ) { ^ 1 } {}
    : String z ( string_from `=0 ` )
    ( string_push_str z ( string_data x ) )
    ^ ? ( ll_map_has at ( string_data z ) ) 0 -1
}

// What the slots hold where block `b` begins, and in `at` and `txt` what the one way there told, from
// at most twelve blocks above on: the texts of the registers made on it, and `=1 <text>` or `=0 <text>`
// for a question whether a member of a value is 1 or 0. (Such a way comes to each block once, so no
// register on it has two values; and what a text names of before is forgotten at its line.)
@ __ts_seed TsFn g ( Vec ( Vec String ) ) held ( Vec i ) from i b inout ( HashMap String i ) at inout ( Vec String ) txt → ( Vec String ) {
    : ( Vec i ) way ( vec_new [i] )
    : ~ i x b
    ~ && < ( vec_len [i] way ) 12 >= ( vec_at [i] from x ) 0 {
        = x ( vec_at [i] from x )
        // (come round to where it began: a loop no run enters)
        ? | == x b ( __ts_has way x ) { ^ ( __ts_nothing ( map_len [String i] . g slot_ix ) ) } {}
        ( vec_push [i] way x )
    }
    : i n ( vec_len [i] way )
    ? == n 0 { ^ ( vec_clone [String] ( vec_at [( Vec String )] held b ) ) } {}
    ( vec_push [String] txt ( string_from `?` ) )
    : ~ ( Vec String ) st ( vec_clone [String] ( vec_at [( Vec String )] held ( vec_at [i] way - n 1 ) ) )
    : ~ i k - n 1
    ~ >= k 0 {
        : i u ( vec_at [i] way k )
        ( __ts_through g u st at txt )
        : i to ? == k 0 b ( vec_at [i] way ? > k 0 - k 1 0 )
        : ( Vec i ) ss ( vec_at [( Vec i )] . g succs u )
        : ( Vec String ) ls . ( vec_at [LlBlock] . g blocks u ) lines
        : LlBrCond bc ( ll_br_cond ( string_data ( vec_at [String] ls - ( vec_len [String] ls ) 1 ) ) )
        ? && . bc ok == 2 ( vec_len [i] ss ) {
            : String q ( __ts_line_of ls . bc cond )
            : i eq ( nurl_str_find ( string_data q ) ` = icmp eq i1 %` )
            : b one ( string_ends_with q `, 1` )
            ? && >= eq 0 | one ( string_ends_with q `, 0` ) {
                : String tx ( __ts_text ( string_substr q + eq 14 - - ( string_len q ) + eq 14 3 ) at txt )
                : b yes == ( vec_at [i] ss 0 ) to
                ? && ! ( string_contains tx `?` ) ! ( __ts_made_below g way k b tx ) {
                    : String key ( string_from ? == one yes `=1 ` `=0 ` )
                    ( string_push_str key ( string_data tx ) )
                    ( ll_map_set at ( string_data key ) 0 )
                } {}
            } {}
        } {}
        = k - k 1
    }
    ^ st
}

@ __ts_has ( Vec i ) v i x → b {
    : ~ i k 0
    ~ < k ( vec_len [i] v ) { ? == x ( vec_at [i] v k ) { ^ T } {} = k + k 1 }
    ^ F
}

@ __ts_line_of ( Vec String ) ls String r → String {
    : ~ i j 0
    ~ < j ( vec_len [String] ls ) {
        : String l ( vec_at [String] ls j )
        ? && ( string_starts_with l `  %` ) ( string_eq ( ll_first_word ( string_data l ) ) r ) { ^ ( string_clone l ) } {}
        = j + j 1
    }
    ^ ( string_new )
}

// Has a block of `way` past its `k`-th, or `b`, the line of a register that `x` names?
@ __ts_made_below TsFn g ( Vec i ) way i k i b String x → b {
    : ~ i w -1
    ~ < w k {
        : ( Vec String ) ls . ( vec_at [LlBlock] . g blocks ? < w 0 b ( vec_at [i] way ? < w 0 0 w ) ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : String l ( vec_at [String] ls j )
            ? && ( string_starts_with l `  %` ) ( ll_has_reg_tok ( string_data x ) ( string_data ( ll_first_word ( string_data l ) ) ) ) { ^ T } {}
            = j + j 1
        }
        = w + w 1
    }
    ^ F
}

// The answer of `  %r = icmp ne|eq i8* %a, %b` where the two have one text; -1 for any other line.
@ __ts_answer String l ( HashMap String i ) at ( Vec String ) txt → i {
    : s lp ( string_data l )
    : b ne >= ( nurl_str_find lp ` = icmp ne i8* %` ) 0
    ? ! | ne >= ( nurl_str_find lp ` = icmp eq i8* %` ) 0 { ^ -1 } {}
    : ( Slice u ) t ( slice_of_str lp )
    : ( Vec String ) ps ( ll_split_top t + ( nurl_str_find lp ` i8* ` ) 5 ( slice_len [u] t ) )
    ? != 2 ( vec_len [String] ps ) { ^ -1 } {}
    : String a ( __ts_text ( string_trim ( vec_at [String] ps 0 ) ) at txt )
    : String c ( __ts_text ( string_trim ( vec_at [String] ps 1 ) ) at txt )
    ? | ! ( string_eq a c ) ( string_contains a `?` ) { ^ -1 } {}
    ^ ? ne 0 1
}
