// part_of_a_parameter_with_no_copy_in_a_returned_variant: `@ f Bk x → U { ^ @ U { One . x k } }`: a part of what the caller keeps, in the box a variant makes for its payload. Lent, the box leaked; owned, `x` would release the same value.
// map: §7.6 | A2 | rejected | - | AGORA-1805
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: K { i n String t }

% Drop K { @ drop K h → v { ( nurl_print `d` ) ( nurl_println_int . h n ) } }

@ mk i n → K { ^ @ K { n ( string_from `a text long enough for the heap` ) } }

: Bk { K k i z }

: | U { One K Two K K Bx Bk None }

@ f Bk x → U { ^ @ U { One . x k } }

@ main → i {
    : Bk x @ Bk { ( mk 1 ) 1 }
    ?? ( f x ) { One k → { ( nurl_println_int . k n ) } _ → {} }
    ^ 0
}
