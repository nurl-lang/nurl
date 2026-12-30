#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  tools/zstd_gate.sh — prove stdlib/std/zstd.nu against the reference
#  implementation: the `zstd` CLI itself.
#
#  A format decoder is only correct if it agrees with the encoder that
#  everyone else uses, on data that reaches every branch. So this gate
#  drives the reference compressor over a corpus chosen to force each
#  one — incompressible input (raw blocks), a single repeated byte (RLE
#  blocks and RLE literals), text (Huffman literals plus FSE sequences),
#  data whose entropy shifts halfway (table repeat mode), and every
#  length from 0 to 300 bytes (the short-input branches nobody hits by
#  accident) — at every compression level, with and without a content
#  checksum, with and without a declared content size, in tiny blocks
#  and in long-distance mode, in single frames and concatenated ones,
#  and behind a skippable frame.
#
#  Then it runs the pair in the other direction: our encoder's output
#  has to satisfy `zstd -t` and decode back to the original.
#
#  Usage:  tools/zstd_gate.sh [--quick]
#  Env:    NURL (build driver; defaults to ./nurl.sh in a checkout)
# ============================================================
set -u
cd "$(dirname "$0")/.."
REPO_ROOT="$(pwd)"

QUICK=0
[ "${1:-}" = "--quick" ] && QUICK=1

if [ -n "${NURL:-}" ]; then :;
elif [ -x "$REPO_ROOT/nurl.sh" ]; then NURL="$REPO_ROOT/nurl.sh";
else NURL="nurl"; fi

command -v zstd >/dev/null 2>&1 || { echo "SKIP: zstd CLI not available"; exit 0; }
command -v python3 >/dev/null 2>&1 || { echo "SKIP: python3 not available"; exit 0; }

WORK="$(mktemp -d -t zstd-gate.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT

GATE="$WORK/zstd_gate"
if ! $NURL tools/zstd_gate.nu "$GATE" >/dev/null 2>"$WORK/build.err"; then
    echo "FAIL: could not build tools/zstd_gate.nu:"; tail -20 "$WORK/build.err"; exit 1
fi

CORPUS="$WORK/corpus"
mkdir -p "$CORPUS"

python3 - "$CORPUS" <<'PY'
import os, random, sys
d = sys.argv[1]
def w(name, data): open(os.path.join(d, name), "wb").write(data)

random.seed(20260817)

# Incompressible: forces raw blocks and raw literals.
w("random.bin", bytes(random.getrandbits(8) for _ in range(200_000)))
# One byte, over and over: RLE blocks, RLE literals, offset-1 matches.
w("zeros.bin", b"\x00" * 300_000)
w("onebyte.bin", b"\x5a" * 70_000)
# English-ish text: Huffman literals + a full sequence section.
words = [bytes(random.choices(b"abcdefghijklmnopqrstuvwxyz", k=random.randint(2, 11)))
         for _ in range(1500)]
text = b" ".join(random.choices(words, k=90_000))
w("text.bin", text)
# Entropy that changes halfway: the second half can repeat the first
# half's tables or send new ones — both paths are the encoder's choice.
w("mixed.bin", text[:60_000] + bytes(random.getrandbits(8) for _ in range(60_000)))
# Long repeats far apart: large offsets, repeat-offset codes.
chunk = bytes(random.getrandbits(8) for _ in range(4096))
w("farmatch.bin", chunk + bytes(200_000) + chunk + chunk)
# A skewed alphabet: Huffman weights with a deep tree.
skew = bytes(random.choices(bytes(range(16)), weights=[2**i for i in range(16)], k=150_000))
w("skew.bin", skew)
# Structured binary: 4-byte records, highly regular.
w("records.bin", b"".join((i % 251).to_bytes(1, "little") * 3 + b"\n" for i in range(50_000)))
# Runs, short patterns, repeats and noise, some of them longer than a block
# (131072 bytes): what one block leaves to the next, and what a parse jumps over.
w("onwards.bin", b"\x00" * 131_136 + b"abcd" * 100)
for i in range(3):
    v = bytearray()
    while len(v) < 150_000 + 60_000 * i:
        k, n = random.randrange(7), random.randrange(1, random.choice((400, 400, 400, 90_000)))
        if k < 4 or not v:
            q = bytes(random.randrange(97, 120) for _ in range(random.randrange(1, 12)))
            v += (q * (n // len(q) + 1))[:n]
        elif k < 6:
            b = random.randrange(1, min(len(v), 9000) + 1)
            for _ in range(n): v.append(v[-b])
        else:
            v += bytes(random.getrandbits(8) for _ in range(min(n, 3000)))
    w(f"pieces{i}.bin", bytes(v))
# Noise and short matches, thousands to a block, and once in each a long match
# from 128 KiB back or more behind 130 bytes of noise or more: its codes are rare
# in all three tables, and no sequence takes more bits before a flush.
for i in range(3):
    v = bytearray(random.getrandbits(8) for _ in range(132_000))
    far = 140_000
    while len(v) < 900_000:
        long = len(v) >= far
        v += bytes(random.getrandbits(8) for _ in range(random.randrange(130, 250) if long else random.randrange(1, 9)))
        b = random.randrange(131_080, 131_980) if long else random.randrange(25, 3_925)
        n = random.randrange(135, 245) if long else random.randrange(8, 24)
        for _ in range(n): v.append(v[-b])
        if long: far = len(v) + 110_000
    w(f"rare{i}.bin", bytes(v))
PY

# Every short length: the size-format branches of the literals header
# and the "no sequences" block live down here.
mkdir -p "$WORK/short"
python3 - "$WORK/short" <<'PY'
import os, sys
d = sys.argv[1]
for n in list(range(0, 130)) + [255, 256, 257, 300]:
    # Half incompressible, half repetitive, so both block types appear.
    open(os.path.join(d, f"r{n}.bin"), "wb").write(bytes((i * 97 + 13) & 255 for i in range(n)))
    open(os.path.join(d, f"z{n}.bin"), "wb").write(b"q" * n)
PY

fails=0
checked=0

check_decode() {  # <label> <original> <compressed>
    local label="$1" orig="$2" comp="$3"
    checked=$((checked + 1))
    if ! "$GATE" d "$comp" "$WORK/out.bin" 2>"$WORK/err.txt"; then
        fails=$((fails + 1))
        [ $fails -le 12 ] && echo "  DECODE FAILED $label: $(cat "$WORK/err.txt")"
        return
    fi
    if ! cmp -s "$orig" "$WORK/out.bin"; then
        fails=$((fails + 1))
        [ $fails -le 12 ] && echo "  MISMATCH $label ($(stat -c%s "$orig") vs $(stat -c%s "$WORK/out.bin") bytes)"
    fi
}

# ── Direction 1: the reference compresses, we decompress ────────────
if [ $QUICK -eq 1 ]; then LEVELS="1 3 9 19"; else LEVELS="1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19"; fi

for f in "$CORPUS"/*.bin; do
    base="$(basename "$f")"
    for lvl in $LEVELS; do
        zstd -q -f -$lvl "$f" -o "$WORK/c.zst" 2>/dev/null
        check_decode "$base -$lvl" "$f" "$WORK/c.zst"
    done
    # --ultra: window and table modes the ordinary levels never pick.
    zstd -q -f --ultra -22 "$f" -o "$WORK/c.zst" 2>/dev/null
    check_decode "$base -22" "$f" "$WORK/c.zst"
    # Negative levels: raw blocks and long literal runs.
    zstd -q -f --fast=5 "$f" -o "$WORK/c.zst" 2>/dev/null
    check_decode "$base --fast=5" "$f" "$WORK/c.zst"
    # No content checksum.
    zstd -q -f -3 --no-check "$f" -o "$WORK/c.zst" 2>/dev/null
    check_decode "$base no-check" "$f" "$WORK/c.zst"
    # Tiny blocks: many blocks per frame, table repeat modes.
    zstd -q -f -3 -B1024 "$f" -o "$WORK/c.zst" 2>/dev/null
    check_decode "$base -B1024" "$f" "$WORK/c.zst"
    # Long-distance matching: a 128 MiB window descriptor.
    zstd -q -f -19 --long=27 "$f" -o "$WORK/c.zst" 2>/dev/null
    check_decode "$base --long" "$f" "$WORK/c.zst"
    # Streamed in: the frame then carries NO content size.
    zstd -q -3 < "$f" > "$WORK/c.zst" 2>/dev/null
    check_decode "$base streamed" "$f" "$WORK/c.zst"
    # Two frames concatenated: the decoder must resume, not stop.
    zstd -q -f -3 "$f" -o "$WORK/a.zst" 2>/dev/null
    cat "$WORK/a.zst" "$WORK/a.zst" > "$WORK/c.zst"
    cat "$f" "$f" > "$WORK/twice.bin"
    check_decode "$base twice" "$WORK/twice.bin" "$WORK/c.zst"
    # A skippable frame in front: magic 0x184D2A50, 8 bytes of payload.
    printf '\x50\x2a\x4d\x18\x08\x00\x00\x00nurlnurl' > "$WORK/c.zst"
    cat "$WORK/a.zst" >> "$WORK/c.zst"
    check_decode "$base skippable" "$f" "$WORK/c.zst"
done

for f in "$WORK/short"/*.bin; do
    base="short/$(basename "$f")"
    for lvl in 1 3 19; do
        zstd -q -f -$lvl "$f" -o "$WORK/c.zst" 2>/dev/null
        check_decode "$base -$lvl" "$f" "$WORK/c.zst"
    done
done

# ── Direction 2: we compress, the reference decompresses ────────────
enc_fails=0
enc_checked=0
if [ $QUICK -eq 1 ]; then ENC_LEVELS="1 3 13 19"; else ENC_LEVELS="1 2 3 6 9 12 13 16 19"; fi
enc_files="$CORPUS/*.bin $WORK/short/*.bin"
# shellcheck disable=SC2086
for f in $enc_files; do
  for elvl in $ENC_LEVELS; do
    base="$(basename "$f") -$elvl"
    enc_checked=$((enc_checked + 1))
    if ! "$GATE" el "$f" "$WORK/mine.zst" "$elvl" 2>"$WORK/err.txt"; then
        enc_fails=$((enc_fails + 1))
        echo "  ENCODE FAILED $base: $(cat "$WORK/err.txt")"
        continue
    fi
    # The reference must accept the frame (this checks the checksum too)…
    if ! zstd -t -q "$WORK/mine.zst" 2>"$WORK/err.txt"; then
        enc_fails=$((enc_fails + 1))
        echo "  zstd -t REJECTED our frame for $base: $(cat "$WORK/err.txt")"
        continue
    fi
    # …and decode it back to the original.
    zstd -q -d -f "$WORK/mine.zst" -o "$WORK/back.bin" 2>/dev/null
    if ! cmp -s "$f" "$WORK/back.bin"; then
        enc_fails=$((enc_fails + 1))
        echo "  ROUND TRIP MISMATCH via zstd -d for $base"
    fi
    # And our own decoder must agree with the reference decoder.
    if ! "$GATE" rt "$f" >/dev/null 2>"$WORK/err.txt"; then
        enc_fails=$((enc_fails + 1))
        echo "  IN-PROCESS ROUND TRIP FAILED $base: $(cat "$WORK/err.txt")"
    fi
  done
done

# ── Declared content size, read without decoding ────────────────────
size_fails=0
for f in "$CORPUS"/text.bin "$CORPUS"/zeros.bin; do
    want="$(stat -c%s "$f")"
    zstd -q -f -3 "$f" -o "$WORK/c.zst" 2>/dev/null
    got="$("$GATE" size "$WORK/c.zst")"
    [ "$got" = "$want" ] || { size_fails=$((size_fails + 1)); echo "  SIZE $f: got $got want $want"; }
    # Streamed frames declare nothing, and must say so rather than guess.
    zstd -q -3 < "$f" > "$WORK/c.zst" 2>/dev/null
    got="$("$GATE" size "$WORK/c.zst")"
    [ "$got" = "-" ] || { size_fails=$((size_fails + 1)); echo "  SIZE streamed $f: got $got want -"; }
done

# ── Corruption: every mutation is an ERROR, never a crash ───────────
#
# A decoder's second job is refusing. Bit flips, truncations and spliced
# frames are fed in by the hundred; each run must exit 0 or 1 — never a
# signal, never a hang — because a segfault on hostile input is a
# vulnerability and a hang is a denial of service.
fuzz_fails=0
fuzz_runs=0
zstd -q -f -3 "$CORPUS/text.bin" -o "$WORK/seed.zst" 2>/dev/null
SEED_SIZE=$(stat -c%s "$WORK/seed.zst")
if [ $QUICK -eq 1 ]; then FUZZ_N=120; else FUZZ_N=600; fi
python3 - "$WORK/seed.zst" "$WORK/fuzz" "$FUZZ_N" <<'PY'
import os, random, sys
seed, outdir, n = sys.argv[1], sys.argv[2], int(sys.argv[3])
os.makedirs(outdir, exist_ok=True)
data = open(seed, "rb").read()
random.seed(11)
for i in range(n):
    b = bytearray(data)
    kind = i % 4
    if kind == 0:      # flip a bit anywhere
        p = random.randrange(len(b)); b[p] ^= 1 << random.randrange(8)
    elif kind == 1:    # replace a byte in the header region
        p = random.randrange(min(64, len(b))); b[p] = random.randrange(256)
    elif kind == 2:    # truncate
        b = b[:random.randrange(1, len(b))]
    else:              # splice in a run of noise
        p = random.randrange(len(b))
        b[p:p+8] = bytes(random.randrange(256) for _ in range(8))
    open(os.path.join(outdir, f"f{i:04d}.zst"), "wb").write(bytes(b))
PY
for f in "$WORK/fuzz"/*.zst; do
    fuzz_runs=$((fuzz_runs + 1))
    timeout 20 "$GATE" d "$f" "$WORK/fuzz.out" >/dev/null 2>&1
    rc=$?
    # 0 = decoded (a mutation can land on a legal frame), 1 = refused.
    if [ $rc -ne 0 ] && [ $rc -ne 1 ]; then
        fuzz_fails=$((fuzz_fails + 1))
        if [ $fuzz_fails -le 5 ]; then
            case $rc in
                124) echo "  HUNG on $(basename "$f")" ;;
                139) echo "  SEGFAULT on $(basename "$f")" ;;
                *)   echo "  exit $rc on $(basename "$f")" ;;
            esac
        fi
    fi
done

# ── Leaks, without LeakSanitizer ────────────────────────────────────
#
# Round-trip one input several hundred times in a single process and
# count the allocations still live: a codec that leaks a buffer per call
# moves that count by one per iteration, and nothing else can move it.
# Resident size is reported beside it. (LSan's stop-the-world tracer deadlocks at exit on this
# class of binary, so this is the check that actually runs.)
leak_fails=0
leak_report=""
for pair in "text.bin 300 3" "zeros.bin 300 3" "random.bin 200 3" "text.bin 25 19"; do
    set -- $pair
    lf="$CORPUS/$1"; iters="$2"; lvl="$3"
    out="$("$GATE" leak "$lf" "$iters" "$lvl" 2>/dev/null)"
    set -- $out
    if [ "${1:-}" != "rss" ]; then
        leak_fails=$((leak_fails + 1)); echo "  leak probe produced no reading for $lf"; continue
    fi
    warm="$2"; mid="$3"; after="$4"; live_mid="${7:-}"; live_after="${8:-}"
    # Exact first: every round trip frees what it allocates, so the count
    # of live allocations must not move between the two readings.
    if [ -z "$live_after" ]; then
        leak_fails=$((leak_fails + 1)); echo "  leak probe gave no allocation count for $lf"; continue
    fi
    if [ "$live_after" -ne "$live_mid" ]; then
        leak_fails=$((leak_fails + 1))
        echo "  $((live_after - live_mid)) allocations still live after $((iters - iters / 2)) more round trips of $(basename "$lf") — a leak"
    fi
    if [ "$warm" -le 0 ] || [ "$mid" -le 0 ] || [ "$after" -le 0 ]; then
        leak_fails=$((leak_fails + 1))
        echo "  leak probe could not read /proc (got $warm $mid $after)"
        continue
    fi
    first=$((mid - warm))
    second=$((after - mid))
    leak_report="$leak_report $(basename "$lf"):+${first}K/+${second}K"
    # Resident size is reported, not judged: the allocation count above is
    # exact, and RSS is a sample of what the allocator keeps mapped — at
    # level 19 one multi-megabyte window buffer kept or returned moved it
    # by +5.6 MiB in 12 round trips on a CI runner with no leak at all.
done

# ── Texts of pieces, at any level, by the hundred ───────────────────
# (Faults that need a certain match at a certain place in a block, one text in
# a few hundred: the state of one that is not the same is named.)
pieces_fails=0
if [ $QUICK -eq 1 ]; then PIECES_N=60; else PIECES_N=500; fi
if ! "$GATE" pieces "$PIECES_N" 20261229 2>"$WORK/err.txt"; then
    pieces_fails=1; echo "  PIECES: $(cat "$WORK/err.txt")"
fi

total=$((fails + enc_fails + size_fails + fuzz_fails + leak_fails + pieces_fails))
if [ $total -ne 0 ]; then
    echo "== zstd gate: $fails/$checked decodes wrong, $enc_fails/$enc_checked encodes wrong, $size_fails size wrong, $fuzz_fails/$fuzz_runs mutations crashed or hung, $leak_fails leak checks failed, $pieces_fails of the texts of pieces"
    exit 1
fi
echo "== zstd gate: $checked reference frames decoded byte-identically, $enc_checked frames round-tripped through the zstd CLI, $PIECES_N texts of pieces in-process"
echo "              $fuzz_runs mutated frames refused without a crash or a hang; RSS growth (1st half/2nd half):$leak_report"
