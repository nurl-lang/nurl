// inout_parameter_with_no_copy_handed_back_lends_the_callers_value: `@ f inout H a → H { … }`, H with a `% Drop`: `^ ( id a )`, `^ ? c y ( mk 3 )` with y a second name, `= y a  ^ y`, and `= a ( mk 6 )  ^ a` said that the result was the caller's own; it released it, and its owner did again.
// Under its own name and others, through a call, a join, an assignment on one path, and after it was given another value. Each value's destructor runs once.
// map: §2.4 | A2 | runs-clean | - | AGORA-1530: what an `inout` parameter holds is its caller's at every return, unless the function consumes it
$ `stdlib/core/string.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_print `gone ` ) ( nurl_println_int . h n ) } }

@ mk i n → H { ^ @ H { n ( string_from `a text long enough for the heap` ) } }

@ id H x → H { ^ x }

@ eat sink H x → v {}

@ itself inout H a → H { ^ a }

@ through_a_call inout H a → H { ^ ( id a ) }

@ second inout H a → H {
    : H y a
    : H z y
    ^ z
}

@ call_of_a_second inout H a → H {
    : H y a
    ^ ( id y )
}

@ joined inout H a b c → H {
    : H y a
    ^ ? c y ( mk 3 )
}

@ assigned inout H a b c → H {
    : ~ H y ( mk 2 )
    ? c { = y a } {}
    ^ y
}

@ replaced inout H a → H {
    = a ( mk 6 )
    ^ a
}

@ consumed_on_a_path inout H a b c → H {
    ? c { ( eat a ) ^ ( mk 8 ) } {}
    ^ a
}

@ main → i {
    : ~ H p ( mk 1 )
    { : H r ( itself p ) ( nurl_println_int . r n ) }
    { : H r ( through_a_call p ) ( nurl_println_int . r n ) }
    { : H r ( second p ) ( nurl_println_int . r n ) }
    { : H r ( call_of_a_second p ) ( nurl_println_int . r n ) }
    { : H r ( joined p T ) ( nurl_println_int . r n ) }
    { : H r ( joined p F ) ( nurl_println_int . r n ) }
    { : H r ( assigned p T ) ( nurl_println_int . r n ) }
    { : H r ( assigned p F ) ( nurl_println_int . r n ) }
    { : H r ( replaced p ) ( nurl_println_int . r n ) }
    ( nurl_println_int . p n )
    { : H r ( consumed_on_a_path p F ) ( nurl_println_int . r n ) }
    : ~ H q ( mk 7 )
    { : H r ( consumed_on_a_path q T ) ( nurl_println_int . r n ) }
    ^ 0
}
