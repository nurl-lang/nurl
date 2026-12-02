$ `stdlib/std/panic.nu`
$ `stdlib/core/string.nu`

// (AGORA-1106) A literal whose later field panics while it is built: the
// part built so far (a Pair of b and a fresh Bomb) is registered for the
// panic by one journal-only slot, whose drain releases it whole. Its
// members are one value of the walk, covered by that one registration.

: Bomb { String tag i boom }

% Drop Bomb { @ drop Bomb b → v { ( nurl_print `` ) } }

: Pair { Bomb a Bomb b }
: Outer { Pair p Bomb z }

@ bomb i k → Bomb { ^ @ Bomb { ( string_from `a tag long enough for the heap` ) k } }

@ late i on → Bomb { ? == on 1 { ( panic `panic while building` ) } {} ^ ( bomb 9 ) }

@ nested → v { : Bomb b ( bomb 2 ) : Outer o @ Outer { @ Pair { b ( bomb 3 ) } ( late 1 ) } }

@ main → i {
    : !v PanicInfo r ( recover \ → v { ( nested ) } )
    ^ 0
}
