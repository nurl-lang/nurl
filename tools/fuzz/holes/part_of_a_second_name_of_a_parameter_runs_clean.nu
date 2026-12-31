// part_of_a_second_name_of_a_parameter_runs_clean: AGORA-2213 — `: H q h  ^ q` hands back the parameter `h`, its caller's: `( part ( named q ) )` was refused as a part of a temporary, and `( named ( mkh 7 ) )` as well.
// map: §7.6 | A2 | runs-clean | - | AGORA-2213: a second name of a parameter handed back is that parameter
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`

@ mks i n → String { : ~ String s ( string_new ) ( string_push_int s n ) ( string_push_str s ` a text of its own, long enough` ) ^ s }

: Lock { String t }

% Drop Lock { @ drop Lock l → v {} }

: H { Lock l i k }

@ mkh i n → H { ^ @ H { @ Lock { ( mks n ) } n } }

@ whole H h → H { ^ h }

@ part H h → Lock { ^ . h l }

@ named H h → H { : H q h ^ q }

@ show H h → v { ( nurl_println ( string_data . . h l t ) ) }

@ main → i { : H q ( mkh 7 ) ( nurl_println ( string_data . ( part ( named q ) ) t ) ) ( show ( named ( mkh 8 ) ) ) ^ 0 }
