// nurl-cov/gcov.nu — read the compiler's coverage graphs, in pure NURL.
//
// `nurlc --coverage=PREFIX` asks LLVM's GCOV pass to write two files:
//
//   PREFIX.gcno   the NOTES: one control-flow graph per function, and the
//                 source lines each basic block came from. Written once,
//                 at compile time.
//   PREFIX.gcda   the DATA: one counter per instrumented arc, written when
//                 the instrumented program exits. Re-running the program
//                 accumulates into the same file.
//
// Neither file holds a per-line count. The notes hold a spanning tree over
// each function's arcs, and only the arcs OUTSIDE that tree are counted —
// that is the whole point of the encoding, and it is why a coverage reader
// has real work to do. This module does that work:
//
//   1. parse both files (a tagged record stream, 32-bit words, LE),
//   2. hand each counted arc its counter,
//   3. solve the flow graph for every remaining arc and every block count,
//   4. hand back the per-block counts with the lines each block covers.
//
// Turning that into per-line numbers is `model.nu`'s job; rendering it the
// way `gcov` does is `gcovtext.nu`'s.
//
// Format: the version word names GCC's layout. This reader implements the
// ones LLVM's GCOV pass writes, GCC 4.8's "408*" through GCC 11's "B11*":
// clang up to 22 wrote "408*" unless asked otherwise, and LLVM 23 raises
// every version below 11.1 to "B11*". Three things moved between them.
// GCC 8 added `has_unexecuted_blocks` to the notes header, an `artificial`
// word and the start column, end line and end column to a FUNCTION record,
// and made BLOCKS one word, the count, instead of a word per block. GCC 9
// added the compile directory to the header, and the data file's run
// count moved from the program summary to the object summary. GCC 12
// counts record lengths in bytes, not words: from "C00*" on, as for any
// other version, the file is rejected rather than guessed at.
//
// Memory model: `gcov_read` returns a GcovObj handle — every copy is the
// same object and the last owner releases it (`gcov_free` is an optional
// early release). Every table inside it is flat — parallel `( Vec i )`
// columns indexed by function/block/arc number — so nothing owns anything
// twice.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/hashmap.nu`

// Record tags, as they appear in both files.
: i GCOV_TAG_FUNCTION 0x01000000
: i GCOV_TAG_BLOCKS 0x01410000
: i GCOV_TAG_ARCS 0x01430000
: i GCOV_TAG_LINES 0x01450000
: i GCOV_TAG_COUNTER 0x01a10000
: i GCOV_TAG_PROGRAM 0xa3000000
: i GCOV_TAG_OBJECT 0xa1000000  // GCC 9's object summary

// Arc flags.
: i GCOV_ARC_ON_TREE 1
: i GCOV_ARC_FAKE 2

// Function table stride. One row per function.
: i GFN_W 13
: i GFN_IDENT 0
: i GFN_LCS 11  // line-number checksum, as the notes recorded it
: i GFN_CCS 12  // control-flow checksum
: i GFN_SRC 1  // index into `files`
: i GFN_LINE 2
: i GFN_NBLOCK 3
: i GFN_BLK_OFF 4  // first row in `blk_count`
: i GFN_ARC_OFF 5  // first row in `arcs` (already multiplied by GARC_W)
: i GFN_ARC_N 6
: i GFN_BL_OFF 7  // first row in `blines` (already multiplied by GBL_W)
: i GFN_BL_N 8
: i GFN_CTR_OFF 9  // first slot in `counters`
: i GFN_CTR_N 10

// Arc table stride.
: i GARC_W 5
: i GARC_SRC 0
: i GARC_DST 1
: i GARC_FLAGS 2
: i GARC_COUNT 3
: i GARC_VALID 4

// Block-line table stride: which source line a block covers.
: i GBL_W 3
: i GBL_BLOCK 0
: i GBL_SRC 1
: i GBL_LINE 2

// A line number no source file reaches. The per-line tables are indexed BY
// line number, so an untrusted number decides how much memory this reader
// asks for: one flipped byte in a notes file named line 1970155382, and a
// dense table that long is tens of gigabytes and a hang. The largest file
// in this project is 33795 lines. Sixteen million is a ceiling no real
// source reaches and every corrupt one blows straight through.
: i GCOV_MAX_LINE 16777216

: GcovObjImpl {
    String notes  // path of the .gcno that was read
    String data  // path of the .gcda, or empty when none was found
    i stamp
    i ver  // the layout, as GCC numbers it: 48 for "408*", 111 for "B11*"
    i runs  // how many times the instrumented program has exited
    b has_data  // false → the program never ran; every counter is 0
    ( Vec String ) files  // source files this object mentions
    ( HashMap String i ) file_at  // each one's index
    // The functions of each file: those that begin in it, or have a block with
    // a line of it, in ascending order. Without them every file is a walk over
    // all functions.
    ( Vec i ) src_first  // per file, and one more: where its functions begin in src_fns
    ( Vec i ) src_fns
    ( Vec i ) fns  // stride GFN_W
    ( Vec String ) fn_names
    ( Vec i ) blk_count  // solved execution count, per block, per function
    ( Vec i ) arcs  // stride GARC_W
    ( Vec i ) blines  // stride GBL_W
    ( Vec i ) counters  // raw arc counters from the .gcda
    // Edge index: for every block, the arcs entering and leaving it, in
    // the order the notes stored them. Without it, finding a block's
    // arcs means scanning its function's whole arc table, and a large
    // module turns into an O(n^2) walk.
    ( Vec i ) pred_head  // per block slot: first arc slot + 1
    ( Vec i ) pred_next  // per arc slot: next arc slot + 1
    ( Vec i ) pred_tail
    ( Vec i ) succ_head
    ( Vec i ) succ_next
    ( Vec i ) succ_tail
}

// A GcovObj is a handle on its state in an Arc (stdlib/std/arc.nu):
// every copy is the same state, and the last owner releases it.
: GcovObj { ( Arc GcovObjImpl ) a }

@ GcovObj_share GcovObj h → GcovObj { ^ @ GcovObj { ( arc_clone [GcovObjImpl] . h a ) } }

@ GcovObj_drop sink GcovObj h → v {}

: | GcovErr {
    GcovNoNotes  // the .gcno could not be read
    GcovBadMagic  // not a coverage file at all
    GcovBadVersion  // a GCOV layout this reader does not implement
    GcovTruncated  // a record runs past the end of the file
    GcovStampMismatch  // .gcda belongs to a different build than the .gcno
    GcovChecksumMismatch  // a function's own checksums disagree across the pair
    GcovBadLine  // a line number no source file could have
    GcovBadBlock  // a record names a block the function does not have
}

@ gcov_err_name GcovErr e → s {
    ^ ?? e {
        GcovNoNotes → `notes file could not be read`
        GcovBadMagic → `not a GCOV file (bad magic)`
        GcovBadVersion → `unsupported GCOV version (this reader implements GCC 4.8 to 11, "408*" to "B11*")`
        GcovTruncated → `truncated record`
        GcovStampMismatch → `.gcda was produced by a different build than the .gcno`
        GcovChecksumMismatch → `a function's checksums differ between the .gcno and the .gcda`
        GcovBadLine → `a line number larger than any source file has`
        GcovBadBlock → `a record names a block the function does not have`
    }
}

// ── Word-level reading ───────────────────────────────────────────
//
// Both files are streams of 32-bit little-endian words. A string is a
// word-count followed by that many words of NUL-padded bytes.

@ __g_u32 ( Slice u ) p i off → i { ^ ( slice_u32_le p off ) }

// Counters are 64-bit, stored low word first.
@ __g_u64 ( Slice u ) p i off → i { ^ ( slice_u64_le p off ) }

// A GCOV string: `words` words of payload, NUL-padded to the word
// boundary. The stored length is the padded one, so the real end is the
// first NUL.
//
// `limit` is where the record ends, and it is not optional. The word count
// comes straight out of the file: a flipped byte turned one into 738
// million here, and a reader that trusts it walks that far off the end of
// the buffer. A span that does not fit is not a short string, it is a
// broken record, and the caller is told by getting nothing back.
@ __g_str ( Slice u ) p i off i words i limit → String {
    ? | < words 0 > + off * words 4 limit { ^ ( string_new ) } {}
    : i cap * words 4
    : ~ i n 0
    ~ < n cap {
        ? == 0 # i ( slice_at [u] p + off n ) { = n cap } { = n + n 1 }
    }
    : String out ( string_new )
    ( string_push_window out p off n )
    ^ out
}

// ── The file table ───────────────────────────────────────────────

@ __g_file_idx inout GcovObjImpl o String path → i {
    ?? ( map_get [String i] . o file_at path \ String x → i { ^ ( hash_string ( string_data x ) ) } \ String a String b → b { ^ ( string_eq a b ) } ) {
        T at → { ^ at }
        F _ → {}
    }
    : i n ( vec_len [String] . o files )
    : ?i _new ( map_set [String i] . o file_at ( string_clone path ) n \ String x → i { ^ ( hash_string ( string_data x ) ) } \ String a String b → b { ^ ( string_eq a b ) } )
    ( vec_push [String] . o files ( string_clone path ) )
    ^ n
}

// ── Notes (.gcno) ────────────────────────────────────────────────

@ __g_read_notes inout GcovObjImpl o ( Vec u ) buf → !v GcovErr {
    : i len ( vec_len [u] buf )
    ? < len 12 { ^ @ !v GcovErr { F GcovTruncated } } {}
    : ( Slice u ) p ( slice_from_vec [u] buf )
    // "oncg" on disk: the magic is stored so that a little-endian reader
    // sees the characters in reverse. A big-endian producer would spell it
    // "gcno"; nurlc never emits that, so it is rejected rather than swapped.
    ? ! & & == 111 # i ( slice_at [u] p 0 ) == 110 # i ( slice_at [u] p 1 )
    & == 99 # i ( slice_at [u] p 2 ) == 103 # i ( slice_at [u] p 3 )
    { ^ @ !v GcovErr { F GcovBadMagic } } {}
    = . o ver ( __g_version p 4 )
    ? == . o ver 0 { ^ @ !v GcovErr { F GcovBadVersion } } {}
    = . o stamp ( __g_u32 p 8 )

    : ~ i off 12
    // GCC 9: the directory the unit was compiled in, a string; GCC 8: the
    // `has_unexecuted_blocks` word. Neither says anything a report uses.
    ? >= . o ver 90 {
        ? > + off 4 len { ^ @ !v GcovErr { F GcovTruncated } } {}
        : i cwdw ( __g_u32 p off )
        ? | < cwdw 0 > + + off 4 * cwdw 4 len { ^ @ !v GcovErr { F GcovTruncated } } {}
        = off + off + 4 * cwdw 4
    } {}
    ? >= . o ver 80 {
        ? > + off 4 len { ^ @ !v GcovErr { F GcovTruncated } } {}
        = off + off 4
    } {}
    : ~ i cur -1  // index of the function whose records we are inside
    : ~ i cursrc -1  // file index the current LINES record is naming
    ~ <= + off 8 len {
        : i tag ( __g_u32 p off )
        : i words ( __g_u32 p + off 4 )
        : i body + off 8
        : i end + body * words 4
        ? > end len { ^ @ !v GcovErr { F GcovTruncated } } {}
        ? == tag GCOV_TAG_FUNCTION {
            ( __g_close_fn o cur )
            = cur ( __g_notes_function o p body end )
        } {
            ? == tag GCOV_TAG_BLOCKS {
                ? >= cur 0 {
                    ? ! ( __g_notes_blocks o cur p body words len ) {
                        ^ @ !v GcovErr { F GcovBadBlock }
                    } {}
                } {}
            } {
                ? == tag GCOV_TAG_ARCS {
                    ? >= cur 0 {
                        ? ! ( __g_notes_arcs o cur p body end ) {
                            ^ @ !v GcovErr { F GcovBadBlock }
                        } {}
                    } {}
                } {
                    ? == tag GCOV_TAG_LINES {
                        ? >= cur 0 {
                            = cursrc ( __g_notes_lines o cur p body end )
                            ? == cursrc -2 { ^ @ !v GcovErr { F GcovBadLine } } {}
                            ? == cursrc -3 { ^ @ !v GcovErr { F GcovBadBlock } } {}
                        } {}
                    } {}
                }
            }
        }
        = off end
    }
    ( __g_close_fn o cur )
    ^ @ !v GcovErr { T 0 }
}

// Close a function's arc range with the arc gcov adds itself: one from
// the exit block back to the entry, on the spanning tree. It closes the
// graph so that flow is conserved even for a function that only ever
// falls out of the bottom — without it, the propagation below has no
// equation to solve for the last arc.
//
// It is allocated HERE, while the function's arcs are still the last
// thing in the shared table, because every function's arcs live in one
// flat array: appending later would land it after some other function's.
@ __g_close_fn inout GcovObjImpl o i fi → v {
    ? < fi 0 { ^ v } {}
    ? < ( __g_fn o fi GFN_NBLOCK ) 2 { ^ v } {}
    ( vec_push [i] . o arcs 1 )  // from the exit block
    ( vec_push [i] . o arcs 0 )  // to the entry block
    ( vec_push [i] . o arcs GCOV_ARC_ON_TREE )
    ( vec_push [i] . o arcs 0 )
    ( vec_push [i] . o arcs 0 )
    ( vec_set [i] . o fns + * fi GFN_W GFN_ARC_N + 1 ( __g_fn o fi GFN_ARC_N ) )
}

// The layout a file announces, as GCC numbers it — "408*" is 48, "B11*" is
// 111 — or 0 for one this reader does not implement. Only GCC 4.8 to 11 are
// accepted: guessing at another produces numbers that look plausible and
// are wrong. The word is stored reversed, as the magic is: '*' first.
@ __g_version ( Slice u ) p i off → i {
    ? != 42 # i ( slice_at [u] p off ) { ^ 0 } {}
    : i c1 - # i ( slice_at [u] p + off 1 ) 48
    : i c2 - # i ( slice_at [u] p + off 2 ) 48
    : i c3 # i ( slice_at [u] p + off 3 )
    ? | | < c1 0 > c1 9 | < c2 0 > c2 9 { ^ 0 } {}
    // A letter in front counts hundreds, as LLVM reads it: "A93*" is 93
    // (GCC 9.3), "B11*" 111 (GCC 11.1); "408*" is 48 (GCC 4.8).
    : i v ? & >= c3 65 <= c3 90 + + * - c3 65 100 * c2 10 c1 ? & >= c3 48 <= c3 57 + * - c3 48 10 c1 0
    ^ ? & >= v 48 < v 120 v 0
}

// A FUNCTION record opens a new function: identity, checksums, name,
// source file and the line it starts on.
@ __g_notes_function inout GcovObjImpl o ( Slice u ) p i body i end → i {
    ? > + body 12 end { ^ -1 } {}
    : i ident ( __g_u32 p body )
    : i lcs ( __g_u32 p + body 4 )
    : i ccs ( __g_u32 p + body 8 )
    : ~ i q + body 12
    ? > + q 4 end { ^ -1 } {}
    : i namew ( __g_u32 p q )
    : String name ( __g_str p + q 4 namew end )
    = q + q + 4 * namew 4
    // GCC 8: whether the function is artificial, before its file name.
    ? >= . o ver 80 { = q + q 4 } {}
    ? > + q 4 end { ^ -1 } {}
    : i filew ( __g_u32 p q )
    : String file ( __g_str p + q 4 filew end )
    = q + q + 4 * filew 4
    ? > q end { ^ -1 } {}
    : i line ? <= + q 4 end ( __g_u32 p q ) 0
    : i src ( __g_file_idx o file )

    : i idx / ( vec_len [i] . o fns ) GFN_W
    ( vec_push [String] . o fn_names name )
    ( vec_push [i] . o fns ident )
    ( vec_push [i] . o fns src )
    ( vec_push [i] . o fns line )
    ( vec_push [i] . o fns 0 )  // NBLOCK
    ( vec_push [i] . o fns ( vec_len [i] . o blk_count ) )  // BLK_OFF
    ( vec_push [i] . o fns ( vec_len [i] . o arcs ) )  // ARC_OFF
    ( vec_push [i] . o fns 0 )  // ARC_N
    ( vec_push [i] . o fns ( vec_len [i] . o blines ) )  // BL_OFF
    ( vec_push [i] . o fns 0 )  // BL_N
    ( vec_push [i] . o fns 0 )  // CTR_OFF
    ( vec_push [i] . o fns 0 )  // CTR_N
    ( vec_push [i] . o fns lcs )
    ( vec_push [i] . o fns ccs )
    ^ idx
}

// A BLOCKS record is one word of flags per basic block, the count of words
// being the number of blocks — or, from GCC 8 on, one word that is the
// count. Block 0 is the entry, block 1 the exit.
//
// A count read out of the file sizes a table, so it is bounded by the
// file: every block but the entry and the exit has a LINES record, at
// least five words long, after this one. A count past that is a broken
// record, not a function to allocate for.
@ __g_notes_blocks inout GcovObjImpl o i fi ( Slice u ) p i body i words i len → b {
    : ~ i n words
    ? >= . o ver 80 {
        ? < words 1 { ^ F } {}
        = n ( __g_u32 p body )
        ? | < n 0 > n + 2 / len 20 { ^ F } {}
    } {}
    ( vec_set [i] . o fns + * fi GFN_W GFN_NBLOCK n )
    : ~ i k 0
    ~ < k n { ( vec_push [i] . o blk_count 0 ) = k + k 1 }
    ^ T
}

// An ARCS record is a source block followed by (destination, flags) pairs.
//
// A block number out of range is not an arc to skip: the graph it
// describes is not this function's, and an arc pointing outside the block
// table makes the walk that solves the flow unable to mark where it has
// been. It loops. So the file is refused, which is what gcov does too.
@ __g_notes_arcs inout GcovObjImpl o i fi ( Slice u ) p i body i end → b {
    ? > + body 4 end { ^ T } {}
    : i nb ( __g_fn o fi GFN_NBLOCK )
    : i from ( __g_u32 p body )
    ? >= from nb { ^ F } {}
    : ~ i q + body 4
    ~ <= + q 8 end {
        : i dst ( __g_u32 p q )
        : i flags ( __g_u32 p + q 4 )
        ? >= dst nb { ^ F } {}
        ( vec_push [i] . o arcs from )
        ( vec_push [i] . o arcs dst )
        ( vec_push [i] . o arcs flags )
        ( vec_push [i] . o arcs 0 )  // COUNT
        ( vec_push [i] . o arcs 0 )  // VALID
        ( vec_set [i] . o fns + * fi GFN_W GFN_ARC_N
        + 1 ( __g_fn o fi GFN_ARC_N ) )
        = q + q 8
    }
    ^ T
}

// A LINES record is a block number followed by line numbers, with a
// zero word introducing a new source-file name and a zero-length name
// ending the record. A block can span more than one file: a call that was
// inlined, or — in NURL — a closure body whose declaration site lives in
// the enclosing function's file.
// Returns the file index the record ended on, or -2 for a line number no
// source file could have and -3 for a block the function does not have.
// Neither is a record to skip: nothing else in such a file can be trusted
// either.
@ __g_notes_lines inout GcovObjImpl o i fi ( Slice u ) p i body i end → i {
    ? > + body 4 end { ^ -1 } {}
    : i blk ( __g_u32 p body )
    ? >= blk ( __g_fn o fi GFN_NBLOCK ) { ^ -3 } {}
    : ~ i src ( __g_fn o fi GFN_SRC )
    : ~ i q + body 4
    ~ <= + q 4 end {
        : i w ( __g_u32 p q )
        ? > w GCOV_MAX_LINE { ^ -2 } {}
        ? != w 0 {
            ( vec_push [i] . o blines blk )
            ( vec_push [i] . o blines src )
            ( vec_push [i] . o blines w )
            ( vec_set [i] . o fns + * fi GFN_W GFN_BL_N
            + 1 ( __g_fn o fi GFN_BL_N ) )
            = q + q 4
        } {
            = q + q 4
            ? > + q 4 end { = q end } {
                : i namew ( __g_u32 p q )
                ? | <= namew 0 > + q + 4 * namew 4 end { = q end } {
                    : String f ( __g_str p + q 4 namew end )
                    = src ( __g_file_idx o f )
                    = q + q + 4 * namew 4
                }
            }
        }
    }
    ^ src
}

// ── Data (.gcda) ─────────────────────────────────────────────────

@ __g_read_data inout GcovObjImpl o ( Vec u ) buf → !v GcovErr {
    : i len ( vec_len [u] buf )
    ? < len 12 { ^ @ !v GcovErr { F GcovTruncated } } {}
    : ( Slice u ) p ( slice_from_vec [u] buf )
    // "adcg" — the .gcda spelling of the same reversed magic.
    ? ! & & == 97 # i ( slice_at [u] p 0 ) == 100 # i ( slice_at [u] p 1 )
    & == 99 # i ( slice_at [u] p 2 ) == 103 # i ( slice_at [u] p 3 )
    { ^ @ !v GcovErr { F GcovBadMagic } } {}
    : i dver ( __g_version p 4 )
    ? == dver 0 { ^ @ !v GcovErr { F GcovBadVersion } } {}
    // A data file in another layout than its notes was written by another
    // build, and its records would be read in the wrong shape.
    ? != dver . o ver { ^ @ !v GcovErr { F GcovStampMismatch } } {}
    // The stamp ties data to notes. A stale .gcda read against fresh notes
    // silently mis-attributes every counter, so it is an error, not a warning.
    ? != ( __g_u32 p 8 ) . o stamp { ^ @ !v GcovErr { F GcovStampMismatch } } {}

    : ( HashMap i i ) fns ( __g_fns_by_ident o )
    : ~ i off 12
    : ~ i cur -1
    ~ <= + off 8 len {
        : i tag ( __g_u32 p off )
        : i words ( __g_u32 p + off 4 )
        : i body + off 8
        : i end + body * words 4
        ? > end len { ^ @ !v GcovErr { F GcovTruncated } } {}
        ? & == tag 0 == words 0 { = off len } {
            ? == tag GCOV_TAG_FUNCTION {
                = cur ? >= words 1 ?? ( map_get [i i] fns ( __g_u32 p body ) \ i x → i { ^ ( hash_int x ) } \ i a i b → b { ^ == a b } ) { T fi → fi F _ → -1 } -1
                // The file stamp says the pair came from one build. These
                // say this FUNCTION did: a notes file that was corrupted
                // after the fact keeps the stamp and loses these, and
                // every counter after it would land on the wrong arcs.
                ? & >= cur 0 >= words 3 {
                    ? | != ( __g_u32 p + body 4 ) ( __g_fn o cur GFN_LCS )
                    != ( __g_u32 p + body 8 ) ( __g_fn o cur GFN_CCS ) {
                        ^ @ !v GcovErr { F GcovChecksumMismatch }
                    } {}
                } {}
            } {
                ? == tag GCOV_TAG_COUNTER {
                    ? >= cur 0 { ( __g_data_counters o cur p body / words 2 ) } {}
                } {
                    // The program summary carries the run count: how many
                    // times the instrumented binary has exited into this
                    // file. Re-running accumulates, and the report says so.
                    // From GCC 9 on it is the object summary's first word.
                    ? & == tag GCOV_TAG_PROGRAM >= words 3 {
                        = . o runs ( __g_u32 p + body 8 )
                    } {
                        ? & == tag GCOV_TAG_OBJECT >= words 1 {
                            = . o runs ( __g_u32 p body )
                        } {}
                    }
                }
            }
            = off end
        }
    }
    = . o has_data T
    ^ @ !v GcovErr { T 0 }
}

@ __g_data_counters inout GcovObjImpl o i fi ( Slice u ) p i body i n → v {
    : i have ( __g_fn o fi GFN_CTR_N )
    ? == have 0 {
        ( vec_set [i] . o fns + * fi GFN_W GFN_CTR_OFF ( vec_len [i] . o counters ) )
        ( vec_set [i] . o fns + * fi GFN_W GFN_CTR_N n )
        : ~ i k 0
        ~ < k n {
            ( vec_push [i] . o counters ( __g_u64 p + body * k 8 ) )
            = k + k 1
        }
        ^ v
    } {}
    // A second COUNTER record for the same function accumulates: that is
    // how a program that ran twice reports twice the traffic.
    : i base ( __g_fn o fi GFN_CTR_OFF )
    : ~ i k 0
    ~ & < k n < k have {
        ( vec_set [i] . o counters + base k
        + ( __g_ctr o + base k ) ( __g_u64 p + body * k 8 ) )
        = k + k 1
    }
}

// ── Small accessors ──────────────────────────────────────────────

@ __g_fn GcovObjImpl o i fi i field → i {
    ^ ?? ( vec_get [i] . o fns + * fi GFN_W field ) { T x → x F _ → 0 }
}

@ __g_ctr GcovObjImpl o i idx → i {
    ^ ?? ( vec_get [i] . o counters idx ) { T x → x F _ → 0 }
}

@ __g_arc GcovObjImpl o i ai i field → i {
    ^ ?? ( vec_get [i] . o arcs + ai field ) { T x → x F _ → 0 }
}

// Each function by its ident: the first that has it, should notes that are
// damaged name one twice.
@ __g_fns_by_ident GcovObjImpl o → ( HashMap i i ) {
    : ( HashMap i i ) out ( map_new [i i] )
    : ~ i i ( __gcov_fn_count o )
    ~ > i 0 {
        = i - i 1
        : ?i _had ( map_set [i i] out ( __g_fn o i GFN_IDENT ) i \ i x → i { ^ ( hash_int x ) } \ i a i b → b { ^ == a b } )
    }
    ^ out
}

@ gcov_fn_count GcovObj o__h → i { ^ ( __gcov_fn_count ( arc_get [GcovObjImpl] . o__h a ) ) }

@ __gcov_fn_count GcovObjImpl o → i {
    ^ / ( vec_len [i] . o fns ) GFN_W
}

@ gcov_fn_name GcovObj o__h i fi → s {
    : GcovObjImpl o ( arc_get [GcovObjImpl] . o__h a )
    ^ ?? ( vec_get [String] . o fn_names fi ) { T x → ( string_data x ) F _ → `` }
}

@ gcov_fn_src GcovObj o__h i fi → i {
    : GcovObjImpl o ( arc_get [GcovObjImpl] . o__h a )
    ^ ( __g_fn o fi GFN_SRC )
}

@ gcov_fn_line GcovObj o__h i fi → i {
    : GcovObjImpl o ( arc_get [GcovObjImpl] . o__h a )
    ^ ( __g_fn o fi GFN_LINE )
}

@ gcov_fn_nblocks GcovObj o__h i fi → i {
    : GcovObjImpl o ( arc_get [GcovObjImpl] . o__h a )
    ^ ( __g_fn o fi GFN_NBLOCK )
}

// Where this function's blocks start in the object-wide block table. An
// index over all blocks needs one flat numbering, and this is it.
@ gcov_fn_blk_off GcovObj o__h i fi → i {
    : GcovObjImpl o ( arc_get [GcovObjImpl] . o__h a )
    ^ ( __g_fn o fi GFN_BLK_OFF )
}

@ gcov_total_blocks GcovObj o__h → i { ^ ( __gcov_total_blocks ( arc_get [GcovObjImpl] . o__h a ) ) }

@ __gcov_total_blocks GcovObjImpl o → i {
    ^ ( vec_len [i] . o blk_count )
}

@ gcov_total_arcs GcovObj o__h → i { ^ ( __gcov_total_arcs ( arc_get [GcovObjImpl] . o__h a ) ) }

@ __gcov_total_arcs GcovObjImpl o → i {
    ^ / ( vec_len [i] . o arcs ) GARC_W
}

@ gcov_block_count GcovObj o__h i fi i blk → i { ^ ( __gcov_block_count ( arc_get [GcovObjImpl] . o__h a ) fi blk ) }

@ __gcov_block_count GcovObjImpl o i fi i blk → i {
    ^ ?? ( vec_get [i] . o blk_count + ( __g_fn o fi GFN_BLK_OFF ) blk ) {
        T x → x
        F _ → 0
    }
}

// How many functions name file `src`, and the k-th of them, in ascending order.
@ gcov_src_fn_count GcovObj o__h i src → i {
    : GcovObjImpl o ( arc_get [GcovObjImpl] . o__h a )
    ? | < src 0 >= src ( vec_len [String] . o files ) { ^ 0 } {}
    ^ - ( vec_at [i] . o src_first + src 1 ) ( vec_at [i] . o src_first src )
}

@ gcov_src_fn_at GcovObj o__h i src i k → i {
    : GcovObjImpl o ( arc_get [GcovObjImpl] . o__h a )
    ^ ( vec_at [i] . o src_fns + ( vec_at [i] . o src_first src ) k )
}

@ gcov_file_count GcovObj o__h → i {
    : GcovObjImpl o ( arc_get [GcovObjImpl] . o__h a )
    ^ ( vec_len [String] . o files )
}

@ gcov_runs GcovObj o__h → i {
    : GcovObjImpl o ( arc_get [GcovObjImpl] . o__h a )
    ^ . o runs
}

// The layout the notes were written in, as GCC numbers it: 48 for "408*",
// 111 for "B11*" (__g_version).
@ gcov_version GcovObj o__h → i {
    : GcovObjImpl o ( arc_get [GcovObjImpl] . o__h a )
    ^ . o ver
}

@ gcov_notes_path GcovObj o__h → s {
    : GcovObjImpl o ( arc_get [GcovObjImpl] . o__h a )
    ^ ( string_data . o notes )
}

@ gcov_data_path GcovObj o__h → s {
    : GcovObjImpl o ( arc_get [GcovObjImpl] . o__h a )
    ^ ( string_data . o data )
}

@ gcov_file_path GcovObj o__h i idx → s {
    : GcovObjImpl o ( arc_get [GcovObjImpl] . o__h a )
    ^ ?? ( vec_get [String] . o files idx ) { T x → ( string_data x ) F _ → `` }
}

// The block-line rows of one function, as a half-open range over `blines`.
@ gcov_fn_bl_first GcovObj o__h i fi → i {
    : GcovObjImpl o ( arc_get [GcovObjImpl] . o__h a )
    ^ ( __g_fn o fi GFN_BL_OFF )
}

@ gcov_fn_bl_end GcovObj o__h i fi → i {
    : GcovObjImpl o ( arc_get [GcovObjImpl] . o__h a )
    ^ + ( __g_fn o fi GFN_BL_OFF ) * GBL_W ( __g_fn o fi GFN_BL_N )
}

@ gcov_bl_block GcovObj o__h i row → i {
    : GcovObjImpl o ( arc_get [GcovObjImpl] . o__h a )
    ^ ?? ( vec_get [i] . o blines + row GBL_BLOCK ) { T x → x F _ → 0 }
}

@ gcov_bl_src GcovObj o__h i row → i {
    : GcovObjImpl o ( arc_get [GcovObjImpl] . o__h a )
    ^ ?? ( vec_get [i] . o blines + row GBL_SRC ) { T x → x F _ → 0 }
}

@ gcov_bl_line GcovObj o__h i row → i {
    : GcovObjImpl o ( arc_get [GcovObjImpl] . o__h a )
    ^ ?? ( vec_get [i] . o blines + row GBL_LINE ) { T x → x F _ → 0 }
}

@ gcov_fn_arc_first GcovObj o__h i fi → i {
    : GcovObjImpl o ( arc_get [GcovObjImpl] . o__h a )
    ^ ( __g_fn o fi GFN_ARC_OFF )
}

@ gcov_fn_arc_end GcovObj o__h i fi → i { ^ ( __gcov_fn_arc_end ( arc_get [GcovObjImpl] . o__h a ) fi ) }

@ __gcov_fn_arc_end GcovObjImpl o i fi → i {
    ^ + ( __g_fn o fi GFN_ARC_OFF ) * GARC_W ( __g_fn o fi GFN_ARC_N )
}

@ gcov_arc_src GcovObj o__h i ai → i {
    : GcovObjImpl o ( arc_get [GcovObjImpl] . o__h a )
    ^ ( __g_arc o ai GARC_SRC )
}

@ gcov_arc_dst GcovObj o__h i ai → i {
    : GcovObjImpl o ( arc_get [GcovObjImpl] . o__h a )
    ^ ( __g_arc o ai GARC_DST )
}

@ gcov_arc_flags GcovObj o__h i ai → i {
    : GcovObjImpl o ( arc_get [GcovObjImpl] . o__h a )
    ^ ( __g_arc o ai GARC_FLAGS )
}

@ gcov_arc_count GcovObj o__h i ai → i {
    : GcovObjImpl o ( arc_get [GcovObjImpl] . o__h a )
    ^ ( __g_arc o ai GARC_COUNT )
}

// An arc the instrumenter treated as a real branch. Fake arcs (the ones
// LLVM adds for abnormal exits) are not branches a test can take.
@ gcov_arc_is_branch GcovObj o__h i ai → b {
    : GcovObjImpl o ( arc_get [GcovObjImpl] . o__h a )
    ^ == 0 & ( __g_arc o ai GARC_FLAGS ) GCOV_ARC_FAKE
}

// ── Solving the flow graph ───────────────────────────────────────
//
// Only the arcs OUTSIDE the instrumenter's spanning tree carry a counter.
// Everything else follows from conservation of flow — what enters a block
// leaves it — and recovering it is the reader's real work.
//
// This is gcov's own edge-propagation, kept deliberately faithful:
//
//   * a counted arc takes its counter, in storage order, and adds to the
//     count of the block it LEAVES,
//   * a synthetic arc is added from the exit block back to the entry,
//     closing the graph so that flow is conserved even for a function
//     that only ever falls out of the bottom,
//   * every block is then walked; each tree arc's count is the excess of
//     the sub-tree hanging off it,
//   * finally every tree arc but the synthetic one adds to the count of
//     the block it leaves.
//
// An equivalent-looking fixed point is not good enough here. On a
// function with abnormal control flow — anything that forks, or does not
// return the way it was entered — the two disagree, and the difference
// shows up as a percentage that is quietly a few points wrong.

@ __g_arc_field GcovObjImpl o i ai i field → i {
    ^ ?? ( vec_get [i] . o arcs + ai field ) { T x → x F _ → 0 }
}

@ __g_on_tree GcovObjImpl o i ai → b {
    ^ != 0 & ( __g_arc_field o ai GARC_FLAGS ) GCOV_ARC_ON_TREE
}

// ── The edge index ───────────────────────────────────────────────

@ __g_ix ( Vec i ) v i idx → i {
    ^ ?? ( vec_get [i] v idx ) { T x → x F _ → 0 }
}

@ __g_zeros i n → ( Vec i ) {
    : ( Vec i ) v ( vec_new [i] )
    : ~ i k 0
    ~ < k n { ( vec_push [i] v 0 ) = k + k 1 }
    ^ v
}

// Append to the TAIL, so a chain keeps storage order. gcov numbers a
// block's branches in the order the notes stored them, and a report that
// renumbered them would not merge with anyone else's.
@ __g_link ( Vec i ) head ( Vec i ) tail ( Vec i ) next i key i slot → v {
    ? == 0 ( __g_ix head key ) {
        ( vec_set [i] head key + slot 1 )
    } {
        ( vec_set [i] next - ( __g_ix tail key ) 1 + slot 1 )
    }
    ( vec_set [i] tail key + slot 1 )
}

@ __g_index_build inout GcovObjImpl o → v {
    : i nblk ( __gcov_total_blocks o )
    : i narc ( __gcov_total_arcs o )
    // These start empty from `__gcov_blank` so that an error path can still
    // free the object; each `=` below releases the old one once the new one
    // is made.
    = . o pred_head ( __g_zeros nblk )
    = . o pred_tail ( __g_zeros nblk )
    = . o pred_next ( __g_zeros narc )
    = . o succ_head ( __g_zeros nblk )
    = . o succ_tail ( __g_zeros nblk )
    = . o succ_next ( __g_zeros narc )
    : i nfn ( __gcov_fn_count o )
    : ~ i fi 0
    ~ < fi nfn {
        : i base ( __g_fn o fi GFN_BLK_OFF )
        : i a0 ( __g_fn o fi GFN_ARC_OFF )
        : i aend ( __gcov_fn_arc_end o fi )
        : ~ i ai a0
        ~ < ai aend {
            : i slot / ai GARC_W
            ( __g_link . o succ_head . o succ_tail . o succ_next
            + base ( __g_arc_field o ai GARC_SRC ) slot )
            ( __g_link . o pred_head . o pred_tail . o pred_next
            + base ( __g_arc_field o ai GARC_DST ) slot )
            = ai + ai GARC_W
        }
        = fi + fi 1
    }
}

// The first arc entering (`side` 0) or leaving (`side` 1) a block, as a
// chain cursor: non-zero is an arc slot plus one, zero is the end.
@ gcov_edge_first GcovObj o__h i fi i blk i side → i { ^ ( __gcov_edge_first ( arc_get [GcovObjImpl] . o__h a ) fi blk side ) }

@ __gcov_edge_first GcovObjImpl o i fi i blk i side → i {
    : i key + ( __g_fn o fi GFN_BLK_OFF ) blk
    ^ ? == side 0 ( __g_ix . o pred_head key ) ( __g_ix . o succ_head key )
}

@ gcov_edge_next GcovObj o__h i cursor i side → i { ^ ( __gcov_edge_next ( arc_get [GcovObjImpl] . o__h a ) cursor side ) }

@ __gcov_edge_next GcovObjImpl o i cursor i side → i {
    ^ ? == side 0 ( __g_ix . o pred_next - cursor 1 ) ( __g_ix . o succ_next - cursor 1 )
}

// The arc a cursor points at, as an index into the arc table.
@ gcov_edge_arc i cursor → i { ^ * - cursor 1 GARC_W }

// ── Propagation ──────────────────────────────────────────────────

// Stack frame layout for the walk below. An explicit stack, not
// recursion: a deeply nested function would otherwise decide how much
// stack a coverage report needs.
//
// The frame carries a CURSOR into the block's arc chain rather than a
// count of how many arcs it has consumed. Counting means re-walking the
// chain to find the next one, which is quadratic in a block's degree —
// invisible on ordinary code, and a hang on a graph where one block has
// thousands of arcs pointing at it.
: i GST_W 6
: i GST_BLK 0
: i GST_PRED 1  // arc index we arrived by, -1 at a root
: i GST_INDST 2  // did we arrive along that arc's direction?
: i GST_SIDE 3  // -1 not started, 0 walking the arcs in, 1 the arcs out
: i GST_CUR 4  // chain cursor, 0 when this side is exhausted
: i GST_EXCESS 5

@ __g_st ( Vec i ) st i sp i field → i {
    ^ ?? ( vec_get [i] st + * sp GST_W field ) { T x → x F _ → 0 }
}

@ __g_st_set ( Vec i ) st i sp i field i value → v {
    ( vec_set [i] st + * sp GST_W field value )
}

@ __g_st_push ( Vec i ) st i sp i blk i pred i indst → v {
    : i need * + sp 1 GST_W
    ~ < ( vec_len [i] st ) need { ( vec_push [i] st 0 ) }
    ( __g_st_set st sp GST_BLK blk )
    ( __g_st_set st sp GST_PRED pred )
    ( __g_st_set st sp GST_INDST indst )
    ( __g_st_set st sp GST_SIDE -1 )
    ( __g_st_set st sp GST_CUR 0 )
    ( __g_st_set st sp GST_EXCESS 0 )
}

// One walk out from `root` along the spanning tree. Each tree arc's count
// is the excess of everything hanging off it: what the counted arcs on
// that side could not account for.
@ __g_propagate GcovObjImpl o i fi i root ( Vec i ) visited ( Vec i ) st → v {
    : ~ i sp 0
    ( __g_st_push st sp root -1 0 )
    ~ >= sp 0 {
        : i blk ( __g_st st sp GST_BLK )
        : i side ( __g_st st sp GST_SIDE )
        ? < side 0 {
            // Arcs that do not in fact form a tree — bad input, or an arc
            // set the instrumenter never promised — must not spin forever.
            ? != 0 ( __g_ix visited blk ) {
                = sp - sp 1
            } {
                ( vec_set [i] visited blk 1 )
                ( __g_st_set st sp GST_SIDE 0 )
                ( __g_st_set st sp GST_CUR ( __gcov_edge_first o fi blk 0 ) )
            }
        } {
            : i cur ( __g_st st sp GST_CUR )
            ? > cur 0 {
                : i e ( gcov_edge_arc cur )
                ( __g_st_set st sp GST_CUR ( __gcov_edge_next o cur side ) )
                ? != e ( __g_st st sp GST_PRED ) {
                    ? ( __g_on_tree o e ) {
                        : i next_blk ? == side 0
                        ( __g_arc_field o e GARC_SRC ) ( __g_arc_field o e GARC_DST )
                        = sp + sp 1
                        ( __g_st_push st sp next_blk e side )
                    } {
                        : i c ( __g_arc_field o e GARC_COUNT )
                        ( __g_st_set st sp GST_EXCESS
                        ? == side 0
                        + ( __g_st st sp GST_EXCESS ) c
                        - ( __g_st st sp GST_EXCESS ) c )
                    }
                } {}
            } {
                ? == side 0 {
                    ( __g_st_set st sp GST_SIDE 1 )
                    ( __g_st_set st sp GST_CUR ( __gcov_edge_first o fi blk 1 ) )
                } {
                    : i raw ( __g_st st sp GST_EXCESS )
                    : i excess ? < raw 0 - 0 raw raw
                    : i pred ( __g_st st sp GST_PRED )
                    ? >= pred 0 { ( vec_set [i] . o arcs + pred GARC_COUNT excess ) } {}
                    : i indst ( __g_st st sp GST_INDST )
                    = sp - sp 1
                    ? >= sp 0 {
                        ( __g_st_set st sp GST_EXCESS
                        + ( __g_st st sp GST_EXCESS ) ? != 0 indst - 0 excess excess )
                    } {}
                }
            }
        }
    }
}

@ __g_solve_fn GcovObjImpl o i fi ( Vec i ) st → v {
    : i nb ( __g_fn o fi GFN_NBLOCK )
    ? < nb 2 { ^ v } {}
    : i a0 ( __g_fn o fi GFN_ARC_OFF )
    : i aend ( __gcov_fn_arc_end o fi )
    : i b0 ( __g_fn o fi GFN_BLK_OFF )
    : i c0 ( __g_fn o fi GFN_CTR_OFF )
    : i cn ( __g_fn o fi GFN_CTR_N )

    // The counted arcs take their counters in storage order, and each
    // adds to the count of the block it leaves.
    : ~ i ci 0
    : ~ i ai a0
    ~ < ai aend {
        ? ! ( __g_on_tree o ai ) {
            : i c ? < ci cn ( __g_ctr o + c0 ci ) 0
            ( vec_set [i] . o arcs + ai GARC_COUNT c )
            ( vec_set [i] . o arcs + ai GARC_VALID 1 )
            : i src ( __g_arc_field o ai GARC_SRC )
            ( vec_set [i] . o blk_count + b0 src + ( __gcov_block_count o fi src ) c )
            = ci + ci 1
        } {}
        = ai + ai GARC_W
    }

    : ( Vec i ) visited ( __g_zeros nb )
    : ~ i b 0
    ~ < b nb { ( __g_propagate o fi b visited st ) = b + b 1 }

    // Every tree arc now adds to the block it leaves — except the last,
    // which is the synthetic exit-to-entry arc. The instrumenter never
    // emitted that one, and counting it would credit the exit block with
    // traffic the program never made.
    : ~ i ntree 0
    = ai a0
    ~ < ai aend {
        ? ( __g_on_tree o ai ) { = ntree + ntree 1 } {}
        = ai + ai GARC_W
    }
    : ~ i seen 0
    = ai a0
    ~ < ai aend {
        ? ( __g_on_tree o ai ) {
            ? < seen - ntree 1 {
                : i src ( __g_arc_field o ai GARC_SRC )
                ( vec_set [i] . o blk_count + b0 src
                + ( __gcov_block_count o fi src ) ( __g_arc_field o ai GARC_COUNT ) )
            } {}
            = seen + seen 1
        } {}
        = ai + ai GARC_W
    }
}

// Without data there is nothing to solve: every counter is zero, every
// block is zero, and the report says so.
@ __gcov_solve inout GcovObjImpl o → v {
    ? ! . o has_data { ^ v } {}
    : ( Vec i ) st ( vec_new [i] )
    : i n ( __gcov_fn_count o )
    : ~ i i 0
    ~ < i n { ( __g_solve_fn o i st ) = i + i 1 }
}

// ── Entry points ─────────────────────────────────────────────────

@ __gcov_blank → GcovObjImpl {
    ^ @ GcovObjImpl {
        ( string_new )
        ( string_new )
        0
        0
        0
        F
        ( vec_new [String] )
        ( map_new [String i] )
        ( vec_new [i] )
        ( vec_new [i] )
        ( vec_new [i] )
        ( vec_new [String] )
        ( vec_new [i] )
        ( vec_new [i] )
        ( vec_new [i] )
        ( vec_new [i] )
        ( vec_new [i] )
        ( vec_new [i] )
        ( vec_new [i] )
        ( vec_new [i] )
        ( vec_new [i] )
        ( vec_new [i] )
    }
}

// Let go of `o` now rather than at the end of its owner's scope.
@ gcov_free sink GcovObj o → v {}

// Read one coverage object: the notes, and the data if it is there.
//
// A missing .gcda is NOT an error — it is the answer "this program was
// built but never run", and a coverage report has to be able to say that.
// Every counter then reads zero, which is exactly what it means.
// src_first and src_fns: each function goes to every file it names, once.
@ __g_src_index_build inout GcovObjImpl o → v {
    : i nf ( vec_len [String] . o files )
    : i nfn ( __gcov_fn_count o )
    : ( Vec i ) last ( vec_new [i] )  // per file: the last function that named it, + 1
    : ( Vec i ) size ( vec_new [i] )
    : ( Vec i ) pairs ( vec_new [i] )  // file, function
    : ~ i k 0
    ~ < k nf { ( vec_push [i] last 0 ) ( vec_push [i] size 0 ) = k + k 1 }
    : ~ i fi 0
    ~ < fi nfn {
        : i first ( __g_fn o fi GFN_BL_OFF )
        : i end + first * GBL_W ( __g_fn o fi GFN_BL_N )
        // (the file it begins in goes first)
        : ~ i row - first GBL_W
        ~ < row end {
            : i src ? < row first ( __g_fn o fi GFN_SRC ) ( vec_at [i] . o blines + row GBL_SRC )
            ? & & >= src 0 < src nf != + fi 1 ( vec_at [i] last src ) {
                ( vec_put [i] last src + fi 1 )
                ( vec_put [i] size src + 1 ( vec_at [i] size src ) )
                ( vec_push [i] pairs src )
                ( vec_push [i] pairs fi )
            } {}
            = row + row GBL_W
        }
        = fi + fi 1
    }
    // By file, and within one in the order they came.
    : ~ i at 0
    = k 0
    ~ < k nf {
        ( vec_push [i] . o src_first at )
        = at + at ( vec_at [i] size k )
        ( vec_put [i] size k ( vec_at [i] . o src_first k ) )
        = k + k 1
    }
    ( vec_push [i] . o src_first at )
    = k 0
    ~ < k at { ( vec_push [i] . o src_fns 0 ) = k + k 1 }
    = k 0
    ~ < k ( vec_len [i] pairs ) {
        : i src ( vec_at [i] pairs k )
        : i to ( vec_at [i] size src )
        ( vec_put [i] . o src_fns to ( vec_at [i] pairs + k 1 ) )
        ( vec_put [i] size src + to 1 )
        = k + k 2
    }
}

@ gcov_read s notes_path s data_path → !GcovObj GcovErr {
    : ~ GcovObjImpl o ( __gcov_blank )
    ( string_push_str . o notes notes_path )
    : ~ i failed 0
    : ~ GcovErr err GcovNoNotes
    ?? ( read_file_bytes notes_path ) {
        T nb → {
            ?? ( __g_read_notes o nb ) {
                T _ → {}
                F e → { = failed 1 = err e }
            }
        }
        F _ → { = failed 1 = err GcovNoNotes }
    }
    ? != failed 0 { ^ @ !GcovObj GcovErr { F err } } {}

    ? ( file_exists data_path ) {
        ( string_push_str . o data data_path )
        ?? ( read_file_bytes data_path ) {
            T db → {
                ?? ( __g_read_data o db ) {
                    T _ → {}
                    F e → { = failed 1 = err e }
                }
            }
            F _ → {}
        }
    } {}
    ? != failed 0 { ^ @ !GcovObj GcovErr { F err } } {}

    ( __g_index_build o )
    ( __g_src_index_build o )
    ( __gcov_solve o )
    // Read and solved: from here on nothing changes it, so every copy
    // reads it without a lock.
    ^ @ !GcovObj GcovErr { T @ GcovObj { ( arc_new [GcovObjImpl] o ) } }
}

// ── Source text ──────────────────────────────────────────────────

// The lines of a source file, none when it cannot be read. A last line that
// ends in a newline has none behind it: gcov numbers the lines a person would
// count.
@ _gcov_source_lines s path → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    ?? ( read_file path ) {
        T text → {
            : ( Slice u ) all ( string_bytes text )
            : i n ( slice_len [u] all )
            : ~ i start 0
            : ~ i k 0
            ~ < k n {
                ? == 10 ( slice_byte all k ) {
                    ( vec_push [String] out ( string_from_slice all start - k start ) )
                    = start + k 1
                } {}
                = k + k 1
            }
            ? < start n { ( vec_push [String] out ( string_from_slice all start - n start ) ) } {}
        }
        F _ → {}
    }
    ^ out
}
