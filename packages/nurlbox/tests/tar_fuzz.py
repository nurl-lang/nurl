#!/usr/bin/env python3
"""tar and gzip against GNU's and busybox's.

Random trees (long names, links of both kinds, modes, times, empty files and
ones of many pieces) are packed by one tool and unpacked by another, plain and
through gzip, from a file and from a pipe: what comes out must be the tree.
Then archives that lead out of the directory they are unpacked to, and gzip on
files it must not touch.

    tests/tar_fuzz.py NURLBOX [ROUNDS] [SEED]
"""
import io, os, random, shutil, stat, subprocess, sys, tarfile, tempfile

NB = os.path.abspath(sys.argv[1])
ROUNDS = int(sys.argv[2]) if len(sys.argv) > 2 else 60
R = random.Random(int(sys.argv[3]) if len(sys.argv) > 3 else 1)
GNU, BB = shutil.which("tar"), shutil.which("busybox")
if not GNU or "GNU" not in subprocess.run([GNU, "--version"], capture_output=True, text=True).stdout:
    print("tar_fuzz: needs GNU tar, skipped")
    sys.exit(0)
fails = 0


def fail(what):
    global fails
    fails += 1
    if fails < 12:
        print("FAIL", what)


def grow(root):
    """A random tree under `root`."""
    names, dirs = [], [""]
    for _ in range(R.randrange(1, 25)):
        name = R.choice(["a", "b.txt", "with blank", "ü", "-dash", "x" * 99, "y" * 100, "z" * 101, "w" * 180, "deep"]) + str(R.randrange(90))
        path = os.path.join(R.choice(dirs), name)
        full = os.path.join(root, path)
        if os.path.lexists(full) or len(path) > 900:
            continue
        k = R.random()
        if k < 0.25:
            os.mkdir(full)
            dirs.append(path)
        elif k < 0.37:
            os.symlink(R.choice(["a", "./b", "deep/er", "l" * 130, "nowhere"]), full)
            continue
        elif k < 0.47 and names:
            os.link(os.path.join(root, R.choice(names)), full)
        else:
            n = R.choice([0, 1, 511, 512, 513, 5000, 65536, 70000, 300000])
            with open(full, "wb") as f:
                f.write(R.randbytes(n) if R.random() < 0.5 else b"text " * (n // 5))
            names.append(path)
            os.chmod(full, R.choice([0o644, 0o755, 0o600, 0o444, 0o4755]))
            os.utime(full, (1000000000, R.choice([0, 1234567890, 1700000001])))
    for d in reversed(dirs):
        os.chmod(os.path.join(root, d), R.choice([0o755, 0o700, 0o775]))
        os.utime(os.path.join(root, d), (1000000000, 1600000000 + len(d)))


def tree(root, dir_times=True):
    """What there is under `root`: kind, mode, time, bytes, and who shares an inode."""
    out, inodes = {}, {}
    for base, dirs, files in os.walk(root):
        for n in dirs + files:
            full = os.path.join(base, n)
            path = os.path.relpath(full, root)
            st = os.lstat(full)
            if stat.S_ISLNK(st.st_mode):
                out[path] = ("link", os.readlink(full))
            elif stat.S_ISDIR(st.st_mode):
                out[path] = ("dir", oct(st.st_mode & 0o7777), int(st.st_mtime) if dir_times else 0)
            else:
                with open(full, "rb") as f:
                    out[path] = ("file", oct(st.st_mode & 0o7777), int(st.st_mtime), hash(f.read()))
                inodes.setdefault(st.st_ino, []).append(path)
    out["shared"] = sorted(sorted(v) for v in inodes.values() if len(v) > 1)
    return out


def run(cmd, where, inp=None):
    return subprocess.run(cmd, cwd=where, input=inp, capture_output=True)


work = tempfile.mkdtemp(prefix="nurlbox-tar.")
try:
    for r in range(ROUNDS):
        src = os.path.join(work, "src")
        os.mkdir(src)
        os.mkdir(os.path.join(src, "t"))
        grow(os.path.join(src, "t"))
        want = tree(src)
        z = R.random() < 0.4
        flags = "z" if z else ""
        arch = os.path.join(work, "a.tar")
        packers = [([NB, "tar"], "nurlbox")] + [([GNU, "--format=" + f], "GNU " + f) for f in ("gnu", "pax", "ustar")]
        cmd, packer = R.choice(packers)
        piped = R.random() < 0.3
        p = run(cmd + ["-c" + flags + "f", "-" if piped else arch, "t"], src)
        if piped:
            with open(arch, "wb") as f:
                f.write(p.stdout)
        if p.returncode and "ustar" not in packer:
            fail(f"{packer} -c{flags}: status {p.returncode} {p.stderr[-200:]}")
        # (ustar has no place for some names: the archive holds the rest.)
        unpackers = [([NB, "tar"], "nurlbox")] if packer != "nurlbox" else [([GNU], "GNU"), ([NB, "tar"], "nurlbox")] + ([([BB, "tar"], "busybox")] if BB else [])
        for cmd, unpacker in unpackers:
            dst = os.path.join(work, "dst")
            os.mkdir(dst)
            if R.random() < 0.3:
                with open(arch, "rb") as f:
                    p = run(cmd + ["-x" + flags + ("p" if unpacker != "nurlbox" else ""), "-f", "-", "-C", dst], work, f.read())
            else:
                p = run(cmd + ["-x" + flags + ("p" if unpacker != "nurlbox" else ""), "-f", arch, "-C", dst], work)
            # (busybox leaves a directory the time of its last member.)
            got = tree(dst, unpacker != "busybox")
            want2, status = want if unpacker != "busybox" else tree(src, False), 0
            if packer == "GNU ustar" and got != want:
                ref = os.path.join(work, "ref")
                os.mkdir(ref)
                status = 1 if run([GNU, "-xpf", arch, "-C", ref], work).returncode else 0
                want2 = tree(ref)
                shutil.rmtree(ref)
            if p.returncode != status or got != want2:
                d = [k for k in set(got) | set(want2) if got.get(k) != want2.get(k)][:3]
                fail(f"round {r}: {packer} → {unpacker}{' z' if z else ''}: status {p.returncode} {p.stderr[-160:]} " + "; ".join(f"{k[-40:]}: {got.get(k)} for {want2.get(k)}" for k in d))
            shutil.rmtree(dst)
        # The list, and one member of it.
        a = run([NB, "tar", "-tf", arch], work)
        b = run([GNU, "--quoting-style=literal", "-tf", arch], work)
        if (a.stdout, a.returncode) != (b.stdout, b.returncode):
            fail(f"round {r}: -t of {packer}'s: {a.stdout[-200:]} {a.stderr[-100:]} for {b.stdout[-200:]}")
        if BB and packer != "GNU pax":
            a, b = run([NB, "tar", "-tvf", arch], work), run([BB, "tar", "-tv" + flags + "f", arch], work)
            if a.stdout != b.stdout:
                x, y = a.stdout.split(b"\n"), b.stdout.split(b"\n")
                i = next((i for i in range(min(len(x), len(y))) if x[i] != y[i]), 0)
                fail(f"round {r}: -tv of {packer}'s: {x[i][:150]} for {y[i][:150]}")
        files = [k for k, v in want.items() if v and v[0] == "file" and v[2] >= 0]
        if files and packer != "GNU ustar":
            one = R.choice(files)
            a = run([NB, "tar", "-xOf", arch, one], work)
            with open(os.path.join(src, one), "rb") as f:
                body = f.read()
            # (Of a second name, the archive has no bytes.)
            if a.stdout != body and not any(one in s for s in want["shared"]):
                fail(f"round {r}: -xO of {packer}'s {one[-40:]}: {len(a.stdout)} bytes for {len(body)}")
        # Cut short, it is an error, and never one that ends the program.
        with open(arch, "rb") as f:
            whole = f.read()
        cut = whole[:R.randrange(1, len(whole))]
        p = run([NB, "tar", "-tf", "-"], work, cut)
        if p.returncode not in (0, 1):
            fail(f"round {r}: an archive cut at {len(cut)}: status {p.returncode}")
        harmed = bytearray(whole)
        for _ in range(3):
            harmed[R.randrange(len(harmed))] = R.randrange(256)
        dst = os.path.join(work, "dst")
        os.mkdir(dst)
        p = run([NB, "tar", "-xf", "-", "-C", dst], work, bytes(harmed))
        if p.returncode not in (0, 1):
            fail(f"round {r}: a damaged archive: status {p.returncode} {p.stderr[-200:]}")
        subprocess.run(["chmod", "-R", "u+rwx", dst, src], stderr=subprocess.DEVNULL)
        shutil.rmtree(dst)
        shutil.rmtree(src)

    # Ways out.
    def evil(*members):
        out = io.BytesIO()
        with tarfile.open(fileobj=out, mode="w", format=tarfile.GNU_FORMAT) as t:
            for name, kind, target in members:
                h = tarfile.TarInfo(name)
                h.type = kind
                h.linkname = target
                body = b"got out" if kind == tarfile.REGTYPE else b""
                h.size = len(body)
                t.addfile(h, io.BytesIO(body))
        return out.getvalue()

    REG, SYM, LNK, DIR = tarfile.REGTYPE, tarfile.SYMTYPE, tarfile.LNKTYPE, tarfile.DIRTYPE
    outside = os.path.join(work, "outside")
    for what, members in {
        "a name with ..": [("../outside/x", REG, "")],
        "a name with .. inside": [("a/../../outside/x", REG, "")],
        "an absolute name": [(outside + "/x", REG, "")],
        "through a symlink": [("s", SYM, "../outside"), ("s/x", REG, "")],
        "through an absolute symlink": [("s", SYM, outside), ("s/x", REG, "")],
        "a directory over a symlink": [("s", SYM, outside), ("s", DIR, ""), ("s/x", REG, "")],
        "a hard link to outside": [("h", LNK, "../outside/there"), ("h", REG, "")],
        "a hard link through a symlink": [("s", SYM, "../outside"), ("h", LNK, "s/there"), ("h", REG, "")],
        "a file over a hard link": [("s", SYM, "../outside/there"), ("h", LNK, "s"), ("h", REG, "")],
    }.items():
        os.mkdir(outside)
        with open(outside + "/there", "w") as f:
            f.write("was there")
        dst = os.path.join(work, "dst")
        os.mkdir(dst)
        p = run([NB, "tar", "-xf", "-", "-C", dst], work, evil(*members))
        # (Twice: what the first time made must not lead the second one out.)
        run([NB, "tar", "-xf", "-", "-C", dst], work, evil(*members))
        with open(outside + "/there") as f:
            intact = f.read() == "was there"
        if os.listdir(outside) != ["there"] or not intact or p.returncode not in (0, 1):
            fail(f"{what}: outside holds {os.listdir(outside)}, {'the file is intact' if intact else 'the file is changed'}, status {p.returncode}")
        shutil.rmtree(dst)
        shutil.rmtree(outside)

    # gzip's own rules.
    def gz(*args, inp=None):
        return run([NB] + list(args), work, inp)

    def put(name, content):
        with open(os.path.join(work, name), "wb") as f:
            f.write(content)

    def have(name):
        try:
            with open(os.path.join(work, name), "rb") as f:
                return f.read()
        except FileNotFoundError:
            return None

    packed = subprocess.run(["gzip", "-c"], input=b"important", capture_output=True).stdout
    put("plain", packed)
    if gz("gunzip", "plain").returncode != 1 or have("plain") != packed:
        fail("gunzip of a name without .gz must leave the file")
    put("one", b"new")
    put("one.gz", b"old")
    if gz("gzip", "one").returncode != 1 or have("one.gz") != b"old" or have("one") != b"new":
        fail("gzip must not write over a file that is there")
    if gz("gzip", "-f", "one").returncode or have("one") is not None or gz("gunzip", "one.gz").returncode or have("one") != b"new":
        fail("gzip -f, and back")
    put("bad.gz", packed[:-3])
    if gz("gunzip", "bad.gz").returncode != 1 or have("bad.gz") is None or have("bad") is not None:
        fail("gunzip of a file cut short must leave it, and nothing beside it")
    os.chmod(os.path.join(work, "one"), 0o640)
    os.utime(os.path.join(work, "one"), (5, 1234567890))
    gz("gzip", "-k", "one")
    st = os.stat(os.path.join(work, "one.gz"))
    if (oct(st.st_mode & 0o777), int(st.st_mtime)) != ("0o640", 1234567890) or have("one") is None:
        fail("gzip -k keeps the file, its mode and its time")
finally:
    subprocess.run(["chmod", "-R", "u+rwx", work], stderr=subprocess.DEVNULL)
    shutil.rmtree(work, ignore_errors=True)
print(f"tar: {ROUNDS} trees, {fails} failure(s)")
sys.exit(1 if fails else 0)
