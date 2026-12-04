# Benchmark results — NURL vs C vs Rust vs Node vs Python

Generated `2026-12-04T03:13:43Z` by `bench/bench.sh`. **Do not edit by hand** — the next
run overwrites it. The machine-readable form of this same run is
[`results/latest.json`](results/latest.json), which is what the landing
page renders its table from.

## Environment

| Item | Value |
|---|---|
| Host | `GitHub Actions ubuntu-latest runner` |
| Kernel | `Linux 7.0.0-1020-azure x86_64` |
| CPU | AMD EPYC 9V45 96-Core Processor (4 logical cores) |
| Memory | 16366632 KiB |
| Commit | `def99650f61db9ba64f4214e3b731f595a326f37` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/47256865398 |
| NURL | `v0.98.0` |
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
| _(floor: empty program)_ | _3.065_ | _2.880_ | _2.993_ | _21.798_ | _11.055_ |
| `lcg` | 30.924 | **30.685** | 30.821 | 1152.378 | 2966.413 |
| `packet_classifier` | 43.694 | **43.251** | 43.624 | 129.045 | 2442.004 |
| `ring_write` | **29.505** | 30.815 | 30.998 | 52.829 | 3499.945 |
| `histogram_bins` | 30.911 | **30.475** | 30.806 | 52.531 | 3298.692 |
| `prefix_scan` | 18.004 | **17.632** | 17.877 | 48.132 | 2276.640 |
| `binary_search` | **16.327** | 16.342 | 21.234 | 72.642 | 3615.883 |
| `sort_window` | 22.356 | 22.049 | **21.923** | 134.576 | 6498.283 |
| `bloom_filter` | 10.857 | **10.591** | 11.243 | 1612.650 | 4161.963 |
| `hash_join` | **17.800** | 17.968 | 20.585 | 1931.775 | 4196.481 |
| `sieve` | 16.832 | **16.604** | 16.797 | 52.093 | 1691.831 |
| `fib` | 21.208 | **20.715** | 21.937 | 80.939 | 552.703 |
| `collatz` | 10.904 | **10.630** | 10.777 | 38.011 | 392.803 |
| `matmul` | 22.764 | 22.569 | **22.418** | 53.025 | 1650.102 |
| `json_parse` | **5.351** | 8.732 | 12.289 | 26.741 | 23.040 |
| `nbody` | **18.419** | 30.038 | 19.163 | 62.908 | 1407.011 |
| `safe_record_array` | 49.215 | **42.390** | 46.917 | n/a | n/a |
| `payload_state_machine` | 66.560 | 67.306 | **65.559** | n/a | n/a |
| `captured_closure_queue` | **75.032** | 79.100 | 86.199 | n/a | n/a |
| `dynamic_method_mix` | 103.052 | 95.486 | **94.844** | n/a | n/a |
| `csv_table_pipeline` | **58.195** | 69.632 | 60.549 | n/a | n/a |
| `chacha20` | **5.348** | 19.879 | 21.618 | n/a | n/a |
| `poly1305` | **8.390** | 17.871 | 17.696 | n/a | n/a |
| `blake2b` | **27.451** | 46.205 | 50.577 | n/a | n/a |
| `sha512` | **31.927** | 32.141 | 33.980 | n/a | n/a |
| `x25519` | **22.114** | 32.697 | 33.491 | n/a | n/a |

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
| _(floor: empty program)_ | _5.285_ | _58.135_ | _**63.420**_ | _27.374_ | _36.425_ | _54.467_ |
| `lcg` | 5.391 | 64.098 | **69.489** | 26.105 | 42.167 | 60.054 |
| `packet_classifier` | 5.298 | 61.475 | **66.773** | 25.474 | 40.893 | 60.868 |
| `ring_write` | 9.435 | 62.643 | **72.078** | 29.710 | 41.972 | 62.693 |
| `histogram_bins` | 9.334 | 61.458 | **70.792** | 28.808 | 54.634 | 65.235 |
| `prefix_scan` | 9.777 | 64.650 | **74.427** | 30.795 | 43.187 | 61.703 |
| `binary_search` | 10.090 | 67.536 | **77.626** | 31.575 | 44.976 | 68.195 |
| `sort_window` | 9.927 | 67.600 | **77.527** | 30.880 | 48.585 | 70.234 |
| `bloom_filter` | 11.142 | 77.600 | **88.742** | 34.549 | 47.742 | 68.955 |
| `hash_join` | 13.042 | 113.872 | **126.914** | 35.222 | 90.701 | 102.666 |
| `sieve` | 10.419 | 68.235 | **78.654** | 32.183 | 50.405 | 74.578 |
| `fib` | 5.319 | 62.273 | **67.592** | 27.871 | 40.908 | 60.849 |
| `collatz` | 5.420 | 60.800 | **66.220** | 25.118 | 42.241 | 59.654 |
| `matmul` | 9.845 | 63.498 | **73.343** | 30.040 | 49.602 | 77.835 |
| `json_parse` | 29.538 | 184.238 | **213.776** | 49.453 | 68.316 | 134.942 |
| `nbody` | 10.320 | 65.574 | **75.894** | 30.464 | 57.730 | 82.611 |
| `safe_record_array` | 12.380 | 162.428 | **174.808** | 32.779 | 51.168 | 84.996 |
| `payload_state_machine` | 17.823 | 138.681 | **156.504** | 38.314 | 51.853 | 86.419 |
| `captured_closure_queue` | 15.013 | 174.191 | **189.204** | 36.340 | 58.806 | 102.287 |
| `dynamic_method_mix` | 13.953 | 170.436 | **184.389** | 34.233 | 53.457 | 96.677 |
| `csv_table_pipeline` | 53.630 | 336.210 | **389.840** | 74.136 | 133.773 | 203.841 |
| `chacha20` | 40.919 | 310.693 | **351.612** | 62.675 | 64.241 | 99.808 |
| `poly1305` | 34.530 | 190.515 | **225.045** | 55.866 | 67.292 | 110.172 |
| `blake2b` | 23.496 | 184.753 | **208.249** | 44.266 | 66.412 | 107.982 |
| `sha512` | 25.756 | 229.691 | **255.447** | 48.501 | 67.014 | 96.846 |
| `x25519` | 29.570 | 645.548 | **675.118** | 52.077 | 586.391 | 342.308 |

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
