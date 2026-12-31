#!/usr/bin/env python3
"""Every plan gives the same rows: random queries against SQLite.

Random tables (NULLs, many equal values, from no rows to some thousands, so that
both sides of every choice the planner makes are met) with random indexes, in
nurldb and in SQLite; then SELECTs with conditions, joins, ORDER BY up and down,
LIMIT and OFFSET, and UPDATEs and DELETEs between them. The rows must be the same
ones, in the order asked for; and the pages of a query, put together, must be the
rows of the query without a LIMIT, each once: also where rows are alike.

    tests/plan_fuzz.py NURLDB [ROUNDS] [SEED]
"""
import os, random, shutil, signal, sqlite3, subprocess, sys, tempfile

DB = os.path.abspath(sys.argv[1])
ROUNDS = int(sys.argv[2]) if len(sys.argv) > 2 else 20
SEED = int(sys.argv[3]) if len(sys.argv) > 3 else 1
R = random.Random(SEED)
fails = 0
plans = {}


def fail(what):
    global fails
    fails += 1
    if fails <= 8:
        print("FAIL", what)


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
        end = mark.encode()
        while True:
            line = self.p.stdout.readline()
            if not line:
                raise SystemExit(f"nurldb ended after: {sql}\n{out.decode()[-400:]}")
            if end in line:
                self.p.stdout.readline()  # (1 row)
                break
            out += line
        signal.alarm(0)
        # (The mark's own heading and rule are at the end.)
        return "\n".join(out.decode().split("\n")[:-3]) + "\n"

    def rows(self, sql):
        text = self.ask(sql)
        lines = text.replace("nurldb> ", "").split("\n")
        at = next((i for i, l in enumerate(lines) if l and set(l) <= set("-+")), None)
        if at is None:
            return text
        out = []
        for l in lines[at + 1:]:
            if l.startswith("(") and "row" in l:
                break
            out.append(tuple(c.strip() for c in l.split(" | ")))
        return out

    def close(self):
        self.p.stdin.close()
        self.p.wait()


def value(kind):
    if R.random() < 0.12:
        return None
    if kind == "INT":
        return R.choice([R.randrange(5), R.randrange(5), R.randrange(-300, 300), R.randrange(100000)])
    if kind == "REAL":
        return R.randrange(-20, 20) / 4 or 0.0
    return R.choice(["", "a", "ab", "b", "x" * 40]) + (str(R.randrange(60)) if R.random() < 0.7 else "")


def lit(v):
    return "NULL" if v is None else "'" + v + "'" if isinstance(v, str) else repr(v)


def text(v):
    return "NULL" if v is None else str(int(v)) if isinstance(v, float) and v == int(v) else str(v)


def key(v):
    return (0, 0) if v is None else (1, v)


KINDS = {"id": "INT", "a": "INT", "b": "INT", "c": "REAL", "s": "TEXT"}


def condition(t, simple=False):
    def one():
        c = R.choice(list(KINDS))
        k = R.random()
        if k < 0.1 and not simple:
            return f"{t}{c} IS {R.choice(['', 'NOT '])}NULL"
        v = value(KINDS[c])
        if v is None:
            v = 1 if KINDS[c] != "TEXT" else "a"
        return f"{t}{c} {R.choice(['=', '=', '<', '>', '<=', '>='])} {lit(v)}"
    return " AND ".join(one() for _ in range(R.choice([1, 1, 2, 3])))


for r in range(ROUNDS):
    work = tempfile.mkdtemp(prefix="nurldb-plans.")
    try:
        db, lite = Shell(os.path.join(work, "db")), sqlite3.connect(":memory:")

        def both(sql):
            out = db.ask(sql)
            n = lite.execute(sql).rowcount
            if "rror" in out or "nurldb:" in out:
                fail(f"round {r}: {sql[:200]}: {out[-200:]}")
            return out, n

        for t in ("t", "u"):
            both(f"CREATE TABLE {t} (id INT PRIMARY KEY, a INT, b INT, c REAL, s TEXT)")
            for k in range(R.randrange(4)):
                cols = R.sample(["a", "b", "c", "s"], R.choice([1, 1, 2, 3]))
                both(f"CREATE INDEX {t}{k} ON {t} ({', '.join(cols)})")
            ids = R.sample(range(100000), R.choice([0, 1, 20, 200, 255, 257, 1500, 4000]))
            for at in range(0, len(ids), 200):
                both(f"INSERT INTO {t} VALUES " + ", ".join(f"({i}, {', '.join(lit(value(KINDS[c])) for c in 'abcs')})" for i in ids[at:at + 200]))
        for q in range(40):
            k = R.random()
            if k < 0.12:
                t = R.choice("tu")
                sql = R.choice([f"UPDATE {t} SET {R.choice(['a = a + 1', 'b = a, a = b', 's = NULL', 'c = c + 0.25, a = 3'])} WHERE {condition('')}",
                                f"DELETE FROM {t} WHERE {condition('')} AND id < {R.randrange(100000)}"])
                out, n = both(sql)
                if f" {n}\n" not in out.replace("nurldb> ", ""):
                    fail(f"round {r}: {sql}: {out!r} for {n}")
                continue
            join = k < 0.45
            where = ""
            if join:
                on = R.choice(["x.a = y.a", "x.a = y.id", "x.id = y.a", "x.s = y.s", "x.b = y.b AND x.a = y.a", "x.id = y.id", "x.c = y.c", "x.a = y.c"])
                source = f"t x JOIN u y ON {on}"
                if R.random() < 0.8:
                    where = " WHERE " + " AND ".join(filter(None, [condition("x.") if R.random() < 0.8 else "", condition("y.") if R.random() < 0.4 else ""]))
                    where = "" if where == " WHERE " else where
                cols = ["x.id", "x.a", "x.s", "y.id", "y.a", "y.b"]
            else:
                source = R.choice("tu")
                where = f" WHERE {condition('')}" if R.random() < 0.5 else ""
                cols = ["id", "a", "b", "c", "s"]
            down = R.random() < 0.5
            order = [(c, down if R.random() < 0.8 else R.random() < 0.5) for c in R.sample(cols, R.choice([1, 1, 1, 2, 3]))]
            by = " ORDER BY " + ", ".join(c + (" DESC" if d else "") for c, d in order)
            sql = f"SELECT {', '.join(cols)} FROM {source}{where}{by}"
            want = lite.execute(sql + " LIMIT 60000").fetchall()
            if len(want) > 20000:
                continue
            got = db.rows(sql)
            shown = [tuple(text(v).strip() for v in row) for row in want]
            if not isinstance(got, list) or sorted(got) != sorted(shown):
                fail(f"round {r}: {sql}: {len(got) if isinstance(got, list) else got[-200:]} rows for {len(want)}" + (f", not {[x for x in got if x not in shown][:2]} but {[x for x in shown if x not in got][:2]}" if isinstance(got, list) else ""))
                continue
            at = [cols.index(c) for c, _ in order]
            if [tuple(row[i] for i in at) for row in got] != [tuple(row[i] for i in at) for row in shown]:
                fail(f"round {r}: {sql}: not in order")
                continue
            # The pages of it, small ones and ones that lie beyond what an index is
            # used for.
            size = R.choice([1, 3, 10, 100, 700, 1000, 1001])
            for offset in {0, size, R.randrange(len(want) + 2), max(0, 1000 - size), 1000}:
                page = db.rows(f"{sql} LIMIT {size} OFFSET {offset}")
                if page != got[offset:offset + size]:
                    fail(f"round {r}: {sql} LIMIT {size} OFFSET {offset}: not that part of the whole")
                    break
            plan = db.ask(f"EXPLAIN {sql} LIMIT {size}")
            for name in ("Index Join", "Hash Join", "Nested Loop", "Backward", "Index Scan", "Seq Scan", "Sort, the first"):
                plans[name] = plans.get(name, 0) + (name in plan)
        db.close()
    finally:
        end_all()
        shutil.rmtree(work, ignore_errors=True)
print(f"plans: {ROUNDS} rounds, {fails} failure(s); met: " + ", ".join(f"{k} {v}" for k, v in sorted(plans.items())))
sys.exit(1 if fails else 0)
