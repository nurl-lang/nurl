// Two returns and a `defer` that may panic: the one result slot is registered
// at each `^`, under a flag of its own that is always true there.
$ `stdlib/core/string.nu`
$ `stdlib/std/panic.nu`

@ text s t → String { ^ ( string_from ( nurl_str_cat t ` text` ) ) }

@ two i k → String {
    ; { ( panic `stop` ) }
    ? > k 0 { ^ ( text `a` ) } {}
    ^ ( text `b` )
}

@ main → i {
    ?? ( recover \ → v { : String a ( two 1 ) } ) { T _ → {} F e → {} }
    ^ 0
}
