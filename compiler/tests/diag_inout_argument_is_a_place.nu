// diag_inout_argument_is_a_place.nu — what a function gives a new value
// through an `inout` parameter is a binding or a field of one.

: P { i x i y }

@ set inout i a → v { = a 1 }

@ mk → P { ^ @ P { 1 2 } }

@ of_a_call → v { ( set . ( mk ) x ) }

@ no_such_field → v { : ~ P p ( mk ) ( set . p z ) }

@ main → i { ^ 0 }
