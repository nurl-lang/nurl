// packages/redis/tests/resp_test.nu — pure unit tests for the RESP codec.
// No server required. Build and run:
//   cd packages/redis
//   NURL_STDLIB=<repo-root> ../../build/nurlc tests/resp_test.nu > /tmp/t.ll
//   clang /tmp/t.ll <repo-root>/stdlib/runtime.o -o /tmp/resp_test && /tmp/resp_test

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `src/resp.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`

: ~ i g_fail 0

@ __ok s name b cond → v {
    ? cond { ( nurl_print `ok   ` ) } { ( nurl_print `FAIL ` ) = g_fail + g_fail 1 }
    ( nurl_print name ) ( nurl_print `\n` )
}

// Build a ( Vec u ) byte buffer from a raw string (NUL-safe for our ASCII
// test vectors, which contain none).
@ __buf s raw → ( Vec u ) {
    : ( Slice u ) raw_v ( slice_of_str raw )
    : i n ( nurl_str_len raw )
    : ( Vec u ) v ( vec_new [u] )
    : ~ i k 0
    ~ < k n { ( vec_push [u] v # u ( slice_byte raw_v k ) ) = k + k 1 }
    ^ v
}

@ __args2 s a s b → ( Vec String ) {
    : ( Vec String ) v ( vec_new [String] )
    ( vec_push [String] v ( string_from a ) )
    ( vec_push [String] v ( string_from b ) )
    ^ v
}

// Compare a ( Vec u ) against an expected raw string.
@ __bytes_eq ( Vec u ) v s raw → b {
    : ( Slice u ) raw_v ( slice_of_str raw )
    : i n ( nurl_str_len raw )
    ? != ( vec_len [u] v ) n { ^ F } {}
    : ~ i k 0
    : ~ b ok T
    ~ < k n {
        ? != ?? ( vec_get [u] v k ) { T x → # i x F _ → -1 } ( slice_byte raw_v k ) { = ok F } {}
        = k + k 1
    }
    ^ ok
}

// The reply `raw` coming in `step` bytes at a time: resp_scan calls it whole at
// its last byte and not before, as resp_parse does.
@ __scan_agrees s raw i step → b {
    : ( Vec u ) all ( __buf raw )
    : ( Vec u ) got ( vec_new [u] )
    : ~ RespScan at ( resp_scan_new 0 )
    : ~ b ok T
    : ~ i k 0
    ~ < k ( vec_len [u] all ) {
        ( vec_push [u] got ( vec_at [u] all k ) )
        = k + k 1
        ? | == 0 % k step == k ( vec_len [u] all ) {
            ? != ( resp_scan at got ) . ( resp_parse got 0 ) status { = ok F } {}
        } {}
    }
    ^ & ok & == ( resp_scan at got ) 0 == . at at ( vec_len [u] all )
}

// Neither the scan nor the parse takes `raw` for a reply, whole or begun.
@ __refused s raw → b {
    : ( Vec u ) buf ( __buf raw )
    : ~ RespScan at ( resp_scan_new 0 )
    ^ & == ( resp_scan at buf ) 2 == . ( resp_parse buf 0 ) status 2
}

// The integer that the reply `raw` is.
@ __int_of s raw → i {
    : RespParse p ( resp_parse ( __buf raw ) 0 )
    ^ ? == . p status 0 ( resp_node_int . p reply ( resp_reply_root . p reply ) ) 0
}

@ main → i {
    // ── encode: SET foo bar ──
    : ( Vec String ) cmd ( __args2 `GET` `foo` )
    : ( Vec u ) enc ( resp_encode cmd )
    ( __ok `encode GET foo` ( __bytes_eq enc `*2\r\n$3\r\nGET\r\n$3\r\nfoo\r\n` ) )

    // ── simple string +OK ──
    : ( Vec u ) b1 ( __buf `+OK\r\n` )
    : RespParse p1 ( resp_parse b1 0 )
    ( __ok `+OK status ok` == . p1 status 0 )
    ( __ok `+OK consumed 5` == . p1 consumed 5 )
    : i r1 ( resp_reply_root . p1 reply )
    ( __ok `+OK kind str` == ( resp_node_kind . p1 reply r1 ) 2 )
    ( __ok `+OK text` != 0 ( nurl_str_eq ( resp_node_str . p1 reply r1 ) `OK` ) )

    // ── error -ERR foo ──
    : ( Vec u ) b2 ( __buf `-ERR bad\r\n` )
    : RespParse p2 ( resp_parse b2 0 )
    : i r2 ( resp_reply_root . p2 reply )
    ( __ok `-ERR kind err` == ( resp_node_kind . p2 reply r2 ) 3 )
    ( __ok `-ERR text` != 0 ( nurl_str_eq ( resp_node_str . p2 reply r2 ) `ERR bad` ) )

    // ── integer :1000 ──
    : ( Vec u ) b3 ( __buf `:1000\r\n` )
    : RespParse p3 ( resp_parse b3 0 )
    : i r3 ( resp_reply_root . p3 reply )
    ( __ok `:1000 kind int` == ( resp_node_kind . p3 reply r3 ) 1 )
    ( __ok `:1000 value` == ( resp_node_int . p3 reply r3 ) 1000 )

    // ── negative integer :-5 ──
    : ( Vec u ) b3b ( __buf `:-5\r\n` )
    : RespParse p3b ( resp_parse b3b 0 )
    ( __ok `:-5 value` == ( resp_node_int . p3b reply ( resp_reply_root . p3b reply ) ) -5 )

    // ── bulk string $5 hello ──
    : ( Vec u ) b4 ( __buf `$5\r\nhello\r\n` )
    : RespParse p4 ( resp_parse b4 0 )
    : i r4 ( resp_reply_root . p4 reply )
    ( __ok `$5 kind str` == ( resp_node_kind . p4 reply r4 ) 2 )
    ( __ok `$5 text` != 0 ( nurl_str_eq ( resp_node_str . p4 reply r4 ) `hello` ) )
    ( __ok `$5 consumed 11` == . p4 consumed 11 )

    // ── nil bulk $-1 ──
    : ( Vec u ) b5 ( __buf `$-1\r\n` )
    : RespParse p5 ( resp_parse b5 0 )
    ( __ok `$-1 is nil` ( resp_node_is_nil . p5 reply ( resp_reply_root . p5 reply ) ) )

    // ── empty bulk $0 ──
    : ( Vec u ) b5b ( __buf `$0\r\n\r\n` )
    : RespParse p5b ( resp_parse b5b 0 )
    ( __ok `$0 kind str` == ( resp_node_kind . p5b reply ( resp_reply_root . p5b reply ) ) 2 )
    ( __ok `$0 empty text` != 0 ( nurl_str_eq ( resp_node_str . p5b reply ( resp_reply_root . p5b reply ) ) `` ) )

    // ── array of two bulks *2 foo bar ──
    : ( Vec u ) b6 ( __buf `*2\r\n$3\r\nfoo\r\n$3\r\nbar\r\n` )
    : RespParse p6 ( resp_parse b6 0 )
    : i r6 ( resp_reply_root . p6 reply )
    ( __ok `*2 kind arr` == ( resp_node_kind . p6 reply r6 ) 4 )
    ( __ok `*2 len 2` == ( resp_node_arr_len . p6 reply r6 ) 2 )
    ( __ok `*2 [0] foo` != 0 ( nurl_str_eq ( resp_node_str . p6 reply ( resp_node_arr_at . p6 reply r6 0 ) ) `foo` ) )
    ( __ok `*2 [1] bar` != 0 ( nurl_str_eq ( resp_node_str . p6 reply ( resp_node_arr_at . p6 reply r6 1 ) ) `bar` ) )

    // ── nested array: *2 :1 *2 $1 a $1 b ──
    : ( Vec u ) b7 ( __buf `*2\r\n:1\r\n*2\r\n$1\r\na\r\n$1\r\nb\r\n` )
    : RespParse p7 ( resp_parse b7 0 )
    : i r7 ( resp_reply_root . p7 reply )
    ( __ok `nested len 2` == ( resp_node_arr_len . p7 reply r7 ) 2 )
    : i n7a ( resp_node_arr_at . p7 reply r7 0 )
    : i n7b ( resp_node_arr_at . p7 reply r7 1 )
    ( __ok `nested [0] int` == ( resp_node_int . p7 reply n7a ) 1 )
    ( __ok `nested [1] arr` == ( resp_node_kind . p7 reply n7b ) 4 )
    ( __ok `nested [1][1] b` != 0 ( nurl_str_eq ( resp_node_str . p7 reply ( resp_node_arr_at . p7 reply n7b 1 ) ) `b` ) )

    // ── incomplete: bulk header without the data yet ──
    : ( Vec u ) b8 ( __buf `$5\r\nhel` )
    : RespParse p8 ( resp_parse b8 0 )
    ( __ok `incomplete bulk` == . p8 status 1 )

    // ── incomplete: array missing its second element ──
    : ( Vec u ) b9 ( __buf `*2\r\n$3\r\nfoo\r\n` )
    : RespParse p9 ( resp_parse b9 0 )
    ( __ok `incomplete arr` == . p9 status 1 )

    // ── a reply in pieces ──
    : s mixed `*5\r\n:12\r\n*3\r\n+a line\r\n$-1\r\n*0\r\n$4\r\n\r\nxy\r\n*-1\r\n-ERR no\r\n`
    : ~ b agree T
    : ~ i step 1
    ~ < step 12 { ? ( __scan_agrees mixed step ) {} { = agree F } = step + step 1 }
    ( __ok `scan: whole when it can be parsed` agree )
    : ~ RespScan bad ( resp_scan_new 0 )
    ( __ok `scan: no reply` == ( resp_scan bad ( __buf `*2\r\n:1\r\n?2\r\n` ) ) 2 )
    // two replies: the scan stops behind the first
    : ~ RespScan two ( resp_scan_new 0 )
    ( __ok `scan: one reply of two` & == ( resp_scan two ( __buf `*1\r\n:1\r\n+OK\r\n` ) ) 0 == . two at 8 )

    // ── what a length and an integer may be ──
    // (a length near the largest integer took the scan to a place before the
    // buffer, from where it looked for the end of a line for ever)
    : ~ RespScan far ( resp_scan_new 0 )
    : ( Vec u ) far_buf ( __buf `*2\r\n$9223372036854775806\r\n:1\r\n` )
    ( __ok `the longest length: more to come` & == ( resp_scan far far_buf ) 1 == . ( resp_parse far_buf 0 ) status 1 )
    // (as many elements as can be counted, and one more)
    : ~ RespScan most ( resp_scan_new 0 )
    ( __ok `the largest array: more to come` == ( resp_scan most ( __buf `*9223372036854775807\r\n` ) ) 1 )
    : ~ RespScan many ( resp_scan_new 0 )
    ( __ok `more elements than can be counted` == ( resp_scan many ( __buf `*2\r\n*9223372036854775807\r\n` ) ) 2 )
    ( __ok `a length past the integers` ( __refused `$9223372036854775808\r\n` ) )
    ( __ok `a count past the integers` ( __refused `*99999999999999999999\r\n` ) )
    ( __ok `a length below -1` & ( __refused `$-2\r\n` ) ( __refused `*-9\r\n` ) )
    ( __ok `a length that is no number` & & ( __refused `$5x\r\nhello\r\n` ) ( __refused `$\r\n` ) ( __refused `*-\r\n` ) )
    ( __ok `an integer that is none` & ( __refused `:\r\n` ) ( __refused `:1 2\r\n` ) )
    ( __ok `the least and the largest integer` & == ( __int_of `:-9223372036854775808\r\n` ) - -9223372036854775807 1 == ( __int_of `:9223372036854775807\r\n` ) 9223372036854775807 )
    ( __ok `an integer with a plus` == ( __int_of `:+7\r\n` ) 7 )

    // ── nested deeper than a stack goes ──
    : ( Vec u ) deep ( vec_new [u] )
    : ~ i d 0
    ~ < d 1000000 { ( bytes_extend_str deep `*1\r\n` ) = d + d 1 }
    ( bytes_extend_str deep `:7\r\n` )
    : RespParse pd ( resp_parse deep 0 )
    : ~ i at ( resp_reply_root . pd reply )
    : ~ i levels 0
    ~ == ( resp_node_kind . pd reply at ) 4 { = at ( resp_node_arr_at . pd reply at 0 ) = levels + levels 1 }
    ( __ok `a million arrays, one in the other` & & == . pd status 0 == levels 1000000 == ( resp_node_int . pd reply at ) 7 )

    // ── a reply behind another ──
    : ( Vec u ) pair ( __buf `+OK\r\n*2\r\n*1\r\n:1\r\n*2\r\n:2\r\n:3\r\n:9\r\n` )
    : RespParse pp ( resp_parse pair 5 )
    : RedisReply rp . pp reply
    : i inner ( resp_node_arr_at rp ( resp_reply_root rp ) 1 )
    ( __ok `consumed counts from the start` == . pp consumed 24 )
    ( __ok `elements of a second array` & & == ( resp_node_arr_len rp inner ) 2 == ( resp_node_int rp ( resp_node_arr_at rp inner 0 ) ) 2 == ( resp_node_int rp ( resp_node_arr_at rp inner 1 ) ) 3 )
    ( __ok `no element outside` & & == ( resp_node_arr_at rp inner 2 ) -1 == ( resp_node_arr_at rp inner -1 ) -1 == ( resp_node_arr_at rp ( resp_node_arr_at rp inner 0 ) 0 ) -1 )

    ? == g_fail 0 { ( nurl_print `\nALL PASS\n` ) ^ 0 } { ( nurl_print `\nFAILED\n` ) ^ 1 }
}
