// result_with_two_destructors_bound_out_of_a_field_handed_to_a_sink: AGORA-1501: `: !A B z . h f  ( eat z )`, A and B each with a destructor
// The field was left as zeros, an error arm, and B's destructor ran on an error nobody made.
// map: §7.6 | A2 | rejected | - | AGORA-1501: a result field with a destructor on both sides, bound and handed to a `sink`, was dropped again as zeros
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
