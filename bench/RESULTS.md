# Benchmark results — NURL vs C vs Rust vs Node vs Python

Generated `2027-01-01T04:43:44Z` by `bench/bench.sh`. **Do not edit by hand** — the next
run overwrites it. The machine-readable form of this same run is
[`results/latest.json`](results/latest.json), which is what the landing
page renders its table from.

## Environment

| Item | Value |
|---|---|
| Host | `GitHub Actions ubuntu-latest runner` |
| Kernel | `Linux 7.0.0-1024-azure x86_64` |
| CPU | AMD EPYC 9V45 96-Core Processor (4 logical cores) |
| Memory | 16366600 KiB |
| Commit | `8ce57fc9915c82a9741b1c21a878e0ef0c9a09de` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/53089344313 |
| NURL | `v0.109.1` |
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
| _(floor: empty program)_ | _3.081_ | _3.132_ | _3.324_ | _24.639_ | _12.858_ |
| `lcg` | **30.813** | 31.813 | 30.980 | 1210.203 | 2960.591 |
| `packet_classifier` | **33.025** | 44.517 | 44.361 | 137.318 | 2495.080 |
| `ring_write` | 32.032 | **31.912** | 32.239 | 57.406 | 3518.577 |
| `histogram_bins` | **32.184** | 32.327 | 32.775 | 58.693 | 3243.012 |
| `prefix_scan` | **7.857** | 18.843 | 19.249 | 54.456 | 2342.069 |
| `binary_search` | 17.665 | **16.843** | 18.663 | 76.577 | 3694.400 |
| `sort_window` | **23.288** | 23.327 | 24.116 | 145.768 | 7652.057 |
| `bloom_filter` | **11.875** | 11.974 | 12.024 | 1676.131 | 4249.272 |
| `hash_join` | 19.990 | **18.741** | 21.313 | 1987.914 | 4355.911 |
| `sieve` | **16.058** | 18.459 | 18.367 | 54.777 | 1784.510 |
| `fib` | 22.745 | **22.597** | 22.671 | 86.695 | 574.550 |
| `collatz` | **12.365** | 12.387 | 12.544 | 46.271 | 406.839 |
| `matmul` | 23.908 | **23.823** | 23.881 | 58.312 | 1600.687 |
| `json_parse` | **5.821** | 9.209 | 13.338 | 32.009 | 27.355 |
| `nbody` | **17.610** | 30.966 | 21.141 | 70.715 | 1406.618 |
| `safe_record_array` | 47.785 | **43.067** | 47.637 | n/a | n/a |
| `payload_state_machine` | **64.061** | 65.891 | 64.486 | n/a | n/a |
| `captured_closure_queue` | **76.976** | 81.009 | 85.906 | n/a | n/a |
| `dynamic_method_mix` | **73.269** | 99.570 | 100.110 | n/a | n/a |
| `csv_table_pipeline` | **49.660** | 72.580 | 63.135 | n/a | n/a |
| `chacha20` | **5.750** | 21.142 | 22.454 | n/a | n/a |
| `poly1305` | **8.778** | 18.102 | 18.363 | n/a | n/a |
| `blake2b` | **41.853** | 46.801 | 50.784 | n/a | n/a |
| `sha512` | **22.409** | 33.307 | 36.145 | n/a | n/a |
| `x25519` | **22.570** | 32.904 | 33.216 | n/a | n/a |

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
| _(floor: empty program)_ | _5.726_ | _37.997_ | _**43.723**_ | _26.460_ | _39.277_ | _49.113_ |
| `lcg` | 5.987 | 41.451 | **47.438** | 27.016 | 45.149 | 55.072 |
| `packet_classifier` | 6.568 | 41.024 | **47.592** | 28.175 | 47.495 | 57.136 |
| `ring_write` | 12.475 | 44.714 | **57.189** | 34.377 | 47.885 | 62.239 |
| `histogram_bins` | 12.623 | 61.877 | **74.500** | 34.219 | 61.871 | 63.330 |
| `prefix_scan` | 13.117 | 49.965 | **63.082** | 34.504 | 48.405 | 59.724 |
| `binary_search` | 12.441 | 49.505 | **61.946** | 33.405 | 46.943 | 62.002 |
| `sort_window` | 12.322 | 51.455 | **63.777** | 33.763 | 51.746 | 67.441 |
| `bloom_filter` | 13.353 | 48.704 | **62.057** | 35.646 | 50.883 | 63.535 |
| `hash_join` | 14.164 | 80.124 | **94.288** | 35.247 | 89.782 | 91.027 |
| `sieve` | 12.848 | 46.936 | **59.784** | 34.443 | 52.353 | 66.310 |
| `fib` | 6.572 | 41.951 | **48.523** | 28.117 | 47.029 | 57.000 |
| `collatz` | 6.914 | 42.200 | **49.114** | 28.863 | 47.722 | 58.567 |
| `matmul` | 13.067 | 47.562 | **60.629** | 34.420 | 54.345 | 72.008 |
| `json_parse` | 47.788 | 231.968 | **279.756** | 69.264 | 78.569 | 134.448 |
| `nbody` | 17.333 | 67.019 | **84.352** | 38.465 | 64.257 | 80.572 |
| `safe_record_array` | 12.543 | 53.874 | **66.417** | 33.906 | 55.146 | 77.859 |
| `payload_state_machine` | 17.230 | 61.021 | **78.251** | 36.557 | 53.565 | 76.243 |
| `captured_closure_queue` | 15.028 | 68.672 | **83.700** | 34.102 | 59.516 | 93.924 |
| `dynamic_method_mix` | 14.422 | 71.057 | **85.479** | 33.660 | 55.845 | 85.346 |
| `csv_table_pipeline` | 68.746 | 321.595 | **390.341** | 90.758 | 142.698 | 204.663 |
| `chacha20` | 31.589 | 209.337 | **240.926** | 52.120 | 69.115 | 96.142 |
| `poly1305` | 24.198 | 144.333 | **168.531** | 44.506 | 71.752 | 101.476 |
| `blake2b` | 24.918 | 227.834 | **252.752** | 45.932 | 70.674 | 102.617 |
| `sha512` | 30.204 | 138.072 | **168.276** | 51.555 | 69.658 | 90.341 |
| `x25519` | 30.197 | 416.197 | **446.394** | 50.861 | 610.590 | 346.509 |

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
