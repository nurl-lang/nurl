# Benchmark results — NURL vs C vs Rust vs Node vs Python

Generated `2026-12-31T16:42:39Z` by `bench/bench.sh`. **Do not edit by hand** — the next
run overwrites it. The machine-readable form of this same run is
[`results/latest.json`](results/latest.json), which is what the landing
page renders its table from.

## Environment

| Item | Value |
|---|---|
| Host | `GitHub Actions ubuntu-latest runner` |
| Kernel | `Linux 7.0.0-1021-aws x86_64` |
| CPU | Intel(R) Xeon(R) 6975P-C (4 logical cores) |
| Memory | 16077508 KiB |
| Commit | `b1532122a7338f8f1040d954d2f848ad715f032a` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/53000556593 |
| NURL | `v0.109.0` |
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
| _(floor: empty program)_ | _2.448_ | _2.402_ | _2.479_ | _20.996_ | _10.783_ |
| `lcg` | 34.632 | 34.652 | **34.618** | 1146.382 | 3320.286 |
| `packet_classifier` | **48.274** | 58.775 | 58.898 | 141.070 | 2632.547 |
| `ring_write` | 37.405 | 37.646 | **37.338** | 58.044 | 4060.463 |
| `histogram_bins` | **35.535** | 35.596 | 35.605 | 60.848 | 3663.975 |
| `prefix_scan` | **7.782** | 19.626 | 19.878 | 57.645 | 2735.012 |
| `binary_search` | **23.380** | 31.241 | 32.647 | 96.633 | 4103.014 |
| `sort_window` | **33.084** | 33.773 | 34.706 | 147.280 | 7366.547 |
| `bloom_filter` | **13.074** | 13.081 | 13.183 | 2007.345 | 5048.539 |
| `hash_join` | 22.771 | **20.636** | 22.636 | 2451.788 | 5391.296 |
| `sieve` | **35.661** | 38.309 | 37.948 | 75.727 | 2086.002 |
| `fib` | **20.718** | 23.833 | 23.995 | 96.241 | 667.138 |
| `collatz` | 14.677 | **14.432** | 14.649 | 52.289 | 447.936 |
| `matmul` | 17.609 | **17.364** | 17.606 | 58.533 | 1928.433 |
| `json_parse` | **5.067** | 8.301 | 11.114 | 29.315 | 25.315 |
| `nbody` | **17.775** | 28.318 | 19.002 | 64.498 | 1755.157 |
| `safe_record_array` | **49.032** | 49.309 | 52.226 | n/a | n/a |
| `payload_state_machine` | **65.667** | 67.490 | 67.607 | n/a | n/a |
| `captured_closure_queue` | 76.345 | **73.326** | 84.898 | n/a | n/a |
| `dynamic_method_mix` | **88.653** | 98.593 | 96.179 | n/a | n/a |
| `csv_table_pipeline` | **55.940** | 76.172 | 71.700 | n/a | n/a |
| `chacha20` | **5.207** | 28.857 | 27.416 | n/a | n/a |
| `poly1305` | **9.511** | 21.575 | 21.902 | n/a | n/a |
| `blake2b` | **27.446** | 41.268 | 44.975 | n/a | n/a |
| `sha512` | **27.478** | 36.495 | 39.799 | n/a | n/a |
| `x25519` | **25.030** | 35.492 | 35.291 | n/a | n/a |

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
| _(floor: empty program)_ | _4.443_ | _29.984_ | _**34.427**_ | _20.138_ | _28.901_ | _45.717_ |
| `lcg` | 4.802 | 31.315 | **36.117** | 20.545 | 33.672 | 47.488 |
| `packet_classifier` | 5.144 | 31.688 | **36.832** | 21.278 | 36.180 | 50.162 |
| `ring_write` | 10.914 | 34.286 | **45.200** | 26.312 | 34.266 | 49.570 |
| `histogram_bins` | 10.923 | 52.611 | **63.534** | 25.713 | 49.193 | 54.251 |
| `prefix_scan` | 10.928 | 36.849 | **47.777** | 25.415 | 35.097 | 53.326 |
| `binary_search` | 11.047 | 40.188 | **51.235** | 26.576 | 33.727 | 52.109 |
| `sort_window` | 11.451 | 43.148 | **54.599** | 26.570 | 39.447 | 58.477 |
| `bloom_filter` | 11.297 | 36.412 | **47.709** | 25.679 | 39.529 | 55.245 |
| `hash_join` | 14.693 | 79.571 | **94.264** | 31.119 | 87.598 | 90.350 |
| `sieve` | 11.208 | 38.704 | **49.912** | 26.802 | 41.044 | 59.417 |
| `fib` | 5.396 | 32.404 | **37.800** | 21.581 | 33.248 | 48.867 |
| `collatz` | 4.990 | 30.983 | **35.973** | 19.672 | 31.854 | 48.032 |
| `matmul` | 11.626 | 40.709 | **52.335** | 27.784 | 42.175 | 66.189 |
| `json_parse` | 49.128 | 238.853 | **287.981** | 65.128 | 68.978 | 131.828 |
| `nbody` | 16.351 | 58.922 | **75.273** | 31.787 | 50.766 | 77.256 |
| `safe_record_array` | 11.779 | 45.613 | **57.392** | 27.029 | 41.397 | 69.224 |
| `payload_state_machine` | 16.925 | 55.212 | **72.137** | 32.041 | 44.675 | 73.602 |
| `captured_closure_queue` | 14.994 | 67.232 | **82.226** | 30.561 | 51.219 | 93.646 |
| `dynamic_method_mix` | 13.825 | 70.466 | **84.291** | 29.477 | 47.699 | 87.164 |
| `csv_table_pipeline` | 68.691 | 319.644 | **388.335** | 84.535 | 142.277 | 205.597 |
| `chacha20` | 32.464 | 213.041 | **245.505** | 48.173 | 58.729 | 87.452 |
| `poly1305` | 24.289 | 139.947 | **164.236** | 39.819 | 62.033 | 97.647 |
| `blake2b` | 25.291 | 247.617 | **272.908** | 41.477 | 60.372 | 97.463 |
| `sha512` | 31.196 | 141.625 | **172.821** | 47.718 | 59.222 | 83.513 |
| `x25519` | 30.538 | 488.063 | **518.601** | 46.494 | 701.690 | 384.908 |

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
