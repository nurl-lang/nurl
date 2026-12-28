// `= . y g ( v3 1 )  = z y  = . y g ( v3 2 )`, `y` and `z` copies of `x`: `z` names the part `y` had, and `y` is
// given another.
// Closed: `z` was read as a name of `x` alone, so the part of `y`'s own that it held was released under it.
// AGORA-1925. ASan: use after free.
// map: §2.2 | A2 | rejected | - | a name of a copy that was given a part of its own views that part
$ `stdlib/core/vec.nu`

: W { ( Vec i ) f ( Vec i ) g }

@ v3 i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ mw i n → W { ^ @ W { ( v3 n ) ( v3 n ) } }

@ sw W x → i { ^ + ( vec_len [i] . x f ) ( vec_at [i] . x g 0 ) }

@ main → i {
    : W x ( mw 1 )
    : ~ W y x
    : ~ W z x
    = . y g ( v3 1 )
    = z y
    = . y g ( v3 2 )
    ( nurl_println_int + ( sw z ) ( sw x ) )
    ^ 0
}
