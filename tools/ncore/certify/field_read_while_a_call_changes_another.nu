// AGORA-2282: a function that is handed a struct ends what is lent of the
// fields it changes, and of no other: one field, two, one of a struct in it,
// through a name, by what it hands the struct on to, and by itself again.
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: In { String x String y }
: Rec { String a String b ( Vec i ) c In n }

@ mk → Rec {
    ^ @ Rec { ( string_from `one` ) ( string_from `two` ) ( vec_new [i] ) @ In { ( string_from `x` ) ( string_from `y` ) } }
}

@ one inout Rec r → v { ( string_push_str . r b `z` ) }

@ two inout Rec r → v {
    ( string_push_str . r b `z` )
    ( vec_push [i] . r c ( string_len . r a ) )
}

@ inner inout Rec r → v { ( string_push_str . . r n y `z` ) }

@ both inout Rec r → v {
    ( one r )
    ( inner r )
}

@ named inout Rec r → v {
    : String l . r b
    ( string_push_str l `z` )
}

@ lent Rec r → v { ( string_push_str . r b `z` ) }

@ lent_named Rec r → v {
    : String l . r b
    ( string_push_str l `z` )
}

@ again inout Rec r i k → v {
    ? > k 0 {
        ( string_push_str . r b `q` )
        ( again r - k 1 )
    } {}
}

@ main → i {
    : ~ Rec p ( mk )
    : s v ( string_data . p a )
    : s w ( string_data . . p n x )
    ( one p )
    ( two p )
    ( inner p )
    ( both p )
    ( named p )
    ( lent p )
    ( lent_named p )
    ( again p 3 )
    ^ - + ( nurl_str_len v ) + ( nurl_str_len w ) ( string_len . p b ) 16
}
