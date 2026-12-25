// stdlib/std/log_record.nu — log records: OpenTelemetry's logs API.
//
// What stdlib/std/log.nu writes to standard error goes to the backend too, by
// itself, in a program that exports its logs (packages/otel). This file is
// for a record with more in it than a line has:
//
//   : ~ LogRecord r ( log_record LOG_WARN `the disk fills up` )
//   ( otel_attr_int . r attrs `disk.free` free )
//   = . r event ( string_from `disk.low` )
//   ( log_emit r )
//
// It is written nowhere else: where nobody exports, `log_emit` does nothing.
//
//   ( log_record severity text )  → LogRecord  LOG_TRACE, LOG_DEBUG, LOG_INFO,
//                                              LOG_WARN, LOG_ERROR, LOG_FATAL
//   ( log_emit r )                → v
//   ( log_exported )              → b          F: no need to work anything out for it
//
// A record belongs to the trace the code works for as it is emitted, or to
// the one its `ctx` names.

$ `stdlib/core/mem.nu`
$ `stdlib/core/rcbox.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/log.nu`
$ `stdlib/std/otel_attrs.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/trace.nu`

// Severities as OTLP numbers them; the three after each are finer steps of it.
: i LOG_TRACE 1
: i LOG_DEBUG 5
: i LOG_INFO 9
: i LOG_WARN 13
: i LOG_ERROR 17
: i LOG_FATAL 21

: LogRecord {
    i scope  // stdlib/std/otel_scope.nu; 0: the program itself
    i severity
    String text
    String event  // the name of the event this is; empty: none
    OtelAttrs attrs
    i time_ns  // time of day; 0: now
    ? SpanContext ctx  // F: the current one
}

// Where nobody exports, it keeps nothing: it would be sent nowhere.
@ log_record i severity s text → LogRecord {
    : b kept ( log_exported )
    : ~ OtelAttrs attrs ( otel_attrs )
    ? ! kept { = . attrs max 0 } {}
    ^ @ LogRecord { 0 severity ? kept ( string_from text ) ( string_new ) ( string_new ) attrs 0 @ ?SpanContext { F } }
}

@ log_severity_name i severity → s {
    ^ ? < severity 1 `` ? < severity LOG_DEBUG `TRACE` ? < severity LOG_INFO `DEBUG` ? < severity LOG_WARN `INFO`
    ? < severity LOG_ERROR `WARN` ? < severity LOG_FATAL `ERROR` `FATAL`
}

// ── the SDK ────────────────────────────────────────────────────────
//
// What takes the records: a place among those there ever were, for a thread
// may be handing one over as another takes its place. -1: none.

// (In an Arc, which takes no closure that holds what two threads may not have.)
: LogSdk { ( Arc ( @ v LogRecord ) ) take }

: LogSdks { ( Locked ( Vec LogSdk ) ) all }

// Made as the first one is installed, and kept. (Slot 17 of the runtime's;
// stdlib/std/tls_server.nu.)
@ __log_sdks → *LogSdks {
    : *LogSdks there ( shared_published [LogSdks] 17 )
    ? != 0 # i there { ^ there } {}
    ^ ( shared_publish_once [LogSdks] 17 ( shared_new [LogSdks] @ LogSdks { ( locked_new [( Vec LogSdk )] ( vec_new [LogSdk] ) ) } ) )
}

: ~ i g_log_sdk -1

inline @ log_exported → b { ^ >= g_log_sdk 0 }

// `take` is lent each record from now on, on the thread that emits it, whose
// current trace is the record's. The answer is its number, for log_uninstall.
@ log_install ( @ v LogRecord ) take → i {
    : ( Arc ( @ v LogRecord ) ) kept ( arc_new [( @ v LogRecord )] take )
    : i at ( locked_apply [( Vec LogSdk ) i] . ( __log_sdks ) all \ inout ( Vec LogSdk ) all → i {
        ( vec_push [LogSdk] all @ LogSdk { ( mem_dup kept ) } )
        ^ - ( vec_len [LogSdk] all ) 1
    } )
    ? == at 0 { ( _log_also \ i level s msg ( Vec s ) keys ( Vec s ) vals → v { ( __log_line level msg keys vals ) } ) } {}
    = g_log_sdk at
    ^ at
}

// It is lent no more records. One installed since goes on.
@ log_uninstall i sdk → v { ? == g_log_sdk sdk { = g_log_sdk -1 } {} }

@ log_emit sink LogRecord r → v {
    : i at g_log_sdk
    // (Its attributes' memory is for the next one's, whoever takes this.)
    ? < at 0 { ( _attrs_done . r attrs ) ^ } {}
    : LogSdk sdk ( locked_apply [( Vec LogSdk ) LogSdk] . ( __log_sdks ) all \ inout ( Vec LogSdk ) all → LogSdk { ^ ( mem_dup ( vec_at [LogSdk] all at ) ) } )
    : ( @ v LogRecord ) log_sdk_take . # *( ArcImpl ( @ v LogRecord ) ) . . sdk take ctl value
    ( log_sdk_take r )
    ( _attrs_done . r attrs )
}

// A line of stdlib/std/log.nu.
@ __log_line i level s msg ( Vec s ) keys ( Vec s ) vals → v {
    ? ! ( log_exported ) { ^ } {}
    : ~ LogRecord r ( log_record ? <= level 0 LOG_DEBUG ? == level 1 LOG_INFO ? == level 2 LOG_WARN LOG_ERROR msg )
    : ~ i k 0
    ~ < k ( vec_len [s] keys ) {
        ( otel_attr_str . r attrs ( vec_at [s] keys k ) ( vec_at [s] vals k ) )
        = k + k 1
    }
    ( log_emit r )
}
