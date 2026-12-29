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

@ __zs_matchlen * u p i a i b i limit → i {
    : ~ i k 0
    ~ & < + b k limit == # i . p + a k # i . p + b k { = k + k 1 }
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
: i ZS_REACH 134217728  // the window of the largest frame: no match is from further back
: i ZS_OPT_INF 0x0FFFFFFFFFFFFFFF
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
    * i hp  // hash4 chain heads
    * i cp  // chain links
    * i h3p  // hash3 last-position table
    i hlog
    i chainmask
    i attempts
    i insert  // 1 = build the chain while parsing (pass 1 only)
    i suff
    i skipu  // skip-until, set by an immediate take
    * i cost  // DP: best arrival price, 1/16 bits
    * i bln  // DP: arriving match length; 0 = literal
    * i bof  // DP: arriving match offset (raw distance)
    * i bll  // DP: the match's literal-run length
    * i blit  // DP: literal run at this arrival
    * i br0  // DP: rep state at this arrival
    * i br1
    * i br2
    * i litp  // price tables (extras folded in)
    * i llp
    * i mlp
    * i ofp
    * i llbp  // code base tables
    * i mlbp
    * i cco  // candidate cache: offsets, 8 slots per position
    * i ccm  // candidate cache: match lengths
    * i ccn  // candidate cache: how many slots are filled
    i rep0  // rep state at block start
    i rep1
    i rep2
}

// Relax one candidate over a run of lengths. The ML code is stepped
// incrementally — its base table is sorted, so a length walk crosses
// each code boundary once instead of looking every length up.
@ __zs_opt_relax inout ZsOpt o i k i cbase i off i ofprice i lmin i lmax
i nr0 i nr1 i nr2 → v {
    ? > lmin lmax { ^ v } {}
    : *i costp . o cost
    : *i blnp . o bln
    : *i bofp . o bof
    : *i bllp . o bll
    : *i blitp . o blit
    : *i br0p . o br0
    : *i br1p . o br1
    : *i br2p . o br2
    : *i mlpp . o mlp
    : *i mlbp2 . o mlbp
    : i lr # i . blitp k
    : i c0 + cbase ofprice
    : ~ i mlc ( __zs_ml_code_p mlbp2 lmin )
    : ~ i nextb ? < mlc 52 # i . mlbp2 + mlc 1 ZS_OPT_INF
    : ~ i L lmin
    ~ <= L lmax {
        ~ >= L nextb {
            = mlc + mlc 1
            = nextb ? < mlc 52 # i . mlbp2 + mlc 1 ZS_OPT_INF
        }
        : i tot + c0 # i . mlpp mlc
        : i j + k L
        ? < tot # i . costp j {
            = . costp j tot
            = . blnp j L
            = . bofp j off
            = . bllp j lr
            = . blitp j 0
            = . br0p j nr0
            = . br1p j nr1
            = . br2p j nr2
        } {}
        = L + L 1
    }
}

// All match edges out of position k: the three rep offsets (length 3
// up — an ML code starts at 3, and a rep is the cheapest offset there
// is), one hash3 candidate (the length-3 matches the 4-byte hash can
// never see), and the hash4 chain. Chain candidates are kept only when
// strictly longer than everything cheaper: the chain yields offsets in
// increasing order, so for any target length the first candidate that
// covers it is the cheapest, and each candidate relaxes only the
// lengths the previous one could not reach.
@ __zs_opt_matches inout ZsOpt o i k → v {
    : *u p . o p
    : i bstart . o bstart
    : i n . o blen
    : i absk + bstart k
    : i bend + bstart n
    : *i costp . o cost
    : *i blitp . o blit
    : *i br0p . o br0
    : *i br1p . o br1
    : *i br2p . o br2
    : *i llpp . o llp
    : *i ofpp . o ofp
    : *i llbp2 . o llbp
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
                    : ~ i nr0 rv
                    : ~ i nr1 r0
                    : ~ i nr2 r1
                    ? == rv r0 { = nr1 r1 = nr2 r2 } {
                        ? == rv r1 { = nr2 r2 } {}
                    }
                    ? >= ml suff {
                        ? > ml bestlen {
                            = bestlen ml
                            = bestoff rv
                            = bestofp ofprice
                        } {}
                    } {
                        ( __zs_opt_relax o k cbase rv ofprice 3 ml nr0 nr1 nr2 )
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
    : *i ccop . o cco
    : *i ccmp . o ccm
    : *i ccnp . o ccn
    : i cslot << k 3
    ? == . o insert 1 {
        = . ccnp k 0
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
                            : ~ i nr0 off
                            : ~ i nr1 r0
                            : ~ i nr2 r1
                            ? == off r0 { = nr1 r1 = nr2 r2 } {
                                ? == off r1 { = nr2 r2 } {}
                            }
                            = . ccop + cslot # i . ccnp k off
                            = . ccmp + cslot # i . ccnp k ml
                            = . ccnp k + # i . ccnp k 1
                            ? >= ml suff {
                                = bestlen ml
                                = bestoff off
                                = bestofp ofprice
                            } {
                                : i lmin ? > + bestlen 1 3 + bestlen 1 3
                                ( __zs_opt_relax o k cbase off ofprice lmin ml nr0 nr1 nr2 )
                                = bestlen ml
                                = bestoff off
                                = bestofp ofprice
                            }
                        } {}
                    } {}
                } {}
            }
        } {}
        ? & < bestlen suff <= + k 4 n {
            : *i hpp . o hp
            : *i cp2 . o cp
            : i chainmask . o chainmask
            : i h4 ( __zs_hash4 p absk . o hlog )
            : ~ i cand # i . hpp h4
            : ~ i tries . o attempts
            : ~ i walked * . o attempts 8
            : ~ b stop F
            ~ & & > cand 0 > tries 0 & > walked 0 ! stop {
                : i cpos - cand 1
                : i off - absk cpos
                = walked - walked 1
                ? > off ZS_REACH { = stop T } { ? > off 0 {
                        = tries - tries 1
                        ? >= + absk bestlen bend { = stop T } {
                            // One byte decides whether this candidate can
                            // even beat the best so far; most cannot.
                            ? == # i . p + cpos bestlen # i . p + absk bestlen {
                                : i ml ( __zs_matchlen p cpos absk bend )
                                ? & >= ml 4 > ml bestlen {
                                    : i ofprice # i . ofpp ( __zs_hbit + off 3 )
                                    : ~ i nr0 off
                                    : ~ i nr1 r0
                                    : ~ i nr2 r1
                                    ? == off r0 { = nr1 r1 = nr2 r2 } {
                                        ? == off r1 { = nr2 r2 } {}
                                    }
                                    ? < # i . ccnp k 8 {
                                        = . ccop + cslot # i . ccnp k off
                                        = . ccmp + cslot # i . ccnp k ml
                                        = . ccnp k + # i . ccnp k 1
                                    } {}
                                    ? >= ml suff {
                                        = bestlen ml
                                        = bestoff off
                                        = bestofp ofprice
                                        = stop T
                                    } {
                                        : i lmin ? > + bestlen 1 4 + bestlen 1 4
                                        ( __zs_opt_relax o k cbase off ofprice lmin ml nr0 nr1 nr2 )
                                        = bestlen ml
                                        = bestoff off
                                        = bestofp ofprice
                                    }
                                } {}
                            } {}
                        }
                    } {} }
                = cand # i . cp2 & cpos chainmask
            }
        } {}
    } {
        // Pass 2: the chain now holds positions AHEAD of this one as
        // well as behind it, so walking it from the head would spend
        // the whole budget on the future. The candidates pass 1 found
        // are cached per position instead — reps are re-evaluated
        // (their offsets depend on the path, which repricing changes),
        // the ladder is replayed.
        : i cn # i . ccnp k
        : ~ i ci 0
        ~ < ci cn {
            : i off # i . ccop + cslot ci
            : i ml0 # i . ccmp + cslot ci
            : i ml ? > ml0 - n k - n k ml0
            : i minl ? >= ml0 4 4 3
            ? > ml bestlen {
                : i ofprice # i . ofpp ( __zs_hbit + off 3 )
                : ~ i nr0 off
                : ~ i nr1 r0
                : ~ i nr2 r1
                ? == off r0 { = nr1 r1 = nr2 r2 } {
                    ? == off r1 { = nr2 r2 } {}
                }
                ? >= ml suff {
                    = bestlen ml
                    = bestoff off
                    = bestofp ofprice
                    = ci cn
                } {
                    : i lmin ? > + bestlen 1 minl + bestlen 1 minl
                    ( __zs_opt_relax o k cbase off ofprice lmin ml nr0 nr1 nr2 )
                    = bestlen ml
                    = bestoff off
                    = bestofp ofprice
                }
            } {}
            = ci + ci 1
        }
    }
    // A match past `suff` ends deliberation: relax its endpoint alone
    // and jump the cursor past it.
    ? >= bestlen suff {
        : ~ i nr0 bestoff
        : ~ i nr1 r0
        : ~ i nr2 r1
        ? == bestoff r0 { = nr1 r1 = nr2 r2 } {
            ? == bestoff r1 { = nr2 r2 } {}
        }
        ( __zs_opt_relax o k cbase bestoff bestofp bestlen bestlen nr0 nr1 nr2 )
        = . o skipu + k bestlen
    } {}
}

@ __zs_opt_parse inout ZsOpt o → v {
    : *u p . o p
    : i bstart . o bstart
    : i n . o blen
    : i bend + bstart n
    : *i costp . o cost
    : *i blnp . o bln
    : *i blitp . o blit
    : *i br0p . o br0
    : *i br1p . o br1
    : *i br2p . o br2
    : *i litpp . o litp
    : *i llpp . o llp
    : *i llbp3 . o llbp
    : *i hpp . o hp
    : *i cp2 . o cp
    : *i h3pp . o h3p
    : i hlog . o hlog
    : i chainmask . o chainmask
    : i do_insert . o insert
    = . costp 0 0
    = . blnp 0 0
    = . blitp 0 0
    = . br0p 0 . o rep0
    = . br1p 0 . o rep1
    = . br2p 0 . o rep2
    : ~ i k 1
    ~ <= k n { = . costp k ZS_OPT_INF = k + k 1 }
    // (The candidates of the block before: a place that this first parse jumps
    // over would keep them, and a later one that comes by there would take them
    // for this block's.)
    ? == do_insert 1 {
        : *i ccnp . o ccn
        = k 0
        ~ < k n { = . ccnp k 0 = k + k 1 }
    } {}
    = . o skipu 0
    = k 0
    ~ < k n {
        ? >= k . o skipu {
            : i absk + bstart k
            : i ck # i . costp k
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
                = . costp + k 1 lc
                = . blnp + k 1 0
                = . blitp + k 1 + # i . blitp k 1
                = . br0p + k 1 # i . br0p k
                = . br1p + k 1 # i . br1p k
                = . br2p + k 1 # i . br2p k
            } {}
            ? <= + k 3 n { ( __zs_opt_matches o k ) } {}
            ? == do_insert 1 {
                ? <= + absk 4 bend {
                    : i h4 ( __zs_hash4 p absk hlog )
                    = . cp2 & absk chainmask # i . hpp h4
                    = . hpp h4 + absk 1
                } {}
                ? <= + absk 3 bend {
                    : i v3 | | # i . p absk << # i . p + absk 1 8 << # i . p + absk 2 16
                    : i h3w * 2 & >> * v3 2654435761 16 ZS_H3_MASK
                    = . h3pp + h3w 1 # i . h3pp h3w
                    = . h3pp h3w + absk 1
                } {}
            } {}
        } {}
        = k + k 1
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
    : *i blnp . o bln
    : *i bofp . o bof
    : *i bllp . o bll
    : ( Vec i ) tll ( vec_new [i] )
    : ( Vec i ) tml ( vec_new [i] )
    : ( Vec i ) tof ( vec_new [i] )
    : ~ i j n
    ~ > j 0 {
        : i L # i . blnp j
        ? == L 0 { = j - j 1 } {
            : i ll # i . bllp j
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
    // Two seed families, both fed to the same keep-the-cheapest
    // selector: predefined match-length prices settle into one
    // equilibrium, optimistic ones into another, and which wins is a
    // property of the data — dictionary text prefers the optimist,
    // word salad the predefined. Guessing is not required when both
    // fixed points can simply be visited.
    ? == variant 1 {
        = q 0
        ~ < q 53 {
            = . mlpp q + << # i . mlxp q 4 48
            = q + q 1
        }
    } {
        : i mln ( __zs_ml_default scratch )
        = q 0
        ~ < q 53 { ? < # i . cnt q 1 { = . cnt q 1 } {} = q + q 1 }
        ( __zs_prices_16 cnt 53 mlpp )
        = q 0
        ~ < q 53 {
            = . mlpp q + # i . mlpp q << # i . mlxp q 4
            = q + q 1
        }
    }
    // Offset codes are priced OPTIMISTICALLY in pass 1: the code cost
    // is set near its floor and only the unavoidable extra bits stay
    // real. Pessimism here is self-fulfilling — a match kind that pass
    // 1 never takes is absent from the statistics, so pass 2 prices it
    // high, so it is never taken; the marginal length-3 match at a
    // kilobyte's distance sits exactly on that edge, and the iteration
    // must be allowed to DISCOVER it before the numbers judge it.
    = q 0
    ~ < q 32 {
        = . ofpp q + << q 4 32
        = q + q 1
    }
}

@ __zs_encode_opt inout ZsEnc e ( Vec u ) src i level → v {
    : i n ( vec_len [u] src )
    : *u p ( vec_data [u] src )
    : ~ i hlog 12
    ~ & < hlog 20 < << 1 hlog n { = hlog + hlog 1 }
    : ( Vec i ) htab ( __zs_zeros << 1 hlog )
    : i chainbits ? > hlog 18 18 hlog
    : i chainmask - << 1 + chainbits 2 1
    : ( Vec i ) chain ( __zs_zeros + chainmask 1 )
    : ( Vec i ) h3tab ( __zs_zeros * 2 + ZS_H3_MASK 1 )
    : ( Vec i ) llx ( __zs_ll_extra )
    : ( Vec i ) mlx ( __zs_ml_extra )
    : ( Vec i ) llb ( __zs_ll_base llx )
    : ( Vec i ) mlb ( __zs_ml_base mlx )
    : i cap + ZS_BLOCK_MAX 1
    : ( Vec i ) vcost ( __zs_zeros cap )
    : ( Vec i ) vbln ( __zs_zeros cap )
    : ( Vec i ) vbof ( __zs_zeros cap )
    : ( Vec i ) vbll ( __zs_zeros cap )
    : ( Vec i ) vblit ( __zs_zeros cap )
    : ( Vec i ) vbr0 ( __zs_zeros cap )
    : ( Vec i ) vbr1 ( __zs_zeros cap )
    : ( Vec i ) vbr2 ( __zs_zeros cap )
    : ( Vec i ) vlitp ( __zs_zeros 256 )
    : ( Vec i ) vllp ( __zs_zeros 36 )
    : ( Vec i ) vmlp ( __zs_zeros 53 )
    : ( Vec i ) vofp ( __zs_zeros 32 )
    : ( Vec i ) scratch ( __zs_zeros 256 )
    : ( Vec i ) reps3 ( __zs_zeros 3 )
    : ( Vec i ) vcco ( __zs_zeros << cap 3 )
    : ( Vec i ) vccm ( __zs_zeros << cap 3 )
    : ( Vec i ) vccn ( __zs_zeros cap )
    : *i reps3p ( vec_data [i] reps3 )
    // The parse state points into the arrays above (which outlive it);
    // a local the parser advances in place (`inout`).
    : i attempts ? >= level 19 256 ? >= level 16 64 32
    : ~ ZsOpt o @ ZsOpt {
        p 0 0
        ( vec_data [i] htab ) ( vec_data [i] chain ) ( vec_data [i] h3tab )
        hlog chainmask attempts 0 ZS_OPT_SUFF 0
        ( vec_data [i] vcost ) ( vec_data [i] vbln ) ( vec_data [i] vbof )
        ( vec_data [i] vbll ) ( vec_data [i] vblit )
        ( vec_data [i] vbr0 ) ( vec_data [i] vbr1 ) ( vec_data [i] vbr2 )
        ( vec_data [i] vlitp ) ( vec_data [i] vllp ) ( vec_data [i] vmlp ) ( vec_data [i] vofp )
        ( vec_data [i] llb ) ( vec_data [i] mlb )
        ( vec_data [i] vcco ) ( vec_data [i] vccm ) ( vec_data [i] vccn )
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
            ( __zs_opt_price_static o pos blen scratch llx mlx seed )
            // The chain and the candidate cache are built by the very
            // first parse of the block; every later parse — later
            // rounds and the other seed alike — replays the cache.
            = . o insert ? == seed 0 1 0
            ( __zs_opt_parse o )
            = . o insert 0
            ( vec_clear [u] lits )
            ( vec_clear [i] sll )
            ( vec_clear [i] sml )
            ( vec_clear [i] soff )
            = . reps3p 0 rep0
            = . reps3p 1 rep1
            = . reps3p 2 rep2
            ( __zs_opt_extract o src lits sll sml soff reps3p )
            : ~ i round 0
            ~ <= round extra {
                ? > round 0 {
                    ( __zs_opt_reprice o lits sll sml soff scratch llx mlx )
                    ( __zs_opt_parse o )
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
    ? | < level 13 == n 0 { ( _zse_run e all level ) } { ( __zs_encode_opt e src level ) }
    ( _zse_put e & ( xxh64_slice all 0 ) 0xFFFFFFFF 4 )
    ^ ( _zse_bytes e )
}

@ zstd_encode ( Vec u ) src → ( Vec u ) {
    ^ ( zstd_encode_at src 3 )
}
