// binding_given_its_old_value_ends_the_views_of_its_new_one: `: C n ( id c )` names what `c` held then; once `c` may have been given another value, `= c n` is no hand-back, and a view of the newer value ends there.
// Accepted, the view reads released memory.
// map: §7.6 | A2 | rejected | - | AGORA-1481: `: C n ( id c )`, `= c ( fresh )` on some runs, a view of `c`, `= c n`, the view read
$ `stdlib/core/string.nu`

: C { String s }

@ fresh → C { ^ @ C { ( string_from `a text long enough for a block of its own` ) } }

@ id C c → C { ^ c }

@ f i k → i {
    : C outer ( fresh )
    : ~ C c ? > k 0 ( fresh ) outer
    : C n ( id c )
    ? == k 0 { = c ( fresh ) } {}
    : s v ( string_data . c s )
    = c n
    ^ ( nurl_str_len v )
}

@ main → i {
    ( nurl_println_int ( f 0 ) )
    ( nurl_println_int ( f 1 ) )
    ^ 0
}
