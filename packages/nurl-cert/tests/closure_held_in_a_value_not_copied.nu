// A value holding a closure: a struct with a closure field, made where a closure literal that captures nothing is written (nurlc stores it as it is: no capture to adopt) and handed on to a function that only reads a number out of it. Neither copies a closure into or out of a value (nurlc's `nurl_closure_own_copy`, which the core IR does not show), so the value's type is A2's, a `.fn` inside a struct, and both are translated (AGORA-1293). peek reads the closure out of the struct, a copy: left out.
: Box { ( @ i i ) f i n }

@ run Box b → i {
    : i n . b n
    ^ n
}

@ peek Box b → i {
    : ( @ i i ) g . b f
    ^ ( g 1 )
}

@ main → i {
    : Box b @ Box { \ i x → i { ^ * x 2 } 7 }
    ^ + ( run b ) ( peek b )
}
