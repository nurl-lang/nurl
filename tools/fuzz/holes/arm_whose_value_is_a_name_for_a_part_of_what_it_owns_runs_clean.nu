// arm_whose_value_is_a_name_for_a_part_of_what_it_owns_runs_clean: `s` names a part of
// what the arm bound - a field, an element, a field a call lends, a join of one, a
// changeable name - and the arm's owner was never released.
// map: §2.2 | A3 | runs-clean | - | an arm that yields a name for a part of its own binding releases the owner
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: Pair { String f i n }

@ text i n → String { ^ ( string_from `a text long enough for the heap` ) }

@ pair → Pair { ^ @ Pair { ( text 1 ) 1 } }

@ texts → ( Vec String ) {
    : ~ ( Vec String ) v ( vec_new [String] )
    ( vec_push [String] v ( text 1 ) )
    ^ v
}

@ first Pair p → String { ^ . p f }

@ want String s s what → v {
    ? != ( string_len s ) 31 { ( nurl_eprint `probe check failed: ` ) ( nurl_eprintln what ) } {}
}

@ each i k ? i o → v {
    : String a ? > k 0 { : Pair p ( pair ) : String s . p f s } ( text 2 )
    : String b ? > k 0 { : ( Vec String ) v ( texts ) : String s ( vec_at [String] v 0 ) s } ( text 2 )
    : String c ? > k 0 { : Pair p ( pair ) : String s ( first p ) s } ( text 2 )
    : String d ? > k 0 { : Pair p ( pair ) : String s ? > k 1 ( text 4 ) . p f s } ( text 2 )
    : String e ? > k 0 { : Pair p ( pair ) : ~ String s . p f s } ( text 2 )
    : String m ?? o { T u → { : Pair p ( pair ) : String s . p f s } F → ( text 2 ) }
    ( want a `a field` )
    ( want b `an element` )
    ( want c `a field a call lends` )
    ( want d `a join` )
    ( want e `a changeable name` )
    ( want m `a match` )
}

@ main → i {
    ( each 0 @ ?i { F } )
    ( each 1 @ ?i { T 1 } )
    ( each 2 @ ?i { T 1 } )
    ^ 0
}
