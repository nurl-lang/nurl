// log_record.nu — log records (stdlib/std/log_record.nu) and the lines of
// stdlib/std/log.nu as an SDK takes them, and one as an OTLP message
// (stdlib/std/log_encode.nu). That a backend understands them is checked in
// packages/otel.

$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/log.nu`
$ `stdlib/std/log_encode.nu`
$ `stdlib/std/log_record.nu`
$ `stdlib/std/otel_attrs.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/trace.nu`

@ make_bytes → ( Locked ( Vec u ) ) { ^ ( locked_new [( Vec u )] ( vec_new [u] ) ) }

: ( Locked ( Vec u ) ) g_bytes ( make_bytes )

// (To standard output, where the test looks.)
@ take LogRecord r → v {
    ( nurl_print ( log_severity_name . r severity ) )
    ( nurl_print ` [` ) ( nurl_print ( string_data . r text ) )
    ( nurl_print `] ` ) ( nurl_print ( string_data . r event ) )
    ( nurl_print ` attrs ` ) ( nurl_print ( nurl_str_int ( otel_attrs_count . r attrs ) ) )
    ( nurl_println ? ( trace_active ) `, in a trace` `` )
    ( locked_update [( Vec u )] g_bytes \ inout ( Vec u ) out → v {
        ( vec_clear [u] out )
        ( _log_encode out 18 r ( trace_current ) 1 4 )
    } )
}

@ said s what → v {
    ( nurl_print `-- ` ) ( nurl_println what )
    ( log_info `a line` )
    ( log_debug `below the threshold` )
    ( log_warn_kv2 `with pairs` `one` `1` `two` `2` )
    ( log_errorf1 `made of {}` `parts` )
    ( log_emit ( log_record LOG_TRACE `a record` ) )
}

// The message without its two times, bytes that are letters as they are.
@ show_bytes → v {
    : ( Vec u ) b ( locked_get [( Vec u )] g_bytes )
    : String out ( string_new )
    : ~ i k 0
    ~ < k ( vec_len [u] b ) {
        : i c # i ( vec_at [u] b k )
        : b time && && | == c 9 == c 89 < + k 8 ( vec_len [u] b ) == 24 # i ( vec_at [u] b + k 8 )
        ? time { ( string_push_str out `<time>` ) = k + k 8 } {
            ? & >= c 97 <= c 122 { ( string_push_char out c ) } { ( string_push_char out 32 ) ( string_push_int out c ) ( string_push_char out 32 ) }
        }
        = k + k 1
    }
    ( nurl_println ( string_data out ) )
}

@ main → i {
    ( said `nobody takes them` )
    : i _first ( log_install \ LogRecord r → v { ( take r ) } )
    ( said `taken` )
    ( trace_with ( trace_context_parse ( slice_of_str `00-61626364656667686162636465666768-6162636465666768-01` ) ( slice_of_str `` ) ) \ → v {
        : ~ LogRecord r ( log_record LOG_FATAL `it is over` )
        = . r event ( string_from `app.end` )
        ( otel_attr_str . r attrs `why` `because` )
        ( otel_attr_int . r attrs `code` 7 )
        ( log_emit r )
    } )
    ( show_bytes )
    : i other ( log_install \ LogRecord r → v { ( nurl_print `another took: ` ) ( nurl_println ( string_data . r text ) ) } )
    ( log_error `once` )
    ( log_uninstall _first )
    ( nurl_println ? ( log_exported ) `the other goes on` `nobody is left` )
    ( log_uninstall other )
    ( said `nobody again` )
    ( nurl_println ? ( log_exported ) `exported` `not exported` )
    ^ 0
}
