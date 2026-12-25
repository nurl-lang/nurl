// packages/video/src/h264_bits.nu — the bits of an H.264 NAL unit.
//
// Numbers in ITU-T H.264 are runs of bits, highest first: fixed ones (u),
// and Exp-Golomb ones that say their own length (ue, se). Before they were
// stored a byte 3 was put in wherever two zero bytes would have been
// followed by one below 4, so that no start code shows up inside; it is
// taken out again first.
//
// Reading past the end gives zeros. The position goes on counting, so one
// check after a piece of syntax tells whether it was all there.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`

// Zero bytes behind the data, so that a read of eight bytes at its last one
// is still a read of the buffer.
: i H4_PAD 16

: H4Bits {
    ( Slice u ) data  // H4_PAD bytes longer than what it holds
    i at  // the next bit
    i end  // the first bit past the data
}

// The payload `src` with the stuffed bytes taken out, into `out`, which
// grows as needed and is kept from one NAL unit to the next.
@ _h4_unstuff ( Slice u ) src ( Vec u ) out → i {
    : i n ( slice_len [u] src )
    ( vec_clear [u] out )
    ( vec_reserve [u] out + n H4_PAD )
    : ~ i from 0
    : ~ i at 0
    : ~ b more T
    ~ more {
        // 0 0 3: the third byte of any such run is not data
        : i hit ( _h4_find_stuffed src at )
        ? < hit 0 {
            ( bytes_extend_slice out ( slice_window [u] src from - n from ) )
            = more F
        } {
            ( bytes_extend_slice out ( slice_window [u] src from - + hit 2 from ) )
            = from + hit 3
            = at from
        }
    }
    : i len ( vec_len [u] out )
    : ~ i k 0
    ~ < k H4_PAD { ( vec_push [u] out # u 0 ) = k + k 1 }
    ^ len
}

// Where the next 0 0 3 begins, -1 for nowhere.
@ _h4_find_stuffed ( Slice u ) d i from → i {
    : i n ( slice_len [u] d )
    : ~ i p + from 2
    ~ < p n {
        // Of three bytes in a row the last one alone rules out most places.
        : i c ( slice_byte d p )
        ? > c 3 { = p + p 3 } {
            ? == c 3 {
                ? & == 0 ( slice_byte d - p 1 ) == 0 ( slice_byte d - p 2 ) { ^ - p 2 } {}
                = p + p 3
            } { = p + p 1 }
        }
    }
    ^ -1
}

// `len` bytes of `data`, which has H4_PAD more. Trailing zero bytes and the
// stop bit are not data.
@ _h4_bits ( Slice u ) data i len → H4Bits {
    : ~ i n len
    ~ & > n 0 == 0 ( slice_byte data - n 1 ) { = n - n 1 }
    ? == n 0 { ^ @ H4Bits { data 0 0 } } {}
    : i last ( slice_byte data - n 1 )
    ^ @ H4Bits { data 0 - - * n 8 1 # i ( nurl_ctz # u64 last ) }
}

// The 64 bits from the byte the position is in, the next bit on top after a
// shift by what is behind it in that byte: 57 good ones.
inline @ _h4_peek H4Bits b → u64 {
    : i byte >> . b at 3
    : i last - ( slice_len [u] . b data ) 8
    ? > byte last { ^ # u64 0 } {}
    ^ << ( nurl_bswap64 # u64 ( slice_u64_le . b data byte ) ) # u64 & . b at 7
}

// The next n bits, 1 to 32.
inline @ _h4_u inout H4Bits b i n → i {
    : u64 w ( _h4_peek b )
    = . b at + . b at n
    ^ # i >> w # u64 - 64 n
}

inline @ _h4_flag inout H4Bits b → b { ^ != 0 ( _h4_u b 1 ) }

// Exp-Golomb: as many zeros as bits follow the first one. More than 32 zeros
// is no number; it reads as 2^32 - 1, which no syntax element may be.
@ _h4_ue inout H4Bits b → i {
    : u64 w ( _h4_peek b )
    : i zeros ? == w # u64 0 64 # i ( nurl_clz w )
    ? > zeros 31 { = . b at + . b at 64 ^ 4294967295 } {}
    ? <= zeros 28 {
        = . b at + . b at + * zeros 2 1
        ^ - # i >> w # u64 - 63 * zeros 2 1
    } {}
    = . b at + . b at + zeros 1
    : i rest ( _h4_u b zeros )
    ^ + - << 1 zeros 1 rest
}

@ _h4_se inout H4Bits b → i {
    : i k ( _h4_ue b )
    ^ ? == 0 & k 1 - 0 >> k 1 >> + k 1 1
}

// Whether anything but the stop bit is left.
inline @ _h4_more H4Bits b → b { ^ < . b at . b end }

@ _h4_short H4Bits b → b { ^ > . b at . b end }
