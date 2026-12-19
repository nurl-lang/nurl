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


class WasmrawReportLinkFlags(unittest.TestCase):
    """The report describes the link each part recorded, not the reporting host's."""

    @staticmethod
    def part(lto=None):
        settings = {"scale": 1}
        if lto is not None:
            settings["nurl_native_lto"] = lto
        return {"settings": settings}

    def test_run_records_the_link_flags_of_the_build_host(self):
        args = SimpleNamespace(scale=1, reps=3, compile_reps=1, timeout=60)
        for platform, expect in (("linux", ["-flto", ALIGN_FLAG]), ("darwin", ["-flto"])):
            with self.subTest(platform=platform), \
                    mock.patch.object(wasmraw.sys, "platform", platform):
                self.assertEqual(wasmraw.part_settings(args, 7)["nurl_native_lto"], expect)

    def test_linux_part_reported_elsewhere_keeps_its_alignment(self):
        with mock.patch.object(wasmraw.sys, "platform", "darwin"):
            line = wasmraw.nurl_native_build_line([self.part(["-flto", ALIGN_FLAG])])
        self.assertIn("-O2 -flto %s -Wl,--as-needed" % ALIGN_FLAG, line)

    def test_part_without_the_record_reads_as_plain_lto(self):
        with mock.patch.object(wasmraw.sys, "platform", "linux"):
            line = wasmraw.nurl_native_build_line([self.part()])
        self.assertIn("-O2 -flto -Wl,--as-needed", line)
        self.assertNotIn(ALIGN_FLAG, line)

    def test_parts_that_disagree_are_listed_per_part(self):
        line = wasmraw.nurl_native_build_line([self.part(["-flto", ALIGN_FLAG]), self.part()])
        self.assertIn("-O2 <lto> -Wl,--as-needed", line)
        self.assertIn("part 0 `-flto %s`" % ALIGN_FLAG, line)
        self.assertIn("part 1 `-flto`", line)


if __name__ == "__main__":
    unittest.main()
