// packages/video/src/enc_plan.nu — what kind each picture is to be, and how
// fine each of its macroblocks.
//
// Pictures come in runs: one that refers to the past alone (P), and before it
// up to three that also refer to it (B), of which the middle one is referred
// to by the others. Where the picture changes altogether a new group begins,
// with a picture that refers to nothing (I).
//
// A block that later pictures are made from is worth more than itself: what
// is spent on it is seen again each time. So before a run is coded, what the
// following pictures owe to each of its blocks is added up, from the last
// one known back to it, and its quantiser is the finer for it.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/front.nu`
$ `stdlib/std/float.nu`
$ `h264_slice.nu`
$ `h264_motion.nu`
$ `enc_sets.nu`
$ `enc_source.nu`
$ `enc_look.nu`

// A picture on its way.
: E4Shot {
    i at  // its number in the film
    E4Source source
    ( Front i32 ) seen
    i kind  // H4_I, H4_P or H4_B; -1 as long as it is open
    b kept
    i back  // how far away its nearest reference before it is
    i ahead  // …and after it, 0 for none
}

// Pictures a run may be long.
: i E4_RUN 4

@ __en_sum E4Shot x i k i n → i {
    : b _there ( front_wait [i32] . x seen 1 )
    : ( FrontView i32 ) v ( front_view [i32] . x seen )
    ^ # i ( slice_at [i32] ( front_lane [i32] v 0 ) + * E4_SEEN n k )
}

// How the picture `x.back` before it is weighted. Chroma goes to and from 128
// as luma does to and from its end of the scale.
@ _e4_fade E4Shot x i n → E4Weight {
    : i at + E4_SUMS * 2 - . x back 1
    : i factor ( __en_sum x at n )
    ? == factor 0 { ^ ( _e4_no_weight ) } {}
    : i more ( __en_sum x + at 1 n )
    : i also - 128 * 2 factor
    ^ @ E4Weight { T 6 factor more factor also factor also }
}

// Whether nothing of a picture comes from the one before.
@ _e4_new_scene E4Shot x i n → b {
    : i alone ( __en_sum x E4_SUM_ALONE n )
    : i moved ( __en_sum x E4_SUM_BACK n )
    ^ & > * 100 moved * 72 alone > * 2 ( __en_sum x E4_SUM_NEW n ) n
}

// What a run of `len` pictures costs that begins behind the one at `from`.
@ __en_run ( Vec E4Shot ) line i from i len i n → f {
    : f last # f ( __en_sum ( vec_at [E4Shot] line + from len ) + E4_SUM_BACK - len 1 n )
    ? == len 1 { ^ last } {}
    // (a B picture is coarser: what is left of it takes fewer bits)
    : f less 0.8
    ? == len 2 { ^ + last * less # f ( __en_sum ( vec_at [E4Shot] line + from 1 ) E4_SUM_PAIR n ) } {}
    ? == len 3 {
        ^ + last * less # f + ( __en_sum ( vec_at [E4Shot] line + from 1 ) + E4_SUM_PAIR 2 n ) ( __en_sum ( vec_at [E4Shot] line + from 2 ) E4_SUM_PAIR n )
    } {}
    ^ + last * less # f + ( __en_sum ( vec_at [E4Shot] line + from 2 ) + E4_SUM_PAIR 1 n )
    + ( __en_sum ( vec_at [E4Shot] line + from 1 ) E4_SUM_PAIR n ) ( __en_sum ( vec_at [E4Shot] line + from 3 ) E4_SUM_PAIR n )
}

// How long the run behind the picture at `from` is best, with `left` more to
// go, 1 or more: the first run of the cheapest way to cut the next four.
@ _e4_run_length ( Vec E4Shot ) line i from i left i n → i {
    : i most ? < left E4_RUN left E4_RUN
    // the cheapest way to each picture from the end back: cost and first run
    : ( Vec f ) cost ( vec_zeroed [f] + E4_RUN 1 )
    : ( Vec i ) first ( vec_zeroed [i] + E4_RUN 1 )
    : ~ i at - most 1
    ~ >= at 0 {
        : ~ f best 1.0e30
        : ~ i len 1
        ~ <= + at len most {
            : f c + ( __en_run line + from at len n ) ( vec_at [f] cost + at len )
            ? < c best { = best c ( vec_put [i] first at len ) } {}
            = len + len 1
        }
        ( vec_put [f] cost at best )
        = at - at 1
    }
    ^ ( vec_at [i] first 0 )
}

// Say what the pictures of a run of `len` are.
@ _e4_name_run inout ( Vec E4Shot ) line i from i len → v {
    : i middle / len 2
    : ~ i k 1
    ~ <= k len {
        : b last == k len
        : b mid & == k middle > len 2
        : i back ? | last | mid < k middle k ? > len 2 - k middle k
        : i ahead ? last 0 ? | mid | > k middle < len 3 - len k - middle k
        : b _put ( vec_update [E4Shot] line + from k \ inout E4Shot x → v {
            = . x kind ? last H4_P H4_B
            = . x kept | last mid
            = . x back back
            = . x ahead ahead
        } )
        = k + k 1
    }
}

// ── What later pictures owe ─────────────────────────────────────────

// The numbers in `line` of the pictures from `from` to `to`, all named, in the
// order they are coded.
@ _e4_order ( Vec E4Shot ) line i from i to → ( Vec i ) {
    : ( Vec i ) out ( vec_new [i] )
    : ~ i at from
    ~ <= at to {
        : ~ i end at
        ~ & < end to == . ( vec_at [E4Shot] line end ) kind H4_B { = end + end 1 }
        ( vec_push [i] out end )
        : ~ i k at
        ~ < k end { ? . ( vec_at [E4Shot] line k ) kept { ( vec_push [i] out k ) } {} = k + k 1 }
        = k at
        ~ < k end { ? ! . ( vec_at [E4Shot] line k ) kept { ( vec_push [i] out k ) } {} = k + k 1 }
        = at + end 1
    }
    ^ out
}

// Give `amount` to the blocks of a picture that the one of macroblock (mx,
// my) moved by `mv` came from.
inline @ __en_give ( Slice f ) owed i w i h i mx i my i32 mv f amount → v {
    : i x + * 64 mx ( _h4_mv_x mv )
    : i y + * 64 my ( _h4_mv_y mv )
    : i bx >> x 6
    : i by >> y 6
    : f fx / # f & x 63 64.0
    : f fy / # f & y 63 64.0
    ( __en_add owed w h bx by * amount * - 1.0 fx - 1.0 fy )
    ( __en_add owed w h + bx 1 by * amount * fx - 1.0 fy )
    ( __en_add owed w h bx + by 1 * amount * - 1.0 fx fy )
    ( __en_add owed w h + bx 1 + by 1 * amount * fx fy )
}

inline @ __en_add ( Slice f ) owed i w i h i x i y f v → v {
    ? & & >= x 0 < x w & >= y 0 < y h { : i k + * y w x ( slice_put [f] owed k + ( slice_at [f] owed k ) v ) } {}
}

// What picture `x`, to which `own` is owed, owes in its turn to `before` and
// `after`.
simd @ __en_pass E4Shot x ( Slice f ) own ( Slice f ) before ( Slice f ) after i w i h → v {
    : i n * w h
    : b _a ( front_wait [i32] . x seen 1 )
    : ( FrontView i32 ) seen ( front_view [i32] . x seen )
    : ( FrontView i32 ) known ( front_view [i32] . . x source facts )
    : ( Slice i32 ) all ( front_lane [i32] seen 0 )
    : ( Slice i32 ) facts ( front_lane [i32] known 0 )
    : b two > . x ahead 0
    : ( Slice i32 ) mv0 ( slice_window [i32] all * * 2 - . x back 1 n n )
    : ( Slice i32 ) mv1 ( slice_window [i32] all * * 2 + E4_BACK ? two - . x ahead 1 0 n n )
    : i pair ? == . x ahead 2 ? == . x back 2 1 2 0
    : ( Slice i32 ) costs ( slice_window [i32] all * ? two + E4_SEEN_PAIRS pair + * 2 - . x back 1 1 n n )
    : ~ i k 0
    ~ < k n {
        : i alone # i ( slice_at [i32] facts + * E4_FACTS k E4_ALONE )
        : i word # i ( slice_at [i32] costs k )
        : i cost ? two >> word 2 word
        ? < cost alone {
            : i uses ? two & word 3 1
            : f own_worth / * # f alone # f # i ( slice_at [i32] facts + * E4_FACTS k E4_WEIGH ) 256.0
            : f amount / * + own_worth ( slice_at [f] own k ) # f - alone cost # f alone
            : f part ? == uses 3 * 0.5 amount amount
            : i mx % k w
            : i my / k w
            ? != 0 & uses 1 { ( __en_give before w h mx my ( slice_at [i32] mv0 k ) part ) } {}
            ? != 0 & uses 2 { ( __en_give after w h mx my ( slice_at [i32] mv1 k ) part ) } {}
        } {}
        = k + k 1
    }
}

// What is owed to each macroblock of the pictures from `from` to `to`, which
// are named: a run of numbers for each picture.
@ _e4_owed ( Vec E4Shot ) line i from i to i w i h → ( Vec f ) {
    : i n * w h
    : ( Vec f ) owed ( vec_zeroed [f] * n - + to 1 from )
    : ( Slice f ) all ( slice_from_vec [f] owed )
    : ( Vec f ) nobody ( vec_zeroed [f] n )
    : ( Vec i ) order ( _e4_order line from to )
    : ~ i k - ( vec_len [i] order ) 1
    ~ >= k 0 {
        : i at ( vec_at [i] order k )
        : E4Shot x ( vec_at [E4Shot] line at )
        ? != . x kind H4_I {
            // (what is coded already gets no more)
            : i before - - at . x back from
            ( __en_pass x ( slice_window [f] all * n - at from n ) ? >= before 0 ( slice_window [f] all * n before n ) ( slice_from_vec [f] nobody )
            ? > . x ahead 0 ( slice_window [f] all * n - + at . x ahead from n ) ( slice_from_vec [f] nobody ) w h )
        } {}
        = k - k 1
    }
    ^ owed
}

// The quantisers of a picture's macroblocks: `base`, moved by what goes on in
// each and by what is owed to it.
@ _e4_qps E4Shot x f base ( Slice f ) owed → ( Vec i32 ) {
    : b _there ( front_wait [i32] . . x source facts 1 )
    : ( FrontView i32 ) known ( front_view [i32] . . x source facts )
    : ( Slice i32 ) facts ( front_lane [i32] known 0 )
    : i n ( slice_len [f] owed )
    : ( Vec i32 ) out ( vec_with_cap [i32] n )
    : ~ i k 0
    ~ < k n {
        : f shift / # f # i ( slice_at [i32] facts + * E4_FACTS k E4_SHIFT ) 256.0
        : f own / * # f + 1 # i ( slice_at [i32] facts + * E4_FACTS k E4_ALONE ) # f # i ( slice_at [i32] facts + * E4_FACTS k E4_WEIGH ) 256.0
        : f more * E4_OWED_WORTH / ( log / + own ( slice_at [f] owed k ) own ) ( log 2.0 )
        : f q - + base shift more
        : i least ? < shift -5.0 E4_QP_EVEN E4_QP_LEAST
        ( vec_push [i32] out # i32 ? < q # f least least ? > q 51.0 51 # i + q 0.5 )
        = k + k 1
    }
    ^ out
}

// How much finer by each doubling of what a block is worth.
: f E4_OWED_WORTH 2.0

// No macroblock is quantised finer than this: from here on down it could take
// more bits than the standard allows one.
: i E4_QP_LEAST 11

// …but for one with next to nothing in it.
: i E4_QP_EVEN 2
