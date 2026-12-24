// packages/psql/src/copyio.nu — how a COPY travels.
//
// A COPY is the one exchange that is not a request and its answer, so it has
// the connection to itself: it becomes the driver (conn.nu) and stays it until
// the server has said ReadyForQuery. Its answer so far lies in the
// connection's `partial`, so whoever ends the transaction can end the copy.
//
// The statement goes out with a Flush and no Sync. The server skips a Sync it
// meets in the middle of the data, but one that failed before it read any
// answers it, and there would be an answer more than requests. So the Sync
// follows when the outcome is known, and there is always one.

$ `stdlib/core/vec.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/channel.nu`
$ `stdlib/std/async_ffi.nu`
$ `stdlib/std/net.nu`
$ `err.nu`
$ `pgwire.nu`
$ `conn.nu`

// Send `data`. The server may have to be read from before it reads on — a
// trigger that raises a notice for every row fills its own way out — so what
// it says is taken in meanwhile.
@ __copy_push inout PgConnImpl c ( Vec u ) data → b {
    ? ! . c tls { ^ ( __copy_wire c data ) } {}
    : ( Vec u ) wire ( vec_with_cap [u] + ( vec_len [u] data ) 1024 )
    : i _control ( tcp_prepare_control_to . c conn wire )
    : ( Vec u ) none ( vec_new [u] )
    ?? ( tcp_prepare_write2_to . c conn wire data none ) { T _ → {} F _ → { ^ F } }
    ^ ( __copy_wire c wire )
}

@ __copy_wire inout PgConnImpl c ( Vec u ) wire → b {
    : i n ( vec_len [u] wire )
    : ~ i at 0
    ~ < at n {
        : i sent ?? ( tcp_try_write_wire . c conn wire at ) { T k → k F _ → -1 }
        ? < sent 0 { ^ F } {}
        = at + at sent
        ? == sent 0 {
            ? <= ( tcp_wait_io . c conn T T -1 ) 0 { ^ F } {}
            ? ! ( __copy_hear c ) { ^ F } {}
        } {}
    }
    ^ ( __copy_hear c )
}

// Take in what has come, without waiting for more.
@ __copy_hear inout PgConnImpl c → b {
    ^ ?? ( tcp_try_read_into . c conn . c rxbuf 65536 ) { T _ → T F _ → F }
}

// Read the messages that have come, up to one that decides something: its
// type, 0 when more must come first, -1 when the stream makes no sense. The
// data of a COPY goes to `out`.
@ __copy_read inout PgConnImpl c inout PgCollect col ( Vec u ) out → i {
    ~ T {
        : i at . c rpos
        : i n ( pgw_frame . c rxbuf at )
        ? <= n 0 { ^ n } {}
        = . c rpos + at n
        : i mtype ( slice_byte ( slice_from_vec [u] . c rxbuf ) at )
        ? == mtype 100 { ( vec_extend_range [u] out . c rxbuf + at 5 - n 5 ) } {
            ? | == mtype 87 == mtype 68 { ^ -1 } {}
            ( pgw_collect_feed col mtype . c rxbuf + at 5 + at n )
            // CopyInResponse, CopyOutResponse, CommandComplete,
            // ErrorResponse, EmptyQueryResponse, ReadyForQuery
            ? | | == mtype 71 == mtype 72 | | == mtype 67 == mtype 69 | == mtype 73 == mtype 90 { ^ mtype } {}
        }
    }
    ^ -1
}

// The next message that decides something, waited for; -1 for a lost stream.
@ __copy_next inout PgConnImpl c inout PgCollect col ( Vec u ) out → i {
    ~ T {
        : i r ( __copy_read c col out )
        ? != r 0 { ^ r } {}
        ? ! ( _pg_fill c ) { ^ -1 } {}
    }
    ^ -1
}

// Read on to the ReadyForQuery, past data nobody wants any more: it is let go
// as it comes, however much there is.
@ __copy_ready inout PgConnImpl c inout PgCollect col → b {
    : ( Vec u ) waste ( vec_new [u] )
    ~ T {
        : i r ( __copy_read c col waste )
        ( vec_clear [u] waste )
        ? == r 90 { ^ T } {}
        ? < r 0 { ^ F } {}
        ? == r 0 { ? ! ( _pg_fill c ) { ^ F } {} } {}
    }
    ^ F
}

// The copy is over, one way or the other: the connection is free again.
@ __copy_over PgConn h sink PgConnImpl c PgCollect col b lost → v {
    : ~ PgConnImpl mine c
    ? lost { = . mine broken T } {}
    ( locked_restore [PgConnImpl] . h io mine )
    ? ! lost {
        : ~ PgTx t ( locked_take [PgTx] . h tx )
        = . t txn . col txn
        = . t copying F
        ( locked_restore [PgTx] . h tx t )
    } {}
    : b _sent ( _pg_leave h -1 lost )
}

@ __copy_error PgCollect col b lost → PgError {
    ? lost { ^ ( pg_error # PgErrKind PgConnLost ) } {}
    ^ ( _pg_fail col 0 )
}

// Begin the COPY of `sql`; `way` is 1 for data from this side, 2 for data
// from the server. T: it has begun, and the connection is the copy's.
@ _pg_copy_begin PgConn h s sql i way → !v PgError {
    : ~ PgTx t ( locked_take [PgTx] . h tx )
    ? | . t broken | . t driving > ( vec_len [PgSlot] . t pending ) 0 {
        : b broken . t broken
        ( locked_restore [PgTx] . h tx t )
        ? broken { ^ @ !v PgError { F ( pg_error # PgErrKind PgConnFail ) } } {}
        ^ @ !v PgError { F ( pg_error_text # PgErrKind PgMisuse `another request is on its way on this connection` ) }
    } {}
    : b _mine ( _pg_claim t )
    = . t copying T
    : ( Vec PgVal ) no_values ( vec_new [PgVal] )
    : ( Vec i ) none ( vec_new [i] )
    ( pgw_parse . t buf `` sql )
    ( pgw_bind_vec . t buf `` `` no_values none none )
    ( pgw_execute . t buf `` 0 )
    ( pgw_flush . t buf )
    ( locked_restore [PgTx] . h tx t )
    : ~ PgConnImpl c ( locked_take [PgConnImpl] . h io )
    ? == ( nurl_fiber_current ) 0 { ( tcp_set_nonblock_conn . c conn 0 ) } {}
    : ~ PgCollect col ( pgw_collect_new )
    : ( Vec u ) data ( vec_new [u] )
    : ~ i r ? ( _pg_send_queued h c ) ( __copy_next c col data ) -1
    // Everything but the start of a copy from this side is followed by the
    // Sync at once.
    ? & >= r 0 != r 71 {
        ( pgw_sync . c txbuf )
        ? ! ( _pg_send_queued h c ) { = r -1 } {}
    } {}
    ? & | == r 71 == r 72 == . col copy way {
        ( vec_push [PgCollect] . c partial col )
        ( locked_restore [PgConnImpl] . h io c )
        ^ @ !v PgError { T 0 }
    } {}
    ? == r 71 {
        ( pgw_copy_fail . c txbuf `this COPY takes data, and was asked for some` )
        ( pgw_sync . c txbuf )
        ? ! ( _pg_send_queued h c ) { = r -1 } {}
    } {}
    ? >= r 0 { ? ! ( __copy_ready c col ) { = r -1 } {} } {}
    : PgError why ? & >= r 0 & == . col copy 0 == . col rc 0
    ( pg_error_text # PgErrKind PgMisuse `this statement carries no data between here and the server` )
    ? & >= r 0 != . col copy 0
    ( pg_error_text # PgErrKind PgMisuse ? == way 1 `this COPY gives data: use pg_copy_out` `this COPY takes data: use pg_copy_rows or pg_copy_in` )
    ( __copy_error col < r 0 )
    ( __copy_over h c col < r 0 )
    ^ @ !v PgError { F why }
}

@ __copy_take inout PgConnImpl c → PgCollect {
    ^ ?? ( vec_pop [PgCollect] . c partial ) { T x → x F → ( pgw_collect_new ) }
}

// Send framed data of a copy from this side. F: the server refused it, or was
// lost; the copy is over then.
@ _pg_copy_send PgConn h ( Vec u ) framed → !v PgError {
    : ~ PgConnImpl c ( locked_take [PgConnImpl] . h io )
    : ~ PgCollect col ( __copy_take c )
    : ( Vec u ) data ( vec_new [u] )
    : ~ i r ? ( __copy_push c framed ) ( __copy_read c col data ) -1
    // What was read is behind; what is left of it goes to the front.
    ( bytes_drop_front . c rxbuf . c rpos )
    = . c rpos 0
    ? == r 0 {
        ( vec_push [PgCollect] . c partial col )
        ( locked_restore [PgConnImpl] . h io c )
        ^ @ !v PgError { T 0 }
    } {}
    ? > r 0 {
        ( pgw_sync . c txbuf )
        ? | ! ( _pg_send_queued h c ) ! ( __copy_ready c col ) { = r -1 } {}
    } {}
    : PgError why ( __copy_error col < r 0 )
    ( __copy_over h c col < r 0 )
    ^ @ !v PgError { F why }
}

// The last of it: `framed`, then CopyDone. How many rows the server took.
@ _pg_copy_finish PgConn h ( Vec u ) framed → !i PgError {
    ( pgw_copy_done framed )
    ( pgw_sync framed )
    : ~ PgConnImpl c ( locked_take [PgConnImpl] . h io )
    : ~ PgCollect col ( __copy_take c )
    : b lost | ! ( __copy_push c framed ) ! ( __copy_ready c col )
    : i n ( pg_result_affected . col res )
    : b good & ! lost == . col rc 0
    : PgError why ( __copy_error col lost )
    ( __copy_over h c col lost )
    ? good { ^ @ !i PgError { T n } } {}
    ^ @ !i PgError { F why }
}

// More data from the server onto `out`: F at the end of it, with nothing
// added; the copy is over then, as it is after an error.
@ _pg_copy_receive PgConn h ( Vec u ) out → !b PgError {
    : ~ PgConnImpl c ( locked_take [PgConnImpl] . h io )
    : ~ PgCollect col ( __copy_take c )
    : ~ i r ? . col done 90 0
    ~ & != r 90 >= r 0 {
        = r ( __copy_read c col out )
        ? == r 0 {
            ? > ( vec_len [u] out ) 0 {
                ( vec_push [PgCollect] . c partial col )
                ( locked_restore [PgConnImpl] . h io c )
                ^ @ !b PgError { T T }
            } {}
            ? ! ( _pg_fill c ) { = r -1 } {}
        } {}
    }
    // The end has been read, and data before it may have been, too: that is
    // handed out first, the end with the next call.
    ? & & == r 90 == . col rc 0 > ( vec_len [u] out ) 0 {
        ( vec_push [PgCollect] . c partial col )
        ( locked_restore [PgConnImpl] . h io c )
        ^ @ !b PgError { T T }
    } {}
    : b good & == r 90 == . col rc 0
    : PgError why ( __copy_error col < r 0 )
    ( __copy_over h c col < r 0 )
    ? good { ^ @ !b PgError { T F } } {}
    ^ @ !b PgError { F why }
}

// End an open copy as it is: one from this side fails, so that the server
// keeps nothing of it; the rest of one from the server is read and dropped.
@ _pg_copy_stop PgConn h → v {
    : ~ PgConnImpl c ( locked_take [PgConnImpl] . h io )
    : ~ PgCollect col ( __copy_take c )
    : ~ b lost F
    ? ! . col done {
        ? == . col copy 1 {
            : ( Vec u ) end ( vec_new [u] )
            ( pgw_copy_fail end `the client gave the copy up` )
            ( pgw_sync end )
            = lost ! ( __copy_push c end )
        } {}
        ? ! lost { = lost ! ( __copy_ready c col ) } {}
    } {}
    ( __copy_over h c col lost )
}

// The same when the scope `id` has one open, going by its `now`.
@ _pg_copy_settle PgConn h Atomic now i id → v {
    ? == ( atomic_load now ) - 0 id {
        ( _pg_copy_stop h )
        ( atomic_store now id )
    } {}
}
