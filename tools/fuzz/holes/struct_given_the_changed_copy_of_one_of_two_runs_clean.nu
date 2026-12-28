// `: ~ W y ? > n 3 x o  = . y g ( v3 n )  = x y`: the copy is of `x` on some runs and of `o` on the others.
// Closed: `x` was given the copy's parts and released its own, which on some runs were the same. AGORA-1925. ASan: use after free.
// map: §2.2 | A2 | runs-clean | - | a copy of one of two structs, given a part of its own, is stored into one of them
$ `stdlib/core/vec.nu`

: W { ( Vec i ) f ( Vec i ) g }

@ v3 i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ mw i n → W { ^ @ W { ( v3 n ) ( v3 n ) } }

@ sw W x → i { ^ + ( vec_len [i] . x f ) ( vec_at [i] . x g 0 ) }

@ go i n → i {
    : ~ W x ( mw 1 )
    : W o ( mw 2 )
    : ~ W y ? > n 3 x o
    = . y g ( v3 n )
    = x y
    ^ + ( sw o ) * 10 ( sw x )
}

@ main → i {
    ( nurl_println_int ( go 9 ) )
    ( nurl_println_int ( go 2 ) )
    ^ 0
}
