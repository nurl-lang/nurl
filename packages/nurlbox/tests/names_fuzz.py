#!/usr/bin/env python3
"""cp, mv and ln on names of the same few files, against GNU's.

What loses a file is mostly a name that leads to it by another way: a hard link,
a symlink, `d/../f`. So: a small tree full of those, a random command on names of
it, and afterwards the same tree and the same kind of status as with GNU's tool.

    tests/names_fuzz.py NURLBOX [COMMANDS] [SEED]
"""
import os, random, re, shutil, stat, subprocess, sys, tempfile

NB = os.path.abspath(sys.argv[1])
N = int(sys.argv[2]) if len(sys.argv) > 2 else 1500
R = random.Random(int(sys.argv[3]) if len(sys.argv) > 3 else 1)
if "GNU" not in subprocess.run(["cp", "--version"], capture_output=True, text=True).stdout:
    print("names_fuzz: needs GNU coreutils, skipped")
    sys.exit(0)

OPTIONS = {"cp": ["-f", "-p", "-r", "-a", "-d", "-n", "-T", "-L"], "mv": ["-f", "-n", "-T"], "ln": ["-f", "-s", "-T"]}
NAMES = ["f", "hard", "sym", "other", "twin", "d", "dl", "d/x", "d/f", "dl/x", "d/../f", "./f", "new", "d/new", "nope", "loop", "lost", "e", "e/x", ".", "d/", "new/"]


def plant(root):
    os.mkdir(root)
    for name, text in (("f", "data"), ("g", "more")):
        with open(f"{root}/{name}", "w") as f:
            f.write(text)
    os.link(f"{root}/f", f"{root}/hard")
    os.symlink("f", f"{root}/sym")
    os.symlink("./f", f"{root}/other")
    os.link(f"{root}/sym", f"{root}/twin", follow_symlinks=False)
    os.mkdir(f"{root}/d")
    os.mkdir(f"{root}/e")
    for name, text in (("d/x", "in d"), ("e/x", "in e"), ("d/f", "f in d")):
        with open(f"{root}/{name}", "w") as f:
            f.write(text)
    os.link(f"{root}/d/x", f"{root}/d/y")
    os.symlink("d", f"{root}/dl")
    os.symlink("loop", f"{root}/loop")
    os.symlink("nowhere", f"{root}/lost")
    os.chmod(f"{root}/f", 0o640)
    for name in ("f", "g", "d/x", "e/x", "d/f"):
        os.utime(f"{root}/{name}", (1000000000, 1200000000))


def tree(root):
    try:
        return look(root)
    except OSError as e:  # names too long to ask for
        return {"no end": str(e.strerror)}


def look(root):
    out, inodes = {}, {}
    for base, dirs, files in os.walk(root):
        for n in dirs + files:
            full = os.path.join(base, n)
            path = os.path.relpath(full, root)
            st = os.lstat(full)
            if stat.S_ISLNK(st.st_mode):
                out[path] = ("link", os.readlink(full))
            elif stat.S_ISDIR(st.st_mode):
                out[path] = ("dir",)
            else:
                with open(full, "rb") as f:
                    out[path] = ("file", oct(st.st_mode & 0o777), st.st_mtime if st.st_mtime < 1.5e9 else "now", f.read())
            if not stat.S_ISDIR(st.st_mode):
                inodes.setdefault(st.st_ino, []).append(path)
    out["shared"] = sorted(sorted(v) for v in inodes.values() if len(v) > 1)
    return out


def run(cmd):
    """In the planted tree: whether it failed, the tree after it, what it said."""
    where = os.path.join(work, "w")
    plant(where)
    p = subprocess.run(cmd, cwd=where, capture_output=True, timeout=20)
    said = (p.returncode != 0, tree(where), (p.stdout + p.stderr).decode())
    subprocess.run(["rm", "-rf", where])
    return said


work = tempfile.mkdtemp(prefix="nurlbox-names.")
fails = 0
try:
    plant(os.path.join(work, "before"))
    before = tree(os.path.join(work, "before"))
    for r in range(N):
        tool = R.choice(["cp", "cp", "mv", "ln"])
        args = [o for o in OPTIONS[tool] if R.random() < 0.22] + [R.choice(NAMES) for _ in range(R.choice([2, 2, 2, 3]))]
        a_bad, a, a_said = run([NB, tool] + args)
        b_bad, b, b_said = run([tool] + args)
        # (What `-n` answers for a file it leaves is not the same in all versions.)
        if "-n" in args and a == b and all(os.path.lexists(os.path.join(work, "before", n)) for n in args if n[0] != "-"):
            a_bad = b_bad
        # (`-L` over a link to where the copy goes has no end with GNU's.)
        if "name too long" in b_said and a_bad:
            continue
        # GNU's copies a directory into itself as far as it was before, and says
        # that it does not; here nothing of that one is copied: what is left has to be
        # as if it had not been named.
        if "into itself" in b_said and a_bad and tool == "cp":
            into = [n.rstrip("/") for n in re.findall("cannot copy a directory, '([^']+)', into itself", b_said)]
            rest = [n for n in args[:-1] if n[0] == "-" or n.rstrip("/") not in into] + args[-1:]
            b = run([tool] + rest)[1] if len([n for n in rest if n[0] != "-"]) > 1 else before
        # A link put where it is already, or in the place of what it is to lead to:
        # refused, where GNU's sometimes does it.
        if tool == "ln" and a_bad and "are the same file" in a_said and (a == b or all(a.get(k) == v for k, v in before.items() if k != "shared")):
            continue
        # (The same source twice is a warning.)
        if "more than once" in b_said:
            a_bad = b_bad
        # `-n` leaves a link round in a circle, too, which GNU's replaces.
        if "-n" in args and args[-1] == "loop" and a == before:
            continue
        # A link to a directory moved into that directory: GNU's goes on into it
        # with the names after that, here they stay, and it is said.
        if tool == "mv" and args[-1] in args[:-1] and a_bad and all(v in a.values() for k, v in before.items() if v[0:1] == ("file",)):
            continue
        if (a_bad, a) != (b_bad, b):
            fails += 1
            if fails <= int(os.environ.get("SHOW", 8)):
                print("FAIL", tool, " ".join(args))
                for k in sorted(set(a) | set(b)):
                    if a.get(k) != b.get(k):
                        print(f"     {k[-60:]}: {a.get(k)} for {b.get(k)}")
                print("     nurlbox", int(a_bad), a_said.strip()[:300])
                print("     GNU    ", int(b_bad), b_said.strip()[:300])
finally:
    shutil.rmtree(work, ignore_errors=True)
print(f"names: {N} commands, {fails} failure(s)")
sys.exit(1 if fails else 0)
