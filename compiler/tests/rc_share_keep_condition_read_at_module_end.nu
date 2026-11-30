// AGORA-1090: nurlc died with SIGSEGV at module end on this well-formed
// program. resolve_rckeeps (the share-keep words of pair_kept) asked
// __cond_holds about a `w>sx` condition before resolve_cond_edges had made
// the memo __cond_holds reads (g_nroots_memo); __cond_holds now makes it
// where it is first read.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/panic.nu`
$ `stdlib/std/rc.nu`

: Node {
    String name
    i id
    i mode
    ( Rc ( Vec i ) ) log
    ( Rc ( Vec ( Rc Node ) ) ) grave
    ( Vec ( Rc Node ) ) kids
}

@ mk s t i id i mode ( Rc ( Vec i ) ) log ( Rc ( Vec ( Rc Node ) ) ) grave → ( Rc Node ) {
    ^ ( rc_new [Node] @ Node { ( string_from t ) id mode ( rc_clone [( Vec i )] log ) ( rc_clone [( Vec ( Rc Node ) )] grave ) ( vec_new [( Rc Node )] ) } )
}

@ close_pair ( Rc Node ) a i base ( Rc ( Vec i ) ) log ( Rc ( Vec ( Rc Node ) ) ) grave → v {
}

@ pair_kept i base ( Rc ( Vec i ) ) log ( Rc ( Vec ( Rc Node ) ) ) grave → ( Rc Node ) {
    : ( Rc Node ) a ( mk `node a, with a name long enough for the heap` + base 1 0 log grave )
    ( close_pair a base log grave )
    ^ a
}

@ main → i {
    : ( Rc ( Vec i ) ) log ( rc_new [( Vec i )] ( vec_new [i] ) )
    : ( Rc ( Vec ( Rc Node ) ) ) grave ( rc_new [( Vec ( Rc Node ) )] ( vec_new [( Rc Node )] ) )
    : ( Rc Node ) n ( pair_kept 41 log grave )
    : Node v ( rc_get [Node] n )
    ( nurl_println_int . v id )
    ( nurl_println ( string_data . v name ) )
    ^ 0
}
