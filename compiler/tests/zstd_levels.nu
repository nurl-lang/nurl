// The zstd encoder at each level and the decoder on what it makes: texts of
// words, runs, repeats a long way back, bytes that do not compress and lengths
// about where a header or a block changes its shape. The sizes and hashes in
// the golden are the same on every machine, with and without wide registers;
// tools/zstd_gate.sh has the reference's word on the frames themselves.
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/zstd.nu`

@ next inout u64 state → i {
    = state + * state 6364136223846793005 1442695040888963407
    ^ # i >> state 33
}

// `n` bytes: words of a small vocabulary, now and then a run, a piece from
// before or noise.
@ some inout u64 state i n → ( Vec u ) {
    : ( Vec u ) v ( vec_new [u] )
    ~ < ( vec_len [u] v ) n {
        : i r ( next state )
        : i kind & r 63
        : i long + 1 % >> r 6 60
        : i before ( vec_len [u] v )
        : ~ i k 0
        ~ < k long {
            ( vec_push [u] v ? == kind 0 # u 7
            ? & < kind 8 > before 100 ( vec_at [u] v - + before k % >> r 12 before )
            ? < kind 10 # u ( next state )
            # u + 97 % * + % >> r 20 40 3 + k 5 23 )
            = k ? & >= kind 10 == k % >> r 20 9 long + k 1
        }
        ? >= kind 10 { ( vec_push [u] v # u 32 ) } {}
    }
    ( vec_truncate [u] v n )
    ^ v
}

// `n` bytes in pieces: a run, a short pattern, one from before, noise.
@ pieces inout u64 state i n → ( Vec u ) {
    : ( Vec u ) v ( vec_new [u] )
    ~ < ( vec_len [u] v ) n {
        : i r ( next state )
        : i kind % r 7
        : i long + 1 % ( next state ) ? == % >> r 4 5 0 90000 400
        : i before ( vec_len [u] v )
        : i period + 1 % ( next state ) 12
        : i back ? > before 0 + 1 % ( next state ) ? < before 9000 before 9000 0
        : ~ i k 0
        ~ & < k long < + before k n {
            ( vec_push [u] v ? | < kind 4 == before 0 # u + 97 % * + % r 9 1 % k period 23
            ? < kind 6 ( vec_at [u] v - + before k back ) # u ( next state ) )
            = k + k 1
        }
    }
    ^ v
}

// `n` bytes of noise and short matches near by, thousands to a block, and once
// in each a long match from 128 KiB back or more, behind 130 bytes of noise or
// more: its codes are rare in all three tables, so they take the most bits.
@ rare inout u64 state i n → ( Vec u ) {
    : ( Vec u ) v ( vec_new [u] )
    : ~ i far 140000
    ~ < ( vec_len [u] v ) n {
        : i at ( vec_len [u] v )
        : b long >= at far
        : ~ i k ? long + 130 % ( next state ) 120 ? < at 132000 400 + 1 % ( next state ) 8
        ~ > k 0 { ( vec_push [u] v # u ( next state ) ) = k - k 1 }
        : i back ? long + 131080 % ( next state ) 900 + 25 % ( next state ) 3900
        = k ? long + 135 % ( next state ) 110 ? < at 132000 0 + 8 % ( next state ) 16
        ~ > k 0 { ( vec_push [u] v ( vec_at [u] v - ( vec_len [u] v ) back ) ) = k - k 1 }
        ? long { = far + at 110000 } {}
    }
    ( vec_truncate [u] v n )
    ^ v
}

@ through ( Vec u ) v i level → v {
    : ( Vec u ) z ( zstd_encode_at v level )
    ( nurl_print_int ( vec_len [u] v ) )
    ( nurl_print ` at ` )
    ( nurl_print_int level )
    ( nurl_print `: ` )
    ( nurl_print_int ( vec_len [u] z ) )
    ( nurl_print ` ` )
    ( nurl_print_int & ( xxh64 z ) 0xFFFFFFFF )
    : b back ?? ( zstd_decode z ) { T b → ( slice_bytes_eq ( slice_from_vec [u] b ) ( slice_from_vec [u] v ) ) F _ → F }
    ( nurl_println ? back `` ` DIFFERS` )
}

@ main → i {
    : ~ u64 state 5
    : [i sizes [i | 0 1 5 63 255 256 1023 1024 5000 65791 65792 131072 131073 300000]
    : ~ i k 0
    ~ < k . sizes length {
        : ( Vec u ) v ( some state . sizes k )
        ( through v 1 )
        ( through v 3 )
        ( through v 6 )
        ? < . sizes k 6000 { ( through v 13 ) ( through v 19 ) } {}
        = k + k 1
    }
    : ( Vec u ) same ( vec_zeroed [u] 200000 )
    ( through same 3 )
    ( through same 5 )
    : ( Vec u ) noise ( vec_new [u] )
    = k 0
    ~ < k 140000 { ( vec_push [u] noise # u ( next state ) ) = k + k 1 }
    ( through noise 3 )
    ( through noise 5 )
    // A match that goes on with the same offset from one block into the next, and
    // behind it the offset from before that.
    : ( Vec u ) on ( vec_zeroed [u] 131136 )
    = k 0
    ~ < k 400 { ( vec_push [u] on # u + 97 % k 4 ) = k + k 1 }
    ( through on 6 )
    ( through on 13 )
    // Runs and patterns longer than a parse looks at each place of, over the end
    // of a block (this one comes by, the second time, where it had jumped).
    = state 605
    : ( Vec u ) long ( pieces state 150000 )
    ( through long 6 )
    ( through long 13 )
    ( through long 19 )
    // As many bits before a flush as there can be.
    = state 26
    : ( Vec u ) most ( rare state 600000 )
    ( through most 1 )
    ( through most 3 )
    ( through most 6 )
    ( through most 13 )
    ( through most 16 )
    // Runs that end in a few bytes of their own: every place in one has all the runs
    // before it for its matches, and the best one far down in the tree of them.
    = state 11
    : ( Vec u ) runs ( vec_new [u] )
    = k 0
    ~ < k 160000 { ( vec_push [u] runs ? < % k 40 35 # u 97 # u + 97 % ( next state ) 3 ) = k + k 1 }
    ( through runs 13 )
    ( through runs 19 )
    // One frame after another, and one that is cut short.
    : ( Vec u ) v ( some state 3000 )
    : ( Vec u ) z ( zstd_encode v )
    : ( Vec u ) two ( zstd_encode v )
    ( vec_extend [u] two z )
    ?? ( zstd_decode two ) { T b → ( nurl_println_int ( vec_len [u] b ) ) F e → ( nurl_println ( zstd_err_name e ) ) }
    ?? ( zstd_decode_limit two 5999 ) { T b → ( nurl_println_int ( vec_len [u] b ) ) F e → ( nurl_println ( zstd_err_name e ) ) }
    ( vec_truncate [u] z - ( vec_len [u] z ) 5 )
    ?? ( zstd_decode z ) { T b → ( nurl_println_int ( vec_len [u] b ) ) F e → ( nurl_println ( zstd_err_name e ) ) }
    ^ 0
}
