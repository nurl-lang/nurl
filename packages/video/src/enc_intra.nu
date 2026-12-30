// packages/video/src/enc_intra.nu — how a macroblock is best predicted from
// its neighbours.
//
// A direction is judged by the transformed difference it leaves and the bits
// to say it. The blocks inside are coded as they are chosen, for the next
// one is predicted from what a decoder will have.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `h264_state.nu`
$ `h264_motion.nu`
$ `h264_intra.nu`
$ `h264_inter.nu`
$ `h264_mb.nu`
$ `enc_cost.nu`
$ `enc_state.nu`
$ `enc_code.nu`
$ `enc_write.nu`

inline @ __ei_bits inout E4Work w i n → i { ^ >> * . w price n 8 }

// The macroblock is intra from here on: `kind` E4_NXN or E4_I16.
@ __ei_begin inout E4Work w inout E4Scene sc i kind b eight → v {
    = . w kind kind
    = . . w k kind ? == kind E4_I16 H4_I16 | H4_NXN ? eight H4_DCT8 0
    ? == kind E4_I16 { ( _h4_mb_fill . . . sc h m mode * . . w k seat 16 16 2 ) } {}
    ( _h4_mb_no_motion . sc h . . w k words )
}

// The best of the four ways to predict all of it, by what it costs; the way
// is left in `mode16`.
simd @ _e4_whole_mode inout E4Work w inout E4Scene sc → i {
    : ( Slice u ) p . . . sc h r y
    : i at . . w k at_y
    : i step . . sc h step
    : H4Beside n . . w k near
    : ~ i best 1073741824
    : ~ i mode 0
    ~ < mode 4 {
        ? ( _h4_intra16 mode p at step . n left . n top . n corner ) {
            : i cost + ( _e4_satd . sc y at step p at p at step 16 16 ) ( __ei_bits w ? == mode 2 2 3 )
            ? < cost best { = best cost = . . w k mode16 mode } {}
        } {}
        = mode + mode 1
    }
    ^ best
}

// Chroma's four ways, into `mode_chroma`; the prediction goes to `guess`.
simd @ _e4_chroma_mode_best inout E4Work w inout E4Scene sc → v {
    : i at . . w k at_c
    : i step / . . sc h step 2
    : H4Beside n . . w k near
    : ( Slice u ) cb . . . sc h r cb
    : ( Slice u ) cr . . . sc h r cr
    : ( Slice u ) guess ( slice_from_vec [u] . w guess )
    : ~ i best 1073741824
    : ~ i mode 0
    ~ < mode 4 {
        ? ( _h4_intra_chroma mode cb at step . n left . n left . n top . n corner ) {
            : b _same ( _h4_intra_chroma mode cr at step . n left . n left . n top . n corner )
            : i cost + + ( _e4_satd . sc cb at step cb at cb at step 8 8 ) ( _e4_satd . sc cr at step cr at cr at step 8 8 ) ( __ei_bits w ? == mode 0 1 ? == mode 1 2 3 )
            ? < cost best {
                = best cost
                = . . w k mode_chroma mode
                ( _h4_copy cb at step guess 256 16 8 8 )
                ( _h4_copy cr at step guess 264 16 8 8 )
            } {}
        } {}
        = mode + mode 1
    }
}

// Whether what is above and to the right of block `n` of 4 × 4 at (x, y) is
// there.
inline @ __ei_right H4Beside near i n i x i y → b { ^ ? == y 0 ? < x 3 . near top . near right & < x 3 < ( _h4_order + x 1 - y 1 ) n }

// Block `n` at `at` predicted in direction `mode`; F when it cannot be.
inline @ __ei_block4 inout E4Work w inout E4Scene sc i mode i n i x i y i at → b {
    : H4Beside near . . w k near
    ^ ( _h4_intra4 mode . . . sc h r y at . . sc h step | > x 0 . near left | > y 0 . near top
    ? > x 0 | > y 0 . near top ? > y 0 . near left . near corner ( __ei_right near n x y ) ( slice_from_vec [u] . . w k line ) )
}

inline @ __ei_block8 inout E4Work w inout E4Scene sc i mode i n i at → b {
    : H4Beside near . . w k near
    : b x != 0 & n 1
    : b y > n 1
    ^ ( _h4_intra8 mode . . . sc h r y at . . sc h step | x . near left | y . near top
    ? x | y . near top ? y . near left . near corner ? == n 0 . near top ? == n 1 . near right == n 2 ( slice_from_vec [u] . . w k line ) )
}

inline @ __ei_put_mode inout E4Work w inout E4Scene sc b eight i x i y i mode → v {
    : ( Slice u ) m . . . sc h m mode
    : i at + + * . . w k seat 16 * 4 y x
    ( slice_put [u] m at # u mode )
    ? eight {
        ( slice_put [u] m + at 1 # u mode )
        ( slice_put [u] m + at 4 # u mode )
        ( slice_put [u] m + at 5 # u mode )
    } {}
}

// Choose the directions of all blocks, 4 × 4 or 8 × 8, coding each with
// plain rounding. Answers what they cost, or more than `most` as soon as they
// cost that.
simd @ _e4_directions inout E4Work w inout E4Scene sc b eight i most ( Slice u ) state → i {
    ( __ei_begin w sc E4_NXN eight )
    : i step . . sc h step
    : ( Slice u ) p . . . sc h r y
    : ~ i total ( __ei_bits w 1 )
    : ~ i cbp 0
    : ~ i coded 0
    : ~ i n 0
    ~ < n ? eight 4 16 {
        : i j ? eight * 4 n n
        : i x | & j 1 & >> j 1 2
        : i y | & >> j 1 1 & >> j 2 2
        : i at + + . . w k at_y * * 4 y step * 4 x
        : i guess ( _e4_direction_guess w sc x y )
        : ~ i best 1073741824
        : ~ i chosen 2
        : ~ i last -1
        : ~ i mode 0
        : ~ i c0 1073741824
        : ~ i c1 1073741824
        ~ < mode 9 {
            // (what leans the other way than the better of the first two is
            // left out)
            ? & > mode 2 ? < c0 c1 | == mode 6 == mode 8 | == mode 7 == mode 3 { = mode + mode 1 continue } {}
            ? ? eight ( __ei_block8 w sc mode n at ) ( __ei_block4 w sc mode n x y at ) {
                : i cost + ? eight ( _e4_satd . sc y at step p at p at step 8 8 ) ( _e4_satd4 . sc y at step p at step ) ( __ei_bits w ? == mode guess 1 4 )
                ? < cost best { = best cost = chosen mode } {}
                ? == mode 0 { = c0 cost } { ? == mode 1 { = c1 cost } {} }
                = last mode
            } {}
            = mode + mode 1
        }
        ? != last chosen { : b _again ? eight ( __ei_block8 w sc chosen n at ) ( __ei_block4 w sc chosen n x y at ) } {}
        ( __ei_put_mode w sc eight x y chosen )
        ( vec_put [i] . w modes + j ? eight 16 0 chosen )
        = total + total best
        : b any ? eight ( _e4_block8 w sc n at state ) ( _e4_block4 w sc n at state )
        ? any {
            = cbp | cbp << 1 / j 4
            = coded | coded << ? eight 51 1 + * 4 y x
        } {}
        ? > total most { ^ total } {}
        = n + n 1
    }
    ( __ei_end w sc cbp coded )
    ^ total
}

@ __ei_end inout E4Work w inout E4Scene sc i cbp i coded → v {
    = . . w k cbp | & . . w k cbp 1584 cbp
    ( slice_put [i32] . . . sc h m coded . . w k addr # i32 coded )
}

// Code the macroblock in the directions of `modes`.
simd @ _e4_nxn inout E4Work w inout E4Scene sc b eight ( Slice u ) state → v {
    ( __ei_begin w sc E4_NXN eight )
    : ~ i cbp 0
    : ~ i coded 0
    : ~ i n 0
    ~ < n ? eight 4 16 {
        : i j ? eight * 4 n n
        : i x | & j 1 & >> j 1 2
        : i y | & >> j 1 1 & >> j 2 2
        : i at + + . . w k at_y * * 4 y . . sc h step * 4 x
        : i mode ( vec_at [i] . w modes + j ? eight 16 0 )
        : b _can ? eight ( __ei_block8 w sc mode n at ) ( __ei_block4 w sc mode n x y at )
        ( __ei_put_mode w sc eight x y mode )
        ? ? eight ( _e4_block8 w sc n at state ) ( _e4_block4 w sc n at state ) {
            = cbp | cbp << 1 / j 4
            = coded | coded << ? eight 51 1 + * 4 y x
        } {}
        = n + n 1
    }
    ( __ei_end w sc cbp coded )
}

// …or as a whole, as `mode16` says.
simd @ _e4_i16 inout E4Work w inout E4Scene sc ( Slice u ) state → v {
    ( __ei_begin w sc E4_I16 F )
    : H4Beside n . . w k near
    : b _can ( _h4_intra16 . . w k mode16 . . . sc h r y . . w k at_y . . sc h step . n left . n top . n corner )
    ( _e4_whole w sc state )
}

// Code chroma, predicted as `mode_chroma` says.
simd @ _e4_chroma_intra inout E4Work w inout E4Scene sc ( Slice u ) state → v {
    : i at . . w k at_c
    : i step / . . sc h step 2
    : H4Beside n . . w k near
    : ( Slice u ) guess ( slice_from_vec [u] . w guess )
    : ~ i comp 0
    ~ < comp 2 {
        : ( Slice u ) p ? == comp 0 . . . sc h r cb . . . sc h r cr
        : b _can ( _h4_intra_chroma . . w k mode_chroma p at step . n left . n left . n top . n corner )
        ( _h4_copy p at step guess + 256 * 8 comp 16 8 8 )
        = comp + comp 1
    }
    ( _e4_chroma w sc state )
}
