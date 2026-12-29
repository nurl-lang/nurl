// image/png_filter.nu — the filters of a PNG's rows undone (RFC 2083 §6).
//
// Each row comes with a byte that names its filter, and is what is left after
// a guess was taken from every byte: the byte a pixel back (1), the one above
// (2), the mean of both (3), or the one of those two and the byte above the
// first that is nearest to their sum less it (4, Paeth). Rows are undone where
// they are, each moved up over the filter bytes before it, so a picture needs
// no second buffer: what is written never reaches what is still to be read.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

inline @ __png_near i a i b2 i c → i {
    : i pa ? < b2 c - c b2 - b2 c
    : i pb ? < a c - c a - a c
    : i d - + a b2 * 2 c
    : i pc ? < d 0 - 0 d d
    ^ ? & <= pa pb <= pa pc a ? <= pb pc b2 c
}

// A row by the rule itself, from byte `from` on. `up` is the row above, empty
// for the first, above which all is zero.
@ __png_row ( Slice u ) row ( Slice u ) src ( Slice u ) up i filter i bpp i from → v {
    : i n ( slice_len [u] row )
    : b first == ( slice_len [u] up ) 0
    : ~ i x from
    ~ < x n {
        : i a ? < x bpp 0 ( slice_byte row - x bpp )
        : i b2 ? first 0 ( slice_byte up x )
        : i guess ? == filter 1 a ? == filter 2 b2 ? == filter 3 >> + a b2 1 ( __png_near a b2 ? | first < x bpp 0 ( slice_byte up - x bpp ) )
        ( slice_put [u] row x # u & + ( slice_byte src x ) guess 255 )
        = x + x 1
    }
}

inline @ __png_up ( Slice u ) row ( Slice u ) src ( Slice u ) up → i {
    : i last - ( slice_len [u] row ) 32
    : ~ i x 0
    ~ <= x last {
        : ( Slice u ) s ( slice_window [u] src x 32 )
        : ( Slice u ) u2 ( slice_window [u] up x 32 )
        : v128 a ( nurl_v128_add8 ( slice_v128 s 0 ) ( slice_v128 u2 0 ) )
        : v128 b2 ( nurl_v128_add8 ( slice_v128 s 16 ) ( slice_v128 u2 16 ) )
        : ( Slice u ) r ( slice_window [u] row x 32 )
        ( slice_put_v128 r 0 a )
        ( slice_put_v128 r 16 b2 )
        = x + x 32
    }
    ^ x
}

// ── A pixel back ─────────────────────────────────────────────────────
//
// A running sum of pixels, as many at once as sixteen bytes hold: each gets the
// one before it added, then what is two back, then four, then eight. (`bpp` is
// a constant wherever this is used, and with it every order of bytes here.)

// Bytes moved `k` places up, zeros coming in.
inline @ __png_moved v128 x i k → v128 {
    : v128 places ( nurl_v128_set64 # u64 0x0706050403020100 # u64 0x0F0E0D0C0B0A0908 )
    : v128 kept ( nurl_v128_eq8 ( nurl_v128_max8u places ( nurl_v128_bcast8 k ) ) places )
    ^ ( nurl_v128_and ( nurl_v128_shuffle8 x ( nurl_v128_sub8 places ( nurl_v128_bcast8 k ) ) ) kept )
}

// The last whole pixel of sixteen bytes, over and over.
inline @ __png_last v128 x i bpp → v128 {
    ^ ( nurl_v128_shuffle8 x ? == bpp 1 ( nurl_v128_bcast8 15 ) ? == bpp 2 ( nurl_v128_bcast16 0x0F0E )
    ? == bpp 3 ( nurl_v128_set64 # u64 0x0D0C0E0D0C0E0D0C # u64 0x0C0E0D0C0E0D0C0E )
    ? == bpp 4 ( nurl_v128_bcast32 0x0F0E0D0C )
    ? == bpp 6 ( nurl_v128_set64 # u64 0x07060B0A09080706 # u64 0x090807060B0A0908 )
    ( nurl_v128_set64 # u64 0x0F0E0D0C0B0A0908 # u64 0x0F0E0D0C0B0A0908 ) )
}

inline @ __png_back ( Slice u ) row ( Slice u ) src i bpp → i {
    : i last - ( slice_len [u] row ) 16
    : i step * / 16 bpp bpp
    : ~ v128 before ( nurl_v128_zero )
    : ~ i x 0
    ~ <= x last {
        : ~ v128 p ( slice_v128 src x )
        = p ( nurl_v128_add8 p ( __png_moved p bpp ) )
        ? < * 2 bpp 16 { = p ( nurl_v128_add8 p ( __png_moved p * 2 bpp ) ) } {}
        ? < * 4 bpp 16 { = p ( nurl_v128_add8 p ( __png_moved p * 4 bpp ) ) } {}
        ? < * 8 bpp 16 { = p ( nurl_v128_add8 p ( __png_moved p * 8 bpp ) ) } {}
        = p ( nurl_v128_add8 p before )
        ( slice_put_v128 row x p )
        = before ( __png_last p bpp )
        = x + x step
    }
    ^ x
}

// ── The mean, and the nearest ────────────────────────────────────────
//
// Each pixel waits for the one before it, so they are done one at a time, all
// channels at once. `wide`: eight bytes are read and written for each, or four.

inline @ __png_load ( Slice u ) s i x b wide → v128 { ^ ? wide ( slice_v128_low8 s x ) ( slice_v128_low4 s x ) }

inline @ __png_store ( Slice u ) s i x v128 p b wide → v {
    ? wide { ( slice_put_v128_low8 s x p ) } { ( slice_put_v128_low4 s x p ) }
}

inline @ __png_mean ( Slice u ) row ( Slice u ) src ( Slice u ) up i bpp b wide → i {
    : i last - ( slice_len [u] row ) ? wide 8 4
    : v128 one ( nurl_v128_bcast8 1 )
    : ~ v128 a ( nurl_v128_zero )
    : ~ i x 0
    ~ <= x last {
        : v128 b2 ( __png_load up x wide )
        // (The mean rounds up: less one where the two differ by an odd number.)
        : v128 mean ( nurl_v128_sub8 ( nurl_v128_avg8u a b2 ) ( nurl_v128_and ( nurl_v128_xor a b2 ) one ) )
        = a ( nurl_v128_add8 mean ( __png_load src x wide ) )
        ( __png_store row x a wide )
        = x + x bpp
    }
    ^ x
}

inline @ __png_size v128 x → v128 { ^ ( nurl_v128_max16 x ( nurl_v128_sub16 ( nurl_v128_zero ) x ) ) }

inline @ __png_nearest ( Slice u ) row ( Slice u ) src ( Slice u ) up i bpp b wide → i {
    : i last - ( slice_len [u] row ) ? wide 8 4
    : v128 zero ( nurl_v128_zero )
    // (Bytes in lanes of sixteen bits.)
    : ~ v128 a zero
    : ~ v128 c zero
    : ~ i x 0
    ~ <= x last {
        : v128 b2 ( nurl_v128_unpacklo8 ( __png_load up x wide ) zero )
        : v128 s ( nurl_v128_unpacklo8 ( __png_load src x wide ) zero )
        : v128 da ( nurl_v128_sub16 b2 c )
        : v128 db ( nurl_v128_sub16 a c )
        : v128 pa ( __png_size da )
        : v128 pb ( __png_size db )
        : v128 pc ( __png_size ( nurl_v128_add16 da db ) )
        : v128 least ( nurl_v128_min16 pc ( nurl_v128_min16 pa pb ) )
        : v128 is_b ( nurl_v128_eq16 least pb )
        : v128 is_a ( nurl_v128_eq16 least pa )
        : v128 b_or_c ( nurl_v128_or ( nurl_v128_and is_b b2 ) ( nurl_v128_andnot is_b c ) )
        : v128 near ( nurl_v128_or ( nurl_v128_and is_a a ) ( nurl_v128_andnot is_a b_or_c ) )
        = a ( nurl_v128_add8 near s )
        = c b2
        ( __png_store row x ( nurl_v128_packus16 a a ) wide )
        = x + x bpp
    }
    ^ x
}

// ── All rows ─────────────────────────────────────────────────────────

// Undoes the filters of `rows` rows of `size` bytes, each behind its filter's
// number, from `raw`'s byte `from` on, with `bpp` bytes from a pixel to the
// next; there they lie then, one after the other. F for a filter there is not.
simd @ _png_unfilter ( Slice u ) raw i from i rows i size i bpp → b {
    : b quick != 0 # i ( nurl_cpu_x86_v3 )
    : ~ i y 0
    ~ < y rows {
        : i at + from * y + size 1
        : i to + from * y size
        : i filter ( slice_byte raw at )
        ? > filter 4 { ^ F } {}
        ? == filter 0 { ( slice_move [u] raw + at 1 to size ) } {
            : ( Slice u ) src ( slice_window [u] raw + at 1 size )
            : ( Slice u ) row ( slice_window [u] raw to size )
            : ( Slice u ) up ( slice_window [u] raw ? == y 0 to - to size ? == y 0 0 size )
            : ~ i x 0
            // (What is written past a pixel, up to four bytes, must have been
            // read: a row lies its number and one behind where it goes.)
            ? > y 2 {
                ? == filter 1 {
                    ? quick { = x ? == bpp 3 ( __png_back row src 3 ) ? == bpp 4 ( __png_back row src 4 ) ? == bpp 1 ( __png_back row src 1 ) ? == bpp 2 ( __png_back row src 2 ) ? == bpp 6 ( __png_back row src 6 ) ( __png_back row src 8 ) } {}
                } {
                    ? == filter 2 { = x ( __png_up row src up ) } {
                        ? | == bpp 3 == bpp 4 {
                            = x ? == filter 3 ( __png_mean row src up bpp F ) ( __png_nearest row src up bpp F )
                        } {
                            ? | == bpp 6 == bpp 8 {
                                = x ? == filter 3 ( __png_mean row src up bpp T ) ( __png_nearest row src up bpp T )
                            } {}
                        }
                    }
                }
            } {}
            ( __png_row row src up filter bpp x )
        }
        = y + y 1
    }
    ^ T
}
