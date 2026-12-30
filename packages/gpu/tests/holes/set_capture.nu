$ `stdlib/core/io.nu`
$ `src/gpu.nu`
// The stream launches ride, set to a number: the driver would follow it.
@ main → i {
    = . g_cuda_capture x 4096
    ^ 0
}
