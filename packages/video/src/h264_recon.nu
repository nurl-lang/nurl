// packages/video/src/h264_recon.nu — one macroblock's samples: predicted,
// then the coded difference added.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/front.nu`
$ `h264_bits.nu`
$ `h264_state.nu`
$ `h264_tables.nu`
$ `h264_deblock.nu`
$ `h264_idct.nu`
$ `h264_intra.nu`
$ `h264_inter.nu`
$ `h264_motion.nu`
$ `h264_mb.nu`

// Which neighbours intra prediction may use: with constrained prediction
// not those that were predicted from other pictures, for they may be
// damaged where this macroblock is to be safe.
@ __hr_beside inout H4Work k inout H4Scene sc → H4Beside {
    ? ! . sc constrained { ^ . k near } {}
    : i a . k addr
    : b left & . . k near left != 0 & ( __hr_kind sc ? . . k near left - a 1 a ) H4_INTRA
    ^ @ H4Beside {
        & left | ! . . k near mixed . . k near sound
        ? . . k near mixed & . . k near low . . k near sound left
        . . k near mixed . . k near sound
        & . . k near top != 0 & ( __hr_kind sc ? . . k near top - a . sc w a ) H4_INTRA
        & . . k near right != 0 & ( __hr_kind sc ? . . k near right + - a . sc w 1 a ) H4_INTRA
        & . . k near corner != 0 & ( __hr_kind sc ? . . k near corner - - a . sc w 1 a ) H4_INTRA
    }
}

inline @ __hr_kind inout H4Scene sc i addr → i { ^ # i ( slice_at [i32] . . sc m kind addr ) }

// Add block `n` of the coefficients onto the samples at `at`.
@ __hr_add inout H4Work k i n i count ( Slice u ) p i at i stride → v {
    : ( Slice i32 ) c ( slice_from_vec [i32] . k coef )
    : i from * 16 n
    ? > count 0 { ( _h4_add4 c from p at stride ) } {
        // no more than a first coefficient, which came another way
        : i32 dc ( slice_at [i32] c from )
        ? != dc # i32 0 {
            ( _h4_add_flat dc 4 p at stride )
            ( slice_put [i32] c from # i32 0 )
        } {}
    }
}

@ __hr_luma_nxn inout H4Work k inout H4Scene sc ( Slice u ) p i at i stride → b {
    : H4Beside n ( __hr_beside k sc )
    : ( Slice u ) line ( slice_from_vec [u] . k line )
    : i base * . k seat 16
    ? != 0 & . k kind H4_DCT8 {
        : ~ i q 0
        ~ < q 4 {
            : i qx & q 1
            : i qy >> q 1
            : i to + at + * * 8 qy stride * 8 qx
            : i mode # i ( slice_at [u] . . sc m mode + base + * 8 qy * 2 qx )
            : b left | > qx 0 ? > qy 0 . n low . n left
            : b top | > qy 0 . n top
            : b corner ? > qx 0 ? > qy 0 T . n top ? > qy 0 . n left . n corner
            : b right ? == q 0 . n top ? == q 1 . n right == q 2
            ? ! ( _h4_intra8 mode p to stride left top corner right line ) { ^ F } {}
            : i some # i ( slice_at [i32] . . sc m coded . k addr )
            ? != 0 & some << 1 + * 8 qy * 2 qx {
                ( _h4_add8 ( slice_from_vec [i32] . k coef ) * 64 q p to stride )
            } {}
            = q + q 1
        }
        ^ T
    } {}
    : ~ i j 0
    ~ < j 16 {
        : i x | & j 1 & >> j 1 2
        : i y | & >> j 1 1 & >> j 2 2
        : i to + at + * * 4 y stride * 4 x
        : i mode # i ( slice_at [u] . . sc m mode + base + * y 4 x )
        : b left | > x 0 ? > y 1 . n low . n left
        : b top | > y 0 . n top
        : b corner ? > x 0 ? > y 0 T . n top ? > y 0 ? > y 2 . n low . n left . n corner
        // the block past the top right corner, if it comes earlier
        : b right ? == y 0 ? < x 3 . n top . n right & < x 3 < ( _h4_order + x 1 - y 1 ) j
        ? ! ( _h4_intra4 mode p to stride left top corner right line ) { ^ F } {}
        ( __hr_add k j # i ( slice_at [u] . . sc m count + * . k seat 24 + * y 4 x ) p to stride )
        = j + j 1
    }
    ^ T
}

@ __hr_add_luma inout H4Work k inout H4Scene sc ( Slice u ) p i at i stride → v {
    ? != 0 & . k kind H4_DCT8 {
        : i some # i ( slice_at [i32] . . sc m coded . k addr )
        : ~ i q 0
        ~ < q 4 {
            : i qx & q 1
            : i qy >> q 1
            ? != 0 & some << 1 + * 8 qy * 2 qx {
                ( _h4_add8 ( slice_from_vec [i32] . k coef ) * 64 q p + at + * * 8 qy stride * 8 qx stride )
            } {}
            = q + q 1
        }
        ^
    } {}
    : ~ i j 0
    ~ < j 16 {
        : i x | & j 1 & >> j 1 2
        : i y | & >> j 1 1 & >> j 2 2
        ( __hr_add k j # i ( slice_at [u] . . sc m count + * . k seat 24 + * y 4 x ) p + at + * * 4 y stride * 4 x stride )
        = j + j 1
    }
}

@ __hr_add_chroma inout H4Work k inout H4Scene sc ( Slice u ) p i at i stride i comp → v {
    : i first + 16 * 4 comp
    : ~ i j 0
    ~ < j 4 {
        ( __hr_add k + first j # i ( slice_at [u] . . sc m count + + * . k seat 24 first j ) p + at + * * 4 >> j 1 stride * 4 & j 1 stride )
        = j + j 1
    }
}

// ── Prediction from other pictures ──────────────────────────────────

inline @ __hr_weight inout H4Scene sc i list i ref i comp i what → i32 {
    ^ ( slice_at [i32] . sc weights + * 2 + * 3 + * 32 list ref comp what )
}

// The weighting of a block that is there: from one list, or from both with
// the second prediction in `two`.
@ __hr_weigh_one inout H4Scene sc i list i ref i comp ( Slice u ) p i at i stride i w i h → v {
    ? != . sc weighting 1 { ^ } {}
    : i32 factor ( __hr_weight sc list ref comp 0 )
    : i32 offset ( __hr_weight sc list ref comp 1 )
    : i32 shift # i32 ? == comp 0 . sc luma_shift . sc chroma_shift
    ? & == factor << # i32 1 shift == offset # i32 0 { ^ } {}
    ( _h4_weigh p at stride w h factor shift offset )
}

// Whether the two predictions of a block just count half each.
inline @ __hr_even inout H4Scene sc i ref0 i ref1 → b {
    ^ | == . sc weighting 0 & == . sc weighting 2 == ( slice_at [i32] . sc weights + * 32 ref0 ref1 ) # i32 32
}

@ __hr_weigh_both inout H4Scene sc i ref0 i ref1 i comp ( Slice u ) two ( Slice u ) p i at i stride i w i h → v {
    ? == . sc weighting 1 {
        : i32 offset >> + + ( __hr_weight sc 0 ref0 comp 1 ) ( __hr_weight sc 1 ref1 comp 1 ) 1 1
        ( _h4_weigh_two two 0 16 p at stride w h ( __hr_weight sc 0 ref0 comp 0 ) ( __hr_weight sc 1 ref1 comp 0 ) # i32 ? == comp 0 . sc luma_shift . sc chroma_shift offset )
        ^
    } {}
    : i32 far ( slice_at [i32] . sc weights + * 32 ref0 ref1 )
    ( _h4_weigh_two two 0 16 p at stride w h - # i32 64 far far # i32 5 # i32 0 )
}

// The three planes of a picture as far as it is finished: `h` rows of
// macroblocks, of which `half` may pick those of a field.
@ _h4_planes ( FrontView u ) look i w i h b grey i half i nudge ( Vec H4Plane ) out → v {
    : ~ i lane 0
    ~ < lane 3 {
        : i side ? | grey == lane 0 16 8
        : ( Slice u ) all ( front_lane [u] look ? grey 0 lane )
        : i rows * side ( front_seen [u] look )
        ? == half 0 { ( vec_push [H4Plane] out @ H4Plane { all * side w * side w * side h rows 0 nudge } ) } {
            : i skip ? == half 2 * side w 0
            : i n ( slice_len [u] all )
            ( vec_push [H4Plane] out @ H4Plane {
                ( slice_window [u] all ? < skip n skip n ? < skip n - n skip 0 ) * * 2 side w * side w / * side h 2 / rows 2 half nudge
            } )
        }
        = lane + lane 1
    }
}

// A partition, in samples, and what it refers to in either list.
: H4Part { i x i y i w i h i ref0 i ref1 b even }

// Predict every partition of the macroblock. The first prediction of a block
// goes where its samples are; the second is averaged into it on the way, or
// made beside it where the two have weights.
@ __hr_inter inout H4Work k inout H4Scene sc → v {
    : i words . k words
    : ~ i p 0
    ~ < p ( vec_len [i] . k parts ) {
        : i x ( vec_at [i] . k parts p )
        : i y ( vec_at [i] . k parts + p 1 )
        : i q + >> x 1 & y 2
        : i ref0 # i ( slice_at [i32] . . sc r motion + + words H4_REFS q )
        : i ref1 # i ( slice_at [i32] . . sc r motion + + + words H4_REFS 4 q )
        : b even & & >= ref0 0 >= ref1 0 ( __hr_even sc & ref0 31 & ref1 31 )
        : H4Part one @ H4Part { * 4 x * 4 y * 4 ( vec_at [i] . k parts + p 2 ) * 4 ( vec_at [i] . k parts + p 3 ) ref0 ref1 even }
        ? >= ref0 0 { ( __hr_from k sc one 0 ( slice_at [i32] . . sc r motion + + words * y 4 x ) ) } {}
        ? >= ref1 0 { ( __hr_from k sc one 1 ( slice_at [i32] . . sc r motion + + + words 16 * y 4 x ) ) } {}
        = p + p 4
    }
    ( __hr_ahead k sc words )
}

// Ask for the samples that the macroblocks to come will want, taking it that
// they move as this one does: the next line of the cache to the right, some
// of its rows with each macroblock, so that all are there when it is reached.
@ __hr_ahead H4Work k H4Scene sc i words → v {
    : ~ i list 0
    ~ < list 2 {
        : i ref # i ( slice_at [i32] . . sc r motion + + words H4_REFS * 4 list )
        ? >= ref 0 {
            : i32 mv ( slice_at [i32] . . sc r motion + words * 16 list )
            : i at * 3 + ? == list 0 0 . sc refs0 & ref 31
            : i x + * 16 . k x >> ( _h4_mv_x mv ) 2
            : i y + * 16 . k y >> ( _h4_mv_y mv ) 2
            : H4Plane luma ( slice_at [H4Plane] . sc planes at )
            : i from + + x 64 * + y * 4 & . k x 3 . luma stride
            ( slice_prefetch . luma data from )
            ( slice_prefetch . luma data + from . luma stride )
            ( slice_prefetch . luma data + from * 2 . luma stride )
            ( slice_prefetch . luma data + from * 3 . luma stride )
            ? ! . sc grey {
                : H4Plane cb ( slice_at [H4Plane] . sc planes + at 1 )
                : H4Plane cr ( slice_at [H4Plane] . sc planes + at 2 )
                : i also + + / x 2 64 * + / y 2 & . k x 7 . cb stride
                ( slice_prefetch . cb data also )
                ( slice_prefetch . cr data also )
            } {}
        } {}
        = list + list 1
    }
}

// One of its predictions. The row of macroblocks was begun when the pictures
// it refers to were finished some way below it; a vector that reaches
// further has to wait here.
@ __hr_from inout H4Work k inout H4Scene sc H4Part one i list i32 mv → v {
    : i look + ? == list 0 0 . sc refs0 & ? == list 0 . one ref0 . one ref1 31
    = . k used | . k used << 1 look
    : H4Plane y ( slice_at [H4Plane] . sc planes * 3 look )
    // three rows below the block, for the filter; and of chroma five in all,
    // however small it is
    : i below + + + * 16 . k y . one y >> ( _h4_mv_y mv ) 2 ? < . one h 8 11 + . one h 3
    // one above the picture sees its first row
    : i need ? < below 2 2 ? < below . y h below . y h
    ? <= need . y ready {
        ( __hr_predict k sc one list mv ( slice_window [H4Plane] . sc planes * 3 look 3 ) )
        ^
    } {}
    : ( Front u ) f ( slice_at [( Front u )] . sc fronts look )
    : i rows ? == . y half 0 1 2
    : b _there ( front_wait [u] f / + * need rows 15 16 )
    : ( FrontView u ) late ( front_view [u] f )
    : ( Vec H4Plane ) planes ( vec_with_cap [H4Plane] 3 )
    ( _h4_planes late / . y w 16 / * . y h rows 16 . sc grey . y half . y nudge planes )
    ( __hr_predict k sc one list mv ( slice_from_vec [H4Plane] planes ) )
}

simd @ __hr_predict inout H4Work k inout H4Scene sc H4Part one i list i32 mv ( Slice H4Plane ) from → v {
    : ( Slice u ) edge ( slice_from_vec [u] . . k room edge )
    : ( Slice u ) half ( slice_from_vec [u] . . k room one )
    : ( Slice u ) two ( slice_from_vec [u] . . k room two )
    : i ref0 & . one ref0 31
    : i ref1 & . one ref1 31
    : b both & >= . one ref0 0 >= . one ref1 0
    : b second & both == list 1
    : b blend & second . one even
    : b aside & second ! . one even
    : i w . one w
    : i h . one h
    : i step . sc step
    : i left + * 16 . k x . one x
    : i top + * 16 . k y . one y
    : i at_y + + . k at_y * . one y step . one x
    : i mx ( _h4_mv_x mv )
    : i my ( _h4_mv_y mv )
    ( _h4_luma ( slice_at [H4Plane] from 0 ) + * 4 left mx + * 4 top my w h edge half ? aside two . . sc r y ? aside 0 at_y ? aside 16 step blend )
    ? aside { ( __hr_weigh_both sc ref0 ref1 0 two . . sc r y at_y step w h ) } {}
    ? ! both { ( __hr_weigh_one sc list ? == list 0 ref0 ref1 0 . . sc r y at_y step w h ) } {}
    ? . sc grey { ^ } {}
    : i thin / step 2
    : i at_c + + . k at_c * / . one y 2 thin / . one x 2
    // fields lie a quarter of a chroma row apart
    : i down + + * 4 top my . ( slice_at [H4Plane] from 0 ) nudge
    : ~ i comp 1
    ~ < comp 3 {
        : ( Slice u ) d ? == comp 1 . . sc r cb . . sc r cr
        ( _h4_chroma ( slice_at [H4Plane] from comp ) + * 4 left mx down / w 2 / h 2 edge ? aside two d ? aside 0 at_c ? aside 16 thin blend )
        ? aside { ( __hr_weigh_both sc ref0 ref1 comp two d at_c thin / w 2 / h 2 ) } {}
        ? ! both { ( __hr_weigh_one sc list ? == list 0 ref0 ref1 comp d at_c thin / w 2 / h 2 ) } {}
        = comp + comp 1
    }
}

// Make the samples of the macroblock the work is on. F when its prediction
// needs a neighbour that is not there.
@ _h4_samples inout H4Work k inout H4Scene sc → b {
    : i step . sc step
    : i half / step 2
    : i at_y . k at_y
    : i at_c . k at_c
    ? == 0 & . k kind H4_INTRA {
        ( __hr_inter k sc )
        ? != 0 & . k cbp 15 { ( __hr_add_luma k sc . . sc r y at_y step ) } {}
    } {
        : H4Beside n ( __hr_beside k sc )
        ? != 0 & . k kind H4_NXN { ? ! ( __hr_luma_nxn k sc . . sc r y at_y step ) { ^ F } {} } {
            ? ! ( _h4_intra16 . k mode16 . . sc r y at_y step & . n left . n low . n top . n corner ) { ^ F } {}
            ? != 0 & . k cbp 271 { ( __hr_add_luma k sc . . sc r y at_y step ) } {}
        }
        ? ! . sc grey {
            ? ! ( _h4_intra_chroma . k mode_chroma . . sc r cb at_c half . n left . n low . n top . n corner ) { ^ F } {}
            ? ! ( _h4_intra_chroma . k mode_chroma . . sc r cr at_c half . n left . n low . n top . n corner ) { ^ F } {}
        } {}
    }
    ? != 0 & . k cbp 48 {
        ( __hr_add_chroma k sc . . sc r cb at_c half 0 )
        ( __hr_add_chroma k sc . . sc r cr at_c half 1 )
    } {}
    ^ T
}

// Take a macroblock's samples as they are, from byte `from` of `data`. F when
// they are not all there.
@ _h4_raw_samples inout H4Work k inout H4Scene sc ( Slice u ) data i from → b {
    : i size ? . sc grey 256 384
    ? > + from size - ( slice_len [u] data ) H4_PAD { ^ F } {}
    : i step . sc step
    ( _h4_copy data from 16 . . sc r y . k at_y step 16 16 )
    ? ! . sc grey {
        : i at . k at_c
        ( _h4_copy data + from 256 8 . . sc r cb at / step 2 8 8 )
        ( _h4_copy data + from 320 8 . . sc r cr at / step 2 8 8 )
    } {}
    ^ T
}
