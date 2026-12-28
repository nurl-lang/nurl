// `: ( Vec i ) z . y g  = . y g ( v3 n )  = x y`, `x` an `inout` parameter, `y` a copy of it: `z` reads what the copy
// had, which is `x`'s until the store.
// Closed: the part was recorded as `z`'s to release, and released by nobody - or `y`'s own was, under `x`.
// AGORA-1925. ASan: use after free.
// map: §2.2, §7.6 | A2 | runs-clean | - | the part a stored-back copy replaces is released once, read or not
$ `stdlib/core/vec.nu`

: W { ( Vec i ) f ( Vec i ) g }

@ v3 i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ mw i n → W { ^ @ W { ( v3 n ) ( v3 n ) } }

@ sw W x → i { ^ + ( vec_len [i] . x f ) ( vec_at [i] . x g 0 ) }

@ g inout W x i n → i {
    : ~ W y x
    : ( Vec i ) z . y g
    : i a ( vec_at [i] z 0 )
    = . y g ( v3 n )
    = x y
    ^ a
}

@ main → i {
    : ~ W x ( mw 1 )
    : i a ( g x 7 )
    ( nurl_println_int + a ( sw x ) )
    ^ 0
}
