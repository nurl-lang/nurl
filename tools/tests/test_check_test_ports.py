#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""Controls for tools/check_test_ports.py.

Two corpus programs that bind one fixed port under one protocol are
refused: the number handed to the bind call, a name bound once to a number
or a sum of those, a call split over lines, a bind after a string holding
`//`, and a number handed to a helper that binds its parameter (with the
helper's own protocol). Accepted: a TCP and a UDP socket on one number,
port 0, a port in a comment or a URL, a connect (also in a file with a
binding helper), and a port bound twice in one file.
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
UDPB = ": !UdpSocket NetErr s ( udp_bind `127.0.0.1` {} )\n"
TCP_HELPER = ("@ run_case s name i port → v {{ ?? ( tcp_listen `127.0.0.1` port ) {{ T l → {{}} F _ → {{}} }} }}\n"
              "@ main → i {{ ( run_case `one` {} ) ^ 0 }}\n")
UDP_HELPER = ("@ run_case s name i port → v {{ ?? ( udp_bind `127.0.0.1` port ) {{ T l → {{}} F _ → {{}} }} }}\n"
              "@ main → i {{ ( run_case `one` {} ) ^ 0 }}\n")


class TestPorts(unittest.TestCase):
    def test_same_listen_port_in_two_files_is_refused(self):
        rc, out = run({"a.nu": LISTEN.format(18900), "b.nu": LISTEN.format(18900)})
        self.assertEqual(rc, 1)
        self.assertIn("tcp port 18900", out)

    def test_url_and_connect_bind_nothing(self):
        rc, _ = run({"a.nu": LISTEN.format(18901),
                     "b.nu": "( url_parse `http://127.0.0.1:18901/x` )\n( tcp_connect `127.0.0.1` 18901 )\n"})
        self.assertEqual(rc, 0)

    def test_connect_beside_a_binding_helper_binds_nothing(self):
        client = TCP_HELPER.format(0) + "@ other → v { ( tcp_connect `127.0.0.1` 18906 ) }\n"
        rc, _ = run({"a.nu": client, "b.nu": LISTEN.format(18906)})
        self.assertEqual(rc, 0)

    def test_case_helper_port_is_refused(self):
        rc, out = run({"a.nu": TCP_HELPER.format(18902), "b.nu": LISTEN.format(18902)})
        self.assertEqual(rc, 1)
        self.assertIn("tcp port 18902", out)

    def test_udp_helper_takes_its_protocol(self):
        rc, out = run({"a.nu": UDP_HELPER.format(18907), "b.nu": UDPB.format(18907)})
        self.assertEqual(rc, 1)
        self.assertIn("udp port 18907", out)
        rc, _ = run({"a.nu": UDP_HELPER.format(18908), "b.nu": LISTEN.format(18908)})
        self.assertEqual(rc, 0)

    def test_constant_and_sum_are_resolved(self):
        prog = ": i port 18909\n" + UDPB.format("port") + UDPB.format("+ port 1")
        rc, out = run({"a.nu": prog, "b.nu": UDPB.format(18910)})
        self.assertEqual(rc, 1)
        self.assertIn("udp port 18910", out)

    def test_call_split_over_lines_is_seen(self):
        rc, _ = run({"a.nu": ": !TcpListener NetErr l ( tcp_listen `127.0.0.1`\n    18911 )\n",
                     "b.nu": LISTEN.format(18911)})
        self.assertEqual(rc, 1)

    def test_slashes_in_a_string_are_not_a_comment(self):
        rc, _ = run({"a.nu": ": s x `a//b` " + LISTEN.format(18912),
                     "b.nu": LISTEN.format(18912)})
        self.assertEqual(rc, 1)

    def test_tcp_and_udp_may_share(self):
        rc, _ = run({"a.nu": LISTEN.format(18903), "b.nu": UDPB.format(18903)})
        self.assertEqual(rc, 0)

    def test_port_zero_comment_and_one_file_are_accepted(self):
        rc, _ = run({"a.nu": LISTEN.format(0) + "// ( tcp_listen `127.0.0.1` 18904 )\n",
                     "b.nu": LISTEN.format(0) + LISTEN.format(18905) + LISTEN.format(18905),
                     "c.nu": "// ( tcp_listen `127.0.0.1` 18905 ) is gone\n"})
        self.assertEqual(rc, 0)

    def test_the_corpus_is_clean(self):
        with redirect_stdout(io.StringIO()):
            self.assertEqual(ctp.main(["check_test_ports.py"]), 0)


if __name__ == "__main__":
    unittest.main()
