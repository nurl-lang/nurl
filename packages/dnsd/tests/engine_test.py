#!/usr/bin/env python3
"""engine_test.py ENGINE: requests, and the response each must get, byte for
byte. ENGINE is src/engine.nu built. Needs nothing but Python."""
import struct
import subprocess
import sys

QR, AA, TC, RD, RA, CD = 0x8000, 0x0400, 0x0200, 0x0100, 0x0080, 0x0010
FORMERR, NOTIMP, REFUSED = 1, 4, 5
NOTIFY, UPDATE = 4 << 11, 5 << 11
A, AAAA, SOA, OPT, ANY = 1, 28, 6, 41, 255


def header(flags=0, qd=1, an=0, ns=0, ar=0, ident=0x1234):
    return struct.pack("!6H", ident, flags, qd, an, ns, ar)


def name(text):
    """A name in wire form; `text` has its labels between dots."""
    return b"".join(bytes([len(l)]) + l.encode() for l in text.split(".") if l) + b"\0"


def question(n="www.example.com", t=A, c=1):
    return (n if isinstance(n, bytes) else name(n)) + struct.pack("!2H", t, c)


def opt(size=1232, ext=0, version=0, flags=0, data=b"", owner=b"\0"):
    return owner + struct.pack("!2H2BHH", OPT, size, ext, version, flags, len(data)) + data


Q = question()
DO = 0x8000
long_name = b"".join(bytes([63]) + b"a" * 63 for _ in range(3))

CASES = [
    # --- no response
    ("nothing at all", b"", None),
    ("eleven bytes", header()[:11], None),
    ("a response: two servers would answer each other for ever", header(QR | RD) + Q, None),
    ("a response with an opcode nobody serves", header(QR | UPDATE), None),
    # --- a good question
    ("a question", header(RD) + Q, header(QR | RD | REFUSED) + Q),
    ("its name's case is kept", header() + question("wWw.ExAmPlE.cOm", AAAA), header(QR | REFUSED) + question("wWw.ExAmPlE.cOm", AAAA)),
    ("CD is copied, RA and the AD bit are not", header(CD | RA | 0x20) + Q, header(QR | CD | REFUSED) + Q),
    ("AA and TC of a request mean nothing", header(AA | TC) + Q, header(QR | REFUSED) + Q),
    ("the root", header() + question(b"\0", SOA), header(QR | REFUSED) + question(b"\0", SOA)),
    ("a name of 255 bytes", header() + question(long_name + bytes([61]) + b"b" * 61 + b"\0"),
     header(QR | REFUSED) + question(long_name + bytes([61]) + b"b" * 61 + b"\0")),
    ("bytes after the message", header() + Q + b"extra", header(QR | REFUSED) + Q),
    # --- EDNS
    ("an OPT record gets one back", header(ar=1) + Q + opt(), header(QR | REFUSED, ar=1) + Q + opt()),
    ("DO is copied", header(ar=1) + Q + opt(4096, flags=DO), header(QR | REFUSED, ar=1) + Q + opt(flags=DO)),
    ("options are read and ignored", header(ar=1) + Q + opt(data=b"\0\x0a\0\x08" + b"c" * 8 + b"\0\x03\0\0"),
     header(QR | REFUSED, ar=1) + Q + opt()),
    ("EDNS version 1: BADVERS, its high bits in the OPT record", header(ar=1) + Q + opt(version=1),
     header(QR, ar=1) + Q + opt(ext=1)),
    ("another record before the OPT record", header(ar=2) + Q + name("x") + struct.pack("!2HIH", A, 1, 0, 4) + b"\1\2\3\4" + opt(),
     header(QR | REFUSED, ar=1) + Q + opt()),
    ("a record whose name is a pointer", header(ar=2) + Q + b"\xc0\x0c" + struct.pack("!2HIH", A, 1, 0, 0) + opt(),
     header(QR | REFUSED, ar=1) + Q + opt()),
    # --- not served
    ("NOTIFY", header(NOTIFY) + question(t=SOA), header(QR | NOTIFY | NOTIMP, qd=0)),
    ("UPDATE", header(UPDATE | RD) + Q, header(QR | UPDATE | RD | NOTIMP, qd=0)),
    # --- malformed: with the question when it could be read, else without
    ("no question", header(qd=0), header(QR | FORMERR, qd=0)),
    ("two questions (RFC 9619)", header(qd=2) + Q + Q, header(QR | FORMERR, qd=0)),
    ("a header alone that promises a question", header(), header(QR | FORMERR, qd=0)),
    ("a question cut in its type", header() + Q[:-3], header(QR | FORMERR, qd=0)),
    ("a name with no end", header() + Q[:9], header(QR | FORMERR, qd=0)),
    ("a compressed question", header() + b"\xc0\x0c\0\1\0\1", header(QR | FORMERR, qd=0)),
    ("a label of 64 bytes", header() + question(b"\x40" + b"a" * 64 + b"\0"), header(QR | FORMERR, qd=0)),
    ("a name of 256 bytes", header() + question(long_name + bytes([62]) + b"b" * 62 + b"\0"), header(QR | FORMERR, qd=0)),
    ("an answer in a query", header(an=1) + Q, header(QR | FORMERR) + Q),
    ("an authority record in a query", header(ns=1) + Q, header(QR | FORMERR) + Q),
    ("an additional record that is not there", header(ar=1) + Q, header(QR | FORMERR) + Q),
    ("65535 additional records that are not there", header(ar=65535) + Q, header(QR | FORMERR) + Q),
    ("an additional record cut in its data", header(ar=1) + Q + opt(data=b"\0\3\0\0")[:-1], header(QR | FORMERR) + Q),
    ("an option longer than the record", header(ar=1) + Q + opt(data=b"\0\3\0\5abc"), header(QR | FORMERR) + Q),
    ("three bytes where an option starts", header(ar=1) + Q + opt(data=b"\0\3\0"), header(QR | FORMERR) + Q),
    ("an OPT record that is not the root's", header(ar=1) + Q + opt(owner=name("x")), header(QR | FORMERR) + Q),
    ("two OPT records", header(ar=2) + Q + opt() + opt(), header(QR | FORMERR, ar=1) + Q + opt()),
]


def main():
    engine = sys.argv[1]
    lines = "".join("u" + q.hex() + "\n" for _, q, _ in CASES)
    r = subprocess.run([engine], input=lines, capture_output=True, text=True, timeout=60)
    got = r.stdout.split("\n")
    bad = 0
    for k, (what, q, want) in enumerate(CASES):
        have = got[k] if k < len(got) else "(no line)"
        if have != (want.hex() if want is not None else ""):
            bad += 1
            print(f"FAIL {what}\n  request  {q.hex()}\n  response {have}\n  expected {want.hex() if want is not None else '(none)'}")
    if r.returncode != 0 or r.stderr:
        bad += 1
        print(f"FAIL the engine ended with status {r.returncode}: {r.stderr}")
    print(f"engine_test: {len(CASES) - bad} of {len(CASES)} as expected")
    return 1 if bad else 0


sys.exit(main())
