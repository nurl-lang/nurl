// element_pushed_with_a_view_of_a_sibling_in_a_field_of_a_parameter: the same through an `inout` struct's field (AGORA-1665).
// map: §2.14 | A2 | rejected | - | …into a field of an `inout` parameter
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: Tk { s v i n }

% Drop Tk { @ drop Tk t → v { ( nurl_print . t v ) ( nurl_println_int . t n ) } }

: N { i n String own }

% Drop N { @ drop N t → v { ( nurl_print `N` ) ( nurl_println_int . t n ) } }

@ mkn i n → N { ^ @ N { n ( string_from `n, on the heap, long enough` ) } }

@ str → String { ^ ( string_from `a text long enough for the heap ` ) }

: M { String buf s v }

% Drop M { @ drop M m → v { ( nurl_println . m v ) } }

@ mkm i n → M { : String b ( str ) : s p ( string_data b ) ^ @ M { b p } }

: R { ( Vec M ) t i n }

@ add inout R r → v { : s w . ( vec_at [M] . r t 0 ) v ( vec_push [M] . r t @ M { ( str ) w } ) }

@ main → i { : ~ R r @ R { ( vec_new [M] ) 0 } ( vec_push [M] . r t ( mkm 1 ) ) ( add r ) ^ 0 }
