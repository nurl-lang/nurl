// process_run_ex.nu — process_run_ex / process_run_shell_ex: a working
// directory, stdin, and a timeout that kills the child together with
// its process group.
//
// The timed-out run backgrounds a job that would hold the capture pipes
// open and write a file two seconds later: the run must return at its
// timeout (plus a short grace), and the job must be gone with it. The
// deadline must also hold for a child that closed both outputs, and for
// one that never reads the megabyte of input it is given; and a child
// that writes megabytes before it reads its input must get all of both.
//
// Every check runs a program, not a shell builtin, so the output is the
// same on Windows (cmd.exe) as on POSIX (/bin/sh).
//
// requires: cat head ls sh sleep wc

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

// Milliseconds since `t0`, and whether that is under three seconds (a
// run killed at its timeout, not one that waited out a sleep 7).
@ quick s what i t0 → v {
    : i ms / - ( monotonic_ns ) t0 1000000
    ( nurl_print what )
    ( nurl_print ` returned in time=` )
    ( nurl_print ? < ms 3000 `T` `F` )
    ( nurl_print `\n` )
}

@ sh_c s script → ( Vec s ) {
    : ( Vec s ) a ( vec_new [s] )
    ( vec_push [s] a `-c` )
    ( vec_push [s] a script )
    ^ a
}

@ main → i {
    // a directory of the test's own
    : String dir ( env_temp_dir )
    ( string_push_str dir `/nurl_process_run_ex_` )
    ( string_push_int dir ( getpid ) )
    : !v IoErr _m ( dir_create ( string_data dir ) )

    // The shell is started once with no deadline before any run that has
    // one. A deadline counts from the spawn, so a run's budget covers the
    // shell's own start-up too, and a first start is the slow one: on the
    // Windows runner the first `sh` of a run (the MSYS runtime loading
    // cold) took longer than 300 ms now and then, and was killed before
    // it had written anything at all — the `timeout` case below then read
    // empty output it was never given (AGORA-1163).
    : !Output ProcessErr _warm ( process_run_ex `sh` ( sh_c `:` ) `` `` 0 )

    // killed at its timeout with what it started: what it wrote before
    // the kill comes back, and the background job, which would write
    // `alive` two seconds after the start, never does. The budget is a
    // second, not 300 ms: `start` must be written before the kill for the
    // check to mean anything, and a loaded runner may take a while to
    // get the shell that far even warm.
    : ~ i t0 ( monotonic_ns )
    ( show `timeout` ( process_run_ex `sh` ( sh_c `echo start; (sleep 2; echo x > alive) & sleep 7; echo never` ) `` ( string_data dir ) 1000 ) )
    ( quick `timeout` t0 )
    ( sleep_ms 2000 )
    : String alive ( string_from ( string_data dir ) )
    ( string_push_str alive `/alive` )
    ( nurl_print `the background job survived=` )
    ( nurl_print ? ( file_exists ( string_data alive ) ) `T` `F` )
    ( nurl_print `\n` )

    // the deadline holds after the child closed both outputs
    = t0 ( monotonic_ns )
    ( show `closed outputs` ( process_run_ex `sh` ( sh_c `exec >/dev/null 2>&1; sleep 7` ) `` `` 300 ) )
    ( quick `closed outputs` t0 )

    // a root that exits 0 while what it started holds the output open:
    // the run is cut off, and ends as a killed one (137), not a success
    = t0 ( monotonic_ns )
    // — and the background job is killed with the rest: it would write
    // `alive2` a second later
    ( show `root exited` ( process_run_ex `sh` ( sh_c `(sleep 1; echo x > alive2) & exit 0` ) `` ( string_data dir ) 300 ) )
    ( quick `root exited` t0 )
    ( sleep_ms 1500 )
    : String alive2 ( string_from ( string_data dir ) )
    ( string_push_str alive2 `/alive2` )
    ( nurl_print `the background job of the exited root survived=` )
    ( nurl_print ? ( file_exists ( string_data alive2 ) ) `T` `F` )
    ( nurl_print `\n` )

    // …and while its input is still being written: 1 MiB to a child that
    // never reads it, far more than a pipe holds
    : String big ( string_with_cap 1048576 )
    ~ < ( string_len big ) 1048576 { ( string_push_str big `0123456789abcdef` ) }
    = t0 ( monotonic_ns )
    ( show `unread input` ( process_run_ex `sh` ( sh_c `sleep 7` ) ( string_data big ) `` 300 ) )
    ( quick `unread input` t0 )
    // all of it reaches a child that does read it
    : !Output ProcessErr wc ( process_run_ex `sh` ( sh_c `cat | wc -c` ) ( string_data big ) `` 10000 )
    ?? wc {
        T o → { ( nurl_print `fed in full=` ) ( nurl_print ? != 0 ( nurl_str_starts ( string_data ( string_trim ( string_from ( output_stdout o ) ) ) ) `1048576` ) `T` `F` ) ( nurl_print `\n` ) }
        F e → { ( nurl_print ( process_err_name e ) ) ( nurl_print `\n` ) }
    }

    // a child that writes more than a pipe holds before it reads its
    // input: the parent must drain while it feeds, or both wait for ever
    : String four ( string_with_cap 4194304 )
    ~ < ( string_len four ) 4194304 { ( string_push_str four ( string_data big ) ) }
    ?? ( process_run_ex `sh` ( sh_c `head -c 3000000 /dev/zero; cat >/dev/null` ) ( string_data four ) `` 20000 ) {
        T o → {
            ( nurl_print `output before input: out=` )
            ( nurl_print ( nurl_str_int ( output_stdout_len o ) ) )
            ( nurl_print ` timed_out=` )
            ( nurl_print ? ( output_timed_out o ) `T` `F` )
            ( nurl_print `\n` )
        }
        F e → { ( nurl_print ( process_err_name e ) ) ( nurl_print `\n` ) }
    }

    ( show `in time` ( process_run_shell_ex `cat` `quick` `` 10000 ) )
    ( show `stdin` ( process_run_ex `cat` ( vec_new [s] ) `fed to the child` `` 0 ) )
    // the child runs in the test's directory: ls sees its file
    : String marker ( string_from ( string_data dir ) )
    ( string_push_str marker `/marker.txt` )
    : !v IoErr _w ( write_file ( string_data marker ) `x` )
    ( show `cwd` ( process_run_ex `ls` ( vec_new [s] ) `` ( string_data dir ) 0 ) )
    : !v IoErr _r ( dir_remove_all ( string_data dir ) )
    ( show `missing cwd` ( process_run_shell_ex `pwd` `` `/no/such/dir/for/process_run_ex` 0 ) )
    ( show `missing cmd` ( process_run_ex `no-such-command-process-run-ex` ( vec_new [s] ) `` `` 1000 ) )
    ^ 0
}
