// closure_writes_through_a_captured_pointer.nu — `( bump . p 0 )` in a closure
// changes the memory `p` points at, not `p`: the closure holds `p` itself, and may
// outlive the scope that made it. It held the address of `p`'s place, which was
// gone (AGORA-2114). A field of a captured struct is the struct's: that one is
// changed where it is.
$ `stdlib/core/io.nu`
$ `stdlib/core/mem.nu`

: Count { i n i at }

@ bump inout i n → v { = n + n 1 }

@ __bump inout i n → v { = n + n 10 }

@ __both inout Count c → v { = . c n + . c n 100 }

unsafe @ counter * Count place → ( @ v ) {
    : ~ * Count p place
    : ~ i k 0
    ^ \ → v {
        ( bump . p n )
        ( __bump . p n )
        ( __both . p k )
    }
}

// (Writes over the stack that `counter` left.)
@ busy i a → i {
    : ~ i x + a 1
    : ~ i y * x 3
    ( bump x )
    ( bump y )
    ^ ? > a 0 + ( busy - a 1 ) + x y 0
}

unsafe @ through_a_pointer → i {
    : *Count place # *Count ( nurl_zalloc Z Count )
    : ( @ v ) tick ( counter place )
    : i used ( busy 50 )
    ( tick )
    ( tick )
    : i n . . place 0 n
    ( nurl_free # s place )
    ^ ? > used 0 n 0
}

@ in_a_field → i {
    : ~ Count c @ Count { 0 0 }
    : ( @ v ) tick \ → v { ( bump . c n ) ( __bump . c n ) }
    ( tick )
    ( tick )
    ^ . c n
}

@ main → i {
    ( nurl_println_int ( through_a_pointer ) )
    ( nurl_println_int ( in_a_field ) )
    ^ 0
}
