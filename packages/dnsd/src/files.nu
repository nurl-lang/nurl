// packages/dnsd/src/files.nu — a file's bytes.

$ `stdlib/core/vec.nu`
$ `stdlib/std/hostio.nu`
$ `nums.nu`
$ `buffers.nu`

: i CHUNK 65536

// The bytes of the file `path`, every one of them (a NUL too), at the end
// of `text`. Could it be read?
@ file_bytes s path ( Vec u ) text → b {
    : ( Vec u ) buf ( vec_new [u] )
    ( bytes_zero buf CHUNK )
    : i id ( host_file_open path )
    : ~ i n ? > id 0 1 HOST_ERR
    ~ > n 0 {
        = n ( host_read id buf 0 CHUNK )
        ( copy_bytes buf 0 n text )
    }
    : i _c ( host_close id )
    ^ == n 0
}
