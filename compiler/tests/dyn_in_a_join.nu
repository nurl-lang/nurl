// Test: a trait object made in an arm of a `?` or a `??` belongs to who takes the
// join: bound, assigned, borrowed by a call, thrown away, or beside an arm that
// hands over one made elsewhere. Each object made says so when it goes, once.
$ `stdlib/core/io.nu`

% Show [T] { @ fmt T self → i }

: Res { i a }

% Show Res { @ fmt Res self → i { ^ . self a } }

% Drop Res { @ drop Res r → v { ( nurl_print ` ~` ) ( nurl_print_int . r a ) } }

: | Kind { One Two Three }

@ mk i a → Res { ^ @ Res { a } }

@ made i a → %Show { ^ ( dyn Show ( mk a ) ) }

@ see %Show s → i { ^ ( fmt s ) }

@ eat sink %Show s → i { ^ ( fmt s ) }

@ say s what i x → v { ( nurl_print what ) ( nurl_print `: ` ) ( nurl_print_int x ) }

@ bound b c → v {
    : %Show o ? c ( dyn Show ( mk 1 ) ) ( dyn Show ( mk 2 ) )
    ( say `bound` ( fmt o ) )
}

@ bound_literals b c → v {
    : %Show o ? c ( dyn Show @ Res { 3 } ) ( dyn Show @ Res { 4 } )
    ( say `of literals` ( fmt o ) )
}

@ of_a_local b c → v {
    : Res r ( mk 5 )
    : %Show o ? c ( dyn Show r ) ( dyn Show ( mk 6 ) )
    ( say `of a local` ( fmt o ) )
}

@ one_made_elsewhere b c → v {
    : %Show o ? c ( made 7 ) ( dyn Show ( mk 8 ) )
    ( say `one made elsewhere` ( fmt o ) )
}

@ assigned b c → v {
    : ~ % Show o ( made 9 )
    = o ? c ( dyn Show ( mk 10 ) ) ( dyn Show ( mk 11 ) )
    ( say `assigned` ( fmt o ) )
}

@ nested b c b d → v {
    : %Show o ? c { ? d ( dyn Show ( mk 12 ) ) ( made 13 ) } { : i k 14 ( dyn Show ( mk k ) ) }
    ( say `nested, and of a block` ( fmt o ) )
}

@ matched Kind k → v {
    : %Show o ?? k { One → ( dyn Show ( mk 15 ) ) Two → ( made 16 ) Three → ( dyn Show @ Res { 17 } ) }
    ( say `of a match` ( fmt o ) )
}

@ main → i {
    ( bound T ) ( bound F ) ( nurl_print `\n` )
    ( bound_literals T ) ( bound_literals F ) ( nurl_print `\n` )
    ( of_a_local T ) ( of_a_local F ) ( nurl_print `\n` )
    ( one_made_elsewhere T ) ( one_made_elsewhere F ) ( nurl_print `\n` )
    ( assigned T ) ( assigned F ) ( nurl_print `\n` )
    ( nested T T ) ( nested T F ) ( nested F F ) ( nurl_print `\n` )
    ( matched One ) ( matched Two ) ( matched Three ) ( nurl_print `\n` )
    : b c > ( nurl_argc ) 0
    ( say `borrowed by a call` ( see ? c ( dyn Show ( mk 18 ) ) ( dyn Show ( mk 19 ) ) ) ) ( nurl_print `\n` )
    ( say `taken by a call` ( eat ? c ( dyn Show ( mk 20 ) ) ( dyn Show ( mk 21 ) ) ) ) ( nurl_print `\n` )
    ( nurl_print `thrown away:` )
    ? c ( dyn Show ( mk 22 ) ) ( dyn Show ( mk 23 ) )
    ( nurl_print `\n` )
    ^ 0
}
