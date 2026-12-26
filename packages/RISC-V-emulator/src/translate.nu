// src/translate.nu — from a guest address to memory.
//
// Every slow path asks here once per page; the answer goes into the
// software TLB. An answer is
//
//   0 and up      the window offset of the page
//   -1 to -16     refused: -1 - the exception's cause
//   -4096 - pa    a device's register, at physical address pa
//
// In user mode a guest address is a window offset, and the page words say
// what is allowed there. A system machine goes from virtual to physical
// addresses by Sv39 page tables, or straight in machine mode and with
// translation off; what is physical memory is in the window.

$ `machine.nu`
$ `mmio.nu`
$ `code.nu`

// what an access is for
: i FOR_LOAD 0
: i FOR_STORE 1
: i FOR_FETCH 2

@ __page_cause i why → i { ^ ? == why FOR_LOAD EXC_LOAD_PAGE ? == why FOR_STORE EXC_STORE_PAGE EXC_FETCH_PAGE }

@ __access_cause i why → i { ^ ? == why FOR_LOAD EXC_LOAD_ACCESS ? == why FOR_STORE EXC_STORE_ACCESS EXC_FETCH_ACCESS }

// where va leads for an access of kind `why`
@ va_route Machine m i va i why → i {
    ? != ( ctl m M_SYSTEM ) 0 {
        ^ ( route_as m va why ? == why FOR_FETCH ( hg . m hart H_PRIV ) ( data_mode m ) )
    } {}
    ? >= # u64 va # u64 << 1 & ( ctl m M_BITS ) 63 { ^ - -1 ( __page_cause why ) } {}
    : i need ? == why FOR_LOAD PG_R ? == why FOR_STORE PG_W PG_X
    ^ ? != & ( cg . m pages >> va PAGE_LOG2 ) need 0 & va -4096 - -1 ( __page_cause why )
}

@ is_refused i to → b { ^ & < to 0 > to -4096 }

@ refused_cause i to → i { ^ - -1 to }

@ is_device i to → b { ^ <= to -4096 }

@ device_address i to → i { ^ - -4096 to }

// ── physical memory ─────────────────────────────────────────────

// Where physical address pa leads: memory, a device, or nowhere.
@ __place Machine m i pa i why → i {
    : i off - pa . . m bus base
    ? & >= off 0 < off . . m bus size { ^ & off -4096 } {}
    ? & != why FOR_FETCH ( is_mapped m pa ) { ^ - -4096 pa } {}
    ^ - -1 ( __access_cause why )
}

// ── Sv39 ────────────────────────────────────────────────────────

: i PTE_V 1
: i PTE_R 2
: i PTE_W 4
: i PTE_X 8
: i PTE_U 16
: i PTE_A 64
: i PTE_D 128
// bits 54 to 63: extensions this hart does not have
: i PTE_RESERVED -18014398509481984

: i MSTATUS_MPRV 131072
: i MSTATUS_SUM 262144
: i MSTATUS_MXR 524288
: i ENVCFG_ADUE 2305843009213693952

// the mode loads and stores are made in: MPRV lends machine mode another
@ data_mode Machine m → i {
    : i priv ( hg . m hart H_PRIV )
    : i st ( hg . m hart H_MSTATUS )
    ^ ? & == priv 3 != 0 & st MSTATUS_MPRV & >> st 11 3 priv
}

// what the page tables hold for an address: the entry that maps it, whether
// it stands for 4 KB, 2 MB or 1 GB (level 0, 1, 2), and its window offset.
// Where nothing maps it, `at` is the answer of a refused access.
: Leaf { i pte i level i at }

@ va_leaf Machine m i va i why → Leaf {
    : i no - -1 ( __page_cause why )
    // bits 39 to 63 repeat bit 38
    ? != va >> << va 25 25 { ^ @ Leaf { 0 0 no } } {}
    : ~ i table << & ( hg . m hart H_SATP ) 17592186044415 PAGE_LOG2
    : ~ i level 2
    ~ >= level 0 {
        : i at + table * 8 & >> va + PAGE_LOG2 * 9 level 511
        : i off - at . . m bus base
        ? | < off 0 >= off . . m bus size { ^ @ Leaf { 0 0 - -1 ( __access_cause why ) } } {}
        : i pte ( win_ld8s . . m bus win off )
        // not there, writable but not readable, or bits nobody defined
        ? | | == 0 & pte PTE_V == & pte | PTE_R PTE_W PTE_W != 0 & pte PTE_RESERVED { ^ @ Leaf { 0 0 no } } {}
        ? != 0 & pte | PTE_R PTE_X { ^ @ Leaf { pte level off } } {}
        // a pointer to the next table; it has no other bits
        ? != 0 & pte | | PTE_U PTE_A PTE_D { ^ @ Leaf { 0 0 no } } {}
        = table << & >> pte 10 17592186044415 PAGE_LOG2
        = level - level 1
    }
    ^ @ Leaf { 0 0 no }
}

// Where instructions at va come from in mode `mode`, when that can be said
// without setting the accessed bit of an entry: only running them may do
// that. Else -1.
@ code_seen Machine m i va i mode → i {
    ? & != mode 3 != ( hg . m hart H_SATP ) 0 {
        ? == 0 & . ( va_leaf m va FOR_FETCH ) pte PTE_A { ^ -1 } {}
    } {}
    : i to ( route_as m va FOR_FETCH mode )
    ^ ? < to 0 -1 to
}

// The same as va_route on a system machine, for the mode `mode`.
@ route_as Machine m i va i why i mode → i {
    ? | == mode 3 == ( hg . m hart H_SATP ) 0 {
        // the physical address space has 56 bits
        ? != # i >> # u64 va 56 0 { ^ - -1 ( __access_cause why ) } {}
        ^ ( __place m va why )
    } {}
    : Leaf l ( va_leaf m va why )
    ^ ? == . l pte 0 . l at ( __leaf m va why mode . l pte & >> . l pte 10 17592186044415 . l level . l at )
}

// A leaf of 4 KB, 2 MB or 1 GB: may this access use it, and where does it
// lead? `off` is where the entry itself is.
@ __leaf Machine m i va i why i mode i pte i ppn i level i off → i {
    : i no - -1 ( __page_cause why )
    : i st ( hg . m hart H_MSTATUS )
    // user pages are the user's, and a supervisor's only with SUM, never to
    // run from
    ? != 0 & pte PTE_U { ? & == mode 1 | == why FOR_FETCH == 0 & st MSTATUS_SUM { ^ no } {} } { ? == mode 0 { ^ no } {} }
    : b allowed ? == why FOR_FETCH != 0 & pte PTE_X ? == why FOR_STORE != 0 & pte PTE_W | != 0 & pte PTE_R & != 0 & st MSTATUS_MXR != 0 & pte PTE_X
    ? ! allowed { ^ no } {}
    // a larger page has to be aligned to its size
    : i low - << 1 * 9 level 1
    ? != 0 & ppn low { ^ no } {}
    : i want | PTE_A ? == why FOR_STORE PTE_D 0
    ? != & pte want want {
        // the hart sets the bits itself when it is told to
        ? == 0 & ( hg . m hart H_MENVCFG ) ENVCFG_ADUE { ^ no } {}
        ( code_changed m off 8 )
        ( win_st8 . . m bus win off | pte want )
    } {}
    : i pa << | ppn & >> va PAGE_LOG2 low PAGE_LOG2
    ^ ( __place m | pa & va PAGE_MASK why )
}
