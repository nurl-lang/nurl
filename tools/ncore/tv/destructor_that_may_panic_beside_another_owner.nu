// (AGORA-1106) A destructor that may panic, run while the frame owns another
// value: that value must be in the panic journal across the drop. nurlc
// journals `s` for the drop of `b`; the selftest deletes the entry, and the
// validator must catch the leak (review of github#2534).

$ `stdlib/std/panic.nu`
$ `stdlib/core/string.nu`

: Bomb { String tag i boom }

% Drop Bomb { @ drop Bomb b → v { ? == . b boom 1 { ( panic `drop panics` ) } {} } }

@ two → v {
    : String s ( string_from `a string long enough for the heap, owned` )
    : Bomb b @ Bomb { ( string_from `a bomb tag long enough for the heap` ) 1 }
    ( nurl_println ( string_data s ) )
}

@ main → i {
    : !v PanicInfo r ( recover \ → v { ( two ) } )
    ^ 0
}
