#!/usr/bin/env python3
"""fuzz_sigs.py <module.wasm> <seed> (fuzz_diff.sh helper)

Rewrites the module so that every exported function, and nothing else, is
exported once, as f<index> (wasm-tools smith draws names no command line can carry) and grows a
memory or a table by a few units only (how far one may grow is each host's
own choice), and prints calls to make, one a line: flag<TAB>name<TAB>arguments. Two calls for
a function with parameters, drawn from the values that find edges. Flags:
I = all results i32/i64 (compare exactly), F = float or reference results
(compare the class only). A function with a reference parameter is left out.
"""
import random
import re
import subprocess
import sys

EDGES = {"i32": [0, 1, -1, 2, 7, 31, 32, 255, 65535, 65536, 2147483647, -2147483648],
         "i64": [0, 1, -1, 3, 63, 64, 4294967295, 4294967296, 2147483648, 9223372036854775807, -9223372036854775808],
         "f32": ["0", "-0", "1.5", "-1", "nan", "inf", "-inf", "2147483648", "1e-40"],
         "f64": ["0", "-0", "0.5", "-1.75", "nan", "-inf", "9223372036854775808", "4294967296.5", "1e-310"]}

path, r = sys.argv[1], random.Random(int(sys.argv[2]))
wat = subprocess.run(["wasm-tools", "print", path], capture_output=True, text=True, check=True).stdout
types, functype, seen, calls = {}, {}, set(), []
for m in re.finditer(r"^\s*\(type \(;(\d+);\) \(func(.*)\)\)\s*$", wat, re.M):
    types[int(m[1])] = [[t for g in re.findall(r"\(%s([^)]*)\)" % k, m[2]) for t in g.split()] for k in ("param", "result")]
for m in re.finditer(r"\(func \(;(\d+);\) \(type (\d+)\)", wat):
    functype[int(m[1])] = int(m[2])


def export(m):
    k = int(m[1])
    if k in seen:
        return ""
    seen.add(k)
    params, results = types[functype[k]]
    if all(t in EDGES for t in params):
        flag = "I" if all(t in ("i32", "i64") for t in results) else "F"
        for _ in range(2 if params else 1):
            calls.append("\t".join([flag, f"f{k}", " ".join(str(r.choice(EDGES[t])) for t in params)]))
    return f'(export "f{k}" (func {k}))'


wat = re.sub(r'\(export "(?:[^"\\]|\\.)*" \(func (\d+)\)\)', export, wat)
wat = re.sub(r'\(export "(?:[^"\\]|\\.)*" \((?!func )\w+ \d+\)\)', "", wat)  # one might be called f<index>
wat = re.sub(r"^(\s*)((?:memory|table)\.grow.*)$", r"\1i32.const 3\n\1i32.and\n\1\2", wat, flags=re.M)
subprocess.run(["wasm-tools", "parse", "-", "-o", path], input=wat, text=True, check=True)
print("\n".join(calls[:8]))
