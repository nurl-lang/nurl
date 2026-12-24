// (AGORA-1644) A closure that reads a parameter its function only borrows
// holds a view of it: a `Vec` of numbers, and a `String` beside a number.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ total ( Vec i ) v i k → i {
    : ( @ i i ) f \ i j → i { ^ + ( vec_at [i] v j ) k }
    ^ + ( f 0 ) ( f 1 )
}

@ longer String s i n → b {
    : ( @ b ) f \ → b { ^ > ( string_len s ) n }
    ^ ( f )
}

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 4 )
    ( vec_push [i] v 5 )
    : String s ( string_from `a text long enough to own a heap buffer` )
    : i t ( total v 3 )
    ? ( longer s 10 ) { ^ + t ( vec_len [i] v ) } {}
    ^ t
}
