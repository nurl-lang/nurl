// binding_that_borrows_a_local_on_some_runs_handed_back_by_an_arm: `e` borrows `m`
// where `c` holds, and `m` ends with the function. An `N` cannot be copied out.
// map: §7.6 | A2 | rejected | - | what a mutable binding of a join borrows of a local with no copy is not handed back, by an arm either (AGORA-1488)
$ `stdlib/core/string.nu`

: N { String s i n }

% Drop N { @ drop N x → v { ( nurl_println_int . x n ) } }

@ mk i n → N { ^ @ N { ( string_from `a text of its own, long enough` ) n } }

@ look N x → i { ^ + ( string_len . x s ) . x n }

@ eat sink N x → i { ^ ( look x ) }

@ make b c b d → N {
    : ~ N m ( mk 1 )
    : ~ N e ? c m ( mk 2 )
    ^ ? d e ( mk 3 )
}

@ main → i {
    : N r ( make T T )
    ^ ( look r )
}
