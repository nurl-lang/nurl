// AGORA-2282: a name for a field, handed to a function that changes what it
// names: in a loop, in a branch and after it, and by a function that is handed
// the struct and of which a caller views another field afterwards.
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: In { String x ( Vec i ) y }
: Rec { ( Vec i ) n String a In k }

@ mk → Rec {
    ^ @ Rec { ( vec_new [i] ) ( string_from `a` ) @ In { ( string_from `x` ) ( vec_new [i] ) } }
}

@ add ( Vec i ) s → v { ( vec_push [i] s 1 ) }

@ once inout Rec r → v {
    : ( Vec i ) s . r n
    ( add s )
}

@ looped inout Rec r → v {
    : ( Vec i ) s . r n
    : ~ i c 0
    ~ < c 3 {
        ( add s )
        = c + c 1
    }
}

@ nested inout Rec r → v {
    : ( Vec i ) t . . r k y
    : ~ i c 0
    ~ < c 2 {
        ( add t )
        = c + c 1
    }
}

@ branched Rec r → v {
    : ( Vec i ) s . r n
    ? > ( vec_len [i] s ) 0 { ( add s ) } {}
    ( add s )
}

@ main → i {
    : ~ Rec p ( mk )
    ( once p )
    ( looped p )
    ( nested p )
    ( branched p )
    : s v ( string_data . p a )
    ^ - + + ( vec_len [i] . p n ) ( vec_len [i] . . p k y ) ( nurl_str_len v ) 9
}
