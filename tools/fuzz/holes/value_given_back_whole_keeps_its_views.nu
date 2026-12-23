// value_given_back_whole_keeps_its_views: a call that hands back its argument whole on every run gives c the value it has, so what was read out of c stays good. A view made after an `=` that keeps the value on one arm only is good as well.
// map: §2.10 | A2 | runs-clean | - | AGORA-1481: guard of the rule that an `=` which may replace its owner's value ends the views of it
$ `stdlib/core/string.nu`

: C { String s i n }

@ fresh → C { ^ @ C { ( string_from `a text long enough for a block of its own` ) 1 } }

@ id C c → C { ^ c }

@ same → i {
    : ~ C c ( fresh )
    : s v ( string_data . c s )
    = c ( id c )
    ^ ( nurl_str_len v )
}

@ after i k → i {
    : ~ C c ( fresh )
    : ~ i sum ( string_len . c s )
    = c ? > k 0 ( fresh ) c
    : s v ( string_data . c s )
    = sum + sum ( nurl_str_len v )
    ^ sum
}

@ main → i {
    ( nurl_println_int ( same ) )
    ( nurl_println_int ( after 0 ) )
    ( nurl_println_int ( after 1 ) )
    ^ 0
}
