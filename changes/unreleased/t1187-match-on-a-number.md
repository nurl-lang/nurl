### Added

- **nurl-cert translates a match on a number against integer literals, then `_`** (AGORA-1187).
  - The number may be a variable's or one the match computes (`?? % j 3 { … }`).
  - The model does not track numbers, so the arms nest in a chain of choices (`.ite .any`): each literal's arm in order, the default last. Every run of the program is among the model's runs.
  - C.Elab builds the same term (`goImatch`), so such a program's term is the kernel's own (`Cert.elab`).
  - `examples/audio_tone.nu` is now proved in full: 4 of 4 functions, where before its `note_freq` was unsupported (`match arms ['0', …, '7', '_']`).
  - Still left out: a match on a number with no `_` arm (nurlc then runs on past the match), and one with an arm's pattern repeated.
