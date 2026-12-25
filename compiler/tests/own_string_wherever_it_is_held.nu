// A program's own type named `String`, with no import of core/string.nu, is a
// type of the program's, wherever it is held: `%String` is the library's
// handle only in a program that has the library's. Taken for it, a literal's
// text was read as a control block and released as one (AGORA-1753).
$ `stdlib/core/vec.nu`

: String { s ptr i n }

: Bx { String t i n }

: | Shape { Text String Num i }

% Show {
    @ show Self x → s
}

% Show String { @ show String x → s { ^ . x ptr } }

@ lit s p i n → String { ^ @ String { p n } }

@ maybe b y → ?String { ? y { ^ @ ?String { T ( lit `an option` 9 ) } } { ^ @ ?String { F } } }

@ later String x → ( @ v ) { ^ \ → v { ( nurl_println . x ptr ) } }

@ main → i {
    : Bx b @ Bx { ( lit `a field` 7 ) 2 }
    ( nurl_println . . b t ptr )
    ?? ( maybe T ) { T t → { ( nurl_println . t ptr ) } F → {} }
    ?? ( maybe F ) { T t → { ( nurl_println . t ptr ) } F → { ( nurl_println `none` ) } }
    : Shape sh @ Shape { Text ( lit `a payload` 9 ) }
    ?? sh { Text t → { ( nurl_println . t ptr ) } Num k → { ( nurl_println_int k ) } }
    : ( Vec String ) v ( vec_new [String] )
    ( vec_push [String] v ( lit `an element` 10 ) )
    ( vec_push [String] v ( lit `another` 7 ) )
    ( nurl_println . ( vec_at [String] v 1 ) ptr )
    ( nurl_println_int . ( vec_at [String] v 0 ) n )
    : ( @ v ) f ( later ( lit `a capture` 9 ) )
    ( f )
    ( nurl_println ( show ( lit `a trait` 7 ) ) )
    ^ - . b n 2
}
