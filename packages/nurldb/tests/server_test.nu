// server_test.nu — lines out of a TCP stream, and a statement through a
// server.
//
//   NURL_STDLIB=<repo> ../../nurl.sh tests/server_test.nu /tmp/st && /tmp/st

$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/io.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/thread.nu`
$ `src/server.nu`

: ~ i g_pass 0
: ~ i g_fail 0

@ check s what b ok → v {
    ? ok { = g_pass + g_pass 1 ( nurl_print `  ok ` ) } { = g_fail + g_fail 1 ( nurl_print `  FAIL ` ) }
    ( nurl_println what )
    ( flush )
}

// The lines a reader gets of `bytes`, sent `piece` bytes at a time.
@ through s bytes i n i piece → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    : TcpListener l ?? ( tcp_listen `127.0.0.1` 0 ) { T x → x F _ → { ^ out } }
    : i port ( tcp_local_port l )
    : String all ( string_from bytes )
    : !Thread ThreadErr w ( thread_spawn \ → v {
        ?? ( tcp_connect `127.0.0.1` port ) {
            T c → {
                : ~ i at 0
                ~ < at n {
                    : i k ? < - n at piece - n at piece
                    ?? ( tcp_write_all c ( slice_to_vec [u] ( slice_window [u] ( string_bytes all ) at k ) ) ) { T _ → {} F _ → {} }
                    = at + at k
                }
                ( tcp_close_conn c )
            }
            F _ → {}
        }
    } )
    ?? ( tcp_accept l ) {
        T c → {
            : ~ LineReader r ( line_reader ( mem_dup c ) )
            ~ T { ?? ( read_line_from r ) { T line → { ( vec_push [String] out line ) } F → { break } } }
            ( tcp_close_conn c )
        }
        F _ → {}
    }
    ?? w { T h → { ( thread_join h ) } F _ → {} }
    ( tcp_close_listener l )
    ^ out
}

@ is ( Vec String ) got i k s want → b { ^ & < k ( vec_len [String] got ) != 0 ( nurl_str_eq ( string_data ( vec_at [String] got k ) ) want ) }

@ main → i {
    : s five `one\r\n\ntwo\r\r\nthree\nlast`
    : i n ( nurl_str_len five )
    : ~ i piece 1
    : ~ b same T
    ~ <= piece n {
        : ( Vec String ) g ( through five n piece )
        ? & & & & & == ( vec_len [String] g ) 5 ( is g 0 `one` ) ( is g 1 `` ) ( is g 2 `two\r` ) ( is g 3 `three` ) ( is g 4 `last` ) {} { = same F }
        = piece + piece 3
    }
    ( check `five lines, in pieces of any length` same )

    // Many lines in few pieces, and a long line in many.
    : String t ( string_new )
    : ~ i k 0
    ~ < k 50000 { ( string_push_int t k ) ( string_push_char t 10 ) = k + k 1 }
    = k 0
    ~ < k 3000000 { ( string_push_char t + 97 % k 26 ) = k + k 1 }
    ( string_push_str t `\nend\n` )
    : ( Vec String ) g ( through ( string_data t ) ( string_len t ) 700000 )
    ( check `50,000 short lines, one of 3 MB, one more` & & & == ( vec_len [String] g ) 50002 ( is g 0 `0` ) ( is g 49999 `49999` ) ( is g 50001 `end` ) )
    ( check `the long one is whole` & > ( vec_len [String] g ) 50000 == ( string_len ( vec_at [String] g 50000 ) ) 3000000 )

    ( nurl_print `server_test: ` ) ( nurl_print_int g_pass ) ( nurl_print ` passed, ` ) ( nurl_print_int g_fail ) ( nurl_println ` failed` )
    ^ ? == g_fail 0 0 1
}
