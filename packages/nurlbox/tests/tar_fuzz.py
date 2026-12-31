#!/usr/bin/env python3
"""tar and gzip against GNU's and busybox's.

Random trees (long names, links of both kinds, modes, times, empty files and
ones of many pieces) are packed by one tool and unpacked by another, plain and
through gzip, from a file and from a pipe: what comes out must be the tree.
Then random archives that are of no tree (a name more than once, members through
links and in the place of others), unpacked as GNU's does; archives that lead out
of the directory they are unpacked to; and gzip on files it must not touch.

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


def clear(path):
    """Take a tree away, one whose directories may not be written to, too."""
    subprocess.run(["chmod", "-R", "u+rwx", path], stderr=subprocess.DEVNULL)
    shutil.rmtree(path)


UMASK = os.umask(0o022)
os.umask(UMASK)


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
            # (With -p, and always for root, the modes are the archive's.)
            keep = "p" if unpacker != "nurlbox" or R.random() < 0.5 else ""
            if R.random() < 0.3:
                with open(arch, "rb") as f:
                    p = run(cmd + ["-x" + flags + keep, "-f", "-", "-C", dst], work, f.read())
            else:
                p = run(cmd + ["-x" + flags + keep, "-f", arch, "-C", dst], work)
            # (busybox leaves a directory the time of its last member.)
            got = tree(dst, unpacker != "busybox")
            want2, status = want if unpacker != "busybox" else tree(src, False), 0
            if packer == "GNU ustar" and got != want:
                ref = os.path.join(work, "ref")
                os.mkdir(ref)
                status = 1 if run([GNU, "-xpf", arch, "-C", ref], work).returncode else 0
                want2 = tree(ref)
                shutil.rmtree(ref)
            if (unpacker == "busybox" or not keep) and os.geteuid() != 0:
                # What the umask leaves. (With busybox's, -p says nothing of setuid.)
                left = lambda side: {k: (v[0], oct(int(v[1], 8) & 0o777 & ~UMASK), *v[2:]) if v and v[0] in ("file", "dir") else v for k, v in side.items()}
                want2 = left(want2)
                got = left(got) if unpacker == "busybox" else got
            if p.returncode != status or got != want2:
                d = [k for k in set(got) | set(want2) if got.get(k) != want2.get(k)][:3]
                fail(f"round {r}: {packer} → {unpacker} -x{flags}{keep}: status {p.returncode} {p.stderr[-160:]} " + "; ".join(f"{k[-40:]}: {got.get(k)} for {want2.get(k)}" for k in d))
            clear(dst)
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
        # (Of a packed one the last byte is needed, whatever tar has got by then;
        # of a plain one what is missing of its last header or its last member is.)
        short = whole[:-R.randrange(1, 9)] if z else None
        if not z:
            with tarfile.open(arch) as t:
                last = list(t)[-1]
            end = last.offset_data + last.size if last.isreg() and last.size else last.offset + 512
            short = whole[:end - R.randrange(1, 512 if end == last.offset + 512 else last.size + 1)]
        for how in ("-tf", "-xOf"):
            p = run([NB, "tar", how, "-"], work, short)
            if p.returncode != 1 or not p.stderr:
                fail(f"round {r}: {how} of {packer}'s{' z' if z else ''} without its last {len(whole) - len(short)} bytes: status {p.returncode}")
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
        clear(dst)
        shutil.rmtree(src)

    REG, SYM, LNK, DIR = tarfile.REGTYPE, tarfile.SYMTYPE, tarfile.LNKTYPE, tarfile.DIRTYPE

    def jumble(names, targets, modes, most):
        """An archive of members that have nothing to do with each other."""
        out, said = io.BytesIO(), []
        with tarfile.open(fileobj=out, mode="w", format=R.choice([tarfile.GNU_FORMAT, tarfile.PAX_FORMAT])) as t:
            for i in range(R.randrange(1, most)):
                h = tarfile.TarInfo(R.choice(names))
                h.type = R.choice([REG, REG, SYM, SYM, LNK, DIR])
                h.mtime = 1000000000 + i
                h.mode = R.choice(modes) | (0o700 if h.type == DIR else 0)
                h.linkname = R.choice(targets) if h.type == SYM else R.choice(names) if h.type == LNK else ""
                body = b"%d" % i if h.type == REG else b""
                h.size = len(body)
                t.addfile(h, io.BytesIO(body))
                said.append((h.name, h.type.decode(), h.linkname, oct(h.mode)))
        return out.getvalue(), said

    # (Targets that stay inside: these links are made at once.)
    names = ["a", "b", "c", "d", "d/a", "d/b", "d/e", "d/e/a", "e", "e/a", "e/f/g"]
    for r in range(ROUNDS * 5):
        arch, said = jumble(names, ["a", "b", "d", "d/e", ".", "nowhere", "e/a", "e"], [0o644, 0o755, 0o600], 9)
        got = []
        for cmd in ([NB, "tar"], [GNU]):
            dst = os.path.join(work, "dst")
            os.mkdir(dst)
            p = run(cmd + ["-xpf", "-", "-C", dst], work, arch)
            got.append((tree(dst), p.returncode != 0))
            clear(dst)
        (a, a_bad), (b, b_bad) = got
        for k, v in b.items():  # (GNU's sets no time where the directory was there before its member.)
            if v and v[0] == "dir" and v[2] > 1500000000 and a.get(k) and a[k][:2] == v[:2]:
                a[k] = v
        if (a, a_bad) != (b, b_bad):
            d = [k for k in sorted(set(a) | set(b)) if a.get(k) != b.get(k)]
            fail(f"archive {r}: {said}: " + "; ".join(f"{k}: {a.get(k)} for {b.get(k)}" for k in d[:3]) + f" status {a_bad} for {b_bad}")

    # A directory that is listed after what is in it, and that nobody may enter.
    if os.geteuid() == 0 and shutil.which("setpriv"):
        out = io.BytesIO()
        with tarfile.open(fileobj=out, mode="w") as t:
            for name, mode in (("a/b", 0o750), ("a", 0o000)):
                h = tarfile.TarInfo(name)
                h.type, h.mode, h.mtime = DIR, mode, 1234567890
                t.addfile(h)
        dst = tempfile.mkdtemp(prefix="nurlbox-tar.", dir="/tmp")
        try:
            os.chmod(dst, 0o777)
            tool = shutil.copy(NB, os.path.join(dst, "nurlbox"))
            p = subprocess.run(["setpriv", "--reuid=65534", "--regid=65534", "--clear-groups", tool, "tar", "-xpf", "-"], cwd=dst, input=out.getvalue(), capture_output=True)
            st = os.lstat(dst + "/a/b")
            if p.returncode or (oct(st.st_mode & 0o777), st.st_mtime) != ("0o750", 1234567890) or os.lstat(dst + "/a").st_mode & 0o777:
                fail(f"a directory that is closed before the one in it: status {p.returncode} {p.stderr[-200:]}")
        finally:
            clear(dst)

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
        "a hard link to one that a link leads to": [("evil", REG, ""), ("d", SYM, "."), ("s", SYM, "../outside"), ("s/there", LNK, "d/evil")],
        "a directory in what becomes a link": [("e", SYM, "d"), ("d", DIR, ""), ("e/y", DIR, ""), ("e", SYM, "../outside")],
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
        clear(dst)
        shutil.rmtree(outside)

    # Whoever unpacks a file is its owner, so setuid and setgid stay only where the
    # archive's owner or group is the same.
    for mine_u, mine_g in ((True, True), (False, True), (True, False), (False, False)):
        out = io.BytesIO()
        with tarfile.open(fileobj=out, mode="w") as t:
            for name, kind in (("prog", REG), ("dir", DIR)):
                h = tarfile.TarInfo(name)
                h.type, h.mode = kind, 0o6755
                h.uid, h.gid = os.geteuid() + (not mine_u), os.getegid() + (not mine_g)
                t.addfile(h)
        dst = os.path.join(work, "dst")
        os.mkdir(dst)
        p = run([NB, "tar", "-xpf", "-", "-C", dst], work, out.getvalue())
        want = 0o755 | (0o4000 if mine_u else 0) | (0o2000 if mine_g else 0)
        for name in ("prog", "dir"):
            m = os.lstat(os.path.join(dst, name)).st_mode & 0o7777
            if p.returncode or m != want:
                fail(f"{name}, owner {'mine' if mine_u else 'another'}, group {'mine' if mine_g else 'another'}: mode {oct(m)} for {oct(want)}")
        clear(dst)

    # …and random ones: nothing outside changes, not its mode, time or links.
    def snap():
        out = {}
        for base, dirs, files in os.walk(outside):
            for n in dirs + files + ["."]:
                st = os.lstat(os.path.join(base, n))
                out[os.path.join(base, n)] = (st.st_mode, st.st_mtime_ns, st.st_nlink, st.st_size)
        return out

    names = ["a", "s", "s/there", "s/sub", "s/sub/x", "s/new", "d", "d/s", "d/s/there", "d/s/sub", "e", "e/s", "e/s/there", "e/s/sub/x", "d/e", "d/e/there", "s/s"]
    targets = ["../outside", "../../outside", outside, "..", ".", "d", "e", "s", "../outside/there", "../outside/sub", "d/../..", "e/..", "d/s", "s/sub", "a", "./d/", "../dst/s"]
    for r in range(ROUNDS * 5):
        os.makedirs(outside + "/sub")
        for f in ("there", "sub/x"):
            with open(f"{outside}/{f}", "w") as f:
                f.write("was there")
        before = snap()
        dst = os.path.join(work, "dst")
        os.mkdir(dst)
        arch, said = jumble(names, targets, [0o777, 0o4755, 0], 11)
        p = run([NB, "tar", "-xf", "-", "-C", dst], work, arch)
        if snap() != before or p.returncode not in (0, 1):
            fail(f"a way out: {said}: {sorted(k for k, v in snap().items() if before.get(k) != v)}, status {p.returncode}")
        subprocess.run(["chmod", "-R", "u+rwx", dst], stderr=subprocess.DEVNULL)
        clear(dst)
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
    # A name that is one more of the file itself.
    for link in (os.link, os.symlink):
        link("one" if link is os.symlink else os.path.join(work, "one"), os.path.join(work, "one.gz"))
        if gz("gzip", "-f", "one").returncode or have("one") is not None or gz("gunzip", "one.gz").returncode or have("one") != b"new":
            fail(f"gzip -f over a {link.__name__} of the file: {have('one')} {have('one.gz')}")
    put("bad.gz", packed[:-3])
    put("bad", b"was here")
    if gz("gunzip", "-f", "bad.gz").returncode != 1 or have("bad") != b"was here":
        fail("gunzip -f of a file cut short must leave what is in its way")
    if have("bad") is not None:
        os.remove(os.path.join(work, "bad"))
    if gz("gunzip", "bad.gz").returncode != 1 or have("bad.gz") is None or have("bad") is not None:
        fail("gunzip of a file cut short must leave it, and nothing beside it")
    if [n for n in os.listdir(work) if n.startswith(".gz-")]:
        fail("gzip leaves its own files behind")
    os.chmod(os.path.join(work, "one"), 0o6755)
    gz("gzip", "-kf", "one")
    gz("gunzip", "-f", "one.gz")
    if os.stat(os.path.join(work, "one")).st_mode & 0o7777 != 0o755:
        fail("what gunzip writes is nobody's setuid program")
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
