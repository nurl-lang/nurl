// stdlib/std/log_encode.nu — a log record as an OTLP message
// (opentelemetry/proto/logs/v1/logs.proto), for an SDK that exports them.

$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/log_record.nu`
$ `stdlib/std/otel_attrs.nu`
$ `stdlib/std/otlp_wire.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/trace_context.nu`

// At least the bytes _log_encode writes for it. (A byte that is no UTF-8
// becomes three.)
@ _log_size LogRecord r → i { ^ + + 160 ( vec_len [u] . . r attrs bytes ) * 3 + ( string_len . r text ) ( string_len . r event ) }

// `r` at the end of `out`, as a field of tag byte `tag`. `ctx`: the trace it
// belongs to. At most `max` attributes, and `max_chars` characters of a text
// in one (< 0: any number).
@ _log_encode ( Vec u ) out i tag LogRecord r SpanContext ctx i max i max_chars → v {
    ? || ! ( _text_is_ascii ( string_bytes . r text ) ) ! ( _text_is_ascii ( string_bytes . r event ) ) {
        : String text ( _text_repaired ( string_bytes . r text ) -1 )
        : String event ( _text_repaired ( string_bytes . r event ) -1 )
        ( __log_limited out tag r ( string_bytes text ) ( string_bytes event ) ctx max max_chars )
    } { ( __log_limited out tag r ( string_bytes . r text ) ( string_bytes . r event ) ctx max max_chars ) }
}

@ __log_limited ( Vec u ) out i tag LogRecord r ( Slice u ) text ( Slice u ) event SpanContext ctx i max i max_chars → v {
    ? && < max_chars 0 <= ( otel_attrs_count . r attrs ) max { ( __log_put out tag r text event . r attrs ctx ) } {
        : ~ OtelAttrs fewer ( otel_attrs_limited max max_chars )
        ( _attrs_merge fewer . r attrs )
        ( __log_put out tag r text event fewer ctx )
    }
}

@ __log_put ( Vec u ) out i tag LogRecord r ( Slice u ) text ( Slice u ) event OtelAttrs attrs SpanContext ctx → v {
    : ( Slice u ) level ( slice_of_str ( log_severity_name . r severity ) )
    : i dropped ( otel_attrs_dropped attrs )
    : b traced ( span_context_valid ctx )
    : i value ( _wire_field_len . text len )
    : i bytes ( vec_len [u] . attrs bytes )
    : i now ( nurl_realtime_ns )
    // (Severity and flags are always written, and two times.)
    : i body + + + + + + + 25 ( _wire_opt_field_len . level len ) ( _wire_field_len value ) bytes
    ? > dropped 0 + 1 ( _wire_varint_len dropped ) 0
    ? traced 28 0 ( _wire_opt_field_len . event len ) 0
    : *u p ( _wire_room out + ( _wire_field_len body ) 8 )
    : i head ( _wire_put_tag_len p 0 tag body )
    : *u q # *u + # i p head
    = . q 0 # u 9
    : i _t ( _wire_put_le q 1 ? != . r time_ns 0 . r time_ns now 8 )
    = . q 9 # u 16
    = . q 10 # u & . r severity 31
    : ~ i at 11
    ? > . level len 0 { = at ( _wire_put_bytes q at 26 . level data . level len ) } {}
    = at ( _wire_put_tag_len q at 42 value )
    = at ( _wire_put_bytes q at 10 . text data . text len )
    ( _wire_wrote out + head at )
    ( _attrs_copy out attrs 50 )
    : *u w ( _wire_room out + - body at 8 )
    = at 0
    ? > dropped 0 { = at ( _wire_put_tag_len w at 56 dropped ) } {}
    = . w at # u 69
    : i flags_at + at 1
    : i _f ( _wire_put_le w flags_at & . ctx flags 255 4 )
    = at + at 5
    ? traced {
        = . w at # u 74
        = . w + at 1 # u 16
        = at ( _wire_put_be64 w + at 2 . ctx hi )
        = at ( _wire_put_be64 w at . ctx lo )
        = . w at # u 82
        = . w + at 1 # u 8
        = at ( _wire_put_be64 w + at 2 . ctx span )
    } {}
    = . w at # u 89
    = at ( _wire_put_le w + at 1 now 8 )
    ? > . event len 0 { = at ( _wire_put_bytes w at 98 . event data . event len ) } {}
    ( _wire_wrote out at )
}
