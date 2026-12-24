# otel — OpenTelemetry for NURL

One line, and a program's spans go to any OpenTelemetry backend.

**Status:** traces over OTLP/HTTP protobuf. **Requires:** NURL 0.106.0 or later.

```toml
[dependencies]
otel = "^0.1"
```

```nurl
$ `deps/otel/src/otel.nu`

@ main → i {
    : Otel _otel ( otel_start `checkout` )
    ^ ( run )
}

@ run → i {
    : TraceSpan s ( trace_span `handle order` )
    ( trace_int s `order.items` 3 )
    ^ 0
}
```

`otel_start` turns telemetry on for the whole program: the spans of your
code, and those of the libraries it uses. They go in batches to
`http://localhost:4318`, or where the `OTEL_*` variables say. What is left is
sent when `_otel` goes, or when the program ends another way: `exit`, SIGTERM,
or a panic nobody caught.

## Two halves

**The API is in the standard library** (`stdlib/std/trace.nu`), so a library
writes spans without knowing this package. Where a program does not start it,
a span is one test and nothing else.

**This package is the SDK**: which traces to keep, the queue, the exporter and
the configuration. Only the program chooses it.

## Spans

<!-- doctest-file-prelude
$ `deps/otel/src/otel.nu`
-->

```nurl params="i id"
: TraceSpan s ( trace_span `load user` )        // a child of the current span, and current until its scope ends
( trace_int s `user.id` id )
( trace_str s `cache.name` `users` )
( trace_event s `cache miss` )
( trace_error s `timeout` `the database did not answer` )
```

- A span ends when its scope does, by a `^`, a `\` or a panic too. A panic
  that ends one is recorded in it.
- What a fiber or a thread starts with is its starter's current span
  (`stdlib/std/fiber_local.nu`), so two requests served at once never mix.
- `trace_span_with` takes a `TraceSpec`: kind, scope, parent, links, start time and the
  attributes a sampler sees.
- `trace_async_span` is a span that outlives the code that started it.
- `trace_recording s` says whether it is worth working something out for it.

## HTTP

Requests need nothing of you. Every request a NURL server answers has a span,
and so has every request a client sends, by OpenTelemetry's conventions for
HTTP: `packages/http` and the servers under it, over HTTP/1.1, 2 and 3;
`packages/http-client` and `stdlib/ext/http_pure.nu`. A caller's trace goes on
here, and goes along to whoever is called, in the headers of W3C Trace
Context: ids, flags and tracestate as they came.

A server's span is named after the route, `GET /users/:id`. A handler that
panics is recorded as an error, with the panic in it.

A query string, a body, a user name in a URL and the value of `Authorization`,
`Proxy-Authorization`, `Cookie` and `Set-Cookie` are never recorded. Other
headers are where you name them, before the server starts:

```nurl
$ `stdlib/ext/http_telemetry.nu`

: ~ HttpTelemetry t ( http_telemetry )
( vec_push [String] . t request_headers ( string_from `x-tenant` ) )
= . t trust_callers F       // the world can reach this server: start traces of our own, linked to the callers'
( http_telemetry_set t )
```

For a protocol of your own, take the context from the caller's headers and
hand it on with `stdlib/ext/http_trace.nu`:

```nurl params="( Vec Header ) headers"
$ `stdlib/ext/http_trace.nu`

: TraceSpan _s ( trace_span_from ( http_trace_context headers ) 0 `take a job` TRACE_CONSUMER )
: String out ( http_trace_headers ( trace_current ) )            // for the calls this one makes
```

## Configuration

The standard variables, read by `otel_start`:

| Variable | Default |
|---|---|
| `OTEL_SDK_DISABLED` | `false` |
| `OTEL_SERVICE_NAME`, `OTEL_RESOURCE_ATTRIBUTES` | the name given to `otel_start` |
| `OTEL_TRACES_EXPORTER` | `otlp`; or `none` |
| `OTEL_EXPORTER_OTLP_ENDPOINT`, `…_TRACES_ENDPOINT` | `http://localhost:4318` |
| `OTEL_EXPORTER_OTLP_HEADERS`, `…_TIMEOUT`, `…_COMPRESSION` | none, `10000` ms, `none` (or `gzip`) |
| `OTEL_TRACES_SAMPLER`, `OTEL_TRACES_SAMPLER_ARG` | `parentbased_always_on` |
| `OTEL_BSP_*` | a queue of 2048 spans, batches of 512, every 5 s |
| `OTEL_SPAN_*_LIMIT`, `OTEL_EVENT_*`, `OTEL_LINK_*`, `OTEL_ATTRIBUTE_*` | 128 of each, no limit on length |

A value that cannot be read is reported on standard error and left at its
default. The same in code:

```nurl
: ~ OtelConfig c ( otel_config `checkout` )        // what the environment says
= . c sampler @ OtelSampler { OtelRatio }
= . c sample_ratio 0.1
: Otel otel ( otel_start_with c )
: b sent ( otel_flush otel 2000 )                  // send what there is now, within 2 s
```

`https` endpoints are checked against the system's certificates, or the file
`SSL_CERT_FILE` names.

## What it costs, and what it never does

Recording never waits for a backend. A span goes into a queue of bounded
length and size, and one thread sends what is there. When the queue is full,
the span is dropped and counted (`otel_dropped`). A backend that is down,
hangs, answers slowly or answers nonsense costs that thread a batch, never the
program: retries follow the OTLP rules, with every wait inside the batch's
time.

What a backend answers is logged once a minute at most, as one short line,
without the keys it was sent in `OTEL_EXPORTER_OTLP_HEADERS`.

It records what you give it, what is said above of HTTP requests, and about
the process its name, number, host, container and Kubernetes pod. Not its
arguments, not its environment.

What is implemented of the specification, feature by feature:
[COMPLIANCE.md](COMPLIANCE.md).

## Tests

```bash
python3 -m pip install -r tests/requirements.txt
```

```bash
python3 tests/test_otel.py
```

```bash
python3 tests/test_http.py
```

```bash
python3 tests/test_cost.py
```

They decode what the package sends with OpenTelemetry's own protobuf bindings
and compare it field by field, send it through an unmodified Collector, and
put it before backends that refuse, hang, drip and lie. `test_http.py` runs one
trace through a NURL service between services that use the official SDK for
Python, thousands of requests at once. The last one counts
the instructions and the allocations of a span. `NURL` names the compiler to
test with; without it that is the checkout's, or the one installed.
