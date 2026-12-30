$ `stdlib/core/io.nu`
$ `src/gpu.nu`
// A device buffer conjured from a number: safe code may not build one.
// REFUSED: a literal of 'GpuBuffer' is raw memory
@ main → i {
    : GpuBuffer b @ GpuBuffer { 4096 1048576 0 @ ?GpuRes { F } }
    ^ . b bytes
}
