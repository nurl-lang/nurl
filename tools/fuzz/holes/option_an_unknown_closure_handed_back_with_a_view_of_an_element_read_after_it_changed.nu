// An option of a raw string of an element, handed back by a closure whose body the
// caller does not know; then the element is given a new value (AGORA-1931).
// map: §2.4 | A2 | rejected | - | an effect through a view the argument holds is one on what it views

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mk i k → String { ^ ( string_from ( nurl_str_cat `a string made for number ` ( nurl_str_int k ) ) ) }

@ go ( @ ?s ( Vec String ) ) f → v {
    : ( Vec String ) v ( vec_new [String] )
    ( vec_push [String] v ( mk 1 ) )
    : ?s q ( f v )
    ( vec_set [String] v 0 ( mk 6 ) )
    ?? q { T z → ( nurl_print z ) F → {} }
}

@ main → i { ( go \ ( Vec String ) x → ?s { ^ @ ?s { T ( string_data ( vec_at [String] x 0 ) ) } } ) ^ 0 }
