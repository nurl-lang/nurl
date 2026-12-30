#!/usr/bin/env python3
"""A program the bundled zig builds: as fast as clang's, and for any CPU.

An installed NURL builds with the zig it brings, a checkout with clang, so what
is wrong with the former shows in no other test. Three things were (AGORA-1910):

  * nothing of the runtime was inlined, not even an atomic add: the runtime's
    functions named their CPU, the program's named none, and LLVM inlines only
    into a function whose CPU has all the callee's has;
  * a build without LTO (`-g`, `--coverage`, `--emit-asm`) was for the CPU of the
    machine it was made on, and died with SIGILL on one without AVX2;
  * the runtime's debug information was linked into every program.

And it is compiled once, as clang's is (AGORA-2084): nurl.sh's "One pass".
"""
import os
from pathlib import Path
import platform
import re
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
ZIG = next((z for z in (os.environ.get('NURL_TEST_ZIG'), '/opt/zig/zig', shutil.which('zig'))
            if z and os.access(z, os.X_OK)), None)

# An atomic add is three instructions, and a function of the C runtime.
COUNTER = '''$ `stdlib/std/atomic.nu`
@ main → i {
    : Atomic a ( atomic_new 40 )
    ( atomic_add a 2 )
    ^ ( atomic_load a )
}
'''
# A panic that nobody catches, two calls deep.
PANIC = '''$ `stdlib/core/vec.nu`
@ inner ( Vec i ) v i k → i { ^ ( vec_at [i] v k ) }
@ main → i { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v 3 ) ^ + 1 ( inner v 5 ) }
'''
# A shift by a variable count: `shlx` where the CPU has BMI2, `shl` anywhere.
SHIFT = '''@ shifted i a i n → i { ^ << a & n 63 }
@ main → i { ^ ( shifted 21 1 ) }
'''
BMI2 = re.compile(r'\b(shlx|shrx|sarx|rorx|mulx)[lq]?\b')


@unittest.skipUnless(platform.system() == 'Linux', 'nurl.bat has no LTO; build.bat checks its programs')
@unittest.skipUnless(ZIG, 'no zig to build with (NURL_TEST_ZIG, /opt/zig/zig or zig on PATH)')
class ZigProgramTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        temp = tempfile.TemporaryDirectory(prefix='nurl-zig-programs-')
        cls.addClassCleanup(temp.cleanup)
        cls.dir = Path(temp.name)

    def build(self, name, source, *flags, **env):
        """The program, made with zig (a cache of its own: nothing left there
        by another build answers for this one)."""
        (self.dir / f'{name}.nu').write_text(source, encoding='utf-8')
        done = subprocess.run([str(ROOT / 'nurl.sh'), *flags, f'{name}.nu', name], cwd=self.dir, text=True,
                              capture_output=True, timeout=300, encoding='utf-8',
                              env={**os.environ, 'NURL_ZIG': ZIG, 'NURL_STDLIB': str(ROOT),
                                   'NURL_CACHE_DIR': str(self.dir / 'cache'), **env})
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        self.said = done.stdout
        return self.dir / name

    def symbols(self, program):
        return subprocess.run(['nm', str(program)], check=True, text=True, capture_output=True).stdout

    def test_the_runtime_is_inlined(self):
        # (a part is 128 kB at least unless told: this program would be one)
        one, parts, thin = {'NURL_SPLIT': '0'}, {'NURL_SPLIT': '2', 'NURL_SPLIT_MIN': '1'}, {'NURL_LTO': 'thin'}
        for name, env in (('counter', one), ('counter_parts', parts),
                          ('counter_thin', one | thin), ('counter_thin_parts', parts | thin)):
            with self.subTest(name):
                program = self.build(name, COUNTER, **env)
                (self.assertIn if 'parts' in name else self.assertNotIn)('×2', self.said)
                (self.assertNotIn if 'thin' in name else self.assertIn)('one pass', self.said)
                self.assertEqual(subprocess.run([str(program)], timeout=60).returncode, 42)
                self.assertNotIn('nurl_atomic_', self.symbols(program))

    def test_the_check_sees_a_runtime_that_is_not_inlined(self):
        program = self.build('counter_full', COUNTER, NURL_SPLIT='0', NURL_LTO='full')
        self.assertIn('nurl_atomic_', self.symbols(program))

    @unittest.skipUnless(platform.system() == 'Linux' and platform.machine() == 'x86_64'
                         and ' bmi2 ' in Path('/proc/cpuinfo').read_text(),
                         "this machine's CPU has nothing over the baseline to look for")
    def test_no_instruction_of_this_machines_cpu(self):
        self.build('shift', SHIFT, '--emit-asm')
        self.assertIsNone(BMI2.search((self.dir / 'shift.s').read_text()))
        # (the control: zig left to itself uses them)
        subprocess.run([ZIG, 'cc', '-O2', '-Xclang', '-O2', '-Wno-override-module', '-S', 'shift.ll', '-o', 'own.s'],
                       cwd=self.dir, check=True, capture_output=True)
        self.assertIsNotNone(BMI2.search((self.dir / 'own.s').read_text()))

    def test_a_threads_own_variables_are_read_in_place(self):
        # (zig compiles for a shared library unasked: a call for the address of each)
        self.assertNotIn('__tls_get_addr', self.symbols(self.build('own', COUNTER)))

    def test_a_panic_says_where_it_came_from(self):
        done = subprocess.run([str(self.build('panic', PANIC))], capture_output=True, text=True, timeout=60)
        self.assertIn('the index is 5 but the length is 1', done.stderr)
        self.assertGreaterEqual(done.stderr.partition('stack backtrace:')[2].count('panic['), 2, done.stderr)

    def test_no_debug_information_unasked(self):
        self.assertNotIn(b'.debug_info', self.build('plain', SHIFT).read_bytes())


if __name__ == '__main__':
    unittest.main()
