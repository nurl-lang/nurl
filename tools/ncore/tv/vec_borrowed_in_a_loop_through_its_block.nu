$ `stdlib/core/vec.nu`

// a loop over a Vec it borrows: its body takes the control block
// (AGORA-1165), `total` hands it on
@ total ( Vec i ) v → i {
    : ~ i s 0
    : ~ i k 0
    ~ < k ( vec_len [i] v ) {
        = s + s ( vec_at [i] v k )
        = k + k 1
    }
    ^ s
}

// a loop over a Vec it takes over: the handle, as before
@ eat sink ( Vec i ) v → i {
    : ~ i n 0
    ~ < n ( vec_len [i] v ) { = n + n 1 }
    ^ n
}

@ f i n → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v n )
    : i t ( total v )
    ^ + ( eat v ) t
}

@ main → i { ^ + ( f 1 ) ( f 5 ) }
