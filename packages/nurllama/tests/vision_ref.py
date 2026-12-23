# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
#
# tests/vision_ref.py MMPROJ IMAGE OUT [MAX_TOKENS] — the reference for
# nurllama's vision tower (src/vision.nu): HF transformers' own
# Qwen3VLVisionModel and Qwen2VLImageProcessor, the tower's weights read out
# of the mmproj GGUF (gguf-py: `pip install gguf`, or GGUF_PY=<llama.cpp>/gguf-py).
# Writes the image's token rows (f32) to OUT and prints the token grid.
#
# Dev-only (python is never on an end-user path).
import os
import sys

import numpy as np
import torch

if os.environ.get("GGUF_PY"):
    sys.path.insert(0, os.environ["GGUF_PY"])
import gguf  # noqa: E402
from PIL import Image  # noqa: E402
# (nurllama resizes as Pillow does; from version 5 on that is a class of its
# own, and the plain name resizes with torchvision, a few parts in a thousand off)
try:
    from transformers.models.qwen2_vl.image_processing_pil_qwen2_vl import Qwen2VLImageProcessorPil as Qwen2VLImageProcessor  # noqa: E402
except ImportError:
    from transformers.models.qwen2_vl.image_processing_qwen2_vl import Qwen2VLImageProcessor  # noqa: E402
from transformers.models.qwen3_vl.configuration_qwen3_vl import Qwen3VLVisionConfig  # noqa: E402
from transformers.models.qwen3_vl.modeling_qwen3_vl import Qwen3VLVisionModel  # noqa: E402

mmproj, image, out = sys.argv[1], sys.argv[2], sys.argv[3]
max_tok = int(sys.argv[4]) if len(sys.argv) > 4 else 1024

r = gguf.GGUFReader(mmproj)


def kv(name, default=None):
    f = r.fields.get(name)
    if f is None:
        return default
    v = f.parts[f.data[0]]
    return v.tolist()[0] if len(v) == 1 else v.tolist()


def tensor(name):
    for t in r.tensors:
        if t.name == name:
            shape = [int(x) for x in reversed(t.shape)]
            if t.tensor_type == gguf.GGMLQuantizationType.BF16:
                raw = np.frombuffer(t.data.tobytes(), dtype=np.uint16).astype(np.uint32) << 16
                a = raw.view(np.float32)
            elif t.tensor_type in (gguf.GGMLQuantizationType.F32, gguf.GGMLQuantizationType.F16):
                a = np.asarray(t.data, dtype=np.float32)
            else:
                a = gguf.quants.dequantize(t.data, t.tensor_type)
            return torch.from_numpy(np.ascontiguousarray(a.reshape(shape), dtype=np.float32))
    raise KeyError(name)


ne = kv("clip.vision.embedding_length")
nl = kv("clip.vision.block_count")
cfg = Qwen3VLVisionConfig(
    depth=nl, hidden_size=ne, intermediate_size=kv("clip.vision.feed_forward_length"),
    num_heads=kv("clip.vision.attention.head_count"), in_channels=3,
    patch_size=kv("clip.vision.patch_size"), spatial_merge_size=kv("clip.vision.spatial_merge_size", 2),
    temporal_patch_size=2, out_hidden_size=kv("clip.vision.projection_dim"),
    num_position_embeddings=48 * 48, deepstack_visual_indexes=[], hidden_act="gelu_pytorch_tanh")
cfg._attn_implementation = "eager"
model = Qwen3VLVisionModel(cfg).float().eval()

sd = {
    "patch_embed.proj.weight": torch.stack([tensor("v.patch_embd.weight"), tensor("v.patch_embd.weight.1")], dim=2),
    "patch_embed.proj.bias": tensor("v.patch_embd.bias"),
    "pos_embed.weight": tensor("v.position_embd.weight"),
    "merger.norm.weight": tensor("v.post_ln.weight"),
    "merger.norm.bias": tensor("v.post_ln.bias"),
    "merger.linear_fc1.weight": tensor("mm.0.weight"),
    "merger.linear_fc1.bias": tensor("mm.0.bias"),
    "merger.linear_fc2.weight": tensor("mm.2.weight"),
    "merger.linear_fc2.bias": tensor("mm.2.bias"),
}
for i in range(nl):
    for hf, gg in (("norm1", "ln1"), ("norm2", "ln2"), ("attn.qkv", "attn_qkv"), ("attn.proj", "attn_out"),
                   ("mlp.linear_fc1", "ffn_up"), ("mlp.linear_fc2", "ffn_down")):
        sd[f"blocks.{i}.{hf}.weight"] = tensor(f"v.blk.{i}.{gg}.weight")
        sd[f"blocks.{i}.{hf}.bias"] = tensor(f"v.blk.{i}.{gg}.bias")
missing, unexpected = model.load_state_dict(sd, strict=False)
missing = [m for m in missing if "rotary" not in m]
assert not missing and not unexpected, (missing, unexpected)

ps = cfg.patch_size
proc = Qwen2VLImageProcessor(min_pixels=8 * (ps * 2) ** 2, max_pixels=max_tok * (ps * 2) ** 2,
                             patch_size=ps, temporal_patch_size=2, merge_size=2,
                             image_mean=kv("clip.vision.image_mean"), image_std=kv("clip.vision.image_std"))
img = Image.open(image).convert("RGB")
enc = proc(images=[img], return_tensors="pt")
grid = enc["image_grid_thw"]
dev = "cuda" if torch.cuda.is_available() else "cpu"
model = model.to(dev)
with torch.no_grad():
    res = model(enc["pixel_values"].float().to(dev), grid_thw=grid.to(dev))
    rows = res[0] if isinstance(res, tuple) else res.pooler_output
rows.float().cpu().numpy().astype(np.float32).tofile(out)
print(int(grid[0, 2]) // 2, int(grid[0, 1]) // 2)
