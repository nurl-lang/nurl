// closure_that_gives_away_a_joins_binding_that_may_borrow_a_parameter: where `c`
// holds `e` is `p`, which the caller keeps. The closure hands it to a `sink`; an
// `N` has no copy to give instead.
// map: §7.5 | A2 | rejected | - | what a join's binding borrows on some runs of a value with no copy is not given away by a closure (AGORA-1460)
$ `stdlib/core/string.nu`

: N { String s i n }

% Drop N { @ drop N x → v { ( nurl_println_int . x n ) } }

@ mk i n → N { ^ @ N { ( string_from `a text of its own, long enough` ) n } }

@ eat sink N x → i { ^ . x n }

@ f b c N p → v {
    : N e ? c p ( mk 2 )
    : ( @ v ) k \ → v { ( nurl_println_int ( eat e ) ) }
    ( k )
}

@ main → i {
    : N p ( mk 1 )
    ( f T p )
    ^ 0
}
