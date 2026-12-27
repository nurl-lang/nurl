// `: ( Vec i ) z . x g  = . y g ( v3 2 )  = x y`, `y` a copy of `x`: the store gives `x` the part of `y`'s, and
// releases the one `x` had.
// Closed: `z` was taken for a reader of what `x` holds after it. AGORA-1925. ASan: use after free.
// map: §2.2 | A2 | rejected | - | what a stored-back copy replaces in the struct ends for its readers
$ `stdlib/core/vec.nu`

: W { ( Vec i ) f ( Vec i ) g }

@ v3 i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ mw i n → W { ^ @ W { ( v3 n ) ( v3 n ) } }

@ sw W x → i { ^ + ( vec_len [i] . x f ) ( vec_at [i] . x g 0 ) }

@ main → i {
    : ~ W x ( mw 1 )
    : ~ W y x
    : ( Vec i ) z . x g
    = . y g ( v3 2 )
    = x y
    ( nurl_println_int + ( vec_len [i] z ) ( sw x ) )
    ^ 0
}
