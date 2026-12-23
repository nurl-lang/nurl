// proc_read_line's timeout is for the whole line (AGORA-1555): a child that
// writes a byte now and then started it over with each, and held its caller
// until the line was done. What had come is there for the next call.
$ `stdlib/std/process.nu`
$ `stdlib/std/time.nu`

@ main → i {
    ? == ( posix_const `O_NONBLOCK` ) -1 { ( nurl_println `no line in time` ) ( nurl_println `xxxxxxxx` ) ^ 0 } {}
    : ( Vec s ) args ( vec_new [s] )
    ( vec_push [s] args `-c` )
    ( vec_push [s] args `for i in 1 2 3 4 5 6 7 8; do printf x; sleep 0.25; done; echo` )
    ?? ( process_spawn `sh` args ) {
        T p → {
            : i t0 ( monotonic_ns )
            ?? ( proc_read_line p 600 ) {
                T l → { ( nurl_print `a line: ` ) ( nurl_println ( string_data l ) ) }
                F → { ( nurl_println ? < - ( monotonic_ns ) t0 1500000000 `no line in time` `too late` ) }
            }
            ?? ( proc_read_line p 0 ) {
                T l → { ( nurl_println ( string_data l ) ) }
                F → { ( nurl_println `nothing` ) }
            }
            : i _w ( proc_wait p )
        }
        F e → { ( nurl_println `no child` ) }
    }
    ^ 0
}
