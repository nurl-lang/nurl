# Benchmark results — NURL vs C vs Rust vs Node vs Python

Generated `2026-12-14T17:26:44Z` by `bench/bench.sh`. **Do not edit by hand** — the next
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
| Commit | `3860eb0460b46c41837e700f68205b1da7f513b5` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/49346383242 |
| NURL | `v0.102.0-34-g3860eb046` |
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
| _(floor: empty program)_ | _2.810_ | _2.760_ | _3.017_ | _20.843_ | _11.192_ |
| `lcg` | 29.996 | **29.371** | 29.512 | 1098.533 | 2741.451 |
| `packet_classifier` | **41.639** | 41.824 | 41.793 | 128.431 | 2404.353 |
| `ring_write` | 29.567 | **29.351** | 29.499 | 50.506 | 3291.296 |
| `histogram_bins` | **29.564** | 29.584 | 29.742 | 55.157 | 3085.497 |
| `prefix_scan` | 17.463 | 17.698 | **17.298** | 48.090 | 2164.362 |
| `binary_search` | **15.533** | 16.201 | 16.207 | 67.478 | 3549.672 |
| `sort_window` | **21.023** | 24.987 | 21.139 | 129.060 | 6405.371 |
| `bloom_filter` | 10.090 | **9.949** | 10.143 | 1587.874 | 3946.594 |
| `hash_join` | **16.554** | 17.341 | 19.666 | 1863.934 | 4130.038 |
| `sieve` | 16.326 | 16.190 | **15.856** | 50.277 | 1569.134 |
| `fib` | 21.018 | **20.193** | 20.941 | 77.722 | 532.051 |
| `collatz` | **10.685** | 10.726 | 10.904 | 39.151 | 370.122 |
| `matmul` | 21.588 | 21.818 | **21.287** | 52.332 | 1467.467 |
| `json_parse` | **5.404** | 8.836 | 12.222 | 34.640 | 22.003 |
| `nbody` | **17.823** | 28.700 | 18.488 | 57.018 | 1345.341 |
| `safe_record_array` | 45.921 | **40.995** | 44.875 | n/a | n/a |
| `payload_state_machine` | 61.164 | 62.352 | **58.565** | n/a | n/a |
| `captured_closure_queue` | **73.678** | 78.164 | 82.437 | n/a | n/a |
| `dynamic_method_mix` | **94.662** | 95.445 | 96.128 | n/a | n/a |
| `csv_table_pipeline` | **58.255** | 68.261 | 59.556 | n/a | n/a |
| `chacha20` | **4.941** | 19.519 | 20.705 | n/a | n/a |
| `poly1305` | **7.497** | 16.327 | 17.065 | n/a | n/a |
| `blake2b` | **26.003** | 44.370 | 49.130 | n/a | n/a |
| `sha512` | **31.135** | 31.492 | 34.706 | n/a | n/a |
| `x25519` | **20.444** | 30.576 | 31.200 | n/a | n/a |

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
| _(floor: empty program)_ | _4.343_ | _54.978_ | _**59.321**_ | _23.909_ | _32.288_ | _51.392_ |
| `lcg` | 4.512 | 59.360 | **63.872** | 24.248 | 39.393 | 57.294 |
| `packet_classifier` | 4.481 | 58.354 | **62.835** | 23.770 | 38.444 | 58.870 |
| `ring_write` | 7.987 | 60.700 | **68.687** | 27.560 | 38.827 | 56.634 |
| `histogram_bins` | 8.732 | 67.396 | **76.128** | 30.446 | 62.374 | 64.647 |
| `prefix_scan` | 8.422 | 64.402 | **72.824** | 28.641 | 42.821 | 63.531 |
| `binary_search` | 8.394 | 61.914 | **70.308** | 27.731 | 40.172 | 60.227 |
| `sort_window` | 8.254 | 61.048 | **69.302** | 27.491 | 43.699 | 63.506 |
| `bloom_filter` | 8.398 | 60.510 | **68.908** | 27.639 | 42.706 | 61.536 |
| `hash_join` | 10.494 | 101.230 | **111.724** | 30.357 | 83.258 | 89.718 |
| `sieve` | 8.113 | 60.479 | **68.592** | 27.634 | 46.700 | 65.720 |
| `fib` | 4.900 | 63.313 | **68.213** | 25.484 | 40.986 | 59.441 |
| `collatz` | 4.839 | 62.488 | **67.327** | 25.123 | 40.692 | 60.785 |
| `matmul` | 8.825 | 67.444 | **76.269** | 29.773 | 48.421 | 76.697 |
| `json_parse` | 27.071 | 179.528 | **206.599** | 47.063 | 67.936 | 130.599 |
| `nbody` | 9.332 | 67.716 | **77.048** | 31.269 | 56.402 | 80.880 |
| `safe_record_array` | 10.515 | 152.952 | **163.467** | 30.055 | 45.901 | 77.111 |
| `payload_state_machine` | 14.755 | 128.625 | **143.380** | 34.176 | 47.802 | 80.681 |
| `captured_closure_queue` | 13.015 | 167.283 | **180.298** | 33.075 | 53.052 | 95.830 |
| `dynamic_method_mix` | 11.991 | 160.776 | **172.767** | 31.316 | 51.337 | 89.950 |
| `csv_table_pipeline` | 49.675 | 322.719 | **372.394** | 70.052 | 130.071 | 239.331 |
| `chacha20` | 35.265 | 275.514 | **310.779** | 55.118 | 62.709 | 91.927 |
| `poly1305` | 30.161 | 178.258 | **208.419** | 50.040 | 63.080 | 100.355 |
| `blake2b` | 19.904 | 173.021 | **192.925** | 39.844 | 61.920 | 98.842 |
| `sha512` | 19.229 | 194.321 | **213.550** | 39.167 | 61.887 | 90.212 |
| `x25519` | 27.541 | 693.878 | **721.419** | 47.055 | 563.489 | 324.468 |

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
