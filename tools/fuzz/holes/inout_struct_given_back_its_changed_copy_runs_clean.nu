// `: ~ W y x  = . y g ( v3 n )  = x y`, `x` an `inout` parameter: a copy of the struct is given a part of its
// own and stored back.
// Closed: `y` released the part it had been given where it went out of scope, and `x` held it still. AGORA-1925.
// ASan: use after free.
// map: §2.2, §7.6 | A2 | runs-clean | - | the parts a copy was given go with it where it is stored back
$ `stdlib/core/vec.nu`

: W { ( Vec i ) f ( Vec i ) g }

@ v3 i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ mw i n → W { ^ @ W { ( v3 n ) ( v3 n ) } }

@ sw W x → i { ^ + ( vec_len [i] . x f ) ( vec_at [i] . x g 0 ) }

@ g inout W x i n → v { : ~ W y x = . y g ( v3 n ) = x y }

@ main → i {
    : ~ W x ( mw 1 )
    ( g x 7 )
    ( nurl_println_int ( sw x ) )
    ^ 0
}
