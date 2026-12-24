// packages/psql/src/pipeline.nu — the requests of many fibers and threads on one
// connection: who reads, whose the next answer is, and what a failure means.

$ `state.nu`
$ `line.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/net.nu`
$ `err.nu`
$ `config.nu`
$ `cancel.nu`
$ `pgwire.nu`
$ `word.nu`
$ `stdlib/std/tls.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/channel.nu`
$ `stdlib/std/async_ffi.nu`
$ `stdlib/std/arc.nu`

// ── the pipeline ──────────────────────────────────────────────────
// A request goes on `pending` as its bytes go on `buf`, under one hold of
// the send side, so the wire's order and pending's agree. Its id says
// which answer is whose; the answer comes on `ch`.
@ _pg_slot inout PgTx t ( Channel PgReply ) ch ( Arc ( Vec PgCol ) ) cols → i {
    : i id . t next_id
    = . t next_id + id 1
    ( vec_push [PgSlot] . t pending @ PgSlot { id ( Channel_share [PgReply] ch ) ( arc_clone [( Vec PgCol )] cols ) } )
    ^ id
}

// …for a request whose answer describes its own rows.
@ _pg_slot_plain inout PgTx t ( Channel PgReply ) ch → i {
    : i id . t next_id
    = . t next_id + id 1
    ( vec_push [PgSlot] . t pending @ PgSlot { id ( Channel_share [PgReply] ch ) ( arc_clone [( Vec PgCol )] . t nocols ) } )
    ^ id
}

// Why no request may be queued now. One beside a COPY could only wait for its
// end, and on the fiber the COPY is on, that is for ever.
@ _pg_shut inout PgTx t → PgError {
    ? . t broken { ^ ( pg_error # PgErrKind PgConnFail ) } {}
    ^ ( pg_error_text # PgErrKind PgMisuse `a COPY is open on this connection: end it before anything else` )
}

// Take the socket if nobody drives it (send side held): T when this
// request is now the driver.
@ _pg_claim inout PgTx t → b {
    ? . t driving { ^ F } {}
    = . t driving T
    ^ T
}

// The answer of a stream that was lost: `sent` F for a request no byte of
// which was written (rc 4).
@ __pg_lost b sent → PgCollect {
    : ~ PgCollect c ( pgw_collect_new )
    = . c rc ? sent 1 4
    = . c done T
    ^ c
}

// The answer to request `id`, queued by the caller (who has let the send
// side go; `drive` T when it took the socket): drive until it is in, or
// wait for it — and drive when the socket is handed over.
@ _pg_wait PgConn h ( Channel PgReply ) ch i id b drive → PgCollect {
    ? drive { ^ ( __pg_drive h id ) } {}
    ~ T {
        ?? ( chan_recv [PgReply] ch ) {
            T r → {
                ? . r lead { ^ ( __pg_drive h id ) } {}
                ^ . r col
            }
            F → { ^ ( __pg_lost T ) }
        }
    }
    ^ ( __pg_lost T )
}

// Queued requests go out. They are copied into the driver's buffer
// under the send side's lock and written outside it: a request is tens of
// bytes, so the copy costs less than the fresh buffer the send side was
// given before, and neither buffer is ever moved. A buffer a very large
// batch grew is let go, so its size is not kept for the connection's
// life. F when the write failed.
@ _pg_send_queued PgConn h inout PgConnImpl c → b {
    : ~ PgTx t ( locked_take [PgTx] . h tx )
    ( bytes_extend_bytes . c txbuf . t buf )
    ( vec_clear [u] . t buf )
    = . t sent_id . t next_id
    ( _pg_turn_in c t )
    ? > ( vec_cap [u] . t buf ) PG_BUF_KEEP { = . t buf ( vec_with_cap [u] 1024 ) } {}
    ( locked_restore [PgTx] . h tx t )
    : ~ b ok T
    ? > ( vec_len [u] . c txbuf ) 0 {
        // However little it is: what went before can have filled the way there,
        // and the server reads on only when its answers are read.
        = ok ( _pg_push_queued c )
    } {}
    ( vec_clear [u] . c txbuf )
    ? > ( vec_cap [u] . c txbuf ) PG_BUF_KEEP { = . c txbuf ( vec_with_cap [u] 1024 ) } {}
    ^ ok
}

// The driver goes. The socket goes to the next waiting request, or nobody
// drives. A lost stream fails every request still on its way but `id`, whose
// caller knows. The answer: whether `id` had been sent.
@ _pg_leave PgConn h i id b lost → b {
    : ~ PgTx t ( locked_take [PgTx] . h tx )
    ? lost {
        = . t broken T
        = . t driving F
        ~ > ( vec_len [PgSlot] . t pending ) 0 {
            ?? ( vec_remove [PgSlot] . t pending 0 ) {
                T sl → {
                    ? != . sl id id {
                        : b _sent ( chan_send [PgReply] . sl ch @ PgReply { F ( __pg_lost < . sl id . t sent_id ) } )
                    } {}
                }
                F → {}
            }
        }
    } {
        ?? ( vec_get [PgSlot] . t pending 0 ) {
            T sl → { : b _sent ( chan_send [PgReply] . sl ch @ PgReply { T ( pgw_collect_for ( pgw_result_with . t nocols ) ) } ) }
            F → { = . t driving F }
        }
    }
    : b sent < id . t sent_id
    ( locked_restore [PgTx] . h tx t )
    ^ sent
}

// Drive the socket until the answer to request `id` is in: write what is
// queued — everything queued while the driver waited leaves in one write
// — read, and hand each answer to the request at the head of `pending`.
// Then the socket goes to the next waiting request (or nobody drives). A
// lost stream fails every request on its way.
//
// Every complete answer already read is handed over before the driver
// leaves, not only those up to its own: one read brings the answers of a
// whole batch, and stopping at its own made each of the others wait for
// the socket to change hands — a wake-up and a write per request rather
// than per batch. An answer is folded in a collector made when its first
// message is in (__pg_next_answer); one a read cut short waits in
// `partial` for whoever drives next.
@ __pg_drive PgConn h i id → PgCollect {
    : ~ PgConnImpl c ( locked_take [PgConnImpl] . h io )
    // A connection a fiber used has a non-blocking socket (std/net.nu's
    // fiber paths set it), and a thread's blocking calls on it would see
    // "no data yet" as a timeout: a pooled connection passes between
    // fibers and threads, so a thread driving it puts it back first
    // (memoised in the runtime: no syscall when it already is).
    ? == ( nurl_fiber_current ) 0 { ( tcp_set_nonblock_conn . c conn 0 ) } {}
    : ~ ? PgCollect mine @ ?PgCollect { F # PgCollect 0 }
    : ~ b have F
    : ~ b lost . c broken
    : ~ b out F
    ~ & ! have ! lost {
        // Every answer already read, to its request.
        : ~ b more T
        ~ & more ! lost {
            ?? ( __pg_next_answer h c ) {
                T got → {
                    // The head's answer is complete: it leaves `pending`
                    // and goes to its request.
                    : ~ PgTx t ( locked_take [PgTx] . h tx )
                    = . t txn . got txn
                    ? ( _pgw_made_table got ) { = . t dirty T } {}
                    : b other == . got rc 5
                    : ?PgSlot head ( vec_remove [PgSlot] . t pending 0 )
                    ( locked_restore [PgTx] . h tx t )
                    ?? head {
                        T sl → {
                            ? == . sl id id { = mine @ ?PgCollect { T got } = have T } {
                                : b _sent ( chan_send [PgReply] . sl ch @ PgReply { F got } )
                            }
                        }
                        F → { = lost T }
                    }
                    ? other { = lost T } {}
                }
                F st → { ? < st 0 { = lost T } { = more F } }
            }
        }
        ? & ! have ! lost {
            // What was queued goes out, then the next answer is read. Behind
            // a request that may be cut short nothing goes out: a cancel
            // could hit it.
            ? ! & out ( _pg_limited c ) {
                ? ! ( _pg_send_queued h c ) { = . c broken T = lost T } {}
                = out T
            } {
                // What ends a script's COPY is a part of the request that is on.
                ? > ( vec_len [u] . c txbuf ) 0 {
                    ? ! ( _pg_push_queued c ) { = . c broken T = lost T } {}
                    ( vec_clear [u] . c txbuf )
                } {}
            }
            ? ! lost { ? ! ( _pg_fill c ) { = lost T } {} } {}
        } {}
    }
    // Leaving with its own answer: what was queued meanwhile goes out
    // first, so the next requests are on the wire while the socket
    // changes hands rather than after.
    ? . c doubt { = lost T } {}
    ? & have ! lost {
        ? ! ( _pg_send_queued h c ) { = . c broken T = lost T } {}
    } {}
    ? lost { = . c broken T } {}
    : i cut . c cut
    ( locked_restore [PgConnImpl] . h io c )
    : b sent ( _pg_leave h id lost )
    // Its own answer — or, when the stream was lost before it came, the
    // lost stream's.
    ?? mine { T x → { ^ x } F → {} }
    : ~ PgCollect gone ( __pg_lost sent )
    = . gone cut cut
    ^ gone
}

// The collector for request `sl`'s answer: in its statement's columns when
// it was a cached one's Execute (one share more of them), else in what
// its own RowDescription will say.
@ __pg_collect_for PgSlot sl → PgCollect {
    ^ ( pgw_collect_for ( pgw_result_with . sl cols ) )
}

// The collector for the answer of the head of `pending` — F when nobody is
// waiting for one, and an answer then means the stream is not what this
// side thinks it is.
@ __pg_head_collect inout PgTx t → ?PgCollect {
    ?? ( vec_get [PgSlot] . t pending 0 ) {
        T sl → { ^ @ ?PgCollect { T ( __pg_collect_for sl ) } }
        F → { ^ @ ?PgCollect { F # PgCollect 0 } }
    }
}

// The next answer, folded from the messages already read: the one begun
// before (held in `partial`), or a new one when a message of it is in. T
// with it when it is complete; F 0 when more must be read (what was
// folded so far waits in `partial`); F -1 when the stream is lost.
@ __pg_next_answer PgConn h inout PgConnImpl c → !PgCollect i {
    : i n0 ( pgw_frame . c rxbuf . c rpos )
    ? < n0 0 { ^ @ !PgCollect i { F -1 } } {}
    ? == n0 0 { ^ @ !PgCollect i { F 0 } } {}
    : ~ PgCollect col ?? ( vec_pop [PgCollect] . c partial ) {
        T x → x
        F → {
            : ~ PgTx t ( locked_take [PgTx] . h tx )
            : ?PgCollect fresh ( __pg_head_collect t )
            ( locked_restore [PgTx] . h tx t )
            ?? fresh { T x → x F → { ^ @ !PgCollect i { F -1 } } }
        }
    }
    ~ T {
        : i n ( pgw_frame . c rxbuf . c rpos )
        ? < n 0 { ^ @ !PgCollect i { F -1 } } {}
        ? == n 0 {
            ( vec_push [PgCollect] . c partial col )
            ^ @ !PgCollect i { F 0 }
        } {}
        : i at . c rpos
        : i mtype ( _bget . c rxbuf at )
        ( pgw_collect_feed col mtype . c rxbuf + at 5 + at n )
        = . c rpos + at n
        // A row that does not fit its description: what follows cannot be
        // trusted to be anybody's answer.
        ? == . col rc 1 { ^ @ !PgCollect i { F -1 } } {}
        // A COPY in a script: the server waits for data that nobody brings.
        ? == mtype 71 { ( pgw_copy_fail . c txbuf `a script has no data for COPY FROM STDIN: use pg_copy_in` ) } {}
        ? . col done { = . col cut . c cut ^ @ !PgCollect i { T col } } {}
    }
    ^ @ !PgCollect i { F -1 }
}

: s PG_OTHER_TEXT `client_encoding is no longer UTF8, and text would be read wrong: the connection was closed`

// A failed answer as its error: the server's (rc 3), or the lost stream.
// `kept`: what of the request may have been committed when it failed: 0
// nothing, 1 not known of this kind of statement, 2 a part of it.
// The answer is lent: a caller whose answer succeeded moves its rows out
// itself (`. col res`), so a result is never copied on its way to the
// caller.
@ _pg_fail PgCollect col i kept → PgError {
    ? == . col rc 3 {
        ?? . col err {
            T n → {
                // 57014: query_canceled, and this side had asked for it.
                : PgError e ? & != . col cut 0 != 0 ( nurl_str_eq ( string_data . n code ) `57014` )
                @ PgError { ( _pg_cut_kind . col cut ) ( arc_new [PgNotice] ( pgw_notice_clone n ) ) # PgRetry PgRetrySafe }
                ( pg_error_server n )
                ^ ? == kept 0 e ? == kept 1 ( pg_error_unsure e ) ( pg_error_partial e )
            }
            F → {}
        }
    } {}
    ? == . col rc 5 { ^ ( pg_error_text # PgErrKind PgMisuse PG_OTHER_TEXT ) } {}
    // Given up: the server was asked to end it, and did not say that it has.
    ? & != . col cut 0 != . col rc 4 { ^ ( pg_error_partial ( pg_error ( _pg_cut_kind . col cut ) ) ) } {}
    ^ ( pg_error ? == . col rc 4 # PgErrKind PgConnFail # PgErrKind PgConnLost )
}

// A failed statement leaves nothing behind when it ran in a transaction block
// (which has failed with it), and when it is of a kind that cannot commit on
// its way; a COMMIT that fails has rolled back. CALL and DO can commit a part.
@ _pg_kept PgCollect col s sql → i {
    ? == . col txn 69 { ^ 0 } {}
    : String word ( _pg_word sql )
    : s v ( string_data word )
    ? | | | | ( _pg_same v `select` ) ( _pg_same v `insert` ) ( _pg_same v `update` ) ( _pg_same v `delete` ) ( _pg_same v `with` ) { ^ 0 } {}
    ? | | | ( _pg_same v `merge` ) ( _pg_same v `values` ) ( _pg_same v `commit` ) ( _pg_same v `end` ) { ^ 0 } {}
    ^ ? | ( _pg_same v `call` ) ( _pg_same v `do` ) 2 1
}

// The same of a script. Its statements run in one transaction, where none can
// commit on its way, unless it is a single one; or until it says COMMIT.
@ _pg_script_kept PgCollect col s sql → i {
    ^ ? == . col ended 2 2 ? == . col ended 1 0 ( _pg_kept col sql )
}
