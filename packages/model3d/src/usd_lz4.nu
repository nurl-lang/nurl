// model3d/usd_lz4.nu — how a crate file packs its tables and arrays: LZ4 blocks,
// and whole numbers as differences of one, two or four bytes each.
//
// Every call says how much is to come out. Nothing larger is made, and a block
// that gives less or more is damaged.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

// The longest run a byte of LZ4 can stand for.
: i LZ4_MOST 255

// What a copy may write past its end.
: i LZ4_SLOP 64

// One LZ4 block into `o` from byte `at0` on, LZ4_SLOP bytes short of its end at
// most; where it ended, -1 for a damaged one.
@ __lz4_block ( Slice u ) s ( Slice u ) o i at0 → i {
    : i n ( slice_len [u] s )
    : i cap - ( slice_len [u] o ) LZ4_SLOP
    : ~ i p 0
    : ~ i at at0
    ~ < p n {
        : i token ( slice_byte s p )
        = p + p 1
        : ~ i lit >> token 4
        ? == lit 15 {
            : ~ i x 255
            ~ & == x 255 < p n { = x ( slice_byte s p ) = p + p 1 = lit + lit x }
        } {}
        ? | > lit - n p > lit - cap at { ^ -1 } {}
        ? > lit 0 {
            ? & <= lit 16 <= + p 16 n { ( slice_put_v128 o at ( slice_v128 s p ) ) } {
                : i _c ( slice_copy [u] ( slice_window [u] o at lit ) ( slice_window [u] s p lit ) )
            }
            = p + p lit
            = at + at lit
        } {}
        // (the last sequence has no match)
        ? >= p n { ^ at } {}
        ? > + p 2 n { ^ -1 } {}
        : i back ( slice_u16_le s p )
        = p + p 2
        : ~ i len + 4 & token 15
        ? == len 19 {
            : ~ i x 255
            ~ & == x 255 < p n { = x ( slice_byte s p ) = p + p 1 = len + len x }
        } {}
        ? | | == back 0 > back - at at0 > len - cap at { ^ -1 } {}
        ( slice_copy_back o at len back )
        = at + at len
    }
    ^ at
}

// The bytes of a packed run (a count of blocks, then the blocks), `size` of
// them; empty for a damaged one, or where `size` is more than it could hold.
@ us_unpack ( Slice u ) s i size → ( Vec u ) {
    : ( Vec u ) none ( vec_new [u] )
    : i n ( slice_len [u] s )
    ? | | < n 1 < size 0 > size * LZ4_MOST n { ^ none } {}
    : ( Vec u ) out ( __unpack_upto s size )
    ^ ? == ( vec_len [u] out ) size out none
}

// How long the run of numbers may be once the LZ4 is off: the common
// difference, two bits a number, and the numbers.
@ __coded_most i n i width → i { ^ + + width / + * 2 n 7 8 * n width }

// LZ4 off a run whose length is not told: at most `most` bytes.
@ __unpack_upto ( Slice u ) s i most → ( Vec u ) {
    : ( Vec u ) none ( vec_new [u] )
    : i n ( slice_len [u] s )
    ? < n 1 { ^ none } {}
    : i cap ? < most * LZ4_MOST n most * LZ4_MOST n
    // bounded: one table at a time, and no more than 255 bytes for each that is packed
    : ( Vec u ) out ( vec_zeroed [u] + cap LZ4_SLOP )
    : ( Slice u ) o ( slice_from_vec [u] out )
    : i blocks ( slice_byte s 0 )
    : ~ i at 0
    ? == blocks 0 { = at ( __lz4_block ( slice_window [u] s 1 - n 1 ) o 0 ) } {
        : ~ i p 1
        : ~ i k 0
        ~ < k blocks {
            ? > + p 4 n { ^ none } {}
            : i len ( slice_u32_le s p )
            = p + p 4
            ? > len - n p { ^ none } {}
            = at ( __lz4_block ( slice_window [u] s p len ) o at )
            ? < at 0 { ^ none } {}
            = p + p len
            = k + k 1
        }
    }
    ? < at 0 { ^ none } {}
    : b _t ( vec_truncate [u] out at )
    ^ out
}

// `n` whole numbers of `width` (4 or 8) bytes; empty when damaged. Two bits say
// for each how its difference from the one before is written: the common one,
// or a quarter, a half, all of the width (for 8 bytes: 2, 4, 8).
@ us_unpack_ints ( Slice u ) s i n i width → ( Vec i ) {
    : ( Vec i ) none ( vec_new [i] )
    // (a packed byte gives at most 255, each of four numbers)
    ? | < n 1 > n * 1020 ( slice_len [u] s ) { ^ none } {}
    : ( Vec u ) raw ( __unpack_upto s ( __coded_most n width ) )
    : ( Slice u ) b ( slice_from_vec [u] raw )
    : i len ( slice_len [u] b )
    : i codes + width / + * 2 n 7 8
    ? < len codes { ^ none } {}
    : i common ? == width 4 >> << ( slice_u32_le b 0 ) 32 32 ( slice_u64_le b 0 )
    // bounded: one table at a time, and no more than 1020 numbers for each packed byte
    : ( Vec i ) out ( vec_zeroed [i] n )
    : ( Slice i ) o ( slice_from_vec [i] out )
    : i small / width 4
    : ~ i p codes
    : ~ i x 0
    : ~ i k 0
    ~ < k n {
        : i c & >> ( slice_byte b + width >> k 2 ) * 2 & k 3 3
        ? == c 0 { = x + x common } {
            : i w ? == c 1 small ? == c 2 * 2 small * 4 small
            ? > w - len p { ^ none } {}
            = x + x ?? w {
                1 → >> << ( slice_byte b p ) 56 56
                2 → >> << ( slice_u16_le b p ) 48 48
                4 → >> << ( slice_u32_le b p ) 32 32
                _ → ( slice_u64_le b p )
            }
            = p + p w
        }
        ? == width 4 { = x >> << x 32 32 } {}
        ( slice_put [i] o k x )
        = k + k 1
    }
    ^ out
}
