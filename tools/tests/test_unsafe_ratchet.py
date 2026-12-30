#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""tools/unsafe_ratchet.py: what it counts, and what makes it fail."""
import os
import shutil
import subprocess
import sys
import tempfile
import unittest

TOOL = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "unsafe_ratchet.py")
sys.path.insert(0, os.path.dirname(TOOL))
import unsafe_ratchet as R  # noqa: E402


class Counting(unittest.TestCase):
    def test_functions(self):
        src = """// unsafe @ in_a_comment → v {}
unsafe @ one i x → i { ^ x }

// SAFETY: why.
raw @ two i x → i {
    : s t `a } brace and // no comment`
    // } nor here
    ^ x
}
% Drop H { unsafe @ drop H h → v { ( f h ) } }
unsafe & `c` @ foreign i x → i
@ safe → v { ( nurl_print `unsafe @ text → v {` ) }
pub unsafe inline @ three → v {
    ? T { } { }
}
unsafe % Send H {}
"""
        self.assertEqual(R.functions(src), [(2, 1, "one", False), (5, 5, "two", True),
                                            (10, 1, "drop", False), (13, 3, "three", False)])
        self.assertEqual(R.count({"stdlib/a.nu": src}), {"stdlib": [4, 10, 4, 1]})

    def test_layout_is_no_way_out(self):
        src = """unsafe
@ one → v {
}
@ a → v {} unsafe @ two → v {} raw
inline
@ three → v {}
pub unsafe % Send H {}
unsafe
% Sync H {}
"""
        self.assertEqual(R.functions(src), [(1, 3, "one", False), (4, 1, "two", False), (4, 3, "three", False)])
        self.assertEqual(R.count({"stdlib/a.nu": src})["stdlib"][3], 2)

    def test_a_promise_of_the_library(self):
        src = """// Anybody may read it.
% Sync A {}
// SAFETY: its mutex.
% Send [T] B {}
"""
        self.assertEqual(R.promises("stdlib/a.nu", src), [(2, "% Sync A", False), (4, "% Send [T] B", True)])
        self.assertEqual(R.count({"stdlib/a.nu": src}), {"stdlib": [0, 0, 1, 0]})
        self.assertEqual(R.count({"tools/a.nu": src, "stdlib/core/marker.nu": src}), {})

    def test_no_space_is_needed(self):
        src = "unsafe@f → v {}\nraw inline @g → v {}\nunsafe%Send H { @ x H h → i { ^ 1 } }\n( safe_unsafe@ x )\n"
        self.assertEqual([f[2] for f in R.functions(src)], ["f", "g"])
        self.assertEqual(R.count({"stdlib/a.nu": src})["stdlib"][3], 1)

    def test_a_name_is_no_word(self):
        src = "@ f i raw → i { ^ ( use raw@Pair{1} ) }\n@ g → i { ^ % a::unsafe%Send 2 }\n"
        self.assertEqual(R.functions(src), [])
        self.assertEqual(R.count({"stdlib/a.nu": src}), {})

    def test_a_string_is_no_comment(self):
        src = """: s note `some text
// SAFETY: this is string data`
unsafe @ h → v {}
"""
        self.assertEqual(R.functions(src), [(3, 1, "h", False)])

    def test_areas(self):
        self.assertEqual(R.area("packages/gpu/src/a.nu"), "packages/gpu")
        self.assertEqual(R.area("examples/a.nu"), "examples")
        self.assertEqual(R.area("compiler/nurlc.nu"), "compiler")


class Against(unittest.TestCase):
    def setUp(self):
        self.d = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, self.d)
        self.git("init", "-q")
        self.write("tools/a.nu", "unsafe @ f → v {\n}\nunsafe @ g → v {\n}\n")
        self.git("add", "-A")
        self.git("-c", "user.name=t", "-c", "user.email=t@example.invalid", "commit", "-qm", "base")

    def git(self, *a):
        subprocess.run(["git", *a], cwd=self.d, check=True)

    def write(self, name, text):
        path = os.path.join(self.d, name)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w", encoding="utf-8") as f:
            f.write(text)
        self.git("add", "-A")

    def check(self):
        r = subprocess.run([sys.executable, TOOL, "--against", "HEAD"], cwd=self.d,
                           capture_output=True, text=True)
        return r.returncode, r.stdout

    def test_the_same_and_less(self):
        self.assertEqual(self.check()[0], 0)
        self.write("tools/a.nu", "unsafe @ f → v {\n}\n@ g → v {\n}\n")
        self.assertEqual(self.check()[0], 0)

    def test_one_more_function(self):
        self.write("tools/b.nu", "unsafe @ h → v {}\n")
        rc, out = self.check()
        self.assertEqual(rc, 1)
        self.assertIn("tools: 3 unsafe or raw functions, 2 at the base", out)

    def test_raw_for_unsafe_changes_nothing(self):
        self.write("tools/a.nu", "raw @ f → v {\n}\nunsafe @ g → v {\n}\n")
        self.assertEqual(self.check()[0], 0)

    def test_two_made_one(self):
        self.write("tools/a.nu", "unsafe @ f → v {\n\n\n\n}\n")
        rc, out = self.check()
        self.assertEqual(rc, 1)
        self.assertIn("tools: 5 lines inside them, 4 at the base", out)

    def test_a_new_area_needs_its_reasons(self):
        self.write("packages/new/src/a.nu", "unsafe @ h → v {}\n")
        self.assertEqual(self.check()[0], 1)
        self.write("packages/new/src/a.nu", "// SAFETY: why.\nunsafe @ h → v {}\n")
        self.assertEqual(self.check()[0], 0)

    def test_tests_do_not_count(self):
        self.write("compiler/tests/a.nu", "unsafe @ h → v {}\n")
        self.assertEqual(self.check()[0], 0)


if __name__ == "__main__":
    unittest.main()
