// proc_read_line's timeout is for the whole line (AGORA-1555): a child that
// writes a byte now and then started it over with each, and one that writes
// without a pause was not looked away from at all: its caller got neither the
// timeout nor a line that was there. What had come is kept for the next call.
$ `stdlib/std/process.nu`
$ `stdlib/std/time.nu`
$ `stdlib/core/io.nu`

// The child is this program again.
@ child s what → v {
    ? != 0 ( nurl_str_eq what `parts` ) {
        // eight parts of a line, 250 ms apart
        : ~ i k 0
        ~ < k 8 { ( nurl_print `x` ) ( flush ) ( sleep_ms 250 ) = k + k 1 }
        ( nurl_println `` )
    } {
        // lines, or one line without an end, until somebody stops it
        : ~ String block ( string_new )
        : ~ i k 0
        : b lines != 0 ( nurl_str_eq what `lines` )
        ~ < k 4096 { ( string_push_char block ? & lines == % k 64 63 10 121 ) = k + k 1 }
        ~ T { ( nurl_print ( string_data block ) ) }
    }
}

@ start s what → ProcChild {
    : ( Vec s ) args ( vec_new [s] )
    ( vec_push [s] args what )
    : String self ( string_from ( nurl_argv 0 ) )
    ^ ?? ( process_spawn ( string_data self ) args ) {
        T p → p
        F e → { ( nurl_println `no child` ) ( nurl_exit 1 ) ( nurl_panic `` ) }
    }
}

@ ms_since i t0 → i { ^ / - ( monotonic_ns ) t0 1000000 }

@ main → i {
    ? > ( nurl_argc ) 1 { ( child ( nurl_argv 1 ) ) ^ 0 } {}
    : ProcChild p ( start `parts` )
    : i t0 ( monotonic_ns )
    ?? ( proc_read_line p 600 ) {
        T l → { ( nurl_print `a line: ` ) ( nurl_println ( string_data l ) ) }
        F → { ( nurl_println ? < ( ms_since t0 ) 1500 `no line in time` `too late` ) }
    }
    ?? ( proc_read_line p 0 ) {
        T l → { ( nurl_println ( string_data l ) ) }
        F → { ( nurl_println `nothing` ) }
    }
    : i _w ( proc_wait p )

    // a line is handed over when it is there
    : ProcChild q ( start `lines` )
    : ~ i n 0
    : ~ i k 0
    ~ < k 1000 { ?? ( proc_read_line q 5000 ) { T l → { ? == ( string_len l ) 63 { = n + n 1 } {} } F → {} } = k + k 1 }
    ( nurl_print_int n ) ( nurl_println ` lines` )
    : i _k ( proc_kill q 9 )
    : i _w2 ( proc_wait q )

    // …and no line is no reason to stay
    : ProcChild r ( start `endless` )
    : i t1 ( monotonic_ns )
    = k 0
    = n 0
    ~ < k 5 { ?? ( proc_read_line r 10 ) { T l → { = n + n 1 } F → {} } = k + k 1 }
    ( nurl_print_int n ) ( nurl_println ? < ( ms_since t1 ) 3000 ` lines, in time` ` lines, too late` )
    : i _k2 ( proc_kill r 9 )
    : i _w3 ( proc_wait r )
    ^ 0
}
