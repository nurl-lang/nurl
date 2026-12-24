// element_pushed_with_a_view_of_a_sibling_no_destructor_reads_runs_clean: the destructor does not name the view, so nothing reads it at the release (beside AGORA-1665).
// map: §2.14 | A2 | runs-clean | - | …one whose destructor does not read the view
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: Tk { s v i n }

% Drop Tk { @ drop Tk t → v { ( nurl_print . t v ) ( nurl_println_int . t n ) } }

: N { i n String own }

% Drop N { @ drop N t → v { ( nurl_print `N` ) ( nurl_println_int . t n ) } }

@ mkn i n → N { ^ @ N { n ( string_from `n, on the heap, long enough` ) } }

@ str → String { ^ ( string_from `a text long enough for the heap ` ) }

: M { String buf s v i n }

% Drop M { @ drop M m → v { ( nurl_println_int . m n ) } }

@ mkm i n → M { : String b ( str ) : s p ( string_data b ) ^ @ M { b p n } }

@ main → i { : ( Vec M ) t ( vec_new [M] ) ( vec_push [M] t ( mkm 1 ) ) : s w . ( vec_at [M] t 0 ) v ( vec_push [M] t @ M { ( str ) w 2 } ) ^ 0 }
