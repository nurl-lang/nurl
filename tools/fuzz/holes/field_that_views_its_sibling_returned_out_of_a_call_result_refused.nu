// field_that_views_its_sibling_returned_out_of_a_call_result_refused: AGORA-2226 — `^ . ( mk n ) v`, `v` a view of the String beside it: that one ends with the function.
// map: §7.6 | A2 | rejected | - | AGORA-2226: a view of a temporary does not leave the function the temporary is in
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mks i n → String { : ~ String s ( string_new ) ( string_push_int s n ) ( string_push_str s ` a text of its own, long enough` ) ^ s }

: Z1 { s v String text }

@ mk i n → Z1 { : String t ( mks n ) : s v ( string_data t ) ^ @ Z1 { v t } }

@ out i n → s { ^ . ( mk n ) v }

@ main → i { ( nurl_println ( out 3 ) ) ^ 0 }
