#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""Traces through gRPC: a NURL service (fixtures/rpc.nu) between services that
use the official gRPC runtime and OpenTelemetry's own SDK for Python.

    python -m pip install -r requirements.txt
    python test_rpc.py [Class[.test]]

NURL_SAN=1 runs the same cases under ASan/UBSan.
"""
from concurrent import futures
from contextlib import contextmanager
import socket
import subprocess
import time
import unittest

import grpc
from opentelemetry import baggage, trace as otel
from opentelemetry.baggage.propagation import W3CBaggagePropagator
from opentelemetry.exporter.otlp.proto.http.trace_exporter import OTLPSpanExporter
from opentelemetry.propagators.composite import CompositePropagator
from opentelemetry.sdk.resources import Resource
from opentelemetry.sdk.trace import TracerProvider
from opentelemetry.sdk.trace.export import SimpleSpanProcessor
from opentelemetry.trace.propagation.tracecontext import TraceContextTextMapPropagator

import test_otel
from test_otel import Backend, attrs

SERVER, CLIENT = 2, 3
HEADERS = CompositePropagator([TraceContextTextMapPropagator(), W3CBaggagePropagator()])
same = lambda b: b


class RpcTest(test_otel.OtelTest):
    @contextmanager
    def between(self, backend, flags="", **env):
        """A NURL service with a Python one behind it: a channel to it."""
        self.heard = []
        tracer = TracerProvider(resource=Resource.create({"service.name": "python"}))
        tracer.add_span_processor(SimpleSpanProcessor(OTLPSpanExporter(backend.url + "/v1/traces")))
        self.tracer = tracer.get_tracer("python")

        def answer(request, context):
            headers = dict(context.invocation_metadata())
            self.heard.append(headers)
            with self.tracer.start_as_current_span("last", HEADERS.extract(headers), kind=otel.SpanKind.SERVER):
                return b"last"

        last = grpc.server(futures.ThreadPoolExecutor(4))
        last.add_generic_rpc_handlers((grpc.method_handlers_generic_handler(
            "python.Last", {"Answer": grpc.unary_unary_rpc_method_handler(answer)}),))
        self.last = last.add_insecure_port("127.0.0.1:0")
        last.start()
        with socket.socket() as s:
            s.bind(("127.0.0.1", 0))
            self.port = s.getsockname()[1]
        p = subprocess.Popen([self.program("rpc"), str(self.port), str(self.last), flags], stderr=subprocess.PIPE, text=True,
                             env=self.environment(backend.url, **{"OTEL_BSP_SCHEDULE_DELAY": "100", **env}))
        try:
            with grpc.insecure_channel(f"127.0.0.1:{self.port}") as channel:
                grpc.channel_ready_future(channel).result(20 * test_otel.SLOW)
                yield channel
        finally:
            p.terminate()
            said = p.communicate(timeout=30 * test_otel.SLOW)[1]
            last.stop(0).wait()
        self.assertEqual(said, "")

    @staticmethod
    def ask(channel, method="Ask", **headers):
        return channel.unary_unary(f"/nurl.Middle/{method}", same, same)(b"?", metadata=tuple(headers.items()), timeout=20)

    def test_nurl_between_two_pythons(self):
        with Backend() as b:
            with self.between(b) as channel:
                headers = {}
                with self.tracer.start_as_current_span("first", kind=otel.SpanKind.CLIENT) as first:
                    HEADERS.inject(headers, baggage.set_baggage("shop.tenant", "ac me"))
                    said = self.ask(channel, **headers, tracestate="vendor=1,other=x")
                self.assertEqual(said, b"shop.tenant=ac%20me\nlast")
            spans = {(s.name, s.kind): s for s in b.spans()}
            self.assertEqual(set(spans), {("first", CLIENT), ("nurl.Middle/Ask", SERVER), ("think", 1), ("python.Last/Answer", CLIENT),
                                          ("last", SERVER)})
            above = b""
            for name, kind in (("first", CLIENT), ("nurl.Middle/Ask", SERVER), ("think", 1), ("python.Last/Answer", CLIENT), ("last", SERVER)):
                s = spans[name, kind]
                self.assertEqual((s.trace_id, s.parent_span_id), (first.context.trace_id.to_bytes(16, "big"), above), name)
                self.assertEqual(s.status.code, 0)
                above = s.span_id
            heard, = self.heard
            self.assertEqual((heard["tracestate"], heard["baggage"]), ("vendor=1,other=x", "shop.tenant=ac%20me"))
            self.assertEqual(attrs(spans["nurl.Middle/Ask", SERVER].attributes) | {"network.peer.port": 0}, {
                "rpc.system.name": "grpc", "rpc.method": "nurl.Middle/Ask", "rpc.status_code": "OK",
                "client.address": "127.0.0.1", "network.peer.address": "127.0.0.1", "network.peer.port": 0})
            self.assertEqual(attrs(spans["python.Last/Answer", CLIENT].attributes), {
                "rpc.system.name": "grpc", "rpc.method": "python.Last/Answer", "rpc.status_code": "OK",
                "server.address": "127.0.0.1", "server.port": self.last})

    def test_errors_and_durations(self):
        with Backend() as b:
            with self.between(b) as channel:
                self.ask(channel)
                for method in "Fail", "Refuse", "NoSuch1", "NoSuch2":
                    with self.assertRaises(grpc.RpcError):
                        self.ask(channel, method)
            found = sorted((s.name, attrs(s.attributes)["rpc.method"], attrs(s.attributes).get("rpc.method_original"),
                            attrs(s.attributes)["rpc.status_code"], attrs(s.attributes).get("error.type"), s.status.code)
                           for s in b.spans() if s.kind == SERVER and s.name != "last")
            self.assertEqual(found, [
                ("grpc", "_OTHER", "nurl.Middle/NoSuch1", "UNIMPLEMENTED", "UNIMPLEMENTED", 2),
                ("grpc", "_OTHER", "nurl.Middle/NoSuch2", "UNIMPLEMENTED", "UNIMPLEMENTED", 2),
                ("nurl.Middle/Ask", "nurl.Middle/Ask", None, "OK", None, 0),
                ("nurl.Middle/Fail", "nurl.Middle/Fail", None, "INTERNAL", "INTERNAL", 2),
                # (To a server that is the client's error.)
                ("nurl.Middle/Refuse", "nurl.Middle/Refuse", None, "NOT_FOUND", None, 0)])
            self.assertNotIn(b"s3cret", b"".join(body for _, _, _, body in b.requests))
            points = {}
            for m in (metric for r in b.metrics() for rm in r.resource_metrics for sm in rm.scope_metrics for metric in sm.metrics):
                self.assertEqual(m.unit, "s")
                for p in m.histogram.data_points:
                    a = attrs(p.attributes)
                    self.assertEqual((a.pop("rpc.system.name"), len(p.explicit_bounds)), ("grpc", 41))
                    points[(m.name, *sorted(a.items()))] = p.count
            method, status, error = (lambda k: (lambda v: (k, v)))("rpc.method"), lambda v: ("rpc.status_code", v), lambda v: ("error.type", v)
            self.assertEqual(points, {
                ("rpc.server.call.duration", method("nurl.Middle/Ask"), status("OK")): 1,
                ("rpc.server.call.duration", error("INTERNAL"), method("nurl.Middle/Fail"), status("INTERNAL")): 1,
                ("rpc.server.call.duration", method("nurl.Middle/Refuse"), status("NOT_FOUND")): 1,
                ("rpc.server.call.duration", error("UNIMPLEMENTED"), method("_OTHER"), status("UNIMPLEMENTED")): 2,
                ("rpc.client.call.duration", method("python.Last/Answer"), status("OK"), ("server.address", "127.0.0.1"),
                 ("server.port", self.last)): 1})

    def test_kept_out(self):
        good = {"traceparent": "00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01", "baggage": "a=1"}
        for flags, env, goes_on, came in (("", {}, True, b"a=1"), ("untrusted", {}, False, b""),
                                          ("", {"OTEL_PROPAGATORS": "none"}, None, b""), ("", {"OTEL_SDK_DISABLED": "true"}, None, b"")):
            with self.subTest(flags, **env), Backend() as b:
                with self.between(b, flags, **env) as channel:
                    self.assertEqual(self.ask(channel, **good), came + b"\nlast")
                heard, = self.heard
                there = heard.get("traceparent", "")[3:35]
                self.assertEqual((there == good["traceparent"][3:35]) if there else None, goes_on)
                self.assertEqual(heard.get("baggage", "").encode(), came)
                if flags:
                    s, = (s for s in b.spans() if s.name == "nurl.Middle/Ask")
                    self.assertEqual((s.parent_span_id, s.links[0].trace_id.hex()), (b"", good["traceparent"][3:35]))

    def test_no_room_for_a_trace(self):
        """A call whose own metadata fills its limit still goes out."""
        with Backend() as b:
            with self.between(b, "tight") as channel:
                self.assertEqual(self.ask(channel, baggage="a=" + "x" * 600).split(b"\n")[1], b"last")
            heard, = self.heard
            self.assertEqual((len(heard["long"]), set(heard) & {"traceparent", "baggage"}), (7600, set()))

    def test_off(self):
        """Off, a call carries nothing it did not before."""
        with Backend() as b:
            with self.between(b, OTEL_SDK_DISABLED="true") as channel:
                self.assertEqual(self.ask(channel), b"\nlast")
            self.assertFalse(set(self.heard[0]) & {"traceparent", "tracestate", "baggage"})


if __name__ == "__main__":
    unittest.main()
