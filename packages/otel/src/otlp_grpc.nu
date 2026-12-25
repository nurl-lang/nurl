// otel/otlp_grpc.nu — a batch over OTLP/gRPC
// (opentelemetry.io/docs/specs/otlp/#otlpgrpc).
//
// One connection, made for the first batch and kept while it is good.

$ `deps/grpc/src/client.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/ext/protobuf.nu`
$ `stdlib/std/url.nu`
$ `stdlib/std/otlp_wire.nu`
$ `stdlib/std/time.nu`
$ `config.nu`
$ `otlp.nu`
$ `otlp_send.nu`

// What a gRPC server takes unless it was told otherwise, a Collector too.
: i OTLP_GRPC_MAX_REQUEST 4194304

// `open`: the connection, if there is one. `method`: the signal's.
: OtlpGrpc { OtlpTarget to String method ( Vec GrpcClient ) open }

@ otlp_grpc_new sink OtlpTarget to s message → OtlpGrpc {
    ^ @ OtlpGrpc { to ( string_from ( __method message ) ) ( vec_new [GrpcClient] ) }
}

@ __method s message → s {
    ? != 0 ( nurl_str_eq message `Traces` ) { ^ `/opentelemetry.proto.collector.trace.v1.TraceService/Export` } {}
    ? != 0 ( nurl_str_eq message `Metrics` ) { ^ `/opentelemetry.proto.collector.metrics.v1.MetricsService/Export` } {}
    ^ `/opentelemetry.proto.collector.logs.v1.LogsService/Export`
}

// ── a connection ───────────────────────────────────────────────────

@ __dial OtlpGrpc g i left → !GrpcClient GrpcError {
    : Url u ?? ( url_parse ( string_data . . g to endpoint ) ) {
        T x → x
        F → { ^ @ !GrpcClient GrpcError { F ( grpc_error GRPC_INVALID_ARGUMENT `the endpoint is no URL` ) } }
    }
    : ~ GrpcDial d ( grpc_dial ( string_data . u host ) ( __port u ) )
    = . d tls != 0 ( nurl_str_eq ( string_data . u scheme ) `https` )
    = . d timeout_ms left
    = . d user_agent ( otlp_user_agent )
    ^ ( grpc_client_dial d )
}

// (Without a port it is OTLP/gRPC's own, not the scheme's.)
@ __port Url u → i { ^ ? > . u port 0 . u port 4317 }

// ── one attempt ────────────────────────────────────────────────────

: __Reply { i code String message ( Vec u ) data ( Vec u ) details }

@ __failed GrpcError e → __Reply { ^ @ __Reply { . e code ( string_clone . e message ) ( vec_new [u] ) ( vec_new [u] ) } }

@ __call GrpcClient c OtlpGrpc g ( Vec u ) request i left → __Reply {
    : ~ GrpcCallOptions o ( grpc_call_options )
    = . o timeout_ns * left 1000000
    = . o max_send_message + ( vec_len [u] request ) 1024
    = . o encoding ? . . g to gzip GRPC_GZIP GRPC_IDENTITY
    : ( Vec Header ) metadata ( grpc_metadata_new )
    ~ h . . g to headers {
        ?? ( grpc_metadata_add metadata ( string_data ( string_to_lower ( string_clone . h name ) ) ) ( string_data . h value ) ) { T _ → {} F e → { ^ ( __failed e ) } }
    }
    : ~ GrpcCall call ?? ( grpc_call_open c ( string_data . g method ) metadata o ) { T x → x F e → { ^ ( __failed e ) } }
    ?? ( grpc_call_send call request ) { T _ → {} F e → { ^ ( __failed e ) } }
    ?? ( grpc_call_half_close call ) { T _ → {} F e → { ^ ( __failed e ) } }
    : GrpcMessage answer ?? ( grpc_call_receive call ) {
        T m → m
        F e → { ^ @ __Reply { . e code ( string_clone . e message ) ( vec_new [u] ) ( vec_clone [u] . . call status details ) } }
    }
    ^ @ __Reply { GRPC_OK ( string_new ) . answer data ( vec_new [u] ) }
}

// (RESOURCE_EXHAUSTED only where the server says when to come back.)
@ __retryable i code → b {
    ^ || || || || || == code GRPC_CANCELLED == code GRPC_DEADLINE_EXCEEDED == code GRPC_ABORTED == code GRPC_OUT_OF_RANGE
    == code GRPC_UNAVAILABLE == code GRPC_DATA_LOSS
}

@ __once OtlpGrpc g ( Vec u ) request i records i left → OtlpTry {
    : i until + ( monotonic_ms ) left
    : b kept > ( vec_len [GrpcClient] . g open ) 0
    : ~ __Reply r ( __failed ( grpc_error GRPC_UNAVAILABLE `` ) )
    ? kept { = r ( __on_open g request left ) } {}
    // A connection that lay idle may have gone since: that says nothing of the
    // backend, and a new one is tried at once.
    ? && == . r code GRPC_UNAVAILABLE > - until ( monotonic_ms ) 0 {
        ?? ( __dial g - until ( monotonic_ms ) ) {
            T c → {
                ( vec_push [GrpcClient] . g open c )
                = r ( __on_open g request - until ( monotonic_ms ) )
            }
            F e → { = r ( __failed e ) }
        }
    } {}
    ? == . r code GRPC_OK {
        : OtlpAnswer a ( otlp_partial_success . r data )
        ^ @ OtlpTry { OtlpAnswered @ OtelSent { ( otlp_lost a records ) ( string_clone . a message ) } }
    } {}
    : String why ( string_from ( grpc_code_name . r code ) )
    ? > ( string_len . r message ) 0 { ( string_push_str why `: ` ) ( string_append why . r message ) } {}
    : i pause ( otlp_retry_info_ms . r details )
    ? || ( __retryable . r code ) && == . r code GRPC_RESOURCE_EXHAUSTED >= pause 0 {
        ^ @ OtlpTry { OtlpAgain @ OtlpLater { why ? > pause 0 pause 0 } }
    } {}
    ^ @ OtlpTry { OtlpRefused why }
}

// (A connection something went wrong on is not used again.)
@ __on_open OtlpGrpc g ( Vec u ) request i left → __Reply {
    : GrpcClient c ?? ( vec_pop [GrpcClient] . g open ) { T x → x F → { ^ ( __failed ( grpc_error GRPC_UNAVAILABLE `no connection` ) ) } }
    : __Reply r ( __call c g request left )
    ? == . r code GRPC_OK { ( vec_push [GrpcClient] . g open c ) } {}
    ^ r
}

@ otlp_grpc_send OtlpGrpc g ( Vec ( Slice u ) ) request i records ( @ i ) until ( @ b i ) wait → OtelSent {
    : ( Vec u ) whole ( vec_new [u] )
    ~ piece request { ( otlp_push whole piece ) }
    ^ ( otlp_send records \ i left → OtlpTry { ^ ( __once g whole records left ) } until wait )
}

// ── when to come back ──────────────────────────────────────────────

// google.rpc.Status { details = 3: Any }, and in one of them a RetryInfo: how
// long it says to wait, in ms. -1: there is none. (What cannot be read ends
// the search.)
@ otlp_retry_info_ms ( Vec u ) details → i {
    : ~ ProtoReader r ?? ( proto_reader details ) { T x → x F _ → { ^ -1 } }
    ~ ( proto_more r ) {
        : ProtoTag t ?? ( proto_read_tag r ) { T x → x F _ → { ^ -1 } }
        ? & == . t number 3 == . t wire 2 {
            : i ms ?? ( proto_read_message r ) { T any → ( __retry_info any ) F _ → { ^ -1 } }
            ? >= ms 0 { ^ ms } {}
        } { ?? ( proto_skip r t ) { T _ → {} F _ → { ^ -1 } } }
    }
    ^ -1
}

// Any { type_url = 1, value = 2 }
@ __retry_info ProtoReader any → i {
    : ~ ProtoReader r any
    : ~ i ms 0
    : ~ b is F
    ~ ( proto_more r ) {
        : ProtoTag t ?? ( proto_read_tag r ) { T x → x F _ → { ^ -1 } }
        ? & == . t number 1 == . t wire 2 {
            ?? ( proto_read_string r ) { T url → { = is ( string_ends_with url `/google.rpc.RetryInfo` ) } F _ → { ^ -1 } }
        } {
            ? & == . t number 2 == . t wire 2 {
                ?? ( proto_read_message r ) { T info → { = ms ( __retry_delay info ) } F _ → { ^ -1 } }
            } { ?? ( proto_skip r t ) { T _ → {} F _ → { ^ -1 } } }
        }
    }
    ^ ? is ms -1
}

// RetryInfo { retry_delay = 1: Duration }
@ __retry_delay ProtoReader info → i {
    : ~ ProtoReader r info
    : ~ i ms 0
    ~ ( proto_more r ) {
        : ProtoTag t ?? ( proto_read_tag r ) { T x → x F _ → { ^ ms } }
        ? & == . t number 1 == . t wire 2 {
            ?? ( proto_read_message r ) { T d → { = ms ( __duration d ) } F _ → { ^ ms } }
        } { ?? ( proto_skip r t ) { T _ → {} F _ → { ^ ms } } }
    }
    ^ ms
}

// Duration { seconds = 1, nanos = 2 }, a day at most: more than the batch has
// is too long anyway.
@ __duration ProtoReader d → i {
    : ~ ProtoReader r d
    : ~ i ms 0
    ~ ( proto_more r ) {
        : ProtoTag t ?? ( proto_read_tag r ) { T x → x F _ → { ^ ms } }
        ? & <= . t number 2 == . t wire 0 {
            : i v ?? ( proto_read_int64 r ) { T n → n F _ → { ^ ms } }
            ? > v 0 { = ms + ms ? == . t number 1 * ? > v 86400 86400 v 1000 / ? > v 999999999 999999999 v 1000000 } {}
        } { ?? ( proto_skip r t ) { T _ → {} F _ → { ^ ms } } }
    }
    ^ ms
}
