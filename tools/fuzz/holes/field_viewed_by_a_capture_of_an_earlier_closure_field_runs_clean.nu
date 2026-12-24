// field_viewed_by_a_capture_of_an_earlier_closure_field_runs_clean: the closure is declared before the text, so its environment goes first (beside AGORA-1535).
// map: §2.14 | A2 | runs-clean | - | …of a closure field declared first
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: Tk { s v i n }

% Drop Tk { @ drop Tk t → v { ( nurl_print . t v ) ( nurl_println_int . t n ) } }

: N { i n String own }

% Drop N { @ drop N t → v { ( nurl_print `N` ) ( nurl_println_int . t n ) } }

@ mkn i n → N { ^ @ N { n ( string_from `n, on the heap, long enough` ) } }

@ str → String { ^ ( string_from `a text long enough for the heap ` ) }

: L { ( @ i ) f String p }

@ mkc sink Tk t → ( @ i ) { ^ \ → i { ^ . t n } }

@ mk → L { : String p ( str ) : Tk t @ Tk { ( string_data p ) 2 } ^ @ L { ( mkc t ) p } }

@ main → i { : L l ( mk ) ( nurl_println `body` ) ^ 0 }
