#!/usr/bin/env python3
"""Rejected compilation must preserve diagnostics, emit no IR and release owners."""
import os
from pathlib import Path
import re
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]

class CompilerCleanupTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix='nurl-compiler-errors-')
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.compiler = Path(os.environ.get('NURLC', ROOT/'build/nurlc')).resolve()
        self.env = {**os.environ, 'NURL_STDLIB': str(ROOT), 'DEBUGINFOD_URLS': '',
                    'ASAN_OPTIONS': 'detect_leaks=1:halt_on_error=1',
                    'LSAN_OPTIONS': 'use_stacks=0', 'UBSAN_OPTIONS': 'halt_on_error=1'}

    def reject(self, path, *flags, data=None, diagnostic=b'error:'):
        run = subprocess.run([str(self.compiler), *flags, str(path)],
            cwd=ROOT, input=data, capture_output=True, env=self.env, timeout=60)
        self.assertEqual(run.returncode, 1, run.stderr.decode(errors='replace'))
        self.assertEqual(run.stdout, b'', run.stdout[:500])
        self.assertIn(diagnostic, run.stderr)
        self.assertNotIn(b'Sanitizer', run.stderr)
        self.assertNotIn(b'runtime error:', run.stderr)
        self.assertNotIn(b'internal compiler error:', run.stderr)

    def test_body_errors_across_output_modes(self):
        path = self.root/'input.nu'
        path.write_text('@ broken → i { ^ missing_a }\n@ main → i { ^ missing_b }\n')
        for flags in [(), ('--check',), ('--g',), ('--lint',),
                      ('--split=2', '--split-min=1', f'--split-out={self.root}/part')]:
            with self.subTest(flags=flags):
                self.reject(path, *flags, diagnostic=b'2 previous errors')
        self.assertEqual(list(self.root.glob('part.*')), [])

    def test_stdin_errors_use_live_source_and_release_it(self):
        path = self.root/'input.nu'
        path.write_text('@ main → i { ^ 0 }\n')
        self.reject(path, '--stdin', '--check',
                    data='@ main → i { ^ unsaved_name }\n'.encode(),
                    diagnostic=b'unsaved_name')

    def test_lint_import_walk_releases_mutable_cursors(self):
        run = subprocess.run([str(self.compiler), '--lint', '--check',
                              str(ROOT/'compiler/tests/argv_test.nu')],
            cwd=ROOT, capture_output=True, env=self.env, timeout=60)
        self.assertEqual(run.returncode, 0, run.stderr.decode(errors='replace'))
        self.assertEqual(run.stdout, b'')
        self.assertNotIn(b'Sanitizer', run.stderr)
        self.assertNotIn(b'runtime error:', run.stderr)

    def test_prepasses_deferred_checks_and_import_recovery(self):
        cases = ['diag_import_missing', 'diag_generic_fn_unclosed',
                 'diag_generic_struct_unclosed', 'diag_trait_order_assoc_missing',
                 'diag_generic_body_error_loc', 'diag_match_arm_recover',
                 'borrow_sink_enum_after', 'diag_bad_type_token',
                 'diag_closure_arity_few', 'diag_send_chan_send',
                 'should_fail_unterminated_trait', 'diag_removed_print_bool']
        for case in cases:
            with self.subTest(case=case):
                self.reject(ROOT/f'compiler/tests/{case}.nu', '--check')

    def test_flag_bits_of_the_engine_are_distinct(self):
        # Two branches that each take the next free bit merge without a
        # conflict, and one flag then means both (AGORA-1577, twice in a day).
        source = (ROOT / 'compiler/nurlc.nu').read_text()
        for prefix in ('FX_', 'ETF_'):
            bits = {}
            for name, value in re.findall(r'^: i (%s[A-Z_0-9]+) (\d+)' % prefix, source, re.M):
                self.assertEqual(int(value) & (int(value) - 1), 0, name)
                self.assertNotIn(value, bits, '%s and %s are the same bit' % (name, bits.get(value)))
                bits[value] = name
            self.assertGreater(len(bits), 3, prefix)
        # The same of the tags that keep the engine's memo keys apart.
        tags = re.findall(r'^: i (TG_[A-Z_0-9]+) (\d+)', source, re.M)
        self.assertGreater(len(tags), 30)
        self.assertEqual(len({value for _, value in tags}), len(tags), sorted(tags, key=lambda t: int(t[1])))

    def test_compiler_key_isolation_table_is_complete(self):
        # Every compiler-internal symbol-table key in compiler/nurlc.nu must be
        # listed in __COMP_WHOLE_KEYS / __COMP_SIDE_KEYS / __COMP_PREFIX_KEYS so
        # no user identifier can overwrite compiler metadata (AGORA-1552).
        source = (ROOT / 'compiler/nurlc.nu').read_text()
        def parse_list(name):
            m = re.search(rf'^: s {name} `([^`]*)`', source, re.M)
            self.assertIsNotNone(m, f'missing {name} in compiler/nurlc.nu')
            return set(m.group(1).split())

        listed_whole = parse_list('__COMP_WHOLE_KEYS')
        listed_side = parse_list('__COMP_SIDE_KEYS')
        listed_prefix = parse_list('__COMP_PREFIX_KEYS')
        listed_all = listed_whole | listed_side | listed_prefix

        fn_defs = set(re.findall(
            r'^\s*(?:pub\s+|inline\s+|unsafe\s+|simd\s+)*@\s+([a-zA-Z_][a-zA-Z0-9_]*)\b',
            source, re.M))

        whole = set()
        for m in re.finditer(
            r'nurl_sym_(?:def|def_module|get|get_here|len|set|set_deep|int|append|append_word|append_line|has_word|word_index|depth_of|index_of|tail)\s+\S+\s+`(__[a-zA-Z0-9_]+)`',
            source):
            k = m.group(1)
            if k.endswith('__') or (k not in fn_defs and not k.startswith('__nurl_')):
                whole.add(k)

        # Strip line comments outside backtick strings for balanced call scanning.
        code = re.sub(r'(?m)(`[^`\n]*`)|//[^\n]*', lambda m: m.group(1) or '', source)

        def balanced_calls(text, fn_re):
            for m in re.finditer(r'\(\s*(?:' + fn_re + r')\s+', text):
                i = m.end()
                depth = 1
                in_bt = False
                limit = min(len(text), i + 4000)
                while i < limit and depth > 0:
                    ch = text[i]
                    if ch == '`':
                        in_bt = not in_bt
                    elif not in_bt:
                        if ch == '(':
                            depth += 1
                        elif ch == ')':
                            depth -= 1
                    i += 1
                if depth == 0:
                    yield text[m.end():i - 1]

        def split_top_args(argstr):
            args = []
            i, n = 0, len(argstr)
            while i < n:
                while i < n and argstr[i].isspace():
                    i += 1
                if i >= n:
                    break
                start = i
                if argstr[i] == '`':
                    i += 1
                    while i < n and argstr[i] != '`':
                        i += 1
                    i += 1
                elif argstr[i] == '(':
                    depth = 1
                    in_bt = False
                    i += 1
                    while i < n and depth > 0:
                        if argstr[i] == '`':
                            in_bt = not in_bt
                        elif not in_bt:
                            if argstr[i] == '(':
                                depth += 1
                            elif argstr[i] == ')':
                                depth -= 1
                        i += 1
                else:
                    while i < n and not argstr[i].isspace() and argstr[i] not in '()':
                        i += 1
                args.append(argstr[start:i])
            return args

        side = set()
        for call in balanced_calls(code, r'nurl_sym_(?:get2|len2|int2|has_word2)|sym_word_set|sym_list_has'):
            args = split_top_args(call)
            if len(args) >= 3:
                m = re.fullmatch(r'`(__[a-zA-Z0-9_]+)`', args[2])
                if m:
                    side.add(m.group(1))

        for call in balanced_calls(code, r'nurl_str_cat[234]?'):
            args = split_top_args(call)
            for a in args[1:]:
                m = re.fullmatch(r'`(__[a-zA-Z0-9_]+)`', a)
                if m:
                    side.add(m.group(1))

        prefix = set()
        for m in re.finditer(
            r'nurl_sym_(?:def|def_module|get|get_here|len|set|set_deep|int|append|append_word|append_line|has_word|word_index|depth_of|index_of|tail)\s+\S+\s+\(\s*nurl_str_cat[234]?\s+`(__[a-zA-Z0-9_]+)`',
            source):
            k = m.group(1)
            if k not in ('__enc_', '__len_'):
                prefix.add(k)

        missing_whole = sorted(whole - listed_all)
        missing_side = sorted(side - listed_side)
        missing_prefix = sorted(prefix - listed_prefix)
        self.assertEqual(missing_whole, [], f'missing whole keys in __COMP_WHOLE_KEYS: {missing_whole}')
        self.assertEqual(missing_side, [], f'missing side keys in __COMP_SIDE_KEYS: {missing_side}')
        self.assertEqual(missing_prefix, [], f'missing prefix keys in __COMP_PREFIX_KEYS: {missing_prefix}')

    def test_all_corpus_rejections_release_the_compilation(self):
        # Derive the sweep from current golden verdicts instead of preserving
        # a historical count. Use the real runners' per-fixture compiler flags.
        cases = sorted(path.stem for path in (ROOT/'compiler/tests/outputs').glob('*.txt')
                       if path.read_bytes().startswith(b'COMPILE FAIL\n'))
        self.assertTrue(cases, 'no rejected-source fixtures found')
        for case in cases:
            with self.subTest(case=case):
                flag = subprocess.run(['bash', '-c',
                    'source compiler/tests/test_harness.sh; test_compiler_flag "$1"',
                    'compiler-cleanup', case], cwd=ROOT, capture_output=True,
                    text=True, timeout=10, check=True).stdout.strip()
                self.reject(ROOT/f'compiler/tests/{case}.nu', '--check',
                            *([flag] if flag else []))

    def test_error_limit_still_cleans_the_compilation(self):
        path = self.root/'many.nu'
        path.write_text(''.join(f'@ broken_{i} → i {{ ^ missing_{i} }}\n' for i in range(30)))
        self.reject(path, '--check', diagnostic=b'too many errors (20)')

    def test_invalid_cli_returns_without_leaking_arguments(self):
        path = self.root/'input.nu'
        path.write_text('@ main → i { ^ 0 }\n')
        for flags in [('--check', 'second.nu'), ('--split=2',), ('--g', '--split=2', '--split-out=x')]:
            with self.subTest(flags=flags):
                self.reject(path, *flags, diagnostic=b'nurlc')

if __name__ == '__main__':
    unittest.main(verbosity=2)
