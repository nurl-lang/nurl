// result_of_two_types_with_a_tag_in_a_binding_is_refused: AGORA-1566, found by hand.
// map: §6.1 | A1 | rejected | - | the value after the tag fits one side at most: with T it was an empty String nobody made
$ `stdlib/core/string.nu`

@ f b c → !String i { ^ @ !String i { c 5 } }

@ main → i { ^ ?? ( f T ) { T s → ( string_len s ) F e → e } }
