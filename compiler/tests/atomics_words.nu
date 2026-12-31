// Test: std/atomic.nu's Atomics, many words in one block. Each is 0 at first and
// apart from its neighbours; four threads that add to all of them lose nothing; a
// copy of the handle is the same words; and a word that is not there panics.
$ `stdlib/core/io.nu`
$ `stdlib/std/panic.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/thread.nu`

@ check s what b ok → v { ( nurl_print what ) ( nurl_println ? ok `: ok` `: FAILED` ) }

@ sum Atomics a → i {
    : ~ i s 0
    : ~ i k 0
    ~ < k ( atomics_len a ) { = s + s ( atomics_load a k ) = k + k 1 }
    ^ s
}

@ panics ( @ v ) f → b { ^ ?? ( recover \ → v { ( f ) } ) { T _ → F F _ → T } }

@ main → i {
    : Atomics a ( atomics_new 100 )
    ( check `a hundred words, each 0` & == ( atomics_len a ) 100 == ( sum a ) 0 )
    ( atomics_store a 7 -5 )
    ( check `one is stored, the others stay` & & == ( atomics_load a 7 ) -5 == ( atomics_load a 6 ) 0 == ( atomics_load a 8 ) 0 )
    ( check `an add answers with what was there` & == ( atomics_add a 7 6 ) -5 == ( atomics_load a 7 ) 1 )
    ( atomics_store a 7 0 )
    : ( Vec Thread ) ts ( vec_new [Thread] )
    : ~ i t 0
    ~ < t 4 {
        : Atomics mine ( Atomics_share a )
        ?? ( thread_spawn \ → v {
            : ~ i k 0
            ~ < k 100000 { : i _was ( atomics_add mine % k 100 1 ) = k + k 1 }
        } ) { T h → { ( vec_push [Thread] ts h ) } F _ → {} }
        = t + t 1
    }
    ~ > ( vec_len [Thread] ts ) 0 { ?? ( vec_pop [Thread] ts ) { T h → { : i _r ( thread_join h ) } F → {} } }
    ( check `four threads, a hundred thousand times each` == ( sum a ) 400000 )
    ( check `…a word as often as the next` & == ( atomics_load a 0 ) 4000 == ( atomics_load a 99 ) 4000 )
    ( check `behind the last one` ( panics \ → v { : i _x ( atomics_load a 100 ) } ) )
    ( check `before the first one` ( panics \ → v { ( atomics_store a -1 1 ) } ) )
    : Atomics none ( atomics_new 0 )
    ( check `none at all` & == ( atomics_len none ) 0 ( panics \ → v { : i _x ( atomics_add none 0 1 ) } ) )
    ^ 0
}
