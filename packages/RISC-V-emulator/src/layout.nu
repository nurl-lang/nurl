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

: i H_F 64

// The software TLB: per access kind 256 entries of two words, the page's
// guest address and what to add to a guest address to get an offset into
// guest memory (for fetches: into the decoded code).
: i H_TLB_R 1024
: i H_TLB_W 1536
: i H_TLB_X 2048

// log2 of the block's words
: i HART_LOG2 12

// No page address has these low bits set, and no masked access address
// either: an entry holding it never matches.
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
