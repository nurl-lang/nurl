// tests/emutest.nu — runs the emulator library on in-memory machines
// built with the a64 encoder, on hand-built ELF images (loader
// validation), and — when tests/golden.sh has assembled them — on the
// golden guests, comparing captured stdout and exit codes against
// tests/expected/. Exit 0 only when every check passes.
//
// Run by nurlpkg test from the package root (paths are relative to it).

$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/fs.nu`
$ `../src/cpu.nu`
$ `../src/mem.nu`
$ `../src/machine.nu`
$ `../src/guestfs.nu`
$ `../src/elf.nu`
$ `../src/linux.nu`
$ `../src/interp.nu`
$ `../src/stack.nu`

: ~ i g_fail 0
: ~ i g_checks 0

@ check s name i cond → v {
    = g_checks + g_checks 1
    ? cond {
        ( nurl_println ( nurl_str_cat `ok: ` name ) )
    } {
        = g_fail + g_fail 1
        ( nurl_println ( nurl_str_cat `FAIL: ` name ) )
    }
}

// ── helpers ──────────────────────────────────────────────────────

@ load_words inout Machine m i addr ( Vec i ) words → v {
    : ~ i k 0
    ~ < k ( vec_len [i] words ) {
        ( mem_w32 . m mem + addr * k 4 ( vec_at [i] words k ) )
        = k + k 1
    }
}

// Build a machine, load the program words at 0x1000, run it.
@ run_prog ( Vec i ) prog i fuel → Machine {
    : ~ Machine m ( machine_new 1048576 fuel F )
    ( load_words m 4096 prog )
    = . . m cpu pc 4096
    ( machine_run m )
    ^ m
}

@ mkprog → ( Vec i ) {
    ^ ( vec_new [i] )
}

@ emit ( Vec i ) p i w → v {
    ( vec_push [i] p w )
}

// ── in-memory machine tests ──────────────────────────────────────

// movz x0,#42; movz x8,#93; svc #0  →  exit(42)
@ t_exit42 → v {
    : ( Vec i ) p ( mkprog )
    ( emit p ( a64_encode OP_MOVZ 0 0 0 0 0 42 ) )
    ( emit p ( a64_encode OP_MOVZ 8 0 0 0 0 93 ) )
    ( emit p ( a64_encode OP_SVC 0 0 0 0 0 0 ) )
    : ~ Machine m ( run_prog p 1000 )
    ( check `exit42 stop=exit` != ( nurl_str_eq . m stop `exit` ) 0 )
    ( check `exit42 code=42` == . m exit_code 42 )
    ( check `exit42 steps=3` == . m steps 3 )
}

// mul/udiv/subs-flags/csel: x3=7*6=42, x5=42/5=8, subs xzr,x5,#8 → Z=1,
// csel x0,x5,x1,eq → x0=8; exit(8). The Z flag must still be set.
@ t_flags → v {
    : ( Vec i ) p ( mkprog )
    ( emit p ( a64_encode OP_MOVZ 1 0 0 0 0 7 ) )
    ( emit p ( a64_encode OP_MOVZ 2 0 0 0 0 6 ) )
    ( emit p ( a64_encode OP_MADD 3 1 2 31 0 0 ) )
    ( emit p ( a64_encode OP_MOVZ 4 0 0 0 0 5 ) )
    ( emit p ( a64_encode OP_UDIV 5 3 4 0 0 0 ) )
    ( emit p ( a64_encode OP_SUBS 31 5 0 0 0 8 ) )
    ( emit p ( a64_encode OP_CSEL 0 5 1 0 0 0 ) )
    ( emit p ( a64_encode OP_MOVZ 8 0 0 0 0 93 ) )
    ( emit p ( a64_encode OP_SVC 0 0 0 0 0 0 ) )
    : ~ Machine m ( run_prog p 1000 )
    ( check `flags exit=8` == . m exit_code 8 )
    ( check `flags Z set` != & . . m cpu nzcv FLAG_Z 0 )
    ( check `flags N clear` == & . . m cpu nzcv FLAG_N 0 )
}

// ubfm/sbfm behind the lsl/lsr/asr aliases, plus movn/movk:
//   x1=1; lsl x2,x1,#4 → 16; lsr x3,x2,#2 → 4
//   x5=-1 (movn #0); asr x6,x5,#3 → -1
//   x7=-1; movk x7,#0x1234,lsl#32 → 0xFFFF1234FFFFFFFF
//   x0 = x2+x3+x6 = 19; exit(19)
@ t_bitfield → v {
    : ( Vec i ) p ( mkprog )
    ( emit p ( a64_encode OP_MOVZ 1 0 0 0 0 1 ) )
    // lsl x2, x1, #4  ↔ ubfm x2, x1, #60, #59
    ( emit p ( a64_encode OP_UBFM 2 1 0 0 0 + << 60 6 59 ) )
    // lsr x3, x2, #2  ↔ ubfm x3, x2, #2, #63
    ( emit p ( a64_encode OP_UBFM 3 2 0 0 0 + << 2 6 63 ) )
    ( emit p ( a64_encode OP_MOVN 5 0 0 0 0 0 ) )
    // asr x6, x5, #3  ↔ sbfm x6, x5, #3, #63
    ( emit p ( a64_encode OP_SBFM 6 5 0 0 0 + << 3 6 63 ) )
    ( emit p ( a64_encode OP_MOVN 7 0 0 0 0 0 ) )
    ( emit p ( a64_encode OP_MOVK_LSL32 7 0 0 0 0 << 0x1234 32 ) )
    ( emit p ( a64_encode OP_ADD_REG 0 2 3 0 0 0 ) )
    ( emit p ( a64_encode OP_ADD_REG 0 0 6 0 0 0 ) )
    ( emit p ( a64_encode OP_MOVZ 8 0 0 0 0 93 ) )
    ( emit p ( a64_encode OP_SVC 0 0 0 0 0 0 ) )
    : ~ Machine m ( run_prog p 1000 )
    ( check `bitfield exit=19` == . m exit_code 19 )
    ( check `bitfield movk` == ( cpu_rz . m cpu 7 ) 0xFFFF1234FFFFFFFF )
    ( check `bitfield asr=-1` == ( cpu_rz . m cpu 6 ) -1 )
}

// bl/ret: bl +12 skips to the subroutine; ret returns to the instruction
// after the bl. exit(42).
@ t_blret → v {
    : ( Vec i ) p ( mkprog )
    ( emit p ( a64_encode OP_BL 0 0 0 0 0 12 ) )  // 0x1000: bl 0x100C
    ( emit p ( a64_encode OP_MOVZ 8 0 0 0 0 93 ) )  // 0x1004
    ( emit p ( a64_encode OP_SVC 0 0 0 0 0 0 ) )  // 0x1008
    ( emit p ( a64_encode OP_MOVZ 0 0 0 0 0 42 ) )  // 0x100C
    ( emit p ( a64_encode OP_RET 0 30 0 0 0 0 ) )  // 0x1010: ret (rn=30)
    : ~ Machine m ( run_prog p 1000 )
    ( check `blret exit=42` == . m exit_code 42 )
    ( check `blret steps=5` == . m steps 5 )
}

// str/ldr round-trip through the window: x10=0x2000, x0=65,
// str x0,[x10]; ldr x1,[x10]; exit(x1) → 65.
@ t_memround → v {
    : ( Vec i ) p ( mkprog )
    ( emit p ( a64_encode OP_MOVZ 10 0 0 0 0 0x2000 ) )
    ( emit p ( a64_encode OP_MOVZ 0 0 0 0 0 65 ) )
    ( emit p ( a64_encode OP_STR 0 10 0 0 0 0 ) )
    ( emit p ( a64_encode OP_LDR 1 10 0 0 0 0 ) )
    ( emit p ( a64_encode OP_MOVZ 8 0 0 0 0 93 ) )
    ( emit p ( a64_encode OP_SVC 0 0 0 0 0 0 ) )
    : ~ Machine m ( run_prog p 1000 )
    ( check `memround exit=65` == . m exit_code 65 )
    ( check `memround window` == ( mem_r64 . m mem 0x2000 ) 65 )
}

// fuel: b . loops forever; fuel 50 must stop it.
@ t_fuel → v {
    : ( Vec i ) p ( mkprog )
    ( emit p ( a64_encode OP_B 0 0 0 0 0 0 ) )
    : ~ Machine m ( run_prog p 50 )
    ( check `fuel stop` != ( nurl_str_eq . m stop `fuel exhausted` ) 0 )
    ( check `fuel steps=50` == . m steps 50 )
}

// mem fault: ldr from 0xFFF0000 (outside the 1 MiB window).
@ t_fault → v {
    : ( Vec i ) p ( mkprog )
    ( emit p ( a64_encode OP_MOVZ_LSL16 10 0 0 0 0 << 0xFFF 16 ) )
    ( emit p ( a64_encode OP_LDR 0 10 0 0 0 0 ) )
    : ~ Machine m ( run_prog p 1000 )
    ( check `fault stop` != ( nurl_str_eq . m stop `mem: read64 outside window` ) 0 )
    ( check `fault addr` == . . m mem fault_addr 0xFFF0000 )
    ( check `fault steps=2` == . m steps 2 )
}

// unknown instruction: the zero word does not decode.
@ t_badop → v {
    : ( Vec i ) p ( mkprog )
    ( emit p 0 )
    : ~ Machine m ( run_prog p 1000 )
    ( check `badop stop` != ( nurl_str_eq . m stop `unknown instruction` ) 0 )
    ( check `badop word` == . m bad_word 0 )
}

// unknown syscall: x8=999 → x0 = -ENOSYS = -38; exit(x0&0xff) = 218.
@ t_enosys → v {
    : ( Vec i ) p ( mkprog )
    ( emit p ( a64_encode OP_MOVZ 8 0 0 0 0 999 ) )
    ( emit p ( a64_encode OP_SVC 0 0 0 0 0 0 ) )
    ( emit p ( a64_encode OP_MOVZ 8 0 0 0 0 93 ) )
    ( emit p ( a64_encode OP_SVC 0 0 0 0 0 0 ) )
    : ~ Machine m ( run_prog p 1000 )
    ( check `enosys exit=218` == . m exit_code 218 )
    ( check `enosys recorded` == ( vec_len [i] . m bad_syscalls ) 1 )
    ( check `enosys nr=999` == ( vec_at [i] . m bad_syscalls 0 ) 999 )
}

// write syscall into the capture buffer: fd 1, "hi" at 0x2000.
@ t_write → v {
    : ~ Machine m ( machine_new 1048576 1000 F )
    = . m capture T
    ( mem_w8 . m mem 0x2000 104 )
    ( mem_w8 . m mem 0x2001 105 )
    : ( Vec i ) p ( mkprog )
    ( emit p ( a64_encode OP_MOVZ 0 0 0 0 0 1 ) )
    ( emit p ( a64_encode OP_MOVZ 1 0 0 0 0 0x2000 ) )
    ( emit p ( a64_encode OP_MOVZ 2 0 0 0 0 2 ) )
    ( emit p ( a64_encode OP_MOVZ 8 0 0 0 0 64 ) )
    ( emit p ( a64_encode OP_SVC 0 0 0 0 0 0 ) )
    ( emit p ( a64_encode OP_MOVZ 8 0 0 0 0 93 ) )
    ( emit p ( a64_encode OP_SVC 0 0 0 0 0 0 ) )
    ( load_words m 4096 p )
    = . . m cpu pc 4096
    ( machine_run m )
    ( check `write exit=2 (count)` == . m exit_code 2 )
    ( check `write captured` == ( vec_len [u] . m out ) 2 )
    ( check `write byte0` == ( vec_at [u] . m out 0 ) 104 )
    ( check `write byte1` == ( vec_at [u] . m out 1 ) 105 )
}

// write to a bad fd returns -EBADF (-9): exit((-9)&0xff) = 247.
@ t_ebadf → v {
    : ( Vec i ) p ( mkprog )
    ( emit p ( a64_encode OP_MOVZ 0 0 0 0 0 7 ) )
    ( emit p ( a64_encode OP_MOVZ 1 0 0 0 0 0x2000 ) )
    ( emit p ( a64_encode OP_MOVZ 2 0 0 0 0 2 ) )
    ( emit p ( a64_encode OP_MOVZ 8 0 0 0 0 64 ) )
    ( emit p ( a64_encode OP_SVC 0 0 0 0 0 0 ) )
    ( emit p ( a64_encode OP_MOVZ 8 0 0 0 0 93 ) )
    ( emit p ( a64_encode OP_SVC 0 0 0 0 0 0 ) )
    : ~ Machine m ( run_prog p 1000 )
    ( check `ebadf exit=247` == . m exit_code 247 )
}

// udiv/sdiv edge cases: division by zero gives 0 (no trap), and
// sdiv MIN/-1 gives MIN — NURL's / panics on both, so the
// interpreter guards them.
@ t_div → v {
    : ( Vec i ) p ( mkprog )
    ( emit p ( a64_encode OP_MOVZ 1 0 0 0 0 42 ) )
    ( emit p ( a64_encode OP_MOVZ 2 0 0 0 0 0 ) )
    ( emit p ( a64_encode OP_UDIV 3 1 2 0 0 0 ) )
    ( emit p ( a64_encode OP_SDIV 4 1 2 0 0 0 ) )
    ( emit p ( a64_encode OP_MOVZ 5 0 0 0 0 1 ) )
    // lsl x5, x5, #63 ↔ ubfm x5, x5, #1, #0 → x5 = MIN
    ( emit p ( a64_encode OP_UBFM 5 5 0 0 0 64 ) )
    ( emit p ( a64_encode OP_MOVN 6 0 0 0 0 0 ) )
    ( emit p ( a64_encode OP_SDIV 7 5 6 0 0 0 ) )
    ( emit p ( a64_encode OP_MOVZ 8 0 0 0 0 93 ) )
    ( emit p ( a64_encode OP_SVC 0 0 0 0 0 0 ) )
    : ~ Machine m ( run_prog p 1000 )
    ( check `div udiv/0=0` == ( cpu_rz . m cpu 3 ) 0 )
    ( check `div sdiv/0=0` == ( cpu_rz . m cpu 4 ) 0 )
    ( check `div MIN/-1=MIN` == ( cpu_rz . m cpu 7 ) 0x8000000000000000 )
}

// csinc and the cset alias: subs xzr,x1,#5 with x1=5 → Z=1.
// csinc x0,x1,x2,eq → 5; csinc x3,x1,x2,ne → x2+1 = 8;
// cset x4,eq ↔ csinc x4,xzr,xzr,ne → 1.
@ t_csinc → v {
    : ( Vec i ) p ( mkprog )
    ( emit p ( a64_encode OP_MOVZ 1 0 0 0 0 5 ) )
    ( emit p ( a64_encode OP_MOVZ 2 0 0 0 0 7 ) )
    ( emit p ( a64_encode OP_SUBS 31 1 0 0 0 5 ) )
    ( emit p ( a64_encode OP_CSINC 0 1 2 0 0 0 ) )
    ( emit p ( a64_encode OP_CSINC 3 1 2 0 1 0 ) )
    ( emit p ( a64_encode OP_CSINC 4 31 31 0 1 0 ) )
    ( emit p ( a64_encode OP_MOVZ 8 0 0 0 0 93 ) )
    ( emit p ( a64_encode OP_SVC 0 0 0 0 0 0 ) )
    : ~ Machine m ( run_prog p 1000 )
    ( check `csinc eq` == ( cpu_rz . m cpu 0 ) 5 )
    ( check `csinc ne` == ( cpu_rz . m cpu 3 ) 8 )
    ( check `cset eq` == ( cpu_rz . m cpu 4 ) 1 )
}

// cbz/cbnz taken branches skip the following movz.
@ t_cbz → v {
    : ( Vec i ) p ( mkprog )
    ( emit p ( a64_encode OP_MOVZ 1 0 0 0 0 0 ) )
    ( emit p ( a64_encode OP_MOVZ 2 0 0 0 0 3 ) )
    ( emit p ( a64_encode OP_CBZ 1 0 0 0 0 8 ) )  // 0x1008: taken → 0x1010
    ( emit p ( a64_encode OP_MOVZ 0 0 0 0 0 1 ) )  // 0x100C: skipped
    ( emit p ( a64_encode OP_CBNZ 2 0 0 0 0 8 ) )  // 0x1010: taken → 0x1018
    ( emit p ( a64_encode OP_MOVZ 0 0 0 0 0 2 ) )  // 0x1014: skipped
    ( emit p ( a64_encode OP_MOVZ 0 0 0 0 0 7 ) )  // 0x1018
    ( emit p ( a64_encode OP_MOVZ 8 0 0 0 0 93 ) )
    ( emit p ( a64_encode OP_SVC 0 0 0 0 0 0 ) )
    : ~ Machine m ( run_prog p 1000 )
    ( check `cbz/cbnz exit=7` == . m exit_code 7 )
    // the two that are jumped over are not counted
    ( check `cbz/cbnz both taken` == . m steps 7 )
}

// The 32-bit and pair load/store forms. W writes zero-extend, so
// ldrsb.w/ldrsh.w leave 0xFFFFFF80 / 0xFFFF8001 in the x register.
@ t_loads → v {
    : ~ Machine m ( machine_new 1048576 1000 F )
    ( mem_w32 . m mem 0x2000 0x11223344 )
    ( mem_w32 . m mem 0x2004 0x55667788 )
    ( mem_w8 . m mem 0x2008 0x80 )
    ( mem_w16 . m mem 0x200A 0x8001 )
    : ( Vec i ) p ( mkprog )
    ( emit p ( a64_encode OP_MOVZ 10 0 0 0 0 0x2000 ) )
    ( emit p ( a64_encode OP_LDR_W 1 10 0 0 0 0 ) )
    ( emit p ( a64_encode OP_LDR_W 2 10 0 0 0 4 ) )
    ( emit p ( a64_encode OP_LDRSB_W 3 10 0 0 0 8 ) )
    ( emit p ( a64_encode OP_LDRSH_W 4 10 0 0 0 10 ) )
    ( emit p ( a64_encode OP_LDP_W 5 10 0 6 0 0 ) )
    ( emit p ( a64_encode OP_STP_W 1 10 0 2 0 16 ) )
    ( emit p ( a64_encode OP_LDP_W 12 10 0 13 0 16 ) )
    ( emit p ( a64_encode OP_LDR_W_POST 9 10 0 0 0 8 ) )
    ( emit p ( a64_encode OP_LDR_W_PRE 11 10 0 0 0 -8 ) )
    ( emit p ( a64_encode OP_MOVZ 8 0 0 0 0 93 ) )
    ( emit p ( a64_encode OP_SVC 0 0 0 0 0 0 ) )
    ( load_words m 4096 p )
    = . . m cpu pc 4096
    ( machine_run m )
    ( check `loads stop=exit` != ( nurl_str_eq . m stop `exit` ) 0 )
    ( check `loads ldr.w` == ( cpu_rz . m cpu 1 ) 0x11223344 )
    ( check `loads ldr.w #4` == ( cpu_rz . m cpu 2 ) 0x55667788 )
    ( check `loads ldrsb.w` == ( cpu_rz . m cpu 3 ) 0xFFFFFF80 )
    ( check `loads ldrsh.w` == ( cpu_rz . m cpu 4 ) 0xFFFF8001 )
    ( check `loads ldp.w a` == ( cpu_rz . m cpu 5 ) 0x11223344 )
    ( check `loads ldp.w b` == ( cpu_rz . m cpu 6 ) 0x55667788 )
    ( check `loads stp/ldp.w a` == ( cpu_rz . m cpu 12 ) 0x11223344 )
    ( check `loads stp/ldp.w b` == ( cpu_rz . m cpu 13 ) 0x55667788 )
    ( check `loads post.w` == ( cpu_rz . m cpu 9 ) 0x11223344 )
    ( check `loads pre.w` == ( cpu_rz . m cpu 11 ) 0x11223344 )
    ( check `loads x10 final` == ( cpu_rz . m cpu 10 ) 0x2000 )
}

// adr/adrp: adrp x0 at pc=0x1000 with imm 0x1000 → (0x1000 & ~0xFFF)
// + 0x1000 = 0x2000; adr x1 at pc=0x1004 with imm 0x20 → 0x1024.
@ t_adr → v {
    : ( Vec i ) p ( mkprog )
    ( emit p ( a64_encode OP_ADRP 0 0 0 0 0 0x1000 ) )
    ( emit p ( a64_encode OP_ADR 1 0 0 0 0 0x20 ) )
    ( emit p ( a64_encode OP_MOVZ 8 0 0 0 0 93 ) )
    ( emit p ( a64_encode OP_SVC 0 0 0 0 0 0 ) )
    : ~ Machine m ( run_prog p 1000 )
    ( check `adrp` == ( cpu_rz . m cpu 0 ) 0x2000 )
    ( check `adr` == ( cpu_rz . m cpu 1 ) 0x1024 )
}

// ── ELF loader validation ────────────────────────────────────────

@ put16 ( Vec u ) b i off i v → v {
    ( vec_set [u] b off # u v )
    ( vec_set [u] b + off 1 # u >> v 8 )
}

@ put32 ( Vec u ) b i off i v → v {
    ( put16 b off v )
    ( put16 b + off 2 >> v 16 )
}

@ put64 ( Vec u ) b i off i v → v {
    ( put32 b off v )
    ( put32 b + off 4 >> v 32 )
}

// A minimal ELF64 header; the caller adds program headers at 64.
@ elf_head ( Vec u ) img i entry i phnum → v {
    ( vec_set [u] img 0 0x7f )
    ( vec_set [u] img 1 69 )
    ( vec_set [u] img 2 76 )
    ( vec_set [u] img 3 70 )
    ( vec_set [u] img 4 2 )
    ( vec_set [u] img 5 1 )
    ( vec_set [u] img 6 1 )
    ( put16 img 16 2 )
    ( put16 img 18 183 )
    ( put32 img 20 1 )
    ( put64 img 24 entry )
    ( put64 img 32 64 )
    ( put16 img 54 56 )
    ( put16 img 56 phnum )
}

@ t_elfbad → v {
    : ~ Machine m ( machine_new 1048576 1000 F )
    : ( Vec u ) img ( vec_zeroed [u] 64 )
    ?? ( elf_load img . m mem ) {
        T entry → { ( check `elf bad magic rejected` 0 ) }
        F e → {
            ?? e {
                EBadMagic → { ( check `elf bad magic rejected` 1 ) }
                _ → { ( check `elf bad magic rejected` 0 ) }
            }
        }
    }
    // a short file
    : ( Vec u ) tiny ( vec_zeroed [u] 20 )
    ?? ( elf_load tiny . m mem ) {
        T entry → { ( check `elf short rejected` 0 ) }
        F e → {
            ?? e {
                EShort → { ( check `elf short rejected` 1 ) }
                _ → { ( check `elf short rejected` 0 ) }
            }
        }
    }
}

@ t_elfinterp → v {
    // PT_INTERP is parsed, not rejected: a valid interpreter path
    // lands in ElfInfo.interp (main.nu then loads the interpreter
    // from the guest rootfs with elf_load_base); a bad one (path
    // outside the file, or empty) is still EInterp.
    : ~ Machine m ( machine_new 1048576 1000 F )
    : ( Vec u ) img ( vec_zeroed [u] 160 )
    ( elf_head img 0x1000 1 )
    ( put32 img 64 3 )  // p_type = PT_INTERP
    ( put64 img 72 128 )  // p_offset: path past the phdr table
    ( put64 img 96 11 )  // p_filesz: "/lib/ld.so" + NUL
    : ( Vec u ) pb ( vec_zeroed [u] 11 )
    ( vec_set [u] pb 0 0x2f )  // /
    ( vec_set [u] pb 1 0x6c )  // l
    ( vec_set [u] pb 2 0x69 )  // i
    ( vec_set [u] pb 3 0x62 )  // b
    ( vec_set [u] pb 4 0x2f )  // /
    ( vec_set [u] pb 5 0x6c )  // l
    ( vec_set [u] pb 6 0x64 )  // d
    ( vec_set [u] pb 7 0x2e )  // .
    ( vec_set [u] pb 8 0x73 )  // s
    ( vec_set [u] pb 9 0x6f )  // o
    : ~ i k 0
    ~ < k 11 { ( vec_set [u] img + 128 k ( vec_at [u] pb k ) ) = k + k 1 }
    : ~ ElfInfo info ( elf_info_zero )
    ?? ( elf_load_full img . m mem info ) {
        T entry → {
            ( check `elf interp entry` == entry 0x1000 )
            ( check `elf interp path` ( string_eq . info interp ( string_from `/lib/ld.so` ) ) )
        }
        F e → { ( check `elf interp parsed` 0 ) }
    }
    // bad PT_INTERP: path offset beyond the end of the image
    : ( Vec u ) bad ( vec_zeroed [u] 120 )
    ( elf_head bad 0x1000 1 )
    ( put32 bad 64 3 )
    ( put64 bad 72 200 )
    ( put64 bad 96 8 )
    ?? ( elf_load bad . m mem ) {
        T entry → { ( check `elf bad interp rejected` 0 ) }
        F e → {
            ?? e {
                EInterp → { ( check `elf bad interp rejected` 1 ) }
                _ → { ( check `elf bad interp rejected` 0 ) }
            }
        }
    }
}

@ t_elfsegment → v {
    : ~ Machine m ( machine_new 1048576 1000 F )
    : ( Vec u ) img ( vec_zeroed [u] 120 )
    ( elf_head img 0x1000 1 )
    ( put32 img 64 1 )  // p_type = PT_LOAD
    ( put64 img 72 0 )  // p_offset
    ( put64 img 80 0x200000 )  // p_vaddr: outside the 1 MiB window
    ( put64 img 96 4 )  // p_filesz
    ( put64 img 104 4 )  // p_memsz
    ?? ( elf_load img . m mem ) {
        T entry → { ( check `elf segment outside rejected` 0 ) }
        F e → {
            ?? e {
                ESegment → { ( check `elf segment outside rejected` 1 ) }
                _ → { ( check `elf segment outside rejected` 0 ) }
            }
        }
    }
}

// A valid one-segment image: 4 bytes at file 0x100 → vaddr 0x2000,
// memsz 8 (bss stays zero), entry 0x2000.
@ t_elfgood → v {
    : ~ Machine m ( machine_new 1048576 1000 F )
    : ( Vec u ) img ( vec_zeroed [u] 260 )
    ( elf_head img 0x2000 1 )
    ( put32 img 64 1 )
    ( put64 img 72 0x100 )
    ( put64 img 80 0x2000 )
    ( put64 img 96 4 )
    ( put64 img 104 8 )
    ( vec_set [u] img 0x100 0xDE )
    ( vec_set [u] img 0x101 0xAD )
    ( vec_set [u] img 0x102 0xBE )
    ( vec_set [u] img 0x103 0xEF )
    ?? ( elf_load img . m mem ) {
        F e → { ( check `elf good loads` 0 ) }
        T entry → {
            ( check `elf good entry` == entry 0x2000 )
            ( check `elf good bytes` == ( mem_r32 . m mem 0x2000 ) 0xEFBEADDE )
            ( check `elf good bss zero` == ( mem_r32 . m mem 0x2004 ) 0 )
        }
    }
}

// ── the golden guests, through the library with capture ──────────

@ out_eq String want ( Vec u ) got → b {
    : i n ( string_len want )
    ? != n ( vec_len [u] got ) { ^ F } {}
    : ~ i k 0
    ~ < k n {
        ? != ( string_get want k ) # i ( vec_at [u] got k ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

@ run_guest s name ( Vec u ) img String want_out i want_code → v {
    : ~ Machine m ( machine_new 67108864 100000000 F )
    = . m capture T
    ?? ( elf_load img . m mem ) {
        F e → { ( check ( nurl_str_cat name ` elf load` ) 0 ) }
        T entry → {
            = . . m cpu pc entry
            : ( Vec String ) argv ( vec_new [String] )
            ( vec_push [String] argv ( string_from `guest` ) )
            ? ! ( build_stack m argv ) {
                ( check ( nurl_str_cat name ` stack` ) 0 )
                ^ v
            } {}
            ( machine_run m )
            ( check ( nurl_str_cat name ` stop=exit` ) != ( nurl_str_eq . m stop `exit` ) 0 )
            ( check ( nurl_str_cat name ` exit code` ) == . m exit_code want_code )
            ( check ( nurl_str_cat name ` stdout` ) ( out_eq want_out . m out ) )
        }
    }
}

@ t_guest s name → v {
    : s elfp ( nurl_str_cat `tests/guests/` name )
    : s elfp2 ( nurl_str_cat elfp `.elf` )
    ?? ( read_file_bytes elfp2 ) {
        F e → {
            ( nurl_println ( nurl_str_cat3 `skip ` name ` (run tests/golden.sh to assemble)` ) )
        }
        T img → {
            : s outp ( nurl_str_cat `tests/expected/` name )
            : s outexp ( nurl_str_cat outp `.stdout` )
            : s codexp ( nurl_str_cat outp `.code` )
            ?? ( read_file outexp ) {
                F e → { ( check ( nurl_str_cat name ` expected stdout readable` ) 0 ) }
                T want_out → {
                    ?? ( read_file codexp ) {
                        F e → { ( check ( nurl_str_cat name ` expected code readable` ) 0 ) }
                        T wt → {
                            ?? ( string_to_int wt ) {
                                F e → { ( check ( nurl_str_cat name ` expected code parses` ) 0 ) }
                                T want_code → { ( run_guest name img want_out want_code ) }
                            }
                        }
                    }
                }
            }
        }
    }
}

// ── the rows appended to the a64 table on 2026-12-26 (ops 75..80) ──
// ldur/stur (unscaled), subs.reg (cmp register), eor.reg.lsl,
// add.reg.lsr, ldr.reg (register offset). One program exercises all
// six; hand-computed expectation in the comments.

@ t_ext → v {
    : ( Vec i ) p ( mkprog )
    ( emit p ( a64_encode OP_MOVZ 10 0 0 0 0 0x2000 ) )  // 0x1000: x10 = 0x2000
    ( emit p ( a64_encode OP_MOVZ 0 0 0 0 0 77 ) )  // 0x1004: x0 = 77
    ( emit p ( a64_encode OP_STR 0 10 0 0 0 16 ) )  // 0x1008: [0x2010] = 77
    ( emit p ( a64_encode OP_MOVZ 11 0 0 0 0 2 ) )  // 0x100c: x11 = 2
    ( emit p ( a64_encode OP_LDR_REG 1 10 11 0 0 7 ) )  // 0x1010: x1 = [x10 + x11<<3] = 77 (REGZ: uxtx, S=1)
    ( emit p ( a64_encode OP_STUR 1 10 0 0 0 -8 ) )  // 0x1014: [0x1ff8] = 77
    ( emit p ( a64_encode OP_LDUR 2 10 0 0 0 -8 ) )  // 0x1018: x2 = 77
    ( emit p ( a64_encode OP_MOVZ 3 0 0 0 0 7 ) )  // 0x101c: x3 = 7
    ( emit p ( a64_encode OP_MOVZ 4 0 0 0 0 9 ) )  // 0x1020: x4 = 9
    ( emit p ( a64_encode OP_SUBS_REG 5 3 4 0 0 0 ) )  // 0x1024: x5 = 7-9 = -2, N=1 C=0
    ( emit p ( a64_encode OP_CSEL 6 5 4 0 11 0 ) )  // 0x1028: lt holds → x6 = -2
    ( emit p ( a64_encode OP_EOR_REG_LSL 7 3 4 0 0 4 ) )  // 0x102c: x7 = 7 ^ (9<<4) = 151
    ( emit p ( a64_encode OP_ADD_REG_LSR 0 6 7 0 0 1 ) )  // 0x1030: x0 = -2 + (151>>1) = 73
    ( emit p ( a64_encode OP_ADD_REG 0 0 1 0 0 0 ) )  // 0x1034: x0 = 73 + 77 = 150
    ( emit p ( a64_encode OP_ADD_REG 0 0 2 0 0 0 ) )  // 0x1038: x0 = 150 + 77 = 227
    ( emit p ( a64_encode OP_MOVZ 8 0 0 0 0 93 ) )  // 0x103c
    ( emit p ( a64_encode OP_SVC 0 0 0 0 0 0 ) )  // 0x1040
    : ~ Machine m ( run_prog p 1000 )
    ( check `ext exit=227` == . m exit_code 227 )
    ( check `ext subs result` == ( cpu_rz . m cpu 5 ) -2 )
    ( check `ext stur wrote` == ( mem_r64 . m mem 0x1ff8 ) 77 )
    ( check `ext N set` != & . . m cpu nzcv FLAG_N 0 )
    ( check `ext C clear` == & . . m cpu nzcv FLAG_C 0 )
}

// ── system mode: bare-metal machines with MMIO ──────────
// A system machine is a user machine with mem_enable_system set: the
// window is flat RAM, the PL011 UART page at 0x09000000 transmits DR
// writes to the capture buffer (capture set here) or host stdout, the
// finisher page at 0x04000000 stops the machine with its exit code,
// and svc stops with a named reason. Device pages are checked before
// RAM, so they work whether or not they lie inside the RAM span.

@ run_prog_system ( Vec i ) prog i fuel → Machine {
    : ~ Machine m ( machine_new 134217728 fuel F )
    = . m capture T
    ( mem_enable_system . m mem )
    ( load_words m 4096 prog )
    = . . m cpu pc 4096
    ( machine_run m )
    ^ m
}

// UART + finisher, encoder-free (words verified with decode_check):
// movz x19,#0x900,lsl16; movz w0,#65; strb w0,[x19] → transmits 'A';
// movz x18,#0x400,lsl16; movz w0,#0; str w0,[x18] → finisher exit 0.
@ t_system_uart → v {
    : ( Vec i ) p ( mkprog )
    ( emit p 0xd2a12013 )  // movz x19, #0x900, lsl #16
    ( emit p 0x52800820 )  // movz w0, #65 ('A')
    ( emit p 0x39000260 )  // strb w0, [x19] → UART DR
    ( emit p 0xd2a08012 )  // movz x18, #0x400, lsl #16
    ( emit p 0x52800000 )  // movz w0, #0
    ( emit p 0xb9000240 )  // str w0, [x18] → finisher
    : ~ Machine m ( run_prog_system p 1000 )
    ( check `system uart stop=finisher` != ( nurl_str_eq . m stop `finisher` ) 0 )
    ( check `system uart exit 0` == . m exit_code 0 )
    ( check `system uart byte` ( out_eq ( string_from `A` ) . m out ) )
}

// The finisher's exit-code path: str w0,[x18] with w0=7 → exit 7.
@ t_system_fin → v {
    : ( Vec i ) p ( mkprog )
    ( emit p 0xd2a08012 )  // movz x18, #0x400, lsl #16
    ( emit p 0x528000e0 )  // movz w0, #7
    ( emit p 0xb9000240 )  // str w0, [x18] → finisher, exit 7
    ( emit p 0x14000000 )  // b .
    : ~ Machine m ( run_prog_system p 1000 )
    ( check `system fin stop=finisher` != ( nurl_str_eq . m stop `finisher` ) 0 )
    ( check `system fin exit 7` == . m exit_code 7 )
}

// svc in system mode stops with a named reason (no exception
// vectors yet) instead of dispatching a Linux syscall.
@ t_system_svc → v {
    : ( Vec i ) p ( mkprog )
    ( emit p ( a64_encode OP_MOVZ 8 0 0 0 0 93 ) )
    ( emit p ( a64_encode OP_SVC 0 0 0 0 0 0 ) )
    : ~ Machine m ( run_prog_system p 1000 )
    ( check `system svc stop` != ( nurl_str_eq . m stop `svc in system mode (no exception vectors)` ) 0 )
}

// An unmapped store stops with the named mem fault, not a crash.
@ t_system_fault → v {
    : ( Vec i ) p ( mkprog )
    ( emit p 0xd2a20013 )  // movz x19, #0x1000, lsl #16 → 0x10000000
    ( emit p 0x52800020 )  // movz w0, #1
    ( emit p 0xb9000260 )  // str w0, [x19] → unmapped (128 MiB RAM)
    : ~ Machine m ( run_prog_system p 1000 )
    ( check `system fault stop` != ( nurl_str_eq . m stop `mem: write32 outside window` ) 0 )
    ( check `system fault addr` == . . m mem fault_addr 268435456 )
}

// User mode is untouched by the device pages: with `system` clear,
// the same addresses are plain RAM (256 MiB window so both pages lie
// inside it) — no finisher, no UART buffer, no fault.
@ t_usermode_nodevices → v {
    : ~ Machine m ( machine_new 268435456 1000 F )
    ( mem_w32 . m mem FIN_BASE 305419896 )
    ( check `user mode finisher page is RAM` == ( mem_r32 . m mem FIN_BASE ) 305419896 )
    ( check `user mode not finished` ? . . m mem finished 0 1 )
    ( mem_w8 . m mem UART_BASE 65 )
    ( check `user mode uart page is RAM` == ( mem_r8 . m mem UART_BASE ) 65 )
    ( check `user mode uart buffer empty` == ( vec_len [u] . . m mem uart ) 0 )
    ( check `user mode no fault` ? ( mem_faulted . m mem ) 0 1 )
}

// The assembled bare-metal guests through the library with capture
// (tests/system.sh assembles them; skip when the .bin is absent).
@ run_system_guest s name ( Vec u ) img i want_code String want_out → v {
    : ~ Machine m ( machine_new 134217728 100000000 F )
    = . m capture T
    ( mem_enable_system . m mem )
    ( mem_write_bytes . m mem 524288 img 0 ( vec_len [u] img ) )
    = . . m cpu pc 524288
    = . . m cpu sp & . . m mem size ~ 15
    ( machine_run m )
    ( check ( nurl_str_cat name ` stop=finisher` ) != ( nurl_str_eq . m stop `finisher` ) 0 )
    ( check ( nurl_str_cat name ` exit code` ) == . m exit_code want_code )
    ( check ( nurl_str_cat name ` stdout` ) ( out_eq want_out . m out ) )
}

@ t_system_guest s name i want_code String want_out → v {
    : s binp ( nurl_str_cat `tests/guests/baremetal/` name )
    : s binp2 ( nurl_str_cat binp `.bin` )
    ?? ( read_file_bytes binp2 ) {
        F e → {
            ( nurl_println ( nurl_str_cat3 `skip ` name ` (run tests/system.sh to assemble)` ) )
        }
        T img → { ( run_system_guest name img want_code want_out ) }
    }
}

@ t_system_hello → v {
    : String want ( string_new )
    ( string_push_str want `hello from bare metal aarch64` )
    ( string_push_char want 10 )
    ( t_system_guest `hello` 0 want )
}

@ t_system_fin7 → v {
    ( t_system_guest `fin7` 7 ( string_new ) )
}

@ t_system_fault_guest → v {
    ?? ( read_file_bytes `tests/guests/baremetal/fault.bin` ) {
        F e → { ( nurl_println `skip fault (run tests/system.sh to assemble)` ) }
        T img → {
            : ~ Machine m ( machine_new 134217728 100000000 F )
            = . m capture T
            ( mem_enable_system . m mem )
            ( mem_write_bytes . m mem 524288 img 0 ( vec_len [u] img ) )
            = . . m cpu pc 524288
            ( machine_run m )
            ( check `fault stop is mem fault` != ( nurl_str_eq . m stop `mem: write32 outside window` ) 0 )
            ( check `fault addr` == . . m mem fault_addr 268435456 )
        }
    }
}

// ── mmap zeroing (the "invalid stdio handle" root-cause fix) ──
// POSIX: an anonymous mapping reads as zero even over memory an
// earlier mapping dirtied, and the tail of a file mapping past EOF
// reads as zero. ld.so depends on both when loading a library whose
// bss overlaps file bytes (it maps the file page-granular, then
// clears bss with an anonymous MAP_FIXED mmap); without the zeroing
// the file's non-segment bytes (build-id note & co) landed in bss
// and glibc's stdio-handle validation aborted. These tests dirty the
// target range first, then map over it.

@ t_mmap_anon_zero → v {
    : ~ Machine m ( machine_new 1048576 1000 F )
    ( mem_w64 . m mem 0x2000 0xdeadbeef )
    ( mem_w64 . m mem 0x2ff8 0xdeadbeef )
    // mmap(0x2000, 0x1000, RW, MAP_FIXED|MAP_ANONYMOUS, -1, 0)
    ( cpu_wz . m cpu 0 0x2000 )
    ( cpu_wz . m cpu 1 0x1000 )
    ( cpu_wz . m cpu 2 3 )
    ( cpu_wz . m cpu 3 0x30 )
    ( cpu_wz . m cpu 4 -1 )
    ( cpu_wz . m cpu 5 0 )
    ( sys_mmap m )
    : i ret ( cpu_rz . m cpu 0 )
    : i lo ( mem_r64 . m mem 0x2000 )
    : i hi ( mem_r64 . m mem 0x2ff8 )
    ( check `mmap anon ret=addr` == ret 0x2000 )
    ( check `mmap anon zeroed lo` == lo 0 )
    ( check `mmap anon zeroed hi` == hi 0 )
}

@ t_mmap_file_tail → v {
    : ~ Machine m ( machine_new 1048576 1000 F )
    // a 4-byte file, open as fd 3
    : ( Vec u ) four ( vec_new [u] )
    ( vec_push [u] four 1 )
    ( vec_push [u] four 2 )
    ( vec_push [u] four 3 )
    ( vec_push [u] four 4 )
    ( locked_update [SysState] . m sys \ inout SysState s → v {
        ( vec_push [FileBody] . s bodies @ FileBody { 9 1 ( string_new ) ( vec_new [String] ) 0 0 ( vec_clone [u] four ) 4 F } )
    } )
    : ~ GuestFd g ( guest_fd_new )
    = . g kind 1
    = . g body 9
    ( vec_push [GuestFd] . m fds g )
    ( mem_w64 . m mem 0x3000 0xdeadbeef )
    ( mem_w64 . m mem 0x3ff8 0xdeadbeef )
    // mmap(0x3000, 0x1000, RW, MAP_FIXED|MAP_PRIVATE, fd 3, offset 0):
    // 4 file bytes land, the remaining 4092 must read as zero
    ( cpu_wz . m cpu 0 0x3000 )
    ( cpu_wz . m cpu 1 0x1000 )
    ( cpu_wz . m cpu 2 3 )
    ( cpu_wz . m cpu 3 0x10 )
    ( cpu_wz . m cpu 4 3 )
    ( cpu_wz . m cpu 5 0 )
    ( sys_mmap m )
    : i ret ( cpu_rz . m cpu 0 )
    : i b0 ( mem_r8 . m mem 0x3000 )
    : i b3 ( mem_r8 . m mem 0x3003 )
    : i tail ( mem_r64 . m mem 0x3008 )
    : i hi ( mem_r64 . m mem 0x3ff8 )
    ( check `mmap file ret=addr` == ret 0x3000 )
    ( check `mmap file byte0` == b0 1 )
    ( check `mmap file byte3` == b3 4 )
    ( check `mmap file tail zeroed` == tail 0 )
    ( check `mmap file tail hi zeroed` == hi 0 )
}

// ── socket proxy validation (the live TCP round-trip
// against a host echo server is tests/socket.sh) ──────────────────

@ t_sock_validate → v {
    : ~ Machine m ( machine_new 1048576 1000 F )
    : i neg97 - 0 97
    : i neg38 - 0 38
    : i neg9 - 0 9
    : i neg107 - 0 107
    // socket(AF_INET, SOCK_STREAM, 0) → a fd ≥ 3
    ( cpu_wz . m cpu 0 2 )
    ( cpu_wz . m cpu 1 1 )
    ( cpu_wz . m cpu 2 0 )
    ( sys_socket m )
    : ~ i fd ( cpu_rz . m cpu 0 )
    ( check `socket fd>=3` >= fd 3 )
    // bad domain → -EAFNOSUPPORT (-97)
    ( cpu_wz . m cpu 0 99 )
    ( cpu_wz . m cpu 1 1 )
    ( cpu_wz . m cpu 2 0 )
    ( sys_socket m )
    ( check `socket bad domain` == ( cpu_rz . m cpu 0 ) neg97 )
    // DGRAM (AF_INET) is a stub fd (kind 8, no host backing): the open
    // succeeds, any real use fails honestly. Documented approximation
    // (name resolution relies on /etc/hosts, nsswitch "hosts: files").
    ( cpu_wz . m cpu 0 2 )
    ( cpu_wz . m cpu 1 2 )
    ( cpu_wz . m cpu 2 0 )
    ( sys_socket m )
    : ~ i dfd ( cpu_rz . m cpu 0 )
    ( check `socket dgram stub fd>=3` >= dfd 3 )
    // connect on the dgram stub → honest failure, not a crash
    ( cpu_wz . m cpu 0 dfd )
    ( cpu_wz . m cpu 1 0x2000 )
    ( cpu_wz . m cpu 2 16 )
    ( sys_connect m )
    ( check `connect dgram stub fails` < ( cpu_rz . m cpu 0 ) 0 )
    // socket type with CLOEXEC|NONBLOCK flag bits still opens (SOCK_STREAM)
    ( cpu_wz . m cpu 0 2 )
    ( cpu_wz . m cpu 1 0x80801 )
    ( cpu_wz . m cpu 2 6 )
    ( sys_socket m )
    ( check `socket stream+flags fd>=3` >= ( cpu_rz . m cpu 0 ) 3 )
    // connect on a stdio fd → -EBADF (-9)
    ( cpu_wz . m cpu 0 1 )
    ( cpu_wz . m cpu 1 0x2000 )
    ( cpu_wz . m cpu 2 16 )
    ( sys_connect m )
    ( check `connect non-socket` == ( cpu_rz . m cpu 0 ) neg9 )
    // connect on the fresh socket with a bad-family sockaddr → -EAFNOSUPPORT
    ( mem_w16 . m mem 0x2000 99 )
    ( cpu_wz . m cpu 0 fd )
    ( cpu_wz . m cpu 1 0x2000 )
    ( cpu_wz . m cpu 2 16 )
    ( sys_connect m )
    ( check `connect bad family` == ( cpu_rz . m cpu 0 ) neg97 )
    // getpeername on the unconnected socket → -ENOTCONN (-107)
    ( cpu_wz . m cpu 0 fd )
    ( cpu_wz . m cpu 1 0x2000 )
    ( cpu_wz . m cpu 2 16 )
    ( sys_getpeername m )
    ( check `getpeername unconnected` == ( cpu_rz . m cpu 0 ) neg107 )
    // getsockopt(SOL_SOCKET, SO_ERROR) on the fresh socket → 0, value 0
    ( mem_w32 . m mem 0x2100 7 )
    ( cpu_wz . m cpu 0 fd )
    ( cpu_wz . m cpu 1 1 )
    ( cpu_wz . m cpu 2 4 )
    ( cpu_wz . m cpu 3 0x2100 )
    // the length is read from memory, and written back
    ( mem_w32 . m mem 0x2200 16 )
    ( cpu_wz . m cpu 4 0x2200 )
    ( sys_getsockopt m )
    ( check `getsockopt so_error ret` == ( cpu_rz . m cpu 0 ) 0 )
    : i soval ( mem_r32 . m mem 0x2100 )
    ( check `getsockopt so_error val` == soval 0 )
    ( check `getsockopt so_error len` == ( mem_r32 . m mem 0x2200 ) 4 )
    // setsockopt on the socket → accepted, 0
    ( cpu_wz . m cpu 0 fd )
    ( sys_setsockopt m )
    ( check `setsockopt accepted` == ( cpu_rz . m cpu 0 ) 0 )
    // close the socket fd → 0
    ( cpu_wz . m cpu 0 fd )
    ( sys_close m )
    ( check `close socket` == ( cpu_rz . m cpu 0 ) 0 )
}

// ── thread spike validation (the live 2-thread ping-pong
// byte-exact against qemu is tests/threads.sh) ────────────────────

@ t_thread_validate → v {
    : ~ Machine m ( machine_new 1048576 1000 F )
    : i neg11 - 0 11
    : i neg22 - 0 22
    : i neg38 - 0 38
    // futex WAIT with a mismatched word → -EAGAIN, no park
    ( mem_w32 . m mem 0x2000 5 )
    ( cpu_wz . m cpu 0 0x2000 )
    ( cpu_wz . m cpu 1 0 )
    ( cpu_wz . m cpu 2 7 )
    ( sys_futex m )
    ( check `futex wait mismatch eagain` == ( cpu_rz . m cpu 0 ) neg11 )
    ( check `futex wait mismatch not parked` == . . m cpu tstate 0 )
    // futex WAIT with a matching word → parks, x0 = 0
    ( cpu_wz . m cpu 0 0x2000 )
    ( cpu_wz . m cpu 1 0 )
    ( cpu_wz . m cpu 2 5 )
    ( sys_futex m )
    ( check `futex wait parks` == . . m cpu tstate 1 )
    ( check `futex wait parked addr` == . . m cpu wait_addr 0x2000 )
    ( check `futex wait ret 0` == ( cpu_rz . m cpu 0 ) 0 )
    = . . m cpu tstate 0
    = . . m cpu wait_addr -1
    // futex WAKE counts and releases parked waiters on that address
    : ~ Cpu w ( cpu_new )
    = . w tstate 1
    = . w wait_addr 0x2000
    ( vec_push [Cpu] . m parked w )
    ( check `futex wake counts` == ( futex_wake_addr m 0x2000 1 -1 ) 1 )
    ?? ( vec_get [Cpu] . m parked 0 ) {
        F → { ( check `futex wake entry present` 0 ) }
        T c → { ( check `futex wake runnable` == . c tstate 0 ) }
    }
    ( check `futex wake none left` == ( futex_wake_addr m 0x2000 1 -1 ) 0 )
    // a waiter on a DIFFERENT address is not woken
    : ~ Cpu w2 ( cpu_new )
    = . w2 tstate 1
    = . w2 wait_addr 0x2004
    ( vec_push [Cpu] . m parked w2 )
    ( check `futex wake other addr` == ( futex_wake_addr m 0x2000 1 -1 ) 0 )
    ?? ( vec_get [Cpu] . m parked 1 ) {
        F → { ( check `futex other entry present` 0 ) }
        T c → { ( check `futex other still parked` == . c tstate 1 ) }
    }
    // eventfd2(0, EFD_NONBLOCK) → fd 3 (0..2 are stdio)
    ( cpu_wz . m cpu 0 0 )
    ( cpu_wz . m cpu 1 0x800 )
    ( sys_eventfd2 m )
    : i efd ( cpu_rz . m cpu 0 )
    ( check `eventfd2 fd` == efd 3 )
    // write 5 → 8; read → 8 with value 5; read again → -EAGAIN
    ( mem_w64 . m mem 0x2100 5 )
    ( cpu_wz . m cpu 0 efd )
    ( cpu_wz . m cpu 1 0x2100 )
    ( cpu_wz . m cpu 2 8 )
    ( sys_write m )
    ( check `eventfd write` == ( cpu_rz . m cpu 0 ) 8 )
    ( cpu_wz . m cpu 0 efd )
    ( cpu_wz . m cpu 1 0x2200 )
    ( cpu_wz . m cpu 2 8 )
    ( sys_read m )
    ( check `eventfd read` == ( cpu_rz . m cpu 0 ) 8 )
    ( check `eventfd read value` == ( mem_r64 . m mem 0x2200 ) 5 )
    ( cpu_wz . m cpu 0 efd )
    ( cpu_wz . m cpu 1 0x2200 )
    ( cpu_wz . m cpu 2 8 )
    ( sys_read m )
    ( check `eventfd read eagain` == ( cpu_rz . m cpu 0 ) neg11 )
    // write with count != 8 → -EINVAL
    ( cpu_wz . m cpu 0 efd )
    ( cpu_wz . m cpu 1 0x2100 )
    ( cpu_wz . m cpu 2 4 )
    ( sys_write m )
    ( check `eventfd write einval` == ( cpu_rz . m cpu 0 ) neg22 )
    // gettid: the main thread is tid 1
    ( sys_gettid m )
    ( check `gettid main` == ( cpu_rz . m cpu 0 ) 1 )
    // clone without CLONE_VM forks: flags = SIGCHLD (17).
    // The parent gets the child pid; the child is a deep copy pushed
    // to . spawned, resuming after the svc with x0=0 and its own tid.
    = . . m cpu pc 0x1234
    ( mem_w32 . m mem 0x2400 5 )
    ( cpu_wz . m cpu 0 17 )
    ( cpu_wz . m cpu 1 0 )
    ( cpu_wz . m cpu 2 0 )
    ( cpu_wz . m cpu 3 0 )
    ( cpu_wz . m cpu 4 0 )
    ( sys_clone m )
    ( check `fork parent ret pid` == ( cpu_rz . m cpu 0 ) 2 )
    ( check `fork child queued` == ( vec_len [Machine] . m spawned ) 1 )
    // take the child out with the direct-join spelling — the only
    // binding form NURL accepts as an owner (mem_r32 is a replacing
    // inout and refuses lent bindings)
    : ~ Machine c ?? ( vec_remove [Machine] . m spawned 0 ) {
        F → ( machine_new 4096 0 F )
        T v → v
    }
    ( check `fork child x0=0` == ( vec_at [i] . . c cpu x 0 ) 0 )
    ( check `fork child pc` == . . c cpu pc 0x1234 )
    ( check `fork child tid` == . . c cpu tid 2 )
    ( check `fork child pid` == . c pid 2 )
    // deep copy: a parent write after the fork is not visible
    ( mem_w32 . m mem 0x2400 77 )
    ( check `fork child mem isolated` == ( mem_r32 . c mem 0x2400 ) 5 )
    // clone with VM|SETTLS|PARENT_SETTID|CHILD_CLEARTID (0x380100):
    // parent gets the tid (3 — the fork consumed 2), the child a
    // register copy resuming after the svc with x0=0, SP=stack,
    // TPIDR_EL0=tls; the PARENT_SETTID birth write lands at ptid but
    // NOT at a distinct ctid (the kernel only clears ctid at exit)
    ( mem_w32 . m mem 0x2300 0 )
    ( mem_w32 . m mem 0x2304 0 )
    ( cpu_wz . m cpu 0 0x380100 )
    ( cpu_wz . m cpu 1 0x5000 )
    ( cpu_wz . m cpu 2 0x2300 )
    ( cpu_wz . m cpu 3 0x6000 )
    ( cpu_wz . m cpu 4 0x2304 )
    ( sys_clone m )
    ( check `clone parent ret tid` == ( cpu_rz . m cpu 0 ) 3 )
    ( check `clone ptid birth write` == ( mem_r32 . m mem 0x2300 ) 3 )
    ( check `clone ctid no birth write` == ( mem_r32 . m mem 0x2304 ) 0 )
    ?? ( vec_get [Cpu] . m parked 2 ) {
        F → { ( check `clone child present` 0 ) }
        T c → {
            ( check `clone child x0=0` == ( vec_at [i] . c x 0 ) 0 )
            ( check `clone child pc` == . c pc 0x1234 )
            ( check `clone child sp` == . c sp 0x5000 )
            ( check `clone child tls` == . c tpidr_el0 0x6000 )
            ( check `clone child tid` == . c tid 3 )
            ( check `clone child clear_tid` == . c clear_tid 0x2304 )
            ( check `clone child runnable` == . c tstate 0 )
        }
    }
}

// thread exit (93) vs machine exit, the clear_tid exit path, and the
// scheduler's switch / deadlock stops
@ t_thread_exit → v {
    : ~ Machine m ( machine_new 1048576 1000 F )
    // a live parked thread (tid 2)
    : ~ Cpu w ( cpu_new )
    = . w tid 2
    ( vec_push [Cpu] . m parked w )
    // the running thread exits: thread exit, not machine exit
    = . . m cpu clear_tid 0x2304
    ( mem_w32 . m mem 0x2304 99 )
    ( cpu_wz . m cpu 0 7 )
    ( sys_exit m )
    ( check `exit thread tstate=2` == . . m cpu tstate 2 )
    ( check `exit thread code kept` == . . m cpu exit_code 7 )
    ( check `exit clear_tid zeroed` == ( mem_r32 . m mem 0x2304 ) 0 )
    ( check `exit thread still running` != ( nurl_str_eq . m stop `` ) 0 )
    // the scheduler switches to the live thread and drops the exited one
    ( machine_schedule m )
    ( check `schedule switched tid` == . . m cpu tid 2 )
    ( check `schedule dropped exited` == ( vec_len [Cpu] . m parked ) 0 )
    // the last thread exiting stops the machine with its code
    ( cpu_wz . m cpu 0 7 )
    ( sys_exit m )
    ( check `exit last stops` != ( nurl_str_eq . m stop `exit` ) 0 )
    ( check `exit last code` == . m exit_code 7 )
    // everyone blocked → the named deadlock stop
    : ~ Machine m2 ( machine_new 1048576 1000 F )
    = . . m2 cpu tstate 1
    ( machine_schedule m2 )
    ( check `schedule deadlock stop` != ( nurl_str_eq . m2 stop `all threads blocked` ) 0 )
}

// pipes: pipe2 pair numbering, write/read round-trip, the
// blocking-read park (PC rewound, pend_op 5, wait_ev set), generation
// bump on write, EAGAIN under O_NONBLOCK, F_GETFL, dup3 sharing, EOF
// after the last writer closes, EPIPE after the last reader closes
@ t_pipes → v {
    : ~ Machine m ( machine_new 1048576 1000 F )
    : i neg11 - 0 11
    : i neg32 - 0 32
    // pipe2(fds=0x2000, 0) → 0, pair (3,4)
    ( cpu_wz . m cpu 0 0x2000 )
    ( cpu_wz . m cpu 1 0 )
    ( sys_pipe2 m )
    ( check `pipe2 ret` == ( cpu_rz . m cpu 0 ) 0 )
    ( check `pipe2 rfd` == ( mem_r32 . m mem 0x2000 ) 3 )
    ( check `pipe2 wfd` == ( mem_r32 . m mem 0x2004 ) 4 )
    // write(w=4, "abc", 3) → 3
    ( mem_w8 . m mem 0x2100 97 )
    ( mem_w8 . m mem 0x2101 98 )
    ( mem_w8 . m mem 0x2102 99 )
    ( cpu_wz . m cpu 0 4 )
    ( cpu_wz . m cpu 1 0x2100 )
    ( cpu_wz . m cpu 2 3 )
    ( sys_write m )
    ( check `pipe write` == ( cpu_rz . m cpu 0 ) 3 )
    // read(r=3, buf, 8) → 3 with the bytes
    ( cpu_wz . m cpu 0 3 )
    ( cpu_wz . m cpu 1 0x2200 )
    ( cpu_wz . m cpu 2 8 )
    ( sys_read m )
    ( check `pipe read` == ( cpu_rz . m cpu 0 ) 3 )
    ( check `pipe read byte0` == ( mem_r8 . m mem 0x2200 ) 97 )
    ( check `pipe read byte2` == ( mem_r8 . m mem 0x2202 ) 99 )
    // blocking read on the empty pipe parks: tstate 1, pend_op 5,
    // PC rewound by 4, wait_ev = the current generation
    = . . m cpu pc 0x5000
    : i ev0 ( sys_ev m )
    ( cpu_wz . m cpu 0 3 )
    ( cpu_wz . m cpu 1 0x2200 )
    ( cpu_wz . m cpu 2 8 )
    ( sys_read m )
    ( check `pipe park tstate` == . . m cpu tstate 1 )
    ( check `pipe park pend_op` == . . m cpu pend_op 5 )
    ( check `pipe park pc rewound` == . . m cpu pc 0x4ffc )
    ( check `pipe park wait_ev` == . . m cpu wait_ev ev0 )
    // a write bumps the generation counter
    ( cpu_wz . m cpu 0 4 )
    ( cpu_wz . m cpu 1 0x2100 )
    ( cpu_wz . m cpu 2 1 )
    ( sys_write m )
    ( check `pipe write bumps ev` == ( sys_ev m ) + ev0 1 )
    // the re-executed read now returns the byte
    = . . m cpu tstate 0
    = . . m cpu pend_op 0
    ( cpu_wz . m cpu 0 3 )
    ( cpu_wz . m cpu 1 0x2200 )
    ( cpu_wz . m cpu 2 8 )
    ( sys_read m )
    ( check `pipe read after wake` == ( cpu_rz . m cpu 0 ) 1 )
    ( check `pipe read after wake byte` == ( mem_r8 . m mem 0x2200 ) 97 )
    // O_NONBLOCK via fcntl F_SETFL → empty read answers -EAGAIN
    ( cpu_wz . m cpu 0 3 )
    ( cpu_wz . m cpu 1 4 )
    ( cpu_wz . m cpu 2 0x800 )
    ( sys_fcntl m )
    ( cpu_wz . m cpu 0 3 )
    ( cpu_wz . m cpu 1 0x2200 )
    ( cpu_wz . m cpu 2 8 )
    ( sys_read m )
    ( check `pipe read eagain` == ( cpu_rz . m cpu 0 ) neg11 )
    // F_GETFL shows O_LARGEFILE|O_NONBLOCK = 0x8800
    ( cpu_wz . m cpu 0 3 )
    ( cpu_wz . m cpu 1 3 )
    ( sys_fcntl m )
    ( check `pipe fcntl getfl` == ( cpu_rz . m cpu 0 ) 0x8800 )
    // dup3(3, 10, 0) → 10, sharing the pipe
    ( cpu_wz . m cpu 0 3 )
    ( cpu_wz . m cpu 1 10 )
    ( cpu_wz . m cpu 2 0 )
    ( sys_dup3 m )
    ( check `pipe dup3 ret` == ( cpu_rz . m cpu 0 ) 10 )
    ( cpu_wz . m cpu 0 4 )
    ( cpu_wz . m cpu 1 0x2100 )
    ( cpu_wz . m cpu 2 1 )
    ( sys_write m )
    ( cpu_wz . m cpu 0 10 )
    ( cpu_wz . m cpu 1 0x2200 )
    ( cpu_wz . m cpu 2 8 )
    ( sys_read m )
    ( check `pipe dup read` == ( cpu_rz . m cpu 0 ) 1 )
    // close(w=4) → read via 3 answers EOF 0 (10 is a read-end dup)
    ( cpu_wz . m cpu 0 4 )
    ( sys_close m )
    ( cpu_wz . m cpu 0 3 )
    ( cpu_wz . m cpu 1 0x2200 )
    ( cpu_wz . m cpu 2 8 )
    ( sys_read m )
    ( check `pipe read eof` == ( cpu_rz . m cpu 0 ) 0 )
    // fresh pipe, close the read end, write → -EPIPE
    ( cpu_wz . m cpu 0 0x2000 )
    ( cpu_wz . m cpu 1 0 )
    ( sys_pipe2 m )
    : i r2 ( mem_r32 . m mem 0x2000 )
    : i w2 ( mem_r32 . m mem 0x2004 )
    ( cpu_wz . m cpu 0 r2 )
    ( sys_close m )
    ( cpu_wz . m cpu 0 w2 )
    ( cpu_wz . m cpu 1 0x2100 )
    ( cpu_wz . m cpu 2 1 )
    ( sys_write m )
    ( check `pipe write epipe` == ( cpu_rz . m cpu 0 ) neg32 )
    // dup3 with oldfd == newfd → -EINVAL
    ( cpu_wz . m cpu 0 3 )
    ( cpu_wz . m cpu 1 3 )
    ( cpu_wz . m cpu 2 0 )
    ( sys_dup3 m )
    ( check `pipe dup3 einval` == ( cpu_rz . m cpu 0 ) - 0 22 )
}

// fork + wait4 — ECHILD with no children, WNOHANG while the
// child runs, park-and-re-execute when blocking, status encoding
// (code & 0xff) << 8, and reaping (a second wait4 → ECHILD)
@ t_fork_wait → v {
    : ~ Machine m ( machine_new 1048576 1000 F )
    : i neg10 - 0 10
    // no children → -ECHILD
    ( cpu_wz . m cpu 0 -1 )
    ( cpu_wz . m cpu 1 0x2500 )
    ( cpu_wz . m cpu 2 0 )
    ( sys_wait4 m )
    ( check `wait4 no children echil` == ( cpu_rz . m cpu 0 ) neg10 )
    // fork a child (SIGCHLD, no CLONE_VM)
    = . . m cpu pc 0x2000
    ( cpu_wz . m cpu 0 17 )
    ( cpu_wz . m cpu 1 0 )
    ( cpu_wz . m cpu 2 0 )
    ( cpu_wz . m cpu 3 0 )
    ( cpu_wz . m cpu 4 0 )
    ( sys_clone m )
    ( check `fork ret pid` == ( cpu_rz . m cpu 0 ) 2 )
    // WNOHANG while the child runs → 0
    ( cpu_wz . m cpu 0 -1 )
    ( cpu_wz . m cpu 1 0x2500 )
    ( cpu_wz . m cpu 2 1 )
    ( sys_wait4 m )
    ( check `wait4 wnohang running` == ( cpu_rz . m cpu 0 ) 0 )
    // blocking wait4 while the child runs → parks, PC rewound to the svc
    = . . m cpu pc 0x3000
    ( cpu_wz . m cpu 0 -1 )
    ( cpu_wz . m cpu 1 0x2500 )
    ( cpu_wz . m cpu 2 0 )
    ( sys_wait4 m )
    ( check `wait4 parks` == . . m cpu tstate 1 )
    ( check `wait4 park pend_op` == . . m cpu pend_op 4 )
    ( check `wait4 park pc rewound` == . . m cpu pc 0x2ffc )
    // the child exits with code 7: record it in the shared table and
    // bump the generation counter (what system_record_exit does)
    ( locked_update [SysState] . m sys \ inout SysState s → v {
        : ~ i k 0
        ~ < k ( vec_len [ProcEntry] . s procs ) {
            ( vec_update [ProcEntry] . s procs k \ inout ProcEntry e → v {
                ? == . e pid 2 {
                    = . e state 1
                    = . e exit_code 7
                } {}
            } )
            = k + k 1
        }
    } )
    ( sys_bump m )
    // resume and re-execute the wait4 → returns the pid, status 7<<8
    = . . m cpu tstate 0
    ( sys_wait4 m )
    ( check `wait4 ret pid` == ( cpu_rz . m cpu 0 ) 2 )
    ( check `wait4 status` == ( mem_r32 . m mem 0x2500 ) 1792 )
    // reaped: a second wait4 → -ECHILD
    ( cpu_wz . m cpu 0 -1 )
    ( cpu_wz . m cpu 1 0x2500 )
    ( cpu_wz . m cpu 2 1 )
    ( sys_wait4 m )
    ( check `wait4 reaped echil` == ( cpu_rz . m cpu 0 ) neg10 )
}

// execve — ENOENT on an unresolvable target (machine
// untouched), ENOEXEC on a non-ELF file, and a positive exec of a
// hand-built static ELF from a temp root: fresh window/pc/stack, the
// CLOEXEC fd closed, the other pipe end preserved, argc/argv on the
// new stack, and the new program runs to its exit code.
@ t_execve → v {
    : ~ Machine m ( machine_new 1048576 1000 F )
    : i neg2 - 0 2
    : i neg8 - 0 8
    // guest memory: path at 0x2000, argv at 0x2100, envp at 0x2200
    ( mem_write_strz . m mem 0x2000 ( string_from `/nope` ) )
    ( mem_write_strz . m mem 0x2010 ( string_from `prog` ) )
    ( mem_w64 . m mem 0x2100 0x2010 )
    ( mem_w64 . m mem 0x2108 0 )
    ( mem_w64 . m mem 0x2200 0 )
    = . . m cpu pc 0x3000
    ( cpu_wz . m cpu 0 0x2000 )
    ( cpu_wz . m cpu 1 0x2100 )
    ( cpu_wz . m cpu 2 0x2200 )
    // no root set → the target cannot resolve → -ENOENT, untouched
    : i before ( mem_r32 . m mem 0x2000 )
    ( sys_execve m )
    ( check `execve enoent` == ( cpu_rz . m cpu 0 ) neg2 )
    ( check `execve enoent pc kept` == . . m cpu pc 0x3000 )
    ( check `execve enoent mem kept` == ( mem_r32 . m mem 0x2000 ) before )
    // a temp root with a non-ELF file → -ENOEXEC, still untouched
    ?? ( fs_tempdir `/tmp` `emutest-execve` ) {
        F e → { ( check `execve tempdir` 0 ) }
        T dir → {
            : String d ( string_clone dir )
            : ( Vec u ) junk ( vec_zeroed [u] 64 )
            ( vec_set [u] junk 0 1 )
            ?? ( write_file_bytes ( nurl_str_cat ( string_data d ) `/bad` ) junk ) {
                F e → { ( check `execve write bad` 0 ) }
                T v → {
                    ( machine_set_root m d ( string_from `/bad` ) )
                    ( mem_write_strz . m mem 0x2000 ( string_from `/bad` ) )
                    ( cpu_wz . m cpu 0 0x2000 )
                    ( cpu_wz . m cpu 1 0x2100 )
                    ( cpu_wz . m cpu 2 0x2200 )
                    ( sys_execve m )
                    ( check `execve enoexec` == ( cpu_rz . m cpu 0 ) neg8 )
                    ( check `execve enoexec pc kept` == . . m cpu pc 0x3000 )
                    // a pipe with CLOEXEC on the write end
                    ( cpu_wz . m cpu 0 0x2300 )
                    ( cpu_wz . m cpu 1 0 )
                    ( sys_pipe2 m )
                    : i rfd ( mem_r32 . m mem 0x2300 )
                    : i wfd ( mem_r32 . m mem 0x2304 )
                    ( cpu_wz . m cpu 0 wfd )
                    ( cpu_wz . m cpu 1 2 )
                    ( cpu_wz . m cpu 2 1 )
                    ( sys_fcntl m )
                    ( check `execve cloexec set` == ( cpu_rz . m cpu 0 ) 0 )
                    // the runnable static ELF: exit(42) at vaddr 0x2000
                    : ( Vec u ) img ( vec_zeroed [u] 300 )
                    ( elf_head img 0x2000 1 )
                    ( put32 img 64 1 )
                    ( put64 img 72 0x100 )
                    ( put64 img 80 0x2000 )
                    ( put64 img 96 12 )
                    ( put64 img 104 12 )
                    ( put32 img 0x100 0xd2800540 )
                    ( put32 img 0x104 0xd2800ba8 )
                    ( put32 img 0x108 0xd4000001 )
                    ?? ( write_file_bytes ( nurl_str_cat ( string_data d ) `/prog` ) img ) {
                        F e → { ( check `execve write prog` 0 ) }
                        T v2 → {
                            ( mem_write_strz . m mem 0x2000 ( string_from `/prog` ) )
                            ( cpu_wz . m cpu 0 0x2000 )
                            ( cpu_wz . m cpu 1 0x2100 )
                            ( cpu_wz . m cpu 2 0x2200 )
                            ( sys_execve m )
                            // success: new image committed
                            ( check `execve prog path` == ( nurl_str_eq ( string_data . m prog ) `/prog` ) 1 )
                            ( check `execve pc` == . . m cpu pc 0x2000 )
                            ( check `execve argc` == ( mem_r64 . m mem . . m cpu sp ) 1 )
                            ( check `execve argv0 null` == ( mem_r64 . m mem + . . m cpu sp 16 ) 0 )
                            ( check `execve envp null` == ( mem_r64 . m mem + . . m cpu sp 24 ) 0 )
                            // CLOEXEC fd closed, the other pipe end kept
                            ?? ( vec_get [GuestFd] . m fds wfd ) {
                                F → { ( check `execve wfd slot` 0 ) }
                                T f → { ( check `execve cloexec closed` == . f kind 0 ) }
                            }
                            ?? ( vec_get [GuestFd] . m fds rfd ) {
                                F → { ( check `execve rfd slot` 0 ) }
                                T f → { ( check `execve pipe end kept` == . f kind 9 ) }
                            }
                            // the new program runs to its exit code
                            ( machine_run m )
                            ( check `execve run stop` == ( nurl_str_eq . m stop `exit` ) 1 )
                            ( check `execve run code` == . m exit_code 42 )
                        }
                    }
                    ( dir_remove_all ( string_data d ) )
                }
            }
        }
    }
}

// ── what the host is asked for ───────────────────────────────────

// 83 is fdatasync in AArch64's table, which has no mkdir: a guest that
// syncs a file must not be taken to name a directory.
@ t_no_mkdir_83 → v {
    : ~ Machine m ( machine_new 1048576 1000 F )
    : i neg9 - 0 9
    ( cpu_wz . m cpu 8 83 )
    ( cpu_wz . m cpu 0 3 )
    ( linux_syscall m )
    ( check `fdatasync is not mkdir` == ( cpu_rz . m cpu 0 ) neg9 )
}

// a root given through a link is the directory it leads to
@ t_linked_root → v {
    ?? ( fs_tempdir `/tmp` `emutest-link` ) {
        F e → { ( check `linked root tempdir` 0 ) }
        T dir → {
            : s real ( nurl_str_cat ( string_data dir ) `/real` )
            : s link ( nurl_str_cat ( string_data dir ) `/link` )
            ?? ( dir_create real ) { T _ → {} F e → { ( check `linked root mkdir` 0 ) } }
            ?? ( fs_symlink real link ) { T _ → {} F e → { ( check `linked root symlink` 0 ) } }
            : ~ Machine m ( machine_new 1048576 1000 F )
            ( machine_set_root m ( string_from link ) ( string_from `/prog` ) )
            ?? ( gf_resolve m ( string_from `/` ) T ) {
                T p → { ( check `linked root resolves` 1 ) }
                F e → { ( check `linked root resolves` 0 ) }
            }
            // the host's own root is a root like any other
            ( machine_set_root m ( string_from `/` ) ( string_from `/prog` ) )
            ?? ( gf_resolve m ( string_from `/tmp` ) T ) {
                T p → { ( check `root / resolves` 1 ) }
                F e → { ( check `root / resolves` 0 ) }
            }
            ( dir_remove_all ( string_data dir ) )
        }
    }
}

// ── main ─────────────────────────────────────────────────────────

// A host that does not take what was written: the directory of the file goes
// away under it. close says so, the content is kept, and it reaches the host
// as soon as that can take it.
@ t_lost_write → v {
    : ~ Machine m ( machine_new 1048576 1000 F )
    ?? ( fs_tempdir `/tmp` `emutest-lost` ) {
        F e → { ( check `lost write tempdir` F ) }
        T dir → {
            : String sub ( string_from ( nurl_str_cat ( string_data dir ) `/d` ) )
            : String file ( string_from ( nurl_str_cat ( string_data dir ) `/d/f` ) )
            : b made ?? ( dir_create ( string_data sub ) ) { T _ → T F e → F }
            : b there ?? ( write_file ( string_data file ) `before` ) { T _ → T F e → F }
            ( check `lost write set up` & made there )
            ( machine_set_tmp m ( string_clone dir ) )
            ( mem_write_strz . m mem 0x2000 ( string_from `/tmp/d/f` ) )
            ( mem_write_strz . m mem 0x2100 ( string_from `AFTER` ) )
            ( cpu_wz . m cpu 0 -100 )
            ( cpu_wz . m cpu 1 0x2000 )
            ( cpu_wz . m cpu 2 2 )
            ( sys_openat m )
            : i fd ( cpu_rz . m cpu 0 )
            ( check `lost write open` >= fd 3 )
            ( cpu_wz . m cpu 1 0x2100 )
            ( cpu_wz . m cpu 2 5 )
            ( sys_write m )
            ( check `lost write write` == ( cpu_rz . m cpu 0 ) 5 )
            : String away ( string_from ( nurl_str_cat ( string_data dir ) `/away` ) )
            : b gone ?? ( fs_rename ( string_data sub ) ( string_data away ) ) { T _ → T F e → F }
            ( check `lost write directory gone` gone )
            ( cpu_wz . m cpu 0 fd )
            ( sys_close m )
            ( check `lost write close is EIO` == ( cpu_rz . m cpu 0 ) - 0 5 )
            ( check `lost write still waits` == ( bodies_sync m ) 1 )
            // another file of that name is not touched
            : b other ?? ( dir_create ( string_data sub ) ) { T _ → T F e → F }
            : b other2 ?? ( write_file ( string_data file ) `somebody's` ) { T _ → T F e → F }
            ( check `lost write not into another file` & & other other2 == ( bodies_sync m ) 1 )
            ?? ( read_file ( string_data file ) ) {
                F e → { ( check `the other file is whole` F ) }
                T text → { ( check `the other file is whole` == ( nurl_str_eq ( string_data text ) `somebody's` ) 1 ) }
            }
            : b o3 ?? ( file_delete ( string_data file ) ) { T _ → T F e → F }
            : b o4 ?? ( dir_remove ( string_data sub ) ) { T _ → T F e → F }
            : b again ?? ( fs_rename ( string_data away ) ( string_data sub ) ) { T _ → T F e → F }
            ( check `lost write goes out later` & again == ( bodies_sync m ) 0 )
            ?? ( read_file ( string_data file ) ) {
                F e → { ( check `lost write content` F ) }
                T text → { ( check `lost write content` == ( nurl_str_eq ( string_data text ) `AFTERe` ) 1 ) }
            }
            ( check `lost write nothing left` == ( bodies_sync m ) 0 )
            : b c1 ?? ( file_delete ( string_data file ) ) { T _ → T F e → F }
            : b c2 ?? ( dir_remove ( string_data sub ) ) { T _ → T F e → F }
            : b c3 ?? ( dir_remove ( string_data dir ) ) { T _ → T F e → F }
        }
    }
}

// open a file for reading and writing, by its name in the guest
@ open_rw inout Machine m s name i flags → i {
    ( mem_write_strz . m mem 0x2000 ( string_from name ) )
    ( cpu_wz . m cpu 0 -100 )
    ( cpu_wz . m cpu 1 0x2000 )
    ( cpu_wz . m cpu 2 | 2 flags )
    ( sys_openat m )
    ^ ( cpu_rz . m cpu 0 )
}

// Two names of one file, and an append the host refuses: that one is not kept
// for later, since the guest was told that it did not happen.
@ t_two_names → v {
    : ~ Machine m ( machine_new 1048576 1000 F )
    ?? ( fs_tempdir `/tmp` `emutest-names` ) {
        F e → { ( check `two names tempdir` F ) }
        T dir → {
            : String a ( string_from ( nurl_str_cat ( string_data dir ) `/a` ) )
            : String z ( string_from ( nurl_str_cat ( string_data dir ) `/z` ) )
            : b made ?? ( write_file ( string_data a ) `one file` ) { T _ → T F e → F }
            : b linked ?? ( fs_link ( string_data a ) ( string_data z ) ) { T _ → T F e → F }
            ( check `two names set up` & made linked )
            ( machine_set_tmp m ( string_clone dir ) )
            : i fa ( open_rw m `/tmp/a` 0 )
            : i fz ( open_rw m `/tmp/z` 0 )
            ( mem_write_strz . m mem 0x2100 ( string_from `ONE` ) )
            ( cpu_wz . m cpu 0 ( file_write_at m fa 0x2100 3 0 ) )
            ( check `two names write` == ( cpu_rz . m cpu 0 ) 3 )
            ( check `two names read` & == ( read_fd_at m fz 0x2200 8 0 ) 8 == ( mem_r32 . m mem 0x2200 ) 0x20454e4f )
            // the first name goes; the content goes on under the other
            ( mem_write_strz . m mem 0x2000 ( string_from `/tmp/a` ) )
            ( cpu_wz . m cpu 0 -100 )
            ( cpu_wz . m cpu 1 0x2000 )
            ( cpu_wz . m cpu 2 0 )
            ( sys_unlinkat m )
            : i more ( file_write_at m fa 0x2100 1 7 )
            : i r1 ( fd_close m fa )
            : i r2 ( fd_close m fz )
            ?? ( read_file ( string_data z ) ) {
                F e → { ( check `two names content` F ) }
                T text → { ( check `two names content` == ( nurl_str_eq ( string_data text ) `ONE filO` ) 1 ) }
            }
            // a name nobody has opened carries on as well
            : b linked2 ?? ( fs_link ( string_data z ) ( string_data a ) ) { T _ → T F e → F }
            : i only ( open_rw m `/tmp/z` 0 )
            ( mem_write_strz . m mem 0x2000 ( string_from `/tmp/z` ) )
            ( cpu_wz . m cpu 0 -100 )
            ( cpu_wz . m cpu 1 0x2000 )
            ( cpu_wz . m cpu 2 0 )
            ( sys_unlinkat m )
            : i w ( file_write_at m only 0x2100 2 3 )
            : i r3 ( fd_close m only )
            ?? ( read_file ( string_data a ) ) {
                F e → { ( check `unopened name content` F ) }
                T text → { ( check `unopened name content` == ( nurl_str_eq ( string_data text ) `ONEONilO` ) 1 ) }
            }
            : b moved ?? ( fs_rename ( string_data a ) ( string_data z ) ) { T _ → T F e → F }
            : i end ( open_rw m `/tmp/z` 1024 )
            : b gone ?? ( file_delete ( string_data z ) ) { T _ → T F e → F }
            : b gone2 ?? ( dir_remove ( string_data dir ) ) { T _ → T F e → F }
            ( check `refused append` == ( file_append_vec m end ( mem_read_vec . m mem 0x2100 3 ) ) - 0 5 )
            : ~ i body 0
            ?? ( vec_get [GuestFd] . m fds end ) { F → {} T f → { = body . f body } }
            ( check `refused append is not kept` == ( body_size m body ) 8 )
        }
    }
}

// The root was put aside and a link to another directory stands in its place,
// as somebody could do who has it mounted a second time to write.
@ t_area_replaced → v {
    : ~ Machine m ( machine_new 1048576 1000 F )
    ?? ( fs_tempdir `/tmp` `emutest-area` ) {
        F e → { ( check `area tempdir` F ) }
        T dir → {
            : String root ( string_from ( nurl_str_cat ( string_data dir ) `/root` ) )
            : String away ( string_from ( nurl_str_cat ( string_data dir ) `/away` ) )
            : String out ( string_from ( nurl_str_cat ( string_data dir ) `/out` ) )
            : String mine ( string_from ( nurl_str_cat ( string_data root ) `/f` ) )
            : String theirs ( string_from ( nurl_str_cat ( string_data out ) `/f` ) )
            : b d1 ?? ( dir_create ( string_data root ) ) { T _ → T F e → F }
            : b d2 ?? ( dir_create ( string_data out ) ) { T _ → T F e → F }
            : b f1 ?? ( write_file ( string_data mine ) `mine` ) { T _ → T F e → F }
            : b f2 ?? ( write_file ( string_data theirs ) `theirs` ) { T _ → T F e → F }
            ( check `area set up` & & d1 d2 & f1 f2 )
            ( machine_set_root m root ( string_from `p` ) )
            ( check `area found` ?? ( gf_resolve m ( string_from `/f` ) T ) { T g → T F e → F } )
            : b r1 ?? ( fs_rename ( string_data root ) ( string_data away ) ) { T _ → T F e → F }
            : b r2 ?? ( fs_symlink ( string_data out ) ( string_data root ) ) { T _ → T F e → F }
            ( check `area replaced` & r1 r2 )
            ( check `another in its place is not entered` ?? ( gf_resolve m ( string_from `/f` ) T ) { T g → F F e → T } )
            : b c1 ?? ( file_delete ( string_data root ) ) { T _ → T F e → F }
            : b c2 ?? ( file_delete ( string_data theirs ) ) { T _ → T F e → F }
            : b c3 ?? ( dir_remove ( string_data out ) ) { T _ → T F e → F }
            : String kept ( string_from ( nurl_str_cat ( string_data away ) `/f` ) )
            : b c4 ?? ( file_delete ( string_data kept ) ) { T _ → T F e → F }
            : b c5 ?? ( dir_remove ( string_data away ) ) { T _ → T F e → F }
            : b c6 ?? ( dir_remove ( string_data dir ) ) { T _ → T F e → F }
        }
    }
    // a name of the root that a writable directory lies over means another one
    : ~ Machine o ( machine_new 65536 10 F )
    = . o root ( string_from `/r` )
    = . o tmp ( string_from `/r/tmp/sub` )
    ( check `shadowed name` == ( string_len ( gf_in_root o ( string_from `/r/tmp/sub/a` ) ) ) 0 )
    = . o tmp ( string_from `/r/var` )
    ( check `name in the root` == ( nurl_str_eq ( string_data ( gf_in_root o ( string_from `/r/var/a` ) ) ) `/var/a` ) 1 )
    // the kernel's own filesystems, where there are such
    ? ( file_exists `/sys/kernel` ) {
        : ~ Machine s ( machine_new 65536 10 F )
        ( machine_set_root s ( string_from `/sys` ) ( string_from `p` ) )
        ( check `/sys as the root shows nothing` ?? ( gf_resolve s ( string_from `/` ) T ) { T g → F F e → T } )
    } {}
}

// Values at the edge of what 64 bits hold.
@ t_edges → v {
    : ~ Mem w ( mem_new 65536 )
    ( check `mem_ok at the end of the numbers` ! ( mem_ok w 0x7FFFFFFFFFFFFFFF 8 ) )
    ( check `mem_ok negative length` ! ( mem_ok w 16 -1 ) )
    ( check `mem_ok whole window` ( mem_ok w 0 65536 ) )
    : ( Vec u ) img ( vec_zeroed [u] 64 )
    ( check `elf_has wraps` ! ( elf_has img 0x7FFFFFFFFFFFFFF0 56 ) )
    : i inf 0x7FF0000000000000
    : i one 0x3FF0000000000000
    ( check `fma 0 * inf + 1 is NaN` == ( fp_muladd one 0 inf 8 ) 0x7FF8000000000000 )
    ( check `fma inf * 0 + 1 is NaN` == ( fp_muladd one inf 0 8 ) 0x7FF8000000000000 )
}

// words that decode, and that the architecture reserves: refused, no panic
@ t_reserved → v {
    : ( Vec i ) bad ( vec_new [i] )
    ( vec_push [i] bad 0x0ec01800 )  // uzp1 .1d
    ( vec_push [i] bad 0x4e100400 )  // dup of 16-byte elements
    ( vec_push [i] bad 0x6e100400 )  // ins of 16-byte elements
    ( vec_push [i] bad 0x5ee03000 )  // sqdmlsl of 64-bit elements
    ~ word bad {
        : ( Vec i ) p ( mkprog )
        ( emit p word )
        : ~ Machine m ( run_prog p 10 )
        ( check `reserved word is unknown` == ( nurl_str_eq . m stop `unknown instruction` ) 1 )
    }
}

// Whatever word it is given, the machine goes on or says why it stopped: 200
// words of every row, with the bits the row leaves open set at random. A panic
// would end this program.
@ t_any_word → v {
    : ~ Machine m ( machine_new 1048576 1000 F )
    : ~ i r 88172645463325252
    : ~ i op 0
    : ~ i run 0
    ~ < op OP_COUNT {
        : i open & ^^ ( a64_op_mask op ) 0xFFFFFFFF 0xFFFFFFFF
        : ~ i k 0
        ~ & < k 200 != op OP_SVC {
            = r ^^ r << r 13
            = r ^^ r & >> r 7 0x1FFFFFFFFFFFFFF
            = r ^^ r << r 17
            : ~ i j 0
            // addresses in the window, at its end and far from it
            ~ < j 31 {
                ( vec_set [i] . . m cpu x j ?? & + r * j 7 3 { 0 → 0x8000 1 → 0xFFFFC 2 → r _ → -8 } )
                = j + j 1
            }
            = . . m cpu sp 0x8000
            = . . m cpu pc 4096
            = . . m cpu tstate 0
            = . m fuel 10
            = . m stop ``
            = . . m mem fault ``
            ( mem_w32 . m mem 4096 | ( a64_op_match op ) & >> r 9 open )
            ( machine_step m )
            = run + run 1
            = k + k 1
        }
        = op + op 1
    }
    ( check `any word` == run * 200 - OP_COUNT 1 )
}

// machine_run by itself: a sleeper wakes, whoever runs it
@ t_sleep_alone → v {
    : ~ Machine m ( machine_new 1048576 1000 F )
    ( mem_w64 . m mem 0x2000 0 )
    ( mem_w64 . m mem 0x2008 2000000 )
    : ( Vec i ) p ( mkprog )
    ( emit p ( a64_encode OP_MOVZ 0 0 0 0 0 0x2000 ) )
    ( emit p ( a64_encode OP_MOVZ 1 0 0 0 0 0 ) )
    ( emit p ( a64_encode OP_MOVZ 8 0 0 0 0 101 ) )
    ( emit p ( a64_encode OP_SVC 0 0 0 0 0 0 ) )
    ( emit p ( a64_encode OP_MOVZ 8 0 0 0 0 93 ) )
    ( emit p ( a64_encode OP_SVC 0 0 0 0 0 0 ) )
    : ~ i k 0
    ~ < k ( vec_len [i] p ) {
        ( mem_w32 . m mem + 0x1000 * k 4 ( vec_at [i] p k ) )
        = k + k 1
    }
    = . . m cpu pc 0x1000
    ( machine_run m )
    ( check `nanosleep under machine_run` & == ( nurl_str_eq . m stop `exit` ) 1 == . m exit_code 0 )
}

@ main → i {
    ( t_exit42 )
    ( t_flags )
    ( t_bitfield )
    ( t_blret )
    ( t_memround )
    ( t_fuel )
    ( t_fault )
    ( t_badop )
    ( t_enosys )
    ( t_write )
    ( t_ebadf )
    ( t_mmap_anon_zero )
    ( t_mmap_file_tail )
    ( t_sock_validate )
    ( t_thread_validate )
    ( t_thread_exit )
    ( t_pipes )
    ( t_fork_wait )
    ( t_execve )
    ( t_lost_write )
    ( t_two_names )
    ( t_area_replaced )
    ( t_edges )
    ( t_reserved )
    ( t_any_word )
    ( t_sleep_alone )
    ( t_no_mkdir_83 )
    ( t_linked_root )
    ( t_div )
    ( t_csinc )
    ( t_cbz )
    ( t_loads )
    ( t_ext )
    ( t_adr )
    ( t_elfbad )
    ( t_elfinterp )
    ( t_elfsegment )
    ( t_elfgood )
    ( t_guest `exit42` )
    ( t_guest `hello` )
    ( t_guest `arith` )
    ( t_guest `memory` )
    ( t_guest `stress` )
    ( t_guest `tdifftest` )
    ( t_guest `movic14` )
    ( t_guest `vshifttest` )
    ( t_guest `misc2test` )
    ( t_guest `littest` )
    ( t_guest `repltest` )
    ( t_guest `shimmtest` )
    ( t_system_uart )
    ( t_system_fin )
    ( t_system_svc )
    ( t_system_fault )
    ( t_usermode_nodevices )
    ( t_system_hello )
    ( t_system_fin7 )
    ( t_system_fault_guest )
    ( nurl_println ( nurl_str_cat4 ( nurl_str_int g_checks ) ` checks, ` ( nurl_str_int g_fail ) ` failures` ) )
    ? == g_fail 0 {
        ( nurl_println `emutest: PASS` )
        ^ 0
    } {
        ( nurl_println `emutest: FAIL` )
        ^ 1
    }
}
