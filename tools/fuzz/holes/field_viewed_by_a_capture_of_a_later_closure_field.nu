// field_viewed_by_a_capture_of_a_later_closure_field: a closure field's environment is released after the text its captured value views, and runs that value's destructor (AGORA-1535).
// map: §2.14 | A2 | rejected | - | …by a value a closure field captured
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: Tk { s v i n }

% Drop Tk { @ drop Tk t → v { ( nurl_print . t v ) ( nurl_println_int . t n ) } }

: N { i n String own }

% Drop N { @ drop N t → v { ( nurl_print `N` ) ( nurl_println_int . t n ) } }

@ mkn i n → N { ^ @ N { n ( string_from `n, on the heap, long enough` ) } }

@ str → String { ^ ( string_from `a text long enough for the heap ` ) }

: L { String p ( @ i ) f }

@ mk → L { : String p ( str ) : Tk t @ Tk { ( string_data p ) 2 } ^ @ L { p \ → i { ^ . t n } } }

@ main → i { : L l ( mk ) ( nurl_println `body` ) ^ 0 }
