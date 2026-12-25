// payload_of_an_option_lent_on_some_runs_read_and_handed_back_runs_clean: `: ?H o ( pick v c )  : H y ?? o { T x → x F → ( mk 7 ) }  ^ y`, `o` lent on some runs: `y`'s drop flag tells which run it is, and the function answers by it.
// The ownership engine held `x` for the function's own on every run. Under a `:` and a `: ~` option, from a join, a join in an arm and a value block; read and dropped as well.
// map: §7.6 | A2 | runs-clean | - | AGORA-1774
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

: B { H h i z }

@ mk i n → H { ^ @ H { n ( string_from `a text long enough for the heap` ) } }

@ pick ( Vec H ) v b c → ?H {
    ? c { ^ ( vec_get [H] v 0 ) } {}
    ^ @ ?H { T ( mk 2 ) }
}

@ first ( Vec H ) v b c → H {
    : ?H o ( pick v c )
    : H y ?? o { T x → x F → ( mk 7 ) }
    ^ y
}

@ second ( Vec H ) v b c b d → H {
    : ~ ? H o ( pick v c )
    : ~ H y ? d ?? o { T x → x F → ( mk 7 ) } ( mk 8 )
    ^ y
}

@ third ( Vec H ) v b c → H {
    : ?H o ( pick v c )
    : H y { ?? o { T x → x F → ( mk 7 ) } }
    ^ y
}

@ look ( Vec H ) v b c → i {
    : ?H o ( pick v c )
    : H y ?? o { T x → x F → ( mk 7 ) }
    ^ . y n
}

@ main → i {
    : ( Vec H ) v ( vec_new [H] )
    ( vec_push [H] v ( mk 1 ) )
    : H a ( first v T )
    : H b ( first v F )
    : H c ( second v T T )
    : H d ( second v F T )
    : H e ( second v T F )
    : H f ( third v T )
    : H g ( third v F )
    ( nurl_println_int + + . a n * 10 . b n * 100 . c n )
    ( nurl_println_int + + . d n * 10 . e n * 100 . f n )
    ( nurl_println_int + + . g n * 10 ( look v T ) * 100 ( look v F ) )
    ^ 0
}
