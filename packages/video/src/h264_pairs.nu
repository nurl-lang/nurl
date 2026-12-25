// packages/video/src/h264_pairs.nu — macroblocks in pairs (MBAFF: ITU-T H.264,
// 6.4.12.2 and 7.3.4).
//
// In such a frame two macroblocks, one above the other, come together, and
// each pair is either two halves as they lie or two fields, every second row
// each. A macroblock may so have neighbours of the other kind, whose rows,
// vectors and references count differently.
//
// Everything that reads and predicts a macroblock (h264_mb.nu,
// h264_motion.nu, h264_recon.nu) looks at the ones beside it in a grid. Here
// that grid is one of its own, three wide and two high, with the macroblock
// in the middle of the lower row:
//
//     corner  above  right
//     left    it     more of the left
//
// Before each macroblock its neighbours are written there as they look from
// it, and afterwards what it came to is taken back to the picture's own
// memory, where a macroblock is found by where it lies: a pair's top field
// where its upper half would be, the bottom field where its lower half
// would.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `h264_bits.nu`
$ `h264_slice.nu`
$ `h264_cabac.nu`
$ `h264_state.nu`
$ `h264_motion.nu`
$ `h264_deblock.nu`
$ `h264_mb.nu`
$ `h264_recon.nu`

: H4Grid { H4Mbs mbs ( Vec i32 ) motion }

@ _h4_grid → H4Grid { ^ @ H4Grid { ( _h4_mbs 3 2 1 ) ( vec_zeroed [i32] * 6 H4_MOTION ) } }

: i __Q_CORNER 0
: i __Q_ABOVE 1
: i __Q_RIGHT 2
: i __Q_LEFT 3
: i __Q_IT 4
: i __Q_MORE 5

// The picture's memory, the grid's, and the rows at hand.
: H4Around {
    H4Seen m  // the picture's
    ( Slice i32 ) motion  // …of the rows from `first` on
    i first
    i w
    H4Seen g  // the grid's
    ( Slice i32 ) moved
    b cabac
    b inter  // the slice has vectors
    b constrained
}

// Of the pair at hand: its column and the row of its upper half.
: H4Pair { i x i y }

inline @ __hq_kind H4Around a i row i x → i { ^ # i ( slice_at [i32] . . a m kind + * row . a w x ) }

inline @ __hq_is_field H4Around a i row i x → b { ^ != 0 & ( __hq_kind a row x ) H4_FIELD }

// Whether the pair whose upper half is macroblock (x, row) belongs to slice
// `slice`, and is decoded.
@ __hq_there H4Around a i slice i row i x → b {
    ? | | < row 0 < x 0 >= x . a w { ^ F } {}
    ^ == slice # i ( slice_at [i32] . . a m slice + * row . a w x )
}

// What a macroblock's row is called among the rows whose counts, directions
// and vector sizes are kept: the pairs above, then those at hand.
inline @ __hq_seat H4Around a H4Pair p i row i x → i { ^ + * + 2 - row . p y . a w x }

inline @ __hq_words H4Around a i row i x → i { ^ * H4_MOTION + * - row . a first . a w x }

// How a neighbour counts its rows, seen from the macroblock at hand.
: i __Q_ALIKE 0
: i __Q_HALVES 1  // it is a frame's, and the macroblock at hand a field's
: i __Q_TWICE 2  // it is a field's, and the macroblock at hand a frame's

inline @ __hq_turn b it b other → i { ^ ? == it other __Q_ALIKE ? it __Q_HALVES __Q_TWICE }

inline @ __hq_mv i32 mv i turn → i32 {
    ? == turn __Q_ALIKE { ^ mv } {}
    ^ ( _h4_mv ( _h4_mv_x mv ) ? == turn __Q_HALVES / ( _h4_mv_y mv ) 2 * 2 ( _h4_mv_y mv ) )
}

inline @ __hq_ref i32 word i turn → i32 {
    ? < word # i32 0 { ^ # i32 -1 } {}
    ? == turn __Q_ALIKE { ^ word } {}
    : i w # i word
    ^ # i32 | & w -32 ? == turn __Q_HALVES * 2 & w 31 >> & w 31 1
}

// ── Before a macroblock ─────────────────────────────────────────────

// Where its neighbours are: rows of macroblocks, -1 for one that is not
// there, and the rows of blocks in them.
: H4Where {
    i corner
    i corner_line  // the row of blocks its last sample is in
    i above
    i right
}

// Of the macroblock that is the upper half or the top field of pair `p`
// (`low` 0), or the other one; `field`: they are fields (table 6-4).
@ __hq_where H4Around a H4Pair p i slice i low b field → H4Where {
    : i up - . p y 2
    : b above ( __hq_there a slice up . p x )
    : b right ( __hq_there a slice up + . p x 1 )
    : b corner ( __hq_there a slice up - . p x 1 )
    ? & ! field == low 1 {
        // the upper half of its own pair, and what lies beside that
        ? ! ( __hq_there a slice . p y - . p x 1 ) { ^ @ H4Where { -1 3 . p y -1 } } {}
        ? ( __hq_is_field a . p y - . p x 1 ) { ^ @ H4Where { + . p y 1 1 . p y -1 } } {}
        ^ @ H4Where { . p y 3 . p y -1 }
    } {}
    // A top field goes on in the top field above it, everything else in the
    // last macroblock of that pair.
    : b tops & field == low 0
    ^ @ H4Where {
        ? ! corner -1 ? & tops ( __hq_is_field a up - . p x 1 ) up + up 1 3
        ? ! above -1 ? & tops ( __hq_is_field a up . p x ) up + up 1
        ? ! right -1 ? & tops ( __hq_is_field a up + . p x 1 ) up + up 1
    }
}

// Which macroblock of the pair to the left, and which row of its blocks, is
// beside row `r` of blocks: 4 times the one plus the other. `other`: that
// pair is of the other kind.
inline @ __hq_beside i low b field b other i r → i {
    ? ! other { ^ + * 4 low r } {}
    ? ! field { ^ + * 2 low >> r 1 } {}
    ^ + * 4 >> r 1 * 2 & r 1
}

// The same for what is left of a row and above it, the rows 1 to 3.
inline @ __hq_beside_above i low b field i r → i {
    ? ! field { ^ + 4 + * 2 low ? == r 3 1 0 } {}
    ^ ? == r 1 1 ? == r 2 3 5
}

// See what is beside the macroblock and what kind that is of: enough to know
// whether it is skipped. `k.near` and the kinds in the grid come of it.
@ __hq_look inout H4Work k H4Around a H4Pair p i low b field → H4Where {
    : H4Where u ( __hq_where a p . k slice low field )
    : b left ( __hq_there a . k slice . p y - . p x 1 )
    : b mixed & left != field ( __hq_is_field a . p y - . p x 1 )
    = . k near @ H4Beside { left left mixed T >= . u above 0 >= . u right 0 >= . u corner 0 }
    ? left {
        : i from ? & ! mixed == low 1 + . p y 1 . p y
        ( slice_put [i32] . . a g kind __Q_LEFT # i32 ( __hq_kind a from - . p x 1 ) )
    } {}
    ? >= . u above 0 { ( slice_put [i32] . . a g kind __Q_ABOVE # i32 ( __hq_kind a . u above . p x ) ) } {}
    ^ u
}

@ __hq_copy ( Slice u ) from i at ( Slice u ) to i place i n → v {
    : i _n ( slice_copy [u] ( slice_window [u] to place n ) ( slice_window [u] from at n ) )
}

// The sizes of the vector differences beside or above, for one list: `n`
// blocks. Only those down the picture count differently.
@ __hq_sizes H4Around a i at i place i n i turn → v {
    : ( Slice u ) o ( slice_window [u] . . a m mvd at * 2 n )
    : ( Slice u ) t ( slice_window [u] . . a g mvd place * 2 n )
    : ~ i j 0
    ~ < j n {
        : i y # i ( slice_at [u] o + * 2 j 1 )
        ( slice_put [u] t * 2 j ( slice_at [u] o * 2 j ) )
        ( slice_put [u] t + * 2 j 1 # u ? == turn __Q_ALIKE y ? == turn __Q_HALVES >> y 1 * 2 y )
        = j + j 1
    }
}

// How a block and the quarter it is in moved, to a block of the grid's
// macroblock `slot`: `quarter` is where its reference goes.
@ __hq_block H4Around a i words i line i column i slot i to_line i to_column i quarter i turn → v {
    : ( Slice i32 ) o ( slice_window [i32] . a motion words H4_MOTION )
    : ( Slice i32 ) t ( slice_window [i32] . a moved * slot H4_MOTION H4_MOTION )
    : ~ i list 0
    ~ < list 2 {
        ( slice_put [i32] t + * 16 list + * 4 to_line to_column ( __hq_mv ( slice_at [i32] o + * 16 list + * 4 line column ) turn ) )
        ( slice_put [i32] t + + H4_REFS * 4 list quarter ( __hq_ref ( slice_at [i32] o + + H4_REFS * 4 list | >> column 1 & line 2 ) turn ) )
        = list + list 1
    }
}

// Write down everything about the neighbours that reading and predicting the
// macroblock may ask for.
@ __hq_fill inout H4Work k H4Around a H4Pair p i low b field → v {
    : H4Where u ( __hq_look k a p low field )
    : H4Seen m . a m
    : H4Seen g . a g
    : i x . p x
    : i w . a w
    // above
    ? >= . u above 0 {
        : i addr + * . u above w x
        : i seat ( __hq_seat a p . u above x )
        ( slice_put [i32] . g cbp __Q_ABOVE ( slice_at [i32] . m cbp addr ) )
        ( slice_put [u] . g chroma_mode __Q_ABOVE ( slice_at [u] . m chroma_mode addr ) )
        ( __hq_copy . m count * 24 seat . g count * 24 __Q_ABOVE 24 )
        ( __hq_copy . m mode + * 16 seat 12 . g mode + * 16 __Q_ABOVE 12 4 )
        ? . a inter {
            : i turn ( __hq_turn field ( __hq_is_field a . u above x ) )
            : i words ( __hq_words a . u above x )
            : ~ i c 0
            ~ < c 4 { ( __hq_block a words 3 c __Q_ABOVE 3 c + 2 >> c 1 turn ) = c + c 1 }
            ? . a cabac {
                ( __hq_sizes a + * 64 seat 24 + * 64 __Q_ABOVE 24 4 turn )
                ( __hq_sizes a + * 64 seat 56 + * 64 __Q_ABOVE 56 4 turn )
            } {}
        } {}
    } {}
    ? >= . u right 0 {
        ( slice_put [i32] . g kind __Q_RIGHT # i32 ( __hq_kind a . u right + x 1 ) )
        ? . a inter {
            ( __hq_block a ( __hq_words a . u right + x 1 ) 3 0 __Q_RIGHT 3 0 2 ( __hq_turn field ( __hq_is_field a . u right + x 1 ) ) )
        } {}
    } {}
    ? >= . u corner 0 {
        ( slice_put [i32] . g kind __Q_CORNER # i32 ( __hq_kind a . u corner - x 1 ) )
        ? . a inter {
            ( __hq_block a ( __hq_words a . u corner - x 1 ) . u corner_line 3 __Q_CORNER 3 3 3 ( __hq_turn field ( __hq_is_field a . u corner - x 1 ) ) )
        } {}
    } {}
    ? . . k near left { ( __hq_fill_left k a p low field ) } {}
}

// What is to the left, row by row of blocks.
@ __hq_fill_left inout H4Work k H4Around a H4Pair p i low b field → v {
    : H4Seen m . a m
    : H4Seen g . a g
    : i x - . p x 1
    : b mixed . . k near mixed
    : i turn ? ! mixed __Q_ALIKE ? field __Q_HALVES __Q_TWICE
    // the macroblocks beside the upper and the lower half, and which rows
    : i first ( __hq_beside low field mixed 0 )
    : i third ( __hq_beside low field mixed 2 )
    : i addr0 + * + . p y >> first 2 . a w x
    : i addr2 + * + . p y >> third 2 . a w x
    : i kind0 # i ( slice_at [i32] . m kind addr0 )
    : i kind2 # i ( slice_at [i32] . m kind addr2 )
    // each quarter's own word: direct or not
    : i q0 + 1 & first 2
    : i q2 + 1 & third 2
    : i direct | << & >> kind0 + 8 q0 1 9 << & >> kind2 + 8 q2 1 11
    ( slice_put [i32] . g kind __Q_LEFT # i32 | & kind0 -3841 direct )
    : i cbp0 # i ( slice_at [i32] . m cbp addr0 )
    : i cbp2 # i ( slice_at [i32] . m cbp addr2 )
    ( slice_put [i32] . g cbp __Q_LEFT # i32 | & cbp0 -16 | << & >> cbp0 q0 1 1 << & >> cbp2 q2 1 3 )
    ( slice_put [u] . g chroma_mode __Q_LEFT ( slice_at [u] . m chroma_mode addr0 ) )
    ? mixed {
        // For the guess of a direction the macroblock counts that the row's
        // first sample is beside; samples may be of both.
        : b intra0 != 0 & kind0 H4_INTRA
        : b intra2 != 0 & kind2 H4_INTRA
        = . . k near low | ! . a constrained intra2
        = . . k near sound | field & != 0 & ( __hq_kind a . p y x ) H4_INTRA != 0 & ( __hq_kind a + . p y 1 x ) H4_INTRA
    } {}
    : ~ i r 0
    ~ < r 4 {
        : i from ( __hq_beside low field mixed r )
        : i row + . p y >> from 2
        : i line & from 3
        : i seat ( __hq_seat a p row x )
        ( slice_put [u] . g count + + * 24 __Q_LEFT * 4 r 3 ( slice_at [u] . m count + + * 24 seat * 4 line 3 ) )
        ( slice_put [u] . g mode + + * 16 __Q_LEFT * 4 r 3 ( slice_at [u] . m mode + + * 16 seat * 4 line 3 ) )
        ? == 0 & r 1 {
            // a block of chroma is as high as two of luma
            : i to + + * 24 __Q_LEFT 17 r
            : i at + + * 24 seat 17 & line 2
            ( slice_put [u] . g count to ( slice_at [u] . m count at ) )
            ( slice_put [u] . g count + to 4 ( slice_at [u] . m count + at 4 ) )
        } {}
        ? . a inter {
            ( __hq_block a ( __hq_words a row x ) line 3 __Q_LEFT r 3 ^^ r 1 turn )
            ? . a cabac {
                ( __hq_sizes a + + * 64 seat * 8 line 6 + + * 64 __Q_LEFT * 8 r 6 1 turn )
                ( __hq_sizes a + + * 64 seat + 32 * 8 line 6 + + * 64 __Q_LEFT + 32 * 8 r 6 1 turn )
            } {}
            ? & mixed > r 0 {
                : i over ( __hq_beside_above low field r )
                ( __hq_block a ( __hq_words a + . p y >> over 2 x ) & over 3 3 __Q_MORE - r 1 3 ^^ - r 1 1 turn )
            } {}
        } {}
        = r + r 1
    }
}

// Set the work on it.
@ __hq_begin inout H4Work k H4Around a H4Pair p i low b field → v {
    : i row - ? field . p y + . p y low . a first
    = . k addr __Q_IT
    = . k seat __Q_IT
    = . k words * __Q_IT H4_MOTION
    = . k x . p x
    = . k y ? field >> . p y 1 + . p y low
    : i down ? field low 0
    = . k at_y + * * 256 row . a w * 16 + . p x * down . a w
    = . k at_c + * * 64 row . a w * 8 + . p x * down . a w
    ( vec_clear [i] . k parts )
}

// ── After it ────────────────────────────────────────────────────────

// Take what the macroblock came to back to the picture's memory.
@ __hq_keep H4Around a H4Pair p i low b field i slice → v {
    : H4Seen m . a m
    : H4Seen g . a g
    : i row + . p y low
    : i addr + * row . a w . p x
    : i seat ( __hq_seat a p row . p x )
    ( slice_put [i32] . m slice addr # i32 slice )
    ( slice_put [i32] . m kind addr # i32 | # i ( slice_at [i32] . g kind __Q_IT ) ? field H4_FIELD 0 )
    ( slice_put [u] . m qp addr ( slice_at [u] . g qp __Q_IT ) )
    ( slice_put [i32] . m cbp addr ( slice_at [i32] . g cbp __Q_IT ) )
    ( slice_put [i32] . m coded addr ( slice_at [i32] . g coded __Q_IT ) )
    ( slice_put [u] . m chroma_mode addr ( slice_at [u] . g chroma_mode __Q_IT ) )
    ( __hq_copy . g count * 24 __Q_IT . m count * 24 seat 24 )
    ( __hq_copy . g mode * 16 __Q_IT . m mode * 16 seat 16 )
    ? & . a cabac . a inter { ( __hq_copy . g mvd * 64 __Q_IT . m mvd * 64 seat 64 ) } {}
    : ( Slice i32 ) o ( slice_window [i32] . a moved * __Q_IT H4_MOTION H4_MOTION )
    : ( Slice i32 ) t ( slice_window [i32] . a motion ( __hq_words a row . p x ) H4_MOTION )
    : i _n ( slice_copy [i32] t o )
    ? field {
        // where there is no reference the word says it is a field's all the same
        : ~ i j H4_REFS
        ~ < j H4_MOTION {
            ? < ( slice_at [i32] t j ) # i32 0 { ( slice_put [i32] t j # i32 -2 ) } {}
            = j + j 1
        }
    } {}
}

// ── A pair ──────────────────────────────────────────────────────────

// The kind a pair has when nothing says it: that of the one to the left, or
// else above, in the same slice.
@ __hq_guess H4Around a H4Pair p i slice → b {
    ? ( __hq_there a slice . p y - . p x 1 ) { ^ ( __hq_is_field a . p y - . p x 1 ) } {}
    ? ( __hq_there a slice - . p y 2 . p x ) { ^ ( __hq_is_field a - . p y 2 . p x ) } {}
    ^ F
}

// mb_field_decoding_flag.
@ __hq_said H4Around a H4Pair p i slice b cabac inout H4Bits b inout H4Cabac c → b {
    ? ! cabac { ^ ( _h4_flag b ) } {}
    : b left & ( __hq_there a slice . p y - . p x 1 ) ( __hq_is_field a . p y - . p x 1 )
    : b above & ( __hq_there a slice - . p y 2 . p x ) ( __hq_is_field a - . p y 2 . p x )
    ^ != 0 ( _h4_bin c + 70 + ? left 1 0 ? above 1 0 )
}

// One macroblock, whose neighbours are in the grid. F when it is damaged.
simd @ __hq_one inout H4Work k inout H4Scene sc inout H4Bits b inout H4Cabac c b skip → b {
    ? skip { ( _h4_skip k sc ) } {
        : i how ( _h4_mb k sc b c )
        ? | == how 0 & ! . sc cabac ( _h4_short b ) { ^ F } {}
        ? == how 2 {
            // raw samples begin at the next whole byte
            : i from / + ? . sc cabac ( _h4_cabac_at c ) . b at 7 8
            ? ! ( _h4_raw_samples k sc . b data from ) { ^ F } {}
            : i behind + from ? . sc grey 256 384
            ? . sc cabac { ( _h4_cabac_start c behind ) } { = . b at * 8 behind }
            ^ T
        } {}
    }
    ^ ( _h4_samples k sc )
}

// Decode the pair `p`. `frame`, `top` and `bottom` are the scenes of the
// macroblocks it may consist of; `skips` as in __hc_run. Answers how many of
// the two could be decoded.
@ _h4_pair inout H4Work k H4Around a H4Pair p inout H4Scene frame inout H4Scene top inout H4Scene bottom inout H4Bits b inout H4Cabac c inout i skips → i {
    : i slice . k slice
    : b cabac . frame cabac
    : ~ b field ( __hq_guess a p slice )
    : ~ b skip0 F
    : ~ b skip1 F
    : ~ b known F  // skip1 is
    ? != . frame kind H4_I {
        ? cabac {
            : H4Where _u ( __hq_look k a p 0 field )
            = . k addr __Q_IT
            = skip0 ( _h4_bin_skipped c k frame )
            ? skip0 {
                // The kind of the pair comes with the lower one, if that is
                // more than skipped too.
                : i addr + * . p y . a w . p x
                ( slice_put [i32] . . a m slice addr # i32 slice )
                ( slice_put [i32] . . a m kind addr # i32 | H4_SKIP ? field H4_FIELD 0 )
                : H4Where _v ( __hq_look k a p 1 field )
                = skip1 ( _h4_bin_skipped c k frame )
                = known T
                ? ! skip1 { = field ( __hq_said a p slice T b c ) } {}
            } {}
        } {
            ? < skips 0 {
                = skips ( _h4_ue b )
                ? > skips H4_MAX_BLOCKS { ^ 0 } {}
            } {}
            = skip0 > skips 0
            ? skip0 {
                = skips - skips 1
                = skip1 > skips 0
                = known T
                ? ! skip1 { = field ( _h4_flag b ) } {}
            } {}
        }
    } {}
    ? ! skip0 { = field ( __hq_said a p slice cabac b c ) } {}
    : ~ i low 0
    ~ < low 2 {
        ( __hq_begin k a p low field )
        ? & == low 1 ! known {
            ? != . frame kind H4_I {
                ? cabac {
                    : H4Where _u ( __hq_look k a p 1 field )
                    = skip1 ( _h4_bin_skipped c k frame )
                } {
                    = skips ( _h4_ue b )
                    ? > skips H4_MAX_BLOCKS { ^ 1 } {}
                    = skip1 > skips 0
                }
            } {}
        } {}
        ? & & == low 1 skip1 ! cabac { = skips - skips 1 } {}
        ( __hq_fill k a p low field )
        : b skip ? == low 0 skip0 skip1
        : b good ? ! field ( __hq_one k frame b c skip ) ? == low 0 ( __hq_one k top b c skip ) ( __hq_one k bottom b c skip )
        ? ! good { ^ low } {}
        ( __hq_keep a p low field slice )
        ? ! skip { = skips -1 } {}
        = low + low 1
    }
    ^ 2
}
