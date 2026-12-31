#!/usr/bin/env python3
"""The tools that read bytes and lines, against the originals.

Random inputs (text with CR and tabs, bytes, long lines, no newline at the end;
sizes from nothing to a few of the pieces nurlbox reads at a time, and round
their ends) and random options through nurlbox, busybox and the system's own
tool. Each input goes in as a file, or through a pipe that hands it over in
pieces of any size. What is written and the exit status must be those of one of
the two others: they do not agree everywhere.

    tests/bytes_fuzz.py NURLBOX [ROUNDS] [SEED] [APPLET ...]
"""
import os, random, shutil, subprocess, sys, tempfile, threading

NB = os.path.abspath(sys.argv[1])
ROUNDS = int(sys.argv[2]) if len(sys.argv) > 2 else 2000
SEED = int(sys.argv[3]) if len(sys.argv) > 3 else 1
ONLY = set(sys.argv[4:])
R = random.Random(SEED)
BB = shutil.which("busybox")
PIECE = 65536


def applets():
    if not BB:
        return set()
    return set(subprocess.run([BB, "--list"], capture_output=True, text=True).stdout.split())


HAVE = applets()


def size():
    k = R.random()
    if k < 0.1:
        return R.randrange(3)
    if k < 0.7:
        return R.randrange(400)
    if k < 0.9:
        return PIECE * R.choice([1, 1, 2, 3]) + R.randrange(-20, 21)
    return R.randrange(4 * PIECE)


def text(n, cr=True):
    words = [b"alpha", b"beta", b"gamma", b"x", b"42", b"", b"\tq", b"a b", b"deadbeef", b"  lead", b"end  "]
    eol = R.choice([b"\n", b"\n", b"\r\n", b"\n\n"]) if cr else b"\n"
    out = bytearray()
    while len(out) < n:
        if R.random() < 0.01:
            out += bytes(R.choice(b"abc \t") for _ in range(R.randrange(3000)))
        out += R.choice(words)
        out += R.choice([b" ", b"\t", eol, eol, b"\r" if cr else b" "])
    return bytes(out[:n]) if R.random() < 0.5 else bytes(out[:n]).rstrip(b"\n") + b"\n" * (n > 0)


def crlf(n):
    """Lines that end in either way; no CR elsewhere, which one tool drops and another keeps."""
    lines = text(n, False).split(b"\n")
    return b"".join(x + R.choice([b"\n", b"\r\n"]) for x in lines)


def data(n):
    k = R.random()
    if k < 0.3:
        return R.randbytes(n)
    if k < 0.5:  # runs of the same, for what elides them
        out = bytearray()
        while len(out) < n:
            out += bytes([R.randrange(3)]) * R.randrange(1, 100)
        return bytes(out[:n])
    return text(n)


def num(*far):
    return str(R.choice([0, 1, 2, 3, 5, 10, 16, 100, 1000, PIECE - 1, PIECE, PIECE + 1, 100000] + list(far)))


def some(*options):
    out = []
    for o in options:
        if R.random() < 0.4:
            out += o() if callable(o) else o
    return out


def small():
    return str(R.randrange(1, 40))


def two():
    """A file and another that is nearly the same."""
    a = data(size())
    b = bytearray(a)
    for _ in range(R.choice([0, 1, 1, 3])):
        if b:
            b[R.randrange(len(b))] = R.randrange(256)
    k = R.random()
    if k < 0.2:
        b = b[:R.randrange(len(b) + 1)]
    elif k < 0.4:
        b += data(R.randrange(200))
    return {"f0": a, "f1": bytes(b)}


def two_sorted():
    words = sorted({R.choice([b"", b"a", b"ab", b"b", b"zz"]) + b"%d" % R.randrange(3000) for _ in range(R.randrange(3000))})
    return {f"f{k}": b"".join(w + b"\n" for w in words if R.random() < 0.7) for k in (0, 1)}


def dump(tool, *options):
    """What `tool` makes of some bytes: the way back is asked for."""
    def make():
        raw = data(size())
        return {"f0": subprocess.run([shutil.which(tool) or BB] + ([] if shutil.which(tool) else [tool]) + list(options), input=raw, capture_output=True).stdout}
    return make


def copy_options():
    unit = lambda: str(R.choice([1, 3, 16, 100, 512, 4096, 70000]))
    count = lambda: str(R.choice([0, 1, 2, 5, 300]))
    size = some(lambda: ["bs=" + unit()]) or some(lambda: ["ibs=" + unit()], lambda: ["obs=" + unit()])
    if R.random() < 0.3:  # to standard output
        return ["if=f0"] + size + some(lambda: ["count=" + count()], lambda: ["skip=" + count()], ["conv=sync"], ["iflag=skip_bytes,count_bytes"])
    return ["if=f0", "of=out"] + size + some(lambda: ["count=" + count()], lambda: ["skip=" + count()], lambda: ["seek=" + count()]) \
        + some(lambda: ["conv=" + R.choice(["notrunc", "notrunc,sync", "sync", "fsync"])], ["iflag=skip_bytes,count_bytes"], ["oflag=seek_bytes"])


# The same for tools that take two files, or write some: applet: what files
# there are, its arguments. The files there are afterwards count as well.
FILES = {
    "cmp": (two, lambda: R.choice([[], ["-l"], ["-s"], ["-n", num()], ["-l", "-n", num()]]) + ["f0", "f1"]),
    "comm": (two_sorted, lambda: some(["-1"], ["-2"], ["-3"]) + ["f0", "f1"]),
    "dd": (lambda: {"f0": data(size()), "out": data(size())}, copy_options),
    "split": (lambda: {"f0": text(R.randrange(3000))}, lambda: R.choice([["-l", small()], ["-b", str(R.randrange(20, 4000))]])
              + some(["-d"], lambda: ["-a", str(R.randrange(1, 4))]) + ["f0"] + some(["part"])),
    "base64": (dump("base64"), lambda: ["-d", "f0"]),
    "xxd": (dump("xxd"), lambda: ["-r", "f0"]),
}


def digits():
    """What `xxd -r -p` may be given: hex digits, blanks, and other characters."""
    return "".join(R.choice(R.choice(["0123456789abcdefABCDEF"] * R.choice([1, 4, 9]) + [" \n\t\r", "zxg.:\v\f-\0"])) for _ in range(R.randrange(60))).encode()


if shutil.which("xxd"):  # (busybox's says less of what is no digit)
    FILES["xxd -r -p"] = (lambda: {"f0": digits()}, lambda: ["-r", "-p", "f0"])


# applet: what makes its input, its options, how many inputs it takes at most
CASES = {
    "od": (data, lambda: some(["-v"], lambda: ["-j", num()], lambda: ["-N", num()], lambda: ["-A", R.choice("doxn")],
                              lambda: ["-t", R.choice(["x1", "o1", "d2", "u4", "x4", "c", "o2", "x2"])]), 3),
    "hexdump": (data, lambda: some(["-C"], ["-v"], lambda: ["-n", num()], lambda: ["-s", num()]), 2),
    "xxd": (data, lambda: some(["-p"], lambda: ["-l", num()], lambda: ["-s", num()], lambda: ["-c", small()],
                               lambda: ["-g", str(R.randrange(0, 9))]), 1),
    "strings": (data, lambda: some(["-f"], ["-o"], lambda: ["-n", str(R.randrange(1, 9))], lambda: ["-t", R.choice("dox")]), 2),
    "base64": (data, lambda: some(lambda: ["-w", num()]), 1),
    "md5sum": (data, lambda: [], 2),
    "sha1sum": (data, lambda: [], 2),
    "sha256sum": (data, lambda: [], 2),
    "sha512sum": (data, lambda: [], 2),
    "crc32": (data, lambda: [], 1),
    "cksum": (data, lambda: [], 1),
    "sum": (data, lambda: some(["-s"]), 1),
    "head": (text, lambda: [R.choice(["-c", "-n"]), num()], 2),
    "tail": (text, lambda: [R.choice(["-c", "-n"]), R.choice(["", "+"]) + num()], 2),
    "tac": (text, lambda: [], 2),
    "rev": (text, lambda: [], 2),
    "nl": (text, lambda: some(lambda: ["-b", R.choice("atn")], lambda: ["-w", small()], lambda: ["-s", R.choice([" ", ":", "ab"])],
                              lambda: ["-v", small()], lambda: ["-i", small()]), 2),
    "uniq": (text, lambda: some(["-c"], ["-i"], [R.choice(["-d", "-u"])], lambda: ["-f", str(R.randrange(3))],
                                lambda: ["-s", str(R.randrange(4))], lambda: ["-w", str(R.randrange(1, 9))]), 1),
    "sort": (text, lambda: some(["-u"], ["-r"]), 2),
    "cut": (text, lambda: [R.choice(["-c", "-b"]), R.choice(["1", "2-4", "3-", "-5", "1,3,9-"])] if R.random() < 0.5 else
            ["-f", R.choice(["1", "2", "1,3", "2-"])] + some(["-s"], lambda: ["-d", R.choice(" :a")]), 2),
    "fold": (text, lambda: some(lambda: ["-w", small()], ["-s"], ["-b"]), 2),
    "expand": (text, lambda: some(["-i"], lambda: ["-t", str(R.randrange(1, 12))]), 2),
    "unexpand": (text, lambda: some(["-a"], lambda: ["-t", str(R.randrange(2, 12))]), 2),
    "paste": (text, lambda: some(["-s"], lambda: ["-d", R.choice([",", ":;", " "])]), 3),
    "grep": (text, lambda: some(["-c"], ["-v"], ["-n"], ["-i"], ["-o"]) + [R.choice(["a", "alpha", "a$", "^x", "b.t", "42"])], 1),
    "wc": (text, lambda: some(["-l"], ["-c"], ["-w"]), 1),
    "cat": (data, lambda: some(["-v"], ["-n"], ["-e"]), 3),
    "dos2unix": (crlf, lambda: [], 0),
    "unix2dos": (crlf, lambda: [], 0),
    "tr": (data, lambda: R.choice([["a-z", "A-Z"], ["-d", "\\r"], ["-s", "a"], ["-cd", "a-z"]]), 0),
}


DEADLINE = 60  # seconds: a command that has not ended by then hangs


def run(cmd, inp, where):
    """The command's output and status; `inp` through a pipe in random pieces. One
    that hangs is killed, which ends its output and the feeding, and has no status."""
    p = subprocess.Popen(cmd, stdin=subprocess.PIPE if inp is not None else subprocess.DEVNULL,
                         stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, cwd=where)
    if inp is not None:
        cuts = random.Random(len(inp))

        def feed():
            try:
                at = 0
                while at < len(inp):
                    n = cuts.choice([1, 7, 100, 4096, 5000, PIECE, 10 ** 9]) if len(inp) < 5000 or at < 50 else cuts.choice([4096, 40000, 10 ** 9])
                    os.write(p.stdin.fileno(), inp[at:at + n])
                    at += n
            except OSError:
                pass
            try:
                p.stdin.close()
            except OSError:
                pass

        t = threading.Thread(target=feed)
        t.start()
    late = threading.Timer(DEADLINE, p.kill)
    late.start()
    out = p.stdout.read()
    p.wait()
    late.cancel()
    if inp is not None:
        t.join()
    return out, "killed after %d s" % DEADLINE if p.returncode == -9 else p.returncode


def tidy(a, result):
    """busybox's hexdump writes a `*` before a last row that is shorter than the
    one before and begins like it, though no row was left out."""
    if a != "hexdump":
        return result
    lines = result[0].split(b"\n")
    if len(lines) > 4 and lines[-4] == b"*":
        del lines[-4]
    return b"\n".join(lines), result[1]


def show(b):
    return repr(b[:70]) + (f" … {len(b)} bytes" if len(b) > 70 else "")


# (A link to busybox is not another tool.)
OWN = {a: shutil.which(a) for a in CASES}
OWN = {a: w if w and "busybox" not in os.path.realpath(w) else None for a, w in OWN.items()}
names = sorted(a for a in CASES if (a in HAVE or OWN[a]) and (not ONLY or a in ONLY))
names += sorted(f"{a} (files)" for a in FILES if (a in HAVE or shutil.which(a.split()[0])) and (not ONLY or a.split()[0] in ONLY))
bad = {}
runs = 0


def in_files(a, opts, made):
    """nurlbox, and each of the others, in a directory of its own: what they wrote."""
    results = []
    for tool in [[NB, a]] + ([[BB, a]] if a in HAVE else []) + ([[shutil.which(a)]] if OWN.get(a, shutil.which(a)) else []):
        where = tempfile.mkdtemp(dir=work)
        for name, content in made.items():
            with open(os.path.join(where, name), "wb") as h:
                h.write(content)
        out, rc = run(tool + opts, None, where)
        after = {f: open(os.path.join(where, f), "rb").read() for f in sorted(os.listdir(where))}
        shutil.rmtree(where)
        # (split's status when it runs out of names is 1 in both; the names are the same up to there.)
        results.append((out, rc, after))
    return results


work = tempfile.mkdtemp(prefix="nurlbox-bytes.")
try:
    for _ in range(ROUNDS):
        a = R.choice(names)
        if a.endswith(" (files)"):
            name = a.split()[0]
            make, options = FILES[a.removesuffix(" (files)")]
            made, opts = make(), options()
            got, *others = in_files(name, opts, made)
            runs += 1
            if got not in others:
                bad[a] = bad.get(a, 0) + 1
                if bad[a] <= 3:
                    print(f"DIFFERS: {name} {' '.join(opts)}  ({', '.join(f'{f}: {len(c)}' for f, c in made.items())})")
                    for who, (out, rc, after) in zip(["got "] + ["want"] * len(others), [got] + others):
                        print(f"   {who} rc {rc} {show(out)}  {({f: show(c) for f, c in list(after.items())[:4]})}")
            continue
        make, options, most = CASES[a]
        opts = options()
        n = R.randint(0, most) if a != "crc32" else 1
        if a in ("xxd", "hexdump") and "-s" in opts and n == 0:
            n = 1  # (busybox's cannot pass over what a pipe has…)
        inp = None
        files = []
        for k in range(n):
            f = f"f{k}"
            with open(os.path.join(work, f), "wb") as h:
                h.write(make(size()))
            files.append(f)
        if n == 0:
            inp = make(size())
        if a in ("xxd", "hexdump") and "-s" in opts:
            k = opts.index("-s") + 1
            ends = {0}
            for f in files:
                ends |= {e + os.path.getsize(os.path.join(work, f)) for e in ends}
            while int(opts[k]) and int(opts[k]) in ends:
                opts[k] = str(int(opts[k]) + 1)  # (…and shows a file again of which all was passed over)
        got = run([NB, a] + opts + files, inp, work)
        runs += 1
        for ref in ([[BB, a]] if a in HAVE else []) + ([[OWN[a]]] if OWN[a] else []):
            want = run(ref + opts + files, inp, work)
            if got == want or tidy(a, got) == tidy(a, want):
                break
        else:
            bad[a] = bad.get(a, 0) + 1
            if bad[a] <= 2:
                print(f"DIFFERS: {a} {' '.join(map(repr, opts))} {files or 'stdin'}")
                i = next((i for i in range(min(len(got[0]), len(want[0]))) if got[0][i] != want[0][i]), min(len(got[0]), len(want[0])))
                lo = max(0, i - 25)
                print(f"   at byte {i}:  got rc {got[1]} {show(got[0][lo:i + 45])}\n              want rc {want[1]} {show(want[0][lo:i + 45])}")
finally:
    shutil.rmtree(work, ignore_errors=True)
print(f"{runs} runs, {sum(bad.values())} differ" + (": " + ", ".join(f"{a} {n}" for a, n in sorted(bad.items())) if bad else ""))
sys.exit(1 if bad else 0)
