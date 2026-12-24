#!/usr/bin/env python3
"""bench.py DNSD [--hosts N] [--seconds N]: queries a second, latency and memory
of dnsd, and of NSD and Knot where they are installed, over the same zone.

Each server has one process or worker, on the first core this program may use;
dnsperf asks from the others with 1200 queries under way. The servers run one after the other, three
rounds, and the middle one of each is printed. Response rate limiting is off in
all three. Needs dnsperf, taskset and at least 3 cores."""
import argparse
import os
import random
import re
import shutil
import statistics
import subprocess
import tempfile
import time


def write_zone(path, n):
    with open(path, "w") as f:
        f.write("$ORIGIN example.com.\n$TTL 3600\n@ IN SOA ns1 hostmaster 1 7200 3600 1209600 300\n@ NS ns1\n@ NS ns2\n@ MX 10 mail\n@ MX 20 mail2\n"
                '@ A 192.0.2.1\n@ AAAA 2001:db8::1\n@ TXT "v=spf1 mx -all"\n@ CAA 0 issue "ca.example.net"\nns1 A 192.0.2.53\nns1 AAAA 2001:db8::53\n'
                'ns2 A 198.51.100.53\nns2 AAAA 2001:db8:1::53\nmail A 192.0.2.25\nmail2 A 198.51.100.25\n*.wild A 192.0.2.80\n*.wild TXT "wild"\n'
                "sub NS ns1.sub\nsub NS ns2.sub\nns1.sub A 203.0.113.1\nns2.sub A 203.0.113.2\n")
        for i in range(n):
            f.write(f"h{i} A 10.{i >> 16 & 255}.{i >> 8 & 255}.{i & 255}\n")
            if i % 4 == 0:
                f.write(f"h{i} AAAA 2001:db8:{i >> 16:x}::{i & 0xffff:x}\n")
            if i % 8 == 0:
                f.write(f"w{i} CNAME h{i}\n")


def write_queries(path, n):
    r = random.Random(1)
    with open(path, "w") as f:
        for _ in range(100000):
            i, x = r.randrange(n), r.random()
            f.write((f"h{i}.example.com A" if x < 0.55 else f"h{i}.example.com AAAA" if x < 0.70 else f"w{i - i % 8}.example.com A" if x < 0.76
                     else f"nx{r.randrange(10 ** 6)}.example.com A" if x < 0.86 else f"a{i}.wild.example.com A" if x < 0.89
                     else f"x{i}.sub.example.com A" if x < 0.92 else "example.com " + r.choice(["MX", "NS", "SOA", "TXT"])) + "\n")


NSD = """server:
  server-count: 1
  ip-address: 127.0.0.1
  port: {port}
  do-ip6: no
  username: ""
  chroot: ""
  zonesdir: "{d}"
  database: ""
  pidfile: "{d}/nsd.pid"
  xfrdfile: "{d}/xfrd.state"
  zonelistfile: "{d}/zone.list"
  logfile: "{d}/nsd.log"
  minimal-responses: yes
  rrl-ratelimit: 0
remote-control:
  control-enable: no
zone:
  name: example.com
  zonefile: zone
"""
KNOT = """server:
  listen: 127.0.0.1@{port}
  udp-workers: 1
  tcp-workers: 1
  background-workers: 1
  rundir: {d}/run
database:
  storage: {d}/db
zone:
  - domain: example.com
    storage: {d}
    file: zone
    zonefile-sync: -1
"""


def memory(p):
    """Memory of a process and its children, what they share counted once, in MiB."""
    total = 0
    for pid in os.listdir("/proc"):
        if pid.isdigit():
            try:
                with open(f"/proc/{pid}/stat") as f:
                    parent = int(f.read().rsplit(")", 1)[1].split()[1])
                if int(pid) == p.pid or parent == p.pid:
                    with open(f"/proc/{pid}/smaps_rollup") as f:
                        total += sum(int(l.split()[1]) for l in f if l.startswith("Pss:"))
            except OSError:
                pass
    return total / 1024


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("dnsd")
    ap.add_argument("--hosts", type=int, default=10000)
    ap.add_argument("--seconds", type=int, default=5)
    ap.add_argument("--nsd", default=shutil.which("nsd"))
    ap.add_argument("--knotd", default=shutil.which("knotd"))
    o = ap.parse_args()
    core, *others = sorted(os.sched_getaffinity(0))
    if len(others) < 2:
        raise SystemExit("bench.py needs 3 cores: one for the server, two to ask")
    with tempfile.TemporaryDirectory() as d:
        write_zone(f"{d}/zone", o.hosts)
        write_queries(f"{d}/queries", o.hosts)
        os.makedirs(f"{d}/run")
        os.makedirs(f"{d}/db")
        port = random.randrange(20000, 30000)
        for name, text in (("nsd.conf", NSD), ("knot.conf", KNOT)):
            with open(f"{d}/{name}", "w") as f:
                f.write(text.format(d=d, port=port))
        servers = {"dnsd": [os.path.abspath(o.dnsd), "--listen", "127.0.0.1", "--port", str(port), "--rate", "0", "example.com", f"{d}/zone"]}
        if o.nsd:
            servers["NSD"] = [o.nsd, "-d", "-c", f"{d}/nsd.conf"]
        if o.knotd:
            servers["Knot"] = [o.knotd, "-c", f"{d}/knot.conf"]
        runs = {k: [] for k in servers}
        for _ in range(3):
            for name, argv in servers.items():
                p = subprocess.Popen(["taskset", "-c", str(core), *argv], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                try:
                    time.sleep(2 + o.hosts / 100000)
                    r = subprocess.run(["taskset", "-c", ",".join(map(str, others)), "dnsperf", "-s", "127.0.0.1", "-p", str(port), "-d", f"{d}/queries",
                                        "-l", str(o.seconds), "-c", "12", "-T", str(len(others)), "-q", "1200"], capture_output=True, text=True)
                    if p.poll() is not None or r.returncode != 0:
                        raise SystemExit(f"{name} ended with {p.poll()}, dnsperf with {r.returncode}: {r.stderr[-500:]}")
                    qps = float(re.search(r"Queries per second:\s+([\d.]+)", r.stdout)[1])
                    lat = float(re.search(r"Average Latency \(s\):\s+([\d.]+)", r.stdout)[1]) * 1000
                    lost = float(re.search(r"Queries lost:\s+\d+ \(([\d.]+)%\)", r.stdout)[1])
                    runs[name].append((qps, lat, lost, memory(p)))
                finally:
                    p.terminate()
                    p.wait()
        print(f"{o.hosts} hosts, one core, {o.seconds} s a run")
        for name, rs in runs.items():
            q = [statistics.median(x[k] for x in rs) for k in range(4)]
            print(f"  {name:5} {q[0]:9,.0f} queries/s   mean latency {q[1]:.2f} ms   lost {q[2]:.2f}%   {q[3]:.1f} MiB")


if __name__ == "__main__":
    main()
