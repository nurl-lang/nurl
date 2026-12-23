// cursor_of_an_option_of_an_option_given_a_new_value_leaves_the_field: `: ~ ??D q . w r  = q ( mk )`, on every run and on one path
// q may hold the field, which has no copy, when it is given to a `sink`: refused, as `( eat . w r )` is. A wrap in a wrap that cannot be copied was taken for one that can, and q's own value was never released.
// map: §7.6 | A2 | rejected | - | AGORA-1493: a wrap in a wrap that cannot be copied was taken for one that can
$ `stdlib/core/string.nu`

: D { i n String t }

% Drop D { @ drop D d → v { ( nurl_print `drop ` ) ( nurl_println_int . d n ) } }

@ mkd i n → D { ^ @ D { n ( string_from `a value long enough for the heap` ) } }

: W { ?? D r }

@ mk i n → ?? D { ^ @ ?? D { T @ ?D { T ( mkd n ) } } }

@ eat sink ?? D q → v { ( nurl_print `took ` ) }

@ always → v {
    : W w @ W { ( mk 1 ) }
    : ~ ?? D q . w r
    = q ( mk 2 )
    ( eat q )
}

@ sometimes b c → v {
    : W w @ W { ( mk 1 ) }
    : ~ ?? D q . w r
    ? c { = q ( mk 2 ) } {}
    ( eat q )
}

@ main → i { ( always ) ( sometimes T ) ( sometimes F ) ^ 0 }
