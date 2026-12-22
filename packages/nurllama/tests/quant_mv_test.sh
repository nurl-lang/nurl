#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  tests/quant_mv_test.sh — the Q2_K / Q3_K / IQ4_NL / IQ4_XS / Q4_K / Q5_K /
#  Q6_K / BF16 device matvecs, the batched expert matvec over a fused stack,
#  the prefill GEMM split along K and the experts' grouped GEMM, against the
#  host dequant oracle (gguf_dequant, itself bit-identical to the
#  independent decoder in packages/gguf/tests/kquant_ref.py). On a box of
#  several GPUs every CUDA device runs it: one without tensor cores (before
#  sm_80) takes the SIMT GEMMs.
#
#  python writes random blocks of each type into a GGUF (the f16 scales
#  kept finite); tests/quant_mv_test.nu runs every tensor through
#  lk_matvec at batch 1 and 5, on the portable kernels and — on a GPU —
#  the CUDA warp forms, on the CPU backend and, when there is one, the GPU.
#  On CUDA the int8 GEMM (lk_gemm8) runs on its own too, on every type it
#  takes (a Q8_0 tensor is written for it alone), against x rounded to
#  int8 as lk_quant_g8 rounds it.
#
#  Run from the package dir:  ./tests/quant_mv_test.sh
# ============================================================
set -u
cd "$(dirname "$0")/.."
REPO_ROOT="$(cd ../.. && pwd)"

if [ -n "${NURL:-}" ]; then :;
elif [ -x "$REPO_ROOT/nurl.sh" ]; then NURL="$REPO_ROOT/nurl.sh"; export NURL_STDLIB="${NURL_STDLIB:-$REPO_ROOT}";
else NURL="nurl"; fi
PY="${PYTHON:-python3}"

WORK="$(mktemp -d -t nurllama-qmv.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
FAIL=0

for d in gguf safetensor tokenizer gpu http grad nn gpukit tensor hub nurldb image; do
    [ -e "deps/$d" ] || { mkdir -p deps && ln -s "../../$d" "deps/$d"; }
done

if ! "$PY" -c 'import numpy' >/dev/null 2>&1; then
    echo "SKIP quant_mv_test: needs python3 with numpy"; exit 0
fi

"$PY" - "$WORK/q.gguf" <<'PYEOF'
import struct, sys
import numpy as np
# (name, ggml type, block bytes, block elements, f16 scale offsets, cols, rows)
# (rows past 128, odd: the tensor-core GEMM takes 128-row tiles and leaves a
# partial one; the batched and warp forms see a ragged last block)
specs = [('q2_k', 10, 84, 256, [80, 82], 768, 139),
         ('q3_k', 11, 110, 256, [108], 768, 137),
         ('iq4_nl', 20, 18, 32, [0], 512, 141),
         ('iq4_xs', 23, 136, 256, [0], 512, 133),
         ('q4_k', 12, 144, 256, [0, 2], 1280, 135),
         ('q5_k', 13, 176, 256, [0, 2], 768, 129),
         ('q6_k', 14, 210, 256, [208], 1280, 131),
         ('q8_0', 8, 34, 32, [0], 512, 143),
         # (bf16: Qwen4's mixer weights — 2304 wide, so a few positions take
         # the block-a-row form, past 2048)
         ('bf16', 30, 2, 1, [], 2304, 135),
         # (bf16 past f16's range — up to 2^17: the prefill GEMM must keep
         # them finite, as an f16 one would not)
         ('bf16_wide', 30, 2, 1, [], 256, 129),
         # (microscaling: a power-of-two exponent a block, then 32 nibbles)
         ('mxfp4', 39, 17, 32, [], 1024, 300)]
rng = np.random.default_rng(7)
def s(x):
    b = x.encode(); return struct.pack('<Q', len(b)) + b
tis = b''; data = b''
for name, ty, bsz, blk, doffs, cols, rows in specs:
    nb = cols // blk * rows
    B = rng.integers(0, 256, size=(nb, bsz), dtype=np.uint8)
    if ty == 30:
        # (finite values: the top halves of f32s in [-1, 1), or 2^17 times
        # that)
        u = rng.uniform(-1, 1, nb) * (131072.0 if name == 'bf16_wide' else 1.0)
        B = (u.astype('<f4').view('<u4') >> 16).astype('<u2').view(np.uint8).reshape(nb, 2)
    if ty == 39:
        # (exponents of weights' size, and a few blocks of zeros' own: e = 0)
        B[:, 0] = np.where(rng.random(nb) < 0.02, 0, rng.integers(112, 124, nb))
    for o in doffs:
        B[:, o:o+2] = rng.uniform(-0.02, 0.02, nb).astype('<f2').view(np.uint8).reshape(nb, 2)
    data += b'\0' * ((-len(data)) % 32)
    tis += s(name) + struct.pack('<IQQIQ', 2, cols, rows, ty, len(data))
    data += B.tobytes()
meta = b'GGUF' + struct.pack('<IQQ', 3, len(specs), 0) + tis
open(sys.argv[1], 'wb').write(meta + b'\0' * ((-len(meta)) % 32) + data)
PYEOF

if ! $NURL tests/quant_mv_test.nu "$WORK/qmv" >/dev/null 2>"$WORK/build.err"; then
    echo "FAIL: could not build quant_mv_test:"; tail -5 "$WORK/build.err"; exit 1
fi

echo "[cpu]"
# (the dispatch thresholds the labels and tolerances assume, whatever the
# environment holds; the int8 GEMM on, so that __check_g8 runs it)
export NURLLAMA_GEMM_MIN=9 NURLLAMA_G8=1
unset NURLLAMA_X8 NURLLAMA_X8_MIN NURLLAMA_X8_MAX NURLLAMA_BT_ROWS NURLLAMA_GEMM_N
NURL_GPU=cpu QMV_FIXTURE="$WORK/q.gguf" "$WORK/qmv" || FAIL=1
# (the devices this process can open — the driver's count, so that
# CUDA_VISIBLE_DEVICES is honoured, as nvidia-smi's list would not be)
PROBE_OK=1
NDEV=$(QMV_COUNT_DEVICES=1 "$WORK/qmv" 2>"$WORK/count.err") || PROBE_OK=0
case "$NDEV" in ''|*[!0-9]*) PROBE_OK=0 ;; esac
# Does CUDA_VISIBLE_DEVICES leave this process a device of the $1 GPUs
# nvidia-smi lists ($2: its `nvidia-smi -L`)? Unset: all of them. Set: the
# driver reads the list up to its first entry that names no device — an
# ordinal below $1 names one, and a UUID (GPU-…, MIG-…) one when it, or a
# prefix of it no other shares, is a listed device's; empty, -1, NoDevFiles,
# a past-the-end ordinal or another host's UUID hides all.
cvd_shows_one() {
    [ -z "${CUDA_VISIBLE_DEVICES+x}" ] && return 0
    local first="${CUDA_VISIBLE_DEVICES%%,*}"
    first="${first// /}"
    case "$first" in
        GPU-*|MIG-*)
            local n
            n=$(printf '%s\n' "$2" | sed -n 's/.*(UUID: \([^)]*\)).*/\1/p' \
                | awk -v p="$first" 'index($0, p) == 1' | wc -l)
            [ "$n" -eq 1 ]; return ;;
        ''|*[!0-9]*) return 1 ;;
    esac
    [ "$((10#$first))" -lt "$1" ]
}
if [ "$PROBE_OK" = 0 ]; then
    echo "  FAIL the CUDA device probe failed (printed '$NDEV')"; tail -3 "$WORK/count.err" | sed 's/^/    /'
    FAIL=1; NDEV=0
elif [ "$NDEV" = 0 ] && command -v nvidia-smi >/dev/null 2>&1; then
    # (gpu_device_count reads 0 for a driver that failed to initialise or
    # enumerate as for no device at all: where nvidia-smi lists GPUs this
    # process should see, a 0 is a broken CUDA setup, not a GPU-less host,
    # and skipping the GPU phase would pass it)
    SMIL=$(nvidia-smi -L 2>/dev/null) || SMIL=
    NSMI=$(printf '%s\n' "$SMIL" | grep -c '^GPU ') || NSMI=0
    if [ "$NSMI" -gt 0 ] && cvd_shows_one "$NSMI" "$SMIL"; then
        echo "  FAIL nvidia-smi lists $NSMI GPU(s) (CUDA_VISIBLE_DEVICES=${CUDA_VISIBLE_DEVICES-<unset>}) but CUDA sees none: the driver did not initialise"
        FAIL=1
    fi
fi
if [ "$NDEV" -gt 0 ]; then
    echo "[gpu]"
    # (CUDA asked for, not inherited: a NURL_GPU=cpu in the environment would
    # turn this phase into a second CPU run — and it must say it ran on cuda)
    for d in $(seq 0 $((NDEV - 1))); do
        echo "[gpu $d]"
        NURL_GPU=cuda NURL_GPU_DEVICE=$d QMV_FIXTURE="$WORK/q.gguf" "$WORK/qmv" > "$WORK/gpu.out" 2>&1 || FAIL=1
        cat "$WORK/gpu.out"
        grep -q '^backend cuda' "$WORK/gpu.out" || { echo "  FAIL the GPU phase did not run on CUDA"; FAIL=1; }
    done
else
    echo "SKIP gpu: no CUDA device visible"
fi
[ "$FAIL" = 0 ] && echo "== quant_mv_test: PASS" || echo "== quant_mv_test: FAIL"
[ "$FAIL" = 0 ]
