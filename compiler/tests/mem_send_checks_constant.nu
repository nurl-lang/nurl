// ( mem_send_checks [T] ): whether a T can hold a handle whose copies are one
// state — what a Locked operation's crossing check looks for. A panic under
// the lock before that check has passed keeps the lock for such a T, and lets
// it go for any other (stdlib/std/thread.nu LkHold, AGORA-1085). Plain values,
// a String, a Locked of an int: no. A PNCounter, and a struct holding one: yes.
$ `stdlib/core/string.nu`
$ `stdlib/dist/crdt.nu`
$ `stdlib/std/thread.nu`

: Holder { PNCounter c i k }
: Plain { String s i k }

@ main → i {
    ( nurl_println_int ? ( mem_send_checks [i] ) 1 0 )
    ( nurl_println_int ? ( mem_send_checks [Plain] ) 1 0 )
    ( nurl_println_int ? ( mem_send_checks [( Locked i )] ) 1 0 )
    ( nurl_println_int ? ( mem_send_checks [PNCounter] ) 1 0 )
    ( nurl_println_int ? ( mem_send_checks [Holder] ) 1 0 )
    ^ 0
}
