# WebAssembly and native benchmark — raw measurements

Generated `2026-12-15T06:17:42Z` by `bench/wasmraw.py report`. Generated file; the next run
overwrites it. Every number below is in [`results/wasmraw-x100.json`](results/wasmraw-x100.json), with every individual
sample.

| Item | Value |
|---|---|
| Commit | `6629a3ae7e8a5fb11e787b0bed9a855b747d0b72` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/49474587220 |
| Workload scale | ×100 (`BENCH_SCALE` in every source) |
| Timed runs per cell | 5 |
| Timed compiles per artefact | 3 |
| Per-run timeout | 1800 s |
| Run-order seed | 82463316 |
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
| 0 | `binary_search` | AMD EPYC 9V74 80-Core Processor | `amd-avx2-vaes-sha-adx` | 4 | 16366632 | `Linux 7.0.0-1020-azure x86_64` | — |
| 1 | `blake2b` | INTEL(R) XEON(R) PLATINUM 8573C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16365624 | `Linux 7.0.0-1020-azure x86_64` | schedutil |
| 2 | `bloom_filter` | Intel(R) Xeon(R) 6975P-C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16077516 | `Linux 7.0.0-1018-aws x86_64` | — |
| 3 | `captured_closure_queue` | AMD EPYC 7763 64-Core Processor | `amd-avx2-vaes-sha-adx` | 4 | 16366632 | `Linux 7.0.0-1020-azure x86_64` | — |
| 4 | `chacha20` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366632 | `Linux 7.0.0-1020-azure x86_64` | — |
| 5 | `collatz` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366636 | `Linux 7.0.0-1020-azure x86_64` | — |
| 6 | `csv_table_pipeline` | Intel(R) Xeon(R) 6975P-C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16077528 | `Linux 7.0.0-1018-aws x86_64` | — |
| 7 | `dynamic_method_mix` | AMD EPYC 9V45 96-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366632 | `Linux 7.0.0-1020-azure x86_64` | — |
| 8 | `fib` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366628 | `Linux 7.0.0-1020-azure x86_64` | — |
| 9 | `hash_join` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366632 | `Linux 7.0.0-1020-azure x86_64` | — |
| 10 | `histogram_bins` | Intel(R) Xeon(R) 6975P-C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16077516 | `Linux 7.0.0-1018-aws x86_64` | — |
| 11 | `json_parse` | Intel(R) Xeon(R) 6975P-C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16077520 | `Linux 7.0.0-1018-aws x86_64` | — |
| 12 | `lcg` | Intel(R) Xeon(R) 6975P-C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16077524 | `Linux 7.0.0-1018-aws x86_64` | — |
| 13 | `matmul` | AMD EPYC 9V45 96-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366636 | `Linux 7.0.0-1020-azure x86_64` | — |
| 14 | `nbody` | Intel(R) Xeon(R) 6973P-C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16365616 | `Linux 7.0.0-1020-azure x86_64` | schedutil |
| 15 | `packet_classifier` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366632 | `Linux 7.0.0-1020-azure x86_64` | — |
| 16 | `payload_state_machine` | AMD EPYC 9V45 96-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366632 | `Linux 7.0.0-1020-azure x86_64` | — |
| 17 | `poly1305` | Intel(R) Xeon(R) 6973P-C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16365620 | `Linux 7.0.0-1020-azure x86_64` | schedutil |
| 18 | `prefix_scan` | AMD EPYC 9V45 96-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366632 | `Linux 7.0.0-1020-azure x86_64` | — |
| 19 | `ring_write` | Intel(R) Xeon(R) 6973P-C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16365620 | `Linux 7.0.0-1020-azure x86_64` | schedutil |
| 20 | `safe_record_array` | AMD EPYC 9V45 96-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366632 | `Linux 7.0.0-1020-azure x86_64` | — |
| 21 | `sha512` | AMD EPYC 9V45 96-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366632 | `Linux 7.0.0-1020-azure x86_64` | — |
| 22 | `sieve` | INTEL(R) XEON(R) PLATINUM 8573C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16365620 | `Linux 7.0.0-1020-azure x86_64` | schedutil |
| 23 | `sort_window` | AMD EPYC 7763 64-Core Processor | `amd-avx2-vaes-sha-adx` | 4 | 16366632 | `Linux 7.0.0-1020-azure x86_64` | — |
| 24 | `x25519` | AMD EPYC 7763 64-Core Processor | `amd-avx2-vaes-sha-adx` | 4 | 16366632 | `Linux 7.0.0-1020-azure x86_64` | — |

CPU flags per part (the dispatch-relevant set `bench/cpu_env.py` reads):

* part 0: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq`
* part 1: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 2: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 3: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq`
* part 4: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 5: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 6: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 7: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 8: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 9: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 10: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 11: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 12: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 13: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 14: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 15: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 16: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 17: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 18: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 19: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 20: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 21: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 22: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 23: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq`
* part 24: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq`

## Toolchains

| Tool | Version |
|---|---|
| nurl | `v0.102.0-45-g6629a3ae7` |
| clang | `clang version 23.1.5 (https://github.com/llvm/llvm-project 392dfff97d29b59d77e5cac6d4b6ef2585fe7117)` |
| rustc | `rustc 1.100.1 (20ddd0171 2026-11-25)` |
| zig | `zig 0.17.1` |
| wasmtime | `wasmtime 48.0.2 (e9f1ea232 2026-09-10)` |
| wasmbuilder | `wasmbuilder 0.3.9` |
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
| 0 | `avx2 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 1 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 2 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 3 | `avx2 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 4 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 5 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 6 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 7 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 8 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 9 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 10 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 11 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 12 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 13 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 14 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 15 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 16 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 17 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 18 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 19 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 20 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 21 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 22 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 23 | `avx2 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 24 | `avx2 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |

The two words are `chacha20poly1305_cpu_tier` and `x25519_cpu_tier`
(`stdlib/std/chacha20poly1305.nu`, `stdlib/std/x25519.nu`).

## Native cells

Median wall-clock ms. Bold: lowest in the table's row.

| Benchmark | NURL | NURL dispatch-off | NURL -march | C | C -march | Rust | Rust -march |
|---|---:|---:|---:|---:|---:|---:|---:|
| _(floor, measured in the `lcg` job)_ | _0.592_ | _0.671_ | _0.571_ | _0.728_ | _0.565_ | _0.848_ | _0.865_ |
| `lcg` | 3105.194 | 3104.824 | 3105.068 | 3103.535 | 3104.999 | 3104.674 | **3102.797** |
| `packet_classifier` | 4773.179 | 4780.369 | 4772.356 | 4774.185 | 4772.844 | 4779.535 | **4772.257** |
| `ring_write` | 3516.476 | 3564.457 | 3426.676 | 3540.447 | 3547.685 | 3555.114 | **3372.779** |
| `histogram_bins` | 3228.213 | 3227.236 | 3181.563 | 3226.283 | 3179.980 | 3226.795 | **3179.598** |
| `prefix_scan` | 1547.571 | 1553.683 | 1535.843 | 1566.153 | **1534.396** | 1540.088 | 1538.136 |
| `binary_search` | 3936.370 | 3934.028 | 3321.660 | 3148.156 | **2505.809** | 4105.382 | 3404.939 |
| `sort_window` | 2552.176 | 2553.427 | 2490.784 | 5819.898 | 6010.467 | **2488.955** | 2489.237 |
| `bloom_filter` | 1034.875 | 1034.259 | 1221.172 | 1034.142 | 1150.575 | 1033.551 | **1008.188** |
| `hash_join` | 1932.603 | **1930.573** | 2315.970 | 2224.329 | 2239.638 | 2235.950 | 2236.617 |
| `sieve` | 3620.219 | 3634.275 | 3336.244 | 3684.865 | 3348.593 | 3635.452 | **3331.519** |
| `fib` | 2023.443 | 2022.416 | **2021.406** | 2120.065 | 2120.462 | 2429.505 | 2429.337 |
| `collatz` | 1308.939 | 1308.857 | 1309.188 | 1309.016 | 1307.910 | 1308.591 | **1307.499** |
| `matmul` | 1820.214 | 1822.366 | 1582.783 | 1824.223 | 1577.684 | 1850.002 | **1569.798** |
| `json_parse` | 276.617 | **276.593** | 293.855 | 583.103 | 581.608 | 821.533 | 815.123 |
| `nbody` | 2552.329 | 2549.199 | 2936.472 | 2637.030 | 2895.650 | **2330.177** | 2380.145 |
| `safe_record_array` | 4258.921 | 4274.543 | 4305.897 | **3757.042** | 3890.784 | 4172.859 | 4383.105 |
| `payload_state_machine` | 6593.759 | 6416.047 | 6426.697 | 6199.066 | 6205.846 | 6191.754 | **6030.491** |
| `captured_closure_queue` | 8867.184 | 8882.175 | 8865.599 | 8326.319 | **7802.519** | 9887.905 | 9889.652 |
| `dynamic_method_mix` | 10093.900 | 9951.852 | 9997.100 | 9524.027 | **9499.815** | 9905.342 | 9976.878 |
| `csv_table_pipeline` | 5023.920 | **5017.444** | 5154.605 | 6955.017 | 6773.886 | 5492.025 | 5560.375 |
| `chacha20` | **320.607** | 1082.426 | 320.796 | 3094.386 | 2508.591 | 3376.322 | 2729.107 |
| `poly1305` | 752.141 | 1820.627 | **735.374** | 1942.814 | 1770.071 | 1916.450 | 1791.217 |
| `blake2b` | 4043.426 | 4047.832 | **3884.759** | 4902.343 | 4740.326 | 5190.130 | 5011.837 |
| `sha512` | 2797.110 | 2816.649 | 2557.150 | 3125.469 | 2603.991 | 3036.241 | **2464.484** |
| `x25519` | **3013.228** | 3930.165 | 3049.467 | 5306.346 | 5180.768 | 5086.716 | 5216.825 |

## wasm cells

Median wall-clock ms. Bold: lowest in the table's row.

| Benchmark | NURL wasmtime | NURL nwasm | C wasmtime | C nwasm | Rust wasmtime | Rust nwasm |
|---|---:|---:|---:|---:|---:|---:|
| _(floor, measured in the `lcg` job)_ | _7.866_ | _1.785_ | _4.198_ | _1.318_ | _24.886_ | _2.575_ |
| `lcg` | 3124.516 | **3107.768** | 3123.136 | 3110.467 | 3128.485 | 3109.202 |
| `packet_classifier` | 4460.624 | **4096.894** | 4454.015 | 4100.834 | 4460.752 | 4100.454 |
| `ring_write` | 4274.894 | 3775.685 | 4341.837 | 3721.706 | 4385.763 | **3636.076** |
| `histogram_bins` | 4045.672 | 3236.113 | 4042.326 | **3235.427** | 4041.339 | 3247.003 |
| `prefix_scan` | 451.990 | **406.990** | 504.014 | 427.011 | 455.361 | 408.628 |
| `binary_search` | 6171.274 | **5129.072** | 6503.990 | 5165.153 | 6376.361 | 5607.559 |
| `sort_window` | 3890.870 | 4435.587 | 2981.780 | 4236.920 | **2905.422** | 4036.833 |
| `bloom_filter` | 1056.178 | **781.327** | 927.861 | 841.377 | 933.282 | 800.968 |
| `hash_join` | 3311.991 | **2935.013** | 2985.537 | 2975.810 | 3168.162 | 2972.937 |
| `sieve` | **3885.207** | 4206.276 | 4471.983 | 4291.809 | 4207.933 | 3898.478 |
| `fib` | 3372.745 | 2357.535 | 3212.879 | 2358.464 | 3132.325 | **2290.241** |
| `collatz` | 2155.761 | **2128.578** | 2157.563 | 2132.060 | 2159.741 | 2132.241 |
| `matmul` | 1656.675 | 1679.205 | **1597.089** | 1668.581 | 1689.046 | 1722.959 |
| `json_parse` | 753.204 | 737.386 | 488.699 | **356.017** | 701.743 | 715.977 |
| `nbody` | 2653.846 | 2672.589 | **2482.092** | 2516.554 | 2524.393 | 2678.857 |
| `safe_record_array` | 5046.708 | 5375.727 | 4880.747 | 5194.997 | **4843.264** | 5596.622 |
| `payload_state_machine` | 13105.094 | 12587.854 | 9096.496 | **8655.583** | 8852.824 | 9304.702 |
| `captured_closure_queue` | **13777.543** | 17086.328 | 14106.907 | 15391.390 | 15042.274 | 17059.657 |
| `dynamic_method_mix` | 14057.787 | 16287.920 | **12989.483** | 15957.876 | 14305.107 | 15866.484 |
| `csv_table_pipeline` | 11280.823 | 10571.341 | 8924.454 | 8838.558 | 8903.299 | **8284.476** |
| `chacha20` | 3120.852 | **3078.343** | 3607.634 | 3816.562 | 3584.142 | 3909.214 |
| `poly1305` | 6917.300 | 5412.506 | 6524.810 | **4661.510** | 7625.340 | 4678.792 |
| `blake2b` | 4285.991 | **4215.639** | 5527.407 | 6350.979 | 7982.562 | 7689.815 |
| `sha512` | **3263.205** | 3398.250 | 3541.739 | 3847.703 | 3538.771 | 3744.609 |
| `x25519` | 28358.498 | **14225.072** | 37232.562 | 14932.434 | 42611.041 | 15296.503 |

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
| `rust.native.march-native` | 13 |
| `nurl.native.march-native` | 7 |
| `c.native.march-native` | 5 |

**native, NURL CPU dispatch off vs C / Rust default flags** (25 rows)

| Cell | Rows won |
|---|---:|
| `nurl.native.dispatch-off` | 11 |
| `c.native` | 8 |
| `rust.native` | 6 |

**wasm on wasmtime: NURL / C / Rust module** (25 rows)

| Cell | Rows won |
|---|---:|
| `nurl.wasm.wasmtime` | 10 |
| `c.wasm.wasmtime` | 9 |
| `rust.wasm.wasmtime` | 6 |

**wasm on nwasm: NURL / C / Rust module** (25 rows)

| Cell | Rows won |
|---|---:|
| `nurl.wasm.nwasm` | 11 |
| `c.wasm.nwasm` | 8 |
| `rust.wasm.nwasm` | 6 |

**NURL module: wasmtime / nwasm** (25 rows)

| Cell | Rows won |
|---|---:|
| `nurl.wasm.nwasm` | 17 |
| `nurl.wasm.wasmtime` | 8 |

**C module: wasmtime / nwasm** (25 rows)

| Cell | Rows won |
|---|---:|
| `c.wasm.nwasm` | 16 |
| `c.wasm.wasmtime` | 9 |

**Rust module: wasmtime / nwasm** (25 rows)

| Cell | Rows won |
|---|---:|
| `rust.wasm.nwasm` | 15 |
| `rust.wasm.wasmtime` | 10 |

**all thirteen cells** (25 rows)

| Cell | Rows won |
|---|---:|
| `rust.native.march-native` | 8 |
| `nurl.native.dispatch-off` | 3 |
| `nurl.native.march-native` | 3 |
| `c.native.march-native` | 3 |
| `nurl.wasm.nwasm` | 3 |
| `nurl.native` | 2 |
| `rust.native` | 2 |
| `c.native` | 1 |
| `nurl.wasm.wasmtime` | 0 |
| `c.wasm.wasmtime` | 0 |
| `c.wasm.nwasm` | 0 |
| `rust.wasm.wasmtime` | 0 |
| `rust.wasm.nwasm` | 0 |

### Winner per row

`next / winner` is the next-lowest median in the comparison divided by the winner's.

| Benchmark | Comparison | Winner | Median ms | next / winner |
|---|---|---|---:|---:|
| `lcg` | native, default flags: NURL / C / Rust | `c.native` | 3103.535 | 1.0004 |
| `lcg` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 3102.797 | 1.0007 |
| `lcg` | native, NURL CPU dispatch off vs C / Rust default flags | `c.native` | 3103.535 | 1.0004 |
| `lcg` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 3123.136 | 1.0004 |
| `lcg` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 3107.768 | 1.0005 |
| `lcg` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 3107.768 | 1.0054 |
| `lcg` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 3110.467 | 1.0041 |
| `lcg` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 3109.202 | 1.0062 |
| `lcg` | all thirteen cells | `rust.native.march-native` | 3102.797 | 1.0002 |
| `packet_classifier` | native, default flags: NURL / C / Rust | `nurl.native` | 4773.179 | 1.0002 |
| `packet_classifier` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 4772.257 | 1.0000 |
| `packet_classifier` | native, NURL CPU dispatch off vs C / Rust default flags | `c.native` | 4774.185 | 1.0011 |
| `packet_classifier` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 4454.015 | 1.0015 |
| `packet_classifier` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 4096.894 | 1.0009 |
| `packet_classifier` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 4096.894 | 1.0888 |
| `packet_classifier` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 4100.834 | 1.0861 |
| `packet_classifier` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 4100.454 | 1.0879 |
| `packet_classifier` | all thirteen cells | `nurl.wasm.nwasm` | 4096.894 | 1.0009 |
| `ring_write` | native, default flags: NURL / C / Rust | `nurl.native` | 3516.476 | 1.0068 |
| `ring_write` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 3372.779 | 1.0160 |
| `ring_write` | native, NURL CPU dispatch off vs C / Rust default flags | `c.native` | 3540.447 | 1.0041 |
| `ring_write` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 4274.894 | 1.0157 |
| `ring_write` | wasm on nwasm: NURL / C / Rust module | `rust.wasm.nwasm` | 3636.076 | 1.0235 |
| `ring_write` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 3775.685 | 1.1322 |
| `ring_write` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 3721.706 | 1.1666 |
| `ring_write` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 3636.076 | 1.2062 |
| `ring_write` | all thirteen cells | `rust.native.march-native` | 3372.779 | 1.0160 |
| `histogram_bins` | native, default flags: NURL / C / Rust | `c.native` | 3226.283 | 1.0002 |
| `histogram_bins` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 3179.598 | 1.0001 |
| `histogram_bins` | native, NURL CPU dispatch off vs C / Rust default flags | `c.native` | 3226.283 | 1.0002 |
| `histogram_bins` | wasm on wasmtime: NURL / C / Rust module | `rust.wasm.wasmtime` | 4041.339 | 1.0002 |
| `histogram_bins` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 3235.427 | 1.0002 |
| `histogram_bins` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 3236.113 | 1.2502 |
| `histogram_bins` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 3235.427 | 1.2494 |
| `histogram_bins` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 3247.003 | 1.2446 |
| `histogram_bins` | all thirteen cells | `rust.native.march-native` | 3179.598 | 1.0001 |
| `prefix_scan` | native, default flags: NURL / C / Rust | `rust.native` | 1540.088 | 1.0049 |
| `prefix_scan` | native, -march=native: NURL / C / Rust | `c.native.march-native` | 1534.396 | 1.0009 |
| `prefix_scan` | native, NURL CPU dispatch off vs C / Rust default flags | `rust.native` | 1540.088 | 1.0088 |
| `prefix_scan` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 451.990 | 1.0075 |
| `prefix_scan` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 406.990 | 1.0040 |
| `prefix_scan` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 406.990 | 1.1106 |
| `prefix_scan` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 427.011 | 1.1803 |
| `prefix_scan` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 408.628 | 1.1144 |
| `prefix_scan` | all thirteen cells | `nurl.wasm.nwasm` | 406.990 | 1.0040 |
| `binary_search` | native, default flags: NURL / C / Rust | `c.native` | 3148.156 | 1.2504 |
| `binary_search` | native, -march=native: NURL / C / Rust | `c.native.march-native` | 2505.809 | 1.3256 |
| `binary_search` | native, NURL CPU dispatch off vs C / Rust default flags | `c.native` | 3148.156 | 1.2496 |
| `binary_search` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 6171.274 | 1.0332 |
| `binary_search` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 5129.072 | 1.0070 |
| `binary_search` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 5129.072 | 1.2032 |
| `binary_search` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 5165.153 | 1.2592 |
| `binary_search` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 5607.559 | 1.1371 |
| `binary_search` | all thirteen cells | `c.native.march-native` | 2505.809 | 1.2563 |
| `sort_window` | native, default flags: NURL / C / Rust | `rust.native` | 2488.955 | 1.0254 |
| `sort_window` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 2489.237 | 1.0006 |
| `sort_window` | native, NURL CPU dispatch off vs C / Rust default flags | `rust.native` | 2488.955 | 1.0259 |
| `sort_window` | wasm on wasmtime: NURL / C / Rust module | `rust.wasm.wasmtime` | 2905.422 | 1.0263 |
| `sort_window` | wasm on nwasm: NURL / C / Rust module | `rust.wasm.nwasm` | 4036.833 | 1.0496 |
| `sort_window` | NURL module: wasmtime / nwasm | `nurl.wasm.wasmtime` | 3890.870 | 1.1400 |
| `sort_window` | C module: wasmtime / nwasm | `c.wasm.wasmtime` | 2981.780 | 1.4209 |
| `sort_window` | Rust module: wasmtime / nwasm | `rust.wasm.wasmtime` | 2905.422 | 1.3894 |
| `sort_window` | all thirteen cells | `rust.native` | 2488.955 | 1.0001 |
| `bloom_filter` | native, default flags: NURL / C / Rust | `rust.native` | 1033.551 | 1.0006 |
| `bloom_filter` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 1008.188 | 1.1412 |
| `bloom_filter` | native, NURL CPU dispatch off vs C / Rust default flags | `rust.native` | 1033.551 | 1.0006 |
| `bloom_filter` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 927.861 | 1.0058 |
| `bloom_filter` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 781.327 | 1.0251 |
| `bloom_filter` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 781.327 | 1.3518 |
| `bloom_filter` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 841.377 | 1.1028 |
| `bloom_filter` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 800.968 | 1.1652 |
| `bloom_filter` | all thirteen cells | `nurl.wasm.nwasm` | 781.327 | 1.0251 |
| `hash_join` | native, default flags: NURL / C / Rust | `nurl.native` | 1932.603 | 1.1509 |
| `hash_join` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 2236.617 | 1.0014 |
| `hash_join` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 1930.573 | 1.1522 |
| `hash_join` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 2985.537 | 1.0612 |
| `hash_join` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 2935.013 | 1.0129 |
| `hash_join` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 2935.013 | 1.1284 |
| `hash_join` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 2975.810 | 1.0033 |
| `hash_join` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 2972.937 | 1.0657 |
| `hash_join` | all thirteen cells | `nurl.native.dispatch-off` | 1930.573 | 1.0011 |
| `sieve` | native, default flags: NURL / C / Rust | `nurl.native` | 3620.219 | 1.0042 |
| `sieve` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 3331.519 | 1.0014 |
| `sieve` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 3634.275 | 1.0003 |
| `sieve` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 3885.207 | 1.0831 |
| `sieve` | wasm on nwasm: NURL / C / Rust module | `rust.wasm.nwasm` | 3898.478 | 1.0790 |
| `sieve` | NURL module: wasmtime / nwasm | `nurl.wasm.wasmtime` | 3885.207 | 1.0826 |
| `sieve` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 4291.809 | 1.0420 |
| `sieve` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 3898.478 | 1.0794 |
| `sieve` | all thirteen cells | `rust.native.march-native` | 3331.519 | 1.0014 |
| `fib` | native, default flags: NURL / C / Rust | `nurl.native` | 2023.443 | 1.0478 |
| `fib` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 2021.406 | 1.0490 |
| `fib` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 2022.416 | 1.0483 |
| `fib` | wasm on wasmtime: NURL / C / Rust module | `rust.wasm.wasmtime` | 3132.325 | 1.0257 |
| `fib` | wasm on nwasm: NURL / C / Rust module | `rust.wasm.nwasm` | 2290.241 | 1.0294 |
| `fib` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 2357.535 | 1.4306 |
| `fib` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 2358.464 | 1.3623 |
| `fib` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 2290.241 | 1.3677 |
| `fib` | all thirteen cells | `nurl.native.march-native` | 2021.406 | 1.0005 |
| `collatz` | native, default flags: NURL / C / Rust | `rust.native` | 1308.591 | 1.0003 |
| `collatz` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 1307.499 | 1.0003 |
| `collatz` | native, NURL CPU dispatch off vs C / Rust default flags | `rust.native` | 1308.591 | 1.0002 |
| `collatz` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 2155.761 | 1.0008 |
| `collatz` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 2128.578 | 1.0016 |
| `collatz` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 2128.578 | 1.0128 |
| `collatz` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 2132.060 | 1.0120 |
| `collatz` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 2132.241 | 1.0129 |
| `collatz` | all thirteen cells | `rust.native.march-native` | 1307.499 | 1.0003 |
| `matmul` | native, default flags: NURL / C / Rust | `nurl.native` | 1820.214 | 1.0022 |
| `matmul` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 1569.798 | 1.0050 |
| `matmul` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 1822.366 | 1.0010 |
| `matmul` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 1597.089 | 1.0373 |
| `matmul` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 1668.581 | 1.0064 |
| `matmul` | NURL module: wasmtime / nwasm | `nurl.wasm.wasmtime` | 1656.675 | 1.0136 |
| `matmul` | C module: wasmtime / nwasm | `c.wasm.wasmtime` | 1597.089 | 1.0448 |
| `matmul` | Rust module: wasmtime / nwasm | `rust.wasm.wasmtime` | 1689.046 | 1.0201 |
| `matmul` | all thirteen cells | `rust.native.march-native` | 1569.798 | 1.0050 |
| `json_parse` | native, default flags: NURL / C / Rust | `nurl.native` | 276.617 | 2.1080 |
| `json_parse` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 293.855 | 1.9792 |
| `json_parse` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 276.593 | 2.1082 |
| `json_parse` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 488.699 | 1.4359 |
| `json_parse` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 356.017 | 2.0111 |
| `json_parse` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 737.386 | 1.0215 |
| `json_parse` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 356.017 | 1.3727 |
| `json_parse` | Rust module: wasmtime / nwasm | `rust.wasm.wasmtime` | 701.743 | 1.0203 |
| `json_parse` | all thirteen cells | `nurl.native.dispatch-off` | 276.593 | 1.0001 |
| `nbody` | native, default flags: NURL / C / Rust | `rust.native` | 2330.177 | 1.0953 |
| `nbody` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 2380.145 | 1.2166 |
| `nbody` | native, NURL CPU dispatch off vs C / Rust default flags | `rust.native` | 2330.177 | 1.0940 |
| `nbody` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 2482.092 | 1.0170 |
| `nbody` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 2516.554 | 1.0620 |
| `nbody` | NURL module: wasmtime / nwasm | `nurl.wasm.wasmtime` | 2653.846 | 1.0071 |
| `nbody` | C module: wasmtime / nwasm | `c.wasm.wasmtime` | 2482.092 | 1.0139 |
| `nbody` | Rust module: wasmtime / nwasm | `rust.wasm.wasmtime` | 2524.393 | 1.0612 |
| `nbody` | all thirteen cells | `rust.native` | 2330.177 | 1.0214 |
| `safe_record_array` | native, default flags: NURL / C / Rust | `c.native` | 3757.042 | 1.1107 |
| `safe_record_array` | native, -march=native: NURL / C / Rust | `c.native.march-native` | 3890.784 | 1.1067 |
| `safe_record_array` | native, NURL CPU dispatch off vs C / Rust default flags | `c.native` | 3757.042 | 1.1107 |
| `safe_record_array` | wasm on wasmtime: NURL / C / Rust module | `rust.wasm.wasmtime` | 4843.264 | 1.0077 |
| `safe_record_array` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 5194.997 | 1.0348 |
| `safe_record_array` | NURL module: wasmtime / nwasm | `nurl.wasm.wasmtime` | 5046.708 | 1.0652 |
| `safe_record_array` | C module: wasmtime / nwasm | `c.wasm.wasmtime` | 4880.747 | 1.0644 |
| `safe_record_array` | Rust module: wasmtime / nwasm | `rust.wasm.wasmtime` | 4843.264 | 1.1555 |
| `safe_record_array` | all thirteen cells | `c.native` | 3757.042 | 1.0356 |
| `payload_state_machine` | native, default flags: NURL / C / Rust | `rust.native` | 6191.754 | 1.0012 |
| `payload_state_machine` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 6030.491 | 1.0291 |
| `payload_state_machine` | native, NURL CPU dispatch off vs C / Rust default flags | `rust.native` | 6191.754 | 1.0012 |
| `payload_state_machine` | wasm on wasmtime: NURL / C / Rust module | `rust.wasm.wasmtime` | 8852.824 | 1.0275 |
| `payload_state_machine` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 8655.583 | 1.0750 |
| `payload_state_machine` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 12587.854 | 1.0411 |
| `payload_state_machine` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 8655.583 | 1.0509 |
| `payload_state_machine` | Rust module: wasmtime / nwasm | `rust.wasm.wasmtime` | 8852.824 | 1.0510 |
| `payload_state_machine` | all thirteen cells | `rust.native.march-native` | 6030.491 | 1.0267 |
| `captured_closure_queue` | native, default flags: NURL / C / Rust | `c.native` | 8326.319 | 1.0650 |
| `captured_closure_queue` | native, -march=native: NURL / C / Rust | `c.native.march-native` | 7802.519 | 1.1362 |
| `captured_closure_queue` | native, NURL CPU dispatch off vs C / Rust default flags | `c.native` | 8326.319 | 1.0668 |
| `captured_closure_queue` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 13777.543 | 1.0239 |
| `captured_closure_queue` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 15391.390 | 1.1084 |
| `captured_closure_queue` | NURL module: wasmtime / nwasm | `nurl.wasm.wasmtime` | 13777.543 | 1.2402 |
| `captured_closure_queue` | C module: wasmtime / nwasm | `c.wasm.wasmtime` | 14106.907 | 1.0911 |
| `captured_closure_queue` | Rust module: wasmtime / nwasm | `rust.wasm.wasmtime` | 15042.274 | 1.1341 |
| `captured_closure_queue` | all thirteen cells | `c.native.march-native` | 7802.519 | 1.0671 |
| `dynamic_method_mix` | native, default flags: NURL / C / Rust | `c.native` | 9524.027 | 1.0400 |
| `dynamic_method_mix` | native, -march=native: NURL / C / Rust | `c.native.march-native` | 9499.815 | 1.0502 |
| `dynamic_method_mix` | native, NURL CPU dispatch off vs C / Rust default flags | `c.native` | 9524.027 | 1.0400 |
| `dynamic_method_mix` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 12989.483 | 1.0822 |
| `dynamic_method_mix` | wasm on nwasm: NURL / C / Rust module | `rust.wasm.nwasm` | 15866.484 | 1.0058 |
| `dynamic_method_mix` | NURL module: wasmtime / nwasm | `nurl.wasm.wasmtime` | 14057.787 | 1.1586 |
| `dynamic_method_mix` | C module: wasmtime / nwasm | `c.wasm.wasmtime` | 12989.483 | 1.2285 |
| `dynamic_method_mix` | Rust module: wasmtime / nwasm | `rust.wasm.wasmtime` | 14305.107 | 1.1091 |
| `dynamic_method_mix` | all thirteen cells | `c.native.march-native` | 9499.815 | 1.0025 |
| `csv_table_pipeline` | native, default flags: NURL / C / Rust | `nurl.native` | 5023.920 | 1.0932 |
| `csv_table_pipeline` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 5154.605 | 1.0787 |
| `csv_table_pipeline` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 5017.444 | 1.0946 |
| `csv_table_pipeline` | wasm on wasmtime: NURL / C / Rust module | `rust.wasm.wasmtime` | 8903.299 | 1.0024 |
| `csv_table_pipeline` | wasm on nwasm: NURL / C / Rust module | `rust.wasm.nwasm` | 8284.476 | 1.0669 |
| `csv_table_pipeline` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 10571.341 | 1.0671 |
| `csv_table_pipeline` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 8838.558 | 1.0097 |
| `csv_table_pipeline` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 8284.476 | 1.0747 |
| `csv_table_pipeline` | all thirteen cells | `nurl.native.dispatch-off` | 5017.444 | 1.0013 |
| `chacha20` | native, default flags: NURL / C / Rust | `nurl.native` | 320.607 | 9.6516 |
| `chacha20` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 320.796 | 7.8199 |
| `chacha20` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 1082.426 | 2.8588 |
| `chacha20` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 3120.852 | 1.1484 |
| `chacha20` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 3078.343 | 1.2398 |
| `chacha20` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 3078.343 | 1.0138 |
| `chacha20` | C module: wasmtime / nwasm | `c.wasm.wasmtime` | 3607.634 | 1.0579 |
| `chacha20` | Rust module: wasmtime / nwasm | `rust.wasm.wasmtime` | 3584.142 | 1.0907 |
| `chacha20` | all thirteen cells | `nurl.native` | 320.607 | 1.0006 |
| `poly1305` | native, default flags: NURL / C / Rust | `nurl.native` | 752.141 | 2.5480 |
| `poly1305` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 735.374 | 2.4070 |
| `poly1305` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 1820.627 | 1.0526 |
| `poly1305` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 6524.810 | 1.0602 |
| `poly1305` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 4661.510 | 1.0037 |
| `poly1305` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 5412.506 | 1.2780 |
| `poly1305` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 4661.510 | 1.3997 |
| `poly1305` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 4678.792 | 1.6298 |
| `poly1305` | all thirteen cells | `nurl.native.march-native` | 735.374 | 1.0228 |
| `blake2b` | native, default flags: NURL / C / Rust | `nurl.native` | 4043.426 | 1.2124 |
| `blake2b` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 3884.759 | 1.2202 |
| `blake2b` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 4047.832 | 1.2111 |
| `blake2b` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 4285.991 | 1.2896 |
| `blake2b` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 4215.639 | 1.5065 |
| `blake2b` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 4215.639 | 1.0167 |
| `blake2b` | C module: wasmtime / nwasm | `c.wasm.wasmtime` | 5527.407 | 1.1490 |
| `blake2b` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 7689.815 | 1.0381 |
| `blake2b` | all thirteen cells | `nurl.native.march-native` | 3884.759 | 1.0408 |
| `sha512` | native, default flags: NURL / C / Rust | `nurl.native` | 2797.110 | 1.0855 |
| `sha512` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 2464.484 | 1.0376 |
| `sha512` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 2816.649 | 1.0780 |
| `sha512` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 3263.205 | 1.0844 |
| `sha512` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 3398.250 | 1.1019 |
| `sha512` | NURL module: wasmtime / nwasm | `nurl.wasm.wasmtime` | 3263.205 | 1.0414 |
| `sha512` | C module: wasmtime / nwasm | `c.wasm.wasmtime` | 3541.739 | 1.0864 |
| `sha512` | Rust module: wasmtime / nwasm | `rust.wasm.wasmtime` | 3538.771 | 1.0582 |
| `sha512` | all thirteen cells | `rust.native.march-native` | 2464.484 | 1.0376 |
| `x25519` | native, default flags: NURL / C / Rust | `nurl.native` | 3013.228 | 1.6881 |
| `x25519` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 3049.467 | 1.6989 |
| `x25519` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 3930.165 | 1.2943 |
| `x25519` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 28358.498 | 1.3129 |
| `x25519` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 14225.072 | 1.0497 |
| `x25519` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 14225.072 | 1.9936 |
| `x25519` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 14932.434 | 2.4934 |
| `x25519` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 15296.503 | 2.7857 |
| `x25519` | all thirteen cells | `nurl.native` | 3013.228 | 1.0120 |

## Per benchmark

Wall and CPU in ms; `× fastest`: median wall ÷ the row's lowest median wall; peak
RSS: median over the timed runs; floor: median wall of the same cell built from the
empty program, measured in the same rounds.

### `lcg`

20M-step 64-bit LCG + xorshift. Part 12 (`intel-avx512ifma-vaes-sha-adx`). Output: `5013499978263536346`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 3105.194 | 3103.546 | 3109.975 | 1.0008 | 3104.870 | 1416 | 0.592 |
| `nurl.native.dispatch-off` | ok | 5 | 3104.824 | 3102.413 | 3110.910 | 1.0007 | 3104.652 | 1416 | 0.671 |
| `nurl.native.march-native` | ok | 5 | 3105.068 | 3102.718 | 3110.562 | 1.0007 | 3104.707 | 1416 | 0.571 |
| `c.native` | ok | 5 | 3103.535 | 3102.461 | 3108.107 | 1.0002 | 3103.261 | 1704 | 0.728 |
| `c.native.march-native` | ok | 5 | 3104.999 | 3103.400 | 3108.406 | 1.0007 | 3104.665 | 1708 | 0.565 |
| `rust.native` | ok | 5 | 3104.674 | 3102.669 | 3110.129 | 1.0006 | 3104.279 | 2236 | 0.848 |
| `rust.native.march-native` | ok | 5 | 3102.797 | 3102.624 | 3108.977 | 1.0000 | 3102.598 | 2040 | 0.865 |
| `nurl.wasm.wasmtime` | ok | 5 | 3124.516 | 3122.613 | 3130.191 | 1.0070 | 3144.565 | 40596 | 7.866 |
| `nurl.wasm.nwasm` | ok | 5 | 3107.768 | 3106.393 | 3112.338 | 1.0016 | 3107.427 | 4364 | 1.785 |
| `c.wasm.wasmtime` | ok | 5 | 3123.136 | 3120.792 | 3129.107 | 1.0066 | 3134.878 | 40604 | 4.198 |
| `c.wasm.nwasm` | ok | 5 | 3110.467 | 3108.449 | 3115.233 | 1.0025 | 3110.062 | 6304 | 1.318 |
| `rust.wasm.wasmtime` | ok | 5 | 3128.485 | 3126.872 | 3135.306 | 1.0083 | 3181.760 | 43648 | 24.886 |
| `rust.wasm.nwasm` | ok | 5 | 3109.202 | 3107.210 | 3115.820 | 1.0021 | 3109.009 | 6956 | 2.575 |

### `packet_classifier`

25M unpredictable branches. Part 15 (`amd-avx512ifma-vaes-sha-adx`). Output: `3449592071`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 4773.179 | 4771.419 | 4783.814 | 1.1651 | 4772.709 | 1416 | 0.576 |
| `nurl.native.dispatch-off` | ok | 5 | 4780.369 | 4772.131 | 4787.488 | 1.1668 | 4780.005 | 1416 | 0.610 |
| `nurl.native.march-native` | ok | 5 | 4772.356 | 4771.502 | 4783.262 | 1.1649 | 4771.864 | 1416 | 0.585 |
| `c.native` | ok | 5 | 4774.185 | 4772.013 | 4774.743 | 1.1653 | 4773.700 | 1708 | 0.662 |
| `c.native.march-native` | ok | 5 | 4772.844 | 4771.954 | 4793.399 | 1.1650 | 4772.340 | 1796 | 0.605 |
| `rust.native` | ok | 5 | 4779.535 | 4774.714 | 4785.414 | 1.1666 | 4779.010 | 2240 | 0.830 |
| `rust.native.march-native` | ok | 5 | 4772.257 | 4772.161 | 4774.628 | 1.1648 | 4771.750 | 2040 | 0.820 |
| `nurl.wasm.wasmtime` | ok | 5 | 4460.624 | 4454.246 | 4465.364 | 1.0888 | 4480.112 | 43968 | 8.947 |
| `nurl.wasm.nwasm` | ok | 5 | 4096.894 | 4095.384 | 4099.827 | 1.0000 | 4096.541 | 4400 | 2.090 |
| `c.wasm.wasmtime` | ok | 5 | 4454.015 | 4453.169 | 4455.473 | 1.0872 | 4467.334 | 40556 | 4.492 |
| `c.wasm.nwasm` | ok | 5 | 4100.834 | 4097.005 | 4111.496 | 1.0010 | 4100.487 | 6304 | 2.141 |
| `rust.wasm.wasmtime` | ok | 5 | 4460.752 | 4458.050 | 4465.983 | 1.0888 | 4516.821 | 43812 | 27.012 |
| `rust.wasm.nwasm` | ok | 5 | 4100.454 | 4096.804 | 4108.349 | 1.0009 | 4099.967 | 6988 | 3.268 |

### `ring_write`

20M ring-buffer stores. Part 19 (`intel-avx512ifma-vaes-sha-adx`). Output: `6773938213699575018`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 3516.476 | 3386.927 | 3611.341 | 1.0426 | 3516.017 | 1416 | 0.599 |
| `nurl.native.dispatch-off` | ok | 5 | 3564.457 | 3346.534 | 3591.688 | 1.0568 | 3564.191 | 1416 | 0.722 |
| `nurl.native.march-native` | ok | 5 | 3426.676 | 3304.546 | 3479.253 | 1.0160 | 3426.103 | 1416 | 0.747 |
| `c.native` | ok | 5 | 3540.447 | 3409.002 | 3684.661 | 1.0497 | 3540.136 | 1812 | 0.864 |
| `c.native.march-native` | ok | 5 | 3547.685 | 3474.195 | 3557.882 | 1.0519 | 3547.214 | 1800 | 0.643 |
| `rust.native` | ok | 5 | 3555.114 | 3440.105 | 3598.693 | 1.0541 | 3554.617 | 2132 | 0.984 |
| `rust.native.march-native` | ok | 5 | 3372.779 | 3300.062 | 3416.265 | 1.0000 | 3372.362 | 2152 | 0.766 |
| `nurl.wasm.wasmtime` | ok | 5 | 4274.894 | 4228.097 | 4392.189 | 1.2675 | 4297.178 | 44216 | 9.875 |
| `nurl.wasm.nwasm` | ok | 5 | 3775.685 | 3643.569 | 3824.730 | 1.1195 | 3775.244 | 4444 | 1.917 |
| `c.wasm.wasmtime` | ok | 5 | 4341.837 | 4173.667 | 4406.888 | 1.2873 | 4355.748 | 40260 | 4.755 |
| `c.wasm.nwasm` | ok | 5 | 3721.706 | 3600.985 | 3745.256 | 1.1035 | 3721.320 | 6312 | 1.865 |
| `rust.wasm.wasmtime` | ok | 5 | 4385.763 | 4266.722 | 4467.314 | 1.3003 | 4446.603 | 40532 | 27.044 |
| `rust.wasm.nwasm` | ok | 5 | 3636.076 | 3404.711 | 3802.703 | 1.0781 | 3635.718 | 6996 | 3.107 |

### `histogram_bins`

20M binned increments. Part 10 (`intel-avx512ifma-vaes-sha-adx`). Output: `3532155438`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 3228.213 | 3225.120 | 3229.909 | 1.0153 | 3227.986 | 1412 | 0.549 |
| `nurl.native.dispatch-off` | ok | 5 | 3227.236 | 3224.628 | 3229.108 | 1.0150 | 3226.940 | 1416 | 0.717 |
| `nurl.native.march-native` | ok | 5 | 3181.563 | 3178.169 | 3182.932 | 1.0006 | 3181.324 | 1412 | 0.554 |
| `c.native` | ok | 5 | 3226.283 | 3223.185 | 3227.003 | 1.0147 | 3226.001 | 1824 | 0.719 |
| `c.native.march-native` | ok | 5 | 3179.980 | 3179.459 | 3182.289 | 1.0001 | 3179.667 | 1704 | 0.532 |
| `rust.native` | ok | 5 | 3226.795 | 3224.327 | 3231.939 | 1.0148 | 3226.481 | 2108 | 0.827 |
| `rust.native.march-native` | ok | 5 | 3179.598 | 3178.319 | 3181.795 | 1.0000 | 3179.244 | 2172 | 0.849 |
| `nurl.wasm.wasmtime` | ok | 5 | 4045.672 | 4039.460 | 4046.793 | 1.2724 | 4064.064 | 40940 | 8.853 |
| `nurl.wasm.nwasm` | ok | 5 | 3236.113 | 3233.985 | 3240.278 | 1.0178 | 3235.785 | 4388 | 2.044 |
| `c.wasm.wasmtime` | ok | 5 | 4042.326 | 4041.699 | 4044.371 | 1.2713 | 4055.254 | 43412 | 4.098 |
| `c.wasm.nwasm` | ok | 5 | 3235.427 | 3230.590 | 3235.719 | 1.0176 | 3235.009 | 6400 | 1.305 |
| `rust.wasm.wasmtime` | ok | 5 | 4041.339 | 4034.704 | 4042.110 | 1.2710 | 4092.300 | 42916 | 25.291 |
| `rust.wasm.nwasm` | ok | 5 | 3247.003 | 3244.983 | 3248.763 | 1.0212 | 3246.706 | 6972 | 2.660 |

### `prefix_scan`

1M 16-wide prefix scans. Part 18 (`amd-avx512ifma-vaes-sha-adx`). Output: `1287806229`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 1547.571 | 1528.447 | 1555.933 | 3.8025 | 1547.396 | 1416 | 0.578 |
| `nurl.native.dispatch-off` | ok | 5 | 1553.683 | 1521.667 | 1579.558 | 3.8175 | 1553.433 | 1416 | 0.590 |
| `nurl.native.march-native` | ok | 5 | 1535.843 | 1529.828 | 1587.729 | 3.7737 | 1535.632 | 1416 | 0.580 |
| `c.native` | ok | 5 | 1566.153 | 1526.378 | 1575.010 | 3.8481 | 1565.971 | 1792 | 0.666 |
| `c.native.march-native` | ok | 5 | 1534.396 | 1525.676 | 1542.362 | 3.7701 | 1534.210 | 1708 | 0.602 |
| `rust.native` | ok | 5 | 1540.088 | 1531.087 | 1546.513 | 3.7841 | 1539.917 | 2148 | 0.854 |
| `rust.native.march-native` | ok | 5 | 1538.136 | 1515.936 | 1589.653 | 3.7793 | 1537.926 | 2112 | 0.866 |
| `nurl.wasm.wasmtime` | ok | 5 | 451.990 | 443.115 | 499.399 | 1.1106 | 467.888 | 43744 | 7.881 |
| `nurl.wasm.nwasm` | ok | 5 | 406.990 | 401.842 | 410.246 | 1.0000 | 406.852 | 4420 | 1.959 |
| `c.wasm.wasmtime` | ok | 5 | 504.014 | 501.832 | 533.622 | 1.2384 | 513.949 | 40740 | 4.435 |
| `c.wasm.nwasm` | ok | 5 | 427.011 | 423.725 | 440.145 | 1.0492 | 426.845 | 6304 | 1.525 |
| `rust.wasm.wasmtime` | ok | 5 | 455.361 | 443.069 | 457.557 | 1.1189 | 500.698 | 43644 | 22.062 |
| `rust.wasm.nwasm` | ok | 5 | 408.628 | 405.677 | 412.538 | 1.0040 | 408.489 | 7016 | 2.764 |

### `binary_search`

5M lower-bound searches. Part 0 (`amd-avx2-vaes-sha-adx`). Output: `3557324949`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 3936.370 | 3936.009 | 3949.279 | 1.5709 | 3936.028 | 1388 | 0.739 |
| `nurl.native.dispatch-off` | ok | 5 | 3934.028 | 3932.372 | 3940.188 | 1.5700 | 3933.757 | 1416 | 0.761 |
| `nurl.native.march-native` | ok | 5 | 3321.660 | 3317.461 | 3329.226 | 1.3256 | 3321.423 | 1416 | 0.740 |
| `c.native` | ok | 5 | 3148.156 | 3143.532 | 3219.659 | 1.2563 | 3147.899 | 1700 | 0.804 |
| `c.native.march-native` | ok | 5 | 2505.809 | 2504.379 | 2507.973 | 1.0000 | 2505.597 | 1700 | 0.781 |
| `rust.native` | ok | 5 | 4105.382 | 4087.485 | 4110.976 | 1.6383 | 4105.007 | 2132 | 1.052 |
| `rust.native.march-native` | ok | 5 | 3404.939 | 3333.451 | 3436.302 | 1.3588 | 3404.604 | 2132 | 1.025 |
| `nurl.wasm.wasmtime` | ok | 5 | 6171.274 | 6168.428 | 6173.153 | 2.4628 | 6197.011 | 44064 | 11.303 |
| `nurl.wasm.nwasm` | ok | 5 | 5129.072 | 5115.453 | 5154.242 | 2.0469 | 5128.734 | 4400 | 2.962 |
| `c.wasm.wasmtime` | ok | 5 | 6503.990 | 6491.175 | 6540.333 | 2.5956 | 6522.797 | 40292 | 5.674 |
| `c.wasm.nwasm` | ok | 5 | 5165.153 | 5153.665 | 5180.757 | 2.0613 | 5164.645 | 6316 | 1.936 |
| `rust.wasm.wasmtime` | ok | 5 | 6376.361 | 6373.038 | 6440.016 | 2.5446 | 6452.015 | 40536 | 33.804 |
| `rust.wasm.nwasm` | ok | 5 | 5607.559 | 5596.040 | 5617.315 | 2.2378 | 5606.968 | 7016 | 3.953 |

### `sort_window`

2M 8-element bubble sorts. Part 23 (`amd-avx2-vaes-sha-adx`). Output: `5384552423`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 2552.176 | 2550.853 | 2555.991 | 1.0254 | 2551.945 | 1416 | 0.702 |
| `nurl.native.dispatch-off` | ok | 5 | 2553.427 | 2552.134 | 2556.127 | 1.0259 | 2553.140 | 1388 | 0.726 |
| `nurl.native.march-native` | ok | 5 | 2490.784 | 2488.960 | 2493.054 | 1.0007 | 2490.630 | 1416 | 0.710 |
| `c.native` | ok | 5 | 5819.898 | 5815.097 | 5853.906 | 2.3383 | 5819.552 | 1796 | 0.761 |
| `c.native.march-native` | ok | 5 | 6010.467 | 5988.857 | 6031.119 | 2.4149 | 6010.148 | 1700 | 0.740 |
| `rust.native` | ok | 5 | 2488.955 | 2488.175 | 2491.153 | 1.0000 | 2488.711 | 2152 | 0.951 |
| `rust.native.march-native` | ok | 5 | 2489.237 | 2488.373 | 2491.906 | 1.0001 | 2488.960 | 2136 | 0.949 |
| `nurl.wasm.wasmtime` | ok | 5 | 3890.870 | 3870.440 | 3896.301 | 1.5633 | 3918.157 | 41100 | 11.264 |
| `nurl.wasm.nwasm` | ok | 5 | 4435.587 | 4432.035 | 4443.059 | 1.7821 | 4435.242 | 4396 | 2.691 |
| `c.wasm.wasmtime` | ok | 5 | 2981.780 | 2975.485 | 2986.476 | 1.1980 | 2999.517 | 40496 | 5.341 |
| `c.wasm.nwasm` | ok | 5 | 4236.920 | 4231.906 | 4247.684 | 1.7023 | 4236.548 | 6296 | 2.151 |
| `rust.wasm.wasmtime` | ok | 5 | 2905.422 | 2899.776 | 2909.893 | 1.1673 | 2980.850 | 40976 | 32.962 |
| `rust.wasm.nwasm` | ok | 5 | 4036.833 | 4036.062 | 4048.195 | 1.6219 | 4036.527 | 6984 | 4.874 |

### `bloom_filter`

4M Bloom-filter queries. Part 2 (`intel-avx512ifma-vaes-sha-adx`). Output: `235255863`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 1034.875 | 1033.722 | 1036.419 | 1.3245 | 1034.600 | 1416 | 0.568 |
| `nurl.native.dispatch-off` | ok | 5 | 1034.259 | 1033.503 | 1035.876 | 1.3237 | 1034.117 | 1416 | 0.714 |
| `nurl.native.march-native` | ok | 5 | 1221.172 | 1220.176 | 1222.401 | 1.5629 | 1221.041 | 1416 | 0.525 |
| `c.native` | ok | 5 | 1034.142 | 1033.110 | 1035.634 | 1.3236 | 1034.014 | 1816 | 0.723 |
| `c.native.march-native` | ok | 5 | 1150.575 | 1147.636 | 1154.806 | 1.4726 | 1150.307 | 1808 | 0.567 |
| `rust.native` | ok | 5 | 1033.551 | 1032.117 | 1034.473 | 1.3228 | 1033.193 | 2228 | 0.847 |
| `rust.native.march-native` | ok | 5 | 1008.188 | 1007.265 | 1009.999 | 1.2904 | 1007.883 | 2028 | 0.823 |
| `nurl.wasm.wasmtime` | ok | 5 | 1056.178 | 1054.101 | 1062.900 | 1.3518 | 1076.810 | 43848 | 7.407 |
| `nurl.wasm.nwasm` | ok | 5 | 781.327 | 779.450 | 793.317 | 1.0000 | 781.231 | 4400 | 1.910 |
| `c.wasm.wasmtime` | ok | 5 | 927.861 | 924.303 | 929.959 | 1.1875 | 941.281 | 43664 | 4.291 |
| `c.wasm.nwasm` | ok | 5 | 841.377 | 839.292 | 852.070 | 1.0769 | 840.738 | 6308 | 1.415 |
| `rust.wasm.wasmtime` | ok | 5 | 933.282 | 931.904 | 942.410 | 1.1945 | 984.376 | 44044 | 26.643 |
| `rust.wasm.nwasm` | ok | 5 | 800.968 | 799.160 | 807.990 | 1.0251 | 800.794 | 6948 | 2.465 |

### `hash_join`

5M hash-table probes. Part 9 (`amd-avx512ifma-vaes-sha-adx`). Output: `0`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 1932.603 | 1930.299 | 1938.153 | 1.0011 | 1932.251 | 1424 | 0.637 |
| `nurl.native.dispatch-off` | ok | 5 | 1930.573 | 1928.942 | 1936.392 | 1.0000 | 1930.340 | 1388 | 0.589 |
| `nurl.native.march-native` | ok | 5 | 2315.970 | 2314.264 | 2316.944 | 1.1996 | 2315.692 | 1420 | 0.618 |
| `c.native` | ok | 5 | 2224.329 | 2218.427 | 2225.100 | 1.1522 | 2223.948 | 1712 | 0.655 |
| `c.native.march-native` | ok | 5 | 2239.638 | 2236.999 | 2250.531 | 1.1601 | 2239.316 | 1704 | 0.626 |
| `rust.native` | ok | 5 | 2235.950 | 2233.728 | 2238.692 | 1.1582 | 2235.636 | 2136 | 0.829 |
| `rust.native.march-native` | ok | 5 | 2236.617 | 2236.136 | 2241.341 | 1.1585 | 2236.340 | 2164 | 0.819 |
| `nurl.wasm.wasmtime` | ok | 5 | 3311.991 | 3173.018 | 3314.717 | 1.7155 | 3334.115 | 43372 | 8.277 |
| `nurl.wasm.nwasm` | ok | 5 | 2935.013 | 2929.111 | 2955.501 | 1.5203 | 2934.540 | 4692 | 2.041 |
| `c.wasm.wasmtime` | ok | 5 | 2985.537 | 2979.291 | 2990.376 | 1.5465 | 2999.226 | 41044 | 4.464 |
| `c.wasm.nwasm` | ok | 5 | 2975.810 | 2973.555 | 2980.579 | 1.5414 | 2975.328 | 6444 | 1.563 |
| `rust.wasm.wasmtime` | ok | 5 | 3168.162 | 3158.722 | 3168.766 | 1.6410 | 3223.433 | 43940 | 25.840 |
| `rust.wasm.nwasm` | ok | 5 | 2972.937 | 2966.103 | 2975.973 | 1.5399 | 2972.566 | 6984 | 3.050 |

### `sieve`

Sieve of Eratosthenes to 10M. Part 22 (`intel-avx512ifma-vaes-sha-adx`). Output: `66457900`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 3620.219 | 3596.652 | 3644.225 | 1.0867 | 3619.930 | 11116 | 0.624 |
| `nurl.native.dispatch-off` | ok | 5 | 3634.275 | 3625.976 | 3637.064 | 1.0909 | 3633.901 | 11272 | 0.710 |
| `nurl.native.march-native` | ok | 5 | 3336.244 | 3286.771 | 3387.836 | 1.0014 | 3335.952 | 11268 | 0.674 |
| `c.native` | ok | 5 | 3684.865 | 3664.446 | 3693.763 | 1.1061 | 3684.464 | 11508 | 0.750 |
| `c.native.march-native` | ok | 5 | 3348.593 | 3303.297 | 3353.576 | 1.0051 | 3348.192 | 11532 | 0.642 |
| `rust.native` | ok | 5 | 3635.452 | 3618.927 | 3640.860 | 1.0912 | 3635.042 | 11820 | 0.878 |
| `rust.native.march-native` | ok | 5 | 3331.519 | 3320.108 | 3342.803 | 1.0000 | 3331.219 | 11792 | 0.843 |
| `nurl.wasm.wasmtime` | ok | 5 | 3885.207 | 3877.446 | 3890.158 | 1.1662 | 3910.538 | 50548 | 9.790 |
| `nurl.wasm.nwasm` | ok | 5 | 4206.276 | 4181.953 | 4216.010 | 1.2626 | 4205.860 | 14232 | 2.496 |
| `c.wasm.wasmtime` | ok | 5 | 4471.983 | 4456.451 | 4476.147 | 1.3423 | 4488.917 | 52668 | 5.631 |
| `c.wasm.nwasm` | ok | 5 | 4291.809 | 4267.440 | 4296.723 | 1.2882 | 4291.344 | 16032 | 1.796 |
| `rust.wasm.wasmtime` | ok | 5 | 4207.933 | 4175.903 | 4255.369 | 1.2631 | 4285.549 | 53420 | 33.998 |
| `rust.wasm.nwasm` | ok | 5 | 3898.478 | 3877.662 | 3921.623 | 1.1702 | 3898.150 | 16648 | 3.442 |

### `fib`

Recursive fib(35). Part 8 (`amd-avx512ifma-vaes-sha-adx`). Output: `922746500`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 2023.443 | 2022.092 | 2026.008 | 1.0010 | 2023.198 | 1416 | 0.583 |
| `nurl.native.dispatch-off` | ok | 5 | 2022.416 | 2021.358 | 2025.595 | 1.0005 | 2022.159 | 1416 | 0.577 |
| `nurl.native.march-native` | ok | 5 | 2021.406 | 2020.508 | 2024.454 | 1.0000 | 2021.153 | 1416 | 0.584 |
| `c.native` | ok | 5 | 2120.065 | 2117.072 | 2124.249 | 1.0488 | 2119.771 | 1696 | 0.640 |
| `c.native.march-native` | ok | 5 | 2120.462 | 2117.259 | 2124.141 | 1.0490 | 2120.168 | 1808 | 0.595 |
| `rust.native` | ok | 5 | 2429.505 | 2428.242 | 2430.252 | 1.2019 | 2429.251 | 2148 | 0.816 |
| `rust.native.march-native` | ok | 5 | 2429.337 | 2428.010 | 2431.215 | 1.2018 | 2429.003 | 2120 | 0.808 |
| `nurl.wasm.wasmtime` | ok | 5 | 3372.745 | 3367.650 | 3383.585 | 1.6685 | 3392.076 | 40852 | 8.611 |
| `nurl.wasm.nwasm` | ok | 5 | 2357.535 | 2352.845 | 2386.059 | 1.1663 | 2357.203 | 4448 | 2.454 |
| `c.wasm.wasmtime` | ok | 5 | 3212.879 | 3205.057 | 3264.427 | 1.5894 | 3225.724 | 43520 | 5.613 |
| `c.wasm.nwasm` | ok | 5 | 2358.464 | 2357.945 | 2382.724 | 1.1667 | 2358.161 | 6312 | 1.632 |
| `rust.wasm.wasmtime` | ok | 5 | 3132.325 | 3125.414 | 3138.975 | 1.5496 | 3185.277 | 43640 | 25.484 |
| `rust.wasm.nwasm` | ok | 5 | 2290.241 | 2282.490 | 2340.910 | 1.1330 | 2289.974 | 6844 | 3.549 |

### `collatz`

Longest Collatz chain below 100k. Part 5 (`amd-avx512ifma-vaes-sha-adx`). Output: `685`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 1308.939 | 1307.857 | 1309.522 | 1.0011 | 1308.779 | 1416 | 0.590 |
| `nurl.native.dispatch-off` | ok | 5 | 1308.857 | 1308.390 | 1309.849 | 1.0010 | 1308.728 | 1416 | 0.607 |
| `nurl.native.march-native` | ok | 5 | 1309.188 | 1309.070 | 1311.161 | 1.0013 | 1309.021 | 1416 | 0.595 |
| `c.native` | ok | 5 | 1309.016 | 1308.246 | 1309.704 | 1.0012 | 1308.822 | 1716 | 0.652 |
| `c.native.march-native` | ok | 5 | 1307.910 | 1307.024 | 1310.280 | 1.0003 | 1307.731 | 1792 | 0.634 |
| `rust.native` | ok | 5 | 1308.591 | 1308.279 | 1309.322 | 1.0008 | 1308.472 | 2156 | 0.848 |
| `rust.native.march-native` | ok | 5 | 1307.499 | 1307.344 | 1308.087 | 1.0000 | 1307.291 | 2168 | 0.828 |
| `nurl.wasm.wasmtime` | ok | 5 | 2155.761 | 2153.728 | 2172.689 | 1.6488 | 2174.342 | 41140 | 8.212 |
| `nurl.wasm.nwasm` | ok | 5 | 2128.578 | 2127.623 | 2128.821 | 1.6280 | 2128.379 | 4400 | 2.388 |
| `c.wasm.wasmtime` | ok | 5 | 2157.563 | 2156.448 | 2158.232 | 1.6501 | 2171.464 | 40608 | 5.979 |
| `c.wasm.nwasm` | ok | 5 | 2132.060 | 2131.053 | 2133.011 | 1.6306 | 2131.846 | 6312 | 1.599 |
| `rust.wasm.wasmtime` | ok | 5 | 2159.741 | 2158.665 | 2161.879 | 1.6518 | 2217.526 | 43820 | 26.793 |
| `rust.wasm.nwasm` | ok | 5 | 2132.241 | 2131.588 | 2134.925 | 1.6308 | 2132.030 | 6952 | 3.433 |

### `matmul`

256x256 integer matrix product. Part 13 (`amd-avx512ifma-vaes-sha-adx`). Output: `39321553`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 1820.214 | 1805.029 | 1902.678 | 1.1595 | 1820.036 | 2952 | 0.560 |
| `nurl.native.dispatch-off` | ok | 5 | 1822.366 | 1786.931 | 1911.652 | 1.1609 | 1822.170 | 2948 | 0.587 |
| `nurl.native.march-native` | ok | 5 | 1582.783 | 1562.821 | 1651.552 | 1.0083 | 1582.507 | 2952 | 0.542 |
| `c.native` | ok | 5 | 1824.223 | 1789.546 | 1976.058 | 1.1621 | 1823.996 | 3340 | 0.612 |
| `c.native.march-native` | ok | 5 | 1577.684 | 1563.242 | 1659.512 | 1.0050 | 1577.488 | 3320 | 0.549 |
| `rust.native` | ok | 5 | 1850.002 | 1790.991 | 1896.622 | 1.1785 | 1849.888 | 3596 | 0.793 |
| `rust.native.march-native` | ok | 5 | 1569.798 | 1563.989 | 1638.790 | 1.0000 | 1569.648 | 3672 | 0.781 |
| `nurl.wasm.wasmtime` | ok | 5 | 1656.675 | 1645.214 | 1710.631 | 1.0553 | 1674.178 | 45580 | 6.786 |
| `nurl.wasm.nwasm` | ok | 5 | 1679.205 | 1656.928 | 1738.406 | 1.0697 | 1679.055 | 6036 | 1.990 |
| `c.wasm.wasmtime` | ok | 5 | 1597.089 | 1582.621 | 1674.332 | 1.0174 | 1606.211 | 44408 | 4.334 |
| `c.wasm.nwasm` | ok | 5 | 1668.581 | 1663.915 | 1814.261 | 1.0629 | 1668.353 | 7940 | 1.468 |
| `rust.wasm.wasmtime` | ok | 5 | 1689.046 | 1666.079 | 1780.906 | 1.0760 | 1731.930 | 44700 | 20.507 |
| `rust.wasm.nwasm` | ok | 5 | 1722.959 | 1701.408 | 1761.777 | 1.0976 | 1722.820 | 8508 | 2.793 |

### `json_parse`

20 parses of a 64 KB document. Part 11 (`intel-avx512ifma-vaes-sha-adx`). Output: `2000`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 276.617 | 276.071 | 277.404 | 1.0001 | 276.525 | 2080 | 0.560 |
| `nurl.native.dispatch-off` | ok | 5 | 276.593 | 275.416 | 280.468 | 1.0000 | 276.357 | 2080 | 0.667 |
| `nurl.native.march-native` | ok | 5 | 293.855 | 292.555 | 295.745 | 1.0624 | 293.532 | 2080 | 0.552 |
| `c.native` | ok | 5 | 583.103 | 581.493 | 584.064 | 2.1082 | 582.959 | 2224 | 0.700 |
| `c.native.march-native` | ok | 5 | 581.608 | 578.120 | 583.858 | 2.1028 | 581.531 | 2208 | 0.551 |
| `rust.native` | ok | 5 | 821.533 | 814.062 | 823.315 | 2.9702 | 821.292 | 2756 | 0.762 |
| `rust.native.march-native` | ok | 5 | 815.123 | 813.917 | 819.953 | 2.9470 | 814.975 | 2768 | 0.704 |
| `nurl.wasm.wasmtime` | ok | 5 | 753.204 | 740.541 | 754.498 | 2.7231 | 796.133 | 46964 | 7.459 |
| `nurl.wasm.nwasm` | ok | 5 | 737.386 | 733.806 | 754.403 | 2.6660 | 737.241 | 6652 | 2.222 |
| `c.wasm.wasmtime` | ok | 5 | 488.699 | 487.801 | 493.363 | 1.7669 | 516.368 | 41828 | 4.218 |
| `c.wasm.nwasm` | ok | 5 | 356.017 | 354.786 | 367.208 | 1.2872 | 355.777 | 7352 | 1.315 |
| `rust.wasm.wasmtime` | ok | 5 | 701.743 | 700.019 | 712.892 | 2.5371 | 778.071 | 41504 | 23.939 |
| `rust.wasm.nwasm` | ok | 5 | 715.977 | 710.282 | 719.751 | 2.5886 | 715.490 | 7840 | 2.712 |

### `nbody`

500k n-body integration steps. Part 14 (`intel-avx512ifma-vaes-sha-adx`). Output: `4595259045357180835`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 2552.329 | 2510.206 | 2573.611 | 1.0953 | 2552.019 | 1416 | 0.574 |
| `nurl.native.dispatch-off` | ok | 5 | 2549.199 | 2530.174 | 2572.009 | 1.0940 | 2548.857 | 1416 | 0.673 |
| `nurl.native.march-native` | ok | 5 | 2936.472 | 2898.338 | 2972.662 | 1.2602 | 2936.115 | 1416 | 0.670 |
| `c.native` | ok | 5 | 2637.030 | 2612.601 | 2685.190 | 1.1317 | 2636.650 | 1808 | 0.751 |
| `c.native.march-native` | ok | 5 | 2895.650 | 2869.911 | 2950.700 | 1.2427 | 2895.372 | 1800 | 0.592 |
| `rust.native` | ok | 5 | 2330.177 | 2196.500 | 2382.719 | 1.0000 | 2329.928 | 2144 | 0.867 |
| `rust.native.march-native` | ok | 5 | 2380.145 | 2363.858 | 2428.961 | 1.0214 | 2379.825 | 2156 | 0.825 |
| `nurl.wasm.wasmtime` | ok | 5 | 2653.846 | 2596.689 | 2663.653 | 1.1389 | 2676.470 | 41028 | 9.031 |
| `nurl.wasm.nwasm` | ok | 5 | 2672.589 | 2636.643 | 2705.074 | 1.1469 | 2672.200 | 4532 | 1.950 |
| `c.wasm.wasmtime` | ok | 5 | 2482.092 | 2473.858 | 2505.931 | 1.0652 | 2496.939 | 40552 | 4.877 |
| `c.wasm.nwasm` | ok | 5 | 2516.554 | 2491.511 | 2549.232 | 1.0800 | 2516.154 | 6400 | 1.559 |
| `rust.wasm.wasmtime` | ok | 5 | 2524.393 | 2465.313 | 2569.944 | 1.0833 | 2583.845 | 43568 | 27.288 |
| `rust.wasm.nwasm` | ok | 5 | 2678.857 | 2648.217 | 2751.130 | 1.1496 | 2678.557 | 6888 | 3.153 |

### `safe_record_array`

10M by-value record updates in a Vec. Part 20 (`amd-avx512ifma-vaes-sha-adx`). Output: `2141196011152232362`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 4258.921 | 4167.242 | 4350.284 | 1.1336 | 4258.637 | 1560 | 0.564 |
| `nurl.native.dispatch-off` | ok | 5 | 4274.543 | 4206.733 | 4477.544 | 1.1377 | 4274.269 | 1556 | 0.558 |
| `nurl.native.march-native` | ok | 5 | 4305.897 | 4274.412 | 4381.800 | 1.1461 | 4305.619 | 1560 | 0.530 |
| `c.native` | ok | 5 | 3757.042 | 3699.578 | 3809.206 | 1.0000 | 3756.745 | 1920 | 0.615 |
| `c.native.march-native` | ok | 5 | 3890.784 | 3758.306 | 3988.137 | 1.0356 | 3890.464 | 1828 | 0.574 |
| `rust.native` | ok | 5 | 4172.859 | 4058.857 | 4379.252 | 1.1107 | 4172.621 | 2264 | 0.819 |
| `rust.native.march-native` | ok | 5 | 4383.105 | 4233.578 | 4476.558 | 1.1666 | 4382.802 | 2232 | 0.778 |
| `nurl.wasm.wasmtime` | ok | 5 | 5046.708 | 4997.543 | 5127.922 | 1.3433 | 5069.069 | 42568 | 7.732 |
| `nurl.wasm.nwasm` | ok | 5 | 5375.727 | 5324.937 | 5623.502 | 1.4308 | 5372.161 | 4680 | 1.892 |
| `c.wasm.wasmtime` | ok | 5 | 4880.747 | 4853.386 | 5058.576 | 1.2991 | 4889.678 | 44000 | 4.166 |
| `c.wasm.nwasm` | ok | 5 | 5194.997 | 5103.892 | 5296.865 | 1.3827 | 5194.717 | 6544 | 1.403 |
| `rust.wasm.wasmtime` | ok | 5 | 4843.264 | 4726.839 | 4884.909 | 1.2891 | 4886.685 | 40392 | 21.797 |
| `rust.wasm.nwasm` | ok | 5 | 5596.622 | 5557.867 | 5703.821 | 1.4896 | 5595.805 | 7088 | 2.642 |

### `payload_state_machine`

10M events through an enum/result state machine. Part 16 (`amd-avx512ifma-vaes-sha-adx`). Output: `5505773189712423741`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 6593.759 | 6295.842 | 6770.103 | 1.0934 | 6592.956 | 1424 | 0.595 |
| `nurl.native.dispatch-off` | ok | 5 | 6416.047 | 6056.290 | 6639.587 | 1.0639 | 6415.623 | 1428 | 0.689 |
| `nurl.native.march-native` | ok | 5 | 6426.697 | 6375.698 | 6570.849 | 1.0657 | 6426.141 | 1428 | 0.554 |
| `c.native` | ok | 5 | 6199.066 | 6164.710 | 6412.614 | 1.0280 | 6198.578 | 1700 | 0.642 |
| `c.native.march-native` | ok | 5 | 6205.846 | 6182.289 | 6443.585 | 1.0291 | 6205.459 | 1692 | 0.609 |
| `rust.native` | ok | 5 | 6191.754 | 6163.342 | 6246.854 | 1.0267 | 6191.344 | 2188 | 0.844 |
| `rust.native.march-native` | ok | 5 | 6030.491 | 5711.383 | 6143.315 | 1.0000 | 6029.996 | 2192 | 0.833 |
| `nurl.wasm.wasmtime` | ok | 5 | 13105.094 | 12866.043 | 13241.531 | 2.1731 | 13126.677 | 44176 | 7.434 |
| `nurl.wasm.nwasm` | ok | 5 | 12587.854 | 12257.607 | 12689.559 | 2.0874 | 12586.840 | 4680 | 2.017 |
| `c.wasm.wasmtime` | ok | 5 | 9096.496 | 8938.968 | 9266.443 | 1.5084 | 9107.931 | 42560 | 4.477 |
| `c.wasm.nwasm` | ok | 5 | 8655.583 | 8332.085 | 8732.294 | 1.4353 | 8654.845 | 6400 | 1.459 |
| `rust.wasm.wasmtime` | ok | 5 | 8852.824 | 8636.262 | 8973.441 | 1.4680 | 8898.726 | 40336 | 21.495 |
| `rust.wasm.nwasm` | ok | 5 | 9304.702 | 9214.525 | 9347.966 | 1.5429 | 9303.955 | 6908 | 2.903 |

### `captured_closure_queue`

10M calls through a queue of 16 closures. Part 3 (`amd-avx2-vaes-sha-adx`). Output: `6380078867738382757`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 8867.184 | 8865.564 | 8911.772 | 1.1365 | 8866.656 | 1436 | 0.689 |
| `nurl.native.dispatch-off` | ok | 5 | 8882.175 | 8866.293 | 8926.953 | 1.1384 | 8881.623 | 1436 | 0.720 |
| `nurl.native.march-native` | ok | 5 | 8865.599 | 8856.607 | 8882.685 | 1.1362 | 8864.777 | 1436 | 0.703 |
| `c.native` | ok | 5 | 8326.319 | 8310.439 | 8342.444 | 1.0671 | 8325.645 | 1796 | 0.789 |
| `c.native.march-native` | ok | 5 | 7802.519 | 7794.017 | 7832.519 | 1.0000 | 7801.895 | 1728 | 0.732 |
| `rust.native` | ok | 5 | 9887.905 | 9883.969 | 9908.841 | 1.2673 | 9887.027 | 2168 | 0.996 |
| `rust.native.march-native` | ok | 5 | 9889.652 | 9886.010 | 9912.258 | 1.2675 | 9889.180 | 2140 | 0.969 |
| `nurl.wasm.wasmtime` | ok | 5 | 13777.543 | 13760.393 | 13833.583 | 1.7658 | 13827.477 | 42688 | 10.681 |
| `nurl.wasm.nwasm` | ok | 5 | 17086.328 | 17046.425 | 17648.006 | 2.1898 | 17085.181 | 4716 | 3.025 |
| `c.wasm.wasmtime` | ok | 5 | 14106.907 | 14087.714 | 14228.319 | 1.8080 | 14131.487 | 43584 | 6.125 |
| `c.wasm.nwasm` | ok | 5 | 15391.390 | 15341.075 | 15414.536 | 1.9726 | 15389.905 | 6312 | 2.955 |
| `rust.wasm.wasmtime` | ok | 5 | 15042.274 | 15023.427 | 15081.472 | 1.9279 | 15126.149 | 43576 | 34.985 |
| `rust.wasm.nwasm` | ok | 5 | 17059.657 | 17010.709 | 17774.306 | 2.1864 | 17058.412 | 6892 | 4.811 |

### `dynamic_method_mix`

10M two-method calls on 64 trait objects. Part 7 (`amd-avx512ifma-vaes-sha-adx`). Output: `4212374204251174567`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 10093.900 | 9873.240 | 10121.839 | 1.0625 | 10093.134 | 1436 | 0.643 |
| `nurl.native.dispatch-off` | ok | 5 | 9951.852 | 9776.541 | 10178.185 | 1.0476 | 9950.947 | 1436 | 0.609 |
| `nurl.native.march-native` | ok | 5 | 9997.100 | 9672.349 | 10288.728 | 1.0523 | 9996.169 | 1432 | 0.633 |
| `c.native` | ok | 5 | 9524.027 | 9199.159 | 9652.693 | 1.0025 | 9523.358 | 1696 | 0.642 |
| `c.native.march-native` | ok | 5 | 9499.815 | 9494.405 | 9844.540 | 1.0000 | 9499.014 | 1808 | 0.597 |
| `rust.native` | ok | 5 | 9905.342 | 9785.682 | 10002.331 | 1.0427 | 9904.812 | 2152 | 0.897 |
| `rust.native.march-native` | ok | 5 | 9976.878 | 9765.684 | 10084.647 | 1.0502 | 9975.992 | 2172 | 0.869 |
| `nurl.wasm.wasmtime` | ok | 5 | 14057.787 | 13470.715 | 14197.502 | 1.4798 | 14087.006 | 42440 | 7.818 |
| `nurl.wasm.nwasm` | ok | 5 | 16287.920 | 16079.250 | 16564.639 | 1.7146 | 16287.007 | 4724 | 2.090 |
| `c.wasm.wasmtime` | ok | 5 | 12989.483 | 12656.514 | 13148.782 | 1.3673 | 12997.039 | 43976 | 4.901 |
| `c.wasm.nwasm` | ok | 5 | 15957.876 | 15585.965 | 16189.539 | 1.6798 | 15954.245 | 6388 | 1.980 |
| `rust.wasm.wasmtime` | ok | 5 | 14305.107 | 13948.743 | 14484.484 | 1.5058 | 14348.590 | 40812 | 22.069 |
| `rust.wasm.nwasm` | ok | 5 | 15866.484 | 15860.913 | 16127.421 | 1.6702 | 15865.427 | 6916 | 3.010 |

### `csv_table_pipeline`

4 parses + scans of a 100k-row RFC 4180 table. Part 6 (`intel-avx512ifma-vaes-sha-adx`). Output: `7164823160966689843`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 5023.920 | 5014.245 | 5031.825 | 1.0013 | 5023.372 | 21056 | 0.576 |
| `nurl.native.dispatch-off` | ok | 5 | 5017.444 | 5015.530 | 5053.969 | 1.0000 | 5016.690 | 21056 | 0.701 |
| `nurl.native.march-native` | ok | 5 | 5154.605 | 5136.678 | 5184.937 | 1.0273 | 5153.997 | 21056 | 0.577 |
| `c.native` | ok | 5 | 6955.017 | 6753.248 | 7281.258 | 1.3862 | 6954.506 | 24916 | 0.723 |
| `c.native.march-native` | ok | 5 | 6773.886 | 6639.256 | 7142.718 | 1.3501 | 6773.385 | 24812 | 0.593 |
| `rust.native` | ok | 5 | 5492.025 | 5483.560 | 5556.570 | 1.0946 | 5491.409 | 26476 | 0.906 |
| `rust.native.march-native` | ok | 5 | 5560.375 | 5551.770 | 5586.051 | 1.1082 | 5559.648 | 26492 | 0.830 |
| `nurl.wasm.wasmtime` | ok | 5 | 11280.823 | 11244.809 | 11356.918 | 2.2483 | 11333.938 | 68356 | 6.839 |
| `nurl.wasm.nwasm` | ok | 5 | 10571.341 | 10525.884 | 10630.603 | 2.1069 | 10570.138 | 25868 | 1.832 |
| `c.wasm.wasmtime` | ok | 5 | 8924.454 | 8833.635 | 9092.628 | 1.7787 | 8947.625 | 82692 | 3.876 |
| `c.wasm.nwasm` | ok | 5 | 8838.558 | 8422.381 | 9025.093 | 1.7616 | 8837.395 | 43088 | 1.627 |
| `rust.wasm.wasmtime` | ok | 5 | 8903.299 | 8893.258 | 8949.824 | 1.7745 | 8960.670 | 77428 | 24.247 |
| `rust.wasm.nwasm` | ok | 5 | 8284.476 | 8278.527 | 8508.429 | 1.6511 | 8283.671 | 42132 | 2.474 |

### `chacha20`

ChaCha20 over 16 MiB (RFC 8439). Part 4 (`amd-avx512ifma-vaes-sha-adx`). Output: `8394054855872980010`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 320.607 | 320.335 | 321.058 | 1.0000 | 320.492 | 1560 | 0.585 |
| `nurl.native.dispatch-off` | ok | 5 | 1082.426 | 1082.095 | 1095.695 | 3.3762 | 1082.266 | 1572 | 0.642 |
| `nurl.native.march-native` | ok | 5 | 320.796 | 320.451 | 321.420 | 1.0006 | 320.676 | 1568 | 0.603 |
| `c.native` | ok | 5 | 3094.386 | 3091.898 | 3109.421 | 9.6516 | 3094.163 | 1820 | 0.657 |
| `c.native.march-native` | ok | 5 | 2508.591 | 2507.089 | 2518.873 | 7.8245 | 2508.369 | 1928 | 0.629 |
| `rust.native` | ok | 5 | 3376.322 | 3365.761 | 3388.322 | 10.5310 | 3376.067 | 2152 | 0.839 |
| `rust.native.march-native` | ok | 5 | 2729.107 | 2720.229 | 2743.412 | 8.5123 | 2728.869 | 2168 | 0.832 |
| `nurl.wasm.wasmtime` | ok | 5 | 3120.852 | 3112.950 | 3139.745 | 9.7342 | 3154.943 | 46628 | 9.708 |
| `nurl.wasm.nwasm` | ok | 5 | 3078.343 | 3076.526 | 3087.915 | 9.6016 | 3078.116 | 4812 | 2.135 |
| `c.wasm.wasmtime` | ok | 5 | 3607.634 | 3595.446 | 3645.461 | 11.2525 | 3622.993 | 40724 | 4.793 |
| `c.wasm.nwasm` | ok | 5 | 3816.562 | 3813.807 | 3830.568 | 11.9042 | 3816.226 | 6468 | 1.836 |
| `rust.wasm.wasmtime` | ok | 5 | 3584.142 | 3577.397 | 3601.803 | 11.1792 | 3644.410 | 43824 | 26.518 |
| `rust.wasm.nwasm` | ok | 5 | 3909.214 | 3903.788 | 3914.714 | 12.1932 | 3908.570 | 6996 | 3.333 |

### `poly1305`

Poly1305 MACs over 64 MiB (RFC 8439). Part 17 (`intel-avx512ifma-vaes-sha-adx`). Output: `8248528072407566179`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 752.141 | 732.282 | 776.442 | 1.0228 | 751.879 | 1440 | 0.730 |
| `nurl.native.dispatch-off` | ok | 5 | 1820.627 | 1753.617 | 1884.747 | 2.4758 | 1820.384 | 1436 | 0.702 |
| `nurl.native.march-native` | ok | 5 | 735.374 | 722.567 | 770.193 | 1.0000 | 735.182 | 1436 | 0.585 |
| `c.native` | ok | 5 | 1942.814 | 1859.750 | 1947.807 | 2.6419 | 1942.339 | 1928 | 0.676 |
| `c.native.march-native` | ok | 5 | 1770.071 | 1737.491 | 1808.176 | 2.4070 | 1769.753 | 1828 | 0.600 |
| `rust.native` | ok | 5 | 1916.450 | 1868.346 | 1970.963 | 2.6061 | 1916.252 | 2180 | 0.904 |
| `rust.native.march-native` | ok | 5 | 1791.217 | 1733.487 | 1801.259 | 2.4358 | 1790.968 | 2208 | 0.809 |
| `nurl.wasm.wasmtime` | ok | 5 | 6917.300 | 6761.818 | 7162.141 | 9.4065 | 6951.983 | 42048 | 8.189 |
| `nurl.wasm.nwasm` | ok | 5 | 5412.506 | 5320.755 | 5505.822 | 7.3602 | 5412.124 | 4660 | 2.117 |
| `c.wasm.wasmtime` | ok | 5 | 6524.810 | 6463.547 | 6552.546 | 8.8728 | 6539.622 | 43888 | 6.198 |
| `c.wasm.nwasm` | ok | 5 | 4661.510 | 4491.548 | 4713.565 | 6.3390 | 4661.104 | 6384 | 1.501 |
| `rust.wasm.wasmtime` | ok | 5 | 7625.340 | 7562.379 | 7755.269 | 10.3693 | 7682.109 | 42856 | 26.899 |
| `rust.wasm.nwasm` | ok | 5 | 4678.792 | 4579.351 | 4782.915 | 6.3625 | 4678.100 | 6940 | 3.435 |

### `blake2b`

BLAKE2b-512 over 32 MiB (RFC 7693). Part 1 (`intel-avx512ifma-vaes-sha-adx`). Output: `1931941996404473087`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 4043.426 | 4040.311 | 4064.397 | 1.0408 | 4043.345 | 1392 | 0.598 |
| `nurl.native.dispatch-off` | ok | 5 | 4047.832 | 4037.997 | 4059.445 | 1.0420 | 4047.694 | 1440 | 0.649 |
| `nurl.native.march-native` | ok | 5 | 3884.759 | 3871.864 | 3893.247 | 1.0000 | 3884.542 | 1436 | 0.601 |
| `c.native` | ok | 5 | 4902.343 | 4870.104 | 4923.336 | 1.2619 | 4902.126 | 1924 | 0.720 |
| `c.native.march-native` | ok | 5 | 4740.326 | 4722.129 | 4763.879 | 1.2202 | 4740.266 | 1936 | 0.615 |
| `rust.native` | ok | 5 | 5190.130 | 5178.196 | 5204.235 | 1.3360 | 5189.854 | 2152 | 0.866 |
| `rust.native.march-native` | ok | 5 | 5011.837 | 4990.590 | 5033.090 | 1.2901 | 5011.774 | 2148 | 0.851 |
| `nurl.wasm.wasmtime` | ok | 5 | 4285.991 | 4259.535 | 4287.822 | 1.1033 | 4345.007 | 43192 | 8.927 |
| `nurl.wasm.nwasm` | ok | 5 | 4215.639 | 4196.755 | 4248.878 | 1.0852 | 4215.529 | 4824 | 2.248 |
| `c.wasm.wasmtime` | ok | 5 | 5527.407 | 5519.381 | 5564.941 | 1.4228 | 5548.450 | 43380 | 5.475 |
| `c.wasm.nwasm` | ok | 5 | 6350.979 | 6330.547 | 6368.695 | 1.6348 | 6350.737 | 6404 | 1.733 |
| `rust.wasm.wasmtime` | ok | 5 | 7982.562 | 7856.366 | 8035.936 | 2.0548 | 8059.154 | 42744 | 32.514 |
| `rust.wasm.nwasm` | ok | 5 | 7689.815 | 7679.363 | 7732.907 | 1.9795 | 7688.275 | 6556 | 3.119 |

### `sha512`

SHA-512 over 16 MiB (FIPS 180-4). Part 21 (`amd-avx512ifma-vaes-sha-adx`). Output: `6821780943419649564`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 2797.110 | 2768.190 | 2819.179 | 1.1350 | 2796.814 | 1436 | 0.550 |
| `nurl.native.dispatch-off` | ok | 5 | 2816.649 | 2751.349 | 2829.385 | 1.1429 | 2816.059 | 1436 | 0.548 |
| `nurl.native.march-native` | ok | 5 | 2557.150 | 2531.591 | 2569.535 | 1.0376 | 2556.856 | 1436 | 0.567 |
| `c.native` | ok | 5 | 3125.469 | 3118.391 | 3164.719 | 1.2682 | 3125.212 | 1888 | 0.606 |
| `c.native.march-native` | ok | 5 | 2603.991 | 2587.933 | 2722.323 | 1.0566 | 2603.672 | 1932 | 0.579 |
| `rust.native` | ok | 5 | 3036.241 | 2993.367 | 3055.834 | 1.2320 | 3035.976 | 2136 | 0.829 |
| `rust.native.march-native` | ok | 5 | 2464.484 | 2424.107 | 2494.976 | 1.0000 | 2464.154 | 2172 | 0.768 |
| `nurl.wasm.wasmtime` | ok | 5 | 3263.205 | 3244.345 | 3376.712 | 1.3241 | 3289.856 | 45948 | 7.333 |
| `nurl.wasm.nwasm` | ok | 5 | 3398.250 | 3360.628 | 3422.167 | 1.3789 | 3397.364 | 4776 | 1.881 |
| `c.wasm.wasmtime` | ok | 5 | 3541.739 | 3461.154 | 3602.300 | 1.4371 | 3551.868 | 40320 | 3.993 |
| `c.wasm.nwasm` | ok | 5 | 3847.703 | 3819.209 | 3991.534 | 1.5613 | 3847.353 | 6336 | 1.452 |
| `rust.wasm.wasmtime` | ok | 5 | 3538.771 | 3465.284 | 3548.868 | 1.4359 | 3576.503 | 43464 | 20.663 |
| `rust.wasm.nwasm` | ok | 5 | 3744.609 | 3725.311 | 3814.224 | 1.5194 | 3743.987 | 6572 | 2.687 |

### `x25519`

1000 chained X25519 scalar mults (RFC 7748). Part 24 (`amd-avx2-vaes-sha-adx`). Output: `293414653143968088`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 3013.228 | 3011.564 | 3019.114 | 1.0000 | 3012.922 | 1448 | 0.690 |
| `nurl.native.dispatch-off` | ok | 5 | 3930.165 | 3924.255 | 3946.034 | 1.3043 | 3929.779 | 1448 | 0.702 |
| `nurl.native.march-native` | ok | 5 | 3049.467 | 3043.474 | 3082.906 | 1.0120 | 3049.192 | 1440 | 0.690 |
| `c.native` | ok | 5 | 5306.346 | 5298.923 | 5316.156 | 1.7610 | 5305.881 | 1728 | 0.766 |
| `c.native.march-native` | ok | 5 | 5180.768 | 5176.586 | 5198.438 | 1.7193 | 5180.364 | 1728 | 0.734 |
| `rust.native` | ok | 5 | 5086.716 | 5083.113 | 5111.008 | 1.6881 | 5086.280 | 2180 | 0.981 |
| `rust.native.march-native` | ok | 5 | 5216.825 | 5197.756 | 5246.731 | 1.7313 | 5216.434 | 2208 | 0.958 |
| `nurl.wasm.wasmtime` | ok | 5 | 28358.498 | 28283.690 | 29238.498 | 9.4113 | 28409.001 | 46732 | 11.697 |
| `nurl.wasm.nwasm` | ok | 5 | 14225.072 | 14212.303 | 14245.041 | 4.7209 | 14224.153 | 5716 | 2.984 |
| `c.wasm.wasmtime` | ok | 5 | 37232.562 | 37080.195 | 37554.879 | 12.3564 | 37269.114 | 55204 | 5.671 |
| `c.wasm.nwasm` | ok | 5 | 14932.434 | 14881.267 | 15155.341 | 4.9556 | 14931.331 | 14572 | 2.481 |
| `rust.wasm.wasmtime` | ok | 5 | 42611.041 | 42570.560 | 42614.728 | 14.1413 | 42706.062 | 51812 | 32.712 |
| `rust.wasm.nwasm` | ok | 5 | 15296.503 | 15067.458 | 15698.225 | 5.0765 | 15295.380 | 16888 | 4.062 |

## Compile time

Median wall ms of the whole build of each artefact (NURL native: `nurlc` + clang).

| Benchmark | `nurl.native` | `nurl.native.march-native` | `nurl.wasm` | `c.native` | `c.native.march-native` | `c.wasm` | `rust.native` | `rust.native.march-native` | `rust.wasm` |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| _(floor)_ | _48.206_ | _47.673_ | _36.753_ | _17.190_ | _17.129_ | _23.112_ | _40.993_ | _40.859_ | _49.987_ |
| `lcg` | 56.498 | 55.487 | 40.273 | 21.494 | 21.025 | 23.826 | 48.758 | 44.894 | 54.655 |
| `packet_classifier` | 74.800 | 97.859 | 61.327 | 33.925 | 35.550 | 36.241 | 64.441 | 69.426 | 79.373 |
| `ring_write` | 74.808 | 77.503 | 61.310 | 28.091 | 30.098 | 29.304 | 62.500 | 64.652 | 73.637 |
| `histogram_bins` | 68.136 | 70.229 | 52.899 | 26.761 | 25.811 | 24.469 | 55.670 | 52.965 | 63.689 |
| `prefix_scan` | 73.458 | 74.717 | 60.240 | 32.630 | 33.813 | 31.251 | 64.226 | 64.197 | 69.707 |
| `binary_search` | 101.053 | 103.823 | 89.687 | 40.801 | 44.044 | 45.104 | 84.145 | 93.817 | 97.502 |
| `sort_window` | 95.601 | 97.563 | 91.902 | 39.398 | 42.148 | 40.142 | 82.993 | 84.779 | 95.181 |
| `bloom_filter` | 74.562 | 74.643 | 60.120 | 27.883 | 29.127 | 26.066 | 60.734 | 58.883 | 69.336 |
| `hash_join` | 139.017 | 147.665 | 120.191 | 59.312 | 74.066 | 35.428 | 96.384 | 114.113 | 133.374 |
| `sieve` | 93.488 | 101.308 | 72.478 | 41.276 | 43.901 | 32.449 | 83.915 | 88.725 | 92.368 |
| `fib` | 69.713 | 70.974 | 57.603 | 32.424 | 32.718 | 34.688 | 62.009 | 64.014 | 72.586 |
| `collatz` | 72.550 | 90.197 | 61.873 | 31.546 | 44.364 | 36.183 | 74.884 | 65.725 | 73.487 |
| `matmul` | 71.354 | 78.897 | 58.605 | 33.626 | 41.264 | 29.832 | 70.377 | 78.729 | 74.212 |
| `json_parse` | 294.754 | 300.613 | 227.947 | 50.299 | 50.244 | 26.101 | 137.011 | 137.440 | 118.784 |
| `nbody` | 79.242 | 83.815 | 72.060 | 42.112 | 40.718 | 54.179 | 73.688 | 81.639 | 93.016 |
| `safe_record_array` | 179.259 | 183.342 | 87.532 | 36.703 | 40.263 | 31.486 | 77.982 | 82.434 | 83.383 |
| `payload_state_machine` | 157.032 | 159.974 | 99.661 | 39.744 | 42.289 | 34.114 | 84.322 | 87.590 | 94.295 |
| `captured_closure_queue` | 271.879 | 273.199 | 166.227 | 52.311 | 55.162 | 40.607 | 127.058 | 134.026 | 126.020 |
| `dynamic_method_mix` | 223.172 | 222.678 | 118.071 | 45.781 | 49.140 | 36.901 | 107.085 | 112.978 | 113.750 |
| `csv_table_pipeline` | 492.078 | 506.408 | 385.177 | 112.756 | 119.958 | 26.900 | 201.057 | 208.937 | 202.976 |
| `chacha20` | 466.049 | 386.392 | 658.696 | 55.564 | 56.969 | 37.093 | 101.428 | 108.181 | 109.328 |
| `poly1305` | 329.379 | 303.436 | 304.207 | 57.561 | 55.213 | 30.500 | 108.471 | 111.893 | 114.911 |
| `blake2b` | 382.264 | 371.880 | 255.939 | 55.978 | 64.219 | 32.419 | 122.586 | 133.878 | 127.861 |
| `sha512` | 264.605 | 270.061 | 159.726 | 56.436 | 52.218 | 38.240 | 89.699 | 99.578 | 92.619 |
| `x25519` | 1346.248 | 1415.114 | 889.139 | 567.895 | 526.178 | 41.229 | 649.780 | 636.691 | 672.322 |

## Artefact size

Bytes as built, and after removing debug information: native with `strip`, wasm with
every custom section removed. The `.debug_*` sections and custom sections present are
in the JSON (`facts`).

| Benchmark | `nurl.native` | `nurl.native.march-native` | `nurl.wasm` | `c.native` | `c.native.march-native` | `c.wasm` | `rust.native` | `rust.native.march-native` | `rust.wasm` |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `lcg` | 11192 / 7800 | 11288 / 7896 | 25511 / 25511 | 6176 / 4520 | 6272 / 4616 | 952023 / 20786 | 4493016 / 337472 | 4493112 / 337568 | 2188650 / 52530 |
| `packet_classifier` | 11176 / 7784 | 11336 / 7944 | 25437 / 25437 | 6160 / 4488 | 6400 / 4728 | 952047 / 20713 | 4493416 / 337608 | 4493656 / 337848 | 2188562 / 52259 |
| `ring_write` | 11496 / 8008 | 11592 / 8104 | 25538 / 25538 | 6352 / 4656 | 6440 / 4776 | 952321 / 20785 | 4493416 / 337656 | 4493624 / 337864 | 2188603 / 52342 |
| `histogram_bins` | 11768 / 8280 | 12456 / 8968 | 25635 / 25635 | 6592 / 4896 | 7328 / 5656 | 952522 / 20868 | 4493680 / 337896 | 4494512 / 338728 | 2188707 / 52422 |
| `prefix_scan` | 11416 / 8024 | 11400 / 8008 | 25888 / 25888 | 6424 / 4760 | 6424 / 4760 | 953296 / 21147 | 4493648 / 337880 | 4493648 / 337880 | 2188962 / 52695 |
| `binary_search` | 12368 / 8912 | 12496 / 9040 | 25647 / 25647 | 6744 / 5080 | 7064 / 5400 | 953053 / 21293 | 4494360 / 338576 | 4494744 / 338960 | 2189499 / 53162 |
| `sort_window` | 11608 / 8184 | 11608 / 8184 | 25914 / 25914 | 6408 / 4744 | 6488 / 4824 | 953593 / 21244 | 4493744 / 337976 | 4493744 / 337976 | 2189059 / 52792 |
| `bloom_filter` | 11672 / 8184 | 11976 / 8488 | 25778 / 25778 | 6512 / 4816 | 6816 / 5120 | 953585 / 21009 | 4493608 / 337832 | 4493704 / 337928 | 2188821 / 52548 |
| `hash_join` | 18992 / 15472 | 16368 / 12848 | 27818 / 27818 | 8480 / 6784 | 11200 / 9504 | 960652 / 23026 | 4495824 / 340072 | 4498512 / 342760 | 2191138 / 54830 |
| `sieve` | 11816 / 8328 | 12376 / 8888 | 25616 / 25616 | 7016 / 5264 | 7416 / 5664 | 953223 / 21485 | 4492992 / 337576 | 4493552 / 338136 | 2188591 / 52424 |
| `fib` | 11200 / 7768 | 11200 / 7768 | 25436 / 25436 | 6272 / 4584 | 6272 / 4584 | 952012 / 20711 | 4492560 / 337144 | 4492560 / 337144 | 2188197 / 52114 |
| `collatz` | 11112 / 7720 | 11416 / 8024 | 25421 / 25421 | 6136 / 4472 | 6248 / 4584 | 952064 / 20698 | 4492448 / 337064 | 4492544 / 337160 | 2188175 / 52101 |
| `matmul` | 12120 / 8632 | 17608 / 14120 | 25883 / 25883 | 7096 / 5344 | 12696 / 10944 | 953856 / 21729 | 4493840 / 338240 | 4499696 / 344096 | 2189317 / 53079 |
| `json_parse` | 40632 / 33000 | 40728 / 33096 | 47358 / 47358 | 10040 / 7968 | 10024 / 7952 | 1045291 / 29913 | 4507144 / 348856 | 4507160 / 348872 | 2219733 / 77383 |
| `nbody` | 13040 / 9584 | 13056 / 9600 | 27489 / 27489 | 8112 / 6264 | 7968 / 6120 | 956164 / 22676 | 4494312 / 338936 | 4494280 / 338904 | 2189867 / 53803 |
| `safe_record_array` | 32344 / 25864 | 32856 / 26376 | 36591 / 36591 | 6872 / 5144 | 8552 / 6824 | 955771 / 21938 | 4494552 / 338512 | 4494984 / 338944 | 2190015 / 53502 |
| `payload_state_machine` | 26576 / 20856 | 26608 / 20888 | 33564 / 33564 | 7048 / 5280 | 7048 / 5280 | 958029 / 21890 | 4495216 / 339112 | 4495248 / 339144 | 2190264 / 53672 |
| `captured_closure_queue` | 37408 / 29944 | 37408 / 29944 | 39388 / 39388 | 9120 / 7088 | 9152 / 7120 | 961994 / 23456 | 4500288 / 342088 | 4500272 / 342072 | 2193399 / 55504 |
| `dynamic_method_mix` | 36504 / 29152 | 36504 / 29152 | 38255 / 38255 | 8872 / 6608 | 8904 / 6640 | 959354 / 22634 | 4498336 / 340888 | 4498480 / 341032 | 2192089 / 54736 |
| `csv_table_pipeline` | 69192 / 61344 | 69464 / 61616 | 70240 / 70240 | 17232 / 15136 | 17792 / 15696 | 988574 / 30491 | 4505104 / 348512 | 4505808 / 349216 | 2199785 / 62681 |
| `chacha20` | 45568 / 39456 | 39632 / 33296 | 39492 / 39492 | 7648 / 5928 | 8320 / 6600 | 959651 / 22481 | 4494016 / 338584 | 4494640 / 339208 | 2189791 / 53609 |
| `poly1305` | 38440 / 31872 | 36816 / 29920 | 35015 / 35015 | 7520 / 5800 | 7552 / 5832 | 957698 / 22300 | 4493824 / 338392 | 4493680 / 338248 | 2189483 / 53290 |
| `blake2b` | 39208 / 32816 | 40120 / 33728 | 43410 / 43410 | 9072 / 7256 | 9808 / 7992 | 962177 / 23847 | 4496400 / 340904 | 4496976 / 341480 | 2191875 / 55593 |
| `sha512` | 36736 / 30136 | 36976 / 30376 | 41565 / 41565 | 8368 / 6584 | 9872 / 8088 | 958693 / 23155 | 4495056 / 339568 | 4496576 / 341088 | 2190816 / 54544 |
| `x25519` | 46832 / 40816 | 45552 / 39536 | 48744 / 48744 | 40312 / 38592 | 34168 / 32448 | 1203806 / 76839 | 4527024 / 371592 | 4521520 / 366088 | 2244464 / 108356 |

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
| `lcg` | `5013499978263536346` | 13 / 13 | — |
| `packet_classifier` | `3449592071` | 13 / 13 | — |
| `ring_write` | `6773938213699575018` | 13 / 13 | — |
| `histogram_bins` | `3532155438` | 13 / 13 | — |
| `prefix_scan` | `1287806229` | 13 / 13 | — |
| `binary_search` | `3557324949` | 13 / 13 | — |
| `sort_window` | `5384552423` | 13 / 13 | — |
| `bloom_filter` | `235255863` | 13 / 13 | — |
| `hash_join` | `0` | 13 / 13 | — |
| `sieve` | `66457900` | 13 / 13 | — |
| `fib` | `922746500` | 13 / 13 | — |
| `collatz` | `685` | 13 / 13 | — |
| `matmul` | `39321553` | 13 / 13 | — |
| `json_parse` | `2000` | 13 / 13 | — |
| `nbody` | `4595259045357180835` | 13 / 13 | — |
| `safe_record_array` | `2141196011152232362` | 13 / 13 | — |
| `payload_state_machine` | `5505773189712423741` | 13 / 13 | — |
| `captured_closure_queue` | `6380078867738382757` | 13 / 13 | — |
| `dynamic_method_mix` | `4212374204251174567` | 13 / 13 | — |
| `csv_table_pipeline` | `7164823160966689843` | 13 / 13 | — |
| `chacha20` | `8394054855872980010` | 13 / 13 | — |
| `poly1305` | `8248528072407566179` | 13 / 13 | — |
| `blake2b` | `1931941996404473087` | 13 / 13 | — |
| `sha512` | `6821780943419649564` | 13 / 13 | — |
| `x25519` | `293414653143968088` | 13 / 13 | — |

