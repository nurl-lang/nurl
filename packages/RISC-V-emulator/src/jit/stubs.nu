// src/jit/stubs.nu — the arena's own code: into generated code, out of it,
// and from one guest address to the code for another.

$ `state.nu`
$ `store.nu`

// how generated code returned (H_LEFT_HOW): through a way out, by a fault,
// or because there was no code for the address in H_PC
: i LEFT_OUT 1
: i LEFT_FAULT 2
: i LEFT_MISS 3

@ __w i k → i { ^ * k 8 }

@ stubs_emit ( Vec u ) o b system → Stubs {
    // enter ( hart, code ): called like a C function
    : i enter ( vec_len [u] o )
    : [i saved [i | RBX RBP R12 R13 R14 R15]
    ~ r saved { ( x64_push o r ) }
    ( x64_mov o 1 RBP RDI )
    ( x64_st o 1 RBP ( __w H_HOST_SP ) RSP )
    ( x64_mov o 1 RAX RSI )
    ( x64_rm o 0 0 1 174 3 RBP -1 0 ( __w H_MXCSR_HOST ) 0 )  // stmxcsr
    ( x64_rm o 0 0 1 174 2 RBP -1 0 ( __w H_MXCSR ) 0 )  // ldmxcsr
    ( x64_ld o 1 RSP RBP ( __w H_JSP ) )
    ( x64_ld o 1 R15 RBP ( __w H_MEM ) )
    ( x64_ld o 1 R11 RBP ( __w H_CNT ) )
    : ~ i h 0
    ~ < h 16 {
        ? >= ( em_canon_guest h ) 0 { ( x64_ld o 1 h RBP ( em_home ( em_canon_guest h ) ) ) } {}
        = h + h 1
    }
    ( x64_jmp_r o RAX )

    // leave: reached by a call, so the place is on the stack
    ( __align o )
    : i leave ( vec_len [u] o )
    ( __save_all o )
    ( x64_pop o RAX )
    ( x64_st o 1 RBP ( __w H_LEFT ) RAX )
    ( x64_mov_ri o RAX LEFT_OUT 0 )
    : i out ( vec_len [u] o )
    ( x64_st o 1 RBP ( __w H_LEFT_HOW ) RAX )
    ( x64_st o 1 RBP ( __w H_JSP ) RSP )
    ( x64_ld o 1 RSP RBP ( __w H_HOST_SP ) )
    ( x64_rm o 0 0 1 174 3 RBP -1 0 ( __w H_MXCSR ) 0 )
    ( x64_rm o 0 0 1 174 2 RBP -1 0 ( __w H_MXCSR_HOST ) 0 )
    : ~ i k 5
    ~ >= k 0 { ( x64_pop o . saved k ) = k - k 1 }
    ( x64_ret o )

    // fault: the signal handler came here with the instruction, the address
    // and whether it was a write on the stack
    ( __align o )
    : i fault ( vec_len [u] o )
    ( __save_all o )
    ( x64_pop o RAX )
    ( x64_st o 1 RBP ( __w H_LEFT ) RAX )
    ( x64_pop o RAX )
    ( x64_st o 1 RBP ( __w H_FAULT_ADDR ) RAX )
    ( x64_pop o RAX )
    ( x64_st o 1 RBP ( __w H_FAULT_WRITE ) RAX )
    ( x64_mov_ri o RAX LEFT_FAULT 0 )
    ( x64_patch32 o ( x64_jmp o ) out )

    // miss: no code for the address in H_PC, everything at a region's edge
    ( __align o )
    : i miss ( vec_len [u] o )
    ( x64_ld o 1 RCX RBP ( em_home 1 ) )
    ( __save_all o )
    ( x64_alu_mi o 1 ALU_AND RBP ( __w H_PC ) -2 )
    ( x64_mov_ri o RAX LEFT_MISS 0 )
    ( x64_patch32 o ( x64_jmp o ) out )

    // dispatch: on to guest address rax
    ( __align o )
    : i dispatch ( vec_len [u] o )
    ( emit_dispatch o miss system )

    // bottom: a return the stack knows nothing about
    ( __align o )
    : i bottom ( vec_len [u] o )
    ( x64_rm o 0 0 0 255 6 RBP -1 0 ( __w H_BOTTOM ) 0 )
    ( x64_patch32 o ( x64_jmp o ) dispatch )
    ( __align o )
    ^ @ Stubs { enter leave fault dispatch bottom miss }
}

@ __align ( Vec u ) o → v { ~ != & ( vec_len [u] o ) 15 0 { ( x64_b o 204 ) } }

// every host register to the hart block; the stack pointer is of no use
@ __save_all ( Vec u ) o → v {
    : ~ i h 0
    ~ < h 16 {
        ? & != h RSP != h RBP { ( x64_st o 1 RBP ( __w + H_SAVE h ) h ) } {}
        ( x64_stsd o RBP ( __w + H_SAVE_X h ) h )
        = h + h 1
    }
}

// Two loads and no search: the page's table, then the address's code. The
// address in rax may be odd: its lowest bit does not count.
@ emit_dispatch ( Vec u ) o i miss b system → v {
    // for `miss`, where a page has no code for the address
    ( x64_st o 1 RBP ( __w H_PC ) RAX )
    // the return address makes room for the search
    ( x64_st o 1 RBP ( em_home 1 ) RCX )
    ( x64_mov o 1 RCX RAX )
    ? system {
        // from -2^38 to 2^38: the places above the zero's come first
        ( x64_shift_ri o 1 SH_SAR RCX PAGE_LOG2 )
        ( x64_alu_ri o 1 ALU_ADD RCX << 1 - PLACE_LOG2 1 )
        ( x64_alu_ri o 1 ALU_CMP RCX << 1 PLACE_LOG2 )
        ( x64_patch32 o ( x64_jcc o CC_AE ) miss )
        ( x64_alu_ri o 1 ALU_XOR RCX << 1 - PLACE_LOG2 1 )
    } {
        ( x64_shift_ri o 1 SH_SHR RCX PAGE_LOG2 )
        ( x64_alu_rm o 1 ALU_CMP RCX RBP ( __w H_PLACE_COUNT ) )
        ( x64_patch32 o ( x64_jcc o CC_AE ) miss )
    }
    ( x64_alu_rm o 1 ALU_ADD RCX RBP ( __w H_PLACES ) )
    ( x64_rm o 0 1 0 139 RCX -1 RCX 3 0 0 )
    ( x64_test_rr o 1 RCX RCX )
    ( x64_patch32 o ( x64_jcc o CC_E ) miss )
    ( x64_alu_ri o 0 ALU_AND RAX - PAGE_MASK 1 )
    // a word for each halfword
    ( x64_rm o 0 1 0 139 RAX RCX RAX 2 0 0 )
    ( x64_ld o 1 RCX RBP ( em_home 1 ) )
    ( x64_jmp_r o RAX )
}
