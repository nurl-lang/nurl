# nurllama

Run language models locally. Pull a GGUF model, chat with it, or serve
an **ollama-compatible** and an **OpenAI-compatible API** your existing
clients already speak — all in pure NURL, from the GGUF parser to the
GPU kernels.

```sh
nurlpkg install nurllama
```

## Sixty seconds

```sh
$ nurllama pull hf.co/Qwen/Qwen2.5-0.5B-Instruct-GGUF/qwen2.5-0.5b-instruct-q4_k_m.gguf
qwen2.5-0.5b-instruct-q4_k_m [=============>    ] 74%  294.1 MB / 397.8 MB  31.2 MB/s
pulled qwen2.5-0.5b-instruct-q4_k_m (sha256:5c1e0d97a2b4…, 397.8 MB)

$ nurllama run qwen2.5-0.5b-instruct-q4_k_m "The capital of France is" -n 12
 Paris. It is the largest city in Europe and the third

$ nurllama chat qwen2.5-0.5b-instruct-q4_k_m
chat ready — /exit to quit
> what is a GGUF file?
It is a container format for model weights…

$ nurllama serve qwen2.5-0.5b-instruct-q4_k_m
nurllama serving on http://127.0.0.1:11434
```

That last line is three things at once: the **ollama-compatible API**,
the **OpenAI-compatible API** under `/v1`, and a **web chat UI** — open <http://127.0.0.1:11434> in a browser and talk
to the named model. The model you pass to `serve` is the default: the
web UI chats with it, and an API request that names no model of its own
falls back to it. (Without a default, the web UI cannot chat and an API
request must carry `"model"` — `serve` will tell you so rather than
answering 500.)

```sh
$ curl localhost:11434/api/generate -d '{"prompt":"Once upon a time"}'
{"model":"qwen2.5-0.5b-instruct-q4_k_m","response":",","done":false}
{"model":"qwen2.5-0.5b-instruct-q4_k_m","response":" there","done":false}
…
{"model":"qwen2.5-0.5b-instruct-q4_k_m","done":true,"prompt_eval_count":5,"eval_count":40}
```

One object per token, the moment it decodes. `stream:false` returns a
single aggregated object instead. Naming a different model in the
request (`"model":"SmolLM-135M.Q4_K_M"`) swaps it in — one model is
resident at a time.

## Commands

| | |
|---|---|
| `start [-y]` | interactive setup wizard → config + a **web chat server** (below). `-y` reuses the saved config. |
| `pull <src> [--name N]` | `hf.co/ORG/REPO/FILE.gguf` (`$HF_ENDPOINT` for a mirror) or any URL. Resumes an interrupted download. A Qwen4 or NemoChonk model's MTP file comes along, recorded in N's manifest (not a model of its own; `rm N` removes it with N). |
| `run <model> "<prompt>"` | `-n` tokens, `--temp` (0 = greedy), `--topk`, `--topp`, `--seed`, `--ctx` |
| `chat <model>` | interactive; uses the model's own chat template |
| `serve [model] [--host] [--port] [--weights F]` | ollama- and OpenAI-compatible APIs + web chat UI on 11434; `model` is the default the web UI and the APIs use |
| `list` · `rm <name>` · `verify <name>` | the local store |
| `convert <hf-dir> <out.gguf> [--type T]` | HF checkpoint → GGUF (`q8_0` default, `f16`, `bf16`, `f32`) |
| `tokenize` · `detok` · `vocab` · `logits` · `vision-embed` | inspection taps |

`<model>` is one of three things, tried in this order:

1. a **path** to a `.gguf` file — `./qwen3-4b.gguf` — or to a **Hugging
   Face checkpoint directory** (config.json, tokenizer.json and its
   `.safetensors` shards), opened as it is: see below
2. a **name** from the local store — `nurllama list`
3. a **Hugging Face ref naming a `.gguf` file** —
   `Qwen/Qwen2.5-0.5B-Instruct-GGUF/qwen2.5-0.5b-instruct-q4_k_m.gguf`,
   fetched on demand into the shared `~/.nurl/models` cache

A model split into several files (`NAME-00001-of-0000N.gguf` …, as
llama.cpp's gguf-split writes a large one) is named by its first file:
the others are found beside it, or — fetched from Hugging Face — in the
cache, and a pull of the first fetches them too.

A bare `org/repo` is **not** a model argument for run/chat/serve: that
names a whole safetensors checkpoint repository, so nurllama refuses it
*before* downloading gigabytes and prints the working forms.

A checkpoint **directory** on disk, though, runs directly — no GGUF copy
of it is written (`src/hfmodel.nu`). Its config.json, tokenizer.json,
tokenizer_config.json and chat template become, in memory, the GGUF
metadata llama.cpp's converter would write, and its shards become the
tensor source, read under their Hugging Face names; so the loader, the
tokenizer and the chat styles take the one path a GGUF takes. A routed
experts' stack is assembled from the per-expert tensors (or transformers
5's fused ones), MLA's `kv_b_proj` is split into the per-head `k_b` /
`v_b`, and any linear stored as an **EXL3** tensor group is run as EXL3.
Architectures: `llama` / `mistral`, `qwen2`, `qwen3`, `glm_moe_dsa`, `dory2`, with
a BPE `tokenizer.json`; `tests/hf_dir_test.sh` holds llama, qwen3 and
glm_moe_dsa checkpoints — with and without EXL3 linears — to HF
transformers' own logits and greedy text, `tests/dory2_test.sh` a dory2 one
to its reference. Another model_type, or a
checkpoint you would rather keep as one file, converts:

```sh
$ nurllama convert org/repo model.gguf     # safetensors checkpoint → GGUF
$ nurllama serve model.gguf
```

**HTTP API:** `POST /api/generate`, `POST /api/chat`, `GET /api/tags`,
`POST /api/show` (ollama's), and `POST /v1/chat/completions`,
`POST /v1/completions`, `GET /v1/models`, `GET /v1/models/{id}`
(OpenAI's).

### The OpenAI-compatible API

Point any OpenAI client at `http://HOST:11434/v1`:

```python
from openai import OpenAI
client = OpenAI(base_url="http://127.0.0.1:11434/v1", api_key="unused")
r = client.chat.completions.create(model="qwen2.5-0.5b-instruct-q4_k_m",
        messages=[{"role": "user", "content": "Why is the sky blue?"}])
print(r.choices[0].message.content)
```

```sh
$ curl localhost:11434/v1/chat/completions -d '{"messages":[{"role":"user","content":"hi"}],"stream":true}'
data: {"id":"chatcmpl-…","object":"chat.completion.chunk",…,"choices":[{"index":0,"delta":{"role":"assistant","content":""},…}]}
data: {…"choices":[{"index":0,"delta":{"content":"Hello"},…}]}
…
data: {…"choices":[{"index":0,"delta":{},"finish_reason":"stop"}]}
data: [DONE]
```

* `messages` go through the model's own chat template; `content` is a
  string or an array of `text` parts (`developer` is read as `system`).
* `max_tokens` / `max_completion_tokens`, `temperature`, `top_p`, `seed`,
  `stop` (a string or an array) and `stream` with
  `stream_options.include_usage` behave as OpenAI documents them, with
  OpenAI's defaults (temperature 1, top_p 1; a chat runs to the end of its
  turn, a completion to 16 tokens). `top_k` is taken too.
* `min_tokens` (vLLM's): the turn does not end before the reply has so many
  tokens, reasoning included; until then the tokens that end
  a turn are not among those it draws from. A `stop` sequence ends it all the same.
* Every response carries `usage`; `finish_reason` is `stop` (end of turn
  or a stop sequence) or `length` (the token budget or the context).
* A stop sequence is never sent, not even the part of it that arrived
  first: a stream holds back what might be the start of one until the
  next token says otherwise, and a token that ends inside a UTF-8
  character waits for the rest of it. Bytes a model emits that are not
  UTF-8 reach the client as U+FFFD — JSON is UTF-8 — the same streamed or
  not.
* **A reasoning model's reasoning comes apart from its answer.** When the
  chat template leaves the reply inside `<think>` (GLM's do), or the reply
  opens one itself, everything up to `</think>` is the reasoning (gemma4's
  is its `<|channel>thought … <channel|>`):
  `message.reasoning_content` / `delta.reasoning_content` (the field
  DeepSeek's API, vLLM and llama.cpp's server use) and ollama's
  `message.thinking`; the rest is `content`. A stream holds back a
  possible `</think>` like a stop sequence, and stop sequences end the
  answer, never the reasoning. An assistant message in the history may
  carry its own `reasoning_content` (ollama: `thinking`); the template
  gets it as the model's template expects.
* The template's own switches: `reasoning_effort` (GLM-5.2 / 5.3: `low`,
  `high`; anything else is its default, Max) and vLLM's
  `chat_template_kwargs` (`reasoning_effort`, `enable_thinking` — GLM-5's
  `false` closes the think block in the prompt); ollama's `think` is
  `enable_thinking`. They render exactly as the model's template renders
  them.
* **Function calling.** `tools` (and the legacy `functions`), `tool_choice`
  (`auto`, `none`, `required`, or one function) and `parallel_tool_calls`;
  a `tool` message (legacy `function`) carries a result back, an assistant
  message its `tool_calls`. The tool list, the calls and the results are
  written the way the model's own template writes them — Qwen3.5 / 3.8's
  `<tool_call><function=…><parameter=…>` form byte for byte, the Hermes
  `<tool_call>{"name": …, "arguments": …}` form for any other template —
  and the reply's calls come back as `message.tool_calls` (streamed: one
  `delta.tool_calls` chunk, the call's text never sent as content) with
  `finish_reason` `tool_calls`. An XML parameter is a string when the
  tool's schema says so, else the JSON it reads as. `required` or a named
  function begins the reply with the call (unless the prompt leaves the
  model reasoning).
* **JSON output.** `response_format` `json_object` constrains every token
  to valid JSON (an object at the top), `json_schema` the same with the
  schema shown to the model (an object when its `type` is; the grammar
  enforces JSON, not the schema's types or required keys). The turn ends
  the moment the value is whole.
* `logprobs` + `top_logprobs` (0–20; the completions API's `logprobs`
  0–5, as `tokens` / `token_logprobs` / `top_logprobs` / `text_offset`),
  streamed with the tokens they cover (a token that completes a stop
  sequence, or belongs to a tool call, is not content and has no entry);
  `n` (1–16) choices; `presence_penalty`,
  `frequency_penalty` (−2…2) and `logit_bias` (token id → −100…100).
  These run under speculative decoding too: the drafts are verified
  against the adjusted distribution.
* **Images**, for a model with a vision projector (see *Images* below):
  an `image_url` content part whose URL is a `data:image/…;base64,` URL
  (OpenAI), and a message's `images` array of base64 strings (ollama).
  An `http(s)://` image URL is refused rather than fetched.
* What the server cannot do is refused with OpenAI's error shape rather
  than ignored: `best_of` other than `n`, audio content, an image for a
  model without a vision projector.
* `stop` (as `options.stop`) and `finish_reason` (as `done_reason`) work
  on ollama's routes too: both protocols run one generation loop.

A server started with a token (`nurllama start`) answers every data
route — `/api/*`, `/v1/*` and `/web/*` — only with
`Authorization: Bearer <token>`; an OpenAI client sends its `api_key`
exactly that way.

**Which names a server answers to.** An open server (no token) that
listens on this machine only (`127.0.0.1`, `localhost`, `::1`) answers
only a request made to it by such a name: its `Host` must be
`localhost`, an address of `127.0.0.0/8` or `[::1]`, with a port or
none; every other request is refused (403), whatever its route. A page
whose own name was made to point at `127.0.0.1` (DNS rebinding) is, to
the browser, its own site, so its `Origin` and `Host` agree; its `Host`
alone gives it away, and with no token nothing else is asked. A server
with a token answers any `Host` — the token is what is asked — so a TLS
reverse proxy in front of it can forward to the loopback listener with
the public name as `Host`. An open server the network reaches answers
any `Host` too, and adds no command MCP server (see below).

Behind a reverse proxy, give the server a token and have the proxy
forward the public `Host` as it came, port included (nginx:
`proxy_set_header Host $http_host;` — `$host` drops a non-default port). The page's own requests then carry an `Origin` that matches
that `Host` (`https://` and the public name), as the `/web/` guard
requires. Do not put an open server behind a proxy that rewrites `Host`
to `localhost`: the browser's `Origin` would no longer match it, and
every chat, setting and MCP change from the page would be refused.

## Serving a finetuned model

`--weights FILE` runs a model with its tensors taken from a safetensors
file — the GGUF still supplies the hyperparameters and the tokenizer,
which safetensors does not carry. This is how a `finetune --merged`
checkpoint runs and serves:

```sh
$ nurllama finetune qwen3-4b.gguf data.txt --merged qwen3-4b-tuned.st
$ nurllama run   qwen3-4b.gguf "test prompt" --weights qwen3-4b-tuned.st
$ nurllama serve qwen3-4b.gguf --weights qwen3-4b-tuned.st
```

The GGUF and the safetensors must be the **same architecture and
shape** — the usual pair is the base model's GGUF plus your merged
finetune of it. `--weights` alone selects nothing (it replaces the
tensors *of* a model), so `serve --weights` without a model is refused
with exactly that explanation. Under `serve`, every model the server
opens uses these weights — serve one model when using it.

## What it runs

**Architectures:** `llama`, `qwen2`, `qwen3`, `qwen35`, `qwen35moe`, `qwen4exp`, `nemochonk`, `muse-glimmer`, `dory2`, `gemma3`, `gemma4`, `phi3`, `llada2` and `glm-dsa`. Each model's own
metadata decides the details that actually change the output — get one
wrong and the model still runs while quietly producing nonsense, so
nurllama reads them from the file rather than guessing:

* **llama** — RMSNorm → GQA attention with rotary → SwiGLU, rotating
  adjacent pairs of each head (NORM).
* **qwen2** — adds Q/K/V biases and rotates the two halves of a head
  together (NEOX), with its own BPE pre-tokenizer variant.
* **qwen3** — NEOX like qwen2 but with the biases **gone**, `head_dim`
  stated outright (Qwen3-0.6B is 16 heads × 128 = 2048 against an
  `n_embd` of **1024**, so the attention projections do not land back on
  `n_embd`), and Q and K RMSNormed *per head* before the rotation. All
  four are silent when wrong — the model runs either way — so they are
  checked against an independent numpy implementation reading the same
  GGUF (`tests/qwen3_ref.py`): identical argmax and top-5, a max logit
  delta of 5.1e-5 against a span of 31.6, and a 20-token greedy
  continuation that is text-identical. Training carries the same shape:
  the LoRA tape applies the per-head norm, `--merged` writes the
  `q_norm`/`k_norm` weights, and the wiring oracle (tape top-1 ==
  engine top-1) closes the chain numpy → engine → tape.
* **gemma3** — a different shape throughout: the embedding row is scaled
  by `sqrt(n_embd)`, `head_dim` is stated outright rather than being
  `n_embd / n_head` (gemma3-270m: 640/4 = 160, but head_dim is **256**),
  Q and K are RMSNormed *per head* before the rotation, every block norms
  its own output before the residual add, the FFN gate is GeGLU, and five
  of every six layers attend only within a **512-token sliding window**
  — those layers using their own, smaller RoPE base.

* **gemma4**: Gemma 4 26B-A4B and its finetunes. It is gemma3's frame
  with its layers made unlike each other:
  - **Two kinds of attention layer.** A sliding layer and a full layer
    each have their own head width (256 / 512 on 26B-A4B), KV head count
    (`head_count_kv` is per layer), RoPE base and rotary span. A full
    layer rotates a quarter of its head, the "proportional" RoPE that
    llama.cpp stores as `rope_freqs`. A full layer has no `attn_v`: its V
    is its raw K. Every V goes through a weightless RMS norm, and the
    attention scale is 1.
  - **A dense MLP and a MoE side by side** in every layer, each with its
    own norms, summed. The router reads the normed residual times its own
    scale vector over √n_embd, picks the top k of a softmax, renormalises,
    and weights each expert by a per-expert scale. The experts' gate and
    up weights are one fused stack, run as two views of it. Each layer
    scales its output by a learnt scalar, and the logits are soft-capped
    at 30.
  - Its tokenizer merges raw UTF-8 characters by rank, with `<0xNN>` byte
    fallback. Its chat dialect is `<|turn>role … <turn|>`, and it reasons
    in a thought channel, `<|channel>thought … <channel|>`. The channel
    comes back as `reasoning_content` / `thinking` the way `<think>` does
    elsewhere, and the generation prompt closes it empty unless thinking
    is asked for (`enable_thinking`, ollama's `think`).

  Checked against HF transformers' own `Gemma4ForCausalLM` on a tiny
  random MoE checkpoint converted by llama.cpp (`tests/gemma4_test.sh`).
  The logits are within 6e-5 of a span of 14.5 with the same top 5, and
  greedy text is identical, for prompts inside the sliding window, past
  it, and past a prefill chunk, on the CPU backend and on CUDA. At q8_0
  it is checked against the weights as q8_0 stores them. The tokenizer
  gives llama.cpp's and HF's ids, and 13 conversations render
  byte-identical to `apply_chat_template`. E2B / E4B (per-layer
  embeddings, shared KV layers) are refused at load, with that reason.

* **phi3** — the llama shape, but Q/K/V arrive as **one** tensor
  (`attn_qkv`) and the FFN gate and up as one (`ffn_up`). Nothing is
  split apart: a weight here is a device pointer plus a row count, so the
  parts are row *ranges* inside the uploaded tensor — and every range
  lands on a block boundary, because a row is a whole number of
  quantisation blocks.

* **qwen35** — Qwen3.5 and Qwen3.8 (`model_type qwen3_5`), a **hybrid**.
  Three layers of every four are **Gated DeltaNet** — linear attention
  whose memory is a recurrent state, not a KV cache: a causal
  convolution over the last four inputs, q and k L2-normalised, and per
  value head a dk×dv state that decays by `exp(A·softplus(α + dt))` and
  takes the delta rule `S += k ⊗ β(v − Sᵀk)`; its output is RMSNormed per
  head and gated by `silu(z)`. The fourth layer is full attention whose
  query projection also carries an **output gate** (`out · σ(gate)`),
  with per-head Q/K norms and NEOX rotary on only the first quarter of a
  256-wide head. The states hold every position seen so far, so a
  sequence starts at position 0 or continues where it stopped; only the
  full-attention layers keep a KV cache (a quarter of the layers). The
  file's multi-token-prediction block is not run. The tokenizer is
  qwen2's split with combining marks in the word class (`qwen35`), and a
  chat template that thinks only when asked gets the empty
  `<think></think>` its own generation prompt adds by default. The dense
  models: Qwen3.5-0.8B…27B, Qwen3.8-27B; the MoE ones are `qwen35moe`.

* **qwen35moe** — Qwen3.5/3.6-35B-A3B and the larger MoE models of the
  family (`model_type qwen3_5_moe`) and their finetunes: qwen35's hybrid,
  every layer's FFN a **MoE** — a softmax router picks 8 of 256 experts,
  their weights renormalised to sum to one, beside a shared expert scaled
  by `σ` of its own gate (fused `gate_up` expert stacks or separate ones).
  The file's MTP block is a full-attention layer with that MoE, and
  drafts one token a step. Tokenizer, chat template and vision projector
  are qwen35's. Qwen3.6-35B-A3B at Q6_K (28.5 GB) does not fit an RTX
  4090: its routed experts go through the expert cache (below), 8400 of
  10240 resident under `--ctx max`, and over HTTP it answers a 2000-token
  prompt at ~140 tok/s, ~180 with the MTP drafts (0.9 kept a step), the
  first token after 2.4 s. It gives llama.cpp's greedy text and top-5 on the
  same file; a split over a second card does not help (a split keeps each
  device's experts whole, and the GTX 970 beside it holds too few).

* **qwen4exp** — Qwen4 (Qwen4-35B-A3B and its finetunes, `model_type
  qwen4_exp`): qwen35's hybrid of Gated DeltaNet and gated full
  attention, carried by **hyper-connections** and three new pieces.
  - The residual is four streams (`hc`). Before each mixer a grouped
    RMSNorm over the streams feeds a low-rank down-projection whose
    `silu` mixes them into the mixer's input; an up-projection gates the
    mix by stream (`σ`); the mixer's output goes back into each stream
    scaled by `2σ` of its injection. The output's own mixer stands in for
    the final norm.
  - The full-attention layers are **Qwen Sparse Attention**: an indexer
    keeps a pooled key a block of four positions; past its budget a position
    attends only the blocks the indexer ranks highest, plus its own tail.
  - The FFN is a softmax-routed MoE (256 experts, 8 a token, renormalised)
    with a sigmoid-gated shared expert.
  - Layer 1 adds **per-layer embeddings**: an n-gram hash of the recent
    tokens picks rows of a table (14 GB at Q4_K_M, 21 GB at Q8_0) that stays
    in the file: a thread reads a prompt's rows ahead of it, page by page,
    and a reply's from the moment a token is known, while layer 0 runs; the
    device dequantises them. They gate a value into every stream,
    and a dilated convolution over the recent history adds local context.
  The tokenizer split is Qwen3.5's. On an RTX 4090 with the last layer on
  a GTX 970 (the Q4_K_M needs both cards' memory) it prefills at ~2370
  tok/s and decodes at ~130 tok/s, ~170 with the drafts of its
  multi-token-prediction block (`mtp-*.gguf`, a file of its own: see
  *Drafts* below); llama.cpp on the 4090 alone, four layers' experts on
  the CPU, measured 47–77 tok/s decode and ~1400 prefill.

* **nemochonk** — Mistral's NemoChonk (NemoChonk-Nano-95B-A7B and its
  finetunes), a hybrid whose experts come in a 4-bit floating-point type.
  - The residual is three streams with constant weights: a block reads one
    weighted sum of them, RMSNormed, and writes back through a small
    mixing matrix (the output reads them the same way).
  - Most layers mix tokens by a **Gated DeltaProduct**: qwen35's Gated
    DeltaNet with three key/value pairs a position instead of one, applied
    to the recurrent state in turn. One kernel pass does all three.
  - The others are **multi-query attention** without a rotary, each
    position attending the 2048 keys GLM-5's kind of lightning indexer ranks
    highest: a position of context takes 12 KB over the whole model, 6 KB
    with `q4` KV rows.
  - The MoE (512 experts, 10 a token, sigmoid-routed) works in a **latent**
    space a quarter of the residual's width, its activation a squared,
    softly clamped ReLU without a gate. The router reads the streams *before*
    the layer's token mixer, the shared expert after it.
  - The published files hold the experts as **MXFP4** (GGUF type 39: an
    exponent for 32 four-bit floats, decoded inside the matvec); 48 GB of
    them stream through the expert cache (below), and the full 1 048 576
    positions fit a 24 GB card beside it.
  Its MTP block, `mtp-*.gguf`, drafts as Qwen4's does (*Drafts* below), and
  its chat is Mistral's reasoning dialect, tools and effort included. It
  reads images through its Pixtral projector (*Images* below).

* **muse-glimmer** — Muse Glimmer 1.5 30B and its finetunes, a dense model
  in llama's frame with these differences:
  - The token row is RMSNormed, without a weight, before the first layer;
    each layer also norms its attention's and its FFN's output (eps 1e-8)
    before adding it.
  - Q and K are RMSNormed per head, and a full matrix off the attention's
    input gates its output (`out · σ(gate)`) before the output projection.
  - Three layers of four attend a 2048-token **sliding window** and rotate
    adjacent pairs (NORM). The fourth attends everything and does **not
    rotate at all**.
  - Two KV heads of 128 serve 32 query heads: a position of context takes
    1 KB a layer at f16, and a sliding layer keeps its last 4608 only, so
    64 000 positions are 1 GB over the whole model.
  - The logits are scaled, then soft-capped.
  The Q8 file is 35 GB; on a 24 GB card part of it streams from RAM (*A
  dense model larger than the device* below). Its chat addresses every
  message (`to=self` is its reasoning, `to=commentary` what it says between
  calls, `to=user` the answer, a function's name a call), which the APIs
  give as `reasoning_content`, `content` and `tool_calls`; `reasoning_effort`
  is `low`, `medium`, `high` or `xhigh` (the default). Checked against
  llama.cpp on the real file: the same token ids and the same 80 tokens of
  greedy text.

* **dory2** — NVIDIA's Nemotron Labs Dory 2.0, a **looped** hybrid. From its
  GGUF or its bf16 checkpoint directory.
  - Of its 52 layers the middle 24 run one to four times a token, on the same
    weights. Every loop has recurrent states and KV rows of its own, starts
    from the last one's result and the first 14 layers' output, and is told
    which of how many it is: a scale, a shift, a gate and a low-rank adapter
    a layer, worked out for every number of loops as the model loads.
  - More loops are better answers for more time: at one, two and four an
    RTX 4090 reads a prompt of 2048 tokens at 6900, 4800 and 2990 tokens a
    second, and a step alone gives 139, 99 and 62. `NURLLAMA_LOOPS=N` loads it
    for at most N and makes N the default (by default the file's own, 4); a
    request chooses fewer with `num_loops`, in ollama's `options`, or in
    `vllm_xargs` as the model's page has it.
  - Its layers are a recurrent mixer (NemoChonk's delta rules, with one key
    head for twelve value heads), attention without a rotary, or a ReLU² FFN.
  - At three loops and more it drafts for itself (*Drafts* below).
  - It runs on one device. A position of the context takes 60 KB at four loops
    and f16 rows, and 16 KB more for the drafts.
  Its chat is the Nemotron models' own (ChatML with the tools as XML, and the
  reasoning kept only after the last question); `reasoning_effort` `medium` or
  less asks for shorter reasoning, `none` for none. Checked against llama.cpp's
  f32 logits on the real model, 1e-4 of their span apart, at one and four loops.

* **llada2** — LLaDA2.x, a **diffusion** MoE, and a different *decode*,
  not just a different shape. Attention is bidirectional; generation
  fills a template of mask tokens one block window at a time, committing
  every position whose confidence clears a threshold in parallel and
  *revising* already-committed tokens the model changes its mind about
  (the LLaDA2.1 editing step). Layers 1+ route each position through 8
  of 256 small experts — an fp32 sigmoid router with a selection-only
  bias and group-limited top-k — plus one always-on shared expert; the
  256 experts live fused in one 3D tensor per projection and are
  evaluated as row ranges, still quantised, the phi3 trick at scale.
  Completed blocks freeze their K/V into the cache, so a denoise step
  costs O(window) where the reference implementation recomputes the
  whole prefix. `nurllama convert` turns the HF checkpoint into the
  GGUF (llama.cpp's `llada2` conventions); `run`/`chat`/the API detect
  the diffusion decode from the model's own metadata
  (`--block`, `--threshold`, `--edit-threshold`, `--post-steps`).

* **glm-dsa** — GLM-5.x (`model_type glm_moe_dsa`), in llama.cpp's GGUF
  layout. Three things set it apart, every one of them silent when wrong:
  - **MLA attention.** The query comes through a low-rank `q_a` → norm →
    `q_b`; K and V both come out of ONE compressed latent per position
    (`kv_a` → norm), with a single shared rotary key beside it. nurllama
    runs it in the *absorbed* form: each head's query is taken into the
    latent space through that head's `k_b`, so every head attends the same
    cache row `[latent | rope]` (multi-query attention) and the head's
    output comes back through its `v_b`. The cache holds that one row —
    576 floats a position for GLM-5 — not per-head keys and values.
  - **DeepSeek sparse attention.** A lightning indexer (its own small
    query and LayerNormed key, ReLU scores weighted per indexer head)
    picks the `index_topk` keys each position attends; a "shared" layer
    attends the selection its last "full" layer made. Up to `index_topk`
    keys that is every key — the selection only starts to cut beyond it.
  - **MoE** — the sigmoid router with a selection-only bias of llada2,
    weights normalised and scaled, plus a shared expert, after
    `leading_dense_block_count` dense layers.

  Checked against HF transformers' own `GlmMoeDsaForCausalLM` on a tiny
  random checkpoint converted by llama.cpp (`tests/glm_dsa_test.sh`): same
  argmax and top-5 with a logit delta near 1e-5 of the span, and
  text-identical greedy continuations, for prompts inside and past the
  indexer's top-k and across a prefill chunk; the GLM tokenizer (`glm4` /
  `glm5`: digits in threes, whole-piece pre-tokens kept) gives HF's ids.

A chat template writes its turn markers (`<start_of_turn>`,
`<|im_start|>`, …) into the prompt as *text*; nurllama emits each as its
own token id, as llama.cpp does. Tokenised as ordinary text they shred
into a dozen pieces and the model answers a question you did not ask.

**Quantisations:** F32, F16, BF16, Q4_0, Q4_1, Q5_0, Q5_1, Q8_0 and the
K-quants **Q4_K / Q5_K / Q6_K** (the `Q4_K_M` files people actually
download) — and **EXL3**, exllamav3's trellis quantisation, as a weight
type the matvec runs directly (`src/exl3.nu`, kernels.nu "EXL3"): each
16×16 tile a ring of 1–8 (or 1.5 / 2.5 / 3.5) bits a weight whose 16-bit
windows index a procedural codebook (3INST, MCG or MUL1, decoded through
a table computed exactly as the CUDA kernels round), between two
128-block Hadamard rotations and sign vectors. The weight is never
expanded: x is rotated, multiplied with the decoded trellis and rotated
back, and widths exllamav3 padded to the 128-block (GLM's 576-wide
kv_a_proj, stored as 640) are zero-extended and trimmed.
`tests/exl3_test.sh` holds it against exllamav3's own reference
(`tests/testlib/trellis.py`): every codebook at 1–8 and 2.5 bits and at
GLM-5.3's shapes decodes to the reference's weight **bit for bit** and
multiplies to its float64 x·W within 1e-6 relative, on CUDA and on the
CPU backend — and so does a real tensor of fiore-lab's GLM-5.3 EXL3
checkpoint, fetched by range request.

Weights stay **quantised on the device**: the matvec kernels decode
GGUF blocks inside the matmul, so a Q4_K_M model needs about a third of
the memory its f32 expansion would — 189 MiB instead of 603 MiB for
SmolLM-135M — and the memory-bound matmul reads proportionally fewer
bytes. The embedding table is never expanded either: each step
dequantises just the token's row, straight out of the mmapped file.

The prompt is processed in **batched chunks** — the matmuls and the
attention run over 64 positions at once — so a long prompt does not
crawl: a 301-token prompt reaches its first generated token in 1.2 s
instead of 7.2 s.

On CUDA the matvecs give one **warp** per output row — the warp walks the
row's quantised blocks together and the 32 lanes split each block, so
every load is a contiguous span, and a shuffle reduction folds the lane
partials. Attention runs in two parallel passes instead of one thread per
head. Together: **249 tok/s for Qwen2.5-0.5B Q4_K_M on an RTX 4090**, up
from 62.

Every kernel is a [gpukit](../gpukit) **checked kernel**: it reaches its
buffers only through bounds-checked loads and stores, so nurllama holds no
pointer and has no `unsafe` code. The weights are byte buffers read with
16- and 32-bit word loads, and a block or a row is a window checked once,
so the checks inside a loop fold away. The outputs are bit-identical to
the raw CUDA-C kernels they replaced, and decode is faster: Qwen3-14B
Q4_K_M 56.7 → 50.7 ms a token, Qwen3-0.6B Q8_0 3.81 → 3.63 ms. A
forward pass is recorded once per call shape and replayed with the new
position.

**No GPU?** `NURL_GPU=cpu` runs the portable kernels on the host through
OpenMP and produces byte-identical output — the CUDA-only variants are a
dispatch choice, never a behaviour change.

### A MoE larger than the device: experts streamed from the file

A Mixture of Experts uses a few of its experts a token — GLM-5.3 8 of 256
in each of 75 layers — so most of a 755B model is idle at any moment.
When the routed experts do not fit the device beside everything else,
nurllama does not refuse the model: it keeps as many of them on the device
as fit — the **expert cache**, least recently used out first — and loads
the ones a layer's router picks from the file when they are not there
(`src/experts.nu`). The attention, the shared experts and every other
weight stay resident.

On CUDA a **second level in RAM** sits between the device and the file:
page-locked memory the device copies to and from beside its kernels. An
expert the device gives up is kept there, so its next use costs a copy over
the bus and not a read of the disk — where RAM has room for the experts the
device does not hold, the disk is read once an expert. (The page cache
alone keeps the opposite: what was read last, which is what the device
holds.) It takes what it can use of the memory the machine has available,
leaves an eighth of the machine's (at least 2 GiB) to everything else,
looks again at every prompt and gives memory back when other programs need
it. `NURLLAMA_EXPERT_RAM` bounds it in MiB; 0 turns it off. On the CPU
backend, and for EXL3 experts, the page cache is the second level.

The file is read through its mapping when RAM could hold all the routed
experts, and past the page cache when it could not (GGUF q8_0 on CUDA): a
page kept would only push out another, and the disk writes straight into the
memory the device copies from. The buffers for it are given back when the
machine runs short of memory, after the second level's, and the file is then
read through its mapping. `NURLLAMA_EXPERT_DIRECT=1` or `0` decides it
instead; with `1` the buffers stay whatever the memory.

A slot holds an expert exactly as the all-resident stack holds it
(NemoChonk's down projections excepted: below), and the same kernels run
over the slots — only the expert table changes, expert → slot — so the **logits are those of the all-resident run, byte
for byte**, with any number of slots: a prefill chunk whose experts are
more than the slots runs them in rounds. Every way experts are stored
streams: a GGUF's stacks (f32, q8_0 and mxfp4 through the batched expert matvec,
the other types one matvec per position and expert, a type without a
device kernel as f32), a checkpoint's per-expert or fused tensors, and
**EXL3** tensor groups — whole, or cut by whole tiles into tensor-parallel
shares as fiore-lab's GLM-5.3 banks are (`…gate_proj.rank0.trellis` …;
joined back, they are the matrix exllamav3 quantised). A bank kept in a
directory of its own joins its checkpoint with `--weights`:

```sh
$ hub dir fiore-lab/GLM-5.3-EXL3-Base             # attention, shared experts, embeddings
$ hub dir fiore-lab/GLM-5.3-EXL3-Experts-3bit     # the routed experts, 3 bits
$ nurllama run <Base directory> "…" --weights <Experts directory>
```

Two things keep a streamed model fast. A **decode step replays as CUDA
graphs**: each layer's router and the mapping of its picks to the slots
run on the device, and between the graphs the host only sees to the experts
that are in no slot. The two talk through page-locked memory that both read
and write — the expert → slot table, a layer's picks, their slots — so no
copy stands between them, and the device is never drained for an answer.
NemoChonk's router reads what is there before the layer's token mixer: it
runs first, and the missing experts load while the device does the mixer and
the shared expert. What the step then waits for is their up projections
alone: a ReLU² leaves 85 % of an expert's hidden units at zero, and the few
columns of its down projection that the others need are read over the bus,
from the copy in RAM, until the projection comes to its slot in a turn that
has nothing else to load. On a CUDA device with tensor cores these
projections lie by columns, the same bytes in another order and the same sums
(`src/downkern.nu`). And a prompt longer than a prefill chunk goes
**layer-major**: every chunk through a layer before the next layer, the
chunks' residuals kept on the device in between, so each layer's experts
load once for the whole prompt rather than once a chunk (experts with a
copy in RAM make way first, then a layer that has run gives up its
least-used ones and keeps its share for the decode after); the result is the
chunk-by-chunk prefill's, byte for byte, which `NURLLAMA_LAYER_MAJOR=0` runs
instead. Where the file is read past the page cache, a layer's missing
experts go through a queue: the next batches are read while one is on its way
to the device. NemoChonk's router reads the residual as it is before the
layer's mixer, so there the picks of every chunk are known when the layer
starts: its missing experts get their slots at once and come in the order the
chunks need them — the disk read, the copies up and the copies out all under
way together — while the mixers of up to 32 chunks run, which need none of
them (`NURLLAMA_EXPERT_WINDOW`: another number); then a chunk's experts wait
for their own weights only. NemoChonk-Nano-95B, 39 % of its experts on that
card, reads a 2000-token prompt in 2.4 s, 16 000 tokens in 6 s and 64 000 in
20 s: the experts of up to eight chunks run together, so that decoding one
serves all their positions that picked it. Qwen4's router reads what the
layer's mixer leaves: there the mixers and routers of a window's chunks run
first, then the window's experts load, and run for eight chunks at a time.
The bus does not wait for that router: what the prompts so far picked says
which experts a window will most likely want, and those of them that have a
copy in RAM are on their way before its mixers start.
On an RTX 4090 with 31 GB of RAM, Qwen4-35B-A3B Q8_0 — 40 GB, half its
experts on the device — answers prompts it has not seen like this over HTTP,
once warm:

| prompt | time to first token | decode, tok/s | … with drafts |
|---|---|---|---|
| 2000 tokens | 1.5 s | 88 | 106 |
| 16 000 | 3.5 s | 92 | 115 |
| 64 000 | 13 s | 91 | 117 |
| 256 000 | 71 s | 74 | |
| 989 000 | 342 s | 38 | |
| follow-up question, short | 0.4 s | 91 | |

`nurllama bench`, whose tokens repeat, reads 3300 tok/s of prefill at 2048
tokens and 91 of decode.

The cache takes what is free once the rest is up (less a margin) — the
context included: under `--ctx max` (`"ctx": -1` in `nurllama start`'s
config) on one device, with no cache size set by
`NURLLAMA_EXPERT_CACHE` or `NURLLAMA_EXPERT_SLOTS`, a model whose
experts, whole, would leave less than 4096 positions gets a **context
that grows**: on CUDA (f16 or quantised KV rows) its window is the
model's own — Qwen4-35B-A3B's 1 048 576 positions — its buffers holding
the first 4096 at first, and the cache gets the rest; a longer sequence
doubles them, made anew with their rows copied in. The expert cache **lends
its slots**: a growth takes as many from one end as the new buffers need,
their experts copied to RAM first where it has room, and the rest of the
cache stays as it was; a prompt takes slots from the other end for its
chunks' residuals, and they come back when it is over (a prompt grows the
context before its prefill, with room for 2048 positions of reply). So the
large window costs nothing until it is used: a short conversation has no
fewer experts on the device than under a small `--ctx`. Elsewhere the
context is reserved first, 32768 positions (or the model's own, if
smaller), and the cache gets the rest; where that leaves too few slots,
the context gives, down to 4096, and below that the load is refused.
`nurllama serve` logs the split, for example `context 32768, experts
7375/10240 on the device` for a 35B-A3B Q6_K on a 24 GB card. A cache
size set by hand keeps it: the context is then what is left beside it.
`NURLLAMA_EXPERT_CACHE` (MiB) or `NURLLAMA_EXPERT_SLOTS` (experts) sets it,
and `NURLLAMA_VERBOSE=1` / `NURLLAMA_PROF=1` report it — slots, loads,
hits, the loads that came from RAM, the experts copied back there and the
down projections used from there, and the bytes and time read; the server's log says so for each request.
`tests/expert_stream_test.sh` holds every form to its all-resident run at 8,
3 and 1 slots, with the level in RAM and without, read either way, on CUDA
and on the CPU backend, and the EXL3 experts to transformers.

### A dense model larger than the device

A dense model that fits neither the best GPU nor all of them together runs
on the best one all the same (`src/wstream.nu`): some of its FFN matrices
stay in page-locked RAM, in the layout the kernels read, and each is copied
to the device for the launches that read it. A step reads every matrix in
the same order, so which ones stay on the device does not change how much is
copied: as many as fit stay there for good, and the others, spread evenly
over the layers, pass through two slots (three, where all three matrices of a
layer do). The next one is on its way while
the layers between run, past the end of a step too, so the bus never waits,
and the host only when it is two matrices ahead of it. A prompt goes through a layer with up to 4096 positions before
the next layer, so its matrices cross the bus once for all of them.

bf16 matrices of a dense model, and f16 ones whose values came from bf16, as
those of most published quantisations do, are packed on their way to the device
(`src/pbf.nu`): 12¼ bits a value for 16, and every value the same to the bit. That
is about a quarter less memory, and as much less to stream
(`tests/pbf_test.sh`; `NURLLAMA_PACK=0` leaves them as they are).

The bus sets the speed of a reply: a step takes the streamed bytes over the
bus's rate, about 80 ms a GB on PCIe 3.0 x16. A smaller `--ctx`, or `q8` KV
rows, leaves room for more matrices. `nurllama` says at the load how many
stream. The CPU takes a part of that way: while a q8_0 matrix's first rows
cross the bus, it multiplies the last ones where they lie, in RAM
(`src/wscpu.nu`), for up to 16 positions at a time. How many is measured at
the load, in sixteenths of a matrix, so that both end together: 5 on an
i7-5930K whose RAM reads 19.8 GB/s, where a step of Muse Glimmer's takes 0.51 s
instead of 0.64, and one that verifies a block of drafts 0.68 instead of 0.73.
The CPU's rows are rounded otherwise than the device's, as those of
different kernels are, so where two tokens are as good as equal the text may
part from that of another share. With `NURLLAMA_STREAM_CPU=0` the CPU takes no
rows, and the results are the resident model's to the bit
(`tests/muse_test.sh`). `NURLLAMA_STREAM=MiB` streams at least so much, to
leave memory for something else; a model whose FFN matrices do not come to
that streams none, and says so. CUDA, one device, and weights from a GGUF
file: a list of several `--gpus` splits, and a checkpoint directory's or
`--weights`' tensors stay on the device.

### Several GPUs: one model across devices

A model that does not fit on the best GPU runs across several: its layers
divide between the devices, each holding its own layers' weights, KV cache
and recurrent states, and the residual moves on at each boundary — a peer
copy of `n_embd` floats a position, ordered after the earlier device's work
and before the next one's, so a boundary costs no host sync. The first
device keeps the token embeddings, the output and the MTP block; the
residual comes back to it for the output projection, the largest matvec of
a step. Every device records its own CUDA graph for a decode step.

```sh
$ nurllama run model.gguf "…"                        # auto: split only when it does not fit
$ nurllama --gpus 0,1 run model.gguf "…"             # these devices, split by free memory
$ nurllama --gpus 0,1 --split 3,1 run model.gguf "…" # three quarters of the layers on 0
$ nurllama --gpus 1 run model.gguf "…"               # device 1 alone
```

`--gpus` / `--split` take the same values as `NURLLAMA_GPUS` /
`NURLLAMA_SPLIT` and the `gpus` / `split` keys of `nurllama start`'s config;
`NURLLAMA_VERBOSE=1` prints which layers went where. The devices may be of
different generations — an RTX 4090 beside a GTX 970 works. A device
without tensor cores (before sm_80) runs a prefill chunk through SIMT GEMMs
(f32 FMAs) and its few-position products through the plain matvecs, never
the tensor-core kernels' emulated MMAs; it is still the slower card
(Qwen3.8-27B with 8 of its 64 layers on the 970 decodes at 19 tok/s against
42 on the 4090 alone), so a split pays when the model would not load at
all. A device named twice splits on itself: the same arithmetic as
unsplit, boundaries and all, which is how `tests/split_test.sh` holds a
split to the unsplit model bit for bit. The routed experts of a split MoE
stay whole on their layers' devices (the expert cache streams through one).

### Drafts: a DFlash model beside it

A `dflash-*.gguf` in the model's repository (Muse Glimmer has one) drafts for
it (`src/dflash.nu`): a small model that reads five of the main model's hidden
states a position and proposes 15 tokens at once, which the main model
verifies in one step. It is found as an MTP file is, and `--mtp FILE` / `off`
and `NURLLAMA_DRAFT=N` work on it as below. It goes on a second GPU when one
has the memory (3 GB for Muse Glimmer's), even one that is no use for the
model itself: a GTX 970 drafts a block in 0.12 s. Without one it shares the
model's device, unless that alone would keep the model from fitting.

Where the bus sets the speed, a step that verifies 16 tokens costs what a step
of one does. How many drafts are kept depends on the text: on an RTX 4090 and
a GTX 970, about 1.4 a step for a list of facts and 6.8 for a Python function,
as many as in llama.cpp. The text is the model's own either way.

### Drafts: the model's own multi-token-prediction block, or its own loops

Qwen3.5/3.6/3.8, Qwen4 and NemoChonk carry a multi-token-prediction (MTP) block: one more
layer that reads the trunk's last hidden state and the next token and
predicts the token after it. `run`, `chat`, `spec` and the server decode
speculatively with it: each step the block drafts, the model verifies the
drafts in one batch, and the rejection rule of speculative sampling keeps
the model's own distribution — greedy text is the plain decode's byte for
byte. A Qwen3.5 GGUF holds the block itself, and so do some of Qwen4's;
other Qwen4 repositories and NemoChonk's ship it as a file of its own,
`mtp-<model>-<quant>.gguf`. nurllama loads the file named by `--mtp FILE`
(or the `mtp` key of `nurllama start`'s config), else the block inside the
model's file, else the file pulled with a store name (recorded in its
manifest), else one beside a local model file, else one hub has cached
from the model's repository and revision — of the files that fit the
model, Q8_0 first, then BF16, F16, F32. Fetching such a GGUF that has no
block inside, by its hub ref or with `nurllama pull hf.co/…`, fetches its
MTP file too. The file's own output and token tables equal the model's up
to rounding and are not loaded.

The block takes 1.2 GB of device memory (~1.9 GB at Q8_0) beside the model
and its context. Under `--ctx max` the context takes that room (the block
would cost ~80k positions of Qwen4's, or push layers to a slower device of
a split), so the block is left off: give an explicit `--ctx N` to draft
with it. A model whose routed experts are streamed drafts under `--ctx
max` too, the expert cache giving the room — when at least half of the
experts fit the device. With fewer, a draft's own experts cost more loads
than the draft saves (NemoChonk-Nano-95B on a 24 GB card, 35 % of its experts
resident: 47 tok/s with drafts, 62 without), and a block that was only found
is left off; one named by `--mtp FILE` or the config, or asked for with
`--draft` or `NURLLAMA_DRAFT`, is used all the same. `--mtp off` (or `NURLLAMA_MTP=0`) runs
without the block.

**A looped model** (dory2) needs no block: the model at one loop guesses what
it says at three or four, right for 97 of 100 tokens in code and 82 in a story.
The guesses come from a second chain through the same weights, with states of
its own, which has to read the prompt first; it does so once the reply has gone
on for a while (24 tokens, and one for every 32 of the prompt), so the first
token and short replies never wait for it. How many drafts a step makes follows
from how many were right of late, and a reply they do not help goes on without
them. On an RTX 4090 a reply at four loops comes at 75 to 92 tokens a second
for 63, the same text. At two loops a draft costs two thirds of a step, and
none are made. `--mtp off` or `NURLLAMA_MTP=0` turns them off and saves their
memory.

Drafting runs on CUDA only: its verification keeps every drafted
position's DeltaNet states, which only the CUDA kernels do. On the CPU
backend (`NURL_GPU=cpu`, or a machine without a CUDA device) the block is
not loaded — `run`, `chat` and the server decode one token a step, and
`spec` says the model has no MTP block.

A step drafts `NURLLAMA_DRAFT` tokens (`--draft N` for `run` and `spec`;
0 is off). The default is 3 for a dense block and 1 for a MoE one: a
verification batch of Qwen4-35B-A3B reads every position's own experts,
so 4 positions cost ~2.1 single steps, and on an RTX 4090 one draft a step
(~0.85 of them kept, greedy) gives ~170 tok/s against ~130 without, where
three give no gain. With its experts streamed (Q8_0 on that card alone) a
draft a step gives 99 tok/s against 82 after a 2000-token prompt and 91
against 76 after a 64 000-token one, in a less even flow: the slowest
hundredth of the tokens takes 35 ms instead of 23.

### Images: a vision projector beside the model

Qwen3.5, Qwen4 and NemoChonk read images through a vision tower that ships
as a separate GGUF, the model's `mmproj-*.gguf`: a Qwen3-VL merger tower
(`clip.projector_type` `qwen3vl_merger`) or NemoChonk's Pixtral
(`pixtral`). The server loads it with the model when it finds one:
`NURLLAMA_MMPROJ` (a file, or `off`), else an `mmproj*.gguf` beside a local
model file, else one cached by hub from the same repository and revision as
the model (`hub file org/repo/mmproj-….gguf` fetches it). Of several, BF16 is taken first,
then F16, F32 and the rest. The log names the projector and the device
it went to.

**Qwen's tower** runs on a CUDA device that the model does not use when one
has room, and it is loaded before the model there. A model that spreads
across devices then sees what is left. Otherwise the tower runs on the
model's own device, and its memory comes off the context sized to the
device. An image is resized as Qwen-VL's own processor resizes it, to at
most 1024 tokens (`NURLLAMA_IMAGE_TOKENS`, 8 to 16384) and at least 8.
Its tokens take M-RoPE positions in the language model as llama.cpp
gives them.

**NemoChonk's tower** is 3.3 GB and holds 5 MB of the device between images.
While it reads one, its blocks go through two slots of the model's device, one
read from the disk while another goes up and a third runs; the memory for
that — 0.7 GB for a 1595-token image — is lent by the expert cache and given
back, so the experts the text uses keep their room. (A model whose experts
all fit the device leaves the room free instead; where memory is short all the
same, the image is read smaller.) An image is resized as
Mistral's own processor resizes it: its longer side at most 1540 pixels, up
to 3025 tokens, or `NURLLAMA_IMAGE_TOKENS`. A 1849 × 959 screenshot, 1595
tokens, is read in 1.8 s on an RTX 4090 with the file in memory, 2.1 s from
an NVMe disk beside the running model.

The last 16 images read are kept, so a conversation that sends its earlier
images again with every turn does not run them through the tower again, and its cached prefix stays valid across them.
`nurllama vision-embed MMPROJ IMAGE OUT.f32` writes an image's token rows,
which is what `tests/vision_test.sh` compares with HF transformers.

## Against llama.cpp, ollama and vLLM

Qwen4-35B-A3B Q8_0 (nokeepai/Qwen4-35B-A3B-Unbound-GGUF, 60 GB in two
files) on one RTX 4090 (24 GB) with 31 GB of RAM and an i7-5930K; nurllama
measured 2026-12-22, the others 2026-12-18. The model is larger than the
device: nurllama streams its routed experts through the expert cache.

| engine | context | pp2048 tok/s | tg128 tok/s | peak RSS |
|---|---|---|---|---|
| nurllama 0.45.4 (`--ctx max`) | 1 048 576 | 3180–3380 | 90–94 | ~17 GB |
| nurllama 0.45.4 | 2184 | 2420–2460 | 88–93 | ~19 GB |
| nurllama 0.45.4, no RAM level (`NURLLAMA_EXPERT_RAM=0`) | 1 048 576 | 1790–1880 | 88–93 | 0.9 GB |
| llama.cpp (master, `-ncmoe 20 -ub 2048`, its best) | 2048 | 466–621 | 26–30 | 13–19 GB |
| ollama 0.40.23 | 2048 | 118–273 | 24–27 | 20.2 GB (with its llama-server) |
| vLLM 0.36 nightly | — | does not run | — | — |

vLLM runs no GGUF of this architecture and its releases no Qwen4 MoE; its
nightly does, from safetensors, but neither checkpoint that could fit
loaded on this machine: NVFP4 (47 GB) with 26 GB of CPU offload took the
whole machine's memory, and AWQ W4A16 (36 GB) with 14–16 GB of offload was
killed for memory inside a 24 GB and then a 27 GB cgroup while it built the
per-layer embedding tables in host memory. nurllama runs the larger Q8_0
file. Nearly all the memory it takes is the experts' level in RAM, sized to
what the machine has to spare. Every prompt looks at that again, and gives
memory back when other programs have come to need it; an idle server keeps
what it has.
The bench decodes the same tokens over, so its decode column does not show
what that level is for: on text the server has not seen, an expert comes
from RAM instead of the disk, which doubled decode when it came (0.44.0).

## Configuration

| | |
|---|---|
| `NURLLAMA_HOME` | store location (default `~/.nurllama`) |
| `--ctx N` | context length (default 4096, or the model's own if smaller) |
| `NURL_GPU=cpu` | run on the CPU backend |
| `--gpus LIST` | the CUDA devices to use: `auto` (default), one number, or a list to split across (`NURLLAMA_GPUS`) |
| `--split W,W` | how the layers divide across `--gpus`, one share a device (`NURLLAMA_SPLIT`; default: by free memory) |
| `NURLLAMA_VERBOSE=1` | report device memory at load (and the expert cache) |
| `NURLLAMA_EXPERT_CACHE=MiB` | stream a MoE's routed experts through a device cache of this size |
| `NURLLAMA_EXPERT_SLOTS=N` | …or of N experts (by default: only when they do not fit) |
| `NURLLAMA_EXPERT_RAM=MiB` | the most page-locked RAM the experts' second level may take (0: none; by default what the machine can spare) |
| `NURLLAMA_STREAM=MiB` | stream at least this much of a dense GGUF model's FFN matrices from RAM, on one device (by default: what does not fit) |
| `NURLLAMA_STREAM_CPU=N` | of the rows that stream, the sixteenths the CPU multiplies in RAM, 0–12 (by default: measured at the end of the load; 0: none) |
| `NURLLAMA_PACK=0` | keep a dense model's f16 and bf16 matrices as they are (by default: packed without loss) |
| `NURLLAMA_LOOPS=N` | the loops a looped model (dory2) is loaded for, and runs unless a request says otherwise (by default the file's) |
| `NURLLAMA_SCORE_ROWS=N` | the positions of a prompt whose keys a sparse attention scores at once, at most (512; the picks are the same) |
| `NURLLAMA_EXPERT_WINDOW=N` | in a prompt of NemoChonk's or Qwen4's streamed experts, the chunks whose mixers run before their experts do (32) |
| `NURLLAMA_EXPERT_DIRECT=0\|1` | read the experts' file through the page cache, or past it (by default: past it when RAM cannot hold them) |
| `NURLLAMA_DEVICE_MIB=N` | size the context and the expert cache as if the device had N MiB (tests) |
| `NURLLAMA_DEQUANT=host` | force the f32 reference path (debugging) |
| `NURLLAMA_MMPROJ=FILE` | the vision projector to load with the model (`off`: none; default: found beside the model or in hub's cache) |
| `--mtp FILE` | a Qwen4 or NemoChonk model's MTP file (`off`: none; default: found beside the model, pulled with it or in hub's cache); `NURLLAMA_MTP=0` turns any MTP block off |
| `NURLLAMA_DRAFT=N` | drafts a step under speculative decoding (default 3, 1 for a MoE MTP block; 0 is off) |
| `NURLLAMA_IMAGE_TOKENS=N` | the most tokens an image takes (default 1024; NemoChonk's tower 3025) |
| `NURL_GPU_CACHE=off` | disable the compiled-kernel cache |

The store is content-addressed — `blobs/sha256-<hex>` plus one manifest
per name — so two names can share a blob, and `verify` re-hashes it in
a stream and refuses drift.

## `nurllama start` — the web chat server, configured once

`serve <model>` already gives you the web chat UI on localhost. `start`
is the same server behind a saved config: it walks you through model,
bind scope, access and port once, then reuses the answers.

```sh
$ nurllama start
── nurllama setup ──
Models directory [/home/you/models]:
Models:
  1) llada2.1-mini-q8_0.gguf   (16.1 GB)
  2) qwen2.5-0.5b-instruct-q4_k_m.gguf   (397 MB)
Choose a model [1]: 1
Network:
  1) localhost only (127.0.0.1)
  2) reachable from the network (0.0.0.0)
Choose [1]: 2
Access:
  1) require a bearer token
  2) open (anyone who can reach the port)
Choose [1]: 1
Token [Enter = generate]:
Port [11434]:
Saved config → ~/.nurllama/config.json
nurllama serving on http://0.0.0.0:11434
```

The wizard's answers are written to `$NURLLAMA_HOME/config.json`. A second
`nurllama start` offers to reuse them; `nurllama start -y` reuses them
without asking. Everything the wizard asks — model, bind scope, access,
port — you can also just edit in the JSON.

The server loads the model as it starts. One that streams its routed experts
also has their cache filled while no request runs — the device's slots and the
RAM level, the experts the last run's prompts used most first (counted in
`$NURLLAMA_HOME/heat`) — so that the first prompt does not wait for the disk:
NemoChonk-Nano-95B answers it in 2.5 s instead of 26, from half a minute after
the start on. `"preload": false` leaves the device and the RAM alone until the
first request.

The model list holds `.gguf` files **and** Hugging Face checkpoint
*directories* (a folder with `config.json` and `*.safetensors`). A bare
`.safetensors` file is not listed on its own — it carries only tensors,
no hyperparameters and no tokenizer, so it cannot be served — but a
checkpoint directory is offered with `(HF checkpoint → convert to GGUF)`,
and picking it runs `nurllama convert` (Q8_0) and serves the result. An
already-converted GGUF beside it is reused after a prompt.

The server it launches is the ollama- and OpenAI-compatible APIs **plus** a
self-contained web chat UI at `/` (no external requests — it embeds its
own CSS and JS). A programmatic client that hits `/` still gets the
`nurllama is running` status line; a browser gets the chat page. Each
browser is issued a GUID in an `nl_client` cookie, and **every
conversation — each turn, both sides — is persisted to
[nurldb](../nurldb)** (the database directory `$NURLLAMA_HOME/history`)
scoped to that GUID, so a client only ever sees its own history. A reply
of any length is kept whole. The server holds the database's lock while
it runs, so a second server on the same `NURLLAMA_HOME` stops at startup
with "the database is already open" instead of writing the same files. When the wizard chose token access, the page is
served to everyone but every `/web/*` and `/api/*` request must carry
`Authorization: Bearer <token>` (the UI prompts for it once and
remembers it).

| endpoint | |
|---|---|
| `GET /web/session` | mint/refresh the cookie; returns the client id + model |
| `GET /web/conversations` | this client's conversations, newest first |
| `GET /web/conversations/:id/messages` | one conversation (owner-checked) |
| `DELETE /web/conversations/:id` | delete one (owner-checked) |
| `POST /web/chat` | `{conversation_id, content}` → generates against the full history, persists both turns, returns `{conversation_id, reply}` |
| `GET /web/settings` | this client's settings: `{system_prompt}` |
| `POST /web/settings` | `{system_prompt}` — this client's own system prompt (`""` clears it), stored in the history database and given as the system turn of every chat it starts or continues |
| `POST /web/chat/stream` | `{conversation_id, content, attachments?, think?, max_tokens?, min_tokens?}` → NDJSON frames: `start` (`conversation_id`, `user_message_id`), `think`/`text` pieces, `done` (token counts, `context_tokens`, `n_ctx`, the stored reply's `message_id`) |
| `GET /web/conversations/:id/tokens` | `{tokens, n_ctx, exact}` — how much of the model's context the conversation fills |
| `POST /web/conversations/:id/branch` | `{message_id}` → `{conversation_id}`: a new conversation with the turns up to that one |
| `POST /web/uploads?name=FILE` | the body is the file (≤ 64 MiB) → `{id, name, mime, size}`, sent with the next message's `attachments` |
| `GET /web/uploads/:id` | the file, to its owner (HTML, SVG and other active kinds only as a download) |
| `GET /assets/mermaid-12.4.1.min.js` | mermaid.js, fetched once and kept; open like the page (no token) |
| `GET /web/api-sessions` | this browser's API chat sessions (`X-Nurllama-Client`), most recently active first |
| `GET /web/api-sessions/:id?v=N` | one session: messages and last reply (when changed since version `N`), the reply so far while `live` |
| `POST /web/remote/pair` | `{code}` → `{id}`: this browser takes the remote session whose link carries `code` |
| `GET /web/remote` | this browser's remote sessions |
| `GET /web/remote/:id?v=N` | one: its state, the reply streaming, the question waiting, and its events when they changed since `events_version` `N` |
| `POST /web/remote/:id/say` · `/answer` | `{text}` for the agent · `{id, yes}` to its question |
| `POST /web/remote/:id/stop` | the agent's turn stopped: it is told, and its request, if this server is generating it (`X-Ncode-Remote`), stops at once; `GET /web/remote/:id` gives `doing` (the agent's words) and `engine` (`{phase: "loading" \| "reading" \| "writing", done, total, ms, layer, layers, what}`, while the model is busy) |
| `POST /web/remote/:id/mcp` | `{op: "list" \| "add" \| "remove", name, server}` — the agent's MCP servers (ncode does it, and pushes its list as `mcp`) |
| `GET /web/mcp` | the web chat's MCP servers: `{servers: [{name, type, line, status, error, tools}], model_tools}` (`model_tools`: 1 the model's template takes tools, 0 it does not, -1 no model loaded) |
| `POST /web/mcp` | `{name, server}` (`server` as `.mcp.json` writes one) → saved to the config, started; the list |
| `DELETE /web/mcp/:name` | stopped and taken out of the config; the list |
| `POST /remote/open` · `/remote/:id/push` · `GET /remote/:id/poll?wait=S&ack=SEQ` · `POST /remote/:id/close` | the agent's side (token as for the API, plus `X-Remote-Secret`); a poll's messages stay until a later poll acknowledges their `seq` |

The page's **System prompt…** button edits that prompt; it is per browser
(the `nl_client` cookie), so each user of a shared server has their own.

In the page: replies render as markdown — tables, headings, lists,
emphasis, links — and every code block has a **Copy** button; a code
block marked `mermaid` is drawn as a diagram, and one marked `svg` (or an
`xml`/`html` block that is an `<svg>`) is shown as the image it is —
through an image's data: URL, never as markup, so a script or a link in it
neither runs nor loads. Both have *Source* / *SVG* / *Copy* and open
larger on a click. The bar
shows how many tokens the conversation takes of the model's context.
**⎇ Branch** under a reply starts a new conversation from it, keeping the
turns before and dropping the ones after; branches nest under their
parent in the sidebar. Files are attached with the paperclip, by dropping
them on the chat, or by pasting an image (16 files a message at most). A
file may be up to 64 MiB;
the model is given a file's text whole when it is valid UTF-8 with no
NUL bytes and at most 256 KiB — any other file is attached all the same,
and the model learns only its name, type and size. A PNG or JPEG goes to
a model that has a vision projector as an image it sees (see *Images*);
any other model learns only its name, and the chat says so beside the file
before it is sent and at the message. Pictures and video are shown in the
conversation. A remote session's files reach the agent as text the same
way; a PNG or JPEG among them is marked as an image, and the agent fetches
it (`GET /remote/:id/files/:fid`, with the session's secret) to send to
its model as one (ncode 0.4.0 does).

**The side panel.** **Panel** in the bar (or L) opens a panel on the right
with four tabs: **Thinking**, **Tool calls**, **Messages** and **Log**. The
first three are the shown conversation's — a chat here, an API session, an
ncode session — and show one item at a time, whole, browsed with
« ‹ n / N › »; a tab opens on its newest, and stays on it as new ones come
(one browsed back to stays put). A tool call is its command (for
`run_command` the command line itself, else the arguments) over its output,
each in a box of its own that scrolls; a failed one is marked ✗. **Log** is
the server's live log. The panel is resized by its left edge and hidden
again with **Hide**, the button or L; the tab and the width are remembered
per browser.

**Light and dark.** The page follows the system's theme; the ◐ button in
the bar picks light or dark instead (☀ / ☾; a third click goes back to
the system's), remembered per browser. Diagrams are drawn again in the
new theme.

**On a phone.** Under 760 px the sidebar is a drawer (☰), the bar's
buttons are icons and the context meter a line of its own, the side panel
takes the whole screen, and on a touch screen Enter is a new line — the Send
button sends.

**Mermaid.** The diagrams are drawn by mermaid.js 12.4.1, which is not
in the binary: the server fetches it the first time a page needs it (from
jsDelivr, or `NURLLAMA_MERMAID_URL`), accepts it only if its SHA-256 is
the pinned release's, and keeps it in `$NURLLAMA_HOME/assets`. A server
that cannot reach the CDN serves a copy put there by hand
(`assets/mermaid-12.4.1.min.js`, the file from the npm package's
`dist/`); without one, a diagram shows its source and why it was not
drawn.

**Who sees what.** The web UI has no accounts: a browser is its
`nl_client` cookie, and everything it shows is that browser's. The
sidebar's **⇄ Open these in another browser…** gives a link,
`/?nl_client=ID`, that moves the cookie to another browser (the page
takes the parameter off the address bar at once) — whoever has the link
has the conversations, so it is a convenience for testing, not security.

**Remote sessions** — [ncode](../ncode)'s `/remote`. ncode opens a
session on the server (`POST /remote/open`) and prints its link,
`/?pair=CODE`; the browser that opens it takes the session. It lists
under *Remote sessions*, and opens as a conversation that goes both ways:
ncode's turns, its replies as they stream, its tool calls (output folded),
and a question it is waiting on (*Allow* / *Deny* — it is asked at
ncode's terminal too, and the first answer counts). What you write goes
to ncode as its next turn, with the files you attach: a text file's
contents reach its model as a web chat's do. The bar shows how full
ncode's context is and, after Σ, the tokens of all its requests. ncode pushes what changed
(`POST /remote/:id/push`) and long-polls for what the browser said
(`GET /remote/:id/poll`), proving itself with the secret it got when it
opened the session; the server's token is needed as for the API. What
the browser said stays on the server until ncode acknowledges it, so a
poll whose reply was lost on the way loses nothing. The server keeps the
last 40 sessions, and they outlive a restart (an update, `stop` and
`start`, a crash): every change to what a session holds is written to the
history database before it is answered, and the sessions are loaded back
before the server listens, so ncode and the browser carry on with no new
link. Two things are not kept: what is streaming (the reply being written,
its reasoning, busy — ncode pushes it again), and a change whose write
failed (it is logged, and the request still succeeds; after a failed
write of its events, the session's next push that changes kept state
writes them whole again; an id is
not given out again once its opening was written). An agent that resumes takes up its session again, even one a clean
exit closed, with `POST /remote/:id/reopen` (its secret). The session's
secret and the browser it belongs to are stored with
it in `$NURLLAMA_HOME/history`, beside the token config, and never
logged.

**MCP servers.** The page's **MCP servers…** button lists the servers
whose tools the web chat's model may call — each with its status and its
tools — and adds and removes them. A server is a command the server
starts (`npx -y @modelcontextprotocol/server-filesystem /tmp`, with an
optional environment) or a URL (the Streamable HTTP transport, with
optional headers such as `Authorization: Bearer …`). They are kept in
`$NURLLAMA_HOME/config.json` under `mcp_servers`, as `.mcp.json` writes
them:

```json
{ "mcp_servers": {
    "fs":   { "command": "npx", "args": ["-y", "@modelcontextprotocol/server-filesystem", "/tmp"] },
    "docs": { "url": "https://example.com/mcp", "headers": { "Authorization": "Bearer …" } } } }
```

**A command runs on the server's machine, as the user nurllama runs
as: anyone who may use the web UI — whoever has its token — can start
one.** Do not offer the page to people you would not give a shell. An
open server (no token) that the network reaches adds no command server
at all, and one on this machine answers only requests made to it as
`localhost`, `127.x.x.x` or `[::1]` (see *Which names a server answers
to* above); a request under `/web/` that changes something must come
from the page itself (its `Origin`, `Sec-Fetch-Site`, and a JSON body).

A server starts when it is added (the dialog shows whether it did, and
why not), or after a restart the first time a chat wants it — before the
reply takes the model, and only when the model may be offered tools —
and then keeps running. A server is never started inside a reply: one
that had exited before a call, or ended its HTTP session, is started
again on its own, and that call fails at once, not made (the model is
told it may call again); a call cut off in the middle is reported as of
unknown outcome and never sent again. Every web chat offers
the model their tools (a tool another server's tool already names goes
as `server__tool`) through the model's own chat template; a model whose
template takes no tools is not offered them, and the reply says so. The
model's calls run as it makes them: each call and its result stream into
the conversation, folded, and the reply goes on — 16 rounds of calls at
most. The conversation keeps them, so a later turn sees them too.

In a remote session the same dialog acts on ncode's servers instead
(`POST /web/remote/:id/mcp`): ncode saves one to its own config file and
starts it — asking first, as before a tool runs, unless it runs with
`--yes`.

**API sessions.** The chats API clients have with the server
(`/v1/chat/completions`, `/api/chat`) show, read-only, to the browser a
client names with an `X-Nurllama-Client: <nl_client>` header (the id in
the link above); a chat that names none is not kept. One opens and
follows the client as it works, the reply appearing as it is generated;
the bar shows the last request's size against the loaded model's context
and, after Σ, the tokens of all the session's requests.
A client can name its session with `X-Nurllama-Session: <id>`; without
one, a request belongs to the session whose system, user and tool
messages it repeats (every follow-up of a chat does). The server keeps
the last 40 sessions in memory.

## Chat templates

The template comes from the model's own metadata
(`tokenizer.chat_template` → ChatML, llama3, llama2, Mistral's reasoning
dialect, gemma, phi3, bailing or GLM; a ChatML template that thinks only when `enable_thinking` is
true — Qwen3.5's — gets its default empty `<think></think>` block). A model with no
template is a **base** model, and nurllama will not invent turns for it
— it completes your text, which is what such a model was trained to do.

GLM has two: GLM-5.2 / 5.3's (`[gMASK]<sop><|system|>Reasoning Effort:
Max`, an empty `<think></think>` on every earlier assistant turn) and
GLM-5 / 5.1's (also GLM-4.7's: an earlier turn's reasoning dropped to a
bare `</think>`). Both are checked byte for byte against HF's
`apply_chat_template` on the models' own templates
(`tests/glm_dsa_test.sh`), and both open the reply with `<think>` — the
templates' default is to reason.

Mistral's reasoning models (a template with `[MODEL_SETTINGS]`) get the
system prompt, the tools and the reasoning effort in tags of their own; the
model opens `[THINK]` itself, and its reasoning and `[TOOL_CALLS]` come out of
the APIs as every other dialect's do. In `/v1/chat/completions`, tool
results go to it in the order of the calls they answer (`tool_call_id`),
whatever order the request has them in. The template knows the efforts `low`,
`high` (the default) and `max`: a request's `none`, `minimal` or thinking
switched off is `low`, `medium` is `high`, `xhigh` is `max`. Checked byte
for byte against the model's own template (`tests/nemochonk_test.sh`).

A generation ends on any of the model's end-of-generation ids — its eos,
and its end-of-turn and end-of-message ids where the GGUF states them
(`tokenizer.ggml.eot_token_id` / `eom_token_id`), as llama.cpp reads them.
GLM ends its turn with `<|user|>`, its eot, not with its eos.

## Finetuning (in progress — the M6 arc)

`src/finetune.nu` trains **LoRA adapters** on a model over the [`grad`](../grad)
autograd tape: `ft_open` lifts the GGUF weights into f64 host tensors and
`ft_graph` builds the whole transformer forward + next-token cross-entropy as
one tape graph — LoRA pairs on q/k/v/o and gate/up/down are the only
parameters, and grad's requires-grad propagation makes the frozen base free.
Training replays the captured episode on the GPU (`gput`). Proven on a real
SmolLM-135M: the tape's logits match the inference engine's (top-1 identical,
2e-7 on the top logit), and 40 device Adam steps overfit a sentence from CE
2.75 to 8.7e-6. llama-family NORM rope is handled by un-permuting q/k columns
at load (half-split rope then reproduces the exact rotations; scores are
permutation-invariant). `--f32` runs the device replay in float32 (half the base-weight VRAM;
float32 precision, not bit-exact to the f64 tape) for larger models. The
PEFT reference curve lands next in this arc.

**`--stream`** is what makes a model past ~1B trainable on an ordinary
machine. Eagerly, every base weight is lifted into f64 host tensors *and*
cloned into the tape's own const, so the host peak is two copies of the whole
model at the moment of capture — 13.8 GB for Qwen3-0.6B, 2.9× the model's own
f64 size. A frozen weight is read exactly once, when the capture uploads it,
so there is no reason for it to be resident at all: with `--stream`, `ft_open`
reads the *shapes*, `ft_graph` declares each base weight as one of grad's
lazy consts, and `ft_stream_upload` fills each device buffer straight from
the GGUF after the capture, freeing it before the next. Same run, 6.1 GB
instead of 13.8, and the step-0 loss is identical to the last bit — f64
replay and f32 alike (`tests/finetune_stream_test.nu`). The values go through
the same loader the eager path uses, NORM-rope un-permute included, so there
is one definition of what a base weight is, not two that must agree.

**`--checkpoint FILE [--save-every N] [--resume]`** makes a long run
survivable. Every N steps (default 200) — and once more after the last step —
the trainer writes one safetensors file holding the LoRA parameter values,
both Adam moment vectors and the step counters: everything the update rule
reads. The write goes to `FILE.tmp` and then `rename(2)`s over `FILE`, so a
crash mid-write leaves the previous checkpoint intact. `--resume` loads it
and continues the schedule exactly where it stopped (the window round-robin
is a function of the step index), refuses a checkpoint whose shape or rank
does not match the run, and starts fresh when the file does not exist — so
one command line is idempotent: run it, and rerun it until the merge lands.
The tensors are stored at the device's own precision (F64 for the f64
replay, F32 for `--f32`/`--mixed`), so a resume is a lossless round-trip:
a run killed at step 100 of 200 and resumed produces adapters
**byte-identical** to the uninterrupted run (`tests/finetune_ckpt_test.nu`,
and the same check killed-for-real over the CLI).

**`--window-stride N`** picks which window step k trains: `(k·N) mod nwin`.
The sequential default (1) means a run shorter than one epoch reads only
the corpus *head* — a 4000-step seq-56 run over a 7.4M-token corpus sees
3% of it, all from the front. `--window-stride 0` chooses a golden-ratio
stride made coprime with `nwin`, which turns the schedule into a
permutation of the windows: any prefix samples the whole corpus evenly and
a full epoch still visits every window exactly once. The schedule stays a
pure function of the step index, so checkpoint resume replays it exactly —
the stride is recorded in the checkpoint, and resuming under a different
one is refused rather than silently changing which data the run sees
(`tests/finetune_sched_test.nu`).

## How it is checked

Not by trusting itself:

- Token IDs match an independent Python SentencePiece implementation on
  a real model — unicode, emoji, whitespace runs, empty input included.
- Final-position logits match an independent **numpy** implementation of
  the whole forward pass, and a greedy continuation is text-identical to
  it — for llama *and* for qwen2, whose biases and NEOX rotary the
  reference implements independently.
- The quantised device kernels agree with the host dequant oracle —
  itself bit-identical to an independent decoder — and the CPU backend
  reproduces the same text exactly.
- A resumed download is proven to send `Range:` and transfer only the
  missing tail, with the final digest still exact.
- An 872-token prompt — fourteen chunk boundaries — continues exactly as
  the numpy reference does, so the batching cannot quietly corrupt a
  long context.
- The llada2 path has its own oracle chain: `convert` round-trips a
  python-crafted checkpoint tensor-for-tensor (expert fusion order,
  BF16 widening, Q8_0 error bounds); an f32 conversion's logits match
  an independent numpy forward — MoE router, groups, shared expert,
  partial rotary, bidirectional window — to max|Δ| = 1e-6; the
  bailingmoe2 tokenizer is token-for-token equal to HF `tokenizers` on
  a 16-case multilingual battery; and the block-denoise loop produces
  ids **identical** to a reference-faithful python loop that recomputes
  everything each step — proving the frozen-K/V cache changes nothing.
- The qwen35 path is checked the same way, on Qwen3.5-0.8B: an
  independent numpy forward (`tests/qwen35_ref.py`) — itself held
  against HF transformers' own Qwen3_5 model on the original checkpoint
  (`tests/qwen35_hf_check.py`) — gives the same argmax and top-5 with
  max|Δ| ≈ 2e-5 against a logit span of ~27, and greedy continuations
  are text-identical, for a short prompt and for a 110-token one whose
  DeltaNet states cross a prefill chunk boundary into decoding — on the
  CUDA backend and on the CPU backend. Token ids equal HF `tokenizers`
  on English, accented, Devanagari, polytonic Greek, half-width and
  Arabic-digit text. Qwen3.5-4B, whose value heads outnumber its key
  heads two to one, is checked too: the GGUF's tiled head order was
  matched tensor by tensor against the HF checkpoint, and its greedy text
  matches the reference.
- The qwen4exp path is checked against HF transformers' own Qwen4 model:
  a tiny random checkpoint (`tests/qwen4_ref.py` writes it, llama.cpp's
  converter makes it a GGUF) gives the reference's logits inside the
  sparse-attention budget, past it, far past it and across a prefill
  chunk, f32 on the default backend and the CPU backend, and its greedy
  text on the default backend; the same checkpoint at q8_0 gives the
  reference's logits (transformers on the q8_0 weights) for the prompts
  past the budget and far past it, on the default backend only, with the
  int8 prefill GEMM off and on (`tests/qwen4_test.sh`;
  `tests/qwen35_test.sh` checks the CPU backend's decode on every host). The real Qwen4-35B-A3B Q4_K_M gives llama.cpp's
  greedy text, a 2980-token prompt with the indexer selecting blocks
  included.
- The nemochonk path is checked against an independent numpy forward pass
  (`tests/nemochonk_ref.py`, itself held to llama.cpp's logits) on a tiny
  random model it writes: logits within 1e-5 of the span and the same
  greedy text at f32 and at q8_0 with mxfp4 experts, inside the indexer's
  budget and past it across a prefill chunk, streamed through 40 and 200
  expert slots, on CUDA and the CPU backend, and the MTP block's logits
  (`tests/nemochonk_test.sh`). The real NemoChonk-Nano-95B-A7B gives
  llama.cpp's greedy text.
- The dory2 path is checked against an independent numpy forward pass
  (`tests/dory2_ref.py`, itself held to llama.cpp's logits) on tiny random
  models it writes, as GGUFs and as a checkpoint directory: logits within 2e-5
  of the span at one to four loops, across a prefill chunk, on CUDA and the
  CPU backend; the same greedy text, with drafts and without; requests that
  ask for other loops in turns; and its chat template byte for byte
  (`tests/dory2_test.sh`).
- The qwen35moe path is checked against HF transformers' own
  Qwen3_5MoeForCausalLM the same way (`tests/qwen35moe_ref.py`,
  `tests/qwen35moe_test.sh`): f32 logits within 1e-5 of the span and
  text-identical greedy decodes, inside and past a prefill chunk, on the
  default backend and the CPU backend; q8_0 on the float and int8 paths;
  the expert cache at 3 and 6 slots byte-identical to the all-resident
  run; and the in-file MTP block drafting 1 and 3 a step with the plain
  decode's greedy text. Qwen3.6-35B-A3B i1-Q6_K gives llama.cpp's greedy
  text (64 tokens; on a short prompt up to a near-tie at token 48, where
  llama.cpp's two best differ by 0.012 nats) and top-5, on CUDA and the
  CPU backend.
- ASan/UBSan/LeakSanitizer-clean.

```sh
./tests/tokenizer_test.sh && ./tests/infer_test.sh   # NURL_NET_TESTS=1 adds real models
./tests/store_test.sh && ./tests/api_test.sh
./tests/convert_test.sh && ./tests/llada_infer_test.sh && ./tests/bailing_tok_test.sh
./tests/start_test.sh    # wizard, config, cookie sessions, history store and scoping, token auth
./tests/webui_test.sh    # uploads, mermaid.js, branches, token counts, API sessions (NURLLAMA_TEST_GGUF=… for the model parts)
./tests/webui_md_test.sh # the page's markdown renderer, under node
./tests/webui_pane_test.sh # the side panel's tabs, in headless Chrome
NURL_STDLIB=../.. ../../nurl.sh tests/history_test.nu /tmp/ht && /tmp/ht   # the conversation store: ids, attachments, branches
./tests/qwen35_test.sh   # QWEN35_GGUF=… (or NURL_NET_TESTS=1); QWEN35_TOKENIZER=tokenizer.json adds the split
./tests/split_test.sh    # one model across devices: bit-identical split on one device, two devices within tolerance (CUDA)
./tests/qwen4_test.sh    # qwen4exp: a tiny random checkpoint against HF transformers (PYTHON=… with torch + transformers, LLAMA_CPP=…,
                         # QWEN4_TOKENIZER_DIR=… holding Qwen4's tokenizer.json + tokenizer_config.json, or NURL_NET_TESTS=1 with curl to fetch them)
./tests/qwen35moe_test.sh # qwen35moe: the same against HF transformers' Qwen3_5Moe (QWEN35_TOKENIZER_DIR=…; QWEN35MOE_MODEL=… adds a real model's MTP drafts)
./tests/nemochonk_test.sh # nemochonk: a tiny random model and vision projector against numpy (PYTHON=…; NEMOCHONK_TEMPLATE=… or NURL_NET_TESTS=1 adds the chat template)
./tests/ple_test.sh      # qwen4exp's PLE rows: the hash, and the thread that reads them ahead of a prompt
./tests/exp_step_test.sh # a decode step's q8_0 experts in two launches: the bits of the four they stand in for, on the first two CUDA devices
./tests/quant_mv_test.sh # every quant type's device matvec, GEMM (split along K too) and grouped expert GEMM, on every CUDA device
./tests/pbf_test.sh     # f16 and bf16 weights packed without loss: every value back to the bit through every kernel, on the first two CUDA devices
./tests/dory2_test.sh   # dory2: tiny random models against numpy (PYTHON=…; DORY2_TEMPLATE=… adds the chat template)
./tests/fattn_tc_test.sh # prefill attention on the tensor cores against the plain kernel, over head shapes and row types
./tests/fattn_few_test.sh # the few positions of a verification together against one at a time
./tests/vision_test.sh   # a vision tower against HF transformers: a CUDA device, NURLLAMA_TEST_MMPROJ=… (a Qwen3-VL-style or a Pixtral
                         # projector), PYTHON=… with numpy, torch, Pillow and transformers (and cv2 for a Pixtral), and gguf-py
                         # (GGUF_PY=<llama.cpp>/gguf-py when it is not installed)
```

## Built on

[`gguf`](../gguf) — the container and its dequantisation — and
[`gpukit`](../gpukit) over [`gpu`](../gpu) — CUDA/NVRTC, or the same
kernels on the CPU. The web chat's history is a [`nurldb`](../nurldb)
database.

## License

MIT OR Apache-2.0
