#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""Controls for tools/ci_freebsd_pkgs.py (AGORA-2063): the order, the sum, and
a package that is not what the catalogue lists."""
import io
import json
import os
import subprocess
import sys
import tarfile
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "tools"))
import ci_freebsd_pkgs as t  # noqa: E402


class Packages(unittest.TestCase):
    def test_the_sum_is_pkgs(self):
        # (indexinfo 0.3.1_1's and others' were checked against the repository's)
        self.assertRegex(t.pkg_sum(b""), r"^2\$[a-z1-9]{103}$")
        self.assertNotEqual(t.pkg_sum(b""), t.pkg_sum(b"x"))

    def test_after_what_it_needs_and_once(self):
        cat = {"a": {"name": "a", "deps": {"b": {}, "c": {}}}, "b": {"name": "b", "deps": {"c": {}}}, "c": {"name": "c"}, "d": {"name": "d"}}
        self.assertEqual([p["name"] for p in t.in_order(cat, ["a", "c"])], ["c", "b", "a"])

    def test_a_package_that_is_not_there(self):
        with self.assertRaises(SystemExit):
            t.in_order({}, ["x"])

    def fetch(self, served):
        cat = {"name": "x", "version": "1", "repopath": "All/x~2$y.pkg", "pkgsize": 4, "sum": t.pkg_sum(b"good")}
        raw = io.BytesIO()
        with tarfile.open(fileobj=raw, mode="w") as tar:
            line = json.dumps(cat).encode() + b"\n"
            info = tarfile.TarInfo("packagesite.yaml")
            info.size = len(line)
            tar.addfile(info, io.BytesIO(line))
        site = subprocess.run(["zstd", "-q"], input=raw.getvalue(), stdout=subprocess.PIPE, check=True).stdout
        with tempfile.TemporaryDirectory() as d, \
                mock.patch.object(t, "get", lambda u: site if u.endswith("packagesite.pkg") else served):
            t.main(["ABI", d, "x"])
            return os.listdir(d)

    def test_fetched(self):
        self.assertEqual(self.fetch(b"good"), ["000-x.pkg"])

    def test_not_what_the_catalogue_lists(self):
        for other in (b"evil", b"longer than that"):
            with self.assertRaises(SystemExit):
                self.fetch(other)


if __name__ == "__main__":
    unittest.main()
