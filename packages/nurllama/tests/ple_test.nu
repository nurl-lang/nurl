// ple.nu: the rows a reader thread brings are the ones the hash picks, read
// one by one — from the start of a sequence and from the middle of one, in
// whole chunks and a short last one, with chunks passed over, and with the
// reader dropped at any point of its work. The table is a small GGUF whose
// every row says its own number.
$ `src/ple.nu`
$ `stdlib/core/string.nu`
$ `stdlib/ext/env.nu`
$ `deps/gguf/src/dequant.nu`
$ `deps/gguf/src/write.nu`

: i ROWS 5000
: i RB 136  // a row of 128 elements, Q8_0

@ __rnd inout i st i n → i {
    = st % + * st 1103515245 12345 2147483648
    ^ % / st 7 n
}

// Row r: its number over and over (a valid Q8_0 block's scale is 1.0).
@ __table → ( Vec u ) {
    : ~ ( Vec u ) t ( vec_with_cap [u] * ROWS RB )
    : ~ i r 0
    ~ < r ROWS {
        : ~ i b 0
        ~ < b 4 {
            ( vec_push [u] t # u 0 ) ( vec_push [u] t # u 60 )
            : ~ i k 0
            ~ < k 32 { ( vec_push [u] t # u & ? == % k 2 0 r / r 256 255 ) = k + k 1 }
            = b + b 1
        }
        = r + r 1
    }
    ^ t
}

@ __hash → PleHash {
    : ~ PleHash h ( ple_hash0 )
    = . h ng 3
    = . h hpg 8
    = . h eos 9
    ( vec_push [i] . h mul 23703573157769 ) ( vec_push [i] . h mul 20109073645365 ) ( vec_push [i] . h mul 8052911324071 )
    : ~ i k 0
    ~ < k 16 { ( vec_push [i] . h off * k 300 ) ( vec_push [i] . h vs + 280 k ) = k + k 1 }
    ^ h
}

@ __row_is ( Vec u ) raw i at i r → b {
    ? > + at RB ( vec_len [u] raw ) { ^ F } {}
    ^ & == # i ( vec_at [u] raw + at 2 ) & r 255 == # i ( vec_at [u] raw + at 3 ) / r 256
}

// The hash as qwen4exp's reference has it, a gram and a head at a time.
@ __want PleHash h ( Vec i ) toks i pos i head → i {
    : i n + 2 / head . h hpg
    : ~ i x 0
    : ~ b cut F
    : ~ i j 0
    ~ < j n {
        : ~ i t . h eos
        ? & ! cut >= - pos j 0 { = t ( vec_at [i] toks - pos j ) } {}
        ? & > j 0 == t . h eos { = cut T } {}
        : i y * t ( vec_at [i] . h mul j )
        = x ? == j 0 y ^^ x y
        = j + j 1
    }
    ^ + % x ( vec_at [i] . h vs head ) ( vec_at [i] . h off head )
}

@ __same ( Vec u ) a ( Vec u ) b2 → b {
    ? != ( vec_len [u] a ) ( vec_len [u] b2 ) { ^ F } {}
    : ~ i k 0
    ~ < k ( vec_len [u] a ) { ? != ( vec_at [u] a k ) ( vec_at [u] b2 k ) { ^ F } {} = k + k 1 }
    ^ T
}

@ main → i {
    : String path ( string_from ( nurl_argv 1 ) )
    : GgufW w ?? ( gw_new 32 ) { T w2 → w2 F _ → { ^ 2 } }
    ( gw_kv_str w `general.architecture` `selftest` )
    ?? ( gw_tensor w `rows` 8 2 128 ROWS 1 1 ( __table ) ) { T _ → {} F e → { ( nurl_println ( string_data e ) ) ^ 2 } }
    ?? ( gw_write w ( string_data path ) ) { T _ → {} F e → { ( nurl_println ( string_data e ) ) ^ 2 } }
    : Gguf gg ?? ( gguf_open ( string_data path ) ) { T g → g F e → { ( nurl_println ( string_data e ) ) ^ 2 } }
    : PleHash h ( __hash )
    : ~ i bad 0
    : ~ i runs 0
    : ~ i st 4711
    // tokens with an end of text here and there (the gram is cut)
    : ( Vec i ) toks ( vec_new [i] )
    : ~ i k 0
    ~ < k 3000 { ( vec_push [i] toks ? == ( __rnd st 12 ) 0 9 ( __rnd st 250000 ) ) = k + k 1 }
    // the hash, against the reference's form
    : ( Vec i ) ids ( ple_row_ids h toks 0 3000 )
    ? != ( vec_len [i] ids ) 48000 { = bad + bad 1 } {}
    = k 0
    ~ < k 48000 { ? != ( vec_at [i] ids k ) ( __want h toks / k 16 % k 16 ) { = bad + bad 1 } {} = k + k 1 }
    ? > bad 0 { ( nurl_print `the hash: rows wrong: ` ) ( nurl_print ( nurl_str_int bad ) ) ( nurl_print `\n` ) } {}
    // a reader's chunks
    : ~ i r 0
    ~ < r 200 {
        : i chunk + 1 ( __rnd st 300 )
        : i at ? < r 20 0 ( __rnd st 2000 )
        : i n + 1 ( __rnd st - 3000 at )
        : ~ PleReader rd ( ple_reader gg 0 h toks at n chunk RB )
        // (dropped after `stop` chunks; now and then one is passed over)
        : i stop ? < % r 4 3 1000000 ( __rnd st 4 )
        : ~ i c 0
        : ~ i took 0
        : ~ i given 0
        ~ & < c n < took stop {
            : i m ? < - n c chunk - n c chunk
            ? & == % r 5 0 == ( __rnd st 3 ) 0 {} {
                ?? ( ple_take rd + at c ) {
                    T raw → {
                        = given + given 1
                        ? != ( vec_len [u] raw ) * * m 16 RB { = bad + bad 1 } {}
                        : ~ i q 0
                        ~ < q * m 16 { ? ( __row_is raw * q RB ( vec_at [i] ids + * + at c 16 q ) ) {} { = bad + bad 1 } = q + q 1 }
                    }
                    F → { = bad + bad 1 }
                }
            }
            = c + c m
            = took + took 1
        }
        // past its range, or at a position already given, nothing comes
        ? == stop 1000000 { ?? ( ple_take rd + at n ) { T _ → { = bad + bad 1 } F → {} } } {}
        ?? ( ple_take rd at ) { T _ → { ? > given 0 { = bad + bad 1 } {} } F → {} }
        = runs + runs 1
        = r + r 1
    }
    // a row outside the table is zeros, and the host's decoder agrees with
    // the range one
    : ( Vec i ) odd ( vec_new [i] )
    ( vec_push [i] odd 7 ) ( vec_push [i] odd ROWS ) ( vec_push [i] odd -1 ) ( vec_push [i] odd 4999 )
    : ( Vec u ) raw ( ple_gather gg 0 odd RB )
    ? & & == ( vec_len [u] raw ) * 4 RB ( __row_is raw 0 7 ) ( __row_is raw * 3 RB 4999 ) {} { = bad + bad 1 }
    = k RB
    ~ < k * 3 RB { ? != # i ( vec_at [u] raw k ) 0 { = bad + bad 1 } {} = k + k 1 }
    ?? ( gguf_dequant_bytes 8 ( slice_window [u] ( slice_from_vec [u] raw ) * 3 RB RB ) ) {
        T a → { ?? ( gguf_dequant_range gg 0 * 4999 128 128 ) { T b2 → { ? & == ( vec_len [u] a ) 512 ( __same a b2 ) {} { = bad + bad 1 } } F _ → { = bad + bad 1 } } }
        F _ → { = bad + bad 1 }
    }
    ?? ( gguf_dequant_bytes 8 ( slice_window [u] ( slice_from_vec [u] raw ) 0 35 ) ) { T _ → { = bad + bad 1 } F _ → {} }
    ?? ( gguf_dequant_bytes 99 ( slice_from_vec [u] raw ) ) { T _ → { = bad + bad 1 } F _ → {} }
    ( nurl_print ? == bad 0 `PASS ` `FAIL ` ) ( nurl_print ( nurl_str_int runs ) ) ( nurl_print ` readers, ` ) ( nurl_print ( nurl_str_int bad ) ) ( nurl_print ` wrong\n` )
    ^ ? == bad 0 0 1
}
