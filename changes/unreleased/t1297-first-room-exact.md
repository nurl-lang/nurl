### Changed

- **nurlc: an engine vector's first room is exactly what it asks for** (at least 8 words), then doubling (AGORA-1297 follow-up). #2923 added a quarter more on top, which raised self-compile's peak memory by 656 KB without saving a later growth. Measured under `setarch -R` against the compiler before AGORA-1275, built the same way:
  - self-compile: 184,572 KB, against 185,228 KB before this change and 184,696 KB at the baseline;
  - `fat_fs`: 12,304 KB, unchanged;
  - instructions: −0.03 % on self-compile, −0.01 % on `fat_fs`.
