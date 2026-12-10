# WebAssembly benchmark results — NURL native vs NURL wasm

Generated `2026-12-10T12:27:31Z` by `bench/wasmbench.sh`. **Do not edit by hand** —
the next run overwrites it. The machine-readable form of this same run
is [`results/wasm-x300.json`](results/wasm-x300.json).

**Workload ×300.** Every benchmark below does 300 times its published
work (`BENCH_SCALE` in each source: the iteration count, or the number of
repetitions of the kernel, multiplied before compilation), so process
start-up and module compilation are amortised and the generated code is
what the cells measure. The ×1 report is [`WASMRESULTS.md`](WASMRESULTS.md).

This is the sibling of [`RESULTS.md`](RESULTS.md): same corpus, same
protocol, one axis rotated. `RESULTS.md` asks how fast NURL is against
four other languages; this file asks what **targeting wasm** costs, and
what running that wasm on **NURL's own runtime** costs. Every benchmark
is compiled to a native binary *and* a `wasm32-wasi` module in three
languages, and each module is run on two runtimes — ten timed cells per
row, all gated on printing the same line (section 7).

## Environment

| Item | Value |
|---|---|
| Host | `GitHub Actions ubuntu-latest runner` |
| Kernel | `Linux 7.0.0-1020-azure x86_64` |
| CPU | AMD EPYC 7763 64-Core Processor (4 logical cores) |
| Memory | 16366632 KiB |
| Commit | `30a3c8ad796116e1d08cd195ddf5d077ddc78522` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/48518168245 |
| NURL | `v0.100.0-2-g30a3c8ad7` |
| C | clang version 23.1.5 (https://github.com/llvm/llvm-project 392dfff97d29b59d77e5cac6d4b6ef2585fe7117) |
| Rust | rustc 1.100.1 (20ddd0171 2026-11-25) |

| Component | Value |
|---|---|
| NURL → wasm | `packages/wasmbuilder` (wasmbuilder 0.3.9), built from this repo |
| C → wasm | `zig 0.17.1 cc --target=wasm32-wasi` |
| Rust → wasm | `rustc --target wasm32-wasip1` |
| wasm runtime (reference) | `wasmtime 48.0.2 (e9f1ea232 2026-09-10)` — Cranelift JIT |
| wasm runtime (NURL) | `packages/nwasm` (nwasm 3.1.7 (pure NURL)) — register-allocating JIT, template JIT and interpreter, built from this repo, `NURL_SPLIT=0` (release build; see below) |

| Setting | Value |
|---|---|
| Optimisation | NURL/C `-O2`, Rust `-C opt-level=2`, both targets |
| Workload scale | ×300 — every benchmark's work multiplied by 300 before compilation |
| Timed runs per cell | up to 5, adaptive: as many as fit in 8000 ms |
| Timed compiles per cell | 3 (median) |
| Per-run timeout | 900 s |
| C/Rust on the NURL interpreter | yes |
| Reference runtime cache | **off** (`-C cache=n`) — every cell is decode + compile + run |
| `nwasm` build | `NURL_SPLIT=0` — `nurl.sh` otherwise lowers a large program as one module per core, and ThinLTO cannot import every callee back across a part boundary. `nwasm` is the subject of section 3, and the reference runtime it is measured against is a release build; a split `nwasm` measured 5.0% slower over this corpus. |

## 1. What wasm costs — native vs the same module on a JIT

Whole-process wall clock in milliseconds, start-up included. The `x`
columns are wasm ÷ native for that language: how much slower the *same
source* got by being compiled to wasm and run under a JIT instead of
straight to the machine. Because all three languages appear, the column
answers a question a NURL-only table could not: whether a gap belongs to
NURL's wasm pipeline or to wasm itself.

| Benchmark | NURL native | NURL wasm | x | C native | C wasm | x | Rust native | Rust wasm | x |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| _(floor: empty program)_ | _3.350_ | _12.627_ | _3.8_ | _3.375_ | _12.475_ | _3.7_ | _3.557_ | _42.330_ | _11.9_ |
| `lcg` | 11198.719 | 11244.200 | 1.0 | 11200.413 | 11247.938 | 1.0 | 11192.589 | 11259.441 | 1.0 |
| `packet_classifier` | 16332.086 | 15181.179 | 0.9 | 16330.398 | 15180.540 | 0.9 | 16327.595 | 15186.930 | 0.9 |
| `ring_write` | 12130.377 | 14964.637 | 1.2 | 12128.590 | 14954.690 | 1.2 | 12144.836 | 14995.458 | 1.2 |
| `histogram_bins` | 11327.596 | 14654.987 | 1.3 | 11196.970 | 13556.358 | 1.2 | 11817.427 | 14334.933 | 1.2 |
| `prefix_scan` | 6033.529 | 2565.520 | 0.4 | 5985.668 | 2599.737 | 0.4 | 5975.195 | 2564.522 | 0.4 |
| `binary_search` | 11339.543 | 16867.383 | 1.5 | 10408.436 | 17975.746 | 1.7 | 12702.036 | 18188.290 | 1.4 |
| `sort_window` | 7660.489 | 11526.130 | 1.5 | 18708.068 | 8878.821 | 0.5 | 7473.328 | 8661.131 | 1.2 |
| `bloom_filter` | 4484.131 | 4519.841 | 1.0 | 4947.722 | 4728.356 | 1.0 | 4949.033 | 4304.974 | 0.9 |
| `hash_join` | 7341.560 | 12443.860 | 1.7 | 8367.093 | 10947.594 | 1.3 | 8358.185 | 12310.472 | 1.5 |
| `sieve` | 4739.694 | 6083.725 | 1.3 | 4802.458 | 7574.581 | 1.6 | 4751.021 | 7515.330 | 1.6 |
| `fib` | 7029.261 | 11638.839 | 1.7 | 7899.046 | 12238.185 | 1.5 | 8435.453 | 11462.250 | 1.4 |
| `collatz` | 4851.142 | 7959.512 | 1.6 | 4861.225 | 7975.587 | 1.6 | 4843.196 | 7962.048 | 1.6 |
| `matmul` | 9236.715 | 8899.245 | 1.0 | 9274.546 | 7852.786 | 0.8 | 9278.560 | 7301.749 | 0.8 |
| `json_parse` | 1226.437 | 3227.369 | 2.6 | 2884.742 | 1791.353 | 0.6 | 4322.867 | 3224.523 | 0.7 |
| `nbody` | 11693.430 | 12438.480 | 1.1 | 13216.608 | 11404.997 | 0.9 | 11095.963 | 11480.362 | 1.0 |
| `safe_record_array` | 16365.808 | 21227.068 | 1.3 | 15775.543 | 19922.583 | 1.3 | 19204.533 | 19483.902 | 1.0 |
| `payload_state_machine` | 22127.607 | 54244.121 | 2.5 | 21061.598 | 31249.384 | 1.5 | 21514.020 | 30624.143 | 1.4 |
| `captured_closure_queue` | 30019.768 | 47626.570 | 1.6 | 25207.064 | 42271.667 | 1.7 | 29544.157 | 45158.752 | 1.5 |
| `dynamic_method_mix` | 33771.501 | 63615.584 | 1.9 | 37129.066 | 58426.867 | 1.6 | 34933.537 | 58155.164 | 1.7 |
| `csv_table_pipeline` | 17641.845 | 36898.613 | 2.1 | 28226.006 | 36266.030 | 1.3 | 17600.255 | 31455.381 | 1.8 |
| `chacha20` | 1797.140 | 11244.588 | 6.3 | 10786.360 | 12730.416 | 1.2 | 11209.994 | 12735.298 | 1.1 |
| `poly1305` | 3117.595 | 36530.631 | 11.7 | 5832.829 | 33394.731 | 5.7 | 5816.411 | 39206.211 | 6.7 |
| `blake2b` | 12051.175 | 13631.166 | 1.1 | 19292.719 | 21264.321 | 1.1 | 20110.582 | 26677.705 | 1.3 |
| `sha512` | 13310.846 | 15825.994 | 1.2 | 14445.703 | 16370.511 | 1.1 | 15097.341 | 17217.892 | 1.1 |
| `x25519` | 9059.319 | 84992.837 | 9.4 | 15905.928 | 111700.989 | 7.0 | 15288.106 | 127704.068 | 8.4 |

The floor row matters more here than in `RESULTS.md`. A wasm cell pays
for the runtime compiling the whole module before `_start` runs, and a
NURL module links the entire NURL runtime whatever the program does — so
even the empty program is a ~1 MB module to JIT. Section 2 subtracts that
floor from both ends to show the steady-state ratio.

## 2. The same ratios, with start-up subtracted

Cell minus the floor of its own column, wasm ÷ native. This is the
number to quote for a long-running program, where module compilation is
amortised to nothing; section 1 is the number to quote for a short one,
where it is most of the run.

A `—` means the subtraction has no signal left in it: the floor is more
than half of that cell, so the remainder is a difference of two similar
numbers carrying both their errors. The `no gc` column is the
pre-0.1.4 default relinked with `--no-gc-sections` (section 5); its
floor is big enough that most of its rows land there, which is one of
the reasons it is no longer the default.

| Benchmark | NURL x | NURL no-gc x | C x | Rust x |
|---|---:|---:|---:|---:|
| `lcg` | 1.0 | 1.0 | 1.0 | 1.0 |
| `packet_classifier` | 0.9 | 0.9 | 0.9 | 0.9 |
| `ring_write` | 1.2 | 1.2 | 1.2 | 1.2 |
| `histogram_bins` | 1.3 | 1.3 | 1.2 | 1.2 |
| `prefix_scan` | 0.4 | 0.4 | 0.4 | 0.4 |
| `binary_search` | 1.5 | 1.5 | 1.7 | 1.4 |
| `sort_window` | 1.5 | 1.5 | 0.5 | 1.2 |
| `bloom_filter` | 1.0 | 1.0 | 1.0 | 0.9 |
| `hash_join` | 1.7 | 1.7 | 1.3 | 1.5 |
| `sieve` | 1.3 | 1.2 | 1.6 | 1.6 |
| `fib` | 1.7 | 1.6 | 1.5 | 1.4 |
| `collatz` | 1.6 | 1.6 | 1.6 | 1.6 |
| `matmul` | 1.0 | 1.0 | 0.8 | 0.8 |
| `json_parse` | 2.6 | 2.6 | 0.6 | 0.7 |
| `nbody` | 1.1 | 1.1 | 0.9 | 1.0 |
| `safe_record_array` | 1.3 | 1.3 | 1.3 | 1.0 |
| `payload_state_machine` | 2.5 | 2.4 | 1.5 | 1.4 |
| `captured_closure_queue` | 1.6 | 1.6 | 1.7 | 1.5 |
| `dynamic_method_mix` | 1.9 | 1.9 | 1.6 | 1.7 |
| `csv_table_pipeline` | 2.1 | 2.1 | 1.3 | 1.8 |
| `chacha20` | 6.3 | 6.2 | 1.2 | 1.1 |
| `poly1305` | 11.7 | 11.7 | 5.7 | 6.7 |
| `blake2b` | 1.1 | 1.1 | 1.1 | 1.3 |
| `sha512` | 1.2 | 1.2 | 1.1 | 1.1 |
| `x25519` | 9.4 | 9.4 | 7.0 | 8.4 |

## 3. The pure-NURL runtime (`packages/nwasm`)

The identical modules from section 1, executed by a runtime written in
NURL instead of in Rust: a register-record interpreter with two JIT tiers
on top — a register-allocating JIT, the default on x86-64, and the template
JIT it falls back to (`NURL_NWASM_RJIT=0` keeps the template tier,
`NURL_NWASM_JIT=0` the pure interpreter; metered or shared-memory runs
fall back to the interpreter on their own).
`vs JIT` is the cost of the runtime; `vs native` is the end-to-end
cost of choosing this way to ship. The size of the gap is measured
rather than assumed, per benchmark, so it can be aimed at.

Read the floor row first, because it goes the other way: on a program
that does nothing this runtime *beats* the reference. Nothing surprising
is happening — the reference compiles the whole module before `_start`,
and `nwasm` only decodes it, compiling nothing but what runs. That
crossover is the honest answer to "which runtime should I use": it
depends entirely on how long the guest runs.

Both runtimes side by side first: whole-process wall clock in
milliseconds, each language's module on the reference runtime and on
`nwasm`. The fastest of the six cells in a row is in **bold**.

| Benchmark | NURL on `wasmtime` | NURL on `nwasm` | C on `wasmtime` | C on `nwasm` | Rust on `wasmtime` | Rust on `nwasm` |
|---|---:|---:|---:|---:|---:|---:|
| _(floor: empty program)_ | _12.627_ | _6.934_ | _12.475_ | _**6.112**_ | _42.330_ | _8.122_ |
| `lcg` | 11244.200 | 11223.700 | 11247.938 | **11203.634** | 11259.441 | 11226.707 |
| `packet_classifier` | 15181.179 | 14008.983 | 15180.540 | 14003.484 | 15186.930 | **14003.117** |
| `ring_write` | 14964.637 | **13067.738** | 14954.690 | 13070.635 | 14995.458 | 13084.102 |
| `histogram_bins` | 14654.987 | 11651.249 | 13556.358 | 12145.462 | 14334.933 | **11208.272** |
| `prefix_scan` | 2565.520 | **1878.207** | 2599.737 | 2442.033 | 2564.522 | 1881.098 |
| `binary_search` | 16867.383 | **14196.302** | 17975.746 | 14374.048 | 18188.290 | 15538.537 |
| `sort_window` | 11526.130 | 13311.801 | 8878.821 | 12721.525 | **8661.131** | 12093.399 |
| `bloom_filter` | 4519.841 | **3653.020** | 4728.356 | 3685.297 | 4304.974 | 3710.571 |
| `hash_join` | 12443.860 | **10869.032** | 10947.594 | 11242.216 | 12310.472 | 11272.793 |
| `sieve` | 6083.725 | 6858.187 | 7574.581 | 7020.158 | 7515.330 | **5430.400** |
| `fib` | 11638.839 | 9201.327 | 12238.185 | 9187.095 | 11462.250 | **8491.477** |
| `collatz` | 7959.512 | 7940.191 | 7975.587 | 7936.658 | 7962.048 | **7932.552** |
| `matmul` | 8899.245 | 7818.263 | 7852.786 | **6537.250** | 7301.749 | 6751.041 |
| `json_parse` | 3227.369 | 3624.539 | **1791.353** | 1798.555 | 3224.523 | 4035.703 |
| `nbody` | 12438.480 | 12602.334 | **11404.997** | 11539.386 | 11480.362 | 13193.343 |
| `safe_record_array` | 21227.068 | 21842.635 | 19922.583 | 20927.263 | **19483.902** | 20896.653 |
| `payload_state_machine` | 54244.121 | 58592.379 | 31249.384 | **29777.539** | 30624.143 | 30708.936 |
| `captured_closure_queue` | 47626.570 | 55448.327 | **42271.667** | 45989.950 | 45158.752 | 51158.179 |
| `dynamic_method_mix` | 63615.584 | 75632.333 | 58426.867 | 70914.819 | **58155.164** | 73256.019 |
| `csv_table_pipeline` | 36898.613 | 37431.260 | 36266.030 | 35842.284 | 31455.381 | **30997.121** |
| `chacha20` | 11244.588 | **11169.180** | 12730.416 | 14814.527 | 12735.298 | 15253.687 |
| `poly1305` | 36530.631 | 21419.370 | 33394.731 | 16511.973 | 39206.211 | **16254.321** |
| `blake2b` | **13631.166** | 16582.295 | 21264.321 | 24117.221 | 26677.705 | 30228.470 |
| `sha512` | **15825.994** | 18609.592 | 16370.511 | 17628.372 | 17217.892 | 17905.007 |
| `x25519` | 84992.837 | **42714.809** | 111700.989 | 45102.170 | 127704.068 | 45799.070 |

`nwasm` is faster than the reference runtime on 14 of 25 NURL modules,
15 of 25 C modules and 15 of 25 Rust modules.

The same cells as ratios: `vs JIT` is `nwasm` ÷ the reference runtime
for the same module, `vs native` is the NURL module on `nwasm` ÷ the
native NURL binary.

| Benchmark | NURL on `nwasm` | vs JIT | vs native | C vs JIT | Rust vs JIT |
|---|---:|---:|---:|---:|---:|
| _(floor: empty program)_ | _6.934_ | _0.5_ | _2.1_ | _0.5_ | _0.2_ |
| `lcg` | 11223.700 | 1.0 | 1.0 | 1.0 | 1.0 |
| `packet_classifier` | 14008.983 | 0.9 | 0.9 | 0.9 | 0.9 |
| `ring_write` | 13067.738 | 0.9 | 1.1 | 0.9 | 0.9 |
| `histogram_bins` | 11651.249 | 0.8 | 1.0 | 0.9 | 0.8 |
| `prefix_scan` | 1878.207 | 0.7 | 0.3 | 0.9 | 0.7 |
| `binary_search` | 14196.302 | 0.8 | 1.3 | 0.8 | 0.9 |
| `sort_window` | 13311.801 | 1.2 | 1.7 | 1.4 | 1.4 |
| `bloom_filter` | 3653.020 | 0.8 | 0.8 | 0.8 | 0.9 |
| `hash_join` | 10869.032 | 0.9 | 1.5 | 1.0 | 0.9 |
| `sieve` | 6858.187 | 1.1 | 1.4 | 0.9 | 0.7 |
| `fib` | 9201.327 | 0.8 | 1.3 | 0.8 | 0.7 |
| `collatz` | 7940.191 | 1.0 | 1.6 | 1.0 | 1.0 |
| `matmul` | 7818.263 | 0.9 | 0.8 | 0.8 | 0.9 |
| `json_parse` | 3624.539 | 1.1 | 3.0 | 1.0 | 1.3 |
| `nbody` | 12602.334 | 1.0 | 1.1 | 1.0 | 1.1 |
| `safe_record_array` | 21842.635 | 1.0 | 1.3 | 1.1 | 1.1 |
| `payload_state_machine` | 58592.379 | 1.1 | 2.6 | 1.0 | 1.0 |
| `captured_closure_queue` | 55448.327 | 1.2 | 1.8 | 1.1 | 1.1 |
| `dynamic_method_mix` | 75632.333 | 1.2 | 2.2 | 1.2 | 1.3 |
| `csv_table_pipeline` | 37431.260 | 1.0 | 2.1 | 1.0 | 1.0 |
| `chacha20` | 11169.180 | 1.0 | 6.2 | 1.2 | 1.2 |
| `poly1305` | 21419.370 | 0.6 | 6.9 | 0.5 | 0.4 |
| `blake2b` | 16582.295 | 1.2 | 1.4 | 1.1 | 1.1 |
| `sha512` | 18609.592 | 1.2 | 1.4 | 1.1 | 1.0 |
| `x25519` | 42714.809 | 0.5 | 4.7 | 0.4 | 0.4 |

The C and Rust columns are the control. They are modules this runtime
never saw during development, emitted by two other LLVM frontends; that
they run at all is a correctness result, and that they run at a similar
ratio says the interpreter has no NURL-shaped fast path.

## 4. Artefact size (KiB)

A wasm module carries its own copy of everything it links — wasi-libc,
the language runtime — where a native binary borrows the system one.
These are the bytes that have to be shipped, and (for the two runtimes
above) parsed before the program starts.

Read the wasm columns knowing what each toolchain ships by DEFAULT,
because that is what this table measures and the defaults differ.
Since wasmbuilder 0.3.0 the NURL column is stripped of debug info, which
is what `nurl.sh` has always done natively — the native columns beside it
carry no DWARF either, in any of the three languages. `zig cc` and
`rustc` keep theirs for wasm, and it dominates them: an unstripped NURL
module was 1,126,353 bytes for the empty program, of which 3,070 were
code. So the NURL wasm column is roughly code, and the C and Rust wasm
columns are roughly debug info. Strip all three and they land within a
factor of a few; that comparison is not run here because a benchmark of
shipped artefacts should report what each toolchain actually ships.
Module-load time is unaffected either way — a runtime skips custom
sections — so nothing in sections 1-3 moves with this.

| Benchmark | NURL native | NURL wasm | C native | C wasm | Rust native | Rust wasm |
|---|---:|---:|---:|---:|---:|---:|
| `lcg` | 11 | 25 | 6 | 930 | 4388 | 2137 |
| `packet_classifier` | 11 | 25 | 6 | 930 | 4388 | 2137 |
| `ring_write` | 11 | 25 | 6 | 930 | 4388 | 2137 |
| `histogram_bins` | 11 | 25 | 6 | 930 | 4388 | 2137 |
| `prefix_scan` | 11 | 25 | 6 | 931 | 4388 | 2138 |
| `binary_search` | 12 | 25 | 7 | 931 | 4389 | 2138 |
| `sort_window` | 11 | 25 | 6 | 931 | 4388 | 2138 |
| `bloom_filter` | 11 | 25 | 6 | 931 | 4388 | 2138 |
| `hash_join` | 19 | 27 | 8 | 938 | 4390 | 2140 |
| `sieve` | 12 | 25 | 7 | 931 | 4388 | 2137 |
| `fib` | 11 | 25 | 6 | 930 | 4387 | 2137 |
| `collatz` | 11 | 25 | 6 | 930 | 4387 | 2137 |
| `matmul` | 12 | 25 | 7 | 931 | 4389 | 2138 |
| `json_parse` | 40 | 46 | 10 | 1021 | 4401 | 2168 |
| `nbody` | 13 | 27 | 8 | 934 | 4389 | 2139 |
| `safe_record_array` | 31 | 36 | 7 | 933 | 4389 | 2139 |
| `payload_state_machine` | 26 | 33 | 7 | 936 | 4390 | 2139 |
| `captured_closure_queue` | 36 | 38 | 9 | 939 | 4395 | 2142 |
| `dynamic_method_mix` | 36 | 37 | 9 | 937 | 4393 | 2141 |
| `csv_table_pipeline` | 67 | 68 | 17 | 965 | 4400 | 2148 |
| `chacha20` | 44 | 39 | 7 | 937 | 4389 | 2138 |
| `poly1305` | 38 | 34 | 7 | 935 | 4388 | 2138 |
| `blake2b` | 38 | 42 | 9 | 940 | 4391 | 2140 |
| `sha512` | 36 | 41 | 8 | 936 | 4390 | 2139 |
| `x25519` | 46 | 48 | 39 | 1176 | 4421 | 2192 |

## 5. Dead code — what `--no-gc-sections` would cost

Every NURL module above was linked with `-Wl,--gc-sections`, the
`wasmbuilder` default since 0.1.4: the unreachable part of the NURL
runtime is dropped instead of shipped and JIT-translated for nothing.
The old default, `--no-gc-sections`, exists as an escape hatch for a
closure/table-renumbering hazard that no longer reproduces — a
`--gc-sections` `nurlc.wasm` self-compiles byte-identically under both
runtimes. These rows are the same benchmarks relinked with the escape
hatch, held to the same output, so its price stays a number: what you
pay in bytes and module-load time if you ever have to reach for it.

| Benchmark | Size | Size no-gc | Δ | JIT | JIT no-gc | Δ |
|---|---:|---:|---:|---:|---:|---:|
| _(floor: empty program)_ | _4_ | _381_ | _+9705 %_ | _12.627_ | _177.002_ | _+1302 %_ |
| `lcg` | 25 | 381 | +1433 % | 11244.200 | 11361.919 | +1 % |
| `packet_classifier` | 25 | 381 | +1435 % | 15181.179 | 15380.539 | +1 % |
| `ring_write` | 25 | 382 | +1430 % | 14964.637 | 15113.044 | +1 % |
| `histogram_bins` | 25 | 381 | +1424 % | 14654.987 | 14795.499 | +1 % |
| `prefix_scan` | 25 | 382 | +1410 % | 2565.520 | 2696.779 | +5 % |
| `binary_search` | 25 | 381 | +1423 % | 16867.383 | 16955.766 | +1 % |
| `sort_window` | 25 | 382 | +1410 % | 11526.130 | 11748.097 | +2 % |
| `bloom_filter` | 25 | 382 | +1417 % | 4519.841 | 4664.628 | +3 % |
| `hash_join` | 27 | 384 | +1315 % | 12443.860 | 12575.825 | +1 % |
| `sieve` | 25 | 381 | +1425 % | 6083.725 | 5702.432 | −6 % |
| `fib` | 25 | 381 | +1435 % | 11638.839 | 11761.114 | +1 % |
| `collatz` | 25 | 381 | +1436 % | 7959.512 | 8109.979 | +2 % |
| `matmul` | 25 | 382 | +1410 % | 8899.245 | 9030.190 | +1 % |
| `json_parse` | 46 | 395 | +754 % | 3227.369 | 3414.989 | +6 % |
| `nbody` | 27 | 383 | +1327 % | 12438.480 | 12617.418 | +1 % |
| `safe_record_array` | 36 | 384 | +977 % | 21227.068 | 21409.071 | +1 % |
| `payload_state_machine` | 33 | 384 | +1073 % | 54244.121 | 53027.577 | −2 % |
| `captured_closure_queue` | 38 | 386 | +908 % | 47626.570 | 48951.061 | +3 % |
| `dynamic_method_mix` | 37 | 386 | +936 % | 63615.584 | 63858.770 | +0 % |
| `csv_table_pipeline` | 68 | 404 | +491 % | 36898.613 | 36771.896 | −0 % |
| `chacha20` | 39 | 457 | +1085 % | 11244.588 | 11350.272 | +1 % |
| `poly1305` | 34 | 422 | +1135 % | 36530.631 | 36702.742 | +0 % |
| `blake2b` | 42 | 394 | +828 % | 13631.166 | 13667.353 | +0 % |
| `sha512` | 41 | 391 | +864 % | 15825.994 | 15986.757 | +1 % |
| `x25519` | 48 | 413 | +767 % | 84992.837 | 85063.509 | +0 % |

The cost is almost all fixed, so it is largest where the benchmark
itself is smallest — compare each row against the floor. It is reported
on the JIT and not on the interpreter because the interpreter is
execution-bound, not decode-bound: its floor row in section 3 is a few
tens of milliseconds against cells in the tens of *seconds*, so module
size cannot move it either way.

## 6. Compile time (median, ms)

The NURL wasm build is `wasmbuilder`: `nurlc` emits host LLVM IR, the IR
rewriter retargets it for `wasm32-wasi`, and the toolchain-bundled
`zig cc` links it against wasi-libc and a cached `runtime.wasm.o`. The
column is the whole pipeline, comparable to the NURL native total beside
it and to the C and Rust wasm columns.

| Benchmark | NURL `nurlc` | NURL native | NURL wasm | C native | C wasm | Rust native | Rust wasm |
|---|---:|---:|---:|---:|---:|---:|---:|
| _(floor: empty program)_ | _5.480_ | _76.367_ | _79.812_ | _31.266_ | _44.008_ | _64.822_ | _78.183_ |
| `lcg` | 5.648 | 85.374 | 75.075 | 37.552 | 43.511 | 73.789 | 87.122 |
| `packet_classifier` | 6.097 | 93.460 | 82.266 | 42.670 | 46.777 | 83.630 | 92.710 |
| `ring_write` | 12.722 | 95.214 | 91.265 | 38.228 | 42.849 | 74.798 | 86.332 |
| `histogram_bins` | 12.913 | 98.598 | 93.485 | 40.497 | 44.098 | 76.556 | 89.027 |
| `prefix_scan` | 12.935 | 99.705 | 92.960 | 41.526 | 43.518 | 76.641 | 88.908 |
| `binary_search` | 13.092 | 98.636 | 91.942 | 38.772 | 43.116 | 78.504 | 90.626 |
| `sort_window` | 13.194 | 102.084 | 99.606 | 42.425 | 43.125 | 82.654 | 96.436 |
| `bloom_filter` | 13.906 | 102.863 | 102.050 | 44.304 | 44.417 | 81.430 | 92.922 |
| `hash_join` | 17.344 | 171.376 | 161.082 | 66.976 | 44.068 | 113.157 | 126.535 |
| `sieve` | 12.976 | 101.546 | 92.261 | 46.361 | 43.147 | 88.146 | 96.085 |
| `fib` | 5.931 | 87.978 | 78.767 | 39.455 | 46.658 | 75.102 | 87.711 |
| `collatz` | 5.949 | 87.027 | 79.211 | 38.166 | 43.228 | 73.392 | 85.647 |
| `matmul` | 13.538 | 105.116 | 97.477 | 46.941 | 43.031 | 96.118 | 104.834 |
| `json_parse` | 46.462 | 374.241 | 346.264 | 70.160 | 43.649 | 176.508 | 160.601 |
| `nbody` | 15.081 | 111.201 | 119.451 | 57.587 | 43.261 | 99.867 | 107.499 |
| `safe_record_array` | 16.471 | 240.157 | 139.390 | 47.911 | 44.627 | 100.006 | 111.382 |
| `payload_state_machine` | 25.590 | 219.721 | 161.555 | 49.850 | 43.072 | 103.414 | 109.462 |
| `captured_closure_queue` | 20.435 | 274.846 | 172.950 | 54.669 | 43.024 | 129.797 | 128.030 |
| `dynamic_method_mix` | 19.256 | 271.593 | 171.498 | 52.672 | 43.362 | 120.510 | 121.966 |
| `csv_table_pipeline` | 82.912 | 623.076 | 580.745 | 145.321 | 43.656 | 255.139 | 260.763 |
| `chacha20` | 68.901 | 582.859 | 859.026 | 65.835 | 44.748 | 118.084 | 131.031 |
| `poly1305` | 55.815 | 403.892 | 430.024 | 71.525 | 43.563 | 124.886 | 136.198 |
| `blake2b` | 34.569 | 380.155 | 283.355 | 64.461 | 43.448 | 130.474 | 138.519 |
| `sha512` | 34.406 | 403.629 | 278.487 | 61.565 | 47.317 | 123.686 | 129.554 |
| `x25519` | 49.397 | 1342.293 | 879.819 | 574.184 | 44.561 | 652.257 | 672.534 |

## 7. Correctness gate

Each row is timed only when all ten cells print the same line as the
native NURL binary. The interpreter is inside the gate, not beside it:
a runtime that gets the wrong answer quickly is not a fast runtime.

| Benchmark | Output | Verdict |
|---|---|---|
| `lcg` | `-1226497962176115656` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `packet_classifier` | `2462986371` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `ring_write` | `5626421774843711691` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `histogram_bins` | `7370756466` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `prefix_scan` | `3281681685` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `binary_search` | `2207568789` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `sort_window` | `5465279453` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `bloom_filter` | `705779661` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `hash_join` | `0` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `sieve` | `199373700` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `fib` | `2768239500` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `collatz` | `704` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `matmul` | `117964714` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `json_parse` | `6000` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `nbody` | `4595259552488757381` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `safe_record_array` | `5653786785231687554` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `payload_state_machine` | `2032895883230250981` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `captured_closure_queue` | `5692881218510219471` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `dynamic_method_mix` | `8717292098921376902` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `csv_table_pipeline` | `358538211080478995` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `chacha20` | `6829235544412143774` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `poly1305` | `3185392352052989010` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `blake2b` | `2447936398681434931` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `sha512` | `5721417887030972397` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `x25519` | `6447182163740088706` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |

## 8. Reading the numbers

* Sections 1 and 3 are whole-process wall clock, so a cell near its
  column's floor is mostly start-up — and on wasm, start-up includes the
  runtime ingesting the module. Section 2 is where the steady-state
  throughput ratio lives.
* Every cell in a row computes the same thing, but not necessarily with
  the same machine code. LLVM optimises for wasm and for x86-64
  differently: wasm has no flags register, no `cmov`, and a JIT compiling
  at load time cannot spend the time an offline `-O2` does. A ratio above
  1 is that difference, not lost work.
* The three languages share a corpus but not a runtime. A NURL module
  carries NURL's allocator and string machinery; a Rust module carries
  Rust's; a C module carries almost nothing. Section 4 is that difference
  in bytes, and part of the floor row is the same difference in time.
* The reference runtime's compiled-module cache is off. Its CLI enables
  that cache by default, which would make a cell mean "Cranelift ran" or
  "Cranelift did not run" depending on what happened to be in
  `~/.cache/wasmtime` — including across the floor row, whose whole job is
  to be subtracted from the others. Off, both runtimes are measured doing
  the same work: read the module, translate it, run it. A deployment that
  keeps the cache (or precompiles with `wasmtime compile`) pays the floor
  once instead of every run — section 2 is the number that survives that.
* `json_parse` reads `bench/data.json`, so every wasm run gets a `--dir .`
  preopen. The other rows pay the same preopen cost and need nothing from
  it, which keeps the column internally comparable.
* Wall clock on a machine that was not quiesced drifts a few per cent
  between runs, and more on a shared CI runner. Compare deltas between
  runs of the same workflow, not absolutes across machines.
