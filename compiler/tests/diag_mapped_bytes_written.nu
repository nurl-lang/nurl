// diag_mapped_bytes_written.nu — a mapped file's view is read-only.
//
// file_map maps the pages PROT_READ and any number of threads read them, so
// a write through mapped_bytes' view is a fault. The view is lent out of the
// Arc's payload, and the compiler refuses the write: straight, through a
// helper, and where the bytes are a Vec's (mapped_of_bytes). Reading the
// view, and writing a copy of it, is fine.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/mmap.nu`

@ blank ( Slice u ) s → v { ( slice_put [u] s 0 # u 32 ) }

@ main → i {
    : MappedFile m ( mapped_of_bytes ( vec_zeroed [u] 8 ) )
    : ( Slice u ) view ( mapped_bytes m )
    : ( Vec u ) copy ( slice_to_vec [u] view )
    ( vec_put [u] copy 0 ( slice_at [u] view 1 ) )
    ( slice_put [u] view 0 # u 65 )
    ( blank ( mapped_bytes m ) )
    ^ 0
}
