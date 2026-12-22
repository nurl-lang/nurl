// moved_out_result_drops_nothing.nu — a place whose result has moved out holds
// one that drops nothing (AGORA-1392, AGORA-1446). All zeros are a result's
// error arm: where the error has a destructor of its own, it ran on an error
// nobody made (`drop 0`). The place is left as the success arm with nothing in
// it, or, where the payload has a destructor of its own, as an error arm that
// drops nothing. Each case runs with a success and with an error in the
// field, `drop 3` once for each `E` made: handed to a `sink` out of a local, a
// `sink` parameter and an `inout` one, and taken over with mem_take through a
// pointer. The nested ones: an option as the payload, a result as the error,
// and `L`, whose only empty value is an error that is a success of nothing.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: E { i n String t }

% Drop E { @ drop sink E e → v { ( nurl_print `drop ` ) ( nurl_println_int . e n ) } }

: R { ! i E r i k }

: S { ! String E r i k }

: N { ! ? i E r i k }

: M { ! i ! i E r i k }

: L { ! E ! i E r i k }

@ mke → E { ^ @ E { 3 ( string_from `an error text long enough for the heap` ) } }

@ mkr b ok → R {
    ? ok { ^ @ R { @ !i E { T 7 } 1 } } {}
    ^ @ R { @ !i E { F ( mke ) } 1 }
}

@ mks b ok → S {
    ? ok { ^ @ S { @ !String E { T ( string_from `a text long enough for the heap` ) } 1 } } {}
    ^ @ S { @ !String E { F ( mke ) } 1 }
}

@ mkn b ok → N {
    ? ok { ^ @ N { @ !?i E { T @ ?i { T 7 } } 1 } } {}
    ^ @ N { @ !?i E { F ( mke ) } 1 }
}

@ mkm b ok → M {
    ? ok { ^ @ M { @ !i ! i E { T 7 } 1 } } {}
    ^ @ M { @ !i ! i E { F @ !i E { F ( mke ) } } 1 }
}

@ mkl b ok → L {
    ? ok { ^ @ L { @ !E ! i E { T ( mke ) } 1 } } {}
    ^ @ L { @ !E ! i E { F @ !i E { F ( mke ) } } 1 }
}

@ eati sink ! i E x → i { ^ ?? x { T v → v F e → + 100 . e n } }

@ eats sink ! String E x → i { ^ ?? x { T v → ( string_len v ) F e → + 100 . e n } }

@ eatm sink ! i ! i E x → i { ^ ?? x { T v → v F y → 200 } }

@ eatl sink ! E ! i E x → i { ^ ?? x { T v → . v n F y → 300 } }

@ local_i b ok → i { : R r ( mkr ok ) ^ ( eati . r r ) }

@ local_s b ok → i { : S r ( mks ok ) ^ ( eats . r r ) }

@ local_m b ok → i { : M r ( mkm ok ) ^ ( eatm . r r ) }

@ local_l b ok → i { : L r ( mkl ok ) ^ ( eatl . r r ) }

@ param_i sink R r → i { ^ ( eati . r r ) }

@ param_s sink S r → i { ^ ( eats . r r ) }

@ inout_i inout R r → i { : i n ( eati . r r ) = . r r @ !i E { T 9 } ^ n }

@ inout_s inout S r → i { : i n ( eats . r r ) = . r r @ !String E { T ( string_new ) } ^ n }

unsafe @ take_i ( Vec R ) rs → v {
    : *R p ( vec_data [R] rs )
    : !i E x . p r
    ( mem_take x )
}

unsafe @ take_s ( Vec S ) rs → v {
    : *S p ( vec_data [S] rs )
    : !String E x . p r
    ( mem_take x )
}

unsafe @ take_n ( Vec N ) rs → v {
    : *N p ( vec_data [N] rs )
    : !?i E x . p r
    ( mem_take x )
}

unsafe @ take_l ( Vec L ) rs → v {
    : *L p ( vec_data [L] rs )
    : !E ! i E x . p r
    ( mem_take x )
}

@ taken_i b ok → i {
    : ( Vec R ) rs ( vec_new [R] )
    ( vec_push [R] rs ( mkr ok ) )
    ( take_i rs )
    ^ ( vec_len [R] rs )
}

@ taken_s b ok → i {
    : ( Vec S ) rs ( vec_new [S] )
    ( vec_push [S] rs ( mks ok ) )
    ( take_s rs )
    ^ ( vec_len [S] rs )
}

@ taken_n b ok → i {
    : ( Vec N ) rs ( vec_new [N] )
    ( vec_push [N] rs ( mkn ok ) )
    ( take_n rs )
    ^ ( vec_len [N] rs )
}

@ taken_l b ok → i {
    : ( Vec L ) rs ( vec_new [L] )
    ( vec_push [L] rs ( mkl ok ) )
    ( take_l rs )
    ^ ( vec_len [L] rs )
}

@ show s what i n → v { ( nurl_print what ) ( nurl_print ` ` ) ( nurl_println_int n ) }

@ all b ok → v {
    ( show `local i` ( local_i ok ) )
    ( show `local s` ( local_s ok ) )
    ( show `param i` ( param_i ( mkr ok ) ) )
    ( show `param s` ( param_s ( mks ok ) ) )
    { : ~ R r ( mkr ok ) ( show `inout i` ( inout_i r ) ) }
    { : ~ S r ( mks ok ) ( show `inout s` ( inout_s r ) ) }
    ( show `taken i` ( taken_i ok ) )
    ( show `taken s` ( taken_s ok ) )
    ( show `local m` ( local_m ok ) )
    ( show `taken n` ( taken_n ok ) )
    ( show `local l` ( local_l ok ) )
    ( show `taken l` ( taken_l ok ) )
}

@ main → i {
    ( all T )
    ( all F )
    ^ 0
}
