// otel/otlp_send.nu — one batch, tried until a backend has it or its time is
// up, by the rules every OTLP protocol shares
// (opentelemetry.io/docs/specs/otlp/#retryable-response-codes).
//
// Everything a send does fits in the batch's time: the connection, every
// attempt and every wait between two. A backend that refuses connections,
// hangs, answers slowly, asks for patience or answers nonsense costs the
// exporting thread that time, and the batch. It never costs the program.

$ `stdlib/core/mem.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/random.nu`
$ `stdlib/std/time.nu`

: i OTLP_MAX_REQUEST 67108864
: i OTLP_MAX_RESPONSE 4194304

@ otlp_user_agent → String { ^ ( string_concat ( string_from `OTel-OTLP-Exporter-NURL/` ) ( string_from ( pkg_version ) ) ) }

// What became of a batch: how many of its records the backend did not keep,
// and why, where it said or we know.
: OtelSent { i lost String why }

// `pause_ms`: how long the backend asked to be left alone, 0 where it did not
// say.
: OtlpLater { String why i pause_ms }

// What came of one attempt.
: | OtlpTry { OtlpAnswered OtelSent OtlpRefused String OtlpAgain OtlpLater }

// The wait before attempt `n` + 1: 1 s, 2 s, 4 s, at most 5 s, each made
// longer or shorter by up to a half, so that programs a backend dropped
// together do not come back together.
@ otlp_backoff_ms i n → i {
    : i base ? < n 3 << 1000 n 5000
    ^ + / base 2 % & ( rand_id64 ) 1073741823 + base 1
}

// `once` tries, with so many ms to do it in. `until` says how long there is,
// on the monotonic clock in ms: less than it did once the program is ending.
// `wait` sleeps so many of them; F when the program will be gone before, and
// then one more attempt is all there is.
@ otlp_send i records ( @ OtlpTry i ) once ( @ i ) until ( @ b i ) wait → OtelSent {
    : ~ i attempt 0
    : ~ b last F
    : ~ String why ( string_from `no answer in time` )
    ~ T {
        : i left - ( until ) ( monotonic_ms )
        ? <= left 0 { ^ @ OtelSent { records why } } {}
        : ~ i pause 0
        ?? ( once left ) {
            OtlpAnswered sent → { ^ ( mem_dup sent ) }
            OtlpRefused said → { ^ @ OtelSent { records ( string_clone said ) } }
            OtlpAgain later → {
                = why ( string_clone . later why )
                = pause . later pause_ms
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
