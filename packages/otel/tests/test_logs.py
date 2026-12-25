#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""Log records: what fixtures/logs.nu says, decoded with OpenTelemetry's own
protobuf bindings and compared field by field, and what it writes to standard
error, with this package and without.

    python -m pip install -r requirements.txt
    python test_logs.py [Class[.test]]

NURL_SAN=1 runs the same cases under ASan/UBSan.
"""
import time
import unittest

from opentelemetry.proto.collector.logs.v1 import logs_service_pb2 as service

import test_otel
from test_otel import Backend, attrs

SAID = """[INFO]  outside any trace
[WARN]  nearly full disk=/var share=93 %
[ERROR] 3 of 7 failed
{"level":"debug","msg":"a \\"quoted\\" line","path":"c:\\\\x"}
"""


def records(backend):
    """[(scope, record)], in the order they were taken in."""
    out = []
    for _, path, _, body in backend.requests:
        if path == "/v1/logs":
            m = service.ExportLogsServiceRequest.FromString(body)
            assert m.SerializeToString(deterministic=True)
            out += [((sl.scope.name, sl.scope.version), r) for rl in m.resource_logs for sl in rl.scope_logs for r in sl.log_records]
    return out


class Recorded(test_otel.OtelTest):
    def said(self, *args, **env):
        with Backend() as b:
            began = time.time_ns()
            p = self.run_program("logs", *args, url=b.url, **env)
            self.took = began, time.time_ns()
            self.backend = b
            return p

    def check_kinds(self, found, work):
        """`work`: the span's context the lines were said in."""
        here = (work.trace_id, work.span_id, work.flags & 255)
        nowhere = (b"", b"", 0)
        there = (bytes.fromhex("4bf92f3577b34da6a3ce929d0e0e4736"), bytes.fromhex("00f067aa0ba902b7"), 0)
        plain, library = ("", ""), ("fixture.library", "2.0")
        got = sorted((scope, r.severity_number, r.severity_text, r.body.string_value, r.event_name, sorted(attrs(r.attributes).items()),
                      (r.trace_id, r.span_id, r.flags), r.dropped_attributes_count) for scope, r in found)
        self.assertEqual(got, sorted([
            (plain, 9, "INFO", "outside any trace", "", [], nowhere, 0),
            (plain, 13, "WARN", "nearly full", "", [("disk", "/var"), ("share", "93 %")], here, 0),
            (plain, 17, "ERROR", "3 of 7 failed", "", [], here, 0),
            (plain, 5, "DEBUG", 'a "quoted" line', "", [("path", "c:\\x")], here, 0),
            (library, 21, "FATAL", "an event", "disk.full",
             [("disk.free", 0), ("disk.readonly", True), ("disk.wear", 0.25)], there, 0),
            (plain, 0, "", "half of \ufffd", "", [("long", "0123456789"), ("one more", "")], here, 0)]))

    def test_every_field(self):
        p = self.said()
        self.assertEqual(p.stderr, SAID)
        found = records(self.backend)
        work, = self.backend.spans()
        self.check_kinds(found, work)
        for _, r in found:
            self.assertTrue(self.took[0] <= r.observed_time_unix_nano <= self.took[1])
            self.assertEqual(r.time_unix_nano, 1500000000000000001 if r.event_name else r.observed_time_unix_nano)

    def test_off(self):
        """The lines are the same; nothing is sent."""
        for off in {"OTEL_LOGS_EXPORTER": "none"}, {"OTEL_SDK_DISABLED": "true"}:
            self.assertEqual(self.said(**off).stderr, SAID)
            self.assertEqual(records(self.backend), [])

    def test_without_traces(self):
        """A record still names the trace its `ctx` does."""
        self.said(OTEL_TRACES_EXPORTER="none")
        self.assertEqual(sorted(r.body.string_value for _, r in records(self.backend) if r.trace_id), ["an event"])

    def test_limits(self):
        self.said(OTEL_LOGRECORD_ATTRIBUTE_COUNT_LIMIT="1", OTEL_LOGRECORD_ATTRIBUTE_VALUE_LENGTH_LIMIT="4")
        by = {r.body.string_value: r for _, r in records(self.backend)}
        self.assertEqual((attrs(by["half of \ufffd"].attributes), by["half of \ufffd"].dropped_attributes_count), ({"long": "0123"}, 1))
        self.assertEqual((attrs(by["nearly full"].attributes), by["nearly full"].dropped_attributes_count), ({"disk": "/var"}, 1))

    def test_many_at_once(self):
        """From eight threads: each record is in its own span, none is lost or
        mixed up while the queue has room, and none is lost uncounted."""
        n = 8000
        p = self.said(str(n), OTEL_BLRP_MAX_QUEUE_SIZE=str(2 * n), OTEL_BSP_MAX_QUEUE_SIZE=str(2 * n))
        self.assertEqual(p.stdout, "0\n")
        spans = {(s.trace_id, s.span_id): s.name for s in self.backend.spans()}
        found = [r for _, r in records(self.backend)]
        self.assertEqual(sorted(int(r.body.string_value) for r in found), list(range(n)))
        for r in found:
            self.assertEqual(spans[r.trace_id, r.span_id], r.body.string_value)
        p = self.said(str(n), OTEL_BLRP_MAX_QUEUE_SIZE="100", OTEL_BLRP_SCHEDULE_DELAY="60000", OTEL_BLRP_MAX_EXPORT_BATCH_SIZE="100",
                      OTEL_TRACES_EXPORTER="none")
        self.assertEqual(len(records(self.backend)) + int(p.stdout), n)

    def test_a_backend_in_trouble(self):
        """What the exporter says of it is not exported to it."""
        with Backend([400]) as b:
            p = self.run_program("logs", url=b.url, OTEL_BLRP_SCHEDULE_DELAY="1")
            time.sleep(0.2)
            told = [r.body.string_value for _, r in records(b)]
        self.assertIn("log records not delivered", p.stderr)
        self.assertFalse([t for t in told if "otel" in t], told)

    @unittest.skipIf(test_otel.COLLECTOR == "none", "no Collector")
    def test_through_a_collector(self):
        with Backend() as sink, self.collector(sink) as (url, _):
            self.run_program("logs", url=url)
            work, = sink.spans()
            self.check_kinds(records(sink), work)


if __name__ == "__main__":
    unittest.main()
