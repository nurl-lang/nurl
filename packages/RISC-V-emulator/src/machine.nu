// src/machine.nu — what a machine is made of.
//
// A machine is a struct of handles, so passing one passes the machine
// itself, not a copy, and any number of them live side by side.

$ `raw.nu`
$ `layout.nu`
$ `jit/store.nu`
$ `board.nu`

: Machine {
    ( Vec Jit ) jit  // the generated code; empty without any. It goes first: it works on the memory below
    Hart hart  // the hart block (layout.nu)
    Bus bus  // the guest's memory
    Cells pages  // one word per page of it (PG_*)
    Cells code  // the decoded code (code.nu)
    Cells ctl  // the words below
    Cells rooms  // what is free among the pages (room.nu)
    ( Vec Device ) devices  // a system machine's; none in user mode
    Cells plic  // its interrupt controller (plic.nu)
}

// ── the control words ───────────────────────────────────────────

// log2 of the guest address space in bytes
: i M_BITS 0
// pages mapped, and how many may be
: i M_MAPPED 1
: i M_PAGE_LIMIT 2
// the decoded-code pool: slots there are, the next free one, and the
// generation the slots belong to
: i M_SLOTS 3
: i M_NEXT_SLOT 4
: i M_CODE_GEN 5
// 1 while the host's page permissions follow the guest's
: i M_HOST_PROT 6
// 1 for a system machine (system.nu): its memory is the window, at the
// physical address the bus says
: i M_SYSTEM 7
// 1 when the clock is the host's
: i M_HOST_CLOCK 8
// 1 when the emulator answers the supervisor's calls to firmware (sbi.nu)
: i M_SBI 9

: i CTL_LOG2 6

// ── page words ──────────────────────────────────────────────────
// Bits 0 to 8 are flags, 16 to 31 the page's slot in the decoded-code
// pool, 32 to 62 the generation that slot belongs to.

: i PG_R 1
: i PG_W 2
: i PG_X 4
// the guest has mapped the page, with whatever permissions, none included
: i PG_MAP 8
// the host memory behind the page has been used and is still there, so
// mapping it again clears it first
: i PG_USED 16
// Something was made from the page, decoded records or generated code, on a
// machine that runs generated code: the host lets nobody write to it, so a
// write that generated code makes there is a fault, and is seen.
: i PG_WATCH 32
// the page began as a copy of a part of a file
: i PG_FILE 64
// the page was mapped to be shared; a file's is never to be written
: i PG_SHARED 128
// the page is mapped and there is nothing in it: it lies behind the end of its
// file, or the host could not read that. No permission lets anyone at it.
: i PG_LOST 256

: i PG_FLAGS 511

: i PAGE_LOG2 12
: i PAGE_SIZE 4096
: i PAGE_MASK 4095

inline @ ctl Machine m i k → i { ^ ( cg . m ctl k ) }

inline @ ctl_set Machine m i k i x → v { ( cs . m ctl k x ) }

// The machine stops with an exception at the current instruction.
@ raise Machine m i cause i tval → v {
    ( hs . m hart H_STOP STOP_TRAP )
    ( hs . m hart H_CAUSE cause )
    ( hs . m hart H_TVAL tval )
}
