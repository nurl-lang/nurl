// view_into_a_plain_field_beside_shared_handles_in_an_inout_struct_runs_clean: a callee pushes a view of the caller's Vec into a field of its `inout` struct that holds plain slices (`. c fs`), beside another field holding buffers with an Arc inside. The ownership engine (mode B) took the store for one into a value two threads may share, because the struct's type holds a shared handle, and refused the view of the caller's frame.
// map: §6.5 | A3 | runs-clean | - | AGORA-877: a thread store, by path
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/arc.nu`

: Impl { i x }
: Mem { ( Arc Impl ) a }
: Buf { i n ? Mem mem }
: Call {
    ( Vec ( Slice f ) ) fs
    ( Vec Buf ) db
}

@ call_view inout Call c ( Slice f ) v → v {
    ( vec_push [( Slice f )] . c fs v )
}

@ main → i {
    : ~ Call c @ Call { ( vec_new [( Slice f )] ) ( vec_new [Buf] ) }
    : ( Vec f ) a ( vec_new [f] )
    ( vec_push [f] a 1.0 )
    ( call_view c ( slice_from_vec [f] a ) )
    ( nurl_println ( nurl_str_int ( vec_len [( Slice f )] . c fs ) ) )
    ^ 0
}
