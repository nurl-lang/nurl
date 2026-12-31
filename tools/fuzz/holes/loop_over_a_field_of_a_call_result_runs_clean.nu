// loop_over_a_field_of_a_call_result_runs_clean: AGORA-2225 — `~ q . ( mk 3 ) parts { … }`: neither the Vec nor what it was read out of was released after the loop: a leak.
// map: §7.6 | A2 | runs-clean | - | AGORA-2225: the loop releases what it alone has, when it ends, on break, return and panic
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mks i n → String { : ~ String s ( string_new ) ( string_push_int s n ) ( string_push_str s ` a text of its own, long enough` ) ^ s }

: A { ( Vec String ) parts String text }

@ mk i n → A { : ( Vec String ) v ( vec_new [String] ) ( vec_push [String] v ( mks n ) ) ^ @ A { v ( mks n ) } }

@ first i n → i { ~ q . ( mk n ) parts { ^ ( string_len q ) } ^ 0 }

@ main → i {
    ~ q . ( mk 3 ) parts { ( nurl_println ( string_data q ) ) }
    ~ q . ( mk 3 ) parts { ? > ( string_len q ) 3 { break } {} }
    ( nurl_println_int ( first 3 ) )
    ^ 0
}
