#!/usr/bin/env python3
"""Rejected compilation must preserve diagnostics, emit no IR and release owners."""
from concurrent.futures import ThreadPoolExecutor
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

    def test_device_functions_that_take_an_address_are_raw(self):
        # stdlib/hal's functions of a plain number that reaches memory are raw
        # to a program by a list in nurlc.nu: mmio_write64 was not on it, and
        # checked code wrote anywhere (AGORA-2096).
        listed = set(re.search(r'@ __bck_raw_addr_call_l s base → b \{\s*\^ \( str_contains_word `([^`]*)`',
                               (ROOT / 'compiler/nurlc.nu').read_text())[1].split())
        bodies = {}
        for path in sorted((ROOT / 'stdlib/hal').glob('*.nu')):
            text = re.sub(r'`[^`]*`|//[^\n]*', '``', path.read_text())
            for m in re.finditer(r'^((?:\w+ )*)@ (\w+) ([^{]*?)→ [^{]*\{', text, re.M):
                depth, end = 1, m.end()
                while depth:
                    depth += {'{': 1, '}': -1}.get(text[end], 0)
                    end += 1
                bodies[m[2]] = (path.name, m[3].split(), text[m.end():end])
        reach = {n for n, (_, _, body) in bodies.items() if '# *' in body}
        self.assertIn('mmio_write32', reach)
        while True:
            more = {n for n, (_, _, body) in bodies.items()
                    if any(re.search(r'\( %s\b' % c, body) for c in reach)} - reach
            if not more:
                break
            reach |= more
        # (esp32.nu's give the registers of one chip, at addresses of their own.)
        open_ = sorted(n for n in reach - listed
                       if not n.startswith('__') and bodies[n][0] != 'esp32.nu' and bodies[n][1][:1] == ['i'])
        self.assertEqual(open_, [])

    def test_no_global_knows_a_lexer_by_its_address(self):
        # The next lexer may stand where a freed one stood, and what was kept of
        # the first is then an answer about the second (AGORA-1932). A global
        # keeps `( nurl_lex_id lex )`, or a lexer that it uses as one:
        # nurl_lex_free clears g_stmt_lex and g_try_lex, and g_try_out is read
        # beside g_try_lex only.
        source = (ROOT / 'compiler/nurlc.nu').read_text()
        kept = set(re.findall(r'(?<![=!<>])=\s+(g_\w+)\s+(?:lex|lx)\b', source))
        self.assertEqual(kept, {'g_stmt_lex', 'g_try_out'})
        asked = set(re.findall(r'[=!]=\s+(?:lex|lx)\s+(g_\w+)|[=!]=\s+(g_\w+)\s+(?:lex|lx)\b', source))
        self.assertEqual({a or b for a, b in asked}, {'g_try_lex'})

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
            r'^\s*(?:pub\s+|inline\s+|unsafe\s+|raw\s+|simd\s+)*@\s+([a-zA-Z_][a-zA-Z0-9_]*)\b',
            source, re.M))

        whole = set()
        for m in re.finditer(
            r'nurl_sym_(?:def|def_module|get|get_here|len|set|set_deep|int|append|append_word|append_line|has_word|word_index|depth_of|index_of|tail)\s+\S+\s+`(__[a-zA-Z0-9_]+)`',
            source):
            k = m.group(1)
            if k.endswith('__') or (k not in fn_defs and not k.startswith('__nurl_')):
                whole.add(k)

        # Single-pass tokenizer over compiler/nurlc.nu (skips comments and never
        # matches calls inside backtick string literals; no length cap).
        tok_re = re.compile(r'//[^\n]*|`[^`]*`|\(|\)|[^\s()`]+')
        toks = [t for t in tok_re.findall(source) if not t.startswith('//')]
        sym2_fns = {
            'nurl_sym_get2', 'nurl_sym_len2', 'nurl_sym_int2', 'nurl_sym_has_word2',
            'sym_word_set', 'sym_list_has',
        }
        cat_fns = {'nurl_str_cat', 'nurl_str_cat2', 'nurl_str_cat3', 'nurl_str_cat4'}
        key_lit_re = re.compile(r'^`(__[a-zA-Z0-9_]+)`$')

        side = set()
        nt = len(toks)
        idx = 0
        while idx + 1 < nt:
            if toks[idx] == '(' and (toks[idx + 1] in sym2_fns or toks[idx + 1] in cat_fns):
                fn = toks[idx + 1]
                # Collect top-level argument tokens (None for compound `( ... )` args)
                # until the matching `)`.
                top_args = []
                j = idx + 2
                depth = 1
                while j < nt and depth > 0:
                    tk = toks[j]
                    if tk == '(':
                        if depth == 1:
                            top_args.append(None)
                        depth += 1
                    elif tk == ')':
                        depth -= 1
                    elif depth == 1:
                        top_args.append(tk)
                    j += 1
                self.assertEqual(depth, 0, f'unterminated call to {fn} near token {idx}')
                if fn in sym2_fns and len(top_args) >= 3 and top_args[2]:
                    m = key_lit_re.match(top_args[2])
                    if m:
                        side.add(m.group(1))
                elif fn in cat_fns:
                    for a in top_args[1:]:
                        if a:
                            m = key_lit_re.match(a)
                            if m:
                                side.add(m.group(1))
            idx += 1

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
        # One shell gives every fixture's flag, and the compilers run side by
        # side: a thousand of them in turn took two minutes of four cores.
        flags = subprocess.run(['bash', '-c',
            'source compiler/tests/test_harness.sh; for c; do printf "%s\\n" "$(test_compiler_flag "$c")"; done',
            'compiler-cleanup', *cases], cwd=ROOT, capture_output=True,
            text=True, timeout=60, check=True).stdout
        flags = [line.strip() for line in flags.splitlines()]
        self.assertEqual(len(flags), len(cases), 'one line of flags for each fixture')
        with ThreadPoolExecutor(os.cpu_count()) as pool:
            runs = [pool.submit(self.reject, ROOT/f'compiler/tests/{case}.nu', '--check',
                                *([flag] if flag else [])) for case, flag in zip(cases, flags)]
        for case, run in zip(cases, runs):
            with self.subTest(case=case):
                run.result()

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
