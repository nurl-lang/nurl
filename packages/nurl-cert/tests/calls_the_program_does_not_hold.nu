// A function the translation does not cover, that calls one outside the
// program which has no stub either (`sort_by`, handed a closure): assumed,
// with that closure's interface among its callees, and its changes through
// what it was lent (AGORA-1644). And a struct literal that leaves out its
// last fields, numbers, which are zero.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/sort.nu`

: Shelf { String name i n i m }

@ sort_in_place ( Vec String ) xs → v { ( sort_by [String] xs \ String a String b → i { ^ - ( string_len a ) ( string_len b ) } ) }

@ sorted_names → ( Vec String ) {
    : ( Vec String ) xs ( vec_new [String] )
    ( vec_push [String] xs ( string_from `long` ) )
    ( vec_push [String] xs ( string_from `a` ) )
    ( sort_by [String] xs \ String a String b → i { ^ - ( string_len a ) ( string_len b ) } )
    ^ xs
}

@ shelf → Shelf { ^ @ Shelf { ( string_from `top` ) 2 } }

@ main → i {
    : ( Vec String ) xs ( sorted_names )
    ( sort_in_place xs )
    : Shelf h ( shelf )
    ^ - + ( vec_len [String] xs ) + . h n . h m 4
}
