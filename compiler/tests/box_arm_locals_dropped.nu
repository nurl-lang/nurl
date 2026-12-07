// box_arm_locals_dropped.nu — a value-bearing arm whose value is a Box drops
// its own Box locals at its exit (AGORA-1166). They leaked: a Box result
// was taken to maybe hold an address of one of them, so they were kept.
// The ASan/LSan corpus run checks that nothing leaks and nothing is freed
// twice; the output checks every value arrived.

$ `stdlib/core/box.nu`

: | E { N i W ( Box E ) ( Box E ) }

@ mk i k → ( Box E ) { ^ ( box_new [E] @ E { N k } ) }

@ id ( Box E ) b → ( Box E ) { ^ b }

@ val ( Box E ) b → i { ^ ?? ( box_get [E] b ) { N k → k _ → 0 } }
// the arm's value is its own local, moved out
@ f1 b c → ( Box E ) {
    ? c { : ( Box E ) sa ( mk 1 ) : ( Box E ) sb ( mk 2 ) sa } { ( mk 8 ) }
}
// the arm's value is a lend of its own local
@ f2 b c → ( Box E ) {
    ? c { : ( Box E ) sa ( mk 3 ) ( id sa ) } { ( mk 8 ) }
}
// a match arm over a tree, value built from the arm's locals
@ f3 ( Box E ) p → ( Box E ) {
    ?? ( box_get [E] p ) {
        W a b → {
            : ( Box E ) sa ( mk 4 )
            : ( Box E ) sb ( mk 5 )
            ( box_new [E] @ E { W sa sb } )
        }
        _ → ( mk 9 )
    }
}

@ main → i {
    : ( Box E ) x1 ( f1 T )
    : ( Box E ) x2 ( f2 T )
    : ( Box E ) w ( box_new [E] @ E { W ( mk 1 ) ( mk 2 ) } )
    : ( Box E ) x3 ( f3 w )
    ( nurl_print_int + + ( val x1 ) * 10 ( val x2 ) * 100 ?? ( box_get [E] x3 ) { W a b → + ( val a ) * 10 ( val b ) _ → 0 } )
    ( nurl_print `\n` )
    ^ 0
}
