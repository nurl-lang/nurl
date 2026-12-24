#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""Controls for tools/ci_package_only.py.

A wrong `true` would let a change through with the compiler's corpus never
run on it, so most of these are the ways it must answer `false`.
"""
import os
import subprocess
import sys
import tempfile
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
TOOL = os.path.join(ROOT, "tools", "ci_package_only.py")
sys.path.insert(0, os.path.join(ROOT, "tools"))
import ci_package_only as c  # noqa: E402

ENV = dict(os.environ, GIT_AUTHOR_NAME="t", GIT_AUTHOR_EMAIL="t@example.invalid",
           GIT_COMMITTER_NAME="t", GIT_COMMITTER_EMAIL="t@example.invalid",
           GIT_CONFIG_GLOBAL=os.devnull, GIT_CONFIG_SYSTEM=os.devnull)


class Files(unittest.TestCase):
    def only(self, *files):
        return c.package_only(list(files), {"http", "cli"})

    def test_a_package_nothing_uses(self):
        self.assertTrue(self.only("packages/dnsd/src/a.nu", "packages/dnsd/nurl.toml", "changes/unreleased/t1-x.md",
                                  "README.md", ".github/workflows/dnsd.yml"))

    def test_a_package_in_use(self):
        self.assertFalse(self.only("packages/dnsd/src/a.nu", "packages/http/src/a.nu"))

    def test_anything_else(self):
        for f in ("compiler/nurlc.nu", "stdlib/std/net.nu", "compiler/tests/a.nu", "tools/x.py", "build.sh",
                  ".github/workflows/ci.yml", "examples/a.nu", "formal/A2/Syntax.lean", ".gitattributes"):
            self.assertFalse(self.only("packages/dnsd/src/a.nu", f), f)

    def test_no_package_at_all(self):
        self.assertFalse(self.only())
        self.assertFalse(self.only("README.md", "changes/unreleased/t1-x.md"))

    def test_a_file_beside_the_packages(self):
        self.assertFalse(self.only("packages/index.toml"))


class ThisTree(unittest.TestCase):
    """The examples above are no use of the packages they name."""

    def test_the_controls_use_nothing(self):
        used = c.used_packages(ROOT)
        self.assertIn("http", used)      # a corpus test imports it
        self.assertIn("swarm-mcp", used)  # the unikernel's gate builds it
        for example in ("comment", "deep", "free", "other", "said", "script"):
            self.assertNotIn(example, used)


class Tree(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.repo = self.tmp.name
        self.git("init", "-q", "-b", "main")
        self.write("compiler/tests/a.nu", "$ `packages/http/src/a.nu`\n// $ `packages/said/src/a.nu`\n")
        self.write("unikernel/x.sh", "# packages/comment\ncp packages/script/x .\n")
        self.write("packages/http/nurl.toml", 'cli = { path = "../cli", version = "^0" }\n')
        self.write("packages/cli/nurl.toml", 'deep = { path = "../deep", version = "^0" }\n')
        self.write("packages/free/src/a.nu", "$ `packages/other/src/a.nu`\n")
        self.git("add", "-A")
        self.git("commit", "-qm", "base")

    def tearDown(self):
        self.tmp.cleanup()

    def git(self, *args):
        subprocess.run(["git", "-C", self.repo] + list(args), env=ENV, check=True, capture_output=True)

    def write(self, path, text):
        full = os.path.join(self.repo, path)
        os.makedirs(os.path.dirname(full), exist_ok=True)
        with open(full, "w") as f:
            f.write(text)

    def answer(self, base="HEAD~1"):
        r = subprocess.run([sys.executable, TOOL, "--base", base], cwd=self.repo, env=ENV, capture_output=True, text=True)
        self.assertEqual(r.returncode, 0, r.stderr)
        return r.stdout.strip()

    def change(self, path):
        self.write(path, "changed\n")
        self.git("add", "-A")
        self.git("commit", "-qm", "change")
        return self.answer()

    def test_what_is_in_use(self):
        self.assertEqual(c.used_packages(self.repo), {"http", "cli", "deep", "script"})

    def test_a_free_package(self):
        self.assertEqual(self.change("packages/free/src/a.nu"), "true")

    def test_a_dependency_of_one_in_use(self):
        self.assertEqual(self.change("packages/deep/src/a.nu"), "false")

    def test_a_package_a_script_names(self):
        self.assertEqual(self.change("packages/script/x"), "false")

    def test_an_unreadable_base(self):
        self.assertEqual(self.answer("0" * 40), "false")


if __name__ == "__main__":
    unittest.main()
