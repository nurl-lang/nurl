#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""tools/tests/test_full_disk.py - a write that failed is known to whoever can
act on it (AGORA-1567): the caller of the function, or, for what a program
prints, whoever reads its exit status.

/dev/full takes nothing. A disk that fills up half way is a file size limit
(RLIMIT_FSIZE, its signal ignored): then the write that fails is an early one,
and nothing is left for the last flush to fail on, which is how nurlc ended
with 0 and half a module.

usage: test_full_disk.py      (needs build/nurlc; exit 0 iff all pass)"""
import os
import resource
import signal
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
PRINTS = '''$ `stdlib/core/string.nu`
@ main → i {
    : i n ( nurl_str_to_int ( nurl_argv_get 1 ) )
    : ~ i k 0
    ~ < k n { ( nurl_println_int + 100000 k ) = k + k 1 }
    ^ ( nurl_str_to_int ( nurl_argv_get 2 ) )
}
'''
WRITES = '''$ `stdlib/std/fs.nu`
$ `stdlib/std/pfile.nu`
$ `stdlib/ext/csv.nu`
@ say s what b ok → v { ( nurl_print what ) ( nurl_println ? ok ` T` ` F` ) }
@ good !v IoErr r → b { ^ ?? r { T _ → T F _ → F } }
@ main → i {
    : String to ( string_from ( nurl_argv_get 1 ) )
    : s p ( string_data to )
    : ( Vec u ) v ( vec_new [u] ) ( vec_push [u] v # u 65 )
    ( say `write_file` ( good ( write_file p `abc` ) ) )
    ( say `append_file` ( good ( append_file p `abc` ) ) )
    ( say `write_file_bytes` ( good ( write_file_bytes p v ) ) )
    ?? ( file_append p ) { T f → {
        : !v IoErr _w ( file_write_chunk f v )
        ( say `file_flush` ( good ( file_flush f ) ) )
    } F _ → { ( nurl_println `no file` ) } }
    ?? ( file_append p ) { T f → {
        : !v IoErr _w ( file_write_chunk f v )
        ( say `file_close` ( good ( file_close f ) ) )
        ( say `file_close again` ( good ( file_close f ) ) )
    } F _ → { ( nurl_println `no file` ) } }
    ?? ( pfile_open p PFILE_RW ) { T f → { ( say `pfile_write_at` ( good ( pfile_write_at f ( slice_from_vec [u] v ) 0 ) ) ) } F _ → { ( nurl_println `no pfile` ) } }
    : CSVWriter w ( csv_writer_new p )
    : ( Vec String ) row ( vec_new [String] ) ( vec_push [String] row ( string_from `a` ) )
    ( say `csv_writer_ok` ( csv_writer_ok w ) )
    ( csv_writer_writerow w row )
    ( say `csv_writer_close` ( csv_writer_close w ) )
    ( say `csv_writer_close again` ( csv_writer_close w ) )
    ( say `csv no such directory` ( csv_writer_ok ( csv_writer_new `/no/such/directory/x.csv` ) ) )
    ^ 0
}
'''
NAMES = ('write_file append_file write_file_bytes file_flush file_close file_close_again pfile_write_at csv_writer_ok '
         'csv_writer_close csv_writer_close_again csv_no_such_directory').split()
bad = 0


def check(what, ok, seen=''):
    global bad
    bad += not ok
    print('%-52s %s' % (what, 'ok' if ok else 'FAIL %s' % (seen,)))


def build(tmp, name, text):
    src = os.path.join(tmp, name + '.nu')
    open(src, 'w').write(text)
    p = subprocess.run([os.path.join(ROOT, 'nurl.sh'), src], cwd=ROOT, capture_output=True, text=True)
    if p.returncode or not os.path.exists(src[:-3]):
        sys.exit('test_full_disk: %s does not build:\n%s' % (name, p.stdout + p.stderr))
    return src[:-3]


def run(argv, out, limit=None):
    """exit status and stderr of argv, printing to the file `out`, which may
    grow to `limit` bytes"""
    def setup():
        if limit is not None:
            signal.signal(signal.SIGXFSZ, signal.SIG_IGN)
            resource.setrlimit(resource.RLIMIT_FSIZE, (limit, limit))
    with open(out, 'wb') as f:
        p = subprocess.run(argv, cwd=ROOT, stdout=f, stderr=subprocess.PIPE, preexec_fn=setup)
    return p.returncode, p.stderr.decode(errors='replace')


def main():
    if not os.path.exists('/dev/full'):
        print('test_full_disk: SKIP (no /dev/full)')
        return 0
    with tempfile.TemporaryDirectory(prefix='fulldisk.') as tmp:
        prints, writes, out = build(tmp, 'prints', PRINTS), build(tmp, 'writes', WRITES), os.path.join(tmp, 'out')
        rc, err = run([prints, '10', '0'], out)
        check('a program that prints ends with 0', rc == 0 and not err, (rc, err))
        rc, err = run([prints, '10', '0'], '/dev/full')
        check('…and with 1 on a full device', rc == 1 and 'disk full' in err, (rc, err))
        for limit in (4096, 8192, 65536, 100000, 131072, 279999):
            rc, err = run([prints, '40000', '0'], out, limit)
            check('…that filled up after %d of 280000 bytes' % limit, rc == 1 and 'disk full' in err, (rc, err))
        rc, err = run([prints, '40000', '0'], out, 280000)
        check('…and with 0 on one with just enough room', rc == 0 and not err, (rc, err))
        rc, err = run([prints, '10', '7'], out)
        check('its own status is kept', rc == 7 and not err, (rc, err))
        p = subprocess.Popen([prints, '40000', '0'], stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                             preexec_fn=lambda: signal.signal(signal.SIGPIPE, signal.SIG_IGN))
        p.stdout.read(10)
        p.stdout.close()
        err = p.stderr.read()
        check('a reader that leaves is no error', p.wait() == 0 and not err, (p.returncode, err))
        rc = subprocess.run(['/bin/sh', '-c', '"$0" 10 0 >&-', prints]).returncode
        check('nor is a closed standard output', rc == 0, rc)

        plain = subprocess.run([writes, os.path.join(tmp, 'file')], capture_output=True, text=True).stdout.split('\n')
        full = subprocess.run([writes, '/dev/full'], capture_output=True, text=True).stdout.split('\n')
        for i, n in enumerate(NAMES):
            # (closed twice, a File is still a file well written; a CSVWriter
            # has nothing more to say)
            want = {'csv_writer_close_again': 'FF', 'csv_no_such_directory': 'FF', 'file_close_again': 'TT',
                    'csv_writer_ok': 'TT'}.get(n, 'TF')
            got = ''.join(r[i][-1:] if i < len(r) else '?' for r in (plain, full))
            check('%s: on a disk, on a full one' % n, got == want, (got, want))

        # nurlc is a program that prints its module.
        nurlc, src = os.path.join(ROOT, 'build/nurlc'), 'compiler/tests/showcase.nu'
        rc, err = run([nurlc, src], out)
        size = os.path.getsize(out)
        check('nurlc writes a module', rc == 0 and size > 20000, (rc, size))
        for limit in (size // 4096 // 2 * 4096, size - 1, 4096):
            rc, err = run([nurlc, src], out, limit)
            check('…and says so when %d of its %d bytes fit' % (limit, size), rc != 0 and 'disk full' in err, (rc, err))
    print('test_full_disk: %s' % ('%d failed' % bad if bad else 'ok'))
    return 1 if bad else 0


if __name__ == '__main__':
    sys.exit(main())
