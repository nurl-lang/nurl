# WebAssembly benchmark results — NURL native vs NURL wasm

Generated `2026-12-29T07:11:50Z` by `bench/wasmbench.sh`. **Do not edit by hand** —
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
| Kernel | `Linux 7.0.0-1024-azure x86_64` |
| CPU | INTEL(R) XEON(R) PLATINUM 8573C (4 logical cores) |
| Memory | 16365588 KiB |
| Commit | `614fcc637752b6e3e27dad31550ab8c05d616344` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/52469167056 |
| NURL | `v0.106.0-53-g614fcc637` |
| C | clang version 23.1.5 (https://github.com/llvm/llvm-project 392dfff97d29b59d77e5cac6d4b6ef2585fe7117) |
| Rust | rustc 1.101.0 (4fe83d837 2026-12-22) |

| Component | Value |
|---|---|
| NURL → wasm | `packages/wasmbuilder` (wasmbuilder 0.4.1), built from this repo |
| C → wasm | `zig 0.17.1 cc --target=wasm32-wasi` |
| Rust → wasm | `rustc --target wasm32-wasip1` |
| wasm runtime (reference) | `wasmtime 48.0.2 (e9f1ea232 2026-09-10)` — Cranelift JIT |
| wasm runtime (NURL) | `packages/nwasm` (nwasm 3.16.2 (pure NURL)) — register-allocating JIT, template JIT and interpreter, built from this repo, `NURL_SPLIT=0` (release build; see below) |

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
| _(floor: empty program)_ | _2.923_ | _26.434_ | _9.0_ | _2.858_ | _8.483_ | _3.0_ | _2.851_ | _33.568_ | _11.8_ |
| `lcg` | 41.562 | 64.906 | 1.6 | 41.592 | 66.491 | 1.6 | 41.656 | 73.544 | 1.8 |
| `packet_classifier` | 65.026 | 74.697 | 1.1 | 71.305 | 74.332 | 1.0 | 70.883 | 85.377 | 1.2 |
| `ring_write` | 45.272 | 81.414 | 1.8 | 44.927 | 77.043 | 1.7 | 45.183 | 86.457 | 1.9 |
| `histogram_bins` | 42.199 | 79.140 | 1.9 | 42.028 | 73.576 | 1.8 | 42.501 | 82.937 | 2.0 |
| `prefix_scan` | 24.044 | 38.239 | 1.6 | 23.627 | 38.982 | 1.6 | 24.222 | 47.518 | 2.0 |
| `binary_search` | 40.330 | 87.795 | 2.2 | 28.472 | 80.974 | 2.8 | 46.651 | 96.456 | 2.1 |
| `sort_window` | 42.823 | 62.315 | 1.5 | 67.622 | 61.712 | 0.9 | 41.701 | 70.924 | 1.7 |
| `bloom_filter` | 15.691 | 42.842 | 2.7 | 15.746 | 47.355 | 3.0 | 15.980 | 49.752 | 3.1 |
| `hash_join` | 25.349 | 73.341 | 2.9 | 29.344 | 65.741 | 2.2 | 29.142 | 79.741 | 2.7 |
| `sieve` | 38.916 | 75.427 | 1.9 | 40.568 | 74.105 | 1.8 | 41.626 | 85.064 | 2.0 |
| `fib` | 30.732 | 69.837 | 2.3 | 27.450 | 67.817 | 2.5 | 30.670 | 73.853 | 2.4 |
| `collatz` | 17.516 | 46.077 | 2.6 | 17.434 | 46.742 | 2.7 | 17.406 | 54.001 | 3.1 |
| `matmul` | 21.867 | 51.500 | 2.4 | 21.996 | 51.042 | 2.3 | 21.870 | 57.872 | 2.6 |
| `json_parse` | 6.623 | 50.704 | 7.7 | 10.435 | 39.577 | 3.8 | 14.265 | 55.041 | 3.9 |
| `nbody` | 33.685 | 66.051 | 2.0 | 34.791 | 57.015 | 1.6 | 31.317 | 74.621 | 2.4 |
| `safe_record_array` | 62.502 | 104.463 | 1.7 | 60.999 | 103.202 | 1.7 | 65.917 | 109.431 | 1.7 |
| `payload_state_machine` | 84.639 | 157.525 | 1.9 | 82.858 | 152.759 | 1.8 | 81.765 | 154.924 | 1.9 |
| `captured_closure_queue` | 95.098 | 197.825 | 2.1 | 90.888 | 182.528 | 2.0 | 103.120 | 204.830 | 2.0 |
| `dynamic_method_mix` | 124.998 | 217.836 | 1.7 | 117.609 | 204.803 | 1.7 | 116.746 | 220.120 | 1.9 |
| `csv_table_pipeline` | 79.336 | 145.534 | 1.8 | 99.715 | 175.400 | 1.8 | 91.786 | 177.067 | 1.9 |
| `chacha20` | 6.216 | 68.277 | 11.0 | 35.143 | 75.680 | 2.2 | 36.321 | 78.694 | 2.2 |
| `poly1305` | 11.553 | 117.045 | 10.1 | 24.145 | 112.042 | 4.6 | 24.535 | 132.076 | 5.4 |
| `blake2b` | 32.355 | 77.151 | 2.4 | 50.753 | 92.176 | 1.8 | 53.057 | 115.520 | 2.2 |
| `sha512` | 32.779 | 80.417 | 2.5 | 45.149 | 82.308 | 1.8 | 46.058 | 88.186 | 1.9 |
| `x25519` | 30.354 | 251.612 | 8.3 | 48.933 | 325.785 | 6.7 | 45.735 | 392.698 | 8.6 |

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
| `lcg` | 1.0 | — | 1.5 | 1.0 |
| `packet_classifier` | 0.8 | — | 1.0 | 0.8 |
| `ring_write` | 1.3 | — | 1.6 | 1.2 |
| `histogram_bins` | 1.3 | — | 1.7 | 1.2 |
| `prefix_scan` | — | — | 1.5 | — |
| `binary_search` | 1.6 | — | 2.8 | 1.4 |
| `sort_window` | 0.9 | — | 0.8 | 1.0 |
| `bloom_filter` | — | — | 3.0 | — |
| `hash_join` | 2.1 | — | 2.2 | 1.8 |
| `sieve` | 1.4 | — | 1.7 | 1.3 |
| `fib` | 1.6 | — | 2.4 | 1.4 |
| `collatz` | — | — | 2.6 | — |
| `matmul` | — | — | 2.2 | — |
| `json_parse` | — | — | 4.1 | — |
| `nbody` | 1.3 | — | 1.5 | 1.4 |
| `safe_record_array` | 1.3 | — | 1.6 | 1.2 |
| `payload_state_machine` | 1.6 | — | 1.8 | 1.5 |
| `captured_closure_queue` | 1.9 | 1.7 | 2.0 | 1.7 |
| `dynamic_method_mix` | 1.6 | 1.5 | 1.7 | 1.6 |
| `csv_table_pipeline` | 1.6 | — | 1.7 | 1.6 |
| `chacha20` | 12.7 | — | 2.1 | 1.3 |
| `poly1305` | 10.5 | — | 4.9 | 4.5 |
| `blake2b` | 1.7 | — | 1.7 | 1.6 |
| `sha512` | 1.8 | — | 1.7 | 1.3 |
| `x25519` | 8.2 | 8.0 | 6.9 | 8.4 |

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
| _(floor: empty program)_ | _26.434_ | _**3.492**_ | _8.483_ | _3.525_ | _33.568_ | _4.692_ |
| `lcg` | 64.906 | **42.942** | 66.491 | 44.090 | 73.544 | 44.374 |
| `packet_classifier` | 74.697 | **53.477** | 74.332 | 54.102 | 85.377 | 54.638 |
| `ring_write` | 81.414 | **47.944** | 77.043 | 48.711 | 86.457 | 50.085 |
| `histogram_bins` | 79.140 | 45.785 | 73.576 | **44.842** | 82.937 | 45.667 |
| `prefix_scan` | 38.239 | **10.923** | 38.982 | 14.518 | 47.518 | 13.149 |
| `binary_search` | 87.795 | **44.848** | 80.974 | 47.413 | 96.456 | 46.617 |
| `sort_window` | 62.315 | **35.993** | 61.712 | 37.643 | 70.924 | 36.883 |
| `bloom_filter` | 42.842 | 20.463 | 47.355 | **16.662** | 49.752 | 24.034 |
| `hash_join` | 73.341 | **37.706** | 65.741 | 39.961 | 79.741 | 41.447 |
| `sieve` | 75.427 | 45.581 | 74.105 | **44.392** | 85.064 | 46.191 |
| `fib` | 69.837 | **31.883** | 67.817 | 32.355 | 73.853 | 32.720 |
| `collatz` | 46.077 | **17.400** | 46.742 | 18.831 | 54.001 | 19.805 |
| `matmul` | 51.500 | **22.130** | 51.042 | 27.134 | 57.872 | 26.439 |
| `json_parse` | 50.704 | 16.203 | 39.577 | **10.714** | 55.041 | 18.186 |
| `nbody` | 66.051 | **36.169** | 57.015 | 37.021 | 74.621 | 38.838 |
| `safe_record_array` | 104.463 | **74.751** | 103.202 | 78.133 | 109.431 | 79.634 |
| `payload_state_machine` | 157.525 | **114.025** | 152.759 | 115.363 | 154.924 | 118.767 |
| `captured_closure_queue` | 197.825 | 129.269 | 182.528 | **125.507** | 204.830 | 137.599 |
| `dynamic_method_mix` | 217.836 | **154.297** | 204.803 | 158.418 | 220.120 | 157.064 |
| `csv_table_pipeline` | 145.534 | **100.346** | 175.400 | 115.109 | 177.067 | 128.287 |
| `chacha20` | 68.277 | 41.937 | 75.680 | **41.434** | 78.694 | 48.582 |
| `poly1305` | 117.045 | 39.694 | 112.042 | **35.720** | 132.076 | 42.195 |
| `blake2b` | 77.151 | **45.970** | 92.176 | 56.805 | 115.520 | 74.911 |
| `sha512` | 80.417 | **53.515** | 82.308 | 59.989 | 88.186 | 57.623 |
| `x25519` | 251.612 | **84.092** | 325.785 | 103.751 | 392.698 | 105.761 |

`nwasm` is faster than the reference runtime on 25 of 25 NURL modules,
25 of 25 C modules and 25 of 25 Rust modules.

The same cells as ratios: `vs JIT` is `nwasm` ÷ the reference runtime
for the same module, `vs native` is the NURL module on `nwasm` ÷ the
native NURL binary.

| Benchmark | NURL on `nwasm` | vs JIT | vs native | C vs JIT | Rust vs JIT |
|---|---:|---:|---:|---:|---:|
| _(floor: empty program)_ | _3.492_ | _0.1_ | _1.2_ | _0.4_ | _0.1_ |
| `lcg` | 42.942 | 0.7 | 1.0 | 0.7 | 0.6 |
| `packet_classifier` | 53.477 | 0.7 | 0.8 | 0.7 | 0.6 |
| `ring_write` | 47.944 | 0.6 | 1.1 | 0.6 | 0.6 |
| `histogram_bins` | 45.785 | 0.6 | 1.1 | 0.6 | 0.6 |
| `prefix_scan` | 10.923 | 0.3 | 0.5 | 0.4 | 0.3 |
| `binary_search` | 44.848 | 0.5 | 1.1 | 0.6 | 0.5 |
| `sort_window` | 35.993 | 0.6 | 0.8 | 0.6 | 0.5 |
| `bloom_filter` | 20.463 | 0.5 | 1.3 | 0.4 | 0.5 |
| `hash_join` | 37.706 | 0.5 | 1.5 | 0.6 | 0.5 |
| `sieve` | 45.581 | 0.6 | 1.2 | 0.6 | 0.5 |
| `fib` | 31.883 | 0.5 | 1.0 | 0.5 | 0.4 |
| `collatz` | 17.400 | 0.4 | 1.0 | 0.4 | 0.4 |
| `matmul` | 22.130 | 0.4 | 1.0 | 0.5 | 0.5 |
| `json_parse` | 16.203 | 0.3 | 2.4 | 0.3 | 0.3 |
| `nbody` | 36.169 | 0.5 | 1.1 | 0.6 | 0.5 |
| `safe_record_array` | 74.751 | 0.7 | 1.2 | 0.8 | 0.7 |
| `payload_state_machine` | 114.025 | 0.7 | 1.3 | 0.8 | 0.8 |
| `captured_closure_queue` | 129.269 | 0.7 | 1.4 | 0.7 | 0.7 |
| `dynamic_method_mix` | 154.297 | 0.7 | 1.2 | 0.8 | 0.7 |
| `csv_table_pipeline` | 100.346 | 0.7 | 1.3 | 0.7 | 0.7 |
| `chacha20` | 41.937 | 0.6 | 6.7 | 0.5 | 0.6 |
| `poly1305` | 39.694 | 0.3 | 3.4 | 0.3 | 0.3 |
| `blake2b` | 45.970 | 0.6 | 1.4 | 0.6 | 0.6 |
| `sha512` | 53.515 | 0.7 | 1.6 | 0.7 | 0.7 |
| `x25519` | 84.092 | 0.3 | 2.8 | 0.3 | 0.3 |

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
| `lcg` | 19 | 26 | 6 | 930 | 4500 | 2171 |
| `packet_classifier` | 19 | 26 | 6 | 930 | 4500 | 2171 |
| `ring_write` | 20 | 27 | 6 | 930 | 4500 | 2171 |
| `histogram_bins` | 20 | 27 | 6 | 930 | 4500 | 2171 |
| `prefix_scan` | 20 | 27 | 6 | 931 | 4500 | 2171 |
| `binary_search` | 21 | 27 | 7 | 931 | 4501 | 2172 |
| `sort_window` | 21 | 27 | 6 | 931 | 4500 | 2171 |
| `bloom_filter` | 20 | 27 | 6 | 931 | 4500 | 2171 |
| `hash_join` | 27 | 30 | 8 | 938 | 4502 | 2173 |
| `sieve` | 21 | 27 | 7 | 931 | 4499 | 2171 |
| `fib` | 19 | 26 | 6 | 930 | 4499 | 2171 |
| `collatz` | 19 | 26 | 6 | 930 | 4499 | 2171 |
| `matmul` | 21 | 27 | 7 | 931 | 4500 | 2172 |
| `json_parse` | 53 | 55 | 10 | 1021 | 4513 | 2203 |
| `nbody` | 22 | 29 | 8 | 934 | 4501 | 2172 |
| `safe_record_array` | 35 | 29 | 7 | 933 | 4501 | 2172 |
| `payload_state_machine` | 31 | 30 | 7 | 935 | 4502 | 2173 |
| `captured_closure_queue` | 40 | 37 | 9 | 939 | 4507 | 2176 |
| `dynamic_method_mix` | 38 | 36 | 9 | 937 | 4505 | 2174 |
| `csv_table_pipeline` | 78 | 73 | 17 | 965 | 4511 | 2182 |
| `chacha20` | 49 | 35 | 7 | 937 | 4501 | 2172 |
| `poly1305` | 42 | 31 | 7 | 935 | 4500 | 2172 |
| `blake2b` | 51 | 37 | 9 | 940 | 4503 | 2174 |
| `sha512` | 60 | 39 | 8 | 936 | 4502 | 2173 |
| `x25519` | 50 | 44 | 39 | 1176 | 4533 | 2226 |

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
| _(floor: empty program)_ | _26_ | _317_ | _+1133 %_ | _26.434_ | _132.735_ | _+402 %_ |
| `lcg` | 26 | 317 | +1102 % | 64.906 | 166.110 | +156 % |
| `packet_classifier` | 26 | 317 | +1107 % | 74.697 | 175.573 | +135 % |
| `ring_write` | 27 | 318 | +1073 % | 81.414 | 176.807 | +117 % |
| `histogram_bins` | 27 | 318 | +1070 % | 79.140 | 174.908 | +121 % |
| `prefix_scan` | 27 | 318 | +1089 % | 38.239 | 143.798 | +276 % |
| `binary_search` | 27 | 318 | +1070 % | 87.795 | 184.910 | +111 % |
| `sort_window` | 27 | 318 | +1085 % | 62.315 | 160.168 | +157 % |
| `bloom_filter` | 27 | 318 | +1066 % | 42.842 | 145.828 | +240 % |
| `hash_join` | 30 | 320 | +983 % | 73.341 | 173.166 | +136 % |
| `sieve` | 27 | 318 | +1071 % | 75.427 | 171.916 | +128 % |
| `fib` | 26 | 317 | +1107 % | 69.837 | 174.462 | +150 % |
| `collatz` | 26 | 317 | +1108 % | 46.077 | 149.124 | +224 % |
| `matmul` | 27 | 318 | +1062 % | 51.500 | 150.782 | +193 % |
| `json_parse` | 55 | 341 | +517 % | 50.704 | 149.887 | +196 % |
| `nbody` | 29 | 320 | +1002 % | 66.051 | 158.587 | +140 % |
| `safe_record_array` | 29 | 319 | +999 % | 104.463 | 204.499 | +96 % |
| `payload_state_machine` | 30 | 320 | +981 % | 157.525 | 250.658 | +59 % |
| `captured_closure_queue` | 37 | 327 | +780 % | 197.825 | 291.639 | +47 % |
| `dynamic_method_mix` | 36 | 326 | +800 % | 217.836 | 313.793 | +44 % |
| `csv_table_pipeline` | 73 | 363 | +397 % | 145.534 | 245.927 | +69 % |
| `chacha20` | 35 | 325 | +826 % | 68.277 | 163.959 | +140 % |
| `poly1305` | 31 | 321 | +935 % | 117.045 | 212.203 | +81 % |
| `blake2b` | 37 | 328 | +775 % | 77.151 | 170.797 | +121 % |
| `sha512` | 39 | 329 | +750 % | 80.417 | 170.222 | +112 % |
| `x25519` | 44 | 334 | +662 % | 251.612 | 351.177 | +40 % |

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
| _(floor: empty program)_ | _5.325_ | _116.893_ | _94.237_ | _27.892_ | _35.549_ | _51.848_ | _66.277_ |
| `lcg` | 5.687 | 126.034 | 99.620 | 33.071 | 35.389 | 58.339 | 72.569 |
| `packet_classifier` | 5.754 | 128.339 | 100.939 | 34.067 | 35.898 | 58.879 | 73.454 |
| `ring_write` | 9.153 | 138.080 | 112.728 | 34.204 | 35.404 | 59.922 | 74.498 |
| `histogram_bins` | 9.303 | 141.429 | 114.124 | 36.477 | 37.689 | 62.027 | 75.490 |
| `prefix_scan` | 9.305 | 137.246 | 111.726 | 37.161 | 35.385 | 62.028 | 76.944 |
| `binary_search` | 9.035 | 142.251 | 116.163 | 35.692 | 35.562 | 63.916 | 78.818 |
| `sort_window` | 9.580 | 149.225 | 119.199 | 39.671 | 34.714 | 68.213 | 81.853 |
| `bloom_filter` | 9.913 | 145.372 | 121.564 | 39.017 | 35.058 | 65.744 | 78.445 |
| `hash_join` | 12.665 | 207.433 | 172.977 | 64.133 | 36.212 | 98.086 | 113.973 |
| `sieve` | 9.374 | 145.143 | 117.443 | 41.116 | 35.022 | 71.118 | 83.713 |
| `fib` | 5.490 | 118.079 | 93.171 | 32.003 | 32.480 | 55.366 | 68.833 |
| `collatz` | 6.013 | 130.690 | 103.973 | 34.229 | 35.311 | 58.896 | 73.408 |
| `matmul` | 9.594 | 147.359 | 119.449 | 43.002 | 35.525 | 79.004 | 90.759 |
| `json_parse` | 52.128 | 537.147 | 524.476 | 67.611 | 36.158 | 162.391 | 145.550 |
| `nbody` | 10.371 | 150.028 | 132.139 | 52.501 | 35.364 | 81.774 | 93.660 |
| `safe_record_array` | 14.555 | 271.196 | 159.655 | 42.813 | 34.796 | 82.830 | 94.806 |
| `payload_state_machine` | 20.653 | 249.748 | 170.372 | 45.335 | 35.425 | 87.540 | 96.655 |
| `captured_closure_queue` | 18.254 | 305.226 | 237.533 | 50.676 | 35.412 | 113.766 | 113.397 |
| `dynamic_method_mix` | 17.116 | 291.732 | 231.221 | 48.725 | 35.045 | 104.617 | 110.313 |
| `csv_table_pipeline` | 59.387 | 714.000 | 756.477 | 140.957 | 35.865 | 235.144 | 240.689 |
| `chacha20` | 40.409 | 568.851 | 358.868 | 61.079 | 35.360 | 100.598 | 111.440 |
| `poly1305` | 30.240 | 406.310 | 238.967 | 65.038 | 34.873 | 107.119 | 120.170 |
| `blake2b` | 30.190 | 580.309 | 388.917 | 60.106 | 34.830 | 113.846 | 120.308 |
| `sha512` | 36.046 | 1166.371 | 514.735 | 52.352 | 35.610 | 102.426 | 110.032 |
| `x25519` | 35.746 | 1329.105 | 842.666 | 528.022 | 36.865 | 591.508 | 609.929 |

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
