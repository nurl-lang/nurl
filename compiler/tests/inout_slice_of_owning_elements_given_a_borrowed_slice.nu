// An `inout` slice parameter given a slice it does not own gets a copy: of its
// buffer, and of each element where they own values (Strings), as an `inout`
// Vec does. The caller's old slice is released with its elements.
$ `stdlib/core/string.nu`

@ setq inout [String p [String q → v { = p q }

@ main → i {
    : ~ [String d [String | ( string_from `old element long enough for a heap buffer` )]
    : ~ [String q [String | ( string_from `q element long enough for a heap buffer` )]
    ( setq d q )
    = . q 0 ( string_from `q's own, given after` )
    ( nurl_println ( string_data . d 0 ) )
    ( nurl_println ( string_data . q 0 ) )
    ^ 0
}
