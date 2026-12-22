// payload_of_a_nested_lend_kept: a payload of what a call makes of an element read in its own argument, `?? ( maybe ( vec_at v 0 ) k ) { T s → { = out s } … }`, was kept past the end of `v` with no copy.
// `out` gets a copy on the runs the call lent the element, and takes the value over on those it made one.
// map: §7.6 | A2 | runs-clean | - | AGORA-1471: a match on a call given a call's lend, its payload stored past the owner
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

@ txt → String { ^ ( string_from `a text long enough for a block of its own` ) }

@ maybe String s i k → !String i { ? > k 0 { ^ @ !String i { T ( txt ) } } {} ^ @ !String i { T s } }

@ kept i k → i {
    : ~ String out ( string_new )
    {
        : ( Vec String ) v ( vec_new [String] )
        ( vec_push [String] v ( txt ) )
        ?? ( maybe ( vec_at [String] v 0 ) k ) { T s → { = out s } F e → {} }
    }
    ^ ( string_len out )
}

@ main → i { ( nurl_println_int ( kept 0 ) ) ( nurl_println_int ( kept 1 ) ) ^ 0 }
