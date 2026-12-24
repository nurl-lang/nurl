// The text sent on the global channel is the receiver's (AGORA-1639).
$ `stdlib/core/string.nu`
$ `stdlib/std/channel.nu`

@ make → ( Channel String ) { ^ ( chan_new [String] ) }

: ( Channel String ) g_ch ( make )

@ main → i {
    : String s ( string_from `sent` )
    : b _b ( chan_send [String] g_ch s )
    ^ ( string_len s )
}
