// A closure's caller owns what the closure hands back. What the body only lends
// of its parameter, whichever way it is written, is copied for the caller, once;
// a value the body made goes out as it is. AGORA-1955.
$ `stdlib/core/string.nu`

: S { String a ? String o i n }

: O { S in }

@ mk s t → String { ^ ( string_from t ) }

@ show String t → v { ( nurl_println ( string_data t ) ) }

@ new i n → S { ^ @ S { ( mk `a field long enough for the heap` ) @ ?String { T ( mk `a payload long enough for the heap` ) } n } }

@ main → i {
    : ~ S x ( new 0 )
    : ~ S z ( new 1 )
    : O o @ O { ( new 2 ) }
    : ( @ String S ) named \ S q → String { : String r . q a ^ r }
    ( show ( named x ) )
    ( show ( named x ) )
    : ( @ String O ) deep \ O q → String { ^ . . q in a }
    ( show ( deep o ) )
    : ( @ String inout S ) falls \ inout S q → String { . q a }
    ( show ( falls x ) )
    : ( @ String inout S ) whole \ inout S q → String { : S r q ^ . r a }
    ( show ( whole x ) )
    // (its own on one run, the parameter's on the other)
    : ( @ String S ) mixed \ S q → String {
        : ~ String r ( mk `a text the closure made itself` )
        ? > . q n 0 { = r . q a } {}
        ^ r
    }
    ( show ( mixed x ) )
    ( show ( mixed z ) )
    : ( @ String S ) join \ S q → String { ^ ? > . q n 0 ( mk `an arm of a join that made its own` ) . q a }
    ( show ( join x ) )
    ( show ( join z ) )
    : ( @ String S ) match \ S q → String { ^ ?? . q o { T h → h F → . q a } }
    ( show ( match x ) )
    : ( @ ?String S ) wrap \ S q → ?String { : String r . q a ^ @ ?String { T r } }
    ?? ( wrap x ) { T h → ( show h ) F → {} }
    // (…and everything lent is still its owner's)
    ( show . x a )
    ( show . z a )
    ( show . . o in a )
    ^ 0
}
