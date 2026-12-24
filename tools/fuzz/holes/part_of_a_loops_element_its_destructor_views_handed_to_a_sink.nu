// part_of_a_loops_element_its_destructor_views_handed_to_a_sink: the loop released what was left of the element at the end of the round, and a destructor there read its view of the text that had gone to the `sink`: use after free (beside AGORA-1535).
// Closed: refused where the part is taken (fe_part_viewed).
// map: §2.14 | A2 | rejected | - | a part of a loop's element, viewed by the destructor of what is left
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: Tk { s v i n }

% Drop Tk { @ drop Tk t → v { ( nurl_print . t v ) ( nurl_println_int . t n ) } }

: N { i n String own }

% Drop N { @ drop N t → v { ( nurl_print `N` ) ( nurl_println_int . t n ) } }

@ mkn i n → N { ^ @ N { n ( string_from `n, on the heap, long enough` ) } }

@ str → String { ^ ( string_from `a text long enough for the heap ` ) }

: L { String buf Tk t }

@ mk → L { : String b ( str ) : Tk t @ Tk { ( string_data b ) 1 } ^ @ L { b t } }

@ eat sink String x → i { ^ ( string_len x ) }

@ eatt sink Tk x → i { ^ . x n }

@ main → i { : ( Vec L ) v ( vec_new [L] ) ( vec_push [L] v ( mk ) ) ~ x v { ( nurl_println_int ( eat . x buf ) ) } ^ 0 }
