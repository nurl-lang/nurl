# Benchmark results — NURL vs C vs Rust vs Node vs Python

Generated `2026-12-30T09:25:17Z` by `bench/bench.sh`. **Do not edit by hand** — the next
run overwrites it. The machine-readable form of this same run is
[`results/latest.json`](results/latest.json), which is what the landing
page renders its table from.

## Environment

| Item | Value |
|---|---|
| Host | `GitHub Actions ubuntu-latest runner` |
| Kernel | `Linux 7.0.0-1021-aws x86_64` |
| CPU | Intel(R) Xeon(R) 6975P-C (4 logical cores) |
| Memory | 16077504 KiB |
| Commit | `4a76d6f6af81dada15814a0b3eaeedcf7d707308` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/52719468325 |
| NURL | `v0.107.1-32-g4a76d6f6a` |
| C | clang version 23.1.5 (https://github.com/llvm/llvm-project 392dfff97d29b59d77e5cac6d4b6ef2585fe7117) |
| Rust | rustc 1.101.0 (4fe83d837 2026-12-22) |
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
| _(floor: empty program)_ | _2.431_ | _2.172_ | _2.531_ | _21.977_ | _10.911_ |
| `lcg` | 34.335 | **34.019** | 34.073 | 1140.608 | 3380.283 |
| `packet_classifier` | 58.148 | **58.104** | 58.321 | 140.622 | 2597.728 |
| `ring_write` | 37.198 | 37.379 | **37.192** | 58.275 | 4101.808 |
| `histogram_bins` | 35.639 | **35.001** | 35.475 | 59.697 | 3642.020 |
| `prefix_scan` | **19.470** | 19.649 | 19.750 | 56.744 | 2628.881 |
| `binary_search` | **22.885** | 30.753 | 32.281 | 93.163 | 4301.333 |
| `sort_window` | **33.018** | 33.813 | 34.620 | 144.338 | 7771.338 |
| `bloom_filter` | 13.017 | **12.918** | 13.049 | 1990.287 | 4881.162 |
| `hash_join` | 22.295 | **20.135** | 22.220 | 2443.910 | 5338.968 |
| `sieve` | **37.199** | 38.790 | 37.692 | 79.120 | 2071.715 |
| `fib` | **20.525** | 23.489 | 23.601 | 94.630 | 666.359 |
| `collatz` | 14.701 | **14.364** | 14.622 | 52.814 | 445.707 |
| `matmul` | **17.169** | 17.187 | 17.299 | 56.047 | 1934.404 |
| `json_parse` | **5.094** | 8.354 | 11.153 | 29.106 | 24.441 |
| `nbody` | **17.850** | 28.543 | 19.146 | 66.910 | 1749.841 |
| `safe_record_array` | **48.425** | 48.503 | 51.371 | n/a | n/a |
| `payload_state_machine` | **64.453** | 66.624 | 66.473 | n/a | n/a |
| `captured_closure_queue` | 75.425 | **72.587** | 84.191 | n/a | n/a |
| `dynamic_method_mix` | 101.489 | 97.710 | **95.525** | n/a | n/a |
| `csv_table_pipeline` | **54.725** | 73.912 | 70.193 | n/a | n/a |
| `chacha20` | **5.122** | 28.581 | 27.433 | n/a | n/a |
| `poly1305` | **9.413** | 21.191 | 21.379 | n/a | n/a |
| `blake2b` | **26.744** | 40.244 | 44.283 | n/a | n/a |
| `sha512` | **26.877** | 36.011 | 39.546 | n/a | n/a |
| `x25519` | **24.506** | 34.763 | 34.927 | n/a | n/a |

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
| _(floor: empty program)_ | _4.368_ | _27.200_ | _**31.568**_ | _18.502_ | _26.215_ | _41.073_ |
| `lcg` | 4.637 | 28.578 | **33.215** | 18.788 | 31.676 | 46.860 |
| `packet_classifier` | 4.524 | 26.938 | **31.462** | 17.539 | 29.780 | 45.044 |
| `ring_write` | 10.274 | 29.544 | **39.818** | 23.495 | 31.151 | 45.348 |
| `histogram_bins` | 10.930 | 52.622 | **63.552** | 25.696 | 51.193 | 53.599 |
| `prefix_scan` | 11.010 | 37.630 | **48.640** | 26.308 | 36.833 | 53.156 |
| `binary_search` | 11.003 | 38.648 | **49.651** | 25.074 | 34.028 | 53.026 |
| `sort_window` | 10.908 | 39.980 | **50.888** | 24.769 | 37.665 | 56.062 |
| `bloom_filter` | 11.406 | 36.333 | **47.739** | 26.119 | 37.212 | 52.304 |
| `hash_join` | 13.769 | 74.599 | **88.368** | 28.237 | 82.155 | 86.921 |
| `sieve` | 10.654 | 35.899 | **46.553** | 25.083 | 36.781 | 57.483 |
| `fib` | 5.088 | 29.706 | **34.794** | 19.614 | 32.594 | 47.418 |
| `collatz` | 5.010 | 30.497 | **35.507** | 20.031 | 33.112 | 47.715 |
| `matmul` | 11.365 | 38.452 | **49.817** | 26.266 | 40.700 | 63.490 |
| `json_parse` | 48.092 | 236.854 | **284.946** | 64.206 | 68.062 | 131.122 |
| `nbody` | 16.132 | 58.977 | **75.109** | 31.204 | 52.255 | 76.256 |
| `safe_record_array` | 11.571 | 44.789 | **56.360** | 26.546 | 40.087 | 67.570 |
| `payload_state_machine` | 16.701 | 53.194 | **69.895** | 31.106 | 41.382 | 69.955 |
| `captured_closure_queue` | 14.941 | 65.199 | **80.140** | 29.890 | 48.960 | 92.503 |
| `dynamic_method_mix` | 13.585 | 59.928 | **73.513** | 29.126 | 46.729 | 86.559 |
| `csv_table_pipeline` | 68.112 | 315.109 | **383.221** | 84.236 | 140.396 | 205.434 |
| `chacha20` | 31.806 | 210.243 | **242.049** | 47.997 | 57.151 | 85.674 |
| `poly1305` | 24.133 | 140.261 | **164.394** | 39.909 | 60.026 | 95.378 |
| `blake2b` | 24.734 | 243.187 | **267.921** | 40.504 | 57.249 | 93.879 |
| `sha512` | 29.732 | 140.122 | **169.854** | 45.286 | 57.948 | 81.282 |
| `x25519` | 30.152 | 463.469 | **493.621** | 45.847 | 694.916 | 379.665 |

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
