// stdlib/std/otel_attrs_text.nu — attributes as text, for what has no types
// (opentelemetry.io/docs/specs/otel/common, "AnyValue representation for
// non-OTLP protocols"): a string as it is, a number or a flag as JSON writes
// it, bytes in base64, a list or a map as JSON.
//
// It reads what stdlib/std/otel_attrs.nu wrote.

$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/encode.nu`
$ `stdlib/std/float.nu`
$ `stdlib/std/floatbits.nu`
$ `stdlib/std/otlp_wire.nu`

// `f` on each attribute's key and value. `all`: KeyValue messages, each a
// field of the message around them.
@ _attrs_each ( Slice u ) all ( @ v ( Slice u ) ( Slice u ) ) f → v {
    : ~ i at 0
    ~ < at . all len {
        : ~ i body + at 1
        : i n ( _wire_varint_at all body )
        : ( Slice u ) kv ( slice_window [u] all body n )
        : ~ i k 1
        : i key_n ( _wire_varint_at kv k )
        : ( Slice u ) key ( slice_window [u] kv k key_n )
        : ~ i v + + k key_n 1
        // (An attribute without a value has none written.)
        : i any_n ? < v . kv len ( _wire_varint_at kv v ) 0
        ( f key ( slice_window [u] kv ? < v . kv len v . kv len any_n ) )
        = at + body n
    }
}

@ _any_text ( Slice u ) any → String {
    ? == . any len 0 { ^ ( string_new ) } {}
    : i tag ( slice_byte any 0 )
    ? | == tag 10 == tag 58 {
        : ~ i at 1
        : i n ( _wire_varint_at any at )
        : ( Slice u ) v ( slice_window [u] any at n )
        ^ ? == tag 10 ( string_from_slice v 0 n ) ( b64_encode_vec ( slice_to_vec [u] v ) )
    } {}
    : String out ( string_new )
    ( __any_json out any F )
    ^ out
}

// `quoted`: inside a list or a map, where NaN and the like are strings.
@ __any_json String out ( Slice u ) any b quoted → v {
    ? == . any len 0 { ( string_push_str out `null` ) ^ } {}
    : i tag ( slice_byte any 0 )
    ? == tag 33 { ( __float_json out ( bits_to_f64 ( slice_u64_le any 1 ) ) quoted ) ^ } {}
    : ~ i at 1
    : i n ( _wire_varint_at any at )
    ? == tag 16 { ( string_push_str out ? == n 0 `false` `true` ) ^ } {}
    ? == tag 24 { ( string_push_int out n ) ^ } {}
    : ( Slice u ) inner ( slice_window [u] any at n )
    ? == tag 10 { ( _json_string out inner ) ^ } {}
    ? == tag 58 {
        ( string_push_char out 34 )
        ( string_append out ( b64_encode_vec ( slice_to_vec [u] inner ) ) )
        ( string_push_char out 34 )
        ^
    } {}
    : b map == tag 50
    ( string_push_char out ? map 123 91 )
    : ~ b more F
    ? map {
        ( _attrs_each inner \ ( Slice u ) key ( Slice u ) value → v {
            ? more { ( string_push_str out `,` ) } {}
            ( _json_string out key )
            ( string_push_str out `:` )
            ( __any_json out value T )
            = more T
        } )
    } {
        : ~ i k 0
        ~ < k . inner len {
            ? more { ( string_push_str out `,` ) } {}
            : ~ i body + k 1
            : i item_n ( _wire_varint_at inner body )
            ( __any_json out ( slice_window [u] inner body item_n ) T )
            = k + body item_n
            = more T
        }
    }
    ( string_push_char out ? map 125 93 )
}

@ __float_json String out f x b quoted → v {
    ? == - x x 0.0 { ( string_push_str out ( float_to_string x ) ) ^ } {}
    : s word ? != x x `NaN` ? > x 0.0 `Infinity` `-Infinity`
    ? quoted { ( string_push_char out 34 ) } {}
    ( string_push_str out word )
    ? quoted { ( string_push_char out 34 ) } {}
}

// `text`, in quotes, as JSON has it.
@ _json_string String out ( Slice u ) text → v {
    ( string_push_char out 34 )
    : ~ i k 0
    ~ < k . text len {
        : i c ( slice_byte text k )
        ? | == c 34 == c 92 { ( string_push_char out 92 ) ( string_push_char out c ) } {
            ? >= c 32 { ( string_push_char out c ) } {
                ? == c 10 { ( string_push_str out `\\n` ) } {
                    ? == c 9 { ( string_push_str out `\\t` ) } {
                        ? == c 13 { ( string_push_str out `\\r` ) } {
                            ( string_push_str out `\\u00` )
                            ( string_push_char out + 48 >> c 4 )
                            : i low & c 15
                            ( string_push_char out ? < low 10 + 48 low + 87 low )
                        }
                    }
                }
            }
        }
        = k + k 1
    }
    ( string_push_char out 34 )
}
