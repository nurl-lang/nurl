// AGORA-1644: what a literal keeps of a parameter. `opened` keeps a view of the
// text it reads, which nothing moves. `noted` copies a struct and an enum that
// its caller goes on owning. `planned` puts one struct of numbers into two
// places. `same` compares two handles by address, a number that the calculus
// has nothing of, and `shared` makes one more share of an `Rc`.
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/rc.nu`

: Reader { ( Slice u ) data i pos }

: Name { String text i id }

: | Mark { None Text String Many ( Vec i ) }

: Note { Name name Mark mark i at }

: Spec { i p i q }

: Plan { Spec spec ( Vec i ) work }

@ rest inout Reader r → i {
    = . r pos + . r pos 1
    ^ - ( slice_len [u] . r data ) . r pos
}

@ opened ( Slice u ) data → i {
    : ~ Reader r @ Reader { data 0 }
    ^ ( rest r )
}

@ noted ( Vec Note ) all Name name Mark mark → v {
    ( vec_push [Note] all @ Note { name mark ( vec_len [Note] all ) } )
}

@ sum Spec a Spec b → i { ^ + . a p . b q }

@ planned Spec spec → i {
    : Spec s @ Spec { . spec q . spec p }
    : Plan plan @ Plan { s ( vec_new [i] ) }
    ( vec_push [i] . plan work ( sum s spec ) )
    ^ + ( vec_len [i] . plan work ) ( sum s . plan spec )
}

@ address ( Rc i ) a → i { ^ ? == 0 ( rc_get [i] a ) 0 # i a }

@ same ( Rc i ) a ( Rc i ) b → b { ^ == ( address a ) ( address b ) }

@ shared → b {
    : ( Rc i ) a ( rc_new [i] 1 )
    : ( Rc i ) b ( rc_clone [i] a )
    ^ ( same a b )
}

@ main → i {
    : ( Vec u ) v ( vec_new [u] )
    ( vec_push [u] v # u 65 )
    : ( Vec Note ) all ( vec_new [Note] )
    : Name name @ Name { ( string_from `a` ) 1 }
    : Mark mark @ Mark { Text ( string_from `b` ) }
    ( noted all name mark )
    ( noted all name mark )
    ( nurl_println_int + + ( opened ( slice_from_vec [u] v ) ) ( vec_len [Note] all ) + ( planned @ Spec { 1 2 } ) ? ( shared ) 1 0 )
    ^ 0
}
