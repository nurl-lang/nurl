// payload_with_an_empty_struct_taken_out_of_its_slot: a `vec_get` payload given to a `sink` leaves its slot, which is found by the value's parts where the type has padding. A field with no fields of its own has no bytes: taken for a part, it ended the comparison before the String, and another element's slot was emptied.
// map: §7.6 | A2 | runs-clean | - | AGORA-1471: the elements change places before the payload is given away
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: Unit {}
: R { b ok Unit u String s }
: W { i n R r Unit u }

@ row s t → R { ^ @ R { T @ Unit {} ( string_from t ) } }

@ take sink R r → i { ^ ( string_len . r s ) }

@ whole → v {
    : ( Vec R ) v ( vec_new [R] )
    ( vec_push [R] v ( row `the first text, long enough for a block` ) )
    ( vec_push [R] v ( row `the second text, long enough for a block as well` ) )
    ?? ( vec_get [R] v 0 ) {
        T r → {
            : b _x ( vec_swap [R] v 0 1 )
            ( nurl_println_int ( take r ) )
        }
        F → {}
    }
    ~ x v { ( nurl_println ( string_data . x s ) ) }
}

@ field → v {
    : ( Vec W ) v ( vec_new [W] )
    ( vec_push [W] v @ W { 1 ( row `the first text, long enough for a block` ) @ Unit {} } )
    ( vec_push [W] v @ W { 2 ( row `the second text, long enough for a block as well` ) @ Unit {} } )
    ?? ( vec_get [W] v 0 ) {
        T w → {
            : b _x ( vec_swap [W] v 0 1 )
            ( nurl_println_int ( take . w r ) )
        }
        F → {}
    }
    ~ x v { ( nurl_println ( string_data . . x r s ) ) }
}

@ main → i {
    ( whole )
    ( field )
    ^ 0
}
