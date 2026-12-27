// `( eat a ( string_len a ) )`, `a` an `inout` parameter, a second name of one, a field, or what a join or a
// block ends in: an argument is given to the call when every argument has been evaluated. The place was emptied
// as soon as the first argument was read, and the one after it read an empty value (AGORA-1917).
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }
: S { String x i k }

% Drop H { @ drop H h → v { ( nurl_print `gone ` ) ( nurl_println_int . h n ) } }

@ text → String { ^ ( string_from `a text long enough for the heap` ) }

@ mk i n → ?H { ^ @ ?H { T @ H { n ( text ) } } }

@ us ? H x → i { ^ ?? x { T q → . q n F → 0 } }

@ eat sink String x i y → i { ^ + ( string_len x ) y }

@ eat_h sink ? H x i y → i { ^ + ( us x ) y }

@ hand_on String x i y → i { ^ ( eat x y ) }

@ keep ( Vec ? H ) v ? H x i y → i {
    ( vec_push [? H] v x )
    ^ y
}

@ own_name inout String a → i { ^ ( eat a ( string_len a ) ) }

@ second_name inout String a → i {
    : String z a
    ^ ( eat z ( string_len a ) )
}

@ join b c inout String a → i { ^ ( eat ? c a ( text ) ( string_len a ) ) }

@ block inout String a → i { ^ ( eat { a } ( string_len a ) ) }

@ nested inout String a → i { ^ ( eat a ( eat ( string_from `ab` ) ( string_len a ) ) ) }

@ own_name_h inout ? H a → i { ^ ( eat_h a ( us a ) ) }

@ second_name_h inout ? H a → i {
    : ?H z a
    ^ ( eat_h z ( us a ) )
}

@ kept inout ? H a → i {
    : ( Vec ? H ) v ( vec_new [? H] )
    ^ ( keep v a ( us a ) )
}

@ field → i {
    : ~ S w @ S { ( text ) 1 }
    : i r ( eat . w x ( string_len . w x ) )
    : ~ S u @ S { ( text ) 1 }
    ^ + r ( hand_on . u x ( string_len . u x ) )
}

@ main → i {
    : ~ String a ( text )
    ( nurl_println_int ( own_name a ) )
    = a ( text )
    ( nurl_println_int ( second_name a ) )
    = a ( text )
    ( nurl_println_int ( join T a ) )
    = a ( text )
    ( nurl_println_int ( block a ) )
    = a ( text )
    ( nurl_println_int ( nested a ) )
    ( nurl_println_int ( field ) )
    : ~ ? H p ( mk 1 )
    ( nurl_println_int ( own_name_h p ) )
    = p ( mk 2 )
    ( nurl_println_int ( second_name_h p ) )
    = p ( mk 3 )
    ( nurl_println_int ( kept p ) )
    ^ 0
}
