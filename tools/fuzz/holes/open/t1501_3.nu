// right: dropA 5 | 1
$ `stdlib/core/string.nu`

: A { i n }
: B { i n }

% Drop A { @ drop A a → v { ( nurl_print `dropA ` ) ( nurl_println_int . a n ) } }

% Drop B { @ drop B a → v { ( nurl_print `dropB ` ) ( nurl_println_int . a n ) } }

: H { ! A B f i k }

@ eat sink ! A B x → i { ^ 1 }

@ main → i {
    : H h @ H { @ !A B { T @ A { 5 } } 1 }
    : !A B z . h f
    ( nurl_println_int ( eat z ) )
    ^ 0
}
