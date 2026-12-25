// packages/video/src/h264_cavlc.nu — transform coefficients in
// variable-length codes (ITU-T H.264, 9.2).
//
// The code tables are written out below as the standard prints them, one
// string of ones and zeros a code, and turned into lookups when a decoder
// starts. A coeff_token has at most three bits after its first one, so the
// zeros before that one and the three bits are an index into 128 places.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `h264_bits.nu`

: H4Vlc {
    ( Vec i ) token  // four tables of 128: length, + 256 · coefficients, + 65536 · trailing ones
    ( Vec i ) zeros  // total_zeros, fifteen tables of 512: length + 16 · zeros
    ( Vec i ) dc_zeros  // …of a 2 × 2 chroma DC block, three tables of 8
    ( Vec i ) runs  // run_before, seven tables of 8
}

// The same as views.
: H4Codes { ( Slice i ) token ( Slice i ) zeros ( Slice i ) dc_zeros ( Slice i ) runs }

@ _h4_codes H4Vlc t → H4Codes {
    ^ @ H4Codes { ( slice_from_vec [i] . t token ) ( slice_from_vec [i] . t zeros ) ( slice_from_vec [i] . t dc_zeros ) ( slice_from_vec [i] . t runs ) }
}

// ── Tables ──────────────────────────────────────────────────────────

// Table 9-5, by the number of coefficients and then of trailing ones: 0 0,
// 0 1, 1 1, 0 2, 1 2, 2 2, 0 3, 1 3, 2 3, 3 3, 0 4 …
@ __hc_token_codes i t → s {
    ? == t 0 {
        ^ `1 000101 01 00000111 000100 001 000000111 00000110 0000101 00011 0000000111 000000110 00000101 000011 00000000111 0000000110 000000101 0000100 0000000001111 00000000110 0000000101 00000100 0000000001011 0000000001110 00000000101 000000100 0000000001000 0000000001010 0000000001101 0000000100 00000000001111 00000000001110 0000000001001 00000000100 00000000001011 00000000001010 00000000001101 0000000001100 000000000001111 000000000001110 00000000001001 00000000001100 000000000001011 000000000001010 000000000001101 00000000001000 0000000000001111 000000000000001 000000000001001 000000000001100 0000000000001011 0000000000001110 0000000000001101 000000000001000 0000000000000111 0000000000001010 0000000000001001 0000000000001100 0000000000000100 0000000000000110 0000000000000101 0000000000001000`
    } {}
    ? == t 1 {
        ^ `11 001011 10 000111 00111 011 0000111 001010 001001 0101 00000111 000110 000101 0100 00000100 0000110 0000101 00110 000000111 00000110 00000101 001000 00000001111 000000110 000000101 000100 00000001011 00000001110 00000001101 0000100 000000001111 00000001010 00000001001 000000100 000000001011 000000001110 000000001101 00000001100 000000001000 000000001010 000000001001 00000001000 0000000001111 0000000001110 0000000001101 000000001100 0000000001011 0000000001010 0000000001001 0000000001100 0000000000111 00000000001011 0000000000110 0000000001000 00000000001001 00000000001000 00000000001010 0000000000001 00000000000111 00000000000110 00000000000101 00000000000100`
    } {}
    ? == t 2 {
        ^ `1111 001111 1110 001011 01111 1101 001000 01100 01110 1100 0001111 01010 01011 1011 0001011 01000 01001 1010 0001001 001110 001101 1001 0001000 001010 001001 1000 00001111 0001110 0001101 01101 00001011 00001110 0001010 001100 000001111 00001010 00001101 0001100 000001011 000001110 00001001 00001100 000001000 000001010 000001101 00001000 0000001101 000000111 000001001 000001100 0000001001 0000001100 0000001011 0000001010 0000000101 0000001000 0000000111 0000000110 0000000001 0000000100 0000000011 0000000010`
    } {}
    // a 2 x 2 chroma DC block: four coefficients at most
    ^ `01 000111 1 000100 000110 001 000011 0000011 0000010 000101 000010 00000011 00000010 0000000`
}

// Tables 9-7 and 9-8: total_zeros after 1 to 15 coefficients, from no zeros
// up.
@ __hc_zero_codes → s {
    ^ `1 011 010 0011 0010 00011 00010 000011 000010 0000011 0000010 00000011 00000010 000000011 000000010 000000001 | 111 110 101 100 011 0101 0100 0011 0010 00011 00010 000011 000010 000001 000000 | 0101 111 110 101 0100 0011 100 011 0010 00011 00010 000001 00001 000000 | 00011 111 0101 0100 110 101 100 0011 011 0010 00010 00001 00000 | 0101 0100 0011 111 110 101 100 011 0010 00001 0001 00000 | 000001 00001 111 110 101 100 011 010 0001 001 000000 | 000001 00001 101 100 011 11 010 0001 001 000000 | 000001 0001 00001 011 11 10 010 001 000000 | 000001 000000 0001 11 10 001 01 00001 | 00001 00000 001 11 10 01 0001 | 0000 0001 001 010 1 011 | 0000 0001 01 1 001 | 000 001 1 01 | 00 01 1 | 0 1`
}

// Table 9-9 (a), after 1 to 3 coefficients.
@ __hc_dc_zero_codes → s { ^ `1 01 001 000 | 1 01 00 | 1 0` }

// Table 9-10: run_before with 1 to 6 zeros left, and with more, where runs
// above 6 are one more zero bit each.
@ __hc_run_codes → s { ^ `1 0 | 1 01 00 | 11 10 01 00 | 11 10 01 001 000 | 11 10 011 010 001 000 | 11 000 001 011 010 101 100 | 111 110 101 100 011 010 001` }

// One code after another out of such a string: its bits, its length, and
// whether a new table begins before it.
: __HcCode { i bits i len b next i at }

@ __hc_read ( Slice u ) text i from → __HcCode {
    : ~ i p from
    : ~ b next F
    ~ | == 32 ( slice_byte text p ) == 124 ( slice_byte text p ) { ? == 124 ( slice_byte text p ) { = next T } {} = p + p 1 }
    : ~ i bits 0
    : ~ i len 0
    ~ & < p ( slice_len [u] text ) >= ( slice_byte text p ) 48 {
        = bits | << bits 1 - ( slice_byte text p ) 48
        = len + len 1
        = p + p 1
    }
    ^ @ __HcCode { bits len next p }
}

// Tables that are looked up by the next `width` bits: `per` places each.
@ __hc_direct s codes i tables i width → ( Vec i ) {
    : i per << 1 width
    : ( Vec i ) out ( vec_zeroed [i] * tables per )
    : ( Slice u ) text ( slice_of_str codes )
    : ~ i t 0
    : ~ i v 0
    : ~ i at 0
    ~ T {
        : __HcCode c ( __hc_read text at )
        ? == . c len 0 { ^ out } {}
        ? . c next { = t + t 1 = v 0 } {}
        = at . c at
        // every way the bits behind the code may go on
        : i free - width . c len
        : ~ i k 0
        ~ < k << 1 free {
            ( vec_put [i] out + * t per + << . c bits free k + . c len * 16 v )
            = k + k 1
        }
        = v + v 1
    }
    ^ out
}

@ _h4_vlc → H4Vlc {
    : ( Vec i ) token ( vec_zeroed [i] 512 )
    : ~ i t 0
    ~ < t 4 {
        : ( Slice u ) text ( slice_of_str ( __hc_token_codes t ) )
        : ~ i at 0
        : ~ i total 0
        : ~ i ones 0
        : ~ b more T
        ~ more {
            : __HcCode c ( __hc_read text at )
            = at . c at
            ? == . c len 0 { = more F } {
                : i entry + + . c len * 256 total * 65536 ones
                ? == . c bits 0 {
                    // the one code of nothing but zeros, of the chroma table
                    : ~ i z . c len
                    ~ < z 16 { : ~ i k 0 ~ < k 8 { ( vec_put [i] token + + * t 128 * z 8 k entry ) = k + k 1 } = z + z 1 }
                } {
                    : i high - 63 # i ( nurl_clz # u64 . c bits )
                    : i zeros - - . c len 1 high
                    : i rest - . c bits << 1 high
                    : i free - 3 high
                    : ~ i k 0
                    ~ < k << 1 free { ( vec_put [i] token + + * t 128 * zeros 8 + << rest free k entry ) = k + k 1 }
                }
                ? < ones ? < total 3 total 3 { = ones + ones 1 } { = total + total 1 = ones 0 }
            }
        }
        = t + t 1
    }
    ^ @ H4Vlc {
        token ( __hc_direct ( __hc_zero_codes ) 15 9 ) ( __hc_direct ( __hc_dc_zero_codes ) 3 3 ) ( __hc_direct ( __hc_run_codes ) 7 3 )
    }
}

// ── A block ─────────────────────────────────────────────────────────

// Read one block of at most `most` coefficients into `out`: the k-th in
// scanning order goes to place `scan[k]`, times `scale` there, rounded off by
// `shift` bits. `nc` is what the blocks beside it say of how many there will
// be, -1 for chroma DC. Answers how many there were, -1 for data that is
// none. `levels` is 16 words of room.
simd @ _h4_cavlc inout H4Bits b H4Codes t i nc i most ( Slice i ) scan ( Slice i32 ) scale i shift ( Slice i ) levels ( Slice i32 ) out → i {
    : ~ i total 0
    : ~ i ones 0
    ? >= nc 8 {
        : i v ( _h4_u b 6 )
        ? != v 3 { = total + 1 >> v 2 = ones & v 3 } {}
        ? > ones total { ^ -1 } {}
    } {
        : u64 w ( _h4_peek b )
        // one code is nothing but zeros, and more may follow it
        : i run ? == w # u64 0 15 # i ( nurl_clz w )
        : i zeros ? > run 15 15 run
        : i table ? < nc 0 3 ? < nc 2 0 ? < nc 4 1 2
        : i entry ( slice_at [i] . t token + + * table 128 * zeros 8 & # i >> w # u64 - 60 zeros 7 )
        ? == entry 0 { ^ -1 } {}
        = . b at + . b at & entry 255
        = total & >> entry 8 255
        = ones >> entry 16
    }
    ? == total 0 { ^ 0 } {}
    ? > total most { ^ -1 } {}
    // the coefficients, the last one first
    : ~ i k 0
    ~ < k ones { ( slice_put [i] levels k - 1 * 2 ( _h4_u b 1 ) ) = k + k 1 }
    : ~ i suffix ? & > total 10 < ones 3 1 0
    ~ < k total {
        : u64 w ( _h4_peek b )
        : i prefix ? == w # u64 0 64 # i ( nurl_clz w )
        ? > prefix 25 { ^ -1 } {}
        = . b at + + . b at prefix 1
        : i size ? & == prefix 14 == suffix 0 4 ? >= prefix 15 - prefix 3 suffix
        : ~ i code << ? < prefix 15 prefix 15 suffix
        ? > size 0 { = code + code ( _h4_u b size ) } {}
        ? & >= prefix 15 == suffix 0 { = code + code 15 } {}
        ? >= prefix 16 { = code + code - << 1 - prefix 3 4096 } {}
        ? & == k ones < ones 3 { = code + code 2 } {}
        : i level ? == 0 & code 1 >> + code 2 1 >> - - 0 code 1 1
        ( slice_put [i] levels k level )
        ? == suffix 0 { = suffix 1 } {}
        : i size_of ? < level 0 - 0 level level
        ? & > size_of << 3 - suffix 1 < suffix 6 { = suffix + suffix 1 } {}
        = k + k 1
    }
    // the zeros before them
    : ~ i left 0
    ? < total most {
        ? == most 4 {
            : i e ( slice_at [i] . t dc_zeros + * - total 1 8 # i >> ( _h4_peek b ) # u64 61 )
            = . b at + . b at & e 15
            = left >> e 4
        } {
            : i e ( slice_at [i] . t zeros + * - total 1 512 # i >> ( _h4_peek b ) # u64 55 )
            ? == e 0 { ^ -1 } {}
            = . b at + . b at & e 15
            = left >> e 4
        }
    } {}
    : ~ i place - + total left 1
    ? >= place most { ^ -1 } {}
    : i round << 1 - shift 1
    = k 0
    ~ < k total {
        : i to & ( slice_at [i] scan place ) 63
        ( slice_put [i32] out to # i32 >> + * ( slice_at [i] levels k ) # i ( slice_at [i32] scale to ) round shift )
        = k + k 1
        ? & > left 0 < k total {
            : u64 w ( _h4_peek b )
            : ~ i run 0
            : i top # i >> w # u64 61
            ? & > left 6 == top 0 {
                : i zeros ? == w # u64 0 64 # i ( nurl_clz w )
                ? > zeros 10 { ^ -1 } {}
                = run + zeros 4
                = . b at + + . b at zeros 1
            } {
                : i e ( slice_at [i] . t runs + * - ? > left 6 7 left 1 8 top )
                = run >> e 4
                = . b at + . b at & e 15
            }
            ? > run left { ^ -1 } {}
            = left - left run
            = place - place run
        } {}
        = place - place 1
    }
    ^ total
}
