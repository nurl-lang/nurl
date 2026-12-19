// (AGORA-1359) A library function that hands a closure on to one that only
// runs it (`heap_free_with` to `vec_each`): the forwarding chain gives both
// `invoke_only` on the closure parameter — `vec_each` only calls `f`, and
// `heap_free_with` only forwards `drop` to `vec_each`'s `f`. The stub names
// the closure's interface as a call; main and the closure translate, the
// program accepted (conditional). Before AGORA-1359 the copy and capture
// counted as value loads, no function in the chain got `invoke_only`, and
// the stub was left out with main ("a library function handed a closure").
$ `stdlib/std/heap.nu`

@ main → i {
    : ( Heap i ) h ( heap_new [i] )
    ( heap_free_with [i] h \ i x → v { ( nurl_print_int x ) } )
    ^ 0
}
