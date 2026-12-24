#!/usr/bin/env python3
"""Time the benchmark programs on the emulator, on QEMU and natively.

    tests/gate/race.py EMULATOR [--scale N] [--runs N] [--interpret] [--also NAME=COMMAND] [NAME ...]

The programs are those of tests/bench/, built by one compiler (zig cc, -O2,
static, musl, no contraction of floating point, so that both compute the same)
for RV64GC and for x86-64. Every run is a process of its own,
from its start to its end, translation included; the time is the processor's,
the least of RUNS, and the runs of the different ways take turns. `--scale`
makes a program do its work N times over: at 1 most take a few hundredths of a
second natively and the translator counts for something, at 10 it hardly does.
`--also` adds another emulator, by the command that a program's path is put
behind, as often as wanted; where it prints something else than the rest, it
has no time.
"""
import argparse, math, os, re, resource, shlex, shutil, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
TESTS = os.path.dirname(HERE)

cli = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
cli.add_argument("emulator")
cli.add_argument("names", nargs="*")
cli.add_argument("--scale", type=int, default=1)
cli.add_argument("--runs", type=int, default=5)
cli.add_argument("--interpret", action="store_true")
cli.add_argument("--also", action="append", default=[], metavar="NAME=COMMAND")
cli = cli.parse_args()

ZIG = os.environ.get("NURL_ZIG") or shutil.which("zig") or "/opt/zig/zig"
QEMU = shutil.which("qemu-riscv64")
OUT = os.path.join(os.path.dirname(TESTS), "build", f"race{cli.scale}")
os.makedirs(OUT, exist_ok=True)
emulator = [os.path.abspath(cli.emulator)] + (["--interpret"] if cli.interpret else [])


def build(name, target, cpu):
    out = os.path.join(OUT, f"{name}.{target.split('-')[0]}")
    if not os.path.exists(out):
        with open(os.path.join(TESTS, "bench", name + ".c")) as f:
            text, n = re.subn(r"(#define BENCH_SCALE )1(ULL)?", rf"\g<1>{cli.scale}\g<2>", f.read())
        if n != 1:
            sys.exit(f"race.py: {name}.c has no BENCH_SCALE")
        source = os.path.join(OUT, name + ".c")
        with open(source, "w") as f:
            f.write(text)
        subprocess.run([ZIG, "cc", "-target", target, "-mcpu=" + cpu, "-O2", "-ffp-contract=off", "-static", "-I", os.path.join(TESTS, "bench"),
                        source, "-lm", "-o", out], check=True)
    return out


def once(command):
    before = resource.getrusage(resource.RUSAGE_CHILDREN)
    out = subprocess.run(command, cwd=TESTS, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL).stdout
    after = resource.getrusage(resource.RUSAGE_CHILDREN)
    return after.ru_utime - before.ru_utime + after.ru_stime - before.ru_stime, out


# what json_parse reads
subprocess.run([sys.executable, "bench/gen_data.py"], check=True, cwd=TESTS, stdout=subprocess.DEVNULL)
with open(os.path.join(TESTS, "golden", "bench.txt")) as f:
    names = cli.names or [line.split("\t")[0] for line in f if line.strip()]
others = {} if QEMU is None else {"qemu": [QEMU]}
others.update((name, shlex.split(command)) for name, command in (x.split("=", 1) for x in cli.also))
ways = ["native", "emulator", *others]
ratios = {w: {} for w in ways}
print(f"{'':24s}{'native':>9s}" + "".join(f"{w:>17s}" for w in ways[1:]))
for name in names:
    host = build(name, "x86_64-linux-musl", "baseline")
    guest = build(name, "riscv64-linux-musl", "baseline_rv64")
    commands = {"native": [host], "emulator": [*emulator, "--dir", "bench", guest]}
    commands.update((w, [*command, guest]) for w, command in others.items())
    best, said = {w: math.inf for w in ways}, {}
    for _ in range(cli.runs):
        for w in ways:
            t, said[w] = once(commands[w])
            best[w] = min(best[w], t)
    if said["emulator"] != said["native"]:
        sys.exit(f"race.py: {name} does not print the same here as natively")
    line = f"{name:24s}{best['native']:8.3f}s"
    for w in ways[1:]:
        if said[w] != said["native"]:
            line += f"{'-':>17s}"
            continue
        ratios[w][name] = best[w] / max(best["native"], 1e-6)
        line += f"{best[w]:8.3f}s {ratios[w][name]:6.2f}x"
    print(line, flush=True)


def geomean(values):
    return math.exp(sum(map(math.log, values)) / len(values))


for w in ways[1:]:
    worst = max(ratios[w], key=ratios[w].get)
    print(f"{w}: {geomean(ratios[w].values()):.2f} times native in the geometric mean, at worst {ratios[w][worst]:.2f} ({worst})")
for w in others:
    both = {n: ratios["emulator"][n] / r for n, r in ratios[w].items()}
    slower = [n for n, r in both.items() if r > 1]
    print(f"the emulator takes {geomean(both.values()):.2f} times as long as {w}; longer on: {', '.join(slower) or 'none'}")
