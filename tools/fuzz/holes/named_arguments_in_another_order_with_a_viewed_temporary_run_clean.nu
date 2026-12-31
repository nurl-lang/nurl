// named_arguments_in_another_order_with_a_viewed_temporary_run_clean: AGORA-2213 — `( two b: ( mks 7 ) a: 1 )`, the result a view of `b`: refused, though it is right and the same call in order was accepted.
// map: §7.6 | A2 | runs-clean | - | AGORA-2213: a named argument leaves its temporaries as one in its place does
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mks i n → String { : ~ String s ( string_new ) ( string_push_int s n ) ( string_push_str s ` a text of its own, long enough` ) ^ s }

@ two i a String b → s { ^ ( string_data b ) }

@ main → i { ( nurl_println ( two b : ( mks 7 ) a : 1 ) ) ^ 0 }
