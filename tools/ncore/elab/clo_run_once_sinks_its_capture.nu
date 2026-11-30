// clo_run_once_sinks_its_capture: AGORA-1054. A run-once closure: its
// body hands its one capture to a `sink`, so nurlc marks the capture taken
// in its environment where it gives it away. A2's term: the environment an
// option of the capture, the call `callcE`, the code's `take` out of it.
$ `stdlib/core/string.nu`

@ eat sink String s → i { ^ ( string_len s ) }

@ main → i {
    : String x ( string_from `a captured string long enough for the heap buffer` )
    : ( @ i ) c \ → i { ^ ( eat x ) }
    ( nurl_println_int ( c ) )
    ^ 0
}
