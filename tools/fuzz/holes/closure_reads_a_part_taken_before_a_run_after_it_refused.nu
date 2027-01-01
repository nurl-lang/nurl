// closure_reads_a_part_taken_before_a_run_after_it_refused: a closure takes a field of what it captured before it runs another, and reads it after
// When a capture is read was asked of its name only, not of a part of it by another.
// map: §2.11 | A2 | rejected | - | AGORA-2254: a closure takes a field of what it captured before it runs another, and reads it after
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

: St { ( Slice i ) w i k }

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( Slice i ) w ( slice_from_vec [i] v )
    : ( @ i ) grow \ → i { : ~ i k 0 ~ < k 1000 { ( vec_push [i] v k ) = k + k 1 } ^ 0 }
    : St s @ St { w 1 }
    : ( @ i ) both \ → i { : ( Slice i ) t . s w : i x ( grow ) ^ + x ( first t ) }
    ^ ( both )
}
