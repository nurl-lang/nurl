// map: §6.5 | A3 | rejected | - | AGORA-869: a self-viewing struct sent whole on a channel, a copy of its view kept on this side and read after
// The receiving thread may release the value, and the Vec its view points into, while this side reads the copy: sending moves the value, which ends every view of it held here (§2.1). Still refused beside the value taking its own views with it.
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/channel.nu`

: Pair { ( Slice i ) s ( Vec i ) v }

@ mk i x → Pair {
    : ( Vec i ) a ( vec_new [i] )
    ( vec_push [i] a x )
    : ~ Pair h @ Pair { ( slice_empty [i] ) a }
    = . h s ( slice_from_vec [i] . h v )
    ^ h
}

@ main → i {
    : ( Channel Pair ) ch ( chan_new [Pair] )
    : !Thread ThreadErr t ( thread_spawn \ → v { ?? ( chan_recv [Pair] ch ) { T g → { ( nurl_println_int ( slice_at [i] . g s 0 ) ) } F → {} } } )
    : Pair h ( mk 42 )
    : ( Slice i ) c . h s
    ( chan_send [Pair] ch h )
    ( nurl_println_int ( slice_at [i] c 0 ) )
    : i _j ?? t { T th → ( thread_join th ) F _ → 0 }
    ^ 0
}
