$ `stdlib/core/io.nu`
$ `src/gpu.nu`
// An upload from an address, which nothing says how much lies at.
// REFUSED: 'gpu_upload' is declared 'raw'
@ up GpuBuffer b GpuHost h → i { ^ ( gpu_upload b . h ptr ) }

@ main → i {
    : Gpu g ( gpu_open 0 )
    ^ ( up ( gpu_alloc g 1048576 ) ( gpu_host_alloc 4 ) )
}
