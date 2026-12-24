// trace_sdk.nu — whom a span belongs to, and what it says of itself
// (stdlib/std/trace.nu, stdlib/std/span_data.nu): the SDK that began a span
// is told its end, whatever has been installed since; one taken out takes no
// other along; a span's end and events go by the start it was given; and the
// message it is sent as is as long as it says.

$ `stdlib/core/string.nu`
$ `stdlib/std/otel_attrs.nu`
$ `stdlib/std/otlp_wire.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/trace.nu`

@ sdk s name → TraceSdk {
    ^ @ TraceSdk {
        TRACE_SAMPLE_ALL TRACE_SAMPLE_ALL TRACE_SAMPLE_ALL TRACE_SAMPLE_ALL TRACE_SAMPLE_ALL
        @ ?( @ TraceSampleAnswer TraceSampleAsk ) { F }
        ( trace_default_limits )
        @ ?( @ v TraceSpanRef SpanContext ) { F }
        \ inout TraceSpanData d → v { ( ended name d ) }
    }
}

// The message, walked to its end: its fields' numbers, and whether what each
// says of its length holds.
@ walked ( Slice u ) m → v {
    : ~ i at 0
    ~ < at . m len {
        : i tag ( _wire_varint_at m at )
        ( nurl_print ` ` ) ( nurl_print ( nurl_str_int / tag 8 ) )
        : i wire & tag 7
        ? == wire 2 {
            : i n ( _wire_varint_at m at )
            = at + at n
        } { ? == wire 0 { : i _n ( _wire_varint_at m at ) } { = at + at ? == wire 1 8 4 } }
    }
    ( nurl_println ? == at . m len `, whole` `, cut short` )
}

@ ended s name inout TraceSpanData d → v {
    ( nurl_print name ) ( nurl_print ` hears of ` )
    : ( Vec u ) out ( vec_new [u] )
    ( _span_encode out _SCOPE_SPANS_SPANS d )
    ? < ( _span_size d ) ( vec_len [u] out ) { ( nurl_print `(more than it said) ` ) } {}
    : ( Slice u ) all ( slice_from_vec [u] out )
    : ~ i at 1
    : i n ( _wire_varint_at all at )
    ( nurl_print ? == + at n . all len `a message of its length:` `a message of another length:` )
    ( walked ( slice_window [u] all at n ) )
    ? == . d start_ns 1000 {
        : i now ( nurl_realtime_ns )
        ( nurl_println ? < - now . d end_ns 1000000000 `it ends now` `it ends by its start` )
    } {}
}

@ main → i {
    ( nurl_println `two, one after the other:` )
    : i first ( trace_install ( sdk `the first` ) )
    {
        : TraceSpan _a ( trace_span `begun with the first` )
        : i second ( trace_install ( sdk `the second` ) )
        { : TraceSpan _b ( trace_span `begun with the second` ) }
        ( trace_uninstall first )
        ( nurl_println ? ( trace_on ) `the second goes on` `nobody is left` )
        ( trace_uninstall second )
        ( nurl_println ? ( trace_on ) `one goes on` `nobody is left` )
    }

    ( nurl_println `a start given by hand:` )
    : i only ( trace_install ( sdk `it` ) )
    {
        : ~ TraceSpec spec ( trace_spec `began long ago` )
        = . spec start_ns 1000
        : TraceSpan _s ( trace_span_with spec )
    }

    ( nurl_println `statuses around a length's second byte:` )
    : ~ i n 121
    ~ < n 127 {
        : String why ( string_new )
        ~ < ( string_len why ) n { ( string_push_char why 120 ) }
        { : TraceSpan s ( trace_span `fails` ) ( trace_error s `kind` ( string_data why ) ) }
        = n + n 1
    }

    ( nurl_println `a map under a limit:` )
    : ~ OtelAttrs inner ( otel_attrs )
    ( otel_attr_str inner `deep` `abcdef` )
    : ~ OtelAttrs few ( otel_attrs_limited 10 3 )
    ( otel_attr_map few `map` inner )
    : ( Slice u ) bytes ( slice_from_vec [u] . few bytes )
    ( nurl_println ? >= ( slice_find_bytes bytes 0 ( slice_of_str `abcd` ) ) 0 `whole` ? >= ( slice_find_bytes bytes 0 ( slice_of_str `abc` ) ) 0 `cut` `gone` )
    ( trace_uninstall only )
    ^ 0
}
