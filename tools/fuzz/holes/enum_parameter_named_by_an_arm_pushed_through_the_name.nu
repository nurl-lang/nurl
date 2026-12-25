// enum_parameter_named_by_an_arm_pushed_through_the_name: `: ~ G y ? c a b  ( vec_push [G] w y )`, `a` a parameter that is an enum with no copy: it has no slot that could say the value went, so it stays with `a`, and the push is refused.
// map: §2.2, §7.6 | A2 | rejected | - | AGORA-1783
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop H h → v {} }

: | G { Full H Bare i }

@ mk i n → G { ^ @ G { Full @ H { n ( string_from `a text long enough for the heap` ) } } }

@ f b c G a → i {
    : G b ( mk 2 )
    : ~ G y ? c a b
    : ~ ( Vec G ) w ( vec_new [G] )
    ( vec_push [G] w y )
    ^ ( vec_len [G] w )
}

@ main → i {
    ( nurl_println_int + ( f T ( mk 1 ) ) ( f F ( mk 1 ) ) )
    ^ 0
}
