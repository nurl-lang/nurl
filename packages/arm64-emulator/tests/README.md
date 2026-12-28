# The tests

`run.sh` builds the emulator and runs everything the machine has the parts
for; what is missing is named and skipped, and does not count as a failure.

| | Needs | What it does |
| --- | --- | --- |
| `emutest.nu` | | machines built in memory: instructions, faults, system calls, threads, processes, hostile ELF files. `nurlpkg test` runs it alone, and leaves out the guest programs nobody has assembled |
| `safety.sh` | | no `unsafe` in the package, and no foreign function but the ones it lists |
| `golden.sh` | clang, lld | the programs in `guests/`, output and exit status against `expected/`, which came from qemu-aarch64 |
| `system.sh` | clang, lld | the programs in `guests/baremetal/` in system mode |
| `tmpfs.sh`, `threads.sh`, `socket.sh` | clang, lld, qemu-aarch64; `socket.sh` python3 too | `--tmp` and its confinement, threads, TCP |
| `fuzz.py` | python3, clang, lld, llvm-objdump, qemu-aarch64 | random instructions from every row of the table, all registers, flags and memory against QEMU |
| `programs.sh` | zig, qemu-aarch64 | the C and C++ programs in `programs/` and `riscv-emulator`'s benchmark programs, against QEMU |
| `isolation.sh` | zig | a program that tries to reach files, variables, the network and processes it was not given |
| `busybox.sh` | qemu-aarch64, `alpine/` | Debian's static busybox beside QEMU |
| `dynamic.sh`, `home.sh`, `httpfetch.sh`, `procmodel.sh` | qemu-aarch64, `rootfs-arm64/`, `bin/proot`; the last two the network | dynamically linked programs, `--home` and scripts, curl over HTTP and HTTPS, `nurlpkg info` with its child processes |
| `zigcc.sh` | zig in `rootfs-arm64/` | a compiler inside the emulator, and what it made |

## What is not in the repository

Other people's binaries. git ignores the three paths; put them there by hand:

- `alpine/`: a root directory with `/etc` and `/bin` of Alpine's aarch64
  minirootfs, and Debian's arm64 `busybox-static` 1.37.0 unpacked in
  `alpine/debstatic/`.
- `rootfs-arm64/`: Debian's arm64 `libc6` 2.44 and `curl` 8.24.0 with the
  libraries it links, `lib` a link to `usr/lib`; the static busybox as
  `bin/busybox`, with links to it at `bin/sh` and `usr/bin/{cat,dirname,uname}`;
  the linux-arm64 release of NURL 0.106.0 in `nurl/`; and an `etc/hosts` that
  names `reg.nurl-lang.org`.
- `bin/proot`: proot 5.1.0 from Ubuntu's `proot_5.1.0-1.3_amd64.deb`. QEMU's
  user mode hands a script that a guest starts to the host's own `/bin/sh`,
  so a reference run would be x86-64 code. Under proot, `-q qemu-aarch64`
  stands in front of every program of the guest.

`dynamic.sh` takes `libc.so.6` out of `rootfs-arm64/` for a moment, to show
that it is the one that gets loaded, and puts it back however the script ends.
Do not run another test on the same root beside it.
