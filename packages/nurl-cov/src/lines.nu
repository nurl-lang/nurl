// nurl-cov/lines.nu — from basic blocks to "this line ran N times".
//
// A line is not a block, and the answer is not "add up the blocks that
// touch it". A condition and the two arms it guards can all carry the same
// source line; adding them reports the line running twice as often as the
// function was entered. The rule that IS correct — and the one `gcov`
// itself implements — measures flow instead of blocks:
//
//   the count of a line is the traffic ENTERING that line's blocks from
//   outside them, plus the traffic that goes round in circles INSIDE them.
//
// The first part is a sum over incoming arcs whose source is not itself on
// the line (the entry block has no predecessors, so its outgoing arcs stand
// in). The second part is what makes a one-line loop report the number of
// iterations rather than the single entry into it; finding it is cycle
// cancelling over the line's own sub-graph, repeatedly draining the
// cheapest arc of some cycle until no cycle is left.
//
// Both halves are needed. Without the first, a loop header reports its
// back-edge only; without the second, it reports the one entry.
//
// The same table drives the annotated listing and the merged report, so
// there is exactly one implementation of the rule in this package.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `gcov.nu`
$ `stdlib/std/arc.nu`

// Occurrence table stride: one row each time a block names a line.
: i LOC_W 4
: i LOC_LINE 0
: i LOC_FN 1
: i LOC_BLK 2
: i LOC_LAST 3  // the last line that the block names

// Branch table stride.
: i LBR_W 3
: i LBR_LINE 0
: i LBR_COUNT 1  // this arc's traffic
: i LBR_TOTAL 2  // traffic over all arcs leaving the same block

// Function-start table stride.
: i LFN_W 2
: i LFN_LINE 0
: i LFN_FN 1

: LineTabImpl {
    i src  // which of the object's source files this describes
    i maxline
    ( Vec i ) exists  // per line: 1 when some block names it
    ( Vec i ) count  // per line: executions
    ( Vec i ) br  // stride LBR_W, in gcov's print order
    ( Vec i ) fnrow  // stride LFN_W: functions starting on a line
    ( Vec i ) occ  // stride LOC_W
    ( Vec i ) occ_next  // next occurrence on the same line, + 1
    ( Vec i ) head  // per line: first occurrence + 1
    ( Vec i ) tail  // per line: last occurrence + 1
}

// A LineTab is a handle on its state in an Arc (stdlib/std/arc.nu):
// every copy is the same state, and the last owner releases it.
: LineTab { ( Arc LineTabImpl ) a }

@ LineTab_share LineTab h → LineTab { ^ @ LineTab { ( arc_clone [LineTabImpl] . h a ) } }

@ LineTab_drop sink LineTab h → v {}

// The table's columns, read in place: a column is never handed out as a
// Vec, which out of a shared table would be a copy of it per call.
@ linetab_maxline LineTab h → i { ^ . ( arc_get [LineTabImpl] . h a ) maxline }

// Per-line columns, indexed by line number; 0 past the end.
@ linetab_lines LineTab h → i { ^ ( vec_len [i] . ( arc_get [LineTabImpl] . h a ) exists ) }

@ linetab_exists_at LineTab h i line → i { ^ ( __ln_at . ( arc_get [LineTabImpl] . h a ) exists line ) }

@ linetab_count_at LineTab h i line → i { ^ ( __ln_at . ( arc_get [LineTabImpl] . h a ) count line ) }

// Branch rows (stride LBR_W) and function-start rows (stride LFN_W).
@ linetab_br_rows LineTab h → i { ^ / ( vec_len [i] . ( arc_get [LineTabImpl] . h a ) br ) LBR_W }

@ linetab_br_at LineTab h i row i field → i { ^ ( __ln_at . ( arc_get [LineTabImpl] . h a ) br + * row LBR_W field ) }

@ linetab_fn_rows LineTab h → i { ^ / ( vec_len [i] . ( arc_get [LineTabImpl] . h a ) fnrow ) LFN_W }

@ linetab_fn_at LineTab h i row i field → i { ^ ( __ln_at . ( arc_get [LineTabImpl] . h a ) fnrow + * row LFN_W field ) }

@ __ln_at ( Vec i ) v i idx → i {
    ^ ?? ( vec_get [i] v idx ) { T x → x F _ → 0 }
}

@ __ln_grow ( Vec i ) v i idx → v {
    : i have ( vec_len [i] v )
    ? > + idx 1 have {
        : ~ i k have
        ~ < k + idx 1 { ( vec_push [i] v 0 ) = k + k 1 }
    } {}
}

// Append to the tail, so a chain keeps insertion order.
@ __ln_link ( Vec i ) head ( Vec i ) tail ( Vec i ) next i key i slot → v {
    ? == 0 ( __ln_at head key ) {
        ( vec_set [i] head key + slot 1 )
    } {
        ( vec_set [i] next - ( __ln_at tail key ) 1 + slot 1 )
    }
    ( vec_set [i] tail key + slot 1 )
}

@ __ln_zeros i n → ( Vec i ) {
    : ( Vec i ) v ( vec_new [i] )
    : ~ i k 0
    ~ < k n { ( vec_push [i] v 0 ) = k + k 1 }
    ^ v
}

// ── Building the table ───────────────────────────────────────────

// Let go of `t` now rather than at the end of its owner's scope.
@ linetab_free sink LineTab t → v {}

@ lines_build GcovObj o i src → LineTab {
    : ~ LineTabImpl t @ LineTabImpl {
        src 0
        ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] )
        ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] )
    }
    : i nfn ( gcov_src_fn_count o src )
    : ~ i k 0
    ~ < k nfn {
        : i fi ( gcov_src_fn_at o src k )
        ? == src ( gcov_fn_src o fi ) {
            : i fl ( gcov_fn_line o fi )
            ( vec_push [i] . t fnrow fl )
            ( vec_push [i] . t fnrow fi )
        } {}
        ( __ln_scan_fn o t fi src )
        = k + k 1
    }
    ( __ln_resolve o t )
    // Built: nothing changes it from here on, so every copy reads it
    // without a lock.
    ^ @ LineTab { ( arc_new [LineTabImpl] t ) }
}

// Walk one function's block-line rows in BLOCK order, which is the order
// gcov visits them and therefore the order a line's blocks are listed in.
// The notes store them per block already, but nothing in the format
// promises ascending order, so the rows are chained per block first.
@ __ln_scan_fn GcovObj o inout LineTabImpl t i fi i src → v {
    : i nb ( gcov_fn_nblocks o fi )
    ? == nb 0 { ^ v } {}
    : i first ( gcov_fn_bl_first o fi )
    : i blend ( gcov_fn_bl_end o fi )
    : i nrow / - blend first GBL_W
    ? == nrow 0 { ^ v } {}
    : ( Vec i ) bhead ( __ln_zeros nb )
    : ( Vec i ) btail ( __ln_zeros nb )
    : ( Vec i ) bnext ( __ln_zeros nrow )
    : ~ i k 0
    ~ < k nrow {
        : i blk ( gcov_bl_block o + first * k GBL_W )
        ? < blk nb { ( __ln_link bhead btail bnext blk k ) } {}
        = k + k 1
    }
    : ~ i b 0
    ~ < b nb {
        : ~ i slot ( __ln_at bhead b )
        : i last ? > slot 0 ( gcov_bl_line o + first * - ( __ln_at btail b ) 1 GBL_W ) -1
        ~ > slot 0 {
            : i row + first * - slot 1 GBL_W
            ? == src ( gcov_bl_src o row ) {
                ( __ln_add_occ t ( gcov_bl_line o row ) fi b last )
            } {}
            = slot ( __ln_at bnext - slot 1 )
        }
        = b + b 1
    }
}

@ __ln_add_occ inout LineTabImpl t i line i fi i blk i last → v {
    : i slot / ( vec_len [i] . t occ ) LOC_W
    ( vec_push [i] . t occ line )
    ( vec_push [i] . t occ fi )
    ( vec_push [i] . t occ blk )
    ( vec_push [i] . t occ last )
    ( vec_push [i] . t occ_next 0 )
    ( __ln_grow . t head line )
    ( __ln_grow . t tail line )
    ( __ln_grow . t exists line )
    ( __ln_grow . t count line )
    ( vec_set [i] . t exists line 1 )
    ( __ln_link . t head . t tail . t occ_next line slot )
    ? > line . t maxline { = . t maxline line } {}
}

@ __ln_occ LineTabImpl t i slot i field → i {
    ^ ( __ln_at . t occ + * slot LOC_W field )
}

// What the counting of one line works with, kept from line to line. A line's
// occurrences are in function order (lines_build), so its blocks are taken one
// function at a time: only they have arcs to each other. A generic function
// has as many of them on a line as it has instances.
: LnWork {
    ( Vec i ) at  // per block of the function: its node + 1, 0 when it is not on the line
    ( Vec i ) node  // the function's blocks on the line, each once
    ( Vec i ) off  // per node: its first arc in to / cc / from; one more at the end
    ( Vec i ) to  // arcs inside the line, grouped by the node they leave
    ( Vec i ) cc  // what is left of their traffic
    ( Vec i ) from
    ( Vec i ) done  // per node: 1 when no cycle can be reached from it
    ( Vec i ) incoming  // per node on the path: the arc that led to it + 1, -1 for the first
    ( Vec i ) path  // the path of the search, and the next arc to try at each of its nodes
    ( Vec i ) next
}

@ __ln_resolve GcovObj o inout LineTabImpl t → v {
    : ~ LnWork w @ LnWork {
        ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] )
        ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] )
    }
    : ~ i line 1
    ~ <= line . t maxline {
        : ~ i slot ( __ln_at . t head line )
        ? != 0 slot {
            : ~ i total 0
            ~ > slot 0 {
                // One function's blocks on the line, from this occurrence on.
                : i fi ( __ln_occ t - slot 1 LOC_FN )
                : ~ i end slot
                ( vec_clear [i] . w node )
                ~ & > end 0 == fi ( __ln_occ t - end 1 LOC_FN ) {
                    : i blk ( __ln_occ t - end 1 LOC_BLK )
                    ( __ln_grow . w at blk )
                    ? == 0 ( __ln_at . w at blk ) {
                        ( vec_push [i] . w node blk )
                        ( vec_set [i] . w at blk ( vec_len [i] . w node ) )
                    } {}
                    = end ( __ln_at . t occ_next - end 1 )
                }
                ~ != slot end {
                    = total + total ( __ln_entering o w fi ( __ln_occ t - slot 1 LOC_BLK ) )
                    = slot ( __ln_at . t occ_next - slot 1 )
                }
                = total + total ( __ln_cycles o w fi )
                : ~ i k 0
                ~ < k ( vec_len [i] . w node ) { ( vec_set [i] . w at ( __ln_at . w node k ) 0 ) = k + k 1 }
            }
            ( vec_set [i] . t count line total )
            ( __ln_line_branches o t line )
        } {}
        = line + line 1
    }
}

// The traffic that enters block `blk` of function `fi` from outside the line.
@ __ln_entering GcovObj o LnWork w i fi i blk → i {
    : ~ i total 0
    ? == blk 0 {
        // The entry block has no predecessors worth trusting: the
        // synthetic exit-to-entry arc is one, and for a function
        // that forks or exits abnormally its count is not the
        // traffic that arrived. gcov reads block 0 from its OUTGOING
        // arcs instead, and so does this.
        : ~ i a ( gcov_edge_first o fi blk 1 )
        ~ > a 0 {
            = total + total ( gcov_arc_count o ( gcov_edge_arc a ) )
            = a ( gcov_edge_next o a 1 )
        }
    } {
        : ~ i a ( gcov_edge_first o fi blk 0 )
        ~ > a 0 {
            : i ai ( gcov_edge_arc a )
            // (from a block of the line it is traffic already inside)
            ? == 0 ( __ln_at . w at ( gcov_arc_src o ai ) ) { = total + total ( gcov_arc_count o ai ) } {}
            = a ( gcov_edge_next o a 0 )
        }
    }
    ^ total
}

// ── Branches ─────────────────────────────────────────────────────
//
// A decision is reported on the LAST line its block names, and only when
// the block has more than one way out. The denominator is the traffic over
// all of them: zero means the decision was never reached, which reads very
// differently from "reached, and always went the same way".

@ __ln_line_branches GcovObj o inout LineTabImpl t i line → v {
    : ~ i slot ( __ln_at . t head line )
    ~ > slot 0 {
        : i s - slot 1
        : i fi ( __ln_occ t s LOC_FN )
        : i blk ( __ln_occ t s LOC_BLK )
        ? == line ( __ln_occ t s LOC_LAST ) {
            : ~ i n 0
            : ~ i sum 0
            : ~ i a ( gcov_edge_first o fi blk 1 )
            ~ > a 0 {
                = n + n 1
                = sum + sum ( gcov_arc_count o ( gcov_edge_arc a ) )
                = a ( gcov_edge_next o a 1 )
            }
            ? > n 1 {
                = a ( gcov_edge_first o fi blk 1 )
                ~ > a 0 {
                    ( vec_push [i] . t br line )
                    ( vec_push [i] . t br ( gcov_arc_count o ( gcov_edge_arc a ) ) )
                    ( vec_push [i] . t br sum )
                    = a ( gcov_edge_next o a 1 )
                }
            } {}
        } {}
        = slot ( __ln_at . t occ_next s )
    }
}

// ── Cycles ───────────────────────────────────────────────────────
//
// Traffic that never leaves the line: a loop written on one line. Naming
// loops in a flow graph is hard; cancelling cycles is not. Repeatedly find
// any cycle among the line's blocks, drain its cheapest arc, and add what
// was drained. When no cycle is left, the total is the number of times the
// line went round.

@ __ln_cycles GcovObj o inout LnWork w i fi → i {
    : i nn ( vec_len [i] . w node )
    ? < nn 2 { ^ 0 } {}

    // The arcs that stay inside the line.
    ( vec_clear [i] . w off )
    ( vec_clear [i] . w to )
    ( vec_clear [i] . w cc )
    ( vec_clear [i] . w from )
    : ~ i u 0
    ~ < u nn {
        ( vec_push [i] . w off ( vec_len [i] . w to ) )
        : ~ i a ( gcov_edge_first o fi ( __ln_at . w node u ) 1 )
        ~ > a 0 {
            : i ai ( gcov_edge_arc a )
            : i v - ( __ln_at . w at ( gcov_arc_dst o ai ) ) 1
            // (a self-arc is no cycle here)
            ? & >= v 0 != v u {
                ( vec_push [i] . w to v )
                ( vec_push [i] . w cc ( gcov_arc_count o ai ) )
                ( vec_push [i] . w from u )
            } {}
            = a ( gcov_edge_next o a 1 )
        }
        = u + u 1
    }
    ( vec_push [i] . w off ( vec_len [i] . w to ) )
    ? == 0 ( vec_len [i] . w to ) { ^ 0 } {}

    ( vec_clear [i] . w done )
    ( vec_clear [i] . w incoming )
    = u 0
    ~ < u nn {
        ( vec_push [i] . w done 0 )
        ( vec_push [i] . w incoming 0 )
        = u + u 1
    }
    : ~ i total 0
    = u 0
    ~ < u nn {
        ? == 0 ( __ln_at . w done u ) { = total + total ( __ln_drain w u ) } {}
        = u + u 1
    }
    ^ total
}

// Drain every cycle that can be reached from node `root`: a depth-first
// search that, when it closes one, takes the traffic of the cycle's cheapest
// arc off all of its arcs and returns the sum of what it took.
//
// Which cycles are found in which order is part of the answer, as gcov begins
// again at `root` after each. So does this, without going there: taking
// traffic off makes no new way round, so a node that is done stays done and an
// arc passed over stays so, and the search from `root` would come back over
// the same path to the first of its arcs that has nothing left.
@ __ln_drain inout LnWork w i root → i {
    : ~ i total 0
    ( vec_clear [i] . w path )
    ( vec_clear [i] . w next )
    ( __ln_step w root -1 )
    ~ > ( vec_len [i] . w path ) 0 {
        : i top - ( vec_len [i] . w path ) 1
        : i u ( __ln_at . w path top )
        : i e ( __ln_at . w next top )
        ? >= e ( __ln_at . w off + u 1 ) {
            ( vec_set [i] . w done u 1 )
            ( __ln_back w top )
        } {
            ( vec_set [i] . w next top + e 1 )
            : i v ( __ln_at . w to e )
            ? | == 0 ( __ln_at . w cc e ) != 0 ( __ln_at . w done v ) {} {
                ? == 0 ( __ln_at . w incoming v ) { ( __ln_step w v + e 1 ) } {
                    // The cycle is closed: `e`, and the path from v to u.
                    : ~ i least ( __ln_at . w cc e )
                    : ~ i from top
                    ~ != v ( __ln_at . w path from ) {
                        : i c ( __ln_at . w cc - ( __ln_at . w incoming ( __ln_at . w path from ) ) 1 )
                        ? < c least { = least c } {}
                        = from - from 1
                    }
                    ( vec_set [i] . w cc e - ( __ln_at . w cc e ) least )
                    // `from` is where v is; the path stays up to the first of
                    // its arcs that is empty now.
                    : ~ i keep + top 1
                    : ~ i k top
                    ~ > k from {
                        : i ie - ( __ln_at . w incoming ( __ln_at . w path k ) ) 1
                        : i left - ( __ln_at . w cc ie ) least
                        ( vec_set [i] . w cc ie left )
                        ? == 0 left { = keep k } {}
                        = k - k 1
                    }
                    ( __ln_back w keep )
                    = total + total least
                }
            }
        }
    }
    ^ total
}

// The search goes on to node `v`, by the arc `by` (+ 1, or -1).
@ __ln_step inout LnWork w i v i by → v {
    ( vec_set [i] . w incoming v by )
    ( vec_push [i] . w path v )
    ( vec_push [i] . w next ( __ln_at . w off v ) )
}

// The path keeps its first `n` nodes.
@ __ln_back inout LnWork w i n → v {
    ~ > ( vec_len [i] . w path ) n {
        ?? ( vec_pop [i] . w path ) { T v → { ( vec_set [i] . w incoming v 0 ) } F → {} }
        : ?i _n ( vec_pop [i] . w next )
    }
}
