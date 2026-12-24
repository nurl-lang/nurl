// packages/psql/src/err.nu — what a failed request answers with.
//
// A PgError is a value: the kind of failure, and what is known of it. The
// server's own words come with it (SQLSTATE, message, detail, hint, the
// constraint, the position in the SQL), and they are always those of the
// request that failed. Copies share the details.
//
//   ?? ( pg_query_params c sql ps ) {
//       T r → …
//       F e → {
//           ? ( pg_err_is e `23505` ) { … already there … } {}
//           ( nurl_eprint ( string_data ( pg_err_text e ) ) )
//       }
//   }

$ `stdlib/core/string.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/arc.nu`

: | PgErrKind {
    PgConnFail  // no connection: it could not be made, or was lost before this request was sent
    PgConnLost  // the connection was lost while the request was on its way: it may have run
    PgTls  // TLS refused by the server, or its handshake or certificate failed
    PgProtocol  // a malformed or unexpected message from the server
    PgAuth  // authentication failed, or by a method this client has not got
    PgServerError  // the server refused the request: sqlstate and message say why
    PgNeedPassword  // the server asked for a password and there is none
    PgInsecureAuth  // sslmode=prefer fell back to plaintext and the server asked for the password in the clear or as MD5
    PgPoolTimeout  // no connection of the pool came free in time
    PgPoolClosed  // the pool was closed
    PgBadConfig  // a PgConfig or its URL is wrong, or asks for something this client has not got
    PgRolledBack  // the closure answered T, but a statement in it had failed: nothing was committed
    PgCommitUnknown  // the answer to COMMIT never came: it may have been committed
    PgTimeout  // it took longer than pg_set_timeout allows
    PgCancelled  // its PgStop was used
    PgMisuse  // a request this client does not send, because it could not mean what was asked
    PgBadValue  // a cell that is not what was asked for, or a column that is not there
}

// An ErrorResponse or NoticeResponse. A field the server did not send is
// empty, and `position` 0; else it counts characters of the SQL from 1.
: PgNotice {
    String severity  // ERROR, FATAL, …
    String code  // SQLSTATE
    String message
    String detail
    String hint
    String schema
    String table
    String column
    String constraint
    i position
}

: PgError {
    PgErrKind kind
    ( Arc PgNotice ) info
    PgRetry retry  // read it with pg_err_retry
}

// Whether the same work may be done again.
: | PgRetry {
    PgRetrySafe  // it changed no data; from the start of the transaction, if in one. (A sequence stays where it was moved.)
    PgRetryUnknown  // it, or a part of it, may have been done
    PgRetryNo  // it would fail the same way
}

@ pgw_notice_empty → PgNotice {
    ^ @ PgNotice { ( string_new ) ( string_new ) ( string_new ) ( string_new ) ( string_new ) ( string_new ) ( string_new ) ( string_new ) ( string_new ) 0 }
}

@ pgw_notice_clone PgNotice n → PgNotice {
    ^ @ PgNotice {
        ( string_clone . n severity )
        ( string_clone . n code )
        ( string_clone . n message )
        ( string_clone . n detail )
        ( string_clone . n hint )
        ( string_clone . n schema )
        ( string_clone . n table )
        ( string_clone . n column )
        ( string_clone . n constraint )
        . n position
    }
}

@ __pg_kind_text PgErrKind k → s {
    ^ ?? k {
        PgConnFail → `no connection to the server`
        PgConnLost → `the connection was lost before the answer came`
        PgTls → `the TLS handshake failed`
        PgProtocol → `unexpected message from the server`
        PgAuth → `authentication failed`
        PgServerError → `the server reported an error`
        PgNeedPassword → `the server asks for a password`
        PgInsecureAuth → `the server asks for the password over a connection without TLS`
        PgPoolTimeout → `no connection of the pool came free in time`
        PgPoolClosed → `the pool is closed`
        PgBadConfig → `the connection settings are wrong`
        PgRolledBack → `a statement of the transaction had failed, so none of it was committed`
        PgCommitUnknown → `the answer to COMMIT never came: it may have been committed or not`
        PgTimeout → `it took longer than it was allowed to`
        PgCancelled → `it was told to stop`
        PgMisuse → `a request that cannot be sent`
        PgBadValue → `a cell that is not what was asked for`
    }
}

// An error of this side, in words of its own.
@ pg_error_text PgErrKind kind s message → PgError {
    : ~ PgNotice n ( pgw_notice_empty )
    = . n message ( string_from message )
    ^ @ PgError { kind ( arc_new [PgNotice] n ) ?? kind {
            PgConnFail → # PgRetry PgRetrySafe
            PgPoolTimeout → # PgRetry PgRetrySafe
            PgTimeout → # PgRetry PgRetrySafe
            PgCancelled → # PgRetry PgRetrySafe
            PgConnLost → # PgRetry PgRetryUnknown
            PgProtocol → # PgRetry PgRetryUnknown
            PgCommitUnknown → # PgRetry PgRetryUnknown
            _ → # PgRetry PgRetryNo
        } }
}

@ pg_error PgErrKind kind → PgError { ^ ( pg_error_text kind ( __pg_kind_text kind ) ) }

// The server's error, of one statement that did nothing when it failed. The
// cases worth another try: a serialization failure, a deadlock, a lock not to
// be had, too many connections, a server starting up. One that is shutting
// down may have done the work.
@ pg_error_server PgNotice n → PgError {
    : s code ( string_data . n code )
    : PgRetry again ? | | | | ( _pg_same code `40001` ) ( _pg_same code `40P01` ) ( _pg_same code `55P03` ) ( _pg_same code `53300` ) ( _pg_same code `57P03` ) {
        # PgRetry PgRetrySafe
    } {
        ? | | ( _pg_same code `40003` ) ( _pg_same code `57P01` ) ( _pg_same code `57P02` ) { # PgRetry PgRetryUnknown } { # PgRetry PgRetryNo }
    }
    ^ @ PgError { # PgErrKind PgServerError ( arc_new [PgNotice] ( pgw_notice_clone n ) ) again }
}

@ _pg_same s a s b → b { ^ != 0 ( nurl_str_eq a b ) }

// The same error of a request of which a part was committed, or may have been:
// whatever stopped the rest, the whole is not to be done again unseen.
@ pg_error_partial PgError e → PgError { ^ @ PgError { . e kind ( arc_clone [PgNotice] . e info ) # PgRetry PgRetryUnknown } }

// The same error of a statement not known to leave nothing behind: not safe
// to do again, though an error that would come again still would.
@ pg_error_unsure PgError e → PgError {
    ^ @ PgError { . e kind ( arc_clone [PgNotice] . e info ) ?? . e retry { PgRetryNo → # PgRetry PgRetryNo _ → # PgRetry PgRetryUnknown } }
}

// The same error inside a transaction that was not committed, and now cannot
// be: what it did to the data is undone. (A sequence is not, nor what a
// function did outside the database.)
@ pg_error_undone PgError e → PgError {
    ^ @ PgError { . e kind ( arc_clone [PgNotice] . e info ) ?? . e retry { PgRetryNo → # PgRetry PgRetryNo _ → # PgRetry PgRetrySafe } }
}

// The error a COMMIT ended with: one that leaves its outcome open says so by
// its kind.
@ pg_error_commit PgError e → PgError {
    ?? . e retry {
        PgRetryUnknown → {
            ? == ( string_len . ( pg_err_info e ) code ) 0 { ^ ( pg_error # PgErrKind PgCommitUnknown ) } {}
            ^ @ PgError { # PgErrKind PgCommitUnknown ( arc_clone [PgNotice] . e info ) # PgRetry PgRetryUnknown }
        }
        _ → { ^ @ PgError { . e kind ( arc_clone [PgNotice] . e info ) . e retry } }
    }
}

// What is known of the error, lent: `. ( pg_err_info e ) constraint`.
@ pg_err_info PgError e → PgNotice { ^ ( arc_get [PgNotice] . e info ) }

// T when the server gave this SQLSTATE (`23505`: a unique violation).
@ pg_err_is PgError e s sqlstate → b {
    ^ != 0 ( nurl_str_eq ( string_data . ( pg_err_info e ) code ) sqlstate )
}

// One line for a person: `[SQLSTATE] message`, or the message alone. A line
// break or another control character in what the server sent is a space here,
// so it cannot rewrite the terminal or forge a line of a log; pg_err_info has
// the message as it came.
@ pg_err_text PgError e → String {
    : PgNotice n ( pg_err_info e )
    : String out ( string_with_cap + 16 ( string_len . n message ) )
    ? > ( string_len . n code ) 0 {
        ( string_push_str out `[` )
        ( __pg_push_plain out . n code )
        ( string_push_str out `] ` )
    } {}
    ( __pg_push_plain out . n message )
    ^ out
}

@ __pg_push_plain String out String text → v {
    : ( Slice u ) b ( string_bytes text )
    : i n ( slice_len [u] b )
    : ~ i k 0
    ~ < k n {
        : i c ( slice_byte b k )
        // U+0080 … U+009F, control characters of two bytes in UTF-8.
        ? & == c 194 & < + k 1 n & >= ( slice_byte b + k 1 ) 128 < ( slice_byte b + k 1 ) 160 {
            ( string_push_char out 32 )
            = k + k 1
        } {
            ( string_push_char out ? | < c 32 == c 127 32 c )
        }
        = k + k 1
    }
}

// The kind's name.
@ pg_err_name PgError e → s {
    ^ ?? . e kind {
        PgConnFail → `PgConnFail`
        PgConnLost → `PgConnLost`
        PgTls → `PgTls`
        PgProtocol → `PgProtocol`
        PgAuth → `PgAuth`
        PgServerError → `PgServerError`
        PgNeedPassword → `PgNeedPassword`
        PgInsecureAuth → `PgInsecureAuth`
        PgPoolTimeout → `PgPoolTimeout`
        PgPoolClosed → `PgPoolClosed`
        PgBadConfig → `PgBadConfig`
        PgRolledBack → `PgRolledBack`
        PgCommitUnknown → `PgCommitUnknown`
        PgTimeout → `PgTimeout`
        PgCancelled → `PgCancelled`
        PgMisuse → `PgMisuse`
        PgBadValue → `PgBadValue`
    }
}

// Whether doing the same again is safe: the whole request, so a script or a
// batch of runs that may have committed a part of it is PgRetryUnknown whatever
// its error was.
@ pg_err_retry PgError e → PgRetry { ^ . e retry }
