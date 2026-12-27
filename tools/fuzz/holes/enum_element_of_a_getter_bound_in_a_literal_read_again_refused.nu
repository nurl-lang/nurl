// enum_element_of_a_getter_bound_in_a_literal_read_again_refused: `?? ( vec_get [G] v 0 ) { T a → { : B y @ B { a 1 } … } }`, twice. The first took the element out of the Vec, and the zeros left there are G's first variant with no value in it.
// Closed: an element with no copy whose zeros are no value of its type stays in its container.
// AGORA-1903. ASan: SEGV on a null read.
// map: §7.6 | A2 | rejected | - | an enum element that a getter lent, taken by a literal: the next read of its place read a variant with no value
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: K { i n String t }

% Drop K { @ drop K h → v { ( nurl_println_int . h n ) } }

: | G { Full K Bare i }

: B { G f i z }

@ read B x → i { ^ ?? . x f { Full k → ( string_len . k t ) Bare n → n } }

@ main → i {
    : ( Vec G ) v ( vec_new [G] )
    ( vec_push [G] v @ G { Full @ K { 1 ( string_from `a text long enough for the heap` ) } } )
    : ~ i r 0
    : ~ i k 0
    ~ < k 2 {
        = k + k 1
        ?? ( vec_get [G] v 0 ) { T a → { : B y @ B { a 1 } = r + r ( read y ) } F → {} }
    }
    ^ - r 62
}
