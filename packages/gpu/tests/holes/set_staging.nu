$ `stdlib/core/io.nu`
$ `src/gpu.nu`
// The page-locked pair uploads are copied through, pointed elsewhere.
// REFUSED: writing the field 'a' of 'GpuStage' is raw memory
@ main → i {
    ( locked_update [GpuStage] g_gpu_stage \ inout GpuStage p → v { = . p a 4096 } )
    ^ 0
}
