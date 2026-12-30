# Commodore 64 emulator — in pure NURL

A MOS 6510 (Commodore 64) emulator written in NURL, built the same way as
the [Game Boy emulator](../gameboy): one engine in
`core.nu`, shared by a native CLI and a WebAssembly browser front-end.

## What it does

**CPU: passes [Klaus Dormann's `6502_functional_test`][klaus].** It has the
full documented 6510/6502 instruction set: every addressing mode, exact
N/V/Z/C flag semantics, the NMOS **decimal-mode** ADC/SBC, the JMP
(`$nnnn`) page-wrap bug, BRK/RTI, and all branches:

```
PASS — reached success trap at $3469 after 30646177 instructions
```

The functional test is a 64 KiB memory image whose entry is `$0400`; each
pass/fail point is a `JMP *` self-loop ("trap"). The runner single-steps
until the PC stops advancing and reports the trap address. `$3469` is the success trap for the standard build.

**Machine: boots to the BASIC `READY.` prompt.** With the stock KERNAL /
BASIC / CHARGEN ROMs loaded, the emulator does the full power-on sequence
— RAM test, I/O init, KERNAL vectors, screen editor — and lands at the
prompt, cursor blinking, ready for input:

```
    **** COMMODORE 64 BASIC V2 ****
 64K RAM SYSTEM  38911 BASIC BYTES FREE
READY.
```

This exercises the **PLA banking** (`$0001` CPU port → KERNAL/BASIC/CHARGEN
+ I/O), **CIA1** (the Timer-A jiffy IRQ that drives the cursor + keyboard
scan, and the keyboard matrix itself), the CPU **IRQ dispatch**, and a
**VIC-II** text renderer.

## Build & run

```sh
./nurl.sh examples/c64/c64.nu examples/c64/c64

# CPU test (optional 2nd arg = instruction budget, default 200M):
./examples/c64/c64 examples/c64/roms/6502_functional_test.bin

# Boot to BASIC and dump the text screen (optional 5th arg = frames):
./examples/c64/c64 --boot roms/kernal-901227-03.bin roms/basic-901226-01.bin roms/chargen-901225-01.bin

# Load + run a .prg, or auto-run the first program on a .d64:
./examples/c64/c64 --prg <kernal> <basic> <chargen> game.prg
./examples/c64/c64 --d64 <kernal> <basic> <chargen> disk.d64
```

`tests/core_test.nu` feeds the core damaged disk images; it needs no ROM:

```sh
./nurl.sh examples/c64/tests/core_test.nu /tmp/c64_test && /tmp/c64_test
```

## Fetching the test ROM

Klaus Dormann's tests are freely redistributable but are **not** committed
here (see `.gitignore`). Fetch the prebuilt binary into `roms/`:

```sh
mkdir -p examples/c64/roms
curl -fsSL \
  https://github.com/Klaus2m5/6502_65C02_functional_tests/raw/master/bin_files/6502_functional_test.bin \
  -o examples/c64/roms/6502_functional_test.bin
```

The KERNAL / BASIC / CHARGEN ROMs needed to boot to the `READY.` prompt
are Commodore copyright and are **not** redistributed here — supply your
own. The VICE distribution ships them; the filenames above are the stock
images (`kernal-901227-03`, `basic-901226-01`, `chargen-901225-01`).

For the browser demo, drop the three files into
`nurlapi/static/c64roms/` as `kernal.bin` / `basic.bin` / `chargen.bin`
(this directory is git-ignored), or use the page's file pickers — it
prompts for them if they aren't served.

## Design notes

* **State as module globals.** Registers (`ra` `rx` `ry` `sp` `pc` `rp`),
  the cycle counter and the chips' counters are plain integers in mutable
  globals — the natural shape for a single machine.
* **Memory as checked slices.** A `C64Mem` owns every block (RAM, ROMs,
  register files, frame buffers, the audio ring, the disk image) and a
  `C64`, passed to every function that reaches memory, views them. Each
  access is checked; an index the emulated program chooses is masked to its
  block first. The core and the native front-end have no `unsafe` function;
  the browser front-end has one per kind of host call.
* **PLA banking through `rd8` / `wr8`.** The `$0001` CPU port (bits 0-2:
  LORAM / HIRAM / CHAREN) selects whether `$A000` sees BASIC ROM, `$E000`
  sees KERNAL ROM, and `$D000` is I/O / CHARGEN / RAM. Writes always fall
  through to the RAM beneath any ROM. When the ROMs aren't loaded the map
  collapses to flat RAM (`g_banked = 0`) so the CPU test still sees a
  plain 64 KiB image.
* **Chips layered on the I/O window.** `io_read` / `io_write` dispatch
  `$D000-$DFFF` to the VIC-II register file, SID, the 1 K colour RAM, and
  the two CIAs (full Timer-A/B down-counters + interrupt control). CIA1's
  Timer-A underflow raises the **IRQ** the KERNAL services 60×/s and scans
  the keyboard matrix; CIA2's output and the RESTORE key drive the **NMI**,
  so RUN/STOP+RESTORE warm-resets the machine.
* **Raster interrupts + per-scanline colour.** The raster counter latches
  `$D019` when it hits the `$D012`/`$D011`-bit-8 compare line; if `$D01A`
  enables it the CPU vectors through `$FFFE` (→ the program's `$0314`
  handler). Because a program can change `$D020`/`$D021` mid-frame, the
  renderer snapshots the border + background colour **per scanline**, so
  raster splits and colour bars appear. Sprites and character
  cells are still rasterised once per frame from the final VRAM state.
* **Hardware sprites.** All 8 sprites: 9-bit X, hi-res and multicolour
  data, per-sprite colour, X/Y expansion, drawn 7→0 so sprite 0 wins.
  Sprite-to-background priority ($D01B) is honoured via a per-pixel
  foreground mask the character/bitmap renderer fills in. The same pass
  records a per-pixel sprite-coverage mask, so **collisions** — sprite↔
  sprite ($D01E) and sprite↔background ($D01F) — are latched each frame
  (and raise their $D019 IRQ sources), which is how games do hit-testing.
* **All VIC display modes.** Standard + multicolour text, and hi-res
  (320×200) + multicolour (160×200) bitmap, selected per frame from
  `$D011`/`$D016`. Colours are sourced exactly as the chip does (text:
  colour RAM; bitmap: the video-matrix nibbles + colour RAM for MC `11`).
* **SID (6581).** Three voices with 24-bit phase accumulators, triangle /
  sawtooth / pulse / noise (LFSR) waveforms, full ADSR envelopes (the
  attack/decay/release rate tables + exponential decay), per-voice gating,
  and the master-volume mix. Voices routed through the filter ($D417) feed
  a Chamberlin **state-variable filter** (fixed-point) whose LP/BP/HP taps
  are selected by $D418, with an 11-bit cutoff and 4-bit resonance. The
  output is resampled from the ~1 MHz SID clock to 48 kHz and handed to Web
  Audio through the same packed-stereo ring the Game Boy APU uses. The
  voice-to-voice **hard sync** (a voice's accumulator is zeroed when the
  previous voice overflows) and **ring modulation** (the triangle's fold
  bit XORed with the previous voice's MSB) are wired as on the chip.
* **`.d64` as a virtual drive 8.** Rather than emulating the 1541's own
  6502, the CBM DOS filesystem is parsed directly (BAM, directory, and the
  track/sector chains) and the KERNAL LOAD routine is trapped at `$F4A5`:
  `LOAD"NAME",8` / `LOAD"*",8,1` serve the file straight from the image,
  and `LOAD"$",8` synthesises the classic directory BASIC program. Dropping
  a `.d64` auto-runs its first program.
* **Exact integer semantics.** Every value is masked to its width
  (`& 0xFF` / `& 0xFFFF`) and every flag is computed explicitly `op_adc` / `op_sbc` implement the full
  NMOS decimal-mode algorithm (the decimal correction sets A and C while
  N and V come from the signed intermediate and Z from the binary sum).
* **The JMP indirect bug.** `($nnnn)` fetches its high byte from the same
  page when the pointer sits on a `$xxFF` boundary — reproduced in
  `a_ind`, and checked by the functional test.

## WebAssembly browser demo

The emulator also runs in the browser, wired into the playground at
**`/c64demo`**. Two front-ends share `core.nu`:

* **`c64.nu`** — the native CLI above.
* **`c64_wasm.nu`** — a `wasm32-wasi` build that renders the 384×272
  framebuffer to a `<canvas>` through `stdlib/ext/canvas.nu`, pulls the
  three ROM banks + the live 8×8 keyboard matrix from the host, and runs
  one `run_one_frame` per displayed frame.

### Building the wasm

`c64_wasm_full.nu` is `core.nu` + `c64_wasm.nu` concatenated into one file
(the API's `/build_wasm` compiles a single source). Run `./genwasm.sh`
after editing either part, then build **at -O2**:

```sh
./examples/c64/genwasm.sh
curl -s localhost:8000/build_wasm -H 'content-type: application/json' \
  -d "{\"source\":$(python3 -c 'import json;print(json.dumps(open("examples/c64/c64_wasm_full.nu").read()))'),\"opt\":\"-O2\"}" \
  | python3 -c 'import sys,json,base64;open("nurlapi/static/c64.wasm","wb").write(base64.b64decode(json.load(sys.stdin)["wasm_base64"]))'
```

## What it does not emulate

- the 6581 cutoff-curve table and the ADSR delay bug;
- badlines and cycle-exact VIC timing;
- writing to a `.d64` (SAVE), the REU and cartridges.

[klaus]: https://github.com/Klaus2m5/6502_65C02_functional_tests
