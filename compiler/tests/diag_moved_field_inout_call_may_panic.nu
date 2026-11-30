// diag_moved_field_inout_call_may_panic.nu — between the take of an `inout`
// parameter's field and its refill, a call is refused only where the
// function it names may panic (AGORA-948): the report waits for the
// module's panic graph. `mayp` may, here and in the statement that took the
// field; `next` cannot, and both of its shapes are accepted. The compile
// ends with the summary line, counting the reports that waited.

$ `stdlib/core/io.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/panic.nu`

: Holder { ( Vec u ) buf }

@ take sink ( Vec u ) v → i { ^ ( vec_len [u] v ) }

@ add i a i b → i { ^ + a b }

@ next i k → i { ^ + k 1 }

@ mayp i k → i {
    ? > k 2 { ( panic `unwind` ) } {}
    ^ k
}

@ across_a_call_that_may_panic inout Holder h i k → v {
    : i got ( take . h buf )
    : i n ( mayp k )
    = . h buf ( vec_new [u] )
}

@ beside_a_call_that_may_panic inout Holder h i k → v {
    : i s ( add ( take . h buf ) ( mayp k ) )
    = . h buf ( vec_new [u] )
}

// (A call that cannot panic, after the take or beside it: accepted.)
@ across_a_call_that_cannot inout Holder h i k → v {
    : i got ( take . h buf )
    : i n ( next k )
    = . h buf ( vec_new [u] )
}

@ beside_a_call_that_cannot inout Holder h i k → v {
    : i s ( add ( take . h buf ) ( next k ) )
    = . h buf ( vec_new [u] )
}

@ main → i { ^ 0 }
