// map: §6.5 | A3 | runs-clean | - | AGORA-869: a struct whose slice field views its own Vec field, sent whole on a channel and read by the receiving thread
// The value moves whole into the channel: its view of its own Vec's heap block goes with it, and the block lives as long as the value the other thread takes out (§6.5 forbids views of this side's storage; this one is the value's own). --engine-rawwalk refused nurllama's hfmodel.nu, a mapped file viewing its own bytes in an Arc's payload, pushed into a Vec of shared handles.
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
    ( chan_send [Pair] ch h )
    : i _j ?? t { T th → ( thread_join th ) F _ → 0 }
    ^ 0
}
