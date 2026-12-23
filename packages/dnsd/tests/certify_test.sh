#!/usr/bin/env bash
# certify_test.sh: the engine's certificate says exactly what README.md says.
#
# Builds src/engine.nu with `nurl --certify`, holds every status in the
# bundle to the README's table, runs `nurl verify` on the bundle and the
# binary, and asks `nurl-cert panics` for the points where the program can
# stop with an error. Needs the repository's toolchain (./build.sh),
# build/nurl-cert, Lean, formal/ built, and python3. OUT keeps the files.
set -euo pipefail
PKG="$(CDPATH= cd "$(dirname "$0")/.." && pwd)"
ROOT="$(CDPATH= cd "$PKG/../.." && pwd)"
OUT="${OUT:-$(mktemp -d)}"
export NURL_STDLIB="$ROOT" NURL_FORMAL="$ROOT/formal" NURL_CERT="${NURL_CERT:-$ROOT/build/nurl-cert}"
mkdir -p "$OUT"
OUT="$(CDPATH= cd "$OUT" && pwd)"  # nurl.sh runs from the package
cd "$PKG"

"$ROOT/nurl.sh" --certify src/engine.nu "$OUT/engine"

python3 - "$OUT/engine.cert" <<'PY'
import json, os, sys
d = sys.argv[1]
m = json.load(open(os.path.join(d, "manifest.json")))
bad = []


def hold(ok, what):
    print(("ok   " if ok else "FAIL ") + what)
    if not ok:
        bad.append(what)


claims = {c["id"]: c for c in m["claims"]}
hold(m["program"]["verdict"] == "accepted", "the checker accepts the program")
for c in ("M.safe", "M.leak", "N.cap"):
    hold(claims[c]["status"] == "proved", f"{c} is proved ({claims[c]['status']})")
hold(os.path.exists(os.path.join(d, "Elab.lean")), "Cert.elab is proved: the term is the one the kernel builds")
own = m["coverage"]["functions"]
rest = [f"{f['name']} {f['status']}" for f in own if f["status"] != "proved"]
hold(not rest, f"every function of the program is proved ({len(own)}): {', '.join(rest)}")
paths = [f"{f['name']} {f.get('binary')} {f.get('binary_reason')}" for f in own if f.get("binary") != "proved-path-model"]
hold(not paths, f"on every path of every function the LLVM IR releases what the model does {paths}")
ids = [r["id"] for r in m["ledger"]]
trusted = [i for i in ids if i.startswith("assumed-fn:") or i == "translation" or (i.startswith("unsafe-") and i != "unsafe-report")]
hold(not trusted, f"nothing is assumed and nothing is vouched for by hand {trusted}")
lib = [r["id"] for r in m["ledger"] if r["id"].startswith("lib-summary:") and not r["what"].endswith("[proved]")]
hold(not lib, f"every library summary it uses is proved {lib}")
may = {"stdio.in", "stdio.out", "stdio.err", "args", "fs.read", "panic"}
can = {c["class"] for c in m["capabilities"]["classes"]}
hold(can <= may, f"outside its memory it can only {sorted(may)} {sorted(can - may)}")
sys.exit(1 if bad else 0)
PY

"$ROOT/nurl.sh" verify "$OUT/engine.cert" --binary "$OUT/engine" > "$OUT/verify.txt" || { cat "$OUT/verify.txt"; echo "FAIL nurl verify"; exit 1; }
echo "ok   nurl verify: the bundle and the binary"

"$NURL_CERT" panics --foreign "$OUT/engine.cert/Program.core" > "$OUT/foreign"
"$ROOT/build/nurlc" --may-panic="$(paste -sd, "$OUT/foreign")" src/engine.nu > "$OUT/answers"
"$NURL_CERT" panics "$OUT/engine.cert/Program.core" "$OUT/answers" > "$OUT/panics.txt"
if grep -q '^F.defined: It never stops with an error' "$OUT/panics.txt"; then
    echo "ok   no point where it can stop with an error"
else
    cat "$OUT/panics.txt"; echo "FAIL a point where it can stop with an error"; exit 1
fi
