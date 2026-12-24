// otel/otlp_http.nu — one batch over OTLP/HTTP, with the retries the protocol
// asks for (opentelemetry.io/docs/specs/otlp/#otlphttp).
//
// Everything a send does fits in the batch's time: the connection, every
// attempt and every wait between two. A backend that refuses connections,
// hangs, answers slowly, asks for patience or answers nonsense costs the
// exporting thread that time, and the batch. It never costs the program.

$ `deps/http-client/src/http_client.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/ext/compress.nu`
$ `stdlib/std/random.nu`
$ `stdlib/std/time.nu`
$ `config.nu`
$ `otlp.nu`

: i OTLP_MAX_REQUEST 67108864
: i OTLP_MAX_RESPONSE 4194304

: OtlpHttp { HttpClient client OtlpTarget to }

@ otlp_http_new OtlpTarget to → OtlpHttp {
    : HttpClient c ( http_client_new )
    ( http_client_set_user_agent c ( string_data ( string_concat ( string_from `OTel-OTLP-Exporter-NURL/` ) ( string_from ( pkg_version ) ) ) ) )
    ( http_client_set_follow c F )
    ( http_client_set_body_max c OTLP_MAX_RESPONSE )
    ^ @ OtlpHttp { c to }
}

// What became of a batch: how many of its records the backend did not keep,
// and why, where it said or we know.
: OtelSent { i lost String why }

@ __headers OtlpTarget to → ( Vec Header ) {
    : ( Vec Header ) hs ( vec_clone [Header] . to headers )
    ( vec_push [Header] hs @ Header { ( string_from `Content-Type` ) ( string_from `application/x-protobuf` ) } )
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

// The wait before attempt `n` + 1: 1 s, 2 s, 4 s, at most 5 s, each made
// longer or shorter by up to a half, so that programs a backend dropped
// together do not come back together.
@ otlp_backoff_ms i n → i {
    : i base ? < n 3 << 1000 n 5000
    ^ + / base 2 % & ( rand_id64 ) 1073741823 + base 1
}

@ __failed i records s why → OtelSent { ^ @ OtelSent { records ( string_from why ) } }

// `until` says how long there is, on the monotonic clock in ms: less than it
// did once the program is ending. `wait` sleeps so many of them; F when the
// program will be gone before, and then one more attempt is all there is.
@ otlp_http_send OtlpHttp h ( Vec ( Slice u ) ) request i records ( @ i ) until ( @ b i ) wait → OtelSent {
    : ~ ( Vec u ) packed ( vec_new [u] )
    ? . . h to gzip {
        ~ piece request { ( otlp_push packed piece ) }
        = packed ?? ( gzip_compress packed ) { T z → z F _ → { ^ ( __failed records `gzip failed` ) } }
    } {}
    : ( Vec ( Slice u ) ) whole ( vec_new [( Slice u )] )
    ( vec_push [( Slice u )] whole ( slice_from_vec [u] packed ) )
    : ~ i attempt 0
    : ~ b last F
    : ~ String why ( string_from `no answer in time` )
    ~ T {
        : i left - ( until ) ( monotonic_ms )
        ? <= left 0 { ^ @ OtelSent { records why } } {}
        ( http_client_set_total_timeout . h client left )
        : ~ i pause 0
        ?? ( http_client_request_pieces . h client `POST` ( string_data . . h to endpoint ) ( __headers . h to ) ? . . h to gzip whole request ) {
            T r → {
                : i status . r status
                ? & >= status 200 < status 300 {
                    : OtlpAnswer a ( otlp_partial_success . r body )
                    : i lost ? > . a rejected records records ? < . a rejected 0 0 . a rejected
                    ^ @ OtelSent { lost ( string_clone . a message ) }
                } {}
                = why ( string_from `the backend answered ` )
                ( string_push_int why status )
                : String said ( otlp_refusal . r body )
                ? > ( string_len said ) 0 { ( string_push_str why `: ` ) ( string_append why said ) } {}
                ? | last ! ( __retryable status ) { ^ @ OtelSent { records why } } {}
                = pause ( otlp_retry_after_ms r )
            }
            F e → {
                = why ( string_from ( http_client_err_name e ) )
                ?? e {
                    HcInvalidUrl → { ^ @ OtelSent { records why } }
                    HcTooLarge → { ^ @ OtelSent { records why } }
                    _ → {}
                }
            }
        }
        ? last { ^ @ OtelSent { records why } } {}
        ? == pause 0 { = pause ( otlp_backoff_ms attempt ) } {}
        = attempt + attempt 1
        // Not worth waiting for an attempt that would come too late.
        ? >= + ( monotonic_ms ) pause ( until ) { ^ @ OtelSent { records why } } {}
        ? ! ( wait pause ) { = last T } {}
    }
    ^ @ OtelSent { records why }
}
