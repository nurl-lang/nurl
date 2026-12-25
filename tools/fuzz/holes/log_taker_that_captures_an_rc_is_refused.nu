// log_taker_that_captures_an_rc_is_refused: `log_install`'s closure is handed each record by the thread that emits it, whichever that is, beside the thread that still counts the same Rc
// map: §6.5 | A3 | rejected | - | what takes the records stands in an Arc, so it is held to what crosses a thread (AGORA-1589)
$ `stdlib/core/string.nu`
$ `stdlib/std/log_record.nu`
$ `stdlib/std/rc.nu`
$ `stdlib/std/thread.nu`

@ main → i {
    : ( Rc i ) r ( rc_new [i] 5 )
    : i _sdk ( log_install \ LogRecord x → v { : ( Rc i ) _c ( rc_clone [i] r ) } )
    ?? ( thread_spawn \ → v { ( log_emit ( log_record LOG_INFO `there` ) ) } ) { T t → { : i _j ( thread_join t ) } F _ → {} }
    ( log_emit ( log_record LOG_INFO `here` ) )
    ^ 0
}
