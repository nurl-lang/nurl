// otel/sampler.nu — which traces are recorded.
//
// The decision is one comparison: the last 56 bits of the trace id, which
// are random, against a threshold (W3C Trace Context level 2, and
// OpenTelemetry's consistent probability sampling). Every service that keeps
// a share decides on the same bits, so a service that keeps a tenth keeps
// traces that one keeping half has too.

$ `stdlib/std/arc.nu`
$ `stdlib/std/span_data.nu`
$ `config.nu`

// The threshold that keeps the share `ratio`, 0 to 1.
@ otel_sample_threshold f ratio → i {
    ? >= ratio 1.0 { ^ TRACE_SAMPLE_ALL } {}
    ? <= ratio 0.0 { ^ TRACE_SAMPLE_NONE } {}
    ^ - TRACE_SAMPLE_NONE # i * ratio 72057594037927936.0
}

// A sampler of the program's own, asked for every span, by any thread:
//   = . c sampler ( otel_own_sampler \ TraceSampleAsk a → TraceSampleAnswer { … } )
@ otel_own_sampler ( @ TraceSampleAnswer TraceSampleAsk ) ask → OtelSampler {
    ^ @ OtelSampler { OtelOwnSampler ( arc_new [( @ TraceSampleAnswer TraceSampleAsk )] ask ) }
}

@ __root_threshold OtelConfig c → i {
    ^ ?? . c sampler {
        OtelAlwaysOn → TRACE_SAMPLE_ALL
        OtelAlwaysOff → TRACE_SAMPLE_NONE
        OtelRatio → ( otel_sample_threshold . c sample_ratio )
        OtelOwnSampler _ → TRACE_SAMPLE_NONE
    }
}

// `limits` and the five cases a parent makes: none; another service's,
// sampled or not; a span of this program, sampled or not. `ended` is told of
// every recorded span.
@ otel_trace_sdk OtelConfig c ( @ v inout TraceSpanData ) ended → TraceSdk {
    : i root ( __root_threshold c )
    : i sampled ? . c parent_based TRACE_SAMPLE_ALL root
    : i unsampled ? . c parent_based TRACE_SAMPLE_NONE root
    ^ @ TraceSdk {
        root sampled unsampled sampled unsampled
        ?? . c sampler { OtelOwnSampler ask → @ ?( Arc ( @ TraceSampleAnswer TraceSampleAsk ) ) { T ( mem_dup ask ) } _ → @ ?( Arc ( @ TraceSampleAnswer TraceSampleAsk ) ) { F } }
        . c span_limits
        @ ?( Arc ( @ v TraceSpanRef SpanContext ) ) { F }
        ( arc_new [( @ v inout TraceSpanData )] ended )
    }
}
