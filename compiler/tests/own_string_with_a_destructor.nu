// A program's own `String` with a `% Drop` (own_types_named_like_the_librarys):
// dropped by its own destructor, once each, in a struct, in an option and
// where a binding is given a new value (AGORA-1753).
: String { i a i b }

% Drop String { @ drop String x → v { ( nurl_print `drop ` ) ( nurl_println_int . x a ) } }

: Pair { String l String r }

@ mk i a → String { ^ @ String { a * a 2 } }

@ opt i a → ?String { ^ @ ?String { T ( mk a ) } }

@ main → i {
    : Pair p @ Pair { ( mk 1 ) ( mk 2 ) }
    ( nurl_println_int + . . p l b . . p r b )
    ?? ( opt 3 ) { T x → { ( nurl_println_int . x b ) } F → {} }
    : ~ String m ( mk 4 )
    = m ( mk 5 )
    ( nurl_println_int . m a )
    ^ 0
}
