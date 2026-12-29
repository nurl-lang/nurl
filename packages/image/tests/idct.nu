// tests/idct.nu — the two inverse DCTs of src/jpeg_idct.nu against each other.
//
// Made blocks, small ones and such as only a damaged file holds: wherever the one
// in sixteen bits takes a block, its samples are the other's. And it takes none
// with a -32768, whose size is no number of sixteen bits, wherever that lies and
// whatever makes up for it.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `src/jpeg_idct.nu`

@ next inout u64 state → i {
    = state + * state 6364136223846793005 1442695040888963407
    ^ # i >> state 33
}

@ main → i {
    ? == ( nurl_cpu_x86_v3 ) 0 { ( nurl_println `idct: nothing to compare on this CPU` ) ^ 0 } {}
    : ( Vec i ) places ( jidct_places )
    : ( Slice i ) at ( slice_from_vec [i] places )
    : ( Vec i16 ) blk ( vec_zeroed [i16] 64 )
    : ( Slice i16 ) c ( slice_from_vec [i16] blk )
    : ( Vec i16 ) near ( vec_zeroed [i16] 64 )  // the steps where jidct_places puts them
    : ( Vec i32 ) steps ( vec_zeroed [i32] 64 )
    : ( Vec i32 ) tmp ( vec_zeroed [i32] 128 )
    : ( Vec u ) one ( vec_zeroed [u] 64 )
    : ( Vec u ) two ( vec_zeroed [u] 64 )
    : ~ u64 state 7
    : ~ i taken 0
    : ~ i refused 0
    : ~ i wrong 0
    : ~ i round 0
    ~ < round 6000 {
        : i kind % round 6
        : ~ i k 0
        ~ < k 64 {
            : i step ? == kind 5 1 + 1 % ( next state ) ? == kind 0 3 60
            ( slice_put [i16] ( slice_from_vec [i16] near ) ( slice_at [i] at k ) # i16 step )
            ( slice_put [i32] ( slice_from_vec [i32] steps ) k # i32 step )
            : i r ( next state )
            : i most ? == kind 1 40 ? == kind 2 400 ? == kind 3 32767 6
            ( slice_put [i16] c k # i16 ? | == kind 5 != 0 % r 5 0 - % >> r 4 + * 2 most 1 most )
            = k + k 1
        }
        // One of -32768 at every place in turn, and others that make up for it (in the
        // same lane of the sum: four and eight places before it).
        ? >= kind 4 {
            : i place / round 6
            ( slice_put [i16] c % place 64 # i16 -32768 )
            ? == kind 5 {
                ( slice_put [i16] c % + place 60 64 # i16 24576 )
                ( slice_put [i16] c % + place 56 64 # i16 8192 )
            } {}
        } {}
        ( jidct_block c ( slice_from_vec [i32] steps ) at ( slice_from_vec [i32] tmp ) ( slice_from_vec [u] two ) 0 8 )
        ? ( jidct_small c ( slice_from_vec [i16] near ) ( slice_from_vec [u] one ) 0 8 ) {
            = taken + taken 1
            ? | >= kind 4 ! ( slice_bytes_eq ( slice_from_vec [u] one ) ( slice_from_vec [u] two ) ) { = wrong + wrong 1 } {}
        } { = refused + refused 1 }
        = round + round 1
    }
    ( nurl_print `idct: ` ) ( nurl_print_int taken ) ( nurl_print ` taken, ` )
    ( nurl_print_int refused ) ( nurl_print ` refused, ` ) ( nurl_print_int wrong ) ( nurl_println ` wrong` )
    ^ ? | == taken 0 > wrong 0 1 0
}
