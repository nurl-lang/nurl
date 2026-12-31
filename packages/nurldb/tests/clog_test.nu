// packages/nurldb/tests/clog_test.nu — the commit log: what is marked is read back,
// at the ends of its parts too; a reader that has an older list sees the marks in
// the parts that it has; and four threads read while one marks and the log grows.
//
//   cd packages/nurldb && NURL_STDLIB=../.. ../../nurl.sh tests/clog_test.nu /tmp/t && /tmp/t

$ `stdlib/core/io.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/rwlock.nu`
$ `src/clog.nu`

: ~ i g_pass 0
: ~ i g_fail 0

@ check s name b ok → v {
    ? ok { = g_pass + g_pass 1 ( nurl_print `  ok   ` ) } { = g_fail + g_fail 1 ( nurl_print `  FAIL ` ) }
    ( nurl_println name )
}

// What transaction `xid` came to: each state, in no order that a part or a word has.
@ fate i xid → i { ^ % / * xid 2654435761 65536 3 }

@ main → i {
    : i n 70000
    : ~ Clog c ( clog_new )
    : ~ b empty T
    : ~ i k 0
    ~ < k 20000 { = empty & empty == ( clog_at c k ) XS_RUNNING = k + k 1 }
    ( check `nothing has finished in a new log` empty )

    // Marked from the end down and, with a list of parts for each, from the start up.
    = c ( clog_grown c - n 1 )
    = k n
    ~ > k 0 { = k - k 1 ( clog_mark c k ( fate k ) ) }
    : ~ Clog up ( clog_new )
    = k 0
    ~ < k n {
        ? ! ( clog_has_room up k ) { = up ( clog_grown up k ) } {}
        ( clog_mark up k ( fate k ) )
        = k + k 1
    }
    : ~ i wrong 0
    = k 0
    ~ < k n {
        ? | != ( clog_at c k ) ( fate k ) != ( clog_at up k ) ( fate k ) { = wrong + wrong 1 } {}
        = k + k 1
    }
    ( check `70,000 transactions, each as it was marked` == wrong 0 )
    ( check `one that is not there is running` == ( clog_at c 1000000000000 ) XS_RUNNING )

    // Marked anew, and nothing beside it changes.
    ( clog_mark c 8192 XS_COMMITTED )
    ( clog_mark c 8192 XS_ABORTED )
    ( check `a second mark takes the place of the first` && == ( clog_at c 8192 ) XS_ABORTED && == ( clog_at c 8191 ) ( fate 8191 ) == ( clog_at c 8193 ) ( fate 8193 ) )

    // To a file and back, with lengths at the ends of a part and of a word.
    : ( Vec i ) lengths ( vec_new [i] )
    ( vec_push [i] lengths 0 ) ( vec_push [i] lengths 1 ) ( vec_push [i] lengths 32 ) ( vec_push [i] lengths 4096 ) ( vec_push [i] lengths 4097 ) ( vec_push [i] lengths 8193 )
    = wrong 0
    ~ len lengths {
        : ( Vec u ) bytes ( clog_bytes up len )
        : Clog back ( clog_of_bytes bytes )
        ? != ( vec_len [u] bytes ) len { = wrong + wrong 1 } {}
        = k 0
        ~ < k + len 40 { ? != ( clog_at back k ) ? < k len ( fate k ) XS_RUNNING { = wrong + wrong 1 } {} = k + k 1 }
    }
    ( check `through its bytes and back` == wrong 0 )

    // An older list.
    : Clog first ( clog_grown ( clog_new ) 0 )
    : Clog later ( clog_grown first 5000 )
    ( clog_mark later 10 XS_COMMITTED )
    ( clog_mark later 5000 XS_COMMITTED )
    ( check `an older list sees a mark in a part that it has` == ( clog_at first 10 ) XS_COMMITTED )
    ( check `…and has none for one behind its parts` && == ( clog_at first 5000 ) XS_RUNNING == ( clog_at later 5000 ) XS_COMMITTED )

    // One marks, in order, takes a longer list where the log has no room, as txn.nu
    // does, and says how far it is; whoever reads after that, by the list there is
    // then, finds everything before it marked, and what is once marked stays.
    : ( RwLocked Clog ) all ( rw_new [Clog] ( clog_new ) )
    : Atomic done ( atomic_new 0 )
    : Atomic bad ( atomic_new 0 )
    : ( Vec Thread ) ts ( vec_new [Thread] )
    : ~ i t 0
    ~ < t 4 {
        : i step + 7 * t 6
        ?? ( thread_spawn \ → v {
            : ~ i seen 0
            ~ < seen n {
                = seen ( atomic_load done )
                : Clog mine { : ( RGuard Clog ) g ( rw_read [Clog] all ) ( Clog_share ( rguard_get [Clog] g ) ) }
                : ~ i j 0
                ~ < j seen { ? != ( clog_at mine j ) + 1 % j 2 { ( atomic_add bad 1 ) } {} = j + j * step 11 }
            }
        } ) { T h → { ( vec_push [Thread] ts h ) } F _ → { ( atomic_add bad 1 ) } }
        = t + t 1
    }
    = k 0
    : ~ Clog own ( clog_new )
    ~ < k n {
        ? ! ( clog_has_room own k ) {
            = own ( clog_grown own k )
            : ( WGuard Clog ) g ( rw_write [Clog] all )
            ( wguard_update [Clog] g \ inout Clog c → v { = c ( Clog_share own ) } )
        } {}
        ( clog_mark own k + 1 % k 2 )
        = k + k 1
        ( atomic_store done k )
    }
    ~ h ts { ( thread_join h ) }
    ( check `four threads read what one marks while the log grows` == ( atomic_load bad ) 0 )

    ( nurl_print `clog_test: ` ) ( nurl_print_int g_pass ) ( nurl_print ` passed, ` ) ( nurl_print_int g_fail ) ( nurl_println ` failed` )
    ^ ? == g_fail 0 0 1
}
