// field_with_a_destructor_returned_out_of_a_sink_parameter: a function that takes a struct as
// `sink` releases it on the way out, every field with it: a result with a
// destructor on both sides is not the caller's to be lent back, in a literal
// or alone.
// map: §2.2 | A3 | rejected | - | a field of a `sink` parameter is dropped with it, and cannot be handed back
$ `stdlib/core/string.nu`

: Conn { String s i n }
: Fault { String s i n }

% Drop Conn { @ drop Conn r → v { ( nurl_println_int . r n ) } }

% Drop Fault { @ drop Fault r → v { ( nurl_println_int . r n ) } }

: Held { ! Conn Fault f i k }

@ again sink Held h → Held { ^ @ Held { . h f 2 } }

@ main → i {
    : Held r ( again @ Held { @ !Conn Fault { T @ Conn { ( string_from `a text of its own` ) 5 } } 1 } )
    ^ . r k
}
