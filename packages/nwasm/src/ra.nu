// Copyright (c) 2026 The NURL Project Developers
// SPDX-License-Identifier: MIT OR Apache-2.0
//
// ra.nu — tier 8's register allocator: a place for every read and every
// write, not one per value. Part of rjit.nu, which imports it.
//
// The records are walked in layout order with the register file in hand:
// which web each register holds, and whether the web's frame home holds the
// value too. At a record
//
//   - a read finds its web in a register, or loads it into one, or reads
//     the home as a memory operand;
//   - a value read for the last time gives its register back;
//   - a call takes the caller-saved registers, a division rdx, a shift by
//     cl rcx: what must survive moves to another register or to its home;
//   - a write takes a free register, else the one whose value is read again
//     furthest from here, if that is further than its own next read.
//
// "Furthest" follows the loops: a read behind the current loop is further
// than any inside it, one around the back edge is as far as the way there,
// and a read on a path that ends in `unreachable` does not count at all — a
// bounds check's panic call keeps nothing out of a register, and what the
// call would destroy is stored on that path only.
//
// A block starts with what its likeliest predecessor ended with. A loop
// head keeps what the loop reads, loads what it reads and does not have,
// and lets go what the loop pushes out: a loop that pushed out something
// its head held is walked again without that. Where a block's other
// predecessors differ from its start state, the edge carries the difference
// as one parallel copy (rj_e_edge), together with the moves wasm itself
// puts there.
//
// A web pushed out needs its value in the home. That is a store where it
// is pushed out, or one behind every write of it; whichever costs less by
// loop depth, web by web (ra_policy). Which places the reads and writes
// got does not depend on it.
//
// Everything here is linear in records and edges: a web's reads are a
// sorted list with a cursor that only moves forward, and a register file is
// 32 entries.

$ `stdlib/core/vec.nu`
$ `rjit.nu`

: Ra {
    ( Vec i ) uo  // per web (nw + 1): its reads are [uo[w], uo[w+1]) in ur …
    ( Vec i ) ur  // … their records, ascending; reads on a cold path are left out
    ( Vec i ) uc  // per web: the first of them past the current record
    ( Vec i ) wo  // per web (nw + 1): its writes, the same way …
    ( Vec i ) wr  // … an edge move's at its branch
    ( Vec i ) die  // per use: 1 when no path reads the value again
    ( Vec i ) reg  // per register: the web in it, -1 when free
    ( Vec i ) val  // per register: 1 when that web's home holds the value too
    ( Vec i ) at  // per web: its register, -1 when only its home has it
    ( Vec i ) last  // per web: the register it had last, -1
    ( Vec i ) pin  // per web: the record that is reading it now
    ( Vec i ) ins  // per block × 32: 2 × the web in each register on entry, + 1 when its home is valid …
    ( Vec i ) inm  // … for the registers in this mask, per block (kept where paths meet)
    ( Vec i ) outs  // the same at the block's end
    ( Vec i ) outm
    ( Vec i ) po  // per real block (n + 1): its incoming edges [po[k], po[k+1]) …
    ( Vec i ) pe  // … as successor-list indices
    ( Vec i ) pb  // per successor-list index: the block it leaves
    ( Vec i ) cold  // per real block: 1 when every path from it ends in `unreachable`
    ( Vec i ) lup  // per loop-head record: the head of the loop around it, -1
    ( Vec i ) ce  // per web: what its stores cost where it is pushed out …
    ( Vec i ) cd  // … and behind its writes
    ( Vec i ) seen  // per block: a loop head's walks behind the first, 2 at most (ra_again)
    ( Vec i ) bu  // per block × 2: ras_used and ras_mem in front of it
    ( Vec i ) wcall  // records of the calls off cold paths, ascending
    ( Vec i ) wdx  // records that take rdx, ascending
    ( Vec i ) cls  // per record: rac_* bits
    ( Vec i ) wt  // per record: what a store or load there costs, how often it runs (ra_freq); next to nothing on a cold path
    ( Vec i ) ef  // per successor-list index: how often the edge is taken
    ( Vec i ) st  // scalars: ras_*
}

// what a record does to the registers around it
@ rac_call → i { ^ 1 }  // takes the caller-saved ones

@ rac_dx → i { ^ 2 }  // takes rdx

@ rac_cx → i { ^ 4 }  // uses rcx from its first instruction on

@ rac_test → i { ^ 8 }  // an `and` that emits nothing: the eqz behind it tests its operand

@ ras_used → i { ^ 0 }  // bitmask of registers handed out

@ ras_mem → i { ^ 1 }  // 1: some value lives in a frame home

@ ras_freed → i { ^ 2 }  // bitmask of registers whose value died at the current record

@ ras_rec → i { ^ 3 }  // the current record

@ ras_cold → i { ^ 4 }  // the current block's cold flag

@ ras_quiet → i { ^ 5 }  // 1: a block's start state is being made up — nothing is emitted

@ ras_no → i { ^ 6 }  // bitmask of registers the current record keeps values out of

@ ras_here → i { ^ 7 }  // 1: a read at the record asked about still lies ahead (a block's start)

@ ras_occ → i { ^ 8 }  // bitmask of the registers that hold a web

@ ras_rax → i { ^ 9 }  // 1 + the web that is in rax from its write to the next record, 0 (ra_viarax)

@ ras_n → i { ^ 10 }

@ ra_get inout Ra a i k → i { ^ ( vec_at [i] . a st k ) }

@ ra_set inout Ra a i k i v → v { ( vec_put [i] . a st k v ) }

// further than any read inside a loop …
@ ra_far → i { ^ 65536 }

// … and than any read at all
@ ra_never → i { ^ 4611686018427387904 }

@ ra_fill ( Vec i ) v i n i x → v {
    ( vec_clear [i] v )
    ( vec_reserve [i] v n )
    : ~ i k 0
    ~ < k n { ( vec_push [i] v x ) = k + k 1 }
}

// the lowest register of a mask, and the mask without it
@ ra_low i m → i { ^ # i ( nurl_ctz # u64 m ) }

@ ra_rest i m → i { ^ & m - m 1 }

// The state at a block's end or start, register l: its web and whether that
// web's home is valid.
@ ra_web i x → i { ^ >> x 1 }

// ── the lists the walk reads ────────────────────────────────────
// Offsets of per-web lists from per-web counts kept one slot up.
@ ra_offsets ( Vec i ) o i nw → v {
    : ~ i w 0
    ~ < w nw { ( vec_put [i] o + w 1 + ( vec_at [i] o + w 1 ) ( vec_at [i] o w ) ) = w + w 1 }
}

@ ra_count ( Vec i ) o i w → v { ? >= w 0 { ( vec_put [i] o + w 1 + ( vec_at [i] o + w 1 ) 1 ) } {} }

@ ra_place ( Vec i ) at ( Vec i ) list i w i r → v {
    ? >= w 0 {
        : i k ( vec_at [i] at w )
        ( vec_put [i] list k r ) ( vec_put [i] at w + k 1 )
    } {}
}

// Every web's reads and writes in record order. An edge move reads its
// source and writes its destination at the branch that carries it.
@ ra_lists inout Rj c inout Ra a → v {
    : i n ( rj_get c ( rjs_n ) )
    : i nw ( rj_get c ( rjs_nw ) )
    : i nb ( rj_get c ( rjs_nb ) )
    ( ra_fill . a uo + nw 1 0 )
    ( ra_fill . a wo + nw 1 0 )
    : ~ b fill F
    : ( Vec i ) uat ( vec_new [i] )
    : ( Vec i ) wat ( vec_new [i] )
    : ~ i round 0
    ~ < round 2 {
        : ~ i r 0
        ~ < r n {
            : i k ( vec_at [i] . c rblk r )
            : b cold == 1 ( vec_at [i] . a cold k )
            : ~ i o ( vec_at [i] . c uoff r )
            : i oe ( vec_at [i] . c uoff + r 1 )
            ~ & ! cold < o oe {
                : i w ( vec_at [i] . c uweb o )
                ? fill { ( ra_place uat . a ur w r ) } { ( ra_count . a uo w ) }
                = o + o 1
            }
            = o ( vec_at [i] . c doff r )
            : i de ( vec_at [i] . c doff + r 1 )
            ~ < o de {
                : i w ( vec_at [i] . c dweb o )
                ? fill { ( ra_place wat . a wr w r ) } { ( ra_count . a wo w ) }
                = o + o 1
            }
            : ~ i e ( vec_at [i] . c eblk r )
            ~ & >= e 0 & < e nb == r ( vec_at [i] . c bfirst e ) {
                : ~ i q ( vec_at [i] . c emoff e )
                : i qe ( vec_at [i] . c emoff + e 1 )
                ~ < q qe {
                    ? fill {
                        ? ! cold { ( ra_place uat . a ur ( vec_at [i] . c emu q ) r ) } {}
                        ( ra_place wat . a wr ( vec_at [i] . c emd q ) r )
                    } {
                        ? ! cold { ( ra_count . a uo ( vec_at [i] . c emu q ) ) } {}
                        ( ra_count . a wo ( vec_at [i] . c emd q ) )
                    }
                    = q + q 1
                }
                = e + e 1
            }
            = r + r 1
        }
        ? == round 0 {
            ( ra_offsets . a uo nw ) ( ra_offsets . a wo nw )
            ( ra_fill . a ur ( vec_at [i] . a uo nw ) 0 )
            ( ra_fill . a wr ( vec_at [i] . a wo nw ) 0 )
            ( vec_extend [i] uat . a uo ) ( vec_extend [i] wat . a wo )
            = fill T
        } {}
        = round + round 1
    }
}

// which reads are a value's last, from the slots live out of each block
@ ra_deaths inout Rj c inout Ra a → v {
    : i nreal ( rj_get c ( rjs_nreal ) )
    : i w ( rj_get c ( rjs_w ) )
    ( ra_fill . a die ( vec_len [i] . c uslot ) 0 )
    : ( Vec i ) live ( vec_new [i] )
    ( ra_fill live w 0 )
    : ~ i k 0
    ~ < k nreal {
        : ~ i j 0
        ~ < j w { ( vec_put [i] live j ( vec_at [i] . c lout + * k w j ) ) = j + j 1 }
        : ~ i r - ( vec_at [i] . c blast k ) 1
        : i r0 ( vec_at [i] . c bfirst k )
        ~ >= r r0 {
            : ~ i o ( vec_at [i] . c doff r )
            : i de ( vec_at [i] . c doff + r 1 )
            ~ < o de {
                : i s ( vec_at [i] . c dslot o )
                : i q >> s 6
                ( vec_put [i] live q & ( vec_at [i] live q ) ^^ << 1 & s 63 -1 )
                = o + o 1
            }
            // a branch's edge moves read their sources behind the record's own reads
            = o - ( vec_at [i] . c uoff + r 1 ) 1
            : i u0 ( vec_at [i] . c uoff r )
            ~ >= o u0 {
                : i s ( vec_at [i] . c uslot o )
                ? ! ( rj_isconst c s ) {
                    ? ! ( rj_bit live 0 s ) { ( vec_put [i] . a die o 1 ) ( rj_bset live 0 s ) } {}
                } {}
                = o - o 1
            }
            = r - r 1
        }
        = k + k 1
    }
}

// cold blocks, incoming edges, the loops around each loop, the calls that count
@ ra_graph inout Rj c inout Ra a → v {
    : i n ( rj_get c ( rjs_n ) )
    : i nreal ( rj_get c ( rjs_nreal ) )
    ( ra_fill . a cold nreal 0 )
    // later blocks first: every forward edge is settled when its source is;
    // a loop with no way out but back is not cold
    : ~ i k - nreal 1
    ~ >= k 0 {
        : i s0 ( vec_at [i] . c soff k )
        : i s1 ( vec_at [i] . c soff + k 1 )
        : i op ( rj_rw c - ( vec_at [i] . c blast k ) 1 0 )
        : ~ b cold | > s1 s0 == op 172
        : ~ i q s0
        ~ < q s1 {
            : i t ( ra_target c q )
            ? <= t k { = cold F } { ? == 0 ( vec_at [i] . a cold t ) { = cold F } {} }
            = q + q 1
        }
        ? cold { ( vec_put [i] . a cold k 1 ) } {}
        = k - k 1
    }
    : i ne ( vec_at [i] . c soff nreal )
    ( ra_fill . a po + nreal 1 0 )
    ( ra_fill . a pe ne 0 )
    ( ra_fill . a pb ne 0 )
    : ~ i q 0
    ~ < q ne { ( ra_count . a po ( ra_target c q ) ) = q + q 1 }
    ( ra_offsets . a po nreal )
    : ( Vec i ) fat ( vec_new [i] )
    ( vec_extend [i] fat . a po )
    = k 0
    ~ < k nreal {
        = q ( vec_at [i] . c soff k )
        : i qe ( vec_at [i] . c soff + k 1 )
        ~ < q qe {
            ( ra_place fat . a pe ( ra_target c q ) q )
            ( vec_put [i] . a pb q k )
            = q + q 1
        }
        = k + k 1
    }
    : ( Vec i ) bf ( ra_freq c a )
    // a head's parent is the innermost loop holding the record in front of
    // it that also holds it
    ( ra_fill . a lup n -1 )
    : ( Vec i ) open ( vec_new [i] )
    ( vec_reserve [i] . a cls n ) ( vec_reserve [i] . a wt n )
    : ~ i r 0
    ~ < r n {
        : i op ( rj_rw c r 0 )
        : i x | | ? ( rj_iscall op ) ( rac_call ) 0 ? ( rj_clobdx op ) ( rac_dx ) 0 | ? ( rj_clobcx c r ) ( rac_cx ) 0 ? > ( rj_andz c r ) 0 ( rac_test ) 0
        ( vec_push [i] . a cls x )
        : b warm == 0 ( vec_at [i] . a cold ( vec_at [i] . c rblk r ) )
        ( vec_push [i] . a wt ? warm ( vec_at [i] bf ( vec_at [i] . c rblk r ) ) 1 )
        : ~ b pop T
        ~ & pop > ( vec_len [i] open ) 0 {
            : i h ( vec_at [i] open - ( vec_len [i] open ) 1 )
            ? > r ( vec_at [i] . c lend h ) { : b _ok ( vec_truncate [i] open - ( vec_len [i] open ) 1 ) } { = pop F }
        }
        ? == r ( vec_at [i] . c lhead r ) {
            : i no ( vec_len [i] open )
            ? > no 0 { ( vec_put [i] . a lup r ( vec_at [i] open - no 1 ) ) } {}
            ( vec_push [i] open r )
        } {}
        ? != 0 & x ( rac_dx ) { ( vec_push [i] . a wdx r ) } {}
        ? & ( rj_iscall op ) warm { ( vec_push [i] . a wcall r ) } {}
        = r + r 1
    }
}

// How often each block runs, guessed from the shape of the code: the
// function's entry 64 times, a loop's head eight times as often as the loop
// is entered. Of a block's ways out, one that leaves the loop is taken once
// for seven times that one stays, one into a block with a call three times,
// one into a loop nine times, a cold one never. What an edge gets is left in
// ef.
@ ra_freq inout Rj c inout Ra a → ( Vec i ) {
    : i nreal ( rj_get c ( rjs_nreal ) )
    : i ne ( vec_at [i] . c soff nreal )
    ( ra_fill . a ef ne 0 )
    : ( Vec i ) f ( vec_new [i] )
    ( ra_fill f nreal 0 )
    ( vec_put [i] f 0 64 )
    : ( Vec i ) calls ( vec_new [i] )
    ( ra_fill calls nreal 0 )
    : ~ i r 0
    ~ < r ( rj_get c ( rjs_n ) ) {
        ? ( rj_iscall ( rj_rw c r 0 ) ) { ( vec_put [i] calls ( vec_at [i] . c rblk r ) 1 ) } {}
        = r + r 1
    }
    : ~ i k 0
    ~ < k nreal {
        : ~ i x ( vec_at [i] f k )
        : i r0 ( vec_at [i] . c bfirst k )
        ? & == 2 ( vec_at [i] . c tgt r0 ) < x 134217728 { = x * x 8 } {}
        ? < x 2 { = x 2 } {}  // (more than a cold path)
        ( vec_put [i] f k x )
        : i s0 ( vec_at [i] . c soff k )
        : i s1 ( vec_at [i] . c soff + k 1 )
        : i h ( vec_at [i] . c lhead - ( vec_at [i] . c blast k ) 1 )
        : i e ? < h 0 -1 ( vec_at [i] . c lend h )
        : ~ i sum 0
        : ~ i q s0
        ~ < q s1 { = sum + sum ( ra_share c a calls ( ra_target c q ) h e ) = q + q 1 }
        = q s0
        ~ & < q s1 > sum 0 {
            : i t ( ra_target c q )
            : i y / * x ( ra_share c a calls t h e ) sum
            ( vec_put [i] . a ef q y )
            ? > t k { ( vec_put [i] f t + ( vec_at [i] f t ) y ) } {}
            = q + q 1
        }
        = k + k 1
    }
    ^ f
}

// block t's weight as a way out of a block in the loop [h, e]
@ ra_share inout Rj c inout Ra a ( Vec i ) calls i t i h i e → i {
    ? == 1 ( vec_at [i] . a cold t ) { ^ 0 } {}
    : i r ( vec_at [i] . c bfirst t )
    ? & >= h 0 | < r h > r e { ^ 1 } {}
    ? == 1 ( vec_at [i] calls t ) { ^ 3 } {}
    // a loop's head, or the block in front of one
    ? == 2 ( vec_at [i] . c tgt r ) { ^ 9 } {}
    : i s0 ( vec_at [i] . c soff t )
    ? == - ( vec_at [i] . c soff + t 1 ) s0 1 {
        : i u ( ra_target c s0 )
        ? & > u t == 2 ( vec_at [i] . c tgt ( vec_at [i] . c bfirst u ) ) { ^ 9 } {}
    } {}
    ^ 7
}

// the real block successor-list entry q leads to, through its edge block
@ ra_target inout Rj c i q → i {
    : i t ( vec_at [i] . c ssucc q )
    ? < t ( rj_get c ( rjs_nreal ) ) { ^ t } {}
    ^ ( vec_at [i] . c ssucc ( vec_at [i] . c soff t ) )
}

// the edge block on successor-list entry q, -1 when it carries no moves
@ ra_eblock inout Rj c i q → i {
    : i t ( vec_at [i] . c ssucc q )
    ^ ? < t ( rj_get c ( rjs_nreal ) ) -1 t
}

// ── how far away the next read is ───────────────────────────────
// the first entry of the ascending list [lo, hi) that is ≥ x
@ ra_lower ( Vec i ) v i lo0 i hi0 i x → i {
    : ~ i lo lo0
    : ~ i hi hi0
    ~ < lo hi {
        : i mid / + lo hi 2
        ? < ( vec_at [i] v mid ) x { = lo + mid 1 } { = hi mid }
    }
    ^ lo
}

// Records from p to the next read of web w behind it (or at it: ras_here),
// along the loops p is in: around the back edge when the rest of the loop
// has none, ra_far more for every loop that has to be left first.
@ ra_next inout Rj c inout Ra a i w i p → i {
    : i u0 ( vec_at [i] . a uo w )
    : i u1 ( vec_at [i] . a uo + w 1 )
    : i from - + p 1 ( ra_get a ( ras_here ) )
    : ~ i q ( vec_at [i] . a uc w )
    ~ & < q u1 < ( vec_at [i] . a ur q ) from { = q + q 1 }
    : ~ i h ( vec_at [i] . c lhead p )
    : ~ i acc 0
    ~ >= h 0 {
        : i e ( vec_at [i] . c lend h )
        ? & < q u1 <= ( vec_at [i] . a ur q ) e { ^ + acc - ( vec_at [i] . a ur q ) p } {}
        : i f ( ra_lower . a ur u0 q h )
        ? < f q { ^ + acc + - e p + 1 - ( vec_at [i] . a ur f ) h } {}
        = acc + acc ( ra_far )
        = h ( vec_at [i] . a lup h )
    }
    ? < q u1 { ^ + acc - ( vec_at [i] . a ur q ) p } {}
    ^ ( ra_never )
}

// Records from the instruction that made web w's value to record p, through
// the copies it was handed on by; around the back edge when an earlier turn
// of the loop made it, ra_far when no turn did.
@ ra_age inout Rj c inout Ra a i w0 i p0 → i {
    : i h ( vec_at [i] . c lhead p0 )
    ? < h 0 { ^ ( ra_far ) } {}
    : i e ( vec_at [i] . c lend h )
    : ~ i w w0
    : ~ i p p0
    : ~ i age 0
    : ~ i hops 0
    ~ < hops 6 {
        : i d0 ( vec_at [i] . a wo w )
        : i d1 ( vec_at [i] . a wo + w 1 )
        : ~ i d - ( ra_lower . a wr d0 d1 p ) 1  // its last write in front of p …
        ? | < d d0 < ( vec_at [i] . a wr ? < d d0 0 d ) h {  // … or of the turn before
            = d - ( ra_lower . a wr d0 d1 + e 1 ) 1
            ? < d d0 { ^ ( ra_far ) } {}
            ? < ( vec_at [i] . a wr d ) h { ^ ( ra_far ) } {}
            = age + age + 1 - e h
        } {}
        : i r ( vec_at [i] . a wr d )
        = age + age - p r
        ? != 47 ( rj_rw c r 0 ) { ^ age } {}
        = w ( vec_at [i] . c uweb ( rj_u c r 0 ) )
        ? < w 0 { ^ ( ra_far ) } {}
        = p r
        = hops + hops 1
    }
    ^ age
}

// How well web w can spare its register, its value `age` records old and
// read again d records on. A store and the load that meets it cost several
// cycles between them, which nobody notices when the value was made long
// before it is read, and which land on the loop's own critical path when it
// was made and is read a moment apart: such a value goes last.
@ ra_spare i d i age i valid → i {
    ? >= d ( ra_far ) { ^ d } {}
    ? < + d age 64 { ^ / d 4 } {}
    ^ ? == valid 1 + d / d 4 d  // no store to make either
}

// Does the web still have to live through a call off the cold paths? A call
// between here and its last read, or anywhere in a loop it goes around.
@ ra_crosses inout Rj c inout Ra a i w i p → b {
    : i nc ( vec_len [i] . a wcall )
    ? == nc 0 { ^ F } {}
    ? & < ( vec_at [i] . c lhead p ) 0 > p ( vec_at [i] . a wcall - nc 1 ) { ^ F } {}
    : i u1 ( vec_at [i] . a uo + w 1 )
    ? == u1 ( vec_at [i] . a uo w ) { ^ F } {}
    : ~ i lo p
    : ~ i hi ( vec_at [i] . a ur - u1 1 )
    // read again from the top of a loop around p: that whole loop counts
    : ~ i h ( vec_at [i] . c lhead p )
    ~ >= h 0 {
        : i e ( vec_at [i] . c lend h )
        : i f ( ra_lower . a ur ( vec_at [i] . a uo w ) u1 h )
        ? & < f u1 <= ( vec_at [i] . a ur f ) p {
            // unless a write in front of that read starts it afresh
            : i d ( ra_lower . a wr ( vec_at [i] . a wo w ) ( vec_at [i] . a wo + w 1 ) h )
            : b afresh & < d ( vec_at [i] . a wo + w 1 ) < ( vec_at [i] . a wr d ) ( vec_at [i] . a ur f )
            ? ! afresh { = lo h ? > e hi { = hi e } {} } {}
        } {}
        = h ( vec_at [i] . a lup h )
    }
    : i k ( ra_lower . a wcall 0 nc ? == lo p - + p 1 ( ra_get a ( ras_here ) ) lo )
    ^ & < k nc < ( vec_at [i] . a wcall k ) hi
}

// Does a record that takes rdx come between here and web w's last read?
@ ra_losesdx inout Rj c inout Ra a i w i p → b {
    : i nd ( vec_len [i] . a wdx )
    ? == nd 0 { ^ F } {}
    : i u1 ( vec_at [i] . a uo + w 1 )
    ? == u1 ( vec_at [i] . a uo w ) { ^ F } {}
    : i k ( ra_lower . a wdx 0 nd - + p 1 ( ra_get a ( ras_here ) ) )
    ^ & < k nd < ( vec_at [i] . a wdx k ) ( vec_at [i] . a ur - u1 1 )
}

// ── the register file ───────────────────────────────────────────
@ ra_take inout Ra a i l i w i valid → v {
    ( vec_put [i] . a reg l w ) ( vec_put [i] . a val l valid )
    ( vec_put [i] . a at w l ) ( vec_put [i] . a last w l )
    ( ra_set a ( ras_used ) | ( ra_get a ( ras_used ) ) << 1 l )
    ( ra_set a ( ras_occ ) | ( ra_get a ( ras_occ ) ) << 1 l )
}

@ ra_free inout Ra a i l → v {
    ( vec_put [i] . a at ( vec_at [i] . a reg l ) -1 ) ( vec_put [i] . a reg l -1 )
    ( ra_set a ( ras_occ ) ^^ ( ra_get a ( ras_occ ) ) << 1 l )
}

// an instruction in front of the current record: 0 load register x from
// slot y's home, 1 store register x to it (for web w), 2 register x ← y
@ ra_op inout Rj c inout Ra a i kind i x i y i w → v {
    ( vec_push [i] . c opk kind ) ( vec_push [i] . c opx x ) ( vec_push [i] . c opy y ) ( vec_push [i] . c opw w )
    ? != kind 2 { ( ra_set a ( ras_mem ) 1 ) } {}
}

// the web leaves register l for its home
@ ra_evict inout Rj c inout Ra a i l → v {
    : i w ( vec_at [i] . a reg l )
    ? & == 0 ( ra_get a ( ras_quiet ) ) == 0 ( vec_at [i] . a val l ) {
        ( ra_op c a 1 l ( vec_at [i] . c wslot w ) w )
        ( vec_put [i] . a ce w + ( vec_at [i] . a ce w ) ( vec_at [i] . a wt ( ra_get a ( ras_rec ) ) ) )
    } {}
    ( ra_free a l )
}

@ ra_has i mask i l → b { ^ != 0 & ( rj_shr mask l ) 1 }

// the registers a web of this class may take: rcx rdx rbp rsi rdi r8 r9 r10
// r12..r15, or xmm2..xmm15
@ ra_all i cls → i { ^ ? == cls 1 4294705152 63462 }

// … at the current record, less those in `no`
@ ra_open inout Rj c inout Ra a i cls i no → i {
    ^ & ( ra_all cls ) ^^ -1 | | no ( rj_get c ( rjs_forbid ) ) ( ra_get a ( ras_no ) )
}

@ ra_isfree inout Ra a i l → b { ^ < ( vec_at [i] . a reg l ) 0 }

// the register web w has on entry to the innermost loop around record p
@ ra_headreg inout Rj c inout Ra a i w i p → i {
    : i h ( vec_at [i] . c lhead p )
    ? < h 0 { ^ -1 } {}
    : i k ( vec_at [i] . c rblk h )
    ^ ( ra_whichin . a ins * 32 k ( vec_at [i] . a inm k ) w ( vec_at [i] . a last w ) )
}

// the register web w has in the state at `base`, tried first at `guess`; -1
@ ra_whichin ( Vec i ) v i base i mask i w i guess → i {
    ? & >= guess 0 ( ra_has mask guess ) { ? == w ( ra_web ( vec_at [i] v + base guess ) ) { ^ guess } {} } {}
    : ~ i m mask
    ~ != m 0 {
        : i l ( ra_low m )
        ? == w ( ra_web ( vec_at [i] v + base l ) ) { ^ l } {}
        = m ( ra_rest m )
    }
    ^ -1
}

// A free register for web w, -1 when none is. What the loop head expects
// it in comes first, then the partner of a copy, then the register it had;
// after those, a value that has to outlive a call looks among the registers
// calls preserve first, any other among those that cost nothing to use.
@ ra_find inout Rj c inout Ra a i w i p i no → i {
    : ~ i open & ( ra_open c a ( vec_at [i] . c wcls w ) no ) ^^ -1 ( ra_get a ( ras_occ ) )
    ? == open 0 { ^ -1 } {}
    // rdx, when a record in front of the web's last read takes it, is lent only
    ? & != 0 & open 4 != open 4 { ? ( ra_losesdx c a w p ) { = open - open 4 } {} } {}
    : i h1 ( ra_headreg c a w p )
    ? >= h1 0 { ? ( ra_has open h1 ) { ^ h1 } {} } {}
    : b cross ( ra_crosses c a w p )
    : i keep ^^ -1 ( ra_callmask )
    : i like ? cross & open keep open  // where a partner's register is welcome
    ? != like 0 {
        : ~ i m ( vec_at [i] . c whint w )
        : ~ i k 0
        ~ < k 2 {
            ? >= m 0 {
                : ~ i l ( vec_at [i] . a at m )
                ? < l 0 { = l ( ra_headreg c a m p ) } {}
                ? < l 0 { = l ( vec_at [i] . a last m ) } {}
                ? >= l 0 { ? ( ra_has like l ) { ^ l } {} } {}
            } {}
            = m ( vec_at [i] . c wback w )
            = k + k 1
        }
        : i h2 ( vec_at [i] . a last w )
        ? >= h2 0 { ? ( ra_has like h2 ) { ^ h2 } {} } {}
    } {}
    ? == 1 ( vec_at [i] . c wcls w ) { ^ ( ra_low open ) } {}
    : ~ i first & open ? cross keep ( ra_callmask )
    ? == first 0 { = first open } {}
    // rbp and r13 are poor bases (rj_lea)
    ? & == 1 ( vec_at [i] . c wbase w ) != 0 & first ^^ -1 8224 { = first & first ^^ -1 8224 } {}
    ^ ( ra_order first )
}

// the first GPR of a mask in the order they cost (rj_gpool)
@ ra_order i m → i {
    : ~ i k 0
    ~ < k 12 { ? ( ra_has m ( rj_gpool k ) ) { ^ ( rj_gpool k ) } {} = k + k 1 }
    ^ -1
}

// The register whose web can best spare it at record p (ra_spare), better
// than `than`; -1 when there is none.
@ ra_victim inout Rj c inout Ra a i cls i p i no i than b pins → i {
    : ~ i best -1
    : ~ i far 0
    : ~ i m & ( ra_open c a cls no ) ( ra_get a ( ras_occ ) )
    ~ != m 0 {
        : i l ( ra_low m )
        : i w ( vec_at [i] . a reg l )
        ? | ! pins != p ( vec_at [i] . a pin w ) {
            : i s ( ra_spare ( ra_next c a w p ) ( ra_age c a w p ) ( vec_at [i] . a val l ) )
            ? & > s than > s far { = far s = best l } {}
        } {}
        = m ( ra_rest m )
    }
    ^ best
}

// ── one record ──────────────────────────────────────────────────
// Register l is about to be overwritten: its web moves to a register that
// survives, one no value of this record's was just read from, or home. When
// this loop reads it again, and comes by here every other time or more, it
// takes the place of a value that only waits here, for a read behind the
// loop.
@ ra_vacate inout Rj c inout Ra a i l i no b keep → v {
    : i w ( vec_at [i] . a reg l )
    ? & keep == 0 ( ra_get a ( ras_cold ) ) {
        : i p ( ra_get a ( ras_rec ) )
        : i not | no | << 1 l ( ra_get a ( ras_freed ) )
        : ~ i t ( ra_find c a w p not )
        : i h ( vec_at [i] . c lhead p )
        ? & < t 0 >= h 0 {
            ? & >= * 2 ( vec_at [i] . a wt p ) ( vec_at [i] . a wt h ) < ( ra_next c a w p ) ( ra_far ) {
                = t ( ra_victim c a ( vec_at [i] . c wcls w ) p not - ( ra_far ) 1 T )
                ? >= t 0 { ( ra_evict c a t ) } {}
            } {}
        } {}
        ? >= t 0 {
            ( ra_op c a 2 t l w )
            : i valid ( vec_at [i] . a val l )
            ( ra_free a l )
            ( ra_take a t w valid )
            ^ v
        } {}
    } {}
    ( ra_evict c a l )
}

// every register a call destroys
@ ra_callmask → i { ^ | | 1990 4294901760 0 }  // rcx rdx rsi rdi r8 r9 r10, xmm0..15

// Reads [u0, u1) of record r. `call`: the record destroys the caller-saved
// registers, so only a value that dies there or has another place is worth
// a load.
@ ra_reads inout Rj c inout Ra a i r i u0 i u1 b call → v {
    : ~ i o u0
    ~ < o u1 {
        : i w ( vec_at [i] . c uweb o )
        ? & >= w 0 == 0 ( vec_at [i] . c wflag w ) { ( vec_put [i] . a pin w r ) } {}
        = o + o 1
    }
    = o u0
    ~ < o u1 {
        : i w ( vec_at [i] . c uweb o )
        ? & >= w 0 == 0 ( vec_at [i] . c wflag w ) {
            : ~ i l ( vec_at [i] . a at w )
            ? == ( ra_get a ( ras_rax ) ) + w 1 { = l 0 ( ra_set a ( ras_rax ) 0 ) } {}
            ? & < l 0 == 0 ( vec_at [i] . a die o ) {
                : i d ( ra_next c a w r )
                ? < d ( ra_never ) {
                    : i no ? call ( ra_callmask ) 0
                    : i cls ( vec_at [i] . c wcls w )
                    = l ( ra_find c a w r no )
                    ? < l 0 {
                        = l ( ra_victim c a cls r no + * d 2 8 T )
                        ? >= l 0 { ( ra_evict c a l ) } {}
                    } {}
                    ? >= l 0 {
                        ( ra_op c a 0 l ( vec_at [i] . c wslot w ) w )
                        ( ra_take a l w 1 )
                    } {}
                } {}
            } {}
            ? >= l 0 { ( vec_put [i] . c uover o l ) } { ( ra_set a ( ras_mem ) 1 ) }
        } {}
        = o + o 1
    }
}

// the values read for the last time give their registers back; `late`
// picks the reads that happen behind the record's write (rj_latesrc)
@ ra_drop inout Rj c inout Ra a i r i u0 i u1 i late → v {
    : ~ i o u0
    ~ < o u1 {
        : i w ( vec_at [i] . c uweb o )
        ? & >= w 0 & == 1 ( vec_at [i] . a die o ) == late ( rj_latesrc c r o ) {
            : i l ( vec_at [i] . a at w )
            ? >= l 0 {
                ( ra_free a l )
                ( ra_set a ( ras_freed ) | ( ra_get a ( ras_freed ) ) << 1 l )
            } {}
        } {}
        = o + o 1
    }
}

// Web w is about to get its next turn's value, and another web sits in the
// register the loop head expects it in. That web moves aside if it can: one
// move here, or one on the back edge, where it would come between the
// compare and the branch.
@ ra_aside inout Rj c inout Ra a i w i r → v {
    : i h ( ra_headreg c a w r )
    ? < h 0 { ^ v } {}
    ? ! ( ra_has ( ra_open c a ( vec_at [i] . c wcls w ) ( ra_late c a r ) ) h ) { ^ v } {}
    : i u ( vec_at [i] . a reg h )
    ? | < u 0 == u w { ^ v } {}
    // it moves in front of the record, so into nothing the record destroys
    : i cls ( vec_at [i] . a cls r )
    : i lost | ? != 0 & cls ( rac_call ) ( ra_callmask ) 0 ? != 0 & cls ( rac_dx ) 4 0
    : i t ( ra_find c a u r | | lost << 1 h ( ra_get a ( ras_freed ) ) )
    ? < t 0 { ^ v } {}
    ( ra_op c a 2 t h u )
    : i valid ( vec_at [i] . a val h )
    ( ra_free a h )
    ( ra_take a t u valid )
}

// does the instruction for op take its second operand's register for the
// result as readily as its first's?
@ ra_swaps i op → b {
    ? | | == op 0 == op 1 | == op 2 == op 4 { ^ T } {}  // i64 + * & ^
    ? | | == op 7 == op 9 | == op 11 == op 180 { ^ T } {}  // i64 |, i32 + & ^
    ^ | | == op 181 == op 184 == op 46  // i32 * |, SEL
}

// The register record r's result needs no copy into: one an operand it
// combines the result from is read out of for the last time. The register
// the loop head expects the web in comes before that.
@ ra_inplace inout Rj c inout Ra a i w i r → i {
    : i op ( rj_rw c r 0 )
    // (36, 37: wrap and extend, a copy or one instruction on the register)
    ? ! | | == op 36 == op 37 | ( rj_isalu op ) | ( rj_isfused op ) | | == op 46 == op 1024 & >= op ( mid_fwd ) <= op ( mid_swap64 ) { ^ -1 } {}
    : i open & ( ra_open c a ( vec_at [i] . c wcls w ) 0 ) ^^ -1 ( ra_get a ( ras_occ ) )
    ? == open 0 { ^ -1 } {}
    : i h ( ra_headreg c a w r )
    ? >= h 0 { ? ( ra_has open h ) { ^ h } {} } {}
    : b cross ( ra_crosses c a w r )
    : i u0 ( vec_at [i] . c uoff r )
    : i u1 ? ( ra_swaps op ) + u0 2 + u0 1
    : ~ i o u0
    ~ < o u1 {
        : i l ( vec_at [i] . c uover o )
        ? & >= l 0 == 1 ( vec_at [i] . a die o ) {
            ? & ( ra_has open l ) | ! cross ! ( ra_has ( ra_callmask ) l ) { ^ l } {}
        } {}
        = o + o 1
    }
    ^ -1
}

// the register (as a mask) record r reads behind its own write
@ ra_late inout Rj c inout Ra a i r → i {
    ? <= - ( vec_at [i] . c uoff + r 1 ) ( vec_at [i] . c uoff r ) 2 { ^ 0 } {}
    : i o ( rj_u c r 2 )
    : i w ( vec_at [i] . c uweb o )
    ? | < w 0 == 0 ( rj_latesrc c r o ) { ^ 0 } {}
    : i l ( vec_at [i] . a at w )
    ^ ? < l 0 0 << 1 l
}

// Should record r leave web w in rax, where the next record picks it up? It
// saves a copy where the value is there already, a call's result, or has to
// get there, a return value or a call's second argument. rax is every
// lowering's scratch: it may be the result of those that build one there
// when the place is in memory, and an operand of those that read this one
// before they need rax themselves.
@ ra_viarax inout Rj c inout Ra a i w i r → b {
    ? | != 1 ( vec_at [i] . c wuse w ) != 0 ( vec_at [i] . c wcls w ) { ^ F } {}
    : i u0 ( vec_at [i] . a uo w )
    ? | != 1 - ( vec_at [i] . a uo + w 1 ) u0 != ( vec_at [i] . a ur u0 ) + r 1 { ^ F } {}
    ? >= + r 1 ( vec_at [i] . c blast ( vec_at [i] . c rblk r ) ) { ^ F } {}
    ? | != 0 & ( vec_at [i] . a cls r ) ( rac_test ) != 0 & ( vec_at [i] . a cls + r 1 ) ( rac_test ) { ^ F } {}
    ? ! ( rj_makesrax c r ) { ^ F } {}
    : ~ i k 0
    : i nu - ( vec_at [i] . c uoff + r 2 ) ( vec_at [i] . c uoff + r 1 )
    ~ & < k nu != w ( vec_at [i] . c uweb ( rj_u c + r 1 k ) ) { = k + k 1 }
    ? == k nu { ^ F } {}  // a branch: a move on its way out reads it
    ? ! ( rj_takesrax c + r 1 k ) { ^ F } {}
    : i op ( rj_rw c + r 1 0 )
    ^ | | ( rj_iscall ( rj_rw c r 0 ) ) == op 55 & ( rj_iscall op ) == k 1
}

@ ra_write inout Rj c inout Ra a i r i o → v {
    : i w ( vec_at [i] . c dweb o )
    ? == 1 ( vec_at [i] . c wflag w ) { ^ v } {}
    ? == 0 ( vec_at [i] . c wuse w ) {
        // nobody reads it, but the instruction still writes somewhere: a
        // register nobody has, so that a frameless function stays one
        : i open & & ( ra_open c a ( vec_at [i] . c wcls w ) 0 ) ( ra_callmask ) ^^ -1 ( ra_get a ( ras_occ ) )
        ? != open 0 {
            : i l ( ra_low open )
            ( vec_put [i] . c dover o l )
            ( ra_set a ( ras_used ) | ( ra_get a ( ras_used ) ) << 1 l )
            ^ v
        } {}
        ( ra_set a ( ras_mem ) 1 )
        ^ v
    } {}
    ? ( ra_viarax c a w r ) { ( vec_put [i] . c dover o 0 ) ( ra_set a ( ras_rax ) + w 1 ) ^ v } {}
    ( ra_aside c a w r )
    : ~ i l ( ra_inplace c a w r )
    ? < l 0 { = l ( ra_find c a w r 0 ) } {}
    ? < l 0 {
        = l ( ra_victim c a ( vec_at [i] . c wcls w ) r ( ra_late c a r ) ( ra_spare ( ra_next c a w r ) 0 0 ) F )
        ? >= l 0 { ( ra_evict c a l ) } {}
    } {}
    ? >= l 0 {
        ( vec_put [i] . a cd w + ( vec_at [i] . a cd w ) ( vec_at [i] . a wt r ) )
        ( ra_take a l w 0 )
        ( vec_put [i] . c dover o l )
    } { ( ra_set a ( ras_mem ) 1 ) }
}

@ ra_record inout Rj c inout Ra a i r → v {
    ( ra_set a ( ras_rec ) r ) ( ra_set a ( ras_freed ) 0 ) ( ra_set a ( ras_no ) 0 )
    // an `and` the eqz behind it tests by itself: its reads happen there
    : i cls ( vec_at [i] . a cls r )
    ? == cls ( rac_test ) { ( vec_push [i] . c cxb 0 ) ^ v } {}
    : b call != 0 & cls ( rac_call )
    : b dx != 0 & cls ( rac_dx )
    : ~ i u0 ( vec_at [i] . c uoff r )
    ? > r 0 { ? == ( vec_at [i] . a cls - r 1 ) ( rac_test ) { = u0 ( vec_at [i] . c uoff - r 1 ) } {} } {}
    : i u1 ( vec_at [i] . c uoff + r 1 )
    ? != 0 & cls ( rac_cx ) {  // rcx is this record's scratch from its first instruction on
        ? ! ( ra_isfree a 1 ) { ( ra_vacate c a 1 ? dx 4 0 T ) } {}
        ( ra_set a ( ras_no ) 2 )
    } {}
    ( ra_reads c a r u0 u1 call )
    : ~ i o u0
    ~ < o u1 {  // the cursors pass this record
        : i w ( vec_at [i] . c uweb o )
        ? >= w 0 {
            : ~ i q ( vec_at [i] . a uc w )
            : i qe ( vec_at [i] . a uo + w 1 )
            ~ & < q qe <= ( vec_at [i] . a ur q ) r { = q + q 1 }
            ( vec_put [i] . a uc w q )
        } {}
        = o + o 1
    }
    ( ra_drop c a r u0 u1 0 )
    ( vec_push [i] . c cxb ? ( ra_isfree a 1 ) 0 1 )
    ? call {
        : ~ i m & ( ra_get a ( ras_occ ) ) ( ra_callmask )
        ~ != m 0 {
            : i l ( ra_low m )
            ( ra_vacate c a l ( ra_callmask ) < l 16 )
            = m ( ra_rest m )
        }
    } {}
    ? & dx ! ( ra_isfree a 2 ) { ( ra_vacate c a 2 4 T ) } {}
    = o ( vec_at [i] . c doff r )
    : i de ( vec_at [i] . c doff + r 1 )
    ~ < o de {
        ( ra_write c a r o )
        // the next result takes another register than this one: what it pushed
        // out would be stored in front of the record that makes it
        : i l ( vec_at [i] . c dover o )
        ? < l ( rjl_mem ) { ( ra_set a ( ras_no ) | ( ra_get a ( ras_no ) ) << 1 l ) } {}
        = o + o 1
    }
    ( ra_drop c a r u0 u1 1 )
}

// ── block starts ────────────────────────────────────────────────
// is web w written by a record of the loop [h, e]?
@ ra_written inout Ra a i w i h i e → b {
    : i d1 ( vec_at [i] . a wo + w 1 )
    : i d ( ra_lower . a wr ( vec_at [i] . a wo w ) d1 h )
    ^ & < d d1 <= ( vec_at [i] . a wr d ) e
}

// The edge into block k its start state is taken from: the one whose
// registers cost the other ways in least to match, each counted by how often
// it is taken and once as one of them, since the first is a guess; the
// latest of equals, and among many the one taken most. -1 when none was
// walked yet.
@ ra_mainedge inout Rj c inout Ra a i k → i {
    : i j0 ( vec_at [i] . a po k )
    : i je ( vec_at [i] . a po + k 1 )
    : ~ i best -1
    : ~ i bw 0
    : ~ i n 0
    : ~ i sum 0
    : ~ i j j0
    ~ < j je {
        : i q ( vec_at [i] . a pe j )
        ? < ( vec_at [i] . a pb q ) k {
            : i wt ( vec_at [i] . a ef q )
            ? >= wt bw { = bw wt = best q } {}
            ? > wt 0 { = n + n 1 = sum + sum wt } {}
        } {}
        = j + j 1
    }
    ? | < n 2 > n 12 { ^ best } {}
    : i each + 1 / sum n
    : ~ i least ( ra_never )
    = j j0
    ~ < j je {
        : i q ( vec_at [i] . a pe j )
        ? & < ( vec_at [i] . a pb q ) k > ( vec_at [i] . a ef q ) 0 {
            : ~ i cost 0
            : ~ i z j0
            ~ < z je {
                : i o ( vec_at [i] . a pe z )
                ? & & != o q < ( vec_at [i] . a pb o ) k > ( vec_at [i] . a ef o ) 0 {
                    = cost + cost * + each ( vec_at [i] . a ef o ) ( ra_unlike c a k ( vec_at [i] . a pb q ) ( vec_at [i] . a pb o ) )
                } {}
                = z + z 1
            }
            ? <= cost least { = least cost = best q } {}
        } {}
        = j + j 1
    }
    ^ best
}

// What the end of block o has to do to look like the end of block p, for
// what block k reads: 1 for a move, 2 for a load or a store.
@ ra_unlike inout Rj c inout Ra a i k i p i o → i {
    ? == p o { ^ 0 } {}
    : i lbase * k ( rj_get c ( rjs_w ) )
    : i pm ( vec_at [i] . a outm p )
    : i om ( vec_at [i] . a outm o )
    : ~ i cost 0
    : ~ i m pm
    ~ != m 0 {
        : i l ( ra_low m )
        : i w ( ra_web ( vec_at [i] . a outs + * 32 p l ) )
        ? ( rj_bit . c lin lbase ( vec_at [i] . c wslot w ) ) {
            : i r ( ra_whichin . a outs * 32 o om w l )
            ? != r l { = cost + cost ? < r 0 2 1 } {}
        } {}
        = m ( ra_rest m )
    }
    = m om
    ~ != m 0 {
        : i l ( ra_low m )
        : i w ( ra_web ( vec_at [i] . a outs + * 32 o l ) )
        ? ( rj_bit . c lin lbase ( vec_at [i] . c wslot w ) ) {
            ? < ( ra_whichin . a outs * 32 p pm w l ) 0 { = cost + cost 2 } {}
        } {}
        = m ( ra_rest m )
    }
    ^ cost
}

// web w ← web su along an edge that ends in block k: the register su had
// at the end of block p, when su goes no further
@ ra_movereg inout Rj c inout Ra a i k i p i su i w → i {
    ? < su 0 { ^ -1 } {}
    ? != ( vec_at [i] . c wcls su ) ( vec_at [i] . c wcls w ) { ^ -1 } {}
    : i l ( ra_whichin . a outs * 32 p ( vec_at [i] . a outm p ) su -1 )
    ^ ? & >= l 0 ( ra_isfree a ? < l 0 0 l ) l -1
}

// Block k's start state, into the current one. A block with one way in goes
// on with that block's end state, less what does not live on. `jump`: the
// register file holds some other block's end state.
@ ra_enter inout Rj c inout Ra a i k b jump → v {
    : i r0 ( vec_at [i] . c bfirst k )
    ( ra_set a ( ras_rec ) r0 ) ( ra_set a ( ras_freed ) 0 ) ( ra_set a ( ras_no ) 0 )
    ( ra_set a ( ras_cold ) ( vec_at [i] . a cold k ) )
    : i lbase * k ( rj_get c ( rjs_w ) )
    : i ways - ( vec_at [i] . a po + k 1 ) ( vec_at [i] . a po k )
    : i q ( ra_mainedge c a k )
    : i p ? < q 0 -1 ( vec_at [i] . a pb q )
    : i e ? < q 0 -1 ( ra_eblock c q )
    ? | jump != p - k 1 {
        : ~ i m ( ra_get a ( ras_occ ) )
        ~ != m 0 { ( ra_free a ( ra_low m ) ) = m ( ra_rest m ) }
        ? >= q 0 {
            = m ( vec_at [i] . a outm p )
            ~ != m 0 {
                : i l ( ra_low m )
                : i x ( vec_at [i] . a outs + * 32 p l )
                ? ( rj_bit . c lin lbase ( vec_at [i] . c wslot ( ra_web x ) ) ) { ( ra_take a l ( ra_web x ) & x 1 ) } {}
                = m ( ra_rest m )
            }
        } {}
    } {
        : ~ i m ( ra_get a ( ras_occ ) )
        ~ != m 0 {
            : i l ( ra_low m )
            ? ! ( rj_bit . c lin lbase ( vec_at [i] . c wslot ( vec_at [i] . a reg l ) ) ) { ( ra_free a l ) } {}
            = m ( ra_rest m )
        }
    }
    ? & & == ways 1 >= q 0 < e 0 { ^ v } {}  // (block 0 has the function's entry as another way in)
    ( ra_set a ( ras_quiet ) 1 ) ( ra_set a ( ras_here ) 1 )
    : b head == 2 ( vec_at [i] . c tgt r0 )
    ? == k 0 { ( ra_params c a ) } {}
    ? >= e 0 { ( ra_moved c a k p e ) } {}
    ? head { ? > ( vec_at [i] . a seen k ) 0 { ( ra_again c a k q p ) } { ( ra_loophead c a k q p ) } } {}
    // a home is valid when it is on every way in, and stays valid around a
    // loop that never writes the web
    : i base * 32 k
    : i occ ( ra_get a ( ras_occ ) )
    : ~ i m occ
    ~ != m 0 {
        : i l ( ra_low m )
        : i w ( vec_at [i] . a reg l )
        : ~ i valid ? == k 0 0 ( vec_at [i] . a val l )
        : ~ i j ( vec_at [i] . a po k )
        : i je ( vec_at [i] . a po + k 1 )
        ~ & == valid 1 < j je {
            : i q2 ( vec_at [i] . a pe j )
            : i p2 ( vec_at [i] . a pb q2 )
            ? & < p2 k != q2 q { ? ! ( ra_homed c a q2 p2 w ) { = valid 0 } {} } {}
            = j + j 1
        }
        ? & head == valid 1 { ? ( ra_written a w r0 ( vec_at [i] . c lend r0 ) ) { = valid 0 } {} } {}
        ( vec_put [i] . a val l valid )
        ( vec_put [i] . a ins + base l + * 2 w valid )
        = m ( ra_rest m )
    }
    ( vec_put [i] . a inm k occ )
    ( ra_set a ( ras_quiet ) 0 ) ( ra_set a ( ras_here ) 0 )
}

// What the moves on edge block e, out of block p into block k, write: in
// the source's register when that is free now, in any free one else. What
// that slot held before does not live on.
@ ra_moved inout Rj c inout Ra a i k i p i e → v {
    : i md ( vec_at [i] . c bmd e )
    : i mn ( vec_at [i] . c bmn e )
    : ~ i m ( ra_get a ( ras_occ ) )
    ~ != m 0 {
        : i l ( ra_low m )
        : i s ( vec_at [i] . c wslot ( vec_at [i] . a reg l ) )
        ? & >= s md < s + md mn { ( ra_free a l ) } {}
        = m ( ra_rest m )
    }
    : i lbase * k ( rj_get c ( rjs_w ) )
    : ~ i j ( vec_at [i] . c emoff e )
    : i je ( vec_at [i] . c emoff + e 1 )
    ~ < j je {
        : i w ( vec_at [i] . c emd j )
        ? & > ( vec_at [i] . c wuse w ) 0 ( rj_bit . c lin lbase ( vec_at [i] . c wslot w ) ) {
            : ~ i t ( ra_movereg c a k p ( vec_at [i] . c emu j ) w )
            ? < t 0 { = t ( ra_find c a w ( vec_at [i] . c bfirst k ) 0 ) } {}
            ? >= t 0 { ( ra_take a t w 0 ) } {}
        } {}
        = j + j 1
    }
}

// Which webs loop head k holds, the first time: what came along, less what
// only a caller-saved register has room for in a loop that calls; then what
// the loop reads, nearest reads first when there is no room.
@ ra_loophead inout Rj c inout Ra a i k i q i p → v {
    : i r0 ( vec_at [i] . c bfirst k )
    : i no ? ( ra_callsin c a r0 ) ( ra_callmask ) 0
    : ~ i m & no ( ra_get a ( ras_occ ) )
    ~ != m 0 { ( ra_free a ( ra_low m ) ) = m ( ra_rest m ) }
    : ~ i j ( vec_at [i] . c inoff k )
    : i je ( vec_at [i] . c inoff + k 1 )
    ~ < j je {
        : i w ( vec_at [i] . c inweb j )
        ? & < ( vec_at [i] . a at w ) 0 > ( vec_at [i] . c wuse w ) 0 {
            : i d ( ra_next c a w r0 )
            ? < d ( ra_far ) {
                : ~ i t ( ra_find c a w r0 no )
                ? < t 0 {
                    = t ( ra_victim c a ( vec_at [i] . c wcls w ) r0 no d F )
                    ? >= t 0 { ( ra_evict c a t ) } {}
                } {}
                // (it may have come here in a register this loop has no use for)
                ? >= t 0 { ( ra_take a t w ? < q 0 0 ? ( ra_homed c a q p w ) 1 0 ) } {}
            } {}
        } {}
        = j + j 1
    }
}

// … and every other time: what the loop's own walk had in registers where
// it came back to the head. The loop reads it, or had room for it all the
// way round. The second walk leaves it in the register it comes to the loop
// in, so that the way in moves nothing; if that walk moves it (ra_shuffled),
// the third takes the registers of its back edge, and ends with them.
@ ra_again inout Rj c inout Ra a i k i q i p → v {
    : i r0 ( vec_at [i] . c bfirst k )
    : i no ? ( ra_callsin c a r0 ) ( ra_callmask ) 0
    : i back ( ra_backedge c a k )
    : i pl ( vec_at [i] . a pb back )
    : i e ( ra_eblock c back )
    : i md ? < e 0 0 ( vec_at [i] . c bmd e )
    : i mn ? < e 0 0 ( vec_at [i] . c bmn e )
    : i lbase * k ( rj_get c ( rjs_w ) )
    // what the back edge's own moves write stays where the way in puts it
    : ( Vec i ) phis ( vec_new [i] )
    : ( Vec i ) stay ( vec_new [i] )  // web, register: at home here already
    : b second == 1 ( vec_at [i] . a seen k )
    : ~ i m ( ra_get a ( ras_occ ) )
    ~ != m 0 {
        : i l ( ra_low m )
        : i w ( vec_at [i] . a reg l )
        : i s ( vec_at [i] . c wslot w )
        ? & >= s md < s + md mn { ( vec_push [i] phis w ) } {
            ? & & second ! ( ra_has no l ) ( ra_allbring c a k w ) { ( vec_push [i] stay w ) ( vec_push [i] stay l ) } {}
        }
        ( ra_free a l )
        = m ( ra_rest m )
    }
    : ~ i t0 0
    ~ < t0 ( vec_len [i] stay ) {
        ( ra_take a ( vec_at [i] stay + t0 1 ) ( vec_at [i] stay t0 ) ? < q 0 0 ? ( ra_homed c a q p ( vec_at [i] stay t0 ) ) 1 0 )
        = t0 + t0 2
    }
    = m & ( vec_at [i] . a outm pl ) ^^ -1 no
    ~ != m 0 {
        : i l ( ra_low m )
        : i w ( ra_web ( vec_at [i] . a outs + * 32 pl l ) )
        : i s ( vec_at [i] . c wslot w )
        ? & & ! & >= s md < s + md mn ( rj_bit . c lin lbase s ) < ( vec_at [i] . a at w ) 0 {
            ? ( ra_allbring c a k w ) {
                : i t ? ( ra_isfree a l ) l ( ra_find c a w r0 no )
                ? >= t 0 { ( ra_take a t w ? < q 0 0 ? ( ra_homed c a q p w ) 1 0 ) } {}
            } {}
        } {}
        = m ( ra_rest m )
    }
    : i np ( vec_len [i] phis )
    : ~ i j 0
    ~ < j np {
        : i w ( vec_at [i] phis j )
        : i t ( ra_find c a w r0 no )
        ? >= t 0 { ( ra_take a t w 0 ) } {}
        = j + j 1
    }
}

// the back edge into loop head k that is taken most, the latest of equals
@ ra_backedge inout Rj c inout Ra a i k → i {
    : ~ i best -1
    : ~ i bw 0
    : ~ i j ( vec_at [i] . a po k )
    : i je ( vec_at [i] . a po + k 1 )
    ~ < j je {
        : i q ( vec_at [i] . a pe j )
        : i p ( vec_at [i] . a pb q )
        ? >= p k {
            : i wt ( vec_at [i] . a ef q )
            ? >= wt bw { = bw wt = best q } {}
        } {}
        = j + j 1
    }
    ^ best
}

// does every back edge into loop head k off the cold paths have web w in a
// register?
@ ra_allbring inout Rj c inout Ra a i k i w → b {
    : ~ i j ( vec_at [i] . a po k )
    : i je ( vec_at [i] . a po + k 1 )
    ~ < j je {
        : i q ( vec_at [i] . a pe j )
        : i p ( vec_at [i] . a pb q )
        ? & >= p k == 0 ( vec_at [i] . a cold p ) { ? ! ( ra_brings c a q p w ) { ^ F } {} } {}
        = j + j 1
    }
    ^ T
}

// is there a call off the cold paths in the loop headed at record h?
@ ra_callsin inout Rj c inout Ra a i h → b {
    : i nc ( vec_len [i] . a wcall )
    : i x ( ra_lower . a wcall 0 nc h )
    ^ & < x nc <= ( vec_at [i] . a wcall x ) ( vec_at [i] . c lend h )
}

// does web w's home hold its value at the end of edge q out of block p? A
// web an edge move writes: no.
@ ra_homed inout Rj c inout Ra a i q i p i w → b {
    : i e ( ra_eblock c q )
    ? >= e 0 {
        : i s ( vec_at [i] . c wslot w )
        ? & >= s ( vec_at [i] . c bmd e ) < s + ( vec_at [i] . c bmd e ) ( vec_at [i] . c bmn e ) { ^ F } {}
    } {}
    : i l ( ra_whichin . a outs * 32 p ( vec_at [i] . a outm p ) w ( vec_at [i] . a last w ) )
    ^ | < l 0 == 1 & 1 ( vec_at [i] . a outs + * 32 p ? < l 0 0 l )
}

// The entry values' first places. A parameter stays in the register it
// arrives in when that may hold it; one that has to outlive a call, or came
// through memory, looks for its own.
@ ra_params inout Rj c inout Ra a → v {
    : i np ( rj_get c ( rjs_np ) )
    : i ne ( vec_len [i] . c entw )
    : b fast | == 1 ( rj_get c ( rjs_fast ) ) == np 1
    : ~ i round 0
    ~ < round 2 {
        : ~ i q 0
        ~ < q ne {
            : i w ( vec_at [i] . c entw q )
            : i s ( vec_at [i] . c wslot w )
            : i arr ? & < s np fast ( rj_areg s ) -1
            : i open & ( ra_open c a ( vec_at [i] . c wcls w ) 0 ) ^^ -1 ( ra_get a ( ras_occ ) )
            : b stays & & >= arr 0 ( ra_has open ? < arr 0 0 arr ) ! ( ra_crosses c a w 0 )
            ? & > ( vec_at [i] . c wuse w ) 0 < ( vec_at [i] . a at w ) 0 {
                ? == round 0 { ? stays { ( ra_take a arr w 0 ) } {} } {
                    : ~ i t ( ra_find c a w 0 0 )
                    ? < t 0 {
                        = t ( ra_victim c a ( vec_at [i] . c wcls w ) 0 0 ( ra_next c a w 0 ) F )
                        ? >= t 0 { ( ra_evict c a t ) } {}
                    } {}
                    ? >= t 0 { ( ra_take a t w 0 ) } {}
                }
            } {}
            = q + q 1
        }
        = round + round 1
    }
}

// ── the walk ────────────────────────────────────────────────────
@ ra_walk inout Rj c inout Ra a → v {
    : i n ( rj_get c ( rjs_n ) )
    : i nw ( rj_get c ( rjs_nw ) )
    : i nreal ( rj_get c ( rjs_nreal ) )
    ( vec_clear [i] . c opo ) ( vec_clear [i] . c opk ) ( vec_clear [i] . c opx ) ( vec_clear [i] . c opy ) ( vec_clear [i] . c opw )
    ( vec_clear [i] . c cxb )
    ( ra_fill . c uover ( vec_len [i] . c uslot ) -1 )
    ( ra_fill . c dover ( vec_len [i] . c dslot ) ( rjl_mem ) )
    ( ra_fill . a reg 32 -1 ) ( ra_fill . a val 32 0 )
    ( ra_fill . a at nw -1 ) ( ra_fill . a last nw -1 ) ( ra_fill . a pin nw -1 )
    // (the masks say which entries of the states count: no need to clear those)
    ? == 0 ( vec_len [i] . a ins ) {
        : b _in ( vec_resize_zeroed [i] . a ins * 32 nreal )
        : b _out ( vec_resize_zeroed [i] . a outs * 32 nreal )
    } {}
    ( ra_fill . a inm nreal 0 ) ( ra_fill . a outm nreal 0 )
    ( ra_fill . a ce nw 0 ) ( ra_fill . a cd nw 0 )
    ( vec_clear [i] . a uc )
    ( vec_extend [i] . a uc . a uo )
    ( ra_set a ( ras_used ) 0 ) ( ra_set a ( ras_mem ) 0 ) ( ra_set a ( ras_occ ) 0 )
    ? == 0 ( vec_len [i] . a bu ) { : b _bu ( vec_resize_zeroed [i] . a bu * 2 nreal ) } {}
    : ~ i spare + n ? < * 2 n 1000 * 2 n 1000  // records that may be walked again: a small function's three times
    : ~ b jump F
    : ~ i k 0
    ~ < k nreal {
        ( vec_put [i] . a bu * 2 k ( ra_get a ( ras_used ) ) ) ( vec_put [i] . a bu + * 2 k 1 ( ra_get a ( ras_mem ) ) )
        ( ra_enter c a k jump )
        = jump F
        : ~ i r ( vec_at [i] . c bfirst k )
        : i re ( vec_at [i] . c blast k )
        ~ < r re {
            ( vec_push [i] . c opo ( vec_len [i] . c opk ) )
            ( ra_record c a r )
            = r + r 1
        }
        : i base * 32 k
        : i occ ( ra_get a ( ras_occ ) )
        : ~ i m occ
        ~ != m 0 {
            : i l ( ra_low m )
            ( vec_put [i] . a outs + base l + * 2 ( vec_at [i] . a reg l ) ( vec_at [i] . a val l ) )
            = m ( ra_rest m )
        }
        ( vec_put [i] . a outm k occ )
        // the loops that end here, inner ones first
        : i last - re 1
        : ~ i h ( vec_at [i] . c lhead last )
        : ~ i next + k 1
        ~ & >= h 0 == last ( vec_at [i] . c lend ? < h 0 0 h ) {
            : i kh ( vec_at [i] . c rblk h )
            : i sn ( vec_at [i] . a seen kh )
            ? & >= spare - re h | ( ra_pushed c a kh ) & == sn 1 ( ra_shuffled c a kh ) {
                ( vec_put [i] . a seen kh ? == sn 0 1 2 )
                = spare - spare - re h
                ( ra_unwalk c a h re )
                = next kh = jump T = h -1
            } { = h ( vec_at [i] . a lup h ) }
        }
        = k next
    }
    ( vec_push [i] . c opo ( vec_len [i] . c opk ) )
}

// Forgets the walk over the records [top, re), the last ones walked.
@ ra_unwalk inout Rj c inout Ra a i top i re → v {
    : ~ i r top
    ~ < r re {
        : ~ i q ( vec_at [i] . c opo r )
        : i qe ? < + r 1 re ( vec_at [i] . c opo + r 1 ) ( vec_len [i] . c opk )
        ~ < q qe {
            ? == 1 ( vec_at [i] . c opk q ) {
                : i w ( vec_at [i] . c opw q )
                ( vec_put [i] . a ce w - ( vec_at [i] . a ce w ) ( vec_at [i] . a wt r ) )
            } {}
            = q + q 1
        }
        : ~ i o ( vec_at [i] . c doff r )
        : i de ( vec_at [i] . c doff + r 1 )
        ~ < o de {
            : i w ( vec_at [i] . c dweb o )
            ? & != ( vec_at [i] . c dover o ) ( rjl_mem ) > ( vec_at [i] . c wuse w ) 0 {
                ( vec_put [i] . a cd w - ( vec_at [i] . a cd w ) ( vec_at [i] . a wt r ) )
            } {}
            ( vec_put [i] . c dover o ( rjl_mem ) )
            = o + o 1
        }
        = o ( vec_at [i] . c uoff r )
        : i ue ( vec_at [i] . c uoff + r 1 )
        ~ < o ue {
            ( vec_put [i] . c uover o -1 )
            : i w ( vec_at [i] . c uweb o )
            ? >= w 0 { ( vec_put [i] . a uc w ( ra_lower . a ur ( vec_at [i] . a uo w ) ( vec_at [i] . a uc w ) top ) ) } {}
            = o + o 1
        }
        = r + r 1
    }
    : i q0 ( vec_at [i] . c opo top )
    : b _k ( vec_truncate [i] . c opk q0 )
    : b _x ( vec_truncate [i] . c opx q0 )
    : b _y ( vec_truncate [i] . c opy q0 )
    : b _w ( vec_truncate [i] . c opw q0 )
    : b _o ( vec_truncate [i] . c opo top )
    : b _b ( vec_truncate [i] . c cxb top )
    : i kh ( vec_at [i] . c rblk top )
    ( ra_set a ( ras_used ) ( vec_at [i] . a bu * 2 kh ) )
    ( ra_set a ( ras_mem ) ( vec_at [i] . a bu + * 2 kh 1 ) )
}

// Did the loop headed by block k push out a web its head held? Held or not,
// such a web is loaded once a turn; let go, its register serves the loop
// until the read that needs it.
@ ra_pushed inout Rj c inout Ra a i k → b {
    : ~ i m ( vec_at [i] . a inm k )
    ~ != m 0 {
        ? ! ( ra_allbring c a k ( ra_web ( vec_at [i] . a ins + * 32 k ( ra_low m ) ) ) ) { ^ T } {}
        = m ( ra_rest m )
    }
    ^ F
}

// Does the back edge that is taken most have a web of the head's in another
// register?
@ ra_shuffled inout Rj c inout Ra a i k → b {
    : i q ( ra_backedge c a k )
    : i p ( vec_at [i] . a pb q )
    : i e ( ra_eblock c q )
    : i md ? < e 0 0 ( vec_at [i] . c bmd e )
    : i mn ? < e 0 0 ( vec_at [i] . c bmn e )
    : ~ i m ( vec_at [i] . a inm k )
    ~ != m 0 {
        : i l ( ra_low m )
        : i w ( ra_web ( vec_at [i] . a ins + * 32 k l ) )
        : i s ( vec_at [i] . c wslot w )
        ? & >= s md < s + md mn {} {
            ? != l ( ra_whichin . a outs * 32 p ( vec_at [i] . a outm p ) w l ) { ^ T } {}
        }
        = m ( ra_rest m )
    }
    ^ F
}

// does edge q out of block p have web w in a register, or make it there?
@ ra_brings inout Rj c inout Ra a i q i p i w → b {
    : i e ( ra_eblock c q )
    ? >= e 0 {
        : i s ( vec_at [i] . c wslot w )
        ? & >= s ( vec_at [i] . c bmd e ) < s + ( vec_at [i] . c bmd e ) ( vec_at [i] . c bmn e ) { ^ T } {}
    } {}
    ^ >= ( ra_whichin . a outs * 32 p ( vec_at [i] . a outm p ) w ( vec_at [i] . a last w ) ) 0
}

// ── edges ───────────────────────────────────────────────────────
// One move of the parallel copy on the current edge. `web` ≥ 0: a store
// that only keeps that web's home valid, dropped when its writes store it;
// -2 - w: the store behind a write of web w, dropped when they do not; -1:
// a move either way.
@ ra_fix inout Rj c inout Ra a i dl i ds i sl i ss i web → v {
    ( vec_push [i] . c fdl dl ) ( vec_push [i] . c fds ds ) ( vec_push [i] . c fsl sl ) ( vec_push [i] . c fss ss ) ( vec_push [i] . c fw web )
    ? & >= web -1 | == dl ( rjl_mem ) == sl ( rjl_mem ) { ( ra_set a ( ras_mem ) 1 ) } {}
}

// where web w is at the end of block p, by the scratch map `at`
@ ra_atloc inout Ra a i w → i { : i l ( vec_at [i] . a at w ) ^ ? >= l 0 l ( rjl_mem ) }

@ ra_edges inout Rj c inout Ra a → v {
    : i nreal ( rj_get c ( rjs_nreal ) )
    : i words ( rj_get c ( rjs_w ) )
    : ~ i m ( ra_get a ( ras_occ ) )
    ~ != m 0 { ( ra_free a ( ra_low m ) ) = m ( ra_rest m ) }
    : ~ i p 0
    ~ < p nreal {
        : i pbase * 32 p
        : i pm ( vec_at [i] . a outm p )
        = m pm
        ~ != m 0 { : i l ( ra_low m ) ( vec_put [i] . a at ( ra_web ( vec_at [i] . a outs + pbase l ) ) l ) = m ( ra_rest m ) }
        : ~ i q ( vec_at [i] . c soff p )
        : i qe ( vec_at [i] . c soff + p 1 )
        ~ < q qe {
            ( vec_push [i] . c fo ( vec_len [i] . c fdl ) )
            : i t ( ra_target c q )
            : i e ( ra_eblock c q )
            // the one way into a block: it starts as this one ends
            ? | >= e 0 | == t 0 > - ( vec_at [i] . a po + t 1 ) ( vec_at [i] . a po t ) 1 { ( ra_edge c a p q t e ) } {}
            ? != 0 ( vec_at [i] . c ctxe q ) { ( ra_fix c a 7 -1 ( rjl_ctx ) -1 -1 ) } {}
            ( vec_push [i] . c fearly ? ( ra_early c a p q t ) 1 0 )
            = q + q 1
        }
        = m pm
        ~ != m 0 { ( vec_put [i] . a at ( ra_web ( vec_at [i] . a outs + pbase ( ra_low m ) ) ) -1 ) = m ( ra_rest m ) }
        = p + p 1
    }
    ( vec_push [i] . c fo ( vec_len [i] . c fdl ) )
}

// The copy on edge q from block p to block t, `at` holding p's end state:
// what t starts with in a register, what t reads from a home p left stale,
// and wasm's own moves (edge block e).
@ ra_edge inout Rj c inout Ra a i p i q i t i e → v {
    : i pbase * 32 p
    : i tbase * 32 t
    : i tm ( vec_at [i] . a inm t )
    : i lbase * t ( rj_get c ( rjs_w ) )
    : ~ i cost ( vec_at [i] . a wt - ( vec_at [i] . c blast p ) 1 )
    : i tcost ( vec_at [i] . a wt ( vec_at [i] . c bfirst t ) )
    ? < tcost cost { = cost tcost } {}
    : i md ? < e 0 0 ( vec_at [i] . c bmd e )
    : i mn ? < e 0 0 ( vec_at [i] . c bmn e )
    : ~ i m tm
    ~ != m 0 {
        : i l ( ra_low m )
        : i w ( ra_web ( vec_at [i] . a ins + tbase l ) )
        : i s ( vec_at [i] . c wslot w )
        ? & >= s md < s + md mn {} {
            : i sl ( ra_atloc a w )
            ? != sl l { ( ra_fix c a l s sl s -1 ) } {}
        }
        = m ( ra_rest m )
    }
    = m ( vec_at [i] . a outm p )
    ~ != m 0 {
        : i l ( ra_low m )
        : i x ( vec_at [i] . a outs + pbase l )
        ? == 0 & x 1 {
            : i v ( ra_web x )
            : i s ( vec_at [i] . c wslot v )
            ? & ! & >= s md < s + md mn ( rj_bit . c lin lbase s ) {
                ? < ( ra_whichin . a ins tbase tm v l ) 0 {
                    ( ra_fix c a ( rjl_mem ) s l s v )
                    ( vec_put [i] . a ce v + ( vec_at [i] . a ce v ) cost )
                } {}
            } {}
        } {}
        = m ( ra_rest m )
    }
    ? < e 0 { ^ v } {}
    : i ms ( vec_at [i] . c bms e )
    : i m0 ( vec_at [i] . c emoff e )
    : ~ i j 0
    ~ < j mn {
        : i w ( vec_at [i] . c emd + m0 j )
        : i su ( vec_at [i] . c emu + m0 j )
        ? > ( vec_at [i] . c wuse w ) 0 {
            : i sl ? < su 0 ( rjl_imm ) ( ra_atloc a su )
            : i r ( ra_whichin . a ins tbase tm w ( vec_at [i] . a last w ) )
            ( ra_fix c a ? >= r 0 r ( rjl_mem ) + md j sl + ms j -1 )
            // the store its policy may ask for behind this write
            ? >= r 0 {
                ( vec_put [i] . a cd w + ( vec_at [i] . a cd w ) cost )
                ( ra_fix c a ( rjl_mem ) + md j sl + ms j - -2 w )
            } {}
        } {}
        = j + j 1
    }
}

// May the copy on edge q, the back edge of a loop that ends in a
// conditional branch, run in front of that branch? Then it must overwrite
// nothing the way out still reads — its own copy's sources included, which
// are live into the edge block on it. (Storing a web's home, web ≥ 0,
// overwrites nothing.)
@ ra_early inout Rj c inout Ra a i p i q i t → b {
    : i q0 ( vec_at [i] . c soff p )
    ? | > t p | != q q0 != ( vec_at [i] . c soff + p 1 ) + q0 2 { ^ F } {}
    ? == 169 ( rj_rw c - ( vec_at [i] . c blast p ) 1 0 ) { ^ F } {}
    : i out * ( vec_at [i] . c ssucc + q 1 ) ( rj_get c ( rjs_w ) )
    : ~ i f ( vec_at [i] . c fo q )
    : i fe ( vec_len [i] . c fdl )
    ~ < f fe {
        : i dl ( vec_at [i] . c fdl f )
        : ~ i s -1
        ? == dl ( rjl_mem ) {
            ? < ( vec_at [i] . c fw f ) 0 { = s ( vec_at [i] . c fds f ) } {}
        } {
            ? ( ra_has ( vec_at [i] . a outm p ) dl ) { = s ( vec_at [i] . c wslot ( ra_web ( vec_at [i] . a outs + * 32 p dl ) ) ) } {}
        }
        ? >= s 0 { ? ( rj_bit . c lin out s ) { ^ F } {} } {}
        = f + f 1
    }
    ^ T
}

// Where the head at record rjs_osr expects each value that enters it, for an
// entry from outside (rj_osr). None when it is no block two ways lead to.
@ ra_osr inout Rj c inout Ra a → v {
    : i r ( rj_get c ( rjs_osr ) )
    : i k ( vec_at [i] . c rblk r )
    : i ways - ( vec_at [i] . a po + k 1 ) ( vec_at [i] . a po k )
    ? | | != r ( vec_at [i] . c bfirst k ) != 2 ( vec_at [i] . c tgt r ) & < ways 2 != k 0 { ( rj_set c ( rjs_osr ) -1 ) ^ v } {}
    : ~ i j ( vec_at [i] . c inoff k )
    ~ < j ( vec_at [i] . c inoff + k 1 ) {
        : i w ( vec_at [i] . c inweb j )
        ? & >= w 0 > ( vec_at [i] . c wuse w ) 0 {
            : i l ( ra_whichin . a ins * 32 k ( vec_at [i] . a inm k ) w ( vec_at [i] . a last w ) )
            ( vec_push [i] . c osw w ) ( vec_push [i] . c osl ? >= l 0 l ( rjl_mem ) )
        } {}
        = j + j 1
    }
}

// Where each web's home is kept valid: behind its writes when that costs
// less than storing it at every place it is pushed out.
@ ra_policy inout Rj c inout Ra a → v {
    : i nw ( rj_get c ( rjs_nw ) )
    : ~ i w 0
    ~ < w nw {
        : i ce ( vec_at [i] . a ce w )
        : b behind & > ce 0 < ( vec_at [i] . a cd w ) ce
        ( vec_push [i] . c wstore ? behind 1 0 )
        ? behind { ( ra_set a ( ras_mem ) 1 ) } {}
        = w + w 1
    }
}

// ── the context ─────────────────────────────────────────────────
// Every callee wants the context in rdi. A function that puts webs there
// saves the context at [rsp] and loads it back in front of its calls — of
// those a web's value may still be in rdi at, for a callee returns rdi as it
// got it: `ctxd`. And where a loop calls and has no web in rdi itself, the
// ways into it bring the context along (`ctxe`), so that no turn loads it for
// what the code in front of the loop had there.

// what record r leaves in rdi: 0 what was there, 1 the context, 2 something else
@ ra_ctxout inout Rj c inout Ra a i r → i {
    : i op ( rj_rw c r 0 )
    : ~ i out 0
    ? != 0 & ( vec_at [i] . a cls r ) ( rac_call ) { = out ? | | == op 50 == op 210 == op 170 1 2 } {}
    : ~ i o ( vec_at [i] . c doff r )
    ~ < o ( vec_at [i] . c doff + r 1 ) { ? == 7 ( rj_dloc c o ) { = out 2 } {} = o + o 1 }
    ^ out
}

// do the instructions in front of record r put something into rdi?
@ ra_ctxfront inout Rj c i r → b {
    : ~ i k ( vec_at [i] . c opo r )
    ~ < k ( vec_at [i] . c opo + r 1 ) {
        ? & == 7 ( vec_at [i] . c opx k ) != 1 ( vec_at [i] . c opk k ) { ^ T } {}
        = k + k 1
    }
    ^ F
}

@ ra_ctx inout Rj c inout Ra a → v {
    : i n ( rj_get c ( rjs_n ) )
    : i nreal ( rj_get c ( rjs_nreal ) )
    ( ra_fill . c ctxd n 0 )
    ( ra_fill . c ctxe ( vec_at [i] . c soff nreal ) 0 )
    // (every call counts, those on cold paths too: `callr`, not `wcall`)
    ? | ! ( ra_has ( ra_get a ( ras_used ) ) 7 ) == 0 ( vec_len [i] . c callr ) { ^ v } {}
    : ( Vec i ) out ( vec_new [i] )  // per block, as ra_ctxout
    : ( Vec i ) din ( vec_new [i] )  // per block: 1 when it may start with something else in rdi
    : ( Vec i ) webs ( vec_new [i] )  // blocks in front of this one that touch rdi themselves
    : ~ i nweb 0
    : ~ i k 0
    ~ < k nreal {
        : b held ( ra_has ( vec_at [i] . a inm k ) 7 )
        : ~ i x ? held 2 0
        : ~ b any held
        : ~ i r ( vec_at [i] . c bfirst k )
        ~ < r ( vec_at [i] . c blast k ) {
            ? ( ra_ctxfront c r ) { = x 2 = any T } {}
            : i y ( ra_ctxout c a r )
            ? != y 0 { = x y ? == y 2 { = any T } {} } {}
            = r + r 1
        }
        ( vec_push [i] out x ) ( vec_push [i] din ? held 1 0 ) ( vec_push [i] webs nweb )
        ? any { = nweb + nweb 1 } {}
        = k + k 1
    }
    ( vec_push [i] webs nweb )
    : ~ b more T
    ~ more {
        = more F
        = k 0
        ~ < k nreal {
            : ~ i x ( vec_at [i] out k )
            ? == x 0 { = x ? == 1 ( vec_at [i] din k ) 2 1 } {}
            : ~ i q ( vec_at [i] . c soff k )
            : i qe ( vec_at [i] . c soff + k 1 )
            // (a back edge's copy may run in front of the branch, on both its ways: ra_early)
            : ~ i t 0
            = t q
            ~ < t qe { : i b0 ( ra_target c t ) ? & <= b0 k ( ra_has ( vec_at [i] . a inm b0 ) 7 ) { = x 2 } {} = t + t 1 }
            ~ < q qe {
                : i to ( ra_target c q )
                ? == x 2 {
                    ? & > to k ( ra_ctxfree c a webs to q ) { ( vec_put [i] . c ctxe q 1 ) } {
                        ? == 0 ( vec_at [i] din to ) { ( vec_put [i] din to 1 ) = more T } {}
                    }
                } {}
                = q + q 1
            }
            = k + k 1
        }
    }
    = k 0
    ~ < k nreal {
        : ~ i x ? == 1 ( vec_at [i] din k ) 2 1
        : ~ i r ( vec_at [i] . c bfirst k )
        ~ < r ( vec_at [i] . c blast k ) {
            ? ( ra_ctxfront c r ) { = x 2 } {}
            : i y ( ra_ctxout c a r )
            ? & == x 2 != 0 & ( vec_at [i] . a cls r ) ( rac_call ) { ( vec_put [i] . c ctxd r 1 ) } {}
            ? != y 0 { = x y } {}
            = r + r 1
        }
        = k + k 1
    }
}

// is block k the head of a loop that leaves rdi alone, and calls more often
// than edge q brings it in?
@ ra_ctxfree inout Rj c inout Ra a ( Vec i ) webs i k i q → b {
    : i h ( vec_at [i] . c bfirst k )
    ? | >= h ( rj_get c ( rjs_n ) ) != h ( vec_at [i] . c lhead h ) { ^ F } {}
    : i e ( vec_at [i] . c lend h )
    ? != ( vec_at [i] webs k ) ( vec_at [i] webs + ( vec_at [i] . c rblk e ) 1 ) { ^ F } {}
    : ~ i calls 0
    : ~ i x ( ra_lower . a wcall 0 ( vec_len [i] . a wcall ) h )
    ~ < x ( vec_len [i] . a wcall ) {
        ? > ( vec_at [i] . a wcall x ) e { ^ > calls ( vec_at [i] . a ef q ) } {}
        = calls + calls ( vec_at [i] . a wt ( vec_at [i] . a wcall x ) )
        = x + x 1
    }
    ^ > calls ( vec_at [i] . a ef q )
}

// ── entry ───────────────────────────────────────────────────────
@ ra_new → Ra {
    ^ @ Ra {
        ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] )
        ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] )
        ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] )
        ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] )
        ( vec_new [i] ) ( vec_new [i] )
    }
}

@ ra_start inout Ra a → v {
    ( vec_clear [i] . a uo ) ( vec_clear [i] . a ur ) ( vec_clear [i] . a uc ) ( vec_clear [i] . a wo )
    ( vec_clear [i] . a wr ) ( vec_clear [i] . a die ) ( vec_clear [i] . a reg ) ( vec_clear [i] . a val )
    ( vec_clear [i] . a at ) ( vec_clear [i] . a last ) ( vec_clear [i] . a pin ) ( vec_clear [i] . a ins )
    ( vec_clear [i] . a inm ) ( vec_clear [i] . a outs ) ( vec_clear [i] . a outm ) ( vec_clear [i] . a po )
    ( vec_clear [i] . a pe ) ( vec_clear [i] . a pb ) ( vec_clear [i] . a cold ) ( vec_clear [i] . a lup )
    ( vec_clear [i] . a ce ) ( vec_clear [i] . a cd ) ( vec_clear [i] . a seen ) ( vec_clear [i] . a bu )
    ( vec_clear [i] . a wcall ) ( vec_clear [i] . a wdx ) ( vec_clear [i] . a cls ) ( vec_clear [i] . a wt )
    ( vec_clear [i] . a ef ) ( vec_clear [i] . a st )
    ( ra_fill . a st ( ras_n ) 0 )
}

// Allocate the function. Leaves behind: uover per read and dover per
// write; the instructions in front of each record (opo, opk …); the copy on
// each edge (fo, fdl …); wstore per web; cxb per record; and, for the
// prologue, wloc of the webs that are live on entry.
@ ra_run inout Rj c inout Ra a → v {
    : i nw ( rj_get c ( rjs_nw ) )
    : i nreal ( rj_get c ( rjs_nreal ) )
    ( rj_flagwebs c )
    ( ra_start a )
    ( ra_graph c a )
    ( ra_lists c a )
    ( ra_deaths c a )
    ( ra_fill . a seen nreal 0 )
    // the copies' other direction: what a copy's source would like
    : ~ i w 0
    ~ < w nw { ( vec_push [i] . c wback -1 ) = w + w 1 }
    = w 0
    ~ < w nw { : i m ( vec_at [i] . c whint w ) ? >= m 0 { ( vec_put [i] . c wback m w ) } {} = w + w 1 }
    ( ra_walk c a )
    ( ra_ctx c a )
    ( ra_edges c a )
    : i ne ( vec_len [i] . c entw )
    : ~ i q 0
    ~ < q ne {
        : i e ( vec_at [i] . c entw q )
        ? > ( vec_at [i] . c wuse e ) 0 {
            ( vec_put [i] . a cd e + ( vec_at [i] . a cd e ) 64 )
            : i l ( ra_whichin . a ins 0 ( vec_at [i] . a inm 0 ) e -1 )
            ( vec_put [i] . c wloc e ? >= l 0 l ( rjl_mem ) )
            ? < l 0 { ( ra_set a ( ras_mem ) 1 ) } {}
        } {}
        = q + q 1
    }
    ( ra_policy c a )
    ( rj_set c ( rjs_used ) ( ra_get a ( ras_used ) ) )
    ( rj_set c ( rjs_fl ) ? & == 0 ( vec_len [i] . c callr ) == 0 ( ra_get a ( ras_mem ) ) 1 0 )
}

// NURL_NWASM_RJIT_TRACE=<fidx>: where every read and write went, and what
// sits between the records
@ ra_trace inout Rj c → v {
    : i n ( rj_get c ( rjs_n ) )
    : ~ i r 0
    ~ < r n {
        : i k ( vec_at [i] . c rblk r )
        ? == r ( vec_at [i] . c bfirst k ) { ( nurl_eprint `[ra] block ` ) ( nurl_eprint ( nurl_str_int k ) ) ( nurl_eprint `\n` ) } {}
        : ~ i q ( vec_at [i] . c opo r )
        ~ < q ( vec_at [i] . c opo + r 1 ) {
            : i kind ( vec_at [i] . c opk q )
            ( nurl_eprint ? == kind 0 `[ra]     load ` ? == kind 1 `[ra]     store ` `[ra]     move ` )
            ( nurl_eprint ( nurl_str_int ( vec_at [i] . c opx q ) ) ) ( nurl_eprint `, ` ) ( nurl_eprint ( nurl_str_int ( vec_at [i] . c opy q ) ) )
            ( nurl_eprint ? & == kind 1 == 1 ( vec_at [i] . c wstore ( vec_at [i] . c opw q ) ) ` (behind its writes)\n` `\n` )
            = q + q 1
        }
        ( nurl_eprint `[ra] ` ) ( nurl_eprint ( nurl_str_int r ) ) ( nurl_eprint ` op ` ) ( nurl_eprint ( nurl_str_int ( rj_rw c r 0 ) ) )
        : ~ i o ( vec_at [i] . c uoff r )
        ~ < o ( vec_at [i] . c uoff + r 1 ) {
            ( nurl_eprint ` s` ) ( nurl_eprint ( nurl_str_int ( rj_us c o ) ) ) ( nurl_eprint `:` ) ( nurl_eprint ( nurl_str_int ( rj_uloc c o ) ) )
            = o + o 1
        }
        ( nurl_eprint ` →` )
        = o ( vec_at [i] . c doff r )
        ~ < o ( vec_at [i] . c doff + r 1 ) {
            ( nurl_eprint ` s` ) ( nurl_eprint ( nurl_str_int ( rj_ds c o ) ) ) ( nurl_eprint `:` ) ( nurl_eprint ( nurl_str_int ( rj_dloc c o ) ) )
            = o + o 1
        }
        ( nurl_eprint `\n` )
        = r + r 1
    }
}
