#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""What telemetry costs a program, in instructions and allocations, never in
time: a machine's load moves the clock and not these.

    python3 test_cost.py

icount.c does the counting, on Linux. The limits stand a little above
what the numbers are (another clang spends a few instructions more or less).
One that is passed is a regression to find, not a limit to raise.
"""
import os
from pathlib import Path
import re
import subprocess
import tempfile
import unittest

import toolchain

TESTS = Path(__file__).resolve().parent
FEW, MANY = 10, 60


class Cost(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        tmp = tempfile.TemporaryDirectory(prefix="nurl-otel-cost-")
        cls.addClassCleanup(tmp.cleanup)
        cls.exe, cls.icount, cls.icount_malloc = (f"{tmp.name}/{n}" for n in ("cost", "icount", "icount_malloc.so"))
        source, cc = str(TESTS / "icount.c"), os.environ.get("CC", "cc")
        subprocess.run([cc, "-O2", "-o", cls.icount, source], check=True)
        subprocess.run([cc, "-O2", "-shared", "-fPIC", "-DICOUNT_MALLOC", "-o", cls.icount_malloc, source], check=True)
        toolchain.dependencies(Path(tmp.name), ("otel", "grpc", "http-client"))
        toolchain.build(TESTS / "fixtures/cost.nu", cls.exe, tmp.name, os.environ)
        cls.none = cls.count("instructions", "none")

    @classmethod
    def count(cls, what, mode):
        """`what` of one round of `mode`, the program's start taken off."""
        n = []
        for rounds in (FEW, MANY):
            run = [cls.exe, str(rounds), mode]
            env = {**os.environ, "LD_PRELOAD": cls.icount_malloc}
            p = subprocess.run([cls.icount, *run] if what == "instructions" else run, text=True, capture_output=True,
                               timeout=300, env=os.environ if what == "instructions" else env)
            m = re.search(rf"icount: (\d+) {what}", p.stderr)
            if p.returncode or not m:
                raise AssertionError(p.stderr)
            n.append(int(m[1]))
        return (n[1] - n[0]) / (MANY - FEW)

    def check(self, mode, instructions, allocations):
        spent = self.count("instructions", mode) - self.none
        blocks = self.count("allocations", mode)
        print(f"{mode}: {spent:.0f} instructions, {blocks:.3f} allocations")
        self.assertLessEqual(spent, instructions)
        self.assertLessEqual(blocks, allocations)

    def test_off(self):
        self.check("off", 50, 0)

    def test_unsampled(self):
        self.check("unsampled", 600, 0)

    def test_recorded(self):
        self.check("recorded", 3800, 0.01)

    def test_logs(self):
        self.check("log", 2800, 0.05)
        self.check("log-off", 900, 0)

    def test_measuring(self):
        for mode, instructions in (("count", 50), ("count-bound", 60), ("count-with", 1100),
                                   ("time", 150), ("time-bound", 150), ("time-with", 1200)):
            with self.subTest(mode):
                self.check(mode, instructions, 0)

    def test_measuring_off(self):
        for mode, instructions in ("count-off", 30), ("count-with-off", 280), ("time-off", 30), ("time-bound-off", 50):
            with self.subTest(mode):
                self.check(mode, instructions, 0)


if __name__ == "__main__":
    unittest.main()
