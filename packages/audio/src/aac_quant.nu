// packages/audio/src/aac_quant.nu — a spectrum as whole numbers: the step of
// each band, so that its noise stays below its threshold, and the books its
// numbers are written in.
//
// A line x becomes ( |x| / step )^(3/4) rounded, and comes out of the decoder
// as that number to the power of 4/3 times the step. A step is 2^(1/4) to the
// power of its scalefactor less 100.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/float.nu`
$ `aac_books.nu`

// How the lines of a block are cut into bands. Short blocks that sound alike
// are one group: a band holds the same lines of all of them, side by side.
: AacCut {
    i kind  // AAC_LONG …
    ( Vec i ) groups  // how many blocks each has
    i each  // bands of a group
    i n  // …and of all
    ( Vec i ) at  // where each begins, and the end of the last
}

: i __AQ_BANDS 64

: i __AQ_STEPS 256

// The largest number there is.
: i __AQ_MOST 8191

// What stays the same.
: AacSteps {
    ( Vec f ) step  // by scalefactor
    ( Vec f ) shrink  // its power of -3/4
    ( Vec f ) grown  // whole numbers to the power of 4/3
}

@ _aac_steps → AacSteps {
    : ( Vec f ) step ( vec_new [f] )
    : ( Vec f ) shrink ( vec_new [f] )
    : ( Vec f ) grown ( vec_new [f] )
    : ~ i k 0
    ~ < k __AQ_STEPS {
        ( vec_push [f] step ( pow 2.0 / # f - k 100 4.0 ) )
        ( vec_push [f] shrink ( pow 2.0 / * -3.0 # f - k 100 16.0 ) )
        = k + k 1
    }
    = k 0
    ~ <= k __AQ_MOST { ( vec_push [f] grown ( pow # f k / 4.0 3.0 ) ) = k + k 1 }
    ^ @ AacSteps { step shrink grown }
}

// One channel's spectrum on its way into bits.
: AacPart {
    ( Vec f ) x  // its lines, band after band
    ( Vec f ) root  // |x|^(3/4)
    ( Vec f ) energy  // of each band
    ( Vec f ) mask  // the noise it may have
    ( Vec f ) mask4  // the fourth root of that
    ( Vec f ) form  // how fast noise grows with the step: log2( 6.75 / Σ √|x| )
    ( Vec i ) least  // the smallest scalefactor whose numbers are not too large
    ( Vec i32 ) q
    // what is known of a band at a scalefactor: at 256 · band + scalefactor
    // the noise, and twelve costs; as far as `when` is the one number
    // in `now`
    ( Vec f ) noise
    ( Vec i32 ) cost
    ( Vec i32 ) when
    ( Vec i ) now
    // what was chosen
    ( Vec i ) scale
    ( Vec i ) book  // 0: the band is silent
}

@ _aac_part → AacPart {
    : i all * __AQ_BANDS __AQ_STEPS
    ^ @ AacPart {
        ( vec_zeroed [f] 1024 ) ( vec_zeroed [f] 1024 )
        ( vec_zeroed [f] __AQ_BANDS ) ( vec_zeroed [f] __AQ_BANDS ) ( vec_zeroed [f] __AQ_BANDS ) ( vec_zeroed [f] __AQ_BANDS ) ( vec_zeroed [i] __AQ_BANDS )
        ( vec_zeroed [i32] 1024 )
        ( vec_zeroed [f] all ) ( vec_zeroed [i32] * 12 all ) ( vec_zeroed [i32] all ) ( vec_zeroed [i] 1 )
        ( vec_zeroed [i] __AQ_BANDS ) ( vec_zeroed [i] __AQ_BANDS )
    }
}

// Its lines, energies and masks are there: work out the rest. Answers how much
// there is to say of it, in bits, as far as that can be told beforehand.
@ _aac_ready AacPart p AacCut c AacSteps s → f {
    ( vec_put [i] . p now 0 + 1 ( vec_at [i] . p now 0 ) )
    : ( Slice f ) x ( slice_from_vec [f] . p x )
    : ( Slice f ) root ( slice_from_vec [f] . p root )
    : ~ f entropy 0.0
    : ~ i b 0
    ~ < b . c n {
        : i from ( vec_at [i] . c at b )
        : i to ( vec_at [i] . c at + b 1 )
        : ~ f most 0.0
        : ~ f sum 0.0
        : ~ i k from
        ~ < k to {
            : f a ( fabs ( slice_at [f] x k ) )
            : f r ( sqrt a )
            ( slice_put [f] root k ( sqrt * a r ) )
            = sum + sum r
            ? > a most { = most a } {}
            = k + k 1
        }
        : f energy ( vec_at [f] . p energy b )
        : f mask ( vec_at [f] . p mask b )
        ( vec_put [f] . p mask4 b ( sqrt ( sqrt mask ) ) )
        ( vec_put [f] . p form b ? > sum 0.0 ( log2 / 6.75 sum ) 0.0 )
        : ~ i least 0
        // (8191^(4/3) steps are 2^17.333)
        ? > most 0.0 { = least + 101 # i ( floor * 4.0 - ( log2 most ) 17.333 ) } {}
        ( vec_put [i] . p least b ? < least 0 0 least )
        ? > energy mask {
            : f lines / sum ( sqrt ( sqrt / energy # f - to from ) )
            : f ratio ( log2 / energy mask )
            = entropy + entropy * lines ? > ratio 3.0 ratio + 1.3219 * 0.55937 ratio
        } {}
        = b + b 1
    }
    ^ entropy
}

// The band `b` in whole numbers, at a scalefactor. Answers the largest.
@ __aq_round AacPart p AacSteps s i from i to i scale → i {
    : ( Slice f ) root ( slice_window [f] ( slice_from_vec [f] . p root ) from - to from )
    : ( Slice f ) x ( slice_window [f] ( slice_from_vec [f] . p x ) from - to from )
    : ( Slice i32 ) q ( slice_window [i32] ( slice_from_vec [i32] . p q ) from - to from )
    : f shrink ( vec_at [f] . s shrink scale )
    : ~ i most 0
    : ~ i k 0
    ~ < k - to from {
        : f v + * ( slice_at [f] root k ) shrink 0.35
        : i n ? < v 8191.0 # i v __AQ_MOST
        ? > n most { = most n } {}
        ( slice_put [i32] q k # i32 ? < ( slice_at [f] x k ) 0.0 - 0 n n )
        = k + k 1
    }
    ^ most
}

// See to it that the noise and the costs of the band at that scalefactor are
// known. Answers their place.
@ __aq_know AacPart p AacCut c AacBooks t AacSteps s i b i scale → i {
    : i at + * __AQ_STEPS b scale
    : i32 now # i32 ( vec_at [i] . p now 0 )
    ? == ( vec_at [i32] . p when at ) now { ^ at } {}
    ( vec_put [i32] . p when at now )
    : i from ( vec_at [i] . c at b )
    : i to ( vec_at [i] . c at + b 1 )
    : i most ( __aq_round p s from to scale )
    : ( Slice i32 ) q ( slice_window [i32] ( slice_from_vec [i32] . p q ) from - to from )
    ( _aac_cost t q most ( slice_window [i32] ( slice_from_vec [i32] . p cost ) * 12 at 12 ) )
    ? == most 0 { ( vec_put [f] . p noise at ( vec_at [f] . p energy b ) ) ^ at } {}
    : ( Slice f ) x ( slice_window [f] ( slice_from_vec [f] . p x ) from - to from )
    : ( Slice f ) grown ( slice_from_vec [f] . s grown )
    : f step ( vec_at [f] . s step scale )
    : ~ f noise 0.0
    : ~ i k 0
    ~ < k - to from {
        : f d - ( fabs ( slice_at [f] x k ) ) * step ( slice_at [f] grown ( _aac_size # i ( slice_at [i32] q k ) ) )
        = noise + noise * d d
        = k + k 1
    }
    ( vec_put [f] . p noise at noise )
    ^ at
}

@ __aq_cheapest AacPart p i at → i {
    : ( Slice i32 ) cost ( slice_window [i32] ( slice_from_vec [i32] . p cost ) * 12 at 12 )
    : ~ i best AAC_NEVER
    : ~ i k 0
    ~ < k 12 { : i one # i ( slice_at [i32] cost k ) ? < one best { = best one } {} = k + k 1 }
    ^ best
}

// The largest step whose noise stays below `most`, near the one that is to be
// expected; of a band.
@ __aq_scale AacPart p AacCut c AacBooks t AacSteps s i b f most → i {
    : i least ( vec_at [i] . p least b )
    : f guess + 100.0 * 2.6666667 + ( log2 most ) ( vec_at [f] . p form b )
    : ~ i scale ? < guess 0.0 0 ? > guess 255.0 255 # i guess
    ? < scale least { = scale least } {}
    : ~ i tries 0
    ? > ( vec_at [f] . p noise ( __aq_know p c t s b scale ) ) most {
        ~ & & < tries 5 > scale least > ( vec_at [f] . p noise ( __aq_know p c t s b scale ) ) most { = scale - scale 1 = tries + tries 1 }
    } {
        ~ & & < tries 3 < scale 255 <= ( vec_at [f] . p noise ( __aq_know p c t s b + scale 1 ) ) most { = scale + scale 1 = tries + tries 1 }
    }
    ^ scale
}

// How well it has to be: `ease` below 0 asks for less noise than the masks
// allow, a factor of 2 for each 1; above 0 allows more, the same loudness in
// every band; and beyond AAC_EASE_CUT bands are silenced, the highest first.
: f AAC_EASE_LEAST -7.0

: f AAC_EASE_CUT 20.0

: f AAC_EASE_MOST 30.0

@ __aq_allowed AacPart p AacCut c i b f ease f lift → f {
    : f mask ( vec_at [f] . p mask b )
    ? <= ease 0.0 { ^ * mask ( float_exp * 0.6931471805599453 ease ) } {}
    : f r + ( vec_at [f] . p mask4 b ) lift
    : f more * * r r * r r
    // so much is left of a band as long as that is possible at all
    : f most * 0.7 ( vec_at [f] . p energy b )
    ^ ? < more most more ? < mask most most mask
}

// Choose the steps and the books for that. Answers the bits it takes, but for
// what does not depend on it.
@ _aac_fit AacPart p AacCut c AacBooks t AacSteps s f ease → i {
    : ( Slice i ) scales ( slice_from_vec [i] . p scale )
    : ( Slice i ) books ( slice_from_vec [i] . p book )
    : i kept ? <= ease AAC_EASE_CUT . c each # i * # f . c each / - AAC_EASE_MOST ease - AAC_EASE_MOST AAC_EASE_CUT
    : f lift ? <= ease 0.0 0.0 * 0.02 - ( float_exp * 0.6931471805599453 ease ) 1.0
    : ~ i highest -1
    : ~ i b 0
    ~ < b . c n {
        : f most ( __aq_allowed p c b ease lift )
        ( slice_put [i] scales b -1 )
        ? & < % b . c each kept > ( vec_at [f] . p energy b ) most {
            : i scale ( __aq_scale p c t s b most )
            // (all of it may still be rounded off)
            ? > ( __aq_cheapest p + * __AQ_STEPS b scale ) 0 {
                ( slice_put [i] scales b scale )
                ? > scale highest { = highest scale } {}
            } {}
        } {}
        = b + b 1
    }
    // two of them are 60 apart at most
    = b 0
    ~ < b . c n {
        : i scale ( slice_at [i] scales b )
        ? & >= scale 0 < scale - highest 60 { ( slice_put [i] scales b - highest 60 ) } {}
        = b + b 1
    }
    ^ + ( __aq_even p c t s scales ) ( __aq_books p c scales books )
}

inline @ __aq_apart AacBooks t i from i to → i { ^ & ( vec_at [i] . t scale + 60 ? < from 0 0 - to from ) 31 }

// Where the step of the band before, or of the one behind, is smaller and costs
// less all in all, take that one. Answers what it takes to say the steps.
@ __aq_even AacPart p AacCut c AacBooks t AacSteps s ( Slice i ) scales → i {
    : ~ i bits 0
    : ~ i before -1
    : ~ i b 0
    ~ < b . c n {
        : i scale ( slice_at [i] scales b )
        ? >= scale 0 {
            : ~ i next + b 1
            ~ & < next . c n < ( slice_at [i] scales next ) 0 { = next + next 1 }
            : i behind ? < next . c n ( slice_at [i] scales next ) -1
            : ~ i best scale
            : ~ i least AAC_NEVER
            : ~ i way 0
            ~ < way 3 {
                : i one ? == way 0 scale ? == way 1 before behind
                ? & & >= one ( vec_at [i] . p least b ) <= one scale | == way 0 >= one - scale 6 {
                    : i spectrum ( __aq_cheapest p ( __aq_know p c t s b one ) )
                    : i sum + + spectrum ( __aq_apart t before one ) ? < behind 0 0 ( __aq_apart t one behind )
                    ? & > spectrum 0 < sum least { = least sum = best one } {}
                } {}
                = way + way 1
            }
            // (a step made larger above may have rounded all of the band off)
            ? == least AAC_NEVER { ( slice_put [i] scales b -1 ) } {
                ( slice_put [i] scales b best )
                = bits + bits ( __aq_apart t before best )
                = before best
            }
        } {}
        = b + b 1
    }
    ^ bits
}

// The books: neighbours in one book are a section, and each section costs a
// few bits. Goes through the bands of a group and keeps, for each book, the
// cheapest way there.
@ __aq_books AacPart p AacCut c ( Slice i ) scales ( Slice i ) books → i {
    : i head ? == . c kind 2 7 9
    : i run ? == . c kind 2 7 31
    : i more ? == . c kind 2 3 5
    : ( Vec i ) sums ( vec_zeroed [i] 12 )
    : ( Vec i ) from ( vec_zeroed [i] * 12 __AQ_BANDS )
    : ( Slice i ) sum ( slice_from_vec [i] sums )
    : ( Slice i ) back ( slice_from_vec [i] from )
    : ( Slice i32 ) all ( slice_from_vec [i32] . p cost )
    : ~ i bits 0
    : ~ i first 0
    ~ < first . c n {
        : ~ i least 0
        : ~ i cheapest 0
        : ~ i j 0
        ~ < j . c each {
            : i b + first j
            : i scale ( slice_at [i] scales b )
            : ~ i next AAC_NEVER
            : ~ i choice 0
            : ~ i k 0
            ~ < k 12 {
                : i own ? < scale 0 ? == k 0 0 AAC_NEVER ? == k 0 AAC_NEVER # i ( slice_at [i32] all + * 12 + * __AQ_STEPS b scale k )
                // on in the same book, or from the best one into a new section
                : i stay ? == j 0 AAC_NEVER ( slice_at [i] sum k )
                : i turn + least head
                : i whole + own ? <= stay turn stay turn
                ( slice_put [i] back + * 12 b k ? <= stay turn k cheapest )
                ( slice_put [i] sum k ? > whole AAC_NEVER AAC_NEVER whole )
                ? < whole next { = next whole = choice k } {}
                = k + k 1
            }
            = least next
            = cheapest choice
            = j + j 1
        }
        = bits + bits least
        : ~ i book cheapest
        = j - . c each 1
        : ~ i long 0
        ~ >= j 0 {
            ( slice_put [i] books + first j book )
            : i before ( slice_at [i] back + * 12 + first j book )
            = long + long 1
            // a long section says its length in several pieces
            ? | == j 0 != before book { = bits + bits * more / long run = long 0 } {}
            = book before
            = j - j 1
        }
        = first + first . c each
    }
    ^ bits
}

// What kind of block it is and how it is cut. The window is a sine.
@ _aac_say_cut inout AacBits o AacCut c → v {
    ( _aac_put o . c kind 3 )
    ( _aac_put o 0 1 )
    ? != . c kind 2 { ( _aac_put o . c each 6 ) ( _aac_put o 0 1 ) ^ } {}
    ( _aac_put o . c each 4 )
    // a bit for each block but the first: whether it goes with the one before
    : ~ i g 0
    ~ < g ( vec_len [i] . c groups ) {
        ? > g 0 { ( _aac_put o 0 1 ) } {}
        : ~ i k 1
        ~ < k ( vec_at [i] . c groups g ) { ( _aac_put o 1 1 ) = k + k 1 }
        = g + g 1
    }
}

// Write a channel as _aac_fit left it: its steps, books and numbers. `alone`: it
// says itself how it is cut.
@ _aac_write_part inout AacBits o AacPart p AacCut c AacBooks t AacSteps s b alone → v {
    : ( Slice i ) books ( slice_from_vec [i] . p book )
    : ( Slice i ) scales ( slice_from_vec [i] . p scale )
    : ~ i first 0
    ~ & < first . c n == 0 ( slice_at [i] books first ) { = first + first 1 }
    : ~ i before ? < first . c n ( slice_at [i] scales first ) 100
    ( _aac_put o before 8 )
    ? alone { ( _aac_say_cut o c ) } {}
    : i more ? == . c kind 2 3 5
    : i run - << 1 more 1
    : ~ i b 0
    ~ < b . c n {
        : i book ( slice_at [i] books b )
        : i end * . c each + 1 / b . c each
        : ~ i long 0
        ~ & < b end == book ( slice_at [i] books b ) { = b + b 1 = long + long 1 }
        ( _aac_put o book 4 )
        ~ >= long run { ( _aac_put o run more ) = long - long run }
        ( _aac_put o long more )
    }
    = b 0
    ~ < b . c n {
        ? > ( slice_at [i] books b ) 0 {
            : i scale ( slice_at [i] scales b )
            : i w ( vec_at [i] . t scale + 60 - scale before )
            ( _aac_put o >> w 5 & w 31 )
            = before scale
        } {}
        = b + b 1
    }
    // no pulses, no shaping of noise in time, no gain control
    ( _aac_put o 0 3 )
    = b 0
    ~ < b . c n {
        : i book ( slice_at [i] books b )
        ? > book 0 {
            : i from ( vec_at [i] . c at b )
            : i to ( vec_at [i] . c at + b 1 )
            : i _most ( __aq_round p s from to ( slice_at [i] scales b ) )
            ( _aac_write o t book ( slice_window [i32] ( slice_from_vec [i32] . p q ) from - to from ) )
        } {}
        = b + b 1
    }
}
