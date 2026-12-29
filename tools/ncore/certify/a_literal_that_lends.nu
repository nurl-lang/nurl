// AGORA-1644: `answer`, `some` and `wrapped` hand back a literal that lends
// what they were handed: a borrow of it, under a struct, an option and an enum
// of the program's own. Each is read while what it lends lives.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: Answer { i code ( Vec i ) body String text }

: | Part { Nothing Payload ( Vec i ) }

@ answer ( Vec i ) body String text → Answer { ^ @ Answer { 200 body text } }

@ some ( Vec i ) body → ?( Vec i ) { ^ @ ?( Vec i ) { T body } }

@ wrapped ( Vec i ) body → Part { ^ @ Part { Payload body } }

@ total ( Vec i ) v → i {
    : ~ i sum 0
    ~ x v { = sum + sum x }
    ^ sum
}

@ eat sink ( Vec i ) v → i { ^ ( vec_len [i] v ) }

@ first ( Vec i ) v String t → i {
    : Answer a ( answer v t )
    ^ + ( total . a body ) + ( string_len . a text ) . a code
}

@ second ( Vec i ) v → i { ^ ?? ( some v ) { T b → ( total b ) F _ → 0 } }

@ third ( Vec i ) v → i { ^ ?? ( wrapped v ) { Payload b → ( total b ) Nothing → 0 } }

@ last → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 5 )
    : ?( Vec i ) a ( some v )
    : i n ?? a { T b → ( total b ) F _ → 0 }
    ^ + n ( eat v )
}

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 40 )
    ( vec_push [i] v 2 )
    ^ - + + ( first v ( string_from `abc` ) ) ( second v ) + ( third v ) ( last ) 335
}
