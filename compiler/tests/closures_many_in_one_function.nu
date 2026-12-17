// closures_many_in_one_function.nu — many closure literals in one function
// (AGORA-1309). Each literal asks what the rest of its function names:
// whether its binding leaves the frame (__clo_bind_escapes) and which
// captures a thread takes over (__clo_detach_moves). The function's names
// are indexed once, from the first literal on, and every later literal —
// nested ones too — reads that index; the next function starts its own.
// Each literal's body is also built inside the function's own core IR
// tables, set aside without a copy (__ct_push_tables).
// requires: live

$ `stdlib/core/string.nu`
$ `stdlib/std/thread.nu`

@ apply ( @ i i ) f i x → i { ^ ( f x ) }

@ first i seed → i {
    : ~ i a seed
    // only called: it stays in this frame
    : ( @ i i ) c0 \ i x → i { ^ + x 1 }
    = a ( c0 a )
    // handed to a call further down: it leaves the frame
    : ( @ i i ) c1 \ i x → i { ^ + x 2 }
    = a ( c0 a )
    = a ( apply c1 a )
    // a capture the rest still names: not moved into the closure
    : String s ( string_from `abc` )
    : ( @ i i ) c2 \ i x → i { ^ + x ( string_len s ) }
    = a ( c2 a )
    = a + a ( string_len s )
    // a literal inside a literal
    : ( @ i i ) c3 \ i x → i {
        : ( @ i i ) inner \ i y → i { ^ * y 2 }
        ^ ( inner x )
    }
    = a ( c3 a )
    // a thread takes over a capture the rest never names again
    : String t ( string_from `hello` )
    : !Thread ThreadErr th ( thread_spawn \ → v { ( nurl_println_int ( string_len t ) ) } )
    ?? th { T h → { : i _r ( thread_join h ) } F _ → {} }
    // a closure bound to a name, handed to a spawn by that name
    : String u ( string_from `threads` )
    : ( @ v ) job \ → v { ( nurl_println_int ( string_len u ) ) }
    : !Thread ThreadErr th2 ( thread_spawn job )
    ?? th2 { T h → { : i _r ( thread_join h ) } F _ → {} }
    : ( @ i i ) c4 \ i x → i { ^ - x 3 }
    : ( @ i i ) c5 \ i x → i { ^ + x 4 }
    : ( @ i i ) c6 \ i x → i { ^ * x 3 }
    = a ( c4 a )
    = a ( c5 a )
    = a ( apply c6 a )
    ^ a
}

@ second i seed → i {
    : ~ i b seed
    : ( @ i i ) d0 \ i x → i { ^ + x 10 }
    : ( @ i i ) d1 \ i x → i { ^ ( d0 x ) }
    = b ( d1 b )
    = b ( apply d0 b )
    ^ b
}

@ main → i {
    ( nurl_println_int ( first 1 ) )
    ( nurl_println_int ( second 5 ) )
    ^ 0
}
