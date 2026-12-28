// `~ < k 4 { = . y g ( v3 k )  = x y }`, `x` an `inout` parameter, `y` a copy of it made in front of the loop.
// Closed: the store of the next round found no flag of the part's own on the way in, so what the round before had
// given back was released under `x`. AGORA-1925. ASan: use after free.
// map: §2.2, §2.6 | A2 | runs-clean | - | the parts a copy was given go with it where it is stored back, in every round
$ `stdlib/core/vec.nu`

: W { ( Vec i ) f ( Vec i ) g }

@ v3 i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ mw i n → W { ^ @ W { ( v3 n ) ( v3 n ) } }

@ sw W x → i { ^ + ( vec_len [i] . x f ) ( vec_at [i] . x g 0 ) }

@ g inout W x → i {
    : ~ W y x
    : ~ i k 0
    ~ < k 4 {
        = . y g ( v3 k )
        = x y
        = k + k 1
    }
    ^ ( sw y )
}

@ main → i {
    : ~ W x ( mw 1 )
    : i a ( g x )
    ( nurl_println_int + a ( sw x ) )
    ^ 0
}
