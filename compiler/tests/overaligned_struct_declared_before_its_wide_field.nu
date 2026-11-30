// A struct aligned above 16 only through a field whose type is declared
// after it (`Outer` holds `Inner`, which holds a v256), and a generic
// instance over such a type (`( Gen Inner )`), kept in Vecs and read back in
// a `simd` (AVX) body. Each access to them must claim the 16 bytes its
// buffer has, whatever order the types were declared or instantiated in: a
// function naming only `%Outer` had none, and its aligned vector move
// faulted on a buffer ≡ 16 mod 32 (AGORA-1066, CodeRabbit on #2489).
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: Outer { Inner w i k }
: Inner { v256 b String name i tag }
: Gen [T] { T v i n }

simd @ fill ( Vec Outer ) v ( Vec ( Gen Inner ) ) g i n → i {
    : ~ i k 0
    ~ < k n {
        ( vec_push [Outer] v @ Outer { @ Inner { ( nurl_v256_set64 k k k k ) ( string_from `a name long enough to live on the heap` ) k } k } )
        ( vec_push [( Gen Inner )] g @ ( Gen Inner ) { @ Inner { ( nurl_v256_set64 k k k k ) ( string_from `another name long enough for the heap` ) k } k } )
        = k + k 1
    }
    : ~ i e 0
    = k 0
    ~ < k n {
        : Outer o ( vec_at [Outer] v k )
        ? != # i ( nurl_v256_get64 . . o w b 3 ) k { = e + e 1 } {}
        : ( Gen Inner ) x ( vec_at [( Gen Inner )] g k )
        ? != # i ( nurl_v256_get64 . . x v b 2 ) k { = e + e 1 } {}
        = k + k 1
    }
    ^ e
}

@ main → i {
    : ~ i e 0
    : ~ i r 0
    ~ < r 16 {
        : String pad ( string_from `pad` )
        : ( Vec Outer ) v ( vec_new [Outer] )
        : ( Vec ( Gen Inner ) ) g ( vec_new [( Gen Inner )] )
        = e + e ( fill v g 33 )
        = r + r 1
    }
    ( nurl_println_int e )
    ^ 0
}
