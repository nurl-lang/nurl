// closure_holder_handed_back.nu — a value that owns nothing but a closure's
// environment, `: Ch { ( @ i ) f }`, is owned like any other: a parameter of
// the type put into a returned literal is a value given away or a copy, a lent
// result handed to a `sink` a copy where it was lent, and a `: ~` closure an
// arm gives a new one keeps it to the end of its own scope. (AGORA-1823)

$ `stdlib/core/vec.nu`

: Ch { ( @ i ) f }

: In { Ch c i n }

: Cx { ( Vec i ) b Ch w }

: Cn { ( Vec i ) b In w }

: Cv { ( Vec i ) f }

@ mkc i n → ( @ i ) {
    : ( Vec i ) v ( vec_new [i] )
    : ~ i k 0
    ~ < k n { ( vec_push [i] v k ) = k + k 1 }
    ^ \ → i { ^ ( vec_len [i] v ) }
}

@ mk i n → Ch { ^ @ Ch { ( mkc n ) } }

@ call Ch c → i { : ( @ i ) g . c f ^ ( g ) }

@ around Ch c → Cx { ^ @ Cx { ( vec_new [i] ) c } }

@ around_a_name In c → Cn { : In d c ^ @ Cn { ( vec_new [i] ) d } }

@ either Ch c b k → Ch { ^ ? k c ( mk 7 ) }

@ eat sink Ch c → i { ^ ( call c ) }

@ given_another ( @ i ) c b k → ( @ i ) { : ~ ( @ i ) r c ? k { = r ( mkc 8 ) } {} ^ r }

@ of_an_option ? ( @ i ) c b k → ?( @ i ) { ^ ? k c @ ?( @ i ) { T ( mkc 9 ) } }

@ vec_either Cv c b k → Cv { ^ ? k c @ Cv { ( vec_new [i] ) } }

@ vec_eat sink Cv c → i { ^ ( vec_len [i] . c f ) }

@ main → i {
    : Cx a ( around ( mk 1 ) )
    ( nurl_println_int ( call . a w ) )
    : Cn b ( around_a_name @ In { ( mk 2 ) 1 } )
    ( nurl_println_int ( call . . b w c ) )
    : ~ i k 0
    ~ < k 2 {
        : Ch q ( mk 3 )
        : Ch r ( either q == k 0 )
        ( nurl_println_int ( eat r ) )
        ( nurl_println_int ( eat q ) )
        ( nurl_println_int ( call ( either ( mk 4 ) == k 0 ) ) )
        : ( @ i ) g ( mkc 5 )
        : ( @ i ) h ( given_another g == k 0 )
        ( nurl_println_int + ( h ) ( g ) )
        ?? ( of_an_option @ ?( @ i ) { T ( mkc 6 ) } == k 0 ) { T o → ( nurl_println_int ( o ) ) F → {} }
        : Cv v @ Cv { ( vec_new [i] ) }
        ( vec_push [i] . v f 1 )
        : Cv w ( vec_either v == k 0 )
        ( nurl_println_int + ( vec_eat w ) * 10 ( vec_eat v ) )
        = k + k 1
    }
    ^ 0
}
