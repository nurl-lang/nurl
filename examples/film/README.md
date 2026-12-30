# Prove it — a film made by NURL programs

77 seconds, 4,620 frames, 1080 × 1920. There is no camera, no video editor
and no animation tool behind it: every picture, every note and the narrator's
voice are worked out by the NURL programs in this directory.

| Program | Lines | What it computes |
|---|---:|---|
| [`film.nu`](film.nu), with its scenes `s_*.nu` | 2,059 | the pictures: 60 frames a second, in linear light, with motion blur and glow |
| [`kit.nu`](kit.nu), [`gfx.nu`](gfx.nu), [`font.nu`](font.nu) | 1,667 | what the scenes draw with: anti-aliased paths, a camera, particles, blur, a TrueType reader |
| [`sound.nu`](sound.nu) | 645 | the soundtrack: synthesiser, drums, reverb, the mix and the limiter |
| [`voice/`](voice/voice.nu) | 3,303 | the narrator: runs the Kokoro-82M speech model from its ONNX file |

## What is and is not NURL

- **The pictures.** Every pixel comes out of `film.nu` as raw RGB. The Game Boy
  in it is not a clip: `film.nu` imports the emulator of
  [`../gameboy`](../gameboy/README.md) and plays the game itself.
- **The sound.** Every sample comes out of `sound.nu`. The film reads the notes
  it draws from the ones `sound.nu` played.
- **The voice.** Every calculation of the model runs in NURL. The weights are
  [Kokoro-82M](https://huggingface.co/hexgrad/Kokoro-82M)'s (Apache-2.0), and the
  text was turned into phonemes beforehand with espeak: `voice/script.txt` holds
  the result.
- **The file.** `ffmpeg` packs the finished frames and samples into an `.mp4`
  (H.264, AAC). It draws and mixes nothing.
- **Unchecked code.** The renderer, the synthesiser and the voice work on raw
  buffers, in `raw` functions that each say what they rest on (`// SAFETY:`).
  So this directory is no example of a program that can be certified. The Game
  Boy ([`gb.nu`](gb.nu)) is checked code, and so is the program the film
  certifies, [`../gameoflife.nu`](../gameoflife.nu).

## Make it

```sh
./make.sh voice model.onnx af_heart.bin   # about a minute
./make.sh sound                           # about 3 seconds
./make.sh film                            # about 10 minutes on 4 cores
./make.sh still 60 frame.png              # one frame, at second 60
```

`nurl` has to be on `PATH`, and `ffmpeg` for the packing. The voice model is the
timestamped export of Kokoro-82M: `onnx/model.onnx` and `voices/af_heart.bin` of
[onnx-community/Kokoro-82M-v1.0-ONNX-timestamped](https://huggingface.co/onnx-community/Kokoro-82M-v1.0-ONNX-timestamped).

`timeline.txt` is the clock all three share: when each phrase starts, and when
each word is spoken. Captions, cuts and drum hits are placed by it.

## Where its claims come from

| In the film | Source |
|---|---|
| the refused program and its message | what `nurl` 0.107.1 prints for that program, cut at the … |
| the certificate | `nurl --certify` of [`../gameoflife.nu`](../gameoflife.nu), its claims shortened |
| 10,266 theorems | the count of [`../../formal`](../../formal/README.md) on nurl-lang.org, 30 December 2026 |
| the race and the table | [`bench.nu`](bench.nu), the published run of 30 December 2026: the race shows `lcg`, whole-process medians. "Matches" is within 3 % of the faster of C and Rust. Over the ten most recent published runs that held for 21 to 23 of the 25 |
| the language model's answer | `nurllama` with Qwen2.5 0.5B, greedy, given `Q: What makes good software? A:` |
| the machine without an operating system | `nurl_build_unikernel` on play.nurl-lang.org: a 296 KB image and its console |
| six open holes | [`../../docs/LIMITATIONS.md`](../../docs/LIMITATIONS.md) at 0.107.1 |

## Credits

Fonts: Inter Tight and JetBrains Mono, SIL Open Font License
([`assets/`](assets/OFL-Inter.txt)). Game: Tobu Tobu Girl by Tangram Games.
Voice model: Kokoro-82M by hexgrad.
