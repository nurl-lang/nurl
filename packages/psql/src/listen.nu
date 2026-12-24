// packages/psql/src/listen.nu — NOTIFY, heard on a connection of its own.
//
//   : ~ PgListener l \ ( pg_listen cfg [ s | `jobs` ] )
//   ~ T {
//       ?? ( pg_wait l 60000 ) {
//           T ev → ?? ev {
//               PgNotify n → … . n channel, . n payload …
//               PgMissed → …        look at the table: something may have been missed
//               PgQuiet → …         nothing for a minute
//           }
//           F e → …                 the connection is lost; the next call tries again
//       }
//   }
//
// To send one: ( pg_exec db `SELECT pg_notify($1, $2)` [ PgVal | ( pg_s `jobs` ) ( pg_s `42` ) ] )
//
// The server keeps nothing for a listener that is not connected. So the first
// event is PgMissed, and so is the first after the connection was lost and made
// again: whatever a notification tells of has to be looked up then, and the
// one arm for it does for the start as well.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/deque.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/time.nu`
$ `err.nu`
$ `config.nu`
$ `pgwire.nu`
$ `conn.nu`

: | PgEvent {
    PgNotify PgNote
    PgMissed
    PgQuiet
}

: PgListener {
    PgConfig cfg
    String sql  // the LISTENs
    ( Vec PgConn ) line  // one connection, or none while it is lost
    ( Deque PgNote ) queue  // a note with pid -1 stands for the missed ones
    i held  // bytes in the queue
    i heard  // when the server was last heard, monotonic
    i asked  // when it was asked whether it is still there, 0 not
    i idle_ms  // quiet for so long, it is asked
    i most  // bytes the queue may hold
    i lost  // attempts to connect that failed, in a row
    i next  // no new attempt before this
}

// The most a listener keeps that does not come for its notifications.
: i PG_NOTES_BYTES 4194304

// How long the server has to answer that it is there, at most.
: i PG_THERE_MS 10000

// The longest pause between two attempts to connect.
: i PG_RETRY_MS 10000

// Listen on `channels`. A name is taken as it is: NOTIFY Jobs without quotes
// sends to `jobs`.
@ pg_listen PgConfig cfg sink [s channels → !PgListener PgError {
    : String sql ( string_new )
    ~ name channels {
        : ( Slice u ) b ( slice_of_str name )
        : i n ( slice_len [u] b )
        ? | == n 0 > n 63 { ^ @ !PgListener PgError { F ( pg_error_text # PgErrKind PgMisuse `a channel's name has 1 to 63 bytes` ) } } {}
        ( string_push_str sql `LISTEN "` )
        : ~ i k 0
        ~ < k n {
            : i c ( slice_byte b k )
            ? == c 34 { ( string_push_char sql c ) } {}
            ( string_push_char sql c )
            = k + k 1
        }
        ( string_push_str sql `";` )
    }
    ? == ( string_len sql ) 0 { ^ @ !PgListener PgError { F ( pg_error_text # PgErrKind PgMisuse `no channel to listen on` ) } } {}
    : ~ PgListener l @ PgListener { ( pg_config_clone cfg ) sql ( vec_new [PgConn] ) ( deque_new [PgNote] ) 0 0 0 30000 PG_NOTES_BYTES 0 0 }
    ?? ( __pg_reach l ) {
        T _ → { ^ @ !PgListener PgError { T l } }
        F e → { ^ @ !PgListener PgError { F e } }
    }
}

// Connect and listen. Everything before that may have been missed.
@ __pg_reach inout PgListener l → !v PgError {
    : PgConn c \ ( _pg_connect . l cfg )
    ?? ( _pg_script c ( string_data . l sql ) ) { T _ → {} F e → { ^ @ !v PgError { F e } } }
    ( vec_push [PgConn] . l line c )
    = . l heard ( monotonic_ms )
    = . l asked 0
    = . l lost 0
    ( __pg_note_missed l )
    ^ @ !v PgError { T }
}

@ __pg_note_missed inout PgListener l → v {
    ? ?? ( deque_back [PgNote] . l queue ) { T n → < . n pid 0 F → F } { ^ } {}
    ( deque_push_back [PgNote] . l queue @ PgNote { ( string_new ) ( string_new ) -1 } )
}

@ __pg_note_size PgNote n → i { ^ + 64 + ( string_len . n channel ) ( string_len . n payload ) }

// What happens next, waiting up to `ms` for it; below 0, for as long as it
// takes. A lost connection is made again first, and an attempt that fails is
// the answer: the next call tries again, after a pause that grows to ten
// seconds. An attempt has the connect_ms of the configuration, beyond `ms`.
//
// What came is taken in at each call, and up to 4 MB of it kept; more is
// dropped, and PgMissed takes its place. Between two calls it waits in the
// server: a listener that stays away for long holds up the server's queue,
// which all its databases share.
@ pg_wait inout PgListener l i ms → !PgEvent PgError {
    : i end ? < ms 0 -1 + ( monotonic_ms ) ms
    ~ T {
        ? & > ( vec_len [PgConn] . l line ) 0 ! ( __pg_take_in l ) { ( vec_clear [PgConn] . l line ) } {}
        ?? ( deque_pop_front [PgNote] . l queue ) {
            T n → {
                ? < . n pid 0 { ^ @ !PgEvent PgError { T @ PgEvent { PgMissed } } } {}
                = . l held - . l held ( __pg_note_size n )
                ^ @ !PgEvent PgError { T @ PgEvent { PgNotify n } }
            }
            F → {}
        }
        : i now ( monotonic_ms )
        ? == ( vec_len [PgConn] . l line ) 0 {
            ? > . l next now {
                ? & >= end 0 > . l next end {
                    ( sleep_ms ? > end now - end now 0 )
                    ^ @ !PgEvent PgError { F ( pg_error_text # PgErrKind PgConnFail `the connection was lost, and the next attempt to make it again is not due yet` ) }
                } {}
                ( sleep_ms - . l next now )
            } {}
            ?? ( __pg_reach l ) {
                T _ → {}
                F e → {
                    = . l lost + . l lost 1
                    : i pause ? > . l lost 7 PG_RETRY_MS * 50 << 1 . l lost
                    = . l next + ( monotonic_ms ) ? > pause PG_RETRY_MS PG_RETRY_MS pause
                    ^ @ !PgEvent PgError { F e }
                }
            }
        } {
            : b there ( __pg_there l now )
            ? & & there >= end 0 >= now end { ^ @ !PgEvent PgError { T @ PgEvent { PgQuiet } } } {}
            ? ! & there ( __pg_quiet l ? < end 0 -1 - end now ) { ( vec_clear [PgConn] . l line ) } {}
        }
    }
    ^ @ !PgEvent PgError { T @ PgEvent { PgQuiet } }
}

@ __pg_there_ms PgListener l → i { ^ ? < . l idle_ms PG_THERE_MS . l idle_ms PG_THERE_MS }

// When the server has been quiet for long it is asked whether it is there: a
// connection can be gone without a word. F when it is.
@ __pg_there inout PgListener l i now → b {
    ? != . l asked 0 { ^ < now + . l asked ( __pg_there_ms l ) } {}
    ? < now + . l heard . l idle_ms { ^ T } {}
    = . l asked now
    ^ ( __pg_ask l )
}

// Wait for the server to say something: `left` at most, and not past the time
// to see whether it is there.
@ __pg_quiet inout PgListener l i left → b {
    : i due - ? == . l asked 0 + . l heard . l idle_ms + . l asked ( __pg_there_ms l ) ( monotonic_ms )
    : i wait ? & >= left 0 < left due left ? < due 0 0 due
    : PgConn h ( vec_at [PgConn] . l line 0 )
    : ~ PgConnImpl c ( locked_take [PgConnImpl] . h io )
    ? == ( nurl_fiber_current ) 0 { ( tcp_set_nonblock_conn . c conn 0 ) } {}
    : i r ( tcp_wait_io . c conn T F wait )
    ( locked_restore [PgConnImpl] . h io c )
    ^ >= r 0
}

// An empty query, whose answer says that the server is there.
@ __pg_ask inout PgListener l → b {
    : PgConn h ( vec_at [PgConn] . l line 0 )
    : ( Vec u ) out ( vec_new [u] )
    ( pgw_query out `` )
    : ~ PgConnImpl c ( locked_take [PgConnImpl] . h io )
    : b ok ( _pg_push c out )
    ( locked_restore [PgConnImpl] . h io c )
    ^ ok
}

// Take in what has come, without waiting. F when the connection is lost.
@ __pg_take_in inout PgListener l → b {
    : PgConn h ( vec_at [PgConn] . l line 0 )
    : ~ PgConnImpl c ( locked_take [PgConnImpl] . h io )
    : ~ b ok ( __pg_take_notes l c )
    : ~ b more ok
    : ~ i reads 0
    // (Not without end: one who is sent more and more has to get to it.)
    ~ & more < reads 256 {
        = reads + reads 1
        : i n ?? ( tcp_try_read_into . c conn . c rxbuf 65536 ) { T k → k F _ → -1 }
        ? <= n 0 { = more F = ok & == n 0 ( _pg_answer_tls c ) } {
            = . l heard ( monotonic_ms )
            = . l asked 0
            = ok ( __pg_take_notes l c )
            = more ok
        }
    }
    ? ! ok { = . c broken T } {}
    ( locked_restore [PgConnImpl] . h io c )
    ^ ok
}

// The whole messages read so far. F for one that has no place here.
@ __pg_take_notes inout PgListener l inout PgConnImpl c → b {
    ~ T {
        : i n ( pgw_frame . c rxbuf . c rpos )
        ? < n 0 { ^ F } {}
        ? == n 0 {
            ( bytes_drop_front . c rxbuf . c rpos )
            = . c rpos 0
            ^ T
        } {}
        : i at . c rpos
        : i mtype # i ( vec_at [u] . c rxbuf at )
        = . c rpos + at n
        ? == mtype 65 {
            ?? ( pgw_notification . c rxbuf + at 5 + at n ) {
                T note → { ( __pg_keep l note ) }
                F → { ^ F }
            }
        } {
            // 73 and 90 answer __pg_ask; 78 a notice, 83 a setting. An error
            // here is the server's last word.
            ? & & != mtype 73 != mtype 90 & != mtype 78 != mtype 83 { ^ F } {}
        }
    }
    ^ F
}

@ __pg_keep inout PgListener l sink PgNote n → v {
    : i size ( __pg_note_size n )
    ? > + . l held size . l most { ( __pg_note_missed l ) ^ } {}
    = . l held + . l held size
    ( deque_push_back [PgNote] . l queue n )
}
