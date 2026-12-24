# riscv-emulator: a RISC-V emulator in pure NURL

A library that makes RV64 machines and runs them, and a command that runs
static RV64 Linux programs. No C, no assembler, no external runtime.

```
nurlpkg install riscv-emulator
riscv-emulator ./program arg1 arg2
riscv-emulator --count ./program        # also print the instructions retired
riscv-emulator --fuel 1000000 ./program # stop after a million of them
riscv-emulator --env TERM --env LANG=C ./program
```

The program sees no environment but what `--env` gives it: `NAME=VALUE`, or
`NAME` for the value it has here.

The exit status is the program's own. When the program faults it is 128 plus
the number of the signal Linux would have sent, 124 when the fuel runs out,
126 when the file cannot be loaded.

## What runs

- RV64I: the base integer instruction set.
- User mode, with the system calls `write`, `writev`, `brk`, `exit` and
  `exit_group`. Any other call answers `ENOSYS` and is named on standard
  error when the program ends.
- Statically linked ELF files, position-independent ones included.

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
| `( mem_map m va len prot )` → `b` | map zeroed pages with `PG_R`, `PG_W`, `PG_X`; `mem_unmap` and `mem_protect` are its companions |
| `( mem_write m va bytes force )`, `( mem_read m va n out )` → `b` | copy between the host and the guest |
| `( reg_get m r )`, `( reg_set m r x )`, `( reg_pc m )`, `( reg_pc_set m pc )` | the hart's state |
| `( machine_run m limit )` → `i` | run until `limit` instructions have retired or the machine needs its host, and say why: `STOP_LIMIT`, `STOP_ECALL`, `STOP_EBREAK`, `STOP_TRAP` |
| `( trap_cause m )`, `( trap_value m )` | which exception it was; pc is the faulting instruction's |
| `( machine_retired m )` → `i` | instructions retired so far |
| `( proc_new m output )` → `Proc` | the same machine as a Linux process; `output fd bytes` is called with what it writes, on the thread that runs the machine, and returns how much was taken. `( host_output )` is the host's own standard output and error; a host that uses it on a pipe calls `( host_outlives_pipes )` once, or a reader that goes away ends it with SIGPIPE |
| `( proc_load p elf argv envp )`, `( proc_run p limit )` | load a program, once, into a machine with nothing mapped; run it. A file that is no program for the machine leaves it as it was, a program with no room left for its stack does not |
| `( disasm raw pc )`, `( encode op rd rs1 rs2 imm )` | one instruction as text, and back into bits |

A run is deterministic: the same machine and the same input give the same
instruction count and the same state, however the run is cut into pieces.

## How it is built

`isa/rv64gc.isa` is the only place where an instruction is written down:
its encoding, operands, class, and the expression it computes.
`tools/gen.nu` generates `src/gen/` from it, which holds the operation
numbers, the decoder, the tables of the disassembler and the test
generator, and the interpreter's loop. [docs/ISA_TABLE.md](docs/ISA_TABLE.md)
describes the table and how to add an instruction.

The interpreter keeps a record per instruction address of every page it has
run from, so finding the code for any address is an index, whatever has run
before. Guest memory is reached through a software TLB. A page that holds
decoded code has no entry in it for stores, which is how a program that
modifies itself is noticed without cost to any other page.

Everything that touches raw memory is in `src/raw.nu`: two kinds of block
whose accessors mask the index into the block, so no guest value can reach
outside. The rest is safe NURL.

## Tests

```
tests/run.sh             # everything
NURL_SAN=1 tests/run.sh  # under AddressSanitizer and UBSan
```

The tests cover exact traps, instruction limits, self-modifying code and
hostile ELF files, and run random programs made from the instruction table.
What `qemu-riscv64` prints for 200 of those is recorded; where it is
installed, new ones are compared as well.
