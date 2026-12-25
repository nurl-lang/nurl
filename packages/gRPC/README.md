# gRPC

A native gRPC client and server for NURL over HTTP/2, carrying protobuf
bytes in unary, client-streaming, server-streaming and bidirectional calls.

**Status:** stable. **Requires:** NURL 0.106.0 or later.

## Install

```toml
[dependencies]
grpc = "^0.4"
```

```nurl
$ `deps/grpc/src/grpc.nu`
```

`grpc.nu` imports both halves; `client.nu` or `server.nu` alone give a
smaller API. The repository directory is `packages/gRPC`; the package name
is `grpc`. TCP, TLS, HTTP/2, HPACK, gzip and protobuf come from the
standard library.

## Client

A unary call:

```nurl
$ `deps/grpc/src/client.nu`

@ echo GrpcClient client ( Vec u ) request → !v GrpcError {
    : ( Vec Header ) metadata ( grpc_metadata_new )
    : ~ GrpcCallOptions options ( grpc_call_options )
    = . options timeout_ns 5000000000
    : GrpcUnaryResponse reply \ ( grpc_unary client
        `/example.Echo/Unary` request metadata options )
    // Decode reply.data with stdlib/ext/protobuf.nu and the service schema.
    ^ @ !v GrpcError { T 0 }
}
```

Nothing is released by hand: metadata, replies, messages, statuses, errors
and events are values their owner drops, a `GrpcClient` is a handle whose
last owner (the client binding and every call opened on it) disconnects the
transport it opened, a dropped `GrpcCall` cancels an unfinished call, and a
dropped `GrpcServer` flushes and releases its HTTP/2 state. The `*_free`
functions and `grpc_client_close` remain as optional early releases.

`grpc_client_connect_tls(host, port, verify)` verifies certificates when
`verify` is true and requires ALPN `h2`. `SSL_CERT_FILE` selects a private CA
bundle. `grpc_client_connect_h2c(host, port)` explicitly selects cleartext
HTTP/2 prior knowledge. Each call holds a share of its client, so the
transport stays up until the client and its last call are gone.

For streaming, open a `GrpcCall` with `grpc_call_open(client, path, metadata,
options)`, send borrowed payloads with `grpc_call_send`, and finish the request
side with `grpc_call_half_close`. `grpc_call_receive` returns an owned
`GrpcMessage`: `present = true` includes an actual message, even when its
payload is empty. `present = false` means successful completion. A non-OK
status returns `GrpcError` after any preceding response messages.

Requests and responses may overlap: bidirectional calls can receive before
half-closing. A client and its calls have one owner and one driver; concurrent
calls share HTTP/2 streams, and the application drives their progress. Sending
into a full bounded queue reports `RESOURCE_EXHAUSTED`; receive/pump existing
traffic before retrying. Calls are never retried automatically.

Call options specify the deadline duration in nanoseconds (`0` means no
deadline), send/receive message limits, metadata limit, and `GRPC_IDENTITY` or
`GRPC_GZIP` request compression. Default message size is 4 MiB; default metadata
size is 8 KiB. Limits apply to both compressed and decompressed message bytes.
`grpc_call_cancel` cancels one call; dropping an unfinished call cancels it too.

To connect within a time, or with a user agent of your own, dial:

```nurl
$ `deps/grpc/src/client.nu`

: ~ GrpcDial d ( grpc_dial `localhost` 50051 )
= . d tls T
= . d timeout_ms 2000       // the name lookup, both handshakes and HTTP/2's first frames
: !GrpcClient GrpcError dialed ( grpc_client_dial d )
```

## Server

Use `grpc_server_new(tcp, limits)` on an accepted HTTP/2 connection, then drive
`grpc_server_next` with a mutable `GrpcServer`. `grpc_server_limits()` provides
bounded defaults. Events carry a stream ID and one of:

- `grpc_server_event_open`: method path and application metadata.
- `grpc_server_event_message`: one owned message, independent of DATA framing.
- `grpc_server_event_half_close`: the request sender has finished; metadata
  contains any request trailers.
- `grpc_server_event_cancelled`: cancellation or deadline expiration.
- `grpc_server_event_control`: transport progress; the driver continues.
- `grpc_server_event_closed`: the connection has ended.

Send initial metadata with
`grpc_server_send_metadata`, messages with `grpc_server_send`, and finish with
`grpc_server_finish(server, stream_id, status, trailing_metadata)`. Finishing
queues mandatory status trailers after pending messages; errors may finish
without messages. `grpc_server_flush` advances queued writes without reading.
Application handlers decide method routing, cardinality, authorization and
protobuf schema rules. Stop application work on cancellation, and keep slow
work out of the connection's driver. The server never owns its TCP
connection: let the server go (its drop flushes the HTTP/2 connection), then
close the socket.

For scheduled messages or application work, `grpc_server_next_until(server,
deadline_ns)` uses an absolute monotonic polling deadline and returns a control
event when it expires. This does not cancel RPCs. `grpc_server_deadline(server,
stream_id)` returns the RPC's absolute deadline (`0` means none), and
`grpc_server_is_cancelled` lets work check cancellation or expiry before
continuing. The driver must keep polling to observe peer cancellations.

For TLS listeners use `tcp_listen_tls_with_alpn` with the ALPN list
`h2`. The [test server](tests/fixtures/server.nu) shows all four call
patterns; it accepts one connection, so the sanitizer runs cover its whole
lifecycle.

`grpc_server_limits()` returns: messages up to 4 MiB, a per-call buffer of
4 MiB + 64 KiB, 8 KiB of metadata, 256 concurrent calls, 64 MiB of buffered
data per connection and a 30 s idle bound. The fields of
`GrpcServerLimits` (`max_message`, `max_buffer`, `max_metadata`,
`max_calls`, `max_connection_buffer`, `idle_timeout_ns`) can be changed
before `grpc_server_new`.

## Metadata and errors

Metadata is a `Vec[Header]`. Add printable ASCII with `grpc_metadata_add`, and
binary values with `grpc_metadata_add_binary`; binary names end in `-bin`.
Application binary values are raw, binary-safe Strings. The library handles
padded/unpadded Base64 and comma-joined binary values on the wire. Duplicate
metadata is preserved. Reserved transport keys cannot be injected through
application metadata.

`GrpcError` owns its message (dropped with it). All 17 status
codes are available as `GRPC_*` constants. `GrpcStatus` also carries optional
serialized `google.rpc.Status` details. The library checks that a details code
agrees with `grpc-status`. Status messages use UTF-8 percent encoding; malformed
percent escapes remain readable. Missing status never counts as success.

The library follows the [gRPC HTTP/2 protocol](https://github.com/grpc/grpc/blob/master/doc/PROTOCOL-HTTP2.md)
and [HTTP-to-gRPC fallback status mapping](https://github.com/grpc/grpc/blob/master/doc/http-grpc-status-mapping.md).
It does not generate code from `.proto` files. Use the
[standard protobuf codec](https://github.com/nurl-lang/nurl/blob/main/docs/stdlib/protobuf.md) for service-specific
message readers and writers; the transport accepts any payload serializer.

## Telemetry

In a program that exports telemetry (`packages/otel`) every call has a span and
a duration by OpenTelemetry's conventions for gRPC, and takes the trace and the
baggage along in its metadata. Metadata, messages and a status' text are never
recorded. In a server, one line where the work for a call begins puts that
work under the call's span:

```nurl params="GrpcServer server GrpcServerEvent event"
$ `deps/grpc/src/server.nu`

: RpcServing _s ( grpc_server_enter server . event stream_id )
```

## Limits

- No code generation from `.proto` files; payloads are bytes.
- A client and its calls stay on the thread that created them (the client
  is an `Rc` handle, and the HTTP/2 transport is not synchronised).
- Calls are never retried automatically.
- Request compression is identity or gzip.

## Tests

`nurlpkg test` in this directory runs `tests/wire_test.nu` (framing,
metadata, status and compression). The peer programs in `tests/fixtures/`
are driven by the repository's interoperability suite:

```sh
python -m pip install -r packages/gRPC/tests/requirements.txt
python tools/tests/test_grpc.py
NURL_SAN=1 python tools/tests/test_grpc.py
```

It runs the official gRPC C-core Python runtime against the NURL client and
server in both directions, plus an independent HTTP/2 peer for malformed
and fragmented messages; `NURL_SAN=1` builds the NURL side with ASan, UBSan
and leak detection.

`python tools/tests/test_grpc_registry.py --toolchain /path/to/installed/nurl --full-interop`
installs the published `grpc` 0.1.0 (the version the script pins, with its
NURL 0.65.0 minimum) from the registry into a fresh directory with an
installed toolchain, verifies the installed archive, runs `nurlpkg test`
there and the interoperability calls against grpcio.
