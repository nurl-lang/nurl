// second_name_of_a_sink_parameter_pushed_into_a_vec_then_the_parameter_read: a `: ~` second name of a `sink` parameter is pushed into a Vec, the Vec is cleared, and the parameter is read under its own name.
// The push moves the parameter's value into the Vec, as it does a local's. The check took the value for a copy where the owner was a parameter, so the parameter stayed usable: a read of it read what the Vec had released, a second push put one String into the Vec twice.
// main ea5b5c783: accepted (ASan: heap-use-after-free).
// map: §7.6 | A1 | rejected | - | AGORA-1609: a cursor of a `sink` parameter hands the parameter on, as a cursor of a local does
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ run sink String e → v {
    : ( Vec String ) d ( vec_new [String] )
    : ~ String a e
    ( vec_push [String] d a )
    = a ( string_from `x` )
    ( vec_clear [String] d )
    ( nurl_println ( string_data e ) )
}

@ main → i { ( run ( string_from `a text long enough to be on the heap, surely` ) ) ^ 0 }
