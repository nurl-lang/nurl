// The v256 primitives on 8-, 16- and 32-bit lanes against the same worked out
// one lane at a time (AGORA-2002). Random vectors with the ends of each range
// mixed in; the primitives are in a `simd` function, so that every CPU level has
// its own code for them.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

// xorshift: the same numbers on every run
@ next inout i s → i {
    = s ^^ s << s 13
    = s ^^ s & >> s 7 144115188075855871
    = s ^^ s << s 17
    ^ s
}

@ fill ( Slice u ) v inout i seed → v {
    : ~ i k 0
    ~ < k ( slice_len [u] v ) {
        : i r & ( next seed ) 1023
        // one in four is an end of the range of a byte
        ( slice_put [u] v k # u ? < r 768 r ? < r 832 0 ? < r 896 255 ? < r 960 127 128 )
        = k + k 1
    }
}

@ s16_of ( Slice u ) v i k → i { ^ - ^^ ( slice_u16_le v * 2 k ) 32768 32768 }

@ s32_of ( Slice u ) v i k → i { ^ - ^^ ( slice_u32_le v * 4 k ) 2147483648 2147483648 }

@ hold i x i low i high → i { ^ ? < x low low ? > x high high x }

// Every primitive's result for one pair, 32 bytes each, and the masks after.
simd @ all_of ( Slice u ) in ( Slice u ) out i count → v {
    : v256 a ( slice_v256 in 0 )
    : v256 b2 ( slice_v256 in 32 )
    ( slice_put_v256 out 0 ( nurl_v256_unpacklo8 a b2 ) )
    ( slice_put_v256 out 32 ( nurl_v256_unpackhi8 a b2 ) )
    ( slice_put_v256 out 64 ( nurl_v256_unpacklo16 a b2 ) )
    ( slice_put_v256 out 96 ( nurl_v256_unpackhi16 a b2 ) )
    ( slice_put_v256 out 128 ( nurl_v256_madd16 a b2 ) )
    ( slice_put_v256 out 160 ( nurl_v256_packs32 a b2 ) )
    ( slice_put_v256 out 192 ( nurl_v256_packus16 a b2 ) )
    ( slice_put_v256 out 224 ( nurl_v256_sub32 a b2 ) )
    ( slice_put_v256 out 256 ( nurl_v256_sra32 a count ) )
    ( slice_put_v256 out 288 ( nurl_v256_bcast8 count ) )
    ( slice_put_u64_le out 320 # i ( nurl_v256_eqmask8 a b2 ) )
    ( slice_put_u64_le out 328 # i ( nurl_v256_ltmask8 a b2 ) )
    ( slice_put_u64_le out 336 # i ( nurl_v256_sltmask8 a b2 ) )
    // A pack of what an unpack made, and products of pairs that come from two
    // registers: LLVM must not take either apart wrongly.
    ( slice_put_v256 out 344 ( nurl_v256_packs32 ( nurl_v256_sra32 ( nurl_v256_madd16 ( nurl_v256_unpacklo16 a b2 ) ( nurl_v256_bcast32 | 1000 << 3000 16 ) ) 12 )
    ( nurl_v256_sra32 ( nurl_v256_madd16 ( nurl_v256_unpackhi16 a b2 ) ( nurl_v256_bcast32 | 1000 << 3000 16 ) ) 12 ) ) )
}

// The k-th lane of eight, sixteen or thirty-two bits that an unpack makes: from
// which register, and which lane of it.
@ from i k i lanes b high → i {
    : i half / lanes 2
    : i pair / % k half 2
    ^ + + * / k half half pair ? high / half 2 0
}

@ main → i {
    : ( Vec u ) in_v ( vec_zeroed [u] 64 )
    : ( Vec u ) out_v ( vec_zeroed [u] 376 )
    : ( Slice u ) in ( slice_from_vec [u] in_v )
    : ( Slice u ) o ( slice_from_vec [u] out_v )
    : ( Slice u ) a ( slice_window [u] in 0 32 )
    : ( Slice u ) b2 ( slice_window [u] in 32 32 )
    : ~ i seed 88172645463325252
    : [i wrong [i | 0 0 0 0 0 0 0 0 0 0 0 0 0 0]
    : ~ i round 0
    ~ < round 2000 {
        ( fill in seed )
        : i count % round 40
        ( all_of in o count )
        : ~ i k 0
        ~ < k 32 {
            : ( Slice u ) s ? == & k 1 0 a b2
            ? != ( slice_byte o k ) ( slice_byte s ( from k 32 F ) ) { = . wrong 0 + . wrong 0 1 } {}
            ? != ( slice_byte o + 32 k ) ( slice_byte s ( from k 32 T ) ) { = . wrong 1 + . wrong 1 1 } {}
            ? != ( slice_byte o + 288 k ) count { = . wrong 9 + . wrong 9 1 } {}
            : i x ( slice_byte a k )
            : i y ( slice_byte b2 k )
            : i sx - ^^ x 128 128
            : i sy - ^^ y 128 128
            ? != & 1 >> ( slice_u64_le o 320 ) k ? == x y 1 0 { = . wrong 10 + . wrong 10 1 } {}
            ? != & 1 >> ( slice_u64_le o 328 ) k ? < x y 1 0 { = . wrong 11 + . wrong 11 1 } {}
            ? != & 1 >> ( slice_u64_le o 336 ) k ? < sx sy 1 0 { = . wrong 12 + . wrong 12 1 } {}
            // packus16: a's four words of these 128 bits, then b's
            : i w + * / k 16 8 % k 8
            : ( Slice u ) t ? < % k 16 8 a b2
            ? != ( slice_byte o + 192 k ) ( hold ( s16_of t w ) 0 255 ) { = . wrong 6 + . wrong 6 1 } {}
            = k + k 1
        }
        = k 0
        ~ < k 16 {
            : ( Slice u ) s ? == & k 1 0 a b2
            ? != ( slice_u16_le o + 64 * k 2 ) ( slice_u16_le s * 2 ( from k 16 F ) ) { = . wrong 2 + . wrong 2 1 } {}
            ? != ( slice_u16_le o + 96 * k 2 ) ( slice_u16_le s * 2 ( from k 16 T ) ) { = . wrong 3 + . wrong 3 1 } {}
            : i w + * / k 8 4 % k 4
            : ( Slice u ) t ? < % k 8 4 a b2
            ? != ( s16_of o + 80 k ) ( hold ( s32_of t w ) -32768 32767 ) { = . wrong 5 + . wrong 5 1 } {}
            // (lane k of the last one: the k-th pair of a and b in place)
            : i sum + * ( s16_of a k ) 1000 * ( s16_of b2 k ) 3000
            ? != ( s16_of o + 172 k ) ( hold >> sum 12 -32768 32767 ) { = . wrong 13 + . wrong 13 1 } {}
            = k + k 1
        }
        = k 0
        ~ < k 8 {
            : i sum + * ( s16_of a * 2 k ) ( s16_of b2 * 2 k ) * ( s16_of a + * 2 k 1 ) ( s16_of b2 + * 2 k 1 )
            ? != & ( slice_u32_le o + 128 * k 4 ) 4294967295 & sum 4294967295 { = . wrong 4 + . wrong 4 1 } {}
            ? != & ( slice_u32_le o + 224 * k 4 ) 4294967295 & - ( s32_of a k ) ( s32_of b2 k ) 4294967295 { = . wrong 7 + . wrong 7 1 } {}
            ? != ( s32_of o + 64 k ) >> ( s32_of a k ) & count 31 { = . wrong 8 + . wrong 8 1 } {}
            = k + k 1
        }
        = round + round 1
    }
    : [s names [s | `unpacklo8` `unpackhi8` `unpacklo16` `unpackhi16` `madd16` `packs32` `packus16` `sub32` `sra32` `bcast8` `eqmask8` `ltmask8` `sltmask8` `madd16 and packs32`]
    : ~ i k 0
    ~ < k . names length {
        ( nurl_print . names k )
        ( nurl_print ` wrong: ` )
        ( nurl_println_int . wrong k )
        = k + k 1
    }
    ^ 0
}
