// stdlib/std/crc.nu — the machinery of a reflected 32-bit CRC, for any
// polynomial: std/deflate.nu's CRC-32 and std/crc32c.nu's CRC-32C are two
// sets of constants over it.
//
//   ( crc_run ( Slice u ) data i crc CrcPoly p ( Slice u32 ) tab ) → i
//       the CRC register after `data`, from the register `crc`: no inversion
//       on either side.
//   ( crc_table i poly ) → ( Vec u32 )
//       the 8 × 256 words `crc_run` walks where it does not fold.
//
// Where the CPU multiplies without carries (docs/spec.md §4.1b, the AES
// tier) the message is folded: a register of sixteen bytes that lies D bits
// before another one is worth, modulo the polynomial, the products of its
// halves by x^(D+32) and x^(D−32), so four registers (or four of thirty-two
// bytes) run through the message side by side, are folded into one and that
// one is reduced (Gopal et al., "Fast CRC Computation for Generic
// Polynomials Using PCLMULQDQ Instruction", Intel, 2009). What is left over,
// and everything on another CPU, goes eight bytes a step through eight
// tables (Kounavis and Berry).
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

// x^(D+32) and x^(D−32) modulo the polynomial, bits reversed, for D of 1024,
// 512 and 128 bits; x^64; and the two factors of the last reduction: the
// polynomial and floor(x^64 / P).
: CrcPoly { u64 k1024 u64 l1024 u64 k512 u64 l512 u64 k128 u64 l128 u64 k64 u64 mu u64 poly }

// T0 is Sarwate's table: the CRC of each byte. Tk[b] = (Tk-1[b] >> 8) ^
// T0[Tk-1[b] & 255] is the CRC of b followed by k zero bytes, so eight bytes
// go through eight lookups that do not wait for one another.
@ crc_table i poly → ( Vec u32 ) {
    : ( Vec u32 ) t ( vec_with_cap [u32] 2048 )
    : ~ i b 0
    ~ < b 256 {
        : ~ i c b
        : ~ i k 0
        ~ < k 8 {
            = c ^^ >> c 1 & poly - 0 & c 1  // -(c & 1): all ones when the low bit is set
            = k + k 1
        }
        ( vec_push [u32] t # u32 c )
        = b + b 1
    }
    ~ < b 2048 {
        : i prev # i ( vec_at [u32] t - b 256 )
        ( vec_push [u32] t # u32 ^^ >> prev 8 # i ( vec_at [u32] t & prev 255 ) )
        = b + b 1
    }
    ^ t
}

@ __crc_by_table ( Slice u ) data i from i crc0 ( Slice u32 ) tab → i {
    : ( Slice u32 ) t ( slice_window [u32] tab 0 2048 )
    : i n ( slice_len [u] data )
    : ~ i crc & crc0 4294967295
    : ~ i at from
    ~ <= at - n 8 {
        // The low word folds the running CRC in; the high word rides along.
        // Byte k of the eight is followed by 7 − k more: table 7 − k.
        : i w ^^ ( slice_u64_le data at ) crc
        : u32 a ^^ ( slice_at [u32] t + 1792 & w 255 ) ( slice_at [u32] t + 1536 & >> w 8 255 )
        : u32 b ^^ ( slice_at [u32] t + 1280 & >> w 16 255 ) ( slice_at [u32] t + 1024 & >> w 24 255 )
        : u32 c ^^ ( slice_at [u32] t + 768 & >> w 32 255 ) ( slice_at [u32] t + 512 & >> w 40 255 )
        : u32 d ^^ ( slice_at [u32] t + 256 & >> w 48 255 ) ( slice_at [u32] t & >> w 56 255 )
        = crc # i ^^ ^^ a b ^^ c d
        = at + at 8
    }
    ~ < at n {
        = crc ^^ # i ( slice_at [u32] t & ^^ crc # i ( slice_at [u] data at ) 255 ) >> crc 8
        = at + at 1
    }
    ^ crc
}

inline @ __crc_fold v128 x v128 k v128 next → v128 {
    ^ ( nurl_v128_xor ( nurl_v128_xor ( nurl_v128_clmul_ll x k ) ( nurl_v128_clmul_hh x k ) ) next )
}

inline @ __crc_fold2 v256 x v256 k v256 next → v256 {
    ^ ( nurl_v256_xor ( nurl_v256_xor ( nurl_v256_clmul_ll x k ) ( nurl_v256_clmul_hh x k ) ) next )
}

// The four registers behind which `at` lies folded with the rest of the
// message's whole sixteens, into one another and down to 32 bits.
inline @ __crc_fold_down ( Slice u ) data i from V128x4 x CrcPoly p → i {
    : i n ( slice_len [u] data )
    : v128 k4 ( nurl_v128_set64 . p k512 . p l512 )
    : ~ v128 a . x a
    : ~ v128 b . x b
    : ~ v128 c . x c
    : ~ v128 d . x d
    : ~ i at from
    ~ <= at - n 64 {
        : V128x4 y ( slice_v128x4 data at 16 )
        = a ( __crc_fold a k4 . y a )
        = b ( __crc_fold b k4 . y b )
        = c ( __crc_fold c k4 . y c )
        = d ( __crc_fold d k4 . y d )
        = at + at 64
    }
    : v128 k1 ( nurl_v128_set64 . p k128 . p l128 )
    = a ( __crc_fold ( __crc_fold ( __crc_fold a k1 b ) k1 c ) k1 d )
    ~ <= at - n 16 {
        = a ( __crc_fold a k1 ( slice_v128 data at ) )
        = at + at 16
    }
    // 128 bits to 96, to 64, and Barrett's reduction of those to 32.
    : v128 zero ( nurl_v128_zero )
    : v128 low ( nurl_v128_set64 4294967295 0 )
    = a ( nurl_v128_xor ( nurl_v128_unpackhi64 a zero ) ( nurl_v128_clmul_lh a k1 ) )
    = a ( nurl_v128_xor ( nurl_v128_alignr4 zero a ) ( nurl_v128_clmul_ll ( nurl_v128_and a low ) ( nurl_v128_set64 . p k64 0 ) ) )
    : v128 q ( nurl_v128_clmul_ll ( nurl_v128_and a low ) ( nurl_v128_set64 . p mu 0 ) )
    : v128 r ( nurl_v128_clmul_ll ( nurl_v128_and q low ) ( nurl_v128_set64 . p poly 0 ) )
    ^ # i ( nurl_v128_get32 ( nurl_v128_xor a r ) 1 )
}

// The register after the whole sixteens of `data`, 64 bytes or more.
@ __crc_folded ( Slice u ) data i crc CrcPoly p → i {
    : V128x4 x ( slice_v128x4 data 0 16 )
    ^ ( __crc_fold_down data 64 @ V128x4 { ( nurl_v128_xor . x a ( nurl_v128_set32 crc 0 0 0 ) ) . x b . x c . x d } p )
}

// The same with registers of thirty-two bytes, for 256 bytes or more.
@ __crc_folded_wide ( Slice u ) data i crc CrcPoly p → i {
    : i n ( slice_len [u] data )
    : v256 k8 ( nurl_v256_set64 . p k1024 . p l1024 . p k1024 . p l1024 )
    : V256x4 x ( slice_v256x4 data 0 32 )
    : ~ v256 a ( nurl_v256_xor . x a ( nurl_v256_set64 crc 0 0 0 ) )
    : ~ v256 b . x b
    : ~ v256 c . x c
    : ~ v256 d . x d
    : ~ i at 128
    ~ <= at - n 128 {
        : V256x4 y ( slice_v256x4 data at 32 )
        = a ( __crc_fold2 a k8 . y a )
        = b ( __crc_fold2 b k8 . y b )
        = c ( __crc_fold2 c k8 . y c )
        = d ( __crc_fold2 d k8 . y d )
        = at + at 128
    }
    // Two halves of 512 bits into one. (Written out: a function is compiled
    // for the tier whose instructions stand in its own body.)
    : v256 k4 ( nurl_v256_set64 . p k512 . p l512 . p k512 . p l512 )
    = c ( nurl_v256_xor ( nurl_v256_xor ( nurl_v256_clmul_ll a k4 ) ( nurl_v256_clmul_hh a k4 ) ) c )
    = d ( nurl_v256_xor ( nurl_v256_xor ( nurl_v256_clmul_ll b k4 ) ( nurl_v256_clmul_hh b k4 ) ) d )
    ^ ( __crc_fold_down data at @ V128x4 { ( nurl_v256_lo128 c ) ( nurl_v256_hi128 c ) ( nurl_v256_lo128 d ) ( nurl_v256_hi128 d ) } p )
}

@ crc_run ( Slice u ) data i crc CrcPoly p ( Slice u32 ) tab → i {
    : i n ( slice_len [u] data )
    ? & >= n 64 ( nurl_cpu_has_aes ) {
        : i c ? & >= n 256 ( nurl_cpu_has_vaes ) ( __crc_folded_wide data crc p ) ( __crc_folded data crc p )
        : i done & n -16
        ? == done n { ^ c } {}
        ^ ( __crc_by_table data done c tab )
    } {}
    ^ ( __crc_by_table data 0 crc tab )
}
