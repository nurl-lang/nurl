// std/dict.nu — looking up every key of a Dict compares about two keys for
// each, however many there are. A key is compared with those before it in
// its chain, so a bucket of l keys costs l (l + 1) / 2 comparisons, and the
// process's key decides the buckets: counted here under sixteen keys of the
// hash a Dict takes (hash_untrusted_bytes, which draws one) and for the kinds
// of member names that lie close together.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/dict.nu`
$ `stdlib/std/hash_keyed.nu`

// Key k of family `kind`.
@ key i kind i k → String {
    : String t ( string_new )
    ? == kind 0 { ( string_push_int t k ) } {}
    ? == kind 1 { ( string_push_str t `record-` ) ( string_push_int t + 10000000 k ) } {}
    // One byte apart, at the front, over a long common tail.
    ? == kind 2 {
        ( string_push_char t + 33 % k 90 )
        ( string_push_char t + 33 % / k 90 90 )
        ( string_push_char t + 33 % / k 8100 90 )
        ( string_push_str t `/a/path/that/all/of/them/have/in/common/and/that/is/long` )
    } {}
    // One letter, over and over: only the lengths differ.
    ? == kind 3 {
        : ~ i j 0
        ~ < j % k 4099 { ( string_push_char t 97 ) = j + j 1 }
    } {}
    // Zero bytes, over and over.
    ? == kind 4 {
        : ~ i j 0
        ~ < j % k 4099 { ( string_push_char t 0 ) = j + j 1 }
    } {}
    ^ t
}

// The key comparisons all `n` lookups make, for every hundred of them.
@ comparisons i kind i n u64 k0 u64 k1 → i {
    : i mask ( _dict_mask n )
    : ( Vec i ) load ( vec_zeroed [i] + mask 1 )
    : ~ i sum 0
    : ~ i k 0
    ~ < k n {
        : i at & mask ( hash_sip13 k0 k1 ( string_bytes ( key kind k ) ) )
        : i l + 1 ( vec_at [i] load at )
        ( vec_put [i] load at l )
        = sum + sum l
        = k + k 1
    }
    ^ / * 100 sum n
}

@ main → i {
    : ~ i kind 0
    ~ < kind 5 {
        : ~ i n 512
        ~ <= n 4096 {
            : ~ i worst 0
            : ~ i s 0
            ~ < s 16 {
                : i c ( comparisons kind n # u64 * + s 1 0x7F3A4C002010 # u64 s )
                ? > c worst { = worst c } {}
                = s + s 1
            }
            ( nurl_print ( nurl_str_int kind ) )
            ( nurl_print ` ` )
            ( nurl_print ( nurl_str_int n ) )
            ( nurl_print ? < worst 200 `: under two keys a lookup\n` ( nurl_str_cat3 `: FAILED ` ( nurl_str_int worst ) `\n` ) )
            = n * n 2
        }
        = kind + kind 1
    }
    ^ 0
}
