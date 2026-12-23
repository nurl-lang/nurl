// option_field_with_no_copy_pushed_into_a_vec: AGORA-1501: `( vec_push [?A] w . h f )`, A a type of numbers with a destructor
// The Vec and `h` both ran the destructor.
// map: §7.6 | A2 | rejected | - | AGORA-1501: an option field with no copy pushed into a Vec stayed in its struct too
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
