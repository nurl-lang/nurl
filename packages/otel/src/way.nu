// otel/way.nu — the protocol one signal's batches go by.
//
// It is made on the thread that exports, and stays there: a gRPC client is
// one thread's.

$ `stdlib/core/slice.nu`
$ `stdlib/core/vec.nu`
$ `config.nu`
$ `otlp_grpc.nu`
$ `otlp_http.nu`
$ `otlp_send.nu`

: OtlpWay { ( @ OtelSent ( Vec ( Slice u ) ) i ( @ i ) ( @ b i ) ) send }

@ __grpc_way sink OtlpTarget to s message → OtlpWay {
    : OtlpGrpc g ( otlp_grpc_new to message )
    ^ @ OtlpWay { \ ( Vec ( Slice u ) ) request i records ( @ i ) until ( @ b i ) wait → OtelSent { ^ ( otlp_grpc_send g request records until wait ) } }
}

@ __http_way sink OtlpTarget to s message → OtlpWay {
    : OtlpHttp h ( otlp_http_new to message )
    ^ @ OtlpWay { \ ( Vec ( Slice u ) ) request i records ( @ i ) until ( @ b i ) wait → OtelSent { ^ ( otlp_http_send h request records until wait ) } }
}

// `message`: the request's, in the table of otlp_json.nu.
@ otlp_way sink OtlpTarget to s message → OtlpWay {
    : b grpc ?? . to protocol { OtlpGrpcProtobuf → T _ → F }
    ^ ? grpc ( __grpc_way to message ) ( __http_way to message )
}

// The longest request a backend takes by it.
@ otlp_max_request OtlpTarget to → i { ^ ?? . to protocol { OtlpGrpcProtobuf → OTLP_GRPC_MAX_REQUEST _ → OTLP_MAX_REQUEST } }
