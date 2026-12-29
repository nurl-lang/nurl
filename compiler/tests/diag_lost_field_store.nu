// diag_lost_field_store.nu — a store into a field of a struct that is a copy,
// which nothing reads after it, is lost, and nobody writes one on purpose:
// an error that says whose copy it is and where to store instead. One
// function for each way a copy is made. (Where the copy is read again the
// store is fine: field_store_into_a_copy_read_again, byval_param_field_store.)
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/io.nu`

: App { String name i n }
: W { App app i k }
: Pt { i x i y }
: Box { Pt p i k }

// A parameter passed by value.
@ of_a_parameter App a → v { = . a n + . a n 1 }

// …in a loop that reads nothing but what it stores.
@ in_a_loop App a → v {
    : ~ i k 0
    ~ < k 3 { = . a n + . a n 1 = k + k 1 }
}

// …beside a closure that does not read it, and read before the store only.
@ beside_a_closure App a → i {
    : ( @ i ) f \ → i { ^ 1 }
    ( nurl_println_int . a n )
    = . a n 5
    ^ ( f )
}

// …which a closure made before the store captured by value: it holds the old one.
@ beside_a_snapshot App a → i {
    : ( @ i ) f \ → i { ^ . a n }
    = . a n 5
    ^ ( f )
}

// …down a path of fields.
@ down_a_path ( Vec Box ) bs → v { ~ b bs { = . . b p x 1 } }

// What a call lends.
@ of_a_lend ( Vec App ) ps → v {
    : App e ( vec_at [App] ps 0 )
    = . e n 7
}

// A field of a struct.
@ of_a_field W w → i {
    : App a . w app
    = . a n 7
    ^ . . w app n
}

// A value block that lends, and a join one arm of which does.
@ of_a_block ( Vec App ) ps → v {
    : App b { ( vec_at [App] ps 0 ) }
    = . b n 7
}

@ of_a_join ( Vec App ) ps b c → v {
    : App j ? c ( vec_at [App] ps 0 ) @ App { ( string_from `the other arm, long enough for the heap` ) 5 }
    = . j n 7
}

// The payload of an option `vec_get` lends.
@ of_a_payload ( Vec App ) ps → v {
    ?? ( vec_get [App] ps 0 ) { T e → { = . e n 7 } F _ → {} }
}

// A loop's element.
@ of_an_element ( Vec App ) ps → v {
    ~ q ps { = . q n 9 }
}

// A capture of a closure, whose body works on a copy of its own.
@ of_a_capture → v {
    : Pt c @ Pt { 1 2 }
    : ( @ v ) f \ → v { = . c x 5 }
    ( f )
}

// A closure's parameter.
@ of_a_closures_parameter → v {
    : ( @ v Pt ) f \ Pt p → v { = . p x 5 }
    ( f @ Pt { 1 2 } )
}

@ main → i { ^ 0 }
