$ `stdlib/core/io.nu`
$ `src/gpu.nu`
// A device-to-device copy: gpu_dtod is raw (a GpuBuffer may be a view of
// any address).
// REFUSED: 'gpu_dtod' is declared 'raw'
@ main → i {
    : Gpu g ( gpu_open 0 )
    : GpuBuffer b ( gpu_alloc g 64 )
    : GpuBuffer c ( gpu_alloc g 64 )
    ^ ( gpu_dtod b c )
}
