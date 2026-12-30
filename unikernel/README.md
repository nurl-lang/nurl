# `unikernel/` — the freestanding target

What a NURL program needs when there is no operating system under it:
**nolibc**, the libc subset NURL programs and the runtime call, with a
from-scratch libm; **runtime_bare.c**, the cooperative twin of
`stdlib/runtime_ffi.c`; the boot code; and the drivers.

`nolibc/` and `stdlib/runtime_core.c` are a pair: nolibc holds every libc
symbol `runtime_core.o` leaves undefined. A runtime change that adds a libc
call must add it here in the same change
(`tools/check_nolibc_symbols.sh` checks this).

## What is here

| | |
|---|---|
| `nolibc/` | the libc subset: strings, `malloc`, stdio, float formatting (`dtoa.c`), libm (`math.c` and the generated `math_tables.h`), `misc.c`; the Linux bottom edge (`syscall_linux.c`, `tls_linux.c`, `start_x86_64.S`); `setjmp_<arch>.S`; the simulator (`sim.c`) |
| `runtime_bare.c` | threads, fibers, sync and entropy for one vCPU with nothing under it |
| `fs/`, `drivers/virtioblk.nu` | the disk: the `nurl_disk_*` shim the VFS calls, the two block-device spellings (a virtio device, or none), and the driver |
| `net/sockets.nu` | the socket ABI (`nurl_tcp_*`, `nurl_udp_*`, `nurl_dns_*`, `nurl_reactor_wait_*`) in NURL, over the sans-IO stack in `stdlib/net/` |
| `boot/` | the guest: entry code, linker script, platform and thread-pointer file per architecture (`boot.S`, `link.ld`, `platform_x86.c`, `tls_guest.c` and their `_arm64` / `_riscv64` twins); shared C for the pages (`pagealloc.c`), the baked-in filesystem (`initfs.c`), the VFS (`vfs.c`, `vfs_disk.c`), the command line (`cmdenv.c`), the device tree (`fdt.c`), the PC console (`console.c`, `font8x16.c`), Multiboot2 (`multiboot2.c`) and `virtio_rng.c` |
| `drivers/` | `virtionet.nu`, frames in and out over a virtio-net device; `virtioblk.nu`; `virtdev.nu`, all of the raw access under both: the registers, and the rings and buffers the device is told of, behind functions that check every index |
| `build_unikernel.sh` · `_arm64.sh` · `_riscv64.sh` | build a `.nu` into a bootable image: x86_64 PVH, AArch64 and RISC-V64 QEMU `virt` |
| `run_qemu.sh` · `_arm64.sh` · `_riscv64.sh` | boot one image |
| `run_qemu_tests.sh` · `run_qemu_arm64_tests.sh` · `run_qemu_riscv64_tests.sh` | run the guest gate of that architecture |
| `build_bootable_image.sh` | put an image on a disk a PC boots |
| `compile_nu.sh` | compile one program, pulling in `net/sockets.nu` when it calls the socket ABI |
| `demos/` | programs for the guest: devices, DHCP, a filesystem, a server, an MCP endpoint, TLS, and the two about failure, `fault.nu` and `soak.nu` |
| `k8s/` | the guest as a Kubernetes workload ([its own README](k8s/README.md)) |
| `tests/` | the unit gates and the appliance gates |
| `build_nolibc.sh` | build one `.nu` program against nolibc with `-nostdlib`; `--sim` builds a deterministic simulation of it |
| `run_nolibc_tests.sh` | build and run the whole corpus that way |
| `run_sim_tests.sh` | the simulation gate |
| `measure_capability.sh` | which programs of a directory build as images, as JSON |
| `bench_boot.sh` | image size, time to the first answer, requests per second |

## Deterministic simulation (`build_nolibc.sh --sim`)

The runtime here is one OS thread, with threads and fibers as coroutines,
cooperative mutexes and condition variables, timers, and a report instead of
a hang when nothing can run (`runtime_bare.c`). `--sim` replaces the
remaining inputs from the outside world (`nolibc/sim.c`):

- **time** is virtual: it moves when the program sleeps and jumps to the
  earliest timer when nothing is runnable. Each reading also moves it 1 µs,
  so a busy-wait on the clock ends;
- **randomness** — `getrandom`, and with it `std/random`, TLS keys and
  TCP sequence numbers — is a stream from the seed;
- **the schedule**: the next runnable coroutine is picked by the seed
  (`NURL_SIM=0` keeps FIFO).

A run is a function of the program and `NURL_SIM=<seed>`: one seed replays a
failure exactly, and a sweep of seeds tries different interleavings.
`NURL_SIM_TRACE=1` prints the seed, the number of scheduling picks and choice
points, a hash of the schedule and the virtual time at exit.
`NURL_SIM_LIMIT_MS` (default one hour of virtual time) stops a run that never
finishes.

    unikernel/build_nolibc.sh --sim compiler/tests/net_sim_http.nu -o /tmp/sim
    NURL_SIM=7 NURL_SIM_TRACE=1 /tmp/sim

How to write a simulated test: [`docs/SIMULATION.md`](../docs/SIMULATION.md).

## The rule this directory is built on

`nolibc/` is portable C except for the files that touch the machine:
`syscall_linux.c`, `tls_linux.c`, `start_x86_64.S` and `setjmp_<arch>.S`. On
x86_64 the guest replaces the first three with `boot/platform_x86.c`,
`boot/tls_guest.c` and `boot/boot.S`, adds the files Linux needs none of
(pages, initfs, VFS), and keeps the rest byte for byte. The Linux
`-nostdlib` build therefore tests the code the guest runs.

## The corpus with no libc

`run_nolibc_tests.sh` builds every corpus test with no libc and compares it
with its ordinary golden. The networked tests run clients and servers against
each other with no kernel sockets: `net/sockets.nu` implements the socket ABI
over the sans-IO stack, frames go around a loopback, and a blocking read
parks on its fd, so the scheduler can still tell when nothing can run.

A test that does not link lands in a column that says what it waits for:

| Column | Missing |
|---|---|
| `NEEDS-BARE` | something the hosted runtime defines: processes and signals, which a machine with one address space does not have |
| `NEEDS-LIBM`, `NEEDS-NOLIBC` | a libc entry nolibc does not have |
| `NEEDS-LIB` | a third-party C library, such as libsqlite3 |
| `NEEDS-FFI` | nothing on this machine defines it |

The column is measured: each missing symbol is looked up with `nm` in
`stdlib/runtime.o` and in the libraries of the ordinary link line.
`build/nolibc/results.txt` holds the verdict per test, with the symbols.

## It boots

```sh
unikernel/build_unikernel.sh compiler/tests/hello.nu
unikernel/run_qemu.sh build/unikernel/hello.elf     # → Hello, NURL! … exit 0
unikernel/run_qemu_tests.sh                         # the guest gate
```

QEMU microvm, PVH direct boot, no BIOS and no bootloader: the hypervisor
reads the ELF note, jumps to `_pvh_start` in 32-bit mode, and the entry code
sets up long mode, SSE and a stack before it calls C.

Fiber stacks have guard pages that are real page-table entries. The 2 MiB
boot mapping is split into 4 KiB pages on demand, from a page-table pool
reserved at boot: the split must not allocate, because it edits the mapping
of the region the heap lives in. Running out of tables is a panic.

The clock is the TSC, and its frequency is never guessed: CPUID leaf
0x40000010 under KVM, or `tsc_khz=` on the kernel command line, or asking for
the time panics.

## When it does not boot, and when it breaks

Every CPU exception is caught. The IDT is installed right after the serial
port, and one handler prints the fault with the registers:

```
nurl: fault #PF page fault vector=14 err=0x2
  rip=0x10276b rsp=0x154fc0 rflags=0x82
  cr2=0x0 (not present) on write
  rax=0xfffffffb rbx=0x240050 rcx=0x73 rdx=0x3f8
  rsi=0x12e201 rdi=0x240051 rbp=0x0
```

`#DF` and `#PF` are delivered on an **IST stack**: a stack that ran off its
guard page cannot take the push of its own fault, and the machine would
triple-fault with nothing printed.

Two more pages are unmapped, so that a fault is a report and not a silent
write: one **under the boot stack**, which `main` runs on, and **page zero**,
because the boot tables otherwise map the low 4 GiB writable.

`demos/fault.nu` causes both faults on purpose and the gate reads the
reports. The exit code tells the states apart:

| exit | what happened |
|---|---|
| 0…125 | the program's own `main` returned it |
| 126 | a CPU exception. A fault report precedes it |
| 127 | `pf_panic` — the machine refused to continue, and said why: no memory map, no TSC frequency, no entropy source, out of page tables |
| 134 | `abort` — the runtime's own, e.g. `nurl: out of memory` |
| 124 | no exit sentinel at all: the guest never finished. A hang, or a hypervisor that killed it |

The sentinel is the protocol: Firecracker cannot hand back a guest's exit
code, so the harness parses `[nurl-exit] N` on the serial port, and
`isa-debug-exit` is a cross-check.

## Memory

The hypervisor's memory map is read, never assumed: the largest usable
region at or above the image is the heap. A page-table pool is reserved at
boot (64 tables, enough to split 128 MiB, which is about 1900 coroutine
stacks). Everything else belongs to `boot/pagealloc.c`.

That file is what `mmap` and `munmap` are made of. It gives memory back: a
sorted free list of page ranges, best fit, coalescing on both sides. It is
portable C so that `tests/pagealloc_fuzz.c` can run it on the host against a
model.

Above it, nolibc's `malloc` keeps per-class free lists carved from 1 MiB
arenas, which are not returned. The live memory of a long-running guest
rises to a plateau and stays there; `demos/soak.nu` asserts that about itself
over 200 requests.

On exhaustion `malloc` answers NULL, and the runtime prints `nurl: out of
memory (requested N bytes)` and aborts.

## Running one in production

**What the image needs.** A hypervisor with virtio-mmio and a serial port.
No initrd, no bootloader, and no kernel command line beyond the keys below. A
disk is optional: without one the only filesystem is the archive baked into
the ELF, read-only, and every write is refused. With one (`-drive` plus
`virtio-blk-device`, and an image built with `--disk`) the program's ordinary
`write_file` / `read_file` / `dir_list` calls reach the volumes it mounts:
ext4 or FAT, up to eight, at most one of them FAT (`vfs.fstab`).

**The kernel command line:**

| key | meaning | when it is required |
|---|---|---|
| `tsc_khz=N` | the TSC frequency | when no CPUID leaf reports one — i.e. under TCG. Without it, asking for the time panics |
| `wallclock=N` | the boot epoch, seconds | whenever X.509 validity is checked and no KVM publishes the time: under KVM (Firecracker, cloud-hypervisor, QEMU with KVM, Unikraft Cloud) the guest reads kvmclock's wall clock when this key is absent. A stated value wins |
| `virtio_mmio.device=…` | where the devices are | appended by the hypervisor; a guest with no match reports "no device" |
| `args="…"` | the program's argv | when the program takes arguments. One key, quoted, because QEMU appends its own entries after `-append` |
| `-- ARG…` | the program's argv, Linux-style | when there is no `args=` key: everything after a bare `--`. That is how Unikraft Cloud passes an instance's `args`. Under QEMU microvm the auto-appended device list would land after it too, so use `args=` there |
| `env.vars=K=V` | the variable `K=V` | Unikraft's spelling of one environment variable, repeated per variable (Unikraft Cloud writes it) |
| `netdev.ip=A/P:GW:DNS0:DNS1:HOST:DOMAIN` | address, gateway, resolver | Unikraft's spelling (Unikraft Cloud writes it): read as `ip=A/P`, `gw=GW`, `dns=DNS0` (or DNS1). An explicit `ip=`/`gw=`/`dns=` wins. Empty fields are absent. The first one only, because this guest drives one interface |
| `ukp.boottimer_addr=0x…` | the platform device | written by Unikraft Cloud: the guest writes the boot-complete byte there before `main`, and announces every TCP listener to it (see "Unikraft Cloud"). An address that is malformed or at or above 4 GiB exits 127 |
| `ip=A.B.C.D/prefix` | the machine's own address | on a network with no DHCP server — a tap with static addresses, for instance. With this key the guest does not run the DHCP client. An unparseable value exits 127 |
| `gw=A.B.C.D` | the default route | with `ip=`, when peers are off-subnet. Optional: a machine whose peers are all on its own subnet needs none |
| `dns=ip[:port]` | the resolver | when a name must resolve and DHCP's option 6 is absent or wrong; an unparseable value exits 127 |
| `vfs.fstab="bd0:/www:ext4:0:discard:mkmp …"` | where each volume is mounted | Unikraft's spelling, and what Unikraft Cloud writes for an instance with volumes. Entries are `device:mountpoint:fstype[:flags[:options[:ukopts]]]`, separated by spaces: `bdN` is the N-th virtio-blk device, `fstype` is `ext4` (also `ext2`/`ext3`) or `vfat`, `flags` bit 0 means read-only, the options `discard` and `mkmp` are accepted (a mount point always exists here). A blank volume (its first 64 KiB zeros) is formatted with the entry's type. A volume that holds something else that does not mount stops the program with the reason. A path under a mount point is the volume's, ahead of the image's archive. With this key, `disk=` is not read (stdlib/fs/fsmount.nu) |
| `disk=rw\|ro\|format\|off` | what to do with the block device, when no `vfs.fstab` says | only to say something other than `rw`. The first disk is mounted at `/`, whatever it holds (ext4 or FAT). `ro` refuses every write with EROFS; `format` writes a FAT filesystem **only onto a device that does not mount**; `off` makes the machine behave exactly as one with no disk. A guest with no virtio-blk device ignores the key |

Every other `key=value` token on the line is the guest's environment:
`getenv("key")` answers it (`boot/cmdenv.c`). A bare word is not an
assignment.

**How small it goes.** On x86_64 a hello-world runs in 4 MiB and an HTTP
server in 6 MiB. A machine too small says so: `nurl: out of memory (requested N
bytes)` and an abort, or `the hypervisor reported no usable memory above the
image` and exit 127. A fiber costs **68 KiB**, a 64 KiB stack and a 4 KiB
guard page, so 500 of them need 34 MiB. Asking for more than the machine
holds is an abort with a count (`cannot create a fiber — out of memory for
its stack (11 live)`). The gates run with 256 MiB; `run_qemu_tests.sh` also
boots `hello` on 4 MiB and the server on 8.

**Sizes and limits:**

| | |
|---|---|
| vCPUs | one. Fibers are cooperative; there is no preemption and no SMP. Every layer assumes it: the block driver waits for its own request, and the allocator takes no lock |
| idle | `hlt`, woken by the local-APIC timer (TSC-deadline mode where the CPU has it, a TSC-calibrated one-shot where it does not). Devices are polled; the interrupt only ends a sleep, so a deadlock stays decidable. The poller backs off from 1 to 16 ms when no traffic moves, so the first frame after a quiet spell waits at most 16 ms. `demos/idle.nu` gates that the machine halts |
| memory | whatever the hypervisor reports |
| MTU | 1500. Frames above 2036 bytes are refused |
| IP fragments | dropped and counted, never reassembled. `net/securedgram` chunks its messages under the MTU and reassembles them above the AEAD. It has no retransmission, so one lost chunk loses the message; it caps a message at 256 KiB, and `net/transport` sends anything larger over the relay leg, over TCP |
| volumes | ext4, read and write, as many as the machine has disks (`vfs.fstab`): extents, indexed (htree) directories kept valid as they grow (leaf splits, an index level more), metadata_csum, 64bit, flex_bg, symlinks followed, sparse files and unwritten extents, ext2/ext3 block maps read. **Journalled**: every operation commits through jbd2 in ordered mode (data first, then the metadata into the journal, the commit, the checkpoint), a journal a crashed writer left is replayed at mount, and the orphan list is finished off — a power cut at any write leaves a volume e2fsck calls clean. A blank volume is formatted by the guest. Files read through a 64-block cache; checksums are verified when a block comes off the device, not on every lookup. Volumes are noatime. Refused at mount, with the reason: inline_data, encrypt, casefold, verity, meta_bg, mmp, bigalloc, an external journal, a fast-commit journal that needs replaying; quota, project, orphan_file and a volume without the extents feature (ext2/ext3) mount read-only only: such a volume needs flags bit 0 in its entry (`bd0:/data:ext4:1`), and asked for read-write it stops the guest with the reason. Block sizes up to 32 KiB. Opt-in at build time (`--disk`, which links ext4 and FAT both). `tools/ext4_gate.sh` checks it against mkfs.ext4 and e2fsck, with random operations, power cuts and mutated images; `unikernel/tests/ext4_gate.sh` checks two volumes in a guest across three boots |
| FAT | FAT12/16/32 on a virtio-blk disk, read and write: long names, subdirectories, rename, truncate, `readdir`, `fsync`. Opt-in at build time (`--disk`). The guest can format a blank disk itself (`disk=format`). **No journal**: `fsync` orders data and its FAT chain before the directory entry, so a crash loses the newest bytes rather than the file, but a crash between two writes can still leave clusters no directory names, which `fsck.vfat` reclaims. Sectors are 512 bytes; a volume that says otherwise is refused at mount |
| open files | 16 from the baked-in archive (read-only); 64 through the volume layer (stdlib/fs/fsmount.nu), within each filesystem's own limit (64 ext4 handles, 32 FAT). Which one answers a path is under [A disk](#a-disk-and-state-that-outlives-the-machine) |
| stat on a disk file | `stat`, `lstat` and `fstat` answer from the volume: on ext4 the mode, inode, link count, device (one per volume), modification time to the nanosecond and change time; on FAT the type and size, with zero times (FAT keeps local times this layer does not convert). Archive files report their tar modification time. `utimensat` sets an ext4 file's modification time (a relative name against a directory descriptor other than AT_FDCWD is refused). `..` is resolved by the guest's VFS lexically, before the volume sees the path: `link/..` under a volume names the link's parent, not its target's |
| TCP | immediate ACKs, no Nagle, fixed 64 KB window (the peer's window scaling is honored), slow start and fast retransmit; **no SACK, no delayed ACK, no cwnd beyond slow start** |
| sockets | 1024 open at once (`sock_set_max_fds` changes it). Past that `accept` refuses and leaves the connection in the backlog. Ephemeral ports are per protocol |
| name resolution | literals, `localhost`, and A records from the resolver DHCP option 6 or `dns=` names. The query goes over UDP (`stdlib/net/dnsclient.nu`): a truncated answer is an error, with no TCP retry, and CNAMEs are followed only inside the one response. With no resolver a name is refused |
| processes, signals | none. `fork`/`exec` report unsupported |
| GPU | none |

`nolibc` refuses what it does not have: `isatty` answers 0, `tcgetattr`
fails, `backtrace` finds no frames. Each makes the caller take its error
path; none succeeds while doing nothing.

**Building and running one:**

```sh
unikernel/build_unikernel.sh myserver.nu --fs ./image_root -o myserver.elf
unikernel/run_qemu.sh myserver.elf -t 60 -- \
    -netdev user,id=n0,hostfwd=tcp:127.0.0.1:8443-:8443 \
    -device virtio-net-device,netdev=n0
```

**With a disk** the image is built with `--disk`:

```sh
truncate -s 64M state.img && mkfs.vfat -F 32 state.img   # or: boot once with disk=format
unikernel/build_unikernel.sh myserver.nu --disk -o myserver.elf
unikernel/run_qemu.sh myserver.elf -t 60 -- \
    -drive file=state.img,format=raw,if=none,id=d0 \
    -device virtio-blk-device,drive=d0
```

An ext4 volume works the same way, or mounted where `vfs.fstab` says
(several disks, each at its own path):

```sh
truncate -s 64M www.img && mkfs.ext4 -d ./site www.img
NURL_APPEND='vfs.fstab="bd0:/www:ext4:1"' unikernel/run_qemu.sh myserver.elf -t 60 -- \
    -drive file=www.img,format=raw,if=none,id=d0 -device virtio-blk-device,drive=d0
```

**The threat model.** The hypervisor and whoever writes the kernel command
line are trusted: they choose the image, its certificate and its clock. The
network is not: every byte from virtio-net is parsed by `stdlib/net/`, which
is fuzzed (`net_frame_fuzz`), and the driver clamps the lengths the device
reports (`tests/virtio_drivers.nu` plays one that lies). There is no user/supervisor split inside the guest.

## A disk, and state that outlives the machine

```
$ truncate -s 32M state.img && mkfs.vfat -F 16 state.img
$ unikernel/build_unikernel.sh --disk unikernel/demos/disk.nu -o disk.elf
$ unikernel/run_qemu.sh disk.elf -t 60 -- \
      -drive file=state.img,format=raw,if=none,id=d0 -device virtio-blk-device,drive=d0
boots_before=0
...
$ unikernel/run_qemu.sh disk.elf -t 60 -- ...same...
boots_before=1
$ python3 unikernel/tests/fatread.py state.img /boots.txt
/boots.txt=2
```

`demos/disk.nu` contains no disk-aware call. The layers, bottom to top:

- `drivers/virtioblk.nu` is the device: one queue, three descriptors per
  request (a header, the data, one status byte), one request at a time. A
  device that does not answer is reset and the disk is gone: until then it
  could still write into the caller's buffer.
- `stdlib/hal/blockdev.nu` declares four `nurl_blk_*` symbols, answered by a
  virtio device, by nothing, or by a file on a host, which is how the layers
  above are tested.
- `stdlib/fs/fsmount.nu` is the mount table over the filesystems (`ext4*.nu`;
  `fat.nu` and `fatfs.nu`).
- `boot/vfs.c` connects it to the ordinary file calls.

**Which answers a path.** A path under a mount point other than `/` is the
volume's; the mount hides what the archive holds beneath it. For any other
path, a read-only open without `O_CREAT` asks the baked-in archive first and
a volume at `/` second. An open with write access or `O_CREAT`, and a change
(`unlink`, `truncate`, `rename`), go to the volume at `/` directly. So a file
the archive also holds is still read from the archive after the volume's copy
changes: write under a mount point, or to paths the archive does not hold.

**FAT has no journal.** `fsync` puts data and the FAT chain that names it on
the medium before the directory entry that publishes the new size, so a crash
loses the newest bytes and not the file. A crash between two of those writes
can leave clusters no directory names; `fsck.vfat` reclaims them. Use ext4
where that matters.

The disk layer is reached only from C (`boot/vfs.c`), so the build names its
functions with `nurlc --keep=`; dead-function elimination would drop them
otherwise.

`unikernel/tests/disk_gate.sh` checks the volume with `fsck.vfat` and reads
it back with `tests/fatread.py`, which shares no code with the guest.

## Appliances

- **An HTTPS server.** `demos/httpsd.nu` takes its certificate and key from
  the baked-in filesystem, its entropy from RDRAND (none is a panic) and its
  clock from the command line or kvmclock. The TLS stack is
  `stdlib/std/tls_server.nu`, pure NURL.
- **An MCP endpoint.** `demos/mcpd.nu` is the echo server of
  `examples/mcp_echo_server_http.nu` as the machine itself:

  ```
  $ curl -X POST -d '{"jsonrpc":"2.0","id":3,"method":"tools/call",
                      "params":{"name":"echo","arguments":{"text":"from the host"}}}' \
         http://127.0.0.1:18992/mcp
  {"jsonrpc":"2.0","id":3,"result":{"content":[{"type":"text","text":"from the host"}],
   "isError":false,"resultType":"complete"}}
  ```

- **A swarm worker.** `unikernel/tests/swarm_gate.sh` builds
  `packages/swarm-mcp` both ways, hosted and as an image. The guest connects
  out to the relay, joins the census, and completes an expression task and a
  task compiled to wasm, which it runs in-process on `packages/nwasm`. It
  advertises CPU-wasm capability only.
- **The compiler.** `unikernel/tests/wasmc_gate.sh` bakes `nurlc.wasm` (built
  by `packages/wasmbuilder`) into an image with a few corpus programs and the
  IR the native compiler makes of them. The guest runs the module in-process
  on `packages/nwasm` and compares its output byte for byte.
  `unikernel/tests/selfhost_gate.sh` does the same with `compiler/nurlc.nu`
  itself, the bootstrap fixed point; it is run by hand, because it takes far
  longer.

## Which hypervisors, and what the artifact is

The image is an ELF with a `XEN_ELFNOTE_PHYS32_ENTRY` note. That note is the
PVH direct-boot protocol: a loader reads the address out of it and jumps
there, in 32-bit protected mode, with the handover block in `%ebx`. **QEMU,
Firecracker and cloud-hypervisor all do this**, so the same file boots on all
three. Firecracker takes it as its kernel image, with the same keys in its
boot arguments.

On AArch64 the container differs. Firecracker and cloud-hypervisor take a
flat **`Image`**, the format of a Linux arm64 kernel, so `boot_arm64.S` puts
that 64-byte header at offset 0 and `build_unikernel_arm64.sh` emits
`prog.Image` beside `prog.elf`. `code0` is a branch over the header, so a
loader that jumps to offset 0 and an ELF loader arrive at the same
instruction. `text_offset` is 2 MiB because the image is not
position-independent, and `image_size` covers `.bss`.

`unikernel/tests/hypervisor_gate.sh` checks the structure of both containers
anywhere: the PVH note's owner, type and size, that its address equals the
ELF's entry point, and the `Image` header's fields. Where `/dev/kvm` is
usable it also boots cloud-hypervisor and Firecracker, and says so when it
skips. Booting them on the AArch64 image needs an AArch64 host.

## Unikraft Cloud

The same PVH image runs as an instance on Unikraft Cloud, whose VMM is
Firecracker-derived. `packages/ukcloud` delivers the image as an OCI image
with one layer holding the kernel at `unikraft/bin/kernel`, pushed to the
platform's registry and started through its API; no Docker is involved.

```sh
cd packages/nproxy && nurlpkg install         # its dependencies, into ./deps
../../unikernel/build_unikernel.sh src/main.nu --fs ./root -o nproxy.elf
UKC_TOKEN=… ukcloud deploy nproxy.elf web --port 443:8080 --env NPROXY_CONFIG=/nproxy.toml
```

What the guest does for the platform:

- **The command line** is in Unikraft's spelling: `netdev.ip=` and
  `env.vars=` before the devices, the instance's args after `--` (table
  above). `unikernel/tests/cmdline_test.c` holds a real line byte for byte.
- **"Booted"** is the byte 123 at the address `ukp.boottimer_addr=` names,
  Firecracker's boot-timer value. The guest writes it just before `main`;
  until then the instance stays `starting`.
- **Ports are announced.** The platform's edge routes nothing to a guest port
  until the guest says it is open. The guest announces from `nurl_tcp_listen`,
  and `nurl_tcp_close` announces the close (net/sockets.nu
  `__platform_port`). The note is one 64-bit store at the device's offset 0:
  the address in network byte order in bits 63..32 (a wildcard listener gives
  the machine's own address), the port in network byte order in 31..16, bit 10
  for UDP, bit 8 for closed, and 124 in the low byte. Only TCP is announced,
  because UDP has no route through the public edge.
- **Shutdown** is the i8042 reset command, which is Firecracker's stop. The
  VMM reads a triple fault as a crash. The platform reports no exit code, and
  `ukcloud deploy --wait` reads the console sentinel.
- **The clock** is kvmclock's.

The edge terminates TLS on every public port (443 must have its `tls` and
`http` handlers, every other port `tls`; raw TCP and UDP are for self-hosted
installations only). On the public platform a guest therefore terminates its
own TLS only for other instances, over the private network, where
`<name>.internal` resolves. `packages/nproxy/tests/unikraft_cloud_test.sh`
checks the whole path; it is opt-in because it needs a token, and it deletes
what it created.

**Volumes.** A volume attached to an instance (`ukcloud deploy …
--volume www:/www:ro`) is a virtio-blk device, and the platform says where to
mount it with `vfs.fstab="bd0:/www:ext4:1:discard:mkmp"`. The first guest to
mount a fresh volume formats it ext4. The platform has no upload API, so
`ukcloud volume import NAME DIR` fills one with a one-off guest that has the
volume attached and the directory baked into its image.

`ukcloud` never enables scale-to-zero. On a restore the platform asks a guest
to re-read its address and to take fresh entropy, and this guest does
neither. A restored clone sharing the RNG state of its template would reuse
TLS keys.

## On real hardware, off a USB stick

A BIOS reads a boot sector and a UEFI firmware reads a PE executable; neither
reads a PVH note. So `boot/boot.S` carries a **Multiboot2 header** beside the
note, with a second entry point, `_mb2_start`.

PVH and Multiboot2 hand over in the same machine state (32-bit protected
mode, paging and interrupts off, a flat GDT, the handover block in `%ebx`),
so everything from the page tables onwards is shared. `boot/multiboot2.c`
converts the Multiboot2 tag stream into an `hvm_start_info` with a memory map
behind it.

    unikernel/build_unikernel.sh        prog.nu -o prog.elf
    unikernel/build_bootable_image.sh   prog.elf -o prog.img
    sudo dd if=prog.img of=/dev/sdX bs=4M conv=fsync status=progress

`prog.img` is a hybrid: an El Torito ISO that is also an MBR/GPT disk with a
FAT EFI system partition, so one `dd` serves both firmwares. The kernel and
the GRUB config are in each boot image's memdisk. The two boot images are
built with `grub-mkstandalone` and assembled with `xorriso`, unprivileged.
`grub-mkrescue` is not used: its `-d` takes one platform directory, and
pointed at a module tree outside `/usr/lib/grub` it silently omits the other
firmware.

### What a PC has that a microvm does not, and the reverse

**No serial port.** `boot/console.c` draws the same bytes on the screen: EGA
text at `0xB8000` under a BIOS, and a linear framebuffer with the 8x16 font in
`boot/font8x16.c` under UEFI. It draws white on black only, which needs no
pixel-format masks. The console is armed only on a Multiboot2 boot. The GRUB
config must hold `insmod all_video`: nothing loads a video driver on demand,
and without it a UEFI boot has no framebuffer and a blank screen.

**Nobody states the TSC frequency**, and on an AMD part neither CPUID leaf
0x15 nor 0x16 exists. `pit_calibrate_khz` counts TSC ticks against PIT
channel 2 for 10 ms. `nurl_clock_source` reports which source answered.

**The bootloader re-quotes the command line.** QEMU passes `args="alpha
beta"` through; GRUB hands over `"args=alpha beta"`. `build_argv` accepts
both.

`demos/baremetal.nu` is the program to put on the stick first. It prints what
the machine says about itself (console, CPU, RAM, clock and its source,
command line, argv), runs four checks, and beats once a second for ever.
Returning from `main` switches the computer off.

`unikernel/tests/baremetal_gate.sh` checks three levels, each of which skips
with a message when its tools are missing: the Multiboot2 header, the hybrid
disk's El Torito records for both firmwares, and a boot under SeaBIOS.

## Three architectures

| | x86_64 | AArch64 | RV64 |
|---|---|---|---|
| board | QEMU microvm (PVH) | QEMU `virt` | QEMU `virt` + OpenSBI |
| entry | 32-bit, `%ebx` = handover | EL2 or EL1, `x0` = DTB | S-mode, `a1` = DTB |
| memory from | PVH memmap | device tree | device tree |
| devices from | kernel command line | device tree | device tree |
| clock | TSC, frequency told | CNTFRQ_EL0 | `rdtime`, tree's rate |
| entropy | RDRAND | RNDR | virtio-rng |

The per-architecture files are the bottom edge: `boot_<arch>.S`,
`platform_<arch>.c`, `tls_guest_<arch>.c`, `nolibc/setjmp_<arch>.S`,
`link_<arch>.ld`, and the fiber switch in `stdlib/runtime_ctx.c`. Everything
above them is the same code, which each guest gate shows by running corpus
programs against their ordinary hosted goldens.

What a port must know:

- **`boot/fdt.c` walks the device tree for AArch64 and RV64**: where RAM is,
  what the command line says (`/chosen/bootargs`), and which virtio-mmio
  devices exist. It writes the devices out as the x86 spelling
  `virtio_mmio.device=size@base:irq`, so `hal/virtio.nu` sees one format.
- **`virt` and microvm are legacy virtio-mmio by default**, which the driver
  refuses. Pass `-global virtio-mmio.force-legacy=false`.
- **The TLS image's offset from the thread pointer depends on the PT_TLS
  alignment the linker chose.** `tls_guest_arm64.c` places the image, reads a
  canary `__thread` variable back, and stops with a message when the value is
  not there. `check_tls.sh` checks the layout from the ELF.
- **RV64 has no automatic stack switch on a trap**, so the handler switches to
  its own stack by hand. The entry code parks every hart but one, sets `stvec`
  before anything can trap and turns FP on. `fp` is `s0`: a value kept in `s0`
  does not survive the end of the frame-pointer chain.
- **OpenSBI prints a banner on the same UART** before the kernel runs. The
  guest marks its own first byte with `[nurl-boot]`, and the run script drops
  everything up to it.
- **RV64 has no entropy instruction** on QEMU's CPU, so `boot/virtio_rng.c`
  drives a virtio-rng device. A machine started without `-device
  virtio-rng-device` is told so by name when it asks for entropy: no source
  is a panic, never a fallback. The driver is C in the boot layer because
  `getrandom` must work with no NURL module linked, and it refuses a device
  that claims more bytes than the buffer holds.

## Accuracy

`nolibc/math.c` does not claim correct rounding. `tests/math_diff.c` holds it
to these bounds against glibc: 1 ulp for `exp`, `log`, `atan`, `hypot`; 2 for
`log2`, `log10`, `sin`, `cos`, `atan2`, `erf`; 3 for `tan` and for `pow` at
ordinary exponents; 12 for `pow` where `|y*log2|x||` approaches 1000, because
the error is proportional to that quantity; 6 for `erfc`.

`sqrt`, `fabs`, `floor`, `ceil`, `trunc` and `round` are bit-identical to
glibc. `cbrt` is checked against perfect cubes, where glibc's own is off by
an ulp.

## Running the gates

```sh
unikernel/tests/run_unit_tests.sh        # strings / float format / libm /
                                         # both allocators / the scheduler
unikernel/run_nolibc_tests.sh            # the corpus, with no libc
unikernel/run_qemu_tests.sh              # the guest, under a hypervisor
unikernel/run_qemu_tests.sh hello        # one of them
unikernel/run_qemu_arm64_tests.sh        # the guest on AArch64 (needs zig)
unikernel/run_qemu_riscv64_tests.sh      # the guest on RISC-V64 (needs zig)
unikernel/tests/hypervisor_gate.sh       # the image's containers
```

Without QEMU the guest gate skips with a message. The guest gate boots corpus
programs and the demos and checks memory, the clock, fibers, the TCP/UDP
stack, virtio-net, DHCP, the baked-in filesystem, a disk across boots, two
deliberate CPU faults, a 200-request soak with the heap watched, a small
machine and one too small, and servers answering a client on the host.

The frame path has a gate in the ordinary corpus: `net_frame_fuzz` drives
`stack_rx` with random bytes and asserts that a payload handed up lies inside
its frame, that every drop is counted once, that every emitted frame is one a
device could send, and that a frame addressed to another machine is never
answered.

CI runs all of these ([`docs/BUILDING.md`](../docs/BUILDING.md#continuous-integration)).
QEMU uses KVM where `/dev/kvm` is writable and TCG otherwise; under TCG no
CPUID leaf reports the TSC frequency, so `run_qemu.sh` states it on the
kernel command line.
