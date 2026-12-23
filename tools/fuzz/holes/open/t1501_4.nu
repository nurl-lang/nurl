// right: dropA 5 | 1
: A { i n }
: B { i n }

% Drop A { @ drop A a → v { ( nurl_print `dropA ` ) ( nurl_println_int . a n ) } }

% Drop B { @ drop B a → v { ( nurl_print `dropB ` ) ( nurl_println_int . a n ) } }

: H { ! A B f i k }

@ mkh → H { ^ @ H { @ !A B { T @ A { 5 } } 1 } }

@ eat sink ! A B x → i { ^ 1 }

@ main → i { ( nurl_println_int ( eat . ( mkh ) f ) ) ^ 0 }
