#!/usr/bin/env python3
"""differential.py: dnsd's answers against NSD's and Knot's.

Zones and queries are generated together (the approach of SCALE and Ferret):
names from three labels and `*`, up to four deep, so that wildcards, zone
cuts, CNAME chains and empty non-terminals meet in every way; then every name
of that alphabet is asked, for every type. Many a zone has a child, a zone that
begins below it, which the same server has too. NSD and Knot serve all the
zones at once; the engine program (src/engine.nu) reads one and its child.

A response is compared by what it says: rcode, AA, TC, the answer section,
the authority section, and a referral's glue. Additional records beside an
answer are optional in the protocol and dnsd sends none.

Truncation is where servers differ freely, so there dnsd is held to its own
answer over TCP: the same bytes when they fit what the client takes; else the
question alone with TC; or, of a referral that fits without them, the same
without some addresses of servers outside the child.

Where the two references disagree with each other, dnsd must agree with one;
every disagreement is printed with the zone's records for the name.

With --zone the zone is a file of the real world instead: every name in it is
asked for, with names below it and names that are not there. Its DNSSEC
records are left out (RRSIG, NSEC, NSEC3, ZONEMD), since dnsd refuses a signed
zone. The root zone is public: https://www.internic.net/domain/root.zone.

usage: differential.py --engine BIN [--zones N] [--seed S] [--keep DIR] [--verbose]
       differential.py --engine BIN --zone NAME FILE
Needs nsd, knotd and dnspython.
"""
import argparse, collections, os, random, shutil, socket, subprocess, sys, tempfile, time

import dns.flags
import dns.message
import dns.name
import dns.rcode
import dns.rdatatype
import dns.zone

LABELS = ["a", "b", "c"]
QTYPES = ["A", "AAAA", "TXT", "MX", "NS", "CNAME", "SOA", "SRV", "DS", "TYPE65280", "CAA", "PTR", "NAPTR", "TLSA", "HINFO", "SSHFP"]


# the types dnsd reads in a text form of their own (src/rdata.nu)
READ = set("""A NS CNAME SOA PTR HINFO MX TXT RP AFSDB AAAA SRV NAPTR KX DS SSHFP DNSKEY TLSA SMIMEA CDS CDNSKEY OPENPGPKEY SPF URI
CAA""".split())


def all_names(depth, labels):
    out = [()]
    level = [()]
    for _ in range(depth):
        level = [(l,) + n for n in level for l in labels]
        out += level
    return out


def text(name, apex):
    return ".".join(name + (apex,)) if name else apex


class Zone:
    """A random valid zone: {name: {type: [rdata]}} over names below the apex."""

    def __init__(self, rng, apex, child=True):
        self.apex = apex
        self.rng = rng
        self.rrs = collections.OrderedDict()
        self.rrs[()] = {"SOA": [f"ns.{self.apex} h.{self.apex} 1 3600 600 86400 {rng.choice([60, 7200])}"],
                        "NS": [self.target(), "ns.other.example."][: rng.randint(1, 2)]}
        names = all_names(3, LABELS + ["*"])[1:]
        for n in rng.sample(names, rng.randint(1, 12)):
            self.fill(n)
        # a zone that begins below this one, at a zone cut or where this one knows of none
        self.children = []
        if child and rng.random() < 0.4:
            cuts = [n for n, sets in self.rrs.items() if n and "NS" in sets]
            n = rng.choice(cuts) if cuts and rng.random() < 0.8 else rng.choice(names)
            if "*" not in n:
                self.children = [Zone(random.Random(rng.random()), text(n, apex), False)]

    def target(self):
        r = self.rng
        if r.random() < 0.12:
            return "out.example."
        depth = r.randint(0, 3)
        n = tuple(r.choice(LABELS + (["*"] if r.random() < 0.05 else [])) for _ in range(depth))
        return text(n, self.apex)

    def fill(self, n):
        r = self.rng
        x = r.random()
        wild = n[0] == "*"
        if x < 0.28:
            self.rrs[n] = {"CNAME": [self.target()]}
        elif x < 0.31:  # an answer larger than some clients take
            self.rrs[n] = {"TXT": [f'"{"x" * r.choice([200, 255])}" "{i}"' for i in range(r.randint(2, 7))]}
        elif x < 0.34 and not wild:  # so with a referral, for its glue
            servers = [(f"s{i}",) + r.choice([n, (), n[1:]]) for i in range(r.randint(4, 12))]
            self.rrs[n] = {"NS": [text(v, self.apex) for v in servers]}
            for v in servers:
                self.rrs[v] = {"A": [self.rdata("A", 0)], "AAAA": [self.rdata("AAAA", 0)]}
        elif x < 0.48 and not wild:
            self.rrs[n] = {"NS": list({self.target() for _ in range(r.randint(1, 3))})}
            if r.random() < 0.3:
                self.rrs[n]["DS"] = ["1 8 2 " + "ab" * 32]
            if r.random() < 0.3:  # a server whose address only a wildcard below the cut has
                under = r.choice([n, (r.choice(LABELS),) + n])
                self.rrs[("*",) + under] = {t: [self.rdata(t, 0)] for t in r.choice([("A",), ("AAAA",), ("A", "AAAA"), ("TXT",)])}
                self.rrs[n]["NS"].append(text((r.choice(LABELS),) * r.randint(1, 2) + under, self.apex))
        else:
            sets = {}
            for t in r.sample(["A", "AAAA", "TXT", "MX", "SRV", "TYPE65280", "CAA", "PTR", "NAPTR", "TLSA", "HINFO", "SSHFP"], r.randint(1, 3)):
                sets[t] = [self.rdata(t, i) for i in range(r.randint(1, 3))]
                if r.random() < 0.1:
                    sets[t].append(sets[t][0])  # a record given twice is one record
            self.rrs[n] = sets

    def rdata(self, t, i):
        return {
            "A": f"192.0.2.{self.rng.randint(1, 250)}",
            "AAAA": f"2001:db8::{self.rng.randint(1, 0xffff):x}",
            "TXT": self.rng.choice([f'"text {i}"', f'"TeXt {i}"', f"word{i}", f'"two" "strings {i}"', f'"a \\"quote\\" \\; {i}"', f"esc\\097\\ {i}", f'"" {i}',
                                    '"' + "x" * 255 + f'" {i}']),
            "CAA": f'{self.rng.choice([0, 128])} issue "ca{i}.example"',
            "PTR": self.target(),
            "NAPTR": f'{i} 10 "u" "E2U+sip" "!^.*$!{self.rng.choice(["sip", "SIP"])}:x@y!" {self.target()}',
            "TLSA": f"3 1 1 {i:02x}" + "cd" * 31,
            "HINFO": f'cpu{i} "o s"',
            "SSHFP": f"4 2 {i:02x}" + "ef" * 31,
            "MX": f"{i} {self.target()}",
            "SRV": f"{i} 0 53 {self.target()}",
            "TYPE65280": f"\\# 3 0102{i:02x}",
        }[t]

    def owner(self, n, origin):
        """The name in one of the ways a zone file can write it."""
        r = self.rng
        full = n + tuple(l for l in self.apex.split(".") if l)
        if len(full) >= len(origin) and full[len(full) - len(origin):] == origin and r.random() < 0.7:
            rel = full[: len(full) - len(origin)]
            return ".".join(rel) if rel else "@"
        t = ".".join(full) + "."
        if r.random() < 0.2:  # an escape for a letter
            k = r.randrange(len(t))
            if t[k].isalpha():
                t = t[:k] + r.choice([f"\\{ord(t[k]):03d}", "\\" + t[k]]) + t[k + 1:]
        return t.upper() if r.random() < 0.1 else t

    def file(self):
        """The records as text, each written in one of the ways RFC 1035 5.1 allows."""
        r = self.rng
        apex = tuple(l for l in self.apex.split(".") if l)
        origin, dflt = apex, 3600
        lines = [f"$ORIGIN {self.apex}", "$TTL 1h ; the default"]
        recs = [(n, t, rd, self.ttl(t)) for n, sets in self.rrs.items() for t, rds in sets.items() for rd in rds]
        before = None
        for n, t, rd, ttl in recs:
            if r.random() < 0.05:
                k = r.randrange(3)
                origin = (r.choice(LABELS),) * k + apex
                lines.append(r.choice(["$ORIGIN ", "$origin\t"]) + ".".join(origin) + ".")
            if r.random() < 0.05:
                dflt = r.choice([3600, 60, 86400])
                lines.append(f"$TTL {dflt}")
            who = r.choice([" ", "\t  "]) if n == before and r.random() < 0.6 else self.owner(n, origin) + r.choice([" ", "\t"])
            before = n
            when = "" if ttl == dflt and r.random() < 0.7 else self.seconds(ttl)
            cls = r.choice(["IN ", "in ", ""])
            mid = r.choice([when + cls, cls + when])
            if t == "SOA":
                a = rd.split()
                rd = r.choice([rd, f"{a[0]} {a[1]} ( {a[2]} ; serial\n\t{a[3]} {a[4]}\n {a[5]} {a[6]} )"])
            elif r.random() < 0.1:
                cut = rd.find(" ") if '"' not in rd and "\\ " not in rd else -1
                rd = f"( {rd} )" if cut < 0 else f"{rd[:cut]} ( ; comment ) \n {rd[cut:]} )"
            lines.append(who + mid + r.choice([t, t.lower()]) + " " + rd + r.choice(["", "", " ; a comment", " "]))
            if r.random() < 0.05:
                lines.append(r.choice(["", "; nothing", "   ", "\t; nothing"]))
                before = None if r.random() < 0.5 else before
        return "\n".join(lines) + "\n"

    def ttl(self, t):
        """One TTL for every record of a set (RFC 2181 5.2)."""
        k = (t, len(self.rrs))
        self.ttls = getattr(self, "ttls", {})
        return self.ttls.setdefault(k, self.rng.choice([3600, 3600, 300, 90061]))

    def seconds(self, n):
        if n == 90061 and self.rng.random() < 0.5:
            return "1d1h1m1s "
        if n == 3600 and self.rng.random() < 0.3:
            return "1H "
        return f"{n} "


class FileZone:
    """A zone from a file, and the questions to ask of it."""

    def __init__(self, rng, apex, path):
        self.apex = apex if apex.endswith(".") else apex + "."
        self.children = []
        signed = {dns.rdatatype.RRSIG, dns.rdatatype.NSEC, dns.rdatatype.NSEC3, dns.rdatatype.NSEC3PARAM, dns.rdatatype.ZONEMD}
        z = dns.zone.from_file(path, origin=self.apex, relativize=False)
        records = [(n, rds.ttl, rds.rdtype, rd) for n, rds in z.iterate_rdatasets() if rds.rdtype not in signed for rd in rds]
        self.text = "".join(f"{n} {ttl} IN {self.data(t, rd)}\n" for n, ttl, t, rd in records)
        owners = sorted({n.to_text().lower() for n, *_ in records})
        types = ["A", "AAAA", "NS", "DS", "SOA", "TXT", "MX"]
        self.asks = [(n, t) for n in owners for t in rng.sample(types, 3) + ["NS"]]
        for n in owners:
            self.asks += [("www." + n.lstrip("."), rng.choice(types)), ("".join(rng.choice("abcxyz-") for _ in range(6)) + "." + self.apex.lstrip("."), rng.choice(types))]

    def data(self, t, rd):
        """Type and data as text where dnsd reads that, else by RFC 3597."""
        name = dns.rdatatype.to_text(t)
        return f"{name} {rd.to_text()}" if name in READ else f"TYPE{int(t)} {rd.to_generic().to_text()}"

    def file(self):
        return self.text


TEXT = {}  # a record's data as text, by its type and canonical wire form


def summary(m):
    """What a response says, in a form two servers' can be compared in: names without their case, all other data as it is."""

    def sect(s):
        out = []
        for rs in s:
            for rd in rs:
                t, data = dns.rdatatype.to_text(rs.rdtype), rd.to_digestable().hex()
                TEXT[t, data] = rd.to_text()
                out.append((rs.name.to_text().lower(), rs.ttl, t, data))
        return tuple(sorted(out))

    ans, auth = sect(m.answer), sect(m.authority)
    referral = any(t == "NS" for _, _, t, _ in auth) and not any(t == "SOA" for _, _, t, _ in auth)
    glue = sect(m.additional) if referral else ()
    if m.flags & dns.flags.TC:
        ans = auth = glue = ()
    return (dns.rcode.to_text(m.rcode()), bool(m.flags & dns.flags.AA), bool(m.flags & dns.flags.TC), ans, auth, glue)


def kind(s):
    rcode, aa, tc, ans, auth, glue = s
    if tc:
        return "truncated"
    if rcode != "NOERROR":
        return rcode + (" after CNAME" if ans else "")
    chain = "CNAME, then " if any(t == "CNAME" for _, _, t, _ in ans) else ""
    if any(t == "NS" for _, _, t, _ in auth):
        return chain + "referral"
    if any(t == "SOA" for _, _, t, _ in auth):
        return chain + "no data"
    return chain + "records"


def show(s):
    r, aa, tc, ans, auth, glue = s
    out = f"    {r}{' AA' if aa else ''}{' TC' if tc else ''}\n"
    for n, sec in (("answer", ans), ("authority", auth), ("glue", glue)):
        for name, ttl, t, data in sec:
            out += f"      {n}: {name} {ttl} {t} {TEXT[t, data]}\n"
    return out


def ask_server(port, queries):
    """Send wire queries over one UDP socket, a window at a time; match by id."""
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, 4 << 20)
    s.connect(("127.0.0.1", port))
    s.settimeout(2)
    out = [None] * len(queries)
    for lo in range(0, len(queries), 64):
        part = range(lo, min(lo + 64, len(queries)))
        waiting = set()
        for i in part:
            q = queries[i]
            s.send((i & 0xFFFF).to_bytes(2, "big") + q[2:])
            waiting.add(i & 0xFFFF)
        while waiting:
            try:
                d = s.recv(65535)
            except socket.timeout:
                break
            i = int.from_bytes(d[:2], "big")
            if i in waiting:
                waiting.discard(i)
                out[lo - (lo & 0xFFFF) + i if (lo & 0xFFFF) + 64 <= 65536 or i >= (lo & 0xFFFF) else lo + i] = d
    s.close()
    return out


def ask_reference(port, queries):
    """The same, and again for what had no answer in time: a lost packet is none."""
    out = ask_server(port, queries)
    for _ in range(5):
        missing = [i for i, a in enumerate(out) if a is None]
        for i, a in zip(missing, ask_server(port, [queries[i] for i in missing]) if missing else []):
            out[i] = a
    missing = [i for i, a in enumerate(out) if a is None]
    if not missing:
        return out
    raise SystemExit(f"the server on port {port} does not answer {len(missing)} queries, the first {queries[missing[0]].hex()}")


def ask_engine(engine, zones, queries, how="u"):
    inp = "".join(how + q.hex() + "\n" for q in queries)
    r = subprocess.run([engine, *zones], input=inp, capture_output=True, text=True, timeout=300)
    if r.returncode != 0:
        raise SystemExit(f"{zones}: the engine refused the zone or stopped: {r.stderr.strip()} (exit {r.returncode})")
    lines = r.stdout.split("\n")[:-1]
    if len(lines) != len(queries) or not all(lines):  # every query here must have an answer
        raise SystemExit(f"{zones}: {len(lines)} lines for {len(queries)} queries, {lines.count('')} of them empty")
    return [bytes.fromhex(l) for l in lines]


def sizes(engine, zones, asks, rng):
    """Ask over TCP, and over UDP as clients that take less; what is wrong of the answers, and how many were cut."""
    asked = []
    for qn, t in asks:
        size = rng.choice([None, 512, 513, 600, 800, 1000, 1231, 1232, 4096])
        m = dns.message.make_query(qn, t, use_edns=None if size is None else 0, payload=size or 512)
        asked.append((qn, t, min(size or 512, 1232), m.to_wire()))
    wires = [a[3] for a in asked]
    udp, tcp = ask_engine(engine, zones, wires), ask_engine(engine, zones, wires, "t")
    wrong, cut = [], 0
    for (qn, t, size, _), u, w in zip(asked, udp, tcp):
        whole = dns.message.from_wire(w)
        why = None
        if whole.flags & dns.flags.TC:
            why = "TC over TCP"
        elif len(u) > size:
            why = f"{len(u)} bytes to a client that takes {size}"
        elif len(w) <= size:
            why = None if u == w else "not the answer over TCP, which fits"
        else:
            got = dns.message.from_wire(u)
            cut += 1
            if got.flags & dns.flags.TC:
                why = "records beside TC" if got.answer or got.authority or got.additional else None
            else:
                a, b = summary(got), summary(whole)
                near = [rr for rr in b[5] if any(rr[0].endswith("." + n) or rr[0] == n for n, _, k, _ in b[4] if k == "NS")]
                if kind(b) not in ("referral", "CNAME, then referral") or a[:5] != b[:5] or not set(a[5]) <= set(b[5]) or not set(near) <= set(a[5]):
                    why = "neither whole nor TC"
        if why:
            wrong.append(f"{qn} {t} size {size}: {why}")
    return wrong, cut


def start_servers(d, zones):
    nsd = os.path.join(d, "nsd.conf")
    with open(nsd, "w") as f:
        f.write(f"""server:
  server-count: 1
  ip-address: 127.0.0.1
  port: 5391
  do-ip6: no
  username: ""
  zonesdir: "{d}"
  database: ""
  pidfile: "{d}/nsd.pid"
  xfrdfile: "{d}/xfrd.state"
  zonelistfile: "{d}/zone.list"
  logfile: "{d}/nsd.log"
  minimal-responses: yes
  rrl-ratelimit: 0
  rrl-whitelist-ratelimit: 0
remote-control:
  control-enable: no
""")
        for z in zones:
            f.write(f'zone:\n  name: {z.apex}\n  zonefile: "{z.apex}zone"\n')
    os.makedirs(f"{d}/run", exist_ok=True)
    os.makedirs(f"{d}/db", exist_ok=True)
    knot = os.path.join(d, "knot.conf")
    with open(knot, "w") as f:
        f.write(f"""server:
  listen: 127.0.0.1@5392
  udp-workers: 1
  tcp-workers: 1
  background-workers: 2
  rundir: {d}/run
database:
  storage: {d}/db
log:
  - target: {d}/knot.log
    any: warning
template:
  - id: default
    storage: {d}
    file: "%s.zone"
    zonefile-sync: -1
    semantic-checks: soft
zone:
""")
        for z in zones:
            f.write(f"  - domain: {z.apex}\n")
    ps = [subprocess.Popen(["nsd", "-d", "-c", nsd], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL),
          subprocess.Popen(["knotd", "-c", knot], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)]
    probe = dns.message.make_query(zones[-1].apex, "SOA").to_wire()
    for port in (5391, 5392):
        for _ in range(100):
            time.sleep(0.1)
            try:
                a = ask_server(port, [probe])[0]
            except OSError:
                continue
            if a and dns.message.from_wire(a).answer:
                break
        else:
            for p in ps:
                p.kill()
            raise SystemExit(f"the reference server on port {port} did not come up")
    return ps


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--engine", required=True)
    ap.add_argument("--zones", type=int, default=60)
    ap.add_argument("--seed", type=int, default=1)
    ap.add_argument("--zone", nargs=2, metavar=("NAME", "FILE"))
    ap.add_argument("--keep")
    ap.add_argument("--verbose", action="store_true")
    o = ap.parse_args()
    rng = random.Random(o.seed)
    zones = [FileZone(rng, *o.zone)] if o.zone else [Zone(random.Random(rng.random()), f"z{k}.test.") for k in range(o.zones)]
    d = o.keep or tempfile.mkdtemp(prefix="dnsd-diff-")
    os.makedirs(d, exist_ok=True)
    every = [v for z in zones for v in [z, *z.children]]
    for z in every:
        with open(f"{d}/{z.apex}zone", "w") as f:
            f.write(z.file())
    ps = start_servers(d, every)
    names = all_names(4, LABELS) + [n for n in all_names(3, LABELS + ["*"]) if "*" in n]
    total = same = 0
    odd = collections.Counter()
    kinds = collections.Counter()
    failed = []
    wrong = []
    cuts = 0
    try:
        for z in zones:
            files = [w for v in [z, *z.children] for w in (v.apex, f"{d}/{v.apex}zone")]
            qs = [(n, t, dns.message.make_query(n, t, use_edns=0, payload=1232).to_wire()) for n, t in z.asks] if o.zone else []
            for v, n in [] if o.zone else [(v, n) for v in [z, *z.children] for n in names]:  # a child's own names go deeper
                if len(n) == 4 and rng.random() < 0.7:
                    continue
                for t in QTYPES:
                    if rng.random() < (0.3 if n in v.rrs else 0.8):
                        continue
                    qn = text(n, v.apex)
                    if rng.random() < 0.1:
                        qn = "".join(rng.choice((c.lower(), c.upper())) for c in qn)
                    m = dns.message.make_query(qn, t, use_edns=0 if rng.random() < 0.8 else None, payload=1232)
                    qs.append((qn, t, m.to_wire()))
            held = rng.sample(qs, len(qs) // 2) if o.zone else \
                [(text(m, v.apex), t) for v in [z, *z.children] for n, sets in v.rrs.items() for t in sets for m in (n, ("x",) + n)] * 6
            held = [q[:2] for q in held]
            w, c = sizes(o.engine, files, held, rng)
            wrong += [f"zone {d}/{z.apex}zone: {x}" for x in w]
            cuts += c
            wires = [q[2] for q in qs]
            got = ask_engine(o.engine, files, wires)
            refs = [ask_reference(p, wires) for p in (5391, 5392)]
            for i, (qn, t, w) in enumerate(qs):
                total += 1
                r = []
                for a in (got[i], refs[0][i], refs[1][i]):
                    r.append(summary(dns.message.from_wire(a)))
                kinds[kind(r[1])] += 1
                # the question comes back byte for byte (RFC 1035 7.3, 0x20)
                if got[i][12: len(w) if len(w) < 12 else 12 + len(dns.name.from_text(qn).to_wire())] != w[12: 12 + len(dns.name.from_text(qn).to_wire())]:
                    failed.append((z, qn, t, r))
                    continue
                if r[0] == r[1] == r[2]:
                    same += 1
                elif r[0] == r[1]:
                    odd["only Knot differs"] += 1
                elif r[0] == r[2]:
                    odd["only NSD differs"] += 1
                else:
                    failed.append((z, qn, t, r))
                if o.verbose and not r[0] == r[1] == r[2] and (r[0] == r[1] or r[0] == r[2]) and sum(odd.values()) <= 12:
                    print(f"{qn} {t}\n  dnsd\n{show(r[0])}  nsd\n{show(r[1])}  knot\n{show(r[2])}")
    finally:
        for p in ps:
            p.terminate()
        for p in ps:
            p.wait()
    print(f"{total} queries over {len(every)} zones: {same} answers equal in all three servers; "
          + "".join(f"{k}: {v}, " for k, v in odd.items()) + f"dnsd alone: {len(failed)}")
    print("what NSD answered: " + ", ".join(f"{k} {v}" for k, v in kinds.most_common()))
    for z, qn, t, r in failed[:8]:
        print(f"\n{qn} {t} (zone {d}/{z.apex}zone)\n  dnsd\n{show(r[0])}  nsd\n{show(r[1])}  knot\n{show(r[2])}")
    print(f"answers larger than their client takes: {cuts}; wrong at some size: {len(wrong)}")
    for w in wrong[:8]:
        print("  " + w)
    if not o.keep and not failed and not wrong:
        shutil.rmtree(d, ignore_errors=True)
    return 1 if failed or wrong else 0


sys.exit(main())
