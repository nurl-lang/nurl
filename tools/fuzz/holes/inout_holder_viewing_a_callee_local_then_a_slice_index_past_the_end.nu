// map: §2.14 | A2 | rejected | - | AGORA-1189: an inout holder given a callee local's view, then a slice index past the end (a check codegen writes inline) panics under recover before the repoint
// AGORA-1189: refused - a slice index checked at run time may panic as a call may: an `inout` parameter may not view a value of this frame across it
$ `stdlib/core/string.nu`
$ `stdlib/std/panic.nu`

: W { s v }

@ fill inout W w [i xs i k → v {
    : String b ( string_from `the callee's local string, freed by the unwind, long enough` )
    = w @ W { ( string_data b ) }
    : i x . xs k
    = w @ W { `literal again` }
}

@ main → i {
    : ~ W w @ W { `literal` }
    : [i seed [i | 3 4 5]
    : !v PanicInfo r ( recover \ → v { ( fill w seed 3 ) } )
    ( nurl_println . w v )
    ^ 0
}
