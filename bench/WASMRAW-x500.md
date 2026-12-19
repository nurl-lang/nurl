# WebAssembly and native benchmark — raw measurements

Generated `2026-12-19T10:19:55Z` by `bench/wasmraw.py report`. Generated file; the next run
overwrites it. Every number below is in [`results/wasmraw-x500.json`](results/wasmraw-x500.json), with every individual
sample.

| Item | Value |
|---|---|
| Commit | `9fc6dec318640848c42665e571ec04aaee81d2ca` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/50458215255 |
| Workload scale | ×500 (`BENCH_SCALE` in every source) |
| Timed runs per cell | 10 |
| Timed compiles per artefact | 3 |
| Per-run timeout | 1800 s |
| Run-order seed | 1066091351 |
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
| 0 | `binary_search` | AMD EPYC 9V45 96-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 1 | `blake2b` | INTEL(R) XEON(R) PLATINUM 8573C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16365584 | `Linux 7.0.0-1024-azure x86_64` | schedutil |
| 2 | `bloom_filter` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 3 | `captured_closure_queue` | AMD EPYC 7763 64-Core Processor | `amd-avx2-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 4 | `chacha20` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 5 | `collatz` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 6 | `csv_table_pipeline` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366604 | `Linux 7.0.0-1024-azure x86_64` | — |
| 7 | `dynamic_method_mix` | INTEL(R) XEON(R) PLATINUM 8573C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16365588 | `Linux 7.0.0-1024-azure x86_64` | schedutil |
| 8 | `fib` | AMD EPYC 9V45 96-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 9 | `hash_join` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366604 | `Linux 7.0.0-1024-azure x86_64` | — |
| 10 | `histogram_bins` | AMD EPYC 9V45 96-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 11 | `json_parse` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366604 | `Linux 7.0.0-1024-azure x86_64` | — |
| 12 | `lcg` | AMD EPYC 7763 64-Core Processor | `amd-avx2-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 13 | `matmul` | Intel(R) Xeon(R) 6975P-C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16077504 | `Linux 7.0.0-1021-aws x86_64` | — |
| 14 | `nbody` | INTEL(R) XEON(R) PLATINUM 8573C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16365588 | `Linux 7.0.0-1024-azure x86_64` | schedutil |
| 15 | `packet_classifier` | Intel(R) Xeon(R) 6973P-C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16365584 | `Linux 7.0.0-1024-azure x86_64` | schedutil |
| 16 | `payload_state_machine` | AMD EPYC 9V45 96-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366592 | `Linux 7.0.0-1024-azure x86_64` | — |
| 17 | `poly1305` | AMD EPYC 7763 64-Core Processor | `amd-avx2-vaes-sha-adx` | 4 | 16366592 | `Linux 7.0.0-1024-azure x86_64` | — |
| 18 | `prefix_scan` | Intel(R) Xeon(R) 6975P-C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16077500 | `Linux 7.0.0-1021-aws x86_64` | — |
| 19 | `ring_write` | AMD EPYC 7763 64-Core Processor | `amd-avx2-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 20 | `safe_record_array` | Intel(R) Xeon(R) 6975P-C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16077508 | `Linux 7.0.0-1021-aws x86_64` | — |
| 21 | `sha512` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 22 | `sieve` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366604 | `Linux 7.0.0-1024-azure x86_64` | — |
| 23 | `sort_window` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 24 | `x25519` | INTEL(R) XEON(R) PLATINUM 8573C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16365588 | `Linux 7.0.0-1024-azure x86_64` | schedutil |

CPU flags per part (the dispatch-relevant set `bench/cpu_env.py` reads):

* part 0: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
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
* part 12: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq`
* part 13: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 14: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 15: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 16: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 17: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq`
* part 18: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 19: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq`
* part 20: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 21: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 22: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 23: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 24: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`

## Toolchains

| Tool | Version |
|---|---|
| nurl | `v0.104.0-2-g9fc6dec31` |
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
| 3 | `avx2 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 4 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 5 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 6 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 7 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 8 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 9 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 10 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 11 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 12 | `avx2 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 13 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 14 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 15 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 16 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 17 | `avx2 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 18 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 19 | `avx2 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 20 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 21 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 22 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 23 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 24 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |

The two words are `chacha20poly1305_cpu_tier` and `x25519_cpu_tier`
(`stdlib/std/chacha20poly1305.nu`, `stdlib/std/x25519.nu`).

## Native cells

Median wall-clock ms. Bold: lowest in the table's row.

| Benchmark | NURL | NURL dispatch-off | NURL -march | C | C -march | Rust | Rust -march |
|---|---:|---:|---:|---:|---:|---:|---:|
| _(floor, measured in the `lcg` job)_ | _0.743_ | _0.761_ | _0.786_ | _0.833_ | _0.812_ | _1.012_ | _0.984_ |
| `lcg` | 18660.551 | **18653.750** | 18656.586 | 18658.565 | 18659.854 | 18657.656 | 18659.839 |
| `packet_classifier` | **24320.925** | 24459.140 | 27066.771 | 26242.917 | 26490.240 | 26457.395 | 26465.709 |
| `ring_write` | 20202.777 | 20200.059 | 19034.294 | 20201.176 | 19042.103 | 20201.220 | **19033.872** |
| `histogram_bins` | 13835.208 | 13652.688 | 13701.082 | **13587.834** | 13595.677 | 13859.928 | 13621.963 |
| `prefix_scan` | 8403.329 | 8407.313 | 8407.214 | **8276.305** | 8554.281 | 8408.057 | 8407.459 |
| `binary_search` | 6807.121 | 6739.387 | **6545.923** | 6752.650 | 6564.503 | 7108.899 | 6915.837 |
| `sort_window` | 11186.775 | 11186.813 | 10917.681 | 28141.865 | 29794.302 | 10914.738 | **10914.570** |
| `bloom_filter` | 6009.437 | 6011.069 | 5991.684 | 7223.877 | 5918.950 | 7224.452 | **5732.733** |
| `hash_join` | 9796.128 | **9790.446** | 11591.727 | 11119.115 | 11202.930 | 11137.130 | 11198.891 |
| `sieve` | 6814.391 | 6808.831 | **5299.263** | 6785.655 | 6770.305 | 6792.827 | 5300.445 |
| `fib` | **9307.996** | 9321.817 | 9338.221 | 9574.810 | 9527.723 | 9533.416 | 9527.630 |
| `collatz` | 7217.535 | 7217.578 | 7218.805 | 7221.325 | 7214.492 | 7217.821 | **7213.183** |
| `matmul` | 7050.523 | 7048.942 | 6521.215 | 7062.490 | 6529.678 | 7042.146 | **6521.169** |
| `json_parse` | **1480.574** | 1489.858 | 1483.460 | 3829.231 | 3858.582 | 5739.721 | 5690.246 |
| `nbody` | 15693.869 | 15753.513 | 18347.407 | 16281.321 | 18026.650 | **14430.693** | 14719.919 |
| `safe_record_array` | 23681.141 | 23684.654 | 23513.147 | 22738.041 | **22734.622** | 24835.480 | 25071.185 |
| `payload_state_machine` | 30318.556 | 29833.427 | 30051.883 | 29537.560 | 29241.184 | 28584.640 | **28272.945** |
| `captured_closure_queue` | 44301.600 | 44316.801 | 42793.531 | 42046.292 | **38876.202** | 47173.836 | 47163.942 |
| `dynamic_method_mix` | 60763.687 | 59222.475 | 58581.910 | 58190.069 | **57556.735** | 59410.246 | 59406.145 |
| `csv_table_pipeline` | **24713.926** | 24721.267 | 24731.785 | 39903.888 | 37363.127 | 25496.578 | 25064.002 |
| `chacha20` | **1599.504** | 5406.321 | 1601.736 | 15468.215 | 12534.227 | 16889.060 | 13598.654 |
| `poly1305` | **5048.500** | 10241.022 | 10371.371 | 9669.485 | 9707.226 | 9675.560 | 9617.726 |
| `blake2b` | 20431.235 | 20382.003 | **19593.264** | 24811.944 | 23814.719 | 26179.964 | 25297.130 |
| `sha512` | 18749.463 | 18755.706 | **17002.082** | 19875.380 | 17851.468 | 20148.776 | 17960.957 |
| `x25519` | **14145.864** | 17134.674 | 14743.553 | 23320.593 | 22738.343 | 22152.567 | 21601.678 |

## wasm cells

Median wall-clock ms. Bold: lowest in the table's row.

| Benchmark | NURL wasmtime | NURL nwasm | C wasmtime | C nwasm | Rust wasmtime | Rust nwasm |
|---|---:|---:|---:|---:|---:|---:|
| _(floor, measured in the `lcg` job)_ | _10.714_ | _2.779_ | _5.588_ | _2.249_ | _33.472_ | _4.461_ |
| `lcg` | 18691.607 | 18667.636 | 18684.304 | **18666.240** | 18695.639 | 18675.973 |
| `packet_classifier` | 18607.283 | 18532.204 | 18591.194 | 18621.667 | 19468.265 | **18468.929** |
| `ring_write` | 24900.030 | **21759.936** | 24889.300 | 21764.355 | 24900.593 | 21771.692 |
| `histogram_bins` | 15924.031 | **13639.912** | 16065.034 | 13794.367 | 15970.260 | 13725.266 |
| `prefix_scan` | 2874.235 | **2611.334** | 2963.791 | 2854.804 | 2879.334 | 2615.689 |
| `binary_search` | 19906.227 | **16536.361** | 21139.353 | 17806.227 | 20155.446 | 17597.887 |
| `sort_window` | 16275.092 | 16210.347 | 13225.869 | 15377.911 | **12893.471** | 14796.601 |
| `bloom_filter` | 6594.017 | **5326.244** | 6834.473 | 5378.551 | 6405.073 | 5412.446 |
| `hash_join` | 16222.546 | **14936.641** | 15251.106 | 15063.864 | 15785.563 | 15137.268 |
| `sieve` | 8009.698 | 9703.533 | 10104.703 | 9951.257 | 9974.936 | **7722.574** |
| `fib` | 11802.910 | **9745.596** | 12112.253 | 9854.342 | 11103.250 | 9787.602 |
| `collatz` | 11816.152 | **11760.577** | 11836.199 | 11765.484 | 11830.757 | 11769.978 |
| `matmul` | 6477.481 | 6495.585 | **6372.984** | 6465.192 | 6474.014 | 6391.375 |
| `json_parse` | 4119.201 | 4161.641 | 2258.962 | **2026.381** | 4279.692 | 4310.342 |
| `nbody` | 15937.672 | 16395.643 | **15304.725** | 15470.046 | 15379.923 | 16266.745 |
| `safe_record_array` | 28273.861 | 32053.811 | **27787.404** | 30069.368 | 28225.902 | 29777.517 |
| `payload_state_machine` | 64625.667 | 59067.037 | 43547.967 | **40443.352** | 42104.274 | 44765.761 |
| `captured_closure_queue` | **68118.669** | 85303.572 | 70432.003 | 76590.853 | 74613.125 | 85503.017 |
| `dynamic_method_mix` | 95156.517 | 106903.764 | **90483.253** | 103449.779 | 92688.730 | 101389.870 |
| `csv_table_pipeline` | 52308.512 | 50308.449 | 47195.243 | 45821.352 | 39463.767 | **38973.639** |
| `chacha20` | 15406.800 | **15365.235** | 17885.043 | 19042.075 | 17756.125 | 19479.250 |
| `poly1305` | 60748.864 | 35680.679 | 55569.433 | 27454.964 | 65349.716 | **27076.857** |
| `blake2b` | 21500.086 | **21272.016** | 27780.369 | 31964.603 | 40650.221 | 39004.793 |
| `sha512` | **22458.731** | 22570.035 | 23327.053 | 24410.513 | 23750.226 | 25428.458 |
| `x25519` | 110590.516 | 64710.811 | 129733.148 | 64411.263 | 159479.671 | **64361.970** |

## Wins

Per comparison: how many rows each cell won (lowest median wall time). A tie counts
for every tied cell. Rows where a cell of the comparison is not ok are counted only
among the cells that are.

**native, default flags: NURL / C / Rust** (25 rows)

| Cell | Rows won |
|---|---:|
| `nurl.native` | 12 |
| `c.native` | 8 |
| `rust.native` | 5 |

**native, -march=native: NURL / C / Rust** (25 rows)

| Cell | Rows won |
|---|---:|
| `nurl.native.march-native` | 11 |
| `rust.native.march-native` | 10 |
| `c.native.march-native` | 4 |

**native, NURL CPU dispatch off vs C / Rust default flags** (25 rows)

| Cell | Rows won |
|---|---:|
| `nurl.native.dispatch-off` | 14 |
| `c.native` | 7 |
| `rust.native` | 4 |

**wasm on wasmtime: NURL / C / Rust module** (25 rows)

| Cell | Rows won |
|---|---:|
| `nurl.wasm.wasmtime` | 10 |
| `c.wasm.wasmtime` | 10 |
| `rust.wasm.wasmtime` | 5 |

**wasm on nwasm: NURL / C / Rust module** (25 rows)

| Cell | Rows won |
|---|---:|
| `nurl.wasm.nwasm` | 11 |
| `rust.wasm.nwasm` | 9 |
| `c.wasm.nwasm` | 5 |

**NURL module: wasmtime / nwasm** (25 rows)

| Cell | Rows won |
|---|---:|
| `nurl.wasm.nwasm` | 17 |
| `nurl.wasm.wasmtime` | 8 |

**C module: wasmtime / nwasm** (25 rows)

| Cell | Rows won |
|---|---:|
| `c.wasm.nwasm` | 15 |
| `c.wasm.wasmtime` | 10 |

**Rust module: wasmtime / nwasm** (25 rows)

| Cell | Rows won |
|---|---:|
| `rust.wasm.nwasm` | 16 |
| `rust.wasm.wasmtime` | 9 |

**all thirteen cells** (25 rows)

| Cell | Rows won |
|---|---:|
| `nurl.native` | 6 |
| `nurl.native.march-native` | 4 |
| `rust.native.march-native` | 4 |
| `c.native.march-native` | 3 |
| `nurl.native.dispatch-off` | 2 |
| `nurl.wasm.nwasm` | 2 |
| `c.native` | 1 |
| `rust.native` | 1 |
| `c.wasm.wasmtime` | 1 |
| `rust.wasm.nwasm` | 1 |
| `nurl.wasm.wasmtime` | 0 |
| `c.wasm.nwasm` | 0 |
| `rust.wasm.wasmtime` | 0 |

### Winner per row

`next / winner` is the next-lowest median in the comparison divided by the winner's.

| Benchmark | Comparison | Winner | Median ms | next / winner |
|---|---|---|---:|---:|
| `lcg` | native, default flags: NURL / C / Rust | `rust.native` | 18657.656 | 1.0000 |
| `lcg` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 18656.586 | 1.0002 |
| `lcg` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 18653.750 | 1.0002 |
| `lcg` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 18684.304 | 1.0004 |
| `lcg` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 18666.240 | 1.0001 |
| `lcg` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 18667.636 | 1.0013 |
| `lcg` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 18666.240 | 1.0010 |
| `lcg` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 18675.973 | 1.0011 |
| `lcg` | all thirteen cells | `nurl.native.dispatch-off` | 18653.750 | 1.0002 |
| `packet_classifier` | native, default flags: NURL / C / Rust | `nurl.native` | 24320.925 | 1.0790 |
| `packet_classifier` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 26465.709 | 1.0009 |
| `packet_classifier` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 24459.140 | 1.0729 |
| `packet_classifier` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 18591.194 | 1.0009 |
| `packet_classifier` | wasm on nwasm: NURL / C / Rust module | `rust.wasm.nwasm` | 18468.929 | 1.0034 |
| `packet_classifier` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 18532.204 | 1.0041 |
| `packet_classifier` | C module: wasmtime / nwasm | `c.wasm.wasmtime` | 18591.194 | 1.0016 |
| `packet_classifier` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 18468.929 | 1.0541 |
| `packet_classifier` | all thirteen cells | `rust.wasm.nwasm` | 18468.929 | 1.0034 |
| `ring_write` | native, default flags: NURL / C / Rust | `c.native` | 20201.176 | 1.0000 |
| `ring_write` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 19033.872 | 1.0000 |
| `ring_write` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 20200.059 | 1.0001 |
| `ring_write` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 24889.300 | 1.0004 |
| `ring_write` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 21759.936 | 1.0002 |
| `ring_write` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 21759.936 | 1.1443 |
| `ring_write` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 21764.355 | 1.1436 |
| `ring_write` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 21771.692 | 1.1437 |
| `ring_write` | all thirteen cells | `rust.native.march-native` | 19033.872 | 1.0000 |
| `histogram_bins` | native, default flags: NURL / C / Rust | `c.native` | 13587.834 | 1.0182 |
| `histogram_bins` | native, -march=native: NURL / C / Rust | `c.native.march-native` | 13595.677 | 1.0019 |
| `histogram_bins` | native, NURL CPU dispatch off vs C / Rust default flags | `c.native` | 13587.834 | 1.0048 |
| `histogram_bins` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 15924.031 | 1.0029 |
| `histogram_bins` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 13639.912 | 1.0063 |
| `histogram_bins` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 13639.912 | 1.1675 |
| `histogram_bins` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 13794.367 | 1.1646 |
| `histogram_bins` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 13725.266 | 1.1636 |
| `histogram_bins` | all thirteen cells | `c.native` | 13587.834 | 1.0006 |
| `prefix_scan` | native, default flags: NURL / C / Rust | `c.native` | 8276.305 | 1.0153 |
| `prefix_scan` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 8407.214 | 1.0000 |
| `prefix_scan` | native, NURL CPU dispatch off vs C / Rust default flags | `c.native` | 8276.305 | 1.0158 |
| `prefix_scan` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 2874.235 | 1.0018 |
| `prefix_scan` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 2611.334 | 1.0017 |
| `prefix_scan` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 2611.334 | 1.1007 |
| `prefix_scan` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 2854.804 | 1.0382 |
| `prefix_scan` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 2615.689 | 1.1008 |
| `prefix_scan` | all thirteen cells | `nurl.wasm.nwasm` | 2611.334 | 1.0017 |
| `binary_search` | native, default flags: NURL / C / Rust | `c.native` | 6752.650 | 1.0081 |
| `binary_search` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 6545.923 | 1.0028 |
| `binary_search` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 6739.387 | 1.0020 |
| `binary_search` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 19906.227 | 1.0125 |
| `binary_search` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 16536.361 | 1.0642 |
| `binary_search` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 16536.361 | 1.2038 |
| `binary_search` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 17806.227 | 1.1872 |
| `binary_search` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 17597.887 | 1.1453 |
| `binary_search` | all thirteen cells | `nurl.native.march-native` | 6545.923 | 1.0028 |
| `sort_window` | native, default flags: NURL / C / Rust | `rust.native` | 10914.738 | 1.0249 |
| `sort_window` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 10914.570 | 1.0003 |
| `sort_window` | native, NURL CPU dispatch off vs C / Rust default flags | `rust.native` | 10914.738 | 1.0249 |
| `sort_window` | wasm on wasmtime: NURL / C / Rust module | `rust.wasm.wasmtime` | 12893.471 | 1.0258 |
| `sort_window` | wasm on nwasm: NURL / C / Rust module | `rust.wasm.nwasm` | 14796.601 | 1.0393 |
| `sort_window` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 16210.347 | 1.0040 |
| `sort_window` | C module: wasmtime / nwasm | `c.wasm.wasmtime` | 13225.869 | 1.1627 |
| `sort_window` | Rust module: wasmtime / nwasm | `rust.wasm.wasmtime` | 12893.471 | 1.1476 |
| `sort_window` | all thirteen cells | `rust.native.march-native` | 10914.570 | 1.0000 |
| `bloom_filter` | native, default flags: NURL / C / Rust | `nurl.native` | 6009.437 | 1.2021 |
| `bloom_filter` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 5732.733 | 1.0325 |
| `bloom_filter` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 6011.069 | 1.2018 |
| `bloom_filter` | wasm on wasmtime: NURL / C / Rust module | `rust.wasm.wasmtime` | 6405.073 | 1.0295 |
| `bloom_filter` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 5326.244 | 1.0098 |
| `bloom_filter` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 5326.244 | 1.2380 |
| `bloom_filter` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 5378.551 | 1.2707 |
| `bloom_filter` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 5412.446 | 1.1834 |
| `bloom_filter` | all thirteen cells | `nurl.wasm.nwasm` | 5326.244 | 1.0098 |
| `hash_join` | native, default flags: NURL / C / Rust | `nurl.native` | 9796.128 | 1.1351 |
| `hash_join` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 11198.891 | 1.0004 |
| `hash_join` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 9790.446 | 1.1357 |
| `hash_join` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 15251.106 | 1.0350 |
| `hash_join` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 14936.641 | 1.0085 |
| `hash_join` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 14936.641 | 1.0861 |
| `hash_join` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 15063.864 | 1.0124 |
| `hash_join` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 15137.268 | 1.0428 |
| `hash_join` | all thirteen cells | `nurl.native.dispatch-off` | 9790.446 | 1.0006 |
| `sieve` | native, default flags: NURL / C / Rust | `c.native` | 6785.655 | 1.0011 |
| `sieve` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 5299.263 | 1.0002 |
| `sieve` | native, NURL CPU dispatch off vs C / Rust default flags | `c.native` | 6785.655 | 1.0011 |
| `sieve` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 8009.698 | 1.2454 |
| `sieve` | wasm on nwasm: NURL / C / Rust module | `rust.wasm.nwasm` | 7722.574 | 1.2565 |
| `sieve` | NURL module: wasmtime / nwasm | `nurl.wasm.wasmtime` | 8009.698 | 1.2115 |
| `sieve` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 9951.257 | 1.0154 |
| `sieve` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 7722.574 | 1.2917 |
| `sieve` | all thirteen cells | `nurl.native.march-native` | 5299.263 | 1.0002 |
| `fib` | native, default flags: NURL / C / Rust | `nurl.native` | 9307.996 | 1.0242 |
| `fib` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 9338.221 | 1.0203 |
| `fib` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 9321.817 | 1.0227 |
| `fib` | wasm on wasmtime: NURL / C / Rust module | `rust.wasm.wasmtime` | 11103.250 | 1.0630 |
| `fib` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 9745.596 | 1.0043 |
| `fib` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 9745.596 | 1.2111 |
| `fib` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 9854.342 | 1.2291 |
| `fib` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 9787.602 | 1.1344 |
| `fib` | all thirteen cells | `nurl.native` | 9307.996 | 1.0015 |
| `collatz` | native, default flags: NURL / C / Rust | `nurl.native` | 7217.535 | 1.0000 |
| `collatz` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 7213.183 | 1.0002 |
| `collatz` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 7217.578 | 1.0000 |
| `collatz` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 11816.152 | 1.0012 |
| `collatz` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 11760.577 | 1.0004 |
| `collatz` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 11760.577 | 1.0047 |
| `collatz` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 11765.484 | 1.0060 |
| `collatz` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 11769.978 | 1.0052 |
| `collatz` | all thirteen cells | `rust.native.march-native` | 7213.183 | 1.0002 |
| `matmul` | native, default flags: NURL / C / Rust | `rust.native` | 7042.146 | 1.0012 |
| `matmul` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 6521.169 | 1.0000 |
| `matmul` | native, NURL CPU dispatch off vs C / Rust default flags | `rust.native` | 7042.146 | 1.0010 |
| `matmul` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 6372.984 | 1.0159 |
| `matmul` | wasm on nwasm: NURL / C / Rust module | `rust.wasm.nwasm` | 6391.375 | 1.0115 |
| `matmul` | NURL module: wasmtime / nwasm | `nurl.wasm.wasmtime` | 6477.481 | 1.0028 |
| `matmul` | C module: wasmtime / nwasm | `c.wasm.wasmtime` | 6372.984 | 1.0145 |
| `matmul` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 6391.375 | 1.0129 |
| `matmul` | all thirteen cells | `c.wasm.wasmtime` | 6372.984 | 1.0029 |
| `json_parse` | native, default flags: NURL / C / Rust | `nurl.native` | 1480.574 | 2.5863 |
| `json_parse` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 1483.460 | 2.6011 |
| `json_parse` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 1489.858 | 2.5702 |
| `json_parse` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 2258.962 | 1.8235 |
| `json_parse` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 2026.381 | 2.0537 |
| `json_parse` | NURL module: wasmtime / nwasm | `nurl.wasm.wasmtime` | 4119.201 | 1.0103 |
| `json_parse` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 2026.381 | 1.1148 |
| `json_parse` | Rust module: wasmtime / nwasm | `rust.wasm.wasmtime` | 4279.692 | 1.0072 |
| `json_parse` | all thirteen cells | `nurl.native` | 1480.574 | 1.0019 |
| `nbody` | native, default flags: NURL / C / Rust | `rust.native` | 14430.693 | 1.0875 |
| `nbody` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 14719.919 | 1.2246 |
| `nbody` | native, NURL CPU dispatch off vs C / Rust default flags | `rust.native` | 14430.693 | 1.0917 |
| `nbody` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 15304.725 | 1.0049 |
| `nbody` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 15470.046 | 1.0515 |
| `nbody` | NURL module: wasmtime / nwasm | `nurl.wasm.wasmtime` | 15937.672 | 1.0287 |
| `nbody` | C module: wasmtime / nwasm | `c.wasm.wasmtime` | 15304.725 | 1.0108 |
| `nbody` | Rust module: wasmtime / nwasm | `rust.wasm.wasmtime` | 15379.923 | 1.0577 |
| `nbody` | all thirteen cells | `rust.native` | 14430.693 | 1.0200 |
| `safe_record_array` | native, default flags: NURL / C / Rust | `c.native` | 22738.041 | 1.0415 |
| `safe_record_array` | native, -march=native: NURL / C / Rust | `c.native.march-native` | 22734.622 | 1.0342 |
| `safe_record_array` | native, NURL CPU dispatch off vs C / Rust default flags | `c.native` | 22738.041 | 1.0416 |
| `safe_record_array` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 27787.404 | 1.0158 |
| `safe_record_array` | wasm on nwasm: NURL / C / Rust module | `rust.wasm.nwasm` | 29777.517 | 1.0098 |
| `safe_record_array` | NURL module: wasmtime / nwasm | `nurl.wasm.wasmtime` | 28273.861 | 1.1337 |
| `safe_record_array` | C module: wasmtime / nwasm | `c.wasm.wasmtime` | 27787.404 | 1.0821 |
| `safe_record_array` | Rust module: wasmtime / nwasm | `rust.wasm.wasmtime` | 28225.902 | 1.0550 |
| `safe_record_array` | all thirteen cells | `c.native.march-native` | 22734.622 | 1.0002 |
| `payload_state_machine` | native, default flags: NURL / C / Rust | `rust.native` | 28584.640 | 1.0333 |
| `payload_state_machine` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 28272.945 | 1.0342 |
| `payload_state_machine` | native, NURL CPU dispatch off vs C / Rust default flags | `rust.native` | 28584.640 | 1.0333 |
| `payload_state_machine` | wasm on wasmtime: NURL / C / Rust module | `rust.wasm.wasmtime` | 42104.274 | 1.0343 |
| `payload_state_machine` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 40443.352 | 1.1069 |
| `payload_state_machine` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 59067.037 | 1.0941 |
| `payload_state_machine` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 40443.352 | 1.0768 |
| `payload_state_machine` | Rust module: wasmtime / nwasm | `rust.wasm.wasmtime` | 42104.274 | 1.0632 |
| `payload_state_machine` | all thirteen cells | `rust.native.march-native` | 28272.945 | 1.0110 |
| `captured_closure_queue` | native, default flags: NURL / C / Rust | `c.native` | 42046.292 | 1.0536 |
| `captured_closure_queue` | native, -march=native: NURL / C / Rust | `c.native.march-native` | 38876.202 | 1.1008 |
| `captured_closure_queue` | native, NURL CPU dispatch off vs C / Rust default flags | `c.native` | 42046.292 | 1.0540 |
| `captured_closure_queue` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 68118.669 | 1.0340 |
| `captured_closure_queue` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 76590.853 | 1.1138 |
| `captured_closure_queue` | NURL module: wasmtime / nwasm | `nurl.wasm.wasmtime` | 68118.669 | 1.2523 |
| `captured_closure_queue` | C module: wasmtime / nwasm | `c.wasm.wasmtime` | 70432.003 | 1.0874 |
| `captured_closure_queue` | Rust module: wasmtime / nwasm | `rust.wasm.wasmtime` | 74613.125 | 1.1460 |
| `captured_closure_queue` | all thirteen cells | `c.native.march-native` | 38876.202 | 1.0815 |
| `dynamic_method_mix` | native, default flags: NURL / C / Rust | `c.native` | 58190.069 | 1.0210 |
| `dynamic_method_mix` | native, -march=native: NURL / C / Rust | `c.native.march-native` | 57556.735 | 1.0178 |
| `dynamic_method_mix` | native, NURL CPU dispatch off vs C / Rust default flags | `c.native` | 58190.069 | 1.0177 |
| `dynamic_method_mix` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 90483.253 | 1.0244 |
| `dynamic_method_mix` | wasm on nwasm: NURL / C / Rust module | `rust.wasm.nwasm` | 101389.870 | 1.0203 |
| `dynamic_method_mix` | NURL module: wasmtime / nwasm | `nurl.wasm.wasmtime` | 95156.517 | 1.1235 |
| `dynamic_method_mix` | C module: wasmtime / nwasm | `c.wasm.wasmtime` | 90483.253 | 1.1433 |
| `dynamic_method_mix` | Rust module: wasmtime / nwasm | `rust.wasm.wasmtime` | 92688.730 | 1.0939 |
| `dynamic_method_mix` | all thirteen cells | `c.native.march-native` | 57556.735 | 1.0110 |
| `csv_table_pipeline` | native, default flags: NURL / C / Rust | `nurl.native` | 24713.926 | 1.0317 |
| `csv_table_pipeline` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 24731.785 | 1.0134 |
| `csv_table_pipeline` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 24721.267 | 1.0314 |
| `csv_table_pipeline` | wasm on wasmtime: NURL / C / Rust module | `rust.wasm.wasmtime` | 39463.767 | 1.1959 |
| `csv_table_pipeline` | wasm on nwasm: NURL / C / Rust module | `rust.wasm.nwasm` | 38973.639 | 1.1757 |
| `csv_table_pipeline` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 50308.449 | 1.0398 |
| `csv_table_pipeline` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 45821.352 | 1.0300 |
| `csv_table_pipeline` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 38973.639 | 1.0126 |
| `csv_table_pipeline` | all thirteen cells | `nurl.native` | 24713.926 | 1.0003 |
| `chacha20` | native, default flags: NURL / C / Rust | `nurl.native` | 1599.504 | 9.6706 |
| `chacha20` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 1601.736 | 7.8254 |
| `chacha20` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 5406.321 | 2.8611 |
| `chacha20` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 15406.800 | 1.1525 |
| `chacha20` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 15365.235 | 1.2393 |
| `chacha20` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 15365.235 | 1.0027 |
| `chacha20` | C module: wasmtime / nwasm | `c.wasm.wasmtime` | 17885.043 | 1.0647 |
| `chacha20` | Rust module: wasmtime / nwasm | `rust.wasm.wasmtime` | 17756.125 | 1.0970 |
| `chacha20` | all thirteen cells | `nurl.native` | 1599.504 | 1.0014 |
| `poly1305` | native, default flags: NURL / C / Rust | `nurl.native` | 5048.500 | 1.9153 |
| `poly1305` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 9617.726 | 1.0093 |
| `poly1305` | native, NURL CPU dispatch off vs C / Rust default flags | `c.native` | 9669.485 | 1.0006 |
| `poly1305` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 55569.433 | 1.0932 |
| `poly1305` | wasm on nwasm: NURL / C / Rust module | `rust.wasm.nwasm` | 27076.857 | 1.0140 |
| `poly1305` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 35680.679 | 1.7026 |
| `poly1305` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 27454.964 | 2.0240 |
| `poly1305` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 27076.857 | 2.4135 |
| `poly1305` | all thirteen cells | `nurl.native` | 5048.500 | 1.9051 |
| `blake2b` | native, default flags: NURL / C / Rust | `nurl.native` | 20431.235 | 1.2144 |
| `blake2b` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 19593.264 | 1.2155 |
| `blake2b` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 20382.003 | 1.2173 |
| `blake2b` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 21500.086 | 1.2921 |
| `blake2b` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 21272.016 | 1.5027 |
| `blake2b` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 21272.016 | 1.0107 |
| `blake2b` | C module: wasmtime / nwasm | `c.wasm.wasmtime` | 27780.369 | 1.1506 |
| `blake2b` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 39004.793 | 1.0422 |
| `blake2b` | all thirteen cells | `nurl.native.march-native` | 19593.264 | 1.0403 |
| `sha512` | native, default flags: NURL / C / Rust | `nurl.native` | 18749.463 | 1.0601 |
| `sha512` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 17002.082 | 1.0500 |
| `sha512` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 18755.706 | 1.0597 |
| `sha512` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 22458.731 | 1.0387 |
| `sha512` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 22570.035 | 1.0815 |
| `sha512` | NURL module: wasmtime / nwasm | `nurl.wasm.wasmtime` | 22458.731 | 1.0050 |
| `sha512` | C module: wasmtime / nwasm | `c.wasm.wasmtime` | 23327.053 | 1.0464 |
| `sha512` | Rust module: wasmtime / nwasm | `rust.wasm.wasmtime` | 23750.226 | 1.0707 |
| `sha512` | all thirteen cells | `nurl.native.march-native` | 17002.082 | 1.0500 |
| `x25519` | native, default flags: NURL / C / Rust | `nurl.native` | 14145.864 | 1.5660 |
| `x25519` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 14743.553 | 1.4652 |
| `x25519` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 17134.674 | 1.2929 |
| `x25519` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 110590.516 | 1.1731 |
| `x25519` | wasm on nwasm: NURL / C / Rust module | `rust.wasm.nwasm` | 64361.970 | 1.0008 |
| `x25519` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 64710.811 | 1.7090 |
| `x25519` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 64411.263 | 2.0141 |
| `x25519` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 64361.970 | 2.4779 |
| `x25519` | all thirteen cells | `nurl.native` | 14145.864 | 1.0423 |

## Per benchmark

Wall and CPU in ms; `× fastest`: median wall ÷ the row's lowest median wall; peak
RSS: median over the timed runs; floor: median wall of the same cell built from the
empty program, measured in the same rounds.

### `lcg`

20M-step 64-bit LCG + xorshift. Part 12 (`amd-avx2-vaes-sha-adx`). Output: `3091211205866336910`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 18660.551 | 18647.949 | 18714.046 | 1.0004 | 18659.619 | 1416 | 0.743 |
| `nurl.native.dispatch-off` | ok | 10 | 18653.750 | 18643.781 | 18661.524 | 1.0000 | 18652.075 | 1400 | 0.761 |
| `nurl.native.march-native` | ok | 10 | 18656.586 | 18651.730 | 18670.933 | 1.0002 | 18655.681 | 1416 | 0.786 |
| `c.native` | ok | 10 | 18658.565 | 18652.710 | 18697.067 | 1.0003 | 18657.389 | 1812 | 0.833 |
| `c.native.march-native` | ok | 10 | 18659.854 | 18647.927 | 18706.171 | 1.0003 | 18658.158 | 1716 | 0.812 |
| `rust.native` | ok | 10 | 18657.656 | 18645.895 | 18692.549 | 1.0002 | 18656.788 | 2146 | 1.012 |
| `rust.native.march-native` | ok | 10 | 18659.839 | 18648.056 | 18765.250 | 1.0003 | 18658.878 | 2124 | 0.984 |
| `nurl.wasm.wasmtime` | ok | 10 | 18691.607 | 18675.754 | 18732.479 | 1.0020 | 18715.874 | 41746 | 10.714 |
| `nurl.wasm.nwasm` | ok | 10 | 18667.636 | 18652.101 | 18871.017 | 1.0007 | 18666.521 | 4430 | 2.779 |
| `c.wasm.wasmtime` | ok | 10 | 18684.304 | 18675.988 | 18713.873 | 1.0016 | 18700.550 | 42182 | 5.588 |
| `c.wasm.nwasm` | ok | 10 | 18666.240 | 18655.721 | 18846.894 | 1.0007 | 18665.255 | 6310 | 2.249 |
| `rust.wasm.wasmtime` | ok | 10 | 18695.639 | 18680.425 | 18715.547 | 1.0022 | 18768.579 | 42718 | 33.472 |
| `rust.wasm.nwasm` | ok | 10 | 18675.973 | 18658.825 | 18707.016 | 1.0012 | 18674.924 | 6966 | 4.461 |

### `packet_classifier`

25M unpredictable branches. Part 15 (`intel-avx512ifma-vaes-sha-adx`). Output: `3803536411`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 24320.925 | 23859.517 | 24923.215 | 1.3169 | 24319.720 | 1402 | 0.633 |
| `nurl.native.dispatch-off` | ok | 10 | 24459.140 | 24086.185 | 24996.008 | 1.3243 | 24457.532 | 1414 | 0.545 |
| `nurl.native.march-native` | ok | 10 | 27066.771 | 26581.384 | 27755.948 | 1.4655 | 27063.393 | 1416 | 0.554 |
| `c.native` | ok | 10 | 26242.917 | 25698.461 | 26830.626 | 1.4209 | 26241.711 | 1692 | 0.651 |
| `c.native.march-native` | ok | 10 | 26490.240 | 25980.211 | 26746.969 | 1.4343 | 26488.844 | 1700 | 0.679 |
| `rust.native` | ok | 10 | 26457.395 | 25887.513 | 26670.751 | 1.4325 | 26455.874 | 2104 | 0.654 |
| `rust.native.march-native` | ok | 10 | 26465.709 | 25792.882 | 27144.577 | 1.4330 | 26464.618 | 2076 | 0.795 |
| `nurl.wasm.wasmtime` | ok | 10 | 18607.283 | 18400.467 | 18874.604 | 1.0075 | 18623.302 | 43102 | 7.412 |
| `nurl.wasm.nwasm` | ok | 10 | 18532.204 | 18066.836 | 18822.878 | 1.0034 | 18531.233 | 4394 | 2.104 |
| `c.wasm.wasmtime` | ok | 10 | 18591.194 | 18399.934 | 19153.748 | 1.0066 | 18601.550 | 40494 | 4.543 |
| `c.wasm.nwasm` | ok | 10 | 18621.667 | 18078.110 | 19029.679 | 1.0083 | 18620.540 | 6328 | 1.470 |
| `rust.wasm.wasmtime` | ok | 10 | 19468.265 | 19160.235 | 20395.452 | 1.0541 | 19516.345 | 40718 | 25.443 |
| `rust.wasm.nwasm` | ok | 10 | 18468.929 | 18058.438 | 19033.738 | 1.0000 | 18467.996 | 6984 | 2.791 |

### `ring_write`

20M ring-buffer stores. Part 19 (`amd-avx2-vaes-sha-adx`). Output: `3174345333472594499`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 20202.777 | 20198.704 | 20212.101 | 1.0614 | 20201.556 | 1402 | 0.706 |
| `nurl.native.dispatch-off` | ok | 10 | 20200.059 | 20196.095 | 20207.176 | 1.0613 | 20199.128 | 1416 | 0.718 |
| `nurl.native.march-native` | ok | 10 | 19034.294 | 19028.451 | 19052.011 | 1.0000 | 19033.641 | 1402 | 0.781 |
| `c.native` | ok | 10 | 20201.176 | 20197.072 | 20204.143 | 1.0613 | 20199.990 | 1698 | 0.801 |
| `c.native.march-native` | ok | 10 | 19042.103 | 19026.727 | 19052.570 | 1.0004 | 19041.163 | 1704 | 0.779 |
| `rust.native` | ok | 10 | 20201.220 | 20196.244 | 20216.929 | 1.0613 | 20200.012 | 2164 | 0.947 |
| `rust.native.march-native` | ok | 10 | 19033.872 | 19028.360 | 19046.094 | 1.0000 | 19032.961 | 2140 | 0.959 |
| `nurl.wasm.wasmtime` | ok | 10 | 24900.030 | 24888.479 | 24905.879 | 1.3082 | 24927.446 | 40822 | 11.349 |
| `nurl.wasm.nwasm` | ok | 10 | 21759.936 | 21756.668 | 21810.669 | 1.1432 | 21758.841 | 4380 | 2.947 |
| `c.wasm.wasmtime` | ok | 10 | 24889.300 | 24885.807 | 24910.142 | 1.3076 | 24906.568 | 40670 | 5.525 |
| `c.wasm.nwasm` | ok | 10 | 21764.355 | 21760.011 | 21780.077 | 1.1435 | 21762.254 | 6312 | 2.851 |
| `rust.wasm.wasmtime` | ok | 10 | 24900.593 | 24893.855 | 24915.612 | 1.3082 | 24974.211 | 40552 | 33.768 |
| `rust.wasm.nwasm` | ok | 10 | 21771.692 | 21762.106 | 21840.671 | 1.1438 | 21770.568 | 6950 | 4.460 |

### `histogram_bins`

20M binned increments. Part 10 (`amd-avx512ifma-vaes-sha-adx`). Output: `7982487919`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 13835.208 | 13522.043 | 14184.479 | 1.0182 | 13834.477 | 1402 | 0.593 |
| `nurl.native.dispatch-off` | ok | 10 | 13652.688 | 13472.148 | 14075.207 | 1.0048 | 13651.784 | 1416 | 0.576 |
| `nurl.native.march-native` | ok | 10 | 13701.082 | 13482.535 | 14115.803 | 1.0083 | 13700.501 | 1388 | 0.614 |
| `c.native` | ok | 10 | 13587.834 | 13457.034 | 13846.547 | 1.0000 | 13587.039 | 1806 | 0.642 |
| `c.native.march-native` | ok | 10 | 13595.677 | 13441.789 | 14214.032 | 1.0006 | 13594.270 | 1796 | 0.644 |
| `rust.native` | ok | 10 | 13859.928 | 13472.134 | 14079.311 | 1.0200 | 13859.307 | 2154 | 0.771 |
| `rust.native.march-native` | ok | 10 | 13621.963 | 13436.375 | 14057.677 | 1.0025 | 13621.342 | 2140 | 0.789 |
| `nurl.wasm.wasmtime` | ok | 10 | 15924.031 | 15761.262 | 16611.339 | 1.1719 | 15938.755 | 42510 | 7.780 |
| `nurl.wasm.nwasm` | ok | 10 | 13639.912 | 13461.476 | 14286.147 | 1.0038 | 13639.247 | 4396 | 2.086 |
| `c.wasm.wasmtime` | ok | 10 | 16065.034 | 15954.060 | 16823.868 | 1.1823 | 16075.403 | 41948 | 4.391 |
| `c.wasm.nwasm` | ok | 10 | 13794.367 | 13463.279 | 14221.430 | 1.0152 | 13792.735 | 6314 | 1.535 |
| `rust.wasm.wasmtime` | ok | 10 | 15970.260 | 15799.580 | 16576.777 | 1.1753 | 16012.005 | 42950 | 21.432 |
| `rust.wasm.nwasm` | ok | 10 | 13725.266 | 13553.886 | 14365.051 | 1.0101 | 13724.621 | 6952 | 2.847 |

### `prefix_scan`

1M 16-wide prefix scans. Part 18 (`intel-avx512ifma-vaes-sha-adx`). Output: `3395853589`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 8403.329 | 8401.875 | 8424.611 | 3.2180 | 8402.781 | 1416 | 0.696 |
| `nurl.native.dispatch-off` | ok | 10 | 8407.313 | 8402.390 | 8424.992 | 3.2195 | 8407.026 | 1416 | 0.705 |
| `nurl.native.march-native` | ok | 10 | 8407.214 | 8402.381 | 8425.038 | 3.2195 | 8406.829 | 1388 | 0.653 |
| `c.native` | ok | 10 | 8276.305 | 8272.694 | 8293.895 | 3.1694 | 8275.912 | 1752 | 0.724 |
| `c.native.march-native` | ok | 10 | 8554.281 | 8548.325 | 8572.215 | 3.2758 | 8554.011 | 1828 | 0.704 |
| `rust.native` | ok | 10 | 8408.057 | 8400.845 | 8420.284 | 3.2198 | 8407.681 | 2076 | 0.687 |
| `rust.native.march-native` | ok | 10 | 8407.459 | 8401.182 | 8420.012 | 3.2196 | 8407.118 | 2072 | 0.833 |
| `nurl.wasm.wasmtime` | ok | 10 | 2874.235 | 2867.675 | 2898.836 | 1.1007 | 2894.269 | 40878 | 7.180 |
| `nurl.wasm.nwasm` | ok | 10 | 2611.334 | 2608.606 | 2615.742 | 1.0000 | 2611.068 | 4380 | 1.809 |
| `c.wasm.wasmtime` | ok | 10 | 2963.791 | 2946.060 | 2980.038 | 1.1350 | 2976.932 | 40410 | 4.377 |
| `c.wasm.nwasm` | ok | 10 | 2854.804 | 2833.910 | 2865.434 | 1.0932 | 2854.472 | 6312 | 1.527 |
| `rust.wasm.wasmtime` | ok | 10 | 2879.334 | 2871.382 | 2889.619 | 1.1026 | 2931.239 | 43266 | 24.054 |
| `rust.wasm.nwasm` | ok | 10 | 2615.689 | 2610.488 | 2620.893 | 1.0017 | 2615.326 | 6958 | 2.672 |

### `binary_search`

5M lower-bound searches. Part 0 (`amd-avx512ifma-vaes-sha-adx`). Output: `904118933`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 6807.121 | 6553.961 | 6967.533 | 1.0399 | 6806.657 | 1416 | 0.591 |
| `nurl.native.dispatch-off` | ok | 10 | 6739.387 | 6552.256 | 6824.792 | 1.0296 | 6738.815 | 1416 | 0.584 |
| `nurl.native.march-native` | ok | 10 | 6545.923 | 6330.558 | 6754.687 | 1.0000 | 6545.258 | 1416 | 0.636 |
| `c.native` | ok | 10 | 6752.650 | 6645.238 | 6837.992 | 1.0316 | 6752.208 | 1700 | 0.646 |
| `c.native.march-native` | ok | 10 | 6564.503 | 6382.894 | 6811.201 | 1.0028 | 6563.942 | 1806 | 0.635 |
| `rust.native` | ok | 10 | 7108.899 | 6947.267 | 7271.440 | 1.0860 | 7108.382 | 2116 | 0.894 |
| `rust.native.march-native` | ok | 10 | 6915.837 | 6780.328 | 7024.388 | 1.0565 | 6915.259 | 2172 | 0.809 |
| `nurl.wasm.wasmtime` | ok | 10 | 19906.227 | 19292.432 | 20415.402 | 3.0410 | 19920.262 | 42042 | 7.459 |
| `nurl.wasm.nwasm` | ok | 10 | 16536.361 | 16245.859 | 16960.475 | 2.5262 | 16535.135 | 4398 | 1.971 |
| `c.wasm.wasmtime` | ok | 10 | 21139.353 | 20671.983 | 21543.686 | 3.2294 | 21149.747 | 43674 | 4.457 |
| `c.wasm.nwasm` | ok | 10 | 17806.227 | 17325.791 | 18100.609 | 2.7202 | 17805.136 | 6316 | 1.651 |
| `rust.wasm.wasmtime` | ok | 10 | 20155.446 | 19452.242 | 20641.116 | 3.0791 | 20194.276 | 43014 | 20.861 |
| `rust.wasm.nwasm` | ok | 10 | 17597.887 | 17096.653 | 17913.676 | 2.6884 | 17596.972 | 6968 | 2.674 |

### `sort_window`

2M 8-element bubble sorts. Part 23 (`amd-avx512ifma-vaes-sha-adx`). Output: `3475051954`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 11186.775 | 11183.421 | 11208.959 | 1.0249 | 11185.832 | 1416 | 0.595 |
| `nurl.native.dispatch-off` | ok | 10 | 11186.813 | 11184.270 | 11199.083 | 1.0249 | 11185.793 | 1416 | 0.590 |
| `nurl.native.march-native` | ok | 10 | 10917.681 | 10911.524 | 10938.996 | 1.0003 | 10916.627 | 1388 | 0.598 |
| `c.native` | ok | 10 | 28141.865 | 27945.447 | 28315.952 | 2.5784 | 28139.243 | 1696 | 0.639 |
| `c.native.march-native` | ok | 10 | 29794.302 | 28968.513 | 29914.183 | 2.7298 | 29791.869 | 1712 | 0.652 |
| `rust.native` | ok | 10 | 10914.738 | 10911.177 | 10917.903 | 1.0000 | 10913.737 | 2172 | 0.835 |
| `rust.native.march-native` | ok | 10 | 10914.570 | 10910.475 | 10926.315 | 1.0000 | 10913.494 | 2032 | 0.824 |
| `nurl.wasm.wasmtime` | ok | 10 | 16275.092 | 16249.381 | 16310.380 | 1.4911 | 16293.080 | 42560 | 7.611 |
| `nurl.wasm.nwasm` | ok | 10 | 16210.347 | 16170.413 | 16273.670 | 1.4852 | 16208.671 | 4408 | 2.257 |
| `c.wasm.wasmtime` | ok | 10 | 13225.869 | 13211.465 | 13232.705 | 1.2118 | 13236.480 | 41584 | 4.571 |
| `c.wasm.nwasm` | ok | 10 | 15377.911 | 15351.446 | 15403.255 | 1.4089 | 15376.613 | 6302 | 1.535 |
| `rust.wasm.wasmtime` | ok | 10 | 12893.471 | 12884.390 | 12904.857 | 1.1813 | 12950.638 | 42252 | 25.797 |
| `rust.wasm.nwasm` | ok | 10 | 14796.601 | 14783.089 | 14810.569 | 1.3557 | 14794.109 | 6980 | 3.026 |

### `bloom_filter`

4M Bloom-filter queries. Part 2 (`amd-avx512ifma-vaes-sha-adx`). Output: `1176287396`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 6009.437 | 6006.300 | 6017.443 | 1.1283 | 6008.849 | 1412 | 0.599 |
| `nurl.native.dispatch-off` | ok | 10 | 6011.069 | 6006.886 | 6029.212 | 1.1286 | 6010.436 | 1416 | 0.606 |
| `nurl.native.march-native` | ok | 10 | 5991.684 | 5981.578 | 6037.751 | 1.1249 | 5991.099 | 1414 | 0.632 |
| `c.native` | ok | 10 | 7223.877 | 7222.877 | 7237.059 | 1.3563 | 7223.249 | 1778 | 0.656 |
| `c.native.march-native` | ok | 10 | 5918.950 | 5915.676 | 5941.524 | 1.1113 | 5918.306 | 1794 | 0.650 |
| `rust.native` | ok | 10 | 7224.452 | 7220.881 | 7235.270 | 1.3564 | 7223.844 | 2152 | 0.853 |
| `rust.native.march-native` | ok | 10 | 5732.733 | 5727.993 | 5746.150 | 1.0763 | 5732.238 | 2138 | 0.830 |
| `nurl.wasm.wasmtime` | ok | 10 | 6594.017 | 6582.522 | 6610.881 | 1.2380 | 6613.638 | 40720 | 7.958 |
| `nurl.wasm.nwasm` | ok | 10 | 5326.244 | 5318.678 | 5348.981 | 1.0000 | 5325.688 | 4400 | 2.090 |
| `c.wasm.wasmtime` | ok | 10 | 6834.473 | 6828.187 | 6863.495 | 1.2832 | 6847.633 | 43178 | 4.940 |
| `c.wasm.nwasm` | ok | 10 | 5378.551 | 5371.211 | 5411.590 | 1.0098 | 5378.038 | 6304 | 1.653 |
| `rust.wasm.wasmtime` | ok | 10 | 6405.073 | 6398.778 | 6451.463 | 1.2025 | 6462.832 | 42882 | 25.482 |
| `rust.wasm.nwasm` | ok | 10 | 5412.446 | 5406.302 | 5433.158 | 1.0162 | 5411.932 | 6964 | 3.233 |

### `hash_join`

5M hash-table probes. Part 9 (`amd-avx512ifma-vaes-sha-adx`). Output: `0`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 9796.128 | 9778.192 | 9811.045 | 1.0006 | 9795.262 | 1424 | 0.596 |
| `nurl.native.dispatch-off` | ok | 10 | 9790.446 | 9778.398 | 9836.777 | 1.0000 | 9789.556 | 1422 | 0.620 |
| `nurl.native.march-native` | ok | 10 | 11591.727 | 11566.005 | 11632.305 | 1.1840 | 11590.574 | 1420 | 0.716 |
| `c.native` | ok | 10 | 11119.115 | 11105.363 | 11184.299 | 1.1357 | 11118.181 | 1808 | 0.662 |
| `c.native.march-native` | ok | 10 | 11202.930 | 11192.314 | 11238.018 | 1.1443 | 11202.085 | 1750 | 0.659 |
| `rust.native` | ok | 10 | 11137.130 | 11121.100 | 11185.156 | 1.1376 | 11136.115 | 2142 | 0.854 |
| `rust.native.march-native` | ok | 10 | 11198.891 | 11178.602 | 11220.293 | 1.1439 | 11197.873 | 2186 | 0.824 |
| `nurl.wasm.wasmtime` | ok | 10 | 16222.546 | 15830.840 | 16563.924 | 1.6570 | 16246.964 | 42358 | 7.953 |
| `nurl.wasm.nwasm` | ok | 10 | 14936.641 | 14910.777 | 16019.347 | 1.5256 | 14935.293 | 4654 | 2.333 |
| `c.wasm.wasmtime` | ok | 10 | 15251.106 | 15227.196 | 15279.101 | 1.5578 | 15265.362 | 40962 | 4.796 |
| `c.wasm.nwasm` | ok | 10 | 15063.864 | 15048.690 | 15095.330 | 1.5386 | 15062.636 | 6376 | 1.829 |
| `rust.wasm.wasmtime` | ok | 10 | 15785.563 | 15762.712 | 15906.265 | 1.6123 | 15841.526 | 40786 | 26.054 |
| `rust.wasm.nwasm` | ok | 10 | 15137.268 | 15114.045 | 15181.451 | 1.5461 | 15135.942 | 7004 | 3.119 |

### `sieve`

Sieve of Eratosthenes to 10M. Part 22 (`amd-avx512ifma-vaes-sha-adx`). Output: `332289500`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 6814.391 | 6803.875 | 6921.646 | 1.2859 | 6813.878 | 11192 | 0.592 |
| `nurl.native.dispatch-off` | ok | 10 | 6808.831 | 6799.205 | 6819.608 | 1.2849 | 6808.415 | 11272 | 0.588 |
| `nurl.native.march-native` | ok | 10 | 5299.263 | 5285.713 | 5311.758 | 1.0000 | 5298.951 | 11272 | 0.622 |
| `c.native` | ok | 10 | 6785.655 | 6768.659 | 6806.885 | 1.2805 | 6785.108 | 11530 | 0.651 |
| `c.native.march-native` | ok | 10 | 6770.305 | 6748.875 | 6817.204 | 1.2776 | 6769.776 | 11488 | 0.644 |
| `rust.native` | ok | 10 | 6792.827 | 6766.604 | 6843.651 | 1.2818 | 6792.464 | 11802 | 0.841 |
| `rust.native.march-native` | ok | 10 | 5300.445 | 5291.463 | 5342.767 | 1.0002 | 5300.032 | 11864 | 0.833 |
| `nurl.wasm.wasmtime` | ok | 10 | 8009.698 | 8000.039 | 8048.509 | 1.5115 | 8029.405 | 50840 | 7.307 |
| `nurl.wasm.nwasm` | ok | 10 | 9703.533 | 9675.085 | 9732.269 | 1.8311 | 9702.885 | 14246 | 2.123 |
| `c.wasm.wasmtime` | ok | 10 | 10104.703 | 10086.949 | 10160.043 | 1.9068 | 10117.709 | 50278 | 4.557 |
| `c.wasm.nwasm` | ok | 10 | 9951.257 | 9921.531 | 9994.840 | 1.8779 | 9950.757 | 16052 | 1.560 |
| `rust.wasm.wasmtime` | ok | 10 | 9974.936 | 9954.390 | 10017.413 | 1.8823 | 10031.245 | 50228 | 24.930 |
| `rust.wasm.nwasm` | ok | 10 | 7722.574 | 7705.048 | 7810.021 | 1.4573 | 7721.879 | 16680 | 3.145 |

### `fib`

Recursive fib(35). Part 8 (`amd-avx512ifma-vaes-sha-adx`). Output: `4613732500`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 9307.996 | 8728.996 | 9471.674 | 1.0000 | 9307.243 | 1416 | 0.619 |
| `nurl.native.dispatch-off` | ok | 10 | 9321.817 | 8723.363 | 9513.027 | 1.0015 | 9321.182 | 1412 | 0.597 |
| `nurl.native.march-native` | ok | 10 | 9338.221 | 8776.229 | 9536.197 | 1.0032 | 9337.029 | 1416 | 0.629 |
| `c.native` | ok | 10 | 9574.810 | 9418.222 | 9961.353 | 1.0287 | 9574.103 | 1686 | 0.646 |
| `c.native.march-native` | ok | 10 | 9527.723 | 9067.501 | 9784.387 | 1.0236 | 9527.176 | 1762 | 0.642 |
| `rust.native` | ok | 10 | 9533.416 | 8990.695 | 9718.622 | 1.0242 | 9532.781 | 2094 | 0.874 |
| `rust.native.march-native` | ok | 10 | 9527.630 | 8986.338 | 9658.167 | 1.0236 | 9526.842 | 2154 | 0.870 |
| `nurl.wasm.wasmtime` | ok | 10 | 11802.910 | 10693.745 | 12161.614 | 1.2680 | 11817.274 | 41082 | 7.460 |
| `nurl.wasm.nwasm` | ok | 10 | 9745.596 | 9204.324 | 9981.823 | 1.0470 | 9744.976 | 4404 | 2.145 |
| `c.wasm.wasmtime` | ok | 10 | 12112.253 | 11389.232 | 12528.919 | 1.3013 | 12121.570 | 41674 | 4.801 |
| `c.wasm.nwasm` | ok | 10 | 9854.342 | 9219.453 | 10032.979 | 1.0587 | 9853.558 | 6290 | 1.603 |
| `rust.wasm.wasmtime` | ok | 10 | 11103.250 | 10656.326 | 11243.798 | 1.1929 | 11151.116 | 40492 | 21.899 |
| `rust.wasm.nwasm` | ok | 10 | 9787.602 | 9301.045 | 9969.919 | 1.0515 | 9786.946 | 6972 | 2.852 |

### `collatz`

Longest Collatz chain below 100k. Part 5 (`amd-avx512ifma-vaes-sha-adx`). Output: `744`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 7217.535 | 7208.050 | 7231.085 | 1.0006 | 7216.925 | 1416 | 0.602 |
| `nurl.native.dispatch-off` | ok | 10 | 7217.578 | 7209.754 | 7233.056 | 1.0006 | 7217.159 | 1414 | 0.588 |
| `nurl.native.march-native` | ok | 10 | 7218.805 | 7216.429 | 7237.953 | 1.0008 | 7218.252 | 1416 | 0.610 |
| `c.native` | ok | 10 | 7221.325 | 7217.579 | 7246.370 | 1.0011 | 7220.839 | 1704 | 0.655 |
| `c.native.march-native` | ok | 10 | 7214.492 | 7208.178 | 7234.706 | 1.0002 | 7213.965 | 1704 | 0.659 |
| `rust.native` | ok | 10 | 7217.821 | 7214.392 | 7240.356 | 1.0006 | 7217.402 | 2074 | 0.826 |
| `rust.native.march-native` | ok | 10 | 7213.183 | 7199.656 | 7224.892 | 1.0000 | 7212.701 | 2148 | 0.820 |
| `nurl.wasm.wasmtime` | ok | 10 | 11816.152 | 11810.616 | 11840.721 | 1.6381 | 11835.685 | 43174 | 8.286 |
| `nurl.wasm.nwasm` | ok | 10 | 11760.577 | 11753.817 | 11771.737 | 1.6304 | 11759.766 | 4402 | 2.130 |
| `c.wasm.wasmtime` | ok | 10 | 11836.199 | 11831.080 | 11857.692 | 1.6409 | 11849.142 | 40528 | 4.691 |
| `c.wasm.nwasm` | ok | 10 | 11765.484 | 11752.373 | 11785.639 | 1.6311 | 11764.815 | 6318 | 1.694 |
| `rust.wasm.wasmtime` | ok | 10 | 11830.757 | 11823.976 | 11836.962 | 1.6402 | 11886.053 | 40256 | 25.752 |
| `rust.wasm.nwasm` | ok | 10 | 11769.978 | 11756.794 | 11787.233 | 1.6317 | 11768.998 | 6950 | 2.954 |

### `matmul`

256x256 integer matrix product. Part 13 (`intel-avx512ifma-vaes-sha-adx`). Output: `196607939`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 7050.523 | 6998.289 | 7101.574 | 1.1063 | 7050.140 | 2952 | 0.701 |
| `nurl.native.dispatch-off` | ok | 10 | 7048.942 | 7022.210 | 7096.109 | 1.1061 | 7048.413 | 2952 | 0.637 |
| `nurl.native.march-native` | ok | 10 | 6521.215 | 6440.445 | 6565.240 | 1.0233 | 6520.810 | 2956 | 0.703 |
| `c.native` | ok | 10 | 7062.490 | 6883.611 | 7124.513 | 1.1082 | 7062.053 | 3324 | 0.720 |
| `c.native.march-native` | ok | 10 | 6529.678 | 6409.835 | 6551.576 | 1.0246 | 6529.234 | 3298 | 0.641 |
| `rust.native` | ok | 10 | 7042.146 | 6911.979 | 7073.849 | 1.1050 | 7041.633 | 3656 | 0.778 |
| `rust.native.march-native` | ok | 10 | 6521.169 | 6498.959 | 6532.813 | 1.0233 | 6520.680 | 3682 | 0.819 |
| `nurl.wasm.wasmtime` | ok | 10 | 6477.481 | 6382.090 | 6538.602 | 1.0164 | 6496.471 | 42302 | 7.458 |
| `nurl.wasm.nwasm` | ok | 10 | 6495.585 | 6363.610 | 6515.594 | 1.0192 | 6495.233 | 6038 | 1.816 |
| `c.wasm.wasmtime` | ok | 10 | 6372.984 | 6332.935 | 6426.180 | 1.0000 | 6387.184 | 45314 | 4.372 |
| `c.wasm.nwasm` | ok | 10 | 6465.192 | 6418.402 | 6529.075 | 1.0145 | 6464.749 | 7976 | 1.690 |
| `rust.wasm.wasmtime` | ok | 10 | 6474.014 | 6457.184 | 6518.366 | 1.0159 | 6523.189 | 42054 | 23.927 |
| `rust.wasm.nwasm` | ok | 10 | 6391.375 | 6331.871 | 6434.106 | 1.0029 | 6390.951 | 8398 | 3.105 |

### `json_parse`

20 parses of a 64 KB document. Part 11 (`amd-avx512ifma-vaes-sha-adx`). Output: `10000`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 1480.574 | 1467.370 | 1497.495 | 1.0000 | 1480.256 | 2080 | 0.621 |
| `nurl.native.dispatch-off` | ok | 10 | 1489.858 | 1470.475 | 1512.484 | 1.0063 | 1489.626 | 2080 | 0.622 |
| `nurl.native.march-native` | ok | 10 | 1483.460 | 1460.907 | 1504.267 | 1.0019 | 1483.209 | 2144 | 0.610 |
| `c.native` | ok | 10 | 3829.231 | 3800.338 | 3990.292 | 2.5863 | 3828.764 | 2220 | 0.657 |
| `c.native.march-native` | ok | 10 | 3858.582 | 3841.870 | 4034.592 | 2.6061 | 3858.069 | 2210 | 0.651 |
| `rust.native` | ok | 10 | 5739.721 | 5698.191 | 5812.238 | 3.8767 | 5739.102 | 2790 | 0.828 |
| `rust.native.march-native` | ok | 10 | 5690.246 | 5650.150 | 5725.385 | 3.8433 | 5688.891 | 2816 | 0.838 |
| `nurl.wasm.wasmtime` | ok | 10 | 4119.201 | 4104.332 | 4146.587 | 2.7822 | 4165.074 | 47136 | 8.520 |
| `nurl.wasm.nwasm` | ok | 10 | 4161.641 | 4111.011 | 4210.962 | 2.8108 | 4161.115 | 6602 | 2.330 |
| `c.wasm.wasmtime` | ok | 10 | 2258.962 | 2242.994 | 2266.985 | 1.5257 | 2286.671 | 43286 | 4.947 |
| `c.wasm.nwasm` | ok | 10 | 2026.381 | 2002.342 | 2188.435 | 1.3686 | 2025.961 | 7334 | 1.647 |
| `rust.wasm.wasmtime` | ok | 10 | 4279.692 | 4237.755 | 4413.574 | 2.8906 | 4360.338 | 44768 | 25.672 |
| `rust.wasm.nwasm` | ok | 10 | 4310.342 | 4279.507 | 5236.984 | 2.9113 | 4309.745 | 7858 | 3.228 |

### `nbody`

500k n-body integration steps. Part 14 (`intel-avx512ifma-vaes-sha-adx`). Output: `4595257639126130921`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 15693.869 | 15641.430 | 16116.277 | 1.0875 | 15692.987 | 1412 | 0.679 |
| `nurl.native.dispatch-off` | ok | 10 | 15753.513 | 15645.351 | 16080.858 | 1.0917 | 15752.678 | 1400 | 0.680 |
| `nurl.native.march-native` | ok | 10 | 18347.407 | 18231.825 | 18672.919 | 1.2714 | 18346.457 | 1414 | 0.662 |
| `c.native` | ok | 10 | 16281.321 | 16217.296 | 16671.979 | 1.1282 | 16280.472 | 1724 | 0.715 |
| `c.native.march-native` | ok | 10 | 18026.650 | 17804.022 | 18255.253 | 1.2492 | 18025.683 | 1804 | 0.711 |
| `rust.native` | ok | 10 | 14430.693 | 14307.349 | 14726.679 | 1.0000 | 14430.011 | 1936 | 0.851 |
| `rust.native.march-native` | ok | 10 | 14719.919 | 14619.363 | 15046.582 | 1.0200 | 14719.299 | 2124 | 0.884 |
| `nurl.wasm.wasmtime` | ok | 10 | 15937.672 | 15867.640 | 16392.554 | 1.1044 | 15965.267 | 42382 | 10.016 |
| `nurl.wasm.nwasm` | ok | 10 | 16395.643 | 16270.317 | 16776.926 | 1.1362 | 16393.546 | 4422 | 2.684 |
| `c.wasm.wasmtime` | ok | 10 | 15304.725 | 15142.003 | 15636.171 | 1.0606 | 15322.329 | 40604 | 5.334 |
| `c.wasm.nwasm` | ok | 10 | 15470.046 | 15357.157 | 15812.423 | 1.0720 | 15468.918 | 6342 | 1.983 |
| `rust.wasm.wasmtime` | ok | 10 | 15379.923 | 15312.605 | 15708.512 | 1.0658 | 15449.644 | 40466 | 31.873 |
| `rust.wasm.nwasm` | ok | 10 | 16266.745 | 16137.699 | 16618.988 | 1.1272 | 16265.120 | 6894 | 3.514 |

### `safe_record_array`

10M by-value record updates in a Vec. Part 20 (`intel-avx512ifma-vaes-sha-adx`). Output: `493282795038660272`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 23681.141 | 23674.034 | 23723.806 | 1.0416 | 23679.945 | 1562 | 0.666 |
| `nurl.native.dispatch-off` | ok | 10 | 23684.654 | 23672.725 | 23717.501 | 1.0418 | 23683.746 | 1564 | 0.682 |
| `nurl.native.march-native` | ok | 10 | 23513.147 | 23492.048 | 23551.456 | 1.0342 | 23511.707 | 1564 | 0.624 |
| `c.native` | ok | 10 | 22738.041 | 22724.163 | 22762.845 | 1.0002 | 22737.035 | 1820 | 0.723 |
| `c.native.march-native` | ok | 10 | 22734.622 | 22719.213 | 22749.097 | 1.0000 | 22733.728 | 1808 | 0.662 |
| `rust.native` | ok | 10 | 24835.480 | 24789.386 | 24865.536 | 1.0924 | 24834.052 | 2196 | 0.761 |
| `rust.native.march-native` | ok | 10 | 25071.185 | 25053.193 | 25722.998 | 1.1028 | 25069.843 | 2380 | 0.817 |
| `nurl.wasm.wasmtime` | ok | 10 | 28273.861 | 28203.538 | 28429.779 | 1.2436 | 28307.242 | 42542 | 7.280 |
| `nurl.wasm.nwasm` | ok | 10 | 32053.811 | 31932.623 | 32419.076 | 1.4099 | 32052.237 | 4682 | 1.726 |
| `c.wasm.wasmtime` | ok | 10 | 27787.404 | 27735.970 | 27855.217 | 1.2223 | 27800.283 | 40854 | 5.633 |
| `c.wasm.nwasm` | ok | 10 | 30069.368 | 29957.500 | 30186.359 | 1.3226 | 30068.307 | 6540 | 1.549 |
| `rust.wasm.wasmtime` | ok | 10 | 28225.902 | 28152.590 | 28338.103 | 1.2415 | 28275.547 | 42424 | 24.240 |
| `rust.wasm.nwasm` | ok | 10 | 29777.517 | 29708.614 | 29858.926 | 1.3098 | 29776.145 | 7072 | 2.594 |

### `payload_state_machine`

10M events through an enum/result state machine. Part 16 (`amd-avx512ifma-vaes-sha-adx`). Output: `5347458162351205441`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 30318.556 | 29409.255 | 30859.924 | 1.0724 | 30317.040 | 1428 | 0.553 |
| `nurl.native.dispatch-off` | ok | 10 | 29833.427 | 29162.060 | 30652.477 | 1.0552 | 29831.832 | 1392 | 0.547 |
| `nurl.native.march-native` | ok | 10 | 30051.883 | 29361.671 | 30889.270 | 1.0629 | 30048.600 | 1408 | 0.571 |
| `c.native` | ok | 10 | 29537.560 | 29102.219 | 29900.052 | 1.0447 | 29536.143 | 1698 | 0.642 |
| `c.native.march-native` | ok | 10 | 29241.184 | 28975.444 | 30100.847 | 1.0342 | 29239.854 | 1788 | 0.601 |
| `rust.native` | ok | 10 | 28584.640 | 28395.806 | 29463.709 | 1.0110 | 28583.334 | 2142 | 0.778 |
| `rust.native.march-native` | ok | 10 | 28272.945 | 27597.109 | 29193.098 | 1.0000 | 28271.748 | 2158 | 0.799 |
| `nurl.wasm.wasmtime` | ok | 10 | 64625.667 | 64307.138 | 70919.902 | 2.2858 | 64645.590 | 42276 | 6.462 |
| `nurl.wasm.nwasm` | ok | 10 | 59067.037 | 58486.476 | 59708.043 | 2.0892 | 59063.956 | 4666 | 1.889 |
| `c.wasm.wasmtime` | ok | 10 | 43547.967 | 43131.359 | 43930.954 | 1.5403 | 43555.667 | 40382 | 4.256 |
| `c.wasm.nwasm` | ok | 10 | 40443.352 | 40088.403 | 41401.599 | 1.4305 | 40440.291 | 6384 | 1.363 |
| `rust.wasm.wasmtime` | ok | 10 | 42104.274 | 41831.490 | 43266.192 | 1.4892 | 42140.717 | 41892 | 20.217 |
| `rust.wasm.nwasm` | ok | 10 | 44765.761 | 44518.786 | 45296.836 | 1.5833 | 44762.340 | 6830 | 2.805 |

### `captured_closure_queue`

10M calls through a queue of 16 closures. Part 3 (`amd-avx2-vaes-sha-adx`). Output: `7807778943232562778`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 44301.600 | 44226.224 | 44435.816 | 1.1396 | 44298.557 | 1440 | 0.709 |
| `nurl.native.dispatch-off` | ok | 10 | 44316.801 | 44226.915 | 44494.183 | 1.1399 | 44314.425 | 1416 | 0.715 |
| `nurl.native.march-native` | ok | 10 | 42793.531 | 42726.945 | 42884.829 | 1.1008 | 42790.248 | 1416 | 0.747 |
| `c.native` | ok | 10 | 42046.292 | 41858.892 | 42409.002 | 1.0815 | 42044.284 | 1708 | 0.804 |
| `c.native.march-native` | ok | 10 | 38876.202 | 38855.768 | 38944.882 | 1.0000 | 38874.159 | 1758 | 0.776 |
| `rust.native` | ok | 10 | 47173.836 | 47136.700 | 47242.155 | 1.2134 | 47171.245 | 2250 | 0.995 |
| `rust.native.march-native` | ok | 10 | 47163.942 | 47111.788 | 47218.301 | 1.2132 | 47161.673 | 2176 | 0.976 |
| `nurl.wasm.wasmtime` | ok | 10 | 68118.669 | 68068.598 | 69085.649 | 1.7522 | 68171.061 | 42746 | 9.802 |
| `nurl.wasm.nwasm` | ok | 10 | 85303.572 | 85124.806 | 85657.575 | 2.1942 | 85297.686 | 4734 | 2.697 |
| `c.wasm.wasmtime` | ok | 10 | 70432.003 | 70272.755 | 70604.827 | 1.8117 | 70451.483 | 42654 | 5.641 |
| `c.wasm.nwasm` | ok | 10 | 76590.853 | 76477.043 | 76711.656 | 1.9701 | 76585.941 | 6432 | 2.848 |
| `rust.wasm.wasmtime` | ok | 10 | 74613.125 | 74460.410 | 75048.622 | 1.9192 | 74687.904 | 44252 | 32.393 |
| `rust.wasm.nwasm` | ok | 10 | 85503.017 | 85128.390 | 85632.587 | 2.1994 | 85496.463 | 6782 | 4.702 |

### `dynamic_method_mix`

10M two-method calls on 64 trait objects. Part 7 (`intel-avx512ifma-vaes-sha-adx`). Output: `842230619483537169`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 60763.687 | 59043.472 | 61265.220 | 1.0557 | 60761.824 | 1392 | 0.647 |
| `nurl.native.dispatch-off` | ok | 10 | 59222.475 | 58550.920 | 60983.532 | 1.0289 | 59221.311 | 1392 | 0.661 |
| `nurl.native.march-native` | ok | 10 | 58581.910 | 57974.085 | 60055.526 | 1.0178 | 58580.342 | 1392 | 0.676 |
| `c.native` | ok | 10 | 58190.069 | 56751.707 | 59345.502 | 1.0110 | 58188.887 | 1830 | 0.686 |
| `c.native.march-native` | ok | 10 | 57556.735 | 56373.817 | 58648.349 | 1.0000 | 57553.963 | 1794 | 0.680 |
| `rust.native` | ok | 10 | 59410.246 | 59033.417 | 59756.050 | 1.0322 | 59408.781 | 2176 | 0.780 |
| `rust.native.march-native` | ok | 10 | 59406.145 | 57832.916 | 59856.103 | 1.0321 | 59403.723 | 2192 | 0.804 |
| `nurl.wasm.wasmtime` | ok | 10 | 95156.517 | 93274.464 | 96220.226 | 1.6533 | 95199.640 | 45006 | 9.435 |
| `nurl.wasm.nwasm` | ok | 10 | 106903.764 | 105085.317 | 110383.940 | 1.8574 | 106899.326 | 4760 | 2.371 |
| `c.wasm.wasmtime` | ok | 10 | 90483.253 | 87780.477 | 90959.572 | 1.5721 | 90501.456 | 40952 | 5.025 |
| `c.wasm.nwasm` | ok | 10 | 103449.779 | 99876.093 | 103806.544 | 1.7974 | 103446.431 | 6384 | 1.706 |
| `rust.wasm.wasmtime` | ok | 10 | 92688.730 | 90172.609 | 95411.132 | 1.6104 | 92759.066 | 43490 | 30.264 |
| `rust.wasm.nwasm` | ok | 10 | 101389.870 | 98776.795 | 103011.517 | 1.7616 | 101382.203 | 6954 | 3.301 |

### `csv_table_pipeline`

4 parses + scans of a 100k-row RFC 4180 table. Part 6 (`amd-avx512ifma-vaes-sha-adx`). Output: `1111406597239007603`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 24713.926 | 24591.498 | 24816.568 | 1.0000 | 24709.995 | 21056 | 0.610 |
| `nurl.native.dispatch-off` | ok | 10 | 24721.267 | 24630.970 | 26135.014 | 1.0003 | 24718.467 | 21056 | 0.607 |
| `nurl.native.march-native` | ok | 10 | 24731.785 | 24657.696 | 24854.237 | 1.0007 | 24729.293 | 21118 | 0.620 |
| `c.native` | ok | 10 | 39903.888 | 38848.160 | 40507.985 | 1.6146 | 39897.310 | 24870 | 0.647 |
| `c.native.march-native` | ok | 10 | 37363.127 | 36201.147 | 37991.749 | 1.5118 | 37358.974 | 24818 | 0.660 |
| `rust.native` | ok | 10 | 25496.578 | 25300.778 | 25931.227 | 1.0317 | 25493.558 | 26498 | 0.822 |
| `rust.native.march-native` | ok | 10 | 25064.002 | 24853.758 | 25363.950 | 1.0142 | 25061.181 | 26462 | 0.830 |
| `nurl.wasm.wasmtime` | ok | 10 | 52308.512 | 52174.062 | 52441.788 | 2.1166 | 52367.232 | 65618 | 7.697 |
| `nurl.wasm.nwasm` | ok | 10 | 50308.449 | 50173.497 | 50955.738 | 2.0356 | 50304.069 | 25876 | 2.216 |
| `c.wasm.wasmtime` | ok | 10 | 47195.243 | 47072.686 | 47319.013 | 1.9097 | 47214.787 | 79592 | 4.816 |
| `c.wasm.nwasm` | ok | 10 | 45821.352 | 45689.120 | 45999.968 | 1.8541 | 45817.159 | 43140 | 1.590 |
| `rust.wasm.wasmtime` | ok | 10 | 39463.767 | 39203.944 | 39982.020 | 1.5968 | 39526.856 | 77336 | 26.081 |
| `rust.wasm.nwasm` | ok | 10 | 38973.639 | 38727.205 | 39241.135 | 1.5770 | 38968.027 | 42170 | 3.155 |

### `chacha20`

ChaCha20 over 16 MiB (RFC 8439). Part 4 (`amd-avx512ifma-vaes-sha-adx`). Output: `335126746446435994`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 1599.504 | 1598.981 | 1605.039 | 1.0000 | 1599.283 | 1574 | 0.612 |
| `nurl.native.dispatch-off` | ok | 10 | 5406.321 | 5404.119 | 5430.358 | 3.3800 | 5405.851 | 1576 | 0.641 |
| `nurl.native.march-native` | ok | 10 | 1601.736 | 1599.226 | 1617.072 | 1.0014 | 1601.488 | 1568 | 0.664 |
| `c.native` | ok | 10 | 15468.215 | 15446.863 | 15502.707 | 9.6706 | 15466.169 | 1826 | 0.676 |
| `c.native.march-native` | ok | 10 | 12534.227 | 12530.127 | 12544.284 | 7.8363 | 12532.874 | 1862 | 0.664 |
| `rust.native` | ok | 10 | 16889.060 | 16800.088 | 16959.749 | 10.5589 | 16887.801 | 2204 | 0.848 |
| `rust.native.march-native` | ok | 10 | 13598.654 | 13581.581 | 13613.182 | 8.5018 | 13597.608 | 2166 | 0.837 |
| `nurl.wasm.wasmtime` | ok | 10 | 15406.800 | 15385.870 | 15443.778 | 9.6322 | 15444.281 | 45046 | 9.038 |
| `nurl.wasm.nwasm` | ok | 10 | 15365.235 | 15352.990 | 15417.379 | 9.6062 | 15363.092 | 4856 | 2.388 |
| `c.wasm.wasmtime` | ok | 10 | 17885.043 | 17869.288 | 17983.988 | 11.1816 | 17897.704 | 43052 | 4.866 |
| `c.wasm.nwasm` | ok | 10 | 19042.075 | 19034.049 | 19101.806 | 11.9050 | 19040.108 | 6412 | 1.631 |
| `rust.wasm.wasmtime` | ok | 10 | 17756.125 | 17734.446 | 17834.171 | 11.1010 | 17812.952 | 40658 | 26.408 |
| `rust.wasm.nwasm` | ok | 10 | 19479.250 | 19459.505 | 19567.540 | 12.1783 | 19476.716 | 6978 | 3.120 |

### `poly1305`

Poly1305 MACs over 64 MiB (RFC 8439). Part 17 (`amd-avx2-vaes-sha-adx`). Output: `617985324282525503`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 5048.500 | 5020.093 | 5262.369 | 1.0000 | 5048.071 | 1440 | 0.720 |
| `nurl.native.dispatch-off` | ok | 10 | 10241.022 | 10233.708 | 10257.044 | 2.0285 | 10240.203 | 1440 | 0.757 |
| `nurl.native.march-native` | ok | 10 | 10371.371 | 10365.726 | 10397.620 | 2.0543 | 10370.405 | 1392 | 0.776 |
| `c.native` | ok | 10 | 9669.485 | 9662.657 | 9712.504 | 1.9153 | 9668.712 | 1822 | 0.836 |
| `c.native.march-native` | ok | 10 | 9707.226 | 9700.059 | 9722.060 | 1.9228 | 9706.498 | 1826 | 0.803 |
| `rust.native` | ok | 10 | 9675.560 | 9667.617 | 9700.899 | 1.9165 | 9674.680 | 2214 | 1.010 |
| `rust.native.march-native` | ok | 10 | 9617.726 | 9612.387 | 9635.035 | 1.9051 | 9616.891 | 2160 | 1.019 |
| `nurl.wasm.wasmtime` | ok | 10 | 60748.864 | 60658.321 | 60868.586 | 12.0331 | 60784.206 | 42298 | 10.995 |
| `nurl.wasm.nwasm` | ok | 10 | 35680.679 | 35658.807 | 35808.252 | 7.0676 | 35677.873 | 4748 | 2.785 |
| `c.wasm.wasmtime` | ok | 10 | 55569.433 | 55078.745 | 55925.754 | 11.0071 | 55584.619 | 43226 | 6.813 |
| `c.wasm.nwasm` | ok | 10 | 27454.964 | 27358.754 | 27498.465 | 5.4382 | 27452.923 | 6336 | 2.195 |
| `rust.wasm.wasmtime` | ok | 10 | 65349.716 | 65270.426 | 65675.716 | 12.9444 | 65417.707 | 41920 | 34.780 |
| `rust.wasm.nwasm` | ok | 10 | 27076.857 | 27036.136 | 27106.019 | 5.3633 | 27075.056 | 6952 | 4.520 |

### `blake2b`

BLAKE2b-512 over 32 MiB (RFC 7693). Part 1 (`intel-avx512ifma-vaes-sha-adx`). Output: `8708907482688270081`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 20431.235 | 20328.592 | 20518.834 | 1.0428 | 20430.177 | 1392 | 0.661 |
| `nurl.native.dispatch-off` | ok | 10 | 20382.003 | 20295.365 | 20529.978 | 1.0403 | 20380.721 | 1440 | 0.659 |
| `nurl.native.march-native` | ok | 10 | 19593.264 | 19484.101 | 19756.868 | 1.0000 | 19590.806 | 1392 | 0.678 |
| `c.native` | ok | 10 | 24811.944 | 24554.554 | 25065.368 | 1.2664 | 24810.804 | 1898 | 0.718 |
| `c.native.march-native` | ok | 10 | 23814.719 | 23523.681 | 24436.015 | 1.2155 | 23813.319 | 1896 | 0.715 |
| `rust.native` | ok | 10 | 26179.964 | 26105.285 | 26316.875 | 1.3362 | 26179.497 | 2220 | 0.869 |
| `rust.native.march-native` | ok | 10 | 25297.130 | 25043.701 | 25941.707 | 1.2911 | 25296.744 | 2184 | 0.828 |
| `nurl.wasm.wasmtime` | ok | 10 | 21500.086 | 21350.090 | 21554.412 | 1.0973 | 21555.385 | 46462 | 10.212 |
| `nurl.wasm.nwasm` | ok | 10 | 21272.016 | 21085.818 | 21358.443 | 1.0857 | 21271.490 | 4488 | 2.467 |
| `c.wasm.wasmtime` | ok | 10 | 27780.369 | 27585.001 | 28021.782 | 1.4179 | 27799.487 | 40392 | 5.255 |
| `c.wasm.nwasm` | ok | 10 | 31964.603 | 31806.776 | 32209.176 | 1.6314 | 31963.909 | 6410 | 1.709 |
| `rust.wasm.wasmtime` | ok | 10 | 40650.221 | 40353.777 | 40743.195 | 2.0747 | 40724.223 | 40164 | 33.028 |
| `rust.wasm.nwasm` | ok | 10 | 39004.793 | 38842.861 | 39179.350 | 1.9907 | 39002.633 | 6530 | 3.584 |

### `sha512`

SHA-512 over 16 MiB (FIPS 180-4). Part 21 (`amd-avx512ifma-vaes-sha-adx`). Output: `3358080520504852300`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 18749.463 | 18727.735 | 18777.848 | 1.1028 | 18748.122 | 1440 | 0.592 |
| `nurl.native.dispatch-off` | ok | 10 | 18755.706 | 18717.879 | 18785.411 | 1.1031 | 18753.911 | 1440 | 0.584 |
| `nurl.native.march-native` | ok | 10 | 17002.082 | 16983.892 | 17009.079 | 1.0000 | 17000.778 | 1440 | 0.609 |
| `c.native` | ok | 10 | 19875.380 | 19854.130 | 19901.104 | 1.1690 | 19873.637 | 1916 | 0.657 |
| `c.native.march-native` | ok | 10 | 17851.468 | 17792.487 | 18112.259 | 1.0500 | 17849.833 | 1940 | 0.642 |
| `rust.native` | ok | 10 | 20148.776 | 20128.133 | 20201.232 | 1.1851 | 20146.648 | 2172 | 0.837 |
| `rust.native.march-native` | ok | 10 | 17960.957 | 17923.054 | 18157.658 | 1.0564 | 17959.588 | 2172 | 0.815 |
| `nurl.wasm.wasmtime` | ok | 10 | 22458.731 | 22440.186 | 22536.439 | 1.3209 | 22492.453 | 42916 | 8.126 |
| `nurl.wasm.nwasm` | ok | 10 | 22570.035 | 22540.186 | 22631.087 | 1.3275 | 22567.879 | 4382 | 2.264 |
| `c.wasm.wasmtime` | ok | 10 | 23327.053 | 23291.606 | 23448.652 | 1.3720 | 23338.407 | 41580 | 4.760 |
| `c.wasm.nwasm` | ok | 10 | 24410.513 | 24392.276 | 24443.896 | 1.4357 | 24408.457 | 6394 | 1.630 |
| `rust.wasm.wasmtime` | ok | 10 | 23750.226 | 23725.340 | 23788.098 | 1.3969 | 23807.346 | 40068 | 25.602 |
| `rust.wasm.nwasm` | ok | 10 | 25428.458 | 25389.179 | 25474.966 | 1.4956 | 25426.740 | 6546 | 3.127 |

### `x25519`

1000 chained X25519 scalar mults (RFC 7748). Part 24 (`intel-avx512ifma-vaes-sha-adx`). Output: `4027493261639291887`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 14145.864 | 14096.313 | 14224.995 | 1.0000 | 14145.247 | 1420 | 0.667 |
| `nurl.native.dispatch-off` | ok | 10 | 17134.674 | 17073.311 | 17200.354 | 1.2113 | 17133.508 | 1392 | 0.675 |
| `nurl.native.march-native` | ok | 10 | 14743.553 | 14681.627 | 14807.940 | 1.0423 | 14743.149 | 1392 | 0.654 |
| `c.native` | ok | 10 | 23320.593 | 23222.825 | 23459.093 | 1.6486 | 23320.477 | 1734 | 0.723 |
| `c.native.march-native` | ok | 10 | 22738.343 | 22611.244 | 22913.065 | 1.6074 | 22737.893 | 1830 | 0.700 |
| `rust.native` | ok | 10 | 22152.567 | 22105.995 | 22223.346 | 1.5660 | 22150.463 | 2174 | 0.862 |
| `rust.native.march-native` | ok | 10 | 21601.678 | 21550.245 | 21699.262 | 1.5271 | 21601.321 | 2144 | 0.860 |
| `nurl.wasm.wasmtime` | ok | 10 | 110590.516 | 110155.582 | 110938.738 | 7.8179 | 110647.036 | 44964 | 9.358 |
| `nurl.wasm.nwasm` | ok | 10 | 64710.811 | 64540.128 | 65099.618 | 4.5745 | 64708.849 | 5260 | 2.447 |
| `c.wasm.wasmtime` | ok | 10 | 129733.148 | 128926.666 | 130307.425 | 9.1711 | 129769.968 | 52058 | 6.853 |
| `c.wasm.nwasm` | ok | 10 | 64411.263 | 64274.849 | 64874.070 | 4.5534 | 64410.656 | 14566 | 1.736 |
| `rust.wasm.wasmtime` | ok | 10 | 159479.671 | 158712.285 | 160063.353 | 11.2739 | 159577.085 | 54660 | 32.771 |
| `rust.wasm.nwasm` | ok | 10 | 64361.970 | 64136.576 | 64607.488 | 4.5499 | 64360.935 | 16880 | 3.497 |

## Compile time

Median wall ms of the whole build of each artefact (NURL native: `nurlc` + clang).

| Benchmark | `nurl.native` | `nurl.native.march-native` | `nurl.wasm` | `c.native` | `c.native.march-native` | `c.wasm` | `rust.native` | `rust.native.march-native` | `rust.wasm` |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| _(floor)_ | _69.644_ | _71.430_ | _61.598_ | _28.919_ | _29.917_ | _41.619_ | _64.546_ | _62.931_ | _73.859_ |
| `lcg` | 80.742 | 81.363 | 67.281 | 33.597 | 36.086 | 41.789 | 68.011 | 70.906 | 81.617 |
| `packet_classifier` | 56.804 | 57.003 | 41.608 | 22.747 | 21.644 | 24.253 | 50.682 | 48.898 | 55.729 |
| `ring_write` | 90.092 | 93.732 | 82.184 | 36.163 | 38.630 | 40.330 | 71.671 | 76.645 | 83.918 |
| `histogram_bins` | 72.119 | 75.261 | 57.492 | 31.928 | 33.561 | 31.435 | 60.598 | 63.258 | 67.270 |
| `prefix_scan` | 67.201 | 65.026 | 53.977 | 25.470 | 24.464 | 22.929 | 53.751 | 50.540 | 62.851 |
| `binary_search` | 79.322 | 82.164 | 58.819 | 33.521 | 36.302 | 32.661 | 67.976 | 71.309 | 81.035 |
| `sort_window` | 82.836 | 84.581 | 74.849 | 34.500 | 36.350 | 34.294 | 98.921 | 72.895 | 80.302 |
| `bloom_filter` | 83.955 | 88.592 | 75.469 | 35.811 | 40.691 | 35.827 | 68.184 | 71.015 | 77.333 |
| `hash_join` | 137.374 | 149.452 | 122.598 | 57.174 | 75.158 | 36.532 | 100.465 | 120.248 | 108.596 |
| `sieve` | 80.395 | 87.676 | 69.288 | 37.561 | 44.161 | 34.118 | 74.494 | 80.446 | 82.562 |
| `fib` | 68.432 | 69.990 | 51.630 | 32.558 | 32.737 | 30.520 | 97.593 | 65.337 | 68.361 |
| `collatz` | 73.451 | 76.518 | 61.433 | 32.703 | 33.471 | 36.867 | 63.900 | 68.464 | 74.635 |
| `matmul` | 72.807 | 78.229 | 56.805 | 29.475 | 33.515 | 24.991 | 68.443 | 75.543 | 71.445 |
| `json_parse` | 305.281 | 316.572 | 271.097 | 56.874 | 59.765 | 35.543 | 150.478 | 152.341 | 132.373 |
| `nbody` | 106.293 | 113.160 | 92.555 | 52.880 | 54.884 | 34.547 | 92.368 | 95.135 | 111.641 |
| `safe_record_array` | 191.927 | 193.301 | 84.891 | 30.347 | 30.444 | 25.753 | 73.277 | 72.203 | 78.363 |
| `payload_state_machine` | 149.693 | 148.590 | 92.855 | 35.283 | 37.394 | 30.163 | 75.734 | 78.125 | 79.324 |
| `captured_closure_queue` | 270.565 | 277.279 | 165.768 | 52.953 | 57.285 | 42.716 | 129.165 | 132.313 | 131.509 |
| `dynamic_method_mix` | 273.459 | 266.631 | 130.728 | 42.076 | 44.566 | 30.536 | 109.063 | 110.404 | 122.277 |
| `csv_table_pipeline` | 503.909 | 533.308 | 435.797 | 117.812 | 130.006 | 34.739 | 208.478 | 232.083 | 220.316 |
| `chacha20` | 471.763 | 391.038 | 671.841 | 56.294 | 59.331 | 37.488 | 106.161 | 109.305 | 110.366 |
| `poly1305` | 399.217 | 377.898 | 415.107 | 68.233 | 89.370 | 40.087 | 123.129 | 125.383 | 133.471 |
| `blake2b` | 383.225 | 368.928 | 246.638 | 61.447 | 67.814 | 34.047 | 127.753 | 139.870 | 138.662 |
| `sha512` | 312.905 | 324.679 | 199.968 | 47.635 | 57.415 | 37.099 | 98.876 | 109.970 | 105.836 |
| `x25519` | 1382.318 | 1220.611 | 821.520 | 559.609 | 493.001 | 35.260 | 638.719 | 609.283 | 661.434 |

## Artefact size

Bytes as built, and after removing debug information: native with `strip`, wasm with
every custom section removed. The `.debug_*` sections and custom sections present are
in the JSON (`facts`).

| Benchmark | `nurl.native` | `nurl.native.march-native` | `nurl.wasm` | `c.native` | `c.native.march-native` | `c.wasm` | `rust.native` | `rust.native.march-native` | `rust.wasm` |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `lcg` | 11888 / 8336 | 12080 / 8528 | 25919 / 25919 | 6176 / 4520 | 6256 / 4600 | 951976 / 20755 | 4493016 / 337472 | 4493096 / 337552 | 2188619 / 52499 |
| `packet_classifier` | 11888 / 8336 | 12016 / 8464 | 25876 / 25876 | 6176 / 4504 | 6336 / 4664 | 952047 / 20713 | 4493416 / 337608 | 4493576 / 337768 | 2188562 / 52259 |
| `ring_write` | 12216 / 8576 | 12408 / 8768 | 26141 / 26141 | 6368 / 4672 | 6536 / 4872 | 952321 / 20785 | 4493432 / 337672 | 4493720 / 337960 | 2188603 / 52342 |
| `histogram_bins` | 12536 / 8896 | 13240 / 9600 | 26238 / 26238 | 6608 / 4912 | 7216 / 5544 | 952522 / 20868 | 4493680 / 337896 | 4494416 / 338632 | 2188707 / 52422 |
| `prefix_scan` | 12144 / 8592 | 12080 / 8528 | 26328 / 26328 | 6424 / 4760 | 6520 / 4856 | 953298 / 21148 | 4493648 / 337880 | 4493632 / 337864 | 2188963 / 52696 |
| `binary_search` | 13128 / 9512 | 13192 / 9576 | 26250 / 26250 | 6760 / 5096 | 7048 / 5384 | 953053 / 21293 | 4494360 / 338576 | 4494664 / 338880 | 2189499 / 53162 |
| `sort_window` | 12368 / 8784 | 12368 / 8784 | 26517 / 26517 | 6408 / 4744 | 6488 / 4824 | 953593 / 21243 | 4493744 / 337976 | 4493744 / 337976 | 2189058 / 52791 |
| `bloom_filter` | 12408 / 8768 | 12920 / 9280 | 26381 / 26381 | 6512 / 4816 | 7216 / 5520 | 953585 / 21009 | 4493608 / 337832 | 4493800 / 338024 | 2188821 / 52548 |
| `hash_join` | 19760 / 16088 | 17136 / 13464 | 28421 / 28421 | 8480 / 6784 | 11296 / 9600 | 960652 / 23026 | 4495856 / 340104 | 4498656 / 342904 | 2191138 / 54830 |
| `sieve` | 12536 / 8896 | 13368 / 9728 | 26219 / 26219 | 7016 / 5264 | 8328 / 6576 | 953223 / 21485 | 4492992 / 337576 | 4493792 / 338376 | 2188591 / 52424 |
| `fib` | 11864 / 8272 | 11864 / 8272 | 25875 / 25875 | 6272 / 4584 | 6272 / 4584 | 952012 / 20711 | 4492560 / 337144 | 4492560 / 337144 | 2188197 / 52114 |
| `collatz` | 11824 / 8272 | 12016 / 8464 | 25860 / 25860 | 6136 / 4472 | 6296 / 4632 | 952064 / 20698 | 4492448 / 337064 | 4492608 / 337224 | 2188175 / 52101 |
| `matmul` | 12856 / 9216 | 14584 / 10944 | 26486 / 26486 | 7112 / 5360 | 8344 / 6592 | 953856 / 21729 | 4493840 / 338240 | 4495168 / 339568 | 2189317 / 53079 |
| `json_parse` | 43368 / 35584 | 43432 / 35648 | 49004 / 49004 | 10040 / 7968 | 10056 / 7984 | 1045292 / 29914 | 4507144 / 348856 | 4507144 / 348856 | 2219734 / 77384 |
| `nbody` | 13768 / 10152 | 13832 / 10216 | 28093 / 28093 | 8112 / 6264 | 7968 / 6120 | 956165 / 22677 | 4494312 / 338936 | 4494280 / 338904 | 2189868 / 53804 |
| `safe_record_array` | 34256 / 27616 | 34384 / 27744 | 37447 / 37447 | 6872 / 5144 | 7352 / 5624 | 955771 / 21938 | 4494568 / 338528 | 4494616 / 338576 | 2190015 / 53502 |
| `payload_state_machine` | 28152 / 22272 | 28216 / 22336 | 34420 / 34420 | 7048 / 5280 | 7048 / 5280 | 958029 / 21890 | 4495216 / 339112 | 4495248 / 339144 | 2190264 / 53672 |
| `captured_closure_queue` | 39920 / 32304 | 39920 / 32304 | 40244 / 40244 | 9120 / 7088 | 9152 / 7120 | 961994 / 23456 | 4500304 / 342104 | 4500304 / 342104 | 2193399 / 55504 |
| `dynamic_method_mix` | 38920 / 31416 | 38920 / 31416 | 39111 / 39111 | 8872 / 6608 | 8888 / 6624 | 959354 / 22634 | 4498352 / 340904 | 4498352 / 340904 | 2192089 / 54736 |
| `csv_table_pipeline` | 71784 / 63784 | 73192 / 65192 | 71096 / 71096 | 17232 / 15136 | 18112 / 16016 | 988574 / 30491 | 4505104 / 348512 | 4505904 / 349312 | 2199785 / 62681 |
| `chacha20` | 47392 / 41128 | 41536 / 35048 | 40348 / 40348 | 7648 / 5928 | 8320 / 6600 | 959651 / 22481 | 4494016 / 338584 | 4494640 / 339208 | 2189791 / 53609 |
| `poly1305` | 40520 / 33800 | 40720 / 33672 | 35872 / 35872 | 7520 / 5800 | 7536 / 5816 | 957699 / 22301 | 4493824 / 338392 | 4493872 / 338440 | 2189484 / 53291 |
| `blake2b` | 41048 / 34504 | 42008 / 35464 | 44266 / 44266 | 9072 / 7256 | 9808 / 7992 | 962177 / 23847 | 4496400 / 340904 | 4496976 / 341480 | 2191875 / 55593 |
| `sha512` | 38656 / 31904 | 38848 / 32096 | 42421 / 42421 | 8368 / 6584 | 9872 / 8088 | 958693 / 23155 | 4495056 / 339568 | 4496560 / 341072 | 2190816 / 54544 |
| `x25519` | 48640 / 42472 | 48592 / 42472 | 49600 / 49600 | 40312 / 38592 | 34456 / 32736 | 1203806 / 76839 | 4527024 / 371592 | 4521024 / 365592 | 2244464 / 108356 |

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

