#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""tools/check_private_calls.py finds a call to another file's `__name`, and
takes no binding of a function's own for one."""
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

CHECK = Path(__file__).resolve().parents[1] / "check_private_calls.py"
PRIVATE = "@ __helper i x → i { ^ x }\n"


class PrivateCalls(unittest.TestCase):
    def found(self, text, name="b.nu"):
        with tempfile.TemporaryDirectory() as d:
            for file, body in (("a.nu", PRIVATE), (name, text)):
                (Path(d) / file).parent.mkdir(parents=True, exist_ok=True)
                (Path(d) / file).write_text(body, encoding="utf-8")
            for cmd in (["init", "-q"], ["add", "-A"]):
                subprocess.run(["git", *cmd], cwd=d, check=True, capture_output=True)
            r = subprocess.run([sys.executable, str(CHECK)], cwd=d, capture_output=True, text=True)
            self.assertIn(r.returncode, (0, 1), r.stderr)
            return r.returncode == 1

    def test_a_foreign_call(self):
        self.assertTrue(self.found("@ main → i { : i x ( __helper 1 ) ^ x }\n"))

    def test_its_own_function(self):
        self.assertFalse(self.found(PRIVATE + "@ main → i { ^ ( __helper 1 ) }\n"))

    def test_a_parameter(self):
        self.assertFalse(self.found("@ f ( @ i i ) __helper → i { ^ ( __helper 1 ) }\n"))

    def test_a_bound_closure(self):
        self.assertFalse(self.found("@ f → i {\n    : ( @ i i ) __helper \\ i q → i { ^ q }\n    ^ ( __helper 2 )\n}\n"))

    def test_a_loop_element(self):
        self.assertFalse(self.found("@ f ( Vec ( @ i i ) ) fs → v { ~ __helper fs { ( __helper 1 ) } }\n"))

    def test_a_match_payload(self):
        self.assertFalse(self.found("@ f ?( @ i i ) o → i { ^ ?? o { T __helper → ( __helper 1 ) F _ → 0 } }\n"))

    def test_a_foreign_call_in_a_match_arm(self):
        self.assertTrue(self.found("@ f ?i o → i { ^ ?? o { T x → ( __helper x ) F _ → 0 } }\n"))

    def test_a_parameter_excuses_its_own_function_only(self):
        self.assertTrue(self.found("@ f ( @ i i ) __helper → i { ^ ( __helper 1 ) }\n@ main → i { ^ ( __helper 3 ) }\n"))

    def test_comments_and_strings(self):
        self.assertFalse(self.found("// ( __helper 1 )\n@ main → i { ( nurl_print `( __helper 1 )` ) ^ 0 }\n"))

    def test_a_string_that_ends_in_a_backslash(self):
        self.assertTrue(self.found("@ main → i { ( nurl_print `a\\` ) ( __helper 1 ) ( nurl_print `b` ) ^ 0 }\n"))

    def test_a_program_that_is_to_be_refused(self):
        self.assertFalse(self.found("@ main → i { ^ ( __helper 1 ) }\n", "compiler/tests/diag_x.nu"))


if __name__ == "__main__":
    unittest.main()
