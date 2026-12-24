// attrs.nu — attributes (stdlib/std/otel_attrs.nu): one value a key, whatever
// order keys come and go in; limits on number, length and size; and text that
// is not UTF-8. What each kind of value looks like in OTLP is checked by
// OpenTelemetry's own bindings in packages/otel/tests/test_otel.py.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/otel_attrs.nu`

// key=value for each attribute with a text or a whole number, a kind's field
// number for any other.
@ show s what OtelAttrs a → v {
    ( nurl_print what ) ( nurl_print `:` )
    : ( Slice u ) all ( slice_from_vec [u] . a bytes )
    : ~ i at 0
    ~ < at . all len {
        : ~ i body + at 1
        : i len ( _wire_varint_at all body )
        : i end + body len
        : ~ i k + body 1
        : i kn ( _wire_varint_at all k )
        : ~ i any + + k kn 1
        : i _any_n ( _wire_varint_at all any )
        ( nurl_print ` ` )
        : String key ( string_from_slice all k kn )
        ( nurl_print ( string_data key ) ) ( nurl_print `=` )
        : ~ i v + any 1
        : i tag ( slice_byte all any )
        : i x ( _wire_varint_at all v )
        ? == tag 10 { : String t ( string_from_slice all v x ) ( nurl_print ( string_data t ) ) } {
            ( nurl_print_int ? == tag 24 x - 0 / tag 8 )
        }
        = at end
    }
    ( nurl_print `; ` ) ( nurl_print_int ( otel_attrs_count a ) )
    ( nurl_print ` kept, ` ) ( nurl_print_int ( otel_attrs_dropped a ) ) ( nurl_println ` dropped` )
}

// A hundred keys, given in one order and again in another: each has its
// last value, once.
@ many → v {
    : ~ OtelAttrs a ( otel_attrs )
    : ~ i k 0
    ~ < k 300 {
        : i id % * k 37 100
        : String key ( string_from `key.` )
        ( string_push_int key id )
        ( otel_attr_int a ( string_data key ) k )
        = k + k 1
    }
    : ( Slice u ) all ( slice_from_vec [u] . a bytes )
    : ~ i sum 0
    : ~ i at 0
    ~ < at . all len {
        : ~ i body + at 1
        : i len ( _wire_varint_at all body )
        : ~ i any + body 1
        : i kn ( _wire_varint_at all any )
        = any + + any kn 3
        = sum + sum ( _wire_varint_at all any )
        = at + body len
    }
    ( nurl_print `a hundred keys, three times: ` ) ( nurl_print_int ( otel_attrs_count a ) )
    ( nurl_print ` kept, their values add up to ` ) ( nurl_println_int sum )
}

@ main → i {
    : ~ OtelAttrs a ( otel_attrs )
    ( show `empty` a )
    ( otel_attr_str a `b` `two` )
    ( otel_attr_int a `a` 1 )
    ( otel_attr_str a `` `a key of no length is none` )
    ( otel_attr_bool a `yes` T )
    ( otel_attr_float a `f` 0.5 )
    ( show `four` a )
    ( otel_attr_int a `b` 2 )
    ( otel_attr_str a `a` `one` )
    ( show `two replaced` a )
    ( many )

    : ~ OtelAttrs few ( otel_attrs_limited 2 5 )
    ( otel_attr_str few `one` `12345` )
    ( otel_attr_str few `two` `123456789` )
    ( otel_attr_int few `three` 3 )
    ( otel_attr_str few `one` `żółty kolor` )
    ( show `two of five characters` few )
    : ~ OtelAttrs into ( otel_attrs_limited 3 3 )
    ( otel_attr_int into `two` 2 )
    ( _attrs_merge into few )
    ( show `merged into three of three` into )

    : ~ OtelAttrs big ( otel_attrs )
    : String half ( string_repeat ( string_from `x` ) 600000 )
    ( otel_attr_str big `first` ( string_data half ) )
    ( otel_attr_str big `second` ( string_data half ) )
    ( otel_attr_int big `small` 1 )
    ( nurl_print `a megabyte is the end: ` ) ( nurl_print_int ( otel_attrs_count big ) )
    ( nurl_print ` kept, ` ) ( nurl_print_int ( otel_attrs_dropped big ) ) ( nurl_println ` dropped` )

    : ( Vec u ) raw ( vec_new [u] )
    ( vec_push [u] raw 107 )
    ( vec_push [u] raw 195 )
    ( vec_push [u] raw 40 )
    ( vec_push [u] raw 255 )
    : ~ OtelAttrs bad ( otel_attrs )
    ( otel_attr_text bad `text` ( slice_from_vec [u] raw ) )
    ( show `not UTF-8` bad )

    // A key is text too. (Bytes 107 195 40 107 and 107 195 165.)
    : ~ OtelAttrs keys ( otel_attrs )
    ( vec_put [u] raw 3 107 )
    : String torn ( string_from_slice ( slice_from_vec [u] raw ) 0 4 )
    ( otel_attr_int keys ( string_data torn ) 1 )
    ( otel_attr_int keys `kå` 2 )
    ( otel_attr_int keys `a.longer.key.than.a.wörd.is` 3 )
    ( otel_attr_int keys ( string_data torn ) 4 )
    ( otel_attr_int keys `kå` 5 )
    ( show `keys` keys )

    // Many small ones stop at the megabyte as one large one does.
    : ~ OtelAttrs full ( otel_attrs_limited 1000000 -1 )
    ( otel_attr_str full `first` ( string_data ( string_repeat ( string_from `x` ) 1048000 ) ) )
    ( vec_reserve [u] . full bytes 100000 )
    : ~ i k 0
    ~ < k 60 {
        : String key ( string_from `k` )
        ( string_push_int key k )
        ( otel_attr_int full ( string_data key ) 1 )
        = k + k 1
    }
    ( nurl_println ? <= ( vec_len [u] . full bytes ) 1048576 `within a megabyte` `past a megabyte` )
    ( nurl_println ? > ( otel_attrs_dropped full ) 0 `the rest is counted` `nothing was dropped` )
    ^ 0
}
