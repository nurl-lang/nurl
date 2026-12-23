// name_of_a_field_with_a_destructor_returned_out_of_a_sink_parameter: a field of a `sink` parameter
// put in a returned literal under a name of its own is still the parameter's,
// which the function releases on the way out.
// map: §2.2 | A3 | rejected | - | a name for a field of a `sink` parameter does not take it out
$ `stdlib/core/string.nu`

: Conn { String s i n }
: Fault { String s i n }

% Drop Conn { @ drop Conn r → v { ( nurl_println_int . r n ) } }

% Drop Fault { @ drop Fault r → v { ( nurl_println_int . r n ) } }

: Held { ! Conn Fault f i k }

@ again sink Held h → Held {
    : !Conn Fault x . h f
    ^ @ Held { x 2 }
}

@ main → i {
    : Held r ( again @ Held { @ !Conn Fault { T @ Conn { ( string_from `a text of its own` ) 5 } } 1 } )
    ^ . r k
}
