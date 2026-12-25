// closure_that_falls_off_with_a_join_hands_back_its_own_value_runs_clean: a closure whose body ends in `? k a ( mk )` or a `??`, a its own local, its parameter or its capture: a String, a Vec, an option; and a function that ends so with a slice
// Closed (agora #1673): a join that a body falls off with is handed back as `^` hands one back, in a closure's body too: the closure dropped its locals first and copied what an arm lent after.
// main 01de8e5d8: AddressSanitizer: heap-use-after-free in the caller, for every one of them.
// map: §2.2 | A2 | runs-clean | - | agora #1673: a closure's fall-off join of its own local
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mk i n → String { : String s ( string_from `on the heap ` ) ( string_push_int s n ) ^ s }

@ mkv i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ slice b c i n → [i {
    : [i a [i | n n]
    ? c a [i | 0 1]
}

@ slice_matched ? i o i n → [i {
    : [i a [i | n n]
    ?? o { T x → [i | x 1] F → a }
}

@ go b c i n → i {
    : String outer ( mk 7 )
    : ?i o ? c @ ?i { T 2 } @ ?i { F }
    : ( @ String b String ) text \ b k String p → String {
        : String a ( mk n )
        ? k a ? > n 5 p outer
    }
    : ( @ ( Vec i ) b ) nums \ b k → ( Vec i ) {
        : ( Vec i ) a ( mkv n )
        ? k a ( mkv 9 )
    }
    : ( @ ?String ? i ) maybe \ ? i m → ?String {
        : ?String a @ ?String { T ( mk n ) }
        ?? m { T x → @ ?String { T ( mk x ) } F → a }
    }
    : String given ( mk 3 )
    : String t ( text c given )
    : ( Vec i ) v ( nums c )
    : i m ?? ( maybe o ) { T q → ( string_len q ) F → 0 }
    : [i s ( slice c n )
    : [i w ( slice_matched o n )
    ^ + + + + + ( string_len t ) ( string_len given ) ( string_len outer ) ( vec_at [i] v 0 ) m + . s 0 . w 0
}

@ main → i {
    // T, 4: 13, 13, 13, 4, 13, 4 and 2. F, 8: 13, 13, 13, 9, 13, 0 and 8.
    ? | != ( go T 4 ) 62 != ( go F 8 ) 69 { ( nurl_eprintln `probe check failed: a value is not the arm's` ) ^ 1 } {}
    ^ 0
}
