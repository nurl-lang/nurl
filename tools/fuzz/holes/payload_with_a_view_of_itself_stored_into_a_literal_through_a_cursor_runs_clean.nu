// payload_with_a_view_of_itself_stored_into_a_literal_through_a_cursor_runs_clean: an option's payload holds a String and a view of it; a `: ~` name of the payload is stored into a struct literal, and the view is read through the literal.
// The String's text stays where it is when the payload moves, so its view goes with it.
// map: §7.6 | A1 | runs-clean | - | AGORA-1609: the views a payload has of itself go with it into a literal
$ `stdlib/core/string.nu`
$ `stdlib/core/option.nu`

: P { String t s v }

: X { P p }

@ made → P {
    : String t ( string_from `a text long enough to be on the heap, surely` )
    : s v ( string_data t )
    ^ @ P { t v }
}

@ main → i {
    : ?P o @ ?P { T ( made ) }
    ?? o {
        T p → {
            : ~ P a p
            : X w @ X { a }
            ( nurl_println . . w p v )
        }
        F → {}
    }
    ^ 0
}
