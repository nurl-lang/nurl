#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# Dual-licensed under MIT (LICENSE-MIT) or Apache-2.0 (LICENSE-APACHE) at your option.
# ============================================================
#  build.sh — bootstrap the NURL compiler and run the test
#             suite.  On full success, prints a single line:
#
#                 BUILD SUCCESS & TESTS PASSED
#
#  On any failure, the full build log or test-runner diff is
#  printed so the cause is visible.
#
#  Flags:
#    --no-tests  Skip the test suite at the end (Docker images, CI
#                stages that test elsewhere). Bootstrap fixed point
#                still has to hold or the build fails.
#    --refresh-bootstrap
#                Copy `compiler/nurlc.nu` → `compiler/nurlc_lastgood.nu`
#                and regenerate `compiler/nurlc_lastgood.ll` from it
#                using the EXISTING `build/nurlc`. Required when a
#                grammar / runtime-ABI change leaves the committed
#                bootstrap snapshot unable to compile current nurlc.nu.
#                The build then proceeds normally with the new
#                snapshot. Commit both `.nu` and `.ll` files together.
#    --no-corpus Run the checks beside the corpus (compiler/tests/*.sh) and
#                not the corpus: for a CI shard.
#    --quick     Link one compiler, stage 1, from parallel parts, and keep it
#                once the fixed point holds. The link is most of a build
#                (228 s on four cores, 42 s in parts); the compiler retires
#                about 1 % more instructions. For test jobs and work on the
#                tree; a compiler that is shipped or measured is built
#                without it.
#    --san       Build runtime.o + every stage binary with
#                AddressSanitizer for generated memory accesses and
#                ASan + UndefinedBehaviorSanitizer for the C runtime.
#                It does not add source-level UBSan checks to NURL IR;
#                see docs/BUILDING.md for the coverage boundaries. Exports
#                NURL_SAN=1 so run_tests.sh / nurl.sh / tools build
#                scripts pick up the same flags transparently.
#                Leak checking is a separate gate: tools/leakgate.sh
#                for the compiler, LSAN_DETECT_LEAKS=1 with
#                run_san_tests.sh for selected cleanup tests.
# ============================================================
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

# The library this build compiles against, and the corpus tests, is this
# checkout's stdlib/: nurlc resolves every `stdlib/…` import in
# $NURL_STDLIB and trusts no other tree (AGORA-1050). Set, not defaulted,
# so a user-wide NURL_STDLIB naming an installed toolchain cannot stand in
# for the checkout's library.
export NURL_STDLIB="$SCRIPT_DIR"

# Wire up the version-controlled git hooks (idempotent; only in a work-tree
# checkout). The pre-commit hook keeps staged .nu files nurlfmt-canonical.
if [[ -d .githooks ]] && git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    if [[ "$(git config --local core.hooksPath 2>/dev/null || true)" != ".githooks" ]]; then
        git config --local core.hooksPath .githooks 2>/dev/null || true
    fi
fi

# The hole-probe table, formal/corpus/map.tsv: generated from the probes'
# `// map:` lines, never committed (Agora #307), and read by nurl_docs (the
# nurl-mcp and nurlapi tests) and the docs tree. Written before anything
# reads it, by a POSIX script: this build needs no Python.
if ! sh tools/fuzz/holes/map.sh --write; then
    echo "build.sh: a probe's \`// map:\` line is malformed (python3 tools/fuzz/holes/map.py --lint says which)" >&2
    exit 1
fi

# Wall-clock timers (bash $SECONDS, integer). BUILD_T0 marks the start of
# the whole build; TEST_T0 is set just before the test runner. fmt_dur
# renders seconds as "1m 20s" / "12s" for the summary line.
BUILD_T0=$SECONDS
fmt_dur() {
    local s=$1
    if (( s >= 60 )); then printf '%dm %02ds' $(( s / 60 )) $(( s % 60 ))
    else printf '%ds' "$s"; fi
}

RUN_TESTS=1
RUN_CORPUS=1
SAN=0
QUICK=0
REFRESH_BOOTSTRAP=0
while [[ $# -gt 0 ]]; do
    case "$1" in
        --no-tests)          RUN_TESTS=0; shift ;;
        --no-corpus)         RUN_CORPUS=0; shift ;;
        --san)               SAN=1; shift ;;
        --quick)             QUICK=1; shift ;;
        --refresh-bootstrap) REFRESH_BOOTSTRAP=1; shift ;;
        *) echo "unknown arg: $1" >&2; exit 2 ;;
    esac
done

# Sanitized builds skip the standard baseline-diff test runner — the
# baseline assumes plain output, and sanitizer reports would balloon
# it. The dedicated runner ./compiler/tests/run_san_tests.sh handles
# the sanitized corpus separately.
if (( SAN == 1 )); then
    RUN_TESTS=0
fi

# Sanitizer toolchain. -fno-omit-frame-pointer keeps stack traces
# readable; -fno-sanitize-recover=all turns soft UBSan diagnostics into
# hard fail-on-detection (so a single overflow exits the test binary
# instead of just printing to stderr). Use-after-scope instrumentation
# applies to the C runtime; NURL IR does not yet describe lexical stack
# lifetimes. ASan's distinct stack-use-after-return check is tested separately.
SAN_CFLAGS=""
SAN_LDFLAGS=""
SAN_NURL_FLAGS=""
if (( SAN == 1 )); then
    SAN_CFLAGS="-fsanitize=address,undefined -fsanitize-address-use-after-scope -fno-omit-frame-pointer -fno-sanitize-recover=all"
    SAN_LDFLAGS="-fsanitize=address,undefined"
    SAN_NURL_FLAGS="--sanitize-address"
    # LTO and sanitizers are theoretically compatible but in practice
    # clang's combination produces opaque link-time diagnostics for
    # NURL's pattern of cross-module function pointers. Disable LTO in
    # sanitized builds — the runtime/user-code inline win we lose isn't
    # the point of a san run anyway (we're after correctness, not perf).
    NO_LTO_IN_SAN=1
    export NURL_SAN=1
    # Build instrumentation and leak acceptance are separate gates. The
    # current compiler must pass tools/leakgate.sh with zero leaks;
    # run_san_tests.sh enables LSan for selected cleanup fixtures. The
    # full corpus also contains short examples that omit cleanup.
    #
    # These sanitizer memory limits originated before the compiler's
    # ownership cleanup. Keep their scope explicit: they bound quarantine,
    # allocation backtraces and redzones during bootstrap only. A smaller
    # quarantine changes the use-after-free detection window; it is not an
    # equivalent coverage guarantee. Corpus runs use their own defaults.
    #
    # intercept_strstr=0: ASan's strstr measures the whole text behind the
    # place it starts at, on every call. The compiler finds each function of
    # its 39 MB module that way (__dce_index), so the interceptor made one
    # self-compile quadratic: 220 s for 30 s. The module's end was checked
    # when its length was taken.
    export ASAN_OPTIONS="detect_leaks=0:abort_on_error=0:halt_on_error=0:print_stacktrace=1:quarantine_size_mb=4:malloc_context_size=2:max_redzone=16:intercept_strstr=0"
    export UBSAN_OPTIONS="print_stacktrace=1:halt_on_error=0"
else
    NO_LTO_IN_SAN=0
fi

# Helper that mints the right `-flto` or `-fno-lto` flag depending on
# sanitizer mode. Used in every clang invocation that compiles or links
# runtime.o-consuming code.
if (( NO_LTO_IN_SAN == 1 )); then
    LTO_FLAG=""
    RT_LTO_FLAG=""
else
    LTO_FLAG="-flto"
    # On Linux, runtime.o itself is THIN bitcode: a ThinLTO module carries
    # a summary on top of ordinary bitcode. GNU ld/gold's LLVMgold plugin
    # accepts it in a full `-flto` link, but optimises it apart from the
    # full-LTO module there — nothing of the runtime inlines into the
    # program. nurl.sh pairs it with `-flto=thin`, which inlines across
    # the boundary and can also cache its backend codegen: what lets
    # nurl.sh skip re-lowering the runtime on every single build (see the
    # ThinLTO cache section there). The stage links here stay full: the
    # one runtime call whose inlining paid (nurl_free's NULL test) is
    # defined in the module itself (emit_header), and merging the rest
    # measured no faster for a 50% longer link.
    #
    # NOT on macOS: ld64's libLTO aborts on the thin/full mix ("LLVM
    # ERROR: Unexistent dir" out of the stage0 link), and nurl.sh's
    # cached path is Linux-only anyway — so Darwin keeps the plain
    # full-LTO runtime it always had.
    if [ "$(uname -s)" = "Linux" ]; then
        RT_LTO_FLAG="-flto=thin"
    else
        RT_LTO_FLAG="-flto"
    fi
fi

mkdir -p "$SCRIPT_DIR/build/logs"
LOG="$(mktemp "$SCRIPT_DIR/build/logs/build.XXXXXX")"
trap 'echo "Build log: $LOG"' EXIT

fail() {
    echo "BUILD FAILED: $1"
    echo "===================================================="
    cat "$LOG"
    exit 1
}

log()  { echo "$*" >> "$LOG"; }
step() {
    local label="$1"; shift
    log ""
    log "[$label] $*"
    "$@" >> "$LOG" 2>&1 || fail "$label"
}

# ── Locate clang ─────────────────────────────────────────────
# $CLANG wins when set, so a host whose default clang is unusable (an
# Apple clang that cannot read opaque pointers — see the probe below)
# can be pointed at a real LLVM without editing anything.
CLANG="${CLANG:-clang}"
if ! command -v "$CLANG" &>/dev/null; then
    for candidate in /usr/lib/llvm/bin/clang /usr/local/bin/clang; do
        if [ -x "$candidate" ]; then CLANG="$candidate"; break; fi
    done
    if ! command -v "$CLANG" &>/dev/null; then
        echo "ERROR: clang not found"; exit 1
    fi
fi

step "clang version" "$CLANG" --version

# ── Can this clang read the IR nurlc emits? ──────────────────
# nurlc emits opaque pointers (`ptr`), the LLVM default since 15, and
# the toolchain has always gated on that by reading the major version out
# of `clang --version`. That gate is wrong on exactly one platform, and
# it is the one macOS users have: `Apple clang version 15.0.0` is NOT
# upstream LLVM 15 — Apple's numbering is its own, and Xcode 15.4's
# clang parses `ptr` only under an explicit flag. So the version check
# passed, the build proceeded, and stage0 died inside LLVM's IR parser
# with "expected type" and a .ll line number — a diagnostic about our
# bootstrap snapshot, for what is actually a toolchain-too-old problem.
#
# Ask the compiler what it can do instead of what it is called: hand it
# a declaration and see. Plain first, then under the cc1 flag that turns
# opaque pointers on for the transitional LLVM releases. A clang that
# can do neither cannot build NURL at all, and says so here rather than
# 200 lines into a build log.
#
# The probe's shape is load-bearing. `declare void @f(ptr)` ALONE parses
# on the very Apple clang this exists to catch, because LLVM 15 picks a
# module's pointer mode from what it sees first — `ptr` first and the
# module is opaque, and all is well. nurlc emits BOTH spellings in one
# module (`declare void @nurl_journal_push_drop(i8*, ptr)` is line 71 of
# the bootstrap snapshot), so `i8*` pins the module to typed mode and the
# `ptr` after it is a parse error. A probe that does not mix them reports
# a capability the real IR does not get. Mirror what nurlc emits.
#
# The file's `.ll` suffix is what says "LLVM IR", not `-x ir`: zig cc
# (0.17 and later) rejects `-x ir` with "language not recognized", so a
# CLANG that is a `zig cc` wrapper failed this probe on IR it reads fine.
# Every clang and zig cc infers IR from the suffix.
OPAQUE_FLAGS=""
_probe_ll="build/.opaque_probe.$$.ll"
printf 'declare void @nurl_opaque_probe(i8*, ptr)\n' > "$_probe_ll"
if ! "$CLANG" -c "$_probe_ll" -o /dev/null >/dev/null 2>&1; then
    if "$CLANG" -Xclang -opaque-pointers -c "$_probe_ll" -o /dev/null >/dev/null 2>&1; then
        OPAQUE_FLAGS="-Xclang -opaque-pointers"
    else
        rm -f "$_probe_ll"
        {
            echo "ERROR: $CLANG cannot parse the LLVM IR nurlc emits."
            echo "       nurlc uses opaque pointers (\`ptr\`), the LLVM default since 15."
            echo "       This clang rejects them even with -Xclang -opaque-pointers, so it"
            echo "       predates the feature entirely."
            echo "       Version reported: $("$CLANG" --version 2>/dev/null | head -1)"
            echo ""
            echo "       Note that Apple's version numbers are not upstream LLVM's —"
            echo "       'Apple clang 15' is not LLVM 15. On macOS install a real LLVM:"
            echo "         brew install llvm && export CLANG=\"\$(brew --prefix llvm)/bin/clang\""
            echo "       Elsewhere, install clang 15 or newer and set CLANG=/path/to/clang."
        } >&2
        exit 1
    fi
fi
rm -f "$_probe_ll"

mkdir -p build

# ── HTTP transport ───────────────────────────────────────────
# The HTTP client is pure NURL now (stdlib/ext/http_pure.nu over the
# libc TCP socket + the pure TLS stack); no libcurl, no link flag.
rm -f stdlib/runtime.curl
CURL_CFLAGS=""
CURL_LIBS=""

# ── libssl: REMOVED (§8 P4) ──────────────────────────────────
# All TLS — client AND server, handshake + record layer + X.509 — is
# now pure NURL (stdlib/std/tls.nu, tls_server.nu, and the crypto in
# stdlib/std/*). The runtime no longer touches OpenSSL, so the default
# build links neither -lssl nor -lcrypto and NURL_HAVE_OPENSSL is never
# defined. The dead #ifdef NURL_HAVE_OPENSSL blocks in runtime.c are
# retained only as historical reference and compile out unconditionally.
OPENSSL_CFLAGS=""
OPENSSL_LIBS=""
rm -f stdlib/runtime.openssl

# ── libsqlite3 detection ─────────────────────────────────────
# Same pattern as libcurl / openssl. With sqlite3 present, the
# runtime's `nurl_sqlite_*` bridge compiles in; without it, the
# symbols still exist but every call returns SqliteUnsupported and
# the link line skips -lsqlite3.
SQLITE3_CFLAGS=""
SQLITE3_LIBS=""
if pkg-config --exists sqlite3 2>/dev/null; then
    SQLITE3_CFLAGS="-DNURL_HAVE_SQLITE3 $(pkg-config --cflags sqlite3)"
    SQLITE3_LIBS="$(pkg-config --libs sqlite3)"
    echo 1 > stdlib/runtime.sqlite3
    log "[info] sqlite3 detected — SQLite FFI enabled"
else
    rm -f stdlib/runtime.sqlite3
    log "[info] sqlite3 not found — stdlib/ext/sqlite.nu will return SqliteUnsupported"
fi

# ── libpq: removed (§8 P5) ───────────────────────────────────
# PostgreSQL is served by the pure-NURL `psql` package (packages/psql),
# which needs no libpq and no OpenSSL. The former libpq FFI wrapper
# (stdlib/ext/postgres.nu) and its -lpq link were dropped; clean up any
# stale sentinel from an earlier build.
rm -f stdlib/runtime.pq

# ── DEFLATE / gzip / zlib ───────────────────────────────────
# stdlib/ext/compress.nu (zlib_*, gzip_*, raw_deflate/inflate_*) and
# zip/tar are pure NURL over stdlib/std/deflate.nu now — no libz, no link
# flag.
rm -f stdlib/runtime.z
ZLIB_CFLAGS=""
ZLIB_LIBS=""

# stdlib/ext/compress.nu's zstd_* is pure NURL over stdlib/std/zstd.nu
# now — no libzstd, no link flag, and no sentinel to gate the module on.
rm -f stdlib/runtime.zstd
ZSTD_LIBS=""

# ── libopus detection ──────────────────────────────────────
# pttvoice/opus.nu binds libopus directly (& `opus` @ …, no runtime.c bridge).
# Drop the sentinel the nurlc FFI-lib check looks for; nurl.sh auto-links -lopus
# when the symbols appear. libopus ships no unversioned .so on Debian, so accept
# either pkg-config or the bare soname.
if pkg-config --exists opus 2>/dev/null || [ -e /usr/lib/x86_64-linux-gnu/libopus.so.0 ] || [ -e /usr/lib/libopus.so.0 ]; then
    echo 1 > stdlib/runtime.opus
    log "[info] libopus detected — Opus codec FFI enabled"
else
    rm -f stdlib/runtime.opus
    log "[info] libopus not found — pttvoice audio codec unavailable"
fi

# ── ALSA (libasound) detection ─────────────────────────────
# pttvoice/audio.nu captures/plays PCM via the ALSA snd_pcm_* API.
if pkg-config --exists alsa 2>/dev/null || [ -e /usr/lib/x86_64-linux-gnu/libasound.so.2 ] || [ -e /usr/lib/libasound.so.2 ]; then
    echo 1 > stdlib/runtime.asound
    log "[info] ALSA detected — pttvoice audio I/O enabled"
else
    rm -f stdlib/runtime.asound
    log "[info] ALSA not found — pttvoice audio I/O unavailable"
fi

# ── CUDA driver + NVRTC sentinels (ALWAYS on — stub-backed) ─
# packages/gpu binds the CUDA Driver API (& `cuda` @ cu…) and NVRTC
# (& `nvrtc` @ nvrtc…) directly — NO runtime.c bridge. These are the two
# FFI libs with FALLBACK STUB OBJECTS (stdlib/{cuda,nvrtc}_stubs.o):
# nurl.sh links the real library when the host has it and the stubs when
# it doesn't, so a program referencing cu*/nvrtc* symbols ALWAYS links and
# loads — every stubbed call returns an error and packages/gpu falls back
# to its CPU backend. The compile-time sentinel therefore must not depend
# on the BUILD machine: a release archive assembled on a GPU-less CI
# runner used to ship without runtime.cuda, and the installed nurlc then
# refused to compile gpu-dependent packages on every machine, GPU or not.
# Stub-backed libs get an unconditional sentinel; the probe below is
# informational only (which flavour THIS host would link right now).
echo 1 > stdlib/runtime.cuda
echo 1 > stdlib/runtime.nvrtc
if [ -e /usr/lib/x86_64-linux-gnu/libcuda.so ] || ldconfig -p 2>/dev/null | grep -q 'libcuda\.so '; then
    log "[info] CUDA driver (libcuda) detected — GPU compute runs on the real driver"
else
    log "[info] CUDA driver not found — cu* links against stubs; packages/gpu uses its CPU backend"
fi
if pkg-config --exists nvrtc 2>/dev/null || [ -e /usr/lib/x86_64-linux-gnu/libnvrtc.so ] || ldconfig -p 2>/dev/null | grep -q 'libnvrtc\.so '; then
    log "[info] NVRTC detected — runtime CUDA-C→PTX kernel compilation enabled"
else
    log "[info] NVRTC not found — nvrtc* links against stubs (CUDA kernels need embedded PTX or the CPU backend)"
fi

# ── Xlib detection ─────────────────────────────────────────
# Programs that open a real GUI window bind libX11 directly (& `X11` @ X…,
# no runtime.c bridge — e.g. packages/yoloe's window preview). Drop the
# sentinel the nurlc FFI-lib check looks for; nurl.sh auto-links -lX11 only
# when an `@XOpenDisplay` reference appears AND libX11 probes link-able, so a
# headless/server build never grows an X dependency.
if pkg-config --exists x11 2>/dev/null || [ -e /usr/lib/x86_64-linux-gnu/libX11.so ] || ldconfig -p 2>/dev/null | grep -q 'libX11\.so '; then
    echo 1 > stdlib/runtime.X11
    log "[info] libX11 detected — GUI window FFI enabled"
else
    rm -f stdlib/runtime.X11
    log "[info] libX11 not found — GUI window display unavailable (terminal preview still works)"
fi

# ── Build stages ─────────────────────────────────────────────
# $RT_LTO_FLAG makes runtime.o emit LLVM bitcode (on Linux, thin bitcode
# — see the comment where it is minted) so vec/string/io FFI calls
# inline across the runtime ↔ user-code boundary at link time. A
# matching `-flto` or `-flto=thin` on every clang invocation that
# consumes runtime.o (this script, nurl.sh, compiler/tests/run_tests.sh,
# tools/*/build.sh) triggers the LTO link pipeline.
# Bake the toolchain version into runtime.o so `nurlc --version` /
# `nurlpkg --version` work. tools/version.sh is the single source of truth
# (git describe / CHANGELOG); the generated header is git-ignored and
# rebuilt every run. It lives in runtime.o, not nurlc.nu's IR, so the
# bootstrap fixed point and the committed snapshot never churn on a bump.
printf '#define NURL_VERSION "%s"\n' "$(bash tools/version.sh 2>/dev/null || echo v0.0.0)" > stdlib/nurl_version_gen.h

# stdlib/runtime.c is a thin aggregator (A9 split): it #includes
# stdlib/runtime_core.c (bootstrap core) then stdlib/runtime_ffi.c (stdlib
# FFI shims) into one translation unit, so this stays a single runtime.o.
# A bootstrap/no_std profile compiles stdlib/runtime_core.c on its own.
step "runtime"       bash -c "'$CLANG' -O2 $RT_LTO_FLAG $SAN_CFLAGS $CURL_CFLAGS $OPENSSL_CFLAGS $SQLITE3_CFLAGS $ZLIB_CFLAGS -c stdlib/runtime.c -o stdlib/runtime.o"

# ── A runtime for the compiler that links ────────────────────
# runtime.o above is LLVM bitcode from $CLANG, and bitcode reads forward
# only: an older LLVM cannot load what a newer one wrote ("Unknown
# attribute kind", "Invalid record"). The compiler that LINKS a program
# need not be this one — the bundled zig (its own LLVM), or a user's
# system clang older than the one that built the toolchain. So the
# runtime records who built it (runtime.cc, that compiler's
# `--version` line) and with which feature defines (runtime.cflags);
# nurl.sh links runtime.o when its compiler is the same one and
# otherwise a runtime that compiler built from the same source with the
# same defines. The two versions no longer constrain each other.
#
# When a zig is around (the release fetches one into vendor/zig before
# it builds), the runtime it needs is built here too and shipped, the
# Linux twin of build.bat's runtime.mingw.o:
# stdlib/runtime.<cksum of its --version line>.o.
#
# `-mcpu=baseline`: without a -target or -mcpu, `zig cc` compiles for the
# CPU it runs on — unlike clang, whose default is the generic x86-64.
# A runtime the release runner built that way carries the runner's
# features (AVX-512 on today's cloud hosts) into every program a user
# links, and those die with SIGILL on a CPU without them (v0.96.0's
# nurllama on a Haswell-E: vpermi2q in nurl_fstat_into).
#
# `-g0`: `zig cc` writes debug information unless told not to, where clang
# writes it when asked. Linked into a program it was most of it: `@ main →
# i { ^ 0 }` came out at 57 kB, and is 9 kB without. (A `-g` build of a
# program links a runtime of its own, runtime_debug.o.)
#
# `-pic-is-pie`: zig compiles what may go into a shared library, where clang
# compiles for a program: each use of a thread's own variable called for its
# address, 111 times in the runtime. (zig has no -fPIE; this is what one says
# to the compiler itself.)
#
# `-target <arch>-linux-gnu.$GLIBC_FLOOR`: without it zig compiles against
# this machine's glibc headers, and they put that glibc's newest names in
# the object — `__isoc23_strtoll` for strtoll since 2.38. The runtime is
# linked on the USER's machine, against the glibc found there, so one built
# on the release runner (2.39) made every program fail to link on anything
# older than 2.38: Debian 12, Ubuntu 22.04, Raspberry Pi OS bookworm. An
# object compiled against the floor links with the floor and with every
# newer glibc. What a newer glibc has and the floor lacks,
# runtime.<cksum>.compat.o supplies: nurl.sh links it on such a machine
# (runtime_glibc_compat.c). A host with another libc, an older glibc or
# another CPU makes no such archive and keeps the native target.
GLIBC_FLOOR=2.28   # as tools/relink-toolchain-portable.sh; RELEASING.md, "glibc floor"
printf '%s\n' "$CURL_CFLAGS $OPENSSL_CFLAGS $SQLITE3_CFLAGS $ZLIB_CFLAGS" > stdlib/runtime.cflags
"$CLANG" --version 2>/dev/null | head -1 > stdlib/runtime.cc
rm -f stdlib/runtime.[0-9]*.o stdlib/runtime.[0-9]*.hot.bc
# hot_bodies <out.hot.bc> <compiler…> — the runtime's functions that a program
# has in its own code, as bitcode with bodies and no definitions: what nurl.sh
# gives the compiler beside a program that it compiles in one pass and links with
# the runtime's machine code (runtime_hot.h). Of the same source and with the
# same switches as the runtime. (LLVM up to 16 passes them over when the program
# is IR, and says nothing. Such a compiler gets none, and links programs with the
# runtime's bitcode.) -Xclang: `zig cc` drops the -O of an IR input.
HOT_OS=0
case "$(uname -s)" in Linux|FreeBSD) HOT_OS=1 ;; esac
hot_bodies() {
    local out="$1"; shift
    "$@" -O2 -g0 -flto=thin -c stdlib/runtime_hot.c -o "$out" || return 1
    printf 'declare i64 @nurl_simd128_native()\ndefine i64 @p() {\n  %%r = call i64 @nurl_simd128_native()\n  ret i64 %%r\n}\n' > build/hot_probe.ll
    # shellcheck disable=SC2086
    if ! "$@" -O3 -Xclang -O3 -Xclang -mlink-builtin-bitcode -Xclang "$out" $OPAQUE_FLAGS -Wno-override-module \
            -S build/hot_probe.ll -o build/hot_probe.s 2>/dev/null || grep -q nurl_simd128_native build/hot_probe.s; then
        rm -f "$out"
    fi
    rm -f build/hot_probe.ll build/hot_probe.s
}
ZIG_RT=""
if [ -n "${NURL_BUNDLE_ZIG:-}" ] && [ -x "$NURL_BUNDLE_ZIG/zig" ]; then ZIG_RT="$NURL_BUNDLE_ZIG/zig"
elif [ -n "${NURL_ZIG:-}" ] && [ -x "$NURL_ZIG" ]; then ZIG_RT="$NURL_ZIG"
elif [ -x vendor/zig/zig ]; then ZIG_RT="$PWD/vendor/zig/zig"
fi
if [ -n "$ZIG_RT" ] && [ -z "$SAN_CFLAGS" ]; then
    _zig_cc_id="$("$ZIG_RT" cc --version 2>/dev/null | head -1)"
    if [ "$_zig_cc_id" != "$(cat stdlib/runtime.cc)" ]; then
        _zig_rt="stdlib/runtime.$(printf '%s' "$_zig_cc_id" | cksum | cut -d' ' -f1).o"
        _zig_floor=""
        _zig_def=""
        _zig_compat="${_zig_rt%.o}.compat.o"
        _host_glibc="$(getconf GNU_LIBC_VERSION 2>/dev/null | sed -n 's/^glibc //p' || true)"
        case "$(uname -s)-$(uname -m)" in
            Linux-x86_64|Linux-aarch64)
                if [ -n "$_host_glibc" ] && [ "$(printf '%s\n' "$GLIBC_FLOOR" "$_host_glibc" | sort -V | head -1)" = "$GLIBC_FLOOR" ]; then
                    _zig_floor="-target $(uname -m)-linux-gnu.$GLIBC_FLOOR"
                    _zig_def="-DNURL_GLIBC_FLOOR_BUILD"
                fi ;;
        esac
        step "runtime-zig" bash -c "'$ZIG_RT' cc -O2 -g0 $_zig_floor $_zig_def -mcpu=baseline -Xclang -pic-is-pie $RT_LTO_FLAG $CURL_CFLAGS $OPENSSL_CFLAGS $SQLITE3_CFLAGS $ZLIB_CFLAGS -c stdlib/runtime.c -o $_zig_rt"
        log "[info] runtime for $ZIG_RT ($_zig_cc_id): $_zig_rt${_zig_floor:+ ($_zig_floor)}"
        # Its machine code and its hot functions, for a program that this zig
        # compiles in one pass: as runtime.native.o and runtime.hot.bc are for
        # clang's. (-Xclang -O2: zig drops the -O of an IR input.)
        _zig_native="${_zig_rt%.o}.native.o"
        cp "$_zig_rt" build/runtime-zig.bc
        # shellcheck disable=SC2086
        step "runtime-zig-native" "$ZIG_RT" cc -O2 -Xclang -O2 -ffunction-sections -fdata-sections $_zig_floor -mcpu=baseline -Wno-override-module -c build/runtime-zig.bc -o "$_zig_native"
        rm -f build/runtime-zig.bc
        if (( HOT_OS == 1 )); then
            # shellcheck disable=SC2086
            step "runtime-zig-hot" hot_bodies "${_zig_rt%.o}.hot.bc" "$ZIG_RT" cc $_zig_floor -mcpu=baseline -Xclang -pic-is-pie
        fi
        # The gate for the -target above: the whole runtime links with the
        # floor's glibc and with this machine's, the compat object beside it
        # where nurl.sh puts it. Its machine code, whole: a ThinLTO link of
        # the bitcode drops what the program does not reach, and with it the
        # names that would be missing.
        if [ -n "$_zig_floor" ]; then
            # (an ELF object: a link of either kind takes it)
            # shellcheck disable=SC2086
            step "runtime-zig-compat" "$ZIG_RT" cc -O2 -g0 $_zig_floor -mcpu=baseline -c stdlib/runtime_glibc_compat.c -o "$_zig_compat"
            _host_compat=""
            if [ "$(printf '%s\n' 2.32 "$_host_glibc" | sort -V | head -1)" != 2.32 ]; then _host_compat="$_zig_compat"; fi
            printf 'int main(void) { return 0; }\n' > build/runtime-zig-gate.c
            # shellcheck disable=SC2086
            step "runtime-zig-glibc-$GLIBC_FLOOR" "$ZIG_RT" cc $_zig_floor build/runtime-zig-gate.c "$_zig_native" "$_zig_compat" -o build/runtime-zig-gate -lm -lpthread -ldl
            # shellcheck disable=SC2086
            step "runtime-zig-glibc-host" "$ZIG_RT" cc build/runtime-zig-gate.c "$_zig_native" $_host_compat -o build/runtime-zig-gate -lm -lpthread -ldl
        fi
        # The gate for the -mcpu above: the runtime runs on a processor
        # without AVX (tools/runtime_baseline.sh) — the function attributes in
        # the bitcode decide, not the CPU it is lowered on. With no
        # disassembler on the host the gate is skipped with a notice: the
        # -mcpu above still holds, this only checks it.
        if [ "$(uname -m)" = "x86_64" ]; then
            _rt_wide_rc=0
            _rt_wide="$(tools/runtime_baseline.sh "$_zig_native" 2>&1)" || _rt_wide_rc=$?
            if [ "$_rt_wide_rc" = 3 ]; then
                log "[info] runtime-zig-portable: $_rt_wide; the baseline-CPU check is skipped"
            elif [ "$_rt_wide_rc" != 0 ]; then
                log "$_rt_wide"
                log "[runtime-zig-portable] $_zig_rt does not run on a baseline x86-64"
                fail "runtime-zig-portable"
            fi
        fi
        rm -f build/runtime-zig-gate build/runtime-zig-gate.*
    fi
fi

# Under `-flto` the `runtime.o` above is LLVM bitcode, which a plain GNU
# `ld` cannot link. The LTO consumers (this script, nurl.sh, the test
# runner) pair it with `-flto` and are fine — but the playground's
# native-build endpoint links user IR with a stock `clang` + `ld` and
# needs a real ELF object. Emit `runtime.native.o` for that path: run
# codegen over the already-built bitcode (cheap — no C front-end re-run)
# so the feature defines stay identical to `runtime.o`. With LTO off
# `runtime.o` is already an ELF object, so just copy it.
#
# The bitcode goes in under a `.bc` name: that suffix is how the driver
# knows the input is LLVM IR. `-x ir stdlib/runtime.o` said the same to
# clang, but zig cc 0.17 rejects `-x ir`, and without it a `.o` input is
# an object to link, not IR to lower.
if [ -n "$LTO_FLAG" ]; then
    # A section per function: a link takes what the program calls and no more
    # (-Wl,--gc-sections).
    step "runtime-bc"     cp stdlib/runtime.o build/runtime.lto.bc
    step "runtime-native" "$CLANG" -O2 -ffunction-sections -fdata-sections $OPAQUE_FLAGS -c build/runtime.lto.bc -o stdlib/runtime.native.o
    rm -f build/runtime.lto.bc
else
    step "runtime-native" cp stdlib/runtime.o stdlib/runtime.native.o
fi

# …and the functions of it that a program has in its own code (hot_bodies). A
# sanitized runtime has none: nurl.sh links that one's programs in its own way.
rm -f stdlib/runtime.hot.bc
if [ -n "$LTO_FLAG" ] && (( HOT_OS == 1 && SAN == 0 )); then
    step "runtime-hot" hot_bodies stdlib/runtime.hot.bc "$CLANG"
fi

# CUDA / NVRTC fallback stubs. Plain ELF objects (no LTO) that nurl.sh links
# in place of -lcuda / -lnvrtc when those libraries are absent, so a program
# referencing packages/gpu still links + loads on a driverless host and falls
# back to the CPU backend. Cheap to always build; only linked when needed.
step "cuda-stubs"    "$CLANG" -O2 -fPIC -c stdlib/cuda_stubs.c  -o stdlib/cuda_stubs.o
step "nvrtc-stubs"   "$CLANG" -O2 -fPIC -c stdlib/nvrtc_stubs.c -o stdlib/nvrtc_stubs.o
step "cuda-stubs-check" tools/cuda_stubs_check.sh

# canvas.o: the window back-end. With SDL2 headers present that is SDL2
# (-DNURL_HAVE_SDL2), otherwise X11, whose library canvas.o loads when a
# program opens a window; macOS has only SDL2. A marker file
# (stdlib/canvas.sdl2) tells nurl.sh whether to link -lSDL2.
SDL2_INC=""
if   [ -f /usr/include/SDL2/SDL.h ]; then
    SDL2_INC="/usr/include"
elif pkg-config --exists sdl2 2>/dev/null; then
    # pkg-config gives us "-I/path/include/SDL2"; strip the -I and the
    # trailing /SDL2 so we can pass the parent directory.
    _sdl_cflags=$(pkg-config --cflags-only-I sdl2 | awk '{print $1}')
    SDL2_INC="${_sdl_cflags#-I}"
    SDL2_INC="${SDL2_INC%/SDL2}"
fi
if [ -n "$SDL2_INC" ]; then
    step "canvas"    "$CLANG" -O2 -c stdlib/canvas.c -DNURL_HAVE_SDL2 -I"$SDL2_INC" -o stdlib/canvas.o
    echo 1 > stdlib/canvas.sdl2
else
    step "canvas"    "$CLANG" -O2 -c stdlib/canvas.c -o stdlib/canvas.o
    rm -f stdlib/canvas.sdl2
    if [ "$(uname -s)" = Darwin ]; then
        log "[info] SDL2 not found — a program that opens a canvas window will fail to (brew install sdl2)"
    fi
fi
CLANG="$CLANG" step "canvas-check" tools/canvas_check.sh
# ── --refresh-bootstrap (optional, pre-clean) ────────────────────────
# When a grammar or runtime-ABI change leaves the committed
# `compiler/nurlc_lastgood.ll` unable to compile current nurlc.nu,
# the developer flips the snapshot forward by hand. Requires the
# CURRENT `build/nurlc` to exist (i.e. you've already built once
# before with the previous snapshot still functional).
if (( REFRESH_BOOTSTRAP == 1 )); then
    if [ ! -x build/nurlc ]; then
        echo "ERROR: --refresh-bootstrap requires an existing build/nurlc" >&2
        echo "       (run ./build.sh first to produce one)" >&2
        exit 1
    fi
    log "[refresh] cp compiler/nurlc.nu → compiler/nurlc_lastgood.nu"
    cp compiler/nurlc.nu compiler/nurlc_lastgood.nu
    step "refresh lastgood ir" \
        bash -c "./build/nurlc --sanitize-address compiler/nurlc_lastgood.nu > compiler/nurlc_lastgood.ll"
    log "[refresh] $(wc -l < compiler/nurlc_lastgood.ll) lines, $(wc -c < compiler/nurlc_lastgood.ll) bytes"
    log "[refresh] commit BOTH compiler/nurlc_lastgood.nu + .ll together"
fi

step "clean"         bash -c 'rm -f build/nurlc_lastgood.bin \
                          build/nurlc_self.ll build/nurlc_self \
                          build/nurlc_self2.ll build/nurlc_self2 \
                          build/nurlc_self.[0-9]*.ll build/nurlc_self.[0-9]*.o \
                          build/nurlc_self2.[0-9]*.ll build/nurlc_self2.[0-9]*.o'

# Stage 0: link the committed snapshot IR. No Python anywhere —
# the .ll was produced by a previous nurlc run and lives in the
# repo. clang picks the host triple automatically; the IR carries
# no `target triple` directive so the same .ll boots on
# Linux / macOS / Windows.
# dlopen/dlsym (runtime TLS resolves OpenSSL at runtime via dlopen) live in
# libdl on the glibc < 2.34 floor; link -ldl on Linux only (FreeBSD/macOS
# keep them in libc and have no separate libdl). --as-needed on the link
# drops it when unreferenced.
DL_LIB=""
case "$(uname -s)" in Linux) DL_LIB="-ldl" ;; esac

# `--as-needed` is GNU ld / lld spelling; Apple's ld64 rejects the flag
# outright rather than ignoring it, so a macOS host cannot use the same
# string. ld64's equivalent of "drop the libraries nothing referenced"
# is -dead_strip_dylibs, which prunes LC_LOAD_DYLIB the same way.
AS_NEEDED="-Wl,--as-needed"
case "$(uname -s)" in Darwin) AS_NEEDED="-Wl,-dead_strip_dylibs" ;; esac

# Hand the resolved toolchain down to every script this build drives —
# split_equivalence.sh, the tools/*/build.sh scripts, run_tests.sh. Each
# of them links NURL IR, so each of them needs the same four answers,
# and each used to work them out again (or hardcode them: `clang`,
# `-Wl,--as-needed` and `-ldl` were all literals in split_equivalence.sh
# until macOS CI ran it). Resolve once, export, let the children default
# to the environment. They keep their own fallbacks so they still run
# standalone.
export CLANG OPAQUE_FLAGS AS_NEEDED DL_LIB

# ── Parallel stage links ─────────────────────────────────────
# Lowering nurlc's own 3.2 MB of IR is ~11 s of single-threaded LLVM,
# and the bootstrap pays it three times. `nurlc --split=N` writes the
# same module as N independent ones (stdout still carries the whole
# thing, so the .ll the fixed-point check compares is unchanged), which
# lets N clangs run at once and ThinLTO put the cross-module inlining
# back. A sanitized build has no LTO, so it does without that inlining;
# what the N clangs save there is minutes. Stage 0 always takes the one
# module: it links the committed snapshot, which is one file by definition.
SPLIT_N="$(nproc 2>/dev/null || getconf _NPROCESSORS_ONLN 2>/dev/null || echo 4)"
(( SPLIT_N > 16 )) && SPLIT_N=16
(( SPLIT_N < 2 )) && SPLIT_N=0
# A --quick build optimises the parts it publishes: four a processor, for
# ThinLTO's backends each take one part, and the link waits for the largest
# (4 processors: 58 s with 4 parts, 42 s with 16).
if (( QUICK == 1 && SAN == 0 && SPLIT_N > 0 )); then
    SPLIT_N=$(( SPLIT_N * 4 )); (( SPLIT_N > 16 )) && SPLIT_N=16
fi
if (( SAN == 1 )); then PART_FLAGS="$SAN_LDFLAGS"; else PART_FLAGS="-flto=thin"; fi

# ── Optimisation level for the throwaway stages ──────────────
# Stages 0 and 1 are scaffolding. Neither binary is shipped, neither is
# benchmarked, and each one does exactly one job before being deleted:
# compile nurlc.nu once. Optimising them is spending link time to make a
# 0.8 s job into a 0.35 s job — the ~7 s of ThinLTO that buys the
# difference costs an order of magnitude more than it saves.
#
# Measured here (12 cores, clang 18, nurlc's own 3.3 MB of IR):
#
#            stage 0 (one module)      stage 1 (split N ways)
#            link    emit    total     link    emit    total
#   -O2      8.07 s  0.35 s  8.42 s    2.36 s  0.35 s  2.71 s
#   -O0      0.79 s  0.77 s  1.56 s    0.33 s  0.78 s  1.11 s
#
# ~8.5 s off every build. The IR each stage emits is byte-identical
# either way — which is the property the bootstrap actually depends on,
# and the fixed-point check below still proves it on every run.
#
# Stage 2 stays -O2: it is copied to build/nurlc, and that one IS the
# compiler this tree ships and benchmarks.
#
# A sanitized build has one instrumented compiler to make, the one of this
# tree. Stage 0, the committed snapshot, is as much scaffolding there as
# anywhere: it links a runtime of its own without instrumentation. Stage 1
# is this tree's compiler, instrumented and at -O2. It compiles itself, the
# self-compile the build runs under ASan and UBSan, and once that gives the
# IR it was linked from (the fixed point), a stage 2 would be the same
# program: it is published in its place. A --quick build does the same: its
# compiler is linked from parts either way.
BOOT_OPT="-O0"
BOOT_RT="stdlib/runtime.o"
STAGE1_OPT="$BOOT_OPT"
ONE_STAGE=0
(( SAN == 1 || QUICK == 1 )) && ONE_STAGE=1
(( ONE_STAGE == 1 )) && STAGE1_OPT="-O2"
# -O0 is the middle end's level in an LTO link. lld generates the code at
# level 2 whatever it says, and that is nearly all of the time (stage 0:
# 60 s, 11 s at level 0), so a throwaway link asks for level 0 by name.
BOOT_LD=""
if [ -n "$LTO_FLAG" ] && "$CLANG" -Wl,--version 2>/dev/null | grep -q LLD; then
    BOOT_LD="-Wl,--lto-CGO0"
    # No --lto-partitions for the compiler that is kept: its code made in four
    # parts takes 0.45 % more processor time and 1 MB more memory to compile
    # nurlc.nu, at the same count of instructions.
fi
if (( SAN == 1 )); then
    BOOT_RT="build/runtime.boot.o"
    step "runtime for stage0" bash -c "'$CLANG' -O2 $CURL_CFLAGS $OPENSSL_CFLAGS $SQLITE3_CFLAGS $ZLIB_CFLAGS -c stdlib/runtime.c -o '$BOOT_RT'"
fi

# Does this compiler know how to partition a module? The snapshot that
# builds stage 0 predates the flag whenever the bootstrap is refreshed
# behind a change to it, so ask rather than assume.
split_capable() { [ "$SPLIT_N" -gt 0 ] && "$1" --help 2>/dev/null | grep -q -- '--split='; }

# Emit stage IR, partitioned when the compiler can do it.
stage_ir() {  # stage_ir <compiler> <ir-prefix>
    rm -f "$2".[0-9]*.ll "$2".[0-9]*.o
    if split_capable "$1"; then
        "$1" $SAN_NURL_FLAGS "--split=$SPLIT_N" "--split-out=$2" compiler/nurlc.nu > "$2.ll"
    else
        "$1" $SAN_NURL_FLAGS compiler/nurlc.nu > "$2.ll"
    fi
}

# Link stage IR: the parts in parallel if there are any, else the one
# module. `-flto=thin` replaces `-flto` for the split path — runtime.o
# is bitcode and still needs an LTO link either way.
link_stage() {  # link_stage <ir-prefix> <out> <opt-level>
    local pre="$1" out="$2" opt="$3" objs="" pids="" rc=0 p ld=""
    [ "$opt" != "$BOOT_OPT" ] || ld="$BOOT_LD"
    if compgen -G "$pre.[0-9]*.ll" > /dev/null; then
        for p in "$pre".[0-9]*.ll; do
            objs="$objs ${p%.ll}.o"
            "$CLANG" "$opt" $PART_FLAGS $OPAQUE_FLAGS -Wno-override-module -c "$p" -o "${p%.ll}.o" &
            pids="$pids $!"
        done
        for p in $pids; do wait "$p" || rc=1; done
        (( rc == 0 )) || return 1
        # shellcheck disable=SC2086
        "$CLANG" "$opt" $PART_FLAGS $OPAQUE_FLAGS -Wno-override-module $AS_NEEDED $ld $objs stdlib/runtime.o \
            -lm -lpthread $DL_LIB $CURL_LIBS $OPENSSL_LIBS $SQLITE3_LIBS $ZLIB_LIBS $ZSTD_LIBS \
            -o "$out" || return 1
        # shellcheck disable=SC2086
        rm -f $objs "$pre".[0-9]*.ll
    else
        # shellcheck disable=SC2086
        "$CLANG" "$opt" $LTO_FLAG $OPAQUE_FLAGS $SAN_LDFLAGS $AS_NEEDED $ld "$pre.ll" stdlib/runtime.o \
            -lm -lpthread $DL_LIB $CURL_LIBS $OPENSSL_LIBS $SQLITE3_LIBS $ZLIB_LIBS $ZSTD_LIBS \
            -o "$out" || return 1
    fi
}

# Every function of a stage's IR is marked for the sanitizer.
check_san_ir() {
    awk '
        /^define / { n++; if ($0 !~ / sanitize_address/) bad=1 }
        END { exit (n == 0 || bad) }
    ' "$1"
}
# Stage 0 is the one link that cannot be split — the committed snapshot
# is a single file by definition — so it is also the one that gains most
# from $BOOT_OPT: 8.4 s to 1.6 s, link and emit together.
step "stage0 link"   "$CLANG" $BOOT_OPT $LTO_FLAG $OPAQUE_FLAGS $AS_NEEDED $BOOT_LD compiler/nurlc_lastgood.ll "$BOOT_RT" -lm -lpthread $DL_LIB $CURL_LIBS $OPENSSL_LIBS $SQLITE3_LIBS $ZLIB_LIBS $ZSTD_LIBS -o build/nurlc_lastgood.bin
# Stage 1 is a throwaway (a sanitized or a --quick build's is not, see
# ONE_STAGE): its
# only job is to emit stage 2's IR, and it is rebuilt on every single
# build. Split it, and do not optimise it.
# The split stays even at -O0: it is the cheaper link of the two (N
# clangs beat one), and it is what keeps `nurlc --split` on the path
# every build walks, not just the ones that run the test suite.
step "stage1 ir"     stage_ir ./build/nurlc_lastgood.bin build/nurlc_self
if (( SAN == 1 )); then
    step "stage1 sanitizer coverage" check_san_ir build/nurlc_self.ll
fi
step "stage1 link"   link_stage build/nurlc_self build/nurlc_self "$STAGE1_OPT"
# A compiler that takes -fsanitize=address and links no ASan runtime (zig
# cc does exactly that, agora #126) would leave the --san compiler
# uninstrumented and the san corpus reading "clean".
if (( SAN == 1 )); then
    step "stage1 has the ASan runtime" grep -q __asan_init build/nurlc_self
fi

# Stage 2 is NOT. It is copied to build/nurlc and is the compiler this
# tree ships and benchmarks, and partitioning costs a measured 3.4% of
# retired instructions (see "Partitioned emission" in compiler/nurlc.nu).
# The rule is the same one nurl.sh applies to your program, pointed the
# other way: split what you rebuild constantly, not what you ship once.
# Stage 2's stderr is kept: this is the compiler the tree builds compiling
# its own source, the compile CI's tools/tests/test_lsp_toolchain.py does
# with --check and requires to print nothing. nurlc's lints fire on new
# compiler code like on any other (a string re-measured in a loop, …), and
# a warning here was only a line in the build log: the build passed, and
# the pull request failed in CI a quarter of an hour later (Agora #695).
# A warning fails the build here, at no extra compile.
stage2_ir() {
    # shellcheck disable=SC2086
    ./build/nurlc_self $SAN_NURL_FLAGS compiler/nurlc.nu > build/nurlc_self2.ll 2> build/nurlc_self2.err
    local rc=$?
    cat build/nurlc_self2.err
    return $rc
}
step "stage2 ir"     stage2_ir
if grep -q ': warning: ' build/nurlc_self2.err; then
    echo "BUILD FAILED: compiler/nurlc.nu compiles with warnings"
    echo "===================================================="
    cat build/nurlc_self2.err
    echo "===================================================="
    echo "The compiler this tree builds warns about its own source. CI requires"
    echo "that compile to be silent (tools/tests/test_lsp_toolchain.py runs"
    echo "'nurlc --check' over compiler/nurlc.nu): change the code each warning"
    echo "points at, as it says."
    exit 1
fi
if (( SAN == 1 )); then
    step "stage2 sanitizer coverage" check_san_ir build/nurlc_self2.ll
fi
(( ONE_STAGE == 1 )) || step "stage2 link"   link_stage build/nurlc_self2 build/nurlc_self2 -O2

# Fixed-point: nurlc_self must match nurlc_self2.
if ! cmp -s build/nurlc_self.ll build/nurlc_self2.ll; then
    {
        echo "Fixed point NOT reached — nurlc_self and nurlc_self2 differ."
        echo "Run: diff build/nurlc_self.ll build/nurlc_self2.ll"
    } >> "$LOG"
    fail "bootstrap fixed point"
fi
if (( ONE_STAGE == 1 )); then
    step "stage2 is stage1" cp -p build/nurlc_self build/nurlc_self2
fi

# Preserve the live compiler until the complete, fixed-point-checked candidate
# is ready. Copying onto a running executable fails with ETXTBSY; unlinking it
# first leaves a lookup gap. A rename from its own filesystem avoids both.
publish_compiler() {
    local staged
    staged=$(mktemp -d build/.nurlc.publish.XXXXXX) || return 1
    if ! cp -p build/nurlc_self2 "$staged/nurlc" || ! mv -f "$staged/nurlc" build/nurlc; then
        rm -rf "$staged"
        return 1
    fi
    rmdir "$staged" || return 1
    staged=$(mktemp -d ./.nurlc.publish.XXXXXX) || return 1
    if ! ln -s build/nurlc "$staged/nurlc" 2>/dev/null; then
        if ! cp -p build/nurlc "$staged/nurlc"; then
            rm -rf "$staged"
            return 1
        fi
    fi
    if ! mv -f "$staged/nurlc" nurlc; then
        rm -rf "$staged"
        return 1
    fi
    rmdir "$staged"
}
step "publish compiler" publish_compiler

# ── Partitioned emission ─────────────────────────────────────
# The stage links above already ran through `nurlc --split`, so a
# partition that does not parse or link has failed the build by now —
# that much holds even under --no-tests. What it does NOT cover is the
# partition being wrong in a way the linker accepts, so this rebuilds a
# structurally varied corpus both ways and compares the programs. It is
# a test (it rebuilds a corpus and costs ~7 s), so it goes with the
# tests: the Docker image asks for --no-tests precisely because CI runs
# them elsewhere, and this is one of them.
# The checks below are independent and mostly wait on clang, so they run
# at once; each one's output lands in the log under its own label, and any
# failure fails the step.
run_checks_parallel() {
    local dir i rc=0 pids=() names=()
    dir=$(mktemp -d build/.checks.XXXXXX) || return 1
    # (Each check honours NURLC from the environment when run on its own;
    # here it checks the compiler this build made.)
    for t in "$@"; do
        NURLC="$SCRIPT_DIR/build/nurlc" bash "compiler/tests/$t.sh" > "$dir/$t.log" 2>&1 &
        pids+=($!); names+=("$t")
    done
    for i in "${!pids[@]}"; do
        if wait "${pids[$i]}"; then echo "[${names[$i]}]"; else echo "[${names[$i]}] FAILED"; rc=1; fi
        cat "$dir/${names[$i]}.log"
    done
    rm -rf "$dir"
    return $rc
}
if (( RUN_TESTS == 1 )); then
    # split_equivalence: `--split` must not change the module or behaviour.
    # The `simd` prefix, checked where a behavioural test cannot look:
    # that two clones exist, that only the wide one carries feature
    # bits, that the dispatcher owns the undecorated symbol, and that
    # the wide clone really lowers to ymm. simd_dispatch.nu proves the
    # answers are right; nothing in it can notice the wide clone
    # silently disappearing, which is the regression that costs 1.7x.
    # And the clone the dispatcher did NOT pick. simd_dispatch_ir.sh
    # proves both are built; the corpus only ever runs the one this
    # CPU selects, which on every x86-64 runner here is the wide one.
    # This builds the vector corpus a second time with
    # --no-cpu-dispatch and requires the baseline lowering to produce
    # the same goldens — the ML-KEM / ML-DSA keys are the same keys on
    # a machine without AVX2 or they are not, and nothing else asks.
    # And the hardware crypto tier, where a regression is a SIGILL on
    # some CPU or an LLVM "Cannot select": tier attributes and gates,
    # the ungated inline copies, the AES dispatch, the stubs under
    # --no-cpu-dispatch, and the program run with the tier taken away.
    # unsafe_report: `--unsafe-report` lists exactly the trusted surface
    # (stderr, which no golden captures for a program that compiles).
    # import_roots: `--import-root` / NURL_IMPORT_ROOTS keep a compile of
    # untrusted source from reading files outside its roots.
    # lib_root: a `stdlib/` the package keeps at its root is neither read
    # for a library import nor trusted as the library (AGORA-1050).
    # lib_safe_fn: a library function with no raw memory in it is safe
    # code, checked as a program's is (AGORA-1114).
    # codec_safe_fn: the msgpack codec and the JSON float path are safe
    # code — core-IR fn flags bit 0 clear for every one of them, the
    # reader guard included, json_parse_n still raw (AGORA-1369 part 1).
    # nesting_limit: `--max-nesting` / NURL_MAX_NESTING / a fixed limit
    # stop a deeply nested program with a diagnostic, not a stack overflow.
    # agg_no_phi_ir: a struct / enum / option / result crosses a join or a
    # function's returns through a stack slot, never as a `phi` of the
    # aggregate, and a variant's tag is an immediate — the shapes LLVM
    # can take apart (the values are agg_join_return_slots.nu's to prove).
    # core_ir: `--emit-core` lowers every construct to the core IR
    # (docs/dev/CORE_IR.md) and leaves nothing `opaque`, in its shapes and
    # in the compiler's own source.
    # wide_align_ir: every load and store of a type holding a v256 / v512
    # says `align 16` — the alignment NURL's storage has — in function
    # bodies and every glue thunk, and no word access claims it
    # (AGORA-1066; that half needs python3).
    # flag_fold_ir: the module writer folds every ownership flag it reads,
    # the first one written after a body too (phase D validates the drop
    # flags it leaves; a flag left a load is "a computed value" there).
    # engine_end_line: the line a use of an ended loan names as where it
    # ended is on a path that reaches the use, in the engine and in
    # tools/ncore/check.py (that half needs python3).
    # large_struct_byval_ir: a large struct crosses the program's own calls
    # `ptr byval`, and nothing another module can reach changes its ABI —
    # a --keep function, a library, a `linkonce_odr` helper (AGORA-1145).
    # vec_ctl_param_ir: a program function with a loop that borrows a Vec
    # or String runs as a body taking its control block, never null and
    # `dereferenceable(24)`, behind an inlined `F` the calls name; and an
    # inner loop over three Vecs reads no header at -O2 (AGORA-1165).
    # vec_range_version_ir: a loop indexing its Vecs at the counter plus a
    # fixed offset runs as a copy without the checks, behind a guard that
    # every index is in range; a loop that shrinks its Vec still stops at
    # the first index past the end (AGORA-1182).
    # slice_index_guard_ir: a slice element read or write with a runtime
    # index panics past the slice's length; a loop bounded by that length
    # keeps no check at -O2 (AGORA-1189).
    # bool_arg_abi: a `b` handed to the runtime or an FFI function is
    # declared `i1 zeroext`, against the runtime's `_Bool`; a match on a
    # vec_get result keeps every slot it read, at -O0 too (AGORA-1395).
    # engine_state_scaling: the ownership engine's work on its states grows
    # linearly with a function's branches, loops and ways out - a count of
    # state words, not a clock (AGORA-1404, AGORA-1401).
    # compile_scaling: the bytes a compile allocates and the strings it
    # compares grow linearly with a program's functions, instances, types,
    # impls and traits (AGORA-1433, AGORA-1444).
    # alloc_threads: blocks one thread is given and another gives back to
    # libc leave libc's chunks as they were.
    # alloc_attrs: a block one module allocates and another clears becomes
    # a nurl_zalloc while the program links, and the runtime still has it;
    # a secret wiped just before its block is released is wiped (AGORA-1385).
    # copy_hook_on_demand: a library handle's copy hook, and all it calls, is
    # compiled only for a program that copies such a handle (AGORA-1459).
    # no_randomness: a Dict and a JSON object find their keys in a process
    # that gets no randomness for its hash key, or gets it late (AGORA-1416).
    # library_scaling: the bytes a call of the library allocates, compares and
    # measures grow linearly with its input - XML, paths, zip names, JSON
    # objects (AGORA-1424, AGORA-1416).
    # cond_wait_clock: a bounded wait on a condition variable lasts as long as
    # asked when the wall clock is an hour off (AGORA-1960).
    # whole_program_ir: --whole-program makes every function internal, and a
    # large one that no loop calls is not taken into its caller (AGORA-2032).
    # heap_rounds: a loop that builds and drops buffers does not buy their
    # memory again each round (AGORA-2003).
    # runtime_baseline: the runtime of a release runs on a processor without AVX.
    # mask_low_bits_ir: a constant mask leaves out the low bits that what it
    # masks never has (AGORA-2060).
    # carry_chain_ir: both halves of a sum with a carry come of one sum
    # (AGORA-1725).
    # dyn_taken_by_a_module: the type of an object that only a parameter names.
    # raw_writers: every function that is handed a pointer is known for a reader
    # or a writer, and for raw memory where it is (AGORA-2236).
    # split_edits_ir: an edit changes the part it is in and no other, so nurl.sh
    # takes the objects of the others out of its cache (AGORA-2124).
    # split_units_ir: a function that only one way leads to is in the part it is
    # reached from, and the parts stay as large as the module (AGORA-1765).
    step "split equivalence + simd dispatch IR + simd baseline agree + crypto tier IR + global atomics IR + wide-vector alignment IR + aggregate joins IR + flag folds IR + core IR + engine end lines + unsafe report + import roots + library root + library safe functions + codec safe functions + nesting limit + large structs byval IR + Vec blocks IR + Vec range versioning IR + slice index guard IR + source NUL + bool argument ABI + engine state scaling + compile scaling + allocator attributes + copy hooks on demand + no randomness + library scaling + clock of bounded waits + whole program IR + heap between rounds + runtime baseline + mask low bits IR + carry chain IR + edits of a split program + units of a split program + objects a module takes + readers and writers of raw memory" \
        run_checks_parallel split_equivalence simd_dispatch_ir simd_baseline_agree crypto_tier_ir global_atomic_ir journal_null_ir journal_slot_cfg_ir wide_align_ir agg_no_phi_ir join_retdyn_ir flag_fold_ir core_ir engine_end_line unsafe_report import_roots import_cycle lib_root lib_safe_fn codec_safe_fn nesting_limit large_struct_byval_ir vec_ctl_param_ir vec_range_version_ir slice_index_guard_ir source_nul bool_arg_abi engine_state_scaling compile_scaling alloc_attrs copy_hook_on_demand no_randomness library_scaling cond_wait_clock whole_program_ir heap_rounds runtime_baseline mask_low_bits_ir carry_chain_ir split_edits_ir split_units_ir dyn_taken_by_a_module raw_writers
    # Alone, after them: its two threads have to be at the allocator at once,
    # which they seldom are on a machine that all of these keep busy.
    step "blocks freed by another thread" bash compiler/tests/alloc_threads.sh
fi

# Both tools are required outputs of a complete toolchain build. Their
# builders preserve working binaries until nurl.sh publishes each successful
# replacement, including in sanitizer mode. Any failure still fails the build.
step "nurlfmt" bash "$SCRIPT_DIR/tools/nurlfmt/build.sh"
step "nurlfmt round-trip" bash compiler/tests/nurlfmt_idempotent.sh \
    examples/fizzbuzz.nu examples/calculator.nu stdlib/core/string.nu
step "nurlpkg" bash "$SCRIPT_DIR/tools/nurlpkg/build.sh"

# ── Test suite ───────────────────────────────────────────────
BUILD_SECS=$(( SECONDS - BUILD_T0 ))
if (( RUN_TESTS == 0 )); then
    if (( SAN == 1 )); then
        echo "BUILD SUCCESS (sanitized — run ./compiler/tests/run_san_tests.sh next)"
    else
        echo "BUILD SUCCESS (tests skipped via --no-tests)"
    fi
    echo "Build time: $(fmt_dur "$BUILD_SECS")"
    exit 0
fi

if (( RUN_CORPUS == 0 )); then
    echo "BUILD SUCCESS & CHECKS PASSED (the corpus skipped via --no-corpus)"
    echo "Build time: $(fmt_dur "$BUILD_SECS")"
    exit 0
fi

TEST_T0=$SECONDS
TEST_OUT="$(compiler/tests/run_tests.sh 2>&1)"; TEST_RC=$?
TEST_SECS=$(( SECONDS - TEST_T0 ))
if (( TEST_RC == 0 )); then
    echo "BUILD SUCCESS & TESTS PASSED"
    echo "Build time: $(fmt_dur "$BUILD_SECS")  ·  Test time: $(fmt_dur "$TEST_SECS")"
    # NOTE: nurlc_lastgood.{nu,ll} are NOT auto-updated on a
    # successful build. They are the committed bootstrap snapshot
    # and only the explicit `./build.sh --refresh-bootstrap` flag
    # moves them forward (and then BOTH files must be committed
    # together — the .ll is what stage 0 actually consumes).
    exit 0
fi

echo "BUILD DIDN'T FAIL but TESTS FAILED"
echo "Build time: $(fmt_dur "$BUILD_SECS")  ·  Test time: $(fmt_dur "$TEST_SECS")"
echo "===================================================="
echo "$TEST_OUT"
exit 1
