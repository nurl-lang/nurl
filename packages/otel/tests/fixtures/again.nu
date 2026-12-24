// again.nu — telemetry stopped and started anew, with the first one's handle
// still alive as the second one works.

$ `deps/otel/src/otel.nu`

@ first_then → Otel {
    : Otel a ( otel_start `again` )
    : TraceSpan _open ( trace_span `begun with the first` )
    ( nurl_println ? ( otel_shutdown a 5000 ) `the first is over` `the first hangs` )
    : Otel b ( otel_start `again` )
    { : TraceSpan _s ( trace_span `one` ) }
    ( nurl_println ? ( otel_shutdown a 5000 ) `it is still over` `the first hangs` )
    ^ b
}

@ main → i {
    : Otel _b ( first_then )
    { : TraceSpan _s ( trace_span `two` ) }
    {
        : TraceSpan s ( trace_span `too large to keep` )
        ( trace_error s `size` ( string_data ( string_repeat ( string_from `0123456789` ) 4000000 ) ) )
    }
    ( nurl_println_int ( otel_dropped _b ) )
    ^ 0
}
