// stdlib/std/deflate_encode.nu — the DEFLATE encoder (RFC 1951) under
// std/deflate.nu, which has its public calls.
//
// A parser turns the input into tokens, a literal or a match each, and counts
// them; a block of tokens is then written with codes made from its counts, or
// with the fixed ones, or as it was, whichever is shortest.
//
// There are two parsers. `__defl_fast` (levels 1 and 2) takes the last match
// a hash table knows of. `__defl_planned` (from level 3) goes over 4 KiB from
// the back and works out for each byte the cheapest way to the end: a literal,
// or the longest match that begins there, at the prices the symbols have had
// so far. A match found at one byte is one byte longer at the byte before if
// that one agrees too, so that hardly any is measured twice. From level 7 on
// it looks at more than one match for a byte.
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

// ── Tokens ───────────────────────────────────────────────────────────
//
//   bits 0-8    a literal, or 256 and a match's length less 3
//   bits 9-23   its distance less 1
//   bits 24-28  its distance's symbol and 1
//
// or two literals, the second in bits 23-30 and with bit 31 set.

: i DEFL_TOKENS 32768  // a block's, at the most
: i DEFL_LAST 48  // so many bytes at the input's end the fast parser leaves

// The symbol of a distance less 1.
inline @ __defl_dist_sym i x → i {
    : i top - 63 ( nurl_clz # u64 | x 2 )
    ^ - + << top 1 & >> x - top 1 1 ? < x 2 2 0
}

inline @ __defl_match i length i dist → i {
    : i x - dist 1
    ^ | | + 253 length << x 9 << + ( __defl_dist_sym x ) 1 24
}

// The symbol of a length less 3, less 257, and how many extra bits it has.
@ __defl_len_sym i l → i {
    ? == l 255 { ^ 28 } {}
    : i extra ( __defl_len_extra l )
    ^ + << extra 2 >> l extra
}

@ __defl_len_extra i l → i {
    ? | < l 8 == l 255 { ^ 0 } {}
    ^ - 61 ( nurl_clz # u64 l )
}

: Defl {
    ( Vec u ) out  // what is written, and room ahead
    i at  // …where the next byte goes
    u64 bits  // not written yet, the first one lowest
    i cnt  // …fewer than 8 of them
    ( Vec u32 ) tokens
    i n
    ( Vec i ) seen  // the tokens' counts: by bits 0-8, then by bits 24-28
}

// (`n`: how long the input is.) A block that is full when the fast parser comes
// to the input's last DEFL_LAST bytes takes those too.
@ _defl_new i n → Defl {
    : i tokens ? < n DEFL_TOKENS n DEFL_TOKENS
    ^ @ Defl { ( vec_zeroed [u] + / n 3 64 ) 0 0 0 ( vec_zeroed [u32] + + tokens DEFL_LAST 8 ) 0 ( vec_zeroed [i] 544 ) }
}

// ── Codes ────────────────────────────────────────────────────────────

// The code after `code`, of `len` bits, both with their first bit lowest.
@ __defl_next_code i code i len → i {
    : i open ^^ code - << 1 len 1
    : i bit << 1 & - 63 ( nurl_clz # u64 open ) 63
    ^ | & code - bit 1 bit
}

// The lengths, `limit` at the most, of the best code for symbols that come
// `freq` times each, into `lens`: 0 for one that does not come. At least two
// symbols get a code.
@ __defl_lengths ( Slice i ) freq i limit ( Slice u ) lens → v {
    : i n ( slice_len [i] freq )
    : ( Vec i ) work ( vec_zeroed [i] 2400 )
    : ( Slice i ) all ( slice_from_vec [i] work )
    : ( Slice i ) keys ( slice_window [i] all 0 288 )
    : ( Slice i ) other ( slice_window [i] all 288 288 )
    : ( Slice i ) weight ( slice_window [i] all 576 576 )
    : ( Slice i ) up ( slice_window [i] all 1152 576 )
    : ( Slice i ) count ( slice_window [i] all 1728 256 )
    : ~ i m 0
    : ~ i most 0
    : ~ i k 0
    ~ < k n {
        : i f ( slice_at [i] freq k )
        ( slice_put [u] lens k # u 0 )
        ? > f 0 {
            ( slice_put [i] keys m | << f 9 k )
            = m + m 1
            ? > f most { = most f } {}
        } {}
        = k + k 1
    }
    = k 0
    ~ < m 2 {
        ? == ( slice_at [i] freq k ) 0 {
            ( slice_put [i] keys m | 512 k )
            = m + m 1
            = most | most 1
        } {}
        = k + k 1
    }
    // By how often, then by symbol: eight bits of the count a pass.
    : ~ i shift 9
    ~ > >> most - shift 9 0 {
        = k 0
        ~ < k 256 { ( slice_put [i] count k 0 ) = k + k 1 }
        = k 0
        ~ < k m {
            : i b & >> ( slice_at [i] keys k ) shift 255
            ( slice_put [i] count b + ( slice_at [i] count b ) 1 )
            = k + k 1
        }
        : ~ i sum 0
        = k 0
        ~ < k 256 {
            : i c ( slice_at [i] count k )
            ( slice_put [i] count k sum )
            = sum + sum c
            = k + k 1
        }
        = k 0
        ~ < k m {
            : i x ( slice_at [i] keys k )
            : i b & >> x shift 255
            : i to ( slice_at [i] count b )
            ( slice_put [i] other to x )
            ( slice_put [i] count b + to 1 )
            = k + k 1
        }
        ( slice_copy [i] keys other )
        = shift + shift 8
    }
    // The two lightest trees become one until one is left. The leaves lie in
    // order, and so do the trees made of them.
    = k 0
    ~ < k m { ( slice_put [i] weight k >> ( slice_at [i] keys k ) 9 ) = k + k 1 }
    : ~ i leaf 0
    : ~ i tree m
    : ~ i made m
    : i nodes - * 2 m 1
    ~ < made nodes {
        : ~ i sum 0
        : ~ i j 0
        ~ < j 2 {
            : b by_leaf & < leaf m | >= tree made <= ( slice_at [i] weight leaf ) ( slice_at [i] weight tree )
            : i pick ? by_leaf leaf tree
            = sum + sum ( slice_at [i] weight pick )
            ( slice_put [i] up pick made )
            ? by_leaf { = leaf + leaf 1 } { = tree + tree 1 }
            = j + j 1
        }
        ( slice_put [i] weight made sum )
        = made + made 1
    }
    // How deep each lies: its parent is made after it.
    : ( Slice i ) deep weight
    ( slice_put [i] deep - nodes 1 0 )
    = k 0
    ~ < k 32 { ( slice_put [i] count k 0 ) = k + k 1 }
    = k - nodes 2
    : i full << 1 limit
    : ~ i used 0
    ~ >= k 0 {
        : i d + ( slice_at [i] deep ( slice_at [i] up k ) ) 1
        ( slice_put [i] deep k d )
        ? < k m {
            : i l ? > d limit limit d
            ( slice_put [i] count l + ( slice_at [i] count l ) 1 )
            = used + used << 1 - limit l
        } {}
        = k - k 1
    }
    // Leaves that were cut to the limit take more than there is: others go one
    // deeper, the deepest first, until all fit, and what is then left over
    // lets some of the deepest go up again.
    ~ > used full {
        : ~ i l - limit 1
        ~ == ( slice_at [i] count l ) 0 { = l - l 1 }
        ( slice_put [i] count l - ( slice_at [i] count l ) 1 )
        ( slice_put [i] count + l 1 + ( slice_at [i] count + l 1 ) 1 )
        = used - used << 1 - - limit l 1
    }
    : ~ i l limit
    ~ & < used full > l 1 {
        ? & > ( slice_at [i] count l ) 0 <= + used << 1 - limit l full {
            ( slice_put [i] count l - ( slice_at [i] count l ) 1 )
            ( slice_put [i] count - l 1 + ( slice_at [i] count - l 1 ) 1 )
            = used + used << 1 - limit l
        } { = l - l 1 }
    }
    // The rarest gets the longest.
    = k 0
    = l limit
    ~ < k m {
        ~ == ( slice_at [i] count l ) 0 { = l - l 1 }
        ( slice_put [i] count l - ( slice_at [i] count l ) 1 )
        ( slice_put [u] lens & ( slice_at [i] keys k ) 511 # u l )
        = k + k 1
    }
}

// The codes of a code whose lengths are `lens`, first bit lowest, into `codes`.
@ __defl_codes ( Slice u ) lens ( Slice i ) codes → v {
    : i n ( slice_len [u] lens )
    : ( Vec i ) rows ( vec_zeroed [i] 32 )
    : ( Slice i ) count ( slice_window [i] ( slice_from_vec [i] rows ) 0 16 )
    : ( Slice i ) next ( slice_window [i] ( slice_from_vec [i] rows ) 16 16 )
    : ~ i k 0
    ~ < k n {
        : i l & # i ( slice_at [u] lens k ) 15
        ( slice_put [i] count l + ( slice_at [i] count l ) 1 )
        = k + k 1
    }
    : ~ i code 0
    = k 1
    ~ < k 16 {
        ( slice_put [i] next k ( __defl_reversed code k ) )
        = code << + code ( slice_at [i] count k ) 1
        = k + k 1
    }
    = k 0
    ~ < k n {
        : i l & # i ( slice_at [u] lens k ) 15
        ? > l 0 {
            : i c ( slice_at [i] next l )
            ( slice_put [i] codes k c )
            ( slice_put [i] next l ( __defl_next_code c l ) )
        } {}
        = k + k 1
    }
}

@ __defl_reversed i code i len → i {
    : ~ i r 0
    : ~ i k 0
    ~ < k len { = r | << r 1 & >> code k 1 = k + k 1 }
    ^ r
}

// ── Writing ──────────────────────────────────────────────────────────

// Room for `n` more bytes and a word.
@ __defl_room inout Defl d i n → v {
    : i need + + . d at n 16
    : i size ( vec_len [u] . d out )
    ? > need size { ( vec_resize_zeroed [u] . d out ? > need * 2 size need * 2 size ) } {}
}

// `n` bits, 48 at the most, into room there is.
@ __defl_put inout Defl d i x i n → v {
    = . d bits | . d bits << # u64 x . d cnt
    : i all + . d cnt n
    ( slice_put_u64_le ( slice_from_vec [u] . d out ) . d at # i . d bits )
    = . d at + . d at >> all 3
    = . d bits >> . d bits & all 56
    = . d cnt & all 7
}

// What is written, on to a whole byte.
@ _defl_bytes sink Defl whole → ( Vec u ) {
    : ~ Defl d whole
    ( __defl_room d 8 )
    ? > . d cnt 0 { ( __defl_put d 0 - 8 . d cnt ) } {}
    : ( Vec u ) out . d out
    ( vec_truncate [u] out . d at )
    ^ out
}

// An empty stored block: whatever was written before it can be read once this
// is there.
@ _defl_sync inout Defl d → v {
    ( __defl_room d 16 )
    ( __defl_put d 0 3 )
    ? > . d cnt 0 { ( __defl_put d 0 - 8 . d cnt ) } {}
    ( __defl_put d 4294901760 32 )
}

// The tokens, by their spelling.
simd @ __defl_tokens inout Defl d ( Slice u32 ) spells ( Slice u32 ) dspells → v {
    : ( Slice u32 ) spell ( slice_window [u32] spells 0 512 )
    : ( Slice u32 ) dspell ( slice_window [u32] dspells 0 512 )
    : ~ i from 0
    ~ < from . d n {
        : i left - . d n from
        : i count ? < left 4096 left 4096
        // (six bytes a token at the most)
        ( __defl_room d 24584 )
        : ( Slice u ) w ( slice_window [u] ( slice_from_vec [u] . d out ) . d at 24592 )
        : ( Slice u32 ) t ( slice_window [u32] ( slice_from_vec [u32] . d tokens ) from count )
        : ~ i at 0
        : ~ u64 bits . d bits
        : ~ i cnt . d cnt
        : ~ i k 0
        ~ < k count {
            : i x # i ( slice_at [u32] t k )
            : i a # i ( slice_at [u32] spell & x 511 )
            : i e # i ( slice_at [u32] dspell & >> x 23 511 )
            : i an & >> a 24 31
            : i en & >> e 16 31
            : i more & & >> x 9 32767 - << 1 & >> e 24 15 1
            : i whole | & a 16777215 << | & e 65535 << more en an
            = bits | bits << # u64 whole & cnt 63
            : i all + + + cnt an en & >> e 24 15
            ( slice_put_u64_le w at # i bits )
            = at + at >> all 3
            = bits >> bits & all 56
            = cnt & all 7
            = k + k 1
        }
        = . d at + . d at at
        = . d bits bits
        = . d cnt cnt
        = from + from count
    }
}

// What a block with codes needs: their lengths and themselves, and how a token
// is spelled with them.
: DeflCode {
    ( Vec u ) lens  // 288 and 32
    ( Vec i ) codes
    ( Vec u32 ) spell  // by a token's bits 0-8, then by its bits 23-31
}

@ __defl_code_new → DeflCode { ^ @ DeflCode { ( vec_zeroed [u] 320 ) ( vec_zeroed [i] 320 ) ( vec_zeroed [u32] 1024 ) } }

@ __defl_spell inout DeflCode c → v {
    ( __defl_codes ( slice_window [u] ( slice_from_vec [u] . c lens ) 0 288 ) ( slice_window [i] ( slice_from_vec [i] . c codes ) 0 288 ) )
    ( __defl_codes ( slice_window [u] ( slice_from_vec [u] . c lens ) 288 32 ) ( slice_window [i] ( slice_from_vec [i] . c codes ) 288 32 ) )
    : ( Slice u ) lens ( slice_from_vec [u] . c lens )
    : ( Slice i ) codes ( slice_from_vec [i] . c codes )
    : ( Slice u32 ) spell ( slice_from_vec [u32] . c spell )
    : ~ i k 0
    ~ < k 256 {
        ( slice_put [u32] spell k # u32 | << # i ( slice_at [u] lens k ) 24 ( slice_at [i] codes k ) )
        : i sym + 257 ( __defl_len_sym k )
        : i extra ( __defl_len_extra k )
        : i l # i ( slice_at [u] lens sym )
        ( slice_put [u32] spell + 256 k # u32 | | << + l extra 24 << & k - << 1 extra 1 l ( slice_at [i] codes sym ) )
        = k + k 1
    }
    = k 0
    ~ < k 256 {
        ( slice_put [u32] spell + 768 k # u32 | << # i ( slice_at [u] lens k ) 16 ( slice_at [i] codes k ) )
        = k + k 1
    }
    = k 0
    ~ < k 30 {
        : i extra ? < k 4 0 - >> k 1 1
        : u32 its # u32 | | << extra 24 << # i ( slice_at [u] lens + 288 k ) 16 ( slice_at [i] codes + 288 k )
        // (Bit 23 is the distance's own highest.)
        ( slice_put [u32] spell + 514 * 2 k its )
        ( slice_put [u32] spell + 515 * 2 k its )
        = k + k 1
    }
}

// How many bits the tokens take with `lens`, their extra bits left out.
@ __defl_cost ( Slice i ) freq ( Slice u ) lens → i {
    : ~ i bits 0
    : ~ i k 0
    ~ < k 320 {
        = bits + bits * ( slice_at [i] freq k ) # i ( slice_at [u] lens k )
        = k + k 1
    }
    ^ bits
}

@ __defl_order i k → i {
    ^ ? < k 12 & >> 156687220093241904 * 5 k 31 & >> 16154440812 * 5 - k 12 31
}

// The input from..to as it is.
@ __defl_stored inout Defl d ( Slice u ) src i from i to b last → v {
    : ~ i at from
    ~ T {
        : i left - to at
        : i n ? < left 65535 left 65535
        ( __defl_room d + n 16 )
        ( __defl_put d ? & last == n left 1 0 3 )
        ? > . d cnt 0 { ( __defl_put d 0 - 8 . d cnt ) } {}
        ( __defl_put d | n << ^^ n 65535 16 32 )
        ( slice_copy [u] ( slice_window [u] ( slice_from_vec [u] . d out ) . d at n ) ( slice_window [u] src at n ) )
        = . d at + . d at n
        = at + at n
        ? >= at to { ^ } {}
    }
}

// The tokens so far, which stand for src from..to, as a block, in the shortest
// of the three ways, and none is left.
@ __defl_block inout Defl d ( Slice u ) src i from i to b last → v {
    : ( Vec i ) freqs ( vec_zeroed [i] 320 )
    : ( Slice i ) freq ( slice_from_vec [i] freqs )
    : ( Slice i ) seen ( slice_from_vec [i] . d seen )
    : ~ i extra 0
    : ~ i k 0
    ~ < k 256 {
        ( slice_put [i] freq k ( slice_at [i] seen k ) )
        : i c ( slice_at [i] seen + 256 k )
        ? > c 0 {
            : i sym + 257 ( __defl_len_sym k )
            ( slice_put [i] freq sym + ( slice_at [i] freq sym ) c )
            = extra + extra * c ( __defl_len_extra k )
        } {}
        = k + k 1
    }
    ( slice_put [i] freq 256 1 )
    = k 0
    ~ < k 30 {
        : i c ( slice_at [i] seen + 513 k )
        ( slice_put [i] freq + 288 k c )
        ? > k 3 { = extra + extra * c - >> k 1 1 } {}
        = k + k 1
    }
    : ~ DeflCode own ( __defl_code_new )
    : ( Slice u ) lens ( slice_from_vec [u] . own lens )
    ( __defl_lengths ( slice_window [i] freq 0 286 ) 15 ( slice_window [u] lens 0 286 ) )
    ( __defl_lengths ( slice_window [i] freq 288 30 ) 15 ( slice_window [u] lens 288 30 ) )
    // The lengths, written with a code of their own: runs of one length, and
    // of none, are one symbol. In `runs` a symbol and, above bit 8, its extra
    // bits.
    : ~ i nlit 286
    ~ & > nlit 257 == ( slice_at [u] lens - nlit 1 ) # u 0 { = nlit - nlit 1 }
    : ~ i ndist 30
    ~ & > ndist 1 == ( slice_at [u] lens + 287 ndist ) # u 0 { = ndist - ndist 1 }
    : i total + nlit ndist
    : ( Vec i ) runs ( vec_new [i] )
    : ( Vec i ) rfreqs ( vec_zeroed [i] 19 )
    : ~ i rextra 0
    = k 0
    ~ < k total {
        : i l # i ( slice_at [u] lens ? < k nlit k + 288 - k nlit )
        : ~ i same 1
        ~ & < + k same total == # i ( slice_at [u] lens ? < + k same nlit + k same + 288 - + k same nlit ) l { = same + same 1 }
        : ~ i left same
        ? > l 0 {
            ( vec_push [i] runs l )
            = left - left 1
        } {}
        ~ > left 0 {
            ? < left 3 {
                ( vec_push [i] runs l )
                = left - left 1
            } {
                ? > l 0 {
                    // (Not so many that one or two are left over.)
                    : i n ? > left 6 6 left
                    ( vec_push [i] runs | 16 << - n 3 8 )
                    = rextra + rextra 2
                    = left - left n
                } {
                    ? < left 11 {
                        ( vec_push [i] runs | 17 << - left 3 8 )
                        = rextra + rextra 3
                        = left 0
                    } {
                        : i n ? > left 138 138 left
                        ( vec_push [i] runs | 18 << - n 11 8 )
                        = rextra + rextra 7
                        = left - left n
                    }
                }
            }
        }
        = k + k same
    }
    = k 0
    ~ < k ( vec_len [i] runs ) {
        : i sym & ( vec_at [i] runs k ) 255
        ( vec_put [i] rfreqs sym + ( vec_at [i] rfreqs sym ) 1 )
        = k + k 1
    }
    : ( Vec u ) rlens ( vec_zeroed [u] 19 )
    : ( Vec i ) rcodes ( vec_zeroed [i] 19 )
    ( __defl_lengths ( slice_from_vec [i] rfreqs ) 7 ( slice_from_vec [u] rlens ) )
    ( __defl_codes ( slice_from_vec [u] rlens ) ( slice_from_vec [i] rcodes ) )
    : ~ i nlens 19
    ~ & > nlens 4 == ( vec_at [u] rlens ( __defl_order - nlens 1 ) ) # u 0 { = nlens - nlens 1 }
    : ~ i with_own + + + 17 * 3 nlens rextra ( __defl_cost freq lens )
    = k 0
    ~ < k 19 {
        = with_own + with_own * ( vec_at [i] rfreqs k ) # i ( vec_at [u] rlens k )
        = k + k 1
    }
    : ~ DeflCode fixed ( __defl_code_new )
    ( __defl_fixed_lens ( slice_from_vec [u] . fixed lens ) )
    : i with_fixed + 3 ( __defl_cost freq ( slice_from_vec [u] . fixed lens ) )
    : i raw - to from
    : i as_it_is + 7 * 8 + raw * 5 + 1 / raw 65535
    : i best ? < with_own with_fixed with_own with_fixed
    ? <= as_it_is + best extra { ( __defl_stored d src from to last ) } {
        ( __defl_room d 512 )
        : i bfinal ? last 1 0
        ? <= with_fixed with_own {
            ( __defl_put d | bfinal 2 3 )
            ( __defl_spell fixed )
            ( __defl_body d fixed )
        } {
            ( __defl_put d | bfinal 4 3 )
            ( __defl_put d | | - nlit 257 << - ndist 1 5 << - nlens 4 10 14 )
            = k 0
            ~ < k nlens {
                ( __defl_put d # i ( vec_at [u] rlens ( __defl_order k ) ) 3 )
                = k + k 1
            }
            = k 0
            ~ < k ( vec_len [i] runs ) {
                : i x ( vec_at [i] runs k )
                : i sym & x 255
                ( __defl_put d ( vec_at [i] rcodes sym ) # i ( vec_at [u] rlens sym ) )
                ? >= sym 16 { ( __defl_put d >> x 8 ? == sym 16 2 ? == sym 17 3 7 ) } {}
                = k + k 1
            }
            ( __defl_spell own )
            ( __defl_body d own )
        }
    }
    = . d n 0
    = k 0
    ~ < k 544 { ( slice_put [i] seen k 0 ) = k + k 1 }
}

@ __defl_body inout Defl d inout DeflCode c → v {
    ( __defl_tokens d ( slice_window [u32] ( slice_from_vec [u32] . c spell ) 0 512 ) ( slice_window [u32] ( slice_from_vec [u32] . c spell ) 512 512 ) )
    ( __defl_room d 8 )
    ( __defl_put d ( vec_at [i] . c codes 256 ) # i ( vec_at [u] . c lens 256 ) )
}

@ __defl_fixed_lens ( Slice u ) lens → v {
    : ~ i k 0
    ~ < k 320 {
        ( slice_put [u] lens k # u ? < k 144 8 ? < k 256 9 ? < k 280 7 ? < k 288 8 5 )
        = k + k 1
    }
}

// ── Matches ──────────────────────────────────────────────────────────

// How far src[a..] and src[b..] agree, `most` bytes at the most, where the
// first `sure` are known to.
@ __defl_agree ( Slice u ) src i a i b i sure i most → i {
    : ~ i l sure
    ~ <= l - most 8 {
        : i x ^^ ( slice_u64_le src + a l ) ( slice_u64_le src + b l )
        ? != x 0 { ^ + l >> # i ( nurl_ctz # u64 x ) 3 } {}
        = l + l 8
    }
    ~ & < l most == ( slice_at [u] src + a l ) ( slice_at [u] src + b l ) { = l + l 1 }
    ^ ? < l most l most
}

// ── The first match ──────────────────────────────────────────────────

: i DEFL_HEADS 65536

// What four bytes, the lowest of `x`, leave in the table at `at`: where, from
// bit 32 on, and what. No two of them hash the same way in all of 32 bits. The
// highest say where; the rest are added to the place, so that what a later
// place takes off what it finds is how far back that is if the bytes are the
// same, and if not a number too large to be a distance.
inline @ __defl_mark i x i at → i {
    : i h & # i >> * << # u64 x 32 11400714819323198485 32 4294967295
    ^ | << >> h 16 32 & + << h 16 at 4294967295
}

// Leaves the mark `m`, and says how far back the one before it is.
inline @ __defl_leave ( Slice u32 ) heads i m → i {
    : i slot & >> m 32 - DEFL_HEADS 1
    : i was # i ( slice_at [u32] heads slot )
    ( slice_put [u32] heads slot # u32 m )
    ^ & - m was 4294967295
}

// How many bytes at a and b agree, of 16.
inline @ __defl_agree16 ( Slice u ) src i a i b → i {
    ^ # i ( nurl_ctz ^^ # u64 131071 ( nurl_v128_eqmask8 ( slice_v128 src a ) ( slice_v128 src b ) ) )
}

// Tokens for src from `from` on, until `to` or a block is full; where it came
// to. Two places are looked up at a time, and the next two before it is known
// whether they are wanted.
simd @ __defl_fast inout Defl d ( Slice u ) src ( Slice u32 ) all i from i to → i {
    : ( Slice u32 ) heads ( slice_window [u32] all 0 DEFL_HEADS )
    : ( Slice u32 ) t ( slice_from_vec [u32] . d tokens )
    : ( Slice i ) seen ( slice_window [i] ( slice_from_vec [i] . d seen ) 0 544 )
    : i size ( slice_len [u] src )
    ? < size 64 { ^ from } {}  // (never: known here, so that no read has to ask)
    : i last ? < to - size DEFL_LAST to - size DEFL_LAST
    : ~ i at from
    ? >= at last { ^ at } {}
    : ~ i n . d n
    : ~ i w ( slice_u64_le src at )
    : ~ i one ( __defl_leave heads ( __defl_mark w at ) )
    : ~ i two ( __defl_leave heads ( __defl_mark >> w 8 + at 1 ) )
    ~ & < at last < # u64 n # u64 DEFL_TOKENS {
        : i one3 ( __defl_leave heads ( __defl_mark >> w 16 + at 2 ) )
        : i one4 ( __defl_leave heads ( __defl_mark >> w 24 + at 3 ) )
        : b first < # u64 - one 1 # u64 32768
        : ~ i back ? first one two
        ? < # u64 - back 1 # u64 32768 {
            : ~ i skip ? first 0 1
            : ~ i here + at skip
            ? <= back here {
                : ~ i l ( __defl_agree16 src here - here back )
                ? >= l 4 {
                    ? >= l 16 { = l ( __defl_agree src here - here back 16 ? < - size here 258 - size here 258 ) } {}
                    // A longer one a byte later?
                    : i later ? first two one3
                    ? & & < l 16 < # u64 - later 1 # u64 32768 <= later here {
                        : i l2 ( __defl_agree16 src + here 1 - + here 1 later )
                        ? > l2 l {
                            = l l2
                            = back later
                            = here + here 1
                            = skip + skip 1
                            ? >= l 16 { = l ( __defl_agree src here - here back 16 ? < - size here 258 - size here 258 ) } {}
                        } {}
                    } {}
                    ? > skip 0 {
                        : i b0 & w 255
                        ( slice_put [i] seen b0 + ( slice_at [i] seen b0 ) 1 )
                        ? > skip 1 {
                            : i b1 & >> w 8 255
                            ( slice_put [i] seen b1 + ( slice_at [i] seen b1 ) 1 )
                            ( slice_put [u32] t n # u32 | b0 << | b1 256 23 )
                        } { ( slice_put [u32] t n # u32 b0 ) }
                        = n + n 1
                    } {}
                    : i token ( __defl_match l back )
                    ( slice_put [u32] t n # u32 token )
                    = n + n 1
                    ( slice_put [i] seen & token 511 + ( slice_at [i] seen & token 511 ) 1 )
                    : i ds + 512 & >> token 24 31
                    ( slice_put [i] seen ds + ( slice_at [i] seen ds ) 1 )
                    = at + here l
                    ? >= at last { break } {}
                    : i before ( slice_u64_le src - at 2 )
                    : i _a ( __defl_leave heads ( __defl_mark before - at 2 ) )
                    : i _b ( __defl_leave heads ( __defl_mark >> before 8 - at 1 ) )
                    = w ( slice_u64_le src at )
                    = one ( __defl_leave heads ( __defl_mark w at ) )
                    = two ( __defl_leave heads ( __defl_mark >> w 8 + at 1 ) )
                    continue
                } {}
            } {}
        } {}
        : i b0 & w 255
        : i b1 & >> w 8 255
        ( slice_put [u32] t n # u32 | b0 << | b1 256 23 )
        = n + n 1
        ( slice_put [i] seen b0 + ( slice_at [i] seen b0 ) 1 )
        ( slice_put [i] seen b1 + ( slice_at [i] seen b1 ) 1 )
        = one one3
        = two one4
        = at + at 2
        = w ( slice_u64_le src at )
    }
    = . d n n
    ^ at
}

// The bytes at the end that no word can be read at: literals.
@ __defl_tail inout Defl d ( Slice u ) src i from i to → i {
    : ( Slice u32 ) t ( slice_from_vec [u32] . d tokens )
    : ( Slice i ) seen ( slice_from_vec [i] . d seen )
    : ~ i at from
    ~ < at to {
        : i b # i ( slice_at [u] src at )
        ( slice_put [u32] t . d n # u32 b )
        = . d n + . d n 1
        ( slice_put [i] seen b + ( slice_at [i] seen b ) 1 )
        = at + at 1
    }
    ^ at
}

// ── The cheapest way ─────────────────────────────────────────────────
//
// The second parser takes a part of 4 KiB at a time. First, from the front,
// each place gets a link to the last one that began with the same bytes. Then,
// from the back, each gets the cheapest of three ways to the part's end: its
// byte; the longest match known there; the same match less a byte. A match is
// known from the link, or because it goes on into the place behind this one.
//
// The part and what a match can reach back to are looked at through a window
// of fixed size, where every place is 16 bits: the input itself, or a copy of
// it where the input has no 60 KiB before the part or ends behind it.

: i DEFL_PART 4096
: i DEFL_HERE 61440  // where in the window the part begins
: i DEFL_WINDOW 65808
: i DEFL_LINKS 65536
: i DEFL_NEVER 16777216
// The high half of a word, where costs stand; the token they buy is the low.
: i DEFL_HIGH -4294967296

: DeflPlan {
    ( Vec u16 ) heads  // for each hash where it was last: the low 16 bits
    ( Vec u16 ) before  // for each place, mod 32 KiB, where its bytes were before
    ( Vec u16 ) back  // for each of the part how far back its link goes
    // The same for links by four bytes, from level 7 on.
    ( Vec u16 ) heads4
    ( Vec u16 ) back4
    ( Vec i ) cost  // from each of the part to its end, high; 0 behind it
    ( Vec u32 ) step  // the token that is cheapest there, less its bits 24-28
    // What a byte costs, a length (from DEFL_FOR_LEN on) and a distance (from
    // DEFL_FOR_DIST on, by __defl_dist_class), in 256ths of a bit, high; low,
    // what a byte or a length puts into the token.
    ( Vec i ) price
    ( Vec i ) old  // the counts of the block before
    ( Vec u ) copy
}

: i DEFL_COSTS 4608
: i DEFL_TOO_FAR 40000
: i DEFL_NO_WAY 72057594037927936  // DEFL_NEVER, high
: i DEFL_FOR_LEN 257
: i DEFL_FOR_DIST 769
: i DEFL_PRICES 897

// (`n`: how long the input is; the tables have two to four places a byte, a
// power of two.)
@ __defl_plan_new i n i level → DeflPlan {
    : i links ? >= n / DEFL_LINKS 4 DEFL_LINKS << 512 - 64 ( nurl_clz # u64 >> n 7 )
    ^ @ DeflPlan { ( vec_zeroed [u16] links ) ( vec_zeroed [u16] ? < level 7 0 32768 ) ( vec_zeroed [u16] DEFL_PART ) ( vec_zeroed [u16] ? < level 7 0 links ) ( vec_zeroed [u16] ? < level 7 0 DEFL_PART ) ( vec_zeroed [i] DEFL_COSTS ) ( vec_zeroed [u32] DEFL_PART ) ( vec_zeroed [i] DEFL_PRICES ) ( vec_zeroed [i] 544 ) ( vec_zeroed [u] DEFL_WINDOW ) }
}

// A distance less 1 by its highest bit and the one below it, as symbols are,
// but that 0 and 1 go with 2 and 3: 0 to 127.
inline @ __defl_dist_class i x → i {
    : i y | x 2
    : i top ( nurl_clz # u64 y )
    ^ + << & top 63 1 & # i >> << # u64 y top 62 1
}

// log2 of `x`, 1 or more, in 256ths.
@ __defl_log i x → i {
    : i top - 63 ( nurl_clz # u64 x )
    : i part & ? > top 8 >> x - top 8 << x - 8 top 255
    ^ + + << top 8 part >> * part - 256 part 9
}

@ __defl_price i all i c → i {
    : i x - all ( __defl_log + c 1 )
    ^ ? < x 256 256 ? > x 3584 3584 x
}

// The prices, from the counts so far and half of those of the block before.
@ __defl_prices inout DeflPlan p ( Slice i ) seen → v {
    : ( Slice i ) old ( slice_from_vec [i] . p old )
    : ( Slice i ) price ( slice_from_vec [i] . p price )
    : ( Vec i ) freqs ( vec_zeroed [i] 320 )
    : ( Slice i ) freq ( slice_from_vec [i] freqs )
    : ~ i k 0
    : ~ i all 0
    : ~ i dall 0
    ~ < k 512 {
        : i c + * 2 ( slice_at [i] seen k ) ( slice_at [i] old k )
        : i sym ? < k 256 k + 257 ( __defl_len_sym - k 256 )
        ( slice_put [i] freq sym + ( slice_at [i] freq sym ) c )
        = all + all c
        = k + k 1
    }
    = k 0
    ~ < k 30 {
        : i c + * 2 ( slice_at [i] seen + 513 k ) ( slice_at [i] old + 513 k )
        ( slice_put [i] freq + 288 k c )
        = dall + dall c
        = k + k 1
    }
    : i lall ( __defl_log + all 286 )
    = k 0
    ~ < + 256 k DEFL_PRICES { ( slice_put [i] price + 256 k << DEFL_NEVER 32 ) = k + k 1 }
    = k 0
    ~ < k 256 {
        ( slice_put [i] price k | << ( __defl_price lall ( slice_at [i] freq k ) ) 32 k )
        : i l ( __defl_price lall ( slice_at [i] freq + 257 ( __defl_len_sym k ) ) )
        ( slice_put [i] price + + DEFL_FOR_LEN 3 k | << + l << ( __defl_len_extra k ) 8 32 + 256 k )
        = k + k 1
    }
    : i dlog ( __defl_log + dall 30 )
    = k 2
    ~ < k 30 {
        : i extra ? < k 4 0 - >> k 1 1
        : i x ? < k 4 k << + 2 & k 1 extra
        ( slice_put [i] price + DEFL_FOR_DIST ( __defl_dist_class x ) << + ( __defl_price dlog ( slice_at [i] freq + 288 k ) ) << extra 8 32 )
        = k + k 1
    }
}

// The part's links: for each place the last one before it with the same hash,
// of the bytes that `shift` leaves of eight.
simd @ __defl_links ( Slice u ) win i from i count i shift ( Slice u16 ) all ( Slice u16 ) links → v {
    : ( Slice u ) w ( slice_window [u] win 0 DEFL_WINDOW )
    : i mask - ( slice_len [u16] all ) 1
    : ( Slice u16 ) back ( slice_window [u16] links 0 DEFL_PART )
    : i n ? < count DEFL_PART count DEFL_PART
    : ~ i k 0
    ~ < k n {
        : i h & # i >> * << # u64 ( slice_u64_le w + DEFL_HERE k ) & shift 63 11400714819323198485 48 mask
        ( slice_put [u16] back k ( slice_at [u16] all h ) )
        ( slice_put [u16] all h # u16 + from k )
        = k + k 1
    }
}

// Where each was, for the chains.
@ __defl_chain ( Slice u16 ) links i from i count ( Slice u16 ) before → v {
    ( slice_copy [u16] ( slice_window [u16] before & from 32767 count ) ( slice_window [u16] links 0 count ) )
}

// …as how far back that is; where it is no distance or goes past the input's
// beginning, as one that costs too much.
simd @ __defl_backs i from i count ( Slice u16 ) links → v {
    : ( Slice u16 ) back ( slice_window [u16] links 0 DEFL_PART )
    : i n ? < count DEFL_PART count DEFL_PART
    : ~ i k 0
    ~ < k n {
        : i d & - + from k # i ( slice_at [u16] back k ) 65535
        ( slice_put [u16] back k # u16 ? < # u64 - d 1 # u64 ? < from 32768 + from k 32768 d DEFL_TOO_FAR )
        = k + k 1
    }
}

// How many bytes before src[a] and src[a - dist] agree, `most` at the most.
@ __defl_agree_back ( Slice u ) src i a i dist i most → i {
    : ~ i l 0
    ~ & <= + l 8 most >= - - - a dist l 8 0 {
        : i x ^^ ( slice_u64_le src - - a l 8 ) ( slice_u64_le src - - - a dist l 8 )
        ? != x 0 { ^ + l >> # i ( nurl_clz # u64 x ) 3 } {}
        = l + l 8
    }
    ~ & & < l most > - - a dist l 0 == ( slice_at [u] src - - a l 1 ) ( slice_at [u] src - - - a dist l 1 ) { = l + l 1 }
    ^ l
}

// The match of `len` bytes at the part's place `k` goes on for `more` bytes
// before it: each of these places takes it, as long as a match can be.
@ __defl_cover ( Slice i ) cost ( Slice u32 ) step ( Slice i ) price i k i len i more i fare → v {
    : ~ i j 0
    ~ <= j more {
        : i l ? < + len j 258 + len j 258
        : i all + + ( slice_at [i] cost + + - k j 1 l ) ( slice_at [i] price + DEFL_FOR_LEN l ) fare
        ( slice_put [i] cost - + k 1 j & all DEFL_HIGH )
        ( slice_put [u32] step - k j # u32 all )
        = j + j 1
    }
}

// The cheapest way from each place of the part, from the back. `room` is how
// far the input goes from the part's beginning on. A match that goes on for
// `cover` bytes before the place it was found at is taken for all of them.
simd @ __defl_ways inout DeflPlan p ( Slice u ) win i from i count i room i cover → v {
    : ( Slice u ) w ( slice_window [u] win 0 DEFL_WINDOW )
    : ( Slice u16 ) back ( slice_window [u16] ( slice_from_vec [u16] . p back ) 0 DEFL_PART )
    : ( Slice i ) cost ( slice_window [i] ( slice_from_vec [i] . p cost ) 0 DEFL_COSTS )
    : ( Slice u32 ) step ( slice_window [u32] ( slice_from_vec [u32] . p step ) 0 DEFL_PART )
    : ( Slice i ) price ( slice_window [i] ( slice_from_vec [i] . p price ) 0 DEFL_PRICES )
    : i n ? < count DEFL_PART count DEFL_PART
    : ~ i k 0
    // (cost[1 + k]: a match of no length has a place, below the first. No way
    // goes past the end of the input.)
    ~ < k 260 { ( slice_put [i] cost + n k ? > + n k + room 1 DEFL_NO_WAY 0 ) = k + k 1 }
    : ~ i rest 0
    // The match at hand: its length from bit 23 on (below are eighths of a
    // byte), from bit 3 to 19 how many bytes before it agree as well; and what
    // its distance costs, with the token.
    : ~ i held 0
    : ~ i fare 0
    : ~ i left n
    ~ > left 0 {
        = left - left 1
        : i k & left 4095
        : i here ( slice_u64_le w + k DEFL_HERE )
        : i d # i ( slice_at [u16] back k )
        : i there & - + k - DEFL_HERE 8 d 65535
        : i ahead # i ( nurl_ctz # u64 ^^ here ( slice_u64_le w + there 8 ) )
        : i behind # i ( nurl_clz # u64 ^^ ( slice_u64_le w + k - DEFL_HERE 8 ) ( slice_u64_le w there ) )
        : i found | << ahead 20 behind
        : i x - d 1
        : i own + << x 9 ( slice_at [i] price + DEFL_FOR_DIST ( __defl_dist_class x ) )
        = held ? != & held 1048568 0 + held 8388600 0
        = fare ? < held found own fare
        = held ? < held found found held
        // (Eight bytes that agree where no match can go: none.)
        ? & == >> held 20 64 >= fare DEFL_NO_WAY { = held 0 } {}
        ? == >> held 20 64 {
            // As long as could be seen at once: measured, both ways.
            : i dist + & >> fare 9 32767 1
            : i at + k DEFL_HERE
            : i most - room k
            : i len ( __defl_agree w at - at dist 8 ? < most 258 most 258 )
            : i source - + from k dist
            : i more ( __defl_agree_back w at dist ? < k source k source )
            // (Fewer than 3 are no match: the input's last bytes.)
            ? & >= more cover >= len 3 {
                ( __defl_cover cost step price k len more fare )
                = left - k more
                = rest ( slice_at [i] cost + left 1 )
                = held 0
                continue
            } {}
            = held | << len 23 << ? < more - 258 len more - 258 len 3
        } {}
        : i len & >> held 23 511
        : i one + + ( slice_at [i] cost + + k 1 len ) ( slice_at [i] price + DEFL_FOR_LEN len ) fare
        : i two + + ( slice_at [i] cost + k len ) ( slice_at [i] price + - DEFL_FOR_LEN 1 len ) fare
        : ~ i best + rest ( slice_at [i] price & here 255 )
        = best ? < one best one best
        = best ? < two best two best
        = rest & best DEFL_HIGH
        ( slice_put [i] cost + k 1 rest )
        ( slice_put [u32] step k # u32 best )
    }
}

// The longest match for the place `at` among `depth` places along its chain,
// 8 or more bytes and `len` of them for `dist`, as a token without 24-28.
@ __defl_longest ( Slice u ) win ( Slice u16 ) before i from i k i most i dist0 i len0 i depth → i {
    : ( Slice u ) w ( slice_window [u] win 0 DEFL_WINDOW )
    : ( Slice u16 ) links ( slice_window [u16] before 0 32768 )
    : i at + from k
    : i here + DEFL_HERE k
    : i first ( slice_u64_le w here )
    : ~ i len len0
    : ~ i dist dist0
    : ~ i d dist0
    : ~ i left depth
    : i far ? < at 32768 at 32768
    ~ & > left 0 < len most {
        : i next & - at # i ( slice_at [u16] links & - at d 32767 ) 65535
        ? | <= next d > next far { ^ | << - dist 1 9 len } {}
        = d next
        : i there - here d
        ? & == ( slice_u64_le w there ) first == ( slice_at [u] w + there len ) ( slice_at [u] w + here len ) {
            : i l ( __defl_agree w here there 8 most )
            ? > l len { = len l = dist d } {}
        } {}
        = left - left 1
    }
    ^ | << - dist 1 9 len
}

// __defl_ways with more to choose from: a second link for each place, by fewer
// bytes, and for a long match `depth` places more along its chain.
simd @ __defl_more_ways inout DeflPlan p ( Slice u ) win i from i count i room i cover i depth → v {
    : ( Slice u ) w ( slice_window [u] win 0 DEFL_WINDOW )
    : ( Slice u16 ) back ( slice_window [u16] ( slice_from_vec [u16] . p back ) 0 DEFL_PART )
    : ( Slice u16 ) back4 ( slice_window [u16] ( slice_from_vec [u16] . p back4 ) 0 DEFL_PART )
    : ( Slice i ) cost ( slice_window [i] ( slice_from_vec [i] . p cost ) 0 DEFL_COSTS )
    : ( Slice u32 ) step ( slice_window [u32] ( slice_from_vec [u32] . p step ) 0 DEFL_PART )
    : ( Slice i ) price ( slice_window [i] ( slice_from_vec [i] . p price ) 0 DEFL_PRICES )
    : i n ? < count DEFL_PART count DEFL_PART
    : ~ i k 0
    ~ < k 260 { ( slice_put [i] cost + n k ? > + n k + room 1 DEFL_NO_WAY 0 ) = k + k 1 }
    : ~ i rest 0
    : ~ i held 0
    : ~ i fare 0
    : ~ i left n
    ~ > left 0 {
        = left - left 1
        : i k & left 4095
        : i here ( slice_u64_le w + k DEFL_HERE )
        : i before ( slice_u64_le w + k - DEFL_HERE 8 )
        : i d # i ( slice_at [u16] back k )
        : i there & - + k - DEFL_HERE 8 d 65535
        : i ahead # i ( nurl_ctz # u64 ^^ here ( slice_u64_le w + there 8 ) )
        : i behind # i ( nurl_clz # u64 ^^ before ( slice_u64_le w there ) )
        : i found | << ahead 20 behind
        : i x - d 1
        : i own + << x 9 ( slice_at [i] price + DEFL_FOR_DIST ( __defl_dist_class x ) )
        = held ? != & held 1048568 0 + held 8388600 0
        = fare ? < held found own fare
        = held ? < held found found held
        // (Eight bytes that agree where no match can go: none.)
        ? & == >> held 20 64 >= fare DEFL_NO_WAY { = held 0 } {}
        ? == >> held 20 64 {
            : i at + k DEFL_HERE
            : i most ? < - room k 258 - room k 258
            : ~ i dist + & >> fare 9 32767 1
            : ~ i len ( __defl_agree w at - at dist 8 most )
            ? > depth 0 {
                : i got ( __defl_longest w ( slice_from_vec [u16] . p before ) from k most dist len depth )
                = len & got 511
                = dist + >> got 9 1
                = fare + << - dist 1 9 ( slice_at [i] price + DEFL_FOR_DIST ( __defl_dist_class & - dist 1 32767 ) )
            } {}
            : i source - + from k dist
            : i more ( __defl_agree_back w at dist ? < k source k source )
            ? & >= more cover >= len 3 {
                ( __defl_cover cost step price k len more fare )
                = left - k more
                = rest ( slice_at [i] cost + left 1 )
                = held 0
                continue
            } {}
            = held | << len 23 << ? < more - 258 len more - 258 len 3
        } {}
        : i len & >> held 23 511
        : i one + + ( slice_at [i] cost + + k 1 len ) ( slice_at [i] price + DEFL_FOR_LEN len ) fare
        : i two + + ( slice_at [i] cost + k len ) ( slice_at [i] price + - DEFL_FOR_LEN 1 len ) fare
        : i d4 # i ( slice_at [u16] back4 k )
        : i len4 >> # i ( nurl_ctz # u64 ^^ here ( slice_u64_le w & - + k DEFL_HERE d4 65535 ) ) 3
        : i x4 - d4 1
        : i own4 + << x4 9 ( slice_at [i] price + DEFL_FOR_DIST ( __defl_dist_class x4 ) )
        : i one4 + + ( slice_at [i] cost + + k 1 len4 ) ( slice_at [i] price + DEFL_FOR_LEN len4 ) own4
        : i two4 + + ( slice_at [i] cost + k len4 ) ( slice_at [i] price + - DEFL_FOR_LEN 1 len4 ) own4
        : ~ i best + rest ( slice_at [i] price & here 255 )
        = best ? < one best one best
        = best ? < two best two best
        = best ? < one4 best one4 best
        = best ? < two4 best two4 best
        = rest & best DEFL_HIGH
        ( slice_put [i] cost + k 1 rest )
        ( slice_put [u32] step k # u32 best )
    }
}

// The way from `at` on, as tokens; where it came to.
simd @ __defl_walk inout Defl d inout DeflPlan p ( Slice u ) src i from i count i at0 → i {
    : ( Slice u32 ) t ( slice_from_vec [u32] . d tokens )
    : ( Slice i ) seen ( slice_window [i] ( slice_from_vec [i] . d seen ) 0 544 )
    : ( Slice u32 ) step ( slice_window [u32] ( slice_from_vec [u32] . p step ) 0 DEFL_PART )
    : ~ i n . d n
    : ~ i k - at0 from
    ~ < k count {
        : ~ i x # i ( slice_at [u32] step k )
        // (A match that was followed backwards past the input's beginning: a
        // byte, and the match from the next place on.)
        ? >= >> x 9 + from k { = x # i ( slice_at [u] src + from k ) } {}
        : i low & x 511
        : i match - 0 >> low 8  // all ones, or 0 for a byte
        : i ds & match + ( __defl_dist_sym >> x 9 ) 1
        ( slice_put [u32] t n # u32 | x << ds 24 )
        = n + n 1
        ( slice_put [i] seen low + ( slice_at [i] seen low ) 1 )
        ( slice_put [i] seen + 512 & ds 31 + ( slice_at [i] seen + 512 & ds 31 ) 1 )
        = k + + k 1 & match - low 254
    }
    = . d n n
    ^ + from k
}

// src from `start` on as blocks, the last one marked so if `last`; what lies
// before `start` can be reached back to.
@ _defl_run inout Defl d ( Slice u ) src i start i asked b last → v {
    : i size ( slice_len [u] src )
    : i level ? > asked 9 9 asked
    ? <= level 0 { ( __defl_stored d src start size last ) ^ } {}
    // (Below a KiB the last bytes, which the fast parser leaves as they are,
    // are too many.)
    ? | > level 2 < - size start 1024 { ( __defl_planned d src start level last ) ^ } {}
    : ( Vec u32 ) heads ( vec_zeroed [u32] DEFL_HEADS )
    : ~ i k ? < start 32768 0 - start 32768
    ~ < k start {
        : i _w ( __defl_leave ( slice_from_vec [u32] heads ) ( __defl_mark ( slice_u64_le src k ) k ) )
        = k + k 1
    }
    : ~ i at start
    ~ T {
        : i from at
        = at ( __defl_fast d src ( slice_from_vec [u32] heads ) at size )
        : b end <= - size at DEFL_LAST
        ? end { = at ( __defl_tail d src at size ) } {}
        ( __defl_block d src from at & last end )
        ? end { ^ } {}
    }
}

@ __defl_planned inout Defl d ( Slice u ) src i start i level b last → v {
    : i size ( slice_len [u] src )
    : ~ DeflPlan p ( __defl_plan_new size level )
    : ~ i at start
    : ~ i from start
    // Parts begin at multiples of 4 KiB, with the ones a match can reach.
    : ~ i part ? < start 32768 0 & - start 32768 -4096
    // Before anything is counted: bytes as they come, lengths and distances
    // as in text.
    : ~ i k 0
    ~ & < k 4096 < + start k size {
        : i b # i ( slice_at [u] src + start k )
        ( vec_put [i] . p old b + ( vec_at [i] . p old b ) 1 )
        = k + k 1
    }
    = k 0
    ~ < k 256 {
        ( vec_put [i] . p old k / ( vec_at [i] . p old k ) 4 )
        ( vec_put [i] . p old + 256 k / 512 + * k k 4 )
        = k + k 1
    }
    = k 0
    ~ < k 30 { ( vec_put [i] . p old + 513 k 16 ) = k + k 1 }
    : ~ i turn 0
    ~ < part size {
        : i left - size part
        : i count ? < left DEFL_PART left DEFL_PART
        : b whole & >= part DEFL_HERE >= left - DEFL_WINDOW DEFL_HERE
        ? ! whole {
            : ( Slice u ) c ( slice_from_vec [u] . p copy )
            : i back ? < part 32776 part 32776
            : i ahead ? < left - DEFL_WINDOW DEFL_HERE left - DEFL_WINDOW DEFL_HERE
            ( slice_copy [u] ( slice_window [u] c - DEFL_HERE back + back ahead ) ( slice_window [u] src - part back + back ahead ) )
            : ~ i j + DEFL_HERE ahead
            ~ < j DEFL_WINDOW { ( slice_put [u] c j # u 0 ) = j + j 1 }
        } {}
        : ( Slice u ) win ? whole ( slice_window [u] src - part DEFL_HERE DEFL_WINDOW ) ( slice_from_vec [u] . p copy )
        ( __defl_links win part count ? < level 7 24 16 ( slice_from_vec [u16] . p heads ) ( slice_from_vec [u16] . p back ) )
        ? >= level 7 { ( __defl_chain ( slice_from_vec [u16] . p back ) part count ( slice_from_vec [u16] . p before ) ) } {}
        ( __defl_backs part count ( slice_from_vec [u16] . p back ) )
        ? >= level 7 {
            ( __defl_links win part count 32 ( slice_from_vec [u16] . p heads4 ) ( slice_from_vec [u16] . p back4 ) )
            ( __defl_backs part count ( slice_from_vec [u16] . p back4 ) )
        } {}
        ? & > + part count start < at + part count {
            // (Prices move slowly: every fourth part, but at the beginning.)
            ? | < turn 3 == & turn 3 0 { ( __defl_prices p ( slice_from_vec [i] . d seen ) ) } {}
            = turn + turn 1
            ? < level 7 { ( __defl_ways p win part count left ? < level 6 8 16 ) } { ( __defl_more_ways p win part count left ? == level 9 32 16 ? == level 9 16 ? == level 8 8 0 ) }
            = at ( __defl_walk d p src part count at )
        } {}
        = part + part count
        ? > . d n - DEFL_TOKENS DEFL_PART {
            ( slice_copy [i] ( slice_from_vec [i] . p old ) ( slice_from_vec [i] . d seen ) )
            ( __defl_block d src from at & last >= at size )
            = from at
        } {}
    }
    ? | > at from == size start { ( __defl_block d src from at last ) } {}
}
