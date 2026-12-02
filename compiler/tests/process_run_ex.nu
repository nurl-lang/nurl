// process_run_ex.nu — process_run_ex / process_run_shell_ex: a working
// directory, stdin, and a timeout that kills the child together with
// everything it started.
//
// The timed-out run backgrounds a `sleep` that would hold the capture
// pipes open: the run must still return at its timeout (plus a short
// grace), not when that sleep ends.
//
// requires: cat sh sleep

$ `stdlib/std/process.nu`
$ `stdlib/std/time.nu`

@ show s tag ! Output ProcessErr r → v {
    ( nurl_print tag )
    ?? r {
        T o → {
            ( nurl_print ` exit=` )
            ( nurl_print ( nurl_str_int ( output_exit_code o ) ) )
            ( nurl_print ` timed_out=` )
            ( nurl_print ? ( output_timed_out o ) `T` `F` )
            ( nurl_print ` out=<` )
            ( nurl_print ( output_stdout o ) )
            ( nurl_print `>\n` )
        }
        F e → {
            ( nurl_print ` err=` )
            ( nurl_print ( process_err_name e ) )
            ( nurl_print `\n` )
        }
    }
}

@ main → i {
    : ( Vec s ) a ( vec_new [s] )
    ( vec_push [s] a `-c` )
    ( vec_push [s] a `echo start; sleep 5 & sleep 7; echo never` )
    : i t0 ( monotonic_ns )
    ( show `timeout` ( process_run_ex `sh` a `` `` 300 ) )
    : i ms / - ( monotonic_ns ) t0 1000000
    ( nurl_print `returned before the background sleep=` )
    ( nurl_print ? < ms 3000 `T` `F` )
    ( nurl_print `\n` )

    ( show `in time` ( process_run_shell_ex `echo quick` `` `` 10000 ) )
    ( show `stdin` ( process_run_shell_ex `cat` `fed to the child` `` 0 ) )
    ( show `cwd` ( process_run_shell_ex `pwd` `` `/` 0 ) )
    ( show `missing cwd` ( process_run_shell_ex `pwd` `` `/no/such/dir/for/process_run_ex` 0 ) )
    ( show `missing cmd` ( process_run_ex `no-such-command-process-run-ex` a `` `` 1000 ) )
    ^ 0
}
