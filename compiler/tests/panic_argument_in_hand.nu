// An argument that a call takes over is the call's as soon as it is made, and a panic
// in a later argument releases it, once: a value just made, what a literal holds, an
// option, a Vec, a string, a closure's environment, a copy, a binding (AGORA-1902).
// Each shape is run with an argument behind it that panics, and with one that does not.
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/panic.nu`

: K { i n String s }

% Drop K { @ drop K k → v { ( nurl_print `[drop ` ) ( nurl_print ( nurl_str_int . k n ) ) ( nurl_print `]` ) } }

: W { K a String t }

@ text i n → String { ^ ( string_from ? > n 5 `a text long enough for the heap` `another one, long enough as well` ) }

@ kk i n → K { ^ @ K { n ( text n ) } }

@ ww i n → W { ^ @ W { ( kk n ) ( text n ) } }

@ vv i n → ( Vec K ) {
    : ( Vec K ) v ( vec_new [K] )
    ( vec_push [K] v ( kk n ) ) ( vec_push [K] v ( kk + n 1 ) )
    ^ v
}

@ cnt i n → i { ? > n 5 { ( panic `boom` ) } {} ^ n }

@ eat sink K k i m → i { ^ + . k n m }

@ eatw sink W w i m → i { ^ + . . w a n m }

@ eats sink String s i m → i { ^ + ( string_len s ) m }

@ eato sink ? K o i m → i { ^ ?? o { T k → + . k n m F → m } }

@ eatv sink ( Vec K ) v i m → i { ^ + ( vec_len [K] v ) m }

@ eatf sink ( @ i i ) f i m → i { ^ ( f m ) }

@ eat3 sink K a sink K b i m → i { ^ + + . a n . b n m }

@ look K k i m → i { ^ + . k n m }

@ raw i n → s { ^ ( nurl_str_cat `a string of ` ( nurl_str_int n ) ) }

@ lens s a s b i m → i { ^ + + ( nurl_str_len a ) ( nurl_str_len b ) ( cnt m ) }

@ taken sink s a s b i m → i { ^ + + ( nurl_str_len a ) ( nurl_str_len b ) ( cnt m ) }

@ some_taken sink s a s b i m → i {
    ? > m 3 { : s k a ^ + ( nurl_str_len k ) ( cnt m ) } {}
    ^ ( nurl_str_len b )
}

@ run s what i n ( @ i i ) f → v {
    ( nurl_print what ) ( nurl_print `: ` )
    ?? ( recover \ → v { : i r ( f n ) ( nurl_print ` = ` ) ( nurl_println_int r ) } ) { T _ → {} F e → ( nurl_println ` caught` ) }
}

@ all i n → v {
    ( run `fresh` n \ i n → i { ^ ( eat ( kk n ) ( cnt n ) ) } )
    ( run `binding` n \ i n → i { : K k ( kk n ) ^ ( eat k ( cnt n ) ) } )
    ( run `divided by` n \ i n → i { ^ ( eat ( kk n ) / 12 ( cnt n ) ) } )
    ( run `literal` n \ i n → i { ^ ( eatw @ W { ( kk n ) ( text n ) } ( cnt n ) ) } )
    ( run `binding in a literal` n \ i n → i { : K k ( kk n ) ^ ( eatw @ W { k ( text n ) } ( cnt n ) ) } )
    ( run `nested` n \ i n → i { ^ ( eatw ( ww n ) ( cnt n ) ) } )
    ( run `text` n \ i n → i { ^ ( eats ( text n ) ( cnt n ) ) } )
    ( run `lent text` n \ i n → i { : String s ( text n ) ^ + ( eats s ( cnt n ) ) n } )
    ( run `some` n \ i n → i { ^ ( eato @ ?K { T ( kk n ) } ( cnt n ) ) } )
    ( run `none` n \ i n → i { ^ ( eato @ ?K { F } ( cnt n ) ) } )
    ( run `vec` n \ i n → i { ^ ( eatv ( vv n ) ( cnt n ) ) } )
    ( run `closure` n \ i n → i { : String s ( text n ) ^ ( eatf \ i a → i { ^ + a ( string_len s ) } ( cnt n ) ) } )
    ( run `two` n \ i n → i { ^ ( eat3 ( kk n ) ( kk + n 1 ) ( cnt n ) ) } )
    ( run `one of two` n \ i n → i { ^ ( eat3 ( kk n ) ? > n 5 { ( panic `boom` ) ( kk 0 ) } { ( kk 1 ) } n ) } )
    ( run `a join` n \ i n → i { : K k ( kk n ) ^ ( eat ? > n 3 { k } { ( kk 0 ) } ( cnt n ) ) } )
    ( run `inner` n \ i n → i { ^ ( eat ( kk n ) ( eat ( kk + n 1 ) ( cnt n ) ) ) } )
    ( run `element` n \ i n → i { : [i xs [i | 1 2 3 4 5 6] ^ ( eat ( kk n ) . xs n ) } )
    ( run `lent` n \ i n → i { ^ ( look ( kk n ) ( cnt n ) ) } )
    // (…and one in the callee, which has two made strings.)
    ( run `raw` n \ i n → i { ^ ( lens ( raw n ) ( raw 1 ) n ) } )
    ( run `raw by name` n \ i n → i { ^ ( lens a : ( raw n ) b : ( raw 1 ) m : n ) } )
    ( run `raw taken` n \ i n → i { ^ ( taken ( raw n ) ( raw 1 ) n ) } )
    ( run `raw taken on some runs` n \ i n → i { ^ ( some_taken ( raw n ) ( raw 1 ) n ) } )
    ( run `raw in hand` n \ i n → i { ^ ( taken ( raw n ) ( raw 1 ) ( cnt n ) ) } )
}

@ main → i { ( all 4 ) ( all 9 ) ^ 0 }
