// otel/out.nu — one signal's way to its backend: requests are sent one after
// another, what does not arrive is counted, and said now and then.

$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/log.nu`
$ `stdlib/std/otel_scope.nu`
$ `stdlib/std/time.nu`
$ `config.nu`
$ `otlp.nu`
$ `otlp_http.nu`
$ `resource.nu`
$ `worker.nu`

// `what`: the signal's records, in words. `timeout_ms`: one request, every
// retry included.
: OtelOut { s what OtlpHttp to i timeout_ms ( Vec u ) resource Atomic lost Atomic told }

@ otel_out_new s what OtlpTarget to i timeout_ms OtelConfig c → OtelOut {
    ^ @ OtelOut {
        what
        ( otlp_http_new ( mem_dup to ) )
        ? < timeout_ms . to timeout_ms timeout_ms . to timeout_ms
        ( otlp_resource_bytes ( otel_resource . c resource ) )
        ( atomic_new 0 ) ( atomic_new 0 )
    }
}

@ otel_out_count_lost OtelOut o i n → v { : i _n ( atomic_add . o lost n ) }

// The scopes as the messages that name them, by number.
@ otel_scope_messages → ( Vec ( Vec u ) ) {
    : ( Vec ( Vec u ) ) out ( vec_new [( Vec u )] )
    : ( Vec OtelScope ) known ( otel_scopes )
    ~ scope known { ( vec_push [( Vec u )] out ( otlp_scope_bytes scope ) ) }
    ^ out
}

// One request with `records` records in it, in pieces. T: the backend has all
// of them.
@ otel_out_send OtelOut o OtelWorker w ( Vec ( Slice u ) ) request i records → b {
    : i until + ( monotonic_ms ) . o timeout_ms
    : OtelSent sent ( otlp_http_send . o to request records \ → i { ^ ( otel_worker_deadline w until ) } \ i pause → b { ^ ( otel_worker_wait w pause ) } )
    ? > . sent lost 0 { ( otel_out_count_lost o . sent lost ) } {}
    ? | > . sent lost 0 > ( string_len . sent why ) 0 { ( __report o sent ) } {}
    ^ == . sent lost 0
}

// The backend's troubles, once a minute at most: a line for each request would
// be a second problem.
@ __report OtelOut o OtelSent sent → v {
    : i now ( monotonic_ms )
    : i last ( atomic_load . o told )
    ? & != last 0 < - now last 60000 { ^ } {}
    ? ! ( atomic_cas . o told last now ) { ^ } {}
    : String n ( string_new )
    ( string_push_int n . sent lost )
    ( log_warnf3 `otel: {} {} not delivered: {}` ( string_data n ) . o what ( string_data ( otlp_words . sent why . . . o to to headers ) ) )
}
