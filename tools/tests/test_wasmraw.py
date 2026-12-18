#!/usr/bin/env python3
import os
import sys
import unittest
from types import SimpleNamespace
from unittest import mock

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "bench"))
import wasmraw

ALIGN_FLAG = "-Wl,-plugin-opt,-align-all-functions=6"


class WasmrawNativeLink(unittest.TestCase):
    def setUp(self):
        self.tc = SimpleNamespace(clang="clang", rustc="rustc", wasmbuilder="wasmbuilder",
                                  zig="zig", extra_libs=[])

    def commands(self, lang, kind):
        return wasmraw.artefact_commands(self.tc, lang, kind, "input." + wasmraw.EXT[lang], "out")

    def test_nurl_native_links_use_driver_function_alignment_on_linux(self):
        with mock.patch.object(wasmraw.sys, "platform", "linux"):
            for kind in ("native", "native.march-native"):
                with self.subTest(kind=kind):
                    argv = self.commands("nurl", kind)[1][1]
                    self.assertEqual(argv.count(ALIGN_FLAG), 1)
                    self.assertEqual(argv[argv.index("-flto") + 1], ALIGN_FLAG)
                    self.assertLess(argv.index(ALIGN_FLAG), argv.index("-Wl,--as-needed"))

    def test_non_linux_nurl_native_links_keep_plain_lto(self):
        with mock.patch.object(wasmraw.sys, "platform", "darwin"):
            for kind in ("native", "native.march-native"):
                with self.subTest(kind=kind):
                    argv = self.commands("nurl", kind)[1][1]
                    self.assertIn("-flto", argv)
                    self.assertNotIn(ALIGN_FLAG, argv)

    def test_alignment_is_limited_to_nurl_native_links(self):
        with mock.patch.object(wasmraw.sys, "platform", "linux"):
            for lang, kind in wasmraw.ARTEFACTS:
                if lang == "nurl" and kind in ("native", "native.march-native"):
                    continue
                with self.subTest(lang=lang, kind=kind):
                    for _label, argv, _stdout in self.commands(lang, kind):
                        self.assertNotIn(ALIGN_FLAG, argv)


if __name__ == "__main__":
    unittest.main()
