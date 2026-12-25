// tests/fuzz_flow.nu — random programs with the shape of compiled ones.
//
// Functions that call one another, loops inside loops, entered at the top
// or in the middle and left early, pointers that walk and indices that
// scale, jumps through a register. The instructions in between are
// fuzz_core.nu's.

$ `fuzz_core.nu`

// counters of the loops, by depth; x6 is R_LOOP
: i R_OUTER 6
: i R_MIDDLE 7
: i R_INNER 28
// a second scratch register, a pointer that walks and where it stops
: i R_TMP2 29
: i R_WALK 30
: i R_STOP 31

// where functions keep the registers above: past what the accesses of
// `plain` reach
: i SAVE_AT 4201472

@ counter i depth → i { ^ ?? depth { 0 → R_OUTER 1 → R_MIDDLE _ → R_INNER } }

@ jump_to Gen g i rd i to → v { ( emit g ( encode OP_JAL rd 0 0 - to ( here g ) ) ) }

// a jump whose target is not known yet; `land` makes it lead here
@ jump_ahead Gen g → i { : i at ( here g ) ( emit g 0 ) ^ at }

@ land Gen g i at → v { ( patch g at ( encode OP_JAL 0 0 0 - ( here g ) at ) ) }

// The branch left out at `at` leads here; when that is further than one
// reaches, it leads nowhere.
@ land_branch Gen g i at i op i a i c → v {
    : i d - ( here g ) at
    ( patch g at ? < d 4096 ( encode op 0 a c d ) ( encode OP_ADDI 0 0 0 0 ) )
}

// back to `top` while the comparison holds, however far that is
@ branch_back Gen g i op i a i c i top → v {
    : i d - top ( here g )
    ? >= d -4096 { ( emit g ( encode op 0 a c d ) ) ^ v } {}
    : i away ( here g )
    ( emit g 0 )
    ( jump_to g 0 top )
    // the lowest bit of funct3 turns a condition round
    ( patch g away ^^ ( encode op 0 a c 8 ) 4096 )
}

// ── statements ──────────────────────────────────────────────────

@ some Gen g i most → v {
    : ~ i n + 1 ( below g most )
    ~ > n 0 { ( plain g ) = n - n 1 }
}

// `room` bounds how much a statement may nest
@ statement Gen g i depth i room ( Vec i ) funs → v {
    ? <= room 0 { ( some g 4 ) ^ v } {}
    ?? ( below g 12 ) {
        0 → { ( if_else g depth room funs ) }
        1 → { ( if_else g depth room funs ) }
        2 → { ? < depth 3 { ( counted g depth room funs ) } { ( some g 6 ) } }
        3 → { ? < depth 3 { ( counted g depth room funs ) } { ( some g 6 ) } }
        4 → { ? < depth 3 { ( counted g depth room funs ) } { ( some g 6 ) } }
        5 → { ( walk g ) }
        6 → { ( scaled g depth ) }
        7 → { ( call_one g funs ) }
        8 → { ( choose g ) }
        9 → { ? == ( vec_at [i] . g busy 1 ) 0 { ( some g 6 ) } { ( reckless g ) } }
        _ → { ( some g 6 ) }
    }
}

@ statements Gen g i depth i room ( Vec i ) funs → v {
    : ~ i n + 1 ( below g 3 )
    ~ > n 0 { ( statement g depth - room 1 funs ) = n - n 1 }
}

@ if_else Gen g i depth i room ( Vec i ) funs → v {
    : i at ( here g )
    : i op ( any_branch g )
    : i a ( src g )
    : i c ( src g )
    ( emit g 0 )
    ( statements g depth room funs )
    ? == ( below g 2 ) 0 { ( land_branch g at op a c ) ^ v } {}
    : i out ( jump_ahead g )
    ( land_branch g at op a c )
    ( statements g depth room funs )
    ( land g out )
}

// A loop of a few rounds, entered at its top or in its middle, perhaps with
// a way out of it; counting down to zero, or up, as a word, to a bound.
@ counted Gen g i depth i room ( Vec i ) funs → v {
    : i c ( counter depth )
    : i rounds + 1 ( below g 7 )
    : b up == ( below g 2 ) 0
    ( emit g ( encode OP_ADDI c 0 0 ? up 0 rounds ) )
    : i in ? == ( below g 3 ) 0 ( jump_ahead g ) 0
    : i top ( here g )
    ( statements g + depth 1 room funs )
    ? != in 0 { ( land g in ) } {}
    : ~ i out 0
    : ~ i op 0
    : i a ( src g )
    ? == ( below g 3 ) 0 { = out ( here g ) = op ( any_branch g ) ( emit g 0 ) } {}
    ( statements g + depth 1 room funs )
    ? up {
        ( emit g ( encode OP_ADDIW c c 0 1 ) )
        ( emit g ( encode OP_ADDI R_TMP 0 0 rounds ) )
        ( branch_back g ? == ( below g 2 ) 0 OP_BLT OP_BLTU c R_TMP top )
    } {
        ( emit g ( encode OP_ADDI c c 0 -1 ) )
        ( branch_back g OP_BNE c 0 top )
    }
    ? != out 0 { ( land_branch g out op a ( src g ) ) } {}
}

@ load_or_store Gen g i base i off → v {
    ?? ( below g 7 ) {
        0 → { ( emit g ( encode OP_LD ( dest g ) base 0 off ) ) }
        1 → { ( emit g ( encode OP_LW ( dest g ) base 0 off ) ) }
        2 → { ( emit g ( encode OP_SD 0 base ( src g ) off ) ) }
        3 → { ( emit g ( encode OP_SW 0 base ( src g ) off ) ) }
        4 → { ( emit g ( encode OP_FLD ( src g ) base 0 off ) ) }
        5 → { ( emit g ( encode OP_FSD 0 base ( src g ) off ) ) }
        _ → { ( emit g ( encode OP_FLW ( src g ) base 0 off ) ) }
    }
}

// a pointer walks through the data up to where it stops
@ walk Gen g → v {
    : i step * 4 + 1 ( below g 6 )
    ( load_const g R_WALK + ( data_at g ) + 2048 ( below g 2048 ) )
    ( emit g ( encode OP_ADDI R_STOP R_WALK 0 * step + 1 ( below g 9 ) ) )
    : i top ( here g )
    ( load_or_store g R_WALK - ( below g 256 ) 128 )
    ( some g 3 )
    ? == ( below g 2 ) 0 { ( load_or_store g R_WALK - ( below g 256 ) 128 ) } {}
    ( emit g ( encode OP_ADDI R_WALK R_WALK 0 step ) )
    ( emit g ( encode OP_BNE 0 R_WALK R_STOP - top ( here g ) ) )
}

// an element by the number of the round
@ scaled Gen g i depth → v {
    ? >= depth 3 { ( some g 3 ) ^ v } {}
    : i c ( counter depth )
    : i sh ( below g 4 )
    : i rounds + 1 ( below g 12 )
    ( load_const g R_WALK + ( data_at g ) + 2048 ( below g 2048 ) )
    ( emit g ( encode OP_ADDI c 0 0 0 ) )
    : i top ( here g )
    ( emit g ( encode OP_SLLI R_TMP2 c 0 sh ) )
    ( emit g ( encode ? == ( below g 4 ) 0 OP_SUB OP_ADD R_TMP2 R_WALK R_TMP2 0 ) )
    ( load_or_store g R_TMP2 - ( below g 64 ) 32 )
    ( some g 3 )
    ( emit g ( encode ? == ( below g 2 ) 0 OP_ADDI OP_ADDIW c c 0 1 ) )
    ( emit g ( encode OP_ADDI R_TMP 0 0 rounds ) )
    ( emit g ( encode OP_BNE 0 c R_TMP - top ( here g ) ) )
}

// one of four ways through a register, all of them meeting again
@ choose Gen g → v {
    ( emit g ( encode OP_ANDI R_TMP ( src g ) 0 3 ) )
    ( emit g ( encode OP_SLLI R_TMP R_TMP 0 2 ) )
    : i base ( here g )
    ( emit g ( encode OP_AUIPC R_TMP2 0 0 0 ) )
    ( emit g ( encode OP_ADD R_TMP2 R_TMP2 R_TMP 0 ) )
    ( emit g ( encode OP_JALR 0 R_TMP2 0 12 ) )
    : ( Vec i ) ways ( vec_new [i] )
    : ~ i k 0
    ~ < k 4 { ( vec_push [i] ways ( jump_ahead g ) ) = k + k 1 }
    : ( Vec i ) ends ( vec_new [i] )
    = k 0
    ~ < k 4 {
        ( land g ( vec_at [i] ways k ) )
        ( some g 3 )
        ( vec_push [i] ends ( jump_ahead g ) )
        = k + k 1
    }
    = k 0
    ~ < k 4 { ( land g ( vec_at [i] ends k ) ) = k + k 1 }
}

// ── what most programs do not do ─────────────────────────────────

@ reckless Gen g → v {
    ?? ( below g 12 ) {
        0 → { ( run_off g ) }
        1 → { ( wild_address g ) }
        _ → { ( rewrite g ) }
    }
}

// A pointer walks out of the data: somewhere on the way an access faults,
// after a number of rounds that went well.
@ run_off Gen g → v {
    : i step * 4 + 1 ( below g 500 )
    ( load_const g R_WALK + ( data_at g ) + 4096 ( below g 4096 ) )
    : i top ( here g )
    ( some g 3 )
    ( load_or_store g R_WALK - ( below g 256 ) 128 )
    ( some g 2 )
    ( emit g ( encode OP_ADDI R_WALK R_WALK 0 step ) )
    ( jump_to g 0 top )
}

// an access through whatever a register holds
@ wild_address Gen g → v { ( load_or_store g ( src g ) - ( below g 4096 ) 2048 ) }

// Replace an instruction that has run, may run again, or is the very next
// one.
@ rewrite Gen g → v {
    : i known ( vec_len [i] . g sites )
    : b ahead | == known 0 == ( below g 3 ) 0
    : i word ( encode OP_ADDI ( dest g ) ( src g ) 0 ( below g 1024 ) )
    ( load_const g R_TMP2 word )
    // the address is two instructions long, the store a third
    : i at ? ahead + ( here g ) 12 ( vec_at [i] . g sites ( below g known ) )
    ( load_const g R_TMP at )
    ( emit g ( encode OP_SW 0 R_TMP R_TMP2 0 ) )
    ? ahead {
        ( vec_push [i] . g sites ( here g ) )
        ( emit g ( encode OP_ADDI ( dest g ) ( src g ) 0 ( below g 1024 ) ) )
    } {}
}

// ── functions ───────────────────────────────────────────────────

@ call_one Gen g ( Vec i ) funs → v {
    : i n ( vec_len [i] funs )
    ? == n 0 { ( some g 3 ) ^ v } {}
    : i to ( vec_at [i] funs ( below g n ) )
    ? == ( below g 2 ) 0 { ( jump_to g 1 to ) ^ v } {}
    // the long form, and through any register that is not one that returns
    ( emit g ( encode OP_AUIPC R_TMP2 0 0 0 ) )
    ( emit g ( encode OP_JALR 1 R_TMP2 0 - to - ( here g ) 4 ) )
}

// Anything, and more often what a loop's assumptions are true of at first, for
// else no walk would get far into one: an address, a small number, or one that
// is within bounds once and not when it is added again and again.
@ plausible Gen g → i {
    ^ ?? ( below g 6 ) {
        0 → ( value g )
        1 → - ( below g 4096 ) 2048
        2 → << 1 ( below g 63 )
        3 → - 0 << 1 ( below g 63 )
        _ → + ( data_at g ) ( below g 16384 )
    }
}

// A tight loop that works on four registers and takes any of them for an
// address: what a loop may grant itself, and what it may not.
@ tight Gen g → v {
    : i top ( here g )
    : ~ i left + 3 ( below g 6 )
    ~ > left 0 {
        : i d + 10 ( below g 4 )
        : i a + 10 ( below g 4 )
        : i c + 10 ( below g 4 )
        ( emit g ?? ( below g 12 ) {
            0 → ( encode OP_LD 14 a 0 * 8 ( below g 8 ) )
            1 → ( encode OP_SD 0 a 14 * 8 ( below g 8 ) )
            2 → ( encode OP_ADD d a c 0 )
            3 → ( encode OP_ADD d a c 0 )
            4 → ( encode OP_SUB d a c 0 )
            5 → ( encode ? == ( below g 2 ) 0 OP_OR OP_XOR d a c 0 )
            6 → ( encode OP_ADDI d a 0 - ( below g 4096 ) 2048 )
            7 → ( encode OP_ADDI d d 0 * 8 ( below g 200 ) )
            8 → ( encode OP_SLLI d a 0 ( below g 5 ) )
            9 → ( encode OP_SRLI d a 0 + 24 ( below g 12 ) )
            10 → ( encode OP_ADDIW d a 0 ( below g 2048 ) )
            _ → ( encode OP_LW d a 0 * 4 ( below g 8 ) )
        } )
        = left - left 1
    }
    ( emit g ( encode OP_ADDI 6 6 0 -1 ) )
    ( emit g ( encode OP_BNE 0 6 0 - top ( here g ) ) )
}

// the registers a function keeps for its caller
@ kept i k → i { ^ ?? k { 0 → 1 1 → R_OUTER 2 → R_MIDDLE 3 → R_INNER 4 → R_WALK _ → R_STOP } }

@ keep Gen g i op i fun → v {
    ( load_const g R_TMP + SAVE_AT * fun 64 )
    : ~ i k 0
    ~ < k 6 {
        ( emit g ? == op OP_SD ( encode OP_SD 0 R_TMP ( kept k ) * k 8 ) ( encode OP_LD ( kept k ) R_TMP 0 * k 8 ) )
        = k + k 1
    }
}

@ flow Gen g i count → v {
    // ra and the shape's own registers are nobody else's to write
    ( vec_put [i] . g busy 0 | | | | << 1 1 << 1 R_MIDDLE << 1 R_INNER << 1 R_TMP2 | << 1 R_WALK << 1 R_STOP )
    : ( Vec i ) funs ( vec_new [i] )
    : i to_main ( jump_ahead g )
    : i many ( below g 5 )
    : ~ i f 0
    ~ < f many {
        : i at ( here g )
        ( keep g OP_SD f )
        ( statements g 0 3 funs )
        ( keep g OP_LD f )
        ( emit g ( encode OP_JALR 0 1 0 0 ) )
        ( vec_push [i] funs at )
        = f + f 1
    }
    ( land g to_main )
    ~ < ( vec_len [u] . g code ) * count 4 { ( statement g 0 4 funs ) }
}
