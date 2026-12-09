// view_kept_in_a_literal_beside_its_moved_owner_and_a_second_view_runs_clean: a slice of a Vec kept across the Vec's move into a struct literal whose other field is a slice of another Vec, then both slices read
// The literal's second field is a copied view (AGORA-1174): it holds the other Vec's buffer, and the kept view follows the moved Vec into the literal.
// main 63d130f, the default build: accepted.
// map: §2.10 | A2 | runs-clean | - | AGORA-1174: a live view re-homed with its owner into a literal that also holds a view
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: W { ( Vec i ) v ( Slice i ) u }

@ main → i {
    : ( Vec i ) a ( vec_new [i] )
    ( vec_push [i] a 5 )
    : ( Vec i ) b ( vec_new [i] )
    ( vec_push [i] b 7 )
    : ( Slice i ) s ( slice_from_vec [i] a )
    : ( Slice i ) t ( slice_from_vec [i] b )
    : W w @ W { a t }
    ^ - + ( slice_at [i] s 0 ) ( slice_at [i] t 0 ) 12
}
