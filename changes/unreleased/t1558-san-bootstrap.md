### Added

- **`./build.sh --quick`** (AGORA-1558) links the compiler from parallel parts:
  147 s for a build that takes 273 s on four cores. The compiler retires about
  1 % more instructions, so one that is shipped or measured is built without it.

### Performance

- **`./build.sh --san` builds the instrumented compiler in a fraction of the time**
  (AGORA-1558): 207 s on four cores, where the first four of its six long steps
  alone took 753 s.
