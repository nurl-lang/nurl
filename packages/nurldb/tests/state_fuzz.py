#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""Two tables that live, against SQLite.

plan_fuzz.py asks many ways for the same rows; this one changes them: INSERT,
UPDATE and DELETE by any condition, transactions that end either way, a
CHECKPOINT, the process closed or killed and the files opened again, among
queries of every kind (joins, groups, DISTINCT, pages). Keys are short, or some
of them as long as an index takes. After each statement both must have done the
same, and at the end hold the same.

    tests/state_fuzz.py NURLDB [ROUNDS] [SEED]
"""
import os, random, shutil, signal, sqlite3, subprocess, sys, tempfile

DB = os.path.abspath(sys.argv[1])
ROUNDS = int(sys.argv[2]) if len(sys.argv) > 2 else 20
SEED = int(sys.argv[3]) if len(sys.argv) > 3 else 1
R = random.Random(SEED)
KINDS = {"id": "INT", "k": "INT", "a": "INT", "b": "INT", "c": "REAL", "s": "TEXT", "f": "BOOL"}
LARGEST = 9223372036854775807
long_text = 40
fails = 0


def fail(what):
    global fails
    fails += 1
    if fails <= 6:
        print(f"FAIL seed {SEED}", what[:1500], flush=True)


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
    """nurldb on a directory, a statement at a time."""

    def __init__(self, path):
        self.path, self.marks = path, 0
        self.start()

    def start(self):
        self.p = subprocess.Popen([DB, self.path], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        LIVE.append(self.p)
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
                raise SystemExit(f"FAIL seed {SEED}: nurldb ended with {self.p.wait()} after: {sql[:1500]}\n{out.decode()[-400:]}")
            if mark.encode() in line and b"ERROR" not in line:
                self.p.stdout.readline()
                break
            out += line
        signal.alarm(0)
        return ("\n".join(out.decode().split("\n")[:-3]) + "\n").replace("nurldb> ", "")

    def rows(self, sql):
        """The rows as text, or the message where there are none."""
        said = self.ask(sql)
        lines = said.split("\n")
        at = next((i for i, l in enumerate(lines) if l and set(l) <= set("-+")), None)
        if at is None:
            return said
        out = []
        for line in lines[at + 1:]:
            if line.startswith("(") and "row" in line:
                break
            out.append(tuple(c.strip() for c in line.split(" | ")))
        return out

    def again(self, kill):
        self.p.kill() if kill else self.p.stdin.close()
        self.p.wait()
        self.start()


def value(kind):
    if R.random() < 0.12:
        return None
    if kind == "INT":
        return R.choice([R.randrange(5), R.randrange(5), R.randrange(-300, 300), R.randrange(100000), R.randrange(100000)] + ([LARGEST, -LARGEST] if R.random() < 0.05 else []))
    if kind == "REAL":
        return R.choice([R.randrange(-20, 20) / 4 or 0.0, float(R.randrange(4)), -0.0, 1048576.0, -0.25])
    if kind == "BOOL":
        return R.random() < 0.5
    return R.choice(["", "a", "ab", "b", "x" * 40, "A", "Ä", "é~", "x" * long_text, "%", "_"]) + (str(R.randrange(60)) if R.random() < 0.7 else "")


def literal(v):
    if v is None:
        return "NULL"
    if isinstance(v, bool):
        return "TRUE" if v else "FALSE"
    return f"'{v}'" if isinstance(v, str) else repr(v)


def shown(row, cols):
    """A row of SQLite's as nurldb prints it."""
    out = []
    for v, col in zip(row, cols):
        if v is None:
            out.append("NULL")
        elif col.endswith("f"):
            out.append("true" if v else "false")
        elif isinstance(v, float) and v == int(v) and abs(v) < 2**53:
            out.append(str(int(v)))
        else:
            out.append(str(v).strip())
    return tuple(out)


def condition(q):
    c = R.choice(list(KINDS))
    kind, col, k = KINDS[c], q + c, R.random()

    def v():
        x = None
        while x is None:
            x = value(kind)
        if kind == "INT" and R.random() < 0.1:
            return repr(R.choice([0.5, 2.0, 1.5, 99.5]))
        if kind == "REAL" and R.random() < 0.2:
            return str(R.randrange(4))
        return literal(x)

    if k < 0.07:
        return f"{col} IS {R.choice(['', 'NOT '])}NULL"
    if kind == "BOOL":
        return R.choice([f"{col} = {v()}", col, f"NOT {col}", f"{col} <> TRUE", f"{col} >= FALSE"])
    if k < 0.14:
        return f"{col} {R.choice(['', 'NOT '])}BETWEEN {v()} AND {v()}"
    if k < 0.21:
        return f"{col} {R.choice(['', 'NOT '])}IN ({v()}, {v()}, {R.choice(['NULL', v()])})"
    if k < 0.25 and kind == "TEXT":  # (`_` is a byte here and a character there)
        return f"{col} {R.choice(['', 'NOT '])}LIKE '{R.choice(['a%', '%b%', '%1', 'x%x%3', '%'])}'"
    op = R.choice(["=", "=", "=", "<", ">", "<=", ">=", "<>"])
    if k < 0.4:
        return f"{v()} {op} {col}"
    if k < 0.44:
        return f"NOT ({col} {op} {v()})"
    if k < 0.48:
        return f"({condition(q)} OR {condition(q)})"
    if k < 0.5:
        return f"{col} {op} NULL"
    if k < 0.53 and kind == "INT":
        return f"{q}a {op} {q}b"
    return f"{col} {op} {v()}"


def conditions(q):
    return " AND ".join(condition(q) for _ in range(R.choice([1, 1, 2, 3, 4])))


CHANGES = [("b = a, a = b", ""), ("s = NULL", ""), ("s = s || 'z'", "s < 'b'"), ("c = c + 0.25, a = 3", ""), ("f = NOT f", ""),
           ("a = 5 - a", "a > -1000 AND a < 10000000"), ("id = id + 1000000", "id < 1000000"), ("a = b, b = k", ""), ("c = a", "a < 100000"),
           ("c = c * 2", "c < 1000"), ("c = c * -1", ""), ("s = 'q'", ""), ("a = NULL, b = NULL", "")]
PARTNERS = ["x.a = y.a", "x.a = y.id", "x.id = y.a", "x.s = y.s", "x.b = y.b AND x.a = y.a", "y.id = x.id", "x.c = y.c", "x.a = y.c", "x.c = y.a",
            "y.b = x.a AND x.id < y.id", "x.a < y.a AND x.b = y.b", "x.a = y.a AND y.b > 3", "x.f = y.f AND x.a = y.a", "x.id = y.id OR x.a = y.a", "x.a = y.a + 1"]


class Round:
    def __init__(self, work):
        self.db = Shell(os.path.join(work, "db"))
        self.lite = sqlite3.connect(":memory:", isolation_level=None)
        self.lite.execute("PRAGMA case_sensitive_like=ON")
        self.open = False  # a transaction
        self.next = 200000

    def undo(self):
        """An error, or the end of the process, ends nurldb's transaction."""
        if self.open:
            self.lite.execute("ROLLBACK")
            self.open = False

    def beyond(self, got):
        """T: an INT that did not fit is an error here, where SQLite goes on with a REAL."""
        if isinstance(got, str) and "integer out of range" in got:
            self.undo()
            return True
        return False

    def both(self, sql):
        """F: they did not do the same."""
        said, err, n = self.db.ask(sql), None, 0
        try:
            n = self.lite.execute(sql).rowcount
        except sqlite3.Error as e:
            err = str(e)
        if ("ERROR" in said) != (err is not None):
            fail(f"{sql[:600]}: {said[-300:]!r}, SQLite: {err}")
            return False
        if err:
            self.undo()
        elif sql[:6] in ("INSERT", "UPDATE", "DELETE") and f" {n}\n" not in said:
            fail(f"{sql[:600]}: {said!r} for {n}")
            return False
        return True

    def tables(self):
        for t in "tu":
            key = R.choice(["id INT PRIMARY KEY", "id INT NOT NULL"])
            self.both(f"CREATE TABLE {t} ({key}, k INT, a INT, b INT, c REAL, s TEXT, f BOOL{', PRIMARY KEY (id)' if key.endswith('NULL') and R.random() < 0.5 else ''})")
            for n in range(R.randrange(5)):
                cols = R.sample(["id", "a", "b", "c", "s", "f"], R.choice([1, 1, 2, 2, 3]))
                self.both(f"CREATE {'UNIQUE ' if 'id' in cols and R.random() < 0.5 else ''}INDEX {t}{n} ON {t} ({', '.join(cols)})")
            ids = R.sample(range(100000), R.choice([0, 1, 20, 200, 256, 258, 1100, 3000]))
            for at in range(0, len(ids), 150):
                self.both(f"INSERT INTO {t} VALUES " + ", ".join(self.row(i, at + j) for j, i in enumerate(ids[at:at + 150])))

    def row(self, i, k):
        return f"({i}, {k}, " + ", ".join(literal(value(KINDS[c])) for c in "abcsf") + ")"

    def change(self):
        t, k = R.choice("tu"), R.random()
        if k < 0.35:
            rows = []
            for _ in range(R.choice([1, 3, 50, 300])):
                self.next += 1
                rows.append(self.row(R.randrange(200000) if R.random() < 0.02 else self.next, self.next))
            return self.both(f"INSERT INTO {t} VALUES " + ", ".join(rows))
        if k < 0.75:
            what, only = R.choice(CHANGES)
            return self.both(f"UPDATE {t} SET {what} WHERE {conditions('')}" + (f" AND {only}" if only else ""))
        return self.both(f"DELETE FROM {t} WHERE {conditions('')}" + (f" AND k < {R.randrange(100000)}" if R.random() < 0.5 else ""))

    def query(self):
        join = R.random() < 0.45
        if join:
            source = f"t x JOIN {R.choice('tu')} y ON {R.choice(PARTNERS)}"
            where = " AND ".join(filter(None, [R.random() < 0.8 and conditions("x."), R.random() < 0.6 and conditions("y.")]))
            cols = ["x.id", "x.a", "x.s", "y.id", "y.a", "y.b", "x.f", "y.c"]
        else:
            source, where, cols = R.choice("tu"), conditions("") if R.random() < 0.6 else "", list(KINDS)
        rest = f"{source}{' WHERE ' + where if where else ''}"
        if self.lite.execute(f"SELECT COUNT(*) FROM (SELECT 1 FROM {rest} LIMIT 12001)").fetchone()[0] > 12000:
            return
        if R.random() < 0.25:
            return self.groups(rest, "x." if join else "", ["x.a", "y.b", "x.s", "x.f"] if join else cols)
        few = R.random() < 0.2
        use = R.sample(cols, R.choice([1, 2, 3])) if few else cols
        order = [(c, R.random() < 0.5) for c in R.sample(use, min(len(use), R.choice([1, 1, 2, 3])))]
        if R.random() < 0.6:
            order = [(c, order[0][1]) for c, _ in order]
        by = ", ".join((c if few or R.random() < 0.7 else str(use.index(c) + 1)) + (" DESC" if d else "") for c, d in order)
        sql = f"SELECT {'DISTINCT ' if few else ''}{', '.join(use)} FROM {rest} ORDER BY {by}"
        want = [shown(row, use) for row in self.lite.execute(sql)]
        got = self.db.rows(sql)
        if self.beyond(got):
            return
        at = [use.index(c) for c, _ in order]
        if not isinstance(got, list) or sorted(got) != sorted(want) or [[x[i] for i in at] for x in got] != [[x[i] for i in at] for x in want]:
            return fail(f"{sql}: {len(got)} for {len(want)}, plan {self.db.rows('EXPLAIN ' + sql)}")
        for _ in range(3):  # (the rows that ORDER BY calls equal keep their order)
            size = R.choice([0, 1, 3, 10, 100, 500, 1000, 1001])
            start = R.choice([0, size, R.randrange(len(want) + 2), max(0, 1000 - size), 63, 64])
            page = f"{sql} LIMIT {size} OFFSET {start}"
            if self.db.rows(page) != got[start:start + size]:
                return fail(f"{page}: not that part of the whole, plan {self.db.rows('EXPLAIN ' + page)}")

    def groups(self, rest, q, cols):
        by = R.sample(cols, R.choice([0, 1, 1, 2]))
        items = by + R.sample(["COUNT(*)", f"COUNT({q}a)", f"SUM({q}b)", f"MIN({q}s)", f"MAX({q}c)", f"MIN({q}id)", f"SUM({q}c)", f"AVG({q}id)", f"MAX({q}id - 1)"], 2)
        having = R.choice(["", f" HAVING COUNT(*) > {R.randrange(4)}", f" HAVING MIN({q}id) > 500"]) if by else ""
        sql = f"SELECT {', '.join(items)} FROM {rest}{' GROUP BY ' + ', '.join(by) if by else ''}{having}"
        order = R.random() < 0.7
        if order:
            sql += " ORDER BY " + ", ".join((str(i + 1) if R.random() < 0.5 else item) + R.choice(["", " DESC"]) for i, item in enumerate(items))
            sql += f" LIMIT {R.choice([1, 3, 10])} OFFSET {R.choice([0, 2])}" if R.random() < 0.5 else ""
        try:
            want = [shown(row, items) for row in self.lite.execute(sql)]
        except sqlite3.OperationalError as e:  # (whether a sum fits depends on its way there)
            if "overflow" not in str(e):
                raise
            self.beyond(self.db.rows(sql))
            return
        got = self.db.rows(sql)
        if self.beyond(got):
            return
        if got != want if order else not isinstance(got, list) or sorted(got) != sorted(want):
            fail(f"{sql}: {str(got)[:300]} for {str(want)[:300]}")

    def step(self):
        k = R.random()
        if k < 0.05:
            self.both(R.choice(["COMMIT", "ROLLBACK"]) if self.open else "BEGIN")
            self.open = not self.open
        elif k < 0.07:
            self.undo()
            self.db.again(R.random() < 0.5)
        elif k < 0.08 and not self.open:
            self.db.ask("CHECKPOINT")
        elif k < 0.32:
            return self.change()
        else:
            self.query()
        return True


for r in range(ROUNDS):
    long_text = R.choice([40, 40, 150, 600, 950])
    work = tempfile.mkdtemp(prefix="nurldb-state.")
    try:
        it = Round(work)
        it.tables()
        for _ in range(60):
            if not it.step() or fails > 6:
                break
        if it.open:
            it.both("COMMIT")
        for t in "tu":
            got = it.db.rows(f"SELECT * FROM {t}")
            want = [shown(row, KINDS) for row in it.lite.execute(f"SELECT * FROM {t}")]
            if sorted(got) != sorted(want):
                fail(f"round {r}: the table {t} has {len(got)} rows for {len(want)}, or others")
    finally:
        end_all()
        shutil.rmtree(work, ignore_errors=True)
print(f"states: {ROUNDS} rounds, {fails} failure(s)")
sys.exit(1 if fails else 0)
