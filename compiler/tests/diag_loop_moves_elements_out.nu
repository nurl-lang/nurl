// diag_loop_moves_elements_out.nu — a `~` loop that hands its element to a
// call that takes it empties the element's slot, so it takes over what it
// iterates (AGORA-1073). Refused: a container the function does not own (a
// borrowed parameter, a field of an `inout` one), the container read inside
// the loop, and the container used after it. Accepted: a local or a `sink`
// parameter drained and left alone, one given a new value after the loop,
// and a field of a local struct refilled after it.

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: Box { ( Vec String ) items i k }

@ eat sink String s → v {}

@ total ( Vec String ) v → i {
    : ~ i n 0
    ~ y v { = n + n ( string_len y ) }
    ^ n
}

@ empties_a_borrowed_parameter ( Vec String ) q → v {
    ~ x q { ( eat x ) }
}

@ empties_a_field_of_an_inout_parameter inout Box b → v {
    ~ x . b items { ( string_free x ) }
}

@ reads_the_container_inside_the_loop → i {
    : ( Vec String ) t ( vec_new [String] )
    : ~ i n 0
    ~ x t {
        ( eat x )
        = n + n ( total t )
    }
    ^ n
}

@ uses_the_container_after_the_loop → i {
    : ( Vec String ) t ( vec_new [String] )
    ~ x t { ( eat x ) }
    ^ ( vec_len [String] t )
}

// (Accepted: the function's own Vec, left alone after the loop…)
@ drains_its_own → i {
    : ( Vec String ) t ( vec_new [String] )
    : ~ i n 0
    ~ x t {
        = n + n ( string_len x )
        ( eat x )
    }
    ^ n
}

// (…a `sink` parameter, which is the function's own…)
@ drains_a_sink_parameter sink ( Vec String ) q → v {
    ~ x q { ( eat x ) }
}

// (…one given a new value after the loop, and used again…)
@ drains_then_refills → i {
    : ~ ( Vec String ) t ( vec_new [String] )
    ~ x t { ( eat x ) }
    = t ( vec_new [String] )
    ^ ( vec_len [String] t )
}

// (…and a field of a local struct, taken by the loop and refilled.)
@ drains_a_field_then_refills → i {
    : ~ Box b @ Box { ( vec_new [String] ) 1 }
    ~ x . b items { ( eat x ) }
    = . b items ( vec_new [String] )
    ^ + . b k ( vec_len [String] . b items )
}

@ main → i { ^ 0 }
