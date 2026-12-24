// (AGORA-1615) Two functions outside the subset (a raw text assigned from
// another binding), so assumed by their stubs. A stub says whether the
// function changes something through a borrow: a host call does for each Vec
// it writes over, wherever among its operands that is. `reads` writes over a
// buffer of its own, no change through a borrow; `takes` over its
// parameter's.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/hostio.nu`

@ reads i id → i {
    : ( Vec u ) buf ( vec_new [u] )
    ( vec_push [u] buf 0 )
    : s a `x`
    : ~ s x ``
    = x a
    ^ + ( nurl_str_len x ) ( host_read id buf 0 1 )
}

@ takes i id ( Vec u ) peer → i {
    : s a `x`
    : ~ s x ``
    = x a
    ^ + ( nurl_str_len x ) ( host_accept id peer )
}

@ main → i {
    : ( Vec u ) peer ( vec_new [u] )
    ( vec_push [u] peer 0 )
    ^ + ( reads 7 ) ( takes 7 peer )
}
