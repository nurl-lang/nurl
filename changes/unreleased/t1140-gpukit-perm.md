### Added

- **gpukit: `PERM(x, y, s)`, byte selection in checked kernels** (AGORA-1140). CUDA's `__byte_perm`, with an exact CPU emulation: byte n of the result is byte `(s >> 4n) & 7` of y:x. Two of them look up a 16-entry byte table by 4-bit indices; nurllama's IQ4_XS prefill GEMM now decodes its codebook this way (−13…16%, bit-identical).
