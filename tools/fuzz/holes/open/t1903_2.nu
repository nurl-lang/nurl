$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: K { i n String t }

% Drop K { @ drop K h → v { ( nurl_println_int . h n ) } }

: B { ? K f i z }

@ mk i n → ?K { ^ @ ?K { T @ K { n ( string_from `a text long enough for the heap` ) } } }

@ main → i {
    : ( Vec ? K ) v ( vec_new [? K] )
    ( vec_push [? K] v ( mk 1 ) )
    : ~ i r 0
    : ( @ v ) g \ → v { ?? ( vec_get [? K] v 0 ) { T a → { : B y @ B { a 1 } = r + r . y z } F → {} } }
    ( g )
    ^ - r 1
}
