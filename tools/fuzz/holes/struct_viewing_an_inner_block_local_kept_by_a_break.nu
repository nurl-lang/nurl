// struct_viewing_an_inner_block_local_kept_by_a_break: AGORA-1440: a struct viewing what a block inside the body binds
// The `break` leaves two blocks at once; the inner one bound the Vec.
// map: §2.12 | A2 | rejected | - | AGORA-1440: a view of a nested block's local kept by a `break`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: W { ( Slice i ) sl i n }

@ made i n → ( Vec i ) { : ~ ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ show ( Slice i ) v → v { ( nurl_println ( nurl_str_int ( slice_at [i] v 0 ) ) ) }

@ main → i {
    : ( Vec i ) g ( made 1 )
    : ~ W w @ W { ( slice_from_vec [i] g ) 1 }
    : ~ i n 0
    ~ < n 3 {
        = n + n 1
        {
            : ( Vec i ) b ( made 5 )
            = w @ W { ( slice_from_vec [i] b ) 2 }
            ? == n 2 { break } {}
        }
        = w @ W { ( slice_from_vec [i] g ) 1 }
    }
    ( show . w sl )
    ^ 0
}
