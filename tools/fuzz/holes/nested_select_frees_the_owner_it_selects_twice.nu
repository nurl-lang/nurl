// nested_select_frees_the_owner_it_selects_twice: a `?` nested in an arm of another, `? c ? d a ( mk ) ( mk )`, selects the owner `a` on some paths; the binding it is given was freed, then `a` itself - the same buffer twice. The ownership engine (mode B) and the reference checker accepted it: the inner join's temporary knew it selected `a`, the outer one, given it whole, did not.
// Closed: a join's temporary given an inner join's temporary whole selects what the inner one selects (stmt_assign, AGORA-1118).
// map: §2.2 | A2 | rejected | - | AGORA-1118: a nested select hands on what it selects
$ `stdlib/core/vec.nu`

@ nested i c → i {
    : ( Vec i ) a ( vec_new [i] )
    ( vec_push [i] a 5 )
    : ( Vec i ) b ? > c 0 ? > c 1 a ( vec_new [i] ) ( vec_new [i] )
    ( vec_free [i] b )
    ( vec_free [i] a )
    ^ 0
}

@ main → i { ^ ( nested 2 ) }
