// Copyright (c) 2026 The NURL Project Developers
// SPDX-License-Identifier: MIT OR Apache-2.0
//
// validate.nu — is a function body well typed? The specification's
// validation algorithm (core spec, appendix "Validation Algorithm"): one
// pass over the body with a stack of operand types and a stack of control
// frames.
//
// A body is checked the first time it is about to run, in front of the
// predecoder (interp.nu, __pfunc_for): code nobody calls costs nothing, and
// what the predecoder and the JIT are given is always well typed — an
// address is an i32, a call has the arguments its callee reads, a branch
// leaves what its target expects, every index names something. What does not
// type-check traps, with the byte offset of the instruction.
//
// Value types are the binary format's bytes: 127 i32, 126 i64, 125 f32,
// 124 f64, 123 v128, 112 funcref, 111 externref; 0 is the unknown type that
// code behind an unconditional branch pops.

$ `stdlib/core/vec.nu`
$ `module.nu`

: Vd {
    ( Vec i ) st  // operand types
    ( Vec i ) fk  // control frames: opcode (2 block, 3 loop, 4 if, 5 else; 0 the body) …
    ( Vec i ) fb  // … block type …
    ( Vec i ) fh  // … operand height below its parameters …
    ( Vec i ) fu  // … and 1 once the rest of it cannot be reached
    ( Vec i ) lt  // the locals' types, parameters first
    i sig  // type index of the function: the body's block type
    s bad  // what is wrong, `` while nothing is
}

@ vd_i32 → i { ^ 127 }

@ vd_i64 → i { ^ 126 }

@ vd_f32 → i { ^ 125 }

@ vd_f64 → i { ^ 124 }

@ vd_v128 → i { ^ 123 }

@ __vd_isref i t → b { ^ | == t 112 == t 111 }

@ __vd_isval i t → b { ^ | & >= t 123 <= t 127 ( __vd_isref t ) }

@ __vd_fail inout Vd d s what → v { ? == 0 ( nurl_str_len . d bad ) { = . d bad what } {} }

@ __vd_ok inout Vd d → b { ^ == 0 ( nurl_str_len . d bad ) }

@ __vd_push inout Vd d i t → v { ( vec_push [i] . d st t ) }

@ __vd_top inout Vd d → i { ^ - ( vec_len [i] . d fk ) 1 }

// the type on top, 0 when code that cannot run pops what is not there
@ __vd_popany inout Vd d → i {
    : i f ( __vd_top d )
    ? < f 0 { ( __vd_fail d `type mismatch` ) ^ 0 } {}
    ? <= ( vec_len [i] . d st ) ( vec_at [i] . d fh f ) {
        ? == 0 ( vec_at [i] . d fu f ) { ( __vd_fail d `type mismatch` ) } {}
        ^ 0
    } {}
    ^ ?? ( vec_pop [i] . d st ) { T t → t F → 0 }
}

@ __vd_pop inout Vd d i t → v {
    : i a ( __vd_popany d )
    ? & & != a t != a 0 != t 0 { ( __vd_fail d `type mismatch` ) } {}
}

// one operand of type a, a result of type r
@ __vd_un inout Vd d i a i r → v { ( __vd_pop d a ) ( __vd_push d r ) }

@ __vd_bin inout Vd d i a i r → v { ( __vd_pop d a ) ( __vd_pop d a ) ( __vd_push d r ) }

// ── block types ─────────────────────────────────────────────────
// A block type is s33: -64 none, another negative number one value type,
// else a type index. `res` 0: its parameters, 1: its results. Pushed to
// `out` first to last.
@ __vd_btypes inout Vd d ModuleImpl m i bt i res ( Vec i ) out → v {
    ? == bt -64 { ^ v } {}
    ? < bt 0 {
        : i t & bt 127
        ? | < bt -64 ! ( __vd_isval t ) { ( __vd_fail d `malformed block type` ) ^ v } {}
        ? == res 1 { ( vec_push [i] out t ) } {}
        ^ v
    } {}
    ? >= bt ( vec_len [( Box FuncType )] . m types ) { ( __vd_fail d `unknown type` ) ^ v } {}
    : FuncType ft ( box_get [FuncType] ( vec_at [( Box FuncType )] . m types bt ) )
    ( vec_extend [i] out ? == res 1 . ft results . ft params )
}

@ __vd_pops inout Vd d ( Vec i ) ts → v {
    : ~ i k ( vec_len [i] ts )
    ~ > k 0 { = k - k 1 ( __vd_pop d ( vec_at [i] ts k ) ) }
}

@ __vd_pushes inout Vd d ( Vec i ) ts → v { ( vec_extend [i] . d st ts ) }

@ __vd_enter inout Vd d ModuleImpl m i op i bt → v {
    ( vec_push [i] . d fk op ) ( vec_push [i] . d fb bt )
    ( vec_push [i] . d fh ( vec_len [i] . d st ) ) ( vec_push [i] . d fu 0 )
    : ( Vec i ) ps ( vec_new [i] )
    ( __vd_btypes d m bt 0 ps )
    ( __vd_pushes d ps )
}

// Leaves the innermost frame: its results are on the stack, and nothing
// else. Returns its block type.
@ __vd_leave inout Vd d ModuleImpl m → i {
    : i f ( __vd_top d )
    ? < f 0 { ( __vd_fail d `unexpected end` ) ^ -64 } {}
    : i bt ( vec_at [i] . d fb f )
    : ( Vec i ) rs ( vec_new [i] )
    ( __vd_btypes d m bt 1 rs )
    ( __vd_pops d rs )
    ? != ( vec_len [i] . d st ) ( vec_at [i] . d fh f ) { ( __vd_fail d `type mismatch` ) } {}
    ( vec_pop [i] . d fk ) ( vec_pop [i] . d fb ) ( vec_pop [i] . d fh ) ( vec_pop [i] . d fu )
    ^ bt
}

// what a branch to the frame `depth` levels out carries: a loop's
// parameters, any other frame's results
@ __vd_label inout Vd d ModuleImpl m i depth → ( Vec i ) {
    : ( Vec i ) ts ( vec_new [i] )
    : i f - ( __vd_top d ) depth
    ? | < depth 0 < f 0 { ( __vd_fail d `unknown label` ) } {
        ( __vd_btypes d m ( vec_at [i] . d fb f ) ? == 3 ( vec_at [i] . d fk f ) 0 1 ts )
    }
    ^ ts
}

@ __vd_unreachable inout Vd d → v {
    : i f ( __vd_top d )
    ? < f 0 { ^ v } {}
    : i h ( vec_at [i] . d fh f )
    ~ > ( vec_len [i] . d st ) h { ( vec_pop [i] . d st ) }
    ( vec_put [i] . d fu f 1 )
}

// ── instructions ────────────────────────────────────────────────
// a load or store's alignment and offset; `nat` is the log2 of its width,
// `exact`: an atomic access has that alignment, no smaller one
@ __vd_memarg inout Vd d ModuleImpl m inout Wc c i nat b exact → v {
    : i al ( wc_u32 c )
    ( wc_u32 c )
    ? == 0 . m has_mem { ( __vd_fail d `unknown memory` ) } {}
    ? | > al nat & exact != al nat { ( __vd_fail d `alignment must not be larger than natural` ) } {}
}

// a memory's index: the one there is, in one byte
@ __vd_mem inout Vd d ModuleImpl m inout Wc c → v { ? | != 0 ( wc_u8 c ) == 0 . m has_mem { ( __vd_fail d `unknown memory` ) } {} }

@ __vd_table inout Vd d ModuleImpl m i ix → v { ? | == 0 . m has_table != ix 0 { ( __vd_fail d `unknown table` ) } {} }

@ __vd_i32s inout Vd d i n → v { : ~ i k 0 ~ < k n { ( __vd_pop d 127 ) = k + k 1 } }

@ __vd_call inout Vd d ModuleImpl m i ti → v {
    ? | < ti 0 >= ti ( vec_len [( Box FuncType )] . m types ) { ( __vd_fail d `unknown type` ) ^ v } {}
    : FuncType ft ( box_get [FuncType] ( vec_at [( Box FuncType )] . m types ti ) )
    ( __vd_pops d . ft params )
    ( __vd_pushes d . ft results )
}

// the type index of a function, -1 for no such function
@ __vd_functype ModuleImpl m i fx → i {
    ? < fx 0 { ^ -1 } {}
    ? < fx . m num_import_funcs { ^ . ( box_get [WImport] ( vec_at [( Box WImport )] . m imports fx ) ) typeidx } {}
    : i d - fx . m num_import_funcs
    ^ ? < d ( vec_len [i] . m functypes ) ( vec_at [i] . m functypes d ) -1
}

// Does the module name function `fx` outside of function bodies: in an
// export, an element segment, or a global's first value?
@ __vd_declared ModuleImpl m i fx → b {
    : ~ i k 0
    ~ < k ( vec_len [( Box WExport )] . m exports ) {
        : WExport e ( box_get [WExport] ( vec_at [( Box WExport )] . m exports k ) )
        ? & == . e kind 0 == . e index fx { ^ T } {}
        = k + k 1
    }
    = k 0
    ~ < k ( vec_len [i] . m global_type ) {
        ? & == 112 ( vec_at [i] . m global_type k ) == fx ( vec_at [i] . m global_init k ) { ^ T } {}
        = k + k 1
    }
    = k 0
    ~ < k ( vec_len [( Box ElemSeg )] . m elems ) {
        : ElemSeg g ( box_get [ElemSeg] ( vec_at [( Box ElemSeg )] . m elems k ) )
        : ~ i j 0
        ~ < j ( vec_len [i] . g funcs ) { ? == fx ( vec_at [i] . g funcs j ) { ^ T } {} = j + j 1 }
        = k + k 1
    }
    ^ F
}

// The numeric instructions, 0x45 … 0xc4: operand type, result type, and
// whether there are two operands. F: no such opcode.
@ __vd_numeric inout Vd d i op → b {
    ? | < op 69 > op 196 { ^ F } {}
    ? == op 69 { ( __vd_un d 127 127 ) ^ T } {}  // i32.eqz
    ? <= op 79 { ( __vd_bin d 127 127 ) ^ T } {}  // i32 compares
    ? == op 80 { ( __vd_un d 126 127 ) ^ T } {}  // i64.eqz
    ? <= op 90 { ( __vd_bin d 126 127 ) ^ T } {}
    ? <= op 96 { ( __vd_bin d 125 127 ) ^ T } {}  // f32 compares
    ? <= op 102 { ( __vd_bin d 124 127 ) ^ T } {}
    ? <= op 105 { ( __vd_un d 127 127 ) ^ T } {}  // clz ctz popcnt
    ? <= op 120 { ( __vd_bin d 127 127 ) ^ T } {}
    ? <= op 123 { ( __vd_un d 126 126 ) ^ T } {}
    ? <= op 138 { ( __vd_bin d 126 126 ) ^ T } {}
    ? <= op 145 { ( __vd_un d 125 125 ) ^ T } {}  // abs … sqrt
    ? <= op 152 { ( __vd_bin d 125 125 ) ^ T } {}
    ? <= op 159 { ( __vd_un d 124 124 ) ^ T } {}
    ? <= op 166 { ( __vd_bin d 124 124 ) ^ T } {}
    ? == op 167 { ( __vd_un d 126 127 ) ^ T } {}  // i32.wrap_i64
    ? <= op 169 { ( __vd_un d 125 127 ) ^ T } {}  // i32.trunc_f32
    ? <= op 171 { ( __vd_un d 124 127 ) ^ T } {}
    ? <= op 173 { ( __vd_un d 127 126 ) ^ T } {}  // i64.extend_i32
    ? <= op 175 { ( __vd_un d 125 126 ) ^ T } {}
    ? <= op 177 { ( __vd_un d 124 126 ) ^ T } {}
    ? <= op 179 { ( __vd_un d 127 125 ) ^ T } {}  // f32.convert_i32
    ? <= op 181 { ( __vd_un d 126 125 ) ^ T } {}
    ? == op 182 { ( __vd_un d 124 125 ) ^ T } {}  // f32.demote_f64
    ? <= op 184 { ( __vd_un d 127 124 ) ^ T } {}
    ? <= op 186 { ( __vd_un d 126 124 ) ^ T } {}
    ? == op 187 { ( __vd_un d 125 124 ) ^ T } {}  // f64.promote_f32
    ? == op 188 { ( __vd_un d 125 127 ) ^ T } {}  // the reinterpretations
    ? == op 189 { ( __vd_un d 124 126 ) ^ T } {}
    ? == op 190 { ( __vd_un d 127 125 ) ^ T } {}
    ? == op 191 { ( __vd_un d 126 124 ) ^ T } {}
    ? <= op 193 { ( __vd_un d 127 127 ) ^ T } {}  // i32.extend8_s, 16
    ( __vd_un d 126 126 )
    ^ T
}

// a plain load's (40 … 53) or store's (54 … 62) value type
@ __vd_ldty i op → i {
    ? | == op 40 | & >= op 44 <= op 47 | == op 54 | == op 58 == op 59 { ^ 127 } {}
    ? | == op 42 == op 56 { ^ 125 } {}
    ? | == op 43 == op 57 { ^ 124 } {}
    ^ 126
}

// … and the log2 of its width
@ __vd_ldnat i op → i {
    ? | == op 41 | == op 43 | == op 55 == op 57 { ^ 3 } {}
    ? | | == op 40 == op 42 | | == op 52 == op 53 | == op 54 | == op 56 == op 62 { ^ 2 } {}
    ? | | == op 46 == op 47 | | == op 50 == op 51 | == op 59 == op 61 { ^ 1 } {}
    ^ 0
}

// the 0xfc page: saturating truncations, bulk memory, tables
@ __vd_fc inout Vd d ModuleImpl m inout Wc c → v {
    : i sub ( wc_u32 c )
    ? <= sub 7 {
        ? < sub 0 { ( __vd_fail d `illegal opcode` ) ^ v } {}
        ( __vd_un d ? == 0 & sub 2 125 124 ? < sub 4 127 126 )
        ^ v
    } {}
    ? == sub 8 {
        : i dx ( wc_u32 c )
        ( __vd_mem d m c )
        ? < . m ndata 0 { ( __vd_fail d `data count section required` ) } {}
        ? | < dx 0 >= dx ( vec_len [( Box DataSeg )] . m datas ) { ( __vd_fail d `unknown data segment` ) } {}
        ( __vd_i32s d 3 ) ^ v
    } {}
    ? == sub 9 {
        : i dx ( wc_u32 c )
        ? < . m ndata 0 { ( __vd_fail d `data count section required` ) } {}
        ? | < dx 0 >= dx ( vec_len [( Box DataSeg )] . m datas ) { ( __vd_fail d `unknown data segment` ) } {}
        ^ v
    } {}
    ? == sub 10 { ( __vd_mem d m c ) ( __vd_mem d m c ) ( __vd_i32s d 3 ) ^ v } {}
    ? == sub 11 { ( __vd_mem d m c ) ( __vd_i32s d 3 ) ^ v } {}
    ? | == sub 12 == sub 13 {
        : i ex ( wc_u32 c )
        ? | < ex 0 >= ex ( vec_len [( Box ElemSeg )] . m elems ) { ( __vd_fail d `unknown elem segment` ) ^ v } {}
        ? == sub 13 { ^ v } {}
        ( __vd_table d m ( wc_u32 c ) )
        ? != . m table_type . ( box_get [ElemSeg] ( vec_at [( Box ElemSeg )] . m elems ex ) ) rtype { ( __vd_fail d `type mismatch` ) } {}
        ( __vd_i32s d 3 ) ^ v
    } {}
    ? == sub 14 { ( __vd_table d m ( wc_u32 c ) ) ( __vd_table d m ( wc_u32 c ) ) ( __vd_i32s d 3 ) ^ v } {}
    ? | == sub 15 | == sub 16 == sub 17 {
        ( __vd_table d m ( wc_u32 c ) )
        ? == sub 15 { ( __vd_pop d 127 ) ( __vd_un d . m table_type 127 ) ^ v } {}  // table.grow
        ? == sub 16 { ( __vd_push d 127 ) ^ v } {}  // table.size
        ( __vd_pop d 127 ) ( __vd_pop d . m table_type ) ( __vd_pop d 127 )  // table.fill
        ^ v
    } {}
    ( __vd_fail d `illegal opcode` )
}

// the 0xfe page: threads
@ __vd_fe inout Vd d ModuleImpl m inout Wc c → v {
    : i sub ( wc_u32 c )
    ? == sub 3 { ? != 0 ( wc_u8 c ) { ( __vd_fail d `zero byte expected` ) } {} ^ v } {}
    ? <= sub 2 {
        ? < sub 0 { ( __vd_fail d `illegal opcode` ) ^ v } {}
        ( __vd_memarg d m c ? == sub 2 3 2 T )
        ? == sub 0 { ( __vd_pop d 127 ) } { ( __vd_pop d 126 ) ( __vd_pop d ? == sub 1 127 126 ) }
        ( __vd_un d 127 127 ) ^ v
    } {}
    ? | < sub 16 > sub 78 { ( __vd_fail d `illegal opcode` ) ^ v } {}
    // seven widths a group: i32, i64, i32.8, i32.16, i64.8, i64.16, i64.32
    : i w % - sub 16 7
    : i t ? | == w 0 | == w 2 == w 3 127 126
    ( __vd_memarg d m c ? == w 1 3 ? | == w 0 == w 6 2 ? | == w 3 == w 5 1 0 T )
    ? < sub 23 { ( __vd_un d 127 t ) ^ v } {}  // load
    ( __vd_pop d t )
    ? < sub 30 { ( __vd_pop d 127 ) ^ v } {}  // store
    ? >= sub 72 { ( __vd_pop d t ) } {}  // cmpxchg's expected value
    ( __vd_un d 127 t )
}

// the 0xfd page: 128-bit vectors
@ __vd_fd inout Vd d ModuleImpl m inout Wc c → v {
    : i sub ( wc_u32 c )
    ? | < sub 0 > sub 255 { ( __vd_fail d `illegal opcode` ) ^ v } {}
    // memory
    ? <= sub 10 {
        ( __vd_memarg d m c ? == sub 0 4 ? <= sub 6 3 - sub 7 F )
        ( __vd_un d 127 123 ) ^ v
    } {}
    ? == sub 11 { ( __vd_memarg d m c 4 F ) ( __vd_pop d 123 ) ( __vd_pop d 127 ) ^ v } {}
    ? & >= sub 84 <= sub 91 {  // load / store lane
        : i n & sub 3
        ( __vd_memarg d m c n F )
        ? >= ( wc_u8 c ) >> 16 n { ( __vd_fail d `invalid lane index` ) } {}
        ( __vd_pop d 123 ) ( __vd_pop d 127 )
        ? < sub 88 { ( __vd_push d 123 ) } {}
        ^ v
    } {}
    ? | == sub 92 == sub 93 { ( __vd_memarg d m c - sub 90 F ) ( __vd_un d 127 123 ) ^ v } {}  // load32_zero, load64_zero
    ? == sub 12 { ( wc_skip c 16 ) ( __vd_push d 123 ) ^ v } {}  // v128.const
    ? == sub 13 {  // i8x16.shuffle
        : ~ i k 0
        ~ < k 16 { ? >= ( wc_u8 c ) 32 { ( __vd_fail d `invalid lane index` ) } {} = k + k 1 }
        ( __vd_bin d 123 123 ) ^ v
    } {}
    ? == sub 14 { ( __vd_bin d 123 123 ) ^ v } {}  // swizzle
    ? & >= sub 15 <= sub 20 { ( __vd_un d ? == sub 18 126 ? == sub 19 125 ? == sub 20 124 127 123 ) ^ v } {}  // splat
    ? & >= sub 21 <= sub 34 {  // extract / replace lane
        : b ex | | | <= sub 22 == sub 24 | == sub 25 == sub 27 | | == sub 29 == sub 31 == sub 33
        : i lanes ? <= sub 23 16 ? <= sub 26 8 ? <= sub 28 4 ? <= sub 30 2 ? <= sub 32 4 2
        : i t ? <= sub 28 127 ? <= sub 30 126 ? <= sub 32 125 124
        ? >= ( wc_u8 c ) lanes { ( __vd_fail d `invalid lane index` ) } {}
        ? ex { ( __vd_un d 123 t ) } { ( __vd_pop d t ) ( __vd_un d 123 123 ) }
        ^ v
    } {}
    ? | & >= sub 35 <= sub 76 & >= sub 78 <= sub 81 { ( __vd_bin d 123 123 ) ^ v } {}  // compares, and andnot or xor
    ? == sub 77 { ( __vd_un d 123 123 ) ^ v } {}  // not
    ? == sub 82 { ( __vd_pop d 123 ) ( __vd_bin d 123 123 ) ^ v } {}  // bitselect
    ? == sub 83 { ( __vd_un d 123 127 ) ^ v } {}  // any_true
    : i k ( vd_simd_kind sub )
    ? == k 1 { ( __vd_un d 123 123 ) ^ v } {}
    ? == k 2 { ( __vd_bin d 123 123 ) ^ v } {}
    ? == k 3 { ( __vd_pop d 127 ) ( __vd_un d 123 123 ) ^ v } {}
    ? == k 4 { ( __vd_un d 123 127 ) ^ v } {}
    ( __vd_fail d `illegal opcode` )
}

// The vector arithmetic, 94 … 255: 1 one operand, 2 two, 3 a vector and a
// shift count, 4 a vector to an i32 (all_true, bitmask); 0 no such opcode.
@ vd_simd_kind i sub → i {
    ? | == sub 94 == sub 95 { ^ 1 } {}  // f32x4.demote, f64x2.promote
    ? & >= sub 96 <= sub 98 { ^ 1 } {}  // i8x16 abs neg popcnt
    ? | == sub 99 == sub 100 { ^ 4 } {}
    ? | == sub 101 == sub 102 { ^ 2 } {}  // narrow
    ? & >= sub 103 <= sub 106 { ^ 1 } {}  // f32x4 ceil floor trunc nearest
    ? & >= sub 107 <= sub 109 { ^ 3 } {}
    ? | == sub 116 == sub 117 { ^ 1 } {}  // f64x2 ceil floor
    ? == sub 122 { ^ 1 } {}  // f64x2.trunc
    ? & >= sub 110 <= sub 123 { ^ 2 } {}  // i8x16 add … avgr
    ? & >= sub 124 <= sub 129 { ^ 1 } {}  // extadd_pairwise, i16x8 abs neg
    ? == sub 130 { ^ 2 } {}  // q15mulr_sat
    ? | == sub 131 == sub 132 { ^ 4 } {}
    ? | == sub 133 == sub 134 { ^ 2 } {}
    ? & >= sub 135 <= sub 138 { ^ 1 } {}  // i16x8.extend
    ? & >= sub 139 <= sub 141 { ^ 3 } {}
    ? == sub 148 { ^ 1 } {}  // f64x2.nearest
    ? == sub 154 { ^ 0 } {}
    ? & >= sub 142 <= sub 159 { ^ 2 } {}
    ? | == sub 160 == sub 161 { ^ 1 } {}
    ? | == sub 163 == sub 164 { ^ 4 } {}
    ? & >= sub 167 <= sub 170 { ^ 1 } {}
    ? & >= sub 171 <= sub 173 { ^ 3 } {}
    ? | == sub 174 == sub 177 { ^ 2 } {}
    ? | == sub 181 | & >= sub 182 <= sub 186 & >= sub 188 <= sub 191 { ^ 2 } {}
    ? | == sub 192 == sub 193 { ^ 1 } {}
    ? | == sub 195 == sub 196 { ^ 4 } {}
    ? & >= sub 199 <= sub 202 { ^ 1 } {}
    ? & >= sub 203 <= sub 205 { ^ 3 } {}
    ? | == sub 206 == sub 209 { ^ 2 } {}
    ? | == sub 213 & >= sub 214 <= sub 223 { ^ 2 } {}
    ? | | == sub 224 == sub 225 | == sub 227 | == sub 236 | == sub 237 == sub 239 { ^ 1 } {}
    ? | & >= sub 228 <= sub 235 & >= sub 240 <= sub 247 { ^ 2 } {}
    ? & >= sub 248 <= sub 255 { ^ 1 } {}
    ^ 0
}

// one instruction whose opcode is read
@ __vd_op inout Vd d ModuleImpl m inout Wc c i op → v {
    ? ( __vd_numeric d op ) { ^ v } {}
    ? | == op 32 | == op 33 == op 34 {  // local.get / set / tee
        : i x ( wc_u32 c )
        ? | < x 0 >= x ( vec_len [i] . d lt ) { ( __vd_fail d `unknown local` ) ^ v } {}
        : i t ( vec_at [i] . d lt x )
        ? != op 32 { ( __vd_pop d t ) } {}
        ? != op 33 { ( __vd_push d t ) } {}
        ^ v
    } {}
    ? & >= op 40 <= op 62 {
        ( __vd_memarg d m c ( __vd_ldnat op ) F )
        : i t ( __vd_ldty op )
        ? < op 54 { ( __vd_un d 127 t ) } { ( __vd_pop d t ) ( __vd_pop d 127 ) }
        ^ v
    } {}
    ? == op 65 { ( wc_sint c 32 ) ( __vd_push d 127 ) ^ v } {}
    ? == op 66 { ( wc_sint c 64 ) ( __vd_push d 126 ) ^ v } {}
    ? == op 67 { ( wc_skip c 4 ) ( __vd_push d 125 ) ^ v } {}
    ? == op 68 { ( wc_skip c 8 ) ( __vd_push d 124 ) ^ v } {}
    ? | == op 2 | == op 3 == op 4 {  // block / loop / if
        : i bt ( wc_sint c 33 )
        ? == op 4 { ( __vd_pop d 127 ) } {}
        : ( Vec i ) ps ( vec_new [i] )
        ( __vd_btypes d m bt 0 ps )
        ( __vd_pops d ps )
        ( __vd_enter d m op bt )
        ^ v
    } {}
    ? == op 11 {  // end
        : i f ( __vd_top d )
        : i kind ? < f 0 0 ( vec_at [i] . d fk f )
        : i bt ( __vd_leave d m )
        : ( Vec i ) rs ( vec_new [i] )
        ( __vd_btypes d m bt 1 rs )
        ? == kind 4 {  // an if without an else hands its parameters on
            : ( Vec i ) ps ( vec_new [i] )
            ( __vd_btypes d m bt 0 ps )
            : i np ( vec_len [i] ps )
            ? != np ( vec_len [i] rs ) { ( __vd_fail d `type mismatch` ) } {
                : ~ i k 0
                ~ < k np { ? != ( vec_at [i] ps k ) ( vec_at [i] rs k ) { ( __vd_fail d `type mismatch` ) } {} = k + k 1 }
            }
        } {}
        ? > f 0 { ( __vd_pushes d rs ) } {}
        ^ v
    } {}
    ? == op 5 {  // else
        : i f ( __vd_top d )
        ? | < f 0 != 4 ( vec_at [i] . d fk ? < f 0 0 f ) { ( __vd_fail d `else without an if` ) ^ v } {}
        ( __vd_enter d m 5 ( __vd_leave d m ) )
        ^ v
    } {}
    ? | == op 12 == op 13 {  // br / br_if
        : ( Vec i ) ts ( __vd_label d m ( wc_u32 c ) )
        ? == op 13 { ( __vd_pop d 127 ) } {}
        ( __vd_pops d ts )
        ? == op 13 { ( __vd_pushes d ts ) } { ( __vd_unreachable d ) }
        ^ v
    } {}
    ? == op 14 {  // br_table
        ( __vd_pop d 127 )
        : i n ( wc_u32 c )
        ? | < n 0 > n ( wc_avail c ) { ( __vd_fail d `unexpected end` ) ^ v } {}
        : ~ i arity -1
        : ~ i k 0
        ~ & <= k n ( __vd_ok d ) {
            : ( Vec i ) ts ( __vd_label d m ( wc_u32 c ) )
            ? & >= arity 0 != arity ( vec_len [i] ts ) { ( __vd_fail d `type mismatch` ) } {}
            = arity ( vec_len [i] ts )
            // every target takes what is there; the stack stays as it was,
            // unknown types included, for the next one
            : ( Vec i ) had ( vec_new [i] )
            : ~ i j arity
            ~ > j 0 {
                = j - j 1
                : i a ( __vd_popany d )
                ? & != a 0 != a ( vec_at [i] ts j ) { ( __vd_fail d `type mismatch` ) } {}
                ( vec_push [i] had a )
            }
            = j ( vec_len [i] had )
            ~ > j 0 { = j - j 1 ( __vd_push d ( vec_at [i] had j ) ) }
            = k + k 1
        }
        ( __vd_unreachable d )
        ^ v
    } {}
    ? == op 15 {  // return
        : ( Vec i ) rs ( vec_new [i] )
        ( __vd_btypes d m . d sig 1 rs )
        ( __vd_pops d rs )
        ( __vd_unreachable d )
        ^ v
    } {}
    ? == op 0 { ( __vd_unreachable d ) ^ v } {}
    ? == op 1 { ^ v } {}
    ? == op 16 {  // call
        : i ti ( __vd_functype m ( wc_u32 c ) )
        ? < ti 0 { ( __vd_fail d `unknown function` ) ^ v } {}
        ( __vd_call d m ti )
        ^ v
    } {}
    ? == op 17 {  // call_indirect
        : i ti ( wc_u32 c )
        ( __vd_table d m ( wc_u32 c ) )
        ? != . m table_type 112 { ( __vd_fail d `type mismatch` ) } {}
        ( __vd_pop d 127 )
        ( __vd_call d m ti )
        ^ v
    } {}
    ? == op 26 { ( __vd_popany d ) ^ v } {}  // drop
    ? == op 27 {  // select: two numbers or vectors of one type
        ( __vd_pop d 127 )
        : i a ( __vd_popany d )
        : i b ( __vd_popany d )
        ? | ( __vd_isref a ) ( __vd_isref b ) { ( __vd_fail d `type mismatch` ) } {}
        ? & & != a b != a 0 != b 0 { ( __vd_fail d `type mismatch` ) } {}
        ( __vd_push d ? == a 0 b a )
        ^ v
    } {}
    ? == op 28 {  // select t
        ? != 1 ( wc_u32 c ) { ( __vd_fail d `invalid result arity` ) ^ v } {}
        : i t ( wc_u8 c )
        ? ! ( __vd_isval t ) { ( __vd_fail d `malformed value type` ) } {}
        ( __vd_pop d 127 )
        ( __vd_bin d t t )
        ^ v
    } {}
    ? | == op 35 == op 36 {  // global.get / set
        : i x ( wc_u32 c )
        ? | < x 0 >= x ( vec_len [i] . m global_type ) { ( __vd_fail d `unknown global` ) ^ v } {}
        : i t ( vec_at [i] . m global_type x )
        ? == op 35 { ( __vd_push d t ) ^ v } {}
        ? == 0 ( vec_at [i] . m global_mut x ) { ( __vd_fail d `global is immutable` ) } {}
        ( __vd_pop d t )
        ^ v
    } {}
    ? | == op 37 == op 38 {  // table.get / set
        ( __vd_table d m ( wc_u32 c ) )
        ? == op 37 { ( __vd_un d 127 . m table_type ) } { ( __vd_pop d . m table_type ) ( __vd_pop d 127 ) }
        ^ v
    } {}
    ? | == op 63 == op 64 {  // memory.size / grow
        ( __vd_mem d m c )
        ? == op 64 { ( __vd_pop d 127 ) } {}
        ( __vd_push d 127 )
        ^ v
    } {}
    ? == op 208 {  // ref.null
        : i t ( wc_u8 c )
        ? ! ( __vd_isref t ) { ( __vd_fail d `malformed reference type` ) } {}
        ( __vd_push d t )
        ^ v
    } {}
    ? == op 209 {  // ref.is_null
        : i t ( __vd_popany d )
        ? & != t 0 ! ( __vd_isref t ) { ( __vd_fail d `type mismatch` ) } {}
        ( __vd_push d 127 )
        ^ v
    } {}
    ? == op 210 {  // ref.func
        : i fx ( wc_u32 c )
        ? < ( __vd_functype m fx ) 0 { ( __vd_fail d `unknown function` ) ^ v } {}
        ? ! ( __vd_declared m fx ) { ( __vd_fail d `undeclared function reference` ) } {}
        ( __vd_push d 112 )
        ^ v
    } {}
    ? == op 252 { ( __vd_fc d m c ) ^ v } {}
    ? == op 253 { ( __vd_fd d m c ) ^ v } {}
    ? == op 254 { ( __vd_fe d m c ) ^ v } {}
    ( __vd_fail d `illegal opcode` )
}

// Defined function `di` of the module: `` when its body is valid, else what
// is wrong with it and where.
@ validate_func ModuleImpl m i di → String {
    : WFunc f ( box_get [WFunc] ( vec_at [( Box WFunc )] . m funcs di ) )
    : ( Vec i ) lt ( vec_new [i] )
    : ~ Vd d @ Vd { ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) lt . f typeidx `` }
    ? | < . f typeidx 0 >= . f typeidx ( vec_len [( Box FuncType )] . m types ) { ^ ( string_from `unknown type` ) } {}
    : FuncType ft ( box_get [FuncType] ( vec_at [( Box FuncType )] . m types . f typeidx ) )
    ( vec_extend [i] . d lt . ft params )
    ( vec_extend [i] . d lt ( _func_locals m f ) )
    : ~ i k 0
    ~ < k ( vec_len [i] . d lt ) { ? ! ( __vd_isval ( vec_at [i] . d lt k ) ) { ( __vd_fail d `malformed value type` ) } {} = k + k 1 }
    // the body is a block with the function's results; its parameters are
    // locals, not operands
    ( vec_push [i] . d fk 0 ) ( vec_push [i] . d fb . f typeidx ) ( vec_push [i] . d fh 0 ) ( vec_push [i] . d fu 0 )
    : ~ Wc c ( wc_new . m code )
    = . c pos . f code_start
    = . c len . f code_end
    : ~ i at . c pos
    ~ & & ( __vd_ok d ) < . c pos . f code_end > ( vec_len [i] . d fk ) 0 {
        = at . c pos
        ( __vd_op d m c ( wc_u8 c ) )
        ? > . c pos . f code_end { ( __vd_fail d `unexpected end` ) } {}
        ? . c bad { ( __vd_fail d `malformed integer` ) } {}
    }
    ? ( __vd_ok d ) {
        ? | > ( vec_len [i] . d fk ) 0 != . c pos . f code_end { = at . c pos ( __vd_fail d `END opcode expected` ) } {}
    } {}
    ? ( __vd_ok d ) { ^ ( string_new ) } {}
    : String out ( string_from . d bad )
    ( string_push_str out ` (at byte ` )
    ( string_push_int out at )
    ( string_push_str out `)` )
    ^ out
}

// `` when every function of a decoded module is valid, else what is wrong
// with the first that is not.
@ module_validate Module h → String {
    : ModuleImpl m ( module_impl h )
    : i n ( vec_len [( Box WFunc )] . m funcs )
    : ~ i k 0
    ~ < k n {
        : String why ( validate_func m k )
        ? > ( string_len why ) 0 {
            : String out ( string_from `invalid function ` )
            ( string_push_int out + . m num_import_funcs k )
            ( string_push_str out `: ` )
            ( string_push_str out ( string_data why ) )
            ^ out
        } {}
        = k + k 1
    }
    ^ ( string_new )
}
