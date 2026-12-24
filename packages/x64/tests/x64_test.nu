// tests/x64_test.nu — writes instructions of every form, over registers and
// operands of every kind, to a file, and beside it what each should read
// as. tests/run.sh disassembles the file and compares.

$ `stdlib/core/string.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/ext/env.nu`
$ `../src/x64.nu`

: Out { ( Vec u ) code String want }

@ r64 i r → s {
    ^ ?? r { 0 → `rax` 1 → `rcx` 2 → `rdx` 3 → `rbx` 4 → `rsp` 5 → `rbp` 6 → `rsi` 7 → `rdi` 8 → `r8` 9 → `r9` 10 → `r10` 11 → `r11` 12 → `r12` 13 → `r13` 14 → `r14` _ → `r15` }
}

@ r32 i r → s {
    ^ ?? r { 0 → `eax` 1 → `ecx` 2 → `edx` 3 → `ebx` 4 → `esp` 5 → `ebp` 6 → `esi` 7 → `edi` 8 → `r8d` 9 → `r9d` 10 → `r10d` 11 → `r11d` 12 → `r12d` 13 → `r13d` 14 → `r14d` _ → `r15d` }
}

@ r8 i r → s {
    ^ ?? r { 0 → `al` 1 → `cl` 2 → `dl` 3 → `bl` 4 → `spl` 5 → `bpl` 6 → `sil` 7 → `dil` 8 → `r8b` 9 → `r9b` 10 → `r10b` 11 → `r11b` 12 → `r12b` 13 → `r13b` 14 → `r14b` _ → `r15b` }
}

@ rw i w i r → s { ^ ? == w 1 ( r64 r ) ( r32 r ) }

@ x i r → s { ^ ( nurl_str_cat `xmm` ( nurl_str_int r ) ) }

@ hexs i n → String {
    : String t ( string_from `0x` )
    : ~ i at 60
    ~ & > at 0 == & >> n at 15 0 { = at - at 4 }
    ~ >= at 0 { : i d & >> n at 15 ( string_push_char t ? < d 10 + 48 d + 87 d ) = at - at 4 }
    ^ t
}

// a memory operand as LLVM's Intel syntax writes it
@ mem i base i idx i sc i disp → String {
    : String t ( string_from `[` )
    ? & < base 0 < idx 0 {
        ? < disp 0 { ( string_push_str t `-` ) } {}
        ( string_append t ( hexs ? < disp 0 - 0 disp disp ) )
        ( string_push_str t `]` )
        ^ t
    } {}
    ? >= base 0 { ( string_push_str t ( r64 base ) ) } {}
    ? >= idx 0 {
        ? >= base 0 { ( string_push_str t ` + ` ) } {}
        ? > sc 0 { ( string_push_int t << 1 sc ) ( string_push_str t `*` ) } {}
        ( string_push_str t ( r64 idx ) )
    } {}
    ? > disp 0 { ( string_push_str t ` + ` ) ( string_append t ( hexs disp ) ) } {}
    ? < disp 0 { ( string_push_str t ` - ` ) ( string_append t ( hexs - 0 disp ) ) } {}
    ( string_push_str t `]` )
    ^ t
}

@ say Out o s a s c s d s e → v {
    ( string_push_str . o want a ) ( string_push_str . o want c ) ( string_push_str . o want d ) ( string_push_str . o want e )
    ( string_push_str . o want `\n` )
}

@ want_nops Out o i n → v {
    ? > n 9 { ( want_nops o 9 ) ( want_nops o - n 9 ) ^ v } {}
    ( say o ?? n { 1 → `nop` 2 → `nop` 3 → `nop dword ptr [rax]` 4 → `nop dword ptr [rax]` 7 → `nop dword ptr [rax]` 6 → `nop word ptr [rax + rax]` 9 → `nop word ptr [rax + rax]` _ → `nop dword ptr [rax + rax]` } `` `` `` )
}

@ main → i {
    : ( Vec String ) argv ( env_args_list )
    ? < ( vec_len [String] argv ) 3 { ^ 2 } {}
    : Out o @ Out { ( vec_new [u] ) ( string_new ) }
    : ( Vec u ) c . o code
    : [i regs [i | 0 1 2 3 4 5 6 7 8 11 12 13 15]
    : [i disps [i | 0 8 -128 127 128 -4096 1048576]
    : [s alu [s | `add` `or` `adc` `sbb` `and` `sub` `xor` `cmp`]
    : ~ i n 0
    ~ a regs {
        ~ d regs {
            : i w & n 1
            : i op & n 7
            : s an . alu op
            ( x64_alu_rr c w op a d ) ( say o an ` ` ( rw w a ) ( nurl_str_cat `, ` ( rw w d ) ) )
            ( x64_rr c 0 w 0 137 d a 0 ) ( say o `mov ` ( rw w a ) `, ` ( rw w d ) )
            ( x64_imul_rr c w a d ) ( say o `imul ` ( rw w a ) `, ` ( rw w d ) )
            ( x64_movsxd c a d ) ( say o `movsxd ` ( r64 a ) `, ` ( r32 d ) )
            ( x64_test_rr c w a d ) ( say o `test ` ( rw w a ) `, ` ( rw w d ) )
            ( x64_shx c w SH_SHL a d 9 ) ( say o `shlx ` ( rw w a ) ( nurl_str_cat3 `, ` ( rw w d ) `, ` ) ( rw w 9 ) )
            ( x64_shx c w SH_SHR a 9 d ) ( say o `shrx ` ( rw w a ) ( nurl_str_cat3 `, ` ( rw w 9 ) `, ` ) ( rw w d ) )
            ( x64_shx c w SH_SAR 9 a d ) ( say o `sarx ` ( rw w 9 ) ( nurl_str_cat3 `, ` ( rw w a ) `, ` ) ( rw w d ) )
            ( x64_rorx c w a d 13 ) ( say o `rorx ` ( rw w a ) ( nurl_str_cat3 `, ` ( rw w d ) `, 0xd` ) `` )
            ( x64_mulx c w a 9 d ) ( say o `mulx ` ( rw w a ) ( nurl_str_cat3 `, ` ( rw w 9 ) `, ` ) ( rw w d ) )
            ( x64_cmov_rr c w CC_G a d ) ( say o `cmovg ` ( rw w a ) `, ` ( rw w d ) )
            ( x64_movzx8 c a d ) ( say o `movzx ` ( r32 a ) `, ` ( r8 d ) )
            ( x64_imul_rri c w a d 100 ) ( say o `imul ` ( rw w a ) ( nurl_str_cat3 `, ` ( rw w d ) `, 0x64` ) `` )
            ( x64_imul_rri c w a d 1000 ) ( say o `imul ` ( rw w a ) ( nurl_str_cat3 `, ` ( rw w d ) `, 0x3e8` ) `` )
            ( x64_vop c 0 FOP_OR a d 14 ) ( say o `vorps ` ( x a ) ( nurl_str_cat3 `, ` ( x d ) `, ` ) ( x 14 ) )
            ( x64_vop c 3 FOP_SQRT a d 14 ) ( say o `vsqrtsd ` ( x a ) ( nurl_str_cat3 `, ` ( x d ) `, ` ) ( x 14 ) )
            ( x64_rr c 102 0 1 FOP_UCOMI a d 0 ) ( say o `ucomisd ` ( x a ) `, ` ( x d ) )
            ( x64_rr c 0 0 1 FOP_COMI a d 0 ) ( say o `comiss ` ( x a ) `, ` ( x d ) )
            ( x64_vop c 3 88 a d 14 ) ( say o `vaddsd ` ( x a ) ( nurl_str_cat3 `, ` ( x d ) `, ` ) ( x 14 ) )
            ( x64_vop c 2 89 a 14 d ) ( say o `vmulss ` ( x a ) ( nurl_str_cat3 `, ` ( x 14 ) `, ` ) ( x d ) )
            ( x64_fma231 c w 185 a d 9 ) ( say o ? == w 1 `vfmadd231sd ` `vfmadd231ss ` ( x a ) ( nurl_str_cat3 `, ` ( x d ) `, ` ) ( x 9 ) )
            ( x64_movq_xg c a d ) ( say o `movq ` ( x a ) `, ` ( r64 d ) )
            ( x64_movq_gx c d a ) ( say o `movq ` ( r64 d ) `, ` ( x a ) )
            : i di % n 7
            : i dp . disps di
            ( x64_ld c w d a dp ) ( say o `mov ` ( rw w d ) `, ` ( nurl_str_cat ? == w 1 `qword ptr ` `dword ptr ` ( string_data ( mem a -1 0 dp ) ) ) )
            : String place ( string_from ? == w 1 `qword ptr ` `dword ptr ` )
            ( string_append place ( mem a -1 0 dp ) )
            : s at ( string_data place )
            ( x64_alu_rm c w op d a dp ) ( say o an ` ` ( rw w d ) ( nurl_str_cat `, ` at ) )
            ( x64_alu_mr c w op a dp d ) ( say o an ` ` at ( nurl_str_cat `, ` ( rw w d ) ) )
            ( x64_alu_mi c w op a dp 5 ) ( say o an ` ` at `, 0x5` )
            ( x64_alu_mi c w op a dp 4096 ) ( say o an ` ` at `, 0x1000` )
            ( x64_imul_rm c w d a dp ) ( say o `imul ` ( rw w d ) `, ` at )
            ( x64_ldsd c d a dp ) ( say o `movsd ` ( x d ) `, qword ptr ` ( string_data ( mem a -1 0 dp ) ) )
            ( x64_stsd c a dp d ) ( say o `movsd qword ptr ` ( string_data ( mem a -1 0 dp ) ) `, ` ( x d ) )
            ( x64_st c w a dp d ) ( say o `mov ` ( nurl_str_cat ? == w 1 `qword ptr ` `dword ptr ` ( string_data ( mem a -1 0 dp ) ) ) `, ` ( rw w d ) )
            ? != d 4 {
                : i sc & n 3
                ( x64_lea c 1 9 a d sc dp ) ( say o `lea r9, ` ( string_data ( mem a d sc dp ) ) `` `` )
                ( x64_vop_m c 3 16 9 0 a d sc dp )
                // vmovsd from memory has no first source: vvvv must say so
                ( say o `vmovsd xmm9, qword ptr ` ( string_data ( mem a d sc dp ) ) `` `` )
            } {}
            = n + n 1
        }
        // an index without a base
        ? != a 4 {
            ~ dp disps {
                ( x64_lea c 1 9 -1 a 3 dp ) ( say o `lea r9, ` ( string_data ( mem -1 a 3 dp ) ) `` `` )
            }
        } {}
        ( x64_setcc c CC_B a ) ( say o `setb ` ( r8 a ) `` `` )
        ( x64_test_ri c a 7 ) ( say o `test ` ( r32 a ) `, 0x7` `` )
        ( x64_grp3 c 0 3 a ) ( say o `neg ` ( r32 a ) `` `` )
        ( x64_grp3 c 1 6 a ) ( say o `div ` ( r64 a ) `` `` )
        ( x64_push c a ) ( say o `push ` ( r64 a ) `` `` )
        ( x64_pop c a ) ( say o `pop ` ( r64 a ) `` `` )
        ( x64_grp3 c 1 4 a ) ( say o `mul ` ( r64 a ) `` `` )
        ( x64_alu_ri c 1 ALU_ADD a 127 ) ( say o `add ` ( r64 a ) `, 0x7f` `` )
        ( x64_alu_ri c 0 ALU_CMP a 128 ) ( say o `cmp ` ( r32 a ) `, 0x80` `` )
        ( x64_shift_ri c 1 SH_SAR a 63 ) ( say o `sar ` ( r64 a ) `, 0x3f` `` )
        ( x64_mov_ri c a 0 0 ) ( say o `xor ` ( r32 a ) `, ` ( r32 a ) )
        ( x64_mov_ri c a 4294967295 0 ) ( say o `mov ` ( r32 a ) `, 0xffffffff` `` )
        ( x64_mov_ri c a -2 0 ) ( say o `mov ` ( r64 a ) `, -0x2` `` )
        ( x64_mov_ri c a 81985529216486895 0 ) ( say o `movabs ` ( r64 a ) `, 0x123456789abcdef` `` )
        ( x64_jmp_r c a ) ( say o `jmp ` ( r64 a ) `` `` )
    }
    // neither: the constant is the address
    ~ dp disps {
        ( x64_ld c 1 13 -1 dp ) ( say o `mov r13, qword ptr ` ( string_data ( mem -1 -1 0 dp ) ) `` `` )
        ( x64_st c 0 -1 dp 7 ) ( say o `mov dword ptr ` ( string_data ( mem -1 -1 0 dp ) ) `, edi` `` )
    }
    ( x64_ret c ) ( say o `ret` `` `` `` )
    // a jump after each, which reads right only where the length does
    : ~ i n 1
    ~ < n 30 {
        ( x64_nops c n )
        ( want_nops o n )
        ( x64_ret c ) ( say o `ret` `` `` `` )
        = n + n 1
    }
    ?? ( write_file_bytes ( string_data ( vec_at [String] argv 1 ) ) c ) { T _ → {} F e → { ^ 1 } }
    ?? ( write_file ( string_data ( vec_at [String] argv 2 ) ) ( string_data . o want ) ) { T _ → {} F e → { ^ 1 } }
    ^ 0
}
