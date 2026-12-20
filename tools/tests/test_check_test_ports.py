#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""Controls for tools/check_test_ports.py.

Two corpus programs that bind one fixed TCP port are refused, whether the
number is handed to the listen call or, with a case name, to a helper that
listens on its parameter. A TCP and a UDP socket on one number, port 0, a
port in a comment or a URL, a connect, and a port named twice in one file
are accepted.
"""
import io
import os
import sys
import tempfile
import unittest
from contextlib import redirect_stdout

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "tools"))
import check_test_ports as ctp  # noqa: E402


def run(files):
    with tempfile.TemporaryDirectory() as d:
        for name, text in files.items():
            with open(os.path.join(d, name), "w", encoding="utf-8") as f:
                f.write(text)
        out = io.StringIO()
        with redirect_stdout(out):
            rc = ctp.main(["check_test_ports.py", d])
        return rc, out.getvalue()


LISTEN = ": !TcpListener NetErr l ( tcp_listen `127.0.0.1` {} )\n"


class TestPorts(unittest.TestCase):
    def test_same_listen_port_in_two_files_is_refused(self):
        rc, out = run({"a.nu": LISTEN.format(18900), "b.nu": LISTEN.format(18900)})
        self.assertEqual(rc, 1)
        self.assertIn("tcp port 18900", out)

    def test_url_and_connect_bind_nothing(self):
        rc, _ = run({"a.nu": LISTEN.format(18901),
                     "b.nu": "( url_parse `http://127.0.0.1:18901/x` )\n( tcp_connect `127.0.0.1` 18901 )\n"})
        self.assertEqual(rc, 0)

    def test_case_helper_port_is_refused(self):
        helper = ("@ run_case s name i port → v { ?? ( tcp_listen `127.0.0.1` port ) { T l → {} F _ → {} } }\n"
                  "@ main → i { ( run_case `one` 18902 ) ^ 0 }\n")
        rc, out = run({"a.nu": helper, "b.nu": LISTEN.format(18902)})
        self.assertEqual(rc, 1)
        self.assertIn("18902", out)

    def test_tcp_and_udp_may_share(self):
        rc, _ = run({"a.nu": LISTEN.format(18903),
                     "b.nu": ": !UdpSocket NetErr s ( udp_bind `127.0.0.1` 18903 )\n"})
        self.assertEqual(rc, 0)

    def test_port_zero_comment_and_one_file_are_accepted(self):
        rc, _ = run({"a.nu": LISTEN.format(0) + "// `127.0.0.1` 18904\n",
                     "b.nu": LISTEN.format(0) + LISTEN.format(18905) + "( tcp_connect `127.0.0.1` 18905 )\n",
                     "c.nu": "// the old port, `127.0.0.1` 18905, is gone\n"})
        self.assertEqual(rc, 0)

    def test_the_corpus_is_clean(self):
        self.assertEqual(run_corpus(), 0)


def run_corpus():
    with redirect_stdout(io.StringIO()):
        return ctp.main(["check_test_ports.py"])


if __name__ == "__main__":
    unittest.main()
