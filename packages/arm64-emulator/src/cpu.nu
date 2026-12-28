// src/cpu.nu — CPU state for the AArch64 interpreter.
//
// A Cpu is 31 general registers x0..x30 (a ( Vec i ); index 31 is never
// stored in it), the stack pointer, the program counter, and the NZCV
// flags as one word (N bit 31, Z bit 30, C bit 29, V bit 28 — the
// PSTATE nzcv layout).
//
// Register 31 is context-dependent in A64; this file keeps the whole rule in
// these helpers (documented per A64 rule):
//
//   read  31 = ZR  cpu_rz / cpu_rz_w    — most instructions
//   read  31 = SP  cpu_rsp / cpu_rsp_w  — add/sub-immediate base,
//                                         load/store base, pair base
//   write 31 = ZR  cpu_wz / cpu_wz_w    — result discarded
//   write 31 = SP  cpu_wsp / cpu_wsp_w  — add/sub-immediate dest,
//                                         pre/post-index writeback
//
// The _w variants are the 32-bit forms: reads zero-extend the low 32
// bits; writes zero-extend into the register, and a WSP write zeroes
// the upper half of SP, as the architecture does.
//
// Flag-setting adds/subs (immediate) are the one case where the dest
// rule differs from the plain form: with S=1, Rd=31 is ZR (the cmp/cmn
// aliases), while with S=0, Rd=31 is SP. The interpreter picks the
// helper per op; that choice lives in interp.nu.

$ `stdlib/core/vec.nu`

// The two TPIDR registers glibc/musl touch at startup: TPIDR_EL0 is
// the TLS base (msr during early init, mrs by every errno access),
// TPIDR2_EL0 the second TLS register some libcs use. Plain storage
// here, no EL0/EL1 distinction in user mode.
//
// The thread bookkeeping: tid is the thread id
// (1 = the main thread, handed out from Machine.next_tid); tstate is
// 0 runnable / 1 blocked / 2 exited; wait_addr is the futex word a
// blocked thread waits on (-1 = none) and wait_fd the eventfd it
// waits on (-1 = none); clear_tid is the CLONE_CHILD_CLEARTID address
// (0 = none) zeroed + futex-woken at thread exit; pend_op/pend_fd/
// pend_buf describe a blocked eventfd read that the waking writer
// completes (op 1 = read 8 bytes into pend_buf from pend_fd).
: Cpu {
    ( Vec i ) x
    i sp
    i pc
    i nzcv
    i tpidr_el0
    i tpidr2_el0
    ( Vec i ) f
    i tid
    i tstate
    i wait_addr
    i wait_fd
    i clear_tid
    i exit_code
    i pend_op
    i pend_fd
    i pend_buf
    i wait_deadline  // absolute realtime ms deadline for a timed futex wait, 0 = none
    i wait_ev  // the SysState ev_counter when this thread parked (PC-rewound waiters)
    i poll_until  // when a poll that is made again gives up, 0 = never or not polling
    i sigmask
    i pending  // signals for this thread alone
    i mask_kept  // rt_sigsuspend: the mask to go back to, -1 = none
    i alt_sp
    i alt_size
    i wait_mask  // FUTEX_WAIT_BITSET: which wakes it is for
    i watched  // the address a load-exclusive has marked, -1 for none
}

// pend_op of a thread that only waits for its deadline
: i PEND_SLEEP 8

// What a wait whose deadline has passed answers in x0: a sleep has done what
// it was asked, a futex has not.
@ cpu_timed_out inout Cpu c → v {
    ? == . c pend_op PEND_SLEEP { = . c pend_op 0 ^ v } {}
    ( vec_set [i] . c x 0 - 0 110 )
}

@ cpu_new → Cpu {
    ^ @ Cpu {
        ( vec_zeroed [i] 31 ) 0 0 0 0 0 ( vec_zeroed [i] 64 )
        1 0 -1 -1 0 0 0 -1 0 0 0
        0 0 0 -1 0 0 -1 -1
    }
}

// ── the FP/SIMD register file ────────────────────────────────────
// 32 vector registers of 128 bits, stored as 64 words: register r
// holds its low 64 bits at f[2r] and its high 64 bits at f[2r+1].
// The scalar views alias the low end: d = f[2r], s = the low 32 bits
// of f[2r], h = the low 16, b = the low 8. Writing a narrower view
// zeroes the rest of the register, as the architecture does.

@ fp_lo Cpu c i r → i { ^ ( vec_at [i] . c f * 2 r ) }

@ fp_hi Cpu c i r → i { ^ ( vec_at [i] . c f + * 2 r 1 ) }

@ fp_set128 inout Cpu c i r i lo i hi → v {
    ( vec_set [i] . c f * 2 r lo )
    ( vec_set [i] . c f + * 2 r 1 hi )
}

@ fp_set_d inout Cpu c i r i val → v {
    ( vec_set [i] . c f * 2 r val )
    ( vec_set [i] . c f + * 2 r 1 0 )
}

@ fp_set_s inout Cpu c i r i val → v {
    ( vec_set [i] . c f * 2 r & val 0xFFFFFFFF )
    ( vec_set [i] . c f + * 2 r 1 0 )
}

@ fp_set_h inout Cpu c i r i val → v {
    ( vec_set [i] . c f * 2 r & val 65535 )
    ( vec_set [i] . c f + * 2 r 1 0 )
}

@ fp_set_b inout Cpu c i r i val → v {
    ( vec_set [i] . c f * 2 r & val 255 )
    ( vec_set [i] . c f + * 2 r 1 0 )
}

// ── register reads ───────────────────────────────────────────────

@ cpu_rz Cpu c i idx → i {
    ? == idx 31 { ^ 0 } {}
    ^ ( vec_at [i] . c x idx )
}

@ cpu_rsp Cpu c i idx → i {
    ? == idx 31 { ^ . c sp } {}
    ^ ( vec_at [i] . c x idx )
}

@ cpu_rz_w Cpu c i idx → i {
    ? == idx 31 { ^ 0 } {}
    ^ & ( vec_at [i] . c x idx ) 0xFFFFFFFF
}

@ cpu_rsp_w Cpu c i idx → i {
    ? == idx 31 { ^ & . c sp 0xFFFFFFFF } {}
    ^ & ( vec_at [i] . c x idx ) 0xFFFFFFFF
}

// ── register writes ──────────────────────────────────────────────

@ cpu_wz inout Cpu c i idx i val → v {
    ? == idx 31 { ^ v } {}
    ( vec_set [i] . c x idx val )
}

@ cpu_wsp inout Cpu c i idx i val → v {
    ? == idx 31 { = . c sp val ^ v } {}
    ( vec_set [i] . c x idx val )
}

@ cpu_wz_w inout Cpu c i idx i val → v {
    ? == idx 31 { ^ v } {}
    ( vec_set [i] . c x idx & val 0xFFFFFFFF )
}

@ cpu_wsp_w inout Cpu c i idx i val → v {
    ? == idx 31 { = . c sp & val 0xFFFFFFFF ^ v } {}
    ( vec_set [i] . c x idx & val 0xFFFFFFFF )
}

// ── the NZCV flags word ──────────────────────────────────────────
// N bit 31, Z bit 30, C bit 29, V bit 28.

: i FLAG_N << 1 31
: i FLAG_Z << 1 30
: i FLAG_C << 1 29
: i FLAG_V << 1 28

@ flag_n i f → b { ^ != & f FLAG_N 0 }

@ flag_z i f → b { ^ != & f FLAG_Z 0 }

@ flag_c i f → b { ^ != & f FLAG_C 0 }

@ flag_v i f → b { ^ != & f FLAG_V 0 }

// NZCV after a 64-bit add: res = a + b (wrapped). C is the unsigned
// carry out (res < a unsigned), V the signed overflow
// ((a^res) & ~(a^b)) with its sign bit set.
@ nzcv_add64 i a i b i res → i {
    : ~ i f 0
    ? < res 0 { = f | f FLAG_N } {}
    ? == res 0 { = f | f FLAG_Z } {}
    ? < # u64 res # u64 a { = f | f FLAG_C } {}
    ? < & ~ ^^ a b ^^ a res 0 { = f | f FLAG_V } {}
    ^ f
}

// NZCV after a 64-bit sub: res = a - b (wrapped). C is NOT borrow
// (a >= b unsigned), V the signed overflow: sign(a) != sign(b) and
// sign(res) != sign(a), i.e. the sign bit of (a^b) & (a^res).
@ nzcv_sub64 i a i b i res → i {
    : ~ i f 0
    ? < res 0 { = f | f FLAG_N } {}
    ? == res 0 { = f | f FLAG_Z } {}
    ? >= # u64 a # u64 b { = f | f FLAG_C } {}
    ? < & ^^ a b ^^ a res 0 { = f | f FLAG_V } {}
    ^ f
}

// The 32-bit forms: inputs are masked to 32 bits inside; N is bit 31
// of the result — which is exactly FLAG_N's bit position, so the same
// mask tests it.
@ nzcv_add32 i a i b i res → i {
    : i a32 & a 0xFFFFFFFF
    : i b32 & b 0xFFFFFFFF
    : i r32 & res 0xFFFFFFFF
    : ~ i f 0
    ? != & r32 FLAG_N 0 { = f | f FLAG_N } {}
    ? == r32 0 { = f | f FLAG_Z } {}
    ? > + a32 b32 0xFFFFFFFF { = f | f FLAG_C } {}
    ? != & & ~ ^^ a32 b32 ^^ a32 r32 FLAG_N 0 { = f | f FLAG_V } {}
    ^ f
}

@ nzcv_sub32 i a i b i res → i {
    : i a32 & a 0xFFFFFFFF
    : i b32 & b 0xFFFFFFFF
    : i r32 & res 0xFFFFFFFF
    : ~ i f 0
    ? != & r32 FLAG_N 0 { = f | f FLAG_N } {}
    ? == r32 0 { = f | f FLAG_Z } {}
    ? >= a32 b32 { = f | f FLAG_C } {}
    ? != & & ^^ a32 b32 ^^ a32 r32 FLAG_N 0 { = f | f FLAG_V } {}
    ^ f
}

// Logical flag-setting (ands, bics): N and Z come from the result, C and
// V are cleared.
@ nzcv_logical i res b is64 → i {
    : ~ i f 0
    ? is64 {
        ? < res 0 { = f | f FLAG_N } {}
        ? == res 0 { = f | f FLAG_Z } {}
    } {
        : i r & res 0xFFFFFFFF
        ? != & r FLAG_N 0 { = f | f FLAG_N } {}
        ? == r 0 { = f | f FLAG_Z } {}
    }
    ^ f
}

// Does condition c (0..15: eq ne cs cc mi pl vs vc hi ls ge lt gt le
// al nv) hold over the flags word f? A64 treats 14 and 15 both as
// always-true.
@ cond_holds i f i c → b {
    ?? c {
        0 → { ^ ( flag_z f ) }
        1 → { ^ ! ( flag_z f ) }
        2 → { ^ ( flag_c f ) }
        3 → { ^ ! ( flag_c f ) }
        4 → { ^ ( flag_n f ) }
        5 → { ^ ! ( flag_n f ) }
        6 → { ^ ( flag_v f ) }
        7 → { ^ ! ( flag_v f ) }
        8 → { ^ & ( flag_c f ) ! ( flag_z f ) }
        9 → { ^ | ( flag_z f ) ! ( flag_c f ) }
        10 → { ^ == ( flag_n f ) ( flag_v f ) }
        11 → { ^ != ( flag_n f ) ( flag_v f ) }
        12 → { ^ & ! ( flag_z f ) == ( flag_n f ) ( flag_v f ) }
        13 → { ^ | ( flag_z f ) != ( flag_n f ) ( flag_v f ) }
        _ → { ^ T }
    }
}

// ── byte-granular FP register access (NEON structure loads/stores) ──
// Byte k (0..15) of vector register r: k < 8 lives in the low word,
// k >= 8 in the high word.

@ fp_get_byte Cpu c i r i k → i {
    ? < k 8 { ^ & >> ( fp_lo c r ) * k 8 255 } { ^ & >> ( fp_hi c r ) * - k 8 8 255 }
}

@ fp_set_byte inout Cpu c i r i k i b → v {
    : i sh * & k 7 8
    : i mask << 255 sh
    ? < k 8 {
        : i lo ( fp_lo c r )
        ( fp_set128 c r | & lo ~ mask << & b 255 sh ( fp_hi c r ) )
    } {
        : i hi ( fp_hi c r )
        ( fp_set128 c r ( fp_lo c r ) | & hi ~ mask << & b 255 sh )
    }
}

// Lane-granular FP register access: lane idx of esize bytes (1, 2, 4
// or 8) inside vector register r. Values are zero-extended into i.

@ fp_get_lane Cpu c i r i idx i esize → i {
    // a lane lies in one half: esize is a power of two
    : i at * idx esize
    : i half ? < at 8 ( fp_lo c r ) ( fp_hi c r )
    ? == esize 8 { ^ half } {}
    ^ & >> half * & at 7 8 - << 1 * esize 8 1
}

@ fp_set_lane inout Cpu c i r i idx i esize i val → v {
    : i at * idx esize
    : i word + * 2 r ? < at 8 0 1
    ? == esize 8 { ( vec_set [i] . c f word val ) ^ v } {}
    : i sh * & at 7 8
    : i mask - << 1 * esize 8 1
    ( vec_set [i] . c f word | & ( vec_at [i] . c f word ) ~ << mask sh << & val mask sh )
}
