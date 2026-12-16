$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

// (AGORA-1301) A String element lent by `vec_at` to a call that clears
// the Vec it was read from before it reads the element: the element's
// lend depends on the Vec, so the call may not change it.
@ clear_then_read String e ( Vec String ) v → i {
    ( vec_clear [String] v )
    ^ ( string_len e )
}

@ main → i {
    : ( Vec String ) v ( vec_new [String] )
    ( vec_push [String] v ( string_from `hello` ) )
    ^ ( clear_then_read ( vec_at [String] v 0 ) v )
}
