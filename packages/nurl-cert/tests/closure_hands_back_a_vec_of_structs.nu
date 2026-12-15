// A closure hands back a response a function made, its headers a Vec of structs: nurlc's value clone of the result, the Vec copied element by element, each part by part (AGORA-1187).
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: Hdr { String name String value }
: Resp { i code ( Vec Hdr ) hdrs String body }

@ handle i k → Resp {
    : ( Vec Hdr ) hs ( vec_new [Hdr] )
    ( vec_push [Hdr] hs @ Hdr { ( string_from `type` ) ( string_from `text` ) } )
    ^ @ Resp { k hs ( string_from `ok` ) }
}

@ main → i {
    : ( @ Resp i ) f \ i k → Resp { ^ ( handle k ) }
    : Resp r ( f 200 )
    ^ - + . r code ( vec_len [Hdr] . r hdrs ) 201
}
