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
binding helper), and a port bound twice in one file. The parse reads a
helper's arguments and a sum's operands as whole prefix expressions, takes
no body for a foreign declaration, ends no body at a brace in a string,
ends a number at a comment, and resolves a name in its own function: one
it binds there to anything but a number is no constant. A name resolves
to the binding visible where it is used (its innermost block, a local
before a global), a binding any assignment in the file resolves to is no
constant, a difference is read like a sum, and a helper handing back a
slice is a helper too.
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


def run(files, root_files=None):
    """Check a corpus of `files`; `root_files` stand in for the repository
    root's own files (an import nurlc finds there)."""
    if root_files is not None:
        with tempfile.TemporaryDirectory() as r:
            for name, text in root_files.items():
                os.makedirs(os.path.dirname(os.path.join(r, name)), exist_ok=True)
                with open(os.path.join(r, name), "w", encoding="utf-8") as f:
                    f.write(text)
            saved, ctp.ROOT = ctp.ROOT, r
            try:
                return run(files)
            finally:
                ctp.ROOT = saved
    with tempfile.TemporaryDirectory() as d:
        for name, text in files.items():
            os.makedirs(os.path.dirname(os.path.join(d, name)), exist_ok=True)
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

    # (the second review of github#3132)
    def test_helper_arguments_are_whole_expressions(self):
        helper = ("@ serve i base i port → v { ?? ( tcp_listen `127.0.0.1` port ) { T l → {} F _ → {} } }\n"
                  "@ main → i { ( serve + 18900 1 18950 ) ^ 0 }\n")
        rc, out = run({"a.nu": helper, "b.nu": LISTEN.format(18950)})
        self.assertEqual(rc, 1)
        self.assertIn("tcp port 18950", out)

    def test_a_name_bound_otherwise_in_its_function_is_no_constant(self):
        a = ("@ f1 → v { : i port 18917 ( nurl_println_int port ) }\n"
             "@ f2 TcpListener l → v { : i port ( tcp_local_port l ) ( tcp_listen `127.0.0.1` port ) }\n")
        rc, _ = run({"a.nu": a, "b.nu": LISTEN.format(18917)})
        self.assertEqual(rc, 0)

    def test_a_foreign_declaration_takes_no_body(self):
        a = ("& `c` @ getpid → i32\n"
             "@ serve i port → v { ?? ( tcp_listen `127.0.0.1` port ) { T l → {} F _ → {} } }\n"
             "@ main → i { ( serve 18920 ) ^ 0 }\n")
        rc, out = run({"a.nu": a, "b.nu": LISTEN.format(18920)})
        self.assertEqual(rc, 1)
        self.assertIn("tcp port 18920", out)

    def test_a_brace_in_a_string_ends_no_body(self):
        a = ("@ serve i port → v { ( nurl_println `}` ) ?? ( tcp_listen `127.0.0.1` port ) { T l → {} F _ → {} } }\n"
             "@ main → i { ( serve 18930 ) ^ 0 }\n")
        rc, out = run({"a.nu": a, "b.nu": LISTEN.format(18930)})
        self.assertEqual(rc, 1)
        self.assertIn("tcp port 18930", out)

    def test_a_nested_sum_is_read_whole(self):
        rc, out = run({"a.nu": LISTEN.format("+ + 18900 1 2"), "b.nu": LISTEN.format(18903)})
        self.assertEqual(rc, 1)
        self.assertIn("tcp port 18903", out)

    def test_a_comment_right_after_a_number_ends_it(self):
        a = ": !TcpListener NetErr l ( tcp_listen `127.0.0.1` 18902// the port\n)\n"
        rc, out = run({"a.nu": a, "b.nu": LISTEN.format(18902)})
        self.assertEqual(rc, 1)
        self.assertIn("tcp port 18902", out)

    # (the third review of github#3132)
    def test_a_helper_handing_back_a_slice_is_read(self):
        a = ("@ serve i port → [i { ?? ( tcp_listen `127.0.0.1` port ) { T l → {} F _ → {} } }\n"
             "@ main → i { ( serve 18950 ) ^ 0 }\n")
        rc, out = run({"a.nu": a, "b.nu": LISTEN.format(18950)})
        self.assertEqual(rc, 1)
        self.assertIn("tcp port 18950", out)

    def test_a_name_bound_in_two_blocks_is_each_blocks_own(self):
        a = ("@ main → i {\n"
             "    ? T { : i port 18920 ( tcp_listen `127.0.0.1` port ) } { : i port 18921 ( tcp_listen `127.0.0.1` port ) }\n"
             "    ^ 0\n}\n")
        rc, out = run({"a.nu": a, "b.nu": LISTEN.format(18920)})
        self.assertEqual(rc, 1)
        self.assertIn("tcp port 18920", out)
        rc, out = run({"a.nu": a, "b.nu": LISTEN.format(18921)})
        self.assertEqual(rc, 1)
        self.assertIn("tcp port 18921", out)

    def test_a_difference_is_read(self):
        rc, out = run({"a.nu": LISTEN.format("- 18903 1"), "b.nu": LISTEN.format(18902)})
        self.assertEqual(rc, 1)
        self.assertIn("tcp port 18902", out)

    def test_a_global_another_function_assigns_is_no_constant(self):
        # (no clash is claimed for it, and its bind is refused as unread)
        a = (": ~ i port 18950\n"
             "@ reset → v { = port 0 }\n"
             "@ main → i { ( reset ) ( tcp_listen `127.0.0.1` port ) ^ 0 }\n")
        rc, out = run({"a.nu": a, "b.nu": LISTEN.format(18950)})
        self.assertEqual(rc, 1)
        self.assertNotIn("tcp port 18950", out)
        self.assertIn("a.nu:3: the port of this tcp bind cannot be read", out)

    def test_a_local_shadowing_a_global_leaves_it_constant(self):
        a = (": i port 18951\n"
             "@ other → v { : ~ i port 1 = port 2 }\n"
             "@ main → i { ( tcp_listen `127.0.0.1` port ) ^ 0 }\n")
        rc, out = run({"a.nu": a, "b.nu": LISTEN.format(18951)})
        self.assertEqual(rc, 1)
        self.assertIn("tcp port 18951", out)

    def test_an_inferred_local_shadowing_a_global_leaves_it_constant(self):
        a = (": i port 18952\n"
             "@ other → v { : ~ port 1 = port 2 }\n"
             "@ main → i { ( tcp_listen `127.0.0.1` port ) ^ 0 }\n")
        rc, out = run({"a.nu": a, "b.nu": LISTEN.format(18952)})
        self.assertEqual(rc, 1)
        self.assertIn("tcp port 18952", out)

    def test_an_inferred_local_is_its_blocks_constant(self):
        a = "@ main → i {\n    : port 18953\n    ( tcp_listen `127.0.0.1` port )\n    ^ 0\n}\n"
        rc, out = run({"a.nu": a, "b.nu": LISTEN.format(18953)})
        self.assertEqual(rc, 1)
        self.assertIn("tcp port 18953", out)

    def test_a_lowercase_registered_type_is_the_annotation(self):
        # (`box` is a struct here, so `: ~ box port …` binds `port`, a
        # local: its write leaves the global 18954 constant)
        a = (": box { i v }\n"
             ": i port 18954\n"
             "@ other → v { : ~ box port @ box { 1 } = port @ box { 2 } }\n"
             "@ main → i { ( tcp_listen `127.0.0.1` port ) ^ 0 }\n")
        rc, out = run({"a.nu": a, "b.nu": LISTEN.format(18954)})
        self.assertEqual(rc, 1)
        self.assertIn("tcp port 18954", out)

    def test_a_capitalized_name_no_type_has_is_an_inferred_binding(self):
        a = "@ main → i {\n    : Port 18955\n    ( tcp_listen `127.0.0.1` Port )\n    ^ 0\n}\n"
        rc, out = run({"a.nu": a, "b.nu": LISTEN.format(18955)})
        self.assertEqual(rc, 1)
        self.assertIn("tcp port 18955", out)

    def test_a_local_shadowing_a_parameter_is_the_port_bound(self):
        a = ("@ serve i port → v {\n    : port 18956\n"
             "    ( tcp_listen `127.0.0.1` port )\n}\n"
             "@ main → i { ( serve 18957 ) ^ 0 }\n")
        rc, out = run({"a.nu": a, "b.nu": LISTEN.format(18956)})
        self.assertEqual(rc, 1)
        self.assertIn("tcp port 18956", out)
        rc, out = run({"a.nu": a, "b.nu": LISTEN.format(18957)})
        self.assertEqual(rc, 0, out)

    def test_a_slice_parameter_is_no_type_parameter_list(self):
        a = ("@ count i n [i xs → i { ^ 0 }\n"
             "@ main → i {\n    : port 18960\n    ( tcp_listen `127.0.0.1` port )\n    ^ 0\n}\n")
        rc, out = run({"a.nu": a, "b.nu": LISTEN.format(18960)})
        self.assertEqual(rc, 1)
        self.assertIn("tcp port 18960", out)

    def test_a_type_parameter_is_a_type_only_in_its_function(self):
        a = ("@ ident [port] port x → port { ^ x }\n"
             "@ main → i {\n    : port 18961\n    ( tcp_listen `127.0.0.1` port )\n    ^ 0\n}\n")
        rc, out = run({"a.nu": a, "b.nu": LISTEN.format(18961)})
        self.assertEqual(rc, 1)
        self.assertIn("tcp port 18961", out)

    def test_files_importing_each_other_see_each_others_types(self):
        # (x.nu is checked first; y.nu, reached from it, still sees Box)
        x = "$ `y.nu`\n: Box { i v }\n"
        y = ("$ `x.nu`\n: i port 18962\n"
             "@ other → v { : ~ Box port @ Box { 1 } = port @ Box { 2 } }\n"
             "@ main → i { ( tcp_listen `127.0.0.1` port ) ^ 0 }\n")
        rc, out = run({"x.nu": x, "y.nu": y, "z.nu": LISTEN.format(18962)})
        self.assertEqual(rc, 1)
        self.assertIn("tcp port 18962", out)

    SHADOW = ("$ `{}`\n: i port {}\n"
              "@ other → v {{ : ~ PortCell port @ PortCell {{ 1 }} = port @ PortCell {{ 2 }} }}\n"
              "@ main → i {{ ( tcp_listen `127.0.0.1` port ) ^ 0 }}\n")

    def test_an_import_is_found_beside_its_importer_first(self):
        a = self.SHADOW.format("port_types.nu", 18963)
        rc, out = run({"a.nu": a, "port_types.nu": ": PortCell { i v }\n", "b.nu": LISTEN.format(18963)},
                      root_files={"port_types.nu": ": OtherCell { i v }\n"})
        self.assertEqual(rc, 1)
        self.assertIn("tcp port 18963", out)

    def test_an_import_without_its_suffix_is_found(self):
        a = self.SHADOW.format("port_types", 18964)
        rc, out = run({"a.nu": a, "port_types.nu": ": PortCell { i v }\n", "b.nu": LISTEN.format(18964)})
        self.assertEqual(rc, 1)
        self.assertIn("tcp port 18964", out)

    def test_an_aliased_imports_types_are_not_bare_names(self):
        a = ("$ `model.nu` m\n"
             "@ main → i {\n    : portbox 18965\n    ( tcp_listen `127.0.0.1` portbox )\n    ^ 0\n}\n")
        rc, out = run({"a.nu": a, "model.nu": ": portbox { i value }\n", "b.nu": LISTEN.format(18965)})
        self.assertEqual(rc, 1)
        self.assertIn("tcp port 18965", out)

    def test_hexadecimal_and_binary_ports_are_read(self):
        a = ": i port 0x4A1E\n@ main → i { ( tcp_listen `127.0.0.1` port ) ( tcp_listen `127.0.0.1` 0b100101000011111 ) ^ 0 }\n"
        rc, out = run({"a.nu": a, "b.nu": LISTEN.format(18974), "c.nu": LISTEN.format(18975)})
        self.assertEqual(rc, 1)
        self.assertIn("tcp port 18974", out)
        self.assertIn("tcp port 18975", out)

    def test_a_bind_whose_port_cannot_be_read_is_refused(self):
        a = "@ main → i { : i p ( pick_port ) ( tcp_listen `127.0.0.1` p ) ^ 0 }\n"
        rc, out = run({"a.nu": a})
        self.assertEqual(rc, 1)
        self.assertIn("the port of this tcp bind cannot be read", out)

    def test_a_port_read_back_from_the_system_is_no_fixed_one(self):
        a = ("@ main → i {\n    : !UdpSocket NetErr s ( udp_bind `127.0.0.1` 0 )\n"
             "    : i lport ( udp_local_port s )\n"
             "    : !UdpSocket NetErr t ( udp_bind_opts `127.0.0.1` lport 1 )\n    ^ 0\n}\n")
        rc, out = run({"a.nu": a})
        self.assertEqual(rc, 0, out)

    def test_a_function_returning_a_literal_port_is_read(self):
        a = "@ port → i { ^ 18966 }\n@ main → i { ( tcp_listen `127.0.0.1` ( port ) ) ^ 0 }\n"
        rc, out = run({"a.nu": a, "b.nu": LISTEN.format(18966)})
        self.assertEqual(rc, 1)
        self.assertIn("tcp port 18966", out)

    def test_a_first_slice_parameter_is_no_type_parameter_list(self):
        a = ("@ serve [i xs i port → v {\n    : [i ys [i | 1]\n"
             "    ( tcp_listen `127.0.0.1` port )\n}\n"
             "@ main → i { ( serve 0 18967 ) ^ 0 }\n")
        rc, out = run({"a.nu": a, "b.nu": LISTEN.format(18967)})
        self.assertEqual(rc, 1)
        self.assertIn("tcp port 18967", out)

    def test_raw_after_an_import_opens_a_declaration(self):
        a = ("$ `types.nu` raw @ marker → v {}\n: i port 18968\n"
             "@ other → v { : ~ Box port @ Box { 1 } = port @ Box { 2 } }\n"
             "@ main → i { ( tcp_listen `127.0.0.1` port ) ^ 0 }\n")
        rc, out = run({"a.nu": a, "types.nu": ": Box { i v }\n", "b.nu": LISTEN.format(18968)})
        self.assertEqual(rc, 1)
        self.assertIn("tcp port 18968", out)

    def test_an_aliased_modules_plain_imports_give_bare_names(self):
        a = ("$ `model.nu` m\n: i port 18969\n"
             "@ other → v { : ~ Box port @ Box { 1 } = port @ Box { 2 } }\n"
             "@ main → i { ( tcp_listen `127.0.0.1` port ) ^ 0 }\n")
        rc, out = run({"a.nu": a, "model.nu": "$ `box_types.nu`\n", "box_types.nu": ": Box { i v }\n",
                       "b.nu": LISTEN.format(18969)})
        self.assertEqual(rc, 1)
        self.assertIn("tcp port 18969", out)

    def test_a_computed_port_wraps_at_64_bits(self):
        a = "@ main → i { ( tcp_listen `127.0.0.1` + 0x8000000000000000 0x8000000000004998 ) ^ 0 }\n"
        rc, out = run({"a.nu": a, "b.nu": LISTEN.format(18840)})
        self.assertEqual(rc, 1)
        self.assertIn("tcp port 18840", out)

    def test_a_bind_through_an_alias_keeps_its_protocol(self):
        a = "$ `stdlib/std/udp.nu` m\n@ main → i { ( m::udp_bind `127.0.0.1` 18970 ) ^ 0 }\n"
        rc, out = run({"a.nu": a, "b.nu": LISTEN.format(18970)})
        self.assertEqual(rc, 0, out)
        rc, out = run({"a.nu": a, "b.nu": UDPB.format(18970)})
        self.assertEqual(rc, 1)
        self.assertIn("udp port 18970", out)

    def test_explicit_type_arguments_take_no_value_position(self):
        a = ("@ serve [T] i port → v { ( tcp_listen `127.0.0.1` port ) }\n"
             "@ main → i { ( serve [i] 18971 ) ( serve [( Pair i s )] 18972 ) ^ 0 }\n")
        rc, out = run({"a.nu": a, "b.nu": LISTEN.format(18971), "c.nu": LISTEN.format(18972)})
        self.assertEqual(rc, 1)
        self.assertIn("tcp port 18971", out)
        self.assertIn("tcp port 18972", out)

    def test_a_library_import_is_found_in_the_library_alone(self):
        # (a sibling stdlib/ is never the library: its PortCell is not seen,
        # so `: ~ PortCell port …` binds no local, the write reaches the
        # global, and its bind is unread)
        a = self.SHADOW.format("stdlib/port_types.nu", 18973)
        rc, out = run({"a.nu": a, "stdlib/port_types.nu": ": PortCell { i v }\n"},
                      root_files={"stdlib/port_types.nu": ": OtherCell { i v }\n"})
        self.assertEqual(rc, 1)
        self.assertIn("a.nu:4: the port of this tcp bind cannot be read", out)

    def test_a_function_named_like_a_read_back_is_read(self):
        a = ("@ chosen_local_port → i { ^ 18976 }\n"
             "@ main → i { ( tcp_listen `127.0.0.1` ( chosen_local_port ) ) ^ 0 }\n")
        rc, out = run({"a.nu": a, "b.nu": LISTEN.format(18976)})
        self.assertEqual(rc, 1)
        self.assertIn("tcp port 18976", out)

    def test_type_parameters_with_trait_bounds(self):
        for decl in ("[A : Send]", "[A: Send]", "[A: Ord: Show]", "[K: Hash V]"):
            with self.subTest(decl=decl):
                a = (f"@ serve {decl} i value i port → v {{ ( tcp_listen `127.0.0.1` port ) }}\n"
                     "@ main → i { ( serve [i] 1 0 ) ( serve [i] 2 18977 ) ^ 0 }\n")
                rc, out = run({"a.nu": a, "b.nu": LISTEN.format(18977)})
                self.assertEqual(rc, 1)
                self.assertIn("tcp port 18977", out)
                self.assertNotIn("cannot be read", out)

    def test_compound_type_arguments_take_no_value_position(self):
        for targ in ("[*i]", "[?i]", "[??i]", "[*?i]", "[%Show]", "[ *i ]", "[( @ i i )]"):
            with self.subTest(targ=targ):
                a = ("@ serve [T] i port → v { ( tcp_listen `127.0.0.1` port ) }\n"
                     f"@ main → i {{ ( serve {targ} 0 ) ( serve {targ} 18978 ) ^ 0 }}\n")
                rc, out = run({"a.nu": a, "b.nu": LISTEN.format(18978)})
                self.assertEqual(rc, 1)
                self.assertIn("tcp port 18978", out)
                self.assertNotIn("cannot be read", out)


if __name__ == "__main__":
    unittest.main()
