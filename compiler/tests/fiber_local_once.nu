// fiber_local_once.nu — a FiberLocal made as it is first wanted, by many
// threads at once: one key for all of them, and each its own value
// (stdlib/std/fiber_local.nu). A program has 64 keys, so 65 rounds of threads
// that each made one would not get through.

$ `stdlib/core/mem.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/fiber_local.nu`
$ `stdlib/std/panic.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/time.nu`

: Num { i n }

: ~ i g_num 0

unsafe @ num → ( FiberLocal Num ) { ^ ( fiber_local_once [Num] # *u ( mem_addr g_num ) ) }

@ mine → i { ^ ?? ( fiber_local_get [Num] ( num ) ) { T x → . x n F → 0 } }

@ main → i {
    : Atomic ready ( atomic_new 0 )
    : Atomic right ( atomic_new 0 )
    : ( Vec Thread ) all ( vec_new [Thread] )
    : ~ i k 1
    ~ <= k 100 {
        : i n k
        ?? ( thread_spawn \ → v {
            : i _r ( atomic_add ready 1 )
            ~ < ( atomic_load ready ) 100 { ( sleep_ms 0 ) }
            : ?Num _was ( fiber_local_set [Num] ( num ) @ ?Num { T @ Num { n } } )
            ? == n ( mine ) { : i _a ( atomic_add right 1 ) } {}
        } ) { T t → { ( vec_push [Thread] all t ) } F _ → { ( nurl_println `no thread` ) } }
        = k + k 1
    }
    ~ > ( vec_len [Thread] all ) 0 { ?? ( vec_pop [Thread] all ) { T t → { ( thread_join t ) } F → {} } }
    ( nurl_println_int ( atomic_load right ) )
    ( nurl_println_int ( mine ) )
    // Every other key there is, and then none is to be had.
    : ~ i made 0
    : ~ b more T
    ~ more {
        ?? ( recover \ → v { : ( FiberLocal Num ) _l ( fiber_local_new [Num] ) = made + made 1 } ) { T _ → {} F e → { = more F ( nurl_println ( string_data . e msg ) ) } }
    }
    ( nurl_println_int made )
    ^ 0
}
