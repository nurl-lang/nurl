// payload_names_given_back_to_each_other_after_a_field_store: AGORA-1496: `: ~ H z y  = y z  = z y  ( eat z )` over a match's payload with no copy that was given a field
// `y` is given its value back by its second name, and `z` its own by `y`: `z` borrows from the payload `y` was given a new value over. A name must be recorded as no source of the one it came from: the walk over the sources would not end.
// map: §7.6 | A2 | rejected | - | AGORA-1496: two names of one payload with no copy, each given the other; the compiler refuses it and comes to an end
$ `stdlib/core/string.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_println ( string_data . h t ) ) } }

@ mk i n → ?H { ^ @ ?H { T @ H { n ( string_from `some text on the heap` ) } } }

@ eat sink H h → i { ^ . h n }

@ main → i {
    : ?H o ( mk 1 )
    ?? o {
        T x → {
            : ~ H y x
            = . y t ( string_from `another text on the heap` )
            : ~ H z y
            = y z
            = z y
            ( nurl_println_int ( eat z ) )
        }
        F → {}
    }
    ^ 0
}
