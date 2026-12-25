#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""OTLP over gRPC, to servers of the official gRPC runtime for Python and to an
unmodified Collector.

    python -m pip install -r requirements.txt
    python test_grpc.py [Class[.test]]

NURL_SAN=1 runs the same cases under ASan/UBSan.
"""
from concurrent import futures
import random
import socket
import threading
import time
import unittest

from google.protobuf import any_pb2, duration_pb2
from google.rpc import error_details_pb2, status_pb2
import grpc
from opentelemetry.proto.collector.logs.v1 import logs_service_pb2 as logs
from opentelemetry.proto.collector.metrics.v1 import metrics_service_pb2 as metrics
from opentelemetry.proto.collector.trace.v1 import trace_service_pb2 as traces

import test_logs
import test_metrics
import test_otel
from test_otel import Backend

GRPC = {"OTEL_EXPORTER_OTLP_PROTOCOL": "grpc"}
ONLY_LOGS = {"OTEL_TRACES_EXPORTER": "none", "OTEL_METRICS_EXPORTER": "none"}
SERVICES = {
    "opentelemetry.proto.collector.trace.v1.TraceService": traces.ExportTraceServiceResponse,
    "opentelemetry.proto.collector.metrics.v1.MetricsService": metrics.ExportMetricsServiceResponse,
    "opentelemetry.proto.collector.logs.v1.LogsService": logs.ExportLogsServiceResponse}


def refusal(code, retry_after=None, message="not now"):
    """A gRPC status, with a RetryInfo in it where `retry_after` says so."""
    details = []
    if retry_after is not None:
        info = error_details_pb2.RetryInfo(retry_delay=duration_pb2.Duration(
            seconds=int(retry_after), nanos=int(retry_after % 1 * 1e9)))
        for m in error_details_pb2.ErrorInfo(reason="another detail"), info:
            packed = any_pb2.Any()
            packed.Pack(m)
            details.append(packed)
    return code, status_pb2.Status(code=code.value[0], message=message, details=details).SerializeToString(), message


class GrpcBackend:
    """An OTLP/gRPC receiver. `answers`: for each request in turn, the last one
    again and again: a response message, a refusal, or a number of seconds to
    say nothing."""

    def __init__(self, answers=(None,), tls=None, port=0, options=()):
        self.answers, self.requests, self.lock = list(answers), [], threading.Lock()
        self.gone = threading.Event()
        self.server = grpc.server(futures.ThreadPoolExecutor(8), options=options)
        for name, response in SERVICES.items():
            self.server.add_generic_rpc_handlers((grpc.method_handlers_generic_handler(name, {
                "Export": grpc.unary_unary_rpc_method_handler(self.handler(name, response))}),))
        if tls:
            keys = ((tls / "server.key").read_bytes(), (tls / "server.pem").read_bytes())
            self.port = self.server.add_secure_port(f"localhost:{port}", grpc.ssl_server_credentials((keys,)))
        else:
            self.port = self.server.add_insecure_port(f"127.0.0.1:{port}")
        self.server.start()
        self.url = f"{'https' if tls else 'http'}://localhost:{self.port}"

    def handler(self, name, response):
        def export(request, context):
            with self.lock:
                self.requests.append((time.monotonic(), name, dict(context.invocation_metadata()), request))
                a = self.answers.pop(0) if len(self.answers) > 1 else self.answers[0]
            if isinstance(a, (int, float)):
                self.gone.wait(a)
                a = None
            if isinstance(a, tuple):
                code, details, message = a
                context.set_trailing_metadata((("grpc-status-details-bin", details),))
                context.abort(code, message)
            return (a or response()).SerializeToString()
        return export

    def of(self, kind, request):
        return [request.FromString(body) for _, name, _, body in self.requests if kind in name]

    def close(self):
        self.gone.set()
        self.server.stop(0).wait()

    def __enter__(self):
        return self

    def __exit__(self, *exc):
        self.close()


class OverGrpc(test_logs.Recorded):
    test_every_field = test_off = test_without_traces = test_limits = test_many_at_once = test_a_backend_in_trouble = None
    test_through_a_collector = None

    def spans_of(self, backend):
        return [s for m in backend.of("TraceService", traces.ExportTraceServiceRequest) for r in m.resource_spans
                for ss in r.scope_spans for s in ss.spans]

    def records_of(self, backend):
        return [((sl.scope.name, sl.scope.version), r) for m in backend.of("LogsService", logs.ExportLogsServiceRequest)
                for rl in m.resource_logs for sl in rl.scope_logs for r in sl.log_records]

    def test_every_signal(self):
        tls = test_otel.certificate(self.dir / "tls-grpc")
        script = test_metrics.Script(random.Random(test_metrics.SEED), rounds=1, measurements=300)
        path = self.dir / "script.txt"
        path.write_text(script.text())
        for secure in None, tls:
            for compression in "none", "gzip":
                with self.subTest(tls=bool(secure), compression=compression), GrpcBackend(tls=secure) as b:
                    env = {"SSL_CERT_FILE": str(tls / "ca.pem"), "OTEL_EXPORTER_OTLP_COMPRESSION": compression,
                           "OTEL_EXPORTER_OTLP_HEADERS": "Api-Key=s3cret", **GRPC}
                    p = self.run_program("logs", url=b.url, **env)
                    self.assertEqual(p.stderr, test_logs.SAID)
                    work, = self.spans_of(b)
                    self.check_kinds(self.records_of(b), work)
                    self.run_program("metrics", path, url=b.url, **env)
                    got = test_metrics.points(b.of("MetricsService", metrics.ExportMetricsServiceRequest)[:1])
                    want = test_metrics.Official()
                    for s in script.steps[:-1]:
                        getattr(want, s[0])(*s[1:])
                    self.assertEqual(set(got), set(want.collect()))
                    for _, _, headers, _ in b.requests:
                        self.assertEqual(headers["api-key"], "s3cret")
                        self.assertTrue(headers["user-agent"].startswith("OTel-OTLP-Exporter-NURL/"), headers)

    def test_addresses(self):
        """Without a scheme it is TLS, unless that is said to be too much."""
        with GrpcBackend() as b:
            p = self.run_program("logs", url=f"localhost:{b.port}", OTEL_EXPORTER_OTLP_INSECURE="true", **GRPC)
            self.assertEqual((len(self.records_of(b)), p.stderr), (6, test_logs.SAID))
            b.requests.clear()
            p = self.run_program("logs", url=f"localhost:{b.port}", OTEL_EXPORTER_OTLP_TIMEOUT="500", **GRPC)
            self.assertEqual(b.requests, [])
            self.assertIn("6 log records not delivered: UNAVAILABLE: the TLS handshake failed", p.stderr)

    def test_one_connection_until_it_breaks(self):
        """Batches share a connection; one the server closed meanwhile costs
        no wait and loses nothing."""
        ages = [("grpc.max_connection_age_ms", 100), ("grpc.max_connection_age_grace_ms", 100)]
        self.program("logs")
        with GrpcBackend([0.02], options=ages) as b:
            began = time.monotonic()
            p = self.run_program("logs", "2000", url=b.url, OTEL_BLRP_MAX_EXPORT_BATCH_SIZE="50", OTEL_BLRP_MAX_QUEUE_SIZE="4000",
                                 **GRPC, **ONLY_LOGS)
            self.assertEqual((len({r.body.string_value for _, r in self.records_of(b)}), p.stdout), (2000, "0\n"))
            self.assertLess(time.monotonic() - began, 3 * test_otel.SLOW)
        with GrpcBackend() as b:
            p = self.run_program("logs", "2000", url=b.url, OTEL_BLRP_MAX_EXPORT_BATCH_SIZE="50", OTEL_BLRP_MAX_QUEUE_SIZE="4000",
                                 **GRPC, **ONLY_LOGS)
            self.assertEqual((len(self.records_of(b)), p.stdout), (2000, "0\n"))
            self.assertGreaterEqual(len(b.requests), 40)

    def test_retries(self):
        code = grpc.StatusCode
        for answers, tries, wait in (
                ([refusal(code.UNAVAILABLE), None], 2, (0.4, 3)), ([refusal(code.UNAVAILABLE, 0.2), None], 2, (0.15, 1)),
                ([refusal(code.ABORTED), None], 2, (0.4, 3)), ([refusal(code.RESOURCE_EXHAUSTED, 0.3), None], 2, (0.25, 1.2)),
                ([refusal(code.RESOURCE_EXHAUSTED)], 1, None), ([refusal(code.INVALID_ARGUMENT)], 1, None),
                ([refusal(code.UNAUTHENTICATED)], 1, None), ([refusal(code.INTERNAL, 0.1)], 1, None)):
            with self.subTest(answers=str(answers[0][0])), GrpcBackend(answers) as b:
                p = self.run_program("logs", url=b.url, **GRPC, **ONLY_LOGS)
                self.assertEqual(len(b.requests), tries, p.stderr)
                if tries > 1:
                    self.assertEqual(p.stderr, test_logs.SAID)
                    self.assertEqual(b.requests[0][3], b.requests[1][3])
                    low, high = wait
                    self.assertTrue(low <= b.requests[1][0] - b.requests[0][0] <= high * test_otel.SLOW)
                else:
                    self.assertIn(f"6 log records not delivered: {answers[0][0].name}: not now", p.stderr)

    def test_partial_success(self):
        answer = logs.ExportLogsServiceResponse()
        answer.partial_success.rejected_log_records = 2
        answer.partial_success.error_message = "too old"
        with GrpcBackend([answer]) as b:
            p = self.run_program("logs", url=b.url, **GRPC, **ONLY_LOGS)
            self.assertIn("2 log records not delivered: too old", p.stderr)
            self.assertEqual(len(b.requests), 1)

    def test_backends_in_trouble(self):
        """Refused, silent before and after the connection, or no gRPC at all:
        the program ends in its time, and says what was lost."""
        self.program("logs")
        with socket.socket() as mute, socket.socket() as taken:
            mute.bind(("127.0.0.1", 0))
            mute.listen()
            taken.bind(("127.0.0.1", 0))
            with GrpcBackend([60]) as slow, Backend() as http:
                for what, url, why in (("refused", f"http://127.0.0.1:{taken.getsockname()[1]}", "UNAVAILABLE: no connection"),
                                       ("mute", f"http://127.0.0.1:{mute.getsockname()[1]}", ""), ("slow", slow.url, "DEADLINE_EXCEEDED"),
                                       ("HTTP/1.1", http.url, ""), ("nonsense", "http://", "INVALID_ARGUMENT")):
                    with self.subTest(what):
                        began = time.monotonic()
                        p = self.run_program("logs", url=url, OTEL_EXPORTER_OTLP_TIMEOUT="1000", **GRPC, **ONLY_LOGS)
                        self.assertLess(time.monotonic() - began, 3 * test_otel.SLOW)
                        self.assertIn(f"6 log records not delivered: {why}", p.stderr)

    @unittest.skipIf(test_otel.COLLECTOR == "none", "no Collector")
    def test_a_collector_takes_it(self):
        with Backend() as sink, self.collector(sink):
            for compression in "none", "gzip":
                sink.requests.clear()
                self.run_program("logs", url=f"http://127.0.0.1:{self.grpc_port}", OTEL_EXPORTER_OTLP_COMPRESSION=compression, **GRPC)
                work, = sink.spans()
                self.check_kinds(test_logs.records(sink), work)


if __name__ == "__main__":
    unittest.main()
