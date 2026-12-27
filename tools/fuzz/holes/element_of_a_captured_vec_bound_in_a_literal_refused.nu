// element_of_a_captured_vec_bound_in_a_literal_refused: `\ → v { ?? ( vec_get [?K] v 0 ) { T a → { : B y @ B { a 1 } … } … } }`, `v` a Vec the closure captured. Nothing is taken out of a capture's container: `y` released the element, and `v` did.
// Closed: a literal is lent an element of a container that a closure captured, as a callee is.
// AGORA-1903. ASan: heap-use-after-free.
// map: §7.6 | A2 | rejected | - | an element of a captured Vec bound in a literal: released by the literal and by the Vec
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: K { i n String t }

% Drop K { @ drop K h → v { ( nurl_println_int . h n ) } }

: B { ? K f i z }

@ mk i n → ?K { ^ @ ?K { T @ K { n ( string_from `a text long enough for the heap` ) } } }

@ main → i {
    : ( Vec ? K ) v ( vec_new [? K] )
    ( vec_push [? K] v ( mk 1 ) )
    : ~ i r 0
    : ( @ v ) g \ → v { ?? ( vec_get [? K] v 0 ) { T a → { : B y @ B { a 1 } = r + r . y z } F → {} } }
    ( g )
    ^ - r 1
}
