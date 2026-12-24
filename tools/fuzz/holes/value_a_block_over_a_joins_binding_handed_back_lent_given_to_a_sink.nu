// value_a_block_over_a_joins_binding_handed_back_lent_given_to_a_sink: `^ { e }` lends
// `p` where `c` holds, as `^ e` does. The caller took it for its own.
// map: §7.6 | A2 | rejected | - | a block, or an arm, that names a join's binding hands back what the binding borrows as a lend (AGORA-1460)
$ `stdlib/core/string.nu`

: N { String s i n }

% Drop N { @ drop N x → v { ( nurl_println_int . x n ) } }

@ mk i n → N { ^ @ N { ( string_from `a text of its own, long enough` ) n } }

@ look N x → i { ^ + ( string_len . x s ) . x n }

@ eat sink N x → i { ^ ( look x ) }

@ pick b c N p → N {
    : N e ? c p ( mk 2 )
    ^ { e }
}

@ main → i {
    : N p ( mk 1 )
    : N r ( pick T p )
    ( nurl_println_int ( eat r ) )
    ^ ( look p )
}
