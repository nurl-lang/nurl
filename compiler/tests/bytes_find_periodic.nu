// bytes_find_periodic.nu — the searches for bytes in bytes (bytes_index_of,
// which is the C library's memmem or the runtime's, and nurl_byte_substr, the
// runtime's on every target) on what a search is slow or wrong at: needles that
// repeat, in bytes that go on repeating like them. Against the definition on
// random ones; then a megabyte where the needle fits everywhere but for one
// byte, which is over at once in a linear search and never in a quadratic one.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`

@ roll inout u64 x i n → i {
    = x + * x 6364136223846793005 1442695040888963407
    ^ % # i >> x 33 n
}

// `n` letters that repeat every `period`, one in `keep` drawn anew.
@ letters inout u64 x i n i period i of i keep → ( Vec u ) {
    : ( Vec u ) v ( vec_new [u] )
    : ~ i k 0
    ~ < k n {
        ( vec_push [u] v ? || < k period == 0 ( roll x keep ) # u + 97 ( roll x of ) ( vec_at [u] v - k period ) )
        = k + k 1
    }
    ^ v
}

@ defined ( Vec u ) h ( Vec u ) n → i {
    : i m ( vec_len [u] n )
    : ~ i at 0
    ~ <= + at m ( vec_len [u] h ) {
        ? ( slice_bytes_eq ( slice_window [u] ( slice_from_vec [u] h ) at m ) ( slice_from_vec [u] n ) ) { ^ at } {}
        = at + at 1
    }
    ^ -1
}

unsafe @ runtime_find ( Vec u ) h ( Vec u ) n → i {
    ^ ( nurl_byte_substr # s ( vec_data [u] h ) ( vec_len [u] h ) # s ( vec_data [u] n ) ( vec_len [u] n ) )
}

@ index ( Vec u ) h ( Vec u ) n → i { ^ ?? ( bytes_index_of h n ) { T at → at F → -1 } }

@ main → i {
    : ~ u64 x 3
    : ~ i wrong 0
    : ~ i found 0
    : ~ i k 0
    ~ < k 20000 {
        : i period + 1 ( roll x 9 )
        : i of + 2 ( roll x 2 )
        : ( Vec u ) h ( letters x ( roll x 120 ) period of + 1 ( roll x 60 ) )
        : ( Vec u ) n ( letters x + 1 ( roll x 40 ) period of 30 )
        // (every other time it is there)
        : i room - ( vec_len [u] h ) ( vec_len [u] n )
        ? && > room 0 == 0 ( roll x 2 ) {
            : i at ( roll x room )
            : ~ i j 0
            ~ < j ( vec_len [u] n ) { ( vec_put [u] h + at j ( vec_at [u] n j ) ) = j + j 1 }
        } {}
        : i want ( defined h n )
        ? >= want 0 { = found + found 1 } {}
        ? || != ( runtime_find h n ) want != ( index h n ) want { = wrong + wrong 1 } {}
        = k + k 1
    }
    ( nurl_print `periodic needles: ` ) ( nurl_print_int wrong ) ( nurl_print ` wrong, ` )
    ( nurl_print ? > found 5000 `many found\n` `too few found\n` )

    : i big 1048576
    : ( Vec u ) h ( vec_new [u] )
    = k 0
    ~ < k big { ( vec_push [u] h 97 ) = k + k 1 }
    : ( Vec u ) n ( vec_new [u] )
    = k 0
    ~ < k / big 2 { ( vec_push [u] n 97 ) = k + k 1 }
    : ~ b none T
    = k 0
    ~ < k 4 {
        // the byte that does not fit: the first, two between, the last
        : i at / * k - / big 2 1 3
        ( vec_put [u] n at 98 )
        = none && none && == ( runtime_find h n ) -1 == ( index h n ) -1
        ( vec_put [u] n at 97 )
        = k + k 1
    }
    ( nurl_println ? && none == ( runtime_find h n ) 0 `a megabyte that nearly fits: not there` `a megabyte that nearly fits: wrong` )
    ^ 0
}
