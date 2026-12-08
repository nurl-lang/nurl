#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  tests/st_supplies_test.sh — the split planner counts a routed experts'
#  stack from the source the load takes it from (__lm_st_supplies against
#  __lm_st_experts): every expert's tensor, the fused tensor, and an
#  expert 0 with a later expert missing (the GGUF's stack, not the
#  source's). Runs tests/st_supplies_test.nu on four tiny safetensors
#  files written here.
#
#  Needs python3 (standard library only).
#
#  Run from the package dir:  ./tests/st_supplies_test.sh
# ============================================================
set -u
cd "$(dirname "$0")/.."
REPO_ROOT="$(cd ../.. && pwd)"
if [ -n "${NURL:-}" ]; then :;
elif [ -x "$REPO_ROOT/nurl.sh" ]; then NURL="$REPO_ROOT/nurl.sh"; export NURL_STDLIB="${NURL_STDLIB:-$REPO_ROOT}";
else NURL="nurl"; fi
command -v python3 >/dev/null || { echo "  SKIP (python3 required)"; exit 0; }

WORK="$(mktemp -d -t nurllama-stsup.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
for d in gguf safetensor tokenizer gpu http grad nn gpukit tensor hub nurldb; do
    [ -e "deps/$d" ] || { mkdir -p deps && ln -s "../../$d" "deps/$d"; }
done

# Four files, every tensor an f32 [1, 1]: four experts' gate/up/down
# ("all"), the same with expert 2 gone ("gap"), transformers 5's fused
# gate_up_proj / down_proj ("fused"), and an unrelated tensor ("none").
python3 - "$WORK" <<'PY'
import json, struct, sys
def write(path, names):
    hdr, off = {}, 0
    for n in names:
        hdr[n] = {"dtype": "F32", "shape": [1, 1], "data_offsets": [off, off + 4]}
        off += 4
    h = json.dumps(hdr).encode()
    h += b" " * (-len(h) % 8)
    with open(path, "wb") as f:
        f.write(struct.pack("<Q", len(h)) + h + b"\0" * off)
P = "model.layers.0.mlp.experts."
every = [f"{P}{e}.{p}.weight" for e in range(4) for p in ("gate_proj", "up_proj", "down_proj")]
d = sys.argv[1]
write(f"{d}/all.safetensors", every)
write(f"{d}/gap.safetensors", [n for n in every if f".experts.2." not in n])
write(f"{d}/fused.safetensors", [P + "gate_up_proj", P + "down_proj"])
write(f"{d}/none.safetensors", ["model.norm.weight"])
PY

if ! $NURL tests/st_supplies_test.nu "$WORK/sts" >/dev/null 2>"$WORK/build.err"; then
    echo "FAIL: could not build tests/st_supplies_test.nu:"; tail -5 "$WORK/build.err"; exit 1
fi
out=$(NURL_GPU=cpu ST_DIR="$WORK" "$WORK/sts" 2>&1); rc=$?
echo "$out"
if [ $rc -eq 0 ] && grep -q "all cases hold" <<<"$out"; then
    echo "== st_supplies tests: PASS=1 FAIL=0"; exit 0
fi
echo "== st_supplies tests: PASS=0 FAIL=1"; exit 1
