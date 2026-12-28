# The ledger

What the programs we measure cost, what the least any program could pay for the
same answer is, and what was tried to close the gap. The aim that started it was
2500× over the whole table. The result is in the first table below, and it is
not 2500×.

| Geometric mean, baseline / now | self | real (10) | micro (25) | wasm (25) | all 61 rows |
|---|--:|--:|--:|--:|--:|
| instructions | 1.11 | 1.64 | 1.02 | 1.03 | 1.11 |
| wall time | 1.09 | 1.53 | 1.04 | 1.02 | 1.10 |

Twenty-five of the sixty-one rows are small loops that already ran as fast as
the same program in C, and twenty-five more are those programs on our wasm
runtime. Nothing here makes a loop that ties C faster, and those fifty rows hold
the mean near 1. The programs shaped like real use are where work was being done
that nobody needed.

## Every row

The baseline is commit 26715876, frozen before the first change. "Now" is main at
0a160d2e, ten commits later, with the twelve changes of the next table. The floor is
[measured](#floors), not guessed.

| Row | instructions | × | ms | × | allocations | peak RSS, MiB | system calls | floor ms | ms / floor before | now |
|---|--:|--:|--:|--:|--:|--:|--:|--:|--:|--:|
| `self` | 28.64 G → 25.77 G | 1.11 | 7675.1 → 7071.6 | 1.09 | 45.4 M → 43.3 M | 205.2 → 217.6 | 11116 → 11711 | 87.1 | 88.1 | 81.2 |
| `real/etl_csv` | 1.21 G → 703.4 M | 1.72 | 185.9 → 116.6 | 1.59 | 5.6 M → 2.8 M | 79.7 → 79.8 | 77 → 90 | 19.8 | 9.4 | 5.9 |
| `real/etl_log` | 3.65 G → 1.37 G | 2.66 | 337.5 → 131.3 | 2.57 | 18.6 M → 9.6 M | 3.9 → 1.7 | 1843 → 1824 | 27.4 | 12.3 | 4.8 |
| `real/hello` | 270 k → 270 k | 1.00 | 1.1 → 1.1 | 0.99 | 1 → 1 | 1.4 → 1.4 | 36 → 36 | 0.8 | 1.4 | 1.4 |
| `real/http_loop` | 354.6 M → 301.0 M | 1.18 | 376.9 → 377.6 | 1.00 | 530 k → 400 k | 3.6 → 2.4 | 82259 → 84465 | 479.2 | 0.8 | 0.8 |
| `real/json_events` | 2.44 G → 1.08 G | 2.25 | 403.6 → 200.8 | 2.01 | 3.8 M → 3.0 M | 227.8 → 220.7 | 1465 → 3734 | 39.6 | 10.2 | 5.1 |
| `real/maps` | 1.76 G → 862.8 M | 2.04 | 616.5 → 361.2 | 1.71 | 4.6 M → 991 k | 76.5 → 72.0 | 265 → 640 | 60.2 | 10.2 | 6.0 |
| `real/pipeline` | 304.6 M → 284.6 M | 1.07 | 33.1 → 30.0 | 1.11 | 516 → 516 | 16.9 → 16.8 | 53 → 54 | 14.7 | 2.3 | 2.0 |
| `real/sorting` | 979.0 M → 614.2 M | 1.59 | 153.7 → 110.6 | 1.39 | 1.2 M → 400 k | 39.5 → 36.6 | 246 → 512 | 79.3 | 1.9 | 1.4 |
| `real/strings` | 2.60 G → 1.20 G | 2.17 | 236.0 → 111.3 | 2.12 | 10.5 M → 4.2 M | 23.5 → 23.7 | 65 → 57 | 32.9 | 7.2 | 3.4 |
| `real/wordfreq` | 3.30 G → 2.11 G | 1.56 | 480.5 → 303.2 | 1.59 | 8.4 M → 4.2 M | 80.0 → 74.7 | 229 → 422 | 110.8 | 4.3 | 2.7 |
| `micro/lcg` | 108.3 M → 108.3 M | 1.00 | 40.3 → 40.4 | 1.00 | 1 → 1 | 1.4 → 1.5 | 36 → 36 | 38.1 | 1.1 | 1.1 |
| `micro/packet_classifier` | 237.8 M → 237.8 M | 1.00 | 70.9 → 68.5 | 1.04 | 1 → 1 | 1.4 → 1.4 | 36 → 36 | 66.1 | 1.1 | 1.0 |
| `micro/ring_write` | 200.3 M → 200.3 M | 1.00 | 44.6 → 44.0 | 1.01 | 3 → 3 | 1.4 → 1.5 | 36 → 37 | 40.5 | 1.1 | 1.1 |
| `micro/histogram_bins` | 170.3 M → 170.3 M | 1.00 | 41.1 → 41.3 | 0.99 | 3 → 3 | 1.4 → 1.5 | 36 → 37 | 38.2 | 1.1 | 1.1 |
| `micro/prefix_scan` | 82.3 M → 82.3 M | 1.00 | 21.9 → 22.4 | 0.98 | 1 → 1 | 1.4 → 1.4 | 36 → 36 | 21.1 | 1.0 | 1.1 |
| `micro/binary_search` | 376.0 M → 376.0 M | 1.00 | 39.6 → 37.8 | 1.05 | 3 → 3 | 1.4 → 1.4 | 36 → 37 | 29.4 | 1.3 | 1.3 |
| `micro/sort_window` | 234.3 M → 234.3 M | 1.00 | 41.0 → 40.7 | 1.01 | 1 → 1 | 1.4 → 1.4 | 36 → 36 | 38.4 | 1.1 | 1.1 |
| `micro/bloom_filter` | 136.6 M → 136.6 M | 1.00 | 14.5 → 14.4 | 1.01 | 3 → 3 | 1.4 → 1.5 | 36 → 37 | 12.8 | 1.1 | 1.1 |
| `micro/hash_join` | 320.5 M → 337.9 M | 0.95 | 25.6 → 23.7 | 1.08 | 8 → 8 | 1.5 → 1.6 | 36 → 37 | 23.4 | 1.1 | 1.0 |
| `micro/sieve` | 139.2 M → 139.2 M | 1.00 | 41.8 → 38.6 | 1.08 | 3 → 3 | 10.9 → 10.9 | 38 → 40 | 36.3 | 1.2 | 1.1 |
| `micro/fib` | 302.4 M → 302.4 M | 1.00 | 28.8 → 26.2 | 1.10 | 1 → 1 | 1.4 → 1.4 | 36 → 36 | 22.5 | 1.3 | 1.2 |
| `micro/collatz` | 98.3 M → 98.3 M | 1.00 | 14.4 → 14.6 | 0.98 | 1 → 1 | 1.4 → 1.4 | 36 → 36 | 13.7 | 1.0 | 1.1 |
| `micro/matmul` | 69.5 M → 69.5 M | 1.00 | 20.6 → 20.5 | 1.01 | 5 → 5 | 2.9 → 2.9 | 42 → 43 | 18.4 | 1.1 | 1.1 |
| `micro/json_parse` | 52.7 M → 42.9 M | 1.23 | 5.3 → 4.5 | 1.17 | 180 k → 180 k | 2.1 → 2.3 | 48 → 53 | 7.8 | 0.7 | 0.6 |
| `micro/nbody` | 184.3 M → 184.3 M | 1.00 | 22.1 → 21.8 | 1.01 | 1 → 1 | 1.4 → 1.4 | 36 → 36 | 21.6 | 1.0 | 1.0 |
| `micro/safe_record_array` | 545.4 M → 460.4 M | 1.18 | 71.6 → 64.1 | 1.12 | 4 → 4 | 1.5 → 1.6 | 38 → 39 | 58.8 | 1.2 | 1.1 |
| `micro/payload_state_machine` | 239.0 M → 212.3 M | 1.13 | 87.4 → 83.4 | 1.05 | 295 k → 147 k | 1.4 → 1.5 | 37 → 37 | 72.2 | 1.2 | 1.2 |
| `micro/captured_closure_queue` | 317.9 M → 313.3 M | 1.01 | 96.9 → 98.4 | 0.99 | 109 k → 102 k | 1.4 → 1.5 | 37 → 37 | 81.3 | 1.2 | 1.2 |
| `micro/dynamic_method_mix` | 390.8 M → 390.7 M | 1.00 | 124.8 → 121.7 | 1.03 | 102 → 102 | 1.5 → 1.5 | 37 → 37 | 113.8 | 1.1 | 1.1 |
| `micro/csv_table_pipeline` | 456.0 M → 464.9 M | 0.98 | 91.4 → 78.6 | 1.16 | 194 → 170 | 20.5 → 23.3 | 57 → 66 | 82.7 | 1.1 | 1.0 |
| `micro/chacha20` | 20.4 M → 20.3 M | 1.00 | 4.3 → 4.7 | 0.91 | 2056 → 2056 | 1.6 → 1.6 | 37 → 37 | 28.9 | 0.1 | 0.2 |
| `micro/poly1305` | 57.4 M → 57.3 M | 1.00 | 11.7 → 10.7 | 1.10 | 8200 → 8200 | 1.6 → 1.6 | 37 → 37 | 21.0 | 0.6 | 0.5 |
| `micro/blake2b` | 461.2 M → 461.1 M | 1.00 | 43.9 → 42.3 | 1.04 | 8198 → 8198 | 1.6 → 1.6 | 37 → 37 | 45.0 | 1.0 | 0.9 |
| `micro/sha512` | 603.3 M → 602.4 M | 1.00 | 44.8 → 44.4 | 1.01 | 10 k → 10 k | 1.5 → 1.6 | 37 → 37 | 43.1 | 1.0 | 1.0 |
| `micro/x25519` | 280.3 M → 277.7 M | 1.01 | 29.5 → 28.8 | 1.02 | 4006 → 4006 | 1.4 → 1.5 | 37 → 37 | 38.6 | 0.8 | 0.7 |
| `wasm/lcg` | 110.5 M → 110.0 M | 1.00 | 41.8 → 42.3 | 0.99 | 3528 → 3488 | 3.3 → 3.3 | 72 → 73 | 38.1 | 1.1 | 1.1 |
| `wasm/packet_classifier` | 177.5 M → 177.0 M | 1.00 | 52.0 → 51.8 | 1.00 | 3520 → 3480 | 3.3 → 3.3 | 72 → 73 | 66.1 | 0.8 | 0.8 |
| `wasm/ring_write` | 243.4 M → 242.7 M | 1.00 | 45.4 → 45.0 | 1.01 | 4750 → 4697 | 3.3 → 3.3 | 76 → 79 | 40.5 | 1.1 | 1.1 |
| `wasm/histogram_bins` | 263.7 M → 262.9 M | 1.00 | 43.1 → 43.4 | 0.99 | 4807 → 4754 | 3.3 → 3.3 | 76 → 78 | 38.2 | 1.1 | 1.1 |
| `wasm/prefix_scan` | 70.0 M → 69.3 M | 1.01 | 9.0 → 8.4 | 1.06 | 3581 → 3541 | 3.4 → 3.3 | 72 → 73 | 21.1 | 0.4 | 0.4 |
| `wasm/binary_search` | 422.3 M → 421.5 M | 1.00 | 40.9 → 39.8 | 1.03 | 4825 → 4772 | 3.4 → 3.4 | 76 → 79 | 29.4 | 1.4 | 1.4 |
| `wasm/sort_window` | 302.0 M → 301.0 M | 1.00 | 33.7 → 35.0 | 0.96 | 3655 → 3615 | 3.4 → 3.4 | 74 → 74 | 38.4 | 0.9 | 0.9 |
| `wasm/bloom_filter` | 176.6 M → 175.6 M | 1.01 | 12.5 → 12.4 | 1.01 | 4850 → 4797 | 3.4 → 3.3 | 77 → 78 | 12.8 | 1.0 | 1.0 |
| `wasm/hash_join` | 442.7 M → 441.1 M | 1.00 | 34.4 → 33.5 | 1.03 | 6447 → 6396 | 3.8 → 3.7 | 80 → 82 | 23.4 | 1.5 | 1.4 |
| `wasm/sieve` | 188.0 M → 187.1 M | 1.00 | 45.1 → 44.6 | 1.01 | 4824 → 4766 | 12.7 → 12.7 | 77 → 80 | 36.3 | 1.2 | 1.2 |
| `wasm/fib` | 442.6 M → 442.1 M | 1.00 | 28.4 → 28.0 | 1.01 | 3642 → 3601 | 3.3 → 3.4 | 72 → 73 | 22.5 | 1.3 | 1.2 |
| `wasm/collatz` | 111.2 M → 110.7 M | 1.00 | 15.6 → 16.0 | 0.98 | 3557 → 3517 | 3.2 → 3.3 | 72 → 73 | 13.7 | 1.1 | 1.2 |
| `wasm/matmul` | 121.1 M → 116.6 M | 1.04 | 20.5 → 19.4 | 1.06 | 5030 → 4977 | 4.7 → 4.8 | 80 → 81 | 18.4 | 1.1 | 1.1 |
| `wasm/json_parse` | 111.6 M → 104.9 M | 1.06 | 12.5 → 12.1 | 1.03 | 16 k → 17 k | 4.8 → 5.0 | 216 → 238 | 7.8 | 1.6 | 1.5 |
| `wasm/nbody` | 414.9 M → 402.8 M | 1.03 | 38.4 → 34.0 | 1.13 | 5405 → 5326 | 3.5 → 3.5 | 78 → 80 | 21.6 | 1.8 | 1.6 |
| `wasm/safe_record_array` | 495.5 M → 454.0 M | 1.09 | 77.9 → 73.0 | 1.07 | 5682 → 5382 | 3.6 → 3.4 | 80 → 79 | 58.8 | 1.3 | 1.2 |
| `wasm/payload_state_machine` | 306.4 M → 275.0 M | 1.11 | 125.1 → 115.4 | 1.08 | 6806 → 6083 | 3.5 → 3.5 | 119 → 106 | 72.2 | 1.7 | 1.6 |
| `wasm/captured_closure_queue` | 480.4 M → 474.3 M | 1.01 | 133.1 → 132.7 | 1.00 | 9196 → 8866 | 3.6 → 3.6 | 158 → 152 | 81.3 | 1.6 | 1.6 |
| `wasm/dynamic_method_mix` | 644.1 M → 640.0 M | 1.01 | 161.4 → 158.2 | 1.02 | 7772 → 8197 | 3.6 → 3.6 | 95 → 113 | 113.8 | 1.4 | 1.4 |
| `wasm/csv_table_pipeline` | 818.6 M → 771.5 M | 1.06 | 109.4 → 111.5 | 0.98 | 17 k → 16 k | 25.8 → 25.4 | 139 → 218 | 82.7 | 1.3 | 1.3 |
| `wasm/chacha20` | 470.4 M → 461.9 M | 1.02 | 34.2 → 35.1 | 0.98 | 8110 → 7922 | 4.4 → 4.4 | 144 → 146 | 28.9 | 1.2 | 1.2 |
| `wasm/poly1305` | 381.1 M → 372.0 M | 1.02 | 41.8 → 39.5 | 1.06 | 7523 → 7393 | 3.8 → 3.7 | 150 → 149 | 21.0 | 2.0 | 1.9 |
| `wasm/blake2b` | 582.4 M → 573.5 M | 1.02 | 48.2 → 48.1 | 1.00 | 7550 → 7174 | 4.6 → 4.3 | 134 → 138 | 45.0 | 1.1 | 1.1 |
| `wasm/sha512` | 606.7 M → 593.2 M | 1.02 | 54.8 → 54.4 | 1.01 | 8992 → 8533 | 4.3 → 4.0 | 157 → 163 | 43.1 | 1.3 | 1.3 |
| `wasm/x25519` | 1.10 G → 952.6 M | 1.15 | 98.0 → 87.8 | 1.12 | 8208 → 7802 | 6.2 → 6.3 | 137 → 165 | 38.6 | 2.5 | 2.3 |

## What went in

One commit each, in this order. Each was measured on main at 2943f425, and the twelve
then moved to 0a160d2e. A number is instructions before / after for that change
alone, so above 1 is a gain. The names link to a table with every row's
instructions, time, allocations, memory and system calls on both sides of the
change.

| Idea | self | real | micro | wasm | all | rows it moved most | rows that take more |
|---|--:|--:|--:|--:|--:|---|---|
| (main in the meantime: 26715876 → 2943f425) | 0.978 | 1.001 | 1.000 | 1.000 | 1.000 | http_loop 1.01 | self 0.98 |
| 1. [Tiled size classes](ledger/01-tiled-classes.md) | 1.027 | 1.166 | 1.008 | 1.003 | 1.031 | json_events 1.38, maps 1.27, etl_log 1.26, sorting 1.23, strings 1.23 | csv_table_pipeline 0.97 |
| 2. [Pages in bulk](ledger/02-pages-in-bulk.md) | 1.000 | 1.001 | 1.000 | 1.000 | 1.000 | http_loop 1.01 | – |
| 3. [A slice's length is a number to a callee too](ledger/03-slice-length.md) | 1.000 | 1.002 | 1.000 | 1.000 | 1.000 | http_loop 1.02 | – |
| 4. [One-block Strings](ledger/04-one-block-strings.md) | 1.000 | 1.205 | 1.004 | 1.004 | 1.034 | etl_log 1.47, etl_csv 1.46, maps 1.36, strings 1.31, wordfreq 1.30 | csv_table_pipeline 0.99 |
| 5. [Split, join, concat, replace in one pass](ledger/05-one-pass-strings.md) | 1.000 | 1.049 | 1.000 | 0.999 | 1.008 | etl_log 1.36, strings 1.12, maps 1.04, http_loop 1.02, wasm/payload_state_machine 1.01 | wasm/json_parse 0.97 |
| 6. [Non-null allocations, a known empty string](ledger/06-known-empty.md) | 1.025 | 1.013 | 1.006 | 1.007 | 1.008 | safe_record_array 1.18, wasm/safe_record_array 1.09, pipeline 1.06, wasm/nbody 1.03, self 1.03 | hash_join 0.95, wasm/x25519 0.99 |
| 7. [Numbers written in place](ledger/07-numbers-in-place.md) | 1.000 | 1.035 | 1.000 | 1.000 | 1.006 | strings 1.19, maps 1.09, etl_log 1.04, sorting 1.03, http_loop 1.02 | – |
| 8. [Short texts compared in place](ledger/08-short-compares.md) | 1.002 | 1.005 | 1.000 | 1.001 | 1.001 | etl_csv 1.04, wordfreq 1.03, wasm/csv_table_pipeline 1.02 | http_loop 0.99 |
| 9. [No release walk at the end of `main`](ledger/09-exit-drops.md) | 1.002 | 1.053 | 1.000 | 1.000 | 1.009 | json_events 1.50, maps 1.04, sorting 1.04, wordfreq 1.02, http_loop 1.01 | – |
| 10. [Literal cells in the compiler](ledger/10-literal-cells.md) | 1.060 | 1.001 | 1.000 | 1.000 | 1.001 | self 1.06, http_loop 1.01 | – |
| 11. [A closure type told by its first byte](ledger/11-closure-type.md) | 1.012 | 1.000 | 1.000 | 1.000 | 1.000 | self 1.01 | – |
| 12. [nwasm compiles after 64 passes](ledger/12-nwasm-tier.md) | 1.000 | 1.000 | 1.000 | 1.013 | 1.005 | wasm/x25519 1.17, wasm/json_parse 1.05, wasm/matmul 1.03, wasm/csv_table_pipeline 1.02, wasm/chacha20 1.02 | – |

Counted in instructions; page faults and cache misses are not in them. Times for
each change are in the linked tables.

1. **Tiled size classes.** The runtime's freelists were a power of two apart and
   a miss asked `malloc` for one block. They are now glibc's own sizes, sixteen
   bytes apart, and a miss cuts sixteen blocks off a region it got from one
   `malloc`, writing the size words `malloc` would write. A freed block is still
   a libc block.
2. **Pages in bulk.** Huge pages for buffers of 4 MiB and more that are made at
   their full size, and one `MADV_POPULATE_WRITE` for each full region of small
   blocks. Kernel time, so no instruction moves. Timed in turns with the change before
   it: etl_csv 1.14×, json_events 1.07×, maps 1.06×, wordfreq 1.04×, sorting 1.01×,
   strings 0.97×.
3. **A slice's length.** No gain by itself. The checker took the length of a slice,
   handed to a function that keeps it, for a pointer into what the slice views, and
   refused programs over it. The next change needs the right answer.
4. **One-block Strings.** The bytes of a short String lie behind its handle, in
   one block. A String made to be added to starts with room for 31 bytes.
5. **One pass.** `string_split` finds its separators 64 bytes at a time and makes
   its Vec at its size. `string_join`, `string_concat` and `string_replace` make
   their answer at its size.
6. **A known empty string.** LLVM is told that an allocation is not null and
   where the shared empty string lies.
7. **Numbers in place.** No String is made of a number to be copied into another.
8. **Short compares.** Up to 16 bytes with two loads a side and no call.
9. **Exit drops.** What `main` still owns at its return, and whose release can only
   give memory back, is left to the process's end. The compiler decides from the
   finished module, and anything it cannot follow is released as before.
10. **Literal cells.** The compiler's symbol tables know a literal key by its
    address.
11. **Closure types.** One byte tells that a type is none.
12. **nwasm** compiles a function after 64 passes, not 256.

## What it costs

- `hash_join` takes 5 % more instructions: told that an allocation is not null, LLVM
  lays out its loop another way. Its time is no worse.
- `csv_table_pipeline` takes 2 % more instructions and 2.5 MiB more memory (huge pages
  under its table), and 8 to 14 % less time.
- A program is 5 to 9 KB larger.
- Compile time, taken in turns with main at 0a160d2e:

| Compiled | instructions | ms | peak RSS, MiB |
|---|--:|--:|--:|
| `real/hello.nu` | 3.55 M → 3.32 M | 2.8 → 3.1 | 8.7 → 11.4 |
| `real/wordfreq.nu` | 248 M → 227 M | 68.9 → 63.0 | 12.3 → 15.6 |
| `real/http_loop.nu` | 5.20 G → 4.57 G | 1371 → 1251 | 55.2 → 58.0 |
| `nurlc.nu` | 29.59 G → 26.08 G | 7543 → 6635 | 218.6 → 220.3 |

  The literal cells take 3 MB of every compile and 0.3 ms to touch. `nurlc` itself is
  0.8 MB larger. (`self` above grew by 12 MiB from the frozen baseline. Main had
  grown by 11 of them in the ten commits between.)

## The last three rounds

After the twelve, three more ideas of three different kinds, each measured on every
row ([table](ledger/13-last-rounds.md)). Each gained less than 2 % on the whole, and
none was taken. The eight rounds before them, 5 to 12 in the table above, had each
gained less than 1 % of the instructions on the whole too.

| Round | instructions: real | all 61 | time: real | all 61 | why it was not taken |
|---|--:|--:|--:|--:|---|
| 13. A split's Vec, handles and text in one block, freed as one | 1.042 | 1.007 | 1.035 | 1.004 | etl_log 1.42× in instructions and 1.25× in time, next to nothing elsewhere. One piece kept keeps the whole block: a program that holds one field of each of 200 000 lines goes from 12 to 134 MiB and from 30 to 124 ms. It needs a proof that no piece outlives the Vec |
| 14. `hash_string` eight bytes at a time, in place of FNV-1a | 1.031 | 1.005 | 1.010 | 0.996 | maps 1.12× in instructions and 0.89× in time. The processor hashes a key while it waits for the table's cache lines, so the saved work was free already. It would also change the order every map keyed by text is walked in |
| 15. The heap on huge pages | – | – | 1.036 | 1.008 | json_events 1.18×, sorting 1.10×, maps 1.07×, self 1.03×. Anyone can have it today with `GLIBC_TUNABLES=glibc.malloc.hugetlb=1`. From inside the process it takes growing the heap behind glibc's back, two megabytes at a time |

## What did not work

Kept with its numbers, so that nobody digs there twice.

| Idea | What it did | Why it stops there |
|---|---|---|
| A map's keys and values interleaved, one cache line for both | 90 ms against 91 ms (a C model of the table with a million keys) | the state bytes already send nearly every miss away, so a hit's second line is a small part |
| Huge pages for the regions of small blocks | json +7 % instructions; sorting and strings +15 % memory, strings 5 % slower | it raises libc's `mmap` threshold, so buffers that grow are copied where they were remapped |
| Huge pages for a buffer that is reallocated | strings and json 4 to 7 % slower | the end of a growing buffer is not written yet |
| `hash_string` walks to the NUL without a `strlen` first | maps +5 % instructions, +6 % time | the vector `strlen` is cheaper than a test for each byte |
| A rotation hash modulo 2⁶¹ − 1 | about 45 operations against 27 on the 43.7 M plain lookups of a self-compile | it pays only for its 11.4 M two-part keys |
| Composing `x = a·x + c` across unrolled steps | prefix_scan would go from 21 to 8 ms, as its wasm build does | clang 18 undoes the composed form. The wasm build uses a newer LLVM. Of the rows with such a step, only prefix_scan and bloom_filter wait for it |
| Both arms of packet_classifier computed, then selected | no change | LLVM folds it back into a select before one multiply |
| The compiler's symbol table as 32-byte records | −0.2 % instructions, time within noise | the entries were in cache |
| A `Vec<String>` drop specialised in the runtime by a weak symbol | etl_log 2.7 %, strings 0.6 % | too little for a second path through the drop code |
| The ownership check on a second core | at most 7 % of a self-compile's time | its answers feed code generation, and only the module writer could run beside it |
| Seeing through `__multi3` in wasm | already there | nwasm makes one wide multiply of it (`__m3_emit`) |
| Running a program that reads no input while compiling it | about 40× on 24 rows | refused: it measures nothing but the compiler, and no program that reads anything gains |

## Floors

Real rows: a C program for each (`real/floor/*.c`) that gives the same bytes with
one pass, no copy the answer does not need and a data structure made for this
input. Micro and wasm rows: the faster of the C and Rust peers in this directory,
native, by the same clock (nwasm needs 1.5 ms more to start). `self`: the source
read and cut into tokens, each name looked up, and a module of the size nurlc
writes put out (`real/floor/self.c`).

A floor is the best time of fourteen runs in two rounds, taken when the machine was
faster than when the rows were timed in turns. The two columns of ratios overstate the
distance by up to 20 %.

Rows still more than twice their floor, and why:

Shares are of the row's instructions under `callgrind`, or of its time where it
says so.

- **self, 81.2×.** The floor reads 8.9 MB, cuts it into tokens, looks each name
  up once and writes a module of the same size: 84 M instructions. `nurlc` takes
  25.7 G, and no place holds them: the hottest function has 6 %, the next eight 6
  to 2 %. They are the work of a compiler that keeps everything it knows as text
  under text keys and asks for it again: 15 M definitions and 31 M lookups in its
  symbol tables, 105 M `strlen`, 82 M small copies. Asking faster is what changes 10
  and 11 did (6 %). Asking less often means symbols that are numbers, a rewrite of
  the compiler's data model.
- **json_events, 5.1×.** The floor writes the document back as it
  reads it. The program asks for a tree: 1.8 M Strings and 1.6 M entries, 220 MB,
  and 45 % of its time is the kernel handing out and clearing those pages. Of the
  instructions, 39 % read the text, 35 % write it again, 5 % look keys up. A
  smaller tree needs keys that are shared between objects, which a `Dict` that owns
  its keys cannot have.
- **etl_csv, 5.9×.** The floor hashes no key and copies no field: its
  keys are numbers behind a fixed prefix. The program makes a String of each of 1.2 M
  fields and keeps two maps under them. 35 % is its own loop, 18 % the maps, 24 %
  fields copied, 9 % releases, 7 % decimal fractions read. The copies could be views
  of the file's text, which outlives them. The compiler can prove that today and does
  not act on it (see [what is left](#the-three-boldest-ideas-not-tried)).
- **etl_log, 4.8×.** The same: two calls of `string_split` make
  eighteen Strings of each of 400 000 lines (39 % of the instructions, 73 a piece),
  29 % releases them, and four of the eighteen are read.
- **maps, 6.0×.** The floor knows that its keys are 24-bit numbers and uses
  arrays. A map that must take any key cannot: 53 % is the program's loop with the
  probes inlined in it, 15 % the B-tree, 12 % keys built as text, 11 % growth. Most
  of the time is cache misses on tables of 10 to 30 MB. Interleaving keys and values
  and a faster hash were tried and gave nothing (above).
- **strings, 3.4×.** The floor makes only the text that is printed and
  takes the lengths of the rest from digit counts. The program builds, cuts, trims
  and joins what it then only measures, and releases 4.2 M blocks. That is what it
  was written to do.
- **wordfreq, 2.7×.** 78 % is the program's own loop: a byte read,
  lower-cased, tested and pushed, then a probe in the map. The floor folds case eight
  bytes at a time, which a compiler does not find in a loop that also decides where a
  word ends.
- **pipeline, 2.0×.** The floor fuses the stages into one loop each.
  Here 55 % of the instructions are the stages' closures, 9 M calls through a
  pointer. LLVM inlines the adaptors and not what they were given.
- **wasm/x25519, 2.3×.** The peer is native code with a 128-bit
  multiply. The same module takes `wasmtime` 40.0.0 231 ms and nwasm 86.

## How it is measured

`bench/ledger.py`; both sides get the sources, inputs and flags of the tree the
script lies in, and the outputs must match. (All but `self`'s: a compiler's output
is the module it writes, and these compilers write better ones. That each compiles
itself to itself is the bootstrap's fixed point.)

- Machine: 4 virtual cores of an Intel Sapphire Rapids at 2.1 GHz (about 3 GHz when
  busy), 15 GiB, Linux 6.18, glibc 2.39, transparent huge pages on `madvise`, no
  hardware counters.
- Compilers: clang 18.1.3, rustc 1.100.1, zig 0.17.1 for the wasm modules.
- Flags: `clang -O2 -flto=thin`, linked with `-O2 -flto=thin -Wl,-plugin-opt,O3
  -Wl,-plugin-opt,-align-all-functions=6`.
- Instructions: DynamoRIO's `inscount`, all threads. Two runs agree to 1 in 10⁵.
  http_loop's depend on how its threads meet and vary by about 1 %.
- Time: in the first two tables the least of fifteen runs of each side, taken in
  turns (`ledger.py turns`), because the machine's speed drifts by up to 10 % in an
  hour. A difference under 3 % is not one. In the tables of single changes the least
  of seven, one side after the other: there the instructions tell.
- Allocations: calls to `malloc`, `calloc` and `realloc` with the small-block cache
  off (`NURL_ALLOC_CACHE=0`), so a block the program asks for is one.
- Inputs: `real/gen_data.py`, seeded: a log of 58 MB, a CSV file of 22 MB, a JSON
  document of 18 MB, a text of 26 MB.
- `self` is `nurlc` compiling the baseline's `compiler/nurlc.nu` (8.9 MB).


## The three boldest ideas not tried

1. **A String that is a view while its source lives.** The ownership engine proves
   for every binding what it views and which of the two ends first. A field cut
   from a line, a key looked up once, a piece of a split: where the source outlives
   the copy and neither is changed, the copy need not be made. It would take the
   copies and releases out of etl_log and etl_csv, about half of what they do. Round 13
   is the least of it, a split whose pieces die with their Vec: 1.42× on etl_log.
2. **A comparison that is an order on a number.** A closure given to a sort is often
   a field of a record, or two of them. Proved to be one, the sort can be a radix
   sort, over vectors, on several cores.
3. **Names as numbers in the compiler, and a function a core.** `nurlc` asks 46 M
   questions of tables keyed by text. With names interned where they are read, a
   question is an index, and what a function's body needs of the module is a value
   that other threads can read while they compile other bodies.
