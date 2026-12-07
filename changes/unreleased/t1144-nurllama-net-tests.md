### Fixed

- **tokenizer 0.6.3: the qwen2, llama3 and qwen35 pre-split takes a multibyte lead character with the letters after it** (AGORA-1144). Their regex lets a run of letters open with one character that is no letter, digit or newline. The split looked for the letters one byte after that character's start, so a CJK comma, French quotes or a combining accent became a pre-token of its own, and the text got different ids. On LLaDA2.1-mini's vocabulary, `你好，世界！今天天气真好。` gave 8 ids where Hugging Face's tokenizers gives 6. This affects bailingmoe2, qwen2, qwen3, Qwen3.5/3.8, llama3 and GLM models. The new `packages/tokenizer/tests/presplit_test.sh` checks the three splits against the regexes themselves, with no download. Before the fix 19 of its 30 splits matched; now all 30 do. nurllama's `tests/bailing_tok_test.sh` passes again.

### Added

- **nurllama: `NURLLAMA_TC=0` turns the tensor-core matmuls off** (AGORA-1144). These are the f16 prefill GEMM, the skinny matvecs of 5–8 positions, the flash attention of `fattn_tc.nu` and the int8 prefill GEMM of `gemm8.nu`. The int8 x of the 1–8-position matvecs (`NURLLAMA_X8`) and the f16 KV cache (`NURLLAMA_KV`) are separate knobs: only with all three set (`NURLLAMA_TC=0 NURLLAMA_X8=0 NURLLAMA_KV=f32`) is every product f32, which is what the float-reference checks below run. The default is unchanged, and its logits are bit-identical to before.

### Changed

- **nurllama's tests against float references run the device in f32, and its int8-x matvecs are held to the rounding they do** (AGORA-1144). On CUDA, by default, several kernels round by design, as llama.cpp's do:
  - a matvec of 1–8 positions rounds x to int8 per 32 values (`lk_matvec_x8`, like q8_1);
  - a prefill of 9 or more positions rounds x the same way (`lk_gemm8`);
  - 5–8 positions multiply on the tensor cores in f16;
  - the KV cache is f16.

  `tests/infer_test.sh` (Q4_K_M, Q5_K_M, qwen2) and `tests/qwen3_test.sh` compared that default path against float numpy references at a tolerance of 1e-4 of the span, and failed. The int8 x alone put a quantised model's logits 1–2% of the span off. On Qwen3-0.6B q8_0 with float x, 5 positions were still 5.2e-4 off, from the f16 matvecs and KV cache. Now:
  - Those checks run the device with `NURLLAMA_X8=0 NURLLAMA_G8=0 NURLLAMA_TC=0 NURLLAMA_KV=f32`. It then matches the references as closely as the CPU backend: qwen3 5.6e-7 to 1e-6 of the span at 1, 5 and 13 tokens, where the CPU backend is at 6e-7 to 1e-6.
  - `tests/quant_mv_test.sh` checks `lk_matvec_x8` against an oracle that rounds x as `lk_quant_x8` does. Every type is within 0.9e-7 to 3e-7, f32's own error, where the old check allowed 1%. The f16 kernels keep their f16 checks there.
  - `infer_test`'s greedy-text checks still run the default path.
