// (AGORA-1307) A library function whose only foreign calls are of
// foreign functions of numbers alone (libm's `sqrt`, `pow`, `fabs`, the
// C runtime's `nurl_monotonic_ns`): each call is that function's row in
// B.summaryTable (its numbers read, a number out), so the wrapper's body
// is the IR's whole and is translated as the program's own are. The
// program is unconditional, every function proved, the term the kernel's
// own (before: conditional, `float_sqrt`, `float_pow`, `float_abs` and
// `monotonic_ns` each assumed by a stub). (AGORA-1308) `sleep_ms` is one
// such wrapper too: its fiber questions and its blocking sleep,
// `nurl_sleep_blocking_ms`, are foreign functions of numbers alone.
$ `stdlib/std/float.nu`
$ `stdlib/std/time.nu`

@ main → i {
    : f a ( float_sqrt 16.0 )
    : f b ( float_pow a 2.0 )
    : f c ( float_abs - 0.0 b )
    : i t0 ( monotonic_ns )
    ( sleep_ms 1 )
    : i t1 ( monotonic_ns )
    : i up ? >= t1 t0 1 0
    ( nurl_println_int # i c )
    ^ - up 1
}
