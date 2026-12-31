// Test: MD5, SHA-1, SHA-384 and SHA-512 of a message that comes in pieces
// (init / update / final) are what the one-shot functions say of the whole,
// for every length round the block's and every way to cut it, and a digest
// taken on the way leaves the stream as it was.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/hash_md5.nu`
$ `stdlib/std/hash_sha1.nu`
$ `stdlib/std/hash_sha512.nu`

@ message i n → ( Vec u ) {
    : ( Vec u ) v ( vec_with_cap [u] n )
    : ~ i k 0
    ~ < k n {
        ( vec_push [u] v # u & + * k 131 7 255 )
        = k + k 1
    }
    ^ v
}

// All four digests of `data`, behind each other.
@ whole ( Vec u ) data → ( Vec u ) {
    : ( Vec u ) out ( md5_pure data )
    ( vec_extend [u] out ( sha1_pure data ) )
    ( vec_extend [u] out ( sha384_pure data ) )
    ( vec_extend [u] out ( sha512_pure data ) )
    ^ out
}

@ in_pieces ( Vec u ) data i first i step b look → ( Vec u ) {
    : ~ Md5 m ( md5_init )
    : ~ Sha1 s1 ( sha1_init )
    : ~ Sha512 s3 ( sha384_init )
    : ~ Sha512 s5 ( sha512_init )
    : i n ( vec_len [u] data )
    : ~ i off 0
    : ~ i want first
    ~ < off n {
        : i take ? < - n off want - n off want
        : ( Vec u ) piece ( slice_to_vec [u] ( slice_window [u] ( slice_from_vec [u] data ) off take ) )
        ( md5_update m piece )
        ( sha1_update s1 piece )
        ( sha512_update s3 piece )
        ( sha512_update s5 piece )
        ? look {
            : ( Vec u ) _a ( md5_final m )
            : ( Vec u ) _b ( sha1_final s1 )
            : ( Vec u ) _c ( sha512_final s3 )
            : ( Vec u ) _d ( sha512_final s5 )
        } {}
        = off + off take
        = want step
    }
    : ( Vec u ) out ( md5_final m )
    ( vec_extend [u] out ( sha1_final s1 ) )
    ( vec_extend [u] out ( sha512_final s3 ) )
    ( vec_extend [u] out ( sha512_final s5 ) )
    ^ out
}

@ say s what i a i b → v {
    ( nurl_print what )
    ( nurl_print ` ` )
    ( nurl_print ( nurl_str_int a ) )
    ( nurl_print ` ` )
    ( nurl_println ( nurl_str_int b ) )
}

@ main → i {
    : ( Vec u ) abc ( bytes_from_str `abc` )
    ( nurl_println ( string_data ( bytes_to_hex ( in_pieces abc 1 1 F ) ) ) )
    : ~ i asked 0
    : ~ i wrong 0
    : ~ i n 0
    ~ <= n 700 {
        : ( Vec u ) data ( message n )
        : ( Vec u ) want ( whole data )
        : ~ i k 0
        ~ < k 12 {
            : i first ?? k { 0 → 1 1 → 63 2 → 64 3 → 65 4 → 127 5 → 128 6 → 129 7 → 55 8 → 111 9 → 512 10 → 640 _ → 700 }
            : i step ?? k { 0 → 1 1 → 64 2 → 64 3 → 63 4 → 128 5 → 128 6 → 127 7 → 9 8 → 17 9 → 1 10 → 60 _ → 3 }
            // (a digest on the way costs: at some lengths only)
            : ( Vec u ) got ( in_pieces data first step == 0 % n 97 )
            = asked + asked 1
            ? ! ( bytes_eq got want ) {
                ? < wrong 5 { ( say `differs, length and first piece:` n first ) } {}
                = wrong + wrong 1
            } {}
            = k + k 1
        }
        = n + n 7
    }
    ( say `cuts, and how many differ:` asked wrong )
    ^ ? == wrong 0 0 1
}
