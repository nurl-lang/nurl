// diag_part_left_over.nu — an operator takes as many operands as it takes,
// so one operator too few leaves a part of the value behind: `^ + x 1 7`
// returns `+ x 1`. The message names the value, the part left over, and
// gives the line with the operators that take it in (AGORA-1380).

$ `stdlib/core/vec.nu`

@ returned i gt → b {
    ^ | | == gt 0 == gt 1 == gt 6 == gt 30
}

@ two_more i a i b → i { ^ + a b 7 8 }

@ two_tests i x → b { ^ == x 1 == x 2 }

@ no_operator i a i b → i { ^ a b }

@ bound i x → i {
    : i y + x 1 7
    ^ y
}

@ bound_test i x → b {
    : b r & > x 1 < x 9 == x 5
    ^ r
}

@ bound_name i x → i { : i y x 7 ^ y }

@ assigned i x → i {
    : ~ i y 0
    = y * + x 1 2 7
    ^ y
}

@ condition i x → i {
    ? | > x 1 < x 9 == x 5 { ^ 1 } {}
    ^ 0
}

@ loop i x → i {
    : ~ i k 0
    ~ & < k x < k 9 != k 5 { = k + k 1 }
    ^ k
}

@ argument ( Vec i ) v i x → v {
    ( vec_push [i] v + x 1 7 )
}

@ last_argument i x → i { ^ ( bound x 2 ) }

@ value_of_a_block i x → i { + x 1 7 }

@ return_in_a_binding i a i b → i {
    : i x ^ a b
    ^ x
}

@ called_name_first ( @ i i ) f i r → i { ^ f ( r ) }

@ to_run_after_a_return i x → i { ^ + x 1 ( bound x ) }

@ in_an_arm ? i o → i { ?? o { T y → { ^ + y 1 2 } F → ^ 0 } }

// No part is left over here: what follows is the next arm's, or a statement.
@ arms ? i o i x → i {
    ? > x 9 ^ x ^ ?? o { T y → ^ + y 1 F → 0 }
}

@ statements i x → i { : i y + x 1 ( nurl_println_int y ) ^ y }

@ main → i { ^ 0 }
