# Benchmark results — NURL vs C vs Rust vs Node vs Python

Generated `2026-11-29T10:25:25Z` by `bench/bench.sh`. **Do not edit by hand** — the next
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
| Commit | `d59afb69b17c326dafd7d6d7c207a08aae1ead83` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/46251703637 |
| NURL | `v0.95.0-58-gd59afb69b` |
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
| _(floor: empty program)_ | _2.971_ | _2.918_ | _3.087_ | _23.395_ | _12.607_ |
| `lcg` | 35.988 | **35.940** | 36.138 | 1476.345 | 4110.718 |
| `packet_classifier` | 51.560 | **51.341** | 51.426 | 128.426 | 3428.472 |
| `ring_write` | 39.079 | **38.770** | 38.898 | 61.219 | 4882.536 |
| `histogram_bins` | **36.425** | 36.464 | 36.621 | 62.272 | 4454.578 |
| `prefix_scan` | **20.875** | 20.942 | 21.159 | 57.972 | 3247.729 |
| `binary_search` | 34.282 | 34.212 | **30.725** | 91.027 | 4781.664 |
| `sort_window` | **25.477** | 25.627 | 25.723 | 129.584 | 8431.370 |
| `bloom_filter` | **15.620** | 16.665 | 18.248 | 2169.412 | 5668.343 |
| `hash_join` | **22.880** | 23.002 | 25.333 | 2644.232 | 5913.192 |
| `sieve` | **20.461** | 24.179 | 21.051 | 63.614 | 2995.698 |
| `fib` | 27.885 | 27.823 | **23.789** | 118.665 | 861.815 |
| `collatz` | 12.579 | **12.547** | 12.719 | 45.850 | 549.346 |
| `matmul` | **37.706** | 38.341 | 37.981 | 64.484 | 2459.722 |
| `json_parse` | **6.550** | 10.966 | 15.494 | 34.683 | 29.187 |
| `nbody` | **22.153** | 41.360 | 22.817 | 80.286 | 2442.206 |
| `safe_record_array` | 50.744 | **48.874** | 56.861 | n/a | n/a |
| `payload_state_machine` | 66.491 | 64.833 | **64.706** | n/a | n/a |
| `captured_closure_queue` | 78.344 | **75.376** | 88.826 | n/a | n/a |
| `dynamic_method_mix` | 128.729 | **101.833** | 125.318 | n/a | n/a |
| `csv_table_pipeline` | **71.154** | 84.955 | 74.241 | n/a | n/a |
| `chacha20` | **6.445** | 34.382 | 29.584 | n/a | n/a |
| `poly1305` | **12.711** | 20.255 | 20.427 | n/a | n/a |
| `blake2b` | **38.860** | 56.966 | 62.915 | n/a | n/a |
| `sha512` | 40.768 | **40.323** | 44.442 | n/a | n/a |
| `x25519` | **30.536** | 44.551 | 45.415 | n/a | n/a |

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
| _(floor: empty program)_ | _5.435_ | _62.500_ | _**67.935**_ | _27.406_ | _35.495_ | _49.056_ |
| `lcg` | 5.551 | 69.002 | **74.553** | 27.058 | 41.774 | 54.241 |
| `packet_classifier` | 5.760 | 67.957 | **73.717** | 27.470 | 42.766 | 54.119 |
| `ring_write` | 11.136 | 70.747 | **81.883** | 33.452 | 44.223 | 56.405 |
| `histogram_bins` | 11.149 | 70.241 | **81.390** | 33.123 | 60.985 | 60.864 |
| `prefix_scan` | 11.237 | 70.856 | **82.093** | 33.551 | 45.989 | 58.750 |
| `binary_search` | 11.531 | 71.466 | **82.997** | 33.858 | 45.115 | 60.037 |
| `sort_window` | 11.709 | 73.069 | **84.778** | 34.217 | 50.880 | 64.942 |
| `bloom_filter` | 12.296 | 72.962 | **85.258** | 34.620 | 49.070 | 61.393 |
| `hash_join` | 14.926 | 120.415 | **135.341** | 36.889 | 97.283 | 96.303 |
| `sieve` | 11.467 | 71.748 | **83.215** | 34.004 | 51.233 | 65.802 |
| `fib` | 5.869 | 68.619 | **74.488** | 27.648 | 43.083 | 55.571 |
| `collatz` | 6.158 | 70.223 | **76.381** | 28.127 | 43.720 | 55.653 |
| `matmul` | 11.854 | 71.077 | **82.931** | 33.856 | 52.148 | 72.732 |
| `json_parse` | 37.552 | 183.239 | **220.791** | 60.115 | 77.243 | 135.051 |
| `nbody` | 13.156 | 75.163 | **88.319** | 35.367 | 63.203 | 84.414 |
| `safe_record_array` | 14.164 | 151.824 | **165.988** | 36.646 | 52.133 | 76.080 |
| `payload_state_machine` | 22.044 | 126.944 | **148.988** | 44.411 | 54.852 | 78.707 |
| `captured_closure_queue` | 18.042 | 179.509 | **197.551** | 40.410 | 61.606 | 98.972 |
| `dynamic_method_mix` | 16.577 | 175.374 | **191.951** | 38.676 | 58.899 | 92.650 |
| `csv_table_pipeline` | 68.159 | 390.785 | **458.944** | 90.758 | 149.637 | 208.705 |
| `chacha20` | 53.061 | 359.829 | **412.890** | 75.067 | 68.916 | 93.477 |
| `poly1305` | 43.567 | 202.762 | **246.329** | 66.030 | 71.484 | 104.465 |
| `blake2b` | 28.123 | 170.839 | **198.962** | 50.533 | 69.535 | 101.609 |
| `sha512` | 27.146 | 240.399 | **267.545** | 49.704 | 68.442 | 90.713 |
| `x25519` | 39.932 | 821.144 | **861.076** | 62.238 | 737.783 | 396.040 |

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
