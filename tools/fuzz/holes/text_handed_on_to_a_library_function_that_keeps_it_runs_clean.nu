// text_handed_on_to_a_library_function_that_keeps_it_runs_clean: a function hands its raw text on to a library function that stores it (process_run_shell_ex puts it into its argv), the caller reads the text after it
// A keeper has a copy of a raw text, a binding's or a parameter's: neither gives anything away.
// main fde34cd1: refused, "'c' was passed to 'run', which may give it a new value".
// map: §1 | A2 | runs-clean | - | AGORA-1791: a parameter's raw text handed to a keeper stays the caller's
$ `stdlib/core/string.nu`
$ `stdlib/std/process.nu`

@ run s c → !Output ProcessErr { ^ ( process_run_shell_ex c `` `` 0 ) }

@ main → i {
    : String cmd ( string_from `exit 0` )
    : s c ( string_data cmd )
    ?? ( run c ) { T _ → {} F _ → {} }
    ?? ( process_run_shell c ) { T _ → {} F _ → {} }
    ( nurl_println c )
    ^ 0
}
