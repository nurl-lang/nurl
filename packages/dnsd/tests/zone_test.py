#!/usr/bin/env python3
"""zone_test.py ENGINE: zone files, which are taken and what is read from
them. ENGINE is src/engine.nu built. Needs nothing but Python.

Every record's data is asked for and held, byte for byte, to what its RFC
says; every zone the engine must refuse, to the line and the reason."""
import os
import struct
import subprocess
import sys
import tempfile
import time

AA_NOERROR, SERVFAIL, REFUSED = 0x8400, 0x8002, 0x8005
A, NS, CNAME, SOA, PTR, MX, TXT, AAAA, SRV, NAPTR, DS, SSHFP, DNSKEY, TLSA, OPENPGPKEY, CAA = (
    1, 2, 5, 6, 12, 15, 16, 28, 33, 35, 43, 44, 48, 52, 61, 257)


def wire(text):
    return b"".join(bytes([len(l)]) + l.encode() for l in text.split(".") if l) + b"\0"


def request(name, t):
    return struct.pack("!6H", 7, 0, 1, 0, 0, 0) + (name if isinstance(name, bytes) else wire(name)) + struct.pack("!2H", t, 1)


def run(engine, zones, requests=()):
    """The engine over `zones`, pairs of a name and a file's text: its exit code, its errors, its responses."""
    with tempfile.TemporaryDirectory() as d:
        argv = [engine]
        for k, (name, text) in enumerate(zones):
            f = os.path.join(d, f"z{k}")
            with open(f, "wb") as o:
                o.write(text if isinstance(text, bytes) else text.encode("latin-1"))
            argv += [name, f]
        inp = "".join(h + q.hex() + "\n" for h, q in requests) + "\n"
        r = subprocess.run(argv, input=inp.encode(), capture_output=True, timeout=60)
        return r.returncode, r.stderr.decode().replace(d + "/", ""), [bytes.fromhex(l) for l in r.stdout.decode().split("\n")[:-1]]


bad = 0


def hold(what, got, want):
    global bad
    if got == want:
        print(f"ok   {what}")
    else:
        bad += 1
        print(f"FAIL {what}\n  got  {got}\n  want {want}")


HEAD = """$ORIGIN example.com.
$TTL 3600
@ IN SOA ns.example.net. admin.example.org. 1 2 3 4 5
@ IN NS ns.example.net.
"""

# --- what is read: owner, type, the rest of the line, TTL, data. The names in
# the data share nothing with the question, so none of them is compressed.
ns = wire("ns.example.net")
RECORDS = [
    ("w1", A, "A 192.0.2.1", 3600, bytes([192, 0, 2, 1])),
    ("w2", A, "60 IN A 255.255.255.255", 60, b"\xff" * 4),
    ("w3", A, "IN 1h30m A 0.0.0.0", 5400, bytes(4)),
    ("w4", A, "1w2d3h4m5s A 1.2.3.4", 788645, bytes([1, 2, 3, 4])),
    ("w5", A, "2147483647 a 1.2.3.4", 2147483647, bytes([1, 2, 3, 4])),
    ("w6", AAAA, "AAAA 2001:db8::1", 3600, bytes.fromhex("20010db8000000000000000000000001")),
    ("w7", AAAA, "AAAA ::", 3600, bytes(16)),
    ("w8", AAAA, "AAAA 1::", 3600, b"\0\1" + bytes(14)),
    ("w9", AAAA, "AAAA 1:2:3:4:5:6:7:FfFf", 3600, bytes.fromhex("0001000200030004000500060007ffff")),
    ("w10", AAAA, "AAAA ::ffff:192.0.2.1", 3600, bytes.fromhex("00000000000000000000ffffc0000201")),
    ("w11", NS, "CNAME ns.example.net.", None, None),
    ("w12", CNAME, "CNAME ns.example.net.", 3600, ns),
    ("w13", PTR, "PTR ns.example.net.", 3600, ns),
    ("w14", MX, "MX 65535 ns.example.net.", 3600, b"\xff\xff" + ns),
    ("w15", MX, "MX 0 .", 3600, b"\0\0\0"),
    ("w16", TXT, "TXT one", 3600, b"\3one"),
    ("w17", TXT, 'TXT "one two" three ""', 3600, b"\7one two\5three\0"),
    ("w18", TXT, 'TXT "\\"\\\\ \\; ; ( \\065\\000\\255"', 3600, b"\x0c\"\\ ; ; ( A\0\xff"),
    ("w19", TXT, 'TXT ( "over" ; a remark (\n   "lines"\n )', 3600, b"\4over\5lines"),
    ("w20", TXT, 'TXT "a\nb"', 3600, b"\3a\nb"),
    ("w21", TXT, 'TXT "' + "x" * 255 + '"', 3600, b"\xff" + b"x" * 255),
    ("_sip._tcp", SRV, "SRV 1 2 5060 ns.example.net.", 3600, struct.pack("!3H", 1, 2, 5060) + ns),
    ("w22", CAA, 'CAA 128 issue "ca.example.net; a=b"', 3600, b"\x80\5issueca.example.net; a=b"),
    ("w45", CAA, 'CAA 0 abcdefghijklmnop0 ""', 3600, b"\0\x11abcdefghijklmnop0"),
    ("w23", CAA, 'CAA 0 iodef ""', 3600, b"\0\5iodef"),
    ("w24", NAPTR, 'NAPTR 100 50 "s" "http+I2L" "" _http._tcp.example.net.', 3600,
     struct.pack("!2H", 100, 50) + b"\1s\x08http+I2L\0" + wire("_http._tcp.example.net")),
    ("w25", DS, "DS 60485 5 1 2BB183AF5F22588179A53B0A 98631FAD1A292118", 3600,
     struct.pack("!H2B", 60485, 5, 1) + bytes.fromhex("2BB183AF5F22588179A53B0A98631FAD1A292118")),
    ("w26", SSHFP, "SSHFP 2 1 123456789abcdef67890123456789abcdef67890", 3600,
     b"\2\1" + bytes.fromhex("123456789abcdef67890123456789abcdef67890")),
    ("w27", TLSA, "TLSA 3 1 1 d2abde24 0d7cd3ee", 3600, b"\3\1\1" + bytes.fromhex("d2abde240d7cd3ee")),
    ("w28", DNSKEY, "DNSKEY 256 3 5 AQID BA==", 3600, struct.pack("!H2B", 256, 3, 5) + b"\1\2\3\4"),
    ("w29", OPENPGPKEY, "OPENPGPKEY AQIDBAU=", 3600, b"\1\2\3\4\5"),
    ("w36", 13, "HINFO PDP-11 UNIX", 3600, b"\6PDP-11\4UNIX"),
    ("w37", 17, "RP ns.example.net. .", 3600, ns + b"\0"),
    ("w38", 18, "AFSDB 1 ns.example.net.", 3600, b"\0\1" + ns),
    ("w39", 36, "KX 2 ns.example.net.", 3600, b"\0\2" + ns),
    ("w40", 53, "SMIMEA 3 0 0 ff", 3600, b"\3\0\0\xff"),
    ("w41", 59, "CDS 0 0 0 00", 3600, bytes(5)),
    ("w42", 60, "CDNSKEY 0 3 0 AA==", 3600, b"\0\0\3\0\0"),
    ("w43", 99, "SPF v=spf1", 3600, b"\6v=spf1"),
    ("w44", 256, 'URI 10 1 "ftp://ftp.example.com/public"', 3600, struct.pack("!2H", 10, 1) + b"ftp://ftp.example.com/public"),
    ("w30", 65280, "TYPE65280 \\# 4 0102 0304", 3600, b"\1\2\3\4"),
    ("w31", 65280, "TYPE65280 \\# 0", 3600, b""),
    ("w32", A, "TYPE1 \\# 4 C0000201", 3600, bytes([192, 0, 2, 1])),
    ("w33", MX, "MX \\# 10 000a 026e73036e6574 00", 3600, b"\0\x0a\2ns\3net\0"),
    ("w34", 9999, "TYPE9999 \\# 1 ff", 3600, b"\xff"),
    ("w35.deep.er", A, "A 1.2.3.4", 3600, bytes([1, 2, 3, 4])),
]


def answer(name, t, ttl, datas):
    q = name if isinstance(name, bytes) else wire(name)
    return (struct.pack("!6H", 7, AA_NOERROR, 1, len(datas), 0, 0) + q + struct.pack("!2H", t, 1)
            + b"".join(b"\xc0\x0c" + struct.pack("!2HIH", t, 1, ttl, len(d)) + d for d in datas))


def error(rcode, name, t):
    return struct.pack("!6H", 7, rcode, 1, 0, 0, 0) + wire(name) + struct.pack("!2H", t, 1)


def records(engine):
    zone = HEAD + "".join(f"{o} {text}\n" for o, _, text, _, _ in RECORDS)
    code, err, got = run(engine, [("example.com", zone)], [("t", request(o + ".example.com", t)) for o, t, *_ in RECORDS])
    hold("a zone with every form of data is taken", (code, err, len(got)), (0, "", len(RECORDS)))
    for (o, t, text, ttl, data), a in zip(RECORDS, got):
        want = error(SERVFAIL, o + ".example.com", t) if data is None else answer(o + ".example.com", t, ttl, [data])
        hold(f"{o} type {t}: {text[:60]!r}", a.hex(), want.hex())


# --- names, sets and how they are written
NAMES = r"""
$ORIGIN example.com.
$TTL 10
@       SOA ns admin 1 2 3 4 5
        NS  ns
        MX  10 mail.a
        MX  20 mail.b
set     A   192.0.2.1
SET     A   192.0.2.2
set     A   192.0.2.1 ; the same record again
        AAAA 2001:db8::1
odd\.dot\032\000 A 192.0.2.3
$ORIGIN sub.example.com.
rel     CNAME other
abs     CNAME other.example.com.
top     CNAME @
$ORIGIN deeper
rel     CNAME other
$TTL 20
late    A 192.0.2.4
long    TXT "%s"
cut.example.com. NS ns
below.cut.example.com. A 192.0.2.5
""" % '" "'.join(["y" * 255] * 5)


def names(engine):
    q = [
        ("a set: each record once, its owner in the case it was asked in", "SeT.example.com", A,
         answer("SeT.example.com", A, 10, [bytes([192, 0, 2, 1]), bytes([192, 0, 2, 2])])),
        ("an entry with no name has the last one's", "set.example.com", AAAA,
         answer("set.example.com", AAAA, 10, [bytes.fromhex("20010db8000000000000000000000001")])),
        ("a name with a dot, a space and a zero in a label", b"\x09odd.dot \0" + wire("example.com"), A,
         answer(b"\x09odd.dot \0" + wire("example.com"), A, 10, [bytes([192, 0, 2, 3])])),
        ("a name of dots only looks like it", "odd.dot.example.com", A, error(SERVFAIL, "odd.dot.example.com", A)),
        ("a relative name", "rel.sub.example.com", CNAME, answer("rel.sub.example.com", CNAME, 10, [b"\5other\xc0\x10"])),
        ("an absolute name", "abs.sub.example.com", CNAME, answer("abs.sub.example.com", CNAME, 10, [b"\5other\xc0\x14"])),
        ("@", "top.sub.example.com", CNAME, answer("top.sub.example.com", CNAME, 10, [b"\xc0\x10"])),
        ("$ORIGIN with a relative name", "rel.deeper.sub.example.com", CNAME,
         answer("rel.deeper.sub.example.com", CNAME, 10, [b"\5other\xc0\x10"])),
        ("$TTL holds from where it is", "late.deeper.sub.example.com", A,
         answer("late.deeper.sub.example.com", A, 20, [bytes([192, 0, 2, 4])])),
        ("names in the data are compressed, also to one another", "example.com", MX,
         answer("example.com", MX, 10, [b"\0\x0a\4mail\1a\xc0\x0c", b"\0\x14\4mail\1b\xc0\x0c"])),
        ("the SOA record", "example.com", SOA,
         answer("example.com", SOA, 10, [b"\2ns\xc0\x0c\5admin\xc0\x0c" + struct.pack("!5I", 1, 2, 3, 4, 5)])),
        ("a type the name does not have", "set.example.com", MX, error(SERVFAIL, "set.example.com", MX)),
        ("a name the zone does not have", "no.example.com", A, error(SERVFAIL, "no.example.com", A)),
        ("a name that exists only as part of others", "sub.example.com", A, error(SERVFAIL, "sub.example.com", A)),
        ("NS records of a zone cut are not this zone's to answer", "cut.example.com", NS, error(SERVFAIL, "cut.example.com", NS)),
        ("nor is what is below it", "below.cut.example.com", A, error(SERVFAIL, "below.cut.example.com", A)),
        ("a name above the zone", "com", SOA, error(REFUSED, "com", SOA)),
        ("a name beside the zone", "badexample.com", A, error(REFUSED, "badexample.com", A)),
    ]
    code, err, got = run(engine, [("example.com.", NAMES)], [("t", request(n, t)) for _, n, t, _ in q])
    hold("the zone of names is taken", (code, err, len(got)), (0, "", len(q)))
    for (what, _, _, want), a in zip(q, got):
        hold(what, a.hex(), want.hex())
    # over UDP an answer that does not fit is cut to its question, with TC
    n, t = "long.deeper.sub.example.com", TXT
    opt = b"\0" + struct.pack("!2HIH", 41, 1232, 0, 0)
    big = request(n, t)
    code, err, got = run(engine, [("example.com", NAMES)], [("u", big), ("t", big), ("u", big[:10] + b"\0\1" + big[12:] + opt)])
    hold("larger than UDP takes: TC", got[0].hex(), error(0x8600, n, t).hex())
    hold("whole over TCP", got[1].hex(), answer(n, t, 20, [(b"\xff" + b"y" * 255) * 5]).hex())
    hold("larger than 1232 with EDNS: TC and an OPT record", got[2].hex(),
         (error(0x8600, n, t)[:10] + b"\0\1" + error(0x8600, n, t)[12:] + opt).hex())


# --- sets: what is the same record, how many there may be
def sets(engine):
    net = lambda t: wire(t + ".example.net")
    zone = HEAD + """
s SRV 1 2 3 a.example.net.
s SRV 1 2 3 A.Example.NET.
s SRV 1 2 3 b.example.net.
n NAPTR 1 2 "u" "x" "!a!b!" .
n NAPTR 1 2 "u" "x" "!A!b!" .
n NAPTR 1 2 "u" "x" "!a!b!" .
r RP a.example.net. b.example.net.
r RP A.example.net. B.example.net.
g TYPE33 \\# 21 0001 0002 0003 0141 076578616d706c65 036e6574 00
g SRV 1 2 3 a.example.net.
o TYPE999 \\# 1 41
o TYPE999 \\# 1 61
"""
    naptr = lambda x: struct.pack("!2H", 1, 2) + b"\1u\1x\5" + x + b"\0"
    q = [("names in the data are the same in either case, the first stays", "s", SRV,
          [struct.pack("!3H", 1, 2, 3) + net("a"), struct.pack("!3H", 1, 2, 3) + net("b")]),
         ("text beside a name is not", "n", NAPTR, [naptr(b"!a!b!"), naptr(b"!A!b!")]),
         ("two names", "r", 17, [net("a") + net("b")]),
         ("a record in either form", "g", SRV, [struct.pack("!3H", 1, 2, 3) + wire("A.example.net")]),
         ("data of an unknown type is bytes", "o", 999, [b"A", b"a"])]
    code, err, got = run(engine, [("example.com", zone)], [("t", request(n + ".example.com", t)) for _, n, t, _ in q])
    hold("the zone of sets is taken", (code, err, len(got)), (0, "", len(q)))
    for (what, n, t, data), a in zip(q, got):
        hold(f"the same record: {what}", a.hex(), answer(n + ".example.com", t, 3600, data).hex())
    # a large set of one long name: a pointer to it each time but the first
    far = ".".join(["x" * 63] * 3 + ["y" * 55]) + "."
    mx = "".join(f"m MX {k} {far}\n" for k in range(4000))
    code, err, got = run(engine, [("example.com", HEAD + mx)], [("t", request("m.example.com", MX))])
    hold("4000 records with one long name fit, compressed", (code, err, got and (got[0][2:4], struct.unpack("!H", got[0][6:8])[0])), (0, "", (b"\x84\0", 4000)))
    many = "".join(f"m MX 1 h{k}.{'z' * 40}{k}.\n" for k in range(1200))
    code, err, _ = run(engine, [("example.com", HEAD + many)])
    hold("1200 with a long name each do not", (code, "a record set larger than a response can be" in err), (1, True))
    # a name with very many types
    t0 = time.time()
    types = "".join(f"t TYPE{k} \\# 0\n" for k in range(60000, 1000, -2))
    code, err, got = run(engine, [("example.com", HEAD + types)], [("t", request("t.example.com", 1002)), ("t", request("t.example.com", 60000))])
    hold("29,500 types at one name", [code, err] + [a.hex() for a in got],
         [0, "", answer("t.example.com", 1002, 3600, [b""]).hex(), answer("t.example.com", 60000, 3600, [b""]).hex()])
    hold("in reasonable time", time.time() - t0 < 5, True)


# --- more than one zone
def zones(engine):
    inner = HEAD.replace("example.com.", "in.example.com.").replace("3600", "7") + "w A 192.0.2.7\n"
    outer = HEAD + "w.in A 192.0.2.8\nw A 192.0.2.9\n"
    both = [("example.com", outer), ("in.example.com", inner)]
    for what, order in (("the longest zone answers", both), ("in either order", both[::-1])):
        code, err, got = run(engine, order, [("t", request("w.in.example.com", A)), ("t", request("w.example.com", A))])
        hold(what, [code, err] + [a.hex() for a in got],
             [0, "", answer("w.in.example.com", A, 7, [bytes([192, 0, 2, 7])]).hex(),
              answer("w.example.com", A, 3600, [bytes([192, 0, 2, 9])]).hex()])
    code, err, _ = run(engine, [("example.com", HEAD), ("EXAMPLE.com", HEAD)])
    hold("the same zone twice", (code, err), (1, "z1: the zone is loaded already\n"))
    root = "$ORIGIN .\n$TTL 5\n@ SOA a b 1 2 3 4 5\n@ NS a\norg TXT hi\n"
    code, err, got = run(engine, [(".", root)], [("t", request("org", TXT))])
    hold("the root zone", [code, err] + [a.hex() for a in got], [0, "", answer("org", TXT, 5, [b"\2hi"]).hex()])


# --- what is taken, and what is refused at which line and why
OK = None
NOT_A_NAME = "not a name"
VERDICTS = [
    ("the shortest zone", HEAD, OK),
    ("CR LF at the ends of lines", HEAD.replace("\n", "\r\n"), OK),
    ("no newline at the end", HEAD + "w A 1.1.1.1", OK),
    ("an empty line, a remark, a line of spaces", HEAD + "\n; remark\n   \n\t; x\n", OK),
    ("records of a set with different TTLs", HEAD + "w 60 A 1.1.1.1\nw 30 A 1.1.1.2\n", OK),
    ("data below a zone cut", HEAD + "d NS a\nx.d TXT hidden\n", OK),
    ("an owner that looks like a TTL", HEAD + "1h A 1.1.1.1\n", OK),
    ("no TTL but the last record's", "$ORIGIN example.com.\n@ 7 SOA a b 1 2 3 4 5\n@ NS a\n", OK),
    ("an empty file", "", "the zone has no SOA record"),
    ("no SOA record", "$ORIGIN example.com.\n$TTL 1\n@ NS a\n", "the zone has no SOA record"),
    ("no NS record", "$ORIGIN example.com.\n$TTL 1\n@ SOA a b 1 2 3 4 5\n", "the zone has no NS record"),
    ("no TTL at all", "$ORIGIN example.com.\n@ SOA a b 1 2 3 4 5\n", "2: no TTL"),
    ("a second SOA record", HEAD + "@ SOA a b 2 2 3 4 5\n", "5: a second SOA record"),
    ("a SOA record elsewhere", HEAD + "w SOA a b 1 2 3 4 5\n", "5: a SOA record below"),
    ("a name outside the zone", HEAD + "w.example.org. A 1.1.1.1\n", "5: a name outside the zone"),
    ("a CNAME record beside another", HEAD + "w CNAME a\nw A 1.1.1.1\n", ": a name with a CNAME record can have no other"),
    ("two CNAME records", HEAD + "w CNAME a\nw CNAME b\n", ": a name with two CNAME records"),
    ("NS records at a wildcard", HEAD + "*.w NS a\n", "5: NS records at a wildcard"),
    ("an empty label", HEAD + "a..b A 1.1.1.1\n", "5: " + NOT_A_NAME),
    ("a label of 64 bytes", HEAD + "a" * 64 + " A 1.1.1.1\n", "5: " + NOT_A_NAME),
    ("a name of 256 bytes", HEAD + "a." * 121 + "b A 1.1.1.1\n", "5: " + NOT_A_NAME),
    ("a type that is none", HEAD + "w FOO bar\n", "5: an unknown record type"),
    ("a type number past 65535", HEAD + "w TYPE65536 \\# 0\n", "5: an unknown record type"),
    ("another class", HEAD + "w CH A 1.1.1.1\n", "5: a class other than IN"),
    ("no type", HEAD + "w\n", "5: not a record"),
    ("a TTL past 2^31 - 1", HEAD + "w 2147483648 A 1.1.1.1\n", "5: not a TTL"),
    ("an address part past 255", HEAD + "w A 1.1.1.256\n", "5: not an address"),
    ("an address part with a leading zero", HEAD + "w A 1.1.1.01\n", "5: not an address"),
    ("three parts", HEAD + "w A 1.1.1\n", "5: not an address"),
    ("two :: in an address", HEAD + "w AAAA 1::2::3\n", "5: not an address"),
    ("nine groups", HEAD + "w AAAA 1:2:3:4:5:6:7:8:9\n", "5: not an address"),
    ("data after the data", HEAD + "w A 1.1.1.1 more\n", "5: more data than"),
    ("a preference past 65535", HEAD + "w MX 65536 a\n", "5: not a number"),
    ("a string of 256 bytes", HEAD + 'w TXT "' + "a" * 256 + '"\n', "5: not a string"),
    ("TXT with no string", HEAD + "w TXT\n", "5: the record's data is not"),
    ("an escape past 255", HEAD + "w TXT \\256\n", "5: not a string"),
    ("a quote that does not end", HEAD + 'w TXT "a\n\n', ": a quoted string that does not end"),
    ("a parenthesis that does not end", HEAD + "w TXT ( a\n", ": a parenthesis with no other half"),
    ("a parenthesis that did not start", HEAD + "w TXT a )\n", "5: a parenthesis with no other half"),
    ("RFC 3597 data shorter than it says", HEAD + "w TYPE999 \\# 3 0102\n", "5: the record's data is not"),
    ("an address of three bytes", HEAD + "w TYPE1 \\# 3 010203\n", "5: the record's data is not"),
    ("a key of no bytes, in RFC 3597's form", HEAD + "w DS \\# 4 00010501\n", "5: the record's data is not"),
    ("a CAA tag of other than letters and digits", HEAD + 'w CAA 0 a-b "x"\n', "5: not a string"),
    ("the same in RFC 3597's form", HEAD + "w CAA \\# 5 0003612d62\n", "5: the record's data is not"),
    ("a CAA record with no tag", HEAD + "w CAA \\# 2 0000\n", "5: the record's data is not"),
    ("a URI of no bytes", HEAD + 'w URI 1 1 ""\n', "5: not a string"),
    ("half a byte", HEAD + "w TYPE999 \\# 1 0\n", "5: not hexadecimal"),
    ("broken base64", HEAD + "w DNSKEY 1 3 5 A=BC\n", "5: not base64"),
    ("a type with no text form here", HEAD + "w TYPE65 1 . alpn=h2\n", "5: the data of this type must be written"),
    ("a signed zone", HEAD + "w RRSIG A 5 3 1 2 3 4 a AQID\n", "5: a signed zone"),
    ("DNAME", HEAD + "w DNAME a\n", "5: DNAME is not served"),
    ("$INCLUDE", HEAD + "$INCLUDE other\n", "5: $INCLUDE is not read"),
    ("another directive", HEAD + "$GENERATE 1-2 a A 1.1.1.$\n", "5: an unknown directive"),
    ("a set no response can hold", HEAD + "".join(f"w A 10.0.{i >> 8}.{i & 255}\n" for i in range(5000)),
     ": a record set larger than a response can be"),
]


def verdicts(engine):
    for what, text, why in VERDICTS:
        code, err, _ = run(engine, [("example.com", text)])
        if why is OK:
            hold(f"taken: {what}", (code, err), (0, ""))
        else:
            hold(f"refused: {what}", (code, why in err and err.startswith("z0:") and err.count("\n") == 1 or err), (1, True))


records(sys.argv[1])
names(sys.argv[1])
sets(sys.argv[1])
zones(sys.argv[1])
verdicts(sys.argv[1])
r = subprocess.run([sys.argv[1], "example.com"], capture_output=True, text=True)
hold("a zone without its file", (r.returncode, r.stdout), (2, ""))
print(f"{bad} failures")
sys.exit(1 if bad else 0)
