// payload_with_a_destructor_viewed_by_a_later_payloads_destructor: the same for two payloads of one variant (AGORA-1535).
// map: §2.14 | A2 | rejected | - | …of a variant's payloads
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: Tk { s v i n }

% Drop Tk { @ drop Tk t → v { ( nurl_print . t v ) ( nurl_println_int . t n ) } }

: N { i n String own }

% Drop N { @ drop N t → v { ( nurl_print `N` ) ( nurl_println_int . t n ) } }

@ mkn i n → N { ^ @ N { n ( string_from `n, on the heap, long enough` ) } }

@ str → String { ^ ( string_from `a text long enough for the heap ` ) }

: | E { A N Tk B }

@ mk → E { : N p ( mkn 1 ) : Tk t @ Tk { ( string_data . p own ) 1 } ^ @ E { A p t } }

@ main → i { : E l ( mk ) ( nurl_println `body` ) ^ 0 }
