// mapped_file_shares_of_two_holders_joined_read_after_runs_clean: AGORA-1151 — a MappedFile's raw pointer points into the Vec it owns beside it in its Arc payload; shares of two holders' files pushed into a Vec, the holders let go, a view of the first share's bytes read after: the payload lives on in the share
// map: §6.5 | A2 | runs-clean | - | AGORA-1151: a sealed representation's pointer into its own field is its own (--engine-rawwalk accepts it too)
$ `stdlib/std/mmap.nu`

: H { MappedFile f }

@ join sink H a sink H b → ( Vec MappedFile ) {
    : ( Vec MappedFile ) v ( vec_new [MappedFile] )
    ( vec_push [MappedFile] v ( MappedFile_share . a f ) )
    ( vec_push [MappedFile] v ( MappedFile_share . b f ) )
    ^ v
}

@ main → i {
    : ( Vec u ) d1 ( vec_zeroed [u] 16 )
    : ( Vec u ) d2 ( vec_zeroed [u] 8 )
    : H a @ H { ( mapped_of_bytes d1 ) }
    : H b @ H { ( mapped_of_bytes d2 ) }
    : ( Vec MappedFile ) r ( join a b )
    : ( Slice u ) s ( mapped_bytes ( vec_at [MappedFile] r 0 ) )
    ^ - ( slice_len [u] s ) 16
}
