// payload_of_a_temporary_lent_through_a_join_read_after_it: `?? ( mke ) { V a → + ( us ? c a ( mk ) ) ( us a ) … }`, the payload with a destructor and no copy: the join's value takes it out of the temporary, and ends with the call.
// map: §2.2, §7.6 | A2 | rejected | - | AGORA-1871
$ `stdlib/core/string.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_println_int . h n ) } }

: | EN { V H W i }

@ mk i n → H { ^ @ H { n ( string_from `a text long enough for the heap` ) } }

@ us H x → i { ^ ( string_len . x t ) }

@ f b c → i {
    ^ ?? @ EN { V ( mk 1 ) } { V a → + ( us ? c a ( mk 2 ) ) ( us a ) W a → a }
}

@ main → i {
    ( nurl_println_int ( f T ) )
    ^ 0
}
