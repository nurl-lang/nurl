// field_that_views_its_sibling_out_of_a_call_result_runs_clean: AGORA-2226 — `( nurl_println . ( mk 3 ) v )`, `v` a view of the String beside it: the rest of the temporary was released at the read, before the call that was given the field: a use-after-free.
// map: §7.6 | A2 | runs-clean | - | AGORA-2226: a field that may view what a read of it leaves behind keeps the temporary whole to the end of its scope
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mks i n → String { : ~ String s ( string_new ) ( string_push_int s n ) ( string_push_str s ` a text of its own, long enough` ) ^ s }

: Z1 { s v String text }

@ mk i n → Z1 { : String t ( mks n ) : s v ( string_data t ) ^ @ Z1 { v t } }

@ main → i { ( nurl_println . ( mk 3 ) v ) ^ 0 }
