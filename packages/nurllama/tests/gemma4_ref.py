# Reference for the gemma4 architecture (HF `gemma4_text`): HF transformers'
# own Gemma4ForCausalLM, in float32, on a TINY random checkpoint this script
# makes. Nothing here shares code with the NURL side.
#
# The tiny model keeps every structural feature of Gemma-4 26B-A4B at small
# sizes:
#   * sliding layers and full layers with their own head width (head_dim /
#     global_head_dim), their own KV head count, their own RoPE base, and
#     the full layers' "proportional" partial rotary (llama.cpp's
#     rope_freqs); a sliding window of 6, so a prompt of a dozen tokens
#     already attends past it
#   * attention_k_eq_v: a full layer has no v_proj, its V is its raw K
#   * Q and K norms, the weightless V norm, attention scale 1.0
#   * the MoE block beside the dense MLP: a router reading the norm of the
#     residual scaled by its own vector over √hidden, softmax top-k
#     renormalised and times a per-expert scale, fused gate|up expert
#     weights, GeGLU, and post norms on both branches
#   * a per-layer output scalar, and the final logit softcap
# Every norm weight, router scale, per-expert scale and layer scalar is
# randomised, so a missing or misplaced one changes the output.
#
# usage:
#   gemma4_ref.py make <outdir> <tokenizer-dir> [dense]
#                                                 write the HF checkpoint
#                                                 (dense: no MoE block, a
#                                                 v_proj on every layer)
#   gemma4_ref.py logits <hfdir> "<id id …>" [q8_0 | q8_0x8]
#                                                 final-position logits (with
#                                                 q8_0: of the weights as the
#                                                 converter's q8_0 stores them;
#                                                 q8_0x8: and x rounded to int8
#                                                 where nurllama's int8 GEMM
#                                                 rounds it, see int8_x)
#   gemma4_ref.py greedy <hfdir> "<id id …>" <n>  n greedy ids (full
#                                                 recompute per step, no cache)
import os
import shutil
import sys

import torch


def make(outdir, tokdir, dense=False):
    from transformers import Gemma4TextConfig, Gemma4ForCausalLM
    torch.manual_seed(4141)
    cfg = Gemma4TextConfig(
        vocab_size=262144,
        # every width distinct (and heads·head_dim ≠ hidden), so a swapped
        # dimension cannot pass by coincidence; every matrix width a
        # multiple of 32, so a q8_0 conversion works
        hidden_size=96,
        intermediate_size=160,
        moe_intermediate_size=None if dense else 64,
        num_hidden_layers=6,
        num_attention_heads=4,
        num_key_value_heads=2,
        head_dim=32,
        global_head_dim=64,
        num_global_key_value_heads=1,
        # (the dense shape, 31B's: a full layer has its own v_proj)
        attention_k_eq_v=not dense,
        layer_types=["sliding_attention", "sliding_attention", "full_attention",
                     "sliding_attention", "sliding_attention", "full_attention"],
        sliding_window=6,
        enable_moe_block=not dense,
        num_experts=None if dense else 8,
        top_k_experts=None if dense else 3,
        final_logit_softcapping=30.0,
        hidden_size_per_layer_input=0,
        vocab_size_per_layer_input=262144,
        num_kv_shared_layers=0,
        rope_parameters={
            "sliding_attention": {"rope_type": "default", "rope_theta": 10_000.0},
            "full_attention": {"rope_type": "proportional", "partial_rotary_factor": 0.25, "rope_theta": 1_000_000.0},
        },
        tie_word_embeddings=True,
        max_position_embeddings=4096,
    )
    m = Gemma4ForCausalLM(cfg).to(torch.float32)
    with torch.no_grad():
        for name, p in list(m.named_parameters()) + list(m.named_buffers()):
            if name.endswith("norm.weight") or name.endswith(".scale") or name.endswith("per_expert_scale"):
                p.copy_(0.6 + 0.8 * torch.rand_like(p))
            elif name.endswith("layer_scalar"):
                p.copy_(0.5 + torch.rand_like(p))
        # the random init's weights are small; a wider embedding makes the
        # logits spread so their order means something
        m.model.embed_tokens.weight.mul_(8.0)
    os.makedirs(outdir, exist_ok=True)
    m.save_pretrained(outdir, safe_serialization=True)
    for f in ("tokenizer.json", "tokenizer_config.json", "chat_template.jinja", "special_tokens_map.json"):
        if os.path.exists(os.path.join(tokdir, f)):
            shutil.copy(os.path.join(tokdir, f), os.path.join(outdir, f))


def q8_0(w):
    # gguf-py's Q8_0 (what llama.cpp's converter writes), step for step in
    # float32 as it computes: blocks of 32 along the row, d = max|x| / 127,
    # q = round-half-away(x · (1/d)), d stored as f16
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


def q8_x(x):
    # The int8 GEMM's x (gemm8.nu, lk_quant_g8), step for step in float32:
    # blocks of 32 along the row, d = max|x| / 127, q = roundf(x · (1/d))
    # (half away from zero), the product read as q · d.
    sh = x.shape
    b = x.reshape(-1, 32)
    d = b.abs().amax(dim=1, keepdim=True) / 127
    inv = torch.where(d > 0, 1 / d, torch.zeros_like(d))
    v = b * inv
    q = torch.sign(v) * torch.floor(v.abs() + 0.5)
    return (q * d).reshape(sh)


def int8_x(quantised):
    # On CUDA, nurllama runs a prefill chunk's products on the int8 tensor
    # cores, and rounds x to int8 there (as llama.cpp's MMQ rounds it to
    # q8_1). That rounding is part of the result, and this tiny random model
    # magnifies it a hundredfold, so the int8 path is checked against a
    # reference that rounds x the same way. The products it takes
    # (lk_g8_ok): a q8_0 weight with rows of a multiple of 128 and at least
    # 16 of them, over a chunk of 9 or more positions. The tests' prompts
    # are all one such chunk or 64 + 40, so every position here rounds.
    # Returns the number of products rounded.
    linear = torch.nn.functional.linear
    n = [0]

    def lin(x, w, b=None):
        if id(w) in quantised and w.shape[-1] % 128 == 0 and w.shape[0] >= 16 and x.numel() // x.shape[-1] >= 9:
            n[0] += 1
            x = q8_x(x)
        return linear(x, w, b)
    torch.nn.functional.linear = lin
    return n


def load(hfdir, quant=None):
    from transformers import Gemma4ForCausalLM
    m = Gemma4ForCausalLM.from_pretrained(hfdir, torch_dtype=torch.float32, attn_implementation="eager")
    m.eval()
    m.int8_products = None
    if quant in ("q8_0", "q8_0x8"):
        # the weights the converter quantises: every projection and expert
        # stack and the embedding; norms, scales and the router stay f32
        quantised = set()
        with torch.no_grad():
            for name, p in m.named_parameters():
                if p.dim() >= 2 and "router" not in name and p.shape[-1] % 32 == 0:
                    p.copy_(q8_0(p))
                    quantised.add(id(p))
        if quant == "q8_0x8":
            m.int8_products = int8_x(quantised)
    return m


def final_logits(m, ids):
    with torch.no_grad():
        out = m(torch.tensor([ids]), use_cache=False)
    return out.logits[0, -1]


def main():
    cmd = sys.argv[1]
    if cmd == "make":
        make(sys.argv[2], sys.argv[3], len(sys.argv) > 4 and sys.argv[4] == "dense")
        return
    ids = [int(t) for t in sys.argv[3].split()]
    if cmd == "logits":
        m = load(sys.argv[2], sys.argv[4] if len(sys.argv) > 4 else None)
        logits = final_logits(m, ids)
        # (a q8_0x8 reference that rounded nothing would check nothing)
        if m.int8_products is not None and m.int8_products[0] == 0:
            sys.exit("q8_0x8: no product took the int8 rounding")
        for v in logits.tolist():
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
