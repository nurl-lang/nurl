// src/decode.nu — an instruction word taken apart.
//
// The form both engines read, two words:
//
//   w    bits 0–15 the operation (the interpreter's records hold its
//        dispatch code there), 16–23 rd, 24–31 rs1, 32–39 rs2, 40–44 rs3,
//        45–47 rm, 48–55 the instruction's length in bytes
//   imm  the immediate
//
// A destination x0 becomes register 32, the hart block's sink.

$ `layout.nu`
$ `gen/imm.nu`
$ `gen/ops.nu`
$ `gen/decode.nu`

: Ins { i w i imm }

@ ins_op Ins n → i { ^ & . n w 65535 }

@ ins_rd Ins n → i { ^ & >> . n w 16 255 }

@ ins_rs1 Ins n → i { ^ & >> . n w 24 31 }

@ ins_rs2 Ins n → i { ^ & >> . n w 32 31 }

@ ins_rs3 Ins n → i { ^ & >> . n w 40 31 }

@ ins_rm Ins n → i { ^ & >> . n w 45 7 }

@ ins_len Ins n → i { ^ & >> . n w 48 255 }

// Decode the instruction whose first halfword is the low half of `raw`;
// the upper half counts only when the first says the instruction is 32
// bits long. The operation is 0 when nothing is encoded there.
@ decode i raw → Ins {
    : b wide == & raw 3 3
    : i len ? wide 4 2
    : i w ? wide & raw 4294967295 ( isa_expand & raw 65535 )
    : i op ? | wide != w 0 ( isa_decode w ) 0
    ? == op 0 { ^ @ Ins { << len 48 0 } } {}
    : i rd0 & >> w 7 31
    : i rd ? & == rd0 0 != 0 & ( isa_attr op ) AT_RD H_SINK rd0
    : i f | | << rd 16 << & >> w 15 31 24 << & >> w 20 31 32
    : i g | | << & >> w 27 31 40 << & >> w 12 7 45 << len 48
    ^ @ Ins { | | op f g ( isa_imm ( isa_immfmt op ) w ) }
}
