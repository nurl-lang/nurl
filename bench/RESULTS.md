# Benchmark results — NURL vs C vs Rust vs Node vs Python

Generated `2026-12-27T08:54:22Z` by `bench/bench.sh`. **Do not edit by hand** — the next
run overwrites it. The machine-readable form of this same run is
[`results/latest.json`](results/latest.json), which is what the landing
page renders its table from.

## Environment

| Item | Value |
|---|---|
| Host | `GitHub Actions ubuntu-latest runner` |
| Kernel | `Linux 7.0.0-1024-azure x86_64` |
| CPU | AMD EPYC 9V74 80-Core Processor (4 logical cores) |
| Memory | 16366600 KiB |
| Commit | `629ec47be491b257911a19bf69e0ba4f7ba1fcac` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/52083452344 |
| NURL | `v0.106.0-8-g629ec47be` |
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
| _(floor: empty program)_ | _3.245_ | _3.232_ | _3.517_ | _26.779_ | _13.902_ |
| `lcg` | **36.661** | 36.717 | 36.808 | 1464.266 | 4030.192 |
| `packet_classifier` | **51.622** | 51.636 | 51.750 | 129.816 | 3387.593 |
| `ring_write` | 39.498 | **39.212** | 39.461 | 64.338 | 4906.957 |
| `histogram_bins` | 37.154 | **36.915** | 37.157 | 66.394 | 4482.756 |
| `prefix_scan` | 21.445 | **21.231** | 21.542 | 61.267 | 3326.248 |
| `binary_search` | **28.995** | 34.602 | 36.029 | 95.053 | 4958.475 |
| `sort_window` | 25.689 | **25.617** | 25.698 | 130.692 | 9353.376 |
| `bloom_filter` | **15.320** | 16.395 | 18.133 | 2131.087 | 6014.602 |
| `hash_join` | 23.092 | **23.068** | 25.690 | 2581.118 | 5630.985 |
| `sieve` | 21.320 | 24.380 | **21.056** | 64.036 | 2432.687 |
| `fib` | **24.615** | 27.865 | 28.142 | 118.923 | 891.232 |
| `collatz` | 12.683 | **12.678** | 13.013 | 46.685 | 527.292 |
| `matmul` | **37.829** | 38.002 | 38.061 | 64.490 | 2360.349 |
| `json_parse` | **6.199** | 10.828 | 15.421 | 36.446 | 28.541 |
| `nbody` | **22.268** | 41.210 | 23.033 | 82.755 | 2321.726 |
| `safe_record_array` | 51.059 | **48.629** | 56.566 | n/a | n/a |
| `payload_state_machine` | 66.953 | **64.644** | 66.430 | n/a | n/a |
| `captured_closure_queue` | 79.136 | **75.410** | 87.233 | n/a | n/a |
| `dynamic_method_mix` | 103.015 | **101.911** | 104.336 | n/a | n/a |
| `csv_table_pipeline` | **70.909** | 85.009 | 72.648 | n/a | n/a |
| `chacha20` | **6.511** | 34.736 | 29.719 | n/a | n/a |
| `poly1305` | **12.770** | 20.323 | 20.630 | n/a | n/a |
| `blake2b` | **39.031** | 57.100 | 62.817 | n/a | n/a |
| `sha512` | 40.809 | **40.261** | 43.979 | n/a | n/a |
| `x25519` | **30.251** | 44.712 | 45.337 | n/a | n/a |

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
| _(floor: empty program)_ | _5.370_ | _80.709_ | _**86.079**_ | _28.855_ | _38.830_ | _51.425_ |
| `lcg` | 5.491 | 85.064 | **90.555** | 28.999 | 43.982 | 57.485 |
| `packet_classifier` | 5.566 | 86.141 | **91.707** | 29.319 | 45.224 | 57.651 |
| `ring_write` | 8.455 | 95.034 | **103.489** | 31.860 | 46.488 | 58.856 |
| `histogram_bins` | 8.610 | 96.580 | **105.190** | 32.323 | 63.780 | 64.458 |
| `prefix_scan` | 8.949 | 89.170 | **98.119** | 32.515 | 48.267 | 61.479 |
| `binary_search` | 8.908 | 99.226 | **108.134** | 32.481 | 46.185 | 61.472 |
| `sort_window` | 8.492 | 97.775 | **106.267** | 31.565 | 50.925 | 64.742 |
| `bloom_filter` | 9.063 | 95.963 | **105.026** | 32.206 | 55.920 | 61.643 |
| `hash_join` | 11.738 | 122.627 | **134.365** | 34.506 | 98.299 | 97.761 |
| `sieve` | 8.477 | 97.036 | **105.513** | 31.559 | 51.756 | 64.935 |
| `fib` | 5.489 | 84.030 | **89.519** | 28.369 | 44.667 | 56.405 |
| `collatz` | 5.513 | 84.633 | **90.146** | 28.476 | 44.869 | 56.680 |
| `matmul` | 8.774 | 97.981 | **106.755** | 32.048 | 53.234 | 72.899 |
| `json_parse` | 47.202 | 271.024 | **318.226** | 70.627 | 77.486 | 137.643 |
| `nbody` | 9.591 | 96.565 | **106.156** | 32.828 | 64.145 | 83.520 |
| `safe_record_array` | 13.079 | 189.602 | **202.681** | 36.208 | 52.815 | 75.154 |
| `payload_state_machine` | 18.256 | 168.004 | **186.260** | 41.128 | 56.146 | 79.589 |
| `captured_closure_queue` | 16.785 | 203.973 | **220.758** | 40.461 | 64.079 | 101.032 |
| `dynamic_method_mix` | 15.628 | 200.266 | **215.894** | 39.206 | 60.120 | 93.210 |
| `csv_table_pipeline` | 54.532 | 399.938 | **454.470** | 78.700 | 151.071 | 216.775 |
| `chacha20` | 50.467 | 346.387 | **396.854** | 73.671 | 70.212 | 93.931 |
| `poly1305` | 42.066 | 217.515 | **259.581** | 65.400 | 72.910 | 105.674 |
| `blake2b` | 24.304 | 211.586 | **235.890** | 47.904 | 71.583 | 103.731 |
| `sha512` | 23.620 | 229.786 | **253.406** | 46.923 | 68.745 | 91.514 |
| `x25519` | 35.728 | 919.451 | **955.179** | 60.129 | 741.412 | 401.483 |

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
