// diag_call_named_order_moves.nu — what is wrong with the names is said, where
// they were read as expressions ("undefined identifier 'y'") (AGORA-1928).
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

@ take sink s x s y → v {}

@ put inout i x s y → v { = x 1 }

@ tk sink String x String y → i { ^ 0 }

@ a → v { ( take y : `b` x : `a` ) }

@ b → v {
    : ~ i n 0
    ( put y : `b` x : n )
}

@ c → v { ( take x : `b` z : `a` ) }

@ d → v { ( take x : `b` x : `a` ) }

@ e → v { ( take x : `b` `a` ) }

@ f → v { ( take y : `b` ) }

@ g → v {
    : ~ ( Vec i ) w ( vec_new [i] )
    ( vec_push [i] v : w x : 3 )
}

@ h → i {
    : ( @ i i ) k \ i x → i { ^ x }
    ^ ( k x : 3 )
}

@ main → i { ^ 0 }
