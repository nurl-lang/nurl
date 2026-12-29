// process_child_sigpipe.nu — a child has SIGPIPE at its default, though the
// process that starts it ignores the signal: a writer whose reader has gone
// ends, and prints no error.
//
// requires: sh

$ `stdlib/std/process.nu`

unsafe @ ignore_sigpipe → v { ( signal ( posix_const `SIGPIPE` ) # *u ( posix_const `SIG_IGN` ) ) }

@ say_exit i code → v {
    ( nurl_println ? == code + 128 ( posix_const `SIGPIPE` ) `ended by the signal` `ended in another way` )
}

@ main → i {
    ( ignore_sigpipe )
    ?? ( process_run2 `sh` `-c` `kill -PIPE $$; echo ignored` ) {
        T o → {
            ( nurl_print `run: ` )
            ( nurl_print ( output_stdout o ) )
            ( say_exit ( output_exit_code o ) )
        }
        F e → ( nurl_println ( process_err_name e ) )
    }
    ?? ( process_spawn2 `sh` `-c` `kill -PIPE $$; echo ignored` ) {
        T p → {
            ( nurl_print `spawn: ` )
            ?? ( proc_read_line p 10000 ) { T l → ( nurl_print ( string_data l ) ) F _ → {} }
            ( say_exit ( proc_wait p ) )
        }
        F e → ( nurl_println ( process_err_name e ) )
    }
    : ( Vec String ) argv ( vec_new [String] )
    ( vec_push [String] argv ( string_from `sh` ) )
    ( vec_push [String] argv ( string_from `-c` ) )
    ( vec_push [String] argv ( string_from `kill -PIPE $$; echo ignored` ) )
    : i rc ( process_run_inherit argv 0 )
    ( nurl_print `inherit: ` )
    ( say_exit rc )
    ^ 0
}
