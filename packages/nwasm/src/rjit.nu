// Copyright (c) 2026 The NURL Project Developers
// SPDX-License-Identifier: MIT OR Apache-2.0
//
// rjit.nu — tier 8: a register-allocating JIT over the predecoded records.
//
// The template tier (interp.nu, `__jit_try`) lowers every record through
// rax against a frame in memory, with the hottest few slots pinned to a
// handful of registers for the whole function. That is a baseline
// compiler: whatever does not fit the pins pays a store and a reload on
// every access, and a value that crosses a loop edge pays a store-forward
// on every iteration of its dependency chain. This tier is an optimizing
// one over the same records and the same calling convention:
//
//   1. every record's slot uses and defs are decoded once;
//   2. records split into basic blocks, and every branch that moves values
//      (a block's results, a loop's params) gets a synthetic EDGE block
//      that holds those moves as one parallel copy;
//   3. slot liveness is solved over the blocks;
//   4. each slot's definitions and uses are grouped into WEBS — the
//      independent values that happen to share a storage slot (the
//      operand-stack slots are reused for every expression in the body);
//   5. every read and every write gets a place, a register or the web's
//      frame home, and the moves between them (ra.nu);
//   6. records are emitted with their operands where those places are.
//
// A spilled web lives in its slot's frame home, `[rbx + 8*slot]`: two
// webs of one slot are never live on the same path at once, so they can
// share it. The frame, the argument and result windows, every call-out
// and every trap stub are the template tier's own, so the two tiers call
// each other through the same direct-entry table and fall back to the
// same interpreter bridges.
//
// This file is pure: it turns records into machine code plus the patch
// lists that need the page address. interp.nu owns the page.

$ `stdlib/core/vec.nu`
$ `ra.nu`
$ `mid.nu`
$ `predict.nu`
$ `simd.nu`
$ `vec.nu`

// ── the per-function compile context ────────────────────────────
// Every field is a growable vector, so helpers mutate through the handle;
// the few scalars live in `st` under the rjs_* indices below.
: Rj {
    ( Vec u ) buf  // the emitted code
    ( Vec i ) st  // scalars — rjs_*
    ( Vec i ) code  // the records, 6 words each (copy)
    ( Vec i ) aux  // br_table rows, 4 words each (copy)
    ( Vec i ) kv  // the constant pool (copy)
    ( Vec i ) ltype  // per local slot: 0 i32, 1 i64, 2 f32, 3 f64, 4 a reference (null = -1)
    ( Vec i ) rsig  // per record: a call's callee nparams*65536 + nresults (-1 none/unknown)
    ( Vec i ) uoff  // per record (n+1): its uses are [uoff[r], uoff[r+1])
    ( Vec i ) uslot
    ( Vec i ) uweb
    ( Vec i ) doff  // per record (n+1): its defs are [doff[r], doff[r+1])
    ( Vec i ) dslot
    ( Vec i ) dweb
    ( Vec i ) bfirst  // per block: first record (real) / branch record (edge)
    ( Vec i ) blast  // per block: one past its last record (real) / -1 (edge)
    ( Vec i ) btgt  // per block: edge → its target record, real → -1
    ( Vec i ) bmd  // edge block moves: dst base
    ( Vec i ) bms  // … src base
    ( Vec i ) bmn  // … count
    ( Vec i ) soff  // successor lists: [soff[k], soff[k+1]) in ssucc
    ( Vec i ) ssucc
    ( Vec i ) rblk  // record → the real block holding it
    ( Vec i ) eblk  // per record: first edge block it owns (-1 none)
    ( Vec i ) lin  // live-in bitsets, nb x W words
    ( Vec i ) lout  // live-out bitsets
    ( Vec i ) emoff  // per block: edge-move occurrences [emoff[k], emoff[k+1])
    ( Vec i ) emu  // … source web per moved value
    ( Vec i ) emd  // … destination web per moved value
    ( Vec i ) uf  // union-find parent over web ids
    ( Vec i ) nslot  // per raw web id: its slot
    ( Vec i ) entw  // entry-defined raw web ids (params / zeroed locals)
    ( Vec i ) wslot  // per web: slot
    ( Vec i ) wcls  // per web: votes (int*65536 + float); then 0 gpr / 1 xmm
    ( Vec i ) wwt  // per web: spill weight
    ( Vec i ) wuse  // per web: number of uses
    ( Vec i ) wloc  // per web: location (rjl_*)
    ( Vec i ) whint  // per web: a web whose register it would like
    ( Vec i ) wsens  // per web: 1 when some consumer reads bits 32..63 (an i32 def must sign-extend)
    ( Vec i ) cxb  // per record: 1 when a web in rcx is live across it (a borrower parks rcx)
    ( Vec i ) ctxd  // per record: 1 for a call in front of which rdi may hold something else than the context (ra_ctx)
    ( Vec i ) ctxe  // per successor-list entry: 1 when the context goes back into rdi on that edge
    ( Vec i ) wzx  // per web: 1 when every value it holds has bits 32..63 clear (an address can index as it stands)
    ( Vec i ) cs_off  // direct call sites: the rel32's buffer offset …
    ( Vec i ) cs_fx  // … the callee …
    ( Vec i ) cs_ab  // … its argument base …
    ( Vec i ) cs_nr  // … its result count (the site's slow stub needs all four) …
    ( Vec i ) cs_kind  // … 1 for a register-argument site …
    ( Vec i ) cs_np  // … and its argument count, + 256 << k for each argument k ≤ 4 that is an i32
    ( Vec i ) ci_j  // indirect call sites × 3: the jumps to the site's slow stub …
    ( Vec i ) ci_b  // … where the stub comes back to …
    ( Vec i ) ci_r  // … and the record
    ( Vec i ) depth  // per record: loop weight (8^depth, capped)
    ( Vec i ) callr  // records that clobber caller-saved registers, ascending
    ( Vec i ) tgt  // per record: 1 when some branch targets it
    ( Vec i ) lab  // record / stub label → code offset
    ( Vec i ) pat_at  // rel32 sites …
    ( Vec i ) pat_rec  // … and the label each one names
    ( Vec i ) pta_off  // absolute jump-table entries (code offset) …
    ( Vec i ) pta_stub  // … and the code offset they hold
    ( Vec i ) ptr_off  // absolute entries naming a record label …
    ( Vec i ) ptr_rec  // … resolved into pta_* once labels are known
    ( Vec i ) litv  // the literal pool: wide constants read RIP-relative …
    ( Vec i ) lsite  // … the disp32 sites that read them …
    ( Vec i ) lidx  // … and which literal each one names
    ( Vec i ) uover  // per use: the register it reads (ra.nu), -1 when it reads the web's home
    ( Vec i ) wflag  // per web: 1 when only fused flags read it (it gets no place)
    ( Vec i ) rpi32  // per record: a call's callee parameters that are i32, bit k for parameter k (rj_set_pi32)
    ( Vec i ) lhead  // per record: the head of the innermost loop holding it (-1 none) …
    ( Vec i ) lend  // … and that loop's furthest back edge
    ( Vec i ) inoff  // per block (n + 1): its live-in webs are [inoff[k], inoff[k+1]) …
    ( Vec i ) inweb  // … by slot, ascending
    ( Vec i ) osw  // the webs that enter record rjs_osr …
    ( Vec i ) osl  // … and where each is expected (ra_osr)
    ( Vec i ) wback  // per web: a web copied from it (the other direction of whint)
    ( Vec i ) dover  // per def: its place (ra.nu) …
    ( Vec i ) wstore  // … and per web: 1 when each of its defs is stored to its home as well
    ( Vec i ) opo  // per record (n + 1): the instructions in front of it are [opo[r], opo[r+1]) …
    ( Vec i ) opk  // … 0 load, 1 store, 2 move …
    ( Vec i ) opx  // … the register …
    ( Vec i ) opy  // … the slot, or the register moved from …
    ( Vec i ) opw  // … and the web
    ( Vec i ) fo  // per successor-list entry (n + 1): the copy on that edge is [fo[q], fo[q+1]) …
    ( Vec i ) fdl  // … destination place and slot …
    ( Vec i ) fds
    ( Vec i ) fsl  // … source place and slot …
    ( Vec i ) fss
    ( Vec i ) fw  // … and when it is needed (ra_fix)
    ( Vec i ) fearly  // per successor-list entry: 1 when its copy may run in front of the branch
    ( Vec i ) eq  // edges whose copies sit behind the function's code …
    ( Vec i ) eat  // … and the branch that leads to each
    ( Vec i ) wbase  // per web: 1 when it is the base of a scaled address (rbp and r13 cost an instruction there)
    ( Vec i ) pred  // per record: 1 for a select that becomes a branch (predict.nu); empty when none does
    ( Vec i ) rvec  // per record × 2: a call's argument and result slots with a vector's low half, as masks
    Vx vx  // the vector instructions' encoder: temporaries xmm0, xmm1, 14 and 15
}

// scalar state indices
@ rjs_n → i { ^ 0 }  // record count
@ rjs_nl → i { ^ 1 }  // nlocals
@ rjs_ns → i { ^ 2 }  // nslots
@ rjs_np → i { ^ 3 }  // nparams
@ rjs_nr → i { ^ 4 }  // nresults
@ rjs_sb → i { ^ 5 }  // sbase (first operand-stack slot)
@ rjs_nb → i { ^ 6 }  // block count
@ rjs_nreal → i { ^ 7 }  // real block count (edge blocks follow)
@ rjs_w → i { ^ 8 }  // bitset words per block
@ rjs_nw → i { ^ 9 }  // web count
@ rjs_nimp → i { ^ 10 }  // imported function count
@ rjs_spcell → i { ^ 11 }  // anchor block address
@ rjs_trapfn → i { ^ 12 }  // runtime trap entry
@ rjs_cofn → i { ^ 13 }  // call-out closure fn
@ rjs_coenv → i { ^ 14 }  // call-out closure env
@ rjs_fidx → i { ^ 15 }  // this function's index
@ rjs_used → i { ^ 16 }  // bitmask of allocatable registers handed out
@ rjs_fweb → i { ^ 17 }  // web whose compare flags are live (-1 none)
@ rjs_fcc → i { ^ 18 }  // … and the condition nibble that means "true"
@ rjs_fail → i { ^ 19 }  // non-zero: give up (the reason, for debugging)
@ rjs_nraw → i { ^ 20 }  // raw web ids handed out
@ rjs_fsel → i { ^ 21 }  // fused SELs still to come on the live flags
@ rjs_forbid → i { ^ 22 }  // registers this function may not allocate

@ rjs_sigoff → i { ^ 23 }  // anchor offset of the canonical signature ids

@ rjs_tbloff → i { ^ 24 }  // anchor offset of the table's Vec control pointer

@ rjs_fl → i { ^ 25 }  // 1: frameless (no calls, nothing in memory: no rbx, no slab frame)

@ rjs_fast → i { ^ 26 }  // 1: the function gets a register-argument entry (≤ 5 params, ≤ 1 result)

@ rjs_fastoff → i { ^ 27 }  // that entry's offset (0 = none)

@ rjs_glob → i { ^ 28 }  // the function reads or writes globals: 1 in a loop (r9 = their base, reserved), 2 only outside

@ rjs_pcc → i { ^ 29 }  // a fused test/bt set the flags for the next IFZ/BRIF: the jcc meaning "zero" (-1 none)

@ rjs_aidx → i { ^ 30 }  // the index register of [r11 + idx + off] the current record's address set up (0 = rax)

// The frame slot whose value rax still holds because the last thing emitted
// stored rax there (a spilled web's def), and the code offset right after
// that store; -1 when none (rj_ldf_fwd).
@ rjs_raxs → i { ^ 31 }

@ rjs_raxpos → i { ^ 32 }

@ rjs_keep → i { ^ 33 }  // 1: a move must leave the flags alone (rj_move)

@ rjs_ci → i { ^ 34 }  // 1: some call goes through the table by way of memory (rj_e_viatable)

@ rjs_cfpos → i { ^ 35 }  // code offset where the carry of the add in front still stands (rj_carrynext), -1

// the vector bank: a v128 in slots s and s + 1 is the one value `bank + s`
// to liveness, webs and the allocator (its home is s's). 0: no vectors.
@ rjs_vb → i { ^ 36 }

// this function's parameter and result slots that hold a vector's low half,
// as masks
@ rjs_pv → i { ^ 37 }

@ rjs_rv → i { ^ 38 }

// the record behind the selects the last branch decided (rj_e_pick)
@ rjs_done → i { ^ 39 }

// what the current record's address adds to its offset: a constant base, which needs no register
@ rjs_adisp → i { ^ 40 }

// 1: result 0 is an i32
@ rjs_ri32 → i { ^ 41 }

// the globals' distance in front of the memory's base (r11), 0: they are elsewhere
@ rjs_gnear → i { ^ 42 }

// a loop-head record the code can be entered at with an interpreter's frame
// (-1: none), and the offset of that entry (0: it has none)
@ rjs_osr → i { ^ 43 }

@ rjs_osroff → i { ^ 44 }

// how far the entries of the table's slots are behind their ids (__tslots_most), in bytes
@ rjs_tsd → i { ^ 45 }

// A load that is left to the record behind it, as its memory operand
// (rj_defer): that record, -1; its use that reads it; the load's own.
@ rjs_dr → i { ^ 46 }

@ rjs_dk → i { ^ 47 }

@ rjs_dl → i { ^ 48 }

// … and the address, as rj_addr left it: index register and displacement
@ rjs_dx → i { ^ 49 }

@ rjs_dd → i { ^ 50 }

@ rjs_nst → i { ^ 51 }

@ rj_get inout Rj c i k → i { ^ ( vec_at [i] . c st k ) }

@ rj_set inout Rj c i k i v → v { ( vec_put [i] . c st k v ) }

// is slot id s a vector's, and which slot is it then?
@ rj_isvec inout Rj c i s → b { : i vb ( rj_get c ( rjs_vb ) ) ^ & > vb 0 >= s vb }

@ rj_slot inout Rj c i s → i { ^ ? ( rj_isvec c s ) - s ( rj_get c ( rjs_vb ) ) s }

// slot ids: the frame's (mid.nu's extra ones among them), and as many again
// for vectors
@ rj_nid inout Rj c → i {
    : i vb ( rj_get c ( rjs_vb ) )
    ^ ? == vb 0 ( rj_get c ( rjs_ns ) ) * 2 vb
}

@ rj_fail inout Rj c i why → v { ? == 0 ( rj_get c ( rjs_fail ) ) { ( rj_set c ( rjs_fail ) why ) } {} }

@ rj_failed inout Rj c → b { ^ != 0 ( rj_get c ( rjs_fail ) ) }

// a record word: 0 op, 1 A, 2 B, 3 C, 4 D, 5 W5
@ rj_rw inout Rj c i r i k → i { ^ ( vec_at [i] . c code + * r 6 k ) }

// ── locations ───────────────────────────────────────────────────
// 0..15 a GPR (rax=0 … r15=15), 16..31 an XMM register (16 + n),
// rjl_mem the slot's frame home, rjl_imm a constant-pool value.
@ rjl_mem → i { ^ 32 }

@ rjl_imm → i { ^ 33 }

// the saved context, [rsp]: the source of an edge's copy into rdi (ra_ctx)
@ rjl_ctx → i { ^ 34 }

@ rj_isg i l → b { ^ & >= l 0 < l 16 }

@ rj_isx i l → b { ^ & >= l 16 < l 32 }

// ── the byte stream ─────────────────────────────────────────────
@ rj_b inout Rj c i x → v { ( vec_push [u] . c buf # u & x 255 ) }

@ rj_d inout Rj c i x → v {
    ( rj_b c x ) ( rj_b c >> x 8 ) ( rj_b c >> x 16 ) ( rj_b c >> x 24 )
}

@ rj_q inout Rj c i x → v {
    ( rj_d c x ) ( rj_d c >> x 32 )
}

@ rj_here inout Rj c → i { ^ ( vec_len [u] . c buf ) }

// patch a rel32 at `at` to land on code offset `dst`
@ rj_patch32 inout Rj c i at i dst → v {
    : i rel - dst + at 4
    ( vec_put [u] . c buf at # u & rel 255 )
    ( vec_put [u] . c buf + at 1 # u & >> rel 8 255 )
    ( vec_put [u] . c buf + at 2 # u & >> rel 16 255 )
    ( vec_put [u] . c buf + at 3 # u & >> rel 24 255 )
}

@ rj_fits8 i v → b { ^ & >= v -128 <= v 127 }

@ rj_fits32 i v → b { ^ & >= v -2147483648 <= v 2147483647 }

// ── x86-64 encoding ─────────────────────────────────────────────
// REX = 0100WRXB; `force` emits it even when every bit is clear (the
// spl/bpl/sil/dil byte registers exist only under a REX prefix).
@ rj_rex inout Rj c i w i r i x i bb i force → v {
    : i v | | | << w 3 << & >> r 3 1 2 << & >> x 3 1 1 & >> bb 3 1
    ? | != v 0 != force 0 { ( rj_b c | 64 v ) } {}
}

@ rj_modrr inout Rj c i reg i rm → v { ( rj_b c | | 192 << & reg 7 3 & rm 7 ) }

// [base + idx<<sc + disp]; idx < 0 = no index
@ rj_modmem inout Rj c i reg i base i idx i sc i disp → v {
    : i r3 << & reg 7 3
    ? < base 0 {  // no base: [idx<<sc + disp32]
        ( rj_b c | r3 4 ) ( rj_b c | | << sc 6 << & idx 7 3 5 ) ( rj_d c disp ) ^ v
    } {}
    : i b3 & base 7
    : i md ? & == disp 0 != b3 5 0 ? ( rj_fits8 disp ) 1 2
    ? & < idx 0 != b3 4 {
        ( rj_b c | | << md 6 r3 b3 )
    } {
        ( rj_b c | | << md 6 r3 4 )
        : i x3 ? < idx 0 4 & idx 7
        ( rj_b c | | << sc 6 << x3 3 b3 )
    }
    ? == md 1 { ( rj_b c disp ) } {}
    ? == md 2 { ( rj_d c disp ) } {}
}

// [pfx] [REX] [0F] opc ModRM(reg, rm) — register form. `b8` forces REX for
// the 8-bit view of registers 4..7 in whichever operand is a byte register
// (1 = rm, 2 = reg, 3 = both).
@ rj_rr inout Rj c i pfx i w i esc i opc i reg i rm i b8 → v {
    : i f ? | & != 0 & b8 1 & >= rm 4 <= rm 7 & != 0 & b8 2 & >= reg 4 <= reg 7 1 0
    ? != pfx 0 { ( rj_b c pfx ) } {}
    ( rj_rex c w reg 0 rm f )
    ? != esc 0 { ( rj_b c 15 ) } {}
    ( rj_b c opc )
    ( rj_modrr c reg rm )
}

// the same with a memory operand
@ rj_rm inout Rj c i pfx i w i esc i opc i reg i base i idx i sc i disp i b8 → v {
    : i f ? & != 0 & b8 2 & >= reg 4 <= reg 7 1 0
    ? != pfx 0 { ( rj_b c pfx ) } {}
    ( rj_rex c w reg ? < idx 0 0 idx ? < base 0 0 base f )
    ? != esc 0 { ( rj_b c 15 ) } {}
    ( rj_b c opc )
    ( rj_modmem c reg base idx sc disp )
}

// frame home of slot s
@ rj_home inout Rj c i s → i { ^ * ( rj_slot c s ) 8 }

@ rj_mov_rr inout Rj c i w i dst i src → v {
    ? != dst src { ( rj_rr c 0 w 0 137 src dst 0 ) } {}  // 89 /r
}

// mov dst, [rbx + 8*s]
@ rj_ldf inout Rj c i w i dst i s → v { ( rj_rm c 0 w 0 139 dst 3 -1 0 ( rj_home c s ) 0 ) }

// mov [rbx + 8*s], src
@ rj_stf inout Rj c i w i s i src → v { ( rj_rm c 0 w 0 137 src 3 -1 0 ( rj_home c s ) 0 ) }

// dst ← imm, shortest form. `keep` = 1 when the flags must survive (no xor).
@ rj_mov_ri inout Rj c i dst i imm i keep → v {
    ? & == imm 0 == keep 0 {
        ( rj_rr c 0 0 0 49 dst dst 0 ) ^ v  // xor r32,r32
    } {}
    ? & >= imm 0 <= imm 4294967295 {
        ( rj_rex c 0 0 0 dst 0 ) ( rj_b c + 184 & dst 7 ) ( rj_d c imm ) ^ v  // mov r32, imm32 (zero-extends)
    } {}
    ? ( rj_fits32 imm ) {
        ( rj_rex c 1 0 0 dst 0 ) ( rj_b c 199 ) ( rj_modrr c 0 dst ) ( rj_d c imm ) ^ v  // mov r64, simm32
    } {}
    ( rj_rex c 1 0 0 dst 0 ) ( rj_b c + 184 & dst 7 ) ( rj_q c imm )  // movabs
}

// ALU groups: add 0, or 1, and 4, sub 5, xor 6, cmp 7
@ rj_alu_rr inout Rj c i w i ext i dst i src → v { ( rj_rr c 0 w 0 + * ext 8 1 src dst 0 ) }

@ rj_alu_rf inout Rj c i w i ext i dst i s → v { ( rj_rm c 0 w 0 + * ext 8 3 dst 3 -1 0 ( rj_home c s ) 0 ) }

// imm must fit 32 bits (sign-extended for w=1)
@ rj_alu_ri inout Rj c i w i ext i dst i imm → v {
    ? ( rj_fits8 imm ) {
        ( rj_rex c w 0 0 dst 0 ) ( rj_b c 131 ) ( rj_modrr c ext dst ) ( rj_b c imm )
    } {
        ( rj_rex c w 0 0 dst 0 ) ( rj_b c 129 ) ( rj_modrr c ext dst ) ( rj_d c imm )
    }
}

// op qword/dword [rbx+8s], imm32
@ rj_alu_fi inout Rj c i w i ext i s i imm → v {
    ? ( rj_fits8 imm ) {
        ( rj_rm c 0 w 0 131 ext 3 -1 0 ( rj_home c s ) 0 ) ( rj_b c imm )
    } {
        ( rj_rm c 0 w 0 129 ext 3 -1 0 ( rj_home c s ) 0 ) ( rj_d c imm )
    }
}

@ rj_test_rr inout Rj c i w i a i bb → v { ( rj_rr c 0 w 0 133 bb a 0 ) }

@ rj_imul_rr inout Rj c i w i dst i src → v { ( rj_rr c 0 w 1 175 dst src 0 ) }

@ rj_imul_rf inout Rj c i w i dst i s → v { ( rj_rm c 0 w 1 175 dst 3 -1 0 ( rj_home c s ) 0 ) }

// dst = src * imm. The products of 3, 5 and 9 with each other or with a power
// of two are two steps of one cycle each, a multiplier takes three.
@ rj_mulk inout Rj c i w i dst i src i imm → v {
    : ~ i s 0
    : ~ i m imm
    ~ & & > m 0 < s 31 == 0 & m 1 { = m >> m 1 = s + s 1 }
    : i a ? == 0 % m 9 9 ? == 0 % m 5 5 ? == 0 % m 3 3 0
    ? | <= m 0 == a 0 { ( rj_imul_rri c w dst src imm ) ^ v } {}
    : i bb / m a
    ? | & != bb 1 & & != bb 3 != bb 5 != bb 9 & != bb 1 != s 0 { ( rj_imul_rri c w dst src imm ) ^ v } {}
    ( rj_lea c w dst src src ? == a 3 1 ? == a 5 2 3 0 )  // src + 2, 4 or 8 times src
    ? != bb 1 { ( rj_lea c w dst dst dst ? == bb 3 1 ? == bb 5 2 3 0 ) } {}
    ? != s 0 { ( rj_shift_ri c w 4 dst s ) } {}
}

@ rj_imul_rri inout Rj c i w i dst i src i imm → v {
    ? ( rj_fits8 imm ) { ( rj_rr c 0 w 0 107 dst src 0 ) ( rj_b c imm ) } {
        ( rj_rr c 0 w 0 105 dst src 0 ) ( rj_d c imm ) }
}

// shifts: rol 0, ror 1, shl 4, shr 5, sar 7
@ rj_shift_ri inout Rj c i w i ext i dst i imm → v {
    ( rj_rex c w 0 0 dst 0 ) ( rj_b c 193 ) ( rj_modrr c ext dst ) ( rj_b c imm )
}

@ rj_shift_cl inout Rj c i w i ext i dst → v {
    ( rj_rex c w 0 0 dst 0 ) ( rj_b c 211 ) ( rj_modrr c ext dst )
}

// x86-64-v3 (BMI1/BMI2, LZCNT) in the emitted code: -1 = ask the CPU on
// first use, 0 = baseline x86-64 only, 1 = use it
: ~ i g_rjbmi -1

@ rj_set_bmi i v → v { = g_rjbmi v }

@ rj_bmi → b {
    ? < g_rjbmi 0 { = g_rjbmi ? != 0 # i ( nurl_cpu_x86_v3 ) 1 0 } {}
    ^ == g_rjbmi 1
}

// BMI2 shlx (pp 1) / sarx (pp 2) / shrx (pp 3): dst = src shifted by cnt,
// any three registers, the count masked like the legacy forms; flags
// untouched. VEX.LZ.0F38.W F7 /r, the count in vvvv.
@ rj_shx inout Rj c i w i pp i dst i src i cnt → v {
    ( rj_b c 196 )
    ( rj_b c | | | << ^^ & >> dst 3 1 1 7 64 << ^^ & >> src 3 1 1 5 2 )
    ( rj_b c | | << w 7 << ^^ & cnt 15 15 3 pp )
    ( rj_b c 247 )
    ( rj_modrr c dst src )
}

// BMI2 rorx: dst = a register or a frame home, rotated right by k; flags
// untouched. VEX.LZ.F2.0F3A.W F0 /r ib
@ rj_rorx inout Rj c i w i dst i loc i s i k → v {
    : i rm ? ( rj_isg loc ) loc 3
    ( rj_b c 196 )
    ( rj_b c | | | << ^^ & >> dst 3 1 1 7 64 << ^^ & >> rm 3 1 1 5 3 )
    ( rj_b c | << w 7 123 )
    ( rj_b c 240 )
    ? ( rj_isg loc ) { ( rj_modrr c dst loc ) } { ( rj_modmem c dst 3 -1 0 ( rj_home c s ) ) }
    ( rj_b c k )
}

// A second scratch GPR for an instruction whose own register is `reg`:
// rax when that is not rax, else rcx — parked in xmm1 until rj_tmp_off,
// since rcx may hold a web (movq leaves the flags alone)
@ rj_tmp_on inout Rj c i reg → i {
    ? != reg 0 { ^ 0 } {}
    ( rj_movq_xg c 1 1 )  // movq xmm1,rcx
    ^ 1
}

@ rj_tmp_off inout Rj c i t → v { ? == t 1 { ( rj_movq_gx c 1 1 ) } {} }  // movq rcx,xmm1

// movsxd dst, src32
@ rj_movsxd inout Rj c i dst i src → v { ( rj_rr c 0 1 0 99 dst src 0 ) }

// mov dst32, src32 (zero-extends)
@ rj_mov32 inout Rj c i dst i src → v { ( rj_rr c 0 0 0 137 src dst 0 ) }

@ rj_setcc inout Rj c i cc i rm → v { ( rj_rr c 0 0 1 + 144 cc 0 rm 1 ) }

@ rj_movzx8 inout Rj c i dst i src → v { ( rj_rr c 0 0 1 182 dst src 1 ) }

@ rj_cmov_rr inout Rj c i w i cc i dst i src → v { ( rj_rr c 0 w 1 + 64 cc dst src 0 ) }

@ rj_cmov_rf inout Rj c i w i cc i dst i s → v { ( rj_rm c 0 w 1 + 64 cc dst 3 -1 0 ( rj_home c s ) 0 ) }

@ rj_push inout Rj c i r → v { ( rj_rex c 0 0 0 r 0 ) ( rj_b c + 80 & r 7 ) }

@ rj_pop inout Rj c i r → v { ( rj_rex c 0 0 0 r 0 ) ( rj_b c + 88 & r 7 ) }

// lea dst, [base + idx<<sc + disp] (w=0: the 32-bit form, which wraps)
// An rbp / r13 base takes a displacement byte even for 0, and base + index
// + displacement is the slow, 3-cycle lea on Intel: unscaled, the two swap;
// scaled, dst takes the base first (a mov — no flags touched)
@ rj_lea inout Rj c i w i dst i base i idx i sc i disp → v {
    ? & & & == disp 0 >= idx 0 >= base 0 == 5 & base 7 {
        ? & & == sc 0 != idx 4 != 5 & idx 7 { ( rj_rm c 0 w 0 141 dst idx base 0 0 0 ) ^ v } {}
        ? & != dst idx != 5 & dst 7 { ( rj_mov_rr c w dst base ) ( rj_rm c 0 w 0 141 dst dst idx sc 0 0 ) ^ v } {}
    } {}
    ( rj_rm c 0 w 0 141 dst base idx sc disp 0 )
}

// [pfx] [REX] [0F] opc ModRM(reg, [rip + literal v]) — a wide constant as a
// memory operand. The disp32 is the instruction's last field (no immediate
// may follow), patched once the pool's place is known.
@ rj_ripop inout Rj c i pfx i w i esc i opc i reg i v → v {
    ? != pfx 0 { ( rj_b c pfx ) } {}
    ( rj_rex c w reg 0 0 0 )
    ? != esc 0 { ( rj_b c 15 ) } {}
    ( rj_b c opc )
    ( rj_b c | << & reg 7 3 5 )  // mod 00, rm 101: rip-relative
    : ~ i k 0
    : i nl ( vec_len [i] . c litv )
    : ~ i hit -1
    ~ < k nl { ? == ( vec_at [i] . c litv k ) v { = hit k = k nl } { = k + k 1 } }
    ? < hit 0 { = hit nl ( vec_push [i] . c litv v ) } {}
    ( vec_push [i] . c lsite ( rj_here c ) ) ( vec_push [i] . c lidx hit )
    ( rj_d c 0 )
}

// ── jumps and labels ────────────────────────────────────────────
// Labels 0..n-1 are records; n.. are the trap stubs (see rj_stub_*).
@ rj_jcc inout Rj c i cc i label → v {
    ( rj_b c 15 ) ( rj_b c + 128 cc ) ( rj_d c 0 )
    ( vec_push [i] . c pat_at - ( rj_here c ) 4 ) ( vec_push [i] . c pat_rec label )
}

@ rj_jmp inout Rj c i label → v {
    ( rj_b c 233 ) ( rj_d c 0 )
    ( vec_push [i] . c pat_at - ( rj_here c ) 4 ) ( vec_push [i] . c pat_rec label )
}

// a forward jump to a not-yet-known local offset: returns the rel32 site
@ rj_jcc_fwd inout Rj c i cc → i { ( rj_b c 15 ) ( rj_b c + 128 cc ) ( rj_d c 0 ) ^ - ( rj_here c ) 4 }

@ rj_jmp_fwd inout Rj c → i { ( rj_b c 233 ) ( rj_d c 0 ) ^ - ( rj_here c ) 4 }

// A forward jump lands here: control arrives from somewhere rax was not
// necessarily stored from, so rax no longer mirrors a slot (rj_ldf_fwd).
@ rj_land inout Rj c i site → v {
    ( rj_patch32 c site ( rj_here c ) )
    ( rj_set c ( rjs_raxs ) -1 )
}

// stub labels, after the n record labels
@ rj_stub_oob inout Rj c → i { ^ ( rj_get c ( rjs_n ) ) }

@ rj_stub_div0 inout Rj c → i { ^ + ( rj_get c ( rjs_n ) ) 1 }

@ rj_stub_gate inout Rj c → i { ^ + ( rj_get c ( rjs_n ) ) 2 }

@ rj_stub_ovf inout Rj c → i { ^ + ( rj_get c ( rjs_n ) ) 3 }

@ rj_stub_iovf inout Rj c → i { ^ + ( rj_get c ( rjs_n ) ) 4 }

@ rj_stub_inval inout Rj c → i { ^ + ( rj_get c ( rjs_n ) ) 5 }

@ rj_lab_entry inout Rj c → i { ^ + ( rj_get c ( rjs_n ) ) 6 }  // the memory entry (+28)

@ rj_lab_fast inout Rj c → i { ^ + ( rj_get c ( rjs_n ) ) 7 }  // the register-argument entry

@ rj_lab_table inout Rj c → i { ^ + ( rj_get c ( rjs_n ) ) 8 }  // the tail of the calls through the table

// condition nibbles: o 0 no 1 b 2 ae 3 e 4 ne 5 be 6 a 7 s 8 ns 9 p 10 np 11 l 12 ge 13 le 14 g 15
// compare micro-op (56..75) → the nibble that means "true"
@ rj_cmpcc i op → i {
    : i q % - op 56 10
    ? == q 0 { ^ 4 } {}
    ? == q 1 { ^ 5 } {}
    ? == q 2 { ^ 12 } {}
    ? == q 3 { ^ 2 } {}
    ? == q 4 { ^ 15 } {}
    ? == q 5 { ^ 7 } {}
    ? == q 6 { ^ 14 } {}
    ? == q 7 { ^ 6 } {}
    ? == q 8 { ^ 13 } {}
    ^ 3
}

// the nibble for the same test with the operands exchanged
@ rj_ccswap i cc → i {
    ? == cc 12 { ^ 15 } {}
    ? == cc 15 { ^ 12 } {}
    ? == cc 2 { ^ 7 } {}
    ? == cc 7 { ^ 2 } {}
    ? == cc 14 { ^ 13 } {}
    ? == cc 13 { ^ 14 } {}
    ? == cc 6 { ^ 3 } {}
    ? == cc 3 { ^ 6 } {}
    ^ cc
}

// ── what a record reads and writes ──────────────────────────────
// The template tier's memory-op table, verbatim: width*4 + signed*2 + store.
@ rj_memkind i op → i {
    ? | == op 18 == op 19 { ^ 32 } {}  // i64/f64.load
    ? == op 20 { ^ 18 } {}  // i32.load (sign-extends: the canonical i32)
    ? | == op 24 == op 182 { ^ 16 } {}  // f32.load, i64.load32_u
    ? == op 80 { ^ 18 } {}  // i64.load32_s
    ? | == op 23 == op 26 { ^ 8 } {}  // load16_u
    ? | == op 77 == op 79 { ^ 10 } {}  // load16_s
    ? | == op 21 == op 25 { ^ 4 } {}  // load8_u
    ? | == op 76 == op 78 { ^ 6 } {}  // load8_s
    ? | == op 27 == op 28 { ^ 33 } {}  // i64/f64.store
    ? | | == op 183 == op 31 == op 32 { ^ 17 } {}  // 4-byte stores
    ? | == op 178 == op 35 { ^ 9 } {}  // 2-byte stores
    ? | == op 29 == op 34 { ^ 5 } {}  // 1-byte stores
    ^ -1
}

// two-operand integer ALU: dst = B op C
@ rj_isalu i op → b { ^ | & >= op 0 <= op 12 | | | | == op 179 == op 180 == op 181 == op 184 == op 185 }

@ rj_isrot i op → b { ^ | | | == op 100 == op 101 == op 109 == op 110 }

// fused i64 pairs: dst = (B op1 C) op2 D
@ rj_isfused i op → b { ^ | & >= op 13 <= op 17 | | == op 22 == op 30 == op 33 }

// a record whose A field is a branch target (a word offset)
@ rj_hastarget i op → b {
    ? | | | == op 49 == op 54 == op 48 == op 45 { ^ T } {}
    ^ | | | == op 38 == op 177 == op 167 == op 168
}

// a record that leaves the block: anything with a target, or no fall-through
@ rj_isbranch i op → b {
    ? ( rj_hastarget op ) { ^ T } {}
    ^ | | | == op 169 == op 55 == op 172 == op 173
}

// a record whose emitted code calls out of the function (clobbers every
// caller-saved register)
@ rj_iscall i op → b { ^ | | | == op 50 == op 210 == op 170 | == op 163 == op 171 }

// The records this tier lowers; a function holding anything else stays on
// the template tier (or the interpreter).
@ rj_op_ok i op → b {
    ? >= op 512 { ^ & ( rj_bmi ) < op 1028 } {}  // the vector instructions (vec.nu): AVX2
    ? | ( rj_isalu op ) ( rj_isfused op ) { ^ T } {}
    ? & >= op 56 <= op 75 { ^ T } {}  // integer compares
    ? | | | == op 43 == op 44 == op 36 == op 37 { ^ T } {}  // eqz, wrap, extend_u
    ? & >= op 157 <= op 161 { ^ T } {}  // extendN_s
    ? & >= op 153 <= op 156 { ^ T } {}  // reinterprets
    ? | | == op 46 == op 47 == op 51 { ^ T } {}  // SEL MOV CONST
    ? | == op 52 == op 53 { ^ T } {}  // globals
    ? >= ( rj_memkind op ) 0 { ^ T } {}
    ? | | & >= op 205 <= op 208 == op 211 == op 212 { ^ T } {}  // fused int loads
    ? | | | == op 49 == op 54 == op 48 == op 45 { ^ T } {}
    ? | | == op 38 == op 177 | == op 167 == op 168 { ^ T } {}
    ? | | == op 169 == op 55 == op 172 { ^ T } {}
    ? | == op 50 == op 210 { ^ T } {}
    ? | & >= op 96 <= op 99 & >= op 105 <= op 108 { ^ T } {}  // div / rem
    ? == op 186 { ^ T } {}  // MULHU64 (a __multi3 call — interp.nu __m3_emit)
    ? == op 93 { ^ T } {}  // i32.clz
    ? ( rj_isrot op ) { ^ T } {}
    ? ( rj_isfloat op ) { ^ T } {}
    ? | | | == op 94 == op 95 == op 102 | == op 103 == op 104 { ^ T } {}  // ctz popcnt, i64 clz ctz popcnt
    ? | | == op 162 == op 163 == op 166 { ^ T } {}  // memory.size / grow, ref.is_null
    ? | == op 170 == op 171 { ^ T } {}  // call_indirect, the 0xfc bridge
    ^ F
}

// the float records this tier lowers
@ rj_isfbin i op → b { ^ | & >= op 39 <= op 42 & >= op 118 <= op 121 }  // f64 / f32 + - * /

@ rj_isfcmp i op → b { ^ & >= op 81 <= op 92 }

@ rj_isfconv i op → b { ^ | & >= op 143 <= op 152 & >= op 135 <= op 142 }  // conversions to/from float

@ rj_isfminmax i op → b { ^ | & >= op 122 <= op 124 & >= op 132 <= op 134 }  // min max copysign

@ rj_isfloat i op → b {
    ? | | ( rj_isfbin op ) ( rj_isfcmp op ) ( rj_isfconv op ) { ^ T } {}
    ? | | | == op 131 == op 117 == op 125 == op 126 { ^ T } {}  // sqrt, f64 abs/neg
    ? | == op 111 == op 112 { ^ T } {}  // f32 abs/neg
    ? | & >= op 127 <= op 130 & >= op 113 <= op 116 { ^ T } {}  // ceil floor trunc nearest (roundsd/ss)
    ? ( rj_isfminmax op ) { ^ T } {}
    ^ & >= op 194 <= op 201  // the fused f64 family
}

@ rj_use inout Rj c i s → v { ( vec_push [i] . c uslot s ) ( vec_push [i] . c uweb -1 ) }

@ rj_def inout Rj c i s → v { ( vec_push [i] . c dslot s ) ( vec_push [i] . c dweb -1 ) }

// a call record's signature word: canon<<32 | nparams<<16 | nresults
// (canon: call_indirect's expected type, canonicalised; -1 = unknown)
// (bit 31: a vector is among the parameters or the results)
@ rj_sig_np i sig → i { ^ ? < sig 0 0 & >> sig 16 32767 }

@ rj_sig_vec i sig → b { ^ & >= sig 0 != 0 & sig 2147483648 }

@ rj_sig_nr i sig → i { ^ ? < sig 0 0 & sig 65535 }

@ rj_sig_canon i sig → i { ^ ? < sig 0 -1 >> sig 32 }

// per call record: which of the callee's parameters are i32 (bit k), and
// whether its result is (bit 62), so an i32 argument is extended where it is
// passed rather than where it is made; without it every argument counts as
// read in full
@ rj_set_pi32 inout Rj c ( Vec i ) v → v {
    : i nv ( vec_len [i] v )
    : ~ i k 0
    ~ < k nv { ( vec_push [i] . c rpi32 ( vec_at [i] v k ) ) = k + k 1 }
}

@ rj_set_vectors inout Rj c ( Vec i ) masks i pv i rv → v {
    ( vec_extend [i] . c rvec masks )
    ( rj_set c ( rjs_pv ) pv )
    ( rj_set c ( rjs_rv ) rv )
}

@ rj_pi32 inout Rj c i r i k → b {
    ? & < r ( vec_len [i] . c rpi32 ) < k 63 { ^ != 0 & ( rj_shr ( vec_at [i] . c rpi32 r ) k ) 1 } {}
    ^ F
}

// is this function's own parameter k an i32?
@ rj_own32 inout Rj c i k → b { ^ & < k ( vec_len [i] . c ltype ) == 0 ( vec_at [i] . c ltype k ) }

// Argument k of call record r (use o) is an i32 whose web skips the sign
// extension: a call through memory must do it, where the interpreter reads
// arguments too.
@ rj_argext inout Rj c i r i k i o → b {
    : i w ( vec_at [i] . c uweb o )
    ? < w 0 { ^ F } {}  // a constant: canonical in the pool
    ^ & ( rj_pi32 c r k ) == 0 ( vec_at [i] . c wsens w )
}

// The slot id of argument or result k at slot s: both halves of a vector
// name it by its low one.
@ rj_vslot inout Rj c i s i k i mask → i {
    ? == mask 0 { ^ s } {}  // (with a vector there are 62 slots at most: __rj_try)
    ? != 0 & ( rj_shr mask k ) 1 { ^ + ( rj_get c ( rjs_vb ) ) s } {}
    ? & > k 0 != 0 & ( rj_shr mask - k 1 ) 1 { ^ - + ( rj_get c ( rjs_vb ) ) s 1 } {}
    ^ s
}

@ rj_vmask inout Rj c i r i res → i {
    : i k + * r 2 res
    ^ ? < k ( vec_len [i] . c rvec ) ( vec_at [i] . c rvec k ) 0
}

// the constant offset of a vector load or store
@ rj_voffset inout Rj c i r → i {
    : i sub - ( rj_rw c r 0 ) 512
    ? < sub 0 { ^ 0 } {}
    ? & >= sub 84 <= sub 87 { ^ >> ( rj_rw c r 4 ) 8 } {}
    ^ ? | <= sub 11 & >= sub 88 <= sub 93 ( rj_rw c r 3 ) 0
}

// a vector record's: every vector operand by its id in the bank
@ rj_vdecode inout Rj c i op i a i b i cc i d → v {
    : i vb ( rj_get c ( rjs_vb ) )
    ? == op 1024 { ( rj_use c + vb b ) ( rj_def c + vb a ) ^ v } {}  // VMOV
    ? == op 1025 { ( rj_use c + vb b ) ( rj_use c + vb cc ) ( rj_use c d ) ( rj_def c + vb a ) ^ v } {}  // VSEL
    ? == op 1026 { ( rj_def c + vb a ) ^ v } {}  // VGG
    ? == op 1027 { ( rj_use c + vb b ) ^ v } {}  // VGS
    : i sub - op 512
    : i sh ( simd_shape sub )
    ? != 0 & sh 256 { ( rj_use c a ) } {}
    ? != 0 & sh 3 { ( rj_use c ? != 0 & sh 2 + vb b b ) } {}
    ? != 0 & sh 12 { ( rj_use c ? != 0 & sh 8 + vb cc cc ) } {}
    ? != 0 & sh 48 { ( rj_use c ? != 0 & sh 32 + vb d d ) } {}
    ? != 0 & sh 192 { ( rj_def c ? != 0 & sh 128 + vb a a ) } {}
}

// Decode record r's uses and defs, in the fixed per-op order the emitter
// reads them back in.
@ rj_decode inout Rj c i r → v {
    : i op ( rj_rw c r 0 )
    : i a ( rj_rw c r 1 )
    : i b ( rj_rw c r 2 )
    : i cc ( rj_rw c r 3 )
    : i d ( rj_rw c r 4 )
    : i w5 ( rj_rw c r 5 )
    ? | | | | ( rj_isalu op ) & >= op 56 <= op 75 & >= op 96 <= op 99 & >= op 105 <= op 108 ( rj_isrot op ) {
        ( rj_use c b ) ( rj_use c cc ) ( rj_def c a ) ^ v
    } {}
    ? >= op 512 { ( rj_vdecode c op a b cc d ) ^ v } {}
    ? == op 186 { ( rj_use c b ) ( rj_use c cc ) ( rj_def c a ) ^ v } {}  // MULHU64
    ? ( mid_isnew op ) {
        ? == op ( mid_mulw ) { ( rj_use c b ) ( rj_use c cc ) ( rj_def c a ) ( rj_def c d ) ^ v } {}
        ? | == op ( mid_swap32 ) == op ( mid_swap64 ) { ( rj_use c b ) ( rj_def c a ) ^ v } {}
        ? == op ( mid_fwd ) { ( rj_use c b ) ? != d 0 { ( rj_use c cc ) } {} ( rj_def c a ) ^ v } {}
        ? == op ( mid_adc ) {
            ( rj_use c b ) ( rj_use c cc ) ( rj_use c d )
            : i y >> w5 32
            ? > y 0 { ( rj_use c - y 1 ) } {}
            ( rj_def c a )
        } {}
        ^ v
    } {}
    ? | | ( rj_isfbin op ) ( rj_isfcmp op ) ( rj_isfminmax op ) { ( rj_use c b ) ( rj_use c cc ) ( rj_def c a ) ^ v } {}
    ? | | | | == op 94 == op 95 == op 102 == op 103 | == op 104 == op 166 { ( rj_use c b ) ( rj_def c a ) ^ v } {}
    ? | | == op 111 == op 112 & >= op 113 <= op 116 { ( rj_use c b ) ( rj_def c a ) ^ v } {}
    ? == op 162 { ( rj_def c a ) ^ v } {}
    ? == op 163 { ( rj_use c b ) ( rj_def c a ) ^ v } {}
    ? == op 171 {  // FCB: pops operands from C up, pushes one result back to C
        : ~ i k 0
        ~ < k >> d 1 { ( rj_use c + cc k ) = k + k 1 }
        ? != 0 & d 1 { ( rj_def c cc ) } {}
        ^ v
    } {}
    ? == op 170 {  // call_indirect: the args, then the table index (C)
        : i sig ( vec_at [i] . c rsig r )
        ? < sig 0 { ( rj_fail c 3 ) ^ v } {}
        : ~ i k 0
        ~ < k ( rj_sig_np sig ) { ( rj_use c ( rj_vslot c + b k k ( rj_vmask c r 0 ) ) ) = k + k 1 }
        ( rj_use c cc )
        = k 0
        ~ < k ( rj_sig_nr sig ) { ( rj_def c ( rj_vslot c + b k k ( rj_vmask c r 1 ) ) ) = k + k 1 }
        ^ v
    } {}
    ? | | ( rj_isfconv op ) | | == op 131 == op 117 | == op 125 == op 126 & >= op 127 <= op 130 { ( rj_use c b ) ( rj_def c a ) ^ v } {}
    ? | == op 194 | == op 195 == op 196 { ( rj_use c b ) ( rj_use c d ) ( rj_def c a ) ^ v } {}  // A=dst B=base D=x
    ? == op 197 { ( rj_use c a ) ( rj_use c b ) ( rj_use c cc ) ^ v } {}  // ADDSTOREF64: A=addr B C
    ? & >= op 198 <= op 201 { ( rj_use c b ) ( rj_use c cc ) ( rj_use c d ) ( rj_def c a ) ^ v } {}
    ? ( rj_isfused op ) { ( rj_use c b ) ( rj_use c cc ) ( rj_use c d ) ( rj_def c a ) ^ v } {}
    ? | | | | == op 43 == op 44 == op 36 == op 37 == op 47 { ( rj_use c b ) ( rj_def c a ) ^ v } {}
    ? | | & >= op 157 <= op 161 & >= op 153 <= op 156 == op 93 { ( rj_use c b ) ( rj_def c a ) ^ v } {}
    ? == op 46 { ( rj_use c b ) ( rj_use c cc ) ( rj_use c d ) ( rj_def c a ) ^ v } {}  // SEL: T F cond
    ? | == op 51 == op 52 { ( rj_def c a ) ^ v } {}  // CONST / global.get
    ? == op 53 { ( rj_use c b ) ^ v } {}  // global.set
    : i mk ( rj_memkind op )
    ? >= mk 0 {
        ? == 0 & mk 1 { ( rj_use c b ) ( rj_use c d ) ( rj_def c a ) } { ( rj_use c a ) ( rj_use c b ) }
        ^ v
    } {}
    ? | | == op 205 == op 206 | == op 211 == op 212 { ( rj_use c b ) ( rj_use c d ) ( rj_def c a ) ^ v } {}
    ? | == op 207 == op 208 { ( rj_use c b ) ( rj_use c d ) ( rj_use c & w5 4294967295 ) ( rj_def c a ) ^ v } {}
    ? | | == op 49 == op 167 == op 172 { ^ v } {}  // moves of BRM live on its edge block
    ? | | | == op 54 == op 48 == op 168 == op 169 { ( rj_use c b ) ^ v } {}
    ? == op 45 { ( rj_use c b ) ( rj_use c cc ) ^ v } {}
    ? | == op 38 == op 177 { ( rj_use c cc ) ( rj_use c d ) ( rj_use c & w5 2097151 ) ( rj_def c b ) ^ v } {}
    ? == op 55 {
        : ~ i k 0
        ~ < k b { ( rj_use c ( rj_vslot c + a k k ( rj_get c ( rjs_rv ) ) ) ) = k + k 1 }
        ^ v
    } {}
    ? | == op 50 == op 210 {
        : i sig ( vec_at [i] . c rsig r )
        ? < sig 0 { ( rj_fail c 3 ) ^ v } {}
        : ~ i k 0
        ~ < k ( rj_sig_np sig ) { ( rj_use c ( rj_vslot c + b k k ( rj_vmask c r 0 ) ) ) = k + k 1 }
        = k 0
        ~ < k ( rj_sig_nr sig ) { ( rj_def c ( rj_vslot c + b k k ( rj_vmask c r 1 ) ) ) = k + k 1 }
        ^ v
    } {}
    ( rj_fail c 2 )
}

// ── blocks ──────────────────────────────────────────────────────
@ rj_tgtrec i w → i { ^ / w 6 }  // branch targets are word offsets

// branch target of a record with one (A field), else -1
@ rj_target inout Rj c i r → i {
    : i op ( rj_rw c r 0 )
    ? ( rj_hastarget op ) { ^ ( rj_tgtrec ( rj_rw c r 1 ) ) } {}
    ^ -1
}

// t is a branch target of record r: 2 marks a loop head (a backward target)
@ rj_mark inout Rj c i t i r → v {
    ? <= t r { ( vec_put [i] . c tgt t 2 ) } { ? == 0 ( vec_at [i] . c tgt t ) { ( vec_put [i] . c tgt t 1 ) } {} }
}

// new edge block for branch record r → target record t moving n values
@ rj_edge inout Rj c i r i t i dst i src i n → i {
    : i k ( vec_len [i] . c bfirst )
    ( vec_push [i] . c bfirst r ) ( vec_push [i] . c blast -1 ) ( vec_push [i] . c btgt t )
    ( vec_push [i] . c bmd dst ) ( vec_push [i] . c bms src ) ( vec_push [i] . c bmn n )
    ^ k
}

@ rj_blocks inout Rj c → v {
    : i n ( rj_get c ( rjs_n ) )
    : ~ i r 0
    ~ < r n { ( vec_push [i] . c tgt 0 ) ( vec_push [i] . c rblk -1 ) ( vec_push [i] . c eblk -1 ) = r + r 1 }
    // targets, validated: every one must be a real record
    = r 0
    ~ < r n {
        : i t ( rj_target c r )
        ? >= t 0 { ? < t n { ( rj_mark c t r ) } { ( rj_fail c 4 ) } } {}
        ? == ( rj_rw c r 0 ) 169 {
            : i ab ( rj_rw c r 1 )
            : i rows + ( rj_rw c r 3 ) 1
            : ~ i k 0
            ~ < k rows {
                : i tw ( vec_at [i] . c aux + ab * k 4 )
                : i t2 ? < tw 0 -1 ( rj_tgtrec tw )
                ? & >= t2 0 < t2 n { ( rj_mark c t2 r ) } { ( rj_fail c 4 ) }
                = k + k 1
            }
        } {}
        = r + r 1
    }
    ? ( rj_failed c ) { ^ v } {}
    // real blocks: a leader is record 0, a target, or follows a branch
    = r 0
    : ~ i start 0
    ~ < r n {
        : ~ b last T
        ? < + r 1 n { = last | ( rj_isbranch ( rj_rw c r 0 ) ) != 0 ( vec_at [i] . c tgt + r 1 ) } {}
        ? last {
            : i k ( vec_len [i] . c bfirst )
            ( vec_push [i] . c bfirst start ) ( vec_push [i] . c blast + r 1 ) ( vec_push [i] . c btgt -1 )
            ( vec_push [i] . c bmd 0 ) ( vec_push [i] . c bms 0 ) ( vec_push [i] . c bmn 0 )
            : ~ i q start
            ~ <= q r { ( vec_put [i] . c rblk q k ) = q + q 1 }
            = start + r 1
        } {}
        = r + r 1
    }
    : i nreal ( vec_len [i] . c bfirst )
    ( rj_set c ( rjs_nreal ) nreal )
    // successor lists; edge blocks are appended as they are needed
    : ( Vec i ) esucc ( vec_new [i] )  // target block of each edge block, in order
    : ~ i k 0
    ~ < k nreal {
        ( vec_push [i] . c soff ( vec_len [i] . c ssucc ) )
        : i lr - ( vec_at [i] . c blast k ) 1
        : i op ( rj_rw c lr 0 )
        : i fall + k 1
        ? == op 49 { ( vec_push [i] . c ssucc ( vec_at [i] . c rblk ( rj_target c lr ) ) ) } {
            ? | | | | == op 54 == op 48 == op 45 == op 38 == op 177 {
                ( vec_push [i] . c ssucc ( vec_at [i] . c rblk ( rj_target c lr ) ) )
                ( vec_push [i] . c ssucc fall )
            } {
                ? == op 167 {  // br with results: an edge block carries the moves
                    : i e ( rj_edge c lr ( rj_target c lr ) ( rj_rw c lr 2 ) ( rj_rw c lr 3 ) ( rj_rw c lr 4 ) )
                    ( vec_put [i] . c eblk lr e )
                    ( vec_push [i] esucc ( vec_at [i] . c rblk ( rj_target c lr ) ) )
                    ( vec_push [i] . c ssucc e )
                } {
                    ? == op 168 {
                        : i pk ( rj_rw c lr 3 )
                        : i e ( rj_edge c lr ( rj_target c lr ) >> pk 20 & pk 1048575 ( rj_rw c lr 4 ) )
                        ( vec_put [i] . c eblk lr e )
                        ( vec_push [i] esucc ( vec_at [i] . c rblk ( rj_target c lr ) ) )
                        ( vec_push [i] . c ssucc e )
                        ( vec_push [i] . c ssucc fall )
                    } {
                        ? == op 169 {
                            : i ab ( rj_rw c lr 1 )
                            : i rows + ( rj_rw c lr 3 ) 1
                            : ~ i q 0
                            ~ < q rows {
                                : i rb + ab * q 4
                                : i t ( rj_tgtrec ( vec_at [i] . c aux rb ) )
                                : i mn ( vec_at [i] . c aux + rb 3 )
                                ? > mn 0 {
                                    : i e ( rj_edge c lr t ( vec_at [i] . c aux + rb 1 ) ( vec_at [i] . c aux + rb 2 ) mn )
                                    ? < ( vec_at [i] . c eblk lr ) 0 { ( vec_put [i] . c eblk lr e ) } {}
                                    ( vec_push [i] esucc ( vec_at [i] . c rblk t ) )
                                    ( vec_push [i] . c ssucc e )
                                } { ( vec_push [i] . c ssucc ( vec_at [i] . c rblk t ) ) }
                                = q + q 1
                            }
                        } {
                            ? | | == op 55 == op 172 == op 173 {} {
                                ? < fall nreal { ( vec_push [i] . c ssucc fall ) } { ( rj_fail c 5 ) }  // fell off the end
                            }
                        }
                    }
                }
            }
        }
        = k + k 1
    }
    : i nb ( vec_len [i] . c bfirst )
    = k nreal
    ~ < k nb {
        ( vec_push [i] . c soff ( vec_len [i] . c ssucc ) )
        ( vec_push [i] . c ssucc ( vec_at [i] esucc - k nreal ) )
        = k + k 1
    }
    ( vec_push [i] . c soff ( vec_len [i] . c ssucc ) )
    ( rj_set c ( rjs_nb ) nb )
}

// ── liveness ────────────────────────────────────────────────────
@ rj_isconst inout Rj c i s0 → b { : i s ( rj_slot c s0 ) ^ & >= s ( rj_get c ( rjs_nl ) ) < s ( rj_get c ( rjs_sb ) ) }

// logical shift right (>> is arithmetic on i)
@ rj_shr i a i n → i { ^ ? == n 0 a & >> a n - << 1 - 64 n 1 }

@ rj_bit ( Vec i ) v i base i s → b { ^ != 0 & ( rj_shr ( vec_at [i] v + base >> s 6 ) & s 63 ) 1 }

@ rj_bset ( Vec i ) v i base i s → v {
    : i k + base >> s 6
    ( vec_put [i] v k | ( vec_at [i] v k ) << 1 & s 63 )
}

@ rj_gen1 inout Rj c ( Vec i ) gen ( Vec i ) kill i base i s → v {
    ? ( rj_isconst c s ) { ^ v } {}
    ? ( rj_bit kill base s ) {} { ( rj_bset gen base s ) }
}

@ rj_live inout Rj c → v {
    : i nb ( rj_get c ( rjs_nb ) )
    : i nreal ( rj_get c ( rjs_nreal ) )
    : i w / + ( rj_nid c ) 63 64
    ( rj_set c ( rjs_w ) w )
    : ( Vec i ) gen ( vec_new [i] )
    : ( Vec i ) kill ( vec_new [i] )
    : ~ i k 0
    : i tot * nb w
    ~ < k tot { ( vec_push [i] gen 0 ) ( vec_push [i] kill 0 ) ( vec_push [i] . c lin 0 ) ( vec_push [i] . c lout 0 ) = k + k 1 }
    = k 0
    ~ < k nb {
        : i base * k w
        ? < k nreal {
            : ~ i r ( vec_at [i] . c bfirst k )
            : i re ( vec_at [i] . c blast k )
            ~ < r re {
                : ~ i o ( vec_at [i] . c uoff r )
                : i oe ( vec_at [i] . c uoff + r 1 )
                ~ < o oe { ( rj_gen1 c gen kill base ( vec_at [i] . c uslot o ) ) = o + o 1 }
                = o ( vec_at [i] . c doff r )
                : i de ( vec_at [i] . c doff + r 1 )
                ~ < o de { ( rj_bset kill base ( vec_at [i] . c dslot o ) ) = o + o 1 }
                = r + r 1
            }
        } {
            : i ms ( vec_at [i] . c bms k )
            : i md ( vec_at [i] . c bmd k )
            : i mn ( vec_at [i] . c bmn k )
            : ~ i q 0
            ~ < q mn { ( rj_gen1 c gen kill base + ms q ) = q + q 1 }
            = q 0
            ~ < q mn { ( rj_bset kill base + md q ) = q + q 1 }
        }
        = k + k 1
    }
    // iterate to the fixed point, later blocks first (the records run forward)
    : ~ b changed T
    ~ changed {
        = changed F
        = k - nb 1
        ~ >= k 0 {
            : i base * k w
            : i s0 ( vec_at [i] . c soff k )
            : i s1 ( vec_at [i] . c soff + k 1 )
            : ~ i j 0
            ~ < j w {
                : ~ i o 0
                : ~ i q s0
                ~ < q s1 { = o | o ( vec_at [i] . c lin + * ( vec_at [i] . c ssucc q ) w j ) = q + q 1 }
                : i ni | ( vec_at [i] gen + base j ) & o ^^ ( vec_at [i] kill + base j ) -1
                ? | != ni ( vec_at [i] . c lin + base j ) != o ( vec_at [i] . c lout + base j ) {
                    ( vec_put [i] . c lin + base j ni ) ( vec_put [i] . c lout + base j o )
                    = changed T
                } {}
                = j + j 1
            }
            = k - k 1
        }
    }
}

// ── webs ────────────────────────────────────────────────────────
// A raw web id names one definition, or the value of a slot that enters a
// block where paths meet; union-find merges the ids that reach a common
// use. Every id of a set belongs to the same slot — merges only ever join a
// block's live-out value of slot s with a successor's live-in value of s.
@ rj_newraw inout Rj c i s → i {
    : i id ( vec_len [i] . c uf )
    ( vec_push [i] . c uf id ) ( vec_push [i] . c nslot s )
    ^ id
}

@ rj_find inout Rj c i x0 → i {
    : ~ i x x0
    ~ != ( vec_at [i] . c uf x ) x {
        : i gp ( vec_at [i] . c uf ( vec_at [i] . c uf x ) )
        ( vec_put [i] . c uf x gp )  // path halving
        = x gp
    }
    ^ x
}

@ rj_union inout Rj c i a i bb → v {
    : i ra ( rj_find c a )
    : i rb ( rj_find c bb )
    ? < ra rb { ( vec_put [i] . c uf rb ra ) } { ? > ra rb { ( vec_put [i] . c uf ra rb ) } {} }
}

// the set bits of words [base, base+w) of v, ascending
@ rj_bits ( Vec i ) v i base i w ( Vec i ) out → v {
    ( vec_clear [i] out )
    : ~ i j 0
    ~ < j w {
        : ~ i x ( vec_at [i] v + base j )
        ~ != x 0 {
            ( vec_push [i] out + * j 64 # i ( nurl_ctz # u64 x ) )
            = x & x - x 1
        }
        = j + j 1
    }
}

// Slot id s was written: what shared its bytes is gone, so that a value
// read the other way than it was written fails the compile (reason 6 or 8),
// and tier 7 or the interpreter runs the function.
@ rj_overlap inout Rj c ( Vec i ) curw i s → v {
    : i vb ( rj_get c ( rjs_vb ) )
    ? == vb 0 { ^ v } {}
    : i t ( rj_slot c s )
    ? < s vb {
        ( vec_put [i] curw + vb t -1 )
        ? > t 0 { ( vec_put [i] curw - + vb t 1 -1 ) } {}
        ^ v
    } {}
    ( vec_put [i] curw t -1 ) ( vec_put [i] curw + t 1 -1 )
    // (vectors that overlap this one by half)
    ? < + s 1 ( rj_nid c ) { ( vec_put [i] curw + s 1 -1 ) } {}
    ? > s vb { ( vec_put [i] curw - s 1 -1 ) } {}
}

@ rj_webs inout Rj c → v {
    : i nb ( rj_get c ( rjs_nb ) )
    : i nreal ( rj_get c ( rjs_nreal ) )
    : i ns ( rj_nid c )
    : i w ( rj_get c ( rjs_w ) )
    // the ways into each block, and the last block one comes from; the
    // function's entry is a way into block 0
    : ( Vec i ) ways ( vec_new [i] )
    : ( Vec i ) from ( vec_new [i] )
    ( ra_fill ways nb 0 ) ( ra_fill from nb -1 )
    ( vec_put [i] ways 0 1 )
    : ~ i k 0
    ~ < k nb {
        : ~ i q ( vec_at [i] . c soff k )
        : i qe ( vec_at [i] . c soff + k 1 )
        ~ < q qe {
            : i t ( vec_at [i] . c ssucc q )
            ( vec_put [i] ways t + ( vec_at [i] ways t ) 1 ) ( vec_put [i] from t k )
            = q + q 1
        }
        = k + k 1
    }
    // inweb lists the ids that enter a block, slots ascending. Where paths
    // meet they are new. A block with one way in, from an earlier block,
    // goes on with that block's values: it gets them in a list too, or none
    // at all (`from` = -2) when it is the next block and nothing came between.
    : ( Vec i ) bits ( vec_new [i] )
    : ( Vec i ) slots ( vec_new [i] )  // inweb's slots
    = k 0
    ~ < k nb {
        ( vec_push [i] . c inoff ( vec_len [i] . c inweb ) )
        : i f ( vec_at [i] from k )
        : b one & & == 1 ( vec_at [i] ways k ) >= f 0 < f k
        ? & & one == f - k 1 < k nreal { ( vec_put [i] from k -2 ) } {
            ? ! one { ( vec_put [i] from k -1 ) } {}
            ( rj_bits . c lin * k w w bits )
            : i nq ( vec_len [i] bits )
            : ~ i q 0
            ~ < q nq {
                : i s ( vec_at [i] bits q )
                ( vec_push [i] slots s ) ( vec_push [i] . c inweb ? one -1 ( rj_newraw c s ) )
                = q + q 1
            }
        }
        = k + k 1
    }
    ( vec_push [i] . c inoff ( vec_len [i] . c inweb ) )
    // the entry block's live-in values are defined by the prologue
    : ~ i q 0
    ~ < q ( vec_at [i] . c inoff 1 ) { ( vec_push [i] . c entw ( vec_at [i] . c inweb q ) ) = q + q 1 }
    : ( Vec i ) curw ( vec_new [i] )  // per slot: the id of the value it holds
    ( ra_fill curw ns -1 )
    = k 0
    ~ < k nb {
        ( vec_push [i] . c emoff ( vec_len [i] . c emu ) )
        = q ( vec_at [i] . c inoff k )
        : i i1 ( vec_at [i] . c inoff + k 1 )
        ~ < q i1 { ( vec_put [i] curw ( vec_at [i] slots q ) ( vec_at [i] . c inweb q ) ) = q + q 1 }
        ? < k nreal {
            : ~ i r ( vec_at [i] . c bfirst k )
            : i re ( vec_at [i] . c blast k )
            ~ < r re {
                : ~ i o ( vec_at [i] . c uoff r )
                : i oe ( vec_at [i] . c uoff + r 1 )
                ~ < o oe {
                    : i s ( vec_at [i] . c uslot o )
                    ? ( rj_isconst c s ) {} {
                        : i cw ( vec_at [i] curw s )
                        ? < cw 0 { ( rj_fail c 6 ) } { ( vec_put [i] . c uweb o cw ) }
                    }
                    = o + o 1
                }
                = o ( vec_at [i] . c doff r )
                : i de ( vec_at [i] . c doff + r 1 )
                ~ < o de {
                    : i s ( vec_at [i] . c dslot o )
                    ? ( rj_isconst c s ) { ( rj_fail c 7 ) } {
                        : i id ( rj_newraw c s )
                        ( vec_put [i] . c dweb o id ) ( vec_put [i] curw s id )
                        ( rj_overlap c curw s )
                    }
                    = o + o 1
                }
                = r + r 1
            }
        } {
            : i ms ( vec_at [i] . c bms k )
            : i md ( vec_at [i] . c bmd k )
            : i mn ( vec_at [i] . c bmn k )
            : ~ i m 0
            ~ < m mn {  // a parallel copy: every source is read first
                : i s + ms m
                ? ( rj_isconst c s ) { ( vec_push [i] . c emu -1 ) } {
                    : i cw ( vec_at [i] curw s )
                    ? < cw 0 { ( rj_fail c 6 ) ( vec_push [i] . c emu -1 ) } { ( vec_push [i] . c emu cw ) }
                }
                = m + m 1
            }
            = m 0
            ~ < m mn {
                : i s + md m
                : i id ( rj_newraw c s )
                ( vec_push [i] . c emd id ) ( vec_put [i] curw s id )
                ( rj_overlap c curw s )
                = m + m 1
            }
        }
        // join the values leaving this block with what each successor
        // expects, or hand them on to one nothing else leads to
        : ~ i sq ( vec_at [i] . c soff k )
        : i se ( vec_at [i] . c soff + k 1 )
        ~ < sq se {
            : i t ( vec_at [i] . c ssucc sq )
            : i f ( vec_at [i] from t )
            = q ( vec_at [i] . c inoff t )
            : i t1 ( vec_at [i] . c inoff + t 1 )
            ~ < q t1 {
                : i cw ( vec_at [i] curw ( vec_at [i] slots q ) )
                ? < cw 0 { ( rj_fail c 8 ) } {
                    ? >= f 0 { ( vec_put [i] . c inweb q cw ) } {
                        : i id ( vec_at [i] . c inweb q )
                        ? != cw id { ( rj_union c cw id ) } {}
                    }
                }
                = q + q 1
            }
            = sq + sq 1
        }
        = k + k 1
    }
    ( vec_push [i] . c emoff ( vec_len [i] . c emu ) )
}

// ── per-web facts ───────────────────────────────────────────────
// Use k / the def of op: 1 when it is an integer value, 2 a float, 0 no
// opinion (moves, selects and calls carry whatever they are handed).
@ rj_ucls i op i k → i {
    ? >= op 512 {
        ? >= op 1024 { ^ ? == k 2 1 2 } {}  // (VSEL's condition)
        : i sub - op 512
        : i sh ( simd_shape sub )
        // which operand use k is: a store's address comes first
        : i q ? != 0 & sh 256 - k 1 k
        ? < q 0 { ^ 1 } {}
        ? != 0 & sh ? == q 0 2 ? == q 1 8 32 { ^ 2 } {}
        ^ ? | | == sub 19 == sub 20 | == sub 32 == sub 34 2 1
    } {}
    ? | == op 28 == op 31 { ^ ? == k 1 2 1 } {}  // f64/f32.store: the value is a float
    ? | == op 153 == op 154 { ^ 2 } {}  // reinterpret float → int: reads a float
    ? | | ( rj_isfbin op ) ( rj_isfcmp op ) ( rj_isfminmax op ) { ^ 2 } {}
    ? | | & >= op 135 <= op 142 & >= op 113 <= op 117 | == op 111 == op 112 { ^ 2 } {}  // float-sourced truncations and unaries
    ? | | | | | == op 131 == op 117 == op 152 == op 147 & >= op 127 <= op 130 & >= op 198 <= op 201 { ^ 2 } {}
    ? | == op 125 == op 126 { ^ 0 } {}  // a sign-bit op works on either side
    ? & >= op 194 <= op 196 { ^ ? == k 1 2 1 } {}  // the base is an address, x a float
    ? == op 197 { ^ ? == k 0 1 2 } {}
    ? | | | == op 47 == op 46 == op 55 | == op 50 == op 210 { ^ 0 } {}
    ^ 1
}

@ rj_dcls i op → i {
    ? >= op 512 { ^ ? | | >= op 1024 != 0 & 128 ( simd_shape - op 512 ) | == op 543 == op 545 2 1 } {}  // (f32 and f64 lanes)
    ? | | | == op 19 == op 24 == op 155 == op 156 { ^ 2 } {}  // float loads, reinterpret int → float
    ? & >= op 135 <= op 142 { ^ 1 } {}  // truncations produce integers
    ? | | ( rj_isfbin op ) ( rj_isfconv op ) | | == op 131 == op 117 & >= op 127 <= op 130 { ^ 2 } {}
    ? | | ( rj_isfminmax op ) & >= op 111 <= op 116 F { ^ 2 } {}
    ? | & >= op 194 <= op 196 & >= op 198 <= op 201 { ^ 2 } {}
    ? | == op 125 == op 126 { ^ 0 } {}
    ? | | | == op 47 == op 46 == op 51 | == op 50 == op 210 { ^ 0 } {}
    ^ 1
}

@ rj_vote inout Rj c i wv i cls i wt → v {
    ? == cls 1 { ( vec_put [i] . c wcls wv + ( vec_at [i] . c wcls wv ) * wt 65536 ) } {}
    ? == cls 2 { ( vec_put [i] . c wcls wv + ( vec_at [i] . c wcls wv ) wt ) } {}
}

@ rj_addwt inout Rj c i wv i wt → v { ( vec_put [i] . c wwt wv + ( vec_at [i] . c wwt wv ) wt ) }

@ rj_hint inout Rj c i dw i sw → v { ? & >= dw 0 >= sw 0 { ? < ( vec_at [i] . c whint dw ) 0 { ( vec_put [i] . c whint dw sw ) } {} } {} }

@ rj_canon inout Rj c → v {
    : i nraw ( vec_len [i] . c uf )
    : ( Vec i ) dense ( vec_new [i] )
    : ~ i k 0
    ~ < k nraw { ( vec_push [i] dense -1 ) = k + k 1 }
    : ~ i nw 0
    = k 0
    ~ < k nraw {
        : i rt ( rj_find c k )
        ? < ( vec_at [i] dense rt ) 0 {
            ( vec_put [i] dense rt nw )
            ( vec_push [i] . c wslot ( vec_at [i] . c nslot rt ) )
            ( vec_push [i] . c wcls 0 ) ( vec_push [i] . c wwt 0 )
            ( vec_push [i] . c wuse 0 ) ( vec_push [i] . c wloc ( rjl_mem ) )
            ( vec_push [i] . c whint -1 ) ( vec_push [i] . c wbase 0 ) ( vec_push [i] . c wsens 0 ) ( vec_push [i] . c wzx 0 )
            = nw + nw 1
        } {}
        = k + k 1
    }
    ( rj_set c ( rjs_nw ) nw )
    // every id list now speaks dense web numbers
    : ~ i q 0
    : i nu ( vec_len [i] . c uweb )
    ~ < q nu { : i x ( vec_at [i] . c uweb q ) ? >= x 0 { ( vec_put [i] . c uweb q ( vec_at [i] dense ( rj_find c x ) ) ) } {} = q + q 1 }
    = q 0
    : i nd ( vec_len [i] . c dweb )
    ~ < q nd { : i x ( vec_at [i] . c dweb q ) ? >= x 0 { ( vec_put [i] . c dweb q ( vec_at [i] dense ( rj_find c x ) ) ) } {} = q + q 1 }
    = q 0
    : i ne ( vec_len [i] . c emu )
    ~ < q ne {
        : i x ( vec_at [i] . c emu q )
        ? >= x 0 { ( vec_put [i] . c emu q ( vec_at [i] dense ( rj_find c x ) ) ) } {}
        ( vec_put [i] . c emd q ( vec_at [i] dense ( rj_find c ( vec_at [i] . c emd q ) ) ) )
        = q + q 1
    }
    = q 0
    : i nen ( vec_len [i] . c entw )
    ~ < q nen { ( vec_put [i] . c entw q ( vec_at [i] dense ( rj_find c ( vec_at [i] . c entw q ) ) ) ) = q + q 1 }
    = q 0
    : i nin ( vec_len [i] . c inweb )
    ~ < q nin { : i x ( vec_at [i] . c inweb q ) ? >= x 0 { ( vec_put [i] . c inweb q ( vec_at [i] dense ( rj_find c x ) ) ) } {} = q + q 1 }
}

// loop weights: every backward branch multiplies the span it closes by 8
// A loop counts once, from its head to its furthest back edge — each
// `continue` is another branch to the same head, not another level.
@ rj_depths inout Rj c → v {
    : i n ( rj_get c ( rjs_n ) )
    : ( Vec i ) far ( vec_new [i] )
    : ~ i r 0
    ~ < r n { ( vec_push [i] . c depth 1 ) ( vec_push [i] far -1 ) ( vec_push [i] . c lhead -1 ) ( vec_push [i] . c lend -1 ) = r + r 1 }
    = r 0
    ~ < r n {
        : i t ( rj_target c r )
        ? & >= t 0 <= t r { ? > r ( vec_at [i] far t ) { ( vec_put [i] far t r ) } {} } {}
        = r + r 1
    }
    : ~ i t 0
    ~ < t n {
        : i e ( vec_at [i] far t )
        ? >= e 0 {
            : ~ i k t
            ~ <= k e {
                : i dw ( vec_at [i] . c depth k )
                ? < dw 32768 { ( vec_put [i] . c depth k * dw 8 ) } {}
                ( vec_put [i] . c lhead k t ) ( vec_put [i] . c lend k e )  // heads ascend: the innermost loop writes last
                = k + k 1
            }
        } {}
        = t + t 1
    }
}

// Does use k of op read bits 32..63 of its operand? Every i32 a slot holds
// is sign-extended (the predecoder drops i64.extend_i32_s on the strength
// of it), but only these consumers can tell: an i32 def whose web feeds none
// of them skips the movsxd. Copies (MOV, SEL's values, edge moves) pass the
// question on to their destination instead of answering it.
@ rj_usens i op i k → b {
    ? >= op 512 { ^ | | == op 530 == op 542 | == op 532 == op 546 } {}  // the 64-bit splats and lane writes
    ? | | ( rj_isalu op ) & >= op 56 <= op 65 & >= op 96 <= op 101 {  // i32 ALU, compares, div/rem, rotates
        ? & & ( rj_isalu op ) <= op 8 >= op 0 { ^ T } {}  // the i64 half of the ALU set
        ^ F
    } {}
    ? | | | == op 43 == op 36 == op 37 & >= op 93 <= op 95 { ^ F } {}
    ? & >= op 157 <= op 161 { ^ F } {}  // extendN_s reads the low bits
    ? | | == op 148 == op 143 | == op 149 == op 144 { ^ F } {}  // i32 → float
    ? | | | == op 54 == op 168 == op 169 == op 163 { ^ F } {}  // i32 conditions / indices / deltas
    ? == op 48 { ^ T } {}  // IFZ: decided per record (C = 1: an i64 operand) in rj_sens
    ? == op 177 { ^ F } {}  // ADDBRIFC32
    ? == op 45 { ^ T } {}  // decided per record (the compare's width) in rj_sens
    : i mk ( rj_memkind op )
    ? >= mk 0 {
        ? == 0 & mk 1 { ^ F } {}  // a load's base and index are wrapped to 32 bits
        ? == k 0 { ^ F } {}  // a store's address
        ^ >= >> mk 2 8  // the stored value matters in full only at width 8
    } {}
    ? & >= op 205 <= op 208 { ^ F } {}
    ? | | == op 211 == op 212 & >= op 194 <= op 197 { ^ ? == k 0 F T } {}  // the base wraps; x is a full value
    ? == op 46 { ^ F } {}  // SEL: the condition is an i32 (tested 32-bit); the values are copies
    ? == op ( mid_fwd ) { ^ == k 0 } {}  // the address it tests is an i32
    ? == op ( mid_swap32 ) { ^ F } {}
    ^ T
}

// is use k of record r a constant in [0, 2^32)?
@ rj_kin32 inout Rj c i r i k → b {
    ? ( rj_ukonst c r k ) { : i kq ( rj_kval c ( rj_us c ( rj_u c r k ) ) ) ^ & >= kq 0 <= kq 4294967295 } {}
    ^ F
}

// The i64 ops whose result's low half needs only their operands' low
// halves (+ - * & | ^, shl, and the fused pairs built from them) answer
// for use k themselves: 1 the operand's high half matters exactly when the
// result's does (the def decides, as for a copy — rj_narrow then computes
// it with a 32-bit instruction), 0 never (a shift count is read mod 64;
// the other side of an and with a constant below 2^32 lands in bits the
// mask clears), 2 always; -1 for any other op (rj_usens decides).
@ rj_lowk inout Rj c i r i op i k → i {
    ? | | | == op 0 == op 1 == op 4 | == op 5 == op 7 { ^ 1 } {}
    ? == op 2 { ^ ? ( rj_kin32 c r - 1 k ) 0 1 } {}
    ? == op 8 { ^ ? == k 0 1 0 } {}  // the low half of x << n needs x's low half only
    ? | | | == op 3 == op 6 == op 109 == op 110 { ^ ? == k 0 2 0 } {}
    ? | | | == op 13 == op 15 == op 22 == op 33 { ^ 1 } {}
    ? == op 14 { ^ ? & < k 2 ( rj_kin32 c r 2 ) 0 1 } {}  // (s1 + s2) & x
    ? == op 16 { ^ ? == k 2 0 2 } {}  // (s1 + s2) >>u x
    ? | == op 17 == op 30 { ^ ? == k 0 2 ? == k 1 0 1 } {}  // (s1 >>u s2) & x, ^ x
    ^ -1
}

// Does record r compute its i64 result with a 32-bit instruction? Only when
// no consumer reads the high half, and only where the low half comes out
// the same: + - * & | ^, shl by a constant below 32, the fused pairs of
// those. The 32-bit instruction leaves the high half clear (rj_defzx).
@ rj_narrow inout Rj c i r i op → b {
    : ~ b ok | | | | == op 0 == op 1 == op 2 | | == op 4 == op 5 == op 7 | | | | == op 13 == op 14 == op 15 == op 22 == op 33
    ? == op 8 { ? ( rj_ukonst c r 1 ) { = ok < & ( rj_kval c ( rj_us c ( rj_u c r 1 ) ) ) 63 32 } {} } {}
    ? ok { ^ ! ( rj_dcanon c ( rj_dd c r 0 ) ) } {}
    ^ F
}

// the sensitivity facts: direct consumers, then back through every copy
@ rj_sens inout Rj c → v {
    : i n ( rj_get c ( rjs_n ) )
    : ( Vec i ) csrc ( vec_new [i] )  // copy edges src → dst
    : ( Vec i ) cdst ( vec_new [i] )
    : ~ i r 0
    ~ < r n {
        : i op ( rj_rw c r 0 )
        : i u0 ( vec_at [i] . c uoff r )
        : ~ i o u0
        : i oe ( vec_at [i] . c uoff + r 1 )
        ~ < o oe {
            : i wv ( vec_at [i] . c uweb o )
            ? >= wv 0 {
                : i k - o u0
                : ~ b sens ( rj_usens op k )
                : i lk ( rj_lowk c r op k )
                ? >= lk 0 { = sens == lk 2 } {}
                ? == lk 1 { ( vec_push [i] csrc wv ) ( vec_push [i] cdst ( vec_at [i] . c dweb ( rj_dd c r 0 ) ) ) } {}  // the def decides
                ? == op 45 { = sens >= ( rj_rw c r 4 ) 66 } {}  // BRIFC: an i64 compare reads the full value
                ? | | == op 50 == op 210 == op 170 {  // an i32 argument is extended where it is passed (rj_argext); call_indirect's table index is an i32
                    = sens ? < k ( rj_sig_np ( vec_at [i] . c rsig r ) ) ! ( rj_pi32 c r k ) F
                } {}
                ? & & == op 55 == k 0 & == 1 ( rj_get c ( rjs_fast ) ) == 1 ( rj_get c ( rjs_ri32 ) ) { = sens F } {}  // an i32 result: the caller extends it
                ? == op 53 { = sens == 0 ( rj_rw c r 3 ) } {}  // an i32 global: rj_e_gset stores the low half
                ? == op 48 { = sens != 0 ( rj_rw c r 3 ) } {}  // IFZ of an i64 (eqz fusion) tests all 64 bits
                ? | == op 47 & == op 46 < k 2 {  // a copy: the destination decides
                    = sens F
                    ( vec_push [i] csrc wv ) ( vec_push [i] cdst ( vec_at [i] . c dweb ( vec_at [i] . c doff r ) ) )
                } {}
                ? & >= op 153 <= op 156 { = sens T } {}
                ? sens { ( vec_put [i] . c wsens wv 1 ) } {}
            } {}
            = o + o 1
        }
        = r + r 1
    }
    : i nb ( rj_get c ( rjs_nb ) )
    : ~ i k ( rj_get c ( rjs_nreal ) )
    ~ < k nb {
        : ~ i q ( vec_at [i] . c emoff k )
        : i qe ( vec_at [i] . c emoff + k 1 )
        ~ < q qe {
            : i su ( vec_at [i] . c emu q )
            ? >= su 0 { ( vec_push [i] csrc su ) ( vec_push [i] cdst ( vec_at [i] . c emd q ) ) } {}
            = q + q 1
        }
        = k + k 1
    }
    // back through the copies until nothing changes — last edge first, so
    // a straight chain of them settles in one pass
    : i ne ( vec_len [i] csrc )
    : ~ b changed T
    ~ changed {
        = changed F
        : ~ i q - ne 1
        ~ >= q 0 {
            : i sw ( vec_at [i] csrc q )
            ? & != 0 ( vec_at [i] . c wsens ( vec_at [i] cdst q ) ) == 0 ( vec_at [i] . c wsens sw ) {
                ( vec_put [i] . c wsens sw 1 ) = changed T
            } {}
            = q - q 1
        }
    }
}

// must record r's i32 def number k come out sign-extended?
@ rj_dcanon inout Rj c i od → b { ^ != 0 ( vec_at [i] . c wsens ( vec_at [i] . c dweb od ) ) }

// 1 when use o of record r is read after the record's write: ADDBRIFC
// writes dst before it compares against rhs (rj_e_addbr), so what holds rhs
// must still hold it at the write — a web, or a cached read, that ended at
// the read would let dst take its register and the compare test dst against
// itself. A rhs of dst's own slot is the value just written.
@ rj_latesrc inout Rj c i r i o → i {
    : i op ( rj_rw c r 0 )
    ? & != op 38 != op 177 { ^ 0 } {}
    ? != - o ( vec_at [i] . c uoff r ) 2 { ^ 0 } {}
    ^ ? ( rj_rhsisdst c r ) 0 1
}

@ rj_rhsisdst inout Rj c i r → b { ^ == ( vec_at [i] . c uslot ( rj_u c r 2 ) ) ( vec_at [i] . c dslot ( rj_dd c r 0 ) ) }

// does a LOADSHLADD's shift fit an address's scale?
@ rj_scaled inout Rj c i r → b {
    ? ! ( rj_ukonst c r 2 ) { ^ F } {}
    ^ <= & ( rj_kval c ( rj_us c ( rj_u c r 2 ) ) ) 31 3
}

@ rj_facts inout Rj c → v {
    : i n ( rj_get c ( rjs_n ) )
    : i nl ( rj_get c ( rjs_nl ) )
    : ~ i r 0
    ~ < r n {
        : i op ( rj_rw c r 0 )
        : i dw ( vec_at [i] . c depth r )
        : i u0 ( vec_at [i] . c uoff r )
        : ~ i o u0
        : i oe ( vec_at [i] . c uoff + r 1 )
        ~ < o oe {
            : i wv ( vec_at [i] . c uweb o )
            ? >= wv 0 {
                ( rj_addwt c wv dw )
                ( vec_put [i] . c wuse wv + ( vec_at [i] . c wuse wv ) 1 )
                ( rj_vote c wv ( rj_ucls op - o u0 ) dw )
            } {}
            = o + o 1
        }
        = o ( vec_at [i] . c doff r )
        : i de ( vec_at [i] . c doff + r 1 )
        ~ < o de {
            : i wv ( vec_at [i] . c dweb o )
            ( rj_addwt c wv dw )
            ( rj_vote c wv ( rj_dcls op ) dw )
            = o + o 1
        }
        ? & | == op 207 == op 208 ( rj_scaled c r ) {
            : i wb ( vec_at [i] . c uweb u0 )
            ? >= wb 0 { ( vec_put [i] . c wbase wb 1 ) } {}
        } {}
        // copy hints: a MOV's or a two-address op's dst would like its source's register
        : i d0 ( vec_at [i] . c doff r )
        ? & < d0 de < u0 oe {
            ? | | ( rj_isalu op ) ( rj_isfused op ) | | == op 47 == op 1024 & >= op ( mid_fwd ) <= op ( mid_swap64 ) {
                ( rj_hint c ( vec_at [i] . c dweb d0 ) ( vec_at [i] . c uweb u0 ) )
            } {}
        } {}
        = r + r 1
    }
    // edge moves, at their branch record's position
    : i nb ( rj_get c ( rjs_nb ) )
    : ~ i k ( rj_get c ( rjs_nreal ) )
    ~ < k nb {
        : i br ( vec_at [i] . c bfirst k )
        : i dw ( vec_at [i] . c depth br )
        : ~ i q ( vec_at [i] . c emoff k )
        : i qe ( vec_at [i] . c emoff + k 1 )
        ~ < q qe {
            : i su ( vec_at [i] . c emu q )
            : i sd ( vec_at [i] . c emd q )
            ? >= su 0 {
                ( rj_addwt c su dw )
                ( vec_put [i] . c wuse su + ( vec_at [i] . c wuse su ) 1 )
            } {}
            ( rj_addwt c sd dw )
            ( rj_hint c sd su )
            = q + q 1
        }
        = k + k 1
    }
    // declared local types are the strongest class evidence there is
    : i nw ( rj_get c ( rjs_nw ) )
    : ~ i wv 0
    ~ < wv nw {
        : i s ( vec_at [i] . c wslot wv )
        ? & < s nl < s ( vec_len [i] . c ltype ) {
            : i ty ( vec_at [i] . c ltype s )
            ( rj_vote c wv ? & >= ty 2 <= ty 3 2 1 + 4 ( vec_at [i] . c wwt wv ) )
        } {}
        // votes → class: 1 = xmm when the float evidence outweighs the int
        : i vt ( vec_at [i] . c wcls wv )
        ( vec_put [i] . c wcls wv ? | ( rj_isvec c s ) > % vt 65536 / vt 65536 1 0 )
        = wv + wv 1
    }
    = r 0
    ~ < r n {
        ? ( rj_iscall ( rj_rw c r 0 ) ) { ( vec_push [i] . c callr r ) } {}
        = r + r 1
    }
}

// ── what ra.nu asks about registers and records ─────────────────
// The GPRs by what one costs the function that takes it: rsi and
// rdx cost nothing; r9/r10/r8 one instruction at every call and return;
// the callee-saved ones a push and a pop per invocation; rdi (the
// context) a push, a pop and a reload before every call.
@ rj_gpool i k → i {  // 12 entries
    ? == k 0 { ^ 6 } {}  // rsi
    ? == k 1 { ^ 2 } {}  // rdx (arg0 on calls; scratch of div/rem and the bit counts)
    ? == k 2 { ^ 9 } {}  // r9  (globals base: put back before calls)
    ? == k 3 { ^ 10 } {}  // r10 (memory bytes: put back before calls)
    ? == k 4 { ^ 8 } {}  // r8  (the anchor: rematerialised before calls)
    ? == k 5 { ^ 1 } {}  // rcx (scratch of the records rj_clobcx names)
    ? == k 6 { ^ 12 } {}
    ? == k 7 { ^ 13 } {}
    ? == k 8 { ^ 14 } {}
    ? == k 9 { ^ 15 } {}
    ? == k 10 { ^ 5 } {}  // rbp
    ^ 7  // rdi (the context: saved at entry, reloaded before calls: ra_ctx)
}

@ rj_calleesaved i l → b { ^ | | == l 5 == l 12 | | == l 13 == l 14 == l 15 }

// What ra_viarax asks: does record r's lowering build its one result in rax
// when told to …
@ rj_makesrax inout Rj c i r → b {
    : i op ( rj_rw c r 0 )
    ? | == op 50 == op 170 { ^ == 1 ( rj_sig_nr ( vec_at [i] . c rsig r ) ) } {}
    ? | | ( rj_isalu op ) ( rj_isrot op ) ( rj_isfused op ) { ^ T } {}
    ? | | == op 36 == op 37 & >= op 157 <= op 161 { ^ T } {}
    ? | | & >= op 205 <= op 208 == op 211 == op 212 { ^ T } {}
    : i mk ( rj_memkind op )
    ^ & >= mk 0 == 0 & mk 1
}

// … and does record r take its operand k from there?
@ rj_takesrax inout Rj c i r i k → b {
    : i op ( rj_rw c r 0 )
    ? == op 55 { ^ & == k 0 == 1 ( rj_get c ( rjs_fast ) ) } {}
    ? | == op 50 == op 170 {  // a parallel copy reads every argument first
        : i sig ( vec_at [i] . c rsig r )
        ? ! ( rj_fastsig sig ) { ^ F } {}
        ^ ? == op 170 >= ( rj_sig_canon sig ) 0 >= ( rj_rw c r 1 ) ( rj_get c ( rjs_nimp ) )
    } {}
    ? | | | | == op 0 == op 1 | == op 2 == op 4 | == op 7 == op 9 | | == op 11 == op 180 | == op 181 == op 184 { ^ T } {}  // they commute
    ? != k 0 { ^ F } {}
    ? | | ( rj_isalu op ) ( rj_isrot op ) ( rj_isfused op ) { ^ T } {}
    ? | | | == op 36 == op 37 == op 47 & >= op 157 <= op 161 { ^ T } {}
    ^ >= ( rj_memkind op ) 0  // the address
}

// records whose lowering uses rdx as scratch (its webs may not be live
// across them): div/rem, and the bit scans on a CPU without lzcnt/tzcnt
@ rj_clobdx i op → b {
    ? | | & >= op 96 <= op 99 & >= op 105 <= op 108 | == op 186 == op ( mid_mulw ) { ^ T } {}  // and a wide product's rdx
    ^ & ! ( rj_bmi ) | | | == op 93 == op 94 == op 102 == op 103
}

// is use k of record r a constant-pool slot?
@ rj_ukonst inout Rj c i r i k → b { ^ < ( vec_at [i] . c uweb ( rj_u c r k ) ) 0 }

// Records whose lowering may leave something of its own in rcx — no web
// that touches one may live there. Every other record's lowering was
// checked to keep rcx intact: rax is its scratch, and where it needs a
// second one it parks rcx in xmm1 (rj_tmp_on, the stores' cxb test).
@ rj_clobcx inout Rj c i r → b {
    : i op ( rj_rw c r 0 )
    ? >= op 512 { ^ F } {}
    ? | ( rj_isalu op ) ( rj_isfused op ) {
        ? | | | == op 3 == op 12 | == op 6 == op 179 | == op 8 == op 10 {  // shifts: cl, unless BMI2 or a constant count
            ^ & ! ( rj_bmi ) ! ( rj_ukonst c r 1 )
        } {}
        ? | | == op 16 == op 17 == op 30 { ^ & ! ( rj_bmi ) ! ( rj_ukonst c r ? == op 16 2 1 ) } {}  // a fused shift by a variable count
        ^ F
    } {}
    ? ( rj_isrot op ) { ^ ! ( rj_ukonst c r 1 ) } {}
    ? & >= op 56 <= op 75 { ^ F } {}  // compares
    ? | | | | == op 43 == op 44 == op 46 == op 47 == op 51 { ^ F } {}  // eqz, SEL, MOV, CONST
    ? | | | | == op 36 == op 37 & >= op 157 <= op 161 == op 175 & >= op 153 <= op 156 { ^ F } {}  // wrap / extends / reinterprets
    ? | == op 52 == op 53 { ^ F } {}  // globals
    ? >= ( rj_memkind op ) 0 { ^ F } {}  // loads and stores
    ? & >= op 205 <= op 208 { ^ ! ( rj_ukonst c r ? >= op 207 2 1 ) } {}  // LOADSHL: cl for a variable count
    ? | == op 211 == op 212 { ^ F } {}
    ? | | | | == op 49 == op 54 == op 48 == op 45 | == op 38 == op 177 { ^ F } {}  // branches without moves
    ? | == op 167 == op 168 { ^ F } {}  // branches with moves: the cycle breaker is xmm1
    ? | | | == op 172 == op 162 == op 166 | == op 95 == op 104 { ^ F } {}  // unreachable, memory.size, ref.is_null, popcnt
    ? | | | == op 93 == op 94 == op 102 == op 103 { ^ ! ( rj_bmi ) } {}  // lzcnt / tzcnt
    ? | | | == op 81 == op 82 == op 87 == op 88 { ^ T } {}  // eq and ne: cl holds the parity test
    ? | | | == op 124 == op 134 == op 146 == op 151 { ^ T } {}  // copysign, from u64
    ? ( rj_isfloat op ) { ^ F } {}
    ? | == op 186 ( mid_isnew op ) { ^ F } {}  // the wide products, mid.nu's records
    ^ T  // calls, call-outs, RET, div/rem, br_table, …
}

// a compare whose every use is a fused SEL right behind it is never
// materialised — those SELs read the flags — so its web needs no place
@ rj_flagwebs inout Rj c → v {
    : i n ( rj_get c ( rjs_n ) )
    : i nw ( rj_get c ( rjs_nw ) )
    : ( Vec i ) flagonly . c wflag
    : ~ i k 0
    ~ < k nw { ( vec_push [i] flagonly 0 ) = k + k 1 }
    : ~ i r 0
    ~ < r n {
        : i op ( rj_rw c r 0 )
        ? & >= op 56 <= op 75 {
            : i wd ( vec_at [i] . c dweb ( rj_dd c r 0 ) )
            : i nf ( rj_selrun c r wd )
            ? & > nf 0 == nf ( vec_at [i] . c wuse wd ) { ( vec_put [i] flagonly wd 1 ) } {}
        } {}
        ? > ( rj_cfuse c r ) 0 { ( vec_put [i] flagonly ( vec_at [i] . c dweb ( rj_dd c r 0 ) ) 1 ) } {}
        ? > ( rj_andz c r ) 0 { ( vec_put [i] flagonly ( vec_at [i] . c dweb ( rj_dd c r 0 ) ) 1 ) } {}
        ? | == op 43 == op 44 {
            : i we ( vec_at [i] . c dweb ( rj_dd c r 0 ) )
            : i nfe ( rj_selrun c r we )
            ? & > nfe 0 == nfe ( vec_at [i] . c wuse we ) { ( vec_put [i] flagonly we 1 ) } {}
        } {}
        = r + r 1
    }
}

// NURL_NWASM_RJIT_TRACE=<fidx>: that function's webs and where they went
: ~ i g_rjtrace -1

@ rj_set_trace i f → v { = g_rjtrace f }

// What a def leaves in bits 32..63 of its web: 1 clear (a 32-bit x86
// instruction wrote it, or a small non-negative value), 0 unknown, 2 a copy
// of use 0, 3 a copy of uses 0 and 1 (SEL's two values).
@ rj_defzx inout Rj c i r i op i o → i {
    : b canon ( rj_dcanon c o )
    ? >= op 512 {  // lanes and tests that come out zero-extended (rj_e_vscalar)
        : i sub - op 512
        ^ ? | | == sub 21 == sub 24 & == sub 27 canon 0 ? & <= sub 34 >= sub 29 0 1
    } {}
    // the i32 ALU: a 32-bit instruction, sign-extended only for a consumer that reads the high half
    ? | | | | | == op 9 == op 11 == op 180 == op 185 == op 184 | | | | | == op 12 == op 179 == op 10 == op 181 == op 100 == op 101 { ^ ? canon 0 1 } {}
    ? | | == op 20 == op 36 == op 153 { ^ ? canon 0 1 } {}  // i32.load, wrap, i32.reinterpret_f32: mov r32 then
    ? ( rj_narrow c r op ) { ^ 1 } {}  // the i64 ALU computed in 32 bits
    ? == op 2 { ? | ( rj_kin32 c r 0 ) ( rj_kin32 c r 1 ) { ^ 1 } {} } {}  // and with a constant below 2^32
    ? | == op 14 == op 17 { ? ( rj_kin32 c r 2 ) { ^ 1 } {} } {}
    ? == op 3 { ? ( rj_ukonst c r 1 ) { ? >= & ( rj_kval c ( rj_us c ( rj_u c r 1 ) ) ) 63 32 { ^ 1 } {} } {} } {}  // shr_u by 32 or more
    ? & >= op 56 <= op 75 { ^ 1 } {}  // compares: 0 / 1
    ? | | == op 43 == op 44 == op 37 { ^ 1 } {}  // eqz; extend_i32_u
    ? | | | | | == op 21 == op 25 == op 23 == op 26 == op 182 == op 24 { ^ 1 } {}  // movzx / mov r32 loads
    ? | == op 162 == op 166 { ^ 1 } {}  // memory.size, ref.is_null
    ? | | | | | == op 93 == op 94 == op 95 == op 102 == op 103 == op 104 { ^ 1 } {}  // the bit counts
    ? == op 51 { : i kq ( rj_rw c r 2 ) ^ ? & >= kq 0 <= kq 4294967295 1 0 } {}  // mov r32, imm32
    ? == op 47 { ^ 2 } {}
    ? == op 46 { ^ 3 } {}
    ? == op ( mid_swap32 ) { ^ ? & & canon == 1 ( rj_rw c r 3 ) == 0 ( rj_rw c r 4 ) 0 1 } {}
    // a call's one result, a global: copied out of rax or memory as a 32-bit
    // value when nobody reads the high half (rj_result, rj_e_gget)
    ? | | == op 50 == op 170 == op 52 { ^ ? canon 0 1 } {}
    ^ 0
}

// a call's one result, in rax, into def o's place; low: only its low half
// was handed back (an i32 of a register-argument callee)
@ rj_result inout Rj c i o b low → v {
    : i dl ( rj_dloc c o )
    ? & low ( rj_dcanon c o ) {
        : i ct ? ( rj_isg dl ) dl 0
        ( rj_movsxd c ct 0 )
        ? != ct dl { ( rj_stg c dl ( rj_ds c o ) ct ) } {}
        ^ v
    } {}
    ? | ( rj_dcanon c o ) ( rj_isx dl ) { ( rj_stg c dl ( rj_ds c o ) 0 ) ^ v } {}
    : i t ? ( rj_isg dl ) dl 0
    ( rj_mov32 c t 0 )
    ? != t dl { ( rj_stg c dl ( rj_ds c o ) t ) } {}
}

// is the value a constant-pool slot holds zero-extended as mov_ri materialises it?
@ rj_kzx inout Rj c i s → b { : i kq ( rj_kval c s ) ^ & >= kq 0 <= kq 4294967295 }

// A parameter's GPR web that no consumer reads bits 32..63 of: the entry
// zero-extends it (rj_prologue, rj_entry1), so the web counts as clear —
// a pointer parameter then indexes memory as it stands at every access,
// instead of each access zero-extending it into rax first.
@ rj_pzx inout Rj c i wv → b {
    ? >= ( vec_at [i] . c wslot wv ) ( rj_get c ( rjs_np ) ) { ^ F } {}
    ^ & == 0 ( vec_at [i] . c wcls wv ) == 0 ( vec_at [i] . c wsens wv )
}

// wzx: every def of the web leaves bits 32..63 clear. Parameters arrive
// canonical (sign-extended) unless rj_pzx, a reference local starts at -1,
// anything not listed in rj_defzx is unknown; copies (MOV, SEL, edge moves)
// are clear exactly when their sources are, settled by a fixpoint.
@ rj_zx inout Rj c → v {
    : i n ( rj_get c ( rjs_n ) )
    : i nw ( rj_get c ( rjs_nw ) )
    : i np ( rj_get c ( rjs_np ) )
    : ~ i w 0
    ~ < w nw { ( vec_put [i] . c wzx w 1 ) = w + w 1 }
    : i ne ( vec_len [i] . c entw )
    : ~ i q 0
    ~ < q ne {
        : i wv ( vec_at [i] . c entw q )
        : i s ( vec_at [i] . c wslot wv )
        : b isref & < s ( vec_len [i] . c ltype ) == 4 ( vec_at [i] . c ltype s )
        ? | & < s np ! ( rj_pzx c wv ) isref { ( vec_put [i] . c wzx wv 0 ) } {}
        = q + q 1
    }
    : ( Vec i ) cd ( vec_new [i] )  // copy edges: dst web ← src web
    : ( Vec i ) cs ( vec_new [i] )
    : ~ i r 0
    ~ < r n {
        : i op ( rj_rw c r 0 )
        : i d0 ( vec_at [i] . c doff r )
        : i d1 ( vec_at [i] . c doff + r 1 )
        : ~ i o d0
        ~ < o d1 {
            : i wd ( vec_at [i] . c dweb o )
            : i k ? == - d1 d0 1 ( rj_defzx c r op o ) 0
            ? == k 0 { ( vec_put [i] . c wzx wd 0 ) } {}
            ? >= k 2 {
                : ~ i u 0
                ~ < u - k 1 {
                    : i uo ( rj_u c r ? == op 46 u 0 )
                    : i sw ( vec_at [i] . c uweb uo )
                    ? < sw 0 {
                        ? ! ( rj_kzx c ( rj_us c uo ) ) { ( vec_put [i] . c wzx wd 0 ) } {}
                    } { ( vec_push [i] cd wd ) ( vec_push [i] cs sw ) }
                    = u + u 1
                }
            } {}
            = o + o 1
        }
        = r + r 1
    }
    // edge moves: dst web ← src web, or ← a constant-pool slot
    : i nb ( rj_get c ( rjs_nb ) )
    : ~ i k ( rj_get c ( rjs_nreal ) )
    ~ < k nb {
        : i ms ( vec_at [i] . c bms k )
        : i q0 ( vec_at [i] . c emoff k )
        : i q1 ( vec_at [i] . c emoff + k 1 )
        = q q0
        ~ < q q1 {
            : i dw ( vec_at [i] . c emd q )
            : i su ( vec_at [i] . c emu q )
            ? < su 0 {
                ? ! ( rj_kzx c + ms - q q0 ) { ( vec_put [i] . c wzx dw 0 ) } {}
            } { ( vec_push [i] cd dw ) ( vec_push [i] cs su ) }
            = q + q 1
        }
        = k + k 1
    }
    : i ncp ( vec_len [i] cd )
    : ~ b ch T
    ~ ch {
        = ch F
        = q 0
        ~ < q ncp {
            : i dw ( vec_at [i] cd q )
            ? & == 1 ( vec_at [i] . c wzx dw ) == 0 ( vec_at [i] . c wzx ( vec_at [i] cs q ) ) {
                ( vec_put [i] . c wzx dw 0 ) = ch T
            } {}
            = q + q 1
        }
    }
}

// ── spilled webs, cached ────────────────────────────────────────
// The scan keeps a web in one place over its whole hull, so a long-lived
// value the hot code reads stays in its frame home once shorter, denser
// webs fill the registers somewhere along it. Many of its reads still sit
// where a register is free: a run of them with no def of the web between,
// no clobber of the register across it (the scan's own rules — a call
// leaves only the callee-saved ones, a div or bit scan no rdx) and no
// branch into it from outside loads the home once, at the run's first
// record, and reads the register after that. rcx (the borrowers' scratch)
// and rdi (the context) never cache.

// ── operands ────────────────────────────────────────────────────
@ rj_uloc inout Rj c i o → i {
    : i wv ( vec_at [i] . c uweb o )
    ? < wv 0 { ^ ( rjl_imm ) } {}  // a constant-pool slot
    : i ov ( vec_at [i] . c uover o )
    ^ ? >= ov 0 ov ( rjl_mem )
}

@ rj_us inout Rj c i o → i { ^ ( vec_at [i] . c uslot o ) }

@ rj_dloc inout Rj c i o → i { ^ ( vec_at [i] . c dover o ) }

@ rj_ds inout Rj c i o → i { ^ ( vec_at [i] . c dslot o ) }

@ rj_dlive inout Rj c i o → b { ^ > ( vec_at [i] . c wuse ( vec_at [i] . c dweb o ) ) 0 }

@ rj_kval inout Rj c i s → i { ^ ( vec_at [i] . c kv - ( rj_slot c s ) ( rj_get c ( rjs_nl ) ) ) }

// use #k / def #k of record r
@ rj_u inout Rj c i r i k → i { ^ + ( vec_at [i] . c uoff r ) k }

@ rj_dd inout Rj c i r i k → i { ^ + ( vec_at [i] . c doff r ) k }

// movq xmm, r64 / movq r64, xmm
@ rj_movq_xg inout Rj c i x i g → v { ( rj_rr c 102 1 1 110 x g 0 ) }

@ rj_movq_gx inout Rj c i g i x → v { ( rj_rr c 102 1 1 126 x g 0 ) }

// movsd xmm, [rbx+8s] / movsd [rbx+8s], xmm
@ rj_ldfx inout Rj c i x i s → v {
    ? ( rj_isvec c s ) { ( rj_rm c 0 0 1 16 x 3 -1 0 ( rj_home c s ) 0 ) ^ v } {}  // movups: the whole vector
    ( rj_rm c 242 0 1 16 x 3 -1 0 ( rj_home c s ) 0 )
}

@ rj_stfx inout Rj c i s i x → v { ( rj_rm c ? ( rj_isvec c s ) 0 242 0 1 17 x 3 -1 0 ( rj_home c s ) 0 ) }

@ rj_movx inout Rj c i dst i src → v { ? != dst src { ( rj_rr c 0 0 1 40 dst src 0 ) } {} }  // movaps

// GPR reg ← operand (64-bit). keep = 1: the flags must survive.
@ rj_ldg inout Rj c i reg i loc i s i keep → v {
    ? ( rj_isg loc ) { ( rj_mov_rr c 1 reg loc ) ^ v } {}
    ? ( rj_isx loc ) { ( rj_movq_gx c reg - loc 16 ) ^ v } {}
    ? == loc ( rjl_mem ) { ( rj_ldf_fwd c reg s ) ^ v } {}
    ( rj_mov_ri c reg ( rj_kval c s ) keep )
}

// XMM x ← operand
@ rj_ldx inout Rj c i x i loc i s → v {
    ? ( rj_isx loc ) { ( rj_movx c x - loc 16 ) ^ v } {}
    ? ( rj_isg loc ) { ( rj_movq_xg c x loc ) ^ v } {}
    ? == loc ( rjl_mem ) { ( rj_ldfx c x s ) ^ v } {}
    ? ( rj_isvec c s ) { ( vx_load . c vx x ( rj_vplace c loc s ) ) ( rj_vflush c ) ^ v } {}
    : i kq ( rj_kval c s )
    ? == kq 0 { ( rj_rr c 0 0 1 87 x x 0 ) } {  // xorps x,x
        ( rj_ripop c 242 0 1 16 x kq ) }  // movsd x,[rip+k]
}

// def location ← GPR reg
@ rj_stg inout Rj c i loc i s i reg → v {
    ? ( rj_isg loc ) { ( rj_mov_rr c 1 loc reg ) ^ v } {}
    ? ( rj_isx loc ) { ( rj_movq_xg c - loc 16 reg ) ^ v } {}
    ( rj_stf c 1 s reg )
    ? == reg 0 { ( rj_set c ( rjs_raxs ) s ) ( rj_set c ( rjs_raxpos ) ( rj_here c ) ) } {}
}

// reg ← slot s's frame home. A spilled web lives in memory, so a value the
// last record computed in rax and stored there used to be loaded straight
// back by the next one: its dependency chain went through a store and a
// store-forwarded reload, four or five cycles a link — what kept ChaCha20
// and BLAKE2b, whose state is sixteen words all updated in place, at half
// the reference JIT's speed. When nothing at all was emitted since that
// store (no instruction can have touched rax, and no label lets control in
// from elsewhere — rj_emit forgets the slot at a branch target) the value
// is taken from rax instead. The store stays: later reads still find it.
@ rj_ldf_fwd inout Rj c i reg i s → v {
    ? ( rj_inrax c s ) {
        ? != reg 0 { ( rj_mov_rr c 1 reg 0 ) ( rj_keeprax c ) } {}
        ^ v
    } {}
    ( rj_ldf c 1 reg s )
}

// rax holds slot s's value: nothing was emitted since rj_stg stored it there
@ rj_inrax inout Rj c i s → b { ^ & == s ( rj_get c ( rjs_raxs ) ) == ( rj_here c ) ( rj_get c ( rjs_raxpos ) ) }

// the instruction just emitted read rax and wrote some other register
@ rj_keeprax inout Rj c → v { ( rj_set c ( rjs_raxpos ) ( rj_here c ) ) }

// def location ← XMM x
@ rj_stx inout Rj c i loc i s i x → v {
    ? ( rj_isx loc ) { ( rj_movx c - loc 16 x ) ^ v } {}
    ? ( rj_isg loc ) { ( rj_movq_gx c loc x ) ^ v } {}
    ( rj_stfx c s x )
}

// a whole-value copy between two operand places (dl/ds ← sl/ss); under
// rjs_keep the flags survive it
@ rj_move inout Rj c i dl i ds i sl i ss → v {
    ? == sl ( rjl_ctx ) { ( rj_restore_ctx c ) ^ v } {}
    ? == dl sl { ? | ( rj_isg dl ) ( rj_isx dl ) { ^ v } {} ? & == dl ( rjl_mem ) == ds ss { ^ v } {} } {}
    ? ( rj_isg dl ) { ( rj_ldg c dl sl ss ( rj_get c ( rjs_keep ) ) ) ^ v } {}
    ? ( rj_isx dl ) { ( rj_ldx c - dl 16 sl ss ) ^ v } {}
    ? ( rj_isg sl ) { ( rj_stf c 1 ds sl ) ^ v } {}
    ? ( rj_isx sl ) { ( rj_stfx c ds - sl 16 ) ^ v } {}
    ? == sl ( rjl_imm ) {
        : i kq ( rj_kval c ss )
        ? ( rj_fits32 kq ) { ( rj_rm c 0 1 0 199 0 3 -1 0 ( rj_home c ds ) 0 ) ( rj_d c kq ) ^ v } {}  // mov qword [m], simm32
    } {}
    ( rj_ldg c 0 sl ss ( rj_get c ( rjs_keep ) ) ) ( rj_stf c 1 ds 0 )
}

// A register operand's GPR, or -1 when the operand lives elsewhere.
@ rj_greg i loc → i { ^ ? ( rj_isg loc ) loc -1 }

// `op R, operand` for the ALU group `ext`, width w. An operand in an xmm
// register goes through a scratch GPR (rj_tmp_on).
@ rj_opsrc inout Rj c i w i ext i reg i loc i s → v {
    ? ( rj_isg loc ) { ( rj_alu_rr c w ext reg loc ) ^ v } {}
    ? ( rj_isx loc ) {
        : i t ( rj_tmp_on c reg )
        ( rj_movq_gx c t - loc 16 ) ( rj_alu_rr c w ext reg t ) ( rj_tmp_off c t )
        ^ v
    } {}
    ? == loc ( rjl_mem ) {
        ? ( rj_inrax c s ) {  // op R, rax — not the copy rax was just stored to
            ( rj_alu_rr c w ext reg 0 )
            ? != reg 0 { ( rj_keeprax c ) } {}
            ^ v
        } {}
        ( rj_alu_rf c w ext reg s ) ^ v
    } {}
    : ~ i kq ( rj_kval c s )
    ? == w 0 { = kq >> << kq 32 32 } {}  // a 32-bit op reads the low half, sign-extended imm32
    ? ( rj_fits32 kq ) { ( rj_alu_ri c w ext reg kq ) ^ v } {}
    ? & == ext 4 == kq 4294967295 { ( rj_mov32 c reg reg ) ^ v } {}  // and r, 0xffffffff → mov r32, r32
    ( rj_ripop c 0 w 0 + * ext 8 3 reg kq )  // op r, [rip+k]
}

// ── lowering: integer arithmetic ────────────────────────────────
@ rj_sx32 i v → i { ^ >> << v 32 32 }

// dst = a OP b, OP one of the ALU groups (add 0, or 1, and 4, sub 5,
// xor 6); w = 1 for i64, 0 for i32 (the result is then sign-extended —
// every i32 a slot holds is canonical, and the predecoder relies on it).
// Is what comes behind the add in record r the ADC that takes its carry —
// dst = x + (sum <u one of the two it was made from)? Then the add's own
// flag says it, and no compare is needed.
@ rj_carrynext inout Rj c i r → b {
    : i n ( rj_get c ( rjs_n ) )
    : ~ i q + r 1
    ~ & < q n == ( rj_rw c q 0 ) ( mid_nop ) { = q + q 1 }
    ? >= q n { ^ F } {}
    ? | != ( rj_rw c q 0 ) ( mid_adc ) != ( vec_at [i] . c rblk q ) ( vec_at [i] . c rblk r ) { ^ F } {}
    : i t ( rj_rw c r 1 )
    : i u ( rj_rw c q 4 )
    ^ & & == t ( rj_rw c q 3 ) != t u | == u ( rj_rw c r 2 ) == u ( rj_rw c r 3 )
}

// what was emitted since `from` left the flags alone
@ rj_carrykept inout Rj c i from → v {
    ? == from ( rj_get c ( rjs_cfpos ) ) { ( rj_set c ( rjs_cfpos ) ( rj_here c ) ) } {}
}

@ rj_e_bin inout Rj c i r i ext i w → v {
    : i oa ( rj_u c r 0 )
    : i ob ( rj_u c r 1 )
    : i od ( rj_dd c r 0 )
    ? ! ( rj_dlive c od ) { ^ v } {}
    : i op ( rj_rw c r 0 )
    : i dl ( rj_dloc c od )
    // and x, 0xffffffff with x zero-extended already: a copy (none at all in x's own register)
    ? & == op 2 ( rj_ukonst c r 1 ) {
        ? & == ( rj_kval c ( rj_us c ob ) ) 4294967295 == 1 ( rj_uzx c oa ) {
            ( rj_move c dl ( rj_ds c od ) ( rj_uloc c oa ) ( rj_us c oa ) ) ^ v
        } {}
    } {}
    ? & == op 9 != 0 ( rj_basek c r ) {  // a + b + k
        : i tr ? ( rj_isg dl ) dl 0
        : i al ( rj_uloc c oa )
        : i bl ( rj_uloc c ob )
        ? & ( rj_isg al ) ( rj_isg bl ) { ( rj_lea c 0 tr al bl 0 ( rj_basek c r ) ) } {
            ? == tr bl { ( rj_opsrc c 0 0 tr al ( rj_us c oa ) ) } { ( rj_ldg c tr al ( rj_us c oa ) 0 ) ( rj_opsrc c 0 0 tr bl ( rj_us c ob ) ) }
            ( rj_alu_ri c 0 0 tr ( rj_basek c r ) )
        }
        ? ( rj_dcanon c od ) { ( rj_movsxd c tr tr ) } {}
        ? != tr dl { ( rj_stg c dl ( rj_ds c od ) tr ) } {}
        ^ v
    } {}
    : i nw ? ( rj_narrow c r op ) 0 w
    : b carry & & == op 0 == nw 1 ( rj_carrynext c r )
    : i _tr ( rj_alu3 c ext nw ( rj_uloc c oa ) ( rj_us c oa ) ( rj_uloc c ob ) ( rj_us c ob ) dl ( rj_ds c od ) ( rj_dcanon c od ) carry )
    ? carry { ( rj_set c ( rjs_cfpos ) ( rj_here c ) ) } {}
}

// shifts and rotates: ext shl 4, shr 5, sar 7, rol 0, ror 1
@ rj_e_shift inout Rj c i r i ext i w0 → v {
    : i oa ( rj_u c r 0 )
    : i ob ( rj_u c r 1 )
    : i od ( rj_dd c r 0 )
    ? ! ( rj_dlive c od ) { ^ v } {}
    : i w ? ( rj_narrow c r ( rj_rw c r 0 ) ) 0 w0
    : i al ( rj_uloc c oa )
    : i as ( rj_us c oa )
    : i bl ( rj_uloc c ob )
    : i bs ( rj_us c ob )
    : i dl ( rj_dloc c od )
    : i ds ( rj_ds c od )
    : i tr ? ( rj_isg dl ) dl 0
    : i pp ? == ext 4 1 ? == ext 7 2 ? == ext 5 3 0  // shlx / sarx / shrx
    ? == bl ( rjl_imm ) {
        : i k & ( rj_kval c bs ) ? == w 1 63 31
        ? & & ( rj_bmi ) <= ext 1 | == al ( rjl_mem ) & ( rj_isg al ) != al tr {
            ( rj_rorx c w tr al as ? == ext 1 k & - 0 k ? == w 1 63 31 )  // no copy first
        } {
            ? & & == ext 4 == k 1 & ( rj_isg al ) != al tr { ( rj_lea c w tr al al 0 0 ) } {
                ( rj_ldg c tr al as 0 )
                ( rj_shift_ri c w ext tr k )
            }
        }
    } {
        ? & ( rj_bmi ) > pp 0 {
            // BMI2: any count register, rcx untouched
            : i cr0 ( rj_greg bl )
            ? == tr cr0 {  // the count already sits in dst's register
                : ~ i sr ( rj_greg al )
                ? < sr 0 { ( rj_ldg c 0 al as 0 ) = sr 0 } {}
                ( rj_shx c w pp tr sr tr )
            } {
                ( rj_ldg c tr al as 0 )
                : ~ i cr cr0
                : ~ i t -1
                ? < cr 0 { = t ( rj_tmp_on c tr ) ( rj_ldg c t bl bs 0 ) = cr t } {}
                ( rj_shx c w pp tr tr cr )
                ? >= t 0 { ( rj_tmp_off c t ) } {}
            }
        } {
            ( rj_ldg c 1 bl bs 0 )  // the count first: dst may be the count's register
            ( rj_ldg c tr al as 0 )
            ( rj_shift_cl c w ext tr )
        }
    }
    ? & == w 0 ( rj_dcanon c od ) { ( rj_movsxd c tr tr ) } {}
    ? != tr dl { ( rj_stg c dl ds tr ) } {}
}

// imul R, operand
@ rj_imulsrc inout Rj c i w i reg i loc i s → v {
    ? ( rj_isg loc ) { ( rj_imul_rr c w reg loc ) ^ v } {}
    ? == loc ( rjl_mem ) {
        ? ( rj_inrax c s ) {
            ( rj_imul_rr c w reg 0 )
            ? != reg 0 { ( rj_keeprax c ) } {}
            ^ v
        } {}
        ( rj_imul_rf c w reg s ) ^ v
    } {}
    ? == loc ( rjl_imm ) {
        : ~ i kq ( rj_kval c s )
        ? == w 0 { = kq ( rj_sx32 kq ) } {}
        ? ( rj_fits32 kq ) { ( rj_mulk c w reg reg kq ) } { ( rj_ripop c 0 w 1 175 reg kq ) }
        ^ v
    } {}
    : i t ( rj_tmp_on c reg )
    ( rj_ldg c t loc s 0 ) ( rj_imul_rr c w reg t ) ( rj_tmp_off c t )
}

@ rj_e_mul inout Rj c i r i w0 → v {
    : i oa ( rj_u c r 0 )
    : i ob ( rj_u c r 1 )
    : i od ( rj_dd c r 0 )
    ? ! ( rj_dlive c od ) { ^ v } {}
    : i w ? ( rj_narrow c r ( rj_rw c r 0 ) ) 0 w0
    : ~ i al ( rj_uloc c oa )
    : ~ i as ( rj_us c oa )
    : ~ i bl ( rj_uloc c ob )
    : ~ i bs ( rj_us c ob )
    : i dl ( rj_dloc c od )
    : i ds ( rj_ds c od )
    : i tr ? ( rj_isg dl ) dl 0
    ? & == al ( rjl_imm ) != bl ( rjl_imm ) {  // constant on the right
        : i tl al : i ts as
        = al bl = as bs = bl tl = bs ts
    } {}
    : ~ b done F
    ? == bl ( rjl_imm ) {
        : ~ i kq ( rj_kval c bs )
        ? == w 0 { = kq ( rj_sx32 kq ) } {}
        ? ( rj_fits32 kq ) {
            ? ( rj_isg al ) { ( rj_mulk c w tr al kq ) } {
                ? == al ( rjl_mem ) {
                    ? ( rj_fits8 kq ) { ( rj_rm c 0 w 0 107 tr 3 -1 0 ( rj_home c as ) 0 ) ( rj_b c kq ) } {
                        ( rj_rm c 0 w 0 105 tr 3 -1 0 ( rj_home c as ) 0 ) ( rj_d c kq ) }
                } { ( rj_ldg c tr al as 0 ) ( rj_mulk c w tr tr kq ) }
            }
            = done T
        } {}
    } {}
    ? done {} {
        ? == tr al { ( rj_imulsrc c w tr bl bs ) } {
            ? == tr bl { ( rj_imulsrc c w tr al as ) } { ( rj_ldg c tr al as 0 ) ( rj_imulsrc c w tr bl bs ) }
        }
    }
    ? & == w 0 ( rj_dcanon c od ) { ( rj_movsxd c tr tr ) } {}
    ? != tr dl { ( rj_stg c dl ds tr ) } {}
}

// the fused i64 pairs: dst = (s1 op1 s2) op2 x
@ rj_fop1 inout Rj c i op i w i tr i l2 i s2 → v {  // tr op1= s2 (w = 0: in 32 bits)
    ? | | | == op 14 == op 15 == op 16 == op 22 { ( rj_opsrc c w 0 tr l2 s2 ) ^ v } {}  // add
    ? == op 13 { ( rj_imulsrc c w tr l2 s2 ) ^ v } {}  // mul
    ? == op 33 { ( rj_opsrc c w 6 tr l2 s2 ) ^ v } {}  // xor
    // shr_u by s2 (SHRUAND / SHRUXOR): without BMI2 the count was loaded
    // into rcx before s1 landed
    ? == l2 ( rjl_imm ) { ( rj_shift_ri c 1 5 tr & ( rj_kval c s2 ) 63 ) ^ v } {}
    ? ( rj_bmi ) { ( rj_shrx_by c tr l2 s2 ) } { ( rj_shift_cl c 1 5 tr ) }
}

// tr >>u= operand with shrx: the count from its register, else a scratch
// (tr is never the count's register — the callers keep them apart)
@ rj_shrx_by inout Rj c i tr i l i s → v {
    : ~ i cr ( rj_greg l )
    : ~ i t -1
    ? < cr 0 { = t ( rj_tmp_on c tr ) ( rj_ldg c t l s 0 ) = cr t } {}
    ( rj_shx c 1 3 tr tr cr )
    ? >= t 0 { ( rj_tmp_off c t ) } {}
}

// tr = s1 op1 s2 for the fused pairs, straight from s1's register when it
// has one: imul tr, s1, imm / lea tr, [s1 + s2 or imm] — no copy of s1 first
@ rj_fop1_from inout Rj c i op i w i tr i l1 i s1 i l2 i s2 → v {
    ? & ( rj_isg l1 ) != tr l1 {
        : ~ i kq 0
        ? == l2 ( rjl_imm ) { = kq ( rj_kval c s2 ) ? == w 0 { = kq ( rj_sx32 kq ) } {} } {}
        ? & == op 13 == l2 ( rjl_imm ) {
            ? ( rj_fits32 kq ) { ( rj_mulk c w tr l1 kq ) ^ v } {}
        } {}
        ? | | | == op 14 == op 15 == op 16 == op 22 {
            ? & ( rj_isg l2 ) != tr l2 { ( rj_lea c w tr l1 l2 0 0 ) ^ v } {}
            ? == l2 ( rjl_imm ) {
                ? ( rj_fits32 kq ) { ( rj_lea c w tr l1 -1 0 kq ) ^ v } {}
            } {}
        } {}
    } {}
    ( rj_ldg c tr l1 s1 0 )
    ( rj_fop1 c op w tr l2 s2 )
}

@ rj_e_fused inout Rj c i r → v {
    : i op ( rj_rw c r 0 )
    : i od ( rj_dd c r 0 )
    ? ! ( rj_dlive c od ) { ^ v } {}
    : i o1 ( rj_u c r 0 )
    : i o2 ( rj_u c r 1 )
    : i o3 ( rj_u c r 2 )
    : i l1 ( rj_uloc c o1 )
    : i s1 ( rj_us c o1 )
    : i l2 ( rj_uloc c o2 )
    : i s2 ( rj_us c o2 )
    : i l3 ( rj_uloc c o3 )
    : i s3 ( rj_us c o3 )
    : i dl ( rj_dloc c od )
    : b shr1 | == op 17 == op 30
    : b comm2 ! == op 16  // the second op commutes except ADDSHRU's shift
    // w = 0: in 32 bits — no consumer reads the high half, or (s1 + s2) & x
    // with x below 2^32, whose high half is clear anyway; the and is then
    // left out when x keeps all 32 low bits
    : b and32 & == op 14 ( rj_kin32 c r 2 )
    : i w ? | ( rj_narrow c r op ) and32 0 1
    ? and32 {
        ? == ( rj_kval c s3 ) 4294967295 {
            : i t2 ? & ( rj_isg dl ) != dl l2 dl 0
            ( rj_fop1_from c op 0 t2 l1 s1 l2 s2 )
            ? != t2 dl { ( rj_stg c dl ( rj_ds c od ) t2 ) } {}
            ^ v
        } {}
    } {}
    // dst already holds x and op2 commutes: t in rax, then one op into dst
    : b precx & & shr1 != l2 ( rjl_imm ) ! ( rj_bmi )  // the count into rcx first
    ? & & ( rj_isg dl ) == dl l3 comm2 {
        ? precx { ( rj_ldg c 1 l2 s2 0 ) } {}
        ( rj_fop1_from c op w 0 l1 s1 l2 s2 )
        ? | == op 13 == op 22 { ( rj_alu_rr c w 0 dl 0 ) } {}
        ? | == op 14 == op 17 { ( rj_alu_rr c w 4 dl 0 ) } {}
        ? | == op 15 == op 33 { ( rj_imul_rr c w dl 0 ) } {}
        ? == op 30 { ( rj_alu_rr c 1 6 dl 0 ) } {}
        ^ v
    } {}
    : i tr ? & & ( rj_isg dl ) != dl l2 != dl l3 dl 0
    ? precx { ( rj_ldg c 1 l2 s2 0 ) } {}
    ( rj_fop1_from c op w tr l1 s1 l2 s2 )
    ? | == op 13 == op 22 { ( rj_opsrc c w 0 tr l3 s3 ) } {}  // + x
    ? | == op 14 == op 17 { ( rj_opsrc c w 4 tr l3 s3 ) } {}  // & x
    ? | == op 15 == op 33 { ( rj_imulsrc c w tr l3 s3 ) } {}  // * x
    ? == op 30 { ( rj_opsrc c 1 6 tr l3 s3 ) } {}  // ^ x
    ? == op 16 {  // >>u x
        ? == l3 ( rjl_imm ) { ( rj_shift_ri c 1 5 tr & ( rj_kval c s3 ) 63 ) } {
            ? ( rj_bmi ) { ( rj_shrx_by c tr l3 s3 ) } { ( rj_ldg c 1 l3 s3 0 ) ( rj_shift_cl c 1 5 tr ) }
        }
    } {}
    ? != tr dl { ( rj_stg c dl ( rj_ds c od ) tr ) } {}
}

// ── compares and selects ────────────────────────────────────────
// cmp a, b (width w), a not an immediate
@ rj_cmp1 inout Rj c i w i al i as i bl i bs → v {
    ? ( rj_isg al ) { ( rj_opsrc c w 7 al bl bs ) ^ v } {}
    ? == al ( rjl_mem ) {
        ? ( rj_isg bl ) { ( rj_rm c 0 w 0 57 bl 3 -1 0 ( rj_home c as ) 0 ) ^ v } {}  // cmp [m], reg
        ? == bl ( rjl_imm ) {
            : ~ i kq ( rj_kval c bs )
            ? == w 0 { = kq ( rj_sx32 kq ) } {}
            ? ( rj_fits32 kq ) { ( rj_alu_fi c w 7 as kq ) ^ v } {}
        } {}
    } {}
    ( rj_ldg c 0 al as 0 ) ( rj_opsrc c w 7 0 bl bs )
}

// cmp for the condition nibble cc; returns the nibble that holds after any
// operand exchange
@ rj_cmp inout Rj c i w i al i as i bl i bs i cc → i {
    ? & == al ( rjl_imm ) != bl ( rjl_imm ) { ( rj_cmp1 c w bl bs al as ) ^ ( rj_ccswap cc ) } {}
    // above / below-or-equal read CF and ZF — two flag groups, an extra uop
    // in every cmov and setcc on Intel; the exchanged compare reads CF alone
    ? & | == cc 7 == cc 6 != bl ( rjl_imm ) { ( rj_cmp1 c w bl bs al as ) ^ ( rj_ccswap cc ) } {}
    // against a constant k: a > k is a ≥ k + 1, a ≤ k is a < k + 1
    ? & | == cc 7 == cc 6 == bl ( rjl_imm ) {
        : ~ i k ( rj_kval c bs )
        : ~ b ok F
        ? == w 0 {
            = k & k 4294967295
            ? != k 4294967295 { = ok T = k ( rj_sx32 + k 1 ) } {}
        } {
            ? & != k -1 != k 9223372036854775807 { = ok ( rj_fits32 + k 1 ) = k + k 1 } {}
        }
        ? ok {
            ? ( rj_isg al ) { ( rj_alu_ri c w 7 al k ) } {
                ? == al ( rjl_mem ) { ( rj_alu_fi c w 7 as k ) } { ( rj_ldg c 0 al as 0 ) ( rj_alu_ri c w 7 0 k ) }
            }
            ^ ? == cc 7 3 2
        } {}
    } {}
    ( rj_cmp1 c w al as bl bs ) ^ cc
}

// Does record r's value feed only the IFZ / BRIF right behind it, so the
// pair can become one flag-setting instruction and a jcc? 1: i32/i64.and
// with a constant → test, or bt for one bit no imm32 reaches; 2: SHRUAND by
// anything, mask 1 → bt. 0: neither.
@ rj_cfuse inout Rj c i r → i {
    : i n ( rj_get c ( rjs_n ) )
    ? >= + r 1 n { ^ 0 } {}
    : i op ( rj_rw c r 0 )
    : ~ i kind 0
    : ~ i w 1
    ? | == op 2 == op 11 {
        : i ka ( rj_ukonst c r 0 )
        : i kb ( rj_ukonst c r 1 )
        ? != ka kb {  // exactly one constant operand
            : i kq ( rj_kval c ( rj_us c ( rj_u c r ? kb 1 0 ) ) )
            = kind 1
            = w ? == op 2 1 0
        } {}
    } {}
    ? & == op 17 ( rj_ukonst c r 2 ) {
        ? == 1 ( rj_kval c ( rj_us c ( rj_u c r 2 ) ) ) { = kind 2 } {}
    } {}
    ? == kind 0 { ^ 0 } {}
    : i q + r 1
    : i qop ( rj_rw c q 0 )
    ? & != qop 48 != qop 54 { ^ 0 } {}
    ? != 0 ( vec_at [i] . c tgt q ) { ^ 0 } {}
    : i wd ( vec_at [i] . c dweb ( rj_dd c r 0 ) )
    ? != ( vec_at [i] . c uweb ( rj_u c q 0 ) ) wd { ^ 0 } {}
    ? != 1 ( vec_at [i] . c wuse wd ) { ^ 0 } {}
    // the branch reads the width the value was made at (bt's 0/1 is either)
    : i qw ? & == qop 48 == 1 ( rj_rw c q 3 ) 1 0
    ? & == kind 1 != qw w { ^ 0 } {}
    ^ kind
}

// the fused-SEL run right behind a compare whose 0/1 is web wd
@ rj_selrun inout Rj c i r i wd → i {
    : i n ( rj_get c ( rjs_n ) )
    : ~ i nf 0
    : ~ i q + r 1
    : ~ b go T
    ~ & go < q n {
        = go F
        ? & == ( rj_rw c q 0 ) 46 == 0 ( vec_at [i] . c tgt q ) {
            ? == ( vec_at [i] . c uweb ( rj_u c q 2 ) ) wd { = nf + nf 1 = go T = q + q 1 } {}
        } {}
    }
    ^ nf
}

// materialise a compare's 0/1 into dst after the flags are set; pre = 1
// when dst was zeroed before the compare (then setcc alone finishes it)
@ rj_setbool inout Rj c i cc i dl i ds i pre → v {
    ? == pre 1 { ( rj_setcc c cc dl ) ^ v } {}
    ? ( rj_isg dl ) { ( rj_setcc c cc dl ) ( rj_movzx8 c dl dl ) ^ v } {}
    ( rj_setcc c cc 0 ) ( rj_movzx8 c 0 0 ) ( rj_stg c dl ds 0 )
}

@ rj_e_cmp inout Rj c i r → v {
    : i op ( rj_rw c r 0 )
    : i w ? >= op 66 1 0
    : i oa ( rj_u c r 0 )
    : i ob ( rj_u c r 1 )
    : i od ( rj_dd c r 0 )
    ? ! ( rj_dlive c od ) { ^ v } {}
    : i wd ( vec_at [i] . c dweb od )
    : i al ( rj_uloc c oa )
    : i bl ( rj_uloc c ob )
    : i dl ( rj_dloc c od )
    : i nf ( rj_selrun c r wd )
    : i mat ? > ( vec_at [i] . c wuse wd ) nf 1 0
    : ~ i pre 0
    : b mem == r ( rj_get c ( rjs_dr ) )  // one of the two is still in memory (rj_defer)
    ? & == mat 1 ( rj_isg dl ) { ? & & != dl al != dl bl | ! mem != dl ( rj_get c ( rjs_aidx ) ) { ( rj_rr c 0 0 0 49 dl dl 0 ) = pre 1 } {} } {}
    : i cc ? mem ( rj_cmpload c r op ) ( rj_cmp c w al ( rj_us c oa ) bl ( rj_us c ob ) ( rj_cmpcc op ) )
    ? == mat 1 { ( rj_setbool c cc dl ( rj_ds c od ) pre ) } {}
    ? > nf 0 { ( rj_set c ( rjs_fweb ) wd ) ( rj_set c ( rjs_fcc ) cc ) ( rj_set c ( rjs_fsel ) nf ) } {}
}

// test operand (w) — sets ZF from it; an immediate goes through rax
@ rj_testop inout Rj c i w i loc i s → v {
    ? ( rj_isg loc ) { ( rj_test_rr c w loc loc ) ^ v } {}
    ? == loc ( rjl_mem ) { ( rj_alu_fi c w 7 s 0 ) ^ v } {}
    ( rj_ldg c 0 loc s 0 ) ( rj_test_rr c w 0 0 )
}

// test a, imm / bt x, s for the IFZ / BRIF behind (rj_cfuse): only the
// flags; rjs_pcc tells the branch which jcc means "the value is zero"
@ rj_e_cfuse inout Rj c i r i kind → v {
    ? == kind 1 {
        : i op ( rj_rw c r 0 )
        : i w ? == op 2 1 0
        : b kb ( rj_ukonst c r 1 )
        : i ox ( rj_u c r ? kb 0 1 )
        : ~ i kq ( rj_kval c ( rj_us c ( rj_u c r ? kb 1 0 ) ) )
        ? & == w 1 ! ( rj_fits32 kq ) { ( rj_set c ( rjs_pcc ) ( rj_e_andtest c r ? ( rj_onebit kq ) 2 3 ) ) ^ v } {}
        ? == w 0 { = kq ( rj_sx32 kq ) } {}
        : i xl ( rj_uloc c ox )
        : i xs ( rj_us c ox )
        ? == xl ( rjl_mem ) { ( rj_rm c 0 w 0 247 0 3 -1 0 ( rj_home c xs ) 0 ) ( rj_d c kq ) } {  // test [m], imm32
            : ~ i xr ( rj_greg xl )
            ? < xr 0 { ( rj_ldg c 0 xl xs 0 ) = xr 0 } {}
            ( rj_rex c w 0 0 xr 0 ) ( rj_b c 247 ) ( rj_modrr c 0 xr ) ( rj_d c kq )  // test r, imm32
        }
        ( rj_set c ( rjs_pcc ) 4 )  // je
        ^ v
    } {}
    // bt x, s: CF = bit s of x (s mod 64, as shr_u reads it)
    : i o1 ( rj_u c r 0 )
    : i o2 ( rj_u c r 1 )
    : i l1 ( rj_uloc c o1 )
    : i l2 ( rj_uloc c o2 )
    : ~ i xr ( rj_greg l1 )
    ? < xr 0 { ( rj_ldg c 0 l1 ( rj_us c o1 ) 0 ) = xr 0 } {}
    ? == l2 ( rjl_imm ) {
        ( rj_rex c 1 0 0 xr 0 ) ( rj_b c 15 ) ( rj_b c 186 ) ( rj_modrr c 4 xr ) ( rj_b c & ( rj_kval c ( rj_us c o2 ) ) 63 )  // bt r, imm8
    } {
        : ~ i sr ( rj_greg l2 )
        : ~ i t -1
        ? < sr 0 { = t ( rj_tmp_on c xr ) ( rj_ldg c t l2 ( rj_us c o2 ) 0 ) = sr t } {}
        ( rj_rr c 0 1 1 163 sr xr 0 )  // bt r, r
        ? >= t 0 { ( rj_tmp_off c t ) } {}
    }
    ( rj_set c ( rjs_pcc ) 3 )  // jae: CF clear
}

// Is record q an and with a constant whose value only the eqz right behind
// it reads (same width, no branch lands between)? 1: test x, imm32; 2: bt x,
// b for a single-bit 64-bit mask; 0: neither. The and itself emits nothing.
@ rj_andz inout Rj c i q → i {
    : i n ( rj_get c ( rjs_n ) )
    ? | < q 0 >= + q 1 n { ^ 0 } {}
    : i op ( rj_rw c q 0 )
    ? & != op 2 != op 11 { ^ 0 } {}
    : i r + q 1
    : i rop ( rj_rw c r 0 )
    ? & != rop 43 != rop 44 { ^ 0 } {}
    ? != ? == op 2 1 0 ? == rop 44 1 0 { ^ 0 } {}
    ? != 0 ( vec_at [i] . c tgt r ) { ^ 0 } {}
    : i wd ( vec_at [i] . c dweb ( rj_dd c q 0 ) )
    ? != ( vec_at [i] . c uweb ( rj_u c r 0 ) ) wd { ^ 0 } {}
    ? != 1 ( vec_at [i] . c wuse wd ) { ^ 0 } {}
    : b ka ( rj_ukonst c q 0 )
    : b kb ( rj_ukonst c q 1 )
    ? == ka kb { ^ 0 } {}
    : i kq ( rj_kval c ( rj_us c ( rj_u c q ? kb 1 0 ) ) )
    ? | == op 11 ( rj_fits32 kq ) { ^ 1 } {}
    ^ ? ( rj_onebit kq ) 2 3
}

@ rj_onebit i kq → b { ^ & > kq 0 == 0 & kq - kq 1 }

// the flags for eqz(and(x, k)) from x itself; returns the jcc/cmov nibble
// that means "the and is zero"
@ rj_e_andtest inout Rj c i q i ak → i {
    : i op ( rj_rw c q 0 )
    : i w ? == op 2 1 0
    : b kb ( rj_ukonst c q 1 )
    : i ox ( rj_u c q ? kb 0 1 )
    : ~ i kq ( rj_kval c ( rj_us c ( rj_u c q ? kb 1 0 ) ) )
    : i xl ( rj_uloc c ox )
    : i xs ( rj_us c ox )
    ? == ak 2 {  // bt x, b: CF is the bit, so "zero" is ae
        : ~ i b 0
        ~ < << 1 b kq { = b + b 1 }
        : ~ i xr ( rj_greg xl )
        ? < xr 0 { ( rj_ldg c 0 xl xs 0 ) = xr 0 } {}
        ( rj_rex c 1 0 0 xr 0 ) ( rj_b c 15 ) ( rj_b c 186 ) ( rj_modrr c 4 xr ) ( rj_b c b )  // bt r, imm8
        ^ 3
    } {}
    ? == ak 3 {  // test x, [the constant]
        : ~ i xr ( rj_greg xl )
        ? < xr 0 { ( rj_ldg c 0 xl xs 0 ) = xr 0 } {}
        ( rj_ripop c 0 1 0 133 xr kq )
        ^ 4
    } {}
    ? == w 0 { = kq ( rj_sx32 kq ) } {}
    ? == xl ( rjl_mem ) { ( rj_rm c 0 w 0 247 0 3 -1 0 ( rj_home c xs ) 0 ) ( rj_d c kq ) } {  // test [m], imm32
        : ~ i xr ( rj_greg xl )
        ? < xr 0 { ( rj_ldg c 0 xl xs 0 ) = xr 0 } {}
        ( rj_rex c w 0 0 xr 0 ) ( rj_b c 247 ) ( rj_modrr c 0 xr ) ( rj_d c kq )  // test r, imm32
    }
    ^ 4
}

@ rj_e_eqz inout Rj c i r i w → v {
    : i oa ( rj_u c r 0 )
    : i od ( rj_dd c r 0 )
    ? ! ( rj_dlive c od ) { ^ v } {}
    : i al ( rj_uloc c oa )
    : i dl ( rj_dloc c od )
    // a run of SELs right behind that reads it as its condition takes the
    // flags; only another consumer makes the 0/1 itself necessary
    : i wd ( vec_at [i] . c dweb od )
    : i nf ( rj_selrun c r wd )
    : i mat ? > ( vec_at [i] . c wuse wd ) nf 1 0
    // A fused and's x is read here, after its web ended at the and — so
    // dst may sit in x's register: no pre-zeroing then, setcc + movzx after
    : i ak ( rj_andz c - r 1 )
    : ~ i pre 0
    ? & & & == mat 1 ( rj_isg dl ) != dl al == ak 0 { ( rj_rr c 0 0 0 49 dl dl 0 ) = pre 1 } {}
    : ~ i zc 4
    ? > ak 0 { = zc ( rj_e_andtest c - r 1 ak ) } { ( rj_testop c w al ( rj_us c oa ) ) }
    ? == mat 1 { ( rj_setbool c zc dl ( rj_ds c od ) pre ) } {}
    ? > nf 0 { ( rj_set c ( rjs_fweb ) wd ) ( rj_set c ( rjs_fcc ) zc ) ( rj_set c ( rjs_fsel ) nf ) } {}
}

// cmov<cc> R, operand (64-bit); immediates and xmm through a scratch GPR
// (the flags survive: the loads are movs, the park is a movq)
@ rj_cmovsrc inout Rj c i cc i reg i loc i s → v {
    ? ( rj_isg loc ) { ( rj_cmov_rr c 1 cc reg loc ) ^ v } {}
    ? == loc ( rjl_mem ) { ( rj_cmov_rf c 1 cc reg s ) ^ v } {}
    : i t ( rj_tmp_on c reg )
    ( rj_ldg c t loc s 1 ) ( rj_cmov_rr c 1 cc reg t ) ( rj_tmp_off c t )
}

// is record r a select that branches (predict.nu)?
@ rj_picks inout Rj c i r → b { ^ ? < r ( vec_len [i] . c pred ) == 1 ( vec_at [i] . c pred r ) F }

// How many selects from record r on one branch decides: the ones behind it on
// the same flags, `fsel` of them, as far as nothing sits between them.
@ rj_picked inout Rj c i r i fsel → i {
    : ~ i m 1
    ~ & < m 4 & <= m fsel ( rj_picks c + r m ) {
        : i q + r m
        ? != ( vec_at [i] . c opo q ) ( vec_at [i] . c opo + q 1 ) { ^ m } {}
        ? == 1 ( vec_at [i] . c wstore ( vec_at [i] . c dweb ( rj_dd c - q 1 0 ) ) ) { ^ m } {}
        = m + m 1
    }
    ^ m
}

// the moves of one side (k: 0 the values of a true condition, 1 of a false
// one) of the m selects from r; `count` only says how many there are
@ rj_side inout Rj c i r i m i k b count → i {
    : ~ i n 0
    : ~ i q r
    ~ < q + r m {
        : i od ( rj_dd c q 0 )
        : i o ( rj_u c q k )
        : i dl ( rj_dloc c od )
        : i sl ( rj_uloc c o )
        ? & ( rj_dlive c od ) != ( rj_place dl ( rj_ds c od ) ) ( rj_place sl ( rj_us c o ) ) {
            = n + n 1
            ? ! count { ( rj_move c dl ( rj_ds c od ) sl ( rj_us c o ) ) } {}
        } {}
        = q + q 1
    }
    ^ n
}

// The m selects from r as a branch on cc: around the moves of one side when
// the other has none, else a jump more behind the first.
@ rj_e_pick inout Rj c i r i m i cc → v {
    : i yes ( rj_side c r m 0 T )
    : i no ( rj_side c r m 1 T )
    ? & == yes 0 == no 0 { ^ v } {}
    ( rj_b c | 112 ? == yes 0 cc ^^ cc 1 ) ( rj_b c 0 )  // jcc rel8
    : i a ( rj_here c )
    ? > yes 0 { : i _y ( rj_side c r m 0 F ) } {}
    ? & > yes 0 > no 0 {
        ( rj_b c 235 ) ( rj_b c 0 )  // jmp rel8
        : i b0 ( rj_here c )
        ( vec_put [u] . c buf - a 1 # u - b0 a )
        : i _n ( rj_side c r m 1 F )
        ( vec_put [u] . c buf - b0 1 # u - ( rj_here c ) b0 )
        ^ v
    } {}
    ? > no 0 { : i _n ( rj_side c r m 1 F ) } {}
    ( vec_put [u] . c buf - a 1 # u - ( rj_here c ) a )
}

// The branch that closes the loop, when nothing but it is left of the block
// behind record `from` and it needs no moves to go on behind the loop; -1.
@ rj_latch inout Rj c i from → i {
    : i k ( vec_at [i] . c rblk from )
    : i last - ( vec_at [i] . c blast k ) 1
    : i op ( rj_rw c last 0 )
    ? & | | == op 45 == op 54 | == op 38 == op 177 <= ( rj_tgtrec ( rj_rw c last 1 ) ) from {} { ^ -1 }
    : ~ i x from
    ~ <= x last {
        ? | & < x last != ( rj_rw c x 0 ) ( mid_nop ) != ( vec_at [i] . c opo x ) ( vec_at [i] . c opo + x 1 ) { ^ -1 } {}
        = x + x 1
    }
    ^ ? ( rj_hasfix c + ( vec_at [i] . c soff k ) 1 ) -1 last
}

// rj_e_pick for selects right in front of a loop's end: the first side gets
// a test of its own, so each side has its own way back. The predictor then
// tells by which one it came what was chosen, and no jump joins the two.
@ rj_e_picklast inout Rj c i r i m i cc i latch → v {
    : i no ( rj_jcc_fwd c ^^ cc 1 )
    : i _y ( rj_side c r m 0 F )
    ( rj_e_rec c latch )
    ( rj_jmp c + latch 1 )
    ( rj_land c no )
    : i _n ( rj_side c r m 1 F )
    ( rj_set c ( rjs_fsel ) 0 ) ( rj_set c ( rjs_fweb ) -1 ) ( rj_set c ( rjs_raxs ) -1 )
}

@ rj_e_sel inout Rj c i r → v {
    ? < r ( rj_get c ( rjs_done ) ) { ^ v } {}  // decided with the one in front of it
    : i ot ( rj_u c r 0 )
    : i of ( rj_u c r 1 )
    : i oc ( rj_u c r 2 )
    : i od ( rj_dd c r 0 )
    : i cw ( vec_at [i] . c uweb oc )
    : ~ i cc 5  // ne
    : i fsel ( rj_get c ( rjs_fsel ) )
    ? & & > fsel 0 >= cw 0 == cw ( rj_get c ( rjs_fweb ) ) {
        = cc ( rj_get c ( rjs_fcc ) )
        ( rj_set c ( rjs_fsel ) - fsel 1 )
    } {
        ( rj_set c ( rjs_fsel ) 0 ) ( rj_set c ( rjs_fweb ) -1 )
        ? ! ( rj_dlive c od ) { ^ v } {}
        ( rj_testop c 0 ( rj_uloc c oc ) ( rj_us c oc ) )  // the condition is an i32
    }
    ? ( rj_picks c r ) {
        : i left ( rj_get c ( rjs_fsel ) )
        : i m ( rj_picked c r left )
        ( rj_set c ( rjs_fsel ) - left - m 1 )
        ( rj_set c ( rjs_done ) + r m )
        : i latch ? == left - m 1 ( rj_latch c + r m ) -1
        ? >= latch 0 { ( rj_e_picklast c r m cc latch ) } { ( rj_e_pick c r m cc ) }
        ^ v
    } {}
    ? ! ( rj_dlive c od ) { ^ v } {}
    : i tl ( rj_uloc c ot )
    : i fl ( rj_uloc c of )
    : i dl ( rj_dloc c od )
    : i tr ? ( rj_isg dl ) dl 0
    ? == tr tl { ( rj_cmovsrc c ^^ cc 1 tr fl ( rj_us c of ) ) } {
        ? == tr fl { ( rj_cmovsrc c cc tr tl ( rj_us c ot ) ) } {
            ( rj_ldg c tr fl ( rj_us c of ) 1 )
            ( rj_cmovsrc c cc tr tl ( rj_us c ot ) )
        }
    }
    ? != tr dl { ( rj_stg c dl ( rj_ds c od ) tr ) } {}
}

// i32.wrap_i64 (dst = sign-extended low half), i64.extend_i32_u
// (zero-extended low half), the extendN_s family
@ rj_e_ext inout Rj c i r → v {
    : i op ( rj_rw c r 0 )
    : i oa ( rj_u c r 0 )
    : i od ( rj_dd c r 0 )
    ? ! ( rj_dlive c od ) { ^ v } {}
    : i al ( rj_uloc c oa )
    : i as ( rj_us c oa )
    : i dl ( rj_dloc c od )
    // a wrap only the low half of is read, of a value already zero-extended: a copy
    ? & & == op 36 ! ( rj_dcanon c od ) == 1 ( rj_uzx c oa ) { ( rj_move c dl ( rj_ds c od ) al as ) ^ v } {}
    ? & == op 37 == 1 ( rj_uzx c oa ) { ( rj_move c dl ( rj_ds c od ) al as ) ^ v } {}
    : i tr ? ( rj_isg dl ) dl 0
    ? == al ( rjl_imm ) {
        : i kq ( rj_kval c as )
        : ~ i rv kq
        ? | == op 36 == op 161 { = rv ( rj_sx32 kq ) } {}
        ? & == op 36 ! ( rj_dcanon c od ) { = rv & kq 4294967295 } {}  // as mov r32 leaves it: rj_zx counts on it
        ? == op 37 { = rv & kq 4294967295 } {}
        ? | == op 157 == op 159 { = rv >> << kq 56 56 } {}
        ? | == op 158 == op 160 { = rv >> << kq 48 48 } {}
        ( rj_mov_ri c tr rv 0 )
    } {
        : ~ i sl al
        ? ( rj_isx al ) { ( rj_movq_gx c 0 - al 16 ) = sl 0 } {}
        : b memop == sl ( rjl_mem )
        // reg form: opcode bytes on the register; mem form: on the home
        ? | == op 36 == op 161 {
            ? & == op 36 ! ( rj_dcanon c od ) {  // a wrap whose consumers read only the low half: mov r32 (zero-extends — rj_zx counts on it)
                ? memop { ( rj_rm c 0 0 0 139 tr 3 -1 0 ( rj_home c as ) 0 ) } { ( rj_mov32 c tr sl ) }
            } {
                ? memop { ( rj_rm c 0 1 0 99 tr 3 -1 0 ( rj_home c as ) 0 ) } { ( rj_movsxd c tr sl ) }  // movsxd
            }
        } {}
        ? == op 37 {  // mov r32, r/m32
            ? memop { ( rj_rm c 0 0 0 139 tr 3 -1 0 ( rj_home c as ) 0 ) } { ( rj_mov32 c tr sl ) }
        } {}
        ? | == op 157 == op 159 {  // movsx r64, r/m8
            ? memop { ( rj_rm c 0 1 1 190 tr 3 -1 0 ( rj_home c as ) 0 ) } { ( rj_rr c 0 1 1 190 tr sl 1 ) }
        } {}
        ? | == op 158 == op 160 {  // movsx r64, r/m16
            ? memop { ( rj_rm c 0 1 1 191 tr 3 -1 0 ( rj_home c as ) 0 ) } { ( rj_rr c 0 1 1 191 tr sl 0 ) }
        } {}
    }
    ? != tr dl { ( rj_stg c dl ( rj_ds c od ) tr ) } {}
}

// i32.clz: bsr + cmov (baseline x86-64, no lzcnt)
@ rj_e_clz inout Rj c i r → v {
    : i oa ( rj_u c r 0 )
    : i od ( rj_dd c r 0 )
    ? ! ( rj_dlive c od ) { ^ v } {}
    ( rj_ldg c 0 ( rj_uloc c oa ) ( rj_us c oa ) 0 )
    ? ( rj_bmi ) {
        ( rj_rr c 243 0 1 189 0 0 0 )  // lzcnt eax,eax: 32 for zero
        ( rj_stg c ( rj_dloc c od ) ( rj_ds c od ) 0 )
        ^ v
    } {}
    ( rj_b c 186 ) ( rj_d c -1 )  // mov edx,-1
    ( rj_b c 15 ) ( rj_b c 189 ) ( rj_b c 200 )  // bsr ecx,eax (ZF=1 on zero)
    ( rj_b c 15 ) ( rj_b c 68 ) ( rj_b c 202 )  // cmovz ecx,edx
    ( rj_b c 184 ) ( rj_d c 31 )  // mov eax,31
    ( rj_b c 41 ) ( rj_b c 200 )  // sub eax,ecx
    ( rj_stg c ( rj_dloc c od ) ( rj_ds c od ) 0 )
}

// ── lowering: linear memory (guard-page mode: no bounds checks) ──
// eax ← the wrapped 32-bit address (base + idx), idx an operand or none —
// or, when the base alone is the address and its web is zero-extended
// (bz), nothing at all: its own register becomes the index (rjs_aidx). A
// constant that fits the displacement with `off`, the access's own offset,
// needs no index either (off < 0: the caller cannot do without one).
@ rj_addr inout Rj c i bl i bs i xl i xs i hasx i bz i off i k → v {
    ? | == hasx 0 == xl ( rjl_imm ) {
        : i xk ( rj_sx32 + k ? == hasx 0 0 ( rj_rj32 c xs ) )
        ? & & == bz 1 == xk 0 ( rj_isg bl ) { ( rj_set c ( rjs_aidx ) bl ) ^ v } {}
        ? == bl ( rjl_imm ) {
            : i at & + ( rj_kval c bs ) xk 4294967295
            ? & >= off 0 <= + at off 2147483647 { ( rj_set c ( rjs_aidx ) -1 ) ( rj_set c ( rjs_adisp ) at ) ^ v } {}
            ( rj_mov_ri c 0 at 0 ) ^ v
        } {}
        ? ( rj_isg bl ) {
            ? == xk 0 { ( rj_mov32 c 0 bl ) } { ( rj_lea c 0 0 bl -1 0 xk ) }
            ^ v
        } {}
        ? == bl ( rjl_mem ) { ( rj_rm c 0 0 0 139 0 3 -1 0 ( rj_home c bs ) 0 ) } {  // mov eax, dword [home]
            ( rj_movq_gx c 0 - bl 16 ) ( rj_mov32 c 0 0 ) }
        ? != xk 0 { ( rj_alu_ri c 0 0 0 xk ) } {}
        ^ v
    } {}
    ? & ( rj_isg bl ) ( rj_isg xl ) { ( rj_lea c 0 0 bl xl 0 k ) ^ v } {}
    ( rj_ldg c 0 bl bs 0 )
    ( rj_opsrc c 0 0 0 xl xs )  // add eax, idx — a 32-bit op zero-extends
    ? != k 0 { ( rj_alu_ri c 0 0 0 k ) } {}
}

// what mid_base took out of record r's base: it is added to the sum
@ rj_basek inout Rj c i r → i { ^ >> ( rj_rw c r 5 ) 32 }

// a constant's low 32 bits, sign-extended (a displacement / imm32)
@ rj_rj32 inout Rj c i s → i { ^ ( rj_sx32 ( rj_kval c s ) ) }

// [r11 + idx + off], idx the register rj_addr left the address in (rax unless
// a zero-extended base; none for a constant address)
@ rj_mrm inout Rj c i pfx i w i esc i opc i reg i off i b8 → v {
    ( rj_rm c pfx w esc opc reg 11 ( rj_get c ( rjs_aidx ) ) 0 + off ( rj_get c ( rjs_adisp ) ) b8 )
}

// use o's web holds only zero-extended values (a constant: no — rj_addr folds those)
@ rj_uzx inout Rj c i o → i { : i w ( vec_at [i] . c uweb o ) ^ ? < w 0 0 ( vec_at [i] . c wzx w ) }

// load wid bytes (sg: sign-extend) from [r11+rax+off] into GPR tr
@ rj_ldmem inout Rj c i tr i wid i sg i off → v {
    ? == wid 8 { ( rj_mrm c 0 1 0 139 tr off 0 ) ^ v } {}  // mov r64
    ? == wid 4 { ? == sg 1 { ( rj_mrm c 0 1 0 99 tr off 0 ) } { ( rj_mrm c 0 0 0 139 tr off 0 ) } ^ v } {}  // movsxd / mov r32
    ? == wid 2 { ? == sg 1 { ( rj_mrm c 0 1 1 191 tr off 0 ) } { ( rj_mrm c 0 0 1 183 tr off 0 ) } ^ v } {}  // movsx r64 / movzx r32
    ? == sg 1 { ( rj_mrm c 0 1 1 190 tr off 0 ) } { ( rj_mrm c 0 0 1 182 tr off 0 ) }  // byte
}

// the load into its def's place: xmm defs take an 8- or 4-byte float load directly
@ rj_ldto inout Rj c i od i wid i sg i off → v {
    : i dl ( rj_dloc c od )
    ? & ( rj_isx dl ) | == wid 8 & == wid 4 == sg 0 {
        ( rj_mrm c ? == wid 8 242 243 0 1 16 - dl 16 off 0 ) ^ v  // movsd / movss
    } {}
    : i tr ? ( rj_isg dl ) dl 0
    ( rj_ldmem c tr wid sg off )
    ? != tr dl { ( rj_stg c dl ( rj_ds c od ) tr ) } {}
}

// the /ext of the two-operand ALU ops an x86 instruction has a memory form
// of, 8 for a multiplication, -1 for any other op; + 16 for the i64 ones
@ rj_aluext i op → i {
    ? == op 0 { ^ 16 } {} ? == op 9 { ^ 0 } {}
    ? == op 2 { ^ 20 } {} ? == op 11 { ^ 4 } {}
    ? == op 4 { ^ 22 } {} ? == op 180 { ^ 6 } {}
    ? == op 5 { ^ 21 } {} ? == op 185 { ^ 5 } {}
    ? == op 7 { ^ 17 } {} ? == op 184 { ^ 1 } {}
    ? == op 1 { ^ 24 } {} ? == op 181 { ^ 8 } {}
    ^ -1
}

// The record right behind load r, when nothing else reads what r loads and
// it can read it from memory itself: an ALU op of the load's width whose
// result has a register, or a comparison somebody reads. -1 when not.
@ rj_defer inout Rj c i r → i {
    : i op ( rj_rw c r 0 )
    : b w8 | | == op 18 == op 19 | == op 205 == op 207
    : b w4 | == op 20 | == op 206 == op 208
    ? ! | | w8 w4 == op 21 { ^ -1 } {}
    : i w ( vec_at [i] . c dweb ( rj_dd c r 0 ) )
    ? | != 1 ( vec_at [i] . c wuse w ) != 0 ( vec_at [i] . c wstore w ) { ^ -1 } {}
    : i end ( vec_at [i] . c blast ( vec_at [i] . c rblk r ) )
    : ~ i q + r 1
    ~ & & < q end == ( rj_rw c q 0 ) ( mid_nop ) == ( vec_at [i] . c opo q ) ( vec_at [i] . c opo + q 1 ) { = q + q 1 }
    ? | >= q end != ( vec_at [i] . c opo q ) ( vec_at [i] . c opo + q 1 ) { ^ -1 } {}
    : i oq ( rj_rw c q 0 )
    : i ext ( rj_aluext oq )
    : i cop ? == oq 45 ( rj_rw c q 4 ) ? & >= oq 56 <= oq 75 oq 0  // the comparison, when it is one
    ? & < ext 0 == cop 0 { ^ -1 } {}
    ? & != oq 45 ! ( rj_dlive c ( rj_dd c q 0 ) ) { ^ -1 } {}  // (it would not be emitted, and the load must trap)
    : i k ? == w ( vec_at [i] . c uweb ( rj_u c q 0 ) ) 0 1
    ? != w ( vec_at [i] . c uweb ( rj_u c q k ) ) { ^ -1 } {}
    : i oo ( rj_u c q - 1 k )
    : i ol ( rj_uloc c oo )
    : ~ b ok F
    ? != cop 0 {
        : b w64 >= cop 66
        ? == ol ( rjl_imm ) {
            : i kq ( rj_kval c ( rj_us c oo ) )
            = ok & == k 0 ? == op 21 & ! w64 & >= kq 0 <= kq 255 ? w64 & w8 ( rj_fits32 kq ) w4
        } { = ok & ( rj_isg ol ) ? w64 w8 w4 }
    } {
        ? | > ( rj_cfuse c q ) 0 > ( rj_andz c q ) 0 { ^ -1 } {}
        : i od ( rj_dd c q 0 )
        : i dl ( rj_dloc c od )
        = ok & & ( rj_isg dl ) != dl 0 != ol ( rjl_imm )  // (rax has the address)
        = ok & ok ? >= ext 16 w8 w4
        ? & == 5 & ext 15 == k 0 { = ok F } {}
        // (an addition into another register is one lea anyway)
        ? & == 0 & ext 15 != ol dl { = ok F } {}
    }
    ? ! ok { ^ -1 } {}
    ( rj_set c ( rjs_dk ) k )
    ^ q
}

// load r's address is computed; record q reads from it
@ rj_leave inout Rj c i r i q → v {
    ( rj_set c ( rjs_dr ) q ) ( rj_set c ( rjs_dl ) r )
    ( rj_set c ( rjs_dx ) ( rj_get c ( rjs_aidx ) ) ) ( rj_set c ( rjs_dd ) ( rj_get c ( rjs_adisp ) ) )
}

// The flags of comparison cop in record q, its operand rjs_dk in memory;
// returns the condition that means "true".
@ rj_cmpload inout Rj c i q i cop → i {
    : i r ( rj_get c ( rjs_dl ) )
    : i k ( rj_get c ( rjs_dk ) )
    : i off ( rj_rw c r 3 )
    : i oo ( rj_u c q - 1 k )
    : i ol ( rj_uloc c oo )
    : i w ? >= cop 66 1 0
    : i cc ( rj_cmpcc cop )
    ( rj_set c ( rjs_dr ) -1 )
    ? != ol ( rjl_imm ) { ( rj_mrm c 0 w 0 ? == k 0 57 59 ol off 0 ) ^ cc } {}  // cmp [m],r or cmp r,[m]
    : i kq ( rj_kval c ( rj_us c oo ) )
    ? == 21 ( rj_rw c r 0 ) {  // a byte and a constant of one: both unsigned, whatever the comparison
        ( rj_mrm c 0 0 0 128 7 off 0 ) ( rj_b c kq )  // cmp byte[m],k
        ^ ? == cc 12 2 ? == cc 13 3 ? == cc 14 6 ? == cc 15 7 cc
    } {}
    : i ks ? == w 0 ( rj_sx32 kq ) kq
    ? ( rj_fits8 ks ) { ( rj_mrm c 0 w 0 131 7 off 0 ) ( rj_b c ks ) } { ( rj_mrm c 0 w 0 129 7 off 0 ) ( rj_d c ks ) }  // cmp [m],k
    ^ cc
}

// record q with its operand rjs_dk read from the address load rjs_dl computed
@ rj_e_withload inout Rj c i q → v {
    : i oq ( rj_rw c q 0 )
    ( rj_set c ( rjs_fsel ) 0 ) ( rj_set c ( rjs_fweb ) -1 ) ( rj_set c ( rjs_pcc ) -1 )
    ( rj_set c ( rjs_aidx ) ( rj_get c ( rjs_dx ) ) ) ( rj_set c ( rjs_adisp ) ( rj_get c ( rjs_dd ) ) )
    ? == oq 45 { ( rj_br c q ( rj_cmpload c q ( rj_rw c q 4 ) ) ) ^ v } {}
    ? & >= oq 56 <= oq 75 { ( rj_e_cmp c q ) ^ v } {}
    : i k ( rj_get c ( rjs_dk ) )
    : i off ( rj_rw c ( rj_get c ( rjs_dl ) ) 3 )
    : i oo ( rj_u c q - 1 k )
    : i ol ( rj_uloc c oo )
    ( rj_set c ( rjs_dr ) -1 )
    : i od ( rj_dd c q 0 )
    : i tr ( rj_dloc c od )
    : i ext & ( rj_aluext oq ) 15
    : i w ? < oq 9 ? ( rj_narrow c q oq ) 0 1 0
    : ~ i kb ? == oq 9 ( rj_basek c q ) 0  // a + b + k
    ? != ol tr {
        ? == tr ( rj_get c ( rjs_aidx ) ) { ( rj_mov32 c 0 tr ) ( rj_set c ( rjs_aidx ) 0 ) } {}  // it is the address too
        ? & != kb 0 ( rj_isg ol ) { ( rj_lea c 0 tr ol -1 0 kb ) = kb 0 } { ( rj_ldg c tr ol ( rj_us c oo ) 0 ) }
    } {}
    ? == ext 8 { ( rj_mrm c 0 w 1 175 tr off 0 ) } { ( rj_mrm c 0 w 0 + * ext 8 3 tr off 0 ) }  // op tr,[m]
    ? != kb 0 { ( rj_alu_ri c 0 0 tr kb ) } {}
    ? & & == oq 0 == w 1 ( rj_carrynext c q ) { ( rj_set c ( rjs_cfpos ) ( rj_here c ) ) } {}
    ? & == w 0 ( rj_dcanon c od ) { ( rj_movsxd c tr tr ) } {}
}

@ rj_e_load inout Rj c i r → v {
    : i op ( rj_rw c r 0 )
    : i mk ( rj_memkind op )
    : i ob ( rj_u c r 0 )
    : i ox ( rj_u c r 1 )
    : i od ( rj_dd c r 0 )
    : i taker ( rj_defer c r )
    ( rj_addr c ( rj_uloc c ob ) ( rj_us c ob ) ( rj_uloc c ox ) ( rj_us c ox ) 1 ( rj_uzx c ob ) ( rj_rw c r 3 ) ( rj_basek c r ) )
    ? >= taker 0 { ( rj_leave c r taker ) ^ v } {}
    // i32.load sign-extends for the canonical i32 — unless no consumer reads the high half
    : i sg ? & == op 20 ! ( rj_dcanon c od ) 0 & >> mk 1 1
    ( rj_ldto c od >> mk 2 sg ( rj_rw c r 3 ) )
}

@ rj_e_store inout Rj c i r → v {
    : i op ( rj_rw c r 0 )
    : i wid >> ( rj_memkind op ) 2
    : i oa ( rj_u c r 0 )
    : i ov ( rj_u c r 1 )
    : i off ( rj_rw c r 3 )
    ( rj_addr c ( rj_uloc c oa ) ( rj_us c oa ) 0 0 0 ( rj_uzx c oa ) off 0 )
    : i vl ( rj_uloc c ov )
    : i vs ( rj_us c ov )
    ? & ( rj_isx vl ) | == wid 8 == wid 4 {
        ( rj_mrm c ? == wid 8 242 243 0 1 17 - vl 16 off 0 ) ^ v  // movsd / movss [m], x
    } {}
    ? == vl ( rjl_imm ) {
        : i kq ( rj_kval c vs )
        ? & == wid 8 ( rj_fits32 kq ) { ( rj_mrm c 0 1 0 199 0 off 0 ) ( rj_d c kq ) ^ v } {}
        ? == wid 4 { ( rj_mrm c 0 0 0 199 0 off 0 ) ( rj_d c kq ) ^ v } {}
        ? == wid 2 { ( rj_mrm c 102 0 0 199 0 off 0 ) ( rj_b c kq ) ( rj_b c >> kq 8 ) ^ v } {}
        ? == wid 1 { ( rj_mrm c 0 0 0 198 0 off 0 ) ( rj_b c kq ) ^ v } {}
    } {}
    // the value in a register: rax when the address did not take it, else
    // rcx — parked in xmm1 around the store when a web lives in rcx across it
    : ~ i vr ( rj_greg vl )
    : i ai ( rj_get c ( rjs_aidx ) )
    : b park & & < vr 0 == ai 0 != 0 ( vec_at [i] . c cxb r )
    ? park { ( rj_movq_xg c 1 1 ) } {}
    ? < vr 0 { : i vt ? == ai 0 1 0 ( rj_ldg c vt vl vs 0 ) = vr vt } {}
    ? == wid 8 { ( rj_mrm c 0 1 0 137 vr off 0 ) } {}
    ? == wid 4 { ( rj_mrm c 0 0 0 137 vr off 0 ) } {}
    ? == wid 2 { ( rj_mrm c 102 0 0 137 vr off 0 ) } {}
    ? == wid 1 { ( rj_mrm c 0 0 0 136 vr off 2 ) } {}
    ? park { ( rj_movq_gx c 1 1 ) } {}
}

// LOADSHL: dst = mem[(x << k) w32 + off]; LOADSHLADD adds a base first
@ rj_e_loadshl inout Rj c i r → v {
    : i op ( rj_rw c r 0 )
    : i taker ( rj_defer c r )
    : b add | == op 207 == op 208
    : i o1 ( rj_u c r 0 )  // LOADSHL: x ; LOADSHLADD: base
    : i o2 ( rj_u c r 1 )  // LOADSHL: k ; LOADSHLADD: x
    : i ok ? add ( rj_u c r 2 ) o2
    : i ox ? add o2 o1
    : i xl ( rj_uloc c ox )
    : i kl ( rj_uloc c ok )
    : ~ i kc -1
    ? == kl ( rjl_imm ) { = kc & ( rj_kval c ( rj_us c ok ) ) 31 } {}
    : ~ i bl -1
    ? add { = bl ( rj_uloc c o1 ) } {}
    ? & & >= kc 0 <= kc 3 & ( rj_isg xl ) | ! add ( rj_isg bl ) {
        // one 32-bit lea is the shift, the add and the wrap
        ( rj_lea c 0 0 ? add bl -1 xl kc ? add ( rj_basek c r ) 0 )
    } {
        ? >= kc 0 {} { ( rj_ldg c 1 kl ( rj_us c ok ) 0 ) }
        ( rj_ldg c 0 xl ( rj_us c ox ) 0 )
        ? >= kc 0 { ( rj_shift_ri c 0 4 0 kc ) } { ( rj_shift_cl c 0 4 0 ) }
        ? add {  // a 32-bit shl already zero-extended
            ( rj_opsrc c 0 0 0 bl ( rj_us c o1 ) )
            ? != 0 ( rj_basek c r ) { ( rj_alu_ri c 0 0 0 ( rj_basek c r ) ) } {}
        } {}
    }
    ? >= taker 0 { ( rj_leave c r taker ) ^ v } {}
    : b is64 | == op 205 == op 207
    ( rj_ldto c ( rj_dd c r 0 ) ? is64 8 4 ? is64 0 1 ( rj_rw c r 3 ) )
}

// LOADMULI64 / LOADADDI64: dst = mem64[base w32 + off] * / + x
@ rj_e_loadop inout Rj c i r → v {
    : i op ( rj_rw c r 0 )
    : i ob ( rj_u c r 0 )
    : i ox ( rj_u c r 1 )
    : i od ( rj_dd c r 0 )
    ( rj_addr c ( rj_uloc c ob ) ( rj_us c ob ) 0 0 0 ( rj_uzx c ob ) ( rj_rw c r 3 ) 0 )
    : i dl ( rj_dloc c od )
    : i xl ( rj_uloc c ox )
    : i xs ( rj_us c ox )
    : i tr ? ( rj_isg dl ) dl 0  // rax: the address is dead once loaded
    ? == tr xl {  // dst holds x: fold the load in as the memory operand
        ? == op 211 { ( rj_mrm c 0 1 1 175 tr ( rj_rw c r 3 ) 0 ) } { ( rj_mrm c 0 1 0 3 tr ( rj_rw c r 3 ) 0 ) }
    } {
        ( rj_ldmem c tr 8 0 ( rj_rw c r 3 ) )
        ? == op 211 { ( rj_imulsrc c 1 tr xl xs ) } { ( rj_opsrc c 1 0 tr xl xs ) }
    }
    ? != tr dl { ( rj_stg c dl ( rj_ds c od ) tr ) } {}
}

// ── lowering: control ───────────────────────────────────────────
@ rj_goto inout Rj c i r i t → v { ? != t + r 1 { ( rj_jmp c t ) } {} }

// the destination of an edge move, as a place no other location aliases
@ rj_place i loc i s → i { ^ ? < loc 32 loc ? == loc ( rjl_mem ) + 64 s -1 }

// The register that breaks a cycle of a parallel copy (move k is pending
// while done[k] = 0): rax, when no move of the copy writes it — one that is
// done has put its value there — and no pending one reads it or goes through
// it on the way to memory; else xmm1, which no web lives in.
@ rj_spare ( Vec i ) dl ( Vec i ) sl ( Vec i ) done i q → i {
    ? ( rj_isx ( vec_at [i] sl q ) ) { ^ 17 } {}
    : ~ i k 0
    ~ < k ( vec_len [i] dl ) {
        : i d ( vec_at [i] dl k )
        ? | == d 0 & == 0 ( vec_at [i] done k ) | == d ( rjl_mem ) == 0 ( vec_at [i] sl k ) { ^ 17 } {}
        = k + k 1
    }
    ^ 0
}

// one move of a parallel copy
@ rj_pmove1 inout Rj c i dl i ds i sl i ss → v {
    ? > ds -2 { ( rj_move c dl ds sl ss ) ^ v } {}
    ? == sl ( rjl_mem ) {
        ? == ds -2 { ( rj_rm c 0 1 0 99 dl 3 -1 0 ( rj_home c ss ) 0 ) } { ( rj_rm c 0 0 0 139 dl 3 -1 0 ( rj_home c ss ) 0 ) }  // movsxd / mov r32,[home]
        ^ v
    } {}
    ? == sl ( rjl_imm ) {
        : i kq ( rj_kval c ss )
        ( rj_mov_ri c dl ? == ds -2 kq & kq 4294967295 ( rj_get c ( rjs_keep ) ) ) ^ v
    } {}
    : ~ i g sl
    ? ( rj_isx sl ) { ( rj_movq_gx c dl - sl 16 ) = g dl } {}
    ? == ds -2 { ( rj_movsxd c dl g ) } { ( rj_mov32 c dl g ) }
}

// One parallel copy: dl[k]/ds[k] ← sl[k]/ss[k] for every k at once. A
// move goes once nothing still pending reads its destination; a cycle is
// broken through a register no web lives in (rj_spare). An i32 on its way
// into a register may be extended there: ds -2 with its sign, -3 with zeros —
// one that is in place already, behind the moves that read it as it was.
@ rj_pmove inout Rj c ( Vec i ) dl ( Vec i ) ds ( Vec i ) sl ( Vec i ) ss → v {
    : ~ i left ( vec_len [i] dl )
    : ( Vec i ) done ( vec_new [i] )
    : ~ i q 0
    ~ < q left {
        ? == ( rj_place ( vec_at [i] dl q ) ( vec_at [i] ds q ) ) ( rj_place ( vec_at [i] sl q ) ( vec_at [i] ss q ) ) {
            ( vec_push [i] done ? <= ( vec_at [i] ds q ) -2 2 1 )  // already in place
        } { ( vec_push [i] done 0 ) }
        = q + q 1
    }
    : i tot left
    = left 0
    = q 0
    ~ < q tot { ? == 0 ( vec_at [i] done q ) { = left + left 1 } {} = q + q 1 }
    ~ > left 0 {
        : ~ b prog F
        = q 0
        ~ < q tot {
            ? == 0 ( vec_at [i] done q ) {
                : i pd ( rj_place ( vec_at [i] dl q ) ( vec_at [i] ds q ) )
                : ~ b blocked F
                : ~ i j 0
                ~ < j tot {
                    ? & != j q == 0 ( vec_at [i] done j ) {
                        ? == pd ( rj_place ( vec_at [i] sl j ) ( vec_at [i] ss j ) ) { = blocked T } {}
                    } {}
                    = j + j 1
                }
                ? blocked {} {
                    ( rj_pmove1 c ( vec_at [i] dl q ) ( vec_at [i] ds q ) ( vec_at [i] sl q ) ( vec_at [i] ss q ) )
                    ( vec_put [i] done q 1 )
                    = left - left 1
                    = prog T
                }
            } {}
            = q + q 1
        }
        ? prog {} {  // every pending move waits on another: park one source
            = q 0
            ~ < q tot {
                ? == 0 ( vec_at [i] done q ) {
                    : i t ( rj_spare dl sl done q )
                    ( rj_move c t -1 ( vec_at [i] sl q ) ( vec_at [i] ss q ) )
                    ( vec_put [i] sl q t ) ( vec_put [i] ss q -1 )
                    = q tot
                } { = q + q 1 }
            }
        }
    }
    = q 0
    ~ < q tot {
        ? == 2 ( vec_at [i] done q ) { ( rj_pmove1 c ( vec_at [i] dl q ) ( vec_at [i] ds q ) ( vec_at [i] sl q ) ( vec_at [i] ss q ) ) } {}
        = q + q 1
    }
}

// ── places read by read (ra.nu): what sits between the records ──
// the instructions in front of record r: loads, stores and moves, none of
// which touches the flags a fused compare left
@ rj_e_front inout Rj c i r → v {
    : ~ i k ( vec_at [i] . c opo r )
    : i e ( vec_at [i] . c opo + r 1 )
    ~ < k e {
        : i kind ( vec_at [i] . c opk k )
        : i x ( vec_at [i] . c opx k )
        : i y ( vec_at [i] . c opy k )
        ? == kind 0 { ( rj_move c x -1 ( rjl_mem ) y ) } {
            ? == kind 2 { ( rj_move c x -1 y -1 ) } {
                // a home its web's writes keep valid needs no store here
                ? == 0 ( vec_at [i] . c wstore ( vec_at [i] . c opw k ) ) { ( rj_move c ( rjl_mem ) y x -1 ) } {}
            }
        }
        = k + k 1
    }
}

// the stores behind record r's writes
@ rj_e_behind inout Rj c i r → v {
    : ~ i o ( vec_at [i] . c doff r )
    : i de ( vec_at [i] . c doff + r 1 )
    ~ < o de {
        : i l ( rj_dloc c o )
        ? & != l ( rjl_mem ) ( rj_dlive c o ) {
            ? & == 1 ( vec_at [i] . c wstore ( vec_at [i] . c dweb o ) ) == 0 ( vec_at [i] . c wflag ( vec_at [i] . c dweb o ) ) {
                ( rj_move c ( rjl_mem ) ( rj_ds c o ) l -1 )
            } {}
        } {}
        = o + o 1
    }
}

// is move f of an edge's copy needed (ra_fix)?
@ rj_fixon inout Rj c i f → b {
    : i w ( vec_at [i] . c fw f )
    ? == w -1 { ^ T } {}
    ? >= w 0 { ^ == 0 ( vec_at [i] . c wstore w ) } {}
    ^ == 1 ( vec_at [i] . c wstore - -2 w )
}

// does edge q (a successor-list index) carry a copy?
@ rj_hasfix inout Rj c i q → b {
    : ~ i f ( vec_at [i] . c fo q )
    : i e ( vec_at [i] . c fo + q 1 )
    ~ < f e { ? ( rj_fixon c f ) { ^ T } {} = f + f 1 }
    ^ F
}

@ rj_e_edge inout Rj c i q → v {
    ? ! ( rj_hasfix c q ) { ^ v } {}
    : ( Vec i ) dl ( vec_new [i] )
    : ( Vec i ) ds ( vec_new [i] )
    : ( Vec i ) sl ( vec_new [i] )
    : ( Vec i ) ss ( vec_new [i] )
    : ~ i f ( vec_at [i] . c fo q )
    : i e ( vec_at [i] . c fo + q 1 )
    ~ < f e {
        ? ( rj_fixon c f ) {
            ( vec_push [i] dl ( vec_at [i] . c fdl f ) ) ( vec_push [i] ds ( vec_at [i] . c fds f ) )
            ( vec_push [i] sl ( vec_at [i] . c fsl f ) ) ( vec_push [i] ss ( vec_at [i] . c fss f ) )
        } {}
        = f + f 1
    }
    ( rj_pmove c dl ds sl ss )
}

// Conditional branch record r is taken when cc holds. A loop's copy on its
// back edge runs between the compare and the branch when the way out reads
// nothing it overwrites (ra_early), else in line with the branch jumping
// over it; any other sits behind the function, so that falling through
// costs nothing.
@ rj_br inout Rj c i r i cc → v {
    : i t ( rj_tgtrec ( rj_rw c r 1 ) )
    : i q ( vec_at [i] . c soff ( vec_at [i] . c rblk r ) )
    ? ! ( rj_hasfix c q ) { ( rj_jcc c cc t ) ^ v } {}
    ? == 1 ( vec_at [i] . c fearly q ) {
        ( rj_set c ( rjs_keep ) 1 )
        ( rj_e_edge c q )
        ( rj_set c ( rjs_keep ) 0 )
        ( rj_jcc c cc t )
        ^ v
    } {}
    ? <= t r {
        : i skip ( rj_jcc_fwd c ^^ cc 1 )
        ( rj_e_edge c q )
        ( rj_jmp c t )
        ( rj_land c skip )
        ^ v
    } {}
    ( vec_push [i] . c eq q ) ( vec_push [i] . c eat ( rj_jcc_fwd c cc ) )
}

// the copies behind the function's code
@ rj_e_far inout Rj c → v {
    : i n ( vec_len [i] . c eq )
    : ~ i k 0
    ~ < k n {
        : i q ( vec_at [i] . c eq k )
        ( rj_land c ( vec_at [i] . c eat k ) )
        ( rj_e_edge c q )
        ( rj_jmp c ( vec_at [i] . c bfirst ( ra_target c q ) ) )
        = k + k 1
    }
}

// Behind record r: its stores, and the copy on the edge its block falls
// through to.
@ rj_e_after inout Rj c i r → v {
    : i op ( rj_rw c r 0 )
    ? & != op 38 != op 177 { ( rj_e_behind c r ) } {}  // ADDBRIFC stores in front of its own branch
    : i k ( vec_at [i] . c rblk r )
    ? != + r 1 ( vec_at [i] . c blast k ) { ^ v } {}
    ? | | == op 49 == op 167 | | == op 169 == op 55 | == op 172 == op 173 { ^ v } {}  // no way to fall through
    : i q0 ( vec_at [i] . c soff k )
    ( rj_e_edge c ? ( rj_hastarget op ) + q0 1 q0 )
}

@ rj_e_brm inout Rj c i r → v {
    ( rj_e_edge c ( vec_at [i] . c soff ( vec_at [i] . c rblk r ) ) )
    ( rj_goto c r ( rj_tgtrec ( rj_rw c r 1 ) ) )
}

// A br_table of three cases at most, as compares, which is what LLVM makes of
// a switch that small on x86: they are predicted one by one, and a wrong
// guess is known sooner than one about a jump whose target is loaded.
@ rj_e_brfew inout Rj c i r i last → v {
    : i ab ( rj_rw c r 1 )
    : i oi ( rj_u c r 0 )
    : i sq ( vec_at [i] . c soff ( vec_at [i] . c rblk r ) )
    : i dt ( rj_tgtrec ( vec_at [i] . c aux + ab * last 4 ) )
    : b dfix ( rj_hasfix c + sq last )
    : ~ i g ( rj_greg ( rj_uloc c oi ) )
    ? < g 0 { ( rj_ldg c 0 ( rj_uloc c oi ) ( rj_us c oi ) 0 ) = g 0 } {}
    : ~ i q 0
    ~ < q last {
        : i t ( rj_tgtrec ( vec_at [i] . c aux + ab * q 4 ) )
        : b fix ( rj_hasfix c + sq q )
        ? & == t dt ! | fix dfix {} {
            ? == q 0 { ( rj_test_rr c 0 g g ) } { ( rj_alu_ri c 0 7 g q ) }  // cmp index,q
            ? fix { ( vec_push [i] . c eq + sq q ) ( vec_push [i] . c eat ( rj_jcc_fwd c 4 ) ) } { ( rj_jcc c 4 t ) }
        }
        = q + q 1
    }
    ( rj_e_edge c + sq last )
    ( rj_goto c r dt )
}

@ rj_e_brtbl inout Rj c i r → v {
    : i ab ( rj_rw c r 1 )
    : i last ( rj_rw c r 3 )  // the default row's index
    ? <= last 3 { ( rj_e_brfew c r last ) ^ v } {}
    : i oi ( rj_u c r 0 )
    // ecx = min(the index, last), unsigned: a 32-bit cmov clears the high half
    ( rj_b c 185 ) ( rj_d c last )  // mov ecx, last
    ? == ( rj_uloc c oi ) ( rjl_mem ) {
        ( rj_alu_rf c 0 7 1 ( rj_us c oi ) )  // cmp ecx,[index]
        ( rj_cmov_rf c 0 7 1 ( rj_us c oi ) )  // cmova ecx,[index]
    } {
        : ~ i g ( rj_greg ( rj_uloc c oi ) )
        ? < g 0 { ( rj_ldg c 0 ( rj_uloc c oi ) ( rj_us c oi ) 1 ) = g 0 } {}
        ( rj_alu_rr c 0 7 1 g )
        ( rj_cmov_rr c 0 7 1 g )
    }
    ( rj_b c 72 ) ( rj_b c 141 ) ( rj_b c 5 ) ( rj_d c 3 )  // lea rax,[rip+3] → the table
    ( rj_b c 255 ) ( rj_b c 36 ) ( rj_b c 200 )  // jmp [rax+rcx*8]
    : i tabo ( rj_here c )
    : ~ i q 0
    ~ <= q last { ( rj_q c 0 ) = q + q 1 }
    = q 0
    ~ <= q last {
        : i rb + ab * q 4
        : i t ( rj_tgtrec ( vec_at [i] . c aux rb ) )
        : i sq + ( vec_at [i] . c soff ( vec_at [i] . c rblk r ) ) q
        ? ( rj_hasfix c sq ) {
            ( vec_push [i] . c pta_off + tabo * q 8 ) ( vec_push [i] . c pta_stub ( rj_here c ) )
            ( rj_e_edge c sq )
            ( rj_jmp c t )
        } { ( vec_push [i] . c ptr_off + tabo * q 8 ) ( vec_push [i] . c ptr_rec t ) }
        = q + q 1
    }
}

@ rj_e_brifc inout Rj c i r → v {
    : i oa ( rj_u c r 0 )
    : i ob ( rj_u c r 1 )
    : i cop ( rj_rw c r 4 )
    : i cc ( rj_cmp c ? >= cop 66 1 0 ( rj_uloc c oa ) ( rj_us c oa ) ( rj_uloc c ob ) ( rj_us c ob ) ( rj_cmpcc cop ) )
    ( rj_br c r cc )
}

// dst = a OP b into dst's place; returns the GPR holding the result
// nolea: the flags must come from the op itself (an lea sets none)
@ rj_alu3 inout Rj c i ext i w i al0 i as0 i bl0 i bs0 i dl i ds b cn b nolea → i {
    : i comm ? | | | == ext 0 == ext 1 == ext 4 == ext 6 1 0
    // the second operand in rax, where a result for memory is built: it goes first
    : b swap & & == bl0 0 ! ( rj_isg dl ) == comm 1
    : i al ? swap bl0 al0
    : i as ? swap bs0 as0
    : i bl ? swap al0 bl0
    : i bs ? swap as0 bs0
    : ~ i tr 0
    ? ( rj_isg dl ) {
        = tr dl
        ? == dl al { ( rj_opsrc c w ext dl bl bs ) } {
            ? == dl bl {
                ? == comm 1 { ( rj_opsrc c w ext dl al as ) } {
                    ( rj_rex c w 0 0 dl 0 ) ( rj_b c 247 ) ( rj_modrr c 3 dl )  // neg
                    ( rj_opsrc c w 0 dl al as )
                }
            } {
                : ~ b done F
                ? & & == ext 0 ( rj_isg al ) ! nolea {
                    ? ( rj_isg bl ) { ( rj_lea c w dl al bl 0 0 ) = done T } {
                        ? == bl ( rjl_imm ) {
                            : ~ i kq ( rj_kval c bs )
                            ? == w 0 { = kq ( rj_sx32 kq ) } {}
                            ? ( rj_fits32 kq ) { ( rj_lea c w dl al -1 0 kq ) = done T } {}
                        } {}
                    }
                } {}
                // and with the low-32 mask (or an i32 and with -1): one mov r32
                ? & & & ! done == ext 4 == bl ( rjl_imm ) ( rj_isg al ) {
                    : i kq ( rj_kval c bs )
                    ? | & == w 1 == kq 4294967295 & == w 0 == ( rj_sx32 kq ) -1 { ( rj_mov32 c dl al ) = done T } {}
                } {}
                ? done {} { ( rj_ldg c dl al as 0 ) ( rj_opsrc c w ext dl bl bs ) }
            }
        }
    } { ( rj_ldg c 0 al as 0 ) ( rj_opsrc c w ext 0 bl bs ) }
    ? & == w 0 cn { ( rj_movsxd c tr tr ) } {}
    ? != tr dl { ( rj_stg c dl ds tr ) } {}
    ^ tr
}

// ADDBRIFC: dst = s1 + s2; branch when (dst cmp rhs) holds
@ rj_e_addbr inout Rj c i r → v {
    : i op ( rj_rw c r 0 )
    : i w ? == op 38 1 0
    : i o1 ( rj_u c r 0 )
    : i o2 ( rj_u c r 1 )
    : i orh ( rj_u c r 2 )
    : i od ( rj_dd c r 0 )
    // a sum only the compare reads is made in rax and stored nowhere: a
    // frameless function has no frame home to store it to
    : i dl ? ( rj_dlive c od ) ( rj_dloc c od ) 0
    : i cop >> ( rj_rw c r 5 ) 21
    : i cc ( rj_cmpcc cop )
    // == / != 0 needs no cmp: the add's own ZF says it (an lea would set none)
    : b zcmp & & | == cc 4 == cc 5 == ( rj_uloc c orh ) ( rjl_imm ) == 0 ( rj_kval c ( rj_us c orh ) )
    : i tr ( rj_alu3 c 0 w ( rj_uloc c o1 ) ( rj_us c o1 ) ( rj_uloc c o2 ) ( rj_us c o2 ) dl ( rj_ds c od ) ( rj_dcanon c od ) zcmp )
    ? zcmp {} {
        // a rhs of dst's own slot reads the sum just written, not the web its decoded use names
        ? ( rj_rhsisdst c r ) { ( rj_alu_rr c w 7 tr tr ) } { ( rj_opsrc c w 7 tr ( rj_uloc c orh ) ( rj_us c orh ) ) }
    }
    ( rj_e_behind c r )
    ( rj_br c r cc )
}

// ── the register calling convention (tier 8 → tier 8) ──────────
// A callee with at most five parameters and at most one result gets a
// second, FAST entry: argument k arrives in rj_areg(k), the result leaves
// in rax, and nothing is stored to or reloaded from the caller's window. An
// i32 argument arrives zero-extended; an i32 result leaves with anything in
// its high half. Whoever reads the high half extends the sign; whoever puts
// one where the interpreter reads it, too.
// rcx is still the callee's frame base, rdi the context. The caller's
// window has no part in it, so rsi is free; a frame that does not fit the
// slab puts the arguments into its own first words and runs on the
// interpreter from there. Neither side keeps r8/r9/r10 as invariants across
// a fast call: tier 8 rematerialises the anchor wherever it reads it,
// reserves r9 for the globals base only in a function that touches globals
// (and reloads it after every call), and reads the memory size from the
// context. The memory entry (+28) — the driver's, the template tier's and
// the bridges' way in — is a wrapper: it loads the window into the argument
// registers, calls the fast entry, stores the result back and re-establishes
// the invariants its callers rely on.
//
// A call through the table takes the same way in: every function index has
// a descriptor, {signature id, fast entry}, and the id is there only once
// the entry is (rj_e_callind).
@ rj_areg i k → i {
    ? == k 0 { ^ 2 } {}  // rdx
    ? == k 1 { ^ 0 } {}  // rax
    ? == k 2 { ^ 9 } {}  // r9
    ? == k 3 { ^ 10 } {}  // r10
    ^ 8  // r8
}

@ rj_fastsig i sig → b { ^ & & & >= sig 0 ! ( rj_sig_vec sig ) <= ( rj_sig_np sig ) 5 <= ( rj_sig_nr sig ) 1 }

// argument k out of its register into frame home s, as the interpreter keeps
// it: an i32 with its sign
@ rj_argout inout Rj c i s i k b is32 → v {
    ? is32 { ( rj_movsxd c ( rj_areg k ) ( rj_areg k ) ) } {}
    ( rj_stf c 1 s ( rj_areg k ) )
}

// rdi back to the context (a callee and every call-out need it there)
@ rj_restore_ctx inout Rj c → v {
    ? ( rj_uses c 7 ) { ( rj_b c 72 ) ( rj_b c 139 ) ( rj_b c 60 ) ( rj_b c 36 ) } {}  // mov rdi,[rsp]
}

// … in front of call record r, when it may hold something else (ra_ctx)
@ rj_ctx_for inout Rj c i r → v { ? != 0 ( vec_at [i] . c ctxd r ) { ( rj_restore_ctx c ) } {} }

// r9 back to the globals base after something may have clobbered it
@ rj_reglob inout Rj c → v {
    ? == 1 ( rj_get c ( rjs_glob ) ) { ( rj_b c 76 ) ( rj_b c 139 ) ( rj_b c 79 ) ( rj_b c 24 ) } {}  // mov r9,[rdi+24]
}

// ── lowering: calls ─────────────────────────────────────────────
// the inline call-out into the runtime (the template tier's own sequence)
@ rj_callout inout Rj c i kind → v {
    ( rj_b c 72 ) ( rj_b c 199 ) ( rj_b c 71 ) ( rj_b c 48 ) ( rj_d c kind )  // mov qword[rdi+48], kind
    ( rj_b c 72 ) ( rj_b c 137 ) ( rj_b c 31 )  // mov [rdi],rbx — the handler reads the frame base here
    ( rj_b c 87 ) ( rj_b c 85 )  // push rdi; push rbp
    ( rj_b c 72 ) ( rj_b c 137 ) ( rj_b c 229 )  // mov rbp,rsp
    ( rj_b c 72 ) ( rj_b c 131 ) ( rj_b c 228 ) ( rj_b c 240 )  // and rsp,-16
    ( rj_b c 72 ) ( rj_b c 191 ) ( rj_q c ( rj_get c ( rjs_coenv ) ) )  // movabs rdi, closure env
    ( rj_b c 72 ) ( rj_b c 184 ) ( rj_q c ( rj_get c ( rjs_cofn ) ) )  // movabs rax, closure fn
    ( rj_b c 255 ) ( rj_b c 208 )  // call rax
    ( rj_b c 72 ) ( rj_b c 137 ) ( rj_b c 236 )  // mov rsp,rbp
    ( rj_b c 93 ) ( rj_b c 95 )  // pop rbp; pop rdi
    ( rj_b c 73 ) ( rj_b c 184 ) ( rj_q c ( rj_get c ( rjs_spcell ) ) )  // movabs r8, anchor
    ( rj_b c 76 ) ( rj_b c 139 ) ( rj_b c 95 ) ( rj_b c 8 )  // mov r11,[rdi+8]
    ( rj_b c 76 ) ( rj_b c 139 ) ( rj_b c 87 ) ( rj_b c 16 )  // mov r10,[rdi+16]
    ( rj_b c 76 ) ( rj_b c 139 ) ( rj_b c 79 ) ( rj_b c 24 )  // mov r9,[rdi+24]
    ( rj_b c 72 ) ( rj_b c 139 ) ( rj_b c 71 ) ( rj_b c 48 )  // mov rax,[rdi+48] — 0 ok / 1 trap recorded
    ( rj_b c 72 ) ( rj_b c 133 ) ( rj_b c 192 )  // test rax,rax
    ( rj_b c 116 ) ( rj_b c 10 )  // je +10 — over the trap exit
    ( rj_b c 191 ) ( rj_d c 11 )  // mov edi,11 (trap already recorded)
    ( rj_jmp c ( rj_stub_gate c ) )
}

// r9/r10 are cross-call invariants (globals base, memory bytes); a
// function that allocated them puts them back before control leaves it
@ rj_uses inout Rj c i l → b { ^ != 0 & ( rj_shr ( rj_get c ( rjs_used ) ) l ) 1 }

// The invariants a template-tier function, a bridge or a memory-entry
// caller expects: rdi the context, r8 the anchor, r9 the globals base, r10
// the memory size. Re-established before every memory-ABI call, call-out
// and memory-entry return — unconditionally, since a fast callee may have
// left anything in r8..r10.
@ rj_restore_inv inout Rj c → v {
    ( rj_restore_ctx c )
    ( rj_b c 73 ) ( rj_b c 184 ) ( rj_q c ( rj_get c ( rjs_spcell ) ) )  // movabs r8, anchor
    ( rj_b c 76 ) ( rj_b c 139 ) ( rj_b c 79 ) ( rj_b c 24 )  // mov r9,[rdi+24]
    ( rj_b c 76 ) ( rj_b c 139 ) ( rj_b c 87 ) ( rj_b c 16 )  // mov r10,[rdi+16]
}

// does the function keep the caller's window (rsi) for its results? A
// register-ABI one has no use for it; a frameless one saves rsi only when a
// web takes it.
@ rj_window inout Rj c → b { ^ & != 1 ( rj_get c ( rjs_fast ) ) | ! ( rj_frameless c ) ( rj_uses c 6 ) }

// the args pointer's stack offset: above the saved context when rdi was handed out
@ rj_argsp inout Rj c → i { ^ ? ( rj_uses c 7 ) 8 0 }

@ rj_frameless inout Rj c → b { ^ == 1 ( rj_get c ( rjs_fl ) ) }

// lea rcx,[rbx + 8*step] — the callee's frame base (the end of ours): past
// our slots, and at least as far as our entry pushed on the host's stack —
// the return address, rbx, rsi, rdi, the callee-saved registers — which the
// slab check bounds that way too (__jit_run). Two more for a function with a
// register-argument entry: called through its memory entry, a wrapper, there
// are that call's return address and the window's pointer as well.
@ rj_frame_end inout Rj c → v {
    : ~ i step + + ? ( rj_uses c 7 ) 3 2 ? ( rj_window c ) 1 0 * ( rj_get c ( rjs_fast ) ) 2
    : ~ i k 0
    ~ < k 5 { ? ( rj_uses c ( rj_saved k ) ) { = step + step 1 } {} = k + k 1 }
    : i ns ( rj_get c ( rjs_ns ) )
    ? > ns step { = step ns } {}
    ( rj_lea c 1 1 3 -1 0 * step 8 )
}

// a memory-ABI call's arguments into the window [rbx + 8*(ab + k)], each i32
// one the web left zero-extended sign-extended there
@ rj_args_home inout Rj c i r i np i ab → v {
    : ~ i k 0
    ~ < k np {
        : i o ( rj_u c r k )
        : i s ( rj_us c o )
        ? ( rj_isvec c s ) {  // both halves at the low one's turn
            ? == ( rj_slot c s ) + ab k { ( rj_move c ( rjl_mem ) s ( rj_uloc c o ) s ) } {}
        } { ( rj_move c ( rjl_mem ) + ab k ( rj_uloc c o ) s ) }
        ? ( rj_argext c r k o ) { ( rj_rm c 0 1 0 99 0 3 -1 0 ( rj_home c + ab k ) 0 ) ( rj_stf c 1 + ab k 0 ) } {}  // movsxd rax,dword[home]; mov [home],rax
        = k + k 1
    }
}

// A register-ABI call's arguments into rdx, rax, r9, r10, r8, and use oi (≥ 0:
// a table index) into rcx, as one parallel copy; rdi is the context behind it.
// An i32 travels zero-extended, which the move into place does.
@ rj_args_regs inout Rj c i r i np i oi → v {
    : ( Vec i ) dl ( vec_new [i] )
    : ( Vec i ) ds ( vec_new [i] )
    : ( Vec i ) sl ( vec_new [i] )
    : ( Vec i ) ss ( vec_new [i] )
    : ~ i k 0
    ~ < k np {
        : i o ( rj_u c r k )
        ( vec_push [i] dl ( rj_areg k ) ) ( vec_push [i] ds ? & ( rj_pi32 c r k ) == 0 ( rj_uzx c o ) -3 -1 )
        ( vec_push [i] sl ( rj_uloc c o ) ) ( vec_push [i] ss ( rj_us c o ) )
        = k + k 1
    }
    ? >= oi 0 { ( vec_push [i] dl 1 ) ( vec_push [i] ds -3 ) ( vec_push [i] sl ( rj_uloc c oi ) ) ( vec_push [i] ss ( rj_us c oi ) ) } {}
    ( rj_pmove c dl ds sl ss )
    ( rj_ctx_for c r )
}

@ rj_e_call inout Rj c i r → v {
    : i op ( rj_rw c r 0 )
    : i fx ( rj_rw c r 1 )
    : i ab ( rj_rw c r 2 )
    : i sig ( vec_at [i] . c rsig r )
    : i np ( rj_sig_np sig )
    : i nr ( rj_sig_nr sig )
    : ~ i k 0
    : i nimp ( rj_get c ( rjs_nimp ) )
    : b direct & == op 50 >= fx nimp
    : b fast & direct ( rj_fastsig sig )
    ? fast {
        // a register-argument call: nothing goes through memory
        ( rj_args_regs c r np -1 )
        ( rj_frame_end c )
        ( rj_b c 232 ) ( rj_d c 0 )  // call rel32
        ? == fx ( rj_get c ( rjs_fidx ) ) {
            ( vec_push [i] . c pat_at - ( rj_here c ) 4 ) ( vec_push [i] . c pat_rec ( rj_lab_fast c ) )
        } {
            ( vec_push [i] . c cs_off - ( rj_here c ) 4 ) ( vec_push [i] . c cs_fx fx )
            ( vec_push [i] . c cs_ab ab ) ( vec_push [i] . c cs_nr nr ) ( vec_push [i] . c cs_kind 1 ) ( vec_push [i] . c cs_np + np << & 31 ( vec_at [i] . c rpi32 r ) 8 )
        }
        ( rj_reglob c )
    } {
        // arguments to their homes: the callee and every bridge read them there
        ( rj_args_home c r np ab )
        ? & direct == np 1 { : i o0 ( rj_u c r 0 ) ( rj_ldg c 2 ( rj_uloc c o0 ) ( rj_us c o0 ) 0 ) ? ( rj_argext c r 0 o0 ) { ( rj_movsxd c 2 2 ) } {} } {}  // arg0 rides in rdx
        ( rj_restore_inv c )
        ( rj_frame_end c )
        ? direct {
            // a direct memory-ABI call: rel32 to the callee's memory entry
            // once it is compiled, to this site's stub until then
            ( rj_lea c 1 6 3 -1 0 * ab 8 )  // lea rsi,[rbx+argbase*8]
            ( rj_b c 232 ) ( rj_d c 0 )  // call rel32
            ? == fx ( rj_get c ( rjs_fidx ) ) {
                ( vec_push [i] . c pat_at - ( rj_here c ) 4 ) ( vec_push [i] . c pat_rec ( rj_lab_entry c ) )
            } {
                ( vec_push [i] . c cs_off - ( rj_here c ) 4 ) ( vec_push [i] . c cs_fx fx )
                ( vec_push [i] . c cs_ab ab ) ( vec_push [i] . c cs_nr nr ) ( vec_push [i] . c cs_kind 0 ) ( vec_push [i] . c cs_np np )
            }
        } {
            ( rj_b c 73 ) ( rj_b c 137 ) ( rj_b c 8 )  // mov [r8],rcx — the driver may run guest code above us
            ( rj_b c 72 ) ( rj_b c 199 ) ( rj_b c 71 ) ( rj_b c 32 ) ( rj_d c fx )  // mov qword[rdi+32], fidx
            ( rj_b c 72 ) ( rj_b c 199 ) ( rj_b c 71 ) ( rj_b c 40 ) ( rj_d c ab )  // mov qword[rdi+40], argbase
            ( rj_callout c 16 )
            ? == nr 1 { ( rj_ldf c 1 0 ab ) } {}  // the bridge left result 0 in memory only
        }
    }
    // results: result 0 is in rax on both paths. A memory-ABI callee and the
    // bridge also leave every result in its home; a register-ABI callee
    // stores nothing, so a spilled result is stored here
    = k 0
    ~ < k nr {
        : i o ( rj_dd c r k )
        ? ( rj_dlive c o ) {
            : i dl ( rj_dloc c o )
            ? == nr 1 { ? | | fast != dl ( rjl_mem ) ! ( rj_dcanon c o ) { ( rj_result c o & fast ( rj_pi32 c r 62 ) ) } {} } {
                ? != dl ( rjl_mem ) { ( rj_move c dl ( rj_ds c o ) ( rjl_mem ) ? ( rj_isvec c ( rj_ds c o ) ) ( rj_ds c o ) + ab k ) } {}
            }
        } {}
        = k + k 1
    }
}

@ rj_e_ret inout Rj c i r → v {
    : i nres ( rj_rw c r 2 )
    ? == 1 ( rj_get c ( rjs_fast ) ) {  // the register ABI: result 0 in rax, nothing else
        ? > nres 0 { : i o0 ( rj_u c r 0 ) ( rj_ldg c 0 ( rj_uloc c o0 ) ( rj_us c o0 ) 0 ) } {}
        ( rj_epilogue c )
        ^ v
    } {}
    // the args pointer: still in rsi when a frameless function never took
    // rsi, else saved on the stack
    : i ap ? & ( rj_frameless c ) ! ( rj_uses c 6 ) 6 1
    ? == ap 1 { ( rj_rm c 0 1 0 139 1 4 -1 0 ( rj_argsp c ) 0 ) } {}  // mov rcx,[rsp(+8)]
    : ~ i k 0
    ~ < k nres {
        : i o ( rj_u c r k )
        : i l ( rj_uloc c o )
        : i s ( rj_us c o )
        : i disp * k 8
        ? ( rj_isvec c s ) {
            ? != 0 & ( rj_shr ( rj_get c ( rjs_rv ) ) k ) 1 {  // movups [ap+8k], x: both halves
                ? ! ( rj_isx l ) { ( rj_ldx c 0 l s ) } {}
                ( rj_rm c 0 0 1 17 ? ( rj_isx l ) - l 16 0 ap -1 0 disp 0 )
            } {}
        } { ? ( rj_isx l ) { ( rj_rm c 242 0 1 17 - l 16 ap -1 0 disp 0 ) } {  // movsd [ap+8k], x
                : ~ i vr ( rj_greg l )
                ? < vr 0 { ( rj_ldg c 0 l s 0 ) = vr 0 } {}
                ( rj_rm c 0 1 0 137 vr ap -1 0 disp 0 )  // mov [ap+8k], r
            } }
        = k + k 1
    }
    ? & > nres 0 == 0 & 1 ( rj_get c ( rjs_rv ) ) { : i o0 ( rj_u c r 0 ) ( rj_ldg c 0 ( rj_uloc c o0 ) ( rj_us c o0 ) 0 ) } {}  // result 0 also in rax
    ( rj_restore_inv c )
    ( rj_epilogue c )
}

// ── division by a constant ──────────────────────────────────────
// Hacker's Delight magicu2, W = 32 (w 0) or 64 (w 1): unsigned division by
// d (3 ≤ d < 2^W, not a power of two) is q = mulhu(x, M) >> s, or — the add
// indicator a = 1 — the same with the W+1-bit magic M + 2^W. [M, a, s]
@ rj_magicu i dd i w → ( Vec i ) {
    : u64 d # u64 dd
    : u64 mask ? == w 1 # u64 -1 # u64 4294967295
    : u64 nc ? == w 1 # u64 9223372036854775807 # u64 2147483647
    : u64 hb + nc # u64 1
    : i wb ? == w 1 64 32
    : ~ i a 0
    : ~ i p - wb 1
    : ~ u64 q / nc d
    : ~ u64 r - nc * q d
    : ~ u64 pw # u64 0
    : ~ b go T
    ~ go {
        = p + p 1
        ? == p wb { = pw # u64 1 } { = pw & * pw # u64 2 mask }
        ? >= + r # u64 1 - d r {
            ? >= q nc { = a 1 } {}
            = q & + * q # u64 2 # u64 1 mask
            = r & - + * r # u64 2 # u64 1 d mask
        } {
            ? >= q hb { = a 1 } {}
            = q & * q # u64 2 mask
            = r & + * r # u64 2 # u64 1 mask
        }
        : u64 delta & - - d # u64 1 r mask
        = go & < p * 2 wb | < pw delta & == pw delta == r # u64 0
    }
    : ( Vec i ) out ( vec_new [i] )
    ( vec_push [i] out # i & + q # u64 1 mask ) ( vec_push [i] out a ) ( vec_push [i] out - p wb )
    ^ out
}

// Hacker's Delight magic (signed), W = 32 / 64, 3 ≤ |d| < 2^(W-1):
// q = mulhs(x, M) (+ x when d > 0 and M < 0, − x when d < 0 and M > 0),
// arithmetic-shifted by s, plus its own sign bit. M comes back as the
// signed W-bit value, sign-extended. [M, s]
@ rj_magics i dd i w → ( Vec i ) {
    : u64 mask ? == w 1 # u64 -1 # u64 4294967295
    : u64 two ? == w 1 # u64 9223372036854775808 # u64 2147483648
    : i wb ? == w 1 64 32
    : u64 ad # u64 ? < dd 0 - 0 dd dd
    : u64 t + two # u64 ? < dd 0 1 0
    : u64 anc - - t # u64 1 % t ad
    : ~ i p - wb 1
    : ~ u64 q1 / two anc
    : ~ u64 r1 - two * q1 anc
    : ~ u64 q2 / two ad
    : ~ u64 r2 - two * q2 ad
    : ~ b go T
    ~ go {
        = p + p 1
        = q1 & * q1 # u64 2 mask
        = r1 & * r1 # u64 2 mask
        ? >= r1 anc { = q1 & + q1 # u64 1 mask = r1 - r1 anc } {}
        = q2 & * q2 # u64 2 mask
        = r2 & * r2 # u64 2 mask
        ? >= r2 ad { = q2 & + q2 # u64 1 mask = r2 - r2 ad } {}
        : u64 delta - ad r2
        = go | < q1 delta & == q1 delta == r1 # u64 0
    }
    : ~ u64 m & + q2 # u64 1 mask
    ? < dd 0 { = m & - # u64 0 m mask } {}
    : ~ i mi # i m
    ? == w 0 { = mi >> << mi 32 32 } {}
    : ( Vec i ) out ( vec_new [i] )
    ( vec_push [i] out mi ) ( vec_push [i] out - p wb )
    ^ out
}

// reg ← operand; an i32 (w 0) widened from its low half — sign-extended
// when sgn, zero-extended otherwise (a div/rem operand need not be canonical)
@ rj_ldw inout Rj c i reg i loc i s i w i sgn → v {
    ? == w 1 { ( rj_ldg c reg loc s 0 ) ^ v } {}
    : i src ? ( rj_isg loc ) loc reg
    ? ! ( rj_isg loc ) { ( rj_ldg c reg loc s 0 ) } {}
    ? == sgn 1 { ( rj_movsxd c reg src ) } { ( rj_mov32 c reg src ) }
}

// one-operand group 3 on rcx: mul 4, imul 5, neg 3 (on `rm`)
@ rj_grp3 inout Rj c i ext i rm → v { ( rj_rex c 1 0 0 rm 0 ) ( rj_b c 247 ) ( rj_modrr c ext rm ) }

// rax ← rax * k (64-bit)
@ rj_imul_k inout Rj c i k → v {
    ? ( rj_fits32 k ) { ( rj_imul_rri c 1 0 0 k ) } { ( rj_ripop c 0 1 1 175 0 k ) }
}

// rcx − rax: the remainder from x (rcx) and q·d (rax), in def od's register
// (which is not rcx: rj_clobcx), else in rax. Returns where.
@ rj_rem_tail inout Rj c i od → i {
    : i dl ( rj_dloc c od )
    ? & & ( rj_isg dl ) != dl 0 != dl 1 {
        ( rj_mov_rr c 1 dl 1 ) ( rj_alu_rr c 1 5 dl 0 ) ^ dl  // mov dst,rcx; sub dst,rax
    } {}
    ( rj_grp3 c 3 0 ) ( rj_alu_rr c 1 0 0 1 )  // neg rax; add rax,rcx
    ^ 0
}

// Division by a constant divisor: shifts for a power of two, otherwise a
// multiply by the reciprocal (Hacker's Delight ch. 10) — no div, no zero
// test. Leaves the record to rj_e_div (F) when the divisor is not a
// constant, is 0, is −1 under a signed quotient (MIN / −1 traps), is the
// signed minimum, or is ≥ 2^63 unsigned.
@ rj_e_divk inout Rj c i r → b {
    : i op ( rj_rw c r 0 )
    : i ob ( rj_u c r 1 )
    ? != ( rj_uloc c ob ) ( rjl_imm ) { ^ F } {}
    : i w ? >= op 105 1 0
    : b uns | | | == op 97 == op 99 == op 106 == op 108
    : b rem | | | == op 98 == op 99 == op 107 == op 108
    : ~ i d ( rj_kval c ( rj_us c ob ) )
    ? == w 0 { = d ? uns & d 4294967295 ( rj_sx32 d ) } {}
    ? == d 0 { ^ F } {}
    ? & ! uns & == d -1 ! rem { ^ F } {}
    ? & ! uns == d ? == w 1 -9223372036854775808 -2147483648 { ^ F } {}
    ? & uns < d 0 { ^ F } {}  // ≥ 2^63
    : i oa ( rj_u c r 0 )
    : i od ( rj_dd c r 0 )
    ? ! ( rj_dlive c od ) { ^ T } {}  // cannot trap: nothing to do
    : i al ( rj_uloc c oa )
    : i as ( rj_us c oa )
    : i ad ? < d 0 - 0 d d
    : b pow2 == 0 & ad - ad 1
    : ~ i k 0
    ? pow2 { ~ < << 1 k ad { = k + k 1 } } {}
    : ~ i at 0  // the register the result is made in
    ? == ad 1 {  // x / ±1 (+1 only here) and x rem ±1
        ? rem { ( rj_rr c 0 0 0 49 0 0 0 ) } { ( rj_ldw c 0 al as w 1 ) }  // xor eax,eax / the canonical x
    } {
        ? uns {
            ( rj_ldw c 1 al as w 0 )
            ? pow2 {
                ( rj_mov_rr c 1 0 1 )
                ? rem {
                    ? <= k 31 { ( rj_alu_ri c 1 4 0 - << 1 k 1 ) } { ( rj_shift_ri c 1 4 0 - 64 k ) ( rj_shift_ri c 1 5 0 - 64 k ) }
                } { ( rj_shift_ri c 1 5 0 k ) }
            } {
                : ( Vec i ) mg ( rj_magicu d w )
                : i m ( vec_at [i] mg 0 )
                : i a ( vec_at [i] mg 1 )
                : i s ( vec_at [i] mg 2 )
                ? == w 0 {
                    ? ( rj_fits32 m ) { ( rj_imul_rri c 1 0 1 m ) } { ( rj_mov_rr c 1 0 1 ) ( rj_ripop c 0 1 1 175 0 m ) }
                    ? == a 0 { ( rj_shift_ri c 1 5 0 + 32 s ) } {
                        ( rj_shift_ri c 1 5 0 32 ) ( rj_alu_rr c 1 0 0 1 )  // shr rax,32; add rax,rcx
                        ? > s 0 { ( rj_shift_ri c 1 5 0 s ) } {}
                    }
                } {
                    ( rj_mov_ri c 0 m 0 ) ( rj_grp3 c 4 1 )  // mov rax,M; mul rcx
                    ? == a 0 {
                        ? > s 0 { ( rj_shift_ri c 1 5 2 s ) } {}
                        ( rj_mov_rr c 1 0 2 )
                    } {
                        ( rj_mov_rr c 1 0 1 ) ( rj_alu_rr c 1 5 0 2 )  // rax = x - t
                        ( rj_shift_ri c 1 5 0 1 ) ( rj_alu_rr c 1 0 0 2 )  // (x - t) >> 1 + t
                        ? > s 1 { ( rj_shift_ri c 1 5 0 - s 1 ) } {}
                    }
                }
                ? rem {
                    ( rj_imul_k c d ) = at ( rj_rem_tail c od )
                    ? & & == w 0 > d 2147483648 ( rj_dcanon c od ) { ( rj_movsxd c at at ) } {}  // a u32 remainder ≥ 2^31
                } {}
            }
        } {
            ( rj_ldw c 1 al as w 1 )
            ? pow2 {
                ( rj_mov_rr c 1 0 1 ) ( rj_shift_ri c 1 7 0 63 ) ( rj_shift_ri c 1 5 0 - 64 k )  // t = 2^k − 1 when x < 0
                ( rj_alu_rr c 1 0 0 1 )  // x + t
                ? rem {
                    ? <= k 31 { ( rj_alu_ri c 1 4 0 - 0 << 1 k ) } { ( rj_shift_ri c 1 7 0 k ) ( rj_shift_ri c 1 4 0 k ) }
                    = at ( rj_rem_tail c od )
                } {
                    ( rj_shift_ri c 1 7 0 k )
                    ? < d 0 { ( rj_grp3 c 3 0 ) } {}
                }
            } {
                : ( Vec i ) mg ( rj_magics d w )
                : i m ( vec_at [i] mg 0 )
                : i s ( vec_at [i] mg 1 )
                : i hq ? == w 0 0 2  // where mulhs lands: rax (i32) / rdx (i64)
                ? == w 0 {
                    ( rj_imul_rri c 1 0 1 m ) ( rj_shift_ri c 1 7 0 32 )  // (x·M) >> 32
                } {
                    ( rj_mov_ri c 0 m 0 ) ( rj_grp3 c 5 1 )  // mov rax,M; imul rcx
                }
                ? & > d 0 < m 0 { ( rj_alu_rr c 1 0 hq 1 ) } {}
                ? & < d 0 > m 0 { ( rj_alu_rr c 1 5 hq 1 ) } {}
                ? > s 0 { ( rj_shift_ri c 1 7 hq s ) } {}
                // q += q >>> 63, landing in rax: the sign goes to whichever of
                // rax/rdx does not hold q, then add rax,rdx
                : i ot ? == hq 0 2 0
                ( rj_mov_rr c 1 ot hq ) ( rj_shift_ri c 1 5 ot 63 ) ( rj_alu_rr c 1 0 0 2 )
                ? rem { ( rj_imul_k c d ) = at ( rj_rem_tail c od ) } {}
            }
        }
    }
    ( rj_stg c ( rj_dloc c od ) ( rj_ds c od ) at )
    ^ T
}

// ── lowering: the rest ──────────────────────────────────────────
// MULHU64: rdx:rax ← rax·rcx, and the high word is the result — the
// registers a div uses, so the same rules keep them clear: no web touching
// the record lives in rcx (rj_clobcx) and none live across it in rdx
// (rj_clobdx).
@ rj_e_mulhu inout Rj c i r → v {
    : i oa ( rj_u c r 0 )
    : i ob ( rj_u c r 1 )
    : i od ( rj_dd c r 0 )
    ? ! ( rj_dlive c od ) { ^ v } {}
    : i dl ( rj_dloc c od )
    : b swap == 2 ( rj_uloc c ob )
    : i o1 ? swap ob oa
    : i o2 ? swap oa ob
    ( rj_ldg c 2 ( rj_uloc c o1 ) ( rj_us c o1 ) 0 )
    ? ( rj_bmi ) {
        : i tr ? ( rj_isg dl ) dl 0
        ( rj_mulx c tr tr ( rj_uloc c o2 ) ( rj_us c o2 ) )
        ? != tr dl { ( rj_stg c dl ( rj_ds c od ) tr ) } {}
        ^ v
    } {}
    ( rj_ldg c 0 ( rj_uloc c o2 ) ( rj_us c o2 ) 0 )
    ( rj_rex c 1 0 0 2 0 ) ( rj_b c 247 ) ( rj_modrr c 4 2 )  // mul rdx
    ( rj_stg c dl ( rj_ds c od ) 2 )
}

// hi:lo = [the operand at loc] × rdx, neither half through rax (mulx); two
// equal registers keep the high half
@ rj_mulx inout Rj c i hi i lo i loc i s → v {
    : ~ i rm ( rj_greg loc )
    ? & < rm 0 != loc ( rjl_mem ) { ( rj_ldg c 0 loc s 0 ) = rm 0 } {}
    : i r ^^ & >> hi 3 1 1
    : i b1 ? < rm 0 1 ^^ & >> rm 3 1 1
    ( rj_b c 196 ) ( rj_b c | | << r 7 64 | << b1 5 2 )  // C4 R̄ 1 B̄ map 0F38
    ( rj_b c | 131 << ^^ & lo 15 15 3 )  // W=1 vvvv=lo L=0 pp=F2
    ( rj_b c 246 )
    ? < rm 0 { ( rj_modmem c hi 3 -1 0 ( rj_home c s ) ) } { ( rj_modrr c hi rm ) }
}

// MULW: both halves of B × C. One operand goes through rdx, which the
// record destroys (rj_clobdx).
@ rj_e_mulw inout Rj c i r → v {
    : i oa ( rj_u c r 0 )
    : i ob ( rj_u c r 1 )
    : i ol ( rj_dd c r 0 )
    : i oh ( rj_dd c r 1 )
    : b ll ( rj_dlive c ol )
    : b lh ( rj_dlive c oh )
    ? ! | ll lh { ^ v } {}
    : i dl ( rj_dloc c ol )
    : i dh ( rj_dloc c oh )
    : b swap == 2 ( rj_uloc c ob )  // the second one sits in rdx already
    : i o1 ? swap ob oa
    : i o2 ? swap oa ob
    ( rj_ldg c 2 ( rj_uloc c o1 ) ( rj_us c o1 ) 0 )
    ? ( rj_bmi ) {
        : i th ? & lh ( rj_isg dh ) dh ? & ll == dl 2 0 2
        : i tl ? ll ? ( rj_isg dl ) dl 0 th
        ( rj_mulx c ? lh th ? == tl 0 2 0 tl ( rj_uloc c o2 ) ( rj_us c o2 ) )
        ? & ll != tl dl { ( rj_stg c dl ( rj_ds c ol ) tl ) } {}
        ? & lh != th dh { ( rj_stg c dh ( rj_ds c oh ) th ) } {}
        ^ v
    } {}
    ( rj_ldg c 0 ( rj_uloc c o2 ) ( rj_us c o2 ) 0 )
    ( rj_rex c 1 0 0 2 0 ) ( rj_b c 247 ) ( rj_modrr c 4 2 )  // mul rdx: rdx:rax
    ? & ll == dl 2 {  // the low half's register holds the high one
        ? lh { ( rj_stg c dh ( rj_ds c oh ) 2 ) } {}
        ( rj_mov_rr c 1 2 0 )
        ^ v
    } {}
    ? ll { ( rj_stg c dl ( rj_ds c ol ) 0 ) } {}
    ? lh { ( rj_stg c dh ( rj_ds c oh ) 2 ) } {}
}

// FWD: a load that a store already answered. Its address and the store's are
// equal unless the store's sum wrapped; then the load is out of bounds.
@ rj_e_fwd inout Rj c i r → v {
    : i od ( rj_dd c r 0 )
    : i need ( rj_rw c r 4 )
    ? > need 0 {
        : i ob ( rj_u c r 1 )
        : ~ i rg ( rj_greg ( rj_uloc c ob ) )
        ? < rg 0 { ( rj_ldg c 0 ( rj_uloc c ob ) ( rj_us c ob ) 0 ) = rg 0 } {}
        ( rj_alu_ri c 0 7 rg - 0 need )  // cmp root, 2^32 - need
        ( rj_jcc c 3 ( rj_stub_oob c ) )  // jae
    } {}
    ? ( rj_dlive c od ) { : i oa ( rj_u c r 0 ) ( rj_move c ( rj_dloc c od ) ( rj_ds c od ) ( rj_uloc c oa ) ( rj_us c oa ) ) } {}
}

// ADC: dst = x + (p <u q), + y when there is one. The compare comes first:
// nothing behind it touches the carry until the add takes it.
@ rj_e_adc inout Rj c i r → v {
    : i od ( rj_dd c r 0 )
    : b stands == ( rj_here c ) ( rj_get c ( rjs_cfpos ) )
    ( rj_set c ( rjs_cfpos ) -1 )  // the carry in front was for this record, also when nobody wants its sum
    ? ! ( rj_dlive c od ) { ^ v } {}
    : i op ( rj_u c r 1 )
    : i oq ( rj_u c r 2 )
    ? stands {} {
        ( rj_cmp1 c 1 ( rj_uloc c op ) ( rj_us c op ) ( rj_uloc c oq ) ( rj_us c oq ) )
    }
    : i dl ( rj_dloc c od )
    : i tr ? ( rj_isg dl ) dl 0
    : ~ i ox ( rj_u c r 0 )
    ? < + ox 3 ( vec_at [i] . c uoff + r 1 ) {
        : ~ i oy + ox 3
        ? == tr ( rj_uloc c oy ) { : i t ox = ox oy = oy t } {}
        ( rj_ldg c tr ( rj_uloc c ox ) ( rj_us c ox ) 1 )
        ( rj_opsrc c 1 2 tr ( rj_uloc c oy ) ( rj_us c oy ) )
    } {
        ( rj_ldg c tr ( rj_uloc c ox ) ( rj_us c ox ) 1 )
        ( rj_alu_ri c 1 2 tr 0 )
    }
    ? != tr dl { ( rj_stg c dl ( rj_ds c od ) tr ) } {}
}

// SWAP: dst = bswap(src) >> D
@ rj_e_swap inout Rj c i r → v {
    : i od ( rj_dd c r 0 )
    ? ! ( rj_dlive c od ) { ^ v } {}
    : i w ? == ( rj_rw c r 0 ) ( mid_swap64 ) 1 0
    : i down ( rj_rw c r 4 )
    : i ob ( rj_u c r 0 )
    : i dl ( rj_dloc c od )
    : i tr ? ( rj_isg dl ) dl 0
    ( rj_ldg c tr ( rj_uloc c ob ) ( rj_us c ob ) 0 )
    ( rj_rex c w 0 0 tr 0 ) ( rj_b c 15 ) ( rj_b c + 200 & tr 7 )
    ? > down 0 { ( rj_shift_ri c w 5 tr down ) } {}
    // (as an i32: what is shifted down out of the low four bytes is not negative)
    ? & & == 1 ( rj_rw c r 3 ) ( rj_dcanon c od ) | == w 1 == down 0 { ( rj_movsxd c tr tr ) } {}
    ? != tr dl { ( rj_stg c dl ( rj_ds c od ) tr ) } {}
}

@ rj_e_div inout Rj c i r → v {
    ? ( rj_e_divk c r ) { ^ v } {}
    : i op ( rj_rw c r 0 )
    : i w ? >= op 105 1 0
    : i oa ( rj_u c r 0 )
    : i ob ( rj_u c r 1 )
    : i od ( rj_dd c r 0 )
    ( rj_ldg c 1 ( rj_uloc c ob ) ( rj_us c ob ) 0 )
    ( rj_ldg c 0 ( rj_uloc c oa ) ( rj_us c oa ) 0 )
    : b uns | | | == op 97 == op 99 == op 106 == op 108
    ? & == w 0 uns { ( rj_mov32 c 0 0 ) } {}  // the unsigned view of an i32
    ( rj_test_rr c w 1 1 )
    ( rj_jcc c 4 ( rj_stub_div0 c ) )
    ? uns {
        ( rj_rr c 0 0 0 49 2 2 0 )  // xor edx,edx
        ( rj_rex c w 0 0 1 0 ) ( rj_b c 247 ) ( rj_modrr c 6 1 )  // div rcx/ecx
        ? | == op 99 == op 108 { ( rj_mov_rr c 1 0 2 ) } {}  // the remainder
    } {
        ( rj_alu_ri c w 7 1 -1 )  // cmp rcx,-1
        : i ne ( rj_jcc_fwd c 5 )
        : ~ i skip -1
        ? | == op 96 == op 105 {  // MIN / -1 overflows
            ? == w 1 { ( rj_mov_ri c 2 -9223372036854775808 0 ) ( rj_alu_rr c 1 7 0 2 ) } {
                ( rj_alu_ri c 0 7 0 -2147483648 ) }
            ( rj_jcc c 4 ( rj_stub_iovf c ) )
        } {  // x rem -1 = 0
            ( rj_rr c 0 0 0 49 0 0 0 )  // xor eax,eax
            = skip ( rj_jmp_fwd c )
        }
        ( rj_land c ne )
        ( rj_rex c w 0 0 0 0 ) ( rj_b c 153 )  // cqo / cdq
        ( rj_rex c w 0 0 1 0 ) ( rj_b c 247 ) ( rj_modrr c 7 1 )  // idiv rcx/ecx
        ? | == op 98 == op 107 { ( rj_mov_rr c 1 0 2 ) } {}
        ? >= skip 0 { ( rj_land c skip ) } {}
    }
    ? & == w 0 ( rj_dcanon c od ) { ( rj_movsxd c 0 0 ) } {}
    ( rj_stg c ( rj_dloc c od ) ( rj_ds c od ) 0 )
}

// Globals touched only outside loops leave r9 to the allocator: each
// access then loads their base from the context (rj_globase)
@ rj_globmode inout Rj c → v {
    ? != 1 ( rj_get c ( rjs_glob ) ) { ^ v } {}
    : i n ( rj_get c ( rjs_n ) )
    : ~ i r 0
    ~ < r n {
        : i op ( rj_rw c r 0 )
        ? | | == op 52 == op 53 >= op 1026 { ? > ( vec_at [i] . c depth r ) 1 { ^ v } {} } {}
        = r + r 1
    }
    ( rj_set c ( rjs_glob ) 2 )
    ( rj_set c ( rjs_forbid ) - ( rj_get c ( rjs_forbid ) ) 512 )
}

// the register a global is reached through: the memory's base when they are
// in front of it, r9 when reserved for their own, else s, loaded from the
// context (in rdi, or saved at [rsp] when rdi was handed out)
@ rj_globase inout Rj c i s → i {
    ? != 0 ( rj_get c ( rjs_gnear ) ) { ^ 11 } {}
    ? == 1 ( rj_get c ( rjs_glob ) ) { ^ 9 } {}
    ? ( rj_uses c 7 ) { ( rj_rm c 0 1 0 139 s 4 -1 0 0 0 ) ( rj_rm c 0 1 0 139 s s -1 0 24 0 ) } {  // mov s,[rsp]; mov s,[s+24]
        ( rj_rm c 0 1 0 139 s 7 -1 0 24 0 ) }  // mov s,[rdi+24]
    ^ s
}

// … and where cell g is from there
@ rj_gdisp inout Rj c i g → i { ^ - * g 8 ( rj_get c ( rjs_gnear ) ) }

@ rj_e_gget inout Rj c i r → v {
    : i od ( rj_dd c r 0 )
    ? ! ( rj_dlive c od ) { ^ v } {}
    : i disp ( rj_gdisp c ( rj_rw c r 2 ) )
    : i dl ( rj_dloc c od )
    : i gb ( rj_globase c 0 )
    ? ( rj_isx dl ) { ( rj_rm c 242 0 1 16 - dl 16 gb -1 0 disp 0 ) ^ v } {}  // movsd x,[base+8g]
    : i tr ? ( rj_isg dl ) dl 0
    // mov r,[base+8g], or movsxd: an i32's cell has nothing to say in its high half
    : i gw ? ( rj_dcanon c od ) 1 0
    ( rj_rm c 0 gw 0 ? & == gw 1 == 1 ( rj_rw c r 3 ) 99 139 tr gb -1 0 disp 0 )
    ? != tr dl { ( rj_stg c dl ( rj_ds c od ) tr ) } {}
}

@ rj_e_gset inout Rj c i r → v {
    : i o ( rj_u c r 0 )
    : i l ( rj_uloc c o )
    : i disp ( rj_gdisp c ( rj_rw c r 1 ) )
    : i w ? == 1 ( rj_rw c r 3 ) 0 1  // an i32: the low half, and whoever reads it extends the sign
    ? | ( rj_isx l ) ( rj_isg l ) {
        : i gb ( rj_globase c 0 )
        ? ( rj_isx l ) { ( rj_rm c 242 0 1 17 - l 16 gb -1 0 disp 0 ) } { ( rj_rm c 0 w 0 137 l gb -1 0 disp 0 ) }  // movsd / mov [base+8g],v
        ^ v
    } {}
    ( rj_ldg c 0 l ( rj_us c o ) 0 )
    : ~ i t 9
    ? & != 1 ( rj_get c ( rjs_glob ) ) == 0 ( rj_get c ( rjs_gnear ) ) { = t ( rj_tmp_on c 0 ) } {}
    : i gb ( rj_globase c t )
    ( rj_rm c 0 w 0 137 0 gb -1 0 disp 0 )  // mov [base+8g],rax
    ? != t 9 { ( rj_tmp_off c t ) } {}
}

@ rj_e_const inout Rj c i r → v {
    : i od ( rj_dd c r 0 )
    ? ! ( rj_dlive c od ) { ^ v } {}
    : i dl ( rj_dloc c od )
    : i kq ( rj_rw c r 2 )
    ? ( rj_isg dl ) { ( rj_mov_ri c dl kq 0 ) ^ v } {}
    ? ( rj_isx dl ) {
        ? == kq 0 { ( rj_rr c 0 0 1 87 - dl 16 - dl 16 0 ) } { ( rj_mov_ri c 0 kq 0 ) ( rj_movq_xg c - dl 16 0 ) }
        ^ v
    } {}
    : i ds ( rj_ds c od )
    ? ( rj_fits32 kq ) { ( rj_rm c 0 1 0 199 0 3 -1 0 ( rj_home c ds ) 0 ) ( rj_d c kq ) } {
        ( rj_mov_ri c 0 kq 0 ) ( rj_stf c 1 ds 0 ) }
}

@ rj_e_mov inout Rj c i r → v {
    : i op ( rj_rw c r 0 )
    : i o ( rj_u c r 0 )
    : i od ( rj_dd c r 0 )
    ? ! ( rj_dlive c od ) { ^ v } {}
    // i32.reinterpret_f32 makes an i32 (canonical: sign-extended when a
    // consumer reads the high half); f32.reinterpret_i32 an f32, whose bits
    // a place holds zero-extended
    : b sx & == op 153 ( rj_dcanon c od )
    ? | sx == op 155 {
        : i dl ( rj_dloc c od )
        : i tr ? ( rj_isg dl ) dl 0
        ( rj_ldg c tr ( rj_uloc c o ) ( rj_us c o ) 0 )
        ? sx { ( rj_movsxd c tr tr ) } { ( rj_mov32 c tr tr ) }
        ? != tr dl { ( rj_stg c dl ( rj_ds c od ) tr ) } {}
        ^ v
    } {}
    ( rj_move c ( rj_dloc c od ) ( rj_ds c od ) ( rj_uloc c o ) ( rj_us c o ) )
}

// ── prologue, epilogue, stubs ───────────────────────────────────
@ rj_saved i k → i {  // push order of the callee-saved registers
    ? == k 0 { ^ 5 } {}
    ^ + 11 k  // r12..r15
}

@ rj_epilogue inout Rj c → v {
    : i used ( rj_get c ( rjs_used ) )
    ? ( rj_uses c 7 ) { ( rj_pop c 7 ) } {}  // the context, back in rdi for the caller
    ? ( rj_window c ) { ( rj_pop c 6 ) } {}
    ? ( rj_frameless c ) {} { ( rj_pop c 3 ) }
    : ~ i k 4
    ~ >= k 0 {
        : i l ( rj_saved k )
        ? != 0 & ( rj_shr used l ) 1 { ( rj_pop c l ) } {}
        = k - k 1
    }
    ( rj_b c 195 )  // ret
}

// one entry web's initial value: a parameter from the caller's window
// (arg0 in rdx when there is exactly one), anything else zero
@ rj_entry1 inout Rj c i wv → v {
    : i s ( vec_at [i] . c wslot wv )
    : i l ( vec_at [i] . c wloc wv )
    : i np ( rj_get c ( rjs_np ) )
    ? & ( rj_isvec c s ) < ( rj_slot c s ) np {
        : i x ? ( rj_isx l ) - l 16 0
        ( rj_rm c 0 0 1 16 x 6 -1 0 * 8 ( rj_slot c s ) 0 )  // movups x,[rsi+8s]
        ? ! ( rj_isx l ) { ( rj_stfx c s x ) } {}
        ^ v
    } {}
    ? < s np {
        : i zw ? ( rj_pzx c wv ) 0 1  // 0: a 32-bit move, which zero-extends
        ? == np 1 {
            ? ( rj_isg l ) { ? | != l 2 == zw 0 { ( rj_rr c 0 zw 0 137 2 l 0 ) } {} } {  // mov r,rdx
                ? ( rj_isx l ) { ( rj_movq_xg c - l 16 2 ) } {
                    ? == zw 0 { ( rj_mov32 c 2 2 ) } {}
                    ( rj_stf c 1 s 2 ) } }
        } {
            : i disp * s 8
            ? ( rj_isg l ) { ( rj_rm c 0 zw 0 139 l 6 -1 0 disp 0 ) } {  // mov r,[rsi+8s]
                ? ( rj_isx l ) { ( rj_rm c 242 0 1 16 - l 16 6 -1 0 disp 0 ) } {  // movsd x,[rsi+8s]
                    ( rj_rm c 0 zw 0 139 0 6 -1 0 disp 0 ) ( rj_stf c 1 s 0 ) } }
        }
    } {
        // a declared local: zero, or null (-1) for a reference
        : b isref & < s ( vec_len [i] . c ltype ) == 4 ( vec_at [i] . c ltype s )
        ? isref {
            ? ( rj_isg l ) { ( rj_mov_ri c l -1 0 ) } {
                ? ( rj_isx l ) { ( rj_mov_ri c 0 -1 0 ) ( rj_movq_xg c - l 16 0 ) } {
                    ( rj_rm c 0 1 0 199 0 3 -1 0 ( rj_home c s ) 0 ) ( rj_d c -1 ) } }
        } {
            ? ( rj_isg l ) { ( rj_rr c 0 0 0 49 l l 0 ) } {
                ? ( rj_isx l ) { ( rj_rr c 0 0 1 87 - l 16 - l 16 0 ) } {
                    ( rj_rm c 0 1 0 199 0 3 -1 0 ( rj_home c s ) 0 ) ( rj_d c 0 )
                    ? ( rj_isvec c s ) { ( rj_rm c 0 1 0 199 0 3 -1 0 + ( rj_home c s ) 8 0 ) ( rj_d c 0 ) } {} } }
        }
    }
}

// the invariant registers, from the context in rdi
@ rj_invariants inout Rj c → v {
    ( rj_b c 73 ) ( rj_b c 184 ) ( rj_q c ( rj_get c ( rjs_spcell ) ) )  // movabs r8, anchor
    ( rj_b c 76 ) ( rj_b c 139 ) ( rj_b c 95 ) ( rj_b c 8 )  // mov r11,[rdi+8]
    ( rj_b c 76 ) ( rj_b c 139 ) ( rj_b c 87 ) ( rj_b c 16 )  // mov r10,[rdi+16]
    ( rj_b c 76 ) ( rj_b c 139 ) ( rj_b c 79 ) ( rj_b c 24 )  // mov r9,[rdi+24]
}

// what rj_epilogue takes off the stack again
@ rj_pushes inout Rj c → v {
    : i used ( rj_get c ( rjs_used ) )
    : ~ i k 0
    ~ < k 5 {
        : i l ( rj_saved k )
        ? != 0 & ( rj_shr used l ) 1 { ( rj_push c l ) } {}
        = k + k 1
    }
    ? ( rj_frameless c ) {} { ( rj_push c 3 ) }
    ? ( rj_window c ) { ( rj_push c 6 ) } {}
    ? ( rj_uses c 7 ) { ( rj_push c 7 ) } {}  // the context, when rdi is handed out
}

// ── a loop that copies bytes ────────────────────────────────────
// [d + i] = [s + i], one byte a turn, for i up to n: a memcpy its compiler
// did not call one (zig's realloc is). LLVM would; here the loop at record h
// gets sixteen bytes a step in front of it, for whoever comes in from above,
// as long as more than that is left. What those steps must not change goes
// through the loop: a destination that starts inside the sixteen bytes
// behind its source, where one byte's copy is another's source, and the
// memory's end, where the bytes in front of it are written before the trap.
@ rj_e_copyloop inout Rj c i h → v {
    : i k ( vec_at [i] . c rblk h )
    : i last - ( vec_at [i] . c blast k ) 1
    ? | | != h ( vec_at [i] . c bfirst k ) > - last h 12 != 177 ( rj_rw c last 0 ) { ^ v } {}
    ? | != h ( rj_tgtrec ( rj_rw c last 1 ) ) != ( vec_at [i] . c opo h ) ( vec_at [i] . c opo + last 1 ) { ^ v } {}
    ? ( rj_hasfix c ( vec_at [i] . c soff k ) ) { ^ v } {}
    // an i32.add, a load8_u, a store8, and nothing else
    : ~ i ra -1
    : ~ i rl -1
    : ~ i rs -1
    : ~ i q h
    ~ < q last {
        : i op ( rj_rw c q 0 )
        ? == op 9 { ? >= ra 0 { ^ v } {} = ra q } {
            ? == op 21 { ? >= rl 0 { ^ v } {} = rl q } {
                ? | == op 29 == op 34 { ? >= rs 0 { ^ v } {} = rs q } { ? != op ( mid_nop ) { ^ v } {} } } }
        = q + q 1
    }
    ? | | < ra 0 < rl ra < rs rl { ^ v } {}
    : i cop >> ( rj_rw c last 5 ) 21
    : i oi ( rj_u c last 0 )
    : i on ( rj_u c last 2 )
    : i od ( rj_dd c last 0 )
    : i wi ( vec_at [i] . c uweb oi )
    // i = i + 1, and on while i < n or i != n
    ? | & != cop 59 != cop 57 | < wi 0 != wi ( vec_at [i] . c dweb od ) { ^ v } {}
    ? | ! ( rj_ukonst c last 1 ) ( rj_dcanon c od ) { ^ v } {}
    ? != 1 ( rj_kval c ( rj_us c ( rj_u c last 1 ) ) ) { ^ v } {}
    : i wt ( vec_at [i] . c dweb ( rj_dd c ra 0 ) )
    : i wv ( vec_at [i] . c dweb ( rj_dd c rl 0 ) )
    ? | | != 1 ( vec_at [i] . c wuse wt ) != 1 ( vec_at [i] . c wuse wv ) != 0 | ( rj_basek c ra ) ( rj_basek c rl ) { ^ v } {}
    ? | != wt ( vec_at [i] . c uweb ( rj_u c rs 0 ) ) != wv ( vec_at [i] . c uweb ( rj_u c rs 1 ) ) { ^ v } {}
    : i sd ? == wi ( vec_at [i] . c uweb ( rj_u c ra 0 ) ) 1 0  // which operand is the base
    : i ss ? == wi ( vec_at [i] . c uweb ( rj_u c rl 0 ) ) 1 0
    ? | != wi ( vec_at [i] . c uweb ( rj_u c ra - 1 sd ) ) != wi ( vec_at [i] . c uweb ( rj_u c rl - 1 ss ) ) { ^ v } {}
    : i li ( rj_uloc c oi )
    : i ld ( rj_uloc c ( rj_u c ra sd ) )
    : i ls ( rj_uloc c ( rj_u c rl ss ) )
    : i ln ( rj_uloc c on )
    // all in registers (n may be a constant), i in one and the same throughout
    ? | | ! ( rj_isg li ) ! ( rj_isg ld ) ! ( rj_isg ls ) { ^ v } {}
    ? | | == wi ( vec_at [i] . c uweb ( rj_u c ra sd ) ) == wi ( vec_at [i] . c uweb ( rj_u c rl ss ) ) == wi ( vec_at [i] . c uweb on ) { ^ v } {}
    ? | | != li ( rj_uloc c ( rj_u c ra - 1 sd ) ) != li ( rj_uloc c ( rj_u c rl - 1 ss ) ) != li ( rj_dloc c od ) { ^ v } {}
    ? & ! ( rj_isg ln ) != ln ( rjl_imm ) { ^ v } {}
    : i offs ( rj_rw c rl 3 )
    : i offd ( rj_rw c rs 3 )
    : i kn ? == ln ( rjl_imm ) ( rj_sx32 ( rj_kval c ( rj_us c on ) ) ) 0
    // two registers besides rax: not one of these, nor the frame's (rbx, rsp),
    // the context's (rdi) or the memory's (r11)
    : i taken | | | | 2201 << 1 li << 1 ld << 1 ls ? ( rj_isg ln ) << 1 ln 0
    : ~ i x 1
    ~ != 0 & >> taken x 1 { = x + x 1 }
    : ~ i y + x 1
    ~ != 0 & >> taken y 1 { = y + y 1 }
    ( rj_push c x ) ( rj_push c y )
    : ( Vec i ) out ( vec_new [i] )
    ? == ln ( rjl_imm ) { ( rj_alu_ri c 0 7 li kn ) } { ( rj_alu_rr c 0 7 li ln ) }  // cmp i,n
    ( vec_push [i] out ( rj_jcc_fwd c 3 ) )  // jae
    ( rj_lea c 0 0 ld -1 0 ( rj_sx32 - - offd offs 1 ) ) ( rj_alu_rr c 0 5 0 ls )  // eax = destination - source - 1
    ( rj_alu_ri c 0 7 0 15 )
    ( vec_push [i] out ( rj_jcc_fwd c 2 ) )  // jb
    ? ( rj_uses c 7 ) { ( rj_rm c 0 1 0 139 y 4 -1 0 16 0 ) ( rj_rm c 0 1 0 139 y y -1 0 16 0 ) } {  // the context lies under the two
        ( rj_rm c 0 1 0 139 y 7 -1 0 16 0 ) }
    ( rj_alu_ri c 1 5 y 16 )  // y = the last address sixteen bytes fit at
    ( rj_align16 c )
    : i top ( rj_here c )
    ? == ln ( rjl_imm ) { ( rj_mov_ri c 0 & kn 4294967295 0 ) } { ( rj_mov32 c 0 ln ) }
    ( rj_alu_rr c 0 5 0 li ) ( rj_alu_ri c 0 7 0 16 )
    ( vec_push [i] out ( rj_jcc_fwd c 6 ) )  // jbe: sixteen or fewer are left
    ( rj_lea c 0 0 ls li 0 0 )
    ? != offs 0 { ( rj_lea c 1 0 0 -1 0 offs ) } {}
    ( rj_alu_rr c 1 7 0 y )
    ( vec_push [i] out ( rj_jcc_fwd c 15 ) )  // jg
    ( rj_lea c 0 x ld li 0 0 )
    ? != offd 0 { ( rj_lea c 1 x x -1 0 offd ) } {}
    ( rj_alu_rr c 1 7 x y )
    ( vec_push [i] out ( rj_jcc_fwd c 15 ) )
    ( rj_rm c 0 0 1 16 0 11 0 0 0 0 )  // movups xmm0,[r11+rax]
    ( rj_rm c 0 0 1 17 0 11 x 0 0 0 )  // movups [r11+x],xmm0
    ( rj_alu_ri c 0 0 li 16 )
    ( rj_b c 233 ) ( rj_d c - top + ( rj_here c ) 4 )  // jmp top
    : ~ i f 0
    ~ < f ( vec_len [i] out ) { ( rj_land c ( vec_at [i] out f ) ) = f + f 1 }
    ( rj_pop c y ) ( rj_pop c x )
}

// The entry at a loop's head, for a frame the interpreter began: called as
// the driver calls the function, with rsi at the frame's slots, which hold
// every value the head expects. Each goes to its frame home, and to its
// register when it has one there; then the loop goes on. The results come
// back in the first slots. (The driver has seen to it that the frame fits
// the slab, __jit_callee.)
@ rj_osr inout Rj c → v {
    : i at ( rj_get c ( rjs_osr ) )
    ? < at 0 { ^ v } {}
    ( rj_align16 c )
    ( rj_set c ( rjs_osroff ) ( rj_here c ) )
    ( rj_invariants c )
    ( rj_b c 73 ) ( rj_b c 139 ) ( rj_b c 8 )  // mov rcx,[r8]
    ? == 1 ( rj_get c ( rjs_fast ) ) {  // the result comes in rax: put it into the slot
        ( rj_push c 6 )
        ( rj_b c 232 ) ( rj_d c 0 )  // call what follows
        : i site - ( rj_here c ) 4
        ( rj_pop c 6 )
        ? == 1 ( rj_get c ( rjs_ri32 ) ) { ( rj_movsxd c 0 0 ) } {}
        ? == 1 ( rj_get c ( rjs_nr ) ) { ( rj_rm c 0 1 0 137 0 6 -1 0 0 0 ) } {}  // mov [rsi],rax
        ( rj_b c 195 )
        ( rj_land c site )
    } {}
    ( rj_pushes c )
    ? ( rj_frameless c ) {} { ( rj_mov_rr c 1 3 1 ) }  // mov rbx,rcx
    : i nw ( vec_len [i] . c osw )
    : ~ i turn 0  // the homes, the registers but rsi, rsi
    ~ < turn 3 {
        : ~ i k 0
        ~ < k nw {
            : i w ( vec_at [i] . c osw k )
            : i l ( vec_at [i] . c osl k )
            : i s ( vec_at [i] . c wslot w )
            : i disp * 8 ( rj_slot c s )
            : i wide ? & == 0 ( vec_at [i] . c wcls w ) == 1 ( vec_at [i] . c wzx w ) 0 1  // as the web's writes leave it
            ? == turn 0 {
                ? ( rj_frameless c ) {} {
                    ( rj_rm c 0 wide 0 139 0 6 -1 0 disp 0 ) ( rj_stf c 1 s 0 )  // mov rax,[rsi+8s]; mov [rbx+8s],rax
                    ? ( rj_isvec c s ) { ( rj_rm c 0 1 0 139 0 6 -1 0 + disp 8 0 ) ( rj_rm c 0 1 0 137 0 3 -1 0 + ( rj_home c s ) 8 0 ) } {}
                }
            } {
                ? & ( rj_isx l ) == turn 1 {
                    ? ( rj_isvec c s ) { ( rj_rm c 0 0 1 16 - l 16 6 -1 0 disp 0 ) } { ( rj_rm c 242 0 1 16 - l 16 6 -1 0 disp 0 ) }  // movups / movsd
                } {}
                ? & ( rj_isg l ) == turn ? == l 6 2 1 { ( rj_rm c 0 wide 0 139 l 6 -1 0 disp 0 ) } {}
            }
            = k + k 1
        }
        = turn + turn 1
    }
    ( rj_jmp c at )
}

@ rj_prologue inout Rj c → v {
    : i np ( rj_get c ( rjs_np ) )
    // the driver entry: the invariant registers, then the 28-byte mark
    ( rj_invariants c )
    ? == np 1 { ( rj_b c 72 ) ( rj_b c 139 ) ( rj_b c 22 ) } { ( rj_b c 15 ) ( rj_b c 31 ) ( rj_b c 0 ) }  // mov rdx,[rsi] / nop3
    ( rj_b c 73 ) ( rj_b c 139 ) ( rj_b c 8 )  // mov rcx,[r8]
    // the memory entry (+28); a register-argument function's is a wrapper:
    // window → argument registers, the fast entry, result → window, and
    // the invariants a memory-ABI caller relies on
    : b fast == 1 ( rj_get c ( rjs_fast ) )
    ? fast {
        : i nr ( rj_get c ( rjs_nr ) )
        : ~ i k 0
        ~ < k np {
            ? | != k 0 != np 1 { ( rj_rm c 0 ? ( rj_own32 c k ) 0 1 0 139 ( rj_areg k ) 6 -1 0 * k 8 0 ) } {  // mov A[k],[rsi+8k]
                ? ( rj_own32 c k ) { ( rj_mov32 c 2 2 ) } {} }
            = k + k 1
        }
        ( rj_push c 6 )
        ( rj_b c 232 ) ( rj_d c 0 )  // call the fast entry
        ( vec_push [i] . c pat_at - ( rj_here c ) 4 ) ( vec_push [i] . c pat_rec ( rj_lab_fast c ) )
        ( rj_pop c 6 )
        ? == 1 ( rj_get c ( rjs_ri32 ) ) { ( rj_movsxd c 0 0 ) } {}
        ? == nr 1 { ( rj_rm c 0 1 0 137 0 6 -1 0 0 0 ) } {}  // mov [rsi],rax
        // rdi is the context again (the fast body gave it back)
        ( rj_b c 73 ) ( rj_b c 184 ) ( rj_q c ( rj_get c ( rjs_spcell ) ) )  // movabs r8, anchor
        ( rj_b c 76 ) ( rj_b c 139 ) ( rj_b c 79 ) ( rj_b c 24 )  // mov r9,[rdi+24]
        ( rj_b c 76 ) ( rj_b c 139 ) ( rj_b c 87 ) ( rj_b c 16 )  // mov r10,[rdi+16]
        ( rj_b c 195 )  // ret
        ( rj_align16 c )
        ( rj_set c ( rjs_fastoff ) ( rj_here c ) )
    } {}
    ( rj_pushes c )
    ? ( rj_frameless c ) {} {
        ( rj_mov_rr c 1 3 1 )  // mov rbx,rcx
        ( rj_frame_end c )
        ( rj_rm c 0 1 0 59 1 7 -1 0 64 0 )  // cmp rcx,[rdi+64] — the slab end (ctx[8])
        ( rj_jcc c 7 ( rj_stub_ovf c ) )  // ja
    }
    // a register-argument entry's parameters: one parallel copy out of the
    // argument registers (before anything else lands in them)
    ? fast {
        : ( Vec i ) dl ( vec_new [i] )
        : ( Vec i ) ds ( vec_new [i] )
        : ( Vec i ) sl ( vec_new [i] )
        : ( Vec i ) ss ( vec_new [i] )
        : i ne0 ( vec_len [i] . c entw )
        : ~ i q0 0
        ~ < q0 ne0 {
            : i wv ( vec_at [i] . c entw q0 )
            : i sp ( vec_at [i] . c wslot wv )
            ? & > ( vec_at [i] . c wuse wv ) 0 < sp np {
                // the extension its web asks for and it did not arrive with, on the way into a register or before
                : i pl ( vec_at [i] . c wloc wv )
                : ~ i ext ? ( rj_own32 c sp ) ? ( rj_pzx c wv ) -1 -2 ? ( rj_pzx c wv ) -3 -1
                ? & != ext -1 ! ( rj_isg pl ) {
                    ( rj_pmove1 c ( rj_areg sp ) ext ( rj_areg sp ) -1 ) = ext -1
                } {}
                ( vec_push [i] dl pl ) ( vec_push [i] ds ? == ext -1 sp ext )
                ( vec_push [i] sl ( rj_areg sp ) ) ( vec_push [i] ss -1 )
            } {}
            = q0 + q0 1
        }
        ( rj_pmove c dl ds sl ss )
        // r9 = the globals base (r9 may have carried an argument)
        ? == 1 ( rj_get c ( rjs_glob ) ) {
            ? ( rj_uses c 7 ) { ( rj_rm c 0 1 0 139 9 4 -1 0 0 0 ) ( rj_rm c 0 1 0 139 9 9 -1 0 24 0 ) } {  // mov r9,[rsp]; mov r9,[r9+24]
                ( rj_reglob c ) }
        } {}
    } {}
    // entry values; whatever took rsi goes last — rsi is the window
    // pointer — except with one parameter: it arrives in rdx, which another
    // entry value may be about to take, so its web goes first, into rsi too
    // (nothing else is read from the window then)
    : i ne ( vec_len [i] . c entw )
    : ~ i q 0
    ? fast {  // the parameters are placed: zero the live-in locals
        ~ < q ne {
            : i wv ( vec_at [i] . c entw q )
            ? & > ( vec_at [i] . c wuse wv ) 0 >= ( vec_at [i] . c wslot wv ) np { ( rj_entry1 c wv ) } {}
            = q + q 1
        }
        ^ v
    } {}
    ? == np 1 {
        ~ < q ne {
            : i wv ( vec_at [i] . c entw q )
            ? & > ( vec_at [i] . c wuse wv ) 0 == ( vec_at [i] . c wslot wv ) 0 { ( rj_entry1 c wv ) } {}
            = q + q 1
        }
        = q 0
    } {}
    ~ < q ne {
        : i wv ( vec_at [i] . c entw q )
        ? & & > ( vec_at [i] . c wuse wv ) 0 != ( vec_at [i] . c wloc wv ) 6 | != np 1 != ( vec_at [i] . c wslot wv ) 0 { ( rj_entry1 c wv ) } {}
        = q + q 1
    }
    = q 0
    ~ < q ne {
        : i wv ( vec_at [i] . c entw q )
        ? & & > ( vec_at [i] . c wuse wv ) 0 == ( vec_at [i] . c wloc wv ) 6 | != np 1 != ( vec_at [i] . c wslot wv ) 0 { ( rj_entry1 c wv ) } {}
        = q + q 1
    }
}

@ rj_stubs inout Rj c → v {
    : i trapfn ( rj_get c ( rjs_trapfn ) )
    ( vec_push [i] . c lab ( rj_here c ) )  // n: out of bounds → status 1
    ( rj_b c 191 ) ( rj_d c 1 ) ( rj_jmp c ( rj_stub_gate c ) )
    ( vec_push [i] . c lab ( rj_here c ) )  // n+1: divide by zero → status 4
    ( rj_b c 191 ) ( rj_d c 4 ) ( rj_jmp c ( rj_stub_gate c ) )
    ( vec_push [i] . c lab ( rj_here c ) )  // n+2: the longjmp gate
    ( rj_b c 72 ) ( rj_b c 131 ) ( rj_b c 228 ) ( rj_b c 240 )  // and rsp,-16
    ( rj_b c 72 ) ( rj_b c 184 ) ( rj_q c trapfn )  // movabs rax, trap entry
    ( rj_b c 255 ) ( rj_b c 208 )  // call rax (never returns)
    // n+3: the slab is full — this call runs on the interpreter (kind 20)
    // with the raw args pointer as its frame base; nothing was allocated
    // and no callee-saved register touched, so the entry pushes unwind
    ( vec_push [i] . c lab ( rj_here c ) )
    ? == 1 ( rj_get c ( rjs_fast ) ) {
        // register arguments → our frame's first words, a window as good as
        // any (behind the slab's end there is room for them: __jit_state_init)
        : i np ( rj_get c ( rjs_np ) )
        : ~ i k 0
        ~ < k np { ( rj_argout c k k ( rj_own32 c k ) ) = k + k 1 }
    } { ( rj_rm c 0 1 0 139 3 4 -1 0 ( rj_argsp c ) 0 ) }  // mov rbx,[rsp(+8)] — the args pointer
    ( rj_b c 72 ) ( rj_b c 199 ) ( rj_b c 71 ) ( rj_b c 32 ) ( rj_d c ( rj_get c ( rjs_fidx ) ) )  // mov qword[rdi+32], fidx
    ( rj_b c 72 ) ( rj_b c 199 ) ( rj_b c 71 ) ( rj_b c 40 ) ( rj_d c 0 )  // mov qword[rdi+40], 0
    ( rj_callout c 20 )
    ( rj_b c 72 ) ( rj_b c 139 ) ( rj_b c 3 )  // mov rax,[rbx] — result 0 for a direct caller
    ( rj_epilogue c )
    ( vec_push [i] . c lab ( rj_here c ) )  // n+4: signed-division overflow → status 10
    ( rj_b c 191 ) ( rj_d c 10 ) ( rj_jmp c ( rj_stub_gate c ) )
    ( vec_push [i] . c lab ( rj_here c ) )  // n+5: NaN to integer → status 12
    ( rj_b c 191 ) ( rj_d c 12 ) ( rj_jmp c ( rj_stub_gate c ) )
    ( vec_push [i] . c lab 28 )  // n+6: the memory entry
    ( vec_push [i] . c lab ? > ( rj_get c ( rjs_fastoff ) ) 0 ( rj_get c ( rjs_fastoff ) ) 28 )  // n+7: the fast entry
    ( rj_ci_stubs c )  // n+8: the tail of the calls through the table
    // one stub per direct call site, the target of its rel32 until the
    // callee is linked; [rsp] holds the site's return address. A site's
    // stub only spills its register arguments (a fast site) and names the
    // callee and the window; one shared tail per function either
    // tail-jumps into the callee's memory entry or runs the call on the
    // bridge and returns with result 0 in rax, exactly as the callee would.
    : i nimp ( rj_get c ( rjs_nimp ) )
    : i ncs ( vec_len [i] . c cs_off )
    : ( Vec i ) tojoin ( vec_new [i] )
    : ~ i k 0
    ~ < k ncs {
        ( rj_patch32 c ( vec_at [i] . c cs_off k ) ( rj_here c ) )
        : i ab ( vec_at [i] . c cs_ab k )
        ? == 1 ( vec_at [i] . c cs_kind k ) {  // register arguments → the caller's window
            : i snp & 255 ( vec_at [i] . c cs_np k )
            : ~ i j 0
            ~ < j snp { ( rj_argout c + ab j j != 0 & 1 >> ( vec_at [i] . c cs_np k ) + 8 j ) = j + j 1 }
            ( rj_lea c 1 6 3 -1 0 * ab 8 )  // lea rsi,[rbx+argbase*8]
        } {}
        ( rj_b c 72 ) ( rj_b c 199 ) ( rj_b c 71 ) ( rj_b c 40 ) ( rj_d c ab )  // mov qword[rdi+40], argbase
        ( rj_b c 184 ) ( rj_d c ( vec_at [i] . c cs_fx k ) )  // mov eax, fidx
        ( vec_push [i] tojoin ( rj_jmp_fwd c ) )
        = k + k 1
    }
    ? > ncs 0 {
        : i nj ( vec_len [i] tojoin )
        = k 0
        ~ < k nj { ( rj_land c ( vec_at [i] tojoin k ) ) = k + k 1 }
        ( rj_b c 72 ) ( rj_b c 137 ) ( rj_b c 71 ) ( rj_b c 32 )  // mov [rdi+32],rax — the callee, for the bridge
        ( rj_b c 73 ) ( rj_b c 184 ) ( rj_q c ( rj_get c ( rjs_spcell ) ) )  // movabs r8, anchor
        ( rj_b c 76 ) ( rj_b c 139 ) ( rj_b c 79 ) ( rj_b c 24 )  // mov r9,[rdi+24]
        ( rj_b c 76 ) ( rj_b c 139 ) ( rj_b c 87 ) ( rj_b c 16 )  // mov r10,[rdi+16]
        ( rj_rm c 0 1 0 139 0 8 0 3 - 16 * nimp 8 0 )  // mov rax,[r8+rax*8+16-8*nimp] — its memory entry
        ( rj_test_rr c 1 0 0 )
        : i jz ( rj_jcc_fwd c 4 )
        ( rj_b c 255 ) ( rj_b c 224 )  // jmp rax
        ( rj_land c jz )
        ( rj_b c 73 ) ( rj_b c 137 ) ( rj_b c 8 )  // mov [r8],rcx — the frame end, for the driver
        ( rj_callout c 16 )
        ( rj_rm c 0 1 0 139 0 7 -1 0 40 0 )  // mov rax,[rdi+40] — the argbase
        ( rj_rm c 0 1 0 139 0 3 0 3 0 0 )  // mov rax,[rbx+rax*8] — result 0
        ( rj_b c 195 )  // ret
    } {}
}

// multi-byte NOPs up to the next 16-byte boundary
@ rj_align16 inout Rj c → v { ( rj_align c 16 ) }

@ rj_align inout Rj c i to → v {
    : ~ i pad & - to & ( rj_here c ) - to 1 - to 1
    ~ > pad 0 {
        : i k ? > pad 8 8 pad
        ? == k 1 { ( rj_b c 144 ) } {}
        ? == k 2 { ( rj_b c 102 ) ( rj_b c 144 ) } {}
        ? == k 3 { ( rj_b c 15 ) ( rj_b c 31 ) ( rj_b c 0 ) } {}
        ? == k 4 { ( rj_b c 15 ) ( rj_b c 31 ) ( rj_b c 64 ) ( rj_b c 0 ) } {}
        ? == k 5 { ( rj_b c 15 ) ( rj_b c 31 ) ( rj_b c 68 ) ( rj_b c 0 ) ( rj_b c 0 ) } {}
        ? == k 6 { ( rj_b c 102 ) ( rj_b c 15 ) ( rj_b c 31 ) ( rj_b c 68 ) ( rj_b c 0 ) ( rj_b c 0 ) } {}
        ? == k 7 { ( rj_b c 15 ) ( rj_b c 31 ) ( rj_b c 128 ) ( rj_d c 0 ) } {}
        ? == k 8 { ( rj_b c 15 ) ( rj_b c 31 ) ( rj_b c 132 ) ( rj_b c 0 ) ( rj_d c 0 ) } {}
        = pad - pad k
    }
}

// ── lowering: vectors ───────────────────────────────────────────
// a vector operand as vec.nu names places
@ rj_vplace inout Rj c i loc i s → i {
    ? ( rj_isx loc ) { ^ - loc 16 } {}
    ? == loc ( rjl_mem ) { ^ ( vx_frame ( rj_home c s ) ) } {}
    : i k - ( rj_slot c s ) ( rj_get c ( rjs_nl ) )
    ^ ( vx_lit . c vx ( vec_at [i] . c kv k ) ( vec_at [i] . c kv + k 1 ) )
}

@ rj_vuse inout Rj c i o → i { ^ ( rj_vplace c ( rj_uloc c o ) ( rj_us c o ) ) }

// what the encoder has made joins the function's code, its literals the
// function's pool
@ rj_vflush inout Rj c → v {
    : i base ( rj_here c )
    ( vec_extend [u] . c buf . . c vx o )
    : ~ i k 0
    ~ < k ( vec_len [i] . . c vx at ) {
        : i which ( vec_at [i] . . c vx which k )
        : i e * 2 & which 4294967295
        : i lo ( vec_at [i] . . c vx lit e )
        : i hi ( vec_at [i] . . c vx lit + e 1 )
        : i nl ( vec_len [i] . c litv )
        : ~ i hit 0
        ~ & < + hit 1 nl ! & == lo ( vec_at [i] . c litv hit ) == hi ( vec_at [i] . c litv + hit 1 ) { = hit + hit 1 }
        ? >= + hit 1 nl { = hit nl ( vec_push [i] . c litv lo ) ( vec_push [i] . c litv hi ) } {}
        ( vec_push [i] . c lsite + base ( vec_at [i] . . c vx at k ) )
        ( vec_push [i] . c lidx | hit << >> which 32 32 )
        = k + k 1
    }
    ( vx_clear . c vx )
}

// the xmm a vector result is made in, and the store behind it
@ rj_vdst inout Rj c i od → i { : i l ( rj_dloc c od ) ^ ? ( rj_isx l ) - l 16 14 }

@ rj_vfin inout Rj c i od i x → v {
    ( rj_vflush c )
    ? ! ( rj_isx ( rj_dloc c od ) ) { ( rj_stfx c ( rj_ds c od ) x ) } {}
}

// a scalar operand in a GPR (rax when it has none), an f32 or f64 in an xmm
@ rj_vgpr inout Rj c i o → i {
    : i l ( rj_uloc c o )
    ? ( rj_isg l ) { ^ l } {}
    ( rj_ldg c 0 l ( rj_us c o ) 0 )
    ^ 0
}

@ rj_vfloat inout Rj c i o → i {
    : i l ( rj_uloc c o )
    ? ( rj_isx l ) { ^ - l 16 } {}
    ( rj_ldx c 1 l ( rj_us c o ) )
    ^ 1
}

// a scalar result
@ rj_e_vscalar inout Rj c i r i sub → v {
    : i od ( rj_dd c r 0 )
    ? ! ( rj_dlive c od ) { ^ v } {}
    : i dl ( rj_dloc c od )
    : i a ( rj_vuse c ( rj_u c r 0 ) )
    : i lane ( rj_rw c r 3 )
    ? & | == sub 31 == sub 33 ( rj_isx dl ) { ( vx_extractf . c vx sub - dl 16 a lane ) ( rj_vflush c ) ^ v } {}
    : i g ? ( rj_isg dl ) dl 0
    : b canon ( rj_dcanon c od )
    ? <= sub 34 { ( vx_extract . c vx sub g a lane canon ) } { ( vx_test . c vx sub g a ) }
    ( rj_vflush c )
    ? != g dl { ( rj_stg c dl ( rj_ds c od ) g ) } {}
}

@ rj_e_vmem inout Rj c i r i sub → v {
    : b store | == sub 11 & >= sub 88 <= sub 91
    : i oa ( rj_u c r 0 )
    ( rj_addr c ( rj_uloc c oa ) ( rj_us c oa ) 0 0 0 ( rj_uzx c oa ) -1 0 )
    : i m ( vx_linear ( rj_get c ( rjs_aidx ) ) ( rj_voffset c r ) )
    : i lane & 255 ( rj_rw c r 4 )
    ? store {
        : i p ( rj_vuse c ( rj_u c r 1 ) )
        ( vx_st . c vx sub m p lane )
        ( rj_vflush c )
        ^ v
    } {}
    : i od ( rj_dd c r 0 )
    : i p ? & >= sub 84 <= sub 87 ( rj_vuse c ( rj_u c r 1 ) ) 0
    : i x ( rj_vdst c od )
    ( vx_ld . c vx sub x m p lane )
    ( rj_vfin c od x )
}

@ rj_e_vglobal inout Rj c i r b set → v {
    : i o ? set ( rj_u c r 0 ) ( rj_dd c r 0 )
    : i l ? set ( rj_uloc c o ) ( rj_dloc c o )
    : i s ? set ( rj_us c o ) ( rj_ds c o )
    : i x ? ( rj_isx l ) - l 16 14
    ? & set ! ( rj_isx l ) { ( rj_ldx c x l s ) } {}
    : i gb ( rj_globase c 0 )
    : i lo ( rj_gdisp c ( rj_rw c r ? set 1 2 ) )
    : i hi ( rj_gdisp c ( rj_rw c r 3 ) )
    // movsd and movhpd, the halves apart
    ( rj_rm c 242 0 1 ? set 17 16 x gb -1 0 lo 0 )
    ( rj_rm c 102 0 1 ? set 23 22 x gb -1 0 hi 0 )
    ? & ! set ! ( rj_isx l ) { ( rj_stfx c s x ) } {}
}

@ rj_e_vec inout Rj c i r → v {
    : i op ( rj_rw c r 0 )
    ? == op 1024 {
        : i o ( rj_u c r 0 )
        : i od ( rj_dd c r 0 )
        ? ( rj_dlive c od ) {
            // (memory to memory through xmm0: rj_move would go through rax)
            ? | ( rj_isx ( rj_uloc c o ) ) ( rj_isx ( rj_dloc c od ) ) { ( rj_move c ( rj_dloc c od ) ( rj_ds c od ) ( rj_uloc c o ) ( rj_us c o ) ) } {
                ( rj_ldx c 0 ( rj_uloc c o ) ( rj_us c o ) ) ( rj_stfx c ( rj_ds c od ) 0 ) }
        } {}
        ^ v
    } {}
    ? == op 1025 {  // VSEL: the other value over it when the condition is not 0
        : i od ( rj_dd c r 0 )
        ? ! ( rj_dlive c od ) { ^ v } {}
        : i oy ( rj_u c r 0 )
        : i on ( rj_u c r 1 )
        : i oc ( rj_u c r 2 )
        ( rj_ldx c 0 ( rj_uloc c on ) ( rj_us c on ) )
        ( rj_testop c 0 ( rj_uloc c oc ) ( rj_us c oc ) )
        : i over ( rj_jcc_fwd c 4 )
        ( rj_ldx c 0 ( rj_uloc c oy ) ( rj_us c oy ) )
        ( rj_land c over )
        ( rj_stx c ( rj_dloc c od ) ( rj_ds c od ) 0 )
        ^ v
    } {}
    ? == op 1026 { ( rj_e_vglobal c r F ) ^ v } {}
    ? == op 1027 { ( rj_e_vglobal c r T ) ^ v } {}
    : i sub - op 512
    ? | <= sub 11 & >= sub 84 <= sub 93 { ( rj_e_vmem c r sub ) ^ v } {}
    : i sh ( simd_shape sub )
    ? != 0 & sh 64 { ( rj_e_vscalar c r sub ) ^ v } {}
    : i od ( rj_dd c r 0 )
    ? ! ( rj_dlive c od ) { ^ v } {}
    : i x ( rj_vdst c od )
    ? == sub 12 {
        : i p ( vx_lit . c vx ( rj_rw c r 2 ) ( rj_rw c r 3 ) )
        ( vx_load . c vx x p ) ( rj_vfin c od x ) ^ v
    } {}
    : i oa ( rj_u c r 0 )
    ? & >= sub 15 <= sub 20 {
        : i s0 ? >= sub 19 ( rj_vfloat c oa ) ( rj_vgpr c oa )
        ( vx_splat . c vx sub x s0 s0 ) ( rj_vfin c od x ) ^ v
    } {}
    ? & >= sub 23 <= sub 34 {
        : i ob ( rj_u c r 1 )
        : i s0 ? | == sub 32 == sub 34 ( rj_vfloat c ob ) ( rj_vgpr c ob )
        : i a ( rj_vuse c oa )
        ( vx_replace . c vx sub x a s0 s0 ( rj_rw c r 4 ) ) ( rj_vfin c od x ) ^ v
    } {}
    ? == 134 sh {  // the shifts
        : i ob ( rj_u c r 1 )
        : b fixed ( rj_ukonst c r 1 )
        : i kc ? fixed & 63 ( rj_kval c ( rj_us c ob ) ) -1
        : i g ? fixed 0 ( rj_vgpr c ob )
        : i a ( rj_vuse c oa )
        ( vx_shift . c vx sub x a g kc ) ( rj_vfin c od x ) ^ v
    } {}
    : i a ( rj_vuse c oa )
    : i b0 ? != 0 & sh 8 ( rj_vuse c ( rj_u c r 1 ) ) 0
    : i d ? != 0 & sh 32 ( rj_vuse c ( rj_u c r 2 ) ) 0
    ? == sub 13 { ( vx_shuffle . c vx x a b0 ( rj_rw c r 4 ) ( rj_rw c r 5 ) ) } {
        ? ! ( vx_op . c vx sub x a b0 d ) { ( rj_fail c 11 ) } {}
    }
    ( rj_vfin c od x )
}

// ── the record walk ─────────────────────────────────────────────
@ rj_e_rec inout Rj c i r → v {
    : i op ( rj_rw c r 0 )
    ? == r ( rj_get c ( rjs_dr ) ) { ( rj_e_withload c r ) ^ v } {}
    ? != op 46 { ( rj_set c ( rjs_fsel ) 0 ) ( rj_set c ( rjs_fweb ) -1 ) } {}  // flags feed only the fused SELs
    ? & != op 48 != op 54 { ( rj_set c ( rjs_pcc ) -1 ) } {}
    ( rj_set c ( rjs_adisp ) 0 )
    ( rj_set c ( rjs_aidx ) 0 )  // rax, unless this record's rj_addr hands the base's own register over
    : i fk ( rj_cfuse c r )
    ? > fk 0 { ( rj_e_cfuse c r fk ) ^ v } {}
    ? > ( rj_andz c r ) 0 { ^ v } {}  // the eqz right behind tests x itself
    ? | == op 0 == op 9 { ( rj_e_bin c r 0 ? == op 0 1 0 ) ^ v } {}
    ? | == op 1 == op 181 { ( rj_e_mul c r ? == op 1 1 0 ) ^ v } {}
    ? | == op 2 == op 11 { ( rj_e_bin c r 4 ? == op 2 1 0 ) ^ v } {}
    ? | == op 4 == op 180 { ( rj_e_bin c r 6 ? == op 4 1 0 ) ^ v } {}
    ? | == op 5 == op 185 { ( rj_e_bin c r 5 ? == op 5 1 0 ) ^ v } {}
    ? | == op 7 == op 184 { ( rj_e_bin c r 1 ? == op 7 1 0 ) ^ v } {}
    ? | == op 3 == op 12 { ( rj_e_shift c r 5 ? == op 3 1 0 ) ^ v } {}
    ? | == op 6 == op 179 { ( rj_e_shift c r 7 ? == op 6 1 0 ) ^ v } {}
    ? | == op 8 == op 10 { ( rj_e_shift c r 4 ? == op 8 1 0 ) ^ v } {}
    ? | == op 109 == op 100 { ( rj_e_shift c r 0 ? == op 109 1 0 ) ^ v } {}
    ? | == op 110 == op 101 { ( rj_e_shift c r 1 ? == op 110 1 0 ) ^ v } {}
    ? ( rj_isfused op ) { ( rj_e_fused c r ) ^ v } {}
    ? & >= op 56 <= op 75 { ( rj_e_cmp c r ) ^ v } {}
    ? | == op 43 == op 44 { ( rj_e_eqz c r ? == op 44 1 0 ) ^ v } {}
    ? == op 46 { ( rj_e_sel c r ) ^ v } {}
    ? | | | == op 36 == op 37 & >= op 157 <= op 161 == op 175 { ( rj_e_ext c r ) ^ v } {}
    ? | == op 47 & >= op 153 <= op 156 { ( rj_e_mov c r ) ^ v } {}
    ? == op 51 { ( rj_e_const c r ) ^ v } {}
    ? == op 52 { ( rj_e_gget c r ) ^ v } {}
    ? == op 53 { ( rj_e_gset c r ) ^ v } {}
    : i mk ( rj_memkind op )
    ? >= mk 0 { ? == 0 & mk 1 { ( rj_e_load c r ) } { ( rj_e_store c r ) } ^ v } {}
    ? & >= op 205 <= op 208 { ( rj_e_loadshl c r ) ^ v } {}
    ? | == op 211 == op 212 { ( rj_e_loadop c r ) ^ v } {}
    ? == op 49 {
        ( rj_e_edge c ( vec_at [i] . c soff ( vec_at [i] . c rblk r ) ) )
        ( rj_goto c r ( rj_tgtrec ( rj_rw c r 1 ) ) ) ^ v
    } {}
    ? | == op 54 == op 48 {
        : i o ( rj_u c r 0 )
        : ~ i zc ( rj_get c ( rjs_pcc ) )  // the record before already set the flags (rj_cfuse)
        ( rj_set c ( rjs_pcc ) -1 )
        ? < zc 0 {
            ( rj_testop c ? | == op 54 == 0 ( rj_rw c r 3 ) 0 1 ( rj_uloc c o ) ( rj_us c o ) )  // i32 conditions; an IFZ fused from i64.eqz says so in C
            = zc 4
        } {}
        ( rj_br c r ? == op 54 ^^ zc 1 zc )  // BRIF: not zero
        ^ v
    } {}
    ? == op 45 { ( rj_e_brifc c r ) ^ v } {}
    ? | == op 38 == op 177 { ( rj_e_addbr c r ) ^ v } {}
    ? == op 167 { ( rj_e_brm c r ) ^ v } {}
    ? == op 168 {
        ( rj_testop c 0 ( rj_uloc c ( rj_u c r 0 ) ) ( rj_us c ( rj_u c r 0 ) ) )  // an i32 condition
        ( rj_br c r 5 ) ^ v
    } {}
    ? == op 169 { ( rj_e_brtbl c r ) ^ v } {}
    ? == op 55 { ( rj_e_ret c r ) ^ v } {}
    ? == op 172 { ( rj_b c 191 ) ( rj_d c 3 ) ( rj_jmp c ( rj_stub_gate c ) ) ^ v } {}  // unreachable → status 3
    ? | == op 50 == op 210 { ( rj_e_call c r ) ^ v } {}
    ? | & >= op 96 <= op 99 & >= op 105 <= op 108 { ( rj_e_div c r ) ^ v } {}
    ? == op 186 { ( rj_e_mulhu c r ) ^ v } {}
    ? >= op 512 { ( rj_e_vec c r ) ^ v } {}
    ? == op ( mid_mulw ) { ( rj_e_mulw c r ) ^ v } {}
    ? == op ( mid_fwd ) { ( rj_e_fwd c r ) ^ v } {}
    ? == op ( mid_adc ) { ( rj_e_adc c r ) ^ v } {}
    ? | == op ( mid_swap32 ) == op ( mid_swap64 ) { ( rj_e_swap c r ) ^ v } {}
    ? == op ( mid_nop ) { ^ v } {}
    ? == op 93 { ( rj_e_clz c r ) ^ v } {}
    ? ( rj_isfbin op ) { ( rj_e_fbin c r ) ^ v } {}
    ? ( rj_isfcmp op ) { ( rj_e_fcmp c r ) ^ v } {}
    ? & ( rj_isfconv op ) | | & >= op 143 <= op 145 & >= op 147 <= op 150 == op 152 { ( rj_e_fconv c r ) ^ v } {}
    ? | == op 131 == op 117 { ( rj_e_fsqrt c r ) ^ v } {}
    ? | == op 125 == op 126 { ( rj_e_fsign c r ) ^ v } {}
    ? & >= op 127 <= op 130 { ( rj_e_fround c r ) ^ v } {}
    ? & >= op 194 <= op 201 { ( rj_e_ffused c r ) ^ v } {}
    ? | | | | == op 94 == op 95 == op 102 == op 103 == op 104 { ( rj_e_bits c r ) ^ v } {}
    ? == op 166 { ( rj_e_isnull c r ) ^ v } {}
    ? | == op 111 == op 112 { ( rj_e_f32sign c r ) ^ v } {}
    ? & >= op 113 <= op 116 { ( rj_e_f32round c r ) ^ v } {}
    ? ( rj_isfminmax op ) { ( rj_e_fminmax c r ) ^ v } {}
    ? & >= op 135 <= op 142 { ( rj_e_trunc c r ) ^ v } {}
    ? | == op 146 == op 151 { ( rj_e_cvtu64 c r ) ^ v } {}
    ? == op 162 { ( rj_e_memsize c r ) ^ v } {}
    ? == op 163 { ( rj_e_memgrow c r ) ^ v } {}
    ? == op 170 { ( rj_e_callind c r ) ^ v } {}
    ? == op 171 { ( rj_e_fcb c r ) ^ v } {}
    ( rj_fail c 9 )
}

// Behind the prologue: the entry values whose writes keep their homes
// valid are stored (a value the prologue put in its home is there already).
// From here on a web has no place of its own.
@ rj_e_entry inout Rj c → v {
    : i ne ( vec_len [i] . c entw )
    : ~ i q 0
    ~ < q ne {
        : i w ( vec_at [i] . c entw q )
        : i l ( vec_at [i] . c wloc w )
        ? & & > ( vec_at [i] . c wuse w ) 0 != l ( rjl_mem ) == 1 ( vec_at [i] . c wstore w ) { ( rj_move c ( rjl_mem ) ( vec_at [i] . c wslot w ) l -1 ) } {}
        ( vec_put [i] . c wloc w ( rjl_mem ) )
        = q + q 1
    }
}

@ rj_emit inout Rj c → v {
    : i n ( rj_get c ( rjs_n ) )
    ( rj_set c ( rjs_fweb ) -1 ) ( rj_set c ( rjs_fsel ) 0 ) ( rj_set c ( rjs_raxs ) -1 )
    ( rj_set c ( rjs_cfpos ) -1 )
    ( rj_prologue c )
    ( rj_e_entry c )
    : ~ i r 0
    ~ < r n {
        : i tg ( vec_at [i] . c tgt r )
        ? == tg 2 { ( rj_e_copyloop c r ) ( rj_align c 32 ) } {}  // a loop head: its speed must not depend on where code ended
        ( vec_push [i] . c lab ( rj_here c ) )
        ? != tg 0 { ( rj_set c ( rjs_fsel ) 0 ) ( rj_set c ( rjs_fweb ) -1 ) ( rj_set c ( rjs_raxs ) -1 ) } {}
        : i at0 ( rj_here c )
        ( rj_e_front c r )
        ( rj_carrykept c at0 )
        ( rj_e_rec c r )
        : i at1 ( rj_here c )
        ( rj_e_after c r )
        ( rj_carrykept c at1 )
        = r + r 1
    }
    ( rj_e_far c )
    ( rj_stubs c )
    ( rj_osr c )
    // the literal pool, 8-aligned, after everything that executes
    : i nlit ( vec_len [i] . c litv )
    ? > nlit 0 {
        ~ != 0 & ( rj_here c ) 7 { ( rj_b c 204 ) }  // int3 padding
        : i pool ( rj_here c )
        : ~ i q 0
        ~ < q nlit { ( rj_q c ( vec_at [i] . c litv q ) ) = q + q 1 }
        : i nsite ( vec_len [i] . c lsite )
        = q 0
        ~ < q nsite {
            : i which ( vec_at [i] . c lidx q )  // its number, and the bytes between the field and the next instruction
            ( rj_patch32 c ( vec_at [i] . c lsite q ) - + pool * 8 & which 4294967295 >> which 32 )
            = q + q 1
        }
    } {}
    // rel32s, now that every label is known
    : i np ( vec_len [i] . c pat_at )
    : ~ i k 0
    ~ < k np {
        ( rj_patch32 c ( vec_at [i] . c pat_at k ) ( vec_at [i] . c lab ( vec_at [i] . c pat_rec k ) ) )
        = k + k 1
    }
    : i nr ( vec_len [i] . c ptr_off )
    = k 0
    ~ < k nr {
        ( vec_push [i] . c pta_off ( vec_at [i] . c ptr_off k ) )
        ( vec_push [i] . c pta_stub ( vec_at [i] . c lab ( vec_at [i] . c ptr_rec k ) ) )
        = k + k 1
    }
}

// ── entry ───────────────────────────────────────────────────────
@ rj_new → Rj {
    ^ @ Rj {
        ( vec_new [u] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] )
        ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] )
        ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] )
        ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] )
        ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] )
        ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] )
        ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] )
        ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] )
        ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] )
        ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] )
        ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] )
        ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] )
        ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] )
        ( vec_new [i] ) ( vec_new [i] ) ( vx_new 0 1 14 15 )
    }
}

// The context for a function, in one that may have served another: some
// ninety vectors that have grown to their size once.
@ rj_start inout Rj c ( Vec i ) code ( Vec i ) aux ( Vec i ) kv ( Vec i ) ltype i n i nl i ns i np i nr i sb → v {
    ( vec_clear [u] . c buf ) ( vec_clear [i] . c st ) ( vec_clear [i] . c code ) ( vec_clear [i] . c aux )
    ( vec_clear [i] . c kv ) ( vec_clear [i] . c ltype ) ( vec_clear [i] . c rsig ) ( vec_clear [i] . c uoff )
    ( vec_clear [i] . c uslot ) ( vec_clear [i] . c uweb ) ( vec_clear [i] . c doff ) ( vec_clear [i] . c dslot )
    ( vec_clear [i] . c dweb ) ( vec_clear [i] . c bfirst ) ( vec_clear [i] . c blast ) ( vec_clear [i] . c btgt )
    ( vec_clear [i] . c bmd ) ( vec_clear [i] . c bms ) ( vec_clear [i] . c bmn ) ( vec_clear [i] . c soff )
    ( vec_clear [i] . c ssucc ) ( vec_clear [i] . c rblk ) ( vec_clear [i] . c eblk ) ( vec_clear [i] . c lin )
    ( vec_clear [i] . c lout ) ( vec_clear [i] . c emoff ) ( vec_clear [i] . c emu ) ( vec_clear [i] . c emd )
    ( vec_clear [i] . c uf ) ( vec_clear [i] . c nslot ) ( vec_clear [i] . c entw ) ( vec_clear [i] . c wslot )
    ( vec_clear [i] . c wcls ) ( vec_clear [i] . c wwt ) ( vec_clear [i] . c wuse ) ( vec_clear [i] . c wloc )
    ( vec_clear [i] . c whint ) ( vec_clear [i] . c wsens ) ( vec_clear [i] . c cxb ) ( vec_clear [i] . c wzx )
    ( vec_clear [i] . c ctxd ) ( vec_clear [i] . c ctxe )
    ( vec_clear [i] . c cs_off ) ( vec_clear [i] . c cs_fx ) ( vec_clear [i] . c cs_ab ) ( vec_clear [i] . c cs_nr )
    ( vec_clear [i] . c cs_kind ) ( vec_clear [i] . c cs_np ) ( vec_clear [i] . c ci_j ) ( vec_clear [i] . c ci_b )
    ( vec_clear [i] . c ci_r ) ( vec_clear [i] . c depth ) ( vec_clear [i] . c callr ) ( vec_clear [i] . c tgt )
    ( vec_clear [i] . c lab ) ( vec_clear [i] . c pat_at ) ( vec_clear [i] . c pat_rec ) ( vec_clear [i] . c pta_off )
    ( vec_clear [i] . c pta_stub ) ( vec_clear [i] . c ptr_off ) ( vec_clear [i] . c ptr_rec ) ( vec_clear [i] . c litv )
    ( vec_clear [i] . c lsite ) ( vec_clear [i] . c lidx ) ( vec_clear [i] . c uover ) ( vec_clear [i] . c wflag )
    ( vec_clear [i] . c rpi32 ) ( vec_clear [i] . c lhead ) ( vec_clear [i] . c lend ) ( vec_clear [i] . c inoff )
    ( vec_clear [i] . c inweb ) ( vec_clear [i] . c wback ) ( vec_clear [i] . c dover ) ( vec_clear [i] . c wstore )
    ( vec_clear [i] . c opo ) ( vec_clear [i] . c opk ) ( vec_clear [i] . c opx ) ( vec_clear [i] . c opy )
    ( vec_clear [i] . c opw ) ( vec_clear [i] . c fo ) ( vec_clear [i] . c fdl ) ( vec_clear [i] . c fds )
    ( vec_clear [i] . c fsl ) ( vec_clear [i] . c fss ) ( vec_clear [i] . c fw ) ( vec_clear [i] . c fearly )
    ( vec_clear [i] . c eq ) ( vec_clear [i] . c eat ) ( vec_clear [i] . c wbase ) ( vec_clear [i] . c pred ) ( vec_clear [i] . c rvec )
    ( vec_clear [i] . c osw ) ( vec_clear [i] . c osl )
    ( vx_clear . c vx )
    ( vec_extend [i] . c code code ) ( vec_extend [i] . c aux aux ) ( vec_extend [i] . c kv kv ) ( vec_extend [i] . c ltype ltype )
    : ~ i k 0
    ~ < k ( rjs_nst ) { ( vec_push [i] . c st 0 ) = k + k 1 }
    ( rj_set c ( rjs_n ) n ) ( rj_set c ( rjs_nl ) nl ) ( rj_set c ( rjs_ns ) ns )
    ( rj_set c ( rjs_np ) np ) ( rj_set c ( rjs_nr ) nr ) ( rj_set c ( rjs_sb ) sb )
    ( rj_set c ( rjs_fweb ) -1 ) ( rj_set c ( rjs_pcc ) -1 ) ( rj_set c ( rjs_osr ) -1 )
    ( rj_set c ( rjs_dr ) -1 )
}

// NURL_NWASM_MID: the passes of mid.nu left out, as a mask
: ~ i g_rjmid 0

@ rj_set_mid i m → v { = g_rjmid m }

// every record's uses and defs, by slot
@ rj_decodes inout Rj c → v {
    : i n ( rj_get c ( rjs_n ) )
    : ~ i r 0
    ~ < r n {
        ( vec_push [i] . c uoff ( vec_len [i] . c uslot ) ) ( vec_push [i] . c doff ( vec_len [i] . c dslot ) )
        ( rj_decode c r )
        = r + r 1
    }
    ( vec_push [i] . c uoff ( vec_len [i] . c uslot ) ) ( vec_push [i] . c doff ( vec_len [i] . c dslot ) )
}

@ rj_redecode inout Rj c → v {
    ( vec_clear [i] . c uoff ) ( vec_clear [i] . c doff )
    ( vec_clear [i] . c uslot ) ( vec_clear [i] . c uweb ) ( vec_clear [i] . c dslot ) ( vec_clear [i] . c dweb )
    ( rj_decodes c )
}

// the passes that look at wide products, in a function that has one
@ rj_mid inout Rj c b wide → v {
    ? | ! wide == 3 & g_rjmid 3 { ^ v } {}
    ? == 0 & g_rjmid 1 { ( mid_wide c ) ( rj_redecode c ) } {}
    ? == 0 & g_rjmid 2 {
        ( rj_set c ( rjs_ns ) + ( rj_get c ( rjs_ns ) ) ( mid_extra ) )
        ( mid_forward c ) ( rj_redecode c )
    } {}
}

// Compile the context's records. rsig: per record, a call's callee
// nparams*65536 + nresults (-1 for every other record). True when `buf` holds the
// function — record and stub labels in `lab`, absolute jump-table entries in
// pta_off/pta_stub (page-relative) — false to leave it to the template tier
// (`rjs_fail` says why).
@ rj_compile inout Rj c inout Ra a ( Vec i ) rsig i nimp i spcell i trapfn i cofn i coenv i fidx i sigoff i tbloff → b {
    ( rj_set c ( rjs_sigoff ) sigoff ) ( rj_set c ( rjs_tbloff ) tbloff )
    ( rj_set c ( rjs_nimp ) nimp ) ( rj_set c ( rjs_spcell ) spcell ) ( rj_set c ( rjs_trapfn ) trapfn )
    ( rj_set c ( rjs_cofn ) cofn ) ( rj_set c ( rjs_coenv ) coenv ) ( rj_set c ( rjs_fidx ) fidx )
    : i n ( rj_get c ( rjs_n ) )
    ? == n 0 { ( rj_fail c 1 ) ^ F } {}
    : ~ i forbid 0
    : ~ b wide F
    : ~ b carry F
    : ( Vec i ) ors ( vec_new [i] )  // the ors a byte moved up and one moved down come close before
    : ~ i up -99
    : ~ i down -99
    ? != 0 | ( rj_get c ( rjs_pv ) ) ( rj_get c ( rjs_rv ) ) { ( rj_set c ( rjs_vb ) + ( rj_get c ( rjs_ns ) ) ( mid_extra ) ) } {}
    : ~ i r 0
    ~ < r n {
        : i op ( rj_rw c r 0 )
        ? ! ( rj_op_ok op ) { ( rj_fail c + 1000 op ) ^ F } {}
        // every constant memory offset must fit a disp32 together with the width
        ? | | >= ( rj_memkind op ) 0 & >= op 205 <= op 208 | == op 211 == op 212 {
            : i moff ( rj_rw c r 3 )
            ? | < moff 0 > moff 2147483639 { ( rj_fail c 10 ) ^ F } {}
        } {}
        ? | >= op 512 & < r ( vec_len [i] rsig ) ( rj_sig_vec ( vec_at [i] rsig r ) ) {
            // slot ids for vectors, and two xmms (14, 15) for operands in memory
            ( rj_set c ( rjs_vb ) + ( rj_get c ( rjs_ns ) ) ( mid_extra ) )
            = forbid | forbid 3221225472
            : i voff ( rj_voffset c r )
            ? | < voff 0 > voff 2147483631 { ( rj_fail c 10 ) ^ F } {}
        } {}
        ? & == 0 ( rj_get c ( rjs_gnear ) ) | | == op 52 == op 53 >= op 1026 { = forbid | forbid 512 ( rj_set c ( rjs_glob ) 1 ) } {}  // r9 is the globals base
        ? == op 186 { = wide T } {}
        ? | == op 69 == op 71 { = carry T } {}  // i64.lt_u, i64.gt_u
        ? | == op 7 == op 184 { ? & < - r up 64 < - r down 64 { ( vec_push [i] ors r ) } {} } {}
        ? | | | == op 8 == op 10 | == op 3 == op 12 | == op 17 ( rj_isrot op ) {
            : i ks ( rj_rw c r 3 )
            ? ( rj_isconst c ks ) {
                ? == 0 & ( rj_kval c ks ) 7 {
                    ? | | == op 3 == op 12 | == op 17 ( rj_isrot op ) { = down r } {}
                    ? | | == op 8 == op 10 ( rj_isrot op ) { = up r } {}
                } {}
            } {}
        } {}
        ( vec_push [i] . c rsig ? < r ( vec_len [i] rsig ) ( vec_at [i] rsig r ) -1 )
        = r + r 1
    }
    ( rj_set c ( rjs_forbid ) forbid )
    ( rj_set c ( rjs_fast ) ? & & <= ( rj_get c ( rjs_np ) ) 5 <= ( rj_get c ( rjs_nr ) ) 1 == 0 | ( rj_get c ( rjs_pv ) ) ( rj_get c ( rjs_rv ) ) 1 0 )
    ( rj_decodes c )
    ? ( rj_failed c ) { ^ F } {}
    ( rj_blocks c )
    ? ( rj_failed c ) { ^ F } {}
    ( rj_mid c wide )
    ( rj_live c )
    ? & carry == 0 & g_rjmid 4 { ? ( mid_carry c ) { ( rj_redecode c ) } {} } {}
    ? == 0 & g_rjmid 32 { ? ( mid_base c ) { ( rj_redecode c ) } {} } {}
    ? & > ( vec_len [i] ors ) 0 == 0 & g_rjmid 16 {
        ? ( mid_swap c ors ) {  // what it dropped may have been the last to read a slot
            ( rj_redecode c )
            ( vec_clear [i] . c lin ) ( vec_clear [i] . c lout )
            ( rj_live c )
        } {}
    } {}
    ( rj_webs c )
    ? ( rj_failed c ) { ^ F } {}
    ( rj_canon c )
    ( rj_depths c )
    ( rj_globmode c )
    ( rj_facts c )
    ( rj_sens c )
    ( rj_zx c )
    ? == 0 & g_rjmid 8 { ( pr_run c ) } {}
    ( ra_run c a )
    ? >= ( rj_get c ( rjs_osr ) ) 0 { ( ra_osr c a ) } {}
    ? == fidx g_rjtrace { ( ra_trace c ) } {}
    ( rj_emit c )
    ^ ! ( rj_failed c )
}

// ── lowering: floats (scalar SSE2) ──────────────────────────────
// An f32 web keeps its value in the low 32 bits of an xmm register with
// bits 32..127 zero — the same zero-extended pattern a slot holds — so a
// 64-bit move between xmm, GPR and memory never needs to know the width.
// pf: 242 = the sd forms, 243 = ss.

// x op= operand (opc: 88 add, 89 mul, 92 sub, 94 div, 81 sqrt)
@ rj_fsrc inout Rj c i pf i opc i x i loc i s → v {
    ? ( rj_isx loc ) { ( rj_rr c pf 0 1 opc x - loc 16 0 ) ^ v } {}
    ? == loc ( rjl_mem ) { ( rj_rm c pf 0 1 opc x 3 -1 0 ( rj_home c s ) 0 ) ^ v } {}
    ? == loc ( rjl_imm ) { ( rj_ripop c pf 0 1 opc x ( rj_kval c s ) ) ^ v } {}
    ( rj_movq_xg c 1 loc ) ( rj_rr c pf 0 1 opc x 1 0 )  // a GPR holding the bits: through xmm1
}

@ rj_fopc i op → i {  // record → the SSE opcode byte
    : i q ? <= op 42 - op 39 - op 118
    ? <= op 42 { ? == q 0 { ^ 89 } {} ? == q 1 { ^ 88 } {} ? == q 2 { ^ 92 } {} ^ 94 } {}  // f64: mul add sub div
    ? == q 0 { ^ 88 } {}  // f32: add sub mul div
    ? == q 1 { ^ 92 } {}
    ? == q 2 { ^ 89 } {}
    ^ 94
}

// ── AVX (VEX) scalar forms, on an x86-64-v3 CPU ─────────────────
// vop x, v1, src: three operands, so a result in a register of its own
// needs no movaps copy first, and none carries a dependency on the
// destination's old value. pp: 2 = the ss forms (F3), 3 = sd (F2).
// Only the 128-bit forms run — they clear bits 128..255, so mixing them
// with the SSE forms costs no transition.
@ rj_vex inout Rj c i pp i dst i v1 i bb i xx → v {  // the prefix; bb / xx: rm's base / index register (-1 none)
    : i r ^^ & >> dst 3 1 1
    : i b ? < bb 0 1 ^^ & >> bb 3 1 1
    : i xb ? < xx 0 1 ^^ & >> xx 3 1 1
    : i vv << ^^ & v1 15 15 3
    ? & == b 1 == xb 1 {
        ( rj_b c 197 ) ( rj_b c | | << r 7 vv pp )  // C5 R̄ vvvv L=0 pp (map 0F)
    } {
        ( rj_b c 196 ) ( rj_b c | | | << r 7 << xb 6 << b 5 1 )  // C4 R̄ X̄ B̄ map 0F
        ( rj_b c | vv pp )  // W=0 vvvv L=0 pp
    }
}

// vop x, v1, operand (the float operand of rj_fsrc's kinds)
@ rj_vfsrc inout Rj c i pp i opc i x i v1 i loc i s → v {
    ? ( rj_isx loc ) {
        : i rm - loc 16
        ( rj_vex c pp x v1 rm -1 ) ( rj_b c opc ) ( rj_modrr c x rm ) ^ v
    } {}
    ? == loc ( rjl_mem ) {
        ( rj_vex c pp x v1 3 -1 ) ( rj_b c opc ) ( rj_modmem c x 3 -1 0 ( rj_home c s ) ) ^ v
    } {}
    ? == loc ( rjl_imm ) {
        ( rj_vex c pp x v1 -1 -1 ) ( rj_b c opc ) ( rj_b c | << & x 7 3 5 )  // [rip+k]
        : i kq ( rj_kval c s )
        : ~ i k 0
        : i nl ( vec_len [i] . c litv )
        : ~ i hit -1
        ~ < k nl { ? == ( vec_at [i] . c litv k ) kq { = hit k = k nl } { = k + k 1 } }
        ? < hit 0 { = hit nl ( vec_push [i] . c litv kq ) } {}
        ( vec_push [i] . c lsite ( rj_here c ) ) ( vec_push [i] . c lidx hit )
        ( rj_d c 0 )
        ^ v
    } {}
    ( rj_movq_xg c 1 loc )  // a GPR holding the bits: through xmm1
    ( rj_vex c pp x v1 1 -1 ) ( rj_b c opc ) ( rj_modrr c x 1 )
}

// dst = a op b into dst's place
@ rj_fbin3 inout Rj c i pf i opc i al i as i bl i bs i dl i ds → v {
    : b comm | == opc 88 == opc 89
    ? ( rj_bmi ) {  // AVX: one vop, a's register as the first source
        : i pp ? == pf 242 3 2
        : i x ? ( rj_isx dl ) - dl 16 0
        : ~ i ar -1
        : ~ i ol bl
        : ~ i os bs
        ? ( rj_isx al ) { = ar - al 16 } {
            ? & comm ( rj_isx bl ) { = ar - bl 16 = ol al = os as } {}  // b in a register, a not: swap
        }
        ? < ar 0 { ( rj_ldx c 0 al as ) = ar 0 } {}  // a into xmm0 (no web lives there)
        ( rj_vfsrc c pp opc x ar ol os )
        ? ! ( rj_isx dl ) { ( rj_stx c dl ds 0 ) } {}  // built in xmm0
        ^ v
    } {}
    ? ( rj_isx dl ) {
        : i x - dl 16
        ? == dl al { ( rj_fsrc c pf opc x bl bs ) ^ v } {}
        ? == dl bl {
            ? comm { ( rj_fsrc c pf opc x al as ) ^ v } {}
            ( rj_ldx c 0 al as ) ( rj_fsrc c pf opc 0 bl bs ) ( rj_movx c x 0 ) ^ v
        } {}
        ( rj_ldx c x al as ) ( rj_fsrc c pf opc x bl bs ) ^ v
    } {}
    ( rj_ldx c 0 al as ) ( rj_fsrc c pf opc 0 bl bs ) ( rj_stx c dl ds 0 )
}

@ rj_e_fbin inout Rj c i r → v {
    : i op ( rj_rw c r 0 )
    : i oa ( rj_u c r 0 )
    : i ob ( rj_u c r 1 )
    : i od ( rj_dd c r 0 )
    ? ! ( rj_dlive c od ) { ^ v } {}
    ( rj_fbin3 c ? <= op 42 242 243 ( rj_fopc op ) ( rj_uloc c oa ) ( rj_us c oa ) ( rj_uloc c ob ) ( rj_us c ob ) ( rj_dloc c od ) ( rj_ds c od ) )
}

// a one-operand float result computed in place: x ← a (a full-register
// write, which also breaks the false dependency the scalar forms carry on
// their destination's upper bits), then `body` runs on x
@ rj_fun_dst inout Rj c i od → i {  // the xmm the result is built in
    : i dl ( rj_dloc c od )
    ^ ? ( rj_isx dl ) - dl 16 0
}

@ rj_fun_fin inout Rj c i od i x → v {
    : i dl ( rj_dloc c od )
    ? != + x 16 dl { ( rj_stx c dl ( rj_ds c od ) x ) } {}
}

@ rj_e_fsqrt inout Rj c i r → v {
    : i op ( rj_rw c r 0 )
    : i oa ( rj_u c r 0 )
    : i od ( rj_dd c r 0 )
    ? ! ( rj_dlive c od ) { ^ v } {}
    : i x ( rj_fun_dst c od )
    : i al ( rj_uloc c oa )
    ? & ( rj_bmi ) ( rj_isx al ) {  // vsqrtsd x, a, a: the source's own register supplies the upper bits
        : i ar - al 16
        ( rj_vex c ? == op 131 3 2 x ar ar -1 ) ( rj_b c 81 ) ( rj_modrr c x ar )
        ( rj_fun_fin c od x )
        ^ v
    } {}
    ( rj_ldx c x al ( rj_us c oa ) )
    ( rj_rr c ? == op 131 242 243 0 1 81 x x 0 )  // sqrtsd / sqrtss x,x
    ( rj_fun_fin c od x )
}

// f64.abs / f64.neg: clear / flip the sign bit, on whichever side the web lives
@ rj_e_fsign inout Rj c i r → v {
    : i op ( rj_rw c r 0 )
    : i oa ( rj_u c r 0 )
    : i od ( rj_dd c r 0 )
    ? ! ( rj_dlive c od ) { ^ v } {}
    : i dl ( rj_dloc c od )
    ? ( rj_isx dl ) {
        : i x - dl 16
        ( rj_ldx c x ( rj_uloc c oa ) ( rj_us c oa ) )
        ( rj_rr c 102 0 1 118 1 1 0 )  // pcmpeqd xmm1,xmm1
        ( rj_rr c 102 0 1 115 ? == op 125 2 6 1 0 ) ( rj_b c ? == op 125 1 63 )  // psrlq 1 / psllq 63
        ( rj_rr c 102 0 1 ? == op 125 84 87 x 1 0 )  // andpd / xorpd
        ^ v
    } {}
    : i tr ? ( rj_isg dl ) dl 0
    ( rj_ldg c tr ( rj_uloc c oa ) ( rj_us c oa ) 0 )
    ( rj_rr c 0 1 1 186 ? == op 125 6 7 tr 0 ) ( rj_b c 63 )  // btr / btc r,63
    ? != tr dl { ( rj_stg c dl ( rj_ds c od ) tr ) } {}
}

// f64 ceil / floor / trunc / nearest: roundsd (SSE4.1)
@ rj_e_fround inout Rj c i r → v {
    : i op ( rj_rw c r 0 )
    : i oa ( rj_u c r 0 )
    : i od ( rj_dd c r 0 )
    ? ! ( rj_dlive c od ) { ^ v } {}
    : i x ( rj_fun_dst c od )
    ( rj_ldx c x ( rj_uloc c oa ) ( rj_us c oa ) )
    : i mode ? == op 127 10 ? == op 128 9 ? == op 129 11 8  // ceil floor trunc nearest, inexact suppressed
    ( rj_b c 102 ) ( rj_rex c 0 x 0 x 0 ) ( rj_b c 15 ) ( rj_b c 58 ) ( rj_b c 11 ) ( rj_modrr c x x ) ( rj_b c mode )  // roundsd x,x,mode
    ( rj_fun_fin c od x )
}

// ucomisd/ucomiss a, b with a in an xmm register
@ rj_fcmp1 inout Rj c i pf i al i as i bl i bs → v {
    : ~ i xa 0
    ? ( rj_isx al ) { = xa - al 16 } { ( rj_ldx c 0 al as ) }
    : i p66 ? == pf 242 102 0
    ? ( rj_isx bl ) { ( rj_rr c p66 0 1 46 xa - bl 16 0 ) ^ v } {}
    ? == bl ( rjl_mem ) { ( rj_rm c p66 0 1 46 xa 3 -1 0 ( rj_home c bs ) 0 ) ^ v } {}
    ? == bl ( rjl_imm ) { ( rj_ripop c p66 0 1 46 xa ( rj_kval c bs ) ) ^ v } {}
    ( rj_movq_xg c 1 bl ) ( rj_rr c p66 0 1 46 xa 1 0 )
}

@ rj_e_fcmp inout Rj c i r → v {
    : i op ( rj_rw c r 0 )
    : i oa ( rj_u c r 0 )
    : i ob ( rj_u c r 1 )
    : i od ( rj_dd c r 0 )
    ? ! ( rj_dlive c od ) { ^ v } {}
    : i pf ? >= op 87 242 243
    : i q - op ? >= op 87 87 81  // eq ne lt gt le ge
    : i al ( rj_uloc c oa )
    : i as ( rj_us c oa )
    : i bl ( rj_uloc c ob )
    : i bs ( rj_us c ob )
    : i dl ( rj_dloc c od )
    ? | == q 2 == q 4 { ( rj_fcmp1 c pf bl bs al as ) } { ( rj_fcmp1 c pf al as bl bs ) }  // lt/le test b > a, b >= a
    ? | == q 0 == q 1 {  // unordered: eq is ZF & !PF, ne is !ZF | PF
        ( rj_setcc c ? == q 0 4 5 0 ) ( rj_setcc c ? == q 0 11 10 1 )
        ( rj_rr c 0 0 0 ? == q 0 32 8 1 0 1 ) ( rj_movzx8 c 0 0 )  // and/or al,cl
        ( rj_stg c dl ( rj_ds c od ) 0 )
        ^ v
    } {}
    ( rj_setbool c ? | == q 2 == q 3 7 3 dl ( rj_ds c od ) 0 )  // seta / setae: CF and ZF clear on unordered fail
}

// int → float and float ↔ float conversions
@ rj_e_fconv inout Rj c i r → v {
    : i op ( rj_rw c r 0 )
    : i oa ( rj_u c r 0 )
    : i od ( rj_dd c r 0 )
    ? ! ( rj_dlive c od ) { ^ v } {}
    : i al ( rj_uloc c oa )
    : i as ( rj_us c oa )
    : i x ( rj_fun_dst c od )
    ? | == op 152 == op 147 {  // promote (cvtss2sd) / demote (cvtsd2ss)
        : ~ i xs 1
        ? ( rj_isx al ) { = xs - al 16 } { ( rj_ldx c 1 al as ) }
        ? == xs x { ( rj_movx c 1 x ) = xs 1 } {}  // the source shares the result's register: clear of the xorps
        ( rj_rr c 0 0 1 87 x x 0 )  // xorps x,x — the f32 result's upper bits must be zero
        ( rj_rr c ? == op 152 243 242 0 1 90 x xs 0 )
        ( rj_fun_fin c od x )
        ^ v
    } {}
    // from an integer: 148/143 i32_s, 149/144 i32_u, 150/145 i64_s
    : b f32 <= op 145
    : i k ? f32 - op 143 - op 148
    ( rj_ldg c 0 al as 0 )
    ? == k 1 { ( rj_mov32 c 0 0 ) } {}  // u32: zero-extend, then convert as i64
    ( rj_rr c 0 0 1 87 x x 0 )  // xorps x,x
    ( rj_rr c ? f32 243 242 ? == k 0 0 1 1 42 x 0 0 )  // cvtsi2sd/ss x, eax/rax
    ( rj_fun_fin c od x )
}

// the fused f64 records
@ rj_e_ffused inout Rj c i r → v {
    : i op ( rj_rw c r 0 )
    ? == op 197 {  // ADDSTOREF64: mem[a + off] = b + c
        : i oa ( rj_u c r 0 )
        : i ob ( rj_u c r 1 )
        : i oc ( rj_u c r 2 )
        ( rj_ldx c 0 ( rj_uloc c ob ) ( rj_us c ob ) )
        ( rj_fsrc c 242 88 0 ( rj_uloc c oc ) ( rj_us c oc ) )
        ( rj_addr c ( rj_uloc c oa ) ( rj_us c oa ) 0 0 0 ( rj_uzx c oa ) ( rj_rw c r 4 ) 0 )
        ( rj_mrm c 242 0 1 17 0 ( rj_rw c r 4 ) 0 )  // movsd [r11+idx+off],xmm0
        ^ v
    } {}
    : i od ( rj_dd c r 0 )
    : i dl ( rj_dloc c od )
    : i ds ( rj_ds c od )
    ? | | == op 194 == op 195 == op 196 {  // mem[b + off] op x
        : i ob ( rj_u c r 0 )
        : i ox ( rj_u c r 1 )
        : i xl ( rj_uloc c ox )
        : i xs ( rj_us c ox )
        ( rj_addr c ( rj_uloc c ob ) ( rj_us c ob ) 0 0 0 ( rj_uzx c ob ) ( rj_rw c r 3 ) 0 )
        : i off ( rj_rw c r 3 )
        : i opc ? == op 194 89 ? == op 195 88 92
        ? & ( rj_isx dl ) == dl xl {  // dst holds x: the load is the memory operand
            ( rj_mrm c 242 0 1 opc - dl 16 off 0 ) ^ v
        } {}
        : i x ? & ( rj_isx dl ) != dl xl - dl 16 0
        ? == op 196 {  // x - mem
            ( rj_ldx c x xl xs ) ( rj_mrm c 242 0 1 92 x off 0 )
        } {
            ( rj_mrm c 242 0 1 16 x off 0 )  // movsd x,[mem]
            ( rj_fsrc c 242 opc x xl xs )
        }
        ? != + x 16 dl { ( rj_stx c dl ds x ) } {}
        ^ v
    } {}
    // 198 (s1*s2)+x, 199 (s1*s2)-x, 200 x-(s1*s2), 201 (s1-s2)*x
    : i o1 ( rj_u c r 0 )
    : i o2 ( rj_u c r 1 )
    : i o3 ( rj_u c r 2 )
    : i l1 ( rj_uloc c o1 )
    : i l2 ( rj_uloc c o2 )
    : i l3 ( rj_uloc c o3 )
    : i s3 ( rj_us c o3 )
    : i op1 ? == op 201 92 89
    : i op2 ? == op 198 88 ? == op 201 89 92
    ? ( rj_bmi ) {  // AVX: t = s1 op1 s2 in xmm0, then one vop into the result's register
        : i d ? ( rj_isx dl ) - dl 16 0
        : ~ i a1 -1
        ? ( rj_isx l1 ) { = a1 - l1 16 } { ( rj_ldx c 0 l1 ( rj_us c o1 ) ) = a1 0 }
        ( rj_vfsrc c 3 op1 0 a1 l2 ( rj_us c o2 ) )
        ? == op 200 {  // x - t: x is the first source, so it needs a register
            : ~ i a3 -1
            ? ( rj_isx l3 ) { = a3 - l3 16 } { ( rj_ldx c 1 l3 s3 ) = a3 1 }
            ( rj_vex c 3 d a3 0 -1 ) ( rj_b c 92 ) ( rj_modrr c d 0 )  // vsubsd d, x, xmm0
        } { ( rj_vfsrc c 3 op2 d 0 l3 s3 ) }  // t op2 x
        ? ! ( rj_isx dl ) { ( rj_stx c dl ds 0 ) } {}
        ^ v
    } {}
    ? == op 200 {  // t = s1*s2 in xmm0; dst = x - t
        ( rj_ldx c 0 l1 ( rj_us c o1 ) ) ( rj_fsrc c 242 89 0 l2 ( rj_us c o2 ) )
        ? & ( rj_isx dl ) == dl l3 { ( rj_rr c 242 0 1 92 - dl 16 0 0 ) ^ v } {}
        ( rj_ldx c 1 l3 s3 ) ( rj_rr c 242 0 1 92 1 0 0 ) ( rj_stx c dl ds 17 )
        ^ v
    } {}
    ? & & ( rj_isx dl ) == dl l3 | == op2 88 == op2 89 {  // dst holds x and op2 commutes
        ( rj_ldx c 0 l1 ( rj_us c o1 ) ) ( rj_fsrc c 242 op1 0 l2 ( rj_us c o2 ) )
        ( rj_rr c 242 0 1 op2 - dl 16 0 0 )
        ^ v
    } {}
    : i x ? & & ( rj_isx dl ) != dl l2 != dl l3 - dl 16 0
    ( rj_ldx c x l1 ( rj_us c o1 ) )
    ( rj_fsrc c 242 op1 x l2 ( rj_us c o2 ) )
    ( rj_fsrc c 242 op2 x l3 s3 )
    ? != + x 16 dl { ( rj_stx c dl ds x ) } {}
}

// ── lowering: the remaining integer unaries ─────────────────────
// ctz / popcnt / clz on 32 or 64 bits; bsf/bsr + cmov, popcnt (POPCNT)
@ rj_e_bits inout Rj c i r → v {
    : i op ( rj_rw c r 0 )
    : i oa ( rj_u c r 0 )
    : i od ( rj_dd c r 0 )
    ? ! ( rj_dlive c od ) { ^ v } {}
    : i w ? >= op 102 1 0
    ( rj_ldg c 0 ( rj_uloc c oa ) ( rj_us c oa ) 0 )
    ? | == op 95 == op 104 {  // popcnt rax,rax / eax,eax
        ( rj_rr c 243 w 1 184 0 0 0 )
    } {
        ? ( rj_bmi ) {  // lzcnt / tzcnt: the width for zero, as wasm wants
            ( rj_rr c 243 w 1 ? == op 102 189 188 0 0 0 )
        } {
            ? == op 102 {  // i64.clz: 63 - bsr, 64 for zero
                ( rj_rr c 0 1 1 189 1 0 0 ) ( rj_mov_ri c 2 -1 0 ) ( rj_cmov_rr c 1 4 1 2 )  // bsr rcx,rax; mov rdx,-1; cmovz rcx,rdx
                ( rj_mov_ri c 0 63 0 ) ( rj_alu_rr c 1 5 0 1 )  // mov eax,63; sub rax,rcx
            } {  // ctz: bsf, the width for zero
                ( rj_rr c 0 w 1 188 1 0 0 ) ( rj_mov_ri c 2 ? == w 1 64 32 0 ) ( rj_cmov_rr c 1 4 1 2 )  // bsf; mov edx,W; cmovz rcx,rdx
                ( rj_mov_rr c 1 0 1 )
            }
        }
    }
    ( rj_stg c ( rj_dloc c od ) ( rj_ds c od ) 0 )
}

@ rj_e_isnull inout Rj c i r → v {  // ref.is_null: a null reference is -1
    : i oa ( rj_u c r 0 )
    : i od ( rj_dd c r 0 )
    ? ! ( rj_dlive c od ) { ^ v } {}
    : i al ( rj_uloc c oa )
    ( rj_ldg c 0 al ( rj_us c oa ) 0 )
    ( rj_alu_ri c 1 7 0 -1 )  // cmp rax,-1
    ( rj_setbool c 4 ( rj_dloc c od ) ( rj_ds c od ) 0 )
}

// ── lowering: f32 sign / rounding, min / max / copysign ─────────
@ rj_e_f32sign inout Rj c i r → v {  // abs / neg on the zero-extended bits, in eax
    : i op ( rj_rw c r 0 )
    : i oa ( rj_u c r 0 )
    : i od ( rj_dd c r 0 )
    ? ! ( rj_dlive c od ) { ^ v } {}
    ( rj_ldg c 0 ( rj_uloc c oa ) ( rj_us c oa ) 0 )
    ? == op 111 { ( rj_alu_ri c 0 4 0 2147483647 ) } { ( rj_alu_ri c 0 6 0 -2147483648 ) }  // and / xor eax (32-bit ops zero-extend)
    ( rj_stg c ( rj_dloc c od ) ( rj_ds c od ) 0 )
}

@ rj_e_f32round inout Rj c i r → v {
    : i op ( rj_rw c r 0 )
    : i oa ( rj_u c r 0 )
    : i od ( rj_dd c r 0 )
    ? ! ( rj_dlive c od ) { ^ v } {}
    : i x ( rj_fun_dst c od )
    ( rj_ldx c x ( rj_uloc c oa ) ( rj_us c oa ) )
    : i mode ? == op 113 10 ? == op 114 9 ? == op 115 11 8
    ( rj_b c 102 ) ( rj_rex c 0 x 0 x 0 ) ( rj_b c 15 ) ( rj_b c 58 ) ( rj_b c 10 ) ( rj_modrr c x x ) ( rj_b c mode )  // roundss x,x,mode
    ( rj_fun_fin c od x )
}

// min / max with wasm semantics (any NaN → the canonical NaN; equal
// operands combine bitwise so min(±0,∓0) = -0 and max(±0,∓0) = +0);
// copysign on the bits
@ rj_e_fminmax inout Rj c i r → v {
    : i op ( rj_rw c r 0 )
    : i oa ( rj_u c r 0 )
    : i ob ( rj_u c r 1 )
    : i od ( rj_dd c r 0 )
    ? ! ( rj_dlive c od ) { ^ v } {}
    : b f64 >= op 132
    : i q - op ? f64 132 122  // 0 min, 1 max, 2 copysign
    ? == q 2 {
        ( rj_ldg c 0 ( rj_uloc c oa ) ( rj_us c oa ) 0 )
        ( rj_ldg c 1 ( rj_uloc c ob ) ( rj_us c ob ) 0 )
        ? f64 {
            ( rj_rr c 0 1 1 186 6 0 0 ) ( rj_b c 63 )  // btr rax,63
            ( rj_shift_ri c 1 5 1 63 ) ( rj_shift_ri c 1 4 1 63 )  // rcx = sign bit of b
            ( rj_alu_rr c 1 1 0 1 )  // or rax,rcx
        } {
            ( rj_alu_ri c 0 4 0 2147483647 ) ( rj_alu_ri c 0 4 1 -2147483648 ) ( rj_alu_rr c 0 1 0 1 )
        }
        ( rj_stg c ( rj_dloc c od ) ( rj_ds c od ) 0 )
        ^ v
    } {}
    : i pf ? f64 242 243
    : i p66 ? f64 102 0
    ( rj_ldx c 0 ( rj_uloc c oa ) ( rj_us c oa ) )
    ( rj_ldx c 1 ( rj_uloc c ob ) ( rj_us c ob ) )
    ( rj_rr c p66 0 1 46 0 1 0 )  // ucomisd/ss xmm0,xmm1
    : i jnan ( rj_jcc_fwd c 10 )  // jp
    : i jne ( rj_jcc_fwd c 5 )
    ( rj_rr c p66 0 1 ? == q 0 86 84 0 1 0 )  // equal: orpd (min) / andpd (max)
    : i jd1 ( rj_jmp_fwd c )
    ( rj_land c jne )
    ( rj_rr c pf 0 1 ? == q 0 93 95 0 1 0 )  // minsd/maxsd xmm0,xmm1 (ordered, distinct)
    : i jd2 ( rj_jmp_fwd c )
    ( rj_land c jnan )
    ( rj_ripop c 242 0 1 16 0 ? f64 9221120237041090560 2143289344 )  // the canonical NaN
    ( rj_land c jd1 ) ( rj_land c jd2 )
    ( rj_stx c ( rj_dloc c od ) ( rj_ds c od ) 0 )
}

// ── lowering: truncations and the unsigned 64-bit conversions ───
// float → int, trapping: NaN → "invalid conversion to integer", a value
// whose truncation leaves the target range → "integer overflow". An f32
// source is widened to f64 first (exact), so one set of bounds serves.
@ rj_e_trunc inout Rj c i r → v {
    : i op ( rj_rw c r 0 )
    : i oa ( rj_u c r 0 )
    : i od ( rj_dd c r 0 )
    : b src32 | | | == op 135 == op 136 == op 139 == op 140
    ( rj_ldx c 0 ( rj_uloc c oa ) ( rj_us c oa ) )
    ? src32 { ( rj_rr c 243 0 1 90 0 0 0 ) } {}  // cvtss2sd xmm0,xmm0
    ( rj_rr c 102 0 1 46 0 0 0 )  // ucomisd xmm0,xmm0
    ( rj_jcc c 10 ( rj_stub_inval c ) )  // jp → NaN
    // bounds (exclusive below unless noted, exclusive above)
    : b i64r | | | == op 139 == op 140 == op 141 == op 142
    : b uns | | | == op 136 == op 138 == op 140 == op 142
    : i lo ? uns -4616189618054758400 ? i64r -4332462841530417152 -4476578029604175872  // -1.0, -2^63 (inclusive), -2^31-1
    : i hi ? uns ? i64r 4895412794951729152 4751297606875873280 ? i64r 4890909195324358656 4746794007248502784  // 2^64, 2^32, 2^63, 2^31
    ( rj_ripop c 102 0 1 46 0 lo )  // ucomisd xmm0,[lo]
    ( rj_jcc c ? & ! uns i64r 2 6 ( rj_stub_iovf c ) )  // jb (−2^63 itself is fine) / jbe
    ( rj_ripop c 102 0 1 46 0 hi )
    ( rj_jcc c 3 ( rj_stub_iovf c ) )  // jae
    ? & uns i64r {  // u64: values ≥ 2^63 go through the subtract-and-flip
        ( rj_ripop c 102 0 1 46 0 4890909195324358656 )  // ucomisd xmm0,[2^63]
        : i small ( rj_jcc_fwd c 2 )  // jb
        ( rj_ripop c 242 0 1 92 0 4890909195324358656 )  // subsd xmm0,[2^63]
        ( rj_rr c 242 1 1 44 0 0 0 )  // cvttsd2si rax,xmm0
        ( rj_rr c 0 1 1 186 7 0 0 ) ( rj_b c 63 )  // btc rax,63
        : i done ( rj_jmp_fwd c )
        ( rj_land c small )
        ( rj_rr c 242 1 1 44 0 0 0 )
        ( rj_land c done )
    } {
        ( rj_rr c 242 1 1 44 0 0 0 )  // cvttsd2si rax,xmm0 (64-bit: covers u32 too)
        ? ! i64r { ( rj_movsxd c 0 0 ) } {}  // the canonical i32
    }
    ( rj_stg c ( rj_dloc c od ) ( rj_ds c od ) 0 )
}

// f32/f64.convert_i64_u: halve with a sticky bit, convert, double
@ rj_e_cvtu64 inout Rj c i r → v {
    : i op ( rj_rw c r 0 )
    : i oa ( rj_u c r 0 )
    : i od ( rj_dd c r 0 )
    ? ! ( rj_dlive c od ) { ^ v } {}
    : i pf ? == op 151 242 243
    : i x ( rj_fun_dst c od )
    ( rj_ldg c 0 ( rj_uloc c oa ) ( rj_us c oa ) 0 )
    ( rj_rr c 0 0 1 87 x x 0 )  // xorps x,x
    ( rj_test_rr c 1 0 0 )
    : i big ( rj_jcc_fwd c 8 )  // js
    ( rj_rr c pf 1 1 42 x 0 0 )  // cvtsi2sd/ss x,rax
    : i done ( rj_jmp_fwd c )
    ( rj_land c big )
    ( rj_mov_rr c 1 1 0 ) ( rj_shift_ri c 1 5 1 1 )  // rcx = rax >> 1
    ( rj_alu_ri c 0 4 0 1 ) ( rj_alu_rr c 1 1 1 0 )  // rcx |= rax & 1
    ( rj_rr c pf 1 1 42 x 1 0 )
    ( rj_rr c pf 0 1 88 x x 0 )  // add x,x
    ( rj_land c done )
    ( rj_fun_fin c od x )
}

// ── lowering: call-outs (memory.grow, call_indirect, the 0xfc bridge) ──
// Every call-out reads its operands from frame homes and leaves its
// results there.
@ rj_reload_defs inout Rj c i r → v {
    : ~ i o ( vec_at [i] . c doff r )
    : i oe ( vec_at [i] . c doff + r 1 )
    ~ < o oe {
        ? ( rj_dlive c o ) {
            : i dl ( rj_dloc c o )
            ? != dl ( rjl_mem ) { ( rj_move c dl ( rj_ds c o ) ( rjl_mem ) ( rj_ds c o ) ) } {}
        } {}
        = o + o 1
    }
}

@ rj_e_memsize inout Rj c i r → v {
    : i od ( rj_dd c r 0 )
    ? ! ( rj_dlive c od ) { ^ v } {}
    ? ( rj_uses c 7 ) { ( rj_rm c 0 1 0 139 0 4 -1 0 0 0 ) ( rj_rm c 0 1 0 139 0 0 -1 0 16 0 ) } {  // rax = ctx[2] via the saved context
        ( rj_rm c 0 1 0 139 0 7 -1 0 16 0 ) }  // mov rax,[rdi+16]
    ( rj_shift_ri c 1 5 0 16 )  // pages = bytes >> 16
    ( rj_stg c ( rj_dloc c od ) ( rj_ds c od ) 0 )
}

@ rj_e_memgrow inout Rj c i r → v {
    : i oa ( rj_u c r 0 )
    ( rj_ldg c 0 ( rj_uloc c oa ) ( rj_us c oa ) 0 )
    ( rj_mov32 c 0 0 )  // the delta, zero-extended (the handler reads ctx[4])
    ( rj_restore_inv c )
    ( rj_b c 72 ) ( rj_b c 137 ) ( rj_b c 71 ) ( rj_b c 32 )  // mov [rdi+32],rax
    ( rj_b c 72 ) ( rj_b c 199 ) ( rj_b c 71 ) ( rj_b c 56 ) ( rj_d c ( rj_ds c ( rj_dd c r 0 ) ) )  // mov qword[rdi+56], dst slot
    ( rj_frame_end c ) ( rj_b c 73 ) ( rj_b c 137 ) ( rj_b c 8 )  // mov [r8],rcx
    ( rj_callout c 18 )
    ( rj_reload_defs c r )
}

// A call through the table. With the signature known here and arguments and
// result that fit the registers, the site compares one word: the id the table
// slot has (tslots, + 1; without them the callee's own, __jit_publish) is
// that of a signature only beside a register-argument entry. Whatever
// else the slot is — null, out of range, of another signature, an import, a
// function not compiled yet or compiled by the template tier, one nobody
// called through this slot before — goes through the site's stub.
@ rj_e_callind inout Rj c i r → v {
    : i ab ( rj_rw c r 2 )
    : i sig ( vec_at [i] . c rsig r )
    : i np ( rj_sig_np sig )
    : i nr ( rj_sig_nr sig )
    : i canon ( rj_sig_canon sig )
    : i oi ( rj_u c r np )
    : ~ i k 0
    : b fast & >= canon 0 ( rj_fastsig sig )
    ? fast {
        ( rj_args_regs c r np oi )
        ? != 0 ( rj_get c ( rjs_gnear ) ) {
            ( rj_rm c 0 1 0 59 1 11 -1 0 -16 0 )  // cmp rcx,[r11-16] — how many slots
            ( vec_push [i] . c ci_j ( rj_jcc_fwd c 3 ) )  // jae
            ( rj_rm c 0 1 0 139 6 11 -1 0 -8 0 )  // mov rsi,[r11-8] — their ids
            ( rj_rm c 0 1 0 129 7 6 1 3 0 0 ) ( rj_d c + canon 1 )  // cmp qword[rsi+rcx*8], canon + 1
            ( vec_push [i] . c ci_j ( rj_jcc_fwd c 5 ) ) ( vec_push [i] . c ci_j -1 )  // jne
            ( rj_rm c 0 1 0 139 6 6 1 3 ( rj_get c ( rjs_tsd ) ) 0 )  // mov rsi,[rsi+rcx*8+tsd] — the entry
            ( rj_frame_end c )
            ( rj_b c 255 ) ( rj_b c 214 )  // call rsi
        } {
            ( rj_rm c 0 1 0 139 6 7 -1 0 72 0 )  // mov rsi,[rdi+72] — the table's Vec
            ( rj_rm c 0 1 0 59 1 6 -1 0 8 0 )  // cmp rcx,[rsi+8] — its length
            ( vec_push [i] . c ci_j ( rj_jcc_fwd c 3 ) )  // jae
            ( rj_rm c 0 1 0 139 6 6 -1 0 0 0 )  // mov rsi,[rsi] — its data
            ( rj_rm c 0 1 0 139 6 6 1 3 0 0 )  // mov rsi,[rsi+rcx*8] — the function index
            ( rj_alu_ri c 1 7 6 ( rj_nfuncs c ) )  // cmp rsi, functions
            ( vec_push [i] . c ci_j ( rj_jcc_fwd c 3 ) )  // jae — a null entry (-1)
            ( rj_shift_ri c 1 4 6 4 )  // shl rsi,4
            ( rj_rm c 0 1 0 3 6 7 -1 0 80 0 )  // add rsi,[rdi+80] — its descriptor
            ( rj_rm c 0 1 0 129 7 6 -1 0 0 0 ) ( rj_d c canon )  // cmp qword[rsi], canon
            ( vec_push [i] . c ci_j ( rj_jcc_fwd c 5 ) )  // jne
            ( rj_frame_end c )
            ( rj_b c 255 ) ( rj_b c 86 ) ( rj_b c 8 )  // call [rsi+8]
        }
        ( vec_push [i] . c ci_b ( rj_here c ) ) ( vec_push [i] . c ci_r r )
        ( rj_reglob c )
        ( rj_set c ( rjs_raxs ) -1 )
    } {
        ( rj_args_home c r np ab )
        ( rj_ldg c 1 ( rj_uloc c oi ) ( rj_us c oi ) 0 )
        ( rj_mov32 c 1 1 )
        ( rj_ctx_for c r )
        ( rj_e_viatable c r )
    }
    = k 0
    ~ < k nr {
        : i o ( rj_dd c r k )
        ? ( rj_dlive c o ) {
            : i dl ( rj_dloc c o )
            ? == nr 1 { ? | | fast != dl ( rjl_mem ) ! ( rj_dcanon c o ) { ( rj_result c o & fast ( rj_pi32 c r 62 ) ) } {} } {
                ? != dl ( rjl_mem ) { ( rj_move c dl ( rj_ds c o ) ( rjl_mem ) ? ( rj_isvec c ( rj_ds c o ) ) ( rj_ds c o ) + ab k ) } {}
            }
        } {}
        = k + k 1
    }
}

// functions of the module, imports included
@ rj_nfuncs inout Rj c → i { ^ >> - ( rj_get c ( rjs_tbloff ) ) ( rj_get c ( rjs_sigoff ) ) 3 }

// The call of record r through memory: its arguments are in the window, the
// table index in rcx. Leaves the results in the window and result 0 in rax.
@ rj_e_viatable inout Rj c i r → v {
    : i ab ( rj_rw c r 2 )
    : i canon ( rj_sig_canon ( vec_at [i] . c rsig r ) )
    ( rj_rm c 0 1 0 137 1 7 -1 0 32 0 )  // mov [rdi+32],rcx — the index
    ( rj_rm c 0 1 0 199 0 7 -1 0 40 0 ) ( rj_d c ab )  // mov qword[rdi+40], argbase
    ( rj_rm c 0 1 0 199 0 7 -1 0 56 0 ) ( rj_d c ( rj_rw c r 1 ) )  // mov qword[rdi+56], typeidx
    ( rj_mov_ri c 2 ? < canon 0 -2 canon 0 )  // rdx: the signature (-2: no function has it)
    ( rj_lea c 1 6 3 -1 0 * ab 8 )  // lea rsi,[rbx+argbase*8]
    ( rj_frame_end c )
    ( rj_b c 232 ) ( rj_d c 0 )  // call the shared tail
    ( vec_push [i] . c pat_at - ( rj_here c ) 4 ) ( vec_push [i] . c pat_rec ( rj_lab_table c ) )
    ( rj_set c ( rjs_ci ) 1 )
}

// The slow stubs of the sites, and the tail they share: a callee with a
// memory entry is jumped to, everything else ends in the bridge, which traps
// with the interpreter's message, runs an import or compiles the callee.
@ rj_ci_stubs inout Rj c → v {
    : i nci ( vec_len [i] . c ci_r )
    : ~ i k 0
    ~ < k nci {
        : i r ( vec_at [i] . c ci_r k )
        : i ab ( rj_rw c r 2 )
        : i np ( rj_sig_np ( vec_at [i] . c rsig r ) )
        : ~ i j 0
        ~ < j 3 { : i from ( vec_at [i] . c ci_j + * 3 k j ) ? >= from 0 { ( rj_land c from ) } {} = j + j 1 }
        = j 0
        ~ < j np { ( rj_argout c + ab j j ( rj_pi32 c r j ) ) = j + j 1 }
        ( rj_e_viatable c r )
        ( rj_b c 233 ) ( rj_d c - - ( vec_at [i] . c ci_b k ) ( rj_here c ) 4 )  // jmp back
        = k + k 1
    }
    ( vec_push [i] . c lab ( rj_here c ) )  // rj_lab_table
    ? == 0 ( rj_get c ( rjs_ci ) ) { ^ v } {}
    ( rj_b c 73 ) ( rj_b c 184 ) ( rj_q c ( rj_get c ( rjs_spcell ) ) )  // movabs r8, anchor
    ( rj_rm c 0 1 0 139 0 7 -1 0 32 0 )  // mov rax,[rdi+32]
    : ( Vec i ) toBridge ( vec_new [i] )
    ( rj_rm c 0 1 0 139 9 8 -1 0 ( rj_get c ( rjs_tbloff ) ) 0 )  // mov r9,[r8+tbl] — the table's Vec
    ( rj_rm c 0 1 0 59 0 9 -1 0 8 0 )  // cmp rax,[r9+8]
    ( vec_push [i] toBridge ( rj_jcc_fwd c 3 ) )  // jae
    ( rj_rm c 0 1 0 139 9 9 -1 0 0 0 )  // mov r9,[r9]
    ( rj_rm c 0 1 0 139 0 9 0 3 0 0 )  // mov rax,[r9+rax*8] — the function index
    ( rj_alu_ri c 1 7 0 ( rj_nfuncs c ) )
    ( vec_push [i] toBridge ( rj_jcc_fwd c 3 ) )  // jae
    ( rj_rm c 0 1 0 57 2 8 0 3 ( rj_get c ( rjs_sigoff ) ) 0 )  // cmp [r8+sig+rax*8],rdx
    ( vec_push [i] toBridge ( rj_jcc_fwd c 5 ) )  // jne
    ? != 0 ( rj_get c ( rjs_gnear ) ) {
        // the function's id and entry are the slot's from now on (no id, 0,
        // as long as it has no register-argument entry: its own is -1 then)
        ( rj_rm c 0 1 0 139 9 7 -1 0 32 0 )  // mov r9,[rdi+32] — the index
        ( rj_rm c 0 1 0 59 9 11 -1 0 -16 0 )  // cmp r9,[r11-16]
        : i past ( rj_jcc_fwd c 3 )  // jae
        ( rj_shift_ri c 1 4 9 3 )  // shl r9,3
        ( rj_rm c 0 1 0 3 9 11 -1 0 -8 0 )  // add r9,[r11-8]
        ( rj_mov_rr c 1 10 0 ) ( rj_shift_ri c 1 4 10 4 )  // r10 = the function's index, << 4
        ( rj_rm c 0 1 0 3 10 7 -1 0 80 0 )  // add r10,[rdi+80]
        ( rj_rm c 0 1 0 139 2 10 -1 0 0 0 ) ( rj_alu_ri c 1 0 2 1 )  // mov rdx,[r10]; add rdx,1
        ( rj_rm c 0 1 0 139 10 10 -1 0 8 0 )  // mov r10,[r10+8]
        ( rj_rm c 0 1 0 137 2 9 -1 0 0 0 )  // mov [r9],rdx
        ( rj_rm c 0 1 0 137 10 9 -1 0 ( rj_get c ( rjs_tsd ) ) 0 )  // mov [r9+tsd],r10
        ( rj_land c past )
    } {}
    ( rj_alu_ri c 1 5 0 ( rj_get c ( rjs_nimp ) ) )  // sub rax, imports
    ( vec_push [i] toBridge ( rj_jcc_fwd c 2 ) )  // jb
    ( rj_rm c 0 1 0 139 0 8 0 3 16 0 )  // mov rax,[r8+16+rax*8] — its memory entry
    ( rj_test_rr c 1 0 0 )
    ( vec_push [i] toBridge ( rj_jcc_fwd c 4 ) )  // jz — not compiled yet
    ( rj_rm c 0 1 0 139 9 7 -1 0 24 0 ) ( rj_rm c 0 1 0 139 10 7 -1 0 16 0 )  // r9, r10: the invariants
    ( rj_rm c 0 1 0 139 2 6 -1 0 0 0 )  // mov rdx,[rsi] — arg0 of a one-parameter callee
    ( rj_b c 255 ) ( rj_b c 224 )  // jmp rax
    : i nbj ( vec_len [i] toBridge )
    = k 0
    ~ < k nbj { ( rj_land c ( vec_at [i] toBridge k ) ) = k + k 1 }
    ( rj_rm c 0 1 0 137 1 8 -1 0 0 0 )  // mov [r8],rcx — the driver may run guest code above us
    ( rj_callout c 17 )
    ( rj_rm c 0 1 0 139 0 7 -1 0 40 0 )  // mov rax,[rdi+40] — the argbase
    ( rj_rm c 0 1 0 139 0 3 0 3 0 0 )  // mov rax,[rbx+rax*8] — result 0
    ( rj_b c 195 )  // ret
}

// memory.copy (fc 10) and memory.fill (fc 11) without the bridge: the
// operands in rax/rdx/rcx. 1 to 64 bytes go by the loads and stores of
// rj_fcb_small, which the guard pages check like any other. More (or none)
// have both bounds checked against the context's memory size and go by rep
// movsb / rep stosb, which take some thirty cycles to start; an
// out-of-bounds operand — and a copy whose destination starts inside its own
// source, which a forward copy would smear — takes the bridge, which traps
// or does the overlap right. Returns the bridge-path sites (empty: no fast
// path for this op), or -1 alone: it never takes the bridge.
@ rj_fcb_fast inout Rj c i r → ( Vec i ) {
    : ( Vec i ) br ( vec_new [i] )
    : i sub ( rj_rw c r 1 )
    ? & != sub 10 != sub 11 { ^ br } {}
    : ( Vec i ) dl ( vec_new [i] )
    : ( Vec i ) ds ( vec_new [i] )
    : ( Vec i ) sl ( vec_new [i] )
    : ( Vec i ) ss ( vec_new [i] )
    : ~ i k 0
    ~ < k 3 {  // dst → rax, src / value → rdx, n → rcx
        : i o ( rj_u c r k )
        // as unsigned 32-bit values (of the fill's only the low byte counts)
        ( vec_push [i] dl ? == k 0 0 ? == k 1 2 1 ) ( vec_push [i] ds ? | == 1 ( rj_uzx c o ) & == k 1 == sub 11 -1 -3 )
        ( vec_push [i] sl ( rj_uloc c o ) ) ( vec_push [i] ss ( rj_us c o ) )
        = k + k 1
    }
    ( rj_pmove c dl ds sl ss )
    : i on ( rj_u c r 2 )
    : ~ i len -1  // when it is known
    ? ( rj_ukonst c r 2 ) { = len & ( rj_kval c ( rj_us c on ) ) 4294967295 } {}
    : ~ i done -1
    ? & != len 0 <= len 64 {
        : ~ i long -1
        ? < len 0 {
            ( rj_lea c 0 8 1 -1 0 -1 )  // lea r8d,[rcx-1]
            ( rj_alu_ri c 0 7 8 63 )  // cmp r8d,63
            = long ( rj_jcc_fwd c 7 )  // ja
        } {}
        ( rj_fcb_small c == sub 10 len )
        ? >= len 0 { ( vec_push [i] br -1 ) ^ br } {}
        = done ( rj_jmp_fwd c )
        ( rj_land c long )
    } {}
    ( rj_restore_ctx c )
    ( rj_rm c 0 1 0 139 8 7 -1 0 16 0 )  // mov r8,[rdi+16] — the memory size in bytes
    // scratch: r8 and r10 (r9 may be the reserved globals base)
    ( rj_lea c 1 10 0 1 0 0 ) ( rj_alu_rr c 1 7 10 8 )  // lea r10,[rax+rcx]; cmp r10,r8
    ( vec_push [i] br ( rj_jcc_fwd c 7 ) )  // ja → bridge
    ? == sub 10 {
        ( rj_lea c 1 10 2 1 0 0 ) ( rj_alu_rr c 1 7 10 8 )  // lea r10,[rdx+rcx]; cmp r10,r8
        ( vec_push [i] br ( rj_jcc_fwd c 7 ) )
    } {}
    ? == sub 10 {
        ( rj_mov_rr c 1 10 0 ) ( rj_alu_rr c 1 5 10 2 ) ( rj_alu_rr c 1 7 10 1 )  // r10 = dst - src; cmp r10,rcx
        ( vec_push [i] br ( rj_jcc_fwd c 2 ) )  // jb: dst inside [src, src+n) → bridge
    } {}
    ( rj_push c 7 ) ( rj_push c 6 )
    ( rj_rm c 0 1 0 141 7 11 0 0 0 0 )  // lea rdi,[r11+rax]
    ? == sub 10 {
        ( rj_rm c 0 1 0 141 6 11 2 0 0 0 )  // lea rsi,[r11+rdx]
        ( rj_b c 243 ) ( rj_b c 164 )  // rep movsb
    } {
        ( rj_mov_rr c 1 0 2 )  // al = the fill byte
        ( rj_b c 243 ) ( rj_b c 170 )  // rep stosb
    }
    ( rj_pop c 6 ) ( rj_pop c 7 )
    ? >= done 0 { ( rj_land c done ) } {}
    ^ br
}

// `wid` bytes (1, 2, 4, 8, 16) between register k of a small copy (r8, r10;
// xmm0..3) and [base + disp], or [base + rcx + disp] when `end`
@ rj_fcb_part inout Rj c b store i wid i k i base b end i disp → v {
    : i idx ? end 1 -1
    ? == wid 16 { ( rj_rm c 0 0 1 ? store 17 16 k base idx 0 disp 0 ) ^ v } {}  // movups
    : i g ? == k 0 8 10
    : i pfx ? & store == wid 2 102 0
    : i w ? == wid 8 1 0
    ? store { ( rj_rm c pfx w 0 ? == wid 1 136 137 g base idx 0 disp ? == wid 1 2 0 ) ^ v } {}
    ? >= wid 4 { ( rj_rm c 0 w 0 139 g base idx 0 disp 0 ) } { ( rj_rm c 0 0 1 ? == wid 1 182 183 g base idx 0 disp 0 ) }
}

// Copies (dst rax, src rdx) or fills (value dl) rcx ≤ 64 bytes: parts of one
// width from both ends that meet or overlap in the middle, every load of a
// copy in front of its first store, so that it may overlap itself, and the
// last bytes stored first: the memory ends at a page, so when the store of
// those does not fault, none does, and nothing is written before a trap.
// `len`: the length when it is known, else -1.
@ rj_fcb_small inout Rj c b copy i len → v {
    ( rj_alu_rr c 1 0 0 11 )  // add rax,r11
    ? copy { ( rj_alu_rr c 1 0 2 11 ) } {
        // the byte eight times over, in rdx
        ( rj_rr c 0 0 1 182 2 2 1 )  // movzx edx,dl
        ( rj_mov_ri c 8 72340172838076673 0 )
        ( rj_rr c 0 1 1 175 2 8 0 )  // imul rdx,r8
    }
    : ( Vec i ) out ( vec_new [i] )
    : ~ i wid 32  // twice sixteen from either end
    ~ >= wid 1 {
        // this width serves from `wid` bytes on (17 and more: sixteen)
        : i least ? == wid 32 33 ? == wid 16 17 wid
        : ~ i less -1
        ? < len 0 {
            ( rj_alu_ri c 0 7 1 least )
            = less ( rj_jcc_fwd c 2 )  // jb
        } {}
        ? | < len 0 >= len least {
            : i part ? > wid 16 16 wid
            : i pairs ? > wid 16 2 1
            ? copy {
                : ~ i k 0
                ~ < k pairs {
                    ( rj_fcb_part c F part * 2 k 2 F * 16 k )
                    ( rj_fcb_part c F part + * 2 k 1 2 T - 0 * part + k 1 )
                    = k + k 1
                }
                = k 0
                ~ < k pairs {
                    ( rj_fcb_part c T part + * 2 k 1 0 T - 0 * part + k 1 )
                    ( rj_fcb_part c T part * 2 k 0 F * 16 k )
                    = k + k 1
                }
            } {
                ? == part 16 {
                    ( rj_movq_xg c 0 2 )
                    ( rj_rr c 102 0 1 108 0 0 0 )  // punpcklqdq xmm0,xmm0
                } {}
                : ~ i k 0
                ~ < k pairs {
                    ( rj_fcb_fillpart c part T - 0 * part + k 1 )
                    ( rj_fcb_fillpart c part F * 16 k )
                    = k + k 1
                }
            }
            ? >= len 0 { ^ v } {}
            ( vec_push [i] out ( rj_jmp_fwd c ) )
        } {}
        ? >= less 0 { ( rj_land c less ) } {}
        = wid / wid 2
    }
    : ~ i k 0
    ~ < k ( vec_len [i] out ) { ( rj_land c ( vec_at [i] out k ) ) = k + k 1 }
}

// a part of a small fill, from rdx or xmm0
@ rj_fcb_fillpart inout Rj c i wid b end i disp → v {
    : i idx ? end 1 -1
    ? == wid 16 { ( rj_rm c 0 0 1 17 0 0 idx 0 disp 0 ) ^ v } {}  // movups
    ( rj_rm c ? == wid 2 102 0 ? == wid 8 1 0 0 ? == wid 1 136 137 2 0 idx 0 disp ? == wid 1 2 0 )
}

@ rj_e_fcb inout Rj c i r → v {
    : i cb ( rj_rw c r 3 )
    : i d ( rj_rw c r 4 )
    : ( Vec i ) br ( rj_fcb_fast c r )
    : i nbr ( vec_len [i] br )
    ? & == nbr 1 < ( vec_at [i] br 0 ) 0 { ^ v } {}  // nothing left for the bridge
    : ~ i done -1
    ? > nbr 0 {
        = done ( rj_jmp_fwd c )
        : ~ i q 0
        ~ < q nbr { ( rj_land c ( vec_at [i] br q ) ) = q + q 1 }
        // the bridge reads its operands from the homes: they are in rax/rdx/rcx
        ( rj_stf c 1 cb 0 ) ( rj_stf c 1 + cb 1 2 ) ( rj_stf c 1 + cb 2 1 )
    } {}
    : ~ i k 0
    ~ & == nbr 0 < k >> d 1 {
        : i o ( rj_u c r k )
        ( rj_move c ( rjl_mem ) + cb k ( rj_uloc c o ) ( rj_us c o ) )
        = k + k 1
    }
    ( rj_restore_inv c )
    ( rj_b c 72 ) ( rj_b c 199 ) ( rj_b c 71 ) ( rj_b c 32 ) ( rj_d c ( rj_rw c r 1 ) )  // mov qword[rdi+32], sub-op
    ( rj_b c 72 ) ( rj_b c 199 ) ( rj_b c 71 ) ( rj_b c 40 ) ( rj_d c ( rj_rw c r 2 ) )  // mov qword[rdi+40], immediate
    ( rj_b c 199 ) ( rj_b c 71 ) ( rj_b c 56 ) ( rj_d c cb )  // mov dword[rdi+56], srcbase
    ( rj_b c 199 ) ( rj_b c 71 ) ( rj_b c 60 ) ( rj_d c d )  // mov dword[rdi+60], pops<<1|push
    ( rj_frame_end c ) ( rj_b c 73 ) ( rj_b c 137 ) ( rj_b c 8 )  // mov [r8],rcx
    ( rj_callout c 19 )
    ( rj_reload_defs c r )
    ? >= done 0 { ( rj_land c done ) } {}
}
