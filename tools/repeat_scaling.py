#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""What compiles in more than linear time: each function of the given programs, its body
written K, 2K and 4K times into itself, each copy in an `if` of its own.

    tools/repeat_scaling.py [--nurlc PATH] [-k K] [-j JOBS] [--above R] [FILE.nu …]

Without files: compiler/tests and examples (about 5,000 functions, a quarter of an hour on
four cores with K = 24). A shape in compiler/tests/compile_scaling.sh says what somebody
thought of; this finds what nobody did (AGORA-2247: 324 of 3,758 functions, where the
written shapes were all linear).

Counted: the bytes asked of malloc, the strings compared, the bytes read to measure a
string, by a library loaded before the C library's. They depend on no clock. The step from
2K to 4K copies is twice the one from K to 2K where the cost is linear; a function above R
(2.3) in the strings compared or the bytes measured is listed, the steepest first, with the
seconds of processor time. (The bytes asked for are shown and not judged: a vector that
doubles makes them jump. The library's strlen is slow, so the seconds are for comparison
among themselves.)

Most functions take it; one whose copies do not compile (a parameter moved twice, a label)
is counted and passed over. Linux with a C compiler. It is a probe to read, no gate: it
ends with 0 whatever it finds, 2 where it cannot run.
"""
import argparse, glob, os, re, resource, shutil, subprocess, sys, tempfile
from concurrent.futures import ThreadPoolExecutor

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


HEAD = re.compile(r'(?:(?:unsafe|inline|raw|pub|simd) )*@ (\S+) .*→')


def functions(text):
    """(start of the body, its end, name) of each function that begins a line."""
    out, i, n, depth, cur = [], 0, len(text), 0, None
    while i < n:
        c = text[i]
        if c == '`':
            i += 1
            while i < n and text[i] != '`':
                i += 2 if text[i] == '\\' else 1
        elif text.startswith('//', i):
            j = text.find('\n', i)
            i = n if j < 0 else j
            continue
        elif c == '{':
            if depth == 0:
                head = HEAD.match(text[text.rfind('\n', 0, i) + 1:i])
                cur = (head[1], i + 1) if head else None
            depth += 1
        elif c == '}':
            depth -= 1
            if depth == 0 and cur:
                out.append((cur[1], i, cur[0]))
                cur = None
        i += 1
    return out


def repeated(text, a, b, k):
    body = text[a:b]
    copies = ''.join('\n? ( repeat__ %d ) {%s} {}' % (q, body) for q in range(k - 1))
    return text[:a] + copies + '\n' + body + text[b:] + '\n@ repeat__ i k → b { ^ == k 3 }\n'


def counter(work):
    """The counting library of compile_scaling.sh, built."""
    src = open(os.path.join(ROOT, 'compiler/tests/compile_scaling.sh'), encoding='utf8').read()
    m = re.search(r"cat > \"\$WORK/count\.c\" <<'EOF'\n(.*?)\nEOF\n", src, re.S)
    if not m:
        sys.exit('repeat_scaling: compile_scaling.sh has no counter in it')
    c, so = os.path.join(work, 'count.c'), os.path.join(work, 'count.so')
    open(c, 'w').write(m[1] + '\n')
    cc = os.environ.get('CC') or os.environ.get('CLANG') or 'cc'
    if subprocess.run([cc, '-O1', '-fno-builtin', '-shared', '-fPIC', '-o', so, c, '-ldl']).returncode:
        sys.exit(2)
    return so


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument('--nurlc', default=os.path.join(ROOT, 'build/nurlc'))
    p.add_argument('-k', type=int, default=24)
    p.add_argument('-j', type=int, default=os.cpu_count())
    p.add_argument('--above', type=float, default=2.3)
    p.add_argument('files', nargs='*')
    o = p.parse_args()
    if not sys.platform.startswith('linux') or not os.access(o.nurlc, os.X_OK):
        print('repeat_scaling: needs Linux and a built nurlc (%s)' % o.nurlc, file=sys.stderr)
        return 2
    nurlc = os.path.abspath(o.nurlc)
    files = [os.path.abspath(f) for f in o.files] or sorted(
        glob.glob(ROOT + '/compiler/tests/*.nu') + glob.glob(ROOT + '/examples/*.nu'))
    work = tempfile.mkdtemp(prefix='repeat-scaling.')
    so = counter(work)

    def compiled(d, beside, src):
        # (Beside the program, whose imports may name its neighbours.)
        path, count = '%s/.repeat-%d-%s.nu' % (beside, os.getpid(), os.path.basename(d)), d + '/count'
        open(path, 'w', encoding='utf8', errors='surrogateescape').write(src)
        env = dict(os.environ, NURL_STDLIB=ROOT, LD_PRELOAD=so, COUNT_TO=count)
        try:
            proc = subprocess.Popen([nurlc, path], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, env=env, cwd=ROOT,
                                    preexec_fn=lambda: resource.setrlimit(resource.RLIMIT_CPU, (60, 60)))
            _, st, ru = os.wait4(proc.pid, 0)
            proc.returncode = st
        finally:
            os.unlink(path)
        if os.WIFSIGNALED(st):
            return 'stopped by signal %d' % os.WTERMSIG(st)
        if st:
            return None
        return [int(x) for x in open(count).read().split()] + [ru.ru_utime]

    def one(f):
        text = open(f, encoding='utf8', errors='surrogateescape').read()
        if '\r' in text or 'repeat__' in text:
            return []
        out, d = [], tempfile.mkdtemp(dir=work)
        for a, b, name in functions(text):
            if b - a < 20:
                continue
            r = []
            for k in (o.k, 2 * o.k, 4 * o.k):
                r.append(compiled(d, os.path.dirname(f), repeated(text, a, b, k)))
                if not isinstance(r[-1], list):
                    break
            out.append((os.path.relpath(f, ROOT), name, b - a, r))
        shutil.rmtree(d, ignore_errors=True)
        return out

    rows, refused, measured = [], 0, 0
    try:
        with ThreadPoolExecutor(o.j) as ex:
            for fs in ex.map(one, files):
                for f, name, size, r in fs:
                    if r[-1] is None:
                        refused += 1
                        continue
                    measured += 1
                    what = '%s %s (%d bytes)' % (f, name, size)
                    if isinstance(r[-1], str):
                        rows.append((99.0, '%s: %s at %d copies' % (what, r[-1], o.k * 2 ** (len(r) - 1))))
                        continue
                    x, y, z = r
                    # (a step of a few thousand is the noise of what a compile does once)
                    step = [(z[i] - y[i]) / (y[i] - x[i]) if y[i] - x[i] > m else 0.0 for i, m in ((0, 20000), (1, 2000), (2, 20000))]
                    rows.append((max(step[1:]), '%s: compared x%.2f, measured x%.2f, asked for x%.2f; %.2f, %.2f, %.2f s'
                                 % (what, step[1], step[2], step[0], x[3], y[3], z[3])))
    finally:
        shutil.rmtree(work, ignore_errors=True)
    rows.sort(reverse=True)
    steep = [r for r in rows if r[0] > o.above]
    for r in steep:
        print('%6.2f  %s' % r)
    print('repeat_scaling: %d functions at %d, %d and %d copies, %d above x%.2f (%d do not compile when repeated)'
          % (measured, o.k, 2 * o.k, 4 * o.k, len(steep), o.above, refused))
    return 0


if __name__ == '__main__':
    sys.exit(main())
