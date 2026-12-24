// borrow_closure_free_then_read.nu — a closure that frees what it
// captured owns it from where it is made: the value moves into its
// environment, which releases it if the closure never runs. A read through
// the captured name is refused after that, before the closure runs and
// after it (docs/MEMORY.md §7.5).

$ `stdlib/core/vec.nu`

@ main → i {
    : ( Vec i ) a ( vec_new [i] )
    : ( @ v ) f \ → v { ( vec_free [i] a ) }
    ( nurl_println_int ( vec_len [i] a ) )
    ( f )
    ( nurl_println_int ( vec_len [i] a ) )
    ^ 0
}
