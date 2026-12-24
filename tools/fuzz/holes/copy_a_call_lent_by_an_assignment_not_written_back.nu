// copy_a_call_lent_by_an_assignment_not_written_back: 'b' borrows an element of 'v'
// from the '=' on. The store hands the element's text to 'r', and 'v' still has it.
// map: §7.6 | A3 | rejected | - | a copy that a call lends is one whether a ':' or an '=' gave it (AGORA-1472)
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: P { String a i n }

@ text → String { ^ ( string_from `a text of its own, long enough` ) }

@ f inout ( Vec P ) v P p → v {
    : ~ P b p
    = b ( vec_at [P] v 0 )
    : String r . b a
    = . b a ( text )
    ( nurl_println ( string_data r ) )
}

@ main → i {
    : P p @ P { ( text ) 1 }
    : ~ ( Vec P ) v ( vec_new [P] )
    ( vec_push [P] v @ P { ( text ) 1 } )
    ( f v p )
    ^ 0
}
