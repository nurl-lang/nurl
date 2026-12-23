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
    PgBadUrl  // no postgres:// URL, or a setting in it that this client cannot honour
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
}

// Whether the same work may be done again.
: | PgRetry {
    PgRetrySafe  // nothing was done; from the start of the transaction, if in one
    PgRetryUnknown  // it may have been done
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
        PgBadUrl → `not a postgres:// URL, or a setting this client has not got`
    }
}

// An error of this side, in words of its own.
@ pg_error_text PgErrKind kind s message → PgError {
    : ~ PgNotice n ( pgw_notice_empty )
    = . n message ( string_from message )
    ^ @ PgError { kind ( arc_new [PgNotice] n ) }
}

@ pg_error PgErrKind kind → PgError { ^ ( pg_error_text kind ( __pg_kind_text kind ) ) }

// The server's error.
@ pg_error_server PgNotice n → PgError {
    ^ @ PgError { # PgErrKind PgServerError ( arc_new [PgNotice] ( pgw_notice_clone n ) ) }
}

// What is known of the error, lent: `. ( pg_err_info e ) constraint`.
@ pg_err_info PgError e → PgNotice { ^ ( arc_get [PgNotice] . e info ) }

// T when the server gave this SQLSTATE (`23505`: a unique violation).
@ pg_err_is PgError e s sqlstate → b {
    ^ != 0 ( nurl_str_eq ( string_data . ( pg_err_info e ) code ) sqlstate )
}

// One line for a person: `[SQLSTATE] message`, or the message alone.
@ pg_err_text PgError e → String {
    : PgNotice n ( pg_err_info e )
    : String out ( string_with_cap + 16 ( string_len . n message ) )
    ? > ( string_len . n code ) 0 {
        ( string_push_str out `[` )
        ( string_append out . n code )
        ( string_push_str out `] ` )
    } {}
    ( string_append out . n message )
    ^ out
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
        PgBadUrl → `PgBadUrl`
    }
}

// Whether doing the same again is safe. The server's own cases: a
// serialization failure, a deadlock, a lock not to be had, too many
// connections, a server starting up. One that is shutting down may have
// done the work.
@ pg_err_retry PgError e → PgRetry {
    ^ ?? . e kind {
        PgConnFail → # PgRetry PgRetrySafe
        PgPoolTimeout → # PgRetry PgRetrySafe
        PgConnLost → # PgRetry PgRetryUnknown
        PgProtocol → # PgRetry PgRetryUnknown
        PgServerError → {
            ? | | | | ( pg_err_is e `40001` ) ( pg_err_is e `40P01` ) ( pg_err_is e `55P03` ) ( pg_err_is e `53300` ) ( pg_err_is e `57P03` ) {
                # PgRetry PgRetrySafe
            } {
                ? | | ( pg_err_is e `40003` ) ( pg_err_is e `57P01` ) ( pg_err_is e `57P02` ) { # PgRetry PgRetryUnknown } { # PgRetry PgRetryNo }
            }
        }
        _ → # PgRetry PgRetryNo
    }
}
