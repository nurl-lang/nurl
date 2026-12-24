// slice_index_unquoted_words.nu — `slice_index_unquoted`, its form for
// targets without 128-bit registers (eight bytes a step, called here by
// name), `nurl_scan_byte3` and `nurl_count_byte` against a loop that reads
// one byte at a time (AGORA-1723): views of 0 to 69 bytes, most of them with
// a neighbour of a byte that stops the scan (31..33, 33..35, 91..93, and the
// same with the high bit), from every index and from the two outside.
//
// Determinism: pure computation from a fixed seed.

$ `stdlib/core/slice.nu`
$ `stdlib/core/vec.nu`

@ slow ( Slice u ) s i from i quote → i {
    : i n ( slice_len [u] s )
    ? >= # u64 from # u64 n { ^ -1 } {}
    : ~ i k from
    ~ < k n {
        : i c ( slice_byte s k )
        ? | | == c quote == c 92 < c 32 { ^ k } {}
        = k + k 1
    }
    ^ -1
}

@ pick u64 r → u {
    : ( Slice u ) kinds ( slice_of_str `!#[]` )
    ? < r 6 { ^ # u 34 } {}
    ? < r 10 { ^ # u 92 } {}
    ? < r 14 { ^ # u 31 } {}
    ? < r 60 { ^ # u 32 } {}
    ? < r 120 { ^ # u ( slice_byte kinds # i & r 3 ) } {}
    ? < r 140 { ^ # u 162 } {}
    ? < r 150 { ^ # u 255 } {}
    ^ # u + 97 & r 15
}

unsafe @ main → i {
    : ~ u64 x 1
    : ~ i bad 0
    : ~ i found 0
    : ~ i round 0
    ~ < round 3000 {
        : i n % round 70
        : ( Vec u ) v ( vec_with_cap [u] + n 1 )
        : ~ i k 0
        ~ < k n {
            = x + * x 6364136223846793005 1442695040888963407
            ( vec_push [u] v ( pick & >> x 33 255 ) )
            = k + k 1
        }
        : ( Slice u ) s ( slice_from_vec [u] v )
        : ~ i f -1
        ~ < f + n 2 {
            : i want ( slow s f 34 )
            ? != want ( slice_index_unquoted s f 34 ) { = bad + bad 1 } {}
            ? & >= f 0 < f n {
                ? != want ( _slice_index_unquoted_words s f 34 ) { = bad + bad 1 } {}
                ? >= want 0 { = found + found 1 } {}
            } {}
            = f + f 1
        }
        : ~ i count 0
        : ~ i first n
        = k 0
        ~ < k n {
            : i c ( slice_byte s k )
            ? == c 33 { = count + count 1 } {}
            ? & == first n | | == c 34 == c 91 == c 255 { = first k } {}
            = k + k 1
        }
        : s p # s ( vec_data [u] v )
        ? != count ( nurl_count_byte p n 33 ) { = bad + bad 1 } {}
        ? != first ( nurl_scan_byte3 p n 34 91 255 ) { = bad + bad 1 } {}
        = round + round 1
    }
    ( nurl_println_int found )
    ( nurl_println_int bad )
    ^ 0
}
