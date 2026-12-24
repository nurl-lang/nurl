// tests/facts_test.nu — is what the translator believes of a value so?
//
// An access to memory goes without a comparison where facts.nu says that its
// address cannot get past the guard areas. So what facts.nu says has to be
// true of every value a guest can make. It is checked here one instruction at
// a time: for each instruction on integers, for each set of facts its sources
// may come with, and for the values at the edges of what these facts allow,
// the machine computes the result, and the result has to be what the facts
// about it say. The other instructions are checked for what they load, convert
// or compare, and for the NaN their floating-point results may be.
//
// One step is enough, for the bounds of the facts move with the number of
// instructions: at most 2^11 a step, and a run has at most 2^20 of them.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `../src/run.nu`
$ `../src/encode.nu`
$ `check.nu`

: i STEP 2048  // what one instruction may move a bound by

// how far out a NEAR and a WIDE value may be once a run has moved them by `d`
@ near_by i d → i { ^ + 4294971392 d }

@ wide_by i d → i { ^ + 300647718912 d }

@ within i x i lo i hi → b { ^ & >= x lo <= x hi }

// Which facts are true of x on a machine whose memory lies in [low, top)? A
// bit each, as in facts.nu.
@ true_of i x i low i top i d → i {
    : i word ? == x ( sx32 x ) 1 0
    : i small ? ( within x - -17179869184 d + 17179869184 d ) 2 0
    : i near ? ( within x - low ( near_by d ) + top ( near_by d ) ) 4 0
    : i wide ? ( within x - low ( wide_by d ) + top ( wide_by d ) ) 8 0
    : i span ? ( within x - -292057776128 d + 292057776128 d ) 16 0
    ^ | | | | word small near wide span
}

// numbers at the edges, on both sides of zero
@ edges i low i top i d → ( Vec i ) {
    : ( Vec i ) o ( vec_new [i] )
    : [i at [i | 0 1 2 2047 2147483647 2147483648 4294967295 4294967296 8589934592 17179869183 17179869184 34359738368 137438953472 274877906943 274877906944 292057776128 1099511627776 4611686018427387904 9223372036854775807]
    ~ x at { ( vec_push [i] o x ) ( vec_push [i] o - 0 x ) }
    ( vec_push [i] o + 17179869184 d ) ( vec_push [i] o - -17179869184 d )
    ( vec_push [i] o + 292057776128 d ) ( vec_push [i] o - -292057776128 d )
    ( vec_push [i] o - top 1 ) ( vec_push [i] o low )
    ( vec_push [i] o + top ( near_by d ) ) ( vec_push [i] o - low ( near_by d ) )
    ( vec_push [i] o + top ( wide_by d ) ) ( vec_push [i] o - low ( wide_by d ) )
    ^ o
}

// the sets of facts a value may come with
@ comes_with → ( Vec i ) {
    : ( Vec i ) o ( vec_new [i] )
    : [i sets [i | 0 M_WORD M_SMALL M_NEAR M_WIDE M_SPAN | M_SMALL M_NEAR | M_WIDE M_SPAN | M_SMALL M_WIDE]
    ~ x sets { ( vec_push [i] o x ) }
    ^ o
}

// what facts.nu says of x7 after `n`, for each pair of what x5 and x6 come with
@ claims Ins n → ( Vec i ) {
    : ( Vec i ) sets ( comes_with )
    : ( Vec i ) o ( vec_new [i] )
    ~ a sets {
        ~ c sets {
            : ( Vec i ) f ( vec_zeroed [i] FA_SETS )
            ( fa_put f 5 a )
            ( fa_put f 6 c )
            ( fa_step f n )
            ( vec_push [i] o ( fa_all f 7 ) )
        }
    }
    ^ o
}

// `word` puts something into x7 that it makes of x5 and, when it takes `two`,
// of x6.
@ test_one Tally t Machine m i word b two i low i top i d s name → v {
    : ( Vec i ) code ( vec_new [i] )
    ( vec_push [i] code word )
    ( put_words m CODE code )
    : ( Vec i ) says ( claims ( decode word ) )
    : ( Vec i ) sets ( comes_with )
    : i n ( vec_len [i] sets )
    : ( Vec i ) xs ( edges low top d )
    : ( Vec i ) other ? two ( edges low top d ) ( vec_zeroed [i] 1 )
    : ~ i wrong 0
    ~ a xs {
        : i ta ( true_of a low top d )
        ~ c other {
            : i tc ( true_of c low top d )
            ( reg_set m 5 a )
            ( reg_set m 6 c )
            ( reg_pc_set m CODE )
            ( machine_run m 1 )
            : i holds ( true_of ( reg_get m 7 ) low top + d STEP )
            : ~ i k 0
            ~ < k * n n {
                : i sa ( vec_at [i] sets / k n )
                : i sc ( vec_at [i] sets % k n )
                ? & & == 0 & sa ~ ta == 0 & sc ~ tc != 0 & ( vec_at [i] says k ) ~ holds { = wrong + wrong 1 } {}
                = k + k 1
            }
        }
    }
    ( eq t name wrong 0 )
}

// Every operation on integer registers alone, with constants at their ends
// and every shift.
@ test_all Tally t i low i top i d → v {
    : Machine m ( machine_new 24 16 )
    ( mem_map m CODE 4096 ( RX ) )
    : ~ i op 1
    ~ <= op OP_COUNT {
        : i cl ( isa_class op )
        : String name ( string_from `after ` )
        ( string_push_str name ( isa_name op ) )
        ? | | | | | | == cl CL_ALU == cl CL_ALUW == cl CL_MUL == cl CL_MULW == cl CL_DIV == cl CL_DIVW == cl CL_REMW {
            ( test_one t m ( encode op 7 5 6 0 ) T low top d ( string_data name ) )
        } {}
        ? | == cl CL_ALUI == cl CL_ALUWI {
            : i p ( isa_p1 op )
            ? | | == p P_SLL == p P_SRL == p P_SRA {
                : ~ i k 0
                ~ < k ? == cl CL_ALUI 64 32 { ( test_one t m ( encode op 7 5 0 k ) F low top d ( string_data name ) ) = k + k 1 }
            } {
                : [i ends [i | -2048 -1 0 1 2047]
                ~ k ends { ( test_one t m ( encode op 7 5 0 k ) F low top d ( string_data name ) ) }
            }
        } {}
        = op + op 1
    }
}

// Which facts are true of the 64 bits x of a floating-point register?
@ pure_of i x → i {
    : b nan > & x 9223372036854775807 9218868437227405312
    : i lo & x 4294967295
    : b nan_s > & lo 2147483647 2139095040
    ^ | ? | ! nan == x 9221120237041090560 1 0 ? & == >> x 32 -1 | ! nan_s == lo 2143289344 2 0
}

// The operations that read memory or floating-point registers. All of the
// latter hold what is loaded, and what is known of f5 is `pure`.
@ test_other Tally t Machine m i op i raw i pure ( Vec i ) xs → v {
    : i cl ( isa_class op )
    : b access | | | | | | == cl CL_LOAD == cl CL_STORE == cl CL_FLOAD == cl CL_FSTORE == cl CL_LR == cl CL_SC == cl CL_AMO
    : ( Vec i ) code ( vec_new [i] )
    ( vec_push [i] code raw )
    ( put_words m CODE code )
    : ( Vec i ) data ( vec_zeroed [i] 2 )
    : ( Vec i ) f ( vec_zeroed [i] FA_SETS )
    ( fa_put f 37 pure )
    ( fa_step f ( decode raw ) )
    : ~ i wrong 0
    ~ a xs {
        ? == 0 & pure ~ ( pure_of a ) {
            ~ c xs {
                ( vec_put [i] data 0 & a 4294967295 )
                ( vec_put [i] data 1 & >> a 32 4294967295 )
                ( put_words m DATA data )
                ( reg_set m 5 ? access DATA c )
                ( reg_set m 6 c )
                ( freg_set m 5 a )
                ( freg_set m 6 c )
                ( reg_pc_set m CODE )
                ( machine_run m 1 )
                ? != 0 & ( fa_all f 7 ) ~ ( true_of ( reg_get m 7 ) 0 4096 STEP ) { = wrong + wrong 1 } {}
                ? != 0 & ( fa_all f 5 ) ~ ( true_of ( reg_get m 5 ) 0 4096 STEP ) { = wrong + wrong 1 } {}
                ? != 0 & ( fa_all f 39 ) ~ ( pure_of ( freg_get m 7 ) ) { = wrong + wrong 1 } {}
            }
        } {}
    }
    ( eq t ( nurl_str_cat `after ` ( isa_name op ) ) wrong 0 )
}

@ test_others Tally t → v {
    : Machine m ( machine_new 24 16 )
    ( mem_map m CODE 4096 ( RX ) )
    ( mem_map m DATA 4096 | PG_R PG_W )
    : ( Vec i ) xs ( edges 0 4096 0 )
    // RISC-V's NaNs and others, as doubles and as boxed singles; and a one
    : [i nans [i | 9221120237041090560 -2251799813685248 9218868437227405313 9218868437227405312 -2151677952 -2139095039 -2143289344 -8388607 -4194304 -1082130432 4607182418800017408]
    ~ x nans { ( vec_push [i] xs x ) }
    : ~ i op 1
    ~ <= op OP_COUNT {
        : i cl ( isa_class op )
        ? | & >= cl CL_LR <= cl CL_FCVT_FF | == cl CL_LOAD == cl CL_STORE {
            ( test_other t m op ( encode op 7 5 6 0 ) 0 xs )
            // a sign taken from the same register makes a copy
            ? == cl CL_FSGN {
                : ~ i pure 0
                ~ < pure 4 { ( test_other t m op ( encode op 7 5 5 0 ) pure xs ) = pure + pure 1 }
            } {}
        } {}
        = op + op 1
    }
}

@ test_constants Tally t i low i top → v {
    : ( Vec i ) xs ( edges low top 0 )
    ~ x xs { ( eq t `what is known of a constant` & ( fa_const x ) ~ ( true_of x low top 0 ) 0 ) }
}

@ main → i {
    : Tally t @ Tally { ( vec_zeroed [i] 2 ) }
    // at the end of a run a WIDE address, its instruction's own constant and
    // eight bytes still lie in front of the end of the guard area
    ( check t `the guard areas are wide enough` < + + ( wide_by * STEP 1048576 ) STEP 8 GUARD )
    // memory as small as it gets, a common size, and as large as it gets
    : [i tops [i | 4096 16777216 4294967296 274877906944]
    ~ top tops {
        ( test_constants t 0 top )
        : [i moved [i | 0 1073741824 2147479552]
        ~ d moved { ( test_all t 0 top d ) }
    }
    ( test_others t )
    ^ ( verdict t `facts_test` )
}
