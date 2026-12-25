// option_literal_with_a_computed_tag_over_an_owner_is_refused: where the tag came out F nobody owned the String beside it.
// map: §6.2 | A2 | rejected | - | AGORA-1566
$ `stdlib/core/string.nu`

@ f b c → i {
    : String s ( string_from `some text on the heap` )
    : ?String o @ ?String { c s }
    ^ ?? o { T x → ( string_len x ) F → 0 }
}

@ main → i { ( nurl_println_int ( f T ) ) ( nurl_println_int ( f F ) ) ^ 0 }
