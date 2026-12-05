### Performance

- **nurllama: IQ4_NL on the int8 prefill GEMM** (AGORA-1140). IQ4_NL weights (unsloth's UD quants mix a few in) no longer fall back to the f16 tensor-core GEMM: 1.1 → 0.42 ms a 512-position chunk on Qwen3.8-27B UD-Q5_K_XL, logits as close to the f16 reference as the other types.
