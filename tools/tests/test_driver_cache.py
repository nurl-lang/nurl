#!/usr/bin/env python3
"""The object cache of nurl.sh: what it keeps is found again, and only by the program it was made of."""
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
PROGRAM = '''$ `stdlib/core/string.nu`
@ main → i {
    ( nurl_println `this is program %d` )
    ^ 0
}
'''


@unittest.skipUnless(sys.platform == 'linux', 'nurl.sh keeps objects on Linux')
class DriverCacheTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory(prefix='nurl-driver-cache-')
        self.addCleanup(temp.cleanup)
        self.directory = Path(temp.name)
        self.cache = self.directory / 'cache'

    def build(self, number, **more):
        source = self.directory / f'p{number}.nu'
        source.write_text(PROGRAM % number)
        env = {**os.environ, 'NURL_STDLIB': str(ROOT), 'NURL_CACHE_DIR': str(self.cache), 'NURL_CACHE': '1',
               'NURL_SAN': '0', 'NURL_NO_UPDATE_CHECK': '1', **more}
        done = subprocess.run(['bash', str(ROOT / 'nurl.sh'), str(source), str(source.with_suffix(''))],
                              env=env, capture_output=True, timeout=300)
        self.assertEqual(done.returncode, 0, (done.stdout + done.stderr).decode(errors='replace'))
        said = subprocess.run([str(source.with_suffix(''))], capture_output=True, timeout=60)
        self.assertEqual(said.stdout.decode(), f'this is program {number}\n')

    def objects(self):
        return {p.name for p in (self.cache / 'objs').glob('*')} if (self.cache / 'objs').is_dir() else set()

    def test_a_program_has_an_object_of_its_own(self):
        self.build(1)
        one = self.objects()
        self.assertEqual(len(one), 1)
        # …found again: a build that has it does not write it anew.
        kept = self.cache / 'objs' / next(iter(one))
        made = kept.stat()
        self.build(1)
        self.assertEqual(self.objects(), one)
        self.assertEqual(kept.stat().st_ino, made.st_ino)
        self.build(2)
        two = self.objects()
        self.assertEqual(len(two), 2)
        self.assertTrue(one < two)
        # A key of 32 bits is one that two programs share: 1023165 and 1090963 of
        # these had the same, and the second was linked from the first one's object.
        for name in two:
            self.assertRegex(name, re.compile(r'\A[0-9a-f]{64}\.o\Z'))

    def test_without_sha256sum_nothing_is_kept(self):
        # (nurl.sh asks `command -v`: here it does not find that one.)
        self.build(3, **{'BASH_FUNC_command%%': '() { [ "$2" = sha256sum ] && return 1; builtin command "$@"; }'})
        self.assertEqual(self.objects(), set())


if __name__ == '__main__':
    unittest.main()
