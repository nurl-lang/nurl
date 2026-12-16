// A closure hands back a Vec of a data enum a function made: nurlc's value clone of the result, the Vec copied element by element, each element by its tag (AGORA-1187).
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: | Cell {
    Txt String
    Blank
}

@ cells i n → ( Vec Cell ) {
    : ( Vec Cell ) v ( vec_new [Cell] )
    ( vec_push [Cell] v @ Cell { Txt ( string_from `x` ) } )
    ( vec_push [Cell] v @ Cell { Blank } )
    ^ v
}

@ main → i {
    : ( @ ( Vec Cell ) i ) f \ i n → ( Vec Cell ) { ^ ( cells n ) }
    : ( Vec Cell ) r ( f 8 )
    ^ - ( vec_len [Cell] r ) 2
}
