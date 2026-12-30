// raw_field_given_a_temporary_the_call_hands_back: `@ R { ( same ( nurl_str_int n ) ) 1 }`, `same` handing back its argument
// The string made for the call was owned by nobody once the field held it: a leak.
// map: §2.13 | A2 | rejected | - | AGORA-2082: a call's own temporary handed back into a raw string field
$ `stdlib/core/string.nu`

: R { s t i n }

@ same s x → s { ^ x }

@ mk i n → R { ^ @ R { ( same ( nurl_str_int n ) ) 1 } }

@ main → i {
    : R r ( mk 1234567 )
    ( nurl_println . r t )
    ^ 0
}
