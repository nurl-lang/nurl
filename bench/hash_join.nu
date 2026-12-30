// benchmark-contract: hash-join;seed=123456789;build=160;queries=5000000;cap=256;bloom=64;group=16;probe=alternating-built-random
//
// hash_join — build a 256-slot open-addressed hash table (7-bit control
// fingerprints, 16-wide group probing, partitioned into 4 sub-tables) from
// 160 rows, then probe it 500k times behind a 4-lane Bloom pre-filter and
// XOR-fold the matches through a 64-slot compaction buffer. The heaviest
// benchmark in the set: it mixes a cheap early-out (almost every probe is
// rejected by the Bloom filter) with a rare, branchy slow path.
//
// NURL has no fixed-size stack array, so ctrl / keys / vals / bloom /
// compact are `Vec`s, read and written through `Slice`s of them. The peers'
// `grouped_probe` returns `int` + out-param (C) / `Option<u64>` (Rust);
// this file follows the C shape — `→ i` plus an `inout u64` out.
//
// Contract: the process prints exactly one line — the checksum in
// decimal, masked to 63 bits — and nothing else. `bench/bench.sh` gates
// on all five language implementations printing the same line before it
// reports a single timing number for the row.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ lcg_step inout u64 st → u64 {
    = st & + * st 1664525 1013904223 0xffffffff
    ^ st
}

// 7-bit control fingerprint, biased by one so 0 stays the "empty slot"
// sentinel.
@ fp7 u64 key → u64 {
    ^ + & >> key 57 0x7f 1
}

@ bloom_add ( Slice u64 ) bloom u64 h → v {
    : ~ i lane 0
    ~ < lane 4 {
        : u64 bit_idx & >> h * lane 13 4095
        : u64 word >> bit_idx 6
        : u64 bit & bit_idx 63
        ( slice_put [u64] bloom word | ( slice_at [u64] bloom word ) << # u64 1 bit )
        = lane + lane 1
    }
}

@ bloom_maybe ( Slice u64 ) bloom u64 h → b {
    : ~ i lane 0
    ~ < lane 4 {
        : u64 bit_idx & >> h * lane 13 4095
        : u64 word >> bit_idx 6
        : u64 bit & bit_idx 63
        ? == & >> ( slice_at [u64] bloom word ) bit 1 0 { ^ F } {}
        = lane + lane 1
    }
    ^ T
}

// Group-probing insert: scan 16 consecutive slots at a time for an empty
// slot or a fingerprint+key match, advancing group by group. If the
// grouped scan runs out of rounds, fall back to plain linear probing.
@ grouped_insert ( Slice u64 ) ctrl ( Slice u64 ) keys ( Slice u64 ) vals u64 key u64 val b partitioned → v {
    : u64 fp ( fp7 key )
    : u64 part & >> key 62 3
    : ~ u64 group ? partitioned & & key 63 48 & & key 255 240
    : i rounds ? partitioned 4 16

    : ~ i round 0
    ~ < round rounds {
        : ~ u64 lane 0
        ~ < lane 16 {
            : u64 idx ? partitioned | << part 6 & + group lane 63 & + group lane 255
            : u64 c ( slice_at [u64] ctrl idx )
            ? == c 0 {
                ( slice_put [u64] ctrl idx fp )
                ( slice_put [u64] keys idx key )
                ( slice_put [u64] vals idx val )
                ^
            } {}
            ? & == c fp == ( slice_at [u64] keys idx ) key {
                ( slice_put [u64] vals idx val )
                ^
            } {}
            = lane + lane 1
        }
        = group ? partitioned & + group 16 63 & + group 16 255
        = round + round 1
    }

    : ~ u64 idx ? partitioned | << part 6 & key 63 & key 255
    : i limit ? partitioned 64 256
    : ~ i step 0
    ~ < step limit {
        : u64 c ( slice_at [u64] ctrl idx )
        ? | == c 0 & == c fp == ( slice_at [u64] keys idx ) key {
            ( slice_put [u64] ctrl idx fp )
            ( slice_put [u64] keys idx key )
            ( slice_put [u64] vals idx val )
            ^
        } {}
        = idx ? partitioned | << part 6 & + idx 1 63 & + idx 1 255
        = step + step 1
    }
}

// Returns 1 and writes the payload to `out` on a hit, 0 on a miss.
// An empty control slot ends the scan — the same early-out the peers use.
@ grouped_probe ( Slice u64 ) ctrl ( Slice u64 ) keys ( Slice u64 ) vals u64 probe_key b partitioned inout u64 out → i {
    : u64 fp ( fp7 probe_key )
    : u64 part & >> probe_key 62 3
    : ~ u64 group ? partitioned & & probe_key 63 48 & & probe_key 255 240
    : i rounds ? partitioned 4 16

    : ~ i round 0
    ~ < round rounds {
        : ~ u64 lane 0
        ~ < lane 16 {
            : u64 idx ? partitioned | << part 6 & + group lane 63 & + group lane 255
            : u64 c ( slice_at [u64] ctrl idx )
            ? == c 0 { ^ 0 } {}
            ? & == c fp == ( slice_at [u64] keys idx ) probe_key {
                = out ( slice_at [u64] vals idx )
                ^ 1
            } {}
            = lane + lane 1
        }
        = group ? partitioned & + group 16 63 & + group 16 255
        = round + round 1
    }

    ^ 0
}

@ main → i {
    // The workload multiplier: bench/wasmbench.sh --scale N rewrites this 1.
    : u64 BENCH_SCALE 1
    : i cap 256
    : i bloom_words 64
    : i compact_chunk 64

    : ~ u64 st 123456789
    : ( Vec u64 ) ctrl__vec ( vec_zeroed [u64] cap )
    : ( Slice u64 ) ctrl ( slice_prefix [u64] ( slice_from_vec [u64] ctrl__vec ) cap )
    : ( Vec u64 ) keys__vec ( vec_zeroed [u64] cap )
    : ( Slice u64 ) keys ( slice_prefix [u64] ( slice_from_vec [u64] keys__vec ) cap )
    : ( Vec u64 ) vals__vec ( vec_zeroed [u64] cap )
    : ( Slice u64 ) vals ( slice_prefix [u64] ( slice_from_vec [u64] vals__vec ) cap )
    : ( Vec u64 ) reducer_bloom__vec ( vec_zeroed [u64] bloom_words )
    : ( Slice u64 ) reducer_bloom ( slice_prefix [u64] ( slice_from_vec [u64] reducer_bloom__vec ) bloom_words )
    : ( Vec u64 ) compact__vec ( vec_zeroed [u64] compact_chunk )
    : ( Slice u64 ) compact ( slice_prefix [u64] ( slice_from_vec [u64] compact__vec ) compact_chunk )
    : ( Vec u64 ) built_keys__vec ( vec_zeroed [u64] 160 )
    : ( Slice u64 ) built_keys ( slice_prefix [u64] ( slice_from_vec [u64] built_keys__vec ) 160 )
    : ~ u64 out 0

    : u64 build_rows 160
    : u64 total_queries * 5000000 BENCH_SCALE
    : b use_partitioned & >= build_rows 128 >= total_queries 200000

    : ~ u64 row 0
    ~ < row build_rows {
        : u64 key_high ( lcg_step st )
        : u64 key_low ( lcg_step st )
        : u64 key | << key_high 32 key_low
        : u64 val_high ( lcg_step st )
        : u64 val_low ( lcg_step st )
        : u64 val | << val_high 32 val_low
        ( slice_put [u64] built_keys # i row key )
        ( bloom_add reducer_bloom key )
        ( grouped_insert ctrl keys vals key val use_partitioned )
        = row + row 1
    }

    : ~ u64 sum 0
    : ~ i compact_len 0
    : ~ u64 query 0
    ~ < query total_queries {
        // Both words are drawn on every query so the LCG stream advances
        // identically down either side of the branch; every second query
        // then probes a key that was actually built. A random 64-bit key
        // never matches a 160-row table, which is why this benchmark used
        // to checksum to zero: it measured only the Bloom reject path.
        : u64 drawn_high ( lcg_step st )
        : u64 drawn_low ( lcg_step st )
        : ~ u64 probe_key | << drawn_high 32 drawn_low
        ? == & query 1 0 {
            = probe_key ( slice_at [u64] built_keys # i % >> query 1 build_rows )
        } {}

        ? ( bloom_maybe reducer_bloom probe_key ) {
            ? == 1 ( grouped_probe ctrl keys vals probe_key use_partitioned out ) {
                ( slice_put [u64] compact compact_len out )
                = compact_len + compact_len 1
                ? == compact_len compact_chunk {
                    : ~ i j 0
                    ~ < j compact_chunk {
                        = sum ^^ sum ( slice_at [u64] compact j )
                        = j + j 1
                    }
                    = compact_len 0
                } {}
            } {}
        } {}

        = query + query 1
    }

    : ~ i tail 0
    ~ < tail compact_len {
        = sum ^^ sum ( slice_at [u64] compact tail )
        = tail + tail 1
    }
    ( nurl_println_int # i & sum 0x7fffffffffffffff )
    ^ 0
}
