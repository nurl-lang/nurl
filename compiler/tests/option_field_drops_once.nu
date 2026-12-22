// option_field_drops_once.nu — an option or a result of a value with a `% Drop`
// of its own runs that destructor once per value made, whichever way the
// payload is read (AGORA-1446): by position out of a binding, a call's result
// or a literal, its tag alone, handed to a `sink`, matched out of a field, or
// lent back out of an `inout` parameter's field. Each line prints the values
// made and the values dropped, which are the same number. (A payload read out
// of a call's result was never dropped, and a tag read left the whole behind;
// the field handed back was dropped by its struct and by the result.)

$ `stdlib/core/string.nu`

: ~ i g_made 0
: ~ i g_dropped 0

: H { i n String t }

% Drop H { @ drop sink H h → v { = g_dropped + g_dropped 1 } }

: W { ? H o i n }

: L { H o i n }

: E { ! H String o i n }

@ mkh → H { = g_made + g_made 1 ^ @ H { g_made ( string_from `some text on the heap, not a short one` ) } }

@ mko → ?H { ^ @ ?H { T ( mkh ) } }

@ non → ?H { ^ @ ?H { F } }

@ mkw → W { ^ @ W { ( mko ) 1 } }

@ mke b ok → E {
    ? ok { ^ @ E { @ !H String { T ( mkh ) } 1 } } {}
    ^ @ E { @ !H String { F ( string_from `an error text on the heap, not a short one` ) } 1 }
}

@ eat sink H h → i { ^ . h n }

@ rd H h → i { ^ . h n }

@ rdo ? H o → i { ^ ?? o { T x → . x n F → 0 } }

@ report s what → v {
    ( nurl_print what ) ( nurl_print ` ` ) ( nurl_print ( nurl_str_int g_made ) )
    ( nurl_print ` ` ) ( nurl_println_int g_dropped )
    = g_made 0
    = g_dropped 0
}

// Out of a call's result.
@ tmp_tag → i { ? . ( mko ) 0 { ^ 1 } {} ^ 0 }

@ tmp_bind → i { : H x . ( mko ) 1 ^ . x n }

@ tmp_ret → H { : H x . ( mko ) 1 ^ x }

@ tmp_sink → i { : H x . ( mko ) 1 ^ ( eat x ) }

@ tmp_lent → i { ^ ( rd . ( mko ) 1 ) }

@ tmp_err b ok → i { ^ ( string_len . . ( mke ok ) o 2 ) }

// Out of a binding, and out of a struct's field.
@ bind_lent → i { : ?H r ( mko ) ^ ( rd . r 1 ) }

@ whole_lent → i { : W r ( mkw ) ^ ( rdo . r o ) }

@ arm_lent → i { : W r ( mkw ) ^ ?? . r o { T x → ( rd x ) F → 0 } }

@ arm_ret → H { : ?H r ( mko ) ^ ?? r { T x → x F → ( mkh ) } }

@ arm_result b ok → i { : E r ( mke ok ) ^ ?? . r o { T x → ( rd x ) F e → ( string_len e ) } }

// A literal as an argument, whose option field it alone holds.
@ look W w → i { ^ . w n }

@ lit_arg → i { ^ ( look @ W { ( mko ) 7 } ) }

@ lit_none → i { ^ ( look @ W { ( non ) 7 } ) }

// A field of an `inout` parameter, handed back and only looked at.
@ field_of inout L l → H { ^ . l o }

@ inout_lent → i { : ~ L l @ L { ( mkh ) 1 } ^ . ( field_of l ) n }

// A field given another value under a binding of it.
@ replaced → i {
    : ~ W r ( mkw )
    : ?H o . r o
    = . r o ( mko )
    ^ + ( rdo o ) ( rdo . r o )
}

@ main → i {
    : ~ i s 0
    = s + s ( tmp_tag ) ( report `tmp_tag` )
    = s + s ( tmp_bind ) ( report `tmp_bind` )
    { : H x ( tmp_ret ) = s + s . x n } ( report `tmp_ret` )
    = s + s ( tmp_sink ) ( report `tmp_sink` )
    = s + s ( tmp_lent ) ( report `tmp_lent` )
    = s + s ( tmp_err F ) ( report `tmp_err` )
    = s + s ( bind_lent ) ( report `bind_lent` )
    = s + s ( whole_lent ) ( report `whole_lent` )
    = s + s ( arm_lent ) ( report `arm_lent` )
    { : H x ( arm_ret ) = s + s . x n } ( report `arm_ret` )
    = s + s ( arm_result T ) ( report `arm_result T` )
    = s + s ( arm_result F ) ( report `arm_result F` )
    = s + s ( lit_arg ) ( report `lit_arg` )
    = s + s ( lit_none ) ( report `lit_none` )
    = s + s ( inout_lent ) ( report `inout_lent` )
    = s + s ( replaced ) ( report `replaced` )
    ( nurl_println_int s )
    ^ 0
}
