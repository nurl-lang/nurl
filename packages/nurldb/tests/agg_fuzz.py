#!/usr/bin/env python3
"""Aggregates over random tables, against Python's own numbers.

An aggregate deals the pages of a large table out to four threads and puts together
what they found; the answer must not show it. (Rows with 1,500 bytes beside the
rest make a table of 2,500 rows large.) SQLite is no judge of that: it adds
in 64 bits and gives up on the way to a sum that would fit. Python's integers have
no such edge, so a SUM of INTs is compared to the last digit, or must be refused
exactly where it does not fit. The tables have numbers at both ends of an INT, NULLs,
texts too long for a page, and rows that were deleted and changed.

    tests/agg_fuzz.py NURLDB [ROUNDS] [SEED]
"""
import math, os, random, shutil, signal, subprocess, sys, tempfile

DB = os.path.abspath(sys.argv[1])
ROUNDS = int(sys.argv[2]) if len(sys.argv) > 2 else 20
SEED = int(sys.argv[3]) if len(sys.argv) > 3 else 1
R = random.Random(SEED)
TOP = 2**63
TYPES = {"id": "INT PRIMARY KEY", "a": "INT", "b": "INT", "c": "REAL", "k": "BOOL", "s": "TEXT", "z": "TEXT", "pad": "TEXT"}
fails = asked = refused = 0


def fail(what):
    global fails
    fails += 1
    if fails <= 8:
        print("FAIL", what[:900])


LIVE = []  # the processes started: none is left behind, however this ends


def no_answer(*_):
    raise SystemExit("FAIL: nurldb has not answered for five minutes")


signal.signal(signal.SIGALRM, no_answer)


def end_all():
    signal.alarm(0)
    for p in LIVE:
        p.kill()
        p.wait()


class Shell:
    """nurldb's shell: a statement in, its text out."""

    def __init__(self, path):
        self.p = subprocess.Popen([DB, path], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        LIVE.append(self.p)
        self.marks = 0
        self.ask("SELECT 1")

    def ask(self, sql):
        self.marks += 1
        mark = f"mark{self.marks}x"
        signal.alarm(300)
        self.p.stdin.write(f"{sql};\nSELECT '{mark}';\n".encode())
        self.p.stdin.flush()
        out = b""
        while True:
            line = self.p.stdout.readline()
            if not line:
                raise SystemExit(f"nurldb ended after: {sql}\n{out.decode()[-400:]}")
            if mark.encode() in line:
                self.p.stdout.readline()  # (1 row)
                break
            out += line
        signal.alarm(0)
        # (The mark's own heading and rule are at the end.)
        return "\n".join(out.decode().split("\n")[:-3]).replace("nurldb> ", "") + "\n"

    def close(self):
        self.p.stdin.close()
        self.p.wait()


def rows_of(text):
    """The rows in what the shell printed; None where it printed none."""
    lines = text.split("\n")
    at = next((i for i, l in enumerate(lines) if l and set(l) <= set("-+")), None)
    if at is None:
        return None
    out = []
    for l in lines[at + 1:]:
        if l.startswith("(") and "row" in l:
            break
        out.append(tuple(c.strip() for c in l.split(" | ")))
    return out


def literal(v):
    if v is None:
        return "NULL"
    if isinstance(v, bool):
        return "TRUE" if v else "FALSE"
    return f"'{v}'" if isinstance(v, str) else f"{v:.6f}" if isinstance(v, float) else str(v)


def ints():
    """How a column's numbers are made: small, any, or at the ends of an INT."""
    return R.choice([
        lambda: R.randrange(-5, 6),
        lambda: R.randrange(-(10**12), 10**12),
        lambda: R.choice([TOP - 1, 1 - TOP, 0, 1, -1, TOP // 2, -(TOP // 2), R.randrange(1 - TOP, TOP)]),
    ])


def some_row(key, a, b, nulls, long_ones):
    made = {
        "a": a,
        "b": b,
        "c": lambda: R.randrange(-4 * 10**6, 4 * 10**6) / 4,
        "k": lambda: R.random() < 0.5,
        "s": lambda: R.choice(["x", "yy", "ä", f"row {R.randrange(9)}"]),
        "z": lambda: "q" * R.choice([1, 2000, 9000, 20000]) + str(R.randrange(3)) if R.random() < long_ones else f"z{R.randrange(5)}",
    }
    return {"id": key, **{c: None if R.random() < nulls else f() for c, f in made.items()}}


WHERE = [
    ("", lambda x: True),
    ("", lambda x: True),
    (" WHERE a > 0", lambda x: x["a"] is not None and x["a"] > 0),
    (" WHERE s = 'x'", lambda x: x["s"] == "x"),
    (" WHERE b = 1 AND a < 3", lambda x: x["b"] == 1 and x["a"] is not None and x["a"] < 3),
    (" WHERE k", lambda x: x["k"] is True),
    (" WHERE c > 0.0 OR b = 2", lambda x: (x["c"] is not None and x["c"] > 0) or x["b"] == 2),
    (" WHERE z > 'q'", lambda x: x["z"] is not None and x["z"] > "q"),
    (" WHERE a IS NULL", lambda x: x["a"] is None),
    (" WHERE id < 100 AND s IS NOT NULL", lambda x: x["id"] < 100 and x["s"] is not None),
    (" WHERE FALSE", lambda x: False),
]


def answer(kind, col, rows):
    """The aggregate's value; OverflowError where it is no INT."""
    if col == "*":
        return len(rows)
    vals = [x[col] for x in rows if x[col] is not None]
    if kind == "COUNT":
        return len(vals)
    if not vals:
        return None
    if kind in ("MIN", "MAX"):
        by = (lambda t: t.encode()) if isinstance(vals[0], str) else None
        return min(vals, key=by) if kind == "MIN" else max(vals, key=by)
    if col == "c":
        total = math.fsum(vals)
        return total if kind == "SUM" else total / len(vals)
    total = sum(vals)
    if kind == "AVG":
        return float(total) / len(vals)
    if not -TOP <= total < TOP:
        raise OverflowError
    return total


def same(got, want):
    if want is None:
        return got in ("", "NULL", "null")
    if isinstance(want, bool):
        return got.lower() in (("true", "t", "1") if want else ("false", "f", "0"))
    if isinstance(want, float):
        # (The threads' parts are added in another order than Python's.)
        return math.isclose(float(got), want, rel_tol=1e-9, abs_tol=1e-6)
    return got == str(want)


def ask(sh, rows):
    global asked, refused
    by = R.sample(["b", "k", "s", "z", "a"], R.choice([0, 0, 1, 1, 2, 3]))
    aggs = []
    for _ in range(R.randrange(1, 5)):
        kind = R.choice(["COUNT", "SUM", "AVG", "MIN", "MAX"])
        cols = ["a", "b", "c", "id"] + {"COUNT": ["*", "k", "s", "z"], "MIN": ["s", "z"], "MAX": ["s", "z"]}.get(kind, [])
        aggs.append((kind, R.choice(cols)))
    where, holds = R.choice(WHERE)
    sql = f"SELECT {', '.join(by + [f'{k}({c})' for k, c in aggs])} FROM t{where}{' GROUP BY ' + ', '.join(by) if by else ''}"
    groups = {} if by else {(): []}
    for x in filter(holds, rows):
        groups.setdefault(tuple(x[c] for c in by), []).append(x)
    text = sh.ask(sql)
    got = rows_of(text)
    asked += 1
    try:
        want = [list(key) + [answer(k, c, xs) for k, c in aggs] for key, xs in groups.items()]
    except OverflowError:
        refused += 1
        if got is not None or "integer out of range" not in text:
            fail(f"{sql}: a sum that is no INT, and the answer is {text[:200]}")
        return
    if got is None:
        return fail(f"{sql}: {text[:200]}")
    if len(got) != len(want):
        return fail(f"{sql}: {len(got)} rows for {len(want)}")
    # Which group a row is of its key says; keys are compared as they are printed.
    left = {tuple("" if v is None else str(v).lower() if isinstance(v, bool) else str(v) for v in w[: len(by)]): w for w in want}
    for g in got:
        w = left.pop(tuple("" if v in ("NULL", "null") else v for v in g[: len(by)]), None)
        if w is None or not all(map(same, g[len(by):], w[len(by):])):
            return fail(f"{sql}: {g} for {w}")


work = tempfile.mkdtemp()
try:
    for r in range(ROUNDS):
        sh = Shell(f"{work}/{r}")
        cols = [c for c in TYPES if c not in ("id", "pad")]
        wide = R.random() < 0.4
        if wide:
            cols.append("pad")
        R.shuffle(cols)
        cols.insert(R.randrange(len(cols) + 1), "id")
        sh.ask(f"CREATE TABLE t ({', '.join(f'{c} {TYPES[c]}' for c in cols)})")
        a, b = ints(), R.choice([lambda: R.randrange(4), ints()])
        nulls, long_ones = R.choice([0, 0.1, 0.6]), R.choice([0, 0, 0.05])
        rows = [some_row(k, a, b, nulls, long_ones) for k in range(2500 if wide else R.choice([0, 1, 7, 60, 400, 2500]))]
        for x in rows:
            x["pad"] = "p" * 1500
        for k in range(0, len(rows), 50):
            sh.ask("INSERT INTO t VALUES " + ", ".join("(" + ", ".join(literal(x[c]) for c in cols) + ")" for x in rows[k:k + 50]))
        if R.random() < 0.5:
            m = R.randrange(2, 5)
            sh.ask(f"DELETE FROM t WHERE id % {m} = 0")
            rows = [x for x in rows if x["id"] % m]
        if R.random() < 0.3:
            sh.ask("UPDATE t SET s = 'new' WHERE b = 1")
            for x in rows:
                x["s"] = "new" if x["b"] == 1 else x["s"]
        for _ in range(40):
            ask(sh, rows)
        sh.close()
        shutil.rmtree(f"{work}/{r}", ignore_errors=True)
finally:
    end_all()
    shutil.rmtree(work, ignore_errors=True)
print(f"aggregates: {ROUNDS} rounds, {asked} queries, {refused} sums refused, {fails} failure(s)")
sys.exit(1 if fails else 0)
