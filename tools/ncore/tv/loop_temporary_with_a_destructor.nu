// loop_temporary_with_a_destructor: a loop's condition reads a number out of a call's result whose type has a destructor of its own
// The result gets an owner to the end of the scope, registered with the panic journal; each round releases the one before (selftest.sh, 2h).
$ `stdlib/core/string.nu`
$ `stdlib/std/panic.nu`

: Conn { i fd }

% Drop Conn { @ drop Conn c → v { ( nurl_eprintln `drop` ) } }

: Kept { Conn c i n }

% Drop Kept { @ drop Kept k → v { ( nurl_eprintln `kept` ) } }

@ mkk i n → Kept { ^ @ Kept { @ Conn { n } 0 } }

@ boom → v { ( panic `boom` ) }

@ kept_loop → v {
    : ~ i k 0
    ~ < k . . ( mkk 9 ) c fd {
        = k + k 2
        ? >= k 6 { ( boom ) } {}
    }
}

@ main → i { : !v PanicInfo r ( recover \ → v { ( kept_loop ) } ) ^ 0 }
