# Benchmark results — NURL vs C vs Rust vs Node vs Python

Generated `2026-12-24T08:55:54Z` by `bench/bench.sh`. **Do not edit by hand** — the next
run overwrites it. The machine-readable form of this same run is
[`results/latest.json`](results/latest.json), which is what the landing
page renders its table from.

## Environment

| Item | Value |
|---|---|
| Host | `GitHub Actions ubuntu-latest runner` |
| Kernel | `Linux 7.0.0-1024-azure x86_64` |
| CPU | AMD EPYC 9V74 80-Core Processor (4 logical cores) |
| Memory | 16366600 KiB |
| Commit | `d358cb80ab8dc5ff4fd85fb7914123a110ff3bd7` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/51548912788 |
| NURL | `v0.105.0-108-gd358cb80a` |
| C | clang version 23.1.5 (https://github.com/llvm/llvm-project 392dfff97d29b59d77e5cac6d4b6ef2585fe7117) |
| Rust | rustc 1.100.1 (20ddd0171 2026-11-25) |
| Node | v24.24.0 |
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
| _(floor: empty program)_ | _2.934_ | _2.859_ | _3.116_ | _24.912_ | _12.906_ |
| `lcg` | 36.139 | **36.104** | 36.306 | 1458.738 | 4058.311 |
| `packet_classifier` | 51.438 | **51.345** | 51.566 | 128.233 | 3563.213 |
| `ring_write` | 38.828 | **38.737** | 38.951 | 62.897 | 5306.422 |
| `histogram_bins` | 36.563 | **36.372** | 36.538 | 62.354 | 4365.384 |
| `prefix_scan` | **20.729** | **20.729** | 20.832 | 57.207 | 3324.578 |
| `binary_search` | **28.735** | 34.290 | 30.631 | 92.248 | 5631.325 |
| `sort_window` | 25.618 | **25.556** | 25.663 | 131.424 | 8655.993 |
| `bloom_filter` | **15.633** | 16.541 | 18.182 | 2156.095 | 5632.893 |
| `hash_join` | 22.879 | **22.854** | 25.332 | 2624.084 | 5645.374 |
| `sieve` | 21.166 | 24.049 | **21.073** | 62.510 | 2522.926 |
| `fib` | 24.455 | 27.569 | **23.829** | 118.627 | 887.503 |
| `collatz` | **12.380** | 12.496 | 12.528 | 44.992 | 557.103 |
| `matmul` | **37.261** | 37.875 | 37.608 | 62.279 | 2370.678 |
| `json_parse` | **6.283** | 10.879 | 15.276 | 34.941 | 29.479 |
| `nbody` | **22.080** | 41.143 | 22.938 | 78.243 | 2459.137 |
| `safe_record_array` | 51.000 | **48.584** | 56.547 | n/a | n/a |
| `payload_state_machine` | 66.663 | 64.593 | **64.566** | n/a | n/a |
| `captured_closure_queue` | 79.731 | **75.175** | 88.666 | n/a | n/a |
| `dynamic_method_mix` | 107.750 | **101.970** | 125.559 | n/a | n/a |
| `csv_table_pipeline` | **70.672** | 80.148 | 73.428 | n/a | n/a |
| `chacha20` | **6.370** | 34.151 | 29.422 | n/a | n/a |
| `poly1305` | **12.493** | 20.004 | 20.264 | n/a | n/a |
| `blake2b` | **38.184** | 56.800 | 62.596 | n/a | n/a |
| `sha512` | 40.541 | **40.186** | 44.325 | n/a | n/a |
| `x25519` | **30.230** | 44.358 | 45.152 | n/a | n/a |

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
| _(floor: empty program)_ | _4.939_ | _75.402_ | _**80.341**_ | _27.076_ | _35.815_ | _57.168_ |
| `lcg` | 5.205 | 79.624 | **84.829** | 27.510 | 42.768 | 64.880 |
| `packet_classifier` | 5.314 | 81.255 | **86.569** | 27.622 | 43.945 | 66.055 |
| `ring_write` | 8.076 | 88.230 | **96.306** | 30.266 | 43.345 | 66.656 |
| `histogram_bins` | 8.052 | 89.353 | **97.405** | 30.506 | 60.685 | 72.794 |
| `prefix_scan` | 8.359 | 83.842 | **92.201** | 31.219 | 46.973 | 69.400 |
| `binary_search` | 8.195 | 95.500 | **103.695** | 30.975 | 43.953 | 70.621 |
| `sort_window` | 8.673 | 99.488 | **108.161** | 32.012 | 51.261 | 77.076 |
| `bloom_filter` | 8.839 | 92.823 | **101.662** | 31.481 | 49.103 | 72.007 |
| `hash_join` | 11.650 | 121.722 | **133.372** | 34.574 | 98.873 | 110.255 |
| `sieve` | 8.465 | 93.643 | **102.108** | 31.054 | 49.823 | 75.719 |
| `fib` | 5.251 | 78.118 | **83.369** | 27.141 | 42.038 | 64.883 |
| `collatz` | 5.370 | 80.132 | **85.502** | 27.621 | 43.715 | 66.995 |
| `matmul` | 8.474 | 92.596 | **101.070** | 31.365 | 51.432 | 85.429 |
| `json_parse` | 45.863 | 270.077 | **315.940** | 69.457 | 78.954 | 150.326 |
| `nbody` | 9.548 | 96.119 | **105.667** | 32.295 | 63.705 | 97.685 |
| `safe_record_array` | 12.997 | 185.435 | **198.432** | 35.869 | 52.891 | 87.043 |
| `payload_state_machine` | 17.184 | 161.362 | **178.546** | 39.592 | 54.664 | 90.008 |
| `captured_closure_queue` | 15.985 | 200.818 | **216.803** | 38.241 | 60.728 | 111.320 |
| `dynamic_method_mix` | 14.653 | 197.722 | **212.375** | 36.914 | 58.328 | 103.955 |
| `csv_table_pipeline` | 53.315 | 390.441 | **443.756** | 77.159 | 150.595 | 224.962 |
| `chacha20` | 47.876 | 339.263 | **387.139** | 70.246 | 68.734 | 107.265 |
| `poly1305` | 40.899 | 212.658 | **253.557** | 63.274 | 71.497 | 116.150 |
| `blake2b` | 23.017 | 204.626 | **227.643** | 45.597 | 69.180 | 113.061 |
| `sha512` | 22.363 | 230.843 | **253.206** | 44.797 | 69.274 | 102.198 |
| `x25519` | 34.539 | 907.164 | **941.703** | 56.681 | 735.874 | 415.628 |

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
