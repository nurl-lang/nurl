// tests/sim/strict.nu — what the stand-in for the CUDA driver must stop, one
// wrong program a run: $SIM_WRONG names it. Each ends with status 99 and its own
// `CUDA_SIM: …`; with none named, or one it does not know, all is in order and the
// status 0. (gpukit's tests/stand_in_test.sh runs them.)
$ `stdlib/core/io.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/ext/env.nu`
$ `src/gpu.nu`

// p[at] ← 7, by a kernel of `g`'s, p at `addr`.
// SAFETY: none: this is the program that does wrong, on the stand-in alone.
unsafe @ poke Gpu g i addr i at → v {
    : GpuKernel k ( gpu_compile g `extern "C" __global__ void poke(long long* p, long long at) { p[at] = 7; }` `poke` )
    : ( Vec i ) a ( vec_new [i] )
    ( vec_push [i] a addr )
    ( vec_push [i] a at )
    : i _l ( gpu_launch k 1 1 a )
    : i _s ( gpu_sync g )
}

// SAFETY: as poke.
unsafe @ main → i {
    : String wrong ( env_var_or `SIM_WRONG` `` )
    : s w ( string_data wrong )
    : Gpu g ( gpu_open 0 )
    // (8 bytes: the block's own word, 8 bytes of padding, then the page nobody
    // may touch)
    : GpuBuffer b ( gpu_alloc g 8 )
    ( poke g . b dptr 0 )
    ? != 0 ( nurl_str_eq w `padding` ) { ( poke g . b dptr 1 ) } {}
    ? != 0 ( nurl_str_eq w `page` ) { ( poke g . b dptr 2 ) } {}
    ? != 0 ( nurl_str_eq w `freed` ) {
        : i at . b dptr
        ( gpu_free b )
        ( poke g at 0 )
    } {}
    ? != 0 ( nurl_str_eq w `overlap` ) {
        : GpuBuffer c ( gpu_alloc g 32 )
        : i32 _o ( cuMemcpyDtoD_v2 + . c dptr 8 . c dptr 16 )
    } {}
    ? != 0 ( nurl_str_eq w `device` ) {
        : Gpu g1 ( gpu_open 1 )
        : GpuBuffer b1 ( gpu_alloc g1 8 )
        ( poke g . b1 dptr 0 )
    } {}
    ( nurl_println `in order` )
    ^ 0
}
