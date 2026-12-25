// diag_closure_assigns_a_fixed_name.nu — a closure gives a new value to a
// name of its function that does not change: a parameter, a binding with no
// `~`. The message is the one for the same assignment outside a closure.
$ `stdlib/core/string.nu`

: P { i x i y }

@ a_parameter P p → i {
    : ( @ i ) g \ → i { = p @ P { 1 2 } ^ 1 }
    ^ ( g )
}

@ a_string String p → i {
    : ( @ i ) g \ → i { = p ( string_new ) ^ 1 }
    ^ ( g )
}

@ a_binding → i {
    : i k 1
    : ( @ i ) g \ → i { = k 5 ^ k }
    ^ ( g )
}

@ main → i { ^ 0 }
