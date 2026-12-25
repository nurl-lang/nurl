// result_literal_with_a_computed_tag_is_refused: the value went to the error's place whatever the tag, so a T read zero bytes.
// map: §6.2 | A2 | rejected | - | AGORA-1566
$ `stdlib/core/string.nu`

@ f b c → i {
    : !String String o @ !String String { c ( string_from `text of the heap` ) }
    ^ ?? o { T x → ( string_len x ) F e → ( string_len e ) }
}

@ main → i { ( nurl_println_int ( f F ) ) ( nurl_println_int ( f T ) ) ^ 0 }
