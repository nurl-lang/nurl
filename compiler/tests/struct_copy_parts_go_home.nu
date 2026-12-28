// A copy of a struct (`: ~ W y x`) that is given a part of its own, and stored back into
// the struct it is a copy of: the part goes with it, once. In place, in a loop, through an
// `inout` parameter, on some runs, over one of two structs, and past a panic (AGORA-1925).
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/panic.nu`

: K { i n String s }

% Drop K { @ drop K k → v { ( nurl_print `[drop ` ) ( nurl_print ( nurl_str_int . k n ) ) ( nurl_print `]` ) } }

: W { ( Vec i ) f ( Vec i ) g i n }

: Q { String s ( Vec i ) g }

: N { W w String s }

: O { ? ( Vec i ) o ( Vec i ) g }

@ vv i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ( vec_push [i] v n ) ^ v }

@ sv ( Vec i ) v → i { ^ + ( vec_at [i] v 0 ) ( vec_at [i] v 1 ) }

@ str i n → String { ^ ( string_from ? > n 5 `a text long enough for the heap` `another one, long enough` ) }

@ mw i n → W { ^ @ W { ( vv n ) ( vv n ) n } }

@ sw W x → i { ^ + + ( sv . x f ) * 10 ( sv . x g ) . x n }

@ mq i n → Q { ^ @ Q { ( str n ) ( vv n ) } }

@ sq Q x → i { ^ + ( string_len . x s ) ( sv . x g ) }

@ mn i n → N { ^ @ N { ( mw n ) ( str n ) } }

@ sn N x → i { ^ + ( sw . x w ) ( string_len . x s ) }

@ mo i n → O { ^ @ O { @ ?( Vec i ) { T ( vv n ) } ( vv n ) } }

@ so O x → i { ^ + ?? . x o { T v → ( sv v ) F → 0 } ( sv . x g ) }

@ boom i n → v { ? > n 100 { ( panic `boom` ) } {} }

@ say s name i n → v { ( nurl_print name ) ( nurl_print ` ` ) ( nurl_println_int n ) }

@ back inout W x i n → v { : ~ W y x = . y g ( vv n ) = x y }

@ back_or_not inout W x i n → v { : ~ W y x = . y g ( vv n ) = x ? > n 5 y x }

@ back_text inout Q x i n → v { : ~ Q y x = . y s ( str n ) = . y g ( vv n ) = x y }

@ back_deep inout N x i n → v { : ~ N y x = . . y w g ( vv n ) = x y }

@ back_part inout N x i n → v { : ~ W y . x w = . y g ( vv n ) = . x w y }

@ back_option inout O x i n → v { : ~ O y x = . y o @ ?( Vec i ) { T ( vv n ) } = x y }

@ back_past_a_panic inout W x i n → v { : ~ W y x = . y g ( vv n ) ( boom * n 50 ) = x y }

@ rounds i n → i {
    : ~ W x ( mw 1 )
    : ~ W y x
    : ~ i k 0
    ~ < k n {
        = . y g ( vv k )
        = x y
        = k + k 1
    }
    ^ + ( sw x ) ( sw y )
}

@ some_rounds i n → i {
    : ~ W x ( mw 1 )
    : ~ i k 0
    ~ < k n {
        : ~ W y x
        ? > k 1 { = . y g ( vv k ) } {}
        = x y
        = k + k 1
    }
    ^ ( sw x )
}

@ one_of_two i n → i {
    : ~ W x ( mw 1 )
    : ~ W o ( mw 2 )
    : ~ W y ? > n 5 x o
    = . y g ( vv n )
    = x y
    ^ + ( sw x ) * 1000 ( sw o )
}

@ part_of_its_own → i {
    : W x ( mw 1 )
    : ~ W y x
    = . y g ( vv 3 )
    = . y g . y g
    ^ + ( sw y ) ( sw x )
}

// A part of `x` read through its copy in front of the store back is `x`'s until then.
@ read_in_front inout W x i n → i { : ~ W y x : ( Vec i ) z . y g : i a ( sv z ) = . y g ( vv n ) = x y ^ a }

// …on some runs it is the copy's own, which `z` takes over.
@ read_between i n → i {
    : ~ W x ( mw 1 )
    : ~ W y x
    = . y g ( vv 7 )
    : ( Vec i ) z ? > n 5 . y g . x f
    : i a ( sv z )
    = . y g ( vv 2 )
    = x y
    ^ + a ( sw x )
}

: L { K k ( Vec i ) g }

@ mk i n → K { ^ @ K { n ( str n ) } }

@ owner_of_a_destructor → i {
    : ~ L x @ L { ( mk 1 ) ( vv 1 ) }
    : ~ L y x
    = . y g ( vv 4 )
    = x y
    ^ + . . x k n ( sv . x g )
}

@ main → i {
    : ~ W w ( mw 1 )
    ( back w 7 )
    ( say `back` ( sw w ) )
    ( back_or_not w 9 )
    ( say `on this run` ( sw w ) )
    ( back_or_not w 2 )
    ( say `not on this one` ( sw w ) )
    ?? ( recover \ → v { ( back_past_a_panic w 3 ) } ) { T _ → {} F e → ( say `past a panic` ( sw w ) ) }
    ( back_past_a_panic w 2 )
    ( say `past none` ( sw w ) )
    : ~ Q q ( mq 1 )
    ( back_text q 7 )
    ( say `text` ( sq q ) )
    : ~ N n ( mn 1 )
    ( back_deep n 7 )
    ( say `deep` ( sn n ) )
    ( back_part n 5 )
    ( say `part` ( sn n ) )
    : ~ O o ( mo 1 )
    ( back_option o 6 )
    ( say `option` ( so o ) )
    ( say `rounds` ( rounds 4 ) )
    ( say `some rounds` ( some_rounds 4 ) )
    ( say `one of two` ( one_of_two 9 ) )
    ( say `the other` ( one_of_two 3 ) )
    ( say `its own part` ( part_of_its_own ) )
    ( say `read in front` ( read_in_front w 6 ) )
    ( say `and after` ( sw w ) )
    ( say `read between` + ( read_between 9 ) ( read_between 3 ) )
    ( say `destructor` ( owner_of_a_destructor ) )
    ^ 0
}
