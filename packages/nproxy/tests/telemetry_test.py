#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""What nproxy tells of the requests it serves: spans and metrics as an
OpenTelemetry backend gets them, decoded with the project's own bindings, and
/metrics as Prometheus' own client reads it.

    python3 -m pip install -r packages/nproxy/tests/requirements.txt
    python3 packages/nproxy/tests/telemetry_test.py [Class[.test]]

with the compiler built, or an installed toolchain's `nurl` in $NURL. Needs
curl for HTTP/2.
"""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import os
import signal
import socket
import subprocess
import tempfile
import threading
import time
import unittest
import urllib.error
import urllib.request

from opentelemetry.proto.collector.metrics.v1 import metrics_service_pb2 as metrics
from opentelemetry.proto.collector.trace.v1 import trace_service_pb2 as traces
from prometheus_client import parser as text_format
from prometheus_client.openmetrics import parser as openmetrics

PACKAGE = Path(__file__).resolve().parents[1]
SERVER, CLIENT = 2, 3
CALLER = "00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01"


def attrs(kvs):
    return {kv.key: getattr(kv.value, kv.value.WhichOneof("value")) for kv in kvs}


def free_port():
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


class Upstream:
    """Remembers what it was asked. /STATUS/… answers that status."""

    def __init__(self):
        self.asked, outer = [], self

        class Handler(BaseHTTPRequestHandler):
            protocol_version = "HTTP/1.1"

            def do_GET(self):
                outer.asked.append((self.path, {k.lower(): v for k, v in self.headers.items()}))
                first = self.path.split("/")[1]
                self.send_response(int(first) if first.isdigit() else 200)
                self.send_header("Content-Length", "2")
                self.end_headers()
                self.wfile.write(b"up")

            def do_POST(self):
                self.rfile.read(int(self.headers["Content-Length"]))
                self.do_GET()

            def log_message(self, *args):
                pass

        self.server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        self.server.daemon_threads = True
        self.port = self.server.server_port
        threading.Thread(target=self.server.serve_forever, daemon=True).start()


class Backend:
    """An OTLP/HTTP receiver."""

    def __init__(self):
        self.requests, outer = [], self

        class Handler(BaseHTTPRequestHandler):
            def do_POST(self):
                outer.requests.append((self.path, self.rfile.read(int(self.headers["Content-Length"]))))
                self.send_response(200)
                self.send_header("Content-Length", "0")
                self.end_headers()

            def log_message(self, *args):
                pass

        self.server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        self.server.daemon_threads = True
        threading.Thread(target=self.server.serve_forever, daemon=True).start()
        self.url = f"http://127.0.0.1:{self.server.server_port}"

    def spans(self):
        got = [s for path, body in self.requests if path == "/v1/traces" for rs in traces.ExportTraceServiceRequest.FromString(body).resource_spans
               for ss in rs.scope_spans for s in ss.spans]
        return sorted(got, key=lambda s: s.start_time_unix_nano)

    def points(self, name):
        return [p for path, body in self.requests if path == "/v1/metrics"
                for rm in metrics.ExportMetricsServiceRequest.FromString(body).resource_metrics
                for sm in rm.scope_metrics for m in sm.metrics if m.name == name for p in m.histogram.data_points]


class Proxy:
    def __init__(self, exe, directory, config, env=None):
        self.port, self.up = free_port(), None
        path = directory / f"np-{self.port}.toml"
        path.write_text(config.replace("PORT", str(self.port)))
        clean = {k: v for k, v in os.environ.items() if not k.startswith("OTEL_")}
        self.p = subprocess.Popen([str(exe), "-c", str(path), "-w", "2"], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
                                  env={**clean, "OTEL_BSP_SCHEDULE_DELAY": "100", **(env or {})})
        for _ in range(200):
            with socket.socket() as s:
                if s.connect_ex(("127.0.0.1", self.port)) == 0:
                    return
            if self.p.poll() is not None:
                raise AssertionError(self.p.stdout.read())
            time.sleep(0.05)
        raise AssertionError("nproxy does not listen")

    def __enter__(self):
        return self

    def __exit__(self, *exc):
        self.p.send_signal(signal.SIGTERM)
        self.said = self.p.communicate(timeout=30)[0]
        if exc[0] is None and self.p.returncode:
            raise AssertionError(f"nproxy ended with {self.p.returncode}: {self.said}")

    def get(self, path, status=200, data=None, port=None, **headers):
        r = urllib.request.Request(f"http://127.0.0.1:{port or self.port}{path}", data, {k.replace("_", "-"): v for k, v in headers.items()})
        try:
            with urllib.request.urlopen(r, timeout=20) as a:
                got, self.type, body = a.status, a.headers["Content-Type"], a.read().decode()
        except urllib.error.HTTPError as e:
            got, body = e.code, e.read().decode()
        if got != status:
            raise AssertionError(f"{path}: {got}, not {status}: {body}")
        return body


class Telemetry(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        tmp = tempfile.TemporaryDirectory(prefix="nproxy-telemetry-")
        cls.addClassCleanup(tmp.cleanup)
        cls.dir, cls.exe = Path(tmp.name), Path(tmp.name) / "nproxy"
        built = subprocess.run([str(PACKAGE / "tests/build.sh"), str(cls.dir), "src/main.nu", str(cls.exe)],
                               capture_output=True, text=True)
        if built.returncode:
            raise AssertionError(built.stdout + built.stderr)
        cls.upstream = Upstream()
        cls.dead = free_port()

    def setUp(self):
        self.upstream.asked.clear()

    def config(self, telemetry="", more=""):
        return f"""
[global]
access_log = "off"
{more}

{telemetry}

[[upstream]]
name = "app"
servers = ["127.0.0.1:{self.upstream.port}"]

[[upstream]]
name = "half"
servers = ["127.0.0.1:{self.dead}", "127.0.0.1:{self.upstream.port}"]
max_fails = 0

[[upstream]]
name = "gone"
servers = ["127.0.0.1:{self.dead}"]

[[server]]
listen = ["127.0.0.1:PORT"]
server_name = ["shop.example"]
location = [
  {{ path = "/", proxy_pass = "app" }},
  {{ path = "/half/", proxy_pass = "half" }},
  {{ path = "/gone/", proxy_pass = "gone" }},
  {{ exact = "/health", return = 200, body = "ok" }},
]
"""

    def run_proxy(self, telemetry="[telemetry]", more="", **env):
        self.backend = Backend()
        return Proxy(self.exe, self.dir, self.config(telemetry, more), {"OTEL_EXPORTER_OTLP_ENDPOINT": self.backend.url, **env})


class Spans(Telemetry):
    def test_a_stranger(self):
        """A client's trace ends here and is linked to; ours goes on."""
        with self.run_proxy() as np:
            np.get("/a/b?token=s3cret", traceparent=CALLER, tracestate="v=1", baggage="who=me", Cookie="c00kie", User_Agent="tester/1")
        server, client = self.backend.spans()
        self.assertEqual((server.name, server.kind, client.name, client.kind), ("GET /", SERVER, "GET", CLIENT))
        self.assertEqual((server.parent_span_id, server.links[0].trace_id.hex(), server.links[0].span_id.hex()), (b"", CALLER[3:35], CALLER[36:52]))
        self.assertNotEqual(server.trace_id.hex(), CALLER[3:35])
        self.assertEqual((client.trace_id, client.parent_span_id), (server.trace_id, server.span_id))
        (path, asked), = self.upstream.asked
        self.assertEqual(asked["traceparent"][:52], f"00-{client.trace_id.hex()}-{client.span_id.hex()}")
        self.assertEqual((path, set(asked) & {"tracestate", "baggage"}, asked["cookie"]), ("/a/b?token=s3cret", set(), "c00kie"))
        self.assertEqual(attrs(server.attributes), {
            "http.request.method": "GET", "url.scheme": "http", "url.path": "/a/b", "network.protocol.version": "1.1",
            "client.address": "127.0.0.1", "server.address": "127.0.0.1", "user_agent.original": "tester/1", "http.route": "/",
            "http.response.status_code": 200})
        self.assertEqual(attrs(client.attributes), {
            "http.request.method": "GET", "server.address": "127.0.0.1", "server.port": self.upstream.port,
            "http.response.status_code": 200, "network.protocol.version": "1.1"})
        sent = b"".join(body for _, body in self.backend.requests)
        for secret in b"s3cret", b"c00kie":
            self.assertNotIn(secret, sent)

    def test_a_target_that_is_a_whole_url(self):
        """A user's name and password in it, or in Host, go nowhere."""
        with self.run_proxy() as np:
            for target, host in (("http://user:s3cret@shop.example/a?b", "shop.example"), ("/a?b", "user:s3cret@shop.example")):
                with socket.create_connection(("127.0.0.1", np.port)) as s:
                    s.sendall(f"GET {target} HTTP/1.1\r\nHost: {host}\r\nConnection: close\r\n\r\n".encode())
                    while s.recv(4096):
                        pass
        for s in self.backend.spans():
            if s.kind == SERVER:
                self.assertEqual((attrs(s.attributes)["url.path"], attrs(s.attributes).get("server.address")), ("/a", "shop.example"))
        self.assertNotIn(b"s3cret", b"".join(body for _, body in self.backend.requests))

    def test_a_caller_to_trust(self):
        with self.run_proxy("[telemetry]\ntrust_callers = true") as np:
            np.get("/a", traceparent=CALLER, tracestate="v=1", baggage="who=me")
            np.get("/a", traceparent=CALLER[:-2] + "00")
            np.get("/health")
        server, client, alone = self.backend.spans()
        self.assertEqual((server.trace_id.hex(), server.parent_span_id.hex()), (CALLER[3:35], CALLER[36:52]))
        self.assertEqual((alone.name, alone.kind, alone.parent_span_id), ("GET /health", SERVER, b""))
        (_, first), (_, second) = self.upstream.asked
        self.assertEqual((first["tracestate"], first["baggage"], first["traceparent"][36:52]), ("v=1", "who=me", client.span_id.hex()))
        # (Not sampled by its caller: no span of ours, and the trace still goes on.)
        self.assertEqual((second["traceparent"][:36], second["traceparent"][-1]), (CALLER[:36], "0"))

    def test_attempts_and_failures(self):
        with self.run_proxy() as np:
            for _ in range(2):
                np.get("/half/x")
            np.get("/gone/x", 502)
            np.get("/503/x", 503)
        by_trace = {}
        for s in self.backend.spans():
            by_trace.setdefault(s.trace_id, []).append(s)
        half = [t for t in by_trace.values() if t[0].name == "GET /half/"]
        # (A retry is a turn of the round robin too: both met the dead server first.)
        self.assertEqual([len(t) for t in half], [3, 3])
        server, dead, good = half[0]
        self.assertEqual((attrs(dead.attributes)["error.type"], dead.status.code, attrs(good.attributes)["http.request.resend_count"]), ("connect", 2, 1))
        self.assertEqual((server.status.code, attrs(good.attributes)["server.port"]), (0, self.upstream.port))
        asked = [h["traceparent"][36:52] for path, h in self.upstream.asked if path == "/half/x"]
        self.assertIn(good.span_id.hex(), asked)
        gone, = (t for t in by_trace.values() if t[0].name == "GET /gone/")
        self.assertEqual((gone[0].status.code, attrs(gone[0].attributes)["error.type"]), (2, "502"))
        self.assertEqual({attrs(s.attributes)["error.type"] for s in gone[1:]}, {"connect"})
        broken, = (t for t in by_trace.values() if "/503/x" == attrs(t[0].attributes)["url.path"])
        self.assertEqual([(s.status.code, attrs(s.attributes)["error.type"]) for s in broken], [(2, "503")] * 2)

    def test_http2(self):
        with self.run_proxy() as np:
            for _ in range(2):
                subprocess.run(["curl", "-sf", "--http2-prior-knowledge", "-H", f"traceparent: {CALLER}", "-H", "Host: shop.example",
                                f"http://127.0.0.1:{np.port}/a"], check=True, capture_output=True)
        spans = self.backend.spans()
        self.assertEqual([(s.name, attrs(s.attributes)["network.protocol.version"]) for s in spans], [("GET /", "2"), ("GET", "1.1")] * 2)
        self.assertEqual(attrs(spans[0].attributes)["server.address"], "shop.example")

    def test_nothing_asked_for(self):
        """Without [telemetry] a request goes through as it came."""
        with self.run_proxy("") as np:
            np.get("/a", traceparent=CALLER, tracestate="v=1", baggage="who=me")
            np.get("/a")
        (_, first), (_, second) = self.upstream.asked
        self.assertEqual((first["traceparent"], first["tracestate"], first["baggage"]), (CALLER, "v=1", "who=me"))
        self.assertFalse(set(second) & {"traceparent", "tracestate"})
        self.assertEqual(self.backend.requests, [])

    def test_a_dead_backend(self):
        """It costs the clients nothing."""
        with self.run_proxy(OTEL_EXPORTER_OTLP_ENDPOINT=f"http://127.0.0.1:{self.dead}") as np:
            began = time.monotonic()
            for _ in range(300):
                np.get("/health")
            self.assertLess(time.monotonic() - began, 5)


class Numbers(Telemetry):
    def test_metrics(self):
        port = free_port()
        with self.run_proxy("", f'metrics = "127.0.0.1:{port}"') as np:
            for path, status in (("/a", 200), ("/b?q=1", 200), ("/404/x", 404), ("/health", 200), ("/gone/x", 502)):
                np.get(path, status)
            subprocess.run(["curl", "-sf", "--http2-prior-knowledge", f"http://127.0.0.1:{np.port}/health"], check=True, capture_output=True)
            np.get("/metrics")
            plain, strict = np.get("/metrics", port=port), None
            self.assertEqual(np.type, "text/plain; version=0.0.4; charset=utf-8")
            strict = np.get("/metrics", port=port, Accept="application/openmetrics-text;version=1.0.0,text/plain;q=0.3")
            self.assertEqual(np.type, "application/openmetrics-text; version=1.0.0; charset=utf-8")
            np.get("/a", 404, port=port)
        # (The proxy's own /metrics went to the upstream: only its own address has them.)
        self.assertIn("/metrics", [path for path, _ in self.upstream.asked])
        for parse, text in (text_format, plain), (openmetrics, strict):
            families = {f.name: f for f in parse.text_string_to_metric_families(text)}
            counts = {tuple(s.labels.get(k, "") for k in ("server_address", "http_route", "http_response_status_code", "network_protocol_version")): s.value
                      for s in families["http_server_request_duration_seconds"].samples if s.name.endswith("_count")}
            for key, n in {("shop.example", "/", "200", "1.1"): 3, ("shop.example", "/", "404", "1.1"): 1, ("shop.example", "/health", "200", "1.1"): 1,
                           ("shop.example", "/health", "200", "2"): 1, ("shop.example", "/gone/", "502", "1.1"): 1}.items():
                self.assertEqual(counts[key], n, key)
            up = {(s.labels["server_port"], s.labels.get("http_response_status_code", s.labels.get("error_type"))): s.value
                  for s in families["http_client_request_duration_seconds"].samples if s.name.endswith("_count")}
            self.assertEqual((up[str(self.upstream.port), "200"], up[str(self.upstream.port), "404"]), (3, 1))
            self.assertGreaterEqual(up[str(self.dead), "connect"], 1)
            self.assertEqual([s.value for s in families["nproxy_connections"].samples], [1])

    def test_over_otlp(self):
        with self.run_proxy() as np:
            np.get("/health")
        point, = self.backend.points("http.server.request.duration")
        self.assertEqual((point.count, attrs(point.attributes)["http.route"]), (1, "/health"))

    def test_mistakes(self):
        for more, telemetry, said in (('metrics = "9113"', "", "metrics needs host:port: 9113"),
                                      ('metrics = "127.0.0.1:PORT"', "", "metrics has an address of its own"),
                                      ("", "[telemetry]\nurl = 1", "url")):
            path = self.dir / "bad.toml"
            path.write_text(self.config(telemetry, more).replace("PORT", "18080"))
            p = subprocess.run([str(self.exe), "-t", "-c", str(path)], capture_output=True, text=True)
            self.assertEqual(p.returncode, 1)
            self.assertIn(said, p.stdout + p.stderr)


if __name__ == "__main__":
    unittest.main()
