$ `stdlib/core/io.nu`
$ `src/gpu.nu`
// The backend changed under buffers that live: an address of one means
// nothing to another.
// REFUSED: the global 'g_gpu_chosen' is a mutable struct
@ main → i {
    : Gpu g ( gpu_open 0 )
    : GpuBuffer b ( gpu_alloc g 64 )
    = g_gpu_chosen @ GpuChosen { 2 }
    ^ ( gpu_upload_vec b ( vec_zeroed [u] 64 ) )
}
