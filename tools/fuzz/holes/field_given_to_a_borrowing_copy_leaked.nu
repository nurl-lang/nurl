// field_given_to_a_borrowing_copy_leaked: `: ~ R c ( vec_at [R] a 0 )  = . c r ( mk 7 )`, r a struct with no copy, a closure or a slice, or c in a closure's body: the new value was nobody's.
// map: §7.6 | A2 | runs-clean | - | AGORA-1749: a copy owns the field it is given, whatever its type, in a function's body and in a closure's
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: P { i n }

% Drop P { @ drop P e → v {} }

: E { String s P p }
: R { E e ( @ i ) f [i l i k }

@ mke i n → E { ^ @ E { ( string_from `on the heap, long enough to be there` ) @ P { n } } }

@ mkf i n → ( @ i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ \ → i { ^ ( vec_len [i] v ) } }

@ given ( Vec R ) a → v {
    : ~ R c ( vec_at [R] a 0 )
    = . c e ( mke 7 )
    = . c e ( mke 8 )
    = . c f ( mkf 7 )
    = . c l [i | 1 2]
    ( nurl_println_int + . . . c e p n . . c l length )
}

@ main → i {
    : ( Vec R ) a ( vec_new [R] )
    ( vec_push [R] a @ R { ( mke 5 ) ( mkf 5 ) [i | 1] 1 } )
    ( given a )
    : ( @ v ) g \ → v { : ~ R c ( vec_at [R] a 0 ) = . c e ( mke 9 ) = . c f ( mkf 9 ) ( nurl_println_int . . . c e p n ) }
    ( g )
    : R z ( vec_at [R] a 0 )
    ( nurl_println_int + . . . z e p n . . z l length )
    ^ 0
}
