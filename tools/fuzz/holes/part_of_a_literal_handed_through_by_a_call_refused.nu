// part_of_a_literal_handed_through_by_a_call_refused: AGORA-2213 — `( part ( whole @ H { … } ) )`: the literal goes on as the result of `whole`, and `part` lends a part of it: the rest leaked.
// map: §7.6 | A2 | rejected | - | AGORA-2213: a literal that a call hands on is a temporary
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`

@ mks i n → String { : ~ String s ( string_new ) ( string_push_int s n ) ( string_push_str s ` a text of its own, long enough` ) ^ s }

: Lock { String t }

% Drop Lock { @ drop Lock l → v {} }

: H { Lock l i k }

@ mkh i n → H { ^ @ H { @ Lock { ( mks n ) } n } }

@ whole H h → H { ^ h }

@ part H h → Lock { ^ . h l }

@ main → i { ( nurl_println ( string_data . ( part ( whole @ H { @ Lock { ( mks 7 ) } 7 } ) ) t ) ) ^ 0 }
