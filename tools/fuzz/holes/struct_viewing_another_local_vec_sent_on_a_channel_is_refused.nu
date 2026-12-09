// map: §6.5 | A3 | rejected | - | AGORA-869: a struct whose slice field views another local Vec, sent whole on a channel, the Vec released before the receiver reads
// The view is of this side's storage, not of the value's own: the receiving thread may read it after this frame released the Vec (§6.5). Still refused beside a self-viewing value sent whole, which takes its views with it.
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/channel.nu`
$ `stdlib/std/time.nu`

: Pair { ( Slice i ) s ( Vec i ) v }

@ main → i {
    : ( Channel Pair ) ch ( chan_new [Pair] )
    : !Thread ThreadErr t ( thread_spawn \ → v { ?? ( chan_recv [Pair] ch ) { T g → { ( sleep_ms 50 ) ( nurl_println_int ( slice_at [i] . g s 0 ) ) } F → {} } } )
    : ( Vec i ) b ( vec_new [i] )
    ( vec_push [i] b 7 )
    : Pair h @ Pair { ( slice_from_vec [i] b ) ( vec_new [i] ) }
    ( chan_send [Pair] ch h )
    ( vec_free [i] b )
    : i _j ?? t { T th → ( thread_join th ) F _ → 0 }
    ^ 0
}
