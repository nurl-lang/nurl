// stdlib/std/zstd_decode.nu — the Zstandard decoder (RFC 8878) under
// std/zstd.nu, which has its public calls.
//
// Both of the format's entropy codes are read backwards, from a stream's last
// bit to its first, and all reads go through a register that holds the next 57
// bits or more, topmost first. A stream has no room of its own around it: a
// read that begins below its start gives the bytes before it, which are looked
// at but never count, and whoever reads checks at the end that the stream came
// out at its very first bit.
//
// The four Huffman streams of a block's literals are decoded side by side,
// five bytes of each a round. A sequence (literals, then a match) is taken
// whole from one entry of each of the three tables: the entry has the value's
// base, the extra bits to add to it, and what the next state is made of.
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/hash_xxh64.nu`

: | ZstdErr {
    ZstdMagic  // not a Zstandard frame
    ZstdCorrupt  // malformed or self-inconsistent data
    ZstdTruncated  // input ended inside a frame
    ZstdChecksum  // content checksum mismatch
    ZstdUnsupported  // valid zstd this decoder cannot do (dictionaries)
    ZstdTooLarge  // output would exceed the caller's limit
}

// What went wrong, in ZsDec.err.
: i ZSE_CORRUPT 1
: i ZSE_TRUNC 2
: i ZSE_CKSUM 3
: i ZSE_UNSUP 4
: i ZSE_LARGE 5
: i ZSE_MAGIC 6

@ _zstd_err i code → ZstdErr {
    ? == code ZSE_MAGIC { ^ # ZstdErr ZstdMagic } {}
    ? == code ZSE_TRUNC { ^ # ZstdErr ZstdTruncated } {}
    ? == code ZSE_CKSUM { ^ # ZstdErr ZstdChecksum } {}
    ? == code ZSE_UNSUP { ^ # ZstdErr ZstdUnsupported } {}
    ? == code ZSE_LARGE { ^ # ZstdErr ZstdTooLarge } {}
    ^ # ZstdErr ZstdCorrupt
}

: i ZS_MAGIC 0xFD2FB528
: i ZS_SKIP_LO 0x184D2A50
: i ZS_SKIP_HI 0x184D2A5F
: i ZS_BLOCK_MAX 131072  // the most bytes a block may make

// The room kept behind the bytes made and behind the literals: copies go by
// whole registers, past their ends.
: i ZSD_SLOP 96

// The three tables of the sequences and the one of the Huffman weights, one
// after the other: 9 bits, 9, 8 and 6.
: i ZSD_ML 512
: i ZSD_OF 1024
: i ZSD_WT 1280
: i ZSD_FSE_SIZE 1344

// The Huffman table: two bytes, a code's length and its byte, for each 11 bits.
: i ZSD_HUF_SIZE 4096

// Scratch: 256 counts or weights, then 256 numbers more.
: i ZSD_NUMS 512

: ZsDec {
    i pos  // the next byte of the input
    ( Vec u ) out  // the bytes made, and room ahead of them
    i at  // …how many are made
    i base  // …where the frame's first one is
    i limit  // the most that may be made
    i window  // how far back a match may reach
    i rep0  // the three offsets used last
    i rep1
    i rep2
    ( Vec u ) lit  // the block's literals, and room behind them
    i nlit
    ( Vec u ) huf
    b coded  // is there a Huffman table?
    ( Vec i ) fse
    i lllog  // -1: no table
    i mllog
    i oflog
    ( Vec i ) nums
    i err
}

@ _zstd_dec i limit → ZsDec {
    ^ @ ZsDec {
        0 ( vec_new [u] ) 0 0 limit 0 1 4 8
        ( vec_new [u] ) 0 ( vec_zeroed [u] ZSD_HUF_SIZE ) F
        ( vec_zeroed [i] ZSD_FSE_SIZE ) -1 -1 -1 ( vec_zeroed [i] ZSD_NUMS ) 0
    }
}

// Room for `n` more bytes: more than asked for, where the size is not known
// beforehand. What is ahead of `at` holds what the memory held; no byte of it
// is looked at (an offset reaches back from `at`), and _zstd_bytes cuts it off.
@ __zs_room inout ZsDec d i n b known → v {
    ? >= - ( vec_len [u] . d out ) . d at + n ZSD_SLOP { ^ } {}
    : i more ? | known < . d at n n . d at
    : i size + + . d at more ZSD_SLOP
    ( vec_reserve [u] . d out - size ( vec_len [u] . d out ) )
    ( vec_set_len [u] . d out size )
}

@ _zstd_bytes sink ZsDec d → ( Vec u ) {
    : ( Vec u ) out . d out
    ( vec_truncate [u] out . d at )
    ? > / ( vec_cap [u] out ) 2 . d at { ( vec_shrink_to_fit [u] out ) } {}
    ^ out
}

// ── Bits ─────────────────────────────────────────────────────────────

// The bits from place `bit` on, the first one lowest, 57 of them at least:
// zeros from the byte `to` on.
@ __zs_ahead ( Slice u ) src i to i bit → i {
    : i k >> bit 3
    ? <= + k 8 to { ^ # i >> # u64 ( slice_u64_le src k ) & bit 7 } {}
    : ~ i w 0
    : ~ i j 0
    ~ < + k j to { = w | w << ( slice_byte src + k j ) * 8 j = j + j 1 }
    ^ # i >> # u64 w & bit 7
}

// The bits below place `p`, the last one topmost, 57 of them at least.
@ __zs_below_edge ( Slice u ) src i p → u64 {
    : ~ u64 w 0
    : ~ i j 0
    : i k - >> + p 7 3 8
    ~ < j 8 {
        : i at + k j
        ? & >= at 0 < at ( slice_len [u] src ) { = w | w << # u64 ( slice_byte src at ) * 8 j } {}
        = j + j 1
    }
    ^ << w & - 0 p 7
}

inline @ __zs_below ( Slice u ) src i p → u64 {
    : i k - >> + p 7 3 8
    ? | < ( slice_len [u] src ) 8 > # u64 k # u64 - ( slice_len [u] src ) 8 { ^ ( __zs_below_edge src p ) } {}
    ^ << # u64 ( slice_u64_le src k ) & - 0 p 7
}

// The top `n` bits of `w`, 63 at most.
inline @ __zs_top u64 w i n → i { ^ # i >> >> w 1 & ^^ n 63 63 }

// Where a stream that ends before the byte `to` has its last bit: below the
// highest 1 of its last byte. 0 when it has none.
@ __zs_last_bit ( Slice u ) src i from i to → i {
    ? <= to from { ^ 0 } {}
    : i last ( slice_byte src - to 1 )
    ? == last 0 { ^ 0 } {}
    ^ + * 8 - to 1 - 63 # i ( nurl_clz # u64 last )
}

inline @ __zs_hbit i x → i { ^ - 63 # i ( nurl_clz # u64 x ) }

// ── The tables ───────────────────────────────────────────────────────

// A distribution read: its table's bits (-1: there is none), how many symbols,
// and where the input goes on.
: ZsDist { i log i n i pos }

// The counts of the distribution at byte `from`, into `freq`: -1 is "less than
// one", a symbol that still has a cell.
@ __zs_dist ( Slice u ) src i from i to ( Slice i ) freq i maxlog i most → ZsDist {
    : ZsDist none @ ZsDist { -1 0 0 }
    : ~ i bit << from 3
    : i log + 5 & ( __zs_ahead src to bit ) 15
    = bit + bit 4
    ? > log maxlog { ^ none } {}
    : ~ i left << 1 log
    : ~ i n 0
    ~ & > left 0 < n most {
        // The number is only as wide as what is left asks for, and small ones
        // take a bit less.
        : i w ( __zs_ahead src to bit )
        : i bits + 1 ( __zs_hbit + left 1 )
        : i low - << 1 - bits 1 1
        : i val & w - << 1 bits 1
        : i free - - << 1 bits 1 + left 1
        : ~ i v val
        ? < & val low free {
            = v & val low
            = bit - + bit bits 1
        } {
            ? > val low { = v - val free } {}
            = bit + bit bits
        }
        : i count - v 1
        = left - left ? < count 0 1 count
        ( slice_put [i] freq n count )
        = n + n 1
        ? == count 0 {
            // How many more zeros, two bits at a time while they are 3.
            : ~ i more 3
            ~ == more 3 {
                = more & ( __zs_ahead src to bit ) 3
                = bit + bit 2
                ? > + n more most { ^ none } {}
                : ~ i k 0
                ~ < k more { ( slice_put [i] freq n 0 ) = n + n 1 = k + k 1 }
            }
        } {}
    }
    : i pos >> + bit 7 3
    ? | != left 0 > pos to { ^ none } {}
    ^ @ ZsDist { log n pos }
}

// What a table is for: the lengths of literals, of matches, the offsets, or
// the weights of a Huffman code.
: i ZSD_FOR_LL 0
: i ZSD_FOR_ML 1
: i ZSD_FOR_OF 2
: i ZSD_FOR_WT 3

inline @ __zs_symbols i use → i { ^ ? == use ZSD_FOR_LL 36 ? == use ZSD_FOR_ML 53 ? == use ZSD_FOR_OF 32 13 }

// An entry:
//
//   bits 0-7    how many bits go into the next state and are extra; past
//               ZSD_WORD for a value that does not fit the last field
//   bits 8-15   how many go into the next state
//   bits 16-31  what the next state's bits are added to
//   bits 32-58  what the extra bits are added to
//   bits 59-63  how many extra bits
//
// (The sum of three entries has the sums of all three in the low two bytes.)
: i ZSD_WORD 57  // so many bits a register has at the least

inline @ __zs_extra i e → i { ^ # i >> # u64 e 59 }

inline @ __zs_next i e → i { ^ & >> e 8 63 }

inline @ __zs_base i e → i { ^ & >> e 32 0x7FFFFFF }

@ __zs_value i use i sym → i {
    ? == use ZSD_FOR_WT { ^ << sym 32 } {}
    ? == use ZSD_FOR_OF { ^ | << sym 59 ? > sym 26 + sym 64 | << 1 + 32 sym sym } {}
    : i direct ? == use ZSD_FOR_LL 16 32
    : i least ? == use ZSD_FOR_LL 0 3
    ? < sym direct { ^ << + sym least 32 } {}
    // 1 1 1 1 2 2 3 3, then 4 6 7 8 9 … for literals, 4 4 5 7 8 9 … for matches.
    : ~ i base + direct least
    : ~ i extra 0
    : ~ i k direct
    ~ T {
        : i j - k direct
        = extra ? < j 4 1 ? < j 8 >> j 1 ? == use ZSD_FOR_LL ? == j 8 4 - j 3 ? < j 10 4 ? == j 10 5 - j 4
        ? == k sym { ^ | | << extra 59 << base 32 extra } {}
        = base + base << 1 extra
        = k + k 1
    }
}

// The table of the `n` counts in `nums`, 1 << log entries from `at` on. F when
// they do not fill it.
@ __zs_fse_build ( Slice i ) fse i at ( Slice i ) nums i n i log i use → b {
    : i size << 1 log
    : i mask - size 1
    : ( Slice i ) t ( slice_window [i] fse at size )
    : ( Slice i ) freq ( slice_window [i] nums 0 256 )
    : ( Slice i ) next ( slice_window [i] nums 256 256 )
    // The symbols with less than one have a cell each, from the end.
    : ~ i high size
    : ~ i s 0
    ~ < s n {
        : i c ( slice_at [i] freq s )
        ( slice_put [i] next s ? < c 0 1 c )
        ? < c 0 {
            ? <= high 0 { ^ F } {}
            = high - high 1
            ( slice_put [i] t high s )
        } {}
        = s + s 1
    }
    // The others are spread by a step that comes past every cell.
    : i step + + >> size 1 >> size 3 3
    : ~ i pos 0
    = s 0
    ~ < s n {
        : ~ i c ( slice_at [i] freq s )
        ~ > c 0 {
            ( slice_put [i] t pos s )
            = pos & + pos step mask
            ~ >= pos high { = pos & + pos step mask }
            = c - c 1
        }
        = s + s 1
    }
    ? != pos 0 { ^ F } {}
    = s 0
    ~ < s n {
        ( slice_put [i] freq s ( __zs_value use s ) )
        = s + s 1
    }
    : ~ i u 0
    ~ < u size {
        : i sym ( slice_at [i] t u )
        : i x ( slice_at [i] next sym )
        ( slice_put [i] next sym + x 1 )
        : i nb - log ( __zs_hbit x )
        ( slice_put [i] t u + ( slice_at [i] freq sym ) | * nb 257 << - << x nb size 16 )
        = u + u 1
    }
    ^ T
}

// The counts the format has for a table that brings none.
@ __zs_default i use ( Slice i ) freq → i {
    : [i ll [i | 4 3 2 2 2 2 2 2 2 2 2 2 2 1 1 1 2 2 2 2 2 2 2 2 2 3 2 1 1 1 1 1 -1 -1 -1 -1]
    : [i ml [i | 1 4 3 2 2 2 2 2 2 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 -1 -1 -1 -1 -1 -1 -1]
    : [i of [i | 1 1 1 1 1 1 2 2 2 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 -1 -1 -1 -1 -1]
    : i n ? == use ZSD_FOR_LL . ll length ? == use ZSD_FOR_ML . ml length . of length
    : ~ i k 0
    ~ < k n {
        ( slice_put [i] freq k ? == use ZSD_FOR_LL . ll k ? == use ZSD_FOR_ML . ml k . of k )
        = k + k 1
    }
    ^ n
}

// The table for `use`, as `mode` says, from byte `from` on; answers where the
// input goes on.
@ __zs_seq_table inout ZsDec d ( Slice u ) src i from i to i use i mode → i {
    : ( Slice i ) nums ( slice_from_vec [i] . d nums )
    : ( Slice i ) fse ( slice_from_vec [i] . d fse )
    : i at ? == use ZSD_FOR_LL 0 ? == use ZSD_FOR_ML ZSD_ML ZSD_OF
    : ~ i log ? == use ZSD_FOR_LL . d lllog ? == use ZSD_FOR_ML . d mllog . d oflog
    : ~ i pos from
    ? == mode 0 {
        = log ? == use ZSD_FOR_OF 5 6
        : i n ( __zs_default use nums )
        ( __zs_fse_build fse at nums n log use )
    } {}
    ? == mode 1 {
        // One symbol, over and over.
        = log -1
        ? < pos to {
            : i sym ( slice_byte src pos )
            ? < sym ( __zs_symbols use ) {
                ( slice_put [i] fse at ( __zs_value use sym ) )
                = log 0
            } {}
        } {}
        = pos + pos 1
    } {}
    ? == mode 2 {
        : ZsDist t ( __zs_dist src pos to nums ? == use ZSD_FOR_OF 8 9 ( __zs_symbols use ) )
        = log . t log
        = pos . t pos
        ? >= log 0 { ? ! ( __zs_fse_build fse at nums . t n log use ) { = log -1 } {} } {}
    } {}
    // (Mode 3: the table of the block before.)
    ? < log 0 { = . d err ZSE_CORRUPT } {}
    ? == use ZSD_FOR_LL { = . d lllog log } { ? == use ZSD_FOR_ML { = . d mllog log } { = . d oflog log } }
    ^ pos
}

// ── Literals ─────────────────────────────────────────────────────────

// The weights in the FSE stream of the bytes from `from` to `to`, into `nums`;
// how many, or -1. Two states take turns until the bits are out, and the one
// whose turn it is not has the last word.
@ __zs_weights inout ZsDec d ( Slice u ) src i from i to → i {
    : ( Slice i ) nums ( slice_from_vec [i] . d nums )
    : ( Slice i ) fse ( slice_from_vec [i] . d fse )
    : ZsDist t ( __zs_dist src from to nums 6 13 )
    ? < . t log 0 { ^ -1 } {}
    ? ! ( __zs_fse_build fse ZSD_WT nums . t n . t log ZSD_FOR_WT ) { ^ -1 } {}
    : i first << . t pos 3
    : ~ i p ( __zs_last_bit src . t pos to )
    : i log . t log
    ? < - p first << log 1 { ^ -1 } {}
    : ( Slice i ) table ( slice_window [i] fse ZSD_WT 64 )
    : ~ i now ( slice_at [i] table & ( __zs_top ( __zs_below src p ) log ) 63 )
    = p - p log
    : ~ i other ( slice_at [i] table & ( __zs_top ( __zs_below src p ) log ) 63 )
    = p - p log
    : ~ i n 0
    ~ < n 254 {
        ( slice_put [i] nums n ( __zs_base now ) )
        = n + n 1
        : i nb & now 255
        : i state + & >> now 16 65535 ( __zs_top ( __zs_below src p ) nb )
        = p - p nb
        ? < p first {
            ( slice_put [i] nums n ( __zs_base other ) )
            ^ + n 1
        } {}
        = now other
        = other ( slice_at [i] table & state 63 )
    }
    ^ -1
}

// The Huffman table of the `n` weights in `nums`: a symbol of weight w has
// 2^(w-1) shares, the symbol after the last one those that make a power of two
// of them all. F where there is no such code.
@ __zs_huf_build ( Slice i ) nums i n ( Slice u ) table → b {
    : ( Slice i ) wts ( slice_window [i] nums 0 256 )
    : ( Slice i ) at ( slice_window [i] nums 256 16 )
    : ~ i k 0
    ~ < k 16 { ( slice_put [i] at k 0 ) = k + k 1 }
    : ~ i sum 0
    = k 0
    ~ < k n {
        : i w ( slice_at [i] wts k )
        ? > w 11 { ^ F } {}
        ( slice_put [i] at w + ( slice_at [i] at w ) 1 )
        = sum + sum >> << 1 w 1
        = k + k 1
    }
    ? == sum 0 { ^ F } {}
    : i log + ( __zs_hbit sum ) 1
    : i left - << 1 log sum
    ? | > log 11 != & left - left 1 0 { ^ F } {}
    : i last + ( __zs_hbit left ) 1
    ( slice_put [i] wts n last )
    ( slice_put [i] at last + ( slice_at [i] at last ) 1 )
    // The rarest first: where the symbols of each weight begin.
    : ( Slice u ) t ( slice_window [u] table 0 ZSD_HUF_SIZE )
    : ~ i pos 0
    = k 1
    ~ < k 13 {
        : i c ( slice_at [i] at k )
        ( slice_put [i] at k pos )
        = pos + pos << c + k - 11 log
        = k + k 1
    }
    ? != pos ZSD_HUF_SIZE { ^ F } {}
    = k 0
    ~ <= k n {
        : i w ( slice_at [i] wts k )
        ? > w 0 {
            : ~ i to ( slice_at [i] at w )
            : i end + to << 1 + w - 11 log
            : i e | << k 8 - + log 1 w
            ( slice_put [i] at w end )
            ? < - end to 8 {
                ~ < to end { ( slice_put_u16_le t to e ) = to + to 2 }
            } {
                : i word * e 0x0001000100010001
                ~ < to end { ( slice_put_u64_le t to word ) = to + to 8 }
            }
        } {}
        = k + k 1
    }
    ^ T
}

// The Huffman table described from byte `from` on; answers where the input
// goes on, or -1.
@ __zs_huf_table inout ZsDec d ( Slice u ) src i from i to → i {
    ? >= from to { ^ -1 } {}
    : ( Slice i ) nums ( slice_from_vec [i] . d nums )
    : i head ( slice_byte src from )
    : ~ i n 0
    : ~ i pos + from 1
    ? >= head 128 {
        // Four bits each, two to a byte, the high ones first.
        = n - head 127
        : i end + pos >> + n 1 1
        ? > end to { ^ -1 } {}
        : ~ i k 0
        ~ < k n {
            ( slice_put [i] nums k & >> ( slice_byte src + pos >> k 1 ) ? == & k 1 0 4 0 15 )
            = k + k 1
        }
        = pos end
    } {
        ? > + pos head to { ^ -1 } {}
        = n ( __zs_weights d src pos + pos head )
        = pos + pos head
    }
    ? | <= n 0 > n 255 { ^ -1 } {}
    ? ! ( __zs_huf_build nums n ( slice_from_vec [u] . d huf ) ) { ^ -1 } {}
    = . d coded T
    ^ pos
}

// A Huffman stream while it is read: the bits to come, topmost first, over a 1
// that says how many are gone, and the byte that the eight were loaded from.
: ZsHuf { u64 bits i pos }

inline @ __zs_huf_load inout ZsHuf h ( Slice u ) src → v {
    : i gone # i ( nurl_ctz . h bits )
    = . h pos - . h pos >> gone 3
    = . h bits << | # u64 ( slice_u64_le src . h pos ) 1 & gone 7
}

// (An entry's low bits are the code's length: a shift takes only six.)
inline @ __zs_huf_byte inout ZsHuf h ( Slice u ) table → i {
    : i e ( slice_u16_le table << # i >> . h bits 53 1 )
    = . h bits << . h bits & e 63
    ^ >> e 8
}

// Five bytes, 55 bits at the most, in a word.
inline @ __zs_huf_five inout ZsHuf h ( Slice u ) table → i {
    : ~ i w ( __zs_huf_byte h table )
    = w | w << ( __zs_huf_byte h table ) 8
    = w | w << ( __zs_huf_byte h table ) 16
    = w | w << ( __zs_huf_byte h table ) 24
    ^ | w << ( __zs_huf_byte h table ) 32
}

// The stream in the bytes from `from` to `to`; no bits where there is none.
// (Before the first literal's stream a frame has at least fourteen bytes of
// headers, so eight can be loaded wherever it ends.)
@ __zs_huf_open ( Slice u ) src i from i to → ZsHuf {
    : i p ( __zs_last_bit src from to )
    ? | == p 0 < from 14 { ^ @ ZsHuf { 0 0 } } {}
    : i pos - to 8
    ^ @ ZsHuf { << | # u64 ( slice_u64_le src pos ) 1 & - << to 3 p 63 pos }
}

// `n` bytes of one stream to `at`: T when they end where it begins, at `from`.
@ __zs_huf_rest inout ZsHuf h ( Slice u ) src i from ( Slice u ) table ( Slice u ) lit i at i n → b {
    : ~ i k 0
    ~ < k n {
        ( __zs_huf_load h src )
        ? < + . h pos 8 from { ^ F } {}
        ( slice_put [u] lit + at k # u ( __zs_huf_byte h table ) )
        = k + k 1
    }
    ^ == - + << . h pos 3 64 # i ( nurl_ctz . h bits ) << from 3
}

// One stream, `n` bytes.
simd @ __zs_huf_one ( Slice u ) src i from i to ( Slice u ) tables ( Slice u ) lit i n → b {
    : ( Slice u ) table ( slice_window [u] tables 0 ZSD_HUF_SIZE )
    : ~ ZsHuf h ( __zs_huf_open src from to )
    ? == . h bits 0 { ^ F } {}
    : ~ i at 0
    ~ & <= + at 8 n >= . h pos from {
        ( slice_put_u64_le lit at ( __zs_huf_five h table ) )
        = at + at 5
        ( __zs_huf_load h src )
    }
    ^ ( __zs_huf_rest h src from table lit at - n at )
}

// Four streams, one after the other from `from` on, whose lengths but the
// last's are in the six bytes there: each makes a quarter of `n` bytes, rounded
// up, and the last one what is left.
simd @ __zs_huf_four ( Slice u ) src i from i to ( Slice u ) tables ( Slice u ) lit i n → b {
    : ( Slice u ) table ( slice_window [u] tables 0 ZSD_HUF_SIZE )
    ? < - to from 10 { ^ F } {}
    : i from1 + from 6
    : i from2 + from1 ( slice_u16_le src from )
    : i from3 + from2 ( slice_u16_le src + from 2 )
    : i from4 + from3 ( slice_u16_le src + from 4 )
    : i part >> + n 3 2
    : i last - n * 3 part
    ? | >= from4 to < last 0 { ^ F } {}
    : ~ ZsHuf h1 ( __zs_huf_open src from1 from2 )
    : ~ ZsHuf h2 ( __zs_huf_open src from2 from3 )
    : ~ ZsHuf h3 ( __zs_huf_open src from3 from4 )
    : ~ ZsHuf h4 ( __zs_huf_open src from4 to )
    ? | | | == . h1 bits 0 == . h2 bits 0 == . h3 bits 0 == . h4 bits 0 { ^ F } {}
    : ( Slice u ) to2 ( slice_window [u] lit part - ( slice_len [u] lit ) part )
    : ( Slice u ) to3 ( slice_window [u] to2 part - ( slice_len [u] to2 ) part )
    : ( Slice u ) to4 ( slice_window [u] to3 part - ( slice_len [u] to3 ) part )
    : ~ i at 0
    // Eight bytes are stored for five: while they end in the stream's own
    // part. (A stream that is out may have been loaded from before its first
    // byte, by seven at most, and nothing of it is left then.)
    ~ & <= + at 8 last & & & >= . h1 pos from >= . h2 pos from1 >= . h3 pos from2 >= . h4 pos from3 {
        ( slice_put_u64_le lit at ( __zs_huf_five h1 table ) )
        ( slice_put_u64_le to2 at ( __zs_huf_five h2 table ) )
        ( slice_put_u64_le to3 at ( __zs_huf_five h3 table ) )
        ( slice_put_u64_le to4 at ( __zs_huf_five h4 table ) )
        = at + at 5
        ( __zs_huf_load h1 src )
        ( __zs_huf_load h2 src )
        ( __zs_huf_load h3 src )
        ( __zs_huf_load h4 src )
    }
    ? ! ( __zs_huf_rest h1 src from1 table lit at - part at ) { ^ F } {}
    ? ! ( __zs_huf_rest h2 src from2 table to2 at - part at ) { ^ F } {}
    ? ! ( __zs_huf_rest h3 src from3 table to3 at - part at ) { ^ F } {}
    ^ ( __zs_huf_rest h4 src from4 table to4 at - last at )
}

// A block's literals, from byte `from` on; answers where the input goes on.
@ __zs_literals inout ZsDec d ( Slice u ) src i from i to → i {
    = . d err ZSE_CORRUPT  // until all is well
    ? >= from to { ^ 0 } {}
    : i head ( __zs_ahead src to << from 3 )
    : i kind & head 3
    : i form & >> head 2 3
    : i few ? == form 1 12 ? == form 3 20 5
    : i many ? < form 2 10 ? == form 2 14 18
    : i n ? < kind 2 & >> head ? == few 5 3 4 - << 1 few 1 & >> head 4 - << 1 many 1
    : i packed ? == kind 0 n ? == kind 1 1 & >> head + 4 many - << 1 many 1
    : i at + from ? < kind 2 ? == few 5 1 ? == few 12 2 3 ? < form 2 3 ? == form 2 4 5
    : i end + at packed
    ? | > end to > n ZS_BLOCK_MAX { ^ 0 } {}
    ? < ( vec_len [u] . d lit ) + n ZSD_SLOP { ( vec_resize_zeroed [u] . d lit + n ZSD_SLOP ) } {}
    : ( Slice u ) lit ( slice_from_vec [u] . d lit )
    = . d nlit n
    ? == kind 0 { ( slice_copy [u] lit ( slice_window [u] src at n ) ) } {}
    ? == kind 1 { ( __zs_fill ( slice_window [u] lit 0 n ) ( slice_at [u] src at ) ) } {}
    ? >= kind 2 {
        : ~ i body at
        ? == kind 2 { = body ( __zs_huf_table d src at end ) } {}
        ? | < body 0 ! . d coded { ^ 0 } {}
        : ( Slice u ) table ( slice_from_vec [u] . d huf )
        ? ! ? == form 0 ( __zs_huf_one src body end table lit n ) ( __zs_huf_four src body end table lit n ) { ^ 0 } {}
    } {}
    = . d err 0
    ^ end
}

// ── Sequences ────────────────────────────────────────────────────────

// A block's sequences are read a hundred and twenty-eight at a time and then
// carried out. The first loop has no branch to guess, and the second one waits
// for no table. Two numbers go from one to the other for each: the offset's as
// it was read, and, from ZSD_ROUND on, both lengths, the match's in the high
// half.
: i ZSD_ROUND 128

// The sequences of a block while they are read.
: ZsSeq {
    i p  // where the next bits are: below this place
    i ll  // the three states
    i ml
    i of
    i left  // sequences to come
}

// The low `n` bits of `w`.
inline @ __zs_low u64 w i n → i { ^ # i & w - << # u64 1 & n 63 1 }

// Read one sequence into place `k`, wherever its bits are. The last one of a
// block has none for the next states.
@ __zs_read_one inout ZsSeq s ( Slice u ) src ( Slice i ) fse ( Slice i ) todo i k → v {
    : i le ( slice_at [i] fse & . s ll 511 )
    : i me ( slice_at [i] fse + ZSD_ML & . s ml 511 )
    : i oe ( slice_at [i] fse + ZSD_OF & . s of 255 )
    : i lx ( __zs_extra le )
    : i mx ( __zs_extra me )
    : i ox ( __zs_extra oe )
    ( slice_put [i] todo k + << 1 ox ( __zs_top ( __zs_below src . s p ) ox ) )
    = . s p - . s p ox
    : u64 w ( __zs_below src . s p )
    : i ml + ( __zs_base me ) ( __zs_top w mx )
    ( slice_put [i] todo + ZSD_ROUND k | << ml 32 + ( __zs_base le ) ( __zs_top << w mx lx ) )
    = . s p - - . s p mx lx
    = . s left - . s left 1
    ? == . s left 0 { ^ } {}
    : ~ u64 x ( __zs_below src . s p )
    = . s ll + & >> le 16 65535 ( __zs_top x ( __zs_next le ) )
    = x << x ( __zs_next le )
    = . s ml + & >> me 16 65535 ( __zs_top x ( __zs_next me ) )
    = x << x ( __zs_next me )
    = . s of + & >> oe 16 65535 ( __zs_top x ( __zs_next oe ) )
    = . s p - . s p & >> + + le me oe 8 255
}

// Read sequences into `todo`, from place `from` until `to`, and answer how far
// that went: one that does not have all its bits in one register is left.
//
// The last of the bits are lowest: those for the next states of the offset, the
// match and the literals, then the extra ones of the literals, the match and
// the offset.
simd @ __zs_read inout ZsSeq s ( Slice u ) src ( Slice i ) tables ( Slice i ) todos i from i to → i {
    : ( Slice i ) lt ( slice_window [i] tables 0 512 )
    : ( Slice i ) mt ( slice_window [i] tables ZSD_ML 512 )
    : ( Slice i ) ot ( slice_window [i] tables ZSD_OF 256 )
    : ( Slice i ) todo ( slice_window [i] todos 0 256 )
    ? < ( slice_len [u] src ) 8 { ^ from } {}
    : i last_in - ( slice_len [u] src ) 8
    : ~ i p . s p
    : ~ i lls . s ll
    : ~ i mls . s ml
    : ~ i ofs . s of
    : ~ i k from
    ~ < k to {
        : i le ( slice_at [i] lt lls )
        : i me ( slice_at [i] mt mls )
        : i oe ( slice_at [i] ot ofs )
        : i takes & + + oe me le 255
        : i at - >> + p 7 3 8
        ? > takes ZSD_WORD { break } {}
        ? > # u64 at # u64 last_in { break } {}
        // (Both ends of the word are a multiple of 64 bits from where it ends.)
        : ~ u64 w >> # u64 ( slice_u64_le src at ) & - - p & + p 7 -8 takes 63
        = p - p takes
        = ofs + & >> oe 16 65535 ( __zs_low w ( __zs_next oe ) )
        = w >> w ( __zs_next oe )
        = mls + & >> me 16 65535 ( __zs_low w ( __zs_next me ) )
        = w >> w ( __zs_next me )
        = lls + & >> le 16 65535 ( __zs_low w ( __zs_next le ) )
        = w >> w ( __zs_next le )
        : i ll + ( __zs_base le ) ( __zs_low w ( __zs_extra le ) )
        = w >> w ( __zs_extra le )
        : i ml + ( __zs_base me ) ( __zs_low w ( __zs_extra me ) )
        = w >> w ( __zs_extra me )
        ( slice_put [i] todo + ZSD_ROUND & k 127 | ll << ml 32 )
        ( slice_put [i] todo & k 127 + ( __zs_base oe ) ( __zs_low w ( __zs_extra oe ) ) )
        = k + k 1
    }
    = . s p p
    = . s ll lls
    = . s ml mls
    = . s of ofs
    ^ k
}

// Carry out the `n` sequences in `todo`, whose literals (from `used` on) and
// room have been looked after. F at one that reaches back to before the frame
// or its window.
simd @ __zs_write inout ZsDec d ( Slice i ) todos i n i used → b {
    : ( Slice i ) todo ( slice_window [i] todos 0 256 )
    : ( Slice u ) w ( slice_window [u] ( slice_from_vec [u] . d out ) . d base - ( vec_len [u] . d out ) . d base )
    : ( Slice u ) lit ( slice_from_vec [u] . d lit )
    // (Room enough for the registers below: it is there, and they need not ask.)
    ? | < ( slice_len [u] w ) 32 < ( slice_len [u] lit ) 32 { ^ F } {}
    : i window . d window
    : ~ i far 0  // negative once an offset is past the window
    : ~ i rep0 . d rep0
    : ~ i rep1 . d rep1
    : ~ i rep2 . d rep2
    : ~ i at - . d at . d base
    : ~ i from used
    : ~ i k 0
    ~ < k n {
        : i ov ( slice_at [i] todo & k 127 )
        : i both ( slice_at [i] todo + ZSD_ROUND & k 127 )
        = k + k 1
        : i ll & both 0xFFFFFFFF
        : i ml >> both 32
        : ~ i off - ov 3
        ? > ov 3 {
            = rep2 rep1
            = rep1 rep0
        } {
            // One of those used last, a place further where no literal comes
            // first; the place after the last is the latest one less 1.
            : i of - ov ? == ll 0 0 1
            = off ? == of 0 rep0 ? == of 1 rep1 ? == of 2 rep2 - rep0 1
            ? > of 1 { = rep2 rep1 } {}
            ? > of 0 { = rep1 rep0 } {}
        }
        = rep0 off
        ( slice_put_v128 w at ( slice_v128 lit from ) )
        ? > ll 16 {
            : ~ i j 16
            ~ < j ll {
                ( slice_put_v256 w + at j ( slice_v256 lit + from j ) )
                = j + j 32
            }
        } {}
        = at + at ll
        = from + from ll
        ? >= # u64 - off 1 # u64 at { ^ F } {}
        = far | far - window off
        ? >= off 32 {
            ( slice_put_v256 w at ( slice_v256 w - at off ) )
            ? > ml 32 { ( slice_copy_back w + at 32 - ml 32 off ) } {}
        } { ( slice_copy_back w at ml off ) }
        = at + at ml
    }
    = . d at + at . d base
    = . d rep0 rep0
    = . d rep1 rep1
    = . d rep2 rep2
    ^ >= far 0
}

// The sum of the lengths of `n` sequences, as in `todo`.
@ __zs_sum ( Slice i ) todo i n → i {
    : ( Slice i ) both ( slice_window [i] todo ZSD_ROUND n )
    : ~ i sum 0
    : ~ i k 0
    ~ < k ( slice_len [i] both ) { = sum + sum ( slice_at [i] both k ) = k + k 1 }
    ^ sum
}

// The error of a block that began at `start` and makes too many bytes.
@ __zs_over inout ZsDec d i start i size → i {
    : i room - . d limit start
    ? >= room ZS_BLOCK_MAX { ^ ZSE_CORRUPT } {}
    ^ ? & >= size 0 <= - + . d base size start room ZSE_CORRUPT ZSE_LARGE
}

// The most bytes that may be made by the end of a block that begins now: of a
// frame that makes `size`, or does not say how many (-1).
@ __zs_most inout ZsDec d i size → i {
    : i block + . d at ? < - . d limit . d at ZS_BLOCK_MAX - . d limit . d at ZS_BLOCK_MAX
    ? < size 0 { ^ block } {}
    ^ ? < - block . d base size block + . d base size
}

// The sequences from byte `from` to `to`, which with the literals make the
// block.
@ __zs_sequences inout ZsDec d ( Slice u ) src i from i to i size → v {
    : i head ( __zs_ahead src to << from 3 )
    : i h & head 255
    : i n ? < h 128 h ? < h 255 | << - h 128 8 & >> head 8 255 + & >> head 8 65535 0x7F00
    : ~ i pos + from ? < h 128 1 ? < h 255 2 3
    : i start . d at
    : i most ( __zs_most d size )
    : ~ ZsSeq s @ ZsSeq { 0 0 0 0 n }
    : ~ i used 0
    = . d err ZSE_CORRUPT  // until all is well
    ? ? == n 0 != pos to >= pos to { ^ } {}
    ? > n 0 {
        : i modes ( slice_byte src pos )
        ? != & modes 3 0 { ^ } {}
        = . d err 0
        = pos ( __zs_seq_table d src + pos 1 to ZSD_FOR_LL >> modes 6 )
        ? == . d err 0 { = pos ( __zs_seq_table d src pos to ZSD_FOR_OF & >> modes 4 3 ) } {}
        ? == . d err 0 { = pos ( __zs_seq_table d src pos to ZSD_FOR_ML & >> modes 2 3 ) } {}
        ? != . d err 0 { ^ } {}
        = . d err ZSE_CORRUPT
        : i p ( __zs_last_bit src pos to )
        ? == p 0 { ^ } {}
        : u64 bits ( __zs_below src p )
        = . s ll ( __zs_top bits . d lllog )
        = . s of ( __zs_top << bits & . d lllog 63 . d oflog )
        = . s ml ( __zs_top << bits & + . d lllog . d oflog 63 . d mllog )
        = . s p - p + + . d lllog . d oflog . d mllog
        : ( Slice i ) todo ( slice_window [i] ( slice_from_vec [i] . d nums ) 0 256 )
        ~ > . s left 0 {
            : i round ? < . s left ZSD_ROUND . s left ZSD_ROUND
            : i most_read ? == round . s left - round 1 round
            : ~ i k 0
            ~ < k round {
                : i from k
                = k ( __zs_read s src ( slice_from_vec [i] . d fse ) todo k most_read )
                = . s left - . s left - k from
                ? < k round { ( __zs_read_one s src ( slice_from_vec [i] . d fse ) todo k ) = k + k 1 } {}
            }
            : i sum ( __zs_sum todo round )
            : i takes & sum 0xFFFFFFFF
            : i makes + takes >> sum 32
            ? > takes - . d nlit used { ^ } {}
            ? > makes - most . d at { = . d err ( __zs_over d start size ) ^ } {}
            ( __zs_room d makes F )
            ? ! ( __zs_write d todo round used ) { ^ } {}
            = used + used takes
        }
        ? != . s p << pos 3 { ^ } {}
    } {}
    // The literals that no sequence took are the block's end.
    : i tail - . d nlit used
    ? > tail - most . d at { = . d err ( __zs_over d start size ) ^ } {}
    ( __zs_room d tail F )
    ( slice_copy [u] ( slice_window [u] ( slice_from_vec [u] . d out ) . d at tail ) ( slice_window [u] ( slice_from_vec [u] . d lit ) used tail ) )
    = . d at + . d at tail
    = . d err 0
}

// ── Blocks and frames ────────────────────────────────────────────────

@ __zs_fill ( Slice u ) s u x → v {
    : ~ i k 0
    ~ < k ( slice_len [u] s ) { ( slice_put [u] s k x ) = k + k 1 }
}

// The blocks of a frame that makes `size` bytes, or does not say (-1).
@ __zs_blocks inout ZsDec d ( Slice u ) src i size → v {
    : i n ( slice_len [u] src )
    : ~ b last F
    ~ ! last {
        ? > + . d pos 3 n { = . d err ZSE_TRUNC ^ } {}
        : i head & ( __zs_ahead src n << . d pos 3 ) 0xFFFFFF
        : i at + . d pos 3
        = last == & head 1 1
        : i kind & >> head 1 3
        : i long >> head 3
        // (The size of a repeated byte's block is the one it makes.)
        : i end + at ? == kind 1 1 long
        ? > end n { = . d err ZSE_TRUNC ^ } {}
        ? | == kind 3 > long ZS_BLOCK_MAX { = . d err ZSE_CORRUPT ^ } {}
        ? == kind 2 {
            : i then ( __zs_literals d src at end )
            ? == . d err 0 { ( __zs_sequences d src then end size ) } {}
            ? != . d err 0 { ^ } {}
        } {
            ? > long - ( __zs_most d size ) . d at { = . d err ( __zs_over d . d at size ) ^ } {}
            ( __zs_room d long F )
            : ( Slice u ) to ( slice_window [u] ( slice_from_vec [u] . d out ) . d at long )
            ? == kind 0 { ( slice_copy [u] to ( slice_window [u] src at long ) ) } { ( __zs_fill to ( slice_at [u] src at ) ) }
            = . d at + . d at long
        }
        = . d pos end
    }
}

// The bytes of the content's size in a frame's header that begins with `about`.
inline @ _zstd_size_bytes i about → i {
    : i form >> about 6
    ^ ? == form 0 & >> about 5 1 << 1 form
}

// The size in the `n` bytes from `at` on.
@ _zstd_size ( Slice u ) src i at i n → i {
    ? == n 8 { ^ ( slice_u64_le src at ) } {}
    ? == n 4 { ^ ( slice_u32_le src at ) } {}
    ? == n 2 { ^ + ( slice_u16_le src at ) 256 } {}
    ^ ( slice_byte src at )
}

@ __zs_frame inout ZsDec d ( Slice u ) src → v {
    : i n ( slice_len [u] src )
    ? >= . d pos n { = . d err ZSE_TRUNC ^ } {}
    : i about ( slice_byte src . d pos )
    ? != & about 8 0 { = . d err ZSE_CORRUPT ^ } {}
    : b single != & about 32 0
    : i at + . d pos ? single 1 2
    ? > at n { = . d err ZSE_TRUNC ^ } {}
    // A dictionary is named: without it the bytes would be wrong.
    ? != & about 3 0 { = . d err ZSE_UNSUP ^ } {}
    : i bytes ( _zstd_size_bytes about )
    ? > + at bytes n { = . d err ZSE_TRUNC ^ } {}
    : i size ? == bytes 0 -1 ( _zstd_size src at bytes )
    ? single { = . d window size } {
        : i w ( slice_byte src - at 1 )
        : i base << 1 + 10 >> w 3
        = . d window + base * >> base 3 & w 7
    }
    = . d pos + at bytes
    = . d base . d at
    = . d rep0 1
    = . d rep1 4
    = . d rep2 8
    = . d coded F
    = . d lllog -1
    = . d mllog -1
    = . d oflog -1
    // The whole frame's room at once, where its size is one that so many bytes
    // can make: the shortest block has four, and a size past 2^63 is negative.
    ? > bytes 0 {
        ? | < size 0 > / size ZS_BLOCK_MAX / - n . d pos 4 { = . d err ? > # u64 size # u64 - . d limit . d at ZSE_LARGE ZSE_CORRUPT ^ } {}
        ? > size - . d limit . d at { = . d err ZSE_LARGE ^ } {}
        ( __zs_room d size T )
    } {}
    ( __zs_blocks d src size )
    ? != . d err 0 { ^ } {}
    ? & >= size 0 != - . d at . d base size { = . d err ZSE_CORRUPT ^ } {}
    ? != & about 4 0 {
        ? > + . d pos 4 n { = . d err ZSE_TRUNC ^ } {}
        : i want ( slice_u32_le src . d pos )
        = . d pos + . d pos 4
        : i got ( xxh64_slice ( slice_window [u] ( slice_from_vec [u] . d out ) . d base - . d at . d base ) 0 )
        ? != & got 0xFFFFFFFF want { = . d err ZSE_CKSUM } {}
    } {}
}

// Every frame of `src`, one after another; those that carry something for
// someone else are passed over.
@ _zstd_run inout ZsDec d ( Slice u ) src → v {
    : i n ( slice_len [u] src )
    ~ & == . d err 0 < . d pos n {
        ? > + . d pos 4 n { = . d err ZSE_TRUNC ^ } {}
        : i magic ( slice_u32_le src . d pos )
        ? == magic ZS_MAGIC {
            = . d pos + . d pos 4
            ( __zs_frame d src )
        } {
            ? | < magic ZS_SKIP_LO > magic ZS_SKIP_HI { = . d err ZSE_MAGIC ^ } {}
            ? > + . d pos 8 n { = . d err ZSE_TRUNC ^ } {}
            : i end + + . d pos 8 ( slice_u32_le src + . d pos 4 )
            ? > end n { = . d err ZSE_TRUNC ^ } {}
            = . d pos end
        }
    }
}
