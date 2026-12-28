// the copy's new part, out of a call and through a second name of the copy, is read on after the struct has it (AGORA-1925).
// map: §2.2 | A2 | runs-clean | - | what reads only a part a struct cursor was given of its own has no loan of the struct's
$ `stdlib/core/vec.nu`

: W { ( Vec i ) f ( Vec i ) g }

@ mv i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ mw i n → W { ^ @ W { ( mv n ) ( mv n ) } }

@ id ( Vec i ) v → ( Vec i ) { ^ v }

@ test i n → i {
    : ~ W x ( mw 1 )
    : ~ W y x
    = . y g ( mv + n 2 )
    : ( Vec i ) z ( id . y g )
    : W c y
    : ( Vec i ) u . c g
    = x y
    ^ + ( vec_at [i] z 0 ) ( vec_at [i] u 0 )
}

@ main → i { ( nurl_println_int ( test 1 ) ) ( nurl_println_int ( test 0 ) ) ^ 0 }
