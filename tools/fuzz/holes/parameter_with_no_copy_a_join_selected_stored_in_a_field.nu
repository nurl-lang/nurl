// parameter_with_no_copy_a_join_selected_stored_in_a_field: where `c` holds `e` is
// `p`, which the caller keeps. The field would release it as well.
// map: §7.6 | A2 | rejected | - | a parameter with no copy that a join selected is not stored (AGORA-1460)
$ `stdlib/core/string.nu`

: N { String s i n }

% Drop N { @ drop N x → v { ( nurl_println_int . x n ) } }

@ mk i n → N { ^ @ N { ( string_from `a text of its own, long enough` ) n } }

@ look N x → i { ^ + ( string_len . x s ) . x n }

@ eat sink N x → i { ^ ( look x ) }

: Box { N x i k }

@ f b c N p → i {
    : N e ? c p ( mk 2 )
    : ~ Box y @ Box { ( mk 3 ) 1 }
    = . y x e
    ^ ( look . y x )
}

@ main → i {
    : N p ( mk 1 )
    ( nurl_println_int ( f T p ) )
    ^ ( look p )
}
