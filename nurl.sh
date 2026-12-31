#!/bin/sh
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# Dual-licensed under MIT (LICENSE-MIT) or Apache-2.0 (LICENSE-APACHE) at your option.
# ============================================================
#  nurl.sh — compile a .nu file to a native executable
#
#  Usage:  ./nurl.sh [flags] <file.nu> [output_name]
#          ./nurl.sh --version | -v          print the toolchain version
#          ./nurl.sh upgrade [--check]       upgrade the toolchain in place
#                                            (--version vX.Y.Z, --force;
#                                             runs `nurlpkg self-update`)
#
#  Flags (all must come before the source file):
#    --emit-ir | --emit=ir     Stop after stage 1, leave only the .ll
#    --emit-asm | --emit=asm   Emit .s (native assembly), skip link
#    -O0 | -O1 | -O2 | -O3     Clang optimisation level (default -O2)
#    --strict-borrowck         Forwarded to nurlc: the three opt-in
#                              checks (aliased mutation through fields,
#                              raw-pointer escape, consuming a
#                              maybe-moved binding)
#    --no-dce                  Forwarded to nurlc: emit unreachable
#                              functions too. Pair it with --coverage:
#                              otherwise a function nothing calls is
#                              removed before it can be counted, and the
#                              report silently omits it instead of
#                              reporting it as never executed.
#    --keep=a,b                Forwarded to nurlc: keep these functions
#                              even when nothing in the module calls them.
#    --stdin NAME              Read the source from stdin; diagnostics and
#                              the default output name use NAME (a file
#                              need not exist). For tools that hold the
#                              program in memory.
#    -g | --debug              Pass -g to clang (DWARF line tables)
#    --coverage                Line-coverage instrumentation (implies -g):
#                              gcov-style -fprofile-arcs -ftest-coverage over
#                              nurlc's DWARF line info. Run the binary (drops
#                              <unit>.gcda next to the <unit>.gcno), then
#                              `llvm-cov gcov <unit>.gcda` renders per-line
#                              hit counts for the original .nu source.
#                              (clang's source-based -fcoverage-mapping is a
#                              C/C++ frontend feature and can't apply to IR
#                              input — the gcov pipeline is the one that maps
#                              back through !dbg line metadata.)
#    --certify                 After the build, write a memory-safety
#                              certificate beside the binary (<output>.cert/,
#                              docs/dev/CERTIFICATE.md) with nurl-cert. The
#                              build is unchanged; the exit code is the
#                              certificate's. `nurl verify <output>.cert
#                              --binary <output>` checks it again.
#
#  Environment:
#    NURL_OPT=-O0..-O3   Override default -O2 when no CLI flag given
#    NURL_SPLIT=N        Lower a large program as up to N independent modules
#                        at once instead of one (default: one per core,
#                        capped at 16). NURL_SPLIT=0 turns it off, for a file
#                        up to a tenth smaller.
#                        Details: docs/BUILDING.md → Parallel lowering.
#    NURL_SPLIT_MIN=N    Smallest a part may be, in bytes of IR (default:
#                        163840, in a program of 409600 and more). A program
#                        too small for two of them is never split.
#    NURL_LTO=thin|full  Optimise at the link (Linux native). By default
#                        a program that is not split is compiled once, to
#                        machine code, and linked with the runtime's
#                        ("One pass" below), and one that is, each part so.
#                        `thin` links bitcode, the runtime's too, and
#                        optimises there once more; `full` is ONE full-LTO module, of which
#                        nothing is cached.
#    NURL_CACHE=0        Disable the build caches (default on): the
#                        ThinLTO codegen cache (Linux native builds —
#                        an unchanged module's backend codegen becomes
#                        a file-copy on the next build of ANY program)
#                        and the toolchain probe cache (the trial
#                        compiles the driver otherwise reruns before
#                        every build). Details: docs/BUILDING.md →
#                        The caches.
#    NURL_CACHE_DIR=DIR  Move the cache (default $XDG_CACHE_HOME/nurl,
#                        i.e. usually ~/.cache/nurl; the ThinLTO part
#                        and the object part are each auto-pruned to
#                        2 GB — NURL_OBJ_CACHE_MB sets the latter).
#    NURL_SAN=1          Instrument generated memory accesses with ASan;
#                        instrument the C runtime with ASan + UBSan.
#                        Auto-builds a side-by-side stdlib/runtime_san.o (non-LTO,
#                        same -fsanitize flags). LTO is dropped because clang's
#                        LTO + sanitizers combination produces opaque link-time
#                        diagnostics on NURL's cross-module function-pointer
#                        patterns. Set automatically by `./build.sh --san`.
#                        Combine with ASAN_OPTIONS / UBSAN_OPTIONS at runtime.
#    NURL_SAN=thread     Instrument generated code and the C runtime with
#                        ThreadSanitizer instead: a data race between threads
#                        or fibers is reported at run time
#                        (stdlib/runtime_tsan.o; TSAN_OPTIONS).
#
#  Examples:
#    ./nurl.sh hello.nu             → ./hello
#    ./nurl.sh src/myprog.nu prog   → ./prog
#    ./nurl.sh --emit-ir hello.nu   → ./hello.ll  (skip link)
#    ./nurl.sh --emit-asm hello.nu  → ./hello.s   (skip link)
#    ./nurl.sh -O0 -g hello.nu      → ./hello with debug info, no opt
#    NURL_SAN=1 ./nurl.sh hello.nu  → ./hello linked with ASan + UBSan
#
#  Requires nurlc and stdlib/runtime.o in the same directory
#  as this script (or nurlc in PATH).
#
#  POSIX sh — no bashisms. The installed toolchain must run on a stock
#  FreeBSD / Alpine / busybox box where /bin/sh is not bash (the shipped
#  binaries depend on libc only; the wrapper must not reintroduce a bash
#  dependency). Compiler/flag "arrays" are modelled as a cc_run() function
#  plus space-separated flag strings expanded UNQUOTED at the link line —
#  safe here because every flag token is whitespace-free.
# ============================================================
set -eu

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

# Which sanitizer build this is: 0 none, 1 ASan + UBSan, thread TSan.
SAN="${NURL_SAN:-0}"
case "$SAN" in
    0 | 1 | thread) ;;
    *) echo "ERROR: NURL_SAN is 1 (AddressSanitizer + UBSan) or thread (ThreadSanitizer), not '$SAN'" >&2; exit 1 ;;
esac

# The library is this driver's own toolchain's: the stdlib/runtime.o it
# links lies beside it, so the stdlib/ it compiles against must too.
# $NURL_STDLIB names the one tree nurlc resolves every `stdlib/…` import in
# and trusts as the library; a package's own stdlib/ directory is neither
# reached nor trusted (AGORA-1050). Set here, not defaulted, so a
# user-wide NURL_STDLIB naming another toolchain cannot pair that
# toolchain's library with this one's runtime.
export NURL_STDLIB="$SCRIPT_DIR"

# nurl_cert_bin: the certificate tool (packages/nurl-cert): $NURL_CERT,
# else next to this script, else on PATH.
nurl_cert_bin() {
    if [ -n "${NURL_CERT:-}" ]; then echo "$NURL_CERT"; return 0; fi
    for __c in "$SCRIPT_DIR/bin/nurl-cert" "$SCRIPT_DIR/build/nurl-cert"; do
        [ -x "$__c" ] && { echo "$__c"; return 0; }
    done
    command -v nurl-cert 2>/dev/null && return 0
    echo "ERROR: nurl-cert not found (\$NURL_CERT, next to nurl.sh, or on PATH)." >&2
    echo "       In a source checkout, build it: ./tools/nurl-cert/build.sh" >&2
    return 1
}

# `nurl verify` needs no compiler: it is dispatched before nurlc is looked
# for.
case "${1:-}" in
    # `nurl verify prog.cert [--binary prog]`: check a certificate bundle
    # again (docs/dev/CERTIFICATE.md). No compiler is involved.
    verify)
        shift
        __cert="$(nurl_cert_bin)" || exit 1
        if [ -z "${NURL_FORMAL:-}" ] && [ -d "$SCRIPT_DIR/formal" ]; then export NURL_FORMAL="$SCRIPT_DIR/formal"; fi
        exec "$__cert" verify "$@"
        ;;
esac

# ── Locate nurlc ─────────────────────────────────────────────
NURLC="$SCRIPT_DIR/build/nurlc"
if [ ! -x "$NURLC" ]; then
    # Fallback to old location for backwards compatibility
    NURLC="$SCRIPT_DIR/nurlc"
    if [ ! -x "$NURLC" ]; then
        if command -v nurlc >/dev/null 2>&1; then
            NURLC="nurlc"
        else
            echo "ERROR: nurlc not found in build/, next to this script, or in PATH" >&2
            echo "       Run: ./build.sh to build the compiler" >&2
            exit 1
        fi
    fi
fi

# ── --version ────────────────────────────────────────────────
# The version is baked into nurlc (runtime.o), so this needs no stdlib/env.
if [ "${1:-}" = "--version" ] || [ "${1:-}" = "-v" ] || [ "${1:-}" = "version" ]; then
    exec "$NURLC" --version
fi

# ── upgrade ──────────────────────────────────────────────────
# `nurl upgrade` is the canonical name for a toolchain upgrade — it is what
# the "a newer NURL toolchain is available" notice tells you to run. The
# implementation lives in nurlpkg (stdlib/ext/toolchain.nu); this is one
# dispatch so that all the spellings a user might guess land in one place:
#   nurl upgrade  ·  nurl update  ·  nurlpkg self-update
# (`nurlpkg update` is NOT one of them — that moves a project's dependency
# requirements, and has since 0.4.)
case "${1:-}" in
    upgrade|update|self-update|self-upgrade)
        shift
        for __pkg in "$SCRIPT_DIR/bin/nurlpkg" "$SCRIPT_DIR/build/nurlpkg"; do
            [ -x "$__pkg" ] && exec "$__pkg" self-update "$@"
        done
        if command -v nurlpkg >/dev/null 2>&1; then
            exec nurlpkg self-update "$@"
        fi
        echo "ERROR: nurlpkg not found next to this script or on PATH — cannot upgrade." >&2
        echo "       Reinstall the toolchain: curl -fsSL https://nurl-lang.org/install.sh | sh" >&2
        exit 1
        ;;
esac

# ── Locate runtime.o ─────────────────────────────────────────
RUNTIME="$SCRIPT_DIR/stdlib/runtime.o"
if [ ! -f "$RUNTIME" ]; then
    echo "ERROR: stdlib/runtime.o not found at $RUNTIME" >&2
    echo "       Run: clang -c stdlib/runtime.c -o stdlib/runtime.o" >&2
    exit 1
fi

# ── Parse arguments ───────────────────────────────────────────
EMIT_IR=0
EMIT_ASM=0
DEBUG_INFO=0
COVERAGE=0
CLI_OPT=""
# Flags this driver forwards verbatim to nurlc. Without the pass-through,
# `--strict-borrowck` was read as the source file's name.
#
# `--no-dce` and `--keep=` are here for the same reason, and coverage is
# why they matter: dead-code elimination drops functions nothing calls,
# which is exactly the code a coverage report exists to find. Measured
# through the driver, the omission did not look like a missing flag — it
# looked like a suspiciously good score.
NURLC_DIAG=""
STDIN_NAME=""
SIM=0
CERTIFY=0

while [ $# -gt 0 ]; do
    case "${1:-}" in
        --emit-ir|--emit=ir)   EMIT_IR=1;    shift ;;
        --emit-asm|--emit=asm) EMIT_ASM=1;   shift ;;
        -g|--debug)            DEBUG_INFO=1; shift ;;
        # Coverage needs the DWARF line metadata (nurlc --g) to map arc
        # counters back to .nu lines, and the non-LTO debug link so the
        # GCOV notes survive — so it implies --debug.
        --coverage)            COVERAGE=1; DEBUG_INFO=1; shift ;;
        -O0|-O1|-O2|-O3)       CLI_OPT="$1"; shift ;;
        --strict-borrowck|--no-dce)
                               NURLC_DIAG="$NURLC_DIAG $1"; shift ;;
        --keep=*)              NURLC_DIAG="$NURLC_DIAG $1"; shift ;;
        # The program on stdin, known as NAME (forwarded as nurlc's
        # --stdin NAME): its diagnostics read NAME:6:12, not the path of a
        # temp file a tool had to write first. Imports resolve as for a
        # file named NAME in the working directory.
        --stdin)               STDIN_NAME="${2:-}"; shift 2 ;;
        # A deterministic simulation of the program (agora #260/#261):
        # the cooperative no-libc runtime with a virtual clock, seeded
        # entropy and a seeded schedule. Run it with NURL_SIM=<seed>.
        --sim)                 SIM=1; shift ;;
        # A memory-safety certificate beside the binary: <prog>.cert/,
        # written by nurl-cert after the build (docs/dev/CERTIFICATE.md).
        # The build itself is unchanged; the exit code is the
        # certificate's (0 accepted: its claims say what is proved and
        # what assumed; 2 unsupported, 3 refused).
        --certify|--certify=m) CERTIFY=1; shift ;;
        --*)                   echo "ERROR: unknown flag: $1 ($0 without arguments lists them)" >&2; exit 1 ;;
        *) break ;;
    esac
done

if [ "$CERTIFY" -eq 1 ] && [ -n "$STDIN_NAME" ]; then
    echo "ERROR: --certify needs the source as a file (a certificate hashes the files it rests on)." >&2
    exit 1
fi

if [ -n "$STDIN_NAME" ]; then
    # No positional source: the name stands in for it, and an optional
    # positional argument is the output.
    set -- "$STDIN_NAME" "$@"
fi

if [ $# -eq 0 ]; then
    echo "Usage: $0 [flags] <file.nu> [output_name]" >&2
    echo "" >&2
    echo "  Flags: --emit-ir | --emit-asm | -O0..-O3 | -g | --debug | --coverage" >&2
    echo "         --strict-borrowck" >&2
    echo "         --no-dce | --keep=a,b | --stdin NAME (source on stdin, known as NAME)" >&2
    echo "         --sim (a deterministic simulation: run it with NURL_SIM=<seed>)" >&2
    echo "         --certify (a memory-safety certificate, <output>.cert/, beside the binary)" >&2
    echo "" >&2
    echo "  Compiles a NURL source file to a native binary." >&2
    echo "  The intermediate .ll file is kept alongside the output." >&2
    echo "" >&2
    echo "  nurl --version | -v          Print the toolchain version." >&2
    echo "  nurl verify <prog.cert> [--binary prog]  Check a certificate again." >&2
    echo "  nurl upgrade [--check]       Upgrade the toolchain in place" >&2
    echo "                               (--version vX.Y.Z pins a release, --force reinstalls)." >&2
    exit 1
fi

SRCFILE="$1"
if [ -z "$STDIN_NAME" ] && [ ! -f "$SRCFILE" ]; then
    echo "ERROR: Source file not found: $SRCFILE" >&2
    exit 1
fi

if [ $# -ge 2 ]; then
    OUTBASE="$2"
else
    OUTBASE="${SRCFILE%.nu}"
fi

if [ "$SIM" = 1 ]; then
    # The simulation runs on the no-libc runtime, whose bottom edge is
    # Linux x86_64 system calls (unikernel/nolibc/syscall_linux.c), and is
    # built by a toolchain checkout's unikernel/build_nolibc.sh.
    if [ "$(uname -s)" != Linux ] || [ "$(uname -m)" != x86_64 ]; then
        echo "nurl: --sim builds for Linux x86_64 (the simulation runs on the no-libc runtime's Linux system-call edge); this is $(uname -s) $(uname -m)" >&2
        exit 2
    fi
    if [ ! -x "$SCRIPT_DIR/unikernel/build_nolibc.sh" ]; then
        echo "nurl: --sim needs a toolchain checkout: $SCRIPT_DIR/unikernel/build_nolibc.sh is not there" >&2
        exit 2
    fi
    if [ -n "$STDIN_NAME" ]; then
        echo "nurl: --sim builds a source file, not --stdin" >&2
        exit 2
    fi
    exec "$SCRIPT_DIR/unikernel/build_nolibc.sh" --sim "$SRCFILE" -o "$OUTBASE"
fi

LLFILE="${OUTBASE}.ll"
SFILE="${OUTBASE}.s"

# Stage a linked executable and its compiler-generated companion artifacts
# beside their destination. A failed compile/link leaves the last working
# executable, coverage notes, and macOS debug bundle together.
LINK_STAGE=""
LINK_PUBLISHED=0
link_cleanup() {
    if [ "$LINK_PUBLISHED" -eq 0 ]; then
        for _suffix in gcno dSYM; do
            if [ -e "$LINK_STAGE/previous.$_suffix" ] || [ -L "$LINK_STAGE/previous.$_suffix" ]; then
                rm -rf -- "$OUTBASE.$_suffix"
                mv -f -- "$LINK_STAGE/previous.$_suffix" "$OUTBASE.$_suffix"
            elif [ -f "$LINK_STAGE/created.$_suffix" ]; then
                rm -rf -- "$OUTBASE.$_suffix"
            fi
        done
    fi
    rm -rf -- "$LINK_STAGE"
}
if [ "$EMIT_IR" -eq 0 ] && [ "$EMIT_ASM" -eq 0 ]; then
    if [ -d "$OUTBASE" ]; then
        echo "ERROR: executable destination is a directory: $OUTBASE" >&2
        exit 1
    fi
    case "$OUTBASE" in
        */*) LINK_PARENT="${OUTBASE%/*}"; [ -n "$LINK_PARENT" ] || LINK_PARENT=/ ;;
        *) LINK_PARENT=. ;;
    esac
    LINK_PARENT="$(cd "$LINK_PARENT" && pwd)"
    LINK_STAGE="$(mktemp -d "$LINK_PARENT/.nurl-link.XXXXXX")"
    # dsymutil uses this basename inside its bundle, so keep the final name.
    LINK_OUTPUT="$LINK_STAGE/${OUTBASE##*/}"
    trap 'link_cleanup' 0
    trap 'exit 129' HUP
    trap 'exit 130' INT
    trap 'exit 143' TERM
fi

# ── Parallel lowering ────────────────────────────────────────
# The clang step is what a NURL build waits on, and it is ONE single-threaded
# LLVM pipeline over ONE module, so a twelve-core box finishes no sooner than a
# two-core one. `nurlc --split=N` additionally writes the module as N independent
# ones (stdout still carries the whole thing, so $LLFILE and the FFI-symbol greps
# further down are unchanged); this script then lowers those N at once and links
# them: to machine code each and plainly ("One pass", below), or where that is
# not to be had with ThinLTO, whose summaries carry inlining across the parts.
#
# A program in parts is nearly as fast as one compiled whole (bench/additional, 40
# rows: 1 % apart; one of many small calls a few per cent) and up to a tenth larger, so set
# NURL_SPLIT=0 for the smallest and fastest file.
#
# N is a CEILING: nurlc splits only as far as it can keep each part
# above --split-min, and a small program is not split at all — cutting
# one up costs runtime, not just build time (see __sp_parts in
# compiler/nurlc.nu). So this asks for one part per core and lets the
# compiler decide how many the module can carry.
#
# Off wherever it cannot apply or would not pay:
#   --emit-ir / --emit-asm   nothing is linked
#   --debug / --coverage     DWARF is a per-module metadata graph, so
#                            nurlc refuses --split with --g; these drop
#                            LTO anyway
#   NURL_SAN=1               sanitized builds drop LTO too
#   -O0                      there is no optimiser to parallelise
# NURL_SPLIT=0 disables it; NURL_SPLIT=N sets the ceiling;
# NURL_SPLIT_MIN=BYTES moves the per-part floor.
SPLIT_N=0
if [ $EMIT_IR -eq 0 ] && [ $EMIT_ASM -eq 0 ] && [ $DEBUG_INFO -eq 0 ] \
   && [ $COVERAGE -eq 0 ] && [ "$SAN" = 0 ] && [ $CERTIFY -eq 0 ]; then
    case "${CLI_OPT:-${NURL_OPT:--O2}}" in
        -O0) ;;
        *)
            if [ -n "${NURL_SPLIT:-}" ]; then
                SPLIT_N="$NURL_SPLIT"
            else
                SPLIT_N="$(nproc 2>/dev/null || getconf _NPROCESSORS_ONLN 2>/dev/null || echo 4)"
                # Past ~16 the parts stop being worth a process each, and
                # every one of them carries a full set of cross-part
                # declarations.
                if [ "$SPLIT_N" -gt 16 ]; then SPLIT_N=16; fi
            fi
            ;;
    esac
fi
case "$SPLIT_N" in ''|*[!0-9]*) SPLIT_N=0 ;; esac
if [ "$SPLIT_N" -lt 2 ]; then SPLIT_N=0; fi

# ── One pass ─────────────────────────────────────────────────
# A program is compiled by one clang to machine code and linked with the
# runtime's machine code: no LLVM in the linker, and nothing optimised twice.
# Small programs build in a third to a half of the time a thin link takes.
#
# What a link-time optimisation gave is there without it. The module is the
# whole program, so nurlc makes its functions `internal` (--whole-program): LLVM
# takes one into its last caller and drops what is left without one. And the few
# functions of the runtime that are worth having in place, an allocation that
# hits, a count, a release, go into the compile as bitcode with bodies and no
# definitions (stdlib/runtime.hot.bc, made of runtime_hot.h).
#
# A large program comes in parts, one to a processor (nurlc says from what size
# on: WHOLE_MAX): each is compiled this way, all at once, and the same link joins
# them. nurlc cuts where few calls cross, and gives a part copies of the small
# functions that it calls of another.
#
# Not for what needs its own way: a sanitizer, -g, --coverage, a certificate
# (which records its commands), another -O and NURL_LTO. Asked for here,
# before nurlc runs; what the runtime has for it is looked at below.
ONE_PASS=0
case "${CLI_OPT:-${NURL_OPT:--O2}}" in
    -O2|-O3)
        _os="$(uname -s)"
        if { [ "$_os" = Linux ] || [ "$_os" = FreeBSD ]; } && [ -z "${NURL_LTO:-}" ] && [ "$SAN" = 0 ] \
           && [ "$DEBUG_INFO" -eq 0 ] && [ "$COVERAGE" -eq 0 ] && [ "$CERTIFY" -eq 0 ] \
           && [ "$EMIT_IR" -eq 0 ] && [ "$EMIT_ASM" -eq 0 ]; then
            ONE_PASS=1
        fi ;;
esac

# ── Step 1: .nu → LLVM IR ────────────────────────────────────
if [ $EMIT_IR -eq 1 ]; then
    echo "[1/1] $SRCFILE → $LLFILE"
else
    echo "[1/2] $SRCFILE → $LLFILE"
fi
# When --debug is on, also forward --g to nurlc so it emits DWARF
# !DICompileUnit / !DISubprogram / !DILocation metadata that clang's
# -g pulls into the final .debug_info section.
NURLC_G=""
if [ $DEBUG_INFO -eq 1 ]; then
    NURLC_G="--g"
fi
# The `simd` prefix expands to an x86-64-v3 clone plus a CPUID
# dispatcher, and nurlc emits no target triple to tell it otherwise. On
# any other architecture clang would answer with `'+avx2' is not a
# recognized feature for this target` once per feature per marked
# function, so the prefix is off there — nurl.sh always builds for the
# machine it runs on, which makes `uname -m` the whole decision. On
# AArch64 the hardware crypto tier lowers to the ARMv8 Cryptographic
# Extension: say so, rather than leave it to the native nurlc's default
# (an x86-64 nurlc under Rosetta would otherwise emit x86 code).
NURLC_CPU=""
case "$(uname -m)" in
    x86_64 | amd64) ;;
    aarch64 | arm64) NURLC_CPU="--target=aarch64" ;;
    *) NURLC_CPU="--no-cpu-dispatch" ;;
esac
NURLC_SAN=""
case "$SAN" in 1) NURLC_SAN="--sanitize-address" ;; thread) NURLC_SAN="--sanitize-thread" ;; esac
# Only the fixed, whitespace-free switches may be expanded as flag strings.
# A split prefix is a path; preserve it as one positional argument.
# shellcheck disable=SC2086
set -- $NURLC_G $NURLC_CPU $NURLC_DIAG $NURLC_SAN
if [ "$COVERAGE" -eq 1 ]; then
    # GCOV embeds the output stem in the generated executable. Resolve it
    # before linking so runtime cwd and atomic linker staging cannot move it.
    COVERAGE_OUT="$(cd "$(dirname "$OUTBASE")" && pwd)/$(basename "$OUTBASE")"
    set -- "$@" "--coverage=$COVERAGE_OUT"
    if [ -n "${LINK_STAGE:-}" ]; then
        set -- "$@" "--coverage-notes=$LINK_STAGE/coverage.gcno" "--coverage-link-ir=$LINK_STAGE/module.ll"
    fi
fi
if [ "$ONE_PASS" -eq 1 ]; then set -- "$@" --whole-program; fi
if [ "$SPLIT_N" -gt 0 ]; then
    set -- "$@" "--split=$SPLIT_N" "--split-out=$OUTBASE"
    if [ -n "${NURL_SPLIT_MIN:-}" ]; then
        # NURL_SPLIT_MIN=16384 is the fast-edit-loop knob on the cached
        # ThinLTO path: finer parts mean the parts an edit didn't touch
        # come out of the object cache and the link's ThinLTO cache
        # instead of being re-optimised (bench/json_parse rebuild after
        # a one-line edit: 574 ms → 310 ms). It is NOT the default
        # because parts this small cost run speed — ThinLTO importing
        # does not recover every inline full LTO found (json_parse
        # retires +7% instructions split ×12, and a raised
        # -import-instr-limit only halves that) — and the default
        # posture is that a NURL binary is never quietly slower.
        set -- "$@" "--split-min=$NURL_SPLIT_MIN"
    fi
    # A previous build may have left MORE parts than this one writes;
    # linking a stale one in would resurrect the code it holds. Every
    # index a part can have goes, 0 to 63 (nurlc caps --split at 64), each
    # by name: a glob reads the directory, and on FreeBSD's UFS a readdir
    # can skip an entry while other files are created beside it (Agora
    # #234). `[ -e ]` is a builtin, so only a part that exists costs an rm.
    _k=0
    while [ "$_k" -lt 64 ]; do
        if [ -e "$OUTBASE.$_k.ll" ] || [ -e "$OUTBASE.$_k.o" ]; then
            rm -f -- "$OUTBASE.$_k.ll" "$OUTBASE.$_k.o"
        fi
        _k=$((_k + 1))
    done
fi
# (--certify: each binding's slot named in a comment, as certify's own nurlc
# run names them, so the IR built here is the one it checks; the code is the
# same — AGORA-1100)
CERT_SLOTS=""
if [ "$CERTIFY" -eq 1 ]; then CERT_SLOTS="--slot-names"; fi
if [ -n "$STDIN_NAME" ]; then
    "$NURLC" "$@" $CERT_SLOTS --stdin "$SRCFILE" > "$LLFILE"
else
    "$NURLC" "$@" $CERT_SLOTS "$SRCFILE" > "$LLFILE"
fi

# `--split=N` is a ceiling, and nurlc holds the policy: it writes no
# parts at all for a module too small for two of them to be worth it
# (see __sp_parts). So the question here is not how big the module was —
# it is whether parts exist.
if [ "$SPLIT_N" -gt 0 ] && [ ! -f "$OUTBASE.0.ll" ]; then
    SPLIT_N=0
fi

if [ $EMIT_IR -eq 1 ]; then
    echo ""
    echo "Done: $LLFILE"
    exit 0
fi

# ── Step 2: LLVM IR → native binary (or .s with --emit-asm) ──
# nurlc emits `alloca` inside loop bodies (not entry blocks), so at -O0
# each loop iteration leaks a stack slot and long-running programs
# segfault on the default 8 MB stack. -O2 runs mem2reg which hoists
# them out; override with NURL_OPT=-O0 or the -O0 CLI flag when debugging.
if [ -n "$CLI_OPT" ]; then
    OPT="$CLI_OPT"
else
    OPT="${NURL_OPT:--O2}"
fi

# Resolve an LLVM C compiler to lower nurlc's LLVM IR (.ll) into a native
# binary. This step *requires* clang (or another LLVM-based `cc`): nurlc
# emits LLVM IR, which gcc/cc cannot consume. Honour an explicit $CLANG,
# then probe `clang` and a few versioned names, and otherwise fail with
# install guidance instead of a raw "clang: command not found".
resolve_clang() {
    if [ -n "${CLANG:-}" ] && command -v "$CLANG" >/dev/null 2>&1; then
        return 0
    fi
    for c in clang clang-23 clang-22 clang-21 clang-20 clang-19 clang-18 clang-17 clang-16 clang-15 clang-14 cc; do
        # `cc` is accepted only if it is actually clang (it can be gcc).
        if command -v "$c" >/dev/null 2>&1; then
            if [ "$c" = cc ] && ! "$c" --version 2>/dev/null | grep -qi clang; then
                continue
            fi
            CLANG="$c"
            return 0
        fi
    done
    {
        if [ "$SAN" != 0 ]; then
            echo "ERROR: NURL_SAN=$SAN needs a system clang with compiler-rt (the"
            echo "       AddressSanitizer runtime), and none was found."
            if [ -x "$ZIG_BIN" ]; then
                echo "       The bundled zig ($ZIG_BIN) has no AddressSanitizer"
                echo "       runtime, so it cannot build a sanitized program."
            fi
            echo "       Install clang (with compiler-rt, if your distribution packages"
            echo "       it apart) and re-run:"
        else
            echo "ERROR: NURL needs an LLVM C compiler (clang) to build a program."
            echo "       nurlc emits LLVM IR, which clang lowers to a native binary;"
            echo "       gcc/cc cannot do this. Install clang and re-run:"
        fi
        echo "         Debian/Ubuntu:  sudo apt-get install -y clang"
        echo "         Fedora/RHEL:    sudo dnf install -y clang"
        echo "         Alpine:         sudo apk add clang"
        echo "         Arch:           sudo pacman -S clang"
        echo "         FreeBSD:        sudo pkg install -y llvm   # clang is in base on 14+"
        echo "         macOS:          xcode-select --install   # or: brew install llvm"
        echo "       Or set CLANG=/path/to/clang if it is installed under another name."
        if [ "$SAN" != 0 ]; then
            echo "       The ASan runtime: libclang-rt-dev (Debian/Ubuntu), compiler-rt"
            echo "       (Fedora/RHEL, Alpine, Arch); FreeBSD and macOS clang carry it."
        fi
    } >&2
    exit 1
}

# ── Pick the compiler: bundled zig (preferred) or system clang ──────────
# A bundled `zig cc` carries its own modern LLVM (so nurlc's opaque-pointer
# IR just parses), its own lld linker, and libc headers — so building needs
# no system clang at all and is immune to the system's LLVM version (the
# two walls a fresh distro hit: `clang: not found`, and clang 14 rejecting
# opaque pointers / unable to read the shipped bitcode). Point at it with
# $NURL_ZIG, or ship it at <prefix>/zig/zig. Fall back to a system clang.
#
# `cc_run` is the POSIX stand-in for the bash `CC=(...)` array: it invokes
# either `zig cc` (two words) or a single clang, forwarding "$@" intact —
# whitespace-safe regardless of the prefix path.
ZIG_BIN="${NURL_ZIG:-$SCRIPT_DIR/zig/zig}"
OPAQUE_FLAGS=""
# nurlc emits no `target triple`, so clang announces that it is supplying
# the host one — on every build, and once per part when the module is
# split. There is nothing to act on: the driver's triple is the only one
# a NURL binary is ever built for.
QUIET_FLAGS="-Wno-override-module"
# `zig cc` drops -O for LLVM IR inputs. Not for C — `zig cc -O2 -c x.c`
# forwards -O2 to cc1 as expected — but for a `.ll` it passes NOTHING,
# and cc1's default is -O0. NURL compiles to `.ll` and hands it to the
# compiler, so every program built with the bundled zig came out
# UNOPTIMISED: no vectorisation, no inlining of vec_get / nurl_peek.
# Measured on a real package's host code (image decode + bicubic
# resample): 179 ms a frame against 68 with the level restored, and 33
# for a clang build with LTO. Since zig is bundled precisely for boxes
# with no clang, that was the DEFAULT path for anyone installing the
# toolchain.
#
# `-Xclang <level>` goes straight to cc1 and survives, so it is appended
# after the driver's own -O. Harmless for C inputs (same level twice).
#
# And without a -target or -mcpu, `zig cc` compiles for the CPU it runs
# on, where clang's default is the architecture's baseline. A program is
# built to be run elsewhere too: one that `-g` or `--coverage` (no LTO)
# built on an AVX-512 machine died with SIGILL on a machine without it.
# So every `zig cc` of this driver says -mcpu=baseline, as build.sh does
# for the runtime it ships; what profits from a wider CPU is a `simd`
# function, which carries its own clones and picks one at run time.

# ── Probe cache ──────────────────────────────────────────────────
# The driver runs three trial compiles before every build: the
# opaque-pointer parse probe below and the two feature-lib trial links
# (sqlite3, libpq — see add_feature_lib). Together they cost ~190 ms —
# twice the warm build itself — and their answers are properties of the
# TOOLCHAIN and the installed libraries, not of the program. Cache them,
# keyed by everything that could change an answer: the compiler binary
# (path, size, mtime), the system library directories' mtimes (a
# `libsqlite3-dev` install or removal touches its directory), the
# LIBRARY_PATH/LDFLAGS environment, and the stdlib feature sentinels
# (build.sh rewrites those). Any of them changing misses to a fresh
# probe; NURL_CACHE=0 turns the whole thing off.
PROBE_CACHE=""
PROBE_LOADED=0
PROBED_FEATURE_LIBS=""
LTO_PLUGIN_OPT=0
PROBED_CC_ID=""
PROBED_CC_KEY=""
ZIG_OLD_GLIBC=0
ZIG_CPU=""
ZIG_FEATURES=""
probe_cache_init() {
    [ "${NURL_CACHE:-1}" = "0" ] && return 0
    _cc_path="$(command -v "$1" 2>/dev/null || echo "$1")"
    _key="$( {
        ls -Ll "$_cc_path" 2>/dev/null
        ls -ld /usr/lib/*-linux-gnu /usr/lib /usr/local/lib /usr/lib64 2>/dev/null
        echo "${LIBRARY_PATH:-}|${LDFLAGS:-}"
        ls -l "$SCRIPT_DIR"/stdlib/runtime.sqlite3 "$SCRIPT_DIR"/stdlib/runtime.pq 2>/dev/null
    } | cksum | tr -s ' \t' '_')"
    # `probes5.`: the file gained ZIG_OLD_GLIBC (before it ZIG_CPU and
    # ZIG_FEATURES); a file from before would leave an answer empty or in
    # an older form, so it is not read.
    PROBE_CACHE="${NURL_CACHE_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/nurl}/probes5.$_key"
    if [ -f "$PROBE_CACHE" ]; then
        # The file assigns OPAQUE_FLAGS, PROBED_FEATURE_LIBS,
        # LTO_PLUGIN_OPT, PROBED_CC_ID, PROBED_CC_KEY, ZIG_CPU,
        # ZIG_FEATURES and ZIG_OLD_GLIBC; it was
        # written by this script under a key only this toolchain hashes to.
        . "$PROBE_CACHE"
        PROBE_LOADED=1
    fi
    return 0
}

#
# NURL_SAN=1 never goes through zig. `zig cc` ships no AddressSanitizer
# runtime: asked for `-fsanitize=address,undefined` it keeps UBSan, drops
# ASan and exits 0, so the program and runtime_san.o came out with no
# ASan and no LSan, and a real use-after-free ran "clean" (agora #126).
# A sanitized build needs a clang with compiler-rt; resolve_clang stops
# with that message when there is none.
USING_ZIG=0
if [ -x "$ZIG_BIN" ] && [ "$SAN" = 0 ]; then
    USING_ZIG=1
    cc_run() { "$ZIG_BIN" cc -mcpu=baseline "$@"; }
    probe_cache_init "$ZIG_BIN"
else
    resolve_clang
    cc_run() { "$CLANG" "$@"; }
    probe_cache_init "$CLANG"
    # nurlc emits LLVM IR with opaque pointers (`ptr`) — the default since
    # LLVM 15. (zig's bundled LLVM never needs this, which is why the probe
    # sits in the no-zig branch.)
    #
    # This used to read the major version out of `clang --version` and
    # refuse anything below 15. That test is wrong on macOS, and wrong in
    # the direction that hurts: `Apple clang version 15.0.0` is not
    # upstream LLVM 15 — Apple numbers its releases independently — and
    # Xcode 15.4's clang cannot parse nurlc's IR at all, with or without
    # the flag. The gate said 15 ≥ 15, waved it through, and the user got
    # LLVM's IR parser complaining "expected type" about a .ll file they
    # never wrote. Ask the compiler what it can parse instead of what it is
    # called: one declaration, plain, then under the cc1 flag that turns
    # the feature on for the transitional releases. It mixes `i8*` and
    # `ptr` deliberately — that is what nurlc emits, and a probe using
    # `ptr` alone passes on the exact Apple clang this catches, because
    # LLVM 15 takes a module's pointer mode from whichever spelling it
    # meets first. See build.sh for the long version.
    _probe_ll="${TMPDIR:-/tmp}/nurl_opaque_probe.$$.ll"
    printf 'declare void @nurl_opaque_probe(i8*, ptr)\n' > "$_probe_ll"
    if [ "$PROBE_LOADED" = "1" ]; then
        : # cached answer already in OPAQUE_FLAGS
    elif ! "$CLANG" -c "$_probe_ll" -o /dev/null >/dev/null 2>&1; then
        if "$CLANG" -Xclang -opaque-pointers -c "$_probe_ll" -o /dev/null >/dev/null 2>&1; then
            OPAQUE_FLAGS="-Xclang -opaque-pointers"
        else
            rm -f "$_probe_ll"
            {
                echo "ERROR: $CLANG cannot parse the LLVM IR nurlc emits."
                echo "       nurlc uses opaque pointers (\`ptr\`), the LLVM default since 15."
                echo "       Version reported: $("$CLANG" --version 2>/dev/null | head -1)"
                echo ""
                echo "       Apple's version numbers are not upstream LLVM's — 'Apple clang 15'"
                echo "       is not LLVM 15. On macOS install a real LLVM:"
                echo "         brew install llvm && export CLANG=\"\$(brew --prefix llvm)/bin/clang\""
                echo "       Elsewhere install clang 15 or newer and set CLANG=/path/to/clang,"
                echo "       or use the bundled zig backend (set NURL_ZIG=/path/to/zig)."
            } >&2
            exit 1
        fi
    fi
    rm -f "$_probe_ll"
fi

# Debug flag passthrough. Without `!dbg` metadata in the IR, `-g` yields
# only crude line info from the inlined .ll filename; still useful in
# debuggers for frame isolation and symbol demangling.
DEBUG_FLAGS=""
if [ $DEBUG_INFO -eq 1 ]; then
    # -g: DWARF debug info (nurlc --g emitted the metadata; clang
    #   resolves it into .debug_info on a non-LTO link — see below).
    # -rdynamic: export dynamic symbols so libc's backtrace_symbols
    #   used by nurl_panic can render function names (vs. raw addrs).
    DEBUG_FLAGS="-g -rdynamic"
fi
# --coverage: gcov-style instrumentation. -fprofile-arcs/-ftest-coverage
# run as IR passes (unlike the C-frontend-only -fcoverage-mapping), keyed
# off the compiler's !llvm.gcov mapping plus !dbg line metadata, so
# `llvm-cov gcov <unit>.gcda` reports hits against the .nu source.
COVERAGE_FLAGS=""
if [ $COVERAGE -eq 1 ]; then
    COVERAGE_FLAGS="-fprofile-arcs -ftest-coverage"
fi

# --emit-asm: stop after clang -S, skip linking (no runtime needed for .s).
if [ $EMIT_ASM -eq 1 ]; then
    echo "[2/2] $LLFILE → $SFILE  ($OPT${DEBUG_FLAGS:+ $DEBUG_FLAGS} -S)"
    # shellcheck disable=SC2086
    cc_run $OPT $DEBUG_FLAGS $COVERAGE_FLAGS $OPAQUE_FLAGS $QUIET_FLAGS -S "$LLFILE" -o "$SFILE"
    echo ""
    echo "Done: $SFILE"
    exit 0
fi

# Auto-link the canvas back-end (and SDL2 where it stands on it) if the program reaches the canvas
# host (nurl_canvas_*, through stdlib/ext/canvas.nu). Otherwise a plain
# `clang runtime.o` is enough.
# Extra objects for the link (e.g. a generated kernels_static.o for the
# gpu package's static backend): NURL_EXTRA_OBJS="a.o b.o".
EXTRA_OBJS="${NURL_EXTRA_OBJS:-}"
EXTRA_LIBS=""

# Runtime TLS resolves OpenSSL at runtime via dlopen/dlsym, so runtime.o has
# no link-time libssl reference. dlopen/dlsym live in libdl on the glibc
# (< 2.34) floor the portable build targets — so on Linux we link -ldl
# (`--as-needed` drops it on newer glibc where they fold into libc, and when
# a program never touches TLS). FreeBSD/macOS keep dlopen in libc and ship no
# separate libdl, so -ldl is omitted there.
DL_LIB=""
case "$(uname -s)" in
    Linux) DL_LIB="-ldl" ;;
esac

# `--as-needed` is GNU ld / lld spelling. Apple's ld64 errors on the
# unknown flag rather than ignoring it, so a macOS host needs the ld64
# name for the same behaviour: -dead_strip_dylibs prunes LC_LOAD_DYLIB
# entries the program references no symbol from.
# `--gc-sections` leaves out the runtime functions the program never
# reaches: link-time optimisation keeps some of them, because LLVM may
# still make a call to them while it links (nurl_zalloc,
# stdlib/runtime_core.c).
LINK_LEAN="-Wl,--as-needed -Wl,--gc-sections"
# (zig writes two hash tables of the dynamic symbols unless told; every
# glibc and musl of today reads the GNU one.)
case "$(uname -s)" in
    Darwin) LINK_LEAN="-Wl,-dead_strip_dylibs" ;;
    Linux) if [ "$USING_ZIG" = "1" ]; then LINK_LEAN="$LINK_LEAN -Wl,--hash-style=gnu"; fi ;;
esac
if grep -qE '@nurl_canvas_[a-z_]+' "$LLFILE"; then
    CANVAS_O="$SCRIPT_DIR/stdlib/canvas.o"
    if [ ! -f "$CANVAS_O" ]; then
        echo "ERROR: program uses canvas FFI but $CANVAS_O is missing." >&2
        echo "       Run ./build.sh to build the NURL stdlib first." >&2
        exit 1
    fi
    EXTRA_OBJS="$EXTRA_OBJS $CANVAS_O"
    # -lSDL2 is added only when canvas.o was compiled with the SDL2
    # back-end (build.sh drops a marker file in that case). Without it the
    # window is X11's, which canvas.o loads when a program opens one (-ldl,
    # below); macOS has only SDL2.
    if [ -f "$SCRIPT_DIR/stdlib/canvas.sdl2" ]; then
        EXTRA_LIBS="$EXTRA_LIBS -lSDL2"
    elif [ "$(uname -s)" = Darwin ]; then
        echo "[info] canvas.o has no window back-end (no SDL2 at build time):" >&2
        echo "       the program links, and opening a window fails when it runs." >&2
    fi
fi

# Auto-link OpenSSL / sqlite3 / libpq — for each
# back-end the runtime was built with (runtime.<name> sentinel), but only
# if the library is actually AVAILABLE to the compiler on this box (probed
# with a tiny trial link). Rationale:
#   * Correctness: a program that uses a feature gets its lib. Detecting use
#     from the emitted IR is fragile — the back-end symbol may live in
#     runtime.o behind a wrapper the program calls (this is how an earlier
#     symbol-grep approach silently dropped `-lssl` and broke nurlapi's TLS
#     link). Probing availability instead is symbol-pattern-free.
#   * Leanness: under LTO + `-Wl,--as-needed`, a passed-but-unused library
#     is dropped from the final NEEDED set, so a feature-free program stays
#     at libc only even though every available lib was on the link line.
#   * Portability: a lib the box LACKS is simply not named, so a hello-world
#     links on a box without (say) the Postgres client — where an
#     unconditional `-lpq` used to fail with `cannot find -lpq`. A program
#     that truly needs an absent lib still fails, with a clear
#     undefined-symbol error.
if [ "$PROBE_LOADED" = "1" ]; then
    # Cached trial-link answers (see probe_cache_init for the key).
    EXTRA_LIBS="$EXTRA_LIBS$PROBED_FEATURE_LIBS"
else
    __probe_c="$(mktemp "${TMPDIR:-/tmp}/nurl-probe.XXXXXX.c")"
    __probe_o="$(mktemp "${TMPDIR:-/tmp}/nurl-probe.XXXXXX.out")"
    printf 'int main(void){return 0;}\n' > "$__probe_c"
    add_feature_lib() {
        # $1 sentinel basename, $2.. the link flags (e.g. -lssl -lcrypto).
        sentinel="$1"; shift
        [ -f "$SCRIPT_DIR/stdlib/$sentinel" ] || return 0
        # A FAILED probe (lib absent — common: the runtime .so.N is present but
        # the -dev `.so` linker symlink is not) means "don't link it". Use an
        # `if`, never `probe && add`: the latter makes this function return the
        # probe's non-zero exit, which under the caller's `set -e` aborts the
        # whole build at the first unavailable library. `return 0` keeps the
        # function total regardless.
        if cc_run "$__probe_c" "$@" -o "$__probe_o" >/dev/null 2>&1; then
            EXTRA_LIBS="$EXTRA_LIBS $*"
            PROBED_FEATURE_LIBS="$PROBED_FEATURE_LIBS $*"
        fi
        return 0
    }
    add_feature_lib runtime.sqlite3 -lsqlite3
    add_feature_lib runtime.pq      -lpq
    # Which spelling of the ThinLTO link options does this compiler's
    # linker take? The two linkers that run an LLVM LTO link spell the
    # cache differently: GNU ld / gold through the LLVMgold plugin take
    # `-plugin-opt,cache-dir=`, lld wants `--thinlto-cache-dir=` and
    # refuses the plugin spelling ("unknown plugin option 'cache-dir=…'").
    # Both take `-plugin-opt,O3`. LLVM's own release archive ships no
    # LLVMgold.so, so a clang from it links through lld (see
    # tools/install-llvm.sh); a distro clang usually links through GNU ld.
    # A `zig cc` named as $CLANG takes neither — "unsupported linker arg:
    # -plugin-opt" — and `zig cc --version` says "clang version …", so
    # only the link itself can tell them apart. Asked only where that
    # path can be taken (a clang on Linux); elsewhere the answer is never
    # read. It is a property of the toolchain, cached with the rest:
    # gold, lld, or 0 for neither.
    LTO_PLUGIN_OPT=0
    if [ "$USING_ZIG" != "1" ] && [ "$(uname -s)" = "Linux" ]; then
        __probe_cd="$(mktemp -d "${TMPDIR:-/tmp}/nurl-probe-cache.XXXXXX")"
        if cc_run -flto=thin -Wl,-plugin-opt,O3 -Wl,-plugin-opt,cache-dir="$__probe_cd" \
                "$__probe_c" -o "$__probe_o" >/dev/null 2>&1; then
            LTO_PLUGIN_OPT=gold
        elif cc_run -flto=thin -Wl,-plugin-opt,O3 -Wl,--thinlto-cache-dir="$__probe_cd" \
                "$__probe_c" -o "$__probe_o" >/dev/null 2>&1; then
            LTO_PLUGIN_OPT=lld
        fi
        rm -rf "$__probe_cd"
    fi
    # The CPU `zig cc -mcpu=baseline` puts on a C function, and so on
    # every function of the runtime: "Functions for the runtime's CPU"
    # below puts the same on the program's. Only what the CPU has (`+`):
    # what it lacks follows from its name.
    ZIG_CPU=""
    ZIG_FEATURES=""
    if [ "$USING_ZIG" = "1" ] && [ "$(uname -s)" = "Linux" ] \
       && cc_run -O2 -S -emit-llvm "$__probe_c" -o "$__probe_o" >/dev/null 2>&1; then
        ZIG_CPU="$(sed -n 's/^attributes .*"target-cpu"="\([^"]*\)".*/\1/p' "$__probe_o" | head -1)"
        ZIG_FEATURES="$(sed -n 's/^attributes .*"target-features"="\([^"]*\)".*/\1/p' "$__probe_o" | head -1 |
            tr ',' '\n' | sed -n '/^+/p' | paste -sd, -)"
        # The same file's target triple names the glibc zig links with here
        # (x86_64-unknown-linux5.10.0-gnu2.39.0). One older than 2.32 lacks
        # a variable the shipped runtime reads: runtime_glibc_compat.c.
        while IFS= read -r _line; do
            case "$_line" in
                'target triple = '*-gnu2.[0-9].*|'target triple = '*-gnu2.[12][0-9].*|'target triple = '*-gnu2.3[01].*)
                    ZIG_OLD_GLIBC=1; break ;;
                'target triple = '*) break ;;
            esac
        done < "$__probe_o"
    fi
    rm -f "$__probe_c" "$__probe_o"
    # Who this compiler is, by its `--version` line: the runtime it links
    # must be bitcode its own LLVM can read (see "A runtime for the
    # compiler that links" below). Cached with the rest, so a build with a
    # warm probe cache spawns nothing for it.
    PROBED_CC_ID="$(cc_run --version 2>/dev/null | head -1 || true)"
    PROBED_CC_KEY="$(printf '%s' "$PROBED_CC_ID" | cksum | cut -d' ' -f1)"
    # Persist this run's probe answers for the next build. Written to a
    # temp name then renamed, so a concurrent build never sources a
    # half-written file.
    if [ -n "$PROBE_CACHE" ]; then
        if mkdir -p "$(dirname "$PROBE_CACHE")" 2>/dev/null; then
            {
                printf 'OPAQUE_FLAGS=%s\n' "'$OPAQUE_FLAGS'"
                printf 'PROBED_FEATURE_LIBS=%s\n' "'$PROBED_FEATURE_LIBS'"
                printf 'LTO_PLUGIN_OPT=%s\n' "'$LTO_PLUGIN_OPT'"
                printf 'PROBED_CC_ID=%s\n' "'$(printf '%s' "$PROBED_CC_ID" | tr -d "'")'"
                printf 'PROBED_CC_KEY=%s\n' "'$PROBED_CC_KEY'"
                printf 'ZIG_CPU=%s\n' "'$ZIG_CPU'"
                printf 'ZIG_FEATURES=%s\n' "'$ZIG_FEATURES'"
                printf 'ZIG_OLD_GLIBC=%s\n' "'$ZIG_OLD_GLIBC'"
            } > "$PROBE_CACHE.$$" 2>/dev/null \
                && mv "$PROBE_CACHE.$$" "$PROBE_CACHE" 2>/dev/null \
                || rm -f "$PROBE_CACHE.$$" 2>/dev/null || true
        fi
    fi
fi

# Auto-link libopus / ALSA when the program references their FFI symbols
# (pttvoice and any audio app). Linked only when actually used, so other
# programs don't grow a dependency. libopus ships no unversioned .so on
# Debian/Ubuntu, so link the soname directly.
if grep -qE '@opus_(encoder_create|encoder_destroy|encode|decoder_create|decoder_destroy|decode|strerror)\b' "$LLFILE"; then
    if pkg-config --exists opus 2>/dev/null; then
        EXTRA_LIBS="$EXTRA_LIBS $(pkg-config --libs opus)"
    elif [ -e /usr/lib/x86_64-linux-gnu/libopus.so ] || [ -e /usr/lib/libopus.so ]; then
        EXTRA_LIBS="$EXTRA_LIBS -lopus"
    else
        EXTRA_LIBS="$EXTRA_LIBS -l:libopus.so.0"
    fi
fi
if grep -qE '@snd_pcm_[A-Za-z_]+\b' "$LLFILE"; then
    if pkg-config --exists alsa 2>/dev/null; then
        EXTRA_LIBS="$EXTRA_LIBS $(pkg-config --libs alsa)"
    else
        EXTRA_LIBS="$EXTRA_LIBS -lasound"
    fi
fi

# Auto-link the CUDA Driver API (libcuda) and NVRTC (libnvrtc) when the
# program references their FFI symbols (packages/gpu). Linked only when
# actually used, so a non-GPU program never grows the dependency. The
# Driver API exports `cu<Upper>` (cuInit, cuMemAlloc, cuLaunchKernel, …);
# NVRTC exports `nvrtc<Upper>`. libcuda ships with the NVIDIA driver and
# normally has an unversioned .so; fall back to the .so.1 soname (the
# driver package ships that even when the -dev symlink is absent).
# When libcuda / libnvrtc are ABSENT (a machine with no NVIDIA driver), link
# the fallback stub objects (stdlib/{cuda,nvrtc}_stubs.o) instead: the program
# still LINKS and LOADS, every CUDA call returns an error, and packages/gpu
# falls back to its CPU backend. NURL_GPU_STUBS=1 forces the stubs even on a
# GPU host — to build a portable CPU-only binary. Never both (duplicate syms).
#
# Where such a library lives is the dynamic loader's to say, and it is not
# always a directory the linker searches: WSL keeps the driver's libcuda in
# /usr/lib/wsl/lib, listed only in /etc/ld.so.conf.d. A bare
# `-l:libcuda.so.1` then fails to link a program that would run fine, with
# either linker (Agora #503). So a library named by its soname is linked as
# the file the loader's cache resolves it to, for this machine's ABI: the
# executable records the soname (DT_NEEDED) all the same, and at run time
# the loader finds it where it found it here.
ld_cache_lib() {
    _ldc=$(command -v ldconfig 2>/dev/null)
    [ -z "$_ldc" ] && [ -x /sbin/ldconfig ] && _ldc=/sbin/ldconfig
    [ -n "$_ldc" ] || return 0
    case "$(uname -m)" in
        x86_64|amd64)  _abi='x86-64' ;;
        aarch64|arm64) _abi='AArch64' ;;
        riscv64)       _abi='RISC-V' ;;
        *)             _abi='' ;;
    esac
    "$_ldc" -p 2>/dev/null | awk -v n="$1" -v abi="$_abi" \
        '$1 == n && (abi == "" || index($0, abi) > 0) && (i = index($0, " => ")) > 0 { print substr($0, i + 4); exit }'
}
# `-l:<soname>`, or the loader's file for it when its cache has one. (A
# cache path never holds a blank: ld.so.conf separates its entries by
# whitespace. The guard keeps a word-split $EXTRA_LIBS whole regardless.)
soname_link() {
    _f=$(ld_cache_lib "$1")
    case "$_f" in *[[:space:]]*) _f='' ;; esac
    if [ -n "$_f" ] && [ -e "$_f" ]; then printf '%s' "$_f"; else printf '%s' "-l:$1"; fi
}
CUDA_PRESENT=0
if ldconfig -p 2>/dev/null | grep -q 'libcuda\.so' || [ -e /usr/lib/x86_64-linux-gnu/libcuda.so.1 ] || [ -e /usr/lib/x86_64-linux-gnu/libcuda.so ] || [ -e /usr/lib/libcuda.so ]; then
    CUDA_PRESENT=1
fi
NVRTC_PRESENT=0
if pkg-config --exists nvrtc 2>/dev/null || ldconfig -p 2>/dev/null | grep -q 'libnvrtc\.so' || [ -e /usr/lib/x86_64-linux-gnu/libnvrtc.so ]; then
    NVRTC_PRESENT=1
fi
if grep -qE '@cu[A-Z][A-Za-z0-9_]*\b' "$LLFILE"; then
    if [ -n "${NURL_GPU_STUBS:-}" ] || [ "$CUDA_PRESENT" = 0 ]; then
        EXTRA_LIBS="$EXTRA_LIBS $SCRIPT_DIR/stdlib/cuda_stubs.o"
    elif [ -e /usr/lib/x86_64-linux-gnu/libcuda.so ] || [ -e /usr/lib/libcuda.so ]; then
        EXTRA_LIBS="$EXTRA_LIBS -lcuda"
    else
        EXTRA_LIBS="$EXTRA_LIBS $(soname_link libcuda.so.1)"
    fi
fi
if grep -qE '@nvrtc[A-Z][A-Za-z0-9_]*\b' "$LLFILE"; then
    if [ -n "${NURL_GPU_STUBS:-}" ] || [ "$NVRTC_PRESENT" = 0 ]; then
        EXTRA_LIBS="$EXTRA_LIBS $SCRIPT_DIR/stdlib/nvrtc_stubs.o"
    elif pkg-config --exists nvrtc 2>/dev/null; then
        EXTRA_LIBS="$EXTRA_LIBS $(pkg-config --libs nvrtc)"
    elif [ -e /usr/lib/x86_64-linux-gnu/libnvrtc.so ]; then
        EXTRA_LIBS="$EXTRA_LIBS -lnvrtc"
    else
        EXTRA_LIBS="$EXTRA_LIBS $(soname_link libnvrtc.so.12)"
    fi
fi

# Auto-link Xlib (libX11) when the program opens an X display (a GUI window —
# e.g. packages/yoloe's window preview). Linked only when `@XOpenDisplay`
# actually appears, so headless programs never grow an X dependency.
if grep -qE '@XOpenDisplay\b' "$LLFILE"; then
    if pkg-config --exists x11 2>/dev/null; then
        EXTRA_LIBS="$EXTRA_LIBS $(pkg-config --libs x11)"
    elif [ -e /usr/lib/x86_64-linux-gnu/libX11.so ] || [ -e /usr/lib/libX11.so ]; then
        EXTRA_LIBS="$EXTRA_LIBS -lX11"
    else
        EXTRA_LIBS="$EXTRA_LIBS $(soname_link libX11.so.6)"
    fi
fi

# In --debug mode, drop -flto: the LTO link pipeline strips DWARF
# debug info from .ll input when the matching runtime.o bitcode has
# no DI counterpart (current build.sh compiles runtime.o without -g).
# A side-by-side non-LTO build of runtime.c restores .debug_info in
# the final binary; the LTO inline win for stdlib FFI is gone, but
# that's the right trade for a debug build.
#
# NURL_SAN=1 (set by `build.sh --san`, or in the environment for a
# one-off build) forces a sanitized link: ASan + UBSan with the same
# flag set the main build uses, against a sidecar non-LTO runtime
# compiled with the same -fsanitize options. LTO is dropped because
# clang's combination of LTO + sanitizers produces opaque link-time
# diagnostics on NURL's cross-module function-pointer pattern.
LTO_FLAG="-flto"
RUNTIME_TO_LINK="$RUNTIME"
SAN_LINK_FLAGS=""
# stdlib/runtime.c is a thin aggregator (A9): it #includes the real
# sources into one translation unit. The side-by-side san/debug objects
# are compiled from the aggregator, so they go stale when ANY of them
# changes — not just when runtime.c's mtime moves.
#
# The list is READ OUT of runtime.c rather than spelled out here: a
# hand-copied list is a hand-synced twin, and this one had already
# drifted (runtime_ctx.c joined the aggregator and this list did not,
# so a ctx edit silently kept a stale runtime_san.o).
#
# Local headers those sources pull in count too (the generated pow5 table
# behind the float formatter is one), for the same reason: an edit there
# changes the object and nothing else would notice.
runtime_sources() {
    echo runtime.c
    _rt_c=$(sed -n 's/^#include "\([A-Za-z0-9_]*\.c\)".*/\1/p' "$SCRIPT_DIR/stdlib/runtime.c")
    echo "$_rt_c"
    for _rt_s in $_rt_c; do
        # ("#    include" too: an include under an #if is indented)
        sed -n 's/^#[[:space:]]*include[[:space:]]*"\([A-Za-z0-9_]*\.h\)".*/\1/p' "$SCRIPT_DIR/stdlib/$_rt_s"
    done
}
runtime_stale() {
    _target="$1"
    [ ! -f "$_target" ] && return 0
    for _src in $(runtime_sources); do
        [ "$SCRIPT_DIR/stdlib/$_src" -nt "$_target" ] && return 0
    done
    return 1
}
# An ASan-instrumented object references __asan_init from its module
# constructor, and a linked ASan program defines or imports it. Grep, not
# nm: a box with only the bundled zig may have no binutils.
has_asan() {
    grep -q __asan_init "$1" 2>/dev/null
}
if [ "$SAN" = thread ]; then
    # No UBSan beside it: a TSan report stays about threads. `-pthread` is
    # the runtime's own; TSan needs its libc interceptors linked first.
    LTO_FLAG=""
    SAN_LINK_FLAGS="-fsanitize=thread -fno-omit-frame-pointer"
    SAN_RUNTIME="$SCRIPT_DIR/stdlib/runtime_tsan.o"
    if runtime_stale "$SAN_RUNTIME"; then
        echo "[runtime-tsan] rebuilding stdlib/runtime_tsan.o (non-LTO, with TSan)"
        CFLAGS_SAN="-O1 -g -fsanitize=thread -fno-omit-frame-pointer"
        for sentinel_flag in NURL_HAVE_SQLITE3:sqlite3; do
            d="${sentinel_flag%%:*}"; p="${sentinel_flag##*:}"
            if pkg-config --exists "$p" 2>/dev/null; then
                CFLAGS_SAN="$CFLAGS_SAN -D$d $(pkg-config --cflags "$p")"
            fi
        done
        # shellcheck disable=SC2086
        cc_run $CFLAGS_SAN -c "$SCRIPT_DIR/stdlib/runtime.c" -o "$SAN_RUNTIME"
    fi
    RUNTIME_TO_LINK="$SAN_RUNTIME"
elif [ "$SAN" = 1 ]; then
    LTO_FLAG=""
    SAN_LINK_FLAGS="-fsanitize=address,undefined -fsanitize-address-use-after-scope -fno-omit-frame-pointer -fno-sanitize-recover=all"
    SAN_RUNTIME="$SCRIPT_DIR/stdlib/runtime_san.o"
    # A runtime_san.o without ASan is not current whatever its mtime:
    # the bundled zig built one with UBSan alone before #126.
    if runtime_stale "$SAN_RUNTIME" || ! has_asan "$SAN_RUNTIME"; then
        echo "[runtime-san] rebuilding stdlib/runtime_san.o (non-LTO, with ASan+UBSan)"
        CFLAGS_SAN="-O1 -g -fsanitize=address,undefined -fsanitize-address-use-after-scope -fno-omit-frame-pointer -fno-sanitize-recover=all"
        for sentinel_flag in NURL_HAVE_SQLITE3:sqlite3; do
            d="${sentinel_flag%%:*}"; p="${sentinel_flag##*:}"
            if pkg-config --exists "$p" 2>/dev/null; then
                CFLAGS_SAN="$CFLAGS_SAN -D$d $(pkg-config --cflags "$p")"
            fi
        done
        # (Made under a name of its own and moved into place: another
        # nurl.sh links the old one or the new one, never half of one.)
        SAN_NEW="$SAN_RUNTIME.$$"
        # shellcheck disable=SC2086
        cc_run $CFLAGS_SAN -c "$SCRIPT_DIR/stdlib/runtime.c" -o "$SAN_NEW" || { rm -f "$SAN_NEW"; exit 1; }
        if has_asan "$SAN_NEW"; then
            mv -f "$SAN_NEW" "$SAN_RUNTIME"
        else
            rm -f "$SAN_NEW"
            echo "ERROR: $CLANG built stdlib/runtime_san.o without AddressSanitizer." >&2
            echo "       NURL_SAN=1 needs a clang with compiler-rt; set CLANG=/path/to/clang." >&2
            exit 1
        fi
    fi
    RUNTIME_TO_LINK="$SAN_RUNTIME"
elif [ $DEBUG_INFO -eq 1 ]; then
    LTO_FLAG=""
    DBG_RUNTIME="$SCRIPT_DIR/stdlib/runtime_debug.o"
    if runtime_stale "$DBG_RUNTIME"; then
        echo "[runtime-debug] rebuilding stdlib/runtime_debug.o (non-LTO, with -g)"
        CFLAGS_DBG="-O0 -g"
        for sentinel_flag in NURL_HAVE_SQLITE3:sqlite3; do
            d="${sentinel_flag%%:*}"; p="${sentinel_flag##*:}"
            if pkg-config --exists "$p" 2>/dev/null; then
                CFLAGS_DBG="$CFLAGS_DBG -D$d $(pkg-config --cflags "$p")"
            fi
        done
        # shellcheck disable=SC2086
        cc_run $CFLAGS_DBG -c "$SCRIPT_DIR/stdlib/runtime.c" -o "$DBG_RUNTIME"
    fi
    RUNTIME_TO_LINK="$DBG_RUNTIME"
elif [ -f "$SCRIPT_DIR/stdlib/runtime.cflags" ] && [ -f "$SCRIPT_DIR/stdlib/runtime.cc" ] \
     && [ "$PROBED_CC_ID" != "$(cat "$SCRIPT_DIR/stdlib/runtime.cc")" ]; then
    # ── A runtime for the compiler that links ──
    # runtime.o is bitcode from the compiler that built the toolchain
    # (runtime.cc names it), and bitcode reads forward only: an LLVM 22
    # zig, or a distro clang 18, cannot load what a clang 23 wrote. This
    # compiler is another one, so it links a runtime of its own: the same
    # source, the same feature defines (runtime.cflags), its own LLVM.
    # build.sh ships the bundled zig's next to runtime.o; any other is
    # built once into the cache, and again when runtime.o is newer. (A
    # toolchain from before runtime.cc existed keeps linking runtime.o.)
    _rt_own="$SCRIPT_DIR/stdlib/runtime.$PROBED_CC_KEY.o"
    _rt_compat="${_rt_own%.o}.compat.o"
    if [ ! -f "$_rt_own" ] || [ "$RUNTIME" -nt "$_rt_own" ]; then
        _rt_dir="${NURL_CACHE_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/nurl}/runtime"
        _rt_own="$_rt_dir/runtime.$PROBED_CC_KEY.o"
        if [ ! -f "$_rt_own" ] || [ "$RUNTIME" -nt "$_rt_own" ]; then
            echo "[runtime] building a runtime for $PROBED_CC_ID"
            # The same bitcode flavour build.sh gives runtime.o on this OS.
            _rt_lto="-flto"; [ "$(uname -s)" = "Linux" ] && _rt_lto="-flto=thin"
            # (zig compiles for a shared library unasked; build.sh)
            [ "$USING_ZIG" = "1" ] && _rt_lto="$_rt_lto -Xclang -pic-is-pie"
            mkdir -p "$_rt_dir"
            # (-g0: zig writes debug information unasked; build.sh)
            # shellcheck disable=SC2046
            if ! cc_run -O2 -g0 $_rt_lto $(cat "$SCRIPT_DIR/stdlib/runtime.cflags") \
                    -c "$SCRIPT_DIR/stdlib/runtime.c" -o "$_rt_own.$$"; then
                rm -f "$_rt_own.$$"
                echo "ERROR: could not compile stdlib/runtime.c for $PROBED_CC_ID" >&2
                exit 1
            fi
            mv "$_rt_own.$$" "$_rt_own"
            rm -f "${_rt_own%.o}.hot.bc" "${_rt_own%.o}.hot.none"
        fi
        if [ "$ONE_PASS" -eq 1 ] && [ ! -f "${_rt_own%.o}.hot.bc" ] && [ ! -f "${_rt_own%.o}.hot.none" ]; then
            # Its machine code and the bodies to inline, as build.sh makes them,
            # and as there none for a compiler that would pass them over.
            _rt_b="${_rt_own%.o}"
            _rt_pie=""; [ "$USING_ZIG" = "1" ] && _rt_pie="-Xclang -pic-is-pie"
            printf 'declare i64 @nurl_simd128_native()\ndefine i64 @p() {\n  %%r = call i64 @nurl_simd128_native()\n  ret i64 %%r\n}\n' > "$_rt_b.probe.$$.ll"
            # shellcheck disable=SC2046,SC2086
            if cc_run -O2 -g0 $_rt_pie -ffunction-sections -fdata-sections $(cat "$SCRIPT_DIR/stdlib/runtime.cflags") \
                    -c "$SCRIPT_DIR/stdlib/runtime.c" -o "$_rt_b.native.o.$$" \
               && cc_run -O2 -g0 $_rt_pie -flto=thin -c "$SCRIPT_DIR/stdlib/runtime_hot.c" -o "$_rt_b.hot.bc.$$"; then
                # (That it passes them over is remembered; that one of the two
                # did not compile is not, and the next build tries again.)
                # shellcheck disable=SC2086
                if cc_run -O3 -Xclang -O3 -Xclang -mlink-builtin-bitcode -Xclang "$_rt_b.hot.bc.$$" $OPAQUE_FLAGS $QUIET_FLAGS \
                        -S "$_rt_b.probe.$$.ll" -o "$_rt_b.probe.$$.s" \
                   && ! grep -q nurl_simd128_native "$_rt_b.probe.$$.s"; then
                    mv "$_rt_b.native.o.$$" "$_rt_b.native.o"
                    mv "$_rt_b.hot.bc.$$" "$_rt_b.hot.bc"
                else
                    : > "$_rt_b.hot.none"
                fi
            fi
            rm -f "$_rt_b.native.o.$$" "$_rt_b.hot.bc.$$" "$_rt_b.probe.$$.ll" "$_rt_b.probe.$$.s"
        fi
        # (compiled against this machine's own headers: nothing to supply)
        _rt_compat=""
    fi
    if [ "$ZIG_OLD_GLIBC" = "1" ] && [ -n "$_rt_compat" ] && [ -f "$_rt_compat" ]; then
        EXTRA_OBJS="$EXTRA_OBJS $_rt_compat"
    fi
    RUNTIME_TO_LINK="$_rt_own"
fi
# One pass needs the runtime's machine code and its bodies to inline; a tree
# whose build.sh made none links its bitcode.
RUNTIME_HOT="${RUNTIME_TO_LINK%.o}.hot.bc"
RUNTIME_NATIVE="${RUNTIME_TO_LINK%.o}.native.o"
if [ ! -f "$RUNTIME_HOT" ] || [ ! -f "$RUNTIME_NATIVE" ]; then ONE_PASS=0; fi

# ── ThinLTO for a split program, with a persistent codegen cache ────
#
# The LTO link is what a NURL build waits on (see the timing table in
# docs/BUILDING.md): the program's IR and runtime.o's bitcode are
# re-optimised and re-lowered from scratch on EVERY build, even though
# the runtime — and, on a rebuild, most of the program — hasn't changed.
# ThinLTO keys each module's backend work by content hash, so pointing
# the linker at a cache directory makes every unchanged module's
# codegen a file-copy on the next build. Together with the object and
# probe caches below, measured on bench/json_parse (this driver, same
# flags): 840 ms → 156 ms on an unchanged rebuild; the empty-program
# floor drops 305 ms → 99 ms.
#
# Two things make thin-with-cache safe to be the DEFAULT rather than a
# dev-mode trade:
#
#   * `-plugin-opt,O3` runs the ThinLTO *backend* at O3 (the pre-link
#     compile stays at $OPT). Plain thin at O2 loses full LTO's second
#     optimisation round — bench/sort_window's compare/exchange mill
#     came out 2.3× the instructions (branches where full LTO's second
#     round had found 50 cmovs). The O3 backend restores every such
#     case measured (identical instruction counts suite-wide) and
#     improves one: nbody retires 37% FEWER instructions than the old
#     full-LTO default. So the cached path is never slower at run time
#     than the `-flto` it replaces.
#   * The cache key is the module hash plus the entire codegen flag
#     set (LLVM bakes its own version in too), so a clang upgrade or
#     an -O change misses cleanly instead of linking stale code.
#
# Scope: native Linux builds (GNU ld/gold load LLVMgold.so; lld takes
# the same `-plugin-opt` codegen options but spells the cache
# `--thinlto-cache-*`, so the probe above names the dialect). `zig cc`
# takes neither spelling ("unsupported linker arg"): it links thin
# without the cache and without the O3 backend. Darwin's ld64 spells
# these flags differently and keeps the plain `-flto` behaviour for now.
# `NURL_LTO=full` opts back into a full-LTO
# link — slower here, not faster: runtime.o is thin bitcode, which a
# full-LTO link optimises apart from the program, so nothing of the
# runtime inlines into it (bench/json_parse: 6.9% more instructions than
# the thin default); `NURL_CACHE=0` disables the cache; `NURL_CACHE_DIR`
# moves it.
LTO_TUNE_FLAGS=""
LTO_CACHED=""
if [ "$ONE_PASS" -eq 1 ]; then
    LTO_FLAG=""
    [ "${NURL_CACHE:-1}" != "0" ] && LTO_CACHED=" cached"
elif [ -n "$LTO_FLAG" ] && [ "$USING_ZIG" != "1" ] && [ "$(uname -s)" = "Linux" ] \
   && [ "$LTO_PLUGIN_OPT" != "0" ] && [ "${NURL_LTO:-thin}" != "full" ]; then
    LTO_FLAG="-flto=thin"
    # Functions start on a 64-byte line. LLVM's default (16) lets an
    # edit anywhere move every later function by a few bytes, and a hot
    # loop that lands across a 32-byte line on a Skylake-family core
    # (the JCC erratum) runs much slower: mlp's gradfit_test retired the
    # same 108.94 G instructions after a cold function grew 48 bytes and
    # took 13 s instead of 9 s. With every function on its own line, a
    # function's speed depends only on its own code. The bench suite is
    # unchanged within noise (pq and chacha20 faster); a binary grows by
    # at most a few KiB.
    case "$OPT" in
        -O2|-O3) LTO_TUNE_FLAGS="-Wl,-plugin-opt,O3 -Wl,-plugin-opt,-align-all-functions=6" ;;
    esac
    if [ "${NURL_CACHE:-1}" != "0" ]; then
        # The ThinLTO key does not cover a backend option such as the
        # alignment above, so objects built without it live elsewhere.
        _lto_cache="${NURL_CACHE_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/nurl}/thinlto-a64"
        if mkdir -p "$_lto_cache" 2>/dev/null; then
            # The linker's own spelling (the probe above): gold's plugin
            # options, or lld's --thinlto-* flags.
            if [ "$LTO_PLUGIN_OPT" = "lld" ]; then
                LTO_TUNE_FLAGS="$LTO_TUNE_FLAGS -Wl,--thinlto-cache-dir=$_lto_cache -Wl,--thinlto-cache-policy=cache_size_bytes=2g:prune_interval=20m"
            else
                LTO_TUNE_FLAGS="$LTO_TUNE_FLAGS -Wl,-plugin-opt,cache-dir=$_lto_cache -Wl,-plugin-opt,cache-policy=cache_size_bytes=2g:prune_interval=20m"
            fi
            LTO_CACHED=" cached"
        fi
    fi
elif [ -n "$LTO_FLAG" ] && [ "$USING_ZIG" = "1" ] && [ "$(uname -s)" = "Linux" ] \
   && [ "${NURL_LTO:-thin}" != "full" ]; then
    LTO_FLAG="-flto=thin"
fi

# ── Functions for the runtime's CPU ──────────────────────────────────
# LLVM inlines a function only into one compiled for a CPU that has all
# the callee's CPU has. The runtime's functions name theirs (zig wrote
# "target-cpu"="x86-64" on each); nurlc's name none, and a function that
# names none is lowered for the CPU the linker was told. clang tells its
# linker (-plugin-opt=mcpu=x86-64); zig does not, and has no option for
# it, so the program was lowered for LLVM's "generic", which has less
# than x86-64: nothing of the runtime was inlined into any program that
# the bundled zig built, an atomic add and a NULL test included.
# packages/otel counted an event in 77 instructions, and in 33 so; clang's
# thin link takes 48.
#
# So the program's functions are given the runtime's CPU in a copy of the
# module that only the compiler sees ($LLFILE stays what nurlc wrote).
# A function with features of its own and no CPU (`+neon,+aes`) gets the
# CPU and its features in front of them; one with a CPU keeps it.
#
# (One pass needs none of it: there the CPU is told to the compiler itself.)
ZIG_STAMP=0
if [ "$USING_ZIG" = "1" ] && [ -n "$LTO_FLAG" ] && [ -n "$ZIG_CPU" ]; then ZIG_STAMP=1; fi
zig_stamp() { # <src.ll> <out.ll>
    sed -e '/^define /{' -e '/"target-cpu"=/b' \
        -e "s/ \"target-features\"=\"/ \"target-cpu\"=\"$ZIG_CPU\"&${ZIG_FEATURES:+$ZIG_FEATURES,}/" -e t \
        -e "s/ {\$/ \"target-cpu\"=\"$ZIG_CPU\" \"target-features\"=\"$ZIG_FEATURES\" {/" -e '}' "$1" > "$2"
}

# ── Object cache for the compile ─────────────────────────────────────
# What a build costs beside nurlc is the `-c` step, which optimises the
# emitted .ll: to machine code in one pass, to thin bitcode for a part of a split
# program. It ran on every build even when nurlc had just emitted
# byte-identical IR (a rebuild after no edit, a CI re-run, an unchanged
# split part). Its output is a pure function of the IR bytes and the flags,
# so it is cached: the key is a SHA-256 of the .ll, the compile flags and the
# toolchain (the probe-cache key already hashes the compiler binary's
# path/size/mtime). A hit is a file copy; a miss compiles and populates.
# (No shorter key: cksum's 32 bits gave two of 91 000 small programs one object,
# the first one's. Where there is no sha256sum, nothing is kept.)
# Entries untouched for two weeks are pruned on the way in. Only on native
# Linux, with NURL_CACHE not 0, and never in coverage mode, whose
# instrumentation flags would otherwise need to join the key.
OBJ_CACHE_DIR=""
if [ -n "$LTO_CACHED" ] && [ -z "$COVERAGE_FLAGS" ] && [ -n "$PROBE_CACHE" ] && command -v sha256sum >/dev/null 2>&1; then
    OBJ_CACHE_DIR="${NURL_CACHE_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/nurl}/objs"
    mkdir -p "$OBJ_CACHE_DIR" 2>/dev/null || OBJ_CACHE_DIR=""
    if [ -n "$OBJ_CACHE_DIR" ]; then
        find "$OBJ_CACHE_DIR" -type f -mtime +14 -exec rm -f {} + 2>/dev/null || true
        # …and the cache stays under $NURL_OBJ_CACHE_MB (default 2048):
        # the least recently used objects go first. Checked at most once
        # an hour (a stamp file), so a build does not list 20 000 files.
        # The same pass drops probe results nobody has used for two
        # weeks (every compiler rebuild keys a new one) and the ThinLTO
        # cache's pre-`thinlto-a64` directory, which nothing reads now.
        _oc_root="${OBJ_CACHE_DIR%/objs}"
        _oc_stamp="$_oc_root/.prune-stamp"
        if [ -z "$(find "$_oc_stamp" -mmin -60 2>/dev/null)" ]; then
            touch "$_oc_stamp" 2>/dev/null || true
            _oc_cap=$(( ${NURL_OBJ_CACHE_MB:-2048} * 1048576 ))
            find "$OBJ_CACHE_DIR" -type f -name '*.o' -printf '%T@ %s %p\n' 2>/dev/null | sort -rn |
                awk -v cap="$_oc_cap" '{ t += $2; if (t > cap) { $1 = ""; $2 = ""; sub(/^  /, ""); print } }' |
                while IFS= read -r _oc_f; do rm -f -- "$_oc_f"; done
            find "$_oc_root" -maxdepth 1 -type f -name 'probes*.*' -mtime +14 -exec rm -f {} + 2>/dev/null || true
            [ -d "$_oc_root/thinlto" ] && rm -rf -- "$_oc_root/thinlto" 2>/dev/null || true
        fi
    fi
fi
# cc_c <src.ll> <out.o> — one module, with $CC_FLAGS (below).
cc_c() {
    if [ "$ONE_PASS" -eq 1 ]; then
        # shellcheck disable=SC2086
        cc_run $CC_FLAGS -Xclang -mlink-builtin-bitcode -Xclang "$RUNTIME_HOT" $QUIET_FLAGS -c "$1" -o "$2"
    else
        # shellcheck disable=SC2086
        cc_run $CC_FLAGS $QUIET_FLAGS -c "$1" -o "$2"
    fi
}
# cc_c_cached <src.ll> <out.o> — the same through the cache. $CC_FLAGS are part of
# the key, and in one pass the bodies that are linked in.
cc_c_cached() {
    if [ -n "$OBJ_CACHE_DIR" ]; then
        _ck="$( { sha256sum < "$1"; [ "$ONE_PASS" -eq 1 ] && sha256sum < "$RUNTIME_HOT"; echo "$CC_FLAGS ${PROBE_CACHE##*.}"; } | sha256sum | cut -d' ' -f1)"
        _hit="$OBJ_CACHE_DIR/$_ck.o"
        if [ -f "$_hit" ] && cp "$_hit" "$2" 2>/dev/null; then
            touch "$_hit" 2>/dev/null || true
            return 0
        fi
        cc_c "$1" "$2" || return 1
        # Populate via temp-then-rename so a concurrent build never
        # copies a half-written object; failing to populate is not a
        # build failure.
        { cp "$2" "$_hit.$$" 2>/dev/null && mv "$_hit.$$" "$_hit" 2>/dev/null; } || rm -f "$_hit.$$" 2>/dev/null || true
        return 0
    fi
    _src="$1"
    if [ "$ZIG_STAMP" = "1" ]; then
        _src="$LINK_STAGE/$(basename "$1")"
        zig_stamp "$1" "$_src" || return 1
    fi
    cc_c "$_src" "$2"
}

if [ "$SPLIT_N" -gt 0 ] && [ "$ONE_PASS" -eq 1 ]; then
    echo "[2/2] $LLFILE → $OUTBASE  (-O3 one pass ×$SPLIT_N${LTO_CACHED:-}${EXTRA_LIBS:+ $EXTRA_LIBS})"
elif [ "$SPLIT_N" -gt 0 ]; then
    echo "[2/2] $LLFILE → $OUTBASE  ($OPT -flto=thin ×$SPLIT_N${LTO_CACHED:-}${EXTRA_LIBS:+ $EXTRA_LIBS})"
elif [ "$ONE_PASS" -eq 1 ]; then
    echo "[2/2] $LLFILE → $OUTBASE  (-O3 one pass${LTO_CACHED:-}${EXTRA_LIBS:+ $EXTRA_LIBS})"
else
    echo "[2/2] $LLFILE → $OUTBASE  ($OPT${LTO_FLAG:+ $LTO_FLAG}${LTO_CACHED:-}${DEBUG_FLAGS:+ $DEBUG_FLAGS}${COVERAGE_FLAGS:+ $COVERAGE_FLAGS}${SAN_LINK_FLAGS:+ $SAN_LINK_FLAGS}${EXTRA_LIBS:+ $EXTRA_LIBS})"
fi
# An LTO link is not optional: stdlib/runtime.o is compiled with
# -flto=thin (build.sh) and therefore carries LLVM bitcode instead of
# native code. The matching link-time flag here drives the LTO
# pipeline. Only the thin flavour inlines runtime functions (nurl_free,
# nurl_alloc, nurl_print, …) across the runtime ↔ user-code boundary: a
# full `-flto` link accepts the thin bitcode but optimises it apart from
# the program. Which one is used depends on the ThinLTO default above
# and whether the module was split.
#
# `-Wl,--as-needed` drops DT_NEEDED entries for any auto-linked library
# the program does not actually reference a symbol from — so a program
# that imports nothing DB-related never inherits libpq/libsqlite3 just
# because the build machine had them. Positional: it must precede the
# `-l` libraries to govern them.
ZIG_OPT_FIX=""
[ "$USING_ZIG" = "1" ] && ZIG_OPT_FIX="-Xclang $OPT"
# What a module is compiled with (cc_c): to thin bitcode, or in one pass to machine
# code. (-O3 there, as the thin link's code generation is; each function on a
# 64-byte line for the reason given above.)
# (A part of a split program keeps what other parts may name: each global in a
# section of its own, so that the link drops those that none does.)
# (-Xclang -O3: zig drops the -O of an IR input, see ZIG_BIN above.)
CC_FLAGS="$OPT $ZIG_OPT_FIX -flto=thin $OPAQUE_FLAGS"
if [ "$ONE_PASS" -eq 1 ]; then
    CC_FLAGS="-O3 -Xclang -O3 -ffunction-sections -mllvm -align-all-functions=6 $OPAQUE_FLAGS"
    if [ "$SPLIT_N" -gt 0 ]; then CC_FLAGS="$CC_FLAGS -fdata-sections"; fi
fi
CERT_OBJ=""
CERT_CC_BASE=""
CERT_CC_FLAGS=""
if [ "$CERTIFY" -eq 1 ] && [ "$USING_ZIG" != "1" ] && [ "$DEBUG_INFO" -eq 0 ] \
   && [ "$COVERAGE" -eq 0 ] && [ "$SAN" = 0 ] && [ -z "$NURLC_DIAG" ]; then
    # B.bind (AGORA-1017): compile the single LLVM IR module deterministically
    # via stdin (`-x ir -`) into an object file whose sha256 `nurl-cert verify
    # --binary` can reproduce byte for byte from the bundle's `Program.ll`.
    # nurl-cert compiles the program again itself and binds the IR only if
    # it is these bytes, so it is given nurlc's target switch too
    # (`--nurlc-target`, below): on every host the object is bound.
    CERT_OBJ="$LINK_STAGE/cert.o"
    CERT_CC_BASE="$(basename "$CLANG")"
    # shellcheck disable=SC2086
    CERT_CC_FLAGS="$(echo $OPT $LTO_FLAG $OPAQUE_FLAGS $QUIET_FLAGS)"
    # shellcheck disable=SC2086
    cc_run $CERT_CC_FLAGS -c -x ir - -o "$CERT_OBJ" < "$LLFILE"
    # shellcheck disable=SC2086
    cc_run $OPT $LTO_FLAG $LTO_TUNE_FLAGS $LINK_LEAN $OPAQUE_FLAGS $QUIET_FLAGS "$CERT_OBJ" "$RUNTIME_TO_LINK" $EXTRA_OBJS -o "$LINK_OUTPUT" -lm -lpthread $DL_LIB $EXTRA_LIBS
elif [ "$ONE_PASS" -eq 1 ] && [ "$SPLIT_N" -eq 0 ]; then
    cc_c_cached "$LLFILE" "$OUTBASE.__cc.o" || { rm -f "$OUTBASE.__cc.o"; exit 1; }
    # shellcheck disable=SC2086
    cc_run $LINK_LEAN "$OUTBASE.__cc.o" "$RUNTIME_NATIVE" $EXTRA_OBJS -o "$LINK_OUTPUT" -lm -lpthread $DL_LIB $EXTRA_LIBS || { rm -f "$OUTBASE.__cc.o"; exit 1; }
    rm -f "$OUTBASE.__cc.o"
elif [ "$SPLIT_N" -gt 0 ]; then
    # Lower the parts at once, then thin-link them. `-flto=thin` stands
    # in for `-flto`: runtime.o's bitcode still needs an LTO link, and
    # ThinLTO's summaries carry inlining across the parts and across the
    # runtime ↔ user-code boundary — most of what one full-LTO module
    # was doing, though measurably not all of it (see the note above).
    # Its backend is parallel too, so the link is faster than the
    # full-LTO one it replaces even before the parallel -c.
    # The parts by index, 0 to N-1 in the order nurlc wrote them, not by
    # a glob: a readdir can miss one while other files come and go in the
    # same directory (FreeBSD UFS; Agora #234), and a part missed here is
    # code missing from the binary ("undefined symbol: main").
    set --
    SPLIT_PIDS=""
    _k=0
    while [ -f "$OUTBASE.$_k.ll" ]; do
        _part="$OUTBASE.$_k.ll"
        _pobj="$OUTBASE.$_k.o"
        set -- "$@" "$_pobj"
        cc_c_cached "$_part" "$_pobj" &
        SPLIT_PIDS="$SPLIT_PIDS $!"
        _k=$((_k + 1))
    done
    SPLIT_RC=0
    for _pid in $SPLIT_PIDS; do
        wait "$_pid" || SPLIT_RC=1
    done
    if [ "$SPLIT_RC" -ne 0 ]; then
        echo "ERROR: lowering a module part failed (parts left in $OUTBASE.N.ll)" >&2
        exit 1
    fi
    if [ "$ONE_PASS" -eq 1 ]; then
        # shellcheck disable=SC2086
        cc_run $LINK_LEAN "$@" "$RUNTIME_NATIVE" $EXTRA_OBJS -o "$LINK_OUTPUT" -lm -lpthread $DL_LIB $EXTRA_LIBS
    else
        # shellcheck disable=SC2086
        cc_run $OPT $ZIG_OPT_FIX -flto=thin $LTO_TUNE_FLAGS $LINK_LEAN $OPAQUE_FLAGS $QUIET_FLAGS "$@" "$RUNTIME_TO_LINK" $EXTRA_OBJS -o "$LINK_OUTPUT" -lm -lpthread $DL_LIB $EXTRA_LIBS
    fi
    # The parts are an artifact of how the link was parallelised; the
    # documented one is $LLFILE, which still holds the whole module.
    _k=0
    while [ -e "$OUTBASE.$_k.ll" ]; do rm -f -- "$OUTBASE.$_k.ll"; _k=$((_k + 1)); done
    rm -f -- "$@"
elif [ -n "$OBJ_CACHE_DIR" ]; then
    # Cached-path variant of the one-shot below: compile the module
    # through the object cache first, then link the (possibly copied)
    # bitcode object. Byte-identical inputs skip the -O2 pipeline
    # entirely on a rebuild.
    cc_c_cached "$LLFILE" "$OUTBASE.__cc.o"
    # shellcheck disable=SC2086
    cc_run $OPT $ZIG_OPT_FIX $LTO_FLAG $LTO_TUNE_FLAGS $LINK_LEAN $OPAQUE_FLAGS $QUIET_FLAGS $DEBUG_FLAGS $SAN_LINK_FLAGS "$OUTBASE.__cc.o" "$RUNTIME_TO_LINK" $EXTRA_OBJS -o "$LINK_OUTPUT" -lm -lpthread $DL_LIB $EXTRA_LIBS
    rm -f "$OUTBASE.__cc.o"
else
    # An LTO-flavoured link is required because stdlib/runtime.o is
    # compiled with -flto=thin (build.sh) and therefore carries LLVM
    # bitcode instead of native code.
    # shellcheck disable=SC2086
    LINK_INPUT="$LLFILE"
    if [ "$COVERAGE" -eq 1 ]; then LINK_INPUT="$LINK_STAGE/module.ll"; fi
    if [ "$ZIG_STAMP" = "1" ]; then
        LINK_INPUT="$LINK_STAGE/program.ll"
        zig_stamp "$LLFILE" "$LINK_INPUT"
    fi
    cc_run $OPT $ZIG_OPT_FIX $LTO_FLAG $LTO_TUNE_FLAGS $LINK_LEAN $OPAQUE_FLAGS $QUIET_FLAGS $DEBUG_FLAGS $COVERAGE_FLAGS $SAN_LINK_FLAGS "$LINK_INPUT" "$RUNTIME_TO_LINK" $EXTRA_OBJS -o "$LINK_OUTPUT" -lm -lpthread $DL_LIB $EXTRA_LIBS
fi

if [ ! -f "$LINK_OUTPUT" ] || [ ! -s "$LINK_OUTPUT" ] || [ ! -x "$LINK_OUTPUT" ]; then
    echo "ERROR: linker did not produce a complete executable: $LINK_OUTPUT" >&2
    exit 1
fi
# The last word on NURL_SAN=1: a binary without the ASan runtime would
# run a use-after-free "clean", so it is not published.
if [ "${NURL_SAN:-0}" = "1" ] && ! has_asan "$LINK_OUTPUT"; then
    echo "ERROR: NURL_SAN=1, but $CLANG linked a program without AddressSanitizer." >&2
    echo "       NURL_SAN=1 needs a clang with compiler-rt; set CLANG=/path/to/clang." >&2
    exit 1
fi
# Publish only companions actually generated by this invocation. Save old
# versions until the executable rename commits the publication, so an error
# while publishing restores them through the exit trap.
for _suffix in gcno dSYM; do
    case "$_suffix" in
        gcno) _companion="$LINK_STAGE/coverage.gcno" ;;
        dSYM) _companion="$LINK_OUTPUT.dSYM" ;;
    esac
    if [ -e "$_companion" ]; then
        if [ -e "$OUTBASE.$_suffix" ] || [ -L "$OUTBASE.$_suffix" ]; then
            mv -f -- "$OUTBASE.$_suffix" "$LINK_STAGE/previous.$_suffix"
        else
            : > "$LINK_STAGE/created.$_suffix"
        fi
        mv -f -- "$_companion" "$OUTBASE.$_suffix"
    fi
done
mv -f -- "$LINK_OUTPUT" "$OUTBASE"
LINK_PUBLISHED=1

echo ""
echo "Done: $OUTBASE"

if [ "$CERTIFY" -eq 1 ]; then
    __cert="$(nurl_cert_bin)" || exit 1
    if [ -z "${NURL_FORMAL:-}" ] && [ -d "$SCRIPT_DIR/formal" ]; then export NURL_FORMAL="$SCRIPT_DIR/formal"; fi
    echo "Certifying: $OUTBASE.cert"
    # A child, not exec: the EXIT trap still cleans the link staging.
    __rc=0
    # nurlc's target switch, by name (nurl-cert compiles with the same one)
    __tgt=""
    case "$NURLC_CPU" in
        --target=aarch64) __tgt="aarch64" ;;
        --no-cpu-dispatch) __tgt="no-cpu-dispatch" ;;
    esac
    set --
    [ -n "$__tgt" ] && set -- --nurlc-target "$__tgt"
    if [ -n "$CERT_OBJ" ] && [ -f "$CERT_OBJ" ]; then
        "$__cert" certify "$SRCFILE" --binary "$OUTBASE" --llvm-ir "$LLFILE" --obj "$CERT_OBJ" --cc "$CERT_CC_BASE" --cc-flags "$CERT_CC_FLAGS" --out "$OUTBASE.cert" --nurlc "$NURLC" "$@" || __rc=$?
    else
        "$__cert" certify "$SRCFILE" --binary "$OUTBASE" --out "$OUTBASE.cert" --nurlc "$NURLC" "$@" || __rc=$?
    fi
    exit "$__rc"
fi
