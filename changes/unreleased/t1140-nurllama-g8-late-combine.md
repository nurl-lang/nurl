### Performance

- **nurllama: prefill ~6% faster** (AGORA-1140). The int8 GEMM's prefetched weight words are combined and shifted where the next tile is stored instead of right after they load, so no warp waits on global memory in the middle of the MMA phase. Q6_K GEMM time −11%, Q5_K −3%, bit-identical output. Q6_K also scales a k32 step's two k16 sums by the x scale once (−4% more). pp512 on Qwen3.8-27B UD-Q5_K_XL (RTX 4090) 2820 → 2960–3030 tok/s.
