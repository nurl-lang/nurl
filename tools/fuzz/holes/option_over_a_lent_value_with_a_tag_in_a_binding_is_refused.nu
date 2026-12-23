// option_over_a_lent_value_with_a_tag_in_a_binding_is_refused: AGORA-1566, found by hand.
// map: §6.1 | A1 | rejected | - | the literal holds the value on some runs and nothing on others: a leak when returned, a use after free when bound first
$ `stdlib/core/string.nu`

@ f b c String s → ?String { : ?String o @ ?String { c s } ^ o }

@ main → i {
    : String k ( string_from `a named one, long enough for the heap` )
    : ?String a ( f T k )
    : ?String b ( f F k )
    ^ - ( string_len k ) 37
}
