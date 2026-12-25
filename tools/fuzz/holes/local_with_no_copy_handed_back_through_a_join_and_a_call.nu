// local_with_no_copy_handed_back_through_a_join_and_a_call: `^ ( id ? c a ( mk 2 ) )`, `a` a local with a `% Drop` and no copy: the call lends `a` back on one run, its destructor ran on the way out, and the caller used it after.
// Refused, as `: N z ( id a )  ^ z` is.
// map: §2.13 | A2 | rejected | - | AGORA-1577: what a temporary argument borrows on some path, the call's result borrows through the call
: N { i n }

% Drop N { @ drop sink N x → v { ( nurl_print `d` ) ( nurl_println_int . x n ) } }

@ mk i n → N { ^ @ N { n } }

@ id N x → N { ^ x }

@ f b c → N { : N a ( mk 1 ) ^ ( id ? c a ( mk 2 ) ) }

@ main → i {
    : N r ( f T )
    ( nurl_println_int . r n )
    ^ 0
}
