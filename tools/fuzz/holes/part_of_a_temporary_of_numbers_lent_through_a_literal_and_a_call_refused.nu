// part_of_a_temporary_of_numbers_lent_through_a_literal_and_a_call_refused: a field with a destructor, read out of a parameter, goes into a literal that a call hands on; the argument is a temporary
// The result is not the temporary but a part of it: what is left of it would end under the result, or the part twice (AGORA-2220)
// map: §7.6 | A2 | rejected | - | AGORA-2220: a part of a temporary, a value of numbers that a destructor ends, outlives it in the result
$ `stdlib/core/io.nu`

: N { i n }

% Drop N { @ drop N h → v { ( nurl_print `gone ` ) ( nurl_println_int . h n ) } }

: G { N a N b }

: B { N f }

@ mk i n → G { ^ @ G { @ N { n } @ N { + n 1 } } }

@ hand B x → B { ^ x }

@ f G g → B { ^ ( hand @ B { . g a } ) }

@ use sink B x → i { ^ . . x f n }

@ main → i { ( nurl_println_int ( use ( f ( mk 5 ) ) ) ) ^ 0 }
