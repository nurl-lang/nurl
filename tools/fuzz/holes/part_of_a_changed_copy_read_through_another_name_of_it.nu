// `: W z y  : ( Vec i ) h . z g  = . y g ( v3 2 )`, `y` a copy of `x` that was given `g` of its own: `h` names it.
// Closed: `h` was read as a name of `x`'s part, and `y` released its own under it. AGORA-1925. ASan: use after free.
// map: §2.2 | A2 | rejected | - | a part of a changed copy, read through a second name of the copy, borrows from the copy
$ `stdlib/core/vec.nu`

: W { ( Vec i ) f ( Vec i ) g }

@ v3 i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ mw i n → W { ^ @ W { ( v3 n ) ( v3 n ) } }

@ sw W x → i { ^ + ( vec_len [i] . x f ) ( vec_at [i] . x g 0 ) }

@ main → i {
    : W x ( mw 1 )
    : ~ W y x
    = . y g ( v3 1 )
    : W z y
    : ( Vec i ) h . z g
    = . y g ( v3 2 )
    ( nurl_println_int + ( vec_len [i] h ) ( sw x ) )
    ^ 0
}
