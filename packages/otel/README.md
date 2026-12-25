# otel — OpenTelemetry for NURL

One line, and a program's traces, metrics and logs go to any OpenTelemetry
backend.

**Status:** traces, metrics and logs over OTLP/HTTP (protobuf and JSON) and
OTLP/gRPC; metrics for Prometheus. **Requires:** NURL 0.106.0 or later.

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

`otel_start` turns telemetry on for the whole program: the spans, the numbers and
the log lines of your code, and those of the libraries it uses. They go in batches to
`http://localhost:4318`, or where the `OTEL_*` variables say. What is left is
sent when `_otel` goes, or when the program ends another way: `exit`, SIGTERM,
or a panic nobody caught.

## Two halves

**The API is in the standard library** (`stdlib/std/trace.nu`,
`stdlib/std/metric.nu`, `stdlib/std/log.nu`), so a library writes spans and measures without knowing
this package. Where a program does not start it, a span or a measurement is one
test and nothing else.

**This package is the SDK**: which traces to keep, how numbers are kept, the
queue, the exporters and the configuration. Only the program chooses it.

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

## Metrics

```nurl
$ `deps/otel/src/otel.nu`
$ `stdlib/std/metric.nu`

@ make_orders → Metric { ^ ( metric_counter 0 `shop.orders` `{order}` `Orders taken` ) }

: Metric g_orders ( make_orders )

@ order_taken s country → v {
    : ~ OtelAttrs a ( otel_attrs )
    ( otel_attr_str a `shop.country` country )
    ( metric_add_with g_orders 1 a )
}
```

- `metric_counter`, `metric_up_down`, `metric_gauge` and `metric_histogram`;
  `metric_observe_counter` and its like ask a function of yours each time the
  numbers are collected.
- Any thread or fiber measures at any time, without a lock.
- Each different set of attributes is a series, kept until the program ends:
  give a route, not a path. Past 2000 series the rest are counted together, as
  `otel.metric.overflow`.
- `metric_bind` looks attributes up once, for a series measured a thousand
  times.

A view keeps an instrument, a library's too, the way you want it: by another
name, with fewer attributes, in other buckets, or not at all.

```nurl
: ~ OtelConfig c ( otel_config `checkout` )
: ~ OtelView v ( otel_view `http.client.*` )
= . v keep @ OtelKeep { OtelKeepNot }
( vec_push [OtelView] . c views v )
: Otel _otel ( otel_start_with c )
```

**For Prometheus** the same numbers are text, with this package or without it:

```nurl params="Router r"
$ `stdlib/ext/http_router.nu`
$ `stdlib/ext/prometheus.nu`

( prometheus_start )
( router_get r `/metrics` \ HttpRequest req Params p → HttpResponse { ^ ( prometheus_handler req ) } )
```

## Logs

What `stdlib/std/log.nu` writes goes to the backend too, with the trace and the
span it was said in, so a backend shows a request's lines beside its spans. On
standard error every line stays as it is, and `log_set_level` holds for both.

A record with more in it than a line has:

```nurl params="i free"
$ `stdlib/std/log_record.nu`

: ~ LogRecord r ( log_record LOG_WARN `the disk fills up` )
( otel_attr_int . r attrs `disk.free` free )
= . r event ( string_from `disk.low` )
( log_emit r )
```

What your program logs is sent as it is: a secret in a line is a secret in the
backend. `OTEL_LOGS_EXPORTER=none` keeps the lines at home.

## HTTP

Requests need nothing of you. Every request a NURL server answers has a span,
and so has every request a client sends, by OpenTelemetry's conventions for
HTTP: `packages/http` and the servers under it, over HTTP/1.1, 2 and 3;
`packages/http-client` and `stdlib/ext/http_pure.nu`. A caller's trace goes on
here, and goes along to whoever is called, in the headers of W3C Trace
Context: ids, flags and tracestate as they came.

A server's span is named after the route, `GET /users/:id`. A handler that
panics is recorded as an error, with the panic in it.

How long they take is measured too: `http.server.request.duration` by method,
route, status, scheme and protocol, `http.client.request.duration` by method,
server, status, protocol and error.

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

## gRPC

Calls of `packages/gRPC`, a client's and a server's, have a span and a duration
too, by the conventions for gRPC, and take the trace along in their metadata. A
server says where the work for a call is done, so that the spans made there are
under the call's:

```nurl params="GrpcServer server GrpcServerEvent event"
$ `deps/grpc/src/grpc.nu`

: RpcServing _s ( grpc_server_enter server . event stream_id )
```

## Baggage

Names and values for every service a request passes, `stdlib/std/baggage.nu`:

```nurl
$ `stdlib/std/baggage.nu`

: BaggageScope _b ( baggage_enter ( baggage_set ( baggage_current ) `shop.tenant` `acme` ) )
```

It is in no span, metric or log record unless you write it there. Everybody on
the way reads it: keep secrets out of it. `trust_callers F` keeps a stranger's
baggage out as it does his trace, and `OTEL_PROPAGATORS` says what goes to other
services at all.

## A protocol of your own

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
| `OTEL_TRACES_EXPORTER`, `OTEL_METRICS_EXPORTER`, `OTEL_LOGS_EXPORTER` | `otlp`; or `none` |
| `OTEL_EXPORTER_OTLP_PROTOCOL`, `…_TRACES_PROTOCOL` and so on | `http/protobuf`; or `http/json`, `grpc` |
| `OTEL_EXPORTER_OTLP_ENDPOINT`, `…_TRACES_ENDPOINT` and so on | `http://localhost:4318`, for gRPC `http://localhost:4317` |
| `OTEL_EXPORTER_OTLP_INSECURE` | `false`: a gRPC address without a scheme means TLS |
| `OTEL_PROPAGATORS` | `tracecontext,baggage`; or one of them, or `none` |
| `OTEL_EXPORTER_OTLP_HEADERS`, `…_TIMEOUT`, `…_COMPRESSION` | none, `10000` ms, `none` (or `gzip`) |
| `OTEL_TRACES_SAMPLER`, `OTEL_TRACES_SAMPLER_ARG` | `parentbased_always_on` |
| `OTEL_BSP_*`, `OTEL_BLRP_*` | a queue of 2048 spans and one of 2048 log records, batches of 512, every 5 s and every 1 s |
| `OTEL_METRIC_EXPORT_INTERVAL`, `…_TIMEOUT`, `…_MAX_BATCH_SIZE` | every 60 s, `30000` ms, all points in one request |
| `OTEL_EXPORTER_OTLP_METRICS_TEMPORALITY_PREFERENCE` | `cumulative`; or `delta`, `lowmemory` |
| `OTEL_EXPORTER_OTLP_METRICS_DEFAULT_HISTOGRAM_AGGREGATION` | `explicit_bucket_histogram`; or `base2_exponential_bucket_histogram` |
| `OTEL_SPAN_*_LIMIT`, `OTEL_EVENT_*`, `OTEL_LINK_*`, `OTEL_LOGRECORD_*`, `OTEL_ATTRIBUTE_*` | 128 of each, no limit on length |

A value that cannot be read is reported on standard error and left at its
default. The same in code:

```nurl
: ~ OtelConfig c ( otel_config `checkout` )        // what the environment says
= . c sampler @ OtelSampler { OtelRatio }
= . c sample_ratio 0.1
: Otel otel ( otel_start_with c )
: b sent ( otel_flush otel 2000 )                  // send what there is now, within 2 s
```

`= . c sampler ( otel_own_sampler \ TraceSampleAsk a → TraceSampleAnswer { … } )`
asks a function of yours about every span, on the thread that begins it.

`https` endpoints are checked against the system's certificates, or the file
`SSL_CERT_FILE` names.

## What it costs, and what it never does

Recording never waits for a backend. A span or a log record goes into a queue of
bounded length and size, and one thread sends what is there. When the queue is
full, it is dropped and counted (`otel_dropped`). A backend that is down,
hangs, answers slowly or answers nonsense costs that thread a batch, never the
program: retries follow the OTLP rules, with every wait inside the batch's
time. Numbers are kept in place, series by series, and sent from there: how
often one is measured costs no memory.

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
python3 tests/test_metrics.py
```

```bash
python3 tests/test_logs.py
```

```bash
python3 tests/test_json.py
```

```bash
python3 tests/test_grpc.py
```

```bash
python3 tests/test_rpc.py
```

```bash
python3 tests/test_soak.py
```

```bash
python3 tests/test_cost.py
```

They decode what the package sends with OpenTelemetry's own protobuf bindings
and compare it field by field, send it through an unmodified Collector, and
put it before backends that refuse, hang, drip and lie. `test_soak.py` tells
thousands of things a second to one that comes and goes, and watches the memory. `test_http.py` runs one
trace through a NURL service between services that use the official SDK for
Python, thousands of requests at once, and `test_rpc.py` does so over gRPC. `test_metrics.py` runs random programs of
measurements here and in that SDK and compares every data point, and reads what
Prometheus gets with Prometheus' own client. The last one counts the
instructions and the allocations of a span, a measurement and a log record. `NURL` names the compiler to
test with; without it that is the checkout's, or the one installed.
