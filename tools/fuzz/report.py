#!/usr/bin/env python3
# tools/fuzz/report.py — render FUZZRESULTS.md from fuzzer run summaries.
#
# Inputs:
#   * one or more run-summary JSON files (written by fuzz.sh /
#     fuzz_parsers.py via FUZZ_SUMMARY / --summary)
#   * tools/fuzz/FINDINGS.json — the curated findings log
#
# Output: FUZZRESULTS.md at the repo root — committed by the fuzz
# workflow after every run, exactly like bench.yml commits bench/RESULTS.md,
# so the repository always carries the latest fuzzing evidence.
#
# Usage:  report.py [--out FUZZRESULTS.md] summary1.json [summary2.json ...]

import argparse
import collections
import datetime
import json
import os
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

FAMILY_DESC = {
    "differential-int":
        "`gen.py` — random integer/float expression trees with a Python "
        "oracle; compiled at `-O0` and `-O2`, both outputs must equal the "
        "oracle bit for bit",
    "differential-struct":
        "`genprog.py` — whole structural programs (enums with N-ary mixed "
        "payloads, match guards/or-patterns/literal constraints, struct "
        "field writes, nested aggregates and struct-payload enums, generic "
        "functions and generic structs, `?T` / `!T E` with `\\` "
        "propagation, traits with default methods and bounds, closures, "
        "while/foreach with `break`/`continue`, defer, `% Drop`, "
        "string/Vec/slice ownership incl. containers of structs, helper "
        "calls, recursion) with a statement-level oracle; `-O0` vs `-O2` vs "
        "oracle, plus an ASan+LSan leg and a wasm32-wasi/wasmtime leg on "
        "sampled seeds",
    "reject-inverse":
        "`genreject.py` — the inverse oracle: programs that are ownership "
        "violations by construction (alias double free, use after move, "
        "loop-carried free, iterator invalidation), crossed with every "
        "context the language offers (`?` arms, loops, foreach, bare "
        "blocks, defers, `??` arms, helpers, generic bodies, trait methods, "
        "closure bodies) and nested. Each MUST be rejected, with the "
        "diagnostic that violation deserves — a program that compiles, or "
        "one rejected for an unrelated reason, is the finding",
    "library-differential":
        "`libdiff.py` — library functions on generated inputs (numbers, text, "
        "dates, zones, JSON, YAML, TOML, XML, CBOR, MessagePack, CSV, deflate, "
        "regular expressions, containers) against Python's own answers",
    "type-matrix":
        "`typematrix.py` — every construct with a value of every type in "
        "every one of its places: what nurlc accepts, `llvm-as` and clang "
        "accept; what it refuses has a position, the source line and a "
        "caret, and the program compiles once the code its message says to "
        "write stands in the value's place",
    "altered-programs":
        "`alter.py` — programs of the tree with one word replaced, put in, "
        "left out, doubled or swapped, or the file cut there: what nurlc "
        "accepts, `llvm-as` and clang accept; what it refuses has a "
        "position, the source line and a caret",
    "parser-mutational":
        "`fuzz_parsers.py` — mutated seeds, real captures and generated "
        "message streams for the untrusted-input parsers against an "
        "ASan+UBSan+LSan harness: the data formats (x509/DER with "
        "structure-aware TLV mutation, CSR, PEM, cbor, msgpack, json, yaml, "
        "xml, toml) and the network-facing protocol stacks, driven over "
        "loopback where the real code reads a socket (HTTP/1.1 server and "
        "client, HTTP/2 + HPACK, HTTP/3 frames + QPACK, TLS records + "
        "ClientHello / ServerHello / Certificate chain, WebSocket incl. "
        "permessage-deflate, MQTT, multipart, URL / query / cookie); any "
        "crash / OOB / UB / leak / oversized allocation / hang is a finding",
}


def sh(cmd):
    return subprocess.run(cmd, shell=True, capture_output=True, text=True,
                          cwd=ROOT).stdout.strip()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=os.path.join(ROOT, "FUZZRESULTS.md"))
    ap.add_argument("--expect", action="append", default=[],
                    help="FAMILY or FAMILY=N: a family that must have a summary, or N of them: "
                         "with fewer the run is reported as incomplete")
    ap.add_argument("summaries", nargs="*")
    args = ap.parse_args()

    runs = []
    for p in args.summaries:
        try:
            with open(p) as fh:
                runs.append(json.load(fh))
        except (OSError, ValueError) as e:
            print(f"report.py: skipping {p}: {e}", file=sys.stderr)

    with open(os.path.join(ROOT, "tools/fuzz/FINDINGS.json")) as fh:
        findings_log = json.load(fh)["findings"]

    commit = sh("git rev-parse --short HEAD") or "unknown"
    version = sh("git describe --tags --always") or commit
    today = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%d")

    total_findings = sum(r.get("findings", 0) + r.get("buildfail", 0) for r in runs)
    # (A leg that did not end wrote no summary: it was not clean.)
    got = collections.Counter(r.get("family") for r in runs)
    absent = [f for f, _, n in (e.partition("=") for e in args.expect) if got[f] < int(n or 1)]
    status = "✅ **clean** — no findings" if total_findings == 0 else \
        f"❌ **{total_findings} finding(s)** — reproducers in `tools/fuzz/failures/` (workflow artifact)"
    if absent:
        status = (f"❌ **incomplete** — no result from a leg of {', '.join(f'`{f}`' for f in absent)}; "
                  f"{total_findings} finding(s) in the rest")

    lines = []
    a = lines.append
    a("# NURL fuzzing results")
    a("")
    a("> AUTO-GENERATED by `tools/fuzz/report.py` — refreshed and committed by")
    a("> [`fuzz.yml`](.github/workflows/fuzz.yml) after every scheduled/manual run,")
    a("> the same way `bench.yml` commits the benchmark numbers. Do not edit by hand;")
    a("> curate the findings log in [`tools/fuzz/FINDINGS.json`](tools/fuzz/FINDINGS.json).")
    a("")
    a(f"_Last run: **{today}** · toolchain `{version}` · commit `{commit}`_")
    a("")
    a(f"**Latest run:** {status}")
    a("")
    a("| family | configuration | executions | pass | findings | sanitized runs | wasm runs |")
    a("|---|---|---:|---:|---:|---:|---:|")
    for r in runs:
        fam = r.get("family", "?")
        if fam.startswith("parser"):
            tg = r.get("targets") or {}
            if r.get("minutes"):
                cfg = f"{r['minutes']:g} min × {len(tg)} targets, rng-seed={r.get('seed_start')}"
            else:
                cfg = f"iters={r.get('size')} rng-seed={r.get('seed_start')}"
            execs = r.get("size", 0)
        elif fam == "type-matrix":
            cures = r.get("cures") or {}
            cfg = f"{r.get('accepted')} accepted, {r.get('rejected')} rejected, {cures.get('mended', 0)} mended"
            execs = r.get("executions", 0)
        elif fam == "library-differential":
            cfg = f"seed {r.get('seed_start')}, {len(r.get('groups') or {})} groups"
            if r.get("missing"):
                cfg += f", without {', '.join(r['missing'])}"
            execs = r.get("executions", 0)
        elif fam == "reject-inverse":
            cfg = (f"seeds {r.get('seed_start')}–"
                   f"{r.get('seed_start', 1) + r.get('seed_count', 0) - 1}, "
                   f"depth={r.get('depth')}")
            execs = r.get("seed_count", 0)
        else:
            cfg = (f"seeds {r.get('seed_start')}–"
                   f"{r.get('seed_start', 1) + r.get('seed_count', 0) - 1}, "
                   f"size={r.get('size')}, depth={r.get('depth')}")
            execs = r.get("seed_count", 0)
        bad = r.get("findings", 0) + r.get("buildfail", 0)
        a(f"| `{fam}` | {cfg} | {execs} | {r.get('pass', 0)} | {bad} | "
          f"{r.get('san_runs', 0)} | {r.get('wasm_runs', 0)} |")
    a("")
    # Per-target breakdown of the parser legs (summaries that carry one).
    per = {}
    for r in runs:
        for t, v in (r.get("targets") or {}).items():
            acc = per.setdefault(t, {"execs": 0, "minutes": 0.0, "findings": 0})
            acc["execs"] += v.get("execs", 0)
            acc["minutes"] += v.get("minutes", 0.0)
            acc["findings"] += v.get("findings", 0)
    if per:
        a("Parser targets (all `parser-mutational` legs of this run):")
        a("")
        a("| target | executions | minutes | findings |")
        a("|---|---:|---:|---:|")
        for t in sorted(per):
            v = per[t]
            a(f"| `{t}` | {v['execs']} | {v['minutes']:.1f} | {v['findings']} |")
        a("")
    a("## What each family probes")
    a("")
    for fam, desc in FAMILY_DESC.items():
        a(f"- **`{fam}`** — {desc}.")
    a("")
    a("A **finding** is any of: output divergence from the oracle at either")
    a("opt level or on the wasm32-wasi leg (a third, independent execution")
    a("environment run under wasmtime), a build failure on a generated")
    a("(always-valid) program, a nonzero exit, a hang, or an")
    a("ASan/LSan/UBSan report. Reproducers are")
    a("uploaded as workflow artifacts and land in `tools/fuzz/failures/`.")
    a("")
    a("The inverse family reads the other way round: its programs are invalid")
    a("by construction, so a **compile that succeeds** is the finding, as is a")
    a("rejection carrying the wrong diagnostic.")
    a("")
    a("Every finding is **shrunk before it is filed**: `tools/fuzz/reduce.py`")
    a("deletes statements while the same failure survives, so the artifact")
    a("carries a `*.min.nu` of a few dozen lines next to the full seed. The")
    a("property it reduces against is fingerprinted from the original failure")
    a("(the normalised error message, the ASan report kind, or the specific")
    a("expectation that disagreed), so the reducer cannot drift onto an")
    a("unrelated breakage it introduced itself. Oracle mismatches reduce")
    a("through `genprog.py --selfcheck`, which puts each expected value inside")
    a("the program next to the expression that produces it — the external")
    a("oracle file cannot survive line deletion, and a self-checking program")
    a("can.")
    a("")
    a("## Findings log — real bugs the fuzzers have caught")
    a("")
    a("| date | family | severity | finding | status |")
    a("|---|---|---|---|---|")
    for f in findings_log:
        a(f"| {f['date']} | `{f['family']}` | {f['severity']} | {f['title']} | {f['status']} |")
    a("")
    a("## Running locally")
    a("")
    a("```bash")
    a("./build.sh --no-tests")
    a("tools/fuzz/fuzz.sh 1 500                        # integer differential")
    a("FUZZ_GEN=struct FUZZ_SAN_EVERY=5 FUZZ_WASM_EVERY=5 \\")
    a("    tools/fuzz/fuzz.sh 1 300 14 3               # structural + sanitizer + wasm legs")
    a("FUZZ_GEN=reject tools/fuzz/fuzz.sh 1 400 0 3   # inverse oracle")
    a("tools/fuzz/fuzz_parsers.sh 1 4000 8             # parser mutational (all targets)")
    a("FUZZ_FORMATS=http1,h2,tls FUZZ_MINUTES=10 FUZZ_JOBS=2 \\")
    a("    tools/fuzz/fuzz_parsers.sh 1 0 8            # time-budgeted, per target")
    a("")
    a("# reproduce and shrink one seed by hand")
    a("python3 tools/fuzz/genprog.py 684 --selfcheck > bug.nu")
    a("tools/fuzz/reduce.py bug.nu --mode check -o bug.min.nu")
    a("```")
    a("")

    with open(args.out, "w") as fh:
        fh.write("\n".join(lines))
    print(f"wrote {args.out} ({len(runs)} run summaries, {len(findings_log)} log entries)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
