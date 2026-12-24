// at_end.nu — code that runs at the end of its scope, or of the program when
// that comes first (stdlib/std/at_end.nu): once, the newest first, and with
// what it captures. A panic in it is told and stops nothing.

$ `stdlib/core/string.nu`
$ `stdlib/std/at_end.nu`
$ `stdlib/std/panic.nu`

@ say s what → AtEnd {
    : String text ( string_from what )
    ^ ( at_end \ → v { ( nurl_print `at the end: ` ) ( nurl_println ( string_data text ) ) } )
}

// (What `exit` leaves behind in unfinished scopes is never released, so what is
// alive then owns nothing: the leak check of the sanitizer run sees the rest.)
@ give_up → v {
    : AtEnd _a ( at_end \ → v { ( nurl_println `at the end: the scope that called exit` ) } )
    ( nurl_exit 3 )
}

@ scopes → v {
    : AtEnd _outer ( say `the scope around it` )
    {
        : AtEnd _b ( say `a scope of its own` )
        ( nurl_println `in the scope` )
    }
    : !v PanicInfo r ( recover \ → v {
        : AtEnd _c ( say `a panic that is caught` )
        ( panic `out` )
    } )
    ( nurl_println `after the panic` )
}

@ main → i {
    : AtEnd _first ( at_end \ → v { ( nurl_println `at the end: registered first` ) } )
    ( scopes )
    : AtEnd _d ( at_end \ → v { ( panic `in the code itself` ) } )
    : AtEnd _e ( at_end \ → v { ( nurl_println `at the end: registered last` ) } )
    ( give_up )
    ^ 0
}
