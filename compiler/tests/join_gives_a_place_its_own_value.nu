// `= x ? c x ( mk )`, `= . w f ? c ( mk ) . w f`: a join that lends a place the value it
// holds leaves it there, whole, and one that lends it another copies that in. Copied out
// and back on every run, a loop with such a line took time by the square (AGORA-1482):
// here, 20000 rounds over a Vec that grows to 20000.
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: W { ( Vec i ) f ( Vec i ) g }

: N { W w String s }

@ vv i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ mw i n → W { ^ @ W { ( vv n ) ( vv n ) } }

@ say s name i n → v { ( nurl_print name ) ( nurl_print ` ` ) ( nurl_println_int n ) }

@ binding i n → i {
    : ~ ( Vec i ) x ( vec_new [i] )
    : ~ i k 0
    ~ < k n {
        ( vec_push [i] x k )
        = x ? < k 0 ( vec_new [i] ) x
        = k + k 1
    }
    ^ ( vec_len [i] x )
}

@ text i n → i {
    : ~ String x ( string_new )
    : ~ i k 0
    ~ < k n {
        ( string_push_char x 65 )
        = x ? < k 0 ( string_new ) x
        = k + k 1
    }
    ^ ( string_len x )
}

@ field i n → i {
    : ~ W w ( mw 1 )
    : ~ i k 1
    ~ < k n {
        ( vec_push [i] . w f k )
        = . w f ? < k 0 ( vec_new [i] ) . w f
        = k + k 1
    }
    ^ ( vec_len [i] . w f )
}

@ deep i n → i {
    : ~ N x @ N { ( mw 1 ) ( string_from `a text long enough for the heap` ) }
    : ~ i k 1
    ~ < k n {
        ( vec_push [i] . . x w g k )
        = . . x w g ? < k 0 ( vec_new [i] ) . . x w g
        = k + k 1
    }
    ^ ( vec_len [i] . . x w g )
}

@ lent inout W w i n → v {
    : ~ i k 1
    ~ < k n {
        ( vec_push [i] . w g k )
        = . w g ? < k 0 ( vec_new [i] ) . w g
        = w ? < k 0 ( mw 1 ) w
        = k + k 1
    }
}

@ other_field i n → i {
    : ~ W w ( mw 1 )
    ( vec_push [i] . w f 5 )
    = . w g ? > n 3 . w f ( vv 9 )
    ( vec_push [i] . w g 6 )
    ^ + ( vec_len [i] . w f ) * 10 ( vec_len [i] . w g )
}

@ main → i {
    ( say `binding` ( binding 20000 ) )
    ( say `text` ( text 20000 ) )
    ( say `field` ( field 20000 ) )
    ( say `deep` ( deep 20000 ) )
    : ~ W w ( mw 1 )
    ( lent w 20000 )
    ( say `lent` ( vec_len [i] . w g ) )
    ( say `another field` ( other_field 4 ) )
    ( say `a fresh one` ( other_field 1 ) )
    ^ 0
}
