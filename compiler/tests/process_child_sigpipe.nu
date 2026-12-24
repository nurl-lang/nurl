// process_child_sigpipe.nu — a child has SIGPIPE at its default, though the
// process that starts it ignores the signal: a writer whose reader has gone
// ends, and prints no error.
//
// requires: sh

$ `stdlib/std/process.nu`

unsafe @ ignore_sigpipe → v { ( signal ( posix_const `SIGPIPE` ) # *u ( posix_const `SIG_IGN` ) ) }

@ main → i {
    ( ignore_sigpipe )
    ?? ( process_run2 `sh` `-c` `kill -PIPE $$; echo ignored` ) {
        T o → {
            ( nurl_print `run: ` )
            ( nurl_println ? == ( output_stdout_len o ) 0 `ended by the signal` ( output_stdout o ) )
        }
        F e → ( nurl_println ( process_err_name e ) )
    }
    ?? ( process_spawn2 `sh` `-c` `kill -PIPE $$; echo ignored` ) {
        T p → {
            ( nurl_print `spawn: ` )
            ?? ( proc_read_line p 10000 ) { T l → ( nurl_println ( string_data l ) ) F _ → ( nurl_println ? ( proc_eof p ) `ended by the signal` `no answer` ) }
        }
        F e → ( nurl_println ( process_err_name e ) )
    }
    ^ 0
}
