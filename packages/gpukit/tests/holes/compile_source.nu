$ `stdlib/core/io.nu`
$ `src/dev.nu`
// Kernel source of a program's own compiled into the cache, where a checked
// kernel is looked up by its name.
// REFUSED: 'gk_compile' is declared 'raw'
@ main → i {
    : GpuKit kit ( gk_open 0 )
    ^ ? ( gk_compile kit `extern "C" __global__ void k(long long p){ *(int*)p = 1; }` `k` ) 0 1
}
