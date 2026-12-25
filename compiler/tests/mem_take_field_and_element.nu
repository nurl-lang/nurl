// mem_take_field_and_element.nu — what mem_take may take: a field whose type has
// a value that drops as nothing (it is left in the field), and a whole element
// of a buffer whose container gives the slot up, whatever its type. Each
// destructor runs once. (What it may not take: diag_mem_take_field_no_empty.)

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/hashmap.nu`

: E { i n }

% Drop E {
    @ drop E e → v {
        ( nurl_print `drop ` )
        ( nurl_println_int . e n )
    }
}

: Rec { ( Vec E ) many ? E one ! i E bad ! E i good String text }

unsafe @ take_fields ( Vec Rec ) v → v {
    : *Rec p ( vec_data [Rec] v )
    : ( Vec E ) a . p many
    ( mem_take a )
    : ?E b . p one
    ( mem_take b )
    : !i E c . p bad
    ( mem_take c )
    : !E i d . p good
    ( mem_take d )
    : String s . p text
    ( mem_take s )
    ( nurl_println ( string_data s ) )
}

// A container of the program's own: the last element leaves it.
unsafe @ take_last ( Vec E ) v → E {
    : i at - ( vec_len [E] v ) 1
    : *E p ( vec_data [E] v )
    : E x . p at
    ( mem_take x )
    : b _t ( vec_set_len [E] v at )
    ^ x
}

@ main → i {
    : ( Vec Rec ) v ( vec_new [Rec] )
    : ( Vec E ) many ( vec_new [E] )
    ( vec_push [E] many @ E { 1 } )
    ( vec_push [Rec] v @ Rec { many @ ?E { T @ E { 2 } } @ !i E { F @ E { 3 } } @ !E i { T @ E { 4 } } ( string_from `a text of its own on the heap` ) } )
    ( take_fields v )
    ( nurl_println `fields taken` )
    : ( Vec E ) w ( vec_new [E] )
    ( vec_push [E] w @ E { 5 } )
    ( vec_push [E] w @ E { 6 } )
    : E last ( take_last w )
    ( nurl_println_int . last n )
    // (The library takes a value out of a slot it then gives up.)
    : ( HashMap i E ) m ( map_new [i E] )
    : ?E _o ( map_set [i E] m 1 @ E { 7 } \ i k → i { ^ k } \ i a i b → b { ^ == a b } )
    : ?E gone ( map_remove [i E] m 1 \ i k → i { ^ k } \ i a i b → b { ^ == a b } )
    ( nurl_println ?? gone { T _ → `removed` F _ → `nothing` } )
    ^ 0
}
