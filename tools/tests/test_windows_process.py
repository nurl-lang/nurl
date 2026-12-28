#!/usr/bin/env python3
"""Actual Windows argv, batch drivers and installed package runner contracts.

The encoder's memory/error controls also run on POSIX. Execution tests require
native Windows; Wine 9 re-expands %1/%* substitutions contrary to cmd.exe, so
it is not a substitute for the required windows-tests workflow.
"""
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import time
import unittest

ROOT = Path(__file__).resolve().parents[2]
PROGRAM = '$ `stdlib/core/io.nu`\n@ main → i { ( nurl_println `literal paths ok` ) ^ 0 }\n'


def checked(command, **kwargs):
    result = subprocess.run(command, capture_output=True, timeout=180, **kwargs)
    if result.returncode:
        raise AssertionError((result.stdout + result.stderr).decode(errors='replace'))
    return result


class EncoderControls(unittest.TestCase):
    def test_actual_encoder_memory_and_rejection_paths(self):
        with tempfile.TemporaryDirectory(prefix='nurl-process-encoder-') as directory:
            output = Path(directory) / ('probe.exe' if os.name == 'nt' else 'probe')
            flags = (['-lws2_32', '-lwinhttp', '-lbcrypt', '-ladvapi32'] if os.name == 'nt'
                     else ['-g', '-fsanitize=address,undefined', '-lpthread', '-ldl', '-lm'])
            checked([os.environ.get('CLANG', 'clang'), '-O1',
                     str(ROOT / 'tools/tests/windows_process_probe.c'), '-o', str(output), *flags])
            result = checked([str(output), 'controls'], env={**os.environ,
                             'ASAN_OPTIONS': 'detect_leaks=1:halt_on_error=1'})
            self.assertEqual(result.stdout.strip(), b'Windows process encoder controls: ok')


class BatchFiles(unittest.TestCase):
    def test_no_exit_code_is_lost_in_a_nested_block(self):
        # `exit /b 1` in a block inside another one answers 0 under `cmd /c`
        # where the outer block goes on after it: such an exit is a `goto`.
        files = subprocess.run(['git', 'ls-files', '*.bat', '*.cmd'], cwd=ROOT,
                               capture_output=True, text=True, check=True).stdout.split()
        self.assertIn('nurl.bat', files)
        lost = []
        for name in files:
            depth = 0
            for number, line in enumerate((ROOT / name).read_text(encoding='utf-8').splitlines(), 1):
                code = re.sub(r'"[^"]*"', '', line.strip()).replace('^(', '').replace('^)', '')
                if re.match(r'(rem\b|::|@?echo\b)', code, re.I):
                    continue
                if code.startswith(')'):
                    depth, code = depth - 1, code[1:]
                nested = depth > 1 or (depth == 1 and not code.lower().startswith('exit'))
                if nested and re.search(r'\bexit /b (?!0\b)', code, re.I):
                    lost.append(f'{name}:{number}: {line.strip()}')
                depth += code.count('(') - code.count(')')
            self.assertEqual(depth, 0, f'{name}: blocks not read right')
        self.assertEqual(lost, [])


@unittest.skipUnless(os.name == 'nt', 'requires native Windows cmd.exe and process APIs')
class WindowsProcess(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.temporary = tempfile.TemporaryDirectory(prefix='nurl-windows-process-')
        cls.addClassCleanup(cls.temporary.cleanup)
        cls.base = Path(cls.temporary.name)
        cls.probe = cls.base / 'probe.exe'
        checked([os.environ.get('CLANG', 'clang'), '-O1',
                 str(ROOT / 'tools/tests/windows_process_probe.c'), '-o', str(cls.probe),
                 '-lws2_32', '-lwinhttp', '-lbcrypt', '-ladvapi32'])
        cls.env = {**os.environ, 'NURL_PROCESS_PROBE': str(cls.probe),
                   'NURL_TEST_VALUE': 'EXPANSION_MUST_NOT_HAPPEN',
                   'NURL_STDLIB': str(ROOT), 'NURL_NO_UPDATE_CHECK': '1',
                   'NURL_ZIG': str(cls.base / 'no-zig.exe')}

    def setUp(self):
        self.directory = self.base / self._testMethodName
        self.directory.mkdir()

    def invoke(self, mode, command, args=(), **kwargs):
        return subprocess.run([str(self.probe), mode, str(command), *map(str, args)],
                              env=kwargs.pop('env', self.env), capture_output=True,
                              timeout=180, **kwargs)

    def expect_args(self, mode, command, args, prefix=()):
        result = self.invoke(mode, command, [*prefix, *args])
        self.assertEqual(result.returncode, 0, result.stderr.decode(errors='replace'))
        expected = ''.join(f'{len(arg.encode())}:{arg}\n' for arg in args).encode()
        self.assertEqual(result.stdout.replace(b'\r\n', b'\n'), expected)

    def test_nurl_bat_links_the_objects_the_program_names(self):
        # A name is relative to where nurl.bat was called, though the link runs
        # in a directory of its own; one with a space or a comma is quoted; a `!`
        # is a part of the name; `-…` is a flag.
        clang = os.environ.get('CLANG', 'clang')
        work = self.directory / 'own objects'
        work.mkdir()
        for name, body in (('add2', 'return a + 2;'), ('times3!', 'return a * 3;')):
            source = work / f'{name}.c'
            source.write_text(f'long long {name.strip("!")}(long long a) {{ {body} }}\n')
            checked([clang, '-O2', '-c', str(source), '-o', str(work / f'{name} obj.obj')])
        (work / 'main.nu').write_text(
            '& `c` @ add2 i a → i\n& `c` @ times3 i a → i\n'
            'unsafe @ both i a → i { ^ ( times3 ( add2 a ) ) }\n'
            '@ main → i { ( nurl_println_int ( both 40 ) ) ^ 0 }\n', encoding='utf-8')

        def build(objects, *flags):
            return subprocess.run(['cmd', '/d', '/c', str(ROOT / 'nurl.bat'), *flags, 'main.nu', 'main'],
                                  cwd=work, env={**self.env, 'NURL_EXTRA_OBJS': objects},
                                  capture_output=True, timeout=180)

        done = build(f'"add2 obj.obj" "{work / "times3! obj.obj"}" "-Lno,such" -lgdi32')
        self.assertEqual(done.returncode, 0, (done.stdout + done.stderr).decode(errors='replace'))
        self.assertEqual(checked([str(work / 'main.exe')]).stdout.strip(), b'126')
        # …and so is a directory of -L.
        (work / 'libs').mkdir()
        ar = checked([clang, '-print-prog-name=llvm-ar']).stdout.decode().strip()
        checked([ar, 'rcs', str(work / 'libs' / 'times3.lib'), str(work / 'times3! obj.obj')])
        (work / 'main.exe').unlink()
        done = build('"add2 obj.obj" -Llibs -ltimes3')
        self.assertEqual(done.returncode, 0, (done.stdout + done.stderr).decode(errors='replace'))
        self.assertEqual(checked([str(work / 'main.exe')]).stdout.strip(), b'126')
        # A flag may have its operand after a space.
        (work / 'main.exe').unlink()
        done = build('"add2 obj.obj" -L libs -l times3 -Xlinker /OPT:REF')
        self.assertEqual(done.returncode, 0, (done.stdout + done.stderr).decode(errors='replace'))
        self.assertEqual(checked([str(work / 'main.exe')]).stdout.strip(), b'126')
        (work / 'main.exe').unlink()
        done = build('"add2 obj.obj" -Xlinker libs/times3.lib')
        self.assertEqual(done.returncode, 0, (done.stdout + done.stderr).decode(errors='replace'))
        self.assertEqual(checked([str(work / 'main.exe')]).stdout.strip(), b'126')
        # A certificate cannot name them, so there is none. The IR alone needs none.
        emitted = build('"add2 obj.obj"', '--certify', '--emit-ir')
        self.assertEqual(emitted.returncode, 0, (emitted.stdout + emitted.stderr).decode(errors='replace'))
        certified = build('"add2 obj.obj"', '--certify')
        self.assertNotEqual(certified.returncode, 0)
        self.assertIn(b'--certify does not see the objects', certified.stdout + certified.stderr)
        absent = build('"no such.obj"')
        self.assertNotEqual(absent.returncode, 0)
        self.assertIn(b'NURL_EXTRA_OBJS names "no such.obj"', absent.stdout + absent.stderr)

    def test_build_bat_shares_no_file_with_another_checkout(self):
        # %RANDOM% is seeded from the clock in whole seconds: two builds
        # started together drew the same names in %TEMP%, and one failed.
        lines = (ROOT / 'build.bat').read_text(encoding='utf-8').splitlines()
        code = [line for line in lines if not line.lstrip().upper().startswith('REM')]
        self.assertEqual([line for line in code if '%RANDOM%' in line or '%TEMP%' in line], [])

    def tied_child_after_runner_killed(self, flags):
        """Kill a runner of `probe linger` (nurl_proc_run_ex with `flags`)
        and answer whether its child ended with it."""
        pidfile = self.directory / f'linger-{flags}.pid'
        runner = subprocess.Popen([str(self.probe), 'tied', str(self.probe), str(pidfile),
                                   str(flags)], env=self.env)
        try:
            for _ in range(1000):
                if pidfile.exists():
                    break
                self.assertIsNone(runner.poll(), 'the runner ended before its child started')
                time.sleep(0.01)
            self.assertTrue(pidfile.exists(), 'the child never started')
        finally:
            runner.kill()
            runner.wait(timeout=60)
        gone = subprocess.run([str(self.probe), 'gone', pidfile.read_text()], env=self.env,
                              timeout=60)
        return gone.returncode == 0

    def test_tied_child_ends_when_its_runner_is_killed(self):
        # process_run_tied (flag 2): the job dies with the runner, so does
        # the child (nurl-cert's lake build of formal/ under its lock)
        self.assertTrue(self.tied_child_after_runner_killed(2))
        # the control: an untied, untimed child outlives a killed runner
        self.assertFalse(self.tied_child_after_runner_killed(0))

    def second_build_after_first_runner_killed(self, inherit):
        """Two `probe hold` runners of one lock, each starting a stand-in
        lake; the first killed while its lake runs. Answer what the second
        runner found the instant it had the hold, before its lake started:
        whether the first lake still ran."""
        d = self.directory / f'hold-{inherit}'
        d.mkdir()
        lock = d / 'build.lock'
        first = subprocess.Popen([str(self.probe), 'hold', str(lock), str(self.probe), str(d),
                                  'a', 'none', '60000', str(inherit)], env=self.env)
        try:
            for _ in range(1000):
                if (d / 'a.pid').exists():
                    break
                time.sleep(0.01)
            self.assertTrue((d / 'a.pid').exists(), 'the first build never started')
            second = subprocess.Popen([str(self.probe), 'hold', str(lock), str(self.probe), str(d),
                                       'b', 'a', '0', str(inherit)], env=self.env)
            time.sleep(1)
            self.assertFalse((d / 'b.held').exists(), 'the second runner had the hold beside the first')
            self.assertFalse((d / 'b.start').exists(), 'the second build started beside the first')
        finally:
            first.kill()
            first.wait(timeout=60)
        second.wait(timeout=120)
        found = (d / 'b.start').read_text().strip()
        subprocess.run([str(self.probe), 'gone', (d / 'a.pid').read_text()], env=self.env,
                       timeout=60)
        return found

    def test_a_held_build_lock_outlives_a_killed_runner(self):
        # pfile_try_hold + pfile_keep_in_children + a tied run, as nurl-cert
        # builds formal/: the second build starts only once the first is gone
        self.assertEqual(self.second_build_after_first_runner_killed(1), 'other-running=0')
        # the control: a hold lake does not inherit, and an untied lake: the
        # second build starts while the first still runs
        self.assertEqual(self.second_build_after_first_runner_killed(0), 'other-running=1')

    def test_try_wait_sees_a_child_end_without_waiting(self):
        result = subprocess.run([str(self.probe), 'trywait', str(self.probe)], env=self.env,
                                capture_output=True, timeout=180)
        self.assertEqual(result.returncode, 0, result.stderr.decode(errors='replace'))
        self.assertEqual(result.stdout.strip(), b'try_wait: ok')

    def test_native_executable_never_expands_shell_characters(self):
        target = self.directory / 'native %NURL_TEST_VALUE% & !keep!.exe'
        shutil.copy2(self.probe, target)
        args = ['', 'two words', 'a=b', '%NURL_TEST_VALUE%', '!NURL_TEST_VALUE!',
                '& echo injected', 'x^y', 'quoted"value', 'trailing\\', 'tab\tvalue']
        for mode in ('run', 'spawn'):
            with self.subTest(mode=mode):
                self.expect_args(mode, target, args, prefix=['echo'])

    def test_batch_files_preserve_supported_argv_in_both_process_apis(self):
        args = ['', 'two words', 'a=b', '%NURL_TEST_VALUE%', '%PATH%',
                '!NURL_TEST_VALUE!', '& echo injected', 'x^y', 'trailing\\']
        for extension in ('bat', 'CmD'):
            driver = self.directory / f'driver %NURL_TEST_VALUE% & !keep!.{extension}'
            driver.write_bytes(b'@echo off\r\nsetlocal DisableDelayedExpansion\r\n'
                               b'"%NURL_PROCESS_PROBE%" echo %*\r\n')
            for mode in ('run', 'spawn'):
                with self.subTest(extension=extension, mode=mode):
                    self.expect_args(mode, driver, args)

    def test_batch_rejects_quotes_and_line_breaks_before_execution(self):
        driver = self.directory / 'must-not-run.cmd'
        driver.write_bytes(b'@echo off\r\necho executed>"%~dp0executed"\r\n')
        for arg in ('quote"&echo injected', 'line\nbreak', 'line\rbreak'):
            with self.subTest(arg=repr(arg)):
                result = self.invoke('run', driver, [arg])
                self.assertNotEqual(result.returncode, 0)
                self.assertFalse((self.directory / 'executed').exists())

    def test_extensionless_path_lookup_prefers_native_executables_then_batch(self):
        env = {**self.env, 'PATH': str(self.directory) + os.pathsep + self.env['PATH']}
        for extension in ('bat', 'cmd'):
            driver = self.directory / f'lookup.{extension}'
            driver.write_bytes(b'@echo off\r\nsetlocal DisableDelayedExpansion\r\n'
                               b'"%NURL_PROCESS_PROBE%" echo batch-selected %*\r\n')
            for mode in ('run', 'spawn'):
                result = self.invoke(mode, 'lookup', ['literal'], env=env)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(result.stdout.replace(b'\r\n', b'\n'),
                                 b'14:batch-selected\n7:literal\n')
            native = self.directory / 'lookup.exe'
            shutil.copy2(self.probe, native)
            for mode in ('run', 'spawn'):
                result = self.invoke(mode, 'lookup', ['echo', 'native-selected'], env=env)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(result.stdout.replace(b'\r\n', b'\n'), b'15:native-selected\n')
            native.unlink()
            driver.unlink()

    def test_explicit_shell_preserves_operators_quotes_and_failure_status(self):
        env = {**self.env, 'COMSPEC': str(self.directory / 'not-the-system-shell.exe')}
        quoted = self.directory / 'quoted shell target & !keep!.exe'
        shutil.copy2(self.probe, quoted)
        # A pipe is the one operator that cannot be tested beside a broken
        # COMSPEC: cmd spawns each half of a pipe through %COMSPEC% itself,
        # so pointing that at a file which does not exist breaks the pipe no
        # matter who built the command line. Python's own `cmd /c` fails on
        # the identical command with the identical error, which is what says
        # this is cmd and not our encoding. The pipe therefore runs with the
        # shell COMSPEC names; every other case keeps the broken one, which
        # is what proves we do not consult it.
        piped = f'echo pipe-value|"{self.probe}" copy'
        result = subprocess.run([str(self.probe), 'shell', piped], env=self.env,
                                capture_output=True, timeout=30)
        self.assertEqual(result.returncode, 0, repr(piped) + '\n'
                         + result.stderr.decode(errors='replace'))
        self.assertEqual(result.stdout.replace(b'\r\n', b'\n'), b'pipe-value\n')
        commands = [
            (f'"{quoted}" echo "two words" & echo second', 0, b'9:two words\nsecond\n'),
            ('exit /b 23', 23, b''),
            ('', 0, b''),
        ]
        for command, code, stdout in commands:
            result = subprocess.run([str(self.probe), 'shell', command], env=env,
                                    capture_output=True, timeout=30)
            # Name the command. Four run through here and the stderr alone
            # does not say which one answered.
            # Beside our own encoding, the same command through the OS's
            # plain `cmd /c` (no /S, no wrapping quotes of ours). If that one
            # works and ours does not, the difference is in what we build; if
            # both fail, cmd cannot do it and the case is asking for the
            # impossible.
            native = subprocess.run(command, shell=True, env=env,
                                    capture_output=True, timeout=30)
            self.assertEqual(result.returncode, code,
                             repr(command) + '\n' + result.stderr.decode(errors='replace')
                             + '\n' + subprocess.run(
                                 [str(self.probe), 'encodeshell', command], env=env,
                                 capture_output=True, timeout=30
                             ).stdout.decode(errors='replace')
                             + f'\nshell=True rc={native.returncode} '
                             + f'out={native.stdout!r} err={native.stderr!r}')
            self.assertEqual(result.stdout.replace(b'\r\n', b'\n'), stdout)
        result = subprocess.run([str(self.probe), 'shell', 'nurl_command_that_does_not_exist_7654321'],
                                env=env, capture_output=True, timeout=30)
        self.assertNotEqual(result.returncode, 0)
        self.assertTrue(result.stderr)

    def test_public_process_run_shell_uses_windows_shell_and_output_errors(self):
        prefix = self.toolchain()
        source = self.directory / 'shell.nu'
        source.write_text('''$ `stdlib/std/process.nu`
@ main → i {
    ?? ( process_run_shell `echo first&echo second` ) {
        T out → {
            ( nurl_print ( output_stdout out ) )
            : i status ( output_exit_code out )
            ( output_free out )
            ? != status 0 { ^ 1 } {}
        }
        F _ → { ^ 2 }
    }
    ?? ( process_run_shell `exit /b 23` ) {
        T out → {
            : i status ( output_exit_code out )
            ( output_free out )
            ? != status 23 { ^ 3 } {}
        }
        F _ → { ^ 4 }
    }
    ^ 0
}
''', encoding='utf-8')
        output = self.directory / 'shell result'
        result = self.invoke('run', prefix / 'nurl.bat', [source, output])
        self.assertEqual(result.returncode, 0,
                         (result.stdout + result.stderr).decode(errors='replace'))
        result = checked([str(output.with_name(output.name + '.exe'))])
        # The program prints bytes it captured from cmd, and those already
        # carry CRLF; writing them out again through a text-mode stdout makes
        # every \r\n a \r\r\n, so replacing \r\n leaves one \r behind. What
        # this test is about is that both lines came back, in order, and that
        # the exit status did — not how many carriage returns a double
        # translation left in them. (The probe sets _O_BINARY for exactly this
        # reason, but the program under test is an ordinary NURL program.)
        self.assertEqual(result.stdout.replace(b'\r', b''), b'first\nsecond\n')

    def toolchain(self):
        prefix = self.directory / 'tool chain %NURL_TEST_VALUE% & !keep!'
        (prefix / 'build').mkdir(parents=True)
        (prefix / 'stdlib').mkdir()
        shutil.copy2(ROOT / 'nurl.bat', prefix / 'nurl.bat')
        shutil.copy2(ROOT / 'build/nurlc.exe', prefix / 'build/nurlc.exe')
        shutil.copy2(ROOT / 'stdlib/runtime.o', prefix / 'stdlib/runtime.o')
        # A driver compiles against its own toolchain's stdlib/ (AGORA-1050),
        # so this one carries a copy of the library's sources.
        only_sources = lambda d, names: [n for n in names
                                         if not n.endswith('.nu') and not (Path(d) / n).is_dir()]
        for entry in (ROOT / 'stdlib').iterdir():
            if entry.is_dir():
                shutil.copytree(entry, prefix / 'stdlib' / entry.name, ignore=only_sources)
            elif entry.suffix == '.nu':
                shutil.copy2(entry, prefix / 'stdlib' / entry.name)
        return prefix

    def produced(self, directory):
        """Every artifact under `directory`, one per line.

        A driver that reports success and leaves nothing at the requested
        path has put it somewhere else, and the name it chose instead is
        the whole diagnosis — %VAR% expanded, !VAR! eaten, the path
        truncated at an unquoted &. Opening the child's exe by its expected
        name answers that with FileNotFoundError, which names only what is
        absent. Name what is present.
        """
        try:
            found = sorted(entry.name for entry in directory.iterdir())
        except OSError as error:
            return f'(cannot list {directory}: {error})'
        return '\n'.join(['produced:', *(f'  {name}' for name in found)] or ['produced: nothing'])

    def encoded(self, driver, args, env=None):
        """The command line cmd.exe is handed for this launch.

        A driver that misreads its own path reports only what it concluded;
        this is what it was told. The two together separate an encoder that
        built the wrong line from a cmd that read a correct one wrongly.
        """
        result = self.invoke('encode', driver, args, env=env or self.env, cwd=self.directory)
        return (result.stdout + result.stderr).decode(errors='replace')

    def spellings(self, directory, env=None):
        """Ask cmd itself which spelling of a batch path it keeps.

        The encoded line is correct — a real cmd under wine carries the whole
        of a `%VAR% & !keep!` directory through it — and this runner still
        hands the batch a %0 with the install's own directory missing. Only
        the cmd that does that can say what it does accept, so it writes a
        batch that reports its own %~dp0 and launches it four ways.
        """
        result = self.invoke('cmdspellings', directory, env=env or self.env, cwd=self.directory)
        return (result.stdout + result.stderr).decode(errors='replace')

    def compile_program(self, driver, source, output, flags=(), env=None):
        result = self.invoke('run', driver, [*flags, source, output], env=env or self.env,
                             cwd=self.directory)
        self.assertEqual(result.returncode, 0,
                         (result.stdout + result.stderr).decode(errors='replace')
                         + '\n' + self.encoded(driver, [*flags, source, output], env)
                         + '\n' + self.spellings(driver.parent, env))
        executable = output.with_name(output.name + '.exe')
        self.assertTrue(executable.exists(),
                        f'driver reported success but {executable.name} is not there\n'
                        + (result.stdout + result.stderr).decode(errors='replace')
                        + '\n' + self.produced(self.directory))
        result = checked([str(executable)])
        self.assertEqual(result.stdout.strip(), b'literal paths ok')
        self.assertFalse(list(self.directory.glob('*.link.*')))
        return executable

    def test_driver_flags_literal_paths_and_debug_metadata(self):
        prefix = self.toolchain()
        source = self.directory / 'source %NURL_TEST_VALUE% & !keep!.nu'
        source.write_text(PROGRAM, encoding='utf-8')
        output = self.directory / 'output %NURL_TEST_VALUE% & !keep!'
        for optimization in ('-O0', '-O2'):
            with self.subTest(optimization=optimization):
                self.compile_program(prefix / 'nurl.bat', source, output, [optimization, '-g'])
                ir = output.with_name(output.name + '.ll').read_text(encoding='utf-8')
                self.assertIn('!DICompileUnit(', ir)
                self.assertIn('source %NURL_TEST_VALUE% & !keep!.nu', ir)
                pdb = output.with_name(output.name + '.pdb')
                self.assertTrue(pdb.is_file(), 'MSVC debug symbols were deleted with link staging')
                binary = output.with_name(output.name + '.exe').read_bytes()
                record = binary.index(b'RSDS') + 24
                recorded_path = binary[record:binary.index(b'\0', record)]
                self.assertEqual(recorded_path, pdb.name.encode(), 'binary retained a temporary PDB path')
        only_ir = self.directory / 'IR %NURL_TEST_VALUE% & !keep!'
        result = self.invoke('run', prefix / 'nurl.bat', ['--emit-ir', source, only_ir])
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue(only_ir.with_name(only_ir.name + '.ll').is_file())
        self.assertFalse(only_ir.with_name(only_ir.name + '.exe').exists())

    def test_failed_link_preserves_previous_executable(self):
        prefix = self.toolchain()
        source = self.directory / 'source.nu'
        source.write_text(PROGRAM, encoding='utf-8')
        output = self.directory / 'output & !keep!'
        executable = self.compile_program(prefix / 'nurl.bat', source, output, ['-g'])
        prior = executable.read_bytes()
        pdb = output.with_name(output.name + '.pdb')
        prior_pdb = pdb.read_bytes()
        source.write_text('& `c` @ nurl_missing_link_symbol → i\n'
                          '@ main → i { ^ ( nurl_missing_link_symbol ) }\n', encoding='utf-8')
        result = self.invoke('run', prefix / 'nurl.bat', ['-g', source, output])
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(executable.read_bytes(), prior)
        self.assertEqual(pdb.read_bytes(), prior_pdb)
        self.assertFalse(list(self.directory.glob('*.link.*')))

    def test_publication_rejects_existing_directories_without_touching_contents(self):
        prefix = self.toolchain()
        source = self.directory / 'source.nu'
        source.write_text(PROGRAM, encoding='utf-8')
        for extension in ('pdb', 'exe'):
            with self.subTest(extension=extension):
                output = self.directory / f'output {extension} & !keep!'
                executable = self.compile_program(prefix / 'nurl.bat', source, output, ['-g'])
                pdb = output.with_name(output.name + '.pdb')
                regular = executable if extension == 'pdb' else pdb
                prior = regular.read_bytes()
                collision = output.with_name(output.name + '.' + extension)
                collision.unlink()
                collision.mkdir()
                sentinel = collision / 'caller data.txt'
                sentinel.write_bytes(b'must survive a failed publication\n')
                result = self.invoke('run', prefix / 'nurl.bat', ['-g', source, output])
                self.assertNotEqual(result.returncode, 0)
                self.assertIn(b'must be regular files', result.stdout + result.stderr)
                self.assertTrue(collision.is_dir())
                self.assertEqual(sentinel.read_bytes(), b'must survive a failed publication\n')
                self.assertEqual(list(collision.iterdir()), [sentinel])
                self.assertEqual(regular.read_bytes(), prior)
                self.assertFalse(list(self.directory.glob('*.link.*')))

    def test_publication_rejects_linker_directory_outputs(self):
        prefix = self.toolchain()
        source = self.directory / 'source.nu'
        source.write_text(PROGRAM, encoding='utf-8')
        output = self.directory / 'output & !keep!'
        executable = self.compile_program(prefix / 'nurl.bat', source, output, ['-g'])
        pdb = output.with_name(output.name + '.pdb')
        prior_exe, prior_pdb = executable.read_bytes(), pdb.read_bytes()
        backend = self.directory / 'controlled backend.exe'
        shutil.copy2(self.probe, backend)
        shutil.copy2(prefix / 'stdlib/runtime.o', prefix / 'stdlib/runtime.mingw.o')
        for mode in ('output-directory', 'pdb-directory'):
            with self.subTest(mode=mode):
                env = {**self.env, 'NURL_ZIG': str(backend), 'NURL_PROCESS_LINK_CONTROL': mode}
                result = self.invoke('run', prefix / 'nurl.bat', ['-g', source, output], env=env)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn(b'must be regular files', result.stdout + result.stderr)
                self.assertEqual(executable.read_bytes(), prior_exe)
                self.assertEqual(pdb.read_bytes(), prior_pdb)
                self.assertFalse(list(self.directory.glob('*.link.*')))

    def test_upgrade_aliases_forward_arguments_without_a_second_shell_parse(self):
        prefix = self.toolchain()
        shutil.copy2(self.probe, prefix / 'build/nurlpkg.exe')
        args = ['--check', '--version', 'v0.65.0', '--force']
        expected = ''.join(f'{len(arg)}:{arg}\n' for arg in ['self-update', *args]).encode()
        for alias in ('upgrade', 'update', 'self-update', 'self-upgrade'):
            with self.subTest(alias=alias):
                result = self.invoke('run', prefix / 'nurl.bat', [alias, *args])
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(result.stdout.replace(b'\r\n', b'\n'), expected)

    def test_package_test_and_bench_use_literal_batch_driver_arguments(self):
        prefix = self.toolchain()
        project = self.directory / 'project %NURL_TEST_VALUE% & !keep!'
        # The scratch directory is TEMP for this run, and TEMP is read by the
        # C toolchain underneath, not by anything here. Measured on the
        # runner, one character at a time: with % in its name the build fails,
        # with & it fails, with ! it passes — and it fails the same way with
        # nurlpkg taken out of it entirely, driving nurl.bat straight to a
        # plain output path, where clang reports it cannot make a temporary
        # file. What this test owns is that the PROJECT path, the case names
        # and the driver arguments stay literal; where clang puts its own
        # temporaries is clang's to decide.
        scratch = self.directory / 'scratch !keep!'
        project.mkdir()
        scratch.mkdir()
        for folder in ('tests', 'benches'):
            (project / folder).mkdir()
            (project / folder / 'case %NURL_TEST_VALUE% & !keep!.nu').write_text(PROGRAM, encoding='utf-8')
        env = {**self.env, 'NURL_CC': str(prefix / 'nurl.bat'), 'TEMP': str(scratch),
               'TMP': str(scratch)}
        for command in ('test', 'bench'):
            with self.subTest(command=command):
                result = subprocess.run([str(ROOT / 'build/nurlpkg.exe'), command], cwd=project,
                                        env=env, capture_output=True, timeout=180)
                self.assertEqual(result.returncode, 0,
                                 (result.stdout + result.stderr).decode(errors='replace')
                                 + '\nscratch ' + self.produced(scratch))
                self.assertFalse(list(scratch.glob('nurlpkg-run-*')))

    def test_a_second_install_verifies_the_path_dependency_links_it_made(self):
        # AGORA-1133: nurlpkg links deps/<name> to a path dependency, and the
        # next install reads that link back (readlink: a symlink, or a
        # junction where symlinks need Developer Mode) to verify it. The link
        # holds the target as nurlpkg wrote it — on Windows a drive path,
        # which must count as absolute when the two are compared.
        library = self.directory / 'lib'
        app = self.directory / 'app'
        for folder, manifest in (
                (library, '[package]\nname = "lib"\nversion = "0.1.0"\n'),
                (app, '[package]\nname = "app"\nversion = "0.1.0"\n\n[dependencies]\n'
                      'lib = { path = "../lib", version = "^0.1" }\n')):
            folder.mkdir()
            (folder / 'nurl.toml').write_text(manifest, encoding='utf-8')
        for attempt in ('first', 'second'):
            with self.subTest(install=attempt):
                result = subprocess.run([str(ROOT / 'build/nurlpkg.exe'), 'install'], cwd=app,
                                        env=self.env, capture_output=True, timeout=180)
                text = (result.stdout + result.stderr).decode(errors='replace')
                self.assertEqual(result.returncode, 0, text)
        self.assertIn('lib (already installed, verified)', text)
        self.assertTrue((app / 'deps/lib/nurl.toml').exists())

    def test_argv_environment_and_file_names_are_utf8_on_both_abis(self):
        # AGORA-1135: every NURL image carries a manifest whose activeCodePage
        # is UTF-8, so what the OS hands the narrow APIs — argv, getenv, the
        # file layer — is UTF-8, as NURL strings are, not the ANSI code page
        # (cp1252 here: ä came in as the byte E4). Python passes all of it
        # through the wide APIs, so this is the OS boundary itself.
        source = self.directory / 'utf8 probe.nu'
        source.write_text(
            '$ `stdlib/core/io.nu`\n$ `stdlib/ext/env.nu`\n$ `stdlib/std/fs.nu`\n'
            '@ main → i {\n'
            '    ( nurl_println ( string_data ( env_arg 1 ) ) )\n'
            '    ?? ( env_get `NURL_UTF8_PROBE` ) { T v → { ( nurl_println ( string_data v ) ) } F → { ( nurl_println `no value` ) } }\n'
            '    ?? ( read_file ( string_data ( env_arg 2 ) ) ) { T c → { ( nurl_println ( string_data c ) ) } F → { ( nurl_println `no file` ) } }\n'
            '    ?? ( dir_list ( string_data ( env_arg 3 ) ) ) {\n'
            '        T names → {\n'
            '            : ~ i k 0\n'
            '            ~ < k ( vec_len [String] names ) {\n'
            '                ?? ( vec_get [String] names k ) { T n → { ( nurl_println ( string_data n ) ) } F → {} }\n'
            '                = k + k 1\n'
            '            }\n'
            '        }\n'
            '        F → { ( nurl_println `no directory` ) }\n'
            '    }\n'
            '    : !v IoErr _w ( write_file ( string_data ( env_arg 4 ) ) `made` )\n'
            '    ^ 0\n'
            '}\n', encoding='utf-8')
        folder = self.directory / 'ünï 日本'
        folder.mkdir()
        (folder / 'äiti.txt').write_text('sisältö', encoding='utf-8')
        zig = ROOT / 'vendor/zig/zig.exe'
        abis = [('clang', str(self.base / 'no-zig.exe'))]
        if zig.exists():
            abis.append(('zig', str(zig)))
        elif os.environ.get('CI'):
            # windows-tests fetches a zig before this file runs: its absence
            # there is a broken job, not a machine without one
            self.fail('vendor/zig/zig.exe is missing: the MinGW ABI went untested')
        else:
            with self.subTest(abi='zig'):
                self.skipTest('no vendor/zig/zig.exe: the MinGW ABI is not run here')
        for abi, zig_path in abis:
            with self.subTest(abi=abi):
                env = {**self.env, 'NURL_ZIG': zig_path}
                output = self.directory / f'probe-{abi}'
                result = self.invoke('run', ROOT / 'nurl.bat', [source, output], env=env,
                                     cwd=self.directory)
                self.assertEqual(result.returncode, 0,
                                 (result.stdout + result.stderr).decode(errors='replace'))
                made = folder / f'tehty-{abi}-ñ.txt'
                run = subprocess.run([str(output.with_name(output.name + '.exe')), 'äiti ☃',
                                      str(folder / 'äiti.txt'), str(folder), str(made)],
                                     env={**env, 'NURL_UTF8_PROBE': 'Grüße, 世界'},
                                     capture_output=True, timeout=60)
                self.assertEqual(run.returncode, 0, run.stderr.decode(errors='replace'))
                lines = run.stdout.replace(b'\r\n', b'\n').decode('utf-8').split('\n')
                self.assertEqual(lines[0], 'äiti ☃')
                self.assertEqual(lines[1], 'Grüße, 世界')
                self.assertEqual(lines[2], 'sisältö')
                self.assertIn('äiti.txt', lines[3:])
                self.assertTrue(made.exists(), sorted(p.name for p in folder.iterdir()))

    def test_installed_shims_preserve_literal_paths(self):
        prefix = self.directory / 'installed %NURL_TEST_VALUE% & !keep!'
        env = {**self.env, 'NURL_HOME': str(prefix),
               'NURL_BUNDLE_ZIG': str(self.directory / 'no-zig')}
        env.pop('NURL_STDLIB', None)
        result = self.invoke('run', ROOT / 'tools/install-toolchain.bat', env=env)
        self.assertEqual(result.returncode, 0,
                         (result.stdout + result.stderr).decode(errors='replace'))
        source = self.directory / 'source %NURL_TEST_VALUE% & !keep!.nu'
        source.write_text(PROGRAM, encoding='utf-8')
        output = self.directory / 'installed output %NURL_TEST_VALUE% & !keep!'
        self.compile_program(prefix / 'bin/nurl.bat', source, output, env=env)
        for tool in ('nurlc', 'nurlpkg'):
            result = self.invoke('run', prefix / f'bin/{tool}.bat', ['--version'], env=env)
            self.assertEqual(result.returncode, 0, result.stderr)
            expected = checked([str(ROOT / f'build/{tool}.exe'), '--version'], env=env)
            self.assertEqual(result.stdout, expected.stdout)
        # The installed package runner defaults to bare `nurl` on PATH.
        project = self.directory / 'installed consumer'
        (project / 'tests').mkdir(parents=True)
        (project / 'tests/case %NURL_TEST_VALUE% & !keep!.nu').write_text(PROGRAM, encoding='utf-8')
        env = {**env, 'PATH': str(prefix / 'bin') + os.pathsep + env['PATH']}
        env.pop('NURL_CC', None)
        env.pop('NURL', None)
        result = self.invoke('run', prefix / 'bin/nurlpkg.bat', ['test'], cwd=project, env=env)
        self.assertEqual(result.returncode, 0,
                         (result.stdout + result.stderr).decode(errors='replace')
                         + '\n' + self.produced(project))


if __name__ == '__main__':
    unittest.main(verbosity=2)
