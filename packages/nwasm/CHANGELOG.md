# Changelog

## [3.18.0] — 2027-01-01

Requires NURL 0.106.0. `wasmbuilder --threads` builds no guest with NURL 0.109.0;
the release after it does.

### Changed

- **A trap or a `proc_exit` on any thread ends the program** (AGORA-1977), as
  wasi-threads has it, and so does a return from `_start`. It ended that thread
  only: a join on it never came back, the program hung, and the exit code was
  lost. `nwasm run` exits with 1 for the trap, or with the guest's code. For a
  library host, `exec_func` returns and `interp_trapped`, `interp_trapmsg` and
  `interp_exit_code` tell of the thread's end; `interp_reset` makes the instance
  ready for another call. A thread that waits is woken, one that computes looks
  each million steps or so. An export other than `_start` still leaves its
  threads at work when it returns.

### Added

- **`interp_own_process`**, for a host whose process is the guest's: a trap or a
  `proc_exit` on a thread ends the process at once, whatever other threads are in.

### Fixed

- **`--fuel` held no recursion** without a loop in it: the budget was only looked
  at where a loop goes back. It is at every call now.
- **A thread in a UDP receive** is woken when its socket is closed, with the
  runtime of the release after 0.109.0 (AGORA-2117).
- **`interp_reset` forgets the exit code and the trap's message**, too: a
  `_start` that returned was told as an exit with the code of the call before.

## [3.17.1] — 2026-12-31

Requires NURL 0.106.0.

### Fixed

- **Built with NURL 0.108.0, a module compiled to machine code crashed** at its
  first call back into the runtime (AGORA-2114). That compiler kept the address of
  a local where the bridge needs the pointer in it. The bridge takes the pointer
  as a value now.

## [3.17.0] — 2026-12-30

Requires NURL 0.106.0.

### Security

Each of these let a module reach what is not its own. `tests/sandbox_test.nu`
has them.

- **`--dir`: a path could leave the directory** with `..` or through a symbolic
  link, to read, create, rename or delete any file the host process may. Such a
  path is refused with `EPERM`, as the reference runtime does. Every use of a
  path is checked against the directory `--dir` named, resolved when it was
  granted: a directory or a file whose name the guest replaces with a link after
  it opened it leads nowhere else, in a listing and when a file is written back,
  too, and no thread can replace one between the check and the use.
- **`wasi.thread-spawn` in a module whose memory is not shared** started a thread
  whose memory began at the host's address 0: its loads and stores went to any
  host address below the memory's size. Only a shared memory gets threads.
- **A table that one thread grew while another used it** was freed under the
  other: `table.set` then wrote to released host memory. Every thread has a
  table and dropped segments of its own, as in the reference runtime, and runs
  the module's start function for them.
- **A thread started while the program's end waited for the threads** went on
  after the memory it ran on was released.
- **`nurl_net` (`--allow-net`)**: a socket let go of twice (`tcp_unref`), or closed
  by one thread while another used it, was read after its release; a UDP socket was
  taken for a TCP one and the other way round; a length whose sum with the
  address wraps passed the bounds check. In a shared memory, a string another
  thread changed could be read past the memory's end.
- An address near 2⁶³ handed to a WASI call, which a module can declare with
  64-bit parameters, passed the bounds check and ended the host process.
- A function type with more than 65 535 results or parameters wrapped where the
  two counts are packed: the import bridge wrote past the frame, and a
  `call_indirect` could be taken for one of another type. More than 1000 of
  either are refused, as every other runtime does.
- `--allow-gpu`: what the guest hands to the GPU libraries is checked against its
  memory and the handles it was given. A handle is released once, and a program's
  threads take turns at the libraries; a context takes its modules and their
  functions along. A cubin is copied whole: tables, sections and segments. A
  kernel with more than 256 parameters is refused where its image says so, and
  reads zeros for the rest where it does not. `tests/gpu_sim.nu` looks at all
  of it with a stand-in for the driver.

### Fixed

- `interp_net_close_all` ends the calls threads have running on the sockets: an
  accept, a read and a wait for a listener alike.
- `table.grow` keeps to 10 000 000 entries when the module declares a larger
  maximum.
- `fd_readdir` with a negative cookie starts at the first entry instead of
  ending the host process.
- Instances in several host threads: two could each set up the lock behind the
  atomics, mix up what the template tier knows of a register, or leave the JIT
  off for all.

### Changed

- The guest's memory and the pages of generated code are reached through
  `src/raw.nu` alone, whose functions check what they are given. Of 95
  functions with 3595 lines that the compiler did not check, 77 with
  1674 are left, 544 of those lines the interpreter's driver; each says why it
  is sound.

### Performance

- **The interpreter** loads and stores at any alignment in one host instruction:
  10 % less time on ChaCha20, 11 % on matmul, 18 % on `dynamic_method_mix`, 24 %
  on nbody and 28 % on a sieve. fib, which is all calls, takes 9 % more time for
  5 % fewer instructions. Generated code runs as before.

## [3.16.2] — 2026-12-29

Requires NURL 0.106.0.

### Performance

- **The JIT starts in time proportional to the module.** It compared the type of
  each function with every type of the module to find equal ones: 4 000 functions
  of as many types took 334 million instructions, and take 21.

## [3.16.1] — 2026-12-28

Requires NURL 0.106.0.

### Changed

- **A hot function is compiled after 64 passes, not 256.** A module whose work is
  in a few large functions spent its start in the interpreter: 14 % fewer
  instructions on X25519, 1 % on the geometric mean of the benchmark modules. A
  guest that runs much code once may compile more of it (4 % more time measured
  on one).
  `NURL_NWASM_TIER=256` is the old number.

## [3.16.0] — 2026-12-25

Requires NURL 0.106.0.

### Changed

- **The context goes back into its register only where something else may be
  there** (AGORA-1821), in tier 8. A function that gives rdi to a value of its
  own loaded the context from the stack in front of every call, whether that
  value was near or not; a program optimised as one module is one large function
  that does. A callee returns rdi as it got it, so a pass over the blocks
  (`ra_ctx`) says at which calls the load is needed, and a loop that calls and
  leaves rdi alone gets the context on the way in.

  Instructions of generated code: `dynamic_method_mix` 0.97 (NURL, Rust),
  `captured_closure_queue` 0.98 (NURL, Rust), `json_parse` 0.997 (NURL). No row
  executes more.

### Fixed

- A module with a data segment past 2 GiB was refused ("data segment does not
  fit in linear memory"): its offset was read as a signed number.

## [3.15.1] — 2026-12-25

Requires NURL 0.106.0.

### Fixed

- **nwasm installs and runs on Windows** (AGORA-1788). It called `mprotect`,
  which Windows does not have, so the link failed. The pages of generated code
  are opened again through the runtime now (`nurl_code_open`), which answers
  on every platform; on Windows a module is interpreted.
- `tests/run.ps1` builds nwasm on Windows and runs the unit suites there.

## [3.15.0] — 2026-12-24

Requires NURL 0.106.0.

### Changed

- **A loop that copies a byte a turn copies sixteen** (AGORA-1790). A copy its
  compiler did not call `memcpy` arrives as such a loop: zig's `realloc` for
  wasm is one, and it was 43 % of what `csv_table_pipeline` in C executed.
  Tier 8 knows it by its records and puts sixteen bytes a step in front of the
  loop, which stays and does the rest: the last bytes, a destination that
  starts less than sixteen bytes behind its source, and whatever reaches the
  memory's end, where the bytes in front of it are written before the trap.

  Instructions of generated code: `csv_table_pipeline` 0.62 in C and 0.98 in
  NURL, `json_parse` 0.93 and 0.99; the time of the first 0.81. No other row
  has such a loop.
- `tests/fuzz_prog.py` writes such loops, and some that only look like one.

## [3.14.0] — 2026-12-24

Requires NURL 0.106.0.

### Changed

- **What a call costs around the call** (AGORA-1739), in tier 8:
  - an `i32` argument travels zero-extended, which the move into its register
    does; the caller extended its sign and the callee took that away again;
  - the globals stand in front of the linear memory's base, which a register
    holds, so reading or writing one is one instruction. Writing the stack
    pointer took six, twice in every function with a frame in the guest's
    memory;
  - every slot of the table keeps its function's signature id and entry, filled
    in by the first call through it and emptied by a write to the table. The
    entry's address is one load behind the index; it was four, one after the
    other, and that is what a call to a function nobody can predict waits for;
  - `memory.copy` and `memory.fill` of 1 to 64 bytes leave their bounds to the
    guard pages; the last bytes are stored first, so a trap still comes before
    anything is written.
- **What LLVM does for x86 and cannot say in wasm:**
  - a load only the operation behind it reads is that operation's memory
    operand, whatever the address looks like;
  - a constant in the base of an address goes into the address;
  - a `br_table` of three cases at most is compares, which are known sooner
    than a jump whose target is loaded;
  - where a select in front of a loop's end is a branch, each side has a test
    and a way back of its own, so that the predictor can tell them apart;
  - a product with 3, 5 or 9, with each other or with a power of two, is `lea`
    and `shl`, two cycles instead of three;
  - loop heads stand on 32 bytes. On 16, the same loop ran 10 % faster or
    slower with its place in the code.

  Instructions of generated code in the 25 benchmark rows against 3.13.0,
  where they changed by more than 1.5 %. `fib` has the padding in front of its
  loop, which it enters at every call, and takes 0.92 of the time:

  | | C | NURL | Rust |
  | :-- | --: | --: | --: |
  | binary_search | 0.90 | 0.90 | 0.91 |
  | blake2b | 0.98 | 1.00 | 0.98 |
  | bloom_filter | 0.92 | 1.00 | 1.00 |
  | captured_closure_queue | 0.85 | 0.87 | 0.87 |
  | chacha20 | 0.97 | 1.00 | 0.98 |
  | csv_table_pipeline | 1.00 | 0.98 | 0.97 |
  | dynamic_method_mix | 0.81 | 0.85 | 0.84 |
  | fib | 1.04 | 1.04 | 1.05 |
  | hash_join | 0.92 | 1.00 | 0.95 |
  | histogram_bins | 0.93 | 1.00 | 1.00 |
  | json_parse | 0.98 | 0.95 | 0.90 |
  | matmul | 0.94 | 0.93 | 0.94 |
  | payload_state_machine | 0.98 | 0.97 | 0.94 |
  | ring_write | 0.96 | 1.00 | 1.00 |
  | sha512 | 0.96 | 0.97 | 0.98 |
  | x25519 | 0.98 | 1.00 | 0.97 |

- **A function is compiled when it has earned it**, not at its first call.
  Compiling a record costs a hundred times what interpreting it does, and most
  functions of a large program run a few times. The interpreter counts calls
  and looks at what is running every 512 records; a function whose records it
  has run 256 times over is compiled, and a loop that gets there goes on in
  the code, from its head, with the interpreter's values. nurlc.wasm compiling
  `bench/json_parse.nu` takes 0.64 of the instructions, start included, and
  0.68 of the time; `json_parse`, a program of 15 ms, takes 0.58 (C), 0.80
  (NURL) and 0.78 (Rust) of the time it took with 3.13.0.
  `NURL_NWASM_TIER=<passes>` sets the number, 0 compiles at the first call.
- An out-of-bounds `memory.copy`, `memory.fill` or `memory.init` traps with
  `memory access out of bounds` on every engine.
- `tests/fuzz_prog.py` writes to the table between calls through it, and every
  test compiles at the first call, except those of a new engine setting,
  `mixed`, that goes over from interpreter to code in the middle of a run.

## [3.13.0] — 2026-12-24

Requires NURL 0.106.0.

### Changed

- **Short `memory.copy` and `memory.fill` in tier 8** (AGORA-1728) are loads and
  stores of one width from both ends, up to 64 bytes; `rep movsb` and
  `rep stosb` take some thirty cycles to start and serve what is longer. All
  loads come before the first store, so a short copy may overlap itself
  without the bridge. NURL copies short strings: json_parse takes 0.93 of the
  time (its wasm module, ten times the work, least of 41 runs). The other rows
  do not change.

## [3.12.0] — 2026-12-24

Requires NURL 0.106.0.

### Changed

- **A `select` whose condition comes late is a branch** (AGORA-1722,
  `src/predict.nu`). A cmov waits for its condition. In a binary search the
  condition is the load at the address the last select chose, so every turn
  waited for a load; a branch is predicted, and the next load starts at once.
  Wasm gives a compiler no choice but `select`, so tier 8 decides: it times
  two turns of an innermost loop with every select waiting and with every one
  predicted, and branches where that shortens the path and the condition comes
  a quarter of a misprediction behind the values. It is the rule LLVM has for
  x86. Selects behind it on the same condition share the branch.

  User time against 3.11.0 at ten times the work, least of eleven runs:
  binary_search 0.91 (NURL), 0.99 (C), 0.80 (Rust). No other benchmark row
  runs such a loop.
- `NURL_NWASM_MID=8` keeps every select a cmov, for comparison.

## [3.11.0] — 2026-12-24

Requires NURL 0.106.0.

### Changed

- **A constant address takes no register** (AGORA-1722). A load or store at an
  address known when the function is compiled set a register to it, or to
  zero, to index the memory with; now it is part of the instruction.
- **A test of one bit above the low 32** is a `bt`, and a test against a mask
  no 32-bit immediate holds reads the mask from the constant pool; both loaded
  it into a register and made the `and` first.

  Instructions of generated code in the 25 benchmark rows against 3.10.0,
  the rows that changed by more than 0.4 %:

  | | NURL | C | Rust |
  | :-- | --: | --: | --: |
  | safe_record_array | 0.96 | 0.96 | 0.96 |
  | nbody | 1.00 | 0.96 | 1.00 |
  | payload_state_machine | 1.00 | 0.98 | 0.98 |
  | json_parse | 0.99 | 1.00 | 0.98 |

## [3.10.0] — 2026-12-24

Requires NURL 0.106.0.

### Changed

- **A byte swap written out by hand is one instruction** (AGORA-1721). Wasm
  has none, so a program that reads big-endian data shifts, masks and ors the
  bytes into place, some thirty instructions for eight of them. Tier 8 follows
  every byte of a value to the one it comes from, whatever the tree of shifts,
  rotates and masks, and makes a `bswap` where they turn out reversed. sha512
  spent 9 % of its time there: instructions of its generated code against
  3.9.0 are 0.91, 0.93 and 0.93 for NURL, C and Rust. No other benchmark row changes.
- `tests/fuzz_prog.py` writes such trees, near misses and moving sources among
  them.

## [3.9.0] — 2026-12-24

Requires NURL 0.106.0.

### Changed

- **A program starts faster** (AGORA-1719): tier 8 keeps its tables between
  functions. It used to allocate some 120 vectors for each function it
  compiled and grow them from nothing. Instructions outside generated code, 25
  benchmark rows against 3.8.0: 0.80 for NURL's modules, 0.88 for Rust's, 0.95
  for C's (geometric means); json_parse's 52 million are 43 million. The
  generated code is the same.

## [3.8.0] — 2026-12-24

Requires NURL 0.106.0.

### Changed

- **Tier 8's register allocator guesses how often each path is taken**
  (AGORA-1718). It knew how deep in loops a record sits, so a call on a rare
  path through a loop cost the common one its registers:
  `payload_state_machine` kept its loop counter in memory for a call made in
  1.4 % of the iterations. Now the shape of the code says how often a block
  runs (loops, ways out of them, calls, cold paths), stores and loads are
  weighed by it, and where paths meet, the block starts with the registers
  that cost the other ways in least to match. A value a loop reads again
  behind a call takes the register of one that only waits for the loop to end.

  Instructions of generated code in the 25 benchmark rows against 3.7.0; every
  row not named is within 1.5 %, none is above 1:

  | | NURL | C | Rust |
  | :-- | --: | --: | --: |
  | payload_state_machine | 0.98 | 0.93 | 0.90 |
  | captured_closure_queue | 0.97 | 1.00 | 0.96 |
  | csv_table_pipeline | 1.00 | 0.99 | 0.97 |
  | hash_join | 0.96 | 0.98 | 0.99 |
  | dynamic_method_mix | 0.98 | 1.00 | 1.00 |
  | geometric mean, all rows | 0.996 | 0.996 | 0.992 |

## [3.7.0] — 2026-12-24

Requires NURL 0.106.0.

### Changed

- **Fewer register copies in tier 8** (AGORA-1717). They were 13 % of the
  generated instructions, and a good part served nothing:
  - a rotate by a constant is `rorx` on an x86-64-v3 CPU, which does not
    overwrite its operand;
  - an `i32` is sign-extended where a global takes it, not where it is made,
    so the stack pointer of a function with a frame in linear memory indexes
    memory as it stands;
  - the base of a scaled address stays out of rbp and r13, which cost an
    instruction there;
  - a call's result is used where it is, in rax, by an instruction right
    behind the call, and a return value or a second argument is made there;
    an argument is extended as it moves into its register;
  - `br_table` needs two instructions less.

  Instructions of generated code in the 25 benchmark rows against 3.6.0; every
  row not named is within 1.5 %, none is above 1:

  | | NURL | C | Rust |
  | :-- | --: | --: | --: |
  | sha512 | 0.87 | 0.89 | 0.89 |
  | x25519 | 0.93 | 0.94 | 0.94 |
  | binary_search | 0.93 | 1.00 | 1.00 |
  | fib | 0.93 | 0.93 | 0.93 |
  | dynamic_method_mix | 0.94 | 0.93 | 0.93 |
  | payload_state_machine | 0.95 | 0.97 | 0.97 |
  | csv_table_pipeline | 1.00 | 0.97 | 0.92 |
  | poly1305 | 1.00 | 1.00 | 0.95 |
  | nbody | 1.00 | 1.00 | 0.96 |
  | captured_closure_queue | 0.98 | 0.98 | 0.96 |
  | json_parse | 0.98 | 0.98 | 0.97 |
  | blake2b | 0.98 | 0.98 | 0.98 |
  | chacha20 | 1.00 | 0.98 | 0.97 |
  | geometric mean, all rows | 0.978 | 0.982 | 0.975 |

## [3.6.0] — 2026-12-24

Requires NURL 0.106.0.

### Added

- **128-bit vectors** (AGORA-1709): all of `simd128`. A module with a vector
  instruction used to trap when it ran one. `src/simd.nu` computes them for the
  interpreter, `src/vec.nu` is their machine code for tier 8 on an x86-64-v3
  CPU (AVX2; `vpmullq` where it has AVX-512), and a `v128` lives in an xmm register, in calls and across
  branches too. Tier 7 leaves a function with vectors to the interpreter.

  The C and Rust benchmark programs built with `-msimd128`, 50 modules, user
  time against wasmtime with the module compiled ahead of time while nwasm
  compiles as it runs: geometric mean 0.94 (x25519 0.35, poly1305 0.42, matmul
  0.81; json_parse 1.34 in C and 1.66 in Rust, programs of 13 and 14 ms).
  Modules without vectors compile to the same code as before.
- `tests/run.sh` runs the official SIMD suite (25 476 assertions on each
  engine); `tests/fuzz_prog.py` writes programs with every vector instruction,
  and `tests/fuzz_diff.sh` has them too.

## [3.5.0] — 2026-12-24

Requires NURL 0.106.0.

### Added

- **A middle end for tier 8** (`src/mid.nu`, AGORA-1699). wasm has no
  instruction for a 64×64→128 multiply or for an addition with carry, and a
  function that returns 128 bits returns them through memory. Three passes
  give the machine back what it has:
  - the records of such a product become one `mulx` (`mul` without BMI2);
  - a load of what a store in the same block put there takes the value from
    its register; the store stays;
  - `x + (p < q)` on unsigned values becomes `adc`, and the comparison in
    front of it goes when the addition it asks about has just left the carry.

  Instructions of generated code in the 25 benchmark rows against 3.4.0; every
  row not named is within 1.5 %:

  | | NURL | C | Rust |
  | :-- | --: | --: | --: |
  | poly1305 | 0.53 | 0.48 | 0.53 |
  | x25519 | 0.58 | 0.59 | 0.59 |
  | matmul | 0.88 | 1.00 | 1.00 |
  | sieve | 0.95 | 0.95 | 1.00 |
  | captured_closure_queue | 0.97 | 1.00 | 1.00 |
  | dynamic_method_mix | 0.98 | 1.00 | 1.00 |
  | geometric mean, all rows | 0.943 | 0.948 | 0.954 |

### Changed

- An `i32` that a call returns, or that a global holds, is zero-extended when
  nobody reads its high half, as parameters and loads are: a pointer from
  `malloc` then indexes memory as it stands, instead of being copied for every
  access.
- `NURL_NWASM_MID=<mask>` leaves passes out, for comparison.
- `tests/fuzz_prog.py` makes such products, multi-word additions and loads
  behind stores, at addresses that wrap around 2^32 as well.

## [3.4.0] — 2026-12-24

Requires NURL 0.106.0.

### Changed

- **`call_indirect` passes its arguments in registers** (AGORA-1698). Tier 8
  compared the table entry's signature inline, but then called through memory:
  arguments into the window, the callee's wrapper loading them again, the
  result back the same way, and three registers restored on both sides. Every
  function index now has a descriptor, its signature's id beside its register
  entry, and the id is there only once the entry is. A call through the table
  is an index check, one comparison and `call [descriptor + 8]`, with
  arguments and result where a direct call has them.
- A call no longer passes the address of the caller's window. A
  register-argument function has nothing to look up there, so it pushes one
  register less.

  Instructions of generated code in the 25 benchmark rows against 3.3.0; every
  row not named is within 2 %:

  | | NURL | C | Rust |
  | :-- | --: | --: | --: |
  | dynamic_method_mix | 0.68 | 0.65 | 0.66 |
  | captured_closure_queue | 0.75 | 0.70 | 0.72 |
  | fib | 0.91 | 0.91 | 0.90 |
  | json_parse | 0.94 | 0.97 | 0.96 |
  | geometric mean, all rows | 0.967 | 0.963 | 0.964 |

## [3.3.0] — 2026-12-24

Requires NURL 0.106.0.

### Added

- **Modules are validated** (`src/validate.nu`, AGORA-1682). nwasm used to
  trust the operand stack of a function body, as code that a compiler wrote
  allows. Each body now goes through the specification's validation algorithm
  before it is predecoded for its first call, and one that is not valid traps:
  `invalid function 3: type mismatch (at byte 157)`. The generated code is the
  same as before; the start of a program costs 4 to 7 % more instructions, 0.6
  to 6 million in the benchmark rows.
- `nwasm validate <module.wasm>` checks a whole module and runs nothing.
- The official WebAssembly test suite is part of `tests/run.sh`
  (`tests/spec.py`): 1.0, 2.0 and the supported proposals, 46 920 assertions on
  each engine. `tests/fuzz_valid.py` compares the validator's verdict on random
  and mutated modules with that of `wasm-tools validate`.

### Fixed

- The decoder refuses what the specification calls malformed or invalid: the
  version, sections out of order, twice, or longer or shorter than their
  content, integers with too many bytes or bits, unknown value types, limits
  with a minimum above the maximum, indices of functions, types, tables and
  memories that do not exist, constant expressions of the wrong type, exports
  of the same name, names that are not UTF-8, a start function with parameters
  or results.
- A memory or a table declared with a maximum of 0 could grow: 0 was taken for
  "no maximum".
- A data section that ends inside a segment made the decoder stop with a panic
  instead of an error.
- A function that declares a run of more locals than its code has bytes left
  was refused (`bad local run length`), and one that declares fewer had them
  written out while decoding, called or not: a small module could name enough
  of them to exhaust the memory. They are counted now, and written out for a
  function that runs.

## [3.2.0] — 2026-12-24

Requires NURL 0.106.0.

### Changed

- **Tier 8 has a new register allocator** (`src/ra.nu`, AGORA-1642). The old
  one gave each value one place for its whole life, so a value that waits
  outside a loop held a register inside it, one the loop needs could live in
  memory throughout, and a value that lives across a bounds check's panic call
  was kept from the caller-saved registers by a call that never runs. Now
  every read and every write has a place of its own:
  - when registers run out, the value read again furthest from here leaves
    its register, and "furthest" follows the loops;
  - a path that ends in `unreachable` costs the hot path nothing;
  - a loop starts with what it ends with in registers: a loop that pushed
    something out is walked again with that in hand;
  - a value goes to memory once, behind its write or where it leaves its
    register, whichever is the colder place;
  - where two paths meet with different registers, the edge moves the
    difference together with its own values.

  Instructions of generated code in the benchmark rows against 3.1.8 (all 25
  for NURL and C, 17 for Rust):

  | module by | geometric mean | the rows that moved most |
  | :-- | --: | :-- |
  | NURL | 0.965 | chacha20 0.82, captured_closure_queue 0.87, packet_classifier 0.88, safe_record_array 0.88, blake2b 0.92, payload_state_machine 0.93, dynamic_method_mix 0.94, sha512 0.95 |
  | C | 0.961 | chacha20 0.79, blake2b 0.81, packet_classifier 0.88, payload_state_machine 0.91, captured_closure_queue 0.94, prefix_scan 0.94, matmul 0.94, dynamic_method_mix 0.95 |
  | Rust | 0.953 | chacha20 0.78, blake2b 0.84, packet_classifier 0.87, captured_closure_queue 0.93, json_parse 0.93, payload_state_machine 0.95 |

  Up: x25519 1.02 (NURL) and 1.04 (C), poly1305 1.02–1.03, nbody (NURL) 1.02,
  hash_join (Rust) 1.01.
- A cycle of register moves goes through rax, not through an xmm register and
  back, and the remainder of a division by a constant is a subtraction, not a
  negation and an addition.
- `NURL_NWASM_RJIT_TRACE=<fidx>` prints where every read and write of a
  function went, and the moves, loads and stores between its records.

## [3.1.9] — 2026-12-24

Requires NURL 0.106.0 (`nurl_stack_left`).

### Fixed

- **Recursion without end is a trap on every stack** (AGORA-1654). Generated
  code calls on the host's stack but checked only the slab its frames live in.
  A function whose frame is small beside what its entry pushes (no locals, or
  five values kept across the call), or one that calls through the table, ran
  out of stack first, and the process ended with a signal. The check now
  bounds both, and costs no instruction more: a frame takes at least as much
  of the slab as its entry pushes, and the slab is taken to be no longer than
  the stack that is left. Every version with a JIT is affected;
  `NURL_NWASM_JIT=0` avoids it.
- **Tier 8 could count a loop down forever.** `n = n - 1; br_if n` closes a
  loop on a value it has just changed. Where the value lived in memory and was
  read twice or more between its start and the loop, those reads shared a
  register, and the loop's own read shared it too: from the second turn on it
  read the count from before the loop. The compiler as a guest failed on
  `packages/nwasm/src/module.nu` with an out-of-bounds trap.

- **Tier 8 could reach memory below the guest's.** `i32.wrap_i64` of a
  constant from 2^31 up became a register holding it sign-extended where the
  compiler had noted it as zero-extended. Used as an address it named up to
  2 GiB below the linear memory, outside what the guard pages cover, for loads
  and stores, in a valid module. Compilers fold such constants; a module
  written for it could use it. 3.1.8 and earlier are affected;
  `NURL_NWASM_RJIT=0` avoids it.
- **Tier 8 trusted a table entry to be a function.** nwasm does not type-check
  bodies, and a module that is not valid can put any number into a table; tier
  8's inline `call_indirect` then looked past the end of its own tables. The
  number is compared with the count of functions now, in the place of the null
  test, and the call ends in the interpreter's trap (`call_indirect: bad type
  index`). 3.1.8 and earlier are affected; `NURL_NWASM_RJIT=0` avoids it.

### Changed

- `tests/fuzz_prog.py` counts loops down as well, and finds the above when its
  fix is taken out. `tests/fuzz_diff.sh` calls functions that take parameters,
  with values that find edges (four times as many calls that return a value),
  and a crash, a timeout or an error that is no trap never passes there
  either; until now it could compare two engines that had both failed to find
  the function. `tests/run.sh` runs `tests/stack_test.nu` under small stack
  limits and compiles this package's decoder with `nurlc.wasm`.

## [3.1.8] — 2026-12-23

Requires NURL 0.75.0.

### Fixed

- **Tier 8 lost a call's result when the result had no register.** A function
  with at most five parameters and one result returns it in rax and stores
  nothing. The caller moved rax into the result's register, but a result that
  lived in memory was never stored, and later reads found whatever the slot
  held. It takes more values waiting on the operand stack across calls than
  there are callee-saved registers. `nurlc.wasm` compiled small programs and
  failed on others with diagnostics about names that were empty (AGORA-1626).
- **Tier 8 read a one-parameter function's argument after overwriting it**, when
  the function has two results and a local that is read before it is written:
  the argument arrives in rdx, and the local's zero could take rdx first.
- **Tier 8 could compare a sum with itself, or with the wrong value.** A loop
  bound kept in memory and read through a borrowed register could share that
  register with the sum compared against it (3.1.3 fixed the same for a bound
  with a register of its own). `x = a + b` compared with `x` read the old `x`.
- **Tier 8 stored through its caller's frame pointer.** A function that needs
  no frame has no frame pointer of its own, but a loop condition that is a sum
  nobody else reads (`br_if` on `a + b < c`) was still stored to the function's
  frame home: into the caller's frame, or, when the runtime itself made the
  call, into its own memory. The sum now stays in its register. Every version
  since 2.1.0 is affected; `NURL_NWASM_RJIT=0` avoids it.
- **Tier 7 passed the memory size as the argument** of a one-parameter call
  whose argument it kept in r10.

### Added

- `tests/fuzz_prog.py`: random structured programs — functions that call each
  other with values waiting on the operand stack, counted loops over more live
  locals than registers, parallel copies, `br_table` with values, recursion,
  bulk memory, indirect calls — on every engine and the reference wasmtime.
  About 80 programs a second. It finds each of the above when its fix is taken
  out.
- `tests/run.sh`: every suite on every engine, both fuzzers, and `nurlc.wasm`
  compiling programs of the compiler's corpus, whose IR must be the native
  compiler's. The package's own workflow runs it when the package changes and
  every night.

## [3.1.7] — 2026-12-02

Requires NURL 0.75.0 (an `in` parameter on a foreign declaration).

### Fixed

- The C functions the runtime only reads a string from (`creat`, `unlink`, `nurl_tcp_connect`, `nurl_tcp_write_nowait`, …) declare it `in`, so a caller releases a temporary string it handed over instead of leaking it.

## [3.1.6] — 2026-11-20

### Fixed

- A trap's message is no longer freed by hand before the new one is made
  (`__trap`, `__trap_oob`, `__trap_named`): the `=` releases the old message
  once the new one exists, so a panic while the message is built leaves no
  emptied field behind. The compiler now refuses a hand free followed by
  another call before the refill (AGORA-929); a panic in the refill's own
  call is AGORA-939.

## [3.1.5] — 2026-11-16

### Fixed

- A decode error's message is no longer freed by hand before the new one is
  made (`__mod_err`): the `=` releases the old message once the new one
  exists, so a panic in between leaves no freed field behind.

## [3.1.4] — 2026-11-11

### Changed

- README: the link to the benchmark report points at the `bench-data`
  branch, where `bench/WASMRESULTS.md` is kept. No code changed; the
  registry's 3.1.3 carried the older README.

## [3.1.3] — 2026-10-20

- **Tier 8 could compare an add-compare-branch's sum against itself.** `ADDBRIFC` (`dst = s1 + s2; branch on dst cmp rhs`) writes `dst` before it reads `rhs`, but the allocator ended `rhs`'s live range at the read, so when that read was `rhs`'s last, `dst` could take its register: `lea rsi, [rdx+7]; cmp rsi, rsi`. The `rhs` web now lives to the write. Found by the wasm benchmark's correctness gate: x25519 compiled by NURL 0.73.0 printed a wrong checksum under nwasm (3.1.2, and 2.4.2 as well) — the bounds-checked little-endian u64 read over a `( Vec u )` lost its top byte. The interpreter and tier 7 were right; `NURL_NWASM_GUARD=0` avoided it only because tier 8 runs on guard-page memory alone. `tests/semantics_test.nu` holds the function (tests/wat/addbr_rhs.wat; fails before the fix). All 20 wasm benchmarks pass the gate, and a 300-module differential fuzz is clean.

## [3.1.2] — 2026-10-16

- The CLI reads an exported function's parameter and result types through `module_func_sig`, a safe accessor that returns the `FuncType` (copied) or F. Its `__param_ty` / `__result_ty_at` / `__result_count` took an opaque type pointer and stayed `unsafe`; they take the `?FuncType` now. The opaque-pointer `module_func_type`, which nothing else called, is gone (the interpreter keeps its internal `_module_func_type`). `unsafe` functions: main.nu 3 → 0, module.nu 3 → 2. Invoke mode prints the same results.

## [3.1.1] — 2026-10-15

- `unsafe` functions: interp.nu 95 → 90, module.nu 4 → 3 (the package: 102 → 96). `f32/f64.nearest` use the stdlib's `float_round_even` instead of declaring libm `rint` itself. `random_get` draws through the stdlib's `rand_bytes`, which fails closed. Block-type arities read their `FuncType` with `box_get`. `functype_eq` takes its two types by value. `__param_ty`, `__result_ty_at` and `__result_count` needed no `unsafe` at all. Suites are byte-identical under every engine, and interpreted `call_indirect` runs 0.15 % fewer instructions.

## [3.1.0] — 2026-10-15

- The WASI host state (descriptor table, captured output) is a `Locked WasiCtx` shared by an instance and every thread it spawns. Arguments and environment are a frozen, shared `Arc ArgEnv`, which a push replaces. Before, the WASI handlers reached the owning instance through a raw pointer, and two threads doing file I/O at once wrote one descriptor record unsynchronised. Now their calls take turns. The handlers change a descriptor in place with `vec_update` / `vec_apply` instead of `*WFd` casts, and `interp_set_preopen` is safe. `unsafe` functions in interp.nu: 125 → 95.
- Host calls got faster. An import's parameter and result counts are cached instead of looked up per call, the import record is read only to resolve it, and writes to the host's own stdout/stderr take no lock. 2M host calls: 1.24 G → 1.02 G instructions (−18 %). 1M `fd_write` calls: 2.63 G → 2.49 G (−5 %).
- All nine unit suites give byte-identical output under tier 8, tier 7 and the interpreter, and the four-thread wasi-threads program behaves as before.

## [3.0.0] — 2026-10-15

### Changed

- **Breaking:** an `Interp` is a `( Locked InterpImpl )`, and its public
  entry points run on the instance where it lives through
  `locked_update` / `locked_apply` — the closure takes it `inout`
  (new in NURL: closures with `inout` parameters). The value never moves,
  so the address the JIT and the call-out bridge hold stays put. 16 of
  the `interp_*` functions are no longer `unsafe` (src/interp.nu: 141 to
  125).
- **Breaking:** `interp_stack` (which lent the instance's own value stack
  for callers to push into) is replaced by `interp_stack_push`,
  `interp_stack_len` and `interp_stack_at`. `interp_trapmsg`,
  `interp_stdout_bytes` and `interp_stderr_bytes` return copies.
- `_module_func_type` takes the module record `inout` (by address): a
  by-value copy of it per import call showed up when the call was not
  inlined.

### Performance

- Host calls are 3.3x faster: an import is resolved to its dispatch
  number once per instance, where every call used to walk a chain of
  string compares. A module making 2 million WASI calls: 5.05 G
  instructions to 1.90 G, 450 ms to 135 ms.

## [2.6.0] — 2026-10-15

### Changed

- The interpreter passes its instance as `inout InterpImpl` instead of a
  `*InterpImpl`, and its predecoded functions and decoded module as
  `inout PFunc` / `inout ModuleImpl` (a `WFunc` by value): 51 `unsafe`
  functions fewer in src/interp.nu (192 to 141). An `inout` parameter is
  passed by address exactly as the raw pointer was (the IR is the same
  pointer argument), so the instance keeps the fixed address that the
  JIT and the call-out bridge hold. The public `interp_*` entry points are
  now the one place that turns the `Arc` into that address. What stays
  `unsafe` reads boxed records through `box_ptr`, reaches a thread's
  owner through a raw pointer, or touches linear memory or JIT code.
- The call-out bridge captures the instance's address rather than the
  instance.
- Every unit suite gives byte-identical output under tier 8, tier 7 and
  the interpreter. A four-thread wasi-threads program counts to 400000 as
  before. A program making 2 million host calls runs 5.055 G instructions
  against 5.047 G before (+0.2 %), wall time at parity.

## [2.5.0] — 2026-10-15

### Changed

- The module decoder is safe code: 33 `unsafe` functions in
  src/module.nu down to 4. The byte cursor `Wc` reads a `( Slice u )`
  of the image instead of a raw pointer. A module decodes into a plain
  `ModuleImpl` (the image stays out of it while the cursor reads it)
  that is then frozen in its `Arc`; the accessors read it through
  `arc_get`. Data segments are cut with `slice_to_vec`, and name and
  export lookups read their boxed records with `box_get`. What stays
  `unsafe` is what hands the interpreter raw pointers into the frozen
  module: `_Module_ptr`, `_module_func_type`, `module_func_type` and
  `functype_eq`.
- The interpreter keeps its `unsafe`. It is a JIT runtime: the instance
  has a fixed address that generated code and the call-out bridge
  capture, linear memory is a guard-page reservation shared by
  wasi-threads, and a thread reaches its owner's tables through a raw
  pointer under the atomics lock.
- Every unit suite (interp, wasi, mem, table, float, semantics,
  hardening, atomics, rjit_smoke) gives byte-identical output under
  tier 8, tier 7 (`NURL_NWASM_RJIT=0`) and the interpreter
  (`NURL_NWASM_JIT=0`).

## [2.4.2] — 2026-10-12

Requires NURL 0.73.0, in which a field written through a raw pointer
drops what it held, a mutable module global may own a `String`, a `Vec`
or a handle, and a foreign function may take an `inout` parameter.
The published 2.4.1 does not compile under it.

### Changed

- The host imports that return a string the runtime allocated
  (`nurl_tcp_local_addr`, `nurl_udp_local_addr`, the DNS resolvers)
  declare their result `→ sink s`, and the helper that copies one into
  the guest takes it over (`sink s`): nothing is freed by hand.
- A decoded module keeps its section records (types, functions,
  exports, data and element segments, imports, names) in `Box`es in its
  tables, where each was raw memory its `Drop` impl released by hand. The
  `Drop` impl is gone.
- An instance's file descriptors and its program arguments and
  environment are boxed records too; a closed descriptor is an empty box.
- The predecoder's open blocks, the CUDA argument blocks and the
  atomics lock are owned buffers, and a host string handed back to the
  guest is released by the `String` that adopts it.
- Fields replaced through a pointer drop what they held; the frees
  before each such store are gone.
- Nothing in the interpreter is allocated or released by hand any more:
  - a predecoded function record is a `Box` the instance owns
    (`pf_owned`; `pfuncs` keeps the raw lookup the hot path reads), and
    its compiled code goes with it (a `Drop` on the record);
  - a call frame is a `Box` its function's record keeps — the pool links
    the parked ones, and a frame left over by a trap goes back to the
    pool instead of being freed;
  - the JIT's slab, anchor block and call contexts are `Vec`s of the
    instance, and the call-out bridge's closure environment a small
    record that releases it;
  - a spawned thread's instance is an `Arc` the thread holds. It no longer
    copies its owner's memory, table, segment flags, argv and envp by
    handle (a copy it had to be careful never to drop): it reads them
    from the owner through `__host`, and owns only what is its own.
- The two guest programs that stress the shared heap (`heapstress`,
  `threadprobe`) count in a module global instead of a hand-allocated
  cell.

## [2.4.1] — 2026-10-11

Requires NURL 0.73.0, which allows `mem_forget`, `mem_take` and the
`rcbox` primitives only in `unsafe` code and reads a null library-handle
literal as raw memory. The published 2.4.0 does not compile under it.

### Changed

- `Interp` and `Module` keep their state in an `Arc` (stdlib/std/arc.nu)
  instead of an `rcbox`. The share and drop hooks are ordinary safe
  functions — the Arc does the counting — and so are the constructors that
  build one from a whole value; every copy is still the same state, and
  its last owner releases it.
- 2 fewer functions are `unsafe` than in 2.4.0.
- Its `--version` (or the version it reports) is read from `nurl.toml`
  with `( pkg_version )` instead of being written by hand, so it can no
  longer drift from the manifest.

## [2.4.0] — 2026-10-09

### Changed

- **A call to `__multi3` runs as the multiply it is.** Core wasm has no
  64×64→128 multiply, so every wasm32 toolchain lowers a 128-bit product —
  C's `unsigned __int128`, Rust's `u128`, NURL's `nurl_umulhi` /
  `nurl_mac_*` — to a call of compiler-rt's `__multi3(ret, a_lo, a_hi, b_lo,
  b_hi)`, which rebuilds the product from four 32×32 multiplies and stores it
  through `ret`. That function was 52 % of a Poly1305 module's run time. The
  predecoder now recognises the two `__multi3` bodies the toolchains link
  (LLVM's compiler-rt — zig cc and NURL modules — and Rust's
  compiler-builtins) by their exact bytes and signature, never by name, and
  predecodes a direct call to either into three multiplies, two adds, a new
  multiply-high record (`mul` on x86-64, in every tier) and the body's two
  stores in the order the body makes them, so a trap on the second leaves
  memory as the body would. Anything else stays a call.

  | Module (bench/, cycles) | before | after |
  |---|---:|---:|
  | poly1305 C / Rust / NURL | 794M / 877M / 771M | 416M / 419M / 441M |
  | x25519 C / Rust / NURL | 1375M / 1447M / 1325M | 724M / 731M / 715M |

  Checked on every tier against the reference wasmtime: 6561 edge-value
  128×128 products and 2M random ones from C and Rust, out-of-bounds stores
  in both store orders, and `tests/fuzz_diff.sh`.

- **A spilled value is read from the register it was just stored from.**
  Tier 8 computes a spilled web's definition in rax and stores it to the
  web's frame home; the next record, reading that web, loaded it straight
  back — a store and a store-forwarded reload, four or five cycles, on
  every link of the dependency chain. ChaCha20 and BLAKE2b update sixteen
  state words in place, more than there are registers, so their quarter
  rounds were made of such links. When nothing at all has been emitted
  since that store, and no label lies between (a branch target or a
  forward jump's landing forgets it), a read of the slot — a load, or the
  memory operand of an ALU op or `imul` — now takes rax instead. The store
  stays for later readers.

  | Module (bench/, cycles) | before | after | wasmtime |
  |---|---:|---:|---:|
  | chacha20 C / Rust / NURL | 254M / 261M / 230M | 203M / 206M / 178M | 196M / 209M / 167M |
  | blake2b C / Rust / NURL | 447M / 521M / 284M | 394M / 478M / 243M | 347M / 444M / 216M |

  Every other bench module runs within noise of before, and all 60 print
  what they printed.

- **`while (n != 0)` on a 64-bit counter is one branch.** LLVM spells it
  `i64.eqz; i32.eqz; br_if`, and the inner eqz was a record of its own:
  tier 8 materialised its 0/1 with `setcc` for the branch behind to test
  again — five instructions where `add -1; jne` is two. The predecoder now
  rewrites an `i32.eqz` of the eqz it just emitted into `ne x, 0` against
  the constant pool's zero; the compare-and-branch fusion folds that into
  the branch, and into the add in front of it. Every C module of the
  corpus has a dozen such loops, and NURL's have more.

- **Loop-carried by a copy is not loop-carried by a computation.** Tier 8
  ranks a web some loop writes eight times denser for a register, since a
  spilled one puts a store and a reload on its loop-carried chain. A
  SHA-2 round rotates eight words, six of them by plain copies (h = g,
  g = f, …): a delay line, whose spilled store has the rest of the round
  before the read that waits on it. The ranking could not tell those from
  the two words the round computes, and the scan spilled a and e — the
  round's critical path, a store and a reload per round on each. A copy
  of the previous iteration's value of another web (through any chain of
  copies), of a value from before the loop or of a constant now earns the
  ×8 only when a read of its destination sits within four records of the
  write.

- **A pointer parameter is zero-extended once, at the entry.** A memory
  access through an i32 parameter zero-extended it into rax first, every
  time, because the parameter arrived sign-extended — and a store whose
  value was in rax then had to reload it. A parameter whose high half no
  consumer reads is now zero-extended by the entry instead (a 32-bit load
  from the argument window, or `mov r32, r32` on the register entry, past
  the slab check, so the interpreter fallback never sees it), its web
  counts as zero-extended, and every access indexes `[r11 + reg + off]` as
  it stands.

  The three together (bench/, cycles, the other modules within noise, all
  60 printing what they printed):

  | Module | before | after | wasmtime |
  |---|---:|---:|---:|
  | sha512 C / Rust | 302M / 300M | 260M / 293M | 241M / 287M |
  | blake2b C / Rust | 390M / 473M | 365M / 451M | 347M / 444M |
  | bloom_filter C / Rust | 5.37G / 5.18G | 4.96G / 4.83G | 5.23G / 5.32G |
  | poly1305 NURL | 428M | 399M | 829M |
  | hash_join Rust | 18.0G | 17.5G | 20.2G |

  `tests/semantics_test.nu` covers the double eqz as a loop branch on a
  counter whose low half is zero, as br_if, select, if and a value, with
  its inner 0/1 tee'd into a local, and pointer parameters with and
  without a reader of their high half. `tests/fuzz_diff.sh` (400 modules)
  is clean and the `nurlc.wasm` self-compile is byte-identical to the
  native compiler.

Loops that walked a string with `nurl_str_get` — which measures the
string from its start on every call, so a scan is quadratic in the
string's length, and nurlc 0.72 warns about the shape — read through a
view measured once (`slice_of_str` + `slice_byte`). No change in
behaviour.

## [2.3.1] — 2026-10-09

Requires NURL 0.72.0, which draws the raw-memory boundary at every call:
only an `unsafe` function may call one taking or handing back a raw
pointer (`*T`), build a library handle (a `Slice`, a `Vec`, …) field by
field, or call a C primitive that reads as far as its caller says. The
published 2.3.0 does not compile under 0.72.0. The functions that do are
declared `unsafe`. No change in behaviour.

## [2.3.0] — 2026-10-07

Tier 8's register allocation gets smarter about what it spills. Nothing
outside the JIT's output changed. Requires NURL 0.71.0: the functions
that work with raw pointers are declared `unsafe`, as 0.71.0 requires.

### Changed

- **A spilled value's reads take a free register where they can.** The
  linear scan keeps a value in one place for its whole live range, so a
  long-lived one the hot code reads stays in its frame slot once shorter,
  denser values fill the registers somewhere along it. After allocation,
  every run of its reads with no write between, no branch into it from
  outside, and a register no other value holds across it (calls leave only
  the callee-saved ones) loads the slot once and reads the register.
- **A value a loop writes holds its register before one it only reads.**
  Spilled, the first puts a store and a store-forwarded reload on its own
  loop-carried chain every iteration; the second only reloads, early.
- **A loop's records weigh once, whatever its back edges.** Each `continue`
  multiplied the spill weight of the code it spans by eight again.
- **A wrap of a value already zero-extended is a plain copy.**
- **An i32 argument is sign-extended where it is passed**, not where it is
  made: the predecoded call records carry which callee parameters are i32,
  so a value whose only full-width reader is a call — an index passed to a
  bounds-check panic on a cold path, as in every Rust slice access — no
  longer pays a `movsxd` in the hot loop.

Cycles at `--scale 100` against precompiled wasmtime on an i7-5930K:
hash_join 1.16 / 0.97 / 0.91 → 1.10 / 0.94 / 0.89 of wasmtime (NURL / C /
Rust), binary_search.rs 1.03 → 0.93, nbody.rs 1.11 → 1.05, json_parse.c
0.91 → 0.81.

### Fixed

- **i32 arguments through `call_indirect` arrived zero-extended** in tier 8
  (since 2.1.0) when nothing else read the value's high half: a callee that
  widened the parameter read 2147483648 for −2147483648. The template tier
  and the interpreter were right. `tests/semantics_test.nu` gains 14 checks
  on wrapped i32 arguments through every call path (324 in all).

## [2.2.0] — 2026-10-07

Tier 8 closes most of what was left between it and Cranelift on
register-heavy code. Nothing outside the JIT's output changed: the CLI,
the library API and every result are the same.

### Changed

- **i64 arithmetic whose high half nobody reads runs in 32 bits.** The
  analysis that lets an i32 result skip its sign extension now reaches
  through the i64 ops whose low half depends only on their operands' low
  halves (+ − × & | ^, shl, the fused pairs of them); an op whose readers
  take only the low half — a wrap, a narrow store, an and with a mask below
  2^32 — gets the 32-bit instruction, whose result is zero-extended for
  free. The 32-bit LCG every benchmark draws from loses its mask from the
  loop-carried chain.
- **Unsigned > and <= read the carry flag alone.** `a >u b` compiled to
  `cmp a, b` + `cmova` / `seta`, which read CF and ZF — two flag groups, an
  extra uop per cmov / setcc on Intel. The compare exchanges its operands
  (or tests `a >=u k + 1` against a constant) so the consumer is `cmovb` /
  `setae`.
- **r9 is allocatable where globals stay out of loops.** A function that
  touched any global reserved r9 as their base for its whole body; when no
  global access sits inside a loop, the base is loaded where used instead.
- **No slow lea.** An rbp / r13 base takes a displacement byte even for 0,
  and base + index + displacement is Intel's 3-cycle lea: unscaled, base and
  index swap; scaled, the base is copied into the destination first.
- **A zero-extended address indexes memory as it stands** — no
  `mov eax, r32` before `[r11 + rax]` when the address's web provably has a
  clear high half (32-bit ALU results, zero-extending loads, compares,
  non-negative constants, copies of those).
- **AVX three-operand scalar floats** (`vaddsd x, a, b`) on x86-64-v3, so a
  result in a register of its own needs no copy of its first operand. FMA
  stays out: one rounding instead of two would change wasm's results.
  `NURL_NWASM_BMI2=0` keeps SSE.
- **eqz and and-tests fuse into flags**: an eqz feeding selects hands them
  its flags; `and x, k` read only by an eqz becomes `test x, imm32` or
  `bt x, b`; an add-and-branch on `== 0` / `!= 0` uses the add's own ZF; the
  fused pairs start from their first operand's register (`imul r, s, imm`,
  `lea r, [s + t]`).

Cycles at `--scale 100` against precompiled wasmtime on an i7-5930K:
sort_window 1.25 / 1.28 / 1.19 → 1.03 / 1.06 / 1.07 of wasmtime (NURL /
C / Rust), ring_write 0.94 → 0.87, histogram_bins 0.93 → 0.77, collatz
1.50 → 0.97, packet_classifier 1.10 → 0.90.

### Added

- `tests/semantics_test.nu`: 85 checks on narrowed arithmetic and unsigned
  compares (310 in all), every expectation from wasmtime.

## [2.1.0] — 2026-10-07

The JIT gets a second, optimizing tier, and the fuzzer that now reaches it
found three places where every engine disagreed with the specification.
The CLI and the library API are unchanged.

### Added

- **Tier 8: a register-allocating JIT** (`src/rjit.nu`), on by default on
  x86-64 wherever the template JIT runs (guard-page memory, or no memory at
  all). It lowers the same predecoded records as the template tier, but
  with their slot liveness solved, each slot's independent values split
  into webs, and those webs given registers by a linear scan that spills by
  use density: 12 GPRs and 14 xmm registers instead of a handful of pins
  over a memory frame. On top of that:
  - a register calling convention between tier-8 functions (up to five
    arguments in registers, the result in rax), frameless leaves, and
    direct `call rel32` links patched in as callees are compiled — all
    code lives in one address-space reservation so every link reaches;
  - integer division and remainder by a constant as shifts or a multiply
    by the reciprocal; `memory.copy` / `memory.fill` inline when in bounds;
  - a compare feeding the selects behind it, or a bit test / mask test
    feeding the branch behind it, as one flag-setting instruction;
  - BMI2 shifts and lzcnt/tzcnt on x86-64-v3 CPUs.
  `NURL_NWASM_RJIT=0` keeps the template tier; `NURL_NWASM_BMI2=0` keeps
  tier 8 on baseline x86-64; `NURL_NWASM_RJIT_DBG=1` reports a function
  tier 8 declined (and why) or compiled but could not install;
  `NURL_NWASM_RJIT_TRACE=<fidx>` prints a function's webs and where they
  went; `NURL_NWASM_PERFMAP=1` writes `/tmp/perf-<pid>.map` for `perf`.
- `tests/divconst_diff.sh`: every div/rem opcode against ~45 constant
  divisors per width, all engines against the reference wasmtime.

### Fixed

- `i32.reinterpret_f32` left the f32's bits zero-extended in the slot, in
  every engine. Every i32 a slot holds is sign-extended — the predecoder
  drops `i64.extend_i32_s` on the strength of it — so a negative pattern
  reinterpreted and widened came out positive. `f32.reinterpret_i32` now
  zero-extends, matching every other f32 slot.
- Declared `externref` / `funcref` locals started out 0 instead of null,
  in every engine, so `ref.is_null` of a fresh local was false.
- The template JIT's overflow stub returned without the result in rax.
- The fuzz harness (`tests/fuzz_diff.sh`) also runs the template tier, and
  skips exports whose names a CLI would read as an option.

## [2.0.0] — 2026-10-03

Nothing is released by hand any more: `Module` and `Interp` free themselves.
The `nwasm` CLI (`nwasm run …`, its flags, output and exit codes) is
unchanged; the major version is for the embedding library API below.

### Changed (breaking)

- `module_decode` returns a `Module` and `interp_new` an `Interp` — library
  handles over an rcbox (NURL's `stdlib/core/rcbox.nu`) instead of `*Module` /
  `*Interp` pointers (`: *Module m ( module_decode b )` →
  `: Module m ( module_decode b )`). Every function that took the pointer
  (`interp_*`, `exec_func`, `module_export_func`, `module_export_global`,
  `module_func_name`, `module_func_type`) takes the handle. Every copy (a
  struct field, a `Vec` element, `Module_share` / `Interp_share`) is the same
  module or instance, and the last owner releases it: the section records,
  the linear memory and its guard reservation, predecoded and JIT-compiled
  bodies, open guest sockets, and the instance's threads (joined first).
  `module_free` / `interp_free` are optional early releases.
- Fields are no longer reachable through the handle; read them through the
  new accessors `module_ok`, `module_err`, `module_num_import_funcs`,
  `interp_stack` (push an invoked export's arguments, read its results),
  `interp_trapmsg`, `interp_exit_code`, `interp_set_fuel`.
- `module_decode` takes its byte vector as a `sink` (it always kept it as the
  module image; now the signature says so).
- The byte cursor `Wc` is a plain value (`: ~ Wc c ( wc_new bytes )`, and the
  `wc_*` readers take it `inout`) instead of a `*Wc` heap block; `wc_free`
  has nothing left to do.
- `interp_thread_new` is removed from the public API (wasi-threads spawn their
  instance internally).

### Fixed

- An `Interp` holds a share of its `Module`, so the module can no longer be
  released under a live instance.
- A spawned wasi-thread's instance starts zeroed (its memory base selector and
  JIT state were read uninitialised), and its start closure is no longer kept
  in a hand-freed holder — the runtime runs the thread on its own copy.

### Performance

- Instruction counts (`perf stat -e instructions:u`, JIT and interpreter, the
  bench corpus plus nurlc.wasm compiling json_parse.nu) are unchanged to
  −0.1 %.

Requires NURL 0.69.0.

## 1.0.11

The interpreter keeps its own copy of a coroutine's closure environment and drops it with `nurl_closure_drop` (NURL 0.67.0 closure ownership, #1141).

## 1.0.10

`--version` reported 1.0.8 while the manifest said 1.0.9.

The string is a literal in the source and nothing derives it from `nurl.toml`,
so the bump to 1.0.9 moved one and not the other. A published version cannot be
replaced, only superseded — which is what this is.

## 1.0.9

`interp_free`, `module_free`, `wc_free` and 4 more now take a **`sink`** parameter.

The compiler-ownership hardening in toolchain 0.65.0 (#1107) reached these
signatures: a free function must consume the handle it releases, so the
checker can prove the caller cannot use it again. The change landed in the
monorepo at the time and this package was never republished, so the registry
has been serving 1.0.8 with different source ever since. That is what this
release closes.

For a caller the effect is the ownership rule, not the call: the value is
gone after the free, and using it again is now a compile error instead of a
use-after-free. Code that already treated it that way needs no edit.

It also carries the write-deadline and nonblocking socket declarations that
came with toolchain 0.65.0: absolute TCP/TLS write deadlines, prepared
nonblocking writes and reads, and combined read/write readiness.
