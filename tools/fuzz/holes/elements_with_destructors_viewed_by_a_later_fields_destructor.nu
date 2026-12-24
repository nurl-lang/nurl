// elements_with_destructors_viewed_by_a_later_fields_destructor: the same where the viewed field is a Vec whose elements have destructors (AGORA-1535).
// map: §2.14 | A2 | rejected | - | …of the elements of a Vec field
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: Tk { s v i n }

% Drop Tk { @ drop Tk t → v { ( nurl_print . t v ) ( nurl_println_int . t n ) } }

: N { i n String own }

% Drop N { @ drop N t → v { ( nurl_print `N` ) ( nurl_println_int . t n ) } }

@ mkn i n → N { ^ @ N { n ( string_from `n, on the heap, long enough` ) } }

@ str → String { ^ ( string_from `a text long enough for the heap ` ) }

: L { ( Vec N ) ns Tk t }

@ mk → L { : ( Vec N ) ns ( vec_new [N] ) ( vec_push [N] ns ( mkn 1 ) ) : s w ( string_data . ( vec_at [N] ns 0 ) own ) : Tk t @ Tk { w 1 } ^ @ L { ns t } }

@ main → i { : L l ( mk ) ( nurl_println `body` ) ^ 0 }
