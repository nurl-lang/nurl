// packages/video/src/enc_mode.nu — how each macroblock is coded.
//
// Candidates are first held against each other by their transformed
// difference and an estimate of their bits; the few that are left are coded
// for trial, and the one with the least squared error plus lambda times bits
// is coded once more with care and written.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `h264_state.nu`
$ `h264_slice.nu`
$ `h264_tables.nu`
$ `h264_deblock.nu`
$ `h264_motion.nu`
$ `h264_inter.nu`
$ `h264_mb.nu`
$ `enc_pen.nu`
$ `enc_cost.nu`
$ `enc_state.nu`
$ `enc_code.nu`
$ `enc_write.nu`
$ `enc_motion.nu`
$ `enc_guess.nu`
$ `enc_intra.nu`

inline @ __em_bits inout E4Work w i n → i { ^ >> * . w price n 8 }

// ── Weighing ────────────────────────────────────────────────────────

// The squared error of what stands where the picture is made.
simd @ __em_error inout E4Work w inout E4Scene sc → i {
    : i step . . sc h step
    : i half / step 2
    : i at . . w k at_y
    : i at_c . . w k at_c
    ^ + ( _e4_ssd . sc y at step . . . sc h r y at step 16 16 )
    + ( _e4_ssd . sc cb at_c half . . . sc h r cb at_c half 8 8 ) ( _e4_ssd . sc cr at_c half . . . sc h r cr at_c half 8 8 )
}

// …of the prediction alone.
simd @ __em_guess_error inout E4Work w inout E4Scene sc → i {
    : i step . . sc h step
    : i half / step 2
    : ( Slice u ) guess ( slice_from_vec [u] . w guess )
    ^ + ( _e4_ssd . sc y . . w k at_y step guess 0 16 16 16 )
    + ( _e4_ssd . sc cb . . w k at_c half guess 256 16 8 8 ) ( _e4_ssd . sc cr . . w k at_c half guess 264 16 8 8 )
}

// What the macroblock's bits would be, in parts, as it stands.
simd @ __em_spent inout E4Work w inout E4Scene sc E4Pen p → i {
    : ( Slice u ) state ( slice_from_vec [u] . w states )
    : i _n ( slice_copy [u] ( slice_window [u] state 0 512 ) ( slice_window [u] . p state 0 512 ) )
    : ~ E4Pen dry p
    = . dry state state
    = . dry dry T
    = . dry spent 0
    ( _e4_write w sc dry )
    ^ . dry spent
}

inline @ __em_joint inout E4Work w i error i spent → f { ^ + # f error * . w lambda / # f spent # f E4_BIT }

// ── Motion, written down ────────────────────────────────────────────

@ __em_word inout E4Scene sc i list i ref → i32 {
    ? < ref 0 { ^ # i32 -1 } {}
    ^ # i32 + * 32 . ( slice_at [E4Look] . sc looks + ref ? == list 0 0 . . sc h refs0 ) uid ref
}

// One block's motion in list `list`; `x` … in blocks of four samples.
inline @ __em_put inout E4Work w inout E4Scene sc i list i x i y i wide i high i ref i32 mv → v {
    ( _h4_set_ref . . . sc h r motion . . w k words list x y wide high ( __em_word sc list ref ) )
    ( _h4_set_mv . . . sc h r motion . . w k words list x y wide high ? < ref 0 # i32 0 mv )
}

@ __em_keep ( Slice i32 ) from i at ( Slice i32 ) to i place → v {
    : i _n ( slice_copy [i32] ( slice_window [i32] to place H4_MOTION ) ( slice_window [i32] from at H4_MOTION ) )
}

inline @ __em_spot inout E4Work w inout E4Scene sc → H4Spot { ^ @ H4Spot { . . w k words * H4_MOTION . . sc h w . . w k near } }

// What the flags of a macroblock that moves are, by how it is cut.
@ __em_flags i cut → i { ^ ? == cut 0 | H4_WHOLE H4_QUARTERS H4_QUARTERS }

// The flags of direct motion, that of all quarters.
@ __em_direct_flags inout E4Work w inout E4Scene sc → i {
    ^ | | H4_DIRECT * 15 H4_DIRECT8 | H4_QUARTERS ? ( _h4_uniform . . . sc h r motion . . w k words ) H4_WHOLE 0
}

// ── The search over partitions ──────────────────────────────────────

// Guesses for a search in look `n`: how the neighbours move, how the small
// pictures say it does, and not at all.
: i __EM_GUESSES 480

simd @ __em_guesses inout E4Work w inout E4Scene sc i list i n → i {
    : ( Slice i32 ) o ( slice_window [i32] ( slice_from_vec [i32] . w found ) __EM_GUESSES 16 )
    : ( Slice i32 ) mo . . . sc h r motion
    : i at + . . w k words * 16 list
    : i row * H4_MOTION . . sc h w
    : i addr . . w k addr
    ( slice_put [i32] o 0 # i32 0 )
    ( slice_put [i32] o 1 ( slice_at [i32] . sc hints + * n . sc size addr ) )
    : ~ i count 2
    ? . . . w k near left { ( slice_put [i32] o count ( slice_at [i32] mo + - at H4_MOTION 3 ) ) = count + count 1 } {}
    ? . . . w k near top { ( slice_put [i32] o count ( slice_at [i32] mo + - at row 12 ) ) = count + count 1 } {}
    ? . . . w k near right { ( slice_put [i32] o count ( slice_at [i32] mo + + - at row H4_MOTION 12 ) ) = count + count 1 } {}
    ^ count
}

inline @ __em_ref_bits inout E4Work w i refs i ref → i { ^ ? < refs 2 0 ( __em_bits w ? == ref 0 1 + 1 * 2 ref ) }

// Look for block `o`, (x, y, wide, high) in blocks of four samples, in place
// `ref` of list `list`. The first `guesses` of the guesses are used.
simd @ __em_look inout E4Work w inout E4Scene sc E4Room room i list i ref E4Block o i guesses i steps → E4Found {
    : i32 guess ( _h4_guess . . . sc h r motion ( __em_spot w sc ) list / . o x 4 / . o y 4 / . o w 4 / . o h 4 ref )
    : ~ E4Quest q ( _e4_quest w sc + ref ? == list 0 0 . . sc h refs0 o guess room )
    ^ ( _e4_search q ( slice_window [i32] ( slice_from_vec [i32] . w found ) __EM_GUESSES 16 ) guesses steps . sc effort )
}

inline @ __em_guess_put inout E4Work w i k i32 mv → v { ( vec_put [i32] . w found + __EM_GUESSES k mv ) }

// ── Coding for trial and for good ───────────────────────────────────

// Code the difference to `guess` with the transform that is asked for. The
// macroblock's flags and motion are set.
inline @ __em_code_inter inout E4Work w inout E4Scene sc b eight ( Slice u ) state → v {
    ( _e4_luma w sc eight state )
    ( _e4_chroma w sc state )
}

: E4Choice { f joint i kind i parts b eight b intra }

// Try the way of moving that stands, with both transforms.
simd @ __em_try_inter inout E4Work w inout E4Scene sc E4Pen p E4Choice so i kind i parts → E4Choice {
    = . w kind kind
    = . w parts parts
    : ~ E4Choice best so
    : i flags . . w k kind
    : ~ i t 0
    ~ < t 2 {
        = . . w k kind flags
        = . . w k cbp 0
        ? == t 0 { ( __em_code_inter w sc T . p state ) } { ( _e4_luma w sc F . p state ) }
        : b eight == t 0
        : f j ( __em_joint w ( __em_error w sc ) ( __em_spent w sc p ) )
        ? < j . best joint { = best @ E4Choice { j kind parts eight F } } {}
        // without coefficients the transforms are one
        = t ? == 0 & . . w k cbp 15 2 + t 1
    }
    ^ best
}

// ── From the neighbours ─────────────────────────────────────────────

simd @ __em_try_intra inout E4Work w inout E4Scene sc E4Pen p E4Choice so b eight → E4Choice {
    : f j ( __em_joint w ( __em_error w sc ) ( __em_spent w sc p ) )
    ? < j . so joint { ^ @ E4Choice { j . w kind 0 eight T } } {}
    ^ so
}

// The intra ways that may be better than `so`. `rival` is the cost of the
// best way of moving, as transformed difference and bits.
simd @ __em_intra inout E4Work w inout E4Scene sc E4Pen p E4Choice so i rival → E4Choice {
    : i whole ( _e4_whole_mode w sc )
    // (a macroblock that moves well is no better off here, though its parts
    // might be; a B picture's hardly ever are)
    ? > whole ? == . . sc h kind H4_B rival + rival / rival 2 { ^ so } {}
    ( _e4_chroma_mode_best w sc )
    = . . w k cbp 0
    = . . w k kind H4_I16
    ( _e4_chroma_intra w sc . p state )
    : ~ E4Choice best so
    : i bar ? < rival 1000000000 + rival / rival 4 rival
    ? < whole bar {
        ( _e4_i16 w sc . p state )
        = best ( __em_try_intra w sc p best F )
    } {}
    : i most ? < + whole / whole 8 bar + whole / whole 8 bar
    : i eights ( _e4_directions w sc T most . p state )
    ? <= eights most { = best ( __em_try_intra w sc p best T ) } {}
    : i least ? < eights whole eights whole
    : i limit ? < + least / least 8 bar + least / least 8 bar
    : i fours ( _e4_directions w sc F limit . p state )
    ? <= fours limit { = best ( __em_try_intra w sc p best F ) } {}
    ^ best
}

// ── Written for good ────────────────────────────────────────────────

// The macroblock moves as nothing said has it: `guess` is what it is.
simd @ __em_skip inout E4Work w inout E4Scene sc inout E4Pen p → v {
    : i step . . sc h step
    : ( Slice u ) guess ( slice_from_vec [u] . w guess )
    ( _h4_copy guess 0 16 . . . sc h r y . . w k at_y step 16 16 )
    ( _h4_copy guess 256 16 . . . sc h r cb . . w k at_c / step 2 8 8 )
    ( _h4_copy guess 264 16 . . . sc h r cr . . w k at_c / step 2 8 8 )
    = . w kind E4_SKIP
    = . . w k kind | H4_SKIP ? == . . sc h kind H4_P H4_WHOLE ( __em_direct_flags w sc )
    = . . w k cbp 0
    ( _h4_mb_no_counts . w k . sc h )
    ( _h4_mb_fill . . . sc h m mvd * . . w k seat 64 64 0 )
    ( __em_done w sc p )
}

@ __em_done inout E4Work w inout E4Scene sc inout E4Pen p → v {
    ( _e4_write w sc p )
    ? == 0 & . . w k kind H4_INTRA {
        ( _h4_mb_fill . . . sc h m mode * . . w k seat 16 16 2 )
        = . . w k mode_chroma 0
        // which transform is only said where there is something to transform
        ? == 0 & . . w k cbp 15 { = . . w k kind & . . w k kind ~ H4_DCT8 } {}
    } {}
    ( _h4_mb_note . w k . sc h )
}

// Code it as `c` says. How it moves stands in `best`; `still` is the vector
// of a skipped one in a P slice.
simd @ __em_finish inout E4Work w inout E4Scene sc inout E4Pen p E4Choice c i32 still → v {
    = . w careful T
    = . . w k cbp 0
    ? . c intra {
        ? == . c kind E4_I16 { ( _e4_i16 w sc . p state ) } { ( _e4_nxn w sc . c eight . p state ) }
        ( _e4_chroma_intra w sc . p state )
        = . w kind . c kind
        = . w careful F
        ( __em_done w sc p )
        ^
    } {}
    ( __em_keep ( slice_from_vec [i32] . w best ) * 4 H4_MOTION . . . sc h r motion . . w k words )
    = . w kind . c kind
    = . w parts . c parts
    : i slice . . sc h kind
    : b direct & == slice H4_B | == . c kind 0 == . c kind E4_SKIP
    : i cut ? direct ? ( _h4_uniform . . . sc h r motion . . w k words ) 0 3 ? == . c kind E4_SKIP 0 ( _e4_cut . c kind slice )
    ( _e4_predict w sc cut )
    ? == . c kind E4_SKIP { = . w careful F ( __em_skip w sc p ) ^ } {}
    = . . w k kind ? direct ( __em_direct_flags w sc ) ( __em_flags cut )
    ? & == slice H4_B == . c kind 22 {
        : ~ i q 0
        ~ < q 4 {
            ? == 0 ( _e4_uses 22 . c parts slice q ) { = . . w k kind | . . w k kind << H4_DIRECT8 q } {}
            = q + q 1
        }
    } {}
    ( __em_code_inter w sc . c eight . p state )
    = . w careful F
    ? == 0 & . . w k cbp 63 {
        // nothing is left to say, if it moves as it would unsaid
        : ( Slice i32 ) mo . . . sc h r motion
        : i at . . w k words
        ? | direct & & == slice H4_P == . c kind 0 & == ( slice_at [i32] mo at ) still == 0 & # i ( slice_at [i32] mo + at H4_REFS ) 31 { ( __em_skip w sc p ) ^ } {}
    } {}
    ( __em_done w sc p )
}

// ── A slice of its own ──────────────────────────────────────────────

: f __EM_NEVER 1.0e30

simd @ _e4_mb_i inout E4Work w inout E4Scene sc inout E4Pen p → v {
    : E4Choice c ( __em_intra w sc p @ E4Choice { __EM_NEVER E4_I16 0 F T } 1000000000 )
    ( __em_finish w sc p c # i32 0 )
}

: i __EM_ENOUGH 24

// ── P ───────────────────────────────────────────────────────────────

// The two halves of a macroblock cut in way 1 or 2, each looked for from
// where its quarters came from. Answers the cost; the motion stands.
simd @ __em_halves_p inout E4Work w inout E4Scene sc E4Room room i cut i most → i {
    : i refs . . sc h refs0
    : ~ i total ( __em_bits w 3 )
    : ~ i n 0
    ~ < n 2 {
        : E4Block o ? == cut 1 @ E4Block { 0 * 8 n 16 8 } @ E4Block { * 8 n 0 8 16 }
        : i qa ? == cut 1 * 2 n n
        : i qb ? == cut 1 + qa 1 + qa 2
        : i ra # i ( vec_at [i32] . w found + 64 * 4 qa )
        : i rb # i ( vec_at [i32] . w found + 64 * 4 qb )
        ( __em_guess_put w 0 ( vec_at [i32] . w found + 65 * 4 qa ) )
        ( __em_guess_put w 1 ( vec_at [i32] . w found + 65 * 4 qb ) )
        : E4Found fa ( __em_look w sc room 0 ra o 2 4 )
        : ~ E4Found f @ E4Found { . fa mv + . fa cost ( __em_ref_bits w refs ra ) }
        : ~ i ref ra
        ? != ra rb {
            : E4Found fb ( __em_look w sc room 0 rb o 2 4 )
            : i c + . fb cost ( __em_ref_bits w refs rb )
            ? < c . f cost { = f @ E4Found { . fb mv c } = ref rb } {}
        } {}
        = total + total . f cost
        ? > total most { ^ total } {}
        ( __em_put w sc 0 / . o x 4 / . o y 4 / . o w 4 / . o h 4 ref . f mv )
        = n + n 1
    }
    ^ total
}

simd @ _e4_mb_p inout E4Work w inout E4Scene sc inout E4Pen p → v {
    : ( Slice i32 ) mo . . . sc h r motion
    : i at . . w k words
    : ( Slice i32 ) best ( slice_from_vec [i32] . w best )
    : E4Room room ( _e4_room w sc )
    : i32 still ( _h4_skip_guess mo ( __em_spot w sc ) )
    : E4Block all @ E4Block { 0 0 16 16 }
    : ~ E4Choice c @ E4Choice { __EM_NEVER 0 0 F F }
    ( __em_put w sc 0 0 0 4 4 0 still )
    ( __em_put w sc 1 0 0 4 4 -1 # i32 0 )
    ? ( _e4_reachable ( slice_window [i32] mo at H4_MOTION ) room ) {
        ( _e4_guess_block w sc all 0 still -1 # i32 0 T )
        = . w kind 0
        = . . w k kind ( __em_flags 0 )
        = . . w k cbp 0
        ( _e4_luma w sc F . p state )
        ? == 0 & . . w k cbp 15 { ( _e4_chroma w sc . p state ) } {}
        ? == 0 & . . w k cbp 63 { ( __em_skip w sc p ) ^ } {}
        = . w kind E4_SKIP
        = c @ E4Choice { ( __em_joint w ( __em_guess_error w sc ) ( __em_spent w sc p ) ) E4_SKIP 0 F F }
        ( __em_keep mo at best * 4 H4_MOTION )
    } {}
    // as one
    : i refs . . sc h refs0
    : ~ E4Found whole @ E4Found { # i32 0 1073741824 }
    : ~ i ref 0
    : ~ i r 0
    ~ < r refs {
        : i n ( __em_guesses w sc 0 r )
        : E4Found f0 ( __em_look w sc room 0 r all n 8 )
        : E4Found f @ E4Found { . f0 mv + . f0 cost ( __em_ref_bits w refs r ) }
        ( vec_put [i32] . w found r . f mv )
        ? < . f cost . whole cost { = whole f = ref r } {}
        = r + r 1
    }
    = whole @ E4Found { . whole mv + . whole cost ( __em_bits w 1 ) }
    ( __em_put w sc 0 0 0 4 4 ref . whole mv )
    ( __em_keep mo at best 0 )
    : ~ i least . whole cost
    : ~ i cut 0
    // in quarters, where the whole leaves something to be gained
    : b well < . whole cost ( __em_bits w __EM_ENOUGH )
    : ~ i fours ? well 1073741824 ( __em_bits w 6 )
    : ~ i q ? well 4 0
    ~ < q 4 {
        : E4Block o @ E4Block { * 8 & q 1 * 4 & q 2 8 8 }
        : ~ E4Found f @ E4Found { # i32 0 1073741824 }
        : ~ i got 0
        = r 0
        ~ < r refs {
            ? | == r ref == r 0 {
                ( __em_guess_put w 0 ( vec_at [i32] . w found r ) )
                ( __em_guess_put w 1 ( vec_at [i32] . w found ? > q 0 + 61 * 4 q r ) )
                : E4Found one ( __em_look w sc room 0 r o 2 4 )
                : i cost + . one cost ( __em_ref_bits w refs r )
                ? < cost . f cost { = f @ E4Found { . one mv cost } = got r } {}
            } {}
            = r + r 1
        }
        ( __em_put w sc 0 / . o x 4 / . o y 4 2 2 got . f mv )
        ( vec_put [i32] . w found + 64 * 4 q # i32 got )
        ( vec_put [i32] . w found + 65 * 4 q . f mv )
        = fours + fours . f cost
        = q + q 1
    }
    ? < fours least { = least fours = cut 3 ( __em_keep mo at best * 3 H4_MOTION ) } {}
    ? < fours + . whole cost / . whole cost 16 {
        = q 1
        ~ < q 3 {
            : i cost ( __em_halves_p w sc room q least )
            ? < cost least { = least cost = cut q ( __em_keep mo at best * q H4_MOTION ) } {}
            = q + q 1
        }
    } {}
    // the best of them, and the plainest
    : ~ i n ? == cut 0 1 0
    ~ < n 2 {
        : i way ? == n 0 cut 0
        ( __em_keep best * way H4_MOTION mo at )
        ( _e4_predict w sc way )
        = . . w k kind ( __em_flags way )
        : E4Choice d ( __em_try_inter w sc p c way 0 )
        ? < . d joint . c joint {
            = c d
            ( __em_keep mo at best * 4 H4_MOTION )
        } {}
        = n ? & == n 0 < . whole cost + least / least 16 1 2
    }
    = c ( __em_intra w sc p c least )
    ( __em_finish w sc p c still )
}

// ── B ───────────────────────────────────────────────────────────────

// What a vector's bits come to for block `o`.
inline @ __em_toll inout E4Work w inout E4Scene sc i list i ref E4Block o i32 mv → i {
    : i32 guess ( _h4_guess . . . sc h r motion ( __em_spot w sc ) list / . o x 4 / . o y 4 / . o w 4 / . o h 4 ref )
    ^ + ( _e4_toll . w price . sc reach - ( _h4_mv_x mv ) ( _h4_mv_x guess ) - ( _h4_mv_y mv ) ( _h4_mv_y guess ) )
    ( __em_ref_bits w ? == list 0 . . sc h refs0 . . sc h refs1 ref )
}

// How a block is predicted, from one list or both.
: E4Both { i uses i ref0 i32 mv0 i ref1 i32 mv1 i cost }

// The best of the first list, the second and both for block `o`, given what
// was found in each.
simd @ __em_both inout E4Work w inout E4Scene sc E4Block o i ref0 E4Found a i ref1 E4Found b i plain i twice → E4Both {
    : ~ E4Both out ? <= . a cost . b cost @ E4Both { 1 ref0 . a mv -1 # i32 0 + . a cost plain } @ E4Both { 2 -1 # i32 0 ref1 . b mv + . b cost plain }
    ( _e4_guess_block w sc o ref0 . a mv ref1 . b mv F )
    : i cost + + ( _e4_guess_cost w sc o ) twice + ( __em_toll w sc 0 ref0 o . a mv ) ( __em_toll w sc 1 ref1 o . b mv )
    ? < cost . out cost { = out @ E4Both { 3 ref0 . a mv ref1 . b mv cost } } {}
    ^ out
}

@ __em_both_put inout E4Work w inout E4Scene sc E4Block o E4Both m → v {
    ( __em_put w sc 0 / . o x 4 / . o y 4 / . o w 4 / . o h 4 . m ref0 . m mv0 )
    ( __em_put w sc 1 / . o x 4 / . o y 4 / . o w 4 / . o h 4 . m ref1 . m mv1 )
}

// The number of a B macroblock's kind: cut in way 1 or 2 whose halves use
// lists `a` and `b`.
@ __em_kind_of i cut i a i b → i {
    : i pair ? == b 3 ? == a 1 4 ? == a 2 5 8 ? == a 3 ? == b 1 6 7 ? == a b - a 1 ? == a 1 2 3
    ^ + + 4 * 2 pair - cut 1
}

// Put the motion of the quarters of `parts` that are direct back.
@ __em_direct_put inout E4Work w inout E4Scene sc i q → v {
    : ( Slice i32 ) d ( slice_from_vec [i32] . w direct )
    : ( Slice i32 ) o ( slice_window [i32] . . . sc h r motion . . w k words H4_MOTION )
    : i block + * 2 & q 1 * 4 & q 2
    : ~ i list 0
    ~ < list 2 {
        : i at + block * 16 list
        ( slice_put [i32] o at ( slice_at [i32] d at ) )
        ( slice_put [i32] o + at 1 ( slice_at [i32] d + at 1 ) )
        ( slice_put [i32] o + at 4 ( slice_at [i32] d + at 4 ) )
        ( slice_put [i32] o + at 5 ( slice_at [i32] d + at 5 ) )
        : i word + + H4_REFS * 4 list q
        ( slice_put [i32] o word ( slice_at [i32] d word ) )
        = list + list 1
    }
}

simd @ _e4_mb_b inout E4Work w inout E4Scene sc inout E4Pen p → v {
    : ( Slice i32 ) mo . . . sc h r motion
    : i at . . w k words
    : ( Slice i32 ) best ( slice_from_vec [i32] . w best )
    : E4Room room ( _e4_room w sc )
    : E4Block all @ E4Block { 0 0 16 16 }
    : ~ E4Choice c @ E4Choice { __EM_NEVER 0 0 F F }
    // as nothing said has it
    ( _h4_direct mo ( __em_spot w sc ) . . sc h direct . . . sc h col frame * H4_MOTION . . w k addr 15 )
    ( __em_keep mo at ( slice_from_vec [i32] . w direct ) 0 )
    : b known ( _e4_reachable ( slice_window [i32] mo at H4_MOTION ) room )
    : ~ i d0 1073741824
    : ~ i d1 1073741824
    : ~ i d2 1073741824
    : ~ i d3 1073741824
    : ~ i least 1073741824
    ? known {
        ( _e4_predict w sc ? ( _h4_uniform mo at ) 0 3 )
        = . w kind 0
        = . . w k kind ( __em_direct_flags w sc )
        = . . w k cbp 0
        ( __em_code_inter w sc F . p state )
        ? == 0 & . . w k cbp 63 { ( __em_skip w sc p ) ^ } {}
        = . w kind E4_SKIP
        = c @ E4Choice { ( __em_joint w ( __em_guess_error w sc ) ( __em_spent w sc p ) ) E4_SKIP 0 F F }
        = . . w k kind ( __em_direct_flags w sc )
        = c ( __em_try_inter w sc p c 0 0 )
        ( __em_keep mo at best * 4 H4_MOTION )
        = d0 ( _e4_guess_cost w sc @ E4Block { 0 0 8 8 } )
        = d1 ( _e4_guess_cost w sc @ E4Block { 8 0 8 8 } )
        = d2 ( _e4_guess_cost w sc @ E4Block { 0 8 8 8 } )
        = d3 ( _e4_guess_cost w sc @ E4Block { 8 8 8 8 } )
        = least + + + d0 d1 + d2 d3 ( __em_bits w 1 )
        // hardly more is left of it than its bits are worth
        ? < least ( __em_bits w __EM_ENOUGH ) { ( __em_finish w sc p c # i32 0 ) ^ } {}
    } {}
    // as one
    : i refs0 . . sc h refs0
    : i refs1 . . sc h refs1
    : ~ E4Found a @ E4Found { # i32 0 1073741824 }
    : ~ E4Found b @ E4Found { # i32 0 1073741824 }
    : ~ i ra 0
    : ~ i rb 0
    : ~ i r 0
    ~ < r refs0 {
        : i n ( __em_guesses w sc 0 r )
        : E4Found f0 ( __em_look w sc room 0 r all n 6 )
        : i cost + . f0 cost ( __em_ref_bits w refs0 r )
        ? < cost . a cost { = a @ E4Found { . f0 mv cost } = ra r } {}
        = r + r 1
    }
    = r 0
    ~ < r refs1 {
        : i n ( __em_guesses w sc 1 + r refs0 )
        : E4Found f0 ( __em_look w sc room 1 r all n 6 )
        : i cost + . f0 cost ( __em_ref_bits w refs1 r )
        ? < cost . b cost { = b @ E4Found { . f0 mv cost } = rb r } {}
        = r + r 1
    }
    : E4Both one ( __em_both w sc all ra a rb b ( __em_bits w 4 ) ( __em_bits w 6 ) )
    ( __em_both_put w sc all one )
    ( __em_keep mo at best 0 )
    // it moves as it would unsaid, needs no coefficients, and nothing found is
    // nearer
    ? & & known == . c kind E4_SKIP <= least . one cost {
        ( __em_finish w sc p c # i32 0 )
        ^
    } {}
    : i kind0 . one uses
    : ~ i cut 0
    : ~ i kind kind0
    : ~ i parts 0
    : i first ? < . one cost least . one cost least
    // in quarters
    : ~ i fours ( __em_bits w 7 )
    : ~ i chosen 0
    : ~ i q 0
    ~ < q 4 {
        : E4Block o @ E4Block { * 8 & q 1 * 4 & q 2 8 8 }
        ( __em_guess_put w 0 . a mv )
        ( __em_guess_put w 1 ? > q 0 ( vec_at [i32] . w found + 61 * 8 q ) . a mv )
        : E4Found f0 ( __em_look w sc room 0 ra o 2 3 )
        : E4Found f1 @ E4Found { . f0 mv + . f0 cost ( __em_ref_bits w refs0 ra ) }
        ( __em_guess_put w 0 . b mv )
        ( __em_guess_put w 1 ? > q 0 ( vec_at [i32] . w found + 62 * 8 q ) . b mv )
        : E4Found g0 ( __em_look w sc room 1 rb o 2 3 )
        : E4Found g1 @ E4Found { . g0 mv + . g0 cost ( __em_ref_bits w refs1 rb ) }
        : E4Both m ( __em_both w sc o ra f1 rb g1 ( __em_bits w 3 ) ( __em_bits w 5 ) )
        : i d + ? == q 0 d0 ? == q 1 d1 ? == q 2 d2 d3 ( __em_bits w 1 )
        ? <= d . m cost {
            ( __em_direct_put w sc q )
            = fours + fours d
        } {
            ( __em_both_put w sc o m )
            = chosen | chosen << . m uses * 4 q
            = fours + fours . m cost
        }
        ( vec_put [i32] . w found + 68 * 8 q # i32 . m uses )
        ( vec_put [i32] . w found + 69 * 8 q . f1 mv )
        ( vec_put [i32] . w found + 70 * 8 q . g1 mv )
        = q + q 1
    }
    : ~ i now . one cost
    ? < fours now { = now fours = cut 3 = kind 22 = parts chosen ( __em_keep mo at best * 3 H4_MOTION ) } {}
    // in halves
    ? < fours + first / first 16 {
        : ~ i way 1
        ~ < way 3 {
            : ~ i total ( __em_bits w 6 )
            : ~ i used 0
            : ~ i n 0
            ~ < n 2 {
                : E4Block o ? == way 1 @ E4Block { 0 * 8 n 16 8 } @ E4Block { * 8 n 0 8 16 }
                : i qa ? == way 1 * 2 n n
                : i qb ? == way 1 + qa 1 + qa 2
                ( __em_guess_put w 0 ( vec_at [i32] . w found + 69 * 8 qa ) )
                ( __em_guess_put w 1 ( vec_at [i32] . w found + 69 * 8 qb ) )
                : E4Found f0 ( __em_look w sc room 0 ra o 2 3 )
                : E4Found f1 @ E4Found { . f0 mv + . f0 cost ( __em_ref_bits w refs0 ra ) }
                ( __em_guess_put w 0 ( vec_at [i32] . w found + 70 * 8 qa ) )
                ( __em_guess_put w 1 ( vec_at [i32] . w found + 70 * 8 qb ) )
                : E4Found g0 ( __em_look w sc room 1 rb o 2 3 )
                : E4Found g1 @ E4Found { . g0 mv + . g0 cost ( __em_ref_bits w refs1 rb ) }
                : E4Both m ( __em_both w sc o ra f1 rb g1 0 ( __em_bits w 2 ) )
                ( __em_both_put w sc o m )
                = used | used << . m uses * 4 n
                = total + total . m cost
                = n ? > total now 2 + n 1
            }
            ? < total now { = now total = cut way = kind ( __em_kind_of way & used 15 >> used 4 ) = parts 0 ( __em_keep mo at best * way H4_MOTION ) } {}
            = way + way 1
        }
    } {}
    // the best of them, and the plainest
    : ~ i n ? == cut 0 1 0
    ~ < n 2 {
        : i way ? == n 0 cut 0
        : i what ? == n 0 kind kind0
        : i of ? == n 0 parts 0
        ( __em_keep best * way H4_MOTION mo at )
        ( _e4_predict w sc way )
        = . . w k kind ( __em_flags way )
        ? == what 22 {
            = q 0
            ~ < q 4 {
                ? == 0 & >> of * 4 q 3 { = . . w k kind | . . w k kind << H4_DIRECT8 q } {}
                = q + q 1
            }
        } {}
        : E4Choice d ( __em_try_inter w sc p c what of )
        ? < . d joint . c joint {
            = c d
            ( __em_keep mo at best * 4 H4_MOTION )
        } {}
        = n ? & == n 0 < . one cost + now / now 16 1 2
    }
    = c ( __em_intra w sc p c ? < now least now least )
    ( __em_finish w sc p c # i32 0 )
}
