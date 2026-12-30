# Game Boy (DMG) emulator — in pure NURL

A cycle-aware Sharp LR35902 (Game Boy) emulator written in NURL. The CPU
core is validated against [Blargg's `cpu_instrs` test ROMs][blargg].

## What it does

**CPU: passes the 11 Blargg `cpu_instrs` tests.** It has every opcode and
CB-prefix instruction, exact Z/N/H/C flag semantics, DAA, the EI/DI/IME
interrupt-enable delay, HALT (and the HALT bug), and the DIV/TIMA timer.

HALT-bug edges (Pan Docs): the PC-replay applies to the next *sequential*
fetch only, so an interrupt dispatch cancels it and must not replay the
handler's first instruction. `EI` immediately before `HALT` with an interrupt
already pending is *not* the halt bug: the interrupt is serviced normally with
the HALT's own address as the return address.

The test ROMs report their results over the serial port (`0xFF01`/
`0xFF02`); the emulator captures that stream and looks for `Passed` /
`Failed`.

## Build & run

```sh
./nurl.sh examples/gameboy/gb.nu examples/gameboy/gb
./examples/gameboy/gb nurlapi/static/gameboy_roms/cpu_instrs.gb
# optional 2nd arg = instruction budget (default 300M)
./examples/gameboy/gb nurlapi/static/gameboy_roms/10-bit_ops.gb 150000000
```

`tests/core_test.nu` covers what no test ROM reaches (a ROM without a header,
STAT with the LCD off, the highest MBC5 banks):

```sh
./nurl.sh examples/gameboy/tests/core_test.nu /tmp/gb_test && /tmp/gb_test
```

## Fetching the single test ROMs

`nurlapi/static/gameboy_roms/` holds the ROMs the browser demo offers, the
combined `cpu_instrs.gb` among them. The eleven single tests go into `roms/`,
which git ignores:

```sh
mkdir -p examples/gameboy/roms && cd examples/gameboy/roms
BASE="https://github.com/retrio/gb-test-roms/raw/master/cpu_instrs/individual"
for t in 01-special 02-interrupts "03-op%20sp,hl" "04-op%20r,imm" \
         "05-op%20rp" 06-ld%20r,r "07-jr,jp,call,ret,rst" \
         "08-misc%20instrs" "09-op%20r,r" "10-bit%20ops" "11-op%20a,(hl)"; do
  curl -fsSL "$BASE/$t.gb" -o "$(echo "$t" | sed 's/%20/_/g').gb"
done
```

## Design notes

* **MMU.** A single 64 KiB address space with MBC1, MBC3 and MBC5 bank
  switching. Writes below `0x8000` go to the mapper. The serial
  port, DIV-reset, and the timer are intercepted in `wr8`.
* **State as module globals.** Registers, SP/PC, IME and the chips' counters
  are plain integers in mutable globals — the natural shape for a
  single-machine emulator.
* **Memory as checked slices.** A `GbMem` owns every block (address space,
  cartridge ROM and RAM, frame buffer, audio ring) and a `Gb`, passed to
  every function that reaches memory, views them. Each access is checked; an
  index the emulated program chooses is masked to its block first. The core
  and the native front-ends have no `unsafe` function; the browser front-end
  has one per kind of host call.
* **Exact integer semantics.** Every value is kept masked to its width
  (`& 0xFF` / `& 0xFFFF`) and every flag is computed explicitly
  (half-carry via the low-nibble add, etc.), which is what Blargg's
  tests check.

## PPU (dmg-acid2)

A background / window / sprite renderer is implemented (8×8 and 8×16
objects, X/Y flip, OBJ-to-BG priority, the 10-objects-per-line limit,
OBP0/1 + BGP palettes). Run it with the `--ppu` flag to render N frames
and dump the 160×144 framebuffer as shade digits (0–3), diffable against
the reference image:

```sh
./examples/gameboy/gb nurlapi/static/gameboy_roms/dmg-acid2.gb --ppu 40 > out.txt
```

It renders dmg-acid2 with no pixel different from the reference.

dmg-acid2 is a *raster* test: the ROM rewrites LCDC / SCX / WX / the
tile-data region on 13 specific scanlines (8, 16, 48, 56, 63, 88, 104,
112, 128, 129, 130, 143, 144) via LY=LYC STAT interrupts, whose handler
(`jp hl`) chains to the next via HL. To reproduce it the PPU is a
**per-scanline** renderer: each line is drawn at the end of its 456-dot
period, by which time the line's STAT handler has run (during mode 2) and
set that line's registers. The window has its own internal line counter (not
LY−WY) that resets each frame and advances only on lines where the window is
drawn (WX ≤ 166).

## WebAssembly browser demo

The emulator also runs in the browser. Two front-ends share `core.nu`:

* **`gb.nu`** — the native CLI above.
* **`gb_wasm.nu`** — a `wasm32-wasi` build that renders to a `<canvas>`
  through `stdlib/ext/canvas.nu`, pulls ROM bytes + live joypad state
  from the host (`env.host_rom_size` / `host_rom_byte` / `host_joypad`),
  and runs one `run_one_frame` per displayed frame.

The playground serves it at **`/gameboydemo`**: pick a bundled test ROM or load your own `.gb`, and
play with the arrow keys + Z/X/Enter/Shift. MBC1/3/5 cartridges work.

### Building the wasm

`examples/gameboy/gb_wasm_full.nu` is `core.nu` + `gb_wasm.nu`
concatenated into one file (the API's `/build_wasm` compiles a single
source). Regenerate it after editing either part, then build **at -O2**:

```sh
./examples/gameboy/genwasm.sh
# build via the running API container (startdev.sh), -O2 REQUIRED:
curl -s localhost:8000/build_wasm -H 'content-type: application/json' \
  -d "{\"source\":$(python3 -c 'import json;print(json.dumps(open("examples/gameboy/gb_wasm_full.nu").read()))'),\"opt\":\"-O2\"}" \
  | python3 -c 'import sys,json,base64;open("nurlapi/static/gameboy_gb.wasm","wb").write(base64.b64decode(json.load(sys.stdin)["wasm_base64"]))'
```

## What it does not emulate

- timing finer than a scanline (Blargg's `instr_timing`, mid-scanline effects);
- the Game Boy Color.

[blargg]: https://github.com/retrio/gb-test-roms
