// tv_end.nu — where a function's run may not end, for the drop validator (tv.nu)
//
// An `unreachable` says that no run comes there. LLVM believes it: a run that does goes on into
// whatever the optimiser left, so a function that has one is right only where no run comes to it.
// tv.nu's walk takes such a block for one that ends the run (AGORA-2140). Here each is asked why it
// may be:
//
//   1. a call that does not return is in front of it: the runtime's panics, `nurl_exit`, or a
//      function of the module whose every run ends in one of those (a least fixpoint);
//   2. or nothing leads there: the other side of a branch on a constant;
//   3. or everything was asked: on the way there, past blocks with one way in each, the same tag was
//      found equal to none of its values. An `i1` has two, an enum's tag as many as the core IR
//      says it has variants (`--sums`).
//
// Any other has no answer.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/hashmap.nu`
$ `llvm_ir.nu`
$ `tv_core.nu`
$ `tv_glue.nu`

// The runtime's functions that do not return.
: s TE_STOPS `nurl_panic nurl_panic_index nurl_panic_index_u nurl_exit nurl_cpu_aes_missing nurl_cpu_vaes_missing nurl_cpu_vaes512_missing nurl_cpu_sha_missing nurl_cpu_ifma_missing llvm.trap`

// What a run of a function can come to: a `ret`, and the blocks that end in `unreachable`; and
// which blocks it can come to at all.
: TeRuns { b ret ( Vec i ) ends ( Vec b ) met }

// Puts the functions of the module that never return, and the runtime's, in `stops`.
@ te_stops LlMod m ( HashMap String i ) stops → v {
    : ( Vec String ) rt ( string_split ( string_from TE_STOPS ) ` ` )
    : ~ i k 0
    ~ < k ( vec_len [String] rt ) { ( ll_map_set stops ( string_data ( vec_at [String] rt k ) ) 1 ) = k + k 1 }
    // (one that ends in no `unreachable` returns, or runs for ever: nothing is asked of it)
    : ~ ( Vec i ) cand ( vec_new [i] )
    : i nf ( vec_len [LlFn] . m fns )
    : ~ i fi 0
    ~ < fi nf {
        ? ( __te_has_end ( vec_at [LlFn] . m fns fi ) ) { ( vec_push [i] cand fi ) } {}
        = fi + fi 1
    }
    : ~ b more T
    ~ more {
        = more F
        = k 0
        ~ < k ( vec_len [i] cand ) {
            : LlFn f ( vec_at [LlFn] . m fns ( vec_at [i] cand k ) )
            ? && ! ( ll_map_has stops ( string_data . f name ) ) ! . ( __te_runs f stops ) ret {
                ( ll_map_set stops ( string_data . f name ) 1 )
                = more T
            } {}
            = k + k 1
        }
    }
}

// Can a run of `f` come to an `unreachable`?
@ te_falls_off TvCtx ctx LlFn f ( HashMap String i ) stops → b {
    ? ! ( __te_has_end f ) { ^ F } {}
    : TeRuns r ( __te_runs f stops )
    : ~ i k 0
    ~ < k ( vec_len [i] . r ends ) {
        ? ! ( __te_all_asked ctx f . r met ( vec_at [i] . r ends k ) ) { ^ T } {}
        = k + k 1
    }
    ^ F
}

@ __te_has_end LlFn f → b {
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        // (asked of every function: as nurlc writes the line, with no copy made of any)
        : LlBlock blk ( vec_at [LlBlock] . f blocks b )
        : i n ( vec_len [String] . blk lines )
        ? && > n 0 ( string_ends_with ( vec_at [String] . blk lines - n 1 ) `unreachable` ) { ^ T } {}
        = b + b 1
    }
    ^ F
}

// A block's last line that says something.
@ __te_last LlBlock b → String {
    : ~ i k - ( vec_len [String] . b lines ) 1
    ~ >= k 0 {
        : String t ( string_trim ( vec_at [String] . b lines k ) )
        ? && > ( string_len t ) 0 ! ( string_starts_with t `;` ) { ^ t } {}
        = k - k 1
    }
    ^ ( string_new )
}

@ __te_runs LlFn f ( HashMap String i ) stops → TeRuns {
    : i nb ( vec_len [LlBlock] . f blocks )
    : ( HashMap String i ) at ( map_new [String i] )
    : ( Vec b ) met ( vec_with_cap [b] nb )
    : ~ i b 0
    ~ < b nb {
        ( ll_map_set at ( string_data . ( vec_at [LlBlock] . f blocks b ) label ) b )
        ( vec_push [b] met F )
        = b + b 1
    }
    : ~ b ret F
    : ( Vec i ) ends ( vec_new [i] )
    : ~ ( Vec i ) work ( vec_new [i] )
    ? > nb 0 { ( vec_push [i] work 0 ) } {}
    : ~ b more T
    ~ more {
        ?? ( vec_pop [i] work ) {
            T x → {
                ? ! ( vec_at [b] met x ) {
                    ( vec_set [b] met x T )
                    : LlBlock blk ( vec_at [LlBlock] . f blocks x )
                    ? ! ( __te_stops_in blk stops ) {
                        : String e ( __te_last blk )
                        ? ( string_starts_with e `ret ` ) { = ret T } {}
                        ? ( nc_is e `unreachable` ) { ( vec_push [i] ends x ) } {}
                        : ( Vec String ) to ( __te_ways e )
                        : ~ i k 0
                        ~ < k ( vec_len [String] to ) {
                            : i ti ( ll_map_get at ( string_data ( vec_at [String] to k ) ) )
                            ? >= ti 0 { ( vec_push [i] work ti ) } {}
                            = k + k 1
                        }
                    } {}
                } {}
            }
            F → { = more F }
        }
    }
    ^ @ TeRuns { ret ends met }
}

// Does the block call a function that does not return?
@ __te_stops_in LlBlock blk ( HashMap String i ) stops → b {
    : ~ i j 0
    ~ < j ( vec_len [String] . blk lines ) {
        : s l ( string_data ( vec_at [String] . blk lines j ) )
        : i c ( nurl_str_find l `call ` )
        // (the first `@` name with its arguments after it: a call by a register has none)
        : i a ? >= c 0 ( nurl_str_find l ` @` ) -1
        ? > a c {
            : ( Slice u ) t ( slice_of_str l )
            : i n ( slice_len [u] t )
            : ~ i e + a 2
            ~ && < e n ( ll_is_reg_ch ( slice_byte t e ) ) { = e + e 1 }
            ? && && < e n == ( slice_byte t e ) 40 ( ll_map_has stops ( string_data ( ll_cut t + a 2 - - e a 2 ) ) ) { ^ T } {}
        } {}
        = j + j 1
    }
    ^ F
}

// Where the terminator `e` goes: every label it names, or the one its constant picks.
@ __te_ways String e → ( Vec String ) {
    : ~ ( Vec String ) out ( vec_new [String] )
    : ( Vec String ) ws ( string_split e ` ` )
    : ~ i k 1
    ~ < k ( vec_len [String] ws ) {
        ? ( nc_is ( vec_at [String] ws - k 1 ) `label` ) {
            : String w ( vec_at [String] ws k )
            : i n ( string_len w )
            ( vec_push [String] out ( string_substr w 1 - n ? ( string_ends_with w `,` ) 2 1 ) )
        } {}
        = k + k 1
    }
    ? | ! ( string_starts_with e `br i1 ` ) != 2 ( vec_len [String] out ) { ^ out } {}
    : i v ( __te_number ( string_data ( vec_at [String] ws 2 ) ) )
    ? < v 0 { ^ out } {}
    : ( Vec String ) one ( vec_new [String] )
    ( vec_push [String] one ( string_clone ( vec_at [String] out ? == v 0 1 0 ) ) )
    ^ one
}

// The number a constant is written as (`7`, `true`; a comma after it is none of it), or -1.
@ __te_number s w → i {
    : String t ? != 0 ( nurl_str_ends w `,` ) ( string_substr ( string_from w ) 0 - ( nurl_str_len w ) 1 ) ( string_from w )
    ? ( nc_is t `true` ) { ^ 1 } {}
    ? ( nc_is t `false` ) { ^ 0 } {}
    ^ ( _tv_parse_uint ( string_data t ) )
}

// (3) On the only way to block `x`, was some tag found equal to none of its values?
@ __te_all_asked TvCtx ctx LlFn f ( Vec b ) met i x → b {
    : i nb ( vec_len [LlBlock] . f blocks )
    // (what was asked, and the number it was not)
    : ~ ( Vec String ) what ( vec_new [String] )
    : ~ ( Vec i ) not ( vec_new [i] )
    : ~ i at x
    : ~ i steps 0
    ~ && >= at 0 <= steps nb {
        : String lab ( string_clone . ( vec_at [LlBlock] . f blocks at ) label )
        // the one block that comes here, which must be one
        : ~ i from -1
        : ~ i n 0
        : ~ i b 0
        ~ < b nb {
            ? ( vec_at [b] met b ) {
                : ( Vec String ) to ( __te_ways ( __te_last ( vec_at [LlBlock] . f blocks b ) ) )
                : ~ i k 0
                ~ < k ( vec_len [String] to ) {
                    ? ( string_eq ( vec_at [String] to k ) lab ) { = from b = n + n 1 } {}
                    = k + k 1
                }
            } {}
            = b + b 1
        }
        ? != n 1 { = at -1 } {
            ( __te_asked ( vec_at [LlBlock] . f blocks from ) lab what not )
            = at from
        }
        = steps + steps 1
    }
    : ~ i k 0
    ~ < k ( vec_len [String] what ) {
        : i vals ( __te_values ctx ( string_data ( vec_at [String] what k ) ) )
        : ~ i v 0
        ~ && < v vals ( __te_was_asked what not ( vec_at [String] what k ) v ) { = v + v 1 }
        ? && > vals 0 == v vals { ^ T } {}
        = k + k 1
    }
    ^ F
}

@ __te_was_asked ( Vec String ) what ( Vec i ) not String w i v → b {
    : ~ i k 0
    ~ < k ( vec_len [String] what ) {
        ? && == v ( vec_at [i] not k ) ( string_eq ( vec_at [String] what k ) w ) { ^ T } {}
        = k + k 1
    }
    ^ F
}

// Where block `blk` goes to `lab` because `icmp eq T %t, K` is false, K and what %t is: the text
// of its `extractvalue`, the same for each reading of one tag, or its name; `i1 ` first of an `i1`.
@ __te_asked LlBlock blk String lab inout ( Vec String ) what inout ( Vec i ) not → v {
    : ( Vec String ) ws ( string_split ( __te_last blk ) ` ` )
    // `br i1 %c, label %A, label %lab`
    ? | | != 7 ( vec_len [String] ws ) ! ( nc_is ( vec_at [String] ws 1 ) `i1` ) ! ( string_eq ( string_substr ( vec_at [String] ws 6 ) 1 - ( string_len ( vec_at [String] ws 6 ) ) 1 ) lab ) { ^ } {}
    : String c ( string_substr ( vec_at [String] ws 2 ) 0 - ( string_len ( vec_at [String] ws 2 ) ) 1 )
    : ( Vec String ) q ( string_split ( __te_def blk c ) ` ` )
    ? | != 5 ( vec_len [String] q ) | ! ( nc_is ( vec_at [String] q 0 ) `icmp` ) ! ( nc_is ( vec_at [String] q 1 ) `eq` ) { ^ } {}
    : i v ( __te_number ( string_data ( vec_at [String] q 4 ) ) )
    ? < v 0 { ^ } {}
    : String r ( string_substr ( vec_at [String] q 3 ) 0 - ( string_len ( vec_at [String] q 3 ) ) 1 )
    : String d ( __te_def blk r )
    : String key ( string_clone ( vec_at [String] q 2 ) )
    ( string_push_str key ` ` )
    ( string_push_str key ( string_data ? ( string_starts_with d `extractvalue ` ) d r ) )
    ( vec_push [String] what key )
    ( vec_push [i] not v )
}

// What register `r` is made as in `blk`, or empty.
@ __te_def LlBlock blk String r → String {
    : String pre ( string_clone r )
    ( string_push_str pre ` = ` )
    : i n ( string_len pre )
    : ~ i j 0
    ~ < j ( vec_len [String] . blk lines ) {
        : String t ( string_trim ( vec_at [String] . blk lines j ) )
        ? ( string_starts_with t ( string_data pre ) ) { ^ ( string_substr t n - ( string_len t ) n ) } {}
        = j + j 1
    }
    ^ ( string_new )
}

// How many values has the tag `key` (__te_asked)? Two an `i1`; the number of its variants an enum's
// first field; 0 where nothing says.
@ __te_values TvCtx ctx s key → i {
    ? != 0 ( nurl_str_starts key `i1 ` ) { ^ 2 } {}
    : i at ( nurl_str_find key ` extractvalue ` )
    ? | < at 0 == 0 ( nurl_str_ends key `, 0` ) { ^ 0 } {}
    : ~ i e 0
    ^ ?? ( ll_take_type ( slice_of_str key ) + at 14 e ) {
        T ty → {
            : i n ( ll_map_get . ctx enum_ty ( string_data ( tg_norm ( string_data ty ) ) ) )
            ^ ? < n 0 0 n
        }
        F → 0
    }
}
