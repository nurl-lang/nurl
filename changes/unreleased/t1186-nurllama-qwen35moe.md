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
    - the MTP drafts.
