// examples/gameboy/core.nu — Game Boy (DMG) emulator engine.
//
// CPU (full LR35902 + CB), flat MMU with MBC1/3/5, timer, interrupts,
// joypad register, and a background/window/sprite PPU. Shared by the
// native CLI (gb.nu) and the WebAssembly browser build (gb_wasm.nu),
// which add their own ROM source, output, and run loop.

$ `stdlib/core/slice.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

// ── Machine memory ───────────────────────────────────────────────
// Everything the machine addresses, each block of a fixed size. GbMem owns
// it; Gb is the machine's view of it, whose slices keep each block's
// address and length one load away. Every access is checked, and an index
// the emulated program chooses is masked to its block first, so none of
// them fails the check.
: GbMem {
    ( Vec u ) ram  // 64 KiB flat address space
    ( Vec u ) rom  // full cartridge ROM, zero-padded to a power of two
    ( Vec u ) eram  // external cartridge RAM (128 KiB)
    ( Vec u ) fb  // 160×144 framebuffer of shades (0=white..3=black)
    ( Vec u ) bgidx  // per-scanline BG colour indices (for sprite priority)
    ( Vec u ) spr  // scratch: OAM indices of the ≤10 sprites on a line
    ( Vec i ) audio  // stereo sample ring, one packed sample per element
}

: Gb {
    ( Slice u ) ram
    ( Slice u ) rom
    ( Slice u ) eram
    ( Slice u ) fb
    ( Slice u ) bgidx
    ( Slice u ) spr
    ( Slice i ) audio
    String serial  // captured serial output
}

inline @ at ( Slice u ) v i k → i { ^ # i ( slice_at [u] v k ) }

inline @ put ( Slice u ) v i k i x → v { ( slice_put [u] v k # u x ) }

// ── Registers and chip state (single instance — module globals) ───
: ~ i ra 0
: ~ i rf 0
: ~ i rb 0
: ~ i rc 0
: ~ i rd 0
: ~ i re 0
: ~ i rh 0
: ~ i rl 0
: ~ i sp 0
: ~ i pc 0
: ~ i g_ime 0  // interrupt master enable
: ~ i g_ime_next 0  // EI enables IME after the FOLLOWING instruction
: ~ i g_halt 0
: ~ i g_halt_bug 0  // HALT with IME=0 and a pending interrupt
: ~ i g_div 0  // internal 16-bit divider; DIV is its high byte
: ~ i g_cycles 0

// ── Cartridge / MBC state ────────────────────────────────────────
: ~ i g_mbc 0  // mapper: 0 none, 1 MBC1, 3 MBC3, 5 MBC5
: ~ i g_rombank 1  // current 0x4000-0x7FFF ROM bank
: ~ i g_rambank 0  // current 0xA000-0xBFFF RAM bank
: ~ i g_ram_en 0  // external RAM enabled
: ~ i g_mode 0  // MBC1 banking mode (0 ROM, 1 RAM)
: ~ i g_joyp 0  // joypad button state (1 = pressed), bits below
: ~ i g_joysel 0  // last write to JOYP select bits (P14/P15)

// ── APU (sound) state ────────────────────────────────────────────
// Four channels mixed to a packed-stereo i64 ring (low16=L, bits16-31=R)
// the host drains each frame into Web Audio. Output sample rate is fixed
// (g_smp_rate); the frame sequencer ticks at 512 Hz (every 8192 T-cycles).
: ~ i g_apu_on 0  // NR52 bit7 (master power)
: ~ i g_nr50 0  // master volume + VIN select (FF24)
: ~ i g_nr51 0  // channel→L/R panning (FF25)
: ~ i g_fs_acc 0  // frame-sequencer T-cycle accumulator
: ~ i g_fs_step 0  // frame-sequencer step 0..7
: ~ i g_smp_acc 0  // resampling accumulator (adds rate/cycle; emit at 4194304)
: i g_smp_rate 48000  // output sample rate (Hz)
: ~ i g_audio_len 0  // samples written since the last host drain
: ~ i g_hp_l 0  // DC estimate for the L high-pass (DMG capacitor)
: ~ i g_hp_r 0  // DC estimate for the R high-pass

// Channel 1 — square + frequency sweep
: ~ i c1_en 0 : ~ i c1_dac 0 : ~ i c1_freq 0 : ~ i c1_tmr 0
: ~ i c1_duty 0 : ~ i c1_dpos 0 : ~ i c1_len 0 : ~ i c1_lenen 0
: ~ i c1_vol 0 : ~ i c1_envdir 0 : ~ i c1_envper 0 : ~ i c1_envtmr 0
: ~ i c1_swper 0 : ~ i c1_swdir 0 : ~ i c1_swsh 0 : ~ i c1_swtmr 0 : ~ i c1_swen 0 : ~ i c1_shadow 0
// Channel 2 — square
: ~ i c2_en 0 : ~ i c2_dac 0 : ~ i c2_freq 0 : ~ i c2_tmr 0
: ~ i c2_duty 0 : ~ i c2_dpos 0 : ~ i c2_len 0 : ~ i c2_lenen 0
: ~ i c2_vol 0 : ~ i c2_envdir 0 : ~ i c2_envper 0 : ~ i c2_envtmr 0
// Channel 3 — wave (32×4-bit samples from wave RAM 0xFF30..0xFF3F)
: ~ i c3_en 0 : ~ i c3_dac 0 : ~ i c3_freq 0 : ~ i c3_tmr 0
: ~ i c3_pos 0 : ~ i c3_len 0 : ~ i c3_lenen 0 : ~ i c3_volcode 0 : ~ i c3_sample 0
// Channel 4 — noise (LFSR)
: ~ i c4_en 0 : ~ i c4_dac 0 : ~ i c4_tmr 0 : ~ i c4_lfsr 0
: ~ i c4_len 0 : ~ i c4_lenen 0 : ~ i c4_width 0 : ~ i c4_div 0 : ~ i c4_shift 0
: ~ i c4_vol 0 : ~ i c4_envdir 0 : ~ i c4_envper 0 : ~ i c4_envtmr 0

// ── PPU state ────────────────────────────────────────────────────
: ~ i g_dot 0  // dot counter within the current scanline
: ~ i g_wly 0  // window internal line counter (advances only when drawn)
: ~ i g_frames 0  // completed frames (incremented at vblank)

// ── Flag register helpers (F = Z N H C 0 0 0 0) ──────────────────
@ set_flags i z i n i h i c → v {
    : ~ i f 0
    ? != z 0 { = f | f 0x80 } {}
    ? != n 0 { = f | f 0x40 } {}
    ? != h 0 { = f | f 0x20 } {}
    ? != c 0 { = f | f 0x10 } {}
    = rf f
}

@ flag_z → i { ^ ? != 0 & rf 0x80 1 0 }

@ flag_n → i { ^ ? != 0 & rf 0x40 1 0 }

@ flag_h → i { ^ ? != 0 & rf 0x20 1 0 }

@ flag_c → i { ^ ? != 0 & rf 0x10 1 0 }

// ── Memory ────────────────────────────────────────────────────────
// The address space and its I/O page as slices of a length the compiler
// knows: a masked or constant index into one needs no check of its own, so
// a function that reads many bytes checks once, here.
inline @ ram_of inout Gb m → ( Slice u ) { ^ ( slice_prefix [u] . m ram 0x10000 ) }

inline @ io_of inout Gb m → ( Slice u ) { ^ ( slice_window [u] . m ram 0xFF00 0x100 ) }

// Raw byte access (no joypad/IO interception) — for VRAM/OAM/registers.
@ pb inout Gb m i addr → i { ^ ( slice_byte . m ram & addr 0xFFFF ) }

@ pw inout Gb m i addr i val → v { ( put . m ram & addr 0xFFFF val ) }

// Cartridge-ROM byte, masked to the ROM size (a power of two).
@ rom_byte inout Gb m i off → i {
    ^ ( slice_byte . m rom & off - ( slice_len [u] . m rom ) 1 )
}

// ── Joypad (JOYP / P1, 0xFF00) ───────────────────────────────────
// g_joyp bits (1 = pressed): 0 right,1 left,2 up,3 down,4 A,5 B,
// 6 select,7 start. The CPU selects either the d-pad (P14=0) or the
// buttons (P15=0) and reads the low nibble (0 = pressed).
@ joypad_read → i {
    : ~ i lo 0x0F
    ? == 0 & g_joysel 0x10 {  // P14 low → d-pad
        ? != 0 & g_joyp 0x01 { = lo & lo 0x0E } {}  // right
        ? != 0 & g_joyp 0x02 { = lo & lo 0x0D } {}  // left
        ? != 0 & g_joyp 0x04 { = lo & lo 0x0B } {}  // up
        ? != 0 & g_joyp 0x08 { = lo & lo 0x07 } {}  // down
    } {}
    ? == 0 & g_joysel 0x20 {  // P15 low → buttons
        ? != 0 & g_joyp 0x10 { = lo & lo 0x0E } {}  // A
        ? != 0 & g_joyp 0x20 { = lo & lo 0x0D } {}  // B
        ? != 0 & g_joyp 0x40 { = lo & lo 0x0B } {}  // select
        ? != 0 & g_joyp 0x80 { = lo & lo 0x07 } {}  // start
    } {}
    ^ | 0xC0 | & g_joysel 0x30 lo
}

@ rd8 inout Gb m i addr → i {
    : i a & addr 0xFFFF
    ? < a 0x4000 { ^ ( rom_byte m a ) } {}  // ROM bank 0
    ? < a 0x8000 { ^ ( rom_byte m + * g_rombank 0x4000 - a 0x4000 ) } {}  // banked ROM
    ? & >= a 0xA000 < a 0xC000 {  // external RAM
        ? == 0 g_ram_en { ^ 0xFF } {}
        ^ ( slice_byte . m eram + * g_rambank 0x2000 - a 0xA000 )
    } {}
    ? == a 0xFF00 { ^ ( joypad_read ) } {}
    ^ ( pb m a )
}

// MBC register writes (0x0000-0x7FFF) for MBC1 / MBC3 / MBC5.
@ mbc_write i a i b → v {
    ? == g_mbc 0 { ^ v } {}
    ? < a 0x2000 { = g_ram_en ? == & b 0x0F 0x0A 1 0 ^ v } {}  // RAM enable
    ? < a 0x4000 {  // ROM bank low
        ?? g_mbc {
            1 → { : i lo & b 0x1F = g_rombank | & g_rombank 0x60 ? == lo 0 1 lo }
            3 → { : i lo & b 0x7F = g_rombank ? == lo 0 1 lo }
            5 → { ? < a 0x3000 { = g_rombank | & g_rombank 0x100 b } { = g_rombank | & g_rombank 0xFF << & b 1 8 } }
            _ → {}
        }
        ^ v
    } {}
    ? < a 0x6000 {  // RAM bank / ROM hi
        ?? g_mbc {
            1 → { ? != 0 g_mode { = g_rambank & b 3 } { = g_rombank | & g_rombank 0x1F << & b 3 5 } }
            3 → { = g_rambank & b 3 }
            5 → { = g_rambank & b 0x0F }
            _ → {}
        }
        ^ v
    } {}
    ? == g_mbc 1 { = g_mode & b 1 } {}  // MBC1 banking mode
    ^ v
}

@ wr8 inout Gb m i addr i val → v {
    : i a & addr 0xFFFF
    : i b & val 0xFF
    ? < a 0x8000 { ( mbc_write a b ) ^ v } {}
    ? & >= a 0xA000 < a 0xC000 {  // external RAM
        ? != 0 g_ram_en {
            ( put . m eram + * g_rambank 0x2000 - a 0xA000 b )
        } {}
        ^ v
    } {}
    ? == a 0xFF00 { = g_joysel & b 0x30 ^ v } {}  // JOYP select
    // Serial: writing 0x81 to SC starts a transfer; emit SB and ack.
    ? == a 0xFF02 {
        ? == & b 0x81 0x81 {
            : i sb ( pb m 0xFF01 )
            ( string_push_char . m serial sb )
            ( pw m 0xFF01 0xFF )
            ( pw m 0xFF02 & b 0x7F )
            ( pw m 0xFF0F | ( pb m 0xFF0F ) 0x08 )
            ^ v
        } {}
        ( pw m a b )
        ^ v
    } {}
    ? == a 0xFF04 { = g_div 0 ( pw m 0xFF04 0 ) ^ v } {}  // DIV reset
    ? == a 0xFF46 {  // OAM DMA
        : i src << b 8
        : ~ i k 0
        ~ < k 160 { ( pw m + 0xFE00 k ( rd8 m + src k ) ) = k + k 1 }
        ^ v
    } {}
    // APU control registers — update channel state, then store for read-back.
    ? & >= a 0xFF10 <= a 0xFF26 { ( apu_write a b ) } {}
    ( pw m a b )
    ^ v
}

@ rd16 inout Gb m i addr → i { ^ | ( rd8 m addr ) << ( rd8 m + addr 1 ) 8 }

@ wr16 inout Gb m i addr i v → v {
    ( wr8 m addr & v 0xFF )
    ( wr8 m + addr 1 & >> v 8 0xFF )
}

@ fetch8 inout Gb m → i { : i v ( rd8 m pc ) = pc & + pc 1 0xFFFF ^ v }

@ fetch16 inout Gb m → i { : i v ( rd16 m pc ) = pc & + pc 2 0xFFFF ^ v }

// ── 16-bit register pairs ────────────────────────────────────────
@ get_bc → i { ^ | << rb 8 rc }

@ get_de → i { ^ | << rd 8 re }

@ get_hl → i { ^ | << rh 8 rl }

@ get_af → i { ^ | << ra 8 rf }

@ set_bc i v → v { = rb & >> v 8 0xFF = rc & v 0xFF }

@ set_de i v → v { = rd & >> v 8 0xFF = re & v 0xFF }

@ set_hl i v → v { = rh & >> v 8 0xFF = rl & v 0xFF }

@ set_af i v → v { = ra & >> v 8 0xFF = rf & v 0xF0 }

// 8-bit register file indexed 0..7 = B C D E H L (HL) A.
@ get_r inout Gb m i idx → i {
    ?? idx {
        0 → ^ rb
        1 → ^ rc
        2 → ^ rd
        3 → ^ re
        4 → ^ rh
        5 → ^ rl
        6 → ^ ( rd8 m ( get_hl ) )
        7 → ^ ra
        _ → ^ 0
    }
}

@ set_r inout Gb m i idx i v → v {
    : i b & v 0xFF
    ?? idx {
        0 → = rb b
        1 → = rc b
        2 → = rd b
        3 → = re b
        4 → = rh b
        5 → = rl b
        6 → ( wr8 m ( get_hl ) b )
        7 → = ra b
        _ → {}
    }
}

// ── Stack ────────────────────────────────────────────────────────
@ push16 inout Gb m i v → v {
    = sp & - sp 2 0xFFFF
    ( wr16 m sp v )
}

@ pop16 inout Gb m → i {
    : i v ( rd16 m sp )
    = sp & + sp 2 0xFFFF
    ^ v
}

// ── ALU on A ─────────────────────────────────────────────────────
@ alu_add i v → v {
    : i a ra
    : i r + a v
    ( set_flags ? == & r 0xFF 0 1 0 0 ? > + & a 0xF & v 0xF 0xF 1 0 ? > r 0xFF 1 0 )
    = ra & r 0xFF
}

@ alu_adc i v → v {
    : i a ra
    : i cy ( flag_c )
    : i r + + a v cy
    ( set_flags ? == & r 0xFF 0 1 0 0 ? > + + & a 0xF & v 0xF cy 0xF 1 0 ? > r 0xFF 1 0 )
    = ra & r 0xFF
}

@ alu_sub i v → v {
    : i a ra
    : i r - a v
    ( set_flags ? == & r 0xFF 0 1 0 1 ? < - & a 0xF & v 0xF 0 1 0 ? < r 0 1 0 )
    = ra & r 0xFF
}

@ alu_sbc i v → v {
    : i a ra
    : i cy ( flag_c )
    : i r - - a v cy
    ( set_flags ? == & r 0xFF 0 1 0 1 ? < - - & a 0xF & v 0xF cy 0 1 0 ? < r 0 1 0 )
    = ra & r 0xFF
}

@ alu_and i v → v {
    = ra & ra v
    ( set_flags ? == ra 0 1 0 0 1 0 )
}

@ alu_xor i v → v {
    = ra & ^^ ra v 0xFF
    ( set_flags ? == ra 0 1 0 0 0 0 )
}

@ alu_or i v → v {
    = ra & | ra v 0xFF
    ( set_flags ? == ra 0 1 0 0 0 0 )
}

@ alu_cp i v → v {
    : i a ra
    : i r - a v
    ( set_flags ? == & r 0xFF 0 1 0 1 ? < - & a 0xF & v 0xF 0 1 0 ? < r 0 1 0 )
}

@ alu i opn i v → v {
    ?? opn {
        0 → ( alu_add v )
        1 → ( alu_adc v )
        2 → ( alu_sub v )
        3 → ( alu_sbc v )
        4 → ( alu_and v )
        5 → ( alu_xor v )
        6 → ( alu_or v )
        7 → ( alu_cp v )
        _ → {}
    }
}

@ inc8 i v → i {
    : i r & + v 1 0xFF
    ( set_flags ? == r 0 1 0 0 ? == & v 0xF 0xF 1 0 ( flag_c ) )
    ^ r
}

@ dec8 i v → i {
    : i r & - v 1 0xFF
    ( set_flags ? == r 0 1 0 1 ? == & v 0xF 0 1 0 ( flag_c ) )
    ^ r
}

@ add_hl i rr → v {
    : i hl ( get_hl )
    : i r + hl rr
    ( set_flags ( flag_z ) 0 ? > + & hl 0xFFF & rr 0xFFF 0xFFF 1 0 ? > r 0xFFFF 1 0 )
    ( set_hl & r 0xFFFF )
}

// ── Rotates / shifts (the A-register fast forms) ─────────────────
@ do_rlca → v {
    : i c & >> ra 7 1
    = ra & | << ra 1 c 0xFF
    ( set_flags 0 0 0 c )
}

@ do_rrca → v {
    : i c & ra 1
    = ra & | >> ra 1 << c 7 0xFF
    ( set_flags 0 0 0 c )
}

@ do_rla → v {
    : i c & >> ra 7 1
    = ra & | << ra 1 ( flag_c ) 0xFF
    ( set_flags 0 0 0 c )
}

@ do_rra → v {
    : i c & ra 1
    = ra & | >> ra 1 << ( flag_c ) 7 0xFF
    ( set_flags 0 0 0 c )
}

@ do_daa → v {
    : ~ i a ra
    : ~ i adj 0
    : ~ i carry 0
    ? == ( flag_n ) 0 {
        ? | == ( flag_h ) 1 > & a 0xF 9 { = adj | adj 0x06 } {}
        ? | == ( flag_c ) 1 > a 0x99 { = adj | adj 0x60 = carry 1 } {}
        = a + a adj
    } {
        ? == ( flag_h ) 1 { = adj | adj 0x06 } {}
        ? == ( flag_c ) 1 { = adj | adj 0x60 = carry 1 } {}
        = a - a adj
    }
    = a & a 0xFF
    = ra a
    ( set_flags ? == a 0 1 0 ( flag_n ) 0 carry )
}

// ── CB-prefixed bit operations ───────────────────────────────────
@ cb_rlc i v → i { : i c & >> v 7 1 : i r & | << v 1 c 0xFF ( set_flags ? == r 0 1 0 0 0 c ) ^ r }

@ cb_rrc i v → i { : i c & v 1 : i r & | >> v 1 << c 7 0xFF ( set_flags ? == r 0 1 0 0 0 c ) ^ r }

@ cb_rl i v → i { : i c & >> v 7 1 : i r & | << v 1 ( flag_c ) 0xFF ( set_flags ? == r 0 1 0 0 0 c ) ^ r }

@ cb_rr i v → i { : i c & v 1 : i r & | >> v 1 << ( flag_c ) 7 0xFF ( set_flags ? == r 0 1 0 0 0 c ) ^ r }

@ cb_sla i v → i { : i c & >> v 7 1 : i r & << v 1 0xFF ( set_flags ? == r 0 1 0 0 0 c ) ^ r }

@ cb_sra i v → i { : i c & v 1 : i r | & >> v 1 0x7F & v 0x80 ( set_flags ? == r 0 1 0 0 0 c ) ^ r }

@ cb_swap i v → i { : i r & | >> v 4 << v 4 0xFF ( set_flags ? == r 0 1 0 0 0 0 ) ^ r }

@ cb_srl i v → i { : i c & v 1 : i r & >> v 1 0x7F ( set_flags ? == r 0 1 0 0 0 c ) ^ r }

@ cb_op i opn i v → i {
    ?? opn {
        0 → ^ ( cb_rlc v )
        1 → ^ ( cb_rrc v )
        2 → ^ ( cb_rl v )
        3 → ^ ( cb_rr v )
        4 → ^ ( cb_sla v )
        5 → ^ ( cb_sra v )
        6 → ^ ( cb_swap v )
        7 → ^ ( cb_srl v )
        _ → ^ v
    }
}

@ exec_cb inout Gb m → i {
    : i op ( fetch8 m )
    : i x & >> op 6 3  // 0=rot/shift 1=BIT 2=RES 3=SET
    : i y & >> op 3 7  // op index / bit number
    : i z & op 7  // register
    : i v ( get_r m z )
    : ~ i cyc ? == z 6 16 8
    ?? x {
        0 → { ( set_r m z ( cb_op y v ) ) }
        1 → {  // BIT y,r — Z = !(v & (1<<y)), N=0, H=1, C preserved
            ( set_flags ? == 0 & v << 1 y 1 0 0 1 ( flag_c ) )
            = cyc ? == z 6 12 8
        }
        2 → { ( set_r m z & v ^^ << 1 y 0xFF ) }  // RES
        3 → { ( set_r m z | v << 1 y ) }  // SET
        _ → {}
    }
    ^ cyc
}

// ── Interrupts ───────────────────────────────────────────────────
// Service the highest-priority pending+enabled interrupt, if IME.
// Returns cycles consumed (20 on dispatch, else 0).
@ service_interrupts inout Gb m → i {
    : ( Slice u ) io ( io_of m )
    : i iflag ( slice_byte io 0x0F )
    : i ie ( slice_byte io 0xFF )
    : i pend & & iflag ie 0x1F
    ? == pend 0 { ^ 0 } {}
    // Any pending+enabled interrupt wakes HALT regardless of IME.
    = g_halt 0
    ? == g_ime 0 { ^ 0 } {}
    : ~ i bit 0
    : ~ i vec 0
    ? != 0 & pend 0x01 { = bit 0x01 = vec 0x40 }
    { ? != 0 & pend 0x02 { = bit 0x02 = vec 0x48 }
        { ? != 0 & pend 0x04 { = bit 0x04 = vec 0x50 }
            { ? != 0 & pend 0x08 { = bit 0x08 = vec 0x58 }
                { = bit 0x10 = vec 0x60 } } } }
    = g_ime 0
    ( wr8 m 0xFF0F & iflag ^^ bit 0xFF )
    ( push16 m pc )
    = pc vec
    // Invariant: the halt bug's "PC fails to advance once" applies to
    // the next SEQUENTIAL fetch. An interrupt dispatch replaces that
    // fetch with the handler's — the replay must never leak into the
    // handler (it would double its first instruction and skew SP).
    = g_halt_bug 0
    ^ 20
}

// ── Timer ────────────────────────────────────────────────────────
// DIV is the high byte of a 16-bit counter clocked every T-cycle.
// TIMA increments on the falling edge of a specific bit of the 16-bit DIV
// counter (DMG behaviour) — NOT on a free-running accumulator. The bit is
// selected by TAC: clock 00→bit 9 (4096 Hz), 01→bit 3, 10→bit 5, 11→bit 7.
// The number of falling edges of bit `b` while the counter advances from
// `old` to `new` is (new >> (b+1)) − (old >> (b+1)); we keep the counter
// unmasked across the step so a 16-bit wrap still counts its edges, then
// mask DIV for storage. Tying the timer to DIV's absolute phase (rather
// than a private accumulator) is what keeps timer-IRQ-driven games — e.g.
// Tobu Tobu Girl — in sync with real hardware.
@ tick_timer inout Gb m i cyc → v {
    : ( Slice u ) io ( io_of m )
    : i old g_div
    : i new + old cyc
    = g_div & new 0xFFFF
    ( slice_put [u] io 0x04 # u & >> new 8 0xFF )
    : i tac ( slice_byte io 0x07 )
    ? == & tac 0x04 0 { ^ v } {}
    : i sel & tac 3
    : i sh ? == sel 0 10 ? == sel 1 4 ? == sel 2 6 8
    : ~ i edges - >> new sh >> old sh
    ~ > edges 0 {
        : i t + ( slice_byte io 0x05 ) 1
        ? > t 0xFF {
            ( slice_put [u] io 0x05 # u ( slice_byte io 0x06 ) )
            ( slice_put [u] io 0x0F # u | ( slice_byte io 0x0F ) 0x04 )
        } {
            ( slice_put [u] io 0x05 # u & t 0xFF )
        }
        = edges - edges 1
    }
}

// ── APU (sound) ──────────────────────────────────────────────────
// Square duty: 1 when the wave is high at step `pos` (MSB-first patterns).
@ duty_bit i duty i pos → i {
    : i pat ?? duty { 0 → 0x01 1 → 0x81 2 → 0x87 3 → 0x7E _ → 0x81 }
    ^ & >> pat - 7 pos 1
}

// Current 4-bit wave-RAM nibble for channel 3 at its sample position.
@ wave_nibble inout Gb m → i {
    : i byte ( pb m + 0xFF30 >> c3_pos 1 )
    ^ ? == 0 & c3_pos 1 & >> byte 4 15 & byte 15
}

// Per-channel digital level 0..15 (0 when off), mapped to a centred
// analogue swing −15..+15 (0 when the DAC is off — avoids DC pops).
@ sq_level i en i dac i duty i dpos i vol → i {
    ? | == en 0 == dac 0 { ^ 0 } {}
    ^ - * ? != 0 ( duty_bit duty dpos ) vol 0 2 15
}

@ ch3_level → i {
    ? | == c3_en 0 == c3_dac 0 { ^ 0 } {}
    : i out ? == c3_volcode 0 0 >> c3_sample - c3_volcode 1
    ^ - * out 2 15
}

@ ch4_level → i {
    ? | == c4_en 0 == c4_dac 0 { ^ 0 } {}
    ^ - * ? == 0 & c4_lfsr 1 c4_vol 0 2 15
}

// Mix the four channels into one packed-stereo sample and push it.
@ apu_sample inout Gb m → v {
    ? >= g_audio_len ( slice_len [i] . m audio ) { ^ v } {}
    : i a1 ( sq_level c1_en c1_dac c1_duty c1_dpos c1_vol )
    : i a2 ( sq_level c2_en c2_dac c2_duty c2_dpos c2_vol )
    : i a3 ( ch3_level )
    : i a4 ( ch4_level )
    : i lv | & >> g_nr50 4 7 0  // left master volume 0..7
    : i rv & g_nr50 7  // right master volume 0..7
    : ~ i l 0
    : ~ i r 0
    ? != 0 & g_nr51 0x10 { = l + l a1 } {}
    ? != 0 & g_nr51 0x20 { = l + l a2 } {}
    ? != 0 & g_nr51 0x40 { = l + l a3 } {}
    ? != 0 & g_nr51 0x80 { = l + l a4 } {}
    ? != 0 & g_nr51 0x01 { = r + r a1 } {}
    ? != 0 & g_nr51 0x02 { = r + r a2 } {}
    ? != 0 & g_nr51 0x04 { = r + r a3 } {}
    ? != 0 & g_nr51 0x08 { = r + r a4 } {}
    // sum −60..60 × (vol+1) × 34 → ±~32600; clamp to i16.
    = l * * l + lv 1 34
    = r * * r + rv 1 34
    // Integer one-pole high-pass (~15 Hz) — emulates the DMG output
    // capacitor, removing the DC step that channel on/off would otherwise
    // leave (which clicks/pops and wastes headroom).
    = g_hp_l + g_hp_l / - l g_hp_l 512
    = g_hp_r + g_hp_r / - r g_hp_r 512
    = l - l g_hp_l
    = r - r g_hp_r
    ? > l 32767 { = l 32767 } {} ? < l -32767 { = l -32767 } {}
    ? > r 32767 { = r 32767 } {} ? < r -32767 { = r -32767 } {}
    ( slice_put [i] . m audio g_audio_len | & l 0xFFFF << & r 0xFFFF 16 )
    = g_audio_len + g_audio_len 1
}

// Frequency-sweep recompute for channel 1; returns the candidate freq.
@ sweep_calc → i {
    : i d >> c1_shadow c1_swsh
    ^ ? != 0 c1_swdir - c1_shadow d + c1_shadow d
}

@ sweep_tick → v {
    ? == c1_swtmr 0 {} {
        = c1_swtmr - c1_swtmr 1
        ? == c1_swtmr 0 {
            = c1_swtmr ? != 0 c1_swper c1_swper 8
            ? & != 0 c1_swen != 0 c1_swper {
                : i nf ( sweep_calc )
                ? > nf 2047 { = c1_en 0 } {
                    ? != 0 c1_swsh {
                        = c1_freq nf = c1_shadow nf
                        ? > ( sweep_calc ) 2047 { = c1_en 0 } {}
                    } {}
                }
            } {}
        } {}
    }
}

// Frame sequencer: length @256 Hz (steps 0,2,4,6), sweep @128 Hz (2,6),
// envelope @64 Hz (step 7).
@ len_tick → v {
    ? & != 0 c1_lenen != 0 c1_len { = c1_len - c1_len 1 ? == c1_len 0 { = c1_en 0 } {} } {}
    ? & != 0 c2_lenen != 0 c2_len { = c2_len - c2_len 1 ? == c2_len 0 { = c2_en 0 } {} } {}
    ? & != 0 c3_lenen != 0 c3_len { = c3_len - c3_len 1 ? == c3_len 0 { = c3_en 0 } {} } {}
    ? & != 0 c4_lenen != 0 c4_len { = c4_len - c4_len 1 ? == c4_len 0 { = c4_en 0 } {} } {}
}

@ env_tick → v {
    ? != 0 c1_envper { = c1_envtmr - c1_envtmr 1
        ? == c1_envtmr 0 { = c1_envtmr c1_envper
            ? & != 0 c1_envdir < c1_vol 15 { = c1_vol + c1_vol 1 } {}
            ? & == 0 c1_envdir > c1_vol 0 { = c1_vol - c1_vol 1 } {} } {} } {}
    ? != 0 c2_envper { = c2_envtmr - c2_envtmr 1
        ? == c2_envtmr 0 { = c2_envtmr c2_envper
            ? & != 0 c2_envdir < c2_vol 15 { = c2_vol + c2_vol 1 } {}
            ? & == 0 c2_envdir > c2_vol 0 { = c2_vol - c2_vol 1 } {} } {} } {}
    ? != 0 c4_envper { = c4_envtmr - c4_envtmr 1
        ? == c4_envtmr 0 { = c4_envtmr c4_envper
            ? & != 0 c4_envdir < c4_vol 15 { = c4_vol + c4_vol 1 } {}
            ? & == 0 c4_envdir > c4_vol 0 { = c4_vol - c4_vol 1 } {} } {} } {}
}

@ fs_step → v {
    ? | == g_fs_step 0 | == g_fs_step 2 | == g_fs_step 4 == g_fs_step 6 { ( len_tick ) } {}
    ? | == g_fs_step 2 == g_fs_step 6 { ( sweep_tick ) } {}
    ? == g_fs_step 7 { ( env_tick ) } {}
    = g_fs_step & + g_fs_step 1 7
}

// Noise period divisor: 0→8, else n×16.
@ noise_div i n → i { ^ ? == n 0 8 * n 16 }

// Advance all channels + the frame sequencer + the resampler by `cyc`.
@ tick_apu inout Gb m i cyc → v {
    ? == g_apu_on 0 { ^ v } {}
    // Channel 1 square
    ? != 0 c1_en {
        = c1_tmr - c1_tmr cyc
        ~ <= c1_tmr 0 { = c1_tmr + c1_tmr * - 2048 c1_freq 4 = c1_dpos & + c1_dpos 1 7 }
    } {}
    // Channel 2 square
    ? != 0 c2_en {
        = c2_tmr - c2_tmr cyc
        ~ <= c2_tmr 0 { = c2_tmr + c2_tmr * - 2048 c2_freq 4 = c2_dpos & + c2_dpos 1 7 }
    } {}
    // Channel 3 wave
    ? != 0 c3_en {
        = c3_tmr - c3_tmr cyc
        ~ <= c3_tmr 0 { = c3_tmr + c3_tmr * - 2048 c3_freq 2 = c3_pos & + c3_pos 1 31 = c3_sample ( wave_nibble m ) }
    } {}
    // Channel 4 noise
    ? != 0 c4_en {
        = c4_tmr - c4_tmr cyc
        ~ <= c4_tmr 0 {
            = c4_tmr + c4_tmr << ( noise_div c4_div ) c4_shift
            : i x & ^^ c4_lfsr >> c4_lfsr 1 1
            = c4_lfsr | >> c4_lfsr 1 << x 14
            ? != 0 c4_width { = c4_lfsr | & c4_lfsr 0xBF << x 6 } {}
        }
    } {}
    // Frame sequencer @ 512 Hz (8192 T-cycles)
    : ~ i fs + g_fs_acc cyc
    ~ >= fs 8192 { = fs - fs 8192 ( fs_step ) }
    = g_fs_acc fs
    // Resample to g_smp_rate
    : ~ i acc + g_smp_acc * cyc g_smp_rate
    ~ >= acc 4194304 { = acc - acc 4194304 ( apu_sample m ) }
    = g_smp_acc acc
}

// ── APU register writes (0xFF10..0xFF26, wave RAM 0xFF30..0xFF3F) ──
@ apu_trigger1 → v {
    ? != 0 c1_dac { = c1_en 1 } {}
    ? == c1_len 0 { = c1_len 64 } {}
    = c1_tmr * - 2048 c1_freq 4
    = c1_envtmr c1_envper
    = c1_shadow c1_freq
    = c1_swtmr ? != 0 c1_swper c1_swper 8
    = c1_swen ? | != 0 c1_swper != 0 c1_swsh 1 0
    ? != 0 c1_swsh { ? > ( sweep_calc ) 2047 { = c1_en 0 } {} } {}
}

@ apu_trigger2 → v {
    ? != 0 c2_dac { = c2_en 1 } {}
    ? == c2_len 0 { = c2_len 64 } {}
    = c2_tmr * - 2048 c2_freq 4
    = c2_envtmr c2_envper
}

@ apu_trigger3 → v {
    ? != 0 c3_dac { = c3_en 1 } {}
    ? == c3_len 0 { = c3_len 256 } {}
    = c3_tmr * - 2048 c3_freq 2
    = c3_pos 0
}

@ apu_trigger4 → v {
    ? != 0 c4_dac { = c4_en 1 } {}
    ? == c4_len 0 { = c4_len 64 } {}
    = c4_tmr << ( noise_div c4_div ) c4_shift
    = c4_envtmr c4_envper
    = c4_lfsr 0x7FFF
}

@ apu_write i a i b → v {
    ? == g_apu_on 0 { ? != a 0xFF26 { ? & >= a 0xFF30 <= a 0xFF3F {} { ^ v } } {} } {}
    ?? a {
        0xFF10 → {  // NR10 sweep
            = c1_swper & >> b 4 7 = c1_swdir & >> b 3 1 = c1_swsh & b 7
        }
        0xFF11 → { = c1_duty & >> b 6 3 = c1_len - 64 & b 63 }  // NR11 duty/len
        0xFF12 → {  // NR12 envelope
            = c1_vol & >> b 4 15 = c1_envdir & >> b 3 1 = c1_envper & b 7
            = c1_dac ? != 0 & b 0xF8 1 0 ? == c1_dac 0 { = c1_en 0 } {}
        }
        0xFF13 → { = c1_freq | & c1_freq 0x700 b }  // NR13 freq lo
        0xFF14 → {  // NR14 freq hi / trigger / len-en
            = c1_freq | & c1_freq 0xFF << & b 7 8
            = c1_lenen & >> b 6 1
            ? != 0 & b 0x80 { ( apu_trigger1 ) } {}
        }
        0xFF16 → { = c2_duty & >> b 6 3 = c2_len - 64 & b 63 }  // NR21
        0xFF17 → {  // NR22
            = c2_vol & >> b 4 15 = c2_envdir & >> b 3 1 = c2_envper & b 7
            = c2_dac ? != 0 & b 0xF8 1 0 ? == c2_dac 0 { = c2_en 0 } {}
        }
        0xFF18 → { = c2_freq | & c2_freq 0x700 b }  // NR23
        0xFF19 → {  // NR24
            = c2_freq | & c2_freq 0xFF << & b 7 8
            = c2_lenen & >> b 6 1
            ? != 0 & b 0x80 { ( apu_trigger2 ) } {}
        }
        0xFF1A → { = c3_dac & >> b 7 1 ? == c3_dac 0 { = c3_en 0 } {} }  // NR30 DAC
        0xFF1B → { = c3_len - 256 b }  // NR31 length
        0xFF1C → { = c3_volcode & >> b 5 3 }  // NR32 volume code
        0xFF1D → { = c3_freq | & c3_freq 0x700 b }  // NR33
        0xFF1E → {  // NR34
            = c3_freq | & c3_freq 0xFF << & b 7 8
            = c3_lenen & >> b 6 1
            ? != 0 & b 0x80 { ( apu_trigger3 ) } {}
        }
        0xFF20 → { = c4_len - 64 & b 63 }  // NR41 length
        0xFF21 → {  // NR42 envelope
            = c4_vol & >> b 4 15 = c4_envdir & >> b 3 1 = c4_envper & b 7
            = c4_dac ? != 0 & b 0xF8 1 0 ? == c4_dac 0 { = c4_en 0 } {}
        }
        0xFF22 → { = c4_shift & >> b 4 15 = c4_width & >> b 3 1 = c4_div & b 7 }  // NR43
        0xFF23 → {  // NR44 trigger / len-en
            = c4_lenen & >> b 6 1
            ? != 0 & b 0x80 { ( apu_trigger4 ) } {}
        }
        0xFF24 → { = g_nr50 b }  // NR50 master vol
        0xFF25 → { = g_nr51 b }  // NR51 panning
        0xFF26 → {  // NR52 power
            : i was g_apu_on
            = g_apu_on & >> b 7 1
            ? & != 0 was == g_apu_on 0 {  // power-off → reset
                = g_nr50 0 = g_nr51 0
                = c1_en 0 = c2_en 0 = c3_en 0 = c4_en 0
            } {}
        }
        _ → {}
    }
}

// ── Main instruction step. Returns T-cycles consumed. ────────────
@ step inout Gb m → i {
    // EI takes effect after the instruction following it.
    : i ime_apply g_ime_next
    = g_ime_next 0

    : i op ( fetch8 m )
    // The HALT bug: PC fails to advance once after a HALT with IME=0
    // and a pending interrupt — re-read the same opcode byte.
    ? != g_halt_bug 0 { = g_halt_bug 0 = pc & - pc 1 0xFFFF } {}

    : ~ i cyc 4

    // LD r,r' block (0x40..0x7F, 0x76 = HALT).
    ? & >= op 0x40 <= op 0x7F {
        ? == op 0x76 {
            = g_halt 1
            ? == g_ime 0 {
                ? != 0 & & ( rd8 m 0xFF0F ) ( rd8 m 0xFFFF ) 0x1F {
                    ? != ime_apply 0 {
                        // EI immediately before HALT with an interrupt
                        // already pending: NOT the halt bug (Pan Docs).
                        // IME rises right after this instruction, the
                        // interrupt is serviced normally, and the pushed
                        // return address is the HALT itself — the handler
                        // returns to the HALT, which then sleeps with the
                        // interrupt already consumed. Rewind PC onto the
                        // HALT so service_interrupts pushes its address.
                        //
                        // The previous behaviour set g_halt_bug here; the
                        // flag then survived the interrupt dispatch and
                        // replayed the HANDLER's first instruction (PC
                        // failed to advance once inside the handler). For
                        // Tobu Tobu Girl that doubled the handler's
                        // PUSH HL, skewing the stack by 2 — RETI returned
                        // into WRAM data and the game crashed to a RST 38
                        // loop. The race (IF rising in HALT's own 4-cycle
                        // window after EI) hits ~once per 3000 idle
                        // frames, the observed deterministic ~90 s hang.
                        = g_halt 0
                        = pc & - pc 1 0xFFFF
                    } {
                        = g_halt_bug 1 = g_halt 0
                    }
                } {}
            } {}
        } {
            ( set_r m & >> op 3 7 ( get_r m & op 7 ) )
            = cyc ? | == & op 7 6 == & >> op 3 7 6 8 4
        }
        ? != ime_apply 0 { = g_ime 1 } {}
        ^ cyc
    } {}

    // ALU A,r block (0x80..0xBF).
    ? & >= op 0x80 <= op 0xBF {
        ( alu & >> op 3 7 ( get_r m & op 7 ) )
        = cyc ? == & op 7 6 8 4
        ? != ime_apply 0 { = g_ime 1 } {}
        ^ cyc
    } {}

    ?? op {
        0x00 → {}
        0x10 → { ( fetch8 m ) }  // STOP (treat as 2-byte NOP)
        0x76 → {}  // (handled above)
        0xCB → { = cyc ( exec_cb m ) }

        // 16-bit immediate loads.
        0x01 → { ( set_bc ( fetch16 m ) ) = cyc 12 }
        0x11 → { ( set_de ( fetch16 m ) ) = cyc 12 }
        0x21 → { ( set_hl ( fetch16 m ) ) = cyc 12 }
        0x31 → { = sp ( fetch16 m ) = cyc 12 }

        // LD (rr),A / LD A,(rr) and the HL+/HL- forms.
        0x02 → { ( wr8 m ( get_bc ) ra ) = cyc 8 }
        0x12 → { ( wr8 m ( get_de ) ra ) = cyc 8 }
        0x22 → { ( wr8 m ( get_hl ) ra ) ( set_hl & + ( get_hl ) 1 0xFFFF ) = cyc 8 }
        0x32 → { ( wr8 m ( get_hl ) ra ) ( set_hl & - ( get_hl ) 1 0xFFFF ) = cyc 8 }
        0x0A → { = ra ( rd8 m ( get_bc ) ) = cyc 8 }
        0x1A → { = ra ( rd8 m ( get_de ) ) = cyc 8 }
        0x2A → { = ra ( rd8 m ( get_hl ) ) ( set_hl & + ( get_hl ) 1 0xFFFF ) = cyc 8 }
        0x3A → { = ra ( rd8 m ( get_hl ) ) ( set_hl & - ( get_hl ) 1 0xFFFF ) = cyc 8 }

        // INC/DEC 16-bit.
        0x03 → { ( set_bc & + ( get_bc ) 1 0xFFFF ) = cyc 8 }
        0x13 → { ( set_de & + ( get_de ) 1 0xFFFF ) = cyc 8 }
        0x23 → { ( set_hl & + ( get_hl ) 1 0xFFFF ) = cyc 8 }
        0x33 → { = sp & + sp 1 0xFFFF = cyc 8 }
        0x0B → { ( set_bc & - ( get_bc ) 1 0xFFFF ) = cyc 8 }
        0x1B → { ( set_de & - ( get_de ) 1 0xFFFF ) = cyc 8 }
        0x2B → { ( set_hl & - ( get_hl ) 1 0xFFFF ) = cyc 8 }
        0x3B → { = sp & - sp 1 0xFFFF = cyc 8 }

        // INC/DEC 8-bit (operands B C D E H L (HL) A by opcode>>3).
        0x04 → { = rb ( inc8 rb ) }
        0x0C → { = rc ( inc8 rc ) }
        0x14 → { = rd ( inc8 rd ) }
        0x1C → { = re ( inc8 re ) }
        0x24 → { = rh ( inc8 rh ) }
        0x2C → { = rl ( inc8 rl ) }
        0x34 → { ( wr8 m ( get_hl ) ( inc8 ( rd8 m ( get_hl ) ) ) ) = cyc 12 }
        0x3C → { = ra ( inc8 ra ) }
        0x05 → { = rb ( dec8 rb ) }
        0x0D → { = rc ( dec8 rc ) }
        0x15 → { = rd ( dec8 rd ) }
        0x1D → { = re ( dec8 re ) }
        0x25 → { = rh ( dec8 rh ) }
        0x2D → { = rl ( dec8 rl ) }
        0x35 → { ( wr8 m ( get_hl ) ( dec8 ( rd8 m ( get_hl ) ) ) ) = cyc 12 }
        0x3D → { = ra ( dec8 ra ) }

        // LD r,d8.
        0x06 → { = rb ( fetch8 m ) = cyc 8 }
        0x0E → { = rc ( fetch8 m ) = cyc 8 }
        0x16 → { = rd ( fetch8 m ) = cyc 8 }
        0x1E → { = re ( fetch8 m ) = cyc 8 }
        0x26 → { = rh ( fetch8 m ) = cyc 8 }
        0x2E → { = rl ( fetch8 m ) = cyc 8 }
        0x36 → { ( wr8 m ( get_hl ) ( fetch8 m ) ) = cyc 12 }
        0x3E → { = ra ( fetch8 m ) = cyc 8 }

        // Rotates on A.
        0x07 → { ( do_rlca ) }
        0x0F → { ( do_rrca ) }
        0x17 → { ( do_rla ) }
        0x1F → { ( do_rra ) }

        // Misc accumulator/flag ops.
        0x27 → { ( do_daa ) }
        0x2F → { = ra & ^^ ra 0xFF 0xFF ( set_flags ( flag_z ) 1 1 ( flag_c ) ) }  // CPL
        0x37 → { ( set_flags ( flag_z ) 0 0 1 ) }  // SCF
        0x3F → { ( set_flags ( flag_z ) 0 0 ? == ( flag_c ) 0 1 0 ) }  // CCF

        // ADD HL,rr.
        0x09 → { ( add_hl ( get_bc ) ) = cyc 8 }
        0x19 → { ( add_hl ( get_de ) ) = cyc 8 }
        0x29 → { ( add_hl ( get_hl ) ) = cyc 8 }
        0x39 → { ( add_hl sp ) = cyc 8 }

        // LD (a16),SP.
        0x08 → { : i a ( fetch16 m ) ( wr16 m a sp ) = cyc 20 }

        // Relative jumps.
        0x18 → { ( do_jr m T ) = cyc 12 }
        0x20 → { = cyc ? ( do_jr m == ( flag_z ) 0 ) 12 8 }
        0x28 → { = cyc ? ( do_jr m == ( flag_z ) 1 ) 12 8 }
        0x30 → { = cyc ? ( do_jr m == ( flag_c ) 0 ) 12 8 }
        0x38 → { = cyc ? ( do_jr m == ( flag_c ) 1 ) 12 8 }

        // ALU A,d8.
        0xC6 → { ( alu_add ( fetch8 m ) ) = cyc 8 }
        0xCE → { ( alu_adc ( fetch8 m ) ) = cyc 8 }
        0xD6 → { ( alu_sub ( fetch8 m ) ) = cyc 8 }
        0xDE → { ( alu_sbc ( fetch8 m ) ) = cyc 8 }
        0xE6 → { ( alu_and ( fetch8 m ) ) = cyc 8 }
        0xEE → { ( alu_xor ( fetch8 m ) ) = cyc 8 }
        0xF6 → { ( alu_or ( fetch8 m ) ) = cyc 8 }
        0xFE → { ( alu_cp ( fetch8 m ) ) = cyc 8 }

        // PUSH / POP.
        0xC1 → { ( set_bc ( pop16 m ) ) = cyc 12 }
        0xD1 → { ( set_de ( pop16 m ) ) = cyc 12 }
        0xE1 → { ( set_hl ( pop16 m ) ) = cyc 12 }
        0xF1 → { ( set_af ( pop16 m ) ) = cyc 12 }
        0xC5 → { ( push16 m ( get_bc ) ) = cyc 16 }
        0xD5 → { ( push16 m ( get_de ) ) = cyc 16 }
        0xE5 → { ( push16 m ( get_hl ) ) = cyc 16 }
        0xF5 → { ( push16 m ( get_af ) ) = cyc 16 }

        // Absolute jumps.
        0xC3 → { = pc ( fetch16 m ) = cyc 16 }
        0xE9 → { = pc ( get_hl ) }
        0xC2 → { = cyc ? ( do_jp m == ( flag_z ) 0 ) 16 12 }
        0xCA → { = cyc ? ( do_jp m == ( flag_z ) 1 ) 16 12 }
        0xD2 → { = cyc ? ( do_jp m == ( flag_c ) 0 ) 16 12 }
        0xDA → { = cyc ? ( do_jp m == ( flag_c ) 1 ) 16 12 }

        // CALL.
        0xCD → { : i a ( fetch16 m ) ( push16 m pc ) = pc a = cyc 24 }
        0xC4 → { = cyc ? ( do_call m == ( flag_z ) 0 ) 24 12 }
        0xCC → { = cyc ? ( do_call m == ( flag_z ) 1 ) 24 12 }
        0xD4 → { = cyc ? ( do_call m == ( flag_c ) 0 ) 24 12 }
        0xDC → { = cyc ? ( do_call m == ( flag_c ) 1 ) 24 12 }

        // RET / RETI.
        0xC9 → { = pc ( pop16 m ) = cyc 16 }
        0xD9 → { = pc ( pop16 m ) = g_ime 1 = cyc 16 }
        0xC0 → { = cyc ? ( do_ret m == ( flag_z ) 0 ) 20 8 }
        0xC8 → { = cyc ? ( do_ret m == ( flag_z ) 1 ) 20 8 }
        0xD0 → { = cyc ? ( do_ret m == ( flag_c ) 0 ) 20 8 }
        0xD8 → { = cyc ? ( do_ret m == ( flag_c ) 1 ) 20 8 }

        // RST.
        0xC7 → { ( push16 m pc ) = pc 0x00 = cyc 16 }
        0xCF → { ( push16 m pc ) = pc 0x08 = cyc 16 }
        0xD7 → { ( push16 m pc ) = pc 0x10 = cyc 16 }
        0xDF → { ( push16 m pc ) = pc 0x18 = cyc 16 }
        0xE7 → { ( push16 m pc ) = pc 0x20 = cyc 16 }
        0xEF → { ( push16 m pc ) = pc 0x28 = cyc 16 }
        0xF7 → { ( push16 m pc ) = pc 0x30 = cyc 16 }
        0xFF → { ( push16 m pc ) = pc 0x38 = cyc 16 }

        // High RAM / IO direct loads.
        0xE0 → { ( wr8 m + 0xFF00 ( fetch8 m ) ra ) = cyc 12 }  // LDH (a8),A
        0xF0 → { = ra ( rd8 m + 0xFF00 ( fetch8 m ) ) = cyc 12 }  // LDH A,(a8)
        0xE2 → { ( wr8 m + 0xFF00 rc ra ) = cyc 8 }  // LD (C),A
        0xF2 → { = ra ( rd8 m + 0xFF00 rc ) = cyc 8 }  // LD A,(C)
        0xEA → { ( wr8 m ( fetch16 m ) ra ) = cyc 16 }  // LD (a16),A
        0xFA → { = ra ( rd8 m ( fetch16 m ) ) = cyc 16 }  // LD A,(a16)

        // SP arithmetic.
        0xE8 → { ( add_sp_e m ) = cyc 16 }  // ADD SP,r8
        0xF8 → { ( ld_hl_sp_e m ) = cyc 12 }  // LD HL,SP+r8
        0xF9 → { = sp ( get_hl ) = cyc 8 }  // LD SP,HL

        // Interrupt enable/disable.
        0xF3 → { = g_ime 0 = g_ime_next 0 }  // DI
        0xFB → { = g_ime_next 1 }  // EI (delayed)

        _ → { ( bad_op op ) }
    }

    ? != ime_apply 0 { = g_ime 1 } {}
    ^ cyc
}

// Signed relative jump; `cond` gates the branch. Returns cond (so the
// caller can pick taken/not-taken cycles).
@ do_jr inout Gb m b cond → b {
    : i off ( fetch8 m )
    ? cond {
        : i so ? > off 127 - off 256 off
        = pc & + pc so 0xFFFF
    } {}
    ^ cond
}

@ do_jp inout Gb m b cond → b {
    : i a ( fetch16 m )
    ? cond { = pc a } {}
    ^ cond
}

@ do_call inout Gb m b cond → b {
    : i a ( fetch16 m )
    ? cond { ( push16 m pc ) = pc a } {}
    ^ cond
}

@ do_ret inout Gb m b cond → b {
    ? cond { = pc ( pop16 m ) } {}
    ^ cond
}

// ADD SP,r8 — 16-bit SP plus a signed byte; flags from the low byte add.
@ add_sp_e inout Gb m → v {
    : i off ( fetch8 m )
    : i so ? > off 127 - off 256 off
    : i r & + sp so 0xFFFF
    ( set_flags 0 0 ? > + & sp 0xF & off 0xF 0xF 1 0 ? > + & sp 0xFF & off 0xFF 0xFF 1 0 )
    = sp r
}

@ ld_hl_sp_e inout Gb m → v {
    : i off ( fetch8 m )
    : i so ? > off 127 - off 256 off
    ( set_flags 0 0 ? > + & sp 0xF & off 0xF 0xF 1 0 ? > + & sp 0xFF & off 0xFF 0xFF 1 0 )
    ( set_hl & + sp so 0xFFFF )
}

@ bad_op i op → v {
    ( nurl_print `\nUNIMPLEMENTED opcode 0x` )
    ( nurl_print ( nurl_str_int op ) )
    ( nurl_print ` at pc=` ) ( nurl_print ( nurl_str_int pc ) ) ( nurl_print `\n` )
}

// ── Boot: post-DMG-bootrom register + IO state ───────────────────
@ boot_state inout Gb m → v {
    = ra 0x01 = rf 0xB0
    = rb 0x00 = rc 0x13
    = rd 0x00 = re 0xD8
    = rh 0x01 = rl 0x4D
    = sp 0xFFFE
    = pc 0x0100
    = g_ime 0
    = g_div 0xABCC  // internal divider at DMG boot-ROM handoff
    ( pw m 0xFF04 0xAB )  // DIV (high byte of g_div)
    ( pw m 0xFF05 0x00 )  // TIMA
    ( pw m 0xFF06 0x00 )  // TMA
    ( pw m 0xFF07 0x00 )  // TAC
    ( pw m 0xFF0F 0xE1 )  // IF
    ( pw m 0xFF40 0x91 )  // LCDC
    ( pw m 0xFF41 0x85 )  // STAT
    ( pw m 0xFF44 0x00 )  // LY
    ( pw m 0xFF47 0xFC )  // BGP
    ( pw m 0xFFFF 0x00 )  // IE
}

// ── PPU (background / window / sprites) ──────────────────────────
//
// A whole-frame renderer driven off the scanline timing: the dot counter
// advances LY through 0..153, fires the vblank + STAT interrupts, and at
// the start of vblank renders the completed frame from the current VRAM /
// OAM / register state into `g_fb`. Sufficient for static reference
// images (dmg-acid2); mid-scanline register tricks are out of scope.

// The row of a background/window tile at (px,py) in the 256×256 map space
// rooted at `map_base`: its low bit plane, and its high one above it.
@ tile_row_at ( Slice u ) ram i map_base i unsigned_data i px i py → i {
    : i tx & >> px 3 31
    : i ty & >> py 3 31
    : i tile_idx ( slice_byte ram & + map_base + * ty 32 tx 0xFFFF )
    : i signed_idx ? > tile_idx 127 - tile_idx 256 tile_idx
    : i tile_addr ? != 0 unsigned_data + 0x8000 * tile_idx 16 + 0x9000 * signed_idx 16
    : i at_row & + tile_addr * & py 7 2 0xFFFF
    ^ | ( slice_byte ram at_row ) << ( slice_byte ram | at_row 1 ) 8
}

// One stretch of a scanline, [x0, x1) of its 160 pixels, from the map at
// `map_base`: pixel x shows column px0 + x and row py of the map space.
@ ppu_run ( Slice u ) ram ( Slice u ) bgi ( Slice u ) line i map_base i unsigned_data i bgp i px0 i py i x0 i x1 → v {
    : ~ i x x0
    ~ < x x1 {
        // One tile, up to the next multiple of 8 in the map or the end: its
        // two bit planes, the pixel to draw at bit 7 of each.
        : i px & + px0 x 0xFF
        : ~ i row << ( tile_row_at ram map_base unsigned_data px py ) & px 7
        : i left - 8 & px 7
        : i n ? > left - x1 x - x1 x left
        : ( Slice u ) idx_to ( slice_window [u] bgi x n )
        : ( Slice u ) shade_to ( slice_window [u] line x n )
        : ~ i k 0
        ~ < k n {
            : i cidx | & >> row 14 2 & >> row 7 1
            ( slice_put [u] idx_to k # u cidx )
            ( slice_put [u] shade_to k # u & >> bgp * cidx 2 3 )
            = row << row 1
            = k + k 1
        }
        = x + x n
    }
}

@ ppu_render_bg inout Gb m i y → v {
    : ( Slice u ) ram ( ram_of m )
    : ( Slice u ) bgi ( slice_prefix [u] . m bgidx 160 )
    : ( Slice u ) line ( slice_window [u] . m fb * y 160 160 )
    : i lcdc ( slice_byte ram 0xFF40 )
    : i bgp ( slice_byte ram 0xFF47 )
    : i scx ( slice_byte ram 0xFF43 )
    : i scy ( slice_byte ram 0xFF42 )
    : i wy ( slice_byte ram 0xFF4A )
    : i wx ( slice_byte ram 0xFF4B )
    : i bg_on & lcdc 0x01
    : i win_on & lcdc 0x20
    : i bg_map ? != 0 & lcdc 0x08 0x9C00 0x9800
    : i win_map ? != 0 & lcdc 0x40 0x9C00 0x9800
    : i udata & lcdc 0x10
    // The window has its own line counter (g_wly) that only advances on
    // scanlines where the window is actually drawn — it is NOT LY-WY. So
    // when the window is switched on partway down the frame (as dmg-acid2
    // does at LY=112), its first visible row reads window-map row 0.
    : i win_active ? & & != 0 win_on >= y wy <= wx 166 1 0
    // Background up to the window's left edge, the window from there on.
    : i left ? < wx 7 0 - wx 7
    : i split ? != 0 win_active left 160
    ? != 0 bg_on {
        ( ppu_run ram bgi line bg_map udata bgp scx & + y scy 0xFF 0 split )
        ( ppu_run ram bgi line win_map udata bgp - 7 wx g_wly split 160 )
    } {
        : ~ i x 0
        ~ < x 160 { ( slice_put [u] bgi x # u 0 ) ( slice_put [u] line x # u & bgp 3 ) = x + x 1 }
    }
    ? != 0 win_active { = g_wly + g_wly 1 } {}
}

// p should be drawn BEFORE q (p is the lower-priority sprite) iff p has
// the larger X, or equal X and the larger OAM index. DMG rule.
@ pri_before ( Slice u ) ram i p i q → b {
    : i xp ( slice_byte ram + + 0xFE00 * p 4 1 )
    : i xq ( slice_byte ram + + 0xFE00 * q 4 1 )
    ? > xp xq { ^ T } {}
    ? < xp xq { ^ F } {}
    ^ > p q
}

@ ppu_render_sprites inout Gb m i y → v {
    : ( Slice u ) ram ( ram_of m )
    : i lcdc ( slice_byte ram 0xFF40 )
    ? == 0 & lcdc 0x02 { ^ v } {}
    : i sh ? != 0 & lcdc 0x04 16 8
    // Pick the first ≤10 sprites (OAM order) covering this line.
    : ~ i cnt 0
    : ~ i si 0
    ~ & < si 40 < cnt 10 {
        : i oy - ( slice_byte ram + 0xFE00 * si 4 ) 16
        ? & >= y oy < y + oy sh { ( put . m spr cnt si ) = cnt + cnt 1 } {}
        = si + si 1
    }
    // Insertion-sort selected by lowest-priority-first so the highest-
    // priority sprite is drawn last (on top).
    : ~ i a 1
    ~ < a cnt {
        : i key ( at . m spr a )
        : ~ i b - a 1
        ~ & >= b 0 ( pri_before ram key ( at . m spr b ) ) {
            ( put . m spr + b 1 ( at . m spr b ) )
            = b - b 1
        }
        ( put . m spr + b 1 key )
        = a + a 1
    }
    // Draw.
    : ~ i k 0
    ~ < k cnt {
        : i idx ( at . m spr k )
        : i base + 0xFE00 * idx 4
        : i oy - ( slice_byte ram base ) 16
        : i ox - ( slice_byte ram + base 1 ) 8
        : i tile ( slice_byte ram + base 2 )
        : i attr ( slice_byte ram + base 3 )
        : i behind & attr 0x80
        : i obp ? != 0 & attr 0x10 ( slice_byte ram 0xFF49 ) ( slice_byte ram 0xFF48 )
        : ~ i row - y oy
        ? != 0 & attr 0x40 { = row - - sh 1 row } {}  // Y-flip
        : ~ i tnum ? == sh 16 & tile 0xFE tile
        ? & == sh 16 >= row 8 { = tnum | tnum 1 = row - row 8 } {}
        : i taddr + 0x8000 * tnum 16
        : i lo ( slice_byte ram + taddr * row 2 )
        : i hi ( slice_byte ram + taddr + * row 2 1 )
        : ~ i px 0
        ~ < px 8 {
            : i sxp + ox px
            ? & >= sxp 0 < sxp 160 {
                : i bit ? != 0 & attr 0x20 px - 7 px  // X-flip
                : i cidx | << & >> hi bit 1 1 & >> lo bit 1
                ? != 0 cidx {
                    ? | == 0 behind == 0 ( at . m bgidx sxp ) {
                        ( put . m fb + * y 160 sxp & >> obp * cidx 2 3 )
                    } {}
                } {}
            } {}
            = px + px 1
        }
        = k + k 1
    }
}

// Advance the PPU by `cyc` T-cycles. Per-SCANLINE renderer: each visible
// line is drawn at the END of its 456-dot period — by then any LY=LYC
// STAT-interrupt handler that fired at the line's start has run (during
// the line's mode 2 OAM scan) and reprogrammed this line's registers
// (LCDC / SCX / SCY / WX / tile-data region). This is exactly the
// mechanism dmg-acid2 uses for the mohawk, the window-drawn right eye,
// the smile and the credit line. A line-based renderer suffices — no
// T-cycle accuracy needed (per the dmg-acid2 spec).
@ tick_ppu inout Gb m i cyc → v {
    : ( Slice u ) io ( io_of m )
    : i lcdc ( slice_byte io 0x40 )
    ? == 0 & lcdc 0x80 {  // LCD off → LY=0, mode 0
        = g_dot 0
        ( slice_put [u] io 0x44 # u 0 )
        ( slice_put [u] io 0x41 # u & ( slice_byte io 0x41 ) 0xFC )
        ^ v
    } {}
    : ~ i dot + g_dot cyc
    ~ >= dot 456 {
        = dot - dot 456
        : i ly ( slice_byte io 0x44 )
        // The line `ly` has fully scanned out — its registers are final.
        ? < ly 144 { ( ppu_render_bg m ly ) ( ppu_render_sprites m ly ) } {}
        : i nly ? > + ly 1 153 0 + ly 1
        ? == nly 0 { = g_wly 0 } {}  // window line counter resets each frame
        ( slice_put [u] io 0x44 # u nly )
        // LY=LYC coincidence STAT interrupt (STAT bit 6) for the new line,
        // so its handler runs during the upcoming line and sets that
        // line's registers before it renders.
        ? & == nly ( slice_byte io 0x45 ) != 0 & ( slice_byte io 0x41 ) 0x40 {
            ( slice_put [u] io 0x0F # u | ( slice_byte io 0x0F ) 0x02 )
        } {}
        ? == nly 144 {
            ( slice_put [u] io 0x0F # u | ( slice_byte io 0x0F ) 0x01 )  // vblank IRQ
            ? != 0 & ( slice_byte io 0x41 ) 0x10 { ( slice_put [u] io 0x0F # u | ( slice_byte io 0x0F ) 0x02 ) } {}
            = g_frames + g_frames 1
        } {}
    }
    = g_dot dot
    // STAT: LYC coincidence (bit 2) + mode (bits 0-1).
    : i ly2 ( slice_byte io 0x44 )
    : i lyc ( slice_byte io 0x45 )
    : i mode ? >= ly2 144 1 ? < dot 80 2 ? < dot 252 3 0
    : i coin ? == ly2 lyc 0x04 0
    : i stat | & ( slice_byte io 0x41 ) 0xF8 | coin mode
    ( slice_put [u] io 0x41 # u stat )
}

// ── Cartridge loading ────────────────────────────────────────────
@ next_pow2 i n → i {
    : ~ i p 1
    ~ < p n { = p << p 1 }
    ^ p
}

@ mbc_of i ct → i {
    ?? ct {
        1 → ^ 1
        2 → ^ 1
        3 → ^ 1
        0x0F → ^ 3
        0x10 → ^ 3
        0x11 → ^ 3
        0x12 → ^ 3
        0x13 → ^ 3
        0x19 → ^ 5
        0x1A → ^ 5
        0x1B → ^ 5
        0x1C → ^ 5
        0x1D → ^ 5
        0x1E → ^ 5
        _ → ^ 0
    }
}

// The memory of a machine that is to run a ROM of `n` bytes, all zero.
@ gb_memory i n → GbMem {
    ^ @ GbMem {
        ( vec_zeroed [u] 0x10000 )
        ( vec_zeroed [u] ? > n 0x8000 ( next_pow2 n ) 0x8000 )
        ( vec_zeroed [u] 0x20000 )
        ( vec_zeroed [u] 23040 )
        ( vec_zeroed [u] 160 )
        ( vec_zeroed [u] 16 )
        ( vec_zeroed [i] 8192 )
    }
}

// The machine on fresh memory `mem` with the ROM `image` in it: copies the
// ROM, picks the mapper from the cart-type byte, and resets the registers
// and the chips.
@ cart_load GbMem mem ( Slice u ) image → Gb {
    : ~ Gb m @ Gb {
        ( slice_from_vec [u] . mem ram )
        ( slice_from_vec [u] . mem rom )
        ( slice_from_vec [u] . mem eram )
        ( slice_from_vec [u] . mem fb )
        ( slice_from_vec [u] . mem bgidx )
        ( slice_from_vec [u] . mem spr )
        ( slice_from_vec [i] . mem audio )
        ( string_with_cap 64 )
    }
    ( slice_copy [u] . m rom image )
    = g_mbc ( mbc_of ( slice_byte . m rom 0x147 ) )
    = g_rombank 1
    = g_rambank 0
    = g_ram_en 0
    = g_mode 0
    = g_joyp 0
    = g_joysel 0
    = g_frames 0
    = g_dot 0
    = g_apu_on 0 = g_audio_len 0 = g_fs_acc 0 = g_fs_step 0 = g_smp_acc 0
    = g_hp_l 0 = g_hp_r 0
    = c1_en 0 = c2_en 0 = c3_en 0 = c4_en 0
    ( boot_state m )
    ^ m
}

// Advance the timer + PPU together by `n` T-cycles.
@ clock inout Gb m i n → v { ( tick_timer m n ) ( tick_ppu m n ) ( tick_apu m n ) }

// Execute one CPU step with sub-instruction-accurate clocking, returning
// the T-cycles consumed. The opcode-fetch M-cycle (4 T-cycles) is clocked
// BEFORE the instruction body, so a memory-mapped read inside the body
// (e.g. `LDH A,(FF44)` sampling LY, or reading TIMA/STAT) observes the
// timer/PPU at the correct cycle rather than a stale instruction-boundary
// value. The remaining cycles are clocked after. This keeps each
// instruction's *total* timing identical (instr_timing stays exact) while
// fixing the phase at which time-varying registers are sampled — which is
// what timer/LY-driven games like Tobu Tobu Girl depend on.
@ cpu_advance inout Gb m → i {
    : ~ i used 4
    ? == g_halt 0 {
        ( clock m 4 )
        = used ( step m )
        ? > used 4 { ( clock m - used 4 ) } {}
    } {
        ( clock m 4 )  // HALT idles 4 T-cycles
    }
    // Interrupt dispatch costs 20 T-cycles — clock them too (else the
    // timer/PPU drift slow by 20 cycles per serviced interrupt).
    : i ic ( service_interrupts m )
    ? != ic 0 { ( clock m ic ) = used + used ic } {}
    ^ used
}

// Run the emulator until the next vblank (one full frame ≈ 70224 cycles).
// Shared by the browser build's per-rAF step. The guard bounds a frame
// in case the LCD is off (no vblank) so the loop always returns.
@ run_one_frame inout Gb m → v {
    : i start g_frames
    : ~ i guard 0
    ~ & == g_frames start < guard 400000 {
        ( cpu_advance m )
        = guard + guard 1
    }
}

// examples/gameboy/gb_wasm.nu — WebAssembly browser front-end.
//
// Shares the emulator engine in core.nu and drives it from the
// playground's canvas FFI. The ROM bytes and the live joypad state are
// pulled from two small host-provided import modules ("rom", "joypad")
// that gameboydemo.html wires up. One `run_one_frame` runs per displayed
// frame; `canvas_sleep` is the Asyncify yield back to the browser.
//
// Build (in the API container):  POST this source to /build_wasm.

// ── The canvas (stdlib/ext/canvas.nu) — same API as the native SDL one ──
$ `stdlib/ext/canvas.nu`

// ── Host imports wired up by gameboydemo.html ──
& `canvas` @ host_rom_size → i  // ROM length in bytes
& `canvas` @ host_rom_byte i idx → i  // ROM[idx]
& `canvas` @ host_joypad → i  // button bitmask (see g_joyp)
& `canvas` @ host_audio i ptr i nsamples → v  // drain APU ring → Web Audio

// GB shade (0=white..3=black) → ARGB8888 0xAARRGGBB (host swaps R/B).
@ shade_argb i s → i {
    ?? s {
        0 → ^ 0xFFFFFFFF
        1 → ^ 0xFFAAAAAA
        2 → ^ 0xFF555555
        3 → ^ 0xFF000000
        _ → ^ 0xFF000000
    }
}

// Copy the 160×144 GB framebuffer into the canvas surface (one i64 per
// pixel; the low 32 bits carry the ARGB value).
@ blit inout Gb m ( Vec i ) fb → v {
    : ( Slice u ) src ( slice_prefix [u] . m fb 23040 )
    : ( Slice i ) dst ( slice_prefix [i] ( slice_from_vec [i] fb ) 23040 )
    : ~ i i 0
    ~ < i 23040 {
        ( slice_put [i] dst i ( shade_argb ( slice_byte src i ) ) )
        = i + i 1
    }
}

// The ROM the page has selected, empty when there is none.
// SAFETY: both host calls take and give numbers only; the bytes go into a
// Vec of this function's own.
unsafe @ rom_pull → ( Vec u ) {
    : i n ( host_rom_size )
    : ( Vec u ) rom ( vec_new [u] )
    : ~ i i 0
    ~ < i n { ( vec_push [u] rom # u ( host_rom_byte i ) ) = i + i 1 }
    ^ rom
}

// SAFETY: the host call takes nothing and gives a number.
unsafe @ joypad_poll → v { = g_joyp & ( host_joypad ) 255 }

// Hand this frame's samples to Web Audio.
// SAFETY: the host reads n samples from the address during this call and
// keeps nothing; n is cut to the ring here and `m` is borrowed for the call,
// so all of them lie in a live buffer. A JS host takes a sample block by
// address only.
unsafe @ audio_drain inout Gb m → v {
    : i cap ( slice_len [i] . m audio )
    : i n ? > g_audio_len cap cap ? < g_audio_len 0 0 g_audio_len
    ( host_audio # i ( slice_data [i] . m audio ) n )
    = g_audio_len 0
}

@ main → i {
    // Pull the selected ROM from the host and boot it (cart_load copies it).
    : ( Vec u ) rom ( rom_pull )
    ? <= ( vec_len [u] rom ) 1 { ^ 1 } {}
    : GbMem mem ( gb_memory ( vec_len [u] rom ) )
    : ~ Gb m ( cart_load mem ( slice_from_vec [u] rom ) )

    : ( Vec i ) fb ( canvas_open 160 144 )
    : ~ i running 1
    ~ != running 0 {
        ( joypad_poll )
        ( run_one_frame m )
        ( blit m fb )
        ( canvas_present fb )
        ( audio_drain m )
        ( canvas_sleep 16 )
        ? ( canvas_should_close ) { = running 0 } {}
    }
    ^ 0
}
