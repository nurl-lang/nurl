// diag_span_data_changed_by_an_sdk.nu
// An SDK is lent a span's record as the span ends, and reads it; other threads
// may be reading the span's context then, without the lock. So the record's
// fields are the library's to change.

$ `stdlib/std/trace.nu`

@ main → i {
    : i sdk ( trace_install ( trace_sdk \ inout TraceSpanData d → v {
        ( nurl_println ( nurl_str_int . d kind ) )
        = . d ctx ( span_context_none )
    } ) )
    : TraceSpan s ( trace_span `one` )
    ( trace_uninstall sdk )
    ^ 0
}
