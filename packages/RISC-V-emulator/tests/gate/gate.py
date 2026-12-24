#!/usr/bin/env python3
"""The speed gate: how many host instructions a guest instruction takes.

    tests/gate/gate.py EMULATOR [--record] [--only speed|growth]

Instructions are counted, not time, so a run says the same thing on any
machine: DynamoRIO's `inscount` counts the host's (DRRUN names its `drrun`,
INSCOUNT the client), the emulator's `--count` the guest's.

speed    One number per class of instructions, from what a run twice as long
         takes more, and one per benchmark program of tests/bench/, start and
         translation included. None may be more than 3 % above what
         tests/golden/speed.txt says; `--record` writes that file.
growth   Work that needs more and more code, blocks, memory, mappings or
         time, at 1, 2, 4 and 8 times the size. The slope of the host's
         instructions over the guest's, both as logarithms, is 1 when a guest
         instruction costs the same at any size; more than 1.05 is a failure.
"""
import argparse, concurrent.futures, math, os, re, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
TESTS = os.path.dirname(HERE)
GOLDEN = os.path.join(TESTS, "golden", "speed.txt")
OUT = os.path.join(os.path.dirname(TESTS), "build", "gate")
MARGIN = 1.03
STEEPEST = 1.05

CLASSES = """alu alu_imm shift index mul div compare load store walk branch_not
branch_taken atomic fp_add fp_single fp_mul fp_move call call_through""".split()
# name: rounds, and the size to start from
GROWTH = {"run": (20000, 1), "code": (400, 512), "blocks": (400, 512), "memory": (400, 512), "mappings": (4, 512)}


def fail(text):
    sys.exit("gate.py: " + text)


def tool(name, *places):
    for p in [os.environ.get(name)] + list(places):
        if p and os.path.exists(p):
            return p
    fail(f"set {name}")


def count(emu, args):
    """Host and guest instructions of one run."""
    p = subprocess.run([DRRUN, "-c", INSCOUNT, "--", *emu, "--deterministic", "--count", *args],
                       cwd=TESTS, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace")
    host = re.search(r"Instrumentation results: (\d+)", p.stdout)
    guest = re.search(r"instructions: (\d+)", p.stdout)
    if p.returncode or not host or not guest:
        fail(f"{' '.join(args)} ended with {p.returncode}: {p.stdout[-400:]}")
    return int(host[1]), int(guest[1])


def compile_guest(source, out, *flags):
    subprocess.run([ZIG, "cc", "-target", "riscv64-linux-musl", "-mcpu=baseline_rv64", "-O2", "-static",
                    *flags, *source, "-o", out], check=True, cwd=TESTS)


def each(work, items):
    with concurrent.futures.ThreadPoolExecutor(os.cpu_count()) as pool:
        return list(pool.map(work, items))


def speed(emu, kernels):
    def one_class(name):
        (h1, g1), (h2, g2) = count(emu, [kernels, name, "20000"]), count(emu, [kernels, name, "40000"])
        return name, (h2 - h1) / (g2 - g1)

    def one_program(name):
        exe = os.path.join(OUT, name)
        compile_guest([f"bench/{name}.c", "-lm"], exe)
        h, g = count(emu, ["--dir", "bench", exe])
        return name, h / g

    # what json_parse reads
    subprocess.run([sys.executable, "bench/gen_data.py"], check=True, cwd=TESTS, stdout=subprocess.DEVNULL)
    with open(os.path.join(TESTS, "golden", "bench.txt")) as f:
        programs = [line.split("\t")[0] for line in f if line.strip()]
    return each(one_class, CLASSES), each(one_program, programs)


def check_speed(emu, kernels, record):
    classes, programs = speed(emu, kernels)
    mean = math.exp(sum(math.log(r) for _, r in programs) / len(programs))
    if record:
        with open(GOLDEN, "w") as f:
            f.write("# host instructions for one of the guest's; tests/gate/gate.py --record\n")
            for n, r in classes + programs:
                f.write(f"{n} {r:.3f}\n")
    known = {}
    with open(GOLDEN) as f:
        for line in f:
            if line.strip() and line[0] != "#":
                n, r = line.split()
                known[n] = float(r)
    bad = 0
    for n, r in classes + programs:
        was = known.get(n)
        note = "no number recorded" if was is None else f"was {was:.3f}, SLOWER" if r > was * MARGIN + 0.002 else ""
        if not note and r < was / MARGIN:
            note = f"was {was:.3f}; record it"
        bad += "no number" in note or "SLOWER" in note
        print(f"  {n:24s} {r:7.3f}  {note}".rstrip())
    print(f"speed: {len(classes)} classes and {len(programs)} programs, {mean:.3f} host instructions for one of the guest's "
          f"in the programs' geometric mean, {bad} slower than recorded")
    return bad


def check_growth(emu, kernels):
    def one(job):
        name, times = job
        rounds, size = GROWTH[name]
        return count(emu, [kernels, name, str(rounds), str(size * times)])

    jobs = [(name, times) for name in GROWTH for times in (1, 2, 4, 8)]
    got = dict(zip(jobs, each(one, jobs)))
    bad = 0
    for name in GROWTH:
        points = [(math.log(got[name, t][1]), math.log(got[name, t][0])) for t in (1, 2, 4, 8)]
        mx, my = sum(x for x, _ in points) / 4, sum(y for _, y in points) / 4
        slope = sum((x - mx) * (y - my) for x, y in points) / sum((x - mx) ** 2 for x, _ in points)
        ratios = " ".join(f"{got[name, t][0] / got[name, t][1]:.3f}" for t in (1, 2, 4, 8))
        steep = slope > STEEPEST
        bad += steep
        print(f"  {name:10s} slope {slope:.3f}  host per guest at 1, 2, 4, 8 times: {ratios}{'  TOO STEEP' if steep else ''}")
    print(f"growth: {len(GROWTH)} ways to grow, {bad} steeper than {STEEPEST}")
    return bad


cli = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
cli.add_argument("emulator")
cli.add_argument("--record", action="store_true")
cli.add_argument("--only", choices=["speed", "growth"])
cli = cli.parse_args()
EMU = [os.path.abspath(cli.emulator)]
ZIG = tool("NURL_ZIG", "/opt/zig/zig")
DRRUN = tool("DRRUN")
INSCOUNT = tool("INSCOUNT", os.path.join(os.path.dirname(DRRUN), "..", "samples", "bin64", "libinscount.so"))
os.makedirs(OUT, exist_ok=True)
KERNELS = os.path.join(OUT, "kernels")
compile_guest(["gate/kernels.c", "guest/start.S"], KERNELS, "-nostdlib", "-ffreestanding", "-fno-builtin", "-fno-sanitize=all")
failures = 0
if cli.only != "growth":
    failures += check_speed(EMU, KERNELS, cli.record)
if cli.only != "speed":
    failures += check_growth(EMU, KERNELS)
sys.exit(1 if failures else 0)
