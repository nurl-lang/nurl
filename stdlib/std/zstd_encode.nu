// stdlib/std/zstd_encode.nu — the Zstandard encoder (RFC 8878) under
// std/zstd.nu, which has its public calls: a frame's blocks written from their
// literals and sequences, and the searches that find those for the levels up to
// 12.
//
// Two hash tables, of eight bytes and of five, say where such bytes were last,
// and what they say is taken unless a match a place further is longer (levels 1
// to 4); or the places with the same four bytes are walked back through, and
// the next place is tried before one is taken (levels 5 to 12).
//
// A block is written where it stays, behind room for its header: the literals
// in a Huffman code, a new one or that of the block before, whichever makes
// fewer bytes, and the sequences by three tables, each a new one, the last one
// or the format's own.
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/code_lengths.nu`

// The lengths and the offset of a sequence in a word: 18 bits, 18 and 28. The
// offset is as the format counts it, 1 to 3 one of those used last and else 3
// more than it is.
inline @ _zse_seq i ll i ml i of → i { ^ | | ll << ml 18 << of 36 }

: i ZSE_BLOCK 131072
: i ZSE_WINDOW_LOG 27  // no match reaches back further than 1 << this

// Which of the three codes of a sequence.
: i ZSE_LL 0
: i ZSE_ML 1
: i ZSE_OF 2

// The numbers in ZsEnc.work:
//
//   0      how often each byte comes, or each code of a sequence (64 for each)
//   256    a distribution being made
//   320    the format's distribution
//   384    for each code of each of the three what to do with it
//   576    scratch
//   1088   the next states: 512 of the literals, 512 of the matches, 256 of
//          the offsets
: i ZSE_NORM 256
: i ZSE_OWN 320
: i ZSE_STEPS 384
: i ZSE_CELLS 576
: i ZSE_NEXT 1088
: i ZSE_WORK 2368

: ZsEnc {
    ( Vec u ) out  // the frame
    i at
    ( Vec u ) lit  // the block's literals, with room for a register behind
    i nlit
    ( Vec i ) seqs
    i nseq
    i rep0  // the offsets used last
    i rep1
    i rep2
    // What the decoder has from the blocks before: a Huffman code, by the
    // length of each byte's, and three distributions, 64 numbers each, with
    // the bits of their tables (0: there is none).
    ( Vec u ) lens
    b coded
    ( Vec i ) dist
    ( Vec i ) logs
    ( Vec i ) work
    ( Vec u ) codes  // of each sequence, 4 bytes: ll, ml, of
    ( Vec u32 ) longs  // where the eight bytes with a hash were last
    ( Vec u32 ) shorts  // …the first five, or four
    ( Vec u32 ) before  // for each place where its four bytes were before that
}

// An encoder for `n` bytes, of a level up to 12, or for the parser of the
// levels above, which finds its matches itself.
@ _zse_new i n i level → ZsEnc {
    : i some ? < n ZSE_BLOCK n ZSE_BLOCK
    : ~ i bits 10
    ~ & < bits 18 < << 1 bits n { = bits + bits 1 }
    : b chains & >= level 5 < level 13
    : i longs ? <= level 1 15 ? <= level 3 17 18
    : i shorts ? <= level 1 14 ? <= level 3 16 18
    ^ @ ZsEnc {
        ( vec_zeroed [u] + + >> n 1 >> n 3 2048 ) 0
        ( vec_zeroed [u] + some 64 ) 0
        ( vec_new [i] ) 0
        1 4 8
        ( vec_zeroed [u] 256 ) F
        ( vec_zeroed [i] 192 ) ( vec_zeroed [i] 3 )
        ( vec_zeroed [i] ZSE_WORK )
        ( vec_new [u] )
        ( vec_zeroed [u32] ? > level 12 0 << 1 ? < bits longs bits longs )
        ( vec_zeroed [u32] ? > level 12 0 << 1 ? | chains < bits shorts bits shorts )
        ( vec_zeroed [u32] ? chains << 1 bits 0 )
    }
}

// Room in the output for `n` more bytes and a word.
@ __zse_room inout ZsEnc e i n → v {
    : i size + + . e at n 16
    ? >= ( vec_len [u] . e out ) size { ^ } {}
    : i twice * 2 ( vec_len [u] . e out )
    ( vec_resize_zeroed [u] . e out ? < twice size size twice )
}

@ _zse_put inout ZsEnc e i x i n → v {
    ( __zse_room e n )
    : ( Slice u ) out ( slice_from_vec [u] . e out )
    : ~ i k 0
    ~ < k n {
        ( slice_put [u] out + . e at k # u & >> x * 8 k 255 )
        = k + k 1
    }
    = . e at + . e at n
}

// The header of a frame of `n` bytes: with their number, with a checksum to
// come, and, unless a match may reach to its start, with a window.
@ _zse_header inout ZsEnc e i n → v {
    ( _zse_put e 0xFD2FB528 4 )
    : i form ? < n 256 0 ? < n 65792 1 ? <= n 0xFFFFFFFF 2 3
    : b whole <= n << 1 ZSE_WINDOW_LOG
    ( _zse_put e | | << form 6 ? whole 32 0 4 1 )
    ? ! whole { ( _zse_put e << - ZSE_WINDOW_LOG 10 3 1 ) } {}
    ( _zse_put e ? == form 1 - n 256 n << 1 form )
}

@ _zse_bytes sink ZsEnc e → ( Vec u ) {
    : ( Vec u ) out . e out
    ( vec_truncate [u] out . e at )
    ? > / ( vec_cap [u] out ) 2 . e at { ( vec_shrink_to_fit [u] out ) } {}
    ^ out
}

inline @ __zse_hbit i x → i { ^ - 63 # i ( nurl_clz # u64 x ) }

// ── Distributions ────────────────────────────────────────────────────

// 256 times the binary logarithm of `x`, 2 off at the most.
@ __zse_log i x → i {
    : i l ( __zse_hbit x )
    : i m - >> << x 16 l 65536
    ^ + << l 8 >> * m - 88249 >> * m 22713 16 24
}

// How many bits the table for `n` symbols of `kinds` kinds is worth.
@ __zse_log_for i n i kinds i most → i {
    : i least + ( __zse_hbit kinds ) 1
    : ~ i log - ( __zse_hbit - n 1 ) 2
    ? < log least { = log least } {}
    ? < log 5 { = log 5 } {}
    ^ ? > log most most log
}

// The shares of 1 << log cells for the counts in `freq`, `total` in all, into
// `norm`: one cell at the least for each that comes, and none could go from one
// to another and make the code shorter. The number of the last one that comes.
@ _zse_normalize ( Slice i ) freq i total i log ( Slice i ) norm → i {
    : i n ( slice_len [i] freq )
    : ~ i left << 1 log
    : ~ i last 0
    : ~ i k 0
    ~ < k n {
        : i c ( slice_at [i] freq k )
        : ~ i q 0
        ? > c 0 {
            = q / << c log total
            ? == q 0 { = q 1 } {}
            = last k
        } {}
        ( slice_put [i] norm k q )
        = left - left q
        = k + k 1
    }
    // A cell more takes about c / (q + 1/2) from the bits, a cell less adds
    // about c / (q - 1/2).
    ~ != left 0 {
        : b more > left 0
        : ~ i pick 0
        : ~ i pc 0
        : ~ i pq 1
        = k 0
        ~ <= k last {
            : i c ( slice_at [i] freq k )
            : i q ( slice_at [i] norm k )
            ? ? more > c 0 > q 1 {
                : i half ? more + * 2 q 1 - * 2 q 1
                ? | == pc 0 ? more > * c pq * pc half < * c pq * pc half {
                    = pick k
                    = pc c
                    = pq half
                } {}
            } {}
            = k + k 1
        }
        : i by ? more 1 -1
        ( slice_put [i] norm pick + ( slice_at [i] norm pick ) by )
        = left - left by
    }
    ^ last
}

// 256 times the bits that the symbols counted in `freq` take with the shares
// `norm`; -1 where one of them has none.
@ __zse_cost ( Slice i ) freq ( Slice i ) norm i log → i {
    : ~ i sum 0
    : ~ i k 0
    ~ < k ( slice_len [i] freq ) {
        : i c ( slice_at [i] freq k )
        ? > c 0 {
            : i q ( slice_at [i] norm k )
            ? == q 0 { ^ -1 } {}
            ? > q 1 { = sum + sum * c - << log 8 ( __zse_log q ) } { = sum + sum * c << log 8 }
        } {}
        = k + k 1
    }
    ^ sum
}

// Bits on their way out, the first one lowest: `n` of them, before byte `at`.
: ZsBits { u64 w i n i at }

inline @ __zse_bits inout ZsBits b i x i n → v {
    = . b w | . b w << # u64 x & . b n 63
    = . b n + . b n n
}

// The whole bytes go out; seven bits at the most are left. No more than 63 may
// wait here: of 64 the shift would leave them all.
inline @ __zse_flush inout ZsBits b ( Slice u ) out → v {
    ( slice_put_u64_le out . b at # i . b w )
    = . b at + . b at >> . b n 3
    = . b w >> . b w & . b n 56
    = . b n & . b n 7
}

// The distribution `norm` up to symbol `last`, written at byte `at`: where it
// ends.
@ __zse_dist ( Slice u ) out i at ( Slice i ) norm i last i log → i {
    : ~ ZsBits b @ ZsBits { 0 0 at }
    ( __zse_bits b - log 5 4 )
    : ~ i left + << 1 log 1
    : ~ i size << 1 log
    : ~ i bits + log 1
    : ~ i k 0
    ~ <= k last {
        : i q ( slice_at [i] norm k )
        = k + k 1
        // Small numbers, of which there are as many as the others leave over,
        // take a bit less.
        : i few - - * 2 size 1 left
        : i v + q 1
        : i x ? >= v size + v few v
        ( __zse_bits b x ? < x few - bits 1 bits )
        = left - left q
        ~ & < left size > size 1 { = bits - bits 1 = size >> size 1 }
        ( __zse_flush b out )
        ? == q 0 {
            // How many more there are of none, two bits at a time.
            : ~ i more 0
            ~ == ( slice_at [i] norm k ) 0 { = more + more 1 = k + k 1 }
            ~ >= more 3 {
                ( __zse_bits b 3 2 )
                ( __zse_flush b out )
                = more - more 3
            }
            ( __zse_bits b more 2 )
        } {}
    }
    ( __zse_flush b out )
    ( slice_put [u] out . b at # u & # i . b w 255 )
    ^ + . b at ? > . b n 0 1 0
}

// How many extra bits a code has.
@ __zse_extra i kind i code → i {
    ? == kind ZSE_OF { ^ code } {}
    : i j - code ? == kind ZSE_LL 16 32
    ? < j 0 { ^ 0 } {}
    ? < j 4 { ^ 1 } {}
    ? < j 8 { ^ >> j 1 } {}
    ? == kind ZSE_LL { ^ ? == j 8 4 - j 3 } {}
    ^ ? < j 10 4 ? == j 10 5 - j 4
}

inline @ __zse_next_at i kind → i { ^ + ZSE_NEXT << kind 9 }

// The table for the shares `norm` of the symbols up to `last` (-1 is one too,
// at the table's end): the next states, from `next` on, and for each symbol
// what to do with it, in `steps`:
//
//   bits 32-63  added to a state, it has the bits to write above bit 15
//   bits 24-31  the extra bits of the code
//   bits 0-23   added to what is left of the state, where the next one is
@ __zse_table ( Slice i ) work ( Slice i ) norm i last i log i kind i next ( Slice i ) steps → v {
    : i size << 1 log
    : i mask - size 1
    : ( Slice i ) cell ( slice_window [i] work ZSE_CELLS 512 )
    : ( Slice i ) states ( slice_window [i] work next size )
    : ~ i high size
    : ~ i s 0
    ~ <= s last {
        ? < ( slice_at [i] norm s ) 0 { = high - high 1 ( slice_put [i] cell high s ) } {}
        = s + s 1
    }
    : i step + + >> size 1 >> size 3 3
    : ~ i pos 0
    : ~ i before 0
    = s 0
    ~ <= s last {
        : i q0 ( slice_at [i] norm s )
        : i q ? < q0 0 1 q0
        ? > q 0 {
            : i bits ? == q 1 log - log ( __zse_hbit - q 1 )
            : i add - << bits 16 << q bits
            ( slice_put [i] steps s | | << add 32 << ( __zse_extra kind s ) 24 + next - before q )
        } {}
        : ~ i k q0
        ~ > k 0 {
            ( slice_put [i] cell pos s )
            = pos & + pos step mask
            ~ >= pos high { = pos & + pos step mask }
            = k - k 1
        }
        = before + before q
        = s + s 1
    }
    // A symbol's cells, in order, are its states'.
    : ~ i u 0
    ~ < u size {
        : i sym ( slice_at [i] cell u )
        : i e ( slice_at [i] steps sym )
        // (`where` runs from the first of them on while they are put in.)
        : i k + & e 0xFFFFFF ( __zse_share norm sym )
        ( slice_put [i] states - k next + size u )
        ( slice_put [i] steps sym + e 1 )
        = u + u 1
    }
    = s 0
    ~ <= s last {
        : i q ( __zse_share norm s )
        ? > q 0 { ( slice_put [i] steps s - ( slice_at [i] steps s ) q ) } {}
        = s + s 1
    }
}

inline @ __zse_share ( Slice i ) norm i s → i {
    : i q ( slice_at [i] norm s )
    ^ ? < q 0 1 q
}

// The first state for a symbol, which writes nothing.
inline @ __zse_first ( Slice i ) work i e → i {
    : i add >> e 32
    : i bits >> + add 32768 16
    ^ ( slice_at [i] work + & e 0xFFFFFF >> - << bits 16 add bits )
}

// ── Literals ─────────────────────────────────────────────────────────

// How often each byte comes in `s`, into the first 256 of `work`.
@ __zse_count ( Slice u ) s ( Slice i ) work → v {
    // Four tables in turn: the same one again would wait for its last store.
    : ( Slice i ) t ( slice_window [i] work ZSE_CELLS 1024 )
    : i n ( slice_len [u] s )
    : ~ i k 0
    ~ < k 1024 { ( slice_put [i] t k 0 ) = k + k 1 }
    = k 0
    ~ <= k - n 8 {
        : i w ( slice_u64_le s k )
        : ~ i j 0
        ~ < j 64 {
            : i x >> w j
            : i a & x 255
            : i b + 256 & >> x 8 255
            : i c + 512 & >> x 16 255
            : i d + 768 & >> x 24 255
            ( slice_put [i] t a + ( slice_at [i] t a ) 1 )
            ( slice_put [i] t b + ( slice_at [i] t b ) 1 )
            ( slice_put [i] t c + ( slice_at [i] t c ) 1 )
            ( slice_put [i] t d + ( slice_at [i] t d ) 1 )
            = j + j 32
        }
        = k + k 8
    }
    ~ < k n {
        : i a ( slice_byte s k )
        ( slice_put [i] t a + ( slice_at [i] t a ) 1 )
        = k + k 1
    }
    : ( Slice i ) freq ( slice_window [i] work 0 256 )
    = k 0
    ~ < k 256 {
        ( slice_put [i] freq k + + + ( slice_at [i] t k ) ( slice_at [i] t + k 256 ) ( slice_at [i] t + k 512 ) ( slice_at [i] t + k 768 ) )
        = k + k 1
    }
}

// The weights of the code `lens` up to that of the byte before `last` (the
// last one's is what is missing), written at byte `at`: where they end, or 0
// where they cannot be told.
@ __zse_tree ( Slice u ) out i at ( Slice u ) lens i last i longest ( Slice i ) work → i {
    : ( Slice i ) freq ( slice_window [i] work ZSE_OWN 16 )
    : ( Slice i ) norm ( slice_window [i] work ZSE_NORM 16 )
    : ( Slice i ) steps ( slice_window [i] work + ZSE_OWN 16 16 )
    : ~ i k 0
    ~ < k 16 { ( slice_put [i] freq k 0 ) = k + k 1 }
    = k 0
    : ~ i most 0
    ~ < k last {
        : i w ( __zse_weight lens k longest )
        : i c + ( slice_at [i] freq w ) 1
        ( slice_put [i] freq w c )
        ? > c most { = most c } {}
        = k + k 1
    }
    : ~ i end 0
    // A table of its own needs two kinds of weights.
    ? & > last 1 < most last {
        : i log ( __zse_log_for last 12 6 )
        : i top ( _zse_normalize ( slice_window [i] freq 0 13 ) last log norm )
        : i body ( __zse_dist out + at 1 norm top log )
        ( __zse_table work norm top log ZSE_LL ZSE_NEXT steps )
        // From the last to the first, two states in turn, so that the first is
        // read by the first.
        : ~ ZsBits b @ ZsBits { 0 0 body }
        : ~ i one ( __zse_first work ( slice_at [i] steps ( __zse_weight lens - last 1 longest ) ) )
        : ~ i two ( __zse_first work ( slice_at [i] steps ( __zse_weight lens - last 2 longest ) ) )
        : ~ i j - last 3
        ~ >= j 0 {
            : i e ( slice_at [i] steps ( __zse_weight lens j longest ) )
            : i bits >> + one >> e 32 16
            ( __zse_bits b & one - << 1 bits 1 bits )
            : i to ( slice_at [i] work + & e 0xFFFFFF >> one bits )
            = one two
            = two to
            ( __zse_flush b out )
            = j - j 1
        }
        ( __zse_bits b & one - << 1 log 1 log )
        ( __zse_flush b out )
        ( __zse_bits b | & two - << 1 log 1 << 1 log + log 1 )
        ( __zse_flush b out )
        ( slice_put [u] out . b at # u & # i . b w 255 )
        = end + . b at ? > . b n 0 1 0
        : i size - - end at 1
        ? < size 128 { ( slice_put [u] out at # u size ) } { = end 0 }
    } {}
    // Four bits each, which goes up to 128 of them.
    : i plain + + at 1 >> + last 1 1
    ? & <= last 128 | == end 0 <= plain end {
        ( slice_put [u] out at # u + 127 last )
        = k 0
        ~ < k last {
            : i hi ( __zse_weight lens k longest )
            : i lo ? < + k 1 last ( __zse_weight lens + k 1 longest ) 0
            ( slice_put [u] out + + at 1 >> k 1 # u | << hi 4 lo )
            = k + k 2
        }
        = end plain
    } {}
    ^ end
}

inline @ __zse_weight ( Slice u ) lens i k i longest → i {
    : i l # i ( slice_at [u] lens k )
    ^ ? == l 0 0 - + longest 1 l
}

// The words of the code `lens`, with their lengths above bit 31, into `words`.
@ __zse_words ( Slice u ) lens i longest ( Slice i ) work ( Slice i ) words → v {
    : ( Slice i ) from ( slice_window [i] work ZSE_CELLS 16 )
    : ~ i k 0
    ~ < k 16 { ( slice_put [i] from k 0 ) = k + k 1 }
    = k 0
    ~ < k 256 {
        : i l & # i ( slice_at [u] lens k ) 15
        ( slice_put [i] from l + ( slice_at [i] from l ) 1 )
        = k + k 1
    }
    // The longest words are the first ones, by number.
    : ~ i next 0
    = k longest
    ~ > k 0 {
        : i c ( slice_at [i] from k )
        ( slice_put [i] from k next )
        = next >> + next c 1
        = k - k 1
    }
    = k 0
    ~ < k 256 {
        : i l & # i ( slice_at [u] lens k ) 15
        ( slice_put [i] words k | << l 32 ( slice_at [i] from l ) )
        ( slice_put [i] from l + ( slice_at [i] from l ) 1 )
        = k + k 1
    }
}

// The bytes of `lit` as one stream at byte `at`, the last one first: where it
// ends.
simd @ __zse_stream ( Slice u ) out i at ( Slice u ) lit ( Slice i ) words → i {
    : ( Slice i ) w ( slice_window [i] words 0 256 )
    : ~ ZsBits b @ ZsBits { 0 0 at }
    : ~ i k ( slice_len [u] lit )
    // 11 bits each and 7 that are left over: five fit.
    ~ >= k 8 {
        : i x ( slice_u64_le lit - k 8 )
        ( __zse_word b ( slice_at [i] w & >> x 56 255 ) )
        ( __zse_word b ( slice_at [i] w & >> x 48 255 ) )
        ( __zse_word b ( slice_at [i] w & >> x 40 255 ) )
        ( __zse_word b ( slice_at [i] w & >> x 32 255 ) )
        ( __zse_flush b out )
        ( __zse_word b ( slice_at [i] w & >> x 24 255 ) )
        ( __zse_word b ( slice_at [i] w & >> x 16 255 ) )
        ( __zse_word b ( slice_at [i] w & >> x 8 255 ) )
        ( __zse_word b ( slice_at [i] w & x 255 ) )
        ( __zse_flush b out )
        = k - k 8
    }
    ~ > k 0 {
        = k - k 1
        ( __zse_word b ( slice_at [i] w ( slice_byte lit k ) ) )
        ( __zse_flush b out )
    }
    ( __zse_bits b 1 1 )
    ( __zse_flush b out )
    ? > . b n 0 { ( slice_put [u] out . b at # u & # i . b w 255 ) } {}
    ^ + . b at ? > . b n 0 1 0
}

inline @ __zse_word inout ZsBits b i e → v {
    = . b w | . b w << # u64 & e 0xFFFFFFFF & . b n 63
    = . b n + . b n # i >> # u64 e 32
}

// The literals of a block, at `at`: where they end.
@ __zse_literals inout ZsEnc e → v {
    : i n . e nlit
    : ( Slice u ) lit ( slice_window [u] ( slice_from_vec [u] . e lit ) 0 n )
    : ( Slice i ) work ( slice_window [i] ( slice_from_vec [i] . e work ) 0 ZSE_WORK )
    : i at . e at
    // As they are, or, when all are the same, one of them.
    : ~ i kind 0
    ? > n 6 {
        ( __zse_count lit work )
        : ( Slice i ) freq ( slice_window [i] work 0 256 )
        : ~ i last 0
        : ~ i most 0
        : ~ i k 0
        ~ < k 256 {
            : i c ( slice_at [i] freq k )
            ? > c 0 { = last k } {}
            ? > c most { = most c } {}
            = k + k 1
        }
        ? == most n { = kind 1 } {
            // (Bytes that come about as often as one another are not looked at
            // further, nor is a handful of them.)
            ? & > most + >> n 7 4 > n 40 {
                ? ( __zse_huffman e lit work last ) { ^ } {}
            } {}
        }
    } {}
    : i form ? < n 32 0 ? < n 4096 1 3
    : i size ? == form 0 1 ? == form 1 2 3
    ( _zse_put e | | kind << form 2 << n ? == form 0 3 4 size )
    ? == kind 1 { ( _zse_put e ( slice_byte lit 0 ) 1 ) } {
        ( slice_copy [u] ( slice_window [u] ( slice_from_vec [u] . e out ) . e at n ) lit )
        = . e at + . e at n
    }
}

// The literals in a Huffman code, unless that saves nothing: T when they are.
@ __zse_huffman inout ZsEnc e ( Slice u ) lit ( Slice i ) work i last → b {
    : ( Slice u ) out ( slice_from_vec [u] . e out )
    : i n ( slice_len [u] lit )
    : i at . e at
    : ( Slice i ) freq ( slice_window [i] work 0 256 )
    : ( Slice u ) old ( slice_window [u] ( slice_from_vec [u] . e lens ) 0 256 )
    : ( Vec u ) fresh ( vec_zeroed [u] 256 )
    : ( Slice u ) lens ( slice_window [u] ( slice_from_vec [u] fresh ) 0 256 )
    ( _code_lengths freq 11 lens )
    : ~ i bits 0
    : ~ i old_bits 0
    : ~ b covered . e coded
    : ~ i longest 0
    : ~ i old_longest 0
    : ~ i k 0
    ~ < k 256 {
        : i c ( slice_at [i] freq k )
        : i l # i ( slice_at [u] lens k )
        : i o # i ( slice_at [u] old k )
        = bits + bits * c l
        = old_bits + old_bits * c o
        ? & > c 0 == o 0 { = covered F } {}
        ? > l longest { = longest l } {}
        ? > o old_longest { = old_longest o } {}
        = k + k 1
    }
    : b one < n 1024
    : i head ? one 3 ? < n 16384 4 5
    : i body + at head
    : ~ i end ( __zse_tree out body lens last longest work )
    : b again & covered | == end 0 <= old_bits + bits << - end body 3
    ? again { = end body = bits old_bits } { ? == end 0 { ^ F } {} }
    // What it comes to, and what it has to save.
    ? >= + + - end at >> bits 3 ? one 1 10 - - n >> n 6 2 { ^ F } {}
    : ( Slice i ) words ( slice_window [i] work ZSE_NEXT 256 )
    ( __zse_words ? again old lens ? again old_longest longest work words )
    ? one { = end ( __zse_stream out end lit words ) } {
        : i part >> + n 3 2
        : i sizes end
        = end + end 6
        : ~ i j 0
        ~ < j 4 {
            : i from end
            : i first * j part
            = end ( __zse_stream out end ( slice_window [u] lit first ? < j 3 part - n first ) words )
            ? < j 3 { ( slice_put_u16_le out + sizes * 2 j - end from ) } {}
            = j + j 1
        }
    }
    : i size - end body
    ? | > size 262143 >= + size head n { ^ F } {}
    : i form ? one 0 ? == head 4 2 3
    : i wide ? one 10 ? == head 4 14 18
    = . e at at
    ( _zse_put e | | | ? again 3 2 << form 2 << n 4 << size + 4 wide head )
    = . e at end
    ? ! again {
        ( slice_copy [u] old lens )
        = . e coded T
    } {}
    ^ T
}

// ── Sequences ────────────────────────────────────────────────────────

// The code of a length of literals, and of a match less 3.
inline @ __zse_ll_code i ll → i {
    ? < ll 16 { ^ ll } {}
    ? >= ll 64 { ^ + ( __zse_hbit ll ) 19 } {}
    // 16 18 20 22, 24 28, 32 40, 48
    ? < ll 24 { ^ + 8 >> ll 1 } {}
    ? < ll 32 { ^ + 14 >> ll 2 } {}
    ^ ? < ll 48 + 18 >> ll 3 24
}

inline @ __zse_ml_code i m → i {
    ? < m 32 { ^ m } {}
    ? >= m 128 { ^ + ( __zse_hbit m ) 36 } {}
    // 32 34 36 38, 40 44, 48 56, 64 80, 96
    ? < m 40 { ^ + 16 >> m 1 } {}
    ? < m 48 { ^ + 26 >> m 2 } {}
    ? < m 64 { ^ + 32 >> m 3 } {}
    ^ ? < m 96 + 36 >> m 4 42
}

// The codes of all the sequences, and how often each comes.
@ __zse_codes inout ZsEnc e → v {
    : i n . e nseq
    ? < ( vec_len [u] . e codes ) * 4 n { ( vec_resize_zeroed [u] . e codes * 4 n ) } {}
    : ( Slice u ) codes ( slice_window [u] ( slice_from_vec [u] . e codes ) 0 * 4 n )
    : ( Slice i ) seqs ( slice_window [i] ( slice_from_vec [i] . e seqs ) 0 n )
    : ( Slice i ) freq ( slice_window [i] ( slice_from_vec [i] . e work ) 0 192 )
    : ~ i k 0
    ~ < k 192 { ( slice_put [i] freq k 0 ) = k + k 1 }
    = k 0
    ~ < k n {
        : i x ( slice_at [i] seqs k )
        : i l & ( __zse_ll_code & x 262143 ) 63
        : i m & ( __zse_ml_code - & >> x 18 262143 3 ) 63
        : i o & ( __zse_hbit # i >> # u64 x 36 ) 63
        ( slice_put_u32_le codes * 4 k | | l << m 8 << o 16 )
        ( slice_put [i] freq l + ( slice_at [i] freq l ) 1 )
        ( slice_put [i] freq + 64 m + ( slice_at [i] freq + 64 m ) 1 )
        ( slice_put [i] freq + 128 o + ( slice_at [i] freq + 128 o ) 1 )
        = k + k 1
    }
}

// The distribution that the format has for a code that brings none.
@ __zse_own i kind ( Slice i ) norm → i {
    : [i ll [i | 4 3 2 2 2 2 2 2 2 2 2 2 2 1 1 1 2 2 2 2 2 2 2 2 2 3 2 1 1 1 1 1 -1 -1 -1 -1]
    : [i ml [i | 1 4 3 2 2 2 2 2 2 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 -1 -1 -1 -1 -1 -1 -1]
    : [i of [i | 1 1 1 1 1 1 2 2 2 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 -1 -1 -1 -1 -1]
    : i n ? == kind ZSE_LL . ll length ? == kind ZSE_ML . ml length . of length
    : ~ i k 0
    ~ < k 64 {
        ( slice_put [i] norm k ? >= k n 0 ? == kind ZSE_LL . ll k ? == kind ZSE_ML . ml k . of k )
        = k + k 1
    }
    ^ ? == kind ZSE_OF 5 6
}

// Which table one of the codes gets, made ready in `work`: 0 for the format's
// own, 2 for a new one, which is written at `at`, 3 for the one before.
@ __zse_choose inout ZsEnc e i kind → i {
    : ( Slice i ) work ( slice_window [i] ( slice_from_vec [i] . e work ) 0 ZSE_WORK )
    : ( Slice i ) freq ( slice_window [i] work << kind 6 64 )
    : ( Slice i ) norm ( slice_window [i] work ZSE_NORM 64 )
    : ( Slice i ) own ( slice_window [i] work ZSE_OWN 64 )
    : ( Slice i ) old ( slice_window [i] ( slice_from_vec [i] . e dist ) << kind 6 64 )
    : ( Slice i ) logs ( slice_from_vec [i] . e logs )
    : ( Slice i ) steps ( slice_window [i] work + ZSE_STEPS << kind 6 64 )
    : i next ( __zse_next_at kind )
    : i n . e nseq
    : i own_log ( __zse_own kind own )
    : i own_cost ( __zse_cost freq own own_log )
    : ~ i log ( slice_at [i] logs kind )
    : i old_cost ? == log 0 -1 ( __zse_cost freq old log )
    : ~ i cost own_cost
    : ~ i mode 0
    ? & >= old_cost 0 | < cost 0 <= old_cost cost { = mode 3 = cost old_cost } {}
    : ~ i last 63
    ? | > n 16 < cost 0 {
        : ~ i kinds 63
        ~ == ( slice_at [i] freq kinds ) 0 { = kinds - kinds 1 }
        : i new_log ( __zse_log_for n + kinds 1 ? == kind ZSE_OF 8 9 )
        : i top ( _zse_normalize freq n new_log norm )
        : i end ( __zse_dist ( slice_from_vec [u] . e out ) . e at norm top new_log )
        : i new_cost + ( __zse_cost freq norm new_log ) << - end . e at 11
        ? | < cost 0 < new_cost cost {
            = . e at end
            = mode 2
            = log new_log
            ( slice_copy [i] old norm )
            ( slice_put [i] logs kind log )
        } {}
    } {}
    ? == mode 0 {
        = log own_log
        ( slice_copy [i] old own )
        ( slice_put [i] logs kind log )
    } {}
    ~ == ( slice_at [i] old last ) 0 { = last - last 1 }
    ( __zse_table work old last log kind next steps )
    ^ mode
}

// The sequences by the three tables, the last one first, at byte `at`: where
// they end.
simd @ __zse_sequences ( Slice u ) out i at0 ( Slice i ) seqs ( Slice u ) codes ( Slice i ) works ( Slice i ) logs → i {
    : ( Slice i ) work ( slice_window [i] works 0 ZSE_WORK )
    : ( Slice i ) steps ( slice_window [i] work ZSE_STEPS 192 )
    : i n ( slice_len [i] seqs )
    : ~ ZsBits b @ ZsBits { 0 0 at0 }
    : ~ i lls 0
    : ~ i mls 0
    : ~ i ofs 0
    : ~ i k - n 1
    ~ >= k 0 {
        : i x ( slice_at [i] seqs k )
        : i c ( slice_u32_le codes * 4 k )
        : i le ( slice_at [i] steps & c 63 )
        : i me ( slice_at [i] steps + 64 & >> c 8 63 )
        : i oe ( slice_at [i] steps + 128 & >> c 16 63 )
        ? == k - n 1 {
            = lls ( __zse_first work le )
            = mls ( __zse_first work me )
            = ofs ( __zse_first work oe )
        } {
            ( __zse_state b work ofs oe )
            ( __zse_state b work mls me )
            ( __zse_state b work lls le )
        }
        : i lx & >> le 24 31
        : i mx & >> me 24 31
        : i ox & >> oe 24 31
        // (Seven bits may be left over, and the states took 26 at the most: with
        // 30 more it is 63, the most that may wait for a flush.)
        : b many > + + lx mx ox 30
        ? many { ( __zse_flush b out ) } {}
        ( __zse_bits b & x - << 1 lx 1 lx )
        ( __zse_bits b & - & >> x 18 262143 3 - << 1 mx 1 mx )
        ? many { ( __zse_flush b out ) } {}
        ( __zse_bits b & >> x 36 - << 1 ox 1 ox )
        ( __zse_flush b out )
        = k - k 1
    }
    ( __zse_last b mls ( slice_at [i] logs ZSE_ML ) )
    ( __zse_last b ofs ( slice_at [i] logs ZSE_OF ) )
    ( __zse_last b lls ( slice_at [i] logs ZSE_LL ) )
    ( __zse_bits b 1 1 )
    ( __zse_flush b out )
    ? > . b n 0 { ( slice_put [u] out . b at # u & # i . b w 255 ) } {}
    ^ + . b at ? > . b n 0 1 0
}

// A state's low bits go out, and the symbol's step names the next one.
inline @ __zse_state inout ZsBits b ( Slice i ) work inout i state i e → v {
    : i bits & >> + state >> e 32 16 63
    ( __zse_bits b & state - << 1 bits 1 bits )
    = state ( slice_at [i] work + & e 0xFFFFFF >> state bits )
}

inline @ __zse_last inout ZsBits b i state i log → v {
    ( __zse_bits b & state - << 1 log 1 log )
}

// ── Blocks ───────────────────────────────────────────────────────────

// The block of the bytes `from` to `to` of `src`, from its literals and
// sequences, or as it is where they come to no less.
@ _zse_block inout ZsEnc e ( Slice u ) src i from i to b last → b {
    : i n - to from
    : i start . e at
    // (More than any of it can take.)
    ( __zse_room e + + + 1024 n * 2 . e nlit * 12 . e nseq )
    = . e at + start 3
    ( __zse_literals e )
    : i nseq . e nseq
    ? < nseq 128 { ( _zse_put e nseq 1 ) } {
        ? < nseq 0x7F00 { ( _zse_put e | | 128 >> nseq 8 << & nseq 255 8 2 ) } {
            ( _zse_put e | 255 << - nseq 0x7F00 8 3 )
        }
    }
    ? > nseq 0 {
        ( __zse_codes e )
        : i modes . e at
        = . e at + modes 1
        : i lm ( __zse_choose e ZSE_LL )
        : i om ( __zse_choose e ZSE_OF )
        : i mm ( __zse_choose e ZSE_ML )
        : ( Slice u ) out ( slice_from_vec [u] . e out )
        ( slice_put [u] out modes # u | | << lm 6 << om 4 << mm 2 )
        = . e at ( __zse_sequences out . e at ( slice_window [i] ( slice_from_vec [i] . e seqs ) 0 nseq ) ( slice_from_vec [u] . e codes ) ( slice_from_vec [i] . e work ) ( slice_from_vec [i] . e logs ) )
    } {}
    : i size - - . e at start 3
    : b less < size n
    ? ! less {
        ( slice_copy [u] ( slice_window [u] ( slice_from_vec [u] . e out ) + start 3 n ) ( slice_window [u] src from n ) )
        // The decoder has seen nothing of what was tried.
        = . e coded F
        : ( Slice i ) logs ( slice_from_vec [i] . e logs )
        : ~ i k 0
        ~ < k 3 { ( slice_put [i] logs k 0 ) = k + k 1 }
    } {}
    = . e at start
    ( _zse_put e | | ? last 1 0 ? less 4 0 << ? less size n 3 3 )
    = . e at + . e at ? less size n
    ^ less
}

// The literals and the sequences that a parser has found.
@ _zse_take inout ZsEnc e ( Vec u ) lits ( Vec i ) lls ( Vec i ) mls ( Vec i ) ofs → v {
    : i n ( vec_len [i] lls )
    ? < ( vec_len [i] . e seqs ) n { ( vec_resize_zeroed [i] . e seqs n ) } {}
    : ~ i k 0
    ~ < k n {
        : b _ok ( vec_set [i] . e seqs k ( _zse_seq ( vec_at [i] lls k ) ( vec_at [i] mls k ) ( vec_at [i] ofs k ) ) )
        = k + k 1
    }
    = . e nseq n
    = . e nlit ( slice_copy [u] ( slice_from_vec [u] . e lit ) ( slice_from_vec [u] lits ) )
}

// What the decoder has from the blocks before, kept while one block is written
// more than once.
: ZsKept { ( Vec u ) lens b coded ( Vec i ) dist ( Vec i ) logs }

@ _zse_kept → ZsKept { ^ @ ZsKept { ( vec_zeroed [u] 256 ) F ( vec_zeroed [i] 192 ) ( vec_zeroed [i] 3 ) } }

@ _zse_keep inout ZsEnc e inout ZsKept k → v {
    ( slice_copy [u] ( slice_from_vec [u] . k lens ) ( slice_from_vec [u] . e lens ) )
    ( slice_copy [i] ( slice_from_vec [i] . k dist ) ( slice_from_vec [i] . e dist ) )
    ( slice_copy [i] ( slice_from_vec [i] . k logs ) ( slice_from_vec [i] . e logs ) )
    = . k coded . e coded
}

@ _zse_again inout ZsEnc e inout ZsKept k → v {
    ( slice_copy [u] ( slice_from_vec [u] . e lens ) ( slice_from_vec [u] . k lens ) )
    ( slice_copy [i] ( slice_from_vec [i] . e dist ) ( slice_from_vec [i] . k dist ) )
    ( slice_copy [i] ( slice_from_vec [i] . e logs ) ( slice_from_vec [i] . k logs ) )
    = . e coded . k coded
}

@ _zse_append inout ZsEnc e ( Slice u ) bytes → v {
    : i n ( slice_len [u] bytes )
    ( __zse_room e n )
    ( slice_copy [u] ( slice_window [u] ( slice_from_vec [u] . e out ) . e at n ) bytes )
    = . e at + . e at n
}

// ── Matches ──────────────────────────────────────────────────────────

// How many bytes from `b` on are those from `a` on, which is before it, up to
// the byte `to`.
inline @ __zse_agree ( Slice u ) src i a i b i to → i {
    : ~ i k 0
    ~ <= + + b k 8 to {
        : i x ^^ ( slice_u64_le src + a k ) ( slice_u64_le src + b k )
        ? != x 0 { ^ + k >> # i ( nurl_ctz # u64 x ) 3 } {}
        = k + k 8
    }
    ~ & < + b k to == ( slice_byte src + a k ) ( slice_byte src + b k ) { = k + k 1 }
    ^ k
}

// Where the block being searched is, and what has been found in it.
: ZseAt {
    i at  // the next byte to look at
    i anchor  // the first one that no sequence has yet
    i nlit
    i nseq
    i rep0
    i rep1
}

// The literals from the anchor to `from`, and `ml` bytes from there on that are
// also `back` bytes before.
inline @ __zse_found inout ZseAt a ( Slice u ) src ( Slice u ) lit ( Slice i ) seqs i from i ml i back → v {
    : i ll - from . a anchor
    ( __zse_take src . a anchor lit . a nlit ll )
    = . a nlit + . a nlit ll
    // The offsets used last have the numbers 1 and 2, or, right after a match,
    // the second of them has 1 and the first none: a match that goes on with it,
    // from one block into the next, gives it in full, and it is then both.
    : ~ i of + back 3
    ? & > ll 0 == back . a rep0 { = of 1 } {
        ? & != back . a rep0 == back . a rep1 { = of ? > ll 0 2 1 } {}
        = . a rep1 . a rep0
        = . a rep0 back
    }
    ( slice_put [i] seqs . a nseq ( _zse_seq ll ml of ) )
    = . a nseq + . a nseq 1
    = . a at + from ml
    = . a anchor . a at
}

// Copy `n` literals from `from` to place `to`.
inline @ __zse_take ( Slice u ) src i from ( Slice u ) lit i to i n → v {
    ? <= from - ( slice_len [u] src ) + 32 n {
        ( slice_put_v128 lit to ( slice_v128 src from ) )
        : ~ i k 16
        ~ < k n {
            ( slice_put_v128 lit + to k ( slice_v128 src + from k ) )
            = k + k 16
        }
    } { ( slice_copy [u] ( slice_window [u] lit to n ) ( slice_window [u] src from n ) ) }
}

// The tables hold for each hash the place where it was last, its low 27 bits,
// and five more bits of the hash above them. So most of what is not the same
// is told from the entry alone, without a look at the place, which is seldom
// near; and there is no place that a frame could be too long for: one that is
// 128 MiB further back or more is taken for a nearer one, where the bytes are
// another's, and compared like any other.
: i ZSE_FAR 134217727

// A hash of eight bytes, or five, with those five bits lowest.
inline @ __zse_hash8 u64 w i shift → i { ^ # i >> * w 0xCF1BBCDCB7A56463 & shift 63 }

inline @ __zse_hash5 u64 w i shift → i { ^ # i >> * << w 24 0xCF1BBCDCBB & shift 63 }

inline @ __zse_note ( Slice u32 ) heads i h i at → v {
    ( slice_put [u32] heads >> h 5 # u32 | & at ZSE_FAR << h 27 )
}

// What the entry of the hash `h` says for place `at`: how far back, or 0 where
// it is another hash's.
inline @ __zse_back ( Slice u32 ) heads i h i at → i {
    : i e # i ( slice_at [u32] heads >> h 5 )
    ^ ? == & ^^ e << h 27 0xF8000000 0 & - at e ZSE_FAR 0
}

inline @ __zse_word_at ( Slice u ) src i at → u64 { ^ # u64 ( slice_u64_le src at ) }

// Matches by the two tables, for the bytes up to `to`.
simd @ __zse_double inout ZsEnc e inout ZseAt found ( Slice u ) src i to → v {
    : ( Slice u32 ) longs ( slice_from_vec [u32] . e longs )
    : ( Slice u32 ) shorts ( slice_from_vec [u32] . e shorts )
    : ( Slice u ) lit ( slice_from_vec [u] . e lit )
    : ( Slice i ) seqs ( slice_from_vec [i] . e seqs )
    : i ls - # i ( nurl_clz # u64 ( slice_len [u32] longs ) ) 4
    : i ss - # i ( nurl_clz # u64 ( slice_len [u32] shorts ) ) 4
    : i end - to 9
    : ~ ZseAt a found
    ~ T {
        // A step grows by one for each 256 bytes in which nothing was found.
        : ~ i step 1
        : ~ i patience + . a at 256
        : ~ i at . a at
        : ~ i next + at 1
        ? > next end { break } {}
        : ~ u64 w ( __zse_word_at src at )
        : ~ i h ( __zse_hash8 w ls )
        : ~ i back ( __zse_back longs h at )
        : ~ u64 w1 0
        : ~ i h1 0
        : ~ i back1 0
        : ~ i near 0
        : ~ i kind 0
        ~ T {
            : i g ( __zse_hash5 w ss )
            = near ( __zse_back shorts g at )
            ( __zse_note longs h at )
            ( __zse_note shorts g at )
            ? == ( slice_u32_le src - + at 1 . a rep0 ) & # i >> w 8 0xFFFFFFFF { = kind 1 break } {}
            = w1 ( __zse_word_at src next )
            = h1 ( __zse_hash8 w1 ls )
            ? != back 0 { ? == ( __zse_word_at src - at back ) w { = kind 2 break } {} } {}
            = back1 ( __zse_back longs h1 next )
            ? != near 0 {
                // Four or five bytes from far back are dearer than they are as
                // literals.
                : i x ^^ ( slice_u64_le src - at near ) # i w
                ? & == & x 0xFFFFFFFF 0 == >> near - * 4 >> # i ( nurl_ctz # u64 x ) 3 6 0 { = kind 3 break } {}
            } {}
            ? >= next patience { = step + step 1 = patience + patience 256 } {}
            = at next
            = w w1
            = h h1
            = back back1
            = next + next step
            ? > next end { break } {}
        }
        ? == kind 0 { break } {}
        : ~ i from at
        : ~ i ml 0
        : ~ i off . a rep0
        ? == kind 1 {
            = from + at 1
            = ml + 4 ( __zse_agree src - + at 5 off + at 5 to )
        } {
            ? == kind 2 {
                = off back
                = ml + 8 ( __zse_agree src - + at 8 off + at 8 to )
            } {
                // Perhaps there is a long one from the next place on.
                = off near
                = ml + 4 ( __zse_agree src - + at 4 off + at 4 to )
                ? != back1 0 {
                    ? == ( __zse_word_at src - next back1 ) w1 {
                        : i more + 8 ( __zse_agree src - + next 8 back1 + next 8 to )
                        ? > more ml { = ml more = from next = off back1 } {}
                    } {}
                } {}
                ? < step 4 { ( __zse_note longs h1 next ) } {}
            }
            ~ & & > from . a anchor > from off == ( slice_byte src - from 1 ) ( slice_byte src - - from off 1 ) {
                = from - from 1
                = ml + ml 1
            }
        }
        ( __zse_found a src lit seqs from ml off )
        ? <= . a at end {
            // Some of the places in the match are noted too.
            : u64 x ( __zse_word_at src + at 2 )
            ( __zse_note longs ( __zse_hash8 x ls ) + at 2 )
            ( __zse_note shorts ( __zse_hash5 x ss ) + at 2 )
            : i last - . a at 2
            ( __zse_note longs ( __zse_hash8 ( __zse_word_at src last ) ls ) last )
            ( __zse_note shorts ( __zse_hash5 ( __zse_word_at src + last 1 ) ss ) + last 1 )
            // Often the offset before the last one goes on right here.
            ~ & <= . a at end & <= . a rep1 . a at == ( slice_u32_le src . a at ) ( slice_u32_le src - . a at . a rep1 ) {
                : i here . a at
                : u64 y ( __zse_word_at src here )
                ( __zse_note longs ( __zse_hash8 y ls ) here )
                ( __zse_note shorts ( __zse_hash5 y ss ) here )
                ( __zse_found a src lit seqs here + 4 ( __zse_agree src - + here 4 . a rep1 + here 4 to ) . a rep1 )
            }
        } {}
    }
    = found a
}

// ── Chains ───────────────────────────────────────────────────────────

// A match: how many bytes, how far back, and about how many bits it saves.
: ZseMatch { i ml i off i worth }

: i ZSE_LIT_BITS 5  // about what a literal takes

// Every place from `from` to before `to` goes into the chain of its four bytes,
// and into the table of its eight.
inline @ __zse_chain ( Slice u ) src ( Slice u32 ) longs ( Slice u32 ) heads ( Slice u32 ) before i ls i shift i from i to → v {
    : ~ i k from
    ~ < k to {
        : u64 w ( __zse_word_at src k )
        ( __zse_note longs ( __zse_hash8 w ls ) k )
        : i h ( __zse_hash4 & # i w 0xFFFFFFFF shift )
        ( slice_put [u32] before & k - ( slice_len [u32] before ) 1 ( slice_at [u32] heads h ) )
        ( slice_put [u32] heads h # u32 k )
        = k + k 1
    }
}

inline @ __zse_hash4 i w i shift → i { ^ >> & * w 2654435761 0xFFFFFFFF & shift 31 }

// The best match for the bytes at `at`: of `tries` places in the chain, of the
// last one with the same eight bytes, and of the last offset, `rep` (0: it is
// not to be had here).
inline @ __zse_find ( Slice u ) src ( Slice u32 ) longs ( Slice u32 ) heads ( Slice u32 ) before i ls i shift i at i to i rep i tries → ZseMatch {
    : ~ ZseMatch m @ ZseMatch { 3 0 0 }
    : u64 eight ( __zse_word_at src at )
    : i four & # i eight 0xFFFFFFFF
    ? != rep 0 {
        ? == ( slice_u32_le src - at rep ) four {
            = . m ml + 4 ( __zse_agree src - + at 4 rep + at 4 to )
            = . m off rep
            = . m worth - * . m ml ZSE_LIT_BITS 1
        } {}
    } {}
    : i far ( __zse_back longs ( __zse_hash8 eight ls ) at )
    ? != far 0 {
        ? == ( __zse_word_at src - at far ) eight {
            : i ml + 8 ( __zse_agree src - + at 8 far + at 8 to )
            : i worth - * ml ZSE_LIT_BITS + 8 ( __zse_hbit far )
            ? > worth . m worth { = m @ ZseMatch { ml far worth } } {}
        } {}
    } {}
    : i ring - ( slice_len [u32] before ) 1
    : ~ i back & - at # i ( slice_at [u32] heads ( __zse_hash4 four shift ) ) ZSE_FAR
    : ~ i left tries
    ~ & > left 0 > back 0 {
        : i was - at back
        // (Only one that is longer than the best so far is worth its bits: the
        // four bytes that end there tell most of the others.)
        ? & <= + at . m ml - to 1 == ( slice_u32_le src - + was . m ml 3 ) ( slice_u32_le src - + at . m ml 3 ) {
            ? == ( slice_u32_le src was ) four {
                : i ml + 4 ( __zse_agree src + was 4 + at 4 to )
                : i worth - * ml ZSE_LIT_BITS + 8 ( __zse_hbit back )
                ? & > worth . m worth > ml . m ml { = m @ ZseMatch { ml back worth } } {}
            } {}
        } {}
        // The chain goes on as far as the ring has not been written over.
        : i then & - at # i ( slice_at [u32] before & was ring ) ZSE_FAR
        ? | <= then back > then ring { break } {}
        = back then
        = left - left 1
    }
    ^ m
}

// Matches by the chains, for the bytes up to `to`: one is taken when the next
// place has none that saves more than a literal's bits more.
simd @ __zse_lazy inout ZsEnc e inout ZseAt found ( Slice u ) src i from i to i tries → v {
    : ( Slice u32 ) longs ( slice_from_vec [u32] . e longs )
    : ( Slice u32 ) heads ( slice_from_vec [u32] . e shorts )
    : ( Slice u32 ) before ( slice_from_vec [u32] . e before )
    : ( Slice u ) lit ( slice_from_vec [u] . e lit )
    : ( Slice i ) seqs ( slice_from_vec [i] . e seqs )
    : i ls - # i ( nurl_clz # u64 ( slice_len [u32] longs ) ) 4
    : i shift - # i ( nurl_clz # u64 ( slice_len [u32] heads ) ) 31
    : i end - to 9
    : ~ ZseAt a found
    : ~ i noted from
    ~ <= . a at end {
        : ~ i at . a at
        ( __zse_chain src longs heads before ls shift noted at )
        = noted at
        : ~ ZseMatch m ( __zse_find src longs heads before ls shift at to ? > at . a anchor . a rep0 0 tries )
        ? > . m off 0 {
            ~ < at end {
                ( __zse_chain src longs heads before ls shift noted + at 1 )
                = noted + at 1
                : ZseMatch n ( __zse_find src longs heads before ls shift + at 1 to . a rep0 tries )
                ? <= . n worth + . m worth ZSE_LIT_BITS { break } {}
                = m n
                = at + at 1
            }
            ( __zse_found a src lit seqs at . m ml . m off )
        } { = . a at + at 1 }
    }
    // (What a match has covered up to the block's end belongs in the chains.)
    ( __zse_chain src longs heads before ls shift noted ? < . a at end . a at end )
    = found a
}

// ── Frames ───────────────────────────────────────────────────────────

// The blocks of a frame, by a level up to 12.
@ _zse_run inout ZsEnc e ( Slice u ) src i level → v {
    : i n ( slice_len [u] src )
    : ~ i from 0
    ~ < from n {
        : i to ? < - n from ZSE_BLOCK n + from ZSE_BLOCK
        // (No sequence is of fewer than four bytes.)
        : i most + 8 >> - to from 2
        ? < ( vec_len [i] . e seqs ) most { ( vec_resize_zeroed [i] . e seqs most ) } {}
        : ~ ZseAt a @ ZseAt { ? > from 0 from 1 from 0 0 . e rep0 . e rep1 }
        ? < level 5 { ( __zse_double e a src to ) } {
            ( __zse_lazy e a src ? > from 8 - from 8 0 to ? < level 7 4 ? < level 10 16 48 )
        }
        ( __zse_take src . a anchor ( slice_from_vec [u] . e lit ) . a nlit - to . a anchor )
        = . e nlit + . a nlit - to . a anchor
        = . e nseq . a nseq
        ? ( _zse_block e src from to == to n ) {
            = . e rep0 . a rep0
            = . e rep1 . a rep1
        } {}
        = from to
    }
    ? == n 0 { ( _zse_put e 1 3 ) } {}
}
