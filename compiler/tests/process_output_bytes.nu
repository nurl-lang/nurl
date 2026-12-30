// process_output_bytes.nu — a child's output as the bytes it wrote: a NUL in
// it is a byte like any other, where output_stdout reads as text up to it.
// requires: sh
$ `stdlib/core/io.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/process.nu`

@ show s what ( Slice u ) v → v {
    ( nurl_print what )
    ( nurl_print ` ` )
    ( nurl_print ( nurl_str_int ( slice_len [u] v ) ) )
    ( nurl_print `:` )
    : ~ i k 0
    ~ < k ( slice_len [u] v ) { ( nurl_print ` ` ) ( nurl_print ( nurl_str_int ( slice_byte v k ) ) ) = k + k 1 }
    ( nurl_print `\n` )
}

@ main → i {
    ?? ( process_run2 `sh` `-c` `printf 'a\0b\n'; printf 'e\0' >&2` ) {
        T o → {
            ( show `stdout` ( output_stdout_bytes o ) )
            ( show `stderr` ( output_stderr_bytes o ) )
            ( nurl_println ( nurl_str_int ( nurl_str_len ( output_stdout o ) ) ) )
        }
        F _ → { ( nurl_println `could not run` ) }
    }
    ?? ( process_run2 `sh` `-c` `exit 0` ) {
        T o → { ( show `none` ( output_stdout_bytes o ) ) }
        F _ → { ( nurl_println `could not run` ) }
    }
    ^ 0
}
