# Benchmark results — NURL vs C vs Rust vs Node vs Python

Generated `2026-12-07T11:36:14Z` by `bench/bench.sh`. **Do not edit by hand** — the next
run overwrites it. The machine-readable form of this same run is
[`results/latest.json`](results/latest.json), which is what the landing
page renders its table from.

## Environment

| Item | Value |
|---|---|
| Host | `GitHub Actions ubuntu-latest runner` |
| Kernel | `Linux 7.0.0-1020-azure x86_64` |
| CPU | AMD EPYC 9V74 80-Core Processor (4 logical cores) |
| Memory | 16366632 KiB |
| Commit | `112b8ae3cc943910eca7c609a8820af25f1729ca` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/47810632122 |
| NURL | `v0.99.0-13-g112b8ae3c` |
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
| _(floor: empty program)_ | _3.005_ | _2.925_ | _3.125_ | _24.292_ | _12.654_ |
| `lcg` | **36.041** | 36.264 | 36.605 | 1478.802 | 4005.175 |
| `packet_classifier` | 51.575 | 51.473 | **51.452** | 128.411 | 3480.688 |
| `ring_write` | **39.254** | 39.256 | 39.264 | 62.194 | 4898.224 |
| `histogram_bins` | 36.760 | **36.497** | 36.628 | 63.424 | 4426.413 |
| `prefix_scan` | **20.737** | 20.797 | 21.140 | 59.646 | 3294.989 |
| `binary_search` | 34.308 | 34.301 | **30.821** | 92.643 | 5015.016 |
| `sort_window` | 25.178 | **25.087** | 25.317 | 128.424 | 8813.668 |
| `bloom_filter` | **15.296** | 16.283 | 17.868 | 2184.313 | 5613.257 |
| `hash_join` | 22.905 | **22.862** | 25.375 | 2667.378 | 5714.836 |
| `sieve` | 21.247 | 23.551 | **20.668** | 62.741 | 2470.444 |
| `fib` | 28.147 | 28.218 | **24.049** | 118.816 | 869.765 |
| `collatz` | **12.579** | 12.585 | 12.848 | 47.223 | 536.889 |
| `matmul` | **37.042** | 37.972 | 38.742 | 63.569 | 2441.731 |
| `json_parse` | **6.484** | 10.901 | 15.262 | 33.291 | 28.354 |
| `nbody` | **22.058** | 41.139 | 22.850 | 78.288 | 2485.624 |
| `safe_record_array` | 50.313 | **48.706** | 56.609 | n/a | n/a |
| `payload_state_machine` | 67.038 | 64.614 | **64.490** | n/a | n/a |
| `captured_closure_queue` | 77.868 | **75.400** | 88.815 | n/a | n/a |
| `dynamic_method_mix` | 109.321 | **101.802** | 125.305 | n/a | n/a |
| `csv_table_pipeline` | **70.967** | 82.477 | 73.293 | n/a | n/a |
| `chacha20` | **6.244** | 34.292 | 29.443 | n/a | n/a |
| `poly1305` | **12.512** | 20.084 | 20.421 | n/a | n/a |
| `blake2b` | **38.738** | 56.918 | 62.512 | n/a | n/a |
| `sha512` | 40.671 | **40.361** | 44.218 | n/a | n/a |
| `x25519` | **30.894** | 44.549 | 45.478 | n/a | n/a |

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
| _(floor: empty program)_ | _5.446_ | _68.289_ | _**73.735**_ | _27.723_ | _38.135_ | _56.925_ |
| `lcg` | 5.714 | 68.107 | **73.821** | 27.437 | 44.723 | 64.891 |
| `packet_classifier` | 5.810 | 68.936 | **74.746** | 27.765 | 42.786 | 64.461 |
| `ring_write` | 11.309 | 72.244 | **83.553** | 33.665 | 44.939 | 67.325 |
| `histogram_bins` | 11.323 | 72.865 | **84.188** | 33.789 | 61.908 | 72.308 |
| `prefix_scan` | 11.267 | 71.051 | **82.318** | 33.162 | 45.615 | 67.589 |
| `binary_search` | 11.596 | 71.988 | **83.584** | 33.699 | 46.609 | 73.983 |
| `sort_window` | 11.430 | 70.936 | **82.366** | 33.102 | 49.508 | 74.884 |
| `bloom_filter` | 11.992 | 72.013 | **84.005** | 34.029 | 47.493 | 69.501 |
| `hash_join` | 14.779 | 118.868 | **133.647** | 36.559 | 97.119 | 106.850 |
| `sieve` | 11.540 | 70.106 | **81.646** | 33.421 | 50.217 | 74.451 |
| `fib` | 6.045 | 69.641 | **75.686** | 28.053 | 43.728 | 65.380 |
| `collatz` | 6.310 | 74.066 | **80.376** | 29.138 | 43.552 | 66.542 |
| `matmul` | 11.944 | 72.520 | **84.464** | 33.976 | 52.078 | 82.426 |
| `json_parse` | 37.147 | 206.983 | **244.130** | 59.199 | 76.351 | 147.179 |
| `nbody` | 12.721 | 74.714 | **87.435** | 34.932 | 62.292 | 94.957 |
| `safe_record_array` | 14.832 | 181.620 | **196.452** | 37.490 | 52.529 | 107.102 |
| `payload_state_machine` | 22.156 | 155.327 | **177.483** | 44.454 | 54.579 | 89.941 |
| `captured_closure_queue` | 17.698 | 195.706 | **213.404** | 40.144 | 62.124 | 109.666 |
| `dynamic_method_mix` | 16.634 | 191.927 | **208.561** | 39.280 | 59.315 | 103.264 |
| `csv_table_pipeline` | 67.270 | 397.140 | **464.410** | 90.562 | 148.958 | 222.037 |
| `chacha20` | 51.936 | 357.431 | **409.367** | 74.269 | 68.202 | 105.013 |
| `poly1305` | 43.702 | 209.240 | **252.942** | 67.766 | 72.002 | 115.970 |
| `blake2b` | 28.666 | 201.493 | **230.159** | 51.234 | 68.585 | 112.696 |
| `sha512` | 26.949 | 240.081 | **267.030** | 49.541 | 68.340 | 100.594 |
| `x25519` | 39.353 | 822.948 | **862.301** | 61.857 | 741.633 | 410.414 |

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
