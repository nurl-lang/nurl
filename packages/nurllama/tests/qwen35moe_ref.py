# Reference for the qwen35moe architecture (HF `qwen3_5_moe_text`:
# Qwen3.5/3.6-35B-A3B and the larger MoE ones): HF transformers' own
# Qwen3_5MoeForCausalLM, in float32, on a TINY random checkpoint this script
# makes. Nothing here shares code with the NURL side.
#
# The tiny model keeps every structural feature of Qwen3.6-35B-A3B at small
# sizes:
#   * Gated DeltaNet layers (128-wide key and value heads, as the real
#     model's, two value heads a key head) with the silu-gated output norm,
#     and every fourth layer gated full attention: [q | gate] per head, Q/K
#     norms, a partial interleaved M-RoPE
#   * the MoE block on every layer: a softmax router over 16 experts picking
#     4, renormalised, beside a shared expert scaled by the sigmoid of its
#     own gate
#   * (with `mtp`) the multi-token-prediction block, as the published
#     checkpoints carry it under mtp.*: one full-attention layer with its
#     own MoE, eh_proj over [enorm(e) | hnorm(h)], its own output norm
# Every norm weight and gate is randomised, so a missing or misplaced one
# changes the output.
#
# usage:
#   qwen35moe_ref.py make <outdir> <tokenizer-dir> [<experts> <top-k> [<expert-ff> [<context>]]]
#                                                   write the HF checkpoint
#                                                   (16 experts, 4 a token)
#   qwen35moe_ref.py mtp <outdir>                   give it an MTP block
#   qwen35moe_ref.py logits <hfdir> "<id id …>" [q8_0]
#                                                   final-position logits
#                                                   (q8_0: of the weights as
#                                                   the converter's q8_0
#                                                   stores them)
#   qwen35moe_ref.py greedy <hfdir> "<id id …>" <n> n greedy ids (full
#                                                   recompute per step)
#   qwen35moe_ref.py mtplogits <hfdir> "<t0 … tN>"  the MTP block's logits at
#                                                   its last row (mtp_logits)
import json
import os
import shutil
import sys

import torch


def make(outdir, tokdir, n_exp=16, top_k=4, moe_ff=64, max_pos=4096):
    from transformers import Qwen3_5MoeTextConfig, Qwen3_5MoeForCausalLM
    torch.manual_seed(3535)
    cfg = Qwen3_5MoeTextConfig(
        vocab_size=248320,
        hidden_size=96,
        num_hidden_layers=8,
        num_attention_heads=4,
        num_key_value_heads=2,
        head_dim=32,
        linear_conv_kernel_dim=4,
        linear_key_head_dim=128,
        linear_value_head_dim=128,
        linear_num_key_heads=2,
        linear_num_value_heads=4,
        moe_intermediate_size=moe_ff,
        shared_expert_intermediate_size=48,
        num_experts=n_exp,
        num_experts_per_tok=top_k,
        eos_token_id=248044,
        bos_token_id=248044,
        rope_parameters={"rope_type": "default", "rope_theta": 10_000_000.0, "partial_rotary_factor": 0.25,
                         "mrope_section": [2, 1, 1], "mrope_interleaved": True},
        max_position_embeddings=max_pos,
        tie_word_embeddings=False,
    )
    m = Qwen3_5MoeForCausalLM(cfg).to(torch.float32)
    with torch.no_grad():
        for name, p in list(m.named_parameters()):
            if p.dim() == 1 or name.endswith("norm.weight") or "layernorm" in name:
                # norms are (1 + w) or plain gains: spread them around their centre
                if name.endswith("A_log"):
                    p.copy_(torch.log(0.5 + 4 * torch.rand_like(p)))
                elif name.endswith("dt_bias"):
                    p.copy_(-1 + 2 * torch.rand_like(p))
                elif "linear_attn.norm" in name:
                    p.copy_(0.6 + 0.8 * torch.rand_like(p))
                else:
                    p.copy_(-0.4 + 0.8 * torch.rand_like(p))
            elif p.abs().max() == 0:
                p.copy_(0.05 * torch.randn_like(p))
            elif "experts" in name:
                # (the experts' stacks start empty, not initialised)
                p.copy_(0.05 * torch.randn_like(p))
        # the random init's weights are small; a wider embedding makes the
        # logits spread so their order means something, and a router with
        # larger logits makes its choices decisive (a near-tie between two
        # experts would turn on rounding)
        m.model.embed_tokens.weight.mul_(8.0)
        m.lm_head.weight.mul_(16.0)
        for name, p in m.named_parameters():
            if name.endswith("mlp.gate.weight"):
                p.mul_(8.0)
            if name.endswith("shared_expert_gate.weight"):
                p.mul_(4.0)
    os.makedirs(outdir, exist_ok=True)
    m.save_pretrained(outdir, safe_serialization=True)
    for f in ("tokenizer.json", "tokenizer_config.json"):
        if os.path.exists(os.path.join(tokdir, f)):
            shutil.copy(os.path.join(tokdir, f), os.path.join(outdir, f))


def add_mtp(outdir):
    """Give the checkpoint an MTP block under mtp.* (transformers' model
    ignores it on load; llama.cpp's converter writes it as blk.<n_layer>
    with its nextn tensors): the last full-attention layer's shapes —
    attention and MoE — each tensor that layer's scaled by a random factor
    per element (so a block that read the trunk's layer in place of its own
    is caught), random eh_proj and norms. Its drafts are random: a
    verification rejects them, and the decoder rolls every drafted position
    back."""
    from safetensors.torch import load_file, save_file
    cp = os.path.join(outdir, "config.json")
    c = json.load(open(cp))
    last = max(i for i, t in enumerate(c["layer_types"]) if t == "full_attention")
    g = torch.Generator().manual_seed(3636)
    files = [f for f in os.listdir(outdir) if f.endswith(".safetensors")]
    sd = {}
    for f in files:
        sd.update(load_file(os.path.join(outdir, f)))
    d = c["hidden_size"]
    mtp = {}
    for k, v in sd.items():
        if k.startswith("model.layers.%d." % last):
            mtp["mtp.layers.0." + k.split(".", 3)[3]] = v * (0.5 + torch.rand(v.shape, generator=g))
    mtp["mtp.fc.weight"] = torch.randn(d, 2 * d, generator=g) / (2 * d) ** 0.5
    mtp["mtp.pre_fc_norm_embedding.weight"] = -0.4 + 0.8 * torch.rand(d, generator=g)
    mtp["mtp.pre_fc_norm_hidden.weight"] = -0.4 + 0.8 * torch.rand(d, generator=g)
    mtp["mtp.norm.weight"] = -0.4 + 0.8 * torch.rand(d, generator=g)
    save_file({k: v.contiguous() for k, v in mtp.items()}, os.path.join(outdir, "model-mtp.safetensors"), metadata={"format": "pt"})
    idx = os.path.join(outdir, "model.safetensors.index.json")
    if os.path.exists(idx):
        ix = json.load(open(idx))
        for k in mtp:
            ix["weight_map"][k] = "model-mtp.safetensors"
        json.dump(ix, open(idx, "w"), indent=2)
    c["mtp_num_hidden_layers"] = 1
    json.dump(c, open(cp, "w"), indent=2)


def q8_0(w):
    # gguf-py's Q8_0, step for step in float32 (see gemma4_ref.py)
    sh = w.shape
    b = w.reshape(-1, 32).to(torch.float32)
    d = b.abs().amax(dim=1, keepdim=True) / 127
    inv = torch.where(d == 0, torch.zeros_like(d), 1 / d)
    x = b * inv
    a = x.abs()
    fl = torch.floor(a)
    q = torch.sign(x) * (fl + torch.floor(2 * (a - fl)))
    d16 = d.to(torch.float16).to(torch.float32)
    return (q * d16).reshape(sh)


def load(hfdir, quant=None):
    from transformers import Qwen3_5MoeForCausalLM
    m = Qwen3_5MoeForCausalLM.from_pretrained(hfdir, torch_dtype=torch.float32, attn_implementation="eager")
    m.eval()
    if quant == "q8_0":
        # (what the converter keeps in f32 stays: the 1-D tensors, the
        # router, the shared expert's gate and the conv; a matrix whose
        # rows are not a whole number of 32-blocks it stores as f16)
        with torch.no_grad():
            for name, p in m.named_parameters():
                if p.dim() < 2 or name.endswith("mlp.gate.weight") or "shared_expert_gate" in name or "conv1d" in name:
                    continue
                if p.shape[-1] % 32 == 0:
                    p.copy_(q8_0(p))
                else:
                    p.copy_(p.to(torch.float16).to(torch.float32))
    return m


def final_logits(m, ids):
    with torch.no_grad():
        out = m(torch.tensor([ids]), use_cache=False)
    return out.logits[0, -1]


def mtp_logits(m, hfdir, ids):
    """The MTP block's logits after ids t0 … tN, as vLLM's Qwen3-Next MTP
    and llama.cpp run it: the model's final (normed) hidden h_i over
    t0 … t(N-1); row i takes [pre_fc_norm_embedding(embed(t(i+1))) |
    pre_fc_norm_hidden(h_i)] through mtp.fc, then the MTP layer (full
    attention, causal over the rows, row i at position i; its MoE), then
    mtp.norm and the shared lm_head: the last row's logits."""
    from safetensors.torch import load_file
    from transformers.masking_utils import create_causal_mask
    from transformers.models.qwen3_5_moe.modeling_qwen3_5_moe import Qwen3_5MoeDecoderLayer, Qwen3_5MoeRMSNorm
    cfg = m.config
    sd = load_file(os.path.join(hfdir, "model-mtp.safetensors"))
    d = cfg.hidden_size
    full = max(i for i, t in enumerate(cfg.layer_types) if t == "full_attention")
    layer = Qwen3_5MoeDecoderLayer(cfg, full).to(torch.float32).eval()
    pre = "mtp.layers.0."
    ls = {k[len(pre):]: v for k, v in sd.items() if k.startswith(pre)}
    # (the checkpoint keeps an expert's projections apart; the layer holds
    # them stacked, [gate | up] in one)
    ne = cfg.num_experts
    ls["mlp.experts.gate_up_proj"] = torch.stack([torch.cat([ls.pop("mlp.experts.%d.gate_proj.weight" % e),
                                                             ls.pop("mlp.experts.%d.up_proj.weight" % e)]) for e in range(ne)])
    ls["mlp.experts.down_proj"] = torch.stack([ls.pop("mlp.experts.%d.down_proj.weight" % e) for e in range(ne)])
    layer.load_state_dict(ls, strict=True)
    norms = {}
    for n in ("pre_fc_norm_embedding", "pre_fc_norm_hidden", "norm"):
        nm = Qwen3_5MoeRMSNorm(d, eps=cfg.rms_norm_eps)
        nm.load_state_dict({"weight": sd["mtp.%s.weight" % n]})
        norms[n] = nm
    fc = torch.nn.Linear(2 * d, d, bias=False)
    fc.load_state_dict({"weight": sd["mtp.fc.weight"]})
    with torch.no_grad():
        h = m.model(torch.tensor([ids[:-1]]), use_cache=False).last_hidden_state
        e = m.model.embed_tokens(torch.tensor([ids[1:]]))
        x = fc(torch.cat([norms["pre_fc_norm_embedding"](e), norms["pre_fc_norm_hidden"](h)], dim=-1))
        pos = torch.arange(x.shape[1]).view(1, -1)
        pe = m.model.rotary_emb(x, pos[None].expand(3, 1, -1))
        mask = create_causal_mask(config=cfg, inputs_embeds=x, attention_mask=None, past_key_values=None, position_ids=pos)
        y = layer(x, position_embeddings=pe, attention_mask=mask, position_ids=pos)
        if isinstance(y, tuple):
            y = y[0]
        return m.lm_head(norms["norm"](y))[0, -1]


def main():
    cmd = sys.argv[1]
    if cmd == "make":
        make(sys.argv[2], sys.argv[3], *[int(a) for a in sys.argv[4:8]])
        return
    if cmd == "mtp":
        add_mtp(sys.argv[2])
        return
    ids = [int(t) for t in sys.argv[3].split()]
    if cmd == "logits":
        m = load(sys.argv[2], sys.argv[4] if len(sys.argv) > 4 else None)
        for v in final_logits(m, ids).tolist():
            print("%.6f" % v)
    elif cmd == "mtplogits":
        m = load(sys.argv[2])
        for v in mtp_logits(m, sys.argv[2], ids).tolist():
            print("%.6f" % v)
    elif cmd == "greedy":
        m = load(sys.argv[2])
        n = int(sys.argv[4])
        out = []
        for _ in range(n):
            t = int(final_logits(m, ids).argmax())
            out.append(t)
            ids = ids + [t]
        print(" ".join(map(str, out)))


if __name__ == "__main__":
    main()
