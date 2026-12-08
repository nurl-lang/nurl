### Added

- **nurllama 0.37.0: the qwen35moe architecture** (AGORA-1186). This covers Qwen3.5/3.6-35B-A3B, the larger MoE models of the family and their finetunes. A file of this architecture stopped at "unsupported architecture 'qwen35moe'".
  - It is qwen35's hybrid of Gated DeltaNet and gated full attention, with a MoE block for every layer's FFN, run as llama.cpp runs it:
    - the router takes a softmax over every expert, keeps the top `expert_used_count` and renormalises their weights;
    - the routed experts are separate or fused `gate_up` stacks;
    - a shared expert is scaled by the sigmoid of its own gate.
  - The file's MTP block is a full-attention layer with that MoE, and it drafts one token a step.
  - Tokenizer, chat template and vision projector are qwen35's.
  - The routed experts go through the batched expert kernels, or through the expert cache when they do not fit.
  - Measured on an RTX 4090 with Qwen3.6-Fallen-Fabulist-35B-A3B i1-Q6_K (28.5 GB):
    - 7409 of its 10240 experts are resident; it takes 21.1 GB of device memory and 20 GB peak RSS;
    - decode runs at ~14 tok/s, and ~26 tok/s with the MTP drafts (0.93 kept a step);
    - a 512-token prefill runs at ~830 tok/s.
  - The same file gives llama.cpp's greedy text and top-5. The logprobs correlate at 0.985–0.9995.
  - `tests/qwen35moe_test.sh` checks a tiny random checkpoint against HF transformers, using llama.cpp's converter:
    - logits and greedy text, on CUDA and on the CPU backend;
    - q8_0;
    - the expert cache, byte for byte;
    - on CUDA, the MTP block's logits against a torch forward of the block (the hidden tap `nurllama mtplogits`), and its drafts.
  - Drafting with an MTP block runs on CUDA only. On the CPU backend the block is not loaded, and the README now says so.

### Fixed

- **nurllama: the on-device MoE router takes any number of experts** (AGORA-1186). Past 256 experts it picked the wrong ones. Qwen3.5-397B-A17B has 512.
  - The serial router kept 256 scores a position in per-thread arrays, but its loops ran over every expert. The checked kernel never wrote or read out of bounds: a store out of range does nothing and a read clamps. The routing was still wrong: on a 300-expert checkpoint the logits were 0.13 of the span off.
  - The CUDA router ran only up to 256 experts.
  - Past 256 experts a second serial router writes the scores over its logits, and a second CUDA router gives each thread every 256th expert. Up to 256 experts the router runs the same kernels as before, so its speed there is unchanged.
  - A model routing more than 32 experts a token, or with more than 64 groups, is refused at load.
  - `tests/qwen35moe_test.sh` checks a 300-expert, top-8 checkpoint against transformers.
- **nurllama: `--ctx max` gives a MoE whose experts do not fit a usable context** (AGORA-1186). It gave such a model 256 positions, too few for a web chat's system prompt (Qwen3.6-35B-A3B Q6_K on a 24 GB card).
  - The context was sized with every routed expert counted on the device; the expert cache then took the memory.
  - Now, on one device with no cache size set by `NURLLAMA_EXPERT_CACHE` or `NURLLAMA_EXPERT_SLOTS`, the context is reserved first, 32768 positions or the model's own, and the expert cache takes the rest. A cache size set by hand keeps it, and the context is what is left beside it. If that leaves fewer slots than a token's experts in every MoE layer, the context gives, down to 4096 positions; below that the load is refused.
  - `nurllama serve` logs the split: `context 32768, experts 7375/10240 on the device` for that Q6_K on a 24 GB card.
  - `NURLLAMA_DEVICE_MIB` sizes the context and the cache as if the device were smaller; `tests/qwen35moe_test.sh` uses it.
