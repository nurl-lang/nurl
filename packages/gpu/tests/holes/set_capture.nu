$ `stdlib/core/io.nu`
$ `src/gpu.nu`
// The stream launches ride, set to a number: the driver would follow it.
// REFUSED: the global 'g_cuda_capture' is a mutable struct
@ main → i {
    = g_cuda_capture @ CudaWord { 4096 }
    ^ 0
}
