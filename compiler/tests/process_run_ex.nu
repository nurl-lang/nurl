// process_run_ex.nu — process_run_ex / process_run_shell_ex: a working
// directory, stdin, and a timeout that kills the child together with
// everything it started.
//
// The timed-out run backgrounds a `sleep` that would hold the capture
// pipes open: the run must still return at its timeout (plus a short
// grace), not when that sleep ends.
//
// Every check runs a program, not a shell builtin, so the output is the
// same on Windows (cmd.exe) as on POSIX (/bin/sh).
//
// requires: cat ls sh sleep

$ `stdlib/std/process.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/ext/env.nu`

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

    ( show `in time` ( process_run_shell_ex `cat` `quick` `` 10000 ) )
    ( show `stdin` ( process_run_ex `cat` ( vec_new [s] ) `fed to the child` `` 0 ) )
    // the child runs in a directory of the test's own: ls sees its file
    : String dir ( env_temp_dir )
    ( string_push_str dir `/nurl_process_run_ex_` )
    ( string_push_int dir ( getpid ) )
    : !v IoErr _m ( dir_create ( string_data dir ) )
    : String marker ( string_from ( string_data dir ) )
    ( string_push_str marker `/marker.txt` )
    : !v IoErr _w ( write_file ( string_data marker ) `x` )
    ( show `cwd` ( process_run_ex `ls` ( vec_new [s] ) `` ( string_data dir ) 0 ) )
    : !v IoErr _r ( dir_remove_all ( string_data dir ) )
    ( show `missing cwd` ( process_run_shell_ex `pwd` `` `/no/such/dir/for/process_run_ex` 0 ) )
    ( show `missing cmd` ( process_run_ex `no-such-command-process-run-ex` a `` `` 1000 ) )
    ^ 0
}
