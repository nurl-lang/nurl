// `= . y g ( v3 4 )  = x y  ( keep . x g )`, `keep` a `sink`: `y` names what `x` had, the part it once was given too.
// Closed: `y`'s part was taken for one of its own still. AGORA-1925. ASan: use after free.
// map: §2.2, §2.3 | A2 | rejected | - | a copy stored back is a second name again, of its given parts too
$ `stdlib/core/vec.nu`

: W { ( Vec i ) f ( Vec i ) g }

@ v3 i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ mw i n → W { ^ @ W { ( v3 n ) ( v3 n ) } }

@ sw W x → i { ^ + ( vec_len [i] . x f ) ( vec_at [i] . x g 0 ) }

@ keep sink ( Vec i ) v → i { ^ ( vec_len [i] v ) }

@ main → i {
    : ~ W x ( mw 1 )
    : ~ W y x
    = . y g ( v3 4 )
    = x y
    : i a ( keep . x g )
    : i c ( vec_at [i] . y g 0 )
    = . x g ( v3 2 )
    ( nurl_println_int + + a c ( sw x ) )
    ^ 0
}
