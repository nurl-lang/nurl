// diag_match_uncovered_value_used_further_out.nu — a `??` over an integer that
// leaves values without an arm, whose own value is used only further out: by the
// return behind a `?`, a `??` arm or a block, by a binding, by a closure's
// return. Each is refused, at the match. (AGORA-1769)
// (An error at a body's end takes the next declaration with it: the empty
// ones stand between.)

@ ret i n → i { ? > n 0 { ?? n { 1 → 5 } } { 6 } }

@ sep1 → v {}

@ arm i n → i { ?? n { 1 → { ?? n { 2 → 5 } } _ → 4 } }

@ sep2 → v {}

@ bare i n → i { ? > n 0 ?? n { 1 → 5 } 6 }

@ sep3 → v {}

@ block i n → i { { ?? n { 1 → 5 } } }

@ sep4 → v {}

@ bound i n → i { : i x { : i k 1 ? > n k { ?? n { 1 → 5 } } { 7 } } ^ x }

@ closure i n → i {
    : ( @ i ) c \ → i { ? > n 0 { ?? n { 1 → 5 } } { 7 } }
    ^ ( c )
}

@ main → i { ^ + ( ret 3 ) + ( arm 3 ) + ( bare 3 ) + ( block 3 ) + ( bound 3 ) ( closure 3 ) }
