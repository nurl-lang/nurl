#!/usr/bin/env python3
"""Random instructions, run by the emulator and by QEMU, compared.

    tests/fuzz.py [--seed N] [--per-row N] [--rows REGEX] [--words FILE]

Draws instructions from the rows of ../a64/isa/a64.isa (or takes the words of
FILE, one in hex a line), leaves out what LLVM does not know as an instruction,
and puts each into a guest program between code that sets the registers, the
flags and a piece of memory, and code that stores what became of them. Branches,
exceptions and system instructions are left out: the programs in guests/ have
those. Needs clang, lld, llvm-objdump and qemu-aarch64. Exits 1 when an
instruction gave another result, or the emulator did not know it.
"""
import argparse, collections, os, random, re, struct, subprocess, sys, tempfile
from concurrent.futures import ThreadPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))
EMU = os.path.join(HERE, "..", "arm64-emulator")
ISA = os.path.join(HERE, "..", "..", "a64", "isa", "a64.isa")
SKIP = {"b", "bl", "br", "cb", "tb", "bcond", "branch", "sys", "misc-svc", "adr", "adrp", "excl", "lit", "hint"}
SKIP_NAMES = re.compile(r"^(b|bl|b\.cond|cbn?z.*|tbn?z|blr?|br|ret|svc|adrp?|ldlit.*|prfm.*|chkfeat|xpaclri|"
                        r"st?l?xr.*|stlxr.*|stxr.*|ldxr.*|ldaxr.*|dc\..*|ic\..*|brk|mrs.*|msr.*|smstop|sevl?|wf[ei]|yield)$")
# half precision, and what came after Armv8.0
LATER = re.compile(r"^((?!fcvt |fcvt[nl]2? )f|[su]cvtf)\S*\s.*(\bh\d|\.[248]?h)|^pmull2?\s.*1q|^(sqrdml[as]h|fcmla|fcadd|fmls?l2?|fmlal2?|frint(32|64).|bf\w+|[su]dot|usdot|sudot|"
                   r"[su]mmla|usmmla|fjcvtzs|rax1|sha\w+|aes\w+|sm\w+)\s")
STATE = 4 * 8 + 9 * 16 + 8 + 128  # x0-x3, v0-v7 and v31, base moved and flags, memory
SPECIAL = [0, 1, 2, 3, 31, 32, 63, 64, 0x7F, 0x80, 0xFF, 0x7FFF, 0x8000, 0xFFFF, 0x200000, 0x7FFFFFFF, 0x80000000,
           0xFFFFFFFF, 0x100000000, 0x7FFFFFFFFFFFFFFF, 0x8000000000000000, 0xFFFFFFFFFFFFFFFF]


def rows():
    for line in open(ISA):
        part = [p.strip() for p in line.split("|")]
        if line.startswith("#") or len(part) < 5:
            continue
        if not SKIP_NAMES.match(part[0]):
            yield part[0], part[1].replace("_", ""), part[4]


def draw(rng, pattern, memory):
    bits = [b if b in "01" else "0" if b == "." else rng.choice("01") for b in pattern]
    word = int("".join(bits), 2)
    where = {c: [31 - i for i, p in enumerate(pattern) if p == c] for c in "dnma"}

    def put(letter, value):
        nonlocal word
        if len(where[letter]) == 5:
            low = min(where[letter])
            word = word & ~(31 << low) | value << low
    for letter in "dma":
        put(letter, rng.choice([0, 1, 2, 3, 0, 1, 2, 3, 31]) if not memory else rng.randrange(4))
    put("n", rng.choice([0, 1, 2, 3, 0, 1, 2, 3, 31]) if not memory else 5)
    if memory:
        if where["m"]:
            put("m", 6)
        field = [31 - i for i, p in enumerate(pattern) if p == "i"]
        if len(field) >= 7 and rng.random() < 0.7:  # stay in the memory that is compared
            for bit in field[:-3]:
                word &= ~(1 << bit)
    return word


def fp(rng, single):
    kind = rng.randrange(6)
    if kind == 0:
        v = rng.choice([0.0, 1.0, 2.0, 0.5, 1.5, 2.5, float("inf"), 1e10, 2.0**31, 2.0**63, 3.7])
    elif kind == 1:
        return rng.choice([0x7FC00000, 0x7F800001, 1, 0x007FFFFF] if single else
                          [0x7FF8000000000000, 0x7FF0000000000001, 1, 0x000FFFFFFFFFFFFF])
    else:
        v = rng.uniform(-100, 100) * 10.0 ** rng.randrange(-3, 12)
    if rng.random() < 0.5:
        v = -v
    return struct.unpack("<I", struct.pack("<f", v))[0] if single else struct.unpack("<Q", struct.pack("<d", v))[0]


def value(rng):
    kind = rng.randrange(6)
    if kind == 0:
        return rng.choice(SPECIAL)
    if kind == 1:
        return fp(rng, False)
    if kind == 2:
        return fp(rng, True) | fp(rng, True) << 32
    if kind == 3:
        return rng.choice(SPECIAL[:18]) & 0xFFFFFFFF | (rng.choice(SPECIAL[:18]) & 0xFFFFFFFF) << 32
    return rng.getrandbits(64)


def program(cases):
    text = ["    .text", "    .global _start", "_start:", "    adrp x20, out", "    add x20, x20, :lo12:out",
            "    adrp x21, in", "    add x21, x21, :lo12:in"]
    data = []
    for word, state in cases:
        text += ["    ldp x0, x1, [x21], #16", "    ldp x2, x3, [x21], #16"]
        text += [f"    ldp q{i}, q{i+1}, [x21], #32" for i in (0, 2, 4, 6)]
        text += ["    ldp x6, x7, [x21], #16", "    add x5, x20, #248", "    add x8, x20, #184"]
        text += ["    mov x9, #0", "    1: str x7, [x8], #8", "    add x7, x7, x7, lsl #3", "    add x9, x9, #1",
                 "    cmp x9, #16", "    b.ne 1b"]
        flags = state[-1]
        # the flags: a conditional compare that fails takes them from its operand
        text += ["    mov sp, x5", "    mov v31.16b, v6.16b", "    cmp x9, x9", f"    ccmp x9, x9, #{flags}, ne", f"    .inst 0x{word:08x}"]
        text += ["    cset w10, mi", "    cset w11, eq", "    cset w12, cs", "    cset w13, vs",
                 "    orr w10, w10, w11, lsl #1", "    orr w10, w10, w12, lsl #2", "    orr w10, w10, w13, lsl #3",
                 "    sub x5, x5, x20", "    orr x10, x10, x5, lsl #8", "    mov x11, sp",
                 "    sub x11, x11, x20", "    bfi x10, x11, #40, #24",
                 "    stp x0, x1, [x20], #16", "    stp x2, x3, [x20], #16"]
        # register 31 went in as v6
        text += [f"    stp q{i}, q{i+1}, [x20], #32" for i in (0, 2, 4, 6)] + ["    str q31, [x20], #16"]
        text += ["    str x10, [x20], #8", "    add x20, x20, #128"]
        data += state[:-1]
    size = len(cases) * STATE + (1 << 17)
    text += ["    adrp x1, out", "    add x1, x1, :lo12:out", f"    ldr x2, ={len(cases) * STATE}", "    mov x0, #1",
             "    mov x8, #64", "    svc #0", "    mov x0, #0", "    mov x8, #93", "    svc #0", "    .ltorg",
             "    .data", "    .balign 16", "in:"]
    text += ["    .quad " + ", ".join(f"0x{v:x}" for v in data[i:i + 8]) for i in range(0, len(data), 8)]
    return "\n".join(text + ["    .bss", "    .balign 16", "out:", f"    .skip {size}"]) + "\n"


def run(command):
    p = subprocess.run(command, capture_output=True, timeout=60, env={"PATH": "/usr/bin:/bin"})
    return p.returncode, p.stdout, p.stderr.decode(errors="replace")


def show(state):
    x = struct.unpack("<4Q", state[:32])
    v = [state[32 + 16 * i:48 + 16 * i][::-1].hex() for i in range(9)]
    tail = struct.unpack("<Q", state[176:184])[0]
    return x, v, tail & 0xFF, (tail >> 8 & 0xFFFFFFFF, tail >> 40), state[184:].hex()


def batch(job):
    number, cases, work = job
    unknown, wrong, crashed, refused = [], [], [], []
    while cases:
        base = os.path.join(work, f"p{number}")
        with open(base + ".s", "w") as f:
            f.write(program(cases))
        subprocess.run(["clang", "--target=aarch64-linux-gnu", "-nostdlib", "-static", "-fuse-ld=lld", base + ".s", "-o",
                        base], check=True)
        code, want, _ = run(["qemu-aarch64", base])
        if code != 0:
            if len(cases) == 1:  # QEMU refuses it: nothing to compare with
                refused.append(cases[0][0])
                return unknown, wrong, crashed, refused
            half = len(cases) // 2
            for part in (cases[:half], cases[half:]):
                for mine, more in zip((unknown, wrong, crashed, refused), batch((number, part, work))):
                    mine += more
            return unknown, wrong, crashed, refused
        code, got, err = run([EMU, "--mem", "64", base])
        stopped = re.search(r"unknown instruction \(word (0x[0-9a-f]+)\)", err)
        if stopped:
            bad = int(stopped.group(1), 16)
            if all(w != bad for w, _ in cases):
                sys.exit(f"the harness itself needs {bad:#x}")
            unknown.append(bad)
            cases = [c for c in cases if c[0] != bad]
            continue
        if code != 0 or len(got) != len(want):
            if len(cases) == 1:
                crashed.append((cases[0][0], err.strip().split("\n")[0]))
                break
            half = len(cases) // 2
            for part in (cases[:half], cases[half:]):
                for mine, more in zip((unknown, wrong, crashed, refused), batch((number, part, work))):
                    mine += more
            break
        for i, (word, state) in enumerate(cases):
            a, b = want[i * STATE:(i + 1) * STATE], got[i * STATE:(i + 1) * STATE]
            if a != b:
                wrong.append((word, state, a, b))
        break
    return unknown, wrong, crashed, refused


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--seed", type=int, default=1)
    ap.add_argument("--per-row", type=int, default=12)
    ap.add_argument("--rows", default="")
    ap.add_argument("--words")
    ap.add_argument("--verbose", action="store_true")
    args = ap.parse_args()
    rng = random.Random(args.seed)
    drawn = []
    if args.words:
        drawn = [(int(w, 16), "") for w in open(args.words).read().split()]
    else:
        for name, pattern, cls in rows():
            if re.search(args.rows, name):
                memory = re.match(r"(load|store|ldmulti|ldrepl|lane|ldst|fpload|fpstore|vload|vstore|ld|st)", name + cls) and \
                    re.match(r"(ld|st)", name)
                n = args.per_row * (16 if name.startswith(("neon", "ldst.", "one", "shiftimm", "movi", "f")) else 1)
                drawn += [(draw(rng, pattern, memory), name) for _ in range(n)]
    names = dict(drawn)
    with tempfile.TemporaryDirectory() as work:
        with open(work + "/w.s", "w") as f:
            f.writelines(f".inst 0x{w:08x}\n" for w, _ in drawn)
        subprocess.run(["clang", "--target=aarch64-linux-gnu", "-c", work + "/w.s", "-o", work + "/w.o"], check=True)
        dump = subprocess.run(["llvm-objdump", "-d", "--no-show-raw-insn", "--mattr=+all", work + "/w.o"],
                              capture_output=True, text=True, check=True).stdout
        lines = re.findall(r"^\s*[0-9a-f]+:\s+(.*)$", dump, re.M)
        texts, cases = {}, []
        for (word, _), line in zip(drawn, lines):
            if "unknown" in line or not line.strip() or LATER.search(line):
                continue
            texts[word] = re.sub(r"\s+", " ", line)
            state = [value(rng) for _ in range(20)] + [rng.randrange(0, 60), rng.getrandbits(64) | 1, rng.randrange(16)]
            cases.append((word, state))
        jobs = [(i, cases[at:at + 200], work) for i, at in enumerate(range(0, len(cases), 200))]
        with ThreadPoolExecutor(max(1, (os.cpu_count() or 2) // 2)) as pool:
            done = list(pool.map(batch, jobs))
    unknown, wrong, crashed, refused = ([w for d in done for w in d[k]] for k in range(4))
    print(f"fuzz: seed {args.seed}, {len(cases)} instructions: {len(wrong)} wrong, {len(unknown)} not known, {len(crashed)} fatal, {len(refused)} refused by QEMU")
    if len(refused) + len(unknown) + len(crashed) >= len(cases):
        sys.exit("fuzz: nothing was compared")
    for word, why in crashed:
        print(f"FATAL {names[word]}: {word:#010x} {texts[word]}: {why}")
    seen = collections.Counter()
    for word, state, a, b in wrong:
        key = names[word] or texts[word].split()[0]
        seen[key] += 1
        if seen[key] > (99 if args.verbose else 1):
            continue
        print(f"WRONG {key}: {word:#010x} {texts[word]}")
        (x, v, fl, base, mem), (X, V, FL, BASE, MEM) = show(a), show(b)
        print("   in   x0-3", " ".join(f"{q:x}" for q in state[:4]), "flags", state[-1])
        for r in re.findall(r"\b[qvdshb]([0-7])\b", texts[word]):
            i = 4 + 2 * int(r)
            print(f"   in   v{r} {state[i+1]:016x}{state[i]:016x}")
        for i in range(4):
            if x[i] != X[i]:
                print(f"   x{i} qemu {x[i]:x} ours {X[i]:x}")
        for i in range(8):
            if v[i] != V[i]:
                print(f"   v{i} qemu {v[i]} ours {V[i]}")
        if fl != FL:
            print(f"   nzcv (n z c v from bit 0) qemu {fl:04b} ours {FL:04b}")
        if base != BASE:
            print(f"   x5 and sp qemu {base} ours {BASE}")
        if mem != MEM:
            print(f"   memory qemu {mem}\n          ours {MEM}")
    kinds = collections.defaultdict(list)
    for w in unknown:
        kinds[names[w] or texts[w].split()[0]].append(f"{w:#010x} {texts[w]}")
    for k, v in sorted(kinds.items()):
        print(f"NOT KNOWN {k} ({len(v)}): {v[0]}")
    if wrong:
        print("wrong, by row:", " ".join(f"{k}:{n}" for k, n in seen.most_common()))
    return 1 if wrong or unknown or crashed else 0


if __name__ == "__main__":
    sys.exit(main())
