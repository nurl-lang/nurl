// proc_read_line's timeout is for the whole line (AGORA-1555): a child that
// writes a byte now and then started it over with each, and held its caller
// until the line was done. What had come is there for the next call.
$ `stdlib/std/process.nu`
$ `stdlib/std/time.nu`
$ `stdlib/core/io.nu`

// The child is this program again: eight parts of a line, 250 ms apart.
@ trickle → v {
    : ~ i k 0
    ~ < k 8 {
        ( nurl_print `x` )
        ( flush )
        ( sleep_ms 250 )
        = k + k 1
    }
    ( nurl_println `` )
}

@ main → i {
    ? > ( nurl_argc ) 1 { ( trickle ) ^ 0 } {}
    : ( Vec s ) args ( vec_new [s] )
    ( vec_push [s] args `child` )
    : String self ( string_from ( nurl_argv 0 ) )
    ?? ( process_spawn ( string_data self ) args ) {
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
