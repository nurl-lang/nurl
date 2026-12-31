// Test: bufreader_read_line_lf takes the '\n' off a line and nothing else (a
// '\r' before it is data), says whether there was one, and puts together a line
// that is longer than the reader's buffer or lies across its end.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/bufio.nu`

// Every line of `text`, read back from a file: how many, how many of them had a
// newline, and whether the lines and their newlines are the text again.
@ through s what ( Vec u ) text → v {
    : String path ( string_from `bufio_read_line_lf.tmp` )
    ?? ( write_file_bytes ( string_data path ) text ) { T _ → {} F _ → { ( nurl_println `cannot write` ) ^ } }
    : ~ i lines 0
    : ~ i ends 0
    : ( Vec u ) back ( vec_new [u] )
    ?? ( bufreader_open ( string_data path ) ) {
        F _ → ( nurl_println `cannot open` )
        T br → {
            : String line ( string_from `what was there before` )
            : ~ b ended F
            ~ ( bufreader_read_line_lf br line ended ) {
                = lines + lines 1
                ( bytes_extend_slice back ( string_bytes line ) )
                ? ended {
                    = ends + ends 1
                    ( vec_push [u] back # u 10 )
                } {}
            }
            // At the end: no line, no newline, and nothing left of the last one.
            ? | ended > ( string_len line ) 0 { ( nurl_println `something is left at the end` ) } {}
        }
    }
    ?? ( file_delete ( string_data path ) ) { T _ → {} F _ → {} }
    ( nurl_print what )
    ( nurl_print `: ` )
    ( nurl_print ( nurl_str_int lines ) )
    ( nurl_print ` lines, ` )
    ( nurl_print ( nurl_str_int ends ) )
    ( nurl_print ` newlines, ` )
    ( nurl_println ? ( bytes_eq back text ) `the same` `DIFFERENT` )
}

@ main → i {
    ( through `nothing` ( vec_new [u] ) )
    ( through `a newline` ( bytes_from_str `\n` ) )
    ( through `CR` ( bytes_from_str `one\r\ntwo\r\r\n\r\n\rthree\r` ) )
    ( through `no newline at the end` ( bytes_from_str `one\n\ntwo` ) )
    ( through `a newline at the end` ( bytes_from_str `one\n\ntwo\n` ) )
    // Lines of every length up to 700: they lie across the end of the buffer in
    // many ways; then one of 200,000 bytes, and a zero byte in a line.
    : ( Vec u ) many ( vec_new [u] )
    : ~ i n 0
    ~ < n 700 {
        : ~ i k 0
        ~ < k n { ( vec_push [u] many # u + 97 % + n k 26 ) = k + k 1 }
        ( vec_push [u] many # u 10 )
        = n + n 1
    }
    = n 0
    ~ < n 200000 { ( vec_push [u] many # u + 65 % n 26 ) = n + n 1 }
    ( vec_push [u] many # u 10 )
    ( vec_push [u] many # u 0 )
    ( vec_push [u] many # u 66 )
    ( through `long ones` many )
    ^ 0
}
