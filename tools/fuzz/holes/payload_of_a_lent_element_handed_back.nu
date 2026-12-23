// payload_of_a_lent_element_handed_back: a payload of an enum that a Vec's element holds, matched out of `( vec_at v 0 )` and returned, was the element's own: the Vec's drop released it under the caller.
// The caller gets a copy, and the element keeps its payload.
// map: §7.6 | A2 | runs-clean | - | AGORA-1471: a payload of an element read by `vec_at`, handed back out of the match
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: | Tree { Leaf i Node String }

@ txt → String { ^ ( string_from `a text long enough for a block of its own` ) }

@ word_of ( Vec Tree ) v → String {
    ?? ( vec_at [Tree] v 0 ) {
        Leaf n → { ^ ( string_new ) }
        Node t → { ^ t }
    }
}

@ made → String {
    : ( Vec Tree ) v ( vec_new [Tree] )
    ( vec_push [Tree] v @ Tree { Node ( txt ) } )
    ^ ( word_of v )
}

@ main → i {
    : ( Vec Tree ) v ( vec_new [Tree] )
    ( vec_push [Tree] v @ Tree { Node ( txt ) } )
    { : String a ( word_of v ) ( nurl_println_int ( string_len a ) ) }
    { : String b ( word_of v ) ( nurl_println_int ( string_len b ) ) }
    : String c ( made )
    ( nurl_println_int ( string_len c ) )
    ^ 0
}
