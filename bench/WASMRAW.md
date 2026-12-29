# WebAssembly and native benchmark — raw measurements

Generated `2026-12-29T07:10:22Z` by `bench/wasmraw.py report`. Generated file; the next run
overwrites it. Every number below is in [`results/wasmraw.json`](results/wasmraw.json), with every individual
sample.

| Item | Value |
|---|---|
| Commit | `614fcc637752b6e3e27dad31550ab8c05d616344` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/52469234062 |
| Workload scale | ×1 (`BENCH_SCALE` in every source) |
| Timed runs per cell | 5 |
| Timed compiles per artefact | 3 |
| Per-run timeout | 1800 s |
| Run-order seed | 929626510 |
| Jobs (one per part file) | 25 |
| Rows in this report | 25 of 25 in `bench/manifest.tsv` |

## Method

* Corpus: `bench/manifest.tsv`. Sources: `bench/<name>.{nu,c,rs}`, unchanged except
  the one `BENCH_SCALE` line, rewritten to the workload scale before compiling.
* Each row is measured in one job on one host (section Hosts). A row's cells and
  the empty-program (floor) cells are measured in the same job.
* Gate: every cell runs once, untimed, its stdout captured. The output printed by
  more than half of the row's cells is the row's output. A cell that printed
  anything else, exited non-zero or timed out is not timed and takes no part in
  any comparison. Floor cells must exit 0 and print nothing.
* Timed rounds: 5. In every round every remaining cell, row and floor alike,
  runs once, in an order shuffled with Python's `random.Random(seed)`; the seed and
  every round's order are in the JSON.
* One sample: `bench/wasmraw_spawn.c` reads `CLOCK_MONOTONIC` immediately before
  `fork(2)` and immediately after `wait4(2)` returns for the child (wall). User CPU,
  system CPU and peak RSS are the child's `rusage` from that `wait4(2)`. CPU time is
  user + system, summed over all threads of the process. stdin and stderr are
  `/dev/null`; stdout is `/dev/null` in timed runs and a file in the gate run.
  Working directory: the repository root. No CPU pinning.
* Environment: identical in every cell except the eight `NURL_CPU_*` variables
  (`NURL_CPU_V3`, `NURL_CPU_V4`, `NURL_CPU_AES`, `NURL_CPU_VAES`, `NURL_CPU_VAES512`, `NURL_CPU_SHA`, `NURL_CPU_ADX`, `NURL_CPU_IFMA`): `1` in every cell, `0` in
  `nurl.native.dispatch-off`. `stdlib/runtime_core.c` masks a CPU feature from the
  NURL standard library's run-time dispatch when its variable is `0`; any other
  value leaves detection as it is.
* Statistics per cell: median, minimum and maximum over the timed runs. No sample is
  discarded.
* Winner: in each comparison (section Wins) the cell with the lowest median wall
  time wins the row. Equal medians all win. Every difference counts.

### Cells

| Cell | Artefact built with | Run as |
|---|---|---|
| `nurl.native` | `nurlc <src.nu>` → `.ll`; `clang -O2 -flto -Wl,-plugin-opt,-align-all-functions=6 -Wl,--as-needed <.ll> stdlib/runtime.o -lm -lpthread` (+ the FFI libs the runtime was built against) | `<nurl native>` |
| `nurl.native.dispatch-off` | the `nurl.native` binary | `<nurl native>` with `NURL_CPU_*=0` |
| `nurl.native.march-native` | as `nurl.native`, with `-march=native` added to the clang step | `<nurl native -march>` |
| `c.native` | `clang -O2 <src.c> -lm` | `<c native>` |
| `c.native.march-native` | `clang -O2 -march=native -ffp-contract=off <src.c> -lm` (clang's default `-ffp-contract=on` fuses `a*b+c` into FMA when the target has it) | `<c native -march>` |
| `rust.native` | `rustc -C opt-level=2 <src.rs>` | `<rust native>` |
| `rust.native.march-native` | `rustc -C opt-level=2 -C target-cpu=native <src.rs>` | `<rust native -march>` |
| `nurl.wasm.wasmtime` | `wasmbuilder -q <src.nu>` (packages/wasmbuilder, built from this checkout) | `wasmtime run -C cache=n --dir . <nurl wasm>` |
| `nurl.wasm.nwasm` | `wasmbuilder -q <src.nu>` (packages/wasmbuilder, built from this checkout) | `nwasm run --dir . <nurl wasm>` |
| `c.wasm.wasmtime` | `zig cc --target=wasm32-wasi -O2 <src.c> -lm` | `wasmtime run -C cache=n --dir . <c wasm>` |
| `c.wasm.nwasm` | `zig cc --target=wasm32-wasi -O2 <src.c> -lm` | `nwasm run --dir . <c wasm>` |
| `rust.wasm.wasmtime` | `rustc --target wasm32-wasip1 -C opt-level=2 <src.rs>` | `wasmtime run -C cache=n --dir . <rust wasm>` |
| `rust.wasm.nwasm` | `rustc --target wasm32-wasip1 -C opt-level=2 <src.rs>` | `nwasm run --dir . <rust wasm>` |

`wasmbuilder` and `nwasm` are built from `packages/` with `NURL_SPLIT=0 ./nurl.sh`.
`-C cache=n` turns off wasmtime's on-disk compiled-module cache. The floor programs:
`@ main → i { ^ 0 }`, `int main(void) { return 0; }`, `fn main() {}`, built and run
exactly as the row cells.

## Hosts

| Part | Rows | CPU | Family | Logical CPUs | Memory KiB | Kernel | Governor |
|---|---|---|---|---:|---:|---|---|
| 0 | `binary_search` | Intel(R) Xeon(R) 6975P-C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16077500 | `Linux 7.0.0-1021-aws x86_64` | — |
| 1 | `blake2b` | AMD EPYC 7763 64-Core Processor | `amd-avx2-vaes-sha-adx` | 4 | 16366596 | `Linux 7.0.0-1024-azure x86_64` | — |
| 2 | `bloom_filter` | Intel(R) Xeon(R) 6973P-C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16365588 | `Linux 7.0.0-1024-azure x86_64` | schedutil |
| 3 | `captured_closure_queue` | AMD EPYC 7763 64-Core Processor | `amd-avx2-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 4 | `chacha20` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366604 | `Linux 7.0.0-1024-azure x86_64` | — |
| 5 | `collatz` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366604 | `Linux 7.0.0-1024-azure x86_64` | — |
| 6 | `csv_table_pipeline` | AMD EPYC 7763 64-Core Processor | `amd-avx2-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 7 | `dynamic_method_mix` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366604 | `Linux 7.0.0-1024-azure x86_64` | — |
| 8 | `fib` | AMD EPYC 9V45 96-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366592 | `Linux 7.0.0-1024-azure x86_64` | — |
| 9 | `hash_join` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366604 | `Linux 7.0.0-1024-azure x86_64` | — |
| 10 | `histogram_bins` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366604 | `Linux 7.0.0-1024-azure x86_64` | — |
| 11 | `json_parse` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366604 | `Linux 7.0.0-1024-azure x86_64` | — |
| 12 | `lcg` | Intel(R) Xeon(R) 6975P-C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16077504 | `Linux 7.0.0-1021-aws x86_64` | — |
| 13 | `matmul` | INTEL(R) XEON(R) PLATINUM 8573C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16365588 | `Linux 7.0.0-1024-azure x86_64` | schedutil |
| 14 | `nbody` | AMD EPYC 7763 64-Core Processor | `amd-avx2-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 15 | `packet_classifier` | AMD EPYC 7763 64-Core Processor | `amd-avx2-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 16 | `payload_state_machine` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366604 | `Linux 7.0.0-1024-azure x86_64` | — |
| 17 | `poly1305` | AMD EPYC 7763 64-Core Processor | `amd-avx2-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 18 | `prefix_scan` | INTEL(R) XEON(R) PLATINUM 8573C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16365592 | `Linux 7.0.0-1024-azure x86_64` | schedutil |
| 19 | `ring_write` | AMD EPYC 9V45 96-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 20 | `safe_record_array` | AMD EPYC 7763 64-Core Processor | `amd-avx2-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 21 | `sha512` | AMD EPYC 9V45 96-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366596 | `Linux 7.0.0-1024-azure x86_64` | — |
| 22 | `sieve` | AMD EPYC 9V45 96-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366596 | `Linux 7.0.0-1024-azure x86_64` | — |
| 23 | `sort_window` | AMD EPYC 7763 64-Core Processor | `amd-avx2-vaes-sha-adx` | 4 | 16366596 | `Linux 7.0.0-1024-azure x86_64` | — |
| 24 | `x25519` | Intel(R) Xeon(R) 6975P-C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16077504 | `Linux 7.0.0-1021-aws x86_64` | — |

CPU flags per part (the dispatch-relevant set `bench/cpu_env.py` reads):

* part 0: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 1: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq`
* part 2: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 3: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq`
* part 4: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 5: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 6: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq`
* part 7: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 8: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 9: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 10: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 11: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 12: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 13: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 14: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq`
* part 15: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq`
* part 16: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 17: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq`
* part 18: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 19: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 20: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq`
* part 21: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 22: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 23: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq`
* part 24: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`

## Toolchains

| Tool | Version |
|---|---|
| nurl | `v0.106.0-53-g614fcc637` |
| clang | `clang version 23.1.5 (https://github.com/llvm/llvm-project 392dfff97d29b59d77e5cac6d4b6ef2585fe7117)` |
| rustc | `rustc 1.101.0 (4fe83d837 2026-12-22)` |
| zig | `zig 0.17.1` |
| wasmtime | `wasmtime 48.0.2 (e9f1ea232 2026-09-10)` |
| wasmbuilder | `wasmbuilder 0.4.1` |
| nwasm | `nwasm 3.16.2 (pure NURL)` |
| python | `3.14.4` |

## NURL standard library CPU dispatch

Output of this program, built as `nurl.native` and as `nurl.wasm` are, on each host:

```
$ `stdlib/std/chacha20poly1305.nu`
$ `stdlib/std/x25519.nu`
@ main → i {
    ( nurl_println ( chacha20poly1305_cpu_tier ) )
    ( nurl_println ( x25519_cpu_tier ) )
    ^ 0
}
```

| Part | Native | Native, `NURL_CPU_*=0` | wasm on wasmtime | wasm on nwasm |
|---|---|---|---|---|
| 0 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 1 | `avx2 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 2 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 3 | `avx2 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 4 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 5 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 6 | `avx2 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 7 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 8 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 9 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 10 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 11 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 12 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 13 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 14 | `avx2 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 15 | `avx2 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 16 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 17 | `avx2 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 18 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 19 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 20 | `avx2 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 21 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 22 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 23 | `avx2 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 24 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |

The two words are `chacha20poly1305_cpu_tier` and `x25519_cpu_tier`
(`stdlib/std/chacha20poly1305.nu`, `stdlib/std/x25519.nu`).

## Native cells

Median wall-clock ms. Bold: lowest in the table's row.

| Benchmark | NURL | NURL dispatch-off | NURL -march | C | C -march | Rust | Rust -march |
|---|---:|---:|---:|---:|---:|---:|---:|
| _(floor, measured in the `lcg` job)_ | _0.667_ | _0.607_ | _0.613_ | _0.673_ | _0.527_ | _0.745_ | _0.749_ |
| `lcg` | 32.054 | 31.921 | **31.879** | 31.990 | 32.012 | 31.995 | 32.125 |
| `packet_classifier` | 55.298 | 55.290 | **55.256** | 55.428 | 55.299 | 55.510 | 55.617 |
| `ring_write` | 29.637 | **29.621** | 29.801 | 29.803 | 29.933 | 30.237 | 30.066 |
| `histogram_bins` | 33.987 | 33.936 | **33.586** | 34.011 | 33.677 | 34.169 | 33.745 |
| `prefix_scan` | 22.870 | **22.715** | 22.993 | 22.750 | 23.415 | 23.421 | 23.142 |
| `binary_search` | 20.589 | **20.452** | 25.366 | 21.267 | 23.136 | 36.030 | 28.437 |
| `sort_window` | 26.413 | 26.307 | 27.002 | 63.581 | 65.853 | **26.001** | 26.390 |
| `bloom_filter` | 11.974 | **11.884** | 14.118 | 12.299 | 13.641 | 12.056 | 11.985 |
| `hash_join` | 20.123 | **20.102** | 24.165 | 24.190 | 23.891 | 23.845 | 23.773 |
| `sieve` | 12.690 | 12.241 | **11.269** | 15.210 | 12.458 | 14.494 | 12.525 |
| `fib` | 18.727 | **18.013** | 18.830 | 19.686 | 19.218 | 18.769 | 18.611 |
| `collatz` | 10.010 | **9.943** | 10.134 | 10.278 | 10.324 | 10.220 | 10.328 |
| `matmul` | **20.312** | 20.679 | 21.030 | 20.955 | 21.148 | 20.994 | 20.978 |
| `json_parse` | 4.938 | **4.814** | 4.913 | 13.372 | 11.937 | 17.425 | 18.502 |
| `nbody` | 39.969 | 39.856 | 43.130 | 45.360 | 43.035 | 38.026 | **37.977** |
| `safe_record_array` | 54.767 | 54.847 | **51.751** | 54.159 | 53.765 | 65.271 | 66.539 |
| `payload_state_machine` | 61.374 | 61.558 | **60.474** | 62.121 | 61.569 | 63.702 | 63.964 |
| `captured_closure_queue` | 88.929 | 88.910 | 88.868 | 84.864 | **79.317** | 94.685 | 94.638 |
| `dynamic_method_mix` | 100.082 | 99.739 | 98.350 | 106.909 | **97.224** | 100.186 | 103.101 |
| `csv_table_pipeline` | 71.208 | 71.183 | **69.932** | 99.456 | 94.326 | 83.266 | 83.124 |
| `chacha20` | 3.908 | 11.580 | **3.872** | 32.003 | 25.859 | 34.814 | 28.141 |
| `poly1305` | **11.182** | 21.342 | 21.581 | 20.304 | 20.432 | 20.450 | 20.299 |
| `blake2b` | **36.261** | 38.037 | 37.327 | 65.322 | 60.162 | 69.114 | 66.653 |
| `sha512` | **16.664** | 23.666 | 19.315 | 31.569 | 26.491 | 30.623 | 24.698 |
| `x25519` | **22.813** | 27.436 | 23.637 | 36.741 | 35.837 | 35.228 | 34.524 |

## wasm cells

Median wall-clock ms. Bold: lowest in the table's row.

| Benchmark | NURL wasmtime | NURL nwasm | C wasmtime | C nwasm | Rust wasmtime | Rust nwasm |
|---|---:|---:|---:|---:|---:|---:|
| _(floor, measured in the `lcg` job)_ | _19.650_ | _1.043_ | _4.265_ | _1.330_ | _25.288_ | _1.967_ |
| `lcg` | 50.103 | **32.708** | 49.839 | 33.539 | 57.298 | 34.008 |
| `packet_classifier` | 78.027 | **49.123** | 77.757 | 50.993 | 85.087 | 51.352 |
| `ring_write` | 56.844 | **32.032** | 54.715 | 32.413 | 57.274 | 32.536 |
| `histogram_bins` | 67.180 | **36.645** | 62.324 | 37.210 | 70.310 | 38.128 |
| `prefix_scan` | 35.816 | **9.685** | 37.751 | 11.268 | 42.221 | 10.978 |
| `binary_search` | 67.832 | **33.061** | 62.420 | 35.669 | 75.316 | 33.962 |
| `sort_window` | 56.706 | **32.294** | 57.415 | 37.084 | 69.407 | 33.863 |
| `bloom_filter` | 38.232 | **11.179** | 32.602 | 14.245 | 39.833 | 12.978 |
| `hash_join` | 59.734 | 37.320 | 57.337 | **34.114** | 63.816 | 34.956 |
| `sieve` | 36.483 | **18.981** | 41.582 | 19.712 | 40.185 | 22.267 |
| `fib` | 45.159 | 25.797 | 43.066 | **22.226** | 44.920 | 23.302 |
| `collatz` | 36.887 | **11.199** | 36.488 | 12.692 | 44.127 | 13.636 |
| `matmul` | 48.212 | 23.495 | 44.828 | **22.676** | 55.536 | 25.323 |
| `json_parse` | 52.653 | 16.830 | 39.989 | **14.008** | 62.539 | 24.896 |
| `nbody` | 78.945 | 53.927 | 76.105 | **43.610** | 79.380 | 45.393 |
| `safe_record_array` | 98.216 | **68.199** | 101.319 | 71.009 | 106.506 | 71.868 |
| `payload_state_machine` | 117.358 | 83.889 | 113.287 | **83.504** | 118.934 | 87.726 |
| `captured_closure_queue` | 184.979 | 117.324 | 172.010 | **114.262** | 191.598 | 131.327 |
| `dynamic_method_mix` | 198.658 | **136.809** | 181.159 | 141.578 | 195.978 | 149.461 |
| `csv_table_pipeline` | 146.733 | **95.754** | 186.718 | 120.152 | 183.924 | 131.939 |
| `chacha20` | 61.292 | **34.046** | 62.224 | 40.522 | 65.401 | 43.394 |
| `poly1305` | 150.162 | 41.037 | 144.731 | **37.818** | 178.910 | 41.948 |
| `blake2b` | 92.058 | **51.436** | 111.688 | 72.959 | 129.751 | 82.389 |
| `sha512` | 51.118 | **32.486** | 54.718 | 38.245 | 57.528 | 38.504 |
| `x25519` | 193.742 | **66.600** | 258.014 | 84.407 | 301.638 | 82.869 |

## Wins

Per comparison: how many rows each cell won (lowest median wall time). A tie counts
for every tied cell. Rows where a cell of the comparison is not ok are counted only
among the cells that are.

**native, default flags: NURL / C / Rust** (25 rows)

| Cell | Rows won |
|---|---:|
| `nurl.native` | 19 |
| `c.native` | 4 |
| `rust.native` | 2 |

**native, -march=native: NURL / C / Rust** (25 rows)

| Cell | Rows won |
|---|---:|
| `nurl.native.march-native` | 15 |
| `rust.native.march-native` | 7 |
| `c.native.march-native` | 3 |

**native, NURL CPU dispatch off vs C / Rust default flags** (25 rows)

| Cell | Rows won |
|---|---:|
| `nurl.native.dispatch-off` | 20 |
| `c.native` | 3 |
| `rust.native` | 2 |

**wasm on wasmtime: NURL / C / Rust module** (25 rows)

| Cell | Rows won |
|---|---:|
| `c.wasm.wasmtime` | 16 |
| `nurl.wasm.wasmtime` | 9 |
| `rust.wasm.wasmtime` | 0 |

**wasm on nwasm: NURL / C / Rust module** (25 rows)

| Cell | Rows won |
|---|---:|
| `nurl.wasm.nwasm` | 17 |
| `c.wasm.nwasm` | 8 |
| `rust.wasm.nwasm` | 0 |

**NURL module: wasmtime / nwasm** (25 rows)

| Cell | Rows won |
|---|---:|
| `nurl.wasm.nwasm` | 25 |
| `nurl.wasm.wasmtime` | 0 |

**C module: wasmtime / nwasm** (25 rows)

| Cell | Rows won |
|---|---:|
| `c.wasm.nwasm` | 25 |
| `c.wasm.wasmtime` | 0 |

**Rust module: wasmtime / nwasm** (25 rows)

| Cell | Rows won |
|---|---:|
| `rust.wasm.nwasm` | 25 |
| `rust.wasm.wasmtime` | 0 |

**all thirteen cells** (25 rows)

| Cell | Rows won |
|---|---:|
| `nurl.native.march-native` | 7 |
| `nurl.native.dispatch-off` | 6 |
| `nurl.native` | 5 |
| `nurl.wasm.nwasm` | 3 |
| `c.native.march-native` | 2 |
| `rust.native` | 1 |
| `rust.native.march-native` | 1 |
| `c.native` | 0 |
| `nurl.wasm.wasmtime` | 0 |
| `c.wasm.wasmtime` | 0 |
| `c.wasm.nwasm` | 0 |
| `rust.wasm.wasmtime` | 0 |
| `rust.wasm.nwasm` | 0 |

### Winner per row

`next / winner` is the next-lowest median in the comparison divided by the winner's.

| Benchmark | Comparison | Winner | Median ms | next / winner |
|---|---|---|---:|---:|
| `lcg` | native, default flags: NURL / C / Rust | `c.native` | 31.990 | 1.0002 |
| `lcg` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 31.879 | 1.0042 |
| `lcg` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 31.921 | 1.0022 |
| `lcg` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 49.839 | 1.0053 |
| `lcg` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 32.708 | 1.0254 |
| `lcg` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 32.708 | 1.5318 |
| `lcg` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 33.539 | 1.4860 |
| `lcg` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 34.008 | 1.6848 |
| `lcg` | all thirteen cells | `nurl.native.march-native` | 31.879 | 1.0013 |
| `packet_classifier` | native, default flags: NURL / C / Rust | `nurl.native` | 55.298 | 1.0024 |
| `packet_classifier` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 55.256 | 1.0008 |
| `packet_classifier` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 55.290 | 1.0025 |
| `packet_classifier` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 77.757 | 1.0035 |
| `packet_classifier` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 49.123 | 1.0381 |
| `packet_classifier` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 49.123 | 1.5884 |
| `packet_classifier` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 50.993 | 1.5248 |
| `packet_classifier` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 51.352 | 1.6570 |
| `packet_classifier` | all thirteen cells | `nurl.wasm.nwasm` | 49.123 | 1.0381 |
| `ring_write` | native, default flags: NURL / C / Rust | `nurl.native` | 29.637 | 1.0056 |
| `ring_write` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 29.801 | 1.0044 |
| `ring_write` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 29.621 | 1.0062 |
| `ring_write` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 54.715 | 1.0389 |
| `ring_write` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 32.032 | 1.0119 |
| `ring_write` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 32.032 | 1.7746 |
| `ring_write` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 32.413 | 1.6880 |
| `ring_write` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 32.536 | 1.7603 |
| `ring_write` | all thirteen cells | `nurl.native.dispatch-off` | 29.621 | 1.0005 |
| `histogram_bins` | native, default flags: NURL / C / Rust | `nurl.native` | 33.987 | 1.0007 |
| `histogram_bins` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 33.586 | 1.0027 |
| `histogram_bins` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 33.936 | 1.0022 |
| `histogram_bins` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 62.324 | 1.0779 |
| `histogram_bins` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 36.645 | 1.0154 |
| `histogram_bins` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 36.645 | 1.8333 |
| `histogram_bins` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 37.210 | 1.6749 |
| `histogram_bins` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 38.128 | 1.8441 |
| `histogram_bins` | all thirteen cells | `nurl.native.march-native` | 33.586 | 1.0027 |
| `prefix_scan` | native, default flags: NURL / C / Rust | `c.native` | 22.750 | 1.0053 |
| `prefix_scan` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 22.993 | 1.0065 |
| `prefix_scan` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 22.715 | 1.0016 |
| `prefix_scan` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 35.816 | 1.0540 |
| `prefix_scan` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 9.685 | 1.1334 |
| `prefix_scan` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 9.685 | 3.6979 |
| `prefix_scan` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 11.268 | 3.3503 |
| `prefix_scan` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 10.978 | 3.8460 |
| `prefix_scan` | all thirteen cells | `nurl.wasm.nwasm` | 9.685 | 1.1334 |
| `binary_search` | native, default flags: NURL / C / Rust | `nurl.native` | 20.589 | 1.0329 |
| `binary_search` | native, -march=native: NURL / C / Rust | `c.native.march-native` | 23.136 | 1.0964 |
| `binary_search` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 20.452 | 1.0399 |
| `binary_search` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 62.420 | 1.0867 |
| `binary_search` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 33.061 | 1.0273 |
| `binary_search` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 33.061 | 2.0517 |
| `binary_search` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 35.669 | 1.7500 |
| `binary_search` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 33.962 | 2.2176 |
| `binary_search` | all thirteen cells | `nurl.native.dispatch-off` | 20.452 | 1.0067 |
| `sort_window` | native, default flags: NURL / C / Rust | `rust.native` | 26.001 | 1.0159 |
| `sort_window` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 26.390 | 1.0232 |
| `sort_window` | native, NURL CPU dispatch off vs C / Rust default flags | `rust.native` | 26.001 | 1.0118 |
| `sort_window` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 56.706 | 1.0125 |
| `sort_window` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 32.294 | 1.0486 |
| `sort_window` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 32.294 | 1.7559 |
| `sort_window` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 37.084 | 1.5483 |
| `sort_window` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 33.863 | 2.0496 |
| `sort_window` | all thirteen cells | `rust.native` | 26.001 | 1.0118 |
| `bloom_filter` | native, default flags: NURL / C / Rust | `nurl.native` | 11.974 | 1.0068 |
| `bloom_filter` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 11.985 | 1.1382 |
| `bloom_filter` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 11.884 | 1.0144 |
| `bloom_filter` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 32.602 | 1.1727 |
| `bloom_filter` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 11.179 | 1.1609 |
| `bloom_filter` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 11.179 | 3.4199 |
| `bloom_filter` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 14.245 | 2.2887 |
| `bloom_filter` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 12.978 | 3.0692 |
| `bloom_filter` | all thirteen cells | `nurl.wasm.nwasm` | 11.179 | 1.0631 |
| `hash_join` | native, default flags: NURL / C / Rust | `nurl.native` | 20.123 | 1.1849 |
| `hash_join` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 23.773 | 1.0050 |
| `hash_join` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 20.102 | 1.1862 |
| `hash_join` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 57.337 | 1.0418 |
| `hash_join` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 34.114 | 1.0247 |
| `hash_join` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 37.320 | 1.6006 |
| `hash_join` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 34.114 | 1.6807 |
| `hash_join` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 34.956 | 1.8256 |
| `hash_join` | all thirteen cells | `nurl.native.dispatch-off` | 20.102 | 1.0011 |
| `sieve` | native, default flags: NURL / C / Rust | `nurl.native` | 12.690 | 1.1421 |
| `sieve` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 11.269 | 1.1054 |
| `sieve` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 12.241 | 1.1841 |
| `sieve` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 36.483 | 1.1015 |
| `sieve` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 18.981 | 1.0385 |
| `sieve` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 18.981 | 1.9221 |
| `sieve` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 19.712 | 2.1095 |
| `sieve` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 22.267 | 1.8047 |
| `sieve` | all thirteen cells | `nurl.native.march-native` | 11.269 | 1.0862 |
| `fib` | native, default flags: NURL / C / Rust | `nurl.native` | 18.727 | 1.0022 |
| `fib` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 18.611 | 1.0118 |
| `fib` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 18.013 | 1.0419 |
| `fib` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 43.066 | 1.0431 |
| `fib` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 22.226 | 1.0484 |
| `fib` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 25.797 | 1.7506 |
| `fib` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 22.226 | 1.9376 |
| `fib` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 23.302 | 1.9277 |
| `fib` | all thirteen cells | `nurl.native.dispatch-off` | 18.013 | 1.0332 |
| `collatz` | native, default flags: NURL / C / Rust | `nurl.native` | 10.010 | 1.0210 |
| `collatz` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 10.134 | 1.0187 |
| `collatz` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 9.943 | 1.0279 |
| `collatz` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 36.488 | 1.0109 |
| `collatz` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 11.199 | 1.1333 |
| `collatz` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 11.199 | 3.2937 |
| `collatz` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 12.692 | 2.8748 |
| `collatz` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 13.636 | 3.2361 |
| `collatz` | all thirteen cells | `nurl.native.dispatch-off` | 9.943 | 1.0067 |
| `matmul` | native, default flags: NURL / C / Rust | `nurl.native` | 20.312 | 1.0316 |
| `matmul` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 20.978 | 1.0025 |
| `matmul` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 20.679 | 1.0134 |
| `matmul` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 44.828 | 1.0755 |
| `matmul` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 22.676 | 1.0361 |
| `matmul` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 23.495 | 2.0520 |
| `matmul` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 22.676 | 1.9769 |
| `matmul` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 25.323 | 2.1931 |
| `matmul` | all thirteen cells | `nurl.native` | 20.312 | 1.0180 |
| `json_parse` | native, default flags: NURL / C / Rust | `nurl.native` | 4.938 | 2.7081 |
| `json_parse` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 4.913 | 2.4298 |
| `json_parse` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 4.814 | 2.7776 |
| `json_parse` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 39.989 | 1.3167 |
| `json_parse` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 14.008 | 1.2015 |
| `json_parse` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 16.830 | 3.1285 |
| `json_parse` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 14.008 | 2.8547 |
| `json_parse` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 24.896 | 2.5120 |
| `json_parse` | all thirteen cells | `nurl.native.dispatch-off` | 4.814 | 1.0205 |
| `nbody` | native, default flags: NURL / C / Rust | `rust.native` | 38.026 | 1.0511 |
| `nbody` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 37.977 | 1.1332 |
| `nbody` | native, NURL CPU dispatch off vs C / Rust default flags | `rust.native` | 38.026 | 1.0481 |
| `nbody` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 76.105 | 1.0373 |
| `nbody` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 43.610 | 1.0409 |
| `nbody` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 53.927 | 1.4639 |
| `nbody` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 43.610 | 1.7451 |
| `nbody` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 45.393 | 1.7487 |
| `nbody` | all thirteen cells | `rust.native.march-native` | 37.977 | 1.0013 |
| `safe_record_array` | native, default flags: NURL / C / Rust | `c.native` | 54.159 | 1.0112 |
| `safe_record_array` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 51.751 | 1.0389 |
| `safe_record_array` | native, NURL CPU dispatch off vs C / Rust default flags | `c.native` | 54.159 | 1.0127 |
| `safe_record_array` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 98.216 | 1.0316 |
| `safe_record_array` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 68.199 | 1.0412 |
| `safe_record_array` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 68.199 | 1.4402 |
| `safe_record_array` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 71.009 | 1.4268 |
| `safe_record_array` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 71.868 | 1.4820 |
| `safe_record_array` | all thirteen cells | `nurl.native.march-native` | 51.751 | 1.0389 |
| `payload_state_machine` | native, default flags: NURL / C / Rust | `nurl.native` | 61.374 | 1.0122 |
| `payload_state_machine` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 60.474 | 1.0181 |
| `payload_state_machine` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 61.558 | 1.0092 |
| `payload_state_machine` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 113.287 | 1.0359 |
| `payload_state_machine` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 83.504 | 1.0046 |
| `payload_state_machine` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 83.889 | 1.3990 |
| `payload_state_machine` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 83.504 | 1.3567 |
| `payload_state_machine` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 87.726 | 1.3557 |
| `payload_state_machine` | all thirteen cells | `nurl.native.march-native` | 60.474 | 1.0149 |
| `captured_closure_queue` | native, default flags: NURL / C / Rust | `c.native` | 84.864 | 1.0479 |
| `captured_closure_queue` | native, -march=native: NURL / C / Rust | `c.native.march-native` | 79.317 | 1.1204 |
| `captured_closure_queue` | native, NURL CPU dispatch off vs C / Rust default flags | `c.native` | 84.864 | 1.0477 |
| `captured_closure_queue` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 172.010 | 1.0754 |
| `captured_closure_queue` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 114.262 | 1.0268 |
| `captured_closure_queue` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 117.324 | 1.5766 |
| `captured_closure_queue` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 114.262 | 1.5054 |
| `captured_closure_queue` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 131.327 | 1.4589 |
| `captured_closure_queue` | all thirteen cells | `c.native.march-native` | 79.317 | 1.0699 |
| `dynamic_method_mix` | native, default flags: NURL / C / Rust | `nurl.native` | 100.082 | 1.0010 |
| `dynamic_method_mix` | native, -march=native: NURL / C / Rust | `c.native.march-native` | 97.224 | 1.0116 |
| `dynamic_method_mix` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 99.739 | 1.0045 |
| `dynamic_method_mix` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 181.159 | 1.0818 |
| `dynamic_method_mix` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 136.809 | 1.0349 |
| `dynamic_method_mix` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 136.809 | 1.4521 |
| `dynamic_method_mix` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 141.578 | 1.2796 |
| `dynamic_method_mix` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 149.461 | 1.3112 |
| `dynamic_method_mix` | all thirteen cells | `c.native.march-native` | 97.224 | 1.0116 |
| `csv_table_pipeline` | native, default flags: NURL / C / Rust | `nurl.native` | 71.208 | 1.1693 |
| `csv_table_pipeline` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 69.932 | 1.1886 |
| `csv_table_pipeline` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 71.183 | 1.1698 |
| `csv_table_pipeline` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 146.733 | 1.2535 |
| `csv_table_pipeline` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 95.754 | 1.2548 |
| `csv_table_pipeline` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 95.754 | 1.5324 |
| `csv_table_pipeline` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 120.152 | 1.5540 |
| `csv_table_pipeline` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 131.939 | 1.3940 |
| `csv_table_pipeline` | all thirteen cells | `nurl.native.march-native` | 69.932 | 1.0179 |
| `chacha20` | native, default flags: NURL / C / Rust | `nurl.native` | 3.908 | 8.1881 |
| `chacha20` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 3.872 | 6.6789 |
| `chacha20` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 11.580 | 2.7637 |
| `chacha20` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 61.292 | 1.0152 |
| `chacha20` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 34.046 | 1.1902 |
| `chacha20` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 34.046 | 1.8003 |
| `chacha20` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 40.522 | 1.5356 |
| `chacha20` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 43.394 | 1.5072 |
| `chacha20` | all thirteen cells | `nurl.native.march-native` | 3.872 | 1.0095 |
| `poly1305` | native, default flags: NURL / C / Rust | `nurl.native` | 11.182 | 1.8157 |
| `poly1305` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 20.299 | 1.0065 |
| `poly1305` | native, NURL CPU dispatch off vs C / Rust default flags | `c.native` | 20.304 | 1.0072 |
| `poly1305` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 144.731 | 1.0375 |
| `poly1305` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 37.818 | 1.0851 |
| `poly1305` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 41.037 | 3.6592 |
| `poly1305` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 37.818 | 3.8270 |
| `poly1305` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 41.948 | 4.2650 |
| `poly1305` | all thirteen cells | `nurl.native` | 11.182 | 1.8153 |
| `blake2b` | native, default flags: NURL / C / Rust | `nurl.native` | 36.261 | 1.8014 |
| `blake2b` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 37.327 | 1.6117 |
| `blake2b` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 38.037 | 1.7173 |
| `blake2b` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 92.058 | 1.2132 |
| `blake2b` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 51.436 | 1.4185 |
| `blake2b` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 51.436 | 1.7898 |
| `blake2b` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 72.959 | 1.5308 |
| `blake2b` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 82.389 | 1.5749 |
| `blake2b` | all thirteen cells | `nurl.native` | 36.261 | 1.0294 |
| `sha512` | native, default flags: NURL / C / Rust | `nurl.native` | 16.664 | 1.8377 |
| `sha512` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 19.315 | 1.2787 |
| `sha512` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 23.666 | 1.2939 |
| `sha512` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 51.118 | 1.0704 |
| `sha512` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 32.486 | 1.1773 |
| `sha512` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 32.486 | 1.5735 |
| `sha512` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 38.245 | 1.4307 |
| `sha512` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 38.504 | 1.4941 |
| `sha512` | all thirteen cells | `nurl.native` | 16.664 | 1.1591 |
| `x25519` | native, default flags: NURL / C / Rust | `nurl.native` | 22.813 | 1.5442 |
| `x25519` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 23.637 | 1.4606 |
| `x25519` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 27.436 | 1.2840 |
| `x25519` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 193.742 | 1.3317 |
| `x25519` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 66.600 | 1.2443 |
| `x25519` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 66.600 | 2.9090 |
| `x25519` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 84.407 | 3.0568 |
| `x25519` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 82.869 | 3.6399 |
| `x25519` | all thirteen cells | `nurl.native` | 22.813 | 1.0361 |

## Per benchmark

Wall and CPU in ms; `× fastest`: median wall ÷ the row's lowest median wall; peak
RSS: median over the timed runs; floor: median wall of the same cell built from the
empty program, measured in the same rounds.

### `lcg`

20M-step 64-bit LCG + xorshift. Part 12 (`intel-avx512ifma-vaes-sha-adx`). Output: `-7585129161289236796`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 32.054 | 31.829 | 32.079 | 1.0055 | 31.909 | 1548 | 0.667 |
| `nurl.native.dispatch-off` | ok | 5 | 31.921 | 31.840 | 31.967 | 1.0013 | 31.802 | 1548 | 0.607 |
| `nurl.native.march-native` | ok | 5 | 31.879 | 31.781 | 31.936 | 1.0000 | 31.824 | 1484 | 0.613 |
| `c.native` | ok | 5 | 31.990 | 31.787 | 32.439 | 1.0035 | 31.900 | 1816 | 0.673 |
| `c.native.march-native` | ok | 5 | 32.012 | 31.805 | 32.096 | 1.0042 | 31.835 | 1716 | 0.527 |
| `rust.native` | ok | 5 | 31.995 | 31.983 | 32.383 | 1.0037 | 31.915 | 2112 | 0.745 |
| `rust.native.march-native` | ok | 5 | 32.125 | 31.946 | 32.156 | 1.0077 | 31.953 | 2040 | 0.749 |
| `nurl.wasm.wasmtime` | ok | 5 | 50.103 | 48.832 | 51.350 | 1.5717 | 73.602 | 43072 | 19.650 |
| `nurl.wasm.nwasm` | ok | 5 | 32.708 | 32.592 | 33.334 | 1.0260 | 32.632 | 4088 | 1.043 |
| `c.wasm.wasmtime` | ok | 5 | 49.839 | 49.491 | 50.243 | 1.5634 | 63.271 | 39728 | 4.265 |
| `c.wasm.nwasm` | ok | 5 | 33.539 | 33.185 | 33.771 | 1.0521 | 33.296 | 4492 | 1.330 |
| `rust.wasm.wasmtime` | ok | 5 | 57.298 | 55.157 | 59.954 | 1.7974 | 109.467 | 43156 | 25.288 |
| `rust.wasm.nwasm` | ok | 5 | 34.008 | 33.943 | 34.570 | 1.0668 | 33.908 | 6384 | 1.967 |

### `packet_classifier`

25M unpredictable branches. Part 15 (`amd-avx2-vaes-sha-adx`). Output: `4205972061`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 55.298 | 55.191 | 55.616 | 1.1257 | 55.214 | 1548 | 0.718 |
| `nurl.native.dispatch-off` | ok | 5 | 55.290 | 55.178 | 55.520 | 1.1255 | 55.209 | 1548 | 0.709 |
| `nurl.native.march-native` | ok | 5 | 55.256 | 55.111 | 55.465 | 1.1249 | 55.160 | 1552 | 0.692 |
| `c.native` | ok | 5 | 55.428 | 55.404 | 55.855 | 1.1283 | 55.342 | 1700 | 0.750 |
| `c.native.march-native` | ok | 5 | 55.299 | 55.275 | 55.899 | 1.1257 | 55.226 | 1792 | 0.785 |
| `rust.native` | ok | 5 | 55.510 | 55.377 | 55.789 | 1.1300 | 55.424 | 2112 | 0.920 |
| `rust.native.march-native` | ok | 5 | 55.617 | 55.460 | 55.901 | 1.1322 | 55.449 | 2144 | 0.945 |
| `nurl.wasm.wasmtime` | ok | 5 | 78.027 | 75.725 | 80.187 | 1.5884 | 111.222 | 40796 | 24.955 |
| `nurl.wasm.nwasm` | ok | 5 | 49.123 | 48.803 | 50.027 | 1.0000 | 49.014 | 4064 | 1.256 |
| `c.wasm.wasmtime` | ok | 5 | 77.757 | 77.058 | 79.799 | 1.5829 | 96.432 | 42912 | 6.353 |
| `c.wasm.nwasm` | ok | 5 | 50.993 | 50.361 | 52.112 | 1.0381 | 50.888 | 4544 | 1.884 |
| `rust.wasm.wasmtime` | ok | 5 | 85.087 | 84.893 | 89.567 | 1.7321 | 161.670 | 43812 | 33.329 |
| `rust.wasm.nwasm` | ok | 5 | 51.352 | 51.216 | 52.101 | 1.0454 | 51.218 | 6372 | 3.264 |

### `ring_write`

20M ring-buffer stores. Part 19 (`amd-avx512ifma-vaes-sha-adx`). Output: `8299504528805184357`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 29.637 | 29.262 | 30.428 | 1.0005 | 29.547 | 1548 | 0.721 |
| `nurl.native.dispatch-off` | ok | 5 | 29.621 | 29.352 | 29.788 | 1.0000 | 29.534 | 1552 | 0.721 |
| `nurl.native.march-native` | ok | 5 | 29.801 | 29.303 | 30.562 | 1.0061 | 29.725 | 1552 | 0.688 |
| `c.native` | ok | 5 | 29.803 | 29.450 | 30.204 | 1.0062 | 29.720 | 1804 | 0.774 |
| `c.native.march-native` | ok | 5 | 29.933 | 29.631 | 30.469 | 1.0105 | 29.839 | 1804 | 0.710 |
| `rust.native` | ok | 5 | 30.237 | 29.830 | 30.559 | 1.0208 | 30.129 | 2160 | 0.934 |
| `rust.native.march-native` | ok | 5 | 30.066 | 29.847 | 30.707 | 1.0150 | 29.941 | 2240 | 0.947 |
| `nurl.wasm.wasmtime` | ok | 5 | 56.844 | 56.181 | 58.729 | 1.9190 | 74.890 | 43388 | 18.863 |
| `nurl.wasm.nwasm` | ok | 5 | 32.032 | 31.860 | 32.605 | 1.0814 | 31.788 | 4052 | 1.277 |
| `c.wasm.wasmtime` | ok | 5 | 54.715 | 53.497 | 56.258 | 1.8472 | 66.373 | 43096 | 4.614 |
| `c.wasm.nwasm` | ok | 5 | 32.413 | 31.940 | 33.975 | 1.0943 | 32.265 | 4672 | 1.512 |
| `rust.wasm.wasmtime` | ok | 5 | 57.274 | 56.323 | 58.425 | 1.9336 | 104.184 | 40276 | 21.890 |
| `rust.wasm.nwasm` | ok | 5 | 32.536 | 32.393 | 33.831 | 1.0984 | 32.449 | 6436 | 2.271 |

### `histogram_bins`

20M binned increments. Part 10 (`amd-avx512ifma-vaes-sha-adx`). Output: `1215643728`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 33.987 | 33.865 | 34.046 | 1.0119 | 33.898 | 1552 | 0.615 |
| `nurl.native.dispatch-off` | ok | 5 | 33.936 | 33.839 | 34.036 | 1.0104 | 33.847 | 1552 | 0.653 |
| `nurl.native.march-native` | ok | 5 | 33.586 | 33.498 | 33.686 | 1.0000 | 33.511 | 1552 | 0.607 |
| `c.native` | ok | 5 | 34.011 | 33.945 | 34.130 | 1.0126 | 33.928 | 1700 | 0.634 |
| `c.native.march-native` | ok | 5 | 33.677 | 33.478 | 34.074 | 1.0027 | 33.592 | 1808 | 0.657 |
| `rust.native` | ok | 5 | 34.169 | 34.123 | 34.409 | 1.0173 | 34.076 | 2168 | 0.826 |
| `rust.native.march-native` | ok | 5 | 33.745 | 33.703 | 33.899 | 1.0047 | 33.656 | 2280 | 0.894 |
| `nurl.wasm.wasmtime` | ok | 5 | 67.180 | 66.427 | 67.360 | 2.0002 | 89.402 | 40824 | 20.560 |
| `nurl.wasm.nwasm` | ok | 5 | 36.645 | 36.250 | 36.942 | 1.0911 | 36.515 | 4072 | 1.172 |
| `c.wasm.wasmtime` | ok | 5 | 62.324 | 61.823 | 64.306 | 1.8557 | 76.558 | 42220 | 5.533 |
| `c.wasm.nwasm` | ok | 5 | 37.210 | 36.468 | 38.600 | 1.1079 | 37.041 | 4636 | 1.457 |
| `rust.wasm.wasmtime` | ok | 5 | 70.310 | 68.421 | 73.017 | 2.0934 | 125.820 | 40644 | 25.326 |
| `rust.wasm.nwasm` | ok | 5 | 38.128 | 37.770 | 38.399 | 1.1352 | 37.885 | 6376 | 2.246 |

### `prefix_scan`

1M 16-wide prefix scans. Part 18 (`intel-avx512ifma-vaes-sha-adx`). Output: `492982549`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 22.870 | 22.620 | 23.070 | 2.3613 | 22.784 | 1552 | 0.724 |
| `nurl.native.dispatch-off` | ok | 5 | 22.715 | 22.663 | 23.085 | 2.3452 | 22.626 | 1552 | 0.644 |
| `nurl.native.march-native` | ok | 5 | 22.993 | 22.702 | 23.569 | 2.3740 | 22.914 | 1552 | 0.610 |
| `c.native` | ok | 5 | 22.750 | 22.483 | 22.920 | 2.3489 | 22.644 | 1700 | 0.655 |
| `c.native.march-native` | ok | 5 | 23.415 | 23.190 | 23.644 | 2.4176 | 23.346 | 1804 | 0.643 |
| `rust.native` | ok | 5 | 23.421 | 22.883 | 23.475 | 2.4182 | 23.350 | 2168 | 0.784 |
| `rust.native.march-native` | ok | 5 | 23.142 | 22.814 | 23.461 | 2.3894 | 23.060 | 2128 | 0.781 |
| `nurl.wasm.wasmtime` | ok | 5 | 35.816 | 31.902 | 42.245 | 3.6979 | 68.635 | 43096 | 24.630 |
| `nurl.wasm.nwasm` | ok | 5 | 9.685 | 9.008 | 10.703 | 1.0000 | 9.577 | 3148 | 1.058 |
| `c.wasm.wasmtime` | ok | 5 | 37.751 | 33.580 | 39.687 | 3.8977 | 52.372 | 42980 | 5.729 |
| `c.wasm.nwasm` | ok | 5 | 11.268 | 10.606 | 12.567 | 1.1634 | 11.158 | 4000 | 1.538 |
| `rust.wasm.wasmtime` | ok | 5 | 42.221 | 41.378 | 45.989 | 4.3592 | 116.342 | 39668 | 33.593 |
| `rust.wasm.nwasm` | ok | 5 | 10.978 | 10.805 | 12.128 | 1.1334 | 10.875 | 5252 | 2.253 |

### `binary_search`

5M lower-bound searches. Part 0 (`intel-avx512ifma-vaes-sha-adx`). Output: `805907445`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 20.589 | 20.481 | 21.019 | 1.0067 | 20.530 | 1552 | 0.693 |
| `nurl.native.dispatch-off` | ok | 5 | 20.452 | 20.437 | 20.650 | 1.0000 | 20.387 | 1552 | 0.608 |
| `nurl.native.march-native` | ok | 5 | 25.366 | 24.944 | 25.444 | 1.2403 | 25.314 | 1552 | 0.573 |
| `c.native` | ok | 5 | 21.267 | 20.836 | 21.312 | 1.0399 | 21.074 | 1832 | 0.634 |
| `c.native.march-native` | ok | 5 | 23.136 | 22.754 | 23.470 | 1.1313 | 23.067 | 1840 | 0.558 |
| `rust.native` | ok | 5 | 36.030 | 35.728 | 38.181 | 1.7617 | 35.747 | 2128 | 0.754 |
| `rust.native.march-native` | ok | 5 | 28.437 | 27.786 | 28.663 | 1.3904 | 28.292 | 2132 | 0.681 |
| `nurl.wasm.wasmtime` | ok | 5 | 67.832 | 67.618 | 68.103 | 3.3167 | 88.705 | 41132 | 19.263 |
| `nurl.wasm.nwasm` | ok | 5 | 33.061 | 32.345 | 35.763 | 1.6165 | 32.987 | 4064 | 1.595 |
| `c.wasm.wasmtime` | ok | 5 | 62.420 | 61.551 | 64.740 | 3.0521 | 76.035 | 40724 | 5.128 |
| `c.wasm.nwasm` | ok | 5 | 35.669 | 34.784 | 38.899 | 1.7441 | 35.480 | 4536 | 1.248 |
| `rust.wasm.wasmtime` | ok | 5 | 75.316 | 73.443 | 78.330 | 3.6826 | 126.506 | 43404 | 23.811 |
| `rust.wasm.nwasm` | ok | 5 | 33.962 | 32.848 | 40.657 | 1.6606 | 33.756 | 6392 | 1.904 |

### `sort_window`

2M 8-element bubble sorts. Part 23 (`amd-avx2-vaes-sha-adx`). Output: `2815490238`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 26.413 | 26.254 | 27.671 | 1.0159 | 26.338 | 1552 | 0.720 |
| `nurl.native.dispatch-off` | ok | 5 | 26.307 | 26.299 | 26.949 | 1.0118 | 26.226 | 1552 | 0.725 |
| `nurl.native.march-native` | ok | 5 | 27.002 | 25.698 | 27.268 | 1.0385 | 26.917 | 1552 | 0.694 |
| `c.native` | ok | 5 | 63.581 | 62.916 | 64.680 | 2.4454 | 63.324 | 1696 | 0.737 |
| `c.native.march-native` | ok | 5 | 65.853 | 64.322 | 72.460 | 2.5327 | 65.767 | 1700 | 0.735 |
| `rust.native` | ok | 5 | 26.001 | 25.923 | 26.610 | 1.0000 | 25.927 | 2256 | 0.917 |
| `rust.native.march-native` | ok | 5 | 26.390 | 26.041 | 26.841 | 1.0150 | 26.302 | 2192 | 1.207 |
| `nurl.wasm.wasmtime` | ok | 5 | 56.706 | 54.517 | 59.567 | 2.1809 | 88.916 | 40128 | 25.691 |
| `nurl.wasm.nwasm` | ok | 5 | 32.294 | 31.953 | 33.753 | 1.2420 | 32.197 | 4088 | 1.504 |
| `c.wasm.wasmtime` | ok | 5 | 57.415 | 56.584 | 61.821 | 2.2082 | 74.207 | 39852 | 6.635 |
| `c.wasm.nwasm` | ok | 5 | 37.084 | 32.657 | 37.212 | 1.4263 | 36.990 | 4624 | 1.918 |
| `rust.wasm.wasmtime` | ok | 5 | 69.407 | 65.579 | 72.735 | 2.6694 | 145.641 | 42944 | 33.840 |
| `rust.wasm.nwasm` | ok | 5 | 33.863 | 33.219 | 37.403 | 1.3024 | 33.762 | 6304 | 3.734 |

### `bloom_filter`

4M Bloom-filter queries. Part 2 (`intel-avx512ifma-vaes-sha-adx`). Output: `2351703`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 11.974 | 11.904 | 12.594 | 1.0711 | 11.909 | 1552 | 0.570 |
| `nurl.native.dispatch-off` | ok | 5 | 11.884 | 11.857 | 12.048 | 1.0631 | 11.815 | 1552 | 0.575 |
| `nurl.native.march-native` | ok | 5 | 14.118 | 14.045 | 15.635 | 1.2629 | 14.042 | 1552 | 0.544 |
| `c.native` | ok | 5 | 12.299 | 11.917 | 12.715 | 1.1002 | 12.026 | 1800 | 0.727 |
| `c.native.march-native` | ok | 5 | 13.641 | 13.134 | 14.539 | 1.2202 | 13.309 | 1696 | 0.684 |
| `rust.native` | ok | 5 | 12.056 | 12.012 | 12.323 | 1.0784 | 11.986 | 2124 | 0.717 |
| `rust.native.march-native` | ok | 5 | 11.985 | 11.663 | 12.267 | 1.0721 | 11.895 | 2040 | 0.725 |
| `nurl.wasm.wasmtime` | ok | 5 | 38.232 | 34.522 | 40.988 | 3.4199 | 61.017 | 41972 | 20.040 |
| `nurl.wasm.nwasm` | ok | 5 | 11.179 | 10.578 | 15.672 | 1.0000 | 11.088 | 3128 | 1.135 |
| `c.wasm.wasmtime` | ok | 5 | 32.602 | 31.630 | 38.419 | 2.9163 | 46.422 | 39328 | 4.938 |
| `c.wasm.nwasm` | ok | 5 | 14.245 | 11.714 | 18.408 | 1.2742 | 14.137 | 3968 | 1.365 |
| `rust.wasm.wasmtime` | ok | 5 | 39.833 | 37.150 | 43.923 | 3.5632 | 95.571 | 39604 | 27.856 |
| `rust.wasm.nwasm` | ok | 5 | 12.978 | 12.517 | 17.413 | 1.1609 | 12.899 | 5296 | 2.062 |

### `hash_join`

5M hash-table probes. Part 9 (`amd-avx512ifma-vaes-sha-adx`). Output: `6152419568754618368`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 20.123 | 20.087 | 20.405 | 1.0011 | 20.056 | 1556 | 0.615 |
| `nurl.native.dispatch-off` | ok | 5 | 20.102 | 20.027 | 20.216 | 1.0000 | 20.036 | 1556 | 0.587 |
| `nurl.native.march-native` | ok | 5 | 24.165 | 24.055 | 25.195 | 1.2022 | 24.086 | 1552 | 0.592 |
| `c.native` | ok | 5 | 24.190 | 23.245 | 24.950 | 1.2034 | 23.966 | 1820 | 0.626 |
| `c.native.march-native` | ok | 5 | 23.891 | 23.521 | 24.973 | 1.1885 | 23.825 | 1692 | 0.631 |
| `rust.native` | ok | 5 | 23.845 | 23.675 | 24.111 | 1.1862 | 23.760 | 2164 | 0.801 |
| `rust.native.march-native` | ok | 5 | 23.773 | 23.724 | 24.256 | 1.1826 | 23.678 | 2136 | 0.837 |
| `nurl.wasm.wasmtime` | ok | 5 | 59.734 | 58.437 | 72.934 | 2.9716 | 84.723 | 40584 | 20.194 |
| `nurl.wasm.nwasm` | ok | 5 | 37.320 | 31.245 | 41.010 | 1.8566 | 37.196 | 4516 | 1.141 |
| `c.wasm.wasmtime` | ok | 5 | 57.337 | 54.253 | 61.728 | 2.8524 | 70.577 | 43896 | 5.158 |
| `c.wasm.nwasm` | ok | 5 | 34.114 | 33.331 | 39.212 | 1.6971 | 34.008 | 4936 | 1.429 |
| `rust.wasm.wasmtime` | ok | 5 | 63.816 | 61.738 | 70.085 | 3.1747 | 123.688 | 40856 | 26.483 |
| `rust.wasm.nwasm` | ok | 5 | 34.956 | 34.355 | 36.221 | 1.7390 | 34.862 | 6780 | 2.251 |

### `sieve`

Sieve of Eratosthenes to 10M. Part 22 (`amd-avx512ifma-vaes-sha-adx`). Output: `664579`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 12.690 | 12.161 | 22.740 | 1.1261 | 12.620 | 11292 | 0.965 |
| `nurl.native.dispatch-off` | ok | 5 | 12.241 | 12.157 | 13.165 | 1.0862 | 12.189 | 11296 | 0.638 |
| `nurl.native.march-native` | ok | 5 | 11.269 | 9.902 | 11.550 | 1.0000 | 11.213 | 11296 | 0.613 |
| `c.native` | ok | 5 | 15.210 | 14.237 | 15.889 | 1.3497 | 15.121 | 11524 | 0.668 |
| `c.native.march-native` | ok | 5 | 12.458 | 12.022 | 13.689 | 1.1054 | 12.388 | 11520 | 0.712 |
| `rust.native` | ok | 5 | 14.494 | 14.117 | 14.640 | 1.2861 | 14.355 | 11872 | 0.967 |
| `rust.native.march-native` | ok | 5 | 12.525 | 12.197 | 24.080 | 1.1114 | 12.457 | 11784 | 0.836 |
| `nurl.wasm.wasmtime` | ok | 5 | 36.483 | 34.527 | 43.655 | 3.2373 | 52.759 | 53084 | 16.776 |
| `nurl.wasm.nwasm` | ok | 5 | 18.981 | 16.729 | 20.175 | 1.6843 | 18.796 | 13368 | 1.209 |
| `c.wasm.wasmtime` | ok | 5 | 41.582 | 34.431 | 51.451 | 3.6898 | 51.602 | 49364 | 5.200 |
| `c.wasm.nwasm` | ok | 5 | 19.712 | 19.475 | 26.914 | 1.7491 | 19.634 | 13752 | 1.823 |
| `rust.wasm.wasmtime` | ok | 5 | 40.185 | 38.926 | 45.845 | 3.5658 | 79.113 | 49212 | 20.665 |
| `rust.wasm.nwasm` | ok | 5 | 22.267 | 20.211 | 24.535 | 1.9759 | 21.947 | 16064 | 2.158 |

### `fib`

Recursive fib(35). Part 8 (`amd-avx512ifma-vaes-sha-adx`). Output: `9227465`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 18.727 | 18.268 | 19.271 | 1.0396 | 18.596 | 1548 | 0.657 |
| `nurl.native.dispatch-off` | ok | 5 | 18.013 | 17.787 | 20.141 | 1.0000 | 17.952 | 1544 | 0.543 |
| `nurl.native.march-native` | ok | 5 | 18.830 | 18.344 | 19.297 | 1.0453 | 18.762 | 1548 | 0.556 |
| `c.native` | ok | 5 | 19.686 | 18.847 | 20.272 | 1.0928 | 19.614 | 1696 | 0.658 |
| `c.native.march-native` | ok | 5 | 19.218 | 18.861 | 20.107 | 1.0668 | 19.157 | 1700 | 0.682 |
| `rust.native` | ok | 5 | 18.769 | 18.204 | 20.037 | 1.0419 | 18.706 | 2160 | 0.816 |
| `rust.native.march-native` | ok | 5 | 18.611 | 18.158 | 18.661 | 1.0332 | 18.528 | 2128 | 0.960 |
| `nurl.wasm.wasmtime` | ok | 5 | 45.159 | 42.230 | 50.977 | 2.5070 | 62.207 | 42332 | 18.914 |
| `nurl.wasm.nwasm` | ok | 5 | 25.797 | 21.978 | 30.762 | 1.4321 | 25.714 | 3856 | 1.098 |
| `c.wasm.wasmtime` | ok | 5 | 43.066 | 42.225 | 56.263 | 2.3907 | 54.492 | 40072 | 4.550 |
| `c.wasm.nwasm` | ok | 5 | 22.226 | 21.742 | 29.202 | 1.2339 | 22.149 | 4508 | 1.389 |
| `rust.wasm.wasmtime` | ok | 5 | 44.920 | 44.744 | 51.364 | 2.4937 | 88.181 | 40700 | 19.522 |
| `rust.wasm.nwasm` | ok | 5 | 23.302 | 21.992 | 28.569 | 1.2936 | 23.216 | 6348 | 2.176 |

### `collatz`

Longest Collatz chain below 100k. Part 5 (`amd-avx512ifma-vaes-sha-adx`). Output: `350`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 10.010 | 9.881 | 11.472 | 1.0067 | 9.930 | 1548 | 0.653 |
| `nurl.native.dispatch-off` | ok | 5 | 9.943 | 9.870 | 10.521 | 1.0000 | 9.867 | 1548 | 0.631 |
| `nurl.native.march-native` | ok | 5 | 10.134 | 9.930 | 10.827 | 1.0192 | 10.015 | 1552 | 0.591 |
| `c.native` | ok | 5 | 10.278 | 9.972 | 10.578 | 1.0338 | 10.206 | 1696 | 0.637 |
| `c.native.march-native` | ok | 5 | 10.324 | 9.932 | 10.910 | 1.0383 | 10.228 | 1696 | 0.679 |
| `rust.native` | ok | 5 | 10.220 | 10.127 | 10.770 | 1.0279 | 10.146 | 2040 | 0.853 |
| `rust.native.march-native` | ok | 5 | 10.328 | 10.068 | 10.662 | 1.0388 | 10.224 | 2120 | 0.810 |
| `nurl.wasm.wasmtime` | ok | 5 | 36.887 | 35.745 | 37.523 | 3.7099 | 62.481 | 42892 | 20.721 |
| `nurl.wasm.nwasm` | ok | 5 | 11.199 | 10.888 | 12.991 | 1.1264 | 11.081 | 3136 | 1.156 |
| `c.wasm.wasmtime` | ok | 5 | 36.488 | 36.181 | 37.734 | 3.6698 | 49.891 | 39836 | 5.705 |
| `c.wasm.nwasm` | ok | 5 | 12.692 | 11.713 | 13.978 | 1.2765 | 12.573 | 3960 | 1.390 |
| `rust.wasm.wasmtime` | ok | 5 | 44.127 | 41.951 | 46.031 | 4.4381 | 99.687 | 39416 | 26.216 |
| `rust.wasm.nwasm` | ok | 5 | 13.636 | 12.650 | 15.176 | 1.3714 | 13.504 | 5248 | 2.608 |

### `matmul`

256x256 integer matrix product. Part 13 (`intel-avx512ifma-vaes-sha-adx`). Output: `393199`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 20.312 | 20.203 | 21.067 | 1.0000 | 20.233 | 2960 | 0.654 |
| `nurl.native.dispatch-off` | ok | 5 | 20.679 | 20.354 | 20.918 | 1.0180 | 20.604 | 2956 | 0.640 |
| `nurl.native.march-native` | ok | 5 | 21.030 | 20.508 | 21.413 | 1.0353 | 20.962 | 2960 | 0.649 |
| `c.native` | ok | 5 | 20.955 | 20.752 | 21.348 | 1.0316 | 20.675 | 3364 | 0.702 |
| `c.native.march-native` | ok | 5 | 21.148 | 20.615 | 21.408 | 1.0411 | 21.005 | 3364 | 0.629 |
| `rust.native` | ok | 5 | 20.994 | 20.568 | 21.174 | 1.0335 | 20.884 | 3688 | 0.795 |
| `rust.native.march-native` | ok | 5 | 20.978 | 20.758 | 21.716 | 1.0328 | 20.889 | 3632 | 0.775 |
| `nurl.wasm.wasmtime` | ok | 5 | 48.212 | 46.369 | 50.706 | 2.3735 | 76.112 | 41504 | 24.808 |
| `nurl.wasm.nwasm` | ok | 5 | 23.495 | 20.434 | 24.459 | 1.1567 | 23.025 | 4512 | 1.150 |
| `c.wasm.wasmtime` | ok | 5 | 44.828 | 43.696 | 47.260 | 2.2070 | 61.772 | 43128 | 6.825 |
| `c.wasm.nwasm` | ok | 5 | 22.676 | 21.479 | 27.085 | 1.1164 | 22.582 | 5520 | 1.418 |
| `rust.wasm.wasmtime` | ok | 5 | 55.536 | 52.988 | 56.596 | 2.7341 | 128.938 | 44460 | 34.330 |
| `rust.wasm.nwasm` | ok | 5 | 25.323 | 22.048 | 26.644 | 1.2467 | 25.241 | 7860 | 2.747 |

### `json_parse`

20 parses of a 64 KB document. Part 11 (`amd-avx512ifma-vaes-sha-adx`). Output: `20`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 4.938 | 4.767 | 6.826 | 1.0257 | 4.831 | 2348 | 0.856 |
| `nurl.native.dispatch-off` | ok | 5 | 4.814 | 3.979 | 5.008 | 1.0000 | 4.689 | 2348 | 0.784 |
| `nurl.native.march-native` | ok | 5 | 4.913 | 4.319 | 6.076 | 1.0205 | 4.838 | 2352 | 0.805 |
| `c.native` | ok | 5 | 13.372 | 12.391 | 14.135 | 2.7776 | 13.249 | 2208 | 0.870 |
| `c.native.march-native` | ok | 5 | 11.937 | 11.433 | 12.989 | 2.4797 | 11.818 | 2208 | 1.044 |
| `rust.native` | ok | 5 | 17.425 | 17.209 | 20.598 | 3.6196 | 17.310 | 2816 | 1.174 |
| `rust.native.march-native` | ok | 5 | 18.502 | 17.391 | 20.465 | 3.8433 | 18.376 | 2768 | 1.115 |
| `nurl.wasm.wasmtime` | ok | 5 | 52.653 | 49.768 | 62.196 | 10.9372 | 129.270 | 46144 | 27.482 |
| `nurl.wasm.nwasm` | ok | 5 | 16.830 | 15.924 | 23.461 | 3.4959 | 16.674 | 4896 | 1.449 |
| `c.wasm.wasmtime` | ok | 5 | 39.989 | 36.861 | 41.991 | 8.3067 | 81.698 | 44408 | 5.981 |
| `c.wasm.nwasm` | ok | 5 | 14.008 | 10.075 | 15.510 | 2.9098 | 13.676 | 5080 | 1.978 |
| `rust.wasm.wasmtime` | ok | 5 | 62.539 | 61.737 | 68.105 | 12.9907 | 177.018 | 40704 | 36.017 |
| `rust.wasm.nwasm` | ok | 5 | 24.896 | 20.680 | 28.613 | 5.1715 | 23.749 | 7528 | 3.400 |

### `nbody`

500k n-body integration steps. Part 14 (`amd-avx2-vaes-sha-adx`). Output: `4595260366167553674`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 39.969 | 39.824 | 40.407 | 1.0525 | 39.871 | 1552 | 0.712 |
| `nurl.native.dispatch-off` | ok | 5 | 39.856 | 39.777 | 40.615 | 1.0495 | 39.785 | 1552 | 0.705 |
| `nurl.native.march-native` | ok | 5 | 43.130 | 42.990 | 43.647 | 1.1357 | 43.044 | 1552 | 0.699 |
| `c.native` | ok | 5 | 45.360 | 45.012 | 46.040 | 1.1944 | 45.254 | 1816 | 0.738 |
| `c.native.march-native` | ok | 5 | 43.035 | 42.987 | 44.186 | 1.1332 | 42.948 | 1816 | 0.755 |
| `rust.native` | ok | 5 | 38.026 | 37.983 | 39.072 | 1.0013 | 37.942 | 2156 | 0.943 |
| `rust.native.march-native` | ok | 5 | 37.977 | 37.959 | 38.618 | 1.0000 | 37.895 | 2116 | 1.016 |
| `nurl.wasm.wasmtime` | ok | 5 | 78.945 | 75.785 | 93.110 | 2.0788 | 108.540 | 40820 | 25.669 |
| `nurl.wasm.nwasm` | ok | 5 | 53.927 | 46.876 | 56.247 | 1.4200 | 53.808 | 4196 | 1.293 |
| `c.wasm.wasmtime` | ok | 5 | 76.105 | 66.297 | 81.527 | 2.0040 | 95.078 | 43820 | 7.047 |
| `c.wasm.nwasm` | ok | 5 | 43.610 | 42.414 | 51.620 | 1.1483 | 43.359 | 4704 | 1.980 |
| `rust.wasm.wasmtime` | ok | 5 | 79.380 | 74.576 | 90.970 | 2.0902 | 156.463 | 40396 | 33.708 |
| `rust.wasm.nwasm` | ok | 5 | 45.393 | 44.338 | 47.182 | 1.1953 | 45.293 | 6520 | 3.298 |

### `safe_record_array`

10M by-value record updates in a Vec. Part 20 (`amd-avx2-vaes-sha-adx`). Output: `7272179836431339923`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 54.767 | 54.713 | 56.682 | 1.0583 | 54.673 | 1692 | 0.717 |
| `nurl.native.dispatch-off` | ok | 5 | 54.847 | 54.625 | 56.119 | 1.0598 | 54.752 | 1692 | 0.732 |
| `nurl.native.march-native` | ok | 5 | 51.751 | 51.636 | 53.403 | 1.0000 | 51.651 | 1692 | 0.717 |
| `c.native` | ok | 5 | 54.159 | 53.693 | 56.141 | 1.0465 | 54.024 | 1936 | 0.760 |
| `c.native.march-native` | ok | 5 | 53.765 | 53.334 | 55.946 | 1.0389 | 53.687 | 1920 | 0.757 |
| `rust.native` | ok | 5 | 65.271 | 65.084 | 65.886 | 1.2613 | 65.114 | 2172 | 1.001 |
| `rust.native.march-native` | ok | 5 | 66.539 | 66.374 | 67.458 | 1.2858 | 66.443 | 2172 | 0.962 |
| `nurl.wasm.wasmtime` | ok | 5 | 98.216 | 96.184 | 103.168 | 1.8979 | 128.057 | 41220 | 27.424 |
| `nurl.wasm.nwasm` | ok | 5 | 68.199 | 67.687 | 81.345 | 1.3178 | 68.066 | 4324 | 1.341 |
| `c.wasm.wasmtime` | ok | 5 | 101.319 | 97.854 | 114.579 | 1.9578 | 120.826 | 40912 | 6.512 |
| `c.wasm.nwasm` | ok | 5 | 71.009 | 70.355 | 79.760 | 1.3721 | 70.903 | 4808 | 1.989 |
| `rust.wasm.wasmtime` | ok | 5 | 106.506 | 102.740 | 113.678 | 2.0581 | 186.196 | 41324 | 31.780 |
| `rust.wasm.nwasm` | ok | 5 | 71.868 | 71.375 | 76.414 | 1.3887 | 71.763 | 6484 | 3.391 |

### `payload_state_machine`

10M events through an enum/result state machine. Part 16 (`amd-avx512ifma-vaes-sha-adx`). Output: `7410019181044824385`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 61.374 | 61.067 | 61.786 | 1.0149 | 61.258 | 1560 | 0.627 |
| `nurl.native.dispatch-off` | ok | 5 | 61.558 | 61.256 | 62.213 | 1.0179 | 61.460 | 1560 | 0.671 |
| `nurl.native.march-native` | ok | 5 | 60.474 | 60.351 | 61.237 | 1.0000 | 60.337 | 1560 | 0.624 |
| `c.native` | ok | 5 | 62.121 | 62.064 | 62.839 | 1.0272 | 62.008 | 1692 | 0.647 |
| `c.native.march-native` | ok | 5 | 61.569 | 61.416 | 62.383 | 1.0181 | 61.469 | 1792 | 0.668 |
| `rust.native` | ok | 5 | 63.702 | 63.634 | 64.057 | 1.0534 | 63.580 | 2244 | 0.817 |
| `rust.native.march-native` | ok | 5 | 63.964 | 63.782 | 64.074 | 1.0577 | 63.867 | 2264 | 0.822 |
| `nurl.wasm.wasmtime` | ok | 5 | 117.358 | 115.556 | 121.484 | 1.9406 | 144.071 | 44264 | 20.936 |
| `nurl.wasm.nwasm` | ok | 5 | 83.889 | 83.430 | 86.891 | 1.3872 | 83.780 | 4312 | 1.170 |
| `c.wasm.wasmtime` | ok | 5 | 113.287 | 111.932 | 114.779 | 1.8733 | 127.043 | 40200 | 5.640 |
| `c.wasm.nwasm` | ok | 5 | 83.504 | 83.230 | 87.235 | 1.3808 | 83.384 | 4616 | 1.571 |
| `rust.wasm.wasmtime` | ok | 5 | 118.934 | 117.157 | 120.337 | 1.9667 | 176.404 | 40920 | 25.629 |
| `rust.wasm.nwasm` | ok | 5 | 87.726 | 86.331 | 88.982 | 1.4506 | 87.619 | 6996 | 2.341 |

### `captured_closure_queue`

10M calls through a queue of 16 closures. Part 3 (`amd-avx2-vaes-sha-adx`). Output: `1139091110298229923`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 88.929 | 88.874 | 89.743 | 1.1212 | 88.840 | 1568 | 0.726 |
| `nurl.native.dispatch-off` | ok | 5 | 88.910 | 88.818 | 89.948 | 1.1209 | 88.826 | 1568 | 0.739 |
| `nurl.native.march-native` | ok | 5 | 88.868 | 88.674 | 90.932 | 1.1204 | 88.792 | 1568 | 0.694 |
| `c.native` | ok | 5 | 84.864 | 84.600 | 85.296 | 1.0699 | 84.792 | 1700 | 0.756 |
| `c.native.march-native` | ok | 5 | 79.317 | 78.932 | 81.745 | 1.0000 | 79.224 | 1704 | 0.758 |
| `rust.native` | ok | 5 | 94.685 | 94.425 | 95.780 | 1.1937 | 94.475 | 2232 | 0.952 |
| `rust.native.march-native` | ok | 5 | 94.638 | 94.356 | 95.361 | 1.1932 | 94.539 | 2256 | 0.959 |
| `nurl.wasm.wasmtime` | ok | 5 | 184.979 | 182.697 | 189.004 | 2.3321 | 231.851 | 42456 | 24.299 |
| `nurl.wasm.nwasm` | ok | 5 | 117.324 | 116.606 | 122.233 | 1.4792 | 116.925 | 4280 | 1.291 |
| `c.wasm.wasmtime` | ok | 5 | 172.010 | 169.960 | 172.650 | 2.1686 | 198.287 | 41400 | 5.252 |
| `c.wasm.nwasm` | ok | 5 | 114.262 | 113.218 | 116.952 | 1.4406 | 114.146 | 4776 | 1.990 |
| `rust.wasm.wasmtime` | ok | 5 | 191.598 | 187.131 | 193.293 | 2.4156 | 271.615 | 44016 | 31.162 |
| `rust.wasm.nwasm` | ok | 5 | 131.327 | 129.757 | 132.511 | 1.6557 | 131.219 | 7032 | 3.334 |

### `dynamic_method_mix`

10M two-method calls on 64 trait objects. Part 7 (`amd-avx512ifma-vaes-sha-adx`). Output: `1376727108579200197`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 100.082 | 99.620 | 101.364 | 1.0294 | 99.988 | 1568 | 0.606 |
| `nurl.native.dispatch-off` | ok | 5 | 99.739 | 99.559 | 99.855 | 1.0259 | 99.630 | 1568 | 0.595 |
| `nurl.native.march-native` | ok | 5 | 98.350 | 97.897 | 98.986 | 1.0116 | 98.245 | 1568 | 0.601 |
| `c.native` | ok | 5 | 106.909 | 106.648 | 108.814 | 1.0996 | 106.752 | 1808 | 0.637 |
| `c.native.march-native` | ok | 5 | 97.224 | 97.192 | 98.098 | 1.0000 | 97.104 | 1836 | 0.652 |
| `rust.native` | ok | 5 | 100.186 | 99.912 | 100.576 | 1.0305 | 100.074 | 2252 | 0.802 |
| `rust.native.march-native` | ok | 5 | 103.101 | 102.601 | 105.533 | 1.0604 | 102.979 | 2172 | 0.843 |
| `nurl.wasm.wasmtime` | ok | 5 | 198.658 | 197.529 | 201.445 | 2.0433 | 235.994 | 42444 | 20.115 |
| `nurl.wasm.nwasm` | ok | 5 | 136.809 | 134.016 | 137.073 | 1.4071 | 136.399 | 4296 | 1.111 |
| `c.wasm.wasmtime` | ok | 5 | 181.159 | 179.476 | 182.641 | 1.8633 | 200.426 | 41044 | 4.480 |
| `c.wasm.nwasm` | ok | 5 | 141.578 | 140.486 | 142.416 | 1.4562 | 140.862 | 4812 | 1.460 |
| `rust.wasm.wasmtime` | ok | 5 | 195.978 | 193.978 | 200.976 | 2.0157 | 255.862 | 40448 | 24.285 |
| `rust.wasm.nwasm` | ok | 5 | 149.461 | 149.001 | 159.375 | 1.5373 | 149.340 | 6980 | 2.267 |

### `csv_table_pipeline`

4 parses + scans of a 100k-row RFC 4180 table. Part 6 (`amd-avx2-vaes-sha-adx`). Output: `4173891341820504351`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 71.208 | 70.981 | 72.874 | 1.0182 | 71.106 | 23384 | 0.710 |
| `nurl.native.dispatch-off` | ok | 5 | 71.183 | 70.519 | 72.015 | 1.0179 | 71.112 | 23176 | 0.782 |
| `nurl.native.march-native` | ok | 5 | 69.932 | 68.878 | 72.111 | 1.0000 | 69.842 | 23212 | 0.730 |
| `c.native` | ok | 5 | 99.456 | 97.950 | 100.225 | 1.4222 | 99.316 | 24816 | 0.749 |
| `c.native.march-native` | ok | 5 | 94.326 | 93.626 | 97.939 | 1.3488 | 94.241 | 24820 | 0.747 |
| `rust.native` | ok | 5 | 83.266 | 82.530 | 84.457 | 1.1907 | 83.168 | 26504 | 0.945 |
| `rust.native.march-native` | ok | 5 | 83.124 | 82.589 | 83.507 | 1.1886 | 83.014 | 26496 | 0.995 |
| `nurl.wasm.wasmtime` | ok | 5 | 146.733 | 143.324 | 153.703 | 2.0982 | 232.120 | 69760 | 25.282 |
| `nurl.wasm.nwasm` | ok | 5 | 95.754 | 93.926 | 99.809 | 1.3692 | 95.632 | 26836 | 1.438 |
| `c.wasm.wasmtime` | ok | 5 | 186.718 | 185.278 | 194.675 | 2.6700 | 219.820 | 83224 | 7.086 |
| `c.wasm.nwasm` | ok | 5 | 120.152 | 117.938 | 128.420 | 1.7181 | 120.031 | 42256 | 1.961 |
| `rust.wasm.wasmtime` | ok | 5 | 183.924 | 178.699 | 187.346 | 2.6300 | 271.753 | 77316 | 32.780 |
| `rust.wasm.nwasm` | ok | 5 | 131.939 | 129.705 | 139.715 | 1.8867 | 131.809 | 42440 | 3.309 |

### `chacha20`

ChaCha20 over 16 MiB (RFC 8439). Part 4 (`amd-avx512ifma-vaes-sha-adx`). Output: `3720502699256473595`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 3.908 | 3.870 | 3.926 | 1.0095 | 3.842 | 1708 | 0.593 |
| `nurl.native.dispatch-off` | ok | 5 | 11.580 | 11.503 | 11.885 | 2.9908 | 11.504 | 1708 | 0.608 |
| `nurl.native.march-native` | ok | 5 | 3.872 | 3.865 | 4.153 | 1.0000 | 3.817 | 1700 | 0.589 |
| `c.native` | ok | 5 | 32.003 | 31.728 | 32.905 | 8.2657 | 31.937 | 1824 | 0.623 |
| `c.native.march-native` | ok | 5 | 25.859 | 25.804 | 26.344 | 6.6789 | 25.788 | 1928 | 0.628 |
| `rust.native` | ok | 5 | 34.814 | 34.770 | 34.976 | 8.9916 | 34.740 | 2284 | 0.788 |
| `rust.native.march-native` | ok | 5 | 28.141 | 28.095 | 28.478 | 7.2682 | 28.058 | 2172 | 0.997 |
| `nurl.wasm.wasmtime` | ok | 5 | 61.292 | 59.642 | 66.973 | 15.8304 | 99.375 | 44004 | 20.253 |
| `nurl.wasm.nwasm` | ok | 5 | 34.046 | 32.874 | 38.930 | 8.7934 | 33.417 | 5056 | 1.265 |
| `c.wasm.wasmtime` | ok | 5 | 62.224 | 61.183 | 74.830 | 16.0709 | 76.467 | 42468 | 5.271 |
| `c.wasm.nwasm` | ok | 5 | 40.522 | 37.826 | 47.253 | 10.4659 | 40.429 | 4736 | 1.432 |
| `rust.wasm.wasmtime` | ok | 5 | 65.401 | 64.530 | 78.361 | 16.8917 | 125.382 | 40732 | 25.272 |
| `rust.wasm.nwasm` | ok | 5 | 43.394 | 40.349 | 45.231 | 11.2076 | 43.321 | 6496 | 2.264 |

### `poly1305`

Poly1305 MACs over 64 MiB (RFC 8439). Part 17 (`amd-avx2-vaes-sha-adx`). Output: `2498856793803813402`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 11.182 | 10.821 | 11.735 | 1.0000 | 11.113 | 1572 | 0.717 |
| `nurl.native.dispatch-off` | ok | 5 | 21.342 | 21.133 | 21.722 | 1.9085 | 21.277 | 1572 | 0.717 |
| `nurl.native.march-native` | ok | 5 | 21.581 | 21.513 | 22.457 | 1.9299 | 21.497 | 1700 | 0.691 |
| `c.native` | ok | 5 | 20.304 | 20.222 | 21.071 | 1.8157 | 20.228 | 1952 | 0.733 |
| `c.native.march-native` | ok | 5 | 20.432 | 20.288 | 21.560 | 1.8271 | 20.369 | 1920 | 0.742 |
| `rust.native` | ok | 5 | 20.450 | 20.293 | 21.312 | 1.8288 | 20.373 | 2148 | 0.945 |
| `rust.native.march-native` | ok | 5 | 20.299 | 20.257 | 20.440 | 1.8153 | 20.213 | 2256 | 0.981 |
| `nurl.wasm.wasmtime` | ok | 5 | 150.162 | 144.686 | 155.205 | 13.4284 | 183.853 | 41364 | 26.218 |
| `nurl.wasm.nwasm` | ok | 5 | 41.037 | 40.578 | 47.008 | 3.6697 | 40.947 | 4504 | 1.277 |
| `c.wasm.wasmtime` | ok | 5 | 144.731 | 142.067 | 157.278 | 12.9427 | 163.925 | 40524 | 5.618 |
| `c.wasm.nwasm` | ok | 5 | 37.818 | 35.217 | 41.626 | 3.3819 | 37.593 | 4788 | 1.945 |
| `rust.wasm.wasmtime` | ok | 5 | 178.910 | 174.528 | 188.568 | 15.9992 | 255.418 | 40420 | 31.230 |
| `rust.wasm.nwasm` | ok | 5 | 41.948 | 40.016 | 43.330 | 3.7512 | 41.275 | 6488 | 3.353 |

### `blake2b`

BLAKE2b-512 over 32 MiB (RFC 7693). Part 1 (`amd-avx2-vaes-sha-adx`). Output: `8590291023788228918`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 36.261 | 36.169 | 36.387 | 1.0000 | 36.152 | 1580 | 0.704 |
| `nurl.native.dispatch-off` | ok | 5 | 38.037 | 37.955 | 38.263 | 1.0490 | 37.965 | 1708 | 0.701 |
| `nurl.native.march-native` | ok | 5 | 37.327 | 37.263 | 37.598 | 1.0294 | 37.228 | 1708 | 0.681 |
| `c.native` | ok | 5 | 65.322 | 64.955 | 68.907 | 1.8014 | 65.246 | 1832 | 0.766 |
| `c.native.march-native` | ok | 5 | 60.162 | 58.613 | 62.359 | 1.6591 | 60.053 | 1940 | 0.754 |
| `rust.native` | ok | 5 | 69.114 | 68.037 | 70.093 | 1.9060 | 69.029 | 2196 | 0.910 |
| `rust.native.march-native` | ok | 5 | 66.653 | 66.413 | 68.984 | 1.8381 | 66.577 | 2268 | 0.930 |
| `nurl.wasm.wasmtime` | ok | 5 | 92.058 | 89.138 | 105.116 | 2.5387 | 141.866 | 45528 | 26.088 |
| `nurl.wasm.nwasm` | ok | 5 | 51.436 | 49.908 | 57.553 | 1.4185 | 51.303 | 4920 | 1.297 |
| `c.wasm.wasmtime` | ok | 5 | 111.688 | 103.204 | 118.087 | 3.0801 | 135.889 | 43660 | 5.534 |
| `c.wasm.nwasm` | ok | 5 | 72.959 | 71.783 | 89.312 | 2.0120 | 72.851 | 4784 | 1.932 |
| `rust.wasm.wasmtime` | ok | 5 | 129.751 | 126.430 | 132.409 | 3.5782 | 206.727 | 43420 | 32.461 |
| `rust.wasm.nwasm` | ok | 5 | 82.389 | 82.165 | 84.568 | 2.2721 | 82.296 | 6184 | 3.147 |

### `sha512`

SHA-512 over 16 MiB (FIPS 180-4). Part 21 (`amd-avx512ifma-vaes-sha-adx`). Output: `7091519178481951668`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 16.664 | 16.597 | 17.235 | 1.0000 | 16.613 | 1652 | 0.555 |
| `nurl.native.dispatch-off` | ok | 5 | 23.666 | 23.609 | 24.100 | 1.4202 | 23.616 | 1652 | 0.564 |
| `nurl.native.march-native` | ok | 5 | 19.315 | 19.197 | 19.641 | 1.1591 | 19.248 | 1712 | 0.517 |
| `c.native` | ok | 5 | 31.569 | 31.210 | 31.801 | 1.8944 | 31.515 | 1888 | 0.575 |
| `c.native.march-native` | ok | 5 | 26.491 | 26.369 | 27.089 | 1.5897 | 26.390 | 1828 | 0.564 |
| `rust.native` | ok | 5 | 30.623 | 30.511 | 31.278 | 1.8377 | 30.565 | 2220 | 0.733 |
| `rust.native.march-native` | ok | 5 | 24.698 | 24.645 | 24.914 | 1.4821 | 24.631 | 2148 | 0.787 |
| `nurl.wasm.wasmtime` | ok | 5 | 51.118 | 49.069 | 60.182 | 3.0676 | 72.494 | 44612 | 16.933 |
| `nurl.wasm.nwasm` | ok | 5 | 32.486 | 28.636 | 35.347 | 1.9495 | 32.428 | 4308 | 0.933 |
| `c.wasm.wasmtime` | ok | 5 | 54.718 | 52.489 | 55.030 | 3.2836 | 65.243 | 42204 | 4.049 |
| `c.wasm.nwasm` | ok | 5 | 38.245 | 37.334 | 41.989 | 2.2951 | 38.164 | 4652 | 1.220 |
| `rust.wasm.wasmtime` | ok | 5 | 57.528 | 55.261 | 63.594 | 3.4522 | 98.215 | 43556 | 19.713 |
| `rust.wasm.nwasm` | ok | 5 | 38.504 | 35.466 | 40.023 | 2.3106 | 38.437 | 6044 | 1.897 |

### `x25519`

1000 chained X25519 scalar mults (RFC 7748). Part 24 (`intel-avx512ifma-vaes-sha-adx`). Output: `6127485567278337128`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 22.813 | 22.571 | 23.097 | 1.0000 | 22.688 | 1580 | 0.579 |
| `nurl.native.dispatch-off` | ok | 5 | 27.436 | 27.271 | 27.654 | 1.2026 | 27.371 | 1580 | 0.541 |
| `nurl.native.march-native` | ok | 5 | 23.637 | 23.389 | 23.666 | 1.0361 | 23.453 | 1580 | 0.577 |
| `c.native` | ok | 5 | 36.741 | 36.468 | 38.029 | 1.6105 | 36.671 | 1856 | 0.599 |
| `c.native.march-native` | ok | 5 | 35.837 | 35.645 | 37.379 | 1.5708 | 35.772 | 1836 | 0.667 |
| `rust.native` | ok | 5 | 35.228 | 35.064 | 35.298 | 1.5442 | 35.037 | 2076 | 0.689 |
| `rust.native.march-native` | ok | 5 | 34.524 | 34.451 | 34.567 | 1.5133 | 34.379 | 2120 | 0.676 |
| `nurl.wasm.wasmtime` | ok | 5 | 193.742 | 193.600 | 207.459 | 8.4924 | 230.807 | 48052 | 19.017 |
| `nurl.wasm.nwasm` | ok | 5 | 66.600 | 66.536 | 71.417 | 2.9193 | 66.516 | 7272 | 1.013 |
| `c.wasm.wasmtime` | ok | 5 | 258.014 | 250.613 | 272.195 | 11.3097 | 284.848 | 55408 | 4.950 |
| `c.wasm.nwasm` | ok | 5 | 84.407 | 82.058 | 91.644 | 3.6999 | 84.322 | 15592 | 1.125 |
| `rust.wasm.wasmtime` | ok | 5 | 301.638 | 300.824 | 322.362 | 13.2219 | 370.168 | 52000 | 24.039 |
| `rust.wasm.nwasm` | ok | 5 | 82.869 | 82.097 | 85.642 | 3.6325 | 82.615 | 17160 | 1.969 |

## Compile time

Median wall ms of the whole build of each artefact (NURL native: `nurlc` + clang).

| Benchmark | `nurl.native` | `nurl.native.march-native` | `nurl.wasm` | `c.native` | `c.native.march-native` | `c.wasm` | `rust.native` | `rust.native.march-native` | `rust.wasm` |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| _(floor)_ | _93.388_ | _94.483_ | _72.305_ | _21.540_ | _19.986_ | _24.856_ | _40.143_ | _40.639_ | _50.786_ |
| `lcg` | 99.416 | 100.284 | 76.574 | 25.403 | 24.415 | 26.794 | 45.752 | 47.726 | 57.822 |
| `packet_classifier` | 124.054 | 127.021 | 111.805 | 35.156 | 38.077 | 40.314 | 60.340 | 64.075 | 73.407 |
| `ring_write` | 121.627 | 124.382 | 105.026 | 35.917 | 45.090 | 43.977 | 57.968 | 61.405 | 67.216 |
| `histogram_bins` | 118.173 | 121.594 | 104.882 | 34.720 | 36.164 | 36.400 | 55.831 | 57.470 | 67.307 |
| `prefix_scan` | 139.809 | 138.769 | 112.135 | 49.763 | 36.783 | 33.698 | 61.617 | 62.783 | 76.342 |
| `binary_search` | 116.438 | 117.764 | 90.978 | 27.655 | 27.313 | 27.277 | 52.260 | 54.560 | 63.663 |
| `sort_window` | 146.059 | 146.048 | 131.017 | 40.025 | 42.171 | 39.740 | 69.467 | 70.787 | 82.082 |
| `bloom_filter` | 130.139 | 134.084 | 105.886 | 35.602 | 38.313 | 30.791 | 57.601 | 58.935 | 69.721 |
| `hash_join` | 173.382 | 187.095 | 158.291 | 56.015 | 74.135 | 36.347 | 88.058 | 104.686 | 99.074 |
| `sieve` | 111.114 | 119.061 | 94.578 | 36.656 | 41.535 | 34.169 | 59.597 | 63.013 | 65.762 |
| `fib` | 94.581 | 94.047 | 80.684 | 29.977 | 30.842 | 42.501 | 60.508 | 54.214 | 58.741 |
| `collatz` | 111.450 | 109.844 | 95.032 | 31.885 | 33.558 | 36.174 | 53.356 | 56.057 | 66.815 |
| `matmul` | 151.335 | 158.893 | 120.616 | 41.905 | 48.023 | 35.670 | 80.019 | 88.344 | 93.849 |
| `json_parse` | 574.955 | 606.962 | 631.249 | 76.871 | 80.465 | 50.747 | 178.349 | 188.126 | 165.264 |
| `nbody` | 152.023 | 159.040 | 146.891 | 54.480 | 58.926 | 40.792 | 81.753 | 85.898 | 95.121 |
| `safe_record_array` | 274.479 | 277.237 | 188.803 | 47.983 | 51.438 | 45.262 | 87.247 | 88.281 | 97.395 |
| `payload_state_machine` | 208.842 | 224.476 | 158.268 | 44.303 | 46.731 | 37.597 | 79.263 | 81.354 | 88.125 |
| `captured_closure_queue` | 295.968 | 299.562 | 279.475 | 52.856 | 55.598 | 40.971 | 115.033 | 119.718 | 116.985 |
| `dynamic_method_mix` | 233.791 | 266.885 | 204.195 | 43.109 | 46.413 | 35.250 | 89.007 | 92.015 | 93.027 |
| `csv_table_pipeline` | 699.128 | 717.134 | 850.839 | 144.076 | 158.447 | 40.934 | 234.014 | 246.386 | 240.551 |
| `chacha20` | 467.481 | 387.832 | 316.023 | 53.745 | 55.420 | 34.781 | 85.147 | 91.608 | 96.533 |
| `poly1305` | 409.571 | 383.553 | 272.546 | 69.076 | 89.766 | 44.813 | 110.838 | 111.185 | 120.896 |
| `blake2b` | 587.483 | 550.880 | 432.289 | 60.847 | 67.446 | 40.170 | 114.383 | 122.846 | 123.161 |
| `sha512` | 716.328 | 455.345 | 344.867 | 41.074 | 48.033 | 29.759 | 72.488 | 80.299 | 79.157 |
| `x25519` | 1047.679 | 921.184 | 654.780 | 421.294 | 371.452 | 26.127 | 465.448 | 442.781 | 475.825 |

## Artefact size

Bytes as built, and after removing debug information: native with `strip`, wasm with
every custom section removed. The `.debug_*` sections and custom sections present are
in the JSON (`facts`).

| Benchmark | `nurl.native` | `nurl.native.march-native` | `nurl.wasm` | `c.native` | `c.native.march-native` | `c.wasm` | `rust.native` | `rust.native.march-native` | `rust.wasm` |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `lcg` | 20640 / 15200 | 20704 / 15264 | 27032 / 27032 | 6176 / 4520 | 6272 / 4616 | 951944 / 20785 | 4607528 / 337560 | 4607624 / 337656 | 2223162 / 52529 |
| `packet_classifier` | 20640 / 15200 | 20832 / 15392 | 26910 / 26910 | 6160 / 4488 | 6368 / 4696 | 951967 / 20712 | 4607928 / 337696 | 4608136 / 337904 | 2223074 / 52258 |
| `ring_write` | 21720 / 16032 | 21976 / 16288 | 27753 / 27753 | 6352 / 4656 | 6536 / 4872 | 952241 / 20784 | 4607952 / 337760 | 4608272 / 338080 | 2223115 / 52341 |
| `histogram_bins` | 21976 / 16288 | 22616 / 16928 | 27825 / 27825 | 6592 / 4896 | 7216 / 5544 | 952442 / 20867 | 4608232 / 338016 | 4608888 / 338672 | 2223219 / 52421 |
| `prefix_scan` | 21168 / 15648 | 21168 / 15648 | 27344 / 27344 | 6424 / 4760 | 6520 / 4856 | 953216 / 21146 | 4608184 / 337984 | 4608168 / 337968 | 2223474 / 52694 |
| `binary_search` | 22936 / 17184 | 22872 / 17120 | 27829 / 27829 | 6744 / 5080 | 6872 / 5208 | 952973 / 21292 | 4608824 / 338616 | 4608984 / 338776 | 2223963 / 53113 |
| `sort_window` | 22296 / 16544 | 22296 / 16544 | 27457 / 27457 | 6408 / 4744 | 6488 / 4824 | 953514 / 21244 | 4608280 / 338080 | 4608280 / 338080 | 2223572 / 52792 |
| `bloom_filter` | 21912 / 16224 | 22168 / 16480 | 27952 / 27952 | 6512 / 4816 | 6816 / 5120 | 953506 / 21008 | 4608136 / 337936 | 4608232 / 338032 | 2223333 / 52547 |
| `hash_join` | 28696 / 23008 | 26200 / 20512 | 30311 / 30311 | 8480 / 6784 | 11200 / 9504 | 960571 / 23024 | 4610328 / 340144 | 4613016 / 342832 | 2225617 / 54796 |
| `sieve` | 22232 / 16480 | 22936 / 17184 | 27817 / 27817 | 6800 / 5080 | 8144 / 6424 | 953133 / 21565 | 4607384 / 337536 | 4608248 / 338400 | 2223051 / 52371 |
| `fib` | 20616 / 15136 | 20616 / 15136 | 26920 / 26920 | 6208 / 4520 | 6208 / 4520 | 951872 / 20673 | 4607048 / 337200 | 4607048 / 337200 | 2222672 / 52076 |
| `collatz` | 20576 / 15136 | 20896 / 15456 | 26894 / 26894 | 6136 / 4472 | 6248 / 4584 | 951985 / 20697 | 4606984 / 337168 | 4607080 / 337264 | 2222687 / 52100 |
| `matmul` | 22424 / 16672 | 24152 / 18400 | 28038 / 28038 | 6984 / 5232 | 8072 / 6320 | 953716 / 21713 | 4608288 / 338264 | 4609408 / 339384 | 2223790 / 53039 |
| `json_parse` | 57312 / 47520 | 58272 / 48480 | 56575 / 56575 | 10040 / 7968 | 10056 / 7984 | 1045212 / 29912 | 4621744 / 348848 | 4621744 / 348848 | 2255384 / 78384 |
| `nbody` | 23448 / 17696 | 23512 / 17760 | 29740 / 29740 | 8112 / 6264 | 8256 / 6408 | 956085 / 22675 | 4608848 / 339040 | 4608896 / 339088 | 2224379 / 53802 |
| `safe_record_array` | 37456 / 30032 | 37712 / 30288 | 29746 / 29746 | 6872 / 5144 | 7384 / 5656 | 955691 / 21937 | 4609072 / 338600 | 4609296 / 338824 | 2224527 / 53501 |
| `payload_state_machine` | 33160 / 26296 | 33160 / 26296 | 30298 / 30298 | 7048 / 5280 | 7048 / 5280 | 957949 / 21889 | 4609688 / 339152 | 4609672 / 339136 | 2224728 / 53623 |
| `captured_closure_queue` | 43168 / 34784 | 43168 / 34784 | 38072 / 38072 | 9120 / 7088 | 9152 / 7120 | 961914 / 23455 | 4614776 / 342144 | 4614760 / 342128 | 2227863 / 55455 |
| `dynamic_method_mix` | 41536 / 33312 | 41536 / 33312 | 37153 / 37153 | 8872 / 6608 | 8888 / 6624 | 959274 / 22633 | 4612816 / 340944 | 4612816 / 340944 | 2226569 / 54703 |
| `csv_table_pipeline` | 82920 / 73392 | 83368 / 73840 | 74690 / 74690 | 17232 / 15136 | 18096 / 16000 | 988494 / 30490 | 4619592 / 348568 | 4620344 / 349320 | 2234265 / 62648 |
| `chacha20` | 52200 / 44848 | 46280 / 38704 | 35956 / 35956 | 7648 / 5928 | 8320 / 6600 | 959571 / 22480 | 4608568 / 338704 | 4609192 / 339328 | 2224303 / 53608 |
| `poly1305` | 45544 / 37776 | 45872 / 37776 | 31758 / 31758 | 7520 / 5800 | 7536 / 5816 | 957618 / 22299 | 4608376 / 338512 | 4608424 / 338560 | 2223995 / 53289 |
| `blake2b` | 54808 / 46928 | 53936 / 45712 | 38337 / 38337 | 9072 / 7256 | 9232 / 7416 | 962097 / 23846 | 4610904 / 340976 | 4611816 / 341888 | 2226355 / 55560 |
| `sha512` | 63440 / 55248 | 58768 / 50256 | 39596 / 39596 | 8368 / 6584 | 9872 / 8088 | 958613 / 23154 | 4609536 / 339624 | 4611024 / 341112 | 2225296 / 54511 |
| `x25519` | 53280 / 46064 | 53360 / 46192 | 44869 / 44869 | 40312 / 38592 | 34456 / 32736 | 1203726 / 76838 | 4641624 / 371760 | 4635528 / 365664 | 2278981 / 108355 |

## wasm module facts

`target_features`: the module's `target_features` custom section as written by the
linker (`+` used). `nwasm inline`: defined functions whose body is byte-identical to
one that `packages/nwasm` replaces with inline instructions at every direct call
(the `__m3_*` bodies in `packages/nwasm/src/interp.nu`: a 64×64→128-bit multiply).

| Benchmark | Module | Defined functions | target_features | nwasm inline |
|---|---|---:|---|---|
| `lcg` | nurl | 88 | — | — |
| `lcg` | c | 46 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `lcg` | rust | 218 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `packet_classifier` | nurl | 88 | — | — |
| `packet_classifier` | c | 46 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `packet_classifier` | rust | 222 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `ring_write` | nurl | 93 | — | — |
| `ring_write` | c | 46 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `ring_write` | rust | 222 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `histogram_bins` | nurl | 93 | — | — |
| `histogram_bins` | c | 46 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `histogram_bins` | rust | 222 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `prefix_scan` | nurl | 88 | — | — |
| `prefix_scan` | c | 46 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `prefix_scan` | rust | 222 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `binary_search` | nurl | 93 | — | — |
| `binary_search` | c | 46 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `binary_search` | rust | 223 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `sort_window` | nurl | 89 | — | — |
| `sort_window` | c | 46 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `sort_window` | rust | 222 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `bloom_filter` | nurl | 93 | — | — |
| `bloom_filter` | c | 46 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `bloom_filter` | rust | 222 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `hash_join` | nurl | 94 | — | — |
| `hash_join` | c | 46 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `hash_join` | rust | 223 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `sieve` | nurl | 93 | — | — |
| `sieve` | c | 49 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `sieve` | rust | 219 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `fib` | nurl | 89 | — | — |
| `fib` | c | 47 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `fib` | rust | 218 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `collatz` | nurl | 88 | — | — |
| `collatz` | c | 46 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `collatz` | rust | 217 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `matmul` | nurl | 93 | — | — |
| `matmul` | c | 49 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `matmul` | rust | 220 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `json_parse` | nurl | 167 | — | — |
| `json_parse` | c | 89 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `json_parse` | rust | 293 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `nbody` | nurl | 94 | — | — |
| `nbody` | c | 46 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `nbody` | rust | 217 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `safe_record_array` | nurl | 98 | — | — |
| `safe_record_array` | c | 49 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `safe_record_array` | rust | 221 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `payload_state_machine` | nurl | 100 | — | — |
| `payload_state_machine` | c | 50 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `payload_state_machine` | rust | 222 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `captured_closure_queue` | nurl | 122 | — | — |
| `captured_closure_queue` | c | 58 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `captured_closure_queue` | rust | 235 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `dynamic_method_mix` | nurl | 119 | — | — |
| `dynamic_method_mix` | c | 60 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `dynamic_method_mix` | rust | 232 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `csv_table_pipeline` | nurl | 141 | — | __m3_crt ×1 |
| `csv_table_pipeline` | c | 58 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `csv_table_pipeline` | rust | 229 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `chacha20` | nurl | 99 | — | — |
| `chacha20` | c | 49 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `chacha20` | rust | 219 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `poly1305` | nurl | 102 | — | __m3_crt ×1 |
| `poly1305` | c | 50 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | __m3_crt ×1 |
| `poly1305` | rust | 220 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | __m3_rust ×1 |
| `blake2b` | nurl | 103 | — | — |
| `blake2b` | c | 50 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `blake2b` | rust | 221 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `sha512` | nurl | 107 | — | — |
| `sha512` | c | 50 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `sha512` | rust | 221 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `x25519` | nurl | 99 | — | __m3_crt ×1 |
| `x25519` | c | 48 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | __m3_crt ×1 |
| `x25519` | rust | 219 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | __m3_rust ×1 |

## Outputs

| Benchmark | Row output | Cells printing it | Other cells |
|---|---|---:|---|
| `lcg` | `-7585129161289236796` | 13 / 13 | — |
| `packet_classifier` | `4205972061` | 13 / 13 | — |
| `ring_write` | `8299504528805184357` | 13 / 13 | — |
| `histogram_bins` | `1215643728` | 13 / 13 | — |
| `prefix_scan` | `492982549` | 13 / 13 | — |
| `binary_search` | `805907445` | 13 / 13 | — |
| `sort_window` | `2815490238` | 13 / 13 | — |
| `bloom_filter` | `2351703` | 13 / 13 | — |
| `hash_join` | `6152419568754618368` | 13 / 13 | — |
| `sieve` | `664579` | 13 / 13 | — |
| `fib` | `9227465` | 13 / 13 | — |
| `collatz` | `350` | 13 / 13 | — |
| `matmul` | `393199` | 13 / 13 | — |
| `json_parse` | `20` | 13 / 13 | — |
| `nbody` | `4595260366167553674` | 13 / 13 | — |
| `safe_record_array` | `7272179836431339923` | 13 / 13 | — |
| `payload_state_machine` | `7410019181044824385` | 13 / 13 | — |
| `captured_closure_queue` | `1139091110298229923` | 13 / 13 | — |
| `dynamic_method_mix` | `1376727108579200197` | 13 / 13 | — |
| `csv_table_pipeline` | `4173891341820504351` | 13 / 13 | — |
| `chacha20` | `3720502699256473595` | 13 / 13 | — |
| `poly1305` | `2498856793803813402` | 13 / 13 | — |
| `blake2b` | `8590291023788228918` | 13 / 13 | — |
| `sha512` | `7091519178481951668` | 13 / 13 | — |
| `x25519` | `6127485567278337128` | 13 / 13 | — |

