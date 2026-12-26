// literals_over_borrowed_parameters_in_the_arms_of_an_argument_refused: `( use ? c @ B { p 1 } @ B { q 1 } )`, `p` and `q` parameters with no copy, `use` only reads. The join's value has an owner, which released what the caller still holds.
// Closed: a join that an arm gives such a literal is no lend of it. (`( use @ B { p 1 } )` and `( use { @ B { p 1 } } )` are.)
// AGORA-1861. ASan: heap-use-after-free.
// map: §7.6 | A2 | rejected | - | a literal over a borrowed parameter with no copy as an arm of an argument that is only read: released twice
$ `stdlib/core/string.nu`

: K { i n String t }

: B { K k i z }

% Drop K { @ drop K h → v { ( nurl_println_int . h n ) } }

@ mk i n → K { ^ @ K { n ( string_from `a text long enough for the heap` ) } }

@ use B b → i { ^ . . b k n }

@ f b c K p K q → i { ^ ( use ? c @ B { p 1 } @ B { q 1 } ) }

@ main → i { : K a ( mk 1 ) : K e ( mk 2 ) ( nurl_println_int ( f T a e ) ) ^ - . a n 1 }
