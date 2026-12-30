// diag_mapped_bytes_frozen.nu
// A MappedFile's copies are read by any number of threads, and the pages of a
// mapping take no write at all: what mapped_bytes lends is read-only.

$ `stdlib/core/slice.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/mmap.nu`

@ first_to_one ( Slice u ) bytes → v { ( slice_put [u] bytes 0 # u 1 ) }

@ main → i {
    : MappedFile m ( mapped_of_bytes ( vec_zeroed [u] 16 ) )
    : ( Slice u ) view ( mapped_bytes m )
    ( nurl_println ( nurl_str_int # i ( slice_at [u] view 0 ) ) )
    ( slice_put [u] view 0 # u 1 )
    ( first_to_one ( mapped_bytes m ) )
    ^ 0
}
