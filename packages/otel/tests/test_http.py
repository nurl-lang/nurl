#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""Traces through HTTP: a NURL service (fixtures/service.nu)
between services that use OpenTelemetry's own SDK for Python, what its spans say,
and what they must never say.

    python -m pip install -r requirements.txt
    python test_http.py [Class[.test]]

NURL_SAN=1 runs the same cases under ASan/UBSan.
"""
from collections import defaultdict
from contextlib import closing, contextmanager
from http.client import HTTPConnection
from http.server import BaseHTTPRequestHandler
import os
import shutil
import socket
import subprocess
import threading
import time
import unittest
import urllib.request

from opentelemetry import baggage, trace as otel
from opentelemetry.baggage.propagation import W3CBaggagePropagator
from opentelemetry.exporter.otlp.proto.http.trace_exporter import OTLPSpanExporter
from opentelemetry.sdk.resources import Resource
from opentelemetry.sdk.trace import TracerProvider
from opentelemetry.sdk.trace.export import SimpleSpanProcessor
from opentelemetry.trace.propagation.tracecontext import TraceContextTextMapPropagator

import test_otel
from test_otel import Backend, attrs

SERVER, CLIENT = 2, 3
W3C = TraceContextTextMapPropagator()


class PythonService:
    """A service written with the Python SDK: takes the caller's trace out of
    the headers, has a server span, and calls `next` (a URL) in a client span."""

    def __init__(self, backend, name="python service", next=None):
        self.provider = TracerProvider(resource=Resource.create({"service.name": name}))
        self.provider.add_span_processor(SimpleSpanProcessor(OTLPSpanExporter(backend.url + "/v1/traces")))
        self.tracer = self.provider.get_tracer("python")
        self.heard, self.sent, self.lock = [], [], threading.Lock()
        outer = self

        class Handler(BaseHTTPRequestHandler):
            protocol_version = "HTTP/1.1"

            def do_GET(self):
                headers = {k.lower(): v for k, v in self.headers.items()}
                with outer.lock:
                    outer.heard.append((self.path, headers))
                with outer.tracer.start_as_current_span("serve", W3C.extract(headers), kind=otel.SpanKind.SERVER):
                    body = outer.call(next) if next else b"python"
                self.send_response(200)
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)

            def log_message(self, *args):
                pass

        self.server = test_otel.Server(("127.0.0.1", 0), Handler)
        threading.Thread(target=self.server.serve_forever, daemon=True).start()
        self.url = f"http://127.0.0.1:{self.server.server_port}"

    def call(self, url):
        with self.tracer.start_as_current_span("call", kind=otel.SpanKind.CLIENT):
            headers = {}
            W3C.inject(headers)
            self.sent.append(headers)
            with urllib.request.urlopen(urllib.request.Request(url, headers=headers), timeout=30) as r:
                return r.read()

    def __enter__(self):
        return self

    def __exit__(self, *exc):
        self.server.shutdown()
        self.server.server_close()
        self.provider.shutdown()


def started(backend):
    """Its spans, in the order they began. (Those of one thread arrive as they
    end, those of two in any order.)"""
    return sorted(backend.spans(), key=lambda s: s.start_time_unix_nano)


class HttpTest(test_otel.OtelTest):
    deps = ("otel", "grpc", "http-client", "http")

    @contextmanager
    def service(self, backend, flags="", name="nurl service", **env):
        with socket.socket() as s:
            s.bind(("127.0.0.1", 0))
            port = s.getsockname()[1]
        env = self.environment(backend.url, OTEL_SERVICE_NAME=name, **{"OTEL_BSP_SCHEDULE_DELAY": "100", **env})
        p = subprocess.Popen([self.program("service"), str(port), flags], cwd=self.dir, env=env,
                             stderr=subprocess.PIPE, text=True)
        said = []
        reader = threading.Thread(target=lambda: said.extend(p.stderr), daemon=True)
        reader.start()
        try:
            for _ in range(200 * test_otel.SLOW):
                with socket.socket() as s:
                    if s.connect_ex(("127.0.0.1", port)) == 0:
                        break
                self.assertIsNone(p.poll(), said)
                time.sleep(0.05)
            yield f"http{'s' if 'tls' in flags else ''}://localhost:{port}"
        finally:
            # (An answer is read a moment before the span of its request ends.)
            time.sleep(0.05 * test_otel.SLOW)
            p.terminate()
            p.wait(30 * test_otel.SLOW)
            reader.join(5)
            p.stderr.close()
            self.said = "".join(said)
        self.assertNotIn("Sanitizer", self.said)

    def get(self, url, status=200, **headers):
        request = urllib.request.Request(url, headers={k.replace("_", "-"): v for k, v in headers.items()})
        try:
            with urllib.request.urlopen(request, timeout=30) as r:
                got, body = r.status, r.read()
        except urllib.error.HTTPError as e:
            got, body = e.code, e.read()
        self.assertEqual(got, status, body)
        return body


class AcrossLanguages(HttpTest):
    """One trace through services of two languages, in both directions."""

    def chain(self, backend, names):
        """The spans of the backend's one trace, from the first to the last,
        each the parent of the next; `names`: (service, kind) of each."""
        found = [(attrs(r.resource.attributes)["service.name"], s) for m in backend.messages() for r in m.resource_spans
                 for ss in r.scope_spans for s in ss.spans]
        self.assertEqual(len({s.trace_id for _, s in found}), 1, "one trace")
        by_parent = {s.parent_span_id: (service, s) for service, s in found}
        self.assertEqual(len(by_parent), len(found), "a chain")
        at, out = b"", []
        while at in by_parent:
            out.append(by_parent[at])
            at = out[-1][1].span_id
        self.assertEqual([(service, s.kind) for service, s in out], names)
        return [s for _, s in out]

    def test_nurl_between_two_pythons(self):
        with Backend() as b, PythonService(b, "last") as last, PythonService(b, "first") as first:
            for way in ("relay", "stdlib"):
                b.requests.clear()
                last.heard.clear()
                with self.service(b) as nurl:
                    self.assertEqual(first.call(f"{nurl}/{way}?{last.url}/x"), b"python")
                spans = self.chain(b, [("first", CLIENT), ("nurl service", SERVER), ("nurl service", CLIENT), ("last", SERVER)])
                # The caller's flags go on; its span was another process's.
                caller = first.sent[-1]["traceparent"]
                self.assertEqual([s.flags for s in spans[1:3]], [0x300 | int(caller[-2:], 16), 0x100 | int(caller[-2:], 16)])
                self.assertEqual(last.heard[0][1]["traceparent"],
                                 f"00-{spans[2].trace_id.hex()}-{spans[2].span_id.hex()}-{caller[-2:]}")

    def test_python_between_two_nurls(self):
        with Backend() as b:
            with self.service(b, name="back") as back, PythonService(b, "middle", next=f"{back}/hello") as middle, \
                    self.service(b, name="front") as front:
                self.assertEqual(self.get(f"{front}/relay?{middle.url}/x"), b"hello")
            self.chain(b, [("front", SERVER), ("front", CLIENT), ("middle", SERVER), ("middle", CLIENT), ("back", SERVER)])

    def test_tracestate_arrives_whole(self):
        state = "rojo=00f067aa0ba902b7,congo=t61rcWkgMzE,tenant@vendor=a b;c"
        with Backend() as b, PythonService(b) as last, self.service(b) as nurl:
            for way in ("relay", "stdlib"):
                self.get(f"{nurl}/{way}?{last.url}/x", traceparent="00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01",
                         tracestate=state)
            self.assertEqual([h["tracestate"] for _, h in last.heard], [state] * 2)

    def test_a_caller_that_does_not_sample(self):
        with Backend() as b, PythonService(b) as last:
            with self.service(b) as nurl:
                self.get(f"{nurl}/relay?{last.url}/x", traceparent="00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-00")
            self.assertRegex(last.heard[0][1]["traceparent"], r"^00-4bf92f3577b34da6a3ce929d0e0e4736-[0-9a-f]{16}-00$")
            self.assertEqual(started(b), [])

    def test_ten_thousand_things_at_once(self):
        """Requests side by side, each with three fibers that call out, some of
        them falling over: every span under the request it belongs to."""
        threads, each = 32, 40 if test_otel.SAN else 80
        sent, lock = {}, threading.Lock()

        with Backend() as b, Backend() as own, PythonService(own) as last:
            with self.service(b, OTEL_BSP_MAX_QUEUE_SIZE="200000") as nurl:
                host = nurl.removeprefix("http://")

                def client(t):
                    with closing(HTTPConnection(host, timeout=60)) as c:
                        for k in range(each):
                            trace, span = os.urandom(16).hex(), os.urandom(8).hex()
                            path = "/panic" if k % 8 == 7 else f"/fan?{last.url}/{trace}"
                            c.request("GET", path, headers={"traceparent": f"00-{trace}-{span}-01"})
                            r = c.getresponse()
                            r.read()
                            with lock:
                                sent[trace] = (span, r.status)
                            if r.will_close:
                                c.close()

                workers = [threading.Thread(target=client, args=(t,)) for t in range(threads)]
                for w in workers:
                    w.start()
                for w in workers:
                    w.join()
            traces = defaultdict(list)
            for s in started(b):
                traces[s.trace_id.hex()].append(s)
            self.assertEqual(set(traces), set(sent))
            self.assertEqual(len(sent), threads * each)
            for trace, (span, status) in sent.items():
                spans = traces[trace]
                server, = (s for s in spans if s.kind == SERVER)
                self.assertEqual(server.parent_span_id.hex(), span)
                if status == 500:
                    self.assertEqual(len(spans), 1)
                    continue
                calls = {s.span_id for s in spans if s.name == "one of three"}
                self.assertEqual({s.parent_span_id for s in spans if s.name == "one of three"}, {server.span_id})
                self.assertEqual({s.parent_span_id for s in spans if s.kind == CLIENT}, calls)
                self.assertEqual((len(spans), len(calls)), (7, 3))
            # …and each call carried the trace it was made for.
            for path, headers in last.heard:
                self.assertEqual(headers["traceparent"].split("-")[1], path[1:])


class Spans(HttpTest):
    """What the spans say, by the semantic conventions."""

    def spans_of(self, *requests, flags="", said="", **env):
        """The spans of requests (path, status, headers), by what was asked."""
        with Backend() as b:
            with self.service(b, flags, **env) as nurl:
                for path, status, headers in requests:
                    self.get(nurl + path, status, **headers)
            self.assertIn(said, self.said)
            self.sent = b"".join(body for _, _, _, body in b.requests)
            return started(b)

    def test_server(self):
        s, = self.spans_of(("/hello?a=1", 200, {"User-Agent": "tester/1"}))
        a = attrs(s.attributes)
        self.assertGreater(a.pop("network.peer.port"), 0)
        self.assertGreater(a.pop("server.port"), 0)
        self.assertEqual(a, {
            "http.request.method": "GET", "url.scheme": "http", "url.path": "/hello", "http.route": "/hello",
            "http.response.status_code": 200, "network.protocol.version": "1.1", "server.address": "localhost",
            "client.address": "127.0.0.1", "network.peer.address": "127.0.0.1", "user_agent.original": "tester/1"})
        self.assertEqual((s.name, s.kind, s.status.code), ("GET /hello", SERVER, 0))
        self.assertGreater(s.end_time_unix_nano, s.start_time_unix_nano)

    def test_routes_statuses_and_a_panic(self):
        spans = {attrs(s.attributes)["url.path"]: s for s in self.spans_of(
            ("/items/7", 200, {}), ("/items/0", 404, {}), ("/fail", 503, {}), ("/panic", 500, {}), ("/nowhere", 404, {}),
            said="[panic] HTTP handler: the handler fell over") if s.kind == SERVER}
        found = {path: (s.name, s.status.code, attrs(s.attributes).get("error.type")) for path, s in spans.items()}
        self.assertEqual(found, {
            "/items/7": ("GET /items/:id", 0, None), "/items/0": ("GET /items/:id", 0, None),
            "/fail": ("GET /fail", 2, "503"), "/panic": ("GET /panic", 2, "500"), "/nowhere": ("GET", 0, None)})
        event, = spans["/panic"].events
        self.assertEqual((event.name, attrs(event.attributes)),
                         ("exception", {"exception.type": "panic", "exception.message": "the handler fell over"}))

    def test_one_connection_many_requests(self):
        """What a connection keeps from one request to the next is not kept
        when it changes."""
        with Backend() as b:
            with self.service(b) as nurl:
                host = nurl.removeprefix("http://")
                with closing(HTTPConnection(host, timeout=30)) as c:
                    for method, agent, h in (("GET", "one", host), ("GET", "one", host), ("GET", "two", host),
                                             ("FROB", "two", host), ("BLIM", "two", "example.org"), ("GET", None, "example.org:81")):
                        c.putrequest(method, "/hello", skip_host=True)
                        c.putheader("Host", h)
                        if agent:
                            c.putheader("User-Agent", agent)
                        c.endheaders()
                        c.getresponse().read()
            found = []
            for s in started(b):
                a = attrs(s.attributes)
                found.append((s.name, a["http.request.method"], a.get("http.request.method_original"),
                              a.get("user_agent.original"), a["server.address"], a["server.port"]))
            port = int(host.split(":")[1])
            self.assertEqual(found, [
                ("GET /hello", "GET", None, "one", "localhost", port), ("GET /hello", "GET", None, "one", "localhost", port),
                ("GET /hello", "GET", None, "two", "localhost", port), ("HTTP", "_OTHER", "FROB", "two", "localhost", port),
                ("HTTP", "_OTHER", "BLIM", "two", "example.org", 80), ("GET /hello", "GET", None, None, "example.org", 81)])

    def test_client(self):
        with Backend() as b, Backend() as own, PythonService(own) as last:
            with self.service(b) as nurl:
                for way in ("relay", "stdlib"):
                    self.get(f"{nurl}/{way}?{last.url.replace('127.0.0.1', 'user:pw@127.0.0.1')}/a/b?key=secret")
                    self.get(f"{nurl}/{way}?http://127.0.0.1:9/", 502)
            clients = [s for s in started(b) if s.kind == CLIENT]
            self.assertEqual(len(clients), 4)
            for s in clients[::2]:
                port = last.server.server_port
                self.assertEqual((s.name, s.status.code), ("GET", 0))
                self.assertEqual(attrs(s.attributes), {
                    "http.request.method": "GET", "server.address": "127.0.0.1", "server.port": port,
                    "url.full": f"http://127.0.0.1:{port}/a/b", "http.response.status_code": 200,
                    "network.protocol.version": "1.1"})
            for s in clients[1::2]:
                self.assertEqual((attrs(s.attributes)["error.type"], s.status.code), ("connect", 2))
            sent = b"".join(body for _, _, _, body in b.requests)
            self.assertNotIn(b"secret", sent)
            self.assertNotIn(b"pw@", sent)

    def test_http2_and_http3(self):
        """The same service over TLS, reached with HTTP/2 and then, once it has
        said that it speaks it, with HTTP/3."""
        tls = test_otel.certificate(self.dir / "tls")
        for name in ("server.pem", "server.key"):
            shutil.copy(tls / name, self.dir / name)
        with Backend() as b:
            with self.service(b, "tls", name="back") as back, \
                    self.service(b, "keep", name="front", SSL_CERT_FILE=str(tls / "ca.pem")) as front:
                # (By number: where the name leads to ::1 first, nobody answers
                # there, and a client that gets no answer over UDP stays with TCP.)
                back = back.replace("localhost", "127.0.0.1")
                for _ in range(2):
                    self.assertEqual(self.get(f"{front}/keep?{back}/hello"), b"hello")
                self.get(f"{front}/keep?{back}/fail", 503)
                self.get(f"{front}/keep?{back}/panic", 500)
                self.assertEqual(self.get(f"{front}/keep?{back}/hello"), b"hello")
            self.assertIn("[panic] HTTP/3 handler: the handler fell over", self.said)
            back = {s.span_id for m in b.messages() for r in m.resource_spans if attrs(r.resource.attributes)["service.name"] == "back"
                    for ss in r.scope_spans for s in ss.spans}
            found = [(attrs(s.attributes)["network.protocol.version"], s.name, attrs(s.attributes)["http.response.status_code"])
                     for s in started(b) if s.span_id in back]
            self.assertEqual(found, [
                ("2", "GET /hello", 200), ("3", "GET /hello", 200), ("3", "GET /fail", 503), ("3", "GET /panic", 500),
                ("3", "GET /hello", 200)])
            versions = [attrs(s.attributes)["network.protocol.version"] for s in started(b) if s.kind == CLIENT]
            self.assertEqual(versions, ["2", "3", "3", "3", "3"])

    def test_headers_by_name_and_never_a_credential(self):
        secrets = {"Cookie": "sid=c00kie", "Authorization": "Bearer t0ken", "X-Tenant": "acme", "X-Other": "0ther"}
        plain, = self.spans_of(("/items/7?password=hunter2", 200, secrets))[-1:]
        self.assertFalse([k for k in attrs(plain.attributes) if ".header." in k])
        for secret in (b"c00kie", b"t0ken", b"hunter2", b"0ther", b"acme"):
            self.assertNotIn(secret, self.sent)
        named, = (s for s in self.spans_of(("/items/7?password=hunter2", 200, secrets), flags="headers") if s.kind == SERVER)
        self.assertEqual({k: v for k, v in attrs(named.attributes).items() if ".header." in k}, {
            "http.request.header.x-tenant": ["acme"], "http.request.header.cookie": ["REDACTED"],
            "http.response.header.x-answer": ["42"]})
        for secret in (b"c00kie", b"t0ken", b"hunter2", b"0ther"):
            self.assertNotIn(secret, self.sent)

    def test_untrusted(self):
        caller = "00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-00"
        s, = self.spans_of(("/hello", 200, {"traceparent": caller, "tracestate": "a=1"}), flags="untrusted")
        self.assertNotEqual(s.trace_id.hex(), "4bf92f3577b34da6a3ce929d0e0e4736")
        self.assertEqual((s.parent_span_id, s.trace_state), (b"", ""))
        link, = s.links
        self.assertEqual((link.trace_id.hex(), link.span_id.hex(), link.trace_state),
                         ("4bf92f3577b34da6a3ce929d0e0e4736", "00f067aa0ba902b7", "a=1"))

    def test_nonsense_in_the_headers(self):
        good = "00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01"
        spans = self.spans_of(*(("/hello", 200, h) for h in (
            {"traceparent": "x" * 5000}, {"traceparent": "00-" + "0" * 32 + "-00f067aa0ba902b7-01"},
            {"traceparent": good.upper()}, {"tracestate": "a=1"},
            {"traceparent": good, "tracestate": ",".join(f"k{i}=v" for i in range(40))},
            {"traceparent": good, "tracestate": "a=" + "v" * 7000})))
        self.assertEqual([s.parent_span_id.hex() for s in spans], [""] * 4 + ["00f067aa0ba902b7"] * 2)
        self.assertEqual([s.trace_state for s in spans], [""] * 6)


class Baggage(HttpTest):
    """Names and values that go along with a request, read by OpenTelemetry's
    own propagator."""

    @staticmethod
    def members(header):
        return dict(baggage.get_all(W3CBaggagePropagator().extract({"baggage": header} if header else {})))

    def asked(self, sent, flags="", **env):
        """What the handler saw, and what went on to the next service."""
        with Backend() as b, Backend() as own, PythonService(own) as last:
            with self.service(b, flags, **env) as nurl:
                saw = self.get(f"{nurl}/baggage?{last.url}/next", **sent).decode("utf-8")
                self.assertEqual(self.get(f"{nurl}/baggage"), b"")
            self.on = [h for _, h in last.heard]
            self.sent = b"".join(body for _, _, _, body in b.requests)
        self.assertEqual(len(self.on), 2)
        self.assertEqual(self.on[0].get("baggage"), self.on[1].get("baggage"))
        return dict(line.split("=", 1) for line in saw.splitlines()), self.members(self.on[0].get("baggage"))

    def test_across(self):
        ctx = baggage.set_baggage("shop.tenant", "Zażółć, \"gęślą\" 100 %; ja=źń")
        headers = {}
        W3CBaggagePropagator().inject(headers, baggage.set_baggage("second", "2", ctx))
        there = {"shop.tenant": "Zażółć, \"gęślą\" 100 %; ja=źń", "second": "2"}
        saw, on = self.asked(headers)
        self.assertEqual((saw, on), (there, there | {"nurl": "was, here"}))
        # (It is for the services, and in nothing a backend is sent.)
        self.assertNotIn("gęślą".encode(), self.sent)

    def test_metadata_goes_on(self):
        self.asked({"baggage": "a=1;ttl=5;secret, b=2"})
        self.assertEqual(self.on[0]["baggage"], "a=1;ttl=5;secret,b=2,nurl=was%2C%20here")

    def test_kept_out(self):
        good = {"baggage": "a=1", "traceparent": "00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01"}
        trace = lambda h: h.get("traceparent", "")[3:35]
        self.assertEqual(self.asked(good)[1], {"a": "1", "nurl": "was, here"})
        self.assertEqual(trace(self.on[0]), good["traceparent"][3:35])
        self.assertEqual(self.asked(good, "untrusted")[0], {})
        self.assertEqual(self.asked(good, OTEL_PROPAGATORS="tracecontext"), ({}, {}))
        self.assertEqual(trace(self.on[0]), good["traceparent"][3:35])
        self.assertEqual(self.asked(good, OTEL_PROPAGATORS="baggage")[1], {"a": "1", "nurl": "was, here"})
        self.assertEqual(trace(self.on[0]), "")
        self.assertEqual(self.asked(good, OTEL_PROPAGATORS="none"), ({}, {}))
        self.assertEqual(trace(self.on[0]), "")
        self.assertEqual(self.asked(good, OTEL_SDK_DISABLED="true"), ({}, {}))

    def test_what_a_stranger_sends(self):
        many = ",".join(f"k{n}=v" for n in range(200))
        for header, saw in (("", {}), (",,,", {}), ("=1,a,b c=2,d=3", {"d": "3"}), ("a=%zz%4", {"a": "%zz%4"}), ("a=%00b", {"a": "\ufffdb"}),
                            ("a=" + "x" * 7000, {"a": "x" * 7000}),
                            (many, {f"k{n}": "v" for n in range(64)})):
            with self.subTest(header[:30]):
                self.assertEqual(self.asked({"baggage": header})[0], saw)


class Measured(HttpTest):
    """How long requests took, by what may be known of them beforehand."""

    def durations(self, b, name, service="nurl service"):
        """{(attributes): (how many, sum)} of the last time each was told."""
        out = {}
        for m in b.metrics():
            for r in m.resource_metrics:
                if attrs(r.resource.attributes)["service.name"] == service:
                    for metric in (metric for ss in r.scope_metrics for metric in ss.metrics if metric.name == name):
                        self.assertEqual(metric.unit, "s")
                        for p in metric.histogram.data_points:
                            self.assertEqual(list(p.explicit_bounds),
                                             [0.005, 0.01, 0.025, 0.05, 0.075, 0.1, 0.25, 0.5, 0.75, 1, 2.5, 5, 7.5, 10])
                            out[tuple(sorted(attrs(p.attributes).items()))] = (p.count, p.sum)
        return out

    @staticmethod
    def key(method, status, protocol="1.1", **more):
        named = {k.replace("_", "."): v for k, v in more.items()}
        status = {"http.response.status_code": status} if status else {}
        return tuple(sorted(({"http.request.method": method, "network.protocol.version": protocol} | status | named).items()))

    def test_server_and_client(self):
        for traces in ("otlp", "none"):
            with self.subTest(traces=traces), Backend() as b, Backend() as own, PythonService(own) as last:
                with self.service(b, OTEL_TRACES_EXPORTER=traces) as nurl:
                    began = time.monotonic()
                    for path, status in ("/items/7?a=secret", 200), ("/items/8", 200), ("/items/0", 404), ("/fail", 503), \
                            ("/panic", 500), ("/nowhere/9", 404), (f"/relay?{last.url}", 200), (f"/stdlib?{last.url}", 200), \
                            ("/stdlib?http://127.0.0.1:9/", 502):
                        self.get(nurl + path, status)
                    with closing(HTTPConnection(nurl.removeprefix("http://"), timeout=30)) as c:
                        c.request("FROB", "/hello")
                        c.getresponse().read()
                    took = time.monotonic() - began
                self.assertEqual(bool(b.spans()), traces == "otlp")
                server = self.durations(b, "http.server.request.duration")
                http = {"url.scheme": "http"}
                self.assertEqual({k: n for k, (n, _) in server.items()}, {
                    self.key("GET", 200, http_route="/items/:id", **http): 2, self.key("GET", 404, http_route="/items/:id", **http): 1,
                    self.key("GET", 503, http_route="/fail", **{"error.type": "503"}, **http): 1,
                    self.key("GET", 500, http_route="/panic", **{"error.type": "500"}, **http): 1,
                    self.key("GET", 404, **http): 1, self.key("GET", 200, http_route="/relay", **http): 1,
                    self.key("GET", 200, http_route="/stdlib", **http): 1,
                    self.key("GET", 502, http_route="/stdlib", **{"error.type": "502"}, **http): 1,
                    self.key("_OTHER", 404, **http): 1})
                self.assertTrue(0 < sum(s for _, s in server.values()) < took)
                client = self.durations(b, "http.client.request.duration")
                there = {"server.address": "127.0.0.1", "server.port": last.server.server_port}
                nobody = tuple(sorted({"http.request.method": "GET", "server.address": "127.0.0.1", "server.port": 9,
                                       "error.type": "connect"}.items()))
                self.assertEqual({k: n for k, (n, _) in client.items()}, {self.key("GET", 200, **there): 2, nobody: 1})

    def test_http2_and_http3(self):
        tls = test_otel.certificate(self.dir / "tls")
        for name in ("server.pem", "server.key"):
            shutil.copy(tls / name, self.dir / name)
        with Backend() as b:
            with self.service(b, "tls", name="back") as back, \
                    self.service(b, "keep", name="front", SSL_CERT_FILE=str(tls / "ca.pem")) as front:
                back = back.replace("localhost", "127.0.0.1")   # (as above)
                for _ in range(3):
                    self.get(f"{front}/keep?{back}/hello")
            found = {k: n for k, (n, _) in self.durations(b, "http.server.request.duration", "back").items()}
            https = {"url.scheme": "https", "http.route": "/hello"}
            self.assertEqual(found, {self.key("GET", 200, "2", **https): 1, self.key("GET", 200, "3", **https): 2})
            client = self.durations(b, "http.client.request.duration", "front")
            self.assertEqual(sorted((dict(k)["network.protocol.version"], n) for k, (n, _) in client.items()), [("2", 1), ("3", 2)])


if __name__ == "__main__":
    unittest.main()
