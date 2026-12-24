#!/usr/bin/env python3
"""server_test.py DNSD: the server and its sockets. DNSD is src/main.nu
built. Needs nothing but Python; run as root it also tests --user and a
request from port 0."""
import os
import pwd
import random
import resource
import select
import signal
import socket
import struct
import subprocess
import sys
import tempfile
import time

A, NS, SOA, TXT, OPT = 1, 2, 6, 16, 41
ZONE = """$ORIGIN example.com.
$TTL 300
@ SOA ns1 admin 1 2 3 4 5
@ NS ns1
ns1 A 192.0.2.53
www A 192.0.2.%d
long TXT "%s"
out1 CNAME www.example.net.
out2 CNAME www.example.org.
""" % (80, '" "'.join(["x" * 250] * 8))

bad = 0
binary = sys.argv[1]


def hold(what, ok, more=""):
    global bad
    print(("ok   " if ok else "FAIL ") + what + ("" if ok else f": {more!r}"), flush=True)
    bad += not ok


def query(name, t=A, ident=7, flags=0, opt=None):
    q = struct.pack("!6H", ident, flags, 1, 0, 0, 1 if opt else 0)
    q += b"".join(bytes([len(l)]) + l.encode() for l in name.split(".") if l) + b"\0" + struct.pack("!2H", t, 1)
    return q + (b"\0" + struct.pack("!2HIH", OPT, opt, 0, 0) if opt else b"")


def frame(q):
    return struct.pack("!H", len(q)) + q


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


class Server:
    def __init__(self, *options, zones=None, text=ZONE, files=None, listen=("--listen", "127.0.0.1")):
        self.dir = tempfile.TemporaryDirectory()
        os.chmod(self.dir.name, 0o755)
        self.file = os.path.join(self.dir.name, "zone")
        self.write(text)
        self.port = free_port()
        self.err = open(os.path.join(self.dir.name, "err"), "w+")
        self.p = subprocess.Popen([binary, *listen, "--port", str(self.port), *options,
                                   *(zones or ["example.com", self.file])], stderr=self.err, stdout=self.err,
                                  preexec_fn=files and (lambda: resource.setrlimit(resource.RLIMIT_NOFILE, (files, files))))

    def write(self, text):
        with open(self.file, "w") as o:
            o.write(text)
        os.chmod(self.file, 0o644)

    def errors(self):
        self.err.seek(0)
        return self.err.read()

    def said(self, what, seconds=10):
        end = time.time() + seconds
        while time.time() < end:
            if what in self.errors():
                return True
            if self.p.poll() is not None:
                return what in self.errors()
            time.sleep(0.02)
        return False

    def __enter__(self):
        if not self.said("zones"):
            hold("the server starts", False, self.errors())
        return self

    def __exit__(self, *_):
        if self.p.poll() is None:
            self.p.send_signal(signal.SIGTERM)
        try:
            code = self.p.wait(10)
        except subprocess.TimeoutExpired:
            self.p.kill()
            code = "no end"
        errors = self.errors()
        hold("it ends with 0 on SIGTERM and has said nothing of memory", code == 0 and "Sanitizer" not in errors, (code, errors[-3000:]))
        self.err.close()
        self.dir.cleanup()

    def udp(self):
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.connect(("127.0.0.1", self.port))
        s.settimeout(3)
        return s

    def ask(self, q):
        with self.udp() as s:
            s.send(q)
            try:
                return s.recv(65535)
            except (TimeoutError, ConnectionError):
                return None

    def tcp(self):
        s = socket.create_connection(("127.0.0.1", self.port), 3)
        s.settimeout(5)
        return s


def take(s, n):
    b = b""
    while len(b) < n:
        c = s.recv(n - len(b))
        if not c:
            return None
        b += c
    return b


def answer(s):
    """The next response on a connection, or None when it is closed."""
    try:
        n = take(s, 2)
        return None if n is None else take(s, struct.unpack("!H", n)[0])
    except ConnectionError:
        return None


def closed(s, seconds):
    r, _, _ = select.select([s], [], [], seconds)
    if not r:
        return False
    try:
        return s.recv(1) == b""
    except ConnectionError:
        return True


def ident(a):
    return struct.unpack("!H", a[:2])[0] if a else None


def rcode(a):
    return a[3] & 15 if a else None


def basics():
    with Server() as d:
        a = d.ask(query("www.example.com", ident=99))
        hold("UDP: an answer", a and ident(a) == 99 and a.endswith(b"\0\4\xc0\0\2\x50"), a)
        with d.udp() as s:
            s.send(b"\1\2\3")
            s.send(query("www.example.com", flags=0x8000))
            s.send(query("www.example.com", ident=5))
            hold("UDP: nothing for a broken packet or a response", ident(s.recv(999)) == 5)
        a = d.ask(query("long.example.com", TXT, opt=4096))
        hold("UDP: cut above 1232 bytes", a and a[2] & 2 and len(a) < 60, a)
        with d.tcp() as s:
            s.sendall(frame(query("long.example.com", TXT, ident=1)))
            a = answer(s)
            hold("TCP: the whole answer", a and not a[2] & 2 and len(a) > 2000, a)
            s.sendall(b"".join(frame(query("www.example.com", ident=k)) for k in range(500)))
            hold("TCP: 500 requests at once, answered in order", [ident(answer(s)) for _ in range(500)] == list(range(500)))
            for b in frame(query("www.example.com", ident=77)):
                s.sendall(bytes([b]))
                time.sleep(0.002)
            hold("TCP: a request a byte at a time", ident(answer(s)) == 77)
            s.sendall(frame(query("www.example.com", ident=78)))
            s.shutdown(socket.SHUT_WR)
            hold("TCP: an answer after the client's last word", ident(answer(s)) == 78)
            hold("TCP: then the connection is closed", closed(s, 3))
        for what, b in (("a length of 0", b"\0\0"), ("a length under a header's", b"\0\x0b" + bytes(11)),
                        ("a length no request has", b"\xff\xff" + bytes(6000)), ("a response", frame(query("a", flags=0x8000)))):
            with d.tcp() as s:
                try:
                    s.sendall(b)
                    hold(f"TCP: {what} closes the connection", closed(s, 3))
                except ConnectionError:
                    hold(f"TCP: {what} closes the connection", True)
        with d.tcp() as s:
            s.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, struct.pack("ii", 1, 0))
            s.sendall(frame(query("www.example.com"))[:9])
        hold("a connection reset in the middle of a request changes nothing", d.ask(query("www.example.com")) is not None)


def every_address():
    for listen in ((), ("--listen", "0.0.0.0")):
        with Server(listen=listen) as d:
            with d.udp() as s:  # a connected socket takes answers from the address it asked only
                s.connect(("127.0.0.2", d.port))
                s.send(query("www.example.com", ident=3))
                try:
                    a = s.recv(999)
                except (TimeoutError, ConnectionError):
                    a = None
            hold(f"{' '.join(listen) or 'no --listen'}: the answer comes from the address that was asked", ident(a) == 3, a)


def ipv6():
    try:
        with socket.socket(socket.AF_INET6, socket.SOCK_DGRAM) as s:
            s.bind(("::1", 0))
    except OSError:
        print("skip IPv6: this machine has none")
        return

    def ask(port, host, kind):
        with socket.socket(socket.AF_INET6 if ":" in host else socket.AF_INET, kind) as s:
            s.settimeout(3)
            try:
                s.connect((host, port))
                q = query("www.example.com", ident=6)
                s.sendall(q if kind == socket.SOCK_DGRAM else frame(q))
                return ident(s.recv(999) if kind == socket.SOCK_DGRAM else answer(s))
            except (TimeoutError, ConnectionError):
                return None

    for listen, hosts in ((("--listen", "::1"), ["::1"]), (("--listen", "::1", "--listen", "127.0.0.1"), ["::1", "127.0.0.1"]), ((), ["::1", "127.0.0.1"])):
        with Server(listen=listen) as d:
            for host in hosts:
                got = [ask(d.port, host, k) for k in (socket.SOCK_DGRAM, socket.SOCK_STREAM)]
                hold(f"{' '.join(listen) or 'no --listen'}: {host} is answered over UDP and TCP", got == [6, 6], got)


def limits():
    with Server("--tcp-idle", "1", "--tcp-connections", "8", "--tcp-per-network", "4") as d:
        s = d.tcp()
        t = time.time()
        hold("TCP: idle, closed after --tcp-idle", closed(s, 5) and 0.8 < time.time() - t < 3.5, time.time() - t)
        s.close()
        s = d.tcp()
        q = frame(query("www.example.com"))
        t = time.time()
        gone = False
        for b in q * 9:
            try:
                s.sendall(bytes([b]))
            except ConnectionError:
                gone = True
                break
            if closed(s, 0.2):
                gone = True
                break
        hold("TCP: a request that takes for ever is cut off, whatever trickles in", gone and time.time() - t < 3.5, time.time() - t)
        s.close()
        many = [d.tcp() for _ in range(5)]
        time.sleep(0.2)
        hold("TCP: one network has its share: its oldest connection goes", closed(many[0], 0.5) and not closed(many[4], 0.1))
        many[4].sendall(q)
        hold("TCP: its newest is served", answer(many[4]) is not None)
        for s in many:
            s.close()


    with Server("--tcp-connections", "100", "--tcp-per-network", "100", files=24) as d:
        many = [d.tcp() for _ in range(60)]
        time.sleep(0.3)
        many[-1].sendall(q)
        hold("TCP: more connections than the process may have files: the newest is served", answer(many[-1]) is not None)
        with open(f"/proc/{d.p.pid}/stat") as f:
            before = int(f.read().split()[13])
        time.sleep(1)
        with open(f"/proc/{d.p.pid}/stat") as f:
            spent = int(f.read().split()[13]) - before
        hold("and it does not spin", spent < 20, spent)
        for s in many:
            s.close()


def slow_reader():
    with Server("--tcp-idle", "2") as d:
        s = socket.socket()
        s.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, 4096)
        s.connect(("127.0.0.1", d.port))
        s.setblocking(False)
        q = frame(query("long.example.com", TXT)) * 50
        sent = 0
        end = time.time() + 1.5
        while time.time() < end:  # ask for much, read nothing
            try:
                sent += s.send(q)
            except BlockingIOError:
                time.sleep(0.02)
            except ConnectionError:
                break
        hold("a client that does not read stops nobody else", d.ask(query("www.example.com")) is not None)
        s.setblocking(True)
        s.settimeout(8)
        got = 0
        try:
            time.sleep(3)
            while True:
                b = s.recv(65536)
                if not b:
                    break
                got += len(b)
        except (ConnectionError, TimeoutError):
            pass
        hold("and is cut off: it gets less than it asked for", 0 < got < sent // len(frame(query("long.example.com", TXT))) * 2000, (sent, got))
        s.close()


def reload():
    with Server() as d:
        ask = lambda: (d.ask(query("www.example.com")) or b"?")[-1]
        hold("before the reload", ask() == 80)
        keep = d.tcp()
        d.write(ZONE.replace("192.0.2.80", "192.0.2.81"))
        d.p.send_signal(signal.SIGHUP)
        end = time.time() + 10
        while ask() != 81 and time.time() < end:
            time.sleep(0.05)
        hold("SIGHUP: the new zone is served", ask() == 81)
        keep.sendall(frame(query("www.example.com")))
        hold("over a connection from before, too", (answer(keep) or b"?")[-1] == 81)
        keep.close()
        d.write(ZONE.replace("192.0.2.80", "192.0.2.800"))
        d.p.send_signal(signal.SIGHUP)
        hold("SIGHUP: a bad zone is said to be one", d.said("not an address") and d.said("stay as they were"), d.errors())
        hold("and the old one stays", ask() == 81)
        os.unlink(d.file)
        d.p.send_signal(signal.SIGHUP)
        hold("so it does when the file is gone", d.said("cannot read") and ask() == 81, d.errors())
        for _ in range(20):  # many at once
            d.p.send_signal(signal.SIGHUP)
        hold("many signals at once", ask() == 81)


def flood(d, q):
    """Ask `q` a thousand times: how many whole answers came, how many cut ones, and what the cut ones were."""
    with d.udp() as s:
        s.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, 1 << 20)
        for k in range(1000):
            s.send(q)
            if k % 100 == 99:
                time.sleep(0.01)
        s.settimeout(0.5)
        full = 0
        cut = []
        try:
            while True:
                a = s.recv(999)
                if a[2] & 2:
                    cut.append(a)
                else:
                    full += 1
        except TimeoutError:
            pass
    return full, len(cut), set(cut)


def rate():
    whole = lambda a: a is not None and not a[2] & 2
    with Server("--rate", "20") as d:
        full, cut, _ = flood(d, query("www.example.com"))
        hold("a flood of one question: a second's worth of answers, half of the rest cut, half none", 20 <= full <= 30 and 460 <= cut <= 500, (full, cut))
        hold("another name has its own limit", whole(d.ask(query("ns1.example.com"))))
        full, cut, _ = flood(d, query("out1.example.com"))
        hold("so has an alias that leads out of the zone", 20 <= full <= 30 and 460 <= cut <= 500, (full, cut))
        hold("and another such alias", whole(d.ask(query("out2.example.com"))))
        full, cut, said = flood(d, struct.pack("!6H", 7, 0, 0, 0, 0, 0))
        hold("a flood of requests without a question: the same", 20 <= full <= 30 and 460 <= cut <= 500, (full, cut))
        hold("the cut ones are a header: FORMERR and TC", said == {struct.pack("!6H", 7, 0x8201, 0, 0, 0, 0)}, said)
        hold("the aliases do not share the limit of the errors", whole(d.ask(query("out2.example.com"))))
        with d.tcp() as s:
            s.sendall(frame(query("www.example.com")))
            hold("and TCP none", (answer(s) or b"?")[-1] == 80)
        time.sleep(1.2)
        a = d.ask(query("www.example.com"))
        hold("a second later it is over", whole(a))
    with Server("--rate", "3") as d:
        with d.udp() as s:
            s.settimeout(0.1)
            for k in range(20):
                s.send(query("www.example.com", ident=k))
            got = []
            try:
                while True:
                    got.append(whole(s.recv(999)))
            except TimeoutError:
                pass
        hold("--rate 3, which no second divides evenly: three at once", got.count(True) == 3, got)
    with Server("--rate", "1") as d:
        hold("--rate 1: one at once, not two", [whole(d.ask(query("www.example.com"))) for _ in range(2)] == [True, False])
        flood(d, query("www.example.com"))
        d.write(ZONE.replace("ns1 A 192.0.2.53", "a A 192.0.2.1\nns1 A 192.0.2.53"))
        d.p.send_signal(signal.SIGHUP)
        hold("a reload", d.said("record sets: 8"), d.errors())
        hold("new zones start with new limits", all(whole(d.ask(query(n + ".example.com"))) for n in ("www", "a", "ns1", "long")))


def start():
    def run(*argv):
        r = subprocess.run([binary, *argv], capture_output=True, text=True, timeout=20)
        return r.returncode, r.stdout, r.stderr

    with tempfile.TemporaryDirectory() as t:
        z = os.path.join(t, "z")
        with open(z, "w") as o:
            o.write(ZONE)
        hold("--check of a good zone", run("--check", "example.com", z)[0] == 0)
        hold("--check of the wrong one", run("--check", "example.org", z)[0] == 1)
        hold("--check needs every zone good", run("--check", "example.com", z, "example.org", z)[0] == 1)
        for argv in ((), ("--port",), ("--port", "x", "a", z), ("--port", "65536", "a", z), ("--port", "0", "a", z), ("--nope", "a", z), ("example.com",), ("--tcp-idle", "0", "a", z)):
            code, _, err = run(*argv)
            hold(f"a wrong command line: {' '.join(argv).replace(t + '/', '')}", code == 2, (code, err))
        code, _, err = run("--listen", "192.0.2.1", "--port", "5353", "example.com", z)
        hold("an address that is not here", code == 1 and "192.0.2.1 port 5353" in err, (code, err))
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
            s.bind(("127.0.0.1", 0))
            code, _, err = run("--listen", "127.0.0.1", "--port", str(s.getsockname()[1]), "example.com", z)
            hold("a port in use", code == 1 and "in use" in err, (code, err))
        code, _, err = run("--listen", "localhost", "--port", str(free_port()), "example.com", z)
        hold("a name is no address: nothing is resolved", code == 1, (code, err))


def over_tcp(d):
    with d.tcp() as s:
        s.sendall(frame(query("www.example.com")))
        return (answer(s) or b"?")[-1] == 80


def shared():
    with Server("--share-port") as a:
        port, zone = a.port, a.file
        b = subprocess.Popen([binary, "--listen", "127.0.0.1", "--port", str(port), "--share-port", "example.com", zone], stderr=subprocess.PIPE)
        b.stderr.readline()
        time.sleep(0.1)
        r = subprocess.run([binary, "--listen", "127.0.0.1", "--port", str(port), "example.com", zone], capture_output=True, text=True, timeout=20)
        hold("--share-port: a server without it cannot join", r.returncode == 1 and "in use" in r.stderr, r.stderr)
        hold("--share-port: 100 clients of two servers are answered", all(a.ask(query("www.example.com", ident=k)) for k in range(100)))
        hold("--share-port: and 50 over TCP", all(over_tcp(a) for _ in range(50)))
        for how, state in (("udp", "07"), ("tcp", "0A")):  # (a UDP socket without a peer, a TCP listener)
            with open(f"/proc/net/{how}") as f:
                n = sum(l.split()[1].endswith(f":{port:04X}") and l.split()[3] == state for l in f)
            hold(f"--share-port: two sockets have the {how.upper()} port", n == 2, n)
        b.send_signal(signal.SIGTERM)
        hold("--share-port: when one ends the other serves everybody",
             b.wait(10) == 0 and all(a.ask(query("www.example.com", ident=k)) and over_tcp(a) for k in range(50)))


def as_root():
    if os.geteuid() != 0:
        print("skip --user and port 0: not root")
        return
    with Server("--user", "nobody") as d:
        nobody = pwd.getpwnam("nobody")
        with open(f"/proc/{d.p.pid}/status") as f:
            st = dict(l.split(":", 1) for l in f)
        hold("--user: every user and group id is its own",
             st["Uid"].split() == [str(nobody.pw_uid)] * 4 and st["Gid"].split() == [str(nobody.pw_gid)] * 4, (st["Uid"], st["Gid"]))
        hold("--user: no other groups, no capability, no way back", st["Groups"].split() in ([], [str(nobody.pw_gid)])
             and int(st["CapEff"], 16) == 0 and int(st["CapPrm"], 16) == 0 and st["NoNewPrivs"].strip() == "1", (st["Groups"], st["CapEff"], st["CapPrm"]))
        hold("--user: it serves", d.ask(query("www.example.com")) is not None)
        d.write(ZONE.replace("192.0.2.80", "192.0.2.81"))
        d.p.send_signal(signal.SIGHUP)
        end = time.time() + 10
        while (d.ask(query("www.example.com")) or b"?")[-1] != 81 and time.time() < end:
            time.sleep(0.05)
        hold("--user: it reads a zone its user can read again", (d.ask(query("www.example.com")) or b"?")[-1] == 81, d.errors())
        # a request that says it is from port 0
        q = query("www.example.com")
        with socket.socket(socket.AF_INET, socket.SOCK_RAW, socket.IPPROTO_UDP) as raw, \
                socket.socket(socket.AF_INET, socket.SOCK_RAW, socket.IPPROTO_UDP) as ear:
            ear.settimeout(0.5)
            raw.sendto(struct.pack("!4H", 0, d.port, 8 + len(q), 0) + q, ("127.0.0.1", 0))
            back = False
            try:
                while True:
                    p = ear.recv(2048)
                    ihl = (p[0] & 15) * 4
                    back |= struct.unpack("!2H", p[ihl:ihl + 4]) == (d.port, 0)
            except TimeoutError:
                pass
            hold("a request from port 0 gets no answer", not back)
    with tempfile.NamedTemporaryFile("w") as z:
        z.write(ZONE)
        z.flush()
        r = subprocess.run([binary, "--port", str(free_port()), "--listen", "127.0.0.1", "--user", "no-such-user-here", "example.com", z.name],
                           capture_output=True, text=True, timeout=20)
        hold("--user: it does not serve as another user than the one named", r.returncode == 1 and "no-such-user-here" in r.stderr, r.stderr)


def main():
    basics()
    every_address()
    ipv6()
    limits()
    slow_reader()
    reload()
    rate()
    start()
    shared()
    if os.geteuid() == 0:
        as_root()
    print(f"server_test: {bad} failures")
    return 1 if bad else 0


sys.exit(main())
