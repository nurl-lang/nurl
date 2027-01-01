// tv_init.nu — a slot read before anything is stored in it, for the drop validator
//
// The walk (tv.nu) follows who owns what a slot holds. A slot that owns nothing, a view's,
// has no such state: one that is read with nothing ever stored in it reads whatever the
// stack held, and no release goes wrong by it. So that is asked here, of every `alloca` of
// the function: does some path from the entry come to a load of it (or of a part of it)
// with no store to it before? A call its address is handed to, and a store of the address
// itself, count as a store: what is done with it there is not followed. A comparison of it
// is no use of the slot, and one that goes on by any other means, a choice between two or
// a number made of it, has no answer. What is stored by the address of
// one part of a slot, or by another type than the slot's, stores nothing for the whole: the
// rest may be unset. And an address is of the slot where it is made with the slot's own
// type and by numbers written there, each within it; a load by any other address made of a
// slot's, or by another type than its, may read past it.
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
// the slot's index, and 1 for the address of a part of it; 0 for no slot, -1 for one read as
// an address, by a number, before the line that makes it one is come to.
: TiRegs {
    ( Vec i ) num
    ( HashMap String i ) named
}

// `N` where the register at `k` of `t`, up to `z`, is `%rN`; -1 for any other (`%r01` is
// another than `%r1`).
@ __ti_num ( Slice u ) t i k i z → i {
    ? | | < - z k 3 > - z k 9 != ( slice_byte t + k 1 ) 114 { ^ -1 } {}
    ? & > - z k 3 == ( slice_byte t + k 2 ) 48 { ^ -1 } {}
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

// The register at `k` of a line that reads by it, or makes an address of it, and that no
// line so far has made one of a slot's.
@ __ti_early TiRegs rs ( Slice u ) t i k i z → v {
    : i n ( __ti_num t k z )
    ? < n 0 { ^ } {}
    ~ <= ( vec_len [i] . rs num ) n { ( vec_push [i] . rs num 0 ) }
    ( vec_set [i] . rs num n -1 )
}

// The end of the register that starts at `k`.
@ __ti_end ( Slice u ) t i k i n → i {
    : ~ i z + k 1
    ~ & < z n ( ll_is_id_ch ( slice_byte t z ) ) { = z + z 1 }
    ^ z
}

// The types a slot's address is read by: each slot's, as its `alloca` has it, and that of
// each address of a part, by its register.
: TiTypes {
    ( Vec String ) slot
    ( HashMap String i ) part_ix
    ( Vec String ) part
}

@ __ti_pointer String ty → b { ^ | ( string_ends_with ty `*` ) ( nc_is ty `ptr` ) }

// `ty` as the module's own line has it, where it is a name for something.
@ __ti_body LlMod m String ty → String {
    : i k ? ( string_starts_with ty `%` ) ( ll_map_get . m type_idx ( string_data ty ) ) -1
    ^ ? < k 0 ( string_clone ty ) ( string_clone ( vec_at [String] . m type_body k ) )
}

// Is one written where the other is: the same type, by either's name, or both a pointer's?
@ __ti_same LlMod m String a String b → b {
    ? | ( string_eq a b ) & ( __ti_pointer a ) ( __ti_pointer b ) { ^ T } {}
    : String x ( __ti_body m a )
    : String y ( __ti_body m b )
    // (…or a pointer and a struct of one: all that it has)
    ? || && ( __ti_pointer a ) ( nc_is y `{i8*}` ) && ( __ti_pointer b ) ( nc_is x `{i8*}` ) { ^ T } {}
    ^ & > ( string_len a ) 0 ( string_eq x y )
}

// The type of the part of a `ty` that the numbers `ops`, from the `from`-th, name; none
// where one is not written there, or names no part of it.
@ __ti_part LlMod m String ty ( Vec String ) ops i from → ?String {
    : ~ String cur ( string_clone ty )
    : ~ i k from
    ~ < k ( vec_len [String] ops ) {
        : String num ( ll_last_word ( string_data ( vec_at [String] ops k ) ) )
        ? | == 0 ( string_len num ) ! ( ll_is_digit ( string_get num 0 ) ) { ^ @ ?String { F } } {}
        : i at ( nurl_str_to_int ( string_data num ) )
        = cur ( __ti_body m cur )
        : i n ( string_len cur )
        ? & ( string_starts_with cur `{` ) ( string_ends_with cur `}` ) {
            : ( Vec String ) fs ( ll_split_top ( slice_of_str ( string_data cur ) ) 1 - n 1 )
            ? >= at ( vec_len [String] fs ) { ^ @ ?String { F } } {}
            = cur ( string_trim ( vec_at [String] fs at ) )
        } {
            // (a type's spaces are gone: `[21xi8]`)
            : i x ( nurl_str_find ( string_data cur ) `x` )
            ? | | ! ( string_starts_with cur `[` ) ! ( string_ends_with cur `]` ) < x 0 { ^ @ ?String { F } } {}
            ? >= at ( nurl_str_to_int ( nurl_str_slice ( string_data cur ) 1 x ) ) { ^ @ ?String { F } } {}
            = cur ( string_substr cur + x 1 - n + x 2 )
        }
        = k + k 1
    }
    ^ @ ?String { T cur }
}

// The type the address in register `r` (`got`: what TiRegs has for it) is of; empty where
// it is not known, made by a `bitcast`.
@ __ti_type TiTypes ty s r i got → String {
    ? == % got 2 0 { ^ ( string_clone ( vec_at [String] . ty slot - / got 2 1 ) ) } {}
    : i k ( ll_map_get . ty part_ix r )
    ^ ? < k 0 ( string_new ) ( string_clone ( vec_at [String] . ty part k ) )
}

// The address line `t` makes at `rhs` of the one in `r`: F for one past the slot, or that
// is not known to be in it. nurlc writes a slot's address with the slot's own type, a 0
// and the numbers of the part.
@ __ti_make LlMod m TiRegs rs TiTypes ty ( Slice u ) t i a i rhs s r i got → b {
    : i n ( slice_len [u] t )
    : i de ( __ti_end t a n )
    // (one named as a type is: as of a slot, ti_unset; and one read by before this line,
    // in a block written before its own)
    : i dn ( __ti_num t a de )
    ? ( ll_map_has . m type_idx ( string_data ( ll_cut t a - de a ) ) ) { ^ F } {}
    ? & & >= dn 0 < dn ( vec_len [i] . rs num ) < ( vec_at [i] . rs num ? < dn 0 0 dn ) 0 { ^ F } {}
    ? ( ll_at_tok t rhs `bitcast` ) { ( __ti_put rs t a de | got 1 ) ^ T } {}
    : ~ i from ( ll_skip_ws t + rhs 13 n )
    ? ( ll_at_tok t from `inbounds` ) { = from ( ll_skip_ws t + from 8 n ) } {}
    : ( Vec String ) ops ( ll_split_top t from n )
    : i no ( vec_len [String] ops )
    ? | | < no 3 ! ( nc_is ( ll_last_word ( string_data ( vec_at [String] ops 1 ) ) ) r ) ! ( nc_is ( ll_last_word ( string_data ( vec_at [String] ops 2 ) ) ) `0` ) { ^ F } {}
    : String of ( __ti_type ty r got )
    : ~ i te 0
    : String by ?? ( ll_take_type t from te ) { T q → q F → ( string_new ) }
    ? ! ( __ti_same m by of ) { ^ F } {}
    ? == no 3 {
        ? == % got 2 1 {
            ( ll_map_set . ty part_ix ( string_data ( ll_cut t a - de a ) ) ( ll_map_get . ty part_ix r ) )
        } {}
        ( __ti_put rs t a de got )
        ^ T
    } {}
    ?? ( __ti_part m of ops 3 ) {
        T pt → {
            ( ll_map_set . ty part_ix ( string_data ( ll_cut t a - de a ) ) ( vec_len [String] . ty part ) )
            ( vec_push [String] . ty part pt )
            ( __ti_put rs t a de | got 1 )
            ^ T
        }
        F → { ^ F }
    }
}

@ __ti_calls ( Slice u ) t i k → b {
    ^ | | ( ll_at_tok t k `call` ) ( ll_at_tok t k `invoke` ) | ( ll_at_tok t k `tail` ) | ( ll_at_tok t k `musttail` ) ( ll_at_tok t k `notail` )
}

// The slots line `t` names, as TiRegs has them, into `hits`, which is emptied first: 1 for
// a load, 0 for any other, -1 for an address past the slot, or a load by another type than
// the slot's. A store by another type is one to a part. What `rhs`, the place past its
// ` = ` or -1, makes an address of a slot's is the slot's from here on.
@ __ti_line LlMod m TiRegs rs TiTypes ty ( Slice u ) t i a i rhs ( Vec i ) hits → i {
    ( vec_clear [i] hits )
    : i n ( slice_len [u] t )
    : b made & >= rhs 0 | ( ll_at_tok t rhs `getelementptr` ) ( ll_at_tok t rhs `bitcast` )
    : b load & >= rhs 0 ( ll_at_tok t rhs `load` )
    : b store & < rhs 0 ( ll_at_tok t a `store` )
    : ~ i ks -1
    : ~ i ke -1
    : ~ i k ? < rhs 0 a rhs
    ~ < k n {
        ? == ( slice_byte t k ) 37 {
            : i z ( __ti_end t k n )
            : i s ( __ti_get rs t k z )
            ? > s 0 {
                ? made { ^ ? ( __ti_make m rs ty t a rhs ( string_data ( ll_cut t k - z k ) ) s ) 0 -1 } {}
                ( vec_push [i] hits s )
                = ks k
                = ke z
            } { ? | | made load store { ( __ti_early rs t k z ) } {} }
            = k z
        } { = k + k 1 }
    }
    ? < ks 0 { ^ 0 } {}
    ? ! | load store {
        ? | < rhs 0 ( __ti_calls t rhs ) { ^ 0 } {}
        // (compared, or gone on by other means)
        ? ( ll_at_tok t rhs `icmp` ) { ( vec_clear [i] hits ) ^ 0 } {}
        ^ -1
    } {}
    : ~ i at ( ll_skip_ws t ? load + rhs 4 + a 5 n )
    // (review) nurlc writes no atomic access of a slot
    ? ( ll_at_tok t at `atomic` ) { ^ -1 } {}
    // (the address is the last register; a store's value, before it, may be another's: a
    // slot's own address put somewhere is nothing stored in the slot)
    ? store {
        ? ! | == ke n | ( ll_at t ke `, align ` ) ( ll_at t ke `, !` ) { ( vec_clear [i] hits ) ^ 0 } {}
        : i own ( vec_at [i] hits - ( vec_len [i] hits ) 1 )
        ( vec_clear [i] hits )
        ( vec_push [i] hits own )
    } {}
    ? ( ll_at_tok t at `volatile` ) { = at ( ll_skip_ws t + at 8 n ) } {}
    : i nh - ( vec_len [i] hits ) 1
    : i got ( vec_at [i] hits nh )
    : ~ b same F
    ? == % got 2 0 {
        // (as nearly every line has it)
        : String want ( vec_at [String] . ty slot - / got 2 1 )
        : i e + at ( string_len want )
        = same & ( ll_at t at ( string_data want ) ) & < e n == ( slice_byte t e ) ? load 44 32
    } {}
    ? ! same {
        : ~ i e 0
        : String by ?? ( ll_take_type t at e ) { T q → q F → ( string_new ) }
        = same ( __ti_same m by ( __ti_type ty ( string_data ( ll_cut t ks - ke ks ) ) got ) )
    } {}
    ? same { ^ ? load 1 0 } {}
    ? load { ^ -1 } {}
    ( vec_set [i] hits nh | got 1 )
    ^ 0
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

// The blocks' tags, each worked out where it is first asked for: `at`, its place in `tag`.
: TiTags {
    ( Vec TiTag ) tag
    ( Vec i ) at
}

@ __ti_tag_of LlFn f TiTags tags i b → TiTag {
    : ~ i at ( vec_at [i] . tags at b )
    ? < at 0 {
        = at ( vec_len [TiTag] . tags tag )
        ( vec_push [TiTag] . tags tag ( __ti_tag ( vec_at [LlBlock] . f blocks b ) ) )
        ( vec_set [i] . tags at b at )
    } {}
    ^ ( vec_at [TiTag] . tags tag at )
}

// Does no run go from block `from` of `f` to block `to`?
@ __ti_never LlFn f ( Vec ( Vec i ) ) preds TiTags tags i from i to → b {
    : ( Vec i ) ps ( vec_at [( Vec i )] preds from )
    ? != 1 ( vec_len [i] ps ) { ^ F } {}
    : TiTag g ( __ti_tag_of f tags from )
    ? ! . g ok { ^ F } {}
    : TiTag p ( __ti_tag_of f tags ( vec_at [i] ps 0 ) )
    ? | ! . p ok == . p one . g one { ^ F } {}
    : s here ( string_data . ( vec_at [LlBlock] . f blocks from ) label )
    : s there ( string_data . ( vec_at [LlBlock] . f blocks to ) label )
    ^ & & ( string_eq . p of . g of ) & ( nc_is . p ne here ) ! ( nc_is . p eq here ) & ( nc_is . g ne there ) ! ( nc_is . g eq there )
}

// Does line `t`, in block `bi` of `f`, make an address of a slot's under a name that is no
// number, and one a block written before has read by already?
@ __ti_named_late LlFn f TiRegs rs ( Slice u ) t i a i bi → b {
    : i z ( __ti_end t a ( slice_len [u] t ) )
    ? | >= ( __ti_num t a z ) 0 == 0 ( __ti_get rs t a z ) { ^ F } {}
    : String nm ( ll_cut t a - z a )
    : ~ i k 0
    ~ < k bi {
        : LlBlock b ( vec_at [LlBlock] . f blocks k )
        : ~ i q 0
        ~ < q ( vec_len [String] . b lines ) {
            ? ( ll_has_reg_tok ( string_data ( vec_at [String] . b lines q ) ) ( string_data nm ) ) { ^ T } {}
            = q + q 1
        }
        = k + k 1
    }
    ^ F
}

// What is wrong with how `f` reads its slots: one that nothing is stored in before, on
// some path, or past one's end; empty for nothing.
@ ti_unset LlFn f LlMod m → s {
    : i nb ( vec_len [LlBlock] . f blocks )
    ? == nb 0 { ^ `` } {}
    : s unset `a slot read with nothing stored in it on some path`
    // (a register's number is, as nurlc counts, under the number of lines: made at once, not grown)
    : ~ i lines 0
    : ~ i q0 0
    ~ < q0 nb { = lines + lines ( vec_len [String] . ( vec_at [LlBlock] . f blocks q0 ) lines ) = q0 + q0 1 }
    : TiRegs rs @ TiRegs { ( vec_zeroed [i] lines ) ( map_new [String i] ) }
    : TiTypes ty @ TiTypes { ( vec_new [String] ) ( map_new [String i] ) ( vec_new [String] ) }
    // of each slot, the last block seen to store it; -1 for none
    : ( Vec i ) last ( vec_new [i] )
    // the stores and the loads left to answer: a store as its block and the one before it of the same
    // slot, `of` each slot the last (1 + its place, 0 for none), a load as slot and block
    : ( Vec i ) of ( vec_new [i] )
    : ( Vec i ) st_up ( vec_new [i] )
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
            : i rhs ? | | >= a ln == ( slice_byte t a ) 59 ( ll_at_tok t a `br` ) -2 ( ll_rhs_pos t )
            ? == rhs -2 {} {
                ? & >= rhs 0 ( ll_at_tok t rhs `alloca` ) {
                    // (the journal's own array of addresses is none of the frame's values)
                    ? ! ( ll_at t a `%__jc = ` ) {
                        // (one made in a later block might be read by in one written before it;
                        // nurlc makes them all in the entry)
                        ? > bi 0 { ^ `a slot made past the entry` } {}
                        // (a register named as a type is would be read where the type is)
                        ? ( ll_map_has . m type_idx ( string_data ( ll_cut t a - ( __ti_end t a rhs ) a ) ) ) { ^ `a slot that has the name of a type` } {}
                        : ~ i te 0
                        ( vec_push [String] . ty slot ?? ( ll_take_type t + rhs 7 te ) { T q → q F → ( string_new ) } )
                        ( vec_push [i] last -1 )
                        ( vec_push [i] of 0 )
                        ( __ti_put rs t a ( __ti_end t a rhs ) * 2 ( vec_len [i] last ) )
                    } {}
                } {
                    : i what ( __ti_line m rs ty t a rhs hits )
                    ? | < what 0 & & > bi 0 >= rhs 0 ( __ti_named_late f rs t a bi ) { ^ `a slot read by an address or a type that is not known to stay in it` } {}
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
                                    ? != bi 0 { ( vec_push [i] st_up ( vec_at [i] of s ) ) ( vec_push [i] st_b bi ) ( vec_set [i] of s ( vec_len [i] st_b ) ) } {}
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
    : TiTags tags @ TiTags { ( vec_new [TiTag] ) ( vec_new [i] ) }
    = bi 0
    ~ < bi nb { ( vec_push [i] . tags at -1 ) = bi + bi 1 }
    // (a block's mark: that of the load it was last seen for)
    : ( Vec i ) seen ( vec_zeroed [i] nb )
    : ( Vec i ) work ( vec_new [i] )
    : ~ i q 0
    ~ < q nl {
        : i s ( vec_at [i] ld_s q )
        : i g + q 1
        : ~ i k ( vec_at [i] of s )
        ~ > k 0 { ( vec_set [i] seen ( vec_at [i] st_b - k 1 ) g ) = k ( vec_at [i] st_up - k 1 ) }
        ( vec_push [i] work ( vec_at [i] ld_b q ) )
        ~ > ( vec_len [i] work ) 0 {
            : i w ?? ( vec_pop [i] work ) { T y → y F → 0 }
            ? == w 0 { ^ unset } {}
            : ( Vec i ) ps ( vec_at [( Vec i )] preds w )
            = k 0
            ~ < k ( vec_len [i] ps ) {
                : i p ( vec_at [i] ps k )
                ? & != g ( vec_at [i] seen p ) ! ( __ti_never f preds tags p w ) {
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
