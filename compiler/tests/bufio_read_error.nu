// Test: stdlib/std/bufio.nu — a read that fails is not the end of input.
//
// A directory opens as a stream on POSIX, and its first `fread` fails
// (EISDIR): the reader ends there, and `bufreader_error` says the end was
// not the input's, so a caller does not take an empty prefix for the whole
// (nurl-cert's streaming LLVM parse, AGORA-1110). Where the open itself
// fails (Windows), that is the failure. A file read to its end reports none.

$ `stdlib/std/bufio.nu`
$ `stdlib/std/fs.nu`

// Every line of `path`, then whether the read failed: -1 when it would not
// open, else the lines read, with 1000 added when a read failed.
@ drain s path → i {
    ?? ( bufreader_open path ) {
        T br → {
            : String line ( string_new )
            : ~ i n 0
            : ~ b more T
            ~ more {
                ? ( bufreader_read_line_into br line ) { = n + n 1 } { = more F }
            }
            ? ( bufreader_error br ) { ^ + n 1000 } {}
            ^ n
        }
        F _ → { ^ -1 }
    }
}

@ main → i {
    : s path `bufio_read_error_fixture.txt`
    ( write_file path `one\ntwo\nthree` )
    ( nurl_print `file: ` )
    ( nurl_println_int ( drain path ) )
    : i d ( drain `.` )
    ( nurl_print `directory failed: ` )
    ( nurl_print ? | == d -1 >= d 1000 `T` `F` )
    ( nurl_print `\n` )
    ( file_delete path )
    ^ 0
}
