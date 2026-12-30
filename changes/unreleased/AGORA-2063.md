### Performance

- **`./build.sh --quick` takes half the time** (AGORA-2063): 1 min 33 s on four processors, 2 min 56 s before. It links one optimised compiler, stage 1, in 16 parts, and keeps it once the fixed point holds; before, it linked a second one of the same IR. The links that are thrown away ask lld for code generation at level 0, which `-O0` alone does not (stage 0: 11 s, 60 s before), in every build where lld links. The compiler built is as fast as before.

### Changed

- `compiler/tests/run_tests.ps1` takes `NURL_TEST_SHARD=i/n`, as `run_tests.sh` does (AGORA-2063).
