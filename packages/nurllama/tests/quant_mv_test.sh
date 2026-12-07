#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  tests/quant_mv_test.sh — the Q2_K / Q3_K / IQ4_NL / IQ4_XS / Q4_K / Q5_K /
#  Q6_K device matvecs, and the batched expert matvec over a fused stack,
#  against the host dequant oracle (gguf_dequant, itself bit-identical to
#  the independent decoder in packages/gguf/tests/kquant_ref.py).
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

for d in gguf safetensor tokenizer gpu http grad nn gpukit tensor hub nurldb; do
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
         ('q8_0', 8, 34, 32, [0], 512, 143)]
rng = np.random.default_rng(7)
def s(x):
    b = x.encode(); return struct.pack('<Q', len(b)) + b
tis = b''; data = b''
for name, ty, bsz, blk, doffs, cols, rows in specs:
    nb = cols // blk * rows
    B = rng.integers(0, 256, size=(nb, bsz), dtype=np.uint8)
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
if command -v nvidia-smi >/dev/null 2>&1 && nvidia-smi -L >/dev/null 2>&1; then
    echo "[gpu]"
    # (CUDA asked for, not inherited: a NURL_GPU=cpu in the environment would
    # turn this phase into a second CPU run — and it must say it ran on cuda)
    NURL_GPU=cuda QMV_FIXTURE="$WORK/q.gguf" "$WORK/qmv" > "$WORK/gpu.out" 2>&1 || FAIL=1
    cat "$WORK/gpu.out"
    grep -q '^backend cuda' "$WORK/gpu.out" || { echo "  FAIL the GPU phase did not run on CUDA"; FAIL=1; }
else
    echo "SKIP gpu: no NVIDIA device"
fi
[ "$FAIL" = 0 ] && echo "== quant_mv_test: PASS" || echo "== quant_mv_test: FAIL"
[ "$FAIL" = 0 ]
