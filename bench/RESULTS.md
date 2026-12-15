# Benchmark results — NURL vs C vs Rust vs Node vs Python

Generated `2026-12-15T21:44:53Z` by `bench/bench.sh`. **Do not edit by hand** — the next
run overwrites it. The machine-readable form of this same run is
[`results/latest.json`](results/latest.json), which is what the landing
page renders its table from.

## Environment

| Item | Value |
|---|---|
| Host | `GitHub Actions ubuntu-latest runner` |
| Kernel | `Linux 7.0.0-1020-azure x86_64` |
| CPU | AMD EPYC 9V74 80-Core Processor (4 logical cores) |
| Memory | 16366636 KiB |
| Commit | `24743dd8e64cfd4c0f0ae9e71445a0893e41698d` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/49653524311 |
| NURL | `v0.103.0-16-g24743dd8e` |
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
| _(floor: empty program)_ | _3.004_ | _2.900_ | _3.140_ | _23.648_ | _12.382_ |
| `lcg` | 36.264 | **36.045** | 36.223 | 1476.748 | 4027.256 |
| `packet_classifier` | 51.279 | **51.188** | 51.445 | 127.886 | 3343.474 |
| `ring_write` | 38.860 | **38.795** | 39.009 | 61.068 | 4866.891 |
| `histogram_bins` | 36.686 | **36.601** | 36.727 | 62.120 | 4587.733 |
| `prefix_scan` | **20.795** | 20.942 | 20.921 | 58.379 | 3402.098 |
| `binary_search` | **29.531** | 34.073 | 30.319 | 90.517 | 5204.629 |
| `sort_window` | 25.391 | **25.124** | 25.270 | 128.472 | 8348.043 |
| `bloom_filter` | **15.390** | 16.331 | 17.912 | 2126.631 | 5696.394 |
| `hash_join` | **22.721** | 22.745 | 25.184 | 2581.356 | 5532.792 |
| `sieve` | 20.968 | 23.743 | **20.725** | 61.881 | 2473.229 |
| `fib` | 27.679 | 27.638 | **23.598** | 117.161 | 869.855 |
| `collatz` | 12.388 | **12.327** | 12.530 | 45.747 | 555.498 |
| `matmul` | **37.231** | 38.243 | 38.398 | 62.009 | 2437.801 |
| `json_parse` | **6.402** | 10.888 | 15.315 | 33.730 | 28.799 |
| `nbody` | **21.974** | 41.062 | 22.649 | 77.750 | 2458.571 |
| `safe_record_array` | 51.130 | **48.634** | 56.638 | n/a | n/a |
| `payload_state_machine` | 65.311 | **64.522** | 64.538 | n/a | n/a |
| `captured_closure_queue` | 77.671 | **75.281** | 88.899 | n/a | n/a |
| `dynamic_method_mix` | 102.087 | **101.688** | 125.392 | n/a | n/a |
| `csv_table_pipeline` | **70.493** | 80.915 | 73.699 | n/a | n/a |
| `chacha20` | **6.366** | 34.267 | 29.471 | n/a | n/a |
| `poly1305` | **12.572** | 20.119 | 20.348 | n/a | n/a |
| `blake2b` | **38.470** | 56.858 | 62.622 | n/a | n/a |
| `sha512` | 40.573 | **40.332** | 44.200 | n/a | n/a |
| `x25519` | **29.549** | 44.395 | 45.282 | n/a | n/a |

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
| _(floor: empty program)_ | _4.914_ | _64.889_ | _**69.803**_ | _26.899_ | _37.161_ | _56.436_ |
| `lcg` | 4.893 | 67.511 | **72.404** | 26.354 | 41.994 | 63.695 |
| `packet_classifier` | 5.134 | 69.970 | **75.104** | 27.258 | 43.105 | 62.942 |
| `ring_write` | 9.306 | 70.800 | **80.106** | 31.372 | 43.188 | 64.482 |
| `histogram_bins` | 9.455 | 71.618 | **81.073** | 31.125 | 60.513 | 70.878 |
| `prefix_scan` | 9.603 | 70.442 | **80.045** | 31.554 | 45.546 | 67.687 |
| `binary_search` | 9.617 | 70.566 | **80.183** | 31.619 | 43.499 | 68.371 |
| `sort_window` | 9.798 | 71.533 | **81.331** | 31.969 | 48.792 | 73.870 |
| `bloom_filter` | 10.034 | 71.911 | **81.945** | 31.813 | 47.504 | 70.260 |
| `hash_join` | 12.610 | 122.088 | **134.698** | 34.824 | 96.538 | 105.083 |
| `sieve` | 9.615 | 70.726 | **80.341** | 31.421 | 49.951 | 74.275 |
| `fib` | 5.114 | 69.248 | **74.362** | 26.621 | 42.002 | 64.367 |
| `collatz` | 5.274 | 69.614 | **74.888** | 27.053 | 43.725 | 63.962 |
| `matmul` | 9.983 | 71.783 | **81.766** | 31.616 | 51.088 | 81.668 |
| `json_parse` | 32.728 | 205.829 | **238.557** | 55.062 | 76.713 | 146.368 |
| `nbody` | 10.979 | 74.446 | **85.425** | 32.932 | 62.364 | 95.063 |
| `safe_record_array` | 12.684 | 176.419 | **189.103** | 35.063 | 51.383 | 85.706 |
| `payload_state_machine` | 17.592 | 154.393 | **171.985** | 39.339 | 54.005 | 89.560 |
| `captured_closure_queue` | 15.923 | 194.124 | **210.047** | 38.378 | 60.415 | 109.056 |
| `dynamic_method_mix` | 14.749 | 190.005 | **204.754** | 36.807 | 58.591 | 102.678 |
| `csv_table_pipeline` | 59.160 | 383.988 | **443.148** | 81.649 | 149.085 | 222.324 |
| `chacha20` | 47.452 | 337.821 | **385.273** | 69.986 | 68.380 | 104.132 |
| `poly1305` | 39.746 | 204.620 | **244.366** | 61.793 | 71.212 | 114.881 |
| `blake2b` | 24.173 | 196.204 | **220.377** | 46.500 | 68.677 | 111.887 |
| `sha512` | 23.436 | 235.886 | **259.322** | 45.375 | 68.100 | 100.358 |
| `x25519` | 34.863 | 904.627 | **939.490** | 57.386 | 734.879 | 406.299 |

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
