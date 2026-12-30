#!/usr/bin/env python3
"""Fault injection against the real corpus runners in an isolated checkout."""
import os
import re
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import shutil
import signal
import shlex
import time
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]


class RunnerTests(unittest.TestCase):
    runners = (False, True)

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix='nurl-runner-test-')
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.tests = self.root / 'compiler/tests'
        self.tests.mkdir(parents=True)
        (self.tests / 'outputs').mkdir()
        (self.root / 'build').mkdir()
        (self.root / 'stdlib').mkdir()
        for src in (ROOT / 'compiler/tests').glob('*.sh'):
            shutil.copy2(src, self.tests / src.name)
        shutil.copy2(ROOT / 'compiler/tests/run_tests.ps1', self.tests / 'run_tests.ps1')
        self.bin = self.root / 'bin'
        self.bin.mkdir()
        self.script(self.root / 'build/nurlc', '''printf started > "$NURL_COMPILER_STARTED"
[[ -z ${NURL_COMPILER_LOG:-} ]] || printf '%s\n' "$*" >> "$NURL_COMPILER_LOG"
if [[ -n ${EXPECTED_FLAG:-} ]]; then
 found=0
 for arg in "$@"; do [[ "$arg" == "$EXPECTED_FLAG" ]] && found=1; done
 [[ "$found" == 1 ]] || exit 2
fi
case "$FAULT" in
  accept|valid) exit 0 ;;
  crash) kill -SEGV $$ ;;
  hang) exec sleep 30 ;;
  error) exit 2 ;;
  worker) kill -KILL "$PPID"; exit 1 ;;
esac
exit 1
''')
        self.script(self.bin / 'nm', 'echo __asan_init\n')
        self.script(self.bin / 'clang', """while [[ $# -gt 0 ]]; do
 if [[ "$1" == -o ]]; then shift; output="$1"; fi
 shift
done
[[ "$output" == /dev/null ]] && exit 0
printf '#!/usr/bin/env bash\nexit "${RUNTIME_CODE:-0}"\n' > "$output"
chmod +x "$output"
""")
        shutil.copy2(self.root / 'build/nurlc', self.root / 'build/nurlc.exe')
        (self.root / 'stdlib/runtime.o').touch()
        # XDG_CACHE_HOME: each test gets a cache of its own, so the tests are
        # hermetic. pwsh keeps a startup profile in
        # $XDG_CACHE_HOME/powershell/StartupProfileData-NonInteractive (default
        # ~/.cache), read when it starts and rewritten when it exits, and two
        # pwsh processes exiting at once can leave it torn
        # (PowerShell/PowerShell#26528). With ~/.cache shared, every pwsh start
        # after the two concurrent runners below aborted on CI's ubuntu-26.04
        # image with "The given assembly name was invalid" (SIGABRT), the
        # failure that issue describes, and each "must fail" control then
        # passed on the abort alone (Agora #298).
        os.environ.pop('NURL_TEST_OBJECTS', None)
        self.env = {**os.environ, 'PATH': f'{self.bin}:{os.environ["PATH"]}',
                    'CLANG': str(self.bin / 'clang'), 'NURL_SAN': '0',
                    'NURL_TEST_JOBS': '2', 'NURL_SAN_JOBS': '2',
                    # (Long enough for a loaded machine to start the stand-in
                    # compiler; the tests of a hang set their own, short.)
                    'NURL_COMPILE_TIMEOUT': '5', 'FAULT': 'reject',
                    'NURL_COMPILER_STARTED': str(self.root / 'compiler-started'),
                    'XDG_CACHE_HOME': str(self.root / 'cache')}
        self.fixture('should_fail_probe', '@ main → i { ^ 0 }\n')

    def script(self, path, body):
        path.write_text('#!/usr/bin/env bash\nulimit -c 0\n' + body)
        path.chmod(0o755)

    def fixture(self, name, src, gold='COMPILE FAIL\n'):
        (self.tests / f'{name}.nu').write_text(src)
        if gold is not None:
            (self.tests / 'outputs' / f'{name}.txt').write_text(gold)

    def run_runner(self, san, *args, execution_timeout=8):
        if san == 'powershell':
            script = 'run_tests.ps1'
            args = tuple('-Update' if arg == '--update' else arg for arg in args)
            command = [self.env['NURL_TEST_PWSH'], '-NoProfile', '-File', str(self.tests / script), *args]
        else:
            script = 'run_san_tests.sh' if san else 'run_tests.sh'
            command = ['bash', str(self.tests / script), *args]
        started = Path(self.env['NURL_COMPILER_STARTED'])
        started.unlink(missing_ok=True)
        proc = subprocess.Popen(command, env=self.env, text=True,
                                stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                                start_new_session=True)
        # PowerShell's first .NET/runspace startup can exceed the compiler's
        # outer watchdog on a cold runner. Budget startup separately, then
        # enforce the original bound from the fake compiler's entry marker.
        deadline = time.monotonic() + (30 if san == 'powershell' else execution_timeout)
        entered = False
        try:
            while True:
                if not entered and started.is_file():
                    entered = True
                    deadline = time.monotonic() + execution_timeout
                try:
                    stdout, stderr = proc.communicate(timeout=min(0.1, max(0.001, deadline-time.monotonic())))
                    return subprocess.CompletedProcess(command, proc.returncode, stdout, stderr)
                except subprocess.TimeoutExpired as error:
                    if time.monotonic() < deadline:
                        continue
                    phase = 'after compiler entry' if entered else 'before compiler entry'
                    self.fail(f'{script} exceeded outer watchdog {phase}; '
                              f'stdout={error.stdout!r}; stderr={error.stderr!r}')
        finally:
            # Fault injection can kill a worker before its child; cleanup the
            # isolated process group even if the runner already exited.
            try:
                os.killpg(proc.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
            proc.communicate()

    def artifacts(self, result):
        lines = [line.removeprefix('Artifacts: ') for line in result.stdout.splitlines()
                 if line.startswith('Artifacts: ')]
        self.assertEqual(len(lines), 1, result.stdout + result.stderr)
        path = Path(lines[0])
        self.assertTrue(path.is_dir(), path)
        return path

    def test_concurrent_same_test_has_isolated_artifacts(self):
        self.fixture('runtime_probe', '@ main → i { ^ 0 }\n',
                     'COMPILE OK\nLINK OK\nEXIT 0\nOUTPUT\n')
        self.script(self.root / 'build/nurlc', r'''touch "$BARRIER/$RUNNER_ID"
while [[ ! -f "$BARRIER/a" || ! -f "$BARRIER/b" ]]; do sleep 0.01; done
printf '%s\n' "$RUNNER_ID"
''')
        shutil.copy2(self.root / 'build/nurlc', self.root / 'build/nurlc.exe')
        self.script(self.bin / 'clang', r'''while [[ $# -gt 0 ]]; do
 case "$1" in
  *.ll) source="$1" ;;
  -o) shift; output="$1" ;;
 esac
 shift
done
[[ "$output" == /dev/null ]] && exit 0
# (the sanitizer runner links the object of a compile of its own)
[[ -z "${source:-}" || $(cat "$source") == "$RUNNER_ID" ]] || { echo 'IR overwritten by another invocation' >&2; exit 4; }
printf '#!/usr/bin/env bash\n# runner %s\nexit 0\n' "$RUNNER_ID" > "$output"
chmod +x "$output"
''')
        for san in self.runners:
            with self.subTest(san=san):
                barrier = self.root / ('barrier-' + str(san))
                barrier.mkdir()
                env = {**self.env, 'BARRIER': str(barrier), 'NURL_COMPILE_TIMEOUT': '5'}
                if san == 'powershell':
                    command = [self.env['NURL_TEST_PWSH'], '-NoProfile', '-File',
                               str(self.tests / 'run_tests.ps1'), 'runtime_probe']
                else:
                    runner = 'run_san_tests.sh' if san else 'run_tests.sh'
                    command = ['bash', str(self.tests / runner), 'runtime_probe']
                # The two runners run at once, so each has its own cache too
                # (see XDG_CACHE_HOME in setUp).
                with ThreadPoolExecutor(max_workers=2) as pool:
                    jobs = [pool.submit(subprocess.run, command,
                                        env={**env, 'RUNNER_ID': ident,
                                             'XDG_CACHE_HOME': str(self.root / f'cache-{ident}')},
                                        text=True,
                                        stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                                        timeout=30 if san == 'powershell' else 8)
                            for ident in ('a', 'b')]
                    results = [job.result() for job in jobs]
                directories = []
                for ident, result in zip(('a', 'b'), results):
                    self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                    directory = self.artifacts(result)
                    directories.append(directory)
                    self.assertEqual((directory / 'runtime_probe.ll').read_text(), ident + '\n')
                    binary = directory / ('runtime_probe.exe' if san == 'powershell' else 'runtime_probe')
                    self.assertIn('# runner ' + ident, binary.read_text())
                    if san != 'powershell':
                        self.assertEqual((directory / '.verdicts').read_text(), 'runtime_probe PASS\n')
                self.assertNotEqual(directories[0], directories[1])

    def test_valid_rejection(self):
        for san in self.runners:
            with self.subTest(san=san):
                r = self.run_runner(san)
                self.assertEqual(r.returncode, 0, r.stdout + r.stderr)

    def test_rejection_without_main(self):
        self.fixture('should_fail_probe', '% Unclosed {\n')
        for san in self.runners:
            with self.subTest(san=san):
                r = self.run_runner(san)
                self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
                if san != 'powershell':
                    artifact_dir = self.artifacts(r)
                    self.assertEqual((artifact_dir / '.verdicts').read_text(), 'should_fail_probe PASS\n')
                else:
                    self.assertIn('PASS 1', r.stdout)

    def test_compiler_faults(self):
        for fault in ('accept', 'crash', 'hang', 'error', 'worker'):
            for san in self.runners:
                with self.subTest(fault=fault, san=san):
                    self.env['FAULT'] = fault
                    self.env['NURL_COMPILE_TIMEOUT'] = '0.2' if fault == 'hang' else '5'
                    r = self.run_runner(san, 'should_fail_probe')
                    self.assertNotEqual(r.returncode, 0, r.stdout + r.stderr)

    def test_update_cannot_record_compiler_fault(self):
        for fault in ('accept', 'crash', 'hang', 'error', 'worker'):
            with self.subTest(fault=fault):
                self.env['FAULT'] = fault
                self.env['NURL_COMPILE_TIMEOUT'] = '0.2' if fault == 'hang' else '5'
                gold = self.tests / 'outputs/should_fail_probe.txt'
                before = gold.read_bytes()
                windows_gold = self.tests / 'outputs-windows/should_fail_probe.txt'
                windows_before = windows_gold.read_bytes() if windows_gold.exists() else None
                r = self.run_runner(self.runners[0], '--update', 'should_fail_probe')
                self.assertNotEqual(r.returncode, 0, r.stdout + r.stderr)
                self.assertEqual(gold.read_bytes(), before)
                self.assertEqual(windows_gold.read_bytes() if windows_gold.exists() else None, windows_before)

    def test_selection(self):
        for args in (('missing',), ('should_fail_probe', 'should_fail_probe')):
            for san in self.runners:
                with self.subTest(args=args, san=san):
                    r = self.run_runner(san, *args)
                    self.assertNotEqual(r.returncode, 0, r.stdout + r.stderr)

    def test_shards(self):
        """The shards of a runner are together its whole set, each test in one."""
        names = [f'should_fail_probe_{k}' for k in range(4)]
        for name in names:
            self.fixture(name, '@ main → i { ^ 0 }\n')
            if 'powershell' in self.runners:
                (self.tests / 'outputs-windows').mkdir(exist_ok=True)
        if 'powershell' in self.runners:
            for name in ['should_fail_probe', *names]:
                (self.tests / 'outputs-windows' / f'{name}.txt').write_text('COMPILE FAIL\n')
        for san in self.runners:
            var = 'NURL_SAN_SHARD' if san is True else 'NURL_TEST_SHARD'
            ran = []
            for shard in ('1/2', '2/2'):
                self.env[var] = shard
                log = self.root / 'compiled'
                log.unlink(missing_ok=True)
                self.env['NURL_COMPILER_LOG'] = str(log)
                with self.subTest(san=san, shard=shard):
                    r = self.run_runner(san)
                    self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
                    ran.append(set(re.findall(r'(should_fail_probe\w*)\.nu', log.read_text())))
            self.assertEqual([len(x) for x in ran], [3, 2], san)
            self.assertEqual(ran[0] | ran[1], {'should_fail_probe', *names}, san)
            del self.env['NURL_COMPILER_LOG']
            if san is False:
                log.unlink()
                self.env.update({'NURL_COMPILER_LOG': str(log), var: '2-3/3'})
                self.assertEqual(self.run_runner(san).returncode, 0)
                ran = set(re.findall(r'(should_fail_probe\w*)\.nu', log.read_text()))
                self.assertEqual(len(ran), 3, ran)
                del self.env['NURL_COMPILER_LOG']
            for shard in ('0/2', '3/2', '1', 'x/y', '2-1/2', '1-3/2'):
                self.env[var] = shard
                with self.subTest(san=san, shard=shard):
                    self.assertNotEqual(self.run_runner(san).returncode, 0)
            del self.env[var]

    def test_compiler_flags(self):
        cases = (
            ('borrow_strict_probe', '--strict-borrowck', 'reject', 'COMPILE FAIL\n'),
            ('lint_probe', '--lint', 'valid', 'COMPILE OK\n'),
            ('nobck_probe', '--debug-no-borrowck', 'valid', 'COMPILE OK\nLINK OK\nEXIT 0\nOUTPUT\n'),
        )
        for name, flag, fault, gold in cases:
            self.fixture(name, '@ main → i { ^ 0 }\n', gold)
            self.env.update(EXPECTED_FLAG=flag, FAULT=fault)
            for san in self.runners:
                with self.subTest(name=name, san=san):
                    r = self.run_runner(san, name)
                    self.assertEqual(r.returncode, 0, r.stdout + r.stderr)

    def test_fixture_intent(self):
        self.fixture('diag_module_helper', '// fixture: module\n% Partial {\n', None)
        self.fixture('should_fail_real_helper', '% Partial {\n')
        for san in self.runners:
            with self.subTest(san=san):
                r = self.run_runner(san)
                self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
                self.assertIn('SKIP', r.stdout)
        self.fixture('diag_module_helper', '// fixture: module\n', 'COMPILE FAIL\n')
        for san in self.runners:
            r = self.run_runner(san)
            self.assertNotEqual(r.returncode, 0, r.stdout + r.stderr)

    def test_runtime_exit(self):
        self.env['FAULT'] = 'valid'
        self.fixture('runtime_probe', '@ main → i { ^ 150 }\n',
                     'COMPILE OK\nLINK OK\nEXIT 150\nOUTPUT\n')
        for code in ('150', '0', '139'):
            self.env['RUNTIME_CODE'] = code
            for san in self.runners:
                with self.subTest(code=code, san=san):
                    r = self.run_runner(san, 'runtime_probe')
                    if code == '150':
                        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
                    else:
                        self.assertNotEqual(r.returncode, 0, r.stdout + r.stderr)

    def test_verdict_protocol(self):
        xargs = shutil.which('xargs')
        for corruption in ('empty', 'unknown', 'duplicate', 'extra', 'status'):
            self.script(self.bin / 'xargs', f'''"{xargs}" "$@" > "$TMP_VERDICTS"
case "$CORRUPTION" in
 empty) ;;
 unknown) echo 'should_fail_probe MAYBE' ;;
 duplicate) cat "$TMP_VERDICTS" "$TMP_VERDICTS" ;;
 extra) cat "$TMP_VERDICTS"; echo 'unselected PASS' ;;
 status) cat "$TMP_VERDICTS"; exit 1 ;;
esac
''')
            self.env.update(CORRUPTION=corruption, TMP_VERDICTS=str(self.root / 'captured'))
            for san in self.runners:
                with self.subTest(corruption=corruption, san=san):
                    r = self.run_runner(san)
                    self.assertNotEqual(r.returncode, 0, r.stdout + r.stderr)


class ObjectTests(unittest.TestCase):
    """test_object (compiler/tests/test_harness.sh): an object is taken from an
    earlier run only when everything that made it is the same."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix='nurl-objects-')
        self.addCleanup(self.tmp.cleanup)
        self.dir = Path(self.tmp.name)
        self.cc = self.dir / 'cc'
        self.clang('1')
        (self.dir / 'm.ll').write_text('module one\n')
        (self.dir / 'rt').write_text('bitcode one\n')

    def clang(self, version, rc=0, slow=1.1):
        # (its object says how many times it ran)
        self.cc.write_text(f"""#!/usr/bin/env bash
case "$1" in --version) echo "clang {version}"; exit ;; -dumpmachine) echo x; exit ;; esac
echo run >> {self.dir}/runs
sleep {slow}
[ {rc} = 0 ] || exit {rc}
while [ "$1" != -o ]; do [ "$1" = -c ] && ll="$2"; shift; done
{{ wc -l < {self.dir}/runs; cat "$ll"; }} > "$2"
""")
        self.cc.chmod(0o755)

    def object(self, *flags, objects='objects'):
        env = {**os.environ, 'NURL_TEST_OBJECTS': str(self.dir / objects) if objects else ''}
        out = self.dir / 'm.o'
        out.unlink(missing_ok=True)
        r = subprocess.run(['bash', '-c', '. "$1"; shift; init_test_objects "$1" "$2" || exit 9; cc="$1" ll="$3" o="$4"; shift 4; '
                            'test_object "$ll" "$o" "$cc" "$@"', '_', str(ROOT / 'compiler/tests/test_harness.sh'),
                            str(self.cc), str(self.dir / 'rt'), str(self.dir / 'm.ll'), str(out), *flags], env=env)
        return r.returncode, out.read_text() if out.exists() else None

    def runs(self):
        p = self.dir / 'runs'
        return len(p.read_text().split()) if p.exists() else 0

    def test_the_same_module_is_compiled_once(self):
        first = self.object('-O3')
        self.assertEqual(first, (0, '1\nmodule one\n'))
        self.assertEqual(self.object('-O3'), first)
        self.assertEqual(self.runs(), 1)
        kept = [p.name for p in (self.dir / 'objects').iterdir() if p.is_file()]
        self.assertEqual(kept, [p.name for p in (self.dir / 'objects/used').iterdir()])

    def test_anything_else_is_compiled_again(self):
        self.object('-O3')
        self.object('-O2')
        self.assertEqual(self.runs(), 2)
        (self.dir / 'm.ll').write_text('module two\n')
        self.assertEqual(self.object('-O3')[1], '3\nmodule two\n')
        (self.dir / 'rt').write_text('bitcode two\n')
        self.object('-O3')
        self.assertEqual(self.runs(), 4)
        self.clang('2')
        self.object('-O3')
        self.assertEqual(self.runs(), 5)

    def test_without_the_directory_everything_is_compiled(self):
        self.object('-O3', objects=None)
        self.object('-O3', objects=None)
        self.assertEqual(self.runs(), 2)

    def test_a_compile_that_fails_is_not_kept(self):
        self.clang('1', rc=3)
        self.assertEqual(self.object('-O3'), (3, None))
        self.assertEqual(self.object('-O3'), (3, None))
        self.assertEqual(self.runs(), 2)


@unittest.skipUnless(os.environ.get('NURL_TEST_PWSH'), 'set NURL_TEST_PWSH to exercise PowerShell on POSIX')
class PowerShellRunnerTests(RunnerTests):
    def test_startup_has_a_separate_budget(self):
        wrapper = self.root / 'slow-pwsh'
        self.script(wrapper, 'sleep 9\nexec ' +
                    shlex.quote(self.env['NURL_TEST_PWSH']) + ' "$@"\n')
        self.env['NURL_TEST_PWSH'] = str(wrapper)
        result = self.run_runner('powershell')
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_outer_watchdog_still_catches_an_unbounded_compiler(self):
        self.env.update(FAULT='hang', NURL_COMPILE_TIMEOUT='30')
        with self.assertRaisesRegex(AssertionError, 'outer watchdog after compiler entry'):
            self.run_runner('powershell', execution_timeout=1)

    runners = ('powershell',)

    def test_objects_of_an_earlier_run(self):
        self.fixture('runtime_probe', '@ main → i { ^ 0 }\n', 'COMPILE OK\nLINK OK\nEXIT 0\nOUTPUT\n')
        self.script(self.root / 'build/nurlc', 'touch "$NURL_COMPILER_STARTED"\nprintf "%s\\n" "$MODULE"\n')
        shutil.copy2(self.root / 'build/nurlc', self.root / 'build/nurlc.exe')
        self.script(self.bin / 'clang', '''case "$1" in --version|-dumpmachine) echo "clang $CLANG_IS"; exit ;; esac
for a in "$@"; do [[ "$a" == -c ]] && { echo compile >> "$COMPILES"; sleep 1.2; }; done
while [[ $# -gt 0 ]]; do [[ "$1" == -o ]] && output="$2"; shift; done
printf '#!/usr/bin/env bash\\nexit 0\\n' > "$output"; chmod +x "$output"
''')
        log = self.root / 'compiles'
        self.env.update(NURL_TEST_OBJECTS=str(self.root / 'objects'), COMPILES=str(log), MODULE='one', CLANG_IS='1')
        # the same again; another module; another compiler; and nothing kept
        for change, compiles in (({}, 1), ({}, 1), ({'MODULE': 'two'}, 2), ({'CLANG_IS': '2'}, 3), ({}, 3),
                                 ({'NURL_TEST_OBJECTS': ''}, 3)):
            self.env.update(change)
            r = self.run_runner('powershell', 'runtime_probe')
            self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
            self.assertEqual(len(log.read_text().split()), compiles, change)

    def test_verdict_protocol(self):
        # Inject worker result objects at the pipeline boundary in a COPY of
        # the runner; keep its real selection, validator and aggregator.
        path = self.tests / 'run_tests.ps1'
        source = path.read_text()
        start = source.index('$updateFlag =')
        end = source.index('# Every selected test must yield')
        good = "[pscustomobject]@{ Name = 'should_fail_probe'; Verdict = 'PASS' }"
        bad = "[pscustomobject]@{ Name = 'should_fail_probe'; Verdict = 'MAYBE' }"
        extra = "[pscustomobject]@{ Name = 'unselected'; Verdict = 'PASS' }"
        for result in ('', bad, good + ',' + good, good + ',' + extra):
            with self.subTest(result=result):
                path.write_text(source[:start] + '$results = @(' + result + ')\n' + source[end:])
                r = self.run_runner('powershell')
                self.assertNotEqual(r.returncode, 0, r.stdout + r.stderr)


if __name__ == '__main__':
    unittest.main()
