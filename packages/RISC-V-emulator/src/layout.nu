// src/layout.nu — the hart block: which 64-bit word holds what.
//
// One flat block per hart, the only home of its state. The interpreter
// reads it through these names and generated code through the same numbers
// times eight, so either can take over from the other at any instruction
// boundary. Words 0 to 31 are the integer registers and 64 to 95 the
// floating-point ones; an instruction that writes x0 is decoded to write
// word 32 instead, so x0 needs no test anywhere.

: i H_X 0
: i H_SINK 32

// the program counter: exact whenever no engine is running
: i H_PC 40

// instructions left before the engine must return
: i H_CNT 41

// instructions retired since the hart was made, up to the last return
: i H_RETIRED 42

// why the engine returned (STOP_*), and for a trap its cause and value
: i H_STOP 43
: i H_CAUSE 44
: i H_TVAL 45

// fcsr: the exception flags in bits 0 to 4, the rounding mode in 5 to 7
: i H_FCSR 46

// The state of the floating-point unit, mstatus.FS: 0 off, 3 dirty. Off,
// every floating-point instruction is illegal; a write to a register or to
// fcsr makes it dirty.
: i H_FS 47

// The reservation LR makes: an offset into guest memory, -1 for none, and
// how many bytes
: i H_RES 48
: i H_RES_SIZE 49

// what H_CNT started from, and what the time CSR adds to the time that
// follows from the instruction count
: i H_LIMIT 50
: i H_TIME_BASE 51

// The time CSR moves on by one for this many instructions: 10 MHz for a
// hart that runs a thousand million instructions a second.
: i TIME_DIV 100

: i H_F 64

// The software TLB: for loads, stores and fetches, entries of two words, the
// page's guest address and what to add to a guest address in it to get an
// offset into guest memory (for fetches: into the decoded code).
: i H_TLB_R 4096
: i H_TLB_W 6144
: i H_TLB_X 8192

// words in each: 1024 entries for loads and for stores, 256 for fetches
: i TLB_WORDS 2048
: i TLB_X_WORDS 512

// No page address has these low bits set: an entry holding it never matches.
: i TLB_NONE 4095

// ── why an engine returned ──────────────────────────────────────

// the instruction budget is used up
: i STOP_LIMIT 1
// an ECALL; pc is the ECALL's own address
: i STOP_ECALL 2
// an EBREAK; pc is the EBREAK's own address
: i STOP_EBREAK 3
// an exception: H_CAUSE and H_TVAL say which, pc is the instruction's
: i STOP_TRAP 4

// ── why the interpreter's loop stopped ──────────────────────────

// H_CNT is used up
: i WHY_LIMIT 0
// the page at H_PC is not in the TLB
: i WHY_ENTER 1
// the record at H_PC does not hold an operation
: i WHY_RECORD 2
// the instruction at H_PC needs the slow way
: i WHY_SLOW 3

// ── exception causes (privileged specification, mcause) ─────────

: i EXC_FETCH_MISALIGNED 0
: i EXC_FETCH_ACCESS 1
: i EXC_ILLEGAL 2
: i EXC_BREAKPOINT 3
: i EXC_LOAD_MISALIGNED 4
: i EXC_LOAD_ACCESS 5
: i EXC_STORE_MISALIGNED 6
: i EXC_STORE_ACCESS 7
: i EXC_FETCH_PAGE 12
: i EXC_LOAD_PAGE 13
: i EXC_STORE_PAGE 15
