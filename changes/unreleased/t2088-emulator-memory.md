### Changed

- **examples/c64 and examples/gameboy are checked code** (AGORA-2088). The
  machine's memory is held by Vecs and reached through slices; 154 functions
  that needed `unsafe` are 16, all of them calls to the web page around the
  emulator. `tools/check_examples.sh` builds and runs an example's own tests.

### Fixed

- **The emulators' reads and writes outside a buffer** (AGORA-2088): a `.d64`
  whose sector chain loops crashed the C64, a last sector that uses no byte
  gave a file a negative length, and a Game Boy ROM shorter than its header,
  or a short or wrong state file, was read past its end.
- **The Game Boy's STAT register** reports mode 0 while the LCD is off.
