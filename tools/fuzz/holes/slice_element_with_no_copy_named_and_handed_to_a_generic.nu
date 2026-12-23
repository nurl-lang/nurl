// slice_element_with_no_copy_named_and_handed_to_a_generic: `: G a . v k  ( keep [G] a )`, keep pushing its parameter into a Vec
// a is the slice's element where it is: the slice releases it, and a value with no copy cannot go to a callee that keeps it.
// map: §7.6 | A2 | rejected | - | AGORA-1456: guard, a first cut of the rule for slice elements took a for a value the function may own
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

: | G { Full H Bare }

@ mk i n → G { ^ @ G { Full @ H { n ( string_from `a text long enough to live on the heap` ) } } }

@ say G g → v { ?? g { Full h → { ( nurl_println ( string_data . h t ) ) } Bare → {} } }

@ keep [A] A x → i { : ( Vec A ) v ( vec_new [A] ) ( vec_push [A] v x ) ^ ( vec_len [A] v ) }

@ main → i {
    : [G v [G | ( mk 1 )]
    : i k 0
    : G a . v k
    ( nurl_println_int ( keep [G] a ) )
    ( say . v k )
    ^ 0
}
