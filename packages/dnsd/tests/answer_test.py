#!/usr/bin/env python3
"""answer_test.py ENGINE: what is answered for names a zone holds, does not
hold, aliases, delegates or covers with a wildcard. ENGINE is src/engine.nu
built. Needs nothing but Python.

Each case is a question and the whole response, written as text; the zone of
RFC 4592 (wildcards) is asked its own questions."""
import os
import socket
import struct
import subprocess
import sys
import tempfile

TYPES = {"A": 1, "NS": 2, "CNAME": 5, "SOA": 6, "MX": 15, "TXT": 16, "AAAA": 28, "SRV": 33, "OPT": 41, "DS": 43, "TKEY": 249,
         "TSIG": 250, "IXFR": 251, "AXFR": 252, "MAILB": 253, "ANY": 255}
NAMES = {v: k for k, v in TYPES.items()}
RCODES = {0: "NOERROR", 1: "FORMERR", 2: "SERVFAIL", 3: "NXDOMAIN", 4: "NOTIMP", 5: "REFUSED"}


def name(m, at):
    """The name at `at` as text, and where what follows it starts."""
    out, end = [], None
    while m[at]:
        if m[at] >= 192:
            end = end or at + 2
            at = struct.unpack("!H", m[at: at + 2])[0] & 0x3FFF
        else:
            out.append(m[at + 1: at + 1 + m[at]].decode("latin-1"))
            at += 1 + m[at]
    return ".".join(out) + ".", end or at + 1


def data(m, t, at, n):
    if t == "A":
        return socket.inet_ntoa(m[at: at + 4])
    if t == "AAAA":
        return socket.inet_ntop(socket.AF_INET6, m[at: at + 16])
    if t in ("NS", "CNAME"):
        return name(m, at)[0]
    if t == "MX":
        return f"{m[at] * 256 + m[at + 1]} {name(m, at + 2)[0]}"
    if t == "SRV":
        return " ".join(map(str, struct.unpack("!3H", m[at: at + 6]))) + " " + name(m, at + 6)[0]
    if t == "SOA":
        a, at = name(m, at)
        b, at = name(m, at)
        return f"{a} {b} " + " ".join(map(str, struct.unpack("!5I", m[at: at + 20])))
    if t == "TXT":
        return m[at + 1: at + n].decode("latin-1")
    return m[at: at + n].hex()


def read(m):
    """A response as text: rcode and flags, then a line for each record, after `=` the answer, `@` authority, `+` additional."""
    _, flags, qd, *counts = struct.unpack("!6H", m[:12])
    out = [RCODES[flags & 15] + "".join(" " + f for b, f in ((0x400, "AA"), (0x200, "TC")) if flags & b)]
    at = 12
    for _ in range(qd):
        at = name(m, at)[1] + 4
    for mark, n in zip("=@+", counts):
        for _ in range(n):
            owner, at = name(m, at)
            t, c, ttl, size = struct.unpack("!2HIH", m[at: at + 10])
            t = NAMES.get(t, str(t))
            out.append(f"{mark} {owner} {ttl} {t} {data(m, t, at + 10, size)}")
            at += 10 + size
    assert at == len(m), "bytes after the last record"
    return out


def wire(text):
    return b"".join(bytes([len(l)]) + l.encode() for l in text.split(".") if l) + b"\0"


def ask(engine, zones, questions):
    with tempfile.TemporaryDirectory() as d:
        argv = [engine]
        for k, (zone, text) in enumerate(zones):
            with open(os.path.join(d, str(k)), "w") as f:
                f.write(text)
            argv += [zone, f.name]
        inp = "".join("u" + (struct.pack("!6H", 7, 0, 1, 0, 0, 0) + wire(n) + struct.pack("!2H", TYPES[t], c)).hex() + "\n" for n, t, c in questions)
        r = subprocess.run(argv, input=inp + "\n", capture_output=True, text=True, timeout=60)
        assert r.returncode == 0 and not r.stderr, r.stderr
        lines = r.stdout.split("\n")[:-1]
        assert len(lines) == len(questions) and all(lines), f"{len(lines)} lines for {len(questions)} questions, {lines.count('')} of them empty"
        return [read(bytes.fromhex(l)) for l in lines]


bad = 0


def run(engine, title, zones, cases):
    global bad
    got = ask(engine, zones, [(q.split()[0], q.split()[1], int((q.split() + ["1"])[2])) for q, _ in cases])
    for (q, want), have in zip(cases, got):
        want = [l.strip() for l in want.strip().split("\n")]
        if have == want:
            print(f"ok   {title}: {q}")
        else:
            bad += 1
            print(f"FAIL {title}: {q}\n  got  " + "\n       ".join(have) + "\n  want " + "\n       ".join(want))


# RFC 4592, 2.2.1: the example zone and what it says of it
RFC4592 = """$ORIGIN example.
$TTL 3600
example.                 SOA   ns.example.com. admin.example.com. 1 2 3 4 600
example.                 NS    ns.example.com.
example.                 NS    ns.example.net.
*.example.               TXT   "this is a wildcard"
*.example.               MX    10 host1.example.
sub.*.example.           TXT   "this is not a wildcard"
host1.example.           A     192.0.2.1
_ssh._tcp.host1.example. SRV   0 0 22 host1.example.
_ssh._tcp.host2.example. SRV   0 0 22 host2.example.
subdel.example.          NS    ns.example.com.
subdel.example.          NS    ns.example.net.
"""
SOA = "@ example. 600 SOA ns.example.com. admin.example.com. 1 2 3 4 600"
WILD = [
    ("host3.example MX", "NOERROR AA\n = host3.example. 3600 MX 10 host1.example."),
    ("host3.example A", "NOERROR AA\n" + SOA),
    ("foo.bar.example TXT", "NOERROR AA\n = foo.bar.example. 3600 TXT this is a wildcard"),
    ("host1.example MX", "NOERROR AA\n" + SOA),
    ("sub.*.example MX", "NOERROR AA\n" + SOA),
    ("_telnet._tcp.host1.example SRV", "NXDOMAIN AA\n" + SOA),
    ("host.subdel.example A", "NOERROR\n @ subdel.example. 3600 NS ns.example.com.\n @ subdel.example. 3600 NS ns.example.net."),
    ("ghost.*.example MX", "NXDOMAIN AA\n" + SOA),
    # the wildcard itself, asked for by its name
    ("*.example TXT", "NOERROR AA\n = *.example. 3600 TXT this is a wildcard"),
    # host2 exists, with nothing of its own: an empty non-terminal
    ("host2.example TXT", "NOERROR AA\n" + SOA),
    ("_tcp.host2.example TXT", "NOERROR AA\n" + SOA),
    ("x.host2.example TXT", "NXDOMAIN AA\n" + SOA),
]

ZONE = """$ORIGIN example.com.
$TTL 300
@          SOA  ns admin 9 8 7 6 60
           NS   ns
           MX   10 mail
           A    192.0.2.1
ns         A    192.0.2.53
           AAAA 2001:db8::53
www        CNAME host
host       A    192.0.2.80
a          CNAME b
b          CNAME c
c          CNAME www
gone       CNAME nothing
empty      CNAME host ; asked for a type host does not have
away       CNAME www.example.org.
loop       CNAME loop2
loop2      CNAME loop
self       CNAME self
*.wa       CNAME host
*.wb       A    192.0.2.7
x.y.wb     A    192.0.2.8
into       CNAME deep.sub
sub        NS   ns.sub
           NS   ns
           NS   ns.elsewhere.example.
           DS   1 8 2 abcd
ns.sub     A    192.0.2.99
lame       NS   ns.nothere
wide       NS   ns1.wide
*.wide     A    192.0.2.91
""" + "".join(f"k{i}  CNAME k{i + 1}\nm{i} CNAME m{i + 1}\n" for i in range(17)) + "k17 A 192.0.2.17\n"
END = "@ example.com. 60 SOA ns.example.com. admin.example.com. 9 8 7 6 60"
SUB = """@ sub.example.com. 300 NS ns.sub.example.com.
@ sub.example.com. 300 NS ns.example.com.
@ sub.example.com. 300 NS ns.elsewhere.example.
+ ns.sub.example.com. 300 A 192.0.2.99
+ ns.example.com. 300 A 192.0.2.53
+ ns.example.com. 300 AAAA 2001:db8::53"""


def chain(k, first):
    return "NOERROR AA" + "".join(f"\n = {k}{i}.example.com. 300 CNAME {k}{i + 1}.example.com." for i in range(first, first + 16))


CASES = [
    ("host.example.com A", "NOERROR AA\n = host.example.com. 300 A 192.0.2.80"),
    ("host.example.com AAAA", "NOERROR AA\n" + END),
    ("nothing.example.com A", "NXDOMAIN AA\n" + END),
    ("example.com MX", "NOERROR AA\n = example.com. 300 MX 10 mail.example.com."),
    # aliases (RFC 1034 3.6.2; the last name's code counts, RFC 6604)
    ("www.example.com A", "NOERROR AA\n = www.example.com. 300 CNAME host.example.com.\n = host.example.com. 300 A 192.0.2.80"),
    ("www.example.com CNAME", "NOERROR AA\n = www.example.com. 300 CNAME host.example.com."),
    ("a.example.com A", """NOERROR AA
      = a.example.com. 300 CNAME b.example.com.
      = b.example.com. 300 CNAME c.example.com.
      = c.example.com. 300 CNAME www.example.com.
      = www.example.com. 300 CNAME host.example.com.
      = host.example.com. 300 A 192.0.2.80"""),
    ("gone.example.com A", "NXDOMAIN AA\n = gone.example.com. 300 CNAME nothing.example.com.\n" + END),
    ("empty.example.com TXT", "NOERROR AA\n = empty.example.com. 300 CNAME host.example.com.\n" + END),
    ("away.example.com A", "NOERROR AA\n = away.example.com. 300 CNAME www.example.org."),
    ("loop.example.com A", "NOERROR AA\n = loop.example.com. 300 CNAME loop2.example.com.\n = loop2.example.com. 300 CNAME loop.example.com."),
    ("self.example.com A", "NOERROR AA\n = self.example.com. 300 CNAME self.example.com."),
    # sixteen aliases are followed, to records or to a name that is not there; a client goes on from the last itself
    ("k1.example.com A", chain("k", 1) + "\n = k17.example.com. 300 A 192.0.2.17"),
    ("m1.example.com A", chain("m", 1).replace("NOERROR", "NXDOMAIN") + "\n" + END),
    ("k0.example.com A", chain("k", 0)),
    # wildcards (RFC 4592)
    ("q.wa.example.com A", "NOERROR AA\n = q.wa.example.com. 300 CNAME host.example.com.\n = host.example.com. 300 A 192.0.2.80"),
    ("q.r.s.wb.example.com A", "NOERROR AA\n = q.r.s.wb.example.com. 300 A 192.0.2.7"),
    ("wb.example.com A", "NOERROR AA\n" + END),
    ("y.wb.example.com A", "NOERROR AA\n" + END),
    ("q.y.wb.example.com A", "NXDOMAIN AA\n" + END),
    # what is delegated: no AA, the servers, and their addresses where this zone has them (RFC 9471)
    ("deep.sub.example.com A", "NOERROR\n" + SUB),
    ("sub.example.com A", "NOERROR\n" + SUB),
    ("sub.example.com NS", "NOERROR\n" + SUB),
    ("ns.sub.example.com A", "NOERROR\n" + SUB),
    ("into.example.com A", "NOERROR AA\n = into.example.com. 300 CNAME deep.sub.example.com.\n" + SUB),
    ("x.lame.example.com A", "NOERROR\n @ lame.example.com. 300 NS ns.nothere.example.com."),
    # an address that only a wildcard below the cut has is one the zone has (RFC 1034 4.3.2 step 3b)
    ("x.wide.example.com A", "NOERROR\n @ wide.example.com. 300 NS ns1.wide.example.com.\n + ns1.wide.example.com. 300 A 192.0.2.91"),
    # the DS record of a child is the parent's (RFC 4035 3.1.4.1)
    ("sub.example.com DS", "NOERROR AA\n = sub.example.com. 300 DS 00010802abcd"),
    ("lame.example.com DS", "NOERROR AA\n" + END),
    ("deep.sub.example.com DS", "NOERROR\n" + SUB),
    # ANY: one set (RFC 8482 4.1); a class of ANY: never authoritative (RFC 1035 6.2)
    ("ns.example.com ANY", "NOERROR AA\n = ns.example.com. 300 A 192.0.2.53"),
    ("www.example.com ANY", "NOERROR AA\n = www.example.com. 300 CNAME host.example.com."),
    ("nothing.example.com ANY", "NXDOMAIN AA\n" + END),
    ("host.example.com A 255", "NOERROR\n = host.example.com. 300 A 192.0.2.80"),
    ("host.example.com A 3", "REFUSED"),
    # not this server's names, and types that are none
    ("example.org A", "REFUSED"),
    ("com A", "REFUSED"),
    ("notexample.com A", "REFUSED"),
    ("example.com AXFR", "REFUSED"),
    ("example.com IXFR", "REFUSED"),
    ("example.com OPT", "FORMERR"),
    ("example.com TSIG", "FORMERR"),
    ("example.com MAILB", "NOTIMP"),
]

CHILD = """$ORIGIN sub.example.com.
$TTL 5
@ SOA ns admin 1 2 3 4 5
@ NS ns
deep A 192.0.2.200
"""
# with the child served too, its names are its own, but its DS is the parent's
BOTH = [
    ("deep.sub.example.com A", "NOERROR AA\n = deep.sub.example.com. 5 A 192.0.2.200"),
    ("sub.example.com NS", "NOERROR AA\n = sub.example.com. 5 NS ns.sub.example.com."),
    ("sub.example.com DS", "NOERROR AA\n = sub.example.com. 300 DS 00010802abcd"),
    ("into.example.com A", "NOERROR AA\n = into.example.com. 300 CNAME deep.sub.example.com.\n" + SUB),
]
# without the parent there is nobody else to say it has none
ALONE = [("sub.example.com DS", "NOERROR AA\n @ sub.example.com. 5 SOA ns.sub.example.com. admin.sub.example.com. 1 2 3 4 5")]

engine = sys.argv[1]
run(engine, "RFC 4592", [("example", RFC4592)], WILD)
run(engine, "a zone", [("example.com", ZONE)], CASES)
run(engine, "a zone and its child", [("example.com", ZONE), ("sub.example.com", CHILD)], BOTH)
run(engine, "the child alone", [("sub.example.com", CHILD)], ALONE)
print(f"answer_test: {bad} failures")
sys.exit(1 if bad else 0)
