// payload_of_a_parameters_option_with_no_copy_in_a_returned_variant: `?? o { T e → { ^ @ U { One e } } … }`, o a parameter: as a part of a struct, but the engine alone sees whose `e` is. The variant's box leaked.
// map: §7.6 | A2 | rejected | - | AGORA-1805
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: K { i n String t }

% Drop K { @ drop K h → v { ( nurl_print `d` ) ( nurl_println_int . h n ) } }

@ mk i n → K { ^ @ K { n ( string_from `a text long enough for the heap` ) } }

: Bk { K k i z }

: | U { One K Two K K Bx Bk None }

@ f ? K o → U {
    ?? o { T e → { ^ @ U { One e } } F → {} }
    ^ @ U { None }
}

@ main → i {
    : ?K o @ ?K { T ( mk 1 ) }
    ?? ( f o ) { One k → { ( nurl_println_int . k n ) } _ → {} }
    ^ 0
}
