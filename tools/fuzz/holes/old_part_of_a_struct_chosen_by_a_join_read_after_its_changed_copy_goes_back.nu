// a join of the changed copy's part and the struct's own: the struct's was released when the copy went back, and read (AGORA-1925).
// map: §2.2 | A2 | rejected | - | a struct given its changed copy back has the new parts: what read its old ones has ended, also where a join chose it
$ `stdlib/core/vec.nu`

: W { ( Vec i ) f ( Vec i ) g }

@ mv i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ mw i n → W { ^ @ W { ( mv n ) ( mv n ) } }

@ test i n → i {
    : ~ W x ( mw 1 )
    : ~ W y x
    = . y g ( mv 2 )
    : ( Vec i ) z ? > n 0 . y g . x g
    = x y
    ^ ( vec_at [i] z 0 )
}

@ main → i { ( nurl_println_int ( test 1 ) ) ( nurl_println_int ( test 0 ) ) ^ 0 }
