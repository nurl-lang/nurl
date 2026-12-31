# Changelog — nurllama

All notable changes to the `nurllama` package.

## [0.57.2] — 2026-12-31

Requires NURL 0.109.0, as nurldb 0.5 does. (0.57.1 said 0.106.0, with which it does not compile.)

### Changed

- **The history of the web chat is kept with nurldb 0.5** (AGORA-2175). The database
  is brought to its new version when the server first opens it, and nurllama 0.57.1
  and before cannot open it after that.

## [0.57.1] — 2026-12-30

Requires NURL 0.106.0.

### Performance

- **A token of a reply costs the same however long the reply before it**
  (AGORA-2070). Where the reasoning ends, whether a stop sequence has come and
  where a call begins was looked for from the start of the reply after every
  token, on copies of it: 15 seconds in all for a reply of 128,000 tokens, on
  the thread that feeds the GPU. Now it is a fiftieth of a second.

### Fixed

- With gemma4, the start of a stop sequence is held back from the first byte
  behind the thought channel; it was looked for from inside the closing tag.

## [0.57.0] — 2026-12-29

Requires NURL 0.106.0.

### Added

- DFlash draft models (AGORA-1940): a `dflash-*.gguf` beside a model proposes 15
  tokens at once, which the model verifies in one step. It runs on a second card
  where there is one with the memory, a GTX 970 included.
- `NURLLAMA_STREAM_CPU=N`: the sixteenths of the streamed rows that the CPU
  multiplies (0: none; by default measured at the load).

### Performance

- While a q8_0 matrix that does not fit crosses the bus, the CPU multiplies its
  last rows where they lie, in RAM (AGORA-1941).
- A layer that attends a sliding window keeps the window's KV rows and a chunk
  and a half more, not one for every position of the context (AGORA-1939): what
  that frees holds more of the model on the device.
- A load pages the file in and locks the memory beside the uploads (AGORA-1959).
- A prompt's short last chunk goes with the one before it: its matrices do not
  cross the bus twice.

### Fixed

- Muse Glimmer: a message begun before the last one ended is a message of its
  own.
- A call's argument whose schema allows a number and a boolean: Python's `True`
  and `False` are the boolean.
- `tests/gemma4_test.sh` can be run: it was no executable file.

## [0.56.0] — 2026-12-29

Requires NURL 0.106.0.

### Added

- The `dory2` architecture (AGORA-2029): NVIDIA's Nemotron Labs Dory 2.0, whose
  middle layers run one to four times a token, from its GGUF or its bf16
  checkpoint directory, with its chat dialect and tool calls. `NURLLAMA_LOOPS`
  and a request's `num_loops` choose the loops. Logits are within 1e-4 of the
  span of llama.cpp's f32 ones on the real model.
- A looped model drafts for itself at one loop (AGORA-2031): Dory 2.0 at four
  loops replies at 75 to 92 tokens a second for 63 on an RTX 4090, the same
  text. The first token does not wait for it.
- `min_tokens` in requests to the OpenAI endpoints and the web chat, as in vLLM:
  the turn does not end before the reply has so many tokens, its reasoning among
  them. The web chat has a field for it, and its limit of tokens takes any
  number, or none.

### Performance

- A prompt's attention runs on the tensor cores for heads of 64 and 128 values
  too, and for more than eight query heads a KV head that divide into blocks
  of eight or fewer (AGORA-1951); it did for heads of 256 and up to eight. 4096 positions behind 32 768 f16 rows, 32 heads
  of 128 over 8 KV heads, take 29 ms a layer on an RTX 4090 for 254.
- A verification of drafts goes through the KV rows once for up to four
  positions, not once each: 0.56 ms for 1.40 behind 65 536 rows of a layer of
  24 heads.
- bf16 matrices of a dense model are packed as its f16 ones are, and a packed
  product applies its activation and gate as it is stored.

### Fixed

- A tekken tokenizer whose file says that no `<s>` goes before a text got one
  all the same.

## [0.55.0] — 2026-12-29

Requires NURL 0.106.0.

### Performance

- A dense model's f16 matrices are packed on their way to the device where
  their values came from bf16 (AGORA-1938): 12¼ bits a value for 16, and every
  value the same to the bit. They run a prompt on the tensor cores, where an
  f16 matrix ran one position at a time. A tensor whose values do not pack
  stays as it is. `NURLLAMA_PACK=0` packs none.

## [0.54.0] — 2026-12-29

Requires NURL 0.106.0.

### Performance

- A Qwen4 prompt's embedding rows are read from the disk by up to four threads,
  its chunks in turns, for the one that asked for fewer than the disk can give
  (AGORA-2028). With nothing of the file in memory, Qwen4-35B-A3B Q8_0 on an
  RTX 4090 starts to answer a prompt of 64 000 tokens after 12.0 s for 12.5, and
  one of 16 000 after 3.4 s for 3.5. The same text to the letter.

### Added

- `NURLLAMA_VERBOSE` says how long a prompt stood still for its embedding rows.

## [0.53.0] — 2026-12-29

Requires NURL 0.106.0.

### Performance

- A Qwen4 step's kernels take about 14 % less time, their results the same to
  the bit (AGORA-2010): its q8_0 experts run in two launches for four, its
  softmax router picks by warp shuffles, what the int8 products read is
  quantised by the kernel that writes it, and several small kernels no longer
  wait for one read after another. `nurllama bench` on Qwen4-35B-A3B Q8_0 and an
  RTX 4090 decodes at 113 tok/s for 99. On CUDA, a step of any model
  with q8_0 SwiGLU experts read in rows of 1024 and more, or with a softmax
  router of up to 256 experts in one group, gets its part of it.

## [0.52.1] — 2026-12-29

### Changed

- Helpers the tests call too are named with one underscore, as the next NURL
  release asks. No behaviour changed.

## [0.52.0] — 2026-12-29

Requires NURL 0.106.0.

### Performance

- A Qwen4 context takes 42 % less memory a position with q4 KV rows
  (AGORA-2008). The indexer kept each position's raw key, 512 bytes a layer,
  though nothing reads one once its block of four is pooled; it keeps the last
  16 now, and a snapshot carries them. The expert cache gets the memory: at
  989 000 tokens 4154 experts are on an RTX 4090 for 2497, and Qwen4-35B-A3B
  Q8_0 decodes at 58 tok/s there for 39; at 505 000 at 66 for 60, at 128 000 at
  82 for 79. The same text to the letter.

## [0.51.0] — 2026-12-29

Requires NURL 0.106.0.

### Performance

- A Qwen4 step no longer waits for its 16 embedding rows before it starts
  (AGORA-2019). A thread asks the disk for them as soon as the token is known —
  with drafts, before the draft is made — and layer 0, which needs none of them,
  runs meanwhile; the kernels then read them where they lie, with no upload.
  Qwen4-35B-A3B Q8_0 on an RTX 4090 decodes about 1.5 % faster, the same text
  to the letter.

## [0.50.0] — 2026-12-29

Requires NURL 0.106.0.

### Performance

- A Qwen4 prompt sends for the experts it will most likely want before a
  layer's mixers run, not after its router has named them (AGORA-2018): the
  counts of what was picked so far — by earlier prompts and by this one's
  earlier windows — foresee nearly all of them, and the bus had stood idle
  meanwhile. Qwen4-35B-A3B Q8_0 on an RTX 4090, to the first
  token, the same text to the letter: 16 000 tokens in 3.5 s for 4.3, 64 000 in
  12.7 for 13.7, 2000 in 1.47 for 1.56. `early=` in the verbose log's
  `[experts]` line counts them.

## [0.49.0] — 2026-12-29

Requires NURL 0.106.0.

### Performance

- A long Qwen4 prompt reads and decodes each of its streamed experts once for
  eight chunks of 512 positions, not once a chunk (AGORA-2011). Its router reads
  what the layer's mixer leaves, so the mixers of up to 32 chunks run first, and
  then their experts together, as NemoChonk's do. The rotary positions go to the
  device once a prompt, not once a layer and chunk, where each copy waited for
  everything the device had to do. Qwen4-35B-A3B Q8_0 on an RTX 4090, to the
  first token, the same text to the letter: 64 000 tokens in 13.7 s for 23.6,
  16 000 in 4.3 for 7.0, 2000 in 1.56 for 1.99, 989 000 in 342 for 512. Decode
  is as fast as before.

## [0.48.0] — 2026-12-28

Requires NURL 0.106.0.

### Added

- The `muse-glimmer` architecture (AGORA-1933): Muse Glimmer 1.5 30B and its
  finetunes, with its chat dialect: reasoning, tool calls and the four
  reasoning efforts, in the web chat and over both APIs. On the Q8 file of a
  finetune, token ids and 80 tokens of greedy text are llama.cpp's; a tiny
  model's logits are within 5e-6 of a numpy reference, on CUDA and on the CPU
  backend.
- A dense GGUF model larger than the device runs: the FFN matrices it has no
  room for stay in RAM and stream through it, each on its way while the layers
  before it run, so that the bus is never idle. The 35 GB file above runs on a 24 GB RTX 4090 with 31 GB of RAM,
  at the bus's rate. `NURLLAMA_STREAM=MiB` streams more than has to.

### Changed

- Requires tokenizer 0.7.2 (Llama 4's split), gpu 0.19.8 and gpukit 0.13.11.
- A request whose `tool_choice` names one function gets back only calls to that
  function, whatever else the model calls (every dialect). A call to a function
  the request did not offer is text in the reply, over the OpenAI API.

## [0.47.2] — 2026-12-25

Requires NURL 0.106.0.

### Changed

- Requires image 0.8.1, which decodes a JPEG about eight times as fast as 0.7
  did, to the very pixels Pillow and libjpeg-turbo give. No code changed in
  this package.

## [0.47.1] — 2026-12-24

### Changed

- The web chat's history is kept by nurldb 0.4: what a conversation's changes
  leave behind is taken out again, so the database grows with the
  conversations and not with their updates. A database of an earlier version
  opens as it is; an earlier nurllama no longer opens it afterwards.

## [0.47.0] — 2026-12-24

### Added

- NemoChonk sees images (AGORA-1571): its Pixtral projector, the `mmproj-*.gguf`
  of its repositories, is read — in the web chat, over both APIs and from ncode.
  Checked against HF transformers' PixtralVisionModel with the real projector
  (relative error 4e-5) and, with a tiny one, against numpy down to the reply.
- The 3.3 GB tower takes no memory from the text: its blocks go through the
  device one at a time while an image is read, in memory the expert cache lends.
  NemoChonk-Nano-95B on an RTX 4090 keeps the 5553 experts it had on the device,
  and its decode speed. A 1595-token screenshot is read in 2.1 s beside the
  running model.
- The web chat says beside a picture or a video that the model does not see it,
  before it is sent and at the message. `GET /web/models` has `sees` once a model
  is loaded.

### Fixed

- A message, a file or an earlier reply that spells the model's own image
  placeholder (`<|image_pad|>`) no longer has every request with an image
  refused: the placeholders of the images are told from the word.
- A panic while the vision tower reads an image no longer leaves it locked.
- A file uploaded to the web chat is a PNG or a JPEG by its bytes, not by the
  label it came with.

## [0.46.14] — 2026-12-23

### Performance

- A prompt's experts square their hidden values before they store them, not
  after (AGORA-1583). NemoChonk's ReLU² was a kernel of its own that read and
  wrote 84 MB a chunk and layer once more; the product up does it to its sums
  now, on a device with tensor cores. 64 000 tokens on an RTX 4090: 17.8 s to
  the first token for 18.3, the same text.

## [0.46.13] — 2026-12-23

### Fixed

- BF16 matrices stay BF16 on the device again (AGORA-1617). Since 0.46.0 they
  went up as f32 and ran the plain product: Qwen4's prompts took four times as
  long, its replies a sixth longer, and the model 685 MiB more. Qwen4-35B-A3B
  Q4_K_M on an RTX 4090 and a GTX 970: 9000 tokens in 5.7 s for 24.4, 1900 in
  1.3 for 5.2, as in 0.45.4 and with its replies to the letter. An operator was
  missing in the list of the types kept; `tests/native_types_test.sh` holds the
  list now, and that nurlc has nothing to warn about in the model's sources.

## [0.46.12] — 2026-12-23

### Performance

- A decode step of NemoChonk's streamed experts waits for their up projections
  only (AGORA-1576). A ReLU² leaves 85 % of an expert's hidden units at zero,
  and of the down projection only the columns of the others are needed: those a
  step reads over the bus, from the copy in RAM. The down projections come to
  their slots in turns that have nothing to load. They lie by columns there
  now, in RAM as on the device, which also makes a step's product (20 µs for 33,
  ten experts) and a prompt's (516 for 549) faster. Same text to the letter.
  RTX 4090, 31 GB of RAM, 2000 tokens in, 300 out: 58.6 tok/s for 56.2, and 33
  ms for 38 between the slowest hundredth of the tokens.

## [0.46.11] — 2026-12-23

### Performance

- A decode step over streamed experts no longer stands still once they have
  arrived (AGORA-1565). The host waited for the uploads, set up the copies out
  and only then launched the experts, 80 to 550 µs a layer in which the device
  did nothing; it also waited for copies out that belonged to the layer before.
  Now it launches them while the uploads run, and the device begins when they
  are there, 9 to 15 µs after the last. Same text, same logits.
  An upload that fails under such a graph costs its own request: the slots it
  was to fill are empty again for the next one.

## [0.46.10] — 2026-12-23

### Performance

- A LayerNorm takes a block of 256 threads a row on CUDA, not one thread
  (AGORA-1564): the row goes to shared memory and is added up there in the same
  order, so the bits are the same. A row of 3072 takes 32 µs for 114, 512 of
  them 35 for 444. NemoChonk's sparse attention norms its hidden state so: a
  decode step on an RTX 4090 has 9.8 ms of kernels for 10.8. Vision towers use
  the same kernel.

## [0.46.9] — 2026-12-23

### Performance

- A prompt's keys in a long context are scored 1.6 times as fast, to the same
  bits (AGORA-1578). The threads of a warp read their keys from one bank of the
  shared memory and waited for each other; the rows are turned against each
  other now. A run of keys is also read from the device's memory once for all
  positions a block takes, not once for sixteen. 512 positions against 65 000
  keys, RTX 4090: 1.43 ms for 2.29. NemoChonk-Nano-95B, time to first token,
  the same text: 84.2 s for 90.0 after 245 000 tokens, 37.5 for 38.3 after
  128 000.

## [0.46.8] — 2026-12-23

### Performance

- The keys a position attends to in a long context (Qwen4's QSA, NemoChonk's
  sparse attention) are picked by the whole device (AGORA-1562,
  `src/siftkern.nu`). One block a position read its row of scores six times
  over. Now a sample of a row past 32 768 blocks tells about where its last
  pick lies, every score clearly below that is ruled out, 4096 a block, and one
  block picks among the few thousand left: the same picks. Where a sample
  misleads, the row is done as before. Random scores, one position, RTX 4090:

  | blocks | before | now |
  |---|---|---|
  | 65 000 | 94 µs | 61 µs |
  | 262 000 | 267 µs | 67 µs |
  | 1 048 000 | 288 ms | 77 µs |

  NemoChonk-Nano-95B replies in 54.7 tok/s after 245 000 tokens for 51.9, its
  text the same.
- The last row is a cliff that is gone twice over: the counts of the block that
  did it alone held 1 046 528 blocks, and a context whose buffers are made for
  more, a window of 1 048 576 positions say, went to a walk of one thread a
  position. They hold 2 093 056 now.

## [0.46.7] — 2026-12-23

### Fixed

- A chat with a sparse attention model (NemoChonk, Qwen4) under `--ctx max` no
  longer fails with "the context is full" while the experts still have slots to
  lend (AGORA-1574). The buffers its keys are scored in grow with the context,
  and were made anew beside the old ones: two of 134 MB for 95 000 positions,
  on a device with 70 MB left. The old ones go first now, and where the device
  has no room for a chunk's scores, the new ones take fewer positions at a time,
  with the same picks. `NURLLAMA_SCORE_ROWS=N` sets how many at most.

## [0.46.6] — 2026-12-23

### Performance

- `nurllama start` loads its model when it starts, not at the first request,
  and fills the cache of a model that streams its experts while nobody asks
  (AGORA-1556): the device's slots and the RAM level, in steps of a tenth of a
  second between requests. What the prompts used of the experts is kept from
  one run to the next (`$NURLLAMA_HOME/heat`), and the most used come first.
  NemoChonk-Nano-95B on an RTX 4090 with 31 GB of RAM, the first 2000-token
  prompt after a start: 26 s to its first token before; 2.5 s once the cache is
  full, half a minute after the start; asked earlier, about 30 s after the
  start, as before. `"preload": false` in the config leaves both to the first
  request; `serve` does.

### Fixed

- A disk that fills up on the last bytes of a download fails the download. The
  short file went into the store under the name of the whole one (AGORA-1567).

## [0.46.5] — 2026-12-23

### Performance

- A long prompt of NemoChonk's streamed experts decodes an expert's weights
  once for up to eight chunks, not once a chunk (AGORA-1544). A tile of the
  experts' GEMM takes 64 positions, and what it costs is the decoding; a chunk
  of 512 positions gives an expert a dozen. The picks of a layer are known
  before its experts run, so the host now sorts those of eight chunks together
  and the device runs them in rounds: the experts it holds while the others
  load, then those as they come. The buffers are in the slots a prompt borrows
  anyway. `tiles=` in the `[experts]` line under `NURLLAMA_VERBOSE` counts the
  experts decoded. On an RTX 4090, warm, time to first token over HTTP, the
  same text to the letter:

  | prompt | 0.46.4 | 0.46.5 |
  |---|---|---|
  | 700 tokens | 1.85 s | 1.76 s |
  | 1100 | 2.02 s | 1.93 s |
  | 2000 | 2.60 s | 2.44 s |
  | 8000 | 4.49 s | 3.61 s |
  | 16 000 | 7.80 s | 5.88 s |
  | 64 000 | 27.9 s | 19.6 s |
  | 128 000 (one run) | 58.4 s | 39.8 s |

## [0.46.4] — 2026-12-23

### Performance

- Three kernels of a prefill chunk, the same bits as before (AGORA-1541). A f32
  matrix times 8 positions or more — NemoChonk's router, 512 × 3072 — takes a
  warp for four rows by eight positions instead of one a sum: 111 µs for 690 on
  512 positions. The sort of a chunk's picks by expert (every MoE's) takes a
  thread a pick instead of one block: 38 µs for 571. NemoChonk's recurrent
  mixer finds first, for all positions at once, what does not depend on its
  state: 885 µs for 1160. NemoChonk-Nano-95B on an RTX 4090, warm, time to
  first token over HTTP, the same text to the letter:

  | prompt | 0.46.3 | 0.46.4 |
  |---|---|---|
  | 700 tokens | 1.89 s | 1.75 s |
  | 2000 | 2.70 s | 2.50 s |
  | 8000 | 5.09 s | 4.49 s |
  | 16 000 | 9.07 s | 7.80 s |
  | 64 000 | 32.4 s | 27.9 s |
  | 128 000 (one run) | 66.6 s | 58.4 s |

## [0.46.3] — 2026-12-23

### Performance

- A prompt of NemoChonk's streamed experts keeps the disk, the bus and the
  kernels busy at once (AGORA-1529). Its router reads the residual before the
  layer's mixer, so a layer-major prefill now routes every chunk of a layer
  first, gives the missing experts their slots in one go and loads them in the
  order the chunks need them. The mixers, which need no expert, run meanwhile,
  those of up to 32 chunks (`NURLLAMA_EXPERT_WINDOW`), and a chunk's expert
  kernels wait for their own weights only. The host waits for one routing a
  layer instead of one a chunk (`waits=` in the `[experts]` line under
  `NURLLAMA_VERBOSE`). On an RTX 4090 with 31 GB of RAM, warm, time to first
  token over HTTP, medians, the same text to the letter:

  | prompt | 0.46.2 | 0.46.3 |
  |---|---|---|
  | 700 tokens | 2.25 s | 1.89 s |
  | 2000 | 4.26 s | 2.70 s |
  | 8000 | 8.97 s | 5.09 s |
  | 16 000 | 14.7 s | 9.07 s |
  | 64 000 | 41.0 s | 32.4 s |
  | 128 000 (one run) | 78.9 s | 66.6 s |

- A layer-major prefill of any model changes the residuals where they are kept:
  two copies less a chunk and layer.

## [0.46.2] — 2026-12-23

### Performance

- A streamed MoE drafts with an MTP block it only found when at least half of
  its experts fit the device (AGORA-1527). A verification loads the experts of
  every position it checks. NemoChonk-Nano-95B on an RTX 4090, 35 % of its
  experts resident with the block and 39 % without, decodes at 47 tok/s with
  drafts and at 62 without; Qwen4-35B Q8_0, 57 %, at 110 with and 92 without.
  A block that is named (`--mtp FILE`, the config's `mtp`) or asked for
  (`--draft`) is used as before.

## [0.46.1] — 2026-12-23

Requires gpu 0.19.6 and gpukit 0.13.8.

### Performance

- A decode step of streamed experts no longer waits for the host (AGORA-1523).
  Graphs are started, not launched and waited for; a layer's picks and the
  expert → slot table are in memory the device and the host both read and
  write, where they were copies through a drained queue; NemoChonk's missing
  experts load while its mixer and shared expert run. The routing of a sigmoid
  router (NemoChonk, GLM) takes 8 µs a layer for 18, and NemoChonk's
  stream reads 5 for 8. On an RTX 4090 with 31 GB of RAM, warm, the same text
  to the letter: NemoChonk-Nano-95B 46.3 → 61.7 tok/s (38.5 → 47.4 with
  drafts), Qwen4-35B Q8_0 85.6 → 92.2.

## [0.46.0] — 2026-12-23

Requires gguf 0.7.5 and hub 0.3.2.

### Added

- The `nemochonk` architecture (AGORA-1480): Mistral's NemoChonk, a hybrid of a
  recurrent mixer with three delta rules a position (the Gated DeltaProduct)
  and multi-query attention over the keys a lightning indexer picks, on three
  residual streams, with 512 experts a layer in a latent space. Its MTP file
  drafts for it. NemoChonk-Nano-95B-A7B, 53 GB of files, runs on an RTX 4090
  with 31 GB of RAM at its full 1 048 576 positions and gives llama.cpp's
  greedy text; the tests hold it to an independent numpy forward pass on CUDA
  and the CPU backend. Its images are refused: the projector is not read.
- The MXFP4 weight type (GGUF 39): matvecs, the prefill GEMMs and the batched
  expert kernels on CUDA and the CPU backend, streamed experts included.
- Mistral's reasoning chat dialect: `[THINK]` reasoning, `[TOOL_CALLS]` with
  the tools in `[AVAILABLE_TOOLS]`, and the efforts `low`, `high` and `max` —
  byte for byte the model's own template. Tokenizers `tekken` and
  `tekken-num3`.
- Flash attention with more than eight query heads a KV head.

### Changed

- The expert code is one for every architecture: gated and gateless experts,
  of the residual's width or a latent one, and MoE layers at any place in the
  model.
- The model is worked on in place where it was moved out of its lock and back
  for every call: a release build is shorter by a third.

### Fixed

- A streamed Qwen4 at q8_0 on the CPU backend: a prompt of nine tokens or
  more asked for the grouped expert GEMM, which only CUDA has, and ended in
  `the device failed in an evaluation`.

## [0.45.5] — 2026-12-23

### Changed

- Requires tokenizer 0.7: the program links in
  seconds, not minutes, and a word after multibyte white space (U+3000,
  U+00A0) is split where the reference splits it. No code changed in this
  package.

## [0.45.4] — 2026-12-22

### Changed

- **A growing context no longer empties the expert cache** (AGORA-1462).
  Under `--ctx max` each doubling gave the whole cache back to the device
  and read it anew: 18 GB and 8–9 s for a model whose experts do not all
  fit. The cache now lends the slots the new buffers need, from one end, and
  keeps the others with what they hold.
- **A long prompt goes through the layers in one pass.** Its chunks'
  residuals took memory beside the cache, less of it prompt after prompt, so
  that a 16k prompt was cut in two and loaded 9–14 thousand experts where one
  pass loads 4200. They now borrow slots from the cache's other end, for as
  long as the prompt runs.
- **What a prompt leaves on the device is what the reply uses.** A layer that
  has run keeps its most used experts in its share of the slots, and a slot
  whose expert RAM has a copy of is taken before one that must be copied out
  first. What the next layer will want copied out goes beside the running
  one's kernels, into places nobody needs.

### Measured

Qwen4-35B-A3B Q8_0 on an RTX 4090 with 31 GB of RAM, `--ctx max`, q4 KV
cache, no drafts, over HTTP, real text, 256 tokens, the texts identical.
Median [min … max] of twelve (2k), eight (follow-up), two (four at once) and,
at 16k and up, three runs of 0.45.3 and six of 0.45.4:

| prompt | | 0.45.3 | 0.45.4 |
|---|---|---|---|
| 2k | time to first token, s | 2.12 [2.03 … 10.79] | 1.96 [1.92 … 2.50] |
| | decode, tok/s | 71.4 [64.1 … 75.3] | 82.6 [76.6 … 87.2] |
| | inter-token p99, ms | 29.9 [24.3 … 45.0] | 23.4 [18.5 … 36.0] |
| 16k | time to first token, s | 17.45 [8.63 … 17.70] | 7.82 [7.35 … 8.12] |
|  | decode, tok/s | 73.1 [69.2 … 73.5] | 79.0 [76.0 … 80.7] |
|  | inter-token p99, ms | 29.0 [25.8 … 33.4] | 25.4 [19.8 … 38.9] |
|  | read from disk, MB | 18266 [515 … 18849] | 667 [415 … 852] |
| 64k | time to first token, s | 38.2 [34.3 … 41.7] | 27.3 [25.0 … 29.9] |
|  | decode, tok/s | 72.5 [68.6 … 75.2] | 76.4 [73.9 … 80.2] |
|  | inter-token p99, ms | 26.5 [24.1 … 33.4] | 23.9 [18.7 … 29.1] |
|  | read from disk, MB | 1684 [1293 … 18941] | 1752 [1302 … 2708] |
| 128k | time to first token, s | 70.0 [69.0 … 84.9] | 52.9 [50.8 … 54.7] |
|  | decode, tok/s | 67.2 [66.3 … 68.0] | 69.7 [68.5 … 70.0] |
|  | inter-token p99, ms | 30.3 [29.6 … 43.2] | 31.4 [26.1 … 37.0] |
|  | read from disk, MB | 2258 [1583 … 17859] | 3514 [1872 … 5363] |
| follow-up of a chat, long | time to first token, s | 1.39 [1.35 … 1.47] | 1.35 [1.28 … 1.43] |
| | decode, tok/s | 68.9 [62.6 … 73.5] | 83.5 [77.3 … 85.8] |
| four 2k prompts at once | tok/s in all | 36.5 [35.8 … 37.2] | 39.7 [39.6 … 39.9] |

Decode at 64k is 93 % of decode at 2k, at 80k 88 %.

Worse:

- The first reply after the context jumps (a 72k prompt after 2k ones)
  decodes at 33–60 tok/s where 0.45.3 did 65: some experts the prompt's
  store pushed out come from the disk again in its first 60 tokens. Prompt
  and reply together take 37 s instead of 49, since 0.45.3 read 20 GB from
  the disk before the first token.
- A warm 128k prompt reads about 1 GB more from the disk in the median (why
  is not known); it is 17 s faster all the same.

## [0.45.3] — 2026-12-22

Requires gguf 0.7.4, and NURL 0.106.0 for the disk's part of it.

### Changed

- **The PLE rows of a Qwen4 prompt no longer hold it up** (AGORA-1467). A
  position reads 16 rows of 136 bytes anywhere in a 21 GB table that stays
  in the file. They were dequantised one by one on the thread that launches
  the kernels, 14 ms a chunk of 512 positions, and each brought 64 KiB from
  the disk. Now a thread of its own hashes, asks for and gathers a prompt's
  rows ahead of it (at most 256 MiB of them), they go up as the file has
  them, and the device dequantises them; a row asks for the page it is in
  (two, when it crosses into the next) and nothing around it.

### Fixed

- A Qwen4 file whose PLE table is of a type nurllama cannot decode is refused
  as it loads. Its rows were read as zeros, and the replies were wrong.

### Measured

Qwen4-35B-A3B Q8_0 on an RTX 4090, `--ctx max`, q4 KV cache, no drafts, over
HTTP, real text, 256 tokens; median of three [min … max], the texts
identical. The first 64k and 128k prompt each follow a growth of the
context, which empties the expert cache: theirs is the most of the disk
column.

| prompt | | 0.45.2 | 0.45.3 |
|---|---|---|---|
| 2k | time to first token, s | 2.45 [2.41 … 3.00] | 2.13 [2.11 … 2.71] |
| | decode, tok/s | 71.2 [63.9 … 74.4] | 72.9 [64.7 … 75.5] |
| | read from disk, MB | 831 [794 … 1699] | 515 [449 … 1364] |
| 64k | time to first token, s | 45.4 [43.9 … 49.4] | 38.2 [34.3 … 41.7] |
| | decode, tok/s | 69.1 [67.6 … 75.5] | 72.5 [68.6 … 75.2] |
| | read from disk, MB | 8648 [8041 … 27205] | 1684 [1293 … 18941] |
| 128k | time to first token, s | 91.4 [84.2 … 104.7] | 70.1 [69.0 … 84.9] |
| | decode, tok/s | 65.2 [63.4 … 67.2] | 67.2 [66.3 … 68.0] |
| | read from disk, MB | 22424 [18586 … 34569] | 2258 [1583 … 17859] |

## [0.45.2] — 2026-12-22

### Changed

- **Block-sparse attention (QSA) no longer slows a long context down**
  (AGORA-1466). Every position past the budget scores all blocks before it,
  and the scores were the largest item of a 64k prompt's device time: each
  position read the whole table of block keys from the device's memory. A
  prompt's chunk is now scored 16 positions at a time against 256 blocks as
  one product of tiles, the keys read once for all 16; the scores are the
  same bits.
- **The selection of the best blocks reads 16 scores at a time**, keeps only
  those still in question after half of its passes, and stops counting when
  a pass cuts off exactly the budget. A step's selection at 64k takes 31 µs
  instead of 176, and the set it keeps is the same.

### Measured

Qwen4-35B-A3B Q8_0 on an RTX 4090, `--ctx max`, q4 KV cache, no drafts,
`nurllama bench` with the experts the prompt uses already loaded, tok/s;
median of three [min … max], at 262 144 one run each:

| positions | | 0.45.1 | 0.45.2 |
|---|---|---|---|
| 16 384 | prefill | 2818 [2797 … 2825] | 2972 [2953 … 2974] |
| | decode after it | 96.3 [91.5 … 96.5] | 98.8 [98.7 … 98.9] |
| 65 536 | prefill | 2224 [2222 … 2232] | 2660 [2612 … 2668] |
| | decode after it | 77.0 [62.7 … 77.6] | 89.1 [85.5 … 89.4] |
| 131 072 | prefill | 1835 [1831 … 1835] | 2528 [2526 … 2529] |
| | decode after it | 67.4 [64.8 … 68.6] | 78.8 [78.6 … 82.1] |
| 262 144 | prefill | 1304 | 2226 |
| | decode after it | 51.0 | 68.1 |

## [0.45.1] — 2026-12-22

Requires gpukit 0.13.7.

### Changed

- **A prompt over int8 experts no longer builds its kernels' source on every
  launch** (AGORA-1458). The int8 matrix product's source is put together
  from templates, and a launch did that again only to look the finished
  kernel up by it: 29 % of the host's time in a prompt that found its
  experts on the device, with the device waiting for the launches. The
  kernels are now known by the few values their source depends on.

### Measured

Qwen4-35B-A3B Q8_0 on an RTX 4090, `--ctx max`, q4 KV cache, no drafts,
`nurllama bench` with the experts the prompt uses already loaded; median of
three [min … max], tok/s:

| prompt | 0.45.0 | 0.45.1 |
|---|---|---|
| 2 048 | 2101 [2094 … 2109] | 2947 [2938 … 2955] |
| 16 384 | 1991 [1976 … 2020] | 2799 [2758 … 2803] |

## [0.45.0] — 2026-12-22

### Added

- **A Qwen4 model whose file carries its MTP block drafts with it**
  (AGORA-1443). Repositories publish such files (`nextn_predict_layers` 1,
  the block's tensors after the last layer), and nurllama took the block
  only from a file of its own: the model ran without drafts. The block
  inside is used unless `--mtp FILE` names another; `--mtp off` and
  `NURLLAMA_MTP=0` leave it.
- **Drafts under `--ctx max` for a model whose experts are streamed.** The
  expert cache gives the block its room (560 of 5689 slots for
  Qwen4-35B-A3B Q8_0). Elsewhere `--ctx max` leaves the block off as before.

### Fixed

- The separate MTP file of a model that also has the block inside was
  refused ("its block is not the one after the model's last"): the model's
  layer count includes the block, and the check counted it as a layer.
- `--mtp FILE` (or the config's `mtp`) naming a file that does not exist
  means no drafts, as its warning says: it does not turn to the block inside
  the model, nor to another.

### Changed

- A model whose context or experts do not fit the device beside its MTP
  block is loaded again without it, and says so; the load failed.

### Measured

Qwen4-35B-A3B Q8_0 on an RTX 4090, `--ctx max`, q4 KV cache, over HTTP,
greedy; median of five [min … max], the texts identical:

| | no drafts | one draft a step |
|---|---|---|
| decode at 2k, tok/s | 70.4 [63.3 … 73.4] | 81.5 [71.6 … 85.3] |
| decode at 16k, tok/s | 70.5 [67.1 … 71.1] | 81.8 [77.1 … 84.5] |
| time to first token at 2k, s | 3.01 [2.85 … 12.2] | 3.13 [2.93 … 12.0] |
| … at 16k, s | 15.5 [14.9 … 25.5] | 16.2 [13.4 … 25.2] |
| inter-token p99 at 2k, ms | 27.1 | 45.5 |

A kept draft arrives together with the token before it, and the pause before
the pair is longer than one token's was: that is the p99. Two or three
drafts a step stay within the spread of one (79–87 tok/s at 2k, 83–85 at
16k) with a p99 of 55–66 ms, so the default for a MoE block stays one.

## [0.44.0] — 2026-12-22

Requires NURL 0.106.0, gpu 0.19.5, gpukit 0.13.6 and gguf 0.7.3.

### Added

- **A second level for the routed experts, in RAM** (AGORA-1429). An expert
  the device gave up was read from the disk again at its next use although
  the machine had the memory to keep it: the page cache keeps what was read
  last, which is what the device holds. On CUDA the experts that leave the
  device are now copied into page-locked memory beside the kernels, and come
  back from there over the bus: 0.28 ms instead of 1.8 ms each. A slot whose
  expert has a copy is given away first, so a miss waits for no copy out.
  The level takes what the machine (or the process's control group) has
  available, less an eighth of its memory and at least 2 GiB, looks again at
  every prompt and gives memory back when others need it.
  `NURLLAMA_EXPERT_RAM=MiB` bounds it, 0 turns it off. On the CPU backend,
  and for EXL3 experts, the page cache remains the second level.
- **Experts are read past the page cache where RAM cannot hold them all**
  (CUDA, GGUF q8_0): the disk writes into the memory the device copies from.
  A prompt's missing experts go through a queue of four buffers, the next
  ones being read while one is on its way to the device. The buffers are
  given back, too, when the machine runs short of memory.
  `NURLLAMA_EXPERT_DIRECT=1` or `0` decides it (with `1` the buffers stay
  whatever the memory).
- The server's log says for each request what the expert cache did, and
  `NURLLAMA_VERBOSE` how many experts came from RAM (`ram`), were copied
  there (`saved`) and went through the queue (`queued`).

### Measured

Qwen4-35B-A3B Q8_0 (34 GB of experts; RTX 4090 24 GB on PCIe 3.0, 32 GB of
RAM, NVMe), `--ctx max`, q4 KV cache, over HTTP, prompts new to the server;
median of five [min … max], the texts identical in all three:

| | 0.43.1 | 0.43.2 | 0.44.0 |
|---|---|---|---|
| decode at 2k, tok/s | 32.6 [29.0 … 36.1] | 37.7 [31.9 … 39.0] | 68.8 [63.5 … 74.0] |
| decode at 16k, tok/s | 30.1 [27.6 … 31.7] | 31.2 [28.6 … 34.9] | 70.3 [67.1 … 70.8] |
| decode at 64k, tok/s | 29.6 [26.9 … 31.3] | 26.5 [25.1 … 29.1] | 67.5 [64.6 … 70.4] |
| inter-token p99 at 64k, ms | 88.8 | 111 | 26.4 |
| time to first token at 2k, s | 8.62 [6.25 … 15.8] | 8.17 [6.36 … 16.4] | 3.02 [2.79 … 12.3] |
| … at 16k, s | 31.7 [25.3 … 38.5] | 33.0 [24.3 … 40.9] | 16.6 [14.9 … 28.5] |
| … at 64k, s | 143 [89.8 … 231] | 139 [92.6 … 243] | 66.0 [62.1 … 75.2] |
| second turn, 1k new tokens, s | 5.41 [5.16 … 6.60] | 5.22 [4.95 … 5.71] | 3.12 [2.10 … 3.56] |
| four requests at once, tok/s | 9.9 | 11.2 | 19.6 |
| cold start to the first token, s | 21.1 [20.6 … 21.9] | 21.4 [20.8 … 21.8] | 20.0 [19.4 … 20.5] |
| restart to the first token, s | 21.6 [17.7 … 22.4] | 17.8 [15.9 … 20.6] | 18.4 [18.4 … 19.2] |
| `bench` prefill of 2048, tok/s | 1448 | 1605 | 2098 |

The machine's RAM is what this buys with: the level took 15.5 GB here. Next
to 0.43.2 a restart gains nothing — the page cache no longer holds experts
the last process read.

## [0.43.2] — 2026-12-22

Requires NURL 0.104.0, gpu 0.19.3, gpukit 0.13.3 and gguf 0.7.1.

### Fixed

- **qwen4exp's per-layer embedding rows come off the disk side by side**
  (AGORA-1438). A token picks 16 hashed 136-byte rows of a 21 GB host
  table. A prompt's were asked for ahead by a thread of its own, but where
  the reader got to a row first, or the page cache had let it go again, it
  was a page fault in the reading thread: one at a time, each with the
  mapping's 256 KiB read-around — and a decoded token's rows were never
  asked for at all. A chunk's rows, and a token's, are now asked for right
  before they are read. Qwen4-35B-A3B Q8_0 on a machine whose memory does
  not hold the model (RTX 4090, 32 GB RAM, NVMe), five ~16k-token prompts
  over HTTP, median [min … max], same text:

  | | 0.43.1 | 0.43.2 |
  |---|---|---|
  | time to first token, s | 27.6 [26.4 … 43.4] | 25.1 [21.2 … 37.3] |
  | decode, tok/s | 27.4 [25.1 … 28.4] | 31.4 [29.2 … 32.9] |
  | inter-token p99, ms | 100 [88 … 116] | 88 [82 … 100] |

## [0.43.1] — 2026-12-21

Requires NURL 0.104.0, gpu 0.19.3, gpukit 0.13.3 and gguf 0.7.1.

### Fixed

- **QSA's block scores no longer re-read the queries from global memory on
  every thread** (`lk_qsa_score`): past its token budget a position's block
  scores were computed by one thread a (position, block) pair, each
  re-reading the position's nhi·dhi indexer queries from global memory
  through the per-element window machinery — at 64k tokens of context a
  call cost ~10 ms and the kernel took 45% of device time. On CUDA with
  the indexer shape within the shared-memory cap (nhi·dhi ≤ 4096) the
  scores are now computed warp-cooperatively (`nl_qsa_score_w`): one
  256-thread block per position and 8 blocks k, 8 warps a block, each
  warp one k. The position's queries load into shared memory once a
  block; within a warp the lanes stride through the pool row coalesced
  (lane j reads elements j, j+32, j+64, …) and fold their partials with
  SHFL_DOWN, the shuffle outside the thread-dependent guard so inactive
  warps shuffle zeros. The per-lane dependency chain is dhi/32 long
  instead of dhi, and the global loads are one contiguous span a warp
  instead of one element a thread — this breaks the bounds-check
  dependency chain that made the serial kernel latency-bound. Same relu,
  same divide as the serial body (CUDA's fmaf contraction and the
  shuffle's summation order can shift the last ulps; the scores feed a
  top-k ranking). The CPU backend and indexer shapes past the cap keep
  the serial body. Verified case by case against the host recomputation
  on both backends (tests/qsa_score_test.nu: 17 cases, positions
  below/at/past the budget, negative entries exercising the relu,
  several nhi·dhi shapes, sentinel-checked within-budget and past-ncb
  rows). Measured on Qwen4-35B-A3B Q8_0 (RTX 4090, kv q4): nl_qsa_score
  10.0 → 4.0 ms a call (2.5x), its share of device time 45% → 25%,
  total device time 51.2 → 38.7 s (25% reduction) on the 64k
  measurement.

## [0.43.0] — 2026-12-20

Requires NURL 0.104.0, gpu 0.19.3, gpukit 0.13.3 and gguf 0.7.1.

### Fixed

- **QSA's block selection no longer walks a whole context on one thread**
  (`lk_qsa_select`): past its token budget a position's topkb blocks were
  picked by a quickselect that ONE thread walked over global memory — at
  64k tokens of context a call cost ~10–17 ms, and Qwen4-35B-A3B's decode
  fell to 8–9 tok/s however warm the expert cache was. On CUDA with a
  quantised KV cache the selection is now a 256-thread block a position
  (`nl_qsa_select_w`): the threshold key by 32 halvings of the FKEY range
  on block-counted passes, the last kept equal's index by halving the
  index range, then the kept blocks' tokens written in ascending order off
  a shared prefix sum with the incomplete tail after them. It picks exactly
  the set the serial walk picks — the topkb largest scores, of equal ones
  the first by index — verified case by case against the counting rule on
  both backends (tests/qsa_select_test.nu: 60 cases, positions below/at/
  past the budget, empty and non-empty tails, batches, scores from
  all-distinct to one value; the CPU backend runs the serial walk and CUDA
  the block-parallel one, and both match the rule, so the paths agree).
  The CPU backend and the f32 cache's sel mask keep the serial walk.
  Measured on Qwen4-35B-A3B Q8_0 (RTX 4090, kv q4): 64k-context decode
  9.3 → 45.9 tok/s warm (4.9x) and 9.1 → 24.8 cold, 64k prefill 1064 →
  1631 tok/s, short-context decode unchanged (46.8 → 46.9 tok/s), and
  fixed-seed generations — greedy and sampled, short and 64k — are
  text-identical before and after.

## [0.42.0] — 2026-12-20

Requires NURL 0.104.0, gpu 0.19.3, gpukit 0.13.3 and gguf 0.7.1.

### Added

- **A sampled step draws its candidates on the device** (logits mode 4):
  a sampling step — temp > 0, no logits processors, and top_k in the host
  insertion run's range (0 < top_k ≤ 256, below the vocabulary) — no longer
  downloads the full vocabulary row and rescans it on the host. The new
  `lk_topk` kernel reduces each row to its top-k (id, logit) pairs on the
  device, best first with equal logits in id order — exactly the candidates
  the host's insertion run would keep — and the host draws over just those
  (`llm_eval_topk`, `llm_topk_row`, `sample_topk_row`). The softmax, top-p
  cut and draw are shared with the host path (`__sm_finish`), each logit is
  widened f32 → f64 exactly as `llm_logits_row` widens it and scaled by temp
  in f64, so a seeded draw comes out bit-identical to sampling the downloaded
  row (verified: same seed, same tokens, old and new). The path is CUDA-only
  (`llm_topk_on_device`): on the CPU backend the logits already live in host
  memory, so the host path avoids no transfer and stays in force there.
  top_k outside the range, temp ≤ 0 and logits processors keep the old host
  path. Measured on Qwen3.5-0.8B Q8_0 (RTX 4090, warm): sampling decode 220 → 292 tok/s
  without drafts and 255 → 502 tok/s with 3 MTP drafts. On the MoE
  Qwen4-35B-A3B the gain is real but smaller and noisier — the routed-expert
  cache's hit rate dominates that model's decode (a cold expert cache costs
  more per token than the old host rescan did).

### Fixed (review)

- A row holding a NaN logit is flagged by the device pick (id -2 in its
  first candidate slot, `llm_topk_nan`) and sampled on the host path
  (`llm_logits_row_dl` downloads the row): the host's insertion run keeps
  NaN candidates in an order the device's skip-NaN pick does not
  reproduce. Covered by tests/topk_test.nu on both backends.
- `llm_eval_topk`'s epilogue checks both candidate downloads and publishes
  `topk_k` only when both succeed (`__lm_fail` otherwise), so a failed
  transfer can no longer pair fresh ids with stale logits.
- The empty-candidate fallback in `sample_topk_row` consumes the one
  `rng_u01` the host's draw would, keeping the rng state aligned.
- The mode-4 guard keeps temperatures outside [2e-270, 2e278] on the host
  path: there, dividing an f32 logit by temp in f64 can overflow to ±inf
  or underflow to 0, tying logits the raw order separates.

## [0.41.1] — 2026-12-18

Requires NURL 0.104.0, gpu 0.19.3, gpukit 0.13.3 and gguf 0.7.1.

### Documentation

- **Against llama.cpp, ollama and vLLM** (README, AGORA-1348): Qwen4-35B-A3B
  Q8_0 on an RTX 4090 with 31 GB of RAM — nurllama pp2048 ~1300 tok/s and
  tg128 65 at a 1M-position window in ~3.8 GB of RAM; llama.cpp at its best
  466–621 and 26–30 in 13–19 GB; ollama 118–273 and 24–27 in 20.2 GB; vLLM
  does not run it on this machine (its NVFP4 and AWQ checkpoints both ran
  out of host memory while loading, the AWQ one inside a 24 and a 27 GB
  cgroup).

## [0.41.0] — 2026-12-18

Requires NURL 0.104.0, gpu 0.19.3, gpukit 0.13.3 and gguf 0.7.1.

### Added

- **A remote session shows what is going on, and has Stop**
  (AGORA-1352): where it said "ncode is working…" the web UI shows what
  ncode says it is doing (`doing`, ncode 0.7.0) and, while this server's
  model is busy, what it is doing — loading a model, reading the prompt
  (n / N tokens, the layer of a layer-major pass, the time left),
  writing (tokens, tok/s) — from `engine` in `GET /web/remote/:id`.
  **Stop** (`POST /web/remote/:id/stop`) tells the agent to end its turn,
  and stops its request if this server is generating it (the request's
  `X-Ncode-Remote` names the session): a prefill ends at its next chunk or
  layer, a reply at its next token, and nothing of it is kept as a cached
  prefix; one of its requests coming in just after is stopped too, until
  the agent says it is idle. The engine's phase is model.nu's `LmStage`
  (`llm_stage`, `llm_abort_set`).

### Fixed

- **A model of a repository that keeps its vision projector at its root
  sees images again** (AGORA-1352). A repository of several
  quantisations (nokeepai/Qwen4-35B-A3B-Unbound-GGUF: `Q8_0/…`, `IQ4_XS/…`,
  one `mmproj-BF16.gguf` at the top) was never given its projector: it was
  looked for beside the model file and in hub's cache, never fetched, so an
  image went unseen. Now, when none is at hand, the projector the
  repository keeps for the model — in its folder first, then the folders
  above it, the widest first — is fetched once as the model loads (and
  with `serve REF` and the web UI's download), and the model reads images.

## [0.40.0] — 2026-12-18

Requires NURL 0.104.0, gpu 0.19.3, gpukit 0.13.3 and gguf 0.7.1.

### Added

- **The web UI's side panel** (AGORA-1350): the live log drawer is a panel
  of four tabs — **Thinking**, **Tool calls**, **Messages** and **Log**.
  The first three are the shown conversation's (a chat, an API session or
  an ncode session alike: gathered from the page as it is drawn, live
  replies included) and show one item at a time, whole, browsed with
  « ‹ n / N ›; a tab opens on its newest and follows the newest while it
  is on it. A tool call is its command (`run_command`'s command line, else
  the arguments) over its output, each in its own scrolling box; a failed
  one is marked. The panel still hides (Hide, the bar's **Panel** button —
  "Log" before — or L), resizes, and remembers its tab. The log's unread
  count runs while another tab is shown. An API session's tool results are
  matched to their calls by `tool_call_id`, a failed one (its result
  begins "Error: ") is marked ✗ in the conversation and the panel; an
  ncode session's command is shown whole (ncode 0.6.1 sends it); another
  conversation opens on its newest, and an item browsed to stays itself
  when the items before it change. `tests/webui_pane_test.sh` checks it
  in headless Chrome.

## [0.39.1] — 2026-12-18

Requires NURL 0.104.0, gpu 0.19.3, gpukit 0.13.3 and gguf 0.7.1.

### Changed

- **The growing context grows without new `unsafe` code** (AGORA-1344):
  its buffers are made anew, larger, with the rows they held copied in
  (gpukit's `gk_dbuf_new`), the expert cache giving its memory for them and
  coming back in what is left, the kept plans dropped (they held the old
  addresses) — instead of CUDA virtual memory, whose driver bindings added
  eight `unsafe` items to the gpu packages. Growth is transactional: the
  new buffers replace the old only when all were made and the cache's
  fewest slots fit beside them; else just the positions asked for, else
  the context as it was with the cache back.
- **A 1M-position window no longer costs prefill speed**: the buffers start
  at 4096 positions and a prompt grows them before its prefill (for itself
  and 2048 positions of reply), when the expert cache is read anew anyway;
  QSA's block-score buffers follow the positions held instead of the whole
  window (they were 2 × 512 MiB at 1 048 576 positions). Qwen4-35B-A3B Q8_0
  on an RTX 4090 with `--ctx max`: pp2048 1303 tok/s (0.39.0: 1347–1374
  measured warm, 1009 on the same cold page cache) against 1148 with a
  2184-position context, tg128 64.9 both, 5676 routed experts on the device
  against 5525; a 47 352-token prompt prefills in 85.5 s (0.39.0: 94.8 s).

## [0.39.0] — 2026-12-18

Requires NURL 0.104.0, gpu 0.19.2, gpukit 0.13.2 and gguf 0.7.1.

### Added

- **A context that grows** (AGORA-1341): a model whose routed experts go
  through the expert cache (one CUDA device, f16 or quantised KV rows)
  with `--ctx max` (`"ctx": -1`, the server's default) reserves its whole
  window — Qwen4-35B-A3B's 1 048 576 positions — and backs the first 8192;
  a longer sequence doubles what is backed (`__lm_ctx_ensure`), and where
  the device has no memory left the expert cache gives up slots from its
  end. The KV cache, QSA's keys and the MTP block's cache are growable
  buffers (gpukit `gk_vbuf_*`): their addresses never move, so the kept
  plans and their CUDA graphs stay valid as they grow. The window went
  from 32 768 positions to the model's own while more experts stay on the
  device at the start (5356 against 5289 on an RTX 4090); a 47 352-token
  prompt grows it to 65 536 (4687 experts left), prefills in 89 s
  (94.8 s with a fixed 65 536-position context) and gives the same text.

### Performance

- **The model file's pages leave the resident set once on the device**:
  each uploaded weight (not the token and PLE tables the host reads every
  evaluation) and each streamed expert after its batch is copied
  (`gguf_tensor_dontneed`). Qwen4-35B-A3B Q8_0: 23.7 GB → 3.1 GB peak RSS,
  prefill and decode unchanged (pp2048 1560–1578, tg128 67–69 tok/s). An
  earlier try that let go of the whole file, the tables included, cost
  decode 30 % and was dropped.

## [0.38.0] — 2026-12-18

Requires NURL 0.104.0 (`mapped_willneed`) and gguf 0.7.0.

### Added

- **Split GGUF models** (AGORA-1335): a model in several files
  (`NAME-00001-of-0000N.gguf` …, as llama.cpp's gguf-split writes one)
  runs from its first file — beside the others in a directory, or in
  hub's cache, where the manifests name each file's digest and the others
  are found through the one that names the first's (every repository that
  holds that file is tried, the first with all the others wins), or in
  the local store, whose manifest of the model records its other files
  (`parts`; `rm` and `verify` cover them) (`src/split.nu`). A pull of the
  first file — `nurllama pull`, a model fetched on demand, or the web UI's
  download dialog — fetches the others too. nokeepai/Qwen4-35B-A3B-Unbound-GGUF's Q8_0 is
  two files (the second its 21.7 GB per-layer-embedding table) and did
  not load at all: "qwen4exp model's PLE hyperparameters are missing".

### Performance

- **A MoE larger than the device, streamed through the expert cache**
  (AGORA-1335) — Qwen4-35B-A3B Q8_0 (40 GB of weights, 34 GB of them
  routed experts) on one RTX 4090 with 31 GB of RAM, half its experts on
  the device:
  - **Decode replays as CUDA graphs.** A layer's router and the mapping of
    its picks to the cache's slots run on the device
    (`lk_moe_slotmap`, the expert → slot table mirrored there); the plan
    is cut at each layer's experts, and between the graphs the host only
    reads how many of the step's experts are missing — none, nearly
    always, once the cache is warm — loading them when some are. The
    plan is kept and replayed; before, the host stepped in at every layer
    (a sync, the picks down, the slots up) and the step was recorded
    again launch by launch, every token.
  - **A decode step's q8_0 expert matvec takes a warp a row** where the
    row is 32 blocks or more: a thread a row left the GPU nearly idle at
    eight assignments (85 µs → 18 µs a launch).
  - **A prefill chunk's experts through the grouped GEMM**, read from
    their slots (`lk_gemm_experts_sl`): the cache's chunks re-read every
    expert's rows for each of its assignments (14 ms a projection on 512
    positions).
  - **Layer-major prefill.** A prompt longer than a chunk goes through
    the model layer after layer — every chunk through a layer before the
    next layer — with the chunks' residuals kept on the device: each
    layer's experts load once for the prompt, not once a chunk (a
    2700-token prompt read 122 GB through the PCIe bus, now its 29 GB of
    experts). A layer that has run gives up its least-used experts first,
    keeping its share for the decode that follows. The result is the
    chunk-major prefill's, byte for byte (`NURLLAMA_LAYER_MAJOR=0` runs
    that one).
  - **Expert loads in batches**: a layer's missing experts go up through
    the pinned staging pair in one pass and are repacked on the device,
    with no host wait an expert; their ranges are asked for before the
    copies read them (`gguf_tensor_willneed`), and so are the rows a
    prompt's per-layer embeddings read from their 21.7 GB table — 13 s of
    a cold 2700-token prefill, now under half a second.

## [0.37.0] — 2026-12-10

### Added

- **The qwen35moe architecture** (AGORA-1186): Qwen3.5/3.6-35B-A3B, the
  larger MoE models of the family and their finetunes (HF
  `qwen3_5_moe_text`). It is qwen35's hybrid of Gated DeltaNet and gated
  full attention with a MoE block for every layer's FFN, run as llama.cpp
  runs it: the router's softmax over every expert, the top
  `expert_used_count`, their weights renormalised to sum to one; the
  routed experts (separate or fused `gate_up` stacks) through the batched
  expert kernels, or the expert cache when they do not fit; and a shared
  expert scaled by the sigmoid of its own gate. The file's MTP block is a
  full-attention layer with that MoE and drafts one token a step (its
  experts load whole beside the cache), on CUDA only, as every MTP block:
  the CPU backend does not load it and decodes without drafts (the README
  says so now). The tokenizer split, chat
  template and vision projector are qwen35's, and a file's
  `attention.recurrent_layers` list is checked against the layers run.
  The qwen35, qwen4exp, gemma4 and glm-dsa paths share the routed-expert
  code (`__lm_moe_routed`, `__lm_xp_whole`) and are unchanged.
  Qwen3.6-Fallen-Fabulist-35B-A3B i1-Q6_K (28.5 GB) on an RTX 4090
  does not fit beside its context: 7409 of its 10240 routed experts stay
  on the device (21.1 GB in all, 20 GB peak RSS), the rest are read on
  demand, and it decodes at ~14 tok/s, ~26 with the MTP drafts (0.93
  kept a step), and prefills 512 tokens at ~830 tok/s. On the same file
  its greedy text is llama.cpp's (64 tokens on a code prompt, 32 past a
  684-token prompt; a short prompt up to token 48, a near-tie llama.cpp
  calls by 0.012 nats), with the same top-1 and the logprobs of
  llama.cpp's top 1000 correlating at 0.985–0.9995, on CUDA and the CPU
  backend.
  `tests/qwen35moe_test.sh` holds a tiny random checkpoint (HF
  transformers' Qwen3_5MoeForCausalLM, `tests/qwen35moe_ref.py`, through
  llama.cpp's converter) to transformers: logits within 1e-5 of the span
  and text-identical greedy decodes on CUDA and the CPU backend, inside
  and past a prefill chunk; q8_0 on the float and int8 paths; the expert
  cache at 3 and 6 slots byte-identical to the all-resident run; and, on
  CUDA, the MTP block's logits against a torch forward of the block
  (within 1e-5 of the span, past a prefill chunk too; the hidden tap
  `nurllama mtplogits MODEL IDS…` prints them) and drafting 1 and 3 a
  step with the plain decode's greedy text. On a host backend it checks
  that the block is left off. `QWEN35MOE_MODEL=…` adds a real model's
  accepting side.

- **The web chat's model calls the tools of MCP servers.** The page's
  *MCP servers…* dialog (beside *System prompt…*) lists the servers with
  their status and tools, adds one — a command started on the server's
  machine (stdio, with an optional environment) or a URL (Streamable
  HTTP: session id, event-stream replies, optional headers) — and
  removes one. They are kept in `$NURLLAMA_HOME/config.json` under
  `mcp_servers`, as `.mcp.json` writes them (`cfg_save` keeps them; a
  file with only them is not a `start` config), start when added or when
  a chat first wants them, and are started again when they exit.
  `GET`/`POST /web/mcp`, `DELETE /web/mcp/:name`. The dialog says that a
  command runs as nurllama's user, for anyone with the token.
  A server is started (its program or handshake, and `tools/list`) with
  no lock held: the list, the other servers' calls and the chats go on
  meanwhile (`starting` in the list), and what came of it is kept only
  when the server is still the one started — one removed or added again
  meanwhile is not changed; a chat starts the servers it wants before it
  takes the generation lock, so a slow start holds up that reply only —
  and only when its model may be offered tools (a model whose template
  takes none, or no model, waits for no server). The default model is
  asked again under the lock and the reply is made with that one; if it
  was changed meanwhile to one that takes tools, the lock is given back,
  the servers are started, and the reply takes the lock again.
  A header's name must be a token and its value hold no line break or
  control character. A credential in one of the forms recognised — an `Authorization`,
  `Proxy-Authorization` or `Cookie` header, a header whose name holds
  `token`, `secret`, `password`, `api-key` or `apikey`, or a user or
  password in the URL — is refused over plain `http://` to a machine
  other than this one (localhost, 127.x.x.x, `[::1]`). A credential in
  the query string (`?token=…`) or under another header name is not
  recognised, and is sent as given.
- Every request that changes something under `/web/` (POST, PUT, PATCH,
  DELETE) is refused (403) when a browser sent it from another site's
  page: an `Origin` that is not this server's own (`http://` or
  `https://` and the request's `Host`), or `Sec-Fetch-Site` other than
  `same-origin` / `none`; and a body (all but an upload's) must be sent
  as `application/json`, which no page can send to another site without
  a CORS preflight the server does not grant. A client that is not a
  browser (curl, ncode) sends no `Origin` and is not refused for it. A
  server with no token that the network reaches (not bound to
  localhost) adds no command server through the page — anyone there
  could run commands as nurllama's user; a URL server is added.
- An open server (no token) that listens on this machine only answers
  only a request made to it by such a name — a `Host` of `localhost`,
  `127.0.0.0/8` written as four numbers or `[::1]`, with a port of digits
  or none — and refuses every other request (403, whatever its route):
  a page whose name was made to point at `127.0.0.1` (DNS rebinding)
  sends its own name as `Host`, and as an `Origin` that then agrees. A
  server with a token answers any `Host` (the token is what is asked; a
  TLS proxy in front of the loopback listener forwards the public name),
  and so does an open one the network reaches. The README says which
  names a server answers to.
- A web chat offers the model the servers' tools through its own chat
  template, runs each call it makes and goes on with the result — 16
  rounds at most: the last is offered no tools, and a `note` frame says
  why. The stream carries `tool` and `tool_result` frames, shown folded
  in the reply (a failed call's result does not end the reply); the
  conversation keeps each call as it was sent — its name and its JSON
  arguments, a `tool_call` message — and each result (`tool`), so a
  later turn, the context count and the page see them as made (`calls`
  on the stored reply). Each round is kept when it ends: a round after it
  that fails, or a client that leaves, does not take it away. A model
  whose template takes no tools is not offered them: the start frame's
  `note` and the dialog say so.
- Every tool has a name of its own for the model: its own, else
  `<server>__<tool>`, numbered when that is taken too — made names
  counted. A reply's calls go to the server and tool each name meant
  when the reply began; one removed or replaced since is not called.
- A call is sent once. A call runs inside a reply, which holds the
  generation lock, so no server is started inside one: a server that
  ended its HTTP session (HTTP 404 to its session id — it did not take
  the call) or a program that had exited before the call is started
  again on a thread of its own, and the call fails at once, not made,
  its result telling the model it may call again. A call cut off — the
  program exited, the connection broke, an answer over 16 MiB — is not
  sent again: its result says its outcome is not known, and the program
  is started again the same way for the next call.
- A remote session's MCP dialog acts on ncode's servers:
  `POST /web/remote/:id/mcp {op, name, server}` reaches the agent's poll
  as `{t: "mcp", …}`, and the servers the agent pushes (`mcp`) reach the
  browser.
- The servers are spoken to through the standard library's
  `stdlib/ext/mcp_conn.nu` (stdio or Streamable HTTP), as ncode's are;
  `tests/mcp_echo.py`, a stdio and HTTP test server; `tests/mcp_test.nu`
  (src/mcp.nu by itself: names, a reply's servers, cut-off calls, ended
  sessions, slow starts, a server removed while it starts), run by
  `tests/webui_test.sh` [5/6] with cross-site requests, an open server on
  the network, requests under another name (DNS rebinding), a server
  with a token behind a proxy's name, a slow start beside a generation
  (with a model: that generation completes) and a chat no model can
  give; a tool turn with a model, and a client that leaves after a call.

### Fixed

- The on-device MoE router takes any number of experts. Its serial form
  held 256 scores a position in per-thread arrays and walked all the
  experts. The checked kernel stores nothing out of range and clamps
  reads, so the memory stayed safe, but past 256 experts the picks were
  wrong. On a 300-expert checkpoint the logits were 0.13 of the span off.
  Its CUDA form ran only up to 256 experts, one a thread. Now, past 256
  experts only:
  - a second serial form writes the scores over the router's logits, row
    for row;
  - a second CUDA form gives each thread every 256th expert.

  Up to 256 experts the router runs the same kernels as before. (The
  CUDA form past 256 costs ~20 % more a launch than the one below.)

  This affects models with more than 256 experts, such as
  Qwen3.5-397B-A17B with 512. A model routing more than 32 experts a token
  or with more than 64 groups is refused at load (the arrays left), where
  it ran wrong before.
- `--ctx max` (`"ctx": -1` in `nurllama start`'s config) no longer gives
  a MoE whose routed experts do not fit the device a 256-position context.
  The context was sized with every expert counted on the device, so the
  expert cache took the memory and the context its floor: a web chat's
  system prompt alone did not fit (Qwen3.6-35B-A3B Q6_K on a 24 GB card).
  Now, on one device with no cache size set by `NURLLAMA_EXPERT_CACHE`
  or `NURLLAMA_EXPERT_SLOTS`, such a model's context is reserved first,
  32768 positions or the model's own, and the expert cache takes the
  rest; a cache size set by hand keeps it, and the context is what is
  left beside it. If that leaves fewer
  slots than a token's experts in every MoE layer, the context gives, down
  to 4096 positions; below that the load is refused with the sizes it
  needs. `nurllama serve` logs the split (`context 32768, experts
  7375/10240 on the device` for that Q6_K on a 24 GB card); `NURLLAMA_DEVICE_MIB` sizes them for a
  smaller device than the real one (tests).

### Changed

- Needs toolchain 0.100.0 (`nurl-version`): the MCP client is the
  standard library's `stdlib/ext/mcp_conn.nu`, new in it.
- The config file is written owner-only (it holds the token and the MCP
  servers' headers and environments), and every change to it is one
  read-change-write under one lock (`cfg_save`, the MCP servers' saves).
  A config file that is there but is not a JSON object is an error — the
  MCP servers are not loaded from it, and no save writes over it —
  instead of being taken as empty.
- The MCP dialog's answers change only the dialog they were asked from:
  one that comes after it was closed, opened again or opened for another
  session draws, clears and closes nothing.

## [0.36.0] — 2026-12-08

### Added

- Qwen4's multi-token-prediction block, a GGUF of its own
  (`mtp-<model>-<quant>.gguf`), drafts for speculative decoding: found
  through `--mtp FILE`, the config's `mtp` key, pulled with the model
  (recorded in its manifest: a blob, no model of its own), beside the
  model or in hub's cache — the best of the files that fit the model;
  `--mtp off` / `NURLLAMA_MTP=0` leave it. Fetching a Qwen4 GGUF by its
  hub ref, `pull` and the web UI's download fetch it with the model (a
  `pull` records one hub's cache holds without fetching it again, keeps
  it when the same file is pulled again, and checks a download of it
  against its published sha256), and `rm`
  removes it with the last model holding it. Companion files
  (`mtp-*`, `mmproj-*`) are left out of the model menus.
  The sidecar's output and token tables are not loaded, and the block is
  left off under `--ctx max` (the context takes its room). Greedy text is
  the plain decode's; Qwen4-35B-A3B Q4_K_M on an RTX 4090 decodes at
  ~170 tok/s with it, ~130 without.
- `spec`, `run`, `chat` and the server draft 1 token a step for a MoE MTP
  block, 3 for a dense one (`dec_k_for`; `NURLLAMA_DRAFT` and `--draft`
  override).
- The per-layer-embedding convolution keeps each verified position's
  history (`ple_slots`), and a rollback restores it.
- `tests/qwen4_test.sh` [6/6]: the MTP block found (a fitting file over
  a better-named misfit), named and refused; pulled from a local stand-in
  for Hugging Face and recorded, kept by `rm` while another model holds
  it, recorded from hub's cache without a second download; greedy text
  drafting 1 and 3 a step against the plain decode; `QWEN4_MTP_MODEL`
  adds a real model's acceptance.
- `chat` drafts with the MTP block, as `run` does.
- **SVG images in the web chat.** A finished ```` ```svg ```` block in a
  reply (or an `xml`/`html` block that is an `<svg>`) is shown as the
  image, like a mermaid diagram: *Source* / *SVG* / *Copy* in its header,
  larger on a click, an SVG that does not draw shown as its source. It is
  an `<img>` of a data: URL, never markup in the page, so a script or an
  external reference in it neither runs nor loads; one still streaming in
  is code. `tests/webui_md_test.sh` checks it.

### Changed

- `nurllama pull hf.co/…` reads `$HF_ENDPOINT` (a mirror), as hub does.
- A download stages as `blobs/src-<sha256 of its URL>.part`, not
  `blobs/<name>.part`: only the same source resumes a part, so a pull
  under any name never appends to another file's bytes. A part an older
  nurllama left under a name is not resumed (the pull starts over). One
  download of a source runs at a time, another process's included: a
  second pull of the same URL is refused while the first holds its lock
  (`blobs/src-<…>.lock`, flock), so two writers never share a part.
- The mmproj and MTP sidecar search is one function (`src/sidecar.nu`).

### Fixed

- The web chat page ran none of its script (0.35.0): the composer's
  draft merge spelled a line break `\n` inside the page's NURL string,
  which put a raw line break in a JavaScript string literal — a syntax
  error, so the page stood at "connecting…" with no model menu. It is
  `NL + NL` now, and `tests/webui_test.sh` runs `node --check` on the
  script as the server sends it.

### Performance

- Tensor records are read one at a time (gguf 0.6.5's `gguf_tensor_at`)
  instead of through a copy of the whole tensor table: Qwen4's
  per-layer-embedding rows made a 2048-token prefill copy it 65536
  times. Qwen4-35B-A3B prefill 800 → 2370 tok/s, decode 117 → 130 tok/s.

## [0.34.1] — 2026-12-07

### Fixed

- A panic in a model call, recovered (the HTTP server's), leaves no PRM
  binding in force for a later plan and a hybrid model's recurrent
  states at no position, as a device failure does: the next evaluation
  starts the sequence at 0. A snapshot being saved is none until it is
  whole, so one that fails part way is never restored.
- A checkpoint directory whose safetensors carry `lm_head.weight` (or an
  EXL3 `lm_head`) is untied: the split planner no longer counts its
  host-side token table as device memory, and the arena leaves it out.
- The split planner takes a routed experts' stack as the safetensors
  source's only when the load does: every expert's tensor, or (with no
  expert 0) the fused one. A source with expert 0 but a later expert
  missing loads the GGUF's stack, and the planner now counts it
  (`tests/st_supplies_test.sh`).
- A recurrent snapshot also saves and restores the token history the
  n-gram embeddings read; a failed restore, or a failed reset of the
  recurrent and PLE state, restarts the sequence.
- `--gpus N` names a CUDA device: one that does not open fails the load
  ("CUDA device N … does not open") where it ran on the CPU backend, and
  every member of a split must be a CUDA device. With no `--gpus`, and
  under `NURL_GPU=cpu|static|webgpu`, the CPU fallback is unchanged.
  An empty `--gpus=` / `--split=` overrides the config and the
  environment.
- A split's planner budgets each weight from the source the load takes
  it from: the safetensors source's tensors as they go up (f32, an EXL3
  trellis as stored), and the GGUF's for every tensor that source does
  not supply (a partial `--weights` file); and it counts f32 KV rows
  (`NURLLAMA_KV=f32`) and their score rows. A share total that is not
  finite is refused. An automatic plan keeps a MoE on one device, its
  experts streamed through the cache, when it would overflow its last
  device, and always when its experts are EXL3 (a split holds only whole
  expert stacks).
- `--ctx max` reserves for a MoE's routed experts what the load
  allocates for them, from the slot sizes the expert cache uses (each
  projection's largest expert of any layer, f32 where the kernels do not
  read the file's type): with `NURLLAMA_EXPERT_CACHE` /
  `NURLLAMA_EXPERT_SLOTS` the cache asked for — at most every expert —
  and its staging buffer, not the whole bank; for EXL3 experts a cache
  of every expert; a checkpoint's experts as f32 stacks.
- Host routing stops when the router's download fails (it routed on a
  stale buffer).
- A panic in a generation (the stream hook, `/web/chat`, `/web/model`)
  unlocks the generation lock, drops the prompt cache and answers 500
  when the stream had not opened; the server keeps serving. A panic in
  a model's load or in a call into a model gives the model and the
  process-wide device lock back before it goes on (after a load's, the
  device lock stayed held and every later load and evaluation waited
  for it), and
  the API session the failed request kept live is closed before the
  generation lock goes (the session's next request could begin first
  and have its live reply closed).
- The CUDA expert kernels read x through the byte-wide forms when a row
  of x is not a multiple of four floats long (they read the wrong group),
  and `NURLLAMA_TC=0` turns the grouped expert GEMM to its SIMT form.
- The qwen4 tokenizer looks up a whole piece before merging
  (`ignore_merges`, tokenizer 0.6.4): `anjutnya` is one token.
- Requires gpu ^0.19.1, gpukit ^0.13.1, tokenizer ^0.6.4, grad ^0.13.5
  and tensor ^0.6.8.

### Tests

- `tests/qwen4_test.sh` has 30 checks (the tokenizer's whole-piece
  lookup among them).
- `tests/quant_mv_test.sh` fails when the CUDA device probe fails, or
  when nvidia-smi lists a GPU this process should see and CUDA sees
  none, rather than skipping the GPU phase (a `CUDA_VISIBLE_DEVICES`
  UUID counts only when it is, or uniquely begins, the UUID of a GPU
  `nvidia-smi -L` lists); it covers rows of x that are not a multiple of
  four floats.

## [0.34.0] — 2026-12-05

### Added

- **The qwen4exp architecture** — Qwen4 (Qwen4-35B-A3B and its finetunes):
  four hyper-connected residual streams (the grouped stream norm, the
  low-rank `silu` mix, the stream gate, `2σ` injections, the output mixer
  as the final norm); Gated DeltaNet with a sigmoid output gate; **Qwen
  Sparse Attention** (an indexer keeps every position's key and a pooled
  key a block of four; past its budget a position attends its best blocks
  and its tail, through `lk_fattn_sel`, flash attention over a key list);
  a softmax-routed MoE with a sigmoid-gated shared expert; and per-layer
  embeddings (an n-gram hash over a 14 GB table kept in host memory, a
  stream gate, a dilated convolution with its history). The tokenizer
  split is Qwen3.5's. The separate MTP file is not used yet.
  `tests/qwen4_test.sh` holds it to HF transformers on a tiny random
  checkpoint; the real Q4_K_M gives llama.cpp's greedy text, a
  2980-token prompt included. On an RTX 4090 with one layer on a GTX 970:
  ~780 tok/s prefill, ~115 tok/s decode.
- **BF16 weights stay BF16 on the device** (they were expanded to f32):
  a warp a row, a block a row past 2048 columns, and the prefill GEMM.
- **A MoE prefill chunk runs its experts as GEMMs**: the chunk's
  assignments gathered by expert (`lk_moe_sort`), each expert's rows one
  grouped GEMM over its positions (`lk_gemm_experts`), every K-quant,
  Q8_0 and IQ4. They were a matvec a (position, expert).
- **K-quant experts on the batched warp kernels** (Q4_K, Q5_K, Q6_K,
  IQ4_NL, IQ4_XS) where only Q8_0 had them; and a block-wide router
  (`nl_moe_route_b`: softmax or sigmoid scoring, top-k, renormalising —
  bit-identical to the serial one) for up to 256 experts.
- **A prefill GEMM of few tiles splits along K** (`lk_matvec_sk`, the
  int8 GEMM's parts scratch): a long K over few rows — Qwen4's 260-row
  mixer down-projection, 8192 wide, was 12 blocks on a 128-SM device —
  runs S ways, and a second kernel sums the splits in order: the result
  does not depend on timing.
- **SIMT GEMMs for a device without tensor cores** (before sm_80): f32
  FMAs on the tensor-core GEMM's tiling and weight decoding. There the
  int8 GEMM, the skinny tensor-core matvecs and the tensor-core flash
  attention stand aside too — their MMAs were shuffles. A GTX 970's
  prefill of one Qwen4 layer: 504 ms → ~270 ms.
- `NURLLAMA_PROF=2` profiles every device of a split, a report each.

### Fixed

- `--ctx max` on a MoE left no room for the routed experts, which load
  after the context is sized ("out of device memory while loading the
  experts"): each device's context now leaves its layers' expert stacks
  and a tenth more free.
- The CPU backend decoded hybrid models (qwen35, qwen4exp) wrongly from
  the second step on (AGORA-1147). A decode plan's replay patches `sfrom`
  into every recurrence launch, and the portable DeltaNet kernel had no
  such parameter: the patch failed, and the step returned the previous
  step's logits. The portable kernel now takes `sk`, `keep` and `sfrom` as
  the CUDA forms do. A failed run of a plan (a patch, a launch, a split's
  boundary copy) now fails the evaluation instead of handing back stale
  logits, and a hybrid model restarts its sequence after one.
- Qwen4's routed experts are softmax-routed (sigmoid-renormalised before).
- BF16 norms and `rope_freqs` (and F16 ones) are uploaded as f32: their
  consumers read f32. A model with a BF16 `output_norm` failed to load.
- BF16 prefill uses the SIMT GEMM on every device: the tensor-core GEMM
  packs its operand to f16, and a BF16 weight past 65504 became infinite.
- A split: `--ctx max` charges QSA scratch to every device, and
  repeated ordinals (`--gpus 0,0`) to one GPU's memory; the layer planner
  passes over a device a layer does not fit; the home device's live PRM
  is the one uploaded; `NURLLAMA_EXPERT_CACHE` / `NURLLAMA_EXPERT_SLOTS`
  are refused on a split, and stop an automatic one.
- A grouped expert GEMM that takes the gate but not the up projection
  runs the up projection as a matvec (the evaluation failed). Tiles with
  no assignments skip the grouped GEMM's body.
- A recurrent snapshot saves and restores the PLE convolution history.

### Tests

- `tests/qwen4_test.sh` (28 checks): logits inside the QSA budget, past
  it, far past it and across a prefill chunk, on CUDA and the CPU
  backend, f32 and q8_0 on the float and int8 paths; greedy text, each
  step's exit status checked; the tokenizer, a combining mark included.
- `tests/quant_mv_test.sh`: BF16 (portable, warp, block, GEMM), every
  type's GEMM split along K and grouped expert GEMM — on every CUDA
  device, so a pre-sm_80 card checks the SIMT forms.

## [0.33.0] — 2026-12-05

### Added

- **One model across several GPUs.** Its layers divide between the
  devices; each holds its layers' weights (its own arena), KV cache and
  recurrent states, plus its own activation scratch, per-replay scalars and
  MoE tables. At each boundary the residual moves on as a peer copy,
  ordered after the earlier device's work and before the next one's: no
  host sync. The first device keeps the token embeddings, the output and
  the MTP block, and the residual comes back to it for the output
  projection. A decode step replays as one CUDA graph a device.
  - `--gpus auto|N|N,M,…` (`NURLLAMA_GPUS`, config `gpus`): auto (the
    default) splits only a model that does not fit on the best device
    alone; a list splits across those devices in that order; one number is
    that device alone.
  - `--split W,W,…` (`NURLLAMA_SPLIT`, config `split`): the layers' shares;
    by default each device takes as many layers as its free memory holds,
    in order.
  - `--ctx max` sizes the context by the tightest device.
  - Devices of different generations mix: an RTX 4090 beside a GTX 970
    runs, the 970's layers through the pre-tensor-core kernel forms
    (Qwen3.8-27B with 8 of 64 layers there: 19 tok/s decode, 45 tok/s
    prefill, against 42 / ~3070 on the 4090 alone — worth it when a model
    would not load otherwise).
  - A split MoE keeps its routed experts whole on their layers' devices;
    the expert cache (EXL3 experts, `NURLLAMA_EXPERT_CACHE`) is one
    device's, and a split asks for it is refused with that reason.
- `tests/split_test.sh`: a split on one device (`--gpus 0,0,0`) is the
  unsplit model bit for bit — logits, and greedy text through prefill,
  decode and MTP speculation; across two devices the logits agree to the
  cross-generation tolerance and the greedy tokens match; bad settings
  are refused (llama, gemma3, qwen35).

### Changed

- Requires gpu 0.18.0 and gpukit 0.12.0: every kernel's buffers are
  checked to be its kit's device's, so a wrong device is an error at
  record time, not a fault.

## [0.32.0] — 2026-12-05

### Added

- **The gemma4 architecture**: Gemma 4's 26B-A4B mixture-of-experts shape
  and its dense siblings, finetunes included (mradermacher's
  Erebus-RP-Engine-26B-A4B, which would not load: `unsupported
  architecture 'gemma4'`). Everything that sets gemma4 apart is read from
  the model's own metadata:
  - Sliding and full layers have their own head width (`key_length_swa` /
    `key_length`), KV head count (`head_count_kv` is per layer), RoPE base
    and rotary span. A full layer rotates a quarter of its head, the
    "proportional" RoPE llama.cpp stores as `rope_freqs`. The sliding
    pattern is the model's `sliding_window_pattern` array.
  - A full layer without `attn_v` takes its V from its raw K. Every V goes
    through a weightless RMS norm. The attention scale is 1.
  - Every layer runs a dense GeGLU MLP and a softmax-routed MoE side by
    side, each with its own pre and post norms. The router reads the
    normed residual times its own scale vector over √n_embd, picks the top
    k, renormalises, and weights each expert by its per-expert scale. The
    experts' gate and up weights are one fused `ffn_gate_up_exps` stack,
    read as two views of it with nothing split or copied. The layer's
    output is scaled by its `layer_output_scale`, and the logits are
    soft-capped (`final_logit_softcapping`).
  - E2B / E4B (per-layer embeddings, KV layers shared across the stack)
    are refused at load with that reason, instead of producing wrong text.
- **Q2_K weights** run on the device: a CUDA warp matvec, a portable one,
  and the batched expert matvec on the CPU backend. Each is checked
  against the host dequant oracle in `tests/quant_mv_test.sh`, which also
  checks the batched expert matvec over a fused gate|up stack.
- **The gemma4 tokenizer** (tokenizer 0.6.2) and **chat dialect**.
  `<|turn>` in the template selects it. Prompts render byte-identical to HF
  `apply_chat_template` with Gemma 4's own template: the system turn,
  `<|think|>` when `enable_thinking` (ollama's `think`) is on, consecutive
  assistant messages continuing one model turn, thought channels stripped
  from an earlier answer, and the empty thought channel the generation
  prompt closes when thinking is off.
- A reply's reasoning is split off in the model's own dialect. gemma4
  reasons in `<|channel>thought … <channel|>`, which comes back as
  `reasoning_content` (OpenAI) and `thinking` (ollama), streamed or whole,
  as `<think>` does elsewhere. The JSON gate of `response_format` waits
  for the same close tag. An API session's page splits a reply by the tags
  its request ran with (`think_tags` in `/web/api-sessions/:id`).
- **End of generation as llama.cpp reads it**: besides the eos, eot and
  eom ids, every vocabulary token spelled as one of llama.cpp's turn ends
  ends a generation. Examples: gemma4's `<turn|>`, phi-3's `<|end|>`,
  `<|im_end|>`, `<end_of_turn>`, `<|eot_id|>`, `<|endoftext|>`. A finetune
  whose eos id was left at the base model's no longer runs past its turn.
- `tests/gemma4_test.sh`: a tiny random Gemma 4 MoE checkpoint run by HF
  transformers in float32, converted by llama.cpp. Its final-position
  logits are within 6e-5 of a span of 14.5 (same argmax and top 5), and
  greedy text is identical. This holds for a prompt inside the sliding
  window, one past it, and one past a 64-position prefill chunk, on the
  CPU backend and on CUDA. At q8_0 the checkpoint is checked against
  transformers running the weights exactly as the converter's q8_0 stores
  them, on the float path. On CUDA the int8 prefill GEMM is checked
  against transformers rounding x to int8 where the GEMM rounds it. That
  rounding is part of the GEMM's result, and the tiny random model
  magnifies it to a tenth of the logits' span, so the unrounded reference
  cannot check it. The test also covers the tokenizer against HF's and 13
  conversations against `apply_chat_template`.

### Fixed

- **A sliding-window layer attended one key too many.** A query saw
  `window + 1` keys (itself and `window` before it). HF transformers and
  llama.cpp attend exactly `window`, the query's own key among them
  (`key > query − window`). This changes gemma3's and phi-3's output once
  a prompt runs past the window. The numpy references
  (`tests/gemma_ref.py`, `tests/phi_ref.py`) had the same bound and are
  corrected with it. The CUDA flash-attention bounds and the portable
  attention kernels move together.

- **Loading copied the GGUF metadata table for each entry it read.** The
  tokenizer's loader read four entries through `gguf_kvs`, and each read
  copied the whole table, vocabulary and merges included. It now reads
  the one entry with gguf's `gguf_kv_at`, and gemma4's per-layer values
  come from `gguf_kv_int_at`. Loading Qwen3-0.6B's tokenizer drops from
  about 145 ms to about 62 ms. Against 0.31.5, peak memory for a 128-token
  run is 3.1 MB lower on the CPU backend (1,535.4 MB vs 1,538.5 MB) and
  4.4 MB lower on CUDA (968.2 MB vs 972.6 MB), with the same decode speed.

### Changed

- `tests/glm_chat_ref.py` is now `tests/chat_ref.py`: the
  `apply_chat_template` reference that the GLM and gemma4 tests share.
- Needs tokenizer ^0.6.2 (`tok_id_of`, the gemma4 pre-tokenizer) and gguf
  ^0.6.4 (Q2_K dequantisation, `gguf_kv_at`, `gguf_kv_int_at`).

## [0.31.5] — 2026-12-05

### Performance

- IQ4_NL weights take the int8 tensor-core prefill GEMM too (they had the
  f16 one): its 18-byte blocks read as half-words, the nibbles decoded with
  the same byte-selection codebook as IQ4_XS, one f16 scale per 32. The
  IQ4_NL GEMM of a Qwen3.8-27B UD-Q5_K_XL 512 chunk 1.1 → 0.42 ms; logits
  against the f16 path as close as before (corr 0.99974–0.99988, same
  top-1).

## [0.31.4] — 2026-12-05

### Performance

- SwiGLU and the down projection's int8 quantisation are fused into the
  up projection's GEMM (lk_gemm8_glu): its epilogue gates each value by the
  gate projection's output and quantises a 32-row group per position
  straight into a second set of the int8 GEMM's buffers — no float up
  output and no separate SwiGLU pass (92 µs a layer). Bit-identical; about
  −1 ms a 512 chunk (the epilogue's gate reads cannot overlap compute at
  one block an SM, which eats most of the saving). NURLLAMA_GLU=0 turns it
  off.

## [0.31.3] — 2026-12-05

### Performance

- The IQ4_XS prefill GEMM looks its codebook up with byte selection
  (gpukit 0.11.17's `PERM`, llama.cpp's get_int_from_table_16) instead of
  a 64-bit shift per value: about ten instructions for eight values where
  it took some sixty. IQ4_XS GEMM time −13…16%, bit-identical.

## [0.31.2] — 2026-12-05

### Performance

- Prefill (pp512, Qwen3.8-27B UD-Q5_K_XL, RTX 4090) 2820 → 2960–3030
  tok/s. The int8 GEMM no longer combines or shifts its prefetched weight
  words as they load: Q6_K's half-word joins and the Q5_K high-bit shifts
  waited on the load in the middle of the MMA phase, which has only two
  warps per scheduler to cover it. Both now happen where the next tile is
  stored (Q6_K GEMM time −11%, Q5_K −3%, bit-identical). Q6_K also scales
  a k32 step's two k16 sums by the x scale once, not each sum apart
  (another −4%). The DeltaNet prefill recurrence runs 384 blocks of 16
  columns (three to every SM) with 16-byte shared reads, not 192 of 32
  (−4.5%, bit-identical). The out-projections of a prefill chunk (attention
  output, FFN down) add into the residual stream in the int8 GEMM itself,
  as decoding's matvec already did: the RMSNorm after them no longer reads
  and writes a separate sum (−2 ms a 512 chunk, bit-identical).

## [0.31.1] — 2026-12-04

### Added

- `/api/generate` and `/api/chat` end with ollama's timing fields,
  `prompt_eval_duration`, `eval_duration`, `load_duration` and
  `total_duration`, in nanoseconds. Clients that read the speed from them
  work unchanged. `total_duration` runs from the request's start, so a
  cold request's model load is in it. A diffusion model's generation
  counts as `eval_duration`, not as prompt time.

## [0.31.0] — 2026-12-04

Qwen3.8-27B UD-Q5_K_XL on an RTX 4090, against llama.cpp (same GGUF, -fa 1):
prompt pp512 873 -> 2830 tok/s (llama.cpp 3279), decode tg128 39.1 ->
42.55 tok/s (llama.cpp 42.39), MTP decode ~87-98 tok/s (llama.cpp
draft-mtp 69-81), and a larger context in less memory (65536 positions at
q4 KV: 21818 MiB against llama.cpp + MTP's 22128; the whole free device
now holds ~179k positions).

### Added

- **Integer tensor-core prefill GEMM** (`src/gemm8.nu`, gpukit's
  IMMA16832): a chunk's x quantised to int8 per 32 (the norms and the
  SwiGLU write it as they go), weights unpacked to int8 tiles (Q4_K, Q5_K,
  Q6_K, Q8_0, IQ4_XS), K-quant mins by one f16 MMA a step, tail tiles split
  along K with a fixed-order fixup (results do not depend on timing). x
  lies in each 32-byte group as the MMA's B fragment takes it, so a tile
  row is a plain 16-byte copy (gpukit LDQ). `NURLLAMA_G8=0` turns the
  int8 GEMM off (and allocates none of its buffers): the shape-based
  dispatch it bypassed takes those products again.
- **Tensor-core flash attention for prefill** (`src/fattn_tc.nu`): f16
  MMA, q4 / f16 KV, GQA rows a warp, online softmax in the accumulators.
  `NURLLAMA_FA_TC=0`: the warp kernel.
- **CUDA graphs for decode.** A decode step, a verification and a draft
  replay as one graph each; the scalars that change between replays (the
  rope position, the KV row, the attention's key count, a rollback's
  state slot) are read from a small device buffer written before the
  launch. `NURLLAMA_GRAPH=0`: launch by launch.
- `NURLLAMA_DRAFT_PMIN` stops drafting after a draft the MTP block gives
  less probability (default 0: off). `NURLLAMA_ARENA` (bit 1 the weights'
  arena, bit 2 the small-block chunks; default both).

- **Remote sessions outlive a restart** (AGORA-1136). ncode's /remote
  sessions — the events, the messages ncode has not acknowledged, the
  question, the browser that took the session, its secret — are written
  through to the history database (tables `remote_sessions`,
  `remote_events`, `remote_meta`) on every change, and loaded back before
  the server listens: after an update, `stop` and `start`, or a crash,
  ncode's push and poll and the browser's view carry on with the same id,
  secret and cookie. What streams (the live reply, busy) is not written,
  and a change whose write fails is logged, not refused (best effort:
  after a failed write of its events, the session's next push that
  changes kept state writes them whole again); a browser's `?v=` from before the restart gets the events again;
  an id whose opening was written is never given out again. The secret and the owner are kept in
  `$NURLLAMA_HOME/history`, never logged.
- `POST /remote/:id/reopen` (the session's secret): an agent that resumes
  (ncode `--continue` / `--resume`) takes up its session again even after
  a clean exit closed it — owner, events, inbox and question as they
  were; 404 when the session is unknown or evicted, 403 for another
  secret.

### Changed

- Decode: out-projections add into the residual stream (`NURLLAMA_ACC=0`
  writes and adds as before), so the RMSNorm after them reads it only and
  spreads over n/256 blocks; the sigmoid gate and DeltaNet's gated norm
  leave their output quantised for the next matvec; beta and alpha are one
  launch; Q8_0 takes the integer (DP4A) matvecs, and rows of 64+
  superblocks (16384+ columns) share eight warps a row instead of four.
- DeltaNet prefill: per-position norms and gates in one parallel prep
  kernel, the recurrence staging 16 steps in shared memory (496 -> 183 us
  a layer).
- Weights live in one device allocation (views into an arena) and small
  blocks come from 32 MB chunks: ~600 MB less than a cuMemAlloc a tensor;
  the token table is dequantised on the device from raw rows; the context
  is sized after the upload pool is released.
- One model works on the device at a time in the process (every taking
  of a model holds a process-wide lock first: the PRM bindings and a
  graph capture act on process-wide state); a graph launch
  waits for the uploads before it (gpu 0.17.12). The token table's device
  path stands aside under `--weights` and falls back to the host rows when
  its upload or dequantise fails.
- Web chat: the *Think* box decides whether a reply's reasoning shows. A
  model that reasons anyway (Qwen3.8 does with the box clear) gathers it
  in a closed *Thinking…* fold that opens on a click; with the box ticked
  the fold streams open as before.
- `tests/qwen35_test.sh` checks the exact forms (`NURLLAMA_G8=0
  NURLLAMA_X8=0 NURLLAMA_FA_TC=0`) to 1e-3 of the span with the same top-5,
  and the default int8 forms to 2e-2 with the same argmax.

## [0.30.0] — 2026-12-04

### Added

- **Web chat: the context it fills.** The bar shows the conversation's
  size in tokens against the model's context (`12,345 / 32,768 tokens`,
  amber past 80 %, red past 95 %): the system prompt, every turn and the
  attached files through the model's own chat template and tokenizer —
  what the next turn sends. `GET /web/conversations/:id/tokens`; with no
  model resident it is an estimate (bytes / 4), and says so. The stream's
  last frame carries `context_tokens` (reasoning included) and `n_ctx`.
- **Copy buttons**: every code block has one (its language named in its
  header), and every reply a *Copy* for its markdown.
- **Markdown**: GFM tables (column alignment, `|` inside a code span),
  headings h1–h6 and setext, bold, italic, both, ~~strikethrough~~,
  links (inline, `<auto>`, bare URLs; only http(s), mailto and relative
  ones become links), nested and ordered lists (with their start), task
  lists, block quotes, rules. Still no regular expressions, and raw HTML
  is shown as text. `tests/webui_md_test.sh` runs the page's own renderer
  under node.
- **Mermaid diagrams.** A finished ```` ```mermaid ```` block in a reply is
  drawn (flowcharts, sequence, class, state, ER, gantt, pie, … — all of
  mermaid.js 12.4.1), with *Source* / *SVG* / *Copy* in its header and a
  click to enlarge; a block still streaming in stays code, a broken one
  shows mermaid's error over its source, and a drawn one is not redrawn
  on every token. The library is not compiled in: the first page that
  needs it asks `GET /assets/mermaid-12.4.1.min.js`, and the server
  fetches it once with `packages/http-client`, checks the pinned SHA-256,
  and keeps it in `$NURLLAMA_HOME/assets` — served, `immutable`, ever
  after from the copy checked when the server first read it, held in
  memory with its gzip form (`src/assets.nu`).
  `NURLLAMA_MERMAID_URL` fetches it from a mirror instead; a copy put
  there by hand is used once its hash checks. A failed fetch is not
  retried for a minute. Drawn with `securityLevel: "strict"`.
- **Branches.** *⎇ Branch* under a reply makes a new conversation holding
  the turns up to and including it (and their files) — none after; the
  original is unchanged. Branches nest under their parent in the sidebar
  and open with a link back to it; deleting a parent leaves its branches
  whole. `POST /web/conversations/:id/branch {message_id}`; messages now
  carry their `id`, and the stream's frames name the stored turns
  (`user_message_id`, `message_id`).
- **Attachments**: the paperclip, dropping files on the chat, or pasting
  an image. Files up to 64 MiB go to `$NURLLAMA_HOME/uploads` as the
  browser's own (`POST /web/uploads?name=…`, `GET /web/uploads/:id`,
  owner-checked) and show in the conversation: pictures (click to
  enlarge), video and sound players, a download for anything else. A text
  file (UTF-8, no NUL, ≤ 256 KiB) reaches the model whole, in an
  `<attachment name="…">` element after the message; any other kind is
  named to it as not readable (no image/video understanding yet). A kind
  a browser could run (HTML, SVG, …) is only ever served as a download:
  only a listed kind (common pictures, video, sound, plain text, PDF) is
  shown in place, under its plain media type; every file is served
  sandboxed and `nosniff`. A message takes 16 files at most (each once). A branch shares its
  parent's files; a file is deleted with the last conversation keeping it.
- **Remote sessions** (`src/remote.nu`), for ncode's `/remote`: an agent
  opens a session (`POST /remote/open` → id, secret, pairing code),
  pushes its events, live reply, busy state and a pending question
  (`/remote/:id/push`), and long-polls for the browser's messages and
  answers (`/remote/:id/poll`). The browser that opens `/?pair=CODE`
  takes the session (only it sees it) and talks back: a message, or
  *Allow* / *Deny*. `/web/remote*`. 16 HTTP workers (were 4): a polling
  agent holds one, 8 at most wait at once (503 past that), so the
  browsers and the API always have workers. The inbox is kept until the
  agent acknowledges it (`poll?ack=SEQ`, each entry has a `seq`): a reply
  lost on the way — a proxy that gave up on the long poll — loses no
  message; 64 messages (8 MiB) at most wait for an agent that stopped
  polling (503). A session keeps 2000 events and 8 MiB of them (the
  oldest go); an event over 256 KiB is kept as a note saying so. An
  answer must be to the question the agent asks
  (409 otherwise), once, and `yes` true or false (400 otherwise); a
  closed session takes no push and ends its polls.
- Remote sessions take **files**: what the browser attaches goes with its
  message (`/web/remote/:id/say {text, attachments}` — the browser's own
  uploads only), its heads for the transcript and the text files'
  contents for the model, as a web chat sends them. The agent's **token
  counts** (`tokens` in a push: context, prompt, completion, n_ctx,
  compressed) show in the bar's meter, with Σ the total.
- **Light and dark themes**: the system's by default, ◐ in the bar picks
  one (kept in the browser); mermaid diagrams are redrawn in it.
- **Phones**: under 760 px the sidebar is a drawer, the bar icons, the
  log full-screen; on touch screens Enter is a new line.
- **Moving a browser's session**: `/?nl_client=ID` sets the cookie (the
  page cleans the address bar); the sidebar's *Open these in another
  browser…* gives the link.
- **API sessions, read-only.** The sidebar lists the chats API clients
  are having (`/v1/chat/completions`, `/api/chat`) — to the browser a
  client names with `X-Nurllama-Client`; a chat naming none is not kept.
  One opens read-only —
  system prompt, turns, tool calls and tool results folded, the reasoning
  apart — and follows a reply live as it is generated. A client may name
  its session with an `X-Nurllama-Session` header; otherwise a request
  continues the session whose system/user/tool messages it repeats.
  The last 40 sessions are kept in memory (`src/apisess.nu`;
  `GET /web/api-sessions`, `GET /web/api-sessions/:id?v=VERSION`). The
  meter shows the last request against the loaded model's context
  (`n_ctx`) and every request's tokens together (`total_tokens`).
- `/v1/models` gives the loaded model's `context_length` (a client can
  size its conversation by it — ncode compresses by it).

### Changed

- Depends on `http-client` ^0.3.8 (the mermaid.js fetch).
- The request body cap is 64 MiB (it was 4 MiB) — an upload is one
  request. (The `http` package reads a whole body before any route sees
  it, so every one of the 16 workers may hold one: 1 GiB at worst.)
- A web chat turn is stored with its files in one transaction, after
  its prompt is known to fit the model's context: a turn too long is
  refused with nothing kept, and only the client's own uploads not yet
  sent count (an attachment-only turn of a sent file is refused). A
  message that never reached the server is the draft again, files too.
- An API session keeps of each message only what the page shows (role,
  text cut at 64 KiB, tool calls), 1 MiB at most (the oldest go), and
  the context of the model its request ran on.
- The history database gains the tables `attachments` and
  `conversation_branches`, made on the first open; existing histories are
  kept as they are.

### Fixed

- OpenAI's `usage.prompt_tokens` counted only the prompt tokens the
  server evaluated, not those it reused from the cache — a client could
  not tell how full the context was. It is the whole prompt now, the
  reused part in `prompt_tokens_details.cached_tokens`.
- `tests/api_test.sh` expected `n > 1` to be refused; it is supported
  since 0.29.0 and is now checked to return two choices.

## [0.29.0] — 2026-12-02

### Added

- **OpenAI function calling.** `tools` / `functions`, `tool_choice`
  (`auto`, `none`, `required`, one function), `parallel_tool_calls`,
  `tool` (and `function`) result messages and assistant `tool_calls` in
  the history. Rendered as the model's template renders them (Qwen3.5 /
  3.8's XML call form byte-identical to its Jinja, the Hermes JSON form
  for other templates); the reply's `<tool_call>` blocks come back as
  `tool_calls` with `finish_reason: tool_calls`, streamed as one
  `delta.tool_calls` chunk with the call text held back from `content`.
  A forced call (`required`, a named function) begins the reply with it —
  unless the prompt leaves the model reasoning (it ends in `<think>`):
  then the model is told to call, and the reply is not begun for it.
  `nurllama chat-template … BODY.json` renders tools too (`chatml-xml`
  selects the XML form), and `nurllama tool-parse TOOLS.json TEXT` runs the
  reply parser.
- **`response_format` `json_object` / `json_schema`**: JSON-constrained
  generation (`src/jsongram.nu`, a byte-level JSON prefix automaton); the
  schema is shown to the model, the grammar enforces JSON. The mask applies
  before top-k / top-p and before logprobs are normalised. Refused (400) on
  a diffusion model and on a model with no end-of-generation token.
- **`logprobs` / `top_logprobs`** (chat and completions, streamed too),
  **`n`** up to 16, **`presence_penalty`**, **`frequency_penalty`** and
  **`logit_bias`** — one logits processor (`src/lproc.nu`) the decoder
  calls once per token it hands out, so all of them hold under MTP
  speculative decoding.
- **A per-user system prompt in the web UI** (*System prompt…*): stored
  per browser (`nl_client` cookie) in the history database
  (`client_settings`, created on the next open of an older database), sent
  as the system turn of every web chat; `GET/POST /web/settings`.

### Changed

- A chat reply's answer starts at its first visible byte: the blank lines
  a template writes after `</think>` (and a reply's leading ones) are not
  sent as content.

## [0.28.0] — 2026-12-02

Requires gpukit 0.11.15, gpu 0.17.11, gguf 0.6.3 and hub 0.3.1.

### Added

- **Speculative decoding with the model's own MTP block.** A qwen35 GGUF
  that carries the multi-token-prediction layer (`blk.N.nextn.*`, as
  unsloth's Qwen3.8-27B UD-Q4_K_XL does) drafts K tokens a step with it
  and the main model verifies them in one batch: `run`, `spec` and the
  server (API and web chat) all go through one decoder (`src/spec.nu`).
  Greedy keeps a draft when it is the main model's argmax; sampling draws
  each position from the main model and keeps the draft when the draw is
  it — the rejection rule of speculative sampling for a point-mass draft,
  so the output distribution is the main model's. A rejected draft's
  DeltaNet states come back from per-position slots the verification
  fills: the next evaluation's conv and DeltaNet kernels start from the
  slot (`sfrom`), so nothing is re-evaluated or copied. The block's head
  runs over the first 151936 token ids while the text has gone 64 tokens
  without one past them (English, code), the whole vocabulary otherwise
  (`NURLLAMA_DRAFT_VOCAB=n` sets the cut, 0 none). K defaults to 3
  (`--draft K`, `NURLLAMA_DRAFT`; 0 turns it off). On an RTX 4090,
  Qwen3.8-27B UD-Q4_K_XL, temp 0, llama.cpp's benchmark prompt: 42.8 →
  88.9 tok/s (llama.cpp `--spec-type draft-mtp`: 88.4); a Finnish answer
  ~82, code ~100.
- qwen35 GGUFs from newer converters load: they fuse `attn_qkv` and
  `attn_gate` into `attn_qkv_gate` and `ssm_beta` and `ssm_alpha` into
  `ssm_beta_alpha` (row concatenations, run as row ranges of one upload),
  and count the MTP block in `block_count` (ggml-org's current
  Qwen3.5-0.8B would not load at all). tests/qwen35_ref.py splits them
  too; the test's greedy check no longer passes when both sides fail.
- `run` prints its speed (and the MTP acceptance) to stderr.
- Up to 16 evaluation plans are kept (4 made a speculative step evict
  and re-record one every time), and the last 1024 embedded tokens' rows
  stay dequantised on the host.

### Changed

- **Prefill chunks of 512 positions** (were 64): the tensor-core GEMM
  gets 8× the tiles along the batch, so a weight tile is dequantised once
  for 512 positions: Qwen3.8-27B pp512 467 → 1138 tok/s. A prefill
  chunk's causal conv runs a thread per (position, channel), and the GEMM
  takes matrices from 128 rows (48-row ones ran as one block).
- **Verification-sized batches (2–8 positions) run integer matvecs:** x
  quantised to int8 in groups of 32 (once for every matvec that reads
  it, fused into RMSNorm and SwiGLU), weights kept as int8 words, DP4A
  products (Q4_K, Q5_K, Q6_K, IQ4_XS); every row's weight loads issued
  before any arithmetic, 2–4 rows a block sharing the x loads. The
  float batched forms take Q3_K, IQ4_NL and Q8_0 too. A 4-position step
  of the 27B: 37.0 → 27.8 ms (one position: 22.3 ms).
  `NURLLAMA_X8=0` restores the float forms.
- One position decodes through the integer matvecs too (two rows a
  block), and greedy decode takes its token from the device argmax — one
  id back instead of a 248k-float logits row for the host to scan:
  Qwen3.8-27B without MTP 44.2 → 45.8 tok/s (llama.cpp 47.9), with MTP
  92.6.
- A dense hybrid layer's residual adds ride in the RMSNorm that reads the
  sum next (`lk_add_rmsnorm`, int8 output included): two launches a layer
  fewer.
- Flash attention: a split past the keys returns at once (most of them
  at a short context, whose q loads and partial stores were most of the
  kernel) and the smallest split is 16 keys — decode 22.8 → 22.3 ms.
- Greedy argmax over the vocabulary is one block of 1024 a row with an
  online softmax (853 → 33 µs over 248k).
- Top-k sampling selects the k best in one pass instead of sorting the
  vocabulary (~25 ms a token less over 248k).
- Q3_K has a word-wide matvec (one tensor of the UD-Q4_K_XL mix: 317 →
  74 µs).

### Fixed

- Q8_0 rows of an odd block count read their quants right: the split
  layout's quant run then starts 2 bytes past a word boundary, and the
  word loads took the scale bytes beside it.
- A q4 KV cache with 512-wide heads reads all sixteen of a lane's dims;
  head shapes flash attention cannot read compact keep an f16 cache.
- Flash attention's partial buffer is sized for every batch size, not
  only the largest and one (a 341-position chunk with six KV heads
  overran it).
- The integer matvecs' quantised x is never reused after a kernel other
  than a matvec rewrote its source (an FFN norm after a float matvec).
- An MTP block that does not load whole is released and the model opens
  without it; a failed rollback copy stops the generation instead of
  continuing from mixed states, and no snapshot is taken of them.
- The web API: a refused prompt no longer leaves the previous reply to be
  stored as its own; `/web/chat` stores a conversation's turns under the
  generation lock; two `/web/pull` requests cannot both start a download.
  The chat page keeps New chat and Delete off while a reply streams, a
  tool call closed on its own line is rendered, and the model menu comes
  back after a failed switch.
- `spec` takes its default drafts from `NURLLAMA_DRAFT`, refuses a prompt
  longer than the context and stops at its end; `bench` reserves context
  for its batch steps (and refuses one wider than a chunk); a large
  `--topk` sorts once instead of an O(n·k) insertion; the live log keeps
  its last 500 lines; the chat page switches models only between replies.

## [0.27.0] — 2026-12-01

Requires gguf 0.6.3, gpu 0.17.10 and hub 0.3.1.

### Added

- **The web UI streams, switches models, downloads them and shows the
  server's log.** A chat streams as it is generated
  (`POST /web/chat/stream`, NDJSON frames `start` / `think` / `text` /
  `done`): with **Think** on, the model's reasoning fills a block that
  folds away when the answer starts, a **Stop** button ends the
  generation, and every reply closes with its token count, rate and
  prompt time; answers render as light markdown (lists, headings, code
  blocks, a `<tool_call>` as a box). The model menu lists the models
  directory, hub's shared cache and the `nurllama pull` store and loads
  the one picked (`GET /web/models`, `POST /web/model`; the old model is
  unloaded first, and a `start`-ed server saves the choice as its
  config's default). **Download…** lists a Hugging Face repository's GGUF
  files with their sizes and fetches one through hub — parallel
  connections, the shared `~/.nurl/models` cache, sha256-verified — in
  the background with a progress bar (`GET /web/hf/files`,
  `POST`/`GET /web/pull`). A drawer on the right, resizable and hidden
  with `L`, follows the live log (`GET /web/log?since=N`): model loads
  with their time and device memory, every generation with its prompt
  time and tokens per second, downloads, refusals; errors also pop up
  as toasts. The same lines go to stdout, flushed, so a background
  server's log file has them as they happen. The page has the nurllama
  logo as its favicon (`/favicon.svg`).
- The server runs four workers instead of one, so the log, the model
  list and a download's progress answer while a generation streams; a
  generation lock keeps model loads and generations one at a time, and
  each binds the CUDA context to the worker it runs on
  (`llm_bind_thread`).
- Qwen3.5 / Qwen3.8 think when asked: ollama's `think: true` (and the web
  UI's toggle) opens the `<think>` block their template opens with
  `enable_thinking`; the default is still the template's no-thinking
  prompt.

- **Q3_K, IQ4_NL and IQ4_XS weights run on the device.** Importance-matrix
  quantisations put these beside the K-quants — unsloth's
  Qwen3.8-27B-UD-Q4_K_XL has 91 IQ4_XS, 9 IQ4_NL and one Q3_K tensor — and
  such a model did not load: "model is missing required llama tensors (or
  dequant failed)", since gguf could not size IQ4_XS, and the host
  fallback would have expanded the rest to f32 (≈ 32 GB for that model).
  Each type now has a CUDA warp-per-row matvec and a portable one (the
  CPU backend's) that decode blocks inside the matmul, so the weights stay
  quantised on the device: the 27B model loads in 16.4 GB on an RTX 4090.
  IQ4's non-linear codebook rides in two 64-bit constants, a nibble
  picking its byte. `tests/quant_mv_test.sh` checks every type, at batch 1
  and 5, on both kernel shapes and both backends, against gguf's host
  dequant multiplied out in doubles (relative error ≤ 1.5e-6); on
  unsloth's Qwen3.5-0.8B IQ4_NL and UD-Q4_K_XL files the device logits are
  within 5e-7 of the span of the host-dequant path's, with the same top 5
  and the same greedy text on CUDA and the CPU backend.

## [0.26.0] — 2026-11-11

Requires NURL 0.91.0, gpu 0.17.8 and safetensor 0.6.2.

### Fixed

- **A backend that cannot say how much memory it has no longer leaves no
  room for the experts** (Agora #547). The expert budget was the free
  device memory less a margin, so a free of 0 (the CPU backend on any host
  without `/proc/meminfo` until gpu 0.17.8, and still on wasm) became a
  negative budget and "the device has room for -21845 routed experts". 0 is
  the backends' "unknown", and the budget now reads it that way: the
  experts go up whole, like every other weight. With gpu 0.17.8, nurllama
  runs on native Windows' CPU backend. Tiny llada2 (f32, q8) gives the
  same logits as on Linux, byte for byte. A glm_moe_dsa checkpoint
  differs from Linux by at most 2.4e-6, with the same argmax and the same
  greedy text, because UCRT's expf/sinf/powf return other bits than
  glibc's. In both, 8, 3 and 1 expert slots, and a 1 MiB expert cache,
  give the all-resident run's bytes.

### Changed

- **The DSA indexer's top-k is linear in the keys, not quadratic**
  (Agora #522). `lk_dsa_select` gave every (position, key) a thread that
  counted every key beating it: npos² work a position, the whole of a long
  prefill's indexer. On CUDA a block per position now finds the topk-th
  score exactly by 33 halvings of its order-preserving key range (gpukit
  0.11.14's `FKEY`), each a block-wide count; on the CPU backend a thread
  per position quickselects with a three-way partition. The same keys are
  selected, ties to the lower index (tests/dsa_select_test.nu: 24 cases of
  random scores down to a single distinct value, against the counting
  rule, on both backends). A launch, before → after:

  | npos × positions | CUDA (RTX 4090) | CPU backend |
  |---|---|---|
  | 4k × 1 | 116 → 52 µs | 2.7 → 0.10 ms |
  | 4k × 64 | 525 → 55 µs | 67 → 2.0 ms |
  | 32k × 1 | 915 → 288 µs | 64 → 2.0 ms |
  | 32k × 64 | 25.5 → 0.31 ms | 3.70 s → 9.6 ms |

Requires gpukit 0.11.14.

### Added

- **A Mixture of Experts larger than the device runs: its routed experts
  are streamed from the file** (Agora #521, `src/experts.nu`). When they
  do not fit beside everything else, a device cache holds as many as fit
  (least recently used out first) and a layer's router's picks that are
  not in it load from the mapped file — the host's page cache in between.
  A slot holds an expert as the all-resident stack does and the same
  kernels run over the slots, so the logits are the all-resident run's
  byte for byte, with any number of slots (a prefill chunk whose experts
  outnumber them runs in rounds; `lk_matvec_experts` skips an assignment
  whose expert is -1). Every form streams: a GGUF's stacks of any type, a
  checkpoint's per-expert or fused tensors, and EXL3 tensor groups —
  whole, or in tensor-parallel shares cut by whole tiles (fiore-lab's
  GLM-5.3 banks), joined back into the matrix exllamav3 quantised.
  `NURLLAMA_EXPERT_CACHE` (MiB) and `NURLLAMA_EXPERT_SLOTS` size the cache;
  `NURLLAMA_VERBOSE` / `NURLLAMA_PROF` report its loads and hits.
- **EXL3 routed experts** load at all (as the cache's slots; before, only
  EXL3 linears outside the experts did).
- **`--weights` takes a directory of shards**, and beside a checkpoint
  directory it adds them to the model's: an expert bank kept in a
  directory of its own (`nurllama run <Base> … --weights <bank>`).
- `tests/expert_stream_test.sh`; `tests/hf_ref.py make-experts` writes a
  tiny GLM whose routed experts are EXL3 groups, whole or in shares, in
  the checkpoint or in a bank of their own.

### Changed

- A bare `org/repo` argument points at `hub dir org/repo` and running the
  directory, not at converting it (a checkpoint directory runs directly
  since 0.25.0).

## [0.25.0] — 2026-11-07

Requires NURL 0.89.0 and tokenizer 0.6.

### Added

- **The glm-dsa architecture: GLM-5.x** (`model_type glm_moe_dsa`, in
  llama.cpp's `glm-dsa` GGUF layout). Agora #513.
  - **MLA attention, absorbed.** The query comes through `q_a` → RMSNorm
    → `q_b` as `[nope | rope]` per head; K and V come out of one latent
    per position (`kv_a_mqa` → RMSNorm on the latent, the shared rope key
    beside it). Each head's nope query goes through that head's `k_b` into
    the latent space, so every head attends the same cache row
    `[latent | rope]` — multi-query attention with head_dim
    kv_lora + rope, scaled by the pre-absorption head width — and each
    head's output comes back through its `v_b`. One cache row a position
    (576 floats for GLM-5), no separate V cache. Rotary is NORM (GLM's
    interleaved pairs).
  - **DeepSeek sparse attention.** The lightning indexer (query from the
    q_a latent, a LayerNormed key from x̂, both rotated on their first
    rope dims; ReLU scores weighted per indexer head, scale
    1/sqrt(dim·heads)) keeps the `index_topk` best keys of each position
    (`lk_dsa_score`, `lk_dsa_select`); `lk_attn` attends only those. A
    layer without indexer tensors is a "shared" layer and attends its last
    full layer's selection. Up to index_topk keys nothing is computed —
    every key is selected.
  - **MoE**: the llada2 router (sigmoid, selection-only bias, normalised
    and scaled weights) is no longer llada2's alone — any model with
    experts runs it after `leading_dense_block_count` dense layers; the
    shared expert's width may be given as `expert_shared_count`.
  - Kernels: `lk_rope` takes the rotary span's offset in the head,
    `lk_rmsnorm_s` row strides, `lk_matvec_experts` x / y row strides,
    `lk_attn` an optional key selection; new `lk_layernorm`, `lk_copy2d`,
    `lk_dsa_score`, `lk_dsa_select`. A recorded plan now moves every
    cache append by its own row width and replays the indexer's position.
  - The GLM tokenizer: `tokenizer.ggml.pre` `glm4` / `glm5`.

  Checked by `tests/glm_dsa_test.sh` against HF transformers'
  `GlmMoeDsaForCausalLM` (float32) on a tiny random checkpoint
  (`tests/glm_dsa_ref.py`: six layers, dense and MoE, full and shared
  indexer layers, index_topk 8) that llama.cpp's converter turns into the
  GGUF: same argmax and top-5, max logit delta ~6e-5 against a span of
  8.3, and text-identical greedy continuations, for a prompt within the
  indexer's top-k, one past it and one past a prefill chunk; q8_0 keeps
  the argmax; the tokenizer gives HF's ids.

- **An OpenAI-compatible API** on the same server (Agora #514):
  `POST /v1/chat/completions`, `POST /v1/completions`, `GET /v1/models`,
  `GET /v1/models/{id}`. Server-sent `chat.completion.chunk` /
  `text_completion` events ending in `data: [DONE]` (the role in the first
  chunk, `finish_reason` in the last, a usage chunk with
  `stream_options.include_usage`), or one object; `usage` on every reply;
  `max_tokens` / `max_completion_tokens`, `temperature`, `top_p`, `seed`,
  `stop`, `top_k`, with OpenAI's defaults; message content as a string or
  text parts; OpenAI's error shape. What it cannot do (`n` > 1, tools,
  structured output, logprobs, images) is refused, not ignored. The
  official `openai` Python client works against it.
- **One generation loop for both protocols.** ollama's and OpenAI's
  routes differ only in framing, so stop sequences (`options.stop` on
  ollama's) and `finish_reason` / `done_reason` (`stop` or `length` — it
  was always `stop`) are the same on both. A stop sequence is never sent,
  even one that spans tokens: a stream holds back what may start one.

- **GLM chat templates** (Agora #517): GLM-5.2 / 5.3's and GLM-5 /
  5.1's (GLM-4.7's too), picked from the GGUF's own template and rendered
  byte-identical to HF's `apply_chat_template` — they were taken for
  phi3's (both have `<|assistant|>`), whose format is not GLM's.
  `nurllama chat-template STYLE|MODEL [MESSAGES.json]` renders any
  conversation.

- **Reasoning apart from the answer** (Agora #518): a chat reply inside a
  `<think>` block — the template left it there, or the reply opened one —
  comes back as `reasoning_content` (OpenAI, `message` and stream
  `delta`) and `thinking` (ollama), its answer as `content`; a stream
  holds back a possible `</think>`, stop sequences end only the answer,
  and the web chat keeps the answer. An incoming assistant message's
  `reasoning_content` / `thinking` reaches the template; the template's
  switches — `reasoning_effort`, `chat_template_kwargs`
  (`reasoning_effort`, `enable_thinking`), ollama's `think` — render as
  the model's template renders them (checked against HF). The parser is
  one pure function of the text, shared by the stream, the whole reply
  and `nurllama think-split` (a hidden test command).

- **EXL3 weights** (Agora #519): exllamav3's trellis quantisation as a
  matvec weight type (`LkW.gt` ≥ `LK_EXL3`), loaded from a safetensors
  tensor group (`exl3_upload`: trellis, suh, svh, the mcg / mul1 marker)
  and never expanded — three launches: the input's 128-block Hadamard
  rotation with suh (`lk_exl3_had`), the trellis matvec decoding each
  weight once for the whole batch (`lk_exl3_mv`), the output rotation with
  svh. Codebooks 3INST, MCG and MUL1 through 65536-entry tables computed
  exactly as the CUDA kernels round (`exl3_luts`); integer and
  half-integer bitrates; widths padded to the 128-block are zero-extended
  and trimmed. `LkW` gains `aux` (the shared scratch). Checked by
  `tests/exl3_test.sh` against exllamav3's own reference: bit-exact
  dequantisation and x·W within 1e-6 relative for every codebook at 1–8
  and 2.5 bits, at GLM-5.3's shapes and a padded one, on CUDA and the CPU
  backend, and on a real tensor of fiore-lab's GLM-5.3 EXL3 checkpoint.

- **A Hugging Face checkpoint directory runs directly** (Agora #520):
  `run` / `chat` / `serve` / `logits` / `tokenize` take a directory with
  config.json, tokenizer.json and `.safetensors` shards, with no GGUF
  copy. `src/hfmodel.nu` builds the GGUF metadata llama.cpp's converter
  would write (hyperparameters per model_type — llama, mistral, qwen2,
  qwen3, glm_moe_dsa —, the BPE vocabulary, the pre-tokenizer read off
  the split regex, the end ids, the chat template) in memory and reads
  the tensors from the shards (`StSet`) under their HF names; the loader
  composes the routed experts' stacks and MLA's `k_b` / `v_b`, and runs
  any linear stored as an EXL3 group as EXL3, for every architecture.
  Every reader of a model's metadata goes through `model_meta`.
  `tests/hf_dir_test.sh`: tiny llama, qwen3 and glm_moe_dsa checkpoints,
  with and without EXL3 linears, match HF transformers' logits and
  greedy text.

### Fixed

- **A llama3 GGUF (`tokenizer.ggml.pre = llama-bpe`) is split as llama3
  splits** — digits in threes, whole-piece pre-tokens kept — not the
  gpt2 way (the split GLM shares: `PRE_LLAMA3`).
- **`/api/show` reports the model's own architecture keys**; it read
  `llama.*`, which only a llama model has.
- **A generation now ends on the model's end-of-turn and end-of-message
  ids, not only its eos** (Agora #517): `tokenizer.ggml.eot_token_id` /
  `eom_token_id`, as llama.cpp's `llama_vocab_is_eog` reads them. GLM ends
  its turn with `<|user|>` (its eot), so a GLM reply ran on into the next
  turn.
- **A token-auth server left ollama's routes open** (Agora #515):
  `/api/generate`, `/api/chat`, `/api/tags` and `/api/show` answered
  without the bearer token; only `/web/*` checked it. Every data route
  now asks the same check.
- **Sampling without top-k was quadratic in the vocabulary.** The top-k
  filter was a selection sort of the k best, run with k = the vocabulary
  when top-k was off: 2.4·10¹⁰ steps a token for a 155k vocabulary, a
  hang in practice. The candidates are now sorted (O(n log n)) only when
  a top-k or top-p filter needs them in order.
- **Generated text could reach a client as invalid UTF-8.** A token may
  end inside a character, and a byte-level vocabulary can produce
  malformed sequences; a streamed piece carried the half character, and
  either broke the JSON it went out in. A stream now holds a half
  character back until it is whole, and every malformed byte goes out as
  U+FFFD — streamed, non-streamed and in the web chat alike.
- `tests/start_test.sh` no longer races: it waited for neither wizard
  server it killed, and one still holding the history database's lock
  made `start -y` fail about one run in two.

## [0.24.0] — 2026-11-06

Requires NURL 0.89.0 and tokenizer 0.5.

### Added

- **The qwen35 architecture: Qwen3.5 and Qwen3.8** (`model_type
  qwen3_5`, dense models). Three layers of every four are Gated
  DeltaNet: the qkv projection goes through a causal depthwise conv
  (kernel 4) and SiLU, q and k are L2-normalised, and each value head keeps
  a dk×dv state that decays by `exp(A·softplus(α + dt))` and takes the
  delta rule `S += k ⊗ β(v − Sᵀk)`; the output is RMSNormed per head and
  gated by `silu(z)`. The fourth layer is full attention whose query
  projection also carries an output gate, with per-head Q/K norms and NEOX
  rotary on the first quarter of the head. New kernels: `lk_ssm_conv`,
  `lk_deltanet`, `lk_gnorm`, `lk_qgate_split`, `lk_sigmul`, `lk_zero`.
- Value head g reads key head g % n_k. The GGUF holds the value heads in
  ggml's tiled order, not the checkpoint's: llama.cpp's converter moves
  HF's head h to (h % r)·n_k + h / r (r = n_v/n_k) in every per-value-head
  tensor. Checked tensor by tensor on Qwen3.5-4B (r = 2) — A, dt, beta,
  alpha, z, the v rows and conv channels, the output projection's
  columns — against the HF checkpoint. With r = 1 (Qwen3.5-0.8B) the two
  orders agree, so a test on 0.8B alone cannot tell them apart; the 4B
  model's greedy text matches the reference.
- Only the full-attention layers keep a KV cache. A DeltaNet layer keeps
  its last conv inputs and its recurrent state, which cannot be rewound:
  a sequence starts at position 0, where the states reset, or continues
  where the last call stopped; anything else is refused by name.
- The file's multi-token-prediction block (`nextn_predict_layers`) is
  not run.
- The `qwen35` tokenizer split (tokenizer 0.5's `PRE_QWEN35`).
- **`CHAT_CHATML_NT`**: a ChatML template that thinks only when
  `enable_thinking` is true (Qwen3.5's) gets the empty
  `<think>\n\n</think>\n\n` its own generation prompt adds by default,
  so the model answers instead of reasoning aloud.
- `tests/qwen35_test.sh`, against `tests/qwen35_ref.py`, an independent
  numpy forward that `tests/qwen35_hf_check.py` holds against HF
  transformers' Qwen3_5 model on the original checkpoint (same argmax and
  top-5 on three prompts, correlation 0.9998 — the rest is Q8_0). On
  Qwen3.5-0.8B Q8_0: logits match the reference to max|Δ| ≈ 2e-5 over a
  span of ~27 with the same top-5, and greedy continuations are
  text-identical, for a short prompt and a 110-token one whose states
  cross a prefill chunk boundary into decoding — on CUDA (RTX A2000,
  47 tokens/s) and on the CPU backend (12 tokens/s). Token ids equal HF's
  on six texts in five scripts.

### Not yet

- The MoE variants (Qwen3.5-35B-A3B and up).

## [0.23.0] — 2026-11-05

Requires NURL 0.88.0 and nurldb 0.3.

### Changed

- **The web chat's history is a nurldb database, not SQLite.** It lives in
  the directory `$NURLLAMA_HOME/history`, and nurllama no longer links
  libsqlite3. The server opens it once at startup and every request works
  through its own session on it; until now SQLite was opened anew for
  every request. The endpoints and their JSON are unchanged.
- **A history from an earlier version is not carried over.** The old
  `$NURLLAMA_HOME/history.db` stays where it is, untouched, and the new
  history starts empty.
- Adding a message and setting the conversation's title from it is one
  transaction, and so is deleting a conversation with its messages: a
  crash leaves both or neither.

### Fixed

- A second server on the same `NURLLAMA_HOME` stops at startup with "the
  database is already open" (nurldb's directory lock). Before, both
  servers wrote one history.
- nurllama compiles again. Since the compiler began checking a binding
  read out of a field against the field's current value (agora #265), a
  `GpuKit` read out of the model's struct and used inside the layer loop
  was compared as the wrong type, and clang rejected the program. The
  compiler now reaches the handle's pointer through its `Locked`.
- A browser's first chat turn that fails (no model, a model that does not
  load) now answers with the `nl_client` cookie it was given. Before, the
  error response was a fresh one without it: the conversation the turn
  had made belonged to a GUID the browser never learned, and it never saw
  that conversation again.
- `tests/start_test.sh` tests the history without a model: a 20 KB
  message with quotes and UTF-8 read back byte for byte, its title,
  scoping for listing, reading and deleting, a restart, and the
  second-server refusal.

## [0.22.2] — 2026-10-21

### Fixed

- Requires gpu 0.17.7 / gpukit 0.11.13: uploading a mapped model's tensor bytes was
  refused as a write to an Arc's payload until gpu declared its upload path read-only.

## [0.22.1] — 2026-10-21

### Fixed

- Installable as a dependency: the sources in `src/` imported their siblings as
  `src/<name>.nu`, which resolves only with the package root as the working
  directory, not under a consumer's `deps/nurllama/`. They are written relative to
  the importing file (`<name>.nu`) now, which resolves in both layouts.

## [0.22.0] — 2026-10-16

- **Every kernel is a gpukit checked kernel.** The 39 CUDA-C kernels launched over raw device addresses are gone: a weight is a byte buffer (`GkBBuf`) read with byte, 16- and 32-bit word loads, activations are `GkBuf`s, and every load and store is bounds-checked. `unsafe` 3 → 0, `raw` 18 → 0. The engine holds no device address.
- **Same bits.** Each new kernel was compared with the raw one it replaces on random inputs over every routing the backend takes (103 cases on CUDA, 77 on the CPU backend), all identical. Logits, greedy tokens and prefill hashes are identical on Qwen3-0.6B Q8_0, Qwen3-4B Q8_0, Qwen3-14B Q4_K_M and SmolLM-135M Q4_K_M, on CUDA and on the CPU backend.
- **Faster on an RTX 4090:**

  | Model | Decode, ms a token | Prompt of 150 |
  |---|---|---|
  | Qwen3-14B Q4_K_M | 56.7 → 50.7 | 6.3 → 5.3–5.6 s |
  | Qwen3-0.6B Q8_0 | 3.81 → 3.63 | 75.2 → 74.5 ms (repeated) |
  | Qwen3-4B Q8_0 | 9.93 → 9.89 | 532 → 539 ms |
  | SmolLM-135M Q4_K_M | 2.84 → 2.48 | 31.5 → 29.4 ms (repeated) |

  - The decode attention is one block per position and head: the block's maximum through shared memory, each softmax weight computed once into a shared tile, and every thread summing in position order — the old kernel's bits, without each of the head's threads recomputing every weight (17.8 → 10.0 µs a layer on Qwen3-0.6B). The score pass and RMSNorm stay 4–6 % behind their raw originals (11.8 → 12.5 µs, 9.3 → 9.7 µs).
  - Q6_K's matvec is 26–28 % faster than the raw one and Q4_K / Q5_K are level or faster. A block is a window: every offset inside it is a constant plus a loop counter, so no check is left in the block.
  - Up to four call shapes stay recorded (a prompt's 64-position chunks, its remainder, decode), each replayed with the new position. The single kept plan used to be recorded again twice per prompt, as chunk and remainder took turns.
  - A chunk's embedding rows go to the device in one copy rather than one per row.
- **The CPU backend is faster too** (i7-5930K, 8 threads; identical hashes):

  | Model | Decode, ms a token | Prompt of 150 |
  |---|---|---|
  | Qwen3-0.6B Q8_0 | 109.4 → 84.5 | 6.73 → 5.53 s |
  | SmolLM-135M Q4_K_M | 41.8 → 32.9 | 4.63 → 3.43 s |

  The host adds one float a cycle on one port and converts integers on the same one, so it gets its own matvecs (routed when the backend is not CUDA). Each keeps the GPU form's order of additions — the same bits — but computes the products (dequantised value × x) in loops the host compiler vectorises, through windows checked once a block, and runs independent blocks' sums side by side where a format sums each block on its own. The batch matvecs (q8_0, f32) read a 2-D window and write their 32 products out, so the compiler vectorises across positions as it did the raw kernels. Every format is level with its raw original or faster (single position: q8_0 1.6×, q5_K 1.6×, q5_0 1.35×). RMSNorm and the attention scores take a row per thread there (the sum once, not once per element), and the attention's weighted sum stays a thread per output (a block barrier is a fiber switch on the CPU backend). The q8_0 repack at load copies a row per thread.
- A first prompt costs a few milliseconds more than before (each kernel is checked and each call shape recorded on first use) and loading costs less (13 kernel modules loaded instead of 39).
- `finetune.nu`: four locals that shadowed outer names are renamed.

## [0.21.3] — 2026-10-15

- The API server's text settings (the resident model's name, the store root, the wizard's model, token and history path, `--weights`) are a `( Locked ApiCfg )` read as copies. As string globals they were replaced at run time (a model switch renames the resident model) while other requests read them, and the compiler now refuses that in safe code.
- `llm_open_st` is no longer `unsafe` (4 → 3). Each layer tensor is uploaded first and then appended to the model's per-layer columns by `__lm_put`, which takes only those two columns. Before, one call took the whole model `inout` together with two of its own columns, and the borrow checker rightly refused it: through the model, the callee could have replaced a column it was also holding. Inference is unchanged: the 22 inference checks (numpy logits and greedy text, CPU/GPU parity, K-quants, gemma3, qwen2) pass.

## [0.21.2] — 2026-10-15

- Weight uploads are safe code. GGUF tensors are uploaded from `gguf_tensor_bytes` views with `gpu_upload_bytes`, dequantised ones with `gpu_upload_vec`, and the router bias with a new `__lm_scratch_from`. Only the q8_0 repack kernel launch stays `unsafe`, in its own helper. `unsafe` functions: 6 → 4.
- The MoE router bias was read through a raw pointer for `n_expert` × 4 bytes whatever the tensor's size. It is now read with the bounds-checked `bytes_read_u32_le`, and a short tensor fails the load instead of reading past it.
- Generation on the tiny q8_0 and f32 test models is identical to 0.21.1.

## [0.21.1] — 2026-10-14

### Changed

- The engine and finetune records start as literals of their empty values
  (`gpu_none`, `gpu_kernel_none`, `tok_empty`, `gguf_empty`, empty Vecs)
  instead of `locked_zero`: two `unsafe` functions fewer. What stays
  `unsafe` uploads device memory or launches kernels. Requires tokenizer
  0.4.6 and gguf 0.6.1.

## [0.21.0] — 2026-10-14

### Changed

- Finetuning follows grad 0.13: `ft_graph` takes the tape `inout`, and the device program it uploads into is passed `inout` too.

## [0.20.0] — 2026-10-14

### Changed

- 8 `unsafe` functions left (68 in 0.19.2): the kernel compile, the
  device uploads, the evaluation core that launches kernels over device
  addresses, and building an engine from zeroed memory.
- A `Llm` is its engine in a `Locked` beside its immutable record
  (tokenizer, vocabulary size, context, mask id, diffusion flag) in an
  `Arc`: an evaluation takes the engine for the call and gives it back,
  where it was an `Arc` changed through `arc_ptr` from any thread holding
  a copy — two requests evaluating at once raced on the KV cache and the
  scratch buffers. `llm_tok`, `llm_n_vocab`, `llm_n_ctx`, `llm_mask_id`
  and `llm_is_diffusion` never wait for an evaluation.
- `FtModel` is its training state in a `Locked`, likewise; the public
  calls take it and hand an `inout` view to their bodies, so a call that
  calls another (`ft_train_ck` → `ft_graph` → `ft_embed`) does not take
  it twice.
- The server's resident model is a `Locked` global set at start.
- Sampling reads a row of logits with one take of the engine
  (`llm_logits` / `llm_logits_row`, new) instead of one per logit;
  `exp` is the standard library's.
- `nurllama run`/`dgen` write generated text with `fd_write_all`; the
  pull's staging file starts as `file_none`; checkpoint F64 tensors are
  read through a checked byte view.
- Outputs are byte-identical to 0.19.2: logits, greedy and sampled
  generation (llama and llada2, f32 and Q8_0), and a LoRA finetune's
  adapters, checkpoint, resume, streamed run and merged model.

### Fixed

- tests/start_test.sh matched the wizard's `→` with `.`, which is one
  byte under a C locale: the checkpoint-listing check failed outside a
  UTF-8 locale.

## [0.19.2] — 2026-10-14

### Fixed

- A Gemma checkpoint's norm weights (stored as w − 1) were widened by
  `__lm_add1` through safetensor's `_st_u32`, which takes a byte view
  since safetensor 0.6 — it was still handed the buffer's raw address, and
  read it as a view of garbage length. The compiler accepted the
  ill-typed call; it rejects it now (h268). `__lm_add1` works on a view
  of the buffer and is no longer `unsafe`.

### Changed

- Requires gpukit 0.11 (its kit state behind a lock; census accessors return a `String`).

## [0.19.1] — 2026-10-14

Requires NURL 0.73.0 (`slice_at`, `slice_put`, `rc_take`, `locked_take`).

### Changed

- Loops that read or wrote through `vec_data` pointers index slices (`slice_at` / `slice_put`, as fast as the pointers), and functions with nothing raw in them are no longer marked `unsafe`.
- 2 fewer functions are `unsafe` than in 0.19.0 (67 left).
- Requires gguf 0.6 (`gguf_tensor_ptr` is `raw` there; the loaders that take tensor addresses were already `unsafe`) — its dequantiser is 2–4× faster.
- Requires gpu 0.17. The `lk_*` launchers take device addresses as plain integers and launch kernels that index them by the sizes they are given; they were safe to call with any numbers — now they are `raw` (their callers already vouched), and `lk_build`, which compiles this package's own kernel sources, is `unsafe`.
- Requires safetensor 0.6 (`st_tensor_ptr` is `raw` there; the loaders that take tensor addresses were already `unsafe`).

## [0.19.0] — 2026-10-12

Requires NURL 0.73.0, in which a field written through a raw pointer
drops what it held, a mutable module global may own a `String`, a `Vec`
or a handle, and a foreign function may take an `inout` parameter.
The published 0.18.3 does not compile under it.

### Changed

- The zero `File` handle the puller keeps until one is opened is built
  with the cast `# File # s 0`: a standard-library handle now holds its
  state in a `( Shared T )`.
- The resident model is a module global that owns it (an option: none
  is loaded until the first request), where it was an `Arc` kept as a
  word; the `--weights` path is an owned string, where it borrowed the
  command line's.
- The finetune loop's replaced buffers are dropped by the store; the
  `mem_take` before each is gone.
- Requires gpu 0.16 and grad 0.12.

### Removed

- `llm_into_word` and `llm_word_release`: a module global holds an
  `Llm` as it is.

## [0.18.3] — 2026-10-11

Requires NURL 0.73.0, which allows `mem_forget`, `mem_take` and the
`rcbox` primitives only in `unsafe` code and reads a null library-handle
literal as raw memory. The published 0.18.2 does not compile under it.

### Changed

- `FtModel` and `Llm` keep their state in an `Arc` (stdlib/std/arc.nu)
  instead of an `rcbox`. The share and drop hooks are ordinary safe
  functions — the Arc does the counting — and so are the constructors that
  build one from a whole value; every copy is still the same state, and
  its last owner releases it.
- Its `--version` (or the version it reports) is read from `nurl.toml`
  with `( pkg_version )` instead of being written by hand, so it can no
  longer drift from the manifest.
- Requires gguf 0.5, safetensor 0.5, gpu 0.15 and gpukit 0.10.
- The safetensors second source is a `?St`; the GGUF is bound straight
  from `gguf_open`. A model kept in a server global is one owner behind a
  word made with `arc_into_word`.

### Fixed

- The package compiles again under NURL 0.72.0 and later.

## [0.18.2] — 2026-10-09

Requires NURL 0.72.0, which draws the raw-memory boundary at every call:
only an `unsafe` function may call one taking or handing back a raw
pointer (`*T`), build a library handle (a `Slice`, a `Vec`, …) field by
field, or call a C primitive that reads as far as its caller says. The
published 0.18.1 does not compile under 0.72.0. The functions that do
are declared `unsafe`. No change in behaviour.

Loops that walked a string with `nurl_str_get` — which measures the
string from its start on every call, so a scan is quadratic in the
string's length, and nurlc 0.72 warns about the shape — read through a
view measured once (`slice_of_str` + `slice_byte`). No change in
behaviour.

## [0.18.1] — 2026-10-07

Requires NURL 0.71.0, whose ownership rules are on by default: the
functions that work with raw pointers are declared `unsafe`, and values
are read before they move rather than after. The published 0.18.0 does
not compile under 0.71.0.

## [0.18.0] — 2026-10-03

Nothing is released by hand any more. Requires NURL 0.69.0.

- `llm_open` / `llm_open_st` return an **`Llm` handle** (was `*Llm`) and
  `ft_open` an **`FtModel` handle** (was `*FtModel`): every copy is the
  same model, and its last owner releases the weights, the KV cache, the
  mappings and the device context. `llm_close` / `ft_free` are optional
  early releases; the `NURLLAMA_PROF` totals print when the model goes.
  A server keeps its resident model as one word (`llm_into_word` /
  `llm_word_release`).
- `cfg_free`, `chat_msg_free`, `chat_msgs_free`, `ft_train_free` and
  `lk_free` are gone: `NlConfig`, `ChatMsg`, `FtTrain` and `LlmKernels`
  are plain values the compiler drops.
- Follows the dependencies' handles: `tok_new` takes a `Gguf` and returns a
  `Tok` (was `*Gguf` → `*Tok`), `llm_tok` returns `Tok` (was `*Tok`),
  `chat_style_of` takes `Gguf`, and every `llm_*` / `ft_*` / `dz_generate`
  / `sample_*` function takes the `Llm` / `FtModel` handle instead of a
  pointer (`ft_graph` takes a `GTape` and `ft_stream_upload` a `GProg`
  handle from grad 0.11, both were pointers).
- `ft_graph` fills a `( Vec i )` of LoRA parameter ids (was a raw
  `*u` block the caller sized), and `ft_adapters_load` returns the rank
  through an `inout i` (was a `*u` cell). New shape accessors
  `ft_n_embd` / `ft_n_layer` / `ft_n_head` / `ft_n_kv` / `ft_head_dim` /
  `ft_n_vocab` / `ft_rope_style` and `ft_has_qk_norm`.
- The trainer's optional norm / bias tensors are values (`FtV`) rather
  than heap boxes behind raw words, and a NORM-rope q/k bias is now
  un-permuted in place: the old code built a literal from the boxed
  vector, which copies it, and un-permuted the copy. No llama-family
  model carries q/k biases, so no trained or merged output changes.

### Fixed

- Training again with an `FtModel` after `ft_merge_st` no longer trains on
  zero inputs: the merge consumes the host embedding table, and the next
  `ft_train` / `ft_train_ck` now streams it back from the GGUF along with
  the dropped base (`ft_reload_base` restores both). Before, every token
  embedded as a zero row, the CE sat at ln(n_vocab) and nothing learned.

## 0.17.7

The merged LoRA weight is no longer freed after its owner took it over (a double free under NURL 0.67.0, #1143).

## 0.17.6

`--version` reported 0.17.4 while the manifest said 0.17.5.

The string is a literal in the source and nothing derives it from `nurl.toml`,
so the bump to 0.17.5 moved one and not the other. A published version cannot be
replaced, only superseded — which is what this is.

## 0.17.5

`cfg_free`, `chat_msg_free`, `chat_msgs_free`, `ft_free`, `ft_train_free`, `lk_free` now take a **`sink`** parameter.

The compiler-ownership hardening in toolchain 0.65.0 (#1107) reached these
signatures: a free function must consume the handle it releases, so the
checker can prove the caller cannot use it again. The change landed in the
monorepo at the time and this package was never republished, so the registry
has been serving 0.17.4 with different source ever since. That is what this
release closes.

For a caller the effect is the ownership rule, not the call: the value is
gone after the free, and using it again is now a compile error instead of a
use-after-free. Code that already treated it that way needs no edit.

## 0.17.4

**Do not use 0.17.3.** It shipped the pin change below with a stale
`--version` literal — the binary announced `0.17.2`, a version whose
contents it does not have. A published version can be yanked but never
replaced, so the correction is this release: identical content, and
`--version` prints `0.17.4`.

## 0.17.3

Dependency requirements now pin the **major**, matching the rest of the
registry packages:

- `gguf` `^0.3` → `^0`
- `safetensor` `^0.3` → `^0`
- `tokenizer` `^0.3.0` → `^0`
- `gpu` `^0.11` → `^0`
- `grad` `^0.10` → `^0`
- `nn` `^0.1` → `^0`
- `gpukit` `^0.6` → `^0`
- `tensor` `^0.4` → `^0`
- `hub` `^0.1` → `^0`

A minor release of a dependency is picked up on the next install now,
instead of stranding this package on the minor its requirement happened
to name. That was not hypothetical here: a registry install
resolved `gpukit` to a 0.6 series while the monorepo builds this package
against 0.7 — two different builds of the same commit.

No source change.

## 0.17.2

- Requires `http ^0` instead of `^0.3`. http has been 0.4.0 since #1014
  and 0.4.0 is what this package is built and tested against in the
  repo, but the manifest still asked for `^0.3` — so an install from the
  registry resolved http 0.3.2 and compiled against different code than
  anything here was tested on. `nurlpkg publish` refuses on exactly that
  mismatch, which is how it surfaced. The caret sits on the major so a
  0.x minor release of http cannot silently re-open the same gap in
  every consumer.
- `--version` reports the manifest version.

## 0.17.1 — 2026-08-11

- Republish of 0.17.0: the 0.17.0 upload to the registry was corrupted
  by a transport failure and has been yanked; 0.17.1 is the same code.

## 0.17.0 — 2026-08-11 (yanked)

Serve/UX overhaul: the web chat server is usable straight from `serve`,
and every "that's not a model" path says what to do instead.

- **`serve [model]`** (also `--model MODEL`): the server now takes a
  default model — the web UI chats with it, and an `/api/generate` /
  `/api/chat` request that names no model of its own falls back to it.
  Previously the bare `serve` hosted a web UI that answered **500 to
  every message**, because only `nurllama start` could configure a model.
  The model is resolved at startup, so a bad name fails immediately with
  guidance instead of as a 500 on the first chat.
- **Real error messages in the web UI.** `/web/chat` failures now carry
  the actual reason ("no model is configured — restart the server with
  a model: nurllama serve MODEL…", or the load error), the UI displays
  the server's message instead of `[error: http 500]`, and a server with
  no model shows a banner on page load saying chat will not work yet.
- **`serve --weights` without a model is refused** with an explanation:
  `--weights` replaces the tensors of a model, it does not select one —
  `nurllama serve base.gguf --weights merged.safetensors`.
- **run/chat/serve no longer download a whole repository.** A bare
  `org/repo` ref used to fetch every safetensors shard (gigabytes) and
  then fail, because run/chat need a GGUF. It is now refused up front
  with the three working forms: `org/repo/model.gguf`, `nurllama convert
  org/repo model.gguf`, or `--weights merged.safetensors` over a GGUF.
  An argument with no slash (a typo, or a name missing from the store)
  lists what a model argument can be instead of surfacing a raw
  `hub: cannot list the repository (HTTP 401)`.
- The served model is echoed under the name you gave (`qwen3-4b`), not
  its resolved blob path.
- `/api/show`'s "not found" error now says how to list and pull models.

## 0.16.0

- `serve --weights FILE` — the API twin of `run --weights`: every model
  the server opens takes its tensors from the given safetensors file
  (the GGUF still supplies hyperparameters and the tokenizer), so a
  finetuned/merged checkpoint serves over the ollama-compatible API.

## 0.15.0

- `finetune --window-stride N` — step k trains window `(k·N) mod nwin`;
  `0` picks a golden-ratio stride coprime with `nwin`, so even a short
  run samples the whole corpus evenly while an epoch still visits every
  window exactly once. Recorded in the checkpoint; resuming under a
  different stride is refused.
- `finetune --merge-only` — skip training, read the adapters file
  (`--out`) back and write the merged model (`--merged`); the
  low-memory recovery path after a crash between adapter save and merge.
- The streamed merge lost three memory peaks (four OOM kills on a 31 GB
  box merging a 4B model): layer bases page out after their last use,
  the embedding copy is consumed once written, and safetensor 0.3.2
  streams exact-capacity chunks to disk.

## 0.14.0

- `finetune --checkpoint FILE [--save-every N] [--resume]` — resumable
  training: LoRA values, both Adam moments and step counters written
  atomically (tmp + rename) every N steps and after the last one. A
  killed-and-resumed run replays the uninterrupted one bit for bit.

## 0.13.0

- The **qwen3** architecture: NEOX rotary, no Q/K/V bias, stated
  `head_dim`, per-head Q/K RMSNorm — every one silent when wrong, so
  verified against an independent numpy implementation (identical
  argmax/top-5, text-identical greedy continuation). Training carries
  the same shape; `--merged` writes the q_norm/k_norm weights.
- `finetune --stream` — base weights stream onto the device one tensor
  at a time: Qwen3-0.6B trains in 6.1 GB of host RAM instead of 13.8,
  with a step-0 loss identical to the last bit.
- Fixed: the unsupported-architecture error printed freed bytes.

## 0.12.1

- Correctness fix for the `--weights` path: genuine HF llama-family
  checkpoints store rotary q/k lanes half-split, but the NORM rope
  kernel rotates adjacent lanes — every real HF llama/SmolLM/TinyLlama
  checkpoint ran with misrotated attention and produced fluent-looking
  garbage. The loader now applies the converter's interleave at load;
  `finetune --merged` writes true HF lane order (regenerate merged
  files written by 0.12.0).

## 0.12.0

- `nurllama finetune <model.gguf> <data.txt>` — LoRA training on the
  GPU over the `grad` autograd tape; adapters save as safetensors,
  `--merged` writes a full runnable model. Proven by a wiring oracle
  against the inference engine (top-1 identical) and by the merged
  model reproducing its training sentence.
- Fixed: an HF tensor-name collision silently enabled a spurious
  per-layer normalization for every real HF llama/qwen2 checkpoint.

## 0.11.1

- `NURLLAMA_PROF=1` also prints a load-phase breakdown; model uploads
  ride gpu 0.9.0's pinned-staged parallel-stripe path.

## 0.11.0

- Diffusion decode 3× faster (llada2.1-mini q8_0: 33.7 s → 11.5 s)
  without changing a single generated token: fully on-device MoE FFN,
  GPU-reduced greedy decode, q8_0 repacked for aligned reads, a
  batch-reuse output projection, and freeze re-eval skipping.
  `NURLLAMA_PROF=1` prints a per-phase GPU time breakdown.

## 0.10.0

- `nurllama start` — an interactive setup wizard (model, bind scope,
  open/bearer-token access, port → `$NURLLAMA_HOME/config.json`) that
  launches the server; `start -y` reuses the config unprompted.
- The server hosts a self-contained **web chat UI** at `/`: per-browser
  cookie GUIDs, conversations persisted to SQLite scoped to the client,
  token-auth gating of every `/web/*` and `/api/*` endpoint when
  configured.

## 0.9.0

- **Diffusion language models**: the llada2 architecture (LLaDA2.x MoE)
  and its block-denoise decode with LLaDA2.1 editing — proven to
  produce ids identical to a reference-faithful python loop.
- `nurllama convert` — HF checkpoint directory → llama.cpp-convention
  GGUF, streaming at constant memory, verified tensor-for-tensor.

## 0.8.0

- The tokenizer engine moved into its own package (`tokenizer`) —
  loadable from GGUF metadata or HF `tokenizer.json`; parity tests
  against independent python SentencePiece/BPE still pass token for
  token.

## 0.7.0

- `run --weights model.safetensors` — weights from the container HF
  actually ships, with the GGUF supplying hyperparameters and
  tokenizer. Reproduces HF transformers' logits to max|Δ| = 1.1e-4.

## 0.1.0 – 0.6.x

The engine arc: GGUF parsing and the quantised formats (Q4_0…Q6_K),
llama/qwen2/gemma3/phi3 architectures read from each model's own
metadata, SentencePiece + byte-level BPE tokenizers, the
content-addressed model store with resumable sha256-verified pulls,
`run`/`chat`/`serve` with the ollama-compatible API, warp-per-row CUDA
matvecs with the CPU/OpenMP backend producing byte-identical output,
and batched prompt prefill.
