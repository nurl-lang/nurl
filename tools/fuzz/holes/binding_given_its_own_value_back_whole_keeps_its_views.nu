// binding_given_its_own_value_back_whole_keeps_its_views: `= c ( id c )` keeps the value where it is on every run, also where the binding may be a borrow of another's, so a view of it stays good.
// Refused, it would be a program that is right: `id` hands back what it is given and nothing else. So does a binding of that call, `: C n ( id c )`, while `c` is what it was.
// map: §7.6 | A2 | runs-clean | - | AGORA-1481: `: ~ C c ? k ( fresh ) outer`, a view of `c`, `= c ( id ( id c ) )` or `: C n ( id c )` `= c n`, the view read
$ `stdlib/core/string.nu`

: C { String s }

@ fresh → C { ^ @ C { ( string_from `a text long enough for a block of its own` ) } }

@ id C c → C { ^ c }

@ f i k → i {
    : C outer ( fresh )
    : ~ C c ? > k 0 ( fresh ) outer
    : s v ( string_data . c s )
    = c ( id ( id c ) )
    ^ ( nurl_str_len v )
}

@ g i k → i {
    : C outer ( fresh )
    : ~ C c ? > k 0 ( fresh ) outer
    : ~ i t 0
    : ~ i j 0
    ~ < j 3 {
        : C n ( id c )
        : s v ( string_data . c s )
        = c n
        = t + t ( nurl_str_len v )
        = j + j 1
    }
    ^ t
}

@ main → i {
    ( nurl_println_int ( f 0 ) )
    ( nurl_println_int ( f 1 ) )
    ( nurl_println_int ( g 0 ) )
    ( nurl_println_int ( g 1 ) )
    ^ 0
}
