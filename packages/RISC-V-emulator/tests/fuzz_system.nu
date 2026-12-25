// tests/fuzz_system.nu — a random program about privilege, as an ELF file for
// a bare machine.
//
//   fuzz_system SEED ROUNDS OUT [timers]
//
// Machine mode runs rounds. Before each it changes some page table entries,
// fences them, picks a table, a mode, SUM and MXR, fills the registers and
// starts the round's code as a supervisor or a user, at one of the addresses
// the tables may give it. The code loads, stores, locks, rewrites
// instructions of its own, fences and does what its mode may not. Whatever
// traps is mixed into a hash by the handler, cause, address and all, and the
// round goes on after it. At the end the program prints the hash, with all
// registers and all of its memory mixed in, and turns the machine off.
//
// With `timers` a round is also interrupted by the machine timer; where that
// comes is part of the hash, so only runs on a clock that counts
// instructions can be compared.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/ext/env.nu`
$ `../src/encode.nu`
$ `fuzz_core.nu`

// memory, from 0x80000000: the code of machine mode, page tables, the
// rounds' code, data, what the handler keeps, and the registers' first values
: i RAM 2147483648
: i TABLES 2147745792  // +0x40000, 8 pages
: i ROUNDS_AT 2147811328  // +0x50000, 4 pages
: i DATA0 2147876864  // +0x60000, 8 pages
: i KEEP 2147942400  // +0x70000
: i VALUES 2147946496  // +0x71000

// where the emulator's board has the machine timer
: i MTIMECMP 33570816
: i MTIME 33603576

// the handler's own words, from KEEP
: i K_HASH 64
: i K_COUNT 72
: i K_NEXT 80
: i K_REGS 128

// where the tables show pages: 16 pages at each of the first two, the first
// two megabytes of memory at the third
: i LOW_AT 3223322624  // c0200000, physically nothing, on QEMU's board as well
: i HIGH_AT -274875809792  // ffffffc0_00200000
: i HUGE_AT -274877906944  // ffffffc0_00000000

: i UART 268435456
: i POWER 1048576

@ li Gen g i rd i x → v {
    // any 64-bit constant, in the plainest way
    ? == x >> << x 32 32 {
        : i lo >> << x 52 52
        ( emit g ( encode OP_LUI rd 0 0 >> << - x lo 32 32 ) )
        ( emit g ( encode OP_ADDIW rd rd 0 lo ) )
        ^ v
    } {}
    ( li g rd >> x 32 )
    ( emit g ( encode OP_SLLI rd rd 0 11 ) )
    ( emit g ( encode OP_ORI rd rd 0 & >> x 21 2047 ) )
    ( emit g ( encode OP_SLLI rd rd 0 11 ) )
    ( emit g ( encode OP_ORI rd rd 0 & >> x 10 2047 ) )
    ( emit g ( encode OP_SLLI rd rd 0 10 ) )
    ( emit g ( encode OP_ORI rd rd 0 & x 1023 ) )
}

@ csrw Gen g i csr i rs → v { ( emit g ( encode OP_CSRRW 0 rs 0 csr ) ) }

@ csrr Gen g i rd i csr → v { ( emit g ( encode OP_CSRRS rd 0 0 csr ) ) }

// a place for a jump to be written later, and the writing
@ hole Gen g → i { : i at ( here g ) ( emit g 0 ) ^ at }

@ fill Gen g i at i op i a i c → v { ( patch g at ( encode op 0 a c - ( here g ) at ) ) }

// hash at K_HASH(x31) takes in x30; x28 and x29 are lost
@ mix Gen g → v {
    ( emit g ( encode OP_LD 29 31 0 K_HASH ) )
    ( emit g ( encode OP_XOR 29 29 30 0 ) )
    ( emit g ( encode OP_SLLI 28 29 0 13 ) ) ( emit g ( encode OP_XOR 29 29 28 0 ) )
    ( emit g ( encode OP_SRLI 28 29 0 7 ) ) ( emit g ( encode OP_XOR 29 29 28 0 ) )
    ( emit g ( encode OP_SLLI 28 29 0 17 ) ) ( emit g ( encode OP_XOR 29 29 28 0 ) )
    ( emit g ( encode OP_SD 0 31 29 K_HASH ) )
}

@ restore Gen g → v {
    ( emit g ( encode OP_LD 30 31 0 0 ) )
    ( emit g ( encode OP_LD 29 31 0 8 ) )
    ( emit g ( encode OP_LD 28 31 0 16 ) )
    ( emit g ( encode OP_CSRRW 31 31 0 832 ) )
    ( emit g ( encode OP_MRET 0 0 0 0 ) )
}

// The trap handler; returns where the jump to the end is to be written.
@ handler Gen g i most → i {
    ( emit g ( encode OP_CSRRW 31 31 0 832 ) )  // mscratch
    ( emit g ( encode OP_SD 0 31 30 0 ) )
    ( emit g ( encode OP_SD 0 31 29 8 ) )
    ( emit g ( encode OP_SD 0 31 28 16 ) )
    // mcause; load and store faults count as one, since QEMU 8 reports those
    // of atomic instructions as a load's
    ( csrr g 30 834 )
    ( emit g ( encode OP_ORI 30 30 0 2 ) )
    ( mix g )
    ( csrr g 30 833 ) ( mix g )  // mepc
    ( csrr g 30 835 ) ( mix g )  // mtval
    ( csrr g 30 768 )  // mstatus, the bits both know
    ( li g 29 8264106 )
    ( emit g ( encode OP_AND 30 30 29 0 ) )
    ( mix g )
    ( emit g ( encode OP_LD 30 31 0 K_COUNT ) )
    ( emit g ( encode OP_ADDI 30 30 0 1 ) )
    ( emit g ( encode OP_SD 0 31 30 K_COUNT ) )
    ( li g 29 most )
    ( emit g ( encode OP_BLT 0 30 29 8 ) )
    : i enough ( hole g )
    ( csrr g 30 834 )
    // an interrupt: once is enough
    : i exception ( hole g )
    ( csrw g 772 0 )  // mie
    ( restore g )
    ( fill g exception OP_BGE 30 0 )
    // ecalls end the round
    ( emit g ( encode OP_ADDI 29 0 0 8 ) )
    : i next1 ( hole g )
    ( emit g ( encode OP_ADDI 29 0 0 9 ) )
    : i next2 ( hole g )
    // a fetch that failed goes on at x1, and when that is what failed the
    // round is over
    ( emit g ( encode OP_ADDI 29 0 0 2 ) )
    : i fetch ( hole g )
    ( emit g ( encode OP_ADDI 29 0 0 12 ) )
    : i other ( hole g )
    ( fill g fetch OP_BLTU 30 29 )
    ( csrr g 29 833 )
    : i next3 ( hole g )
    ( csrw g 833 1 )
    ( restore g )
    ( fill g other OP_BNE 30 29 )
    ( csrr g 29 833 )
    ( emit g ( encode OP_ADDI 29 29 0 4 ) )
    ( csrw g 833 29 )
    ( restore g )

    ( fill g next1 OP_BEQ 30 29 ) ( fill g next2 OP_BEQ 30 29 ) ( fill g next3 OP_BEQ 29 1 )
    // the round's registers go into the hash
    : ~ i r 1
    ~ < r 28 { ( emit g ( encode OP_SD 0 31 r + K_REGS * r 8 ) ) = r + r 1 }
    = r 1
    ~ < r 28 { ( emit g ( encode OP_LD 30 31 0 + K_REGS * r 8 ) ) ( mix g ) = r + r 1 }
    ( emit g ( encode OP_LD 30 31 0 K_NEXT ) )
    ( emit g ( encode OP_JALR 0 30 0 0 ) )
    ^ enough
}

// ── page tables ─────────────────────────────────────────────────

// two trees, A and B: root, the tables below it for LOW_AT and HIGH_AT, and
// one with 4 KB pages
@ table i tree i which → i { ^ + TABLES * 4096 + * tree 4 which }

@ entry i pa i flags → i { ^ | << >> pa 12 10 flags }

// A random entry for a page: 0 to 11 are data, 12 to 15 code. Pages 40 to 43,
// out of the way of what runs off the end of its data, are the four of code
// once more, to be written to.
: i REWRITE_PAGE 40

@ page_entry Gen g i page → i {
    ? == ( below g 9 ) 0 { ^ & ( rnd g ) 254 } {}  // not valid, whatever else
    : i user ? == ( below g 2 ) 0 16 0
    : i ad ?? ( below g 5 ) { 0 → 0 1 → 64 _ → 192 }
    ? & >= page 12 < page 16 { ^ ( entry + ROUNDS_AT * 4096 - page 12 | | | | 1 ad user 8 ? == ( below g 3 ) 0 0 2 ) } {}
    ? >= page REWRITE_PAGE { ^ ( entry + ROUNDS_AT * 4096 - page REWRITE_PAGE | | | 1 ad user 6 ) } {}
    // read, execute, both, write alone (which is no entry), or read and write
    : i rwx ?? ( below g 8 ) { 0 → 2 1 → 8 2 → 10 3 → 4 _ → 6 }
    ^ ( entry + DATA0 * 4096 ( below g 8 ) | | | 1 ad user rwx )
}

@ first_tables Gen g ( Vec i ) mem → v {
    : ~ i tree 0
    ~ < tree 2 {
        : i base * 512 * tree 4
        // memory as it is, for the supervisor
        ( vec_put [i] mem + base 2 ( entry RAM 207 ) )
        ( vec_put [i] mem + base 3 ( entry ( table tree 1 ) 1 ) )
        ( vec_put [i] mem + base 256 ( entry ( table tree 2 ) 1 ) )
        ( vec_put [i] mem + base 513 ( entry ( table tree 3 ) 1 ) )
        ( vec_put [i] mem + base + 1024 1 ( entry ( table tree 3 ) 1 ) )
        ( vec_put [i] mem + base 1024 ( entry RAM ? == ( below g 2 ) 0 215 199 ) )
        : ~ i k 0
        ~ < k 16 { ( vec_put [i] mem + + base 1536 k ( page_entry g k ) ) = k + k 1 }
        = k 0
        ~ < k 4 { ( vec_put [i] mem + + base + 1536 REWRITE_PAGE k ( page_entry g + REWRITE_PAGE k ) ) = k + k 1 }
        = tree + tree 1
    }
}

// machine code that writes one entry anew and fences it
@ change_entry Gen g ( Vec i ) mem → v {
    : i tree ( below g 2 )
    : i page ? == ( below g 8 ) 0 + REWRITE_PAGE ( below g 4 ) ( below g 16 )
    : b huge == ( below g 8 ) 0
    : i at ? huge ( table tree 2 ) + ( table tree 3 ) * page 8
    : i val ? huge ( entry RAM | 1 ?? ( below g 4 ) { 0 → 214 1 → 198 2 → 210 _ → 22 } ) ( page_entry g page )
    ( vec_put [i] mem + + * 2048 tree ? huge 1024 1536 ? huge 0 page val )
    ( li g 8 at )
    ( li g 9 val )
    ( emit g ( encode OP_SD 0 8 9 0 ) )
    ? | huge == ( below g 2 ) 0 { ( emit g ( encode OP_SFENCE_VMA 0 0 0 0 ) ) } {
        // the page is shown in two places
        ( li g 8 + LOW_AT * page 4096 )
        ( emit g ( encode OP_SFENCE_VMA 0 8 0 0 ) )
        ( li g 8 + HIGH_AT * page 4096 )
        ( emit g ( encode OP_SFENCE_VMA 0 8 0 0 ) )
    }
}

// ── a round ─────────────────────────────────────────────────────

// an address the round may use
@ some_address Gen g → i {
    : i off ? == ( below g 4 ) 0 - 4096 ( below g 9 ) ( below g 4096 )
    ^ + & off 4095 ?? ( below g 8 ) {
        0 → + HUGE_AT + 393216 * 4096 ( below g 8 )
        1 → + DATA0 * 4096 ( below g 8 )
        2 → + HIGH_AT * 4096 ( below g 16 )
        3 → + HIGH_AT * 4096 ( below g 11 )
        _ → + LOW_AT * 4096 ( below g 11 )
    }
}

// The page is read first: of an atomic operation that may read there but not
// write, QEMU sets the accessed bit before it traps. A hart may.
@ before_amo Gen g i a → v {
    ( emit g ( encode OP_ANDI a a 0 -8 ) )
    ( emit g ( encode OP_LB 0 a 0 0 ) )
}

// one operation of a round's code; x8 to x15 hold addresses, x16 to x27 data
@ operation Gen g → v {
    : i a + 8 ( below g 8 )
    : i d + 16 ( below g 12 )
    : i e + 16 ( below g 12 )
    : i off - ( below g 64 ) 32
    ?? ( below g 26 ) {
        0 → { ( emit g ( encode OP_LB d a 0 off ) ) }
        1 → { ( emit g ( encode OP_LHU d a 0 off ) ) }
        2 → { ( emit g ( encode OP_LW d a 0 off ) ) }
        3 → { ( emit g ( encode OP_LD d a 0 off ) ) }
        4 → { ( emit g ( encode OP_LD d a 0 off ) ) }
        5 → { ( emit g ( encode OP_SB 0 a d off ) ) }
        6 → { ( emit g ( encode OP_SH 0 a d off ) ) }
        7 → { ( emit g ( encode OP_SW 0 a d off ) ) }
        8 → { ( emit g ( encode OP_SD 0 a d off ) ) }
        9 → { ( emit g ( encode OP_SD 0 a d off ) ) }
        10 → { ( emit g ( encode OP_ADD d d e 0 ) ) }
        11 → { ( emit g ( encode OP_XOR d d e 0 ) ) }
        12 → { ( emit g ( encode OP_ADDI a a 0 * 8 ( below g 64 ) ) ) }
        // atomic, at an address that is a multiple of eight
        13 → { ( before_amo g a ) ( emit g ( encode OP_AMOADD_D d a e 0 ) ) }
        14 → { ( before_amo g a ) ( emit g ( encode OP_AMOSWAP_W d a e 0 ) ) }
        // an SC only after an LR that did not trap: whether one that has to
        // fail may still trap, QEMU and the architecture tests disagree on
        15 → {
            ( emit g ( encode OP_ANDI a a 0 -8 ) )
            ( emit g ( encode OP_ADDI 17 0 0 -1365 ) )
            ( emit g ( encode OP_ADDI 7 0 0 -1365 ) )
            ( emit g ( encode OP_LR_D 17 a 0 0 ) )
            ( emit g ( encode OP_BEQ 0 17 7 8 ) )
            ( emit g ( encode OP_SC_D e a d 0 ) )
        }
        16 → { ( emit g ( encode OP_SFENCE_VMA 0 ? == ( below g 2 ) 0 0 a 0 0 ) ) }
        17 → { ( csrr g d ?? ( below g 6 ) { 0 → 256 1 → 320 2 → 384 3 → 768 4 → 833 _ → 260 } ) }
        18 → { ( csrw g 320 d ) }
        // SUM and MXR
        19 → {
            ( li g 17 ? == ( below g 2 ) 0 262144 524288 )
            ( emit g ( encode ? == ( below g 2 ) 0 OP_CSRRS OP_CSRRC 0 17 0 256 ) )
        }
        // no EBREAK: what it leaves in mtval is the hart's own affair
        20 → { ( emit g ( encode OP_MRET 0 0 0 0 ) ) }
        // on with what comes next where another part of the table shows it,
        // or to where nothing is and, once that has failed, back here
        21 → {
            ( li g 17 + ? == ( below g 2 ) 0 LOW_AT HIGH_AT * 4096 ? == ( below g 3 ) 0 + 100 ( below g 100 ) + 12 >> - ( here g ) ROUNDS_AT 12 )
            ( emit g ( encode OP_AUIPC 1 0 0 0 ) )
            ( emit g ( encode OP_ADDI 1 1 0 24 ) )
            ( emit g ( encode OP_SLLI 6 1 0 52 ) )
            ( emit g ( encode OP_SRLI 6 6 0 52 ) )
            ( emit g ( encode OP_ADD 17 17 6 0 ) )
            ( emit g ( encode OP_JALR 0 17 0 0 ) )
        }
        22 → { ( emit g 0 ) }
        // a loop over a page
        23 → {
            ( emit g ( encode OP_ADDI 7 0 0 + 1 ( below g 40 ) ) )
            : i top ( here g )
            ( emit g ( encode OP_LD d a 0 0 ) )
            ( emit g ( encode OP_ADD e e d 0 ) )
            ( emit g ( encode OP_SW 0 a e 8 ) )
            ( emit g ( encode OP_ADDI a a 0 * 8 ( below g 40 ) ) )
            ( emit g ( encode OP_ADDI 7 7 0 -1 ) )
            ( emit g ( encode OP_BNE 0 7 0 - top ( here g ) ) )
        }
        _ → { ( rewrite_one g d ) }
    }
}

// An instruction further on in this round is replaced, through its page's other place, by
// another that does no harm.
@ rewrite_one Gen g i d → v {
    : i ahead + 16 * 4 ( below g 8 )
    ( li g 17 ( encode OP_ADDI d d 0 ( below g 100 ) ) )
    // x5 leads to that
    ( emit g ( encode OP_AUIPC 6 0 0 0 ) )
    ( emit g ( encode OP_SLLI 6 6 0 52 ) )
    ( emit g ( encode OP_SRLI 6 6 0 52 ) )
    ( emit g ( encode OP_ADDI 6 6 0 + 28 ahead ) )
    ( emit g ( encode OP_ADD 6 6 5 0 ) )
    ( emit g ( encode OP_SW 0 6 17 0 ) )
    ( emit g ( encode OP_FENCE_I 0 0 0 0 ) )
    // the ones that may be replaced
    : ~ i k 0
    ~ < k 14 { ( emit g ( encode OP_ADDI + 16 ( below g 12 ) + 16 ( below g 12 ) 0 k ) ) = k + k 1 }
}

// rd ← an address of this code that is not known yet: two instructions,
// written by `far_here` when it is
@ far_hole Gen g → i { : i at ( here g ) ( emit g 0 ) ( emit g 0 ) ^ at }

@ far_here Gen g i at i rd i to → v {
    : i far - to at
    : i low >> << far 52 52
    ( patch g at ( encode OP_AUIPC rd 0 0 - far low ) )
    ( patch g + at 4 ( encode OP_ADDI rd rd 0 low ) )
}

// machine mode looks at memory through another mode's eyes
@ borrow Gen g → v {
    ( li g 8 ( some_address g ) )
    ( li g 9 | 131072 << ( below g 2 ) 11 )
    ( emit g ( encode OP_CSRRS 0 9 0 768 ) )
    ( emit g ( encode OP_LD 10 8 0 0 ) )
    ( emit g ( encode OP_SW 0 8 10 4 ) )
    ( li g 9 137216 )
    ( emit g ( encode OP_CSRRC 0 9 0 768 ) )
}

// The start of round n, whose code is at byte `off` of page `page`. The
// result is where the address of the next start is to be written.
@ start Gen g ( Vec i ) mem ( Vec i ) values i page i off b timers → i {
    // whatever traps here finds the handler ready
    ( li g 31 KEEP )
    ( csrw g 832 31 )
    : i next ( far_hole g )
    ( emit g ( encode OP_SD 0 31 9 K_NEXT ) )
    : ~ i changes ( below g 4 )
    ~ > changes 0 { ( change_entry g mem ) = changes - changes 1 }
    : i tree ( below g 2 )
    : b bare == ( below g 10 ) 0
    ( li g 8 ? bare 0 | << 8 60 >> ( table tree 0 ) 12 )
    ( csrw g 384 8 )
    // ADUE: does the hart set A and D itself?
    ( li g 8 ? == ( below g 3 ) 0 0 2305843009213693952 )
    ( csrw g 778 8 )
    ( emit g ( encode OP_SFENCE_VMA 0 0 0 0 ) )
    ? == ( below g 4 ) 0 { ( borrow g ) } {}
    // what the tables say of the code's page decides the mode, most often
    : i pte ( vec_at [i] mem + + * 512 * tree 4 1536 + 12 page )
    : b plain | bare == ( below g 8 ) 0
    : b user ? == ( below g 6 ) 0 == ( below g 2 ) 0 ? plain bare != 0 & pte 16
    : i va + off ? plain + ROUNDS_AT * 4096 page + ? == ( below g 2 ) 0 LOW_AT HIGH_AT * 4096 + 12 page
    ( li g 8 | | | 24576 ? user 0 2048 ? == ( below g 2 ) 0 0 262144 ? == ( below g 2 ) 0 0 524288 )
    ( csrw g 768 8 )
    // the registers
    : i at + VALUES * 8 ( vec_len [i] values )
    : ~ i r 2
    ~ < r 28 {
        ( vec_push [i] values ? & >= r 8 < r 16 ( some_address g ) ? == r 5 + ? == ( below g 2 ) 0 LOW_AT HIGH_AT * 4096 + REWRITE_PAGE page ( value g ) )
        = r + r 1
    }
    ( li g 1 va )
    ( csrw g 833 1 )
    ? timers {
        ( li g 8 MTIME )
        ( emit g ( encode OP_LD 9 8 0 0 ) )
        ( emit g ( encode OP_ADDI 9 9 0 ( below g 12 ) ) )
        ( li g 8 MTIMECMP )
        ( emit g ( encode OP_SD 0 8 9 0 ) )
        ( emit g ( encode OP_ADDI 9 0 0 128 ) )
        ( csrw g 772 9 )
    } {}
    ( li g 31 at )
    = r 2
    ~ < r 28 { ( emit g ( encode OP_LD r 31 0 * 8 - r 2 ) ) = r + r 1 }
    ( emit g ( encode OP_ADDI 28 0 0 1 ) ) ( emit g ( encode OP_ADDI 29 0 0 2 ) )
    ( emit g ( encode OP_ADDI 30 0 0 3 ) ) ( emit g ( encode OP_ADDI 31 0 0 4 ) )
    ( emit g ( encode OP_MRET 0 0 0 0 ) )
    ^ next
}

// The end: all memory but the handler's own goes into the hash, and the hash
// to the serial port.
@ finish Gen g → v {
    ( csrw g 384 0 )
    ( csrw g 772 0 )
    ( li g 31 KEEP )
    ( li g 16 TABLES )
    ( li g 17 KEEP )
    : i top ( here g )
    ( emit g ( encode OP_LD 30 16 0 0 ) )
    ( mix g )
    ( emit g ( encode OP_ADDI 16 16 0 8 ) )
    ( emit g ( encode OP_BNE 0 16 17 - top ( here g ) ) )
    ( emit g ( encode OP_LD 30 31 0 K_COUNT ) )
    ( mix g )
    ( emit g ( encode OP_LD 30 31 0 K_HASH ) )
    ( li g 16 UART )
    ( emit g ( encode OP_ADDI 17 0 0 60 ) )
    ( emit g ( encode OP_ADDI 19 0 0 10 ) )
    : i digit ( here g )
    ( emit g ( encode OP_SRL 18 30 17 0 ) )
    ( emit g ( encode OP_ANDI 18 18 0 15 ) )
    ( emit g ( encode OP_ADDI 18 18 0 97 ) )  // sixteen letters from a on
    ( emit g ( encode OP_SB 0 16 18 0 ) )
    ( emit g ( encode OP_ADDI 17 17 0 -4 ) )
    ( emit g ( encode OP_BGE 0 17 0 - digit ( here g ) ) )
    ( emit g ( encode OP_SB 0 16 19 0 ) )
    ( li g 16 POWER )
    ( li g 17 21845 )
    ( emit g ( encode OP_SW 0 16 17 0 ) )
    ( emit g ( encode OP_JAL 0 0 0 0 ) )
}

// ── the file ────────────────────────────────────────────────────

@ pad_to ( Vec u ) o i n → v { ~ < ( vec_len [u] o ) n { ( vec_push [u] o 0 ) } }

@ words_to ( Vec u ) o ( Vec i ) w → v { ~ x w { ( bytes_push_u64_le o # u64 x ) } }

@ elf_of ( Vec u ) image i starts → ( Vec u ) {
    : ( Vec u ) o ( vec_new [u] )
    ( bytes_push_u32_le o # u32 1179403647 ) ( bytes_push_u32_le o # u32 65794 )
    ( bytes_push_u64_le o # u64 0 )
    ( bytes_push_u16_le o # u16 2 ) ( bytes_push_u16_le o # u16 243 ) ( bytes_push_u32_le o # u32 1 )
    ( bytes_push_u64_le o # u64 starts ) ( bytes_push_u64_le o # u64 64 ) ( bytes_push_u64_le o # u64 0 )
    ( bytes_push_u32_le o # u32 5 )
    ( bytes_push_u16_le o # u16 64 ) ( bytes_push_u16_le o # u16 56 ) ( bytes_push_u16_le o # u16 1 )
    ( bytes_push_u16_le o # u16 0 ) ( bytes_push_u16_le o # u16 0 ) ( bytes_push_u16_le o # u16 0 )
    ( bytes_push_u32_le o # u32 1 ) ( bytes_push_u32_le o # u32 7 )
    ( bytes_push_u64_le o # u64 4096 ) ( bytes_push_u64_le o # u64 RAM ) ( bytes_push_u64_le o # u64 RAM )
    ( bytes_push_u64_le o # u64 ( vec_len [u] image ) ) ( bytes_push_u64_le o # u64 ( vec_len [u] image ) )
    ( bytes_push_u64_le o # u64 4096 )
    ( pad_to o 4096 )
    ( bytes_extend_bytes o image )
    ^ o
}

@ arg ( Vec String ) a i k → i { ^ ?? ( string_to_int ( vec_at [String] a k ) ) { T n → n F e → 0 } }

@ main → i {
    : ( Vec String ) a ( env_args_list )
    ? < ( vec_len [String] a ) 4 { ( nurl_eprint `usage: fuzz_system SEED ROUNDS OUT [timers]\n` ) ^ 2 } {}
    : b timers > ( vec_len [String] a ) 4
    : i seed + * ( arg a 1 ) 7046029254386353131 5
    // what machine mode runs
    : Gen g ( gen_new seed - RAM CODE_AT )
    // whoever ignores the file's entry starts at the first instruction
    : i first ( hole g )
    : i enough ( handler g 3000 )
    : ( Vec i ) mem ( vec_zeroed [i] 4096 )
    : ( Vec i ) values ( vec_new [i] )
    ( first_tables g mem )
    // the tables as the program finds them; `mem` goes on as it changes them
    : ( Vec i ) tables ( vec_clone [i] mem )
    : i starts ( here g )
    ( fill g first OP_JAL 0 0 )
    ( li g 8 + RAM 4 )
    ( csrw g 773 8 )  // mtvec
    ( emit g ( encode OP_ADDI 8 0 0 -1 ) )
    ( csrw g 944 8 )
    ( emit g ( encode OP_ADDI 8 0 0 31 ) )
    ( csrw g 928 8 )  // the whole address space to everybody

    // the rounds' code: four pages of it, and what starts where
    : ( Vec Gen ) pages ( vec_new [Gen] )
    : ( Vec i ) places ( vec_new [i] )
    : ~ i k 0
    ~ < k 4 {
        : Gen p ( gen_new + seed + k 77 - + ROUNDS_AT * 4096 k CODE_AT )
        ~ < ( vec_len [u] . p code ) 2600 {
            ( vec_push [i] places | << k 12 ( vec_len [u] . p code ) )
            : ~ i ops + 6 ( below p 24 )
            ~ & > ops 0 < ( vec_len [u] . p code ) 3900 { ( operation p ) = ops - ops 1 }
            ( emit p ( encode OP_ECALL 0 0 0 0 ) )
        }
        ( vec_push [Gen] pages p )
        = k + k 1
    }

    : i rounds ( arg a 2 )
    : ~ i before -1
    = k 0
    ~ < k rounds {
        : i place ( vec_at [i] places ( below g ( vec_len [i] places ) ) )
        ? >= before 0 { ( far_here g before 9 ( here g ) ) } {}
        = before ( start g mem values >> place 12 & place 4095 timers )
        = k + k 1
    }
    ? >= before 0 { ( far_here g before 9 ( here g ) ) } {}
    ( fill g enough OP_JAL 0 0 )
    ( finish g )
    ? > ( vec_len [u] . g code ) 262144 { ( nurl_eprint `fuzz_system: too many rounds\n` ) ^ 1 } {}

    : ( Vec u ) o ( vec_new [u] )
    ( bytes_extend_bytes o . g code )
    ( pad_to o - TABLES RAM )
    ( words_to o tables )
    ( pad_to o - ROUNDS_AT RAM )
    = k 0
    ~ < k 4 {
        ( pad_to o + - ROUNDS_AT RAM * 4096 k )
        ( bytes_extend_bytes o . ( vec_at [Gen] pages k ) code )
        = k + k 1
    }
    ( pad_to o - DATA0 RAM )
    = k 0
    ~ < k 4096 { ( bytes_push_u64_le o # u64 ( value g ) ) = k + k 1 }
    ( pad_to o - VALUES RAM )
    ( words_to o values )
    ^ ?? ( write_file_bytes ( string_data ( vec_at [String] a 3 ) ) ( elf_of o starts ) ) { T _ → 0 F _ → 1 }
}
