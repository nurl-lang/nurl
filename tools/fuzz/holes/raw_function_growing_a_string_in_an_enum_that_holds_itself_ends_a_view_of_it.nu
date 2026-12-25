// raw_function_growing_a_string_in_an_enum_that_holds_itself_ends_a_view_of_it: a function whose body uses raw memory grows the first String of a tree, an enum whose payload is the enum; the caller holds a view of one two nodes down across the call.
// Such a type has no last buffer to name: where it comes again, the effect is one on anything the place holds.
// main 4552f6ad9: accepted (ASan: heap-use-after-free).
// map: §2.10 | A2 | rejected | - | AGORA-1559: a raw function's change of a parameter whose type holds itself ends what was lent out of it at every depth
$ `stdlib/core/string.nu`

: | Tree { Leaf String Node Tree Tree }

unsafe @ grow Tree t → v {
    : *u p ( nurl_alloc 8 )
    ( nurl_free p )
    ?? t {
        Leaf s → { ( string_push_str s `, and a good deal more text so the buffer has to move somewhere else` ) }
        Node a _ → { ( grow a ) }
    }
}

@ leaf s x → Tree { ^ @ Tree { Leaf ( string_from x ) } }

@ show Tree t → v {
    ?? t {
        Leaf s → { ( nurl_println ( string_data s ) ) }
        Node a _ → {
            ?? a {
                Leaf _ → {}
                Node c _ → {
                    ?? c {
                        Leaf s → {
                            : s view ( string_data s )
                            ( grow t )
                            ( nurl_println view )
                        }
                        Node _ _ → {}
                    }
                }
            }
        }
    }
}

@ main → i {
    : Tree t @ Tree { Node @ Tree { Node ( leaf `one` ) ( leaf `two` ) } ( leaf `three` ) }
    ( show t )
    ^ 0
}
