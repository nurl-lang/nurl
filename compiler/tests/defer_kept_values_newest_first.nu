// What `;` defers keep back is released the last bound first, however many
// defers there are and wherever a value is bound: docs/spec.md §5.3
// (AGORA-1775). Each Tag prints its number as it goes; the texts between are
// the defers' own.
: Tag { i n }

% Drop Tag { @ drop Tag t → v { ( nurl_print ` ` ) ( nurl_print_int . t n ) } }

@ t i n → Tag { ^ @ Tag { n } }

@ say s x → v { ( nurl_print ` ` ) ( nurl_print x ) }

@ several → v {
    : Tag a ( t 1 )
    ; { ( say `d1` ) }
    : Tag b ( t 2 )
    : Tag c ( t 3 )
    ; { ( say `d2` ) }
    : Tag d ( t 4 )
    ; { ( say `d3` ) }
    : Tag e ( t 5 )
}

// A body runs after everything the function bound, the last registered first:
// what it binds goes before the function's own, the last bound first again.
@ in_the_bodies → v {
    : Tag a ( t 1 )
    ; { : Tag p ( t 11 ) ( say `d1` ) }
    : Tag b ( t 2 )
    ; { : Tag q ( t 21 ) : Tag r ( t 22 ) ( say `d2` ) }
}

@ nested → v {
    : Tag a ( t 1 )
    ; {
        : Tag p ( t 11 )
        ; { : Tag x ( t 111 ) ( say `child` ) }
        : Tag q ( t 12 )
        ( say `d1` )
    }
}

@ early i k → v {
    : Tag a ( t 1 )
    ; { ( say `d1` ) }
    ? == k 0 { ^ } {}
    : Tag b ( t 2 )
    ; { ( say `d2` ) }
    ? == k 1 { ^ } {}
    : Tag c ( t 3 )
}

@ in_a_loop → v {
    : Tag a ( t 1 )
    ; { ( say `d1` ) }
    : Tag b ( t 2 )
    : ~ i j 0
    ~ < j 3 {
        : Tag x ( t + 10 j )
        : Tag y ( t + 20 j )
        ; { ( say `loop` ) }
        = j + j 1
    }
    : Tag c ( t 3 )
}

@ handed_back i k → Tag {
    : Tag a ( t 1 )
    ; { ( say `d1` ) }
    : Tag b ( t 2 )
    ; { ( say `d2` ) }
    : Tag c ( t 3 )
    ? == k 0 { ^ a } {}
    ? == k 1 { ^ b } {}
    ^ c
}

@ main → i {
    ( several )
    ( nurl_println `` )
    ( in_the_bodies )
    ( nurl_println `` )
    ( nested )
    ( nurl_println `` )
    : ~ i k 0
    ~ < k 3 { ( early k ) ( nurl_println `` ) = k + k 1 }
    ( in_a_loop )
    ( nurl_println `` )
    = k 0
    ~ < k 3 {
        : Tag r ( handed_back k )
        ( say `back` )
        ( nurl_print_int . r n )
        ( nurl_println `` )
        = k + k 1
    }
    ^ 0
}
