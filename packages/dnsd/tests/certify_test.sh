#!/usr/bin/env bash
# certify_test.sh [engine|server]...: each certificate says exactly what
# README.md says of it (default: both).
#
# Builds the program with `nurl --certify`, holds every status in the bundle
# and the list of what it assumes to the README, runs `nurl verify` on the
# bundle and the binary, and asks `nurl-cert panics` for the points where the
# program can stop with an error. Needs the repository's toolchain
# (./build.sh), build/nurl-cert, Lean, formal/ built, and python3. The
# server's certificate takes about 14 GB of memory. OUT keeps the files.
set -euo pipefail
PKG="$(CDPATH= cd "$(dirname "$0")/.." && pwd)"
ROOT="$(CDPATH= cd "$PKG/../.." && pwd)"
OUT="${OUT:-$(mktemp -d)}"
export NURL_STDLIB="$ROOT" NURL_FORMAL="$ROOT/formal" NURL_CERT="${NURL_CERT:-$ROOT/build/nurl-cert}"
mkdir -p "$OUT"
OUT="$(CDPATH= cd "$OUT" && pwd)"  # nurl.sh runs from the package
cd "$PKG"
[ $# -gt 0 ] || set -- engine server

one() {  # one program's certificate: its name, its source
    local name="$1" src="$2"
    echo "== $name ($src)"
    "$ROOT/nurl.sh" --certify "$src" "$OUT/$name"
    python3 - "$name" "$OUT/$name.cert" README.md <<'PY'
import json, os, re, sys
name, d, readme = sys.argv[1:]
m = json.load(open(os.path.join(d, "manifest.json")))
# what the server's certificate rests on beside the model: the README names
# each, between the two lines that start its table and the paragraph after it
text = open(readme, encoding="utf-8").read()
table = text.split("| call | what it is trusted for |")[1].split("\n\n")[0]
ASSUMED = {"engine": set(), "server": set(re.findall(r"`((?:host|nurl)_\w+)`", table))}
MAY = {"engine": {"stdio.in", "stdio.out", "stdio.err", "args", "fs.read", "panic"},
       "server": {"stdio.out", "stdio.err", "args", "fs.read", "net.listen", "net.io", "fd", "proc.signal", "proc.user", "clock", "random", "panic"}}
bad = []


def hold(ok, what):
    print(("ok   " if ok else "FAIL ") + what)
    if not ok:
        bad.append(what)


claims = {c["id"]: c for c in m["claims"]}
hold(m["program"]["verdict"] == "accepted", "the checker accepts the program")
for c in ("M.safe", "M.leak", "N.cap"):
    hold(claims[c]["status"] == "proved", f"{c}: its theorem is proved ({claims[c]['status']})")
hold(os.path.exists(os.path.join(d, "Elab.lean")), "Cert.elab is proved: the term is the one the kernel builds")
own = m["coverage"]["functions"]
rest = [f"{f['name']} {f['status']}" for f in own if f["status"] != "proved"]
hold(not rest, f"every function of the program is proved ({len(own)}): {', '.join(rest)}")
paths = [f"{f['name']} {f.get('binary')} {f.get('binary_reason')}" for f in own if f.get("binary") != "proved-path-model"]
hold(not paths, f"on every path of every function the LLVM IR releases what the model does {paths}")
ids = [r["id"] for r in m["ledger"]]
trusted = [i for i in ids if i.startswith("assumed-fn:") or i == "translation" or (i.startswith("unsafe-") and i != "unsafe-report")]
hold(not trusted, f"no function is assumed and nothing is vouched for by hand {trusted}")
lib = {r["id"].split(":")[1] for r in m["ledger"] if r["id"].startswith("lib-summary:") and not r["what"].endswith("[proved]")}
want = ASSUMED[name]
hold(lib == want, f"it assumes the {len(want)} runtime calls README.md names and no others: {sorted(lib - want)} not named, {sorted(want - lib)} not used")
for c in ("M.safe", "M.leak"):
    prem = {p.split(":")[1] for p in claims[c]["premises"] if p.startswith("lib-summary:")}
    hold(prem == want, f"{c} is {'conditional on them' if want else 'unconditional'} {sorted(prem ^ want)}")
can = {c["class"] for c in m["capabilities"]["classes"]}
hold(can <= MAY[name], f"outside its memory it can only {sorted(MAY[name])} {sorted(can - MAY[name])}")
sys.exit(1 if bad else 0)
PY
    "$ROOT/nurl.sh" verify "$OUT/$name.cert" --binary "$OUT/$name" > "$OUT/verify.txt" || { cat "$OUT/verify.txt"; echo "FAIL nurl verify"; exit 1; }
    echo "ok   nurl verify: the bundle and the binary"
    "$NURL_CERT" panics --foreign "$OUT/$name.cert/Program.core" > "$OUT/foreign"
    "$ROOT/build/nurlc" --may-panic="$(paste -sd, "$OUT/foreign")" "$src" > "$OUT/answers"
    "$NURL_CERT" panics "$OUT/$name.cert/Program.core" "$OUT/answers" > "$OUT/panics.txt"
    if grep -q '^F.defined: It never stops with an error' "$OUT/panics.txt"; then
        echo "ok   no point where it can stop with an error"
    else
        cat "$OUT/panics.txt"; echo "FAIL a point where it can stop with an error"; exit 1
    fi
}

for p in "$@"; do
    case "$p" in
        engine) one engine src/engine.nu ;;
        server) one server src/main.nu ;;
        *) echo "certify_test.sh: $p is neither engine nor server" >&2; exit 2 ;;
    esac
done
