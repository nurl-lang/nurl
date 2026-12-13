# Benchmark results — NURL vs C vs Rust vs Node vs Python

Generated `2026-12-13T16:04:18Z` by `bench/bench.sh`. **Do not edit by hand** — the next
run overwrites it. The machine-readable form of this same run is
[`results/latest.json`](results/latest.json), which is what the landing
page renders its table from.

## Environment

| Item | Value |
|---|---|
| Host | `GitHub Actions ubuntu-latest runner` |
| Kernel | `Linux 7.0.0-1020-azure x86_64` |
| CPU | AMD EPYC 7763 64-Core Processor (4 logical cores) |
| Memory | 16366628 KiB |
| Commit | `6c6b5ecee9ae1183e17aeab4b1e857708ca62bda` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/49130803936 |
| NURL | `v0.102.0-5-g6c6b5ecee` |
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
| _(floor: empty program)_ | _3.324_ | _3.364_ | _3.541_ | _26.897_ | _15.472_ |
| `lcg` | **41.438** | 41.583 | 41.728 | 1784.005 | 4895.246 |
| `packet_classifier` | **58.194** | 58.407 | 58.507 | 166.259 | 4177.972 |
| `ring_write` | 44.251 | **44.082** | 44.396 | 70.555 | 6200.008 |
| `histogram_bins` | **41.594** | 43.133 | 41.746 | 72.828 | 5711.535 |
| `prefix_scan` | 23.990 | **23.933** | 24.234 | 69.114 | 4159.398 |
| `binary_search` | 42.161 | 42.045 | **37.904** | 111.097 | 6118.286 |
| `sort_window` | 29.232 | **29.153** | 29.339 | 199.523 | 12051.106 |
| `bloom_filter` | **17.862** | 19.971 | 20.897 | 2791.184 | 7022.932 |
| `hash_join` | 28.698 | **28.599** | 31.238 | 3373.928 | 7749.274 |
| `sieve` | 26.784 | 29.964 | **26.587** | 73.400 | 3140.763 |
| `fib` | 32.031 | 32.060 | **27.768** | 136.048 | 1110.604 |
| `collatz` | 14.252 | **14.167** | 14.421 | 54.893 | 680.393 |
| `matmul` | 40.482 | **35.665** | 36.842 | 76.474 | 2876.389 |
| `json_parse` | **8.180** | 13.263 | 18.355 | 38.543 | 38.838 |
| `nbody` | **26.392** | 48.949 | 27.365 | 103.137 | 2945.921 |
| `safe_record_array` | 58.565 | **57.446** | 65.763 | n/a | n/a |
| `payload_state_machine` | 75.302 | **73.013** | 75.314 | n/a | n/a |
| `captured_closure_queue` | 91.947 | **87.411** | 103.906 | n/a | n/a |
| `dynamic_method_mix` | **117.277** | 117.568 | 149.405 | n/a | n/a |
| `csv_table_pipeline` | **83.927** | 95.347 | 86.788 | n/a | n/a |
| `chacha20` | **9.404** | 41.035 | 33.427 | n/a | n/a |
| `poly1305` | **13.500** | 23.535 | 23.566 | n/a | n/a |
| `blake2b` | **44.146** | 66.710 | 71.527 | n/a | n/a |
| `sha512` | 50.163 | **49.153** | 51.578 | n/a | n/a |
| `x25519` | **33.481** | 50.892 | 52.200 | n/a | n/a |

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
| _(floor: empty program)_ | _5.386_ | _73.350_ | _**78.736**_ | _29.714_ | _39.240_ | _64.496_ |
| `lcg` | 5.604 | 79.344 | **84.948** | 29.797 | 46.463 | 71.246 |
| `packet_classifier` | 5.689 | 79.237 | **84.926** | 30.454 | 48.289 | 74.236 |
| `ring_write` | 11.473 | 82.964 | **94.437** | 36.131 | 49.537 | 74.628 |
| `histogram_bins` | 11.832 | 87.379 | **99.211** | 37.214 | 74.682 | 85.119 |
| `prefix_scan` | 11.788 | 85.585 | **97.373** | 37.011 | 53.691 | 80.546 |
| `binary_search` | 12.052 | 86.201 | **98.253** | 37.824 | 51.326 | 81.633 |
| `sort_window` | 12.218 | 86.717 | **98.935** | 37.543 | 57.781 | 87.000 |
| `bloom_filter` | 12.711 | 87.826 | **100.537** | 38.122 | 55.760 | 82.868 |
| `hash_join` | 16.126 | 152.089 | **168.215** | 41.100 | 119.448 | 128.693 |
| `sieve` | 11.879 | 85.939 | **97.818** | 37.336 | 58.593 | 89.488 |
| `fib` | 5.952 | 82.488 | **88.440** | 31.271 | 49.257 | 75.482 |
| `collatz` | 5.827 | 81.726 | **87.553** | 30.116 | 49.511 | 75.669 |
| `matmul` | 12.113 | 82.303 | **94.416** | 36.644 | 58.760 | 96.465 |
| `json_parse` | 43.186 | 254.242 | **297.428** | 68.542 | 91.401 | 175.551 |
| `nbody` | 14.192 | 104.915 | **119.107** | 40.184 | 74.427 | 120.143 |
| `safe_record_array` | 15.561 | 217.982 | **233.543** | 40.454 | 59.383 | 100.543 |
| `payload_state_machine` | 22.534 | 187.728 | **210.262** | 47.389 | 62.765 | 105.573 |
| `captured_closure_queue` | 19.615 | 237.185 | **256.800** | 44.703 | 71.104 | 131.002 |
| `dynamic_method_mix` | 18.307 | 232.339 | **250.646** | 43.315 | 67.685 | 122.293 |
| `csv_table_pipeline` | 79.472 | 484.026 | **563.498** | 104.961 | 183.941 | 272.360 |
| `chacha20` | 65.554 | 422.943 | **488.497** | 90.285 | 80.430 | 124.014 |
| `poly1305` | 54.218 | 253.135 | **307.353** | 79.966 | 84.164 | 139.995 |
| `blake2b` | 31.185 | 243.086 | **274.271** | 56.093 | 80.335 | 133.948 |
| `sha512` | 30.440 | 296.852 | **327.292** | 55.333 | 80.118 | 119.610 |
| `x25519` | 46.269 | 1170.451 | **1216.720** | 71.422 | 951.464 | 517.632 |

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
