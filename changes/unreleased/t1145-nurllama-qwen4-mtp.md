### Added

- **nurllama 0.36.0: Qwen4 drafts with its MTP block** (AGORA-1145).
  Qwen4's repositories ship the multi-token-prediction block as a GGUF of
  its own (`mtp-<model>-<quant>.gguf`: one QSA layer with its MoE, the
  projection of the token and the trunk's four hyper-connected streams,
  and an output mixer). nurllama loads it with a qwen4exp model and
  decodes speculatively with it: the block drafts, the model verifies the
  drafts in one batch, and greedy text is the plain decode's byte for
  byte. The file is the one `--mtp FILE` names (or the `mtp` key of
  `nurllama start`'s config), else the one pulled with the model, else
  one beside it, else one hub has cached from the model's repository —
  the best of the files that fit the model. Fetching a Qwen4 GGUF by its
  hub ref, or `nurllama pull`, fetches it too; a pull records it in the
  model's manifest (no model of its own: `rm` removes it with the last
  model holding it), and `pull hf.co/…` reads `$HF_ENDPOINT`. The sidecar's output and token
  tables are not loaded (the model's are the same up to rounding); the
  block takes ~1.2 GB of device memory, and under `--ctx max` it is left
  off (the context takes that room). `--mtp off` or `NURLLAMA_MTP=0` runs
  without it. A MoE block drafts one token a step by default (a
  verification of Qwen4-35B-A3B reads every position's experts): on an
  RTX 4090, ~0.85 of the drafts are kept and the Q4_K_M decodes at ~170
  tok/s, ~130 without. The per-layer-embedding convolution keeps the
  history of every drafted position, so a rejected draft rolls it back.
  `tests/qwen4_test.sh` checks the block found, named and refused, and
  the greedy text drafting 1 and 3 a step against the plain decode inside
  and past the QSA budget and past a prefill chunk (a tiny random block
  from llama.cpp's converter, every draft rolled back);
  `QWEN4_MTP_MODEL=…` adds the real model's accepting side.

- **nurllama: SVG images in the web chat.** A finished ```` ```svg ````
  block in a reply (or an `xml`/`html` block that is an `<svg>`) shows as
  the image, like a mermaid diagram (*Source* / *SVG* / *Copy*, larger on
  a click). It is an `<img>` of a data: URL, never markup in the page: a
  script or an external reference in the SVG neither runs nor loads.

### Fixed

- **nurllama: the web chat page runs its script again** (0.35.0 broke
  it). A `\n` inside the page's NURL string became a raw line break in a
  JavaScript string literal, so the page stopped at "connecting…" with
  no model menu. `tests/webui_test.sh` now runs `node --check` on the
  script the server sends.

### Performance

- **gguf 0.6.5: `gguf_tensor_at g idx`, one tensor's record.**
  `gguf_dequant_range` and `gguf_dequant` read the tensor they decode
  through `gguf_tensors`, which copies the whole tensor table, names and
  all, on every call. nurllama gathers Qwen4's per-layer-embedding rows
  one `gguf_dequant_range` at a time (16 a token), so a 2048-token
  prefill copied the 1000-entry table 65536 times: half the prefill was
  that host work. Both now read the one record. nurllama reads tensor
  records through it wherever it looks up one (the token table's rows,
  expert stacks, vision tensors, finetune). Qwen4-35B-A3B Q4_K_M on an
  RTX 4090: prefill 800 → 2370 tok/s, decode 117 → 130 tok/s; the
  output is unchanged.
