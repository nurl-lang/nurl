#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""Metrics against OpenTelemetry's own SDK for Python: random programs of
measurements (fixtures/metrics.nu runs them), and every data point both export.

    python -m pip install -r requirements.txt
    python test_metrics.py [Class[.test]]

NURL_SAN=1 runs the same cases under ASan/UBSan. SEED=N repeats one run.
"""
import math
import os
import random
import subprocess
import time
import unittest

from opentelemetry.exporter.otlp.proto.common.metrics_encoder import encode_metrics
from opentelemetry.metrics import CallbackOptions, Observation
from opentelemetry.proto.collector.metrics.v1 import metrics_service_pb2 as service
from opentelemetry.sdk import metrics as sdk
from opentelemetry.sdk.metrics import export, view
from opentelemetry.sdk.resources import Resource
from prometheus_client import parser as text_format
from prometheus_client.openmetrics import parser as openmetrics

import test_otel
from test_otel import Backend, attrs

DELTA, CUMULATIVE = export.AggregationTemporality.DELTA, export.AggregationTemporality.CUMULATIVE
SEED = int(os.environ.get("SEED", random.randrange(10**6)))


def temporality(which):
    falls = {sdk.UpDownCounter: CUMULATIVE, sdk.ObservableUpDownCounter: CUMULATIVE}
    rises = {"cumulative": CUMULATIVE, "delta": DELTA, "lowmemory": DELTA}[which]
    return {**falls, sdk.Counter: rises, sdk.Histogram: rises,
            sdk.ObservableCounter: CUMULATIVE if which == "lowmemory" else rises}


class Official:
    """The script, run by the Python SDK."""

    def __init__(self, which="cumulative", views=(), exponential=False):
        aggregation = {sdk.Histogram: view.ExponentialBucketHistogramAggregation()} if exponential else None
        self.reader = export.InMemoryMetricReader(temporality(which), aggregation)
        self.provider = sdk.MeterProvider([self.reader], Resource({}), views=views)
        # (A meter without a name measures nothing there.)
        self.meters = [self.provider.get_meter("-"), self.provider.get_meter("a library", "1.2")]
        self.made, self.said = [], []

    def new(self, kind, name, unit, bounds=None):
        k, (plain, library) = len(self.made), self.meters
        self.said.append([])
        tell = lambda options: [Observation(x, a) for x, a in self.said[k]]
        self.made.append((kind, {
            "counter": lambda: plain.create_counter(name, unit, "counts").add,
            "counter_f": lambda: library.create_counter(name, unit).add,
            "up_down": lambda: plain.create_up_down_counter(name, unit).add,
            "gauge": lambda: library.create_gauge(name, unit).set,
            "histogram": lambda: plain.create_histogram(name, unit, explicit_bucket_boundaries_advisory=bounds).record,
            "observe_counter": lambda: plain.create_observable_counter(name, [tell], unit),
            "observe_up_down": lambda: plain.create_observable_up_down_counter(name, [tell], unit),
            "observe_gauge": lambda: library.create_observable_gauge(name, [tell], unit),
        }[kind]()))

    def at(self, n, value, a):
        kind, measure = self.made[n]
        self.said[n].append((value, a)) if kind.startswith("observe") else measure(value, a)

    def collect(self):
        data = self.reader.get_metrics_data()
        self.said = [[] for _ in self.said]
        return points([encode_metrics(data)] if data else [])


def points(requests):
    """{(scope, metric, unit, description, what it is, attributes): the point}, times apart."""
    out = {}
    for r in requests:
        for rm in r.resource_metrics:
            for sm in rm.scope_metrics:
                for m in sm.metrics:
                    what = m.WhichOneof("data")
                    data = getattr(m, what)
                    how = (what, getattr(data, "aggregation_temporality", 0), getattr(data, "is_monotonic", False))
                    for p in data.data_points:
                        a = attrs(p.attributes)
                        key = (sm.scope.name.strip("-"), sm.scope.version, m.name, m.unit, m.description, how, tuple(sorted(a.items())))
                        assert key not in out, f"twice: {key}"
                        out[key] = p
    return out


KINDS = ["counter", "counter_f", "up_down", "gauge", "histogram", "observe_counter", "observe_up_down", "observe_gauge"]


class Script:
    """A random program of measurements."""

    def __init__(self, rng, kinds=KINDS, instruments=8, rounds=4, measurements=60, names=None):
        self.lines, self.steps = [], []
        self.instruments = []
        for n in range(instruments):
            kind = kinds[n % len(kinds)]
            name = names[n] if names else f"m{n}.{kind}"
            bounds = sorted({round(rng.uniform(-50, 200), 1) for _ in range(rng.randrange(1, 9))}) if kind == "histogram" and rng.random() < 0.5 else None
            self.instruments.append(kind)
            self.steps.append(("new", kind, name, rng.choice(["s", "By", "{thing}"]), bounds))
        totals = {}
        for _ in range(rounds):
            seen = set()
            for _ in range(rng.randrange(measurements)):
                n = rng.randrange(instruments)
                a = {k: rng.choice("xyz") for k in rng.sample("abc", rng.randrange(4))}
                kind = self.instruments[n]
                if kind.startswith("observe"):
                    # (What a callback says twice of one series is nobody's rule.)
                    if (n, tuple(sorted(a.items()))) in seen:
                        continue
                    seen.add((n, tuple(sorted(a.items()))))
                value = self.value(rng, kind)
                if kind == "observe_counter":
                    # (A callback says the whole sum, which only grows.)
                    key = (n, tuple(sorted(a.items())))
                    value = totals[key] = totals.get(key, 0) + value
                self.steps.append(("at", n, value, a))
            self.steps.append(("collect",))

    def value(self, rng, kind):
        if kind in ("counter", "observe_counter"):
            return rng.choice([0, 1, rng.randrange(1000), rng.randrange(2**40)])
        if kind in ("up_down", "observe_up_down"):
            return rng.randrange(-1000, 1000)
        if kind == "counter_f":
            return rng.choice([0.0, 0.5, rng.random() * 100])
        if kind == "histogram":
            # (Python's API refuses one below zero.)
            return rng.choice([0.0, 1.0, float(rng.randrange(220)), rng.uniform(0, 12000), rng.lognormvariate(0, 4)])
        return rng.uniform(-100, 100)

    def text(self):
        out = []
        for s in self.steps:
            if s[0] == "new":
                out.append(" ".join(["new", *s[1:4]]) + (" " + ",".join(map(repr, s[4])) if s[4] else ""))
            elif s[0] == "at":
                # (In any order: it is one series all the same.)
                a = list(s[3].items())
                random.shuffle(a)
                out.append(f"at {s[1]} {s[2]!r}" + (" " + ",".join(f"{k}={v}" for k, v in a) if a else ""))
            else:
                out.append("collect")
        return "\n".join(out) + "\n"


class MetricsTest(test_otel.OtelTest):
    def nurl(self, script, *args, **env):
        """What each `collect` of the script exported."""
        path = self.dir / "script.txt"
        path.write_text(script.text() if isinstance(script, Script) else script)
        with Backend() as b:
            p = subprocess.run([self.program("metrics"), str(path), *args], timeout=60 * test_otel.SLOW, text=True,
                               capture_output=True, env=self.environment(b.url, **env))
            self.assertEqual((p.returncode, p.stderr), (0, ""))
        self.stdout = p.stdout
        self.requests = [service.ExportMetricsServiceRequest.FromString(body) for _, path, _, body in b.requests
                         if path == "/v1/metrics"]
        return [points([r]) for r in self.requests]

    def official(self, script, **how):
        o, out = Official(**how), []
        for s in script.steps:
            if s[0] == "collect":
                out.append(o.collect())
            else:
                getattr(o, s[0])(*s[1:])
        return out

    def assert_point(self, key, got, want):
        for field in ("as_int", "count", "zero_count"):
            if hasattr(want, field):
                self.assertEqual(getattr(got, field), getattr(want, field), (key, field))
        for field in ("as_double", "sum", "min", "max"):
            if hasattr(want, field):
                self.assertTrue(math.isclose(getattr(got, field), getattr(want, field), rel_tol=1e-9, abs_tol=1e-9),
                                (key, field, getattr(got, field), getattr(want, field)))
        if hasattr(want, "explicit_bounds"):
            self.assertEqual((list(got.bucket_counts), list(got.explicit_bounds)),
                             (list(want.bucket_counts), list(want.explicit_bounds)), key)
        if hasattr(want, "positive"):
            # The official one is not always as fine as the specification asks
            # (a zero that comes first keeps it at scale 0). So: ours is as
            # fine as may be, and made as coarse as theirs it is theirs.
            coarser = got.scale - want.scale
            self.assertGreaterEqual(coarser, 0, key)
            spread = []
            for side in ("positive", "negative"):
                mine = self.buckets(getattr(got, side))
                same = {}
                for k, n in mine.items():
                    same[k >> coarser] = same.get(k >> coarser, 0) + n
                self.assertEqual(same, self.buckets(getattr(want, side)), (key, side))
                spread.append(max(mine) - min(mine) + 1 if mine else 0)
            self.assertLessEqual(max(spread), 160, key)
            self.assertTrue(got.scale == 20 or max(spread) >= 80, (key, got.scale, spread))
        self.assertGreaterEqual(got.time_unix_nano, got.start_time_unix_nano)

    @staticmethod
    def buckets(side):
        """Empty buckets at the ends are how a side is written, not what it holds."""
        return {side.offset + k: n for k, n in enumerate(side.bucket_counts) if n}

    def assert_same(self, script, args=(), env=None, **how):
        want = [r for r in self.official(script, **how) if r]
        got = self.nurl(script, *args, **(env or {}))
        # (The last one is what the end of the program sends again.)
        self.assertEqual(len(got), len(want) + (len(got) > len(want)), f"SEED={SEED}")
        for k, w in enumerate(want):
            self.assertEqual(set(got[k]), set(w), f"SEED={SEED} collection {k}")
            for key in w:
                try:
                    self.assert_point(key, got[k][key], w[key])
                except AssertionError as e:
                    raise AssertionError(f"SEED={SEED} collection {k}\n{got[k][key]}\n{w[key]}\n{script.text()}") from e


class AsOfficial(MetricsTest):
    """What this package exports is what OpenTelemetry's own SDK does."""

    def programs(self, **how):
        return [Script(random.Random(SEED + n), **how) for n in range(12)]

    def test_cumulative(self):
        for s in self.programs():
            self.assert_same(s)

    def test_delta(self):
        for s in self.programs():
            self.assert_same(s, env={"OTEL_EXPORTER_OTLP_METRICS_TEMPORALITY_PREFERENCE": "Delta"}, which="delta")

    def test_low_memory(self):
        for s in self.programs()[:3]:
            self.assert_same(s, env={"OTEL_EXPORTER_OTLP_METRICS_TEMPORALITY_PREFERENCE": "LowMemory"}, which="lowmemory")

    def test_exponential(self):
        for s in self.programs(kinds=["histogram"], instruments=3, measurements=200):
            self.assert_same(s, env={"OTEL_EXPORTER_OTLP_METRICS_DEFAULT_HISTOGRAM_AGGREGATION":
                                     "base2_exponential_bucket_histogram"}, exponential=True)

    def test_views(self):
        views = [view.View(instrument_name="one.x", name="first.one", description="renamed", attribute_keys={"b"}),
                 view.View(instrument_name="*.?wo", aggregation=view.DropAggregation())]
        for s in self.programs(kinds=["counter", "histogram", "observe_up_down"], instruments=3,
                               names=["one.x", "x.two", "three.y"]):
            self.assert_same(s, args=["views"], views=views)


class Prometheus(MetricsTest):
    """What Prometheus' own client reads in a scrape is what is exported."""

    def test_scrapes(self):
        for n in range(6):
            script = Script(random.Random(SEED + n), rounds=1, measurements=200)
            got = self.nurl(script.text().replace("collect\n", "scrape\ncollect\n"))[:1]
            for parse, text in zip((text_format, openmetrics), self.stdout.split("|\n")):
                with self.subTest(n, seed=SEED, format=parse.__name__):
                    self.assertEqual(self.samples(parse.text_string_to_metric_families(text)),
                                     self.expected(got, parse is openmetrics))

    @staticmethod
    def samples(families):
        out, names = {}, set()
        for f in families:
            assert f.name not in names, f"twice: {f.name}"
            names.add(f.name)
            for s in f.samples:
                key = (s.name, tuple(sorted(s.labels.items())))
                assert key not in out, f"twice: {key}"
                out[key] = s.value
        return out

    @staticmethod
    def expected(collections, strict):
        out = {}
        unit_words = {"s": "_seconds", "By": "_bytes", "{thing}": ""}
        for (scope, version, name, unit, _, (what, _, rises), a), p in (item for c in collections for item in c.items()):
            name = name.replace(".", "_") + unit_words[unit]
            labels = dict(a) | ({"otel_scope_name": scope, "otel_scope_version": version} if scope else {})
            put = lambda suffix, value, **more: out.__setitem__((name + suffix, tuple(sorted((labels | more).items()))), value)
            if what == "histogram":
                # (OpenMetrics has no sum where a bucket is below zero.)
                if not strict or not p.explicit_bounds or p.explicit_bounds[0] >= 0:
                    put("_sum", p.sum)
                    put("_count", p.count)
                below = 0
                for bound, n in zip([*p.explicit_bounds, math.inf], p.bucket_counts):
                    below += n
                    put("_bucket", below, le="+Inf" if bound == math.inf else repr(bound))
            else:
                put("_total" if rises else "", p.as_int if p.WhichOneof("value") == "as_int" else p.as_double)
        return {k: float(v) for k, v in out.items()}


class Limits(MetricsTest):
    def test_series(self):
        """Three series, and one for all the rest; nothing is lost."""
        got, = self.nurl("new histogram three.x s\n" + "".join(f"at 0 {n}.5 a={n % 10}\n" for n in range(100)), "views")
        by = {dict(key[-1]).get("a", "the rest"): p for key, p in got.items()}
        self.assertEqual({k: (p.count, p.sum) for k, p in by.items()}, {
            "0": (10, 455.0), "1": (10, 465.0), "2": (10, 475.0), "the rest": (70, 5000.0 - 455 - 465 - 475)})
        self.assertIn(("otel.metric.overflow", True), [a for key in got for a in key[-1]])

    def test_a_series_a_thousand_times(self):
        """The usual limit: 2000 series and the rest."""
        got, = self.nurl("new counter c s\n" + "".join(f"at 0 1 a={n}\n" for n in range(2500)))
        rest = [p.as_int for key, p in got.items() if dict(key[-1]).get("otel.metric.overflow")]
        self.assertEqual((len(got), sum(p.as_int for p in got.values()), rest), (2001, 2500, [500]))

    def test_batches(self):
        script = Script(random.Random(SEED), rounds=1, measurements=200)
        whole, = self.nurl(script)[:1]
        self.nurl(script, OTEL_METRIC_EXPORT_MAX_BATCH_SIZE="7")
        sizes = [sum(len(getattr(m, m.WhichOneof("data")).data_points) for rm in r.resource_metrics for sm in rm.scope_metrics
                     for m in sm.metrics) for r in self.requests]
        once = sizes[:-(-len(whole) // 7)]
        self.assertEqual((sum(once), max(once), min(once[:-1] or [7])), (len(whole), min(7, len(whole)), 7))


@unittest.skipIf(test_otel.COLLECTOR == "none", "no Collector")
class Collector(MetricsTest):
    def test_through_a_collector(self):
        """It takes every kind of metric, and hands on what was measured."""
        script = Script(random.Random(SEED), rounds=1, measurements=300)
        want = self.official(script)[0]
        path = self.dir / "script.txt"
        path.write_text(script.text())
        with Backend() as sink, self.collector(sink) as (url, _):
            p = subprocess.run([self.program("metrics"), str(path)], env=self.environment(url), capture_output=True, text=True,
                               timeout=60 * test_otel.SLOW)
            self.assertEqual((p.returncode, p.stderr), (0, ""))
            got = points([service.ExportMetricsServiceRequest.FromString(sink.requests[0][3])])
        self.assertEqual(set(got), set(want))
        for key in want:
            self.assert_point(key, got[key], want[key])


if __name__ == "__main__":
    unittest.main()
