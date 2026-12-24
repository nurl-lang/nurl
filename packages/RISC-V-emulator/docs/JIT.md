# Generated code

On an x86-64 processor of 2013 or later (AVX2, BMI2, FMA) a machine runs
translated code. The interpreter runs everything that is not worth
translating, everything rare, and every instruction that faults. The two
work on the same state and can take over from each other at any instruction;
`tests/lockstep.nu` holds them against each other.

The sources are in `src/jit/`, one job each:

| File | |
| --- | --- |
| `region.nu` | which instructions one translation covers, their blocks, loops and register sets |
| `facts.nu` | what is known of the values: why an address needs no test |
| `state.nu`, `fstate.nu` | where every guest register is while code is written |
| `edges.nu` | what a block expects of the registers, and how a way into it brings them there |
| `lower.nu`, `flower.nu`, `atomic.nu` | one guest instruction to host code: integers and memory, floating point, atomics |
| `fuse.nu` | several guest instructions that are one on the host |
| `emit.nu` | blocks, branches, calls, entries, the instruction budget |
| `stubs.nu` | the arena's own code: in, out, and from a guest address to its code |
| `store.nu` | what generated code consists of, as data |
| `jit.nu` | the runtime: when to translate, entering and leaving, withdrawing |
| `native.nu` | generated code let loose on a guest's memory and a hart |

The package `x64` writes the instructions and keeps the executable pages.
Here only `native.nu` and `src/raw.nu` are `unsafe`.

## The unit

A region is what direct branches and jumps reach from an entry, loops and
all, up to 512 instructions and 8 KB to either side. A call leaves the
region and comes back to it. An instruction without a lowering ends its
block, and the interpreter carries it out: the CSR instructions, ECALL and
EBREAK, FCLASS, and floating-point instructions with a rounding mode of
their own other than to nearest (conversions to integers may also truncate).

A region is made when a jump back, a call, a return or a jump through a
register has led to its entry 24 times. The interpreter runs until then and
stops at such jumps to have them counted. What comes after a region that was
cut for its size is as hot as the region is, and made when it is first
reached: if it had to wait, too, a long stretch of code would become warm one
region after the other, in a time that grows with the square of its length.

## Constant work per instruction

Nothing is searched while generated code runs.

- A direct jump to another region leads to the runtime the first time, which
  turns it into a jump to the region's code.
- A jump through a register finds the page's entry by its number, and there
  the table of the page's code addresses, a word per halfword of the page.
  Both are arrays; no number of pages in use makes them miss.
- A call is a host call and a return a host return, so the processor
  predicts both. The code after a call compares the address the callee came
  back with; where it is another one (`longjmp`, a coroutine), it goes on
  through the tables.

The arena has 64 MB. When it is full everything in it is forgotten at once.

## Registers

Inside a region a guest register is in a host register, at home in the hart
block, a known constant, or several of these; ten host registers and
fourteen of the floating-point ones hold guest values. A loop is decided as
a whole: the registers it uses most keep a host register all the way round.

Between regions the registers are where the calling convention makes it
worth while: `sp`, `ra`, `a0` to `a5` and `s0` to `s2` in host registers,
all others at home.

Where values have to change places on such a way, the last of a cycle goes by
rax. An exchange of two registers would be shorter; on Intel's processors it
is several times slower, enough to double the time of a small loop.

Every change of that assignment is written to a log, not to code. Where
code can stop, a side table says which piece of the log leads up to it, and
the runtime replays that piece to put the hart together. So a load that
faults in the middle of a loop costs nothing until it does, and then the
state is exact.

## The budget

`machine_run` stops after exactly as many instructions as it was given.
Generated code counts in a host register and pays ahead: a stretch of code
lowers the count by the most it can take, with one test, and a shorter way
through gives the rest back. The tests are where a region is entered and
where a loop goes round.

## Memory

The guest's memory lies in a reservation with guard areas on both sides, and
the host's page permissions are the guest's. An access is one host
instruction. It either reaches the guest's memory, or faults, and then the
interpreter does the instruction and raises the exact exception.

No guest address may reach past the guards. Unless `facts.nu` can show that
one stays between them, it is compared with the end of memory first. In a
loop the comparison is made on the way in, not in every round. Each rule of
`facts.nu` is a bound on what one instruction can make of values within
bounds; `tests/facts_test.nu` checks them all, one instruction at a time, on
the values at the bounds' edges.

A page that code was made from may not be written to, whatever the guest may
do there. A write to it is a fault; the runtime withdraws the code by
overwriting its entries, gives the page back and lets the write happen. A
page whose code changes 64 times stays with the interpreter.

The arena is mapped twice, once to write and once to run. No page is ever
both.

## Floating point

Generated code runs while the rounding mode is to nearest. The host's sticky
flags are the guest's and are carried over when generated code is left. The
host gives a NaN other bits than RISC-V does; a result that may be one is
marked, and gets its bits when it is stored, moved or sent home. A fused
product that is a NaN is looked into, since the host does not report
infinity times zero when a quiet NaN is added.

## Measuring it

`tests/gate/gate.py` counts host instructions for each of the guest's, by class of
instruction and for the benchmark programs, and fails when one takes more
than it is recorded to. It also makes programs grow, in code, in blocks, in
memory, in mappings and in time, and fails when a guest instruction gets
dearer with size.

## Without it

`machine_jit` answers F on other processors, under the sanitizers, for an
address space above 2^38 bytes, and where the host has no address space or
page permissions to give. A host that runs out of page ranges later takes
the generated code away from the machine, which goes on with the
interpreter.
