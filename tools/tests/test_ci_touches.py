#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""Controls for tools/ci_touches.py (AGORA-1070).

formal.yml and certify.yml run the proof and the certificates only for a
change that touches them. The answer must be `true` for a change inside the
paths, `false` for one outside or in an excluded directory alone, and
`true` whenever the diff cannot be read: a wrong `false` would let a change
to the proof through with the proof never run.
"""
import os
import subprocess
import sys
import tempfile
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
TOOL = os.path.join(ROOT, "tools", "ci_touches.py")
sys.path.insert(0, os.path.join(ROOT, "tools"))
import ci_touches  # noqa: E402

FORMAL = ["formal/**", "!formal/rules/**", ".github/workflows/formal.yml"]

ENV = dict(os.environ,
           GIT_AUTHOR_NAME="t", GIT_AUTHOR_EMAIL="t@example.invalid",
           GIT_COMMITTER_NAME="t", GIT_COMMITTER_EMAIL="t@example.invalid",
           GIT_CONFIG_GLOBAL=os.devnull, GIT_CONFIG_SYSTEM=os.devnull)


class Patterns(unittest.TestCase):
    def test_a_file_under_the_directory(self):
        self.assertTrue(ci_touches.touches(["formal/A2/Syntax.lean"], FORMAL))

    def test_the_workflow_itself(self):
        self.assertTrue(ci_touches.touches([".github/workflows/formal.yml"], FORMAL))

    def test_outside(self):
        self.assertFalse(ci_touches.touches(["compiler/nurlc.nu", "docs/formal/x.md", "formalities.md"], FORMAL))

    def test_only_the_excluded_directory(self):
        self.assertFalse(ci_touches.touches(["formal/rules/t1070.md"], FORMAL))

    def test_the_excluded_directory_and_a_proof_file(self):
        self.assertTrue(ci_touches.touches(["formal/rules/t1070.md", "formal/check.sh"], FORMAL))

    def test_the_last_matching_pattern_decides(self):
        self.assertTrue(ci_touches.touches(["a/b/c"], ["a/**", "!a/b/**", "a/b/c"]))
        self.assertFalse(ci_touches.touches(["a/b/c"], ["a/b/c", "!a/**"]))

    def test_no_file(self):
        self.assertFalse(ci_touches.touches([], FORMAL))

    def test_a_directory_pattern_is_no_prefix_of_a_name(self):
        self.assertFalse(ci_touches.touches(["formal.md", "formalx/y"], FORMAL))


class Diff(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.repo = self.tmp.name
        self.git("init", "-q", "-b", "main")
        self.write("README.md", "x\n")
        self.write("formal/A.lean", "theorem a : True := trivial\n")
        self.base = self.commit("base")

    def tearDown(self):
        self.tmp.cleanup()

    def git(self, *args):
        r = subprocess.run(["git", "-C", self.repo] + list(args), env=ENV, capture_output=True, text=True)
        self.assertEqual(r.returncode, 0, r.stderr)
        return r.stdout.strip()

    def write(self, path, text):
        full = os.path.join(self.repo, path)
        os.makedirs(os.path.dirname(full), exist_ok=True)
        with open(full, "w") as f:
            f.write(text)

    def commit(self, msg):
        self.git("add", "-A")
        self.git("commit", "-q", "-m", msg)
        return self.git("rev-parse", "HEAD")

    def tool(self, base):
        r = subprocess.run([sys.executable, TOOL, "--base", base] + FORMAL,
                           cwd=self.repo, env=ENV, capture_output=True, text=True)
        self.assertEqual(r.returncode, 0, r.stderr)
        return r.stdout.strip(), r.stderr

    def test_a_change_to_the_proof(self):
        self.write("formal/A.lean", "theorem a : True := True.intro\n")
        self.commit("proof")
        self.assertEqual(self.tool(self.base)[0], "true")

    def test_a_change_elsewhere(self):
        self.write("README.md", "y\n")
        self.commit("docs")
        self.assertEqual(self.tool(self.base)[0], "false")

    def test_a_rules_row_alone(self):
        self.write("formal/rules/t1.md", "row\n")
        self.commit("row")
        self.assertEqual(self.tool(self.base)[0], "false")

    def test_a_file_moved_out_of_the_proof(self):
        self.git("mv", "formal/A.lean", "A.lean")
        self.commit("moved")
        self.assertEqual(self.tool(self.base)[0], "true")

    def test_a_deleted_proof_file(self):
        os.remove(os.path.join(self.repo, "formal/A.lean"))
        self.commit("deleted")
        self.assertEqual(self.tool(self.base)[0], "true")

    def test_a_base_git_does_not_have(self):
        self.write("README.md", "y\n")
        self.commit("docs")
        out, err = self.tool("0123456789abcdef0123456789abcdef01234567")
        self.assertEqual(out, "true")
        self.assertIn("cannot read the diff", err)


if __name__ == "__main__":
    unittest.main()
