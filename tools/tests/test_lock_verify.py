#!/usr/bin/env python3
"""`nurlpkg verify`: a lockfile or a manifest that cannot be read is no match."""
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
LOCK = '[[package]]\nname = "%s"\nversion = "%s"\n'
MANIFEST = '[package]\nname = "%s"\nversion = "%s"\n'


class LockVerifyTest(unittest.TestCase):
    def verify(self, lock, manifests):
        with tempfile.TemporaryDirectory(prefix='nurl-lock-verify-') as tmp:
            root = Path(tmp)
            if lock is not None: (root / 'nurl.lock').write_text(lock)
            (root / 'deps').mkdir()
            for name, text in manifests.items():
                (root / 'deps' / name).mkdir()
                if text is not None: (root / 'deps' / name / 'nurl.toml').write_text(text)
            binary = Path(os.environ.get('NURLPKG', ROOT / 'build/nurlpkg')).resolve()
            p = subprocess.run([binary, 'verify'], cwd=root, capture_output=True, text=True, timeout=60)
            return p.returncode, p.stdout + p.stderr

    def expect(self, code, text, lock, manifests):
        got, out = self.verify(lock, manifests)
        self.assertEqual(got, code, out)
        self.assertIn(text, out)

    def test_match_drift_missing_unexpected(self):
        self.expect(0, 'nurl.lock matches deps/', LOCK % ('a', '1.0.0'), {'a': MANIFEST % ('a', '1.0.0')})
        self.expect(1, 'version drift: a lock=1.0.0 deps=1.0.1', LOCK % ('a', '1.0.0'), {'a': MANIFEST % ('a', '1.0.1')})
        self.expect(1, 'missing: b', LOCK % ('a', '1.0.0') + LOCK % ('b', '1.0.0'), {'a': MANIFEST % ('a', '1.0.0')})
        self.expect(1, 'unexpected: b', LOCK % ('a', '1.0.0'), {'a': MANIFEST % ('a', '1.0.0'), 'b': None})
        self.expect(1, 'no nurl.lock', None, {})
        self.expect(0, 'nurl.lock matches deps/', 'version = 1\n', {})

    def test_unreadable_manifest(self):
        for text, why in ((MANIFEST % ('a', '1.0.0') + 'description = "x\\u0000y"\n', 'ManifestBadShape'),
                          ('[package\n', 'ManifestParseFailed'), ('', 'ManifestReadFailed'), ('[package]\nname = "a"\n', 'ManifestMissingVersion')):
            self.expect(1, 'unreadable: deps/a/nurl.toml (%s)' % why, LOCK % ('a', '1.0.0'), {'a': text})
            self.expect(1, 'unreadable: deps/a/nurl.toml (%s)' % why, '[[package]]\nname = "a"\n', {'a': text})
        self.expect(1, 'unreadable: deps/a/nurl.toml (ManifestReadFailed)', LOCK % ('a', '1.0.0'), {'a': None})

    def test_unreadable_lock(self):
        # (`"1.0.0\0x"` read as a C string is the version that is there)
        # (and an empty file is a write that did not finish)
        for lock, why in (('', 'LockReadFailed'), (LOCK % ('a', '1.0.0') + '\0' + LOCK % ('b', '1.0.0'), 'LockBadShape'),
                          (LOCK % ('a', '1.0.0\\u0000x'), 'LockBadShape'), ('package = 1\n', 'LockBadShape'), ('[[package\n', 'LockParseFailed')):
            self.expect(1, 'cannot read nurl.lock: ' + why, lock, {'a': MANIFEST % ('a', '1.0.0')})

    def test_incomplete_entry(self):
        self.expect(1, 'nameless', LOCK % ('a', '1.0.0') + '[[package]]\nversion = "1.0.0"\n', {'a': MANIFEST % ('a', '1.0.0')})
        self.expect(1, 'version drift: a lock= deps=1.0.0', '[[package]]\nname = "a"\n', {'a': MANIFEST % ('a', '1.0.0')})


if __name__ == '__main__':
    unittest.main()
