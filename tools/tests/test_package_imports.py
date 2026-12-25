#!/usr/bin/env python3
"""Controls for tools/check_package_imports.sh on throwaway package trees.

The script cds to its own repository root, so each case copies it into a
temporary tree (no Git: the exported-tree inventory) beside a packages/
directory written for that case.
"""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / 'tools/check_package_imports.sh'


@unittest.skipUnless(shutil.which('bash'), 'Bash required')
class PackageImportsTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix='nurl-pkgimports-')
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        (self.root / 'tools').mkdir()
        shutil.copy(SCRIPT, self.root / 'tools/check_package_imports.sh')
        self.env = {k: v for k, v in os.environ.items() if not k.startswith('GIT_')}
        # Keep Git from finding an enclosing checkout of the temp directory.
        self.env['GIT_CEILING_DIRECTORIES'] = str(self.root.parent)

    def package(self, name, deps=(), files=None, version='0.1.0'):
        base = self.root / 'packages' / name
        base.mkdir(parents=True)
        if deps is not None:
            wanted = deps if isinstance(deps, dict) else dict.fromkeys(deps, '^0')
            lines = ['[package]', f'name = "{name}"', f'version = "{version}"', '', '[dependencies]']
            lines += [f'{d} = {{ path = "../{d}", version = "{want}" }}' for d, want in wanted.items()]
            (base / 'nurl.toml').write_text('\n'.join(lines) + '\n')
        for rel, text in (files or {}).items():
            path = base / rel
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(text)
        return base

    def run_check(self):
        return subprocess.run(['bash', str(self.root / 'tools/check_package_imports.sh')],
                              cwd=self.root, env=self.env, capture_output=True, text=True,
                              timeout=60)

    def assert_passes(self):
        result = self.run_check()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('every deps/ import declared', result.stdout)

    def assert_refuses(self, *needles):
        result = self.run_check()
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        for needle in needles:
            self.assertIn(needle, result.stderr)
        return result.stderr

    def test_declared_dependency_passes(self):
        self.package('app', deps=['gpu'], files={
            'src/main.nu': '$ `deps/gpu/src/gpu.nu`\n@ main → i { ^ 0 }\n'})
        self.assert_passes()

    def test_undeclared_dependency_in_src_is_refused(self):
        # objdet 0.4.4: imported deps/gpu, declared only onnx and image.
        self.package('objdet', deps=['onnx', 'image'], files={
            'src/detect.nu': '$ `deps/onnx/src/onnx.nu`\n$ `deps/gpu/src/gpu.nu`\n'})
        err = self.assert_refuses("packages/objdet/src/detect.nu:2:",
                                  "'gpu' is not in packages/objdet/nurl.toml")
        self.assertNotIn("'onnx'", err)

    def test_nested_src_and_indented_imports_count(self):
        self.package('app', deps=[], files={
            'src/sub/inner.nu': '\t$\t`deps/tensor/src/tensor.nu`\n'})
        self.assert_refuses("packages/app/src/sub/inner.nu:1:", "'tensor'")

    def test_package_root_source_counts(self):
        # The packer ships the root's *.nu as source too.
        self.package('app', deps=[], files={'lib.nu': '$ `deps/http/src/http.nu`\n'})
        self.assert_refuses("packages/app/lib.nu:1:", "'http'")

    def test_tests_and_examples_are_not_packaged_sources(self):
        self.package('app', deps=[], files={
            'tests/t.nu': '$ `deps/http/src/http.nu`\n',
            'examples/e.nu': '$ `deps/http/src/http.nu`\n'})
        self.assert_passes()

    def test_documented_import_in_a_comment_is_not_an_import(self):
        # packages/http's header documents its own import line.
        self.package('http', deps=[], files={
            'src/http.nu': '// Usage:\n//     $ `deps/http/src/http.nu`\n@ f → i { ^ 0 }\n'})
        self.assert_passes()

    def test_directory_without_manifest_is_skipped(self):
        self.package('scratch', deps=None, files={'src/x.nu': '$ `deps/gpu/src/gpu.nu`\n'})
        self.assert_passes()

    def test_self_import_through_packages_still_refused(self):
        self.package('torchpt', deps=[], files={
            'src/main.nu': '$ `packages/torchpt/src/pickle.nu`\n'})
        self.assert_refuses("may not import through a 'packages/…' path",
                            'packages/torchpt/src/main.nu:1:')

    def test_both_rules_report_together(self):
        self.package('app', deps=[], files={
            'src/main.nu': '$ `packages/app/src/x.nu`\n$ `deps/gpu/src/gpu.nu`\n'})
        self.assert_refuses("'packages/…' path", "'gpu' is not in packages/app/nurl.toml")

    def test_sibling_through_src_prefix_is_refused(self):
        # anomaly 0.x: src/dynamic.nu imported `src/store.nu`, which only
        # the package root's cwd resolves — not deps/anomaly/ in a consumer.
        self.package('anomaly', deps=[], files={
            'src/store.nu': '@ f → i { ^ 0 }\n',
            'src/dynamic.nu': '$ `stdlib/core/vec.nu`\n$ `src/store.nu`\n'})
        self.assert_refuses('packages/anomaly/src/dynamic.nu:2:', 'not `src/name.nu`')

    def test_sibling_relative_to_the_importer_passes(self):
        self.package('app', deps=[], files={
            'lib.nu': '$ `src/a.nu`\n',            # root: src/ IS beside it
            'src/a.nu': '$ `b.nu`\n$ `sub/c`\n',  # the `.nu` retry counts
            'src/b.nu': '', 'src/sub/c.nu': '$ `../b.nu`\n'})
        self.assert_passes()

    def test_unresolvable_import_in_tests_is_not_checked(self):
        self.package('app', deps=[], files={'tests/t.nu': '$ `src/a.nu`\n', 'src/a.nu': ''})
        self.assert_passes()

    def test_requirement_the_tree_no_longer_meets_is_refused(self):
        # nurllama 0.47.1 after image 0.8.0; the source need not import it.
        self.package('image', version='0.8.1')
        self.package('nurllama', deps={'image': '^0.7.9'})
        self.assert_refuses("packages/nurllama/nurl.toml: requires image '^0.7.9', which is 0.8.1")

    def test_caret_requirements(self):
        cases = [('^0', '0.8.1', True), ('^0.8', '0.8.1', True), ('^0.8.1', '0.8.1', True),
                 ('^0.8.2', '0.8.1', False), ('^0.9', '0.8.1', False), ('^0', '1.0.0', False),
                 ('^1', '1.4.0', True), ('^1.2.3', '1.4.0', True), ('^1.5', '1.4.0', False),
                 ('^1', '2.0.0', False), ('^0.0.3', '0.0.3', True), ('^0.0.3', '0.0.4', False),
                 ('^0.0', '0.0.4', True), ('^0.0', '0.1.0', False)]
        for want, have, met in cases:
            with self.subTest(want=want, have=have):
                shutil.rmtree(self.root / 'packages', ignore_errors=True)
                self.package('lib', version=have)
                self.package('app', deps={'lib': want})
                self.assert_passes() if met else self.assert_refuses(f"requires lib '{want}'")

    def test_requirement_that_cannot_be_compared_fails_loudly(self):
        self.package('lib')
        self.package('app', deps={'lib': '>=0.1'})
        self.assert_refuses("cannot compare lib's requirement '>=0.1'")

    def test_unreadable_manifest_fails_loudly(self):
        base = self.package('app', deps=None, files={'src/main.nu': '$ `deps/gpu/src/gpu.nu`\n'})
        (base / 'nurl.toml').write_text('[package\nname = \n')
        self.assert_refuses('cannot read packages/app/nurl.toml')


if __name__ == '__main__':
    unittest.main()
