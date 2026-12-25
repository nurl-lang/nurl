// tests/jit_test.nu — generated code where only generated code can go wrong.
// Each program also runs on the interpreter, and the two must agree.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/fs.nu`
$ `../src/run.nu`
$ `../src/encode.nu`
$ `check.nu`
$ `fuzz_flow.nu`

// the machine under test, translating at once
@ quick i bits i pages → Machine {
    : Machine m ( machine_new bits pages )
    ( machine_jit m )
    ( jit_eager m 1 )
    ^ m
}

@ with_code Machine m ( Vec i ) prog i prot → Machine {
    ( mem_map m CODE 8192 prot )
    ( mem_map m DATA 8192 | PG_R PG_W )
    ( put_words m CODE prog )
    ( reg_pc_set m CODE )
    ^ m
}

@ agree Tally t s what Machine a Machine c → v { ( check t what ( same_hart a c ) ) }

@ same_hart Machine a Machine c → b {
    : ~ b same & == ( reg_pc a ) ( reg_pc c ) == ( machine_retired a ) ( machine_retired c )
    : ~ i k 1
    ~ < k 32 {
        ? | != ( reg_get a k ) ( reg_get c k ) != ( freg_get a k ) ( freg_get c k ) { = same F } {}
        = k + k 1
    }
    ^ & same == ( fcsr_get a ) ( fcsr_get c )
}

// ── the pages of the arena ──────────────────────────────────────

@ test_pages_apart Tally t → v {
    : Machine m ( with_code ( quick 24 64 ) ( vec4 ( encode OP_ADDI 7 7 0 1 ) ( encode OP_ADDI 7 7 0 1 ) ( encode OP_ECALL 0 0 0 0 ) 0 ) ( RX ) )
    ( machine_run m 100 )
    ( check t `something was translated` > ( jit_stat m J_REGIONS ) 0 )
    : String maps ?? ( read_file `/proc/self/maps` ) { T x → x F _ → ( string_new ) }
    ( check t `the map of this process` > ( string_len maps ) 0 )
    ( check t `no page is both writable and executable` ! | ( string_contains maps ` rwx` ) ( string_contains maps ` -wx` ) )
    ( check t `the arena is there to run` ( string_contains maps ` r-x` ) )
}

// ── running out of room ─────────────────────────────────────────

// More pages of code than there are tables for, twice over: everything is
// forgotten on the way, and the program does not notice.
@ test_many_pages Tally t → v {
    : i pages 5000
    : Machine m ( quick 26 6000 )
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
    ( check t `the tables were given out anew` > ( jit_stat m J_FLUSHES ) 0 )
}

// calls into functions that are new while the arena fills up, with return
// addresses on the stack from before
@ test_full_arena Tally t → v {
    : ( Vec i ) prog ( vec_new [i] )
    // f: x7 += 1, and return; main calls it 40 times from 40 places
    ( vec_push [i] prog ( encode OP_JAL 0 0 0 12 ) )
    ( vec_push [i] prog ( encode OP_ADDI 7 7 0 1 ) )
    ( vec_push [i] prog ( encode OP_JALR 0 1 0 0 ) )
    : ~ i k 0
    ~ < k 40 { ( vec_push [i] prog ( encode OP_JAL 1 0 0 - 4 * 4 ( vec_len [i] prog ) ) ) = k + k 1 }
    ( vec_push [i] prog ( encode OP_ECALL 0 0 0 0 ) )
    : ~ i room 0
    ~ < room 12000 {
        : Machine m ( with_code ( quick 24 64 ) prog ( RX ) )
        ( jit_w_set ( the_jit m ) J_USED - ARENA_SIZE room )
        ? != ( machine_run m 1000 ) STOP_ECALL { ( check t `a full arena` F ) } {}
        ? != ( reg_get m 7 ) 40 { ( check t `a full arena counts` F ) } {}
        = room + room 496
    }
    ( check t `every way of filling up` T )
}

// The host lets a process have so many ranges of pages. A guest that asks
// for more loses its generated code and nothing else.
@ test_many_ranges Tally t → v {
    : i pages 140000
    : Machine m ( quick 30 200000 )
    ( with_code m ( vec4 ( encode OP_ADDI 7 7 0 1 ) ( encode OP_SD 0 10 7 0 ) ( encode OP_ADDI 7 7 0 1 ) ( encode OP_ECALL 0 0 0 0 ) ) ( RX ) )
    : i base 16777216
    ( mem_map m base * pages 4096 PG_R )
    : ~ i k 0
    ~ < k pages { ( mem_protect m + base * k 4096 4096 | PG_R PG_W ) = k + k 2 }
    ( check t `the interpreter took over` ! ( has_jit m ) )
    ( reg_set m 10 + base * 8192 60000 )
    ( eq t `a page that may be written` ( machine_run m 100 ) STOP_ECALL )
    ( reg_pc_set m CODE )
    ( reg_set m 10 + base 4096 )
    ( eq t `a page that may not` ( machine_run m 100 ) STOP_TRAP )
    ( eq t `its cause` ( trap_cause m ) EXC_STORE_PAGE )
}

// ── code that changes ───────────────────────────────────────────

// A loop that rewrites one of its own instructions every round.
@ test_changing_code Tally t → v {
    : ( Vec i ) prog ( vec_new [i] )
    // x10 the address of the instruction, x11 its bits, x12 what to add to
    // them (1 in the immediate), x6 the rounds
    ( vec_push [i] prog ( encode OP_ADDI 7 7 0 0 ) )
    ( vec_push [i] prog ( encode OP_ADD 11 11 12 0 ) )
    ( vec_push [i] prog ( encode OP_SW 0 10 11 0 ) )
    ( vec_push [i] prog ( encode OP_ADDI 6 6 0 -1 ) )
    ( vec_push [i] prog ( encode OP_BNE 0 6 0 -16 ) )
    ( vec_push [i] prog ( encode OP_ECALL 0 0 0 0 ) )
    : Machine m ( with_code ( quick 24 64 ) prog ( RWX ) )
    ( reg_set m 10 CODE )
    ( reg_set m 11 ( encode OP_ADDI 7 7 0 0 ) )
    ( reg_set m 12 1048576 )
    ( reg_set m 6 500 )
    ( eq t `a loop that rewrites itself` ( machine_run m 100000 ) STOP_ECALL )
    // 0 + 1 + … + 499
    ( eq t `each round ran the new instruction` ( reg_get m 7 ) 124750 )
    ( check t `and was not translated each time` < ( jit_stat m J_REGIONS ) 300 )
}

// The page loses its permission while code for it is in use, and gets it
// back with other code in it.
// Where code lives past 31 bits its addresses do not fit in an instruction:
// a call through one register that links through another.
@ test_far_calls Tally t → v {
    : ~ i link 1
    ~ < link 8 {
        : i at 137438953472
        : Machine m ( quick 38 64 )
        ( mem_map m at 4096 ( RX ) )
        // x6 times: x7 += 1 in the function x9 leads to
        ( put_words m at ( vec4 ( encode OP_JALR link 9 0 0 ) ( encode OP_ADDI 6 6 0 -1 ) ( encode OP_BNE 0 6 0 -8 ) ( encode OP_EBREAK 0 0 0 0 ) ) )
        ( put_words m + at 64 ( vec4 ( encode OP_ADDI 28 28 0 1 ) ( encode OP_JALR 0 link 0 0 ) 0 0 ) )
        ( reg_set m 9 + at 64 )
        ( reg_set m 6 100 )
        ( reg_pc_set m at )
        ? != link 6 {
            ( eq t `calls that link through any register` ( machine_run m 1000 ) STOP_EBREAK )
            ( eq t `every call was made` ( reg_get m 28 ) 100 )
        } {}
        = link + link 1
    }
}

// Hot code changes instructions that have run before, but too seldom to be
// translated: on another page, and after its own page has been changed.
@ test_changing_cold_code Tally t → v {
    : Machine m ( quick 24 64 )
    ( jit_eager m 24 )
    // the writer: x5 times, a store of x11 to x10; then back
    ( with_code m ( vec4 ( encode OP_SW 0 10 11 0 ) ( encode OP_ADDI 5 5 0 -1 ) ( encode OP_BNE 0 5 0 -8 ) ( encode OP_EBREAK 0 0 0 0 ) ) ( RWX ) )
    // on the next page the code it changes
    : i there + CODE 4096
    ( mem_map m there 4096 ( RWX ) )
    ( put_words m there ( vec4 ( encode OP_ADDI 7 0 0 1 ) ( encode OP_EBREAK 0 0 0 0 ) 0 0 ) )
    : ~ i round 2
    ~ < round 200 {
        ( reg_pc_set m there )
        ( machine_run m 10 )
        ( eq t `cold code runs as it is` ( reg_get m 7 ) - round 1 )
        ( reg_set m 5 40 )
        ( reg_set m 10 there )
        ( reg_set m 11 ( encode OP_ADDI 7 0 0 round ) )
        ( reg_pc_set m CODE )
        ( machine_run m 1000 )
        = round + round 1
    }
    ( check t `the writer is translated` > ( jit_stat m J_REGIONS ) 0 )
}

@ test_code_taken_away Tally t → v {
    : ( Vec i ) prog ( vec4 ( encode OP_ADDI 7 7 0 1 ) ( encode OP_ADDI 6 6 0 -1 ) ( encode OP_BNE 0 6 0 -8 ) ( encode OP_ECALL 0 0 0 0 ) )
    : Machine m ( with_code ( quick 24 64 ) prog ( RX ) )
    ( reg_set m 6 1000 )
    ( eq t `half way` ( machine_run m 1500 ) STOP_LIMIT )
    ( mem_protect m CODE 4096 PG_R )
    ( eq t `may not run` ( machine_run m 100 ) STOP_TRAP )
    ( eq t `may not run cause` ( trap_cause m ) EXC_FETCH_PAGE )
    ( mem_protect m CODE 4096 ( RX ) )
    ( eq t `may run again` ( machine_run m 100000 ) STOP_ECALL )
    ( eq t `nothing lost` ( reg_get m 7 ) 1000 )
    ( mem_unmap m CODE 4096 )
    ( mem_map m CODE 4096 ( RX ) )
    ( reg_pc_set m CODE )
    ( eq t `a page mapped anew is empty` ( machine_run m 100 ) STOP_TRAP )
    ( eq t `empty is illegal` ( trap_cause m ) EXC_ILLEGAL )
}

// ── exact at every instruction ──────────────────────────────────

// loops in a loop, a call and memory in it
@ busy_program → ( Vec i ) {
    : ( Vec i ) p ( vec_new [i] )
    ( vec_push [i] p ( encode OP_ADDI 6 0 0 6 ) )
    ( vec_push [i] p ( encode OP_ADDI 28 0 0 3 ) )
    ( vec_push [i] p ( encode OP_LD 12 10 0 0 ) )
    ( vec_push [i] p ( encode OP_ADDIW 12 12 0 7 ) )
    ( vec_push [i] p ( encode OP_SD 0 10 12 0 ) )
    ( vec_push [i] p ( encode OP_JAL 1 0 0 28 ) )
    ( vec_push [i] p ( encode OP_ADDI 28 28 0 -1 ) )
    ( vec_push [i] p ( encode OP_BNE 0 28 0 -20 ) )
    ( vec_push [i] p ( encode OP_ADDI 10 10 0 8 ) )
    ( vec_push [i] p ( encode OP_ADDI 6 6 0 -1 ) )
    ( vec_push [i] p ( encode OP_BNE 0 6 0 -36 ) )
    ( vec_push [i] p ( encode OP_ECALL 0 0 0 0 ) )
    ( vec_push [i] p ( encode OP_MUL 13 12 12 0 ) )
    ( vec_push [i] p ( encode OP_BLT 0 13 14 8 ) )
    ( vec_push [i] p ( encode OP_XOR 14 14 13 0 ) )
    ( vec_push [i] p ( encode OP_JALR 0 1 0 0 ) )
    ^ p
}

@ test_every_limit Tally t → v {
    : ( Vec i ) prog ( busy_program )
    : Machine whole ( with_code ( machine_new 24 64 ) prog ( RX ) )
    ( reg_set whole 10 DATA )
    ( machine_run whole 100000 )
    : i n ( machine_retired whole )
    : ~ i bad 0
    : ~ i k 0
    ~ <= k n {
        : Machine a ( with_code ( quick 24 64 ) prog ( RX ) )
        : Machine c ( with_code ( machine_new 24 64 ) prog ( RX ) )
        ( reg_set a 10 DATA ) ( reg_set c 10 DATA )
        : i wa ( machine_run a k )
        : i wc ( machine_run c k )
        ? | | | != wa wc != ( machine_retired a ) k != ( reg_pc a ) ( reg_pc c ) != ( reg_get a 14 ) ( reg_get c 14 ) { = bad + bad 1 } {}
        = k + k 1
    }
    ( eq t `stopped after each of its instructions` bad 0 )
}

// ── entered anywhere ────────────────────────────────────────────

// What a region or a loop takes for granted has to hold on every way into
// it. Random programs of functions and loops, each entered a few hundred
// times at any instruction with anything in the registers, on one machine
// that keeps the code it made on the way.
// RV_ENTRY_SEED and RV_ENTRY_N choose others, and more, than the usual ones.
@ test_any_entry Tally t → v {
    : i first ( setting `RV_ENTRY_SEED` 1 )
    : i n ( setting `RV_ENTRY_N` 40 )
    : ~ i seed first
    ~ < seed + first n {
        : Gen g ( gen_new + * seed 7046029254386353131 1 ( placed seed ) )
        ( vec_put [i] . g busy 1 & seed 1 )
        : b loops == % seed 4 1
        ? loops { ( tight g ) ( tight g ) ( emit g ( encode OP_ECALL 0 0 0 0 ) ) } { ( flow g 250 ) }
        : i size ( vec_len [u] . g code )
        : Machine a ( quick 38 4096 )
        : Machine c ( machine_new 38 4096 )
        ( program_in a g ) ( program_in c g )
        : ~ b same T
        : ~ i round 0
        ~ & < round 300 same {
            : ~ i r 1
            ~ < r 32 {
                : i x ? loops ( plausible g ) ( value g )
                ( reg_set a r x ) ( reg_set c r x )
                : i y ? == ( below g 2 ) 0 ( fp_value g ) | BOXED & 4294967295 ( fp_value g )
                ( freg_set a r y ) ( freg_set c r y )
                = r + r 1
            }
            : i pc + ( code_at g ) * 4 ( below g / size 4 )
            ( reg_pc_set a pc ) ( reg_pc_set c pc )
            : i n + 1 ( below g 400 )
            = same & == ( machine_run a n ) ( machine_run c n ) ( same_hart a c )
            = round + round 1
        }
        ? ! same { ( check t ( nurl_str_cat4 `program ` ( nurl_str_int seed ) ` entered anywhere, round ` ( nurl_str_int round ) ) F ) } { ( check t `entered anywhere` T ) }
        = seed + seed 1
    }
}

@ program_in Machine m Gen g → v {
    ( mem_map m ( code_at g ) 65536 ( RWX ) )
    ( mem_map m ( data_at g ) 16384 | PG_R PG_W )
    ( mem_write m ( code_at g ) ( slice_from_vec [u] . g code ) T )
}

// ── addresses that are not what a loop took them for ────────────

// loop: load through x10, x10 += x11, until x6 is 0
@ walk_program i op → ( Vec i ) {
    : ( Vec i ) p ( vec4 ( encode op 12 10 0 0 ) ( encode OP_ADD 13 13 12 0 ) ( encode OP_ADD 10 10 11 0 ) ( encode OP_ADDI 6 6 0 -1 ) )
    ( vec_push [i] p ( encode OP_BNE 0 6 0 -16 ) )
    ( vec_push [i] p ( encode OP_ECALL 0 0 0 0 ) )
    ^ p
}

@ test_wild_walks Tally t → v {
    : ( Vec i ) starts ( vec4 DATA - 0 8 9223372036854775807 16777208 )
    ( vec_push [i] starts 274877906944 ) ( vec_push [i] starts -9223372036854775808 ) ( vec_push [i] starts + DATA 8184 ) ( vec_push [i] starts 4294967296 )
    : ( Vec i ) steps ( vec4 8 -8 4611686018427387904 34359738368 )
    ( vec_push [i] steps 0 ) ( vec_push [i] steps 4096 )
    ~ from starts {
        ~ step steps {
            : Machine a ( with_code ( quick 24 64 ) ( walk_program OP_LD ) ( RX ) )
            : Machine c ( with_code ( machine_new 24 64 ) ( walk_program OP_LD ) ( RX ) )
            ( reg_set a 10 from ) ( reg_set c 10 from )
            ( reg_set a 11 step ) ( reg_set c 11 step )
            ( reg_set a 6 3000 ) ( reg_set c 6 3000 )
            ( eq t `a wild walk stops alike` ( machine_run a 100000 ) ( machine_run c 100000 ) )
            ( eq t `for the same cause` ( trap_cause a ) ( trap_cause c ) )
            ( eq t `at the same address` ( trap_value a ) ( trap_value c ) )
            ( agree t `with the same registers` a c )
        }
    }
}

// Two ways to an address far past the guard areas, made of values that each
// look harmless: one that a loop doubles bit by bit until it is 2^45, and two
// that are small only beside the largest memory. (tests/facts_test.nu has the
// rules behind it.)
@ test_far_away Tally t → v {
    : ( Vec i ) doubled ( vec4 ( encode OP_ADDI 13 15 0 1 ) ( encode OP_OR 15 15 13 0 ) ( encode OP_ADD 16 14 15 0 ) ( encode OP_ADDI 9 9 0 1 ) )
    ( vec_push [i] doubled ( encode OP_BLT 0 9 12 12 ) )
    ( vec_push [i] doubled ( encode OP_LD 10 16 0 0 ) )
    ( vec_push [i] doubled ( encode OP_ECALL 0 0 0 0 ) )
    ( vec_push [i] doubled ( encode OP_LD 17 14 0 0 ) )
    ( vec_push [i] doubled ( encode OP_JAL 0 0 0 -32 ) )
    : ( Vec i ) shifted ( vec4 ( encode OP_SRLI 13 13 0 26 ) ( encode OP_SRLI 15 15 0 26 ) ( encode OP_ADD 16 13 15 0 ) ( encode OP_SD 0 16 13 0 ) )
    ( vec_push [i] shifted ( encode OP_ECALL 0 0 0 0 ) )
    : ~ i bits 24
    ~ <= bits 38 {
        ( far_away t bits doubled 0 )
        ( far_away t bits shifted -1 )
        = bits + bits 7
    }
}

@ far_away Tally t i bits ( Vec i ) p i x → v {
    : Machine a ( with_code ( quick bits 64 ) p ( RX ) )
    : Machine c ( with_code ( machine_new bits 64 ) p ( RX ) )
    ( reg_set a 14 DATA ) ( reg_set c 14 DATA )
    ( reg_set a 12 45 ) ( reg_set c 12 45 )
    ( reg_set a 13 x ) ( reg_set c 13 x )
    ( reg_set a 15 x ) ( reg_set c 15 x )
    ( eq t `an address far away stops alike` ( machine_run a 1000 ) ( machine_run c 1000 ) )
    ( eq t `for the same cause` ( trap_cause a ) ( trap_cause c ) )
    ( eq t `at the same address` ( trap_value a ) ( trap_value c ) )
    ( check t `and that is an access fault` | == ( trap_cause a ) 5 | == ( trap_cause a ) 7 | == ( trap_cause a ) 13 == ( trap_cause a ) 15 )
    ( agree t `with the same registers` a c )
}

// ── who gets generated code ─────────────────────────────────────

@ test_who Tally t → v {
    : Machine wide ( machine_new 40 64 )
    ( check t `not a machine whose addresses the guards do not cover` ! ( machine_jit wide ) )
    ( with_code wide ( vec4 ( encode OP_ADDI 7 7 0 1 ) ( encode OP_ECALL 0 0 0 0 ) 0 0 ) ( RX ) )
    ( eq t `it runs all the same` ( machine_run wide 100 ) STOP_ECALL )
    : Machine late ( machine_new 24 64 )
    ( mem_map late 4096 4096 PG_R )
    ( check t `not a machine that has memory already` ! ( machine_jit late ) )
    // two at once, taking turns
    : Machine a ( with_code ( quick 24 64 ) ( busy_program ) ( RX ) )
    : Machine c ( with_code ( quick 24 64 ) ( busy_program ) ( RX ) )
    ( reg_set a 10 DATA ) ( reg_set c 10 + DATA 64 )
    : ~ i k 0
    ~ < k 40 { ( machine_run a 7 ) ( machine_run c 7 ) = k + k 1 }
    ( eq t `two machines take turns` ( load_word a DATA ) ( load_word c + DATA 64 ) )
    ( eq t `and keep apart` ( load_word a + DATA 64 ) 0 )
}

@ load_word Machine m i va → i {
    : ( Vec u ) o ( vec_new [u] )
    ( mem_read m va 8 o )
    ^ ( slice_u64_le ( slice_from_vec [u] o ) 0 )
}

// The two ways to instruction `to`: a run is entered in the middle, with the
// registers the callers put there, on a machine with code and on one without.
@ both_from ( Vec i ) p i to Machine a Machine c Tally t s what → v {
    ( reg_pc_set a + CODE * to 4 ) ( reg_pc_set c + CODE * to 4 )
    ( machine_run a 200 )
    ( machine_run c 200 )
    ( agree t what a c )
}

// Base plus index as one: when the index takes the last register there is,
// the base's value must not be the one that goes, though the instruction
// after it writes the base anew.
@ test_index_pressure Tally t → v {
    : ( Vec i ) p ( vec_new [i] )
    : ~ i r 6
    ~ < r 32 { ? != r 18 { ( vec_push [i] p ( encode OP_ADDI r r 0 r ) ) } {} = r + r 1 }
    ( vec_push [i] p ( encode OP_ADDI 5 5 0 77 ) )
    = r 20
    ~ < r 32 { ( vec_push [i] p ( encode OP_ADDI r r 0 3 ) ) = r + r 1 }
    ( vec_push [i] p ( encode OP_SLLI 19 18 0 2 ) )
    ( vec_push [i] p ( encode OP_ADD 19 19 5 0 ) )
    ( vec_push [i] p ( encode OP_ADDI 5 0 0 1 ) )
    ( vec_push [i] p ( encode OP_SLLI 17 16 0 32 ) )
    ( vec_push [i] p ( encode OP_SRLI 17 17 0 30 ) )
    ( vec_push [i] p ( encode OP_ADD 17 17 6 0 ) )
    ( vec_push [i] p ( encode OP_ADDI 6 0 0 1 ) )
    = r 20
    ~ < r 32 { ( vec_push [i] p ( encode OP_ADDI r r 0 5 ) ) = r + r 1 }
    ( vec_push [i] p ( encode OP_ECALL 0 0 0 0 ) )
    : Machine a ( with_code ( quick 24 64 ) p ( RX ) )
    : Machine c ( with_code ( machine_new 24 64 ) p ( RX ) )
    ( both_from p 0 a c t `a base and an index` )
}

// A loop with more registers to hold than there are gives one of them rcx.
// Behind the loop, where rcx is nobody's again, each has to be whole still:
// stored with the sign that a word has and the loop had no use for.
@ test_left_in_rcx Tally t → v {
    : ( Vec i ) p ( vec4 ( encode OP_ADDI 31 0 0 3 ) 0 0 0 )
    ( vec_truncate [i] p 1 )
    : ~ i r 10
    ~ < r 30 { ( vec_push [i] p ( encode OP_ADDIW r r 0 r ) ) = r + r 1 }
    ( vec_push [i] p ( encode OP_ADDI 31 31 0 -1 ) )
    ( vec_push [i] p ( encode OP_BNE 0 31 0 -84 ) )
    // a base that is known, or its way in would be through rcx
    ( vec_push [i] p ( encode OP_LUI 30 0 0 DATA ) )
    = r 10
    ~ < r 30 { ( vec_push [i] p ( encode OP_SD 0 30 r * 8 r ) ) = r + r 1 }
    ( vec_push [i] p ( encode OP_ECALL 0 0 0 0 ) )
    // the same with a loop of as many registers as fit, and one more, and …
    : ~ i n 9
    ~ < n 21 {
        : ( Vec i ) q ( vec_clone [i] p )
        : ~ i k n
        ~ < k 20 { ( vec_put [i] q + 1 k ( encode OP_ADDI 0 0 0 0 ) ) = k + k 1 }
        : Machine a ( with_code ( quick 24 64 ) q ( RX ) )
        : Machine c ( with_code ( machine_new 24 64 ) q ( RX ) )
        = r 1
        ~ < r 30 { ( reg_set a r 2147483640 ) ( reg_set c r 2147483640 ) = r + r 1 }
        ( both_from q 0 a c t `behind a loop that held them` )
        = r 10
        ~ < r 30 { ( eq t `a word behind a loop` ( load_word a + DATA * 8 r ) ( load_word c + DATA * 8 r ) ) = r + r 1 }
        = n + n 1
    }
}

// Carries and borrows, which the host makes on the way: with values that go over
// and values that do not, each as a program of its own.
@ test_carries Tally t → v {
    : ( Vec ( Vec i ) ) all ( vec_new [( Vec i )] )
    : i add ( encode OP_ADD 10 10 12 0 )
    : i less ( encode OP_SLTU 14 10 12 0 )
    : i up ( encode OP_ADD 11 11 14 0 )
    : i gone ( encode OP_ADDI 14 0 0 9 )
    : i far ( encode OP_LD 15 0 0 0 )
    ( vec_push [( Vec i )] all ( vec4 add less up gone ) )
    // the carry itself is asked for, by an instruction or by a fault
    ( vec_push [( Vec i )] all ( vec4 add less up ( encode OP_XOR 15 14 11 0 ) ) )
    ( vec_push [( Vec i )] all ( vec4 add less up far ) )
    ( vec_push [( Vec i )] all ( vec4 add less far up ) )
    // the carry is the sum, or the sum's other part comes first
    ( vec_push [( Vec i )] all ( vec4 add less ( encode OP_ADD 14 14 11 0 ) far ) )
    ( vec_push [( Vec i )] all ( vec4 add less ( encode OP_ADD 11 11 13 0 ) up ) )
    // nobody adds the carry: its register is written anew
    ( vec_push [( Vec i )] all ( vec4 add less ( encode OP_ADD 14 11 13 0 ) up ) )
    ( vec_push [( Vec i )] all ( vec4 add less ( encode OP_SUB 11 14 13 0 ) gone ) )
    // not the sum's carry: other operands, or what was added has changed
    ( vec_push [( Vec i )] all ( vec4 add ( encode OP_SLTU 14 10 13 0 ) up gone ) )
    ( vec_push [( Vec i )] all ( vec4 add ( encode OP_ADDI 12 12 0 1 ) less up ) )
    ( vec_push [( Vec i )] all ( vec4 ( encode OP_ADD 10 10 10 0 ) ( encode OP_SLTU 14 10 10 0 ) up gone ) )
    ( vec_push [( Vec i )] all ( vec4 ( encode OP_ADDW 10 10 12 0 ) less up gone ) )
    ( vec_push [( Vec i )] all ( vec4 add ( encode OP_SLT 14 10 12 0 ) up gone ) )
    // An addition of zero is no code, and the host's flags are those of the
    // subtraction before it.
    ( vec_push [( Vec i )] all ( vec5 ( encode OP_SUB 13 13 12 0 ) ( encode OP_ADD 10 11 5 0 ) ( encode OP_SLTU 14 10 11 0 ) ( encode OP_ADD 16 16 14 0 ) gone ) )
    // a borrow, and the carry of a constant
    ( vec_push [( Vec i )] all ( vec5 less ( encode OP_SUB 10 10 12 0 ) ( encode OP_SUB 11 11 14 0 ) gone gone ) )
    ( vec_push [( Vec i )] all ( vec5 ( encode OP_ADDI 10 10 0 -1 ) ( encode OP_SLTU 14 10 13 0 ) ( encode OP_ADDI 13 10 0 7 ) ( encode OP_SLTU 14 13 10 0 ) up ) )
    : [i values [i | 0 1 -1 -9223372036854775808 9223372036854775807 4294967295]
    ~ body all {
        : ( Vec i ) p ( vec_new [i] )
        ( vec_push [i] p ( encode OP_ADDI 5 0 0 0 ) )
        ( vec_extend [i] p body )
        ( vec_push [i] p ( encode OP_ECALL 0 0 0 0 ) )
        : Machine a ( with_code ( quick 24 64 ) p ( RX ) )
        : Machine c ( with_code ( machine_new 24 64 ) p ( RX ) )
        ~ x values {
            ~ y values {
                ( operands a x y )
                ( operands c x y )
                ( both_from p 0 a c t `a carry` )
            }
        }
    }
}

@ operands Machine m i x i y → v {
    ( reg_set m 10 x )
    ( reg_set m 11 y )
    ( reg_set m 12 y )
    ( reg_set m 13 x )
    ( reg_set m 14 77 )
    ( reg_set m 16 5 )
}

@ vec5 i a i b0 i c i d i e → ( Vec i ) {
    : ( Vec i ) v ( vec4 a b0 c d )
    ( vec_push [i] v e )
    ^ v
}

// A sum's NaN waits for its bits until somebody asks. A loop that has such a
// sum in hand holds another loop, which has not; a value brought in at the
// inner one's head from outside may be another NaN, and past the loop, where
// a way round it with a waiting sum meets the loop's, it must stay that.
@ test_foreign_nan Tally t → v {
    : ( Vec i ) p ( vec_new [i] )
    ( vec_push [i] p ( encode OP_FADD_D 12 11 10 7 ) )
    : i outer ( vec_len [i] p )
    ( vec_push [i] p ( encode OP_FADD_D 12 11 10 7 ) )
    ( vec_push [i] p ( encode OP_ADDI 5 0 0 3 ) )
    ( vec_push [i] p ( encode OP_BEQ 0 6 0 16 ) )
    : i inner ( vec_len [i] p )
    ( vec_push [i] p ( encode OP_ADDI 5 5 0 -1 ) )
    ( vec_push [i] p ( encode OP_ADDI 7 7 0 1 ) )
    ( vec_push [i] p ( encode OP_BNE 0 5 0 -8 ) )
    ( vec_push [i] p ( encode OP_FMV_X_D 28 12 0 0 ) )
    ( vec_push [i] p ( encode OP_XOR 29 29 28 0 ) )
    ( vec_push [i] p ( encode OP_FADD_D 11 11 12 7 ) )
    ( vec_push [i] p ( encode OP_ADDI 31 31 0 -1 ) )
    ( vec_push [i] p ( encode OP_BNE 0 31 0 * 4 - outer ( vec_len [i] p ) ) )
    ( vec_push [i] p ( encode OP_ECALL 0 0 0 0 ) )
    : Machine a ( with_code ( quick 24 64 ) p ( RX ) )
    : Machine c ( with_code ( machine_new 24 64 ) p ( RX ) )
    : ~ i k 0
    ~ < k 4 {
        : i bits ?? k { 0 → { 0 } 1 → { -2251799813685248 } 2 → { 9218868437227405313 } _ → { 4607182418800017408 } }
        ( reg_set a 6 1 ) ( reg_set c 6 1 )
        ( reg_set a 31 3 ) ( reg_set c 31 3 )
        ( both_from p 0 a c t `a sum and a loop` )
        ( reg_set a 31 3 ) ( reg_set c 31 3 )
        ( reg_set a 5 2 ) ( reg_set c 5 2 )
        ( freg_set a 12 bits ) ( freg_set c 12 bits )
        ( both_from p inner a c t `another NaN than a sum's` )
        = k + k 1
    }
}

// The second of two loops writes a word to x22, and nobody reads what was
// there before. Entered at the first with anything but a word in it, and
// stopped by a fault ahead of that write, they must give x22 back as it was.
@ test_dead_but_seen Tally t → v {
    : ( Vec i ) p ( vec_new [i] )
    ( vec_push [i] p ( encode OP_SUBW 22 30 11 0 ) )
    ( vec_push [i] p ( encode OP_ADDI 29 0 0 3 ) )
    ( vec_push [i] p ( encode OP_ADDI 29 29 0 -1 ) )
    ( vec_push [i] p ( encode OP_BNE 0 29 0 -4 ) )
    ( vec_push [i] p ( encode OP_ADDI 28 0 0 3 ) )
    ( vec_push [i] p ( encode OP_LW 14 9 0 0 ) )
    ( vec_push [i] p ( encode OP_SUBW 22 30 11 0 ) )
    ( vec_push [i] p ( encode OP_ADDI 28 28 0 -1 ) )
    ( vec_push [i] p ( encode OP_BNE 0 28 0 -12 ) )
    ( vec_push [i] p ( encode OP_ADDI 22 0 0 0 ) )
    ( vec_push [i] p ( encode OP_ECALL 0 0 0 0 ) )
    : Machine a ( with_code ( quick 24 64 ) p ( RX ) )
    : Machine c ( with_code ( machine_new 24 64 ) p ( RX ) )
    ( reg_set a 9 CODE ) ( reg_set c 9 CODE )
    ( both_from p 0 a c t `with a good address` )
    // nothing is mapped there
    ( reg_set a 9 7340032 ) ( reg_set c 9 7340032 )
    ( reg_set a 22 2916392216235970123 ) ( reg_set c 22 2916392216235970123 )
    ( reg_set a 29 2 ) ( reg_set c 29 2 )
    ( both_from p 2 a c t `with one that faults` )
}

// A loop is entered in its middle, in front of an instruction the interpreter
// does, with an address the loop's code does not take, when the run has
// nothing left: that instruction is not this run's. (The call keeps the
// address from being looked at any sooner.)
@ test_refused_at_the_end Tally t → v {
    : ( Vec i ) p ( vec_new [i] )
    ( vec_push [i] p ( encode OP_ADDI 28 0 0 2 ) )
    ( vec_push [i] p ( encode OP_JAL 0 0 0 8 ) )
    ( vec_push [i] p ( encode OP_ADDI 30 30 0 1 ) )
    ( vec_push [i] p ( encode OP_FCLASS_D 10 1 0 0 ) )
    ( vec_push [i] p ( encode OP_LW 15 9 0 124 ) )
    ( vec_push [i] p ( encode OP_ADDI 28 28 0 -1 ) )
    ( vec_push [i] p ( encode OP_BNE 0 28 0 -16 ) )
    ( vec_push [i] p ( encode OP_JAL 1 0 0 16 ) )
    ( vec_push [i] p ( encode OP_ADDI 7 7 0 -1 ) )
    ( vec_push [i] p ( encode OP_BNE 0 7 0 -36 ) )
    ( vec_push [i] p ( encode OP_ECALL 0 0 0 0 ) )
    ( vec_push [i] p ( encode OP_JALR 0 1 0 0 ) )
    : ~ i limit 1
    ~ < limit 14 {
        : Machine a ( with_code ( quick 24 64 ) p ( RX ) )
        : Machine c ( with_code ( machine_new 24 64 ) p ( RX ) )
        ( reg_set a 7 5 ) ( reg_set c 7 5 )
        ( reg_set a 9 CODE ) ( reg_set c 9 CODE )
        // from behind that instruction, so that one region covers all of it
        ( reg_set a 28 2 ) ( reg_set c 28 2 )
        ( both_from p 4 a c t `with a good address` )
        ( reg_set a 9 << 1 45 ) ( reg_set c 9 << 1 45 )
        ( reg_set a 10 77 ) ( reg_set c 10 77 )
        ( reg_pc_set a CODE ) ( reg_pc_set c CODE )
        ( eq t `cut short` ( machine_run a limit ) ( machine_run c limit ) )
        ( agree t `with a bad one` a c )
        = limit + limit 1
    }
}

// An outer loop in which x6 is a constant, and an inner one that does not know
// it, since the way there is the shorter one and written last. Code that
// enters at the inner loop's head brings another x6 with it, and what follows,
// where a way round the inner loop meets the one through it, must not take
// the constant for granted.
@ test_inner_entry Tally t → v {
    : ( Vec i ) p ( vec_new [i] )
    ( vec_push [i] p ( encode OP_ADDI 6 0 0 6 ) )
    ( vec_push [i] p ( encode OP_ADDI 7 0 0 0 ) )
    : i outer ( vec_len [i] p )
    ( vec_push [i] p ( encode OP_ANDI 5 7 0 1 ) )
    ( vec_push [i] p ( encode OP_BNE 0 5 0 84 ) )
    : ~ i r 8
    ~ < r 27 { ( vec_push [i] p ( encode OP_ADDI r r 0 r ) ) = r + r 1 }
    : i round ( vec_len [i] p )
    ( vec_push [i] p 0 )
    ( vec_push [i] p ( encode OP_ADD 28 28 6 0 ) )
    ( vec_push [i] p ( encode OP_ADDI 5 0 0 3 ) )
    : i inner ( vec_len [i] p )
    ( vec_push [i] p ( encode OP_ADDI 5 5 0 -1 ) )
    ( vec_push [i] p ( encode OP_ADD 29 29 5 0 ) )
    ( vec_push [i] p ( encode OP_BNE 0 5 0 * 4 - inner ( vec_len [i] p ) ) )
    ( vec_put [i] p round ( encode OP_JAL 0 0 0 * 4 - ( vec_len [i] p ) round ) )
    ( vec_push [i] p ( encode OP_ADD 30 30 6 0 ) )
    ( vec_push [i] p ( encode OP_ADDI 7 7 0 1 ) )
    ( vec_push [i] p ( encode OP_ADDI 31 0 0 9 ) )
    ( vec_push [i] p ( encode OP_BLT 0 7 31 * 4 - outer ( vec_len [i] p ) ) )
    ( vec_push [i] p ( encode OP_ECALL 0 0 0 0 ) )
    : Machine a ( with_code ( quick 24 64 ) p ( RX ) )
    : Machine c ( with_code ( machine_new 24 64 ) p ( RX ) )
    ( machine_run a 1000 )
    ( machine_run c 1000 )
    ( agree t `from the start` a c )
    : ~ i at 0
    ~ < at - ( vec_len [i] p ) 1 {
        ( reg_set a 6 5 ) ( reg_set c 6 5 )
        ( reg_set a 7 0 ) ( reg_set c 7 0 )
        ( reg_set a 5 2 ) ( reg_set c 5 2 )
        ( reg_pc_set a + CODE * at 4 ) ( reg_pc_set c + CODE * at 4 )
        ( machine_run a 60 )
        ( machine_run c 60 )
        ( agree t `entered with another constant` a c )
        = at + at 1
    }
}

// Two loops, one in the other, and the way in is in the middle of the inner one:
// so its code comes last and the outer loop's first instruction first, which
// is a load, and one day a load from nowhere.
@ test_first_of_all Tally t → v {
    : ( Vec i ) p ( vec4 ( encode OP_LD 6 10 0 0 ) ( encode OP_ADDI 5 0 0 3 ) ( encode OP_ADDI 7 7 0 1 ) ( encode OP_ADDI 5 5 0 -1 ) )
    ( vec_push [i] p ( encode OP_BNE 0 5 0 -8 ) )
    ( vec_push [i] p ( encode OP_ADD 10 10 11 0 ) )
    ( vec_push [i] p ( encode OP_BNE 0 10 0 -24 ) )
    ( vec_push [i] p ( encode OP_ECALL 0 0 0 0 ) )
    // something else, whose code is to lie in front
    ( vec_push [i] p ( encode OP_ADDI 7 7 0 1 ) )
    ( vec_push [i] p ( encode OP_ECALL 0 0 0 0 ) )
    : ~ i to 0
    ~ < to 7 {
        : Machine a ( with_code ( quick 24 64 ) p ( RX ) )
        : Machine c ( with_code ( machine_new 24 64 ) p ( RX ) )
        : ~ i round 0
        ~ < round 3 {
            : ~ i r 1
            ~ < r 32 { ( reg_set a r 0 ) ( reg_set c r 0 ) = r + r 1 }
            ( reg_set a 5 2 ) ( reg_set c 5 2 )
            ( reg_set a 10 DATA ) ( reg_set c 10 DATA )
            ( reg_set a 11 4096 ) ( reg_set c 11 4096 )
            ( both_from p ? == round 0 8 to a c t `a loop's first load goes wrong` )
            ( eq t `for the same cause` ( trap_cause a ) ( trap_cause c ) )
            ( eq t `at the same address` ( trap_value a ) ( trap_value c ) )
            = round + round 1
        }
        = to + to 1
    }
}

@ main → i {
    ? ! ( machine_jit ( machine_new 24 64 ) ) { ( nurl_println `jit_test: skipped, no generated code on this host` ) ^ 0 } {}
    : Tally t @ Tally { ( vec_zeroed [i] 2 ) }
    ( test_pages_apart t )
    ( test_many_pages t )
    ( test_full_arena t )
    ( test_far_calls t )
    ( test_changing_code t )
    ( test_changing_cold_code t )
    ( test_code_taken_away t )
    ( test_every_limit t )
    ( test_any_entry t )
    ( test_inner_entry t )
    ( test_index_pressure t )
    ( test_carries t )
    ( test_left_in_rcx t )
    ( test_foreign_nan t )
    ( test_dead_but_seen t )
    ( test_refused_at_the_end t )
    ( test_wild_walks t )
    ( test_far_away t )
    ( test_who t )
    ( test_many_ranges t )
    ( test_first_of_all t )
    ^ ( verdict t `jit_test` )
}
