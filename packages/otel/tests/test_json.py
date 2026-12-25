#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""OTLP in JSON: read back with OpenTelemetry's own bindings it is the same
request as the one in protobuf, and an unmodified Collector takes it.

    python -m pip install -r requirements.txt
    python test_json.py [Class[.test]]

NURL_SAN=1 runs the same cases under ASan/UBSan.
"""
import base64
import gzip
import json
import math
import random
import subprocess
import unittest

from google.protobuf import json_format
from opentelemetry.proto.collector.logs.v1 import logs_service_pb2 as logs
from opentelemetry.proto.collector.metrics.v1 import metrics_service_pb2 as metrics
from opentelemetry.proto.collector.trace.v1 import trace_service_pb2 as traces

import test_logs
import test_metrics
import test_otel
from test_otel import Backend, attrs

REQUESTS = {"Traces": traces.ExportTraceServiceRequest, "Metrics": metrics.ExportMetricsServiceRequest,
            "Logs": logs.ExportLogsServiceRequest}


def once(pairs):
    """An object, each key in it once."""
    d = dict(pairs)
    assert len(d) == len(pairs), pairs
    return d


def from_json(message, text):
    """The request `text` is. OTLP writes ids in hex, where protobuf's own JSON has base64."""
    def walk(x):
        if isinstance(x, list):
            return [walk(v) for v in x]
        if isinstance(x, dict):
            return {k: base64.b64encode(bytes.fromhex(v)).decode() if k in ("traceId", "spanId", "parentSpanId") else walk(v)
                    for k, v in x.items()}
        return x
    whole = json.loads(text, object_pairs_hook=once)
    check_types(whole)
    return json_format.ParseDict(walk(whole), REQUESTS[message]())


def check_types(x, key=""):
    """What json_format is lenient about and OTLP is not: 64-bit numbers are
    strings, enums numbers, and no name has an underscore."""
    if isinstance(x, list):
        for v in x:
            check_types(v, key)
    elif isinstance(x, dict):
        for k, v in x.items():
            assert "_" not in k, k
            check_types(v, k)
    elif key.endswith("UnixNano") or key in ("intValue", "asInt", "count", "zeroCount", "bucketCounts"):
        assert isinstance(x, str), (key, x)
    elif key in ("kind", "code", "severityNumber", "aggregationTemporality", "flags", "scale", "offset"):
        assert isinstance(x, int), (key, x)


class Same(test_otel.OtelTest):
    def json_of(self, message, request):
        path = self.dir / "request.bin"
        path.write_bytes(request)
        p = subprocess.run([self.program("json"), message, str(path)], capture_output=True, timeout=60 * test_otel.SLOW)
        self.assertEqual((p.returncode, p.stderr), (0, b""))
        return p.stdout.decode("utf-8")

    def same(self, message, request):
        self.assertEqual(from_json(message, self.json_of(message, request)), REQUESTS[message].FromString(request))

    def test_what_programs_send(self):
        script = self.dir / "script.txt"
        script.write_text(test_metrics.Script(random.Random(test_metrics.SEED), measurements=300).text())
        for program, args in (("spans", ()), ("logs", ()), ("metrics", (script,)), ("metrics", (script, "views"))):
            with self.subTest(program), Backend() as b:
                self.run_program(program, *args, url=b.url)
                names = {"/v1/traces": "Traces", "/v1/metrics": "Metrics", "/v1/logs": "Logs"}
                self.assertTrue(b.requests)
                for _, path, _, body in b.requests:
                    self.same(names[path], body)

    def test_odd_values(self):
        m = traces.ExportTraceServiceRequest()
        s = m.resource_spans.add().scope_spans.add().spans.add(name='"\\/\b\f\n\r\t\x00\x1f\x7fż€😀', trace_state="a=1")
        s.trace_id, s.span_id, s.flags = bytes(range(16)), b"\xff" * 8, 0xffffffff
        s.start_time_unix_nano = 2**63 - 1
        for n, x in enumerate((0.0, -0.0, 1e300, 5e-324, -1.5, math.inf, -math.inf, 0.1)):
            s.attributes.add(key=f"d{n}").value.double_value = x
        for n, x in enumerate((0, -1, 2**63 - 1, -2**63)):
            s.attributes.add(key=f"i{n}").value.int_value = x
        s.attributes.add(key="nothing").value.SetInParent()
        s.attributes.add(key="bytes").value.bytes_value = bytes(range(256))
        inner = s.attributes.add(key="deep").value
        for _ in range(8):
            inner.array_value.values.add().string_value = "x"
            pair = inner.array_value.values.add().kvlist_value.values.add(key="k")
            inner = pair.value
        inner.bool_value = False
        # (Fields of one kind that do not stand together.)
        parts = [m.resource_spans[0].scope_spans[0].spans[0].SerializeToString()]
        again = traces.ExportTraceServiceRequest.FromString(m.SerializeToString()).resource_spans[0].scope_spans[0].spans[0]
        more = type(s)()
        more.events.add(name="between")
        late = type(s)()
        late.attributes.add(key="late").value.string_value = "after an event"
        parts += [more.SerializeToString(), late.SerializeToString()]
        again.ParseFromString(b"".join(parts))
        m.resource_spans[0].scope_spans[0].spans[0].CopyFrom(again)
        field = lambda tag, body: bytes([tag]) + self.varint(len(body)) + body
        self.same("Traces", field(10, field(18, field(18, b"".join(parts)))))
        self.same("Traces", b"")
        self.same("Logs", field(10, b""))

    @staticmethod
    def varint(n):
        out = b""
        while n > 127:
            out, n = out + bytes([n & 127 | 128]), n >> 7
        return out + bytes([n])


class Sent(test_logs.Recorded):
    """The whole way: configured by OTEL_EXPORTER_OTLP_PROTOCOL."""
    JSON = {"OTEL_EXPORTER_OTLP_PROTOCOL": "http/json"}

    # (The cases of test_logs are run there.)
    test_every_field = test_off = test_without_traces = test_limits = test_many_at_once = test_a_backend_in_trouble = None
    test_through_a_collector = None

    def test_request(self):
        for compression in "none", "gzip":
            with Backend() as b:
                p = self.run_program("logs", url=b.url, OTEL_EXPORTER_OTLP_COMPRESSION=compression, **self.JSON)
                self.assertEqual(p.stderr, test_logs.SAID)
                texts = {}
                for _, path, headers, body in b.requests:
                    self.assertEqual(headers["Content-Type"], "application/json")
                    texts[path] = gzip.decompress(body) if compression == "gzip" else body
                span, = from_json("Traces", texts["/v1/traces"]).resource_spans[0].scope_spans[0].spans
                found = [((sl.scope.name, sl.scope.version), r) for rl in from_json("Logs", texts["/v1/logs"]).resource_logs
                         for sl in rl.scope_logs for r in sl.log_records]
                self.check_kinds(found, span)

    def test_answers(self):
        ok = {"Content-Type": "application/json"}
        for body, said in (
                (b'{"partialSuccess":{"rejectedLogRecords":"2","errorMessage":"too old"}}', "otel: 2 log records not delivered: too old"),
                (b'{"partialSuccess":{"rejectedLogRecords":3}}', "otel: 3 log records not delivered: "),
                (b'{"partialSuccess":{"rejectedLogRecords":"999"}}', "otel: 6 log records not delivered: "),
                (b'{"partialSuccess":{"errorMessage":"use another field"}}', "otel: 0 log records not delivered: use another field"),
                (b'{"partialSuccess":{}}', ""), (b"{}", ""), (b"", ""), (b"nonsense", ""), (b'{"partialSuccess":[1]}', ""), (b"[" * 5000, "")):
            with self.subTest(body[:80]), Backend([(200, ok, body)]) as b:
                p = self.run_program("logs", url=b.url, OTEL_TRACES_EXPORTER="none", **self.JSON)
                self.assertEqual(p.stderr.removeprefix(test_logs.SAID).replace("[WARN]  ", "").strip(), said.strip())
        with Backend([(400, ok, b'{"code":3,"message":"no such field"}')]) as b:
            p = self.run_program("logs", url=b.url, OTEL_TRACES_EXPORTER="none", **self.JSON)
            self.assertIn("the backend answered 400: no such field", p.stderr)

    @unittest.skipIf(test_otel.COLLECTOR == "none", "no Collector")
    def test_a_collector_takes_it(self):
        with Backend() as sink, self.collector(sink) as (url, _):
            self.run_program("logs", url=url, **self.JSON)
            work, = sink.spans()
            self.check_kinds(test_logs.records(sink), work)
            script = test_metrics.Script(random.Random(test_metrics.SEED), rounds=1, measurements=300)
            path = self.dir / "script.txt"
            path.write_text(script.text())
            got = []
            for how in self.JSON, {}:
                sink.requests.clear()
                self.run_program("metrics", path, url=url, OTEL_TRACES_EXPORTER="none", **how)
                got.append(test_metrics.points([metrics.ExportMetricsServiceRequest.FromString(sink.requests[0][3])]))
            self.assertEqual(set(got[0]), set(got[1]))
            for key, p in got[0].items():
                p.start_time_unix_nano = got[1][key].start_time_unix_nano
                p.time_unix_nano = got[1][key].time_unix_nano
                self.assertEqual(p, got[1][key])


if __name__ == "__main__":
    unittest.main()
