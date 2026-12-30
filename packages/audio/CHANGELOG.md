# Changelog

## [0.9.3] — 2026-12-30

Requires NURL 0.106.0.

### Added

- An AAC-LC encoder, `src/aac.nu`: `aac_encoder`, `aac_push`, `aac_finish`, `aac_config`, `aac_delay` and `aac_adts`. Samples are pushed in pieces of any size and raw access units come out, with the bytes an MP4 describes them by; memory does not grow with the length. 32, 44.1 and 48 kHz, one or two channels, 32 to 160 kbit/s for each. Short blocks at sudden sounds, a masking threshold for each band, mean and difference of channels that are alike, all books of the spectrum, bits saved for what is hard.
- `wav_open` and `wav_next`: a WAV file read a piece at a time, for sound longer than memory should hold.
- `audio aac <in.wav> <out.aac> --bitrate 160`: a WAV as AAC with ADTS headers.

## [0.9.2] — 2026-12-19

Requires NURL 0.73.0.

### Changed

- README.md follows the package documentation skeleton: install and import lines, a compiling example, the CLI and the full API, behaviour, and limits; measurement figures removed.
- The header comments of `src/wav.nu` and `src/mel.nu` list the functions as they are (`wav_parse`, `wav_mono`, `wav_encode`, `stft_power`'s arguments, `log_mel_whisper_raw`, `log_mel_vocos`); `wav_read_mono_16k`, which does not exist, is no longer listed. No code changed.

## [0.9.1] — 2026-10-21

### Fixed

- Installable as a dependency: the sources in `src/` imported their siblings as
  `src/<name>.nu`, which resolves only with the package root as the working
  directory, not under a consumer's `deps/audio/`. They are written relative to
  the importing file (`<name>.nu`) now, which resolves in both layouts.

## [0.9.0] — 2026-10-17

### Added

- `log_mel_whisper_padded x n_total …`: whisper's log-mel of `x` zero-padded to `n_total` samples, computed only over the frames that see a sample of `x`. Every other frame of the padding is the same number (power 0 → the 1e-10 floor, then the max − 8 clamp), so the result is bit-identical to padding first — checked at 1 sample, 50, 1 s, 3 s, 10 s, 29.9 s, 29.99 s, 30 s and 31 s — and a 2-second clip costs ~10 ms instead of ~110. `audio mel` uses it.
- `log_mel_whisper_raw`: the log10 mel energies before whisper's clamp and scaling, for at most `limit` frames.

## [0.8.4] — 2026-10-14

Requires NURL 0.73.0 (`slice_at`, `slice_put`, `rc_take`, `locked_take`).

### Changed

- Loops that read or wrote through `vec_data` pointers index slices (`slice_at` / `slice_put`, as fast as the pointers), and functions with nothing raw in them are no longer marked `unsafe`.
- No `unsafe` left (29 before). `VadStream` keeps its state in a
  `Locked` (one thread may push while another takes) instead of an `Arc`
  changed through `arc_ptr`; the MP3 tables are filled through slices;
  the MDCT, side-info and Huffman passes index slices and windows. MP3
  output is bit-identical and encodes in the same wall time (6 s of
  stereo at 128 kbit/s: 111 ms best of 15 either way).

## [0.8.3] — 2026-10-11

Requires NURL 0.73.0, which allows `mem_forget`, `mem_take` and the
`rcbox` primitives only in `unsafe` code and reads a null library-handle
literal as raw memory. The published 0.8.2 does not compile under it.

### Changed

- `VadStream` keeps its state in an `Arc` (stdlib/std/arc.nu) instead of
  an `rcbox`. The share and drop hooks are ordinary safe functions — the
  Arc does the counting — and so are the constructors that build one from
  a whole value; every copy is still the same state, and its last owner
  releases it.
- One fewer function is `unsafe` than in 0.8.2.
- The MP3 encoder builds its state as one literal, and `mp3_encode` hands
  the finished stream out by moving it — no `mem_take`, so it is safe code
  again.

## [0.8.2] — 2026-10-09

Requires NURL 0.72.0, which draws the raw-memory boundary at every call:
only an `unsafe` function may call one taking or handing back a raw
pointer (`*T`), build a library handle (a `Slice`, a `Vec`, …) field by
field, or call a C primitive that reads as far as its caller says. The
published 0.8.1 does not compile under 0.72.0. The functions that do are
declared `unsafe`. No change in behaviour.

Loops that walked a string with `nurl_str_get` — which measures the
string from its start on every call, so a scan is quadratic in the
string's length, and nurlc 0.72 warns about the shape — read through a
view measured once (`slice_of_str` + `slice_byte`). No change in
behaviour.

## [0.8.1] — 2026-10-07

Requires NURL 0.71.0, whose ownership rules are on by default: the
functions that work with raw pointers are declared `unsafe`, and values
are read before they move rather than after. The published 0.8.0 does
not compile under 0.71.0.

## [0.8.0] — 2026-10-03

**Nothing is released by hand.**

- `VadStream` is a handle instead of a `*VadStream` pointer:
  `vad_stream_new → VadStream`, and `vad_stream_push`, `vad_stream_poll`,
  `vad_stream_seg`, `vad_stream_take`, `vad_stream_flush` take the handle.
  Every copy is the same stream and the last owner releases it;
  `vad_stream_free` is an optional early release. Callers change
  `*VadStream` to `VadStream`.
- `stft_power` takes the stdlib's `FftPlan` handle (was `* FftPlan`), as
  `fft_plan` now returns it; the plan is released with its last owner
  instead of by `fft_free`.
- `mp3_free` is gone: the encoder's state is a plain value on
  `mp3_encode`'s stack, dropped when the encode returns, and the finished
  stream moves out. `mp3_encode` is unchanged.
- `Wav` is a plain value whose samples the compiler drops; `wav_free` is an
  optional early release (empty).
- Every `vec_free` / `string_free` / `args_free` in the library (mel,
  STFT/iSTFT, resampling, VAD, MP3) and the CLI is gone. Output is
  unchanged: the CLI's `mp3`, `resample` and `mel` output is byte-identical
  to 0.7.0's, and log-mel still matches numpy and Hugging Face's
  WhisperFeatureExtractor.

Requires NURL 0.69.0.
