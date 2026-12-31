#!/usr/bin/env python3
"""What a tool holds in memory does not depend on how much it is given.

Each runs on 2 MB and on 32 MB of text, from a file and through a pipe; the
peak may differ by a megabyte. Then an input without an end: what comes first
must be written, and what is asked for a count must stop there.

    tests/memory.py NURLBOX
"""
import os, resource, struct, subprocess, sys, tempfile, threading, zlib

NB = os.path.abspath(sys.argv[1])
SMALL, LARGE, MORE = 2 << 20, 32 << 20, 1024  # (kilobytes, as ru_maxrss is)

# {} is the file, or `-` where the input is a pipe.
TOOLS = """
cat {} | wc {} | head -c 30000000 {} | tail -c 100 {} | tail -c +100 {} | tail -n 3 {} | rev {} | nl {} | cut -f 2 {}
uniq {} | uniq -c {} | fold {} | fold -s {} | expand {} | unexpand -a {} | paste {} {} | paste -s {} | grep zz {}
sed s/a/b/ {} | tr a b | tee /dev/null | dos2unix | comm {} /dev/null | cmp {} {} | strings {} | od {} | od -c {} | hexdump -C {}
xxd {} | xxd -r {} | base64 {} | md5sum {} | sha1sum {} | sha256sum {} | sha512sum {} | cksum {} | crc32 {} | sum {}
gzip -c {} | gzip -1c {} | gunzip -c {} | zcat {} | tar cf - {} | tar czf - {} | tar tf {} | tar xOf {}
split -b 5000000 {} | split -l 100000 {} | dd if={} of=copy bs=4096 | dd if={} of=copy bs=512 seek=3 conv=notrunc
""".replace("\n", "|").split("|")
FILE_ONLY = {"tac", "tar c"}  # (a pipe has no end to begin at, and no name)
# What a tool reads that does not read text: made by nurlbox itself.
OTHER = {"xxd -r": ["xxd", "-l", "{fifth}", "{}"], "gunzip": ["gzip", "-c", "{}"], "zcat": ["gzip", "-c", "{}"], "tar t": ["tar", "cf", "-", "{}"], "tar x": ["tar", "czf", "-", "{}"]}


def bounded():
    """One that takes all it can get is stopped by this, not by the machine."""
    resource.setrlimit(resource.RLIMIT_AS, (1 << 30, 1 << 30))


def peak(args, path, piped, where):
    """Kilobytes, and the exit status. (A child's peak begins with what its parent
    holds: this program keeps no more than a line or a piece.)"""
    source = open(path, "rb")
    p = subprocess.Popen([NB] + args, stdin=subprocess.PIPE if piped else source, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, cwd=where, preexec_fn=bounded)
    if piped:
        def feed():
            try:
                while piece := source.read(1 << 16):
                    p.stdin.write(piece)
                p.stdin.close()
            except OSError:
                pass
        t = threading.Thread(target=feed)
        t.start()
    _, status, usage = os.wait4(p.pid, 0)
    p.returncode = 0
    if piped:
        t.join()
    source.close()
    return usage.ru_maxrss, os.waitstatus_to_exitcode(status)


def one_block(path, n):
    """A gzip file of one block, however much it stands for: `a`, and then matches
    of 258 bytes from one byte back. Eight of them are 13 bytes."""
    bits, at = 0b011 | int(f"{0x30 + 97:08b}"[::-1], 2) << 3, 11
    for _ in range(16):
        bits |= int("11000101"[::-1], 2) << at
        at += 13
    head = bits.to_bytes((at + 7) // 8, "little")
    rounds = n // (258 * 8)
    crc, left = zlib.crc32(b"a"), rounds * 258 * 8
    with open(path, "wb") as f:
        f.write(b"\x1f\x8b\x08\0\0\0\0\0\0\3" + head[:1])
        for k in range(rounds):
            f.write(head[1:14])
        # (The end of the block is seven zero bits behind the 11 + 104 n.)
        f.write(bytes([head[1] & 7, 0]))
        while left:
            piece = b"a" * min(left, 1 << 16)
            crc = zlib.crc32(piece, crc)
            left -= len(piece)
        f.write(struct.pack("<II", crc, rounds * 258 * 8 + 1))


fails = 0
runs = 0
with tempfile.TemporaryDirectory(prefix="nurlbox-memory.") as work:
    files = {}
    line = b"%07d alpha beta\tgamma delta epsilon zeta\r\n"
    for n in (SMALL, LARGE):
        files[n] = os.path.join(work, f"text{n}")
        with open(files[n], "wb") as f:
            for k in range(n // len(line % 0)):
                f.write(line % k)
    others = {}
    for kind, make in OTHER.items():
        others[kind] = {}
        for n in (SMALL, LARGE):
            others[kind][n] = files[n] + "." + kind.replace(" ", "")
            with open(others[kind][n], "wb") as f:
                subprocess.run([NB] + [a.replace("{fifth}", str(n // 5)).replace("{}", files[n]) for a in make], stdout=f, stderr=subprocess.DEVNULL, check=True)
    for tool in [t.split() for t in TOOLS if t.strip()] + [["tac", "{}"]]:
        for piped in (False, True):
            whole = " ".join(tool)
            if piped and (any(whole.startswith(k) for k in FILE_ONLY) or tool.count("{}") > 1):
                continue
            seen = []
            for n in (SMALL, LARGE):
                path = next((made for kind, made in others.items() if whole.startswith(kind)), files)[n]
                where = tempfile.mkdtemp(dir=work)
                name = "-" if piped else path
                args = [a.replace("if={}", "status=none" if piped else "if=" + path).replace("{}", name) for a in tool]
                kb, status = peak(args, path, piped, where)
                seen.append(kb)
                if status not in (0, 1) or status == 1 and tool[0] not in ("grep", "comm"):
                    print(f"FAIL {' '.join(args)}: exit status {status}")
                    fails += 1
            runs += 1
            if seen[1] > seen[0] + MORE:
                print(f"FAIL {' '.join(tool)}{' (pipe)' if piped else ''}: {seen[0]} KB for {SMALL >> 20} MB, {seen[1]} KB for {LARGE >> 20} MB")
                fails += 1

    # A single block, and a byte of it that stands for a thousand.
    seen = []
    for n in (SMALL, LARGE, 8 * LARGE):
        path = os.path.join(work, f"block{n}.gz")
        one_block(path, n)
        kb, status = peak(["gunzip", "-c", path], path, False, work)
        seen.append(kb)
        out = subprocess.Popen([NB, "gunzip", "-c", path], stdout=subprocess.PIPE)
        count = subprocess.run([NB, "wc", "-c"], stdin=out.stdout, capture_output=True, text=True).stdout.strip()
        out.stdout.close()
        if status or out.wait() or count != str(n // (258 * 8) * 258 * 8 + 1):
            print(f"FAIL gunzip of one block of {n} bytes: status {status}, {count} bytes")
            fails += 1
    runs += 1
    if seen[2] > seen[0] + MORE or seen[2] > 12000:
        print(f"FAIL gunzip of one block: {seen} KB for 2, 32 and 256 MB")
        fails += 1

    # Without an end.
    counting = "i=0; while :; do echo $i word; i=$((i+1)); done"
    for tool in ("uniq", "nl", "od", "xxd", "hexdump", "base64", "strings", "rev", "fold", "cut -c1-9", "expand", "dos2unix", "comm - /dev/null", "paste -s"):
        source = subprocess.Popen(["sh", "-c", counting], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
        p = subprocess.Popen([NB] + tool.split(), stdin=source.stdout, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, preexec_fn=bounded)
        source.stdout.close()
        clock = threading.Timer(20, p.kill)
        clock.start()
        runs += 1
        if len(p.stdout.read(10)) < 10:
            print(f"FAIL {tool}: nothing written for an input without an end")
            fails += 1
        clock.cancel()
        p.stdout.close()
        source.kill()
        p.kill()
        source.wait()
        p.wait()
    for args, want in ((["head", "-c", "10", "/dev/zero"], 10), (["dd", "if=/dev/zero", "bs=1K", "count=3", "status=none"], 3072), (["od", "-N", "4", "/dev/zero"], None),
                       (["xxd", "-l", "16", "/dev/zero"], None), (["cmp", "-n", "9", "/dev/zero", "/dev/zero"], 0)):
        runs += 1
        try:
            out = subprocess.run([NB] + args, capture_output=True, timeout=20, preexec_fn=bounded)
            if out.returncode or want is not None and len(out.stdout) != want:
                print(f"FAIL {' '.join(args)}: status {out.returncode}, {len(out.stdout)} bytes")
                fails += 1
        except subprocess.TimeoutExpired:
            print(f"FAIL {' '.join(args)}: does not end")
            fails += 1
print(f"memory: {runs} checks, {fails} failed")
sys.exit(1 if fails else 0)
