// examples/c64/core.nu — MOS 6510 (6502) CPU core, in pure NURL.
//
// The engine for the Commodore 64 emulator. This first milestone is the
// CPU: the full documented 6502/6510 instruction set with exact
// N/V/Z/C/D flag semantics, the NMOS decimal-mode ADC/SBC, the JMP
// ($nnnn) page-wrap bug, and cycle-aware stepping. It is validated
// headlessly against Klaus Dormann's 6502 functional test — the
// canonical correctness oracle for 6502 emulation — exactly the way the
// Game Boy core (examples/gameboy/core.nu) is validated against Blargg's
// cpu_instrs.
//
// State lives as module globals (the natural shape for a single machine).
// Memory is a flat 64 KiB space for now; the PLA banking ($0001 →
// KERNAL/BASIC/CHARGEN/IO) and the VIC-II / SID / CIA chips layer on top
// in later milestones without disturbing this CPU.

$ `stdlib/core/slice.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

// ── CPU registers ───────────────────────────────────────────────────
: ~ i ra 0  // accumulator
: ~ i rx 0  // index X
: ~ i ry 0  // index Y
: ~ i sp 0xFD  // stack pointer (stack lives at 0x0100..0x01FF)
: ~ i pc 0  // program counter
: ~ i rp 0x24  // processor status: N V - B D I Z C (bit5 always 1)

// Status-bit masks.
//   C 0x01  Z 0x02  I 0x04  D 0x08  B 0x10  U 0x20  V 0x40  N 0x80

: ~ i g_cycles 0  // total T-cycles executed

// ── Memory ──────────────────────────────────────────────────────────
// Everything the machine addresses, each block of a fixed size. C64Mem owns
// it; C64 is the machine's view of it, whose slices keep each block's
// address and length one load away. Every access is checked, and an index
// the emulated program chooses is masked to its block first, so none of
// them fails the check.
: C64Mem {
    ( Vec u ) ram  // 64 KiB flat RAM
    ( Vec u ) kernal  // KERNAL ROM ($E000-$FFFF)
    ( Vec u ) basic  // BASIC ROM ($A000-$BFFF)
    ( Vec u ) chargen  // character ROM ($D000-$DFFF when CHAREN=0)
    ( Vec u ) color  // colour RAM ($D800-$DBFF)
    ( Vec u ) vicreg  // VIC-II register file
    ( Vec u ) sidreg  // SID register file
    ( Vec u ) kb  // keyboard matrix (row bit set = key down)
    ( Vec u ) fb  // 384x272 colour-index framebuffer (with border)
    ( Vec u ) fg  // its foreground mask (1 = bg-graphics fg pixel) — sprite priority
    ( Vec u ) sprcov  // its per-pixel sprite coverage bitmask — collision detection
    ( Vec u ) lineborder  // per-raster-line border colour — for raster splits
    ( Vec u ) linebg  // per-raster-line background colour
    ( Vec i ) audio  // sample ring: low16 = L, bits16-31 = R (both signed 16)
    ( Vec i ) voices  // SID voice state, see V_ACC and on
    ( Vec u ) disk  // attached 1541 .d64 image (virtual drive 8)
    ( Vec u ) filebuf  // one extracted file (raw PRG bytes)
}

: C64 {
    ( Slice u ) ram
    ( Slice u ) kernal
    ( Slice u ) basic
    ( Slice u ) chargen
    ( Slice u ) color
    ( Slice u ) vicreg
    ( Slice u ) sidreg
    ( Slice u ) kb
    ( Slice u ) fb
    ( Slice u ) fg
    ( Slice u ) sprcov
    ( Slice u ) lineborder
    ( Slice u ) linebg
    ( Slice i ) audio
    ( Slice i ) voices
    ( Slice u ) disk
    ( Slice u ) filebuf
}

// A machine's memory, all zero.
@ c64_memory → C64Mem {
    ^ @ C64Mem {
        ( vec_zeroed [u] 0x10000 )
        ( vec_zeroed [u] 8192 )
        ( vec_zeroed [u] 8192 )
        ( vec_zeroed [u] 4096 )
        ( vec_zeroed [u] 1024 )
        ( vec_zeroed [u] 64 )
        ( vec_zeroed [u] 32 )
        ( vec_zeroed [u] 8 )
        ( vec_zeroed [u] 104448 )
        ( vec_zeroed [u] 104448 )
        ( vec_zeroed [u] 104448 )
        ( vec_zeroed [u] 312 )
        ( vec_zeroed [u] 312 )
        ( vec_zeroed [i] 4096 )
        ( vec_zeroed [i] VOICE_WORDS )
        ( vec_zeroed [u] 196608 )
        ( vec_zeroed [u] 0x10000 )
    }
}

@ c64_on C64Mem mem → C64 {
    ^ @ C64 {
        ( slice_from_vec [u] . mem ram )
        ( slice_from_vec [u] . mem kernal )
        ( slice_from_vec [u] . mem basic )
        ( slice_from_vec [u] . mem chargen )
        ( slice_from_vec [u] . mem color )
        ( slice_from_vec [u] . mem vicreg )
        ( slice_from_vec [u] . mem sidreg )
        ( slice_from_vec [u] . mem kb )
        ( slice_from_vec [u] . mem fb )
        ( slice_from_vec [u] . mem fg )
        ( slice_from_vec [u] . mem sprcov )
        ( slice_from_vec [u] . mem lineborder )
        ( slice_from_vec [u] . mem linebg )
        ( slice_from_vec [i] . mem audio )
        ( slice_from_vec [i] . mem voices )
        ( slice_from_vec [u] . mem disk )
        ( slice_from_vec [u] . mem filebuf )
    }
}

inline @ at ( Slice u ) v i k → i { ^ # i ( slice_at [u] v k ) }

inline @ put ( Slice u ) v i k i x → v { ( slice_put [u] v k # u x ) }

: ~ i g_banked 0  // 0 = flat RAM (CPU test); 1 = full C64 PLA map
: ~ i g_p01_ddr 0  // $0000 CPU-port data-direction register
: ~ i g_p01_data 0  // $0001 CPU-port data latch (banking bits 0-2)

// Flat-RAM access (the byte under any ROM is always RAM).
@ ram_rd inout C64 m i a → i { ^ ( slice_byte . m ram & a 0xFFFF ) }

@ ram_wr inout C64 m i a i val → v { ( put . m ram & a 0xFFFF val ) }

// The $0001 read: output bits return the latch, input bits float high.
@ port01_read → i { ^ & | & g_p01_data g_p01_ddr & ^^ g_p01_ddr 0xFF 0xFF 0xFF }

@ bank_loram → i { ^ & ( port01_read ) 1 }  // BASIC ROM enable
@ bank_hiram → i { ^ & >> ( port01_read ) 1 1 }  // KERNAL ROM enable
@ bank_charen → i { ^ & >> ( port01_read ) 2 1 }  // I/O (1) vs CHARGEN (0)

// $D000-$DFFF mode: 0 = RAM, 1 = CHARGEN ROM, 2 = I/O.
@ io_mode → i {
    : i any | ( bank_loram ) ( bank_hiram )
    ? == any 0 { ^ 0 } {}
    ? != ( bank_charen ) 0 { ^ 2 } {}
    ^ 1
}

@ rd8 inout C64 m i addr → i {
    : i a & addr 0xFFFF
    ? == g_banked 0 { ^ ( ram_rd m a ) } {}
    ? == a 0x0000 { ^ g_p01_ddr } {}
    ? == a 0x0001 { ^ ( port01_read ) } {}
    ? & >= a 0xA000 < a 0xC000 {  // BASIC ROM / RAM
        ? & != ( bank_loram ) 0 != ( bank_hiram ) 0 { ^ ( slice_byte . m basic - a 0xA000 ) } {}
        ^ ( ram_rd m a )
    } {}
    ? & >= a 0xD000 < a 0xE000 {  // I/O / CHARGEN / RAM
        ?? ( io_mode ) {
            0 → ^ ( ram_rd m a )
            1 → ^ ( slice_byte . m chargen - a 0xD000 )
            _ → ^ ( io_read m a )
        }
    } {}
    ? >= a 0xE000 {  // KERNAL ROM / RAM
        ? != ( bank_hiram ) 0 { ^ ( slice_byte . m kernal - a 0xE000 ) } {}
        ^ ( ram_rd m a )
    } {}
    ^ ( ram_rd m a )
}

@ wr8 inout C64 m i addr i val → v {
    : i a & addr 0xFFFF
    : i b & val 0xFF
    ? == g_banked 0 { ( ram_wr m a b ) ^ v } {}
    ? == a 0x0000 { = g_p01_ddr b ^ v } {}
    ? == a 0x0001 { = g_p01_data b ^ v } {}
    ? & >= a 0xD000 < a 0xE000 {  // I/O writes hit chips
        ? == ( io_mode ) 2 { ( io_write m a b ) ^ v } {}
    } {}
    ( ram_wr m a b )  // RAM under any ROM
}

@ rd16 inout C64 m i addr → i { ^ | ( rd8 m addr ) << ( rd8 m & + addr 1 0xFFFF ) 8 }

@ fetch8 inout C64 m → i { : i v ( rd8 m pc ) = pc & + pc 1 0xFFFF ^ v }

@ fetch16 inout C64 m → i { : i v ( rd16 m pc ) = pc & + pc 2 0xFFFF ^ v }

// ── Status flags (each accessor returns 0/1; setters take any cond) ──
@ p_c → i { ^ & rp 1 }

@ p_z → i { ^ ? != 0 & rp 0x02 1 0 }

@ p_i → i { ^ ? != 0 & rp 0x04 1 0 }

@ p_d → i { ^ ? != 0 & rp 0x08 1 0 }

@ p_v → i { ^ ? != 0 & rp 0x40 1 0 }

@ p_n → i { ^ ? != 0 & rp 0x80 1 0 }

// Set/clear the bit `mask` according to whether `cond` is nonzero.
@ pset i mask i cond → v { = rp ? != cond 0 | rp mask & rp & ^^ mask 0xFF 0xFF }

@ set_c i b → v { ( pset 0x01 b ) }

@ set_z i b → v { ( pset 0x02 b ) }

@ set_i i b → v { ( pset 0x04 b ) }

@ set_d i b → v { ( pset 0x08 b ) }

@ set_v i b → v { ( pset 0x40 b ) }

@ set_n i b → v { ( pset 0x80 b ) }

// Set Z and N from an 8-bit result.
@ set_zn i v → v {
    : i b & v 0xFF
    = rp | | & rp 0x7D ? == b 0 0x02 0 & b 0x80
}

// ── Stack ───────────────────────────────────────────────────────────
@ push8 inout C64 m i v → v { ( wr8 m | 0x100 sp & v 0xFF ) = sp & - sp 1 0xFF }

@ pull8 inout C64 m → i { = sp & + sp 1 0xFF ^ ( rd8 m | 0x100 sp ) }

@ push16 inout C64 m i v → v { ( push8 m & >> v 8 0xFF ) ( push8 m & v 0xFF ) }

@ pull16 inout C64 m → i { : i lo ( pull8 m ) : i hi ( pull8 m ) ^ | lo << hi 8 }

// ── Addressing modes (each returns the effective address) ───────────
@ a_zp inout C64 m → i { ^ ( fetch8 m ) }

@ a_zpx inout C64 m → i { ^ & + ( fetch8 m ) rx 0xFF }

@ a_zpy inout C64 m → i { ^ & + ( fetch8 m ) ry 0xFF }

@ a_abs inout C64 m → i { ^ ( fetch16 m ) }

@ a_absx inout C64 m → i { ^ & + ( fetch16 m ) rx 0xFFFF }

@ a_absy inout C64 m → i { ^ & + ( fetch16 m ) ry 0xFFFF }
// ($nn,X): zero-page pointer at (nn+X)&0xFF, read with zero-page wrap.
@ a_indx inout C64 m → i {
    : i z & + ( fetch8 m ) rx 0xFF
    ^ | ( rd8 m z ) << ( rd8 m & + z 1 0xFF ) 8
}
// ($nn),Y: pointer at nn (zero-page wrap), then add Y.
@ a_indy inout C64 m → i {
    : i z ( fetch8 m )
    : i base | ( rd8 m z ) << ( rd8 m & + z 1 0xFF ) 8
    ^ & + base ry 0xFFFF
}
// JMP ($nnnn) indirect — reproduces the NMOS page-wrap bug: the high
// byte is fetched from the same page when the pointer is on a $xxFF.
@ a_ind inout C64 m → i {
    : i p ( fetch16 m )
    : i lo ( rd8 m p )
    : i hi ( rd8 m | & p 0xFF00 & + p 1 0xFF )
    ^ | lo << hi 8
}

// ── Loads / stores ──────────────────────────────────────────────────
@ op_lda inout C64 m i a → v { : i v ( rd8 m a ) = ra v ( set_zn v ) }

@ op_ldx inout C64 m i a → v { : i v ( rd8 m a ) = rx v ( set_zn v ) }

@ op_ldy inout C64 m i a → v { : i v ( rd8 m a ) = ry v ( set_zn v ) }

@ op_sta inout C64 m i a → v { ( wr8 m a ra ) }

@ op_stx inout C64 m i a → v { ( wr8 m a rx ) }

@ op_sty inout C64 m i a → v { ( wr8 m a ry ) }

// ── Logic ───────────────────────────────────────────────────────────
@ op_and i v → v { = ra & ra v ( set_zn ra ) }

@ op_ora i v → v { = ra & | ra v 0xFF ( set_zn ra ) }

@ op_eor i v → v { = ra & ^^ ra v 0xFF ( set_zn ra ) }

@ op_bit i v → v {
    ( set_z ? == & ra v 0 1 0 )
    ( set_n & v 0x80 )
    ( set_v & v 0x40 )
}

// ── Compares ────────────────────────────────────────────────────────
@ op_cmp i reg i v → v {
    ( set_c ? >= reg v 1 0 )
    ( set_zn & - reg v 0xFF )
}

// ── ADC / SBC (binary + NMOS decimal mode) ──────────────────────────
// Decimal ADC follows the canonical NMOS pseudocode (6502.org Appendix
// A): the decimal correction produces the accumulator and carry, while N
// and V come from the signed intermediate and Z from the binary sum.
@ op_adc i v → v {
    : i a ra
    : i c ( p_c )
    ? != ( p_d ) 0 {
        : ~ i al + + & a 0x0F & v 0x0F c
        ? >= al 0x0A { = al + & + al 0x06 0x0F 0x10 } {}
        : i ah + + & a 0xF0 & v 0xF0 al
        ( set_z ? == & + + a v c 0xFF 0 1 0 )
        ( set_n & ah 0x80 )
        ( set_v & & ^^ ^^ a v 0xFF & ^^ a ah 0xFF 0x80 )
        : ~ i r ah
        ? >= r 0xA0 { = r + r 0x60 } {}
        ( set_c ? >= r 0x100 1 0 )
        = ra & r 0xFF
    } {
        : i r + + a v c
        ( set_v & & ^^ ^^ a v 0xFF & ^^ a r 0xFF 0x80 )
        ( set_c ? > r 0xFF 1 0 )
        = ra & r 0xFF
        ( set_zn ra )
    }
}
// SBC: flags come from the binary subtraction regardless of mode; only
// the accumulator differs in decimal mode (NMOS behaviour).
@ op_sbc i v → v {
    : i a ra
    : i c ( p_c )
    : i bin - - a v - 1 c  // a - v - (1-C)
    ( set_v & & ^^ a v ^^ a & bin 0xFF 0x80 )
    ( set_c ? >= bin 0 1 0 )
    ( set_zn & bin 0xFF )
    ? != ( p_d ) 0 {
        : ~ i al - - & a 0x0F & v 0x0F - 1 c
        ? < al 0 { = al - & - al 0x06 0x0F 0x10 } {}
        : ~ i ah + - & a 0xF0 & v 0xF0 al  // (A&F0) - (B&F0) + AL
        ? < ah 0 { = ah - ah 0x60 } {}
        = ra & ah 0xFF
    } {
        = ra & bin 0xFF
    }
}

// ── Increment / decrement ───────────────────────────────────────────
@ op_inc inout C64 m i a → v { : i r & + ( rd8 m a ) 1 0xFF ( wr8 m a r ) ( set_zn r ) }

@ op_dec inout C64 m i a → v { : i r & - ( rd8 m a ) 1 0xFF ( wr8 m a r ) ( set_zn r ) }

// ── Shifts / rotates (value-in, value-out; flags set here) ──────────
@ sh_asl i v → i { ( set_c & v 0x80 ) : i r & << v 1 0xFF ( set_zn r ) ^ r }

@ sh_lsr i v → i { ( set_c & v 1 ) : i r & >> v 1 0x7F ( set_zn r ) ^ r }

@ sh_rol i v → i { : i c ( p_c ) ( set_c & v 0x80 ) : i r & | << v 1 c 0xFF ( set_zn r ) ^ r }

@ sh_ror i v → i { : i c ( p_c ) ( set_c & v 1 ) : i r & | >> v 1 << c 7 0xFF ( set_zn r ) ^ r }

// Read-modify-write a memory cell through a shift op selector.
//   0 ASL  1 LSR  2 ROL  3 ROR
@ rmw inout C64 m i sel i a → v {
    : i v ( rd8 m a )
    : ~ i r 0
    ?? sel {
        0 → = r ( sh_asl v )
        1 → = r ( sh_lsr v )
        2 → = r ( sh_rol v )
        3 → = r ( sh_ror v )
        _ → {}
    }
    ( wr8 m a r )
}

// ── Branches (relative, signed offset) ──────────────────────────────
@ branch inout C64 m b cond → v {
    : i off ( fetch8 m )
    : i rel ? >= off 0x80 - off 256 off
    ? cond { = pc & + pc rel 0xFFFF } {}
}

// ── Reset / NMI / IRQ vectors ───────────────────────────────────────
@ cpu_reset inout C64 m → v {
    = ra 0 = rx 0 = ry 0
    = sp 0xFD
    = rp 0x24
    = pc ( rd16 m 0xFFFC )
    = g_cycles 0
}

@ cpu_set_pc i v → v { = pc & v 0xFFFF }

@ cpu_pc → i { ^ pc }

// Put an image into the RAM at `base`, wrapping at 64 KiB.
@ mem_load inout C64 m ( Slice u ) src i base → v {
    : i n ( slice_len [u] src )
    : ~ i i 0
    ~ < i n { ( ram_wr m + base i ( slice_byte src i ) ) = i + i 1 }
}

// ── Single instruction step ─────────────────────────────────────────
// Fetch + decode + execute one instruction; returns the T-cycles used.
// A "trap" (the test ROM's pass/fail self-loop, e.g. `JMP *`) leaves PC
// unchanged — the caller detects pc_before == pc_after.
@ step inout C64 m → i {
    : i op ( fetch8 m )
    : ~ i cyc 2
    ?? op {
        // ── LDA ──
        0xA9 → { ( op_lda m pc ) = pc & + pc 1 0xFFFF }  // immediate
        0xA5 → { ( op_lda m ( a_zp m ) ) = cyc 3 }
        0xB5 → { ( op_lda m ( a_zpx m ) ) = cyc 4 }
        0xAD → { ( op_lda m ( a_abs m ) ) = cyc 4 }
        0xBD → { ( op_lda m ( a_absx m ) ) = cyc 4 }
        0xB9 → { ( op_lda m ( a_absy m ) ) = cyc 4 }
        0xA1 → { ( op_lda m ( a_indx m ) ) = cyc 6 }
        0xB1 → { ( op_lda m ( a_indy m ) ) = cyc 5 }
        // ── LDX ──
        0xA2 → { ( op_ldx m pc ) = pc & + pc 1 0xFFFF }
        0xA6 → { ( op_ldx m ( a_zp m ) ) = cyc 3 }
        0xB6 → { ( op_ldx m ( a_zpy m ) ) = cyc 4 }
        0xAE → { ( op_ldx m ( a_abs m ) ) = cyc 4 }
        0xBE → { ( op_ldx m ( a_absy m ) ) = cyc 4 }
        // ── LDY ──
        0xA0 → { ( op_ldy m pc ) = pc & + pc 1 0xFFFF }
        0xA4 → { ( op_ldy m ( a_zp m ) ) = cyc 3 }
        0xB4 → { ( op_ldy m ( a_zpx m ) ) = cyc 4 }
        0xAC → { ( op_ldy m ( a_abs m ) ) = cyc 4 }
        0xBC → { ( op_ldy m ( a_absx m ) ) = cyc 4 }
        // ── STA ──
        0x85 → { ( op_sta m ( a_zp m ) ) = cyc 3 }
        0x95 → { ( op_sta m ( a_zpx m ) ) = cyc 4 }
        0x8D → { ( op_sta m ( a_abs m ) ) = cyc 4 }
        0x9D → { ( op_sta m ( a_absx m ) ) = cyc 5 }
        0x99 → { ( op_sta m ( a_absy m ) ) = cyc 5 }
        0x81 → { ( op_sta m ( a_indx m ) ) = cyc 6 }
        0x91 → { ( op_sta m ( a_indy m ) ) = cyc 6 }
        // ── STX / STY ──
        0x86 → { ( op_stx m ( a_zp m ) ) = cyc 3 }
        0x96 → { ( op_stx m ( a_zpy m ) ) = cyc 4 }
        0x8E → { ( op_stx m ( a_abs m ) ) = cyc 4 }
        0x84 → { ( op_sty m ( a_zp m ) ) = cyc 3 }
        0x94 → { ( op_sty m ( a_zpx m ) ) = cyc 4 }
        0x8C → { ( op_sty m ( a_abs m ) ) = cyc 4 }

        // ── Transfers ──
        0xAA → { = rx ra ( set_zn rx ) }  // TAX
        0xA8 → { = ry ra ( set_zn ry ) }  // TAY
        0xBA → { = rx sp ( set_zn rx ) }  // TSX
        0x8A → { = ra rx ( set_zn ra ) }  // TXA
        0x9A → { = sp rx }  // TXS (no flags)
        0x98 → { = ra ry ( set_zn ra ) }  // TYA

        // ── Stack ──
        0x48 → { ( push8 m ra ) = cyc 3 }  // PHA
        0x08 → { ( push8 m | rp 0x30 ) = cyc 3 }  // PHP (B+U set)
        0x68 → { = ra ( pull8 m ) ( set_zn ra ) = cyc 4 }  // PLA
        0x28 → { = rp | & ( pull8 m ) 0xEF 0x20 = cyc 4 }  // PLP (clear B, set U)

        // ── Logic (immediate then the addressing variants) ──
        0x29 → { ( op_and ( fetch8 m ) ) }
        0x25 → { ( op_and ( rd8 m ( a_zp m ) ) ) = cyc 3 }
        0x35 → { ( op_and ( rd8 m ( a_zpx m ) ) ) = cyc 4 }
        0x2D → { ( op_and ( rd8 m ( a_abs m ) ) ) = cyc 4 }
        0x3D → { ( op_and ( rd8 m ( a_absx m ) ) ) = cyc 4 }
        0x39 → { ( op_and ( rd8 m ( a_absy m ) ) ) = cyc 4 }
        0x21 → { ( op_and ( rd8 m ( a_indx m ) ) ) = cyc 6 }
        0x31 → { ( op_and ( rd8 m ( a_indy m ) ) ) = cyc 5 }
        0x09 → { ( op_ora ( fetch8 m ) ) }
        0x05 → { ( op_ora ( rd8 m ( a_zp m ) ) ) = cyc 3 }
        0x15 → { ( op_ora ( rd8 m ( a_zpx m ) ) ) = cyc 4 }
        0x0D → { ( op_ora ( rd8 m ( a_abs m ) ) ) = cyc 4 }
        0x1D → { ( op_ora ( rd8 m ( a_absx m ) ) ) = cyc 4 }
        0x19 → { ( op_ora ( rd8 m ( a_absy m ) ) ) = cyc 4 }
        0x01 → { ( op_ora ( rd8 m ( a_indx m ) ) ) = cyc 6 }
        0x11 → { ( op_ora ( rd8 m ( a_indy m ) ) ) = cyc 5 }
        0x49 → { ( op_eor ( fetch8 m ) ) }
        0x45 → { ( op_eor ( rd8 m ( a_zp m ) ) ) = cyc 3 }
        0x55 → { ( op_eor ( rd8 m ( a_zpx m ) ) ) = cyc 4 }
        0x4D → { ( op_eor ( rd8 m ( a_abs m ) ) ) = cyc 4 }
        0x5D → { ( op_eor ( rd8 m ( a_absx m ) ) ) = cyc 4 }
        0x59 → { ( op_eor ( rd8 m ( a_absy m ) ) ) = cyc 4 }
        0x41 → { ( op_eor ( rd8 m ( a_indx m ) ) ) = cyc 6 }
        0x51 → { ( op_eor ( rd8 m ( a_indy m ) ) ) = cyc 5 }
        0x24 → { ( op_bit ( rd8 m ( a_zp m ) ) ) = cyc 3 }
        0x2C → { ( op_bit ( rd8 m ( a_abs m ) ) ) = cyc 4 }

        // ── ADC ──
        0x69 → { ( op_adc ( fetch8 m ) ) }
        0x65 → { ( op_adc ( rd8 m ( a_zp m ) ) ) = cyc 3 }
        0x75 → { ( op_adc ( rd8 m ( a_zpx m ) ) ) = cyc 4 }
        0x6D → { ( op_adc ( rd8 m ( a_abs m ) ) ) = cyc 4 }
        0x7D → { ( op_adc ( rd8 m ( a_absx m ) ) ) = cyc 4 }
        0x79 → { ( op_adc ( rd8 m ( a_absy m ) ) ) = cyc 4 }
        0x61 → { ( op_adc ( rd8 m ( a_indx m ) ) ) = cyc 6 }
        0x71 → { ( op_adc ( rd8 m ( a_indy m ) ) ) = cyc 5 }
        // ── SBC ──
        0xE9 → { ( op_sbc ( fetch8 m ) ) }
        0xE5 → { ( op_sbc ( rd8 m ( a_zp m ) ) ) = cyc 3 }
        0xF5 → { ( op_sbc ( rd8 m ( a_zpx m ) ) ) = cyc 4 }
        0xED → { ( op_sbc ( rd8 m ( a_abs m ) ) ) = cyc 4 }
        0xFD → { ( op_sbc ( rd8 m ( a_absx m ) ) ) = cyc 4 }
        0xF9 → { ( op_sbc ( rd8 m ( a_absy m ) ) ) = cyc 4 }
        0xE1 → { ( op_sbc ( rd8 m ( a_indx m ) ) ) = cyc 6 }
        0xF1 → { ( op_sbc ( rd8 m ( a_indy m ) ) ) = cyc 5 }

        // ── CMP / CPX / CPY ──
        0xC9 → { ( op_cmp ra ( fetch8 m ) ) }
        0xC5 → { ( op_cmp ra ( rd8 m ( a_zp m ) ) ) = cyc 3 }
        0xD5 → { ( op_cmp ra ( rd8 m ( a_zpx m ) ) ) = cyc 4 }
        0xCD → { ( op_cmp ra ( rd8 m ( a_abs m ) ) ) = cyc 4 }
        0xDD → { ( op_cmp ra ( rd8 m ( a_absx m ) ) ) = cyc 4 }
        0xD9 → { ( op_cmp ra ( rd8 m ( a_absy m ) ) ) = cyc 4 }
        0xC1 → { ( op_cmp ra ( rd8 m ( a_indx m ) ) ) = cyc 6 }
        0xD1 → { ( op_cmp ra ( rd8 m ( a_indy m ) ) ) = cyc 5 }
        0xE0 → { ( op_cmp rx ( fetch8 m ) ) }
        0xE4 → { ( op_cmp rx ( rd8 m ( a_zp m ) ) ) = cyc 3 }
        0xEC → { ( op_cmp rx ( rd8 m ( a_abs m ) ) ) = cyc 4 }
        0xC0 → { ( op_cmp ry ( fetch8 m ) ) }
        0xC4 → { ( op_cmp ry ( rd8 m ( a_zp m ) ) ) = cyc 3 }
        0xCC → { ( op_cmp ry ( rd8 m ( a_abs m ) ) ) = cyc 4 }

        // ── INC / DEC memory ──
        0xE6 → { ( op_inc m ( a_zp m ) ) = cyc 5 }
        0xF6 → { ( op_inc m ( a_zpx m ) ) = cyc 6 }
        0xEE → { ( op_inc m ( a_abs m ) ) = cyc 6 }
        0xFE → { ( op_inc m ( a_absx m ) ) = cyc 7 }
        0xC6 → { ( op_dec m ( a_zp m ) ) = cyc 5 }
        0xD6 → { ( op_dec m ( a_zpx m ) ) = cyc 6 }
        0xCE → { ( op_dec m ( a_abs m ) ) = cyc 6 }
        0xDE → { ( op_dec m ( a_absx m ) ) = cyc 7 }
        // ── INX/INY/DEX/DEY ──
        0xE8 → { = rx & + rx 1 0xFF ( set_zn rx ) }  // INX
        0xC8 → { = ry & + ry 1 0xFF ( set_zn ry ) }  // INY
        0xCA → { = rx & - rx 1 0xFF ( set_zn rx ) }  // DEX
        0x88 → { = ry & - ry 1 0xFF ( set_zn ry ) }  // DEY

        // ── Shifts / rotates ──
        0x0A → { = ra ( sh_asl ra ) }  // ASL A
        0x06 → { ( rmw m 0 ( a_zp m ) ) = cyc 5 }
        0x16 → { ( rmw m 0 ( a_zpx m ) ) = cyc 6 }
        0x0E → { ( rmw m 0 ( a_abs m ) ) = cyc 6 }
        0x1E → { ( rmw m 0 ( a_absx m ) ) = cyc 7 }
        0x4A → { = ra ( sh_lsr ra ) }  // LSR A
        0x46 → { ( rmw m 1 ( a_zp m ) ) = cyc 5 }
        0x56 → { ( rmw m 1 ( a_zpx m ) ) = cyc 6 }
        0x4E → { ( rmw m 1 ( a_abs m ) ) = cyc 6 }
        0x5E → { ( rmw m 1 ( a_absx m ) ) = cyc 7 }
        0x2A → { = ra ( sh_rol ra ) }  // ROL A
        0x26 → { ( rmw m 2 ( a_zp m ) ) = cyc 5 }
        0x36 → { ( rmw m 2 ( a_zpx m ) ) = cyc 6 }
        0x2E → { ( rmw m 2 ( a_abs m ) ) = cyc 6 }
        0x3E → { ( rmw m 2 ( a_absx m ) ) = cyc 7 }
        0x6A → { = ra ( sh_ror ra ) }  // ROR A
        0x66 → { ( rmw m 3 ( a_zp m ) ) = cyc 5 }
        0x76 → { ( rmw m 3 ( a_zpx m ) ) = cyc 6 }
        0x6E → { ( rmw m 3 ( a_abs m ) ) = cyc 6 }
        0x7E → { ( rmw m 3 ( a_absx m ) ) = cyc 7 }

        // ── Jumps / calls / returns ──
        0x4C → { = pc ( a_abs m ) = cyc 3 }  // JMP abs
        0x6C → { = pc ( a_ind m ) = cyc 5 }  // JMP (ind)
        0x20 → {  // JSR abs
            : i target ( fetch16 m )
            ( push16 m & - pc 1 0xFFFF )
            = pc target = cyc 6
        }
        0x60 → { = pc & + ( pull16 m ) 1 0xFFFF = cyc 6 }  // RTS
        0x40 → {  // RTI
            = rp | & ( pull8 m ) 0xEF 0x20
            = pc ( pull16 m ) = cyc 6
        }
        0x00 → {  // BRK
            = pc & + pc 1 0xFFFF
            ( push16 m pc )
            ( push8 m | rp 0x30 )
            ( set_i 1 )
            = pc ( rd16 m 0xFFFE ) = cyc 7
        }

        // ── Branches ──
        0x90 → { ( branch m == ( p_c ) 0 ) }  // BCC
        0xB0 → { ( branch m != ( p_c ) 0 ) }  // BCS
        0xD0 → { ( branch m == ( p_z ) 0 ) }  // BNE
        0xF0 → { ( branch m != ( p_z ) 0 ) }  // BEQ
        0x10 → { ( branch m == ( p_n ) 0 ) }  // BPL
        0x30 → { ( branch m != ( p_n ) 0 ) }  // BMI
        0x50 → { ( branch m == ( p_v ) 0 ) }  // BVC
        0x70 → { ( branch m != ( p_v ) 0 ) }  // BVS

        // ── Flag ops ──
        0x18 → { ( set_c 0 ) }  // CLC
        0x38 → { ( set_c 1 ) }  // SEC
        0x58 → { ( set_i 0 ) }  // CLI
        0x78 → { ( set_i 1 ) }  // SEI
        0xD8 → { ( set_d 0 ) }  // CLD
        0xF8 → { ( set_d 1 ) }  // SED
        0xB8 → { ( set_v 0 ) }  // CLV

        0xEA → {}  // NOP
        _ → ( bad_op op )
    }
    = g_cycles + g_cycles cyc
    ^ cyc
}

@ bad_op i op → v {
    ( nurl_print `\nUNIMPLEMENTED opcode 0x` )
    ( nurl_print ( nurl_str_int op ) )
    ( nurl_print ` at pc=` ) ( nurl_print ( nurl_str_int pc ) ) ( nurl_print `\n` )
}

// ════════════════════════════════════════════════════════════════════
//  C64 machine layer — VIC-II, CIA1, colour RAM, interrupts, boot.
//  Built on the same rd8/wr8 the CPU already uses; flips on when the
//  KERNAL/BASIC/CHARGEN ROMs are loaded (g_banked = 1).
// ════════════════════════════════════════════════════════════════════

// ── I/O register files + video timing ───────────────────────────────
: ~ i g_coll_ss 0  // sprite-sprite collisions this frame ($D01E)
: ~ i g_coll_sb 0  // sprite-background collisions this frame ($D01F)
: ~ i g_raster 0  // current raster line 0..311 (PAL)
: ~ i g_rasdot 0  // cycle within the current raster line
: ~ i g_frames 0  // completed video frames

// ── CIA1 (keyboard + the jiffy-IRQ timer) ───────────────────────────
: ~ i c1_pra 0xFF  // port A (keyboard column select, joystick #2)
: ~ i c1_prb 0xFF  // port B (keyboard rows, joystick #1)
: ~ i c1_ddra 0 : ~ i c1_ddrb 0
: ~ i c1_ta 0xFFFF  // Timer A counter
: ~ i c1_tb 0xFFFF  // Timer B counter
: ~ i c1_ta_lo 0 : ~ i c1_ta_hi 0 : ~ i c1_tb_lo 0 : ~ i c1_tb_hi 0
: ~ i c1_cra 0 : ~ i c1_crb 0
: ~ i c1_icr 0  // interrupt pending flags (bit0 TA, bit1 TB)
: ~ i c1_imask 0  // enabled-interrupt mask

// ── CIA2 (VIC bank select + serial bus; its IRQ output is the NMI) ──
: ~ i c2_pra 0x17  // port A (bits 0-1 = inverted VIC bank, serial bus)
: ~ i c2_prb 0xFF
: ~ i c2_ddra 0x3F : ~ i c2_ddrb 0
: ~ i c2_ta 0xFFFF : ~ i c2_tb 0xFFFF
: ~ i c2_ta_lo 0 : ~ i c2_ta_hi 0 : ~ i c2_tb_lo 0 : ~ i c2_tb_hi 0
: ~ i c2_cra 0 : ~ i c2_crb 0
: ~ i c2_icr 0 : ~ i c2_imask 0
: ~ i g_restore 0  // RESTORE key held (wired straight to the NMI line)
: ~ i g_nmi_prev 0  // previous NMI-line level (NMI is edge-triggered)

@ vreg inout C64 m i r → i { ^ ( at . m vicreg & r 0x3F ) }

@ cia2_pra → i { ^ c2_pra }

// ── Keyboard matrix read (port B) ───────────────────────────────────
@ kb_read inout C64 m → i {
    : ~ i res 0xFF
    : ~ i col 0
    ~ < col 8 {
        ? == 0 & c1_pra << 1 col { = res & res ^^ ( at . m kb col ) 0xFF } {}
        = col + col 1
    }
    ^ res
}

// ── CIA1 register access ────────────────────────────────────────────
@ cia1_read inout C64 m i reg → i {
    ?? reg {
        0x00 → ^ c1_pra
        0x01 → ^ ( kb_read m )
        0x02 → ^ c1_ddra
        0x03 → ^ c1_ddrb
        0x04 → ^ & c1_ta 0xFF
        0x05 → ^ & >> c1_ta 8 0xFF
        0x06 → ^ & c1_tb 0xFF
        0x07 → ^ & >> c1_tb 8 0xFF
        0x0D → {
            : ~ i vv c1_icr
            ? != 0 & & c1_icr c1_imask 0x1F { = vv | vv 0x80 } {}
            = c1_icr 0
            ^ vv
        }
        0x0E → ^ c1_cra
        0x0F → ^ c1_crb
        _ → ^ 0
    }
}

@ cia1_write i reg i b → v {
    ?? reg {
        0x00 → = c1_pra b
        0x01 → = c1_prb b
        0x02 → = c1_ddra b
        0x03 → = c1_ddrb b
        0x04 → = c1_ta_lo b
        0x05 → = c1_ta_hi b
        0x06 → = c1_tb_lo b
        0x07 → = c1_tb_hi b
        0x0D → { ? != 0 & b 0x80 { = c1_imask | c1_imask & b 0x1F } { = c1_imask & c1_imask & ^^ b 0xFF 0x1F } }
        0x0E → { = c1_cra b ? != 0 & b 0x10 { = c1_ta | c1_ta_lo << c1_ta_hi 8 } {} }
        0x0F → { = c1_crb b ? != 0 & b 0x10 { = c1_tb | c1_tb_lo << c1_tb_hi 8 } {} }
        _ → {}
    }
}
// Count Timer A (and B) down by `cyc` phi2 cycles; underflow → IRQ flag.
@ cia1_tick i cyc → v {
    ? & != 0 & c1_cra 1 == 0 & c1_cra 0x20 {
        ? >= c1_ta cyc { = c1_ta - c1_ta cyc } {
            = c1_icr | c1_icr 1
            : i over - cyc c1_ta
            : i latch | c1_ta_lo << c1_ta_hi 8
            = c1_ta & - latch over 0xFFFF
            ? != 0 & c1_cra 8 { = c1_cra & c1_cra 0xFE } {}
        }
    } {}
    ? & != 0 & c1_crb 1 == 0 & c1_crb 0x60 {
        ? >= c1_tb cyc { = c1_tb - c1_tb cyc } {
            = c1_icr | c1_icr 2
            : i over - cyc c1_tb
            : i latch | c1_tb_lo << c1_tb_hi 8
            = c1_tb & - latch over 0xFFFF
            ? != 0 & c1_crb 8 { = c1_crb & c1_crb 0xFE } {}
        }
    } {}
}

@ cia1_irq → i { ^ ? != 0 & & c1_icr c1_imask 0x1F 1 0 }

// ── CIA2 register access (same shape as CIA1; output drives the NMI) ──
@ cia2_read i reg → i {
    ?? reg {
        0x00 → ^ c2_pra
        0x01 → ^ c2_prb
        0x02 → ^ c2_ddra
        0x03 → ^ c2_ddrb
        0x04 → ^ & c2_ta 0xFF
        0x05 → ^ & >> c2_ta 8 0xFF
        0x06 → ^ & c2_tb 0xFF
        0x07 → ^ & >> c2_tb 8 0xFF
        0x0D → { : ~ i vv c2_icr ? != 0 & & c2_icr c2_imask 0x1F { = vv | vv 0x80 } {} = c2_icr 0 ^ vv }
        0x0E → ^ c2_cra
        0x0F → ^ c2_crb
        _ → ^ 0
    }
}

@ cia2_write i reg i b → v {
    ?? reg {
        0x00 → = c2_pra b
        0x01 → = c2_prb b
        0x02 → = c2_ddra b
        0x03 → = c2_ddrb b
        0x04 → = c2_ta_lo b
        0x05 → = c2_ta_hi b
        0x06 → = c2_tb_lo b
        0x07 → = c2_tb_hi b
        0x0D → { ? != 0 & b 0x80 { = c2_imask | c2_imask & b 0x1F } { = c2_imask & c2_imask & ^^ b 0xFF 0x1F } }
        0x0E → { = c2_cra b ? != 0 & b 0x10 { = c2_ta | c2_ta_lo << c2_ta_hi 8 } {} }
        0x0F → { = c2_crb b ? != 0 & b 0x10 { = c2_tb | c2_tb_lo << c2_tb_hi 8 } {} }
        _ → {}
    }
}

@ cia2_tick i cyc → v {
    ? & != 0 & c2_cra 1 == 0 & c2_cra 0x20 {
        ? >= c2_ta cyc { = c2_ta - c2_ta cyc } {
            = c2_icr | c2_icr 1
            : i over - cyc c2_ta
            : i latch | c2_ta_lo << c2_ta_hi 8
            = c2_ta & - latch over 0xFFFF
            ? != 0 & c2_cra 8 { = c2_cra & c2_cra 0xFE } {}
        }
    } {}
    ? & != 0 & c2_crb 1 == 0 & c2_crb 0x60 {
        ? >= c2_tb cyc { = c2_tb - c2_tb cyc } {
            = c2_icr | c2_icr 2
            : i over - cyc c2_tb
            : i latch | c2_tb_lo << c2_tb_hi 8
            = c2_tb & - latch over 0xFFFF
            ? != 0 & c2_crb 8 { = c2_crb & c2_crb 0xFE } {}
        }
    } {}
}
// CIA2's interrupt output is wired to /NMI; RESTORE is wired there too.
@ cia2_nmi → i { ^ ? != 0 & & c2_icr c2_imask 0x1F 1 0 }

@ nmi_line → i { ^ ? != 0 | ( cia2_nmi ) g_restore 1 0 }

// ── VIC-II / SID register access ────────────────────────────────────
@ vic_read inout C64 m i reg → i {
    ? == reg 0x11 { ^ | & ( at . m vicreg 0x11 ) 0x7F << & >> g_raster 8 1 7 } {}
    ? == reg 0x12 { ^ & g_raster 0xFF } {}
    ? == reg 0x19 { ^ | | ( at . m vicreg 0x19 ) 0x70 ? != 0 ( vic_irq m ) 0x80 0 } {}  // latch + asserted bit
    ? == reg 0x1A { ^ | ( at . m vicreg 0x1A ) 0xF0 } {}  // unused enable bits read 1
    ? == reg 0x1E { : i cv ( at . m vicreg 0x1E ) ( put . m vicreg 0x1E 0 ) ^ cv } {}  // clear on read
    ? == reg 0x1F { : i cv ( at . m vicreg 0x1F ) ( put . m vicreg 0x1F 0 ) ^ cv } {}
    ? >= reg 0x2F { ^ 0xFF } {}  // unused registers read $FF
    ? >= reg 0x20 { ^ | ( at . m vicreg reg ) 0xF0 } {}  // colour registers: upper nibble 1
    ^ ( at . m vicreg reg )
}
// VIC raster/collision IRQ asserted = any latched source that is enabled.
@ vic_irq inout C64 m → i {
    ^ ? != 0 & & ( at . m vicreg 0x19 ) ( at . m vicreg 0x1A ) 0x0F 1 0
}

@ vic_write inout C64 m i reg i b → v {
    ? == reg 0x19 {
        ( put . m vicreg 0x19 & ( at . m vicreg 0x19 ) ^^ b 0xFF )  // writing 1 acks an IRQ latch bit
    } {
        ( put . m vicreg reg b )
    }
}

@ sid_read inout C64 m i reg → i {
    ? == reg 0x1B { ^ & >> ( peek_acc m 2 ) 16 0xFF } {}  // OSC3 = voice-3 waveform hi byte
    ? == reg 0x1C { ^ & ( peek_env m 2 ) 0xFF } {}  // ENV3 = voice-3 envelope
    ^ ( at . m sidreg reg )
}

@ sid_write inout C64 m i reg i b → v { ( put . m sidreg reg b ) }

// ════════════════════════════════════════════════════════════════════
//  SID (6581) — 3 voices, ADSR envelopes, tri/saw/pulse/noise. Mixed and
//  resampled to 48 kHz into a stereo ring the host drains via Web Audio
//  (the same path as the Game Boy APU). No filter yet.
// ════════════════════════════════════════════════════════════════════
: ~ i g_audio_len 0
: ~ i g_smp_acc 0  // resample accumulator (adds 48000/cycle; emit at 985248)
// The voices' state: three words, one per voice, of each kind.
: i V_ACC 0  // 24-bit phase accumulator
: i V_LFSR 3  // 23-bit noise LFSR
: i V_ENV 6  // envelope value 0..255
: i V_ST 9  // 0 release, 1 attack, 2 decay, 3 sustain
: i V_RC 12  // rate counter
: i V_EC 15  // exponential counter
: i V_GATE 18  // previous gate bit
: i V_WRAP 21  // did the accumulator overflow this tick (hard sync)
: i VOICE_WORDS 24

inline @ voices_of inout C64 m → ( Slice i ) { ^ ( slice_prefix [i] . m voices VOICE_WORDS ) }

: ~ i g_f_lp 0  // SID filter state-variable: low-pass integrator
: ~ i g_f_bp 0  // SID filter state-variable: band-pass integrator
: ~ i g_disk_size 0
: ~ i g_file_track 0
: ~ i g_file_sector 0

@ peek_acc inout C64 m i v → i { ^ ( slice_at [i] . m voices + V_ACC v ) }

@ peek_env inout C64 m i v → i { ^ ( slice_at [i] . m voices + V_ENV v ) }

@ sreg inout C64 m i off → i { ^ ( at . m sidreg off ) }

// ADSR rate-counter period (PAL SID clocks) for rate code 0..15.
@ sid_rate i n → i {
    ?? & n 15 {
        0 → ^ 9 1 → ^ 32 2 → ^ 63 3 → ^ 95
        4 → ^ 149 5 → ^ 220 6 → ^ 267 7 → ^ 313
        8 → ^ 392 9 → ^ 977 10 → ^ 1954 11 → ^ 3126
        12 → ^ 3907 13 → ^ 11720 14 → ^ 19532 _ → ^ 31251
    }
}
// Exponential decay/release: env steps down once per this many rate-ticks.
@ sid_exp i env → i {
    ? >= env 0x5D { ^ 1 } {}
    ? >= env 0x36 { ^ 2 } {}
    ? >= env 0x1A { ^ 4 } {}
    ? >= env 0x0E { ^ 8 } {}
    ? >= env 0x06 { ^ 16 } {}
    ^ 30
}
// 12-bit waveform output for a voice (tri/saw/pulse/noise AND-combined).
@ sid_wave inout C64 m i v → i {
    : ( Slice i ) vs ( voices_of m )
    : ( Slice u ) sid ( slice_prefix [u] . m sidreg 32 )
    : i base * v 7
    : i ctrl ( slice_byte sid + base 4 )
    : i acc ( slice_at [i] vs + V_ACC v )
    : i pw | ( slice_byte sid + base 2 ) << & ( slice_byte sid + base 3 ) 0x0F 8
    : ~ i out 0xFFF
    : ~ i any 0
    ? != 0 & ctrl 0x10 {  // triangle (ring-mod XORs the source MSB)
        : i src ? == v 0 2 - v 1
        : i msb ? != 0 & ctrl 0x04 & ^^ >> acc 23 >> ( slice_at [i] vs + V_ACC src ) 23 1 & >> acc 23 1
        : i t & >> acc 11 0xFFF
        = out & out ? != 0 msb ^^ t 0xFFF t
        = any 1
    } {}
    ? != 0 & ctrl 0x20 { = out & out & >> acc 12 0xFFF = any 1 } {}  // sawtooth
    ? != 0 & ctrl 0x40 { = out & out ? >= & >> acc 12 0xFFF pw 0xFFF 0 = any 1 } {}  // pulse
    ? != 0 & ctrl 0x80 {  // noise
        : i lf ( slice_at [i] vs + V_LFSR v )
        : i n | | | | | | | << & >> lf 22 1 11 << & >> lf 20 1 10 << & >> lf 16 1 9 << & >> lf 13 1 8 << & >> lf 11 1 7 << & >> lf 7 1 6 << & >> lf 4 1 5 << & >> lf 2 1 4
        = out & out & n 0xFFF
        = any 1
    } {}
    ^ ? != 0 any out 0
}

// Emit one mixed stereo sample into the ring. Voices routed through the
// filter ($D417) feed a Chamberlin state-variable filter (fixed-point,
// 1/1024); $D418 selects which of LP/BP/HP reaches the output.
@ sid_emit inout C64 m → v {
    : ( Slice i ) vs ( voices_of m )
    : ( Slice u ) sid ( slice_prefix [u] . m sidreg 32 )
    ? >= g_audio_len ( slice_len [i] . m audio ) { ^ v } {}
    : i master & ( slice_byte sid 0x18 ) 0x0F
    : i v3off & ( slice_byte sid 0x18 ) 0x80
    : i fen ( slice_byte sid 0x17 )  // filter-routing bits (per voice)
    : ~ i dry 0  // voices straight to output
    : ~ i wet 0  // voices into the filter
    : ~ i v 0
    ~ < v 3 {
        ? & == v 2 != 0 v3off {} {
            : i wf ( sid_wave m v )
            : i env ( slice_at [i] vs + V_ENV v )
            : i s / * - wf 2048 env 255
            ? != 0 & fen << 1 v { = wet + wet s } { = dry + dry s }
        }
        = v + v 1
    }
    // State-variable filter on the wet sum.
    : i fc | & ( slice_byte sid 0x15 ) 7 << ( slice_byte sid 0x16 ) 3  // 11-bit cutoff
    : i f ? > * fc 3 3600 900 / * fc 3 4  // f = min(fc*3/4, 900) /1024
    : i res >> ( slice_byte sid 0x17 ) 4
    : i q ? < - 1024 * res 60 120 120 - 1024 * res 60  // q = max(1024-res*60, 120)
    : i hp - - wet g_f_lp / * q g_f_bp 1024
    : i bp + g_f_bp / * f hp 1024
    : i lp + g_f_lp / * f bp 1024
    = g_f_bp bp = g_f_lp lp
    : i mode ( slice_byte sid 0x18 )
    : ~ i fout 0
    ? != 0 & mode 0x10 { = fout + fout lp } {}
    ? != 0 & mode 0x20 { = fout + fout bp } {}
    ? != 0 & mode 0x40 { = fout + fout hp } {}
    : i mix + dry fout
    : ~ i o / * * mix master 4 15  // (mix × master × 4) / 15
    ? > o 32767 { = o 32767 } {}
    ? < o -32767 { = o -32767 } {}
    ( slice_put [i] . m audio g_audio_len | & o 0xFFFF << & o 0xFFFF 16 )
    = g_audio_len + g_audio_len 1
}

// Advance all three voices + envelopes by `cyc` SID clocks, resampling.
@ sid_tick inout C64 m i cyc → v {
    : ( Slice i ) vs ( voices_of m )
    : ( Slice u ) sid ( slice_prefix [u] . m sidreg 32 )
    : ~ i v 0
    ~ < v 3 {
        : i base * v 7
        : i ctrl ( slice_byte sid + base 4 )
        : i gate & ctrl 1
        : i pg ( slice_at [i] vs + V_GATE v )
        ? & != 0 gate == pg 0 { ( slice_put [i] vs + V_ST v 1 ) ( slice_put [i] vs + V_RC v 0 ) } {}  // gate↑ → attack
        ? & == 0 gate != pg 0 { ( slice_put [i] vs + V_ST v 0 ) } {}  // gate↓ → release
        ( slice_put [i] vs + V_GATE v gate )
        // Phase accumulator (TEST bit zeroes it); record any overflow for sync.
        : i freq | ( slice_byte sid base ) << ( slice_byte sid + base 1 ) 8
        ? != 0 & ctrl 0x08 { ( slice_put [i] vs + V_ACC v 0 ) ( slice_put [i] vs + V_WRAP v 0 ) } {
            : i raw + ( slice_at [i] vs + V_ACC v ) * freq cyc
            ( slice_put [i] vs + V_WRAP v ? >= raw 0x1000000 1 0 )
            ( slice_put [i] vs + V_ACC v & raw 0xFFFFFF )
        }
        // Noise LFSR — clock ~ once per bit-19 advance.
        : ~ i nclk & >> * freq cyc 19 63
        ~ > nclk 0 {
            : i lf ( slice_at [i] vs + V_LFSR v )
            : i fb & ^^ >> lf 22 >> lf 17 1
            ( slice_put [i] vs + V_LFSR v & | << lf 1 fb 0x7FFFFF )
            = nclk - nclk 1
        }
        // Envelope.
        : i ad ( slice_byte sid + base 5 )
        : i sr ( slice_byte sid + base 6 )
        : i st ( slice_at [i] vs + V_ST v )
        : i rate ? == st 1 & >> ad 4 0x0F ? == st 2 & ad 0x0F & sr 0x0F
        : i period ( sid_rate rate )
        : ~ i rc + ( slice_at [i] vs + V_RC v ) cyc
        ~ >= rc period {
            = rc - rc period
            : ~ i env ( slice_at [i] vs + V_ENV v )
            : i sustain * & >> sr 4 0x0F 0x11
            ?? st {
                1 → { = env + env 1 ? >= env 255 { = env 255 ( slice_put [i] vs + V_ST v 2 ) } {} ( slice_put [i] vs + V_ENV v env ) }
                _ → {
                    : i target ? == st 0 0 sustain
                    ? > env target {
                        : ~ i ec + ( slice_at [i] vs + V_EC v ) 1
                        ? >= ec ( sid_exp env ) { = ec 0 ( slice_put [i] vs + V_ENV v - env 1 ) } {}
                        ( slice_put [i] vs + V_EC v ec )
                    } { ? == st 2 { ( slice_put [i] vs + V_ST v 3 ) } {} }
                }
            }
        }
        ( slice_put [i] vs + V_RC v rc )
        = v + v 1
    }
    // Hard sync: a voice with SYNC set is zeroed when its source (voice
    // v-1, wrapping 0←2) overflowed this tick.
    : ~ i sv 0
    ~ < sv 3 {
        ? != 0 & ( slice_byte sid + * sv 7 4 ) 0x02 {
            : i src ? == sv 0 2 - sv 1
            ? != 0 ( slice_at [i] vs + V_WRAP src ) { ( slice_put [i] vs + V_ACC sv 0 ) } {}
        } {}
        = sv + sv 1
    }
    // Resample to the output rate.
    : ~ i due + g_smp_acc * 48000 cyc
    ~ >= due 985248 { = due - due 985248 ( sid_emit m ) }
    = g_smp_acc due
}

@ sid_reset inout C64 m → v {
    : ( Slice i ) vs ( voices_of m )
    = g_audio_len 0 = g_smp_acc 0
    = g_f_lp 0 = g_f_bp 0
    : ~ i v 0
    ~ < v 3 {
        ( slice_put [i] vs + V_ACC v 0 ) ( slice_put [i] vs + V_LFSR v 0x7FFFFF )
        ( slice_put [i] vs + V_ENV v 0 ) ( slice_put [i] vs + V_ST v 0 )
        ( slice_put [i] vs + V_RC v 0 ) ( slice_put [i] vs + V_EC v 0 ) ( slice_put [i] vs + V_GATE v 0 )
        ( slice_put [i] vs + V_WRAP v 0 )
        = v + v 1
    }
}

// ── I/O window dispatch ($D000-$DFFF) ───────────────────────────────
@ io_read inout C64 m i a → i {
    ? < a 0xD400 { ^ ( vic_read m & a 0x3F ) } {}
    ? < a 0xD800 { ^ ( sid_read m & a 0x1F ) } {}
    ? < a 0xDC00 { ^ | & ( at . m color & a 0x3FF ) 0x0F 0xF0 } {}
    ? < a 0xDD00 { ^ ( cia1_read m & a 0x0F ) } {}
    ? < a 0xDE00 { ^ ( cia2_read & a 0x0F ) } {}
    ^ 0xFF
}

@ io_write inout C64 m i a i b → v {
    ? < a 0xD400 { ( vic_write m & a 0x3F b ) ^ v } {}
    ? < a 0xD800 { ( sid_write m & a 0x1F b ) ^ v } {}
    ? < a 0xDC00 { ( put . m color & a 0x3FF & b 0x0F ) ^ v } {}
    ? < a 0xDD00 { ( cia1_write & a 0x0F b ) ^ v } {}
    ? < a 0xDE00 { ( cia2_write & a 0x0F b ) ^ v } {}
}

// ── Video timing: advance the raster line by `cyc` cycles ────────────
@ vic_tick inout C64 m i cyc → v {
    : ( Slice u ) reg ( slice_prefix [u] . m vicreg 64 )
    = g_rasdot + g_rasdot cyc
    ~ >= g_rasdot 63 {
        = g_rasdot - g_rasdot 63
        // Snapshot the border/background colour for the line just finished,
        // so mid-frame ($D020/$D021) changes by a raster IRQ show as splits.
        ? < g_raster 312 {
            ( put . m lineborder g_raster ( at reg 0x20 ) )
            ( put . m linebg g_raster ( at reg 0x21 ) )
        } {}
        = g_raster + g_raster 1
        ? >= g_raster 312 { = g_raster 0 = g_frames + g_frames 1 } {}
        // Raster compare: latch $D019 bit0 when the line is reached.
        : i cmp | ( at reg 0x12 ) ? != 0 & ( at reg 0x11 ) 0x80 0x100 0
        ? == g_raster cmp { ( put reg 0x19 | ( at reg 0x19 ) 1 ) } {}
    }
}

// ── Interrupts ──────────────────────────────────────────────────────
@ irq_enter inout C64 m i vec → v {
    ( push16 m pc )
    ( push8 m & | rp 0x20 0xEF )  // pushed P: U=1, B=0 (hardware IRQ/NMI)
    ( set_i 1 )
    = pc ( rd16 m vec )
}

// One CPU instruction + chip clocking + IRQ dispatch; returns cycles.
@ cpu_advance inout C64 m → i {
    // KERNAL LOAD trap: serve device-8 loads from the attached .d64.
    ? & & & == pc 0xF4A5 != 0 g_disk_size != 0 ( bank_hiram ) >= ( rd8 m 0xBA ) 8 {
        ( disk_kernal_load m )
    } {}
    : ~ i cyc ( step m )
    ( cia1_tick cyc )
    ( cia2_tick cyc )
    ( vic_tick m cyc )
    ( sid_tick m cyc )
    // NMI is edge-triggered and non-maskable (CIA2 / RESTORE).
    : i nl ( nmi_line )
    ? & == nl 1 == g_nmi_prev 0 {
        ( irq_enter m 0xFFFA )
        ( cia1_tick 7 ) ( cia2_tick 7 ) ( vic_tick m 7 ) ( sid_tick m 7 )
        = g_cycles + g_cycles 7 = cyc + cyc 7
        = g_nmi_prev nl
        ^ cyc
    } {}
    = g_nmi_prev nl
    ? & != 0 | ( cia1_irq ) ( vic_irq m ) == ( p_i ) 0 {
        ( irq_enter m 0xFFFE )
        ( cia1_tick 7 ) ( cia2_tick 7 ) ( vic_tick m 7 ) ( sid_tick m 7 )
        = g_cycles + g_cycles 7 = cyc + cyc 7
    } {}
    ^ cyc
}

// Run until the next frame boundary (one PAL frame ≈ 19656 cycles). The
// guard bounds the loop so it always returns even with the screen off.
@ run_one_frame inout C64 m → v {
    : i target + g_cycles 19656
    : ~ i guard 0
    ~ & < g_cycles target < guard 200000 {
        ( cpu_advance m )
        = guard + guard 1
    }
    // Rasterise the completed frame: updates the framebuffer AND the sprite
    // collision latches ($D01E/$D01F), so polling games see them each frame.
    ( render_frame m )
}

// ── Allocation + ROM loading + boot ─────────────────────────────────
@ load_kernal inout C64 m ( Slice u ) src → v { ( slice_copy [u] . m kernal src ) }

@ load_basic inout C64 m ( Slice u ) src → v { ( slice_copy [u] . m basic src ) }

@ load_chargen inout C64 m ( Slice u ) src → v { ( slice_copy [u] . m chargen src ) }

// Cold-boot the machine: ROMs must already be loaded. Sets the CPU port
// to the default $37 (all ROMs + I/O), resets the CIA, and fetches the
// reset vector from KERNAL ($FFFC).
@ c64_boot inout C64 m → v {
    = g_banked 1
    = g_p01_ddr 0x2F
    = g_p01_data 0x37
    = c1_cra 0 = c1_crb 0 = c1_icr 0 = c1_imask 0
    = c1_ta 0xFFFF = c1_tb 0xFFFF
    = c1_ta_lo 0 = c1_ta_hi 0 = c1_tb_lo 0 = c1_tb_hi 0
    = c1_pra 0xFF = c1_prb 0xFF = c1_ddra 0 = c1_ddrb 0
    = c2_cra 0 = c2_crb 0 = c2_icr 0 = c2_imask 0
    = c2_ta 0xFFFF = c2_tb 0xFFFF = c2_pra 0x17 = c2_prb 0xFF = c2_ddra 0x3F = c2_ddrb 0
    = g_restore 0 = g_nmi_prev 0
    = g_raster 0 = g_rasdot 0 = g_frames 0 = g_cycles 0
    ( sid_reset m )
    ( cpu_reset m )
}

// ── .prg loading + autostart ────────────────────────────────────────
// A .prg is [load-addr-lo, load-addr-hi, ...data...]. Copy the data to
// the load address and, for a BASIC-area program ($0801), fix the
// VARTAB/ARYTAB/STREND pointers so RUN sees the right end-of-program.
// Returns the load address (0 on a malformed image).
@ prg_load inout C64 m ( Slice u ) src → i {
    : i n ( slice_len [u] src )
    ? < n 3 { ^ 0 } {}
    : i addr ( slice_u16_le src 0 )
    : ~ i i 2
    ~ < i n { ( ram_wr m & + addr - i 2 0xFFFF ( slice_byte src i ) ) = i + i 1 }
    : i end & + addr - n 2 0xFFFF
    ? == addr 0x0801 {
        ( ram_wr m 0x2D & end 0xFF ) ( ram_wr m 0x2E & >> end 8 0xFF )
        ( ram_wr m 0x2F & end 0xFF ) ( ram_wr m 0x30 & >> end 8 0xFF )
        ( ram_wr m 0x31 & end 0xFF ) ( ram_wr m 0x32 & >> end 8 0xFF )
    } {}
    ^ addr
}

// Push a PETSCII byte into the KERNAL keyboard buffer ($0277, count $C6).
@ kbuf_push inout C64 m i ch → v {
    : i cnt ( ram_rd m 0xC6 )
    ? < cnt 10 {
        ( ram_wr m + 0x277 cnt & ch 0xFF )
        ( ram_wr m 0xC6 + cnt 1 )
    } {}
}

@ autorun_basic inout C64 m → v {
    ( kbuf_push m 0x52 ) ( kbuf_push m 0x55 ) ( kbuf_push m 0x4E ) ( kbuf_push m 0x0D )  // RUN⏎
}
// Type "SYS<addr>⏎" (decimal). NURL has '/' but no '%', so x%10 = x-10*(x/10).
@ autorun_sys inout C64 m i addr → v {
    ( kbuf_push m 0x53 ) ( kbuf_push m 0x59 ) ( kbuf_push m 0x53 )  // SYS
    : ~ i div 10000
    : ~ i started 0
    ~ > div 0 {
        : i q / addr div
        : i d - q * 10 / q 10
        ? != 0 | d started { ( kbuf_push m + 0x30 d ) = started 1 } {}
        = div / div 10
    }
    ? == started 0 { ( kbuf_push m 0x30 ) } {}
    ( kbuf_push m 0x0D )
}
// Load a .prg and queue its autostart (RUN for $0801, else SYS load-addr).
@ prg_autostart inout C64 m ( Slice u ) src → i {
    : i addr ( prg_load m src )
    ? == addr 0 { ^ 0 } {}
    ? == addr 0x0801 { ( autorun_basic m ) } { ( autorun_sys m addr ) }
    ^ addr
}

// ════════════════════════════════════════════════════════════════════
//  1541 .d64 disk image — a virtual drive 8. We parse the CBM DOS
//  filesystem directly (BAM + directory + track/sector chains) and trap
//  the KERNAL LOAD routine, so LOAD"NAME",8 / LOAD"*",8,1 / LOAD"$",8 all
//  work without emulating the 1541's own 6502.
// ════════════════════════════════════════════════════════════════════

// Sectors per track (1-based) and the byte offset of a (track, sector).
@ d64_spt i t → i {
    ? <= t 17 { ^ 21 } {}
    ? <= t 24 { ^ 19 } {}
    ? <= t 30 { ^ 18 } {}
    ^ 17
}

@ d64_off i t i s → i {
    : ~ i sec 0
    : ~ i tt 1
    ~ < tt t { = sec + sec ( d64_spt tt ) = tt + tt 1 }
    ^ * + sec s 256
}

// A byte of the attached image, 0 past its end.
@ disk_byte inout C64 m i off → i { ^ ? >= off g_disk_size 0 ( slice_byte . m disk off ) }

// Match a directory entry (at entryoff) against a filename in C64 RAM.
@ disk_match inout C64 m i nameptr i namelen i entryoff → i {
    : ~ i i 0
    ~ < i namelen {
        : i nc & ( ram_rd m + nameptr i ) 255
        ? == nc 42 { ^ 1 } {}  // '*' → wildcard, rest matches
        ? != nc ( disk_byte m + entryoff + 5 i ) { ^ 0 } {}
        = i + i 1
    }
    ? < namelen 16 {
        : i dc ( disk_byte m + entryoff + 5 namelen )  // name must end here ($A0/end)
        ? & != dc 0xA0 != dc 0 { ^ 0 } {}
    } {}
    ^ 1
}
// Find a file (name in C64 RAM). Sets g_file_track/sector; returns 1/0.
@ disk_find inout C64 m i nameptr i namelen → i {
    : ~ i t 18 : ~ i s 1 : ~ i guard 0
    ~ & != t 0 < guard 40 {
        : i base ( d64_off t s )
        : i nt ( disk_byte m base )
        : i ns ( disk_byte m + base 1 )
        : ~ i e 0
        ~ < e 8 {
            : i eo + base * e 32
            ? != 0 & ( disk_byte m + eo 2 ) 0x07 {
                ? != 0 ( disk_match m nameptr namelen eo ) {
                    = g_file_track ( disk_byte m + eo 3 )
                    = g_file_sector ( disk_byte m + eo 4 )
                    ^ 1
                } {}
            } {}
            = e + e 1
        }
        = t nt = s ns = guard + guard 1
    }
    ^ 0
}
// Find the first PRG entry (for autostart). Sets g_file_track/sector.
@ disk_find_first inout C64 m → i {
    : ~ i t 18 : ~ i s 1 : ~ i guard 0
    ~ & != t 0 < guard 40 {
        : i base ( d64_off t s )
        : i nt ( disk_byte m base )
        : i ns ( disk_byte m + base 1 )
        : ~ i e 0
        ~ < e 8 {
            : i eo + base * e 32
            ? == 2 & ( disk_byte m + eo 2 ) 0x07 {
                = g_file_track ( disk_byte m + eo 3 )
                = g_file_sector ( disk_byte m + eo 4 )
                ^ 1
            } {}
            = e + e 1
        }
        = t nt = s ns = guard + guard 1
    }
    ^ 0
}
// Follow the track/sector chain from g_file_track/sector into g_filebuf.
@ disk_read_file inout C64 m → i {
    : ~ i t g_file_track : ~ i s g_file_sector
    : ~ i len 0 : ~ i guard 0
    ~ & != t 0 < guard 800 {
        : i base ( d64_off t s )
        : i nt ( disk_byte m base )
        : i ns ( disk_byte m + base 1 )
        // last sector: ns = last used byte index; no file is longer than the buffer
        : i used ? == nt 0 ? > ns 0 - ns 1 0 254
        : i room - ( slice_len [u] . m filebuf ) len
        : i count ? > used room room used
        : ~ i i 0
        ~ < i count { ( put . m filebuf + len i ( disk_byte m + base + 2 i ) ) = i + i 1 }
        = len + len count
        = t nt = s ns = guard + guard 1
    }
    ^ len
}

@ disk_attach inout C64 m ( Slice u ) src → v { = g_disk_size ( slice_copy [u] . m disk src ) }

// Auto-load + run the first program on the disk (drop-a-.d64 convenience).
@ disk_autostart inout C64 m → i {
    ? == 0 ( disk_find_first m ) { ^ 0 } {}
    : i flen ( disk_read_file m )
    ? < flen 3 { ^ 0 } {}
    ^ ( prg_autostart m ( slice_prefix [u] . m filebuf flen ) )
}

// ── KERNAL LOAD trap ($F4A5) — serve files straight from the image ──
@ disk_rts inout C64 m → v { = pc & + ( pull16 m ) 1 0xFFFF }
// 3-letter file-type mnemonic for the directory listing.
@ disk_type3 inout C64 m i p i ty → v {
    ?? ty {
        1 → { ( ram_wr m p 83 ) ( ram_wr m + p 1 69 ) ( ram_wr m + p 2 81 ) }  // SEQ
        2 → { ( ram_wr m p 80 ) ( ram_wr m + p 1 82 ) ( ram_wr m + p 2 71 ) }  // PRG
        3 → { ( ram_wr m p 85 ) ( ram_wr m + p 1 83 ) ( ram_wr m + p 2 82 ) }  // USR
        4 → { ( ram_wr m p 82 ) ( ram_wr m + p 1 69 ) ( ram_wr m + p 2 76 ) }  // REL
        _ → { ( ram_wr m p 68 ) ( ram_wr m + p 1 69 ) ( ram_wr m + p 2 76 ) }  // DEL
    }
}
// LOAD"$",8 → synthesise a BASIC directory program at $0801.
@ disk_load_dir inout C64 m → v {
    : i bam ( d64_off 18 0 )
    : ~ i p 0x0801
    // Header line (line number 0): reverse-video disk name.
    : i l0 p
    = p + p 2
    ( ram_wr m p 0 ) ( ram_wr m + p 1 0 ) = p + p 2
    ( ram_wr m p 0x12 ) = p + p 1
    ( ram_wr m p 34 ) = p + p 1
    : ~ i k 0
    ~ < k 16 { : i c ( disk_byte m + bam + 0x90 k ) ( ram_wr m p ? == c 0xA0 32 c ) = p + p 1 = k + k 1 }
    ( ram_wr m p 34 ) = p + p 1
    ( ram_wr m p 0 ) = p + p 1
    ( ram_wr m l0 & p 0xFF ) ( ram_wr m + l0 1 & >> p 8 0xFF )
    // One BASIC line per directory entry.
    : ~ i t 18 : ~ i s 1 : ~ i guard 0
    ~ & != t 0 < guard 40 {
        : i base ( d64_off t s )
        : i nt ( disk_byte m base )
        : i ns ( disk_byte m + base 1 )
        : ~ i e 0
        ~ < e 8 {
            : i eo + base * e 32
            : i ty & ( disk_byte m + eo 2 ) 0x07
            ? != 0 ty {
                : i blocks | ( disk_byte m + eo 30 ) << ( disk_byte m + eo 31 ) 8
                : i ll p
                = p + p 2
                ( ram_wr m p & blocks 0xFF ) ( ram_wr m + p 1 & >> blocks 8 0xFF ) = p + p 2
                ( ram_wr m p 32 ) = p + p 1
                ( ram_wr m p 34 ) = p + p 1
                : ~ i kk 0
                ~ < kk 16 { : i c ( disk_byte m + eo + 5 kk ) ? != c 0xA0 { ( ram_wr m p c ) = p + p 1 } {} = kk + kk 1 }
                ( ram_wr m p 34 ) = p + p 1
                ( ram_wr m p 32 ) = p + p 1
                ( disk_type3 m p ty ) = p + p 3
                ( ram_wr m p 0 ) = p + p 1
                ( ram_wr m ll & p 0xFF ) ( ram_wr m + ll 1 & >> p 8 0xFF )
            } {}
            = e + e 1
        }
        = t nt = s ns = guard + guard 1
    }
    ( ram_wr m p 0 ) ( ram_wr m + p 1 0 )
    : i endp + p 2
    ( ram_wr m 0x2D & endp 0xFF ) ( ram_wr m 0x2E & >> endp 8 0xFF )
    ( ram_wr m 0x2F & endp 0xFF ) ( ram_wr m 0x30 & >> endp 8 0xFF )
    ( ram_wr m 0x31 & endp 0xFF ) ( ram_wr m 0x32 & >> endp 8 0xFF )
    = rx & endp 0xFF = ry & >> endp 8 0xFF
    ( set_c 0 ) ( ram_wr m 0x90 0 )
    ( disk_rts m )
}

@ disk_kernal_load inout C64 m → v {
    : i sec ( rd8 m 0xB9 )
    : i namelen ( rd8 m 0xB7 )
    : i nameptr | ( rd8 m 0xBB ) << ( rd8 m 0xBC ) 8
    : i first ? > namelen 0 ( ram_rd m nameptr ) 0
    ? & == namelen 1 == first 36 { ( disk_load_dir m ) ^ v } {}  // "$" directory
    ? == 0 ( disk_find m nameptr namelen ) {
        ( set_c 1 ) ( ram_wr m 0x90 0x42 )  // FILE NOT FOUND
        ( disk_rts m ) ^ v
    } {}
    : i flen ( disk_read_file m )
    : i loadaddr ? == sec 0 | rx << ry 8 ( slice_u16_le . m filebuf 0 )
    : ~ i i 2
    ~ < i flen { ( ram_wr m & + loadaddr - i 2 0xFFFF ( at . m filebuf i ) ) = i + i 1 }
    : i end & + loadaddr - flen 2 0xFFFF
    = rx & end 0xFF = ry & >> end 8 0xFF
    ( set_c 0 ) ( ram_wr m 0x90 0 )
    ( disk_rts m )
}

// ── Rendering: VIC-II → colour-index framebuffer ────────────────────
// Set every byte of a block to 0.
@ clear ( Slice u ) p → v {
    : i n ( slice_len [u] p )
    : ~ i i 0
    ~ < i n { ( slice_put [u] p i # u 0 ) = i + i 1 }
}

// The eight pixels of one line of a character cell, in a block laid out as
// the framebuffer is. The display starts at (32, 36). A renderer writes a
// pixel's colour to the framebuffer and whether it is "foreground" (set
// bit / MC high-bit) to the mask, so bg-priority sprites can hide behind it.
inline @ cell_line ( Slice u ) p i col i r i ln → ( Slice u ) {
    ^ ( slice_window [u] p + * + + 36 * r 8 ln 384 + 32 * col 8 8 )
}

// CHARGEN ROM ($1000/$1800 in VIC bank 0) or a RAM character set.
@ char_bits inout C64 m i cbase i sc i ln → i {
    ? == cbase 0x1000 { ^ ( slice_byte . m chargen + * sc 8 ln ) } {}
    ? == cbase 0x1800 { ^ ( slice_byte . m chargen + 0x800 + * sc 8 ln ) } {}
    ^ ( ram_rd m + + cbase * sc 8 ln )
}

@ line_bg inout C64 m i r i ln → i {
    ^ & ( at . m linebg + 50 + * r 8 ln ) 0x0F
}

@ render_frame inout C64 m → v {
    : ~ i py 0
    ~ < py 272 {
        : i ras + py 14
        : i bcol ( at . m lineborder ? < ras 312 ras 311 )
        : ( Slice u ) line ( slice_window [u] . m fb * py 384 384 )
        : ~ i px 0
        ~ < px 384 { ( slice_put [u] line px # u bcol ) = px + px 1 }
        = py + py 1
    }
    // Display enable (DEN, $D011 bit4) off → blanked to border.
    ? == 0 & ( vreg m 0x11 ) 0x10 { ^ v } {}
    ( clear . m fg )
    : i bmm & ( vreg m 0x11 ) 0x20  // bitmap mode
    : i mcm & ( vreg m 0x16 ) 0x10  // multicolour
    ? != 0 bmm { ( render_bitmap m ? != 0 mcm 1 0 ) } { ( render_text m ? != 0 mcm 1 0 ) }
    ( render_sprites m )
}

// Standard / multicolour character mode.
@ render_text inout C64 m i mcm → v {
    : i d18 ( vreg m 0x18 )
    : i scrbase + * & ^^ ( cia2_pra ) 0xFF 3 0x4000 * & >> d18 4 0xF 0x400
    : i cbase * & >> d18 1 7 0x800
    : i d22 & ( vreg m 0x22 ) 0x0F
    : i d23 & ( vreg m 0x23 ) 0x0F
    : ~ i r 0
    ~ < r 25 {
        : ~ i col 0
        ~ < col 40 {
            : i ci + * r 40 col
            : i sc & ( ram_rd m + scrbase ci ) 0xFF
            : i colb ( at . m color ci )
            : i mcch ? & != 0 mcm != 0 & colb 0x08 1 0
            : ~ i ln 0
            ~ < ln 8 {
                : i bits ( char_bits m cbase sc ln )
                : i bg ( line_bg m r ln )
                : ( Slice u ) px_to ( cell_line . m fb col r ln )
                : ( Slice u ) fg_to ( cell_line . m fg col r ln )
                ? != 0 mcch {
                    : i fgc & colb 0x07
                    : ~ i p 0
                    ~ < p 4 {
                        : i vv & >> bits - 6 * 2 p 3
                        : i c ? == vv 0 bg ? == vv 1 d22 ? == vv 2 d23 fgc
                        : i x * p 2
                        ( slice_put [u] px_to x # u c ) ( slice_put [u] px_to + x 1 # u c )
                        ( slice_put [u] fg_to x # u ? >= vv 2 1 0 ) ( slice_put [u] fg_to + x 1 # u ? >= vv 2 1 0 )
                        = p + p 1
                    }
                } {
                    : i fgc ? != 0 mcm & colb 0x07 & colb 0x0F
                    : ~ i bx 0
                    ~ < bx 8 {
                        : i on & >> bits - 7 bx 1
                        ( slice_put [u] px_to bx # u ? != 0 on fgc bg ) ( slice_put [u] fg_to bx # u on )
                        = bx + bx 1
                    }
                }
                = ln + ln 1
            }
            = col + col 1
        }
        = r + r 1
    }
}

// Hi-res (320x200) / multicolour (160x200) bitmap mode.
@ render_bitmap inout C64 m i mcm → v {
    : i d18 ( vreg m 0x18 )
    : i vbank * & ^^ ( cia2_pra ) 0xFF 3 0x4000
    : i scrbase + vbank * & >> d18 4 0xF 0x400
    : i bmbase + vbank * & >> d18 3 1 0x2000
    : ~ i r 0
    ~ < r 25 {
        : ~ i col 0
        ~ < col 40 {
            : i ci + * r 40 col
            : i scd & ( ram_rd m + scrbase ci ) 0xFF
            : i hi & >> scd 4 0x0F
            : i lo & scd 0x0F
            : i colr & ( at . m color ci ) 0x0F
            : ~ i ln 0
            ~ < ln 8 {
                : i byte & ( ram_rd m + + bmbase * ci 8 ln ) 255
                : i bg ( line_bg m r ln )
                : ( Slice u ) px_to ( cell_line . m fb col r ln )
                : ( Slice u ) fg_to ( cell_line . m fg col r ln )
                ? != 0 mcm {
                    : ~ i p 0
                    ~ < p 4 {
                        : i vv & >> byte - 6 * 2 p 3
                        : i c ? == vv 0 bg ? == vv 1 hi ? == vv 2 lo colr
                        : i x * p 2
                        ( slice_put [u] px_to x # u c ) ( slice_put [u] px_to + x 1 # u c )
                        ( slice_put [u] fg_to x # u ? >= vv 2 1 0 ) ( slice_put [u] fg_to + x 1 # u ? >= vv 2 1 0 )
                        = p + p 1
                    }
                } {
                    : ~ i bx 0
                    ~ < bx 8 {
                        : i on & >> byte - 7 bx 1
                        ( slice_put [u] px_to bx # u ? != 0 on hi lo ) ( slice_put [u] fg_to bx # u on )
                        = bx + bx 1
                    }
                }
                = ln + ln 1
            }
            = col + col 1
        }
        = r + r 1
    }
}

// ── VIC-II hardware sprites (hi-res + multicolour + X/Y expand) ──────
// Colour-index 255 is the transparent sentinel. With `prio` set the
// sprite is behind foreground graphics, so skip pixels the bg marked fg.
inline @ spr_px ( Slice u ) fb ( Slice u ) fg ( Slice u ) cov i fx i fy i c i s i prio → v {
    ? & & >= fx 0 < fx 384 & >= fy 0 < fy 272 {
        : i idx + * fy 384 fx
        : i bit << 1 s
        : i cv ( at cov idx )
        ? != 0 cv { = g_coll_ss | g_coll_ss | bit cv } {}  // overlapped another sprite
        ? != 0 ( at fg idx ) { = g_coll_sb | g_coll_sb bit } {}  // overlapped foreground
        ( put cov idx | cv bit )
        ? & != 0 prio != 0 ( at fg idx ) {} { ( put fb idx c ) }
    } {}
}

@ draw_sprite inout C64 m i s i scrbase i vbank i mc i mcm0 i mcm1 i col i xexp i yexp i prio → v {
    : ( Slice u ) fb . m fb
    : ( Slice u ) fg . m fg
    : ( Slice u ) cov . m sprcov
    : i x | ( at . m vicreg * s 2 ) ? != 0 & ( vreg m 0x10 ) << 1 s 0x100 0
    : i y ( at . m vicreg + * s 2 1 )
    : i ptr & ( ram_rd m + + scrbase 0x3F8 s ) 255
    : i data + vbank * ptr 64
    : i ox + x 8  // VIC X=24 → framebuffer x=32
    : i oy - y 14  // VIC Y=50 → framebuffer y=36
    : i xstep ? != 0 xexp 2 1
    : i ystep ? != 0 yexp 2 1
    : ~ i row 0
    ~ < row 21 {
        : ~ i sx 0
        ~ < sx 24 {
            : i bi / sx 8
            : i byte & ( ram_rd m + + data * row 3 bi ) 255
            : i inb - sx * 8 bi
            : ~ i c 255
            ? != 0 mc {
                : i bits & >> byte - 6 * 2 / inb 2 3
                = c ? == bits 0 255 ? == bits 1 mcm0 ? == bits 2 col mcm1
            } {
                = c ? != 0 & >> byte - 7 inb 1 col 255
            }
            ? < c 16 {
                : i fx0 + ox * sx xstep
                : i fy0 + oy * row ystep
                : ~ i dy 0
                ~ < dy ystep {
                    : ~ i dx 0
                    ~ < dx xstep { ( spr_px fb fg cov + fx0 dx + fy0 dy c s prio ) = dx + dx 1 }
                    = dy + dy 1
                }
            } {}
            = sx + sx 1
        }
        = row + row 1
    }
}
// Draw sprites 7→0 so sprite 0 lands on top (lower number = higher priority).
@ render_sprites inout C64 m → v {
    : i en & ( vreg m 0x15 ) 0xFF
    ? == en 0 { ^ v } {}
    // Reset per-pixel sprite coverage + this frame's collision accumulators.
    ( clear . m sprcov )
    = g_coll_ss 0 = g_coll_sb 0
    : i vbank * & ^^ ( cia2_pra ) 0xFF 3 0x4000
    : i scrbase + vbank * & >> ( vreg m 0x18 ) 4 0xF 0x400
    : i mcm0 & ( vreg m 0x25 ) 0x0F
    : i mcm1 & ( vreg m 0x26 ) 0x0F
    : ~ i s 7
    ~ >= s 0 {
        ? != 0 & en << 1 s {
            : i col & ( vreg m + 0x27 s ) 0x0F
            : i mc ? != 0 & ( vreg m 0x1C ) << 1 s 1 0
            : i xexp ? != 0 & ( vreg m 0x1D ) << 1 s 1 0
            : i yexp ? != 0 & ( vreg m 0x17 ) << 1 s 1 0
            : i prio ? != 0 & ( vreg m 0x1B ) << 1 s 1 0
            ( draw_sprite m s scrbase vbank mc mcm0 mcm1 col xexp yexp prio )
        } {}
        = s - s 1
    }
    // Accumulate collisions into the latch registers + raise their IRQ source.
    ( put . m vicreg 0x1E | ( at . m vicreg 0x1E ) g_coll_ss )
    ( put . m vicreg 0x1F | ( at . m vicreg 0x1F ) g_coll_sb )
    ? != 0 g_coll_ss { ( put . m vicreg 0x19 | ( at . m vicreg 0x19 ) 4 ) } {}
    ? != 0 g_coll_sb { ( put . m vicreg 0x19 | ( at . m vicreg 0x19 ) 2 ) } {}
}

// ── Native helper: dump the 40x25 text screen as ASCII ──────────────
@ scr_to_ascii i sc → i {
    : i c & sc 0x7F
    ? == c 0 { ^ 64 } {}  // '@'
    ? & >= c 1 <= c 26 { ^ + 64 c } {}  // A-Z
    ? & >= c 27 <= c 31 { ^ + 64 c } {}  // [ \ ] ^ _
    ? & >= c 32 <= c 63 { ^ c } {}  // space, digits, punctuation (ASCII)
    ^ 32
}

@ screen_dump inout C64 m → v {
    : i scrbase + * & ^^ ( cia2_pra ) 0xFF 3 0x4000 * & >> ( vreg m 0x18 ) 4 0xF 0x400
    : String row ( string_with_cap 42 )
    : ~ i r 0
    ~ < r 25 {
        ( string_clear row )
        : ~ i col 0
        ~ < col 40 {
            ( string_push_char row ( scr_to_ascii ( ram_rd m + scrbase + * r 40 col ) ) )
            = col + col 1
        }
        ( nurl_print ( string_data row ) ) ( nurl_print `\n` )
        = r + r 1
    }
}

// Native helper: summarise the SID audio ring (non-zero + peak sample).
@ audio_stats inout C64 m → v {
    : ~ i nz 0
    : ~ i mx 0
    : ~ i sum 0
    : ~ i i 0
    ~ < i g_audio_len {
        : i s ( slice_at [i] . m audio i )
        : i l & s 0xFFFF
        : i sv ? >= l 0x8000 - l 0x10000 l
        ? != 0 sv { = nz + nz 1 } {}
        : i a ? < sv 0 - 0 sv sv
        ? > a mx { = mx a } {}
        = sum + sum a
        = i + i 1
    }
    ( nurl_print `audio: ` ) ( nurl_print ( nurl_str_int g_audio_len ) ) ( nurl_print ` samples, ` )
    ( nurl_print ( nurl_str_int nz ) ) ( nurl_print ` nonzero, peak ` ) ( nurl_print ( nurl_str_int mx ) )
    ( nurl_print `, sum|amp| ` ) ( nurl_print ( nurl_str_int sum ) ) ( nurl_print `\n` )
}

// Native helpers for verifying the VIC framebuffer headlessly.
@ fb_color_at inout C64 m i x i y → i { ^ ( at . m fb + * ? < y 272 y 271 384 ? < x 384 x 383 ) }

@ fb_hist inout C64 m → v {
    : ~ i ci 0
    ~ < ci 16 {
        : ~ i cnt 0
        : ~ i i 0
        ~ < i 104448 { ? == ( at . m fb i ) ci { = cnt + cnt 1 } {} = i + i 1 }
        ? > cnt 0 { ( nurl_print `c` ) ( nurl_print ( nurl_str_int ci ) ) ( nurl_print `=` ) ( nurl_print ( nurl_str_int cnt ) ) ( nurl_print ` ` ) } {}
        = ci + ci 1
    }
    ( nurl_print `\n` )
}

// examples/c64/c64_wasm.nu — WebAssembly browser front-end for the C64.
//
// Shares the emulator engine in core.nu and drives it from the
// playground's canvas FFI. The three C64 ROMs (KERNAL / BASIC / CHARGEN)
// and the live keyboard-matrix state are pulled from host-provided import
// functions that c64demo.html wires up. One `run_one_frame` runs per
// displayed frame; `canvas_sleep` is the Asyncify yield back to the
// browser.
//
// Build (in the API container / via nurl_build_wasm): POST the combined
// source (core.nu + this file) to /build_wasm at -O2.

// ── The canvas (stdlib/ext/canvas.nu) — same API as the Game Boy demo ──
$ `stdlib/ext/canvas.nu`

// ── Host imports wired up by c64demo.html ──
// bank: 0 = KERNAL (8K), 1 = BASIC (8K), 2 = CHARGEN (4K).
& `canvas` @ host_rom_byte i bank i idx → i
// Keyboard matrix: returns the row bitmask for column `col` (bit set = key down).
& `canvas` @ host_kb_col i col → i
// RESTORE key (wired to the NMI line, not the matrix): 1 while held.
& `canvas` @ host_restore → i
// A queued .prg to autostart: host_prg_pending returns its length once
// (clearing the queue), then host_prg_byte serves its bytes.
& `canvas` @ host_prg_pending → i

& `canvas` @ host_prg_byte i idx → i
// Hand this frame's SID samples (packed-stereo i64 ring) to Web Audio.
& `canvas` @ host_audio i ptr i nsamples → v
// A queued .d64 disk image: host_disk_pending returns its length once
// (clearing the queue), then host_disk_byte serves its bytes.
& `canvas` @ host_disk_pending → i

& `canvas` @ host_disk_byte i idx → i

// ── C64 16-colour palette (Pepto) → ARGB 0xAARRGGBB (host swaps R/B) ──
@ pal_argb i c → i {
    ?? & c 0x0F {
        0 → ^ 0xFF000000
        1 → ^ 0xFFFFFFFF
        2 → ^ 0xFF68372B
        3 → ^ 0xFF70A4B2
        4 → ^ 0xFF6F3D86
        5 → ^ 0xFF588D43
        6 → ^ 0xFF352879
        7 → ^ 0xFFB8C76F
        8 → ^ 0xFF6F4F25
        9 → ^ 0xFF433900
        10 → ^ 0xFF9A6759
        11 → ^ 0xFF444444
        12 → ^ 0xFF6C6C6C
        13 → ^ 0xFF9AD284
        14 → ^ 0xFF6C5EB5
        15 → ^ 0xFF959595
        _ → ^ 0xFF000000
    }
}

// Copy the 384x272 colour-index framebuffer into the canvas surface (one
// i64 per pixel; the low 32 bits carry the ARGB value).
@ blit inout C64 m ( Vec i ) fb → v {
    : ( Slice u ) src ( slice_prefix [u] . m fb 104448 )
    : ( Slice i ) dst ( slice_prefix [i] ( slice_from_vec [i] fb ) 104448 )
    : ~ i i 0
    ~ < i 104448 {
        ( slice_put [i] dst i ( pal_argb ( slice_byte src i ) ) )
        = i + i 1
    }
}

// A fixed-size ROM bank from the host.
// SAFETY: the host call takes and gives numbers only; the bytes go into a
// Vec of this function's own.
unsafe @ pull_rom i bank i n → ( Vec u ) {
    : ( Vec u ) buf ( vec_with_cap [u] n )
    : ~ i i 0
    ~ < i n { ( vec_push [u] buf # u ( host_rom_byte bank i ) ) = i + i 1 }
    ^ buf
}

// The .prg the page has queued, empty when there is none.
// SAFETY: as pull_rom.
unsafe @ pull_prg → ( Vec u ) {
    : i n ( host_prg_pending )
    : ( Vec u ) buf ( vec_new [u] )
    : ~ i i 0
    ~ < i n { ( vec_push [u] buf # u ( host_prg_byte i ) ) = i + i 1 }
    ^ buf
}

// The .d64 the page has queued, empty when there is none.
// SAFETY: as pull_rom.
unsafe @ pull_disk → ( Vec u ) {
    : i n ( host_disk_pending )
    : ( Vec u ) buf ( vec_new [u] )
    : ~ i i 0
    ~ < i n { ( vec_push [u] buf # u ( host_disk_byte i ) ) = i + i 1 }
    ^ buf
}

// The keyboard matrix and the RESTORE key as they are now.
// SAFETY: both host calls take and give numbers only; the matrix is written
// through a checked slice.
unsafe @ keys_poll inout C64 m → v {
    : ~ i col 0
    ~ < col 8 { ( put . m kb col ( host_kb_col col ) ) = col + col 1 }
    = g_restore & ( host_restore ) 1
}

// Hand this frame's SID samples to Web Audio.
// SAFETY: the host reads n samples from the address during this call and
// keeps nothing; n is cut to the ring here and `m` is borrowed for the call,
// so all of them lie in a live buffer. A JS host takes a sample block by
// address only.
unsafe @ audio_drain inout C64 m → v {
    : i cap ( slice_len [i] . m audio )
    : i n ? > g_audio_len cap cap ? < g_audio_len 0 0 g_audio_len
    ( host_audio # i ( slice_data [i] . m audio ) n )
    = g_audio_len 0
}

@ main → i {
    : C64Mem mem ( c64_memory )
    : ~ C64 m ( c64_on mem )
    // Load the three ROMs from the host, then cold-boot.
    ( load_kernal m ( slice_from_vec [u] ( pull_rom 0 8192 ) ) )
    ( load_basic m ( slice_from_vec [u] ( pull_rom 1 8192 ) ) )
    ( load_chargen m ( slice_from_vec [u] ( pull_rom 2 4096 ) ) )
    ( c64_boot m )

    : ( Vec i ) fb ( canvas_open 384 272 )
    : ~ i running 1
    ~ != running 0 {
        ( keys_poll m )
        // A .prg queued by the host? Pull it in and autostart it.
        : ( Vec u ) prg ( pull_prg )
        ? > ( vec_len [u] prg ) 0 { ( prg_autostart m ( slice_from_vec [u] prg ) ) } {}
        // A .d64 queued by the host? Attach it (drive 8) and autostart.
        : ( Vec u ) d64 ( pull_disk )
        ? > ( vec_len [u] d64 ) 0 {
            ( disk_attach m ( slice_from_vec [u] d64 ) )
            ( disk_autostart m )
        } {}
        ( run_one_frame m )  // also rasterises the frame (framebuffer + collisions)
        ( blit m fb )
        ( canvas_present fb )
        ( audio_drain m )
        ( canvas_sleep 20 )
        ? ( canvas_should_close ) { = running 0 } {}
    }
    ^ 0
}
