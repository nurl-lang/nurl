// view_of_a_vec_moved_through_nested_literals_into_an_arc_runs_clean: a slice stored in a literal beside an option of a struct holding an Arc whose payload holds the sliced Vec, then the slice read through the literal
// The Vec goes whole through the payload literal, arc_new, the Res literal and the option literal: at each step the slice is a view of the part it went to - also the copy the outer literal already holds (gpu_host_alloc's shape, packages/gpu).
// main 87f2efc, the default build: refused (the slice ended at the move into the literal).
// map: §2.10 | A2 | runs-clean | - | AGORA-869: a view of a Vec follows it through nested literals into an Arc
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/arc.nu`

: Impl { i kind ( Vec i ) host }
: Res { ( Arc Impl ) a }
: Host { ( Slice i ) p i n ? Res own }

@ main → i {
    : ( Vec i ) buf ( vec_new [i] )
    ( vec_push [i] buf 5 )
    : ( Slice i ) p ( slice_from_vec [i] buf )
    : Host h @ Host { p 1 @ ?Res { T @ Res { ( arc_new [Impl] @ Impl { 3 buf } ) } } }
    ^ - ( slice_at [i] . h p 0 ) 5
}
