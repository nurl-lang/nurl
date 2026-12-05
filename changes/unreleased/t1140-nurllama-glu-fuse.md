### Performance

- **nurllama: SwiGLU fused into the up projection's int8 GEMM** (AGORA-1140). The epilogue gates by the gate projection and quantises the down projection's x directly (a second set of int8 buffers), so the separate SwiGLU pass and the float up output are gone. Bit-identical; about −1 ms a 512-position chunk on Qwen3.8-27B. `NURLLAMA_GLU=0` turns it off.
