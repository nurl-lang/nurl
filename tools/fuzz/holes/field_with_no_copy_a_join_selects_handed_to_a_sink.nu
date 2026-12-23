// field_with_no_copy_a_join_selects_handed_to_a_sink: `( eat ? c . w o . u o )`, a field that cannot be copied
// What the join holds is a copy of the field: emptying it leaves the struct its value, and both release it.
// map: §7.6 | A2 | rejected | - | AGORA-1499: a result field so handed over was released twice
$ `stdlib/core/string.nu`

: D { i n String t }

% Drop D { @ drop D d → v { ( nurl_print `drop ` ) ( nurl_println_int . d n ) } }

@ mkd i n → D { ^ @ D { n ( string_from `a value long enough for the heap` ) } }

: W { ! i D o String s }

@ mkw i n → W { ^ @ W { @ !i D { F ( mkd n ) } ( string_from `the struct's other field` ) } }

@ eat sink ! i D o → v {}

@ run b c → v {
    : W w ( mkw 1 )
    : W u ( mkw 2 )
    ( eat ? c . w o . u o )
}

@ main → i { ( run T ) ^ 0 }
