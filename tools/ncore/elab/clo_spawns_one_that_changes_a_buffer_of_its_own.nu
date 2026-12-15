// A closure's code spawns a thread whose closure clears a Vec of its own through a borrow: the spawned code changes elements through a borrow, its spawn wrapper calls it, and so the spawning code does too. Its type's interface says it may as well (AGORA-1187).
$ `stdlib/core/vec.nu`
$ `stdlib/std/thread.nu`

@ main → i {
    : ( @ i i ) run \ i n → i {
        : ( @ v ) body \ → v {
            : ( Vec i ) r ( vec_new [i] )
            ( vec_push [i] r 1 )
            ( vec_clear [i] r )
        }
        : !Thread ThreadErr h ( thread_spawn_owned body )
        ^ ?? h { T t → ( thread_join t ) F _ → n }
    }
    ^ ( run 0 )
}
