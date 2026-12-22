# embed

An embedding server for XLM-RoBERTa-family text encoders (BGE-M3,
multilingual-e5, …) that reads a Hugging Face model directory and serves
embeddings over HTTP, with the same API as the reference FastAPI
embedding service.

**Status:** stable. **Requires:** NURL 0.106.0 or later (through the
`tokenizer` dependency).

## Install

As a program:

```sh
nurlpkg install embed
embed serve ~/models/bge-m3 --addr 127.0.0.1:8000 --token s3cret
```

```sh
curl -s -H "Authorization: Bearer s3cret" -H "Content-Type: application/json" \
    -d '{"text": ["Hello, world!", "Hei maailma!"]}' \
    http://localhost:8000/create_embedding
```

As a library:

```toml
[dependencies]
embed = "^0.6"
```

```nurl
$ `deps/embed/src/model.nu`
```

## Example

```nurl
$ `stdlib/core/io.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `deps/embed/src/model.nu`

@ main → i {
    ?? ( embed_open `models/bge-m3` ) {
        T e → {
            ( embed_set_pooling e EM_POOL_CLS T )     // CLS pooling, L2-normalized
            : ( Vec f ) v ( vec_new [f] )
            ? ( embed_encode e `Hello, world!` v ) {
                ( nurl_print `dimension ` ) ( nurl_print_int ( vec_len [f] v ) ) ( nurl_print `\n` )
            } {}
            ^ 0
        }
        F err → { ( nurl_eprint ( string_data err ) ) ( nurl_eprint `\n` ) ^ 1 }
    }
}
```

## The model directory

The Hugging Face layout:

| file | read by |
|---|---|
| `config.json` | `hidden_size`, `num_attention_heads`, `num_hidden_layers`, `intermediate_size`, `vocab_size`, `max_position_embeddings`, `pad_token_id`, `layer_norm_eps` |
| `tokenizer.json` | the `tokenizer` package's Unigram engine |
| `model.safetensors` | the `safetensor` package (memory-mapped; every tensor must be f32) |

Any `XLMRobertaModel` checkpoint with f32 safetensors works. The model
argument of `embed serve` and `embed text` is a local directory or a
Hugging Face reference (`embed serve BAAI/bge-m3`); a reference is
fetched through the `hub` package into its model cache (`~/.nurl/models`
by default; see the `hub` README for `NURL_MODELS` and `HF_ENDPOINT`).
Models pooled by averaging (multilingual-e5) need `--pool mean`.

## CLI

```text
embed serve <model> [--addr HOST:PORT] [--token T] [--maxseq N]
                    [--pool cls|mean] [--no-normalize] [--gpu N] [--unload-after S]
embed text  <model> <text> [same flags]   one text; prints the vector as CSV
```

| flag | meaning | default |
|---|---|---|
| `--addr` | listen address | `127.0.0.1:8000` |
| `--token` | bearer token; without it the server is open | none |
| `--maxseq` | tokens per text, specials included, clamped to the position table | the model's context (`max_position_embeddings − pad_token_id − 1`) |
| `--pool` | `cls` or `mean` pooling | `cls` |
| `--no-normalize` | `embed text` prints the vector without L2 normalization; the server's per-request `normalize` defaults to true either way | normalized |
| `--gpu` | CUDA device ordinal, in CUDA's order (fastest first), not `nvidia-smi`'s PCI order; the ordinal must be a CUDA device | the best device, or `$NURL_GPU_DEVICE` |
| `--unload-after` | release the weights after S idle seconds | `0`, keep them |

A text longer than `--maxseq` keeps its head and gets `</s>` appended
again, as sentence-transformers truncates.

With `--unload-after S`, after S seconds with no request in flight or
queued the model thread releases the weights, gpukit's buffer pool, its
kernels and the CUDA context; the next request reloads them before its
forward runs. The tokenizer and the configuration stay loaded, so
requests are still tokenized while the weights are out. `/health` stays
`healthy` in both states.

## HTTP API

| route | behaviour |
|---|---|
| `POST /create_embedding` | `{"text": "…" \| ["…", …], "normalize": true}` → `{"embeddings": [[…]], "model": "…", "dimension": N}`; `"texts"` is accepted in place of `"text"` |
| `GET /create_embedding?text=…&normalize=true` | one text; `normalize=false` turns normalization off |
| `GET /health`, `GET /` | `status` (always `healthy`), `model`, `model_loaded`, `unload_after_s`, `loads`, `unloads`, `last_load_ms`, `idle_s` (while unloaded), `device` (`cuda`, `cpu` or `none`), `dimension`, `requests`, `max_seq`, `device_name`, `pool_blocks`, `pool_idle_bytes` |

**Auth.** With `--token T`, the embedding routes require
`Authorization: Bearer T` or `?token=T`; the comparison examines every
byte of the configured token. `/health` is not authenticated. Errors are
JSON `{"error": …}`: 401 for a missing or wrong token, 400 for a body that
is not JSON or carries no text, 500 when the forward fails.

**Limits.** Request bodies up to 16 MiB, headers up to 64 KiB, a 30 s idle
cut per connection, a 10 min deadline per request; a panic in a handler
answers 500.

## How it runs

```mermaid
flowchart LR
    C["client connection (fiber)"] -->|"parse JSON, tokenize"| Q["job channel"]
    Q --> M["model thread: batched forward"]
    M -->|"embeddings"| C
```

Each connection runs on its own fiber, which parses the request and
tokenizes its texts. The forward runs on one model thread, which takes
one job per request from a channel; tokenizing and building responses
overlap with another request's forward. The forward runs on a thread
because kernel compilation (NVRTC) needs more stack than a fiber has.

The encoder is word, position and type embeddings with LayerNorm, N
post-LN blocks of bidirectional self-attention and an exact-erf GELU FFN,
then CLS or mean pooling and an optional L2 normalization. Every device
operation is a `gpukit` `gkd_*` kernel; the package has no kernel
sources. It runs on CUDA when a device is present and on the `gpu`
package's CPU backend otherwise.

**Padding.** A sequence is padded up to a multiple of 8 tokens, and past
32 tokens to one of four lengths per octave (at most 25 % padding). The
padding is masked out of attention and pooling. Buffers and shape-specialised kernels are cached by
size, so after the first requests a server compiles no new kernels and
allocates no new device memory.

**Batching.** Where the fused attention runs (CUDA and a supported head
width), a request's texts are sorted longest-first and packed into
length-homogeneous chunks of at most 64 sequences and 16 384 padded rows;
each chunk is one forward. The chunk's sequence count is quantised the
same way, with fully masked filler sequences. On the CPU backend each
text runs alone.

## Library API

`src/model.nu`:

```text
( embed_open dir )                         → !Embed String   best device
( embed_open_dev dir gpu )                 → !Embed String   gpu = CUDA ordinal, -1 = best
( embed_set_pooling e EM_POOL_CLS|EM_POOL_MEAN normalize )
( embed_set_maxseq e n )
( embed_tokenize e text ids )              → b   <s> … </s>, truncated to maxseq
( embed_encode e text out )                → b   out = embed_dim floats
( embed_encode_norm e text out normalize ) → b
( embed_encode_ids e ids out ) ( embed_encode_ids_norm e ids out normalize ) → b
( embed_encode_batch e ids offs out normalize ) → b   flat ids, offs = B+1 offsets, out = B·dim floats
( embed_dim e ) ( embed_maxseq e ) ( embed_ok e ) ( embed_loaded e ) ( embed_kernel_count e )
( embed_backend e ) ( embed_device_name e ) → String
( embed_unload e ) ( embed_reload e ) → v / !v String
( embed_close e )                          early release (optional)
```

`src/serve.nu`: `( embed_serve e name host port token unload_s )` serves
the HTTP API above until the listener stops.

An `Embed` is a handle: every copy is the same engine, any thread may
use it, and its last owner releases the weights, the kit and the CUDA
context.

## Environment

- `NURL_GPU_DEVICE`: the CUDA device when `--gpu` is not given.
- `NURL_GPU=cpu`: the CPU backend even when CUDA is present (see the
  `gpu` package).
- `NURL_MODELS`, `HF_ENDPOINT`: the `hub` model cache and endpoint.

## Limits

- Only f32 safetensors weights; XLM-RoBERTa-family encoders only.
- One model per process, one forward at a time.
- On the CPU backend, texts are not batched.

## Tests

`tests/embed_test.sh` builds `tests/embed_check.nu`, `tests/embed_shapes.nu`
and the CLI, then:

1. embeds `tests/data/corpus.txt` (multilingual) and requires cosine
   ≥ 0.99999 per row against `tests/data/golden_embeddings.csv`, which was
   checked against sentence-transformers;
2. `tests/embed_shapes.nu`: many distinct lengths stop growing the
   device-buffer pool and the kernel count;
3. a live server: auth, both body spellings, a batch, `normalize`, and
   sixteen concurrent requests that equal the serial answers;
4. `serve --unload-after`: the weights are released when idle and
   reloaded by the next request;
5. an AddressSanitizer run.

It needs a model directory (`EMBED_MODEL_DIR`, default `~/models/bge-m3`)
and `python3` with NumPy, and skips without them. `--oracle` also compares
with sentence-transformers; `--regen` rewrites the golden.
