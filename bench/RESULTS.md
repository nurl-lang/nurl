# Benchmark results — NURL vs C vs Rust vs Node vs Python

Generated `2026-12-08T13:18:19Z` by `bench/bench.sh`. **Do not edit by hand** — the next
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
| Commit | `e910c7f6d878e3a8e0000a84b7218a336025f603` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/48067125223 |
| NURL | `v0.99.0-25-ge910c7f6d` |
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
| _(floor: empty program)_ | _3.185_ | _3.042_ | _3.390_ | _25.757_ | _13.847_ |
| `lcg` | 36.437 | **36.385** | 36.548 | 1486.716 | 4089.905 |
| `packet_classifier` | 51.665 | **51.355** | 51.636 | 126.972 | 3348.675 |
| `ring_write` | **39.081** | 39.089 | 39.202 | 60.820 | 4820.540 |
| `histogram_bins` | **36.751** | 36.830 | 36.983 | 64.127 | 4535.684 |
| `prefix_scan` | 20.923 | **20.908** | 21.148 | 60.307 | 3249.521 |
| `binary_search` | 34.079 | 34.057 | **30.598** | 94.509 | 4885.552 |
| `sort_window` | 25.115 | **25.067** | 25.363 | 128.338 | 8525.239 |
| `bloom_filter` | **15.586** | 16.380 | 17.798 | 2176.333 | 5670.633 |
| `hash_join` | 22.701 | **22.586** | 25.232 | 2641.215 | 5654.985 |
| `sieve` | **20.548** | 23.969 | 21.004 | 63.029 | 2608.984 |
| `fib` | 27.786 | 27.569 | **23.605** | 117.995 | 868.088 |
| `collatz` | 12.708 | **12.649** | 12.856 | 47.392 | 539.525 |
| `matmul` | **37.402** | 38.308 | 38.437 | 65.930 | 2549.167 |
| `json_parse` | **6.554** | 10.818 | 15.352 | 34.919 | 31.567 |
| `nbody` | **22.578** | 41.862 | 23.397 | 82.308 | 2483.784 |
| `safe_record_array` | 50.221 | **49.112** | 56.884 | n/a | n/a |
| `payload_state_machine` | 67.161 | 65.009 | **64.746** | n/a | n/a |
| `captured_closure_queue` | 77.984 | **75.485** | 88.911 | n/a | n/a |
| `dynamic_method_mix` | 109.536 | **101.975** | 125.621 | n/a | n/a |
| `csv_table_pipeline` | **73.241** | 87.637 | 79.193 | n/a | n/a |
| `chacha20` | **6.618** | 34.946 | 30.229 | n/a | n/a |
| `poly1305` | **13.322** | 20.962 | 21.056 | n/a | n/a |
| `blake2b` | **39.122** | 57.170 | 63.831 | n/a | n/a |
| `sha512` | 41.031 | **40.649** | 44.584 | n/a | n/a |
| `x25519` | **30.969** | 44.669 | 45.650 | n/a | n/a |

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
| _(floor: empty program)_ | _5.870_ | _66.541_ | _**72.411**_ | _28.915_ | _38.284_ | _61.885_ |
| `lcg` | 6.307 | 72.362 | **78.669** | 28.972 | 43.472 | 66.681 |
| `packet_classifier` | 6.146 | 72.946 | **79.092** | 28.755 | 44.956 | 66.636 |
| `ring_write` | 11.556 | 70.518 | **82.074** | 34.419 | 45.335 | 68.702 |
| `histogram_bins` | 11.724 | 73.073 | **84.797** | 34.609 | 62.714 | 73.304 |
| `prefix_scan` | 12.058 | 73.531 | **85.589** | 34.856 | 47.804 | 70.099 |
| `binary_search` | 11.895 | 73.136 | **85.031** | 34.519 | 45.481 | 70.534 |
| `sort_window` | 11.651 | 72.939 | **84.590** | 34.386 | 49.675 | 74.461 |
| `bloom_filter` | 12.026 | 72.677 | **84.703** | 33.957 | 48.000 | 72.037 |
| `hash_join` | 15.149 | 122.651 | **137.800** | 37.520 | 98.357 | 108.478 |
| `sieve` | 11.872 | 73.469 | **85.341** | 35.907 | 52.441 | 77.794 |
| `fib` | 6.109 | 69.051 | **75.160** | 28.242 | 45.306 | 67.282 |
| `collatz` | 6.134 | 71.418 | **77.552** | 28.446 | 46.162 | 68.869 |
| `matmul` | 12.452 | 76.013 | **88.465** | 35.512 | 55.231 | 110.592 |
| `json_parse` | 39.402 | 212.621 | **252.023** | 62.928 | 79.856 | 149.654 |
| `nbody` | 13.362 | 77.395 | **90.757** | 36.740 | 64.158 | 96.136 |
| `safe_record_array` | 15.303 | 186.285 | **201.588** | 39.109 | 56.371 | 92.113 |
| `payload_state_machine` | 23.246 | 163.982 | **187.228** | 46.909 | 57.476 | 96.188 |
| `captured_closure_queue` | 18.796 | 204.966 | **223.762** | 41.926 | 64.138 | 116.147 |
| `dynamic_method_mix` | 17.977 | 200.103 | **218.080** | 41.383 | 62.130 | 108.348 |
| `csv_table_pipeline` | 71.564 | 402.373 | **473.937** | 94.855 | 151.667 | 240.616 |
| `chacha20` | 54.986 | 381.399 | **436.385** | 78.894 | 73.370 | 112.436 |
| `poly1305` | 47.563 | 213.628 | **261.191** | 70.754 | 76.398 | 124.342 |
| `blake2b` | 30.726 | 212.904 | **243.630** | 55.490 | 74.156 | 119.756 |
| `sha512` | 28.373 | 247.140 | **275.513** | 51.794 | 71.409 | 107.036 |
| `x25519` | 41.603 | 842.855 | **884.458** | 65.523 | 752.969 | 415.845 |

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
