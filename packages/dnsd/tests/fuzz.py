#!/usr/bin/env python3
"""fuzz.py: hostile requests and broken zone files, built from good ones.

Both start from something the engine takes and break it where a parser can go
wrong: counts, lengths, pointers, label bytes, options; tokens, quotes,
escapes, parentheses, numbers. ENGINE is src/engine.nu, best built with
NURL_SAN=1 (AddressSanitizer, UndefinedBehaviorSanitizer and, at exit,
LeakSanitizer): any report of theirs ends the program and fails the run.

What is held of every request beside that: an answer within the time limit;
no answer to a response or to less than a header; the request's id, QR set,
the question as it was sent; no more bytes than the client takes and the
server sends; a message dnspython can read.

What is held of every zone file: it is taken, or refused with its line and a
reason, within the time limit.

With --server (src/main.nu, built the same way) the requests also go over TCP,
many on one connection, in frames of a right or a wrong length, cut into
pieces anywhere. The answers must come in order, one a request, up to the
client's end or the first frame that is none, where the connection is closed.
There the last answers may be missing: the system throws away what waits to be
sent when a connection is closed with bytes of the client's not read.

usage: fuzz.py --engine BIN [--server BIN] [--requests N] [--zones N]
               [--connections N] [--seed S]
"""
import argparse
import os
import random
import re
import socket
import struct
import subprocess
import sys
import tempfile
import time

import dns.message

ZONE = r"""$ORIGIN example.com.
$TTL 1h
@       IN SOA ns1 host\.master.example.com. ( 2026122301 ; serial
                2h 30m 2w 5m )
        IN NS  ns1
        IN NS  ns2.other.net.
        IN MX  10 mail
        IN MX  20 mail2.other.net.
        IN TXT "v=spf1 mx -all" "second \"string\" \065\066"
        IN CAA 0 issue "ca.example.net"
        IN A   192.0.2.1
        IN AAAA 2001:db8::1
ns1     300 IN A 192.0.2.53
        300 AAAA 2001:db8:0:0:1::53
mail    IN 60 A 192.0.2.25
alias   CNAME www
www     A 192.0.2.80
        A 192.0.2.81
chain0  CNAME chain1
chain1  CNAME chain2
chain2  CNAME chain0
*.wild  TXT wild
        MX 5 mail
sub     NS ns.sub
        NS ns1
        DS 60485 5 1 2BB183AF5F22588179A53B0A 98631FAD1A292118
ns.sub  A 192.0.2.99
_sip._tcp SRV 0 5 5060 www
big     TXT ( "0123456789012345678901234567890123456789012345678901234567890123456789"
              "0123456789012345678901234567890123456789012345678901234567890123456789" )
odd\.dot\000x A 192.0.2.7
t       TYPE65280 \# 4 01020304
t2      TYPE1 \# 4 C0000201
t3      TYPE15 \# 8 000a 04 6d61696c 00
loc     TLSA 3 1 1 d2abde240d7cd3ee6b4b28c54df034b97983a1d16e8a410e4561cb106618e971
key     DNSKEY 256 3 5 ( AQPSKmynfzW4kyBv015MUG2DeIQ3
          Cbl+BBZH4b/0PY1kxkmvHjcZc8no )
naptr   NAPTR 100 50 "s" "http+I2L+I2C" "" _http._tcp
a.b.c.d.e A 192.0.2.8
"""

NAMES = ["example.com", "www.example.com", "alias.example.com", "chain0.example.com", "x.wild.example.com",
         "wild.example.com", "a.sub.example.com", "sub.example.com", "ns.sub.example.com", "big.example.com",
         "b.c.d.e.example.com", "no.such.example.com", "example.org", "", "_sip._tcp.example.com", "t3.example.com",
         "*.wild.example.com", "naptr.example.com", "com"]
TYPES = [1, 2, 5, 6, 12, 15, 16, 28, 33, 35, 41, 43, 48, 52, 249, 250, 251, 252, 253, 254, 255, 257, 65280, 0, 65535]


class Requests:
    def __init__(self, rng):
        self.r = rng

    def name(self):
        r = self.r
        labels = [l.encode() for l in r.choice(NAMES).split(".") if l]
        if r.random() < 0.2:
            labels.insert(0, bytes(r.randrange(256) for _ in range(r.choice([1, 2, 62, 63]))))
        if r.random() < 0.05:
            labels = [b"a"] * r.choice([100, 121, 122, 126, 127, 128]) + labels
        out = b"".join(bytes([len(l)]) + l for l in labels) + b"\0"
        if r.random() < 0.3:
            out = bytes(c ^ 0x20 if 65 <= (c & 0xDF) <= 90 and r.random() < 0.5 else c for c in out)
        return out

    def opt(self):
        r = self.r
        data = b""
        for _ in range(r.randrange(3)):
            n = r.randrange(20)
            data += struct.pack("!HH", r.choice([3, 8, 10, 12, 65001]), n) + bytes(r.randrange(256) for _ in range(n))
        return b"\0" + struct.pack("!HHBBHH", 41, r.choice([0, 100, 511, 512, 513, 1232, 1400, 4096, 65535]),
                                   r.choice([0, 0, 0, 1, 255]), r.choice([0, 0, 0, 0, 1, 255]),
                                   r.choice([0, 0x8000, 0xFFFF]), len(data)) + data

    def good(self):
        r = self.r
        extra = [self.opt()] if r.random() < 0.6 else []
        while r.random() < 0.15:
            n = r.randrange(30)
            extra.insert(r.randrange(len(extra) + 1), self.name() + struct.pack("!HHIH", r.choice(TYPES), 1, 0, n) + bytes(n))
        flags = r.choice([0, 0x0100, 0x0110, 0x7FFF & r.randrange(65536)]) & 0x87FF
        return (struct.pack("!6H", r.randrange(65536), flags & 0x7FFF, 1, 0, 0, len(extra)) + self.name()
                + struct.pack("!HH", r.choice(TYPES), r.choice([1, 1, 1, 1, 255, 3, 254, 0])) + b"".join(extra))

    def next(self):
        r = self.r
        m = bytearray(self.good())
        for _ in range(r.choice([0, 0, 1, 1, 2, 5])):
            k = r.randrange(8)
            if not m:
                break
            at = r.randrange(len(m))
            if k == 0:
                m[at] ^= 1 << r.randrange(8)
            elif k == 1:
                m[at] = r.choice([0, 1, 63, 64, 127, 128, 191, 192, 193, 255])
            elif k == 2:
                del m[at:]
            elif k == 3:
                del m[at: at + r.randrange(1, 9)]
            elif k == 4:
                m[at:at] = bytes(r.randrange(256) for _ in range(r.randrange(1, 9)))
            elif k == 5 and len(m) >= 12:
                c = r.choice([4, 6, 8, 10])
                m[c: c + 2] = struct.pack("!H", r.choice([0, 1, 2, 255, 65535]))
            elif k == 6:
                m[at:at] = struct.pack("!H", 0xC000 | r.randrange(0x4000 if r.random() < 0.2 else max(1, len(m))))
            else:
                m += bytes(m[: r.randrange(len(m) + 1)])
        return r.choice("uuut"), bytes(m)


def client_size(q):
    """What the client says it takes: the first OPT record's size, if the message can be read that far."""
    try:
        m = dns.message.from_wire(q, ignore_trailing=True)
    except Exception:
        return None
    return max(512, m.payload) if m.edns >= 0 else 512


def check(how, q, a):
    """What must hold of response `a` (None: none) to request `q`; the reason it does not, or None."""
    if len(q) < 12 or q[2] & 0x80:
        return "a response to what must have none" if a is not None else None
    if a is None:
        return "no response"
    if len(a) < 12:
        return "less than a header"
    if a[:2] != q[:2]:
        return "another id"
    if not a[2] & 0x80:
        return "QR is not set"
    if (a[2] ^ q[2]) & 0x79 or a[3] & 0x80:
        return "opcode or RD changed, or RA set"
    if how == "u" and len(a) > 1232:
        return f"{len(a)} bytes over UDP"
    if how == "u":
        size = client_size(q)
        if size is not None and len(a) > size:
            return f"{len(a)} bytes to a client that takes {size}"
        if a[3] & 15 in (1, 4, 5) and len(a) > len(q) + 11:
            return "an error larger than its request"
    if a[4:6] == b"\0\1":
        n = 12
        while a[n]:
            n += a[n] + 1
        if a[12: n + 5] != q[12: n + 5]:
            return "another question"
    try:
        dns.message.from_wire(a)
    except Exception as e:
        return f"dnspython cannot read it: {e!r}"
    return None


def ask(argv, reqs, limit):
    """The responses to a batch, one run of the engine; and why it failed, or None."""
    inp = b"".join(h.encode() + q.hex().encode() + b"\n" for h, q in reqs) + b"\n"
    try:
        r = subprocess.run(argv, input=inp, capture_output=True, timeout=limit)
    except subprocess.TimeoutExpired:
        return [], "no end within the time limit"
    lines = r.stdout.split(b"\n")
    if r.returncode != 0 or r.stderr or len(lines) != len(reqs) + 1:
        return [], f"it ended with {r.returncode} after {len(lines) - 1} lines: {r.stderr.decode(errors='replace')[-3000:]}"
    return [bytes.fromhex(l.decode()) if l else None for l in lines[:-1]], None


def fuzz_requests(engine, n, rng, limit):
    gen = Requests(rng)
    with tempfile.NamedTemporaryFile("w", suffix=".zone") as f:
        f.write(ZONE)
        f.flush()
        argv = [engine, "example.com", f.name]
        got, why = ask(argv, [], limit)
        if why:
            print(f"FAIL the zone the requests are asked of: {why}")
            return 1
        done = bad = answered = 0
        while done < n and bad < 10:
            batch = [gen.next() for _ in range(min(1000, n - done))]
            got, why = ask(argv, batch, limit)
            if why:
                print(f"FAIL a batch: {why}")
                while len(batch) > 1:  # which one was it?
                    half = batch[: len(batch) // 2]
                    batch = half if ask(argv, half, limit)[1] else batch[len(batch) // 2:]
                print(f"  request {batch[0][0]}{batch[0][1].hex()}")
                return 1
            for (h, q), a in zip(batch, got):
                answered += a is not None
                why = check(h, q, a)
                if why:
                    bad += 1
                    print(f"FAIL {why}\n  request  {h}{q.hex()}\n  response {a.hex() if a else '(none)'}")
            done += len(batch)
    print(f"fuzz: {done} requests, {answered} answered, {bad} failures")
    return bad


TOKENS = ["(", ")", '"', "\\", "\\9", "\\999", "\\256", "\\000", ";", "@", ".", "..", "*", "$ORIGIN", "$TTL", "$INCLUDE x", "$",
          "IN", "CH", "A", "SOA", "NS", "CNAME", "TYPE0", "TYPE41", "TYPE65535", "TYPE65536", "TYPE99999999999999999999", "\\#", "\\# 0",
          "\\# 65535 00", "\\# 1 0", "4294967295", "4294967296", "99999999999999999999", "2147483648", "1w2d3h4m5s", "1h1", "-1",
          "::", ":::", "1::2::3", "::1.2.3.4", "1.2.3", "1.2.3.4.5", "256.1.1.1", "a" * 63, "a" * 64, "a." * 126, "a." * 128,
          "\0", "\x7f", "\xff", "\r", "\t", " ", "\n", "\n ", "RRSIG", "NSEC3", "DNAME", "=", "====", "AQID", "0g"]


def broken_zone(rng):
    t = ZONE
    for _ in range(rng.choice([1, 1, 2, 3, 8])):
        k = rng.randrange(7)
        at = rng.randrange(len(t) + 1)
        if k == 0:
            t = t[:at] + rng.choice(TOKENS) + t[at:]
        elif k == 1:
            t = t[:at] + " " + rng.choice(TOKENS) + " " + t[at:]
        elif k == 2:
            t = t[:at] + t[at + rng.randrange(1, 40):]
        elif k == 3:
            t = t[:at]
        elif k == 4:
            words = list(re.finditer(r"\S+", t))
            if words:
                w = rng.choice(words)
                t = t[: w.start()] + rng.choice(TOKENS) + t[w.end():]
        elif k == 5:
            lines = t.split("\n")
            rng.shuffle(lines)
            t = "\n".join(lines)
        else:
            lines = t.split("\n")
            t = "\n".join(lines + [rng.choice(lines) for _ in range(rng.randrange(1, 30))])
    return t.encode("latin-1")


def fuzz_zones(engine, n, rng, limit):
    bad = taken = 0
    with tempfile.TemporaryDirectory() as d:
        f = os.path.join(d, "z")
        for k in range(n):
            text = broken_zone(rng)
            with open(f, "wb") as o:
                o.write(text)
            try:
                r = subprocess.run([engine, "example.com", f], input=b"\n", capture_output=True, timeout=limit)
                err = r.stderr.decode(errors="replace")
                ok = (r.returncode == 0 and not err) or (r.returncode == 1 and re.fullmatch(re.escape(f) + r"(:[1-9]\d*)?: [^\n]+\n", err))
            except subprocess.TimeoutExpired:
                ok, err = False, "no end within the time limit"
            taken += ok and not err
            if not ok:
                bad += 1
                keep = f"{tempfile.gettempdir()}/dnsd-fuzz-{k}.zone"
                with open(keep, "wb") as o:
                    o.write(text)
                print(f"FAIL {keep}: {err[-3000:]}")
                if bad >= 10:
                    break
    print(f"fuzz: {k + 1 if n else 0} zone files, {taken} taken, {bad} failures")
    return bad


def stream(rng, gen):
    """What one client sends: its pieces, and the requests that must have an answer. `None` after them: the server
    closes there by itself."""
    out, want, ended = b"", [], False
    for _ in range(rng.choice([1, 1, 2, 5, 20])):
        _, q = gen.next()
        n = len(q)
        k = rng.random()
        if k < 0.1:
            n = rng.choice([0, 1, 11, 12, 4095, 4096, 4097, 65535, max(0, n - 1), n + 1])
        out += struct.pack("!H", n) + q
    at = 0  # what the server must make of it
    while at + 2 <= len(out) and not ended:
        n = struct.unpack("!H", out[at: at + 2])[0]
        q = out[at + 2: at + 2 + n]
        if n < 12 or n > 4096:
            ended = True
        elif len(q) == n:
            if q[2] & 0x80:
                ended = True
            else:
                want.append(q)
        at += 2 + n
    pieces = []
    while out:
        n = rng.choice([1, 2, 3, 20, 100, 1000, 100000])
        pieces.append(out[:n])
        out = out[n:]
    return pieces, want, ended


def free_port():
    """A port free for UDP and TCP, below those the system gives to clients."""
    while True:
        port = random.randrange(10000, 32000)
        try:
            with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as u, socket.socket() as t:
                u.bind(("127.0.0.1", port))
                t.bind(("127.0.0.1", port))
                return port
        except OSError:
            pass


def fuzz_tcp(server, n, rng, limit):
    gen = Requests(rng)
    with tempfile.TemporaryDirectory() as d:
        z = os.path.join(d, "z")
        with open(z, "w") as f:
            f.write(ZONE)
        port = free_port()
        err = open(os.path.join(d, "err"), "w+")
        p = subprocess.Popen([server, "--listen", "127.0.0.1", "--port", str(port), "example.com", z], stderr=err)
        for _ in range(200):
            try:
                socket.create_connection(("127.0.0.1", port), 1).close()
                break
            except OSError:
                time.sleep(0.05)
        bad = answered = 0
        for k in range(n):
            pieces, want, ended = stream(rng, gen)
            got, why = b"", None
            try:
                with socket.create_connection(("127.0.0.1", port), limit) as s:
                    s.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
                    try:
                        for b in pieces:
                            s.sendall(b)
                        s.shutdown(socket.SHUT_WR)
                    except OSError:  # it closed before the client's end
                        if not ended:
                            why = "closed too early"
                    while b := s.recv(65536):
                        got += b
            except TimeoutError:
                why = "no end within the time limit"
            except OSError as e:
                if not ended:
                    why = f"reset: {e}"
            answers = []
            while len(got) >= 2 and len(got) >= 2 + (m := struct.unpack("!H", got[:2])[0]):
                answers.append(got[2: 2 + m])
                got = got[2 + m:]
            answered += len(answers)
            if got and not ended:
                why = why or "half a response"
            if len(answers) > len(want) or (len(answers) < len(want) and not ended):
                why = why or f"{len(answers)} answers to {len(want)} requests"
            for q, a in zip(want, answers):
                why = why or check("t", q, a)
            if why or p.poll() is not None:
                bad += 1
                print(f"FAIL connection {k}: {why or 'the server ended'}\n  sent {b''.join(pieces).hex()}")
                if bad >= 10 or p.poll() is not None:
                    break
        p.terminate()
        code = p.wait(60)
        err.seek(0)
        said = err.read()
        if code != 0 or "Sanitizer" in said:
            bad += 1
            print(f"FAIL the server ended with {code}: {said[-3000:]}")
        print(f"fuzz: {n} TCP connections, {answered} answers, {bad} failures")
        return bad


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--engine", required=True)
    ap.add_argument("--server")
    ap.add_argument("--connections", type=int, default=2000)
    ap.add_argument("--requests", type=int, default=100000)
    ap.add_argument("--zones", type=int, default=2000)
    ap.add_argument("--seed", type=int, default=1)
    ap.add_argument("--limit", type=float, default=10, help="seconds one input may take")
    o = ap.parse_args()
    rng = random.Random(o.seed)
    bad = fuzz_requests(o.engine, o.requests, rng, o.limit)
    bad += fuzz_zones(o.engine, o.zones, rng, o.limit)
    if o.server:
        bad += fuzz_tcp(o.server, o.connections, rng, o.limit)
    return 1 if bad else 0


sys.exit(main())
