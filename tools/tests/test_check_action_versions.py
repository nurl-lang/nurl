#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""tools/check_action_versions.py refuses an action on a deprecated Node, and
takes no comment for one."""
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

CHECK = Path(__file__).resolve().parents[1] / "check_action_versions.py"


class ActionVersions(unittest.TestCase):
    def refused(self, step):
        with tempfile.TemporaryDirectory() as d:
            flow = Path(d) / ".github/workflows/w.yml"
            flow.parent.mkdir(parents=True)
            flow.write_text(f"jobs:\n  a:\n    steps:\n{step}\n", encoding="utf-8")
            r = subprocess.run([sys.executable, str(CHECK)], cwd=d, capture_output=True, text=True)
            self.assertIn(r.returncode, (0, 1), r.stderr)
            return r.returncode == 1

    def test_versions(self):
        self.assertTrue(self.refused("      - uses: actions/checkout@v4"))
        self.assertTrue(self.refused("      - name: x\n        uses: 'actions/cache/restore@v4'  # pinned"))
        self.assertFalse(self.refused("      - uses: actions/checkout@v7"))

    def test_a_comment(self):
        self.assertFalse(self.refused("      # Previously uses: actions/checkout@v4\n      - uses: actions/checkout@v7"))
        self.assertFalse(self.refused("      - uses: actions/checkout@v7  # uses: actions/checkout@v4"))


if __name__ == "__main__":
    unittest.main()
