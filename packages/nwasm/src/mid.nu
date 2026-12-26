// Copyright (c) 2026 The NURL Project Developers
// SPDX-License-Identifier: MIT OR Apache-2.0
//
// mid.nu — tier 8's middle end: small passes over a function's records,
// each with one job, before anything is allocated. Part of rjit.nu, which
// imports it.
//
// A pass rewrites records where they stand (tier 8 works on its own copy of
// them); a record nobody needs becomes a NOP, so branch targets stay what
// they were. All of them look at one basic block at a time and are linear in
// its records.
//
//   mid_wide     a 64×64→128 product is one multiply: the group of records
//                a call of `__multi3` became (interp.nu, __m3_emit) loses
//                the products with a high half that is zero, and takes both
//                halves of the low product from one MULW
//   mid_forward  a load of what a store in the block put there takes the
//                value from its register: the 128-bit results come back
//                through the guest's stack
//   mid_carry    x + (p <u q) is a compare and an add with carry
//   mid_swap     bytes put together in reverse order are a bswap
//
// NURL_NWASM_MID=<mask> leaves passes out (1, 2, 4, 16), for comparison.

$ `stdlib/core/vec.nu`
$ `rjit.nu`

// The records they make. MULW: A = low half, D = high half, of B × C.
@ mid_mulw → i { ^ 213 }

// FWD: A = B, the value a store put where this load looks. D ≠ 0: the store
// computed its address as (C + D) mod 2^32 and the load did not, so when the
// sum wraps the load is out of bounds, and traps.
@ mid_fwd → i { ^ 214 }

@ mid_nop → i { ^ 215 }

// ADC: A = B + (C <u D ? 1 : 0)
@ mid_adc → i { ^ 216 }

// SWAP: A = the bytes of B in reverse order, all eight or the low four,
// shifted down by D bits. C ≠ 0: the result is an i32.
@ mid_swap32 → i { ^ 217 }

@ mid_swap64 → i { ^ 218 }

@ mid_isnew i op → b { ^ & >= op 213 <= op 218 }

// slots a function gets for values mid_forward keeps, when it multiplies wide
@ mid_extra → i { ^ 64 }

@ mid_put inout Rj c i r i op i a i b i cc i d → v {
    : i w * r 6
    ( vec_put [i] . c code w op ) ( vec_put [i] . c code + w 1 a ) ( vec_put [i] . c code + w 2 b )
    ( vec_put [i] . c code + w 3 cc ) ( vec_put [i] . c code + w 4 d )
}

@ mid_drop inout Rj c i r → v { ( mid_put c r ( mid_nop ) 0 0 0 0 ) }

// What the scan of a block knows of a slot: the record that wrote it last
// here, -1 when none did. `at` is per slot, and only as new as the block:
// entries in front of `top` are another block's.
@ mid_def ( Vec i ) at i s i top → i { : i d ( vec_at [i] at s ) ^ ? >= d top d -1 }

@ mid_step inout Rj c ( Vec i ) at i r → v {
    : ~ i o ( vec_at [i] . c doff r )
    : i e ( vec_at [i] . c doff + r 1 )
    ~ < o e { ( vec_put [i] at ( vec_at [i] . c dslot o ) r ) = o + o 1 }
}

@ mid_slots inout Rj c → ( Vec i ) {
    : ( Vec i ) at ( vec_new [i] )
    : i ns ( rj_nid c )
    : ~ i k 0
    ~ < k ns { ( vec_push [i] at -1 ) = k + k 1 }
    ^ at
}

// slot s, or the one it is a copy of, when that still holds the value
@ mid_source inout Rj c ( Vec i ) at i s i top → i {
    ? ( rj_isconst c s ) { ^ s } {}
    : i d ( mid_def at s top )
    ? < d 0 { ^ s } {}
    ? != 47 ( rj_rw c d 0 ) { ^ s } {}
    : i t ( rj_rw c d 2 )
    ? ( rj_isconst c t ) { ^ t } {}
    ^ ? < ( mid_def at t top ) d t s
}

@ mid_iszero inout Rj c ( Vec i ) at i s i top → b {
    : i t ( mid_source c at s top )
    ? ( rj_isconst c t ) { ^ == 0 ( rj_kval c t ) } {}
    : i d ( mid_def at t top )
    ? < d 0 { ^ F } {}
    ^ & == 51 ( rj_rw c d 0 ) == 0 ( rj_rw c d 2 )
}

// ── the wide product ────────────────────────────────────────────
@ mid_is inout Rj c i r i op i a i b i cc → b {
    ^ & & & == op ( rj_rw c r 0 ) == a ( rj_rw c r 1 ) == b ( rj_rw c r 2 ) == cc ( rj_rw c r 3 )
}

// Is record q the MULHU64 of a group as __m3_emit writes it, whole in
// [top, end)? Its slots are A+1 … A+4: a_lo, a_hi, b_lo, b_hi.
@ mid_isgroup inout Rj c i q i top i end → b {
    ? | < - q 3 top >= + q 4 end { ^ F } {}
    : i a1 ( rj_rw c q 2 )
    : i a2 + a1 1
    : i a3 + a1 2
    : i a4 + a1 3
    ? ! ( mid_is c q 186 a4 a1 a3 ) { ^ F } {}
    ? ! & ( mid_is c - q 3 1 a2 a2 a3 ) ( mid_is c - q 2 1 a4 a1 a4 ) { ^ F } {}
    ? ! & ( mid_is c - q 1 0 a2 a2 a4 ) ( mid_is c + q 1 0 a2 a2 a4 ) { ^ F } {}
    ? ! ( mid_is c + q 2 1 a1 a1 a3 ) { ^ F } {}
    ^ & == 27 ( rj_rw c + q 3 0 ) == 27 ( rj_rw c + q 4 0 )
}

@ mid_wide inout Rj c → v {
    : ( Vec i ) at ( mid_slots c )
    : i nreal ( rj_get c ( rjs_nreal ) )
    : ~ i k 0
    ~ < k nreal {
        : i top ( vec_at [i] . c bfirst k )
        : i end ( vec_at [i] . c blast k )
        : ~ i r top
        ~ < r end {
            ? ( mid_isgroup c + r 3 top end ) {
                : i a1 ( rj_rw c + r 3 2 )
                : i a2 + a1 1
                : i a3 + a1 2
                : i a4 + a1 3
                : i x ( mid_source c at a1 top )
                : i y ( mid_source c at a3 top )
                : b za ( mid_iszero c at a2 top )
                : b zb ( mid_iszero c at a4 top )
                : ~ i w r
                // hi = a_lo·b_hi + a_hi·b_lo + the low product's high half
                ? za {} { ( mid_put c w 1 a2 a2 y 0 ) = w + w 1 }
                ? zb {} { ( mid_put c w 1 a4 x a4 0 ) = w + w 1 }
                ? & ! za ! zb { ( mid_put c w 0 a2 a2 a4 0 ) = w + w 1 } {}
                ? & za zb { ( mid_put c w ( mid_mulw ) a1 x y a2 ) = w + w 1 } {
                    // the term so far is in a2, or in a4 when a_hi is zero;
                    // the product's high half goes into the other one
                    : i t ? za a2 a4
                    ( mid_put c w ( mid_mulw ) a1 x y t ) = w + w 1
                    ( mid_put c w 0 a2 a2 a4 0 ) = w + w 1
                }
                ~ < w + r 6 { ( mid_drop c w ) = w + w 1 }
            } {}
            ( mid_step c at r )
            = r + r 1
        }
        = k + k 1
    }
}

// ── stores to loads ─────────────────────────────────────────────
// may the record write linear memory, other than a scalar store does?
@ mid_writes i op → b {
    ? >= op 512 { ^ | == op 523 & >= op 600 <= op 603 } {}  // v128.store, v128.storeN_lane
    ^ | | | ( rj_iscall op ) == op 163 == op 171 == op 197
}

// can the record trap other than for an address?
@ mid_traps i op → b { ^ | | | & >= op 96 <= op 99 & >= op 105 <= op 108 & >= op 135 <= op 142 == op 172 }

// the stores of eight bytes whose place is still known, and the loads found
// to read one of them
: Known {
    ( Vec i ) root  // the address is (root + add) mod 2^32 + an offset …
    ( Vec i ) rdef  // … with root as record rdef left it (-1: as the block found it)
    ( Vec i ) add
    ( Vec i ) sum  // add + the offset
    ( Vec i ) rec  // the store
    ( Vec i ) made  // the record that made its value, when that can as well make it in another slot; -1
    ( Vec i ) pl  // pairs: the load …
    ( Vec i ) ps  // … the store …
    ( Vec i ) pm  // … `made`, -1 to take the value where the store did …
    ( Vec i ) pr  // … the root's slot …
    ( Vec i ) pn  // … what the FWD's test needs (its D) …
    ( Vec i ) pe  // … and how many records came before that could be seen before a trap
}

@ mid_forget inout Known t → v {
    ( vec_clear [i] . t root ) ( vec_clear [i] . t rdef ) ( vec_clear [i] . t add )
    ( vec_clear [i] . t sum ) ( vec_clear [i] . t rec ) ( vec_clear [i] . t made )
}

@ mid_unpair inout Known t → v {
    ( vec_clear [i] . t pl ) ( vec_clear [i] . t ps ) ( vec_clear [i] . t pm )
    ( vec_clear [i] . t pr ) ( vec_clear [i] . t pn ) ( vec_clear [i] . t pe )
}

// A store of `wid` bytes at sum behind root: what it may overlap is no
// longer known. Two sums on one root are as far apart as the addresses, or
// one of the two is past the end of memory.
@ mid_overwrite inout Known t b known i root i rdef i sum i wid → v {
    : ~ i h - ( vec_len [i] . t rec ) 1
    ~ >= h 0 {
        : b same & & known == root ( vec_at [i] . t root h ) == rdef ( vec_at [i] . t rdef h )
        : i s1 ( vec_at [i] . t sum h )
        ? & same | >= sum + s1 8 <= + sum wid s1 {} {
            : i last - ( vec_len [i] . t rec ) 1  // the last one takes its place
            ( vec_put [i] . t root h ( vec_at [i] . t root last ) ) ( vec_put [i] . t rdef h ( vec_at [i] . t rdef last ) )
            ( vec_put [i] . t add h ( vec_at [i] . t add last ) ) ( vec_put [i] . t sum h ( vec_at [i] . t sum last ) )
            ( vec_put [i] . t rec h ( vec_at [i] . t rec last ) ) ( vec_put [i] . t made h ( vec_at [i] . t made last ) )
            : b _a ( vec_truncate [i] . t root last )
            : b _b ( vec_truncate [i] . t rdef last )
            : b _c ( vec_truncate [i] . t add last )
            : b _d ( vec_truncate [i] . t sum last )
            : b _e ( vec_truncate [i] . t rec last )
            : b _f ( vec_truncate [i] . t made last )
        }
        = h - h 1
    }
}

// The record that made slot v, when it is the end of a wide product: its
// slots die with the store, so the half may be made in any other.
@ mid_half inout Rj c ( Vec i ) at i v i top → i {
    ? ( rj_isconst c v ) { ^ -1 } {}
    : i d ( mid_def at v top )
    ? <= d top { ^ -1 } {}
    : i op ( rj_rw c d 0 )
    ? == op ( mid_mulw ) { ^ d } {}
    ^ ? & == op 0 == ( mid_mulw ) ( rj_rw c - d 1 0 ) d -1
}

@ mid_forward inout Rj c → v {
    : ( Vec i ) at ( mid_slots c )
    : i nreal ( rj_get c ( rjs_nreal ) )
    : ~ Known t @ Known {
        ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] )
        ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] )
    }
    : ( Vec i ) busy ( vec_new [i] )  // per extra slot: the last record that reads it
    : ~ i k 0
    ~ < k ( mid_extra ) { ( vec_push [i] busy -1 ) = k + k 1 }
    : ( Vec i ) lastl ( vec_new [i] )  // per record, a store with pairs: the last load of them
    = k 0
    ~ < k ( rj_get c ( rjs_n ) ) { ( vec_push [i] lastl -1 ) = k + k 1 }
    = k 0
    ~ < k nreal {
        : i top ( vec_at [i] . c bfirst k )
        : i end ( vec_at [i] . c blast k )
        ( mid_forget t ) ( mid_unpair t )
        : ~ i seen 0
        : ~ i r top
        ~ < r end {
            : i op ( rj_rw c r 0 )
            ? | ( mid_writes op ) ( mid_traps op ) { = seen + seen 1 } {}
            ? ( mid_writes op ) { ( mid_forget t ) } {}
            // (a load and its one use in a record of their own: + x, × x)
            : b with | == op 211 == op 212
            : i mk ? with 32 ( rj_memkind op )
            ? >= mk 0 {
                : b store == 1 & mk 1
                // the address: a root, what is added before the wrap and behind it
                : i as ( mid_source c at ( rj_rw c r ? store 1 2 ) top )
                : i ix ( rj_rw c r 4 )  // a load's index
                : b plain | store with
                : b known & ! ( rj_isconst c as ) ? plain T ( rj_isconst c ix )
                : ~ i root as
                : ~ i add ? & known ! plain ( rj_kval c ix ) 0
                ? & known == add 0 {
                    : i d ( mid_def at as top )
                    ? >= d 0 {
                        : i b0 ( rj_rw c d 2 )
                        : i k0 ( rj_rw c d 3 )
                        // i32.add of a constant to what has not changed since
                        ? & & == 9 ( rj_rw c d 0 ) ( rj_isconst c k0 ) ! ( rj_isconst c b0 ) {
                            ? < ( mid_def at b0 top ) d { = root b0 = add ( rj_kval c k0 ) } {}
                        } {}
                    } {}
                } {}
                : b ok & & known >= add 0 < add 1073741824
                : i rdef ? ok ( mid_def at root top ) -1
                : i sum + add ( rj_rw c r 3 )
                ? store {
                    = seen + seen 1
                    ( mid_overwrite t ok root rdef sum >> mk 2 )
                    ? & & ok == op 27 < ( vec_len [i] . t rec ) 64 {
                        ( vec_push [i] . t root root ) ( vec_push [i] . t rdef rdef )
                        ( vec_push [i] . t add add ) ( vec_push [i] . t sum sum )
                        ( vec_push [i] . t rec r ) ( vec_push [i] . t made ( mid_half c at ( rj_rw c r 2 ) top ) )
                    } {}
                } {
                    ? & ok | with == op 18 { ( mid_match c at t top r root rdef add sum seen ) } {}
                }
            } {}
            ( mid_step c at r )
            = r + r 1
        }
        ( mid_pairs c t busy lastl )
        = k + k 1
    }
}

// load r reads (root + add) + offset: is that a store we know?
@ mid_match inout Rj c ( Vec i ) at inout Known t i top i r i root i rdef i add i sum i seen → v {
    : ~ i h - ( vec_len [i] . t rec ) 1
    ~ >= h 0 {
        ? & & == root ( vec_at [i] . t root h ) == rdef ( vec_at [i] . t rdef h ) == sum ( vec_at [i] . t sum h ) {
            : i sr ( vec_at [i] . t rec h )
            : i sa ( vec_at [i] . t add h )
            : i val ( rj_rw c sr 2 )
            : b stands | ( rj_isconst c val ) < ( mid_def at val top ) sr
            : i made ( vec_at [i] . t made h )  // first: every load of a store has to look in one place
            ? & | stands >= made 0 | == sa add == add 0 {
                ( vec_push [i] . t pl r ) ( vec_push [i] . t ps sr ) ( vec_push [i] . t pm made )
                ( vec_push [i] . t pr root ) ( vec_push [i] . t pn ? == sa add 0 sa ) ( vec_push [i] . t pe seen )
            } {}
            ^ v
        } {}
        = h - h 1
    }
}

// The block's pairs become FWDs. A product's half that is overwritten before
// its load is made in an extra slot, one no load behind it still reads; with
// none free the load stays.
@ mid_pairs inout Rj c inout Known t ( Vec i ) busy ( Vec i ) lastl → v {
    : i np ( vec_len [i] . t pl )
    : ~ i z 0
    ~ < z np { ( vec_put [i] lastl ( vec_at [i] . t ps z ) ( vec_at [i] . t pl z ) ) = z + z 1 }  // the pairs are in the loads' order
    : i spare - ( rj_get c ( rjs_ns ) ) ( mid_extra )
    : ~ i chk -1
    : ~ i croot -1
    : ~ i cseen -1
    : ~ i q 0
    ~ < q np {
        : i r ( vec_at [i] . t pl q )
        : i sr ( vec_at [i] . t ps q )
        : i m ( vec_at [i] . t pm q )
        : ~ i v ( rj_rw c sr 2 )
        : i root ( vec_at [i] . t pr q )
        : i seen ( vec_at [i] . t pe q )
        : ~ i need ( vec_at [i] . t pn q )
        : i op ( rj_rw c r 0 )
        : b tested & & >= chk 0 == root croot == seen cseen
        // a load that is an add or a product too has no room for the test
        : ~ b go | == op 18 | tested == need 0
        ? & go & >= m 0 < v spare {
            : ~ i e 0
            ~ & < e ( mid_extra ) >= ( vec_at [i] busy e ) m { = e + e 1 }
            ? < e ( mid_extra ) {
                ( vec_put [i] busy e ( vec_at [i] lastl sr ) )
                : i w * m 6
                : i f ? == v ( rj_rw c m 1 ) 1 4  // which of the record's results it is
                = v + spare e
                ( vec_put [i] . c code + w f v )
                ( vec_put [i] . c code + * sr 6 2 v )
            } { = go F }
        } {}
        ? go {
            // one test serves every load behind it that nothing visible comes before
            ? > need 0 {
                ? tested {
                    ? > need ( rj_rw c chk 4 ) { ( vec_put [i] . c code + * chk 6 4 need ) } {}
                    = need 0
                } { = chk r = croot root = cseen seen }
            } {}
            ? == op 18 { ( mid_put c r ( mid_fwd ) ( rj_rw c r 1 ) v root need ) } {
                ( mid_put c r ? == op 212 0 1 ( rj_rw c r 1 ) v ( rj_rw c r 4 ) 0 ) }
        } {}
        = q + q 1
    }
}

// ── carries ─────────────────────────────────────────────────────
// The one record behind r in its block that reads slot s, when there is just
// one before the slot is written again; -1. `out`: does s live on behind the
// block? Looks 24 records ahead.
@ mid_reader inout Rj c i r i s i end b out → i {
    : ~ i hit -1
    : ~ i q + r 1
    ~ < q end {
        ? > q + r 24 { ^ -1 } {}
        : ~ i o ( vec_at [i] . c uoff q )
        : i oe ( vec_at [i] . c uoff + q 1 )
        ~ < o oe {
            ? == s ( vec_at [i] . c uslot o ) { ? >= hit 0 { ^ -1 } {} = hit q } {}
            = o + o 1
        }
        : ~ i d ( vec_at [i] . c doff q )
        : i de ( vec_at [i] . c doff + q 1 )
        ~ < d de { ? == s ( vec_at [i] . c dslot d ) { ^ hit } {} = d + d 1 }
        = q + q 1
    }
    ^ ? out -1 hit
}

// is slot s written by a record of (r, q)?
@ mid_changes inout Rj c i r i q i s → b {
    ? ( rj_isconst c s ) { ^ F } {}
    : ~ i d ( vec_at [i] . c doff + r 1 )
    : i de ( vec_at [i] . c doff q )
    ~ < d de { ? == s ( vec_at [i] . c dslot d ) { ^ T } {} = d + d 1 }
    ^ F
}

// c = p <u q; e = extend c; x + e → ADC. True when there was one.
@ mid_carry inout Rj c → b {
    : i nreal ( rj_get c ( rjs_nreal ) )
    : i w ( rj_get c ( rjs_w ) )
    : ~ b any F
    : ~ i k 0
    ~ < k nreal {
        : i end ( vec_at [i] . c blast k )
        : i lbase * k w
        : ~ i r ( vec_at [i] . c bfirst k )
        ~ < r end {
            : i op ( rj_rw c r 0 )
            ? | == op 69 == op 71 {  // i64.lt_u, i64.gt_u
                : i cs ( rj_rw c r 1 )
                : i x ( mid_reader c r cs end ( rj_bit . c lout lbase cs ) )
                ? >= x 0 {
                    ? == 37 ( rj_rw c x 0 ) {
                        : i es ( rj_rw c x 1 )
                        : i m ( mid_reader c x es end ( rj_bit . c lout lbase es ) )
                        ? >= m 0 {
                            : i p ( rj_rw c r ? == op 69 2 3 )
                            : i q ( rj_rw c r ? == op 69 3 2 )
                            : i mop ( rj_rw c m 0 )
                            ? & | == mop 0 == mop 22 ! | ( mid_changes c r m p ) ( mid_changes c r m q ) {
                                // the other operand, or both of them (s1 + s2 + x)
                                : i s1 ( rj_rw c m 2 )
                                : i s2 ( rj_rw c m 3 )
                                : i x3 ( rj_rw c m 4 )
                                : i o1 ? == s1 es s2 s1
                                : i o2 ? == mop 0 -1 ? | == s1 es == s2 es x3 s2
                                ( mid_put c m ( mid_adc ) ( rj_rw c m 1 ) o1 p q )
                                ( vec_put [i] . c code + * m 6 5 | & ( rj_rw c m 5 ) 4294967295 << + o2 1 32 )
                                ( mid_drop c r ) ( mid_drop c x )
                                = any T
                            } {}
                        } {}
                    } {}
                } {}
            } {}
            = r + r 1
        }
        = k + k 1
    }
    ^ any
}

// ── byte order ──────────────────────────────────────────────────
// Wasm has no byte swap: a program that reads big-endian data shifts, masks
// and ors the bytes into place, some thirty instructions for eight of them,
// in whatever tree its compiler chose. mid_swap does not look at the tree.
// It follows the bytes: for every value, which byte of which other value
// each of its own is, or zero. A value whose bytes are another's, reversed,
// is a bswap of that one, and what led to it alone is dropped.

// A value is known by the number of its def (an index of c.dslot); -2 - s is
// what slot s held when the block began. A map has four bits for each byte,
// the lowest first: 0..7 that byte of `from`, 8 zero, 9 neither.
: Bytes {
    i base  // the block's first value
    ( Vec i ) from  // per value from there: the one its bytes are of
    ( Vec i ) map  // per value from there
    ( Vec i ) copy  // per value from there: the slot that last took a copy of it, -1
    ( Vec i ) held  // per slot: the value in it, once the block has written it
}

@ mid_nib i m i k → i { ^ & >> m * 4 k 15 }

// every byte in its place
@ mid_self → i { ^ 1985229328 }

// Bytes 0..w of m moved up by `by`, with `fill` where none comes from; the
// ones from w on are neither.
@ mid_moved i m i w i by i fill → i {
    : ~ i out 0
    : ~ i k 0
    ~ < k 8 {
        : i s - k by
        = out | out << ? >= k w 9 ? & >= s 0 < s w ( mid_nib m s ) fill * 4 k
        = k + k 1
    }
    ^ out
}

@ mid_turned i m i w i by → i {
    : ~ i out 0
    : ~ i k 0
    ~ < k 8 { = out | out << ? >= k w 9 ( mid_nib m % - + k w by w ) * 4 k = k + k 1 }
    ^ out
}

@ mid_masked i m i w i mask → i {
    : ~ i out 0
    : ~ i k 0
    ~ < k 8 {
        : i b0 & >> mask * 8 k 255
        = out | out << ? >= k w 9 ? == b0 0 8 ? == b0 255 ( mid_nib m k ) 9 * 4 k
        = k + k 1
    }
    ^ out
}

// two values of one source, or-ed, xor-ed or added: each byte is one's where
// the other has none; -1 when an addition may carry
@ mid_joined i m1 i m2 i w b adds → i {
    : ~ i out 0
    : ~ i k 0
    ~ < k 8 {
        : i a ( mid_nib m1 k )
        : i b0 ( mid_nib m2 k )
        ? & & adds < k w & != a 8 != b0 8 { ^ -1 } {}
        = out | out << ? >= k w 9 ? == a 8 b0 ? == b0 8 a 9 * 4 k
        = k + k 1
    }
    ^ out
}

// The source's byte that ends up lowest when the w bytes of m are the
// source's from there down to byte 0, and zeros behind: a bswap, shifted
// down if that is not its highest byte. -1: they are not.
@ mid_reversed i m i w → i {
    : i t ( mid_nib m 0 )
    ? | < t 1 > t 7 { ^ -1 } {}
    : ~ i k 1
    ~ < k w {
        ? != ( mid_nib m k ) ? <= k t - t k 8 { ^ -1 } {}
        = k + k 1
    }
    ^ t
}

// the value in slot s in front of the record looked at
@ mid_value inout Bytes t ( Vec i ) at i s i top → i { ^ ? >= ( vec_at [i] at s ) top ( vec_at [i] . t held s ) - -2 s }

@ mid_from inout Bytes t i v1 → i { ^ ? < v1 0 v1 ( vec_at [i] . t from - v1 . t base ) }

@ mid_map inout Bytes t i v1 → i { ^ ? < v1 0 ( mid_self ) ( vec_at [i] . t map - v1 . t base ) }

@ mid_isof inout Bytes t i v1 i src i m → v { ( vec_put [i] . t from - v1 . t base src ) ( vec_put [i] . t map - v1 . t base m ) }

// a slot that holds value v1, -1 when none is known to
@ mid_holder inout Rj c inout Bytes t ( Vec i ) at i v1 i top → i {
    ? < v1 0 { : i s - -2 v1 ^ ? < ( vec_at [i] at s ) top s -1 } {}
    : i s ( vec_at [i] . c dslot v1 )
    ? == v1 ( mid_value t at s top ) { ^ s } {}
    : i s2 ( vec_at [i] . t copy - v1 . t base )
    ^ ? & >= s2 0 == v1 ( mid_value t at s2 top ) s2 -1
}

// The bytes of record r's value: (its source, the map) in `t` for value o.
// True when a bswap may make it: the record puts bytes together.
@ mid_bytes inout Rj c inout Bytes t ( Vec i ) at i top i r i o → b {
    : i op ( rj_rw c r 0 )
    : i b0 ( rj_rw c r 2 )
    : i c0 ( rj_rw c r 3 )
    ? | == op 36 == op 37 {  // wrap, extend_i32_u
        ? ( rj_isconst c b0 ) { ^ F } {}
        : i x ( mid_value t at b0 top )
        ( mid_isof t o ( mid_from t x ) | & ( mid_map t x ) 65535 ? == op 36 2576941056 2290614272 )
        ^ == op 36
    } {}
    ? & != op 17 ! | ( rj_isalu op ) ( rj_isrot op ) { ^ F } {}
    : i w ? | <= op 8 | == op 17 | == op 109 == op 110 8 4
    : b kb ( rj_isconst c b0 )
    : b kc ( rj_isconst c c0 )
    ? & kb kc { ^ F } {}
    ? | kb kc {
        : i x ( mid_value t at ? kb c0 b0 top )
        : i k ( rj_kval c ? kb b0 c0 )
        : i m ( mid_map t x )
        : i by & k - * 8 w 1
        : ~ i m2 -1
        ? | == op 2 == op 11 { = m2 ( mid_masked m w k ) } {}
        ? & ! kb == 0 & by 7 {
            : i n / by 8
            ? | == op 8 == op 10 { = m2 ( mid_moved m w n 8 ) } {}
            ? | == op 3 == op 12 { = m2 ( mid_moved m w - 0 n 8 ) } {}
            ? | == op 6 == op 179 { = m2 ( mid_moved m w - 0 n 9 ) } {}
            ? | == op 100 == op 109 { = m2 ( mid_turned m w n ) } {}
            ? | == op 101 == op 110 { = m2 ( mid_turned m w - w n ) } {}
            ? == op 17 {
                : i d ( rj_rw c r 4 )
                ? ( rj_isconst c d ) { = m2 ( mid_masked ( mid_moved m 8 - 0 n 8 ) 8 ( rj_kval c d ) ) } {}
            } {}
        } {}
        ? < m2 0 { ^ F } {}
        ( mid_isof t o ( mid_from t x ) m2 )
        ^ | == op 2 == op 11
    } {}
    : b adds | == op 0 == op 9
    ? ! | adds | | == op 7 == op 184 | == op 4 == op 180 { ^ F } {}
    : i x ( mid_value t at b0 top )
    : i y ( mid_value t at c0 top )
    ? != ( mid_from t x ) ( mid_from t y ) { ^ F } {}
    : i m2 ( mid_joined ( mid_map t x ) ( mid_map t y ) w adds )
    ? < m2 0 { ^ F } {}
    ( mid_isof t o ( mid_from t x ) m2 )
    ^ T
}

// Is record r all in its result? (it writes nothing else and cannot trap)
@ mid_pure i op → b {
    ? | | ( rj_isalu op ) ( rj_isrot op ) ( rj_isfused op ) { ^ T } {}
    ^ | | | == op 36 == op 37 & >= op 157 <= op 161 | | == op 47 == op 51 | == op ( mid_swap32 ) == op ( mid_swap64 )
}

// The records of block k nobody reads go, last first. `state`: per slot 2k
// (not read again) or 2k + 1 as of the record looked at, less when the scan
// has not met the slot yet.
@ mid_sweep inout Rj c i k ( Vec i ) state → v {
    : i top ( vec_at [i] . c bfirst k )
    : i lbase * k ( rj_get c ( rjs_w ) )
    : ~ i r - ( vec_at [i] . c blast k ) 1
    ~ >= r top {
        : i d0 ( vec_at [i] . c doff r )
        : i d1 ( vec_at [i] . c doff + r 1 )
        : ~ b dead F
        ? & == + d0 1 d1 ( mid_pure ( rj_rw c r 0 ) ) {
            : i s ( vec_at [i] . c dslot d0 )
            : i st ( vec_at [i] state s )
            = dead ? >= st * 2 k == st * 2 k ! ( rj_bit . c lout lbase s )
        } {}
        ? dead { ( mid_drop c r ) } {
            : ~ i o d0
            ~ < o d1 { ( vec_put [i] state ( vec_at [i] . c dslot o ) * 2 k ) = o + o 1 }
            ? | == ( rj_rw c r 0 ) ( mid_swap32 ) == ( rj_rw c r 0 ) ( mid_swap64 ) {
                ( vec_put [i] state ( rj_rw c r 2 ) + * 2 k 1 )  // its uses are not decoded yet
            } {
                = o ( vec_at [i] . c uoff r )
                : i u1 ( vec_at [i] . c uoff + r 1 )
                ~ < o u1 {
                    : i s ( vec_at [i] . c uslot o )
                    ? ( rj_isconst c s ) {} { ( vec_put [i] state s + * 2 k 1 ) }
                    = o + o 1
                }
            }
        }
        = r - r 1
    }
}

// In the blocks with one of the records `ors`. True when there was one.
@ mid_swap inout Rj c ( Vec i ) ors → b {
    : ( Vec i ) at ( mid_slots c )
    : ( Vec i ) state ( mid_slots c )
    : ~ Bytes t @ Bytes { 0 ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( mid_slots c ) }
    : ~ b any F
    : ~ i done -1
    : ~ i h 0
    ~ < h ( vec_len [i] ors ) {
        : i k ( vec_at [i] . c rblk ( vec_at [i] ors h ) )
        ? > k done { = done k ? ( mid_swapin c t at k ) { ( mid_sweep c k state ) = any T } {} } {}
        = h + h 1
    }
    ^ any
}

@ mid_swapin inout Rj c inout Bytes t ( Vec i ) at i k → b {
    : i top ( vec_at [i] . c bfirst k )
    : i end ( vec_at [i] . c blast k )
    = . t base ( vec_at [i] . c doff top )
    ( vec_clear [i] . t from ) ( vec_clear [i] . t map ) ( vec_clear [i] . t copy )
    : ~ b any F
    : ~ i r top
    ~ < r end {
        : i d0 ( vec_at [i] . c doff r )
        : i d1 ( vec_at [i] . c doff + r 1 )
        : ~ i o d0
        ~ < o d1 { ( vec_push [i] . t from o ) ( vec_push [i] . t map ( mid_self ) ) ( vec_push [i] . t copy -1 ) = o + o 1 }
        : i op ( rj_rw c r 0 )
        : ~ i made d0
        ? & == op 47 ! ( rj_isconst c ( rj_rw c r 2 ) ) {  // a copy of a value is that value
            = made ( mid_value t at ( rj_rw c r 2 ) top )
            ? >= made 0 { ( vec_put [i] . t copy - made . t base ( rj_rw c r 1 ) ) } {}
        } {
            ? & == + d0 1 d1 ( mid_bytes c t at top r d0 ) {
                : b long | <= op 8 == op 109
                : i last ( mid_reversed ( mid_map t d0 ) ? long 8 4 )
                : i s ? > last 0 ( mid_holder c t at ( mid_from t d0 ) top ) -1
                ? >= s 0 {
                    : b wide > last 3
                    ( mid_put c r ? wide ( mid_swap64 ) ( mid_swap32 ) ( rj_rw c r 1 ) s ? long 0 1 * 8 - ? wide 7 3 last )
                    = any T
                } {}
            } {}
        }
        ( mid_step c at r )
        = o d0
        ~ < o d1 { ( vec_put [i] . t held ( vec_at [i] . c dslot o ) ? == op 47 made o ) = o + o 1 }
        = r + r 1
    }
    ^ any
}

// ── constants in addresses ──────────────────────────────────────
// A sum of two registers has room for a constant: where a base is itself
// x + k, take x and leave k to the record (rj_basek). Loads with an index
// and i32.add; all of it is mod 2^32 either way. Only when the base has no
// other reader, or x lives on anyway: then no value lives longer for it.
@ mid_base inout Rj c → b {
    : ( Vec i ) at ( mid_slots c )
    : i nreal ( rj_get c ( rjs_nreal ) )
    : i w ( rj_get c ( rjs_w ) )
    : ~ b any F
    : ~ i k 0
    ~ < k nreal {
        : i top ( vec_at [i] . c bfirst k )
        : i end ( vec_at [i] . c blast k )
        : i lbase * k w
        : ~ i r top
        ~ < r end {
            : i op ( rj_rw c r 0 )
            : i mk ( rj_memkind op )
            : b sum | == op 9 & & >= mk 0 == 0 & mk 1 ! ( rj_isconst c ( rj_rw c r 4 ) )
            ? | sum | == op 207 == op 208 {
                // the base: B; an addition's may be either operand
                : ~ i f 2
                ? ! ( mid_based c at ( rj_rw c r 2 ) r top ) { = f ? == op 9 3 0 } {}
                ? & == f 3 ! ( mid_based c at ( rj_rw c r 3 ) r top ) { = f 0 } {}
                ? & == op 9 | ( rj_isconst c ( rj_rw c r 2 ) ) ( rj_isconst c ( rj_rw c r 3 ) ) { = f 0 } {}
                ? > f 0 {
                    : i s ( rj_rw c r f )
                    : i d ( mid_def at s top )
                    : b swap ( rj_isconst c ( rj_rw c d 2 ) )
                    : i x ( rj_rw c d ? swap 3 2 )
                    : i kq ( rj_sx32 + ( rj_kval c ( rj_rw c d ? swap 2 3 ) ) >> ( rj_rw c d 5 ) 32 )
                    ? | ( rj_bit . c lout lbase x ) == r ( mid_reader c d s end ( rj_bit . c lout lbase s ) ) {
                        ( vec_put [i] . c code + * r 6 f x )
                        ( vec_put [i] . c code + * r 6 5 | & ( rj_rw c r 5 ) 4294967295 << kq 32 )
                        = any T
                    } {}
                } {}
            } {}
            ( mid_step c at r )
            = r + r 1
        }
        = k + k 1
    }
    ^ any
}

// is slot s, as record r reads it, x + k with x still what it was?
@ mid_based inout Rj c ( Vec i ) at i s i r i top → b {
    ? ( rj_isconst c s ) { ^ F } {}
    : i d ( mid_def at s top )
    ? < d 0 { ^ F } {}
    ? != 9 ( rj_rw c d 0 ) { ^ F } {}
    : i a ( rj_rw c d 2 )
    : i bb ( rj_rw c d 3 )
    ? == ( rj_isconst c a ) ( rj_isconst c bb ) { ^ F } {}
    ^ < ( mid_def at ? ( rj_isconst c a ) bb a top ) d
}
