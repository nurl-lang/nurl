# Benchmark results — NURL vs C vs Rust vs Node vs Python

Generated `2026-12-18T08:18:02Z` by `bench/bench.sh`. **Do not edit by hand** — the next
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
| Commit | `1b19eaf7ddcae83384e998f93299b94a828fef81` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/50254346259 |
| NURL | `v0.103.0-84-g1b19eaf7d` |
| C | clang version 23.1.5 (https://github.com/llvm/llvm-project 392dfff97d29b59d77e5cac6d4b6ef2585fe7117) |
| Rust | rustc 1.100.1 (20ddd0171 2026-11-25) |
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
| _(floor: empty program)_ | _2.916_ | _2.793_ | _2.961_ | _20.253_ | _11.077_ |
| `lcg` | **31.500** | 31.505 | 31.544 | 1173.014 | 2962.489 |
| `packet_classifier` | 45.241 | **43.895** | 45.369 | 134.437 | 2494.278 |
| `ring_write` | 32.857 | 31.927 | **31.763** | 55.231 | 3544.025 |
| `histogram_bins` | 31.887 | **31.766** | 31.774 | 55.373 | 3263.264 |
| `prefix_scan` | **18.701** | 18.857 | 18.740 | 51.647 | 2419.195 |
| `binary_search` | **17.256** | 17.551 | 17.459 | 77.735 | 3667.959 |
| `sort_window` | 24.822 | **24.280** | 24.857 | 146.399 | 7498.247 |
| `bloom_filter` | 11.205 | 11.148 | **10.995** | 1693.834 | 4143.314 |
| `hash_join` | 22.541 | **17.542** | 19.529 | 1901.519 | 4170.711 |
| `sieve` | **16.115** | 16.592 | 16.461 | 51.594 | 1817.910 |
| `fib` | 21.150 | **20.357** | 21.009 | 80.344 | 556.450 |
| `collatz` | 11.174 | **10.884** | 11.197 | 41.068 | 374.417 |
| `matmul` | **22.540** | 22.928 | 22.995 | 55.466 | 1513.481 |
| `json_parse` | **5.597** | 8.977 | 12.011 | 29.455 | 22.803 |
| `nbody` | **18.238** | 29.944 | 19.203 | 64.159 | 1362.117 |
| `safe_record_array` | 45.625 | **41.074** | 44.822 | n/a | n/a |
| `payload_state_machine` | 64.600 | 62.459 | **59.073** | n/a | n/a |
| `captured_closure_queue` | **73.723** | 77.871 | 83.477 | n/a | n/a |
| `dynamic_method_mix` | 100.132 | **95.265** | 95.315 | n/a | n/a |
| `csv_table_pipeline` | **58.575** | 67.918 | 59.595 | n/a | n/a |
| `chacha20` | **5.107** | 19.236 | 20.826 | n/a | n/a |
| `poly1305` | **7.873** | 16.593 | 16.809 | n/a | n/a |
| `blake2b` | **25.752** | 43.389 | 48.558 | n/a | n/a |
| `sha512` | **30.671** | 31.468 | 35.511 | n/a | n/a |
| `x25519` | **20.607** | 31.612 | 31.809 | n/a | n/a |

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
| _(floor: empty program)_ | _4.604_ | _59.073_ | _**63.677**_ | _25.615_ | _36.269_ | _55.206_ |
| `lcg` | 4.695 | 62.507 | **67.202** | 25.313 | 40.545 | 61.351 |
| `packet_classifier` | 4.832 | 63.891 | **68.723** | 25.761 | 42.046 | 69.252 |
| `ring_write` | 8.412 | 65.608 | **74.020** | 29.120 | 42.492 | 64.720 |
| `histogram_bins` | 8.746 | 67.196 | **75.942** | 29.967 | 55.744 | 69.361 |
| `prefix_scan` | 8.399 | 69.078 | **77.477** | 30.173 | 44.664 | 65.479 |
| `binary_search` | 8.741 | 67.768 | **76.509** | 29.853 | 44.497 | 70.404 |
| `sort_window` | 9.085 | 70.212 | **79.297** | 31.126 | 51.788 | 77.131 |
| `bloom_filter` | 9.840 | 73.283 | **83.123** | 32.568 | 49.862 | 72.804 |
| `hash_join` | 11.274 | 111.868 | **123.142** | 32.475 | 89.438 | 99.093 |
| `sieve` | 8.445 | 68.222 | **76.667** | 29.513 | 50.140 | 73.211 |
| `fib` | 4.776 | 62.853 | **67.629** | 25.420 | 42.022 | 64.085 |
| `collatz` | 4.773 | 64.015 | **68.788** | 25.189 | 40.857 | 61.746 |
| `matmul` | 8.438 | 64.614 | **73.052** | 28.616 | 48.426 | 77.636 |
| `json_parse` | 26.537 | 186.179 | **212.716** | 47.176 | 74.033 | 135.489 |
| `nbody` | 9.451 | 69.897 | **79.348** | 30.254 | 57.982 | 87.792 |
| `safe_record_array` | 10.338 | 159.142 | **169.480** | 31.072 | 48.442 | 81.956 |
| `payload_state_machine` | 14.598 | 136.732 | **151.330** | 34.961 | 50.935 | 84.998 |
| `captured_closure_queue` | 13.485 | 172.070 | **185.555** | 34.211 | 56.229 | 105.304 |
| `dynamic_method_mix` | 12.410 | 174.944 | **187.354** | 33.279 | 71.785 | 96.176 |
| `csv_table_pipeline` | 45.531 | 327.573 | **373.104** | 66.014 | 130.206 | 197.565 |
| `chacha20` | 34.870 | 281.328 | **316.198** | 55.757 | 63.015 | 97.975 |
| `poly1305` | 30.057 | 181.547 | **211.604** | 51.112 | 63.522 | 104.982 |
| `blake2b` | 19.154 | 174.218 | **193.372** | 39.553 | 64.293 | 103.003 |
| `sha512` | 19.081 | 197.701 | **216.782** | 40.465 | 64.519 | 93.916 |
| `x25519` | 25.975 | 687.158 | **713.133** | 46.803 | 553.242 | 329.911 |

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
