// packages/video/src/enc_pen.nu — context-adaptive binary arithmetic coding,
// the writing side (ITU-T H.264, 9.3.4).
//
// The mirror of h264_cabac.nu, with its tables: a pen writes the decisions a
// reader takes. One that is `dry` writes nothing and adds up what the
// decisions would take, in parts of a bit, while its contexts learn as they
// would: so every element has one function, for writing it and for weighing
// it.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/float.nu`
$ `h264_cabac.nu`

// So many parts of a bit in a price.
: i E4_BIT 256

: E4Pen {
    ( Slice u ) out  // the slice's bytes so far, and room for more
    ( Slice u ) state  // of each context, as in H4Cabac; 1024 long
    ( Slice u ) tables  // _h4_cabac_tables
    ( Slice i32 ) price  // _e4_prices
    i pos  // bytes written
    i low
    i range
    i queue  // bits of `low` that make up more than a byte, less 9
    i held  // bytes of ones behind `pos` that a carry may still turn
    b dry
    i spent  // by a dry one
}

// What a decision takes, by the context's byte with the lowest bit set when
// the decision is the less likely one.
@ _e4_prices → ( Vec i32 ) {
    : ( Vec i32 ) out ( vec_with_cap [i32] 256 )
    : ~ f p 0.5
    : f step ( pow / 0.01875 0.5 / 1.0 63.0 )
    : ~ i k 0
    ~ < k 128 {
        : f bit # f E4_BIT
        ( vec_push [i32] out # i32 # i + 0.5 * bit / ( log - 1.0 p ) ( log 0.5 ) )
        ( vec_push [i32] out # i32 # i + 0.5 * bit / ( log p ) ( log 0.5 ) )
        ? < k 62 { = p * p step } {}
        = k + k 1
    }
    ^ out
}

@ _e4_pen ( Slice u ) out i pos ( Slice u ) state ( Slice u ) tables ( Slice i32 ) price → E4Pen {
    ^ @ E4Pen { out ( slice_prefix [u] state 1024 ) ( slice_prefix [u] tables 1024 ) ( slice_prefix [i32] price 256 ) pos 0 510 -9 0 F 0 }
}

// The byte that is complete goes out; one of all ones waits, for the next may
// carry into it.
@ __ep_byte inout E4Pen p → v {
    : i more . p queue
    : i whole >> . p low + more 10
    = . p low & . p low - << 1024 more 1
    = . p queue - more 8
    ? == & whole 255 255 { = . p held + . p held 1 ^ } {}
    : i carry >> whole 8
    ? > . p pos 0 { ( slice_put [u] . p out - . p pos 1 # u + # i ( slice_at [u] . p out - . p pos 1 ) carry ) } {}
    ~ > . p held 0 {
        ( slice_put [u] . p out . p pos # u - carry 1 )
        = . p pos + . p pos 1
        = . p held - . p held 1
    }
    ( slice_put [u] . p out . p pos # u whole )
    = . p pos + . p pos 1
}

inline @ __ep_shift inout E4Pen p i n → v {
    = . p low << . p low n
    = . p queue + . p queue n
    ? >= . p queue 0 { ( __ep_byte p ) } {}
}

// The decision `bit`, 0 or 1, with context `k`.
inline @ _e4_bin inout E4Pen p i k i bit → v {
    : i at & k 1023
    : i s # i ( slice_at [u] . p state at )
    : i odd & ^^ s bit 1
    ( slice_put [u] . p state at ( slice_at [u] . p tables + H4_AFTER ^^ s - 0 odd ) )
    ? . p dry { = . p spent + . p spent # i ( slice_at [i32] . p price & ^^ s bit 255 ) ^ } {}
    : i less # i ( slice_at [u] . p tables + * 2 & . p range 192 s )
    : i most - . p range less
    ? != odd 0 { = . p low + . p low most = . p range less } { = . p range most }
    : i n & - ( nurl_clz # u64 | . p range 1 ) 55 63
    = . p range << . p range n
    ( __ep_shift p n )
}

// The lowest `n` bits of `v`, highest first, as likely 0 as 1.
@ _e4_plain inout E4Pen p i v i n → v {
    ? . p dry { = . p spent + . p spent * n E4_BIT ^ } {}
    : ~ i k n
    ~ > k 0 {
        = k - k 1
        = . p low + << . p low 1 & . p range - 0 & >> v k 1
        = . p queue + . p queue 1
        ? >= . p queue 0 { ( __ep_byte p ) } {}
    }
}

// That the slice goes on, or that no raw samples follow.
@ _e4_not_final inout E4Pen p → v {
    ? . p dry { ^ } {}
    = . p range - . p range 2
    ? < . p range 256 { = . p range << . p range 1 ( __ep_shift p 1 ) } {}
}

// That it ends: everything goes out, the stop bit last. Answers the length.
@ _e4_final inout E4Pen p → i {
    = . p low | + . p low - . p range 2 1
    = . p low << . p low 9
    = . p queue + . p queue 9
    ~ >= . p queue 0 { ( __ep_byte p ) }
    ~ < . p queue 0 { = . p low << . p low 1 = . p queue + . p queue 1 }
    ( __ep_byte p )
    ~ > . p held 0 {
        ( slice_put [u] . p out . p pos # u 255 )
        = . p pos + . p pos 1
        = . p held - . p held 1
    }
    ^ . p pos
}
