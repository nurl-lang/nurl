// part_of_a_loops_element_no_destructor_views_handed_to_a_sink_runs_clean: a part no destructor of the element views may go (beside AGORA-1535).
// map: §2.14 | A2 | runs-clean | - | …a part nothing views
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

@ eatl sink L x → i { ^ . . x t n }

: M { String other L l }

@ main → i { : ( Vec M ) v ( vec_new [M] ) ( vec_push [M] v @ M { ( str ) ( mk ) } ) ~ x v { ( nurl_println_int ( eat . x other ) ) } ^ 0 }
