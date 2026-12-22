// part_or_another_value_given_to_its_owner_ends_its_views: `= c ( pick c d k )` gives c its own value or d's, copied in. On the second the old value goes, and the view of it with it.
// map: §2.10 | A2 | rejected | - | AGORA-1481: a view read past an `=` of what a call lends out of its owner or out of another binding
$ `stdlib/core/string.nu`

: C { String s i n }

@ fresh → C { ^ @ C { ( string_from `a text long enough for a block of its own` ) 1 } }

@ pick C a C b i k → C { ? > k 0 { ^ b } {} ^ a }

@ use i k → i {
    : ~ C c ( fresh )
    : C d ( fresh )
    : s v ( string_data . c s )
    = c ( pick c d k )
    ^ ( nurl_str_len v )
}

@ main → i { ( nurl_println_int ( use 1 ) ) ^ 0 }
