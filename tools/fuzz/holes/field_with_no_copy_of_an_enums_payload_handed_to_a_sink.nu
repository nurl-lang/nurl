// field_with_no_copy_of_an_enums_payload_handed_to_a_sink: `?? e { Full x → ( eat . x o ) … }`, a field that cannot be copied
// An enum of the program goes on holding the payload its arm is lent, and releases the field too.
// map: §7.6 | A2 | rejected | - | AGORA-1499: a result field so handed over was released twice
$ `stdlib/core/string.nu`

: D { i n String t }

% Drop D { @ drop D d → v { ( nurl_print `drop ` ) ( nurl_println_int . d n ) } }

@ mkd i n → D { ^ @ D { n ( string_from `a value long enough for the heap` ) } }

: W { ! i D o String s }

@ mkw i n → W { ^ @ W { @ !i D { F ( mkd n ) } ( string_from `the struct's other field` ) } }

@ eat sink ! i D o → v {}

: | En { Full W None }

@ run b c → v {
    : En e @ En { Full ( mkw 1 ) }
    ?? e { Full x → ( eat . x o ) None → {} }
}

@ main → i { ( run T ) ^ 0 }
