# WebAssembly and native benchmark — raw measurements

Generated `2026-12-18T15:32:26Z` by `bench/wasmraw.py report`. Generated file; the next run
overwrites it. Every number below is in [`results/wasmraw-x300.json`](results/wasmraw-x300.json), with every individual
sample.

| Item | Value |
|---|---|
| Commit | `c07add2ec119bf4828877aa124145d97c5531382` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/50314204664 |
| Workload scale | ×300 (`BENCH_SCALE` in every source) |
| Timed runs per cell | 5 |
| Timed compiles per artefact | 3 |
| Per-run timeout | 1800 s |
| Run-order seed | 922080760 |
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
| 0 | `binary_search` | AMD EPYC 9V45 96-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 1 | `blake2b` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366604 | `Linux 7.0.0-1024-azure x86_64` | — |
| 2 | `bloom_filter` | INTEL(R) XEON(R) PLATINUM 8573C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16365584 | `Linux 7.0.0-1024-azure x86_64` | schedutil |
| 3 | `captured_closure_queue` | AMD EPYC 9V45 96-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366596 | `Linux 7.0.0-1024-azure x86_64` | — |
| 4 | `chacha20` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366604 | `Linux 7.0.0-1024-azure x86_64` | — |
| 5 | `collatz` | AMD EPYC 7763 64-Core Processor | `amd-avx2-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 6 | `csv_table_pipeline` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366604 | `Linux 7.0.0-1024-azure x86_64` | — |
| 7 | `dynamic_method_mix` | AMD EPYC 7763 64-Core Processor | `amd-avx2-vaes-sha-adx` | 4 | 16366632 | `Linux 7.0.0-1020-azure x86_64` | — |
| 8 | `fib` | Intel(R) Xeon(R) 6973P-C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16365620 | `Linux 7.0.0-1020-azure x86_64` | schedutil |
| 9 | `hash_join` | Intel(R) Xeon(R) 6975P-C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16077508 | `Linux 7.0.0-1021-aws x86_64` | — |
| 10 | `histogram_bins` | AMD EPYC 7763 64-Core Processor | `amd-avx2-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 11 | `json_parse` | AMD EPYC 9V45 96-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 12 | `lcg` | AMD EPYC 7763 64-Core Processor | `amd-avx2-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 13 | `matmul` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366608 | `Linux 7.0.0-1024-azure x86_64` | — |
| 14 | `nbody` | AMD EPYC 9V45 96-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 15 | `packet_classifier` | INTEL(R) XEON(R) PLATINUM 8573C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16365588 | `Linux 7.0.0-1024-azure x86_64` | schedutil |
| 16 | `payload_state_machine` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366604 | `Linux 7.0.0-1024-azure x86_64` | — |
| 17 | `poly1305` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366604 | `Linux 7.0.0-1024-azure x86_64` | — |
| 18 | `prefix_scan` | AMD EPYC 9V45 96-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366596 | `Linux 7.0.0-1024-azure x86_64` | — |
| 19 | `ring_write` | AMD EPYC 7763 64-Core Processor | `amd-avx2-vaes-sha-adx` | 4 | 16366592 | `Linux 7.0.0-1024-azure x86_64` | — |
| 20 | `safe_record_array` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366604 | `Linux 7.0.0-1024-azure x86_64` | — |
| 21 | `sha512` | AMD EPYC 9V45 96-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 22 | `sieve` | Intel(R) Xeon(R) 6975P-C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16077504 | `Linux 7.0.0-1021-aws x86_64` | — |
| 23 | `sort_window` | AMD EPYC 9V45 96-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366596 | `Linux 7.0.0-1024-azure x86_64` | — |
| 24 | `x25519` | AMD EPYC 7763 64-Core Processor | `amd-avx2-vaes-sha-adx` | 4 | 16366592 | `Linux 7.0.0-1024-azure x86_64` | — |

CPU flags per part (the dispatch-relevant set `bench/cpu_env.py` reads):

* part 0: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 1: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 2: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 3: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 4: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 5: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq`
* part 6: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 7: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq`
* part 8: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 9: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 10: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq`
* part 11: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 12: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq`
* part 13: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 14: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 15: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 16: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 17: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 18: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 19: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq`
* part 20: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 21: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 22: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 23: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 24: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq`

## Toolchains

| Tool | Version |
|---|---|
| nurl | `v0.103.0-92-gc07add2ec` |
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
| 5 | `avx2 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 6 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 7 | `avx2 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 8 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 9 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 10 | `avx2 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 11 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 12 | `avx2 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 13 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 14 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 15 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 16 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 17 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 18 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 19 | `avx2 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 20 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 21 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 22 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 23 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 24 | `avx2 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |

The two words are `chacha20poly1305_cpu_tier` and `x25519_cpu_tier`
(`stdlib/std/chacha20poly1305.nu`, `stdlib/std/x25519.nu`).

## Native cells

Median wall-clock ms. Bold: lowest in the table's row.

| Benchmark | NURL | NURL dispatch-off | NURL -march | C | C -march | Rust | Rust -march |
|---|---:|---:|---:|---:|---:|---:|---:|
| _(floor, measured in the `lcg` job)_ | _0.776_ | _0.723_ | _0.780_ | _0.884_ | _0.865_ | _1.035_ | _1.080_ |
| `lcg` | 11195.661 | 11194.230 | 11194.212 | **11193.740** | 11195.121 | 11196.810 | 11198.390 |
| `packet_classifier` | **19640.204** | 19642.898 | 21551.462 | 21590.758 | 21578.486 | 21231.714 | 21523.448 |
| `ring_write` | 12128.429 | 12130.548 | 11439.116 | 12140.966 | 11443.871 | 12135.777 | **11437.223** |
| `histogram_bins` | 11323.438 | 11328.550 | 11196.280 | 11192.649 | **11189.429** | 11819.245 | 11584.544 |
| `prefix_scan` | 4581.013 | 4592.100 | **4490.889** | 4542.236 | 4546.886 | 4563.895 | 4517.681 |
| `binary_search` | 4187.844 | 4197.116 | 4086.025 | 4192.599 | **4039.392** | 4424.171 | 4290.592 |
| `sort_window` | 5818.217 | 5721.131 | 5837.487 | 11946.389 | 13129.055 | 5690.552 | **5681.583** |
| `bloom_filter` | 3862.593 | 3885.078 | 4572.417 | 3910.438 | 4324.698 | 3918.280 | **3812.738** |
| `hash_join` | **5173.380** | 5183.665 | 5863.848 | 6074.529 | 5794.440 | 6107.790 | 5865.557 |
| `sieve` | 9646.792 | 9752.967 | **9014.074** | 9876.670 | 9054.350 | 9656.492 | 9122.991 |
| `fib` | 6507.205 | 6451.609 | 6713.182 | 5270.070 | **5266.577** | 6107.469 | 6108.700 |
| `collatz` | 4859.883 | 4866.924 | 4834.403 | 4859.839 | 4830.864 | 4842.822 | **4830.507** |
| `matmul` | 10075.323 | **10073.337** | 10817.669 | 10095.890 | 10821.322 | 10221.726 | 10813.661 |
| `json_parse` | 674.564 | **668.945** | 683.655 | 1753.537 | 1739.955 | 2664.575 | 2682.381 |
| `nbody` | 7334.723 | 7251.084 | 7392.082 | 7940.435 | 8535.134 | **6891.460** | 7376.926 |
| `safe_record_array` | 14271.484 | 14243.952 | **13165.218** | 13619.085 | 13490.048 | 16423.304 | 16982.897 |
| `payload_state_machine` | 18935.571 | 18961.989 | 18556.271 | 18349.375 | **18179.866** | 18412.933 | 18395.693 |
| `captured_closure_queue` | 22015.133 | 21793.523 | 22404.851 | 22758.695 | **21014.554** | 24666.683 | 24086.376 |
| `dynamic_method_mix` | 34149.960 | 34202.557 | 34653.367 | 37218.105 | **33967.828** | 36048.932 | 35853.821 |
| `csv_table_pipeline` | **14876.096** | 14886.685 | 14960.988 | 24772.902 | 23180.598 | 15801.921 | 15418.817 |
| `chacha20` | 961.795 | 3244.961 | **961.699** | 9300.239 | 7532.565 | 10152.222 | 8162.698 |
| `poly1305` | 3119.392 | 6015.793 | **2769.433** | 5717.988 | 5808.619 | 5692.370 | 5638.818 |
| `blake2b` | 10558.979 | **10556.459** | 10768.730 | 16670.635 | 15722.993 | 17659.191 | 17065.365 |
| `sha512` | 10351.140 | 10351.780 | 9591.416 | 11468.897 | 9641.397 | 11241.900 | **9127.822** |
| `x25519` | **9040.591** | 11852.380 | 9139.131 | 15963.757 | 15429.596 | 15276.687 | 15613.012 |

## wasm cells

Median wall-clock ms. Bold: lowest in the table's row.

| Benchmark | NURL wasmtime | NURL nwasm | C wasmtime | C nwasm | Rust wasmtime | Rust nwasm |
|---|---:|---:|---:|---:|---:|---:|
| _(floor, measured in the `lcg` job)_ | _10.757_ | _3.012_ | _6.836_ | _2.403_ | _31.629_ | _5.037_ |
| `lcg` | 11225.591 | **11199.572** | 11227.361 | 11206.819 | 11228.813 | 11203.411 |
| `packet_classifier` | 15296.422 | **15139.583** | 15296.308 | 15147.615 | 15967.262 | 15150.435 |
| `ring_write` | 14967.212 | **13057.882** | 14957.560 | 13073.961 | 14966.338 | 13070.487 |
| `histogram_bins` | 14789.517 | 11644.396 | 13541.004 | 12133.385 | 14329.281 | **11203.030** |
| `prefix_scan` | 1288.389 | 1198.313 | 1458.546 | 1258.632 | 1303.724 | **1184.171** |
| `binary_search` | 11860.073 | **10290.999** | 12994.226 | 10955.314 | 12471.752 | 10928.974 |
| `sort_window` | 6377.808 | 5872.853 | 5664.384 | 5339.483 | 5550.594 | **5331.692** |
| `bloom_filter` | 3866.304 | **2973.347** | 3534.195 | 3178.548 | 3604.370 | 2982.986 |
| `hash_join` | 9530.055 | 8313.679 | **7793.524** | 8406.289 | 9653.579 | 8242.338 |
| `sieve` | **9913.281** | 10095.744 | 10232.361 | 10272.129 | 10099.039 | 10414.897 |
| `fib` | 8345.229 | 6158.966 | 8013.290 | 6037.361 | 8055.787 | **5777.812** |
| `collatz` | 7957.459 | **7931.135** | 7963.257 | 7937.376 | 7961.207 | 7931.708 |
| `matmul` | 8763.581 | 7625.691 | 7152.467 | 5734.484 | 7073.939 | **5521.340** |
| `json_parse` | 1929.136 | 1918.479 | 877.384 | **840.006** | 1933.557 | 1786.819 |
| `nbody` | 7010.277 | 7143.495 | **7007.856** | 7250.766 | 7076.122 | 7463.251 |
| `safe_record_array` | 18638.313 | 18992.011 | 17145.519 | 18256.631 | **16964.629** | 18088.082 |
| `payload_state_machine` | 47235.531 | 45428.218 | 26644.682 | **26100.861** | 26324.390 | 26460.563 |
| `captured_closure_queue` | **32684.528** | 36627.954 | 35322.453 | 35056.236 | 34822.402 | 37611.160 |
| `dynamic_method_mix` | 63655.493 | 75500.715 | 58086.237 | 69711.951 | **57982.897** | 75108.881 |
| `csv_table_pipeline` | 31644.847 | 30383.836 | 28510.509 | 27695.839 | 24077.445 | **23798.042** |
| `chacha20` | 9274.213 | **9232.779** | 10778.820 | 11453.000 | 10709.940 | 11713.248 |
| `poly1305` | 28956.385 | 16905.025 | 28531.524 | **14997.786** | 35238.666 | 15483.964 |
| `blake2b` | **11763.445** | 12965.983 | 18664.571 | 20368.882 | 22846.763 | 24609.940 |
| `sha512` | **11969.180** | 12291.837 | 13088.141 | 14163.393 | 12790.987 | 13968.720 |
| `x25519` | 85161.003 | **42762.074** | 111356.929 | 44873.603 | 127446.144 | 46320.610 |

## Wins

Per comparison: how many rows each cell won (lowest median wall time). A tie counts
for every tied cell. Rows where a cell of the comparison is not ok are counted only
among the cells that are.

**native, default flags: NURL / C / Rust** (25 rows)

| Cell | Rows won |
|---|---:|
| `nurl.native` | 16 |
| `c.native` | 6 |
| `rust.native` | 3 |

**native, -march=native: NURL / C / Rust** (25 rows)

| Cell | Rows won |
|---|---:|
| `nurl.native.march-native` | 10 |
| `rust.native.march-native` | 8 |
| `c.native.march-native` | 7 |

**native, NURL CPU dispatch off vs C / Rust default flags** (25 rows)

| Cell | Rows won |
|---|---:|
| `nurl.native.dispatch-off` | 13 |
| `c.native` | 7 |
| `rust.native` | 5 |

**wasm on wasmtime: NURL / C / Rust module** (25 rows)

| Cell | Rows won |
|---|---:|
| `nurl.wasm.wasmtime` | 10 |
| `c.wasm.wasmtime` | 9 |
| `rust.wasm.wasmtime` | 6 |

**wasm on nwasm: NURL / C / Rust module** (25 rows)

| Cell | Rows won |
|---|---:|
| `nurl.wasm.nwasm` | 12 |
| `rust.wasm.nwasm` | 8 |
| `c.wasm.nwasm` | 5 |

**NURL module: wasmtime / nwasm** (25 rows)

| Cell | Rows won |
|---|---:|
| `nurl.wasm.nwasm` | 18 |
| `nurl.wasm.wasmtime` | 7 |

**C module: wasmtime / nwasm** (25 rows)

| Cell | Rows won |
|---|---:|
| `c.wasm.nwasm` | 17 |
| `c.wasm.wasmtime` | 8 |

**Rust module: wasmtime / nwasm** (25 rows)

| Cell | Rows won |
|---|---:|
| `rust.wasm.nwasm` | 16 |
| `rust.wasm.wasmtime` | 9 |

**all thirteen cells** (25 rows)

| Cell | Rows won |
|---|---:|
| `c.native.march-native` | 6 |
| `nurl.native.march-native` | 4 |
| `nurl.native` | 3 |
| `rust.native.march-native` | 3 |
| `rust.wasm.nwasm` | 3 |
| `nurl.native.dispatch-off` | 2 |
| `nurl.wasm.nwasm` | 2 |
| `c.native` | 1 |
| `rust.native` | 1 |
| `nurl.wasm.wasmtime` | 0 |
| `c.wasm.wasmtime` | 0 |
| `c.wasm.nwasm` | 0 |
| `rust.wasm.wasmtime` | 0 |

### Winner per row

`next / winner` is the next-lowest median in the comparison divided by the winner's.

| Benchmark | Comparison | Winner | Median ms | next / winner |
|---|---|---|---:|---:|
| `lcg` | native, default flags: NURL / C / Rust | `c.native` | 11193.740 | 1.0002 |
| `lcg` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 11194.212 | 1.0001 |
| `lcg` | native, NURL CPU dispatch off vs C / Rust default flags | `c.native` | 11193.740 | 1.0000 |
| `lcg` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 11225.591 | 1.0002 |
| `lcg` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 11199.572 | 1.0003 |
| `lcg` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 11199.572 | 1.0023 |
| `lcg` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 11206.819 | 1.0018 |
| `lcg` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 11203.411 | 1.0023 |
| `lcg` | all thirteen cells | `c.native` | 11193.740 | 1.0000 |
| `packet_classifier` | native, default flags: NURL / C / Rust | `nurl.native` | 19640.204 | 1.0810 |
| `packet_classifier` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 21523.448 | 1.0013 |
| `packet_classifier` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 19642.898 | 1.0809 |
| `packet_classifier` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 15296.308 | 1.0000 |
| `packet_classifier` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 15139.583 | 1.0005 |
| `packet_classifier` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 15139.583 | 1.0104 |
| `packet_classifier` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 15147.615 | 1.0098 |
| `packet_classifier` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 15150.435 | 1.0539 |
| `packet_classifier` | all thirteen cells | `nurl.wasm.nwasm` | 15139.583 | 1.0005 |
| `ring_write` | native, default flags: NURL / C / Rust | `nurl.native` | 12128.429 | 1.0006 |
| `ring_write` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 11437.223 | 1.0002 |
| `ring_write` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 12130.548 | 1.0004 |
| `ring_write` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 14957.560 | 1.0006 |
| `ring_write` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 13057.882 | 1.0010 |
| `ring_write` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 13057.882 | 1.1462 |
| `ring_write` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 13073.961 | 1.1441 |
| `ring_write` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 13070.487 | 1.1450 |
| `ring_write` | all thirteen cells | `rust.native.march-native` | 11437.223 | 1.0002 |
| `histogram_bins` | native, default flags: NURL / C / Rust | `c.native` | 11192.649 | 1.0117 |
| `histogram_bins` | native, -march=native: NURL / C / Rust | `c.native.march-native` | 11189.429 | 1.0006 |
| `histogram_bins` | native, NURL CPU dispatch off vs C / Rust default flags | `c.native` | 11192.649 | 1.0121 |
| `histogram_bins` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 13541.004 | 1.0582 |
| `histogram_bins` | wasm on nwasm: NURL / C / Rust module | `rust.wasm.nwasm` | 11203.030 | 1.0394 |
| `histogram_bins` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 11644.396 | 1.2701 |
| `histogram_bins` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 12133.385 | 1.1160 |
| `histogram_bins` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 11203.030 | 1.2791 |
| `histogram_bins` | all thirteen cells | `c.native.march-native` | 11189.429 | 1.0003 |
| `prefix_scan` | native, default flags: NURL / C / Rust | `c.native` | 4542.236 | 1.0048 |
| `prefix_scan` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 4490.889 | 1.0060 |
| `prefix_scan` | native, NURL CPU dispatch off vs C / Rust default flags | `c.native` | 4542.236 | 1.0048 |
| `prefix_scan` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 1288.389 | 1.0119 |
| `prefix_scan` | wasm on nwasm: NURL / C / Rust module | `rust.wasm.nwasm` | 1184.171 | 1.0119 |
| `prefix_scan` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 1198.313 | 1.0752 |
| `prefix_scan` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 1258.632 | 1.1588 |
| `prefix_scan` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 1184.171 | 1.1010 |
| `prefix_scan` | all thirteen cells | `rust.wasm.nwasm` | 1184.171 | 1.0119 |
| `binary_search` | native, default flags: NURL / C / Rust | `nurl.native` | 4187.844 | 1.0011 |
| `binary_search` | native, -march=native: NURL / C / Rust | `c.native.march-native` | 4039.392 | 1.0115 |
| `binary_search` | native, NURL CPU dispatch off vs C / Rust default flags | `c.native` | 4192.599 | 1.0011 |
| `binary_search` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 11860.073 | 1.0516 |
| `binary_search` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 10290.999 | 1.0620 |
| `binary_search` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 10290.999 | 1.1525 |
| `binary_search` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 10955.314 | 1.1861 |
| `binary_search` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 10928.974 | 1.1412 |
| `binary_search` | all thirteen cells | `c.native.march-native` | 4039.392 | 1.0115 |
| `sort_window` | native, default flags: NURL / C / Rust | `rust.native` | 5690.552 | 1.0224 |
| `sort_window` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 5681.583 | 1.0274 |
| `sort_window` | native, NURL CPU dispatch off vs C / Rust default flags | `rust.native` | 5690.552 | 1.0054 |
| `sort_window` | wasm on wasmtime: NURL / C / Rust module | `rust.wasm.wasmtime` | 5550.594 | 1.0205 |
| `sort_window` | wasm on nwasm: NURL / C / Rust module | `rust.wasm.nwasm` | 5331.692 | 1.0015 |
| `sort_window` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 5872.853 | 1.0860 |
| `sort_window` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 5339.483 | 1.0608 |
| `sort_window` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 5331.692 | 1.0411 |
| `sort_window` | all thirteen cells | `rust.wasm.nwasm` | 5331.692 | 1.0015 |
| `bloom_filter` | native, default flags: NURL / C / Rust | `nurl.native` | 3862.593 | 1.0124 |
| `bloom_filter` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 3812.738 | 1.1343 |
| `bloom_filter` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 3885.078 | 1.0065 |
| `bloom_filter` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 3534.195 | 1.0199 |
| `bloom_filter` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 2973.347 | 1.0032 |
| `bloom_filter` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 2973.347 | 1.3003 |
| `bloom_filter` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 3178.548 | 1.1119 |
| `bloom_filter` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 2982.986 | 1.2083 |
| `bloom_filter` | all thirteen cells | `nurl.wasm.nwasm` | 2973.347 | 1.0032 |
| `hash_join` | native, default flags: NURL / C / Rust | `nurl.native` | 5173.380 | 1.1742 |
| `hash_join` | native, -march=native: NURL / C / Rust | `c.native.march-native` | 5794.440 | 1.0120 |
| `hash_join` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 5183.665 | 1.1719 |
| `hash_join` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 7793.524 | 1.2228 |
| `hash_join` | wasm on nwasm: NURL / C / Rust module | `rust.wasm.nwasm` | 8242.338 | 1.0087 |
| `hash_join` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 8313.679 | 1.1463 |
| `hash_join` | C module: wasmtime / nwasm | `c.wasm.wasmtime` | 7793.524 | 1.0786 |
| `hash_join` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 8242.338 | 1.1712 |
| `hash_join` | all thirteen cells | `nurl.native` | 5173.380 | 1.0020 |
| `sieve` | native, default flags: NURL / C / Rust | `nurl.native` | 9646.792 | 1.0010 |
| `sieve` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 9014.074 | 1.0045 |
| `sieve` | native, NURL CPU dispatch off vs C / Rust default flags | `rust.native` | 9656.492 | 1.0100 |
| `sieve` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 9913.281 | 1.0187 |
| `sieve` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 10095.744 | 1.0175 |
| `sieve` | NURL module: wasmtime / nwasm | `nurl.wasm.wasmtime` | 9913.281 | 1.0184 |
| `sieve` | C module: wasmtime / nwasm | `c.wasm.wasmtime` | 10232.361 | 1.0039 |
| `sieve` | Rust module: wasmtime / nwasm | `rust.wasm.wasmtime` | 10099.039 | 1.0313 |
| `sieve` | all thirteen cells | `nurl.native.march-native` | 9014.074 | 1.0045 |
| `fib` | native, default flags: NURL / C / Rust | `c.native` | 5270.070 | 1.1589 |
| `fib` | native, -march=native: NURL / C / Rust | `c.native.march-native` | 5266.577 | 1.1599 |
| `fib` | native, NURL CPU dispatch off vs C / Rust default flags | `c.native` | 5270.070 | 1.1589 |
| `fib` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 8013.290 | 1.0053 |
| `fib` | wasm on nwasm: NURL / C / Rust module | `rust.wasm.nwasm` | 5777.812 | 1.0449 |
| `fib` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 6158.966 | 1.3550 |
| `fib` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 6037.361 | 1.3273 |
| `fib` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 5777.812 | 1.3943 |
| `fib` | all thirteen cells | `c.native.march-native` | 5266.577 | 1.0007 |
| `collatz` | native, default flags: NURL / C / Rust | `rust.native` | 4842.822 | 1.0035 |
| `collatz` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 4830.507 | 1.0001 |
| `collatz` | native, NURL CPU dispatch off vs C / Rust default flags | `rust.native` | 4842.822 | 1.0035 |
| `collatz` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 7957.459 | 1.0005 |
| `collatz` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 7931.135 | 1.0001 |
| `collatz` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 7931.135 | 1.0033 |
| `collatz` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 7937.376 | 1.0033 |
| `collatz` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 7931.708 | 1.0037 |
| `collatz` | all thirteen cells | `rust.native.march-native` | 4830.507 | 1.0001 |
| `matmul` | native, default flags: NURL / C / Rust | `nurl.native` | 10075.323 | 1.0020 |
| `matmul` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 10813.661 | 1.0004 |
| `matmul` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 10073.337 | 1.0022 |
| `matmul` | wasm on wasmtime: NURL / C / Rust module | `rust.wasm.wasmtime` | 7073.939 | 1.0111 |
| `matmul` | wasm on nwasm: NURL / C / Rust module | `rust.wasm.nwasm` | 5521.340 | 1.0386 |
| `matmul` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 7625.691 | 1.1492 |
| `matmul` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 5734.484 | 1.2473 |
| `matmul` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 5521.340 | 1.2812 |
| `matmul` | all thirteen cells | `rust.wasm.nwasm` | 5521.340 | 1.0386 |
| `json_parse` | native, default flags: NURL / C / Rust | `nurl.native` | 674.564 | 2.5995 |
| `json_parse` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 683.655 | 2.5451 |
| `json_parse` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 668.945 | 2.6213 |
| `json_parse` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 877.384 | 2.1987 |
| `json_parse` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 840.006 | 2.1271 |
| `json_parse` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 1918.479 | 1.0056 |
| `json_parse` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 840.006 | 1.0445 |
| `json_parse` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 1786.819 | 1.0821 |
| `json_parse` | all thirteen cells | `nurl.native.dispatch-off` | 668.945 | 1.0084 |
| `nbody` | native, default flags: NURL / C / Rust | `rust.native` | 6891.460 | 1.0643 |
| `nbody` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 7376.926 | 1.0021 |
| `nbody` | native, NURL CPU dispatch off vs C / Rust default flags | `rust.native` | 6891.460 | 1.0522 |
| `nbody` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 7007.856 | 1.0003 |
| `nbody` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 7143.495 | 1.0150 |
| `nbody` | NURL module: wasmtime / nwasm | `nurl.wasm.wasmtime` | 7010.277 | 1.0190 |
| `nbody` | C module: wasmtime / nwasm | `c.wasm.wasmtime` | 7007.856 | 1.0347 |
| `nbody` | Rust module: wasmtime / nwasm | `rust.wasm.wasmtime` | 7076.122 | 1.0547 |
| `nbody` | all thirteen cells | `rust.native` | 6891.460 | 1.0169 |
| `safe_record_array` | native, default flags: NURL / C / Rust | `c.native` | 13619.085 | 1.0479 |
| `safe_record_array` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 13165.218 | 1.0247 |
| `safe_record_array` | native, NURL CPU dispatch off vs C / Rust default flags | `c.native` | 13619.085 | 1.0459 |
| `safe_record_array` | wasm on wasmtime: NURL / C / Rust module | `rust.wasm.wasmtime` | 16964.629 | 1.0107 |
| `safe_record_array` | wasm on nwasm: NURL / C / Rust module | `rust.wasm.nwasm` | 18088.082 | 1.0093 |
| `safe_record_array` | NURL module: wasmtime / nwasm | `nurl.wasm.wasmtime` | 18638.313 | 1.0190 |
| `safe_record_array` | C module: wasmtime / nwasm | `c.wasm.wasmtime` | 17145.519 | 1.0648 |
| `safe_record_array` | Rust module: wasmtime / nwasm | `rust.wasm.wasmtime` | 16964.629 | 1.0662 |
| `safe_record_array` | all thirteen cells | `nurl.native.march-native` | 13165.218 | 1.0247 |
| `payload_state_machine` | native, default flags: NURL / C / Rust | `c.native` | 18349.375 | 1.0035 |
| `payload_state_machine` | native, -march=native: NURL / C / Rust | `c.native.march-native` | 18179.866 | 1.0119 |
| `payload_state_machine` | native, NURL CPU dispatch off vs C / Rust default flags | `c.native` | 18349.375 | 1.0035 |
| `payload_state_machine` | wasm on wasmtime: NURL / C / Rust module | `rust.wasm.wasmtime` | 26324.390 | 1.0122 |
| `payload_state_machine` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 26100.861 | 1.0138 |
| `payload_state_machine` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 45428.218 | 1.0398 |
| `payload_state_machine` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 26100.861 | 1.0208 |
| `payload_state_machine` | Rust module: wasmtime / nwasm | `rust.wasm.wasmtime` | 26324.390 | 1.0052 |
| `payload_state_machine` | all thirteen cells | `c.native.march-native` | 18179.866 | 1.0093 |
| `captured_closure_queue` | native, default flags: NURL / C / Rust | `nurl.native` | 22015.133 | 1.0338 |
| `captured_closure_queue` | native, -march=native: NURL / C / Rust | `c.native.march-native` | 21014.554 | 1.0662 |
| `captured_closure_queue` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 21793.523 | 1.0443 |
| `captured_closure_queue` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 32684.528 | 1.0654 |
| `captured_closure_queue` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 35056.236 | 1.0448 |
| `captured_closure_queue` | NURL module: wasmtime / nwasm | `nurl.wasm.wasmtime` | 32684.528 | 1.1207 |
| `captured_closure_queue` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 35056.236 | 1.0076 |
| `captured_closure_queue` | Rust module: wasmtime / nwasm | `rust.wasm.wasmtime` | 34822.402 | 1.0801 |
| `captured_closure_queue` | all thirteen cells | `c.native.march-native` | 21014.554 | 1.0371 |
| `dynamic_method_mix` | native, default flags: NURL / C / Rust | `nurl.native` | 34149.960 | 1.0556 |
| `dynamic_method_mix` | native, -march=native: NURL / C / Rust | `c.native.march-native` | 33967.828 | 1.0202 |
| `dynamic_method_mix` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 34202.557 | 1.0540 |
| `dynamic_method_mix` | wasm on wasmtime: NURL / C / Rust module | `rust.wasm.wasmtime` | 57982.897 | 1.0018 |
| `dynamic_method_mix` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 69711.951 | 1.0774 |
| `dynamic_method_mix` | NURL module: wasmtime / nwasm | `nurl.wasm.wasmtime` | 63655.493 | 1.1861 |
| `dynamic_method_mix` | C module: wasmtime / nwasm | `c.wasm.wasmtime` | 58086.237 | 1.2001 |
| `dynamic_method_mix` | Rust module: wasmtime / nwasm | `rust.wasm.wasmtime` | 57982.897 | 1.2954 |
| `dynamic_method_mix` | all thirteen cells | `c.native.march-native` | 33967.828 | 1.0054 |
| `csv_table_pipeline` | native, default flags: NURL / C / Rust | `nurl.native` | 14876.096 | 1.0622 |
| `csv_table_pipeline` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 14960.988 | 1.0306 |
| `csv_table_pipeline` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 14886.685 | 1.0615 |
| `csv_table_pipeline` | wasm on wasmtime: NURL / C / Rust module | `rust.wasm.wasmtime` | 24077.445 | 1.1841 |
| `csv_table_pipeline` | wasm on nwasm: NURL / C / Rust module | `rust.wasm.nwasm` | 23798.042 | 1.1638 |
| `csv_table_pipeline` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 30383.836 | 1.0415 |
| `csv_table_pipeline` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 27695.839 | 1.0294 |
| `csv_table_pipeline` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 23798.042 | 1.0117 |
| `csv_table_pipeline` | all thirteen cells | `nurl.native` | 14876.096 | 1.0007 |
| `chacha20` | native, default flags: NURL / C / Rust | `nurl.native` | 961.795 | 9.6697 |
| `chacha20` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 961.699 | 7.8326 |
| `chacha20` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 3244.961 | 2.8661 |
| `chacha20` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 9274.213 | 1.1548 |
| `chacha20` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 9232.779 | 1.2405 |
| `chacha20` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 9232.779 | 1.0045 |
| `chacha20` | C module: wasmtime / nwasm | `c.wasm.wasmtime` | 10778.820 | 1.0625 |
| `chacha20` | Rust module: wasmtime / nwasm | `rust.wasm.wasmtime` | 10709.940 | 1.0937 |
| `chacha20` | all thirteen cells | `nurl.native.march-native` | 961.699 | 1.0001 |
| `poly1305` | native, default flags: NURL / C / Rust | `nurl.native` | 3119.392 | 1.8248 |
| `poly1305` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 2769.433 | 2.0361 |
| `poly1305` | native, NURL CPU dispatch off vs C / Rust default flags | `rust.native` | 5692.370 | 1.0045 |
| `poly1305` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 28531.524 | 1.0149 |
| `poly1305` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 14997.786 | 1.0324 |
| `poly1305` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 16905.025 | 1.7129 |
| `poly1305` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 14997.786 | 1.9024 |
| `poly1305` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 15483.964 | 2.2758 |
| `poly1305` | all thirteen cells | `nurl.native.march-native` | 2769.433 | 1.1264 |
| `blake2b` | native, default flags: NURL / C / Rust | `nurl.native` | 10558.979 | 1.5788 |
| `blake2b` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 10768.730 | 1.4601 |
| `blake2b` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 10556.459 | 1.5792 |
| `blake2b` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 11763.445 | 1.5867 |
| `blake2b` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 12965.983 | 1.5709 |
| `blake2b` | NURL module: wasmtime / nwasm | `nurl.wasm.wasmtime` | 11763.445 | 1.1022 |
| `blake2b` | C module: wasmtime / nwasm | `c.wasm.wasmtime` | 18664.571 | 1.0913 |
| `blake2b` | Rust module: wasmtime / nwasm | `rust.wasm.wasmtime` | 22846.763 | 1.0772 |
| `blake2b` | all thirteen cells | `nurl.native.dispatch-off` | 10556.459 | 1.0002 |
| `sha512` | native, default flags: NURL / C / Rust | `nurl.native` | 10351.140 | 1.0861 |
| `sha512` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 9127.822 | 1.0508 |
| `sha512` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 10351.780 | 1.0860 |
| `sha512` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 11969.180 | 1.0687 |
| `sha512` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 12291.837 | 1.1364 |
| `sha512` | NURL module: wasmtime / nwasm | `nurl.wasm.wasmtime` | 11969.180 | 1.0270 |
| `sha512` | C module: wasmtime / nwasm | `c.wasm.wasmtime` | 13088.141 | 1.0822 |
| `sha512` | Rust module: wasmtime / nwasm | `rust.wasm.wasmtime` | 12790.987 | 1.0921 |
| `sha512` | all thirteen cells | `rust.native.march-native` | 9127.822 | 1.0508 |
| `x25519` | native, default flags: NURL / C / Rust | `nurl.native` | 9040.591 | 1.6898 |
| `x25519` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 9139.131 | 1.6883 |
| `x25519` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 11852.380 | 1.2889 |
| `x25519` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 85161.003 | 1.3076 |
| `x25519` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 42762.074 | 1.0494 |
| `x25519` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 42762.074 | 1.9915 |
| `x25519` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 44873.603 | 2.4816 |
| `x25519` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 46320.610 | 2.7514 |
| `x25519` | all thirteen cells | `nurl.native` | 9040.591 | 1.0109 |

## Per benchmark

Wall and CPU in ms; `× fastest`: median wall ÷ the row's lowest median wall; peak
RSS: median over the timed runs; floor: median wall of the same cell built from the
empty program, measured in the same rounds.

### `lcg`

20M-step 64-bit LCG + xorshift. Part 12 (`amd-avx2-vaes-sha-adx`). Output: `-1226497962176115656`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 11195.661 | 11193.145 | 11221.393 | 1.0002 | 11194.513 | 1416 | 0.776 |
| `nurl.native.dispatch-off` | ok | 5 | 11194.230 | 11191.125 | 11195.511 | 1.0000 | 11193.115 | 1416 | 0.723 |
| `nurl.native.march-native` | ok | 5 | 11194.212 | 11192.836 | 11196.327 | 1.0000 | 11193.369 | 1416 | 0.780 |
| `c.native` | ok | 5 | 11193.740 | 11189.211 | 11212.453 | 1.0000 | 11193.074 | 1700 | 0.884 |
| `c.native.march-native` | ok | 5 | 11195.121 | 11190.512 | 11208.678 | 1.0001 | 11193.901 | 1792 | 0.865 |
| `rust.native` | ok | 5 | 11196.810 | 11192.455 | 11203.617 | 1.0003 | 11195.573 | 2100 | 1.035 |
| `rust.native.march-native` | ok | 5 | 11198.390 | 11192.817 | 11218.700 | 1.0004 | 11197.363 | 2168 | 1.080 |
| `nurl.wasm.wasmtime` | ok | 5 | 11225.591 | 11221.145 | 11238.021 | 1.0028 | 11251.488 | 40756 | 10.757 |
| `nurl.wasm.nwasm` | ok | 5 | 11199.572 | 11197.901 | 11220.911 | 1.0005 | 11198.335 | 4412 | 3.012 |
| `c.wasm.wasmtime` | ok | 5 | 11227.361 | 11218.586 | 11238.851 | 1.0030 | 11245.161 | 40520 | 6.836 |
| `c.wasm.nwasm` | ok | 5 | 11206.819 | 11200.128 | 11222.848 | 1.0012 | 11204.020 | 6332 | 2.403 |
| `rust.wasm.wasmtime` | ok | 5 | 11228.813 | 11228.480 | 11264.168 | 1.0031 | 11307.613 | 43704 | 31.629 |
| `rust.wasm.nwasm` | ok | 5 | 11203.411 | 11198.300 | 11220.775 | 1.0009 | 11202.448 | 7008 | 5.037 |

### `packet_classifier`

25M unpredictable branches. Part 15 (`intel-avx512ifma-vaes-sha-adx`). Output: `2462986371`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 19640.204 | 19630.373 | 19650.460 | 1.2973 | 19637.921 | 1388 | 0.660 |
| `nurl.native.dispatch-off` | ok | 5 | 19642.898 | 19620.045 | 19894.282 | 1.2975 | 19643.015 | 1388 | 0.654 |
| `nurl.native.march-native` | ok | 5 | 21551.462 | 21532.229 | 21553.419 | 1.4235 | 21551.415 | 1416 | 0.691 |
| `c.native` | ok | 5 | 21590.758 | 21575.663 | 21596.752 | 1.4261 | 21590.764 | 1832 | 0.724 |
| `c.native.march-native` | ok | 5 | 21578.486 | 21538.867 | 21592.509 | 1.4253 | 21578.322 | 1708 | 0.711 |
| `rust.native` | ok | 5 | 21231.714 | 21152.189 | 21329.623 | 1.4024 | 21231.511 | 2156 | 0.775 |
| `rust.native.march-native` | ok | 5 | 21523.448 | 21497.280 | 21535.013 | 1.4217 | 21523.032 | 2136 | 0.904 |
| `nurl.wasm.wasmtime` | ok | 5 | 15296.422 | 15278.035 | 15299.463 | 1.0104 | 15319.775 | 43212 | 9.976 |
| `nurl.wasm.nwasm` | ok | 5 | 15139.583 | 15130.010 | 15152.521 | 1.0000 | 15139.690 | 4348 | 2.667 |
| `c.wasm.wasmtime` | ok | 5 | 15296.308 | 15286.253 | 15343.522 | 1.0104 | 15309.728 | 42492 | 6.828 |
| `c.wasm.nwasm` | ok | 5 | 15147.615 | 15137.197 | 15151.651 | 1.0005 | 15147.372 | 6288 | 1.667 |
| `rust.wasm.wasmtime` | ok | 5 | 15967.262 | 15948.462 | 15977.090 | 1.0547 | 16043.577 | 43672 | 31.553 |
| `rust.wasm.nwasm` | ok | 5 | 15150.435 | 15135.458 | 15153.975 | 1.0007 | 15147.853 | 6880 | 3.352 |

### `ring_write`

20M ring-buffer stores. Part 19 (`amd-avx2-vaes-sha-adx`). Output: `5626421774843711691`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 12128.429 | 12124.338 | 12142.901 | 1.0604 | 12127.783 | 1416 | 0.728 |
| `nurl.native.dispatch-off` | ok | 5 | 12130.548 | 12124.450 | 12159.154 | 1.0606 | 12129.714 | 1388 | 0.738 |
| `nurl.native.march-native` | ok | 5 | 11439.116 | 11424.732 | 11450.136 | 1.0002 | 11435.817 | 1388 | 0.719 |
| `c.native` | ok | 5 | 12140.966 | 12128.455 | 12176.525 | 1.0615 | 12140.258 | 1796 | 0.800 |
| `c.native.march-native` | ok | 5 | 11443.871 | 11423.148 | 11445.394 | 1.0006 | 11443.099 | 1804 | 0.772 |
| `rust.native` | ok | 5 | 12135.777 | 12132.147 | 12180.861 | 1.0611 | 12133.472 | 2164 | 0.993 |
| `rust.native.march-native` | ok | 5 | 11437.223 | 11428.119 | 11442.098 | 1.0000 | 11436.240 | 2132 | 0.993 |
| `nurl.wasm.wasmtime` | ok | 5 | 14967.212 | 14958.493 | 14977.899 | 1.3086 | 14992.980 | 44256 | 12.844 |
| `nurl.wasm.nwasm` | ok | 5 | 13057.882 | 13057.107 | 13081.316 | 1.1417 | 13057.307 | 4392 | 2.709 |
| `c.wasm.wasmtime` | ok | 5 | 14957.560 | 14945.176 | 14985.459 | 1.3078 | 14975.631 | 40376 | 6.313 |
| `c.wasm.nwasm` | ok | 5 | 13073.961 | 13063.085 | 13078.746 | 1.1431 | 13072.936 | 6316 | 2.117 |
| `rust.wasm.wasmtime` | ok | 5 | 14966.338 | 14964.640 | 15002.046 | 1.3086 | 15042.434 | 40344 | 35.677 |
| `rust.wasm.nwasm` | ok | 5 | 13070.487 | 13062.524 | 13083.766 | 1.1428 | 13069.572 | 6888 | 4.096 |

### `histogram_bins`

20M binned increments. Part 10 (`amd-avx2-vaes-sha-adx`). Output: `7370756466`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 11323.438 | 11323.250 | 11338.955 | 1.0120 | 11322.457 | 1412 | 0.742 |
| `nurl.native.dispatch-off` | ok | 5 | 11328.550 | 11325.799 | 11332.211 | 1.0124 | 11327.744 | 1416 | 0.700 |
| `nurl.native.march-native` | ok | 5 | 11196.280 | 11189.290 | 11197.959 | 1.0006 | 11195.425 | 1416 | 0.737 |
| `c.native` | ok | 5 | 11192.649 | 11190.191 | 11198.372 | 1.0003 | 11191.625 | 1700 | 0.823 |
| `c.native.march-native` | ok | 5 | 11189.429 | 11188.152 | 11194.948 | 1.0000 | 11188.667 | 1792 | 0.882 |
| `rust.native` | ok | 5 | 11819.245 | 11810.470 | 11821.546 | 1.0563 | 11818.392 | 2124 | 1.148 |
| `rust.native.march-native` | ok | 5 | 11584.544 | 11574.535 | 11586.930 | 1.0353 | 11583.564 | 2056 | 1.053 |
| `nurl.wasm.wasmtime` | ok | 5 | 14789.517 | 14782.947 | 14800.796 | 1.3217 | 14814.984 | 40700 | 10.714 |
| `nurl.wasm.nwasm` | ok | 5 | 11644.396 | 11637.395 | 11702.726 | 1.0407 | 11643.179 | 4428 | 3.897 |
| `c.wasm.wasmtime` | ok | 5 | 13541.004 | 13537.452 | 13547.587 | 1.2102 | 13556.902 | 40420 | 5.386 |
| `c.wasm.nwasm` | ok | 5 | 12133.385 | 12129.387 | 12138.243 | 1.0844 | 12132.320 | 6256 | 2.327 |
| `rust.wasm.wasmtime` | ok | 5 | 14329.281 | 14311.252 | 14343.467 | 1.2806 | 14405.952 | 40604 | 33.939 |
| `rust.wasm.nwasm` | ok | 5 | 11203.030 | 11197.257 | 11206.981 | 1.0012 | 11202.287 | 6952 | 4.122 |

### `prefix_scan`

1M 16-wide prefix scans. Part 18 (`amd-avx512ifma-vaes-sha-adx`). Output: `3281681685`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 4581.013 | 4486.575 | 4634.234 | 3.8685 | 4580.486 | 1416 | 0.590 |
| `nurl.native.dispatch-off` | ok | 5 | 4592.100 | 4569.591 | 4617.057 | 3.8779 | 4591.770 | 1416 | 0.582 |
| `nurl.native.march-native` | ok | 5 | 4490.889 | 4400.633 | 4520.390 | 3.7924 | 4490.382 | 1416 | 0.587 |
| `c.native` | ok | 5 | 4542.236 | 4487.356 | 4697.775 | 3.8358 | 4541.728 | 1824 | 0.689 |
| `c.native.march-native` | ok | 5 | 4546.886 | 4375.787 | 4573.184 | 3.8397 | 4546.539 | 1688 | 0.721 |
| `rust.native` | ok | 5 | 4563.895 | 4452.032 | 4595.382 | 3.8541 | 4563.535 | 1932 | 0.928 |
| `rust.native.march-native` | ok | 5 | 4517.681 | 4493.949 | 4598.628 | 3.8151 | 4517.220 | 2168 | 0.938 |
| `nurl.wasm.wasmtime` | ok | 5 | 1288.389 | 1267.619 | 1302.235 | 1.0880 | 1306.022 | 43400 | 8.888 |
| `nurl.wasm.nwasm` | ok | 5 | 1198.313 | 1175.292 | 1224.488 | 1.0119 | 1198.161 | 4408 | 2.145 |
| `c.wasm.wasmtime` | ok | 5 | 1458.546 | 1411.285 | 1487.509 | 1.2317 | 1469.546 | 40632 | 4.663 |
| `c.wasm.nwasm` | ok | 5 | 1258.632 | 1243.949 | 1289.876 | 1.0629 | 1258.416 | 6336 | 1.467 |
| `rust.wasm.wasmtime` | ok | 5 | 1303.724 | 1282.939 | 1312.981 | 1.1010 | 1350.342 | 42968 | 22.701 |
| `rust.wasm.nwasm` | ok | 5 | 1184.171 | 1167.651 | 1236.774 | 1.0000 | 1183.971 | 6960 | 2.896 |

### `binary_search`

5M lower-bound searches. Part 0 (`amd-avx512ifma-vaes-sha-adx`). Output: `2207568789`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 4187.844 | 4133.858 | 4204.617 | 1.0368 | 4187.482 | 1416 | 0.583 |
| `nurl.native.dispatch-off` | ok | 5 | 4197.116 | 4034.283 | 4249.745 | 1.0390 | 4196.574 | 1416 | 0.596 |
| `nurl.native.march-native` | ok | 5 | 4086.025 | 4029.050 | 4111.828 | 1.0115 | 4085.505 | 1416 | 0.623 |
| `c.native` | ok | 5 | 4192.599 | 4080.542 | 4280.031 | 1.0379 | 4192.313 | 1688 | 0.648 |
| `c.native.march-native` | ok | 5 | 4039.392 | 4009.337 | 4124.896 | 1.0000 | 4038.669 | 1708 | 0.624 |
| `rust.native` | ok | 5 | 4424.171 | 4388.806 | 4507.888 | 1.0953 | 4423.861 | 2040 | 0.876 |
| `rust.native.march-native` | ok | 5 | 4290.592 | 4237.449 | 4330.057 | 1.0622 | 4290.102 | 2032 | 0.843 |
| `nurl.wasm.wasmtime` | ok | 5 | 11860.073 | 11751.717 | 12108.869 | 2.9361 | 11875.833 | 40672 | 8.013 |
| `nurl.wasm.nwasm` | ok | 5 | 10290.999 | 10116.614 | 10350.586 | 2.5477 | 10290.102 | 4420 | 1.965 |
| `c.wasm.wasmtime` | ok | 5 | 12994.226 | 12892.616 | 13126.277 | 3.2169 | 13003.254 | 40516 | 4.660 |
| `c.wasm.nwasm` | ok | 5 | 10955.314 | 10861.698 | 11079.367 | 2.7121 | 10954.516 | 6256 | 1.531 |
| `rust.wasm.wasmtime` | ok | 5 | 12471.752 | 12436.779 | 12680.712 | 3.0875 | 12516.036 | 40808 | 20.901 |
| `rust.wasm.nwasm` | ok | 5 | 10928.974 | 10743.609 | 11063.218 | 2.7056 | 10928.293 | 7000 | 2.841 |

### `sort_window`

2M 8-element bubble sorts. Part 23 (`amd-avx512ifma-vaes-sha-adx`). Output: `5465279453`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 5818.217 | 5755.572 | 5921.978 | 1.0913 | 5817.937 | 1416 | 0.549 |
| `nurl.native.dispatch-off` | ok | 5 | 5721.131 | 5698.060 | 5866.579 | 1.0730 | 5720.643 | 1416 | 0.565 |
| `nurl.native.march-native` | ok | 5 | 5837.487 | 5723.524 | 5956.928 | 1.0949 | 5837.274 | 1416 | 0.645 |
| `c.native` | ok | 5 | 11946.389 | 11783.989 | 12298.545 | 2.2406 | 11945.864 | 1700 | 0.651 |
| `c.native.march-native` | ok | 5 | 13129.055 | 13082.980 | 13443.720 | 2.4625 | 13128.458 | 1816 | 0.679 |
| `rust.native` | ok | 5 | 5690.552 | 5654.994 | 5775.655 | 1.0673 | 5690.104 | 2240 | 0.835 |
| `rust.native.march-native` | ok | 5 | 5681.583 | 5535.364 | 5767.571 | 1.0656 | 5681.267 | 2040 | 0.871 |
| `nurl.wasm.wasmtime` | ok | 5 | 6377.808 | 6197.819 | 6419.257 | 1.1962 | 6388.692 | 40828 | 8.087 |
| `nurl.wasm.nwasm` | ok | 5 | 5872.853 | 5782.081 | 5905.146 | 1.1015 | 5872.466 | 4400 | 1.908 |
| `c.wasm.wasmtime` | ok | 5 | 5664.384 | 5629.122 | 5818.780 | 1.0624 | 5674.433 | 43864 | 5.232 |
| `c.wasm.nwasm` | ok | 5 | 5339.483 | 5286.905 | 5441.179 | 1.0015 | 5339.119 | 6312 | 1.486 |
| `rust.wasm.wasmtime` | ok | 5 | 5550.594 | 5452.899 | 5724.283 | 1.0411 | 5591.793 | 43676 | 21.506 |
| `rust.wasm.nwasm` | ok | 5 | 5331.692 | 5295.274 | 5463.995 | 1.0000 | 5331.400 | 7004 | 2.821 |

### `bloom_filter`

4M Bloom-filter queries. Part 2 (`intel-avx512ifma-vaes-sha-adx`). Output: `705779661`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 3862.593 | 3852.268 | 3878.048 | 1.2991 | 3862.156 | 1416 | 0.637 |
| `nurl.native.dispatch-off` | ok | 5 | 3885.078 | 3854.436 | 3902.712 | 1.3066 | 3884.752 | 1416 | 0.641 |
| `nurl.native.march-native` | ok | 5 | 4572.417 | 4560.519 | 4600.015 | 1.5378 | 4572.027 | 1388 | 0.643 |
| `c.native` | ok | 5 | 3910.438 | 3895.950 | 3922.402 | 1.3152 | 3910.159 | 1808 | 0.690 |
| `c.native.march-native` | ok | 5 | 4324.698 | 4316.085 | 4342.649 | 1.4545 | 4324.315 | 1804 | 0.645 |
| `rust.native` | ok | 5 | 3918.280 | 3898.361 | 3934.359 | 1.3178 | 3917.842 | 2000 | 0.785 |
| `rust.native.march-native` | ok | 5 | 3812.738 | 3802.645 | 3834.258 | 1.2823 | 3812.543 | 2164 | 0.827 |
| `nurl.wasm.wasmtime` | ok | 5 | 3866.304 | 3858.572 | 3891.921 | 1.3003 | 3893.114 | 44208 | 10.905 |
| `nurl.wasm.nwasm` | ok | 5 | 2973.347 | 2958.781 | 3014.422 | 1.0000 | 2973.008 | 4436 | 2.189 |
| `c.wasm.wasmtime` | ok | 5 | 3534.195 | 3532.356 | 3573.667 | 1.1886 | 3549.845 | 40360 | 6.125 |
| `c.wasm.nwasm` | ok | 5 | 3178.548 | 3161.643 | 3195.305 | 1.0690 | 3178.254 | 6328 | 1.749 |
| `rust.wasm.wasmtime` | ok | 5 | 3604.370 | 3595.949 | 3616.289 | 1.2122 | 3675.582 | 40556 | 30.845 |
| `rust.wasm.nwasm` | ok | 5 | 2982.986 | 2970.600 | 3005.835 | 1.0032 | 2982.654 | 6996 | 3.933 |

### `hash_join`

5M hash-table probes. Part 9 (`intel-avx512ifma-vaes-sha-adx`). Output: `0`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 5173.380 | 5163.779 | 5186.161 | 1.0000 | 5172.853 | 1424 | 0.697 |
| `nurl.native.dispatch-off` | ok | 5 | 5183.665 | 5170.571 | 5186.441 | 1.0020 | 5182.635 | 1420 | 0.688 |
| `nurl.native.march-native` | ok | 5 | 5863.848 | 5845.628 | 5890.661 | 1.1335 | 5863.342 | 1420 | 0.692 |
| `c.native` | ok | 5 | 6074.529 | 6070.475 | 6101.446 | 1.1742 | 6073.884 | 1820 | 0.710 |
| `c.native.march-native` | ok | 5 | 5794.440 | 5793.066 | 5799.653 | 1.1200 | 5793.837 | 1820 | 0.721 |
| `rust.native` | ok | 5 | 6107.790 | 6092.436 | 6124.823 | 1.1806 | 6107.322 | 2172 | 0.848 |
| `rust.native.march-native` | ok | 5 | 5865.557 | 5846.496 | 5895.634 | 1.1338 | 5864.763 | 2196 | 0.828 |
| `nurl.wasm.wasmtime` | ok | 5 | 9530.055 | 9512.216 | 9560.961 | 1.8421 | 9553.850 | 44688 | 7.410 |
| `nurl.wasm.nwasm` | ok | 5 | 8313.679 | 8307.574 | 8335.190 | 1.6070 | 8313.247 | 4624 | 1.779 |
| `c.wasm.wasmtime` | ok | 5 | 7793.524 | 7792.148 | 7810.601 | 1.5065 | 7808.757 | 44516 | 4.298 |
| `c.wasm.nwasm` | ok | 5 | 8406.289 | 8401.098 | 8415.495 | 1.6249 | 8405.707 | 6420 | 1.349 |
| `rust.wasm.wasmtime` | ok | 5 | 9653.579 | 9628.058 | 9693.374 | 1.8660 | 9706.097 | 43980 | 23.169 |
| `rust.wasm.nwasm` | ok | 5 | 8242.338 | 8233.657 | 8249.245 | 1.5932 | 8241.774 | 6984 | 2.633 |

### `sieve`

Sieve of Eratosthenes to 10M. Part 22 (`intel-avx512ifma-vaes-sha-adx`). Output: `199373700`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 9646.792 | 9632.248 | 9753.155 | 1.0702 | 9645.810 | 11272 | 0.687 |
| `nurl.native.dispatch-off` | ok | 5 | 9752.967 | 9635.612 | 9763.148 | 1.0820 | 9752.308 | 11272 | 0.679 |
| `nurl.native.march-native` | ok | 5 | 9014.074 | 9000.575 | 9128.385 | 1.0000 | 9013.237 | 11272 | 0.689 |
| `c.native` | ok | 5 | 9876.670 | 9760.463 | 9890.052 | 1.0957 | 9875.898 | 11532 | 0.722 |
| `c.native.march-native` | ok | 5 | 9054.350 | 9039.459 | 9157.486 | 1.0045 | 9053.456 | 11524 | 0.716 |
| `rust.native` | ok | 5 | 9656.492 | 9637.035 | 9749.516 | 1.0713 | 9655.652 | 11832 | 0.821 |
| `rust.native.march-native` | ok | 5 | 9122.991 | 9000.455 | 9126.928 | 1.0121 | 9122.530 | 11856 | 0.809 |
| `nurl.wasm.wasmtime` | ok | 5 | 9913.281 | 9904.139 | 10024.130 | 1.0998 | 9932.011 | 54016 | 6.644 |
| `nurl.wasm.nwasm` | ok | 5 | 10095.744 | 10081.429 | 10214.439 | 1.1200 | 10094.790 | 14208 | 1.802 |
| `c.wasm.wasmtime` | ok | 5 | 10232.361 | 10224.609 | 10337.533 | 1.1352 | 10245.807 | 53540 | 4.627 |
| `c.wasm.nwasm` | ok | 5 | 10272.129 | 10269.183 | 10389.465 | 1.1396 | 10271.545 | 16176 | 1.355 |
| `rust.wasm.wasmtime` | ok | 5 | 10099.039 | 10090.037 | 10210.057 | 1.1204 | 10149.565 | 53588 | 22.714 |
| `rust.wasm.nwasm` | ok | 5 | 10414.897 | 10320.457 | 10421.825 | 1.1554 | 10413.420 | 16668 | 2.349 |

### `fib`

Recursive fib(35). Part 8 (`intel-avx512ifma-vaes-sha-adx`). Output: `2768239500`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 6507.205 | 6419.885 | 6521.451 | 1.2356 | 6506.940 | 1412 | 0.569 |
| `nurl.native.dispatch-off` | ok | 5 | 6451.609 | 6423.741 | 6786.488 | 1.2250 | 6451.378 | 1412 | 0.500 |
| `nurl.native.march-native` | ok | 5 | 6713.182 | 6429.154 | 6978.624 | 1.2747 | 6712.818 | 1416 | 0.554 |
| `c.native` | ok | 5 | 5270.070 | 5265.634 | 5608.026 | 1.0007 | 5269.820 | 1836 | 0.550 |
| `c.native.march-native` | ok | 5 | 5266.577 | 5265.036 | 5292.890 | 1.0000 | 5266.383 | 1800 | 0.537 |
| `rust.native` | ok | 5 | 6107.469 | 6105.240 | 6110.584 | 1.1597 | 6107.209 | 2040 | 0.667 |
| `rust.native.march-native` | ok | 5 | 6108.700 | 6106.517 | 6112.130 | 1.1599 | 6108.394 | 2160 | 0.708 |
| `nurl.wasm.wasmtime` | ok | 5 | 8345.229 | 8134.027 | 8511.453 | 1.5846 | 8361.688 | 40880 | 9.006 |
| `nurl.wasm.nwasm` | ok | 5 | 6158.966 | 6038.918 | 6400.811 | 1.1694 | 6158.602 | 4344 | 1.771 |
| `c.wasm.wasmtime` | ok | 5 | 8013.290 | 8007.136 | 8424.143 | 1.5215 | 8023.789 | 42860 | 5.005 |
| `c.wasm.nwasm` | ok | 5 | 6037.361 | 6020.381 | 6060.867 | 1.1464 | 6037.042 | 6324 | 1.382 |
| `rust.wasm.wasmtime` | ok | 5 | 8055.787 | 8054.376 | 8389.788 | 1.5296 | 8105.280 | 42428 | 23.557 |
| `rust.wasm.nwasm` | ok | 5 | 5777.812 | 5775.988 | 5789.053 | 1.0971 | 5777.532 | 6948 | 2.455 |

### `collatz`

Longest Collatz chain below 100k. Part 5 (`amd-avx2-vaes-sha-adx`). Output: `704`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 4859.883 | 4858.785 | 4862.956 | 1.0061 | 4859.506 | 1416 | 0.708 |
| `nurl.native.dispatch-off` | ok | 5 | 4866.924 | 4861.779 | 4875.472 | 1.0075 | 4865.584 | 1416 | 0.705 |
| `nurl.native.march-native` | ok | 5 | 4834.403 | 4832.385 | 4838.263 | 1.0008 | 4834.016 | 1412 | 0.700 |
| `c.native` | ok | 5 | 4859.839 | 4858.995 | 4860.872 | 1.0061 | 4859.425 | 1808 | 0.763 |
| `c.native.march-native` | ok | 5 | 4830.864 | 4828.780 | 4847.069 | 1.0001 | 4830.515 | 1700 | 0.800 |
| `rust.native` | ok | 5 | 4842.822 | 4842.232 | 4844.805 | 1.0025 | 4842.301 | 2168 | 0.969 |
| `rust.native.march-native` | ok | 5 | 4830.507 | 4826.371 | 4830.917 | 1.0000 | 4830.046 | 2164 | 0.963 |
| `nurl.wasm.wasmtime` | ok | 5 | 7957.459 | 7956.389 | 7961.184 | 1.6473 | 7982.914 | 40848 | 11.669 |
| `nurl.wasm.nwasm` | ok | 5 | 7931.135 | 7929.178 | 7934.562 | 1.6419 | 7930.251 | 4408 | 2.705 |
| `c.wasm.wasmtime` | ok | 5 | 7963.257 | 7962.396 | 7964.230 | 1.6485 | 7980.645 | 43700 | 5.852 |
| `c.wasm.nwasm` | ok | 5 | 7937.376 | 7933.518 | 7938.257 | 1.6432 | 7936.699 | 6300 | 2.123 |
| `rust.wasm.wasmtime` | ok | 5 | 7961.207 | 7957.434 | 7974.008 | 1.6481 | 8037.282 | 40948 | 34.040 |
| `rust.wasm.nwasm` | ok | 5 | 7931.708 | 7930.016 | 7939.046 | 1.6420 | 7930.939 | 6820 | 4.816 |

### `matmul`

256x256 integer matrix product. Part 13 (`amd-avx512ifma-vaes-sha-adx`). Output: `117964714`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 10075.323 | 9967.398 | 10262.767 | 1.8248 | 10074.410 | 2952 | 0.593 |
| `nurl.native.dispatch-off` | ok | 5 | 10073.337 | 9908.782 | 10251.044 | 1.8244 | 10068.797 | 2796 | 0.580 |
| `nurl.native.march-native` | ok | 5 | 10817.669 | 10812.835 | 10821.224 | 1.9592 | 10816.639 | 2800 | 0.595 |
| `c.native` | ok | 5 | 10095.890 | 9904.509 | 10338.657 | 1.8285 | 10094.935 | 3336 | 0.674 |
| `c.native.march-native` | ok | 5 | 10821.322 | 10814.177 | 10847.850 | 1.9599 | 10820.279 | 3364 | 0.661 |
| `rust.native` | ok | 5 | 10221.726 | 9991.315 | 10389.467 | 1.8513 | 10220.799 | 3640 | 0.833 |
| `rust.native.march-native` | ok | 5 | 10813.661 | 10811.313 | 10821.780 | 1.9585 | 10812.278 | 3600 | 0.829 |
| `nurl.wasm.wasmtime` | ok | 5 | 8763.581 | 8730.104 | 8772.699 | 1.5872 | 8778.509 | 44968 | 9.679 |
| `nurl.wasm.nwasm` | ok | 5 | 7625.691 | 7496.047 | 7725.280 | 1.3811 | 7623.492 | 5988 | 2.260 |
| `c.wasm.wasmtime` | ok | 5 | 7152.467 | 7000.063 | 7234.802 | 1.2954 | 7167.016 | 42080 | 4.596 |
| `c.wasm.nwasm` | ok | 5 | 5734.484 | 5154.102 | 5804.976 | 1.0386 | 5733.757 | 7988 | 1.565 |
| `rust.wasm.wasmtime` | ok | 5 | 7073.939 | 6791.536 | 7218.428 | 1.2812 | 7133.784 | 45044 | 25.584 |
| `rust.wasm.nwasm` | ok | 5 | 5521.340 | 5430.128 | 5550.812 | 1.0000 | 5519.887 | 8488 | 2.971 |

### `json_parse`

20 parses of a 64 KB document. Part 11 (`amd-avx512ifma-vaes-sha-adx`). Output: `6000`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 674.564 | 637.266 | 745.632 | 1.0084 | 674.397 | 2080 | 0.569 |
| `nurl.native.dispatch-off` | ok | 5 | 668.945 | 637.194 | 679.071 | 1.0000 | 668.794 | 2080 | 0.607 |
| `nurl.native.march-native` | ok | 5 | 683.655 | 671.424 | 699.453 | 1.0220 | 683.484 | 2080 | 0.548 |
| `c.native` | ok | 5 | 1753.537 | 1714.518 | 1826.735 | 2.6213 | 1753.334 | 2208 | 0.642 |
| `c.native.march-native` | ok | 5 | 1739.955 | 1693.057 | 1812.678 | 2.6010 | 1739.728 | 2200 | 0.652 |
| `rust.native` | ok | 5 | 2664.575 | 2611.244 | 2740.212 | 3.9833 | 2664.260 | 2764 | 0.836 |
| `rust.native.march-native` | ok | 5 | 2682.381 | 2594.346 | 2760.957 | 4.0099 | 2682.047 | 2792 | 0.833 |
| `nurl.wasm.wasmtime` | ok | 5 | 1929.136 | 1904.116 | 2023.602 | 2.8838 | 1965.516 | 46732 | 8.533 |
| `nurl.wasm.nwasm` | ok | 5 | 1918.479 | 1808.686 | 1964.080 | 2.8679 | 1918.158 | 6504 | 1.992 |
| `c.wasm.wasmtime` | ok | 5 | 877.384 | 863.581 | 930.151 | 1.3116 | 902.885 | 45308 | 5.160 |
| `c.wasm.nwasm` | ok | 5 | 840.006 | 826.747 | 882.737 | 1.2557 | 839.783 | 7304 | 2.131 |
| `rust.wasm.wasmtime` | ok | 5 | 1933.557 | 1864.761 | 1958.267 | 2.8905 | 1996.471 | 44588 | 21.416 |
| `rust.wasm.nwasm` | ok | 5 | 1786.819 | 1716.831 | 1815.825 | 2.6711 | 1786.542 | 7824 | 2.923 |

### `nbody`

500k n-body integration steps. Part 14 (`amd-avx512ifma-vaes-sha-adx`). Output: `4595259552488757381`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 7334.723 | 7077.594 | 7494.098 | 1.0643 | 7334.154 | 1412 | 0.571 |
| `nurl.native.dispatch-off` | ok | 5 | 7251.084 | 7168.758 | 7459.027 | 1.0522 | 7250.556 | 1412 | 0.560 |
| `nurl.native.march-native` | ok | 5 | 7392.082 | 7036.316 | 7618.812 | 1.0726 | 7391.671 | 1388 | 0.601 |
| `c.native` | ok | 5 | 7940.435 | 7886.931 | 8077.948 | 1.1522 | 7939.907 | 1716 | 0.634 |
| `c.native.march-native` | ok | 5 | 8535.134 | 8076.363 | 8800.939 | 1.2385 | 8534.690 | 1812 | 0.614 |
| `rust.native` | ok | 5 | 6891.460 | 6597.932 | 7551.425 | 1.0000 | 6890.912 | 2016 | 0.853 |
| `rust.native.march-native` | ok | 5 | 7376.926 | 7208.506 | 7743.155 | 1.0704 | 7376.464 | 2164 | 0.802 |
| `nurl.wasm.wasmtime` | ok | 5 | 7010.277 | 6842.468 | 7368.634 | 1.0172 | 7026.874 | 41136 | 8.328 |
| `nurl.wasm.nwasm` | ok | 5 | 7143.495 | 7098.553 | 7472.806 | 1.0366 | 7142.977 | 4568 | 2.033 |
| `c.wasm.wasmtime` | ok | 5 | 7007.856 | 6607.732 | 7200.659 | 1.0169 | 7017.418 | 43708 | 5.251 |
| `c.wasm.nwasm` | ok | 5 | 7250.766 | 6810.732 | 7450.150 | 1.0521 | 7250.036 | 6320 | 1.544 |
| `rust.wasm.wasmtime` | ok | 5 | 7076.122 | 6895.315 | 7158.985 | 1.0268 | 7117.961 | 42800 | 21.576 |
| `rust.wasm.nwasm` | ok | 5 | 7463.251 | 6964.165 | 7588.136 | 1.0830 | 7462.670 | 6996 | 3.243 |

### `safe_record_array`

10M by-value record updates in a Vec. Part 20 (`amd-avx512ifma-vaes-sha-adx`). Output: `5653786785231687554`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 14271.484 | 14224.795 | 14367.188 | 1.0840 | 14268.482 | 1556 | 0.594 |
| `nurl.native.dispatch-off` | ok | 5 | 14243.952 | 14238.824 | 14279.375 | 1.0819 | 14243.202 | 1560 | 0.598 |
| `nurl.native.march-native` | ok | 5 | 13165.218 | 13159.369 | 13213.553 | 1.0000 | 13164.548 | 1556 | 0.621 |
| `c.native` | ok | 5 | 13619.085 | 13614.772 | 13655.903 | 1.0345 | 13618.123 | 1832 | 0.654 |
| `c.native.march-native` | ok | 5 | 13490.048 | 13473.888 | 13502.655 | 1.0247 | 13488.914 | 1956 | 0.640 |
| `rust.native` | ok | 5 | 16423.304 | 16398.075 | 16518.803 | 1.2475 | 16422.364 | 2280 | 0.827 |
| `rust.native.march-native` | ok | 5 | 16982.897 | 16956.572 | 17361.555 | 1.2900 | 16981.879 | 2300 | 0.838 |
| `nurl.wasm.wasmtime` | ok | 5 | 18638.313 | 18563.975 | 18737.673 | 1.4157 | 18666.241 | 42676 | 8.851 |
| `nurl.wasm.nwasm` | ok | 5 | 18992.011 | 18941.520 | 19178.437 | 1.4426 | 18987.021 | 4704 | 2.410 |
| `c.wasm.wasmtime` | ok | 5 | 17145.519 | 17062.253 | 17312.324 | 1.3023 | 17154.730 | 43796 | 4.990 |
| `c.wasm.nwasm` | ok | 5 | 18256.631 | 18040.423 | 18354.220 | 1.3867 | 18255.878 | 6544 | 1.635 |
| `rust.wasm.wasmtime` | ok | 5 | 16964.629 | 16895.679 | 17121.211 | 1.2886 | 17019.206 | 43900 | 25.066 |
| `rust.wasm.nwasm` | ok | 5 | 18088.082 | 17972.552 | 18493.794 | 1.3739 | 18087.327 | 7088 | 3.386 |

### `payload_state_machine`

10M events through an enum/result state machine. Part 16 (`amd-avx512ifma-vaes-sha-adx`). Output: `2032895883230250981`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 18935.571 | 18920.703 | 18968.821 | 1.0416 | 18934.113 | 1392 | 0.596 |
| `nurl.native.dispatch-off` | ok | 5 | 18961.989 | 18934.931 | 18976.858 | 1.0430 | 18960.479 | 1428 | 0.586 |
| `nurl.native.march-native` | ok | 5 | 18556.271 | 18528.445 | 18578.237 | 1.0207 | 18555.324 | 1424 | 0.589 |
| `c.native` | ok | 5 | 18349.375 | 18321.266 | 18369.874 | 1.0093 | 18348.216 | 1704 | 0.654 |
| `c.native.march-native` | ok | 5 | 18179.866 | 18171.300 | 18226.171 | 1.0000 | 18178.788 | 1820 | 0.648 |
| `rust.native` | ok | 5 | 18412.933 | 18385.987 | 18447.682 | 1.0128 | 18412.166 | 2172 | 0.836 |
| `rust.native.march-native` | ok | 5 | 18395.693 | 18375.393 | 18442.741 | 1.0119 | 18394.619 | 2200 | 0.845 |
| `nurl.wasm.wasmtime` | ok | 5 | 47235.531 | 47154.943 | 47525.226 | 2.5982 | 47263.322 | 44736 | 8.836 |
| `nurl.wasm.nwasm` | ok | 5 | 45428.218 | 45300.624 | 45489.099 | 2.4988 | 45425.515 | 4668 | 1.919 |
| `c.wasm.wasmtime` | ok | 5 | 26644.682 | 26632.951 | 26664.024 | 1.4656 | 26655.117 | 42900 | 5.611 |
| `c.wasm.nwasm` | ok | 5 | 26100.861 | 26048.714 | 26164.068 | 1.4357 | 26099.107 | 6444 | 1.590 |
| `rust.wasm.wasmtime` | ok | 5 | 26324.390 | 26310.768 | 26338.337 | 1.4480 | 26382.780 | 43708 | 27.706 |
| `rust.wasm.nwasm` | ok | 5 | 26460.563 | 26450.224 | 26573.106 | 1.4555 | 26455.074 | 6904 | 2.781 |

### `captured_closure_queue`

10M calls through a queue of 16 closures. Part 3 (`amd-avx512ifma-vaes-sha-adx`). Output: `5692881218510219471`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 22015.133 | 21554.847 | 22829.876 | 1.0476 | 22013.668 | 1436 | 0.581 |
| `nurl.native.dispatch-off` | ok | 5 | 21793.523 | 21590.280 | 22500.511 | 1.0371 | 21791.753 | 1396 | 0.546 |
| `nurl.native.march-native` | ok | 5 | 22404.851 | 21579.222 | 22775.211 | 1.0662 | 22402.948 | 1436 | 0.582 |
| `c.native` | ok | 5 | 22758.695 | 22483.737 | 23218.328 | 1.0830 | 22757.201 | 1820 | 0.638 |
| `c.native.march-native` | ok | 5 | 21014.554 | 20726.313 | 21290.322 | 1.0000 | 21012.595 | 1828 | 0.682 |
| `rust.native` | ok | 5 | 24666.683 | 24370.350 | 25138.945 | 1.1738 | 24664.837 | 2140 | 0.858 |
| `rust.native.march-native` | ok | 5 | 24086.376 | 23888.300 | 24537.836 | 1.1462 | 24084.859 | 2188 | 0.883 |
| `nurl.wasm.wasmtime` | ok | 5 | 32684.528 | 32079.187 | 33141.495 | 1.5553 | 32713.508 | 42616 | 7.212 |
| `nurl.wasm.nwasm` | ok | 5 | 36627.954 | 36253.176 | 37055.634 | 1.7430 | 36625.725 | 4784 | 1.955 |
| `c.wasm.wasmtime` | ok | 5 | 35322.453 | 34274.236 | 36022.043 | 1.6809 | 35333.720 | 44732 | 5.077 |
| `c.wasm.nwasm` | ok | 5 | 35056.236 | 34430.956 | 35783.946 | 1.6682 | 35054.114 | 6348 | 1.744 |
| `rust.wasm.wasmtime` | ok | 5 | 34822.402 | 34173.136 | 36379.209 | 1.6571 | 34866.901 | 41076 | 22.195 |
| `rust.wasm.nwasm` | ok | 5 | 37611.160 | 37173.079 | 38477.189 | 1.7898 | 37607.792 | 6820 | 2.864 |

### `dynamic_method_mix`

10M two-method calls on 64 trait objects. Part 7 (`amd-avx2-vaes-sha-adx`). Output: `8717292098921376902`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 34149.960 | 34072.671 | 34717.806 | 1.0054 | 34148.295 | 1436 | 0.680 |
| `nurl.native.dispatch-off` | ok | 5 | 34202.557 | 34111.554 | 35047.851 | 1.0069 | 34200.908 | 1432 | 0.678 |
| `nurl.native.march-native` | ok | 5 | 34653.367 | 33605.388 | 36334.688 | 1.0202 | 34652.619 | 1436 | 0.708 |
| `c.native` | ok | 5 | 37218.105 | 36912.657 | 37892.182 | 1.0957 | 37216.442 | 1824 | 0.763 |
| `c.native.march-native` | ok | 5 | 33967.828 | 33852.937 | 34353.765 | 1.0000 | 33967.216 | 1772 | 0.774 |
| `rust.native` | ok | 5 | 36048.932 | 35077.977 | 38566.624 | 1.0613 | 36048.015 | 2136 | 1.086 |
| `rust.native.march-native` | ok | 5 | 35853.821 | 35367.961 | 37737.373 | 1.0555 | 35852.766 | 2164 | 0.968 |
| `nurl.wasm.wasmtime` | ok | 5 | 63655.493 | 63532.294 | 63733.995 | 1.8740 | 63706.779 | 45680 | 11.072 |
| `nurl.wasm.nwasm` | ok | 5 | 75500.715 | 71566.864 | 78524.940 | 2.2227 | 75496.149 | 4772 | 2.397 |
| `c.wasm.wasmtime` | ok | 5 | 58086.237 | 57972.195 | 58142.505 | 1.7100 | 58107.068 | 43048 | 5.338 |
| `c.wasm.nwasm` | ok | 5 | 69711.951 | 69516.715 | 71577.378 | 2.0523 | 69709.424 | 6356 | 2.722 |
| `rust.wasm.wasmtime` | ok | 5 | 57982.897 | 57942.016 | 58071.560 | 1.7070 | 58061.880 | 43876 | 33.960 |
| `rust.wasm.nwasm` | ok | 5 | 75108.881 | 72615.052 | 75274.105 | 2.2112 | 75104.458 | 6976 | 4.072 |

### `csv_table_pipeline`

4 parses + scans of a 100k-row RFC 4180 table. Part 6 (`amd-avx512ifma-vaes-sha-adx`). Output: `358538211080478995`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 14876.096 | 14854.107 | 14880.233 | 1.0000 | 14874.338 | 21056 | 0.626 |
| `nurl.native.dispatch-off` | ok | 5 | 14886.685 | 14825.595 | 14936.016 | 1.0007 | 14885.330 | 21056 | 0.653 |
| `nurl.native.march-native` | ok | 5 | 14960.988 | 14921.132 | 15096.218 | 1.0057 | 14959.887 | 21056 | 0.661 |
| `c.native` | ok | 5 | 24772.902 | 24695.178 | 24792.241 | 1.6653 | 24770.296 | 24868 | 0.689 |
| `c.native.march-native` | ok | 5 | 23180.598 | 23037.190 | 23269.355 | 1.5582 | 23177.084 | 24912 | 0.699 |
| `rust.native` | ok | 5 | 15801.921 | 15779.600 | 15823.655 | 1.0622 | 15800.449 | 26568 | 0.873 |
| `rust.native.march-native` | ok | 5 | 15418.817 | 15395.738 | 15530.133 | 1.0365 | 15417.521 | 26492 | 0.896 |
| `nurl.wasm.wasmtime` | ok | 5 | 31644.847 | 31566.956 | 31680.448 | 2.1272 | 31703.280 | 67704 | 8.779 |
| `nurl.wasm.nwasm` | ok | 5 | 30383.836 | 30330.461 | 30475.752 | 2.0425 | 30381.208 | 25928 | 2.120 |
| `c.wasm.wasmtime` | ok | 5 | 28510.509 | 28490.046 | 28588.569 | 1.9165 | 28536.500 | 82812 | 6.541 |
| `c.wasm.nwasm` | ok | 5 | 27695.839 | 27686.468 | 27710.861 | 1.8618 | 27693.310 | 43148 | 1.754 |
| `rust.wasm.wasmtime` | ok | 5 | 24077.445 | 24028.141 | 24357.160 | 1.6185 | 24154.981 | 77156 | 26.512 |
| `rust.wasm.nwasm` | ok | 5 | 23798.042 | 23697.647 | 23802.010 | 1.5998 | 23793.929 | 42140 | 3.598 |

### `chacha20`

ChaCha20 over 16 MiB (RFC 8439). Part 4 (`amd-avx512ifma-vaes-sha-adx`). Output: `6829235544412143774`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 961.795 | 960.276 | 976.696 | 1.0001 | 961.635 | 1576 | 0.597 |
| `nurl.native.dispatch-off` | ok | 5 | 3244.961 | 3244.584 | 3248.307 | 3.3742 | 3244.751 | 1576 | 0.572 |
| `nurl.native.march-native` | ok | 5 | 961.699 | 960.948 | 966.117 | 1.0000 | 961.535 | 1568 | 0.610 |
| `c.native` | ok | 5 | 9300.239 | 9287.881 | 9323.872 | 9.6706 | 9296.918 | 1960 | 0.652 |
| `c.native.march-native` | ok | 5 | 7532.565 | 7520.844 | 7535.257 | 7.8326 | 7532.043 | 1892 | 0.670 |
| `rust.native` | ok | 5 | 10152.222 | 10103.507 | 10176.745 | 10.5566 | 10151.453 | 2236 | 0.868 |
| `rust.native.march-native` | ok | 5 | 8162.698 | 8160.498 | 8220.583 | 8.4878 | 8162.199 | 2164 | 0.868 |
| `nurl.wasm.wasmtime` | ok | 5 | 9274.213 | 9250.577 | 9339.879 | 9.6436 | 9317.965 | 43220 | 9.216 |
| `nurl.wasm.nwasm` | ok | 5 | 9232.779 | 9211.067 | 9249.777 | 9.6005 | 9232.040 | 4860 | 2.241 |
| `c.wasm.wasmtime` | ok | 5 | 10778.820 | 10749.865 | 10814.670 | 11.2081 | 10790.024 | 40392 | 5.292 |
| `c.wasm.nwasm` | ok | 5 | 11453.000 | 11424.598 | 11477.878 | 11.9091 | 11448.830 | 6452 | 1.598 |
| `rust.wasm.wasmtime` | ok | 5 | 10709.940 | 10679.918 | 10718.499 | 11.1365 | 10768.445 | 43032 | 24.301 |
| `rust.wasm.nwasm` | ok | 5 | 11713.248 | 11679.504 | 11770.924 | 12.1797 | 11712.348 | 6984 | 3.143 |

### `poly1305`

Poly1305 MACs over 64 MiB (RFC 8439). Part 17 (`amd-avx512ifma-vaes-sha-adx`). Output: `3185392352052989010`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 3119.392 | 2894.791 | 3165.053 | 1.1264 | 3119.205 | 1568 | 0.663 |
| `nurl.native.dispatch-off` | ok | 5 | 6015.793 | 5634.588 | 6052.857 | 2.1722 | 6015.494 | 1392 | 0.636 |
| `nurl.native.march-native` | ok | 5 | 2769.433 | 2640.907 | 2857.778 | 1.0000 | 2769.202 | 1436 | 0.670 |
| `c.native` | ok | 5 | 5717.988 | 5314.236 | 5727.531 | 2.0647 | 5717.483 | 1824 | 0.758 |
| `c.native.march-native` | ok | 5 | 5808.619 | 5435.301 | 5865.519 | 2.0974 | 5808.383 | 1952 | 0.750 |
| `rust.native` | ok | 5 | 5692.370 | 5317.128 | 5751.313 | 2.0554 | 5691.910 | 2152 | 0.942 |
| `rust.native.march-native` | ok | 5 | 5638.818 | 5403.155 | 5684.846 | 2.0361 | 5638.328 | 2164 | 0.919 |
| `nurl.wasm.wasmtime` | ok | 5 | 28956.385 | 28190.976 | 30647.276 | 10.4557 | 28988.640 | 42804 | 9.515 |
| `nurl.wasm.nwasm` | ok | 5 | 16905.025 | 15791.945 | 17164.235 | 6.1041 | 16904.437 | 4724 | 2.431 |
| `c.wasm.wasmtime` | ok | 5 | 28531.524 | 27154.846 | 28936.328 | 10.3023 | 28547.439 | 44028 | 6.006 |
| `c.wasm.nwasm` | ok | 5 | 14997.786 | 14315.139 | 15328.519 | 5.4155 | 14996.500 | 6420 | 1.758 |
| `rust.wasm.wasmtime` | ok | 5 | 35238.666 | 32439.765 | 35317.604 | 12.7241 | 35305.117 | 40500 | 28.141 |
| `rust.wasm.nwasm` | ok | 5 | 15483.964 | 14525.619 | 15769.479 | 5.5910 | 15483.313 | 7008 | 3.226 |

### `blake2b`

BLAKE2b-512 over 32 MiB (RFC 7693). Part 1 (`amd-avx512ifma-vaes-sha-adx`). Output: `2447936398681434931`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 10558.979 | 10553.024 | 10582.715 | 1.0002 | 10558.213 | 1436 | 0.601 |
| `nurl.native.dispatch-off` | ok | 5 | 10556.459 | 10555.846 | 10592.104 | 1.0000 | 10555.623 | 1440 | 0.587 |
| `nurl.native.march-native` | ok | 5 | 10768.730 | 10718.082 | 10805.175 | 1.0201 | 10767.532 | 1392 | 0.580 |
| `c.native` | ok | 5 | 16670.635 | 16633.531 | 20202.525 | 1.5792 | 16669.386 | 1828 | 0.673 |
| `c.native.march-native` | ok | 5 | 15722.993 | 15693.156 | 15754.100 | 1.4894 | 15721.551 | 1916 | 0.663 |
| `rust.native` | ok | 5 | 17659.191 | 17651.451 | 17704.963 | 1.6728 | 17657.994 | 2244 | 0.841 |
| `rust.native.march-native` | ok | 5 | 17065.365 | 17028.429 | 17106.222 | 1.6166 | 17063.880 | 2260 | 0.826 |
| `nurl.wasm.wasmtime` | ok | 5 | 11763.445 | 11735.361 | 11785.682 | 1.1143 | 11792.562 | 43180 | 9.416 |
| `nurl.wasm.nwasm` | ok | 5 | 12965.983 | 12937.662 | 12991.045 | 1.2283 | 12964.579 | 4868 | 1.909 |
| `c.wasm.wasmtime` | ok | 5 | 18664.571 | 18657.491 | 18716.284 | 1.7681 | 18680.488 | 42876 | 4.766 |
| `c.wasm.nwasm` | ok | 5 | 20368.882 | 20306.864 | 20402.568 | 1.9295 | 20366.035 | 6440 | 1.576 |
| `rust.wasm.wasmtime` | ok | 5 | 22846.763 | 22807.114 | 23750.912 | 2.1642 | 22904.286 | 40520 | 25.865 |
| `rust.wasm.nwasm` | ok | 5 | 24609.940 | 24553.747 | 24643.858 | 2.3313 | 24607.756 | 6532 | 2.967 |

### `sha512`

SHA-512 over 16 MiB (FIPS 180-4). Part 21 (`amd-avx512ifma-vaes-sha-adx`). Output: `5721417887030972397`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 10351.140 | 9763.573 | 10499.969 | 1.1340 | 10350.103 | 1436 | 0.670 |
| `nurl.native.dispatch-off` | ok | 5 | 10351.780 | 10035.518 | 10569.112 | 1.1341 | 10351.159 | 1564 | 0.699 |
| `nurl.native.march-native` | ok | 5 | 9591.416 | 9154.332 | 9709.114 | 1.0508 | 9590.697 | 1560 | 0.681 |
| `c.native` | ok | 5 | 11468.897 | 11277.213 | 12134.947 | 1.2565 | 11468.175 | 1840 | 0.793 |
| `c.native.march-native` | ok | 5 | 9641.397 | 9506.916 | 9894.221 | 1.0563 | 9640.821 | 1916 | 0.704 |
| `rust.native` | ok | 5 | 11241.900 | 10857.114 | 11506.133 | 1.2316 | 11241.147 | 2168 | 1.011 |
| `rust.native.march-native` | ok | 5 | 9127.822 | 8732.469 | 9262.406 | 1.0000 | 9127.139 | 2244 | 0.969 |
| `nurl.wasm.wasmtime` | ok | 5 | 11969.180 | 11537.107 | 12385.990 | 1.3113 | 12009.494 | 45668 | 8.748 |
| `nurl.wasm.nwasm` | ok | 5 | 12291.837 | 12262.559 | 12856.423 | 1.3466 | 12290.982 | 4804 | 2.965 |
| `c.wasm.wasmtime` | ok | 5 | 13088.141 | 12444.192 | 13314.144 | 1.4339 | 13100.074 | 43324 | 5.789 |
| `c.wasm.nwasm` | ok | 5 | 14163.393 | 13458.349 | 14551.591 | 1.5517 | 14162.478 | 6400 | 1.822 |
| `rust.wasm.wasmtime` | ok | 5 | 12790.987 | 12321.637 | 13242.105 | 1.4013 | 12843.155 | 40116 | 25.341 |
| `rust.wasm.nwasm` | ok | 5 | 13968.720 | 13353.278 | 14324.720 | 1.5303 | 13967.445 | 6508 | 3.665 |

### `x25519`

1000 chained X25519 scalar mults (RFC 7748). Part 24 (`amd-avx2-vaes-sha-adx`). Output: `6447182163740088706`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 9040.591 | 9037.262 | 9060.620 | 1.0000 | 9039.804 | 1392 | 0.712 |
| `nurl.native.dispatch-off` | ok | 5 | 11852.380 | 11822.021 | 11882.035 | 1.3110 | 11851.422 | 1448 | 0.689 |
| `nurl.native.march-native` | ok | 5 | 9139.131 | 9132.640 | 9145.890 | 1.0109 | 9138.456 | 1448 | 0.713 |
| `c.native` | ok | 5 | 15963.757 | 15906.577 | 16027.239 | 1.7658 | 15962.407 | 1732 | 0.789 |
| `c.native.march-native` | ok | 5 | 15429.596 | 15356.556 | 15471.698 | 1.7067 | 15428.356 | 1812 | 0.818 |
| `rust.native` | ok | 5 | 15276.687 | 15269.541 | 15279.574 | 1.6898 | 15275.554 | 2108 | 0.974 |
| `rust.native.march-native` | ok | 5 | 15613.012 | 15593.287 | 15635.151 | 1.7270 | 15611.895 | 2296 | 0.996 |
| `nurl.wasm.wasmtime` | ok | 5 | 85161.003 | 84804.432 | 86695.251 | 9.4198 | 85209.426 | 47148 | 11.228 |
| `nurl.wasm.nwasm` | ok | 5 | 42762.074 | 42494.869 | 43105.736 | 4.7300 | 42759.308 | 5236 | 3.081 |
| `c.wasm.wasmtime` | ok | 5 | 111356.929 | 111140.241 | 111472.716 | 12.3174 | 111380.008 | 51880 | 6.371 |
| `c.wasm.nwasm` | ok | 5 | 44873.603 | 44629.408 | 46145.189 | 4.9636 | 44870.336 | 14568 | 2.120 |
| `rust.wasm.wasmtime` | ok | 5 | 127446.144 | 127401.010 | 148851.828 | 14.0971 | 127538.644 | 52248 | 35.409 |
| `rust.wasm.nwasm` | ok | 5 | 46320.610 | 45232.779 | 46731.659 | 5.1236 | 46317.071 | 16848 | 4.190 |

## Compile time

Median wall ms of the whole build of each artefact (NURL native: `nurlc` + clang).

| Benchmark | `nurl.native` | `nurl.native.march-native` | `nurl.wasm` | `c.native` | `c.native.march-native` | `c.wasm` | `rust.native` | `rust.native.march-native` | `rust.wasm` |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| _(floor)_ | _76.753_ | _76.833_ | _66.441_ | _30.259_ | _31.618_ | _43.710_ | _67.716_ | _70.128_ | _80.808_ |
| `lcg` | 85.356 | 87.774 | 70.966 | 37.447 | 38.819 | 42.689 | 75.344 | 77.052 | 90.363 |
| `packet_classifier` | 81.560 | 83.948 | 60.575 | 32.170 | 36.464 | 34.500 | 67.061 | 74.843 | 79.666 |
| `ring_write` | 89.838 | 92.609 | 82.541 | 36.264 | 38.696 | 40.992 | 73.593 | 76.841 | 87.591 |
| `histogram_bins` | 96.168 | 100.679 | 84.080 | 39.139 | 43.192 | 40.761 | 76.906 | 81.332 | 87.676 |
| `prefix_scan` | 78.916 | 83.018 | 65.579 | 35.418 | 35.769 | 35.899 | 69.358 | 70.890 | 75.434 |
| `binary_search` | 83.355 | 83.889 | 64.556 | 35.805 | 36.752 | 34.549 | 71.273 | 77.282 | 77.874 |
| `sort_window` | 79.245 | 83.433 | 66.709 | 33.903 | 35.383 | 32.435 | 68.030 | 69.921 | 73.978 |
| `bloom_filter` | 92.572 | 95.335 | 75.749 | 36.041 | 38.380 | 32.798 | 72.477 | 73.594 | 93.690 |
| `hash_join` | 123.536 | 118.030 | 97.898 | 47.423 | 51.904 | 24.412 | 84.615 | 91.111 | 93.059 |
| `sieve` | 72.831 | 76.143 | 53.400 | 29.416 | 30.346 | 24.490 | 64.397 | 65.324 | 68.160 |
| `fib` | 54.951 | 53.729 | 39.869 | 20.901 | 20.932 | 23.279 | 47.286 | 46.932 | 54.251 |
| `collatz` | 82.551 | 85.706 | 71.583 | 36.199 | 38.770 | 40.303 | 88.016 | 75.457 | 83.393 |
| `matmul` | 87.264 | 97.916 | 73.753 | 39.521 | 49.877 | 35.947 | 81.488 | 94.640 | 89.379 |
| `json_parse` | 274.144 | 283.654 | 216.387 | 53.840 | 57.810 | 33.413 | 141.648 | 149.088 | 129.002 |
| `nbody` | 79.875 | 85.847 | 71.061 | 41.999 | 45.469 | 31.128 | 75.123 | 79.170 | 85.263 |
| `safe_record_array` | 192.717 | 198.050 | 102.757 | 38.913 | 44.979 | 35.244 | 83.118 | 89.897 | 200.391 |
| `payload_state_machine` | 179.205 | 181.918 | 123.114 | 42.911 | 44.239 | 36.642 | 91.461 | 94.636 | 199.683 |
| `captured_closure_queue` | 229.547 | 233.266 | 120.670 | 47.350 | 50.080 | 35.310 | 109.416 | 114.403 | 102.855 |
| `dynamic_method_mix` | 267.444 | 269.416 | 164.531 | 51.132 | 53.297 | 39.986 | 121.654 | 123.440 | 121.338 |
| `csv_table_pipeline` | 555.787 | 583.319 | 473.427 | 127.814 | 142.452 | 39.080 | 234.519 | 245.603 | 241.209 |
| `chacha20` | 476.658 | 386.493 | 658.272 | 55.306 | 57.683 | 36.828 | 101.643 | 107.940 | 116.918 |
| `poly1305` | 342.183 | 316.052 | 347.838 | 61.129 | 63.825 | 37.715 | 114.958 | 117.177 | 123.364 |
| `blake2b` | 298.801 | 296.646 | 215.319 | 53.392 | 61.479 | 38.428 | 110.020 | 119.867 | 119.283 |
| `sha512` | 330.287 | 338.765 | 196.485 | 54.444 | 65.590 | 39.841 | 110.220 | 121.465 | 114.730 |
| `x25519` | 1334.301 | 1418.927 | 873.420 | 575.939 | 536.392 | 43.015 | 676.334 | 650.076 | 694.384 |

## Artefact size

Bytes as built, and after removing debug information: native with `strip`, wasm with
every custom section removed. The `.debug_*` sections and custom sections present are
in the JSON (`facts`).

| Benchmark | `nurl.native` | `nurl.native.march-native` | `nurl.wasm` | `c.native` | `c.native.march-native` | `c.wasm` | `rust.native` | `rust.native.march-native` | `rust.wasm` |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `lcg` | 11560 / 8000 | 11784 / 8224 | 25919 / 25919 | 6176 / 4520 | 6256 / 4600 | 951976 / 20755 | 4493016 / 337472 | 4493096 / 337552 | 2188619 / 52499 |
| `packet_classifier` | 11576 / 8016 | 11688 / 8128 | 25876 / 25876 | 6176 / 4504 | 6336 / 4664 | 952047 / 20713 | 4493416 / 337608 | 4493576 / 337768 | 2188562 / 52259 |
| `ring_write` | 11896 / 8240 | 12088 / 8432 | 26141 / 26141 | 6368 / 4672 | 6536 / 4872 | 952321 / 20785 | 4493432 / 337672 | 4493720 / 337960 | 2188603 / 52342 |
| `histogram_bins` | 12168 / 8512 | 12792 / 9136 | 26238 / 26238 | 6608 / 4912 | 7232 / 5560 | 952522 / 20868 | 4493680 / 337896 | 4494384 / 338600 | 2188707 / 52422 |
| `prefix_scan` | 11816 / 8256 | 11800 / 8240 | 26328 / 26328 | 6424 / 4760 | 6424 / 4760 | 953298 / 21148 | 4493648 / 337880 | 4493648 / 337880 | 2188963 / 52696 |
| `binary_search` | 12752 / 9128 | 12816 / 9192 | 26250 / 26250 | 6744 / 5080 | 7064 / 5400 | 953053 / 21293 | 4494360 / 338576 | 4494664 / 338880 | 2189499 / 53162 |
| `sort_window` | 12008 / 8416 | 12008 / 8416 | 26517 / 26517 | 6408 / 4744 | 6488 / 4824 | 953594 / 21244 | 4493744 / 337976 | 4493744 / 337976 | 2189059 / 52792 |
| `bloom_filter` | 12072 / 8416 | 12392 / 8736 | 26381 / 26381 | 6512 / 4816 | 6816 / 5120 | 953585 / 21009 | 4493608 / 337832 | 4493704 / 337928 | 2188821 / 52548 |
| `hash_join` | 19392 / 15704 | 15680 / 11992 | 28421 / 28421 | 8480 / 6784 | 9632 / 7936 | 960652 / 23026 | 4495824 / 340072 | 4497056 / 341304 | 2191138 / 54830 |
| `sieve` | 12216 / 8560 | 12776 / 9120 | 26219 / 26219 | 7016 / 5264 | 7416 / 5664 | 953223 / 21485 | 4492992 / 337576 | 4493568 / 338152 | 2188591 / 52424 |
| `fib` | 11584 / 7984 | 11584 / 7984 | 25875 / 25875 | 6272 / 4584 | 6272 / 4584 | 952012 / 20711 | 4492560 / 337144 | 4492560 / 337144 | 2188197 / 52114 |
| `collatz` | 11496 / 7936 | 11688 / 8128 | 25860 / 25860 | 6136 / 4472 | 6296 / 4632 | 952064 / 20698 | 4492448 / 337064 | 4492608 / 337224 | 2188175 / 52101 |
| `matmul` | 12520 / 8864 | 18008 / 14352 | 26486 / 26486 | 7112 / 5360 | 12696 / 10944 | 953856 / 21729 | 4493840 / 338240 | 4499664 / 344064 | 2189317 / 53079 |
| `json_parse` | 41096 / 33296 | 41240 / 33440 | 48666 / 48666 | 10040 / 7968 | 10056 / 7984 | 1045291 / 29913 | 4507144 / 348856 | 4507336 / 349048 | 2219733 / 77383 |
| `nbody` | 13424 / 9800 | 13872 / 10248 | 28093 / 28093 | 8112 / 6264 | 8224 / 6376 | 956165 / 22677 | 4494312 / 338936 | 4494808 / 339432 | 2189868 / 53804 |
| `safe_record_array` | 32712 / 26064 | 33224 / 26576 | 37447 / 37447 | 6872 / 5144 | 8552 / 6824 | 955771 / 21938 | 4494568 / 338528 | 4494968 / 338928 | 2190015 / 53502 |
| `payload_state_machine` | 26960 / 21072 | 26992 / 21104 | 34420 / 34420 | 7048 / 5280 | 7048 / 5280 | 958029 / 21890 | 4495216 / 339112 | 4495200 / 339096 | 2190264 / 53672 |
| `captured_closure_queue` | 37792 / 30160 | 37792 / 30160 | 40244 / 40244 | 9120 / 7088 | 9248 / 7216 | 961994 / 23456 | 4500304 / 342104 | 4500528 / 342328 | 2193399 / 55504 |
| `dynamic_method_mix` | 36952 / 29432 | 36968 / 29448 | 39111 / 39111 | 8872 / 6608 | 8920 / 6656 | 959354 / 22634 | 4498336 / 340888 | 4498336 / 340888 | 2192089 / 54736 |
| `csv_table_pipeline` | 69608 / 61592 | 71016 / 63000 | 71096 / 71096 | 17232 / 15136 | 18112 / 16016 | 988574 / 30491 | 4505104 / 348512 | 4505904 / 349312 | 2199785 / 62681 |
| `chacha20` | 45968 / 39688 | 40032 / 33528 | 40348 / 40348 | 7648 / 5928 | 8320 / 6600 | 959651 / 22481 | 4494016 / 338584 | 4494640 / 339208 | 2189791 / 53609 |
| `poly1305` | 38824 / 32088 | 37440 / 30376 | 35872 / 35872 | 7520 / 5800 | 8096 / 6376 | 957699 / 22301 | 4493824 / 338392 | 4494288 / 338856 | 2189484 / 53291 |
| `blake2b` | 39496 / 32936 | 40504 / 33944 | 44266 / 44266 | 9072 / 7256 | 9824 / 8008 | 962177 / 23847 | 4496400 / 340904 | 4497472 / 341976 | 2191875 / 55593 |
| `sha512` | 37120 / 30352 | 37376 / 30608 | 42421 / 42421 | 8368 / 6584 | 9872 / 8088 | 958693 / 23155 | 4495056 / 339568 | 4496576 / 341088 | 2190816 / 54544 |
| `x25519` | 47264 / 41080 | 45984 / 39800 | 49600 / 49600 | 40312 / 38592 | 34168 / 32448 | 1203806 / 76839 | 4527024 / 371592 | 4521520 / 366088 | 2244464 / 108356 |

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
| `lcg` | `-1226497962176115656` | 13 / 13 | — |
| `packet_classifier` | `2462986371` | 13 / 13 | — |
| `ring_write` | `5626421774843711691` | 13 / 13 | — |
| `histogram_bins` | `7370756466` | 13 / 13 | — |
| `prefix_scan` | `3281681685` | 13 / 13 | — |
| `binary_search` | `2207568789` | 13 / 13 | — |
| `sort_window` | `5465279453` | 13 / 13 | — |
| `bloom_filter` | `705779661` | 13 / 13 | — |
| `hash_join` | `0` | 13 / 13 | — |
| `sieve` | `199373700` | 13 / 13 | — |
| `fib` | `2768239500` | 13 / 13 | — |
| `collatz` | `704` | 13 / 13 | — |
| `matmul` | `117964714` | 13 / 13 | — |
| `json_parse` | `6000` | 13 / 13 | — |
| `nbody` | `4595259552488757381` | 13 / 13 | — |
| `safe_record_array` | `5653786785231687554` | 13 / 13 | — |
| `payload_state_machine` | `2032895883230250981` | 13 / 13 | — |
| `captured_closure_queue` | `5692881218510219471` | 13 / 13 | — |
| `dynamic_method_mix` | `8717292098921376902` | 13 / 13 | — |
| `csv_table_pipeline` | `358538211080478995` | 13 / 13 | — |
| `chacha20` | `6829235544412143774` | 13 / 13 | — |
| `poly1305` | `3185392352052989010` | 13 / 13 | — |
| `blake2b` | `2447936398681434931` | 13 / 13 | — |
| `sha512` | `5721417887030972397` | 13 / 13 | — |
| `x25519` | `6447182163740088706` | 13 / 13 | — |

