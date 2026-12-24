// field_given_a_view_of_an_earlier_one_with_a_destructor_in_a_callee: the same where a function stores the view into its caller's struct (AGORA-1535).
// map: §2.14 | A2 | rejected | - | …stored through an `inout` parameter
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: Tk { s v i n }

% Drop Tk { @ drop Tk t → v { ( nurl_print . t v ) ( nurl_println_int . t n ) } }

: N { i n String own }

% Drop N { @ drop N t → v { ( nurl_print `N` ) ( nurl_println_int . t n ) } }

@ mkn i n → N { ^ @ N { n ( string_from `n, on the heap, long enough` ) } }

@ str → String { ^ ( string_from `a text long enough for the heap ` ) }

: L { N p Tk t }

@ setv inout L l → v { = . l t @ Tk { ( string_data . . l p own ) 2 } }

@ main → i { : ~ L l @ L { ( mkn 1 ) @ Tk { `lit` 0 } } ( setv l ) ( nurl_println `body` ) ^ 0 }
