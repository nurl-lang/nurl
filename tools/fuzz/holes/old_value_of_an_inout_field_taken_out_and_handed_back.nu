// old_value_of_an_inout_field_taken_out_and_handed_back: `@ get inout W w → ?H { : ?H o . w o  = . w o @ ?H { F }  ^ o }`, H with a `% Drop`: the store hands the field's old value to `o`, and the return said it was lent. By how the caller used the result it was never released, or released twice.
// Bound, matched, given to a `sink`, pushed, put into a literal and dropped at once; early out on another path; of a field that is a struct.
// map: §2.4, §7.6 | A2 | runs-clean | - | AGORA-1767: what a store hands to a name is that name's to give
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_print `gone ` ) ( nurl_println_int . h n ) } }

: W { ? H o i n }

: X { H h i n }

@ mk i n → H { ^ @ H { n ( string_from `a text long enough for the heap` ) } }

@ eat sink H h → v { ( nurl_println_int . h n ) }

@ get inout W w → ?H {
    : ?H o . w o
    = . w o @ ?H { F }
    ^ o
}

@ get_unless inout W w b c → ?H {
    ? c { ^ @ ?H { F } } {}
    : ?H o . w o
    = . w o @ ?H { F }
    ^ o
}

@ replace inout X x sink H n → H {
    : H o . x h
    = . x h n
    ^ o
}

@ fill inout W w i n → v { = . w o @ ?H { T ( mk n ) } }

@ main → i {
    : ~ W w @ W { @ ?H { T ( mk 1 ) } 1 }
    ( get w )
    ( fill w 2 )
    : ?H o ( get w )
    ?? o { T h → { ( nurl_println_int . h n ) } F → {} }
    ( fill w 3 )
    ?? ( get w ) { T h → { ( eat h ) } F → {} }
    ( fill w 4 )
    : ~ ( Vec H ) v ( vec_new [H] )
    ?? ( get w ) { T h → { ( vec_push [H] v h ) } F → {} }
    ( fill w 5 )
    : H x ?? ( get w ) { T h → h F → ( mk 0 ) }
    ( nurl_println_int . x n )
    ( fill w 6 )
    : W z @ W { ( get w ) 2 }
    ( nurl_println_int ?? . z o { T h → . h n F → 0 } )
    ( fill w 7 )
    ( nurl_println_int ?? ( get_unless w T ) { T h → . h n F → 0 } )
    ( nurl_println_int ?? ( get_unless w F ) { T h → . h n F → 0 } )
    : ~ X y @ X { ( mk 8 ) 1 }
    : H old ( replace y ( mk 9 ) )
    ( nurl_println_int + * 10 . old n . . y h n )
    ^ 0
}
