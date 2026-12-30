// packages/video/src/enc_syntax.nu — the pieces a macroblock is described
// with, written (ITU-T H.264, 9.3.2 and 9.3.3.1).
//
// Function for function the other side of h264_syntax.nu, with the same
// numbers for kinds and the same `beside` arguments.

$ `stdlib/core/slice.nu`
$ `enc_pen.nu`

// An intra macroblock inside an I slice: 0, or 1 to 24 for 16 × 16.
@ _e4_intra_kind inout E4Pen p i beside i kind → v {
    ( _e4_bin p + 3 beside ? == kind 0 0 1 )
    ? > kind 0 { ( __ex_intra p 5 1 kind ) } {}
}

// The same behind a prefix of a P (`base` 17) or B slice (32).
@ __ex_intra_among inout E4Pen p i base i kind → v {
    ( _e4_bin p base ? == kind 0 0 1 )
    ? > kind 0 { ( __ex_intra p base 0 kind ) } {}
}

@ __ex_intra inout E4Pen p i base i own i kind → v {
    ( _e4_not_final p )
    : i n - kind 1
    : i chroma % / n 4 3
    ( _e4_bin p + base 1 ? >= n 12 1 0 )
    ( _e4_bin p + base 2 ? == chroma 0 0 1 )
    ? != chroma 0 { ( _e4_bin p + + base 2 own - chroma 1 ) } {}
    ( _e4_bin p + + base 3 own & >> n 1 1 )
    ( _e4_bin p + + base 3 * 2 own & n 1 )
}

// Of a P slice: 0 to 3, from 5 on intra.
@ _e4_p_kind inout E4Pen p i kind → v {
    ? >= kind 5 { ( _e4_bin p 14 1 ) ( __ex_intra_among p 17 - kind 5 ) ^ } {}
    ( _e4_bin p 14 0 )
    ? | == kind 0 == kind 3 { ( _e4_bin p 15 0 ) ( _e4_bin p 16 ? == kind 3 1 0 ) ^ } {}
    ( _e4_bin p 15 1 )
    ( _e4_bin p 17 ? == kind 1 1 0 )
}

// Of a B slice: 0 to 22, from 23 on intra.
@ _e4_b_kind inout E4Pen p i beside i kind → v {
    ( _e4_bin p + 27 beside ? == kind 0 0 1 )
    ? == kind 0 { ^ } {}
    ? < kind 3 { ( _e4_bin p 30 0 ) ( _e4_bin p 32 - kind 1 ) ^ } {}
    ( _e4_bin p 30 1 )
    : i bits ? < kind 11 - kind 3 ? >= kind 23 13 ? == kind 11 14 ? == kind 22 15 >> + kind 4 1
    ( _e4_bin p 31 >> bits 3 )
    ( _e4_bin p 32 & >> bits 2 1 )
    ( _e4_bin p 32 & >> bits 1 1 )
    ( _e4_bin p 32 & bits 1 )
    ? >= kind 23 { ( __ex_intra_among p 32 - kind 23 ) ^ } {}
    ? & >= bits 8 < bits 13 { ( _e4_bin p 32 & kind 1 ) } {}
}

// How a quarter of a P macroblock is cut: here always 0, not at all.
@ _e4_p_part inout E4Pen p → v { ( _e4_bin p 21 1 ) }

// A quarter of a B macroblock: 0 direct, else 1 to 3, the lists it uses.
@ _e4_b_part inout E4Pen p i kind → v {
    ( _e4_bin p 36 ? == kind 0 0 1 )
    ? == kind 0 { ^ } {}
    ( _e4_bin p 37 ? == kind 3 1 0 )
    ? < kind 3 { ( _e4_bin p 39 - kind 1 ) ^ } {}
    ( _e4_bin p 38 0 )
    ( _e4_bin p 39 0 )
    ( _e4_bin p 39 0 )
}

@ _e4_ref inout E4Pen p i beside i ref → v {
    : ~ i ctx beside
    : ~ i k 0
    ~ < k ref { ( _e4_bin p + 54 ctx 1 ) = ctx + >> ctx 2 4 = k + k 1 }
    ( _e4_bin p + 54 ctx 0 )
}

@ _e4_mvd inout E4Pen p i base i sum i d → v {
    : i v ? < d 0 - 0 d d
    ( _e4_bin p + base ? < sum 3 0 ? > sum 32 2 1 ? == v 0 0 1 )
    ? == v 0 { ^ } {}
    : ~ i ctx 3
    : ~ i k 1
    ~ & < k v < k 9 {
        ( _e4_bin p + base ctx 1 )
        ? < ctx 6 { = ctx + ctx 1 } {}
        = k + k 1
    }
    ? < v 9 { ( _e4_bin p + base ctx 0 ) } { ( _e4_golomb p - v 9 3 ) }
    ( _e4_plain p ? < d 0 1 0 1 )
}

// An Exp-Golomb number of order `k`, in plain bits.
@ _e4_golomb inout E4Pen p i v i k → v {
    : ~ i rest v
    : ~ i n k
    ~ >= rest << 1 n { = rest - rest << 1 n = n + n 1 }
    ( _e4_plain p - << 1 - n k 1 - n k )
    ( _e4_plain p 0 1 )
    ( _e4_plain p rest n )
}

// `other` -1 when the direction is the guessed one.
@ _e4_direction inout E4Pen p i other → v {
    ( _e4_bin p 68 ? < other 0 1 0 )
    ? < other 0 { ^ } {}
    ( _e4_bin p 69 & other 1 )
    ( _e4_bin p 69 & >> other 1 1 )
    ( _e4_bin p 69 >> other 2 )
}

@ _e4_chroma_mode inout E4Pen p i beside i mode → v {
    ( _e4_bin p + 64 beside ? == mode 0 0 1 )
    ? == mode 0 { ^ } {}
    ( _e4_bin p 67 ? == mode 1 0 1 )
    ? > mode 1 { ( _e4_bin p 67 - mode 2 ) } {}
}

@ _e4_cbp inout E4Pen p i left i top i cbp → v {
    : i b0 & cbp 1
    : i b1 & >> cbp 1 1
    : i b2 & >> cbp 2 1
    ( _e4_bin p + 73 + ? == 0 & left 2 1 0 ? == 0 & top 4 2 0 b0 )
    ( _e4_bin p + 73 + - 1 b0 ? == 0 & top 8 2 0 b1 )
    ( _e4_bin p + 73 + ? == 0 & left 8 1 0 * 2 - 1 b0 b2 )
    ( _e4_bin p + 73 + - 1 b2 * 2 - 1 b1 & >> cbp 3 1 )
    : i l & >> left 4 3
    : i t & >> top 4 3
    : i chroma & >> cbp 4 3
    ( _e4_bin p + 77 + ? > l 0 1 0 ? > t 0 2 0 ? > chroma 0 1 0 )
    ? > chroma 0 { ( _e4_bin p + 81 + ? == l 2 1 0 ? == t 2 2 0 - chroma 1 ) } {}
}

@ _e4_qp inout E4Pen p b before i delta → v {
    : ~ i ctx ? before 1 0
    : ~ i v ? > delta 0 - * 2 delta 1 * -2 delta
    ~ > v 0 { ( _e4_bin p + 60 ctx 1 ) = ctx + 2 >> ctx 1 = v - v 1 }
    ( _e4_bin p + 60 ctx 0 )
}

// ── A block of coefficients ─────────────────────────────────────────

// Where the contexts of a block of kind `cat` begin: "is it zero", "is it the
// last" and the values.
: E4Places { i sig i last i abs i top }

@ _e4_places i cat → E4Places {
    ? == cat 5 { ^ @ E4Places { 402 417 426 4 } } {}
    : i off ? == cat 0 0 ? == cat 1 15 ? == cat 2 29 ? == cat 3 44 47
    ^ @ E4Places { + 105 off + 166 off + 227 ? == cat 3 30 ? == cat 4 39 * 10 cat ? == cat 3 3 4 }
}

// Write a block that has coefficients; as _h4_cabac_block reads it. `lev` has
// them where `scan` says.
simd @ _e4_block inout E4Pen into i cat i most ( Slice i ) scan ( Slice i ) places ( Slice i32 ) lev → v {
    : ~ E4Pen p into
    : E4Places c ( _e4_places cat )
    : ( Slice i ) order ( slice_prefix [i] scan most )
    : ~ i end - most 1
    ~ & > end 0 == ( slice_at [i32] lev ( slice_at [i] order end ) ) # i32 0 { = end - end 1 }
    : ~ i k 0
    ~ & <= k end < k - most 1 {
        : i a ? == cat 5 ( slice_at [i] places k ) ? & == cat 3 > k 2 2 k
        : b some != ( slice_at [i32] lev ( slice_at [i] order k ) ) # i32 0
        ( _e4_bin p + . c sig a ? some 1 0 )
        ? some { ( _e4_bin p + . c last ? == cat 5 ( slice_at [i] places + 64 k ) a ? == k end 1 0 ) } {}
        = k + k 1
    }
    : ~ i ones 1
    : ~ i large 0
    = k end
    ~ >= k 0 {
        : i level # i ( slice_at [i32] lev ( slice_at [i] order k ) )
        ? != level 0 {
            : i v ? < level 0 - 0 level level
            ? == v 1 {
                ( _e4_bin p + . c abs ones 0 )
                = ones + ones & 1 >> 14 ones
            } {
                ( _e4_bin p + . c abs ones 1 )
                : i more + + . c abs 5 large
                : ~ i n 2
                ~ & < n v < n 15 { ( _e4_bin p more 1 ) = n + n 1 }
                ? < v 15 { ( _e4_bin p more 0 ) } { ( _e4_golomb p - v 15 0 ) }
                = large ? < large . c top + large 1 large
                = ones 0
            }
            ( _e4_plain p ? < level 0 1 0 1 )
        } {}
        = k - k 1
    }
    = . into pos . p pos
    = . into low . p low
    = . into range . p range
    = . into queue . p queue
    = . into held . p held
    = . into spent . p spent
}
