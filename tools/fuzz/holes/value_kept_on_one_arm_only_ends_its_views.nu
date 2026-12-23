// value_kept_on_one_arm_only_ends_its_views: `= c ? k ( fresh ) c` was read as "c keeps its value" because one arm is c itself, so a view of the old value stayed good. The other arm releases what it points into.
// map: §2.10 | A2 | rejected | - | AGORA-1481: a view read past an `=` that gives its owner a fresh value on one arm and its own on the other
$ `stdlib/core/string.nu`

: C { String s i n }

@ fresh → C { ^ @ C { ( string_from `a text long enough for a block of its own` ) 1 } }

@ use i k → i {
    : ~ C c ( fresh )
    : s v ( string_data . c s )
    = c ? > k 0 ( fresh ) c
    ^ ( nurl_str_len v )
}

@ main → i { ( nurl_println_int ( use 1 ) ) ^ 0 }
