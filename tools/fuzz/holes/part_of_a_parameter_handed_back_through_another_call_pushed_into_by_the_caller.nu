// part_of_a_parameter_handed_back_through_another_call_pushed_into_by_the_caller: `^ ( id . b v )`, `b` a second name of the parameter: the function lent the field and its caller released it, and the owner read it after.
// Five ways to hand the field back; what the caller pushes into the result reaches the owner in each.
// map: §7.6 | A2 | runs-clean | - | AGORA-1577: a function's result is lent or owned by what the engine says at each `^`, however it is written
$ `stdlib/core/vec.nu`

: Bx { ( Vec i ) v i n }

@ id ( Vec i ) a → ( Vec i ) { ^ a }

@ call Bx p → ( Vec i ) { : Bx b p ^ ( id . b v ) }

@ twice Bx p → ( Vec i ) { : ( Vec i ) b . p v ^ ( id ( id b ) ) }

@ element ( Vec Bx ) p → ( Vec i ) { ^ ( id . ( vec_at [Bx] p 0 ) v ) }

@ block ( Vec Bx ) p → ( Vec i ) { ~ b p { ^ { . b v } } ^ ( vec_new [i] ) }

@ joined Bx p ( Vec i ) other b c → ( Vec i ) { : Bx b p ^ ? c ( id . b v ) other }

@ main → i {
    : Bx o @ Bx { ( vec_new [i] ) 1 }
    : ( Vec i ) other ( vec_new [i] )
    ( vec_push [i] ( call o ) 1 )
    ( vec_push [i] ( twice o ) 2 )
    ( vec_push [i] ( joined o other T ) 3 )
    ( vec_push [i] ( joined o other F ) 4 )
    : ( Vec Bx ) many ( vec_new [Bx] )
    ( vec_push [Bx] many o )
    ( vec_push [i] ( element many ) 5 )
    ( vec_push [i] ( block many ) 6 )
    ( nurl_println_int ( vec_len [i] . ( vec_at [Bx] many 0 ) v ) )
    ( nurl_println_int ( vec_len [i] other ) )
    ^ 0
}
