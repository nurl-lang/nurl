// `?? . z 0` over a slice of results or options reads the element, not field 0
// of the slice (AGORA-1532).
$ `stdlib/core/string.nu`

@ results → i {
    : [! String i z [! String i | @ !String i { T ( string_from `abc` ) } @ !String i { F 40 }]
    : i a ?? . z 0 { T q → ( string_len q ) F e → e }
    : i b ?? . z 1 { T q → ( string_len q ) F e → e }
    ^ + a b
}

@ options → i {
    : [? i z [? i | @ ?i { T 5 } @ ?i { F }]
    : i a ?? . z 0 { T q → q F → 100 }
    : i b ?? . z 1 { T q → q F → 100 }
    ^ + a b
}

@ main → i {
    ( nurl_println_int ( results ) )
    ( nurl_println_int ( options ) )
    ^ 0
}
