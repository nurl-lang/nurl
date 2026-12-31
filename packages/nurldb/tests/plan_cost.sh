#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  tests/plan_cost.sh — what a statement costs in a table of 4n rows against one
#  of n, in instructions beyond those of `SELECT 1`: no clock, and nearly the
#  same on every run. A statement that needs some rows and has an index costs the
#  same in both; one that reads the table four times as much. The limits are 1.6
#  and 4.6. Then what a statement that reads all of the table costs for each row.
#
#    tests/plan_cost.sh NURLDB
#
#  Needs valgrind.
# ============================================================
set -u
command -v valgrind >/dev/null 2>&1 || { echo "plan_cost: needs valgrind, skipped"; exit 0; }
DB="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
WORK="$(mktemp -d -t nurldb-cost.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT

fill() { # DIR ROWS
    { echo "CREATE TABLE t (id INT PRIMARY KEY, a INT, b INT, s TEXT);"
      echo "CREATE INDEX by_b ON t (b, id);"
      awk -v n="$2" 'BEGIN { for (k = 0; k < n; k += 100) { printf "INSERT INTO t VALUES "; for (j = k; j < k + 100; j++) printf "%s(%d, %d, %d, '"'"'row %d'"'"')", (j > k ? ", " : ""), j, (j * 7919) % n, j % 50, j; print ";" } }'
    } | "$DB" "$1" >/dev/null
}
count() { # DIR STATEMENT
    rm -rf "$WORK/copy"; cp -r "$1" "$WORK/copy"
    valgrind --tool=callgrind --callgrind-out-file=/dev/null "$DB" "$WORK/copy" -c "$2" 2>&1 >"$WORK/out" | sed -n 's/.*Collected : *//p'
}
fill "$WORK/n" 3000; fill "$WORK/4n" 12000
base1=$(count "$WORK/n" "SELECT 1"); base2=$(count "$WORK/4n" "SELECT 1")
fails=0
while IFS='|' read -r limit sql; do
    [ -n "$sql" ] || continue
    a=$(count "$WORK/n" "$sql"); b=$(count "$WORK/4n" "$sql")
    if grep -q ERROR "$WORK/out" || ! [[ "${a:-} ${b:-}" =~ ^[0-9]+\ [0-9]+$ ]]; then echo "FAIL $sql: $(head -1 "$WORK/out")"; fails=$((fails + 1)); continue; fi
    a=$((a - base1)); b=$((b - base2))
    # (Under a million is some rows: there a page more or less counts for much.)
    if [ "$b" -gt $((a * limit / 100)) ] && [ "$b" -gt 1000000 ]; then echo "FAIL $sql: 3000 to 12000 rows: $a → $b instructions"; fails=$((fails + 1))
    else echo "ok   $sql: $a → $b"; fi
done <<'E2'
160|SELECT s FROM t WHERE id = 77
160|SELECT id FROM t ORDER BY id LIMIT 10
160|SELECT id FROM t ORDER BY id DESC LIMIT 10
160|SELECT id FROM t WHERE id > 1000 ORDER BY id LIMIT 10
160|SELECT id FROM t WHERE b = 7 ORDER BY id DESC LIMIT 10
160|SELECT x.s, y.s FROM t x JOIN t y ON x.a = y.id WHERE x.id = 77
160|SELECT x.s, y.s FROM t x JOIN t y ON x.a = y.id WHERE x.id > 100 AND x.id < 120 ORDER BY x.id
160|EXPLAIN SELECT x.s, y.s FROM t x JOIN t y ON x.a = y.b
160|SELECT COUNT(*) FROM t x JOIN t y ON x.b = y.b WHERE x.id < 20 AND y.id = 77
160|SELECT COUNT(*) FROM t x JOIN t y ON x.b = y.b WHERE x.id < 20 AND y.id > 70 AND y.id < 90
460|SELECT COUNT(*) FROM t x JOIN t y ON x.b = y.b WHERE x.id < 200 AND y.a = 77
160|UPDATE t SET a = 1 WHERE id = 5
160|DELETE FROM t WHERE id = 5
460|SELECT id FROM t ORDER BY a LIMIT 10
460|SELECT id FROM t ORDER BY s
460|SELECT count(*) FROM t x JOIN t y ON x.a = y.id
460|UPDATE t SET a = a + 1
E2
while IFS='|' read -r limit sql; do
    [ -n "$sql" ] || continue
    a=$(count "$WORK/n" "$sql"); b=$(count "$WORK/4n" "$sql")
    each=$(((b - a - base2 + base1) / 9000))
    if [ "$each" -gt "$limit" ] || [ "$each" -lt 20 ]; then echo "FAIL $sql: $each instructions a row, $limit allowed"; fails=$((fails + 1))
    else echo "ok   $sql: $each a row"; fi
done <<'E2'
900|SELECT COUNT(*) FROM t
1200|SELECT SUM(a) FROM t
900|SELECT COUNT(*) FROM t WHERE a = -1
1300|SELECT COUNT(s) FROM t WHERE a < 0
3500|SELECT b, SUM(a), COUNT(*) FROM t GROUP BY b
E2
[ "$fails" = 0 ] || { echo "plan_cost: $fails failure(s)"; exit 1; }
echo "plan_cost: 22 statements"
