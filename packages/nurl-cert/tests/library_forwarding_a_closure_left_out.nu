// A library function that hands a closure on to one that runs it (`heap_free_with` to `vec_each`): it calls a closure through a function it calls (`__clo_callers`), so its closure parameter is of class `any` and its stub, which would not name the closure's call, is left out; main, which calls it, is not translated (AGORA-1293).
$ `stdlib/std/heap.nu`

@ main → i {
    : ( Heap i ) h ( heap_new [i] )
    ( heap_free_with [i] h \ i x → v { ( nurl_print_int x ) } )
    ^ 0
}
