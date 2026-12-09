// two_views_kept_in_a_literal_of_both_their_moved_owners_runs_clean: a slice of each of two Vecs kept across both Vecs' move into one struct literal, then both slices read
// Both of the literal's fields are moved owners (AGORA-1174): each kept view follows its Vec into the literal, which holds both buffers.
// branch ad9248a, the default build: accepted.
// map: §2.10 | A2 | runs-clean | - | AGORA-1174: two live views re-homed with their owners into one literal
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: W { ( Vec i ) v ( Vec i ) u }

@ main → i {
    : ( Vec i ) a ( vec_new [i] )
    ( vec_push [i] a 5 )
    : ( Vec i ) b ( vec_new [i] )
    ( vec_push [i] b 7 )
    : ( Slice i ) s ( slice_from_vec [i] a )
    : ( Slice i ) t ( slice_from_vec [i] b )
    : W w @ W { a b }
    ^ - + ( slice_at [i] s 0 ) ( slice_at [i] t 0 ) 12
}
