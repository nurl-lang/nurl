// tests/machine_test.nu — the machine as a library: exact traps, limits,
// self-modifying code, pages, hostile files. Exit 1 when a check fails.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`
$ `../src/linux.nu`
$ `../src/encode.nu`

: Tally { ( Vec i ) n }

@ check Tally t s what b ok → v {
    ( vec_put [i] . t n 0 + ( vec_at [i] . t n 0 ) 1 )
    ? ok { ^ v } {}
    ( vec_put [i] . t n 1 + ( vec_at [i] . t n 1 ) 1 )
    ( nurl_println ( nurl_str_cat `FAIL ` what ) )
}

@ eq Tally t s what i got i want → v {
    ? == got want { ( check t what T ) ^ v } {}
    ( check t ( nurl_str_cat4 what `: got ` ( nurl_str_int got ) ( nurl_str_cat `, want ` ( nurl_str_int want ) ) ) F )
}

: i CODE 65536
: i DATA 131072

// a machine with one page of code and one of data, pc at the code
@ small ( Vec i ) prog i code_prot → Machine {
    : Machine m ( machine_new 24 64 )
    ( mem_map m CODE 8192 code_prot )
    ( mem_map m DATA 4096 | PG_R PG_W )
    ( put_words m CODE prog )
    ( reg_pc_set m CODE )
    ^ m
}

@ put_words Machine m i va ( Vec i ) words → v {
    : ( Vec u ) raw ( vec_new [u] )
    ~ w words { ( bytes_push_u32_le raw # u32 w ) }
    ( mem_write m va ( slice_from_vec [u] raw ) T )
}

@ vec4 i a i c i d i e → ( Vec i ) {
    : ( Vec i ) o ( vec_new [i] )
    ( vec_push [i] o a ) ( vec_push [i] o c ) ( vec_push [i] o d ) ( vec_push [i] o e )
    ^ o
}

@ RX → i { ^ | PG_R PG_X }

@ RWX → i { ^ | | PG_R PG_W PG_X }

@ trap_is Tally t s what Machine m i cause i tval i pc → v {
    ( eq t ( nurl_str_cat what ` cause` ) ( trap_cause m ) cause )
    ( eq t ( nurl_str_cat what ` value` ) ( trap_value m ) tval )
    ( eq t ( nurl_str_cat what ` pc` ) ( reg_pc m ) pc )
}

@ test_traps Tally t → v {
    : i nop ( encode OP_ADDI 0 0 0 0 )
    : i set ( encode OP_ADDI 7 0 0 5 )

    : Machine a ( small ( vec4 set ( encode OP_LD 7 10 0 8 ) set nop ) ( RX ) )
    ( reg_set a 10 4096 )
    ( eq t `load fault stops` ( machine_run a 100 ) STOP_TRAP )
    ( trap_is t `load fault` a EXC_LOAD_PAGE 4104 + CODE 4 )
    ( eq t `a faulting load leaves rd alone` ( reg_get a 7 ) 5 )
    ( eq t `a trap does not retire` ( machine_retired a ) 1 )

    : Machine c ( small ( vec4 set ( encode OP_SD 0 10 7 0 ) set nop ) ( RX ) )
    ( reg_set c 10 CODE )
    ( eq t `store to read-only stops` ( machine_run c 100 ) STOP_TRAP )
    ( trap_is t `store fault` c EXC_STORE_PAGE CODE + CODE 4 )

    // the second half of a store lies on a missing page: nothing is written
    : Machine d ( small ( vec4 ( encode OP_SD 0 10 11 0 ) set nop nop ) ( RX ) )
    ( reg_set d 10 + DATA 4092 )
    ( reg_set d 11 -1 )
    ( eq t `torn store stops` ( machine_run d 100 ) STOP_TRAP )
    ( trap_is t `torn store` d EXC_STORE_PAGE + DATA 4096 CODE )
    ( eq t `torn store wrote nothing` ( load_bytes d + DATA 4088 8 ) 0 )

    : Machine e ( small ( vec4 ( encode OP_JALR 1 10 0 1 ) nop nop nop ) ( RX ) )
    ( reg_set e 10 DATA )
    ( eq t `fetch from data stops` ( machine_run e 100 ) STOP_TRAP )
    ( trap_is t `fetch fault` e EXC_FETCH_PAGE DATA DATA )
    ( eq t `the jump itself retired` ( reg_get e 1 ) + CODE 4 )

    : Machine f ( small ( vec4 nop 4294967295 nop nop ) ( RX ) )
    ( eq t `illegal stops` ( machine_run f 100 ) STOP_TRAP )
    ( trap_is t `illegal` f EXC_ILLEGAL 4294967295 + CODE 4 )

    // addresses at both ends of 64 bits
    : Machine g ( small ( vec4 ( encode OP_LB 7 10 0 -1 ) nop nop nop ) ( RX ) )
    ( machine_run g 1 )
    ( trap_is t `load below zero` g EXC_LOAD_PAGE -1 CODE )
    ( reg_pc_set g CODE ) ( reg_set g 10 - 0 9223372036854775807 )
    ( machine_run g 1 )
    ( trap_is t `load far away` g EXC_LOAD_PAGE - -9223372036854775807 1 CODE )
}

@ test_limits Tally t → v {
    // x7 counts to 100, then ECALL
    : ( Vec i ) prog ( vec4 ( encode OP_ADDI 7 7 0 1 ) ( encode OP_BLT 0 7 10 -4 ) ( encode OP_ECALL 0 0 0 0 ) 0 )
    : Machine a ( small prog ( RX ) )
    ( reg_set a 10 100 )
    ( eq t `runs to the ecall` ( machine_run a 1000 ) STOP_ECALL )
    ( eq t `instructions counted` ( machine_retired a ) 200 )
    ( eq t `pc is the ecall` ( reg_pc a ) + CODE 8 )

    // one instruction at a time gives the same machine at every step
    : Machine c ( small prog ( RX ) )
    ( reg_set c 10 100 )
    : ~ i k 0
    : ~ b same T
    ~ < k 200 {
        ? != ( machine_run c 1 ) STOP_LIMIT { = same F } {}
        = k + k 1
        ? != ( machine_retired c ) k { = same F } {}
        ? != ( reg_get c 7 ) / + k 1 2 { = same F } {}
    }
    ( check t `single steps` same )
    ( eq t `the ecall is next` ( machine_run c 1 ) STOP_ECALL )
    ( eq t `a run of nothing` ( machine_run c 0 ) STOP_LIMIT )
}

@ test_self_modifying Tally t → v {
    // the store replaces the instruction right after it
    : ( Vec i ) prog ( vec4 ( encode OP_ADDI 7 0 0 1 ) ( encode OP_SW 0 10 11 8 ) ( encode OP_ADDI 7 0 0 2 ) ( encode OP_ECALL 0 0 0 0 ) )
    : Machine a ( small prog ( RWX ) )
    ( reg_set a 10 CODE )
    ( reg_set a 11 ( encode OP_ADDI 7 0 0 99 ) )
    ( eq t `modified code runs` ( machine_run a 100 ) STOP_ECALL )
    ( eq t `the new instruction ran` ( reg_get a 7 ) 99 )
    // and again, now that all of it has been decoded
    ( reg_set a 11 ( encode OP_ADDI 7 0 0 77 ) )
    ( reg_pc_set a CODE )
    ( machine_run a 100 )
    ( eq t `modified again` ( reg_get a 7 ) 77 )
    // the host's writes count too
    ( put_words a + CODE 4 ( vec4 ( encode OP_ADDI 0 0 0 0 ) ( encode OP_ADDI 7 0 0 55 ) ( encode OP_ECALL 0 0 0 0 ) 0 ) )
    ( reg_pc_set a CODE )
    ( machine_run a 100 )
    ( eq t `modified by the host` ( reg_get a 7 ) 55 )
}

@ test_pages Tally t → v {
    : i nop ( encode OP_ADDI 0 0 0 0 )
    // code that runs across a page boundary, one instruction astride it
    : Machine a ( small ( vec4 nop nop nop nop ) ( RX ) )
    ( put_words a + CODE 4090 ( vec4 ( encode OP_ADDI 7 0 0 1 ) ( encode OP_ADDI 7 7 0 2 ) ( encode OP_ADDI 7 7 0 4 ) ( encode OP_ECALL 0 0 0 0 ) ) )
    ( reg_pc_set a + CODE 4090 )
    // without the C extension pc is a multiple of four; the machine takes
    // any even one
    ( eq t `across a page` ( machine_run a 100 ) STOP_ECALL )
    ( eq t `all of it ran` ( reg_get a 7 ) 7 )
    // the second half of the instruction on a page that may not run
    ( mem_protect a + CODE 4096 4096 PG_R )
    ( reg_pc_set a + CODE 4094 )
    ( eq t `half an instruction` ( machine_run a 100 ) STOP_TRAP )
    ( trap_is t `half an instruction` a EXC_FETCH_PAGE + CODE 4096 + CODE 4094 )

    : Machine c ( machine_new 24 4 )
    ( check t `maps up to the limit` ( mem_map c 0 16384 PG_R ) )
    ( check t `not past it` ! ( mem_map c 16384 4096 PG_R ) )
    ( check t `mapping again is no more pages` ( mem_map c 4096 8192 PG_W ) )
    ( check t `unmapping gives pages back` & ( mem_unmap c 0 4096 ) ( mem_map c 16384 4096 PG_R ) )
    ( check t `not outside the address space` ! ( mem_map c 16773120 8192 PG_R ) )
    ( check t `not at a negative address` ! ( mem_map c -4096 4096 PG_R ) )
    // a page that was used comes back empty
    ( mem_map c 4096 4096 | PG_R PG_W )
    ( store_bytes c 4096 8 -1 )
    ( mem_unmap c 4096 4096 )
    ( mem_map c 4096 4096 PG_R )
    ( eq t `a page mapped again is zero` ( load_bytes c 4096 8 ) 0 )

    // two machines share nothing
    : Machine d ( small ( vec4 ( encode OP_ADDI 7 7 0 1 ) nop nop nop ) ( RX ) )
    : Machine e ( small ( vec4 ( encode OP_ADDI 7 7 0 2 ) nop nop nop ) ( RX ) )
    ( machine_run d 1 ) ( machine_run e 1 )
    ( eq t `first machine` ( reg_get d 7 ) 1 )
    ( eq t `second machine` ( reg_get e 7 ) 2 )
}

// more pages of code than the decoder has slots for, run twice
@ test_code_pool Tally t → v {
    : i pages 3000
    : Machine m ( machine_new 26 4000 )
    ( mem_map m 65536 * pages 4096 ( RX ) )
    : ( Vec i ) prog ( vec4 ( encode OP_ADDI 7 7 0 1 ) ( encode OP_JAL 0 0 0 4092 ) 0 0 )
    : ~ i k 0
    ~ < k pages { ( put_words m + 65536 * k 4096 prog ) = k + k 1 }
    ( put_words m + 65536 * - pages 1 4096 ( vec4 ( encode OP_ADDI 7 7 0 1 ) ( encode OP_ECALL 0 0 0 0 ) 0 0 ) )
    ( reg_pc_set m 65536 )
    ( eq t `a long chain of pages` ( machine_run m 100000 ) STOP_ECALL )
    ( reg_pc_set m 65536 )
    ( eq t `and again` ( machine_run m 100000 ) STOP_ECALL )
    ( eq t `every page ran twice` ( reg_get m 7 ) * 2 pages )
}

@ header → ( Vec u ) {
    : ( Vec u ) o ( vec_new [u] )
    ( bytes_push_u32_le o # u32 1179403647 ) ( bytes_push_u32_le o # u32 65794 ) ( bytes_push_u64_le o # u64 0 )
    ( bytes_push_u16_le o # u16 2 ) ( bytes_push_u16_le o # u16 243 ) ( bytes_push_u32_le o # u32 1 )
    ( bytes_push_u64_le o # u64 CODE ) ( bytes_push_u64_le o # u64 64 ) ( bytes_push_u64_le o # u64 0 )
    ( bytes_push_u32_le o # u32 0 ) ( bytes_push_u16_le o # u16 64 ) ( bytes_push_u16_le o # u16 56 ) ( bytes_push_u16_le o # u16 1 )
    ( bytes_push_u16_le o # u16 0 ) ( bytes_push_u16_le o # u16 0 ) ( bytes_push_u16_le o # u16 0 )
    ^ o
}

@ with_segment i off i va i filesz i memsz → ( Vec u ) {
    : ( Vec u ) o ( header )
    ( bytes_push_u32_le o # u32 1 ) ( bytes_push_u32_le o # u32 5 )
    ( bytes_push_u64_le o # u64 off ) ( bytes_push_u64_le o # u64 va ) ( bytes_push_u64_le o # u64 va )
    ( bytes_push_u64_le o # u64 filesz ) ( bytes_push_u64_le o # u64 memsz ) ( bytes_push_u64_le o # u64 4096 )
    ^ o
}

@ loads ( Vec u ) file → b {
    : Machine m ( machine_new 30 1024 )
    ^ ?? ( elf_load m ( slice_from_vec [u] file ) 0 ) { T _ → T F e → F }
}

@ test_elf Tally t → v {
    ( check t `a sound file loads` ( loads ( with_segment 0 CODE 120 120 ) ) )
    ( check t `an empty file` ! ( loads ( vec_new [u] ) ) )
    ( check t `a file of zeroes` ! ( loads ( vec_zeroed [u] 4096 ) ) )
    ( check t `a header alone` ! ( loads ( header ) ) )
    ( check t `segment past the file` ! ( loads ( with_segment 0 CODE 121 121 ) ) )
    ( check t `segment offset past the file` ! ( loads ( with_segment 9223372036854775807 CODE 1 1 ) ) )
    ( check t `segment offset with the top bit` ! ( loads ( with_segment -8 CODE 8 8 ) ) )
    ( check t `segment size with the top bit` ! ( loads ( with_segment 0 CODE -1 -1 ) ) )
    ( check t `memory smaller than the file part` ! ( loads ( with_segment 0 CODE 100 50 ) ) )
    ( check t `address at the top of 64 bits` ! ( loads ( with_segment 0 -4096 100 100 ) ) )
    ( check t `address space wraps` ! ( loads ( with_segment 0 1073741800 100 9223372036854775807 ) ) )
    ( check t `more memory than the machine has` ! ( loads ( with_segment 0 CODE 100 1073000000 ) ) )
    // every truncation of a sound file is refused or loads, and never more
    : ( Vec u ) whole ( with_segment 0 CODE 120 120 )
    : ~ i n 0
    : ~ i loaded 0
    ~ < n 120 { ? ( loads ( bytes_slice whole 0 n ) ) { = loaded + loaded 1 } {} = n + n 1 }
    ( eq t `no truncated file loads` loaded 0 )
    // one byte changed anywhere: never a crash, whatever the answer
    = n 0
    ~ < n 120 {
        : ( Vec u ) bent ( bytes_slice whole 0 120 )
        ( vec_put [u] bent n # u ^^ 255 # i ( vec_at [u] bent n ) )
        ( loads bent )
        = n + n 1
    }
    ( check t `bent files` T )
}

@ main → i {
    : Tally t @ Tally { ( vec_zeroed [i] 2 ) }
    ( test_traps t )
    ( test_limits t )
    ( test_self_modifying t )
    ( test_pages t )
    ( test_code_pool t )
    ( test_elf t )
    : i bad ( vec_at [i] . t n 1 )
    ( nurl_println ( nurl_str_cat4 `machine_test: ` ( nurl_str_int - ( vec_at [i] . t n 0 ) bad ) ` of ` ( nurl_str_cat ( nurl_str_int ( vec_at [i] . t n 0 ) ) ` checks pass` ) ) )
    ^ ? > bad 0 1 0
}
