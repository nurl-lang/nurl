#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""tools/tests/test_signals_io.py - a signal the program handles changes
nothing of what it reads and writes (AGORA-1555).

The program installs a handler for SIGUSR1 (std/signal.nu) and sleeps in a
read, a write or an open; the signal comes, and it must go on as if none had.
Each of these went wrong: a line typed in two parts came as two lines, stdout
lost the block it was writing to a full pipe, read_file of a FIFO failed. What
libc calls for itself is here because tools/fuzz/faults.c cannot reach it.

usage: test_signals_io.py      (needs build/nurlc; exit 0 iff all pass)"""
import os
import signal
import subprocess
import sys
import tempfile
import time

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
HEAD = '''$ `stdlib/std/signal.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/process.nu`
$ `stdlib/std/unixsock.nu`
@ main → i {
    ( signal_install ( signal_constant `SIGUSR1` ) \\ i sig → v {} )
    ( nurl_eprintln `ready` )
    %s
    ^ 0
}
'''
BODY = {
    'lines': '''~ ! ( stdin_eof ) {
        : String l ( read_line )
        ? ( stdin_eof ) {} { ( nurl_print `[` ) ( nurl_print ( string_data l ) ) ( nurl_print `]` ) }
    }''',
    'all': '( nurl_println_int ( string_len ( read_all_stdin ) ) )',
    'int': ': i a ( nurl_read_int ) : i b ( nurl_read_int ) ( nurl_println_int + * a 1000 b )',
    'print': ': ~ i k 0 ~ < k 40000 { ( nurl_println_int + 100000 k ) = k + k 1 }',
    'fifo': '?? ( read_file `a_pipe` ) { T t → { ( nurl_println_int ( string_len t ) ) } F e → { ( nurl_println `error` ) } }',
    # (cat has the program's stdin: it runs until the test closes that)
    'child': ''': ( Vec String ) argv ( vec_new [String] )
    ( vec_push [String] argv ( string_from `cat` ) )
    ( nurl_println_int ( process_run_inherit argv 0 ) )''',
    'unix': '''?? ( unix_listen `sock` ) { T l → {
        ?? ( unix_accept l ) { T c → { ?? ( unix_read_chunk c 10 ) { T v → { ( nurl_println_int ( vec_len [u] v ) ) } F e → { ( nurl_println `read error` ) } } }
            F e → { ( nurl_println `accept error` ) } }
    } F e → { ( nurl_println `listen error` ) } }''',
}


def build(tmp, name):
    src = os.path.join(tmp, name + '.nu')
    open(src, 'w').write(HEAD % BODY[name])
    p = subprocess.run([os.path.join(ROOT, 'nurl.sh'), src], cwd=ROOT, capture_output=True, text=True)
    if p.returncode or not os.path.exists(src[:-3]):
        sys.exit('test_signals_io: %s does not build:\n%s' % (name, p.stdout + p.stderr))
    return src[:-3]


class Run:
    def __init__(self, binary, tmp):
        self.p = subprocess.Popen([binary], cwd=tmp, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        assert self.p.stderr.readline().strip() == b'ready'
        self.missed = 0             # signals there was no program left to take
        self.asleep()

    def asleep(self):
        """until the program sleeps: a signal that comes before proves nothing"""
        for _ in range(500):
            time.sleep(.01)
            if self.p.poll() is not None or open('/proc/%d/stat' % self.p.pid).read().rsplit(')', 1)[1].split()[0] == 'S':
                break
        time.sleep(.05)

    def hit(self, n=1):
        for _ in range(n):
            if self.p.poll() is None:
                self.p.send_signal(signal.SIGUSR1)
                self.asleep()
            else:
                self.missed += 1

    def say(self, b, end=False):
        try:
            self.p.stdin.write(b)
            self.p.stdin.flush()
        except BrokenPipeError:
            pass
        if end:
            try:
                self.p.stdin.close()
            except BrokenPipeError:
                pass

    def out(self):
        o = self.p.stdout.read()
        self.p.wait(60)
        self.p.stdin = None
        return o


def lines(r, tmp):
    r.hit()                         # before the first byte
    r.say(b'one\ntw')
    r.asleep()
    r.hit()                         # in the middle of a line
    r.say(b'o\nthree\n', True)
    return b'[one][two][three]'


def everything(r, tmp):
    r.say(b'x' * 1000)
    r.asleep()
    r.hit(2)
    r.say(b'y' * 1000, True)
    return b'2000\n'


def number(r, tmp):
    r.hit()
    r.say(b'12')
    r.asleep()
    r.hit()
    r.say(b'3 45', True)
    return b'123045\n'


def printed(r, tmp):
    r.hit(3)                        # its stdout is a full pipe
    return b''.join(b'%d\n' % (100000 + k) for k in range(40000))


def fifo(r, tmp):
    r.hit()                         # asleep in open
    # (O_RDWR: opening it must not wait for a program that has given up)
    fd = os.open(os.path.join(tmp, 'a_pipe'), os.O_RDWR)
    r.asleep()
    r.hit()                         # asleep in read
    os.write(fd, b'a' * 20)
    os.close(fd)
    return b'20\n'


def child(r, tmp):
    r.hit(3)                        # asleep in waitpid
    r.say(b'', True)
    return b'0\n'


def unix(r, tmp):
    import socket
    r.hit()
    c = socket.socket(socket.AF_UNIX)
    c.settimeout(5)
    c.connect(os.path.join(tmp, 'sock'))
    r.asleep()
    r.hit()
    try:
        c.send(b'five!')
    except OSError:
        pass
    c.close()
    return b'5\n'


def main():
    signal.alarm(300)
    if not os.path.exists('/proc/self/stat'):
        print('test_signals_io: SKIP (no /proc)')
        return 0
    bad = 0
    with tempfile.TemporaryDirectory(prefix='sigio.') as tmp:
        os.mkfifo(os.path.join(tmp, 'a_pipe'))
        for name, play in (('lines', lines), ('all', everything), ('int', number), ('print', printed),
                           ('fifo', fifo), ('child', child), ('unix', unix)):
            r = Run(build(tmp, name), tmp)
            want = play(r, tmp)
            got = r.out()
            ok = got == want and not r.missed
            bad += not ok
            print('%-6s %s' % (name, 'ok' if ok else 'FAIL: %d bytes %r, wanted %d %r%s' % (
                len(got), got[:60], len(want), want[:60], ', %d signals too late' % r.missed if r.missed else '')))
    print('test_signals_io: %s' % ('%d failed' % bad if bad else 'ok'))
    return 1 if bad else 0


if __name__ == '__main__':
    sys.exit(main())
