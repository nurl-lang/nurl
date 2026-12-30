$ `stdlib/core/io.nu`
$ `src/gpu.nu`
// What a graph being captured is to hold, let go of.
@ main → i {
    ( locked_update [GpuKept] g_gpu_kept \ inout GpuKept k → v { ( vec_clear [GpuRes] . k r ) } )
    ^ 0
}
