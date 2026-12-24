# x64: x86-64 machine code, one instruction at a time

For whoever generates code in NURL: a JIT compiler, a binary translator, an
assembler. `src/x64.nu` is an encoder; every function appends one
instruction to a `( Vec u )`. It is safe code without state: no register
allocation, no labels. `src/arena.nu` keeps the executable pages.

```toml
[dependencies]
x64 = "^0.1"
```

```nurl
$ `deps/x64/src/x64.nu`

// long f ( long a, long b ) { return a > b ? a : b; }
@ emit_max → ( Vec u ) {
    : ( Vec u ) o ( vec_new [u] )
    ( x64_mov o 1 RAX RSI )
    ( x64_alu_rr o 1 ALU_CMP RDI RSI )
    ( x64_cmov_rr o 1 CC_G RAX RDI )
    ( x64_ret o )
    ^ o
}
```

Registers are numbers with names (`RAX` … `R15`, and 0 to 15 for the xmm
registers). `w` is 1 for the 64-bit form of an instruction. A memory operand
is a base, an index (-1 for none), the index's shift and a displacement.

| | |
| --- | --- |
| moves | `x64_mov`, `x64_mov32`, `x64_movsxd`, `x64_movzx8`, `x64_mov_ri` (the shortest form of a constant), `x64_ld`, `x64_st`, `x64_lea`, `x64_push`, `x64_pop`, `x64_xchg`, `x64_cmov_rr`, `x64_setcc` |
| arithmetic | `x64_alu_rr`, `_rm`, `_mr`, `_ri`, `_mi` with `ALU_ADD` … `ALU_CMP`; `x64_test_rr`, `x64_test_ri`, `x64_imul_rr`, `_rm`, `_rri`; `x64_grp3` for not, neg, mul, imul, div, idiv; `x64_shift_ri`, `x64_shift_cl` |
| BMI2 | `x64_shx` (shlx, shrx, sarx), `x64_rorx`, `x64_mulx` |
| padding | `x64_nops` |
| jumps | `x64_jcc`, `x64_jmp`, `x64_call` return where their rel32 is, for `x64_patch32`; `x64_jmp_r`, `x64_jmp_m`, `x64_ret` |
| floating point | `x64_vop` and `x64_vop_m` (the AVX scalar forms, three operands), `x64_fma231`, moves between memory, xmm and integer registers |
| anything else | `x64_rr` and `x64_rm` take prefix, opcode and operands of a one- or two-byte opcode |

## Executable pages

`src/arena.nu` maps the same memory twice, once to write and once to run, so
no page is ever both and code can be added and patched while other code
from the arena is in use. It takes Linux on x86-64; `arena_ok` says whether
there is an arena.

| | |
| --- | --- |
| `( arena_new size base span stub )` | an arena for code that works on the reservation at `base`; a fault there leads to the code at offset `stub`, with 1 for a write, the address and the instruction's address on its stack |
| `( arena_write a off code )`, `( arena_turn a site to )`, `( arena_lead a from to )` | add code, turn a rel32, put a jump over what is there |
| `( arena_run a enter arg at )` | call the code at `enter` like a C function of two pointers: `arg` and the address of `at` |

`arena_new` and `arena_run` are `raw`: an `unsafe` function calls them and
answers for what the code does.

## Tests

`tests/run.sh` encodes every form over registers and operands of every kind
and has LLVM's disassembler read them back, and runs, patches and faults code
in an arena.
