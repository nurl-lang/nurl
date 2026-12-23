// src/disasm.nu — an instruction as text, from the table's operand column.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `decode.nu`

@ reg_name i r → s {
    ^ ?? & r 31 {
        0 → `zero` 1 → `ra` 2 → `sp` 3 → `gp` 4 → `tp` 5 → `t0` 6 → `t1` 7 → `t2` 8 → `s0` 9 → `s1`
        10 → `a0` 11 → `a1` 12 → `a2` 13 → `a3` 14 → `a4` 15 → `a5` 16 → `a6` 17 → `a7`
        18 → `s2` 19 → `s3` 20 → `s4` 21 → `s5` 22 → `s6` 23 → `s7` 24 → `s8` 25 → `s9` 26 → `s10` 27 → `s11`
        28 → `t3` 29 → `t4` 30 → `t5` _ → `t6`
    }
}

@ push_hex String o i x → v {
    ( string_push_str o `0x` )
    : ~ i at 60
    ~ & > at 0 == & >> x at 15 0 { = at - at 4 }
    ~ >= at 0 {
        : i d & >> x at 15
        ( string_push_char o ? < d 10 + 48 d + 87 d )
        = at - at 4
    }
}

// The instruction at pc whose bytes are the low 16 or 32 bits of `raw`.
@ disasm i raw i pc → String {
    : String o ( string_new )
    : Ins n ( decode raw )
    : i op ( ins_op n )
    ? == op 0 { ( string_push_str o `illegal ` ) ( push_hex o ? == ( ins_len n ) 2 & raw 65535 & raw 4294967295 ) ^ o } {}
    ( string_push_str o ( isa_name op ) )
    : String spec ( string_from ( isa_operands op ) )
    : ( Vec String ) parts ( string_split spec `,` )
    : i rd ? == ( ins_rd n ) 32 0 ( ins_rd n )
    : ~ b first T
    ~ t parts {
        : s w ( string_data t )
        ? == ( string_len t ) 0 { continue } {}
        ( string_push_str o ? first ` ` `, ` )
        = first F
        ? != 0 ( nurl_str_eq w `rd` ) { ( string_push_str o ( reg_name rd ) ) continue } {}
        ? != 0 ( nurl_str_eq w `rs1` ) { ( string_push_str o ( reg_name ( ins_rs1 n ) ) ) continue } {}
        ? != 0 ( nurl_str_eq w `rs2` ) { ( string_push_str o ( reg_name ( ins_rs2 n ) ) ) continue } {}
        ? != 0 ( nurl_str_eq w `imm` ) { ( string_push_int o . n imm ) continue } {}
        ? != 0 ( nurl_str_eq w `hi` ) { ( push_hex o & >> . n imm 12 1048575 ) continue } {}
        ? != 0 ( nurl_str_eq w `target` ) { ( push_hex o + pc . n imm ) continue } {}
        ? != 0 ( nurl_str_eq w `mem` ) {
            ( string_push_int o . n imm )
            ( string_push_str o `(` ) ( string_push_str o ( reg_name ( ins_rs1 n ) ) ) ( string_push_str o `)` )
            continue
        } {}
        ( string_push_str o w )
    }
    ^ o
}
