#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""bench/wasmraw.py — the raw-measurement wasm/native benchmark.

A separate harness from bench/wasmbench.sh, over the same corpus
(bench/manifest.tsv) and the same sources. Nothing here changes
wasmbench.sh, its workflow or its report.

What it does, per benchmark row:

  * builds every cell's artefact: three languages native (each with its
    default flags and with the host CPU as target), NURL native with its
    stdlib's run-time CPU dispatch masked, and three wasm32-wasi modules;
  * runs every cell once untimed and compares the printed lines (the gate);
  * runs every cell REPS more times, the order of the cells shuffled anew
    each round from a recorded seed, the empty-program cells of every
    variant interleaved with the rest;
  * records, per run, wall-clock time, user and system CPU time and peak
    resident set size (bench/wasmraw_spawn.c: CLOCK_MONOTONIC around
    fork/wait4, rusage from wait4);
  * records compile times, artefact sizes, wasm module facts, the CPU and
    the CPU-dispatch tier the NURL standard library selects.

Subcommands:

  wasmraw.py list                         the row names, one JSON array
  wasmraw.py run  [--bench NAME]... --out PART.json
  wasmraw.py report PART.json... [--md FILE] [--json FILE]
  wasmraw.py all  [--bench NAME]...       run + report, default file names

Options (run / all):

  --scale N        workload multiplier written into each source's
                   BENCH_SCALE line before compiling (default 1)
  --reps N         timed runs per cell (default 5)
  --compile-reps N timed compiles per artefact (default 3)
  --timeout S      per-run wall-clock limit in seconds (default 1800)
  --seed N         seed of the run-order shuffle (default: from the clock)

Requires build/nurlc + stdlib/runtime.o (./build.sh), clang, rustc with the
wasm32-wasip1 target, zig, and wasmtime ($WASMTIME or PATH). wasmbuilder and
nwasm are built from packages/ by this script.
"""

import argparse
import datetime
import glob
import hashlib
import json
import os
import random
import re
import shutil
import statistics
import subprocess
import sys
import tempfile
import time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BENCH = os.path.join(ROOT, "bench")
MANIFEST = os.path.join(BENCH, "manifest.tsv")
NURLC = os.path.join(ROOT, "build", "nurlc")
RUNTIME_O = os.path.join(ROOT, "stdlib", "runtime.o")

sys.path.insert(0, BENCH)
import cpu_env  # noqa: E402  (bench/cpu_env.py)

SCHEMA = 1
OPT = "-O2"
RUST_OPT = "opt-level=2"
WASM_TARGET_C = "wasm32-wasi"
WASM_TARGET_RS = "wasm32-wasip1"

# Every NURL run-time CPU gate stdlib/runtime_core.c reads (nurl__cpu_env_off:
# the value "0" masks the feature, any other value leaves detection alone).
# Every cell gets all of them, set to "1", except the dispatch-off cell, which
# gets "0": the environment block is the same size in every cell.
NURL_CPU_GATES = ("NURL_CPU_V3", "NURL_CPU_V4", "NURL_CPU_AES", "NURL_CPU_VAES",
                  "NURL_CPU_VAES512", "NURL_CPU_SHA", "NURL_CPU_ADX", "NURL_CPU_IFMA")


# ── small helpers ────────────────────────────────────────────────

def die(msg):
    sys.stderr.write("wasmraw.py: %s\n" % msg)
    sys.exit(1)


def log(msg):
    sys.stderr.write(msg + "\n")
    sys.stderr.flush()


def first_line(argv):
    try:
        out = subprocess.run(argv, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                             cwd=ROOT, timeout=60).stdout.decode("utf-8", "replace")
    except (OSError, subprocess.TimeoutExpired):
        return ""
    return out.strip().splitlines()[0] if out.strip() else ""


def which(name):
    return shutil.which(name)


def median(xs):
    return statistics.median(xs) if xs else None


def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


# ── process measurement ──────────────────────────────────────────

SPAWN = None  # path of the built bench/wasmraw_spawn.c


def build_spawn(clang, build_dir):
    global SPAWN
    SPAWN = os.path.join(build_dir, "wasmraw_spawn")
    r = subprocess.run([clang, "-O2", os.path.join(BENCH, "wasmraw_spawn.c"), "-o", SPAWN],
                       stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    if r.returncode != 0:
        die("cannot build bench/wasmraw_spawn.c:\n" + r.stdout.decode("utf-8", "replace"))


def measure(argv, env, timeout_s, capture=False):
    """Run argv once from ROOT through bench/wasmraw_spawn.c. Returns a dict:
    status (ok / fail / timeout), exit, wall_ms, user_ms, sys_ms, maxrss_kib,
    and stdout (when capture). See wasmraw_spawn.c for what each one is."""
    outpath = "-"
    tmp = None
    if capture:
        fd, tmp = tempfile.mkstemp(prefix="wasmraw-out-")
        os.close(fd)
        outpath = tmp
    try:
        r = subprocess.run([SPAWN, str(int(timeout_s)), outpath, "--"] + list(argv),
                           stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                           stderr=subprocess.PIPE, env=env, cwd=ROOT)
        fields = r.stdout.decode().split()
        if r.returncode != 0 or len(fields) != 6:
            die("wasmraw_spawn failed on %s: %s" % (argv, r.stderr.decode("utf-8", "replace")))
        st, code, wall_ns, user_us, sys_us, rss = fields
        res = {
            "status": st,
            "exit": int(code),
            "wall_ms": int(wall_ns) / 1e6,
            "user_ms": int(user_us) / 1000.0,
            "sys_ms": int(sys_us) / 1000.0,
            "maxrss_kib": int(rss),
        }
        if capture:
            with open(tmp, "rb") as f:
                res["stdout"] = f.read().decode("utf-8", "replace")
        return res
    finally:
        if tmp:
            try:
                os.unlink(tmp)
            except OSError:
                pass


def timed_build(argv, env=None, stdout_path=None):
    """Run a build command; returns wall ms or raises on failure."""
    t0 = time.perf_counter_ns()
    if stdout_path:
        with open(stdout_path, "wb") as f:
            r = subprocess.run(argv, stdout=f, stderr=subprocess.PIPE, cwd=ROOT, env=env)
    else:
        r = subprocess.run(argv, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                           cwd=ROOT, env=env)
    t1 = time.perf_counter_ns()
    if r.returncode != 0:
        msg = (r.stderr or r.stdout or b"").decode("utf-8", "replace")[-2000:]
        raise RuntimeError("build failed: %s\n%s" % (" ".join(argv), msg))
    return (t1 - t0) / 1e6


# ── wasm module facts ────────────────────────────────────────────

def _uleb(b, i):
    v = shift = 0
    while True:
        x = b[i]
        i += 1
        v |= (x & 0x7F) << shift
        shift += 7
        if not x & 0x80:
            return v, i


def wasm_sections(b):
    """[(id, name_or_None, payload_start, payload_end, section_start)]"""
    if b[:4] != b"\0asm":
        return []
    out, i = [], 8
    while i < len(b):
        start = i
        sid = b[i]
        size, j = _uleb(b, i + 1)
        end = j + size
        name = None
        if sid == 0:
            n, k = _uleb(b, j)
            name = b[k:k + n].decode("utf-8", "replace")
        out.append((sid, name, j, end, start))
        i = end
    return out


def wasm_strip_custom(b):
    """The module with every custom section (id 0) removed."""
    parts = [b[:8]]
    for sid, _name, _ps, pe, ss in wasm_sections(b):
        if sid != 0:
            parts.append(b[ss:pe])
    return b"".join(parts)


def wasm_target_features(b):
    for sid, name, ps, pe, _ in wasm_sections(b):
        if sid == 0 and name == "target_features":
            n, i = _uleb(b, ps)
            i += n  # skip the section name
            count, i = _uleb(b, i)
            feats = []
            for _ in range(count):
                prefix = chr(b[i])
                ln, i = _uleb(b, i + 1)
                feats.append(prefix + b[i:i + ln].decode("utf-8", "replace"))
                i += ln
            return feats
    return None


def wasm_function_bodies(b):
    """Instruction bytes of every defined function (locals skipped), plus the
    local declarations, in code-section order."""
    for sid, _name, ps, pe, _ in wasm_sections(b):
        if sid != 10:
            continue
        n, i = _uleb(b, ps)
        bodies = []
        for _ in range(n):
            size, i = _uleb(b, i)
            end = i + size
            ngroups, k = _uleb(b, i)
            locals_ = []
            for _ in range(ngroups):
                cnt, k = _uleb(b, k)
                locals_.extend([b[k]] * cnt)
                k += 1
            bodies.append((locals_, b[k:end]))
            i = end
        return bodies
    return []


def nwasm_inline_bodies():
    """The function bodies packages/nwasm replaces by inline code when a module
    calls them: `@ __m3_* → s { ^ `<hex>` }` in packages/nwasm/src/interp.nu.
    Read from the source, so the list is the one the measured nwasm carries."""
    path = os.path.join(ROOT, "packages", "nwasm", "src", "interp.nu")
    try:
        src = open(path, encoding="utf-8").read()
    except OSError:
        return {}
    return {m.group(1): bytes.fromhex(m.group(2))
            for m in re.finditer(r"@ (__m3_[a-z0-9_]+) → s \{ \^ `([0-9a-f]+)` \}", src)}


def wasm_facts(path, inline_bodies):
    b = open(path, "rb").read()
    bodies = wasm_function_bodies(b)
    matched = {}
    for name, want in inline_bodies.items():
        c = sum(1 for loc, ins in bodies if ins == want and all(t == 0x7E for t in loc))
        if c:
            matched[name] = c
    return {
        "bytes": len(b),
        "bytes_without_custom_sections": len(wasm_strip_custom(b)),
        "custom_sections": [n for sid, n, *_ in wasm_sections(b) if sid == 0],
        "defined_functions": len(bodies),
        "target_features": wasm_target_features(b),
        "nwasm_inlined_functions": matched,
    }


def native_facts(path):
    size = os.path.getsize(path)
    stripped = None
    strip = which("llvm-strip") or which("strip")
    if strip:
        with tempfile.TemporaryDirectory() as d:
            o = os.path.join(d, "s")
            if subprocess.run([strip, "-o", o, path], stdout=subprocess.DEVNULL,
                              stderr=subprocess.DEVNULL).returncode == 0:
                stripped = os.path.getsize(o)
    debug = []
    r = subprocess.run(["readelf", "-S", "-W", path], stdout=subprocess.PIPE,
                       stderr=subprocess.DEVNULL) if which("readelf") else None
    if r and r.returncode == 0:
        debug = sorted(set(re.findall(r"\s(\.debug_[a-z_]+)\s", r.stdout.decode())))
    return {"bytes": size, "bytes_stripped": stripped, "debug_sections": debug}


# ── toolchains ───────────────────────────────────────────────────

class Toolchain:
    def __init__(self):
        missing = []
        if not (os.access(NURLC, os.X_OK) and os.path.isfile(RUNTIME_O)):
            missing.append("nurlc + stdlib/runtime.o (./build.sh)")
        self.clang = which("clang") or missing.append("clang")
        self.rustc = which("rustc") or missing.append("rustc")
        home = os.environ.get("NURL_HOME", os.path.expanduser("~/.nurl"))
        # Resolved once; wasmbuilder is handed the same path as $NURL_ZIG, so
        # the C and NURL wasm columns are linked by one zig. An empty or
        # non-executable $NURL_ZIG falls through to the next candidate.
        self.zig = None
        for cand in (os.environ.get("NURL_ZIG") or "", os.path.join(home, "zig", "zig"),
                     which("zig") or ""):
            if cand and os.path.isfile(cand) and os.access(cand, os.X_OK):
                self.zig = os.path.abspath(cand)
                break
        if not self.zig:
            missing.append("zig")
        self.wasmtime = os.environ.get("WASMTIME") or which("wasmtime") or (
            os.path.expanduser("~/.wasmtime/bin/wasmtime")
            if os.access(os.path.expanduser("~/.wasmtime/bin/wasmtime"), os.X_OK) else None)
        if not self.wasmtime:
            missing.append("wasmtime")
        if self.rustc and subprocess.run([self.rustc, "--print", "target-libdir", "--target",
                                          WASM_TARGET_RS], stdout=subprocess.DEVNULL,
                                         stderr=subprocess.DEVNULL).returncode != 0:
            missing.append("rust std for %s" % WASM_TARGET_RS)
        if missing:
            die("missing toolchain: " + ", ".join(missing))
        # The FFI libraries the NURL runtime may have been built against, as
        # bench.sh / wasmbench.sh detect them.
        self.extra_libs = []
        for marker, pc in (("runtime.curl", "libcurl"), ("runtime.openssl", "openssl"),
                           ("runtime.sqlite3", "sqlite3"), ("runtime.pq", "libpq"),
                           ("runtime.z", "zlib"), ("runtime.zstd", "libzstd")):
            if os.path.isfile(os.path.join(ROOT, "stdlib", marker)):
                r = subprocess.run(["pkg-config", "--libs", pc], stdout=subprocess.PIPE,
                                   stderr=subprocess.DEVNULL)
                self.extra_libs += r.stdout.decode().split()

    def build_packages(self, build_dir):
        """wasmbuilder and nwasm from this checkout, NURL_SPLIT=0 (as
        wasmbench.sh builds them)."""
        self.wasmbuilder = os.path.join(build_dir, "wasmbuilder")
        self.nwasm = os.path.join(build_dir, "nwasm")
        env = dict(os.environ, NURL_SPLIT="0", NURL_STDLIB=ROOT)
        for name, out in (("wasmbuilder", self.wasmbuilder), ("nwasm", self.nwasm)):
            log("  building packages/%s" % name)
            r = subprocess.run([os.path.join(ROOT, "nurl.sh"),
                                "packages/%s/src/main.nu" % name, out],
                               stdout=subprocess.PIPE, stderr=subprocess.STDOUT, cwd=ROOT, env=env)
            if r.returncode != 0:
                sys.stderr.write(r.stdout.decode("utf-8", "replace")[-4000:])
                die("failed to build packages/%s" % name)
        # wasmbuilder's environment: this checkout's nurlc and stdlib, the zig
        # resolved above, and a NURL_HOME private to this run, so its object
        # cache ($NURL_HOME/build/wasmbuilder: runtime.wasm.o, keyed by the
        # C source but not by the compiler) starts empty and is filled by
        # this run's zig only.
        # Native builds: nurlc reads $NURL_STDLIB, pinned to this checkout so
        # native and wasm cells compile the same standard library.
        self.native_env = dict(os.environ, NURL_STDLIB=ROOT)
        self.wb_env = dict(os.environ, NURLC=NURLC, NURL_STDLIB=ROOT, NURL_ZIG=self.zig,
                           NURL_HOME=os.path.join(build_dir, "nurl-home"),
                           NURL_WASM_NO_DOWNLOAD="1")
        os.makedirs(self.wb_env["NURL_HOME"], exist_ok=True)
        # First use compiles runtime.c to runtime.wasm.o and caches it; done
        # here so no compile timing carries it.
        subprocess.run([self.wasmbuilder, "--doctor"], stdout=subprocess.DEVNULL,
                       stderr=subprocess.DEVNULL, cwd=ROOT, env=self.wb_env)

    def versions(self):
        return {
            "nurl": first_line([NURLC, "--version"]) or first_line(
                ["git", "-C", ROOT, "describe", "--tags", "--always", "--dirty"]),
            "clang": first_line([self.clang, "--version"]),
            "rustc": first_line([self.rustc, "--version"]),
            "zig": "zig " + first_line([self.zig, "version"]),
            "wasmtime": first_line([self.wasmtime, "--version"]),
            "wasmbuilder": first_line([self.wasmbuilder, "--version"]),
            "nwasm": first_line([self.nwasm, "--version"]),
            "python": sys.version.split()[0],
        }


# ── artefacts and cells ──────────────────────────────────────────
#
# An artefact is a compiled file. A cell is an artefact plus how it is run
# (runtime, environment). Several cells can share an artefact.

def nurl_native_lto_flags():
    """The LTO flags of the nurl native link on this host. On Linux, nurl.sh
    starts every function on a 64-byte line; the bench links the same way, or
    a hot loop's place (and its speed) would depend on unrelated code."""
    align = ["-Wl,-plugin-opt,-align-all-functions=6"] if sys.platform.startswith("linux") else []
    return ["-flto"] + align


def part_nurl_native_lto(part):
    """The LTO flags a part's nurl native cells were linked with, as the part
    recorded them when it was built. A part from before the record linked
    with plain -flto. Never the reporting host's flags: a part built on Linux
    may be reported elsewhere."""
    return part["settings"].get("nurl_native_lto", ["-flto"])


def nurl_native_build_line(parts):
    """The "Artefact built with" text of the nurl.native cell."""
    flags = [" ".join(part_nurl_native_lto(p)) for p in parts]
    one = len(set(flags)) == 1
    line = ("`nurlc <src.nu>` → `.ll`; `clang %s %s -Wl,--as-needed <.ll> stdlib/runtime.o "
            "-lm -lpthread` (+ the FFI libs the runtime was built against)"
            % (OPT, flags[0] if one else "<lto>"))
    if not one:
        line += "; `<lto>`: " + "; ".join("part %d `%s`" % (i, f) for i, f in enumerate(flags))
    return line


def artefact_commands(tc, lang, kind, src, out):
    """[(label, argv, stdout_path_or_None)] building `out` from `src`."""
    if lang == "nurl" and kind in ("native", "native.march-native"):
        ll = out + ".ll"
        march = ["-march=native"] if kind == "native.march-native" else []
        return [("nurlc", [NURLC, src], ll),
                ("clang", [tc.clang, OPT] + march + nurl_native_lto_flags()
                 + ["-Wl,--as-needed", ll, RUNTIME_O, "-lm", "-lpthread"] + tc.extra_libs
                 + ["-o", out], None)]
    if lang == "c" and kind == "native":
        return [("clang", [tc.clang, OPT, src, "-lm", "-o", out], None)]
    if lang == "c" and kind == "native.march-native":
        # -ffp-contract=off: with -march=native clang may fuse a*b+c into one
        # FMA instruction (its default is -ffp-contract=on), which rounds once
        # instead of twice; nbody then prints a different checksum.
        return [("clang", [tc.clang, OPT, "-march=native", "-ffp-contract=off", src, "-lm",
                           "-o", out], None)]
    if lang == "rust" and kind == "native":
        return [("rustc", [tc.rustc, "-C", RUST_OPT, src, "-o", out], None)]
    if lang == "rust" and kind == "native.march-native":
        return [("rustc", [tc.rustc, "-C", RUST_OPT, "-C", "target-cpu=native", src,
                           "-o", out], None)]
    if lang == "nurl" and kind == "wasm":
        return [("wasmbuilder", [tc.wasmbuilder, "-q", src, "-o", out], None)]
    if lang == "c" and kind == "wasm":
        return [("zig cc", [tc.zig, "cc", "--target=" + WASM_TARGET_C, OPT, src, "-lm",
                            "-o", out], None)]
    if lang == "rust" and kind == "wasm":
        return [("rustc", [tc.rustc, "--target", WASM_TARGET_RS, "-C", RUST_OPT, src,
                           "-o", out], None)]
    raise ValueError((lang, kind))


EXT = {"nurl": "nu", "c": "c", "rust": "rs"}
ARTEFACTS = [(lang, kind) for lang in ("nurl", "c", "rust")
             for kind in ("native", "native.march-native", "wasm")]


def cell_defs(tc):
    """[(cell_id, lang, artefact_kind, runner, cpu_gates_value)] in a fixed
    order; runner is None (exec the artefact), 'wasmtime' or 'nwasm'."""
    cells = []
    for lang in ("nurl", "c", "rust"):
        cells.append(("%s.native" % lang, lang, "native", None, "1"))
        if lang == "nurl":
            cells.append(("nurl.native.dispatch-off", lang, "native", None, "0"))
        cells.append(("%s.native.march-native" % lang, lang, "native.march-native", None, "1"))
    for lang in ("nurl", "c", "rust"):
        cells.append(("%s.wasm.wasmtime" % lang, lang, "wasm", "wasmtime", "1"))
        cells.append(("%s.wasm.nwasm" % lang, lang, "wasm", "nwasm", "1"))
    return cells


def cell_argv(tc, runner, artefact):
    if runner is None:
        return [artefact]
    if runner == "wasmtime":
        return [tc.wasmtime, "run", "-C", "cache=n", "--dir", ".", artefact]
    return [tc.nwasm, "run", "--dir", ".", artefact]


def cell_env(gates_value):
    env = dict(os.environ)
    for g in NURL_CPU_GATES:
        env[g] = gates_value
    return env


def describe_cell(cell_id):
    """The run line of a cell, for the report (artefact paths symbolic)."""
    lang, kind = cell_id.split(".")[0], cell_id.split(".", 1)[1]
    gates = "0" if kind == "native.dispatch-off" else "1"
    env = " ".join("%s=%s" % (g, gates) for g in NURL_CPU_GATES)
    art = {"native": "<%s native>", "native.dispatch-off": "<%s native>",
           "native.march-native": "<%s native -march>", "wasm.wasmtime": "<%s wasm>",
           "wasm.nwasm": "<%s wasm>"}[kind] % lang
    run = {"wasm.wasmtime": "wasmtime run -C cache=n --dir . " + art,
           "wasm.nwasm": "nwasm run --dir . " + art}.get(kind, art)
    return env, run


# ── workload scale ───────────────────────────────────────────────

SCALE_PATTERNS = {
    "nu": (r"^([ \t]*: u64 BENCH_SCALE )1$", r"\g<1>{}"),
    "c": (r"^(#define BENCH_SCALE )1ULL$", r"\g<1>{}ULL"),
    "rs": (r"^(const BENCH_SCALE: u64 = )1;$", r"\g<1>{};"),
}


def scaled_source(bench, ext, scale, src_dir):
    path = os.path.join(BENCH, "%s.%s" % (bench, ext))
    text = open(path, encoding="utf-8").read()
    pat, rep = SCALE_PATTERNS[ext]
    hits = len(re.findall(pat, text, flags=re.M))
    if hits != 1:
        die("%s: expected exactly one BENCH_SCALE definition, found %d" % (path, hits))
    if scale == 1:
        return path
    out = os.path.join(src_dir, "%s.%s" % (bench, ext))
    with open(out, "w", encoding="utf-8") as f:
        f.write(re.sub(pat, rep.format(scale), text, flags=re.M))
    return out


def read_manifest():
    rows = []
    with open(MANIFEST, encoding="utf-8") as f:
        for line in f:
            line = line.rstrip("\n")
            if not line or line.startswith("#"):
                continue
            parts = line.split("\t")
            rows.append({"name": parts[0], "blurb": parts[1] if len(parts) > 1 else "",
                         "measures": parts[2] if len(parts) > 2 else ""})
    return rows


# The largest scale each row's sources represent; the global limit otherwise.
MAX_SCALE_ANY = 10 ** 9 - 1
MAX_SCALE = {"json_parse": (2 ** 31 - 1) // 20}
MAX_SCALE_WHY = {"json_parse": "its C and Rust loop bounds are 20 * BENCH_SCALE in a 32-bit int"}


FLOOR_SOURCES = {
    "nu": "@ main → i {\n    ^ 0\n}\n",
    "c": "int main(void) { return 0; }\n",
    "rs": "fn main() {}\n",
}

PROBE_NU = """$ `stdlib/std/chacha20poly1305.nu`
$ `stdlib/std/x25519.nu`
@ main → i {
    ( nurl_println ( chacha20poly1305_cpu_tier ) )
    ( nurl_println ( x25519_cpu_tier ) )
    ^ 0
}
"""


# ── the run ──────────────────────────────────────────────────────

def host_facts():
    vendor, flags = cpu_env.read_cpuinfo()
    model = ""
    try:
        with open("/proc/cpuinfo") as f:
            for line in f:
                if line.startswith("model name"):
                    model = line.split(":", 1)[1].strip()
                    break
    except OSError:
        pass
    mem = 0
    try:
        with open("/proc/meminfo") as f:
            mem = int(f.readline().split()[1])
    except (OSError, ValueError, IndexError):
        pass
    gov = None
    try:
        gov = open("/sys/devices/system/cpu/cpu0/cpufreq/scaling_governor").read().strip()
    except OSError:
        pass
    return {
        "label": os.environ.get("BENCH_HOST_LABEL", "%s %s" % (os.uname().sysname,
                                                                os.uname().machine)),
        "kernel": "%s %s %s" % (os.uname().sysname, os.uname().release, os.uname().machine),
        "cpu_model": model,
        "cpu_vendor": vendor,
        "cpu_flags": flags,
        "cpu_family": cpu_env.family_of({"cpu_vendor": vendor, "cpu_flags": " ".join(flags)}),
        "logical_cpus": os.cpu_count(),
        "mem_kib": mem,
        "scaling_governor": gov,
    }


def build_set(tc, label, sources, out_dir, compile_reps):
    """Build the nine artefacts of one row (or of the floor). Returns
    {(lang, kind): {"path", "compile_ms": {step: [ms...]}, "error"}}."""
    arts = {}
    for lang, kind in ARTEFACTS:
        ext = ".wasm" if kind == "wasm" else ".bin"
        out = os.path.join(out_dir, "%s.%s.%s%s" % (label, lang, kind, ext))
        steps = artefact_commands(tc, lang, kind, sources[EXT[lang]], out)
        times = {s[0]: [] for s in steps}
        err = None
        try:
            for _ in range(compile_reps):
                for name, argv, so in steps:
                    times[name].append(timed_build(
                        argv, env=tc.wb_env if name == "wasmbuilder" else tc.native_env,
                        stdout_path=so))
        except RuntimeError as e:
            err = str(e)
        arts[(lang, kind)] = {"path": out, "compile_ms": times, "error": err}
    return arts


def run_row(tc, args, bench, rows_meta, build_dir, src_dir, inline_bodies, rng):
    """Build, gate and time one benchmark row together with the floor cells.
    Returns the row's result dict."""
    log("== %s" % bench)
    sources = {ext: scaled_source(bench, ext, args.scale, src_dir) for ext in ("nu", "c", "rs")}
    arts = build_set(tc, bench, sources, build_dir, args.compile_reps)
    floor_dir = os.path.join(build_dir, "floor")
    os.makedirs(floor_dir, exist_ok=True)
    fsrc = {}
    for ext, text in FLOOR_SOURCES.items():
        fsrc[ext] = os.path.join(floor_dir, "floor.%s" % ext)
        with open(fsrc[ext], "w") as f:
            f.write(text)
    farts = build_set(tc, "floor", fsrc, floor_dir, args.compile_reps)

    defs = cell_defs(tc)
    # every timed unit: (row cell or floor cell)
    units = []
    for cid, lang, kind, runner, gates in defs:
        for which_, a in (("row", arts), ("floor", farts)):
            art = a[(lang, kind)]
            units.append({"unit": which_, "cell": cid, "artefact": art,
                          "argv": cell_argv(tc, runner, art["path"]),
                          "env": cell_env(gates), "samples": [], "status": "ok"})

    # ── the gate: one untimed run of every unit ──
    for u in units:
        if u["artefact"]["error"]:
            u["status"], u["gate"] = "build-failed", None
            continue
        g = measure(u["argv"], u["env"], args.timeout, capture=True)
        u["gate"] = {"status": g["status"], "exit": g["exit"], "stdout": g["stdout"],
                     "wall_ms": g["wall_ms"]}
        if g["status"] != "ok":
            u["status"] = g["status"]
    row_units = [u for u in units if u["unit"] == "row"]
    outputs = {}
    for u in row_units:
        if u["status"] == "ok":
            outputs.setdefault(u["gate"]["stdout"], []).append(u["cell"])
    majority = None
    if outputs:
        best = max(outputs.items(), key=lambda kv: len(kv[1]))
        if len(best[1]) * 2 > len(row_units) and best[0].strip():
            majority = best[0]
    for u in row_units:
        if u["status"] == "ok" and (majority is None or u["gate"]["stdout"] != majority):
            u["status"] = "mismatch"
    for u in units:
        if u["unit"] == "floor" and u["status"] == "ok" and u["gate"]["stdout"] != "":
            u["status"] = "mismatch"

    # ── timed rounds ──
    seq = []
    for r in range(args.reps):
        order = [u for u in units if u["status"] == "ok"]
        rng.shuffle(order)
        seq.append([("%s:%s" % (u["unit"], u["cell"])) for u in order])
        for k, u in enumerate(order):
            log("  %s round %d/%d  %3d/%d  %s %s" % (bench, r + 1, args.reps, k + 1, len(order),
                                                    u["unit"], u["cell"]))
            m = measure(u["argv"], u["env"], args.timeout)
            if m["status"] != "ok":
                u["status"] = m["status"]
            m.pop("status")
            m.pop("exit")
            u["samples"].append(m)

    def unit_json(u):
        art = u["artefact"]
        return {"status": u["status"], "gate": u["gate"], "samples": u["samples"],
                "argv": [os.path.relpath(a, ROOT) if os.path.isabs(a) and a.startswith(ROOT)
                         else a for a in u["argv"]]}

    artefacts_json = {}
    for (lang, kind), a in list(arts.items()):
        fa = farts[(lang, kind)]
        entry = {"compile_ms": a["compile_ms"], "error": a["error"],
                 "floor_compile_ms": fa["compile_ms"], "floor_error": fa["error"]}
        if not a["error"]:
            entry["sha256"] = sha256_file(a["path"])
            entry["facts"] = (wasm_facts(a["path"], inline_bodies) if kind == "wasm"
                              else native_facts(a["path"]))
        if not fa["error"]:
            entry["floor_facts"] = (wasm_facts(fa["path"], inline_bodies) if kind == "wasm"
                                    else native_facts(fa["path"]))
        artefacts_json["%s.%s" % (lang, kind)] = entry

    meta = next((m for m in rows_meta if m["name"] == bench), {})
    return {
        "name": bench,
        "blurb": meta.get("blurb", ""),
        "measures": meta.get("measures", ""),
        "majority_output": majority,
        "cells": {u["cell"]: unit_json(u) for u in units if u["unit"] == "row"},
        "floor_cells": {u["cell"]: unit_json(u) for u in units if u["unit"] == "floor"},
        "artefacts": artefacts_json,
        "run_order": seq,
    }


def probe_tiers(tc, build_dir):
    """What the NURL stdlib's CPU dispatch selects on this host, native with
    and without the gates masked, and inside the wasm module on each runtime."""
    d = os.path.join(build_dir, "probe")
    os.makedirs(d, exist_ok=True)
    src = os.path.join(d, "tiers.nu")
    with open(src, "w", encoding="utf-8") as f:
        f.write(PROBE_NU)
    res = {"source": PROBE_NU}
    try:
        native = os.path.join(d, "tiers.bin")
        for _, argv, so in artefact_commands(tc, "nurl", "native", src, native):
            timed_build(argv, env=tc.native_env, stdout_path=so)
        wasm = os.path.join(d, "tiers.wasm")
        for _, argv, so in artefact_commands(tc, "nurl", "wasm", src, wasm):
            timed_build(argv, env=tc.wb_env, stdout_path=so)
    except RuntimeError as e:
        res["error"] = str(e)
        return res
    for key, argv, gates in (("native", [native], "1"),
                             ("native.dispatch-off", [native], "0"),
                             ("wasm.wasmtime", cell_argv(tc, "wasmtime", wasm), "1"),
                             ("wasm.nwasm", cell_argv(tc, "nwasm", wasm), "1")):
        m = measure(argv, cell_env(gates), 120, capture=True)
        res[key] = m["stdout"].split() if m["status"] == "ok" else ["<%s>" % m["status"]]
    res["lines"] = ["chacha20poly1305_cpu_tier", "x25519_cpu_tier"]
    return res


def part_settings(args, seed):
    """How a part was built and run, recorded in the part: the report reads
    these, never the reporting host."""
    return {"scale": args.scale, "reps": args.reps, "compile_reps": args.compile_reps,
            "timeout_s": args.timeout, "seed": seed, "opt": OPT, "rust_opt": RUST_OPT,
            "wasm_target_c": WASM_TARGET_C, "wasm_target_rust": WASM_TARGET_RS,
            "nurl_cpu_gates": list(NURL_CPU_GATES),
            "nurl_native_lto": nurl_native_lto_flags()}


def cmd_run(args, write_to=None):
    rows_meta = read_manifest()
    names = [m["name"] for m in rows_meta]
    selected = args.bench or names
    for b in selected:
        if b not in names:
            die("unknown benchmark %r (not in bench/manifest.tsv)" % b)
        if args.scale > MAX_SCALE.get(b, MAX_SCALE_ANY):
            die("%s supports --scale up to %d (%s)" % (b, MAX_SCALE[b], MAX_SCALE_WHY[b]))
    if not os.path.isfile(os.path.join(BENCH, "data.json")):
        subprocess.run([sys.executable, os.path.join(BENCH, "gen_data.py")], cwd=ROOT, check=True)
    seed = args.seed if args.seed is not None else time.time_ns() % (1 << 31)
    rng = random.Random(seed)
    # A directory of its own per run: two runs never share a build file.
    build_dir = os.path.join(BENCH, "_wasmraw", "x%d-%s-%d" % (
        args.scale, time.strftime("%Y%m%dT%H%M%S"), os.getpid()))
    src_dir = os.path.join(build_dir, "src")
    os.makedirs(src_dir, exist_ok=True)

    tc = Toolchain()
    build_spawn(tc.clang, build_dir)
    tc.build_packages(build_dir)
    # One untimed build of every artefact kind from the empty programs: the
    # first `zig cc` and `rustc --target wasm32-wasip1` of a fresh machine
    # populate their caches, and no compile timing should carry that.
    warm = os.path.join(build_dir, "warm")
    os.makedirs(warm, exist_ok=True)
    wsrc = {}
    for ext, text in FLOOR_SOURCES.items():
        wsrc[ext] = os.path.join(warm, "warm.%s" % ext)
        with open(wsrc[ext], "w") as f:
            f.write(text)
    for k, a in build_set(tc, "warm", wsrc, warm, 1).items():
        if a["error"]:
            die("warm-up build failed for %s: %s" % (k, a["error"]))
    inline_bodies = nwasm_inline_bodies()
    started = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    part = {
        "schema": SCHEMA,
        "kind": "wasmraw-part",
        "started_utc": started,
        "commit": first_line(["git", "-C", ROOT, "rev-parse", "HEAD"]) or "unknown",
        "run_url": os.environ.get("BENCH_RUN_URL", ""),
        "job": os.environ.get("BENCH_JOB_LABEL", ""),
        "host": host_facts(),
        "toolchains": tc.versions(),
        "settings": part_settings(args, seed),
        "nwasm_inline_bodies": {k: v.hex() for k, v in inline_bodies.items()},
        "tiers": probe_tiers(tc, build_dir),
        "rows": [],
    }
    for b in selected:
        part["rows"].append(run_row(tc, args, b, rows_meta, build_dir, src_dir,
                                    inline_bodies, rng))
    part["finished_utc"] = datetime.datetime.now(datetime.timezone.utc).strftime(
        "%Y-%m-%dT%H:%M:%SZ")
    out = write_to or args.out
    os.makedirs(os.path.dirname(os.path.abspath(out)), exist_ok=True)
    with open(out, "w", encoding="utf-8") as f:
        json.dump(part, f, indent=1)
    log("wrote %s" % out)
    return out


# ── the report ───────────────────────────────────────────────────

def stats(samples, key):
    xs = [s[key] for s in samples]
    if not xs:
        return None
    return {"n": len(xs), "median": median(xs), "min": min(xs), "max": max(xs)}


def cpu_stats(samples):
    xs = [s["user_ms"] + s["sys_ms"] for s in samples]
    return {"n": len(xs), "median": median(xs), "min": min(xs), "max": max(xs)} if xs else None


def fmt_ms(x):
    return "—" if x is None else "%.3f" % x


def fmt_ratio(x):
    return "—" if x is None else "%.4f" % x


CELL_ORDER = ["nurl.native", "nurl.native.dispatch-off", "nurl.native.march-native",
              "c.native", "c.native.march-native", "rust.native", "rust.native.march-native",
              "nurl.wasm.wasmtime", "nurl.wasm.nwasm", "c.wasm.wasmtime", "c.wasm.nwasm",
              "rust.wasm.wasmtime", "rust.wasm.nwasm"]

# The comparisons a winner is declared in: name, [cells]. The winner of a
# comparison in a row is its cell with the lowest median wall-clock time;
# cells that tie on it all win. A cell whose status is not ok takes no part.
COMPARISONS = [
    ("native, default flags: NURL / C / Rust", ["nurl.native", "c.native", "rust.native"]),
    ("native, -march=native: NURL / C / Rust",
     ["nurl.native.march-native", "c.native.march-native", "rust.native.march-native"]),
    ("native, NURL CPU dispatch off vs C / Rust default flags",
     ["nurl.native.dispatch-off", "c.native", "rust.native"]),
    ("wasm on wasmtime: NURL / C / Rust module",
     ["nurl.wasm.wasmtime", "c.wasm.wasmtime", "rust.wasm.wasmtime"]),
    ("wasm on nwasm: NURL / C / Rust module", ["nurl.wasm.nwasm", "c.wasm.nwasm", "rust.wasm.nwasm"]),
    ("NURL module: wasmtime / nwasm", ["nurl.wasm.wasmtime", "nurl.wasm.nwasm"]),
    ("C module: wasmtime / nwasm", ["c.wasm.wasmtime", "c.wasm.nwasm"]),
    ("Rust module: wasmtime / nwasm", ["rust.wasm.wasmtime", "rust.wasm.nwasm"]),
    ("all thirteen cells", CELL_ORDER),
]


def cell_median(row, cid):
    c = row["cells"].get(cid)
    if not c or c["status"] != "ok" or not c["samples"]:
        return None
    return median([s["wall_ms"] for s in c["samples"]])


def floor_median(row, cid):
    c = row["floor_cells"].get(cid)
    if not c or c["status"] != "ok" or not c["samples"]:
        return None
    return median([s["wall_ms"] for s in c["samples"]])


def winners(row, cells):
    meds = [(cid, cell_median(row, cid)) for cid in cells]
    meds = [(c, m) for c, m in meds if m is not None]
    if not meds:
        return [], None, None
    best = min(m for _, m in meds)
    win = [c for c, m in meds if m == best]
    rest = sorted(m for _, m in meds if m != best)
    return win, best, (rest[0] if rest else None)


def merge_parts(paths):
    parts = []
    for p in paths:
        with open(p, encoding="utf-8") as f:
            parts.append(json.load(f))
    if not parts:
        die("no part files")
    scales = {p["settings"]["scale"] for p in parts}
    if len(scales) != 1:
        die("part files disagree on the workload scale: %s" % sorted(scales))
    order = [m["name"] for m in read_manifest()]
    rows = []
    for pi, p in enumerate(parts):
        for r in p["rows"]:
            r = dict(r)
            r["part"] = pi
            rows.append(r)
    rows.sort(key=lambda r: order.index(r["name"]) if r["name"] in order else len(order))
    return parts, rows


def emit_json(parts, rows):
    out = {"schema": SCHEMA, "kind": "wasmraw",
           "generated_utc": datetime.datetime.now(datetime.timezone.utc).strftime(
               "%Y-%m-%dT%H:%M:%SZ"),
           "parts": [{k: v for k, v in p.items() if k != "rows"} for p in parts],
           "comparisons": [{"name": n, "cells": c} for n, c in COMPARISONS],
           "rows": []}
    for r in rows:
        rr = dict(r)
        rr["summary"] = {}
        for cid in CELL_ORDER:
            c = r["cells"].get(cid)
            if not c:
                continue
            rr["summary"][cid] = {"status": c["status"],
                                  "wall_ms": stats(c["samples"], "wall_ms"),
                                  "cpu_ms": cpu_stats(c["samples"]),
                                  "maxrss_kib": stats(c["samples"], "maxrss_kib"),
                                  "floor_status": r["floor_cells"].get(cid, {}).get("status"),
                                  "floor_wall_ms": (stats(r["floor_cells"][cid]["samples"], "wall_ms")
                                                    if r["floor_cells"].get(cid, {}).get("status")
                                                    == "ok" else None)}
        rr["winners"] = {}
        for name, cells in COMPARISONS:
            w, best, second = winners(r, cells)
            rr["winners"][name] = {"winners": w, "median_ms": best, "next_median_ms": second}
        out["rows"].append(rr)
    return out


def emit_md(parts, rows, json_rel):
    L = []
    w = L.append
    p0 = parts[0]
    s = p0["settings"]
    w("# WebAssembly and native benchmark — raw measurements")
    w("")
    w("Generated `%s` by `bench/wasmraw.py report`. Generated file; the next run"
      % datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"))
    w("overwrites it. Every number below is in [`%s`](%s), with every individual"
      % (json_rel, json_rel))
    w("sample.")
    w("")
    w("| Item | Value |")
    w("|---|---|")
    commits = sorted({p["commit"] for p in parts})
    w("| Commit | %s |" % ", ".join("`%s`" % c for c in commits))
    urls = sorted({p["run_url"] for p in parts if p["run_url"]})
    if urls:
        w("| CI run | %s |" % ", ".join(urls))
    def per_part(key, fmt):
        vals = [p["settings"][key] for p in parts]
        if len(set(vals)) == 1:
            return fmt % vals[0]
        return "; ".join(("part %d: " + fmt) % (i, v) for i, v in enumerate(vals))

    w("| Workload scale | ×%d (`BENCH_SCALE` in every source) |" % s["scale"])
    w("| Timed runs per cell | %s |" % per_part("reps", "%d"))
    w("| Timed compiles per artefact | %s |" % per_part("compile_reps", "%d"))
    w("| Per-run timeout | %s |" % per_part("timeout_s", "%d s"))
    w("| Run-order seed | %s |" % per_part("seed", "%d"))
    w("| Jobs (one per part file) | %d |" % len(parts))
    present = {r["name"] for r in rows}
    absent = [m["name"] for m in read_manifest() if m["name"] not in present]
    w("| Rows in this report | %d of %d in `bench/manifest.tsv` |" % (len(present),
                                                                      len(present) + len(absent)))
    if absent:
        w("| Manifest rows not in this report | %s |" % ", ".join("`%s`" % a for a in absent))
    w("")

    # ── method ──
    w("## Method")
    w("")
    w("* Corpus: `bench/manifest.tsv`. Sources: `bench/<name>.{nu,c,rs}`, unchanged except")
    w("  the one `BENCH_SCALE` line, rewritten to the workload scale before compiling.")
    w("* Each row is measured in one job on one host (section Hosts). A row's cells and")
    w("  the empty-program (floor) cells are measured in the same job.")
    w("* Gate: every cell runs once, untimed, its stdout captured. The output printed by")
    w("  more than half of the row's cells is the row's output. A cell that printed")
    w("  anything else, exited non-zero or timed out is not timed and takes no part in")
    w("  any comparison. Floor cells must exit 0 and print nothing.")
    w("* Timed rounds: %s. In every round every remaining cell, row and floor alike,"
      % per_part("reps", "%d"))
    w("  runs once, in an order shuffled with Python's `random.Random(seed)`; the seed and")
    w("  every round's order are in the JSON.")
    w("* One sample: `bench/wasmraw_spawn.c` reads `CLOCK_MONOTONIC` immediately before")
    w("  `fork(2)` and immediately after `wait4(2)` returns for the child (wall). User CPU,")
    w("  system CPU and peak RSS are the child's `rusage` from that `wait4(2)`. CPU time is")
    w("  user + system, summed over all threads of the process. stdin and stderr are")
    w("  `/dev/null`; stdout is `/dev/null` in timed runs and a file in the gate run.")
    w("  Working directory: the repository root. No CPU pinning.")
    w("* Environment: identical in every cell except the eight `NURL_CPU_*` variables")
    w("  (%s): `1` in every cell, `0` in" % ", ".join("`%s`" % g for g in NURL_CPU_GATES))
    w("  `nurl.native.dispatch-off`. `stdlib/runtime_core.c` masks a CPU feature from the")
    w("  NURL standard library's run-time dispatch when its variable is `0`; any other")
    w("  value leaves detection as it is.")
    w("* Statistics per cell: median, minimum and maximum over the timed runs. No sample is")
    w("  discarded.")
    w("* Winner: in each comparison (section Wins) the cell with the lowest median wall")
    w("  time wins the row. Equal medians all win. Every difference counts.")
    w("")
    w("### Cells")
    w("")
    w("| Cell | Artefact built with | Run as |")
    w("|---|---|---|")
    build_lines = {
        "nurl.native": nurl_native_build_line(parts),
        "nurl.native.march-native": "as `nurl.native`, with `-march=native` added to the clang step",
        "c.native": "`clang %s <src.c> -lm`" % OPT,
        "c.native.march-native": "`clang %s -march=native -ffp-contract=off <src.c> -lm` (clang's default `-ffp-contract=on` fuses `a*b+c` into FMA when the target has it)" % OPT,
        "rust.native": "`rustc -C %s <src.rs>`" % RUST_OPT,
        "rust.native.march-native": "`rustc -C %s -C target-cpu=native <src.rs>`" % RUST_OPT,
        "nurl.wasm": "`wasmbuilder -q <src.nu>` (packages/wasmbuilder, built from this checkout)",
        "c.wasm": "`zig cc --target=%s %s <src.c> -lm`" % (WASM_TARGET_C, OPT),
        "rust.wasm": "`rustc --target %s -C %s <src.rs>`" % (WASM_TARGET_RS, RUST_OPT),
    }
    for cid in CELL_ORDER:
        parts_ = cid.split(".")
        if parts_[1] == "wasm":
            build = build_lines["%s.wasm" % parts_[0]]
        elif cid == "nurl.native.dispatch-off":
            build = "the `nurl.native` binary"
        else:
            build = build_lines[cid]
        env, run = describe_cell(cid)
        gate_note = " with `NURL_CPU_*=0`" if cid == "nurl.native.dispatch-off" else ""
        w("| `%s` | %s | `%s`%s |" % (cid, build, run, gate_note))
    w("")
    w("`wasmbuilder` and `nwasm` are built from `packages/` with `NURL_SPLIT=0 ./nurl.sh`.")
    w("`-C cache=n` turns off wasmtime's on-disk compiled-module cache. The floor programs:")
    w("`@ main → i { ^ 0 }`, `int main(void) { return 0; }`, `fn main() {}`, built and run")
    w("exactly as the row cells.")
    w("")

    # ── hosts ──
    w("## Hosts")
    w("")
    w("| Part | Rows | CPU | Family | Logical CPUs | Memory KiB | Kernel | Governor |")
    w("|---|---|---|---|---:|---:|---|---|")
    for i, p in enumerate(parts):
        h = p["host"]
        w("| %d | %s | %s | `%s` | %s | %s | `%s` | %s |" % (
            i, ", ".join("`%s`" % r["name"] for r in p["rows"]), h["cpu_model"], h["cpu_family"],
            h["logical_cpus"], h["mem_kib"], h["kernel"], h["scaling_governor"] or "—"))
    w("")
    w("CPU flags per part (the dispatch-relevant set `bench/cpu_env.py` reads):")
    w("")
    for i, p in enumerate(parts):
        w("* part %d: `%s`" % (i, " ".join(p["host"]["cpu_flags"]) or "—"))
    w("")

    # ── toolchains ──
    w("## Toolchains")
    w("")
    keys = ["nurl", "clang", "rustc", "zig", "wasmtime", "wasmbuilder", "nwasm", "python"]
    w("| Tool | Version |")
    w("|---|---|")
    for k in keys:
        vals = sorted({p["toolchains"].get(k, "") for p in parts})
        w("| %s | %s |" % (k, "; ".join("`%s`" % v for v in vals)))
    w("")

    # ── tiers ──
    w("## NURL standard library CPU dispatch")
    w("")
    w("Output of this program, built as `nurl.native` and as `nurl.wasm` are, on each host:")
    w("")
    w("```")
    w(p0["tiers"].get("source", "").rstrip())
    w("```")
    w("")
    w("| Part | Native | Native, `NURL_CPU_*=0` | wasm on wasmtime | wasm on nwasm |")
    w("|---|---|---|---|---|")
    for i, p in enumerate(parts):
        t = p["tiers"]
        if "error" in t:
            w("| %d | build failed | | | |" % i)
            continue
        w("| %d | `%s` | `%s` | `%s` | `%s` |" % (i, " ".join(t.get("native", [])),
                                               " ".join(t.get("native.dispatch-off", [])),
                                               " ".join(t.get("wasm.wasmtime", [])),
                                               " ".join(t.get("wasm.nwasm", []))))
    w("")
    w("The two words are `chacha20poly1305_cpu_tier` and `x25519_cpu_tier`")
    w("(`stdlib/std/chacha20poly1305.nu`, `stdlib/std/x25519.nu`).")
    w("")

    # ── summary tables ──
    def summary_table(title, cids, short):
        w("## %s" % title)
        w("")
        w("Median wall-clock ms. Bold: lowest in the table's row.")
        w("")
        w("| Benchmark | " + " | ".join(short) + " |")
        w("|---|" + "---:|" * len(cids))
        floor_row = []
        r0 = rows[0] if rows else None
        if r0:
            for cid in cids:
                fm = floor_median(r0, cid)
                floor_row.append("_%s_" % fmt_ms(fm))
            w("| _(floor, measured in the `%s` job)_ | %s |" % (r0["name"], " | ".join(floor_row)))
        for r in rows:
            meds = [cell_median(r, cid) for cid in cids]
            nums = [m for m in meds if m is not None]
            best = min(nums) if nums else None
            cells = []
            for cid, m in zip(cids, meds):
                if m is None:
                    cells.append(r["cells"].get(cid, {}).get("status", "—"))
                elif m == best:
                    cells.append("**%s**" % fmt_ms(m))
                else:
                    cells.append(fmt_ms(m))
            w("| `%s` | %s |" % (r["name"], " | ".join(cells)))
        w("")

    native_cells = CELL_ORDER[:7]
    wasm_cells = CELL_ORDER[7:]
    summary_table("Native cells", native_cells,
                  ["NURL", "NURL dispatch-off", "NURL -march", "C", "C -march", "Rust",
                   "Rust -march"])
    summary_table("wasm cells", wasm_cells,
                  ["NURL wasmtime", "NURL nwasm", "C wasmtime", "C nwasm", "Rust wasmtime",
                   "Rust nwasm"])

    # ── wins ──
    w("## Wins")
    w("")
    w("Per comparison: how many rows each cell won (lowest median wall time). A tie counts")
    w("for every tied cell. Rows where a cell of the comparison is not ok are counted only")
    w("among the cells that are.")
    w("")
    for name, cells in COMPARISONS:
        tally = {c: 0 for c in cells}
        counted = 0
        for r in rows:
            win, _, _ = winners(r, cells)
            if win:
                counted += 1
            for c in win:
                tally[c] += 1
        w("**%s** (%d rows)" % (name, counted))
        w("")
        w("| Cell | Rows won |")
        w("|---|---:|")
        for c in sorted(cells, key=lambda c: (-tally[c], CELL_ORDER.index(c))):
            w("| `%s` | %d |" % (c, tally[c]))
        w("")
    w("### Winner per row")
    w("")
    w("`next / winner` is the next-lowest median in the comparison divided by the winner's.")
    w("")
    short_names = [n for n, _ in COMPARISONS]
    w("| Benchmark | Comparison | Winner | Median ms | next / winner |")
    w("|---|---|---|---:|---:|")
    for r in rows:
        for name in short_names:
            cells = dict(COMPARISONS)[name]
            win, best, second = winners(r, cells)
            if not win:
                w("| `%s` | %s | — | — | — |" % (r["name"], name))
                continue
            w("| `%s` | %s | %s | %s | %s |" % (
                r["name"], name, ", ".join("`%s`" % c for c in win), fmt_ms(best),
                fmt_ratio(second / best if second and best else None)))
    w("")

    # ── per-row detail ──
    w("## Per benchmark")
    w("")
    w("Wall and CPU in ms; `× fastest`: median wall ÷ the row's lowest median wall; peak")
    w("RSS: median over the timed runs; floor: median wall of the same cell built from the")
    w("empty program, measured in the same rounds.")
    w("")
    for r in rows:
        p = parts[r["part"]]
        w("### `%s`" % r["name"])
        w("")
        w("%s. Part %d (`%s`). Output: `%s`." % (
            r["blurb"], r["part"], p["host"]["cpu_family"],
            (r["majority_output"] or "").strip() or "—"))
        w("")
        w("| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |")
        w("|---|---|---:|---:|---:|---:|---:|---:|---:|---:|")
        meds = [cell_median(r, c) for c in CELL_ORDER]
        nums = [m for m in meds if m is not None]
        best = min(nums) if nums else None
        for cid in CELL_ORDER:
            c = r["cells"].get(cid)
            if not c:
                continue
            ws = stats(c["samples"], "wall_ms")
            cs = cpu_stats(c["samples"])
            rs = stats(c["samples"], "maxrss_kib")
            fm = floor_median(r, cid)
            if c["status"] != "ok" or not ws:
                detail = c["status"]
                if c["status"] == "mismatch" and c.get("gate"):
                    detail += " (printed `%s`)" % (c["gate"]["stdout"].strip() or "<nothing>")
                w("| `%s` | %s | %d | — | — | — | — | — | — | %s |" % (
                    cid, detail, len(c["samples"]), fmt_ms(fm)))
                continue
            w("| `%s` | ok | %d | %s | %s | %s | %s | %s | %.0f | %s |" % (
                cid, ws["n"], fmt_ms(ws["median"]), fmt_ms(ws["min"]), fmt_ms(ws["max"]),
                fmt_ratio(ws["median"] / best if best else None), fmt_ms(cs["median"]),
                rs["median"], fmt_ms(fm)))
        w("")

    # ── compile time ──
    w("## Compile time")
    w("")
    w("Median wall ms of the whole build of each artefact (NURL native: `nurlc` + clang).")
    w("")
    arts = ["nurl.native", "nurl.native.march-native", "nurl.wasm", "c.native",
            "c.native.march-native", "c.wasm", "rust.native", "rust.native.march-native",
            "rust.wasm"]
    w("| Benchmark | " + " | ".join("`%s`" % a for a in arts) + " |")
    w("|---|" + "---:|" * len(arts))

    def total_compile(cm):
        if not cm or any(not v for v in cm.values()):
            return None
        reps = min(len(v) for v in cm.values())
        return median([sum(v[i] for v in cm.values()) for i in range(reps)])

    if rows:
        r0 = rows[0]
        w("| _(floor)_ | " + " | ".join(
            "_%s_" % fmt_ms(total_compile(r0["artefacts"].get(a, {}).get("floor_compile_ms")))
            for a in arts) + " |")
    for r in rows:
        w("| `%s` | " % r["name"] + " | ".join(
            fmt_ms(total_compile(r["artefacts"].get(a, {}).get("compile_ms"))) for a in arts) + " |")
    w("")

    # ── size ──
    w("## Artefact size")
    w("")
    w("Bytes as built, and after removing debug information: native with `strip`, wasm with")
    w("every custom section removed. The `.debug_*` sections and custom sections present are")
    w("in the JSON (`facts`).")
    w("")
    w("| Benchmark | " + " | ".join("`%s`" % a for a in arts) + " |")
    w("|---|" + "---:|" * len(arts))
    for r in rows:
        cells = []
        for a in arts:
            f = r["artefacts"].get(a, {}).get("facts")
            if not f:
                cells.append("—")
                continue
            st = f.get("bytes_stripped", f.get("bytes_without_custom_sections"))
            cells.append("%d / %s" % (f["bytes"], st if st is not None else "—"))
        w("| `%s` | %s |" % (r["name"], " | ".join(cells)))
    w("")

    # ── module facts ──
    w("## wasm module facts")
    w("")
    w("`target_features`: the module's `target_features` custom section as written by the")
    w("linker (`+` used). `nwasm inline`: defined functions whose body is byte-identical to")
    w("one that `packages/nwasm` replaces with inline instructions at every direct call")
    w("(the `__m3_*` bodies in `packages/nwasm/src/interp.nu`: a 64×64→128-bit multiply).")
    w("")
    w("| Benchmark | Module | Defined functions | target_features | nwasm inline |")
    w("|---|---|---:|---|---|")
    for r in rows:
        for lang in ("nurl", "c", "rust"):
            f = r["artefacts"].get("%s.wasm" % lang, {}).get("facts")
            if not f:
                continue
            tf = f["target_features"]
            inl = f["nwasm_inlined_functions"]
            w("| `%s` | %s | %d | %s | %s |" % (
                r["name"], lang, f["defined_functions"],
                "`%s`" % " ".join(tf) if tf else "—",
                ", ".join("%s ×%d" % (k, v) for k, v in sorted(inl.items())) or "—"))
    w("")

    # ── outputs ──
    w("## Outputs")
    w("")
    w("| Benchmark | Row output | Cells printing it | Other cells |")
    w("|---|---|---:|---|")
    for r in rows:
        mo = r["majority_output"]
        same = [c for c, v in r["cells"].items() if v.get("gate") and mo is not None
                and v["gate"]["stdout"] == mo]
        other = ["`%s`: %s" % (c, ("`%s`" % v["gate"]["stdout"].strip()) if v.get("gate")
                               and v["gate"]["status"] == "ok" else v["status"])
                 for c, v in r["cells"].items() if c not in same]
        w("| `%s` | `%s` | %d / %d | %s |" % (r["name"], (mo or "").strip() or "—", len(same),
                                           len(r["cells"]), "; ".join(other) or "—"))
    w("")
    return "\n".join(L)


def default_paths(scale):
    if scale == 1:
        return (os.path.join(BENCH, "WASMRAW.md"), os.path.join(BENCH, "results", "wasmraw.json"))
    return (os.path.join(BENCH, "WASMRAW-x%d.md" % scale),
            os.path.join(BENCH, "results", "wasmraw-x%d.json" % scale))


def cmd_report(args):
    paths = []
    for p in args.parts:
        paths.extend(sorted(glob.glob(p)) or [p])
    parts, rows = merge_parts(paths)
    scale = parts[0]["settings"]["scale"]
    md_path, json_path = default_paths(scale)
    md_path = args.md or md_path
    json_path = args.json or json_path
    os.makedirs(os.path.dirname(os.path.abspath(json_path)), exist_ok=True)
    os.makedirs(os.path.dirname(os.path.abspath(md_path)), exist_ok=True)
    data = emit_json(parts, rows)
    with open(json_path, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=1)
    json_rel = os.path.relpath(os.path.abspath(json_path), os.path.dirname(os.path.abspath(md_path)))
    with open(md_path, "w", encoding="utf-8") as f:
        f.write(emit_md(parts, rows, json_rel) + "\n")
    log("wrote %s" % json_path)
    log("wrote %s" % md_path)
    bad = [r["name"] for r in rows
           if any(c["status"] != "ok" for c in list(r["cells"].values())
                  + list(r["floor_cells"].values()))]
    if bad:
        log("cells not ok in: %s" % ", ".join(bad))
        return 1
    return 0


def main(argv):
    ap = argparse.ArgumentParser(prog="wasmraw.py", description=__doc__.split("\n")[0])
    sub = ap.add_subparsers(dest="cmd", required=True)
    sub.add_parser("list")

    def run_opts(p):
        p.add_argument("--bench", action="append", default=[])
        p.add_argument("--scale", type=int, default=int(os.environ.get("BENCH_SCALE", "1")))
        p.add_argument("--reps", type=int, default=5)
        p.add_argument("--compile-reps", type=int, default=3)
        p.add_argument("--timeout", type=int, default=1800)
        p.add_argument("--seed", type=int, default=None)

    pr = sub.add_parser("run")
    run_opts(pr)
    pr.add_argument("--out", required=True)
    prep = sub.add_parser("report")
    prep.add_argument("parts", nargs="+")
    prep.add_argument("--md")
    prep.add_argument("--json")
    pa = sub.add_parser("all")
    run_opts(pa)
    pa.add_argument("--md")
    pa.add_argument("--json")
    args = ap.parse_args(argv[1:])

    if args.cmd == "list":
        print(json.dumps([m["name"] for m in read_manifest()]))
        return 0
    if args.cmd in ("run", "all"):
        if not 1 <= args.scale < 10 ** 9:
            die("--scale wants a positive integer below 10^9")
        if args.reps < 1 or args.compile_reps < 1:
            die("--reps and --compile-reps want at least 1")
        if not 1 <= args.timeout < 10 ** 9:
            die("--timeout wants a positive number of seconds below 10^9")
    if args.cmd == "run":
        cmd_run(args)
        return 0
    if args.cmd == "report":
        return cmd_report(args)
    part = os.path.join(BENCH, "_wasmraw", "part-x%d-%s-%d.json" % (
        args.scale, time.strftime("%Y%m%dT%H%M%S"), os.getpid()))
    cmd_run(args, write_to=part)
    args.parts = [part]
    return cmd_report(args)


if __name__ == "__main__":
    sys.exit(main(sys.argv))
