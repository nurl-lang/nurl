// tests/machine_test.nu — the machine as a library: exact traps, limits,
// self-modifying code, pages, hostile files. Exit 1 when a check fails.

$ `stdlib/std/rc.nu`
$ `stdlib/std/rng.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`
$ `../src/host.nu`
$ `../src/linux.nu`
$ `../src/encode.nu`
$ `check.nu`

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

    // the budget is asked first: an address that cannot be fetched from is
    // no fault until an instruction may run there
    : Machine d ( small ( vec4 ( encode OP_JALR 1 10 0 0 ) ( encode OP_JAL 0 0 0 8192 ) ( encode OP_BEQ 0 0 0 -4096 ) 0 ) ( RX ) )
    ( reg_set d 10 DATA )
    : ~ i at 0
    ~ < at 3 {
        ( reg_pc_set d + CODE * at 4 )
        ( eq t `a jump away uses the last instruction` ( machine_run d 1 ) STOP_LIMIT )
        ( eq t `nothing runs there yet` ( machine_run d 0 ) STOP_LIMIT )
        ( eq t `a negative budget is none` ( machine_run d -5 ) STOP_LIMIT )
        ( eq t `then the fetch faults` ( machine_run d 1 ) STOP_TRAP )
        ( trap_is t `the jump's target` d EXC_FETCH_PAGE ( reg_pc d ) ?? at { 0 → DATA 1 → + CODE 8196 _ → - CODE 4088 } )
        = at + at 1
    }
}

// every width at every alignment
@ test_alignment Tally t → v {
    : Machine m ( small ( vec4 0 0 0 0 ) ( RX ) )
    : ( Vec i ) stores ( vec4 OP_SB OP_SH OP_SW OP_SD )
    : ( Vec i ) loads ( vec4 OP_LBU OP_LHU OP_LWU OP_LD )
    : i val 1311768467463790320
    : ~ b same T
    : ~ i k 0
    ~ < k 64 {
        : i w & k 3
        : i at + + DATA 4080 >> k 2
        ( put_words m CODE ( vec4 ( encode ( vec_at [i] stores w ) 0 10 11 0 ) ( encode ( vec_at [i] loads w ) 7 10 0 0 ) ( encode OP_ECALL 0 0 0 0 ) 0 ) )
        ( reg_set m 10 at ) ( reg_set m 11 val ) ( reg_pc_set m CODE )
        : i n << 1 w
        : b fits <= + at n + DATA 4096
        : i want ? == n 8 val & val - << 1 * n 8 1
        : i why ( machine_run m 10 )
        ? fits { ? | != why STOP_ECALL != ( reg_get m 7 ) want { = same F } {} } { ? != why STOP_TRAP { = same F } {} }
        = k + k 1
    }
    ( check t `every width at every alignment` same )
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

    // an atomic access that lies astride a page boundary and changes the
    // instruction after it, on a page that holds decoded code
    : i nop ( encode OP_ADDI 0 0 0 0 )
    : Machine c ( small ( vec4 nop nop nop nop ) ( RWX ) )
    ( put_words c + CODE 4090 ( vec4 nop ( encode OP_AMOSWAP_W 5 10 11 0 ) nop nop ) )
    // c.nop, so that what follows is a whole word
    ( store_bytes c + CODE 4098 2 1 )
    ( put_words c + CODE 4100 ( vec4 ( encode OP_ADDI 7 0 0 1 ) ( encode OP_ECALL 0 0 0 0 ) nop nop ) )
    ( reg_set c 10 + CODE 4100 )
    : ~ i round 0
    ~ < round 3 {
        ( reg_set c 11 ( encode OP_ADDI 7 0 0 + 33 round ) )
        ( reg_pc_set c + CODE 4090 )
        ( eq t `an atomic astride a page` ( machine_run c 100 ) STOP_ECALL )
        ( eq t `what it swapped in ran` ( reg_get c 7 ) + 33 round )
        = round + round 1
    }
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

    : Machine c ( fresh 24 4 )
    ( check t `maps up to the limit` ( mem_map c 0 16384 PG_R ) )
    ( check t `not past it` ! ( mem_map c 16384 4096 PG_R ) )
    ( check t `mapping again is no more pages` ( mem_map c 4096 8192 PG_W ) )
    ( check t `unmapping gives pages back` & ( mem_unmap c 0 4096 ) ( mem_map c 16384 4096 PG_R ) )
    ( check t `not outside the address space` ! ( mem_map c 16773120 8192 PG_R ) )
    ( check t `not at a negative address` ! ( mem_map c -4096 4096 PG_R ) )
    // what may be written may be read, by an atomic access too
    ( check t `readable` ( mem_allows c 4096 4096 PG_R ) )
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

// A guest that uses memory at ever new addresses, never much at a time,
// costs the host no more than what it has.
@ test_give_back Tally t → v {
    ? ! ( host_reserves ) { ^ v } {}
    : i size 16777216
    : Machine m ( fresh 34 4096 )
    : i before ( resident )
    : ~ i k 0
    ~ < k 32 {
        : i va * k size
        ? ! ( mem_map m va size | PG_R PG_W ) { ( check t `mapping round after round` F ) ^ v } {}
        : ~ i at va
        ~ < at + va size { ( store_bytes m at 8 1 ) = at + at PAGE_SIZE }
        ( mem_unmap m va size )
        = k + k 1
    }
    // 512 MB went by, 16 MB at a time; the page words are 8 bytes each
    ( check t `memory given up goes back to the host` < - ( resident ) before 100663296 )
    ( mem_map m 0 4096 PG_R )
    ( eq t `and comes back empty` ( load_bytes m 0 8 ) 0 )
}

// what this process has in memory, in bytes (Linux; 0 elsewhere)
@ resident → i {
    ^ ?? ( read_file_bytes `/proc/self/statm` ) {
        T bytes → {
            : ~ i k 0
            ~ & < k ( vec_len [u] bytes ) != # i ( vec_at [u] bytes k ) 32 { = k + k 1 }
            = k + k 1
            : ~ i n 0
            ~ & < k ( vec_len [u] bytes ) >= # i ( vec_at [u] bytes k ) 48 { = n + * n 10 - # i ( vec_at [u] bytes k ) 48 = k + k 1 }
            * n PAGE_SIZE
        }
        F _ → 0
    }
}

// more pages of code than the decoder has slots for, run twice
@ test_code_pool Tally t → v {
    : i pages 3000
    : Machine m ( fresh 26 4000 )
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

// what the extensions add to the ways an instruction can stop
@ test_extensions Tally t → v {
    : i nop ( encode OP_ADDI 0 0 0 0 )
    // a misaligned atomic is an exception, not a slow access
    : ( Vec i ) ops ( vec4 OP_LR_W OP_SC_W OP_AMOADD_W OP_AMOSWAP_D )
    : ~ i k 0
    ~ < k 4 {
        : Machine a ( small ( vec4 ( encode ( vec_at [i] ops k ) 7 10 11 0 ) nop nop nop ) ( RX ) )
        ( reg_set a 10 + DATA 2 )
        ( eq t `misaligned atomic stops` ( machine_run a 10 ) STOP_TRAP )
        ( trap_is t `misaligned atomic` a ? == k 0 EXC_LOAD_MISALIGNED EXC_STORE_MISALIGNED + DATA 2 CODE )
        ( reg_set a 10 4096 )
        ( machine_run a 10 )
        // SC as well: the page is asked before the reservation
        ( trap_is t `atomic on no page` a ? == k 0 EXC_LOAD_PAGE EXC_STORE_PAGE 4096 CODE )
        = k + k 1
    }
    // an AMO needs a page it may write, even one that would not change it
    : Machine c ( small ( vec4 ( encode OP_AMOOR_W 7 10 0 0 ) nop nop nop ) ( RX ) )
    ( reg_set c 10 CODE )
    ( machine_run c 10 )
    ( trap_is t `AMO on a read-only page` c EXC_STORE_PAGE CODE CODE )

    // LR, then SC to the same place, to another, and twice
    : Machine d ( small ( vec4 ( encode OP_LR_D 6 10 0 0 ) ( encode OP_SC_D 7 12 11 0 ) ( encode OP_SC_D 8 12 11 0 ) ( encode OP_ECALL 0 0 0 0 ) ) ( RX ) )
    ( reg_set d 10 DATA ) ( reg_set d 11 5 ) ( reg_set d 12 DATA )
    ( machine_run d 10 )
    ( eq t `SC after LR succeeds` ( reg_get d 7 ) 0 )
    ( eq t `and stored` ( load_bytes d DATA 8 ) 5 )
    ( eq t `a second SC fails` ( reg_get d 8 ) 1 )
    ( reg_set d 12 + DATA 64 ) ( reg_pc_set d CODE )
    ( machine_run d 10 )
    ( eq t `SC elsewhere fails` ( reg_get d 7 ) 1 )
    ( eq t `and stores nothing` ( load_bytes d + DATA 64 8 ) 0 )

    // an AMO on a page that holds decoded code: the code changes with it
    : Machine e ( small ( vec4 ( encode OP_AMOSWAP_W 7 10 11 0 ) ( encode OP_ADDI 8 0 0 1 ) ( encode OP_ECALL 0 0 0 0 ) 0 ) ( RWX ) )
    ( reg_set e 10 + CODE 4 ) ( reg_set e 11 ( encode OP_ADDI 8 0 0 2 ) )
    ( machine_run e 10 )
    ( eq t `the instruction the AMO wrote` ( reg_get e 8 ) 2 )
    ( reg_set e 11 ( encode OP_ADDI 8 0 0 3 ) ) ( reg_pc_set e CODE )
    ( machine_run e 10 )
    ( eq t `and the next one` ( reg_get e 8 ) 3 )
    ( eq t `the AMO read the old one` ( reg_get e 7 ) ( encode OP_ADDI 8 0 0 2 ) )

    // floating point: a reserved rounding mode, fixed or current, is illegal
    : Machine f ( small ( vec4 ( encode_fp OP_FADD_D 1 2 3 0 7 ) nop nop nop ) ( RX ) )
    ( fcsr_set f << 5 5 )
    ( eq t `reserved current mode` ( machine_run f 10 ) STOP_TRAP )
    ( trap_is t `reserved current mode` f EXC_ILLEGAL ( encode_fp OP_FADD_D 1 2 3 0 7 ) CODE )
    ( fcsr_set f 0 )
    ( eq t `a sound one` ( machine_run f 4 ) STOP_LIMIT )
    : Machine g ( small ( vec4 ( encode_fp OP_FADD_D 1 2 3 0 5 ) nop nop nop ) ( RX ) )
    ( machine_run g 10 )
    ( eq t `reserved fixed mode` ( trap_cause g ) EXC_ILLEGAL )
    // the unit off: every one of its instructions, loads and CSRs included
    : ( Vec i ) off ( vec4 ( encode_fp OP_FADD_D 1 2 3 0 0 ) ( encode OP_FLD 1 10 0 0 ) ( encode OP_FSD 0 10 1 0 ) ( encode OP_CSRRS 7 0 0 3 ) )
    = k 0
    ~ < k 4 {
        : Machine h ( small ( vec4 ( vec_at [i] off k ) nop nop nop ) ( RX ) )
        ( reg_set h 10 DATA )
        ( hs . h hart H_FS 0 )
        ( machine_run h 10 )
        ( eq t `floating point switched off` ( trap_cause h ) EXC_ILLEGAL )
        ( hs . h hart H_FS 3 )
        ( eq t `and on` ( machine_run h 4 ) STOP_LIMIT )
        = k + k 1
    }

    // counters: a CSR read counts what retired before it, exactly
    : Machine q ( small ( vec4 nop nop ( encode OP_CSRRS 7 0 0 3074 ) ( encode OP_CSRRW 0 0 0 3074 ) ) ( RX ) )
    ( eq t `instret` ( machine_run q 3 ) STOP_LIMIT )
    ( eq t `instret counts` ( reg_get q 7 ) 2 )
    ( eq t `writing it is illegal` ( machine_run q 3 ) STOP_TRAP )
    ( eq t `writing it is illegal` ( trap_cause q ) EXC_ILLEGAL )
}

// a process reads only below the directories it was given
@ spelled Tally t s from s name s want → v { ( check t name ( string_eq ( spelled_out ( string_from from ) ( string_from name ) ) ( string_from want ) ) ) }

// what a guest's `name` leaves to look for in a directory; `no` for nothing
@ asks Tally t Root r s name s want → v {
    : String got ?? ( root_rest r ( string_from name ) ) { T x → x F _ → ( string_from `no` ) }
    ? ( string_eq got ( string_from want ) ) { ( check t name T ) ^ v } {}
    ( check t ( nurl_str_cat4 name ` leaves "` ( string_data got ) `"` ) F )
}

@ test_names Tally t → v {
    ( spelled t `/home/me/` `a/b` `/home/me/a/b/` )
    ( spelled t `/home/me/` `/a//b/` `/a/b/` )
    ( spelled t `/home/me/` `./a/../b/.` `/home/me/b/` )
    ( spelled t `/home/me/` `../../../..` `/` )
    ( spelled t `/home/me/` `` `/home/me/` )
    ( spelled t `/` `..a/...` `/..a/.../` )
    ( spelled t `/` `a\..\b` `/a\..\b/` )

    // /srv/data, which the guest may also call /home/me/data
    : Root r @ Root { ( string_from `/srv/data/` ) ( string_from `/home/me/data/` ) ( string_from `/home/me/` ) 0 0 }
    ( asks t r `data/x` `x` )
    ( asks t r `./data//x/../y/` `/x/../y/` )
    ( asks t r `/home/me/data/x` `x` )
    ( asks t r `/srv/data` `` )
    ( asks t r `/srv//./data/x` `x` )
    ( asks t r `../me/data/x` `x` )
    ( asks t r `../../srv/data/x` `x` )
    ( asks t r `/srv/other` `no` )
    ( asks t r `/srv/database` `no` )
    ( asks t r `/srv/data\x` `no` )
    ( asks t r `x` `no` )
    // through something outside, or out and in again
    ( asks t r `/srv/probe/../data/x` `no` )
    ( asks t r `probe/../data/x` `no` )
    ( asks t r `data/../data/x` `../data/x` )
    ( asks t r `/srv/data/x/../../data/x` `x/../../data/x` )
    ( asks t r `/srv/data/..` `..` )
    // the working directory lies in it
    : Root w @ Root { ( string_from `/home/` ) ( string_from `/home/` ) ( string_from `/home/me/` ) 0 0 }
    ( asks t w `x` `me/x` )
    ( asks t w `../you/x` `me/../you/x` )
    ( asks t w `../../home/x` `me/../../home/x` )
    : Root all @ Root { ( string_from `/` ) ( string_from `/` ) ( string_from `/home/me/` ) 0 0 }
    ( asks t all `x` `home/me/x` )
    ( asks t all `/etc/passwd` `/etc/passwd` )
    ( asks t all `/../etc/passwd` `/../etc/passwd` )
    ( asks t all `../../../../x` `home/me/../../../../x` )
}

// a path without links in it, from the root on
@ real String path → String { ^ ?? ( path_canonical ( path_new ( string_data path ) ) ) { T c → ( string_from ( path_str c ) ) F _ → ( string_clone path ) } }

@ test_files Tally t → v {
    : Proc p ( proc_new ( small ( vec4 ( encode OP_ECALL 0 0 0 0 ) 0 0 0 ) ( RX ) ) ( no_input ) ( half_taken ) )
    ( proc_deterministic p )
    ( mem_write . p m DATA ( slice_from_vec [u] ( bytes_from_str `tests/env/user/riscv_test.h` ) ) T )
    ( eq t `no directory, no file` ( call p 56 -100 DATA 0 ) -2 )
    ( check t `a directory that is not there` ! ( proc_allow_dir p `tests/nowhere` ) )
    ( check t `one that is` ( proc_allow_dir p `tests/env` ) )
    : i fd ( call p 56 -100 DATA 0 )
    ( eq t `below the directory` fd 3 )
    ( eq t `read` ( call p 63 fd + DATA 1024 10 ) 10 )
    ( eq t `its first bytes` ( load_bytes . p m + DATA 1024 2 ) 12079 )
    ( eq t `not for writing` ( call p 56 -100 DATA 1 ) -13 )
    ( eq t `relative to no descriptor` ( call p 56 77 DATA 0 ) -9 )
    ( eq t `relative to a file` ( call p 56 fd DATA 0 ) -20 )
    ( eq t `its status, relative to a file` ( call p 79 fd DATA + DATA 1024 ) -20 )
    ( eq t `closed` ( call p 57 fd 0 0 ) 0 )
    ( eq t `closed twice` ( call p 57 fd 0 0 ) -9 )
    ( mem_write . p m DATA ( slice_from_vec [u] ( bytes_from_str `tests/env/../run.sh` ) ) T )
    ( store_bytes . p m + DATA 19 1 0 )
    ( eq t `not beside it` ( call p 56 -100 DATA 0 ) -2 )

    // a link inside that leads outside, and one that stays
    : String dir ?? ( fs_tempdir `` `rv` ) { T d → ( real d ) F _ → { ( check t `a temporary directory` F ) ^ v } }
    : String here ( string_concat dir ( string_from `/inside` ) )
    : String out ( string_concat dir ( string_from `/out` ) )
    : String in ( string_concat dir ( string_from `/in` ) )
    : String away ?? ( fs_tempdir `` `rv` ) { T d → ( string_concat ( real d ) ( string_from `/secret` ) ) F _ → { ( check t `another directory` F ) ^ v } }
    ? ! & & & ( made t here `0123456789` ) ( made t away `secret` ) ( linked t `inside` in ) ( linked t ( string_data away ) out ) { ^ v } {}
    ( check t `another directory` ( proc_allow_dir p ( string_data dir ) ) )
    ( put_name p out )
    ( eq t `a link that leads outside` ( call p 56 -100 DATA 0 ) -2 )
    ( eq t `its status` ( call p 79 -100 DATA + DATA 512 ) -2 )
    ( put_name p in )
    : i a ( call p 56 -100 DATA 0 )
    ( eq t `a link that stays inside` a 3 )
    ( eq t `looks like what it leads to` ( call4 p 79 -100 DATA + DATA 512 256 ) 0 )
    ( eq t `a file` & ( load_bytes . p m + DATA 528 4 ) 61440 S_IFREG )
    ( eq t `and is no link` ( call4 p 78 -100 DATA + DATA 512 64 ) -22 )

    // a name outside that would lead inside is not looked up
    : String back ( string_concat away ( string_from `.back` ) )
    ? ! ( linked t ( string_data here ) back ) { ^ v } {}
    ( check t `it leads there` ?? ( fs_stat ( string_data back ) ) { T s2 → == . s2 size 10 F _ → F } )
    ( put_name p back )
    ( eq t `a link from outside` ( call p 56 -100 DATA 0 ) -2 )
    ( eq t `its status, too` ( call4 p 79 -100 DATA + DATA 512 0 ) -2 )
    ( put_name p ( string_concat dir ( string_from `/./nothing/..//inside` ) ) )
    ( eq t `the host still has to find every part` ( call p 56 -100 DATA 0 ) -2 )
    ( put_name p ( string_concat dir ( string_from `/.//inside` ) ) )
    ( eq t `the long way round` ( call p 57 ( call p 56 -100 DATA 0 ) 0 0 ) 0 )

    // A way out through a link and back in: whether the directory it passes
    // outside is there makes the difference for the host, and none for a guest.
    : String far ( path_dirname ( string_data away ) )
    : String probe ( string_concat far ( string_from `/probe` ) )
    : String home ( path_basename ( string_data dir ) )
    : String home_in ( string_concat home ( string_from `/inside` ) )
    : String detour ( string_concat ( string_from `/probe/../../` ) home_in )
    ? ! & & ( linked t ( string_data far ) ( string_concat dir ( string_from `/far` ) ) ) ( linked t ( string_data ( string_concat far detour ) ) ( string_concat dir ( string_from `/whole` ) ) ) ( linked t ( string_data ( string_concat ( string_concat ( string_from `../` ) ( path_basename ( string_data far ) ) ) detour ) ) ( string_concat dir ( string_from `/part` ) ) ) { ^ v } {}
    : [s ways [s | `/far/probe/../../` `/whole` `/part`]
    : ~ i there 0
    ~ < there 2 {
        ? == there 1 { ( check t `a directory outside` ?? ( dir_create_all ( string_data probe ) ) { T _ → T F _ → F } ) } {}
        ~ way ways {
            : ~ String full ( string_concat dir ( string_from way ) )
            ? ( string_ends_with full `/` ) { = full ( string_concat full home_in ) } {}
            ( check t `the host's answer depends on it` == ( string_eq ( real full ) here ) == there 1 )
            ( put_name p full )
            ( eq t `the guest's does not` ( call p 56 -100 DATA 0 ) -2 )
        }
        = there + there 1
    }

    // out by the name itself and back in, where all of it is there
    ( put_name p ( string_concat dir ( string_concat ( string_from `/../` ) home_in ) ) )
    ( eq t `out and in again` ( call p 56 -100 DATA 0 ) -2 )
    ( put_name p ( string_concat dir ( string_from `/..` ) ) )
    ( eq t `out` ( call4 p 79 -100 DATA + DATA 512 0 ) -2 )

    // Up from where a link leads is not up from the link. As text these leave
    // the directory; followed, they do not.
    : String down ( string_concat dir ( string_from `/down` ) )
    : String up ( string_concat down ( string_from `/../../inside` ) )
    ( check t `two levels` ?? ( dir_create_all ( string_data ( string_concat dir ( string_from `/c/d` ) ) ) ) { T _ → T F _ → F } )
    ? ! & & ( linked t `c/d` down ) ( linked t `down/../../inside` ( string_concat dir ( string_from `/up1` ) ) ) ( linked t ( string_data up ) ( string_concat dir ( string_from `/up2` ) ) ) { ^ v } {}
    : [s ups [s | `/down/../../inside` `/up1` `/up2`]
    ~ way ups {
        ( put_name p ( string_concat dir ( string_from way ) ) )
        ( eq t way ( call p 57 ( call p 56 -100 DATA 0 ) 0 0 ) 0 )
    }
    ( put_name p ( string_concat down ( string_concat ( string_from `/../../../` ) home_in ) ) )
    ( eq t `one level more` ( call p 56 -100 DATA 0 ) -2 )

    // links inside: one through another, relative and whole, and one to itself
    ? ! & & ( linked t `one/../in` ( string_concat dir ( string_from `/two` ) ) ) ( linked t `loop` ( string_concat dir ( string_from `/loop` ) ) ) ( linked t ( string_data in ) ( string_concat dir ( string_from `/three` ) ) ) { ^ v } {}
    ( put_name p ( string_concat dir ( string_from `/two` ) ) )
    ( eq t `through a directory that is not there` ( call p 56 -100 DATA 0 ) -2 )
    ( check t `now it is` ?? ( dir_create_all ( string_data ( string_concat dir ( string_from `/one` ) ) ) ) { T _ → T F _ → F } )
    ( eq t `a link to a link` ( call p 57 ( call p 56 -100 DATA 0 ) 0 0 ) 0 )
    ( put_name p ( string_concat dir ( string_from `/three` ) ) )
    ( eq t `by its whole name` ( call p 57 ( call p 56 -100 DATA 0 ) 0 0 ) 0 )
    ( put_name p ( string_concat dir ( string_from `/three/` ) ) )
    ( eq t `a file is no directory` ( call p 56 -100 DATA 0 ) -2 )
    ( put_name p ( string_concat dir ( string_from `/loop` ) ) )
    ( eq t `a link to itself` ( call p 56 -100 DATA 0 ) -2 )

    // given by a name whose `..` means one thing behind a link and another as
    // text: only the first counts
    : Proc q ( proc_new ( small ( vec4 ( encode OP_ECALL 0 0 0 0 ) 0 0 0 ) ( RX ) ) ( no_input ) ( half_taken ) )
    ( check t `a way through a link` ?? ( dir_create_all ( string_data ( string_concat dir ( string_from `/a/b` ) ) ) ) { T _ → T F _ → F } )
    : String deep ( string_concat dir ( string_from `/deep` ) )
    ? ! ( linked t `a/b` deep ) { ^ v } {}
    ( check t `leads to a` ( proc_allow_dir q ( string_data ( string_concat deep ( string_from `/..` ) ) ) ) )
    ( put_name q here )
    ( eq t `and gives no more` ( call q 56 -100 DATA 0 ) -2 )

    // what fstat says is the file's own, and as it is now
    ( eq t `fstat` ( call p 80 a + DATA 512 0 ) 0 )
    : FileStat st ?? ( fs_stat ( string_data here ) ) { T s1 → s1 F _ → ( _fs_stat_zero ) }
    ( eq t `the file's number` ( load_bytes . p m + DATA 520 8 ) . st ino )
    ( eq t `the file's size` ( load_bytes . p m + DATA 560 8 ) 10 )
    ? ! ( made t here `0123456789abcdef` ) { ^ v } {}
    ( call p 80 a + DATA 512 0 )
    ( eq t `the file has grown` ( load_bytes . p m + DATA 560 8 ) 16 )
    ( eq t `its new end` ( call p 62 a 0 2 ) 16 )

    // a name beside the directory that only another system would take for one
    // inside it
    : String odd ( string_concat dir ( string_from `\\x` ) )
    ? ! ( made t odd `secret` ) { ^ v } {}
    ( put_name p odd )
    ( eq t `a backslash is part of a name` ( call p 56 -100 DATA 0 ) -2 )

    // a mapping of it: a bad offset changes nothing, and it does not grow
    ( pset p P_MAP_MAX 8388608 )
    ( pset p P_MAP_TOP 8388608 )
    ( eq t `offset -1` ( map_file p DATA 4096 | MAP_FIXED 2 a -1 ) -22 )
    ( eq t `offset inside a page` ( map_file p DATA 4096 | MAP_FIXED 2 a 8 ) -22 )
    ( check t `the old mapping stays` ( mem_allows . p m DATA 4096 PG_W ) )
    ( pset p P_MAP_TOP 8388608 )
    ( eq t `not for writing to all` ( map_shared p 4096 a ) -13 )
    : i at ( map_file p 0 4096 2 a 0 )
    ( eq t `its bytes` ( load_bytes . p m + at 10 2 ) 25185 )
    ( eq t `it does not grow` ( call4 p 216 at 4096 8192 1 ) -12 )
    ( eq t `it shrinks` ( call4 p 216 at 4096 4096 1 ) at )
    ( eq t `a copy may be written to` ( call p 226 at 4096 3 ) 0 )
    : i seen ( map_file p 0 4096 1 a 0 )
    ( eq t `what others see may not` ( call p 226 seen 4096 3 ) -13 )
    ( eq t `only be read` ( call p 226 seen 4096 1 ) 0 )

    // another directory under the old one's name is not the one it was given
    : String aside ( string_concat dir ( string_from `.old` ) )
    ( check t `moved away` ?? ( fs_rename ( string_data dir ) ( string_data aside ) ) { T _ → T F _ → F } )
    ( check t `another in its place` ?? ( dir_create ( string_data dir ) ) { T _ → T F _ → F } )
    ? ! ( made t here `other` ) { ^ v } {}
    ( put_name p here )
    ( eq t `is not allowed` ( call p 56 -100 DATA 0 ) -2 )
}

// The host's files about processes. Only Linux has them.
@ test_process_files Tally t → v {
    ? ?? ( fs_stat `/proc/self/mem` ) { T _ → F F _ → T } { ^ v } {}
    : Proc p ( proc_new ( small ( vec4 ( encode OP_ECALL 0 0 0 0 ) 0 0 0 ) ( RX ) ) ( no_input ) ( half_taken ) )
    ( proc_deterministic p )
    ( pset p P_MAP_MAX 8388608 )
    ( pset p P_MAP_TOP 8388608 )
    // no grant opens them
    ( check t `everything there is` ( proc_allow_dir p `/` ) )
    ( put_name p ( string_from `/proc/self/mem` ) )
    ( eq t `is not the emulator's memory` ( call p 56 -100 DATA 0 ) -13 )
    ( eq t `nor what it says of it` ( call4 p 79 -100 DATA + DATA 512 0 ) -13 )
    ( put_name p ( string_from `/proc/self/statm` ) )
    ( eq t `nor any other file about a process` ( call p 56 -100 DATA 0 ) -13 )
    // One that got in all the same, by another way than /proc, is empty.
    : [s names [s | `/proc/self/mem` `/proc/self/maps`]
    ~ name names {
        : PFile f ?? ( pfile_open name PFILE_READ_NOWAIT ) { T x → x F _ → { ( check t name F ) continue } }
        ( vec_push [GFile] . p files @ GFile { FD_FILE @ ?PFile { T f } 0 } )
        : i fd - ( vec_len [GFile] . p files ) 1
        ( eq t name ( call p 63 fd DATA 64 ) 0 )
        ( eq t `at an address of the emulator's` ( call4 p 67 fd DATA 64 ( own_address ) ) 0 )
        : i at ( map_file p 0 4096 2 fd & ( own_address ) -4096 )
        ( check t `mapped, it is` > at 0 )
        ( check t `with nothing in it` ! ( mem_allows . p m at 1 PG_R ) )
    }
}

// A file that breaks off: the host opens a directory for reading and then does
// not read it.
@ test_read_error Tally t → v {
    : PFile broken ?? ( pfile_open `tests/env` PFILE_READ_NOWAIT ) { T f → f F _ → { ^ v } }
    : Proc p ( proc_new ( small ( vec4 ( encode OP_ECALL 0 0 0 0 ) ( encode OP_LD 5 10 0 0 ) 0 0 ) ( RX ) ) ( no_input ) ( half_taken ) )
    ( proc_deterministic p )
    ( pset p P_MAP_MAX 8388608 )
    ( pset p P_MAP_TOP 8388608 )
    ( vec_push [GFile] . p files @ GFile { FD_FILE @ ?PFile { T broken } 0 } )
    : i fd - ( vec_len [GFile] . p files ) 1
    ( eq t `read` ( call p 63 fd DATA 64 ) -5 )
    : i at ( map_file p 0 4096 2 fd 0 )
    ( check t `mapped` > at 0 )
    ( check t `it is not to be touched` ! ( mem_allows . p m at 1 PG_R ) )
    ( eq t `permissions change nothing` ( call p 226 at 4096 3 ) 0 )
    ( check t `about that` ! ( mem_allows . p m at 1 PG_R ) )
    ( reg_set . p m 10 at )
    ( reg_pc_set . p m + CODE 4 )
    ( eq t `a load there` ( machine_run . p m 1 ) STOP_TRAP )
    ( trap_is t `a load there` . p m EXC_LOAD_PAGE at + CODE 4 )
    ( check t `and it is taken` != ( map_at p at 0 ) at )
    // over memory of its own: that is gone, as Linux has it
    ( eq t `in a place of the program's choice` ( map_file p DATA 4096 | MAP_FIXED 2 fd 0 ) DATA )
    ( check t `nothing to touch there either` ! ( mem_allows . p m DATA 1 PG_R ) )
    ( eq t `until it is mapped anew` ( map_at p DATA | MAP_FIXED 0 ) DATA )
    ( eq t `with zeros` ( load_bytes . p m DATA 8 ) 0 )
}

// where the emulator has something of its own
@ own_address → i {
    : String maps ?? ( read_file `/proc/self/maps` ) { T x → x F _ → { ^ 4096 } }
    ^ ( hex_of ( vec_at [String] ( string_split maps `-` ) 0 ) )
}

@ hex_of String t → i {
    : ( Slice u ) c ( slice_of_str ( string_data t ) )
    : i n ( slice_len [u] c )
    : ~ i x 0
    : ~ i k 0
    ~ < k n {
        : i d # i ( slice_byte c k )
        = x + * x 16 ? >= d 97 - d 87 - d 48
        = k + k 1
    }
    ^ x
}

// Make a file, or a link; a test that could not is a failed one.
@ made Tally t String name s text → b {
    : b ok ?? ( write_file ( string_data name ) text ) { T _ → T F _ → F }
    ( check t `a file for the test` ok )
    ^ ok
}

@ linked Tally t s to String name → b {
    : b ok ?? ( fs_symlink to ( string_data name ) ) { T _ → T F _ → F }
    ( check t `a link for the test` ok )
    ^ ok
}

// mmap with PROT_READ
@ map_file Proc p i va i len i flags i fd i off → i {
    ( reg_set . p m 14 fd )
    ( reg_set . p m 15 off )
    ^ ( call4 p 222 va len 1 flags )
}

// a page of nothing at or, without MAP_FIXED, about `va`
@ map_at Proc p i va i flags → i {
    ( reg_set . p m 14 -1 )
    ( reg_set . p m 15 0 )
    ^ ( call4 p 222 va 4096 3 | flags | 2 MAP_ANONYMOUS )
}

// mmap with PROT_READ and PROT_WRITE, MAP_SHARED
@ map_shared Proc p i len i fd → i {
    ( reg_set . p m 14 fd )
    ( reg_set . p m 15 0 )
    ( reg_set . p m 13 1 )
    ^ ( call p 222 0 len 3 )
}

@ call4 Proc p i nr i a i c i d i e → i {
    ( reg_set . p m 13 e )
    ^ ( call p nr a c d )
}

// a path, with its zero, at DATA
@ put_name Proc p String name → v {
    ( mem_write . p m DATA ( slice_from_vec [u] ( bytes_from_str ( string_data name ) ) ) T )
    ( store_bytes . p m + DATA ( string_len name ) 1 0 )
}

// what a process reads comes from its embedder
@ test_input Tally t → v {
    : ( Rc ( Vec i ) ) asked ( rc_new [( Vec i )] ( vec_new [i] ) )
    : ( Rc ( Vec i ) ) seen ( rc_clone [( Vec i )] asked )
    : Proc p ( proc_new ( small ( vec4 ( encode OP_ECALL 0 0 0 0 ) 0 0 0 ) ( RX ) )
    \ i n ( Vec u ) out → i {
        ( vec_push [i] ( rc_get [( Vec i )] asked ) n )
        ? > ( vec_len [i] ( rc_get [( Vec i )] asked ) ) 1 { ^ -11 } {}
        ( vec_push [u] out # u 88 )
        ^ 1
    }
    ( half_taken ) )
    ( proc_deterministic p )
    ( eq t `nowhere to put it` ( call p 63 0 8 100 ) -14 )
    ( eq t `nobody was asked` ( vec_len [i] ( rc_get [( Vec i )] seen ) ) 0 )
    ( eq t `one byte` ( call p 63 0 + DATA 4090 100 ) 1 )
    ( eq t `as much as there is room for` ( vec_at [i] ( rc_get [( Vec i )] seen ) 0 ) 6 )
    ( eq t `the byte` ( load_bytes . p m + DATA 4090 1 ) 88 )
    ( eq t `an error is not the end` ( call p 63 0 DATA 100 ) -11 )
}

// sleeping until a time that has passed is no sleep at all
@ test_sleep Tally t → v {
    : i t0 ( monotonic_ns )
    : Proc p ( proc_new ( small ( vec4 ( encode OP_ECALL 0 0 0 0 ) 0 0 0 ) ( RX ) ) ( no_input ) ( half_taken ) )
    ( store_bytes . p m DATA 8 1000 )
    ( store_bytes . p m + DATA 8 8 0 )
    ( eq t `until 1970` ( call p 115 0 1 DATA ) 0 )
    // ten milliseconds from now
    : i then + ( nurl_realtime_ns ) 10000000
    ( store_bytes . p m DATA 8 / then 1000000000 )
    ( store_bytes . p m + DATA 8 8 % then 1000000000 )
    ( eq t `until soon` ( call p 115 0 1 DATA ) 0 )
    : i took - ( monotonic_ns ) t0
    ( check t `it slept that long` & >= took 9000000 < took 5000000000 )
    ( store_bytes . p m + DATA 8 8 1000000000 )
    ( eq t `no such time` ( call p 115 0 0 DATA ) -22 )
    // clocks that are not there, and one that stands still in a sleep
    ( store_bytes . p m + DATA 8 8 0 )
    ( eq t `sleep by CLOCK_SGI_CYCLE` ( call p 115 10 1 DATA ) -22 )
    ( eq t `read CLOCK_SGI_CYCLE` ( call p 113 10 DATA 0 ) -22 )
    ( eq t `sleep by the process's own time` ( call p 115 2 1 DATA ) -95 )
    ( eq t `read it` ( call p 113 2 DATA 0 ) 0 )
    // a process that is a moment old, and asleep for most of it
    ( store_bytes . p m DATA 8 0 )
    ( store_bytes . p m + DATA 8 8 30000000 )
    ( eq t `thirty milliseconds` ( call p 101 DATA 0 0 ) 0 )
    : i awake ( clock_ns p 2 )
    ( check t `sleep is not the process's time` & > awake 0 < awake - ( monotonic_ns ) + ( pst p P_SINCE ) 30000000 )
    ( check t `which began with it` < ( clock_ns p 2 ) - ( monotonic_ns ) t0 )

    // nor is waiting for input
    : Proc q ( proc_new ( small ( vec4 ( encode OP_ECALL 0 0 0 0 ) 0 0 0 ) ( RX ) ) \ i n ( Vec u ) out → i { ( sleep_ms 30 ) ^ 0 } ( half_taken ) )
    ( eq t `the end, after a while` ( call q 63 0 DATA 100 ) 0 )
    : i busy ( clock_ns q 3 )
    ( check t `waiting is not the process's time` < busy - ( monotonic_ns ) + ( pst q P_SINCE ) 29000000 )

    // one that is to be repeatable does not wait, and its clock is its own
    : Proc r ( proc_new ( small ( vec4 ( encode OP_ECALL 0 0 0 0 ) 0 0 0 ) ( RX ) ) ( no_input ) ( half_taken ) )
    ( proc_deterministic r )
    ( store_bytes . r m DATA 8 1000 )
    : i before ( monotonic_ns )
    ( eq t `a quarter of an hour` ( call r 101 DATA 0 0 ) 0 )
    ( check t `passes at once` < - ( monotonic_ns ) before 5000000000 )
    ( eq t `by its clock, too` ( clock_ns r 0 ) ( machine_retired . r m ) )
}

// mremap: what grows is one mapping, and a guard page stays one
@ test_grow Tally t → v {
    : Proc p ( proc_new ( small ( vec4 ( encode OP_ECALL 0 0 0 0 ) 0 0 0 ) ( RX ) ) ( no_input ) ( half_taken ) )
    ( proc_deterministic p )
    ( pset p P_MAP_MAX 8388608 )
    ( pset p P_MAP_TOP 8388608 )
    ( reg_set . p m 14 -1 )
    ( reg_set . p m 15 0 )
    : i at ( call4 p 222 0 8192 3 34 )
    ( check t `two pages` > at 0 )
    ( eq t `the second is a guard` ( call p 226 + at 4096 4096 0 ) 0 )
    ( eq t `they do not grow together` ( call4 p 216 at 8192 12288 1 ) -14 )
    ( check t `the guard stays` ! ( mem_allows . p m + at 4096 1 PG_R ) )
    ( store_bytes . p m at 8 4711 )
    // the guard is in the way of the first
    : i to ( call4 p 216 at 4096 8192 1 )
    ( check t `the first moves` & > to 0 != to at )
    ( eq t `with what it holds` ( load_bytes . p m to 8 ) 4711 )
    ( check t `and may be written to throughout` ( mem_allows . p m to 8192 PG_W ) )
    ( check t `its old place is free` ! ( mem_allows . p m at 1 PG_MAP ) )

    // a shared mapping right behind a private one is another mapping
    ( eq t `private` ( call4 p 222 4194304 4096 3 50 ) 4194304 )
    ( eq t `shared` ( call4 p 222 4198400 4096 3 49 ) 4198400 )
    ( eq t `not one` ( call4 p 216 4194304 8192 12288 1 ) -14 )
    ( eq t `the shared one does not grow` ( call4 p 216 4198400 4096 8192 1 ) -12 )
    ( eq t `another shared one` ( call4 p 222 4202496 4096 3 49 ) 4202496 )
    ( eq t `nor do two` ( call4 p 216 4198400 8192 12288 1 ) -12 )
    ( check t `they are still there` ( mem_allows . p m 4198400 8192 PG_W ) )

    // the machine may hold 64 pages: what moves is counted once
    : i big ( call4 p 222 0 163840 3 34 )
    ( check t `forty pages` > big 0 )
    ( store_bytes . p m big 8 4713 )
    ( store_bytes . p m + big 159744 8 4714 )
    ( eq t `in the way of their growing` ( call4 p 222 + big 163840 4096 3 50 ) + big 163840 )
    ( eq t `more than there may be` ( call4 p 216 big 163840 262144 1 ) -12 )
    ( eq t `and they are where they were` ( load_bytes . p m big 8 ) 4713 )
    ( eq t `without rights` ( call p 226 big 163840 0 ) 0 )
    : i moved ( call4 p 216 big 163840 184320 1 )
    ( check t `five more fit` & > moved 0 != moved big )
    ( check t `without rights there, too` ! ( mem_allows . p m moved 1 PG_R ) )
    ( eq t `until they are given` ( call p 226 moved 184320 1 ) 0 )
    ( eq t `their first word` ( load_bytes . p m moved 8 ) 4713 )
    ( eq t `their last` ( load_bytes . p m + moved 159744 8 ) 4714 )
    ( eq t `what is new` ( load_bytes . p m + moved 163840 8 ) 0 )
    ( check t `nothing stays behind` ! ( mem_allows . p m big 1 PG_MAP ) )
    ( eq t `take them away` ( call p 215 moved 184320 0 ) 0 )
    ( eq t `and what was in the way` ( call p 215 + big 163840 4096 0 ) 0 )
    ( eq t `the most one call moves` ( once 2147479553 ) 2147479552 )

    // more pages than there may be: what was in their place stays
    ( store_bytes . p m DATA 8 4712 )
    ( eq t `too many pages` ( call4 p 222 DATA 1048576 3 50 ) -12 )
    ( eq t `cost nothing` ( load_bytes . p m DATA 8 ) 4712 )
    ( eq t `few enough` ( call4 p 222 DATA 8192 3 50 ) DATA )
    ( eq t `are new` ( load_bytes . p m DATA 8 ) 0 )
}

// what Linux answers to calls a program has a reason to make, or to get wrong
@ test_rules Tally t → v {
    : Proc p ( proc_new ( small ( vec4 ( encode OP_ECALL 0 0 0 0 ) 0 0 0 ) ( RX ) ) ( no_input ) ( half_taken ) )
    ( proc_deterministic p )
    ( pset p P_MAP_MAX 8388608 )
    ( pset p P_MAP_TOP 8388608 )
    ( eq t `the time to nowhere` ( call p 113 1 0 0 ) -14 )
    ( eq t `the resolution to nowhere` ( call p 114 1 0 0 ) 0 )
    ( eq t `clock_gettime to memory that is not there` ( call p 113 1 8 0 ) -14 )

    // processes and threads that are not there
    ( eq t `tgkill in another group` ( call p 131 2 1 15 ) -3 )
    ( eq t `tgkill of another thread` ( call p 131 1 2 15 ) -3 )
    ( eq t `tgkill of thread 0` ( call p 131 1 0 15 ) -22 )
    ( eq t `the processors of another` ( call p 123 7 8 DATA ) -3 )
    ( eq t `its own` ( call p 123 0 8 DATA ) 8 )

    // limits are told and not moved
    ( eq t `the limits of another` ( call4 p 261 7 7 0 DATA ) -3 )
    ( eq t `descriptors` ( call4 p 261 0 7 0 DATA ) 0 )
    ( eq t `as many as there may be` ( load_bytes . p m DATA 8 ) FD_MAX )
    ( eq t `the same again` ( call4 p 261 0 7 DATA 0 ) 0 )
    ( store_bytes . p m DATA 8 3 )
    ( eq t `fewer` ( call4 p 261 0 7 DATA 0 ) -1 )
    ( eq t `a limit there is not` ( call4 p 261 0 16 0 DATA ) -22 )

    // sigaction and sigprocmask are remembered
    ( store_bytes . p m DATA 8 1 )
    ( store_bytes . p m + DATA 8 8 268435456 )
    ( store_bytes . p m + DATA 16 8 0 )
    ( eq t `ignore SIGTERM` ( call4 p 134 15 DATA 0 8 ) 0 )
    ( eq t `ask for it` ( call4 p 134 15 0 + DATA 64 8 ) 0 )
    ( eq t `it is ignored` ( load_bytes . p m + DATA 64 8 ) 1 )
    ( eq t `with its flags` ( load_bytes . p m + DATA 72 8 ) 268435456 )
    ( store_bytes . p m + DATA 16 8 -1 )
    ( call4 p 134 14 DATA 0 8 )
    ( call4 p 134 14 0 + DATA 64 8 )
    ( eq t `a mask without SIGKILL and SIGSTOP` ( load_bytes . p m + DATA 80 8 ) -262401 )
    ( eq t `SIGTERM to itself` ( call p 129 0 15 0 ) 0 )
    ( check t `passes by, ignored` == ( pst p P_DONE ) 0 )
    ( eq t `nobody handles SIGKILL` ( call4 p 134 9 DATA 0 8 ) -22 )
    ( eq t `a set of another size` ( call4 p 134 15 DATA 0 16 ) -22 )
    ( store_bytes . p m DATA 8 16640 )
    ( eq t `block SIGKILL and SIGTERM` ( call4 p 135 0 DATA 0 8 ) 0 )
    ( eq t `ask for that` ( call4 p 135 0 0 + DATA 64 8 ) 0 )
    ( eq t `SIGTERM is` ( load_bytes . p m + DATA 64 8 ) 16384 )
    ( eq t `in no way there is` ( call4 p 135 3 DATA 0 8 ) -22 )

    // memory given up reads as zeros, and stays
    ( store_bytes . p m DATA 8 4711 )
    ( eq t `MADV_FREE` ( call p 233 DATA 4096 8 ) 0 )
    ( eq t `MADV_DONTNEED` ( call p 233 DATA 100 4 ) 0 )
    ( eq t `zeros` ( load_bytes . p m DATA 8 ) 0 )
    ( check t `to be written to` ( mem_allows . p m DATA 4096 PG_W ) )
    ( eq t `what is not there` ( call p 233 4194304 4096 4 ) -12 )

    // of a private page and a shared one behind it, the private one
    ( eq t `private` ( call4 p 222 4194304 4096 3 50 ) 4194304 )
    ( eq t `shared` ( call4 p 222 4198400 4096 3 49 ) 4198400 )
    ( store_bytes . p m 4194304 8 1 )
    ( store_bytes . p m 4198400 8 2 )
    ( eq t `MADV_DONTNEED for both` ( call p 233 4194304 8192 4 ) 0 )
    ( eq t `the private one is empty` ( load_bytes . p m 4194304 8 ) 0 )
    ( eq t `the shared one is not` ( load_bytes . p m 4198400 8 ) 2 )
    ( store_bytes . p m DATA 8 0 )

    // waiting on a word
    ( eq t `it is another` ( call4 p 98 DATA 0 7 0 ) -11 )
    ( eq t `it is that` ( call4 p 98 DATA 0 0 0 ) 0 )
    ( store_bytes . p m + DATA 72 8 0 )
    ( store_bytes . p m + DATA 64 8 0 )
    ( eq t `with a time` ( call4 p 98 DATA 0 0 + DATA 64 ) -110 )
    ( reg_set . p m 15 4294967295 )
    ( eq t `until a time` ( call4 p 98 DATA 137 0 + DATA 64 ) -110 )
    ( reg_set . p m 15 0 )
    ( eq t `for no waking at all` ( call4 p 98 DATA 137 0 + DATA 64 ) -22 )
    ( eq t `nor does that wake anybody` ( call4 p 98 DATA 138 1 0 ) -22 )
    ( reg_set . p m 15 4294967295 )
    ( eq t `nobody waits for any` ( call4 p 98 DATA 138 1 0 ) 0 )
    ( eq t `on a word that is none` ( call4 p 98 + DATA 1 138 1 0 ) -22 )
    ( eq t `in either call` ( call4 p 98 + DATA 1 129 1 0 ) -22 )
    ( eq t `half a word` ( call4 p 98 + DATA 2 0 0 0 ) -22 )
    ( eq t `a lock of another kind` ( call4 p 98 DATA 6 0 0 ) -38 )
    ( eq t `a flag there is not` ( call4 p 98 DATA 1153 1 0 ) -38 )
    ( eq t `a time of day for a wake` ( call4 p 98 DATA 385 1 0 ) -38 )
    ( eq t `for a wait that lasts so long` ( call4 p 98 DATA 384 0 0 ) -38 )
    ( eq t `a time out of reach comes first` ( call4 p 98 DATA 0 7 8 ) -14 )
    ( store_bytes . p m + DATA 72 8 1000000000 )
    ( eq t `so does one that is none` ( call4 p 98 + DATA 1 0 7 + DATA 64 ) -22 )
    ( eq t `a word that is nowhere, for others` ( call4 p 98 8 1 1 0 ) -14 )
    ( eq t `for this process alone` ( call4 p 98 8 129 1 0 ) 0 )
    ( eq t `outside the address space` ( call4 p 98 -4 129 1 0 ) -14 )
    // to other words
    ( reg_set . p m 14 + DATA 4 )
    ( reg_set . p m 15 1 )
    ( eq t `nobody moves` ( call4 p 98 DATA 131 1 1 ) 0 )
    ( eq t `nor if the word is another` ( call4 p 98 DATA 132 1 1 ) -11 )
    ( reg_set . p m 15 0 )
    ( eq t `or the same` ( call4 p 98 DATA 132 1 1 ) 0 )
    ( eq t `fewer than none` ( call4 p 98 DATA 131 1 -1 ) -22 )
    ( reg_set . p m 14 + DATA 6 )
    ( eq t `to half a word` ( call4 p 98 DATA 131 1 1 ) -22 )

    // flags that mean something else
    ( eq t `neither shared nor private` ( call4 p 222 0 4096 3 32 ) -22 )
    ( eq t `mremap to an address` ( call4 p 216 DATA 4096 8192 3 ) -22 )
    ( eq t `getrandom` ( call p 278 DATA 8 0 ) 8 )
    ( eq t `with flags there are not` ( call p 278 DATA 8 64 ) -22 )
    ( eq t `with two that exclude each other` ( call p 278 DATA 8 6 ) -22 )
    // a piece of negative length is found before anything is written
    ( store_bytes . p m DATA 8 DATA )
    ( store_bytes . p m + DATA 8 8 1 )
    ( store_bytes . p m + DATA 16 8 DATA )
    ( store_bytes . p m + DATA 24 8 -1 )
    ( eq t `writev of less than nothing` ( call p 66 1 DATA 2 ) -22 )
}

// The bounds raw.nu keeps by itself, whatever it is asked for
@ test_bounds Tally t → v {
    : Win w ( win_new_shared 16 )
    // a count whose size in bytes wraps to that of one view
    : Views v ( views_new 268435457 )
    // (the host may have no room, and may refuse a view for reasons of its own:
    // that the count was cut is what the reservation says)
    ? ( views_ok v ) { ( eq t `as many views as there may be` ( views_reserved v ) * VIEWS_MOST VIEW_STRIDE ) } {}
    ( check t `no view that is not there` ! ( view_map v 100 0 4096 w 0 3 ) )
    ( check t `none before the first` ! ( view_map v -1 0 4096 w 0 3 ) )
    ( check t `nothing past a view's end` ! ( view_map v 0 274877902848 8192 w 0 3 ) )
    ( check t `nothing past the window` ! ( view_map v 0 0 8192 w 61440 3 ) )
    // (only a guarded window has pages to protect, and not every host has those)
    : Win g ( win_new 16 )
    ( check t `no pages past the window` | ! ( win_guarded g ) ! ( win_protect g 65536 4096 3 ) )
    ( win_st8 w 65528 -1 )
    ( eq t `the window's last word` ( win_ld8s w 65528 ) -1 )
    ( win_st1 w 65536 7 )
    ( eq t `an offset past the end is masked` ( win_ld1u w 0 ) 7 )
    : ( Vec u ) out ( vec_new [u] )
    ( win_read w 65532 100 out )
    ( win_read w -1 100 out )
    ( win_read w 0 -1 out )
    ( eq t `a range is cut at the end` ( vec_len [u] out ) 4 )
    : ( @ i i ( Vec u ) ) input ( host_input )
    ( eq t `less than nothing is not read` ( input -5 out ) 0 )
}

// LR reserves, and something comes between it and SC
@ test_reservation Tally t → v {
    : ( Vec i ) prog ( vec4 ( encode OP_LR_D 5 11 0 0 ) ( encode OP_ECALL 0 0 0 0 ) ( encode OP_SC_D 6 11 5 0 ) ( encode OP_EBREAK 0 0 0 0 ) )
    : Proc p ( proc_new ( small prog ( RX ) ) ( no_input ) ( half_taken ) )
    ( proc_deterministic p )
    ( reg_set . p m 11 DATA )
    ( reg_set . p m 17 178 )
    ( proc_run p 10 )
    ( eq t `a system call ends it` ( reg_get . p m 6 ) 1 )
    // the one that ends the process, too
    ( reg_pc_set . p m CODE )
    ( reg_set . p m 17 93 )
    ( proc_run p 10 )
    ( check t `so does the last` == ( hg . . p m hart H_RES ) -1 )
    ( eq t `and closes the files` ( vec_len [GFile] . p files ) 0 )

    // another page in the place of the one it was made on
    : Machine m ( small ( vec4 ( encode OP_LR_D 5 11 0 0 ) ( encode OP_SC_D 6 11 5 0 ) ( encode OP_EBREAK 0 0 0 0 ) 0 ) ( RX ) )
    ( reg_set m 11 DATA )
    ( machine_run m 1 )
    ( mem_unmap m DATA 4096 )
    ( mem_map m DATA 4096 | PG_R PG_W )
    ( machine_run m 1 )
    ( eq t `so does another page` ( reg_get m 6 ) 1 )
    ( reg_pc_set m CODE )
    ( machine_run m 1 )
    ( mem_map m DATA 4096 | PG_R PG_W )
    ( machine_run m 1 )
    ( eq t `mapped over it, too` ( reg_get m 6 ) 1 )
    ( reg_pc_set m CODE )
    ( machine_run m 2 )
    ( eq t `nothing between leaves it` ( reg_get m 6 ) 0 )
}

// The search for room against one that looks at every page, while pages come
// and go in a machine of 65536.
@ test_room Tally t → v {
    : Machine m ( machine_new 28 65536 )
    : Rng r ( rng_seed 7 )
    : ~ i wrong 0
    : ~ i found 0
    : ~ i round 0
    ~ < round 3000 {
        // most of it one scattered page after the other, some of it wide
        : i n ? == & ( rng_next r ) 7 0 + 1 & ( rng_next r ) 4095 + 1 & ( rng_next r ) 3
        : i at & ( rng_next r ) 65535
        : i len << ? > + at n 65536 - 65536 at n PAGE_LOG2
        ? < & ( rng_next r ) 15 ? < & round 1023 700 13 4 { ( mem_map m << at PAGE_LOG2 len PG_R ) } { ( mem_unmap m << at PAGE_LOG2 len ) }
        : i low & ( rng_next r ) 16383
        : i high - 65536 & ( rng_next r ) 16383
        : i want + 1 ? == & ( rng_next r ) 1 0 & ( rng_next r ) 16383 & ( rng_next r ) 63
        : i got ( room_find m low high want )
        ? != got ( room_plain m low high want ) { = wrong + wrong 1 } {}
        ? >= got 0 { = found + found 1 } {}
        = round + round 1
    }
    ( eq t `searches with another answer` wrong 0 )
    ( check t ( nurl_str_cat `some with room, some without: ` ( nurl_str_int found ) ) & > found 1000 < found 2500 )
    // all of it at once, and all of it back
    ( check t `nothing is left` & ( mem_unmap m 0 268435456 ) == ( ctl m M_MAPPED ) 0 )
    ( eq t `so there is room for all` ( room_find m 0 65536 65536 ) 0 )
}

@ room_plain Machine m i low i high i n → i {
    : ~ i run 0
    : ~ i pg - high 1
    ~ >= pg low {
        = run ? == & ( cg . m pages pg ) PG_MAP 0 + run 1 0
        ? == run n { ^ pg } {}
        = pg - pg 1
    }
    ^ -1
}

// system calls with arguments made to break them
@ test_calls Tally t → v {
    : Proc p ( proc_new ( small ( vec4 ( encode OP_ECALL 0 0 0 0 ) 0 0 0 ) ( RX ) ) ( no_input ) ( half_taken ) )
    ( proc_deterministic p )
    ( pset p P_BRK + DATA 8192 )
    ( pset p P_BRK_MIN + DATA 8192 )
    ( eq t `brk past everything` ( call p 214 9223372036854775807 0 0 ) + DATA 8192 )
    ( eq t `brk grows after that` ( call p 214 + DATA 12000 0 0 ) + DATA 12000 )
    ( eq t `writev to no descriptor` ( call p 66 99 0 0 ) -9 )
    ( eq t `write from nowhere` ( call p 64 1 8 8 ) -14 )
    ( eq t `write of a negative length` ( call p 64 1 DATA -1 ) -14 )
    ( eq t `write of nothing` ( call p 64 1 DATA 0 ) 0 )
    ( eq t `as much as the host took` ( call p 64 1 DATA 100 ) 50 )
    ( eq t `the host's error` ( call p 64 2 DATA 100 ) -5 )
    ( eq t `a signal to somebody else` ( call p 129 2 15 0 ) -3 )
    ( eq t `a signal there is not` ( call p 129 1 65 0 ) -22 )
    ( eq t `SIGCHLD to itself` ( call p 129 1 17 0 ) 0 )
    ( check t `passes by` == ( pst p P_DONE ) 0 )
    ( call p 131 1 1 6 )
    ( check t `SIGABRT ends it` & == ( pst p P_DONE ) 1 == ( pst p P_SIGNAL ) 6 )
    ( pset p P_DONE 0 )
    ( eq t `a call nobody knows` ( call p 9999 0 0 0 ) -38 )
}

// an output that takes half of what it is given, and nothing on descriptor 2
@ half_taken → ( @ i i ( Vec u ) ) { ^ \ i fd ( Vec u ) bytes → i { ? == fd 2 -5 / ( vec_len [u] bytes ) 2 } }

@ no_input → ( @ i i ( Vec u ) ) { ^ \ i n ( Vec u ) out → i { 0 } }

@ call Proc p i nr i a i c i d → i {
    ( reg_set . p m 17 nr ) ( reg_set . p m 10 a ) ( reg_set . p m 11 c ) ( reg_set . p m 12 d )
    ( proc_syscall p )
    ^ ( reg_get . p m 10 )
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
    : Machine m ( fresh 30 1024 )
    ^ ?? ( elf_load m ( slice_from_vec [u] file ) 0 ) { T _ → T F e → F }
}

// 0 when a process with n arguments starts from the file
@ started ( Vec u ) file i n → i {
    : Proc p ( proc_new ( fresh 30 4096 ) ( no_input ) ( half_taken ) )
    ( proc_deterministic p )
    : ( Vec String ) argv ( vec_new [String] )
    : ~ i k 0
    ~ < k n { ( vec_push [String] argv ( string_from `argument` ) ) = k + k 1 }
    ^ ?? ( proc_load p ( slice_from_vec [u] file ) argv ( vec_new [String] ) ) { T _ → 0 F _ → 1 }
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
    // a position-independent file, whose addresses the base is added to
    : ( Vec u ) pie ( with_segment 0 -4096 100 100 )
    ( vec_put [u] pie 16 3 )
    : Machine low ( fresh 32 1024 )
    ( check t `address that wraps with the base` ! ?? ( elf_load low ( slice_from_vec [u] pie ) 1073741824 ) { T _ → T F e → F } )
    ( eq t `and nothing is mapped` ( ctl low M_MAPPED ) 0 )
    // a segment of half the address space is refused before anybody counts
    // its pages
    : i bits ? ( host_reserves ) 38 30
    : Machine wide ( fresh bits 4 )
    : ( Vec u ) huge ( with_segment 0 0 0 << 1 & - bits 1 63 )
    ( check t `more pages than anybody could count` ! ?? ( elf_load wide ( slice_from_vec [u] huge ) 0 ) { T _ → T F e → F } )
    ( check t `a machine that refused a file takes another` ?? ( elf_load wide ( slice_from_vec [u] ( with_segment 0 CODE 120 120 ) ) 0 ) { T _ → T F e → F } )
    // where it starts has to be an address too
    : ( Vec u ) astray ( with_segment 0 CODE 120 120 )
    ( vec_put [u] astray 31 255 )
    ( check t `a start outside the address space` ! ( loads astray ) )
    // the process around it
    : ( Vec u ) sound ( with_segment 0 CODE 120 120 )
    ( eq t `a process starts` ( started sound 1 ) 0 )
    ( eq t `more arguments than fit` ( started sound 300000 ) 1 )
    ( eq t `a segment where the stack goes` ( started ( with_segment 0 1069547520 120 120 ) 1 ) 1 )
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

    // a refused file leaves the machine as it was
    : Machine m ( fresh 30 1024 )
    : ( Vec u ) half ( with_segment 0 CODE 120 120 )
    // a second segment that lies outside the file
    ( vec_put [u] half 56 # u 2 )
    ( bytes_push_u32_le half # u32 1 ) ( bytes_push_u32_le half # u32 5 )
    ( bytes_push_u64_le half # u64 4096 ) ( bytes_push_u64_le half # u64 DATA ) ( bytes_push_u64_le half # u64 DATA )
    ( bytes_push_u64_le half # u64 8 ) ( bytes_push_u64_le half # u64 8 ) ( bytes_push_u64_le half # u64 4096 )
    ( check t `the second segment is refused` ?? ( elf_load m ( slice_from_vec [u] half ) 0 ) { T _ → F F e → T } )
    ( eq t `and the first is taken back` ( ctl m M_MAPPED ) 0 )
    ( check t `then a sound file loads` ?? ( elf_load m ( slice_from_vec [u] whole ) 0 ) { T _ → T F e → F } )
    ( check t `but not on top of another` ?? ( elf_load m ( slice_from_vec [u] whole ) 0 ) { T _ → F F e → T } )
    // more program headers than fit in a page
    : ( Vec u ) many ( header )
    ( vec_put [u] many 56 # u 74 )
    : ~ i h 0
    ~ < h 74 {
        ( bytes_push_u32_le many # u32 1 ) ( bytes_push_u32_le many # u32 5 )
        ( bytes_push_u64_le many # u64 0 ) ( bytes_push_u64_le many # u64 CODE ) ( bytes_push_u64_le many # u64 CODE )
        ( bytes_push_u64_le many # u64 0 ) ( bytes_push_u64_le many # u64 4096 ) ( bytes_push_u64_le many # u64 4096 )
        = h + h 1
    }
    ( check t `more headers than a page holds` ! ( loads many ) )
}

@ main → i {
    : Tally t @ Tally { ( vec_zeroed [i] 2 ) }
    ( test_traps t )
    ( test_limits t )
    ( test_alignment t )
    ( test_extensions t )
    ( test_names t )
    ( test_files t )
    ( test_calls t )
    ( test_grow t )
    ( test_reservation t )
    ( test_bounds t )
    ( test_rules t )
    ( test_input t )
    ( test_process_files t )
    ( test_read_error t )
    ( test_sleep t )
    ( test_self_modifying t )
    ( test_pages t )
    ( test_room t )
    ( test_give_back t )
    ( test_code_pool t )
    ( test_elf t )
    // the sanitizers and other hosts have none
    : b made & ( env_is_set `RV_JIT` ) ( has_jit ( fresh 24 64 ) )
    ^ ( verdict t ? made `machine_test, generated code` `machine_test` )
}
