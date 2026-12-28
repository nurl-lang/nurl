// (AGORA-1874, AGORA-1935) The three marks by which a closure's body tells the
// owner of a capture that it gave the value away: a taken mark beside the
// captures in the environment (`one`, `two`, `arm`), the drop flag of the frame
// that made it, by its address (`framed`, and `nested`, one closure further
// in), a flag of the environment's own (`escapes`). `lent` marks nothing: both
// its captures are read only. selftest.sh takes each mark out, which is a value
// released twice.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_print ( nurl_str_int . h n ) ) } }

: | G { Full H Bare i }

@ mk i n → G { ^ @ G { Full @ H { n ( string_from `a text` ) } } }

@ us G x → i { ^ ?? x { Full q → . q n Bare q → q } }

@ eatg sink G x → i { ^ ( us x ) }

@ eat sink ( Vec i ) x → i { ^ ( vec_len [i] x ) }

@ size ( Vec i ) x → i { ^ ( vec_len [i] x ) }

@ run ( @ i ) f → i { ^ ( f ) }

@ one sink ( Vec i ) a → i {
    : ( @ i ) g \ → i { ^ ( eat a ) }
    ^ ( g )
}

@ two sink ( Vec i ) a sink ( Vec i ) b → i {
    : ( @ i ) g \ → i { ^ + ( eat a ) ( eat b ) }
    ^ ( g )
}

@ arm sink ( Vec i ) a sink ( Vec i ) b b c → i {
    : ( @ i ) g \ → i { ? c { ^ ( eat a ) } {} ^ ( size b ) }
    ^ ( g )
}

@ lent ( Vec i ) a ( Vec i ) b → i {
    : ( @ i ) g \ → i { ^ + ( size a ) ( size b ) }
    ^ ( g )
}

@ framed → i {
    : G a ( mk 1 )
    : ( @ i ) g \ → i { ^ ( eatg a ) }
    ^ ( g )
}

@ nested → i {
    : G a ( mk 2 )
    : ( @ i ) g \ → i { : ( @ i ) h \ → i { ^ ( eatg a ) } ^ ( h ) }
    ^ ( g )
}

@ escapes → i {
    : G a ( mk 3 )
    ^ ( run \ → i { ^ ( eatg a ) } )
}

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    : ~ i n ( lent v v )
    = n + n + ( one ( vec_new [i] ) ) ( two ( vec_new [i] ) ( vec_new [i] ) )
    = n + n ( arm ( vec_new [i] ) ( vec_new [i] ) T )
    = n + n + ( framed ) + ( nested ) ( escapes )
    ^ - n 6
}
