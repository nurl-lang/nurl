#!/usr/bin/env python3
"""load_test.py DNSD [--seconds N] [--flood P] [--loss L]: the server under what the Internet sends.
DNSD is src/main.nu built. Needs nothing but Python and Linux's /proc.

At once, for N seconds: P packets a second, good, broken and random, over UDP
from thousands of addresses;
TCP clients that say nothing, that send a byte at a time, that ask and do
not read, that send noise in good and bad frames, and that reset; and the
zone read again every second. Beside them well-behaved clients ask one question
at a time over UDP and over TCP, and are what is measured.

Held: the server is alive and says nothing of memory; it holds no more memory
at the end than after the first fifth of the run; every TCP question of a
well-behaved client is answered, and at least 99% of the UDP ones (the kernel
may drop a packet when a socket's buffer is full); the slowest 1% of them take
less than --p99 milliseconds.

--loss L drops that part of all packets to and from the server (as root, by a
rule of iptables that is there for the run). Then only as many UDP questions
must be answered as the loss leaves, and TCP may take the time it needs."""
import argparse
import contextlib
import multiprocessing
import os
import random
import signal
import socket
import struct
import subprocess
import sys
import tempfile
import time

ZONE = """$ORIGIN example.com.
$TTL 300
@ SOA ns1 admin 1 2 3 4 5
@ NS ns1
ns1 A 192.0.2.53
*.w TXT any
long TXT "%s"
""" % '" "'.join(["x" * 250] * 8) + "".join(f"h{k} A 10.0.{k >> 8}.{k & 255}\n" for k in range(1000))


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


def query(name, t=1, ident=7):
    return (struct.pack("!6H", ident, 0, 1, 0, 0, 0) + b"".join(bytes([len(l)]) + l.encode() for l in name.split(".") if l)
            + b"\0" + struct.pack("!2H", t, 1))


def frame(q):
    return struct.pack("!H", len(q)) + q


def some_packet(r):
    q = bytearray(query(r.choice([f"h{r.randrange(1200)}", f"x{r.random()}.w", "long", "a.b.c"]) + ".example.com", r.choice([1, 16, 28, 255]), r.randrange(65536)))
    k = r.randrange(4)
    if k == 1:
        for _ in range(3):
            q[r.randrange(len(q))] = r.randrange(256)
    elif k == 2:
        q = bytearray(r.randbytes(r.randrange(0, 1400)))
    return bytes(q)


def flood(port, end, seed, rate):
    r = random.Random(seed)
    packets = [some_packet(r) for _ in range(5000)]
    due = time.time()
    while time.time() < end:
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
            # a source of its own: most of these addresses never read an answer
            s.bind((f"127.{r.randrange(1, 250)}.{r.randrange(250)}.{r.randrange(1, 250)}", 0))
            for _ in range(100):
                try:
                    s.sendto(r.choice(packets), ("127.0.0.1", port))
                except OSError:
                    pass
        due = max(due + 100 / rate, time.time() - 1)
        time.sleep(max(0, due - time.time()))


def slow_clients(port, end, seed):
    r = random.Random(seed)
    held = []
    while time.time() < end:
        try:
            s = socket.socket()
            s.bind((f"127.{r.randrange(1, 250)}.{r.randrange(250)}.{r.randrange(1, 250)}", 0))
            s.settimeout(0.5)
            s.connect(("127.0.0.1", port))
            held.append((s, r.randrange(5)))
        except OSError:
            s.close()
        for s, how in held:
            try:
                s.setblocking(False)
                if how == 1:
                    s.send(frame(query("h1.example.com"))[r.randrange(30):][:1])
                elif how == 2:
                    s.send(frame(query("long.example.com", 16)) * 20)
                elif how == 3:
                    s.send(r.choice([frame(some_packet(r)), r.randbytes(r.randrange(1, 3000))]))
                elif how == 4 and r.random() < 0.1:
                    s.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, struct.pack("ii", 1, 0))
                    s.close()
            except OSError:
                pass
        while len(held) > 100:
            held.pop(r.randrange(len(held)))[0].close()
        time.sleep(0.01)


def good_client(port, end, tcp, out, patience):
    r = random.Random(tcp)
    asked = 0
    took = []
    while time.time() < end:
        k = r.randrange(1000)
        q = query(f"h{k}.example.com", ident=asked & 0xFFFF)
        want = bytes([10, 0, k >> 8, k & 255])
        asked += 1
        t = time.perf_counter()
        try:
            with socket.socket(socket.AF_INET, socket.SOCK_STREAM if tcp else socket.SOCK_DGRAM) as s:
                s.settimeout(patience if tcp else 0.3 if patience > 3 else 3)
                # its own network, so the floods do not use its share up
                s.bind((f"127.{251 + tcp}.{r.randrange(250)}.{r.randrange(1, 250)}", 0))
                s.connect(("127.0.0.1", port))
                s.sendall(frame(q) if tcp else q)
                a = b""
                while len(a) < (2 + len(q) + 16 if tcp else 1):
                    b = s.recv(2048)
                    if not b:
                        break
                    a += b
            if a[2 if tcp else 0:][:2] == q[:2] and a.endswith(want):
                took.append(time.perf_counter() - t)
        except OSError:
            pass
        time.sleep(0.002)
    out.put((tcp, asked, took))


@contextlib.contextmanager
def loss(port, part):
    rules = [["OUTPUT", "-o", "lo", "-p", p, way, str(port), "-m", "statistic", "--mode", "random", "--probability", str(part), "-j", "DROP"]
             for p in ("udp", "tcp") for way in ("--dport", "--sport")] if part else []
    try:
        for r in rules:
            subprocess.run(["iptables", "-A", *r], check=True)
        yield
    finally:
        for r in rules:
            subprocess.run(["iptables", "-D", *r], check=True)


def rss(pid):
    with open(f"/proc/{pid}/status") as f:
        return next(int(l.split()[1]) for l in f if l.startswith("VmRSS"))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("dnsd")
    ap.add_argument("--seconds", type=float, default=20)
    ap.add_argument("--flood", type=float, default=30000, help="packets a second")
    ap.add_argument("--loss", type=float, default=0, help="part of the packets to drop, 0 to 1")
    ap.add_argument("--p99", type=float, default=100)
    o = ap.parse_args()
    bad = []
    with tempfile.TemporaryDirectory() as d:
        z = os.path.join(d, "z")
        with open(z, "w") as f:
            f.write(ZONE)
        port = free_port()
        err = open(os.path.join(d, "err"), "w+")
        p = subprocess.Popen([o.dnsd, "--listen", "127.0.0.1", "--port", str(port), "--tcp-idle", "20" if o.loss else "2", "example.com", z], stderr=err)
        workers = []
        try:
            with loss(port, o.loss):
                time.sleep(1)
                end = time.time() + o.seconds
                out = multiprocessing.Queue()
                crowd = [multiprocessing.Process(target=flood, args=(port, end, k, o.flood / 2)) for k in range(2)]
                crowd += [multiprocessing.Process(target=slow_clients, args=(port, end, k)) for k in range(2)]
                good = [multiprocessing.Process(target=good_client, args=(port, end, tcp, out, 30 if o.loss else 3)) for tcp in (0, 1)]
                for c in crowd + good:
                    workers.append(c)
                    c.start()
                seen = []
                while time.time() < end and p.poll() is None:
                    time.sleep(1)
                    p.send_signal(signal.SIGHUP)
                    seen.append(rss(p.pid))
                for _ in good:
                    tcp, asked, took = out.get(timeout=90)
                    took.sort()
                    name = "TCP" if tcp else "UDP"
                    if not took:
                        bad.append(f"{name}: no answer at all")
                        continue
                    p50, p99 = (took[int(len(took) * q)] * 1000 for q in (0.5, 0.99))
                    print(f"{name}: {asked} asked, {len(took)} answered, median {p50:.2f} ms, 99% within {p99:.2f} ms, slowest {took[-1] * 1000:.1f} ms")
                    through = (1 - o.loss) ** 2  # there and back; what is left of it by chance is within 5 standard deviations
                    if len(took) < (asked if tcp else 0.99 * asked * through - 5 * (asked * through * (1 - through)) ** 0.5):
                        bad.append(f"{name}: {asked - len(took)} questions of {asked} had no answer")
                    if p99 > o.p99 and not o.loss:
                        bad.append(f"{name}: slower than {o.p99} ms for 1%")
                for c in crowd + good:
                    c.join()
            early = seen[len(seen) // 5]
            print(f"memory: {early} KiB after a fifth of the run, {seen[-1]} KiB at its end, {max(seen)} KiB at most")
            with open(o.dnsd, "rb") as f:
                checked = b"__asan_init" in f.read()  # it keeps freed memory for a while
            if not checked and seen[-1] > early * 1.1 + 512:
                bad.append("memory grows")
            by_itself = p.poll() is not None
            if not by_itself:
                p.send_signal(signal.SIGTERM)
            if p.wait(20) != 0 or by_itself:
                bad.append(f"the server ended{' by itself' if by_itself else ''} with {p.returncode}")
            err.seek(0)
            said = err.read()
            if "Sanitizer" in said or "stay as they were" in said:
                bad.append(said[-3000:])
        finally:
            for c in workers:
                if c.is_alive():
                    c.terminate()
                    c.join()
            p.kill()
            p.wait()
            err.close()
    for b in bad:
        print("FAIL " + b)
    print(f"load_test: {len(bad)} failures")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
