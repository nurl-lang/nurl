#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  tests/vision_test.sh — proof of the vision tower (src/vision.nu): the
#  Qwen3-VL merger tower of Qwen3.5 and Qwen4, as their mmproj GGUF holds
#  it.
#
#  The reference is HF transformers' own Qwen3VLVisionModel with
#  Qwen2VLImageProcessor (tests/vision_ref.py), its weights read out of the
#  same mmproj file. For each image `nurllama vision-embed` writes the
#  token rows the language model gets, and they must match the
#  reference's:
#    1. a square PNG (169 tokens)
#    2. a wide RGBA PNG past the token budget, scaled down to fit it
#    3. a tiny PNG scaled up to the minimum token count
#    4. a JPEG — looser: the image package's decoder rounds its IDCT
#       differently from libjpeg's, so the pixels themselves differ
#  each the same token grid, relative error and per-row cosine within
#  bounds.
#
#  Both run with one token budget (1024, NURLLAMA_IMAGE_TOKENS for
#  nurllama). Needs a CUDA device, a Qwen3-VL-style mmproj GGUF
#  (NURLLAMA_TEST_MMPROJ=/path/to/mmproj-…-BF16.gguf) and python3
#  (PYTHON=…) with numpy, torch, transformers and Pillow, and gguf-py
#  (`pip install gguf`, or GGUF_PY=<llama.cpp>/gguf-py). SKIPs without them.
#  The reference runs on the CPU (CUDA_VISIBLE_DEVICES="" for it).
#
#  Run from the package dir:  ./tests/vision_test.sh
# ============================================================
set -u
cd "$(dirname "$0")/.."
REPO_ROOT="$(cd ../.. && pwd)"

if [ -n "${NURL:-}" ]; then :;
elif [ -x "$REPO_ROOT/nurl.sh" ]; then NURL="$REPO_ROOT/nurl.sh"; export NURL_STDLIB="${NURL_STDLIB:-$REPO_ROOT}";
else NURL="nurl"; fi
PY="${PYTHON:-python3}"
MM="${NURLLAMA_TEST_MMPROJ:-}"

WORK="$(mktemp -d -t nurllama-vision.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
PASS=0; FAIL=0
ok()  { echo "  PASS $1"; PASS=$((PASS+1)); }
bad() { echo "  FAIL $1"; FAIL=$((FAIL+1)); }

for d in gguf safetensor tokenizer gpu http grad nn gpukit tensor hub nurldb http-client image; do
    [ -e "deps/$d" ] || { mkdir -p deps && ln -s "../../$d" "deps/$d"; }
done

if [ -z "$MM" ] || [ ! -f "$MM" ]; then
    echo "  SKIP (set NURLLAMA_TEST_MMPROJ to a Qwen3-VL-style mmproj GGUF)"; exit 0
fi
if ! "$PY" -c 'import numpy, torch, PIL; from transformers.models.qwen3_vl.modeling_qwen3_vl import Qwen3VLVisionModel' >/dev/null 2>&1; then
    echo "  SKIP (python3 with numpy, torch, Pillow and transformers with Qwen3-VL required — PYTHON=…)"; exit 0
fi
if ! GGUF_PY="${GGUF_PY:-}" "$PY" -c 'import os, sys; p = os.environ.get("GGUF_PY"); p and sys.path.insert(0, p); import gguf' >/dev/null 2>&1; then
    echo "  SKIP (gguf-py required: pip install gguf, or GGUF_PY=<llama.cpp>/gguf-py)"; exit 0
fi

echo "[1/2] build nurllama"
if ! $NURL src/main.nu "$WORK/nurllama" >/dev/null 2>"$WORK/build.err"; then
    echo "FAIL: could not build nurllama:"; tail -5 "$WORK/build.err"; exit 1
fi

# the images: shapes, gradients and text-like stripes — detail every block
# of the tower sees
"$PY" - "$WORK" <<'PY'
import sys
from PIL import Image, ImageDraw
w = sys.argv[1]
def scene(W, H, mode="RGB"):
    im = Image.new(mode, (W, H))
    px = im.load()
    for y in range(H):
        for x in range(W):
            c = ((x * 255) // W, (y * 255) // H, ((x ^ y) * 7) & 255)
            px[x, y] = c + ((x * 3 + y) & 255,) if mode == "RGBA" else c
    d = ImageDraw.Draw(im)
    d.ellipse((W // 8, H // 6, W // 2, H // 2 + H // 4), fill=(200, 30, 40) + ((255,) if mode == "RGBA" else ()))
    d.rectangle((W // 2, H // 3, W - W // 10, H - H // 8), outline=(20, 20, 220) + ((255,) if mode == "RGBA" else ()), width=5)
    for k in range(0, W, 11):
        d.line((k, 0, k + H // 3, H // 5), fill=(250, 250, 250) + ((255,) if mode == "RGBA" else ()), width=2)
    return im
scene(416, 416).save(f"{w}/square.png")
scene(2448, 1056, "RGBA").save(f"{w}/wide.png")
scene(40, 30).save(f"{w}/tiny.png")
scene(640, 480).save(f"{w}/photo.jpg", quality=92)
PY

BUDGET=1024
# (no CUDA device: a skip, not four failures; any other error of the
# probe is a failure of its own)
if ! NURLLAMA_IMAGE_TOKENS=$BUDGET "$WORK/nurllama" vision-embed "$MM" "$WORK/tiny.png" "$WORK/probe.f32" >/dev/null 2>"$WORK/probe.err"; then
    if grep -q "needs a CUDA device" "$WORK/probe.err"; then
        echo "  SKIP (no CUDA device: $(tail -1 "$WORK/probe.err"))"; exit 0
    fi
    bad "probe embed: $(tail -1 "$WORK/probe.err")"
fi

echo "[2/2] vision-embed against transformers"
check() {  # name file rel_max cos_min
    local nm="$1" img="$2"
    if ! NURLLAMA_IMAGE_TOKENS=$BUDGET "$WORK/nurllama" vision-embed "$MM" "$img" "$WORK/ours.f32" > "$WORK/ours.txt" 2> "$WORK/ours.err"; then
        bad "$nm: vision-embed failed: $(tail -1 "$WORK/ours.err")"; return
    fi
    if ! CUDA_VISIBLE_DEVICES="" GGUF_PY="${GGUF_PY:-}" "$PY" tests/vision_ref.py "$MM" "$img" "$WORK/ref.f32" "$BUDGET" > "$WORK/ref.txt" 2> "$WORK/ref.err"; then
        bad "$nm: reference failed: $(tail -1 "$WORK/ref.err")"; return
    fi
    local r
    r=$("$PY" - "$WORK" "$3" "$4" <<'PY'
import sys, numpy as np
w, rmax, cmin = sys.argv[1], float(sys.argv[2]), float(sys.argv[3])
g1 = open(f"{w}/ours.txt").read().split()[:2]
g2 = open(f"{w}/ref.txt").read().split()[-2:]
if g1 != g2:
    print(f"grid {g1} vs reference {g2}"); sys.exit()
a = np.fromfile(f"{w}/ours.f32", dtype=np.float32)
b = np.fromfile(f"{w}/ref.f32", dtype=np.float32)
if a.size != b.size or a.size == 0:
    print(f"{a.size} values vs reference {b.size}"); sys.exit()
n = int(g1[0]) * int(g1[1])
a = a.reshape(n, -1); b = b.reshape(n, -1)
rel = float(np.linalg.norm(a - b) / np.linalg.norm(b))
cos = float(((a * b).sum(1) / np.linalg.norm(a, axis=1) / np.linalg.norm(b, axis=1)).min())
print(("ok " if rel <= rmax and cos >= cmin else "") + f"{g1[0]}x{g1[1]} tokens, rel {rel:.2e}, min cos {cos:.6f}")
PY
)
    case "$r" in ok*) ok "$nm: ${r#ok }";; *) bad "$nm: $r";; esac
}
check "square PNG" "$WORK/square.png" 1e-4 0.9999
check "wide RGBA PNG, scaled down to the budget" "$WORK/wide.png" 1e-4 0.9999
check "tiny PNG, scaled up to the minimum" "$WORK/tiny.png" 1e-4 0.9999
check "JPEG (decoders round apart)" "$WORK/photo.jpg" 5e-2 0.95

echo "vision_test: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
