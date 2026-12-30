# audio

Audio for speech models: a WAV reader and writer for untrusted input,
windowed-sinc resampling, whisper's log-mel spectrogram, an inverse STFT,
energy-based voice activity detection, and MP3 (Layer III) and AAC-LC
encoders.

**Status:** stable. **Requires:** NURL 0.106.0 or later.

## Install

As a program:

```sh
nurlpkg install audio
```

As a library:

```toml
[dependencies]
audio = "^0.9.3"
```

There is no single entry file; import the modules you use:

```nurl
$ `deps/audio/src/wav.nu`
$ `deps/audio/src/resample.nu`
$ `deps/audio/src/mel.nu`
$ `deps/audio/src/vad.nu`
$ `deps/audio/src/mp3.nu`
$ `deps/audio/src/aac.nu`
$ `deps/audio/src/istft.nu`
```

No dependencies beyond the standard library (`std/fft` among them).

## Example

```text
$ audio info speech.wav
wav — 44100 Hz, 1 ch, 16 bit, 132300 frames (3 s)
$ audio resample speech.wav speech16k.wav --rate 16000
$ audio mel speech16k.wav -o mel.f32
mel — 3000 frames x 80 mels → mel.f32
$ audio vad talk.wav
1.78 - 5.2 s
7.78 - 11.2 s
vad — 2 segment(s), 57 % of the audio is speech
$ audio mp3 speech.wav speech.mp3 --bitrate 128
mp3 — 48902 bytes at 128 kbit/s → speech.mp3
```

```nurl
$ `stdlib/core/io.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `deps/audio/src/wav.nu`
$ `deps/audio/src/resample.nu`
$ `deps/audio/src/mel.nu`

@ main → i {
    ?? ( wav_read `speech.wav` ) {
        T w → {
            : ( Vec f ) mono ( wav_mono w )
            : ( Vec f ) x16 ( resample mono . w rate 16000 )
            // 30 s of 80-band whisper log-mel: 3000 frames × 80, row-major
            : ( Vec f ) mel ( log_mel_whisper_padded x16 480000 400 160 80 16000 )
            ^ 0
        }
        F e → { ( nurl_eprintln ( string_data e ) ) ^ 1 }
    }
}
```

## CLI

```text
audio info <file.wav>                         rate, channels, bit depth, duration
audio resample <in.wav> <out.wav> [--rate HZ] windowed-sinc resampling (default 16000)
audio mel <file.wav> [-o FILE] [--mels N]     whisper log-mel (80 bands), raw f32 little-endian (default mel.f32)
audio mel <file.wav> --vocos [--mels N]       the vocos/torchaudio mel instead (100 bands, 24 kHz, 1024/256)
audio vad <file.wav>                          speech segments in seconds, and the speech share
audio mp3 <in.wav> <out.mp3> [--bitrate K]    MP3 at K kbit/s (default 128)
audio aac <in.wav> <out.aac> [--bitrate K]    AAC-LC with ADTS headers at K kbit/s (default 80 a channel)
audio tone <out.wav> [--rate HZ] [--seconds S] a 440 Hz + 1 kHz test signal
```

`mel` and `vad` mix to mono and resample to 16 kHz first (`--vocos`: 24 kHz);
whisper's `mel` covers the first 30 s, zero-padded or trimmed, while the
`--vocos` mel covers the whole recording. `mp3` and `aac` encode the file at
its own sample rate.

## API

`wav.nu`:

| Call | Result |
| --- | --- |
| `( wav_read path )` | `!Wav String`: samples as f32 in [-1, 1], interleaved |
| `( wav_parse bytes )` | `!Wav String`: the same from bytes in memory |
| `( wav_open path )` | `!WavFile String`: the same to be read a piece at a time, for sound longer than memory should hold; `rate`, `channels` and `frames` say what it is |
| `( wav_next file n )` | `!( Vec f ) String`: the next `n` samples of each channel, interleaved; fewer at the end, none after it |
| `( wav_mono w )` | `( Vec f )`: the channels averaged |
| `( wav_write path samples rate channels )` | `!v String`: 16-bit PCM |
| `( wav_encode samples rate channels )` | `( Vec u )`: the 16-bit PCM file as bytes |

`Wav` is `{ samples, channels, rate, bits }`, a plain value.

`resample.nu`: `( resample x from_rate to_rate )` → `( Vec f )`.

`mel.nu`:

| Call | Result |
| --- | --- |
| `( log_mel_whisper x n_fft hop n_mels rate )` | `( Vec f )`: frames × `n_mels`, row-major |
| `( log_mel_whisper_padded x n_total n_fft hop n_mels rate )` | the same for `x` zero-padded (or trimmed) to `n_total` samples, computing only the frames that see `x` |
| `( log_mel_whisper_raw x n_fft hop n_mels rate limit )` | log10 mel energies before whisper's clamp and scaling, at most `limit` frames (`-1`: all) |
| `( log_mel_vocos x n_fft hop n_mels rate )` | `ln(max(mel(\|STFT\|), 1e-5))` with HTK filters, no frame dropped |
| `( mel_filters n_fft n_mels rate f_min f_max )`, `( mel_filters_htk … )` | the filter bank, `n_bins` × `n_mels` |
| `( stft_power plan x window n_fft hop )` | `\|STFT\|²`, frames × `n_fft/2+1` |
| `( hann_periodic n )`, `( reflect_pad x pad )`, `( pad_or_trim x n )` | the building blocks |
| `( hz_to_mel_slaney f )`, `( mel_to_hz_slaney m )`, `( hz_to_mel_htk f )`, `( mel_to_hz_htk m )` | scale conversions |

`istft.nu`: `( istft_center re im n_fft hop frames )` → `( Vec f )`, the
inverse of a centred STFT (`re` and `im` frames × `n_fft/2+1`); the result is
`(frames−1)·hop` samples.

`vad.nu`:

| Call | Result |
| --- | --- |
| `( vad_default_opts )` | `VadOpts { margin_db 6.0, min_speech_ms 250, min_silence_ms 400, pad_ms 200 }` |
| `( vad_segments x rate opts )` | `( Vec VadSeg )`: `[start, end)` in samples |
| `( vad_voiced_samples segs )` | `i`: samples inside segments |
| `( vad_extract x segs max_gap )` | `( Vec f )`: the segments joined, keeping at most `max_gap` samples between them (0 joins them directly) |
| `( vad_extract_runs x segs max_gap runs )` | the same, appending to `runs` one `VadRun { cond, orig, len }` per kept stretch |
| `( vad_map_sample runs s )` | `i`: a sample position in the extracted audio, mapped to the original |
| `( vad_stream_new rate opts )` | `VadStream` for live audio |
| `( vad_stream_push st x )` | feeds samples |
| `( vad_stream_poll st )`, `( vad_stream_seg st )`, `( vad_stream_take st )` | whether a segment has closed; that segment; its audio |
| `( vad_stream_flush st )` | closes an open segment at the end of input |

`mp3.nu`: `( mp3_encode samples rate channels bitrate )` →
`!( Vec u ) String`, samples f32 in [-1, 1], interleaved for stereo.

`aac.nu`:

| Call | Result |
| --- | --- |
| `( aac_encoder rate channels kbps )` | `!AacEncoder String`: 32000, 44100 or 48000 Hz, 1 or 2 channels, 32 to 160 kbit/s for each |
| `( aac_push e samples out sizes )` | takes any number of samples in [-1, 1], interleaved; whole access units go to `out` (`( Vec u )`), the bytes of each to `sizes` (`( Vec i32 )`) |
| `( aac_finish e out sizes )` | the units that are left; the units then hold every sample and the delay |
| `( aac_config e )` | `( Vec u )`: the AudioSpecificConfig, as an MP4's `esds` wants it |
| `( aac_delay e )` | `i`: samples a player drops at the start, 1024 |
| `( aac_adts e size )` | `( Vec u )`: the 7-byte ADTS header that makes a unit of `size` bytes part of a bare `.aac` |

A unit is 1024 samples of each channel.

```nurl
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `deps/audio/src/aac.nu`

// The size of a second of silence.
@ silence → !i String {
    : ~ AacEncoder e \ ( aac_encoder 48000 2 160 )
    : ( Vec u ) units ( vec_new [u] )
    : ( Vec i32 ) sizes ( vec_new [i32] )
    ( aac_push e ( vec_zeroed [f] 96000 ) units sizes )
    ( aac_finish e units sizes )
    ^ @ !i String { T ( vec_len [u] units ) }
}
```

A `VadStream` is a handle released by its last owner; `Wav`, segment lists
and the encoder's output are plain values. `wav_free` and `vad_stream_free`
are optional early releases.

## Behaviour

**WAV.** The reader walks the RIFF chunks with a bounded cursor. A chunk size
that runs past the end of the file, a `data` chunk longer than the bytes
after it, a sample rate or channel count of 0, an unsupported bit depth or a
truncated header is an error. The sample count is taken from the `data`
chunk's length only after that length is checked against the bytes in the
file, so it never exceeds the samples the file holds; each sample is decoded
to an 8-byte float (eight times the data of an 8-bit file). Supported: 8-bit unsigned, 16/24/32-bit signed PCM, 32/64-bit IEEE
float, plain or `WAVE_FORMAT_EXTENSIBLE`.

**Resampling** uses a Hann-windowed sinc kernel band-limited to the lower of
the two Nyquist frequencies, so downsampling does not fold content above the
new Nyquist frequency back into the band. The tests resample a 12 kHz tone
from 44.1 to 16 kHz and fail if its alias at 4 kHz is louder than −60 dB
relative to the spectrum's peak.

**Whisper's mel** follows transformers' `WhisperFeatureExtractor`:

| Step | Value |
| --- | --- |
| window | periodic Hann, `0.5·(1 − cos(2πn/N))` |
| padding | reflect by `n_fft/2`, so frame *k* is centred on sample *k·hop* |
| mel scale | Slaney: linear below 1 kHz, logarithmic above |
| filters | Slaney-normalised, `2/(f[k+2] − f[k])` |
| output | drop the last frame, `log10`, floor at `max − 8`, then `(x + 4)/4` |

The 400-point frames go through `std/fft`'s mixed-radix transform, and a
real input of even length is computed as a half-length complex transform.

**Voice activity detection** is an energy detector: frame energy over 30 ms
windows every 10 ms, a noise floor at the 10th percentile of the recording's
own frame energies, speech where the energy stays `margin_db` above the floor
for `min_speech_ms`, gaps shorter than `min_silence_ms` bridged, and `pad_ms`
kept on each side.

**MP3** is MPEG-1, MPEG-2 and MPEG-2.5 Layer III at the nine sample rates
the format defines (32/44.1/48, 16/22.05/24 and 8/11.025/12 kHz), mono or
stereo, constant bitrate: polyphase analysis filterbank, 18-point MDCT with
alias reduction, a step-size search that fills the frame, and Huffman coding
of the big-values and count1 regions. A sample rate or bitrate the MPEG
version does not allow is an error naming the allowed values.

**AAC** is the Low Complexity profile. Each unit is one block of 1024 lines,
or eight of 128 in up to four groups where a sound begins suddenly, sine
windows on both. A band's noise is held below a threshold: 29 dB under the
band itself, raised by its neighbours, never below the threshold in quiet.
All bands are then given more or less noise together until the unit has its
bits. Units vary around the bitrate within the decoder's buffer (6144 bits a
channel); silence and very simple sounds take less than was asked for. What
lies above a frequency that goes with the bitrate, 11 kHz at 32 kbit/s a
channel to 22 kHz at 160, is left out.

## Limits

- The voice activity detector reacts to loudness, not to voice: a door
  slamming counts as speech, and speech under noise louder than the margin
  is missed.
- The MP3 encoder has no psychoacoustic model: no scalefactors (every band
  gets the same step size), long blocks only, no joint stereo, no variable
  bitrate.
- The AAC encoder has no temporal noise shaping, no intensity stereo and no
  noise substitution, and no HE-AAC for low bitrates.
- `wav_write` and `wav_encode` write 16-bit PCM only.
- The resampler works on whole buffers; there is no streaming resampler.

## Tests

`./tests/audio_test.sh` checks WAV round trips at every bit depth and six
malformed files; the resampler's rejection of an out-of-band tone; the
log-mel against an independent numpy reference (`tests/mel_ref.py`) and,
when `transformers` is importable, against `WhisperFeatureExtractor`;
`log_mel_whisper_padded` against padding first, bit for bit; voice activity
detection on synthetic bursts and on noise only; and MP3 output at all nine
rates, mono and stereo, by walking the frame headers
(`tests/mp3_frames.py`) and, when `ffmpeg` is installed, by decoding a file
back and comparing waveforms. AAC has to be the same bytes however the
samples were cut up; with `ffmpeg`, streams at all rates, channel counts and
bitrates are decoded and held against what went in (`tests/aac_check.py`). It needs `python3` with `numpy`.
