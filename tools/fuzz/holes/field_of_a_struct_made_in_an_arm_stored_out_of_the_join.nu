// field_of_a_struct_made_in_an_arm_stored_out_of_the_join: `= . y f  ? c . ( mkb ) f ( mk )`: the struct the call made ends with its arm, so the arm hands on a copy of the field; where the call lends one instead, `. ( vec_at [B] v 0 ) f`, the field comes from outside the arm and is lent.
// Valid programs, clean before AGORA-1577 too.
// map: §7.6 | A2 | runs-clean | - | AGORA-1577: guard, found by the ownership matrix before the merge
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: B { ? String f i k }

@ text s a → String { ^ ( string_from ( nurl_str_cat a `, a text long enough for the heap` ) ) }

@ mk s a → ?String { ^ @ ?String { T ( text a ) } }

@ mkb s a → B { ^ @ B { ( mk a ) 1 } }

@ either b c B b → B { ? c { ^ b } {} ^ ( mkb `made` ) }

@ show ? String x → v { ( nurl_println ?? x { T q → ( string_data q ) F → `none` } ) }

@ made b c → v {
    : ~ B y ( mkb `first` )
    = . y f ? c . ( mkb `field` ) f ( mk `fresh` )
    ( show . y f )
    : ?String z ? c . ( mkb `field` ) f ( mk `fresh` )
    ( show z )
}

@ lent b c ( Vec B ) v B b → v {
    : ~ B y ( mkb `first` )
    = . y f ? c . ( vec_at [B] v 0 ) f ( mk `fresh` )
    ( show . y f )
    = . y f ?? . b f { T _n → . ( either c b ) f F → ( mk `fresh` ) }
    ( show . y f )
}

@ main → i {
    ( made T )
    ( made F )
    : ( Vec B ) v ( vec_new [B] )
    ( vec_push [B] v ( mkb `element` ) )
    : B b ( mkb `parameter` )
    ( lent T v b )
    ( lent F v b )
    ( show . ( vec_at [B] v 0 ) f )
    ( show . b f )
    ^ 0
}
