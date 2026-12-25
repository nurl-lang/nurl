// value_a_body_falls_off_with_out_of_a_block_in_an_arm_outlives_it: `? c { { : String a ( mk ) a } } { ( mk ) }` as a function's last statement, the same one block or one join deeper, out of a match, and as a closure's last statement
// Closed (agora #1536): whether anything takes a block's value is asked of the blocks around it up to the body (__tk_ask); such a block is a value block, and what it binds is not released at its `}`. A block in an arm of a statement counted as one whose value nobody takes.
// main e08a59649: AddressSanitizer: heap-use-after-free in the caller.
// map: §1 | A1 | runs-clean | - | agora #1536: a nested block's value the body falls off with
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mk i n → String { : String t ( string_from `a text long enough for the heap ` ) ( string_push_int t n ) ^ t }

@ one b c → String { ? c { { : String a ( mk 1 ) a } } { { ( mk 2 ) } } }

@ deep b c b d → String { ? c { ? d { { : String a ( mk 3 ) a } } { ( mk 4 ) } } { { { : String a ( mk 5 ) : String z a z } } } }

@ out ? i o → ( Vec i ) {
    ?? o {
        T n → { { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) v } }
        F → { ( vec_new [i] ) }
    }
}

@ last String t i n → b { ^ == ( slice_byte ( string_bytes t ) - ( string_len t ) 1 ) + 48 n }

@ main → i {
    : ( @ String b ) h \ b c → String { ? c { { : String a ( mk 6 ) a } } { ( mk 7 ) } }
    : String a ( one T ) : String z ( one F )
    : String d ( deep T T ) : String e ( deep T F ) : String g ( deep F F )
    : String p ( h T ) : String q ( h F )
    : ( Vec i ) v ( out @ ?i { T 8 } )
    : b fine & & & & & & & ( last a 1 ) ( last z 2 ) ( last d 3 ) ( last e 4 ) ( last g 5 ) ( last p 6 ) ( last q 7 ) == ( vec_at [i] v 0 ) 8
    ? ! fine { ( nurl_eprintln `probe check failed: a value is not the one that was made` ) ^ 1 } {}
    ^ 0
}
