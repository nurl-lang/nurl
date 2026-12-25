// diag_enum_literal_names_no_variant.nu: an enum literal says which variant it is (AGORA-1566).
$ `stdlib/core/string.nu`

: | E { Text String Num i }

@ main → i {
    : E e @ E {}
    ^ ?? e { Text s → ( string_len s ) Num n → n }
}
