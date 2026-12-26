// A slice of closures that a panic may unwind past: its journal thunk's name
// has a `$` in it, and the environment `nurl_closure_adopt` copies in is made by
// methods of this module that cannot panic.
$ `stdlib/core/string.nu`
$ `stdlib/std/panic.nu`

@ text → String { ^ ( string_from `a string that a closure in a slice reads` ) }

@ holds i k → i {
    : String s ( text )
    : [( @ i ) cl [( @ i ) | \ → i { ^ ( string_len s ) }]
    ? > k 0 { ( panic `boom` ) } {}
    ^ 0
}

@ main → i {
    : !v PanicInfo r ( recover \ → v { : i x ( holds 1 ) } )
    ^ ( holds 0 )
}
