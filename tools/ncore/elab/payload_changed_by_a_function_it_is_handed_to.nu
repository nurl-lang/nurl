// (AGORA-1316) An option's payload handed to a function that changes it in
// place, beside a text, and an owner handed to the same one: the parameter
// is changed through a borrow (A2's `Fn.thru`) for both, and so is the one
// it hands its own on to. (No caller holds an owner of the payload to lend.)

$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

@ add ( Vec i ) a s name → v { ( vec_push [i] a ( nurl_str_len name ) ) }

@ add_on ( Vec i ) a s name → v {
    ( vec_push [i] a 7 )
    ( add a name )
}

@ fill ? ( Vec i ) o s name → i {
    ?? o {
        T a → { ( add_on a name ) }
        F _ → { ^ 1 }
    }
    ^ 0
}

@ main → i {
    : String name ( string_from `abc` )
    : ?( Vec i ) o @ ?( Vec i ) { T ( vec_new [i] ) }
    : i n ( fill o ( string_data name ) )
    : ( Vec i ) w ( vec_new [i] )
    ( add_on w ( string_data name ) )
    ^ - + n ( vec_len [i] w ) 2
}
