"""Writes stdlib/std/uninorm.nu: python3 tools/gen_uninorm.py > stdlib/std/uninorm.nu

The data is that of Python's unicodedata; the committed file is from Unicode
15.0.0 (Python 3.12), as stdlib/std/unicat.nu is.
"""
import sys
import unicodedata as U

DIGITS = [c for c in range(35, 104) if not 92 <= c <= 96]  # no \ and no backtick
LINE = 96


def digits(v, n):
    out = ""
    for _ in range(n):
        out = chr(DIGITS[v % 64]) + out
        v //= 64
    assert v == 0
    return out


def text(s):
    return "\n".join(s[k:k + LINE] for k in range(0, len(s), LINE))


def hangul(c):
    return 0xAC00 <= c <= 0xD7A3


cps = [c for c in range(0x110000) if not 0xD800 <= c <= 0xDFFF and not hangul(c)]
canon = {c: U.normalize("NFD", chr(c)) for c in cps}
compat = {c: U.normalize("NFKD", chr(c)) for c in cps}
canon_map = {c: d for c, d in canon.items() if d != chr(c)}
compat_map = {c: d for c, d in compat.items() if d != canon[c]}

pool = ""  # every mapping's code points, each text once
for d in sorted(set(canon_map.values()) | set(compat_map.values()), key=lambda d: (-len(d), d)):
    if d not in pool:
        pool += d


def index(m):
    return "".join(digits(c, 3) + digits(pool.index(d), 3) + digits(len(d), 1) for c, d in sorted(m.items()))


classes = []
for c in cps:
    k = U.combining(chr(c))
    if not k:
        continue
    if classes and classes[-1][1] == c - 1 and classes[-1][2] == k:
        classes[-1][1] = c
    else:
        classes.append([c, c, k])

pairs = {}
for c in canon_map:
    d = U.decomposition(chr(c)).split()
    if len(d) == 2 and U.normalize("NFC", chr(c)) == chr(c):
        pairs[int(d[0], 16), int(d[1], 16)] = c

tables = {
    "CANON": (index(canon_map), len(canon_map), "code point, place in the pool, length"),
    "COMPAT": (index(compat_map), len(compat_map), "the same, where the compatibility mapping is another"),
    "POOL": ("".join(digits(ord(c), 3) for c in pool), len(pool), "the code points of the mappings"),
    "CLASS": ("".join(digits(a, 3) + digits(b, 3) + digits(k, 2) for a, b, k in classes), len(classes), "first, last, combining class"),
    "PAIR": ("".join(digits(a, 3) + digits(b, 3) + digits(c, 3) for (a, b), c in sorted(pairs.items())), len(pairs), "first, second, what the two make"),
}

out = open(__file__.replace("gen_uninorm.py", "uninorm.nu.in"), encoding="utf-8").read()
out = out.replace("@VERSION@", U.unidata_version)
data = ""
for name, (t, n, what) in tables.items():
    data += f"// {what}\n: i __UN_{name}_N {n}\n: s __UN_{name} `{text(t)}`\n\n"
sys.stdout.reconfigure(encoding="utf-8", newline="\n")
sys.stdout.write(out.replace("@DATA@\n", data.rstrip("\n") + "\n"))
