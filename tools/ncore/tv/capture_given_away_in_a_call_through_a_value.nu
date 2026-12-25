// (AGORA-1840) A run-once closure gives a capture away in a call through a
// value, whose callee no summary names: the validator has no answer. Another
// value of the body's that is never released is a leak all the same (selftest.sh
// puts one in).
$ `stdlib/core/string.nu`

@ run ( @ v ) f → v { ( f ) }

@ gives ( @ b String ) to s a → v {
    : String t ( string_from a )
    ( string_push_char t 65 )
    ( run \ → v { : b _r ( to t ) } )
}

@ main → i {
    : ( @ b String ) f \ String x → b { ^ == 3 ( string_len x ) }
    ( gives f `ab` )
    ^ 0
}
