// a name of an `inout` struct's part, beside a `: ~` one that may read the copy's: the store back released the part under both (AGORA-1925).
// map: §2.2 | A2 | rejected | - | a struct given its changed copy back has the new parts: what read its old ones has ended, also where a join chose it
$ `stdlib/core/vec.nu`

: W { ( Vec i ) f ( Vec i ) g }

@ mv i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ mw i n → W { ^ @ W { ( mv n ) ( mv n ) } }

@ ch inout W x i n → i {
    : ~ W y x
    : ( Vec i ) z . x g
    = . y g ( mv 2 )
    : ~ ( Vec i ) q z
    ? > n 0 { = q . y g } {}
    = x y
    ^ + ( vec_at [i] z 0 ) ( vec_len [i] q )
}

@ test i n → i { : ~ W x ( mw 1 ) ^ ( ch x n ) }

@ main → i { ( nurl_println_int ( test 1 ) ) ( nurl_println_int ( test 0 ) ) ^ 0 }
