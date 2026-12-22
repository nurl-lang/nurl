// channel_deep_queue.nu — a receive costs the same however long the queue
// is. Two million messages are queued and received: a receive that moved the
// messages behind the one it takes would move 2 * 10^12 of them, minutes of
// work, and the test would time out. The order holds, also while sends and
// receives take turns; a closed channel gives what is left and then nothing;
// and messages still queued when the last handle goes are released.

$ `stdlib/core/string.nu`
$ `stdlib/std/channel.nu`

@ take ( Channel i ) ch → i { ^ ?? ( chan_recv [i] ch ) { T v → v F → -1 } }

@ main → i {
    : i n 2000000
    : ( Channel i ) ch ( chan_new [i] )
    : ~ i k 0
    ~ < k n { : b _s ( chan_send [i] ch k ) = k + k 1 }
    ( nurl_print `queued: ` ) ( nurl_println_int ( chan_len [i] ch ) )
    : ~ i wrong 0
    = k 0
    ~ < k n { ? != ( take ch ) k { = wrong + wrong 1 } {} = k + k 1 }
    ( nurl_print `out of order: ` ) ( nurl_println_int wrong )
    // three in, two out: the queue grows while its front moves
    = wrong 0
    : ~ i in 0
    : ~ i out 0
    ~ < in 3000 {
        : b _a ( chan_send [i] ch in )
        : b _b ( chan_send [i] ch + in 1 )
        : b _c ( chan_send [i] ch + in 2 )
        = in + in 3
        ? != ( take ch ) out { = wrong + wrong 1 } {}
        ? != ( take ch ) + out 1 { = wrong + wrong 1 } {}
        = out + out 2
    }
    ( chan_close [i] ch )
    ( nurl_println ? ( chan_send [i] ch 7 ) `sent after the close` `refused after the close` )
    ~ < out in { ? != ( take ch ) out { = wrong + wrong 1 } {} = out + out 1 }
    ( nurl_print `out of order while it grows: ` ) ( nurl_println_int wrong )
    ( nurl_print `after the last: ` ) ( nurl_println_int ( take ch ) )

    : ( Channel String ) left ( chan_new [String] )
    = k 0
    ~ < k 100 {
        : b _s ( chan_send [String] left ( string_from ( nurl_str_int k ) ) )
        ? == % k 3 0 { : ?String _r ( chan_recv [String] left ) } {}
        = k + k 1
    }
    ( nurl_print `left to the last handle: ` ) ( nurl_println_int ( chan_len [String] left ) )
    ^ 0
}
