// closure_field_that_views_its_sibling_out_of_a_call_result_runs_clean: AGORA-2226 — `( ap . ( mk 3 ) f )`, `f` a closure that captured a view of the String beside it: the String was released before the closure ran: a use-after-free.
// map: §7.6 | A2 | runs-clean | - | AGORA-2226: a closure read out of a temporary may view what is beside it
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mks i n → String { : ~ String s ( string_new ) ( string_push_int s n ) ( string_push_str s ` a text of its own, long enough` ) ^ s }

: C { ( @ i i ) f String text }

@ mk i n → C { : String t ( mks n ) : s v ( string_data t ) ^ @ C { \ i x → i { ^ + x ( nurl_str_len v ) } t } }

@ ap ( @ i i ) f → i { ^ ( f 1 ) }

@ main → i { ( nurl_println_int ( ap . ( mk 3 ) f ) ) ^ 0 }
