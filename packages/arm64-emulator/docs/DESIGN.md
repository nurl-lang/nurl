# How arm64-emulator is built

| File | Holds |
| --- | --- |
| `src/cpu.nu` | registers, flags, vector registers, and what a thread waits for |
| `src/mem.nu` | the guest's memory, and the two devices of system mode |
| `src/interp.nu` | the interpreter |
| `src/fpu.nu`, `src/fpexec.nu` | floating point: the arithmetic on bit patterns, and the instructions |
| `src/vecint.nu` | integer operations on vectors that `interp.nu` does not have |
| `src/elf.nu`, `src/load.nu`, `src/stack.nu` | the ELF loader, loading a program with its interpreter, the first stack |
| `src/linux.nu` | the system calls |
| `src/files.nu` | open files and mapped ones |
| `src/room.nu` | which addresses are free for mappings |
| `src/signal.nu` | signals |
| `src/guestfs.nu` | paths of the guest and paths of the host |
| `src/machine.nu` | a process: its threads, files and pipes, and which thread is next |
| `src/system.nu` | the processes, and which one is next |
| `src/main.nu` | the command |

## Memory is one vector

A guest address is an offset into one zeroed `( Vec u )`. Every access is
checked against its length. The first one outside is recorded in the machine
with its address, reads as 0 and stops the machine after the instruction. That
takes no `unsafe`, and costs the address space: the program, its heap, its
mappings and its stacks have to fit in `--mem`. `fork` copies the window.

From the bottom: the program at its own addresses, the heap (`brk`) after it;
from the top: 1 MiB of stack, the dynamic loader, and mappings downwards. A new
mapping takes the highest stretch that was given back and is large enough. It is
zeroed even where an older one has been, and so is the end of a file's
last page. The dynamic loader relies on both for a library's `.bss`.

## The interpreter

It fetches a word and looks it up in a cache of decoded words, which is keyed by
the word itself, so code that changes needs no care. On a miss `a64_decode` gives
the operation's number and `op_group` the executor for it. Both pick by ranges of
numbers, and operations are numbered by their row in `isa/a64.isa`, so **a new row
goes at the end of the table**.

The later rows name whole classes (`fp.two`, `one.3same`), and their executors take
the word apart. An operation on one lane is done as the vector operation, whose
first lane is kept. An executor that does not know a word says so before it
has changed anything.

Rules that hold for every operation:

- Register 31 is the stack pointer or zero, depending on the instruction.
  `cpu.nu` has a pair of functions for either, and the operation chooses.
- An operation on vectors reads its sources before it writes, since the
  destination may be one of them. `tests/guests/vechazard.s` fails when one does
  not.
- With Q = 0 the upper half of the destination becomes zero. Loading a single
  lane is the exception and keeps it.
- NURL's `/` panics on a division by zero and on the smallest number by -1.
  A64 defines both, so they are handled before it.

## Floating point

The host's unit does the arithmetic, on values that `stdlib/std/floatbits.nu` turns
from bits and back. `fpu.nu` adds what A64 says more closely than IEEE 754: which NaN
comes out, the sign of a zero, what a conversion gives for a value that does not
fit, and the estimates bit by bit. A fused multiply-add needs one rounding, and the
C library's is a foreign function; so binary32 goes by way of binary64 with
the sum rounded to odd, binary64 by error-free sums (Boldo and Melquiond), and in
128-bit integers where those could overflow.

The conversions of `floatbits.nu` and `nurl_errno_get` for sockets are the foreign
functions the package calls directly beside printing; `tests/safety.sh` holds the
list.

## Dynamic programs

The emulator relocates nothing. It loads the program and the interpreter that
`PT_INTERP` names, found under `--root`, passes the addresses of both on the
stack (`AT_PHDR`, `AT_ENTRY`, `AT_BASE`), and starts the interpreter.

`AT_HWCAP` is 0, so glibc takes its general routines, and `ldaxr` and `stlxr`
for atomics. Announcing an extension means implementing what glibc then uses.

## Threads and processes

All of it runs on one thread of the host. A guest's thread runs until it blocks
or ends, or for 50,000 instructions when others wait. A switch takes away the
mark of a load-exclusive, so the store that was to follow fails and is tried again. A call that has to wait sets the program counter back to its `svc` and
parks the thread; when what it waits for may have changed, the call is made
again from the start. So a call that parks **must leave its argument registers
as they were**, the result register among them.

`fork` makes a second machine. What processes share (pipes, open files with their
locks, the process table) lies behind handles that both hold. When nothing can
run, no timer is due and no connection is awaited, the machine stops with
`all threads blocked`.

A signal waits in the process or in a thread. After a system call, at the end of a
turn, and before a process gets one, `signals_deliver` finds a thread that does not
block it and builds the frame Linux would. A call that waited is made again or
answers `EINTR`, as `SA_RESTART` says.

Connections are the host's. A guest that waits for one polls it, and other
threads run meanwhile.

## Files

The content of an open file is held once for all descriptors of all processes, and
each `open` has its position, which `dup` and `fork` share. What is appended goes to
the host at once; other changes when the file is closed or synced, or before the
host is asked about names. `fsync` also waits for the storage.

When the host does not take a change, `write`, `close` or `fsync` answers `EIO`
and the content is kept and tried again; only an append or a change of length
that is refused on the spot is undone, since the guest will repeat it. What still
cannot be written when the program ends is reported, and the exit status is then
not 0. A change that is not an append writes the file again from its start, as an
editor does: when the host fails in the middle of that, the file there is in
pieces until a later attempt succeeds.

Memory mapped shared is a copy, too. At those same moments, and around every
`write`, it is compared with what it held the last time: the bytes that differ go
to the file, and what is new in the file comes to every mapping of it. A byte
written with the value it had cannot be told from one that was not written, so when
two mappings of one place are written between two calls, the write that changed the
byte wins, not the last. Two processes see each other's writes when each of them
makes such a call, not before.

Standard input is read a line at a time, for a program at a terminal.

## Paths

`guestfs.nu` walks a path one name at a time and asks the host about each without
following links. A link's target is read and walked as a path of the guest, from
the guest's root when it is absolute. After 40 links it answers `ELOOP`. `/tmp`
and `/home/guest` lead to their own directories, each with the same walk. The
three directories themselves are resolved once, when they are given.

## Compared with QEMU

The reference is `qemu-aarch64` 8.2.2, started with an empty environment on both
sides, for the guest gets the host's. Where the architecture leaves a choice the
emulator does as QEMU does: `ctr_el0`, `midr_el1`, blocks of 512 bytes for
`dc zva`, and the size `sched_getaffinity` answers.

`tests/fuzz.py` sets registers, flags and memory at random, runs an instruction, and
compares all of them. It takes its instructions from the table, so a new row is
tested as soon as it is there: `tests/fuzz.py --rows NAME --per-row 200`. For what
an instruction does to control flow, write a guest program in `tests/guests/`; its
output under QEMU goes to `tests/expected/`. No code of other projects goes into
those programs.

## Next

- A translator to x86-64 with the [`x64`](../../x64/README.md) package, as
  `riscv-emulator` has.
- epoll and listening sockets, for servers.
