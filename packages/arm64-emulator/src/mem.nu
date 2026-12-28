// src/mem.nu — guest memory: ONE zeroed ( Vec u ) window. A guest
// address is a direct offset into the window. Every access is bounds
// checked; an out-of-window access records a named fault in the Mem
// (the first one wins) and yields 0 — the interpreter stops the
// machine on it instead of crashing. No unsafe, no FFI.
//
// System mode adds MMIO routing on top of the same window:
// with `system` set, an access that lies ENTIRELY inside a device page
// goes to the device instead of RAM; everything else falls through to
// the RAM bounds check exactly as in user mode (so an address that is
// neither RAM nor a device records the same named fault). User mode
// never sets `system`, and every access then behaves exactly as
// before. The devices (both one page, both checked BEFORE RAM — a
// device page overlays the RAM beneath it, which matters because the
// finisher page at 0x04000000 lies inside the default 128 MiB RAM
// span):
//
//   PL011 UART  0x09000000..0x09000fff — only the DR register
//               (offset 0) is implemented: a write of any width
//               transmits the low byte into `uart`, which the
//               interpreter drains to the capture buffer or the host
//               stdout after each instruction; writes at other
//               offsets are ignored; all reads return 0.
//   finisher    0x04000000..0x04000fff — any write sets `finished`
//               with `finish_code` = val & 0xff (a Linux-style exit
//               code); the interpreter stops the machine on it after
//               the instruction; reads return 0.
//
// An access that straddles a device-page boundary is NOT routed to
// the device; it falls through to the RAM check (and faults there if
// it does not fit) — routing is all-or-nothing per access.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`

: i UART_BASE 0x09000000
: i UART_SIZE 4096
: i FIN_BASE 0x04000000
: i FIN_SIZE 4096

: Mem {
    ( Vec u ) win
    i size
    s fault  // `` while clean; a named reason once faulted
    i fault_addr  // the guest address that faulted
    b system  // F = user mode: the whole window is RAM, no devices
    ( Vec u ) uart  // PL011 bytes transmitted, pending drain
    b finished  // the test finisher was written
    i finish_code  // the finisher's exit code (val & 0xff)
}

@ mem_new i size → Mem {
    ^ @ Mem { ( vec_zeroed [u] size ) size `` 0 F ( vec_new [u] ) F 0 }
}

// fork: a deep copy of the window with fresh fault/device state —
// the child gets the parent's memory exactly as it was at the fork
// instant, and no fault or MMIO state leaks across.
@ mem_fork inout Mem m → Mem {
    ^ @ Mem {
        ( vec_clone [u] . m win )
        . m size
        ``
        0
        . m system
        ( vec_new [u] )
        F
        0
    }
}

// Switch a fresh machine to system mode (MMIO routing on).
@ mem_enable_system inout Mem m → v {
    = . m system T
}

// Device routing for an access [addr, addr+n): 0 = not a device
// access (fall through to the RAM check), 1 = UART page, 2 = finisher
// page. Only fully-contained accesses route to a device.
@ mem_dev Mem m i addr i n → i {
    ? . m system {
        : b in_uart & >= addr UART_BASE <= + addr n + UART_BASE UART_SIZE
        ? in_uart { ^ 1 } {}
        : b in_fin & >= addr FIN_BASE <= + addr n + FIN_BASE FIN_SIZE
        ? in_fin { ^ 2 } {}
    } {}
    ^ 0
}

// PL011 DR write: transmit the low byte; other offsets are ignored.
@ dev_uart_write inout Mem m i addr i val → v {
    ? == addr UART_BASE {
        ( vec_push [u] . m uart & val 255 )
    } {}
}

// Finisher write: record the stop request and its exit code.
@ dev_finish_write inout Mem m i val → v {
    = . m finished T
    = . m finish_code & val 255
}

@ mem_faulted Mem m → b {
    ^ == ( nurl_str_eq . m fault `` ) 0
}

// Record a fault; the first one wins so the report names the access
// that actually went wrong.
@ mem_fault inout Mem m i addr s why → v {
    ? ( nurl_str_eq . m fault `` ) {
        = . m fault why
        = . m fault_addr addr
    } {}
}

// Is [addr, addr+n) inside the window? A negative addr (a wrapped
// guest offset) faults too, and addr+n wraps negative before it could
// pass the upper check.
@ mem_ok Mem m i addr i n → b {
    ^ & >= addr 0 <= + addr n . m size
}

// ── little-endian reads ──────────────────────────────────────────
// Each checks its whole range once, then reads through a view
// (which checks again and cannot fail). The `_in`
// helpers are the unchecked inner reads, called only after mem_ok
// has validated the whole range; the checked accessors above them
// do the device routing first (system mode) and the bounds check.

inline @ mem_r16_in Mem m i addr → i { ^ ( slice_u16_le ( slice_from_vec [u] . m win ) addr ) }

inline @ mem_r32_in Mem m i addr → i { ^ ( slice_u32_le ( slice_from_vec [u] . m win ) addr ) }

inline @ mem_r64_in Mem m i addr → i { ^ ( slice_u64_le ( slice_from_vec [u] . m win ) addr ) }

@ mem_r8 inout Mem m i addr → i {
    : i d ( mem_dev m addr 1 )
    ? | == d 1 == d 2 { ^ 0 } {}
    ? ( mem_ok m addr 1 ) { ^ # i ( vec_at [u] . m win addr ) } {}
    ( mem_fault m addr `mem: read8 outside window` )
    ^ 0
}

@ mem_r16 inout Mem m i addr → i {
    : i d ( mem_dev m addr 2 )
    ? | == d 1 == d 2 { ^ 0 } {}
    ? ( mem_ok m addr 2 ) { ^ ( mem_r16_in m addr ) } {}
    ( mem_fault m addr `mem: read16 outside window` )
    ^ 0
}

@ mem_r32 inout Mem m i addr → i {
    : i d ( mem_dev m addr 4 )
    ? | == d 1 == d 2 { ^ 0 } {}
    ? ( mem_ok m addr 4 ) { ^ ( mem_r32_in m addr ) } {}
    ( mem_fault m addr `mem: read32 outside window` )
    ^ 0
}

@ mem_r64 inout Mem m i addr → i {
    : i d ( mem_dev m addr 8 )
    ? | == d 1 == d 2 { ^ 0 } {}
    ? ( mem_ok m addr 8 ) { ^ ( mem_r64_in m addr ) } {}
    ( mem_fault m addr `mem: read64 outside window` )
    ^ 0
}

// ── little-endian writes ─────────────────────────────────────────

inline @ mem_w16_in inout Mem m i addr i val → v { ( slice_put_u16_le ( slice_from_vec [u] . m win ) addr val ) }

inline @ mem_w32_in inout Mem m i addr i val → v { ( slice_put_u32_le ( slice_from_vec [u] . m win ) addr val ) }

inline @ mem_w64_in inout Mem m i addr i val → v { ( slice_put_u64_le ( slice_from_vec [u] . m win ) addr val ) }

@ mem_w8 inout Mem m i addr i val → v {
    : i d ( mem_dev m addr 1 )
    ? == d 1 { ( dev_uart_write m addr val ) ^ v } {}
    ? == d 2 { ( dev_finish_write m val ) ^ v } {}
    ? ( mem_ok m addr 1 ) {
        ( vec_set [u] . m win addr # u val )
        ^ v
    } {}
    ( mem_fault m addr `mem: write8 outside window` )
}

@ mem_w16 inout Mem m i addr i val → v {
    : i d ( mem_dev m addr 2 )
    ? == d 1 { ( dev_uart_write m addr val ) ^ v } {}
    ? == d 2 { ( dev_finish_write m val ) ^ v } {}
    ? ( mem_ok m addr 2 ) { ( mem_w16_in m addr val ) ^ v } {}
    ( mem_fault m addr `mem: write16 outside window` )
}

@ mem_w32 inout Mem m i addr i val → v {
    : i d ( mem_dev m addr 4 )
    ? == d 1 { ( dev_uart_write m addr val ) ^ v } {}
    ? == d 2 { ( dev_finish_write m val ) ^ v } {}
    ? ( mem_ok m addr 4 ) { ( mem_w32_in m addr val ) ^ v } {}
    ( mem_fault m addr `mem: write32 outside window` )
}

@ mem_w64 inout Mem m i addr i val → v {
    : i d ( mem_dev m addr 8 )
    ? == d 1 { ( dev_uart_write m addr val ) ^ v } {}
    ? == d 2 { ( dev_finish_write m val ) ^ v } {}
    ? ( mem_ok m addr 8 ) { ( mem_w64_in m addr val ) ^ v } {}
    ( mem_fault m addr `mem: write64 outside window` )
}

// ── bulk copy into the window ────────────────────────────────────
// Used by the ELF loader and the stack setup, which validate their
// ranges first; this checks again and faults (naming the write)
// instead of panicking if a caller got it wrong. Returns T when the
// copy happened.

@ mem_write_bytes inout Mem m i addr ( Vec u ) src i off i n → b {
    ? ( mem_ok m addr n ) {
        ? ( mem_ok_src src off n ) {
            : ~ i k 0
            ~ < k n {
                ( vec_set [u] . m win + addr k ( vec_at [u] src + off k ) )
                = k + k 1
            }
            ^ T
        } {}
    } {}
    ( mem_fault m addr `mem: bulk write outside window` )
    ^ F
}

// Zero [addr, addr+n) in the window. Checked like the other bulk
// writes: the whole range must fit or a named fault is recorded.
// RAM only (user mode): the mmap syscall and the ELF loader use it,
// and neither runs in system mode. POSIX requires anonymous mappings
// and the beyond-EOF tail of file mappings to read as zero — even
// over memory an earlier mapping dirtied — and a segment's bss part
// ([filesz, memsz)) must read as zero too.
@ mem_zero inout Mem m i addr i n → b {
    ? ( mem_ok m addr n ) {
        : ~ i k 0
        ~ < k n {
            ( vec_set [u] . m win + addr k 0 )
            = k + k 1
        }
        ^ T
    } {}
    ( mem_fault m addr `mem: bulk zero outside window` )
    ^ F
}

// Read [addr, addr+n) from the window into a fresh Vec (the sendto
// path copies guest buffers out this way). Checked like the other
// bulk accesses: the whole range must fit or a named fault is
// recorded and an empty Vec returns.
@ mem_read_vec inout Mem m i addr i n → ( Vec u ) {
    : ( Vec u ) v ( vec_new [u] )
    ? ( mem_ok m addr n ) {
        : ~ i k 0
        ~ < k n {
            ( vec_push [u] v ( vec_at [u] . m win + addr k ) )
            = k + k 1
        }
    } {
        ( mem_fault m addr `mem: bulk read outside window` )
    }
    ^ v
}

@ mem_ok_src ( Vec u ) src i off i n → b {
    ^ & >= off 0 <= + off n ( vec_len [u] src )
}

// Copy a String's bytes plus a NUL terminator into the window (the
// stack setup). Checks the whole range first; faults like the other
// writes instead of panicking.
@ mem_write_strz inout Mem m i addr String s → b {
    : i n + ( string_len s ) 1
    ? ( mem_ok m addr n ) {
        : ~ i k 0
        ~ < k - n 1 {
            ( vec_set [u] . m win + addr k # u ( string_get s k ) )
            = k + k 1
        }
        ( vec_set [u] . m win + addr - n 1 0 )
        ^ T
    } {}
    ( mem_fault m addr `mem: string write outside window` )
    ^ F
}
