// empty_containers_allocate_one_block.nu — an empty HashMap, Set or Deque
// owns its control record and nothing else, and a first element brings the
// buffers. The runtime counts the blocks. (The optimiser may leave out a
// block nothing reads, so each count is held to a limit, not to an exact
// value.)

$ `stdlib/std/bench.nu`
$ `stdlib/std/hashmap.nu`
$ `stdlib/std/set.nu`
$ `stdlib/std/deque.nu`

@ made s what i limit ( @ v ) body → v {
    : i n ( bench_result_allocs_per_op ( bench_run what 100 body ) )
    ( nurl_print what )
    ? <= n limit { ( nurl_println `: ok` ) } {
        ( nurl_print `: ` ) ( nurl_print ( nurl_str_int n ) ) ( nurl_println ` blocks` )
    }
}

@ main → i {
    : ( @ i i ) hash \ i x → i { ^ ( hash_int x ) }
    : ( @ b i i ) eq \ i x i y → b { ^ == x y }
    ( made `an empty map, 1 block` 1 \ → v { : ( HashMap i i ) m ( map_new [i i] ) } )
    ( made `a map of one entry, 4 blocks` 4 \ → v {
        : ( HashMap i i ) m ( map_new [i i] )
        : ?i _m ( map_set [i i] m 1 2 hash eq )
    } )
    ( made `an empty set, 1 block` 1 \ → v { : ( Set i ) s ( set_new [i] ) } )
    ( made `a set of one element, 3 blocks` 3 \ → v {
        : ( Set i ) s ( set_new [i] )
        : b _s ( set_add [i] s 1 hash eq )
    } )
    ( made `an empty deque, 1 block` 1 \ → v { : ( Deque i ) d ( deque_new [i] ) } )
    ( made `a deque of one element, 2 blocks` 2 \ → v {
        : ( Deque i ) d ( deque_new [i] )
        ( deque_push_back [i] d 1 )
    } )
    ^ 0
}
