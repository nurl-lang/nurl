#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""tools/fuzz/libdiff.py — the standard library against other implementations
of the same thing (AGORA-1569).

One NURL program (tools/fuzz/libdiff.nu) applies library functions to
generated inputs; this script makes the inputs and knows the answers, from
Python's own library and, where they are installed, PyYAML, cbor2 and
msgpack. The program is built with AddressSanitizer and UBSan unless told
otherwise, so an input that corrupts memory is a finding too.

    python3 tools/fuzz/libdiff.py                      # seed 1, every group
    python3 tools/fuzz/libdiff.py --seed 7 --n 2000 --only toml_text,zones
    python3 tools/fuzz/libdiff.py --show 20            # findings per operation
    python3 tools/fuzz/libdiff.py --list

Exit: 0 all agree, 1 a finding, 2 setup error. The requests that went wrong are
saved under tools/fuzz/failures/, one a line as the program reads them, the
whole batch where the program itself failed or did not end in time.
--summary FILE, or FUZZ_SUMMARY, writes what tools/fuzz/report.py reads.

What it does NOT say anything about: inputs no group generates (each one's
comment says what it leaves out), the functions no operation calls, and
answers both sides get wrong alike. Where the library documents
another behaviour than Python's, the check takes the documented one, and the
place says so."""
import argparse, base64, binascii, calendar, collections, csv, datetime, decimal, heapq, io
import json, math, os, pathlib, posixpath, random, re, struct, subprocess, sys, tempfile, time
import tomllib, urllib.parse, zlib
import xml.etree.ElementTree as ET

ROOT = pathlib.Path(__file__).resolve().parents[2]
D = decimal.Decimal
decimal.setcontext(decimal.Context(prec=5000, Emax=999999, Emin=-999999))
MISSING = []


def optional(name):
    try:
        return __import__(name)
    except ImportError:
        MISSING.append(name)
        return None


yaml, cbor2, msgpack = optional("yaml"), optional("cbor2"), optional("msgpack")

GROUPS = collections.OrderedDict()


def group(f):
    GROUPS[f.__name__] = f
    return f


def raw(x):
    return x if isinstance(x, bytes) else x.encode("utf-8", "surrogateescape")


def eq(x):
    """the answer that is these bytes"""
    return "=" + raw(x).hex()


def got(answer):
    """the bytes an answer is, ValueError for one that is none"""
    if not answer.startswith("="):
        raise ValueError(answer[:40])
    return bytes.fromhex(answer[1:])


def bits(x):
    return struct.unpack("<q", struct.pack("<d", x))[0]


class Gen:
    def __init__(self, seed, n):
        self.r, self.n, self.cases = random.Random(seed), n, []

    def add(self, op, args, want, note=None):
        """`want`: the answer, or a function of it that says whether it is right.
        Arguments: bytes and str go as hex, int in decimal."""
        words = [op] + [str(a) if isinstance(a, int) else raw(a).hex() for a in args]
        self.cases.append((op, " ".join(words), want, note if note is not None else args))

    def text(self, n=None):
        r = self.r
        n = r.randrange(12) if n is None else n
        return "".join(chr(r.choice([r.randrange(32, 127), r.randrange(0xA0, 0x800), r.randrange(0x800, 0xD800),
                                     r.randrange(0xE000, 0xFFFF), r.randrange(0x10000, 0x110000)])) for _ in range(n))

    def double(self):
        r = self.r
        k = r.randrange(9)
        if k == 0: return struct.unpack("<d", struct.pack("<Q", r.getrandbits(64)))[0]
        if k == 1: return r.uniform(-1e3, 1e3)
        if k == 2: return float(r.randrange(-10**6, 10**6))
        if k == 3: return round(r.uniform(-1e4, 1e4), r.randrange(6))
        if k == 4: return r.choice([5e-324, 2.2250738585072014e-308, 2.225073858507201e-308, 1.7976931348623157e308,
                                    0.0, -0.0, 1e21, 1e22, 1e23, 9007199254740993.0, 0.1, 1 / 3, 4.35, 0.3])
        if k == 5: return r.random() * 10.0 ** r.randrange(-320, 308)
        if k == 6: return math.ldexp(1, r.randrange(-1074, 1023))
        if k == 7: return 10.0 ** r.randrange(-323, 308)
        return r.choice([1, -1]) * r.randrange(1, 2**53) * 10.0 ** r.randrange(-30, 30)


# ── numbers and text ─────────────────────────────────────────────────────
@group
def numbers(g):
    """floats and integers to text and back. Left out: `float_parse` also takes
    spaces around the number and `nan`, `inf` (documented)."""
    r = g.r
    number = re.compile(r"[+-]?(\d+(\.\d*)?|\.\d+)([eE][+-]?\d+)?$", re.A)
    odd = ["1e5", "1E5", "+1.5", "-.5", ".5", "5.", ".", "", "e5", "1e", "1e+", "0x10", "1_000", "--1",
           "00012", "1.2.3", "1,5", "-0", "1e+05", "1e00005"]

    def shortest(x):
        digits = lambda t: re.sub(r"[^0-9]", "", re.sub(r"[eE].*", "", t)).strip("0")

        def check(a):
            return a[0] == "t" and bits(float(a[1:])) == bits(x) and len(digits(a)) <= max(1, len(digits(repr(x))))
        return check

    def literal():
        k = r.randrange(7)
        if k < 2:
            x = g.double()
            return repr(x) if math.isfinite(x) else "1"
        if k == 2: return "%d.%de%d" % (r.randrange(10 ** r.randrange(1, 25)), r.randrange(10 ** r.randrange(1, 25)), r.randrange(-340, 320))
        if k == 3:
            x = g.double()
            return "%.*e" % (r.randrange(40), x if math.isfinite(x) else 1.0)
        if k == 4: return str(r.getrandbits(r.randrange(1, 300)))
        if k == 5: return "0." + "0" * r.randrange(330) + str(r.randrange(10**18))
        x = abs(g.double())  # half way between two doubles, exactly
        x = x if 0 < x < 1e300 else 1.0
        return format((D(x) + D(math.nextafter(x, math.inf))) / 2, "f")

    for _ in range(g.n):
        t = r.choice(odd) if r.random() < 0.1 else literal()
        want = "!"
        if number.match(t):
            x = float(t)
            # (too large or too small for a double is refused, documented)
            nonzero = re.search("[1-9]", re.sub("[eE].*", "", t))
            want = "!" if math.isinf(x) or (x == 0 and nonzero) else "f%d" % bits(x)
        g.add("fparse", [t], want)
        x = g.double()
        if math.isfinite(x):
            g.add("ftos", [bits(x)], shortest(x), repr(x))
            g.add("jfloat", [bits(x)], shortest(x), repr(x))
        t = r.choice([str(r.randrange(-2**63 - 3, 2**63 + 3)), str(r.choice([2**63 - 1, 2**63, -2**63, -2**63 - 1])),
                      str(r.randrange(-1000, 1000)),
                      r.choice(["", "+", "-", "+5", "- 5", "0x5", "1e3", "007", "-0", "٣", "1.0", "9" * 30, "--5", "5-"])])
        want = "#%d" % int(t) if re.fullmatch(r"[+-]?[0-9]+", t) and -2**63 <= int(t) < 2**63 else "!"
        g.add("iparse", [t], want)
        g.add("sint", [t], want)


@group
def text(g):
    """UTF-8, and the plain operations on strings"""
    r = g.r

    def damaged():
        b = bytearray(g.text().encode())
        for _ in range(r.randrange(1, 3)):
            if b and r.random() < 0.5:
                b[r.randrange(len(b))] = r.randrange(1, 256)
            else:
                b[len(b) // 2:len(b) // 2] = r.choice([b"\xc0\x80", b"\xed\xa0\x80", b"\xf4\x90\x80\x80", b"\xf8\x88\x80\x80\x80", b"\xe0\x80\x80",
                                                       b"\x80", b"\xc3", b"\xe2\x82", b"\xf0\x9f\x98", b"\xff", b"\xc1\xbf", b"\xe0\x9f\xbf"])
        return bytes(x for x in b if x)

    def valid(b):
        try:
            b.decode()
            return "T"
        except UnicodeDecodeError:
            return "F"
    few = lambda n: "".join(r.choice("ab ,x\t") for _ in range(r.randrange(n)))
    for _ in range(g.n):
        b = damaged()
        g.add("uvalid", [b], valid(b))
        u = g.text()
        i, c = r.randrange(14), r.randrange(14)
        g.add("uvalid", [u], "T")
        g.add("ulen", [u], "#%d" % len(u))
        g.add("urev", [u], eq(u[::-1]))
        g.add("usub", [u, i, c], eq(u[i:i + c]))
        s, t, w = few(16), few(3), few(3)
        g.add("trim", [s], eq(s.strip()))
        g.add("index", [s, t], "#%d" % s.find(t))
        if t:
            g.add("split", [s, t], "[" + "".join(raw(x).hex() + "," for x in s.split(t)) + "]")
            g.add("count", [s, t], "#%d" % s.count(t))
            g.add("repl", [s, t, w], eq(s.replace(t, w)))


@group
def encodings(g):
    """percent coding, base64 (and its URL form), base32, hex. b64_decode takes
    text without its padding, and passes over white space (documented)."""
    r = g.r

    def decoded(m):
        m = re.sub(rb"[ \t\n\r\f\v]", b"", m)
        body = m.rstrip(b"=")
        pad, need = len(m) - len(body), -len(body) % 4
        try:
            v = base64.b64decode(body + b"=" * need, validate=True)
        except binascii.Error:
            return "!"
        # (bits past the last byte that are not 0, and padding of another
        # length: refused or passed over)
        exact = base64.b64encode(v).rstrip(b"=") == body and pad in (0, need)
        return eq(v) if exact else (lambda a: a in ("!", eq(v)))
    for _ in range(g.n):
        t = "".join(r.choice(["%41", "%zz", "%", "%4", "a", "+", " ", "%2B", "é", "%C3%A9", "/", "?", "&", "=", "~", "%2f"]) for _ in range(r.randrange(10)))
        g.add("pdec", [t], eq(urllib.parse.unquote_to_bytes(t)))
        u = g.text()
        g.add("penc", [u], eq(urllib.parse.quote(u, safe="")))
        d = r.randbytes(r.randrange(20))
        g.add("b64e", [d], eq(base64.b64encode(d)))
        g.add("b64ue", [d], lambda a, d=d: got(a).rstrip(b"=") == base64.urlsafe_b64encode(d).rstrip(b"="), d)
        g.add("b32e", [d], eq(base64.b32encode(d)))
        g.add("b64d", [base64.b64encode(d)], eq(d))
        m = bytearray(base64.b64encode(d))
        if m:
            k = r.randrange(5)
            if k == 0: m[r.randrange(len(m))] = r.choice(b"=!*-_ \nA")
            elif k == 1: del m[r.randrange(len(m))]
            elif k == 2: m += r.choice([b"=", b"==", b"A", b"AA", b"AAA", b"\n"])
            elif k == 3: m[:0] = b"="
            else: m = m.rstrip(b"=")
            g.add("b64d", [bytes(m)], decoded(bytes(m)))
        h = d.hex()
        if h:  # (no digits at all is an error of its own, documented)
            g.add("hexd", [h.upper() if r.random() < 0.5 else h], eq(d))
            g.add("hexd", [h + r.choice(["g", "0", " "])], "!")


@group
def paths(g):
    """path_normalize, path_basename, path_extension, semver order"""
    r = g.r

    def version():
        s = ".".join(str(r.randrange(4)) for _ in range(3))
        if r.random() < 0.6: s += "-" + ".".join(r.choice(["0", "1", "2", "10", "alpha", "beta", "a", "rc1", "-", "x-y"]) for _ in range(r.randrange(1, 4)))
        return s + ("+b1" if r.random() < 0.2 else "")

    def order(s):  # semver.org §11
        core, _, pre = s.split("+")[0].partition("-")
        core = tuple(map(int, core.split(".")))
        return core, (1,) if not pre else (0, tuple((0, int(i), "") if i.isdigit() else (1, 0, i) for i in pre.split(".")))
    for _ in range(g.n):
        p = "".join(r.choice(["/", "/", "..", ".", "a", "b.c", ".h", "x.tar.gz", "//", "a."]) for _ in range(r.randrange(9)))
        if not p.startswith("//") or p.startswith("///"):  # (POSIX leaves two leading slashes to the system)
            g.add("norm", [p], eq(posixpath.normpath(p)))
        g.add("base", [p], eq(posixpath.basename(p.rstrip("/")) or p[:1]), p)  # (basename(3), but the empty path stays empty)
        last = posixpath.basename(p)  # (`..a`: no extension to Python, `a` to Go, Rust and NURL)
        g.add("ext", [p], eq(last[last.rfind(".") + 1:] if last.rfind(".") > 0 else ""), p)
        a, b = version(), version()
        x, y = order(a), order(b)
        g.add("svcmp", [a, b], "#%d" % ((x > y) - (x < y)))


@group
def big_numbers(g):
    """bigint and decimal. The rounding of a tie is not checked, nor the
    direction of dec_div's: either neighbour passes."""
    r = g.r

    def whole():
        k = r.randrange(5)
        n = r.getrandbits(r.choice([1, 8, 31, 32, 33, 63, 64, 65, 127, 128, 200, 500]))
        if k == 0: n = (1 << r.randrange(260)) + r.randrange(-2, 3)
        if k == 1: n = ((1 << r.choice([32, 64, 128])) - 1) << r.choice([0, 32, 64, 1])
        return -n if r.random() < 0.4 else n

    def quotient(a, b):  # towards zero
        q = abs(a) // abs(b)
        return q if (a < 0) == (b < 0) else -q

    def point():
        s, p = str(r.getrandbits(r.choice([1, 8, 30, 64, 100]))), r.randrange(12)
        if p: s += "." + "".join(r.choice("0123456789") for _ in range(p))
        return ("-" if r.random() < 0.4 else "") + s

    def value(want):
        def check(a):
            t = got(a).decode()
            return re.fullmatch(r"-?\d+(\.\d+)?", t) is not None and D(t) == want and not (want == 0 and t.startswith("-"))
        return check

    def near(x, places, modes):
        q = D(1).scaleb(-places)
        ok = {x.quantize(q, m) for m in modes}
        return lambda a: D(got(a).decode()) in ok
    for _ in range(g.n):
        a, b = whole(), whole()
        A = [str(a), str(b)]
        g.add("badd", A, eq(str(a + b)))
        g.add("bsub", A, eq(str(a - b)))
        g.add("bmul", A, eq(str(a * b)))
        g.add("bcmp", A, "#%d" % ((a > b) - (a < b)))
        if b:
            g.add("bdiv", A, eq(str(quotient(a, b))))
            g.add("brem", A, eq(str(a - b * quotient(a, b))))
        m, e, x = abs(whole()) or 7, r.getrandbits(r.choice([1, 5, 64, 130])), abs(a)
        if m > 1:
            g.add("bpow", [str(x), str(e), str(m)], eq(str(pow(x, e, m))))
            if x and math.gcd(x, m) == 1: g.add("binv", [str(x), str(m)], eq(str(pow(x, -1, m))))
        t = r.choice([str(a), "+" + str(abs(a)), "", "-", "0" * 5 + str(abs(a)), str(a) + "x", "1_0", "-0"])
        g.add("bparse", [t], eq(str(int(t))) if re.fullmatch(r"[+-]?[0-9]+", t) else "!")
        s, t = point(), point()
        x, y = D(s), D(t)
        g.add("dadd", [s, t], value(x + y))
        g.add("dsub", [s, t], value(x - y))
        g.add("dmul", [s, t], value(x * y))
        g.add("dcmp", [s, t], "#%d" % ((x > y) - (x < y)))
        g.add("dparse", [s], value(x))
        p = r.randrange(8)
        g.add("dround", [s, p], near(x, p, [decimal.ROUND_HALF_EVEN]))
        if y: g.add("ddiv", [s, t, p], near(x / y, p, [decimal.ROUND_HALF_EVEN, decimal.ROUND_HALF_UP, decimal.ROUND_DOWN]))


# ── time ─────────────────────────────────────────────────────────────────
@group
def dates(g):
    """years 1 to 9999. Left out: leap seconds."""
    r = g.r
    day, zero = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"], datetime.datetime(1970, 1, 1)
    wrong = ["2024-02-30T00:00:00Z", "2023-02-29T00:00:00Z", "2024-13-01T00:00:00Z", "2024-00-10T00:00:00Z", "2024-01-01T24:00:00Z",
             "2024-01-01T23:60:00Z", "2024-01-01T00:00:00+25:00", "2024-04-31T00:00:00Z", "2024-01-00T00:00:00Z", ""]
    for t in wrong: g.add("tpiso", [t], "!")
    g.add("tpiso", ["2024-02-29T00:00:00Z"], "#1709164800")
    for _ in range(g.n):
        t = r.choice([r.randrange(-2**31, 2**33), r.randrange(-62135596800, 253402300800), r.randrange(2**31),
                      86400 * r.randrange(-800000, 2900000) + r.choice([0, -1, 86399])])
        t = max(-62135596800, min(253402300799 - 86400, t))
        d = zero + datetime.timedelta(seconds=t)
        g.add("tiso", [t], eq(d.isoformat() + "Z"))
        g.add("tyday", [t], "#%d" % d.timetuple().tm_yday, t)
        if d.year < 1000: continue
        f = "%Y-%m-%d %H:%M:%S %j %y %a %A %b %B %% %I %p"
        g.add("tfmt", [f, t], eq(d.strftime(f)))
        h = "%s, %02d %s %04d %02d:%02d:%02d GMT" % (day[d.weekday()], d.day, calendar.month_abbr[d.month], d.year, d.hour, d.minute, d.second)
        g.add("thttp", [t], eq(h))
        g.add("tphttp", [h], "#%d" % t)
        g.add("tp2822", [h], "#%d" % t)
        off = r.choice([0, 60, 330, -480, -210, 840])
        l = d + datetime.timedelta(minutes=off)
        sign, hh, mm = "-" if off < 0 else "+", abs(off) // 60, abs(off) % 60
        g.add("tp2822", ["%s, %d %s %04d %02d:%02d:%02d %s%02d%02d" % (day[l.weekday()], l.day, calendar.month_abbr[l.month], l.year, l.hour, l.minute, l.second, sign, hh, mm)], "#%d" % t)
        g.add("tpiso", [l.isoformat() + ("Z" if not off else "%s%02d:%02d" % (sign, hh, mm))], "#%d" % t)


ZONES = ["EST5EDT,M3.2.0,M11.1.0", "CET-1CEST,M3.5.0,M10.5.0/3", "AEST-10AEDT,M10.1.0,M4.1.0/3", "NZST-12NZDT,M9.5.0,M4.1.0/3", "UTC0",
         "<+0330>-3:30", "IST-5:30", "<-03>3<-02>,M3.5.0/-2,M10.5.0/-1", "<-02>2<-01>,M3.5.0/-1,M10.5.0/0", "EET-2EEST,M3.4.4/50,M10.4.4/50",
         "LHST-10:30LHDT-11,M10.1.0,M4.1.0", "CST6", "PST8PDT,M3.2.0/2:00:00,M11.1.0/2", "EST5EDT4,M3.2.0,M11.1.0",
         "GMT0BST,M3.5.0/1,M10.5.0", "<+1245>-12:45<+1345>,M9.5.0/2:45,M4.1.0/3:45"]


@group
def zones(g):
    """offsets by a POSIX TZ rule, libc's answer. Left out: the `Jn` and `n`
    rules, which tz_parse refuses (documented)."""
    r = g.r
    before = os.environ.get("TZ")
    for z in ZONES:
        os.environ["TZ"] = z
        time.tzset()
        for _ in range(g.n // 8 + 1):
            near = datetime.datetime(r.randrange(1971, 2100), r.choice([3, 4, 9, 10, 11]), r.randrange(1, 31), tzinfo=datetime.timezone.utc)
            t = r.choice([r.randrange(4102444800), int(near.timestamp()) + r.randrange(86400)])
            g.add("tz", [z, t], "#%d" % time.localtime(t).tm_gmtoff)
    for z in ("EST5EDT,J60,J300", "EST5EDT,59,300/1", "EST5EDT,M3.2.0/,M11.1.0"): g.add("tz", [z, 0], "!")
    os.environ.pop("TZ")
    if before is not None: os.environ["TZ"] = before
    time.tzset()


# ── formats ──────────────────────────────────────────────────────────────
WORDS = ["", "~", "null", "true", "False", "yes", "no", "1", "-1", "1.5", "0x1f", "0o7", ".inf", "-", "- a", "a: b", "a #b", " a", "a ", "#",
         "&a", "*a", "!t", "|", ">", "%", "@", "`", "[a", "{a", "]", "a,b", "? a", ":", "a:", "---", "...", "2024-01-01", "+1", "1_000", ".5",
         "5.", "NaN", "0b1", "a\nb", "\n", "it's", '"q"', "a\\b", "TRUE", "-0", "007", "1:30", "\ta", "e", "=", "<<", "don't: 1", "5' 6\" # x"]


def tree(g, depth=0):
    """a JSON value: what YAML, CBOR and MessagePack are fed with too. Left out:
    a member's name with a zero byte, where stdlib/std/dict.nu ends it"""
    r = g.r
    word = lambda: "".join(r.choice([chr(r.randrange(32, 127)), chr(r.randrange(32, 127)), chr(r.randrange(0xA1, 0x800)), "\n", "\t", " ", ":",
                                     "#", "-", '"', "'", "\\", "😀", "\x7f", "\x01", "\x00"]) for _ in range(r.randrange(1, 8)))
    k = r.randrange(9 if depth < 4 else 6)
    if k == 0: return r.randrange(-2**63, 2**63)
    if k == 1: return r.choice([0.5, -1.25, 3.141592653589793, 123456789.125, -0.001, 1.5e300, 2.5e-8])
    if k == 2: return word()
    if k == 3: return r.choice([True, False, None])
    if k == 4: return r.randrange(-300, 300)
    if k == 5: return r.choice(WORDS)
    if k < 8: return [tree(g, depth + 1) for _ in range(r.randrange(4))]
    return {r.choice(WORDS) if r.random() < 0.4 else word().replace("\x00", ""): tree(g, depth + 1) for _ in range(r.randrange(4))}


def same(a, b):
    """equal, in the same order, and of the same type (1 is 1.0)"""
    if isinstance(a, bool) or isinstance(b, bool): return a is b
    if isinstance(a, (int, float)) and isinstance(b, (int, float)): return a == b or (a != a and b != b)
    if type(a) is not type(b): return False
    if isinstance(a, list): return len(a) == len(b) and all(map(same, a, b))
    if isinstance(a, dict): return list(a) == list(b) and all(same(a[k], b[k]) for k in a)
    return a == b


def cut_name(v):
    """does a member's name hold a zero byte?"""
    if isinstance(v, list): return any(map(cut_name, v))
    return isinstance(v, dict) and any("\x00" in k or cut_name(x) for k, x in v.items())


def is_json(v):
    return lambda a: same(json.loads(got(a)), v)


@group
def json_text(g):
    """json_parse and json_stringify, on valid text and on text with one byte
    changed. Left out: bytes that are no UTF-8 and lone surrogates, which
    become U+FFFD (documented)."""
    def constant(x): raise ValueError(x)
    for _ in range(g.n):
        v = tree(g)
        t = json.dumps(v, ensure_ascii=g.r.random() < 0.5, indent=g.r.choice([None, 1]))
        g.add("json", [t], is_json(v))
        b, i = bytearray(t.encode()), g.r.randrange(len(t.encode()))
        k = g.r.randrange(3)
        if k == 0: b[i] = g.r.choice(b'{}[],:"\\0-+.eEtfn \x01\x7f')
        elif k == 1: del b[i]
        else: b[i:i] = bytes([g.r.choice(b'{}[],:"\\01-.e ')])
        try:
            v = json.loads(b.decode(), parse_constant=constant)
        except UnicodeDecodeError:
            continue
        except ValueError:
            v = json
        if v is not json and (cut_name(v) or re.search("[\ud800-\udfff]", json.dumps(v, ensure_ascii=False))): continue
        g.add("json", [bytes(b)], "!" if v is json else is_json(v), bytes(b))


@group
def yaml_text(g):
    """yaml_parse of what PyYAML writes, and yaml_stringify read by PyYAML.
    Left out: what yaml.nu's header says it does not read (scalars over more
    than one line, `? key`, anchors, tags), and floats PyYAML itself takes for
    text (`1e+16`, YAML 1.1)."""
    for t in ("a: 1\na: 2\n", "{a: 1, b: 2, a: 3}\n", "".join("k%d: 1\n" % i for i in range(40)) + "k7: 2\n"):
        g.add("yin", [t], "!")  # (a key given twice; PyYAML takes the last one)
    # (a colon in a flow's plain text, and one after a key that said where it ends)
    for t in ("[foo:'bar] # note", '[a:"b, c:d]  # "', '{"a":\'x # y\'} # note', "{'a':\"it's\", b: c:'d} # e", "[a:b, 'c'] # d", "a: [x:'y] # z"):
        if yaml: g.add("yin", [t], is_json(yaml.safe_load(t)), t)
    for _ in range(g.n):
        v = tree(g)
        g.add("yrt", [json.dumps(v, ensure_ascii=False)], is_json(v))
        if not yaml: continue

        def read(a, v=v):
            return same(yaml.safe_load(got(a).decode()), v)
        g.add("yout", [json.dumps(v, ensure_ascii=False)], read)
        t = yaml.safe_dump(v, default_flow_style=g.r.choice([None, False, True]), allow_unicode=True, width=10**6, sort_keys=False)
        if t.endswith("\n...\n"): t = t[:-4]
        if not re.search(r"&id|\\\n|^\s*\? |[\[{, ]\? |^\s*$", t, re.M) and "\n\n" not in t:
            if same(yaml.safe_load(t), v): g.add("yin", [t], is_json(v))


@group
def toml_text(g):
    """toml_parse against tomllib: what it accepts must be valid TOML and mean
    the same; what it refuses may be TOML that toml.nu's header leaves out
    (dates, multi-line and literal strings, hexadecimal, dotted keys)."""
    r = g.r
    key = lambda: r.choice(["a", "b-c", "d_1", "1", '"q k"', "x", '"\\u00e9"', '""', "'l.t'"])

    def value(depth=0):
        k = r.randrange(11 if depth < 3 else 8)
        if k == 0: return r.choice(["0", "+5", "-17", "1_000", "0xdead", str(r.randrange(-2**63, 2**63)), "9223372036854775807", "-9223372036854775808"])
        if k == 1: return r.choice(["1.0", "-0.5", "6.626e-34", "1e06", "5e+22", "224_617.445_991", "-2E-2", "inf", "+0.0", "3.14"])
        if k == 2: return r.choice(["true", "false"])
        if k == 3: return "'" + "".join(r.choice('ab"\\ #é') for _ in range(r.randrange(5))) + "'"
        if k < 7: return json.dumps(g.text(r.randrange(6)) + r.choice(["", "\n", '"', "\\", "\x01", "\x00", "#"]), ensure_ascii=False)
        if k == 7: return str(r.randrange(100))
        if k == 8: return "{" + ", ".join("%s = %s" % (n, value(depth + 1)) for n in r.sample(["a", "b", '"c d"', "g", "g"], r.randrange(4))) + "}"
        return "[" + r.choice(["", " ", "\n  ", "# c\n"]) + r.choice([", ", ",\n", "  ,  "]).join(value(depth + 1) for _ in range(r.randrange(4))) + r.choice(["", "\n", " "]) + "]"

    def document():
        lines = []
        for _ in range(r.randrange(1, 9)):
            k = r.randrange(8)
            if k < 4: lines.append(r.choice(["", "  "]) + key() + r.choice([" = ", "=", " =\t"]) + value() + r.choice(["", " # c", "  "]))
            elif k < 6: lines.append("[" + r.choice([".", " . "]).join(key() for _ in range(r.choice([1, 1, 2, 3]))) + "]")
            elif k == 6: lines.append("[[" + ".".join(key() for _ in range(r.choice([1, 1, 2]))) + "]]")
            else: lines.append(r.choice(["", "# comment", "   "]))
        return r.choice(["\n", "\n", "\r\n"]).join(lines) + r.choice(["", "\n"])

    def read(t):
        try:
            return tomllib.loads(t)
        except (tomllib.TOMLDecodeError, RecursionError):
            return None

    def unordered(v):
        if isinstance(v, dict): return {k: unordered(v[k]) for k in sorted(v)}
        return [unordered(x) for x in v] if isinstance(v, list) else v

    def too_big(v):  # (an integer of more than 64 bits is an error to TOML; tomllib takes it)
        if isinstance(v, dict): return any(map(too_big, v.values()))
        return any(map(too_big, v)) if isinstance(v, list) else isinstance(v, int) and not -2**63 <= v < 2**63

    def left_out(t):  # what toml.nu's header says it does not read
        bare = re.sub(r'"(?:[^"\\\n]|\\.)*"|#[^\n]*', lambda m: '"' if m[0][0] == '"' else "", t)
        for m in re.finditer(r"([\d_]+(?:\.[\d_]+)?)[eE][+-]?\d+", bare):  # (a number no double holds: float_parse, documented)
            x = float(m[0].replace("_", ""))
            if math.isinf(x) or x == 0 and re.search("[1-9]", m[1]): return True
        return '"""' in t or re.search(r"""(?mx) ' | \b0[xob] | \b(?:inf|nan)\b | \d{4}-\d\d-\d\d | \d\d:\d\d
            | (?:^|[{,]) \s* ["\w-]+ \s* (?:\.\s*["\w-]+\s*)+ = """, bare)
    late_comma = re.compile(r"""("(?:[^"\\\n]|\\.)*"|'[^'\n]*'|\#[^\n]*)|,(\s*)(?=\})""")
    for _ in range(g.n * 3):
        t = document()
        if t and r.random() < 0.35:
            i = r.randrange(len(t))
            t = t[:i] + r.choice(["", '"', "'", "=", "[", "]", ".", ",", "\n", "#", "_", "0", "-", "{", "}", "\\"]) + t[i + r.randrange(2):]
        if re.search("\r(?!\n)", t): continue  # (a lone CR is white space to toml.nu)
        want = read(t)
        if want is None: want = read(late_comma.sub(lambda m: m[1] or m[2] or "", t))  # (`{a = 1,}` is TOML 1.1)

        def check(a, want=want, t=t):
            if want is None: return a == "!"
            if a == "!": return bool(left_out(t)) or too_big(want)
            return same(unordered(read(got(a).decode())), unordered(want))
        g.add("toml", [t], check)


@group
def xml_text(g):
    """xml_parse then xml_stringify, read by ElementTree. White space alone
    between elements is dropped (documented). Left out: name spaces,
    entities of a DTD, encodings other than UTF-8."""
    r = g.r
    clean = lambda t: re.sub("[\x00-\x08\x0b-\x1f]", "", t)
    word = lambda: clean("".join(r.choice(list(" <>&'\";ab\n\té😀]")) for _ in range(r.randrange(7))))

    def element(depth=0):
        e = ET.Element(r.choice(["a", "b", "c-d", "e_1", "f.g"]))
        for k in r.sample(["x", "y", "z-1"], r.randrange(3)): e.set(k, re.sub("[\n\t]", "", word()))
        e.text = word() or None
        for _ in range(r.randrange(3) if depth < 3 else 0):
            c = element(depth + 1)
            c.tail = word() or None
            e.append(c)
        return e
    text_of = lambda t: "" if not t or not t.strip(" \t\r\n") else t

    def alike(a, b):
        return (a.tag, a.attrib, text_of(a.text), text_of(a.tail), len(a)) == (b.tag, b.attrib, text_of(b.text), text_of(b.tail), len(b)) and all(map(alike, a, b))
    for _ in range(g.n):
        t = ET.tostring(element(), encoding="unicode")
        g.add("xml", [t], lambda a, want=ET.fromstring(t): alike(ET.fromstring(got(a).decode()), want))


@group
def binary_forms(g):
    """CBOR and MessagePack of JSON's values. Left out: byte strings, tags,
    map keys that are no text, lengths not known in advance."""
    for _ in range(g.n):
        v = tree(g)
        t = json.dumps(v, ensure_ascii=False)
        if cbor2:
            g.add("cenc", [t], lambda a, v=v: same(cbor2.loads(got(a)), v))
            g.add("cdec", [cbor2.dumps(v)], is_json(v), v)
        if msgpack:
            g.add("menc", [t], lambda a, v=v: same(msgpack.unpackb(got(a), strict_map_key=False), v))
            g.add("mdec", [msgpack.packb(v)], is_json(v), v)


@group
def compressed(g):
    """deflate and inflate against zlib; zstd only against itself"""
    r = g.r
    for _ in range(g.n // 3 + 1):
        d = r.choice([r.randbytes(r.randrange(3000)), bytes(r.choice(b"abc ") for _ in range(r.randrange(5000))), b"a" * r.randrange(70000), b"",
                      b"hello world, " * r.randrange(1, 900)])
        size = "%d bytes" % len(d)
        g.add("defl", [d], lambda a, d=d: zlib.decompress(got(a), -15) == d, size)
        g.add("crc", [d], "#%d" % zlib.crc32(d), size)
        g.add("adler", [d], "#%d" % zlib.adler32(d), size)
        c = zlib.compressobj(r.randrange(10), zlib.DEFLATED, -r.randrange(9, 16), r.randrange(1, 10), r.randrange(5))
        z = c.compress(d[:len(d) // 2]) + c.flush(r.choice([zlib.Z_SYNC_FLUSH, zlib.Z_FULL_FLUSH, zlib.Z_NO_FLUSH])) + c.compress(d[len(d) // 2:]) + c.flush()
        g.add("infl", [z], eq(d), size)
        g.add("zrt", [d, r.randrange(1, 10)], "T", size)


@group
def csv_text(g):
    """the row reader and the table reader. Left out: text after a closing
    quote, and a quote never closed."""
    r = g.r
    cell = lambda: "".join(r.choice(["a", "b", ",", '"', "\n", "\r\n", " ", "é", ""]) for _ in range(r.randrange(4)))
    # (RFC 4180, no more quotes than it takes; a blank line is no row)
    quoted = lambda c, lone: '"%s"' % c.replace('"', '""') if re.search('[,"\r\n]', c) or lone and not c else c
    show = lambda rows: "".join("[" + "".join(raw(c).hex() + "," for c in row) + "]" for row in rows)
    for _ in range(g.n):
        width = r.randrange(1, 5)
        for op in ("csv", "ctab"):
            # (a table's rows are as wide as its header; the reader's need not be)
            rows = [[cell() for _ in range(width if op == "ctab" else r.randrange(1, 5))] for _ in range(r.randrange(1, 6))]
            for _ in range(r.choice([0, 0, 1, 3])): rows.insert(r.randrange(len(rows) + 1), [])  # (a blank line)
            f = io.StringIO(newline="")
            end = r.choice(["\n", "\r\n"])
            csv.writer(f, quoting=r.choice([csv.QUOTE_MINIMAL, csv.QUOTE_ALL]), lineterminator=end).writerows(rows)
            t = f.getvalue()
            if r.random() < 0.4: t = t[:-len(end)]
            read = [row for row in csv.reader(io.StringIO(t, newline="")) if row]
            g.add(op, [t], show(read))
            text = "".join(",".join(quoted(c, len(row) == 1) for c in row) + "\n" for row in read)
            assert list(csv.reader(io.StringIO(text, newline=""))) == read
            g.add("cout", [t], eq(text), t)
            # (its first column alone; a second column of that name is not the first)
            if op == "ctab" and read: g.add("csel", [t], show([row[0]] for row in read))


@group
def patterns(g):
    """regex_find in regex.nu's documented grammar, leftmost longest: the
    longest of re's matches at the first place that has one"""
    r = g.r

    def pattern(d=0):
        k = r.randrange(12 if d < 3 else 5)
        if k < 4: return r.choice("abc")
        if k == 4: return r.choice([".", "[ab]", "[^a]", "[a-c]", "\\d", "\\w", "\\s", "[0-9b]"])
        if k == 5: return pattern(d + 1) + pattern(d + 1)
        if k == 6: return "(" + pattern(d + 1) + "|" + pattern(d + 1) + ")"
        if k == 7: return "(" + pattern(d + 1) + ")" + r.choice(["*", "+", "?"])
        if k == 8: return r.choice("abc") + r.choice(["*", "+", "?"])
        if k == 9: return r.choice(["^", "", ""]) + pattern(d + 1) + r.choice(["$", "", ""])
        return pattern(d + 1) + pattern(d + 1) + pattern(d + 1)
    for p in ("c{2}", "\\bc", "a{1,3}", "a{,3}", "a{2,}", "(a", "a)", "[a", "*a", "\\1"): g.add("re", [p, "cc"], "!")
    for _ in range(g.n * 2):
        p, t = pattern(), "".join(r.choice("abc1 ") for _ in range(r.randrange(9)))
        q, want = p.replace("$", "\\Z"), "none"
        for i in range(len(t) + 1):
            ends = [e for e in range(len(t), i - 1, -1) if re.compile("(?:%s)(?=%s\\Z)" % (q, re.escape(t[e:])), re.A).match(t, i)]
            if ends:
                want = "m%d,%d" % (i, ends[0])
                break
        g.add("re", [p, t], want)


# ── containers ───────────────────────────────────────────────────────────
@group
def containers(g):
    """sort_by, the hash map, the B-tree, the ordered map, the heap and the
    deque with integers: sequences of up to 500 operations"""
    r = g.r
    show = lambda x: "-" if x is None else str(x)
    line = lambda xs: "".join(show(x) + " " for x in xs)
    for _ in range(g.n):
        v = [r.randrange(-5, 6) for _ in range(r.choice([0, 1, 2, 3, 10, 33, 200]))]

        def is_sorted(a, v=v):  # (not a stable sort, documented)
            pairs = [tuple(map(int, p.split(":"))) for p in a.split()]
            return [p[0] for p in pairs] == sorted(v) and sorted(p[1] for p in pairs) == list(range(1, len(v) + 1)) and all(v[at - 1] == k for k, at in pairs)
        g.add("sort", v, is_sorted, v)
        for op in ("hmap", "bmap", "omap"):
            d, args, want, span = {}, [], [], r.choice([5, 40, 1000])
            for _ in range(r.choice([5, 40, 400])):
                c = r.choice([0, 0, 0, 1, 1, 2, 3] + ([4] if op != "hmap" else []))
                k, x = r.randrange(-span, span), r.randrange(1000)
                args += [c, k, x]
                if c == 0: want.append(d.get(k)); d[k] = x
                elif c == 1: want.append(d.pop(k, None))
                elif c == 2: want.append(d.get(k))
                elif c == 3: want.append(len(d))
                else:
                    q = sorted(d)
                    want += [q[k] if 0 <= k < len(q) else None, q[0] if q else None, q[-1] if q else None]
            g.add(op, args, line(want), "%d operations" % (len(args) // 3))
        heap, words, want = [], ["heap"], []
        for _ in range(r.choice([5, 50, 500])):
            if r.random() < 0.45: words.append("p"); want.append(heapq.heappop(heap) if heap else None)
            else:
                x = r.randrange(-50, 50)
                words.append(str(x))
                heapq.heappush(heap, x)
        g.cases.append(("heap", " ".join(words), line(want), "%d operations" % (len(words) - 1)))
        d, args, want = collections.deque(), [], []
        for _ in range(r.choice([5, 50, 500])):
            c, x = r.randrange(6), r.randrange(60)
            args += [c, x]
            if c == 0: d.append(x)
            elif c == 1: d.appendleft(x)
            elif c == 2: want.append(d.popleft() if d else None)
            elif c == 3: want.append(d.pop() if d else None)
            elif c == 4: want.append(d[x] if x < len(d) else None)
            else: want.append(len(d))
        g.add("deque", args, line(want), "%d operations" % (len(args) // 2))


def build(out, sanitize):
    env = dict(os.environ, NURL_SAN="1") if sanitize else dict(os.environ)
    p = subprocess.run([str(ROOT / "nurl.sh"), str(ROOT / "tools/fuzz/libdiff.nu"), out], capture_output=True, text=True, env=env, cwd=ROOT)
    if p.returncode or not os.path.exists(out):
        print("libdiff: tools/fuzz/libdiff.nu does not build\n" + (p.stdout + p.stderr)[-3000:], file=sys.stderr)
        sys.exit(2)


def run(program, name, cases, limit):
    """findings as (operation, note, answer, its requests), how many answers were compared, and how many of them agreed"""
    env = {"PATH": os.environ.get("PATH", ""), "LSAN_OPTIONS": "use_stacks=0:use_registers=0"}
    text_in = "".join(line + "\n" for _, line, _, _ in cases)
    found = []
    try:
        p = subprocess.run([program], input=text_in.encode(), capture_output=True, env=env, timeout=limit)
        out, code, err = p.stdout, p.returncode, p.stderr
    except subprocess.TimeoutExpired as e:
        # (what it answered until then is compared, but for a line it had not finished)
        out, code, err = (e.stdout or b"")[:(e.stdout or b"").rfind(b"\n") + 1], 0, b""
        cases = cases[:out.count(b"\n")]
        found.append((name, "the program did not end within %d s" % limit, "%d answers to %d cases" % (len(cases), text_in.count("\n")), text_in))
    answers = out.decode(errors="replace").split("\n")
    if len(answers) != len(cases) + 1 and not (code or err):
        found.append((name, "the program ended without a word", "%d answers to %d cases" % (len(answers) - 1, len(cases)), text_in))
    if code or err:
        # (it ended at the case whose answer is the first one missing, or after
        # the last; every answer it finished is compared all the same)
        at = min(len(answers) - 1, len(cases) - 1)
        found.append((name, "the program ended with %d, near: %s" % (code, cases[at][1][:300]), err.decode(errors="replace")[:1500], text_in))
        cases = cases[:len(answers) - 1]
    agreed = compared = 0
    for (op, request, want, note), a in zip(cases, answers[:-1]):
        compared += 1
        try:
            ok = a == want if isinstance(want, str) else want(a)
        except Exception as e:  # the answer is not of the form a check reads
            ok, a = False, "%s  (%s: %s)" % (a[:200], type(e).__name__, str(e)[:80])
        if ok: agreed += 1
        else: found.append((op, note, a, request + "\n"))
    return found, compared, agreed


def readable(a):
    try:
        return repr(got(a).decode())
    except ValueError:
        return a


def main():
    ap = argparse.ArgumentParser(description="the standard library against other implementations")
    ap.add_argument("--seed", type=int, default=1)
    ap.add_argument("--n", type=int, default=200, help="rounds per group")
    ap.add_argument("--only", default="", help="groups, by commas")
    ap.add_argument("--show", type=int, default=5, help="findings shown per operation, shortest first")
    ap.add_argument("--program", help="a built libdiff.nu, not built here")
    ap.add_argument("--no-sanitize", action="store_true")
    ap.add_argument("--summary", default=os.environ.get("FUZZ_SUMMARY"), help="write the counts here, as JSON")
    ap.add_argument("--timeout", type=int, default=300, help="seconds a group's program may take")
    ap.add_argument("--out", default=str(ROOT / "tools/fuzz/failures"), help="where the requests that went wrong are saved")
    ap.add_argument("--list", action="store_true", help="the groups")
    a = ap.parse_args()
    if a.list:
        for name, f in GROUPS.items(): print("%-13s %s" % (name, " ".join(f.__doc__.split())))
        return 0
    names = [n for n in a.only.split(",") if n] or list(GROUPS)
    for n in names:
        if n not in GROUPS: ap.error("no group %r (--list)" % n)
    counts, findings, answered, passed = {}, [], 0, 0
    with tempfile.TemporaryDirectory() as tmp:
        program = a.program or os.path.join(tmp, "libdiff")
        if not a.program: build(program, not a.no_sanitize)
        for name in names:
            g = Gen("%d/%s" % (a.seed, name), a.n)
            GROUPS[name](g)
            found, done, agreed = run(program, name, g.cases, a.timeout)
            passed += agreed
            wrong = collections.OrderedDict()
            for op, _, _, requests in found: wrong.setdefault(op, []).append(requests)
            for op, requests in wrong.items():
                saved = pathlib.Path(a.out) / ("libdiff_s%d_%s_%s.txt" % (a.seed, name, re.sub(r"\W", "_", op)))
                try:
                    saved.parent.mkdir(parents=True, exist_ok=True)
                    saved.write_text("".join(requests))
                    print("%-13s saved %s" % ("", saved))
                except OSError as e:  # the findings are told all the same
                    print("libdiff: %s is not saved: %s" % (saved, e), file=sys.stderr)
            answered += done
            counts[name] = len(g.cases)
            findings += found
            print("%-13s %7d cases  %s" % (name, len(g.cases), "%d WRONG" % len(found) if found else "ok"), flush=True)
    by_op = collections.OrderedDict()
    for op, note, answer, _ in findings: by_op.setdefault(op, []).append((note, answer))
    for op, xs in by_op.items():
        xs.sort(key=lambda x: len(str(x[0])))
        print("\n%s: %d" % (op, len(xs)))
        for note, answer in xs[:a.show]: print("  %s\n    got %s" % (str(note)[:400], readable(answer)[:1500]))
    if MISSING: print("not installed, so not compared with: " + ", ".join(MISSING))
    print("libdiff: seed %d, %d cases, %d finding(s)" % (a.seed, sum(counts.values()), len(findings)))
    if a.summary:
        pathlib.Path(a.summary).parent.mkdir(parents=True, exist_ok=True)
        pathlib.Path(a.summary).write_text(json.dumps({
            "family": "library-differential", "seed_start": a.seed, "seed_count": 1, "size": a.n, "cases": sum(counts.values()), "executions": answered,
            "pass": passed, "findings": len(findings), "san_runs": 0 if a.no_sanitize or a.program else answered, "groups": counts, "missing": MISSING}, indent=2))
    return 1 if findings else 0


if __name__ == "__main__":
    sys.exit(main())
