# riscv-emulator: a RISC-V emulator in pure NURL

A library that makes RV64 machines and runs them, and a command that runs
static RV64 Linux programs, and kernels on a whole machine. On x86-64 it
translates to machine code; the interpreter behind it runs anywhere. No C, no
assembler, no external runtime.

```
nurlpkg install riscv-emulator
riscv-emulator ./program arg1 arg2
riscv-emulator --count ./program        # also print the instructions retired
riscv-emulator --fuel 1000000 ./program # stop after a million of them
riscv-emulator --env TERM --env LANG=C ./program
riscv-emulator --dir data ./program data/in.json
riscv-emulator --deterministic ./program
riscv-emulator --interpret ./program    # translate nothing
riscv-emulator --stats ./program        # say what was translated
riscv-emulator -M virt -nographic -kernel vmlinux   # a whole machine
```

The program reads the standard input the command was started with. It sees no
environment but what `--env` gives it: `NAME=VALUE`, or
`NAME` for the value it has here. It can open files for reading, and only
those that lie under a `--dir`. A name has to lead there by its text, or the
host does not even look for it; and what counts then is where the opened file
is, after links have been followed. Files about the host's processes (`/proc`)
stay shut whatever was given, for one of them is the emulator's memory; and no
file yields more bytes than the host says it is long, so where such files are
mounted in another place they are empty. All that holds against the program, not
against others on the host who may rename or replace the directory while it
runs. A file it maps is a copy of what the file held then. `--dir` takes a host
whose paths begin with `/`. With
`--deterministic` its clocks count its instructions and its random bytes come
from a fixed seed, in place of the host's: for tests, not for a program that
keeps secrets.

`--fuel` counts instructions, not time: a program that sleeps, waits for its
input or reads a file uses none while it does. Under `--deterministic` it does
not sleep. A file is read on the thread that runs the machine and takes as
long as its storage does, so a `--dir` on a network mount that may hang can
hold the emulator up; a host that must not wait gives the machine a thread of
its own.

The exit status is the program's own. When the program faults it is 128 plus
the number of the signal Linux would have sent, 124 when the fuel runs out,
126 when the file cannot be loaded or a `--dir` is none, 2 when an option is
wrong.

## What runs

- RV64GC: the base integer instructions with M, A, F, D, C, Zicsr and
  Zifencei. Floating point follows IEEE 754 as RISC-V specifies it: all five
  rounding modes, exact flags, canonical NaNs, boxed single precision.
- User mode, for programs statically linked against glibc, musl or nothing:
  memory mapping, standard streams, files for reading, clocks, random
  bytes. A system call that is missing answers `ENOSYS`, and when the
  program ends the first 64 different ones are named on standard error.
- One thread. `clone` is missing, and no handler of a signal is ever run. A
  fault ends the program, and so does a signal that it sends itself, unless it
  ignores that signal or Linux would do nothing about it, as with SIGCHLD.
- A whole machine, laid out as QEMU's "virt" board, for kernels and
  firmware: machine, supervisor and user mode, Sv39, interrupts, a serial
  port, virtio entropy and network. [docs/MACHINE.md](docs/MACHINE.md) says
  exactly what it has. One hart.

An instruction outside this list raises the illegal-instruction exception.

## As a library

```nurl
$ `deps/riscv-emulator/src/riscv_emulator.nu`
```

A machine is a struct of handles: passing it passes the machine, and any
number of them live in one process and share nothing.

| Call | |
| --- | --- |
| `( machine_new bits max_pages )` → `Machine` | an empty address space of 2^bits bytes, in which at most `max_pages` pages may be mapped |
| `( machine_jit m )` → `b` | have it run generated code; asked for before anything is mapped. F where there is none to be had, and the interpreter runs the same programs with the same results |
| `( mem_map m va len prot )` → `b` | map zeroed pages with `PG_R`, `PG_W`, `PG_X`; what may be written or run may be read, too. `mem_unmap` and `mem_protect` are its companions |
| `( mem_write m va bytes force )`, `( mem_read m va n out )` → `b` | copy between the host and the guest |
| `( reg_get m r )`, `( reg_set m r x )`, `( reg_pc m )`, `( reg_pc_set m pc )` | the hart's state |
| `( machine_run m limit )` → `i` | run until `limit` instructions have retired or the machine needs its host, and say why: `STOP_LIMIT`, `STOP_ECALL`, `STOP_EBREAK`, `STOP_TRAP` |
| `( trap_cause m )`, `( trap_value m )` | which exception it was; pc is the faulting instruction's |
| `( machine_retired m )` → `i` | instructions retired so far |
| `( proc_new m input output )` → `Proc` | the same machine as a Linux process; `input n out` appends up to n bytes to `out` when it reads its standard input and returns how many, 0 at the end; `output fd bytes` is called with what it writes and returns how much was taken. Either may return a negative Linux error number, and both run on the thread that runs the machine. `( host_input )` and `( host_output )` are the host's own streams; a host that uses them on a pipe calls `( host_outlives_pipes )` once, or a reader that goes away ends it with SIGPIPE |
| `( proc_load p elf argv envp )`, `( proc_run p limit )` | load a program, once, into a machine with nothing mapped; run it. A file that is no program for the machine leaves it as it was, a program with no room left for its stack does not |
| `( disasm raw pc )`, `( encode op rd rs1 rs2 imm )` | one instruction as text, and back into bits |

A machine is deterministic: from the same state it reaches the same state after
the same number of instructions, however the run is cut into pieces. A process
adds what its system calls answer. Its clocks and random bytes are the host's;
after `( proc_deterministic p )`, called before `proc_load`, its clocks count
instructions and the bytes come from a fixed seed, which is for tests and never
for a program that keeps secrets.

## Speed

The 25 programs of `tests/bench/`, built by one compiler for RV64GC and for
x86-64, each in its baseline instruction set: the processor time of whole
runs, translation included, as a multiple of the native program's. "Short" is a
few hundredths of a second natively, where translating counts for something;
"long" is ten times the work.

| | short | QEMU 8.2.2 | long | QEMU 8.2.2 |
| --- | ---: | ---: | ---: | ---: |
| **geometric mean** | **1.54** | 2.82 | **1.41** | 2.64 |
| lcg | 1.05 | 1.14 | 1.03 | 1.04 |
| packet_classifier | 1.78 | 2.59 | 1.71 | 2.59 |
| ring_write | 1.03 | 1.29 | 0.91 | 1.07 |
| histogram_bins | 1.10 | 1.46 | 0.99 | 1.30 |
| prefix_scan | 1.20 | 1.30 | 1.06 | 1.09 |
| binary_search | 1.33 | 2.40 | 1.28 | 2.16 |
| sort_window | 1.41 | 2.51 | 1.21 | 2.14 |
| bloom_filter | 1.29 | 1.66 | 1.07 | 1.26 |
| hash_join | 1.91 | 3.70 | 1.79 | 3.60 |
| sieve | 1.18 | 1.83 | 1.19 | 1.67 |
| fib | 1.77 | 13.20 | 1.93 | 15.41 |
| collatz | 1.63 | 2.82 | 1.41 | 2.52 |
| matmul | 1.10 | 2.16 | 0.90 | 2.12 |
| json_parse | 3.21 | 7.40 | 2.21 | 7.06 |
| nbody | 1.61 | 17.78 | 1.44 | 18.17 |
| safe_record_array | 1.36 | 1.72 | 1.35 | 1.70 |
| payload_state_machine | 1.57 | 1.69 | 1.41 | 1.62 |
| captured_closure_queue | 1.52 | 3.31 | 1.57 | 3.55 |
| dynamic_method_mix | 1.58 | 4.47 | 1.67 | 4.60 |
| csv_table_pipeline | 1.82 | 2.57 | 1.57 | 2.25 |
| chacha20 | 1.74 | 2.07 | 1.69 | 1.91 |
| poly1305 | 2.05 | 6.12 | 1.93 | 5.79 |
| blake2b | 1.50 | 2.53 | 1.37 | 2.34 |
| sha512 | 1.55 | 2.58 | 1.40 | 2.47 |
| x25519 | 2.76 | 3.74 | 2.27 | 3.52 |

QEMU's translator takes longer for each of them, if little where all wait for
one chain of products (prefix_scan). With `--interpret` they take 16.1
times the native time (short runs, at worst 40.9, poly1305), 0.64 times what
they take Spike and 1.72 times what they take libriscv's interpreter.

Measured on a Xeon at 2.1 GHz, the least of several runs that took turns:

```
tests/gate/race.py EMULATOR --runs 7
tests/gate/race.py EMULATOR --runs 5 --scale 10
tests/gate/race.py EMULATOR --runs 3 --interpret --also "spike=spike --isa=rv64gc pk" --also "libriscv=rvlinux -s -P"
```

## How it is built

`isa/rv64gc.isa` is the only place where an instruction is written down:
its encoding, operands, class, and the expression it computes.
`tools/gen.nu` generates `src/gen/` from it, which holds the operation
numbers, the decoder, the tables of the disassembler and the test
generator, and the interpreter's loop. [docs/ISA_TABLE.md](docs/ISA_TABLE.md)
describes the table and how to add an instruction.

[docs/JIT.md](docs/JIT.md) describes the translator.

The interpreter keeps a record per instruction address of every page it has
run from, so finding the code for any address is an index, whatever has run
before. Guest memory is reached through a software TLB. A page that holds
decoded code has no entry in it for stores, which is how a program that
modifies itself is noticed without cost to any other page.

Everything that touches raw memory is in `src/raw.nu`, blocks whose
accessors mask the index so that no guest value can reach outside, and in
`src/jit/native.nu` and `src/jit/jit.nu`, where generated code is let loose
on a machine; the pages it lives in are the package `x64`'s. `src/host.nu` has the calls that
read and write the host's standard streams. The rest is safe NURL.

## Tests

```
tests/run.sh             # all but riscv-tests; skips what zig or QEMU is missing for
NURL_SAN=1 tests/run.sh  # under AddressSanitizer and UBSan, with less to do
tests/riscv_tests.sh EMULATOR CHECKOUT   # riscv-tests' user-level suites
tests/calls.sh COMMAND...                # what odd system calls answer
tests/riscv_tests_bare.sh RUNNER CHECKOUT   # those and the privileged ones, on a machine
tests/act.sh CHECKOUT RUNNER             # the official architecture tests
tests/gate/gate.py EMULATOR              # host instructions per guest instruction
```

The tests cover exact traps, instruction limits, self-modifying code and
hostile ELF files, run the C programs of `tests/bench/`, and run
random programs made from the instruction table. Generated code runs beside
the interpreter in lockstep, over random programs with functions, loops,
faults and code that rewrites itself, and is entered at any instruction with
anything in the registers. Every rule by which the translator leaves out the
check of an address is held against the values that try it hardest. What
`qemu-riscv64` prints for the programs and for 200 random ones is recorded;
where it is installed, new random programs are compared as well.

What 28000 system calls with right and wrong arguments answer is recorded
from a Linux kernel on x86-64: the same program, `tests/calls.c`, runs there
and on the emulator.

The whole machine is tested the same way: random programs change page
tables, modes, SUM and MXR, trap and rewrite themselves, on both engines in
lockstep with memory and control registers compared, and against
`qemu-system-riscv64`. There, too, random programs are entered at any
instruction with anything in the registers. The devices are driven with broken
queues, bent frames and any value in any register.

Under the sanitizers there is no generated code, for they and the guard areas
want the same addresses: the interpreter runs everything, and the translator
is run without its code being used. Three of the 25 programs run, and the
recorded random programs at low addresses. A process has a small address space
there, in which some lengths are out of reach: the groups `c` (clocks, and
`getrandom`, `prlimit64`, `sched_getaffinity` and `ioctl`) and `f` (files) of
`tests/calls.c` are run, but their answers are not compared. The groups for
futex, signals, `kill`, memory and mapped files are.
