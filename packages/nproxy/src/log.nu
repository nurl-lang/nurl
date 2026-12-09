// packages/nproxy/src/log.nu — the access log, written without a shared lock.
//
// A request's line is appended to the buffer of the worker thread its
// fiber runs on; each worker has its own, so the lock around it is only
// ever contended by the flusher. A buffer goes to the file when it passes
// `log_flush_at` bytes and once a second (`log_tick`), at an offset
// reserved with one atomic add — so whole buffers from different workers
// never interleave, and no worker waits for another's write.
//
// The line is nginx's `combined` format without the referer and agent
// fields, plus the time spent:
//   203.0.113.7 - - [09/Dec/2026:14:03:12 +0000] "GET /a HTTP/1.1" 200 512 0.004

$ `stdlib/core/vec.nu`
$ `stdlib/core/io.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/pfile.nu`

: AccessLog {
    i mode  // 0 off, 1 stdout, 2 file
    ( Vec ( Locked ( Vec u ) ) ) bufs  // one per worker
    ( Vec PFile ) file  // the file (mode 2), else empty
    Atomic off  // the next write's offset
}

@ log_flush_at → i { ^ 32768 }

@ log_off → AccessLog {
    ^ @ AccessLog { 0 ( vec_new [( Locked ( Vec u ) )] ) ( vec_new [PFile] ) ( atomic_new 0 ) }
}

// `path`: "off", "-" (stdout) or a file appended to. Err: why the file
// cannot be opened.
@ log_open s path i workers → !AccessLog String {
    ? != 0 ( nurl_str_eq path `off` ) { ^ @ !AccessLog String { T ( log_off ) } } {}
    : ( Vec ( Locked ( Vec u ) ) ) bufs ( vec_new [( Locked ( Vec u ) )] )
    : i n ? < workers 1 1 workers
    : ~ i k 0
    ~ < k n {
        ( vec_push [( Locked ( Vec u ) )] bufs ( locked_new [( Vec u )] ( vec_with_cap [u] + ( log_flush_at ) 1024 ) ) )
        = k + k 1
    }
    ? != 0 ( nurl_str_eq path `-` ) {
        ^ @ !AccessLog String { T @ AccessLog { 1 bufs ( vec_new [PFile] ) ( atomic_new 0 ) } }
    } {}
    ?? ( pfile_open path PFILE_CREATE ) {
        T f → {
            : i size ?? ( pfile_size f ) { T z → z F _ → 0 }
            : ( Vec PFile ) fv ( vec_new [PFile] )
            ( vec_push [PFile] fv f )
            ^ @ !AccessLog String { T @ AccessLog { 2 bufs fv ( atomic_new size ) } }
        }
        F _ → {
            : String m ( string_from `cannot open the access log: ` )
            ( string_push_str m path )
            ^ @ !AccessLog String { F m }
        }
    }
}

@ log_on AccessLog l → b { ^ != . l mode 0 }

// Write `buf` out and empty it.
@ __log_write AccessLog l ( Vec u ) buf → v {
    : i n ( vec_len [u] buf )
    ? == n 0 { ^ v } {}
    ? == . l mode 1 {
        ( write_bytes buf )
        ( flush )
    } {
        : i at ( atomic_add . l off n )
        : ( Slice u ) s ( slice_from_vec [u] buf )
        ?? ( pfile_write_at ( vec_at [PFile] . l file 0 ) s at ) { T _ → {} F _ → {} }
    }
    ( vec_clear [u] buf )
}

// Append one finished line (it ends in "\n") from worker `w`.
@ log_line AccessLog l i w ( Vec u ) line → v {
    : i n ( vec_len [( Locked ( Vec u ) )] . l bufs )
    : i k ? | < w 0 >= w n % ? < w 0 0 w n w
    ( locked_update [( Vec u )] ( vec_at [( Locked ( Vec u ) )] . l bufs k ) \ inout ( Vec u ) b → v {
        ( bytes_extend_bytes b line )
        ? >= ( vec_len [u] b ) ( log_flush_at ) { ( __log_write l b ) } {}
    } )
}

// Write out everything buffered (the once-a-second tick, and the end).
@ log_tick AccessLog l → v {
    : i n ( vec_len [( Locked ( Vec u ) )] . l bufs )
    : ~ i k 0
    ~ < k n {
        ( locked_update [( Vec u )] ( vec_at [( Locked ( Vec u ) )] . l bufs k ) \ inout ( Vec u ) b → v {
            ( __log_write l b )
        } )
        = k + k 1
    }
}
