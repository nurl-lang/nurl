#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  tools/check_import_fixes.py — every import line a diagnostic offers as
#  its cure gets the program past that diagnostic when it is added.
#
#  A missing-import diagnostic ends with
#      add this line at the top of the file:  $ `stdlib/…`
#  and nurlapi hands that line to clients as a machine edit (`fix`:
#  insert_line 1, text '$ `…`'). A client applies it without reading the
#  prose, so two things must hold for every such diagnostic in the
#  golden corpus (compiler/tests/outputs/diag_*.txt):
#
#    * the import line ENDS the message — nothing follows it, so the
#      line a reader copies and the edit a client takes are the same;
#    * the test program with that line added at the top no longer
#      prints the diagnostic.
#
#  Usage: tools/check_import_fixes.py [NURLC]   (default build/nurlc)
#  Exit 0 when every fix holds, 1 otherwise, 2 when nurlc is missing.
# ============================================================
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CUE = "add this line at the top of the file:  "
# The same shape nurlapi's __diag_import_end accepts.
FIX = re.compile(re.escape(CUE) + r"(\$ `[^`]+`)")
LOC = re.compile(r"^(\S+?\.nu):(\d+)(?::(\d+))?: error: (.*)$")


def _probe_blocked(stderr, probe, at, before):
    """Why the probe (the source with one line added on top) did not get
    past `at`, the original diagnostic's line and column, or None."""
    for line in stderr.splitlines():
        e = LOC.match(line)
        if not e:
            continue
        if os.path.abspath(os.path.join(ROOT, e.group(1))) != os.path.abspath(probe):
            return f"nurlc reports an error in {e.group(1)}: {e.group(4)[:120]}"
        ln, col = int(e.group(2)) - 1, int(e.group(3) or 0)
        if ln < 1:
            return f"the added line is refused: {e.group(4)[:120]}"
        if (ln, col) <= at and (ln, col, e.group(4)) not in before:
            return f"a new error comes before the original place: {e.group(4)[:120]}"
    return None


def main():
    nurlc = os.path.abspath(sys.argv[1]) if len(sys.argv) > 1 else os.path.join(ROOT, "build", "nurlc")
    if not os.access(nurlc, os.X_OK):
        print(f"error: {nurlc} not built — run ./build.sh", file=sys.stderr)
        return 2
    outdir = os.path.join(ROOT, "compiler", "tests", "outputs")
    bad = []
    checked = 0
    for name in sorted(os.listdir(outdir)):
        if not (name.startswith("diag_") and name.endswith(".txt")):
            continue
        with open(os.path.join(outdir, name), encoding="utf-8") as fh:
            golden = fh.read().splitlines()
        for line in golden:
            m = LOC.match(line)
            if not m or CUE not in m.group(4):
                continue
            src_rel, msg = m.group(1), m.group(4)
            at = (int(m.group(2)), int(m.group(3) or 0))
            before = {(int(g.group(2)), int(g.group(3) or 0), g.group(4))
                      for g in map(LOC.match, golden) if g}
            fx = FIX.search(msg)
            if not fx:
                bad.append(f"{name}: the cue is not followed by an import line: {msg[:160]}")
                continue
            if msg[fx.end():].strip():
                bad.append(f"{name}: text follows the import line: …{msg[fx.end():][:120]}")
                continue
            checked += 1
            src = os.path.join(ROOT, src_rel)
            with open(src, encoding="utf-8") as fh:
                body = fh.read()
            # Next to the original, so its relative imports still resolve.
            probe = os.path.join(os.path.dirname(src), ".fixprobe_" + os.path.basename(src))
            with open(probe, "w", encoding="utf-8", newline="\n") as fh:
                fh.write(fx.group(1) + "\n" + body)
            try:
                r = subprocess.run([nurlc, "--check", probe], cwd=ROOT, capture_output=True,
                                   text=True, encoding="utf-8", errors="replace", timeout=120)
            finally:
                os.remove(probe)
            if msg in r.stderr:
                bad.append(f"{name}: adding '{fx.group(1)}' leaves the diagnostic in place")
                continue
            # The message going away is not enough: the probe must get past
            # the place it was reported. A refused import line, an error in
            # another file, a new error before that place, or a crash means
            # the line did not cure it.
            if r.returncode not in (0, 1):
                bad.append(f"{name}: with '{fx.group(1)}' nurlc stops abnormally (exit {r.returncode})")
                continue
            why = _probe_blocked(r.stderr, probe, at, before)
            if why:
                bad.append(f"{name}: with '{fx.group(1)}' {why}")
    for b in bad:
        print(b)
    print(f"import fixes: {checked} checked, {len(bad)} failing")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
