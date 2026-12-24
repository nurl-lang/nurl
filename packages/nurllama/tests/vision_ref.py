# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
#
# tests/vision_ref.py MMPROJ MAX_TOKENS IMAGE OUT [IMAGE OUT …] — the reference for
# nurllama's vision towers (src/vision.nu): HF transformers' own
# Qwen3VLVisionModel and Qwen2VLImageProcessor, or for a pixtral projector
# its PixtralVisionModel and Mistral3's projector behind an image resized as
# mistral_common does (cv2), the tower's weights read out of the mmproj GGUF
# (gguf-py: `pip install gguf`, or GGUF_PY=<llama.cpp>/gguf-py).
# Writes each image's token rows (f32) to its OUT and prints its token grid, a
# line each.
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

mmproj, max_tok = sys.argv[1], int(sys.argv[2])
pairs = list(zip(sys.argv[3::2], sys.argv[4::2]))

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


def arr(name):
    f = r.fields[name]
    return [f.parts[i].tolist()[0] for i in f.data]


def pixtral():
    import cv2
    from transformers.models.mistral3.configuration_mistral3 import Mistral3Config
    from transformers.models.mistral3.modeling_mistral3 import Mistral3MultiModalProjector
    from transformers.models.pixtral.configuration_pixtral import PixtralVisionConfig
    from transformers.models.pixtral.modeling_pixtral import PixtralVisionModel

    ne, nh, ps = kv("clip.vision.embedding_length"), kv("clip.vision.attention.head_count"), kv("clip.vision.patch_size")
    nl, proj = kv("clip.vision.block_count"), kv("clip.vision.projection_dim")
    side = kv("clip.vision.preproc_image_size", kv("clip.vision.image_size"))
    vc = PixtralVisionConfig(
        hidden_size=ne, intermediate_size=kv("clip.vision.feed_forward_length"), num_hidden_layers=nl,
        num_attention_heads=nh, image_size=side, patch_size=ps, hidden_act="silu",
        rope_parameters={"rope_type": "axial", "rope_theta": kv("clip.rope.freq_base")})
    vc._attn_implementation = "eager"
    eps = kv("clip.vision.attention.layer_norm_epsilon")
    cfg = Mistral3Config(vision_config=vc, spatial_merge_size=2, vision_feature_layer=-1,
                         multimodal_projector_bias=False, projector_hidden_act="gelu",
                         text_config={"model_type": "mistral", "hidden_size": proj, "rms_norm_eps": eps})
    tower, head = PixtralVisionModel(vc).float().eval(), Mistral3MultiModalProjector(cfg).float().eval()

    # (Mistral's own files turn neighbouring dims together, transformers' the
    # two halves of a head)
    def halves(w):
        return w.view(nh, ne // nh // 2, 2, ne).transpose(1, 2).reshape(ne, ne)

    sd = {"patch_conv.weight": tensor("v.patch_embd.weight"), "ln_pre.weight": tensor("v.pre_ln.weight")}
    for i in range(nl):
        t, g = f"transformer.layers.{i}.", f"v.blk.{i}."
        sd[t + "attention.q_proj.weight"] = halves(tensor(g + "attn_q.weight"))
        sd[t + "attention.k_proj.weight"] = halves(tensor(g + "attn_k.weight"))
        for hf, gg in (("attention.v_proj", "attn_v"), ("attention.o_proj", "attn_out"), ("attention_norm", "ln1"),
                       ("ffn_norm", "ln2"), ("feed_forward.gate_proj", "ffn_gate"), ("feed_forward.up_proj", "ffn_up"),
                       ("feed_forward.down_proj", "ffn_down")):
            sd[t + hf + ".weight"] = tensor(g + gg + ".weight")
    missing, unexpected = tower.load_state_dict(sd, strict=False)
    assert not [m for m in missing if "rotary" not in m] and not unexpected, (missing, unexpected)
    head.load_state_dict({
        "norm.weight": tensor("mm.input_norm.weight"), "patch_merger.merging_layer.weight": tensor("mm.patch_merger.weight"),
        "linear_1.weight": tensor("mm.1.weight"), "linear_2.weight": tensor("mm.2.weight")})

    # mistral_common's image encoder: over white, the longer side at most
    # `side`, up to whole tokens (fewer where the budget asks for it)
    dev = "cuda" if torch.cuda.is_available() else "cpu"
    tower, head = tower.to(dev), head.to(dev)
    mean, std = np.array(arr("clip.vision.image_mean")), np.array(arr("clip.vision.image_std"))
    for image, out in pairs:
        img = Image.open(image)
        if img.mode != "RGB":
            img = img.convert("RGBA")
            white = Image.new("RGBA", img.size, "WHITE")
            white.paste(img, (0, 0), img)
            img = white.convert("RGB")
        w, h = img.size
        ratio, tok = max(1.0, max(w, h) / side), 2 * ps
        while True:
            nx, ny = (max(1, round(w / ratio)) - 1) // tok + 1, (max(1, round(h / ratio)) - 1) // tok + 1
            if nx * ny <= max_tok:
                break
            ratio *= max(1.005, (nx * ny / max_tok) ** 0.5)
        px = cv2.resize(np.array(img, dtype=np.float32), (nx * tok, ny * tok), interpolation=cv2.INTER_CUBIC) / 255.0
        px = torch.from_numpy(((px - mean) / std).astype(np.float32).transpose(2, 0, 1))[None].to(dev)
        size = torch.tensor([[ny * tok, nx * tok]]).to(dev)
        with torch.no_grad():
            rows = head(tower(px, image_sizes=size).last_hidden_state.squeeze(0), size)
        rows.float().cpu().numpy().astype(np.float32).tofile(out)
        print(nx, ny, flush=True)



def qwen():
    # (nurllama resizes as Pillow does; from version 5 on that is a class of its
    # own, and the plain name resizes with torchvision, a few parts in a thousand off)
    try:
        from transformers.models.qwen2_vl.image_processing_pil_qwen2_vl import Qwen2VLImageProcessorPil as Qwen2VLImageProcessor  # noqa: E402
    except ImportError:
        from transformers.models.qwen2_vl.image_processing_qwen2_vl import Qwen2VLImageProcessor  # noqa: E402
    from transformers.models.qwen3_vl.configuration_qwen3_vl import Qwen3VLVisionConfig  # noqa: E402
    from transformers.models.qwen3_vl.modeling_qwen3_vl import Qwen3VLVisionModel  # noqa: E402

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
                                 image_mean=arr("clip.vision.image_mean"), image_std=arr("clip.vision.image_std"))
    dev = "cuda" if torch.cuda.is_available() else "cpu"
    model = model.to(dev)
    for image, out in pairs:
        enc = proc(images=[Image.open(image).convert("RGB")], return_tensors="pt")
        grid = enc["image_grid_thw"]
        with torch.no_grad():
            res = model(enc["pixel_values"].float().to(dev), grid_thw=grid.to(dev))
            rows = res[0] if isinstance(res, tuple) else res.pooler_output
        rows.float().cpu().numpy().astype(np.float32).tofile(out)
        print(int(grid[0, 2]) // 2, int(grid[0, 1]) // 2, flush=True)



projector = bytes(r.fields["clip.projector_type"].parts[-1]).decode()
{"pixtral": pixtral}.get(projector, qwen)()
