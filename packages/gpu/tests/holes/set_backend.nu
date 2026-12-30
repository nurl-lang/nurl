$ `stdlib/core/io.nu`
$ `src/gpu.nu`
// The backend changed under buffers that live: an address of one means
// nothing to another.
@ main → i {
    : Gpu g ( gpu_open 0 )
    : GpuBuffer b ( gpu_alloc g 64 )
    = . g_gpu_chosen x 1
    ^ ( gpu_upload_vec b ( vec_zeroed [u] 64 ) )
}
