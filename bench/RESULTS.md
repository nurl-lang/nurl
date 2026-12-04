# Benchmark results — NURL vs C vs Rust vs Node vs Python

Generated `2026-12-04T19:24:40Z` by `bench/bench.sh`. **Do not edit by hand** — the next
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
| Commit | `4a7d15a0f74845a18c74a16a4d2921488408aa74` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/47406681886 |
| NURL | `v0.99.0` |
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
| _(floor: empty program)_ | _3.649_ | _3.695_ | _3.870_ | _28.622_ | _15.894_ |
| `lcg` | 46.321 | **46.312** | 46.576 | 1904.981 | 4974.665 |
| `packet_classifier` | 65.842 | **65.821** | 66.076 | 163.883 | 4494.064 |
| `ring_write` | **49.978** | **49.978** | 50.066 | 78.377 | 6281.492 |
| `histogram_bins` | 46.935 | **46.867** | 47.026 | 81.224 | 5715.404 |
| `prefix_scan` | 26.621 | **26.561** | 26.754 | 74.346 | 4222.541 |
| `binary_search` | 43.784 | 43.501 | **38.773** | 115.847 | 6360.116 |
| `sort_window` | 32.319 | **32.140** | 32.391 | 164.386 | 11700.042 |
| `bloom_filter` | **19.565** | 20.904 | 22.785 | 2787.557 | 7264.429 |
| `hash_join` | 29.162 | **28.974** | 32.291 | 3343.776 | 7254.460 |
| `sieve` | 26.596 | 30.309 | **25.851** | 78.821 | 3541.566 |
| `fib` | 35.405 | 35.405 | **30.291** | 149.711 | 1142.734 |
| `collatz` | **15.805** | 15.834 | 15.947 | 56.836 | 689.931 |
| `matmul` | **47.509** | 47.857 | 48.453 | 80.389 | 3018.178 |
| `json_parse` | **8.084** | 13.783 | 19.339 | 44.057 | 38.463 |
| `nbody` | **28.176** | 52.737 | 29.104 | 103.977 | 3085.668 |
| `safe_record_array` | 64.465 | **62.614** | 72.801 | n/a | n/a |
| `payload_state_machine` | 86.242 | 82.986 | **82.757** | n/a | n/a |
| `captured_closure_queue` | 100.125 | **96.730** | 114.210 | n/a | n/a |
| `dynamic_method_mix` | 140.446 | **130.855** | 161.227 | n/a | n/a |
| `csv_table_pipeline` | **91.783** | 102.938 | 94.107 | n/a | n/a |
| `chacha20` | **11.018** | 44.017 | 37.743 | n/a | n/a |
| `poly1305` | **14.672** | 25.790 | 25.998 | n/a | n/a |
| `blake2b` | **49.581** | 73.287 | 80.692 | n/a | n/a |
| `sha512` | 52.113 | **51.648** | 56.725 | n/a | n/a |
| `x25519` | **39.262** | 56.929 | 58.285 | n/a | n/a |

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
| _(floor: empty program)_ | _6.904_ | _79.934_ | _**86.838**_ | _34.286_ | _44.398_ | _70.125_ |
| `lcg` | 7.163 | 85.246 | **92.409** | 34.045 | 51.371 | 78.214 |
| `packet_classifier` | 7.175 | 85.360 | **92.535** | 34.138 | 52.909 | 79.033 |
| `ring_write` | 14.217 | 87.527 | **101.744** | 41.440 | 54.361 | 82.558 |
| `histogram_bins` | 14.351 | 88.669 | **103.020** | 41.445 | 75.705 | 88.625 |
| `prefix_scan` | 14.431 | 89.732 | **104.163** | 41.423 | 56.693 | 85.589 |
| `binary_search` | 14.832 | 88.361 | **103.193** | 41.599 | 54.413 | 86.519 |
| `sort_window` | 14.429 | 88.841 | **103.270** | 41.614 | 61.324 | 91.866 |
| `bloom_filter` | 15.205 | 90.499 | **105.704** | 42.150 | 58.958 | 86.718 |
| `hash_join` | 18.692 | 151.405 | **170.097** | 45.822 | 121.243 | 158.559 |
| `sieve` | 14.415 | 89.755 | **104.170** | 41.319 | 61.928 | 90.957 |
| `fib` | 7.321 | 85.508 | **92.829** | 34.278 | 52.208 | 80.799 |
| `collatz` | 7.422 | 86.889 | **94.311** | 34.304 | 52.657 | 80.048 |
| `matmul` | 14.980 | 89.151 | **104.131** | 42.097 | 64.892 | 103.062 |
| `json_parse` | 48.261 | 266.206 | **314.467** | 75.768 | 96.327 | 184.180 |
| `nbody` | 16.176 | 93.052 | **109.228** | 43.364 | 77.462 | 119.616 |
| `safe_record_array` | 18.368 | 229.803 | **248.171** | 45.943 | 64.515 | 109.322 |
| `payload_state_machine` | 27.607 | 196.572 | **224.179** | 55.092 | 67.405 | 111.882 |
| `captured_closure_queue` | 22.627 | 248.297 | **270.924** | 49.870 | 76.134 | 139.134 |
| `dynamic_method_mix` | 21.278 | 244.354 | **265.632** | 48.662 | 72.709 | 129.503 |
| `csv_table_pipeline` | 86.194 | 501.163 | **587.357** | 113.948 | 189.183 | 281.137 |
| `chacha20` | 67.319 | 458.027 | **525.346** | 95.279 | 84.880 | 131.123 |
| `poly1305` | 56.796 | 260.866 | **317.662** | 84.480 | 89.269 | 145.125 |
| `blake2b` | 36.231 | 251.223 | **287.454** | 63.807 | 86.385 | 141.214 |
| `sha512` | 34.833 | 306.621 | **341.454** | 61.853 | 85.098 | 127.718 |
| `x25519` | 50.171 | 1055.220 | **1105.391** | 77.575 | 942.050 | 539.960 |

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
