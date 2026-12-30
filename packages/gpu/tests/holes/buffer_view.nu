$ `stdlib/core/io.nu`
$ `src/gpu.nu`
// A view of any address: gpu_buffer_view is raw.
// REFUSED: 'gpu_buffer_view' is declared 'raw'
@ main → i {
    : Gpu g ( gpu_open 0 )
    : GpuBuffer b ( gpu_buffer_view g 4096 1048576 )
    ^ . b bytes
}
