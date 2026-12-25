// file.nu — open files, for the io library: a position of its own over
// positional reads and writes, buffered both ways.
//
// A Lua value names an open file by its place in the state's list. The
// list, not the value, holds the operating system's handle, so the graph
// of Lua values holds no resource (docs/MEMORY.md §7.7).

$ `stdlib/std/process.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/io.nu`
$ `stdlib/core/errors.nu`
$ `stdlib/std/pfile.nu`
$ `stdlib/std/process.nu`
$ `value.nu`

: i FK_CLOSED 0
: i FK_DISK 1
: i FK_STDIN 2
: i FK_STDOUT 3
: i FK_STDERR 4
: i FK_PIPE_READ 5  // a command's output
: i FK_PIPE_WRITE 6  // a command's input, handed over at the close

: OpenFile {
    i kind
    ? PFile f
    b reads
    b writes
    b append
    // The position, for the program.
    i pos
    // What has been read: bytes from file offset rfrom on.
    ( Vec u ) rbuf
    i rfrom
    // What waits to be written, from offset wfrom on.
    ( Vec u ) wbuf
    i wfrom
    // 0: write through, 1: at each line, 2: when the buffer is full.
    i mode
    // The command of a pipe, and the process while it is read from.
    String cmd
    ? ProcChild child
}

: i BLOCK 16384

@ __file i kind ? PFile f b reads b writes b append → OpenFile {
    ^ @ OpenFile { kind f reads writes append 0 ( vec_new [u] ) 0 ( vec_new [u] ) 0 2 ( string_new ) @ ?ProcChild { F } }
}

@ of_std i kind → OpenFile {
    ^ ( __file kind @ ?PFile { F } == kind FK_STDIN != kind FK_STDIN F )
}

// Open as C's fopen does: r, w, a, with + for both ways.
@ of_open s path i how b plus → !OpenFile IoErr {
    : i mode ? == how 114 ? plus PFILE_RW PFILE_READ ? == how 119 PFILE_TRUNC PFILE_CREATE
    ?? ( pfile_open path mode ) {
        F e → { ^ @ !OpenFile IoErr { F e } }
        T f → { ^ @ !OpenFile IoErr { T ( __file FK_DISK @ ?PFile { T f } | plus == how 114 | plus != how 114 == how 97 ) } }
    }
}

@ of_command_output sink ProcChild child → OpenFile {
    : ~ OpenFile o ( __file FK_PIPE_READ @ ?PFile { F } T F F )
    = . o child @ ?ProcChild { T child }
    ^ o
}

@ of_command_input sink String cmd → OpenFile {
    : ~ OpenFile o ( __file FK_PIPE_WRITE @ ?PFile { F } F T F )
    = . o cmd cmd
    ^ o
}

@ __ok → !v IoErr { ^ @ !v IoErr { T 0 } }

@ of_flush inout OpenFile o → !v IoErr {
    ? == . o kind FK_STDOUT { ( flush ) ^ ( __ok ) } {}
    ? == . o kind FK_STDERR { ( eflush ) ^ ( __ok ) } {}
    ? | != . o kind FK_DISK == 0 ( vec_len [u] . o wbuf ) { ^ ( __ok ) } {}
    ?? . o f {
        F → { ^ ( __ok ) }
        T f → {
            : i at ? . o append \ ( pfile_size f ) . o wfrom
            : i n ( vec_len [u] . o wbuf )
            : !v IoErr r ( pfile_write_at f ( slice_from_vec [u] . o wbuf ) at )
            ( vec_clear [u] . o wbuf )
            ? . o append { = . o pos + at n } {}
            ^ r
        }
    }
}

@ of_write inout OpenFile o ( Slice u ) t → !v IoErr {
    ? == . o kind FK_STDOUT { ( write_slice t ) ? < . o mode 2 { ( flush ) } {} ^ ( __ok ) } {}
    ? == . o kind FK_STDERR { : String x ( string_from_slice t 0 ( slice_len [u] t ) ) ( nurl_eprint ( string_data x ) ) ^ ( __ok ) } {}
    ? ! . o writes { ^ @ !v IoErr { F @ IoErr { WriteFailed } } } {}
    : i n ( slice_len [u] t )
    ( vec_clear [u] . o rbuf )
    ? != . o pos + . o wfrom ( vec_len [u] . o wbuf ) {
        ? ! . o append {
            \ ( of_flush o )
            = . o wfrom . o pos
        } {}
    } {}
    : ~ i k 0
    ( vec_reserve [u] . o wbuf n )
    ~ < k n { ( vec_push [u] . o wbuf ( slice_at [u] t k ) ) = k + k 1 }
    = . o pos + . o pos n
    : b line & == . o mode 1 >= ( slice_find_bytes t 0 ( slice_of_str `\n` ) ) 0
    ? & == . o kind FK_DISK | | == . o mode 0 line > ( vec_len [u] . o wbuf ) BLOCK {
        \ ( of_flush o )
        = . o wfrom . o pos
    } {}
    ^ ( __ok )
}

// The byte at the position, -1 at the end. It stays unread.
@ of_peek inout OpenFile o → !i IoErr {
    : i at - . o pos . o rfrom
    ? & >= at 0 < at ( vec_len [u] . o rbuf ) { ^ @ !i IoErr { T # i ( vec_at [u] . o rbuf at ) } } {}
    ? == . o kind FK_PIPE_READ {
        ?? . o child {
            F → {}
            T p → {
                ?? ( proc_read_chunk p BLOCK ) {
                    F _e → { ^ @ !i IoErr { F @ IoErr { ReadFailed } } }
                    T got → {
                        = . o rfrom . o pos
                        : ~ i c -1
                        ? > ( vec_len [u] got ) 0 { = c # i ( vec_at [u] got 0 ) } {}
                        = . o rbuf got
                        ^ @ !i IoErr { T c }
                    }
                }
            }
        }
        ^ @ !i IoErr { T -1 }
    } {}
    ? == . o kind FK_STDIN {
        : ( Vec u ) one ( read_n_bytes 1 )
        ? == 0 ( vec_len [u] one ) { ^ @ !i IoErr { T -1 } } {}
        = . o rfrom . o pos
        : i c # i ( vec_at [u] one 0 )
        = . o rbuf one
        ^ @ !i IoErr { T c }
    } {}
    ? ! . o reads { ^ @ !i IoErr { F @ IoErr { ReadFailed } } } {}
    \ ( of_flush o )
    ?? . o f {
        F → { ^ @ !i IoErr { T -1 } }
        T f → {
            : ( Vec u ) block \ ( pfile_read_vec_at f . o pos BLOCK )
            = . o rfrom . o pos
            : ~ i c -1
            ? > ( vec_len [u] block ) 0 { = c # i ( vec_at [u] block 0 ) } {}
            = . o rbuf block
            ^ @ !i IoErr { T c }
        }
    }
}

@ of_skip inout OpenFile o → v { = . o pos + . o pos 1 }

// The bytes ready in the buffer from the position on.
@ __ready OpenFile o → i { ^ - ( vec_len [u] . o rbuf ) - . o pos . o rfrom }

// Up to n bytes into `out`: their number.
@ of_read inout OpenFile o i n String out → !i IoErr {
    : ~ i got 0
    ~ < got n {
        ? < \ ( of_peek o ) 0 { break } {}
        : ~ i take ( __ready o )
        ? > take - n got { = take - n got } {}
        ( string_push_window out ( slice_from_vec [u] . o rbuf ) - . o pos . o rfrom take )
        = . o pos + . o pos take
        = got + got take
    }
    ^ @ !i IoErr { T got }
}

// A line into `out`, with its newline when `keep`: F at the end of the
// file.
@ of_read_line inout OpenFile o b keep String out → !b IoErr {
    : ~ b any F
    ~ T {
        ? < \ ( of_peek o ) 0 { ^ @ !b IoErr { T any } } {}
        = any T
        : ( Slice u ) t ( slice_from_vec [u] . o rbuf )
        : i from - . o pos . o rfrom
        : i n ( slice_len [u] t )
        : ~ i k from
        ~ & < k n != ( slice_byte t k ) 10 { = k + k 1 }
        ( string_push_window out t from - k from )
        = . o pos + . o pos - k from
        ? < k n {
            ? keep { ( string_push_char out 10 ) } {}
            = . o pos + . o pos 1
            ^ @ !b IoErr { T T }
        } {}
    }
    ^ @ !b IoErr { T any }
}

@ of_seek inout OpenFile o i whence i off → !i IoErr {
    ? != . o kind FK_DISK { ^ @ !i IoErr { F @ IoErr { Other } } } {}
    \ ( of_flush o )
    : ~ i to off
    ? == whence 1 { = to + . o pos off } {}
    ? == whence 2 {
        ?? . o f { T f → { = to + \ ( pfile_size f ) off } F → {} }
    } {}
    ? < to 0 { ^ @ !i IoErr { F @ IoErr { Other } } } {}
    = . o pos to
    = . o wfrom to
    ^ @ !i IoErr { T to }
}
