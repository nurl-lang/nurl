// src/encode.nu — putting an instruction together from its parts.

$ `gen/imm.nu`
$ `gen/ops.nu`

// The instruction word of operation `op`. Fields the operation does not
// have are left out, and an immediate it cannot hold is cut to fit.
@ encode i op i rd i rs1 i rs2 i imm → i {
    : i free & ~ ( isa_mask op ) 4294967295
    : i f | | << & rd 31 7 << & rs1 31 15 << & rs2 31 20
    : i fmt ( isa_immfmt op )
    : i holes ( isa_imm_put fmt -1 )
    ^ | | ( isa_match op ) & f & free ~ holes ( isa_imm_put fmt imm )
}

// The same for an operation with a third source and a rounding mode.
@ encode_fp i op i rd i rs1 i rs2 i rs3 i rm → i {
    : i free & ~ ( isa_mask op ) 4294967295
    ^ | ( encode op rd rs1 rs2 0 ) & free | << & rs3 31 27 << & rm 7 12
}
