# f5tts

F5-TTS, the flow-matching text-to-speech model, in pure NURL: a reference
recording and its transcript go in, and the same voice reads a new text.
It runs from the published safetensors checkpoint and Vocos vocoder, with a
command-line synthesizer and an HTTP service.

**Status:** experimental. **Requires:** NURL 0.91.0 or later (through the
`gpu` dependency).

## Install

```sh
nurlpkg install f5tts
f5tts synth --model owner/repo/model.safetensors \
            --vocoder owner/repo/pytorch_model.bin \
            --voice ~/.f5tts/voices/narrator \
            --text "The line it should read." -o out.wav
f5tts serve --model <name> --vocoder <name> --addr 127.0.0.1:7861
```

As a library:

```toml
[dependencies]
f5tts = "^0.5"
```

```nurl
$ `deps/f5tts/src/text.nu`
```

## Example

The text front-end on its own (no model, no device):

```nurl
$ `stdlib/core/io.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `deps/f5tts/src/text.nu`

@ main → i {
    ?? ( f5_vocab_load `models/f5tts/vocab.txt` ) {
        T vocab → {
            : ( Vec String ) chunks ( f5_chunk_text `Hyvää yötä. Huomenna jatketaan.` 135 )
            : ( Vec i ) ids ( vec_new [i] )
            ?? ( vec_get [String] chunks 0 ) {
                T c → { ( f5_text_ids vocab ( string_data c ) ids ) }
                F → {}
            }
            ( nurl_print_int ( vec_len [i] ids ) ) ( nurl_print `\n` )
            ^ 0
        }
        F err → { ( nurl_eprintln ( string_data err ) ) ^ 1 }
    }
}
```

## Naming a model

The package ships no checkpoint and has no default model: `--model` and
`--vocoder` are required. `--model` takes one of three forms, tried in
this order; `--vocoder` takes a path or a Hugging Face reference:

| form | meaning |
|---|---|
| a path | a file, or a directory holding a checkpoint and its `vocab.txt` |
| a name | a directory under `~/.f5tts/models` |
| `owner/repo/path/to/file` | a Hugging Face reference, fetched once through the `hub` package into its cache (`~/.nurl/models` by default) |

The vocabulary is `vocab.txt` beside the checkpoint (for a reference, in
the same repository); `--vocab PATH` overrides it.

A voice is a directory holding `config.json` (`{"ref_text": "…"}`, the
transcript) and `reference.wav` (the recording). Voices live under
`~/.f5tts/voices/<id>`, models under `~/.f5tts/models/<id>`;
`$F5TTS_HOME` replaces `~/.f5tts`.

## CLI

```text
f5tts synth  --model NAME --vocoder NAME --voice DIR --text TEXT [-o out.wav]
f5tts serve  --model NAME --vocoder NAME [--addr H:P] [--token T] [--unload-after S]
f5tts tokens <vocab.txt> <file>     one line of vocabulary ids per line of the file
f5tts chunks <file> [--max N]       the text split into chunks as F5-TTS splits it
```

| option | meaning | default |
|---|---|---|
| `-o`, `--output FILE` | output; a `.mp3` name is encoded as MPEG-2 Layer III at 24 kHz, anything else is a wav | `out.wav` |
| `--bitrate KBPS` | mp3 constant bitrate | 128 |
| `--steps N` | ODE steps (NFE) | 32 |
| `--cfg X` | classifier-free guidance strength | 2.0 |
| `--sway X` | sway sampling coefficient | -1.0 |
| `--speed X` | speaking rate, scaling the duration estimate | 1.0 |
| `--fade S` | cross-fade between chunks, seconds | 0.15 |
| `--seed N` | noise seed | 0 |
| `--gpu N` | CUDA device ordinal | the best device |
| `--short-fix` | the duration rule for short lines described below | the reference implementation's rule |
| `--whisper HOST:PORT` | a transcriber for the quality gate | `$WHISPER_HOST`, `$WHISPER_PORT` (port 6543) |
| `--retries N` | more attempts for a chunk the transcriber heard wrong | 0 |
| `--max-wer X` | word error rate that triggers another attempt | 0.15 |
| `--lang L` | the transcriber's language | detected by the transcriber |
| `--voices DIR`, `--models DIR` | `serve`: the voices and models directories | under `~/.f5tts` |
| `--addr HOST:PORT` | `serve`: listen address | `127.0.0.1:7861` |
| `--token T` | `serve`: bearer token | `$F5TTS_TOKEN`, else none |
| `--unload-after S` | `serve`: release the weights after S idle seconds | 0, keep them |
| `--profile` | print per-kernel GPU timings after `synth` | off |
| `-q`, `--quiet` | no progress on stderr | off |

## The service

| route | behaviour |
|---|---|
| `POST /tts` | `{"voice_id", "text", …}` → audio |
| `POST /dialogue` | `{"inputs": [{"voice_id", "text", "voice_settings": {…}}, …], …}` → one audio stream, 0.1 s of silence between inputs |
| `GET /voices` | `[{"voice_id", "name"}, …]` |
| `POST /voices/add` | multipart: `voice_id`, `ref_text`, `file` (a wav, any rate or channel count) |
| `GET /voices/:id/sample` | the voice's reference recording |
| `DELETE /voices/:id` | removes the voice |
| `GET /models` | `[{"model_id", "source", "path", "on_this_machine", "current"}, …]` |
| `GET /health` | `status` (`ok` or `idle`), `loaded`, `requests`, `unload_after_s`, `loads`, `unloads`, `last_load_ms` |
| `GET /` | a single-page interface built into the binary |

Request fields, all optional except the text and voice: `nfe_steps` (32),
`cfg_strength` (2.0), `sway_sampling_coef` (-1.0), `speed` (1.0),
`cross_fade_duration` (0.15), `seed` (random when negative or absent),
`target_rms` (0.1; at or below 0 turns loudness normalization off),
`model_id` (switches the loaded model), `output_format` and
`mp3_bitrate` (128). In `/dialogue`, an input's `voice_settings` may
override `nfe_steps`, `cfg_strength`, `sway_sampling_coef`, `speed`,
`cross_fade_duration`, `seed`, `target_rms` and the quality-gate fields
below; `model_id`, `output_format` and `mp3_bitrate` apply to the whole
request. The defaults above are the request's; an input inherits the
request's values for what its `voice_settings` leaves out (except the one
`max_wer` case under Limits), and input k's default seed is the
request's seed + k.

`output_format` is `wav` (default), `mp3` (MPEG-2 Layer III at 24 kHz,
encoded by the `audio` package) or `pcm` (signed 16-bit little-endian
mono at 24 kHz). `ogg` is refused with 400.

With `--token`, every route except `/` and `/health` requires
`Authorization: Bearer <token>`. Request bodies are limited to 4 MiB,
headers to 64 KiB, idle connections to 30 s and a request to 10 min.

```mermaid
flowchart LR
    C["connection (fiber)"] -->|"job"| Q["job channel"]
    T["ticker thread"] -->|"tick"| Q
    Q --> M["model thread: owns the GPU"]
    M -->|"audio"| C
```

Connections run on fibers; one model thread owns the CUDA context and runs
one job at a time, so the lines of a dialogue are generated in turn. With
`--unload-after`, a ticker thread wakes the model thread, which releases
the weights after the idle time; the next job reloads them.

## The quality gate

With a transcriber that answers `POST /inference` with `{"text": …}`
(whisper.cpp's server or the `whisper` package, named by `--whisper`), the
service and `synth` can check what was generated. The gate runs when a
transcriber is configured and either retries are allowed or the word error
limit is below 1.0. `synth` turns it on with `--whisper` alone (its
`--max-wer` defaults to 0.15); the service runs it only for a request that
sets `whisper_retry` or `max_wer`. Three request fields control it, also
accepted per input in `voice_settings`:

| field | meaning |
|---|---|
| `whisper_retry` | further attempts at a chunk whose word error rate is over the limit (0 generates once) |
| `max_wer` | the word error rate a chunk must stay under; 0.15 when `whisper_retry` is above 0, else 1.0 (no check) |
| `splitfail` | after N failed attempts, generate the line one sentence at a time and keep the better result (0 = never) |

A retry regenerates the failing chunk from a different seed, and the best
attempt is kept. The comparison spells out digits in Finnish, treats a
hyphen or dash as a word boundary, and does not count a compound the
transcriber joined or split. The response carries `x-f5tts-word-errors`,
`x-f5tts-words`, `x-f5tts-attempts` and `x-f5tts-unheard` (chunks the
transcriber did not answer for).

`--short-fix` changes two things. A line that opens with a one-word
sentence is generated with that word as its own chunk. A short line gets
its linear duration estimate plus 1.1 s, tapering from 30 bytes to nothing
at 120 bytes. Without it, the reference implementation's rule applies (a
line under 10 bytes is estimated at speed 0.3).

## Text front-end

F5-TTS segments text with jieba before mapping characters to vocabulary
ids, and jieba's character class `[一-鿕a-zA-Z0-9+#&._%-]` has no `ä`, `ö`
or `å`. A word containing one is split at each such letter, and the rule
that puts a space before a multi-character ASCII segment then inserts a
space inside the word: `Yöllä` is read as `Yö llä`. Checkpoints for those
languages were trained through this front-end, and `src/text.nu`
reproduces it.

## Library API

| file | functions |
|---|---|
| `src/text.nu` | `f5_vocab_load`, `f5_vocab_size`, `f5_text_ids`, `f5_chunk_text` |
| `src/model.nu` | `f5_open ckpt vocab device → !F5Model String`, `f5_unload`, `f5_reload`, `f5_loaded`, `f5_kit` |
| `src/vocos.nu` | `voc_open path kit → !Vocos String`, `voc_decode` |
| `src/run.nu` | `f5_voice_load wav text target_rms`, `f5_voice_open_dir dir target_rms`, `f5_synth m vocoder voice vocab text steps cfg sway speed fade seed out → b` |
| `src/serve.nu` | `f5_serve` (the service above) |
| `src/registry.nu`, `src/store.nu` | model names and the `~/.f5tts` layout |

Output samples are mono at 24 kHz.

## Environment

- `F5TTS_HOME`: replaces `~/.f5tts`.
- `F5TTS_TOKEN`: the service's bearer token when `--token` is not given.
- `WHISPER_HOST`, `WHISPER_PORT`: the transcriber when `--whisper` is not given.
- `NURL_GPU`, `NURL_GPU_DEVICE` (the `gpu` package), `NURL_MODELS`,
  `HF_ENDPOINT` (the `hub` package).

## Limits

- No ogg output.
- One model loaded at a time; switching with `model_id` reloads.
- The quality gate's number spelling is Finnish.
- In `/dialogue`, an input that has a `voice_settings` object but no
  `max_wer` in it, with `whisper_retry` above 0, gets `max_wer` 0.15 when
  the inherited value is 1.0 or more; `/tts` keeps the request's value.

## Tests

`tests/f5tts_test.sh`:

- `tests/text_test.nu`: characters and chunking against expectations
  produced by the reference front-end (rjieba and
  `convert_char_to_pinyin`); no model needed.
- `tests/verify_test.nu`: word-error counting (numbers, hyphens,
  compounds) and the opening-sentence rule.
- `tests/name_test.nu`: model-name resolution.
- With a checkpoint and dumps from `tests/ref_dit.py` and
  `tests/ref_gen.py` (`F5TTS_CKPT`, `F5TTS_VOCAB`, `F5TTS_VOCODER`,
  `F5TTS_REF_DIT`, `F5TTS_REF_GEN`): `dit_test` (text encoder within
  2e-5 relative, the 22-block forward within 1e-4), `step_test` (both halves
  of a guided step within 1e-4), `gen_test` (the integrated mel within 2e-3,
  the waveform within 5e-3). Without them these are skipped.
