// view_of_a_sink_parameter_in_a_returned_struct: `@ go sink String x → V { ^ @ V { ( string_data x ) 1 } }`: the caller read the text of a String that `go` had released. A bare view of one was refused, and one of a local in a struct; this was not.
// map: §2.7, §2.13 | A2 | rejected | - | AGORA-1826
$ `stdlib/core/string.nu`

: V { s t i n }

@ go sink String x → V {
    : V v @ V { ( string_data x ) 1 }
    ^ v
}

@ main → i {
    : V r ( go ( string_from `a text long enough for the heap` ) )
    ( nurl_println . r t )
    ^ 0
}
