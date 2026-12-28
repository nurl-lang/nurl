# arm64-emulator: an AArch64 emulator in pure NURL

A library that makes A64 machines and runs them, and a command that runs
AArch64 Linux programs, static or dynamically linked, and bare-metal flat
binaries. It interprets; there is no translator yet. The instructions come from
the table of the [`a64`](../a64/README.md) package. No C, no assembler, no
`unsafe`.

```
nurlpkg install arm64-emulator
arm64-emulator ./program arg1 arg2
arm64-emulator --fuel 1000000 ./program      # stop after a million instructions
arm64-emulator --mem 512 ./program           # a window of 512 MiB, 64 by default
arm64-emulator --stats ./program             # say how many instructions ran
arm64-emulator --strace ./program            # log the system calls and refused instructions
arm64-emulator --trace ./program             # log every instruction
arm64-emulator --root rootfs rootfs/bin/app  # a dynamically linked program
arm64-emulator --root rootfs --tmp t --home h rootfs/bin/app
arm64-emulator --net --env API_KEY ./program  # a connection, and one variable more
arm64-emulator --system kernel.bin           # bare metal, loaded at 0x80000
arm64-emulator --system --load 0x100000 kernel.bin
```

The program reads the standard input the command was started with. The exit
status is the program's own, or 128 plus the number of the signal that ended it. When the machine stops for another reason
(the fuel is used up, a memory fault, an instruction it does not know, every
thread blocked) the reason goes to standard error and the status is 1; a wrong
option gives 2. The fuel is 100 million instructions unless `--fuel` says
otherwise.

## What the program can reach

A program gets what it is given and nothing else. By default that is its
arguments, the standard streams and a few variables.

- **Environment**: `PATH`, `HOME`, `TERM`, `TZ`, and what sets the language (`LANG`,
  `LANGUAGE`, `LC_ALL` and its kind).
  `--env NAME` passes another one, `--env NAME=VALUE` one with that value.
- **Network**: none. With `--net` it may open TCP connections to anywhere the host
  can, the host itself and its local network included.
- **Processes**: 64 at a time, each with up to `--mem` of memory.

**Files**: none, without a directory:

- `--root DIR` is the guest's `/`, for reading only.
- `--tmp DIR` is its `/tmp`, for reading and writing.
- `--home DIR` is its home, `/home/guest`, for reading and writing, and `HOME`
  says so.

A path is resolved one name at a time in the guest's view, links included, so
neither `..` nor a link leads out of the directory. `/proc`, `/sys` and other
filesystems that show the kernel's state are never there. A directory that can be written must not hold another one that is given,
for the program could put a link in its place; the emulator refuses to start then.
Lying in the read-only `--root` is fine. A file that is no longer the one that was
opened is not written to.

What this does not cover:

- Others on the host who change the directories while the program runs.
- Links the program leaves behind in `--tmp` and `--home`. They cannot lead the
  program out, but they can lead you: look before you follow them.
- Disk space, and the memory open files take. `--fuel` bounds the instructions of all processes together;
  for a program you do not trust, set limits with the means of the host too.

The emulator is ordinary NURL without `unsafe`, so an instruction or a system call
that is wrong ends in an error and not in the host's memory. It has been tested
against such programs (`tests/isolation.sh`), and not been audited by anybody.

## What runs

- **Static and dynamic ELF programs** for AArch64 Linux, little-endian, at a
  fixed address or not. The dynamic loader of the `--root` directory runs as
  guest code and does the relocations itself.
- **The instructions of Armv8.0** that a program may use, floating point and
  vectors among them. What comes out is what QEMU gives, bit for bit.
- **Processes and threads**: `fork`, `vfork`, `execve` (scripts with `#!` too),
  `wait4`, pipes, futexes, eventfd, `flock`. They take turns on one thread of the
  host.
- **Signals**, with handlers, masks, alternate stacks and `setitimer`; a fault of
  the program is SIGSEGV, SIGILL or SIGTRAP to it.
- **TCP over IPv4**, as a client.
- **Bare metal** (`--system`): flat memory from address 0, a PL011 serial port
  at `0x09000000` of which the data register works, and a finisher at
  `0x04000000`, where a write ends the machine with that status.

Compared with QEMU 8.2.2, these give the same output and status: C and C++
programs linked with musl, among them the 24 benchmark programs of
`riscv-emulator`; Debian's static busybox; curl 8.24 fetching over HTTP and HTTPS;
and `nurlc`, the `nurl` shell wrapper and `nurlpkg info` of the NURL toolchain. The
aarch64 build of zig 0.17.1 compiles and links a C program in it.

## What does not

- **Anything later than Armv8.0**: LSE atomics, half-precision arithmetic, SVE;
  and the SHA and AES instructions. The guest is told that the processor has no
  optional extension, so a C library chooses code without them.
- **Rounding other than to nearest, and the floating-point exception flags.** A
  program that sets another mode in `fpcr` is stopped; the flags read as clear.
- **epoll, inotify, extended attributes** and other calls beyond what C libraries,
  shells and compilers use.
- **Stopping and continuing a process**, real-time signal queues, process groups.
- **Sockets that listen, UDP and IPv6.**
- **Memory protection.** `mprotect` changes nothing, so writing to read-only
  memory is no fault. A file mapped shared gets what was written when it is
  unmapped, synced, or looked at by a call.
- **Memory shared between processes.** After `fork` each has a copy: a file mapped
  shared passes writes on at the calls above, anonymous shared memory not at all.
- **Files larger than memory.** An open file is held in the emulator's memory.
- **In system mode**: exceptions, `svc`, an MMU, timers and interrupts.

An instruction it does not have is SIGILL to a program that handles that, and
stops the machine and is named otherwise; `--strace` names it either way. A system
call that is missing answers `ENOSYS`, and the first 64 different ones are named
when the program ends.

## As a library

```nurl
$ `deps/arm64-emulator/src/machine.nu`
$ `deps/arm64-emulator/src/load.nu`
$ `deps/arm64-emulator/src/interp.nu`
```

| Call | |
| --- | --- |
| `( machine_new bytes fuel trace )` → `Machine` | a machine with a zeroed window of that many bytes and fuel for that many instructions |
| `( machine_set_net m T )` | let it open connections |
| `( machine_set_root m dir prog )`, `( machine_set_tmp m dir )`, `( machine_set_home m dir )` | the directories of the guest; `prog` is what the program is told it is called |
| `( machine_load_program m image argv env prog )` → `String` | load an ELF file and its interpreter and build the stack; empty when it went well, or why not, and then the machine is as it was |
| `( machine_run m )` | run one process until it stops; `. m unwritten` is then how many files the host did not take |
| `( system_run m stats )` → `i` | run a process and those it starts, and return the exit status; in `src/system.nu` |

`. m stop` then says why it stopped (`` `exit` ``, `` `fuel exhausted` ``, …),
`. m exit_code` with what status, `. m steps` after how many instructions. With
`. m capture` set, what the guest writes to its standard streams is kept in
`. m out` and `. m err`.

## Speed

20 to 55 million instructions a second on a desktop computer: scalar loops at
the upper end, vector code and long multiplications at the lower. zig compiling a
small C program takes about 10 seconds, 62 million instructions.

## Tests

`tests/run.sh` builds the emulator and runs every test the machine has the
parts for. [tests/README.md](tests/README.md) lists them, and says which
programs of others some of them take. `nurlpkg test` runs the ones that need
nothing.

[docs/DESIGN.md](docs/DESIGN.md) says how it is built and why.
