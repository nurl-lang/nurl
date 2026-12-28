#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""bench/real/gen_data.py - the input files of bench/real/*.nu.

Deterministic (its own LCG, no `random`), so two machines read the same
bytes. Usage: gen_data.py OUTDIR
"""
import os
import sys

M = (1 << 64) - 1


class Lcg:
    def __init__(self, seed):
        self.x = seed

    def next(self, n):
        self.x = (self.x * 6364136223846793005 + 1442695040888963407) & M
        return (self.x >> 33) % n


WORDS = """time year people way day man thing woman life child world school state family
student group country problem hand part place case week company system program question
work government number night point home water room mother area money story fact month lot
right study book eye job word business issue side kind head house service friend father
power hour game line end member law car city community name president team minute idea
kid body information back parent face others level office door health person art war
history party result change morning reason research girl guy moment air teacher force
education""".split()


def access_log(path, lines):
    r = Lcg(1)
    methods = ["GET"] * 7 + ["POST"] * 2 + ["PUT"]
    paths = ["/api/%s/%s" % (WORDS[i % len(WORDS)], WORDS[(i * 7 + 3) % len(WORDS)])
             for i in range(400)]
    agents = ["Mozilla/5.0 (X11; Linux x86_64) Gecko/20100101 Firefox/128.0",
              "curl/8.5.0", "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) Safari/605.1.15",
              "Go-http-client/2.0"]
    with open(path, "w") as f:
        out = []
        for i in range(lines):
            p = paths[min(r.next(400), r.next(400))]
            st = 200 if r.next(20) else [301, 404, 500, 503][r.next(4)]
            sec = i // 40
            out.append('10.%d.%d.%d - - [12/Mar/2026:%02d:%02d:%02d +0000] "%s %s?id=%d HTTP/1.1" '
                       '%d %d "-" "%s" %d\n'
                       % (r.next(4), r.next(256), r.next(256), sec // 3600 % 24, sec // 60 % 60,
                          sec % 60, methods[r.next(10)], p, r.next(100000), st, r.next(60000),
                          agents[r.next(4)], r.next(3000)))
            if len(out) == 10000:
                f.write("".join(out))
                out = []
        f.write("".join(out))


def orders_csv(path, rows):
    r = Lcg(2)
    with open(path, "w") as f:
        f.write("order_id,customer,product,qty,unit_price,country,date,comment\n")
        out = []
        for i in range(rows):
            c = r.next(8)
            comment = ('"%s, %s"' % (WORDS[r.next(100)], WORDS[r.next(100)]) if c == 0
                       else "" if c < 4 else WORDS[r.next(100)])
            out.append("%d,cust-%05d,sku-%04d,%d,%d.%02d,%s,2026-%02d-%02d,%s\n"
                       % (i, r.next(20000), r.next(2000), 1 + r.next(20), r.next(500), r.next(100),
                          ["FI", "SE", "NO", "DK", "EE", "DE", "FR", "US"][r.next(8)],
                          1 + r.next(12), 1 + r.next(28), comment))
        f.write("".join(out))


def events_json(path, n):
    r = Lcg(3)
    with open(path, "w") as f:
        out = []
        for i in range(n):
            tags = ",".join('"%s"' % WORDS[r.next(100)] for _ in range(r.next(5)))
            out.append('{"id":%d,"type":"%s","user":{"name":"%s %s","email":"%s%d@example.com",'
                       '"age":%d},"score":%d.%04d,"active":%s,"tags":[%s],"note":%s}'
                       % (i, ["click", "view", "purchase", "refund"][r.next(4)],
                          WORDS[r.next(100)].title(), WORDS[r.next(100)].title(),
                          WORDS[r.next(100)], r.next(10000), 18 + r.next(60), r.next(1000),
                          r.next(10000), ["true", "false"][r.next(2)], tags,
                          ["null", '"plain text"', '"quote \\"%s\\" and\\nline"' % WORDS[r.next(100)],
                           '"caf\\u00e9"'][r.next(4)]))
        f.write('{"version":3,"events":[\n' + ",\n".join(out) + "\n]}\n")


def text_file(path, words):
    r = Lcg(4)
    with open(path, "w") as f:
        out = []
        for i in range(words):
            w = WORDS[min(r.next(100), r.next(100))]
            k = r.next(16)
            if k == 0:
                w = w.title()
            if k == 1:
                w = "%s%d" % (w, r.next(5000))
            out.append(w + (".\n" if r.next(12) == 0 else ", " if r.next(9) == 0 else " "))
        f.write("".join(out))


def main():
    d = sys.argv[1]
    os.makedirs(d, exist_ok=True)
    for name, make, n in (("access.log", access_log, 400000), ("orders.csv", orders_csv, 400000),
                          ("events.json", events_json, 100000), ("text.txt", text_file, 4000000)):
        p = os.path.join(d, name)
        if not os.path.exists(p):
            make(p + ".tmp", n)
            os.rename(p + ".tmp", p)
        print("%s %d bytes" % (p, os.path.getsize(p)))


if __name__ == "__main__":
    main()
