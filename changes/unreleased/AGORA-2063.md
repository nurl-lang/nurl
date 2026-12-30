### Performance

- **`./build.sh --quick` takes half the time** (AGORA-2063): 1 min 33 s on four processors, 2 min 56 s before. It links one optimised compiler, stage 1, in 16 parts, and keeps it once the fixed point holds; before, it linked a second one of the same IR. The links that are thrown away ask lld for code generation at level 0, which `-O0` alone does not (stage 0: 11 s, 60 s before), in every build where lld links. The compiler built is as fast as before.
- **The link of the compiler that `./build.sh` keeps takes a third less** (AGORA-2063), 84 s in place of 120 where lld links: its code is generated in four parts at once after it is optimised as one module. The compiler retires the same instructions.

### Changed

- `compiler/tests/run_tests.ps1` takes `NURL_TEST_SHARD=i/n`, as `run_tests.sh` does (AGORA-2063).

### Fixed

- **`compiler/tests/alloc_threads.sh` ends within seconds on a busy machine** (AGORA-2061), and `compile_scaling.sh` says so when it stops a compile for its time (`COMPILE_SCALING_LIMIT`, 300 s).
