# Benchmark results — NURL vs C vs Rust vs Node vs Python

Generated `2026-12-12T16:59:28Z` by `bench/bench.sh`. **Do not edit by hand** — the next
run overwrites it. The machine-readable form of this same run is
[`results/latest.json`](results/latest.json), which is what the landing
page renders its table from.

## Environment

| Item | Value |
|---|---|
| Host | `GitHub Actions ubuntu-latest runner` |
| Kernel | `Linux 7.0.0-1020-azure x86_64` |
| CPU | AMD EPYC 9V74 80-Core Processor (4 logical cores) |
| Memory | 16366628 KiB |
| Commit | `e033f4df9cb15684481b262cf7b8b9640da67c3b` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/49000100264 |
| NURL | `v0.102.0` |
| C | clang version 23.1.5 (https://github.com/llvm/llvm-project 392dfff97d29b59d77e5cac6d4b6ef2585fe7117) |
| Rust | rustc 1.100.1 (20ddd0171 2026-11-25) |
| Node | v24.22.3 |
| Python | Python 3.14.4 |

| Setting | Value |
|---|---|
| NURL flags | `nurlc` → LLVM IR; `clang -O2 -flto=thin -c`; link `clang -O2 -flto=thin -Wl,-plugin-opt,O3` (ThinLTO backend at O3 — the standard `nurl.sh` release pipeline) |
| C flags | `clang -O2 -flto=thin -c`; link `clang -O2 -flto=thin -Wl,-plugin-opt,O3` — the identical pipeline, so neither column gets a backend the other lacks |
| Rust flags | `rustc -C opt-level=3` — rustc has no prelink/backend split; opt-level 3 is the `cargo build --release` default |
| Node / Python | `node` / `python3`, no flags |
| Timed runs per cell | up to 5, adaptive: as many as fit in 8000 ms |
| Timed compiles per cell | 3 (median) |
| Per-run timeout | 300 s |
| Workload scale | ×1 — the published contract (`--scale N` / `BENCH_SCALE=N` multiplies it) |

## 1. Run time (median wall clock, ms — lower is better)

Whole-process wall clock, start-up included. Every implementation of a
row prints the same line (section 3), so a row's cells are timings of the
same computation. **Bold** is the fastest cell in the row; `n/a` is a
language the row is not implemented in (bench/manifest.tsv).

| Benchmark | NURL | C | Rust | Node | Python |
|---|---:|---:|---:|---:|---:|
| _(floor: empty program)_ | _3.706_ | _3.711_ | _3.877_ | _30.140_ | _15.839_ |
| `lcg` | 46.389 | **46.368** | 46.604 | 1903.961 | 4947.288 |
| `packet_classifier` | 66.050 | **65.970** | 66.148 | 162.822 | 4379.881 |
| `ring_write` | **49.996** | 50.010 | 50.229 | 79.178 | 6506.678 |
| `histogram_bins` | 46.979 | **46.961** | 47.155 | 82.462 | 5858.959 |
| `prefix_scan` | 26.640 | **26.533** | 26.791 | 73.855 | 4202.418 |
| `binary_search` | **37.940** | 43.540 | 39.216 | 116.369 | 6460.134 |
| `sort_window` | 32.321 | **32.300** | 32.426 | 164.698 | 10889.060 |
| `bloom_filter` | **19.611** | 20.894 | 22.874 | 2813.212 | 7394.536 |
| `hash_join` | 29.264 | **29.117** | 32.433 | 3382.483 | 7215.318 |
| `sieve` | 26.358 | 30.010 | **25.831** | 78.420 | 3205.097 |
| `fib` | 35.490 | 35.419 | **30.478** | 149.166 | 1137.291 |
| `collatz` | 16.013 | **15.891** | 16.079 | 57.221 | 722.089 |
| `matmul` | **47.769** | 48.524 | 48.258 | 80.739 | 3292.631 |
| `json_parse` | **8.179** | 13.825 | 19.581 | 41.953 | 36.426 |
| `nbody` | **28.102** | 52.944 | 29.064 | 99.587 | 3298.960 |
| `safe_record_array` | 65.673 | **62.897** | 72.974 | n/a | n/a |
| `payload_state_machine` | 83.929 | 83.208 | **82.940** | n/a | n/a |
| `captured_closure_queue` | 100.047 | **96.867** | 114.171 | n/a | n/a |
| `dynamic_method_mix` | **130.812** | 131.046 | 161.140 | n/a | n/a |
| `csv_table_pipeline` | **89.584** | 103.816 | 93.796 | n/a | n/a |
| `chacha20` | **11.103** | 44.166 | 38.107 | n/a | n/a |
| `poly1305` | **14.727** | 25.850 | 26.195 | n/a | n/a |
| `blake2b` | **49.072** | 73.232 | 80.844 | n/a | n/a |
| `sha512` | 52.164 | **51.940** | 56.848 | n/a | n/a |
| `x25519` | **37.954** | 57.106 | 58.290 | n/a | n/a |

## 2. Compile time (median, ms)

NURL's compile is two stages: `nurlc` emits LLVM IR, then `clang`
lowers and links it against `stdlib/runtime.o`. **NURL total** is the
number comparable to the C and Rust columns: a cold compile, measured
against a wiped cache exactly as C and Rust pay their full cost every
time. **NURL rebuild** is the same compile again with the ThinLTO
cache warm — `nurl.sh`'s default on Linux (docs/BUILDING.md → The
ThinLTO cache) — which is what every build after the first costs; C
and Rust have no default equivalent (`ccache`/`sccache` are opt-in
add-ons). The floor row is what each toolchain costs for a program
that does nothing — for NURL that is dominated by the LTO link every
NURL binary pays for, so subtract it to read the marginal cost of the
benchmark itself. Node and Python have no column here: they compile
at run time, inside their own cells above.

| Benchmark | NURL `nurlc` | NURL `clang` | **NURL total** | NURL rebuild | C `clang` | Rust `rustc` |
|---|---:|---:|---:|---:|---:|---:|
| _(floor: empty program)_ | _6.116_ | _79.658_ | _**85.774**_ | _32.943_ | _44.042_ | _69.987_ |
| `lcg` | 6.094 | 85.216 | **91.310** | 32.667 | 51.330 | 78.165 |
| `packet_classifier` | 6.226 | 86.445 | **92.671** | 33.112 | 52.562 | 77.943 |
| `ring_write` | 12.308 | 87.970 | **100.278** | 39.403 | 53.421 | 80.139 |
| `histogram_bins` | 12.473 | 90.052 | **102.525** | 39.532 | 75.260 | 87.333 |
| `prefix_scan` | 12.347 | 89.563 | **101.910** | 39.080 | 57.057 | 83.562 |
| `binary_search` | 12.465 | 88.970 | **101.435** | 39.254 | 53.528 | 84.744 |
| `sort_window` | 12.578 | 90.268 | **102.846** | 39.430 | 61.183 | 90.129 |
| `bloom_filter` | 13.359 | 90.103 | **103.462** | 40.212 | 58.718 | 85.885 |
| `hash_join` | 16.722 | 154.808 | **171.530** | 43.588 | 121.665 | 138.384 |
| `sieve` | 12.626 | 88.660 | **101.286** | 39.503 | 61.865 | 91.616 |
| `fib` | 6.443 | 85.972 | **92.415** | 33.519 | 52.216 | 79.264 |
| `collatz` | 6.448 | 86.785 | **93.233** | 33.538 | 53.133 | 79.913 |
| `matmul` | 13.003 | 89.157 | **102.160** | 39.855 | 63.385 | 100.643 |
| `json_parse` | 44.565 | 265.079 | **309.644** | 71.663 | 95.265 | 182.652 |
| `nbody` | 14.230 | 94.668 | **108.898** | 41.790 | 77.685 | 116.120 |
| `safe_record_array` | 16.410 | 225.409 | **241.819** | 43.267 | 63.149 | 105.397 |
| `payload_state_machine` | 23.628 | 195.657 | **219.285** | 50.593 | 66.764 | 108.750 |
| `captured_closure_queue` | 20.224 | 246.847 | **267.071** | 47.359 | 74.782 | 136.167 |
| `dynamic_method_mix` | 19.101 | 241.680 | **260.781** | 46.391 | 71.537 | 129.746 |
| `csv_table_pipeline` | 81.848 | 491.180 | **573.028** | 109.431 | 188.704 | 286.245 |
| `chacha20` | 63.458 | 437.316 | **500.774** | 90.923 | 84.748 | 130.341 |
| `poly1305` | 53.816 | 260.500 | **314.316** | 81.038 | 88.991 | 143.521 |
| `blake2b` | 32.175 | 251.265 | **283.440** | 59.453 | 85.721 | 139.804 |
| `sha512` | 30.855 | 299.317 | **330.172** | 58.120 | 83.992 | 125.403 |
| `x25519` | 46.184 | 1166.347 | **1212.531** | 73.354 | 944.391 | 522.559 |

## 3. Correctness gate

Each row is timed only when all of its implementations print the same
line. A speed number for a program computing something else is worthless,
so a mismatch drops the row out of the tables above rather than being
reported as a fast cell.

| Benchmark | Output | Verdict |
|---|---|---|
| `lcg` | `-7585129161289236796` | identical across 5 languages |
| `packet_classifier` | `4205972061` | identical across 5 languages |
| `ring_write` | `8299504528805184357` | identical across 5 languages |
| `histogram_bins` | `1215643728` | identical across 5 languages |
| `prefix_scan` | `492982549` | identical across 5 languages |
| `binary_search` | `805907445` | identical across 5 languages |
| `sort_window` | `2815490238` | identical across 5 languages |
| `bloom_filter` | `2351703` | identical across 5 languages |
| `hash_join` | `6152419568754618368` | identical across 5 languages |
| `sieve` | `664579` | identical across 5 languages |
| `fib` | `9227465` | identical across 5 languages |
| `collatz` | `350` | identical across 5 languages |
| `matmul` | `393199` | identical across 5 languages |
| `json_parse` | `20` | identical across 5 languages |
| `nbody` | `4595260366167553674` | identical across 5 languages |
| `safe_record_array` | `7272179836431339923` | identical across 3 languages |
| `payload_state_machine` | `7410019181044824385` | identical across 3 languages |
| `captured_closure_queue` | `1139091110298229923` | identical across 3 languages |
| `dynamic_method_mix` | `1376727108579200197` | identical across 3 languages |
| `csv_table_pipeline` | `4173891341820504351` | identical across 3 languages |
| `chacha20` | `3720502699256473595` | identical across 3 languages |
| `poly1305` | `2498856793803813402` | identical across 3 languages |
| `blake2b` | `8590291023788228918` | identical across 3 languages |
| `sha512` | `7091519178481951668` | identical across 3 languages |
| `x25519` | `6127485567278337128` | identical across 3 languages |

## 4. Reading the numbers

* A cell near the floor row is mostly process start-up, dynamic linking
  and page faults rather than the benchmark. The rows worth comparing are
  the ones in the tens of milliseconds and up.
* All three compiled back ends are LLVM-based and all three are allowed to
  be clever: LLVM will fold an affine recurrence or unroll a loop by a
  different factor in each language. A cell measures optimised throughput
  of the same algorithm, not the source-level iteration count.
* Nine of the original fifteen benchmarks are defined over 64-bit unsigned integers.
  Python has arbitrary-precision integers and masks; JS has no 64-bit
  integer at all, so those rows use `BigInt` where the algorithm genuinely
  needs 64 bits and Numbers with `Math.imul` where 32 bits suffice. Each
  file says which and why. That gap *is* part of what this table reports.
* `nbody` is the counterweight to the row above, and the only row defined
  over IEEE-754 doubles rather than integers. That is the type JavaScript
  does have — its one numeric type is the double — so Node runs the same
  arithmetic as the compiled backends with no representation tax, and lands
  near 2x C instead of the 30-50x the BigInt rows cost it. It is also the
  only row whose critical path runs through the FPU's long-latency sqrt and
  divide units rather than the integer ALU. All five ports use the same
  operation order and the same struct-of-arrays layout, so the checksum —
  the final energy's bit pattern — is exact across all five.
* `json_parse` is the one row whose gate is "every parser accepted the
  document" rather than a structural checksum: each language uses the
  parser in its own box (Python `json`, Node `JSON.parse`, NURL
  `stdlib/ext/json.nu`), and C and Rust — whose boxes are empty — carry a
  small hand-written recursive-descent parser in the benchmark file.
* `chacha20`, `poly1305`, `blake2b`, `sha512` and `x25519` are NURL / C /
  Rust only. Their NURL file is a driver around the standard library's own
  implementation (stdlib/std/chacha20poly1305.nu, hash_blake2b.nu,
  hash_sha512.nu, x25519.nu) — the row measures the stdlib a NURL program
  actually gets. C and Rust, whose standard libraries have none of the
  five, carry the same formulation written out by hand: Poly1305 at
  radix 2^64 and the donna-c64 X25519 field at radix 2^51, both with
  native 128-bit products. ChaCha20 is the one deliberate difference: C
  and Rust run the scalar RFC rounds, while the stdlib runs it on `v128`
  lanes (`v256` lanes in its x86-64-v3 clone). Each source names its
  RFC/FIPS test vector; x25519 at x1 reproduces RFC 7748's 1000-iteration
  value.
* `safe_record_array`, `payload_state_machine`, `captured_closure_queue`,
  `dynamic_method_mix` and `csv_table_pipeline` are NURL / C / Rust only.
  Each measures one language mechanism — by-value records in a checked
  Vec, payload-bearing enums and results, the closure ABI, trait-object
  dispatch, and the stdlib CSVTable parser with its zero-copy views — and
  is written in safe NURL (no `unsafe`). C spells closures and trait
  objects as the { code, environment } pairs they lower to, and carries
  the CSVTable layout by hand; see bench/README.md for what differs.
* Wall clock on a machine that was not quiesced drifts a few per cent
  between runs, and more on a shared CI runner. Compare deltas between
  runs of the same workflow, not absolutes across machines.
