# WebAssembly benchmark results — NURL native vs NURL wasm

Generated `2026-12-12T14:30:14Z` by `bench/wasmbench.sh`. **Do not edit by hand** —
the next run overwrites it. The machine-readable form of this same run
is [`results/wasm-x600.json`](results/wasm-x600.json).

**Workload ×600.** Every benchmark below does 600 times its published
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
| CPU | AMD EPYC 9V74 80-Core Processor (4 logical cores) |
| Memory | 16366636 KiB |
| Commit | `bf37bb76564d67a27126fbcafbf96bf238fa0437` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/48961552485 |
| NURL | `v0.101.0-21-gbf37bb765` |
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
| Workload scale | ×600 — every benchmark's work multiplied by 600 before compilation |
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
| _(floor: empty program)_ | _3.355_ | _11.322_ | _3.4_ | _3.055_ | _8.401_ | _2.7_ | _3.150_ | _27.619_ | _8.8_ |
| `lcg` | 19640.043 | 19668.254 | 1.0 | 19640.779 | 19663.915 | 1.0 | 19636.038 | 19658.816 | 1.0 |
| `packet_classifier` | 28647.656 | 26630.195 | 0.9 | 28652.249 | 26637.446 | 0.9 | 28650.716 | 26632.118 | 0.9 |
| `ring_write` | 21289.163 | 26220.321 | 1.2 | 21282.571 | 26215.934 | 1.2 | 21280.284 | 26220.314 | 1.2 |
| `histogram_bins` | 19880.770 | 25876.809 | 1.3 | 19869.869 | 23704.724 | 1.2 | 19869.612 | 25109.020 | 1.3 |
| `prefix_scan` | 10576.664 | 4469.485 | 0.4 | 10578.702 | 4340.179 | 0.4 | 10588.038 | 4461.371 | 0.4 |
| `binary_search` | 18347.256 | 29183.898 | 1.6 | 15983.360 | 30602.894 | 1.9 | 21384.524 | 29622.083 | 1.4 |
| `sort_window` | 13426.619 | 19559.145 | 1.5 | 34732.183 | 15881.315 | 0.5 | 13128.028 | 15505.450 | 1.2 |
| `bloom_filter` | 7217.344 | 7933.973 | 1.1 | 8670.254 | 8215.092 | 0.9 | 8675.529 | 7684.047 | 0.9 |
| `hash_join` | 11867.201 | 19867.679 | 1.7 | 13361.059 | 18306.990 | 1.4 | 13437.501 | 18962.130 | 1.4 |
| `sieve` | 8481.342 | 9717.192 | 1.1 | 8415.645 | 12285.882 | 1.5 | 8307.968 | 12141.572 | 1.5 |
| `fib` | 12167.705 | 20119.149 | 1.7 | 12730.161 | 19169.419 | 1.5 | 14633.601 | 18636.585 | 1.3 |
| `collatz` | 8783.642 | 14343.488 | 1.6 | 8762.295 | 14360.366 | 1.6 | 8756.461 | 14332.027 | 1.6 |
| `matmul` | 20123.452 | 17537.981 | 0.9 | 20495.636 | 14412.961 | 0.7 | 20174.360 | 13140.845 | 0.7 |
| `json_parse` | 1718.812 | 4952.735 | 2.9 | 4654.140 | 2702.567 | 0.6 | 6952.690 | 5159.255 | 0.7 |
| `nbody` | 20605.152 | 19890.592 | 1.0 | 22342.017 | 19983.235 | 0.9 | 19546.508 | 19779.768 | 1.0 |
| `safe_record_array` | 27920.374 | 37510.206 | 1.3 | 27247.100 | 34424.234 | 1.3 | 32825.265 | 34316.681 | 1.0 |
| `payload_state_machine` | 38940.895 | 84629.310 | 2.2 | 36673.604 | 53281.557 | 1.5 | 37353.343 | 53146.785 | 1.4 |
| `captured_closure_queue` | 50844.709 | 80872.092 | 1.6 | 42331.473 | 72487.093 | 1.7 | 50479.749 | 76846.765 | 1.5 |
| `dynamic_method_mix` | 74976.979 | 103803.348 | 1.4 | 64376.459 | 95482.749 | 1.5 | 59511.836 | 97693.974 | 1.6 |
| `csv_table_pipeline` | 29778.546 | 62953.811 | 2.1 | 48165.606 | 56895.233 | 1.2 | 29212.976 | 47832.873 | 1.6 |
| `chacha20` | 1925.419 | 18496.860 | 9.6 | 18598.835 | 21556.731 | 1.2 | 20193.277 | 21286.186 | 1.1 |
| `poly1305` | 5566.532 | 54508.515 | 9.8 | 10178.292 | 51224.646 | 5.0 | 10234.396 | 62650.870 | 6.1 |
| `blake2b` | 21200.503 | 23494.443 | 1.1 | 33368.570 | 37345.676 | 1.1 | 36749.248 | 45509.615 | 1.2 |
| `sha512` | 22568.080 | 26973.152 | 1.2 | 23867.261 | 28036.782 | 1.2 | 24241.416 | 28517.300 | 1.2 |
| `x25519` | 15949.710 | 126406.880 | 7.9 | 28078.796 | 160708.243 | 5.7 | 26708.768 | 209694.125 | 7.9 |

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
| `histogram_bins` | 1.3 | 1.3 | 1.2 | 1.3 |
| `prefix_scan` | 0.4 | 0.4 | 0.4 | 0.4 |
| `binary_search` | 1.6 | 1.6 | 1.9 | 1.4 |
| `sort_window` | 1.5 | 1.4 | 0.5 | 1.2 |
| `bloom_filter` | 1.1 | 1.1 | 0.9 | 0.9 |
| `hash_join` | 1.7 | 1.5 | 1.4 | 1.4 |
| `sieve` | 1.1 | 1.4 | 1.5 | 1.5 |
| `fib` | 1.7 | 1.7 | 1.5 | 1.3 |
| `collatz` | 1.6 | 1.6 | 1.6 | 1.6 |
| `matmul` | 0.9 | 0.9 | 0.7 | 0.7 |
| `json_parse` | 2.9 | 2.9 | 0.6 | 0.7 |
| `nbody` | 1.0 | 1.0 | 0.9 | 1.0 |
| `safe_record_array` | 1.3 | 1.4 | 1.3 | 1.0 |
| `payload_state_machine` | 2.2 | 2.2 | 1.5 | 1.4 |
| `captured_closure_queue` | 1.6 | 1.6 | 1.7 | 1.5 |
| `dynamic_method_mix` | 1.4 | 1.4 | 1.5 | 1.6 |
| `csv_table_pipeline` | 2.1 | 2.1 | 1.2 | 1.6 |
| `chacha20` | 9.6 | 10.2 | 1.2 | 1.1 |
| `poly1305` | 9.8 | 9.8 | 5.0 | 6.1 |
| `blake2b` | 1.1 | 1.1 | 1.1 | 1.2 |
| `sha512` | 1.2 | 1.2 | 1.2 | 1.2 |
| `x25519` | 7.9 | 9.4 | 5.7 | 7.9 |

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
| _(floor: empty program)_ | _11.322_ | _5.621_ | _8.401_ | _**4.710**_ | _27.619_ | _6.185_ |
| `lcg` | 19668.254 | 19657.268 | 19663.915 | 19651.459 | 19658.816 | **19645.476** |
| `packet_classifier` | 26630.195 | 24550.907 | 26637.446 | **24549.529** | 26632.118 | 24585.152 |
| `ring_write` | 26220.321 | 22934.018 | 26215.934 | **22924.315** | 26220.314 | 22934.524 |
| `histogram_bins` | 25876.809 | **20420.882** | 23704.724 | 20893.765 | 25109.020 | 20425.907 |
| `prefix_scan` | 4469.485 | **3283.752** | 4340.179 | 4339.605 | 4461.371 | 3290.064 |
| `binary_search` | 29183.898 | **24423.395** | 30602.894 | 25584.710 | 29622.083 | 27186.381 |
| `sort_window` | 19559.145 | 19510.652 | 15881.315 | 18471.638 | **15505.450** | 17797.336 |
| `bloom_filter` | 7933.973 | **6396.271** | 8215.092 | 6461.709 | 7684.047 | 6491.632 |
| `hash_join` | 19867.679 | **17919.167** | 18306.990 | 18075.502 | 18962.130 | 18194.899 |
| `sieve` | 9717.192 | 11803.669 | 12285.882 | 11996.494 | 12141.572 | **9336.463** |
| `fib` | 20119.149 | 14150.404 | 19169.419 | 14158.360 | 18636.585 | **13718.443** |
| `collatz` | 14343.488 | **14264.339** | 14360.366 | 14279.126 | 14332.027 | 14280.258 |
| `matmul` | 17537.981 | 15422.279 | 14412.961 | 11417.399 | 13140.845 | **10955.162** |
| `json_parse` | 4952.735 | 5183.948 | 2702.567 | **2428.391** | 5159.255 | 5365.647 |
| `nbody` | 19890.592 | 23767.500 | 19983.235 | 20057.150 | **19779.768** | 21542.440 |
| `safe_record_array` | 37510.206 | 38434.089 | 34424.234 | 36041.588 | **34316.681** | 36289.437 |
| `payload_state_machine` | 84629.310 | 92457.594 | 53281.557 | **52338.755** | 53146.785 | 53876.811 |
| `captured_closure_queue` | 80872.092 | 96033.207 | **72487.093** | 74071.639 | 76846.765 | 86817.987 |
| `dynamic_method_mix` | 103803.348 | 114421.169 | **95482.749** | 117568.721 | 97693.974 | 124538.932 |
| `csv_table_pipeline` | 62953.811 | 60575.564 | 56895.233 | 55091.378 | 47832.873 | **47237.261** |
| `chacha20` | 18496.860 | **18471.713** | 21556.731 | 22878.857 | 21286.186 | 23379.474 |
| `poly1305` | 54508.515 | 30479.416 | 51224.646 | **27045.928** | 62650.870 | 27956.072 |
| `blake2b` | **23494.443** | 25856.801 | 37345.676 | 40641.983 | 45509.615 | 49141.671 |
| `sha512` | **26973.152** | 27081.674 | 28036.782 | 29291.159 | 28517.300 | 30530.532 |
| `x25519` | 126406.880 | 72025.237 | 160708.243 | **71811.996** | 209694.125 | 71930.990 |

`nwasm` is faster than the reference runtime on 16 of 25 NURL modules,
17 of 25 C modules and 15 of 25 Rust modules.

The same cells as ratios: `vs JIT` is `nwasm` ÷ the reference runtime
for the same module, `vs native` is the NURL module on `nwasm` ÷ the
native NURL binary.

| Benchmark | NURL on `nwasm` | vs JIT | vs native | C vs JIT | Rust vs JIT |
|---|---:|---:|---:|---:|---:|
| _(floor: empty program)_ | _5.621_ | _0.5_ | _1.7_ | _0.6_ | _0.2_ |
| `lcg` | 19657.268 | 1.0 | 1.0 | 1.0 | 1.0 |
| `packet_classifier` | 24550.907 | 0.9 | 0.9 | 0.9 | 0.9 |
| `ring_write` | 22934.018 | 0.9 | 1.1 | 0.9 | 0.9 |
| `histogram_bins` | 20420.882 | 0.8 | 1.0 | 0.9 | 0.8 |
| `prefix_scan` | 3283.752 | 0.7 | 0.3 | 1.0 | 0.7 |
| `binary_search` | 24423.395 | 0.8 | 1.3 | 0.8 | 0.9 |
| `sort_window` | 19510.652 | 1.0 | 1.5 | 1.2 | 1.1 |
| `bloom_filter` | 6396.271 | 0.8 | 0.9 | 0.8 | 0.8 |
| `hash_join` | 17919.167 | 0.9 | 1.5 | 1.0 | 1.0 |
| `sieve` | 11803.669 | 1.2 | 1.4 | 1.0 | 0.8 |
| `fib` | 14150.404 | 0.7 | 1.2 | 0.7 | 0.7 |
| `collatz` | 14264.339 | 1.0 | 1.6 | 1.0 | 1.0 |
| `matmul` | 15422.279 | 0.9 | 0.8 | 0.8 | 0.8 |
| `json_parse` | 5183.948 | 1.0 | 3.0 | 0.9 | 1.0 |
| `nbody` | 23767.500 | 1.2 | 1.2 | 1.0 | 1.1 |
| `safe_record_array` | 38434.089 | 1.0 | 1.4 | 1.0 | 1.1 |
| `payload_state_machine` | 92457.594 | 1.1 | 2.4 | 1.0 | 1.0 |
| `captured_closure_queue` | 96033.207 | 1.2 | 1.9 | 1.0 | 1.1 |
| `dynamic_method_mix` | 114421.169 | 1.1 | 1.5 | 1.2 | 1.3 |
| `csv_table_pipeline` | 60575.564 | 1.0 | 2.0 | 1.0 | 1.0 |
| `chacha20` | 18471.713 | 1.0 | 9.6 | 1.1 | 1.1 |
| `poly1305` | 30479.416 | 0.6 | 5.5 | 0.5 | 0.4 |
| `blake2b` | 25856.801 | 1.1 | 1.2 | 1.1 | 1.1 |
| `sha512` | 27081.674 | 1.0 | 1.2 | 1.0 | 1.1 |
| `x25519` | 72025.237 | 0.6 | 4.5 | 0.4 | 0.3 |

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
| _(floor: empty program)_ | _4_ | _381_ | _+9714 %_ | _11.322_ | _135.760_ | _+1099 %_ |
| `lcg` | 25 | 382 | +1434 % | 19668.254 | 19783.568 | +1 % |
| `packet_classifier` | 25 | 382 | +1436 % | 26630.195 | 26746.958 | +0 % |
| `ring_write` | 25 | 382 | +1431 % | 26220.321 | 26346.560 | +0 % |
| `histogram_bins` | 25 | 382 | +1425 % | 25876.809 | 26317.024 | +2 % |
| `prefix_scan` | 25 | 382 | +1411 % | 4469.485 | 4565.903 | +2 % |
| `binary_search` | 25 | 382 | +1424 % | 29183.898 | 29322.857 | +0 % |
| `sort_window` | 25 | 382 | +1411 % | 19559.145 | 18952.308 | −3 % |
| `bloom_filter` | 25 | 382 | +1418 % | 7933.973 | 7997.976 | +1 % |
| `hash_join` | 27 | 385 | +1316 % | 19867.679 | 18230.725 | −8 % |
| `sieve` | 25 | 382 | +1426 % | 9717.192 | 12117.541 | +25 % |
| `fib` | 25 | 382 | +1436 % | 20119.149 | 20280.675 | +1 % |
| `collatz` | 25 | 382 | +1437 % | 14343.488 | 14459.545 | +1 % |
| `matmul` | 25 | 382 | +1411 % | 17537.981 | 17645.810 | +1 % |
| `json_parse` | 46 | 395 | +755 % | 4952.735 | 5115.156 | +3 % |
| `nbody` | 27 | 384 | +1329 % | 19890.592 | 20025.025 | +1 % |
| `safe_record_array` | 36 | 384 | +978 % | 37510.206 | 37859.728 | +1 % |
| `payload_state_machine` | 33 | 385 | +1074 % | 84629.310 | 84934.780 | +0 % |
| `captured_closure_queue` | 38 | 387 | +909 % | 80872.092 | 82107.495 | +2 % |
| `dynamic_method_mix` | 37 | 386 | +937 % | 103803.348 | 106657.837 | +3 % |
| `csv_table_pipeline` | 68 | 405 | +491 % | 62953.811 | 62526.867 | −1 % |
| `chacha20` | 39 | 457 | +1086 % | 18496.860 | 19742.967 | +7 % |
| `poly1305` | 34 | 423 | +1136 % | 54508.515 | 54611.742 | +0 % |
| `blake2b` | 42 | 394 | +829 % | 23494.443 | 23618.312 | +1 % |
| `sha512` | 41 | 392 | +865 % | 26973.152 | 27085.289 | +0 % |
| `x25519` | 48 | 413 | +768 % | 126406.880 | 149477.706 | +18 % |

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
| _(floor: empty program)_ | _4.974_ | _66.489_ | _62.033_ | _29.872_ | _38.709_ | _60.870_ | _124.977_ |
| `lcg` | 5.138 | 76.967 | 67.747 | 34.987 | 56.521 | 70.471 | 89.662 |
| `packet_classifier` | 5.188 | 78.677 | 67.335 | 35.861 | 39.770 | 69.110 | 86.467 |
| `ring_write` | 10.098 | 86.123 | 79.114 | 39.864 | 39.716 | 71.182 | 80.392 |
| `histogram_bins` | 10.009 | 86.551 | 77.177 | 38.419 | 39.488 | 73.029 | 87.362 |
| `prefix_scan` | 10.118 | 86.502 | 79.847 | 37.555 | 38.519 | 70.775 | 90.502 |
| `binary_search` | 10.518 | 89.461 | 79.233 | 36.490 | 40.223 | 73.821 | 83.527 |
| `sort_window` | 10.361 | 91.625 | 90.630 | 39.604 | 67.091 | 77.001 | 92.760 |
| `bloom_filter` | 10.812 | 89.139 | 84.442 | 39.330 | 38.421 | 72.510 | 82.051 |
| `hash_join` | 13.006 | 142.145 | 128.781 | 59.307 | 38.613 | 100.838 | 212.641 |
| `sieve` | 10.205 | 89.921 | 80.260 | 42.736 | 40.386 | 81.344 | 91.940 |
| `fib` | 5.385 | 79.433 | 68.623 | 36.384 | 39.269 | 69.554 | 81.806 |
| `collatz` | 5.396 | 79.069 | 69.009 | 34.863 | 39.633 | 69.876 | 78.046 |
| `matmul` | 10.291 | 93.345 | 80.939 | 42.765 | 38.879 | 85.320 | 92.099 |
| `json_parse` | 35.918 | 318.044 | 273.789 | 62.434 | 41.021 | 153.847 | 140.038 |
| `nbody` | 12.219 | 101.597 | 100.878 | 53.639 | 41.225 | 93.860 | 102.858 |
| `safe_record_array` | 13.140 | 201.019 | 114.644 | 42.919 | 66.706 | 90.141 | 110.978 |
| `payload_state_machine` | 18.209 | 179.073 | 129.240 | 44.118 | 38.031 | 91.971 | 96.986 |
| `captured_closure_queue` | 16.220 | 227.877 | 139.900 | 47.997 | 38.982 | 113.165 | 113.402 |
| `dynamic_method_mix` | 15.125 | 228.524 | 141.645 | 47.689 | 40.274 | 109.086 | 111.308 |
| `csv_table_pipeline` | 62.606 | 500.066 | 448.945 | 120.049 | 39.086 | 214.047 | 214.821 |
| `chacha20` | 51.923 | 495.787 | 686.932 | 59.056 | 40.460 | 109.628 | 117.350 |
| `poly1305` | 44.614 | 385.145 | 347.910 | 66.012 | 40.161 | 114.828 | 123.308 |
| `blake2b` | 27.252 | 325.005 | 231.766 | 59.098 | 40.152 | 118.380 | 124.195 |
| `sha512` | 24.660 | 326.683 | 212.934 | 52.175 | 40.642 | 105.220 | 111.665 |
| `x25519` | 38.139 | 1078.621 | 701.082 | 469.764 | 40.493 | 541.874 | 565.447 |

## 7. Correctness gate

Each row is timed only when all ten cells print the same line as the
native NURL binary. The interpreter is inside the gate, not beside it:
a runtime that gets the wrong answer quickly is not a fast runtime.

| Benchmark | Output | Verdict |
|---|---|---|
| `lcg` | `-8650406145409291438` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `packet_classifier` | `2699123911` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `ring_write` | `2108043425520633427` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `histogram_bins` | `15121316676` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `prefix_scan` | `1138306325` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `binary_search` | `3613496341` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `sort_window` | `4357421800` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `bloom_filter` | `1411544748` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `hash_join` | `0` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `sieve` | `398747400` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `fib` | `5536479000` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `collatz` | `744` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `matmul` | `235929565` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `json_parse` | `12000` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `nbody` | `4595259955815426647` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `safe_record_array` | `5192740105084098478` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `payload_state_machine` | `4593914653205899257` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `captured_closure_queue` | `5775802101480076528` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `dynamic_method_mix` | `3225130831199114420` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `csv_table_pipeline` | `5660479789786776355` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `chacha20` | `6133757260871302443` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `poly1305` | `1209724446057737957` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `blake2b` | `954987538080118933` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `sha512` | `427354359209170830` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `x25519` | `3113131106907158931` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |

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
