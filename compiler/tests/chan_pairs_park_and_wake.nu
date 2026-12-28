// chan_pairs_park_and_wake.nu — sixteen pairs of fibers hand numbers to each
// other over channels, on eight workers. Nearly every receive parks its fiber,
// and the sender on another worker wakes it in the moment the channel's lock is
// free: the fiber's old worker is then not yet done with it. tools/tsan_gate.sh
// runs this one for that moment, which a few runs in a hundred meet
// (AGORA-1961).
//
// requires: live

$ `stdlib/std/async.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/channel.nu`

@ pair i rounds Atomic sum → v {
    : ( Channel i ) there ( chan_new [i] )
    : ( Channel i ) back ( chan_new [i] )
    ( spawn \ → v {
        : ~ i k 0
        ~ < k rounds {
            ( chan_send [i] there k )
            ?? ( chan_recv [i] back ) { T v → { : i _s ( atomic_add sum v ) } F → {} }
            = k + k 1
        }
        ( chan_close [i] there )
    } )
    ( spawn \ → v {
        : ~ b open T
        ~ open {
            ?? ( chan_recv [i] there ) { T v → { ( chan_send [i] back + v 1 ) } F → { = open F } }
        }
    } )
}

@ main → i {
    ( runtime_init 8 )
    : Atomic sum ( atomic_new 0 )
    : ~ i n 0
    ~ < n 16 { ( pair 5000 sum ) = n + n 1 }
    ( runtime_run )
    ( nurl_println ( nurl_str_int ( atomic_load sum ) ) )
    ( runtime_shutdown )
    ^ 0
}
