// at_end_exits.nu — the program ends while code for its end is running
// (stdlib/std/at_end.nu): one a thread's scope has begun is waited for, one
// that calls exit does not take the older ones along, and one whose panic
// comes from a destructor stops nothing either.
//
// (What is alive at the exit owns nothing: see at_end.nu.)

$ `stdlib/core/string.nu`
$ `stdlib/std/at_end.nu`
$ `stdlib/std/panic.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/time.nu`

: Loud { String name b falls }

% Drop Loud {
    @ drop Loud l → v {
        ( nurl_print `drop ` ) ( nurl_println ( string_data . l name ) )
        ? . l falls { ( panic `in a destructor` ) } {}
    }
}

@ zero → ( Locked i ) { ^ ( locked_new [i] 0 ) }

: ( Locked i ) g_begun ( zero )

@ in_a_scope → v {
    : AtEnd _a ( at_end \ → v {
        ( locked_set [i] g_begun 1 )
        ( sleep_ms 60 )
        ( nurl_println `the scope of a thread has run its own` )
    } )
}

@ main → i {
    : AtEnd _first ( at_end \ → v { ( nurl_println `the oldest` ) } )
    : AtEnd _second ( at_end \ → v {
        : Loud _l @ Loud { ( string_from `what the code made` ) T }
        ( nurl_println `one with a destructor that panics` )
    } )
    : AtEnd _panics ( at_end \ → v {
        : Loud _l @ Loud { ( string_from `what code that panics had made` ) F }
        ( nurl_println `one that panics` )
        ( panic `in the code` )
    } )
    : AtEnd _third ( at_end \ → v {
        ( nurl_println `one that calls exit itself` )
        ( nurl_exit 4 )
    } )
    : AtEnd _last ( at_end \ → v { ( nurl_println `the newest` ) } )
    ?? ( thread_spawn \ → v { ( in_a_scope ) } ) { T t → { ( thread_detach t ) } F _ → { ( nurl_println `no thread` ) } }
    ~ == 0 ( locked_get [i] g_begun ) { ( sleep_ms 1 ) }
    ( nurl_println `main calls exit` )
    ( nurl_exit 3 )
    ^ 0
}
