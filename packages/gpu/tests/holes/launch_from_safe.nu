$ `stdlib/core/io.nu`
$ `src/gpu.nu`
// Launching a kernel somebody else compiled: its arguments are addresses.
// REFUSED: 'gpu_launch' is declared 'raw'
@ go GpuKernel k → i {
    : ( Vec i ) a ( vec_new [i] )
    ( vec_push [i] a 4096 )
    ^ ( gpu_launch k 1 1 a )
}

@ main → i { ^ ( go ( gpu_kernel_none ) ) }
