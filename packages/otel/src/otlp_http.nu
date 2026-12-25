// otel/otlp_http.nu — a batch over OTLP/HTTP, in protobuf or in JSON
// (opentelemetry.io/docs/specs/otlp/#otlphttp).

$ `deps/http-client/src/http_client.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/ext/compress.nu`
$ `stdlib/std/otlp_wire.nu`
$ `stdlib/std/time.nu`
$ `config.nu`
$ `otlp.nu`
$ `otlp_json.nu`
$ `otlp_send.nu`

// `message`: the request's, in the table of otlp_json.nu. `json`: that table,
// where JSON is sent.
: OtlpHttp { HttpClient client OtlpTarget to String message ? OtlpJson json }

@ otlp_http_new sink OtlpTarget to s message → OtlpHttp {
    : HttpClient c ( http_client_new )
    ( http_client_set_user_agent c ( string_data ( otlp_user_agent ) ) )
    ( http_client_set_follow c F )
    ( http_client_set_body_max c OTLP_MAX_RESPONSE )
    : b json ?? . to protocol { OtlpHttpJson → T _ → F }
    ^ @ OtlpHttp { c to ( string_from message ) ? json @ ?OtlpJson { T ( otlp_json ) } @ ?OtlpJson { F } }
}

@ __headers OtlpTarget to b json → ( Vec Header ) {
    : ( Vec Header ) hs ( vec_clone [Header] . to headers )
    ( vec_push [Header] hs @ Header { ( string_from `Content-Type` ) ( string_from ? json `application/json` `application/x-protobuf` ) } )
    ? . to gzip { ( vec_push [Header] hs @ Header { ( string_from `Content-Encoding` ) ( string_from `gzip` ) } ) } {}
    ^ hs
}

@ __retryable i status → b { ^ | | == status 429 == status 502 | == status 503 == status 504 }

// How long a refusal asks to be left alone, in ms: seconds, or a date. 0: it
// does not say.
@ otlp_retry_after_ms HttpResponse r → i {
    : String v ( http_client_header r `retry-after` )
    ? == 0 ( string_len v ) { ^ 0 } {}
    ^ ?? ( string_to_int v ) {
        T seconds → ? > seconds 0 * ? < seconds 86400 seconds 86400 1000 0
        F _ → ?? ( http_date_parse ( string_data v ) ) {
            T at → { : i ms * - at ( now_seconds ) 1000 ? > ms 0 ms 0 }
            F _ → 0
        }
    }
}

// The bytes that go out where they are not the pieces as they lie.
@ __packed OtlpHttp h ( Vec ( Slice u ) ) request → ?( Vec u ) {
    : ~ ( Vec u ) whole ( vec_new [u] )
    ~ piece request { ( otlp_push whole piece ) }
    ?? . h json {
        T j → {
            : String text ( otlp_json_text j ( string_data . h message ) ( slice_from_vec [u] whole ) )
            = whole ( slice_to_vec [u] ( string_bytes text ) )
        }
        F → {}
    }
    ? ! . . h to gzip { ^ @ ?( Vec u ) { T whole } } {}
    ^ ?? ( gzip_compress whole ) { T z → @ ?( Vec u ) { T z } F _ → @ ?( Vec u ) { F } }
}

@ otlp_http_send OtlpHttp h ( Vec ( Slice u ) ) request i records ( @ i ) until ( @ b i ) wait → OtelSent {
    : b json ?? . h json { T _ → T F → F }
    ? | json . . h to gzip {
        : ( Vec u ) packed ?? ( __packed h request ) { T p → p F → { ^ @ OtelSent { records ( string_from `gzip failed` ) } } }
        : ( Vec ( Slice u ) ) whole ( vec_new [( Slice u )] )
        ( vec_push [( Slice u )] whole ( slice_from_vec [u] packed ) )
        ^ ( otlp_send records \ i left → OtlpTry { ^ ( __once h whole json records left ) } until wait )
    } {}
    ^ ( otlp_send records \ i left → OtlpTry { ^ ( __once h request F records left ) } until wait )
}

@ __once OtlpHttp h ( Vec ( Slice u ) ) body b json i records i left → OtlpTry {
    ( http_client_set_total_timeout . h client left )
    ^ ?? ( http_client_request_pieces . h client `POST` ( string_data . . h to endpoint ) ( __headers . h to json ) body ) {
        T r → ( __answered r json records )
        F e → ?? e {
            HcInvalidUrl → @ OtlpTry { OtlpRefused ( string_from ( http_client_err_name e ) ) }
            HcTooLarge → @ OtlpTry { OtlpRefused ( string_from ( http_client_err_name e ) ) }
            _ → @ OtlpTry { OtlpAgain @ OtlpLater { ( string_from ( http_client_err_name e ) ) 0 } }
        }
    }
}

@ __answered HttpResponse r b json i records → OtlpTry {
    : i status . r status
    ? & >= status 200 < status 300 {
        : OtlpAnswer a ? json ( otlp_json_partial_success . r body ) ( otlp_partial_success . r body )
        ^ @ OtlpTry { OtlpAnswered @ OtelSent { ( otlp_lost a records ) ( string_clone . a message ) } }
    } {}
    : String why ( string_from `the backend answered ` )
    ( string_push_int why status )
    : String said ? json ( otlp_json_refusal . r body ) ( otlp_refusal . r body )
    ? > ( string_len said ) 0 { ( string_push_str why `: ` ) ( string_append why said ) } {}
    ? ( __retryable status ) { ^ @ OtlpTry { OtlpAgain @ OtlpLater { why ( otlp_retry_after_ms r ) } } } {}
    ^ @ OtlpTry { OtlpRefused why }
}
