// diag_mem_take_field_no_empty.nu — mem_take of a struct's field whose type has
// a destructor and no value that drops as nothing: the struct would run the
// destructor again, on zeros. (AGORA-1561)

$ `stdlib/core/vec.nu`

: E { i n }

% Drop E { @ drop E e → v { ( nurl_println_int . e n ) } }

: Rec { ! E E r i k }

unsafe @ take ( Vec Rec ) v → v {
    : *Rec p ( vec_data [Rec] v )
    : !E E x . p r
    ( mem_take x )
}

@ main → i {
    : ( Vec Rec ) v ( vec_new [Rec] )
    ( vec_push [Rec] v @ Rec { @ !E E { F @ E { 3 } } 1 } )
    ( take v )
    ^ 0
}
