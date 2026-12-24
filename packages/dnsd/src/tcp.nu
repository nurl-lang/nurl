// packages/dnsd/src/tcp.nu — requests over TCP (RFC 7766).
//
// The connections are rows of one table, a fixed number of them, each with
// its own part of one buffer for what came in and of one for what is still
// to go out. A connection has a time by which its next request must be here
// whole, or its response be taken: a client that sends or reads a byte at a
// time gets no more of it. When the table is full, or one network has its
// share, a new connection takes the place of the one that is due first.

$ `stdlib/core/vec.nu`
$ `stdlib/std/hostio.nu`
$ `stdlib/std/time.nu`
$ `stdlib/net/dnswire.nu`
$ `nums.nu`
$ `zone.nu`
$ `query.nu`
$ `answer.nu`
$ `peer.nu`

: i TCP_IN 4098  // a request's length and at most 4096 bytes of it
: i TCP_OUT 65537  // the same of a response

: i ACCEPTS 64  // new connections taken at once

: i CONN 6  // numbers a connection has
: i T_ID 0  // of the socket (std/hostio.nu); 0: the row is free
: i T_HAVE 1  // bytes that came in and are not answered yet
: i T_LEFT 2  // where in its part of the output what is left to send starts,
: i T_END 3  // and where it ends
: i T_DUE 4  // nanoseconds
: i T_NET 5  // its client's network

// The limits, slots of a Vec.
: i TL_ROWS 0  // connections at once
: i TL_NET 1  // of one network
: i TL_IDLE 2  // nanoseconds
: i TL_NOW 3  // when host_poll last came back: what was there then is not late

@ conn_count ( Vec i ) conns → i { ^ / ( vec_len [i] conns ) CONN }

@ conn_get ( Vec i ) conns i r i f → i { ^ ( num conns + * r CONN f ) }

@ _conn_put ( Vec i ) conns i r i f i x → v { ( put conns + * r CONN f x ) }

@ conn_close ( Vec i ) conns i r → v {
    : i _c ( host_close ( conn_get conns r T_ID ) )
    ( _conn_put conns r T_ID 0 )
}

// What the connection waits for: 1 to read, 2 to write.
@ conn_wants ( Vec i ) conns i r → i { ^ ? < ( conn_get conns r T_LEFT ) ( conn_get conns r T_END ) 2 1 }

// ── a new connection ────────────────────────────────────────────

// Is `r` a better row to give up than `best` (-1: none yet)? A free row is
// best, then the connection due first.
@ _sooner ( Vec i ) conns i r i best → b {
    ? < best 0 { ^ T } {}
    ? == ( conn_get conns best T_ID ) 0 { ^ F } {}
    ^ | == ( conn_get conns r T_ID ) 0 < ( conn_get conns r T_DUE ) ( conn_get conns best T_DUE )
}

// The row for a connection from `net`: one of its network's own when that
// has its share, else a free one, else the one due first of all.
@ _row_for ( Vec i ) conns ( Vec i ) lim i net → i {
    : i n ( conn_count conns )
    : ~ i mine 0
    : ~ i own -1
    : ~ i any -1
    : ~ i r 0
    ~ < r n {
        : b here & != ( conn_get conns r T_ID ) 0 == ( conn_get conns r T_NET ) net
        ? here {
            = mine + mine 1
            ? ( _sooner conns r own ) { = own r } {}
        } {}
        ? ( _sooner conns r any ) { = any r } {}
        = r + r 1
    }
    ^ ? >= mine ( num lim TL_NET ) own any
}

// Row `r` has the whole of its time from now on. (Not from when the round
// began: a round with many connections in it is long.)
@ _new_time ( Vec i ) conns ( Vec i ) lim i r → v { ( _conn_put conns r T_DUE + ( monotonic_ns ) ( num lim TL_IDLE ) ) }

@ _conn_start ( Vec i ) conns ( Vec i ) lim i r i id i net → v {
    ( _conn_put conns r T_ID id )
    ( _conn_put conns r T_HAVE 0 )
    ( _conn_put conns r T_LEFT 0 )
    ( _conn_put conns r T_END 0 )
    ( _new_time conns lim r )
    ( _conn_put conns r T_NET net )
}

// The connection that is due first, or -1.
@ _due_first ( Vec i ) conns → i {
    : i n ( conn_count conns )
    : ~ i best -1
    : ~ i r 0
    ~ < r n {
        ? != ( conn_get conns r T_ID ) 0 {
            ? | < best 0 < ( conn_get conns r T_DUE ) ( conn_get conns best T_DUE ) { = best r } {}
        } {}
        = r + r 1
    }
    ^ best
}

// A connection could not be taken: the process may have no descriptor left.
// The one that is due first gives up its own, so that the next can.
@ _make_room ( Vec i ) conns → v {
    : i r ( _due_first conns )
    ? >= r 0 { ( conn_close conns r ) } {}
}

// Take the connections a listener has waiting, a few at a time, so that a
// crowd of them does not keep the others waiting.
@ tcp_accept_all ( Vec i ) conns ( Vec i ) lim i listener ( Vec u ) peer → v {
    : ~ i left ACCEPTS
    ~ > left 0 {
        : i id ( host_accept listener peer )
        ? <= id 0 {
            ? == id HOST_ERR { ( _make_room conns ) } {}
            ^
        } {}
        : i net ( network peer 0 )
        : i r ( _row_for conns lim net )
        ? != ( conn_get conns r T_ID ) 0 { ( conn_close conns r ) } {}
        ( _conn_start conns lim r id net )
        = left - left 1
    }
}

// ── writing ─────────────────────────────────────────────────────

// Send what row `r` has left. F: the connection is of no more use.
@ _send ( Vec i ) conns ( Vec i ) lim i r ( Vec u ) outb → b {
    : i left ( conn_get conns r T_LEFT )
    : i end ( conn_get conns r T_END )
    : i n ( host_write ( conn_get conns r T_ID ) outb + * r TCP_OUT left - end left )
    ? == n HOST_AGAIN { ^ T } {}
    ? < n 0 { ^ F } {}
    ( _conn_put conns r T_LEFT + left n )
    // the response is taken: the time for the next request starts
    ? == + left n end { ( _new_time conns lim r ) } {}
    ^ T
}

// The response in `out` goes to row `r`'s part of the output, its length
// before it, and as much of it as the connection takes at once.
@ _reply ( Vec i ) conns ( Vec i ) lim i r ( Vec u ) out ( Vec u ) outb → b {
    : i at * r TCP_OUT
    : i n ( vec_len [u] out )
    ( dns_set_u16 outb at n )
    : ~ i k 0
    ~ < k n {
        : b _p ( vec_set [u] outb + + at 2 k # u ( dns_byte out k ) )
        = k + k 1
    }
    ( _conn_put conns r T_LEFT 0 )
    ( _conn_put conns r T_END + n 2 )
    ( _new_time conns lim r )
    ^ ( _send conns lim r outb )
}

// ── reading ─────────────────────────────────────────────────────

// Drop the first `n` bytes of row `r`'s input.
@ _shift ( Vec i ) conns i r i n ( Vec u ) inb → v {
    : i at * r TCP_IN
    : i rest - ( conn_get conns r T_HAVE ) n
    : ~ i k 0
    ~ < k rest {
        : b _p ( vec_set [u] inb + at k # u ( dns_byte inb + + at n k ) )
        = k + k 1
    }
    ( _conn_put conns r T_HAVE rest )
}

// The length of the request at the start of row `r`'s input when all of it
// is here; 0 when it is not; -1 when it will never be one.
@ _whole ( Vec i ) conns i r ( Vec u ) inb → i {
    : i have ( conn_get conns r T_HAVE )
    ? < have 2 { ^ 0 } {}
    : i n ( dns_u16 inb * r TCP_IN )
    ? | < n DNS_HEADER > n - TCP_IN 2 { ^ -1 } {}
    ^ ? < have + n 2 0 n
}

// Answer the requests row `r` has whole, in order, until the client does
// not take a response at once. F: close the connection.
@ _answer_all Zone z ( Vec i ) conns ( Vec i ) lim i r ( Vec u ) inb ( Vec u ) outb ( Vec i ) a ( Vec i ) w ( Vec i ) comp ( Vec u ) out → b {
    : ~ b ok T
    : ~ i n ( _whole conns r inb )
    ~ & ok > n 0 {
        ( vec_clear [u] out )
        : i m ( respond z inb + * r TCP_IN 2 n T a w comp out )
        ( _shift conns r + n 2 inb )
        = ok ? > m 0 ( _reply conns lim r out outb ) F
        = n ? == ( conn_wants conns r ) 1 ( _whole conns r inb ) 0
    }
    ^ & ok >= n 0
}

// Take what the connection sent. F: it is closed, broken, or sends nothing
// this server reads.
@ _take ( Vec i ) conns i r ( Vec u ) inb → b {
    : i have ( conn_get conns r T_HAVE )
    : i n ( host_read ( conn_get conns r T_ID ) inb + * r TCP_IN have - TCP_IN have )
    ? == n HOST_AGAIN { ^ T } {}
    ? <= n 0 { ^ F } {}
    ( _conn_put conns r T_HAVE + have n )
    ^ T
}

// Row `r` can go on. F: close it.
@ _go_on Zone z ( Vec i ) conns ( Vec i ) lim i r ( Vec u ) inb ( Vec u ) outb ( Vec i ) a ( Vec i ) w ( Vec i ) comp ( Vec u ) out → b {
    : b writes == ( conn_wants conns r ) 2
    : b ok ? writes ( _send conns lim r outb ) ( _take conns r inb )
    ? | ! ok == ( conn_wants conns r ) 2 { ^ ok } {}
    ^ ( _answer_all z conns lim r inb outb a w comp out )
}

// What host_poll said of row `r`: `what`, 0 for nothing. Go on with it, or
// close it when its time is over or it is of no more use.
@ tcp_step Zone z ( Vec i ) conns ( Vec i ) lim i r i what ( Vec u ) inb ( Vec u ) outb ( Vec i ) a ( Vec i ) w ( Vec i ) comp ( Vec u ) out → v {
    ? == ( conn_get conns r T_ID ) 0 { ^ } {}
    : b late < ( conn_get conns r T_DUE ) ( num lim TL_NOW )
    : b good ? & != what 0 ! late ( _go_on z conns lim r inb outb a w comp out ) ! late
    ? ! good { ( conn_close conns r ) } {}
}
