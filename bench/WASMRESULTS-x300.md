# WebAssembly benchmark results — NURL native vs NURL wasm

Generated `2026-12-09T06:08:57Z` by `bench/wasmbench.sh`. **Do not edit by hand** —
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
| Commit | `a098bece1dcf9a36ad8d9801f4dc80cf2523a2a8` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/48221244025 |
| NURL | `v0.99.0-32-ga098bece1` |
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
| _(floor: empty program)_ | _3.320_ | _12.616_ | _3.8_ | _3.355_ | _9.240_ | _2.8_ | _3.509_ | _35.178_ | _10.0_ |
| `lcg` | 11195.663 | 11232.413 | 1.0 | 11194.134 | 11218.476 | 1.0 | 11196.768 | 11225.178 | 1.0 |
| `packet_classifier` | 16325.873 | 15182.506 | 0.9 | 16327.161 | 15184.763 | 0.9 | 16325.792 | 15197.505 | 0.9 |
| `ring_write` | 12126.865 | 14950.289 | 1.2 | 12138.142 | 14951.700 | 1.2 | 12125.840 | 14979.776 | 1.2 |
| `histogram_bins` | 11197.899 | 15799.527 | 1.4 | 11199.129 | 13548.184 | 1.2 | 11820.992 | 14332.717 | 1.2 |
| `prefix_scan` | 6036.857 | 2551.013 | 0.4 | 5977.152 | 2600.688 | 0.4 | 5979.941 | 2558.985 | 0.4 |
| `binary_search` | 10185.852 | 16941.974 | 1.7 | 10309.816 | 17962.350 | 1.7 | 12649.543 | 18184.483 | 1.4 |
| `sort_window` | 7662.792 | 11562.960 | 1.5 | 18713.691 | 8872.506 | 0.5 | 7478.467 | 8620.337 | 1.2 |
| `bloom_filter` | 4114.293 | 4519.927 | 1.1 | 4947.202 | 4718.743 | 1.0 | 4947.106 | 4288.621 | 0.9 |
| `hash_join` | 7507.685 | 11911.769 | 1.6 | 8344.557 | 10926.271 | 1.3 | 8326.317 | 12283.929 | 1.5 |
| `sieve` | 5247.890 | 6138.900 | 1.2 | 5246.366 | 7484.989 | 1.4 | 5241.631 | 7401.515 | 1.4 |
| `fib` | 7039.660 | 11606.015 | 1.6 | 7892.124 | 12233.136 | 1.6 | 8455.667 | 11392.132 | 1.3 |
| `collatz` | 4853.679 | 7956.659 | 1.6 | 4862.407 | 7968.743 | 1.6 | 4846.044 | 7970.116 | 1.6 |
| `matmul` | 9293.510 | 8678.718 | 0.9 | 9277.466 | 7845.249 | 0.8 | 9261.487 | 7282.318 | 0.8 |
| `json_parse` | 1268.990 | 3246.999 | 2.6 | 2850.863 | 1827.432 | 0.6 | 4229.396 | 3227.749 | 0.8 |
| `nbody` | 11691.974 | 13021.176 | 1.1 | 13240.467 | 11453.292 | 0.9 | 11107.592 | 11489.903 | 1.0 |
| `safe_record_array` | 16386.405 | 21170.371 | 1.3 | 15781.321 | 20065.312 | 1.3 | 19198.437 | 19556.173 | 1.0 |
| `payload_state_machine` | 21886.376 | 53564.768 | 2.4 | 21039.939 | 31302.184 | 1.5 | 21528.419 | 30599.137 | 1.4 |
| `captured_closure_queue` | 30556.009 | 47370.669 | 1.6 | 25211.142 | 42380.839 | 1.7 | 29514.718 | 44729.044 | 1.5 |
| `dynamic_method_mix` | 35373.916 | 61886.242 | 1.7 | 37296.776 | 58176.706 | 1.6 | 34268.286 | 58246.560 | 1.7 |
| `csv_table_pipeline` | 18484.868 | 36921.815 | 2.0 | 26754.690 | 35982.205 | 1.3 | 17282.302 | 31151.453 | 1.8 |
| `chacha20` | 1803.953 | 11308.663 | 6.3 | 10784.767 | 12816.729 | 1.2 | 11154.112 | 12546.585 | 1.1 |
| `poly1305` | 3113.377 | 36464.791 | 11.7 | 5811.327 | 33373.207 | 5.7 | 5817.932 | 39397.930 | 6.8 |
| `blake2b` | 12130.486 | 13548.694 | 1.1 | 19276.365 | 21297.406 | 1.1 | 20084.046 | 26607.642 | 1.3 |
| `sha512` | 13602.133 | 15832.013 | 1.2 | 14359.881 | 16372.801 | 1.1 | 15120.797 | 17222.810 | 1.1 |
| `x25519` | 9057.147 | 84873.116 | 9.4 | 15956.343 | 112104.828 | 7.0 | 15274.929 | 127501.993 | 8.3 |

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
| `histogram_bins` | 1.4 | 1.3 | 1.2 | 1.2 |
| `prefix_scan` | 0.4 | 0.4 | 0.4 | 0.4 |
| `binary_search` | 1.7 | 1.7 | 1.7 | 1.4 |
| `sort_window` | 1.5 | 1.6 | 0.5 | 1.1 |
| `bloom_filter` | 1.1 | 1.1 | 1.0 | 0.9 |
| `hash_join` | 1.6 | 1.7 | 1.3 | 1.5 |
| `sieve` | 1.2 | 1.2 | 1.4 | 1.4 |
| `fib` | 1.6 | 1.6 | 1.5 | 1.3 |
| `collatz` | 1.6 | 1.6 | 1.6 | 1.6 |
| `matmul` | 0.9 | 0.9 | 0.8 | 0.8 |
| `json_parse` | 2.6 | 2.6 | 0.6 | 0.8 |
| `nbody` | 1.1 | 1.1 | 0.9 | 1.0 |
| `safe_record_array` | 1.3 | 1.3 | 1.3 | 1.0 |
| `payload_state_machine` | 2.4 | 2.4 | 1.5 | 1.4 |
| `captured_closure_queue` | 1.6 | 1.6 | 1.7 | 1.5 |
| `dynamic_method_mix` | 1.7 | 1.8 | 1.6 | 1.7 |
| `csv_table_pipeline` | 2.0 | 2.0 | 1.3 | 1.8 |
| `chacha20` | 6.3 | 6.2 | 1.2 | 1.1 |
| `poly1305` | 11.7 | 11.8 | 5.7 | 6.8 |
| `blake2b` | 1.1 | 1.1 | 1.1 | 1.3 |
| `sha512` | 1.2 | 1.2 | 1.1 | 1.1 |
| `x25519` | 9.4 | 9.6 | 7.0 | 8.3 |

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
| _(floor: empty program)_ | _12.616_ | _6.371_ | _9.240_ | _**5.833**_ | _35.178_ | _7.398_ |
| `lcg` | 11232.413 | **11197.718** | 11218.476 | 11202.958 | 11225.178 | 11201.130 |
| `packet_classifier` | 15182.506 | **13994.774** | 15184.763 | 14012.465 | 15197.505 | 14002.289 |
| `ring_write` | 14950.289 | **13065.527** | 14951.700 | 13074.433 | 14979.776 | 13070.013 |
| `histogram_bins` | 15799.527 | 11646.318 | 13548.184 | 12149.943 | 14332.717 | **11210.455** |
| `prefix_scan` | 2551.013 | **1877.039** | 2600.688 | 2440.721 | 2558.985 | 1880.829 |
| `binary_search` | 16941.974 | **14216.198** | 17962.350 | 14384.154 | 18184.483 | 15529.045 |
| `sort_window` | 11562.960 | 13284.657 | 8872.506 | 12793.441 | **8620.337** | 12110.483 |
| `bloom_filter` | 4519.927 | **3485.113** | 4718.743 | 3683.249 | 4288.621 | 3711.271 |
| `hash_join` | 11911.769 | 11043.757 | **10926.271** | 11219.807 | 12283.929 | 11070.464 |
| `sieve` | 6138.900 | 7211.789 | 7484.989 | 7404.753 | 7401.515 | **5908.674** |
| `fib` | 11606.015 | 9212.949 | 12233.136 | 9212.206 | 11392.132 | **8479.036** |
| `collatz` | 7956.659 | **7935.135** | 7968.743 | 7940.117 | 7970.116 | 7937.067 |
| `matmul` | 8678.718 | 7846.478 | 7845.249 | **6523.811** | 7282.318 | 6726.238 |
| `json_parse` | 3246.999 | 3616.591 | 1827.432 | **1804.784** | 3227.749 | 4032.189 |
| `nbody` | 13021.176 | 12608.859 | **11453.292** | 11563.949 | 11489.903 | 13176.908 |
| `safe_record_array` | 21170.371 | 21937.892 | 20065.312 | 20935.306 | **19556.173** | 20642.376 |
| `payload_state_machine` | 53564.768 | 57687.442 | 31302.184 | **29813.096** | 30599.137 | 30601.537 |
| `captured_closure_queue` | 47370.669 | 55380.344 | **42380.839** | 45869.858 | 44729.044 | 51324.001 |
| `dynamic_method_mix` | 61886.242 | 76836.406 | **58176.706** | 70011.248 | 58246.560 | 73319.234 |
| `csv_table_pipeline` | 36921.815 | 37694.905 | 35982.205 | 35688.925 | 31151.453 | **30552.459** |
| `chacha20` | 11308.663 | **11160.755** | 12816.729 | 14810.164 | 12546.585 | 15250.236 |
| `poly1305` | 36464.791 | 21413.713 | 33373.207 | 16467.120 | 39397.930 | **16240.126** |
| `blake2b` | **13548.694** | 16605.497 | 21297.406 | 24081.534 | 26607.642 | 30268.800 |
| `sha512` | **15832.013** | 18576.393 | 16372.801 | 17634.114 | 17222.810 | 17901.903 |
| `x25519` | 84873.116 | **42642.017** | 112104.828 | 44864.149 | 127501.993 | 45502.591 |

`nwasm` is faster than the reference runtime on 15 of 25 NURL modules,
16 of 25 C modules and 15 of 25 Rust modules.

The same cells as ratios: `vs JIT` is `nwasm` ÷ the reference runtime
for the same module, `vs native` is the NURL module on `nwasm` ÷ the
native NURL binary.

| Benchmark | NURL on `nwasm` | vs JIT | vs native | C vs JIT | Rust vs JIT |
|---|---:|---:|---:|---:|---:|
| _(floor: empty program)_ | _6.371_ | _0.5_ | _1.9_ | _0.6_ | _0.2_ |
| `lcg` | 11197.718 | 1.0 | 1.0 | 1.0 | 1.0 |
| `packet_classifier` | 13994.774 | 0.9 | 0.9 | 0.9 | 0.9 |
| `ring_write` | 13065.527 | 0.9 | 1.1 | 0.9 | 0.9 |
| `histogram_bins` | 11646.318 | 0.7 | 1.0 | 0.9 | 0.8 |
| `prefix_scan` | 1877.039 | 0.7 | 0.3 | 0.9 | 0.7 |
| `binary_search` | 14216.198 | 0.8 | 1.4 | 0.8 | 0.9 |
| `sort_window` | 13284.657 | 1.1 | 1.7 | 1.4 | 1.4 |
| `bloom_filter` | 3485.113 | 0.8 | 0.8 | 0.8 | 0.9 |
| `hash_join` | 11043.757 | 0.9 | 1.5 | 1.0 | 0.9 |
| `sieve` | 7211.789 | 1.2 | 1.4 | 1.0 | 0.8 |
| `fib` | 9212.949 | 0.8 | 1.3 | 0.8 | 0.7 |
| `collatz` | 7935.135 | 1.0 | 1.6 | 1.0 | 1.0 |
| `matmul` | 7846.478 | 0.9 | 0.8 | 0.8 | 0.9 |
| `json_parse` | 3616.591 | 1.1 | 2.8 | 1.0 | 1.2 |
| `nbody` | 12608.859 | 1.0 | 1.1 | 1.0 | 1.1 |
| `safe_record_array` | 21937.892 | 1.0 | 1.3 | 1.0 | 1.1 |
| `payload_state_machine` | 57687.442 | 1.1 | 2.6 | 1.0 | 1.0 |
| `captured_closure_queue` | 55380.344 | 1.2 | 1.8 | 1.1 | 1.1 |
| `dynamic_method_mix` | 76836.406 | 1.2 | 2.2 | 1.2 | 1.3 |
| `csv_table_pipeline` | 37694.905 | 1.0 | 2.0 | 1.0 | 1.0 |
| `chacha20` | 11160.755 | 1.0 | 6.2 | 1.2 | 1.2 |
| `poly1305` | 21413.713 | 0.6 | 6.9 | 0.5 | 0.4 |
| `blake2b` | 16605.497 | 1.2 | 1.4 | 1.1 | 1.1 |
| `sha512` | 18576.393 | 1.2 | 1.4 | 1.1 | 1.0 |
| `x25519` | 42642.017 | 0.5 | 4.7 | 0.4 | 0.4 |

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
| `hash_join` | 18 | 27 | 8 | 938 | 4390 | 2140 |
| `sieve` | 11 | 25 | 7 | 931 | 4388 | 2137 |
| `fib` | 11 | 25 | 6 | 930 | 4387 | 2137 |
| `collatz` | 11 | 25 | 6 | 930 | 4387 | 2137 |
| `matmul` | 12 | 25 | 7 | 931 | 4389 | 2138 |
| `json_parse` | 40 | 46 | 10 | 1021 | 4401 | 2168 |
| `nbody` | 13 | 27 | 8 | 934 | 4389 | 2139 |
| `safe_record_array` | 32 | 36 | 7 | 933 | 4389 | 2139 |
| `payload_state_machine` | 26 | 33 | 7 | 936 | 4390 | 2139 |
| `captured_closure_queue` | 36 | 38 | 9 | 939 | 4395 | 2142 |
| `dynamic_method_mix` | 36 | 37 | 9 | 937 | 4393 | 2141 |
| `csv_table_pipeline` | 68 | 68 | 17 | 965 | 4400 | 2148 |
| `chacha20` | 45 | 39 | 7 | 937 | 4389 | 2138 |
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
| _(floor: empty program)_ | _4_ | _380_ | _+9676 %_ | _12.616_ | _169.954_ | _+1247 %_ |
| `lcg` | 25 | 380 | +1428 % | 11232.413 | 11354.801 | +1 % |
| `packet_classifier` | 25 | 380 | +1430 % | 15182.506 | 15320.460 | +1 % |
| `ring_write` | 25 | 380 | +1427 % | 14950.289 | 15131.412 | +1 % |
| `histogram_bins` | 25 | 380 | +1423 % | 15799.527 | 14645.118 | −7 % |
| `prefix_scan` | 25 | 380 | +1405 % | 2551.013 | 2696.127 | +6 % |
| `binary_search` | 25 | 380 | +1420 % | 16941.974 | 17257.322 | +2 % |
| `sort_window` | 25 | 381 | +1407 % | 11562.960 | 12580.002 | +9 % |
| `bloom_filter` | 25 | 381 | +1414 % | 4519.927 | 4683.920 | +4 % |
| `hash_join` | 27 | 383 | +1318 % | 11911.769 | 12772.449 | +7 % |
| `sieve` | 25 | 380 | +1424 % | 6138.900 | 6282.468 | +2 % |
| `fib` | 25 | 380 | +1430 % | 11606.015 | 11705.959 | +1 % |
| `collatz` | 25 | 380 | +1431 % | 7956.659 | 8103.814 | +2 % |
| `matmul` | 25 | 380 | +1409 % | 8678.718 | 8862.564 | +2 % |
| `json_parse` | 46 | 394 | +751 % | 3246.999 | 3409.427 | +5 % |
| `nbody` | 27 | 382 | +1329 % | 13021.176 | 13218.751 | +2 % |
| `safe_record_array` | 36 | 383 | +976 % | 21170.371 | 21735.930 | +3 % |
| `payload_state_machine` | 33 | 383 | +1069 % | 53564.768 | 53576.361 | +0 % |
| `captured_closure_queue` | 38 | 385 | +907 % | 47370.669 | 48091.601 | +2 % |
| `dynamic_method_mix` | 37 | 385 | +935 % | 61886.242 | 63754.985 | +3 % |
| `csv_table_pipeline` | 68 | 403 | +490 % | 36921.815 | 37176.028 | +1 % |
| `chacha20` | 39 | 456 | +1082 % | 11308.663 | 11360.309 | +0 % |
| `poly1305` | 34 | 421 | +1131 % | 36464.791 | 36792.374 | +1 % |
| `blake2b` | 42 | 392 | +832 % | 13548.694 | 13688.434 | +1 % |
| `sha512` | 41 | 390 | +861 % | 15832.013 | 15954.616 | +1 % |
| `x25519` | 48 | 412 | +765 % | 84873.116 | 86871.273 | +2 % |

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
| _(floor: empty program)_ | _6.080_ | _74.514_ | _70.033_ | _31.049_ | _41.695_ | _63.205_ | _75.996_ |
| `lcg` | 6.435 | 83.796 | 74.172 | 36.533 | 41.575 | 70.972 | 83.043 |
| `packet_classifier` | 6.428 | 85.257 | 75.054 | 37.592 | 41.982 | 71.608 | 83.022 |
| `ring_write` | 13.269 | 93.739 | 89.858 | 37.935 | 41.433 | 72.899 | 85.134 |
| `histogram_bins` | 13.283 | 96.074 | 93.445 | 39.963 | 41.938 | 74.678 | 86.439 |
| `prefix_scan` | 13.418 | 98.015 | 91.660 | 40.217 | 41.574 | 75.266 | 87.854 |
| `binary_search` | 13.499 | 96.523 | 90.561 | 37.994 | 42.205 | 77.515 | 89.152 |
| `sort_window` | 13.636 | 101.535 | 98.580 | 42.100 | 41.442 | 82.333 | 93.778 |
| `bloom_filter` | 14.216 | 100.632 | 99.601 | 42.613 | 42.434 | 78.103 | 90.139 |
| `hash_join` | 17.860 | 167.898 | 155.820 | 66.833 | 42.190 | 112.702 | 125.665 |
| `sieve` | 13.560 | 98.464 | 97.064 | 45.121 | 42.700 | 86.113 | 95.278 |
| `fib` | 6.770 | 85.725 | 75.154 | 37.145 | 42.211 | 73.067 | 83.684 |
| `collatz` | 6.777 | 86.130 | 78.294 | 37.324 | 43.443 | 73.439 | 84.338 |
| `matmul` | 13.923 | 102.726 | 96.835 | 46.540 | 41.839 | 93.695 | 103.053 |
| `json_parse` | 46.478 | 369.794 | 340.433 | 69.249 | 42.085 | 173.423 | 155.794 |
| `nbody` | 15.418 | 107.861 | 113.737 | 56.148 | 41.849 | 95.189 | 106.695 |
| `safe_record_array` | 17.502 | 238.320 | 134.112 | 46.308 | 42.383 | 97.207 | 107.033 |
| `payload_state_machine` | 26.533 | 217.257 | 163.057 | 49.196 | 41.917 | 101.451 | 108.239 |
| `captured_closure_queue` | 21.781 | 274.482 | 168.658 | 54.047 | 42.733 | 128.847 | 126.880 |
| `dynamic_method_mix` | 20.214 | 268.432 | 168.686 | 52.496 | 41.893 | 119.773 | 121.374 |
| `csv_table_pipeline` | 83.920 | 614.634 | 566.933 | 143.881 | 42.296 | 250.074 | 252.939 |
| `chacha20` | 68.305 | 569.913 | 833.252 | 63.676 | 42.077 | 114.300 | 124.117 |
| `poly1305` | 56.294 | 401.721 | 418.536 | 69.685 | 42.282 | 123.288 | 132.590 |
| `blake2b` | 35.884 | 362.079 | 271.697 | 63.165 | 41.923 | 129.199 | 135.303 |
| `sha512` | 33.737 | 385.249 | 263.368 | 56.599 | 41.864 | 115.431 | 122.479 |
| `x25519` | 50.906 | 1331.806 | 872.237 | 566.547 | 42.446 | 646.094 | 665.320 |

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
