// right: dropA 5
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: A { i n }

% Drop A { @ drop A a → v { ( nurl_print `dropA ` ) ( nurl_println_int . a n ) } }

: H { ? A f i k }

@ main → i {
    : ( Vec ? A ) w ( vec_new [? A] )
    : H h @ H { @ ?A { T @ A { 5 } } 1 }
    ( vec_push [? A] w . h f )
    ^ 0
}
