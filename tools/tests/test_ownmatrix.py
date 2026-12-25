#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""tools/fuzz/ownmatrix.py makes the programs it says it makes: every type,
source, consumer, context and exit occurs, a sample repeats with its seed, and
the numbers it calls right are right. (That it finds faults is seen by running
it: CI does.)"""
import argparse
import os
import re
import sys
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, 'tools', 'fuzz'))
import ownmatrix as om  # noqa: E402

ALL = argparse.Namespace(type=None, source=None, via=None, consumer=None, after=None, context=None, exit=None)


class OwnMatrix(unittest.TestCase):
    def test_every_name_is_in_some_program(self):
        axes = om.axes_of(ALL)
        # each name with the first partners that make a program
        for i, names in enumerate(axes):
            for n in names:
                rest = [x if j != i else [n] for j, x in enumerate(axes)]
                cells = om.sample(rest, 1, 3)
                self.assertEqual(len(cells), 1, n)
                self.assertEqual(cells[0][i], n)

    def test_a_sample_repeats_with_its_seed(self):
        axes = om.axes_of(ALL)
        a, b, c = (sorted(om.sample(axes, 200, s)) for s in (5, 5, 6))
        self.assertEqual(a, b)
        self.assertNotEqual(a, c)
        self.assertEqual(len(set(a)), 200)

    def right(self, cell):
        return om.build(tuple(cell.split('/')), 'f')[1]

    def test_the_numbers_a_right_run_reads(self):
        # value 1 read once
        self.assertEqual(self.right('H/local/sink/none/top/end'), (1, 1))
        # one of two values, by the condition
        self.assertEqual(self.right('H/join/sink/none/top/end'), (1, 2))
        # handed on by a call that may give another (5): the source keeps its own
        self.assertEqual(self.right('H/mut+pick/in/read/top/end'), (101, 501))
        self.assertEqual(self.right('H/param_name2+id/ret/none/top/end'), (101, 101))
        # consumed, given a new value (3), read
        self.assertEqual(self.right('H/mut/sink/set_read/top/end'), (103, 103))
        # a caller's value: new from the loop's second turn on, and at the end
        self.assertEqual(self.right('String/inoutp/in/set_read/loop/end'), (103030303, 103030303))
        # a panic in the first turn where the condition holds
        self.assertEqual(self.right('String/local/in/none/top/panic'), (-5, 1))

    def test_the_types_of_a_batch_share_no_variant(self):
        cells = [(t, 'enum', 'in', 'none', 'top', 'end') for t in om.TBY]
        cells = [c for c in cells if om.exists(c)]
        names = re.findall(r'^: \| EN_\w+ \{ (\w+) .* (\w+) i \}', om.program(cells)[0], re.M)
        self.assertEqual(len(names), len({c[0] for c in cells}))
        self.assertEqual(len({v for p in names for v in p}), 2 * len(names))

    def test_a_program_is_one_file_with_a_line_range_a_cell(self):
        cells = [('H', 'local', 'sink', 'none', 'top', 'end'), ('String', 'mut', 'push', 'read', 'arm', 'early')]
        src, where, want = om.program(cells)
        lines = src.split('\n')
        for i, (a, b) in enumerate(where):
            self.assertTrue(any(f'@ f{i} ' in x for x in lines[a - 1:b]), i)
        self.assertEqual(len(want), 2)


if __name__ == '__main__':
    unittest.main()
