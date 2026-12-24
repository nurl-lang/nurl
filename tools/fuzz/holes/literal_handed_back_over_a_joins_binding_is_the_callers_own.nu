// literal_handed_back_over_a_joins_binding_is_the_callers_own: `: S e ? c p ( mk )  ^ @ Box { e 1 }`: where the binding was given the parameter, the literal went back with p's value as the caller's own, and both released it. It is a copy there.
// map: §7.6 | A2 | runs-clean | - | AGORA-1692: a returned literal owns every field or lends every field
$ `stdlib/core/string.nu`

: S { String s i n }

: Box { S x i k }

@ mk i n → S { ^ @ S { ( string_from `a text of its own, long enough` ) n } }

@ f b c S p → Box { : S e ? c p ( mk 2 ) ^ @ Box { e 1 } }

@ main → i {
    : S p ( mk 1 )
    { : Box r ( f T p ) ( nurl_println_int ( string_len . . r x s ) ) }
    ^ ? > ( string_len . p s ) 0 0 1
}
