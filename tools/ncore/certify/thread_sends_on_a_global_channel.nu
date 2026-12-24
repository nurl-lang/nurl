// A module global set at start, a channel: `make` runs before `main`, a
// spawned thread sends on it and `main` receives (AGORA-1639).
$ `stdlib/std/channel.nu`
$ `stdlib/std/thread.nu`

@ make → ( Channel i ) { ^ ( chan_new [i] ) }

: ( Channel i ) g_ch ( make )

@ send_three → i {
    : b a ( chan_send [i] g_ch 3 )
    ^ ? a 0 1
}

@ main → i {
    : ( @ v ) body \ → v { : i _k ( send_three ) }
    : !Thread ThreadErr r ( thread_spawn_owned body )
    : i j ?? r { T t → ( thread_join t ) F _ → 1 }
    : i n ?? ( chan_recv [i] g_ch ) { T x → x F → 0 }
    ^ + j - n 3
}
