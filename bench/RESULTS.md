# Benchmark results — NURL vs C vs Rust vs Node vs Python

Generated `2026-12-26T08:43:42Z` by `bench/bench.sh`. **Do not edit by hand** — the next
run overwrites it. The machine-readable form of this same run is
[`results/latest.json`](results/latest.json), which is what the landing
page renders its table from.

## Environment

| Item | Value |
|---|---|
| Host | `GitHub Actions ubuntu-latest runner` |
| Kernel | `Linux 7.0.0-1024-azure x86_64` |
| CPU | AMD EPYC 9V45 96-Core Processor (4 logical cores) |
| Memory | 16366596 KiB |
| Commit | `19fd46af87453f69efe95bf1830dead7d66df598` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/51922765323 |
| NURL | `v0.106.0-2-g19fd46af8` |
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
| _(floor: empty program)_ | _2.890_ | _2.793_ | _2.925_ | _21.594_ | _10.742_ |
| `lcg` | 30.871 | 30.609 | **30.439** | 1144.499 | 3023.513 |
| `packet_classifier` | 44.256 | 44.343 | **43.886** | 133.415 | 2443.986 |
| `ring_write` | 31.431 | **31.349** | 31.511 | 54.906 | 3519.499 |
| `histogram_bins` | **31.383** | 31.627 | 31.757 | 54.127 | 3226.863 |
| `prefix_scan` | 18.130 | **17.885** | 18.002 | 48.159 | 2341.547 |
| `binary_search` | **16.590** | 16.844 | 17.633 | 74.840 | 3772.922 |
| `sort_window` | 22.152 | **21.975** | 22.168 | 137.625 | 6593.518 |
| `bloom_filter` | 10.920 | **10.631** | 10.832 | 1640.232 | 4094.119 |
| `hash_join` | 18.085 | **17.234** | 19.276 | 1946.819 | 4235.769 |
| `sieve` | 17.079 | **16.751** | 17.362 | 52.651 | 1689.225 |
| `fib` | 21.591 | 21.364 | **21.170** | 80.475 | 556.938 |
| `collatz` | 11.082 | **10.967** | 11.026 | 39.696 | 372.305 |
| `matmul` | **22.349** | 22.663 | 22.602 | 56.072 | 1651.211 |
| `json_parse` | **5.224** | 8.482 | 11.618 | 28.179 | 23.225 |
| `nbody` | **18.321** | 29.810 | 19.276 | 65.110 | 1381.536 |
| `safe_record_array` | 51.749 | **42.374** | 45.796 | n/a | n/a |
| `payload_state_machine` | 68.450 | 65.637 | **62.533** | n/a | n/a |
| `captured_closure_queue` | **78.369** | 80.883 | 82.924 | n/a | n/a |
| `dynamic_method_mix` | **100.358** | 101.319 | 101.193 | n/a | n/a |
| `csv_table_pipeline` | 62.016 | 70.079 | **61.657** | n/a | n/a |
| `chacha20` | **5.069** | 20.204 | 21.072 | n/a | n/a |
| `poly1305` | **8.031** | 17.209 | 17.544 | n/a | n/a |
| `blake2b` | **26.714** | 45.191 | 50.780 | n/a | n/a |
| `sha512` | **31.910** | 32.560 | 34.773 | n/a | n/a |
| `x25519` | **21.118** | 32.393 | 32.725 | n/a | n/a |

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
| _(floor: empty program)_ | _4.743_ | _67.962_ | _**72.705**_ | _25.700_ | _34.005_ | _45.171_ |
| `lcg` | 4.806 | 71.609 | **76.415** | 25.464 | 39.642 | 52.168 |
| `packet_classifier` | 5.008 | 71.723 | **76.731** | 25.618 | 40.629 | 51.016 |
| `ring_write` | 7.222 | 81.704 | **88.926** | 27.825 | 42.569 | 52.100 |
| `histogram_bins` | 7.473 | 82.528 | **90.001** | 28.306 | 54.990 | 57.784 |
| `prefix_scan` | 7.363 | 78.248 | **85.611** | 29.183 | 43.475 | 54.747 |
| `binary_search` | 7.423 | 84.843 | **92.266** | 28.331 | 42.439 | 55.509 |
| `sort_window` | 7.577 | 86.802 | **94.379** | 28.719 | 47.423 | 59.173 |
| `bloom_filter` | 7.854 | 83.213 | **91.067** | 28.729 | 45.466 | 55.901 |
| `hash_join` | 9.972 | 104.768 | **114.740** | 31.493 | 85.956 | 84.663 |
| `sieve` | 7.479 | 87.312 | **94.791** | 29.120 | 50.143 | 63.836 |
| `fib` | 5.088 | 74.788 | **79.876** | 26.086 | 41.646 | 52.491 |
| `collatz` | 5.230 | 73.802 | **79.032** | 26.141 | 41.505 | 56.969 |
| `matmul` | 7.397 | 85.466 | **92.863** | 28.148 | 49.661 | 67.752 |
| `json_parse` | 39.010 | 247.577 | **286.587** | 61.734 | 69.199 | 122.413 |
| `nbody` | 8.178 | 86.848 | **95.026** | 29.490 | 58.022 | 76.021 |
| `safe_record_array` | 11.192 | 164.606 | **175.798** | 31.933 | 49.708 | 69.232 |
| `payload_state_machine` | 15.454 | 153.211 | **168.665** | 36.276 | 52.729 | 74.216 |
| `captured_closure_queue` | 14.034 | 177.310 | **191.344** | 34.603 | 59.402 | 92.406 |
| `dynamic_method_mix` | 13.196 | 177.928 | **191.124** | 34.553 | 54.878 | 85.784 |
| `csv_table_pipeline` | 44.110 | 341.547 | **385.657** | 66.499 | 138.699 | 190.733 |
| `chacha20` | 39.436 | 295.456 | **334.892** | 60.856 | 64.759 | 86.347 |
| `poly1305` | 32.108 | 191.660 | **223.768** | 53.261 | 65.748 | 93.899 |
| `blake2b` | 19.774 | 189.735 | **209.509** | 41.866 | 65.598 | 91.779 |
| `sha512` | 19.219 | 194.610 | **213.829** | 40.710 | 65.242 | 83.008 |
| `x25519` | 28.223 | 698.321 | **726.544** | 48.940 | 573.018 | 321.973 |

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
