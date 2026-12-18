# WebAssembly and native benchmark — raw measurements

Generated `2026-12-18T20:46:53Z` by `bench/wasmraw.py report`. Generated file; the next run
overwrites it. Every number below is in [`results/wasmraw-x500.json`](results/wasmraw-x500.json), with every individual
sample.

| Item | Value |
|---|---|
| Commit | `af4e0df4f696d755a71ccc5ca6f9be88ad1365df` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/50359246465 |
| Workload scale | ×500 (`BENCH_SCALE` in every source) |
| Timed runs per cell | 10 |
| Timed compiles per artefact | 3 |
| Per-run timeout | 1800 s |
| Run-order seed | 967122561 |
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
* Timed rounds: 10. In every round every remaining cell, row and floor alike,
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
| `nurl.native` | `nurlc <src.nu>` → `.ll`; `clang -O2 -flto -Wl,--as-needed <.ll> stdlib/runtime.o -lm -lpthread` (+ the FFI libs the runtime was built against) | `<nurl native>` |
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
| 0 | `binary_search` | AMD EPYC 9V45 96-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 1 | `blake2b` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366604 | `Linux 7.0.0-1024-azure x86_64` | — |
| 2 | `bloom_filter` | Intel(R) Xeon(R) 6975P-C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16077500 | `Linux 7.0.0-1021-aws x86_64` | — |
| 3 | `captured_closure_queue` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 4 | `chacha20` | AMD EPYC 9V45 96-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 5 | `collatz` | INTEL(R) XEON(R) PLATINUM 8573C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16365584 | `Linux 7.0.0-1024-azure x86_64` | schedutil |
| 6 | `csv_table_pipeline` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366632 | `Linux 7.0.0-1020-azure x86_64` | — |
| 7 | `dynamic_method_mix` | AMD EPYC 9V45 96-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366632 | `Linux 7.0.0-1020-azure x86_64` | — |
| 8 | `fib` | AMD EPYC 9V74 80-Core Processor | `amd-avx2-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 9 | `hash_join` | AMD EPYC 9V45 96-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 10 | `histogram_bins` | AMD EPYC 9V45 96-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 11 | `json_parse` | Intel(R) Xeon(R) 6975P-C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16077500 | `Linux 7.0.0-1021-aws x86_64` | — |
| 12 | `lcg` | Intel(R) Xeon(R) 6975P-C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16077504 | `Linux 7.0.0-1021-aws x86_64` | — |
| 13 | `matmul` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366604 | `Linux 7.0.0-1024-azure x86_64` | — |
| 14 | `nbody` | AMD EPYC 9V45 96-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 15 | `packet_classifier` | AMD EPYC 7763 64-Core Processor | `amd-avx2-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 16 | `payload_state_machine` | Intel(R) Xeon(R) 6975P-C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16077508 | `Linux 7.0.0-1021-aws x86_64` | — |
| 17 | `poly1305` | INTEL(R) XEON(R) PLATINUM 8573C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16365584 | `Linux 7.0.0-1024-azure x86_64` | schedutil |
| 18 | `prefix_scan` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366604 | `Linux 7.0.0-1024-azure x86_64` | — |
| 19 | `ring_write` | AMD EPYC 9V45 96-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 20 | `safe_record_array` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366604 | `Linux 7.0.0-1024-azure x86_64` | — |
| 21 | `sha512` | AMD EPYC 7763 64-Core Processor | `amd-avx2-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 22 | `sieve` | AMD EPYC 9V45 96-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 23 | `sort_window` | AMD EPYC 9V45 96-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 24 | `x25519` | AMD EPYC 9V45 96-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |

CPU flags per part (the dispatch-relevant set `bench/cpu_env.py` reads):

* part 0: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 1: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 2: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 3: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 4: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 5: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 6: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 7: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 8: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq`
* part 9: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 10: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 11: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 12: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 13: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 14: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 15: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq`
* part 16: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 17: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 18: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 19: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 20: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 21: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq`
* part 22: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 23: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 24: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`

## Toolchains

| Tool | Version |
|---|---|
| nurl | `v0.103.0-97-gaf4e0df4f` |
| clang | `clang version 23.1.5 (https://github.com/llvm/llvm-project 392dfff97d29b59d77e5cac6d4b6ef2585fe7117)` |
| rustc | `rustc 1.100.1 (20ddd0171 2026-11-25)` |
| zig | `zig 0.17.1` |
| wasmtime | `wasmtime 48.0.2 (e9f1ea232 2026-09-10)` |
| wasmbuilder | `wasmbuilder 0.3.10` |
| nwasm | `nwasm 3.1.7 (pure NURL)` |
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
| 1 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 2 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 3 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 4 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 5 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 6 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 7 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 8 | `avx2 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 9 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 10 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 11 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 12 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 13 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 14 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 15 | `avx2 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 16 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 17 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 18 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 19 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 20 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 21 | `avx2 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 22 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 23 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 24 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |

The two words are `chacha20poly1305_cpu_tier` and `x25519_cpu_tier`
(`stdlib/std/chacha20poly1305.nu`, `stdlib/std/x25519.nu`).

## Native cells

Median wall-clock ms. Bold: lowest in the table's row.

| Benchmark | NURL | NURL dispatch-off | NURL -march | C | C -march | Rust | Rust -march |
|---|---:|---:|---:|---:|---:|---:|---:|
| _(floor, measured in the `lcg` job)_ | _0.723_ | _0.680_ | _0.706_ | _0.600_ | _0.647_ | _0.768_ | _0.863_ |
| `lcg` | **15555.852** | 15559.748 | 15584.404 | 15558.137 | 15560.522 | 15582.795 | 15559.239 |
| `packet_classifier` | 27227.492 | 27228.751 | 27232.020 | 27219.358 | 27228.541 | **27213.665** | 27223.461 |
| `ring_write` | 13614.824 | 13573.261 | 13594.637 | 13580.979 | **13512.656** | 13606.450 | 13563.489 |
| `histogram_bins` | 14024.282 | **13978.822** | 14010.515 | 14088.799 | 14129.948 | 14072.672 | 14050.881 |
| `prefix_scan` | 8816.543 | 8817.131 | **8785.076** | 8822.160 | 8795.736 | 8815.187 | 8787.737 |
| `binary_search` | 6831.277 | 6843.461 | 6699.606 | 6881.119 | **6639.827** | 7247.860 | 7083.285 |
| `sort_window` | 9865.397 | 9893.932 | 9794.183 | 22719.296 | 24912.022 | **9711.107** | 9738.228 |
| `bloom_filter` | 5194.918 | 5195.530 | 6127.040 | 5191.786 | 5772.056 | 5189.159 | **5061.499** |
| `hash_join` | **7379.088** | 7390.474 | 9057.204 | 8567.575 | 8618.558 | 8587.301 | 8701.730 |
| `sieve` | 5245.261 | 5192.150 | 4218.942 | 5341.725 | 4180.208 | 5270.275 | **4156.518** |
| `fib` | 15692.054 | 15688.883 | 15684.084 | 13659.247 | **13656.031** | 15661.497 | 15664.079 |
| `collatz` | 10768.937 | 10781.366 | **10356.544** | 10785.960 | 10366.763 | 10773.878 | 10371.159 |
| `matmul` | 16868.508 | 16894.848 | 18010.032 | **16857.130** | 18016.549 | 16989.566 | 18020.488 |
| `json_parse` | 1389.294 | **1388.931** | 1400.800 | 2916.462 | 2925.975 | 4117.417 | 4109.663 |
| `nbody` | 11664.510 | 11612.950 | 11875.316 | 12612.359 | 13559.842 | **10886.315** | 11826.961 |
| `safe_record_array` | 23727.534 | 23725.878 | **21929.403** | 22708.716 | 22483.183 | 27366.199 | 28601.648 |
| `payload_state_machine` | 31116.943 | 31189.759 | 31127.823 | 32010.697 | 32010.476 | **29984.211** | 30030.436 |
| `captured_closure_queue` | 40885.114 | 39019.703 | 38606.797 | 35816.592 | **34752.789** | 43476.462 | 42920.861 |
| `dynamic_method_mix` | 47975.805 | 47455.295 | 48748.230 | 46523.324 | **46376.509** | 47119.914 | 48369.785 |
| `csv_table_pipeline` | **24539.447** | 24558.704 | 24648.679 | 40552.198 | 37751.583 | 25653.912 | 25204.870 |
| `chacha20` | **1016.299** | 5884.343 | 1035.346 | 8041.172 | 13411.449 | 9186.725 | 8201.306 |
| `poly1305` | 4362.487 | 11719.159 | **4216.324** | 10829.138 | 11139.624 | 10824.845 | 11149.757 |
| `blake2b` | **17591.227** | 17596.458 | 17876.960 | 27743.383 | 26182.356 | 29443.701 | 28529.125 |
| `sha512` | 22244.686 | 22269.980 | 19604.959 | 24078.118 | **19472.550** | 23647.573 | 21274.792 |
| `x25519` | **9151.875** | 11827.042 | 9727.065 | 16441.650 | 15545.024 | 15922.081 | 15399.821 |

## wasm cells

Median wall-clock ms. Bold: lowest in the table's row.

| Benchmark | NURL wasmtime | NURL nwasm | C wasmtime | C nwasm | Rust wasmtime | Rust nwasm |
|---|---:|---:|---:|---:|---:|---:|
| _(floor, measured in the `lcg` job)_ | _7.145_ | _1.739_ | _4.253_ | _1.515_ | _24.003_ | _2.967_ |
| `lcg` | 15615.836 | **15556.048** | 15582.597 | 15565.748 | 15594.127 | 15569.798 |
| `packet_classifier` | 25311.351 | 23348.757 | 25315.105 | 23349.014 | 25314.506 | **23346.504** |
| `ring_write` | 15793.193 | 13670.395 | 15895.525 | 13636.100 | 15775.820 | **13635.030** |
| `histogram_bins` | 16454.480 | 14087.651 | 16638.474 | 14079.700 | 16488.831 | **14040.379** |
| `prefix_scan` | 3717.508 | **2740.247** | 3624.157 | 3616.142 | 3725.368 | 2746.330 |
| `binary_search` | 20333.074 | **16980.008** | 21649.803 | 18122.707 | 20549.037 | 17897.789 |
| `sort_window` | 10692.366 | 10041.065 | 9586.038 | **9182.276** | 9574.512 | 9228.774 |
| `bloom_filter` | 5209.540 | **3915.861** | 4553.599 | 4190.433 | 4565.625 | 3985.387 |
| `hash_join` | 11993.607 | 11804.654 | **11615.923** | 12185.070 | 12253.163 | 12036.320 |
| `sieve` | 5858.898 | **5529.902** | 5992.250 | 5969.662 | 5937.177 | 5772.555 |
| `fib` | 21619.577 | 15161.320 | 20560.527 | 15163.065 | 20012.427 | **14697.944** |
| `collatz` | 13450.354 | 12605.322 | 13430.263 | 12148.514 | 13548.449 | **11948.924** |
| `matmul` | 14583.040 | 12698.992 | 11894.258 | 9645.488 | 11787.683 | **9173.470** |
| `json_parse` | 3642.903 | 3611.368 | 2354.280 | **1738.248** | 3381.873 | 3532.064 |
| `nbody` | 11231.577 | 11503.400 | 11112.300 | 11454.909 | **11050.879** | 11643.089 |
| `safe_record_array` | 31305.502 | 31729.605 | 28729.878 | 30193.028 | **28378.926** | 30188.128 |
| `payload_state_machine` | 76980.873 | 73108.554 | 51513.699 | **46474.605** | 48472.249 | 49856.712 |
| `captured_closure_queue` | **61504.878** | 78612.633 | 65161.355 | 64674.866 | 66718.706 | 75915.281 |
| `dynamic_method_mix` | 68764.655 | 79020.900 | **61986.797** | 77479.238 | 68301.794 | 78464.493 |
| `csv_table_pipeline` | 52494.624 | 50410.703 | 47463.930 | 46042.020 | 39506.205 | **39132.285** |
| `chacha20` | 11012.455 | **10226.533** | 11352.374 | 12395.033 | 11385.469 | 12989.534 |
| `poly1305` | 41813.292 | 31012.349 | 39760.766 | **28339.029** | 48595.417 | 29101.808 |
| `blake2b` | **19552.126** | 21546.823 | 31097.297 | 33854.637 | 37964.918 | 40918.848 |
| `sha512` | **26371.064** | 30892.866 | 27314.948 | 29321.772 | 28706.975 | 29850.947 |
| `x25519` | 71716.623 | 45667.261 | 85283.903 | **35057.208** | 112861.305 | 35194.730 |

## Wins

Per comparison: how many rows each cell won (lowest median wall time). A tie counts
for every tied cell. Rows where a cell of the comparison is not ok are counted only
among the cells that are.

**native, default flags: NURL / C / Rust** (25 rows)

| Cell | Rows won |
|---|---:|
| `nurl.native` | 13 |
| `c.native` | 6 |
| `rust.native` | 6 |

**native, -march=native: NURL / C / Rust** (25 rows)

| Cell | Rows won |
|---|---:|
| `nurl.native.march-native` | 11 |
| `c.native.march-native` | 7 |
| `rust.native.march-native` | 7 |

**native, NURL CPU dispatch off vs C / Rust default flags** (25 rows)

| Cell | Rows won |
|---|---:|
| `nurl.native.dispatch-off` | 11 |
| `rust.native` | 8 |
| `c.native` | 6 |

**wasm on wasmtime: NURL / C / Rust module** (25 rows)

| Cell | Rows won |
|---|---:|
| `nurl.wasm.wasmtime` | 9 |
| `c.wasm.wasmtime` | 8 |
| `rust.wasm.wasmtime` | 8 |

**wasm on nwasm: NURL / C / Rust module** (25 rows)

| Cell | Rows won |
|---|---:|
| `c.wasm.nwasm` | 9 |
| `nurl.wasm.nwasm` | 8 |
| `rust.wasm.nwasm` | 8 |

**NURL module: wasmtime / nwasm** (25 rows)

| Cell | Rows won |
|---|---:|
| `nurl.wasm.nwasm` | 19 |
| `nurl.wasm.wasmtime` | 6 |

**C module: wasmtime / nwasm** (25 rows)

| Cell | Rows won |
|---|---:|
| `c.wasm.nwasm` | 18 |
| `c.wasm.wasmtime` | 7 |

**Rust module: wasmtime / nwasm** (25 rows)

| Cell | Rows won |
|---|---:|
| `rust.wasm.nwasm` | 16 |
| `rust.wasm.wasmtime` | 9 |

**all thirteen cells** (25 rows)

| Cell | Rows won |
|---|---:|
| `nurl.native` | 6 |
| `c.native.march-native` | 6 |
| `nurl.native.march-native` | 3 |
| `nurl.native.dispatch-off` | 2 |
| `rust.native` | 2 |
| `nurl.wasm.nwasm` | 2 |
| `rust.wasm.nwasm` | 2 |
| `rust.native.march-native` | 1 |
| `c.wasm.nwasm` | 1 |
| `c.native` | 0 |
| `nurl.wasm.wasmtime` | 0 |
| `c.wasm.wasmtime` | 0 |
| `rust.wasm.wasmtime` | 0 |

### Winner per row

`next / winner` is the next-lowest median in the comparison divided by the winner's.

| Benchmark | Comparison | Winner | Median ms | next / winner |
|---|---|---|---:|---:|
| `lcg` | native, default flags: NURL / C / Rust | `nurl.native` | 15555.852 | 1.0001 |
| `lcg` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 15559.239 | 1.0001 |
| `lcg` | native, NURL CPU dispatch off vs C / Rust default flags | `c.native` | 15558.137 | 1.0001 |
| `lcg` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 15582.597 | 1.0007 |
| `lcg` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 15556.048 | 1.0006 |
| `lcg` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 15556.048 | 1.0038 |
| `lcg` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 15565.748 | 1.0011 |
| `lcg` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 15569.798 | 1.0016 |
| `lcg` | all thirteen cells | `nurl.native` | 15555.852 | 1.0000 |
| `packet_classifier` | native, default flags: NURL / C / Rust | `rust.native` | 27213.665 | 1.0002 |
| `packet_classifier` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 27223.461 | 1.0002 |
| `packet_classifier` | native, NURL CPU dispatch off vs C / Rust default flags | `rust.native` | 27213.665 | 1.0002 |
| `packet_classifier` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 25311.351 | 1.0001 |
| `packet_classifier` | wasm on nwasm: NURL / C / Rust module | `rust.wasm.nwasm` | 23346.504 | 1.0001 |
| `packet_classifier` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 23348.757 | 1.0841 |
| `packet_classifier` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 23349.014 | 1.0842 |
| `packet_classifier` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 23346.504 | 1.0843 |
| `packet_classifier` | all thirteen cells | `rust.wasm.nwasm` | 23346.504 | 1.0001 |
| `ring_write` | native, default flags: NURL / C / Rust | `c.native` | 13580.979 | 1.0019 |
| `ring_write` | native, -march=native: NURL / C / Rust | `c.native.march-native` | 13512.656 | 1.0038 |
| `ring_write` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 13573.261 | 1.0006 |
| `ring_write` | wasm on wasmtime: NURL / C / Rust module | `rust.wasm.wasmtime` | 15775.820 | 1.0011 |
| `ring_write` | wasm on nwasm: NURL / C / Rust module | `rust.wasm.nwasm` | 13635.030 | 1.0001 |
| `ring_write` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 13670.395 | 1.1553 |
| `ring_write` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 13636.100 | 1.1657 |
| `ring_write` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 13635.030 | 1.1570 |
| `ring_write` | all thirteen cells | `c.native.march-native` | 13512.656 | 1.0038 |
| `histogram_bins` | native, default flags: NURL / C / Rust | `nurl.native` | 14024.282 | 1.0035 |
| `histogram_bins` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 14010.515 | 1.0029 |
| `histogram_bins` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 13978.822 | 1.0067 |
| `histogram_bins` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 16454.480 | 1.0021 |
| `histogram_bins` | wasm on nwasm: NURL / C / Rust module | `rust.wasm.nwasm` | 14040.379 | 1.0028 |
| `histogram_bins` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 14087.651 | 1.1680 |
| `histogram_bins` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 14079.700 | 1.1817 |
| `histogram_bins` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 14040.379 | 1.1744 |
| `histogram_bins` | all thirteen cells | `nurl.native.dispatch-off` | 13978.822 | 1.0023 |
| `prefix_scan` | native, default flags: NURL / C / Rust | `rust.native` | 8815.187 | 1.0002 |
| `prefix_scan` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 8785.076 | 1.0003 |
| `prefix_scan` | native, NURL CPU dispatch off vs C / Rust default flags | `rust.native` | 8815.187 | 1.0002 |
| `prefix_scan` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 3624.157 | 1.0258 |
| `prefix_scan` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 2740.247 | 1.0022 |
| `prefix_scan` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 2740.247 | 1.3566 |
| `prefix_scan` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 3616.142 | 1.0022 |
| `prefix_scan` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 2746.330 | 1.3565 |
| `prefix_scan` | all thirteen cells | `nurl.wasm.nwasm` | 2740.247 | 1.0022 |
| `binary_search` | native, default flags: NURL / C / Rust | `nurl.native` | 6831.277 | 1.0073 |
| `binary_search` | native, -march=native: NURL / C / Rust | `c.native.march-native` | 6639.827 | 1.0090 |
| `binary_search` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 6843.461 | 1.0055 |
| `binary_search` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 20333.074 | 1.0106 |
| `binary_search` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 16980.008 | 1.0541 |
| `binary_search` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 16980.008 | 1.1975 |
| `binary_search` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 18122.707 | 1.1946 |
| `binary_search` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 17897.789 | 1.1481 |
| `binary_search` | all thirteen cells | `c.native.march-native` | 6639.827 | 1.0090 |
| `sort_window` | native, default flags: NURL / C / Rust | `rust.native` | 9711.107 | 1.0159 |
| `sort_window` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 9738.228 | 1.0057 |
| `sort_window` | native, NURL CPU dispatch off vs C / Rust default flags | `rust.native` | 9711.107 | 1.0188 |
| `sort_window` | wasm on wasmtime: NURL / C / Rust module | `rust.wasm.wasmtime` | 9574.512 | 1.0012 |
| `sort_window` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 9182.276 | 1.0051 |
| `sort_window` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 10041.065 | 1.0649 |
| `sort_window` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 9182.276 | 1.0440 |
| `sort_window` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 9228.774 | 1.0375 |
| `sort_window` | all thirteen cells | `c.wasm.nwasm` | 9182.276 | 1.0051 |
| `bloom_filter` | native, default flags: NURL / C / Rust | `rust.native` | 5189.159 | 1.0005 |
| `bloom_filter` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 5061.499 | 1.1404 |
| `bloom_filter` | native, NURL CPU dispatch off vs C / Rust default flags | `rust.native` | 5189.159 | 1.0005 |
| `bloom_filter` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 4553.599 | 1.0026 |
| `bloom_filter` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 3915.861 | 1.0178 |
| `bloom_filter` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 3915.861 | 1.3304 |
| `bloom_filter` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 4190.433 | 1.0867 |
| `bloom_filter` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 3985.387 | 1.1456 |
| `bloom_filter` | all thirteen cells | `nurl.wasm.nwasm` | 3915.861 | 1.0178 |
| `hash_join` | native, default flags: NURL / C / Rust | `nurl.native` | 7379.088 | 1.1611 |
| `hash_join` | native, -march=native: NURL / C / Rust | `c.native.march-native` | 8618.558 | 1.0097 |
| `hash_join` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 7390.474 | 1.1593 |
| `hash_join` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 11615.923 | 1.0325 |
| `hash_join` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 11804.654 | 1.0196 |
| `hash_join` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 11804.654 | 1.0160 |
| `hash_join` | C module: wasmtime / nwasm | `c.wasm.wasmtime` | 11615.923 | 1.0490 |
| `hash_join` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 12036.320 | 1.0180 |
| `hash_join` | all thirteen cells | `nurl.native` | 7379.088 | 1.0015 |
| `sieve` | native, default flags: NURL / C / Rust | `nurl.native` | 5245.261 | 1.0048 |
| `sieve` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 4156.518 | 1.0057 |
| `sieve` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 5192.150 | 1.0150 |
| `sieve` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 5858.898 | 1.0134 |
| `sieve` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 5529.902 | 1.0439 |
| `sieve` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 5529.902 | 1.0595 |
| `sieve` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 5969.662 | 1.0038 |
| `sieve` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 5772.555 | 1.0285 |
| `sieve` | all thirteen cells | `rust.native.march-native` | 4156.518 | 1.0057 |
| `fib` | native, default flags: NURL / C / Rust | `c.native` | 13659.247 | 1.1466 |
| `fib` | native, -march=native: NURL / C / Rust | `c.native.march-native` | 13656.031 | 1.1470 |
| `fib` | native, NURL CPU dispatch off vs C / Rust default flags | `c.native` | 13659.247 | 1.1466 |
| `fib` | wasm on wasmtime: NURL / C / Rust module | `rust.wasm.wasmtime` | 20012.427 | 1.0274 |
| `fib` | wasm on nwasm: NURL / C / Rust module | `rust.wasm.nwasm` | 14697.944 | 1.0315 |
| `fib` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 15161.320 | 1.4260 |
| `fib` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 15163.065 | 1.3560 |
| `fib` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 14697.944 | 1.3616 |
| `fib` | all thirteen cells | `c.native.march-native` | 13656.031 | 1.0002 |
| `collatz` | native, default flags: NURL / C / Rust | `nurl.native` | 10768.937 | 1.0005 |
| `collatz` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 10356.544 | 1.0010 |
| `collatz` | native, NURL CPU dispatch off vs C / Rust default flags | `rust.native` | 10773.878 | 1.0007 |
| `collatz` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 13430.263 | 1.0015 |
| `collatz` | wasm on nwasm: NURL / C / Rust module | `rust.wasm.nwasm` | 11948.924 | 1.0167 |
| `collatz` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 12605.322 | 1.0670 |
| `collatz` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 12148.514 | 1.1055 |
| `collatz` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 11948.924 | 1.1339 |
| `collatz` | all thirteen cells | `nurl.native.march-native` | 10356.544 | 1.0010 |
| `matmul` | native, default flags: NURL / C / Rust | `c.native` | 16857.130 | 1.0007 |
| `matmul` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 18010.032 | 1.0004 |
| `matmul` | native, NURL CPU dispatch off vs C / Rust default flags | `c.native` | 16857.130 | 1.0022 |
| `matmul` | wasm on wasmtime: NURL / C / Rust module | `rust.wasm.wasmtime` | 11787.683 | 1.0090 |
| `matmul` | wasm on nwasm: NURL / C / Rust module | `rust.wasm.nwasm` | 9173.470 | 1.0515 |
| `matmul` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 12698.992 | 1.1484 |
| `matmul` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 9645.488 | 1.2331 |
| `matmul` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 9173.470 | 1.2850 |
| `matmul` | all thirteen cells | `rust.wasm.nwasm` | 9173.470 | 1.0515 |
| `json_parse` | native, default flags: NURL / C / Rust | `nurl.native` | 1389.294 | 2.0992 |
| `json_parse` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 1400.800 | 2.0888 |
| `json_parse` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 1388.931 | 2.0998 |
| `json_parse` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 2354.280 | 1.4365 |
| `json_parse` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 1738.248 | 2.0320 |
| `json_parse` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 3611.368 | 1.0087 |
| `json_parse` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 1738.248 | 1.3544 |
| `json_parse` | Rust module: wasmtime / nwasm | `rust.wasm.wasmtime` | 3381.873 | 1.0444 |
| `json_parse` | all thirteen cells | `nurl.native.dispatch-off` | 1388.931 | 1.0003 |
| `nbody` | native, default flags: NURL / C / Rust | `rust.native` | 10886.315 | 1.0715 |
| `nbody` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 11826.961 | 1.0041 |
| `nbody` | native, NURL CPU dispatch off vs C / Rust default flags | `rust.native` | 10886.315 | 1.0667 |
| `nbody` | wasm on wasmtime: NURL / C / Rust module | `rust.wasm.wasmtime` | 11050.879 | 1.0056 |
| `nbody` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 11454.909 | 1.0042 |
| `nbody` | NURL module: wasmtime / nwasm | `nurl.wasm.wasmtime` | 11231.577 | 1.0242 |
| `nbody` | C module: wasmtime / nwasm | `c.wasm.wasmtime` | 11112.300 | 1.0308 |
| `nbody` | Rust module: wasmtime / nwasm | `rust.wasm.wasmtime` | 11050.879 | 1.0536 |
| `nbody` | all thirteen cells | `rust.native` | 10886.315 | 1.0151 |
| `safe_record_array` | native, default flags: NURL / C / Rust | `c.native` | 22708.716 | 1.0449 |
| `safe_record_array` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 21929.403 | 1.0253 |
| `safe_record_array` | native, NURL CPU dispatch off vs C / Rust default flags | `c.native` | 22708.716 | 1.0448 |
| `safe_record_array` | wasm on wasmtime: NURL / C / Rust module | `rust.wasm.wasmtime` | 28378.926 | 1.0124 |
| `safe_record_array` | wasm on nwasm: NURL / C / Rust module | `rust.wasm.nwasm` | 30188.128 | 1.0002 |
| `safe_record_array` | NURL module: wasmtime / nwasm | `nurl.wasm.wasmtime` | 31305.502 | 1.0135 |
| `safe_record_array` | C module: wasmtime / nwasm | `c.wasm.wasmtime` | 28729.878 | 1.0509 |
| `safe_record_array` | Rust module: wasmtime / nwasm | `rust.wasm.wasmtime` | 28378.926 | 1.0638 |
| `safe_record_array` | all thirteen cells | `nurl.native.march-native` | 21929.403 | 1.0253 |
| `payload_state_machine` | native, default flags: NURL / C / Rust | `rust.native` | 29984.211 | 1.0378 |
| `payload_state_machine` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 30030.436 | 1.0365 |
| `payload_state_machine` | native, NURL CPU dispatch off vs C / Rust default flags | `rust.native` | 29984.211 | 1.0402 |
| `payload_state_machine` | wasm on wasmtime: NURL / C / Rust module | `rust.wasm.wasmtime` | 48472.249 | 1.0627 |
| `payload_state_machine` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 46474.605 | 1.0728 |
| `payload_state_machine` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 73108.554 | 1.0530 |
| `payload_state_machine` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 46474.605 | 1.1084 |
| `payload_state_machine` | Rust module: wasmtime / nwasm | `rust.wasm.wasmtime` | 48472.249 | 1.0286 |
| `payload_state_machine` | all thirteen cells | `rust.native` | 29984.211 | 1.0015 |
| `captured_closure_queue` | native, default flags: NURL / C / Rust | `c.native` | 35816.592 | 1.1415 |
| `captured_closure_queue` | native, -march=native: NURL / C / Rust | `c.native.march-native` | 34752.789 | 1.1109 |
| `captured_closure_queue` | native, NURL CPU dispatch off vs C / Rust default flags | `c.native` | 35816.592 | 1.0894 |
| `captured_closure_queue` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 61504.878 | 1.0595 |
| `captured_closure_queue` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 64674.866 | 1.1738 |
| `captured_closure_queue` | NURL module: wasmtime / nwasm | `nurl.wasm.wasmtime` | 61504.878 | 1.2782 |
| `captured_closure_queue` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 64674.866 | 1.0075 |
| `captured_closure_queue` | Rust module: wasmtime / nwasm | `rust.wasm.wasmtime` | 66718.706 | 1.1378 |
| `captured_closure_queue` | all thirteen cells | `c.native.march-native` | 34752.789 | 1.0306 |
| `dynamic_method_mix` | native, default flags: NURL / C / Rust | `c.native` | 46523.324 | 1.0128 |
| `dynamic_method_mix` | native, -march=native: NURL / C / Rust | `c.native.march-native` | 46376.509 | 1.0430 |
| `dynamic_method_mix` | native, NURL CPU dispatch off vs C / Rust default flags | `c.native` | 46523.324 | 1.0128 |
| `dynamic_method_mix` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 61986.797 | 1.1019 |
| `dynamic_method_mix` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 77479.238 | 1.0127 |
| `dynamic_method_mix` | NURL module: wasmtime / nwasm | `nurl.wasm.wasmtime` | 68764.655 | 1.1491 |
| `dynamic_method_mix` | C module: wasmtime / nwasm | `c.wasm.wasmtime` | 61986.797 | 1.2499 |
| `dynamic_method_mix` | Rust module: wasmtime / nwasm | `rust.wasm.wasmtime` | 68301.794 | 1.1488 |
| `dynamic_method_mix` | all thirteen cells | `c.native.march-native` | 46376.509 | 1.0032 |
| `csv_table_pipeline` | native, default flags: NURL / C / Rust | `nurl.native` | 24539.447 | 1.0454 |
| `csv_table_pipeline` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 24648.679 | 1.0226 |
| `csv_table_pipeline` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 24558.704 | 1.0446 |
| `csv_table_pipeline` | wasm on wasmtime: NURL / C / Rust module | `rust.wasm.wasmtime` | 39506.205 | 1.2014 |
| `csv_table_pipeline` | wasm on nwasm: NURL / C / Rust module | `rust.wasm.nwasm` | 39132.285 | 1.1766 |
| `csv_table_pipeline` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 50410.703 | 1.0413 |
| `csv_table_pipeline` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 46042.020 | 1.0309 |
| `csv_table_pipeline` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 39132.285 | 1.0096 |
| `csv_table_pipeline` | all thirteen cells | `nurl.native` | 24539.447 | 1.0008 |
| `chacha20` | native, default flags: NURL / C / Rust | `nurl.native` | 1016.299 | 7.9122 |
| `chacha20` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 1035.346 | 7.9213 |
| `chacha20` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 5884.343 | 1.3665 |
| `chacha20` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 11012.455 | 1.0309 |
| `chacha20` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 10226.533 | 1.2120 |
| `chacha20` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 10226.533 | 1.0769 |
| `chacha20` | C module: wasmtime / nwasm | `c.wasm.wasmtime` | 11352.374 | 1.0918 |
| `chacha20` | Rust module: wasmtime / nwasm | `rust.wasm.wasmtime` | 11385.469 | 1.1409 |
| `chacha20` | all thirteen cells | `nurl.native` | 1016.299 | 1.0187 |
| `poly1305` | native, default flags: NURL / C / Rust | `nurl.native` | 4362.487 | 2.4813 |
| `poly1305` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 4216.324 | 2.6420 |
| `poly1305` | native, NURL CPU dispatch off vs C / Rust default flags | `rust.native` | 10824.845 | 1.0004 |
| `poly1305` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 39760.766 | 1.0516 |
| `poly1305` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 28339.029 | 1.0269 |
| `poly1305` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 31012.349 | 1.3483 |
| `poly1305` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 28339.029 | 1.4030 |
| `poly1305` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 29101.808 | 1.6698 |
| `poly1305` | all thirteen cells | `nurl.native.march-native` | 4216.324 | 1.0347 |
| `blake2b` | native, default flags: NURL / C / Rust | `nurl.native` | 17591.227 | 1.5771 |
| `blake2b` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 17876.960 | 1.4646 |
| `blake2b` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 17596.458 | 1.5766 |
| `blake2b` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 19552.126 | 1.5905 |
| `blake2b` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 21546.823 | 1.5712 |
| `blake2b` | NURL module: wasmtime / nwasm | `nurl.wasm.wasmtime` | 19552.126 | 1.1020 |
| `blake2b` | C module: wasmtime / nwasm | `c.wasm.wasmtime` | 31097.297 | 1.0887 |
| `blake2b` | Rust module: wasmtime / nwasm | `rust.wasm.wasmtime` | 37964.918 | 1.0778 |
| `blake2b` | all thirteen cells | `nurl.native` | 17591.227 | 1.0003 |
| `sha512` | native, default flags: NURL / C / Rust | `nurl.native` | 22244.686 | 1.0631 |
| `sha512` | native, -march=native: NURL / C / Rust | `c.native.march-native` | 19472.550 | 1.0068 |
| `sha512` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 22269.980 | 1.0619 |
| `sha512` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 26371.064 | 1.0358 |
| `sha512` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 29321.772 | 1.0180 |
| `sha512` | NURL module: wasmtime / nwasm | `nurl.wasm.wasmtime` | 26371.064 | 1.1715 |
| `sha512` | C module: wasmtime / nwasm | `c.wasm.wasmtime` | 27314.948 | 1.0735 |
| `sha512` | Rust module: wasmtime / nwasm | `rust.wasm.wasmtime` | 28706.975 | 1.0398 |
| `sha512` | all thirteen cells | `c.native.march-native` | 19472.550 | 1.0068 |
| `x25519` | native, default flags: NURL / C / Rust | `nurl.native` | 9151.875 | 1.7398 |
| `x25519` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 9727.065 | 1.5832 |
| `x25519` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 11827.042 | 1.3462 |
| `x25519` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 71716.623 | 1.1892 |
| `x25519` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 35057.208 | 1.0039 |
| `x25519` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 45667.261 | 1.5704 |
| `x25519` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 35057.208 | 2.4327 |
| `x25519` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 35194.730 | 3.2068 |
| `x25519` | all thirteen cells | `nurl.native` | 9151.875 | 1.0628 |

## Per benchmark

Wall and CPU in ms; `× fastest`: median wall ÷ the row's lowest median wall; peak
RSS: median over the timed runs; floor: median wall of the same cell built from the
empty program, measured in the same rounds.

### `lcg`

20M-step 64-bit LCG + xorshift. Part 12 (`intel-avx512ifma-vaes-sha-adx`). Output: `3091211205866336910`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 15555.852 | 15543.688 | 15649.451 | 1.0000 | 15555.051 | 1416 | 0.723 |
| `nurl.native.dispatch-off` | ok | 10 | 15559.748 | 15544.785 | 15642.872 | 1.0003 | 15559.178 | 1414 | 0.680 |
| `nurl.native.march-native` | ok | 10 | 15584.404 | 15544.305 | 15755.010 | 1.0018 | 15583.582 | 1416 | 0.706 |
| `c.native` | ok | 10 | 15558.137 | 15544.252 | 15619.431 | 1.0001 | 15557.251 | 1716 | 0.600 |
| `c.native.march-native` | ok | 10 | 15560.522 | 15543.542 | 15654.452 | 1.0003 | 15559.516 | 1814 | 0.647 |
| `rust.native` | ok | 10 | 15582.795 | 15540.825 | 15634.501 | 1.0017 | 15581.777 | 2144 | 0.768 |
| `rust.native.march-native` | ok | 10 | 15559.239 | 15539.894 | 15649.909 | 1.0002 | 15558.403 | 2090 | 0.863 |
| `nurl.wasm.wasmtime` | ok | 10 | 15615.836 | 15566.638 | 15702.433 | 1.0039 | 15633.504 | 40858 | 7.145 |
| `nurl.wasm.nwasm` | ok | 10 | 15556.048 | 15546.705 | 15641.240 | 1.0000 | 15554.942 | 4398 | 1.739 |
| `c.wasm.wasmtime` | ok | 10 | 15582.597 | 15562.046 | 15625.087 | 1.0017 | 15594.297 | 40484 | 4.253 |
| `c.wasm.nwasm` | ok | 10 | 15565.748 | 15548.987 | 15611.684 | 1.0006 | 15564.618 | 6322 | 1.515 |
| `rust.wasm.wasmtime` | ok | 10 | 15594.127 | 15566.100 | 15667.965 | 1.0025 | 15646.135 | 43692 | 24.003 |
| `rust.wasm.nwasm` | ok | 10 | 15569.798 | 15553.382 | 15619.810 | 1.0009 | 15568.947 | 6924 | 2.967 |

### `packet_classifier`

25M unpredictable branches. Part 15 (`amd-avx2-vaes-sha-adx`). Output: `3803536411`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 27227.492 | 27205.784 | 27256.520 | 1.1662 | 27225.664 | 1402 | 0.742 |
| `nurl.native.dispatch-off` | ok | 10 | 27228.751 | 27209.975 | 27248.297 | 1.1663 | 27226.463 | 1402 | 0.762 |
| `nurl.native.march-native` | ok | 10 | 27232.020 | 27209.980 | 27252.927 | 1.1664 | 27230.346 | 1402 | 0.785 |
| `c.native` | ok | 10 | 27219.358 | 27200.683 | 27231.787 | 1.1659 | 27217.440 | 1816 | 0.772 |
| `c.native.march-native` | ok | 10 | 27228.541 | 27202.334 | 27243.315 | 1.1663 | 27226.404 | 1708 | 0.785 |
| `rust.native` | ok | 10 | 27213.665 | 27205.210 | 27238.895 | 1.1656 | 27211.809 | 2106 | 1.020 |
| `rust.native.march-native` | ok | 10 | 27223.461 | 27206.652 | 27301.362 | 1.1661 | 27221.881 | 2136 | 1.041 |
| `nurl.wasm.wasmtime` | ok | 10 | 25311.351 | 25295.308 | 25338.057 | 1.0842 | 25332.850 | 40954 | 11.052 |
| `nurl.wasm.nwasm` | ok | 10 | 23348.757 | 23335.080 | 23391.698 | 1.0001 | 23346.276 | 4400 | 2.483 |
| `c.wasm.wasmtime` | ok | 10 | 25315.105 | 25292.551 | 25337.368 | 1.0843 | 25332.326 | 43364 | 5.407 |
| `c.wasm.nwasm` | ok | 10 | 23349.014 | 23326.245 | 23379.146 | 1.0001 | 23346.905 | 6310 | 3.250 |
| `rust.wasm.wasmtime` | ok | 10 | 25314.506 | 25297.677 | 25347.397 | 1.0843 | 25390.564 | 41822 | 32.918 |
| `rust.wasm.nwasm` | ok | 10 | 23346.504 | 23328.854 | 23370.237 | 1.0000 | 23344.794 | 6974 | 4.436 |

### `ring_write`

20M ring-buffer stores. Part 19 (`amd-avx512ifma-vaes-sha-adx`). Output: `3174345333472594499`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 13614.824 | 13464.475 | 14001.981 | 1.0076 | 13614.280 | 1388 | 0.578 |
| `nurl.native.dispatch-off` | ok | 10 | 13573.261 | 13468.670 | 14085.307 | 1.0045 | 13572.886 | 1414 | 0.555 |
| `nurl.native.march-native` | ok | 10 | 13594.637 | 13453.070 | 13870.121 | 1.0061 | 13594.189 | 1400 | 0.595 |
| `c.native` | ok | 10 | 13580.979 | 13451.235 | 14073.870 | 1.0051 | 13580.430 | 1704 | 0.621 |
| `c.native.march-native` | ok | 10 | 13512.656 | 13437.984 | 14011.713 | 1.0000 | 13512.211 | 1824 | 0.636 |
| `rust.native` | ok | 10 | 13606.450 | 13460.999 | 14131.587 | 1.0069 | 13605.824 | 2140 | 0.781 |
| `rust.native.march-native` | ok | 10 | 13563.489 | 13477.986 | 13874.163 | 1.0038 | 13562.982 | 2062 | 0.805 |
| `nurl.wasm.wasmtime` | ok | 10 | 15793.193 | 15701.640 | 16351.952 | 1.1688 | 15809.403 | 40878 | 6.985 |
| `nurl.wasm.nwasm` | ok | 10 | 13670.395 | 13447.527 | 14022.050 | 1.0117 | 13669.826 | 4400 | 1.860 |
| `c.wasm.wasmtime` | ok | 10 | 15895.525 | 15698.420 | 16396.233 | 1.1763 | 15905.898 | 40622 | 4.327 |
| `c.wasm.nwasm` | ok | 10 | 13636.100 | 13467.885 | 14056.252 | 1.0091 | 13635.539 | 6274 | 1.428 |
| `rust.wasm.wasmtime` | ok | 10 | 15775.820 | 15713.890 | 16579.203 | 1.1675 | 15817.845 | 40436 | 21.400 |
| `rust.wasm.nwasm` | ok | 10 | 13635.030 | 13460.746 | 14214.273 | 1.0091 | 13633.257 | 6930 | 2.798 |

### `histogram_bins`

20M binned increments. Part 10 (`amd-avx512ifma-vaes-sha-adx`). Output: `7982487919`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 14024.282 | 13836.759 | 14170.701 | 1.0033 | 14023.868 | 1416 | 0.619 |
| `nurl.native.dispatch-off` | ok | 10 | 13978.822 | 13756.061 | 14155.161 | 1.0000 | 13978.082 | 1388 | 0.594 |
| `nurl.native.march-native` | ok | 10 | 14010.515 | 13851.886 | 14168.646 | 1.0023 | 14010.040 | 1402 | 0.601 |
| `c.native` | ok | 10 | 14088.799 | 13666.244 | 14224.318 | 1.0079 | 14088.019 | 1712 | 0.635 |
| `c.native.march-native` | ok | 10 | 14129.948 | 13742.497 | 14307.781 | 1.0108 | 14129.431 | 1756 | 0.671 |
| `rust.native` | ok | 10 | 14072.672 | 13819.357 | 14177.279 | 1.0067 | 14072.322 | 2124 | 0.852 |
| `rust.native.march-native` | ok | 10 | 14050.881 | 13893.130 | 14235.762 | 1.0052 | 14049.336 | 2134 | 0.830 |
| `nurl.wasm.wasmtime` | ok | 10 | 16454.480 | 16102.188 | 16498.994 | 1.1771 | 16468.312 | 42560 | 6.765 |
| `nurl.wasm.nwasm` | ok | 10 | 14087.651 | 13854.333 | 14222.864 | 1.0078 | 14087.417 | 4420 | 2.088 |
| `c.wasm.wasmtime` | ok | 10 | 16638.474 | 16410.246 | 16765.321 | 1.1903 | 16650.575 | 43264 | 4.702 |
| `c.wasm.nwasm` | ok | 10 | 14079.700 | 13701.008 | 14208.724 | 1.0072 | 14077.285 | 6420 | 1.566 |
| `rust.wasm.wasmtime` | ok | 10 | 16488.831 | 16276.310 | 16711.043 | 1.1796 | 16533.717 | 43644 | 22.776 |
| `rust.wasm.nwasm` | ok | 10 | 14040.379 | 13608.402 | 14265.753 | 1.0044 | 14040.067 | 6956 | 2.742 |

### `prefix_scan`

1M 16-wide prefix scans. Part 18 (`amd-avx512ifma-vaes-sha-adx`). Output: `3395853589`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 8816.543 | 8809.265 | 8851.871 | 3.2174 | 8815.995 | 1416 | 0.618 |
| `nurl.native.dispatch-off` | ok | 10 | 8817.131 | 8807.434 | 8831.964 | 3.2176 | 8816.777 | 1416 | 0.602 |
| `nurl.native.march-native` | ok | 10 | 8785.076 | 8781.157 | 8862.360 | 3.2059 | 8784.682 | 1416 | 0.628 |
| `c.native` | ok | 10 | 8822.160 | 8808.823 | 8850.361 | 3.2195 | 8821.683 | 1780 | 0.662 |
| `c.native.march-native` | ok | 10 | 8795.736 | 8792.654 | 8803.277 | 3.2098 | 8795.318 | 1788 | 0.668 |
| `rust.native` | ok | 10 | 8815.187 | 8807.318 | 8826.966 | 3.2169 | 8814.604 | 2040 | 0.823 |
| `rust.native.march-native` | ok | 10 | 8787.737 | 8782.316 | 8802.216 | 3.2069 | 8787.188 | 2178 | 0.869 |
| `nurl.wasm.wasmtime` | ok | 10 | 3717.508 | 3709.811 | 3738.275 | 1.3566 | 3736.308 | 43124 | 7.815 |
| `nurl.wasm.nwasm` | ok | 10 | 2740.247 | 2735.009 | 2746.118 | 1.0000 | 2739.922 | 4418 | 2.113 |
| `c.wasm.wasmtime` | ok | 10 | 3624.157 | 3608.653 | 3648.494 | 1.3226 | 3637.661 | 42172 | 4.764 |
| `c.wasm.nwasm` | ok | 10 | 3616.142 | 3609.727 | 3644.934 | 1.3196 | 3615.362 | 6310 | 1.634 |
| `rust.wasm.wasmtime` | ok | 10 | 3725.368 | 3711.975 | 3740.150 | 1.3595 | 3781.594 | 40396 | 25.964 |
| `rust.wasm.nwasm` | ok | 10 | 2746.330 | 2737.015 | 2759.855 | 1.0022 | 2746.013 | 7002 | 3.067 |

### `binary_search`

5M lower-bound searches. Part 0 (`amd-avx512ifma-vaes-sha-adx`). Output: `904118933`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 6831.277 | 6763.206 | 7188.853 | 1.0288 | 6830.721 | 1414 | 0.637 |
| `nurl.native.dispatch-off` | ok | 10 | 6843.461 | 6736.580 | 7000.613 | 1.0307 | 6842.993 | 1416 | 0.614 |
| `nurl.native.march-native` | ok | 10 | 6699.606 | 6517.444 | 6796.605 | 1.0090 | 6699.146 | 1416 | 0.590 |
| `c.native` | ok | 10 | 6881.119 | 6761.711 | 7119.083 | 1.0363 | 6880.581 | 1810 | 0.636 |
| `c.native.march-native` | ok | 10 | 6639.827 | 6512.078 | 6848.329 | 1.0000 | 6638.784 | 1706 | 0.634 |
| `rust.native` | ok | 10 | 7247.860 | 7125.783 | 7433.354 | 1.0916 | 7247.172 | 2166 | 0.829 |
| `rust.native.march-native` | ok | 10 | 7083.285 | 6961.396 | 7322.836 | 1.0668 | 7082.348 | 2158 | 0.860 |
| `nurl.wasm.wasmtime` | ok | 10 | 20333.074 | 19846.541 | 20823.764 | 3.0623 | 20348.919 | 44270 | 6.699 |
| `nurl.wasm.nwasm` | ok | 10 | 16980.008 | 16721.173 | 17213.418 | 2.5573 | 16978.535 | 4392 | 2.056 |
| `c.wasm.wasmtime` | ok | 10 | 21649.803 | 21424.011 | 22030.105 | 3.2606 | 21659.158 | 42776 | 4.818 |
| `c.wasm.nwasm` | ok | 10 | 18122.707 | 17604.199 | 18715.322 | 2.7294 | 18121.694 | 6290 | 1.510 |
| `rust.wasm.wasmtime` | ok | 10 | 20549.037 | 20102.178 | 20965.825 | 3.0948 | 20591.826 | 43070 | 21.544 |
| `rust.wasm.nwasm` | ok | 10 | 17897.789 | 17479.418 | 18345.935 | 2.6955 | 17896.769 | 7002 | 2.997 |

### `sort_window`

2M 8-element bubble sorts. Part 23 (`amd-avx512ifma-vaes-sha-adx`). Output: `3475051954`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 9865.397 | 9587.636 | 9987.916 | 1.0744 | 9864.519 | 1414 | 0.594 |
| `nurl.native.dispatch-off` | ok | 10 | 9893.932 | 9825.289 | 10055.520 | 1.0775 | 9893.322 | 1414 | 0.580 |
| `nurl.native.march-native` | ok | 10 | 9794.183 | 9637.985 | 9994.728 | 1.0666 | 9793.553 | 1400 | 0.607 |
| `c.native` | ok | 10 | 22719.296 | 22119.422 | 23124.188 | 2.4743 | 22717.694 | 1700 | 0.674 |
| `c.native.march-native` | ok | 10 | 24912.022 | 24499.910 | 25273.993 | 2.7131 | 24910.323 | 1822 | 0.631 |
| `rust.native` | ok | 10 | 9711.107 | 9513.935 | 9914.850 | 1.0576 | 9710.536 | 2166 | 0.830 |
| `rust.native.march-native` | ok | 10 | 9738.228 | 9487.565 | 9918.693 | 1.0605 | 9737.512 | 2150 | 0.869 |
| `nurl.wasm.wasmtime` | ok | 10 | 10692.366 | 10534.025 | 10994.241 | 1.1645 | 10708.292 | 43056 | 7.220 |
| `nurl.wasm.nwasm` | ok | 10 | 10041.065 | 9874.706 | 10189.856 | 1.0935 | 10040.153 | 4396 | 1.949 |
| `c.wasm.wasmtime` | ok | 10 | 9586.038 | 9363.639 | 9733.936 | 1.0440 | 9596.685 | 43818 | 4.468 |
| `c.wasm.nwasm` | ok | 10 | 9182.276 | 8864.846 | 9284.960 | 1.0000 | 9181.815 | 6316 | 1.520 |
| `rust.wasm.wasmtime` | ok | 10 | 9574.512 | 9273.846 | 9660.734 | 1.0427 | 9617.486 | 40682 | 21.862 |
| `rust.wasm.nwasm` | ok | 10 | 9228.774 | 8903.843 | 9348.784 | 1.0051 | 9227.662 | 6998 | 2.797 |

### `bloom_filter`

4M Bloom-filter queries. Part 2 (`intel-avx512ifma-vaes-sha-adx`). Output: `1176287396`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 5194.918 | 5169.733 | 5245.983 | 1.3266 | 5194.513 | 1414 | 0.719 |
| `nurl.native.dispatch-off` | ok | 10 | 5195.530 | 5165.391 | 5233.730 | 1.3268 | 5195.136 | 1416 | 0.705 |
| `nurl.native.march-native` | ok | 10 | 6127.040 | 6098.724 | 6145.210 | 1.5647 | 6126.381 | 1414 | 0.708 |
| `c.native` | ok | 10 | 5191.786 | 5163.930 | 5211.318 | 1.3258 | 5191.236 | 1808 | 0.588 |
| `c.native.march-native` | ok | 10 | 5772.056 | 5737.486 | 5789.103 | 1.4740 | 5771.529 | 1820 | 0.705 |
| `rust.native` | ok | 10 | 5189.159 | 5158.785 | 5207.458 | 1.3252 | 5188.578 | 2166 | 0.874 |
| `rust.native.march-native` | ok | 10 | 5061.499 | 5035.637 | 5078.268 | 1.2926 | 5060.973 | 2148 | 0.849 |
| `nurl.wasm.wasmtime` | ok | 10 | 5209.540 | 5185.535 | 5239.106 | 1.3304 | 5227.737 | 43284 | 7.371 |
| `nurl.wasm.nwasm` | ok | 10 | 3915.861 | 3883.494 | 3928.397 | 1.0000 | 3915.416 | 4362 | 1.845 |
| `c.wasm.wasmtime` | ok | 10 | 4553.599 | 4531.235 | 4583.326 | 1.1629 | 4566.431 | 42772 | 4.537 |
| `c.wasm.nwasm` | ok | 10 | 4190.433 | 4166.977 | 4211.954 | 1.0701 | 4189.961 | 6306 | 1.494 |
| `rust.wasm.wasmtime` | ok | 10 | 4565.625 | 4545.795 | 4603.774 | 1.1659 | 4617.618 | 43222 | 25.042 |
| `rust.wasm.nwasm` | ok | 10 | 3985.387 | 3966.695 | 4008.247 | 1.0178 | 3984.927 | 6968 | 2.704 |

### `hash_join`

5M hash-table probes. Part 9 (`amd-avx512ifma-vaes-sha-adx`). Output: `0`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 7379.088 | 7218.545 | 7502.181 | 1.0000 | 7378.491 | 1388 | 0.596 |
| `nurl.native.dispatch-off` | ok | 10 | 7390.474 | 7113.538 | 7819.421 | 1.0015 | 7390.035 | 1422 | 0.588 |
| `nurl.native.march-native` | ok | 10 | 9057.204 | 8574.596 | 9629.249 | 1.2274 | 9056.635 | 1420 | 0.603 |
| `c.native` | ok | 10 | 8567.575 | 8277.115 | 8965.570 | 1.1611 | 8566.950 | 1800 | 0.648 |
| `c.native.march-native` | ok | 10 | 8618.558 | 8230.819 | 8799.968 | 1.1680 | 8618.015 | 1796 | 0.599 |
| `rust.native` | ok | 10 | 8587.301 | 8431.786 | 9108.097 | 1.1637 | 8586.555 | 2162 | 0.844 |
| `rust.native.march-native` | ok | 10 | 8701.730 | 8378.875 | 9252.668 | 1.1792 | 8698.910 | 2206 | 0.869 |
| `nurl.wasm.wasmtime` | ok | 10 | 11993.607 | 11839.368 | 12552.728 | 1.6254 | 12009.847 | 43706 | 7.357 |
| `nurl.wasm.nwasm` | ok | 10 | 11804.654 | 11218.958 | 12114.531 | 1.5997 | 11803.890 | 4660 | 1.927 |
| `c.wasm.wasmtime` | ok | 10 | 11615.923 | 11005.929 | 12056.465 | 1.5742 | 11625.522 | 43888 | 4.494 |
| `c.wasm.nwasm` | ok | 10 | 12185.070 | 11909.626 | 12837.695 | 1.6513 | 12184.153 | 6414 | 1.517 |
| `rust.wasm.wasmtime` | ok | 10 | 12253.163 | 11906.860 | 12755.401 | 1.6605 | 12297.093 | 43856 | 21.246 |
| `rust.wasm.nwasm` | ok | 10 | 12036.320 | 11723.241 | 12581.963 | 1.6311 | 12035.439 | 7016 | 3.125 |

### `sieve`

Sieve of Eratosthenes to 10M. Part 22 (`amd-avx512ifma-vaes-sha-adx`). Output: `332289500`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 5245.261 | 5082.840 | 5446.905 | 1.2619 | 5244.466 | 11272 | 0.706 |
| `nurl.native.dispatch-off` | ok | 10 | 5192.150 | 5063.989 | 5408.455 | 1.2492 | 5191.538 | 11116 | 0.683 |
| `nurl.native.march-native` | ok | 10 | 4218.942 | 4075.532 | 4437.430 | 1.0150 | 4218.359 | 11194 | 0.669 |
| `c.native` | ok | 10 | 5341.725 | 5085.911 | 5445.270 | 1.2851 | 5340.855 | 11516 | 0.689 |
| `c.native.march-native` | ok | 10 | 4180.208 | 4074.216 | 4470.182 | 1.0057 | 4179.638 | 11486 | 0.739 |
| `rust.native` | ok | 10 | 5270.275 | 5093.697 | 5474.830 | 1.2680 | 5268.500 | 11832 | 0.897 |
| `rust.native.march-native` | ok | 10 | 4156.518 | 4044.705 | 4342.936 | 1.0000 | 4155.752 | 11830 | 1.010 |
| `nurl.wasm.wasmtime` | ok | 10 | 5858.898 | 5675.329 | 6049.368 | 1.4096 | 5878.648 | 50764 | 7.608 |
| `nurl.wasm.nwasm` | ok | 10 | 5529.902 | 5359.338 | 5724.336 | 1.3304 | 5529.148 | 14214 | 2.102 |
| `c.wasm.wasmtime` | ok | 10 | 5992.250 | 5801.684 | 6312.711 | 1.4417 | 6002.209 | 50360 | 4.700 |
| `c.wasm.nwasm` | ok | 10 | 5969.662 | 5810.371 | 6079.940 | 1.4362 | 5968.686 | 16144 | 2.180 |
| `rust.wasm.wasmtime` | ok | 10 | 5937.177 | 5746.330 | 6118.037 | 1.4284 | 5981.026 | 52902 | 21.558 |
| `rust.wasm.nwasm` | ok | 10 | 5772.555 | 5531.766 | 5935.186 | 1.3888 | 5771.817 | 16666 | 2.973 |

### `fib`

Recursive fib(35). Part 8 (`amd-avx2-vaes-sha-adx`). Output: `4613732500`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 15692.054 | 15672.133 | 15698.083 | 1.1491 | 15690.587 | 1416 | 0.755 |
| `nurl.native.dispatch-off` | ok | 10 | 15688.883 | 15676.897 | 15700.929 | 1.1489 | 15687.507 | 1416 | 0.753 |
| `nurl.native.march-native` | ok | 10 | 15684.084 | 15676.342 | 15694.665 | 1.1485 | 15682.367 | 1416 | 0.755 |
| `c.native` | ok | 10 | 13659.247 | 13643.746 | 13681.523 | 1.0002 | 13658.190 | 1702 | 0.820 |
| `c.native.march-native` | ok | 10 | 13656.031 | 13646.307 | 13680.837 | 1.0000 | 13654.796 | 1794 | 0.821 |
| `rust.native` | ok | 10 | 15661.497 | 15651.471 | 15679.815 | 1.1469 | 15660.363 | 2078 | 1.035 |
| `rust.native.march-native` | ok | 10 | 15664.079 | 15645.899 | 15680.962 | 1.1470 | 15662.979 | 2152 | 1.025 |
| `nurl.wasm.wasmtime` | ok | 10 | 21619.577 | 21589.249 | 21682.141 | 1.5832 | 21642.822 | 43138 | 9.585 |
| `nurl.wasm.nwasm` | ok | 10 | 15161.320 | 15132.207 | 15244.518 | 1.1102 | 15159.066 | 4384 | 2.721 |
| `c.wasm.wasmtime` | ok | 10 | 20560.527 | 20530.053 | 21490.661 | 1.5056 | 20576.524 | 40574 | 5.770 |
| `c.wasm.nwasm` | ok | 10 | 15163.065 | 15148.701 | 15182.763 | 1.1104 | 15161.705 | 6284 | 2.012 |
| `rust.wasm.wasmtime` | ok | 10 | 20012.427 | 19988.127 | 20085.449 | 1.4655 | 20084.488 | 41714 | 32.433 |
| `rust.wasm.nwasm` | ok | 10 | 14697.944 | 14679.073 | 14706.723 | 1.0763 | 14696.097 | 6916 | 3.731 |

### `collatz`

Longest Collatz chain below 100k. Part 5 (`intel-avx512ifma-vaes-sha-adx`). Output: `744`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 10768.937 | 10483.272 | 11101.798 | 1.0398 | 10768.415 | 1416 | 0.647 |
| `nurl.native.dispatch-off` | ok | 10 | 10781.366 | 10645.992 | 10832.954 | 1.0410 | 10781.567 | 1388 | 0.639 |
| `nurl.native.march-native` | ok | 10 | 10356.544 | 10218.294 | 10529.448 | 1.0000 | 10356.039 | 1400 | 0.598 |
| `c.native` | ok | 10 | 10785.960 | 10575.529 | 10981.033 | 1.0415 | 10785.614 | 1804 | 0.601 |
| `c.native.march-native` | ok | 10 | 10366.763 | 10225.457 | 10595.273 | 1.0010 | 10366.693 | 1798 | 0.647 |
| `rust.native` | ok | 10 | 10773.878 | 10544.266 | 10943.274 | 1.0403 | 10772.831 | 2036 | 0.739 |
| `rust.native.march-native` | ok | 10 | 10371.159 | 10245.438 | 10665.812 | 1.0014 | 10370.698 | 2156 | 0.816 |
| `nurl.wasm.wasmtime` | ok | 10 | 13450.354 | 13054.651 | 13617.448 | 1.2987 | 13473.738 | 42742 | 9.310 |
| `nurl.wasm.nwasm` | ok | 10 | 12605.322 | 12356.924 | 13094.688 | 1.2171 | 12605.183 | 4384 | 2.407 |
| `c.wasm.wasmtime` | ok | 10 | 13430.263 | 13292.031 | 13689.217 | 1.2968 | 13444.057 | 42974 | 4.811 |
| `c.wasm.nwasm` | ok | 10 | 12148.514 | 11965.622 | 12414.136 | 1.1730 | 12148.251 | 6310 | 1.595 |
| `rust.wasm.wasmtime` | ok | 10 | 13548.449 | 13216.850 | 13854.676 | 1.3082 | 13614.008 | 41956 | 28.500 |
| `rust.wasm.nwasm` | ok | 10 | 11948.924 | 11802.864 | 12199.382 | 1.1538 | 11948.452 | 6876 | 3.213 |

### `matmul`

256x256 integer matrix product. Part 13 (`amd-avx512ifma-vaes-sha-adx`). Output: `196607939`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 16868.508 | 16514.363 | 17196.388 | 1.8388 | 16867.262 | 2952 | 0.603 |
| `nurl.native.dispatch-off` | ok | 10 | 16894.848 | 16577.424 | 17187.779 | 1.8417 | 16893.446 | 2950 | 0.598 |
| `nurl.native.march-native` | ok | 10 | 18010.032 | 17988.332 | 18042.818 | 1.9633 | 18008.017 | 2956 | 0.603 |
| `c.native` | ok | 10 | 16857.130 | 16430.122 | 17126.719 | 1.8376 | 16855.547 | 3346 | 0.689 |
| `c.native.march-native` | ok | 10 | 18016.549 | 17982.963 | 18042.387 | 1.9640 | 18014.550 | 3322 | 0.648 |
| `rust.native` | ok | 10 | 16989.566 | 16720.570 | 17420.184 | 1.8520 | 16987.176 | 3596 | 0.828 |
| `rust.native.march-native` | ok | 10 | 18020.488 | 17997.651 | 18036.940 | 1.9644 | 18018.726 | 3676 | 0.840 |
| `nurl.wasm.wasmtime` | ok | 10 | 14583.040 | 14570.737 | 14659.898 | 1.5897 | 14601.561 | 42598 | 8.320 |
| `nurl.wasm.nwasm` | ok | 10 | 12698.992 | 12386.086 | 12975.518 | 1.3843 | 12697.973 | 6006 | 2.181 |
| `c.wasm.wasmtime` | ok | 10 | 11894.258 | 11614.585 | 12016.490 | 1.2966 | 11907.078 | 42064 | 4.770 |
| `c.wasm.nwasm` | ok | 10 | 9645.488 | 8676.990 | 9910.600 | 1.0515 | 9644.519 | 7946 | 1.663 |
| `rust.wasm.wasmtime` | ok | 10 | 11787.683 | 10990.916 | 12014.277 | 1.2850 | 11846.892 | 45102 | 25.879 |
| `rust.wasm.nwasm` | ok | 10 | 9173.470 | 8477.912 | 9376.947 | 1.0000 | 9171.558 | 8442 | 3.277 |

### `json_parse`

20 parses of a 64 KB document. Part 11 (`intel-avx512ifma-vaes-sha-adx`). Output: `10000`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 1389.294 | 1375.037 | 1400.358 | 1.0003 | 1389.084 | 2080 | 0.699 |
| `nurl.native.dispatch-off` | ok | 10 | 1388.931 | 1379.252 | 1433.531 | 1.0000 | 1388.735 | 2080 | 0.692 |
| `nurl.native.march-native` | ok | 10 | 1400.800 | 1386.797 | 1445.632 | 1.0085 | 1400.588 | 2080 | 0.685 |
| `c.native` | ok | 10 | 2916.462 | 2905.959 | 2930.452 | 2.0998 | 2916.091 | 2224 | 0.654 |
| `c.native.march-native` | ok | 10 | 2925.975 | 2897.777 | 2938.854 | 2.1066 | 2925.671 | 2224 | 0.650 |
| `rust.native` | ok | 10 | 4117.417 | 4100.995 | 4142.031 | 2.9644 | 4117.122 | 2766 | 0.748 |
| `rust.native.march-native` | ok | 10 | 4109.663 | 4093.402 | 4191.182 | 2.9589 | 4109.289 | 2768 | 0.850 |
| `nurl.wasm.wasmtime` | ok | 10 | 3642.903 | 3631.547 | 3676.058 | 2.6228 | 3686.734 | 45788 | 7.271 |
| `nurl.wasm.nwasm` | ok | 10 | 3611.368 | 3598.590 | 3646.852 | 2.6001 | 3611.008 | 6512 | 1.735 |
| `c.wasm.wasmtime` | ok | 10 | 2354.280 | 2343.954 | 2359.177 | 1.6950 | 2380.948 | 43596 | 4.319 |
| `c.wasm.nwasm` | ok | 10 | 1738.248 | 1718.482 | 1753.478 | 1.2515 | 1737.962 | 7324 | 1.535 |
| `rust.wasm.wasmtime` | ok | 10 | 3381.873 | 3364.410 | 3534.070 | 2.4349 | 3457.069 | 44502 | 24.063 |
| `rust.wasm.nwasm` | ok | 10 | 3532.064 | 3497.895 | 3599.628 | 2.5430 | 3531.782 | 7876 | 2.640 |

### `nbody`

500k n-body integration steps. Part 14 (`amd-avx512ifma-vaes-sha-adx`). Output: `4595257639126130921`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 11664.510 | 11553.540 | 12240.998 | 1.0715 | 11663.755 | 1414 | 0.563 |
| `nurl.native.dispatch-off` | ok | 10 | 11612.950 | 11528.916 | 12157.385 | 1.0667 | 11612.104 | 1416 | 0.573 |
| `nurl.native.march-native` | ok | 10 | 11875.316 | 11767.054 | 11988.436 | 1.0908 | 11873.283 | 1412 | 0.578 |
| `c.native` | ok | 10 | 12612.359 | 12577.376 | 13333.462 | 1.1586 | 12611.565 | 1714 | 0.605 |
| `c.native.march-native` | ok | 10 | 13559.842 | 13466.556 | 13891.442 | 1.2456 | 13558.958 | 1716 | 0.608 |
| `rust.native` | ok | 10 | 10886.315 | 10796.514 | 11021.625 | 1.0000 | 10885.487 | 2162 | 0.799 |
| `rust.native.march-native` | ok | 10 | 11826.961 | 11720.881 | 12122.750 | 1.0864 | 11826.201 | 2128 | 0.798 |
| `nurl.wasm.wasmtime` | ok | 10 | 11231.577 | 11096.418 | 11964.254 | 1.0317 | 11246.879 | 40980 | 8.033 |
| `nurl.wasm.nwasm` | ok | 10 | 11503.400 | 11358.941 | 12539.805 | 1.0567 | 11502.178 | 4516 | 2.013 |
| `c.wasm.wasmtime` | ok | 10 | 11112.300 | 11047.816 | 11270.732 | 1.0208 | 11120.374 | 41778 | 4.262 |
| `c.wasm.nwasm` | ok | 10 | 11454.909 | 11383.342 | 12283.974 | 1.0522 | 11453.999 | 6348 | 1.482 |
| `rust.wasm.wasmtime` | ok | 10 | 11050.879 | 10964.285 | 11663.389 | 1.0151 | 11092.064 | 40698 | 20.157 |
| `rust.wasm.nwasm` | ok | 10 | 11643.089 | 11609.690 | 12304.968 | 1.0695 | 11642.377 | 6960 | 2.893 |

### `safe_record_array`

10M by-value record updates in a Vec. Part 20 (`amd-avx512ifma-vaes-sha-adx`). Output: `493282795038660272`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 23727.534 | 23715.904 | 23747.093 | 1.0820 | 23725.755 | 1520 | 0.604 |
| `nurl.native.dispatch-off` | ok | 10 | 23725.878 | 23720.785 | 23851.631 | 1.0819 | 23724.442 | 1520 | 0.590 |
| `nurl.native.march-native` | ok | 10 | 21929.403 | 21917.200 | 21973.373 | 1.0000 | 21927.725 | 1558 | 0.600 |
| `c.native` | ok | 10 | 22708.716 | 22698.023 | 22795.995 | 1.0355 | 22707.068 | 1816 | 0.635 |
| `c.native.march-native` | ok | 10 | 22483.183 | 22474.957 | 22489.807 | 1.0253 | 22481.631 | 1884 | 0.652 |
| `rust.native` | ok | 10 | 27366.199 | 27347.393 | 27706.174 | 1.2479 | 27363.490 | 2234 | 0.821 |
| `rust.native.march-native` | ok | 10 | 28601.648 | 28226.383 | 52098.934 | 1.3043 | 28600.052 | 2266 | 0.830 |
| `nurl.wasm.wasmtime` | ok | 10 | 31305.502 | 31044.974 | 31437.130 | 1.4276 | 31336.597 | 43826 | 8.161 |
| `nurl.wasm.nwasm` | ok | 10 | 31729.605 | 31524.519 | 31874.475 | 1.4469 | 31726.934 | 4714 | 2.147 |
| `c.wasm.wasmtime` | ok | 10 | 28729.878 | 28583.672 | 28922.011 | 1.3101 | 28742.050 | 42428 | 4.472 |
| `c.wasm.nwasm` | ok | 10 | 30193.028 | 29929.921 | 30842.512 | 1.3768 | 30190.877 | 6560 | 1.604 |
| `rust.wasm.wasmtime` | ok | 10 | 28378.926 | 28196.974 | 28460.242 | 1.2941 | 28435.204 | 40652 | 25.042 |
| `rust.wasm.nwasm` | ok | 10 | 30188.128 | 29972.407 | 30456.230 | 1.3766 | 30185.002 | 7066 | 3.109 |

### `payload_state_machine`

10M events through an enum/result state machine. Part 16 (`intel-avx512ifma-vaes-sha-adx`). Output: `5347458162351205441`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 31116.943 | 31034.588 | 31283.903 | 1.0378 | 31115.493 | 1408 | 0.712 |
| `nurl.native.dispatch-off` | ok | 10 | 31189.759 | 31023.487 | 31308.723 | 1.0402 | 31188.264 | 1408 | 0.684 |
| `nurl.native.march-native` | ok | 10 | 31127.823 | 31036.078 | 31308.637 | 1.0381 | 31126.052 | 1428 | 0.706 |
| `c.native` | ok | 10 | 32010.697 | 31916.082 | 32104.034 | 1.0676 | 32009.645 | 1710 | 0.588 |
| `c.native.march-native` | ok | 10 | 32010.476 | 31878.428 | 32211.043 | 1.0676 | 32008.726 | 1718 | 0.651 |
| `rust.native` | ok | 10 | 29984.211 | 29931.152 | 30173.603 | 1.0000 | 29982.573 | 2164 | 0.750 |
| `rust.native.march-native` | ok | 10 | 30030.436 | 29976.944 | 30121.775 | 1.0015 | 30029.219 | 2180 | 0.863 |
| `nurl.wasm.wasmtime` | ok | 10 | 76980.873 | 76718.506 | 77360.444 | 2.5674 | 77006.475 | 43640 | 7.140 |
| `nurl.wasm.nwasm` | ok | 10 | 73108.554 | 72975.506 | 73584.766 | 2.4382 | 73104.964 | 4642 | 1.776 |
| `c.wasm.wasmtime` | ok | 10 | 51513.699 | 51464.095 | 51733.405 | 1.7180 | 51525.682 | 40268 | 4.404 |
| `c.wasm.nwasm` | ok | 10 | 46474.605 | 46419.923 | 46850.790 | 1.5500 | 46472.536 | 6422 | 1.461 |
| `rust.wasm.wasmtime` | ok | 10 | 48472.249 | 48363.256 | 48782.163 | 1.6166 | 48524.141 | 40658 | 24.587 |
| `rust.wasm.nwasm` | ok | 10 | 49856.712 | 49701.634 | 50071.354 | 1.6628 | 49853.929 | 6822 | 2.780 |

### `captured_closure_queue`

10M calls through a queue of 16 closures. Part 3 (`amd-avx512ifma-vaes-sha-adx`). Output: `7807778943232562778`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 40885.114 | 37994.931 | 45675.249 | 1.1765 | 40883.971 | 1412 | 0.671 |
| `nurl.native.dispatch-off` | ok | 10 | 39019.703 | 37621.213 | 44353.762 | 1.1228 | 39018.748 | 1416 | 0.629 |
| `nurl.native.march-native` | ok | 10 | 38606.797 | 37897.189 | 44907.528 | 1.1109 | 38605.202 | 1396 | 0.670 |
| `c.native` | ok | 10 | 35816.592 | 35298.236 | 40750.878 | 1.0306 | 35815.538 | 1816 | 0.656 |
| `c.native.march-native` | ok | 10 | 34752.789 | 33802.060 | 40177.458 | 1.0000 | 34751.260 | 1708 | 0.698 |
| `rust.native` | ok | 10 | 43476.462 | 41279.883 | 49150.508 | 1.2510 | 43475.027 | 2202 | 0.859 |
| `rust.native.march-native` | ok | 10 | 42920.861 | 41157.326 | 48313.039 | 1.2350 | 42918.827 | 2248 | 0.867 |
| `nurl.wasm.wasmtime` | ok | 10 | 61504.878 | 59089.920 | 64341.634 | 1.7698 | 61543.274 | 42712 | 9.684 |
| `nurl.wasm.nwasm` | ok | 10 | 78612.633 | 73997.179 | 88481.550 | 2.2621 | 78607.501 | 4804 | 2.217 |
| `c.wasm.wasmtime` | ok | 10 | 65161.355 | 60404.808 | 72086.835 | 1.8750 | 65178.873 | 41692 | 5.147 |
| `c.wasm.nwasm` | ok | 10 | 64674.866 | 61672.200 | 73709.205 | 1.8610 | 64671.351 | 6364 | 1.642 |
| `rust.wasm.wasmtime` | ok | 10 | 66718.706 | 64432.412 | 76169.460 | 1.9198 | 66778.488 | 40954 | 27.371 |
| `rust.wasm.nwasm` | ok | 10 | 75915.281 | 72402.561 | 87158.995 | 2.1844 | 75912.783 | 6858 | 3.210 |

### `dynamic_method_mix`

10M two-method calls on 64 trait objects. Part 7 (`amd-avx512ifma-vaes-sha-adx`). Output: `842230619483537169`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 47975.805 | 46701.531 | 49253.863 | 1.0345 | 47972.321 | 1392 | 0.612 |
| `nurl.native.dispatch-off` | ok | 10 | 47455.295 | 46038.545 | 49411.799 | 1.0233 | 47452.106 | 1412 | 0.579 |
| `nurl.native.march-native` | ok | 10 | 48748.230 | 46194.323 | 49882.840 | 1.0511 | 48744.974 | 1434 | 0.621 |
| `c.native` | ok | 10 | 46523.324 | 44799.687 | 48312.789 | 1.0032 | 46520.269 | 1828 | 0.619 |
| `c.native.march-native` | ok | 10 | 46376.509 | 45153.942 | 48473.972 | 1.0000 | 46373.580 | 1828 | 0.603 |
| `rust.native` | ok | 10 | 47119.914 | 46514.812 | 49350.681 | 1.0160 | 47116.024 | 2214 | 0.834 |
| `rust.native.march-native` | ok | 10 | 48369.785 | 46568.070 | 49472.196 | 1.0430 | 48367.010 | 2188 | 0.835 |
| `nurl.wasm.wasmtime` | ok | 10 | 68764.655 | 65756.457 | 71474.751 | 1.4827 | 68790.632 | 43688 | 7.300 |
| `nurl.wasm.nwasm` | ok | 10 | 79020.900 | 76604.671 | 81849.700 | 1.7039 | 79016.099 | 4798 | 1.924 |
| `c.wasm.wasmtime` | ok | 10 | 61986.797 | 59926.269 | 63377.263 | 1.3366 | 61997.451 | 44334 | 4.535 |
| `c.wasm.nwasm` | ok | 10 | 77479.238 | 74122.029 | 79902.830 | 1.6707 | 77475.215 | 6400 | 1.517 |
| `rust.wasm.wasmtime` | ok | 10 | 68301.794 | 66386.425 | 70651.081 | 1.4728 | 68342.035 | 43440 | 21.139 |
| `rust.wasm.nwasm` | ok | 10 | 78464.493 | 76821.558 | 80879.779 | 1.6919 | 78458.663 | 6976 | 2.764 |

### `csv_table_pipeline`

4 parses + scans of a 100k-row RFC 4180 table. Part 6 (`amd-avx512ifma-vaes-sha-adx`). Output: `1111406597239007603`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 24539.447 | 24423.847 | 24706.498 | 1.0000 | 24536.825 | 21056 | 0.598 |
| `nurl.native.dispatch-off` | ok | 10 | 24558.704 | 24429.782 | 24658.095 | 1.0008 | 24555.551 | 21056 | 0.630 |
| `nurl.native.march-native` | ok | 10 | 24648.679 | 24591.654 | 24767.630 | 1.0045 | 24645.970 | 21056 | 0.618 |
| `c.native` | ok | 10 | 40552.198 | 39540.858 | 41461.072 | 1.6525 | 40548.413 | 24916 | 0.638 |
| `c.native.march-native` | ok | 10 | 37751.583 | 36777.089 | 38411.342 | 1.5384 | 37744.107 | 24854 | 0.677 |
| `rust.native` | ok | 10 | 25653.912 | 25499.785 | 25839.457 | 1.0454 | 25651.423 | 26506 | 0.829 |
| `rust.native.march-native` | ok | 10 | 25204.870 | 25122.946 | 25450.876 | 1.0271 | 25200.560 | 26490 | 0.840 |
| `nurl.wasm.wasmtime` | ok | 10 | 52494.624 | 52419.650 | 52859.189 | 2.1392 | 52551.062 | 68662 | 8.306 |
| `nurl.wasm.nwasm` | ok | 10 | 50410.703 | 50311.338 | 50704.948 | 2.0543 | 50406.261 | 25836 | 2.123 |
| `c.wasm.wasmtime` | ok | 10 | 47463.930 | 47340.125 | 47677.196 | 1.9342 | 47483.018 | 82452 | 4.864 |
| `c.wasm.nwasm` | ok | 10 | 46042.020 | 45849.931 | 46334.847 | 1.8762 | 46038.190 | 43154 | 1.600 |
| `rust.wasm.wasmtime` | ok | 10 | 39506.205 | 39473.437 | 39957.344 | 1.6099 | 39570.936 | 79636 | 25.829 |
| `rust.wasm.nwasm` | ok | 10 | 39132.285 | 38695.022 | 39540.008 | 1.5947 | 39126.681 | 42142 | 3.158 |

### `chacha20`

ChaCha20 over 16 MiB (RFC 8439). Part 4 (`amd-avx512ifma-vaes-sha-adx`). Output: `335126746446435994`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 1016.299 | 1015.117 | 1023.632 | 1.0000 | 1016.196 | 1576 | 0.539 |
| `nurl.native.dispatch-off` | ok | 10 | 5884.343 | 5881.485 | 5899.693 | 5.7900 | 5884.053 | 1576 | 0.525 |
| `nurl.native.march-native` | ok | 10 | 1035.346 | 1033.893 | 1061.125 | 1.0187 | 1035.239 | 1568 | 0.546 |
| `c.native` | ok | 10 | 8041.172 | 8033.542 | 8080.889 | 7.9122 | 8040.776 | 1828 | 0.563 |
| `c.native.march-native` | ok | 10 | 13411.449 | 13401.690 | 13448.986 | 13.1964 | 13410.792 | 1900 | 0.564 |
| `rust.native` | ok | 10 | 9186.725 | 9173.833 | 9195.206 | 9.0394 | 9186.302 | 2158 | 0.712 |
| `rust.native.march-native` | ok | 10 | 8201.306 | 8193.234 | 8217.326 | 8.0698 | 8200.845 | 2208 | 0.728 |
| `nurl.wasm.wasmtime` | ok | 10 | 11012.455 | 11002.880 | 11050.033 | 10.8358 | 11041.622 | 44650 | 6.841 |
| `nurl.wasm.nwasm` | ok | 10 | 10226.533 | 10203.139 | 10256.333 | 10.0625 | 10225.947 | 4810 | 1.832 |
| `c.wasm.wasmtime` | ok | 10 | 11352.374 | 11334.632 | 11366.384 | 11.1703 | 11362.272 | 40590 | 4.078 |
| `c.wasm.nwasm` | ok | 10 | 12395.033 | 12377.610 | 12426.291 | 12.1962 | 12394.448 | 6386 | 1.402 |
| `rust.wasm.wasmtime` | ok | 10 | 11385.469 | 11373.289 | 11418.298 | 11.2029 | 11422.950 | 43634 | 18.715 |
| `rust.wasm.nwasm` | ok | 10 | 12989.534 | 12978.843 | 13007.332 | 12.7812 | 12988.265 | 6990 | 2.499 |

### `poly1305`

Poly1305 MACs over 64 MiB (RFC 8439). Part 17 (`intel-avx512ifma-vaes-sha-adx`). Output: `617985324282525503`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 4362.487 | 4342.153 | 4409.809 | 1.0347 | 4362.132 | 1440 | 0.672 |
| `nurl.native.dispatch-off` | ok | 10 | 11719.159 | 11685.858 | 11752.003 | 2.7795 | 11718.522 | 1392 | 0.633 |
| `nurl.native.march-native` | ok | 10 | 4216.324 | 4199.062 | 4287.236 | 1.0000 | 4216.047 | 1414 | 0.662 |
| `c.native` | ok | 10 | 10829.138 | 10810.354 | 10879.468 | 2.5684 | 10828.579 | 1886 | 0.668 |
| `c.native.march-native` | ok | 10 | 11139.624 | 11118.365 | 11173.949 | 2.6420 | 11139.292 | 1952 | 0.700 |
| `rust.native` | ok | 10 | 10824.845 | 10809.063 | 10842.696 | 2.5674 | 10824.151 | 2172 | 0.828 |
| `rust.native.march-native` | ok | 10 | 11149.757 | 11122.825 | 11163.246 | 2.6444 | 11149.215 | 2154 | 0.849 |
| `nurl.wasm.wasmtime` | ok | 10 | 41813.292 | 41766.075 | 42000.402 | 9.9170 | 41852.173 | 42412 | 9.465 |
| `nurl.wasm.nwasm` | ok | 10 | 31012.349 | 30938.508 | 31108.974 | 7.3553 | 31010.447 | 4732 | 2.193 |
| `c.wasm.wasmtime` | ok | 10 | 39760.766 | 39696.857 | 39855.940 | 9.4302 | 39775.147 | 42320 | 5.403 |
| `c.wasm.nwasm` | ok | 10 | 28339.029 | 28293.372 | 28386.774 | 6.7213 | 28337.513 | 6340 | 1.661 |
| `rust.wasm.wasmtime` | ok | 10 | 48595.417 | 48536.155 | 48671.346 | 11.5255 | 48663.495 | 40604 | 31.987 |
| `rust.wasm.nwasm` | ok | 10 | 29101.808 | 29026.761 | 29199.757 | 6.9022 | 29100.431 | 7004 | 3.431 |

### `blake2b`

BLAKE2b-512 over 32 MiB (RFC 7693). Part 1 (`amd-avx512ifma-vaes-sha-adx`). Output: `8708907482688270081`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 17591.227 | 17580.629 | 17662.562 | 1.0000 | 17589.938 | 1414 | 0.605 |
| `nurl.native.dispatch-off` | ok | 10 | 17596.458 | 17587.182 | 17608.029 | 1.0003 | 17594.680 | 1438 | 0.610 |
| `nurl.native.march-native` | ok | 10 | 17876.960 | 17863.540 | 17908.896 | 1.0162 | 17875.664 | 1440 | 0.598 |
| `c.native` | ok | 10 | 27743.383 | 27715.701 | 29432.730 | 1.5771 | 27739.575 | 1842 | 0.638 |
| `c.native.march-native` | ok | 10 | 26182.356 | 26126.294 | 27887.697 | 1.4884 | 26179.662 | 1842 | 0.663 |
| `rust.native` | ok | 10 | 29443.701 | 29411.258 | 29937.274 | 1.6738 | 29441.284 | 2240 | 0.812 |
| `rust.native.march-native` | ok | 10 | 28529.125 | 28388.712 | 28689.997 | 1.6218 | 28527.118 | 2196 | 0.830 |
| `nurl.wasm.wasmtime` | ok | 10 | 19552.126 | 19523.362 | 19575.042 | 1.1115 | 19592.684 | 44308 | 8.848 |
| `nurl.wasm.nwasm` | ok | 10 | 21546.823 | 21533.009 | 21575.573 | 1.2249 | 21545.328 | 4844 | 2.191 |
| `c.wasm.wasmtime` | ok | 10 | 31097.297 | 31074.116 | 31156.334 | 1.7678 | 31109.179 | 40444 | 4.441 |
| `c.wasm.nwasm` | ok | 10 | 33854.637 | 33828.899 | 33893.844 | 1.9245 | 33851.462 | 6384 | 1.621 |
| `rust.wasm.wasmtime` | ok | 10 | 37964.918 | 37938.656 | 38047.406 | 2.1582 | 38019.348 | 43030 | 25.741 |
| `rust.wasm.nwasm` | ok | 10 | 40918.848 | 40906.210 | 40973.258 | 2.3261 | 40916.163 | 6542 | 3.056 |

### `sha512`

SHA-512 over 16 MiB (FIPS 180-4). Part 21 (`amd-avx2-vaes-sha-adx`). Output: `3358080520504852300`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 22244.686 | 22203.485 | 22314.500 | 1.1424 | 22243.140 | 1414 | 0.735 |
| `nurl.native.dispatch-off` | ok | 10 | 22269.980 | 22194.504 | 22295.864 | 1.1437 | 22268.464 | 1392 | 0.732 |
| `nurl.native.march-native` | ok | 10 | 19604.959 | 19579.132 | 19662.656 | 1.0068 | 19603.645 | 1392 | 0.813 |
| `c.native` | ok | 10 | 24078.118 | 23988.572 | 24116.405 | 1.2365 | 24076.717 | 1906 | 0.770 |
| `c.native.march-native` | ok | 10 | 19472.550 | 19463.032 | 19514.849 | 1.0000 | 19471.056 | 1928 | 0.768 |
| `rust.native` | ok | 10 | 23647.573 | 23626.627 | 23673.232 | 1.2144 | 23645.957 | 2208 | 0.997 |
| `rust.native.march-native` | ok | 10 | 21274.792 | 21233.826 | 21435.436 | 1.0926 | 21271.906 | 2160 | 0.975 |
| `nurl.wasm.wasmtime` | ok | 10 | 26371.064 | 26328.447 | 26453.687 | 1.3543 | 26424.226 | 42684 | 11.056 |
| `nurl.wasm.nwasm` | ok | 10 | 30892.866 | 30829.272 | 31414.028 | 1.5865 | 30889.357 | 4738 | 2.427 |
| `c.wasm.wasmtime` | ok | 10 | 27314.948 | 27240.527 | 27381.105 | 1.4027 | 27333.283 | 42910 | 5.871 |
| `c.wasm.nwasm` | ok | 10 | 29321.772 | 29302.096 | 29419.332 | 1.5058 | 29320.014 | 6310 | 2.703 |
| `rust.wasm.wasmtime` | ok | 10 | 28706.975 | 28681.365 | 28757.413 | 1.4742 | 28783.130 | 41212 | 33.190 |
| `rust.wasm.nwasm` | ok | 10 | 29850.947 | 29814.020 | 29918.599 | 1.5330 | 29847.999 | 6552 | 4.447 |

### `x25519`

1000 chained X25519 scalar mults (RFC 7748). Part 24 (`amd-avx512ifma-vaes-sha-adx`). Output: `4027493261639291887`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 9151.875 | 9006.027 | 9595.636 | 1.0000 | 9151.095 | 1418 | 0.609 |
| `nurl.native.dispatch-off` | ok | 10 | 11827.042 | 11740.761 | 12290.231 | 1.2923 | 11826.164 | 1448 | 0.583 |
| `nurl.native.march-native` | ok | 10 | 9727.065 | 9570.190 | 10154.244 | 1.0628 | 9725.678 | 1448 | 0.630 |
| `c.native` | ok | 10 | 16441.650 | 16132.909 | 16815.441 | 1.7965 | 16440.412 | 1826 | 0.639 |
| `c.native.march-native` | ok | 10 | 15545.024 | 14771.077 | 16216.677 | 1.6986 | 15543.413 | 1824 | 0.664 |
| `rust.native` | ok | 10 | 15922.081 | 15435.666 | 16492.101 | 1.7398 | 15921.065 | 2142 | 0.823 |
| `rust.native.march-native` | ok | 10 | 15399.821 | 15076.011 | 16080.066 | 1.6827 | 15398.865 | 2068 | 0.836 |
| `nurl.wasm.wasmtime` | ok | 10 | 71716.623 | 70283.556 | 72674.901 | 7.8363 | 71750.333 | 48608 | 6.898 |
| `nurl.wasm.nwasm` | ok | 10 | 45667.261 | 44690.137 | 46572.931 | 4.9899 | 45663.616 | 5254 | 1.980 |
| `c.wasm.wasmtime` | ok | 10 | 85283.903 | 83284.646 | 87332.737 | 9.3187 | 85304.081 | 54452 | 4.546 |
| `c.wasm.nwasm` | ok | 10 | 35057.208 | 33357.435 | 35954.087 | 3.8306 | 35054.599 | 14588 | 1.516 |
| `rust.wasm.wasmtime` | ok | 10 | 112861.305 | 109432.223 | 115665.947 | 12.3320 | 112912.805 | 52934 | 21.323 |
| `rust.wasm.nwasm` | ok | 10 | 35194.730 | 33675.853 | 54638.975 | 3.8456 | 35191.374 | 16390 | 3.011 |

## Compile time

Median wall ms of the whole build of each artefact (NURL native: `nurlc` + clang).

| Benchmark | `nurl.native` | `nurl.native.march-native` | `nurl.wasm` | `c.native` | `c.native.march-native` | `c.wasm` | `rust.native` | `rust.native.march-native` | `rust.wasm` |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| _(floor)_ | _51.444_ | _51.257_ | _39.489_ | _19.209_ | _18.524_ | _24.653_ | _43.916_ | _43.369_ | _54.299_ |
| `lcg` | 60.896 | 61.907 | 43.610 | 23.976 | 22.312 | 25.963 | 51.758 | 50.209 | 61.142 |
| `packet_classifier` | 84.900 | 85.565 | 69.187 | 35.995 | 38.259 | 41.139 | 71.066 | 74.935 | 86.204 |
| `ring_write` | 74.654 | 77.367 | 61.798 | 32.336 | 34.443 | 33.611 | 63.315 | 65.537 | 69.689 |
| `histogram_bins` | 77.692 | 79.208 | 60.403 | 34.417 | 36.245 | 36.876 | 67.509 | 68.219 | 71.413 |
| `prefix_scan` | 80.328 | 79.800 | 72.719 | 34.141 | 34.557 | 34.898 | 69.390 | 71.800 | 87.526 |
| `binary_search` | 92.315 | 84.351 | 65.225 | 34.091 | 37.003 | 35.778 | 68.793 | 72.278 | 75.157 |
| `sort_window` | 79.318 | 79.407 | 67.254 | 35.142 | 36.596 | 31.879 | 67.004 | 70.503 | 74.605 |
| `bloom_filter` | 79.099 | 80.568 | 61.870 | 30.150 | 31.409 | 26.332 | 61.598 | 62.723 | 70.429 |
| `hash_join` | 121.236 | 131.160 | 98.841 | 50.406 | 66.403 | 41.343 | 89.207 | 105.092 | 96.555 |
| `sieve` | 88.289 | 92.926 | 66.442 | 41.278 | 47.234 | 36.604 | 80.221 | 85.224 | 85.258 |
| `fib` | 88.654 | 89.972 | 72.778 | 39.055 | 40.541 | 43.944 | 79.521 | 81.499 | 91.420 |
| `collatz` | 75.895 | 76.889 | 58.075 | 29.757 | 30.628 | 30.219 | 66.601 | 65.266 | 75.006 |
| `matmul` | 91.814 | 100.117 | 81.616 | 40.892 | 52.355 | 38.170 | 86.786 | 96.911 | 90.613 |
| `json_parse` | 294.086 | 301.334 | 224.511 | 51.127 | 50.563 | 25.864 | 140.847 | 143.606 | 121.473 |
| `nbody` | 80.862 | 88.226 | 71.846 | 43.310 | 47.134 | 31.647 | 74.873 | 80.298 | 81.228 |
| `safe_record_array` | 192.209 | 198.485 | 102.278 | 38.446 | 43.266 | 35.231 | 83.009 | 88.247 | 91.602 |
| `payload_state_machine` | 176.554 | 176.386 | 103.931 | 35.916 | 37.757 | 27.201 | 82.973 | 85.041 | 93.361 |
| `captured_closure_queue` | 223.884 | 227.597 | 136.449 | 47.493 | 49.912 | 37.181 | 113.548 | 117.730 | 121.423 |
| `dynamic_method_mix` | 209.957 | 202.839 | 110.358 | 42.038 | 46.702 | 36.007 | 100.721 | 104.260 | 96.606 |
| `csv_table_pipeline` | 555.180 | 573.612 | 452.568 | 123.622 | 139.856 | 37.782 | 227.203 | 235.357 | 231.893 |
| `chacha20` | 353.350 | 299.890 | 460.563 | 44.594 | 46.841 | 28.787 | 82.514 | 87.973 | 91.309 |
| `poly1305` | 392.991 | 364.763 | 364.144 | 64.006 | 62.902 | 70.365 | 116.861 | 120.522 | 126.850 |
| `blake2b` | 298.262 | 298.134 | 215.741 | 53.438 | 61.323 | 36.300 | 109.732 | 119.800 | 123.657 |
| `sha512` | 394.266 | 403.311 | 267.625 | 59.644 | 65.346 | 44.233 | 117.966 | 133.016 | 128.583 |
| `x25519` | 857.632 | 764.920 | 546.030 | 353.560 | 318.039 | 33.411 | 424.819 | 411.304 | 421.923 |

## Artefact size

Bytes as built, and after removing debug information: native with `strip`, wasm with
every custom section removed. The `.debug_*` sections and custom sections present are
in the JSON (`facts`).

| Benchmark | `nurl.native` | `nurl.native.march-native` | `nurl.wasm` | `c.native` | `c.native.march-native` | `c.wasm` | `rust.native` | `rust.native.march-native` | `rust.wasm` |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `lcg` | 11552 / 8000 | 11776 / 8224 | 25919 / 25919 | 6176 / 4520 | 6256 / 4600 | 951976 / 20755 | 4493016 / 337472 | 4493096 / 337552 | 2188619 / 52499 |
| `packet_classifier` | 11568 / 8016 | 11680 / 8128 | 25876 / 25876 | 6176 / 4504 | 6336 / 4664 | 952047 / 20713 | 4493416 / 337608 | 4493576 / 337768 | 2188562 / 52259 |
| `ring_write` | 11896 / 8256 | 12152 / 8512 | 26141 / 26141 | 6368 / 4672 | 6472 / 4808 | 952321 / 20785 | 4493432 / 337672 | 4493672 / 337912 | 2188603 / 52342 |
| `histogram_bins` | 12152 / 8512 | 12824 / 9184 | 26238 / 26238 | 6608 / 4912 | 7216 / 5544 | 952522 / 20868 | 4493680 / 337896 | 4494416 / 338632 | 2188707 / 52422 |
| `prefix_scan` | 11808 / 8256 | 11792 / 8240 | 26328 / 26328 | 6424 / 4760 | 6424 / 4760 | 953298 / 21148 | 4493648 / 337880 | 4493632 / 337864 | 2188963 / 52696 |
| `binary_search` | 12744 / 9128 | 12808 / 9192 | 26250 / 26250 | 6760 / 5096 | 7048 / 5384 | 953053 / 21293 | 4494360 / 338576 | 4494664 / 338880 | 2189499 / 53162 |
| `sort_window` | 12000 / 8416 | 12000 / 8416 | 26517 / 26517 | 6408 / 4744 | 6488 / 4824 | 953593 / 21243 | 4493744 / 337976 | 4493744 / 337976 | 2189058 / 52791 |
| `bloom_filter` | 12056 / 8416 | 12376 / 8736 | 26381 / 26381 | 6512 / 4816 | 6816 / 5120 | 953585 / 21009 | 4493608 / 337832 | 4493704 / 337928 | 2188821 / 52548 |
| `hash_join` | 19376 / 15704 | 16752 / 13080 | 28421 / 28421 | 8480 / 6784 | 11296 / 9600 | 960652 / 23026 | 4495856 / 340104 | 4498672 / 342920 | 2191138 / 54830 |
| `sieve` | 12200 / 8560 | 12968 / 9328 | 26219 / 26219 | 7016 / 5264 | 8328 / 6576 | 953223 / 21485 | 4492992 / 337576 | 4493808 / 338392 | 2188591 / 52424 |
| `fib` | 11576 / 7984 | 11576 / 7984 | 25875 / 25875 | 6272 / 4584 | 6272 / 4584 | 952012 / 20711 | 4492560 / 337144 | 4492560 / 337144 | 2188197 / 52114 |
| `collatz` | 11488 / 7936 | 11680 / 8128 | 25860 / 25860 | 6136 / 4472 | 6296 / 4632 | 952064 / 20698 | 4492448 / 337064 | 4492608 / 337224 | 2188175 / 52101 |
| `matmul` | 12504 / 8864 | 17992 / 14352 | 26486 / 26486 | 7112 / 5360 | 12696 / 10944 | 953856 / 21729 | 4493840 / 338240 | 4499664 / 344064 | 2189317 / 53079 |
| `json_parse` | 41080 / 33296 | 41176 / 33392 | 48667 / 48667 | 10040 / 7968 | 10024 / 7952 | 1045292 / 29914 | 4507144 / 348856 | 4507160 / 348872 | 2219734 / 77384 |
| `nbody` | 13416 / 9800 | 13864 / 10248 | 28093 / 28093 | 8112 / 6264 | 8224 / 6376 | 956165 / 22677 | 4494312 / 338936 | 4494808 / 339432 | 2189868 / 53804 |
| `safe_record_array` | 32704 / 26064 | 33216 / 26576 | 37447 / 37447 | 6872 / 5144 | 8552 / 6824 | 955771 / 21938 | 4494568 / 338528 | 4494968 / 338928 | 2190015 / 53502 |
| `payload_state_machine` | 26952 / 21072 | 26952 / 21072 | 34420 / 34420 | 7048 / 5280 | 7048 / 5280 | 958029 / 21890 | 4495216 / 339112 | 4495200 / 339096 | 2190264 / 53672 |
| `captured_closure_queue` | 37776 / 30160 | 37792 / 30176 | 40244 / 40244 | 9120 / 7088 | 9152 / 7120 | 961994 / 23456 | 4500304 / 342104 | 4500304 / 342104 | 2193399 / 55504 |
| `dynamic_method_mix` | 36904 / 29400 | 36904 / 29400 | 39111 / 39111 | 8872 / 6608 | 8904 / 6640 | 959354 / 22634 | 4498352 / 340904 | 4498480 / 341032 | 2192089 / 54736 |
| `csv_table_pipeline` | 69592 / 61592 | 71000 / 63000 | 71096 / 71096 | 17232 / 15136 | 18112 / 16016 | 988574 / 30491 | 4505104 / 348512 | 4505904 / 349312 | 2199785 / 62681 |
| `chacha20` | 45952 / 39688 | 40016 / 33528 | 40348 / 40348 | 7648 / 5928 | 8320 / 6600 | 959651 / 22481 | 4494016 / 338584 | 4494672 / 339240 | 2189791 / 53609 |
| `poly1305` | 38808 / 32088 | 37184 / 30136 | 35872 / 35872 | 7520 / 5800 | 7552 / 5832 | 957699 / 22301 | 4493824 / 338392 | 4493680 / 338248 | 2189484 / 53291 |
| `blake2b` | 39480 / 32936 | 40488 / 33944 | 44266 / 44266 | 9072 / 7256 | 9824 / 8008 | 962177 / 23847 | 4496400 / 340904 | 4497472 / 341976 | 2191875 / 55593 |
| `sha512` | 37104 / 30352 | 37088 / 30336 | 42421 / 42421 | 8368 / 6584 | 8880 / 7096 | 958693 / 23155 | 4495056 / 339568 | 4496192 / 340704 | 2190816 / 54544 |
| `x25519` | 47248 / 41080 | 47296 / 41176 | 49600 / 49600 | 40312 / 38592 | 34352 / 32664 | 1203806 / 76839 | 4527024 / 371592 | 4521376 / 365944 | 2244464 / 108356 |

## wasm module facts

`target_features`: the module's `target_features` custom section as written by the
linker (`+` used). `nwasm inline`: defined functions whose body is byte-identical to
one that `packages/nwasm` replaces with inline instructions at every direct call
(the `__m3_*` bodies in `packages/nwasm/src/interp.nu`: a 64×64→128-bit multiply).

| Benchmark | Module | Defined functions | target_features | nwasm inline |
|---|---|---:|---|---|
| `lcg` | nurl | 71 | — | — |
| `lcg` | c | 46 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `lcg` | rust | 218 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `packet_classifier` | nurl | 71 | — | — |
| `packet_classifier` | c | 46 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `packet_classifier` | rust | 222 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `ring_write` | nurl | 72 | — | — |
| `ring_write` | c | 46 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `ring_write` | rust | 222 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `histogram_bins` | nurl | 73 | — | — |
| `histogram_bins` | c | 46 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `histogram_bins` | rust | 222 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `prefix_scan` | nurl | 72 | — | — |
| `prefix_scan` | c | 46 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `prefix_scan` | rust | 222 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `binary_search` | nurl | 73 | — | — |
| `binary_search` | c | 46 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `binary_search` | rust | 223 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `sort_window` | nurl | 73 | — | — |
| `sort_window` | c | 46 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `sort_window` | rust | 222 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `bloom_filter` | nurl | 73 | — | — |
| `bloom_filter` | c | 46 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `bloom_filter` | rust | 222 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `hash_join` | nurl | 73 | — | — |
| `hash_join` | c | 46 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `hash_join` | rust | 223 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `sieve` | nurl | 73 | — | — |
| `sieve` | c | 49 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `sieve` | rust | 219 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `fib` | nurl | 72 | — | — |
| `fib` | c | 47 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `fib` | rust | 218 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `collatz` | nurl | 71 | — | — |
| `collatz` | c | 46 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `collatz` | rust | 217 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `matmul` | nurl | 73 | — | — |
| `matmul` | c | 49 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `matmul` | rust | 220 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `json_parse` | nurl | 155 | — | — |
| `json_parse` | c | 89 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `json_parse` | rust | 292 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `nbody` | nurl | 73 | — | — |
| `nbody` | c | 46 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `nbody` | rust | 217 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `safe_record_array` | nurl | 107 | — | — |
| `safe_record_array` | c | 49 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `safe_record_array` | rust | 221 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `payload_state_machine` | nurl | 99 | — | — |
| `payload_state_machine` | c | 50 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `payload_state_machine` | rust | 222 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `captured_closure_queue` | nurl | 124 | — | — |
| `captured_closure_queue` | c | 58 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `captured_closure_queue` | rust | 235 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `dynamic_method_mix` | nurl | 122 | — | — |
| `dynamic_method_mix` | c | 60 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `dynamic_method_mix` | rust | 232 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `csv_table_pipeline` | nurl | 142 | — | __m3_crt ×1 |
| `csv_table_pipeline` | c | 58 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `csv_table_pipeline` | rust | 229 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `chacha20` | nurl | 100 | — | — |
| `chacha20` | c | 49 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `chacha20` | rust | 219 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `poly1305` | nurl | 101 | — | __m3_crt ×1 |
| `poly1305` | c | 50 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | __m3_crt ×1 |
| `poly1305` | rust | 220 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | __m3_rust ×1 |
| `blake2b` | nurl | 103 | — | — |
| `blake2b` | c | 50 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `blake2b` | rust | 221 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `sha512` | nurl | 110 | — | — |
| `sha512` | c | 50 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `sha512` | rust | 221 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `x25519` | nurl | 103 | — | __m3_crt ×1 |
| `x25519` | c | 48 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | __m3_crt ×1 |
| `x25519` | rust | 219 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | __m3_rust ×1 |

## Outputs

| Benchmark | Row output | Cells printing it | Other cells |
|---|---|---:|---|
| `lcg` | `3091211205866336910` | 13 / 13 | — |
| `packet_classifier` | `3803536411` | 13 / 13 | — |
| `ring_write` | `3174345333472594499` | 13 / 13 | — |
| `histogram_bins` | `7982487919` | 13 / 13 | — |
| `prefix_scan` | `3395853589` | 13 / 13 | — |
| `binary_search` | `904118933` | 13 / 13 | — |
| `sort_window` | `3475051954` | 13 / 13 | — |
| `bloom_filter` | `1176287396` | 13 / 13 | — |
| `hash_join` | `0` | 13 / 13 | — |
| `sieve` | `332289500` | 13 / 13 | — |
| `fib` | `4613732500` | 13 / 13 | — |
| `collatz` | `744` | 13 / 13 | — |
| `matmul` | `196607939` | 13 / 13 | — |
| `json_parse` | `10000` | 13 / 13 | — |
| `nbody` | `4595257639126130921` | 13 / 13 | — |
| `safe_record_array` | `493282795038660272` | 13 / 13 | — |
| `payload_state_machine` | `5347458162351205441` | 13 / 13 | — |
| `captured_closure_queue` | `7807778943232562778` | 13 / 13 | — |
| `dynamic_method_mix` | `842230619483537169` | 13 / 13 | — |
| `csv_table_pipeline` | `1111406597239007603` | 13 / 13 | — |
| `chacha20` | `335126746446435994` | 13 / 13 | — |
| `poly1305` | `617985324282525503` | 13 / 13 | — |
| `blake2b` | `8708907482688270081` | 13 / 13 | — |
| `sha512` | `3358080520504852300` | 13 / 13 | — |
| `x25519` | `4027493261639291887` | 13 / 13 | — |

