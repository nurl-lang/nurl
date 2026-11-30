#!/usr/bin/env python3
"""Generate and verify formal/B/SUMMARIES.md from formal/B/Summaries.lean (AGORA-1014 / certify M3).

Development tooling (not on any end-user path):
  * parses B.summaryTable directly from formal/B/Summaries.lean (single source of truth);
  * verifies every `proved` row names a theorem defined in formal/B/Summaries.lean (the
    gate, formal/Check.lean's `#formal_gate`, checks the axioms of every constant of the
    proof, and that each such name is a theorem);
  * scans tools/ncore/certify/*.nu and examples/**/*.nu with `nurlc --emit-core` to count
    how many programs use each library summary row;
  * writes formal/B/SUMMARIES.md (or with --check verifies it is up to date).
"""
from __future__ import annotations

import argparse
import glob
import os
import re
import subprocess
import sys
from collections import Counter
from dataclasses import dataclass
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SUMMARIES_LEAN = ROOT / "formal" / "B" / "Summaries.lean"
ELAB_LEAN = ROOT / "formal" / "C" / "Elab.lean"
OUT_MD = ROOT / "formal" / "B" / "SUMMARIES.md"


@dataclass(frozen=True)
class Row:
    name: str
    is_prefix: bool
    a2_form: str
    theorem: str
    status: str
    note: str


def strip_lean_comments(text: str) -> str:
    """Strip Lean line comments (`-- ...`) and nested block comments (`/- ... -/`),
    preserving string literals so commented-out directives or table rows are ignored."""
    out: list[str] = []
    i = 0
    n = len(text)
    depth = 0
    in_str = False
    while i < n:
        c = text[i]
        nxt = text[i + 1] if i + 1 < n else ""
        if depth > 0:
            if c == "/" and nxt == "-":
                depth += 1
                i += 2
            elif c == "-" and nxt == "/":
                depth -= 1
                i += 2
            else:
                if c == "\n":
                    out.append("\n")
                i += 1
        elif in_str:
            out.append(c)
            if c == "\\" and i + 1 < n:
                out.append(nxt)
                i += 2
            else:
                if c == '"':
                    in_str = False
                i += 1
        else:
            if c == '"':
                in_str = True
                out.append(c)
                i += 1
            elif c == "/" and nxt == "-":
                depth = 1
                i += 2
            elif c == "-" and nxt == "-":
                while i < n and text[i] != "\n":
                    i += 1
            else:
                out.append(c)
                i += 1
    if depth != 0:
        raise SystemExit("error: unterminated Lean block comment")
    return "".join(out)


def parse_summary_table(text: str) -> list[Row]:
    clean = strip_lean_comments(text)
    m = re.search(r"def summaryTable : List SummaryRow :=\s*\[(.*?)\n\]", clean, re.S)
    if not m:
        raise SystemExit("error: could not locate `def summaryTable` in formal/B/Summaries.lean")
    body = m.group(1)
    # a row: six fields as text, then what stands behind the status
    # (`.proved (.of <theorem>)`, `.model`, `.assumed`; AGORA-1072)
    entry_pat = re.compile(
        r'\s*⟨\s*"([^"]+)"\s*,\s*(true|false)\s*,\s*"([^"]+)"\s*,\s*"([^"]+)"\s*,\s*\.(proved|model|assumed)\s*,\s*"([^"]*)"\s*,'
        r'\s*\.(proved\s*\(\s*\.of\s+([A-Za-z0-9_]+)\s*\)|model|assumed)\s*⟩\s*(,?)'
    )
    rows: list[Row] = []
    pos = 0
    n = len(body)
    while pos < n:
        ws = re.match(r"\s*", body[pos:])
        assert ws is not None
        pos += ws.end()
        if pos >= n:
            break
        em = entry_pat.match(body, pos)
        if not em:
            snippet = body[pos : pos + 80].replace("\n", "\\n")
            raise SystemExit(f"error: unrecognized entry in B.summaryTable at offset {pos}: {snippet!r}")
        backing = em.group(7).split("(")[0].strip()
        if backing != em.group(5):
            raise SystemExit(f"error: B.summaryTable row `{em.group(1)}` is `{em.group(5)}` and holds `.{backing}`")
        if backing == "proved" and "B." + em.group(8) != em.group(4):
            raise SystemExit(
                f"error: B.summaryTable row `{em.group(1)}` names `{em.group(4)}` and holds the proof `B.{em.group(8)}`"
            )
        rows.append(
            Row(
                name=em.group(1),
                is_prefix=(em.group(2) == "true"),
                a2_form=em.group(3),
                theorem=em.group(4),
                status=em.group(5),
                note=em.group(6),
            )
        )
        comma = em.group(9)
        pos = em.end()
        rem = body[pos:].strip()
        if rem and not comma:
            raise SystemExit(f"error: missing comma after B.summaryTable row `{em.group(1)}`")
    if not rows:
        raise SystemExit("error: parsed 0 rows from B.summaryTable")
    return rows


def verify_lean_backing(rows: list[Row], summaries_text: str) -> None:
    """A `proved` row names a theorem of B/Summaries.lean. That the theorem
    rests on the standard axioms only is the gate's to say, for every
    constant of the proof (formal/Check.lean's `#formal_gate`, AGORA-1070).
    That a `proved` row holds a refinement is the table's type's to say
    (`B.Backing`), and formal/Check.lean checks on the table's term that the
    theorem named is the proof held and the form shown is the form refined
    (AGORA-1072); the parse above is a second look at the first of those."""
    clean_summaries = strip_lean_comments(summaries_text)
    defined_theorems = set(re.findall(r"^theorem\s+([A-Za-z0-9_]+)\b", clean_summaries, re.M))
    seen: set[str] = set()
    for r in rows:
        if r.name in seen:
            raise SystemExit(f"error: duplicate row `{r.name}` in B.summaryTable")
        seen.add(r.name)
        if r.status in ("proved", "model"):
            # (a `model` row names the theorem about its model too: it is what the row has)
            if not r.theorem.startswith("B."):
                raise SystemExit(f"error: {r.status} row `{r.name}` theorem `{r.theorem}` must start with `B.`")
            short = r.theorem[2:]
            if short not in defined_theorems:
                raise SystemExit(f"error: {r.status} row `{r.name}` names `{r.theorem}`, not defined in B/Summaries.lean")


def match_row(callee: str, rows: list[Row]) -> str | None:
    for r in rows:
        if r.is_prefix:
            if callee.startswith(r.name):
                return r.name
        else:
            if callee == r.name:
                return r.name
    return None


def scan_corpus(paths: list[str], nurlc: str, rows: list[Row]) -> tuple[int, int, Counter[str], list[tuple[str, str]]]:
    env = dict(os.environ, NURL_STDLIB=str(ROOT))
    counts: Counter[str] = Counter()
    ok = 0
    total = 0
    unmatched_intrinsics: list[tuple[str, str]] = []
    for p in sorted(paths):
        total += 1
        res = subprocess.run([nurlc, "--emit-core", p], env=env, capture_output=True, text=True)
        if res.returncode != 0:
            continue
        ok += 1
        own_fns: set[str] = set()
        raw_calls: set[str] = set()
        in_own = False
        for line in res.stdout.splitlines():
            if line.startswith("fn\t"):
                parts = line.split("\t")
                fname, ffile = parts[1], parts[5]
                if ffile.startswith("stdlib/"):
                    in_own = False
                else:
                    own_fns.add(fname)
                    in_own = True
            elif line == "endfn":
                in_own = False
            elif in_own:
                cm = re.search(r"\bcall (\S+) \d+", line)
                if cm:
                    raw_calls.add(cm.group(1))
        lib_calls = raw_calls - own_fns
        matched_here: set[str] = set()
        for c in lib_calls:
            rn = match_row(c, rows)
            if rn is not None:
                matched_here.add(rn)
        for rn in matched_here:
            counts[rn] += 1
    return ok, total, counts, unmatched_intrinsics


def render_md(
    rows: list[Row],
    cert_ok: int,
    cert_total: int,
    cert_counts: Counter[str],
    ex_ok: int,
    ex_total: int,
    ex_counts: Counter[str],
) -> str:
    proved_n = sum(1 for r in rows if r.status == "proved")
    model_n = sum(1 for r in rows if r.status == "model")
    assumed_n = sum(1 for r in rows if r.status == "assumed")

    ordered = sorted(
        rows,
        key=lambda r: (-(cert_counts[r.name] + ex_counts[r.name]), -cert_counts[r.name], r.name),
    )

    lines = [
        "# Standard-library summary boundary (`formal/B/Summaries.lean`, AGORA-1014)",
        "",
        "Generated by `python3 tools/cert_summaries.py` from `formal/B/Summaries.lean` and the",
        f"certify corpus ({cert_ok}/{cert_total} programs) + `examples/` ({ex_ok}/{ex_total} programs).",
        "Do not edit by hand; CI checks this file with `python3 tools/cert_summaries.py --check`,",
        "and `formal/Check.lean` proves in the Lean kernel (`decide +kernel`) that every intrinsic",
        "of `C.Elab` (the runtime's read-only calls among them) has a row in `B.summaryTable`, and",
        "that every row names one.",
        "",
        f"- **Rows**: {len(rows)} total — **{proved_n} `proved`**, **{model_n} `model`**, **{assumed_n} `assumed`**.",
        "- **`proved`**: the row holds a refinement (`B.Refines`; the table does not typecheck without one): from related states, the Phase B model's run of the library code does not go wrong, the A2 form the row shows runs (`A2.Step`), and the two results are related. What is related, before and after, is each theorem's own to say (its `Pre` and `Post`). A row that changes which blocks are live (the `Vec` and `String` operations that allocate, free or move a buffer; the channel's block) relates the model's heap and A2's allocation map by a map from A2's addresses to the model's blocks (`B.Sim`), and where that relation holds A2's leak freedom is the model's (`B.Sim.no_leak`); a row that only reads (`vec_len__`, `vec_at__`, `slice_len__`, `string_len`) or works on the channel's state under its lock asks no such relation. A refinement is of one call: nothing composes it with the program's own steps, and that the row's form is the one the translation writes is the translator's, trusted. A2 does not hold a `String`'s bytes, so the number `string_len` binds in A2 and the length of `string_data`'s view there are A2's own, not the model's (`enc-numbers`). `formal/Check.lean` checks that the theorem named is the proof the row holds and that the form shown is the form refined. In a form, `seqS a rest` is the translation's sequence (`B.seqS`, equal to `C.Elab.seqS`): the statement `a` alone when nothing follows the call, `.seq a rest` otherwise.",
        "- **`model`**: a Phase B model of the function's code exists and its refinement to the row's A2/A3 form is not stated (AGORA-1072). Every certificate that uses the function records `lib-summary:<name>` in its manifest ledger and in the `premises` chain of `M.safe` and `M.leak`, and of `M.race` for a threaded program." + (" No row is `model` today." if model_n == 0 else ""),
        "- **`assumed`**: a C runtime, libc or OS primitive (or the library's thin wrapper over one) without a Phase B model; recorded in the ledger and the premises the same way.",
        "",
        "| function | A2/A3 summary (`tolean.nu` / `C.Elab`) | Phase B theorem | status | certify | examples |",
        "|---|---|---|---|---:|---:|",
    ]
    for r in ordered:
        fn_disp = f"`{r.name}*`" if r.is_prefix else f"`{r.name}`"
        thm_disp = f"`{r.theorem}`" if r.theorem != "—" else "—"
        lines.append(
            f"| {fn_disp} | `{r.a2_form}` | {thm_disp} | `{r.status}` | {cert_counts[r.name]} | {ex_counts[r.name]} |"
        )
    lines.append("")
    return "\n".join(lines)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--check", action="store_true", help="verify formal/B/SUMMARIES.md is up to date")
    ap.add_argument("--nurlc", default=str(ROOT / "build" / "nurlc"), help="path to nurlc binary")
    args = ap.parse_args()

    summaries_text = SUMMARIES_LEAN.read_text(encoding="utf-8")
    rows = parse_summary_table(summaries_text)
    verify_lean_backing(rows, summaries_text)

    cert_paths = glob.glob(str(ROOT / "tools" / "ncore" / "certify" / "*.nu"))
    ex_paths = glob.glob(str(ROOT / "examples" / "**" / "*.nu"), recursive=True)

    cert_ok, cert_total, cert_counts, _ = scan_corpus(cert_paths, args.nurlc, rows)
    ex_ok, ex_total, ex_counts, _ = scan_corpus(ex_paths, args.nurlc, rows)

    if cert_ok != cert_total:
        raise SystemExit(f"error: only {cert_ok}/{cert_total} certify programs emitted core IR")
    if ex_ok != ex_total:
        raise SystemExit(f"error: only {ex_ok}/{ex_total} examples/ programs emitted core IR")

    rendered = render_md(rows, cert_ok, cert_total, cert_counts, ex_ok, ex_total, ex_counts)

    if args.check:
        if not OUT_MD.exists():
            raise SystemExit(f"error: {OUT_MD} does not exist; run `python3 tools/cert_summaries.py`")
        existing = OUT_MD.read_text(encoding="utf-8")
        if existing != rendered:
            raise SystemExit(
                f"error: {OUT_MD} is out of date; regenerate with `python3 tools/cert_summaries.py`"
            )
        print(f"ok: {OUT_MD.relative_to(ROOT)} matches formal/B/Summaries.lean ({len(rows)} rows: "
              f"{sum(r.status == 'proved' for r in rows)} proved, {sum(r.status == 'model' for r in rows)} model, "
              f"{sum(r.status == 'assumed' for r in rows)} assumed)")
        return 0

    OUT_MD.write_text(rendered, encoding="utf-8")
    print(f"wrote {OUT_MD.relative_to(ROOT)} ({len(rows)} rows, certify {cert_ok}/{cert_total}, examples {ex_ok}/{ex_total})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
