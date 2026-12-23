// field_with_no_copy_but_an_empty_value_is_handed_over_runs_clean: an option or a result field that cannot be copied, handed to a `sink` out of the struct that owns it
// The field is left with a value that owns nothing (None; of a result, the side without a destructor), and the struct releases the rest of itself: every destructor runs once. By its path, through a name, out of a struct in a struct, out of an option's payload and out of a call's result. The option was refused.
// map: §7.6 | A2 | runs-clean | - | AGORA-1499: an option field that cannot be copied was refused where a result field was not
$ `stdlib/core/string.nu`

: D { i n String t }

% Drop D { @ drop D d → v { ( nurl_print `drop ` ) ( nurl_println_int . d n ) } }

@ mkd i n → D { ^ @ D { n ( string_from `a value long enough for the heap` ) } }

: W { ? D o ! i D r String s }

: Outer { i a W w }

@ mkw i n → W {
    ^ @ W { @ ?D { T ( mkd n ) } @ !i D { F ( mkd + n 1 ) } ( string_from `the struct's other field` ) }
}

@ eato sink ? D o → v { ( nurl_println `took an option` ) }

@ eatr sink ! i D r → v { ( nurl_println `took a result` ) }

@ by_path → v { : W w ( mkw 10 ) ( eato . w o ) ( eatr . w r ) }

@ by_name → v {
    : W w ( mkw 20 )
    : ?D o . w o
    ( eato o )
    : ~ ! i D r . w r
    ( eatr r )
}

@ nested → v { : Outer z @ Outer { 1 ( mkw 30 ) } ( eato . . z w o ) ( eatr . . z w r ) }

@ payload → v {
    : ?W p @ ?W { T ( mkw 40 ) }
    ?? p { T x → { ( eato . x o ) ( eatr . x r ) } F → {} }
}

@ of_a_call → v { ( eato . ( mkw 50 ) o ) : !i D r . ( mkw 60 ) r ( eatr r ) }

@ main → i { ( by_path ) ( by_name ) ( nested ) ( payload ) ( of_a_call ) ^ 0 }
