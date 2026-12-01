# Benchmark results — NURL vs C vs Rust vs Node vs Python

Generated `2026-12-01T19:18:22Z` by `bench/bench.sh`. **Do not edit by hand** — the next
run overwrites it. The machine-readable form of this same run is
[`results/latest.json`](results/latest.json), which is what the landing
page renders its table from.

## Environment

| Item | Value |
|---|---|
| Host | `GitHub Actions ubuntu-latest runner` |
| Kernel | `Linux 7.0.0-1020-azure x86_64` |
| CPU | Intel(R) Xeon(R) 6973P-C (4 logical cores) |
| Memory | 16365620 KiB |
| Commit | `de98c1b7af4d1ef38a7c1e596631c504332677d9` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/46723511035 |
| NURL | `v0.96.0-1-gde98c1b7a` |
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
| _(floor: empty program)_ | _2.487_ | _2.349_ | _2.604_ | _21.376_ | _11.633_ |
| `lcg` | 31.587 | **31.293** | 31.338 | 1087.321 | 3233.523 |
| `packet_classifier` | 53.511 | 53.441 | **53.402** | 128.633 | 2480.720 |
| `ring_write` | 34.040 | 34.280 | **33.884** | 53.679 | 3820.923 |
| `histogram_bins` | 32.987 | 32.682 | **32.673** | 55.039 | 3457.688 |
| `prefix_scan` | 18.172 | **17.975** | 18.114 | 51.578 | 2588.356 |
| `binary_search` | 28.933 | 28.733 | **23.521** | 89.281 | 4043.524 |
| `sort_window` | 31.226 | **31.158** | 31.846 | 131.841 | 7073.528 |
| `bloom_filter` | **13.811** | 13.948 | 13.830 | 1884.182 | 4880.946 |
| `hash_join` | 19.282 | **18.755** | 21.587 | 2242.032 | 5390.248 |
| `sieve` | 37.230 | 36.730 | **36.401** | 73.415 | 1925.119 |
| `fib` | 22.621 | 25.209 | **21.692** | 103.251 | 616.360 |
| `collatz` | 13.716 | 13.322 | **13.286** | 47.903 | 413.816 |
| `matmul` | **15.671** | 16.208 | 16.590 | 53.114 | 1918.128 |
| `json_parse` | **5.121** | 7.847 | 10.321 | 25.913 | 22.852 |
| `nbody` | 20.788 | 30.517 | **17.701** | 65.649 | 1652.254 |
| `safe_record_array` | 46.782 | **45.039** | 47.627 | n/a | n/a |
| `payload_state_machine` | 64.493 | 61.510 | **58.965** | n/a | n/a |
| `captured_closure_queue` | 71.135 | **67.180** | 83.429 | n/a | n/a |
| `dynamic_method_mix` | 91.562 | 90.411 | **89.557** | n/a | n/a |
| `csv_table_pipeline` | **65.991** | 71.334 | 77.750 | n/a | n/a |
| `chacha20` | **4.860** | 26.612 | 25.362 | n/a | n/a |
| `poly1305` | **9.346** | 19.762 | 19.874 | n/a | n/a |
| `blake2b` | **37.664** | 38.368 | 41.929 | n/a | n/a |
| `sha512` | **33.220** | 38.907 | 45.098 | n/a | n/a |
| `x25519` | **22.700** | 35.035 | 37.355 | n/a | n/a |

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
| _(floor: empty program)_ | _4.417_ | _53.750_ | _**58.167**_ | _21.457_ | _25.528_ | _43.141_ |
| `lcg` | 4.529 | 54.983 | **59.512** | 20.516 | 28.819 | 45.441 |
| `packet_classifier` | 4.513 | 56.451 | **60.964** | 19.993 | 29.190 | 46.367 |
| `ring_write` | 9.121 | 56.130 | **65.251** | 25.013 | 30.290 | 47.385 |
| `histogram_bins` | 9.837 | 58.375 | **68.212** | 26.894 | 47.462 | 52.194 |
| `prefix_scan` | 9.338 | 56.005 | **65.343** | 25.802 | 35.290 | 51.330 |
| `binary_search` | 9.971 | 58.801 | **68.772** | 27.389 | 30.718 | 49.641 |
| `sort_window` | 9.692 | 59.063 | **68.755** | 27.755 | 38.920 | 58.030 |
| `bloom_filter` | 9.962 | 59.319 | **69.281** | 26.576 | 37.598 | 52.997 |
| `hash_join` | 12.070 | 99.514 | **111.584** | 28.869 | 80.057 | 85.311 |
| `sieve` | 9.461 | 58.419 | **67.880** | 26.293 | 36.720 | 56.159 |
| `fib` | 4.950 | 55.942 | **60.892** | 21.948 | 32.182 | 47.522 |
| `collatz` | 4.784 | 55.931 | **60.715** | 20.120 | 30.776 | 52.726 |
| `matmul` | 9.354 | 56.152 | **65.506** | 25.368 | 37.005 | 62.162 |
| `json_parse` | 31.794 | 199.607 | **231.401** | 50.984 | 63.235 | 123.861 |
| `nbody` | 10.143 | 59.400 | **69.543** | 25.628 | 49.043 | 76.753 |
| `safe_record_array` | 11.556 | 162.226 | **173.782** | 28.386 | 37.811 | 68.129 |
| `payload_state_machine` | 18.846 | 140.966 | **159.812** | 36.904 | 42.800 | 70.992 |
| `captured_closure_queue` | 15.257 | 182.752 | **198.009** | 34.494 | 55.275 | 101.846 |
| `dynamic_method_mix` | 14.315 | 178.779 | **193.094** | 33.099 | 44.652 | 85.752 |
| `csv_table_pipeline` | 65.688 | 369.481 | **435.169** | 85.444 | 134.322 | 198.302 |
| `chacha20` | 42.518 | 329.652 | **372.170** | 61.338 | 56.854 | 85.816 |
| `poly1305` | 35.303 | 189.493 | **224.796** | 53.159 | 57.896 | 93.657 |
| `blake2b` | 23.942 | 186.748 | **210.690** | 41.306 | 64.837 | 96.002 |
| `sha512` | 23.105 | 217.101 | **240.206** | 41.978 | 58.585 | 83.002 |
| `x25519` | 32.492 | 736.137 | **768.629** | 51.450 | 655.489 | 362.208 |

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
