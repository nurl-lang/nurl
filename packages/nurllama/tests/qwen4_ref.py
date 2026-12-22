# Reference for the qwen4exp architecture (HF `qwen4_exp_text`, Qwen4-35B-A3B):
# HF transformers' own Qwen4ExpForCausalLM, in float32, on a TINY random
# checkpoint this script makes. Nothing here shares code with the NURL side.
#
# The tiny model keeps every structural feature of Qwen4-35B-A3B at small
# sizes:
#   * hyper-connections: 4 residual streams in place of every layer norm —
#     the grouped stream norm, the low-rank sigmoid mixing gate, the 2·sigmoid
#     injection weights — and the final mixer as the output norm
#   * Gated DeltaNet layers (128-wide key and value heads, as the real
#     model's) with the sigmoid output gate, and every fourth layer Qwen
#     Sparse Attention: [q | gate] per head, Q/K norms, a partial interleaved
#     M-RoPE, and the QSA indexer with a budget of 16 tokens in blocks of 4,
#     so a prompt of a few dozen tokens already attends only the blocks its
#     indexer picks (plus the incomplete tail)
#   * the softmax-routed MoE, top-k renormalised, with a sigmoid-gated
#     shared expert
#   * the PLE n-gram hash embedding on layer 2 (1-based): bigram and trigram
#     hashes into one table, the key/query stream gate with its signed square
#     root, and the dilated causal conv
# Every norm weight, mixing weight and gate is randomised, so a missing or
# misplaced one changes the output.
#
# usage:
#   qwen4_ref.py make <outdir> <tokenizer-dir>    write the HF checkpoint
#   qwen4_ref.py logits <hfdir> "<id id …>" [q8_0]
#                                                 final-position logits (q8_0:
#                                                 of the weights as the
#                                                 converter's q8_0 stores them)
#   qwen4_ref.py greedy <hfdir> "<id id …>" <n>   n greedy ids (full
#                                                 recompute per step, no cache)
import os
import shutil
import sys

import torch


def make(outdir, tokdir):
    from transformers import Qwen4ExpTextConfig, Qwen4ExpForCausalLM
    torch.manual_seed(4242)
    cfg = Qwen4ExpTextConfig(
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
        moe_intermediate_size=64,
        shared_expert_intermediate_size=64,
        num_experts=8,
        num_experts_per_tok=2,
        hc_count=4,
        hc_lowrank=32,
        ple_layer_ids=[2],
        ple_embed_dim=2048,
        ple_conv_kernel_size=4,
        ngram_size=3,
        heads_per_ngram=8,
        ngram_vocab_size_base=1000,
        make_ngram_vocab_size_divisible_by=128,
        split_ngram_parts=1,
        indexer_n_heads=4,
        indexer_kv_heads=1,
        indexer_head_dim=32,
        indexer_budget=16,
        indexer_compress_ratio=4,
        output_gate_type="sigmoid",
        eos_token_id=248044,
        bos_token_id=248044,
        rope_parameters={"rope_type": "default", "rope_theta": 10_000_000.0, "partial_rotary_factor": 0.25,
                         "mrope_section": [2, 1, 1], "mrope_interleaved": True},
        max_position_embeddings=4096,
        tie_word_embeddings=False,
    )
    m = Qwen4ExpForCausalLM(cfg).to(torch.float32)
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
        # the random init's weights are small; a wider embedding makes the
        # logits spread so their order means something
        m.model.embed_tokens.weight.mul_(8.0)
        m.lm_head.weight.mul_(16.0)
        for name, p in m.named_parameters():
            if "ngram_embedding" in name:
                p.mul_(4.0)
    os.makedirs(outdir, exist_ok=True)
    m.save_pretrained(outdir, safe_serialization=True)
    # (the published GGUFs name the sparse layers' compress ratio; the
    # converter finds them by HF's older name for the layer type, which
    # transformers calls qwen_sparse_attention, from 5.27 indexed_attention)
    import json
    cp = os.path.join(outdir, "config.json")
    c = json.load(open(cp))
    c["layer_types"] = ["full_attention" if t in ("qwen_sparse_attention", "indexed_attention") else t for t in c["layer_types"]]
    json.dump(c, open(cp, "w"), indent=2)
    for f in ("tokenizer.json", "tokenizer_config.json", "chat_template.jinja"):
        if os.path.exists(os.path.join(tokdir, f)):
            shutil.copy(os.path.join(tokdir, f), os.path.join(outdir, f))


def add_mtp(outdir):
    """Give the checkpoint an MTP block, as the published ones carry under
    `mtp.*` (transformers' model ignores it on load; llama.cpp's converter
    --mtp writes it as the mtp-*.gguf sidecar): the last full-attention
    layer (a copy), random projections and norms, and a copy of the
    trunk's output mixer. Its drafts are random: a verification rejects
    them, and the decoder rolls every drafted position back."""
    import json
    from safetensors.torch import load_file, save_file
    cp = os.path.join(outdir, "config.json")
    c = json.load(open(cp))
    last = max(i for i, t in enumerate(c["layer_types"]) if t == "full_attention")
    g = torch.Generator().manual_seed(4343)
    files = [f for f in os.listdir(outdir) if f.endswith(".safetensors")]
    sd = {}
    for f in files:
        sd.update(load_file(os.path.join(outdir, f)))
    d = c["hidden_size"]
    hc = c["hc_count"]
    mtp = {}
    for k, v in sd.items():
        if k.startswith("model.layers.%d." % last):
            mtp["mtp.layers.0." + k.split(".", 3)[3]] = v.clone()
        elif k.startswith("model.hyper_connection_mixer."):
            mtp["mtp.hyper_connection_mixer." + k.split(".", 2)[2]] = v.clone()
    mtp["mtp.fc_embedding.weight"] = torch.randn(d, d, generator=g) / d ** 0.5
    mtp["mtp.fc_hidden.weight"] = torch.randn(d, d, generator=g) / d ** 0.5
    mtp["mtp.pre_fc_norm_embedding.weight"] = -0.4 + 0.8 * torch.rand(d, generator=g)
    mtp["mtp.pre_fc_norm_hidden.weight"] = -0.4 + 0.8 * torch.rand(d * hc, generator=g)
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
    from transformers import Qwen4ExpForCausalLM
    m = Qwen4ExpForCausalLM.from_pretrained(hfdir, torch_dtype=torch.float32, attn_implementation="eager")
    m.eval()
    if quant == "q8_0":
        with torch.no_grad():
            for name, p in m.named_parameters():
                if p.dim() >= 2 and "gate.weight" not in name and p.shape[-1] % 32 == 0:
                    p.copy_(q8_0(p))
    return m


def final_logits(m, ids):
    with torch.no_grad():
        out = m(torch.tensor([ids]), use_cache=False)
    return out.logits[0, -1]


def main():
    cmd = sys.argv[1]
    if cmd == "make":
        make(sys.argv[2], sys.argv[3])
        return
    if cmd == "mtp":
        add_mtp(sys.argv[2])
        return
    ids = [int(t) for t in sys.argv[3].split()]
    if cmd == "logits":
        m = load(sys.argv[2], sys.argv[4] if len(sys.argv) > 4 else None)
        for v in final_logits(m, ids).tolist():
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
