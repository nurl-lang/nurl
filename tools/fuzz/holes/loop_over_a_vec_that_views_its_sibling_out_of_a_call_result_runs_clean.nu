// loop_over_a_vec_that_views_its_sibling_out_of_a_call_result_runs_clean: AGORA-2226 — `~ q . ( mk 3 ) names { … }`, the elements views of the String beside the Vec: it was released before the first round: a use-after-free.
// map: §7.6 | A2 | runs-clean | - | AGORA-2226: the loop over a field of a temporary has the whole of it
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mks i n → String { : ~ String s ( string_new ) ( string_push_int s n ) ( string_push_str s ` a text of its own, long enough` ) ^ s }

: A { ( Vec s ) names String text }

@ mk i n → A { : String t ( mks n ) : ( Vec s ) v ( vec_new [s] ) ( vec_push [s] v ( string_data t ) ) ^ @ A { v t } }

@ main → i { ~ q . ( mk 3 ) names { ( nurl_println q ) } ^ 0 }
