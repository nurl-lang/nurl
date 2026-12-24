// tests/entry_test.nu — a whole machine whose random programs are entered at
// any instruction with anything in the registers.
//
// What a region or a loop takes for granted has to hold on every way into it.
// jit_test does this for a process; here it is machine, supervisor or user
// mode, with addresses translated or not, at addresses that show memory once
// more, at both ends of the address space. The same machine goes on on the
// interpreter alone. A program is entered a few hundred times, so most of it
// runs as code made for another way in.
//
// RV_ENTRY_SEED and RV_ENTRY_N choose others, and more, than the usual ones.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `../src/system.nu`
$ `../src/encode.nu`
$ `check.nu`
$ `fuzz_flow.nu`

// the root page table, beside the program
: i TABLE 2147614720  // 0x80020000

// where traps lead: a jump to itself
: i PARKED 2147622912  // 0x80022000

: i ENTRIES 300

// Where the program sees itself: the memory as it is, shown again by a
// translation at the same place, one gigabyte higher, or at the lower end of
// the upper half.
@ seen_at i way → i { ^ ?? way { 2 → 3221225472 3 → -274877906944 _ → RAM_BASE } }

@ write_word Machine m i pa i n i x → v {
    : ( Vec u ) o ( vec_new [u] )
    ? == n 4 { ( bytes_push_u32_le o # u32 x ) } { ( bytes_push_u64_le o # u64 x ) }
    ( bus_write . m bus pa ( slice_from_vec [u] o ) 0 n )
}

// valid, all rights, seen and written to; and for user mode or not
@ leaf_for b user → i { ^ | << >> RAM_BASE 12 10 ? user 223 207 }

@ board Gen g b user → Machine {
    : Machine m ( system_new 8 )
    ( bus_write . m bus + RAM_BASE CODE_AT ( slice_from_vec [u] . g code ) 0 ( vec_len [u] . g code ) )
    ( write_word m PARKED 4 ( encode OP_JAL 0 0 0 0 ) )
    // gigabytes 2 and 3 and the first of the upper half all lead to the memory
    : i leaf ( leaf_for user )
    ( write_word m + TABLE 16 8 leaf )
    ( write_word m + TABLE 24 8 leaf )
    ( write_word m + TABLE 2048 8 leaf )
    ( bus_settle m )
    ( system_csr_write m 773 PARKED )
    ( system_csr_write m 384 | << 8 60 >> TABLE 12 )
    // all of memory for every mode, as firmware leaves it
    ( system_csr_write m 944 -1 )
    ( system_csr_write m 928 31 )
    ^ m
}

// From machine mode to `pc` in mode `to`, the floating-point unit on.
@ start Machine m i pc i to → v {
    ( trap_enter m EXC_BREAKPOINT 0 F )
    ( system_csr_write m 768 | << 1 13 << to 11 )
    ( system_csr_write m 833 pc )
    ( trap_return m T )
}

@ same_machine Machine a Machine c → b {
    : Hart h . a hart
    : Hart o . c hart
    : ~ b same & & == ( hg h H_PC ) ( hg o H_PC ) == ( hg h H_RETIRED ) ( hg o H_RETIRED ) & == ( hg h H_PRIV ) ( hg o H_PRIV ) == ( hg h H_FCSR ) ( hg o H_FCSR )
    ? | | != ( hg h H_MEPC ) ( hg o H_MEPC ) != ( hg h H_MCAUSE ) ( hg o H_MCAUSE ) != ( hg h H_MTVAL ) ( hg o H_MTVAL ) { ^ F } {}
    : ~ i k 1
    ~ < k 32 {
        ? | != ( hg h k ) ( hg o k ) != ( hg h + H_F k ) ( hg o + H_F k ) { = same F } {}
        = k + k 1
    }
    ^ same
}

@ same_memory Machine a Machine c → b {
    : i n . . a bus size
    : ~ i at 0
    ~ < at n {
        ? != ( win_ld8s . . a bus win at ) ( win_ld8s . . c bus win at ) { ^ F } {}
        = at + at 8
    }
    ^ T
}

// Has the program written into its own page table? No fence follows, so from
// then on a hart may go by the old one or the new one, and two need not agree.
@ table_touched Machine m i leaf → b {
    : ~ i at 0
    ~ < at 4096 {
        : i want ? | | == at 16 == at 24 == at 2048 leaf 0
        ? != ( win_ld8s . . m bus win - + TABLE at RAM_BASE ) want { ^ T } {}
        = at + at 8
    }
    ^ F
}

@ one_program Tally t i seed → v {
    : i way & >> seed 1 3
    // supervisor or user where addresses are translated
    : b user & != way 0 != 0 & >> seed 3 1
    : i to ? == way 0 PRIV_M ? user PRIV_U PRIV_S
    : Gen g ( gen_new + * seed 7046029254386353131 1 ( seen_at way ) )
    ( vec_put [i] . g busy 1 & seed 1 )
    : b loops == % seed 5 1
    ? loops { ( tight g ) ( tight g ) ( emit g ( encode OP_ECALL 0 0 0 0 ) ) } { ( flow g 250 ) }
    : i size ( vec_len [u] . g code )
    : Machine a ( board g user )
    : Machine c ( board g user )
    ( machine_jit a )
    ( jit_eager a 1 )
    : ~ b same T
    : ~ i round 0
    ~ & < round ENTRIES same {
        : i pc + ( code_at g ) * 4 ( below g / size 4 )
        ( start a pc to )
        ( start c pc to )
        : ~ i r 1
        ~ < r 32 {
            : i x ? loops ( plausible g ) ( value g )
            ( reg_set a r x ) ( reg_set c r x )
            : i y ? == ( below g 2 ) 0 ( fp_value g ) | BOXED & 4294967295 ( fp_value g )
            ( freg_set a r y ) ( freg_set c r y )
            = r + r 1
        }
        : i n + 1 ( below g 400 )
        ( system_run a n )
        ( system_run c n )
        ? | ( table_touched a ( leaf_for user ) ) ( table_touched c ( leaf_for user ) ) { ( check t `entered until it took its table apart` T ) ^ v } {}
        = same ( same_machine a c )
        = round + round 1
    }
    = same & same ( same_memory a c )
    ? same { ( check t `entered anywhere` T ) } { ( check t ( nurl_str_cat4 `program ` ( nurl_str_int seed ) ` parts, round ` ( nurl_str_int round ) ) F ) }
}

@ main → i {
    : Tally t @ Tally { ( vec_zeroed [i] 2 ) }
    : i first ( setting `RV_ENTRY_SEED` 1 )
    : i n ( setting `RV_ENTRY_N` 48 )
    : ~ i seed first
    ~ < seed + first n { ( one_program t seed ) = seed + seed 1 }
    ^ ( verdict t `entry_test` )
}
