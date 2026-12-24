// literal_with_a_destructor_viewing_its_neighbour_only_lent_runs_clean: a literal lent to a call releases nothing: the bindings it names stay their owners' (beside AGORA-1535).
// map: §2.14 | A2 | runs-clean | - | …in a literal that is only lent
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: Tk { s v i n }

% Drop Tk { @ drop Tk t → v { ( nurl_print . t v ) ( nurl_println_int . t n ) } }

: N { i n String own }

% Drop N { @ drop N t → v { ( nurl_print `N` ) ( nurl_println_int . t n ) } }

@ mkn i n → N { ^ @ N { n ( string_from `n, on the heap, long enough` ) } }

@ str → String { ^ ( string_from `a text long enough for the heap ` ) }

: L { N p Tk t }

@ show L x → v { ( nurl_println . . x t v ) }

@ main → i { : N p ( mkn 1 ) : Tk t @ Tk { ( string_data . p own ) 2 } ( show @ L { p t } ) ( nurl_println `body` ) ^ 0 }
