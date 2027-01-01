// closure_whose_captures_copy_panics_as_it_is_stored_runs_clean: a closure stored into a struct field copies in what it only viewed; each capture's own `_clone` panics at its k-th call, under `recover`, for every k: two captures, a closure captured by the closure, and one that a closure's body hands back, with a value of the body's own moved in before. And a closure that captures what an earlier run of the enclosing one gave away. Nothing is lost and nothing released twice.
// Guard for AGORA-2255: nobody had the environment while nurl_closure_adopt copied the captures in, nor between its making and the check of a capture that was given away: a panic there lost the block.
// main f0bc75b: accepted, valgrind reports an environment for each such panic.
// map: §7.5 | B | runs-clean | - | AGORA-2255 guard: an environment whose captures are copied in, or asked for, is let go where that panics
$ `stdlib/std/panic.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: ~ i g_left 0
: ~ i g_live 0

: Tok { String tag i id }

@ Tok_drop sink Tok t → v { = g_live - g_live 1 }

@ Tok_clone Tok t → Tok {
    = g_left - g_left 1
    ? == g_left 0 { ( panic `clone panics` ) } {}
    = g_live + g_live 1
    ^ @ Tok { ( string_from `a tag long enough for the heap` ) . t id }
}

@ toks i n → ( Vec Tok ) {
    : ( Vec Tok ) v ( vec_new [Tok] )
    : ~ i q 0
    ~ < q n {
        = g_live + g_live 1
        ( vec_push [Tok] v @ Tok { ( string_from `a tag long enough for the heap` ) q } )
        = q + q 1
    }
    ^ v
}

: Job { ( @ i ) f }

@ run Job j → i { : ( @ i ) g . j f ^ ( g ) }

@ two ( Vec Tok ) a ( Vec Tok ) b → i {
    : Job j @ Job { \ → i { ^ + ( vec_len [Tok] a ) ( vec_len [Tok] b ) } }
    ^ ( run j )
}

@ nested ( Vec Tok ) a ( Vec Tok ) b → i {
    : ( @ i ) inner \ → i { ^ + ( vec_len [Tok] a ) ( vec_len [Tok] b ) }
    : Job j @ Job { \ → i { ^ + ( inner ) ( vec_len [Tok] b ) } }
    ^ ( run j )
}

@ made ( @ ( @ i ) ) f → i { : ( @ i ) g ( f ) ^ ( g ) }

@ handed_back ( Vec Tok ) a ( Vec Tok ) b → i {
    ^ ( made \ → ( @ i ) { ^ \ → i { ^ + ( vec_len [Tok] a ) ( vec_len [Tok] b ) } } )
}

// …with one that it makes and moves in before the copies, and a closure
@ made_and_moved ( Vec Tok ) a ( Vec Tok ) b → i {
    ^ ( made \ → ( @ i ) {
        : ( Vec Tok ) c ( toks 1 )
        : ( @ i ) g \ → i { ^ ( vec_len [Tok] b ) }
        ^ \ → i { ^ + ( vec_len [Tok] c ) + ( g ) ( vec_len [Tok] a ) }
    } )
}

// Run `f` with the copy panicking at call k, for k = 1, 2, … until a run finishes.
@ sweep s what ( @ i ) f → v {
    : i base g_live
    : ~ i k 1
    : ~ b done F
    ~ ! done {
        = g_left k
        : ~ i got -1
        : !v PanicInfo r ( recover \ → v { = got ( f ) } )
        ? >= got 0 { = done T } { = k + k 1 }
        ? != g_live base { ( nurl_println ( string_data ( string_from what ) ) ) ( nurl_println `: copies lost or released twice` ) ^ } {}
        ? > k 50 { ^ } {}
    }
    = g_left 0
    ( nurl_println what )
}

@ twice ( @ i ) f → i { : i a ( f ) ^ + a ( f ) }

@ eat sink ( Vec Tok ) v → i { ^ ( vec_len [Tok] v ) }

@ main → i {
    : ( Vec Tok ) a ( toks 2 )
    : ( Vec Tok ) b ( toks 3 )
    ( sweep `two` \ → i { ^ ( two a b ) } )
    ( sweep `nested` \ → i { ^ ( nested a b ) } )
    ( sweep `handed back` \ → i { ^ ( handed_back a b ) } )
    ( sweep `made and moved` \ → i { ^ ( made_and_moved a b ) } )
    : ~ i q 0
    ~ < q 4 {
        : ( Vec Tok ) v ( toks 1 )
        : !v PanicInfo r ( recover \ → v {
            : i n ( twice \ → i {
                : i m ( twice \ → i { ^ ( vec_len [Tok] v ) } )
                ^ + m ( eat v )
            } )
        } )
        = q + q 1
    }
    ( nurl_println ? == g_live 5 `given away` `given away: lost or twice` )
    ^ 0
}
