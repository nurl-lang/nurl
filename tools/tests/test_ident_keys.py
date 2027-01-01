#!/usr/bin/env python3
"""Sweep: no program identifier spelling a compiler table key may alter IR or diagnostics (AGORA-1552)."""
import os
from pathlib import Path
import re
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]


def extract_key_lists():
    src = (ROOT / 'compiler/nurlc.nu').read_text()
    def get(name):
        m = re.search(rf'^: s {name} `([^`]*)`', src, re.M)
        assert m, f'missing {name}'
        return sorted(m.group(1).split())
    return get('__COMP_WHOLE_KEYS'), get('__COMP_SIDE_KEYS'), get('__COMP_PREFIX_KEYS')


def normalize_ir(ir: str, names: list[str], marked: bool) -> str:
    """Replace test identifiers with neutral tokens without masking mark mismatches."""
    # Sort longest first so e.g. n__idx_0__type is replaced before n__idx_0,
    # while keeping each name's original positional index. When marked=True,
    # only the marked spelling (`nm + '.'`) is replaced so a declaration/call
    # mismatch (`@f__ptr.` vs `@f__ptr`) remains visible.
    out = ir
    suffix = '.' if marked else ''
    for idx, nm in sorted(enumerate(names), key=lambda p: len(p[1]), reverse=True):
        out = out.replace(nm + suffix, f'__NORM_{idx}__')
    return out


class SummaryFieldsTest(unittest.TestCase):
    """Two fields of a function's summary with one number are one field: what is merged into the
    one is read as the other's, and nothing else says so."""

    def test_no_two_fields_of_a_summary_share_a_number(self):
        src = (ROOT / 'compiler/nurlc.nu').read_text()
        fields = re.findall(r'^: i (SM_[A-Z0-9_]+) (\d+)', src, re.M)
        width = int(dict(fields)['SM_W'])
        seen = {}
        for name, number in fields:
            if name == 'SM_W':
                continue
            self.assertNotIn(number, seen, f'{name} and {seen.get(number)} are both {number}')
            self.assertLess(int(number), width, f'{name} is past SM_W')
            seen[number] = name


class IdentKeysSweepTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.compiler = Path(os.environ.get('NURLC', ROOT / 'build/nurlc')).resolve()
        cls.env = {**os.environ, 'NURL_STDLIB': str(ROOT)}
        cls.whole, cls.side, cls.prefix = extract_key_lists()

    def compile_ir(self, code: str, extra_files: dict[str, str] | None = None, flags: tuple[str, ...] = ()) -> tuple[int, str, str]:
        with tempfile.TemporaryDirectory(prefix='nurl-ident-keys-') as td:
            root = Path(td)
            if extra_files:
                for rel, body in extra_files.items():
                    p = root / rel
                    p.parent.mkdir(parents=True, exist_ok=True)
                    p.write_text(body)
            src = root / 'main.nu'
            src.write_text(code)
            run = subprocess.run(
                [str(self.compiler), *flags, str(src)],
                cwd=ROOT, capture_output=True, text=True, env=self.env, timeout=60,
            )
            return run.returncode, run.stdout, run.stderr

    def assert_ir_matches_neutral(self, code_builder, names: list[str], label: str):
        neutral_names = [
            f'__neutral_z_{i}' if nm.startswith('__') else f'neutral_z_{i}'
            for i, nm in enumerate(names)
        ]
        rc_n, ir_n, err_n = self.compile_ir(code_builder(neutral_names))
        self.assertEqual(rc_n, 0, f'{label} neutral failed: {err_n}')
        rc_t, ir_t, err_t = self.compile_ir(code_builder(names))
        self.assertEqual(rc_t, 0, f'{label} ({names[:3]}...) failed: {err_t}')
        self.assertEqual(
            normalize_ir(ir_t, names, marked=True),
            normalize_ir(ir_n, neutral_names, marked=False),
            f'{label}: IR differed for {names[:5]}',
        )

    def test_all_side_keys_locals_and_params_batched(self):
        # Batch 25 side keys per program so all ~395 keys compile in ~16 compiler runs.
        batch_size = 25
        for i in range(0, len(self.side), batch_size):
            batch = self.side[i:i + batch_size]
            names = [f'n{k}' for k in batch]

            def build(ns):
                lines = [
                    '$ `stdlib/core/string.nu`',
                    '@ f i n → i {',
                    '    : ~ i acc n',
                ]
                for idx, nm in enumerate(ns):
                    lines.append(f'    : i {nm} {idx + 1}')
                    lines.append(f'    = acc + acc {nm}')
                lines.append('    ^ acc')
                lines.append('}')
                lines.append('@ g → i {')
                lines.append('    : ~ i n 4')
                lines.append('    : ~ i acc n')
                for idx, nm in enumerate(ns):
                    lines.append(f'    : ~ i {nm} {idx + 2}')
                    lines.append(f'    = {nm} + {nm} 1')
                    lines.append(f'    = acc + acc {nm}')
                lines.append('    ^ + acc n')
                lines.append('}')
                lines.append('@ main → i { ( nurl_println_int + ( f 3 ) ( g ) ) ^ 0 }')
                return '\n'.join(lines) + '\n'

            with self.subTest(batch=i):
                self.assert_ir_matches_neutral(build, names, f'side_batch_{i}')

    def test_all_whole_keys_locals_batched(self):
        # Every whole key as a local binding beside an owned String and Bomb (% Drop).
        batch_size = 25
        for i in range(0, len(self.whole), batch_size):
            batch = self.whole[i:i + batch_size]

            def build(ns):
                lines = [
                    '$ `stdlib/core/string.nu`',
                    ': Bomb { String s }',
                    '% Drop Bomb { @ drop Bomb self → v { ( nurl_println_int ( string_len . self s ) ) } }',
                    '@ f → i {',
                    '    : Bomb b @ Bomb { ( string_from `a long enough string for bomb` ) }',
                    '    : String st ( string_from `a long enough string for local` )',
                    '    : ~ i acc ( string_len st )',
                ]
                for idx, nm in enumerate(ns):
                    lines.append(f'    : i {nm} {idx + 1}')
                    lines.append(f'    = acc + acc {nm}')
                lines.append('    ^ acc')
                lines.append('}')
                lines.append('@ main → i { ( nurl_println_int ( f ) ) ^ 0 }')
                return '\n'.join(lines) + '\n'

            with self.subTest(batch=i):
                self.assert_ir_matches_neutral(build, batch, f'whole_batch_{i}')

    def test_all_prefix_keys_locals(self):
        names = [f'{p}0' for p in self.prefix]

        def build(ns):
            lines = ['@ f → i {', '    : ~ i acc 0']
            for idx, nm in enumerate(ns):
                lines.append(f'    : i {nm} {idx + 1}')
                lines.append(f'    = acc + acc {nm}')
            lines.append('    ^ acc')
            lines.append('}')
            lines.append('@ main → i { ( nurl_println_int ( f ) ) ^ 0 }')
            return '\n'.join(lines) + '\n'

        self.assert_ir_matches_neutral(build, names, 'prefix_keys')

    def test_functions_fields_variants_types_closures_inout(self):
        # Functions, struct fields, enum variants, leading-__ types, closures, inout params.
        def build(ns):
            fn_nm, fld_nm, var_nm, ty_nm, io_nm, clo_nm = ns
            return f"""$ `stdlib/core/string.nu`
: {ty_nm} {{ i {fld_nm} }}
: | E {{ {var_nm} i MyOther }}
@ {fn_nm} inout i {io_nm} → i {{
    = {io_nm} + {io_nm} 1
    : ( @ i ) {clo_nm} \\ → i {{ ^ {io_nm} }}
    ^ ( {clo_nm} )
}}
@ main → i {{
    : ~ i x 5
    : {ty_nm} t @ {ty_nm} {{ ( {fn_nm} x ) }}
    : E e @ E {{ {var_nm} . t {fld_nm} }}
    : i r ?? e {{ {var_nm} v → v MyOther → 0 }}
    ( nurl_println_int r )
    ^ 0
}}
"""

        cases = [
            ['f__ptr', 'x__ptr', 'V__ptr', '__ptr', 'p__inout', 'c__vget'],
            ['__user_drops__', '__owned_strings__', '__last_call_guard__', '__global', '__mtmp0', '__idx_3'],
        ]
        for idx, names in enumerate(cases):
            with self.subTest(case=idx):
                self.assert_ir_matches_neutral(build, names, f'shapes_{idx}')

    def test_ffi_symbol_unmarked_in_ir(self):
        code = """& `c` @ foo__ptr i x → i
unsafe @ call_ffi → i { ^ ( foo__ptr 1 ) }
@ main → i {
    ? F { ( nurl_println_int ( call_ffi ) ) } {}
    ^ 0
}
"""
        rc, ir, err = self.compile_ir(code)
        self.assertEqual(rc, 0, err)
        self.assertIn('declare i64 @foo__ptr(i64)', ir)
        self.assertIn('call i64 @foo__ptr(i64', ir)
        self.assertNotIn('@foo__ptr.', ir)

    def test_diagnostic_unmarks_name(self):
        code = '@ main → i { ^ n__ptr }\n'
        rc, _ir, err = self.compile_ir(code)
        self.assertEqual(rc, 1)
        self.assertIn("'n__ptr'", err)
        self.assertNotIn("'n__ptr.'", err)

    def test_aliased_module_exporting_side_key_name(self):
        mod = """pub @ ptr i x → i { ^ + x 1 }
pub @ foo__ptr i x → i { ^ + x 2 }
pub : Box { i ptr }
"""
        main = """$ `mod.nu` a
@ main → i {
    : a::Box b @ a::Box { ( a::ptr 41 ) }
    ( nurl_println_int + . b ptr ( a::foo__ptr 1 ) )
    ^ 0
}
"""
        rc, ir, err = self.compile_ir(main, extra_files={'mod.nu': mod})
        self.assertEqual(rc, 0, err)
        self.assertIn('define', ir)

    def test_keep_export_unmarked_in_ir(self):
        code = """@ callback__ptr i x → i { ^ + x 1 }
@ main → i { ( nurl_println_int ( callback__ptr 41 ) ) ^ 0 }
"""
        rc, ir, err = self.compile_ir(code, flags=('--keep=callback__ptr',))
        self.assertEqual(rc, 0, err)
        self.assertIn('define i64 @callback__ptr(i64', ir)
        self.assertNotIn('@__nurl_fn.callback__ptr', ir)

    def test_source_dot_and_ellipsis_preserved_after_marked_ident(self):
        code = """& `c` @ my_vfn s fmt__ptr... → i
: Box { i val }
@ combine i a i b → i { ^ + a b }
@ main → i {
    : Box box @ Box { 7 }
    : i x__ptr 5
    ( nurl_println_int ( combine x__ptr. box val ) )
    ^ 0
}
"""
        rc, ir, err = self.compile_ir(code)
        self.assertEqual(rc, 0, err)
        self.assertIn('declare i64 @my_vfn(i8*, ...)', ir)

    def test_generic_fn_spelled_like_side_key(self):
        code = """@ f__ptr [A] A x → A { ^ x }
@ main → i { ( nurl_println_int ( f__ptr [i] 42 ) ) ^ 0 }
"""
        rc, ir, err = self.compile_ir(code)
        self.assertEqual(rc, 0, err)
        self.assertIn('@__nurl_fn.f__ptr__i64', ir)


if __name__ == '__main__':
    unittest.main(verbosity=2)
