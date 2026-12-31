// stdlib/std/zstd.nu — Zstandard (RFC 8878) in pure NURL.
//
// This is the real format, not a subset: frames with or without a
// declared content size, raw / RLE / compressed blocks, Huffman-coded
// literals in one or four bitstreams (with a tree that is itself FSE-
// compressed, or repeated from the previous block), FSE-coded sequences
// in all four table modes, the three repeat offsets with their
// literals-length-zero exception, skippable frames, multi-frame
// concatenation, and the XXH64 content checksum. Output of `zstd -1`
// through `zstd -19 --ultra` decodes here byte for byte.
//
// Why in the stdlib rather than behind an FFI: `ext/compress.nu` used to
// reach libzstd, which made zstd unavailable wherever that library is
// not — a freestanding build, a unikernel, wasm, or any machine without
// libzstd-dev — and made the *whole* module fail to compile there. A
// format is not a dependency.
//
//   ( zstd_decode       ( Vec u ) src )            → !( Vec u ) ZstdErr
//   ( zstd_decode_limit ( Vec u ) src i max_out )  → !( Vec u ) ZstdErr
//   ( zstd_content_size ( Vec u ) src )            → ?i
//   ( zstd_err_name     ZstdErr e )                → s
//
// `zstd_decode` decodes every frame in `src` and concatenates the
// results, which is what the `zstd` CLI does with a concatenated file.
// `zstd_decode_limit` refuses at `max_out` bytes — use it on input you
// did not produce, because a 100 kB frame can legally declare gigabytes.
// `zstd_content_size` reads the first frame's declared size without
// decoding anything; it is absent when the producer streamed the frame.
//
// Inputs are BORROWED. The returned Vec is OWNED — the caller's, dropped
// with its owner.
//
// Not supported: dictionaries (`ZstdUnsupported` — a frame that names a
// dictionary ID cannot be decoded without it, and silently producing
// wrong bytes is worse than refusing).
//
//   ( zstd_encode       ( Vec u ) src )            → ( Vec u )   level 3
//   ( zstd_encode_at    ( Vec u ) src i level )    → ( Vec u )
//
// The levels mean what they mean to the `zstd` CLI: 1 to 4 look in two
// tables of hashes, 5 to 12 walk chains of earlier places and look one
// place ahead, 13 and up price every way through a block and take the
// cheapest (the parser below). std/zstd_encode.nu writes the blocks of
// all of them, std/zstd_decode.nu reads frames.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/hash_xxh64.nu`
$ `stdlib/std/zstd_decode.nu`
$ `stdlib/std/zstd_encode.nu`
$ `stdlib/std/code_lengths.nu`

@ zstd_err_name ZstdErr e → s {
    ^ ?? e {
        ZstdMagic → `ZstdMagic`
        ZstdCorrupt → `ZstdCorrupt`
        ZstdTruncated → `ZstdTruncated`
        ZstdChecksum → `ZstdChecksum`
        ZstdUnsupported → `ZstdUnsupported`
        ZstdTooLarge → `ZstdTooLarge`
    }
}

@ zstd_decode_limit ( Vec u ) src i max_out → !( Vec u ) ZstdErr {
    : ~ ZsDec d ( _zstd_dec max_out )
    ( _zstd_run d ( slice_from_vec [u] src ) )
    ? != . d err 0 { ^ @ !( Vec u ) ZstdErr { F ( _zstd_err . d err ) } } {}
    ^ @ !( Vec u ) ZstdErr { T ( _zstd_bytes d ) }
}

@ zstd_decode ( Vec u ) src → !( Vec u ) ZstdErr {
    ^ ( zstd_decode_limit src 0x7FFFFFFFFFFFFFFF )
}

// The first frame's declared content size, without decoding anything.
// Absent when the frame was produced by a streaming compressor that did
// not know the size in advance.
@ zstd_content_size ( Vec u ) src → ?i {
    : ( Slice u ) x ( slice_from_vec [u] src )
    : i n ( slice_len [u] x )
    ? < n 6 { ^ @ ?i { F } } {}
    ? != ( slice_u32_le x 0 ) ZS_MAGIC { ^ @ ?i { F } } {}
    : i about ( slice_byte x 4 )
    : i bytes ( _zstd_size_bytes about )
    : i named & about 3
    : i at + ? == & about 32 0 6 5 ? == named 3 4 named
    ? | == bytes 0 > + at bytes n { ^ @ ?i { F } } {}
    ^ @ ?i { T ( _zstd_size x at bytes ) }
}

// Index of the highest set bit, -1 for zero. floor(log2 x) for x > 0.
@ __zs_hbit i x → i {
    ? <= x 0 { ^ -1 } {}
    ^ - 63 # i ( nurl_clz # u64 x )
}

@ __zs_zeros i n → ( Vec i ) {
    : ( Vec i ) v ( vec_with_cap [i] ? > n 0 n 1 )
    : ~ i k 0
    ~ < k n { ( vec_push [i] v 0 ) = k + k 1 }
    ^ v
}

@ __zs_pl * i p i at i a i b i c i d i e i f i g i h → i {
    = . p at a
    = . p + at 1 b
    = . p + at 2 c
    = . p + at 3 d
    = . p + at 4 e
    = . p + at 5 f
    = . p + at 6 g
    = . p + at 7 h
    ^ + at 8
}

// The last four of a table whose length is 4 past a multiple of 8: the
// eight-wide form would write past its end.
@ __zs_pl4 * i p i at i a i b i c i d → i {
    = . p at a
    = . p + at 1 b
    = . p + at 2 c
    = . p + at 3 d
    ^ + at 4
}

// Literals-length codes 0..35: 16 direct values, then widening fields.
@ __zs_ll_extra → ( Vec i ) {
    : ( Vec i ) v ( __zs_zeros 36 )
    : *i p ( vec_data [i] v )
    : ~ i at 16
    = at ( __zs_pl p at 1 1 1 1 2 2 3 3 )
    = at ( __zs_pl p at 4 6 7 8 9 10 11 12 )
    = at ( __zs_pl4 p at 13 14 15 16 )
    ^ v
}

// Match-length codes 0..52: 32 direct values (baseline code+3), then
// the same widening shape.
@ __zs_ml_extra → ( Vec i ) {
    : ( Vec i ) v ( __zs_zeros 53 )
    : *i p ( vec_data [i] v )
    : ~ i at 32
    = at ( __zs_pl p at 1 1 1 1 2 2 3 3 )
    = at ( __zs_pl p at 4 4 5 7 8 9 10 11 )
    = at ( __zs_pl4 p at 12 13 14 15 )
    = . p at 16
    ^ v
}

@ __zs_ll_base ( Vec i ) extra → ( Vec i ) {
    : ( Vec i ) v ( __zs_zeros 36 )
    : *i p ( vec_data [i] v )
    : *i e ( vec_data [i] extra )
    : ~ i c 0
    ~ < c 16 { = . p c c = c + c 1 }
    ~ < c 36 {
        = . p c + # i . p - c 1 << 1 # i . e - c 1
        = c + c 1
    }
    ^ v
}

@ __zs_ml_base ( Vec i ) extra → ( Vec i ) {
    : ( Vec i ) v ( __zs_zeros 53 )
    : *i p ( vec_data [i] v )
    : *i e ( vec_data [i] extra )
    : ~ i c 0
    ~ < c 32 { = . p c + c 3 = c + c 1 }
    ~ < c 53 {
        = . p c + # i . p - c 1 << 1 # i . e - c 1
        = c + c 1
    }
    ^ v
}

@ __zs_ll_default ( Vec i ) freq → i {
    : *i p ( vec_data [i] freq )
    : ~ i at 0
    = at ( __zs_pl p at 4 3 2 2 2 2 2 2 )
    = at ( __zs_pl p at 2 2 2 2 2 1 1 1 )
    = at ( __zs_pl p at 2 2 2 2 2 2 2 2 )
    = at ( __zs_pl p at 2 3 2 1 1 1 1 1 )
    = at ( __zs_pl p at -1 -1 -1 -1 0 0 0 0 )
    ^ 36
}

@ __zs_ml_default ( Vec i ) freq → i {
    : *i p ( vec_data [i] freq )
    : ~ i at 0
    = at ( __zs_pl p at 1 4 3 2 2 2 2 2 )  // 0..7
    = at ( __zs_pl p at 2 1 1 1 1 1 1 1 )  // 8..15
    = at ( __zs_pl p at 1 1 1 1 1 1 1 1 )  // 16..23
    = at ( __zs_pl p at 1 1 1 1 1 1 1 1 )  // 24..31
    = at ( __zs_pl p at 1 1 1 1 1 1 1 1 )  // 32..39
    = at ( __zs_pl p at 1 1 1 1 1 1 -1 -1 )  // 40..47
    = at ( __zs_pl p at -1 -1 -1 -1 -1 0 0 0 )  // 48..52 (+ pad)
    ^ 53
}

@ __zs_hash4 * u p i at i hlog → i {
    : i v | | | # i . p at << # i . p + at 1 8
    << # i . p + at 2 16 << # i . p + at 3 24
    ^ & >> # u64 * v 2654435761 - 32 hlog - << 1 hlog 1
}

// How many bytes from `a` on are the same as from `b` on, a word at a time.
inline @ __zs_matchlen * u p i a i b i limit → i {
    : ~ i k 0
    : i words - limit + b 8
    ~ <= k words {
        : u64 x ^^ ( nurl_v128_get64 ( nurl_v128_ldn # *u + # i p + a k 8 ) 0 ) ( nurl_v128_get64 ( nurl_v128_ldn # *u + # i p + b k 8 ) 0 )
        ? != x # u64 0 { ^ + k >> # i ( nurl_ctz x ) 3 } {}
        = k + k 8
    }
    ~ && < + b k limit == # i . p + a k # i . p + b k { = k + k 1 }
    ^ k
}

// ── Optimal parser (levels 13+) ─────────────────────────────────────
//
// The greedy parser above chooses each match on its own; this one
// chooses the SET of matches with the smallest priced total, which is
// the difference between beating `zstd -3` and chasing `zstd -19`.
//
// It is a shortest-path problem: node = position in the block, edge =
// one literal or one match, weight = the bits that choice will cost.
// Positions are relaxed left to right, so by the time a position is
// extended its own cost is final. Three things make the classic DP
// match this format:
//
//  * REPEAT OFFSETS make edge weights history-dependent — offbase 1
//    costs ~2 bits but only if the offset matches a rep slot, and the
//    slots depend on the path. Exact handling would need reps in the
//    node state; like the reference's btultra2, each position instead
//    CARRIES the rep state of its best arrival, which is exact along
//    the chosen path and approximate off it.
//  * The LITERALS-LENGTH code prices a whole run at once, so a match
//    edge pays its run's LL code and a literal edge pays only the
//    literal byte; the run length rides along in the arrival state.
//  * Prices must come from somewhere. Pass 1 prices literals from the
//    block's own byte counts and sequences from the predefined
//    distributions; pass 2 reprices everything from what pass 1
//    actually chose and parses again. (The reference's btultra2 is
//    this same two-pass shape.)
//
// A match longer than `suff` ends deliberation: it is taken whole and
// the parse resumes after it, exactly so that a megabyte of zeros costs
// one decision, not half a billion relaxations.

: i ZS_OPT_SUFF 1024
: i ZS_OPT_FARTHEST 4096  // two texts that agree so far are taken for the same in the trees
: i ZS_OPT_CANDS 32  // so many of a place's matches are kept for the replays
: i ZS_OPT_RUNS 1024
: i ZS_OPT_MLBITS 20  // a match's length, in a candidate's second word
: i ZS_REACH 134217728  // the window of the largest frame: no match is from further back
: i ZS_OPT_INF 0x0FFFFFFFFFFFFFFF
: i32 ZS_OPT_FAR 0x3FFFFFFF  // the price of a place not reached: a block's costs a tenth of it
: i ZS_H3_MASK 65535

// log2 in 1/16ths of a bit: floor-log2 plus a parabolic correction for
// the fraction, within ~0.02 bit of the true value — plenty for prices.
@ __zs_log2_16 i x → i {
    ? <= x 1 { ^ 0 } {}
    : i l ( __zs_hbit x )
    : ~ i frac 0
    ? >= l 4 { = frac & >> x - l 4 15 } { = frac & << x - 4 l 15 }
    : i corr >> + * * frac - 16 frac 5 128 8
    ^ + + << l 4 frac corr
}

// Symbol prices from occurrence counts: price = log2(total/count),
// in 1/16 bits. An unseen symbol prices one bit past the rarest.
@ __zs_prices_16 * i cnt i n * i price → v {
    : ~ i total 0
    : ~ i s 0
    ~ < s n { = total + total # i . cnt s = s + s 1 }
    ? <= total 0 { = total 1 } {}
    : i lt ( __zs_log2_16 total )
    = s 0
    ~ < s n {
        : i c # i . cnt s
        = . price s ? > c 0 - lt ( __zs_log2_16 c ) + lt 16
        = s + s 1
    }
}

@ __zs_fill0 * i pp i n → v {
    : ~ i s 0
    ~ < s n { = . pp s 0 = s + s 1 }
}

// Code lookups over raw base-table pointers (the Vec forms above walk
// the same tables; these avoid re-fetching vec_data in a hot loop).
@ __zs_ll_code_p * i basep i ll → i {
    ? < ll 16 { ^ ll } {}
    : ~ i c 16
    ~ & < c 35 <= # i . basep + c 1 ll { = c + c 1 }
    ^ c
}

@ __zs_ml_code_p * i basep i ml → i {
    ? < ml 35 { ^ - ml 3 } {}
    : ~ i c 32
    ~ & < c 52 <= # i . basep + c 1 ml { = c + c 1 }
    ^ c
}

// Everything one block's parse needs, behind one pointer: the input,
// the match-finder tables, the DP arrays, and the price tables. The
// arrays are allocated once per encode and rewritten per block.
: ZsOpt {
    * u p
    i bstart
    i blen
    i total  // the length of the input
    * u32 hp  // by the hash of four bytes, the last place that has it (+ 1): a tree's root
    * u32 tp  // the trees: for a place, the next one whose text is smaller, and larger
    * i h3p  // hash3 last-position table
    i hlog
    i treemask
    i attempts
    i suff
    i skipu  // skip-until, set by an immediate take
    * i32 cost  // DP: best arrival price, 1/16 bits
    * i32 bln  // DP: arriving match length; 0 = literal
    * i32 bof  // DP: arriving match offset (raw distance)
    * i32 blit  // DP: literal run at this arrival, once it is visited (__zs_opt_arrive)
    * i32 br0  // DP: rep state at this arrival, once it is visited
    * i32 br1
    * i32 br2
    * i32 mlen  // a match's price by its length, below ZS_OPT_SUFF
    * i litp  // price tables (extras folded in)
    * i llp
    * i mlp
    * i ofp
    * i llbp  // code base tables
    * i mlbp
    * i32 litw  // a literal's price, and what the run's code costs more for it, by the
    * i32 runw  // run before it (below ZS_OPT_RUNS), for the replay
    * i32 cat  // where the candidates of a position begin in `cand`; those of the next end them
    ( Vec i32 ) cand  // …two words each: the offset, and the length with the offset's code
    i cands  // how many the position being searched has
    i rep0  // rep state at block start
    i rep1
    i rep2
}

// Relax one candidate over a run of lengths, all below ZS_OPT_SUFF. What the match
// leaves behind (the literals before it, the offsets that can be repeated) follows
// from where it starts, and is worked out for the arrivals that are visited, once
// each: __zs_opt_arrive. Written here, at every length of every candidate, it was
// eight words for each better price.
inline @ __zs_opt_relax inout ZsOpt o i k i c0 i off i lmin i lmax → v {
    : *i32 costp # *i32 + # i . o cost * k 4
    : *i32 blnp # *i32 + # i . o bln * k 4
    : *i32 bofp # *i32 + # i . o bof * k 4
    : *i32 mlenp . o mlen
    : i32 base # i32 c0
    : ~ i L lmin
    ~ <= L lmax {
        : i32 tot + base . mlenp L
        ? < tot . costp L {
            = . costp L tot
            = . blnp L # i32 L
            = . bofp L # i32 off
        } {}
        = L + L 1
    }
}

// The one length of a match that is taken whole.
@ __zs_opt_take inout ZsOpt o i k i c0 i off i ml → v {
    : *i mlpp . o mlp
    : *i32 costp . o cost
    : *i32 blnp . o bln
    : *i32 bofp . o bof
    : i tot + c0 # i . mlpp ( __zs_ml_code_p . o mlbp ml )
    ? < tot # i . costp + k ml {
        = . costp + k ml # i32 tot
        = . blnp + k ml # i32 ml
        = . bofp + k ml # i32 off
    } {}
}

// Position `k` is visited, so its best arrival is final: how many literals run there,
// and the offsets that can be repeated from there.
@ __zs_opt_arrive inout ZsOpt o i k → v {
    ? == k 0 { ^ } {}
    : *i32 blitp . o blit
    : *i32 br0p . o br0
    : *i32 br1p . o br1
    : *i32 br2p . o br2
    : *i32 blnp . o bln
    : *i32 bofp . o bof
    : i ml # i . blnp k
    ? == ml 0 {
        = . blitp k # i32 + # i . blitp - k 1 1
        = . br0p k . br0p - k 1
        = . br1p k . br1p - k 1
        = . br2p k . br2p - k 1
        ^
    } {}
    : i from - k ml
    : i32 off . bofp k
    : i32 r0 . br0p from
    : i32 r1 . br1p from
    = . blitp k # i32 0
    = . br0p k off
    // (An offset that is one of the first two leaves the rest as it was.)
    = . br1p k ? == off r0 r1 r0
    = . br2p k ? || == off r0 == off r1 . br2p from r1
}

// A candidate of the position being searched, for the replays.
@ __zs_opt_keep inout ZsOpt o i off i ml → v {
    ( vec_push [i32] . o cand # i32 off )
    ( vec_push [i32] . o cand # i32 | ml << ( __zs_hbit + off 3 ) ZS_OPT_MLBITS )
    = . o cands + . o cands 1
}

// All match edges out of position k: the three rep offsets (length 3
// up — an ML code starts at 3, and a rep is the cheapest offset there
// is), one hash3 candidate (the length-3 matches the 4-byte hash can
// never see), and those of the tree of the places with the same four bytes.
// A candidate is kept only when strictly longer than everything cheaper: on
// the way down the tree the offsets grow, so for any target length the first
// candidate that covers it is the cheapest, and each candidate relaxes only
// the lengths the previous one could not reach.
inline @ __zs_opt_matches inout ZsOpt o i k → v {
    : *u p . o p
    : i bstart . o bstart
    : i n . o blen
    : i absk + bstart k
    : i bend + bstart n
    : *i32 costp . o cost
    : *i32 blitp . o blit
    : *i32 br0p . o br0
    : *i32 br1p . o br1
    : *i32 br2p . o br2
    : *i llpp . o llp
    : *i ofpp . o ofp
    : i ck # i . costp k
    : i lr # i . blitp k
    : i r0 # i . br0p k
    : i r1 # i . br1p k
    : i r2 # i . br2p k
    : i cbase + ck # i . llpp 0
    : i suff . o suff
    : ~ i bestlen 2
    : ~ i bestoff 0
    : ~ i bestofp 0
    // Rep candidates. With no literals before the match the slots
    // shift: rep0 itself is unreachable and rep0-1 appears — mirror of
    // the decoder's __zs_offset.
    : ~ i ri 0
    ~ < ri 3 {
        : ~ i rv 0
        ? > lr 0 {
            = rv ? == ri 0 r0 ? == ri 1 r1 r2
        } {
            = rv ? == ri 0 r1 ? == ri 1 r2 - r0 1
        }
        : i ob + ri 1
        ? & > rv 0 <= rv absk {
            : i src0 - absk rv
            ? == # i . p src0 # i . p absk {
                : i ml ( __zs_matchlen p src0 absk bend )
                ? >= ml 3 {
                    : i ofprice # i . ofpp ( __zs_hbit ob )
                    ? >= ml suff {
                        ? > ml bestlen {
                            = bestlen ml
                            = bestoff rv
                            = bestofp ofprice
                        } {}
                    } {
                        ( __zs_opt_relax o k + cbase ofprice rv 3 ml )
                        ? > ml bestlen {
                            = bestlen ml
                            = bestoff rv
                            = bestofp ofprice
                        } {}
                    }
                } {}
            } {}
        } {}
        = ri + ri 1
    }
    = . o cands 0
    ? < bestlen suff {
        // hash3: one candidate, the most recent position with these
        // three bytes. Worth having because a length-3 match at a
        // small offset beats three literals, and the 4-byte hash is
        // blind to it.
        : *i h3pp . o h3p
        : i v3 | | # i . p absk << # i . p + absk 1 8 << # i . p + absk 2 16
        : i h3i2 * 2 & >> * v3 2654435761 16 ZS_H3_MASK
        : ~ i h3q 0
        ~ & < h3q 2 < bestlen suff {
            : i cand3 # i . h3pp + h3i2 h3q
            = h3q + h3q 1
            ? > cand3 0 {
                : i cpos - cand3 1
                : i off - absk cpos
                ? & & > off 0 <= off ZS_REACH == # i . p cpos # i . p absk {
                    : i ml ( __zs_matchlen p cpos absk bend )
                    ? & >= ml 3 > ml bestlen {
                        : i ofprice # i . ofpp ( __zs_hbit + off 3 )
                        ( __zs_opt_keep o off ml )
                        ? >= ml suff {
                            = bestlen ml
                            = bestoff off
                            = bestofp ofprice
                        } {
                            : i lmin ? > + bestlen 1 3 + bestlen 1 3
                            ( __zs_opt_relax o k + cbase ofprice off lmin ml )
                            = bestlen ml
                            = bestoff off
                            = bestofp ofprice
                        }
                    } {}
                } {}
            } {}
        }
    } {}
    ? && < bestlen suff <= + absk 8 . o total {
        // The places with these four bytes, in a tree ordered by the text that
        // begins at them, the latest one at the root: on the way down to where
        // this one belongs every step meets the longest match that is left, and
        // a text is compared only from where it can differ. This place becomes
        // the root, and what it passes goes to its left or its right.
        : *u32 hpp . o hp
        : *u32 tpp . o tp
        : i mask . o treemask
        : i far . o total
        : i h4 ( __zs_hash4 p absk . o hlog )
        : i oldest ? > absk mask - absk mask 0
        : ~ i cand # i . hpp h4
        = . hpp h4 # u32 + absk 1
        : ~ i left << & absk mask 1  // where the next smaller one goes
        : ~ i right + left 1
        : ~ i cl 0  // how far the last smaller one agrees, and the last larger one
        : ~ i cr 0
        : ~ i tries . o attempts
        ~ && > cand oldest > tries 0 {
            : i cpos - cand 1
            : i node << & cpos mask 1
            = tries - tries 1
            : i known ? < cl cr cl cr
            : i to ? < far + absk ZS_OPT_FARTHEST far + absk ZS_OPT_FARTHEST
            : i ml0 + known ( __zs_matchlen p + cpos known + absk known to )
            : i ml ? > ml0 - n k - n k ml0
            ? && >= ml 4 > ml bestlen {
                : i off - absk cpos
                : i ofprice # i . ofpp ( __zs_hbit + off 3 )
                ? < . o cands ZS_OPT_CANDS { ( __zs_opt_keep o off ml ) } {}
                ? < ml suff { ( __zs_opt_relax o k + cbase ofprice off ? > + bestlen 1 4 + bestlen 1 4 ml ) } {}
                = bestlen ml
                = bestoff off
                = bestofp ofprice
            } {}
            // (As far as anybody looks they are the same: it takes the other's place.)
            ? >= + absk ml0 to {
                = . tpp left . tpp node
                = . tpp right . tpp + node 1
                = left -1
                break
            } {}
            ? < . p + cpos ml0 . p + absk ml0 {
                = . tpp left # u32 cand
                = left + node 1
                = cl ml0
                = cand # i . tpp left
            } {
                = . tpp right # u32 cand
                = right node
                = cr ml0
                = cand # i . tpp right
            }
        }
        ? >= left 0 {
            = . tpp left # u32 0
            = . tpp right # u32 0
        } {}
    } {}
    // A match past `suff` ends deliberation: relax its endpoint alone
    // and jump the cursor past it.
    ? >= bestlen suff {
        ( __zs_opt_take o k + cbase bestofp bestoff bestlen )
        = . o skipu + k bestlen
    } {}
}

@ __zs_opt_parse inout ZsOpt o → v {
    : *u p . o p
    : i bstart . o bstart
    : i n . o blen
    : i bend + bstart n
    : *i32 costp . o cost
    : *i32 blnp . o bln
    : *i32 blitp . o blit
    : *i32 br0p . o br0
    : *i32 br1p . o br1
    : *i32 br2p . o br2
    : *i litpp . o litp
    : *i llpp . o llp
    : *i mlpp . o mlp
    : *i32 mlenp . o mlen
    : *i llbp3 . o llbp
    : *i h3pp . o h3p
    = . costp 0 # i32 0
    = . blnp 0 # i32 0
    = . blitp 0 # i32 0
    = . br0p 0 # i32 . o rep0
    = . br1p 0 # i32 . o rep1
    = . br2p 0 # i32 . o rep2
    : ~ i k 1
    ~ <= k n { = . costp k ZS_OPT_FAR = k + k 1 }
    = k 3
    ~ < k ZS_OPT_SUFF { = . mlenp k # i32 # i . mlpp ( __zs_ml_code_p . o mlbp k ) = k + k 1 }
    : *i32 catp . o cat
    ( vec_clear [i32] . o cand )
    = . o skipu 0
    = k 0
    ~ < k n {
        = . catp k # i32 ( vec_len [i32] . o cand )
        ? >= k . o skipu {
            : i absk + bstart k
            : i ck # i . costp k
            ( __zs_opt_arrive o k )
            // The literal edge. Its price carries the MARGINAL growth
            // of the literals-length code: a run that will cost a
            // bigger LL code when the next match lands must look more
            // expensive while it is being laid down, or the parse
            // prefers literals it cannot actually afford. (This is a
            // potential transform — the total over any path is
            // unchanged, the attribution moves; the match edge pays
            // llp[0] as its share below.)
            : i run0 # i . blitp k
            : i dll - # i . llpp ( __zs_ll_code_p llbp3 + run0 1 )
            # i . llpp ( __zs_ll_code_p llbp3 run0 )
            : i lc + + ck # i . litpp # i . p absk dll
            ? < lc # i . costp + k 1 {
                = . costp + k 1 # i32 lc
                = . blnp + k 1 # i32 0
            } {}
            ? <= + k 3 n { ( __zs_opt_matches o k ) } {}
            ? <= + absk 3 bend {
                : i v3 | | # i . p absk << # i . p + absk 1 8 << # i . p + absk 2 16
                : i h3w * 2 & >> * v3 2654435761 16 ZS_H3_MASK
                = . h3pp + h3w 1 # i . h3pp h3w
                = . h3pp h3w + absk 1
            } {}
        } {}
        = k + k 1
    }
    = . catp n # i32 ( vec_len [i32] . o cand )
}

// Whether three bytes at `a` and at `b` are the same (each has one more behind it).
inline @ __zs_same3 * u p i a i b → b {
    : u32 x ^^ ( nurl_v128_get32 ( nurl_v128_ldn # *u + # i p a 4 ) 0 ) ( nurl_v128_get32 ( nurl_v128_ldn # *u + # i p b 4 ) 0 )
    ^ == & # i x 16777215 0
}

// __zs_opt_parse again with other prices: over the candidates that it found, for the
// offsets that can be repeated depend on the path, and so on the prices. Level 19 does
// this 31 times a block, so nothing is asked twice here: the state of the arrival is at
// hand where the last position visited is the one before, the offsets' codes stand with
// the candidates, and every price is one word of a table.
@ __zs_opt_replay inout ZsOpt o → v {
    : *u p . o p
    : i bstart . o bstart
    : i n . o blen
    : i bend + bstart n
    : *i32 costp . o cost
    : *i32 blnp . o bln
    : *i32 bofp . o bof
    : *i32 blitp . o blit
    : *i32 br0p . o br0
    : *i32 br1p . o br1
    : *i32 br2p . o br2
    : *i32 litw . o litw
    : *i32 runw . o runw
    : *i32 mlenp . o mlen
    : *i32 catp . o cat
    : *i32 candp ( vec_data [i32] . o cand )
    : *i ofpp . o ofp
    : *i llpp . o llp
    : *i llbp3 . o llbp
    : ~ i k 1
    ~ <= k n { = . costp k ZS_OPT_FAR = k + k 1 }
    = k 3
    ~ < k ZS_OPT_SUFF { = . mlenp k # i32 # i . . o mlp ( __zs_ml_code_p . o mlbp k ) = k + k 1 }
    = k 0
    ~ < k 256 { = . litw k # i32 # i . . o litp k = k + k 1 }
    = k 0
    ~ < k ZS_OPT_RUNS { = . runw k # i32 - # i . llpp ( __zs_ll_code_p llbp3 + k 1 ) # i . llpp ( __zs_ll_code_p llbp3 k ) = k + k 1 }
    = . costp 0 # i32 0
    = . blnp 0 # i32 0
    // The arrival at `k`: the literals that run there, the offsets to be repeated.
    : ~ i lr 0
    : ~ i r0 . o rep0
    : ~ i r1 . o rep1
    : ~ i r2 . o rep2
    : i llp0 # i . llpp 0
    : i of1 # i . ofpp 0
    : i of23 # i . ofpp 1
    : ~ i skipu 0
    = k 0
    ~ < k n {
        : i ck # i . costp k
        ? > k 0 {
            : i ml # i . blnp k
            ? == ml 0 { = lr + lr 1 } {
                : i from - k ml
                : i off # i . bofp k
                : i a # i . br0p from
                : i b # i . br1p from
                = r2 ? || == off a == off b # i . br2p from b
                = r1 ? == off a b a
                = r0 off
                = lr 0
            }
        } {}
        = . blitp k # i32 lr
        = . br0p k # i32 r0
        = . br1p k # i32 r1
        = . br2p k # i32 r2
        : i absk + bstart k
        : i more ? < lr ZS_OPT_RUNS # i . runw lr - # i . llpp ( __zs_ll_code_p llbp3 + lr 1 ) # i . llpp ( __zs_ll_code_p llbp3 lr )
        : i32 lc # i32 + + ck # i . litw # i . p absk more
        ? < lc . costp + k 1 {
            = . costp + k 1 lc
            = . blnp + k 1 # i32 0
        } {}
        = skipu + k 1
        ? <= + k 3 n {
            : i cbase + ck llp0
            : ~ i bestlen 2
            : ~ i bestoff 0
            : ~ i bestofp 0
            : ~ i ri 0
            ~ < ri 3 {
                : i rv ? > lr 0 ? == ri 0 r0 ? == ri 1 r1 r2 ? == ri 0 r1 ? == ri 1 r2 - r0 1
                ? && && > rv 0 <= rv absk ? <= + k 4 n ( __zs_same3 p absk - absk rv ) >= ( __zs_matchlen p - absk rv absk bend ) 3 {
                    : i ml ( __zs_matchlen p - absk rv absk bend )
                    : i ofprice ? == ri 0 of1 of23
                    ? < ml ZS_OPT_SUFF { ( __zs_relax_at costp blnp bofp mlenp k + cbase ofprice rv 3 ml ) } {}
                    ? > ml bestlen {
                        = bestlen ml
                        = bestoff rv
                        = bestofp ofprice
                    } {}
                } {}
                = ri + ri 1
            }
            : ~ i ci # i . catp k
            : i cn # i . catp + k 1
            ~ < ci cn {
                : i lw # i . candp + ci 1
                : i ml0 & lw - << 1 ZS_OPT_MLBITS 1
                ? > ml0 bestlen {
                    : i off # i . candp ci
                    : i ofprice # i . ofpp >> lw ZS_OPT_MLBITS
                    ? >= ml0 ZS_OPT_SUFF { = ci cn } {
                        : i minl ? >= ml0 4 4 3
                        ( __zs_relax_at costp blnp bofp mlenp k + cbase ofprice off ? > + bestlen 1 minl + bestlen 1 minl ml0 )
                    }
                    = bestlen ml0
                    = bestoff off
                    = bestofp ofprice
                } {}
                = ci + ci 2
            }
            ? >= bestlen ZS_OPT_SUFF {
                ( __zs_opt_take o k + cbase bestofp bestoff bestlen )
                = skipu + k bestlen
            } {}
        } {}
        = k skipu
    }
}

inline @ __zs_relax_at * i32 costp * i32 blnp * i32 bofp * i32 mlenp i k i c0 i off i lmin i lmax → v {
    : i32 base # i32 c0
    : ~ i L lmin
    ~ <= L lmax {
        : i32 tot + base . mlenp L
        ? < tot . costp + k L {
            = . costp + k L tot
            = . blnp + k L # i32 L
            = . bofp + k L # i32 off
        } {}
        = L + L 1
    }
}

// Walk the DP result back into sequences, then forward into the
// (lits, sll, sml, soff) form the block writer takes. The forward walk
// replays the decoder's rep bookkeeping, so the offbase chosen here is
// exactly what the decoder will resolve back to the same distance.
@ __zs_opt_extract inout ZsOpt o ( Vec u ) srcv ( Vec u ) lits
( Vec i ) sll ( Vec i ) sml ( Vec i ) soff * i reps → v {
    : i n . o blen
    : i bstart . o bstart
    : *i32 blnp . o bln
    : *i32 bofp . o bof
    : *i32 blitp . o blit
    : ( Vec i ) tll ( vec_new [i] )
    : ( Vec i ) tml ( vec_new [i] )
    : ( Vec i ) tof ( vec_new [i] )
    : ~ i j n
    ~ > j 0 {
        : i L # i . blnp j
        ? == L 0 { = j - j 1 } {
            : i ll # i . blitp - j L
            ( vec_push [i] tll ll )
            ( vec_push [i] tml L )
            ( vec_push [i] tof # i . bofp j )
            = j - j + L ll
        }
    }
    : i ns ( vec_len [i] tll )
    : *i tllp ( vec_data [i] tll )
    : *i tmlp ( vec_data [i] tml )
    : *i tofp ( vec_data [i] tof )
    : ~ i r0 # i . reps 0
    : ~ i r1 # i . reps 1
    : ~ i r2 # i . reps 2
    : ~ i cur bstart
    : ~ i si - ns 1
    ~ >= si 0 {
        : i ll # i . tllp si
        : i L # i . tmlp si
        : i off # i . tofp si
        ( vec_extend_range [u] lits srcv cur ll )
        = cur + cur ll
        : ~ i ob + off 3
        ? > ll 0 {
            ? == off r0 { = ob 1 } {
                ? == off r1 { = ob 2 } {
                    ? == off r2 { = ob 3 } {}
                }
            }
        } {
            ? == off r1 { = ob 1 } {
                ? == off r2 { = ob 2 } {
                    ? == off - r0 1 { = ob 3 } {}
                }
            }
        }
        ( vec_push [i] sll ll )
        ( vec_push [i] sml L )
        ( vec_push [i] soff ob )
        // (An offset given in full is the last one now, whatever it is: the
        // same as the last, too, where no literal stands before the match.)
        : ~ i nr0 off
        : ~ i nr1 r0
        : ~ i nr2 r1
        ? > ob 3 {} {
            ? == off r0 { = nr1 r1 = nr2 r2 } {
                ? == off r1 { = nr2 r2 } {}
            }
        }
        = r0 nr0
        = r1 nr1
        = r2 nr2
        = cur + cur L
        = si - si 1
    }
    ( vec_extend_range [u] lits srcv cur - + bstart n cur )
    = . reps 0 r0
    = . reps 1 r1
    = . reps 2 r2
}

// Sequence-code prices as the FSE coder will really charge them: the
// counts are normalized onto the same table the writer will build, and
// the price of a symbol is its share of that table — quantization
// included. Entropy-of-counts flattered symbols whose share rounds
// down, and the parse bought sequences the coder then billed higher.
@ __zs_seq_prices_q * i cnt i nsym i maxlog i nseq * i price → v {
    : ( Vec i ) cnt2 ( __zs_zeros nsym )
    : ( Vec i ) norm ( __zs_zeros nsym )
    : *i c2 ( vec_data [i] cnt2 )
    : ~ i t 0
    ~ < t nsym { = . c2 t # i . cnt t = t + t 1 }
    : ~ i log - ( __zs_hbit ? > nseq 1 - nseq 1 1 ) 2
    : i minlog + ( __zs_hbit nsym ) 1
    ? < log minlog { = log minlog } {}
    ? < log 5 { = log 5 } {}
    ? > log maxlog { = log maxlog } {}
    // (One symbol alone would have the whole table: it is priced by its count.)
    : ~ i kinds 0
    : ~ i total 0
    = t 0
    ~ < t nsym { ? > # i . c2 t 0 { = kinds + kinds 1 = total + total # i . c2 t } {} = t + t 1 }
    ? < kinds 2 {
        ( __zs_prices_16 cnt nsym price )
        ^ v
    } {}
    : i _last ( _zse_normalize ( slice_from_vec [i] cnt2 ) total log ( slice_from_vec [i] norm ) )
    : *i np ( vec_data [i] norm )
    : i lt << log 4
    = t 0
    ~ < t nsym {
        : i share # i . np t
        = . price t ? > share 0 - lt ( __zs_log2_16 share ) + lt 16
        = t + t 1
    }
}

// Prices for pass 2: what pass 1 actually chose, counted and turned
// into bits. Extra-bit costs are folded into each code's price so the
// relax loop adds one number.
@ __zs_opt_reprice inout ZsOpt o ( Vec u ) lits ( Vec i ) sll ( Vec i ) sml
( Vec i ) soff ( Vec i ) scratch ( Vec i ) llx ( Vec i ) mlx → v {
    : *i cnt ( vec_data [i] scratch )
    : *i litpp . o litp
    : *i llpp . o llp
    : *i mlpp . o mlp
    : *i ofpp . o ofp
    : *i llbp2 . o llbp
    : *i mlbp2 . o mlbp
    : *i llxp ( vec_data [i] llx )
    : *i mlxp ( vec_data [i] mlx )
    : i ns ( vec_len [i] sll )
    // Literals are priced at the INTEGER bit lengths a Huffman tree
    // would actually assign, not at fractional entropy: the section is
    // Huffman-coded, so a byte costs a whole number of bits, and a
    // parse priced on the fraction buys literals the coder cannot
    // deliver that cheaply.
    ( __zs_fill0 cnt 256 )
    : i nlit ( vec_len [u] lits )
    : *u lp ( vec_data [u] lits )
    : ~ i q 0
    ~ < q nlit { : i b # i . lp q = . cnt b + # i . cnt b 1 = q + q 1 }
    : ( Vec u ) hlens ( vec_zeroed [u] 256 )
    ( _code_lengths ( slice_window [i] ( slice_from_vec [i] scratch ) 0 256 ) 11 ( slice_from_vec [u] hlens ) )
    ? > nlit 0 {
        = q 0
        ~ < q 256 {
            : i hl # i ( vec_at [u] hlens q )
            = . litpp q ? > hl 0 << hl 4 192
            = q + q 1
        }
    } {
        ( __zs_prices_16 cnt 256 litpp )
        = q 0
        ~ < q 256 {
            ? < # i . litpp q 16 { = . litpp q 16 } {}
            = q + q 1
        }
    }
    // Sequence codes.
    : *i sllp ( vec_data [i] sll )
    : *i smlp ( vec_data [i] sml )
    : *i sofp ( vec_data [i] soff )
    ( __zs_fill0 cnt 64 )
    = q 0
    ~ < q ns {
        : i c ( __zs_ll_code_p llbp2 # i . sllp q )
        = . cnt c + # i . cnt c 1
        = q + q 1
    }
    ( __zs_seq_prices_q cnt 36 9 ns llpp )
    = q 0
    ~ < q 36 {
        = . llpp q + # i . llpp q << # i . llxp q 4
        = q + q 1
    }
    ( __zs_fill0 cnt 64 )
    = q 0
    ~ < q ns {
        : i c ( __zs_ml_code_p mlbp2 # i . smlp q )
        = . cnt c + # i . cnt c 1
        = q + q 1
    }
    ( __zs_seq_prices_q cnt 53 9 ns mlpp )
    = q 0
    ~ < q 53 {
        = . mlpp q + # i . mlpp q << # i . mlxp q 4
        = q + q 1
    }
    ( __zs_fill0 cnt 64 )
    = q 0
    ~ < q ns {
        : i c ( __zs_hbit # i . sofp q )
        = . cnt c + # i . cnt c 1
        = q + q 1
    }
    ( __zs_seq_prices_q cnt 32 8 ns ofpp )
    = q 0
    ~ < q 32 {
        = . ofpp q + # i . ofpp q << q 4
        = q + q 1
    }
}

// Pass-1 prices: literals from the block's own byte counts (most of
// the win — 'e' is not priced like 'q'), sequence codes from the
// format's predefined distributions.
@ __zs_opt_price_static inout ZsOpt o i bstart i blen ( Vec i ) scratch
( Vec i ) llx ( Vec i ) mlx i variant → v {
    : *i cnt ( vec_data [i] scratch )
    : *u p . o p
    : *i litpp . o litp
    : *i llpp . o llp
    : *i mlpp . o mlp
    : *i ofpp . o ofp
    : *i llxp ( vec_data [i] llx )
    : *i mlxp ( vec_data [i] mlx )
    ( __zs_fill0 cnt 256 )
    : ~ i q 0
    ~ < q blen {
        : i b # i . p + bstart q
        = . cnt b + # i . cnt b 1
        = q + q 1
    }
    ( __zs_prices_16 cnt 256 litpp )
    = q 0
    ~ < q 256 {
        ? < # i . litpp q 16 { = . litpp q 16 } {}
        = q + q 1
    }
    : i lln ( __zs_ll_default scratch )
    = q 0
    ~ < q 36 { ? < # i . cnt q 1 { = . cnt q 1 } {} = q + q 1 }
    ( __zs_prices_16 cnt 36 llpp )
    = q 0
    ~ < q 36 {
        = . llpp q + # i . llpp q << # i . llxp q 4
        = q + q 1
    }
    : i mln ( __zs_ml_default scratch )
    = q 0
    ~ < q 53 { ? < # i . cnt q 1 { = . cnt q 1 } {} = q + q 1 }
    ( __zs_prices_16 cnt 53 mlpp )
    = q 0
    ~ < q 53 {
        = . mlpp q + # i . mlpp q << # i . mlxp q 4
        = q + q 1
    }
    // Offset codes are priced OPTIMISTICALLY in pass 1: the code cost
    // is set near its floor and only the unavoidable extra bits stay
    // real. Pessimism here is self-fulfilling — a match kind that pass
    // 1 never takes is absent from the statistics, so pass 2 prices it
    // high, so it is never taken; the marginal length-3 match at a
    // kilobyte's distance sits exactly on that edge, and the iteration
    // must be allowed to DISCOVER it before the numbers judge it.
    //
    // The prices settle where they are led to, and there is more than one such
    // place, so the hardest levels start twice, the second time with offsets at
    // twice their bits: then the near ones are taken wherever they will do, and
    // text of records often settles lower there. The cheaper of the two goes out.
    = q 0
    ~ < q 32 {
        = . ofpp q + << q ? == variant 1 5 4 32
        = q + q 1
    }
}

@ __zs_encode_opt inout ZsEnc e ( Vec u ) src i level → v {
    : i n ( vec_len [u] src )
    : *u p ( vec_data [u] src )
    : ~ i hlog 12
    ~ & < hlog 20 < << 1 hlog n { = hlog + hlog 1 }
    : ( Vec u32 ) htab ( vec_zeroed [u32] << 1 hlog )
    // (A tree reaches as far back as it has room.)
    : ~ i treebits 12
    ~ & < treebits ? >= level 19 23 21 < << 1 treebits n { = treebits + treebits 1 }
    : i treemask - << 1 treebits 1
    : ( Vec u32 ) tree ( vec_zeroed [u32] << 2 treebits )
    : ( Vec i ) h3tab ( __zs_zeros * 2 + ZS_H3_MASK 1 )
    : ( Vec i ) llx ( __zs_ll_extra )
    : ( Vec i ) mlx ( __zs_ml_extra )
    : ( Vec i ) llb ( __zs_ll_base llx )
    : ( Vec i ) mlb ( __zs_ml_base mlx )
    : i cap + ZS_BLOCK_MAX 1
    : ( Vec i32 ) vcost ( vec_zeroed [i32] cap )
    : ( Vec i32 ) vbln ( vec_zeroed [i32] cap )
    : ( Vec i32 ) vbof ( vec_zeroed [i32] cap )
    : ( Vec i32 ) vmlen ( vec_zeroed [i32] ZS_OPT_SUFF )
    : ( Vec i32 ) vblit ( vec_zeroed [i32] cap )
    : ( Vec i32 ) vbr0 ( vec_zeroed [i32] cap )
    : ( Vec i32 ) vbr1 ( vec_zeroed [i32] cap )
    : ( Vec i32 ) vbr2 ( vec_zeroed [i32] cap )
    : ( Vec i ) vlitp ( __zs_zeros 256 )
    : ( Vec i ) vllp ( __zs_zeros 36 )
    : ( Vec i ) vmlp ( __zs_zeros 53 )
    : ( Vec i ) vofp ( __zs_zeros 32 )
    : ( Vec i ) scratch ( __zs_zeros 256 )
    : ( Vec i ) reps3 ( __zs_zeros 3 )
    : ( Vec i32 ) vlitw ( vec_zeroed [i32] 256 )
    : ( Vec i32 ) vrunw ( vec_zeroed [i32] ZS_OPT_RUNS )
    : ( Vec i32 ) vcat ( vec_zeroed [i32] + cap 1 )
    : *i reps3p ( vec_data [i] reps3 )
    // The parse state points into the arrays above (which outlive it);
    // a local the parser advances in place (`inout`).
    : i attempts ? >= level 19 256 ? >= level 16 64 32
    : ~ ZsOpt o @ ZsOpt {
        p 0 0
        n ( vec_data [u32] htab ) ( vec_data [u32] tree ) ( vec_data [i] h3tab )
        hlog treemask attempts ZS_OPT_SUFF 0
        ( vec_data [i32] vcost ) ( vec_data [i32] vbln ) ( vec_data [i32] vbof ) ( vec_data [i32] vblit )
        ( vec_data [i32] vbr0 ) ( vec_data [i32] vbr1 ) ( vec_data [i32] vbr2 ) ( vec_data [i32] vmlen )
        ( vec_data [i] vlitp ) ( vec_data [i] vllp ) ( vec_data [i] vmlp ) ( vec_data [i] vofp )
        ( vec_data [i] llb ) ( vec_data [i] mlb )
        ( vec_data [i32] vlitw ) ( vec_data [i32] vrunw ) ( vec_data [i32] vcat ) ( vec_new [i32] ) 0
        0 0 0
    }
    : ( Vec u ) lits ( vec_with_cap [u] ZS_BLOCK_MAX )
    : ( Vec i ) sll ( vec_new [i] )
    : ( Vec i ) sml ( vec_new [i] )
    : ( Vec i ) soff ( vec_new [i] )
    : ~ ZsKept before ( _zse_kept )
    : ~ ZsKept won ( _zse_kept )
    : ~ i rep0 1
    : ~ i rep1 4
    : ~ i rep2 8
    : ~ i pos 0
    // Balanced blocks: 196 kB as 98+98 beats 128+68 — the tables of two
    // like-sized blocks fit their halves better than one full block's
    // tables fit a full block and a stub's fit a stub.
    : i nblk / + n - ZS_BLOCK_MAX 1 ZS_BLOCK_MAX
    : i tgt / + n - nblk 1 nblk
    ~ < pos n {
        : i blen ? > - n pos tgt tgt - n pos
        = . o bstart pos
        = . o blen blen
        = . o rep0 rep0
        = . o rep1 rep1
        = . o rep2 rep2
        : i nseeds ? >= level 19 2 1
        : i extra ? >= level 19 15 ? >= level 16 3 1
        : ( Vec u ) bestbody ( vec_new [u] )
        : ( Vec i ) bestreps ( __zs_zeros 3 )
        : *i bestrepsp ( vec_data [i] bestreps )
        : ~ i bestsz ZS_OPT_INF
        : b last == + pos blen n
        ( _zse_keep e before )
        : i start . e at
        : ~ i seed 0
        ~ < seed nseeds {
            // (The prices that the block before has come to are a better start than
            // any that know nothing of the input.)
            ? | == pos 0 > seed 0 { ( __zs_opt_price_static o pos blen scratch llx mlx seed ) } {}
            // The trees grow and the candidates are found in the very
            // first parse of the block; every later parse — later
            // rounds and the other start alike — replays them.
            ? == seed 0 { ( __zs_opt_parse o ) } { ( __zs_opt_replay o ) }
            ( vec_clear [u] lits )
            ( vec_clear [i] sll )
            ( vec_clear [i] sml )
            ( vec_clear [i] soff )
            = . reps3p 0 rep0
            = . reps3p 1 rep1
            = . reps3p 2 rep2
            ( __zs_opt_extract o src lits sll sml soff reps3p )
            : ~ i round 0
            // (The prices come to rest: after two rounds that took less than a
            // 4,096th off the best so far, of both starts, the ones that are left
            // take off next to nothing.)
            : ~ i idle 0
            ~ && <= round extra < idle 2 {
                ? > round 0 {
                    ( __zs_opt_reprice o lits sll sml soff scratch llx mlx )
                    ( __zs_opt_replay o )
                    ( vec_clear [u] lits )
                    ( vec_clear [i] sll )
                    ( vec_clear [i] sml )
                    ( vec_clear [i] soff )
                    = . reps3p 0 rep0
                    = . reps3p 1 rep1
                    = . reps3p 2 rep2
                    ( __zs_opt_extract o src lits sll sml soff reps3p )
                } {}
                // Every trial writes from the SAME pre-block state: a
                // repeat or treeless choice may only reference tables
                // that actually went out in a previous block, never
                // ones a losing trial of THIS block imagined sending.
                ( _zse_again e before )
                ( _zse_take e lits sll sml soff )
                : b less ( _zse_block e ( slice_from_vec [u] src ) pos + pos blen last )
                : i size - . e at start
                = idle ? < size - bestsz >> bestsz 12 0 + idle 1
                ? < size bestsz {
                    = bestsz size
                    ( vec_clear [u] bestbody )
                    ( vec_extend_range [u] bestbody . e out start size )
                    // (A block that goes out as it is leaves the offsets alone.)
                    = . bestrepsp 0 ? less # i . reps3p 0 rep0
                    = . bestrepsp 1 ? less # i . reps3p 1 rep1
                    = . bestrepsp 2 ? less # i . reps3p 2 rep2
                    ( _zse_keep e won )
                } {}
                = . e at start
                = round + round 1
            }
            = seed + seed 1
        }
        // The winner's post-block state is what the next block builds on.
        ( _zse_again e won )
        ( _zse_append e ( slice_from_vec [u] bestbody ) )
        = rep0 # i . bestrepsp 0
        = rep1 # i . bestrepsp 1
        = rep2 # i . bestrepsp 2
        = pos + pos blen
    }
}

@ zstd_encode_at ( Vec u ) src i level → ( Vec u ) {
    : ( Slice u ) all ( slice_from_vec [u] src )
    : i n ( slice_len [u] all )
    : ~ ZsEnc e ( _zse_new n level )
    ( _zse_header e n )
    ? | | < level 13 == n 0 >= n 4294967295 { ( _zse_run e all ? > level 12 12 level ) } { ( __zs_encode_opt e src level ) }
    ( _zse_put e & ( xxh64_slice all 0 ) 0xFFFFFFFF 4 )
    ^ ( _zse_bytes e )
}

@ zstd_encode ( Vec u ) src → ( Vec u ) {
    ^ ( zstd_encode_at src 3 )
}
