// tests/walk_test.nu — are the facts of facts.nu true wherever a program goes?
//
// facts_test.nu checks them over one instruction. Here random programs with
// branches, loops and calls are walked on the interpreter, one instruction
// after the other, through the region the translator would make at a random
// place, with anything in the registers. At the start of every block, and of
// every result in between, what the analysis says has to be so.
//
// Of a `bold` region a loop takes facts for granted that every way into it
// tests. So on a way forward a fact may be untrue: generated code would turn
// back there, and the walk ends. On a way back nothing is tested, and nothing
// may be untrue.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `../src/run.nu`
$ `check.nu`
$ `bounds.nu`
$ `fuzz_flow.nu`

// Does every fact in f hold of the machine's registers, `steps` after the
// region was entered?
@ all_true Machine m ( Vec i ) f i steps → b {
    : ~ i v 1
    ~ < v 32 {
        ? != 0 & ( fa_all f v ) ~ ( true_of ( reg_get m v ) 0 << 1 ( ctl m M_BITS ) * steps STEP ) { ^ F } {}
        = v + v 1
    }
    ^ T
}

// How a walk ended: it left the region or stopped, or it found a fact untrue.
: i LEFT 0
: i UNTRUE 1

@ walk_region Machine m Region r ( Vec i ) in ( Vec i ) seen → i {
    : ( Vec i ) f ( vec_zeroed [i] FA_SETS )
    : ~ i b0 ( rg_block_at r ( reg_pc m ) )
    ? < b0 0 { ^ LEFT } {}
    ( rg_facts_at in b0 f )
    ? ! ( all_true m f 0 ) { ^ ? . r bold LEFT UNTRUE } {}
    : ~ i steps 0  // since the bounds last started from nothing
    : ~ i blocks 0
    ~ < blocks 1000 {
        = blocks + blocks 1
        : i last ( iv_at . r last b0 )
        : ~ i k ( iv_at . r first b0 )
        ~ < k last {
            : Ins n ( rg_ins r k )
            ? != ( machine_run m 1 ) STOP_LIMIT { ^ LEFT } {}
            = steps + steps 1
            ( fa_step f n )
            // (an access tells of its base, everything else of its result)
            ? ! ( all_true m f steps ) { ^ UNTRUE } {}
            = k + k 1
        }
        : i t ( iv_at . r term b0 )
        // what is called runs until it comes back, if it does
        : i after ( iv_at . r next b0 )
        ? & | == t T_CALL == t T_ICALL >= after 0 {
            : i back ( iv_at . r pc ( iv_at . r first after ) )
            : ~ i most 2000
            ~ & > most 0 != ( reg_pc m ) back {
                ? != ( machine_run m 1 ) STOP_LIMIT { ^ LEFT } {}
                = most - most 1
            }
            // generated code starts anew there, with nothing known
            = steps 0
        } {}
        : i to ( rg_block_at r ( reg_pc m ) )
        ? | < to 0 & != to ( iv_at . r taken b0 ) != to ( iv_at . r next b0 ) { ^ LEFT } {}
        ( rg_facts_at in to f )
        ? ! ( all_true m f steps ) { ^ ? & . r bold > to b0 LEFT UNTRUE } {}
        ( vec_put [i] seen ? > to b0 0 1 + ( vec_at [i] seen ? > to b0 0 1 ) 1 )
        = b0 to
    }
    ^ LEFT
}

@ test_walks Tally t → v {
    : i first ( setting `RV_ENTRY_SEED` 1 )
    : i n ( setting `RV_ENTRY_N` 400 )
    : ( Vec i ) seen ( vec_zeroed [i] 2 )
    : ~ i seed first
    ~ < seed + first n {
        : Gen g ( gen_new + * seed 7046029254386353131 1 ( placed seed ) )
        ( vec_put [i] . g busy 1 & seed 1 )
        ? == % seed 4 0 { ( flow g 250 ) } { ( tight g ) ( tight g ) ( emit g ( encode OP_ECALL 0 0 0 0 ) ) }
        : i size ( vec_len [u] . g code )
        : Machine m ( machine_new ( machine_user_bits ) 4096 )
        ( mem_map m ( code_at g ) 65536 ( RX ) )
        ( mem_map m ( data_at g ) 16384 | PG_R PG_W )
        ( mem_write m ( code_at g ) ( slice_from_vec [u] . g code ) T )
        : ~ i round 0
        ~ < round 40 {
            : ~ i r 1
            ~ < r 32 { ( reg_set m r ( plausible g ) ) = r + r 1 }
            : i pc + ( code_at g ) * 4 ( below g / size 4 )
            ( reg_pc_set m pc )
            // of all there is, or of what has run so far
            : Region rg ( region_find m pc == & round 1 1 != & round 2 0 )
            ? == ( walk_region m rg ( region_facts rg ) seen ) UNTRUE {
                ( check t ( nurl_str_cat4 `program ` ( nurl_str_int seed ) `, a fact is untrue in round ` ( nurl_str_int round ) ) F )
            } { ( check t `the facts hold` T ) }
            = round + round 1
        }
        = seed + seed 1
    }
    // that it went somewhere: ways forward, and back
    ( check t `blocks were walked through` > ( vec_at [i] seen 0 ) * n 20 )
    ( check t `and loops gone round` > ( vec_at [i] seen 1 ) * n 20 )
}

@ main → i {
    : Tally t @ Tally { ( vec_zeroed [i] 2 ) }
    ( test_walks t )
    ^ ( verdict t `walk_test` )
}
