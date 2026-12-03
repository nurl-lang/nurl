# Benchmark results — NURL vs C vs Rust vs Node vs Python

Generated `2026-12-03T00:30:30Z` by `bench/bench.sh`. **Do not edit by hand** — the next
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
| Commit | `dd9d7cf2b4f26172b20c4a9c388e72e068dbdce2` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/47002901903 |
| NURL | `v0.97.0-10-gdd9d7cf2b` |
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
| _(floor: empty program)_ | _2.942_ | _2.978_ | _3.204_ | _24.326_ | _12.779_ |
| `lcg` | **36.023** | 36.087 | 36.494 | 1476.777 | 4144.250 |
| `packet_classifier` | 51.475 | 51.465 | **51.443** | 129.836 | 3451.811 |
| `ring_write` | 39.298 | **39.276** | 39.602 | 64.388 | 4856.454 |
| `histogram_bins` | 36.977 | **36.872** | 37.073 | 65.215 | 4448.939 |
| `prefix_scan` | **21.119** | 21.265 | 21.320 | 60.122 | 3382.347 |
| `binary_search` | 34.616 | 34.383 | **30.993** | 92.922 | 4848.970 |
| `sort_window` | **25.167** | 25.410 | 25.660 | 129.166 | 8559.879 |
| `bloom_filter` | **15.741** | 16.656 | 18.276 | 2188.957 | 6529.174 |
| `hash_join` | 22.924 | **22.555** | 25.550 | 2688.579 | 5672.418 |
| `sieve` | **20.378** | 23.488 | 21.574 | 62.030 | 2545.219 |
| `fib` | 27.802 | 27.879 | **23.771** | 117.620 | 913.228 |
| `collatz` | 12.690 | **12.415** | 12.589 | 45.982 | 558.108 |
| `matmul` | **37.144** | 37.694 | 37.638 | 63.073 | 2418.409 |
| `json_parse` | **6.707** | 10.756 | 14.900 | 34.063 | 28.208 |
| `nbody` | **22.452** | 41.469 | 23.243 | 80.985 | 2453.465 |
| `safe_record_array` | 50.356 | **48.949** | 57.034 | n/a | n/a |
| `payload_state_machine` | 67.283 | 64.758 | **64.684** | n/a | n/a |
| `captured_closure_queue` | 78.075 | **75.599** | 88.834 | n/a | n/a |
| `dynamic_method_mix` | 109.309 | **101.842** | 125.664 | n/a | n/a |
| `csv_table_pipeline` | **72.111** | 82.952 | 74.357 | n/a | n/a |
| `chacha20` | **6.311** | 34.387 | 29.504 | n/a | n/a |
| `poly1305` | **12.657** | 20.143 | 20.275 | n/a | n/a |
| `blake2b` | **38.687** | 57.056 | 62.810 | n/a | n/a |
| `sha512` | 40.640 | **40.596** | 44.315 | n/a | n/a |
| `x25519` | **30.671** | 44.571 | 45.518 | n/a | n/a |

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
| _(floor: empty program)_ | _5.584_ | _66.440_ | _**72.024**_ | _28.059_ | _36.411_ | _50.674_ |
| `lcg` | 5.813 | 68.309 | **74.122** | 27.784 | 42.235 | 54.818 |
| `packet_classifier` | 5.752 | 68.592 | **74.344** | 27.655 | 43.259 | 59.211 |
| `ring_write` | 11.402 | 73.827 | **85.229** | 33.925 | 45.142 | 59.206 |
| `histogram_bins` | 12.136 | 85.695 | **97.831** | 36.249 | 63.535 | 64.658 |
| `prefix_scan` | 11.899 | 75.033 | **86.932** | 35.018 | 48.474 | 60.738 |
| `binary_search` | 11.818 | 73.500 | **85.318** | 34.751 | 46.606 | 61.842 |
| `sort_window` | 12.205 | 75.049 | **87.254** | 35.002 | 51.417 | 66.080 |
| `bloom_filter` | 12.571 | 76.942 | **89.513** | 35.847 | 50.702 | 62.335 |
| `hash_join` | 15.222 | 123.536 | **138.758** | 38.445 | 99.894 | 99.846 |
| `sieve` | 11.266 | 69.938 | **81.204** | 33.112 | 49.206 | 65.357 |
| `fib` | 5.968 | 68.942 | **74.910** | 28.020 | 42.706 | 55.341 |
| `collatz` | 5.868 | 68.684 | **74.552** | 27.770 | 43.938 | 56.310 |
| `matmul` | 12.269 | 74.453 | **86.722** | 34.826 | 53.218 | 72.267 |
| `json_parse` | 38.493 | 212.872 | **251.365** | 62.304 | 78.372 | 138.276 |
| `nbody` | 12.813 | 74.341 | **87.154** | 35.045 | 63.257 | 86.065 |
| `safe_record_array` | 14.633 | 186.328 | **200.961** | 37.394 | 53.252 | 78.797 |
| `payload_state_machine` | 22.162 | 160.900 | **183.062** | 44.385 | 55.408 | 79.003 |
| `captured_closure_queue` | 18.245 | 198.724 | **216.969** | 41.382 | 63.966 | 101.825 |
| `dynamic_method_mix` | 16.819 | 193.191 | **210.010** | 39.614 | 58.596 | 93.982 |
| `csv_table_pipeline` | 72.665 | 420.194 | **492.859** | 96.219 | 154.514 | 214.242 |
| `chacha20` | 55.062 | 369.940 | **425.002** | 78.583 | 70.525 | 94.099 |
| `poly1305` | 44.658 | 205.800 | **250.458** | 66.753 | 71.495 | 104.900 |
| `blake2b` | 28.684 | 197.670 | **226.354** | 51.062 | 69.230 | 101.119 |
| `sha512` | 27.919 | 241.126 | **269.045** | 50.335 | 69.815 | 90.168 |
| `x25519` | 39.659 | 823.466 | **863.125** | 62.594 | 743.853 | 397.465 |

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
