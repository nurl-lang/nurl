# WebAssembly benchmark results — NURL native vs NURL wasm

Generated `2026-12-03T11:49:41Z` by `bench/wasmbench.sh`. **Do not edit by hand** —
the next run overwrites it. The machine-readable form of this same run
is [`results/wasm-latest.json`](results/wasm-latest.json).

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
| Memory | 16366628 KiB |
| Commit | `c22053cb9a5d472767fe91c33a3574d88e32bc75` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/47098483088 |
| NURL | `v0.97.0-18-gc22053cb9` |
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
| Workload scale | ×1 — the published contract (`--scale N` multiplies it) |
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
| _(floor: empty program)_ | _3.409_ | _12.029_ | _3.5_ | _3.462_ | _7.972_ | _2.3_ | _3.925_ | _30.174_ | _7.7_ |
| `lcg` | 36.602 | 58.012 | 1.6 | 36.667 | 59.143 | 1.6 | 36.806 | 64.548 | 1.8 |
| `packet_classifier` | 51.708 | 69.266 | 1.3 | 51.529 | 69.685 | 1.4 | 51.559 | 74.691 | 1.4 |
| `ring_write` | 39.353 | 67.805 | 1.7 | 39.271 | 68.803 | 1.8 | 39.377 | 73.625 | 1.9 |
| `histogram_bins` | 36.790 | 70.231 | 1.9 | 36.989 | 65.039 | 1.8 | 37.108 | 71.193 | 1.9 |
| `prefix_scan` | 21.278 | 34.241 | 1.6 | 21.369 | 34.061 | 1.6 | 21.263 | 39.204 | 1.8 |
| `binary_search` | 28.708 | 76.501 | 2.7 | 29.038 | 78.882 | 2.7 | 34.547 | 82.156 | 2.4 |
| `sort_window` | 26.393 | 60.244 | 2.3 | 43.581 | 53.930 | 1.2 | 25.883 | 58.415 | 2.3 |
| `bloom_filter` | 15.731 | 44.074 | 2.8 | 18.049 | 40.203 | 2.2 | 18.497 | 44.812 | 2.4 |
| `hash_join` | 23.323 | 65.305 | 2.8 | 26.458 | 59.296 | 2.2 | 26.756 | 66.002 | 2.5 |
| `sieve` | 21.972 | 50.288 | 2.3 | 21.656 | 60.343 | 2.8 | 22.032 | 63.393 | 2.9 |
| `fib` | 25.218 | 60.958 | 2.4 | 25.168 | 68.092 | 2.7 | 24.302 | 66.396 | 2.7 |
| `collatz` | 13.010 | 40.301 | 3.1 | 12.871 | 41.490 | 3.2 | 12.988 | 47.206 | 3.6 |
| `matmul` | 37.589 | 53.828 | 1.4 | 38.351 | 49.076 | 1.3 | 38.040 | 55.800 | 1.5 |
| `json_parse` | 6.896 | 45.160 | 6.5 | 11.327 | 34.307 | 3.0 | 15.704 | 50.708 | 3.2 |
| `nbody` | 38.245 | 62.268 | 1.6 | 41.230 | 61.374 | 1.5 | 36.560 | 72.128 | 2.0 |
| `safe_record_array` | 50.630 | 97.917 | 1.9 | 49.364 | 86.243 | 1.7 | 58.954 | 91.669 | 1.6 |
| `payload_state_machine` | 67.681 | 181.254 | 2.7 | 65.274 | 116.204 | 1.8 | 65.004 | 122.065 | 1.9 |
| `captured_closure_queue` | 93.381 | 165.649 | 1.8 | 74.346 | 149.440 | 2.0 | 87.048 | 161.753 | 1.9 |
| `dynamic_method_mix` | 104.516 | 209.071 | 2.0 | 110.313 | 185.755 | 1.7 | 103.270 | 199.954 | 1.9 |
| `csv_table_pipeline` | 77.592 | 171.838 | 2.2 | 90.266 | 150.368 | 1.7 | 75.460 | 138.988 | 1.8 |
| `chacha20` | 6.632 | 76.412 | 11.5 | 34.891 | 65.342 | 1.9 | 38.102 | 71.411 | 1.9 |
| `poly1305` | 13.028 | 122.943 | 9.4 | 21.049 | 113.060 | 5.4 | 21.115 | 142.325 | 6.7 |
| `blake2b` | 39.098 | 78.185 | 2.0 | 59.619 | 91.978 | 1.5 | 63.134 | 112.499 | 1.8 |
| `sha512` | 41.009 | 82.180 | 2.0 | 43.632 | 75.426 | 1.7 | 44.368 | 81.670 | 1.8 |
| `x25519` | 30.612 | 246.806 | 8.1 | 51.022 | 347.950 | 6.8 | 48.263 | 427.304 | 8.9 |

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
| `lcg` | 1.4 | — | 1.5 | 1.0 |
| `packet_classifier` | 1.2 | — | 1.3 | 0.9 |
| `ring_write` | 1.6 | — | 1.7 | 1.2 |
| `histogram_bins` | 1.7 | — | 1.7 | 1.2 |
| `prefix_scan` | 1.2 | — | 1.5 | — |
| `binary_search` | 2.5 | — | 2.8 | 1.7 |
| `sort_window` | 2.1 | — | 1.1 | — |
| `bloom_filter` | 2.6 | — | 2.2 | — |
| `hash_join` | 2.7 | — | 2.2 | 1.6 |
| `sieve` | 2.1 | — | 2.9 | 1.8 |
| `fib` | 2.2 | — | 2.8 | 1.8 |
| `collatz` | 2.9 | — | 3.6 | — |
| `matmul` | 1.2 | — | 1.2 | — |
| `json_parse` | 9.5 | — | 3.3 | — |
| `nbody` | 1.4 | — | 1.4 | 1.3 |
| `safe_record_array` | 1.8 | — | 1.7 | 1.1 |
| `payload_state_machine` | 2.6 | 2.5 | 1.8 | 1.5 |
| `captured_closure_queue` | 1.7 | 1.7 | 2.0 | 1.6 |
| `dynamic_method_mix` | 1.9 | 1.8 | 1.7 | 1.7 |
| `csv_table_pipeline` | 2.2 | 2.0 | 1.6 | 1.5 |
| `chacha20` | — | — | 1.8 | 1.2 |
| `poly1305` | 11.5 | — | 6.0 | 6.5 |
| `blake2b` | 1.9 | — | 1.5 | 1.4 |
| `sha512` | 1.9 | — | 1.7 | 1.3 |
| `x25519` | 8.6 | 8.6 | 7.1 | 9.0 |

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
| _(floor: empty program)_ | _12.029_ | _5.057_ | _7.972_ | _**4.732**_ | _30.174_ | _6.390_ |
| `lcg` | 58.012 | **39.839** | 59.143 | 42.637 | 64.548 | 42.693 |
| `packet_classifier` | 69.266 | **47.776** | 69.685 | 50.913 | 74.691 | 50.768 |
| `ring_write` | 67.805 | **45.561** | 68.803 | 48.064 | 73.625 | 47.888 |
| `histogram_bins` | 70.231 | **41.211** | 65.039 | 44.985 | 71.193 | 44.034 |
| `prefix_scan` | 34.241 | **13.999** | 34.061 | 18.541 | 39.204 | 15.714 |
| `binary_search` | 76.501 | **48.678** | 78.882 | 51.387 | 82.156 | 54.403 |
| `sort_window` | 60.244 | 44.303 | 53.930 | **42.076** | 58.415 | 42.997 |
| `bloom_filter` | 44.074 | **19.256** | 40.203 | 22.209 | 44.812 | 21.941 |
| `hash_join` | 65.305 | **38.355** | 59.296 | 43.255 | 66.002 | 48.290 |
| `sieve` | 50.288 | **29.315** | 60.343 | 37.642 | 63.393 | 31.300 |
| `fib` | 60.958 | 34.293 | 68.092 | 37.429 | 66.396 | **34.217** |
| `collatz` | 40.301 | **21.588** | 41.490 | 24.867 | 47.206 | 24.679 |
| `matmul` | 53.828 | 31.748 | 49.076 | 32.962 | 55.800 | **30.828** |
| `json_parse` | 45.160 | 24.151 | 34.307 | **19.859** | 50.708 | 25.352 |
| `nbody` | 62.268 | 48.183 | 61.374 | **45.218** | 72.128 | 46.305 |
| `safe_record_array` | 97.917 | 72.416 | 86.243 | 73.064 | 91.669 | **71.280** |
| `payload_state_machine` | 181.254 | 167.468 | 116.204 | **98.739** | 122.065 | 100.221 |
| `captured_closure_queue` | 165.649 | 170.081 | 149.440 | **138.773** | 161.753 | 157.647 |
| `dynamic_method_mix` | 209.071 | 201.525 | **185.755** | 206.022 | 199.954 | 211.414 |
| `csv_table_pipeline` | 171.838 | 139.519 | 150.368 | 135.283 | 138.988 | **117.205** |
| `chacha20` | 76.412 | **48.973** | 65.342 | 52.046 | 71.411 | 50.084 |
| `poly1305` | 122.943 | 66.418 | 113.060 | **56.836** | 142.325 | 57.715 |
| `blake2b` | 78.185 | **55.407** | 91.978 | 81.123 | 112.499 | 93.515 |
| `sha512` | 82.180 | **55.995** | 75.426 | 60.730 | 81.670 | 63.003 |
| `x25519` | 246.806 | **137.626** | 347.950 | 149.410 | 427.304 | 148.754 |

`nwasm` is faster than the reference runtime on 24 of 25 NURL modules,
24 of 25 C modules and 24 of 25 Rust modules.

The same cells as ratios: `vs JIT` is `nwasm` ÷ the reference runtime
for the same module, `vs native` is the NURL module on `nwasm` ÷ the
native NURL binary.

| Benchmark | NURL on `nwasm` | vs JIT | vs native | C vs JIT | Rust vs JIT |
|---|---:|---:|---:|---:|---:|
| _(floor: empty program)_ | _5.057_ | _0.4_ | _1.5_ | _0.6_ | _0.2_ |
| `lcg` | 39.839 | 0.7 | 1.1 | 0.7 | 0.7 |
| `packet_classifier` | 47.776 | 0.7 | 0.9 | 0.7 | 0.7 |
| `ring_write` | 45.561 | 0.7 | 1.2 | 0.7 | 0.7 |
| `histogram_bins` | 41.211 | 0.6 | 1.1 | 0.7 | 0.6 |
| `prefix_scan` | 13.999 | 0.4 | 0.7 | 0.5 | 0.4 |
| `binary_search` | 48.678 | 0.6 | 1.7 | 0.7 | 0.7 |
| `sort_window` | 44.303 | 0.7 | 1.7 | 0.8 | 0.7 |
| `bloom_filter` | 19.256 | 0.4 | 1.2 | 0.6 | 0.5 |
| `hash_join` | 38.355 | 0.6 | 1.6 | 0.7 | 0.7 |
| `sieve` | 29.315 | 0.6 | 1.3 | 0.6 | 0.5 |
| `fib` | 34.293 | 0.6 | 1.4 | 0.5 | 0.5 |
| `collatz` | 21.588 | 0.5 | 1.7 | 0.6 | 0.5 |
| `matmul` | 31.748 | 0.6 | 0.8 | 0.7 | 0.6 |
| `json_parse` | 24.151 | 0.5 | 3.5 | 0.6 | 0.5 |
| `nbody` | 48.183 | 0.8 | 1.3 | 0.7 | 0.6 |
| `safe_record_array` | 72.416 | 0.7 | 1.4 | 0.8 | 0.8 |
| `payload_state_machine` | 167.468 | 0.9 | 2.5 | 0.8 | 0.8 |
| `captured_closure_queue` | 170.081 | 1.0 | 1.8 | 0.9 | 1.0 |
| `dynamic_method_mix` | 201.525 | 1.0 | 1.9 | 1.1 | 1.1 |
| `csv_table_pipeline` | 139.519 | 0.8 | 1.8 | 0.9 | 0.8 |
| `chacha20` | 48.973 | 0.6 | 7.4 | 0.8 | 0.7 |
| `poly1305` | 66.418 | 0.5 | 5.1 | 0.5 | 0.4 |
| `blake2b` | 55.407 | 0.7 | 1.4 | 0.9 | 0.8 |
| `sha512` | 55.995 | 0.7 | 1.4 | 0.8 | 0.8 |
| `x25519` | 137.626 | 0.6 | 4.5 | 0.4 | 0.3 |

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
| `matmul` | 12 | 25 | 7 | 931 | 4388 | 2138 |
| `json_parse` | 40 | 46 | 10 | 1021 | 4401 | 2168 |
| `nbody` | 13 | 27 | 8 | 934 | 4389 | 2139 |
| `safe_record_array` | 31 | 35 | 7 | 933 | 4389 | 2139 |
| `payload_state_machine` | 26 | 33 | 7 | 935 | 4390 | 2139 |
| `captured_closure_queue` | 36 | 38 | 9 | 939 | 4395 | 2142 |
| `dynamic_method_mix` | 35 | 37 | 9 | 937 | 4393 | 2141 |
| `csv_table_pipeline` | 68 | 68 | 17 | 965 | 4399 | 2148 |
| `chacha20` | 45 | 39 | 7 | 937 | 4389 | 2138 |
| `poly1305` | 38 | 34 | 7 | 935 | 4388 | 2138 |
| `blake2b` | 38 | 42 | 9 | 940 | 4391 | 2140 |
| `sha512` | 36 | 40 | 8 | 936 | 4390 | 2139 |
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
| _(floor: empty program)_ | _4_ | _379_ | _+9665 %_ | _12.029_ | _135.097_ | _+1023 %_ |
| `lcg` | 25 | 380 | +1425 % | 58.012 | 166.567 | +187 % |
| `packet_classifier` | 25 | 380 | +1429 % | 69.266 | 178.503 | +158 % |
| `ring_write` | 25 | 380 | +1425 % | 67.805 | 182.071 | +169 % |
| `histogram_bins` | 25 | 380 | +1421 % | 70.231 | 179.144 | +155 % |
| `prefix_scan` | 25 | 380 | +1404 % | 34.241 | 148.621 | +334 % |
| `binary_search` | 25 | 380 | +1419 % | 76.501 | 188.543 | +146 % |
| `sort_window` | 25 | 380 | +1405 % | 60.244 | 176.984 | +194 % |
| `bloom_filter` | 25 | 380 | +1412 % | 44.074 | 157.744 | +258 % |
| `hash_join` | 27 | 383 | +1317 % | 65.305 | 173.810 | +166 % |
| `sieve` | 25 | 380 | +1424 % | 50.288 | 162.264 | +223 % |
| `fib` | 25 | 380 | +1430 % | 60.958 | 175.142 | +187 % |
| `collatz` | 25 | 380 | +1430 % | 40.301 | 152.187 | +278 % |
| `matmul` | 25 | 380 | +1409 % | 53.828 | 165.025 | +207 % |
| `json_parse` | 46 | 394 | +757 % | 45.160 | 154.240 | +242 % |
| `nbody` | 27 | 382 | +1327 % | 62.268 | 174.386 | +180 % |
| `safe_record_array` | 35 | 382 | +987 % | 97.917 | 202.151 | +106 % |
| `payload_state_machine` | 33 | 383 | +1068 % | 181.254 | 295.305 | +63 % |
| `captured_closure_queue` | 38 | 385 | +917 % | 165.649 | 285.034 | +72 % |
| `dynamic_method_mix` | 37 | 384 | +946 % | 209.071 | 316.802 | +52 % |
| `csv_table_pipeline` | 68 | 403 | +493 % | 171.838 | 281.916 | +64 % |
| `chacha20` | 39 | 455 | +1080 % | 76.412 | 202.114 | +165 % |
| `poly1305` | 34 | 421 | +1129 % | 122.943 | 244.605 | +99 % |
| `blake2b` | 42 | 392 | +832 % | 78.185 | 182.558 | +133 % |
| `sha512` | 40 | 390 | +869 % | 82.180 | 196.580 | +139 % |
| `x25519` | 48 | 411 | +764 % | 246.806 | 369.538 | +50 % |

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
| _(floor: empty program)_ | _5.916_ | _70.803_ | _62.706_ | _50.090_ | _39.106_ | _52.878_ | _67.844_ |
| `lcg` | 6.283 | 81.973 | 68.543 | 37.083 | 39.997 | 57.559 | 69.259 |
| `packet_classifier` | 6.067 | 79.282 | 69.540 | 67.053 | 40.456 | 58.949 | 69.338 |
| `ring_write` | 11.433 | 85.350 | 78.159 | 36.985 | 39.949 | 58.295 | 71.641 |
| `histogram_bins` | 11.542 | 89.278 | 83.252 | 38.047 | 40.668 | 58.779 | 71.987 |
| `prefix_scan` | 11.769 | 90.457 | 81.100 | 38.672 | 40.529 | 59.929 | 72.434 |
| `binary_search` | 12.085 | 88.830 | 79.872 | 359.683 | 63.755 | 62.980 | 108.774 |
| `sort_window` | 12.457 | 95.699 | 87.001 | 40.971 | 70.460 | 64.639 | 78.888 |
| `bloom_filter` | 12.926 | 94.647 | 87.630 | 39.770 | 55.789 | 62.110 | 76.276 |
| `hash_join` | 15.677 | 146.696 | 131.721 | 61.349 | 50.000 | 92.478 | 105.545 |
| `sieve` | 12.112 | 92.085 | 86.044 | 42.514 | 39.737 | 68.557 | 80.113 |
| `fib` | 6.561 | 81.846 | 68.755 | 35.684 | 40.281 | 58.105 | 71.617 |
| `collatz` | 6.621 | 84.815 | 71.179 | 37.375 | 41.463 | 58.161 | 72.509 |
| `matmul` | 12.434 | 94.705 | 85.688 | 44.357 | 40.091 | 75.511 | 85.417 |
| `json_parse` | 39.254 | 341.076 | 276.283 | 62.854 | 40.874 | 144.109 | 129.395 |
| `nbody` | 13.120 | 97.561 | 98.127 | 51.280 | 40.543 | 76.866 | 89.408 |
| `safe_record_array` | 15.252 | 212.047 | 116.336 | 45.312 | 40.588 | 79.670 | 91.387 |
| `payload_state_machine` | 23.213 | 196.555 | 140.574 | 46.556 | 40.665 | 83.387 | 91.781 |
| `captured_closure_queue` | 18.636 | 239.659 | 143.497 | 50.897 | 40.287 | 102.616 | 104.044 |
| `dynamic_method_mix` | 17.455 | 237.995 | 141.453 | 48.914 | 40.630 | 96.912 | 99.733 |
| `csv_table_pipeline` | 71.615 | 544.074 | 466.086 | 127.513 | 40.694 | 209.881 | 213.246 |
| `chacha20` | 56.459 | 501.966 | 687.239 | 58.894 | 41.054 | 99.293 | 105.850 |
| `poly1305` | 46.944 | 347.812 | 353.642 | 63.652 | 40.343 | 101.411 | 111.378 |
| `blake2b` | 29.139 | 322.731 | 232.394 | 59.368 | 41.474 | 108.084 | 113.969 |
| `sha512` | 28.937 | 331.864 | 215.002 | 54.155 | 40.861 | 93.374 | 104.776 |
| `x25519` | 40.566 | 1070.610 | 697.015 | 460.861 | 47.262 | 513.415 | 544.617 |

## 7. Correctness gate

Each row is timed only when all ten cells print the same line as the
native NURL binary. The interpreter is inside the gate, not beside it:
a runtime that gets the wrong answer quickly is not a fast runtime.

| Benchmark | Output | Verdict |
|---|---|---|
| `lcg` | `-7585129161289236796` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `packet_classifier` | `4205972061` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `ring_write` | `8299504528805184357` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `histogram_bins` | `1215643728` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `prefix_scan` | `492982549` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `binary_search` | `805907445` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `sort_window` | `2815490238` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `bloom_filter` | `2351703` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `hash_join` | `6152419568754618368` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `sieve` | `664579` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `fib` | `9227465` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `collatz` | `350` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `matmul` | `393199` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `json_parse` | `20` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `nbody` | `4595260366167553674` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `safe_record_array` | `7272179836431339923` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `payload_state_machine` | `7410019181044824385` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `captured_closure_queue` | `1139091110298229923` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `dynamic_method_mix` | `1376727108579200197` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `csv_table_pipeline` | `4173891341820504351` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `chacha20` | `3720502699256473595` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `poly1305` | `2498856793803813402` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `blake2b` | `8590291023788228918` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `sha512` | `7091519178481951668` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |
| `x25519` | `6127485567278337128` | identical: 3 languages x {native, JIT, interpreter}, + NURL wasm `--no-gc-sections` |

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
