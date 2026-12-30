// The owner a loop takes over in each round (AGORA-2168): nothing leaves the
// loop but the `^`, and the second round reads what the first gave away.
$ `stdlib/core/vec.nu`

@ taken sink ( Vec i ) v → i { ^ ( vec_len [i] v ) }

@ f i n → i {
    : ( Vec i ) v ( vec_new [i] )
    : ~ i k n
    ~ T {
        = k + k ( taken v )
        ? > k 10 { ^ k } {}
        = k + k 1
    }
}

@ main → i { ^ - ( f 3 ) 11 }
