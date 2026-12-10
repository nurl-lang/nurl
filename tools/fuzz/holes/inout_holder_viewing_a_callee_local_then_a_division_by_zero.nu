// map: §2.14 | A2 | rejected | - | AGORA-1189: an inout holder given a callee local's view, then a division by zero (a check codegen writes inline) panics under recover before the repoint
// AGORA-1189: refused - a division checked at run time may panic as a call may: an `inout` parameter may not view a value of this frame across it
$ `stdlib/core/string.nu`
$ `stdlib/std/panic.nu`

: W { s v }

@ fill inout W w i k → v {
    : String b ( string_from `the callee's local string, freed by the unwind, long enough` )
    = w @ W { ( string_data b ) }
    : i x / 10 k
    = w @ W { `literal again` }
}

@ main → i {
    : ~ W w @ W { `literal` }
    : !v PanicInfo r ( recover \ → v { ( fill w 0 ) } )
    ( nurl_println . w v )
    ^ 0
}
