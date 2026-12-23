// field_with_no_copy_of_what_a_call_lent_handed_to_a_sink: `( eat . ( same w ) o )`, a field that cannot be copied
// The struct the call hands back is lent, and its owner releases the field too.
// map: §7.6 | A2 | rejected | - | AGORA-1499: a result field so handed over was released twice
$ `stdlib/core/string.nu`

: D { i n String t }

% Drop D { @ drop D d → v { ( nurl_print `drop ` ) ( nurl_println_int . d n ) } }

@ mkd i n → D { ^ @ D { n ( string_from `a value long enough for the heap` ) } }

: W { ! i D o String s }

@ mkw i n → W { ^ @ W { @ !i D { F ( mkd n ) } ( string_from `the struct's other field` ) } }

@ eat sink ! i D o → v {}

@ same W w → W { ^ w }

@ run b c → v {
    : W w ( mkw 1 )
    ( eat . ( same w ) o )
}

@ main → i { ( run T ) ^ 0 }
