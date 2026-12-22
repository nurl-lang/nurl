// A message names a type as the source writes it, however deep it is nested:
// the parentheses of a generic inside another one, an option, a closure.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: Pair2 [A B] { A first B second }

@ of_options i x → i {
    : ( Vec ? i ) v ( vec_new [? i] )
    : i r v
    ^ 0
}

@ of_owning_options i x → i {
    : ( Vec ? String ) v ( vec_new [? String] )
    : i r v
    ^ 0
}

@ of_pairs i x → i {
    : ( Vec ( Pair2 ( Vec i ) ( Pair2 s ( Vec String ) ) ) ) v ( vec_new [( Pair2 ( Vec i ) ( Pair2 s ( Vec String ) ) )] )
    : i r v
    ^ 0
}

@ of_closures i x → i {
    : ( Vec ( @ i i ) ) v ( vec_new [( @ i i )] )
    : i r v
    ^ 0
}

@ option_of_a_pair i x → i {
    : ?( Pair2 ( Vec i ) i ) v @ ?( Pair2 ( Vec i ) i ) { F }
    : i r v
    ^ 0
}

@ of_options_of_vecs i x → i {
    : ( Vec ? ( Vec i ) ) v ( vec_new [? ( Vec i )] )
    : i r v
    ^ 0
}

@ a_closure_in_a_pair ( Pair2 ( @ ( Vec i ) s ( Vec String ) ) u ) v → i {
    : i r v
    ^ 0
}

@ moved_twice i x → i {
    : ( Vec i ) h ( vec_new [i] )
    : z @ ( Pair2 ( Vec i ) ( Vec i ) ) { h h }
    ^ 0
}

@ main → i { ^ 0 }
