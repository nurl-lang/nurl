# A whole machine

`-M virt` gives a machine with one hart, memory and devices instead of a
Linux process: machine, supervisor and user mode, Sv39 address translation,
interrupts. It is laid out as QEMU's "virt" board and takes the same options,
so a kernel built for that board boots on it.

```
riscv-emulator -M virt -m 256 -nographic -kernel vmlinux -append "console=ttyS0"
riscv-emulator -M virt -bios none -kernel firmware.elf
```

## The hart

RV64GC with Zicsr, Zifencei, Zicntr, Sstc and Svadu, privileged architecture
1.13. Where the specification leaves a choice:

| | |
| --- | --- |
| Address translation | Bare and Sv39, no address space identifiers. A write of any other mode to `satp` changes nothing |
| Accessed and dirty bits | with `menvcfg.ADUE` the hart sets them, without it an access that would need one set is a page fault |
| Physical memory protection | none: the registers do not exist, all of memory is everybody's |
| Misaligned loads and stores | work, across pages too. In a device's registers they are access faults |
| Misaligned atomics | the store or load address-misaligned exception, after page and access faults |
| `mtval`, `stval` | the address, the instruction's bits after an illegal instruction, the pc after EBREAK |
| `mtvec`, `stvec` | direct and vectored |
| Reservations | on the guest's address; a trap and a return from one end them, and so does a store by a device |
| WFI | waits for an interrupt that is enabled in `mie`. When none can come any more, the machine is off |
| Counters | `cycle` and `instret` count instructions; `time` is the host's clock, or with `--deterministic` one tick for 100 instructions |

An interrupt is taken between two instructions, a device's at the latest
262144 instructions after it came.

## The board

| Address | |
| --- | --- |
| `0x00100000` | power: a write of `0x5555` turns the machine off, `0x3333 \| status << 16` does with a status, `0x7777` restarts it |
| `0x02000000` | CLINT: software interrupt, timer compare, time |
| `0x0c000000` | PLIC: 63 sources, two contexts, machine and supervisor mode |
| `0x10000000` | serial port, 16550A, interrupt 10 |
| `0x10001000` | eight virtio slots of 4 KB, interrupts 1 to 8 |
| `0x80000000` | memory, `-m` megabytes of it |

`a0` holds the hart's number, 0, and `a1` the address of a device tree.

Without `-bios none` the kernel starts in supervisor mode and the emulator
answers the calls of the supervisor binary interface 2.0 in the place of
firmware: base, timer, IPI, remote fence, hart state, system reset, debug
console, and those of version 0.1. With it the program starts in machine mode
with nothing below it.

`-device virtio-rng-device` is a source of entropy, the host's, or with
`--deterministic` bytes from a fixed seed.
`-device virtio-net-device,netdev=ID` is a network interface on the network
that `-netdev user,id=ID` describes: the guest is 10.0.2.15, 10.0.2.2 is the
host and hands out the address, 10.0.2.3 is the host's name server. What the
guest sends to other addresses by TCP or UDP goes out through sockets of the
emulator's process, so it needs no rights the process has not got; the host's
own ports are at 10.0.2.2. `hostfwd=tcp::8080-:80` passes connections to a
port of the host on to the guest.

The exit status is the one the guest turned the machine off with, 0 for a
restart.

## As a library

```nurl
$ `deps/riscv-emulator/src/virt.nu`

: Machine m ( virt_new 128 \ ( Vec u ) text → v { … } \ → ( Vec u ) { … } )
( system_attach m ( rng_new 7 \ i n → ( Vec u ) { ( rand_bytes n ) } ) )
( machine_jit m )
?? ( virt_boot m kernel initrd `console=ttyS0` F ) { T _ → … F e → … }
?? ( system_run m limit ) { PowerOff status → … Reset → … Spent → … }
```

`virt_new megabytes out more` makes the board; `out` gets what the guest
writes to the serial port, `more` is asked now and then for what was typed.
`system_new` makes the hart and memory alone, `system_run` goes on where the
last call stopped, and `system_use_host_clock` ties `time` to the host's.

## A device

A device is a range of physical addresses and five functions; `src/power.nu`
is the smallest. It gets a `Bus`, which is memory and the time as a device
sees them, and knows nothing of the machine.

```nurl
: Device {
    i base  i size
    i irq                       // its interrupt, a source of the PLIC; 0 for none
    ( @ i Bus i i ) load        // offset, bytes
    ( @ v Bus i i i ) store     // offset, bytes, value
    ( @ b ) line                // is the interrupt line up?
    ( @ v Bus ) tick            // time has passed: move what is ready
}
```

`system_attach` refuses one that overlaps memory or another device. A new
virtio device is a `VirtioKind` (`src/virtio.nu`): a number, features,
configuration bytes, and what to do when a queue has something new.
`src/rng.nu` is one in thirty lines.

The guest may write anything anywhere, so a device checks what it is given:
`bus_read` and `bus_write` refuse a range that is not memory, a chain of
buffers has at most as many parts as its queue has entries, and what a device
holds for the guest is bounded.
