$ `stdlib/core/io.nu`
$ `src/dev.nu`
// The kernels of a kit in another order: a name would give another kernel
// than its launch's arguments were made for.
@ main → i {
    : GpuKit kit ( gk_open 0 )
    ( locked_update [GkState] . kit st \ inout GkState s → v { : b _s ( vec_swap [GkKernelEntry] . . s cache e 0 1 ) } )
    ^ 0
}
