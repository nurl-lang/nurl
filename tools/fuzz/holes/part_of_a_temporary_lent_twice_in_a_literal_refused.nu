// part_of_a_temporary_lent_twice_in_a_literal_refused: a field of a parameter goes into both fields of the literal that the function hands back; the argument is a temporary of the same type
// The temporary was taken to go on with the result, which held one field twice and the other not at all: one destructor ran twice, and one never (AGORA-2263)
// map: §7.6 | A2 | rejected | - | AGORA-2263: a part of a temporary, held twice by the result, is not the temporary
$ `stdlib/core/io.nu`

: H { i n }

% Drop H { @ drop H h → v { ( nurl_print `gone ` ) ( nurl_println_int . h n ) } }

: C { H f H g }

@ mk i n → H { ^ @ H { n } }

@ f C a → C { ^ @ C { . a f . a f } }

@ use sink C x → i { ^ + . . x f n . . x g n }

@ main → i { ( nurl_println_int ( use ( f @ C { ( mk 5 ) ( mk 6 ) } ) ) ) ^ 0 }
