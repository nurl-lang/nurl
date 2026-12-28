// tv_init.nu — a slot read before anything is stored in it, for the drop validator
//
// The walk (tv.nu) follows who owns what a slot holds. A slot that owns nothing, a view's,
// has no such state: one that is read with nothing ever stored in it reads whatever the
// stack held, and no release goes wrong by it. So that is asked here, of every `alloca` of
// the function: does some path from the entry come to a load of it (or of a part of it)
// with no store to it before? Any other use of its address, a call it is handed to, say,
// counts as a store: what is done there is not followed. Nor is a part of a slot reached
// for past it, by a `getelementptr` that steps over the slot itself. What is done with the
// address of one part of a slot stores nothing for the whole: the others may be unset.
//
// A load whose slot is stored in its own block, or in the entry, is answered as the lines
// are read. For any other the blocks are gone through from the load backwards, up to the
// ones that store.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/hashmap.nu`
$ `util.nu`
$ `llvm_ir.nu`

// The slots by register: `%rN` by its number, any other by its name; both twice 1 more than
// the slot's index, and 1 for the address of a part of it; 0 for no slot.
: TiRegs {
    ( Vec i ) num
    ( HashMap String i ) named
}

// `N` where the register at `k` of `t`, up to `z`, is `%rN`; -1 for any other.
@ __ti_num ( Slice u ) t i k i z → i {
    ? | | < - z k 3 > - z k 9 != ( slice_byte t + k 1 ) 114 { ^ -1 } {}
    : ~ i v 0
    : ~ i q + k 2
    ~ < q z {
        : i c ( slice_byte t q )
        ? | < c 48 > c 57 { ^ -1 } {}
        = v + * v 10 - c 48
        = q + q 1
    }
    ^ v
}

@ __ti_get TiRegs rs ( Slice u ) t i k i z → i {
    : i n ( __ti_num t k z )
    ? >= n 0 { ^ ? < n ( vec_len [i] . rs num ) ( vec_at [i] . rs num n ) 0 } {}
    ? == 0 ( map_len [String i] . rs named ) { ^ 0 } {}
    : i v ( ll_map_get . rs named ( string_data ( ll_cut t k - z k ) ) )
    ^ ? < v 0 0 v
}

@ __ti_put TiRegs rs ( Slice u ) t i k i z i slot → v {
    : i n ( __ti_num t k z )
    ? < n 0 { ( ll_map_set . rs named ( string_data ( ll_cut t k - z k ) ) slot ) ^ } {}
    ~ <= ( vec_len [i] . rs num ) n { ( vec_push [i] . rs num 0 ) }
    ( vec_set [i] . rs num n slot )
}

// The end of the register that starts at `k`.
@ __ti_end ( Slice u ) t i k i n → i {
    : ~ i z + k 1
    ~ & < z n ( ll_is_id_ch ( slice_byte t z ) ) { = z + z 1 }
    ^ z
}

// The slots line `t` names, as TiRegs has them, into `hits`, which is emptied
// first: 1 for a load, 0 for any other, -1 for an address past the slot. What `rhs`, the
// place past its ` = ` or -1, makes an address of a slot's is the slot's from here on.
@ __ti_line TiRegs rs ( Slice u ) t i a i rhs ( Vec i ) hits → i {
    ( vec_clear [i] hits )
    : i n ( slice_len [u] t )
    : b made & >= rhs 0 | ( ll_at t rhs `getelementptr ` ) ( ll_at t rhs `bitcast ` )
    : ~ i k ? < rhs 0 a rhs
    ~ < k n {
        ? == ( slice_byte t k ) 37 {
            : i z ( __ti_end t k n )
            : i s ( __ti_get rs t k z )
            ? > s 0 {
                ? made {
                    // (`…, i32 0, …`: the first number steps over whole slots, and one
                    // not written there may)
                    ? & | ( ll_at t z `, i32 ` ) ( ll_at t z `, i64 ` ) ! | ( ll_at t + z 6 `0,` ) & ( ll_at t + z 6 `0` ) == n + z 7 { ^ -1 } {}
                    // (a second number names a part)
                    : ~ i q + z 6
                    ~ & < q n != ( slice_byte t q ) 44 { = q + q 1 }
                    : b part & & ( ll_at t rhs `getelementptr ` ) < + z 6 n < q n
                    ( __ti_put rs t a ( __ti_end t a n ) ? & part == % s 2 0 + s 1 s )
                    ^ 0
                } {}
                ( vec_push [i] hits s )
            } {}
            = k z
        } { = k + k 1 }
    }
    ^ ? & >= rhs 0 ( ll_at t rhs `load ` ) 1 0
}

// The branch `b` ends in where it asks for one bit of a value: which value, against what,
// and where it goes when the two differ (`e`) and when they do not.
: TiTag {
    b ok
    String of
    b one
    String eq
    String ne
}

@ __ti_no_tag → TiTag { ^ @ TiTag { F ( string_new ) F ( string_new ) ( string_new ) } }

@ __ti_def LlBlock b String r → String {
    : ~ i k - ( vec_len [String] . b lines ) 1
    ~ >= k 0 {
        : String l ( vec_at [String] . b lines k )
        : i rhs ( ll_rhs_pos ( slice_of_str ( string_data l ) ) )
        ? & >= rhs 0 ( nc_is ( ll_first_word ( string_data l ) ) ( string_data r ) ) {
            ^ ( string_trim ( string_substr l rhs - ( string_len l ) rhs ) )
        } {}
        = k - k 1
    }
    ^ ( string_clone r )
}

@ __ti_tag LlBlock b → TiTag {
    : i n ( vec_len [String] . b lines )
    ? == n 0 { ^ ( __ti_no_tag ) } {}
    : LlBrCond bc ( ll_br_cond ( string_data ( vec_at [String] . b lines - n 1 ) ) )
    ? ! . bc ok { ^ ( __ti_no_tag ) } {}
    : String d ( __ti_def b . bc cond )
    : i dn ( string_len d )
    : b one ( string_ends_with d `, 1` )
    ? | ! ( string_starts_with d `icmp eq i1 %` ) & ! one ! ( string_ends_with d `, 0` ) { ^ ( __ti_no_tag ) } {}
    // (one value: the same register, or the same part of one. What two loads read may
    // differ)
    : String r ( string_substr d 11 - dn 14 )
    : String rd ( __ti_def b r )
    : String of ? ( string_starts_with rd `extractvalue ` ) rd r
    ^ @ TiTag { T of one ( string_clone . bc t_lab ) ( string_clone . bc e_lab ) }
}

// The blocks that go to each block of `f`. An edge no run takes is left out: where a bit
// that has just been found not to be 0 is found not to be 1 either (or the other way
// round), the end of a `??` with an arm for each.
@ __ti_preds LlFn f → ( Vec ( Vec i ) ) {
    : i nb ( vec_len [LlBlock] . f blocks )
    : ( HashMap String i ) ix ( map_new [String i] )
    : ( Vec ( Vec i ) ) out ( vec_new [( Vec i )] )
    : ~ i k 0
    ~ < k nb {
        ( ll_map_set ix ( string_data . ( vec_at [LlBlock] . f blocks k ) label ) k )
        ( vec_push [( Vec i )] out ( vec_new [i] ) )
        = k + k 1
    }
    = k 0
    ~ < k nb {
        : LlBlock b ( vec_at [LlBlock] . f blocks k )
        : i n ( vec_len [String] . b lines )
        ? > n 0 {
            : s l ( string_data ( vec_at [String] . b lines - n 1 ) )
            ?? ( ll_br l ) {
                T x → { ( __ti_edge out ix k ( string_data x ) ) }
                F → {
                    : LlBrCond bc ( ll_br_cond l )
                    ? . bc ok { ( __ti_edge out ix k ( string_data . bc t_lab ) ) ( __ti_edge out ix k ( string_data . bc e_lab ) ) } {}
                }
            }
        } {}
        = k + k 1
    }
    ^ out
}

@ __ti_edge ( Vec ( Vec i ) ) out ( HashMap String i ) ix i from s to → v {
    : i w ( ll_map_get ix to )
    ? >= w 0 { ( vec_push [i] ( vec_at [( Vec i )] out w ) from ) } {}
}

// Does no run go from block `from` of `f` to block `to`?
@ __ti_never LlFn f ( Vec ( Vec i ) ) preds i from i to → b {
    : ( Vec i ) ps ( vec_at [( Vec i )] preds from )
    ? != 1 ( vec_len [i] ps ) { ^ F } {}
    : TiTag g ( __ti_tag ( vec_at [LlBlock] . f blocks from ) )
    ? ! . g ok { ^ F } {}
    : TiTag p ( __ti_tag ( vec_at [LlBlock] . f blocks ( vec_at [i] ps 0 ) ) )
    ? | ! . p ok == . p one . g one { ^ F } {}
    : s here ( string_data . ( vec_at [LlBlock] . f blocks from ) label )
    : s there ( string_data . ( vec_at [LlBlock] . f blocks to ) label )
    ^ & & ( string_eq . p of . g of ) & ( nc_is . p ne here ) ! ( nc_is . p eq here ) & ( nc_is . g ne there ) ! ( nc_is . g eq there )
}

// What is wrong with how `f` reads its slots: one that nothing is stored in before, on
// some path, or past one's end; empty for nothing.
@ ti_unset LlFn f → s {
    : i nb ( vec_len [LlBlock] . f blocks )
    ? == nb 0 { ^ `` } {}
    : s unset `a slot read with nothing stored in it on some path`
    : TiRegs rs @ TiRegs { ( vec_new [i] ) ( map_new [String i] ) }
    // of each slot, the last block seen to store it; -1 for none
    : ( Vec i ) last ( vec_new [i] )
    // the stores and the loads left to answer, as slot and block
    : ( Vec i ) st_s ( vec_new [i] )
    : ( Vec i ) st_b ( vec_new [i] )
    : ( Vec i ) ld_s ( vec_new [i] )
    : ( Vec i ) ld_b ( vec_new [i] )
    : ( Vec i ) hits ( vec_new [i] )
    : ~ i bi 0
    ~ < bi nb {
        : LlBlock b ( vec_at [LlBlock] . f blocks bi )
        : i n ( vec_len [String] . b lines )
        : ~ i k 0
        ~ < k n {
            : ( Slice u ) t ( slice_of_str ( string_data ( vec_at [String] . b lines k ) ) )
            : i ln ( slice_len [u] t )
            : i a ( ll_skip_ws t 0 ln )
            : i rhs ? | | >= a ln == ( slice_byte t a ) 59 ( ll_at t a `br ` ) -2 ( ll_rhs_pos t )
            ? == rhs -2 {} {
                ? & >= rhs 0 ( ll_at t rhs `alloca ` ) {
                    // (the journal's own array of addresses is none of the frame's values)
                    ? ! ( ll_at t a `%__jc` ) {
                        ( vec_push [i] last -1 )
                        ( __ti_put rs t a ( __ti_end t a rhs ) * 2 ( vec_len [i] last ) )
                    } {}
                } {
                    : i what ( __ti_line rs t a rhs hits )
                    ? < what 0 { ^ `an address past the slot it is made of` } {}
                    : b load == what 1
                    : ~ i h 0
                    ~ < h ( vec_len [i] hits ) {
                        : i got ( vec_at [i] hits h )
                        : i s - / got 2 1
                        : i at ( vec_at [i] last s )
                        // (stored in the entry, or in this block: every load from here is of that)
                        ? & != at 0 != at bi {
                            ? ! load { ? == % got 2 0 {
                                    ( vec_set [i] last s bi )
                                    ? != bi 0 { ( vec_push [i] st_s s ) ( vec_push [i] st_b bi ) } {}
                                } {} } {
                                ? == bi 0 { ^ unset } {}
                                ( vec_push [i] ld_s s )
                                ( vec_push [i] ld_b bi )
                            }
                        } {}
                        = h + h 1
                    }
                }
            }
            = k + k 1
        }
        = bi + bi 1
    }
    : i nl ( vec_len [i] ld_s )
    ? == nl 0 { ^ `` } {}
    : ( Vec ( Vec i ) ) preds ( __ti_preds f )
    // (a block's mark: that of the load it was last seen for)
    : ( Vec i ) seen ( vec_zeroed [i] nb )
    : i ns ( vec_len [i] st_s )
    : ~ i q 0
    ~ < q nl {
        : i s ( vec_at [i] ld_s q )
        : i g + q 1
        : ~ i k 0
        ~ < k ns { ? == s ( vec_at [i] st_s k ) { ( vec_set [i] seen ( vec_at [i] st_b k ) g ) } {} = k + k 1 }
        : ( Vec i ) work ( vec_new [i] )
        ( vec_push [i] work ( vec_at [i] ld_b q ) )
        ~ > ( vec_len [i] work ) 0 {
            : i w ?? ( vec_pop [i] work ) { T y → y F → 0 }
            ? == w 0 { ^ unset } {}
            : ( Vec i ) ps ( vec_at [( Vec i )] preds w )
            = k 0
            ~ < k ( vec_len [i] ps ) {
                : i p ( vec_at [i] ps k )
                ? & != g ( vec_at [i] seen p ) ! ( __ti_never f preds p w ) {
                    ( vec_set [i] seen p g )
                    ( vec_push [i] work p )
                } {}
                = k + k 1
            }
        }
        = q + q 1
    }
    ^ ``
}
