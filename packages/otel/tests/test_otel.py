#!/usr/bin/env python3
"""packages/otel against OpenTelemetry's own protobuf bindings, an
unmodified Collector, and backends that misbehave.

python -m pip install -r requirements.txt
python test_otel.py [Class[.test]]

NURL_SAN=1 runs the same cases under ASan/UBSan with leak detection.
OTEL_COLLECTOR names the Collector: a docker image (the default, pinned below)
or an executable; `none` skips its case.
"""
from collections import Counter
from contextlib import contextmanager
import gzip
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import shutil
import signal
import socket
import ssl
import subprocess
import tempfile
import threading
import time
import unittest

import toolchain
from opentelemetry.proto.collector.metrics.v1 import metrics_service_pb2 as metrics
from opentelemetry.proto.collector.trace.v1 import trace_service_pb2 as traces
from opentelemetry.proto.trace.v1 import trace_pb2 as trace

PACKAGE = toolchain.PACKAGE
COLLECTOR = os.environ.get("OTEL_COLLECTOR", "otel/opentelemetry-collector:0.167.0")
SAN = "NURL_SAN" in os.environ
# A sanitized program is slower; what is timed gets this much longer.
SLOW = 4 if SAN else 1
CLEAN = {k: v for k, v in os.environ.items() if not k.startswith("OTEL_")}
# A program that ends in the middle of something - `exit` in a function, a
# thread that still waits for a backend that hangs: what a stack holds then is
# no leak. (Memory that was freed is given back, not kept to find late uses:
# test_memory_is_bounded weighs it.)
STILL_BUSY = {"LSAN_OPTIONS": "use_stacks=1", "ASAN_OPTIONS": "detect_leaks=1:quarantine_size_mb=1"}


class Server(ThreadingHTTPServer):
    """Python's own queue has room for five connections. One that finds it full
    is dropped, and its client's system tries again after 1, 2, 4… seconds."""
    request_queue_size = 1024
    daemon_threads = True


class Backend:
    """An OTLP/HTTP receiver. `answers` gives each request's reply in turn, the
    last one again and again: a status, or (status, headers, body). `tls`: the
    files of the certificate it serves with."""

    def __init__(self, answers=(200,), tls=None):
        self.answers, self.requests, self.lock = list(answers), [], threading.Lock()
        outer = self

        class Handler(BaseHTTPRequestHandler):
            protocol_version = "HTTP/1.1"

            def do_POST(self):
                body = self.rfile.read(int(self.headers["Content-Length"]))
                with outer.lock:
                    outer.requests.append((time.monotonic(), self.path, dict(self.headers.items()), body))
                    a = outer.answers.pop(0) if len(outer.answers) > 1 else outer.answers[0]
                status, headers, reply = (a, {}, b"") if isinstance(a, int) else a
                self.send_response(status)
                for k, v in headers.items():
                    self.send_header(k, v)
                self.send_header("Content-Length", str(len(reply)))
                self.end_headers()
                self.wfile.write(reply)

            def log_message(self, *args):
                pass

        self.server = Server(("127.0.0.1", 0), Handler)
        self.server.handle_error = lambda *_: None
        self.scheme = "http"
        if tls:
            self.scheme = "https"
            context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
            context.load_cert_chain(tls / "server.pem", tls / "server.key")
            self.server.socket = context.wrap_socket(self.server.socket, server_side=True)
        threading.Thread(target=self.server.serve_forever, daemon=True).start()

    @property
    def url(self):
        return f"{self.scheme}://127.0.0.1:{self.server.server_port}"

    def __enter__(self):
        return self

    def __exit__(self, *exc):
        self.server.shutdown()
        self.server.server_close()

    def metrics(self):
        return [metrics.ExportMetricsServiceRequest.FromString(body) for _, path, _, body in self.requests
                if path == "/v1/metrics"]

    def messages(self):
        out = []
        for _, path, headers, body in self.requests:
            if path in ("/v1/metrics", "/v1/logs"):
                continue
            if headers.get("Content-Encoding") == "gzip":
                body = gzip.decompress(body)
            m = traces.ExportTraceServiceRequest()
            m.ParseFromString(body)
            assert m.SerializeToString(deterministic=True)
            out.append(m)
        return out

    def spans(self):
        return [s for m in self.messages() for r in m.resource_spans for ss in r.scope_spans for s in ss.spans]


def certificate(at):
    """A private authority (ca.pem) and a certificate of its for this machine
    (server.pem, server.key), in the new directory `at`."""
    at.mkdir()
    (at / "server.ext").write_text("subjectAltName=DNS:localhost,IP:127.0.0.1\nextendedKeyUsage=serverAuth\n")

    def openssl(*args):
        subprocess.run(["openssl", *args], cwd=at, check=True, capture_output=True)

    key = ("-newkey", "ec", "-pkeyopt", "ec_paramgen_curve:P-256", "-nodes")
    openssl("req", "-x509", *key, "-days", "2", "-subj", "/CN=Test authority", "-keyout", "ca.key", "-out", "ca.pem")
    openssl("req", *key, "-subj", "/CN=localhost", "-keyout", "server.key", "-out", "server.csr")
    openssl("x509", "-req", "-in", "server.csr", "-CA", "ca.pem", "-CAkey", "ca.key", "-CAcreateserial", "-days", "2",
            "-extfile", "server.ext", "-out", "server.pem")
    return at


@contextmanager
def raw_backend(serve):
    """A listener that hands each connection to `serve`."""
    s = socket.socket()
    s.bind(("127.0.0.1", 0))
    s.listen(64)
    kept = []

    def loop():
        while True:
            try:
                c, _ = s.accept()
            except OSError:
                return
            kept.append(c)
            threading.Thread(target=run, args=(c,), daemon=True).start()

    def run(c):
        try:
            serve(c)
        except OSError:
            pass

    threading.Thread(target=loop, daemon=True).start()
    try:
        yield f"http://127.0.0.1:{s.getsockname()[1]}"
    finally:
        s.close()
        for c in kept:
            c.close()


def cpu_seconds(pid):
    with open(f"/proc/{pid}/stat") as f:
        user, system = f.read().rpartition(")")[2].split()[11:13]
    return (int(user) + int(system)) / os.sysconf("SC_CLK_TCK")


def value(v):
    kind = v.WhichOneof("value")
    if kind == "array_value":
        return [value(x) for x in v.array_value.values]
    if kind == "kvlist_value":
        return attrs(v.kvlist_value.values)
    return None if kind is None else getattr(v, kind)


def attrs(kvs):
    keys = [kv.key for kv in kvs]
    assert len(keys) == len(set(keys)), f"a key twice: {keys}"
    return {kv.key: value(kv.value) for kv in kvs}


class OtelTest(unittest.TestCase):
    deps = ("otel", "grpc", "http-client")

    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory(prefix="nurl-otel-")
        cls.addClassCleanup(cls.tmp.cleanup)
        cls.dir = Path(cls.tmp.name)
        # As a program that depends on the package sees it.
        toolchain.dependencies(cls.dir, cls.deps)

    def program(self, name):
        exe = self.dir / name
        if not exe.exists():
            toolchain.build(PACKAGE / f"tests/fixtures/{name}.nu", exe, self.dir, CLEAN)
        return str(exe)

    def environment(self, url, **env):
        return {**CLEAN, "ASAN_OPTIONS": "detect_leaks=1", "LSAN_OPTIONS": "use_stacks=0",
                "OTEL_EXPORTER_OTLP_ENDPOINT": url, **env}

    def run_program(self, name, *args, url, rc=0, timeout=60, **env):
        p = subprocess.run([self.program(name), *map(str, args)], env=self.environment(url, **env),
                           text=True, capture_output=True, timeout=timeout * SLOW)
        self.assertEqual(p.returncode, rc, p.stdout + p.stderr)
        return p

    @contextmanager
    def collector(self, sink):
        """An unmodified Collector that sends what it gets to `sink`: its
        addresses for HTTP and for HTTPS."""
        with socket.socket() as s, socket.socket() as s2, socket.socket() as s3:
            s.bind(("127.0.0.1", 0))
            s2.bind(("127.0.0.1", 0))
            s3.bind(("127.0.0.1", 0))
            self.grpc_port = s3.getsockname()[1]
            port, secure = s.getsockname()[1], s2.getsockname()[1]
        tls = certificate(self.dir / "tls")
        (tls / "server.key").chmod(0o644)
        tls.chmod(0o755)
        config = self.dir / "collector.yaml"
        config.write_text(json.dumps({
            "receivers": {"otlp": {"protocols": {"http": {"endpoint": f"127.0.0.1:{port}"},
                                                 "grpc": {"endpoint": f"127.0.0.1:{self.grpc_port}"}}},
                          "otlp/tls": {"protocols": {"http": {"endpoint": f"127.0.0.1:{secure}", "tls": {
                              "cert_file": "/tls/server.pem", "key_file": "/tls/server.key"}}}}},
            "exporters": {"otlp_http": {"endpoint": sink.url, "compression": "none",
                                        "sending_queue": {"enabled": False}}},
            "service": {"telemetry": {"metrics": {"level": "none"}},
                        "pipelines": {signal: {"receivers": ["otlp", "otlp/tls"], "exporters": ["otlp_http"]}
                                      for signal in ("traces", "metrics", "logs")}}}))
        config.chmod(0o644)
        if shutil.which(COLLECTOR):
            config.write_text(config.read_text().replace('"/tls/', f'"{tls}/'))
            cmd = [COLLECTOR, f"--config={config}"]
        else:
            cmd = ["docker", "run", "--rm", "--name", f"nurl-otel-{os.getpid()}", "--network", "host",
                   "-v", f"{config}:/config.yaml:ro", "-v", f"{tls}:/tls:ro", COLLECTOR, "--config=/config.yaml"]
        with open(self.dir / "collector.log", "w") as log:
            p = subprocess.Popen(cmd, stdout=log, stderr=log)
        try:
            for _ in range(600):
                if p.poll() is not None:
                    break
                with socket.socket() as s:
                    if s.connect_ex(("127.0.0.1", secure)) == 0:
                        break
                time.sleep(0.1)
            else:
                self.fail("the Collector did not start")
            self.assertIsNone(p.poll(), (self.dir / "collector.log").read_text())
            yield f"http://127.0.0.1:{port}", f"https://127.0.0.1:{secure}"
        finally:
            if cmd[0] == "docker":
                subprocess.run(["docker", "stop", "-t", "2", f"nurl-otel-{os.getpid()}"], capture_output=True)
            else:
                p.terminate()
            p.wait(30)


class Recorded(OtelTest):
    """What arrives is what was recorded, field by field."""

    @classmethod
    def setUpClass(cls):
        super().setUpClass()
        with Backend() as b:
            cls.before = time.time_ns()
            cls.err = cls().run_program("spans", url=b.url).stderr
            cls.after = time.time_ns()
            cls.messages, cls.requests = b.messages(), b.requests
        cls.spans = {s.name: s for m in cls.messages for r in m.resource_spans for ss in r.scope_spans for s in ss.spans}

    def test_everything_arrives_once(self):
        self.assertEqual(self.err, "")
        self.assertEqual(Counter(s.name for m in self.messages for r in m.resource_spans for ss in r.scope_spans
                                 for s in ss.spans),
                         Counter(["everything", "handle order", "send", "long ago", "falls over", "gather", "job",
                                  "step of the job", "beside it"]))

    def test_request(self):
        for _, path, headers, _ in self.requests:
            self.assertEqual(path, "/v1/traces")
            self.assertEqual(headers["Content-Type"], "application/x-protobuf")
            self.assertRegex(headers["User-Agent"], r"^OTel-OTLP-Exporter-NURL/\d+\.\d+\.\d+$")
            self.assertNotIn("traceparent", {k.lower() for k in headers})
            self.assertNotIn("Content-Encoding", headers)

    def test_resource(self):
        for m in self.messages:
            for r in m.resource_spans:
                self.assertEqual(r.schema_url, "https://opentelemetry.io/schemas/1.46.0")
                a = attrs(r.resource.attributes)
                self.assertEqual(a["service.name"], "fixture")
                self.assertEqual(a["telemetry.sdk.language"], "nurl")
                self.assertEqual(a["telemetry.sdk.name"], "opentelemetry")
                self.assertRegex(a["telemetry.sdk.version"], r"^\d+\.\d+\.\d+$")
                self.assertRegex(a["service.instance.id"], r"^[0-9a-f-]{36}$")
                self.assertGreater(a["process.pid"], 0)
                self.assertEqual(a["host.name"], socket.gethostname())
                self.assertFalse({k for k in a if "command" in k}, "a program's arguments may hold secrets")

    def test_scopes(self):
        found = {}
        for m in self.messages:
            for r in m.resource_spans:
                for ss in r.scope_spans:
                    for s in ss.spans:
                        found[s.name] = (ss.scope.name, ss.scope.version)
        self.assertEqual(found.pop("handle order"), ("fixture.library", "2.0"))
        self.assertEqual(set(found.values()), {("", "")})

    def test_values(self):
        self.assertEqual(attrs(self.spans["everything"].attributes), {
            "text": "Zażółć gęślą jaźń", "empty": "", "least": -2**63, "most": 2**63 - 1, "zero": 0,
            "float": -0.125, "yes": True, "no": False, "bytes": b"\x00\xff\n", "not utf-8": "\x00\ufffd\n",
            "texts": ["a", ""], "ints": [-1, 0, 1], "floats": [0.5, 1.0e300], "bools": [True, False],
            "map": {"inner": "x", "n": 7}, "long": "0123456789" * 100, "twice": "the second"})
        self.assertEqual(self.spans["everything"].dropped_attributes_count, 0)

    def test_events_and_links(self):
        s = self.spans["everything"]
        self.assertEqual([(e.name, attrs(e.attributes)) for e in s.events], [("bare", {}), ("with a size", {"size": 3})])
        for e in s.events:
            self.assertTrue(s.start_time_unix_nano <= e.time_unix_nano <= s.end_time_unix_nano)
        (link,) = s.links
        self.assertEqual(link.trace_id.hex(), "0af7651916cd43dd8448eb211c80319c")
        self.assertEqual(link.span_id.hex(), "b7ad6b7169203331")
        self.assertEqual(link.trace_state, "vendor=opaque,other=1")
        self.assertEqual(attrs(link.attributes), {"size": 3})
        self.assertEqual(link.flags, 0x301)

    def test_a_callers_trace(self):
        server, client = self.spans["handle order"], self.spans["send"]
        for s in (server, client):
            self.assertEqual(s.trace_id.hex(), "4bf92f3577b34da6a3ce929d0e0e4736")
            self.assertEqual(s.trace_state, "congo=t61rcWkgMzE")
        self.assertEqual(server.parent_span_id.hex(), "00f067aa0ba902b7")
        self.assertEqual(client.parent_span_id, server.span_id)
        self.assertEqual((server.kind, client.kind), (trace.Span.SPAN_KIND_SERVER, trace.Span.SPAN_KIND_CLIENT))
        # Sampled; the parent's own context: remote for one, not for the other.
        self.assertEqual((server.flags, client.flags), (0x301, 0x101))
        self.assertEqual(server.status.code, trace.Status.STATUS_CODE_OK)
        self.assertEqual(server.status.message, "")
        self.assertEqual((client.status.code, client.status.message),
                         (trace.Status.STATUS_CODE_ERROR, "no answer in 5 s"))
        self.assertEqual(attrs(client.attributes), {"server.address": "example.org", "error.type": "timeout"})

    def test_times_and_roots(self):
        old = self.spans["long ago"]
        self.assertEqual(old.start_time_unix_nano, 1500000000000000001)
        self.assertEqual(old.parent_span_id, b"")
        self.assertNotEqual(old.trace_id, self.spans["everything"].trace_id)
        self.assertEqual(old.kind, trace.Span.SPAN_KIND_PRODUCER)
        self.assertEqual(self.spans["everything"].parent_span_id, b"")
        for name, s in self.spans.items():
            self.assertEqual((len(s.trace_id), len(s.span_id)), (16, 8))
            if name != "long ago":
                self.assertTrue(self.before - 10**6 <= s.start_time_unix_nano <= s.end_time_unix_nano <= self.after + 10**6)

    def test_a_panic(self):
        s = self.spans["falls over"]
        self.assertEqual(s.parent_span_id, self.spans["everything"].span_id)
        self.assertEqual(attrs(s.attributes), {"step": 1, "error.type": "panic"})
        self.assertEqual((s.status.code, s.status.message), (trace.Status.STATUS_CODE_ERROR, "the floor is gone"))
        self.assertEqual([(e.name, attrs(e.attributes)) for e in s.events],
                         [("exception", {"exception.type": "panic", "exception.message": "the floor is gone"})])

    def test_fibers(self):
        for child, parent in (("gather", "everything"), ("job", "gather"), ("step of the job", "job"), ("beside it", "gather")):
            self.assertEqual(self.spans[child].parent_span_id, self.spans[parent].span_id, child)


class Configured(OtelTest):
    """The standard variables do what the specification says."""

    def spans_with(self, *args, name="spans", **env):
        with Backend() as b:
            p = self.run_program(name, *args, url=b.url, **env)
            return b.spans(), b.requests, p

    def test_limits(self):
        spans, _, _ = self.spans_with(OTEL_SPAN_ATTRIBUTE_COUNT_LIMIT="2", OTEL_ATTRIBUTE_VALUE_LENGTH_LIMIT="6",
                                      OTEL_SPAN_EVENT_COUNT_LIMIT="1", OTEL_SPAN_LINK_COUNT_LIMIT="0",
                                      OTEL_EVENT_ATTRIBUTE_COUNT_LIMIT="0")
        s = {x.name: x for x in spans}["everything"]
        self.assertEqual(attrs(s.attributes), {"text": "Zażółć", "empty": ""})
        self.assertEqual(s.dropped_attributes_count, 15)
        self.assertEqual((len(s.events), s.dropped_events_count, len(s.links), s.dropped_links_count), (1, 1, 0, 1))

    def test_values_are_cut_at_every_depth(self):
        spans, _, _ = self.spans_with(OTEL_SPAN_ATTRIBUTE_VALUE_LENGTH_LIMIT="0")
        s = {x.name: x for x in spans}["everything"]
        a = attrs(s.attributes)
        self.assertEqual((a["text"], a["texts"], a["map"], a["most"], a["bytes"]),
                         ("", ["", ""], {"inner": "", "n": 7}, 2**63 - 1, b""))

    def test_resource(self):
        with Backend() as b:
            self.run_program("spans", url=b.url, OTEL_RESOURCE_ATTRIBUTES="team=a%20b,service.name=x, deployment = eu ",
                             OTEL_SERVICE_NAME="named")
            a = attrs(b.messages()[0].resource_spans[0].resource.attributes)
        self.assertEqual((a["team"], a["deployment"], a["service.name"]), ("a b", "eu", "named"))

    def test_headers_gzip_and_path(self):
        with Backend() as b:
            self.run_program("spans", url="http://127.0.0.1:1", OTEL_EXPORTER_OTLP_TRACES_ENDPOINT=b.url + "/a/b",
                             OTEL_EXPORTER_OTLP_HEADERS="x-key=s%3Dcret,x-team=t", OTEL_EXPORTER_OTLP_COMPRESSION="gzip")
            _, path, headers, _ = b.requests[0]
            self.assertEqual(path, "/a/b")
            self.assertEqual((headers["x-key"], headers["x-team"], headers["Content-Encoding"]), ("s=cret", "t", "gzip"))
            self.assertEqual(len(b.spans()), 9)
        for given, path in (("/", "/v1/traces"), ("/base", "/base/v1/traces"), ("/base/?key=1", "/base/v1/traces?key=1"),
                            ("/base#part", "/base/v1/traces")):
            with Backend() as b:
                self.run_program("spans", url=b.url + given)
                self.assertEqual(b.requests[0][1], path)

    def test_started_again(self):
        """What stops one SDK does not stop the one after it."""
        with Backend() as b:
            p = self.run_program("again", url=b.url)
            self.assertEqual([s.name for s in b.spans()], ["one", "two"])
        self.assertEqual(p.stdout, "the first is over\nit is still over\n1\n")

    def test_off(self):
        for env in ({"OTEL_SDK_DISABLED": "TRUE"}, {"OTEL_TRACES_EXPORTER": "none"}, {"OTEL_TRACES_SAMPLER": "always_off"}):
            _, requests, p = self.spans_with(**env)
            self.assertEqual((requests, p.stderr), ([], ""), env)

    def test_ratio(self):
        n = 8000
        with Backend() as b:
            self.run_program("load", n, 1, url=b.url, OTEL_TRACES_SAMPLER="parentbased_traceidratio",
                             OTEL_TRACES_SAMPLER_ARG="0.25", OTEL_BSP_MAX_QUEUE_SIZE="100000")
            spans = b.spans()
        self.assertTrue(abs(len(spans) - n / 4) < 5 * (n * 0.25 * 0.75) ** 0.5, len(spans))
        for s in spans:
            self.assertGreaterEqual(int.from_bytes(s.trace_id[9:], "big"), 3 * 2**54)

    def test_nonsense_is_reported_and_ignored(self):
        spans, _, p = self.spans_with(OTEL_BSP_SCHEDULE_DELAY="soon", OTEL_TRACES_SAMPLER="mostly",
                                      OTEL_RESOURCE_ATTRIBUTES="no equals sign", OTEL_BSP_MAX_QUEUE_SIZE="-4",
                                      OTEL_EXPORTER_OTLP_HEADERS="secret-without-a-name", OTEL_EXPORTER_OTLP_TIMEOUT="-1")
        self.assertEqual(len(spans), 9)
        for name in ("SCHEDULE_DELAY", "TRACES_SAMPLER", "RESOURCE_ATTRIBUTES", "MAX_QUEUE_SIZE", "OTLP_HEADERS", "OTLP_TIMEOUT"):
            self.assertIn(name, p.stderr)
        self.assertNotIn("secret", p.stderr)

    def test_no_delay(self):
        """Each span is sent as it ends, and nothing runs in between."""
        with Backend() as b:
            with subprocess.Popen([self.program("spans"), "wait"], env=self.environment(b.url, OTEL_BSP_SCHEDULE_DELAY="0"),
                                  stderr=subprocess.PIPE, text=True) as p:
                self.assertEqual(p.stderr.readline(), "ready\n")
                until = time.monotonic() + 10 * SLOW
                while len(b.spans()) < 9 and time.monotonic() < until:
                    time.sleep(0.05)
                self.assertEqual(len(b.spans()), 9)
                before = cpu_seconds(p.pid)
                time.sleep(1)
                self.assertLess(cpu_seconds(p.pid) - before, 0.2)
                p.terminate()

    def test_batches(self):
        with Backend() as b:
            self.run_program("load", 5000, 4, url=b.url, OTEL_BSP_MAX_QUEUE_SIZE="100000", OTEL_BSP_MAX_EXPORT_BATCH_SIZE="300")
            sizes = [sum(len(ss.spans) for r in m.resource_spans for ss in r.scope_spans) for m in b.messages()]
        self.assertEqual(sum(sizes), 5000)
        self.assertLessEqual(max(sizes), 300)


class Requests(OtelTest):
    """Thousands at once, and none sees another's trace."""

    def test_trees(self):
        n = 300 if SAN else 3000
        with Backend() as b:
            self.run_program("trees", n, url=b.url, OTEL_BSP_MAX_QUEUE_SIZE="1000000", timeout=120)
            spans = b.spans()
        by_id = {s.span_id: s for s in spans}
        self.assertEqual(len(by_id), n * 6)
        self.assertEqual(len({s.trace_id for s in spans}), n)
        requests = {}
        for s in spans:
            a = attrs(s.attributes)
            requests.setdefault(a["request"], set()).add(s.trace_id)
            if s.name == "request":
                self.assertEqual(s.parent_span_id, b"")
            else:
                up = by_id[s.parent_span_id]
                self.assertEqual((up.trace_id, up.name), (s.trace_id, a["under"]))
                self.assertEqual(attrs(up.attributes)["request"], a["request"])
            broke = s.name == "risky" and a["request"] % 3 == 0
            self.assertEqual(s.status.code == trace.Status.STATUS_CODE_ERROR, broke)
        self.assertEqual({len(t) for t in requests.values()}, {1})


class Ending(OtelTest):
    """Nothing is lost, whichever way the program ends."""

    def end(self, how, rc):
        with Backend() as b:
            p = subprocess.Popen([self.program("spans"), how],
                                 env=self.environment(b.url, **(STILL_BUSY if how == "exit" else {})),
                                 stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
            if how == "wait":
                self.assertEqual(p.stderr.readline(), "ready\n")
                p.send_signal(signal.SIGTERM)
            _, err = p.communicate(timeout=30 * SLOW)
            self.assertEqual(p.returncode, rc, err)
            self.assertEqual(len(b.spans()), 9)

    def test_return(self):
        self.end("return", 0)

    def test_exit(self):
        self.end("exit", 3)

    def test_sigterm(self):
        self.end("wait", -signal.SIGTERM)

    def test_panic(self):
        self.end("panic", -signal.SIGABRT)


class BadBackends(OtelTest):
    """A backend's trouble is its own."""

    def test_retries(self):
        with Backend([503, 502, 200]) as b:
            p = self.run_program("spans", url=b.url)
            self.assertEqual((len(b.requests), p.stderr), (3, ""))
            self.assertEqual(len({r[3] for r in b.requests}), 1)
            waits = [b2[0] - a[0] for a, b2 in zip(b.requests, b.requests[1:])]
            self.assertTrue(0.45 < waits[0] < 1.8 * SLOW and 0.9 < waits[1] < 3.5 * SLOW, waits)

    def test_retry_after(self):
        with Backend([(429, {"Retry-After": "2"}, b""), 200]) as b:
            self.run_program("spans", url=b.url)
            self.assertEqual(len(b.requests), 2)
            self.assertGreater(b.requests[1][0] - b.requests[0][0], 1.9)

    def test_a_refusal_is_final(self):
        said = b"\x12\x0ebad resource x"
        for answer in (400, 401, 404, 500, (302, {"Location": "http://127.0.0.1:1/"}, b""), (400, {}, said)):
            with Backend([answer]) as b:
                p = self.run_program("spans", url=b.url)
                self.assertEqual(len(b.requests), 1, answer)
                self.assertIn("9 spans not delivered", p.stderr)
        self.assertIn("bad resource x", p.stderr)

    def test_partial_success(self):
        part = traces.ExportTraceServiceResponse()
        part.partial_success.rejected_spans = 4
        part.partial_success.error_message = "too old"
        with Backend([(200, {}, part.SerializeToString())]) as b:
            p = self.run_program("spans", url=b.url)
            self.assertEqual(len(b.requests), 1)
            self.assertIn("4 spans not delivered: too old", p.stderr)

    def test_what_a_backend_says_is_one_line_of_the_log(self):
        part = traces.ExportTraceServiceResponse()
        part.partial_success.rejected_spans = 1
        part.partial_success.error_message = "no\r\n[ERROR] forged \x1b[2J\u009b31m \u202a" + "x" * 1_000_000
        for answer in ((200, {}, part.SerializeToString()), (400, {}, b"\x12\xf4\x03" + b"a\nb\x1b\xff" * 100)):
            with Backend([answer]) as b:
                p = self.run_program("spans", url=b.url)
                self.assertEqual(p.stderr.count("\n"), 1, p.stderr[:300])
                self.assertLess(len(p.stderr), 400)
                self.assertRegex(p.stderr, r"^\[WARN\] .* not delivered: [^\x00-\x1f\x7f-\x9f]+\n$")

    def test_a_key_the_backend_repeats(self):
        said = b"unknown key: s3cret-key"
        with Backend([(401, {}, b"\x12" + bytes([len(said)]) + said)]) as b:
            p = self.run_program("spans", url=b.url, OTEL_EXPORTER_OTLP_HEADERS="authorization=Bearer%20s3cret-key")
            self.assertEqual(b.requests[0][2]["authorization"], "Bearer s3cret-key")
        self.assertIn("unknown key: ***", p.stderr)
        self.assertNotIn("s3cret", p.stderr)

    def test_garbage_that_says_200(self):
        with Backend([(200, {}, os.urandom(3000))]) as b:
            self.run_program("spans", url=b.url)
            self.assertEqual(len(b.requests), 1)

    def test_an_export_that_panics(self):
        """It is over; the ones after it go on."""
        p = self.run_program("export_panics", url="http://127.0.0.1:1")
        self.assertEqual(p.stdout, "both exports came to an end\n2\n")
        self.assertIn("an export stopped: no such day", p.stderr)

    def test_the_queue(self):
        p = self.run_program("queue", url="http://127.0.0.1:1")
        self.assertEqual(p.stdout.splitlines(), [
            "40 MB taken: no", "a small one after it: yes", "20 MB taken: yes", "20 MB more: no", "a small one: yes", "2",
            "the burst is held: yes", "and given back: yes", "20 MB again: yes",
            "taken with no shard free: no", "with one free: yes", "closed: no", "a queue of any length stays in its bytes: yes",
            "one that does not fit wakes the exporter: yes"])

    def under_load(self, url, **env):
        """200 000 spans from four threads: the work must go on, the end must
        come, memory must stay where it is."""
        n = 200_000 // (10 if SAN else 1)
        exe = self.program("load")
        t = time.monotonic()
        p = subprocess.Popen([exe, str(n), "4"], env=self.environment(url, **STILL_BUSY, **env), stdout=subprocess.PIPE,
                             stderr=subprocess.PIPE, text=True)
        out, err = p.communicate(timeout=60 * SLOW)
        self.assertEqual(p.returncode, 0, err)
        work, dropped, end = map(int, out.split())
        self.assertLess(end, 1500 * SLOW, "the end of the program waits for the backend")
        self.assertLess(time.monotonic() - t, 20 * SLOW)
        # The backend's trouble, and what is lost at the end.
        self.assertLessEqual(err.count("\n"), 2, err)
        return work, dropped, n

    def test_dead_and_slow(self):
        def hang(c):
            c.recv(65536)
            time.sleep(600)

        def drip(c):
            c.recv(65536)
            c.sendall(b"HTTP/1.1 200 OK\r\nContent-Length: 1000000\r\n\r\n")
            while True:
                c.sendall(b"x")
                time.sleep(0.05)

        def deaf(c):
            time.sleep(600)

        def slam(c):
            c.close()

        def babble(c):
            c.recv(65536)
            c.sendall(os.urandom(100000))
            c.close()

        with Backend() as b:
            healthy, _, _ = self.under_load(b.url)
        for serve in (hang, drip, deaf, slam, babble):
            with self.subTest(serve.__name__), raw_backend(serve) as url:
                work, dropped, n = self.under_load(url)
                self.assertLess(work, 2 * healthy + 300 * SLOW)
                self.assertGreater(dropped, n - 3 * 2048)
        with self.subTest("nobody there"):
            work, dropped, n = self.under_load("http://127.0.0.1:1")
            self.assertLess(work, 2 * healthy + 300 * SLOW)
            self.assertGreater(dropped, n - 3 * 2048)

    def test_memory_is_bounded(self):
        with raw_backend(lambda c: time.sleep(600)) as url:
            peaks = []
            for n in (50_000, 1_000_000):
                p = subprocess.Popen([self.program("load"), str(n // (10 if SAN else 1)), "4"],
                                     env=self.environment(url, **STILL_BUSY), stdout=subprocess.DEVNULL,
                                     stderr=subprocess.DEVNULL)
                _, status, usage = os.wait4(p.pid, 0)
                p.returncode = status
                self.assertEqual(status, 0)
                peaks.append(usage.ru_maxrss)
        self.assertLess(peaks[1], peaks[0] + 4000 * SLOW, f"peak RSS in KB for 50 000 and 1 000 000 spans: {peaks}")


class Encrypted(OtelTest):
    """Over TLS, to a backend whose certificate is checked."""

    @classmethod
    def setUpClass(cls):
        super().setUpClass()
        cls.tls = certificate(cls.dir / "tls")

    def test_trusted(self):
        with Backend(tls=self.tls) as b:
            p = self.run_program("spans", url=b.url, SSL_CERT_FILE=str(self.tls / "ca.pem"))
            self.assertEqual(p.stderr, "")
            self.assertEqual(len(b.spans()), 9)

    def test_not_trusted(self):
        with Backend(tls=self.tls) as b:
            p = self.run_program("spans", url=b.url)
            self.assertRegex(p.stderr, r"9 spans not delivered: ")
            self.assertEqual(b.requests, [])


@unittest.skipIf(COLLECTOR == "none", "no Collector")
class Collector(OtelTest):
    """An unmodified Collector takes it, and hands on what was recorded."""

    def test_through_a_collector(self):
        def plain(spans):
            """Everything but ids and times, which differ between two runs."""
            by_id = {s.span_id: s.name for s in spans}
            return sorted((s.name, by_id.get(s.parent_span_id, s.parent_span_id.hex()), s.kind, s.flags, s.trace_state,
                           sorted((k, repr(v)) for k, v in attrs(s.attributes).items()),
                           [(e.name, repr(attrs(e.attributes))) for e in s.events],
                           [(l.trace_id.hex(), l.span_id.hex(), l.trace_state, l.flags, repr(attrs(l.attributes))) for l in s.links],
                           s.status.code, s.status.message) for s in spans)

        with Backend() as direct:
            self.run_program("spans", url=direct.url)
            recorded = plain(direct.spans())
        with Backend() as self.sink, self.collector(self.sink) as urls:
            for url in urls:
                for compression in ("none", "gzip"):
                    self.sink.requests.clear()
                    p = self.run_program("spans", url=url, OTEL_EXPORTER_OTLP_COMPRESSION=compression,
                                         SSL_CERT_FILE=str(self.dir / "tls/ca.pem"))
                    self.assertEqual(p.stderr, "")
                    self.assertEqual(plain(self.sink.spans()), recorded, (url, compression))


if __name__ == "__main__":
    unittest.main()
