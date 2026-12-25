#!/usr/bin/env python3
"""run.py LUA REFERENCE [NAME …] [--count]

Runs the programs of this directory with two interpreters and compares what
they print and the time they take: the best of five runs, in seconds of CPU.
--count compares the instructions executed instead (valgrind, smaller inputs):
those do not depend on what else the machine does."""
import glob, math, os, re, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
SMALL = dict(binarytrees=10, coroutines=8, fannkuch=7, fib=24, mandelbrot=60, nbody=4000, objects=60000, queens=8,
             sieve=100000, sort=10000, spectral=40, strings=5000, words=30000)


def timed(exe, name):
    best = None
    for _ in range(5):
        p = subprocess.Popen([exe, os.path.join(HERE, name + ".lua")], stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        out = p.stdout.read()
        _, _, ru = os.wait4(p.pid, 0)
        t = ru.ru_utime + ru.ru_stime
        if best is None or t < best[0]: best = (t, out)
    return best


def counted(exe, name):
    p = subprocess.run(["valgrind", "--tool=cachegrind", "--cache-sim=no", "--cachegrind-out-file=/dev/null", exe,
                        os.path.join(HERE, name + ".lua"), str(SMALL[name])], capture_output=True, text=True)
    return int(re.search(r"I\s+refs:\s+([\d,]+)", p.stderr)[1].replace(",", "")) / 1e6, p.stdout


args = [x for x in sys.argv[1:] if x != "--count"]
count = len(args) < len(sys.argv) - 1
names = args[2:] or sorted(os.path.basename(x)[:-4] for x in glob.glob(HERE + "/*.lua"))
measure, unit = (counted, "M instructions") if count else (timed, "s")
logs = []
for name in names:
    x, y = measure(args[0], name), measure(args[1], name)
    logs.append(math.log(x[0] / y[0]))
    print("%-12s %9.2f %9.2f %s  x%.2f%s" % (name, x[0], y[0], unit, x[0] / y[0], "" if x[1] == y[1] else "  DIFFERENT OUTPUT"), flush=True)
print("geometric mean x%.2f" % math.exp(sum(logs) / len(logs)))
