// The DEFLATE encoder at every level, and the decoder on what it writes: texts
// of several kinds and lengths about the places where the parsers change over
// (a word, a KiB, a part of 4 KiB, the 32 KiB of a window, the 60 KiB from
// which the input is looked at in place), with and without a window before
// them. The sizes are the golden: a change of the parser shows here.
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/deflate.nu`

@ next inout u64 state → i {
    = state + * state 6364136223846793005 1442695040888963407
    ^ # i >> state 33
}

// kind 0: words, 1: random bytes, 2: one byte, 3: a short period with slips,
// 4: runs of zeros between numbers, 5: records that change slowly, 6: runs of
// four bytes, as in a drawing
@ text i kind i n → ( Vec u ) {
    : ( Vec u ) v ( vec_with_cap [u] + n 64 )
    : ~ u64 state # u64 + 7 * kind 1000
    : s words `the quick brown fox jumps over a lazy dog and then sleeps under some old tree `
    ~ < ( vec_len [u] v ) n {
        : i r ( next state )
        ? == kind 0 {
            : i from % r 70
            : i len + 2 % >> r 8 7
            ( bytes_extend_slice v ( slice_window [u] ( slice_of_str words ) from len ) )
        } {
            ? == kind 1 { ( vec_push [u] v # u & r 255 ) } {
                ? == kind 2 { ( vec_push [u] v # u 97 ) } {
                    ? == kind 3 { ( vec_push [u] v # u ? == % r 97 0 & r 255 + 40 % ( vec_len [u] v ) 13 ) } {
                        ? == kind 4 {
                            : ~ i k % r 40
                            ~ > k 0 { ( vec_push [u] v # u 0 ) = k - k 1 }
                            ( vec_push [u] v # u & >> r 9 255 )
                        } {
                            ? == kind 5 {
                                ( bytes_extend_str v `{"id":` )
                                ( bytes_push_int v + 100000 ( vec_len [u] v ) )
                                ( bytes_extend_str v ? == & r 3 0 `,"level":"error"}` `,"level":"info"}` )
                            } {
                                : ~ i k + 1 % >> r 2 400
                                ~ > k 0 { ( vec_push [u] v # u * 60 & r 3 ) = k - k 1 }
                            }
                        }
                    }
                }
            }
        }
    }
    ( vec_truncate [u] v n )
    ^ v
}

@ same ( Vec u ) a ( Vec u ) b → b {
    ^ ( slice_bytes_eq ( slice_from_vec [u] a ) ( slice_from_vec [u] b ) )
}

@ main → i {
    : [i sizes [i | 0 1 3 7 8 9 40 1023 1024 1100 4095 4096 4097 40000 66000 140000]
    : ~ i level 0
    ~ < level 10 {
        : ~ i kind 0
        ~ < kind 6 {
            : ~ i total 0
            : ~ i k 0
            ~ < k . sizes length {
                : ( Vec u ) plain ( text kind . sizes k )
                : ( Vec u ) z ( deflate_at plain level )
                = total + total ( vec_len [u] z )
                ?? ( inflate z ) {
                    T back → { ? ! ( same back plain ) { ( nurl_println `WRONG` ) } {} }
                    F e → ( nurl_println ( deflate_err_name e ) )
                }
                = k + k 1
            }
            ( nurl_print_int total )
            ( nurl_print ? == kind 5 `\n` ` ` )
            = kind + kind 1
        }
        = level + level 1
    }
    // Runs that go on to the end, where a match is cut short.
    : ~ u64 lengths 5
    : ~ i n 0
    ~ < n 300 {
        : ( Vec u ) plain ( text 6 % ( next lengths ) 20000 )
        ?? ( inflate ( deflate_at plain + 1 % n 9 ) ) {
            T back → { ? ! ( same back plain ) { ( nurl_println `WRONG in runs` ) } {} }
            F e → ( nurl_println ( deflate_err_name e ) )
        }
        = n + n 1
    }
    // A stream of messages, each with what went before as its window.
    : ( Vec u ) there ( vec_new [u] )
    : ( Vec u ) here ( vec_new [u] )
    : ~ i k 0
    ~ < k 40 {
        : ( Vec u ) message ( text % k 6 * k * k 37 )
        : ( Vec u ) z ( deflate_block_dict here message )
        ?? ( inflate_stream there z 0 ) {
            T back → { ? ! ( same back message ) { ( nurl_println `WRONG in a stream` ) } {} }
            F e → ( nurl_println ( deflate_err_name e ) )
        }
        ( bytes_extend_bytes here message )
        : i n ( vec_len [u] here )
        ? > n 32768 {
            : ( Vec u ) last ( slice_to_vec [u] ( slice_window [u] ( slice_from_vec [u] here ) - n 32768 32768 ) )
            ( vec_clear [u] here )
            ( bytes_extend_bytes here last )
        } {}
        ? ! ( same here there ) { ( nurl_println `windows differ` ) } {}
        = k + k 1
    }
    // Random bytes: as many tokens as there can be, and a block that is nearly
    // full where the fast parser comes to the last bytes.
    : ( Vec u ) noise ( text 1 65600 )
    = k 65600
    ~ > k 65500 {
        ( vec_truncate [u] noise k )
        ?? ( inflate ( deflate_at noise 1 ) ) {
            T back → { ? ! ( same back noise ) { ( nurl_println `WRONG in noise` ) } {} }
            F e → ( nurl_println ( deflate_err_name e ) )
        }
        = k - k 7
    }
    // A limit a little below what the stream holds, wherever the decoder's
    // chunks happen to end; with other bytes behind the stream.
    : ( Vec u ) limited ( text 1 50000 )
    ~ < ( vec_len [u] limited ) 108000 { ( vec_push [u] limited # u ? == 0 % ( vec_len [u] limited ) 1499 66 65 ) }
    = k 108000
    ~ > k 106300 {
        ( vec_truncate [u] limited k )
        : ( Vec u ) z ( deflate limited )
        : i ends ( vec_len [u] z )
        ( bytes_extend_str z `and what comes after the stream` )
        ?? ( inflate_prefix_max z 0 - k 1 ) {
            T _ → ( nurl_println `past the limit` )
            F e → { ? == 0 ( nurl_str_eq ( deflate_err_name e ) ( deflate_err_name @ DeflateErr { DeflateLimit } ) ) { ( nurl_println ( deflate_err_name e ) ) } {} }
        }
        ?? ( inflate_prefix_max z 0 k ) {
            T whole → { ? | ! ( same . whole bytes limited ) != . whole consumed ends { ( nurl_println `WRONG at the limit` ) } {} }
            F e → ( nurl_println ( deflate_err_name e ) )
        }
        = k - k 19
    }
    // A level past the last one is the last one.
    : ( Vec u ) prose ( text 0 40000 )
    ? ! ( same ( deflate_at prose 9 ) ( deflate_at prose 30 ) ) { ( nurl_println `level 30 is not level 9` ) } {}
    // A damaged stream: an error or other bytes, never more than asked for.
    : ( Vec u ) plain ( text 0 70000 )
    : ( Vec u ) z ( deflate plain )
    : ~ u64 state 11
    : ~ i refused 0
    = k 0
    ~ < k 300 {
        : ( Vec u ) bad ( vec_clone [u] z )
        : i r ( next state )
        : i at % r ( vec_len [u] bad )
        ( vec_put [u] bad at # u ^^ # i ( vec_at [u] bad at ) << 1 & >> r 20 7 )
        ?? ( inflate_max bad 80000 ) {
            T back → { ? > ( vec_len [u] back ) 80000 { ( nurl_println `too long` ) } {} }
            F _ → = refused + refused 1
        }
        = k + k 1
    }
    ( nurl_print `refused ` )
    ( nurl_println_int refused )
    ^ 0
}
