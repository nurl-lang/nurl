// otel/otlp_json.nu — an OTLP request in protobuf as the same request in JSON
// (opentelemetry.io/docs/specs/otlp/#json-protobuf-encoding).
//
// Records are kept in protobuf whatever a backend is sent, so recording costs
// the same; the exporting thread turns a finished request into JSON. What the
// messages are is a table, taken from opentelemetry-proto 1.12.0.

$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/ext/json.nu`
$ `stdlib/std/encode.nu`
$ `stdlib/std/float.nu`
$ `stdlib/std/floatbits.nu`
$ `stdlib/std/otel_attrs_text.nu`
$ `stdlib/std/otlp_wire.nu`
$ `otlp.nu`

// ── the messages ───────────────────────────────────────────────────
//
// One line a message: its name, then each field as its number, `.` for one or
// `*` for many, its name in JSON, and its type: a message's name, or
//   s text                 h an id, in hex           b bytes, in base64
//   t a flag               n a varint, as a number   z …with its sign last
//   l a 64-bit varint, as a string                   x eight bytes, the same
//   w four bytes, as a number                        d a double
//   L, X, D a packed list of l, x, d

@ __messages → String {
    ^ ( string_from `Traces 1*resourceSpans:ResourceSpans
ResourceSpans 1.resource:Resource 2*scopeSpans:ScopeSpans 3.schemaUrl:s
Resource 1*attributes:KeyValue 2.droppedAttributesCount:n
ScopeSpans 1.scope:Scope 2*spans:Span 3.schemaUrl:s
Scope 1.name:s 2.version:s 3*attributes:KeyValue 4.droppedAttributesCount:n
Span 1.traceId:h 2.spanId:h 3.traceState:s 4.parentSpanId:h 16.flags:w 5.name:s 6.kind:n 7.startTimeUnixNano:x 8.endTimeUnixNano:x 9*attributes:KeyValue 10.droppedAttributesCount:n 11*events:Event 12.droppedEventsCount:n 13*links:Link 14.droppedLinksCount:n 15.status:Status
Event 1.timeUnixNano:x 2.name:s 3*attributes:KeyValue 4.droppedAttributesCount:n
Link 1.traceId:h 2.spanId:h 3.traceState:s 4*attributes:KeyValue 5.droppedAttributesCount:n 6.flags:w
Status 2.message:s 3.code:n
KeyValue 1.key:s 2.value:AnyValue
AnyValue 1.stringValue:s 2.boolValue:t 3.intValue:l 4.doubleValue:d 5.arrayValue:ArrayValue 6.kvlistValue:KeyValueList 7.bytesValue:b
ArrayValue 1*values:AnyValue
KeyValueList 1*values:KeyValue
Metrics 1*resourceMetrics:ResourceMetrics
ResourceMetrics 1.resource:Resource 2*scopeMetrics:ScopeMetrics 3.schemaUrl:s
ScopeMetrics 1.scope:Scope 2*metrics:Metric 3.schemaUrl:s
Metric 1.name:s 2.description:s 3.unit:s 5.gauge:Gauge 7.sum:Sum 9.histogram:Histogram 10.exponentialHistogram:ExponentialHistogram
Gauge 1*dataPoints:Number
Sum 1*dataPoints:Number 2.aggregationTemporality:n 3.isMonotonic:t
Histogram 1*dataPoints:HistogramPoint 2.aggregationTemporality:n
ExponentialHistogram 1*dataPoints:ExponentialPoint 2.aggregationTemporality:n
Number 7*attributes:KeyValue 2.startTimeUnixNano:x 3.timeUnixNano:x 4.asDouble:d 6.asInt:x 8.flags:n
HistogramPoint 9*attributes:KeyValue 2.startTimeUnixNano:x 3.timeUnixNano:x 4.count:x 5.sum:d 6.bucketCounts:X 7.explicitBounds:D 10.flags:n 11.min:d 12.max:d
ExponentialPoint 1*attributes:KeyValue 2.startTimeUnixNano:x 3.timeUnixNano:x 4.count:x 5.sum:d 6.scale:z 7.zeroCount:x 8.positive:Buckets 9.negative:Buckets 10.flags:n 12.min:d 13.max:d 14.zeroThreshold:d
Buckets 1.offset:z 2.bucketCounts:L
Logs 1*resourceLogs:ResourceLogs
ResourceLogs 1.resource:Resource 2*scopeLogs:ScopeLogs 3.schemaUrl:s
ScopeLogs 1.scope:Scope 2*logRecords:LogRecord 3.schemaUrl:s
LogRecord 1.timeUnixNano:x 11.observedTimeUnixNano:x 2.severityNumber:n 3.severityText:s 5.body:AnyValue 6*attributes:KeyValue 7.droppedAttributesCount:n 8.flags:w 9.traceId:h 10.spanId:h 12.eventName:s` )
}

// `type`: a message's place in the list, or one of the letters above.
: __Field { i number b many String name i type }

: OtlpJson { ( Vec ( Vec __Field ) ) messages ( Vec String ) names }

@ otlp_json → OtlpJson {
    : ( Vec String ) lines ( string_split ( __messages ) `\n` )
    : ( Vec String ) names ( vec_new [String] )
    ~ line lines { ( vec_push [String] names ( string_clone ( vec_at [String] ( string_split line ` ` ) 0 ) ) ) }
    : ( Vec ( Vec __Field ) ) messages ( vec_new [( Vec __Field )] )
    ~ line lines {
        : ( Vec __Field ) fields ( vec_new [__Field] )
        : ( Vec String ) words ( string_split line ` ` )
        : ~ i k 1
        ~ < k ( vec_len [String] words ) {
            ( vec_push [__Field] fields ( __field_of ( vec_at [String] words k ) names ) )
            = k + k 1
        }
        ( vec_push [( Vec __Field )] messages fields )
    }
    ^ @ OtlpJson { messages names }
}

@ __place ( Vec String ) names String name → i {
    : ~ i k 0
    ~ < k ( vec_len [String] names ) {
        ? ( string_eq ( vec_at [String] names k ) name ) { ^ k } {}
        = k + k 1
    }
    ^ -1
}

@ __field_of String word ( Vec String ) names → __Field {
    : ( Slice u ) w ( string_bytes word )
    : ~ i number 0
    : ~ i at 0
    ~ && >= ( slice_byte w at ) 48 <= ( slice_byte w at ) 57 {
        = number + * number 10 - ( slice_byte w at ) 48
        = at + at 1
    }
    : ( Vec String ) sides ( string_split ( string_substr word + at 1 - - . w len at 1 ) `:` )
    : String kind ( vec_at [String] sides 1 )
    ^ @ __Field {
        number == 42 ( slice_byte w at ) ( string_clone ( vec_at [String] sides 0 ) )
        ? == 1 ( string_len kind ) ( string_get kind 0 ) ( __place names kind )
    }
}

// ── one message ────────────────────────────────────────────────────

// The field at `at`, which moves past it: its number, how it is written
// (0 a varint, 1 eight bytes, 2 a length and so many, 5 four bytes), and its
// value: the varint, or the bytes [from, from + n).
: __Wire { i number i wire i value i from i n }

@ __next ( Slice u ) m inout i at → __Wire {
    : i tag ( _wire_varint_at m at )
    : i wire & tag 7
    : i number >> tag 3
    ? == wire 0 { ^ @ __Wire { number 0 ( _wire_varint_at m at ) 0 0 } } {}
    : i n ? == wire 1 8 ? == wire 5 4 ( _wire_varint_at m at )
    : i from at
    = at + from n
    ^ @ __Wire { number wire 0 from n }
}

// `request`, a Traces, a Metrics or a Logs of the table, as JSON.
@ otlp_json_text OtlpJson j s message ( Slice u ) request → String {
    : String out ( string_with_cap * . request len 2 )
    ( __message out j ( __place . j names ( string_from message ) ) request )
    ^ out
}

// Every field in the table's order, wherever it stands in `m` and however
// often: an object has each key once.
@ __message String out OtlpJson j i kind ( Slice u ) m → v {
    ( string_push_char out 123 )
    : ~ b more F
    : ( Vec __Field ) fields ( vec_at [( Vec __Field )] . j messages kind )
    ~ f fields {
        : ~ i at 0
        : ~ b open F
        ~ < at . m len {
            : __Wire w ( __next m at )
            ? == . w number . f number {
                ? open { ? . f many { ( string_push_char out 44 ) } {} } {
                    ? more { ( string_push_char out 44 ) } {}
                    ( string_push_char out 34 )
                    ( string_append out . f name )
                    ( string_push_str out `":` )
                    ? . f many { ( string_push_char out 91 ) } {}
                }
                // (Of a field there should be one of, this module writes one.)
                ? | . f many ! open { ( __value out j . f type m w ) } {}
                = open T
                = more T
            } {}
        }
        ? & open . f many { ( string_push_char out 93 ) } {}
    }
    ( string_push_char out 125 )
}

@ __quoted String out i n → v {
    ( string_push_char out 34 )
    ( string_push_int out n )
    ( string_push_char out 34 )
}

@ __hex_digit i d → i { ^ ? < d 10 + 48 d + 87 d }

@ __value String out OtlpJson j i type ( Slice u ) m __Wire w → v {
    : ( Slice u ) v ( slice_window [u] m . w from . w n )
    ? < type 64 { ( __message out j type v ) ^ } {}
    ? == type 115 { ( _json_string out v ) ^ } {}  // s
    ? == type 104 {  // h
        ( string_push_char out 34 )
        : ~ i k 0
        ~ < k . v len {
            : i c ( slice_byte v k )
            ( string_push_char out ( __hex_digit >> c 4 ) )
            ( string_push_char out ( __hex_digit & c 15 ) )
            = k + k 1
        }
        ( string_push_char out 34 )
        ^
    } {}
    ? == type 98 {  // b
        ( string_push_char out 34 )
        ( string_append out ( b64_encode_vec ( slice_to_vec [u] v ) ) )
        ( string_push_char out 34 )
        ^
    } {}
    ? == type 116 { ( string_push_str out ? == . w value 0 `false` `true` ) ^ } {}  // t
    ? == type 110 { ( string_push_int out . w value ) ^ } {}  // n
    ? == type 122 { ( string_push_int out ^^ >> . w value 1 - 0 & . w value 1 ) ^ } {}  // z
    ? == type 108 { ( __quoted out . w value ) ^ } {}  // l
    ? == type 120 { ( __quoted out ( slice_u64_le v 0 ) ) ^ } {}  // x
    ? == type 119 {  // w
        ( string_push_int out | | ( slice_byte v 0 ) << ( slice_byte v 1 ) 8 | << ( slice_byte v 2 ) 16 << ( slice_byte v 3 ) 24 )
        ^
    } {}
    ? == type 100 { ( __double out ( bits_to_f64 ( slice_u64_le v 0 ) ) ) ^ } {}  // d
    ( __packed out type v )
}

@ __double String out f x → v {
    // (float_to_string leaves out the sign of a zero.)
    ? && == x 0.0 < ( f64_to_bits x ) 0 { ( string_push_str out `-0.0` ) ^ } {}
    ? == - x x 0.0 { ( string_push_str out ( float_to_string x ) ) ^ } {}
    ( string_push_str out ? != x x `"NaN"` ? > x 0.0 `"Infinity"` `"-Infinity"` )
}

@ __packed String out i type ( Slice u ) v → v {
    ( string_push_char out 91 )
    : ~ i at 0
    ~ < at . v len {
        ? > at 0 { ( string_push_char out 44 ) } {}
        ? == type 76 { ( __quoted out ( _wire_varint_at v at ) ) } {
            : i word ( slice_u64_le v at )
            ? == type 88 { ( __quoted out word ) } { ( __double out ( bits_to_f64 word ) ) }
            = at + at 8
        }
    }
    ( string_push_char out 93 )
}

// ── the answer ─────────────────────────────────────────────────────

@ __parsed ( Vec u ) body → ?Json { ^ ?? ( json_parse_bytes body ) { T j → @ ?Json { T j } F _ → @ ?Json { F } } }

// A 200's body: { "partialSuccess": { "rejectedSpans": "3", "errorMessage": "…" } },
// the first by the signal's name. What cannot be read is full success.
@ otlp_json_partial_success ( Vec u ) body → OtlpAnswer {
    : ~ OtlpAnswer out @ OtlpAnswer { 0 ( string_new ) }
    : Json whole ?? ( __parsed body ) { T j → j F → { ^ out } }
    : Json said ?? ( json_get whole `partialSuccess` ) { T p → p F → { ^ out } }
    ? ! ( json_is_obj said ) { ^ out } {}
    ( json_obj_each said \ s key Json v → v {
        ? != 0 ( nurl_str_eq key `errorMessage` ) { ? ( json_is_str v ) { = . out message ( string_from ( json_str_data v ) ) } {} } {
            // (A 64-bit number is a string in JSON, and some send a number.)
            ? ( json_is_str v ) { ?? ( string_to_int ( string_from ( json_str_data v ) ) ) { T n → { = . out rejected n } F _ → {} } } {
                ?? ( json_num_as_i v ) { T n → { = . out rejected n } F → {} }
            }
        }
    } )
    ^ out
}

// What a refusal says: google.rpc.Status { "message": "…" }.
@ otlp_json_refusal ( Vec u ) body → String {
    : Json whole ?? ( __parsed body ) { T j → j F → { ^ ( string_new ) } }
    ^ ?? ( json_get whole `message` ) { T m → ? ( json_is_str m ) ( string_from ( json_str_data m ) ) ( string_new ) F → ( string_new ) }
}
