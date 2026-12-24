// src/jit/edges.nu — from one block's table to another's.
//
// The first way into a block decides where the block expects its registers;
// every other way brings them there. A loop is decided as a whole, by the
// first way into any of its blocks: the registers it uses most have host
// registers of their own all the way round, wherever its ways meet, so
// going round moves nothing.

$ `state.nu`
$ `fstate.nu`

// Would going to table t need any code?
@ em_conform_free Em e ( Vec i ) t → b {
    : ~ i v 1
    ~ < v 32 {
        ? ! ( __same e t v ) { ^ F } {}
        = v + v 1
    }
    ~ < v 64 { ? ! ( em_same_x e t v ) { ^ F } {} = v + v 1 }
    ^ T
}

// Does v already stand as t wants it?
@ __same Em e ( Vec i ) t i v → b {
    : i want ( em_t_loc t v )
    : i tf ( em_t_fl t v )
    : i f ( em_fl e v )
    // a home that must be right and is not
    ? & == 0 & tf F_DIRTY != 0 & f F_DIRTY { ^ F } {}
    ? != 0 & tf F_CONST { ^ T } {}
    ? < want 0 { ^ T } {}
    ? != ( em_loc e v ) want { ^ F } {}
    ^ | == 0 & f F_SX != 0 & tf F_SX
}

// Write the code that turns the current table into t. The flags are lost, and
// rax unless it is `kept`; then only what `em_conform_needs_rax` tells of may
// still lose it.
@ em_conform Em e ( Vec i ) t b kept → v {
    ( em_conform_x e t )
    // only what the two tables say differently needs anything
    : ~ i differ 0
    : ~ i x 1
    ~ < x 32 {
        ? != ( iv_at . e table x ) ( iv_at t x ) { = differ | differ ( rg_bit x ) } {}
        = x + x 1
    }
    ? == differ 0 { ^ v } {}
    // homes first, while every value is where the table says; and values
    // leave registers for good, so that no move is held up
    : ~ i left differ
    ~ != left 0 {
        = x ( nurl_ctz left )
        = left & left - left 1
        ? & != 0 & ( em_fl e x ) F_DIRTY == 0 & ( em_t_fl t x ) F_DIRTY { ( em_spill e x ) } {}
    }
    = left differ
    ~ != left 0 {
        = x ( nurl_ctz left )
        = left & left - left 1
        ? & >= ( em_loc e x ) 0 < ( em_t_loc t x ) 0 { ( em_put_reg e x -1 ? ( em_is_const e x ) & ( em_fl e x ) | F_CONST F_DIRTY 0 ( em_kv e x ) ) } {}
    }
    // register to register: a move whose target is free, until only cycles
    // are left; a cycle turns once one of its values has stepped aside to
    // rax, or by exchanges, which are fewer instructions and much slower
    : ~ b more T
    ~ more {
        = more F
        : ~ i cyc -1
        = left differ
        ~ != left 0 {
            = x ( nurl_ctz left )
            = left & left - left 1
            : i want ( em_t_loc t x )
            : i now ( em_loc e x )
            ? & & >= want 0 >= now 0 != now want {
                ? == ( vec_at [i] . e own want ) -1 {
                    ( x64_mov . e o 1 want now )
                    ( em_put_reg e x want ( em_fl e x ) ( em_kv e x ) )
                    = more T
                } { = cyc x }
            } {}
        }
        ? & ! more >= cyc 0 {
            : i held ( em_t_loc t cyc )
            : i now ( em_loc e cyc )
            : i other ( vec_at [i] . e own held )
            : i of ( em_fl e other )
            : i ok ( em_kv e other )
            ? kept {
                ( x64_xchg . e o 1 held now )
                ( em_put_reg e cyc held ( em_fl e cyc ) ( em_kv e cyc ) )
                ( em_put_reg e other now of ok )
            } {
                ( x64_mov . e o 1 RAX held )
                ( em_put_reg e other RAX of ok )
            }
            = more T
        } {}
    }
    // then what comes from a home or is a constant, and pending signs
    = left differ
    ~ != left 0 {
        = x ( nurl_ctz left )
        = left & left - left 1
        : i want ( em_t_loc t x )
        : i tf ( em_t_fl t x )
        ? >= want 0 {
            ? < ( em_loc e x ) 0 {
                ? ( em_is_const e x ) { ( x64_mov_ri . e o want ( em_const_of e x ) 0 ) } { ( x64_ld . e o 1 want RBP ( em_home x ) ) }
                ( em_put_reg e x want & ( em_fl e x ) ~ F_CONST 0 )
            } {}
            ? & == 0 & tf F_SX != 0 & ( em_fl e x ) F_SX { ( em_clean_sx e x ) } {}
        } {}
    }
}

// where v is, but for rcx, which nobody can count on keeping
@ em_loc_a Em e i v → i { : i h ( em_loc e v ) ^ ? == h RCX -1 h }

// the registers of which fact `set` holds where block b0 starts
@ em_known_at Em e i b0 i set → i { ^ ( iv_at . e known + * b0 FA_SETS set ) }

// ── the first way into a block ──────────────────────────────────

@ em_block_open Em e i b0 → b { ^ == ( vec_len [i] ( vec_at [( Vec i )] . e maps b0 ) ) 0 }

// Decide block b0's table from the current one. Returns it; the current
// table still has to be brought to it.
@ em_decide Em e i b0 → ( Vec i ) {
    : Region r . e r
    : i h ( iv_at . r loop b0 )
    ? & >= h 0 ( em_block_open e h ) { ( vec_put [( Vec i )] . e maps h ( __loop_table e h ) ) } {}
    ? == h b0 { ^ ( vec_clone [i] ( vec_at [( Vec i )] . e maps b0 ) ) } {}
    : ( Vec i ) t ? | < h 0 == ( iv_at . r preds b0 ) 1 ( __plain_table e b0 ) ( __meeting_table e b0 h )
    ( vec_put [( Vec i )] . e maps b0 ( vec_clone [i] t ) )
    ^ t
}

// Where ways meet inside the loop headed by h: everything where the loop has
// it. What else is in a register the loop has no use for may stay there.
@ __meeting_table Em e i b0 i h → ( Vec i ) {
    : Region r . e r
    : ( Vec i ) t ( vec_clone [i] ( vec_at [( Vec i )] . e maps h ) )
    : i need | ( iv_at . r need64 b0 ) ~ ( em_known_at e b0 FA_WORD )
    : ~ i taken ( em_hosts_of t 0 )
    : ~ i v 1
    ~ < v 32 {
        : i f ( em_t_fl t v )
        ? & != 0 & f F_SX != 0 & need ( rg_bit v ) { ( em_t_put t v ( em_t_loc t v ) & f ~ F_SX 0 ) } {}
        : i now ( em_loc_a e v )
        ? & & & == ( iv_at t v ) 0 >= now 0 != 0 & ( iv_at . r live b0 ) ( rg_bit v ) == 0 & >> taken ? < now 0 0 now 1 {
            ( em_t_put t v now | & ( em_fl e v ) F_DIRTY ? == 0 & need ( rg_bit v ) F_SX 0 0 )
            = taken | taken << 1 now
        } {}
        = v + v 1
    }
    ( em_pure_only e b0 t )
    ^ t
}

// the host registers a table uses for guest registers from `from` on
@ em_hosts_of ( Vec i ) t i from → i {
    : ~ i m 0
    : ~ i v from
    ~ < v + from 32 {
        : i h ( em_t_loc t v )
        ? >= h 0 { = m | m << 1 h } {}
        = v + v 1
    }
    ^ m
}

// Not a loop: as things are. A constant stays known only where this is the
// only way in; a pending sign only where every way in brings a word, so that
// the sign is one, and nobody ahead reads the upper half.
@ __plain_table Em e i b0 → ( Vec i ) {
    : Region r . e r
    : ( Vec i ) t ( em_table_save e )
    ? == ( iv_at . r preds b0 ) 1 { ^ t } {}
    ( em_pure_only e b0 t )
    // what nobody reads and is at home too needs no register on other ways
    : ~ i x 1
    ~ < x 64 {
        ? & == 0 ( em_t_fl t x ) == 0 & ( iv_at . r live b0 ) ( rg_bit x ) { ( em_t_put t x -1 0 0 ) } {}
        = x + x 1
    }
    : i need | ( iv_at . r need64 b0 ) ~ ( em_known_at e b0 FA_WORD )
    : i live ( iv_at . r live b0 )
    : ~ i free 0
    : ~ i h 0
    ~ < h 16 { ? & != 0 & >> ALLOCATABLE h 1 == ( vec_at [i] . e own h ) -1 { = free | free << 1 h } {} = h + h 1 }
    : ~ i v 1
    ~ < v 32 {
        : i f ( em_t_fl t v )
        ? != 0 & f F_CONST {
            : ~ i to ( em_t_loc t v )
            // somebody reads it: a register, when there is one to spare, and
            // the one it has at a region's edge if it can
            ? & & < to 0 != 0 free != 0 & live ( rg_bit v ) {
                : i liked ( em_canon_host v )
                = to ? & >= liked 0 != 0 & free << 1 & liked 15 liked ( nurl_ctz free )
                = free & free ~ << 1 to
            } {}
            ( em_t_put t v to ? < to 0 0 F_DIRTY 0 )
        } {}
        ? & != 0 & f F_SX != 0 & need ( rg_bit v ) { ( em_t_put t v ( em_t_loc t v ) & f ~ F_SX 0 ) } {}
        = v + v 1
    }
    ^ t
}

// How much a loop would like to have each register in hand: its uses and
// writes, one eight times as much for each loop further in. A call reads and
// writes all that a region's edge has in hand.
@ __weights Region r i h → ( Vec i ) {
    : ( Vec i ) w ( vec_zeroed [i] 64 )
    : i d0 ( iv_at . r depth h )
    : ~ i b0 h
    ~ <= b0 ( iv_at . r loop_end h ) {
        : i in - ( iv_at . r depth b0 ) d0
        // loops may overlap without one holding the other
        : i each << 1 * 3 ? > in 4 4 ? < in 0 0 in
        : ~ i k ( iv_at . r first b0 )
        ~ < k ( iv_at . r last b0 ) {
            ( __add_bits w ( iv_at . r reads k ) each )
            ( __add_bits w ( iv_at . r writes k ) each )
            = k + k 1
        }
        : i t ( iv_at . r term b0 )
        ? | == t T_CALL == t T_ICALL {
            ( __add_bits w EDGE_SAVED * 2 each )
            // which every callee has to keep, so somebody wants them
            ( __add_bits w EDGE_KEPT each )
        } {}
        = b0 + b0 1
    }
    ^ w
}

@ __add_bits ( Vec i ) w i m0 i each → v {
    : ~ i m m0
    ~ != m 0 {
        : i v ( nurl_ctz m )
        ( vec_put [i] w v + ( iv_at w v ) each )
        = m & m - m 1
    }
}

// the registers a loop reads
@ em_loop_uses Region r i h → i { ^ ( __gather r h . r reads ) }

@ __gather Region r i h ( Vec i ) sets → i {
    : ~ i m 0
    : ~ i k ( iv_at . r first h )
    : i end ( iv_at . r last ( iv_at . r loop_end h ) )
    ~ < k end { = m | m ( iv_at sets k ) = k + k 1 }
    ^ m
}

// how many ways lead into a loop: edges, and the region's own entry
@ __ways_in Region r i h → i {
    : i end ( iv_at . r loop_end h )
    : i e0 ( rg_block_at r . r entry )
    : ~ i n ? & & >= e0 h <= e0 end ! ( rg_late r ) 1 0
    : ~ i b0 0
    ~ < b0 ( rg_blocks r ) {
        ? | < b0 h > b0 end {
            : i a ( iv_at . r taken b0 )
            : i c ( iv_at . r next b0 )
            ? & >= a h <= a end { = n + n 1 } {}
            ? & >= c h <= c end { = n + n 1 } {}
        } {}
        = b0 + b0 1
    }
    ^ n
}

// A loop with a call works with registers that a region's edge has at home,
// too. So many host registers at most are kept free for them.
: i ROOM 2

@ __loop_table Em e i h → ( Vec i ) {
    : Region r . e r
    : i defs ( rg_loop_defs r h )
    : i need | ( iv_at . r need64 h ) ~ ( em_known_at e h FA_WORD )
    // the ways in other than the loop's own
    : i outside ( __ways_in r h )

    : ( Vec i ) t ( vec_zeroed [i] 128 )
    : ( Vec i ) w ( __weights r h )
    // a loop with a call has every register at its place at a region's edge
    // once a round anyway; only those are worth holding, and not the return
    // address, which the call writes
    : b calls ( rg_loop_calls r h )
    : ~ i constants 0  // registers the loop reads whose value is known
    : ~ i v 1
    ~ < v 32 {
        // a constant the loop leaves alone stays one
        ? & & ( em_is_const e v ) == 0 & defs ( rg_bit v ) == outside 1 {
            ( em_t_put t v -1 | F_CONST & ( em_fl e v ) F_DIRTY ( em_const_of e v ) )
            = constants | constants & ( rg_bit v ) ( em_loop_uses r h )
            ( vec_put [i] w v 0 )
        } {}
        ? & calls | == v 1 < ( em_canon_host v ) 0 { ( vec_put [i] w v 0 ) } {}
        = v + v 1
    }
    // how many it may hold that only its calls want
    : i own & | ( em_loop_uses r h ) ( __gather r h . r writes ) - RG_INTS 2
    : i others ( nurl_popcnt & own ~ EDGE_SAVED )
    : ~ i passed ? calls - - 10 ( nurl_popcnt & own EDGE_SAVED ) ? < others ROOM others ROOM 0
    // the most wanted, ten or eleven, each where it already is when it can
    : i hosts ? == ( iv_at . e spare h ) 0 ALLOCATABLE | ALLOCATABLE << 1 RCX
    : i most ( nurl_popcnt hosts )
    : ~ i taken 0
    : ~ i chosen 0
    : ~ i n 0
    ~ < n most {
        : ~ i best 0
        = v 1
        ~ < v 32 {
            ? & & > ( iv_at w v ) ( iv_at w best ) == 0 & chosen ( rg_bit v ) | > passed 0 != 0 & own ( rg_bit v ) { = best v } {}
            = v + v 1
        }
        ? == best 0 { break } {}
        ? == 0 & own ( rg_bit best ) { = passed - passed 1 } {}
        = chosen | chosen ( rg_bit best )
        ? >= ( em_loc_a e best ) 0 { = taken | taken << 1 ( em_loc_a e best ) } {}
        = n + n 1
    }
    = v 1
    ~ < v 32 {
        ? != 0 & chosen ( rg_bit v ) {
            : ~ i to ( em_loc_a e v )
            ? < to 0 {
                : i liked ? == v 1 -1 ( em_canon_host v )
                ? & >= liked 0 == 0 & >> taken ? < liked 0 0 liked 1 { = to liked } {
                    = to ( nurl_ctz & hosts ~ taken )
                }
                = taken | taken << 1 to
            } {}
            : i dirty ? != 0 & defs ( rg_bit v ) F_DIRTY & ( em_fl e v ) F_DIRTY
            : i sx ? == 0 & need ( rg_bit v ) F_SX 0
            ( em_t_put t v to | dirty sx 0 )
        } {}
        = v + v 1
    }
    // What the loop does not use but somebody after it does may stay where it
    // is, as long as the loop finds a register for its constants.
    = v 1
    ~ < v 32 {
        : i now ( em_loc_a e v )
        ? & & & >= now 0 == ( iv_at t v ) 0 != 0 & ( iv_at . r live h ) ( rg_bit v ) == 0 & >> taken ? < now 0 0 now 1 {
            ? & ! calls | == 0 constants != 0 & hosts & ~ taken ~ << 1 now {
                ( em_t_put t v now | & ( em_fl e v ) F_DIRTY ? == 0 & need ( rg_bit v ) F_SX 0 0 )
                = taken | taken << 1 now
            } {}
        } {}
        = v + v 1
    }
    ( em_loop_table_x e h w t )
    ( em_pure_only e h t )
    ^ t
}
