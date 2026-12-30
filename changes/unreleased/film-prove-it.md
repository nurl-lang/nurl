### Added

- **`examples/film`: a film made by NURL programs.** 77 seconds, 4,620 frames:
  the pictures (paths, a TrueType reader, particles, blur, a Game Boy that
  runs in the scene), the soundtrack (synthesiser, drums, reverb, mix) and the
  narrator (the Kokoro-82M speech model, run from its ONNX file) are all
  worked out in NURL; `ffmpeg` only packs the result into a file.

### Changed

- **nurl-lang.org opens with what NURL is for.** The homepage starts with the
  film, a prompt to hand to a coding agent, and a refused program beside its
  message and a certificate. The README opens the same way, and the agent
  skill explains `nurl --certify` and how to report a claim's status.
