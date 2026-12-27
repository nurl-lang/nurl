// A binding named as an argument is a place the call reads when it runs, and it owns
// its value until then: a later argument that panics, leaves the function by `\` or
// `^`, or gives the binding a new value finds it the binding's (AGORA-1902, 1923).
// The callees stand below their callers: what they do with the argument is not known
// where the call is compiled.
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/panic.nu`

: K { i n String s }

% Drop K { @ drop K k → v { ( nurl_print `[drop ` ) ( nurl_print ( nurl_str_int . k n ) ) ( nurl_print `]` ) } }

@ kk i n → K { ^ @ K { n ( string_from `a text long enough for the heap` ) } }

@ may i n → !i i { ? > n 2 { ^ @ !i i { F 7 } } {} ^ @ !i i { T n } }

@ cnt i n → i { ? > n 2 { ( panic `boom` ) } {} ^ n }

@ by_try i n → !i i { : K k ( kk n ) : i r ( eat k \ ( may n ) ) ^ @ !i i { T r } }

@ by_ret i n → i { : K k ( kk n ) ^ ( eat k ? > n 2 { ^ - 0 1 } { n } ) }

@ by_panic i n → i { : K k ( kk n ) ^ ( eat k ( cnt n ) ) }

@ by_vec i n → !i i { : ( Vec i ) x ( vec_new [i] ) ( vec_push [i] x n ) : i r ( eatv x \ ( may n ) ) ^ @ !i i { T r } }

// (Two of them, and a temporary between.)
@ by_two i n → i { : K a ( kk n ) : K b ( kk + n 10 ) ^ ( eat3 a ( kk + n 20 ) b ( cnt n ) ) }

// (Lent: the caller's before and after.)
@ by_lend i n → !i i { : K k ( kk n ) : i r ( look k \ ( may n ) ) ^ @ !i i { T + r . k n } }

@ show s what ! i i r → v {
    ( nurl_print ` ` ) ( nurl_print what )
    ( nurl_println_int ?? r { T v → v F e → - 0 e } )
}

@ run ( @ i ) f → v {
    ?? ( recover \ → v { ( nurl_println_int ( f ) ) } ) { T _ → {} F e → ( nurl_println ` caught` ) }
}

@ main → i {
    : ~ i n 1
    ~ < n 8 {
        ( show `try ` ( by_try n ) )
        ( nurl_println_int ( by_ret n ) )
        ( run \ → i { ^ ( by_panic n ) } )
        ( show `vec ` ( by_vec n ) )
        ( run \ → i { ^ ( by_two n ) } )
        ( show `lend ` ( by_lend n ) )
        = n + n 4
    }
    ^ 0
}

@ eat K k i m → i { : i r + . k n m ( done k ) ^ r }

@ eat3 K a K b K c i m → i { : i r + + . a n . b n + . c n m ( done a ) ( done b ) ( done c ) ^ r }

@ eatv ( Vec i ) v i m → i { : i r + m ( vec_len [i] v ) ( donev v ) ^ r }

@ look K k i m → i { ^ + . k n m }

@ done sink K k → v {}

@ donev sink ( Vec i ) v → v {}
