// rpc.nu — a gRPC service between two others, for the tests of traces that
// cross them. It serves one connection after another.
//
//   rpc PORT NEXT [flags]
//
//   /nurl.Middle/Ask     asks NEXT, a port here, /python.Last/Answer the same,
//                        and answers the baggage that came and what NEXT said
//   /nurl.Middle/Fail    answers INTERNAL
//   /nurl.Middle/Refuse  answers NOT_FOUND
//   anything else        UNIMPLEMENTED
//
// `untrusted`: no caller's trace goes on here. `tight`: a call NEXT is asked
// has just room enough for its own metadata.

$ `deps/grpc/src/grpc.nu`
$ `deps/otel/src/otel.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/ext/http_telemetry.nu`
$ `stdlib/std/baggage.nu`

@ asked GrpcClient next b tight → String {
    : ( Vec u ) request ( vec_new [u] )
    ( vec_push [u] request 63 )
    : ( Vec Header ) metadata ( grpc_metadata_new )
    : ~ GrpcCallOptions o ( grpc_call_options )
    = . o timeout_ns 5000000000
    ? tight {
        : String long ( string_repeat ( string_from `x` ) 7600 )
        ?? ( grpc_metadata_add metadata `long` ( string_data long ) ) { T _ → {} F _ → {} }
    } {}
    ^ ?? ( grpc_unary next `/python.Last/Answer` request metadata o ) {
        T r → ( bytes_to_str . r data )
        F e → ( string_from ( grpc_code_name . e code ) )
    }
}

@ answer inout GrpcServer server i call GrpcClient next b tight → !v GrpcError {
    : RpcServing _s ( grpc_server_enter server call )
    : TraceSpan _t ( trace_span `think` )
    : String said ( baggage_text ( baggage_current ) )
    ( string_push_char said 10 )
    ( string_append said ( asked next tight ) )
    \ ( grpc_server_send server call ( slice_to_vec [u] ( string_bytes said ) ) )
    ^ ( grpc_server_finish server call ( grpc_status GRPC_OK `` ) ( grpc_metadata_new ) )
}

@ handled inout GrpcServer server GrpcServerEvent event GrpcClient next b tight → !v GrpcError {
    ? != . event kind ( grpc_server_event_open ) { ^ @ !v GrpcError { T 0 } } {}
    : s method ( string_data . event method )
    ? != 0 ( nurl_str_eq method `/nurl.Middle/Ask` ) { ^ ( answer server . event stream_id next tight ) } {}
    : i code ? != 0 ( nurl_str_eq method `/nurl.Middle/Fail` ) GRPC_INTERNAL ? != 0 ( nurl_str_eq method `/nurl.Middle/Refuse` ) GRPC_NOT_FOUND GRPC_UNIMPLEMENTED
    ^ ( grpc_server_finish server . event stream_id ( grpc_status code `s3cret text` ) ( grpc_metadata_new ) )
}

@ serve TcpConn conn GrpcClient next b tight → v {
    : ~ GrpcServer server ?? ( grpc_server_new conn ( grpc_server_limits ) ) { T s → s F _ → { ^ } }
    ~ T {
        : GrpcServerEvent event ?? ( grpc_server_next server ) { T e → e F _ → { ^ } }
        ? == . event kind ( grpc_server_event_closed ) { ^ } {}
        ?? ( handled server event next tight ) { T _ → {} F e → { ( nurl_eprintln ( string_data . e message ) ) } }
    }
}

@ main → i {
    : Otel _otel ( otel_start `nurl service` )
    : i port ( nurl_str_to_int ( string_data ( env_arg 1 ) ) )
    : i to ( nurl_str_to_int ( string_data ( env_arg 2 ) ) )
    : String flags ( env_arg 3 )
    ? ( string_contains flags `untrusted` ) {
        : ~ HttpTelemetry t ( http_telemetry )
        = . t trust_callers F
        ( http_telemetry_set t )
    } {}
    : GrpcClient next ?? ( grpc_client_dial ( grpc_dial `127.0.0.1` to ) ) { T c → c F _ → { ^ 1 } }
    : TcpListener l ?? ( tcp_listen `127.0.0.1` port ) { T x → x F _ → { ^ 1 } }
    ~ T { ?? ( tcp_accept l ) { T conn → { ( serve conn next ( string_contains flags `tight` ) ) } F _ → { ^ 0 } } }
    ^ 0
}
