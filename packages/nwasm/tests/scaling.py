#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""What a module costs to load and start, against one a quarter of its size, in
instructions: no clock, and the same on every run. Each shape has one thing many
times (types, functions, exports, nested blocks, a table's targets) and a loop that
starts the JIT. More than 4.6 times as much for four times the size is superlinear,
and whoever hands over a module decides how large it is.

    tests/scaling.py NWASM [SHAPE ...]

Needs valgrind. Exit 1 where a shape is superlinear.
"""
import re
import shutil
import subprocess
import sys
import tempfile

LIMIT = 4.6


def u(n):
    """An unsigned LEB128."""
    out = b''
    while n > 127:
        out += bytes([n & 127 | 128])
        n >>= 7
    return out + bytes([n])


def s(n):
    """A signed one, of n >= 0."""
    out = b''
    while n > 63:
        out += bytes([n & 127 | 128])
        n >>= 7
    return out + bytes([n])


def vec(items):
    return u(len(items)) + b''.join(items)


def section(number, content):
    return bytes([number]) + u(len(content)) + content


def name(text):
    return u(len(text)) + text.encode()


def func(code):
    body = b'\x01\x01\x7f' + code + b'\x0b'
    return u(len(body)) + body


NOTHING = b'\x60\0\0'  # () -> ()
# local 0 counts 20 000 down: enough for the JIT
LOOP = b'\x41' + s(20000) + b'\x21\0\x03\x40\x20\0\x41\x01\x6b\x22\0\x0d\0\x0b'


def module(types=(), funcs=(), exports=(), code=b'', **more):
    """Function 0 is `_start`: the loop, then `code`."""
    out = b'\0asm\1\0\0\0' + section(1, vec([NOTHING, *types])) + section(3, vec([u(0)] + [u(t) for t in funcs]))
    for number, key in ((4, 'table'), (5, 'memory'), (6, 'globals')):
        if key in more:
            out += section(number, more[key])
    out += section(7, vec([name('_start') + b'\0\0', *exports]))
    if 'elems' in more:
        out += section(9, more['elems'])
    out += section(10, vec([func(LOOP + code)] + [func(b'')] * len(funcs)))
    if 'data' in more:
        out += section(11, more['data'])
    return out + more.get('names', b'')


def signature(k):
    """The k-th of ever so many different ones."""
    params = [0x7f]
    while k:
        params.append((0x7f, 0x7e, 0x7d, 0x7c)[k % 4])
        k //= 4
    return b'\x60' + u(len(params)) + bytes(params) + b'\0'


BLOCK, END = b'\x02\x40', b'\x0b'
SHAPES = {
    'types': (1000, lambda n: module(types=[signature(k) for k in range(n)])),
    'functions of as many types': (1000, lambda n: module(types=[signature(k) for k in range(n)], funcs=[k + 1 for k in range(n)])),
    'functions': (1000, lambda n: module(funcs=[0] * n)),
    'calls': (1000, lambda n: module(funcs=[0] * n, code=b''.join(b'\x10' + u(k + 1) for k in range(n)))),
    'exports': (1000, lambda n: module(exports=[name(f'e{k}') + b'\0\0' for k in range(n)])),
    'globals': (1000, lambda n: module(globals=vec([b'\x7f\x01\x41\x01\x0b'] * n), code=b''.join(b'\x23' + u(k) + b'\x24' + u(k) for k in range(n)))),
    'data segments': (1000, lambda n: module(memory=vec([b'\0\x10']), data=vec([b'\0\x41' + s(k) + b'\x0b\x01x' for k in range(n)]))),
    'element segments': (1000, lambda n: module(table=vec([b'\x70\0' + u(n)]), elems=vec([b'\0\x41' + s(k) + b'\x0b\x01\0' for k in range(n)]))),
    'names': (1000, lambda n: module(funcs=[0] * n, names=section(0, name('name') + section(1, vec([u(k) + name(f'f{k}') for k in range(n)]))))),
    'blocks': (1000, lambda n: module(code=(BLOCK + END) * n)),
    'nested blocks': (120, lambda n: module(code=BLOCK * n + b''.join(b'\x41\0\x0d' + u(k) for k in range(n)) + END * n)),
    'a table of branches': (1000, lambda n: module(code=BLOCK + b'\x41\0\x0e' + u(n) + u(0) * n + u(0) + END)),
    'loops': (120, lambda n: module(code=(b'\x41\xc0\0\x21\0\x03\x40\x20\0\x41\x01\x6b\x22\0\x0d\0\x0b') * n)),
    'loads and stores': (1000, lambda n: module(memory=vec([b'\0\x01']), code=b'\x41\0\x41\0\x28\2\0\x36\2\0' * n)),
}


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    if not shutil.which('valgrind'):
        print('scaling: needs valgrind, not counted')
        return 0
    nwasm, only = sys.argv[1], sys.argv[2:]

    def cost(image):
        with tempfile.NamedTemporaryFile(suffix='.wasm') as f:
            f.write(image)
            f.flush()
            p = subprocess.run(['valgrind', '--tool=callgrind', '--callgrind-out-file=/dev/null', '--smc-check=all', nwasm, f.name], capture_output=True)
        count = re.search(rb'Collected : (\d+)', p.stderr)
        if p.returncode or not count:
            sys.exit(f'scaling: the module does not run: {p.stderr[-300:]!r}')
        return int(count[1])

    base, slow = cost(module()), 0
    for shape, (n, make) in SHAPES.items():
        if only and shape not in only:
            continue
        a, b = cost(make(n)) - base, cost(make(4 * n)) - base
        bad = b > LIMIT * a
        slow += bad
        print(f'{"FAIL" if bad else "ok  "} {shape}: x{b / a:.2f} from {n} to {4 * n}')
    print(f'scaling: {slow} shape(s) superlinear' if slow else 'scaling: every shape in proportion to its size')
    return 1 if slow else 0


if __name__ == '__main__':
    sys.exit(main())
