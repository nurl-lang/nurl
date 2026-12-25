// http_listener_that_captures_an_rc_is_refused: the servers' threads call an `http_watch` listener at once, beside the thread that still counts the same Rc
// map: §6.5 | A3 | rejected | - | a listener stands in an Arc, so it is held to what crosses a thread (AGORA-1761)
$ `stdlib/core/string.nu`
$ `stdlib/ext/http_watch.nu`
$ `stdlib/std/rc.nu`

@ main → i {
    : ( Rc i ) r ( rc_new [i] 5 )
    : b _on ( http_watch @ HttpWatch {
        \ s method s scheme s host i port s target i resend → i { : ( Rc i ) _c ( rc_clone [i] r ) ^ 1 }
        \ i at s lines → String { ^ ( string_new ) }
        \ i what i at i n s word → v {}
    } )
    { : HttpWatched _w ( http_sends `GET` `http` `localhost` 80 `/` 0 ) }
    ^ 0
}
