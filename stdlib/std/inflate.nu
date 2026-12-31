// stdlib/std/inflate.nu — the DEFLATE decoder (RFC 1951) under
// std/deflate.nu, which has its public calls.
//
// A block's two codes become tables of 32-bit entries, indexed by the next
// bits of the input: 11 for literals and lengths, 10 for distances, a second
// table behind an entry whose codes are longer. An entry holds all that is to
// be done for its symbol, so a length or a distance and its extra bits leave
// the bit buffer in one step (the layout is libdeflate's, by Eric Biggers).
//
// Bytes are decoded into the buffer that is handed over, which is kept ahead
// of them: a match copies whole registers, past its end.
//
// Where the input and the buffer both have room for any one symbol,
// `__infl_fast` decodes without asking after each; the last bytes of either go
// through `__infl_step`, a symbol at a time, and only there is an error of the
// input's end decided.
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`

: | DeflateErr {
    DeflateBadBlock
    DeflateBadCode
    DeflateBadLength
    DeflateBadDist
    DeflateTruncated
    DeflateOther
    DeflateLimit
}

// What went wrong, in Infl.err.
: i INFL_BLOCK 1
: i INFL_CODE 2
: i INFL_LENGTH 3
: i INFL_DIST 4
: i INFL_CUT 5
: i INFL_LIMIT 6

@ _infl_err i e → DeflateErr {
    ? == e INFL_BLOCK { ^ # DeflateErr DeflateBadBlock } {}
    ? == e INFL_CODE { ^ # DeflateErr DeflateBadCode } {}
    ? == e INFL_LENGTH { ^ # DeflateErr DeflateBadLength } {}
    ? == e INFL_DIST { ^ # DeflateErr DeflateBadDist } {}
    ? == e INFL_CUT { ^ # DeflateErr DeflateTruncated } {}
    ? == e INFL_LIMIT { ^ # DeflateErr DeflateLimit } {}
    ^ # DeflateErr DeflateOther
}

: Infl {
    i pos  // the next byte of the input
    u64 bits  // read ahead, the next bit lowest
    i cnt  // …how many of them count
    i err
    ( Vec u ) out  // what went before, the bytes produced, and room ahead
    i at  // …where the next byte goes
    i base  // …where the first one went
    i limit  // how many bytes may be produced; -1: any number
    i window  // how far back a match may reach
    i pause  // a block stops where `at` has come so far, to go on in the next call
    b more  // the input goes on: a block stops before it wants what is not there
}

// No symbol of a block, a length with its distance, takes more bits.
: i INFL_SYMBOL_BITS 48

// The room ahead of `at` for one round of the loops below, whatever an entry's
// bytes could say: four of them, a word and a register.
: i INFL_SLOP 1088

// ── The tables ───────────────────────────────────────────────────────
//
//   bits 0-7    how many bits the symbol takes, extra bits and all
//   bits 8-12   how many of them are its code (in a link: how many index the
//               second table)
//   bits 16-30  a byte, a length's or a distance's base, or where the second
//               table starts
//   bit 31      a literal
//   bit 15      no byte, length or distance: with bit 14 a link, with bit 13
//               the end of the block, else a code that stands for nothing

: i INFL_LIT 2147483648
: i INFL_ODD 32768
: i INFL_LINK 16384
: i INFL_END 8192

: i INFL_LIT_BITS 11
: i INFL_DIST_BITS 10
// As large as each can get: 288 codes of up to 15 bits behind 11, 32 behind 10
// (zlib's examples/enough.c).
: i INFL_LIT_SIZE 2342
: i INFL_DIST_SIZE 1074

// Which code a table is for.
: i INFL_FOR_LIT 0
: i INFL_FOR_DIST 1
: i INFL_FOR_LENS 2

// The entry of `sym`, of whose code `n` bits are still to be taken.
@ __infl_entry i use i sym i n → i {
    : i plain | << n 8 n
    ? == use INFL_FOR_LENS { ^ | << sym 16 plain } {}
    ? == use INFL_FOR_DIST {
        ? >= sym 30 { ^ | INFL_ODD plain } {}
        : i extra ? < sym 4 0 - >> sym 1 1
        : i base ? < sym 4 + sym 1 + 1 << + 2 & sym 1 extra
        ^ + | << base 16 plain extra
    } {}
    ? < sym 256 { ^ | INFL_LIT | << sym 16 plain } {}
    ? == sym 256 { ^ | | INFL_ODD INFL_END plain } {}
    : i k - sym 257
    ? >= k 29 { ^ | INFL_ODD plain } {}
    : i extra ? | < k 8 == k 28 0 - >> k 2 1
    : i base ? < k 8 + k 3 ? == k 28 258 + 3 << + 4 & k 3 extra
    ^ + | << base 16 plain extra
}

// A code laid out for the tables below, `INFL_CODE_SIZE` numbers:
//
//   0-16     where the symbols of each length begin, 1 to 16
//   17-304   the symbols, by their code's length and then by number: in the
//            order of their codes
//   305-592  those codes, as the input has them: a code comes most significant
//            bit first into a stream that is read from the lowest one
: i INFL_CODE_SIZE 593

// The code whose lengths are `lens`. F where they make none: every bit string
// has to begin with a symbol, but that a distance code may have a single one,
// of one bit, or none, and so may a literal code have one.
@ __infl_sort ( Slice u ) lens i use ( Slice i ) code → b {
    : i n ( slice_len [u] lens )
    : ( Slice i ) from ( slice_window [i] code 0 17 )
    : ( Slice i ) syms ( slice_window [i] code 17 288 )
    : ( Slice i ) words ( slice_window [i] code 305 288 )
    : ~ i k 0
    ~ < k 17 { ( slice_put [i] from k 0 ) = k + k 1 }
    = k 0
    ~ < k n {
        : i l & # i ( slice_at [u] lens k ) 15
        ( slice_put [i] from l + ( slice_at [i] from l ) 1 )
        = k + k 1
    }
    : ~ i left 1
    : ~ i used 0
    : ~ i l 1
    ~ < l 16 {
        : i c ( slice_at [i] from l )
        ( slice_put [i] from l used )
        = used + used c
        = left - << left 1 c
        ? < left 0 { ^ F } {}
        = l + l 1
    }
    ( slice_put [i] from 16 used )
    ? > left 0 {
        ? == use INFL_FOR_LENS { ^ F } {}
        ? ! | & == used 1 == ( slice_at [i] from 2 ) 1 & == used 0 == use INFL_FOR_DIST { ^ F } {}
    } {}
    // (Each length's beginning counts on while its symbols are placed, up to
    // the next one's, and all are put back.)
    = k 0
    ~ < k n {
        : i l & # i ( slice_at [u] lens k ) 15
        ? > l 0 {
            : i to ( slice_at [i] from l )
            ( slice_put [i] syms to k )
            ( slice_put [i] from l + to 1 )
        } {}
        = k + k 1
    }
    = l 15
    ~ > l 1 { ( slice_put [i] from l ( slice_at [i] from - l 1 ) ) = l - l 1 }
    ( slice_put [i] from 1 0 )
    : ~ i word 0
    = k 0
    ~ < l 16 {
        : i end ( slice_at [i] from + l 1 )
        ~ < k end {
            ( slice_put [i] words k word )
            = word ( __infl_next_code word l )
            = k + k 1
        }
        = l + l 1
    }
    ^ T
}

// The table for `code`, up to `bits` bits of it looked up at once. It grows a
// bit at a time: a table for the next l bits is the one for l - 1 twice over,
// with the codes of l bits put in.
@ __infl_table ( Slice i ) code i use i bits ( Slice u32 ) table → v {
    : ( Slice i ) from ( slice_window [i] code 0 17 )
    : ( Slice i ) syms ( slice_window [i] code 17 288 )
    : ( Slice i ) words ( slice_window [i] code 305 288 )
    ( slice_put [u32] table 0 # u32 | INFL_ODD 15 )
    : ~ i k 0
    : ~ i l 1
    ~ <= l bits {
        : i half << 1 - l 1
        ( slice_move [u32] table 0 half half )
        : i stop ( slice_at [i] from + l 1 )
        ~ < k stop {
            ( slice_put [u32] table ( slice_at [i] words k ) # u32 ( __infl_entry use ( slice_at [i] syms k ) l ) )
            = k + k 1
        }
        = l + l 1
    }
    // The longer codes: each set of them that shares its first `bits` gets a
    // table as large as the set needs.
    : i size << 1 bits
    : ~ i prefix -1
    : ~ i start 0
    : ~ i end size
    ~ < l 16 {
        : i stop ( slice_at [i] from + l 1 )
        ~ < k stop {
            : i word ( slice_at [i] words k )
            : i low & word - size 1
            ? != low prefix {
                = prefix low
                = start end
                : ~ i sub - l bits
                : ~ i room - stop k
                ~ < room << 1 sub {
                    = sub + sub 1
                    : i at + bits sub
                    = room + << room 1 - ( slice_at [i] from + at 1 ) ( slice_at [i] from at )
                }
                = end + start << 1 sub
                ( slice_put [u32] table low # u32 | | | << start 16 << sub 8 bits | INFL_ODD INFL_LINK )
            } {}
            : u32 e # u32 ( __infl_entry use ( slice_at [i] syms k ) - l bits )
            : ~ i j + start >> word bits
            ~ < j end { ( slice_put [u32] table j e ) = j + j << 1 - l bits }
            = k + k 1
        }
        = l + l 1
    }
}

// The code after `code`, of `len` bits, both bit-reversed: one is added from
// the top bit down.
@ __infl_next_code i code i len → i {
    : i open ^^ code - << 1 len 1
    : i bit << 1 & - 63 ( nurl_clz # u64 open ) 63
    ^ | & code - bit 1 bit
}

// ── The output ───────────────────────────────────────────────────────

// A decoder that may produce `limit` bytes (-1: any number) and is expected
// to produce about `cap`; `history` is what a match may reach back to.
@ _infl_new i cap i limit i window ( Slice u ) history → Infl {
    : i before ( slice_len [u] history )
    : ( Vec u ) out ( vec_zeroed [u] + + before ? < cap INFL_CHUNK cap INFL_CHUNK INFL_SLOP )
    ( slice_copy [u] ( slice_from_vec [u] out ) history )
    ^ @ Infl { 0 0 0 0 out before before limit window 9223372036854775807 F }
}

// Whether `n` more bytes are within the limit.
@ __infl_may inout Infl s i n → b {
    ? < . s limit 0 { ^ T } {}
    ? > n - . s limit - . s at . s base { = . s err INFL_LIMIT ^ F } {}
    ^ T
}

// `n` free bytes ahead of `at`, a chunk where there are fewer. They hold what
// the memory held: clearing them is a twelfth of the whole decoding. No byte
// from `at` on is ever looked at (a distance goes back from there, and what a
// register copies past the end of a match is written again or cut off), and
// _infl_bytes hands over those before it.
@ __infl_room inout Infl s i n → v {
    ? >= - ( vec_len [u] . s out ) . s at n { ^ } {}
    : i more ? < . s at INFL_CHUNK . s at INFL_CHUNK
    : i size + + . s at ? < more n n more INFL_SLOP
    ( vec_reserve [u] . s out - size ( vec_len [u] . s out ) )
    ( vec_set_len [u] . s out size )
}

// Every byte produced; what went before them is left out.
@ _infl_bytes sink Infl s → ( Vec u ) {
    : ( Vec u ) out . s out
    ? > . s base 0 { ^ ( slice_to_vec [u] ( slice_window [u] ( slice_from_vec [u] out ) . s base - . s at . s base ) ) } {}
    ( vec_truncate [u] out . s at )
    ? > / ( vec_cap [u] out ) 2 . s at { ( vec_shrink_to_fit [u] out ) } {}
    ^ out
}

// ── Symbols ──────────────────────────────────────────────────────────

// Bits for the next `n`, 48 at most, while the input has them.
@ __infl_fill inout Infl s ( Slice u ) src i n → v {
    ~ & < . s cnt n < . s pos ( slice_len [u] src ) {
        = . s bits | . s bits << # u64 ( slice_at [u] src . s pos ) & . s cnt 63
        = . s pos + . s pos 1
        = . s cnt + . s cnt 8
    }
}

@ __infl_drop inout Infl s i n → v {
    = . s bits >> . s bits & n 63
    = . s cnt - . s cnt n
}

// The next `n` bits, or an error where the input ends before them.
@ __infl_take inout Infl s ( Slice u ) src i n → i {
    ? != . s err 0 { ^ 0 } {}
    ( __infl_fill s src n )
    ? < . s cnt n { = . s err INFL_CUT ^ 0 } {}
    : i x & # i . s bits - << 1 n 1
    ( __infl_drop s n )
    ^ x
}

// The entry for the next symbol, its link followed: what is left to take of
// it lies next in `bits`. An error, and 0, where the input ends inside it.
@ __infl_look inout Infl s ( Slice u ) src ( Slice u32 ) table i bits → i {
    ( __infl_fill s src 48 )
    : ~ i e # i ( slice_at [u32] table & # i . s bits - << 1 bits 1 )
    ? != & e INFL_LINK 0 {
        ? < . s cnt bits { = . s err INFL_CUT ^ 0 } {}
        ( __infl_drop s bits )
        = e # i ( slice_at [u32] table + >> e 16 & # i . s bits - << 1 & >> e 8 31 1 )
    } {}
    ? > & e 255 . s cnt { = . s err INFL_CUT ^ 0 } {}
    ^ e
}

// Base and extra bits of the length or distance `e`, which are taken.
@ __infl_value inout Infl s i e → i {
    : i n & e 255
    : i x + & >> e 16 32767 >> & # i . s bits - << 1 n 1 & >> e 8 31
    ( __infl_drop s n )
    ^ x
}

// One symbol, every step of it checked. T at the end of the block.
@ __infl_step inout Infl s ( Slice u ) src ( Slice u32 ) lit ( Slice u32 ) dist → b {
    : i e ( __infl_look s src lit INFL_LIT_BITS )
    ? != . s err 0 { ^ F } {}
    ? != & e INFL_LIT 0 {
        ( __infl_drop s & e 255 )
        ? ( __infl_may s 1 ) {
            ( vec_put [u] . s out . s at # u & >> e 16 255 )
            = . s at + . s at 1
        } {}
        ^ F
    } {}
    ? != & e INFL_ODD 0 {
        ( __infl_drop s & e 255 )
        ? != & e INFL_END 0 { ^ T } {}
        = . s err INFL_CODE
        ^ F
    } {}
    : i length ( __infl_value s e )
    : i d ( __infl_look s src dist INFL_DIST_BITS )
    ? != . s err 0 { ^ F } {}
    ? != & d INFL_ODD 0 { = . s err INFL_DIST ^ F } {}
    : i back ( __infl_value s d )
    ? | > back . s at > back . s window { = . s err INFL_DIST ^ F } {}
    ? ! ( __infl_may s length ) { ^ F } {}
    : ~ i k 0
    ~ < k length {
        ( vec_put [u] . s out + . s at k ( vec_at [u] . s out - + . s at k back ) )
        = k + k 1
    }
    = . s at + . s at length
    ^ F
}

// The reader while no end is near: bits, how many, the next byte of the input
// and of the output, this one from a place `from` in the buffer. (`bits` may hold more than `cnt` says: a refill reads
// eight bytes and counts the whole ones that fit; the rest is read again.)
: InflAt {
    u64 bits
    i cnt
    i pos
    i at
    i stop  // 0: go on; 1: the block's end; else, less 1, an error
}

inline @ __infl_refill inout InflAt a ( Slice u ) src → v {
    = . a bits | . a bits << # u64 ( slice_u64_le src . a pos ) & . a cnt 63
    = . a pos + . a pos >> ^^ . a cnt 63 3
    = . a cnt | . a cnt 56
}

inline @ __infl_skip inout InflAt a i n → v {
    = . a bits >> . a bits & n 63
    = . a cnt - . a cnt & n 63
}

// The rest of a match of `length` bytes: its distance, and the bytes. (Of the
// bits, 28 at the most.)
inline @ __infl_back inout InflAt a ( Slice u ) w ( Slice u32 ) dist i length i window → v {
    : ~ i d # i ( slice_at [u32] dist & # i . a bits 1023 )
    ? != & d INFL_LINK 0 {
        ( __infl_skip a INFL_DIST_BITS )
        = d # i ( slice_at [u32] dist + & >> d 16 32767 & # i . a bits - << 1 & >> d 8 31 1 )
    } {}
    ? != & d INFL_ODD 0 { = . a stop + 1 INFL_DIST ^ } {}
    : i back + & >> d 16 32767 & # i >> & . a bits - << # u64 1 & d 63 1 & >> d 8 31 8191
    ( __infl_skip a d )
    ? | > back . a at > back window { = . a stop + 1 INFL_DIST ^ } {}
    ( slice_copy_back w . a at length back )
    = . a at + . a at length
}

// Up to three literals, or two and a match, right after a refill.
inline @ __infl_symbols inout InflAt a ( Slice u ) src ( Slice u ) w ( Slice u32 ) lit ( Slice u32 ) dist i window → v {
    : ~ i e # i ( slice_at [u32] lit & # i . a bits 2047 )
    ? != & e INFL_LIT 0 {
        ( __infl_skip a e )
        ( slice_put [u] w . a at # u & >> e 16 255 )
        = . a at + . a at 1
        = e # i ( slice_at [u32] lit & # i . a bits 2047 )
        ? != & e INFL_LIT 0 {
            ( __infl_skip a e )
            ( slice_put [u] w . a at # u & >> e 16 255 )
            = . a at + . a at 1
            = e # i ( slice_at [u32] lit & # i . a bits 2047 )
        } {}
    } {}
    ? != & e INFL_LINK 0 {
        ( __infl_skip a INFL_LIT_BITS )
        = e # i ( slice_at [u32] lit + & >> e 16 32767 & # i . a bits - << 1 & >> e 8 31 1 )
    } {}
    ? != & e INFL_LIT 0 {
        ( __infl_skip a e )
        ( slice_put [u] w . a at # u & >> e 16 255 )
        = . a at + . a at 1
        ^
    } {}
    ? != & e INFL_ODD 0 {
        ( __infl_skip a e )
        = . a stop ? != & e INFL_END 0 1 + 1 INFL_CODE
        ^
    } {}
    : i length + & >> e 16 32767 # i >> & . a bits - << # u64 1 & e 63 1 & >> e 8 31
    ( __infl_skip a e )
    ( __infl_refill a src )
    ( __infl_back a w dist length window )
}

inline @ __infl_at inout Infl s i from → InflAt { ^ @ InflAt { . s bits . s cnt . s pos - . s at from 0 } }

inline @ __infl_from inout Infl s InflAt a i from → v {
    = . s bits & . a bits - << # u64 1 & . a cnt 63 1
    = . s cnt . a cnt
    = . s pos . a pos
    = . s at + . a at from
    ? > . a stop 1 { = . s err - . a stop 1 } {}
}

// How far `at` may be for one more round: within the buffer and the limit.
@ __infl_last_at inout Infl s → i {
    : i last - ( vec_len [u] . s out ) INFL_SLOP
    ? < . s limit 0 { ^ last } {}
    : i most - + . s base . s limit INFL_SLOP
    ^ ? < most last most last
}

// Symbols, as long as the input holds sixteen bytes more, the buffer and the
// limit have room for a round, and `at` is below `until`. T at the end of the
// block.
simd @ __infl_fast inout Infl s ( Slice u ) src ( Slice u32 ) lits ( Slice u32 ) dists i until → b {
    : ( Slice u32 ) lit ( slice_window [u32] lits 0 INFL_LIT_SIZE )
    : ( Slice u32 ) dist ( slice_window [u32] dists 0 INFL_DIST_SIZE )
    : ( Slice u ) w ( slice_from_vec [u] . s out )
    : i window . s window
    : i last_in - ( slice_len [u] src ) 16
    : i room ( __infl_last_at s )
    : i last_at ? < until room until room
    : ~ InflAt a ( __infl_at s 0 )
    ~ & & <= . a pos last_in <= . a at last_at == . a stop 0 {
        ( __infl_refill a src )
        ( __infl_symbols a src w lit dist window )
    }
    ( __infl_from s a 0 )
    ^ == . a stop 1
}

// ── Several symbols a step ───────────────────────────────────────────
//
// In a long block the next 12 bits mostly hold more than one symbol. A third
// table says what: one to three literals, or a match with up to three before
// it, whose length and distance code lie within the 12 bits (the distance's
// extra bits may lie behind them) and which is at most 32 bytes long and at
// least as far back. All of these are one step that does not branch: four bytes
// written, then 32 copied, of which the entry says how many count.
//
// How many bits a step takes stands by itself, a byte each: finding the next
// step waits for nothing else, and those 4 KiB stay in the nearest cache where
// the whole table would not. It has bit 7 set where there is no such step: 128
// and the bits of a length alone, extra bits and all, whose distance the
// second table has, or 255 for what __infl_rare has to see to. The rest of
// an entry is eight bytes, behind them:
//
//   0-1  the distance's base (or the length's)
//   2    where among the bits its extra bits begin
//   3    how many literals
//   4-6  the literals
//   7    the match's length, or 0

: i INFL_WIDE_BITS 12
: i INFL_WIDE_SIZE 4096
: i INFL_WIDE_BYTES 36864
: i INFL_NONE 255
// Where literals' step copies 32 bytes from, of which none counts.
: i INFL_NO_MATCH 1024
// __infl_wide sees the buffer from this far before `at`, which is 32 KiB and
// as much as the fields could add to them: every distance is inside. It goes
// on for a chunk at the most, so that the size of what it sees is known and
// none of its reads and writes needs a check.
: i INFL_KEEP 40960
: i INFL_CHUNK 65536
: i INFL_SEEN 107584

// The third table and what it is made with, kept from block to block.
: InflWide {
    ( Vec u ) table
    ( Vec i ) keys
    ( Vec i ) steps
}

// What the first `l` bits of the input say in the table: the step `y`, of
// `bits` bits.
inline @ __infl_wide_put ( Slice u ) wide i word i bits i y → v {
    ( slice_put [u] wide word # u bits )
    ( slice_put_u64_le wide + INFL_WIDE_SIZE << word 3 y )
}

// The table for l - 1 bits twice over.
@ __infl_wide_twice ( Slice u ) wide i l → v {
    : i half << 1 - l 1
    ( slice_move [u] wide 0 half half )
    ( slice_move [u] wide INFL_WIDE_SIZE + INFL_WIDE_SIZE << half 3 << half 3 )
}

// The third table, for a code whose two parts have the lengths `lens` and
// `dlens`. It grows a bit at a time: a table for the next l bits is the one
// for l - 1 twice over, with the steps of exactly l bits put in: a symbol of l
// bits, a literal before a step of fewer, a length and a distance of l bits
// together. From `most` bits on it is only doubled.
@ __infl_widen inout InflWide x ( Slice i ) code ( Slice i ) dcode i most → v {
    ( vec_resize_zeroed [u] . x table INFL_WIDE_BYTES )
    // (No two steps of l bits are the same bits: fewer than 2^l of them.)
    ( vec_resize_zeroed [i] . x keys INFL_WIDE_SIZE )
    ( vec_resize_zeroed [i] . x steps INFL_WIDE_SIZE )
    : ( Slice u ) wide ( slice_window [u] ( slice_from_vec [u] . x table ) 0 INFL_WIDE_BYTES )
    : ( Slice i ) keys ( slice_window [i] ( slice_from_vec [i] . x keys ) 0 INFL_WIDE_SIZE )
    : ( Slice i ) steps ( slice_window [i] ( slice_from_vec [i] . x steps ) 0 INFL_WIDE_SIZE )
    : ( Slice i ) lit ( slice_window [i] code 0 17 )
    : ( Slice i ) syms ( slice_window [i] code 17 288 )
    : ( Slice i ) words ( slice_window [i] code 305 288 )
    : ( Slice i ) dist ( slice_window [i] dcode 0 17 )
    : ( Slice i ) dsyms ( slice_window [i] dcode 17 288 )
    : ( Slice i ) dwords ( slice_window [i] dcode 305 288 )
    // Where in each length the literals end, and where its steps begin.
    : ( Vec i ) rows ( vec_zeroed [i] 34 )
    : ( Slice i ) len ( slice_window [i] ( slice_from_vec [i] rows ) 0 17 )
    : ( Slice i ) begin ( slice_window [i] ( slice_from_vec [i] rows ) 17 17 )
    : ~ i least 0  // the shortest literal
    : ~ i l 15
    ~ > l 0 {
        : ~ i to ( slice_at [i] lit + l 1 )
        : i first ( slice_at [i] lit l )
        ~ & > to first >= ( slice_at [i] syms - to 1 ) 256 { = to - to 1 }
        ( slice_put [i] len l to )
        ? > to first { = least l } {}
        = l - l 1
    }
    ( __infl_wide_put wide 0 INFL_NONE 0 )
    : ~ i made 0
    = l 1
    ~ <= l most {
        ( __infl_wide_twice wide l )
        ( slice_put [i] begin l made )
        // (A step is noted where the shortest literal still fits before it.)
        : b keep <= l - most least
        // One symbol: a literal, a length, or what __infl_rare is for.
        : ~ i k ( slice_at [i] lit l )
        : i lits_end ( slice_at [i] len l )
        ~ < k lits_end {
            : i y | | | << ( slice_at [i] syms k ) 32 << 1 24 << l 16 INFL_NO_MATCH
            : i word ( slice_at [i] words k )
            ( __infl_wide_put wide word l y )
            ? keep {
                ( slice_put [i] keys made | << word 8 l )
                ( slice_put [i] steps made y )
                = made + made 1
            } {}
            = k + k 1
        }
        : i lens_end ( slice_at [i] lit + l 1 )
        ~ < k lens_end {
            : i e ( __infl_entry INFL_FOR_LIT ( slice_at [i] syms k ) l )
            ( __infl_wide_put wide ( slice_at [i] words k ) ? != & e INFL_ODD 0 INFL_NONE | 128 & e 63 | << l 16 >> e 16 )
            = k + k 1
        }
        : ~ i w 1
        ~ < w l {
            // A literal of w bits, then a step of the rest.
            : i a ( slice_at [i] lit w )
            : i a_end ( slice_at [i] len w )
            ? < a a_end {
                : ~ i p ( slice_at [i] begin - l w )
                : i p_end ( slice_at [i] begin + - l w 1 )
                ~ < p p_end {
                    : i y ( slice_at [i] steps p )
                    // (Three literals there: no room.)
                    ? < & >> y 24 255 3 {
                        : i key ( slice_at [i] keys p )
                        : i bits + w & key 255
                        : i rest << >> key 8 w
                        // Its literals make way for one, and it is one more.
                        : i base + + & y -72057589742960641 << & >> y 32 65535 40 + << 1 24 << w 16
                        : ~ i j a
                        ~ < j a_end {
                            : i word | rest ( slice_at [i] words j )
                            : i z | base << ( slice_at [i] syms j ) 32
                            ( __infl_wide_put wide word bits z )
                            ? keep {
                                ( slice_put [i] keys made | << word 8 bits )
                                ( slice_put [i] steps made z )
                                = made + made 1
                            } {}
                            = j + j 1
                        }
                    } {}
                    = p + p 1
                }
            } {}
            // A length of w bits and its extra bits, then a distance's code.
            = k a_end
            : i k_end ( slice_at [i] lit + w 1 )
            ~ < k k_end {
                : i e ( __infl_entry INFL_FOR_LIT ( slice_at [i] syms k ) w )
                : i t & e 63
                ? & & < t l == & e INFL_ODD 0 <= >> e 16 32 {
                    : i word ( slice_at [i] words k )
                    : i base >> e 16
                    : i some << 1 - t w
                    : i c_end ( slice_at [i] dist + - l t 1 )
                    : ~ i c ( slice_at [i] dist - l t )
                    ~ < c c_end {
                        : i d ( __infl_entry INFL_FOR_DIST ( slice_at [i] dsyms c ) l )
                        ? == & d INFL_ODD 0 {
                            : i rest | word << ( slice_at [i] dwords c ) t
                            : ~ i v 0
                            : i longest ? < >> d 16 32 >> d 16 32
                            ~ & < v some <= + base v longest {
                                : i key | rest << v w
                                : i e + INFL_WIDE_SIZE << key 3
                                ( slice_put [u] wide key # u & d 63 )
                                ( slice_put_u32_le wide e | << l 16 >> d 16 )
                                ( slice_put [u] wide + e 7 # u + base v )
                                ? keep {
                                    : i z | | << + base v 56 << l 16 >> d 16
                                    ( slice_put [i] keys made | << key 8 & d 63 )
                                    ( slice_put [i] steps made z )
                                    = made + made 1
                                } {}
                                = v + v 1
                            }
                        } {}
                        = c + c 1
                    }
                } {}
                = k + k 1
            }
            = w + w 1
        }
        = l + l 1
    }
    ~ <= l INFL_WIDE_BITS {
        ( __infl_wide_twice wide l )
        = l + l 1
    }
}

// The step for the bits `k`, `n` of them.
inline @ __infl_leap inout InflAt a ( Slice u ) w ( Slice u ) wide i k i n → v {
    : i e + INFL_WIDE_SIZE << k 3
    ( slice_put_u32_le w . a at ( slice_u32_le wide + e 4 ) )
    : i at + . a at # i ( slice_at [u] wide + e 3 )
    : i extra & # i >> & . a bits - << # u64 1 & n 63 1 & # i ( slice_at [u] wide + e 2 ) 63 8191
    ( slice_put_v256 w at ( slice_v256 w - at + ( slice_u16_le wide e ) extra ) )
    = . a at + at # i ( slice_at [u] wide + e 7 )
    ( __infl_skip a n )
}

// The match whose length alone the bits `k` say, `n` of them.
inline @ __infl_far inout InflAt a ( Slice u ) w ( Slice u32 ) dist ( Slice u ) wide i k i n → v {
    : i e + INFL_WIDE_SIZE << k 3
    : i length + & ( slice_u16_le wide e ) 511 & # i >> & . a bits - << # u64 1 & n 63 1 & # i ( slice_at [u] wide + e 2 ) 63 31
    ( __infl_skip a n )
    ( __infl_back a w dist length 32768 )
}

// What the third table has nothing for: the block's end and the symbols of
// more than 12 bits, found by their code's number among those of its length.
inline @ __infl_rare inout InflAt a ( Slice u ) w ( Slice i ) code ( Slice u32 ) dist → v {
    : i x0 & # i . a bits 32767
    : i x1 | << & x0 21845 1 & >> x0 1 21845
    : i x2 | << & x1 13107 2 & >> x1 2 13107
    : i x3 | << & x2 3855 4 & >> x2 4 3855
    : i number >> | << & x3 255 8 >> x3 8 1
    : ~ i first 0
    : ~ i l 1
    : ~ i sym -1
    ~ < l 16 {
        : i from ( slice_at [i] code l )
        : i c - ( slice_at [i] code + l 1 ) from
        : i k - >> number - 15 l first
        ? < k c { = sym ( slice_at [i] code + + 17 from k ) break } {}
        = first << + first c 1
        = l + l 1
    }
    ? < sym 0 { = . a stop + 1 INFL_CODE ^ } {}
    : i e ( __infl_entry INFL_FOR_LIT sym l )
    ? != & e INFL_LIT 0 {
        ( slice_put [u] w . a at # u sym )
        = . a at + . a at 1
        ( __infl_skip a e )
        ^
    } {}
    ? != & e INFL_ODD 0 {
        ( __infl_skip a e )
        = . a stop ? != & e INFL_END 0 1 + 1 INFL_CODE
        ^
    } {}
    : i length + & >> e 16 32767 & # i >> & . a bits - << # u64 1 & e 63 1 & >> e 8 31 31
    ( __infl_skip a e )
    ( __infl_back a w dist length 32768 )
}

// Symbols by the third table, a chunk of output at the most: INFL_KEEP bytes
// have gone before, a chunk and INFL_SLOP are free, and no limit lies in either
// (the last step may go past the chunk by a match and what comes before it). T
// at the end of the block.
simd @ __infl_wide inout Infl s ( Slice u ) src ( Slice i ) codes ( Slice u32 ) dists ( Slice u ) wides → b {
    : ( Slice i ) code ( slice_window [i] codes 0 INFL_CODE_SIZE )
    : ( Slice u32 ) dist ( slice_window [u32] dists 0 INFL_DIST_SIZE )
    : ( Slice u ) wide ( slice_window [u] wides 0 INFL_WIDE_BYTES )
    : i from - . s at INFL_KEEP
    : ( Slice u ) w ( slice_window [u] ( slice_from_vec [u] . s out ) from INFL_SEEN )
    : i last_in - ( slice_len [u] src ) 16
    ? < last_in 0 { ^ F } {}
    : ~ InflAt a ( __infl_at s from )
    ? > . a pos last_in { ^ F } {}
    ( __infl_refill a src )
    // The next step is looked up before a refill, which would otherwise be one
    // more thing to wait for. A refill fills all 64 bits, though it counts 56
    // to 63, and no round takes more than 50 of them: 12 are there.
    : ~ i k & # i . a bits 4095
    : ~ i n # i ( slice_at [u] wide k )
    ~ & < # u64 . a pos # u64 last_in < # u64 - . a at INFL_KEEP # u64 INFL_CHUNK {
        ( __infl_refill a src )
        ? < n 64 {
            ( __infl_leap a w wide k n )
            = k & # i . a bits 4095
            = n # i ( slice_at [u] wide k )
            // (56 bits, less 25 at most: enough for another.)
            ? < n 64 {
                ( __infl_leap a w wide k n )
                = k & # i . a bits 4095
                = n # i ( slice_at [u] wide k )
            } {}
        } {
            ? != n INFL_NONE { ( __infl_far a w dist wide k n ) } { ( __infl_rare a w code dist ) }
            ? != . a stop 0 { break } {}
            = k & # i . a bits 4095
            = n # i ( slice_at [u] wide k )
        }
    }
    ( __infl_from s a from )
    ^ == . a stop 1
}

// The end of a block comes once in it: the length of its code tells about how
// many symbols there are, 2^length. From 2^9 on the third table is worth its
// making, for as many bits as that length.
: i INFL_LONG 9

// The block that is being read, from its header on until it ends.
: InflOpen {
    i kind  // INFL_CLOSED, or one of the three below
    b last  // it is the stream's last one
    i left  // stored: bytes to come
    i about  // the length of its end's code; 0 for the fixed codes
    b plain  // the first two tables are made
    b wide  // the third one is
}

: i INFL_CLOSED 0
: i INFL_STORED 1
: i INFL_FIXED 2
: i INFL_DYNAMIC 3

// A block's symbols, up to its end, which closes `o`, or a pause. `codes` are its
// two codes; of the tables `dist` is made, and `lit` is once `o.plain`. For the
// fixed codes both are.
@ __infl_block inout Infl s ( Slice u ) src inout InflOpen o ( Slice i ) codes ( Slice u32 ) lit ( Slice u32 ) dist inout InflWide x → v {
    : i near - ( slice_len [u] src ) 16
    : b long & >= . o about INFL_LONG >= . s window 32768
    ~ & == . s err 0 < . s at . s pause {
        ? & & & long < . s pos near >= . s at INFL_KEEP | < . s limit 0 <= + INFL_CHUNK INFL_SLOP - . s limit - . s at . s base {
            : ( Slice i ) code ( slice_window [i] codes 0 INFL_CODE_SIZE )
            ? ! . o wide {
                ( __infl_widen x code ( slice_window [i] codes INFL_CODE_SIZE INFL_CODE_SIZE ) ? > . o about INFL_WIDE_BITS INFL_WIDE_BITS . o about )
                = . o wide T
            } {}
            ( __infl_room s + INFL_CHUNK INFL_SLOP )
            ? ( __infl_wide s src code dist ( slice_from_vec [u] . x table ) ) { = . o kind INFL_CLOSED ^ } {}
        } {
            ? ! . o plain {
                ( __infl_table ( slice_window [i] codes 0 INFL_CODE_SIZE ) INFL_FOR_LIT INFL_LIT_BITS lit )
                = . o plain T
            } {}
            ( __infl_room s INFL_SLOP )
            ? ( __infl_fast s src lit dist ? & long < . s at INFL_KEEP INFL_KEEP ( vec_len [u] . s out ) ) { = . o kind INFL_CLOSED ^ } {}
            ? != . s err 0 { ^ } {}
            ( __infl_room s INFL_SLOP )
            // The last bits there are may be a symbol, the end of the stream among
            // them, or the first ones of one: then they stay for the next call.
            : b few & . s more < + . s cnt << - ( slice_len [u] src ) . s pos 3 INFL_SYMBOL_BITS
            : i pos . s pos
            : u64 bits . s bits
            : i cnt . s cnt
            : i at . s at
            : b end ( __infl_step s src lit dist )
            ? & few & != . s err 0 != . s err INFL_LIMIT {
                = . s pos pos
                = . s bits bits
                = . s cnt cnt
                = . s at at
                = . s err 0
                ^
            } {}
            ? end { = . o kind INFL_CLOSED ^ } {}
        }
    }
}

// ── Blocks ───────────────────────────────────────────────────────────

// The fixed codes' tables, one after the other (RFC 1951 §3.2.6): built once
// a process, publish-once slot 19 (stdlib/std/tls_server.nu keeps the list).
@ __infl_fixed → ( Vec u32 ) {
    : ~ i w ( once_published 19 )
    ? == w 0 {
        : ( Vec u ) lens ( vec_with_cap [u] 320 )
        : ~ i k 0
        ~ < k 320 {
            ( vec_push [u] lens # u ? < k 144 8 ? < k 256 9 ? < k 280 7 ? < k 288 8 5 )
            = k + k 1
        }
        : ( Vec u32 ) t ( vec_zeroed [u32] + INFL_LIT_SIZE INFL_DIST_SIZE )
        : ( Slice u32 ) all ( slice_from_vec [u32] t )
        : ( Slice u ) l ( slice_from_vec [u] lens )
        : ( Vec i ) codes ( vec_zeroed [i] INFL_CODE_SIZE )
        : ( Slice i ) code ( slice_from_vec [i] codes )
        ( __infl_sort ( slice_window [u] l 0 288 ) INFL_FOR_LIT code )
        ( __infl_table code INFL_FOR_LIT INFL_LIT_BITS ( slice_window [u32] all 0 INFL_LIT_SIZE ) )
        ( __infl_sort ( slice_window [u] l 288 32 ) INFL_FOR_DIST code )
        ( __infl_table code INFL_FOR_DIST INFL_DIST_BITS ( slice_window [u32] all INFL_LIT_SIZE INFL_DIST_SIZE ) )
        // The winner lives for the rest of the program.
        = w ( vec_publish_once [u32] 19 t )
    } {}
    ^ # ( Vec u32 ) w
}

// The header of a stored block: how many bytes it has.
@ __infl_stored inout Infl s ( Slice u ) src inout InflOpen o → v {
    // On to the next whole byte; those read ahead go back to the input.
    = . s pos - . s pos >> . s cnt 3
    = . s bits 0
    = . s cnt 0
    : i n ( slice_len [u] src )
    ? > . s pos - n 4 { = . s err INFL_CUT ^ } {}
    : i length ( slice_u16_le src . s pos )
    : i check ( slice_u16_le src + . s pos 2 )
    ? & ! . s more > length - n + . s pos 4 { = . s err INFL_CUT ^ } {}
    = . s pos + . s pos 4
    ? != ^^ length check 65535 { = . s err INFL_LENGTH ^ } {}
    ? ! ( __infl_may s length ) { ^ } {}
    = . o left length
    = . o kind INFL_STORED
}

// Its bytes, as many as are there.
@ __infl_copy inout Infl s ( Slice u ) src inout InflOpen o → v {
    : i there - ( slice_len [u] src ) . s pos
    : i n ? < there . o left there . o left
    ( __infl_room s n )
    ( slice_copy [u] ( slice_window [u] ( slice_from_vec [u] . s out ) . s at n ) ( slice_window [u] src . s pos n ) )
    = . s at + . s at n
    = . s pos + . s pos n
    = . o left - . o left n
    ? == . o left 0 { = . o kind INFL_CLOSED } {}
}

// The place of the k-th length sent, in the order 16 17 18 0 8 7 9 6 10 5 11 4
// 12 3 13 2 14 1 15: five bits each.
@ __infl_order i k → i {
    ^ ? < k 12 & >> 156687220093241904 * 5 k 31 & >> 16154440812 * 5 - k 12 31
}

// The header of a block with codes of its own, into `codes` and `tables`: a code
// and a table of each kind. `lens` is scratch, 320 lengths.
@ __infl_dynamic inout Infl s ( Slice u ) src inout InflOpen o ( Slice u ) lens ( Slice i ) codes ( Slice u32 ) tables → v {
    : i nlit + 257 ( __infl_take s src 5 )
    : i ndist + 1 ( __infl_take s src 5 )
    : i nlens + 4 ( __infl_take s src 4 )
    ? != . s err 0 { ^ } {}
    ? | > nlit 286 > ndist 30 { = . s err INFL_CODE ^ } {}
    // The lengths of the code that the lengths are written in.
    : ~ i k 0
    ~ < k 19 {
        ( slice_put [u] lens ( __infl_order k ) # u ? < k nlens ( __infl_take s src 3 ) 0 )
        = k + k 1
    }
    ? != . s err 0 { ^ } {}
    : ( Slice u32 ) small ( slice_window [u32] tables 0 128 )
    : ( Slice i ) code ( slice_window [i] codes 0 INFL_CODE_SIZE )
    : ( Slice i ) dcode ( slice_window [i] codes INFL_CODE_SIZE INFL_CODE_SIZE )
    ? ! ( __infl_sort ( slice_window [u] lens 0 19 ) INFL_FOR_LENS code ) { = . s err INFL_CODE ^ } {}
    ( __infl_table code INFL_FOR_LENS 7 small )
    : i total + nlit ndist
    = k 0
    ~ < k total {
        ( __infl_fill s src 14 )
        : i e # i ( slice_at [u32] small & # i . s bits 127 )
        ? > & e 255 . s cnt { = . s err INFL_CUT ^ } {}
        ( __infl_drop s & e 255 )
        : i sym >> e 16
        ? < sym 16 {
            ( slice_put [u] lens k # u sym )
            = k + k 1
        } {
            ? & == sym 16 == k 0 { = . s err INFL_CODE ^ } {}
            : u same ? == sym 16 ( slice_at [u] lens - k 1 ) # u 0
            : i times ? == sym 16 + 3 ( __infl_take s src 2 ) ? == sym 17 + 3 ( __infl_take s src 3 ) + 11 ( __infl_take s src 7 )
            ? != . s err 0 { ^ } {}
            ? > times - total k { = . s err INFL_CODE ^ } {}
            : i stop + k times
            ~ < k stop { ( slice_put [u] lens k same ) = k + k 1 }
        }
    }
    : i about # i ( slice_at [u] lens 256 )
    ? | | == about 0
    ! ( __infl_sort ( slice_window [u] lens 0 nlit ) INFL_FOR_LIT code )
    ! ( __infl_sort ( slice_window [u] lens nlit ndist ) INFL_FOR_DIST dcode ) { = . s err INFL_CODE ^ } {}
    ( __infl_table dcode INFL_FOR_DIST INFL_DIST_BITS ( slice_window [u32] tables INFL_LIT_SIZE INFL_DIST_SIZE ) )
    = . o kind INFL_DYNAMIC
    = . o about about
    = . o plain F
    = . o wide F
}

// What the blocks of a stream are decoded with, kept from one to the next.
: InflWork {
    ( Vec u ) lens
    ( Vec i ) codes
    ( Vec u32 ) tables
    InflWide wide
    InflOpen open
}

@ _infl_work → InflWork {
    ^ @ InflWork { ( vec_new [u] ) ( vec_new [i] ) ( vec_new [u32] ) @ InflWide { ( vec_new [u] ) ( vec_new [i] ) ( vec_new [i] ) } @ InflOpen { INFL_CLOSED F 0 0 F F } }
}

// The next block's header.
@ __infl_open inout Infl s ( Slice u ) src inout InflWork w → v {
    = . . w open last == 1 ( __infl_take s src 1 )
    : i kind ( __infl_take s src 2 )
    ? != . s err 0 { ^ } {}
    ? == kind 0 { ( __infl_stored s src . w open ) ^ } {}
    ? == kind 1 {
        = . . w open kind INFL_FIXED
        = . . w open about 0
        = . . w open plain T
        ^
    } {}
    ? == kind 3 { = . s err INFL_BLOCK ^ } {}
    ( vec_resize_zeroed [u] . w lens 320 )
    ( vec_resize_zeroed [u32] . w tables + INFL_LIT_SIZE INFL_DIST_SIZE )
    ( vec_resize_zeroed [i] . w codes * 2 INFL_CODE_SIZE )
    ( __infl_dynamic s src . w open ( slice_from_vec [u] . w lens ) ( slice_from_vec [i] . w codes ) ( slice_from_vec [u32] . w tables ) )
}

// On in the open block: to its end, a pause or an error.
@ __infl_body inout Infl s ( Slice u ) src inout InflWork w → v {
    ? == . . w open kind INFL_STORED { ( __infl_copy s src . w open ) ^ } {}
    ? == . . w open kind INFL_FIXED {
        : ( Vec u32 ) fixed ( __infl_fixed )
        : ( Slice u32 ) t ( slice_from_vec [u32] fixed )
        ( __infl_block s src . w open ( slice_empty [i] ) ( slice_window [u32] t 0 INFL_LIT_SIZE ) ( slice_window [u32] t INFL_LIT_SIZE INFL_DIST_SIZE ) . w wide )
        ^
    } {}
    : ( Slice u32 ) t ( slice_from_vec [u32] . w tables )
    ( __infl_block s src . w open ( slice_from_vec [i] . w codes ) ( slice_window [u32] t 0 INFL_LIT_SIZE ) ( slice_window [u32] t INFL_LIT_SIZE INFL_DIST_SIZE ) . w wide )
}

// Drive the blocks of `src`. `partial`: an input that ends where a block does
// is whole (a sync flush), though none of them was the last.
@ _infl_run inout Infl s ( Slice u ) src b partial → v {
    : ~ InflWork w ( _infl_work )
    ~ T {
        ? & partial & >= . s pos ( slice_len [u] src ) == . s cnt 0 { ^ } {}
        ( __infl_open s src w )
        ? == . s err 0 { ( __infl_body s src w ) } {}
        ? | != . s err 0 . . w open last { ^ } {}
    }
}

: i INFL_WAITS 0  // for more input
: i INFL_ON 1  // call again
: i INFL_DONE 2  // the last block has ended, or there was an error

// A stream that is handed over in pieces: `src` is what there is of it. Goes on
// with the open block, or opens the next one.
@ _infl_on inout Infl s ( Slice u ) src inout InflWork w → i {
    ? == . . w open kind INFL_CLOSED {
        : i pos . s pos
        : u64 bits . s bits
        : i cnt . s cnt
        ( __infl_open s src w )
        // (Where every byte was read, what looks like an error may be the lack
        // of the next. A header has fewer than 600 bytes.)
        ? & & . s more != . s err 0 | == . s err INFL_CUT >= . s pos ( slice_len [u] src ) {
            = . s pos pos
            = . s bits bits
            = . s cnt cnt
            = . s err 0
            = . . w open kind INFL_CLOSED
            ^ INFL_WAITS
        } {}
        ? != . s err 0 { ^ INFL_DONE } {}
    } {}
    ( __infl_body s src w )
    ? != . s err 0 { ^ INFL_DONE } {}
    ? == . . w open kind INFL_CLOSED { ^ ? . . w open last INFL_DONE INFL_ON } {}
    ? >= . s at . s pause { ^ INFL_ON } {}
    ? . s more { ^ INFL_WAITS } {}
    // (A stored block's bytes: they ended before it.)
    = . s err INFL_CUT
    ^ INFL_DONE
}
