#!/usr/bin/env python3
"""mutants.py: break the engine on purpose, and see that it is refused.

Each mutant is src/engine.nu's program with one memory mistake in it: a use
after free, a leak, an index nobody checks, a view of a buffer that has moved.
Two judges are asked, one without the other:

- nurlc, which must not compile it, with the reason given here;
- nurl-cert, which must not say `proved` of the memory claims. It gets the
  core IR nurlc would have compiled, mistake and all, so its answer does not
  rest on nurlc's.

A mistake that only `unsafe` code can make has two forms: without the word
nurlc refuses it; with it nurlc takes the author's word, and the certificate
must not.

usage: mutants.py [--only TEXT] (needs build/nurlc, build/nurl-cert, Lean and
formal/ built, as tests/certify_test.sh does)
"""
import argparse
import json
import os
import shutil
import subprocess
import sys
import tempfile

PKG = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ROOT = os.path.dirname(os.path.dirname(PKG))

GONE = "@ _gone sink ( Vec u ) v → i { ^ ( vec_len [u] v ) }\n\n@ main → i {"
READ = "@ z_data Zone z i k → i { ^ ?? ( vec_get [u] . z data k ) { T x → # i x F → 0 } }"
RAW = "@ z_data Zone z i k → i { : *u p ( vec_data [u] . z data ) ^ # i . p k }"
SAY = "            ( nurl_println ( string_data o ) )\n"
LOSE = "@ _lose sink String x → v { ( mem_forget x ) }\n\n@ main → i {"

# what is wrong; the file and its changes; what nurlc says of it (None: it takes it); what nurl-cert may say
MUTANTS = [
    ("use after free: the response buffer is given away, then written to again", "engine.nu",
     [("@ main → i {", GONE), ("            : String o ( put_hex out )\n", "            : i _g ( _gone out )\n            : String o ( put_hex out )\n")],
     "is used after it was moved", "refused"),
    ("a view of the response is read after the response has grown", "engine.nu",
     [("            : String o ( put_hex out )\n",
       "            : ( Slice u ) seen ( slice_from_vec [u] out )\n            ( vec_push [u] out 0 )\n            : i _b ( slice_byte seen 0 )\n            : String o ( put_hex out )\n")],
     "'seen' uses a view of 'out', which ended", "refused"),
    ("leak: the text of a response is forgotten, in unsafe code", "engine.nu",
     [("@ main → i {", "unsafe " + LOSE), (SAY, SAY + "            ( _lose o )\n")], None, "not proved"),
    ("the same without the word unsafe", "engine.nu",
     [("@ main → i {", LOSE), (SAY, SAY + "            ( _lose o )\n")], "only an 'unsafe' function may", None),
    ("an index nobody checks: the zone's bytes through a raw pointer, in unsafe code", "zone.nu", [(READ, "unsafe " + RAW)], None, "not proved"),
    ("the same without the word unsafe", "zone.nu", [(READ, RAW)], "only an 'unsafe' function may", None),
]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--only", default="")
    ap.add_argument("--nurlc", default=f"{ROOT}/build/nurlc")
    ap.add_argument("--nurl-cert", default=os.environ.get("NURL_CERT", f"{ROOT}/build/nurl-cert"))
    o = ap.parse_args()
    env = dict(os.environ, NURL_STDLIB=ROOT)
    bad = 0
    for what, file, changes, says, verdict in MUTANTS:
        if o.only not in what:
            continue
        with tempfile.TemporaryDirectory() as d:
            shutil.copytree(f"{PKG}/src", f"{d}/src")
            with open(f"{d}/src/{file}", encoding="utf-8") as f:
                text = f.read()
            for old, new in changes:
                assert text.count(old) == 1, f"{file} has changed: {old!r}"
                text = text.replace(old, new)
            with open(f"{d}/src/{file}", "w", encoding="utf-8") as f:
                f.write(text)
            r = subprocess.run([o.nurlc, "src/engine.nu"], cwd=d, env=env, capture_output=True, text=True)
            ok = (r.returncode == 0) if says is None else (r.returncode != 0 and says in r.stderr)
            print(f"{'ok  ' if ok else 'FAIL'} nurlc {'takes the word for it' if says is None else 'refuses it'}: {what}", flush=True)
            if not ok:
                print(r.stderr[:2000])
                bad += 1
            if verdict is None:
                continue
            # (`fast`: compiled code runs the same checker, not Lean's kernel, and it would say `validated`)
            r = subprocess.run([o.nurl_cert, "certify", "src/engine.nu", "--profile", "fast", "--out", f"{d}/m.cert",
                                "--nurlc", o.nurlc, "--formal", f"{ROOT}/formal", "--stdlib", ROOT], cwd=d, env=env, capture_output=True, text=True)
            said = {}
            if os.path.exists(f"{d}/m.cert/manifest.json"):
                with open(f"{d}/m.cert/manifest.json") as f:
                    said = {c["id"]: c["status"] for c in json.load(f)["claims"]}
            memory = [said.get(c, "none") for c in ("M.safe", "M.leak")]
            ok = r.returncode == 3 if verdict == "refused" else not {"proved", "validated"} & set(memory) and r.returncode in (0, 2, 3)
            print(f"{'ok  ' if ok else 'FAIL'} nurl-cert: {'the checker refuses it' if r.returncode == 3 else 'M.safe ' + memory[0] + ', M.leak ' + memory[1]}: {what}", flush=True)
            if not ok:
                print(r.stdout[-1500:], r.stderr[-1500:])
                bad += 1
    print(f"mutants: {bad} failures")
    return 1 if bad else 0


sys.exit(main())
