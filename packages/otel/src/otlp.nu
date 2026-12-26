// otel/otlp.nu — an OTLP export request out of queued records, and what a
// backend answers.
//
// ExportTraceServiceRequest and ExportLogsServiceRequest have one shape
// (opentelemetry/proto/collector/*/v1): one Resource, and under it the
// records of each instrumentation scope.

$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/ext/http.nu`
$ `stdlib/ext/protobuf.nu`
$ `stdlib/std/otel_attrs.nu`
$ `stdlib/std/otel_scope.nu`
$ `stdlib/std/otlp_wire.nu`
$ `stdlib/std/semconv.nu`
$ `stdlib/std/utf8.nu`
$ `queue.nu`

// InstrumentationScope { name = 1, version = 2 }
@ otlp_scope_bytes OtelScope scope → ( Vec u ) {
    : ( Vec u ) out ( vec_new [u] )
    ? > ( string_len . scope name ) 0 { ( otlp_push_bytes out 10 ( string_bytes ( _text_repaired ( string_bytes . scope name ) -1 ) ) ) } {}
    ? > ( string_len . scope version ) 0 { ( otlp_push_bytes out 18 ( string_bytes ( _text_repaired ( string_bytes . scope version ) -1 ) ) ) } {}
    ^ out
}

// Resource { attributes = 1 }: an OtelAttrs' own bytes.
@ otlp_resource_bytes OtelAttrs a → ( Vec u ) {
    : ( Vec u ) out ( vec_with_cap [u] + 1 ( vec_len [u] . a bytes ) )
    ( _attrs_copy out a 10 )
    ^ out
}

// ── one request ────────────────────────────────────────────────────
//
// The records stay where the queue has them. A batch is the few bytes that
// go between them, and a list of which piece comes when.

// `at` a shard's buffer for a scope, bytes [from, to) of it; scope -1: of the
// batch's own `text`.
: OtlpPiece { i shard i scope i from i to }

: OtlpBatch { ( Vec u ) text ( Vec OtlpPiece ) pieces i records }

// Where a batch begins in what a queue held: a shard, a scope, a record.
: OtlpCursor { i shard i scope i record }

// The records from `from` on: `max` of them, or as many as fit in
// `max_bytes`, and one at least. `from` moves past them. No records: there
// are no more.
@ otlp_batch OtelTaken t inout OtlpCursor from i max i max_bytes ( Vec u ) resource ( Vec ( Vec u ) ) scopes → OtlpBatch {
    : ( Vec OtlpPiece ) runs ( vec_new [OtlpPiece] )
    : ~ i count 0
    : ~ i bytes 0
    : ~ b full F
    ~ && ! full < . from shard ( vec_len [( Vec OtelRun )] . t shards ) {
        : ( Vec OtelRun ) by_scope ( vec_at [( Vec OtelRun )] . t shards . from shard )
        ? >= . from scope ( vec_len [OtelRun] by_scope ) { = from @ OtlpCursor { + . from shard 1 0 0 } } {
            : ( Vec i ) ends . ( vec_at [OtelRun] by_scope . from scope ) ends
            : i first . from record
            : i begin ? == first 0 0 ( vec_at [i] ends - first 1 )
            : i left - ( vec_len [i] ends ) first
            : ~ i n ? < left - max count left - max count
            // (The first record of a batch goes in, however long it is.)
            ~ && > n ? == count 0 1 0 > + bytes - ( vec_at [i] ends - + first n 1 ) begin max_bytes { = n - n 1 }
            ? > n 0 {
                : i end ( vec_at [i] ends - + first n 1 )
                ( vec_push [OtlpPiece] runs @ OtlpPiece { . from shard . from scope begin end } )
                = count + count n
                = bytes + bytes - end begin
            } {}
            ? < n left { = full T = . from record + first n } { = from @ OtlpCursor { . from shard + . from scope 1 0 } }
        }
    }
    : ( Vec u ) text ( vec_new [u] )
    : ( Vec OtlpPiece ) pieces ( vec_new [OtlpPiece] )
    ? == count 0 { ^ @ OtlpBatch { text pieces 0 } } {}

    // ResourceSpans { resource = 1, scope_spans = 2, schema_url = 3 }
    : i url_n ( nurl_str_len SEMCONV_SCHEMA_URL )
    : ~ i body + ( _wire_field_len ( vec_len [u] resource ) ) ( _wire_field_len url_n )
    ~ run runs { = body + body ( _wire_field_len ( __scope_len scopes run ) ) }
    ( otlp_push_tag_len text 10 body )
    ( otlp_push_bytes text 10 ( slice_from_vec [u] resource ) )
    ( otlp_push_bytes text 26 ( slice_of_str SEMCONV_SCHEMA_URL ) )
    : ~ i said 0
    ~ run runs {
        // ScopeSpans { scope = 1, spans = 2 }: the records, tag and all.
        ( otlp_push_tag_len text 18 ( __scope_len scopes run ) )
        ( otlp_push_bytes text 10 ( slice_from_vec [u] ( vec_at [( Vec u )] scopes . run scope ) ) )
        ( vec_push [OtlpPiece] pieces @ OtlpPiece { 0 -1 said ( vec_len [u] text ) } )
        = said ( vec_len [u] text )
        ( vec_push [OtlpPiece] pieces run )
    }
    ^ @ OtlpBatch { text pieces count }
}

// A ScopeSpans with the records of `run`.
@ __scope_len ( Vec ( Vec u ) ) scopes OtlpPiece run → i {
    ^ + ( _wire_field_len ( vec_len [u] ( vec_at [( Vec u )] scopes . run scope ) ) ) - . run to . run from
}

// The request, piece by piece, as it lies.
@ otlp_pieces OtlpBatch b OtelTaken t → ( Vec ( Slice u ) ) {
    : ( Vec ( Slice u ) ) out ( vec_with_cap [( Slice u )] ( vec_len [OtlpPiece] . b pieces ) )
    ~ p . b pieces {
        : i n - . p to . p from
        ? < . p scope 0 { ( vec_push [( Slice u )] out ( slice_window [u] ( slice_from_vec [u] . b text ) . p from n ) ) } {
            : ( Vec u ) buffer . ( vec_at [OtelRun] ( vec_at [( Vec OtelRun )] . t shards . p shard ) . p scope ) bytes
            ( vec_push [( Slice u )] out ( slice_window [u] ( slice_from_vec [u] buffer ) . p from n ) )
        }
    }
    ^ out
}

// ── the answer ─────────────────────────────────────────────────────

// What the backend kept. Export*ServiceResponse { partial_success = 1:
// { rejected = 1, error_message = 2 } }, and google.rpc.Status
// { message = 2 } for a refusal: field 2 is the text in both.
: OtlpAnswer { i rejected String message }

// (A backend that says it lost more than it got, or less than nothing, lies.)
@ otlp_lost OtlpAnswer a i records → i { ^ ? > . a rejected records records ? < . a rejected 0 0 . a rejected }

// The answer in a message whose first field is a count or whose second is a
// text. What cannot be read ends it, with what was read so far.
@ __answer inout ProtoReader r → OtlpAnswer {
    : ~ OtlpAnswer out @ OtlpAnswer { 0 ( string_new ) }
    ~ ( proto_more r ) {
        : ProtoTag t ?? ( proto_read_tag r ) { T x → x F _ → { ^ out } }
        ? & == . t number 1 == . t wire 0 {
            ?? ( proto_read_int64 r ) { T n → { = . out rejected n } F _ → { ^ out } }
        } {
            ? & == . t number 2 == . t wire 2 {
                ?? ( proto_read_string r ) { T m → { = . out message m } F _ → { ^ out } }
            } {
                ?? ( proto_skip r t ) { T _ → {} F _ → { ^ out } }
            }
        }
    }
    ^ out
}

// A 200's body. Nothing in it, or nothing that can be read, is full success:
// the backend said 200, and has the data.
@ otlp_partial_success ( Vec u ) body → OtlpAnswer {
    : OtlpAnswer all @ OtlpAnswer { 0 ( string_new ) }
    : ~ ProtoReader r ?? ( proto_reader body ) { T x → x F _ → { ^ all } }
    ~ ( proto_more r ) {
        : ProtoTag t ?? ( proto_read_tag r ) { T x → x F _ → { ^ all } }
        ? & == . t number 1 == . t wire 2 {
            ?? ( proto_read_message r ) {
                T x → { : ~ ProtoReader inner x ^ ( __answer inner ) }
                F _ → { ^ all }
            }
        } {
            ?? ( proto_skip r t ) { T _ → {} F _ → { ^ all } }
        }
    }
    ^ all
}

// What a refusal says, in one line: google.rpc.Status { message = 2 }.
@ otlp_refusal ( Vec u ) body → String {
    ^ ?? ( proto_reader body ) {
        T x → { : ~ ProtoReader r x . ( __answer r ) message }
        F _ → ( string_new )
    }
}

// A backend's words, fit for a line of the program's own log: one line, 200
// characters at most, and nothing a terminal takes for a command. `sent`: the
// headers it was sent. A backend that hands a request back must not put its
// key in the log, so no word of their values stays.
@ otlp_words String text ( Vec Header ) sent → String {
    : ~ String told ( string_clone text )
    ~ h sent {
        : ( Vec String ) words ( string_split . h value ` ` )
        ~ word words {
            ? > ( string_len word ) 5 { = told ( string_replace told ( string_data word ) `***` ) } {}
        }
    }
    : String clean ( _text_repaired ( string_bytes told ) 200 )
    : ( Slice u ) v ( string_bytes clean )
    : String out ( string_with_cap . v len )
    : ~ i at 0
    ~ < at . v len {
        : Utf8Dec d ( utf8_decode_at v at )
        ? | < . d cp 32 & >= . d cp 127 < . d cp 160 { ( string_push_char out 32 ) } { ( string_push_window out v at . d width ) }
        = at + at . d width
    }
    ^ out
}
