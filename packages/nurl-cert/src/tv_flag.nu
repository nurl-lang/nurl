// tv_flag.nu — a drop flag joined with its value, for the drop validator (tv.nu)
//
// `: T v ?? x { T a → a  F _ → ( fresh ) }` binds one arm's value or the other's, and its flag:
//
//     %v = phi T  [ %a, %arm ], [ %n, %other ], [ undef, %neither ]
//     %f = phi i1 [ %af, %arm ], [ true, %other ], [ false, %neither ]
//     store T %v, T* %slot
//     store i1 %f, i1* %flag
//
// The walk has no answer for a flag that is worked out. Yet %f is `true` on every run that comes there:
// %af is what a flag holds that was given `true` above, and no run comes from %neither, which is where
// the tag of %x is neither 1 nor 0. So the function is read again, the same in what it does:
//
//   - a flag's store is given the constant that each run stores there, where that is one: what a flag
//     holds is followed over all paths, and what `and`, `or`, `xor` and a join make of it;
//   - a branch that only an impossible tag takes is gone, and what only it leads to;
//   - and %v, where %f is `true` whichever way is taken, is read out of a slot that each way stores its
//     value in, as nurlc writes a result's: the walk follows a slot (AGORA-2177).
//
// It is asked for a function that has no answer as it stands (tv_check_fn).
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/hashmap.nu`
$ `util.nu`
$ `llvm_ir.nu`
$ `tv_core.nu`
$ `tv_own.nu`
$ `tv_same.nu`

// at most so many flags followed, and blocks
: i TF_FLAGS 200
: i TF_BLOCKS 2000

// What a flag holds: 0 or 1, TF_ANY for what is not known, TF_NONE where no path has come yet.
: i TF_ANY 2
: i TF_NONE 3

: TfFn {
    ( Vec LlBlock ) blocks
    // each block's successors that a run may go to
    ( Vec ( Vec i ) ) succs
    // each register's definition, past ` = `
    ( HashMap String i ) def_ix
    ( Vec String ) defs
    // the flags followed: slots `i1` that only loads, stores and the panic journal name
    ( HashMap String i ) flag_ix
    // the registers known to hold one constant
    ( HashMap String i ) known
}

// `f` read so; none where nothing in it is of this form. `counted`: how many calls and `if`s it has is
// told by others (the core IR's protections are found by it), so nothing is left out but the block
// behind a match's last question, which only goes on.
@ tf_norm LlFn f b counted → ?LlFn {
    ? > ( vec_len [LlBlock] . f blocks ) TF_BLOCKS { ^ @ ?LlFn { F } } {}
    : ~ TfFn g ?? ( __tf_read f ) { T x → x F → { ^ @ ?LlFn { F } } }
    ? | == 0 ( map_len [String i] . g flag_ix ) > ( map_len [String i] . g flag_ix ) TF_FLAGS { ^ @ ?LlFn { F } } {}
    // (AGORA-2199: a comparison of two addresses that are one)
    : b same ( ts_same . g blocks . g succs . g known )
    ? ! | same ( __tf_asks f ) { ^ @ ?LlFn { F } } {}
    // (what is known of a register makes a flag known, and that another register: a few rounds)
    : ~ ( Vec b ) live ( vec_new [b] )
    : ~ i round 0
    : ~ b more T
    ~ && more < round 8 {
        : i was ( map_len [String i] . g known )
        = live ( __tf_round g )
        = more != was ( map_len [String i] . g known )
        = round + round 1
    }
    : ~ i b 0
    ~ && counted < b ( vec_len [b] live ) {
        : LlBlock blk ( vec_at [LlBlock] . g blocks b )
        ? && ! ( vec_at [b] live b ) | != 1 ( vec_len [String] . blk lines ) ! ( string_starts_with . blk label `next_` ) { ^ @ ?LlFn { F } } {}
        // (and no `if` made to go one way: its branch goes to a `then_` and an `else_`)
        : LlBrCond bc ( ll_br_cond ( string_data ( vec_at [String] . blk lines - ( vec_len [String] . blk lines ) 1 ) ) )
        ? && && . bc ok == 1 ( vec_len [i] ( vec_at [( Vec i )] . g succs b ) ) | ( string_starts_with . bc t_lab `then_` ) ( string_starts_with . bc e_lab `else_` ) { ^ @ ?LlFn { F } } {}
        = b + b 1
    }
    ?? ( __tf_write f g live same ) {
        T w → {
            : LlFn w2 ? same ( __tf_no_dead ( __tf_no_clone w g ) ) w
            ^ @ ?LlFn { T ?? ( tf_returns w2 ) { T z → z F → w2 } }
        }
        F → { ^ @ ?LlFn { F } }
    }
}

// `f` with the blocks `blocks`.
@ __tf_with LlFn f ( Vec LlBlock ) blocks → LlFn {
    ^ @ LlFn { ( string_clone . f name ) ( vec_clone [String] . f params ) ( vec_clone [String] . f ptypes ) . f unread blocks ( vec_clone [String] . f slots ) }
}

// `%r = call T @__nurl_cloneif_T(i1 %c, T %v)` where %c is known to be false makes no copy: %r is %v.
@ __tf_no_clone LlFn f TfFn g → LlFn {
    : ( HashMap String i ) ix ( map_new [String i] )
    : ( Vec String ) to ( vec_new [String] )
    : ~ ( Vec LlBlock ) out ( vec_new [LlBlock] )
    : ~ i pass 0
    ~ < pass 2 {
        : ~ i b 0
        ~ < b ( vec_len [LlBlock] . f blocks ) {
            : LlBlock blk ( vec_at [LlBlock] . f blocks b )
            : ( Vec String ) ls ( vec_new [String] )
            : ~ i j 0
            ~ < j ( vec_len [String] . blk lines ) {
                : String l ( vec_at [String] . blk lines j )
                : String v ( __tf_not_cloned g l )
                ? == pass 0 {
                    ? > ( string_len v ) 0 {
                        ( ll_map_set ix ( string_data ( ll_first_word ( string_data l ) ) ) ( vec_len [String] to ) )
                        ( vec_push [String] to v )
                    } {}
                } { ? == 0 ( string_len v ) { ( vec_push [String] ls ( tow_renamed l ix to ) ) } {} }
                = j + j 1
            }
            ? == pass 1 { ( vec_push [LlBlock] out @ LlBlock { ( string_clone . blk label ) ls } ) } {}
            = b + b 1
        }
        = pass + pass 1
    }
    ^ ( __tf_with f out )
}

@ __tf_not_cloned TfFn g String l → String {
    ? ! ( string_contains l ` @__nurl_cloneif_` ) { ^ ( string_new ) } {}
    : LlCall c ( ll_parse_call ( string_data l ) )
    ? | ! . c is_call != 2 ( vec_len [String] . c raw_args ) { ^ ( string_new ) } {}
    : String a ( string_trim ( vec_at [String] . c raw_args 0 ) )
    ? ! ( string_starts_with a `i1 ` ) { ^ ( string_new ) } {}
    ? != 0 ( __tf_val g ( ll_last_word ( string_data a ) ) ) { ^ ( string_new ) } {}
    : String v ( ll_last_word ( string_data ( string_trim ( vec_at [String] . c raw_args 1 ) ) ) )
    ^ ? ( ll_is_reg ( string_data v ) ) v ( string_new )
}

// `f` without the lines that only work out a register nobody reads. (Read from the end: a line gone
// takes its registers' uses with it, and what made them stands above it, but round a loop, where it
// stays.)
@ __tf_no_dead LlFn f → LlFn {
    : ~ ( HashMap String i ) uses ( map_new [String i] )
    : i nb ( vec_len [LlBlock] . f blocks )
    : ~ i b 0
    ~ < b nb {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) { ( __tf_count uses ( vec_at [String] ls j ) 1 ) = j + j 1 }
        = b + b 1
    }
    : ( Vec LlBlock ) back ( vec_new [LlBlock] )
    = b - nb 1
    ~ >= b 0 {
        : LlBlock blk ( vec_at [LlBlock] . f blocks b )
        : ( Vec String ) kept ( vec_new [String] )
        : ~ i j - ( vec_len [String] . blk lines ) 1
        ~ >= j 0 {
            : String l ( vec_at [String] . blk lines j )
            ? && ( __tf_pure l ) == 1 ( ll_map_get uses ( string_data ( ll_first_word ( string_data l ) ) ) ) { ( __tf_count uses l -1 ) } { ( vec_push [String] kept ( string_clone l ) ) }
            = j - j 1
        }
        : ( Vec String ) ls ( vec_new [String] )
        = j - ( vec_len [String] kept ) 1
        ~ >= j 0 { ( vec_push [String] ls ( string_clone ( vec_at [String] kept j ) ) ) = j - j 1 }
        ( vec_push [LlBlock] back @ LlBlock { ( string_clone . blk label ) ls } )
        = b - b 1
    }
    : ( Vec LlBlock ) out ( vec_new [LlBlock] )
    = b - nb 1
    ~ >= b 0 {
        : LlBlock blk ( vec_at [LlBlock] back b )
        ( vec_push [LlBlock] out @ LlBlock { ( string_clone . blk label ) ( vec_clone [String] . blk lines ) } )
        = b - b 1
    }
    ^ ( __tf_with f out )
}

@ __tf_count inout ( HashMap String i ) uses String l i by → v {
    : ( Slice u ) t ( slice_of_str ( string_data l ) )
    : ~ i k 0
    ~ < k ( slice_len [u] t ) {
        ? != 37 ( slice_byte t k ) { = k + k 1 } {
            : ~ i z + k 1
            ~ && < z ( slice_len [u] t ) ( ll_is_id_ch ( slice_byte t z ) ) { = z + z 1 }
            : String r ( ll_cut t k - z k )
            : i n ( ll_map_get uses ( string_data r ) )
            ( ll_map_set uses ( string_data r ) ? < n 0 by + n by )
            = k z
        }
    }
}

@ __tf_pure String l → b {
    ? ! ( string_starts_with l `  %` ) { ^ F } {}
    : i eq ( nurl_str_find ( string_data l ) ` = ` )
    ? < eq 0 { ^ F } {}
    : ( Slice u ) t ( slice_of_str ( string_data l ) )
    : i p + eq 3
    ? ( ll_at t p `load ` ) { ^ ! | ( string_contains l ` volatile ` ) ( string_contains l ` atomic ` ) } {}
    ^ | | | ( ll_at t p `extractvalue ` ) ( ll_at t p `select ` ) | ( ll_at t p `icmp ` ) ( ll_at t p `insertvalue ` ) | | ( ll_at t p `and i1 ` ) ( ll_at t p `or i1 ` ) | ( ll_at t p `xor i1 ` ) ( ll_at t p `getelementptr ` )
}

// `f` with its one return, a block that only reads the result out of its slot, at the end of each way
// to it: no paths meet there, whose slots need hold the same. None where it has no such block.
@ tf_returns LlFn f → ?LlFn {
    : ~ i at -1
    : ~ i b 1
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        ? ( __tf_only_returns . ( vec_at [LlBlock] . f blocks b ) lines ) {
            ? >= at 0 { ^ @ ?LlFn { F } } {}
            = at b
        } {}
        = b + b 1
    }
    ? < at 0 { ^ @ ?LlFn { F } } {}
    : LlBlock last ( vec_at [LlBlock] . f blocks at )
    : String go ( string_from `  br label %` )
    ( string_push_str go ( string_data . last label ) )
    : String name ( string_from `%` )
    ( string_push_str name ( string_data . last label ) )
    // (each way to it a plain one)
    : ~ i ways 0
    = b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : String l ( vec_at [String] ls j )
            ? ( string_eq l go ) { = ways + ways 1 } { ? ( ll_has_reg_tok ( string_data l ) ( string_data name ) ) { ^ @ ?LlFn { F } } {} }
            = j + j 1
        }
        = b + b 1
    }
    ? || < ways 2 || > ways 200 ( ll_fn_has f `.zret` ) { ^ @ ?LlFn { F } } {}
    : ~ ( Vec LlBlock ) out ( vec_new [LlBlock] )
    : ~ i n 0
    = b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : LlBlock blk ( vec_at [LlBlock] . f blocks b )
        ? != b at {
            : ( Vec String ) ls ( vec_new [String] )
            : ~ i j 0
            ~ < j ( vec_len [String] . blk lines ) {
                : String l ( vec_at [String] . blk lines j )
                ? ! ( string_eq l go ) { ( vec_push [String] ls ( string_clone l ) ) } {
                    = n + n 1
                    : ( HashMap String i ) ix ( map_new [String i] )
                    : ( Vec String ) to ( vec_new [String] )
                    : ~ i k 0
                    ~ < k ( vec_len [String] . last lines ) {
                        : String m ( vec_at [String] . last lines k )
                        ? ( string_starts_with m `  %` ) {
                            : String r ( ll_first_word ( string_data m ) )
                            : String r2 ( string_clone r )
                            ( string_push_str r2 `.zret` )
                            ( string_push_int r2 n )
                            ( ll_map_set ix ( string_data r ) ( vec_len [String] to ) )
                            ( vec_push [String] to r2 )
                        } {}
                        ( vec_push [String] ls ( tow_renamed m ix to ) )
                        = k + k 1
                    }
                }
                = j + j 1
            }
            ( vec_push [LlBlock] out @ LlBlock { ( string_clone . blk label ) ls } )
        } {}
        = b + b 1
    }
    ^ @ ?LlFn { T ( __tf_with f out ) }
}

// Loads, and a return?
@ __tf_only_returns ( Vec String ) ls → b {
    : i n ( vec_len [String] ls )
    ? | < n 2 > n 8 { ^ F } {}
    ? ! ( string_starts_with ( vec_at [String] ls - n 1 ) `  ret ` ) { ^ F } {}
    : ~ i j 0
    ~ < j - n 1 {
        : LlLoad ld ( ll_parse_load ( string_data ( vec_at [String] ls j ) ) )
        ? != . ld status 1 { ^ F } {}
        = j + j 1
    }
    ^ T
}

// Is there a value's join with an `i1` one right behind?
@ __tf_asks LlFn f → b {
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 1
        ~ && < j ( vec_len [String] ls ) ( string_contains ( vec_at [String] ls - j 1 ) ` = phi ` ) {
            ? ( string_contains ( vec_at [String] ls j ) ` = phi i1 ` ) { ^ T } {}
            = j + j 1
        }
        = b + b 1
    }
    ^ F
}

@ __tf_read LlFn f → ?TfFn {
    : ( HashMap String i ) labs ( map_new [String i] )
    : ( HashMap String i ) def_ix ( map_new [String i] )
    : ( Vec String ) defs ( vec_new [String] )
    : ( HashMap String i ) flag_ix ( map_new [String i] )
    : i nb ( vec_len [LlBlock] . f blocks )
    : ~ i b 0
    ~ < b nb {
        : LlBlock blk ( vec_at [LlBlock] . f blocks b )
        ( ll_map_set labs ( string_data . blk label ) b )
        : ~ i j 0
        ~ < j ( vec_len [String] . blk lines ) {
            : ( Slice u ) t ( slice_of_str ( string_data ( vec_at [String] . blk lines j ) ) )
            : ~ i e 0
            ?? ( ll_lhs_reg t e ) {
                T r → {
                    ( ll_map_set def_ix ( string_data r ) ( vec_len [String] defs ) )
                    : String d ( ll_cut t e - ( slice_len [u] t ) e )
                    ? | ( nc_is d `alloca i1` ) ( string_starts_with d `alloca i1,` ) { ( ll_map_set flag_ix ( string_data r ) ( map_len [String i] flag_ix ) ) } {}
                    ( vec_push [String] defs d )
                }
                F → {}
            }
            = j + j 1
        }
        = b + b 1
    }
    // (the names the joins' slots get are nobody's)
    : ( Vec String ) ks ( map_keys [String i] def_ix )
    = b 0
    ~ < b ( vec_len [String] ks ) { ? ( string_starts_with ( vec_at [String] ks b ) `%zjoin.` ) { ^ @ ?TfFn { F } } {} = b + b 1 }
    = b 0
    ~ < b ( vec_len [String] . f params ) { ? ( string_contains ( vec_at [String] . f params b ) `zjoin.` ) { ^ @ ?TfFn { F } } {} = b + b 1 }
    : ( HashMap String i ) kept ( __tf_only_flags f flag_ix )
    : TfFn g @ TfFn { ( vec_clone [LlBlock] . f blocks ) ( vec_new [( Vec i )] ) def_ix defs kept ( map_new [String i] ) }
    // (where each block goes, and from where it is come to: -1 for more than one way)
    : ( Vec i ) from ( vec_new [i] )
    = b 0
    ~ < b nb { ( vec_push [i] from -2 ) = b + b 1 }
    = b 0
    ~ < b nb {
        : LlBlock blk ( vec_at [LlBlock] . f blocks b )
        : i n ( vec_len [String] . blk lines )
        ? == n 0 { ^ @ ?TfFn { F } } {}
        : String l ( vec_at [String] . blk lines - n 1 )
        : ( Vec String ) to ( _tow_succs blk )
        ? && == 0 ( vec_len [String] to ) ! | ( string_starts_with l `  ret ` ) ( string_starts_with l `  unreachable` ) { ^ @ ?TfFn { F } } {}
        : ( Vec i ) out ( vec_new [i] )
        : ~ i k 0
        ~ < k ( vec_len [String] to ) {
            : i x ( ll_map_get labs ( string_data ( _tow_label ( string_data ( vec_at [String] to k ) ) ) ) )
            ? < x 0 { ^ @ ?TfFn { F } } {}
            ( vec_push [i] out x )
            ( vec_set [i] from x ? == -2 ( vec_at [i] from x ) b -1 )
            = k + k 1
        }
        ( vec_push [( Vec i )] . g succs out )
        = b + b 1
    }
    // the ways that only an impossible tag takes
    = b 0
    ~ < b nb {
        ? ( __tf_other_told g from b ) {
            : ( Vec i ) one ( vec_new [i] )
            ( vec_push [i] one ( vec_at [i] ( vec_at [( Vec i )] . g succs b ) 0 ) )
            ( vec_set [( Vec i )] . g succs b one )
        } {}
        = b + b 1
    }
    ^ @ ?TfFn { T g }
}

// The slots of `flags` that are named only as the place of a load or a store, or in the journal, which
// reads them.
@ __tf_only_flags LlFn f ( HashMap String i ) flags → ( HashMap String i ) {
    : ( HashMap String i ) bad ( map_new [String i] )
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : s l ( string_data ( vec_at [String] ls j ) )
            ? ( ll_names_one l flags ) {
                : LlStore st ( ll_parse_store l )
                : LlLoad ld ( ll_parse_load l )
                : b fine | | == . ( ll_parse_alloca l ) status 1 && == . ld status 1 ( nc_is . ld ty `i1` ) != 0 ( nurl_str_starts l `  call void @nurl_journal_push_drop2(` )
                ? ! | fine && && == . st status 1 ( nc_is . st ty `i1` ) ! ( ll_map_has flags ( string_data . st val ) ) {
                    // (each flag it names)
                    : ( Slice u ) t ( slice_of_str l )
                    : ~ i k 0
                    ~ < k ( slice_len [u] t ) {
                        ? == 37 ( slice_byte t k ) {
                            : ~ i z + k 1
                            ~ && < z ( slice_len [u] t ) ( ll_is_id_ch ( slice_byte t z ) ) { = z + z 1 }
                            ( ll_map_set bad ( string_data ( ll_cut t k - z k ) ) 1 )
                            = k z
                        } { = k + k 1 }
                    }
                } {}
            } {}
            = j + j 1
        }
        = b + b 1
    }
    : ( HashMap String i ) out ( map_new [String i] )
    : ( Vec String ) ks ( map_keys [String i] flags )
    : ~ i k 0
    ~ < k ( vec_len [String] ks ) {
        : s x ( string_data ( vec_at [String] ks k ) )
        ? ! ( ll_map_has bad x ) { ( ll_map_set out x ( map_len [String i] out ) ) } {}
        = k + k 1
    }
    ^ out
}

@ __tf_def TfFn g String r → String {
    : i di ( ll_map_get . g def_ix ( string_data r ) )
    ^ ? < di 0 ( string_new ) ( string_clone ( vec_at [String] . g defs di ) )
}

// The question that ends block `b`, `icmp eq i1 %x, <c>` with two ways to go: `%x`, by how it is made
// where it is taken out of a value, and in `yes` whether <c> is 1; empty for any other end.
@ __tf_tag TfFn g i b inout b yes → String {
    : LlBlock blk ( vec_at [LlBlock] . g blocks b )
    : ( Vec i ) ss ( vec_at [( Vec i )] . g succs b )
    ? | != 2 ( vec_len [i] ss ) == ( vec_at [i] ss 0 ) ( vec_at [i] ss 1 ) { ^ ( string_new ) } {}
    : LlBrCond bc ( ll_br_cond ( string_data ( vec_at [String] . blk lines - ( vec_len [String] . blk lines ) 1 ) ) )
    ? ! . bc ok { ^ ( string_new ) } {}
    : String q ( __tf_def g . bc cond )
    ? ! ( string_starts_with q `icmp eq i1 %` ) { ^ ( string_new ) } {}
    : i n ( string_len q )
    : i cm ( nurl_str_find ( string_data q ) `, ` )
    ? != + cm 3 n { ^ ( string_new ) } {}
    : b one ( string_ends_with q `, 1` )
    ? ! | one ( string_ends_with q `, 0` ) { ^ ( string_new ) } {}
    = yes one
    : String x ( string_substr q 11 - cm 11 )
    : String d ( __tf_def g x )
    ^ ? ( string_starts_with d `extractvalue ` ) d x
}

// Does block `b` ask whether a tag is the one of 1 and 0 that is left, the other told before?
@ __tf_other_told TfFn g ( Vec i ) from i b → b {
    : ~ b yes F
    : String x ( __tf_tag g b yes )
    ? == 0 ( string_len x ) { ^ F } {}
    : ~ i at b
    : ~ i hops 0
    ~ < hops 4 {
        : i u ( vec_at [i] from at )
        ? < u 0 { ^ F } {}
        : ~ b was F
        : String y ( __tf_tag g u was )
        ? && && ( string_eq x y ) != was yes == at ( vec_at [i] ( vec_at [( Vec i )] . g succs u ) 1 ) { ^ T } {}
        ? != 1 ( vec_len [i] ( vec_at [( Vec i )] . g succs u ) ) { ^ F } {}
        = at u
        = hops + hops 1
    }
    ^ F
}

@ __tf_val TfFn g String x → i {
    ? | ( nc_is x `true` ) ( nc_is x `1` ) { ^ 1 } {}
    ? | ( nc_is x `false` ) ( nc_is x `0` ) { ^ 0 } {}
    : i v ( ll_map_get . g known ( string_data x ) )
    ^ ? < v 0 TF_ANY v
}

// What the flags hold where each block begins is worked out over all paths, by what is known of the
// registers; then what the registers hold. The blocks a run may come to.
@ __tf_round TfFn g → ( Vec b ) {
    : i nb ( vec_len [LlBlock] . g blocks )
    : i nf ( map_len [String i] . g flag_ix )
    : ( Vec b ) live ( vec_new [b] )
    : ( Vec ( Vec i ) ) held ( vec_new [( Vec i )] )
    : ~ i b 0
    ~ < b nb {
        ( vec_push [b] live == b 0 )
        : ( Vec i ) h ( vec_new [i] )
        : ~ i k 0
        // (a slot holds nothing known before its first store)
        ~ < k nf { ( vec_push [i] h ? == b 0 TF_ANY TF_NONE ) = k + k 1 }
        ( vec_push [( Vec i )] held h )
        = b + b 1
    }
    : ( Vec i ) work ( vec_new [i] )
    ( vec_push [i] work 0 )
    ~ > ( vec_len [i] work ) 0 {
        : i w ?? ( vec_pop [i] work ) { T y → y F → 0 }
        : ( Vec i ) st ( vec_clone [i] ( vec_at [( Vec i )] held w ) )
        ( __tf_through g w st F )
        : ( Vec i ) ss ( vec_at [( Vec i )] . g succs w )
        : ~ i k 0
        ~ < k ( vec_len [i] ss ) {
            : i x ( vec_at [i] ss k )
            : ~ b changed ! ( vec_at [b] live x )
            ( vec_set [b] live x T )
            : ~ i q 0
            ~ < q nf {
                : i a ( vec_at [i] ( vec_at [( Vec i )] held x ) q )
                : i c ( vec_at [i] st q )
                : i m ? | == a c == c TF_NONE a ? == a TF_NONE c TF_ANY
                ? != m a { ( vec_set [i] ( vec_at [( Vec i )] held x ) q m ) = changed T } {}
                = q + q 1
            }
            ? changed { ( vec_push [i] work x ) } {}
            = k + k 1
        }
    }
    = b 0
    ~ < b nb {
        ? ( vec_at [b] live b ) {
            : ( Vec i ) st ( vec_clone [i] ( vec_at [( Vec i )] held b ) )
            ( __tf_through g b st T )
            ( __tf_joins g b live )
        } {}
        = b + b 1
    }
    ^ live
}

// The flags `st` past block `b`; `learn`: and what its registers hold.
@ __tf_through TfFn g i b ( Vec i ) st b learn → v {
    : ( Vec String ) ls . ( vec_at [LlBlock] . g blocks b ) lines
    : ~ i j 0
    ~ < j ( vec_len [String] ls ) {
        : s l ( string_data ( vec_at [String] ls j ) )
        ? != 0 ( nurl_str_starts l `  store` ) {
            : LlStore s0 ( ll_parse_store l )
            : i fi ? == . s0 status 1 ( ll_map_get . g flag_ix ( string_data . s0 ptr ) ) -1
            ? >= fi 0 { ( vec_set [i] st fi ( __tf_val g . s0 val ) ) } {}
        } {}
        ? && learn != 0 ( nurl_str_starts l `  %` ) {
            ? >= ( nurl_str_find l ` = load i1` ) 0 {
                : LlLoad ld ( ll_parse_load l )
                : i fi ( ll_map_get . g flag_ix ( string_data . ld ptr ) )
                ? >= fi 0 { ( __tf_learn g . ld reg ( vec_at [i] st fi ) ) } {}
            } { ( __tf_bits g ( ll_first_word l ) ) }
        } {}
        = j + j 1
    }
}

@ __tf_learn TfFn g String r i v → v {
    ? | == v 0 == v 1 { ( ll_map_set . g known ( string_data r ) v ) } {}
}

// `%r = and|or|xor i1 a, b`, of what is known.
@ __tf_bits TfFn g String r → v {
    : String d ( __tf_def g r )
    : i op ? ( string_starts_with d `and i1 ` ) 1 ? ( string_starts_with d `or i1 ` ) 2 ? ( string_starts_with d `xor i1 ` ) 3 0
    ? == op 0 { ^ } {}
    : i from ? == op 2 6 7
    : i cm ( nurl_str_find ( string_data d ) `, ` )
    ? < cm from { ^ } {}
    : i a ( __tf_val g ( string_substr d from - cm from ) )
    : i c ( __tf_val g ( string_substr d + cm 2 - - ( string_len d ) cm 2 ) )
    ? && == op 1 | == a 0 == c 0 { ( __tf_learn g r 0 ) ^ } {}
    ? && == op 2 | == a 1 == c 1 { ( __tf_learn g r 1 ) ^ } {}
    ? | == a TF_ANY == c TF_ANY { ^ } {}
    ( __tf_learn g r ? == op 1 ? && == a 1 == c 1 1 0 ? == op 2 ? | == a 1 == c 1 1 0 ? == a c 0 1 )
}

// A join's ways, as `phi T [ v, %p ], …` writes them: its type, each value and each block.
: TfPhi {
    b ok
    String reg
    String ty
    ( Vec String ) vals
    ( Vec String ) froms
}

@ __tf_phi String l → TfPhi {
    : TfPhi no @ TfPhi { F ( string_new ) ( string_new ) ( vec_new [String] ) ( vec_new [String] ) }
    : i at ( nurl_str_find ( string_data l ) ` = phi ` )
    ? < at 0 { ^ no } {}
    : ( Slice u ) t ( slice_of_str ( string_data l ) )
    : i n ( slice_len [u] t )
    : ~ i e 0
    : String ty ?? ( ll_take_type t + at 7 e ) { T x → x F → { ^ no } }
    : ( Vec String ) ways ( ll_split_top t e n )
    : TfPhi p @ TfPhi { T ( ll_first_word ( string_data l ) ) ty ( vec_new [String] ) ( vec_new [String] ) }
    : ~ i k 0
    ~ < k ( vec_len [String] ways ) {
        : String w ( string_trim ( vec_at [String] ways k ) )
        ? ! && ( string_starts_with w `[` ) ( string_ends_with w `]` ) { ^ no } {}
        : ( Vec String ) vf ( ll_split_top ( slice_of_str ( string_data w ) ) 1 - ( string_len w ) 1 )
        ? != 2 ( vec_len [String] vf ) { ^ no } {}
        ( vec_push [String] . p vals ( string_trim ( vec_at [String] vf 0 ) ) )
        ( vec_push [String] . p froms ( _tow_label ( string_data ( vec_at [String] vf 1 ) ) ) )
        = k + k 1
    }
    ^ p
}

// Does a run go from the block `from` to block `b`? (-1: there is no such block)
@ __tf_way TfFn g ( Vec b ) live String from i b → i {
    : ~ i k 0
    ~ < k ( vec_len [LlBlock] . g blocks ) {
        ? ( string_eq from . ( vec_at [LlBlock] . g blocks k ) label ) { ^ ? && ( vec_at [b] live k ) ( tv_vec_has_i ( vec_at [( Vec i )] . g succs k ) b ) 1 0 } {}
        = k + k 1
    }
    ^ -1
}

// What block `b`'s `i1` joins hold, where each way a run may take gives the same.
@ __tf_joins TfFn g i b ( Vec b ) live → v {
    : ( Vec String ) ls . ( vec_at [LlBlock] . g blocks b ) lines
    : ~ i j 0
    ~ && < j ( vec_len [String] ls ) ( string_contains ( vec_at [String] ls j ) ` = phi ` ) {
        ? ( string_contains ( vec_at [String] ls j ) ` = phi i1 ` ) {
            : TfPhi p ( __tf_phi ( vec_at [String] ls j ) )
            : ~ i all TF_NONE
            : ~ i k 0
            ~ < k ( vec_len [String] . p vals ) {
                : i way ( __tf_way g live ( vec_at [String] . p froms k ) b )
                ? < way 0 { = all TF_ANY } {}
                ? == way 1 {
                    : i v ( __tf_val g ( vec_at [String] . p vals k ) )
                    = all ? | == all TF_NONE == all v v TF_ANY
                } {}
                = k + k 1
            }
            ? . p ok { ( __tf_learn g . p reg all ) } {}
        } {}
        = j + j 1
    }
}

// `f` as said, by what is known (`same`: an address is, too).
@ __tf_write LlFn f TfFn g ( Vec b ) live b same → ?LlFn {
    : i nb ( vec_len [LlBlock] . g blocks )
    // the slots the joined values are read out of, and what each block stores in them at its end
    : ( Vec String ) slots ( vec_new [String] )
    : ( HashMap String i ) ends ( map_new [String i] )
    : ~ ( Vec String ) stores ( vec_new [String] )
    : ~ ( Vec LlBlock ) out ( vec_new [LlBlock] )
    : ~ b any same
    : ~ i b 0
    ~ < b nb {
        : LlBlock blk ( vec_at [LlBlock] . g blocks b )
        ? ! ( vec_at [b] live b ) { = any T } {
            : ~ ( Vec String ) ls ( vec_new [String] )
            // (a slot's load stands behind the joins)
            : ~ ( Vec String ) after ( vec_new [String] )
            : i n ( vec_len [String] . blk lines )
            : ~ i j 0
            ~ < j n {
                : String l ( vec_at [String] . blk lines j )
                ? ( string_contains l ` = phi ` ) {
                    : TfPhi p ( __tf_phi l )
                    ? ! . p ok { ^ @ ?LlFn { F } } {}
                    : TfPhi q ? < + j 1 n ( __tf_phi ( vec_at [String] . blk lines + j 1 ) ) ( __tf_phi ( string_new ) )
                    ? && && . q ok ( nc_is . q ty `i1` ) && == 1 ( __tf_val g . q reg ) | ( string_starts_with . p ty `%` ) ( string_starts_with . p ty `{` ) {
                        : String s ( string_from `%zjoin.` )
                        ( string_push_int s ( vec_len [String] slots ) )
                        ( vec_push [String] slots ( __tf_line4 `  ` ( string_data s ) ` = alloca ` ( string_data . p ty ) ) )
                        : ~ i k 0
                        ~ < k ( vec_len [String] . p vals ) {
                            : i way ( __tf_way g live ( vec_at [String] . p froms k ) b )
                            ? < way 0 { ^ @ ?LlFn { F } } {}
                            ? == way 1 {
                                : s fr ( string_data ( vec_at [String] . p froms k ) )
                                ? ! ( ll_map_has ends fr ) { ( ll_map_set ends fr ( vec_len [String] stores ) ) ( vec_push [String] stores ( string_new ) ) } {}
                                : String st ( __tf_line4 `  store ` ( string_data . p ty ) ` ` ( string_data ( vec_at [String] . p vals k ) ) )
                                ( string_push_str st ( string_data ( __tf_line4 `, ` ( string_data . p ty ) `* ` ( string_data s ) ) ) )
                                : i at ( ll_map_get ends fr )
                                : String had ( string_clone ( vec_at [String] stores at ) )
                                ? > ( string_len had ) 0 { ( string_push_str had `\n` ) } {}
                                ( string_push_str had ( string_data st ) )
                                ( vec_set [String] stores at had )
                            } {}
                            = k + k 1
                        }
                        : String ld ( __tf_line4 `  ` ( string_data . p reg ) ` = load ` ( string_data . p ty ) )
                        ( string_push_str ld ( string_data ( __tf_line4 `, ` ( string_data . p ty ) `* ` ( string_data s ) ) ) )
                        ( vec_push [String] after ld )
                        = any T
                    } {
                        : String kept ( __tf_phi_kept g live p b )
                        ? == 0 ( string_len kept ) { ^ @ ?LlFn { F } } {}
                        ( vec_push [String] ls kept )
                    }
                } {
                    : ~ i k 0
                    ~ < k ( vec_len [String] after ) { ( vec_push [String] ls ( string_clone ( vec_at [String] after k ) ) ) = k + k 1 }
                    ? > k 0 { = after ( vec_new [String] ) } {}
                    ( vec_push [String] ls ( __tf_plain g b l == j - n 1 ) )
                }
                = j + j 1
            }
            ( vec_push [LlBlock] out @ LlBlock { ( string_clone . blk label ) ls } )
        }
        = b + b 1
    }
    ? ! any { ^ @ ?LlFn { F } } {}
    // the stores, each before its block's last line, and the slots
    : ( Vec LlBlock ) done ( vec_new [LlBlock] )
    = b 0
    ~ < b ( vec_len [LlBlock] out ) {
        : LlBlock blk ( vec_at [LlBlock] out b )
        : ( Vec String ) ls ( vec_new [String] )
        : ~ i j 0
        ? == b 0 { ~ < j ( vec_len [String] slots ) { ( vec_push [String] ls ( string_clone ( vec_at [String] slots j ) ) ) = j + j 1 } } {}
        : i n ( vec_len [String] . blk lines )
        : i at ( ll_map_get ends ( string_data . blk label ) )
        = j 0
        ~ < j n {
            ? && == j - n 1 >= at 0 {
                : ( Vec String ) sts ( nc_lines ( string_data ( vec_at [String] stores at ) ) )
                : ~ i k 0
                ~ < k ( vec_len [String] sts ) { ( vec_push [String] ls ( string_clone ( vec_at [String] sts k ) ) ) = k + k 1 }
            } {}
            ( vec_push [String] ls ( string_clone ( vec_at [String] . blk lines j ) ) )
            = j + j 1
        }
        ( vec_push [LlBlock] done @ LlBlock { ( string_clone . blk label ) ls } )
        = b + b 1
    }
    ^ @ ?LlFn { T @ LlFn { ( string_clone . f name ) ( vec_clone [String] . f params ) ( vec_clone [String] . f ptypes ) . f unread done ( vec_clone [String] . f slots ) } }
}

@ __tf_line4 s a s b s c s d → String {
    : String o ( string_from a )
    ( string_push_str o b )
    ( string_push_str o c )
    ( string_push_str o d )
    ^ o
}

// The join `p` of block `b` with the ways no run takes left out; empty where it has none left.
@ __tf_phi_kept TfFn g ( Vec b ) live TfPhi p i b → String {
    : String o ( __tf_line4 `  ` ( string_data . p reg ) ` = phi ` ( string_data . p ty ) )
    : ~ i n 0
    : ~ i k 0
    ~ < k ( vec_len [String] . p vals ) {
        : i way ( __tf_way g live ( vec_at [String] . p froms k ) b )
        ? < way 0 { ^ ( string_new ) } {}
        ? == way 1 {
            ( string_push_str o ? == n 0 ` [ ` `, [ ` )
            ( string_push_str o ( string_data ( __tf_line4 ( string_data ( vec_at [String] . p vals k ) ) `, %` ( string_data ( vec_at [String] . p froms k ) ) ` ]` ) ) )
            = n + n 1
        } {}
        = k + k 1
    }
    ^ ? == n 0 ( string_new ) o
}

// Any other line: a flag's store by its constant, and block `b`'s branch by the way that is left.
@ __tf_plain TfFn g i b String l b last → String {
    ? && last == 1 ( vec_len [i] ( vec_at [( Vec i )] . g succs b ) ) {
        : String o ( string_from `  br label %` )
        ( string_push_str o ( string_data . ( vec_at [LlBlock] . g blocks ( vec_at [i] ( vec_at [( Vec i )] . g succs b ) 0 ) ) label ) )
        ^ o
    } {}
    ? ! ( string_starts_with l `  store i1 %` ) { ^ ( string_clone l ) } {}
    : LlStore st ( ll_parse_store ( string_data l ) )
    : i v ( __tf_val g . st val )
    ? | ! ( ll_map_has . g flag_ix ( string_data . st ptr ) ) == v TF_ANY { ^ ( string_clone l ) } {}
    ^ ( __tf_line4 `  store i1 ` ? == v 1 `true` `false` `, i1* ` ( string_data . st ptr ) )
}
