// AGORA-1625: slices of numbers that a function lends on every call, hands on
// to one that reads them (itself too), reads where a struct holds them, and
// copies into a struct of its own.
: Own { [i items i n }

@ id [i a → [i { ^ a }

@ id2 [i a → [i { ^ ( id a ) }

@ sum [i a i k → i {
    ? >= k . a length { ^ 0 } {}
    ^ + . a k ( sum a + k 1 )
}

@ total [i a → i { ^ ( sum a 0 ) }

@ made i n → Own { ^ @ Own { [i | n n 1] n } }

@ size Own o → i { ^ + . . o items length . o n }

@ at Own o i k → i { ^ . . o items k }

@ last [i a → i {
    : Own o @ Own { a 1 }
    ^ . . o items 2
}

@ last_lent [i a → i {
    : [i b ( id2 a )
    : Own o @ Own { b 1 }
    ^ . . o items 2
}

@ main → i {
    : [i x [i | 1 2 3]
    : [i y ( id2 x )
    : Own o ( made 2 )
    // 6 + 6 + 1 + 3 + 3 + 5 + 1
    : i t + + ( total y ) ( total x ) . y 0
    ^ - + + + + t ( last x ) ( last_lent x ) ( size o ) ( at o 2 ) 25
}
